// The PC release's music (not a game feature): the 2003 Windows port of
// Breath of Fire IV (sold today by GOG) ships its music prerendered as MP3,
// where the PS1 plays sequences on the SPU. With `[audio] pc_music` and
// `[audio] pc_dir` naming that install, its DAT\BGMnnn.DAT play in place of
// the PS1's BGMnnn.EMI. Nothing of the PC release is copied: the files are
// read from the player's own install.
//
// The PS1 music is a SEP (a package of sequences) per BGM file, opened with
// SsSepOpenJ and played with SsSepPlay(access, sequence). A PC BGMnnn.DAT
// holds the same pieces as MP3 segments, one per sequence, in order:
//
//   u32 0x10, u32 size - 0x10, u32 4, u32 1
//   16-byte records from 0x10: u32 flags (bit 0: loops), u8 index,
//   u8 volume?, u8 tempo (BPM), u8 0, u32 offset (from 0x10), u32 size
//
// A looping segment is cut at its loop end and loops whole; the others play
// once. The game's sequencer keeps running, so its fades, timing and end
// checks behave as always, but its volume is held at zero; the volume it asks
// for (SsSepSetVol, the master SsSetMVol) is applied to the MP3 instead. Which
// BGM file a SEP holds comes from the disc read that loads it (the file
// table). A BGM with no PC file keeps the PS1 sequence.
//
// The stream is mixed into the SPU's output on the mixing thread
// (spu.music_hook), on emulated time, so pause, turbo, battle speed and scene
// skips carry it like every other sound.
package qol

import "core:fmt"
import "core:os"
import "core:sync"
import ma "vendor:miniaudio"

import "ps:core"
import cpu "ps:psx/cpu"
import spu "ps:psx/spu"

@(private = "file")
SS_SEP_OPEN_J :: 0x80159084 // a0 SEP address, a1 sequence count; v0 access number
@(private = "file")
SS_SEP_CLOSE :: 0x80158e34 // a0 access
@(private = "file")
SS_SEP_PLAY :: 0x801596b4 // a0 access, a1 sequence, a2 mode, a3 loop count
@(private = "file")
SS_SEP_PAUSE :: 0x80159688 // a0 access, a1 sequence
@(private = "file")
SS_SEP_REPLAY :: 0x80159858 // a0 access, a1 sequence
@(private = "file")
SS_SEP_STOP :: 0x8015a3fc // a0 access, a1 sequence
@(private = "file")
SS_SEP_SET_VOL :: 0x8015aaec // a0 access, a1 sequence, a2 left, a3 right (0..127)
@(private = "file")
SS_SET_MVOL :: 0x80159de4 // a0 left, a1 right (0..127)

@(private = "file")
FILE_TABLE :: 0x80172c10 // u32 first sector of each game file
@(private = "file")
BGM_FIRST_FILE :: 0x10 // BIN/BGM/BGM000.EMI
@(private = "file")
BGM_COUNT :: 76
@(private = "file")
ACCESSES :: 8
@(private = "file")
SEGMENTS_MAX :: 8
@(private = "file")
SAMPLE_RATE :: 44100

@(private = "file")
Segment :: struct {
	data:  []u8, // the MP3 within the file's bytes
	loops: bool,
}

@(private = "file")
Track :: struct {
	tried:    bool,
	bytes:    []u8,
	segments: [SEGMENTS_MAX]Segment,
	count:    int,
}

@(private = "file")
pc: struct {
	// Machine side (the game's thread).
	tracks:     [BGM_COUNT]Track,
	loading:    int, // the BGM file a disc read started last, -1 none
	file_of:    [ACCESSES]int, // the BGM file each SEP access holds, -1 none
	next_read:  proc(lba: u32),
	open_j, close, play, pause, replay, stop, set_vol, set_mvol: cpu.Func_Proc,

	// Shared with the mixing thread, under lock.
	lock:       sync.Mutex,
	playing:    bool,
	paused:     bool,
	access:     int,
	sequence:   int,
	loops:      bool,
	decoder:    ma.decoder,
	open:       bool,
	volume:     [2]f32, // the sequence's, 0..1
	master:     [2]f32, // SsSetMVol, 0..1
}

@(private)
pc_music_init :: proc() -> bool {
	pc.loading = -1
	for &f in pc.file_of {
		f = -1
	}
	pc.master = {1, 1}
	pc.volume = {1, 1}
	if !config.audio_pc_music || config.audio_pc_dir == "" {
		return true
	}
	if !os.exists(fmt.tprintf("%s/DAT", config.audio_pc_dir)) {
		fmt.eprintln("pc music: no DAT folder in", config.audio_pc_dir, "- PS1 music kept")
		return true
	}
	ok: bool
	pc.open_j = cpu.hook(SS_SEP_OPEN_J, sep_open_j) or_return
	pc.close = cpu.hook(SS_SEP_CLOSE, sep_close) or_return
	pc.play = cpu.hook(SS_SEP_PLAY, sep_play) or_return
	pc.pause = cpu.hook(SS_SEP_PAUSE, sep_pause) or_return
	pc.replay = cpu.hook(SS_SEP_REPLAY, sep_replay) or_return
	pc.stop = cpu.hook(SS_SEP_STOP, sep_stop) or_return
	pc.set_vol, ok = cpu.hook(SS_SEP_SET_VOL, sep_set_vol)
	if !ok {
		return false
	}
	pc.set_mvol = cpu.hook(SS_SET_MVOL, set_mvol) or_return
	pc.next_read = spu.read_start_hook
	spu.read_start_hook = pc_read
	spu.music_hook = pc_mix
	return true
}

// A disc read starts: note a BGM file being loaded.
@(private = "file")
pc_read :: proc(lba: u32) {
	for n in 0 ..< BGM_COUNT {
		if cpu.lw(FILE_TABLE + u32(BGM_FIRST_FILE + n) * 4) == lba {
			pc.loading = n
		}
	}
	if pc.next_read != nil {
		pc.next_read(lba)
	}
}

// The PC file for a BGM, read on first use; nil when it is missing.
@(private = "file")
track :: proc(n: int) -> ^Track {
	if n < 0 || n >= BGM_COUNT {
		return nil
	}
	t := &pc.tracks[n]
	if !t.tried {
		t.tried = true
		path := fmt.tprintf("%s/DAT/BGM%03d.DAT", config.audio_pc_dir, n)
		data, err := os.read_entire_file(path, context.allocator)
		if err != nil || len(data) < 0x20 {
			fmt.eprintln("pc music: cannot read", path)
			return nil
		}
		t.bytes = data
		u32_at :: proc(b: []u8, at: int) -> int {
			return int(b[at]) | int(b[at + 1]) << 8 | int(b[at + 2]) << 16 | int(b[at + 3]) << 24
		}
		count := u32_at(data, 0x18) / 16
		for i in 0 ..< min(count, SEGMENTS_MAX) {
			r := 0x10 + i * 16
			if r + 16 > len(data) {
				break
			}
			index := int(data[r + 4])
			off := 0x10 + u32_at(data, r + 8)
			size := u32_at(data, r + 12)
			if index >= SEGMENTS_MAX || off + size > len(data) {
				continue
			}
			t.segments[index] = {data[off:off + size], u32_at(data, r) & 1 != 0}
			t.count = max(t.count, index + 1)
		}
	}
	return t if t.count > 0 else nil
}

// Whether a SEP access plays from the PC files.
@(private = "file")
replaced :: proc(access: int) -> bool {
	return access >= 0 && access < ACCESSES && pc.file_of[access] >= 0
}

@(private = "file")
sep_open_j :: proc() {
	pc.open_j()
	access := int(i16(u16(cpu.state.r[2])))
	if access >= 0 && access < ACCESSES {
		pc.file_of[access] = track(pc.loading) != nil ? pc.loading : -1
	}
}

@(private = "file")
sep_close :: proc() {
	access := int(i16(u16(cpu.state.r[4])))
	pc.close()
	if access >= 0 && access < ACCESSES {
		if pc.playing && pc.access == access {
			stream_stop()
		}
		pc.file_of[access] = -1
	}
}

@(private = "file")
sep_play :: proc() {
	access := int(i16(u16(cpu.state.r[4])))
	sequence := int(i16(u16(cpu.state.r[5])))
	pc.play()
	if !replaced(access) {
		return
	}
	// The sequencer plays on, unheard.
	seq_silence(access, sequence)
	t := track(pc.file_of[access])
	if t == nil || sequence < 0 || sequence >= t.count || t.segments[sequence].data == nil {
		stream_stop()
		return
	}
	seg := t.segments[sequence]
	spu.spu_sync()
	sync.lock(&pc.lock)
	defer sync.unlock(&pc.lock)
	if pc.open {
		ma.decoder_uninit(&pc.decoder)
		pc.open = false
	}
	cfg := ma.decoder_config_init(.s16, 2, SAMPLE_RATE)
	if ma.decoder_init_memory(raw_data(seg.data), len(seg.data), &cfg, &pc.decoder) != .SUCCESS {
		fmt.eprintln("pc music: cannot decode BGM", pc.file_of[access], "segment", sequence)
		pc.playing = false
		return
	}
	if .Game in core.trace.active {
		core.tracef(.Game, "pc music: BGM%03d segment %d%s", pc.file_of[access], sequence, seg.loops ? " (loops)" : "")
	}
	pc.open = true
	pc.playing = true
	pc.paused = false
	pc.access = access
	pc.sequence = sequence
	pc.loops = seg.loops
}

@(private = "file")
sep_pause :: proc() {
	access := int(i16(u16(cpu.state.r[4])))
	pc.pause()
	if replaced(access) && pc.access == access {
		spu.spu_sync()
		sync.guard(&pc.lock)
		pc.paused = true
	}
}

@(private = "file")
sep_replay :: proc() {
	access := int(i16(u16(cpu.state.r[4])))
	pc.replay()
	if replaced(access) && pc.access == access {
		spu.spu_sync()
		sync.guard(&pc.lock)
		pc.paused = false
	}
}

@(private = "file")
sep_stop :: proc() {
	access := int(i16(u16(cpu.state.r[4])))
	sequence := int(i16(u16(cpu.state.r[5])))
	pc.stop()
	if replaced(access) && pc.playing && pc.access == access && pc.sequence == sequence {
		stream_stop()
	}
}

// The volume the game asks of a sequence goes to the MP3; the sequence
// itself stays silent.
@(private = "file")
sep_set_vol :: proc() {
	access := int(i16(u16(cpu.state.r[4])))
	sequence := int(i16(u16(cpu.state.r[5])))
	if !replaced(access) {
		pc.set_vol()
		return
	}
	l, r := f32(cpu.state.r[6] & 0x7f) / 127, f32(cpu.state.r[7] & 0x7f) / 127
	if pc.access == access && pc.sequence == sequence {
		spu.spu_sync()
		sync.guard(&pc.lock)
		pc.volume = {l, r}
	}
	cpu.state.r[6] = 0
	cpu.state.r[7] = 0
	pc.set_vol()
}

@(private = "file")
set_mvol :: proc() {
	l, r := f32(cpu.state.r[4] & 0x7f) / 127, f32(cpu.state.r[5] & 0x7f) / 127
	pc.set_mvol()
	if l != pc.master[0] || r != pc.master[1] {
		spu.spu_sync()
		sync.guard(&pc.lock)
		pc.master = {l, r}
	}
}

// Call the game's SsSepSetVol(access, sequence, 0, 0), keeping the registers.
@(private = "file")
seq_silence :: proc(access, sequence: int) {
	saved := cpu.state.r
	cpu.state.r[4] = u32(access)
	cpu.state.r[5] = u32(sequence)
	cpu.state.r[6] = 0
	cpu.state.r[7] = 0
	pc.set_vol()
	cpu.state.r = saved
}

@(private = "file")
stream_stop :: proc() {
	spu.spu_sync()
	sync.guard(&pc.lock)
	pc.playing = false
	if pc.open {
		ma.decoder_uninit(&pc.decoder)
		pc.open = false
	}
}

// spu.music_hook, on the mixing thread: add the next frames of the stream.
@(private = "file")
pc_mix :: proc(out: [][2]i16) {
	sync.guard(&pc.lock)
	if !pc.playing || pc.paused || !pc.open {
		return
	}
	buf: [64][2]i16
	n := min(len(out), len(buf))
	got: u64
	ma.decoder_read_pcm_frames(&pc.decoder, &buf[0], u64(n), &got)
	if int(got) < n {
		if pc.loops {
			ma.decoder_seek_to_pcm_frame(&pc.decoder, 0)
			more: u64
			ma.decoder_read_pcm_frames(&pc.decoder, &buf[got], u64(n) - got, &more)
			got += more
		} else {
			pc.playing = false
		}
	}
	gain := f32(config.audio_music_volume)
	for i in 0 ..< int(got) {
		for c in 0 ..< 2 {
			s := f32(out[i][c]) + f32(buf[i][c]) * gain * pc.volume[c] * pc.master[c]
			out[i][c] = i16(clamp(s, -32768, 32767))
		}
	}
}

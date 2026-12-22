// In-game time (IGT) for speedruns, both off by default:
// - [speedrun] timer: the game's own play clock (the save's play time,
//   hours, minutes, seconds and frames in RAM) in the top-left corner;
// - [speedrun] livesplit: the same clock and a few game facts kept in a
//   block of this process's memory behind a fixed signature, which a
//   LiveSplit autosplitter (docs/livesplit/bof4.asl) finds and reads. Nothing
//   leaves the machine: LiveSplit reads the memory itself.
package qol

import "core:fmt"

import cpu "ps:psx/cpu"
import host "ps:psx/host"

@(private = "file")
PLAY_SECONDS :: 0x8011ad95 // u8
@(private = "file")
PLAY_FRAMES :: 0x8011ad96 // u8, 0..59

// The block LiveSplit reads: the signature, then the fields, all
// little-endian. Its layout is the autosplitter's contract: append only.
Livesplit_Block :: struct #packed {
	magic:   [16]u8, // "BOF4-LIVESPLIT01"
	igt_ms:  u64, // the play clock in milliseconds
	map_id:  u32, // MAP_ID
	mode:    u32, // GAME_MODE (1 loading, 2 field, 4 event, 5 battle...)
	updates: u32, // counts up each vblank the block is written
}

// Kept reversed, so the executable's constant data does not hold the
// signature too (the autosplitter would find that copy first).
@(private = "file")
LIVESPLIT_MAGIC_REVERSED :: "10TILPSEVIL-4FOB"

livesplit_block: Livesplit_Block

@(private = "file")
timer_shown: bool

// The play clock in frames (60 a second).
@(private = "file")
igt_frames :: proc() -> u64 {
	h := u64(cpu.lw(PLAY_HOURS))
	m := u64(cpu.lbu(PLAY_MINUTES))
	s := u64(cpu.lbu(PLAY_SECONDS))
	f := u64(min(cpu.lbu(PLAY_FRAMES), 59))
	return ((h * 60 + m) * 60 + s) * 60 + f
}

// Once per vblank, from config.odin's vblank.
@(private)
timer_vblank :: proc() {
	if !config.speedrun_timer && !config.speedrun_livesplit {
		if timer_shown {
			host.osd_timer_set("")
			timer_shown = false
		}
		return
	}
	frames := igt_frames()
	if config.speedrun_timer {
		s := frames / 60
		host.osd_timer_set(fmt.tprintf("%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60))
		timer_shown = true
	} else if timer_shown {
		host.osd_timer_set("")
		timer_shown = false
	}
	if config.speedrun_livesplit {
		b := &livesplit_block
		if b.magic[0] == 0 {
			for c, i in transmute([]u8)string(LIVESPLIT_MAGIC_REVERSED) {
				b.magic[len(b.magic) - 1 - i] = c
			}
		}
		b.igt_ms = frames * 1000 / 60
		b.map_id = u32(cpu.lhu(MAP_ID))
		b.mode = u32(cpu.lhu(GAME_MODE))
		b.updates += 1
	}
}

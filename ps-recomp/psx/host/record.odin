// Debug sessions. With DEBUG_DIR=<dir>, every pad state and camera
// drag the game takes is written to <dir>/input.rec as it happens, and F12
// saves a snapshot there: the window picture and game frame (PNG), main RAM
// and VRAM. Emulation is driven by emulated vblanks (presents), so
// REPLAY=<dir>/input.rec plays the session back exactly, given the same
// disc, config and starting memory cards; live input still adds on top, so a
// replay can be taken over at its end.
//
// The autopilot's `record` and `replay` commands (autoplay.odin) cue both
// ends: the record is opened where the command runs and counts its presents
// from there, and a replay waits for its own cue and is moved to it. Two runs
// that spend a different number of presents loading a save then play the same
// session from the same place in the game. A cue also starts the video
// capture there (core.capture_cue), so the recorded picture is the one the
// window settled on.
//
// input.rec is a ps:core input record (core/record.odin: buttons and
// sticks, keyed by present count) with these entries of the port's own:
//   D <present> <x> <y>      camera drag taken at that present (y optional)
//   C <present> <x> <y>      pointer moved to display pixel (x, y), as a
//                            menu took it at that present
//   P <present> 0            panel shown or hidden (it takes the pad); only
//                            older recordings have these, from the F2 key
//                            the port no longer has
//   M <present> <n>          F12 snapshot n (ignored by replay)
//   T <present> <n>          timing from that present on: 2 when the native
//                            rewrites take no emulated time, 1 when they
//                            charge the game's cycles (see charge_native); a
//                            record with no T at present 0 starts at 1
package psx_host

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"

import "ps:core"
import render "../render"
import gpu "../gpu"
import cpu "../cpu"
import io "../io"


// The present of the replay's last entry (0 without a replay): the test
// autopilot (auto_pad) takes over only after it.
replay_end: u64

// The present the record counts from: the `record` cue's, 0 without one.
@(private = "file")
rec_from: u64

// Presents since the record's cue, as its entries are keyed.
@(private = "file")
rec_at :: proc() -> u64 {
	return cpu.presents - rec_from
}

// A port's native rewrites of game routines
// charge the emulated cycles the game's own code would take, as every
// session did before 2026-10-22: set when replaying a record from then, so
// its interrupts and vblanks land where they did and it plays back the same.
// Live play after the replay's end takes the new timing again.
charge_native: bool

@(private = "file")
debug: struct {
	dir:      string,
	snaps:    int,
	snap_due: bool,
	// Replayed panel toggles, by present, in order; panel_next is the next due.
	panel:      [dynamic]u64,
	panel_next: int,
	// Replayed timing changes, in order; timing_next is the next due.
	timing:      [dynamic]Timing_Change,
	timing_next: int,
	// charge_native as last written to the record.
	charged:     bool,
	// Replayed F12 snapshots, by present, in order; snap_next is the next
	// due: a replay with DEBUG_DIR retakes them.
	snap_at:     [dynamic]u64,
	snap_next:   int,
}

@(private = "file")
Timing_Change :: struct {
	at:     u64,
	charge: bool,
}

// Read DEBUG_DIR and REPLAY. Returns false when the record cannot
// be created or the replay cannot be read.
@(private)
record_init :: proc() -> bool {
	if path := core.env("REPLAY"); path != "" {
		if !replay_load(path) {
			return false
		}
		// Saves made during the replay stay on the in-memory cards.
		core.host_writes_off = true
	}
	debug.dir = core.env("DEBUG_DIR", context.allocator)
	if debug.dir == "" {
		return true
	}
	path := fmt.tprintf("%s/input.rec", debug.dir)
	if !core.record_open(path) {
		return false
	}
	record_header()
	fmt.eprintln("debug: recording input to", path, "- F12 saves a snapshot")
	return true
}

@(private = "file")
record_header :: proc() {
	debug.charged = charge_native
	core.record_write(fmt.tprintf("T 0 %d\n", charge_native ? 1 : 2))
}

// The `record` cue: start the record over from this present, so its entries
// are keyed from here. Returns false without DEBUG_DIR or when the file
// cannot be written.
record_cue :: proc() -> bool {
	if debug.dir == "" {
		fmt.eprintln("autoplay record: needs " + core.ENV_PREFIX + "DEBUG_DIR")
		return false
	}
	core.record_close()
	if !core.record_open(fmt.tprintf("%s/input.rec", debug.dir)) {
		return false
	}
	rec_from = cpu.presents
	core.capture_cue(cpu.presents)
	record_header()
	return true
}

// Hold the replay until its cue (the autopilot's `replay`), when the script
// has one. Without a replay loaded there is nothing to hold.
replay_arm :: proc() {
	if replay_end > 0 {
		core.replay_hold()
		replay_end = 0
	}
}

// The `replay` cue: the session plays from this present on.
replay_cue :: proc() {
	if !core.replay.held {
		return
	}
	at := cpu.presents
	core.capture_cue(at)
	core.replay_shift(at)
	replay_end = core.replay.end
	for &e in host.drag_script {
		e.at += at
	}
	for &e in host.point_script {
		e.at += at
	}
	for &e in debug.panel {
		e += at
	}
	for &e in debug.snap_at {
		e += at
	}
	for &e in debug.timing {
		e.at += at
	}
}

@(private)
record_close :: proc() {
	core.record_close()
}

// Note the pad state the game reads, when it changed.
@(private)
record_pad :: proc(held: u16) {
	core.record_buttons(0, rec_at(), pad_set(held))
}

// Note the pads' stick positions, when they changed.
@(private)
record_sticks :: proc(s: Sticks) {
	core.record_sticks(0, rec_at(), s.left, s.right)
}

@(private)
record_drag :: proc(pixels: [2]f32) {
	if core.record.out != nil && pixels != 0 {
		core.record_write(fmt.tprintf("D %d %v %v\n", rec_at(), pixels.x, pixels.y))
	}
}

@(private)
record_point :: proc(pos: [2]f32) {
	if core.record.out != nil {
		core.record_write(fmt.tprintf("C %d %v %v\n", rec_at(), pos.x, pos.y))
	}
}

// Replay the panel toggles, snapshots and timing changes due at this present, and note
// a timing change in the record; called before it counts.
@(private)
replay_panel :: proc() {
	if core.replay.held {
		// Nothing of the session is due yet: its entries still carry the
		// presents of the run that recorded them.
		return
	}
	for debug.panel_next < len(debug.panel) && debug.panel[debug.panel_next] <= cpu.presents {
		if debug.panel[debug.panel_next] == cpu.presents {
			osd_toggle_panel()
		}
		debug.panel_next += 1
	}
	for debug.snap_next < len(debug.snap_at) && debug.snap_at[debug.snap_next] <= cpu.presents {
		if debug.snap_at[debug.snap_next] == cpu.presents && debug.dir != "" {
			debug.snap_due = true
		}
		debug.snap_next += 1
	}
	for debug.timing_next < len(debug.timing) && debug.timing[debug.timing_next].at <= cpu.presents {
		charge_native = debug.timing[debug.timing_next].charge
		debug.timing_next += 1
	}
	if charge_native && cpu.presents > replay_end {
		charge_native = false
	}
	// Live play after the replay saves to the real cards again; the next
	// write puts the whole in-memory card there.
	if core.host_writes_off && !io.preload_child && cpu.presents > replay_end {
		core.host_writes_off = false
	}
	if core.record.out != nil && debug.charged != charge_native {
		debug.charged = charge_native
		core.record_write(fmt.tprintf("T %d %d\n", rec_at(), charge_native ? 1 : 2))
	}
}

// F12: snapshot at the next draw, so the window picture is complete.
@(private)
snapshot_request :: proc() {
	if debug.dir == "" {
		fmt.eprintln("F12: snapshots need " + core.ENV_PREFIX + "DEBUG_DIR")
		return
	}
	debug.snap_due = true
}

// Called by draw before the picture is shown.
@(private)
snapshot_take :: proc() {
	if !debug.snap_due {
		return
	}
	debug.snap_due = false
	debug.snaps += 1
	base := fmt.tprintf("%s/snap%02d_%06d", debug.dir, debug.snaps, cpu.presents)
	if pix, w, h, ok := window_pixels(); ok {
		write_png(fmt.tprintf("%s_window.png", base), pix, w, h)
	}
	if gpu.display.w > 0 && gpu.display.h > 0 {
		fw, fh := frame_size()
		write_png(fmt.tprintf("%s_frame.png", base), frame_rgb(frame_pixels()[:fw * fh]), fw, fh)
	}
	write_png(fmt.tprintf("%s_vram.png", base), vram_rgb(), render.VRAM_W, render.VRAM_H)
	ram_name := fmt.tprintf("%s_ram.bin", base)
	if err := os.write_entire_file(ram_name, cpu.ram[:]); err != nil {
		fmt.eprintln("snapshot: ram write failed:", ram_name, err)
	}
	vram_name := fmt.tprintf("%s_vram.bin", base)
	if err := os.write_entire_file(vram_name, slice.to_bytes(render.vram[:])); err != nil {
		fmt.eprintln("snapshot: vram write failed:", vram_name, err)
	}
	if core.record.out != nil {
		core.record_write(fmt.tprintf("M %d %d\n", rec_at(), debug.snaps))
	}
	fmt.eprintf("snapshot %d at present %d: %s_*\n", debug.snaps, cpu.presents, base)
	core.tracef(.Game, "snapshot %d", debug.snaps)
}

@(private = "file")
write_png :: proc(path: string, rgb: []u8, w, h: i32) {
	assert(len(rgb) >= int(w * h * 3), "picture smaller than its size")
	if !core.png_write(path, rgb, int(w), int(h), 3) {
		fmt.eprintln("snapshot: png write failed:", path)
	}
}

// Load an input record: buttons and sticks into ps:core's replay, the port's
// own entries as scripted drags, pointer moves, panel toggles and timing.
@(private = "file")
replay_load :: proc(path: string) -> bool {
	charge_native = true
	if !core.replay_load(path, replay_entry) {
		return false
	}
	replay_end = max(replay_end, core.replay.end)
	fmt.eprintf("replay: %d drags, %d pointer moves%s\n", len(host.drag_script), len(host.point_script),
		charge_native ? " (old timing: native code charges game cycles)" : "")
	return true
}

// One of the port's own record entries (see the top of this file).
@(private = "file")
replay_entry :: proc(kind: string, at: u64, f: []string) -> bool {
	// Not a T entry: the switch to the new timing that a record made while
	// replaying an old one ends with lands just past its end.
	if kind != "T" {
		replay_end = max(replay_end, at)
	}
	switch kind {
	case "M":
		if len(f) != 1 {
			return false
		}
		append(&debug.snap_at, at)
	case "D":
		if len(f) < 1 || len(f) > 2 {
			return false
		}
		px := parse_drag_pixels(strings.join(f, "/", context.temp_allocator)) or_return
		append(&host.drag_script, Scripted_Drag{at = at, pixels = px, hold = 1})
	case "C":
		if len(f) != 2 {
			return false
		}
		px := parse_drag_pixels(strings.join(f, "/", context.temp_allocator)) or_return
		append(&host.point_script, Scripted_Point{at = at, pos = px})
	case "P":
		if len(f) != 1 {
			return false
		}
		append(&debug.panel, at)
	case "T":
		if len(f) != 1 {
			return false
		}
		timing := strconv.parse_u64(f[0]) or_return
		if timing < 1 || timing > 2 {
			return false
		}
		if at == 0 {
			charge_native = timing == 1
		} else {
			append(&debug.timing, Timing_Change{at = at, charge = timing == 1})
		}
	case:
		return false
	}
	return true
}

// A snapshot at the next draw when DEBUG_DIR is set (for test tools).
snapshot_now :: proc() {
	if debug.dir != "" {
		debug.snap_due = true
	}
}

// Presents shown so far (for test tools' logs).
host_presents :: proc() -> u64 {
	return cpu.presents
}

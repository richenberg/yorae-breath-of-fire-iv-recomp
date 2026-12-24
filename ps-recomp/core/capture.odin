// Debug aid: real-time video capture. With CAPTURE=<file.mkv>, the window
// pictures shown from present CAPTURE_FROM on (default 1) are piped to ffmpeg
// as a 60 fps video on the wall clock: when a picture comes late (a stall, a
// frozen frame), the one before is repeated for the time it stayed up, so the
// video plays at the pace the window showed. Run paced (without FAST).
// Matroska survives the process being killed; ffmpeg must be on the PATH.
//
// With CAPTURE_FROM=cue the capture waits for a cue instead of a present
// number: nothing is written until the program says where the part worth
// keeping begins (capture_cue). The window changes size while the game boots
// and ffmpeg takes a single size, so a capture that starts at the first
// picture loses everything after the change.
//
// With CAPTURE_LOCKED set, the wall clock is ignored and a present writes
// exactly one frame, so the video counts emulated time rather than real
// time. Two runs of the same REPLAY then come out the same length, frame
// for frame, however fast each one happened to run: that is what a
// side-by-side of the same scene with different settings needs. A stall
// no longer shows as a held picture, and the video is only in step with an
// AUDIO_DUMP of the same run, which is mixed in emulated time too.
package core

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:time"

@(private = "file")
capture: struct {
	path: string,
	from: u64,
	pipe: ^os.File, // ffmpeg's stdin
	ffmpeg: os.Process,
	size: [2]i32,
	start: time.Tick, // when the first picture was sent
	sent: i64, // video frames written
	last: []u8, // the picture sent before
	dead: bool, // the pipe failed: capture no more
	locked: bool, // one frame per present, the wall clock ignored
	pinned: bool, // CAPTURE_FROM was given: a cue does not move the start
	warned: bool, // the size change was reported once
}

capture_init :: proc() {
	capture.path = env("CAPTURE", context.allocator)
	capture.from = 1
	if from := env("CAPTURE_FROM"); from == "cue" {
		// Nothing until capture_cue says where.
		capture.from = max(u64)
	} else if n, ok := strconv.parse_u64(from); ok {
		capture.from, capture.pinned = n, true
	}
	capture.locked = env("CAPTURE_LOCKED") != ""
}

// Where the part worth keeping begins: the first frame is the picture of
// present + 1. Called by the port's autopilot at its `record` and `replay`
// cues; it matters with CAPTURE_FROM=cue, where nothing is written before
// it. A CAPTURE_FROM given as a number wins, and so does a capture already
// running (its size is fixed by then anyway).
capture_cue :: proc(present: u64) {
	if capture.path == "" || capture.pinned || capture.pipe != nil {
		return
	}
	capture.from = present + 1
}

// Whether capture_frame would take the picture of this present: the console
// reads the window back only then.
capture_wanted :: proc(present: u64) -> bool {
	return capture.path != "" && !capture.dead && present >= capture.from
}

// Send the window's back buffer (w x h RGB, rows top first), called just
// before it is presented.
capture_frame :: proc(pix: []u8, w, h: i32, present: u64) {
	if !capture_wanted(present) {
		return
	}
	if capture.pipe == nil {
		cmd := []string{
			"ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pixel_format", "rgb24",
			"-video_size", fmt.tprintf("%dx%d", w, h), "-framerate", fmt.tprint(CAPTURE_FPS),
			"-i", "-", "-c:v", "libx264", "-preset", "ultrafast", "-crf", "18", capture.path,
		}
		r, pw, pipe_err := os.pipe()
		if pipe_err != nil {
			fmt.eprintln(ENV_PREFIX + "CAPTURE: cannot start ffmpeg")
			capture.dead = true
			return
		}
		// Our end stays out of the child (see pipe_keep_private): with a
		// copy of it inside ffmpeg, the close at the end of the run would
		// never reach it.
		pipe_keep_private(pw)
		ffmpeg, start_err := os.process_start({command = cmd, stdin = r, stdout = os.stdout, stderr = os.stderr})
		os.close(r)
		if start_err != nil {
			os.close(pw)
			fmt.eprintln(ENV_PREFIX + "CAPTURE: cannot start ffmpeg")
			capture.dead = true
			return
		}
		capture.pipe, capture.ffmpeg = pw, ffmpeg
		capture.size = {w, h}
		capture.start = time.tick_now()
		capture.last = make([]u8, len(pix))
		fmt.eprintfln("capture: %dx%d to %s from present %d", w, h, capture.path, present)
	}
	if capture.size != {w, h} {
		// The window was resized and ffmpeg takes one size: the rest of
		// the run is lost, which is worth saying out loud once.
		if !capture.warned {
			capture.warned = true
			fmt.eprintfln(ENV_PREFIX + "CAPTURE: the window went from %dx%d to %dx%d at present %d: no frame from here on",
				capture.size.x, capture.size.y, w, h, present)
		}
		return
	}
	if !capture.locked {
		// The frame the wall clock is at; the picture before stays up until it.
		due := i64(time.tick_since(capture.start)) * CAPTURE_FPS / i64(time.Second)
		for capture.sent > 0 && capture.sent < due {
			capture_write(capture.last)
		}
	}
	capture_write(pix)
	copy(capture.last, pix)
}

@(private = "file")
CAPTURE_FPS :: 60

@(private = "file")
capture_write :: proc(pix: []u8) {
	if capture.dead {
		capture.sent += 1
		return
	}
	if n, err := os.write(capture.pipe, pix); err != nil || n != len(pix) {
		fmt.eprintln(ENV_PREFIX + "CAPTURE: ffmpeg stopped taking frames")
		capture.dead = true
	}
	capture.sent += 1
}

capture_close :: proc() {
	if capture.pipe != nil {
		os.close(capture.pipe)
		capture.pipe = nil
		_, _ = os.process_wait(capture.ffmpeg)
	}
}

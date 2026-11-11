// Upscaled movie frames (not a PS1 feature): while the opening movie plays,
// a frame found as MOVIE_HD_DIR/ZBOF4_<frame>.png (the names of
// tools/assets/extract_video.py's frames, upscaled by the player at any size)
// is drawn over the picture in place of the decoded one. The frame number is
// the one the drive last read (spu.movie_position), less MOVIE_HD_LEAD for
// the frames it reads ahead of the one shown. Frames are read as they come
// up; a missing one leaves the game's.
package psx_host

import "core:fmt"
import "core:image"
import "core:image/png"
import "core:os"
import sdl "vendor:sdl2"

import mdec "../mdec"
import spu "../spu"

MOVIE_HD_DIR :: "upscale/video/hd"
@(private = "file")
MOVIE_HD_LEAD :: 1

@(private = "file")
movie_hd: struct {
	checked, present: bool,
	frame:            u32, // the frame in tex, 0 none
	tex:              ^sdl.Texture,
	w, h:             i32,
}

// The HD frame to draw now, or nil.
@(private)
movie_hd_texture :: proc() -> ^sdl.Texture {
	m := &movie_hd
	if !m.checked {
		m.checked = true
		m.present = os.exists(MOVIE_HD_DIR)
	}
	if !m.present || !mdec.movie_playing() {
		return nil
	}
	_, read := spu.movie_position()
	if read <= MOVIE_HD_LEAD {
		return nil
	}
	frame := read - MOVIE_HD_LEAD
	if frame == m.frame {
		return m.tex
	}
	img, err := png.load_from_file(fmt.tprintf("%s/ZBOF4_%05d.png", MOVIE_HD_DIR, frame), {.alpha_add_if_missing}, context.temp_allocator)
	if err != nil || img == nil || img.depth != 8 || img.channels != 4 {
		return m.frame != 0 ? m.tex : nil
	}
	defer image.destroy(img, context.temp_allocator)
	if m.tex == nil || m.w != i32(img.width) || m.h != i32(img.height) {
		if m.tex != nil {
			sdl.DestroyTexture(m.tex)
		}
		m.w, m.h = i32(img.width), i32(img.height)
		m.tex = sdl.CreateTexture(host.renderer, .ABGR8888, .STREAMING, m.w, m.h)
		if m.tex == nil {
			m.present = false
			return nil
		}
		sdl.SetTextureScaleMode(m.tex, .Linear)
	}
	sdl.UpdateTexture(m.tex, nil, raw_data(img.pixels.buf[:]), m.w * 4)
	m.frame = frame
	return m.tex
}

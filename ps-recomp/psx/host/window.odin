// Host window presentation and pausing.
//
// The displayed area is drawn into a 640x480 logical canvas, so every PS1
// display mode keeps the console's 4:3 picture. Options set how that canvas
// reaches the window: desktop fullscreen, fit or whole-number scaling,
// and nearest or linear filtering.
//
// Pausing stops emulation between vblanks: the last frame stays on screen,
// dimmed, audio holds, and pacing restarts from the moment play resumes.
// Pause and resume with the Pause or P key or the controller's guide button,
// unless the config bound that key or button to the console pad. Alt+Enter
// and F11 toggle fullscreen. Closing the window quits; Esc is the console
// pad's Circle (input.odin).
package psx_host

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:time"
import sdl "vendor:sdl2"

import "ps:core"
import io "../io"
import gpu "../gpu"
import cpu "../cpu"
import gte "../gte"
import mdec "../mdec"
import render "../render"

Scale_Mode :: enum u8 {
	Fit,     // largest 4:3 picture the window holds
	Integer, // largest whole multiple of 640x480, for even pixels and lines
}

Filter :: enum u8 {
	Nearest,
	Linear,
}

// Resolution the scene is drawn at, in VRAM pixels' worth (render_scale).
Detail :: enum u8 {
	X1,
	X2,
	X4,
}

// The window's shape: the logical canvas is 480 tall and as wide as this
// asks; the 640x480 game picture sits centred in it.
Aspect :: enum u8 {
	Original, // 4:3
	Wide_16_10,
	Wide_16_9,
	Ultra_21_9,
	Super_32_9,
	Monitor, // the desktop display's shape
}

// Windowed size (fullscreen takes the desktop's).
Window_Size :: enum u8 {
	S960x720,
	S1280x960,
	S1600x1200,
	S1920x1080,
	S2560x1080,
	S2560x1440,
	S3440x1440,
	S3840x2160,
}

WINDOW_SIZES := [Window_Size][2]i32 {
	.S960x720   = {960, 720},
	.S1280x960  = {1280, 960},
	.S1600x1200 = {1600, 1200},
	.S1920x1080 = {1920, 1080},
	.S2560x1080 = {2560, 1080},
	.S2560x1440 = {2560, 1440},
	.S3440x1440 = {3440, 1440},
	.S3840x2160 = {3840, 2160},
}

// The logical canvas's width (WINDOW_H tall); WINDOW_W with Original.
canvas_w: i32 = WINDOW_W

// Where the 640x480 game picture sits in the canvas: centred, and where the
// on-screen display and menus are drawn.
game_rect :: proc() -> sdl.Rect {
	return {(canvas_w - WINDOW_W) / 2, 0, WINDOW_W, WINDOW_H}
}

// Widescreen: the frame's projection is squeezed (gte.wide_k) and the
// picture stretched over the whole canvas. widescreen_allowed is the option
// (with a canvas wider than 4:3); the game turns it on only on screens whose
// picture is 3D (wide_set), so 2D screens keep their shape.
widescreen := false
widescreen_allowed := false

// Set widescreen for the frame the game draws now: picture stretches it
// over the canvas, with 2D primitives narrowed back (render.narrow_k); lens
// also squeezes the 3D projection (a 3D screen sees wider). keep names a
// backdrop's CLUT that stretches with the picture (-1 none).
wide_set :: proc(picture, lens: bool, narrow := true, keep: i32 = -1) {
	// The picture on screen was drawn a frame ago (the game draws into one
	// buffer while the other shows), with the lens set then.
	wide_shown = widescreen
	widescreen = picture && widescreen_allowed
	k := f64(WINDOW_W) / f64(canvas_w)
	gte.wide_k = widescreen && lens ? k : 1
	render.narrow_k = widescreen && narrow ? f32(k) : 1
	render.narrow_keep = keep
}

// Whether the picture now shown was drawn widened (one frame behind wide_set).
@(private)
wide_shown := false

// Where the game's picture is drawn.
picture_rect :: proc() -> sdl.Rect {
	return wide_shown ? sdl.Rect{0, 0, canvas_w, WINDOW_H} : game_rect()
}

@(private)
aspect_ratio :: proc(a: Aspect) -> f64 {
	switch a {
	case .Original:
		return 4.0 / 3
	case .Wide_16_10:
		return 16.0 / 10
	case .Wide_16_9:
		return 16.0 / 9
	case .Ultra_21_9:
		return 64.0 / 27 // what is sold as 21:9 (2560x1080, 3440x1440 is 43:18)
	case .Super_32_9:
		return 32.0 / 9
	case .Monitor:
		mode: sdl.DisplayMode
		if sdl.GetDesktopDisplayMode(sdl.GetWindowDisplayIndex(host.window), &mode) == 0 && mode.h > 0 {
			return max(f64(mode.w) / f64(mode.h), 4.0 / 3)
		}
	}
	return 4.0 / 3
}

Window_Options :: struct {
	aspect:          Aspect,
	size:            Window_Size,
	// Widen the 3D view to the canvas (experimental: 2D stretches).
	widescreen:      bool,
	fullscreen:      bool,
	scale:           Scale_Mode,
	filter:          Filter,
	detail:          Detail,
	// Pause while the window does not have keyboard focus.
	pause_unfocused: bool,
}

@(private)
window: struct {
	opts:          Window_Options,
	paused:        bool,
	// The pause came from losing focus, so regaining it resumes.
	focus_paused:  bool,
	// The windowed size was set once (window_apply).
	sized:         bool,
}

// Dimming over the picture while paused (alpha, 0..255).
@(private)
PAUSE_DIM :: 96

// Real time between redraws of the paused picture.
@(private)
PAUSE_REDRAW :: 50 * time.Millisecond

window_apply :: proc(o: Window_Options) -> bool {
	resized := o.size != window.opts.size || !window.sized
	window.opts = o
	if !o.fullscreen && resized {
		s := WINDOW_SIZES[o.size]
		sdl.SetWindowSize(host.window, s.x, s.y)
		sdl.SetWindowPosition(host.window, sdl.WINDOWPOS_CENTERED, sdl.WINDOWPOS_CENTERED)
		window.sized = true
	}
	if !set_fullscreen(o.fullscreen) {
		return false
	}
	canvas_w = max(WINDOW_W, i32(f64(WINDOW_H) * aspect_ratio(o.aspect) + 0.5))
	widescreen_allowed = o.widescreen && canvas_w > WINDOW_W
	if !widescreen_allowed {
		wide_set(false, false)
	}
	if sdl.RenderSetLogicalSize(host.renderer, canvas_w, WINDOW_H) != 0 {
		fmt.eprintln("SDL_RenderSetLogicalSize:", sdl.GetError())
		return false
	}
	if sdl.RenderSetIntegerScale(host.renderer, o.scale == .Integer) != 0 {
		fmt.eprintln("SDL_RenderSetIntegerScale:", sdl.GetError())
		return false
	}
	if !texture_filter_apply() {
		return false
	}
	render_scale = i32(1) << uint(o.detail)
	if sdl.SetRenderDrawBlendMode(host.renderer, .BLEND) != 0 {
		fmt.eprintln("SDL_SetRenderDrawBlendMode:", sdl.GetError())
		return false
	}
	return true
}

// Set the window textures' filter to the options'.
@(private)
texture_filter_apply :: proc() -> bool {
	mode: sdl.ScaleMode = window.opts.filter == .Linear ? .Linear : .Nearest
	if sdl.SetTextureScaleMode(host.texture, mode) != 0 || sdl.SetTextureScaleMode(host.held, mode) != 0 {
		fmt.eprintln("SDL_SetTextureScaleMode:", sdl.GetError())
		return false
	}
	return true
}

// The options in effect, including fullscreen as last toggled.
window_options :: proc() -> Window_Options {
	return window.opts
}

@(private)
set_fullscreen :: proc(on: bool) -> bool {
	flags := on ? sdl.WINDOW_FULLSCREEN_DESKTOP : sdl.WindowFlags{}
	if sdl.SetWindowFullscreen(host.window, flags) != 0 {
		fmt.eprintln("SDL_SetWindowFullscreen:", sdl.GetError())
		return false
	}
	window.opts.fullscreen = on
	return true
}

// Photo mode (F10): the game holds without the pause's dimming, and the
// on-screen display (inset, counters, notices) is left out; F12 saves the
// window's picture, at its own size, under PHOTO_DIR (the debug snapshot
// instead while a debug folder is set). The notice of a photo saved in photo
// mode waits for its end.
photo_mode := false
@(private)
photo: struct {
	due:  bool,
	said: [dynamic]string,
}
PHOTO_DIR :: "fotos"

// A feature's keys (the game's map editor), tried before the window's;
// reports whether the key was used.
key_hook: proc(k: sdl.KeyboardEvent) -> bool

// A feature's menu over the held picture (the port's settings panel): while
// it is open emulation holds as when paused, and menu_tick runs on every
// redraw so the menu can read the pad and repaint the overlay.
menu_open := false
menu_tick: proc()
// Mouse events while the menu is open go here instead of the game's mouse
// (positions are in the 640x480 canvas).
menu_mouse: proc(ev: sdl.Event)

// Real time between redraws while the menu is open, so it answers quickly.
@(private)
MENU_REDRAW :: 16 * time.Millisecond

// Open or close the menu. Closing keeps the buttons held now from the game
// until they are released, so the press that closed it does not reach it.
menu_set :: proc(on: bool) {
	if on == menu_open {
		return
	}
	menu_open = on
	if !on {
		input.blocked |= pad_buttons()
	}
	set_paused(on, false)
}

// Save a photo at the next draw, as F12 does outside debug runs.
photo_request :: proc() {
	photo.due = true
}

// Enter or leave photo mode.
photo_set :: proc(on: bool) {
	if on == photo_mode {
		return
	}
	photo_mode = on
	set_paused(on, false)
	if !on {
		for s in photo.said {
			osd_toast(s)
			delete(s)
		}
		clear(&photo.said)
	}
}

// The composed picture, before the on-screen display, into a PNG.
@(private)
photo_take :: proc() {
	if !photo.due {
		return
	}
	photo.due = false
	pix, w, h, ok := window_pixels()
	if !ok {
		return
	}
	if !os.exists(PHOTO_DIR) {
		os.make_directory_all(PHOTO_DIR)
	}
	now := time.now()
	y, mo, d := time.date(now)
	hh, mm, ss := time.clock(now)
	path := fmt.tprintf("%s/BoF4_%04d%02d%02d_%02d%02d%02d_%03d.png", PHOTO_DIR, y, int(mo), d, hh, mm, ss, int(now._nsec % 1e9 / 1e6))
	if !core.png_write(path, pix, int(w), int(h), 3) {
		fmt.eprintln("photo: png write failed:", path)
		return
	}
	said := fmt.aprintf("Foto salva: %s (%dx%d)", path, w, h)
	if photo_mode {
		append(&photo.said, said)
	} else {
		osd_toast(said)
		delete(said)
	}
}

// Window keys: fullscreen, pause and the debug snapshot. Reports whether the
// key was used.
@(private)
window_key :: proc(k: sdl.KeyboardEvent) -> bool {
	if k.repeat != 0 {
		return false
	}
	sc := k.keysym.scancode
	alt := k.keysym.mod & sdl.KMOD_ALT != {}
	if sc == .F11 || (sc == .RETURN && alt) {
		// A failed toggle leaves the window as it was; the error is printed.
		set_fullscreen(!window.opts.fullscreen)
		return true
	}
	if sc == .F12 && core.input.keys[sc] == {} {
		if core.env("DEBUG_DIR", context.temp_allocator) != "" {
			snapshot_request()
		} else {
			photo.due = true
		}
		return true
	}
	if sc == .F10 && core.input.keys[sc] == {} && !menu_open {
		photo_set(!photo_mode)
		return true
	}
	if (sc == .PAUSE || sc == .P) && core.input.keys[sc] == {} && !menu_open {
		set_paused(!window.paused, false)
		return true
	}
	return false
}

@(private)
window_button :: proc(b: sdl.GameControllerButton) {
	if b == .GUIDE && core.input.buttons[b] == {} && !menu_open {
		set_paused(!window.paused, false)
	}
}

@(private)
window_event :: proc(w: sdl.WindowEvent) {
	#partial switch w.event {
	case .FOCUS_LOST:
		mouse_focus(false, w.timestamp)
		if window.opts.pause_unfocused && !host.unpaced && !window.paused {
			set_paused(true, true)
		}
	case .FOCUS_GAINED:
		mouse_focus(true, w.timestamp)
		if window.focus_paused && !menu_open {
			set_paused(false, false)
		}
	}
}

@(private)
set_paused :: proc(on: bool, from_focus: bool) {
	window.paused = on
	window.focus_paused = on && from_focus
	if on {
		rumble_stop()
		mouse_release()
	}
	if core.audio.dev != 0 {
		sdl.PauseAudioDevice(core.audio.dev, sdl.bool(on))
	}
	if .Perf in core.trace.active {
		core.tracef(.Perf, "paused %v", on)
	}
}

// Hold emulation while paused, redrawing the dimmed picture; returns at once
// when not paused. Pacing restarts from the resume.
@(private)
pause_wait :: proc() {
	if !window.paused {
		return
	}
	draw()
	if host.dump_window {
		dump_window_picture("pause")
	}
	for window.paused && !host.quit {
		runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
		draw()
		time.sleep(menu_open ? MENU_REDRAW : PAUSE_REDRAW)
		poll_events()
		if menu_open && menu_tick != nil {
			menu_tick()
		}
	}
	pacing_rebase()
}

// Draw the current texture (or a held picture, and after the hold that
// picture fading out over it) with the window options, the pause dimming
// and the on-screen display. With vsync on a 120 or 240 Hz display the
// picture is presented once for each of the vblank's refreshes.
@(private)
draw :: proc() {
	compose()
	photo_take()
	osd_draw()
	if host.dump_window && !window.paused && core.dump_due(cpu.presents) {
		dump_window_picture("window")
	}
	snapshot_take()
	if !io.preload_child && core.capture_wanted(cpu.presents) {
		if pix, w, h, ok := window_pixels(); ok {
			core.capture_frame(pix, w, h, cpu.presents)
		}
	}
	sdl.RenderPresent(host.renderer)
	for _ in 1 ..< (host.vsync ? host.vsync_shows : 1) {
		// The back buffer is undefined after a present: draw it again.
		compose()
		osd_draw()
		sdl.RenderPresent(host.renderer)
	}
}

// With the widescreen option on a 2D screen (the picture stays 4:3): the
// canvas beside the picture takes its outer columns stretched out, so a
// menu's or title's backdrop runs on to the window's edges instead of
// leaving bars, and the window keeps its shape from screen to screen.
@(private)
edges_fill :: proc(tex: ^sdl.Texture, src: sdl.Rect) {
	if !widescreen_allowed || wide_shown || src.w <= 0 || mdec.movie_playing() {
		return
	}
	g := game_rect()
	if backdrop_fill(g) {
		return
	}
	// The picture's outer band, mirrored back and forth out to the window's
	// edge: menus keep their windows clear of it, so it is their backdrop,
	// and alternate copies meet without seams.
	band := max(src.w * EDGE_BAND / 320, 1)
	band_w := g.w * EDGE_BAND / 320 // the band's width on the canvas
	// A plain band (the title's flat backdrop): the side takes its colour,
	// so a stray mark or the picture's edge line is not repeated across it.
	if tex == host.texture {
		pix := frame_pixels()
		fw, fh := frame_size()
		for side in 0 ..< 2 {
			x0 := side == 0 ? i32(0) : fw - band
			if c, plain := band_plain(pix, fw, fh, x0, band); plain {
				sdl.SetRenderDrawColor(host.renderer, u8(c >> 16), u8(c >> 8), u8(c), 255)
				r := side == 0 ? sdl.Rect{0, 0, g.x, WINDOW_H} : sdl.Rect{g.x + g.w, 0, canvas_w - g.x - g.w, WINDOW_H}
				sdl.RenderFillRect(host.renderer, &r)
			} else {
				edge_copies(tex, src, g, band, band_w, side)
			}
		}
		return
	}
	edge_copies(tex, src, g, band, band_w, 0)
	edge_copies(tex, src, g, band, band_w, 1)
}

// The band of columns x0 .. x0 + w - 1 of a w x h picture: its mean colour,
// and whether all but a few of its pixels are close to it.
@(private)
band_plain :: proc(pix: []u32, fw, fh, x0, w: i32) -> (mean: u32, plain: bool) #no_bounds_check {
	if len(pix) < int(fw * fh) || fh <= 0 {
		return 0, false
	}
	sum: [3]i64
	n: i64
	for y := i32(0); y < fh; y += 2 {
		for x in x0 ..< x0 + w {
			c := pix[y * fw + x]
			sum += {i64(c >> 16 & 255), i64(c >> 8 & 255), i64(c & 255)}
			n += 1
		}
	}
	m := [3]i64{sum[0] / n, sum[1] / n, sum[2] / n}
	off: i64 = 0
	for y := i32(0); y < fh; y += 2 {
		for x in x0 ..< x0 + w {
			c := pix[y * fw + x]
			d := abs(i64(c >> 16 & 255) - m[0]) + abs(i64(c >> 8 & 255) - m[1]) + abs(i64(c & 255) - m[2])
			if d > 36 {
				off += 1
			}
		}
	}
	return u32(m[0]) << 16 | u32(m[1]) << 8 | u32(m[2]), off * 100 < n * 4
}

// The picture's outer band on one side (0 left, 1 right), mirrored back and
// forth out to the window's edge.
@(private)
edge_copies :: proc(tex: ^sdl.Texture, src: sdl.Rect, g: sdl.Rect, band, band_w: i32, side: int) {
	left_src := sdl.Rect{src.x, src.y, band, src.h}
	right_src := sdl.Rect{src.x + src.w - band, src.y, band, src.h}
	for n: i32 = 0; n * band_w < g.x; n += 1 {
		// Copy n outward from the picture: odd copies are mirrored.
		flip: sdl.RendererFlip = n % 2 == 0 ? .HORIZONTAL : .NONE
		if side == 0 {
			l := sdl.Rect{g.x - (n + 1) * band_w, 0, band_w, WINDOW_H}
			sdl.RenderCopyEx(host.renderer, tex, &left_src, &l, 0, nil, flip)
		} else {
			r := sdl.Rect{g.x + g.w + n * band_w, 0, band_w, WINDOW_H}
			sdl.RenderCopyEx(host.renderer, tex, &right_src, &r, 0, nil, flip)
		}
	}
}

// A menu's backdrop drawn on its own (render.backdrop_pix): the sides show
// it mirrored from inside its frame (BACKDROP_FRAME columns in), so its
// ornament runs on out of the picture with no window or text in it.
@(private)
backdrop: struct {
	tex:    ^sdl.Texture,
	failed: bool,
	have:   bool, // a backdrop drawn in the last BACKDROP_HOLD vblanks
	at:     u64, // the vblank (cpu.presents) one was last drawn
}

// The game draws a menu's backdrop on every other vblank: the last one drawn
// stays this many vblanks, so the sides do not blink.
@(private)
BACKDROP_HOLD :: 6

@(private)
BACKDROP_FRAME :: 16

// Upload a backdrop drawn since the last frame; reports whether there is one.
@(private)
backdrop_update :: proc() -> bool {
	if render.backdrop_drawn == 0 {
		backdrop.have = backdrop.have && cpu.presents - backdrop.at < BACKDROP_HOLD
		return backdrop.have
	}
	backdrop.at = cpu.presents
	render.backdrop_drawn = 0
	if backdrop.tex == nil && !backdrop.failed {
		backdrop.tex = sdl.CreateTexture(host.renderer, .ARGB8888, .STREAMING, render.BACKDROP_W, render.BACKDROP_H)
		backdrop.failed = backdrop.tex == nil
	}
	if backdrop.failed {
		return false
	}
	sdl.UpdateTexture(backdrop.tex, nil, &render.backdrop_pix[0], render.BACKDROP_W * 4)
	render.backdrop_pix = {}
	backdrop.have = true
	return true
}

@(private)
backdrop_fill :: proc(g: sdl.Rect) -> bool {
	if !window.paused {
		backdrop_update()
	}
	if !backdrop.have {
		return false
	}
	mode: sdl.ScaleMode = window.opts.filter == .Linear ? .Linear : .Nearest
	sdl.SetTextureScaleMode(backdrop.tex, mode)
	// The side's width in backdrop pixels (a 320-wide frame shown 640 wide).
	w := min(g.x * render.BACKDROP_W / WINDOW_W, render.BACKDROP_W - BACKDROP_FRAME)
	left_src := sdl.Rect{BACKDROP_FRAME, 0, w, render.BACKDROP_H}
	right_src := sdl.Rect{render.BACKDROP_W - BACKDROP_FRAME - w, 0, w, render.BACKDROP_H}
	left := sdl.Rect{0, 0, g.x, WINDOW_H}
	right := sdl.Rect{g.x + g.w, 0, canvas_w - g.x - g.w, WINDOW_H}
	sdl.RenderCopyEx(host.renderer, backdrop.tex, &left_src, &left, 0, nil, .HORIZONTAL)
	sdl.RenderCopyEx(host.renderer, backdrop.tex, &right_src, &right, 0, nil, .HORIZONTAL)
	return true
}

// Width of the picture's outer band mirrored into the sides, in PS1 pixels
// of a 320-wide frame.
@(private)
EDGE_BAND :: 16

// The window's picture under the on-screen display.
@(private)
compose :: proc() {
	sdl.SetRenderDrawColor(host.renderer, 0, 0, 0, 255)
	sdl.RenderClear(host.renderer)
	dst := picture_rect()
	if host.holding {
		sdl.SetTextureAlphaMod(host.held, 255)
		edges_fill(host.held, host.held_area)
		sdl.RenderCopy(host.renderer, host.held, &host.held_area, &dst)
	} else if gpu.display.enabled && gpu.display.w > 0 && gpu.display.h > 0 {
		fw, fh := frame_size()
		src := sdl.Rect{0, 0, fw, fh}
		sdl.SetTextureAlphaMod(host.texture, 255)
		edges_fill(host.texture, src)
		if hd := movie_hd_texture(); hd != nil {
			sdl.RenderCopy(host.renderer, hd, nil, &dst)
		} else {
			sdl.RenderCopy(host.renderer, host.texture, &src, &dst)
		}
		if host.fade > 0 {
			// Eased both ends (smoothstep), so neither picture pops.
			t := f32(host.fade) / (HOLD_FADE + 1)
			sdl.SetTextureAlphaMod(host.held, u8(255 * t * t * (3 - 2 * t)))
			sdl.RenderCopy(host.renderer, host.held, &host.held_area, &dst)
		}
	}
	if window.paused && !photo_mode {
		sdl.SetRenderDrawColor(host.renderer, 0, 0, 0, PAUSE_DIM)
		sdl.RenderFillRect(host.renderer, nil)
	}
}

// Debug aid for DUMP_WINDOW: save the window's back buffer, as drawn
// with every option, to <DUMP>/<kind>_<presents>.ppm.
@(private)
dump_window_picture :: proc(kind: string) {
	pix, w, h, ok := window_pixels()
	if !ok {
		return
	}
	core.dump_ppm(kind, cpu.presents, int(w), int(h), pix)
}

// The window's back buffer as tightly packed RGB888, in temp memory.
@(private)
window_pixels :: proc() -> (pix: []u8, w, h: i32, ok: bool) {
	if sdl.GetRendererOutputSize(host.renderer, &w, &h) != 0 {
		fmt.eprintln("SDL_GetRendererOutputSize:", sdl.GetError())
		return
	}
	pix = make([]u8, int(w * h * 3), context.temp_allocator)
	if sdl.RenderReadPixels(host.renderer, nil, u32(sdl.PixelFormatEnum.RGB24), raw_data(pix), w * 3) != 0 {
		fmt.eprintln("SDL_RenderReadPixels:", sdl.GetError())
		return
	}
	return pix, w, h, true
}

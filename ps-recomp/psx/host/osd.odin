// Host on-screen display: short-lived notices (toasts) and a label drawn
// over the game picture in the 640x480 logical canvas, and the paging of a
// panel that a feature draws in the game's own picture.
//
// The game never sees any of it. Text is rendered with an 8x8 bitmap font
// into a streaming texture that is rebuilt only when the text changes or a
// toast expires. Toasts expire on real time (SDL ticks): they are host UI,
// not game logic, so the emulated frame rate does not matter to them.
//
// The panel exists only while a feature gives it pages (osd_panel_pages).
// The feature shows and hides it (osd_toggle_panel), draws the page shown
// (osd_panel_shown, osd_panel_page) and steps the pages (osd_panel_step). While
// it is up the game sees no pad buttons (pad_game). A label is one line at a
// chosen spot, such as a button hint inside a game screen. The inset is a small
// picture a feature paints itself (osd_inset_pixels, then osd_inset_changed)
// and shows at a canvas spot. The overlay is a whole-canvas picture painted the
// same way, drawn over all of it (the map editor's cursor and text).
package psx_host

import "core:fmt"
import sdl "vendor:sdl2"

import "ps:core"

// Longest line, in characters; longer text is cut at this width.
OSD_COLS :: 72
@(private)
OSD_TOASTS :: 4
// Real time a toast stays on screen.
@(private)
OSD_TOAST_MS :: 6000

@(private)
GLYPH :: 8
@(private)
LINE_H :: 10
@(private)
OSD_MARGIN :: 8
@(private)
OSD_PAD :: 4

@(private)
OSD_TEXT :: 0xffffffff // ARGB
@(private)
OSD_BACK :: 0xc0000000

@(private)
Osd_Line :: struct {
	text: [OSD_COLS]u8,
	len:  int,
}

@(private)
Osd_Toast :: struct {
	line:    Osd_Line,
	expires: u32, // SDL ticks
}

@(private)
osd: struct {
	tex:         ^Canvas_Tex,
	failed:      bool,
	pixels:      [WINDOW_W * WINDOW_H]u32,
	toasts:      [OSD_TOASTS]Osd_Toast,
	toast_count: int,
	label:       Osd_Line,
	label_at:    [2]int, // canvas position of the label text
	dirty:       bool,
	// Toasts on their own small texture, drawn at OSD_SMALL size in the
	// window's bottom-left corner (not the 4:3 picture's).
	toast_tex:    ^Canvas_Tex,
	toast_pixels: [TOAST_W * TOAST_H]u32,
	toast_dirty:  bool,
}

// Corner text (FPS, timer, toasts) is drawn at 1/OSD_SMALL of the canvas's
// pixel size, so it stays small in a large window.
@(private)
OSD_SMALL :: 2
@(private)
TOAST_W :: OSD_COLS * GLYPH + 2 * OSD_PAD
@(private)
TOAST_LINE :: LINE_H + 2 * OSD_PAD
@(private)
TOAST_H :: OSD_TOASTS * TOAST_LINE

// The inset's side, in canvas pixels.
OSD_INSET :: 112

// The inset picture, ARGB; the feature that owns it paints it and calls
// osd_inset_changed. Shown at osd_inset_at (canvas top-left) while
// osd_inset_shown, at osd_inset_opacity (0..1).
osd_inset_pixels: [OSD_INSET * OSD_INSET]u32
osd_inset_at: [2]int
osd_inset_shown := false
osd_inset_opacity: f32 = 1

@(private)
inset: struct {
	tex:    ^Canvas_Tex,
	failed: bool,
	dirty:  bool,
}

// The overlay picture, ARGB over the whole canvas; the feature that owns it
// paints it and calls osd_overlay_changed. Shown while osd_overlay_shown.
osd_overlay_pixels: [WINDOW_W * WINDOW_H]u32
osd_overlay_shown := false

@(private)
overlay: struct {
	tex:    ^Canvas_Tex,
	failed: bool,
	dirty:  bool,
}

// The menu picture: like the overlay but MENU_SCALE times the canvas's size,
// so a menu's text stays sharp in a large window; drawn over everything,
// smoothed down to the window. Shown while menu_shown.
MENU_SCALE :: 2
MENU_W :: WINDOW_W * MENU_SCALE
MENU_H :: WINDOW_H * MENU_SCALE
menu_pixels: [MENU_W * MENU_H]u32
menu_shown := false
// Draw the menu picture against the canvas's right edge instead of centred
// (a corner prompt then sits in the window's corner on a wide window).
menu_align_right := false
// Where the menu picture is drawn, moved from its place (canvas pixels): the
// Painel dragged by its title bar, past the 4:3 picture on a wide window.
menu_offset: [2]i32

@(private)
menu_layer: struct {
	tex:    ^Canvas_Tex,
	failed: bool,
	dirty:  bool,
}

// Upload the menu picture on the next draw.
menu_changed :: proc() {
	menu_layer.dirty = true
}

@(private)
menu_layer_draw :: proc() {
	if !menu_shown || menu_layer.failed {
		return
	}
	if menu_layer.tex == nil {
		menu_layer.tex = canvas_tex_create(MENU_W, MENU_H, .ARGB8888)
		if menu_layer.tex == nil {
			fmt.eprintln("osd: cannot create menu texture, menu disabled")
			menu_layer.failed = true
			return
		}
		canvas_tex_linear(menu_layer.tex, true)
		menu_layer.dirty = true
	}
	if menu_layer.dirty {
		canvas_tex_update(menu_layer.tex, nil, &menu_pixels[0], MENU_W * 4)
		menu_layer.dirty = false
	}
	dst := game_rect()
	if menu_align_right {
		dst.x = canvas_w - WINDOW_W
	}
	dst.x += menu_offset.x
	dst.y += menu_offset.y
	canvas_copy(menu_layer.tex, nil, &dst)
}

// Show the pictures presented per second (real time) in the top-right corner.
fps_shown := false

@(private)
fps: struct {
	since:  u32, // SDL ticks the count started
	frames: int,
	line:   Osd_Line,
}

// Count a presented picture; once a second the shown number changes.
@(private)
fps_count :: proc() {
	if !fps_shown {
		if fps.line.len > 0 {
			fps.line = {}
			osd.dirty = true
		}
		return
	}
	now := sdl.GetTicks()
	if !window.paused {
		fps.frames += 1
	}
	if now - fps.since >= 1000 {
		rate := f64(fps.frames) * 1000 / f64(now - fps.since)
		osd.dirty |= osd_line_set(&fps.line, fmt.tprintf("%.0f FPS", rate))
		fps.frames = 0
		fps.since = now
	}
}

// The in-game timer (qol/timer.odin) in the top-left corner; empty hides it.
@(private)
timer_line: Osd_Line

osd_timer_set :: proc(text: string) {
	osd.dirty |= osd_line_set(&timer_line, text)
}

// Pages of the panel; a feature that draws one sets this. 0 = no panel.
osd_panel_pages := 0
osd_panel_shown := false
osd_panel_page := 0 // the page shown while osd_panel_shown

// Show one line with its text's top-left corner at canvas (x, y); empty text
// hides it. Cheap when nothing changed.
osd_set_label :: proc(text: string, x, y: int) {
	changed := osd_line_set(&osd.label, text)
	changed |= osd.label_at != {x, y}
	osd.label_at = {x, y}
	osd.dirty |= changed
}

// Show a notice for OSD_TOAST_MS; the oldest goes when all slots are used.
osd_toast :: proc(text: string) {
	if osd.toast_count == OSD_TOASTS {
		copy(osd.toasts[:], osd.toasts[1:])
		osd.toast_count -= 1
	}
	t := &osd.toasts[osd.toast_count]
	osd_line_set(&t.line, text)
	t.expires = sdl.GetTicks() + OSD_TOAST_MS
	osd.toast_count += 1
	osd.toast_dirty = true
	if .Game in core.trace.active {
		core.tracef(.Game, "osd toast: %s", text)
	}
}

// Show or hide the panel; it opens on the page last shown.
osd_toggle_panel :: proc() {
	if osd_panel_shown {
		osd_hide_panel()
	} else {
		osd_panel_shown = osd_panel_pages > 0
	}
}

// Upload the overlay picture on the next draw.
osd_overlay_changed :: proc() {
	overlay.dirty = true
}

// Upload the inset picture on the next draw.
osd_inset_changed :: proc() {
	inset.dirty = true
}

// Draw glyph `ch` into an ARGB picture `stride` pixels wide, top-left at
// (x, y), clipped to the picture.
osd_put_glyph :: proc(pixels: []u32, stride: int, ch: u8, x, y: int, color: u32) {
	if ch < 32 || ch > 126 {
		return
	}
	rows := len(pixels) / stride
	for bits, row in FONT8X8[ch - 32] {
		py := y + row
		for col in 0 ..< GLYPH {
			px := x + col
			if bits & (1 << u8(col)) != 0 && px >= 0 && px < stride && py >= 0 && py < rows {
				pixels[py * stride + px] = color
			}
		}
	}
}

// Hide the panel. The buttons held now stay hidden from the game until
// released (pad_game), so a press that hides the panel does not reach it.
osd_hide_panel :: proc() {
	if osd_panel_shown {
		input.blocked |= pad_buttons()
	}
	osd_panel_shown = false
}

// Turn the shown panel by `by` pages, wrapping around.
osd_panel_step :: proc(by: int) {
	if osd_panel_shown && osd_panel_pages > 0 {
		osd_panel_page = (osd_panel_page + by) %% osd_panel_pages
	}
}

// Store text in a line; reports whether it differs from before.
@(private)
osd_line_set :: proc(l: ^Osd_Line, text: string) -> bool {
	n := min(len(text), OSD_COLS)
	if n == l.len && string(l.text[:n]) == text[:n] {
		return false
	}
	copy(l.text[:], text[:n])
	l.len = n
	return true
}

// Drop expired toasts.
@(private)
osd_expire :: proc() {
	now := sdl.GetTicks()
	kept := 0
	for i in 0 ..< osd.toast_count {
		if i32(osd.toasts[i].expires - now) > 0 {
			osd.toasts[kept] = osd.toasts[i]
			kept += 1
		}
	}
	osd.toast_dirty |= kept != osd.toast_count
	osd.toast_count = kept
}

// Draw the label and toasts over the canvas; called by draw().
@(private)
osd_draw :: proc() {
	if photo_mode {
		menu_layer_draw()
		return
	}
	inset_draw()
	overlay_draw()
	defer menu_layer_draw()
	osd_expire()
	fps_count()
	// The FPS counter and the timer keep to the window's corners (beyond the
	// 4:3 picture on a wide window), each on its own small texture.
	corner_draw(&corners[0], timer_line, false)
	corner_draw(&corners[1], fps.line, true)
	toasts_draw()
	shown := osd.label.len > 0
	if !shown || osd.failed {
		return
	}
	if osd.tex == nil && !osd_create() {
		return
	}
	if osd.dirty {
		osd_render()
		canvas_tex_update(osd.tex, nil, &osd.pixels[0], WINDOW_W * 4)
		osd.dirty = false
	}
	dst := game_rect()
	canvas_copy(osd.tex, nil, &dst)
}

@(private)
inset_draw :: proc() {
	if !osd_inset_shown || inset.failed {
		return
	}
	if inset.tex == nil {
		inset.tex = canvas_tex_create(OSD_INSET, OSD_INSET, .ARGB8888)
		if inset.tex == nil {
			fmt.eprintln("osd: cannot create inset texture, inset disabled")
			inset.failed = true
			return
		}
		inset.dirty = true
	}
	if inset.dirty {
		canvas_tex_update(inset.tex, nil, &osd_inset_pixels[0], OSD_INSET * 4)
		inset.dirty = false
	}
	// In widescreen the inset keeps to its side of the whole canvas.
	x := game_rect().x + i32(osd_inset_at.x)
	if widescreen {
		x = osd_inset_at.x < WINDOW_W / 2 ? i32(osd_inset_at.x) : canvas_w - WINDOW_W + i32(osd_inset_at.x)
	}
	dst := sdl.Rect{x, i32(osd_inset_at.y), OSD_INSET, OSD_INSET}
	canvas_tex_alpha(inset.tex, u8(255 * clamp(osd_inset_opacity, 0, 1)))
	canvas_copy(inset.tex, nil, &dst)
}

@(private)
overlay_draw :: proc() {
	if !osd_overlay_shown || overlay.failed {
		return
	}
	if overlay.tex == nil {
		overlay.tex = canvas_tex_create(WINDOW_W, WINDOW_H, .ARGB8888)
		if overlay.tex == nil {
			fmt.eprintln("osd: cannot create overlay texture, overlay disabled")
			overlay.failed = true
			return
		}
		overlay.dirty = true
	}
	if overlay.dirty {
		canvas_tex_update(overlay.tex, nil, &osd_overlay_pixels[0], WINDOW_W * 4)
		overlay.dirty = false
	}
	dst := game_rect()
	canvas_copy(overlay.tex, nil, &dst)
}

@(private)
osd_create :: proc() -> bool {
	osd.tex = canvas_tex_create(WINDOW_W, WINDOW_H, .ARGB8888)
	if osd.tex == nil {
		fmt.eprintln("osd: cannot create texture, on-screen text disabled")
		osd.failed = true
		return false
	}
	osd.dirty = true
	return true
}

@(private)
osd_render :: proc() {
	osd.pixels = {}
	if osd.label.len > 0 {
		osd_block({osd.label}, osd.label_at.x, osd.label_at.y)
	}
}

// The toasts, oldest on top, in the window's bottom-left corner.
@(private)
toasts_draw :: proc() {
	if osd.toast_count == 0 || osd.failed {
		return
	}
	if osd.toast_tex == nil {
		osd.toast_tex = canvas_tex_create(TOAST_W, TOAST_H, .ARGB8888)
		if osd.toast_tex == nil {
			osd.failed = true
			return
		}
		canvas_tex_linear(osd.toast_tex, true)
		osd.toast_dirty = true
	}
	if osd.toast_dirty {
		osd.toast_pixels = {}
		for i in 0 ..< osd.toast_count {
			l := osd.toasts[i].line
			w := l.len * GLYPH + 2 * OSD_PAD
			y0 := i * TOAST_LINE
			for y in 0 ..< TOAST_LINE - 2 {
				for x in 0 ..< w {
					osd.toast_pixels[(y0 + y) * TOAST_W + x] = OSD_BACK
				}
			}
			for k in 0 ..< l.len {
				osd_put_glyph(osd.toast_pixels[:], TOAST_W, l.text[k], OSD_PAD + k * GLYPH, y0 + OSD_PAD, OSD_TEXT)
			}
		}
		canvas_tex_update(osd.toast_tex, nil, &osd.toast_pixels[0], TOAST_W * 4)
		osd.toast_dirty = false
	}
	h := i32(osd.toast_count * TOAST_LINE)
	src := sdl.Rect{0, 0, TOAST_W, h}
	m := i32(OSD_MARGIN / OSD_SMALL)
	dst := sdl.Rect{m, WINDOW_H - m - h / OSD_SMALL, TOAST_W / OSD_SMALL, h / OSD_SMALL}
	canvas_copy(osd.toast_tex, &src, &dst)
}

// A one-line text in a corner of the whole canvas, on its own texture.
@(private)
CORNER_W :: OSD_COLS * GLYPH + 2 * OSD_PAD
@(private)
CORNER_H :: GLYPH + 2 * OSD_PAD

@(private)
Corner :: struct {
	tex:    ^Canvas_Tex,
	failed: bool,
	shown:  Osd_Line, // the text now on the texture
	pixels: [CORNER_W * CORNER_H]u32,
}

@(private)
corners: [2]Corner

@(private)
corner_draw :: proc(c: ^Corner, line: Osd_Line, right: bool) {
	if line.len == 0 || c.failed {
		return
	}
	if c.tex == nil {
		c.tex = canvas_tex_create(CORNER_W, CORNER_H, .ARGB8888)
		if c.tex == nil {
			c.failed = true
			return
		}
		canvas_tex_linear(c.tex, true)
		c.shown = {}
	}
	w := line.len * GLYPH + 2 * OSD_PAD
	if c.shown.len != line.len || c.shown.text != line.text {
		c.shown = line
		c.pixels = {}
		for y in 0 ..< CORNER_H {
			for x in 0 ..< w {
				c.pixels[y * CORNER_W + x] = OSD_BACK
			}
		}
		for k in 0 ..< line.len {
			osd_put_glyph(c.pixels[:], CORNER_W, line.text[k], OSD_PAD + k * GLYPH, OSD_PAD, OSD_TEXT)
		}
		canvas_tex_update(c.tex, nil, &c.pixels[0], CORNER_W * 4)
	}
	g := game_rect()
	x0, x1 := i32(0), canvas_w
	m := i32(OSD_MARGIN / OSD_SMALL)
	sw := i32(w / OSD_SMALL)
	x := right ? x1 - m - sw : x0 + m
	src := sdl.Rect{0, 0, i32(w), CORNER_H}
	dst := sdl.Rect{x, g.y + m, sw, CORNER_H / OSD_SMALL}
	canvas_copy(c.tex, &src, &dst)
}

// Text lines on a dark box whose top-left text corner is (x, y).
@(private)
osd_block :: proc(lines: []Osd_Line, x, y: int) {
	w := 0
	for l in lines {
		w = max(w, l.len * GLYPH)
	}
	osd_fill(x - OSD_PAD, y - OSD_PAD, w + 2 * OSD_PAD, len(lines) * LINE_H + 2 * OSD_PAD - (LINE_H - GLYPH), OSD_BACK)
	for l, i in lines {
		for k in 0 ..< l.len {
			osd_glyph(l.text[k], x + k * GLYPH, y + i * LINE_H)
		}
	}
}

@(private)
osd_fill :: proc(x, y, w, h: int, color: u32) {
	x0, y0 := max(x, 0), max(y, 0)
	x1, y1 := min(x + w, WINDOW_W), min(y + h, WINDOW_H)
	for row in y0 ..< y1 {
		for col in x0 ..< x1 {
			osd.pixels[row * WINDOW_W + col] = color
		}
	}
}

@(private)
osd_glyph :: proc(ch: u8, x, y: int) {
	osd_put_glyph(osd.pixels[:], WINDOW_W, ch, x, y, OSD_TEXT)
}

// ASCII 32..126, one byte per row, bit 0 = leftmost pixel. Public-domain
// font8x8_basic (https://github.com/dhepper/font8x8).
@(private)
FONT8X8 := [95][8]u8 {
	{0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00}, // ' '
	{0x18, 0x3c, 0x3c, 0x18, 0x18, 0x00, 0x18, 0x00}, // '!'
	{0x36, 0x36, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00}, // '"'
	{0x36, 0x36, 0x7f, 0x36, 0x7f, 0x36, 0x36, 0x00}, // '#'
	{0x0c, 0x3e, 0x03, 0x1e, 0x30, 0x1f, 0x0c, 0x00}, // '$'
	{0x00, 0x63, 0x33, 0x18, 0x0c, 0x66, 0x63, 0x00}, // '%'
	{0x1c, 0x36, 0x1c, 0x6e, 0x3b, 0x33, 0x6e, 0x00}, // '&'
	{0x06, 0x06, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00}, // "'"
	{0x18, 0x0c, 0x06, 0x06, 0x06, 0x0c, 0x18, 0x00}, // '('
	{0x06, 0x0c, 0x18, 0x18, 0x18, 0x0c, 0x06, 0x00}, // ')'
	{0x00, 0x66, 0x3c, 0xff, 0x3c, 0x66, 0x00, 0x00}, // '*'
	{0x00, 0x0c, 0x0c, 0x3f, 0x0c, 0x0c, 0x00, 0x00}, // '+'
	{0x00, 0x00, 0x00, 0x00, 0x00, 0x0c, 0x0c, 0x06}, // ','
	{0x00, 0x00, 0x00, 0x3f, 0x00, 0x00, 0x00, 0x00}, // '-'
	{0x00, 0x00, 0x00, 0x00, 0x00, 0x0c, 0x0c, 0x00}, // '.'
	{0x60, 0x30, 0x18, 0x0c, 0x06, 0x03, 0x01, 0x00}, // '/'
	{0x3e, 0x63, 0x73, 0x7b, 0x6f, 0x67, 0x3e, 0x00}, // '0'
	{0x0c, 0x0e, 0x0c, 0x0c, 0x0c, 0x0c, 0x3f, 0x00}, // '1'
	{0x1e, 0x33, 0x30, 0x1c, 0x06, 0x33, 0x3f, 0x00}, // '2'
	{0x1e, 0x33, 0x30, 0x1c, 0x30, 0x33, 0x1e, 0x00}, // '3'
	{0x38, 0x3c, 0x36, 0x33, 0x7f, 0x30, 0x78, 0x00}, // '4'
	{0x3f, 0x03, 0x1f, 0x30, 0x30, 0x33, 0x1e, 0x00}, // '5'
	{0x1c, 0x06, 0x03, 0x1f, 0x33, 0x33, 0x1e, 0x00}, // '6'
	{0x3f, 0x33, 0x30, 0x18, 0x0c, 0x0c, 0x0c, 0x00}, // '7'
	{0x1e, 0x33, 0x33, 0x1e, 0x33, 0x33, 0x1e, 0x00}, // '8'
	{0x1e, 0x33, 0x33, 0x3e, 0x30, 0x18, 0x0e, 0x00}, // '9'
	{0x00, 0x0c, 0x0c, 0x00, 0x00, 0x0c, 0x0c, 0x00}, // ':'
	{0x00, 0x0c, 0x0c, 0x00, 0x00, 0x0c, 0x0c, 0x06}, // ';'
	{0x18, 0x0c, 0x06, 0x03, 0x06, 0x0c, 0x18, 0x00}, // '<'
	{0x00, 0x00, 0x3f, 0x00, 0x00, 0x3f, 0x00, 0x00}, // '='
	{0x06, 0x0c, 0x18, 0x30, 0x18, 0x0c, 0x06, 0x00}, // '>'
	{0x1e, 0x33, 0x30, 0x18, 0x0c, 0x00, 0x0c, 0x00}, // '?'
	{0x3e, 0x63, 0x7b, 0x7b, 0x7b, 0x03, 0x1e, 0x00}, // '@'
	{0x0c, 0x1e, 0x33, 0x33, 0x3f, 0x33, 0x33, 0x00}, // 'A'
	{0x3f, 0x66, 0x66, 0x3e, 0x66, 0x66, 0x3f, 0x00}, // 'B'
	{0x3c, 0x66, 0x03, 0x03, 0x03, 0x66, 0x3c, 0x00}, // 'C'
	{0x1f, 0x36, 0x66, 0x66, 0x66, 0x36, 0x1f, 0x00}, // 'D'
	{0x7f, 0x06, 0x06, 0x3e, 0x06, 0x06, 0x7f, 0x00}, // 'E'
	{0x7f, 0x06, 0x06, 0x3e, 0x06, 0x06, 0x06, 0x00}, // 'F'
	{0x3c, 0x66, 0x03, 0x03, 0x73, 0x66, 0x7c, 0x00}, // 'G'
	{0x33, 0x33, 0x33, 0x3f, 0x33, 0x33, 0x33, 0x00}, // 'H'
	{0x1e, 0x0c, 0x0c, 0x0c, 0x0c, 0x0c, 0x1e, 0x00}, // 'I'
	{0x78, 0x30, 0x30, 0x30, 0x33, 0x33, 0x1e, 0x00}, // 'J'
	{0x67, 0x66, 0x36, 0x1e, 0x36, 0x66, 0x67, 0x00}, // 'K'
	{0x06, 0x06, 0x06, 0x06, 0x06, 0x06, 0x7f, 0x00}, // 'L'
	{0x63, 0x77, 0x7f, 0x7f, 0x6b, 0x63, 0x63, 0x00}, // 'M'
	{0x63, 0x67, 0x6f, 0x7b, 0x73, 0x63, 0x63, 0x00}, // 'N'
	{0x1c, 0x36, 0x63, 0x63, 0x63, 0x36, 0x1c, 0x00}, // 'O'
	{0x3f, 0x66, 0x66, 0x3e, 0x06, 0x06, 0x06, 0x00}, // 'P'
	{0x1e, 0x33, 0x33, 0x33, 0x3b, 0x1e, 0x38, 0x00}, // 'Q'
	{0x3f, 0x66, 0x66, 0x3e, 0x36, 0x66, 0x67, 0x00}, // 'R'
	{0x1e, 0x33, 0x07, 0x0e, 0x38, 0x33, 0x1e, 0x00}, // 'S'
	{0x3f, 0x2d, 0x0c, 0x0c, 0x0c, 0x0c, 0x1e, 0x00}, // 'T'
	{0x33, 0x33, 0x33, 0x33, 0x33, 0x33, 0x3f, 0x00}, // 'U'
	{0x33, 0x33, 0x33, 0x33, 0x33, 0x1e, 0x0c, 0x00}, // 'V'
	{0x63, 0x63, 0x63, 0x6b, 0x7f, 0x77, 0x63, 0x00}, // 'W'
	{0x63, 0x63, 0x36, 0x1c, 0x1c, 0x36, 0x63, 0x00}, // 'X'
	{0x33, 0x33, 0x33, 0x1e, 0x0c, 0x0c, 0x1e, 0x00}, // 'Y'
	{0x7f, 0x63, 0x31, 0x18, 0x4c, 0x66, 0x7f, 0x00}, // 'Z'
	{0x1e, 0x06, 0x06, 0x06, 0x06, 0x06, 0x1e, 0x00}, // '['
	{0x03, 0x06, 0x0c, 0x18, 0x30, 0x60, 0x40, 0x00}, // '\\'
	{0x1e, 0x18, 0x18, 0x18, 0x18, 0x18, 0x1e, 0x00}, // ']'
	{0x08, 0x1c, 0x36, 0x63, 0x00, 0x00, 0x00, 0x00}, // '^'
	{0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xff}, // '_'
	{0x0c, 0x0c, 0x18, 0x00, 0x00, 0x00, 0x00, 0x00}, // '`'
	{0x00, 0x00, 0x1e, 0x30, 0x3e, 0x33, 0x6e, 0x00}, // 'a'
	{0x07, 0x06, 0x06, 0x3e, 0x66, 0x66, 0x3b, 0x00}, // 'b'
	{0x00, 0x00, 0x1e, 0x33, 0x03, 0x33, 0x1e, 0x00}, // 'c'
	{0x38, 0x30, 0x30, 0x3e, 0x33, 0x33, 0x6e, 0x00}, // 'd'
	{0x00, 0x00, 0x1e, 0x33, 0x3f, 0x03, 0x1e, 0x00}, // 'e'
	{0x1c, 0x36, 0x06, 0x0f, 0x06, 0x06, 0x0f, 0x00}, // 'f'
	{0x00, 0x00, 0x6e, 0x33, 0x33, 0x3e, 0x30, 0x1f}, // 'g'
	{0x07, 0x06, 0x36, 0x6e, 0x66, 0x66, 0x67, 0x00}, // 'h'
	{0x0c, 0x00, 0x0e, 0x0c, 0x0c, 0x0c, 0x1e, 0x00}, // 'i'
	{0x30, 0x00, 0x30, 0x30, 0x30, 0x33, 0x33, 0x1e}, // 'j'
	{0x07, 0x06, 0x66, 0x36, 0x1e, 0x36, 0x67, 0x00}, // 'k'
	{0x0e, 0x0c, 0x0c, 0x0c, 0x0c, 0x0c, 0x1e, 0x00}, // 'l'
	{0x00, 0x00, 0x33, 0x7f, 0x7f, 0x6b, 0x63, 0x00}, // 'm'
	{0x00, 0x00, 0x1f, 0x33, 0x33, 0x33, 0x33, 0x00}, // 'n'
	{0x00, 0x00, 0x1e, 0x33, 0x33, 0x33, 0x1e, 0x00}, // 'o'
	{0x00, 0x00, 0x3b, 0x66, 0x66, 0x3e, 0x06, 0x0f}, // 'p'
	{0x00, 0x00, 0x6e, 0x33, 0x33, 0x3e, 0x30, 0x78}, // 'q'
	{0x00, 0x00, 0x3b, 0x6e, 0x66, 0x06, 0x0f, 0x00}, // 'r'
	{0x00, 0x00, 0x3e, 0x03, 0x1e, 0x30, 0x1f, 0x00}, // 's'
	{0x08, 0x0c, 0x3e, 0x0c, 0x0c, 0x2c, 0x18, 0x00}, // 't'
	{0x00, 0x00, 0x33, 0x33, 0x33, 0x33, 0x6e, 0x00}, // 'u'
	{0x00, 0x00, 0x33, 0x33, 0x33, 0x1e, 0x0c, 0x00}, // 'v'
	{0x00, 0x00, 0x63, 0x6b, 0x7f, 0x7f, 0x36, 0x00}, // 'w'
	{0x00, 0x00, 0x63, 0x36, 0x1c, 0x36, 0x63, 0x00}, // 'x'
	{0x00, 0x00, 0x33, 0x33, 0x33, 0x3e, 0x30, 0x1f}, // 'y'
	{0x00, 0x00, 0x3f, 0x19, 0x0c, 0x26, 0x3f, 0x00}, // 'z'
	{0x38, 0x0c, 0x0c, 0x07, 0x0c, 0x0c, 0x38, 0x00}, // '{'
	{0x18, 0x18, 0x18, 0x00, 0x18, 0x18, 0x18, 0x00}, // '|'
	{0x07, 0x0c, 0x0c, 0x38, 0x0c, 0x0c, 0x07, 0x00}, // '}'
	{0x6e, 0x3b, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00}, // '~'
}

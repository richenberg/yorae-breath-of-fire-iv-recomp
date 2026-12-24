// The Painel: the config's options in an overlay over the held game picture,
// open anywhere (field, battle, scenes) with F1, or the controller's Guide
// button or L3 (left stick click).
// While it is open the game is paused (host.menu_set); it lists the same
// option table as the Setting screen's Extras and Screen pages and the game's
// Options screen (options.odin), so a change made in one shows in the other.
// It regroups that table into a few tabs (Graphics, Gameplay, Battle,
// Controls, Accessibility, Guide), each split into headed sections.
//
// It is host-side drawing, in the 8x8 OSD font on the 640x480 overlay, since
// the game's own window and text routines only run while the game does.
//
// Pad: L1/R1 (or L2/R2) turn the tabs, Up/Down choose a row, Left/Right
// change it (Cross changes nothing), Square resets the row to its default,
// Triangle resets the tab; Circle, Start or F1 close it, writing the changed
// options to the config file. Keyboard: the pad's keys (Q and R turn the
// tabs), plus PageUp/PageDown and 1-6. Mouse: click a tab, a row (left raises
// or flips, right lowers) or a button; the wheel scrolls the rows, and the
// scrollbar at their right is clicked or dragged.
//
// Debug: BOF4_PAINEL=<tab>[:<present>[:<section>.<key>[*<n>]]] opens it on
// tab n (1-6) at that present (default 120); with an option named, the
// cursor goes to it and the option is raised a few ticks later, n times
// (once by default), as pressing Right on it would, and the Painel closes
// itself after. That is how the live redraw of the held picture is tested
// without a hand on the pad.
package qol

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import sdl "vendor:sdl2"

import "ps:core"
import host "ps:psx/host"

// The config as built in, before the config file: what Reset restores.
@(private)
config_defaults: Config

@(private = "file")
Tab :: enum u8 {
	Picture,
	Display,
	Audio,
	Gameplay,
	Text,
	Controls,
	Access,
	Guide,
	// Shown only with [cheats] enabled (tab_shown).
	Cheats,
}

@(private = "file")
TAB_NAMES := [Tab]string {
	.Picture  = "IMAGEM",
	.Display  = "TELA",
	.Audio    = "SOM",
	.Gameplay = "JOGO",
	.Text     = "TEXTO",
	.Controls = "CONTROLES",
	.Access   = "ACESSIBILIDADE",
	.Guide    = "GUIA",
	.Cheats   = "TRAPAÇAS",
}

@(private = "file")
Slider_Hit :: struct {
	r:      Rect,
	option: int,
	line:   int,
}

@(private = "file")
TABS :: len(Tab)

// Menu ticks (about 16 ms each) before a held direction repeats, then
// between repeats.
@(private = "file")
REPEAT_DELAY :: 18
@(private = "file")
REPEAT_EVERY :: 4

// Layout, in canvas pixels.
@(private = "file")
BOX_W :: host.WINDOW_W - 64
@(private = "file")
BOX_X :: (host.WINDOW_W - BOX_W) / 2
@(private = "file")
BOX_Y :: 16
@(private = "file")
BOX_H :: host.WINDOW_H - 2 * BOX_Y
@(private = "file")
PAD_X :: 16
@(private = "file")
TABS_Y :: BOX_Y + 30
@(private = "file")
ROW_H :: 14
@(private = "file")
ROWS_Y :: BOX_Y + 58
@(private = "file")
ROWS_SHOWN :: 20
@(private = "file")
HELP_Y :: ROWS_Y + ROWS_SHOWN * ROW_H + 6
@(private = "file")
HINT_Y :: BOX_Y + BOX_H - 44
@(private = "file")
BUTTONS_Y :: BOX_Y + BOX_H - 24
@(private = "file")
SLIDER_W :: 72
// The scrollbar: its width, and the gap left between it and the values.
@(private = "file")
SCROLL_W :: 8
@(private = "file")
SCROLL_GAP :: 6

@(private = "file")
COL_BACK :: 0xf0121a18
@(private = "file")
COL_TOP :: 0xff5ac88a // the green line over the box
@(private = "file")
COL_LINE :: 0xff34403c
@(private = "file")
COL_TEXT :: 0xffe4e8e6
@(private = "file")
COL_DIM :: 0xff86928e
@(private = "file")
COL_HEAD :: 0xff5ac88a
@(private = "file")
COL_CURSOR :: 0xff23503a
@(private = "file")
COL_WARN :: 0xffff9a60
@(private = "file")
COL_CHANGED :: 0xffa0f0b8
@(private = "file")
COL_SLIDER :: 0xff5ac88a
@(private = "file")
COL_BUTTON :: 0xff1e2a26

@(private = "file")
Rect :: struct {
	x, y, w, h: int,
}

@(private = "file")
Button :: enum u8 {
	Save_Preset,
	Reset_Row,
	Reset_Tab,
	Close,
}

@(private = "file")
BUTTON_TEXT := [Button]string {
	.Save_Preset = "Salvar predefinição",
	.Reset_Row = "Restaurar opção",
	.Reset_Tab = "Restaurar aba",
	.Close     = "Fechar",
}

// A line of a tab: a section heading, or an option (index into `options`).
@(private = "file")
Line :: struct {
	option: int, // -1 for a heading
	head:   string,
}

// Line.option for a heading, and for the preset row.
@(private = "file")
HEADING_LINE :: -1
@(private = "file")
PRESET_LINE :: -2
@(private = "file")
PICTURE_PRESET_LINE :: -3
// Rows of the cut-content section: the list of what it restores, and the
// state of the scene patch, which is not an option of the port's.
@(private = "file")
INFO_LINE :: -4
@(private = "file")
SCENES_LINE :: -5

@(private = "file")
LINES_MAX :: OPTION_COUNT + 16

@(private = "file")
painel: struct {
	lines:      [Tab][LINES_MAX]Line,
	line_count: [Tab]int,
	tab:        Tab,
	row:        [Tab]int, // the cursor's line on each tab (always an option)
	top:        [Tab]int, // the first line shown on each tab
	changed:    [OPTION_COUNT]bool,
	prev:       u16, // buttons held on the last tick
	repeat_for: int, // ticks the current direction has been held
	guide_held: bool, // the Guide button on the last vblank
	// The cut-content list, open over the rows, scrolled to this line.
	info:       bool,
	info_top:   int,
	f1:         bool, // F1 went down (handled on the next vblank or tick)
	closing:    bool, // a click asked to close (on the next tick)
	tabs:       [Tab]Rect, // where the last draw put each tab
	buttons:    [Button]Rect,
	// The scrollbar the last draw showed (w 0: none): its track, the lines
	// in all and shown, and the pointer's offset in the thumb while dragged.
	bar:        Rect,
	bar_count:  int,
	bar_shown:  int,
	dragging:   bool,
	grab:       int,
	// The box moved by dragging its title bar (canvas pixels), and the drag.
	off_x:      int,
	off_y:      int,
	moving:     bool,
	move_x:     int,
	move_y:     int,
	// The sliders the last draw showed (track rectangles, by option), and
	// the option whose slider the mouse is dragging (-1 none).
	sliders:    [dynamic]Slider_Hit,
	slide:      int,
	// Where the cursor row's "<" was drawn: a click there lowers the value.
	left_arrow: Rect,
	// BOF4_PAINEL: open on this tab at this present (debug).
	debug_tab:  int,
	debug_at:   int,
	// BOF4_PAINEL's third field: the option to raise once the Painel is
	// open ("" for none), the ticks left before it is, and the ticks from
	// there to the Painel closing again (so the run goes on and its
	// output is not lost).
	debug_opt:  string,
	debug_in:   int,
	debug_out:  int,
	next_key:   proc(k: sdl.KeyboardEvent) -> bool,
}

painel_init :: proc() -> bool {
	font_init() or_return
	build_tabs()
	painel.slide = -1
	painel.next_key = host.key_hook
	host.key_hook = painel_key
	host.menu_tick = painel_tick
	host.menu_mouse = painel_mouse
	painel.debug_tab = -1
	if spec, found := os.lookup_env("BOF4_PAINEL", context.temp_allocator); found {
		tab, _, rest := strings.partition(spec, ":")
		at, _, opt := strings.partition(rest, ":")
		n, ok := strconv.parse_int(tab)
		if ok && n >= 1 && n <= TABS {
			painel.debug_tab = n - 1
			painel.debug_at = 120
			if a, ok2 := strconv.parse_int(at); ok2 {
				painel.debug_at = a
			}
			if opt != "" {
				painel.debug_opt = strings.clone(opt)
			}
		}
	}
	return true
}

// Which tab an option goes on, and the heading of its section there.
@(private = "file")
place :: proc(o: Option) -> (Tab, string) {
	switch {
	case o.section == "window" && (o.key == "colorblind" || o.key == "reduce_flashes"),
	     o.section == "camera" && o.key == "screen_shake":
		return .Access, "Acessibilidade"
	case o.section == "text":
		return .Text, "Texto"
	case o.section == "audio":
		return .Audio, "Áudio"
	}
	if o.page == .Picture {
		return .Picture, "Imagem"
	}
	if o.page == .Cheats {
		return .Cheats, "Trapaças"
	}
	if o.section == "window" && o.page != .Display && o.page != .Look {
		return .Display, "Visual"
	}
	switch o.section {
	case "camera":
		return .Controls, "Câmera"
	case "move":
		return .Controls, "Movimento"
	case "mouse":
		return .Controls, "Mouse"
	}
	#partial switch o.page {
	case .Display, .Look:
		return .Display, PAGE_HEADS[o.page]
	case .Battle, .Balance, .Enemies:
		// Battle is a part of the game: its sections close the JOGO tab.
		return .Gameplay, PAGE_HEADS[o.page]
	}
	return .Gameplay, PAGE_HEADS[o.page]
}

@(private = "file")
PAGE_HEADS := [Options_Page]string {
	.Field   = "Campo",
	.Battle  = "Batalha",
	.Balance = "Equilíbrio",
	.Enemies = "Inimigos",
	.Restored = "Cortados dos EUA",
	.Pace    = "Ritmo",
	.System  = "Sistema",
	.Look    = "Visual",
	.Display = "Tela",
	.Options = "Opções",
	.Picture = "Imagem",
	.Cheats  = "Trapaças",
}

// Lay the option table out in tabs, in table order, with a heading wherever
// the section changes.
@(private = "file")
build_tabs :: proc() {
	last: [Tab]string
	// The preset row leads the Gameplay tab.
	painel.lines[.Gameplay][0] = {option = PRESET_LINE}
	painel.line_count[.Gameplay] = 1
	for o, i in options {
		tab, head := place(o)
		n := &painel.line_count[tab]
		if head != last[tab] {
			painel.lines[tab][n^] = {option = -1, head = head}
			n^ += 1
			last[tab] = head
			// The picture preset row leads the Picture section.
			if head == "Imagem" {
				painel.lines[tab][n^] = {option = PICTURE_PRESET_LINE}
				n^ += 1
			}
			// The cut-content section opens with its list and the state of
			// the scene patch, before the options the port does own.
			if head == PAGE_HEADS[.Restored] {
				painel.lines[tab][n^] = {option = INFO_LINE}
				n^ += 1
				painel.lines[tab][n^] = {option = SCENES_LINE}
				n^ += 1
			}
		}
		painel.lines[tab][n^] = {option = i}
		n^ += 1
	}
	for tab in Tab {
		if painel.line_count[tab] > 0 {
			painel.row[tab] = next_option(tab, -1, 1)
		}
	}
}

// The first option line from `from` (exclusive) in direction dir, wrapping.
@(private = "file")
next_option :: proc(tab: Tab, from, dir: int) -> int {
	n := painel.line_count[tab]
	r := from
	for _ in 0 ..< n {
		r = (r + n + dir) % n
		if selectable(painel.lines[tab][r]) {
			return r
		}
	}
	return max(from, 0)
}

// Once per emulated vblank: open on F1, Guide or L3.
painel_vblank :: proc() {
	if host.menu_open {
		return
	}
	if painel.debug_tab >= 0 && int(host.host_presents()) >= painel.debug_at {
		painel.tab = Tab(painel.debug_tab)
		painel.debug_tab = -1
		painel_open()
		if painel.debug_opt != "" {
			painel.debug_in = DEBUG_CHANGE_TICKS
		}
		return
	}
	// The controller's Guide button or L3 opens it at a press: buttons the
	// game never reads (Select+Start paused it or opened its menu).
	guide := core.input_painel_held()
	pressed := guide && !painel.guide_held
	painel.guide_held = guide
	if painel.f1 || pressed {
		painel.f1 = false
		painel_open()
	}
}

// host.key_hook: F1 opens or closes the Painel; while it is open PageUp,
// PageDown and 1-6 pick the tabs.
@(private = "file")
painel_key :: proc(k: sdl.KeyboardEvent) -> bool {
	sc := k.keysym.scancode
	if sc == .F1 {
		if k.type == .KEYDOWN && k.repeat == 0 {
			painel.f1 = true
		}
		return true
	}
	if host.menu_open && k.type == .KEYDOWN {
		#partial switch sc {
		case .PAGEUP:
			tab_step(-1)
			return true
		case .PAGEDOWN:
			tab_step(1)
			return true
		case .NUM1 ..= .NUM9:
			n := int(sc) - int(sdl.Scancode.NUM1)
			if n < TABS && tab_shown(Tab(n)) {
				painel.tab = Tab(n)
				painel_draw()
			}
			return true
		}
	}
	return painel.next_key != nil && painel.next_key(k)
}

@(private = "file")
painel_open :: proc() {
	painel.changed = {}
	painel.closing = false
	painel.info = false
	// Buttons held now (the opening combo) do not act inside the Painel.
	painel.prev = host.pad_buttons()
	painel.repeat_for = 0
	host.menu_set(true)
	painel_draw()
}

@(private = "file")
painel_close :: proc() {
	painel.closing = false
	host.menu_set(false)
	host.menu_shown = false
	host.menu_offset = {}
	host.menu_changed()
	any_changed := false
	waits := false
	for o, i in options {
		if painel.changed[i] {
			any_changed = true
			waits |= o.restart != nil && o.restart()
		}
	}
	if any_changed && !options_save(painel.changed[:]) {
		host.osd_toast(tr("Configuracoes nao salvas", "Settings not saved"))
	} else if waits {
		host.osd_toast(tr("Algumas mudancas valem ao reiniciar", "Some changes apply after a restart"))
	}
}

// host.menu_tick: read the pad, act, repaint.
// Ticks between the Painel opening and BOF4_PAINEL's option being raised:
// enough for the first draw to have laid the rows out.
@(private = "file")
DEBUG_CHANGE_TICKS :: 8

// Ticks from that change to the Painel closing itself, so the run carries
// on instead of sitting paused until it is killed.
@(private = "file")
DEBUG_CLOSE_TICKS :: 20

// BOF4_PAINEL's third field, once the Painel has settled: put the cursor on
// the option it names and raise it, as a press of Right would.
@(private = "file")
debug_change :: proc() {
	painel.debug_in -= 1
	if painel.debug_in > 0 {
		return
	}
	want, _, times := strings.partition(painel.debug_opt, "*")
	painel.debug_opt = ""
	n := 1
	if v, ok := strconv.parse_int(times); ok && v > 0 {
		n = v
	}
	for tab in Tab {
		for i in 0 ..< painel.line_count[tab] {
			o := painel.lines[tab][i].option
			if o < 0 {
				continue
			}
			name := fmt.tprintf("%s.%s", options[o].section, options[o].key)
			if name != want {
				continue
			}
			painel.tab = tab
			painel.row[tab] = i
			for _ in 0 ..< n {
				change(1)
			}
			painel.debug_out = DEBUG_CLOSE_TICKS
			fmt.eprintfln("painel: %s raised to %s", name, option_text(options[o]))
			return
		}
	}
	fmt.eprintfln("painel: BOF4_PAINEL option %s not found", want)
}

@(private = "file")
painel_tick :: proc() {
	if painel.debug_in > 0 {
		debug_change()
	} else if painel.debug_out > 0 {
		painel.debug_out -= 1
		if painel.debug_out == 0 {
			painel_close()
			return
		}
	}
	if painel.f1 || painel.closing {
		painel.f1 = false
		painel_close()
		return
	}
	held := host.pad_buttons()
	pressed := held &~ painel.prev
	painel.prev = held

	dirs := held & (host.PAD_UP | host.PAD_DOWN | host.PAD_LEFT | host.PAD_RIGHT)
	if dirs == 0 || pressed & dirs != 0 {
		painel.repeat_for = 0
	} else {
		painel.repeat_for += 1
		if painel.repeat_for >= REPEAT_DELAY && (painel.repeat_for - REPEAT_DELAY) % REPEAT_EVERY == 0 {
			pressed |= dirs
		}
	}
	if pressed == 0 {
		return
	}

	// While the cut-content list is open it has the press: Up and Down
	// scroll it, anything else puts it away.
	if painel.info {
		switch {
		case pressed & host.PAD_DOWN != 0:
			painel.info_top += 1
		case pressed & host.PAD_UP != 0:
			painel.info_top = max(painel.info_top - 1, 0)
		case:
			painel.info = false
		}
		painel_draw()
		return
	}
	if pressed & (host.PAD_CIRCLE | host.PAD_START) != 0 {
		painel_close()
		return
	}
	if pressed & (host.PAD_R1 | host.PAD_R2) != 0 {
		tab_step(1)
	}
	if pressed & (host.PAD_L1 | host.PAD_L2) != 0 {
		tab_step(-1)
	}
	if painel.tab == .Guide {
		guide_input(pressed)
		painel_draw()
		return
	}
	if pressed & host.PAD_DOWN != 0 {
		row_step(1)
	}
	if pressed & host.PAD_UP != 0 {
		row_step(-1)
	}
	if pressed & host.PAD_RIGHT != 0 {
		change(1)
	}
	if pressed & host.PAD_LEFT != 0 {
		change(-1)
	}
	if pressed & host.PAD_SQUARE != 0 {
		press(.Reset_Row)
	}
	if pressed & host.PAD_TRIANGLE != 0 {
		press(.Reset_Tab)
	}
	painel_draw()
}

// host.menu_mouse: point, click and scroll.
@(private = "file")
painel_mouse :: proc(ev: sdl.Event) {
	ev := ev
	// Pointer in the unmoved box's coordinates.
	if ev.type == .MOUSEMOTION {
		if painel.moving {
			if ev.motion.state & sdl.BUTTON_LMASK == 0 {
				painel.moving = false
				return
			}
			// On a wide window the box can go out over the sides too.
			side := max(int(host.canvas_w) - host.WINDOW_W, 0) / 2
			painel.off_x = clamp(int(ev.motion.x) - painel.move_x, -BOX_X - BOX_W + 80 - side, host.WINDOW_W - BOX_X - 80 + side)
			painel.off_y = clamp(int(ev.motion.y) - painel.move_y, -BOX_Y, host.WINDOW_H - BOX_Y - 40)
			painel_draw()
			return
		}
		ev.motion.x -= i32(painel.off_x)
		ev.motion.y -= i32(painel.off_y)
	} else if ev.type == .MOUSEBUTTONDOWN || ev.type == .MOUSEBUTTONUP {
		ev.button.x -= i32(painel.off_x)
		ev.button.y -= i32(painel.off_y)
	}
	if painel.info {
		#partial switch ev.type {
		case .MOUSEWHEEL:
			painel.info_top = max(painel.info_top + (ev.wheel.y > 0 ? -3 : 3), 0)
		case .MOUSEBUTTONDOWN:
			painel.info = false
		case:
			return
		}
		painel_draw()
		return
	}
	#partial switch ev.type {
	case .MOUSEWHEEL:
		// The wheel scrolls the list wherever the pointer is (3 lines a notch).
		if painel.tab == .Guide {
			guide_step(ev.wheel.y > 0 ? -1 : 1)
		} else {
			wheel_scroll(ev.wheel.y > 0 ? -3 : 3)
		}
	case .MOUSEMOTION:
		if painel.slide >= 0 {
			if ev.motion.state & sdl.BUTTON_LMASK == 0 {
				painel.slide = -1
				return
			}
			slide_to(int(ev.motion.x))
			break
		}
		if painel.dragging {
			if ev.motion.state & sdl.BUTTON_LMASK == 0 {
				painel.dragging = false
				return
			}
			scroll_to(int(ev.motion.y) - painel.grab)
			break
		}
		if painel.tab == .Guide {
			return
		}
		r, ok := line_at(int(ev.motion.x), int(ev.motion.y))
		if !ok || r == painel.row[painel.tab] {
			return
		}
		painel.row[painel.tab] = r
	case .MOUSEBUTTONUP:
		painel.slide = -1
		painel.dragging = false
		painel.moving = false
		return
	case .MOUSEBUTTONDOWN:
		x, y := int(ev.button.x), int(ev.button.y)
		// The title bar drags the whole box (to compare the picture behind).
		if ev.button.button == sdl.BUTTON_LEFT && inside({BOX_X, BOX_Y, BOX_W, TABS_Y - 6 - BOX_Y}, x, y) {
			painel.moving = true
			painel.move_x = x
			painel.move_y = y
			return
		}
		// A value's slider: the value follows the pointer while held.
		if ev.button.button == sdl.BUTTON_LEFT {
			for h in painel.sliders {
				if inside(h.r, x, y) {
					painel.row[painel.tab] = h.line
					painel.slide = h.option
					slide_to(x)
					break
				}
			}
			if painel.slide >= 0 {
				break
			}
		}
		// The scrollbar (a few pixels wider than drawn, to be easy to hit):
		// a click on the thumb grabs it, elsewhere jumps there.
		bar := painel.bar
		if bar.w > 0 && ev.button.button == sdl.BUTTON_LEFT && inside({bar.x - 4, bar.y, bar.w + 8, bar.h}, x, y) {
			ty, th := thumb(), thumb_h()
			if y >= ty && y < ty + th {
				painel.grab = y - ty
			} else {
				painel.grab = 0
				scroll_to(y)
			}
			painel.dragging = true
			break
		}
		for tab in Tab {
			if inside(painel.tabs[tab], x, y) {
				painel.tab = tab
			}
		}
		for b in Button {
			if inside(painel.buttons[b], x, y) {
				press(b)
			}
		}
		if r, ok := line_at(x, y); ok && painel.tab != .Guide {
			dir := ev.button.button == sdl.BUTTON_RIGHT ? -1 : 1
			// The "<" of the row already chosen lowers, like Left.
			if r == painel.row[painel.tab] && inside(painel.left_arrow, x, y) {
				dir = -1
			}
			painel.row[painel.tab] = r
			change(dir)
		}
	case:
		return
	}
	if !painel.closing {
		painel_draw()
	}
}

// The dragged slider's value from the pointer's x (canvas, unmoved box).
@(private = "file")
slide_to :: proc(x: int) {
	for h in painel.sliders {
		if h.option == painel.slide {
			t := f64(x - (h.r.x + 4)) / f64(SLIDER_W)
			if option_set_fraction(options[h.option], t) {
				painel.changed[h.option] = true
				host.picture_redo = true
			}
			return
		}
	}
}

// Scroll the list n lines (the cursor kept in view).
@(private = "file")
wheel_scroll :: proc(n: int) {
	tab := painel.tab
	most := max(painel.line_count[tab] - ROWS_SHOWN, 0)
	top := clamp(painel.top[tab] + n, 0, most)
	painel.top[tab] = top
	row := painel.row[tab]
	if row < top {
		painel.row[tab] = next_option(tab, top - 1, 1)
	} else if row >= top + ROWS_SHOWN {
		painel.row[tab] = next_option(tab, top + ROWS_SHOWN, -1)
	}
}

// The scrollbar's thumb: its height and where its top is now.
@(private = "file")
thumb_h :: proc() -> int {
	b := painel.bar
	return max(b.h * painel.bar_shown / max(painel.bar_count, 1), 6)
}

@(private = "file")
thumb :: proc() -> int {
	b := painel.bar
	most := max(painel.bar_count - painel.bar_shown, 1)
	return b.y + (b.h - thumb_h()) * min(bar_top(), most) / most
}

// The first line shown of the list the scrollbar is on.
@(private = "file")
bar_top :: proc() -> int {
	if painel.tab == .Guide {
		return guide.top
	}
	return painel.top[painel.tab]
}

// Scroll so canvas y is the top of the thumb (its proportion of the track
// becomes the first line shown), clamped; the cursor is kept in view.
@(private = "file")
scroll_to :: proc(y: int) {
	b := painel.bar
	if b.w == 0 {
		return
	}
	most := painel.bar_count - painel.bar_shown
	span := max(b.h - thumb_h(), 1)
	top := clamp(((y - b.y) * most + span / 2) / span, 0, most)
	if painel.tab == .Guide {
		guide.top = top
		if !guide.feats && !guide.fish {
			guide.row = clamp(guide.row, top, top + GUIDE_ROWS - 1)
		}
		return
	}
	tab := painel.tab
	painel.top[tab] = top
	row := painel.row[tab]
	if row < top {
		painel.row[tab] = next_option(tab, top - 1, 1)
	} else if row >= top + ROWS_SHOWN {
		painel.row[tab] = next_option(tab, top + ROWS_SHOWN, -1)
	}
}

// Draw a scrollbar for lines top..top+shown of count at x, from y down h
// pixels, and keep it for the mouse; none when everything fits.
@(private = "file")
scrollbar :: proc(x, y, h, top, shown, count: int) {
	if count <= shown {
		return
	}
	painel.bar = {x, y, SCROLL_W, h}
	painel.bar_count = count
	painel.bar_shown = shown
	font_fill(x, y, SCROLL_W, h, COL_LINE)
	font_fill(x, thumb(), SCROLL_W, thumb_h(), painel.dragging ? COL_TEXT : COL_DIM)
}

// The option line under canvas (x, y), if any (headings do not count).
@(private = "file")
line_at :: proc(x, y: int) -> (int, bool) {
	if x < BOX_X || x >= BOX_X + BOX_W || y < ROWS_Y - 3 || (painel.bar.w > 0 && x >= painel.bar.x - 4) {
		return 0, false
	}
	shown := (y - ROWS_Y + 3) / ROW_H
	r := painel.top[painel.tab] + shown
	if shown >= ROWS_SHOWN || r >= painel.line_count[painel.tab] || !selectable(painel.lines[painel.tab][r]) {
		return 0, false
	}
	return r, true
}

@(private = "file")
inside :: proc(r: Rect, x, y: int) -> bool {
	return x >= r.x && x < r.x + r.w && y >= r.y && y < r.y + r.h
}

@(private = "file")
current :: proc() -> int {
	return painel.lines[painel.tab][painel.row[painel.tab]].option
}

@(private = "file")
tab_step :: proc(dir: int) {
	for {
		painel.tab = Tab((int(painel.tab) + TABS + dir) % TABS)
		if tab_shown(painel.tab) {
			break
		}
	}
	painel_draw()
}

// Whether a tab is shown: the CHEATS tab only with [cheats] enabled.
@(private = "file")
tab_shown :: proc(tab: Tab) -> bool {
	return tab != .Cheats || config.cheats_enabled
}

@(private = "file")
row_step :: proc(dir: int) {
	tab := painel.tab
	row := next_option(tab, painel.row[tab], dir)
	painel.row[tab] = row
	// Keep the row in view, and its heading when it is the section's first.
	top := &painel.top[tab]
	lo := row
	if row > 0 && painel.lines[tab][row - 1].option == HEADING_LINE {
		lo = row - 1
	}
	top^ = clamp(top^, row - ROWS_SHOWN + 1, lo)
}

@(private = "file")
change :: proc(dir: int) {
	// Seen at once on the paused picture (host.picture_refresh).
	defer host.picture_redo = true
	i := current()
	if i == INFO_LINE {
		painel.info = true
		painel.info_top = 0
		return
	}
	if i == SCENES_LINE {
		// A statement, not an option: the scenes are changes to the disc.
		return
	}
	if i == PICTURE_PRESET_LINE {
		// Cycle the presets (built-in, then the player's); from Custom
		// either way goes to Original.
		now := picture_preset_index_now()
		n := picture_preset_count()
		next := 0
		if now >= 0 {
			next = (now + n + dir) % n
		}
		picture_preset_index_apply(next, painel.changed[:])
		return
	}
	if i == PRESET_LINE {
		now := preset_now()
		next: Preset = now == .Original ? .Recommended : .Original
		preset_apply(next, painel.changed[:])
		return
	}
	if option_step(options[i], dir) {
		painel.changed[i] = true
	}
}

@(private = "file")
press :: proc(b: Button) {
	if painel.tab == .Guide && b != .Close {
		return
	}
	switch b {
	case .Save_Preset:
		// The picture now, as a preset of the player's ([preset.<name>]).
		if name, ok := picture_preset_save(); ok {
			host.osd_toast(fmt.tprintf(tr("Predefinicao salva: %s", "Preset saved: %s"), name))
		} else {
			host.osd_toast(tr("Predefinicao nao salva", "Preset not saved"))
		}
	case .Reset_Row:
		i := current()
		if i == PRESET_LINE {
			preset_apply(.Recommended, painel.changed[:])
			return
		}
		if i == PICTURE_PRESET_LINE {
			picture_preset_apply(.Custom, painel.changed[:], &config_defaults)
			return
		}
		if option_reset(options[i]) {
			painel.changed[i] = true
		}
	case .Reset_Tab:
		for l in painel.lines[painel.tab][:painel.line_count[painel.tab]] {
			if l.option >= 0 && option_reset(options[l.option]) {
				painel.changed[l.option] = true
			}
		}
	case .Close:
		painel.closing = true
	}
}

// Set the option back to its built-in default; reports whether it changed.
@(private = "file")
option_reset :: proc(o: Option) -> bool {
	changed := false
	switch v in o.value {
	case ^bool:
		changed = reset_value(v)
	case ^f64:
		changed = reset_value(v)
	case ^int:
		changed = reset_value(v)
	case ^host.Scale_Mode:
		changed = reset_value(v)
	case ^host.Filter:
		changed = reset_value(v)
	case ^host.Detail:
		changed = reset_value(v)
	case ^host.Aspect:
		changed = reset_value(v)
	case ^host.Window_Size:
		changed = reset_value(v)
	case ^Enemy_AI:
		changed = reset_value(v)
	case ^Ko_Hp_Loss:
		changed = reset_value(v)
	case ^Language:
		changed = reset_value(v)
	case ^Colorblind:
		changed = reset_value(v)
	case ^Pixel_Art:
		changed = reset_value(v)
	}
	if changed && o.apply != nil {
		o.apply()
	}
	return changed
}

// The same field of config_defaults as v is of config.
@(private = "file")
reset_value :: proc(v: ^$T) -> bool {
	offset := uintptr(v) - uintptr(&config)
	assert(offset < size_of(Config), "option outside the config")
	d := (^T)(uintptr(&config_defaults) + offset)
	if v^ == d^ {
		return false
	}
	v^ = d^
	return true
}

// Where a numeric option's value sits in its range, 0..1; false for others.
@(private = "file")
slider_of :: proc(o: Option) -> (f64, bool) {
	if o.hi <= o.lo {
		return 0, false
	}
	#partial switch v in o.value {
	case ^f64:
		return clamp((v^ - o.lo) / (o.hi - o.lo), 0, 1), true
	case ^int:
		return clamp((f64(v^) - o.lo) / (o.hi - o.lo), 0, 1), true
	}
	return 0, false
}


@(private = "file")
painel_draw :: proc() {
	host.menu_pixels = {}
	host.menu_align_right = false
	left := BOX_X + PAD_X
	right := BOX_X + BOX_W - PAD_X
	font_fill(BOX_X, BOX_Y, BOX_W, BOX_H, COL_BACK)
	font_fill(BOX_X, BOX_Y, BOX_W, 1, COL_TOP)
	font_text("Painel", left, BOX_Y + 8, COL_TEXT, .Title)
	text_right("Breath of Fire IV", right, BOX_Y + 11, COL_DIM, .Small)

	// Tabs between the turn hints, spread evenly.
	font_text("[Q / L1]", left, TABS_Y, COL_DIM, .Small)
	text_right("[R / R1]", right, TABS_Y, COL_DIM, .Small)
	// Each tab as wide as its name, the space left shared between them
	// (the small font when the names do not fit).
	hint_w := font_width("[Q / L1]", .Small) + 8
	tab_font: Menu_Font = .Body
	names_w := 0
	for tab in Tab {
		if !tab_shown(tab) {continue}
		names_w += font_width(tr(TAB_NAMES[tab], TAB_NAMES_EN[tab])) + 16
	}
	if names_w > right - left - 2 * hint_w {
		tab_font = .Small
		names_w = 0
		for tab in Tab {
			if !tab_shown(tab) {continue}
			names_w += font_width(tr(TAB_NAMES[tab], TAB_NAMES_EN[tab]), .Small) + 16
		}
	}
	shown := config.cheats_enabled ? TABS : TABS - 1
	gap := max((right - left - 2 * hint_w - names_w) / shown, 0)
	x := left + hint_w + gap / 2
	for tab in Tab {
		if !tab_shown(tab) {
			painel.tabs[tab] = {}
			continue
		}
		name := tr(TAB_NAMES[tab], TAB_NAMES_EN[tab])
		w := font_width(name, tab_font) + 16
		defer x += w + gap
		painel.tabs[tab] = {x, TABS_Y - 4, w, 18}
		on := tab == painel.tab
		if on {
			font_fill(x, TABS_Y - 4, w, 18, COL_CURSOR)
			font_fill(x, TABS_Y + 13, w, 1, COL_TOP)
		}
		font_text(name, x + 8, tab_font == .Body ? TABS_Y - 1 : TABS_Y + 1, on ? COL_TEXT : COL_DIM, tab_font)
	}
	font_fill(BOX_X + 8, TABS_Y + 17, BOX_W - 16, 1, COL_LINE)

	tab := painel.tab
	painel.bar = {}
	painel.left_arrow = {}
	clear(&painel.sliders)
	if tab == .Guide {
		guide_draw(left, right)
	} else if painel.info {
		info_draw(left, right)
	} else {
	row := painel.row[tab]
	top := painel.top[tab]
	count := painel.line_count[tab]
	// With a scrollbar the rows end before it.
	right := right
	if count > ROWS_SHOWN {
		right = BOX_X + BOX_W - PAD_X - SCROLL_W - SCROLL_GAP
	}
	for r in top ..< min(count, top + ROWS_SHOWN) {
		l := painel.lines[tab][r]
		y := ROWS_Y + (r - top) * ROW_H
		if l.option == PRESET_LINE {
			draw_preset(r == row, y, left, right, preset_text())
			continue
		}
		if l.option == PICTURE_PRESET_LINE {
			draw_preset(r == row, y, left, right, picture_preset_text())
			continue
		}
		if l.option == INFO_LINE {
			draw_special(r == row, y, left, right, tr("O que entra nisso", "What this restores"), tr("ver a lista", "see the list"), COL_HEAD, true)
			continue
		}
		if l.option == SCENES_LINE {
			state := uncensored_now()
			draw_special(r == row, y, left, right, tr("Cenas censuradas", "Censored scenes"), scenes_text(state), state == .No ? COL_DIM : COL_TEXT, false)
			continue
		}
		if l.option < 0 {
			head := head_text(l.head)
			font_text(head, left, y - 2, COL_HEAD, .Small)
			hw := font_width(head, .Small) + 8
			font_fill(left + hw, y + 4, right - left - hw, 1, COL_LINE)
			continue
		}
		o := options[l.option]
		on := r == row
		if on {
			font_fill(BOX_X + 8, y - 3, BOX_W - 16, ROW_H, COL_CURSOR)
			font_fill(BOX_X + 8, y - 3, 2, ROW_H, COL_TOP)
		}
		label, _ := names(o)
		font_text(label, left + 8, y - 2, COL_TEXT)
		value := option_text(o)
		if config.ui_language == .Portuguese {
			value = painel_pt_value(value)
		}
		colour: u32 = painel.changed[l.option] ? COL_CHANGED : COL_TEXT
		if o.restart != nil && o.restart() {
			value = strings.concatenate({value, tr(" (reiniciar)", " (restart)")}, context.temp_allocator)
			colour = COL_WARN
		}
		if on {
			value = strings.concatenate({"<  ", value, "  >"}, context.temp_allocator)
			vx := right - font_width(value)
			painel.left_arrow = {vx - 6, y - 3, font_width("<  ") + 6, ROW_H}
		}
		text_right(value, right, y - 2, colour)
		if t, ok := slider_of(o); ok {
			sx := right - 112 - SLIDER_W
			append(&painel.sliders, Slider_Hit{{sx - 4, y - 4, SLIDER_W + 8, 16}, l.option, r})
			font_fill(sx, y + 3, SLIDER_W, 2, COL_LINE)
			font_fill(sx, y + 3, int(t * SLIDER_W), 2, COL_SLIDER)
			font_fill(sx + int(t * (SLIDER_W - 4)), y, 4, 8, COL_TEXT)
		}
	}
	scrollbar(BOX_X + BOX_W - PAD_X - SCROLL_W, ROWS_Y - 3, ROWS_SHOWN * ROW_H, top, ROWS_SHOWN, count)
	right = BOX_X + BOX_W - PAD_X

	font_fill(BOX_X + 8, HELP_Y - 4, BOX_W - 16, 1, COL_LINE)
	help: string
	switch current() {
	case PRESET_LINE:
		help = tr("Original: o jogo como no PS1, sem melhorias. Recomendado: os padrões do port", "Original: the game as on the PS1, no improvements. Recommended: the port's defaults")
	case INFO_LINE:
		help = tr("O que a versão dos EUA cortou e o port devolve, item por item, e de onde vem cada parte", "What the US release cut and the port restores, one by one, and where each part comes from")
	case SCENES_LINE:
		help = tr("As quatro cenas censuradas mudam arquivos do disco, não são opção do port: veja a lista acima para aplicá-las", "The four censored scenes are changes to the disc files, not an option of the port's: see the list above to apply them")
	case PICTURE_PRESET_LINE:
		help = tr("Original: sem efeitos. As demais vêm da pasta presets/ (um arquivo cada: edite, copie ou apague). Salvar predefinição grava a imagem atual lá.", "Original: no effects. The others come from the presets/ folder (one file each: edit, copy or delete). Save preset writes the picture now there.")
	case:
		help = names_help(options[current()])
	}
	wrap(help, left, HELP_Y + 2, right - left, COL_TEXT)
	}
	font_text(tr("Setas mudam   L1/R1 ou Q/R: abas   Círculo, Esc ou F1: fecha", "Arrows change   L1/R1 or Q/R: tabs   Circle, Esc or F1: close"), left, HINT_Y, COL_DIM, .Small)
	font_text(tr("Quadrado/Tab: restaura opção   Triângulo/Espaço: aba", "Square/Tab: reset option   Triangle/Space: tab"), left, HINT_Y + 11, COL_DIM, .Small)

	// Buttons, right-aligned.
	bx := right
	for k := len(Button) - 1; k >= 0; k -= 1 {
		b := Button(k)
		label := tr(BUTTON_TEXT[b], BUTTON_TEXT_EN[b])
		w := font_width(label, .Small) + 20
		bx -= w
		painel.buttons[b] = {bx, BUTTONS_Y - 4, w, 17}
		font_fill(bx, BUTTONS_Y - 4, w, 17, COL_BUTTON)
		frame(bx, BUTTONS_Y - 4, w, 17, COL_LINE)
		font_text(label, bx + 10, BUTTONS_Y - 2, COL_TEXT, .Small)
		bx -= 8
	}

	shift_box()
	host.menu_shown = true
	host.menu_changed()
}

// Move the drawn box by the drag offset: the menu picture is drawn moved
// (host.menu_offset), so the box can leave the 4:3 picture on a wide window.
@(private = "file")
shift_box :: proc() {
	host.menu_offset = {i32(painel.off_x), i32(painel.off_y)}
}

// The option's name and help line in Portuguese, or the English ones when
// it has no translation (an option added upstream since).
@(private = "file")
names :: proc(o: Option) -> (label, help: string) {
	if l, h, ok := painel_pt(o.section, o.key); ok && config.ui_language == .Portuguese {
		return l, h
	}
	return o.label, o.help
}

// Text over lines no wider than `width` canvas pixels, broken at spaces.
@(private = "file")
wrap :: proc(s: string, x, y, width: int, colour: u32) {
	wrap_part(s, x, y, width, colour, 0, max(int))
}

// The same, from line `skip` of the text and at most `limit` lines drawn (so
// limit 0 only measures): how many lines it takes in all, and how many were
// drawn. The lines drawn start at y, whatever was skipped.
@(private = "file")
wrap_part :: proc(s: string, x, y, width: int, colour: u32, skip, limit: int) -> (lines, drawn: int) {
	rest := s
	for len(rest) > 0 {
		n := len(rest)
		for n > 0 && font_width(rest[:n]) > width {
			space := strings.last_index_byte(rest[:n - 1], ' ')
			n = space > 0 ? space : n - 1
		}
		if n == 0 {
			n = len(rest)
		}
		if lines >= skip && drawn < limit {
			font_text(rest[:n], x, y + drawn * 13, colour)
			drawn += 1
		}
		rest = strings.trim_left_space(rest[n:])
		lines += 1
	}
	return
}

// What the censored scenes row says of the image in play.
@(private = "file")
scenes_text :: proc(state: Uncensored) -> string {
	switch state {
	case .Yes:
		return tr("aplicadas", "applied")
	case .With_Jp:
		return tr("aplicadas, com a do Soniel", "applied, Soniel's too")
	case .No:
		return tr("não aplicadas", "not applied")
	}
	return ""
}

// What the US release cut, paragraph by paragraph: the first is the lead,
// then one for each thing the section restores. The scene paragraph's last
// line is the state of the image in play, so the list answers the row above
// it.
@(private = "file")
INFO_TEXT := [?][2]string {
	{
		"A versão americana saiu mais curta que a japonesa. O port devolve o que pode devolver sozinho, sem arquivo de terceiros, e cada linha abaixo diz de onde vem.",
		"The US release came out shorter than the Japanese one. The port restores what it can on its own, with no third-party file, and each line below says where it comes from.",
	},
	{
		"Identificar: a magia 239 do Scias, que mostra HP, fraqueza e itens do inimigo em batalha. Foi cortada porque a tela dela não coube na tradução. O port redesenhou a tela com ícones e devolve a magia a partir do nível 3.",
		"Identify: Scias's skill 239, which shows an enemy's HP, weakness and items in battle. It was cut because its screen did not fit the translation. The port redrew that screen with icons and gives the skill back from level 3.",
	},
	{
		"Dengeki: a loja Manillo a sudoeste do Mt. Glom, onde um vende armas e itens e outro toca uma loteria. Os dois mapas estão no disco americano, só o mapa-múndi escondia a entrada. O lugar aparece depois que o Mt. Glom entra no mapa. O texto da loja continua em japonês: a tradução dos fãs não vem junto, quem monta é bof4tools dengeki-patch com a sua cópia dela.",
		"Dengeki: the Manillo store south-west of Mt. Glom, where one sells weapons and items and another runs a lottery. Both maps are on the US disc, only the world map hid the way in. The place shows once Mt. Glom is on the map. The store's text is still Japanese: the fan translation is not shipped, bof4tools dengeki-patch builds it from your own copy.",
	},
	{
		"Noritake: a vila escondida na ponta norte da floresta da Dengeki, com moinho e poço. Entra junto com a Dengeki, e essa o próprio port traduziu.",
		"Noritake: the hidden village at the north end of the Dengeki forest, with its mill and well. It comes with Dengeki, and this one the port translated itself.",
	},
	{
		"Itens cortados: Cray's Pole, Slayer, Wassail + e Draught +, quatro coisas que as lojas americanas nunca venderam. Voltam às lojas que as venderiam.",
		"Cut goods: Cray's Pole, Slayer, Wassail + and Draught +, four things the US shops never sold. They go back to the shops that would have sold them.",
	},
	{
		"Cenas censuradas: quatro cenas que a versão americana cortou, entre elas a do banho, a do navio em Shikk e a morte do Imperador Soniel. Essas não são opção aqui porque mudam arquivos do disco, e o patch delas não vem com o port. Quem aplica é bof4tools uncensor, com o patcher Uncensored que você fornece, e a cena do Soniel ainda pede o disco japonês.",
		"Censored scenes: four scenes the US release cut, among them the bath, the ship at Shikk and Emperor Soniel's death. These are not an option here because they change the disc's files, and their patch does not ship with the port. bof4tools uncensor applies them, with the Uncensored patcher you supply, and Soniel's scene also wants the Japanese disc.",
	},
}

// The cut-content list, over the rows: what the section restores and where
// each part comes from, scrolled with Up and Down.
@(private = "file")
info_draw :: proc(left, right: int) {
	w := right - left
	rows := (HELP_Y - 6 - ROWS_Y) / 13
	total := 0
	for t in INFO_TEXT {
		n, _ := wrap_part(tr(t[0], t[1]), left, 0, w, COL_TEXT, 0, 0)
		total += n + 1
	}
	total = max(total - 1, 0)
	painel.info_top = clamp(painel.info_top, 0, max(total - rows, 0))
	skip := painel.info_top
	at := 0
	for t, i in INFO_TEXT {
		n, shown := wrap_part(tr(t[0], t[1]), left, ROWS_Y + at * 13, w, i == 0 ? COL_HEAD : COL_TEXT, skip, max(rows - at, 0))
		at += shown
		// What is left to skip, and the blank line between paragraphs,
		// which is skipped along with the text before it.
		skip = skip >= n ? skip - n : 0
		if skip > 0 {
			skip -= 1
		} else if at < rows {
			at += 1
		}
	}
	font_fill(BOX_X + 8, HELP_Y - 4, BOX_W - 16, 1, COL_LINE)
	hint := tr("Cima e baixo rolam a lista, qualquer outro botão volta", "Up and down scroll the list, any other button goes back")
	if total > rows {
		hint = fmt.tprintf("%s   (%d/%d)", hint, painel.info_top + 1, total - rows + 1)
	}
	font_text(hint, left, HELP_Y + 2, COL_DIM)
}

@(private = "file")
frame :: proc(x, y, w, h: int, colour: u32) {
	font_fill(x, y, w, 1, colour)
	font_fill(x, y + h - 1, w, 1, colour)
	font_fill(x, y, 1, h, colour)
	font_fill(x + w - 1, y, 1, h, colour)
}

@(private = "file")
text_right :: proc(s: string, right, y: int, colour: u32, f: Menu_Font = .Body) {
	font_text(s, right - font_width(s, f), y, colour, f)
}

@(private = "file")
TAB_NAMES_EN := [Tab]string {
	.Picture  = "PICTURE",
	.Display  = "DISPLAY",
	.Audio    = "SOUND",
	.Gameplay = "GAMEPLAY",
	.Text     = "TEXT",
	.Controls = "CONTROLS",
	.Access   = "ACCESSIBILITY",
	.Guide    = "GUIDE",
	.Cheats   = "CHEATS",
}

@(private = "file")
BUTTON_TEXT_EN := [Button]string {
	.Save_Preset = "Save preset",
	.Reset_Row = "Reset option",
	.Reset_Tab = "Reset tab",
	.Close     = "Close",
}

// A section heading (stored in Portuguese) in the language chosen.
@(private = "file")
head_text :: proc(head: string) -> string {
	if config.ui_language == .Portuguese {
		return head
	}
	switch head {
	case "Texto": return "Text"
	case "Câmera": return "Camera"
	case "Movimento": return "Movement"
	case "Áudio": return "Audio"
	case "Campo": return "Field"
	case "Batalha": return "Battle"
	case "Equilíbrio": return "Balance"
	case "Inimigos": return "Enemies"
	case "Cortados dos EUA": return "Cut from the US release"
	case "Ritmo": return "Pace"
	case "Sistema": return "System"
	case "Tela": return "Display"
	case "Opções": return "Options"
	case "Imagem": return "Picture"
	case "Acessibilidade": return "Accessibility"
	}
	return head
}

@(private = "file")
selectable :: proc(l: Line) -> bool {
	return l.option >= 0 || l.option == PRESET_LINE || l.option == PICTURE_PRESET_LINE || l.option == INFO_LINE || l.option == SCENES_LINE
}

@(private = "file")
names_help :: proc(o: Option) -> string {
	_, help := names(o)
	return help
}

@(private = "file")
draw_preset :: proc(on: bool, y, left, right: int, value: string) {
	draw_special(on, y, left, right, tr("Predefinição", "Preset"), value, COL_HEAD, true)
}

// A row that is not an option: its own label and value, the arrows only
// where left and right do something.
@(private = "file")
draw_special :: proc(on: bool, y, left, right: int, label, value: string, colour: u32, arrows: bool) {
	if on {
		font_fill(BOX_X + 8, y - 3, BOX_W - 16, ROW_H, COL_CURSOR)
		font_fill(BOX_X + 8, y - 3, 2, ROW_H, COL_TOP)
	}
	font_text(label, left + 8, y - 2, COL_HEAD)
	value := value
	if on && arrows {
		value = strings.concatenate({"<  ", value, "  >"}, context.temp_allocator)
		painel.left_arrow = {right - font_width(value) - 6, y - 3, font_width("<  ") + 6, ROW_H}
	}
	text_right(value, right, y - 2, colour)
}

@(private = "file")
preset_text :: proc() -> string {
	names := PRESET_TEXT[preset_now()]
	return tr(names[0], names[1])
}

@(private = "file")
picture_preset_text :: proc() -> string {
	return picture_preset_index_name(picture_preset_index_now())
}

@(private = "file")
guide: struct {
	row, top: int,
	// Square: the Bestiary, then the achievements (feats), then the
	// fishing records (fish).
	feats:    bool,
	fish:     bool,
}

@(private = "file")
GUIDE_ROWS :: 22
@(private = "file")
GUIDE_LIST_W :: 150

@(private = "file")
guide_step :: proc(dir: int) {
	if bestiary.count == 0 {
		return
	}
	guide.row = clamp(guide.row + dir, 0, bestiary.count - 1)
	guide.top = clamp(guide.top, guide.row - GUIDE_ROWS + 1, guide.row)
}

@(private = "file")
guide_input :: proc(pressed: u16) {
	if pressed & host.PAD_SQUARE != 0 {
		switch {
		case guide.fish:
			guide.fish = false
		case guide.feats:
			guide.feats, guide.fish = false, true
		case:
			guide.feats = true
		}
		guide.row, guide.top = 0, 0
		return
	}
	if guide.feats || guide.fish {
		most := max((guide.fish ? FISH_RECORD_KINDS : ACHIEVEMENT_COUNT) - (GUIDE_ROWS - 1), 0)
		if pressed & host.PAD_DOWN != 0 {
			guide.top = min(guide.top + 1, most)
		}
		if pressed & host.PAD_UP != 0 {
			guide.top = max(guide.top - 1, 0)
		}
		return
	}
	if pressed & host.PAD_DOWN != 0 {
		guide_step(1)
	}
	if pressed & host.PAD_UP != 0 {
		guide_step(-1)
	}
	if pressed & host.PAD_RIGHT != 0 {
		guide_step(GUIDE_ROWS)
	}
	if pressed & host.PAD_LEFT != 0 {
		guide_step(-GUIDE_ROWS)
	}
}

@(private = "file")
ELEMENT_NAMES := [8][2]string {
	{"Fogo", "Fire"},
	{"Vento", "Wind"},
	{"Água", "Water"},
	{"Terra", "Earth"},
	{"Sagrado", "Holy"},
	{"Mente", "Mind"},
	{"Status", "Status"},
	{"Morte", "Death"},
}

@(private = "file")
KIND_NAMES := [4][2]string {
	{"Corte", "Slash"},
	{"Distância", "Ranged"},
	{"Magia", "Magic"},
	{"Dragão", "Dragon"},
}

@(private = "file")
guide_draw :: proc(left, right: int) {
	if guide.fish {
		fish_draw(left, right)
		return
	}
	if guide.feats {
		feats_draw(left, right)
		return
	}
	font_text(tr("□ Conquistas", "□ Achievements"), right - 110, ROWS_Y + GUIDE_ROWS * ROW_H + 2, COL_DIM, .Small)
	if bestiary.count == 0 {
		wrap(tr("Nenhum inimigo registrado ainda. Cada inimigo entra no Guia na primeira batalha contra ele.", "No enemies recorded yet. Each enemy enters the Guide in the first battle against it."), left, ROWS_Y, right - left, COL_DIM)
		return
	}
	guide.row = min(guide.row, bestiary.count - 1)
	// The list.
	for r in guide.top ..< min(bestiary.count, guide.top + GUIDE_ROWS) {
		y := ROWS_Y + (r - guide.top) * ROW_H
		if r == guide.row {
			font_fill(BOX_X + 8, y - 3, GUIDE_LIST_W, ROW_H, COL_CURSOR)
			font_fill(BOX_X + 8, y - 3, 2, ROW_H, COL_TOP)
		}
		font_text(beast_name(&bestiary.beasts[r]), left + 4, y - 2, COL_TEXT)
	}
	font_text(fmt.tprintf("%d", bestiary.count), left + 4, ROWS_Y + GUIDE_ROWS * ROW_H + 2, COL_DIM, .Small)
	scrollbar(BOX_X + 8 + GUIDE_LIST_W + 2, ROWS_Y - 3, GUIDE_ROWS * ROW_H, guide.top, GUIDE_ROWS, bestiary.count)
	x := BOX_X + 8 + GUIDE_LIST_W + 16
	font_fill(x - 8, ROWS_Y - 4, 1, GUIDE_ROWS * ROW_H, COL_LINE)

	// The details.
	b := &bestiary.beasts[guide.row]
	y := ROWS_Y
	font_text(beast_name(b), x, y - 4, COL_TEXT, .Title)
	y += 22
	stat :: proc(label: string, value: string, x, y, right: int) {
		font_text(label, x, y, COL_DIM)
		text_right(value, right, y, COL_TEXT)
	}
	stat("HP", fmt.tprintf("%d", b.hp), x, y, right)
	y += ROW_H
	stat("EXP", fmt.tprintf("%d", b.exp), x, y, right)
	y += ROW_H
	stat("Zenny", fmt.tprintf("%d", b.zenny), x, y, right)
	y += ROW_H + 8

	// Elements by how they land: weak (levels 0-1), resist (3-5), immune
	// (6), absorb (7); level 2 is normal.
	groups := [4][2]string {
		{"Fraco", "Weak"},
		{"Resiste", "Resists"},
		{"Imune", "Immune"},
		{"Absorve", "Absorbs"},
	}
	font_text(tr("Elementos", "Elements"), x, y, COL_HEAD, .Small)
	y += ROW_H
	any := false
	for g in 0 ..< 4 {
		sb := strings.builder_make(context.temp_allocator)
		for level, e in b.elements {
			in_group: bool
			switch g {
			case 0: in_group = level <= 1
			case 1: in_group = level >= 3 && level <= 5
			case 2: in_group = level == 6
			case 3: in_group = level == 7
			}
			if in_group {
				if strings.builder_len(sb) > 0 {
					strings.write_string(&sb, ", ")
				}
				strings.write_string(&sb, tr(ELEMENT_NAMES[e][0], ELEMENT_NAMES[e][1]))
			}
		}
		if strings.builder_len(sb) > 0 {
			stat(tr(groups[g][0], groups[g][1]), strings.to_string(sb), x, y, right)
			y += ROW_H
			any = true
		}
	}
	if !any {
		font_text(tr("Nada de especial", "Nothing special"), x, y, COL_DIM)
		y += ROW_H
	}
	y += 8

	font_text(tr("Ataques", "Attacks"), x, y, COL_HEAD, .Small)
	y += ROW_H
	for level, k in b.kinds {
		mark := level <= 1 ? tr("fraco", "weak") : level >= 3 ? tr("resiste", "resists") : "-"
		stat(tr(KIND_NAMES[k][0], KIND_NAMES[k][1]), mark, x, y, right)
		y += ROW_H
	}
	y += 8

	font_text(tr("Habilidades para aprender", "Skills to learn"), x, y, COL_HEAD, .Small)
	y += ROW_H
	if b.skill_count == 0 {
		font_text(tr("Nenhuma", "None"), x, y, COL_DIM)
	}
	for s in b.skills[:b.skill_count] {
		buf: [16]u8
		name := skill_name(s, buf[:])
		known := skill_known(s)
		font_text(name, x, y, known ? COL_DIM : COL_CHANGED)
		text_right(known ? tr("aprendida", "learned") : tr("não aprendida", "not learned"), right, y, known ? COL_DIM : COL_CHANGED)
		y += ROW_H
	}
}

// The achievements, unlocked first in their order, then the locked ones
// dimmed; Square goes back to the Bestiary.
@(private = "file")
feats_draw :: proc(left, right: int) {
	pt := config.ui_language == .Portuguese
	font_text(fmt.tprintf("%s  %d / %d", tr("Conquistas", "Achievements"), achievements_unlocked(), ACHIEVEMENT_COUNT), left + 4, ROWS_Y - 4, COL_HEAD)
	font_text(tr("□ Pesca", "□ Fishing"), right - 110, ROWS_Y + GUIDE_ROWS * ROW_H + 2, COL_DIM, .Small)
	y := ROWS_Y + ROW_H + 6
	scrollbar(right - SCROLL_W, y - 3, (GUIDE_ROWS - 1) * ROW_H, guide.top, GUIDE_ROWS - 1, ACHIEVEMENT_COUNT)
	n := 0
	for pass in 0 ..< 2 {
		for a, i in ACHIEVEMENTS {
			got := achievements.unlocked[i] != 0
			if got != (pass == 0) {
				continue
			}
			n += 1
			if n <= guide.top || n > guide.top + GUIDE_ROWS - 1 {
				continue
			}
			mark := got ? "★" : "☆"
			font_text(mark, left + 4, y, got ? COL_TOP : COL_DIM)
			font_text(a.name[pt ? 0 : 1], left + 22, y, got ? COL_TEXT : COL_DIM)
			font_text(a.desc[pt ? 0 : 1], left + 200, y, COL_DIM, .Small)
			y += ROW_H
		}
	}
}

// The fishing records (fish_records.odin): each kind's best catch in points,
// the caught ones first; Square goes back to the Bestiary.
@(private = "file")
fish_draw :: proc(left, right: int) {
	recs := fish_records()
	total, caught := 0, 0
	for r in recs {
		total += r.points
		caught += r.points > 0 ? 1 : 0
	}
	font_text(fmt.tprintf("%s  %d / %d   %s %d", tr("Pesca", "Fishing"), caught, FISH_RECORD_KINDS, tr("pontos", "points"), total), left + 4, ROWS_Y - 4, COL_HEAD)
	font_text(tr("□ Bestiário", "□ Bestiary"), right - 110, ROWS_Y + GUIDE_ROWS * ROW_H + 2, COL_DIM, .Small)
	y := ROWS_Y + ROW_H + 6
	scrollbar(right - SCROLL_W, y - 3, (GUIDE_ROWS - 1) * ROW_H, guide.top, GUIDE_ROWS - 1, FISH_RECORD_KINDS)
	n := 0
	for pass in 0 ..< 2 {
		for r in recs {
			got := r.points > 0
			if got != (pass == 0) {
				continue
			}
			n += 1
			if n <= guide.top || n > guide.top + GUIDE_ROWS - 1 {
				continue
			}
			font_text(got ? "★" : "☆", left + 4, y, got ? COL_TOP : COL_DIM)
			font_text(got ? r.name : "?????", left + 22, y, got ? COL_TEXT : COL_DIM)
			text_right(got ? fmt.tprintf("%d", r.points) : "—", right - 16, y, got ? COL_TEXT : COL_DIM)
			y += ROW_H
		}
	}
}

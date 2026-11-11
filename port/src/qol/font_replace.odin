// The game's font drawn from a TrueType font (not a game feature): `[text]
// ttf` and `[text] font` (a .ttf; Mulish by default). In the hi-res target
// every glyph rectangle the game draws from its font page reads a map built
// here (render/replace.odin): the TrueType letter at four entries a texel,
// its ink taking the colour of a texel the font's own letter inks (CLUT index
// 1) and its shadow, one texel right and down as the game's, that of a shadow
// texel (index 8). So each text keeps the palette the game gives it
// (selection, grey, gold), and only the shape is new and sharp.
//
// The font page is 4-bit at VRAM (960, 0); glyph cells are 8x12 texels, 32 a
// row from v 0x40, for codes 0x20..0xff; each is drawn as wide as its
// FONT_WIDTHS advance. Codes the TrueType has no letter for keep the game's
// texels. With the game text in Portuguese the translation's accent codes
// draw their accented letters (translate.odin).
package qol

import "core:fmt"
import "core:math"
import "core:os"
import stbtt "vendor:stb/truetype"

import cpu "ps:psx/cpu"
import render "ps:psx/render"

@(private = "file")
FONT_PAGE_X :: 960
@(private = "file")
FONT_V0 :: 0x40
@(private = "file")
CELL_W :: 8
@(private = "file")
CELL_H :: 12
@(private = "file")
CELLS :: 224
@(private = "file")
REGION_W :: 256
@(private = "file")
REGION_H :: (CELLS / 32) * CELL_H
@(private = "file")
SCALE :: 2 // log2 map entries a texel
@(private = "file")
S :: 1 << SCALE
@(private = "file")
FONT_WIDTHS :: 0x801743f8 // u8 per code (indexed by the byte): low nibble the advance, high a y offset

@(private = "file")
INK :: 1
@(private = "file")
SHADOW :: 8

@(private = "file")
fr: struct {
	data:     []u8,
	info:     stbtt.fontinfo,
	loaded:   bool,
	failed:   bool,
	built_for: i32, // the language the map was built for, -1 none
	page_sum: u32, // a checksum of the font page it was built from
	entries:  []u32,
	// FONT_WIDTHS as the game has it, and the advances the TrueType wants.
	game_widths: [CELLS]u8,
	widths:      [CELLS]u8,
	have_game:   bool,
	built_scale: f64,
	patched:     bool,
}

@(private)
font_replace_init :: proc() -> bool {
	fr.built_for = -1
	fr.entries = make([]u32, (REGION_W * S) * (REGION_H * S))
	return true
}

// Every vblank: build the map once the font page is in VRAM, again when it
// or the language changes; turn it on or off with the option.
@(private)
font_replace_vblank :: proc() {
	render.replace_enable(config.text_ttf && !fr.failed)
	widths_patch(config.text_ttf && !fr.failed && fr.built_for >= 0)
	if !config.text_ttf || fr.failed {
		return
	}
	sum := page_sum()
	if sum == 0 {
		return // the font is not uploaded yet
	}
	if fr.built_for == i32(config.game_language) && fr.page_sum == sum && fr.built_scale == config.text_font_scale {
		return
	}
	if !fr.loaded && !font_load() {
		return
	}
	build_map()
	fr.built_for = i32(config.game_language)
	fr.page_sum = sum
	fr.built_scale = config.text_font_scale
	if !render.replace_set(FONT_PAGE_X, 0, 0, 0, FONT_V0, REGION_W, REGION_H, SCALE, fr.entries) {
		fmt.eprintln("font: no room for the font map")
		fr.failed = true
	}
}

@(private = "file")
font_load :: proc() -> bool {
	path := config.text_font
	if path == "" {
		path = "../port/assets/fonts/Mulish-SemiBold.ttf"
		if !os.exists(path) {
			path = "assets/fonts/Mulish-SemiBold.ttf"
		}
	}
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil || !stbtt.InitFont(&fr.info, raw_data(data), 0) {
		fmt.eprintln("font: cannot load", path, "- the game's font stays")
		fr.failed = true
		return false
	}
	fr.data = data
	fr.loaded = true
	return true
}

// The 4-bit index at texel (u, v) of the font page.
@(private = "file")
font_index :: proc(u, v: i32) -> u8 {
	w := render.vram[v * render.VRAM_W + FONT_PAGE_X + u / 4]
	return u8(w >> (u32(u & 3) * 4)) & 15
}

@(private = "file")
page_sum :: proc() -> u32 {
	s: u32 = 0
	for v in i32(FONT_V0) ..< FONT_V0 + REGION_H {
		for x in i32(0) ..< REGION_W / 4 {
			s = s * 31 + u32(render.vram[v * render.VRAM_W + FONT_PAGE_X + x])
		}
	}
	return s
}

// The letter a code draws, 0 for none (the game's texels stay).
@(private = "file")
glyph_rune :: proc(code: i32) -> rune {
	if config.game_language != .English {
		if r := accent_rune(u8(code)); r != 0 {
			return r
		}
	}
	if code > 0x20 && code < 0x7f {
		return rune(code)
	}
	return 0
}

@(private = "file")
entry :: #force_inline proc(u, v: i32, cover: u8) -> u32 {
	return u32(u) | u32(v) << 8 | u32(cover) << 16 | 1 << 24
}

@(private = "file")
build_map :: proc() {
	mw := i32(REGION_W * S)
	for &e in fr.entries {
		e = 0
	}
	// The letters' size: capitals as tall as the game's (about eight texels),
	// descenders kept inside the cell.
	px := f32(CELL_H * S) * 1.1 * f32(config.text_font_scale)
	scale := stbtt.ScaleForPixelHeight(&fr.info, px)
	ascent, descent, gap: i32
	stbtt.GetFontVMetrics(&fr.info, &ascent, &descent, &gap)
	baseline := i32(CELL_H * S) - i32(math.ceil(f32(-descent) * scale)) - 1
	// The shadow's texel for cells drawn without one (the game's "?" has no
	// shadow pixel): the font's shadow colour is one, so any cell's will do.
	any_shadow := [2]i32{-1, -1}
	find: for g in i32(0) ..< CELLS {
		u0, v0 := (g % 32) * CELL_W, FONT_V0 + (g / 32) * CELL_H
		for y in i32(0) ..< CELL_H {
			for x in i32(0) ..< CELL_W {
				if font_index(u0 + x, v0 + y) == SHADOW {
					any_shadow = {u0 + x, v0 + y}
					break find
				}
			}
		}
	}
	for g in i32(0) ..< CELLS {
		u0, v0 := (g % 32) * CELL_W, FONT_V0 + (g / 32) * CELL_H
		code := g + 0x20
		// Texels whose colour the ink and the shadow take.
		ink, shadow := [2]i32{-1, -1}, [2]i32{-1, -1}
		for y in i32(0) ..< CELL_H {
			for x in i32(0) ..< CELL_W {
				switch font_index(u0 + x, v0 + y) {
				case INK:
					ink = {u0 + x, v0 + y}
				case SHADOW:
					shadow = {u0 + x, v0 + y}
				}
			}
		}
		if !fr.have_game {
			fr.game_widths[g] = cpu_lbu_widths(code)
		}
		fr.widths[g] = fr.game_widths[g]
		// A word space as wide as the TrueType's, against the game's eight.
		if code == 0x20 && fr.loaded {
			aw, lsb: i32
			stbtt.GetCodepointHMetrics(&fr.info, ' ', &aw, &lsb)
			sc := stbtt.ScaleForPixelHeight(&fr.info, f32(CELL_H * S) * 1.1 * f32(config.text_font_scale))
			fr.widths[g] = fr.game_widths[g] &~ 0xf | u8(clamp(i32(math.round(f32(aw) * sc / f32(S))) + 1, 3, 8))
		}
		r := glyph_rune(code)
		if r == 0 || ink.x < 0 {
			cell_identity(u0, v0, mw)
			continue
		}
		if shadow.x < 0 {
			shadow = any_shadow.x >= 0 ? any_shadow : ink
		}
		game_adv := i32(fr.game_widths[g]) & 0xf
		// Letters take the TrueType's own advance in FONT_WIDTHS (the game
		// lays text out by it); digits and punctuation keep the game's, so
		// columns still line up. No wider than a cell: past it the
		// rectangle reads the next.
		aw, lsb: i32
		stbtt.GetCodepointHMetrics(&fr.info, r, &aw, &lsb)
		advance := min(max(game_adv, 3), CELL_W)
		if is_letter(r) {
			advance = clamp(i32(math.round(f32(aw) * scale / f32(S))) + 1, 3, CELL_W)
		}
		fr.widths[g] = fr.game_widths[g] &~ 0xf | u8(advance)
		// The letter and its shadow (a texel right) inside the rectangle.
		room := advance * S - S / 2
		// The game draws the rectangle that many texels lower: the letter
		// keeps one baseline whatever its offset.
		y_off := i32(fr.game_widths[g] >> 4) * S
		w, h, xo, yo: i32
		sx := scale
		bmp := stbtt.GetCodepointBitmap(&fr.info, sx, scale, r, &w, &h, &xo, &yo)
		if bmp != nil && w > room && room > 0 {
			// Too wide for the game's advance: narrower to fit.
			stbtt.FreeBitmap(bmp, nil)
			sx = scale * f32(room) / f32(w)
			bmp = stbtt.GetCodepointBitmap(&fr.info, sx, scale, r, &w, &h, &xo, &yo)
		}
		if bmp == nil {
			cell_identity(u0, v0, mw)
			continue
		}
		left := max((room - w) / 2, 0)
		top := baseline + yo - y_off
		cover :: proc(bmp: [^]u8, w, h, x, y: i32) -> u8 {
			if x < 0 || y < 0 || x >= w || y >= h {
				return 0
			}
			return bmp[y * w + x]
		}
		for y in i32(0) ..< CELL_H * S {
			for x in i32(0) ..< CELL_W * S {
				c := cover(bmp, w, h, x - left, y - top)
				// The shadow: the letter one texel right and down.
				sh := cover(bmp, w, h, x - left - S, y - top - S)
				e: u32
				switch {
				case c >= 128 || (c > 0 && sh == 0):
					e = entry(ink.x, ink.y, c >= 128 && sh > 0 ? 255 : c)
				case sh > 0:
					e = entry(shadow.x, shadow.y, sh)
				}
				fr.entries[(v0 - FONT_V0) * S * mw + y * mw + u0 * S + x] = e
			}
		}
		stbtt.FreeBitmap(bmp, nil)
	}
	fr.have_game = true
	// Rebuilt (another language): the new advances go in on the next vblank.
	if fr.patched {
		fr.patched = false
	}
}

@(private = "file")
is_letter :: proc(r: rune) -> bool {
	return r >= 'A' && r <= 'Z' || r >= 'a' && r <= 'z' || r >= 0xc0 && r <= 0xff
}

// FONT_WIDTHS with the TrueType's advances (on) or the game's (off).
@(private = "file")
widths_patch :: proc(on: bool) {
	if on == fr.patched || !fr.have_game {
		return
	}
	for g in 0 ..< CELLS {
		cpu.sb(FONT_WIDTHS + u32(g + 0x20), u32(on ? fr.widths[g] : fr.game_widths[g]))
	}
	fr.patched = on
}

// A cell the TrueType does not draw: each entry its own texel, as the game.
@(private = "file")
cell_identity :: proc(u0, v0, mw: i32) {
	for y in i32(0) ..< CELL_H * S {
		for x in i32(0) ..< CELL_W * S {
			u, v := u0 + x / S, v0 + y / S
			if font_index(u, v) != 0 {
				fr.entries[(v0 - FONT_V0) * S * mw + y * mw + u0 * S + x] = entry(u, v, 255)
			}
		}
	}
}

@(private = "file")
cpu_lbu_widths :: proc(code: i32) -> u8 {
	return u8(cpu.lbu(FONT_WIDTHS + u32(code)))
}

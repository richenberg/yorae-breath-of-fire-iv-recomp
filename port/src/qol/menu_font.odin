// Smooth text for host-side menus (the Painel): Inter (SIL Open Font
// License, port/assets/fonts/OFL.txt), built into the executable and baked at
// start into one alpha atlas per size, for Latin-1 (so Portuguese accents
// draw). Text is drawn into host.menu_pixels, which is MENU_SCALE times the
// canvas; positions and sizes taken here are in canvas pixels.
package qol

import stbtt "vendor:stb/truetype"

import host "ps:psx/host"

@(private = "file")
INTER_MEDIUM := #load("../../assets/fonts/Inter-Medium.ttf")
@(private = "file")
INTER_SEMIBOLD := #load("../../assets/fonts/Inter-SemiBold.ttf")

// Symbols Inter lacks (button marks, stars), from a subset of DejaVu Sans
// (port/assets/fonts/LICENSE-DejaVu.txt), baked into their own atlas.
@(private = "file")
DEJAVU_SYMBOLS := #load("../../assets/fonts/DejaVuSans-Symbols.ttf")
@(private = "file")
SYMBOLS := [?]rune{'□', '■', '○', '●', '△', '▲', '▽', '◇', '◆', '★', '☆', '✓', '✕', '←', '↑', '→', '↓', '—', '…'}
@(private = "file")
SYMBOL_ATLAS :: 256

@(private = "file")
Symbols :: struct {
	chars: [len(SYMBOLS)]stbtt.packedchar,
	atlas: [SYMBOL_ATLAS * SYMBOL_ATLAS]u8,
	ok:    bool,
}

@(private = "file")
symbols: [Menu_Font]Symbols

// A glyph's place in its atlas and how it sits on the line.
@(private = "file")
Glyph :: struct {
	x0, y0, x1, y1:          int,
	xoff, yoff, xadvance:    f32,
	atlas:                   []u8,
	stride:                  int,
}

@(private = "file")
glyph :: proc(r: rune, f: Menu_Font) -> Glyph {
	if r > 255 && symbols[f].ok {
		for s, i in SYMBOLS {
			if s == r {
				c := symbols[f].chars[i]
				return {int(c.x0), int(c.y0), int(c.x1), int(c.y1), c.xoff, c.yoff, c.xadvance, symbols[f].atlas[:], SYMBOL_ATLAS}
			}
		}
	}
	c := fonts[f].chars[char_of(r)]
	return {int(c.x0), int(c.y0), int(c.x1), int(c.y1), c.xoff, c.yoff, c.xadvance, fonts[f].atlas[:], ATLAS}
}

@(private = "file")
FIRST_CHAR :: 32
@(private = "file")
CHAR_COUNT :: 256 - FIRST_CHAR
@(private = "file")
ATLAS :: 512

@(private)
Menu_Font :: enum u8 {
	Body, // option rows, help
	Small, // hints
	Title,
}

@(private = "file")
Baked :: struct {
	chars:  [CHAR_COUNT]stbtt.bakedchar,
	atlas:  [ATLAS * ATLAS]u8,
	ascent: f32, // menu pixels from a line's top to its baseline
	ok:     bool,
}

@(private = "file")
fonts: [Menu_Font]Baked

// Sizes, in menu pixels (the canvas's times MENU_SCALE).
@(private = "file")
FONT_PX := [Menu_Font]f32 {
	.Body  = 22,
	.Small = 19,
	.Title = 28,
}

@(private)
font_init :: proc() -> bool {
	for f in Menu_Font {
		data := f == .Title ? INTER_SEMIBOLD : INTER_MEDIUM
		b := &fonts[f]
		r := stbtt.BakeFontBitmap(raw_data(data), 0, FONT_PX[f], raw_data(b.atlas[:]), ATLAS, ATLAS, FIRST_CHAR, CHAR_COUNT, &b.chars[0])
		// A negative result: not every character fit; those that did draw.
		b.ok = r != 0
		b.ascent = FONT_PX[f] * 0.8
		sy := &symbols[f]
		ctx: stbtt.pack_context
		if stbtt.PackBegin(&ctx, raw_data(sy.atlas[:]), SYMBOL_ATLAS, SYMBOL_ATLAS, 0, 1, nil) {
			sy.ok = true
			for r, i in SYMBOLS {
				// The symbols a little smaller than the letters, as marks.
				if !stbtt.PackFontRange(&ctx, raw_data(DEJAVU_SYMBOLS), 0, FONT_PX[f] * 0.9, i32(r), 1, &sy.chars[i]) {
					sy.ok = false
				}
			}
			stbtt.PackEnd(&ctx)
		}
	}
	return true
}

// The Latin-1 character drawn for a rune.
@(private = "file")
char_of :: proc(r: rune) -> int {
	if r < FIRST_CHAR || r > 255 {
		return '?' - FIRST_CHAR
	}
	return int(r) - FIRST_CHAR
}

// Width of text, in canvas pixels.
@(private)
font_width :: proc(s: string, f: Menu_Font = .Body) -> int {
	w: f32
	for r in s {
		w += glyph(r, f).xadvance
	}
	return int(w / host.MENU_SCALE + 0.5)
}

// Draw text with its line's top-left at canvas (x, y).
@(private)
font_text :: proc(s: string, x, y: int, colour: u32, f: Menu_Font = .Body) {
	b := &fonts[f]
	if !b.ok {
		return
	}
	pen := f32(x * host.MENU_SCALE)
	base := f32(y * host.MENU_SCALE) + b.ascent
	for r in s {
		c := glyph(r, f)
		gx := int(pen + c.xoff + 0.5)
		gy := int(base + c.yoff + 0.5)
		for row in 0 ..< c.y1 - c.y0 {
			py := gy + row
			if py < 0 || py >= host.MENU_H {
				continue
			}
			for col in 0 ..< c.x1 - c.x0 {
				px := gx + col
				if px < 0 || px >= host.MENU_W {
					continue
				}
				cover := u32(c.atlas[(c.y0 + row) * c.stride + c.x0 + col])
				if cover != 0 {
					blend(&host.menu_pixels[py * host.MENU_W + px], colour, cover)
				}
			}
		}
		pen += c.xadvance
	}
}

// Fill a canvas rectangle of the menu picture (ARGB, blended over it).
@(private)
font_fill :: proc(x, y, w, h: int, colour: u32) {
	s := host.MENU_SCALE
	x0, y0 := max(x * s, 0), max(y * s, 0)
	x1, y1 := min((x + w) * s, host.MENU_W), min((y + h) * s, host.MENU_H)
	for py in y0 ..< y1 {
		for px in x0 ..< x1 {
			blend(&host.menu_pixels[py * host.MENU_W + px], colour, 255)
		}
	}
}

// Blend colour (ARGB) at coverage 0..255 over a pixel.
@(private = "file")
blend :: proc(dst: ^u32, colour: u32, cover: u32) {
	a := (colour >> 24) * cover / 255
	if a == 0 {
		return
	}
	d := dst^
	da := d >> 24
	out_a := a + da * (255 - a) / 255
	if out_a == 0 {
		return
	}
	mix :: proc(s, d, a, da, out_a: u32) -> u32 {
		return (s * a + d * da * (255 - a) / 255) / out_a
	}
	r := mix((colour >> 16) & 0xff, (d >> 16) & 0xff, a, da, out_a)
	g := mix((colour >> 8) & 0xff, (d >> 8) & 0xff, a, da, out_a)
	bl := mix(colour & 0xff, d & 0xff, a, da, out_a)
	dst^ = out_a << 24 | r << 16 | g << 8 | bl
}

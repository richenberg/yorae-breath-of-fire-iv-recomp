// Words the game draws as pictures (menu labels, the title screen's), redrawn
// in TrueType (not a game feature), in the game text's language. assets/
// labels.tsv lists each: its texture page, depth, CLUT, box, the English and
// Portuguese words and the font (ui: [text] font, Mulish by default; title:
// [text] title_font, Crimson Pro italic by default).
//
// Each box gets a map (render/replace.odin): pixels the new word covers take
// the colour of the nearest texel of the old word's ink, so palettes and
// gradients (the title's selected words) stay the game's; an outline, where
// the old word had one, a texel round the new word, from the old outline's
// texels; on a plate (a label drawn on a filled tab) the rest of the box takes
// the plate's colour, elsewhere it is left out. Pixels of a rectangle past the
// box keep the game's texels.
package qol

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import stbtt "vendor:stb/truetype"

import render "ps:psx/render"

// Map entries per texel, log2 (labels.tsv's scale column may ask for more:
// a small glyph seen large, as the battle's damage digits).
@(private = "file")
SCALE :: 2
@(private = "file")
SCALE_MAX :: 4 // hi_draw.glsl reads 16ths of a texel

@(private = "file")
Label :: struct {
	page_x, page_y: i32,
	bpp:            i32,
	clut_x, clut_y: i32,
	u, v, w, h:     i32,
	text:           [2]string, // English, Portuguese
	title:          bool,
	font:           int, // 0 ui (bold), 1 the text font, 2 title
	// Hand tuning (assets/labels.tsv): palette indices of the letter and its
	// outline (-1 chosen, -2 no outline), size and shift in texels.
	ink, outline:   i32,
	size, dx, dy:   f32,
	back:           u32, // the map's back texel (render/replace.odin)
	sum:            u32, // the box's texels the map was built from, 0 none
	clut_sum:       u32, // its CLUT's entries then (a fade rebuilds it)
	// The box's sum (box_sum) with the label's own art in it, 0 any: VRAM
	// holds other art at the same place on other screens (the save screen's
	// Memory Card is a battle's Attack), so the map is built only over this.
	art:            u32,
	loose:          bool, // labels.tsv loose: drawn inside a larger box
	scale:          u32, // labels.tsv scale: log2 map entries per texel
	// A cleaned picture (texture pack) covers the box: no plate needed.
	cleaned:        bool,
	lang:           i32,
}

@(private = "file")
Font :: struct {
	info:   stbtt.fontinfo,
	data:   []u8,
	ok:     bool,
}

@(private = "file")
lb: struct {
	labels:  [dynamic]Label,
	fonts:   [3]Font, // ui (bold), text, title
	loaded:  bool,
	tick:    int,
	// BOF4_LABEL_SUMS: print each label's box sum as its map is built, for
	// labels.tsv's art column.
	print_sums: bool,
}

@(private)
labels_init :: proc() -> bool {
	lb.print_sums = os.get_env("BOF4_LABEL_SUMS", context.temp_allocator) != ""
	data, err := os.read_entire_file(asset_path("labels.tsv"), context.temp_allocator)
	if err != nil {
		fmt.eprintln("labels: no assets/labels.tsv")
		return true
	}
	for line in strings.split_lines(string(data), context.temp_allocator) {
		if line == "" || line[0] == '#' {
			continue
		}
		f := strings.split(line, "\t", context.temp_allocator)
		if len(f) < 12 {
			continue
		}
		n :: proc(s: string) -> i32 {
			v, _ := strconv.parse_int(s)
			return i32(v)
		}
		r :: proc(f: []string, i: int, default: f32) -> f32 {
			if i >= len(f) {
				return default
			}
			v, ok := strconv.parse_f32(f[i])
			return ok ? v : default
		}
		font := f[11] == "title" ? 2 : f[11] == "text" ? 1 : 0
		append(&lb.labels, Label{
			page_x = n(f[0]), page_y = n(f[1]), bpp = n(f[2]), clut_x = n(f[3]), clut_y = n(f[4]),
			u = n(f[5]), v = n(f[6]), w = n(f[7]), h = n(f[8]),
			text = {strings.clone(f[9]), strings.clone(f[10])}, title = font == 2, font = font,
			ink = i32(r(f, 12, -1)), outline = i32(r(f, 13, -1)), size = r(f, 14, 1), dx = r(f, 15, 0), dy = r(f, 16, 0),
			art = len(f) > 17 ? u32(n(f[17])) : 0,
			loose = len(f) > 18 && f[18] == "1",
			scale = len(f) > 19 ? u32(clamp(n(f[19]), SCALE, SCALE_MAX)) : SCALE,
		})
	}
	return true
}

// Where a bundled asset is, run from port/ or the repository.
@(private)
asset_path :: proc(name: string) -> string {
	p := fmt.tprintf("assets/%s", name)
	if os.exists(p) {
		return p
	}
	return fmt.tprintf("../port/assets/%s", name)
}

@(private = "file")
font_open :: proc(f: ^Font, configured, bundled: string) {
	path := configured != "" ? configured : asset_path(fmt.tprintf("fonts/%s", bundled))
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil || !stbtt.InitFont(&f.info, raw_data(data), 0) {
		fmt.eprintln("labels: cannot load", path)
		return
	}
	f.data, f.ok = data, true
}

// Every vblank (every 8th): build the maps of labels whose texels are in VRAM
// and changed, or whose language did.
@(private)
labels_vblank :: proc() {
	lb.tick += 1
	if !config.text_ttf || len(lb.labels) == 0 || lb.tick % 8 != 0 {
		return
	}
	if !lb.loaded {
		lb.loaded = true
		font_open(&lb.fonts[0], config.text_label_font, "Mulish-ExtraBold.ttf")
		font_open(&lb.fonts[1], config.text_font, "Mulish-SemiBold.ttf")
		font_open(&lb.fonts[2], config.text_title_font, "CrimsonPro-MediumItalic.ttf")
	}
	lang := i32(config.game_language != .English)
	for &l in lb.labels {
		sum := box_sum(&l)
		// Its CLUT: a screen fading in or out has every entry alike (all white
		// or black), and the map's ink and outline are chosen by brightness,
		// so it is built only from a CLUT with contrast, and again when the
		// CLUT changes.
		clut_sum, flat := clut_state(&l)
		// [text] label_plates off: no plate round any word, as over a cleaned
		// picture; a word that had a plate is outlined in its colour instead.
		cleaned := !config.text_label_plates || render.pack_covers(l.page_x, l.page_y, u32(l.bpp == 8 ? 1 : 0), l.clut_x, l.clut_y, l.u, l.v, l.u + l.w - 1, l.v + l.h - 1)
		if sum == 0 || flat || (sum == l.sum && clut_sum == l.clut_sum && lang == l.lang && cleaned == l.cleaned) || (l.art != 0 && sum != l.art) {
			continue
		}
		if lb.print_sums {
			fmt.eprintln("label", l.text[0], "sum", sum)
		}
		f := &lb.fonts[l.font]
		if !f.ok {
			continue
		}
		l.cleaned = cleaned
		entries := l.title ? label_map(&l, f, l.text[lang]) : label_map_ui(&l, f, l.text[lang])
		tp := u32(l.bpp == 8 ? 1 : 0)
		// A title word applies only with its own CLUT: the title's page keeps
		// its words in VRAM, drawn later through another CLUT (world map Menu).
		render.replace_set(l.page_x, l.page_y, tp, l.u, l.v, l.w, l.h, l.scale, entries, l.back, l.loose, l.title ? l.clut_x : -1, l.clut_y)
		l.sum, l.lang, l.clut_sum, l.cleaned = sum, lang, clut_sum, cleaned
	}
}

// The palette index at texel (u, v) of a label's page.
@(private = "file")
index_at :: proc(l: ^Label, u, v: i32) -> i32 {
	y := (l.page_y + v) & 511
	if l.bpp == 8 {
		w := render.vram[y * render.VRAM_W + ((l.page_x + u / 2) & 1023)]
		return i32(w >> (u32(u & 1) * 8)) & 0xff
	}
	w := render.vram[y * render.VRAM_W + ((l.page_x + u / 4) & 1023)]
	return i32(w >> (u32(u & 3) * 4)) & 0xf
}

@(private = "file")
box_sum :: proc(l: ^Label) -> u32 {
	s: u32 = 0
	opaque := false
	for y in i32(0) ..< l.h {
		for x in i32(0) ..< l.w {
			i := index_at(l, l.u + x, l.v + y)
			opaque ||= i != 0
			s = s * 31 + u32(i) + 1
		}
	}
	return opaque ? s | 1 : 0
}

// A sum of the label's CLUT entries, and whether they are all alike.
@(private = "file")
clut_state :: proc(l: ^Label) -> (sum: u32, flat: bool) {
	n := l.bpp == 8 ? 256 : 16
	first := render.vram[(l.clut_y & 511) * render.VRAM_W + (l.clut_x & 1023)]
	flat = true
	for i in 0 ..< n {
		c := render.vram[(l.clut_y & 511) * render.VRAM_W + ((l.clut_x + i32(i)) & 1023)]
		sum = sum * 31 + u32(c)
		if i > 0 && c != first {
			flat = false
		}
	}
	return
}

@(private = "file")
luma :: proc(l: ^Label, i: i32) -> f32 {
	c := render.vram[(l.clut_y & 511) * render.VRAM_W + ((l.clut_x + i) & 1023)]
	r, g, b := f32(c & 31), f32((c >> 5) & 31), f32((c >> 10) & 31)
	return 0.3 * r + 0.59 * g + 0.11 * b
}

// The texel nearest (tx, ty) whose class is want (1 ink, 2 outline, 3 plate),
// as (u, v); -1 if none within reach.
@(private = "file")
nearest :: proc(l: ^Label, class: []u8, tx, ty: i32, want: u8) -> (i32, i32) {
	for r in i32(0) ..< 8 {
		for dy in -r ..= r {
			for dx in -r ..= r {
				if max(abs(dx), abs(dy)) != r {
					continue
				}
				x, y := tx + dx, ty + dy
				if x < 0 || y < 0 || x >= l.w || y >= l.h {
					continue
				}
				if class[y * l.w + x] == want {
					return l.u + x, l.v + y
				}
			}
		}
	}
	return -1, -1
}

@(private = "file")
label_map :: proc(l: ^Label, f: ^Font, text: string) -> []u32 {
	S := i32(1) << l.scale
	mw, mh := l.w * S, l.h * S
	entries := make([]u32, mw * mh, context.temp_allocator)

	// The old word's texels by class: plate (the filled tab), ink, outline.
	count: [256]i32
	idx := make([]i32, l.w * l.h, context.temp_allocator)
	opaque: i32 = 0
	for y in i32(0) ..< l.h {
		for x in i32(0) ..< l.w {
			i := index_at(l, l.u + x, l.v + y)
			idx[y * l.w + x] = i
			if i != 0 {
				count[i] += 1
				opaque += 1
			}
		}
	}
	plate: i32 = -1
	top: i32 = 0
	for c, i in count {
		if i > 0 && c > top {
			top, plate = c, i32(i)
		}
	}
	has_plate := !l.title && top * 2 > l.w * l.h && opaque * 4 > l.w * l.h * 3
	lo, hi := f32(1e9), f32(-1e9)
	for c, i in count {
		if c > 0 && i > 0 && !(has_plate && i32(i) == plate) {
			lo, hi = min(lo, luma(l, i32(i))), max(hi, luma(l, i32(i)))
		}
	}
	mid := (lo + hi) / 2
	// On a plate the ink is the old word's strongest contrast with it; the
	// tones between (its anti-aliasing) count as plate.
	plate_l := has_plate ? luma(l, plate) : 0
	far: f32 = 0
	if has_plate {
		for c, i in count {
			if c > 0 && i > 0 && i32(i) != plate {
				far = max(far, abs(luma(l, i32(i)) - plate_l))
			}
		}
	}
	class := make([]u8, l.w * l.h, context.temp_allocator)
	outlined := false
	for i, k in idx {
		switch {
		case i == 0:
			class[k] = 0
		case has_plate && (i == plate || abs(luma(l, i) - plate_l) < far * 0.6):
			class[k] = 3
		case !l.title && !has_plate && hi - lo > 6 && luma(l, i) < mid:
			class[k] = 2
			outlined = true
		case:
			class[k] = 1
		}
	}

	// The new word: lines centred in the box, as tall as a line allows,
	// narrowed to fit.
	lines := strings.split(text, "|", context.temp_allocator)
	cover := make([]u8, mw * mh, context.temp_allocator)
	line_h := mh / i32(len(lines))
	pad := i32(outlined ? S : 0)
	px := f32(line_h - 2 * pad) * (l.title ? 1.25 : 1.05)
	scale := stbtt.ScaleForPixelHeight(&f.info, px)
	ascent, descent, gap: i32
	stbtt.GetFontVMetrics(&f.info, &ascent, &descent, &gap)
	for line, n in lines {
		width: f32 = 0
		for r in line {
			aw, lsb: i32
			stbtt.GetCodepointHMetrics(&f.info, r, &aw, &lsb)
			width += f32(aw) * scale
		}
		sx := min(f32(mw - 2 * pad - 2) / max(width, 1), 1)
		pen := (f32(mw) - width * sx) / 2
		base := i32(n) * line_h + (line_h + i32(f32(ascent + descent) * scale)) / 2
		for r in line {
			w, h, xo, yo: i32
			bmp := stbtt.GetCodepointBitmap(&f.info, scale * sx, scale, r, &w, &h, &xo, &yo)
			if bmp != nil {
				for y in i32(0) ..< h {
					for x in i32(0) ..< w {
						cx, cy := i32(pen) + xo + x, base + yo + y
						if cx >= 0 && cy >= 0 && cx < mw && cy < mh {
							k := cy * mw + cx
							cover[k] = max(cover[k], bmp[y * w + x])
						}
					}
				}
				stbtt.FreeBitmap(bmp, nil)
			}
			aw, lsb: i32
			stbtt.GetCodepointHMetrics(&f.info, r, &aw, &lsb)
			pen += f32(aw) * scale * sx
		}
	}

	entry :: proc(u, v: i32, c: u8) -> u32 {
		return u32(u) | u32(v) << 8 | u32(c) << 16 | 1 << 24
	}
	// The title's words are grained (dithered silver): a pixel taking its
	// nearest ink texel comes out speckled. Each row takes instead one ink
	// texel, the row's median in brightness, so the word keeps the old
	// one's top-to-bottom shading, smooth; rows without ink take the
	// nearest row's.
	row_u := make([]i32, l.h, context.temp_allocator)
	row_v := make([]i32, l.h, context.temp_allocator)
	if l.title {
		// Each row's median brightness, smoothed over its neighbours (the
		// grain alternates light and dark rows), then the word's ink texel
		// closest to it.
		med := make([]f32, l.h, context.temp_allocator)
		has := make([]bool, l.h, context.temp_allocator)
		lumas := make([dynamic]f32, 0, l.w, context.temp_allocator)
		for ty in i32(0) ..< l.h {
			clear(&lumas)
			for tx in i32(0) ..< l.w {
				if class[ty * l.w + tx] == 1 {
					append(&lumas, luma(l, idx[ty * l.w + tx]))
				}
			}
			if len(lumas) > 0 {
				slice.sort(lumas[:])
				med[ty], has[ty] = lumas[len(lumas) / 2], true
			}
		}
		for ty in i32(0) ..< l.h {
			row_u[ty] = -1
			sum, n: f32
			for d in i32(-2) ..= 2 {
				r := ty + d
				if r >= 0 && r < l.h && has[r] {
					sum += med[r]
					n += 1
				}
			}
			if n == 0 {
				continue
			}
			want := sum / n
			best := f32(1e9)
			for k in i32(0) ..< l.w * l.h {
				if class[k] != 1 {
					continue
				}
				// Closest in brightness, then nearest in row.
				dist := abs(luma(l, idx[k]) - want) * 8 + f32(abs(k / l.w - ty))
				if dist < best {
					best = dist
					row_u[ty], row_v[ty] = l.u + k % l.w, l.v + k / l.w
				}
			}
		}
	}
	for y in i32(0) ..< mh {
		for x in i32(0) ..< mw {
			tx, ty := x / S, y / S
			c := cover[y * mw + x]
			ring: u8 = 0
			if outlined {
				for dy in i32(-1) ..= 1 {
					for dx in i32(-1) ..= 1 {
						ax, ay := x + dx * S, y + dy * S
						if ax >= 0 && ay >= 0 && ax < mw && ay < mh {
							ring = max(ring, cover[ay * mw + ax])
						}
					}
				}
			}
			e: u32 = 0
			switch {
			case l.title && c > 0 && row_u[ty] >= 0:
				e = entry(row_u[ty], row_v[ty], c)
			case c >= 128 || (c > 0 && !has_plate):
				if u, v := nearest(l, class, tx, ty, 1); u >= 0 {
					e = entry(u, v, has_plate || ring > 0 && c >= 128 ? 255 : c)
				}
			case ring > 0:
				if u, v := nearest(l, class, tx, ty, 2); u >= 0 {
					e = entry(u, v, ring)
				}
			}
			if e == 0 && has_plate {
				if u, v := nearest(l, class, tx, ty, 3); u >= 0 {
					e = entry(u, v, 255)
				}
			}
			entries[y * mw + x] = e
		}
	}
	return entries
}

// The new word as coverage over the box's map, lines centred, fitted (and
// scaled by size), shifted by (dx, dy) texels; pad keeps room for an outline.
@(private = "file")
word_cover :: proc(l: ^Label, f: ^Font, text: string, pad: i32, px_scale: f32) -> []u8 {
	S := i32(1) << l.scale
	mw, mh := l.w * S, l.h * S
	cover := make([]u8, mw * mh, context.temp_allocator)
	lines := strings.split(text, "|", context.temp_allocator)
	line_h := mh / i32(len(lines))
	px := f32(line_h - 2 * pad) * px_scale * l.size
	scale := stbtt.ScaleForPixelHeight(&f.info, px)
	ascent, descent, gap: i32
	stbtt.GetFontVMetrics(&f.info, &ascent, &descent, &gap)
	for line, n in lines {
		width: f32 = 0
		for r in line {
			aw, lsb: i32
			stbtt.GetCodepointHMetrics(&f.info, r, &aw, &lsb)
			width += f32(aw) * scale
		}
		sx := min(f32(mw - 2 * pad - 1) / max(width, 1), 1)
		pen := (f32(mw) - width * sx) / 2 + l.dx * f32(S)
		// Lines a little over the letters' height apart, centred together (a
		// smaller size draws them closer, not each in its half of the box).
		pitch := min(line_h, i32(px * 1.25 + f32(2 * pad)))
		top := (mh - pitch * i32(len(lines))) / 2
		base := top + i32(n) * pitch + (pitch + i32(f32(ascent + descent) * scale)) / 2 + i32(l.dy * f32(S))
		for r in line {
			w, h, xo, yo: i32
			bmp := stbtt.GetCodepointBitmap(&f.info, scale * sx, scale, r, &w, &h, &xo, &yo)
			if bmp != nil {
				for y in i32(0) ..< h {
					for x in i32(0) ..< w {
						cx, cy := i32(pen) + xo + x, base + yo + y
						if cx >= 0 && cy >= 0 && cx < mw && cy < mh {
							k := cy * mw + cx
							cover[k] = max(cover[k], bmp[y * w + x])
						}
					}
				}
				stbtt.FreeBitmap(bmp, nil)
			}
			aw, lsb: i32
			stbtt.GetCodepointHMetrics(&f.info, r, &aw, &lsb)
			pen += f32(aw) * scale * sx
		}
	}
	return cover
}

// A menu label: solid letters in one palette colour, a solid outline a
// texel round them in another, on the plate where the label has one. The
// colours are the old word's (by index, so every CLUT it is drawn with
// colours it alike): the brightest and darkest it used, or on a plate the
// one farthest from the plate; assets/labels.tsv may name them.
@(private = "file")
label_map_ui :: proc(l: ^Label, f: ^Font, text: string) -> []u32 {
	S := i32(1) << l.scale
	mw, mh := l.w * S, l.h * S
	entries := make([]u32, mw * mh, context.temp_allocator)
	count: [256]i32
	at: [256][2]i32
	opaque: i32 = 0
	for y in i32(0) ..< l.h {
		for x in i32(0) ..< l.w {
			i := index_at(l, l.u + x, l.v + y)
			if i != 0 {
				if count[i] == 0 {
					at[i] = {l.u + x, l.v + y}
				}
				count[i] += 1
				opaque += 1
			}
		}
	}
	plate: i32 = -1
	top: i32 = 0
	for c, i in count {
		// An ink or outline set by hand is never the plate (a bold outline
		// can outnumber the plate's texels).
		if i > 0 && c > top && i32(i) != l.ink && i32(i) != l.outline {
			top, plate = c, i32(i)
		}
	}
	// A plate: one colour fills much of a box that is mostly opaque (small
	// tags such as HP. are half letters).
	// labels.tsv outline -3: the old word is outlined letters over the
	// window, whatever fills its box (no plate; the outline chosen).
	plate_art := l.outline != -3 && top * 100 > l.w * l.h * 35 && opaque * 100 > l.w * l.h * 70
	has_plate := plate_art && !l.cleaned
	// labels.tsv outline -4: outlined in the old word's darkest colour even
	// where cleaned art keeps the plate (the battle commands: a dark stroke
	// round light letters on the button).
	ink, out := l.ink, l.outline == -3 || l.outline == -4 ? -1 : l.outline
	bright, dark := i32(-1), i32(-1)
	far: f32 = -1
	for c, i in count {
		if c == 0 || i == 0 || (has_plate && i32(i) == plate) {
			continue
		}
		li := luma(l, i32(i))
		if bright < 0 || li > luma(l, bright) {
			bright = i32(i)
		}
		if dark < 0 || li < luma(l, dark) {
			dark = i32(i)
		}
		if has_plate && abs(li - luma(l, plate)) > far {
			far, ink = abs(li - luma(l, plate)), l.ink >= 0 ? l.ink : i32(i)
		}
	}
	if ink < 0 {
		ink = bright
	}
	if l.outline == -4 && !has_plate && dark >= 0 && dark != ink {
		out = dark
	}
	if out == -1 {
		out = has_plate || dark == ink ? -2 : dark
		// Without its plate (cleaned art, or [text] label_plates off) a word
		// that had one is outlined in the plate's colour, as the game's
		// letters are: a stroke round them, not a filled box.
		if plate_art && !has_plate && plate >= 0 && plate != ink {
			out = plate
		}
	}
	if ink < 0 || count[ink] == 0 {
		return entries
	}
	// On a plate the letters need no outline (its soft edge would blend over
	// what is under the tab: a light halo).
	outlined := !has_plate && out >= 0 && count[out] > 0
	cover := word_cover(l, f, text, outlined ? S : 0, 1.0)
	// Letters blend over the plate or the outline (the region's back texel,
	// render/replace.odin), so their edges are smooth with no halo.
	pack :: proc(t: [2]i32) -> u32 {
		return u32(t.x) | u32(t.y) << 8
	}
	entry :: proc(t: [2]i32, c: u8, mode: u32) -> u32 {
		return u32(t.x) | u32(t.y) << 8 | u32(c) << 16 | mode << 24
	}
	back: u32 = 0
	if has_plate {
		back = pack(at[plate])
	} else if outlined {
		back = pack(at[out])
	}
	at_cover :: proc(cover: []u8, mw, mh, x, y: i32) -> u8 {
		return x >= 0 && y >= 0 && x < mw && y < mh ? cover[y * mw + x] : 0
	}
	// The new word's box, the plate drawn only round it (a tab as wide as the
	// new word, not the old one's): PLATE_PAD entries each side.
	bx0, by0, bx1, by1 := mw, mh, i32(-1), i32(-1)
	for y in i32(0) ..< mh {
		for x in i32(0) ..< mw {
			if cover[y * mw + x] > 0 {
				bx0, by0 = min(bx0, x), min(by0, y)
				bx1, by1 = max(bx1, x), max(by1, y)
			}
		}
	}
	PLATE_PAD := S + S / 2
	bx0, by0, bx1, by1 = bx0 - PLATE_PAD, by0 - PLATE_PAD / 2, bx1 + PLATE_PAD, by1 + PLATE_PAD / 2
	// And at least over the old word (its ink's texels, a loose word's
	// shades too, and a texel round them for the outline), so none of it
	// shows past a shorter new one (the world map Menu tab's shades did).
	if has_plate {
		for y in i32(0) ..< l.h {
			for x in i32(0) ..< l.w {
				// A loose word's every colour but the plate's; elsewhere its ink
				// (a button's body round the word keeps its own shades).
				if i := index_at(l, l.u + x, l.v + y); i == ink || l.loose && i != 0 && i != plate {
					bx0, by0 = min(bx0, (x - 1) * S), min(by0, (y - 1) * S)
					bx1, by1 = max(bx1, (x + 2) * S - 1), max(by1, (y + 2) * S - 1)
				}
			}
		}
	}
	// A loose word's box keeps the colours its surroundings show too (the
	// gauge's frame and bar); the old word's other colours (its ink, outline
	// and their shades) go.
	keep: [256]bool
	if l.loose {
		for x in l.u - 1 ..= l.u + l.w {
			keep[index_at(l, x, l.v - 1)] = true
			keep[index_at(l, x, l.v + l.h)] = true
		}
		for y in l.v - 1 ..= l.v + l.h {
			keep[index_at(l, l.u - 1, y)] = true
			keep[index_at(l, l.u + l.w, y)] = true
		}
		keep[0] = false
	}
	for y in i32(0) ..< mh {
		for x in i32(0) ..< mw {
			c := cover[y * mw + x]
			ring: u8 = 0
			if outlined {
				// A round outline (a square one reads as a box round each
				// letter, cut where the cell ends).
				for dy in i32(-S) ..= S {
					for dx in i32(-S) ..= S {
						if dx * dx + dy * dy <= S * S {
							ring = max(ring, at_cover(cover, mw, mh, x + dx, y + dy))
						}
					}
				}
			}
			e: u32 = 0
			switch {
			case c > 0 && (has_plate || (outlined && ring == 255)):
				e = entry(at[ink], c, 2)
			case c > 0:
				e = entry(at[ink], c, 1)
			case ring > 0:
				e = entry(at[out], ring, 1)
			case has_plate && x >= bx0 && x <= bx1 && y >= by0 && y <= by1:
				e = entry(at[plate], 255, 1)
			case has_plate:
				// Past the plate (which covers the old word): the game's own
				// art, as a button's body round its word.
				tx, ty := l.u + x / S, l.v + y / S
				if index_at(l, tx, ty) != 0 {
					e = entry({tx, ty}, 255, 1)
				}
			}
			// A word drawn over part of a larger box (loose): what of the box
			// shows through the word's cell (a gauge's frame or bar) keeps
			// its own texel; only the old word's ink and outline go.
			if e == 0 && l.loose {
				tx, ty := l.u + x / S, l.v + y / S
				if i := index_at(l, tx, ty); i != 0 && i != ink && i != out && keep[i] {
					e = entry({tx, ty}, 255, 1)
				}
			}
			entries[y * mw + x] = e
		}
	}
	l.back = back
	return entries
}

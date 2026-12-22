// Hi-res replacements of texture regions (not a PS1 feature): a port gives a
// region of a texture page (its page, colour depth, u/v rectangle) a map at
// 2^scale entries per texel. In the hi-res target a rectangle drawn from the
// region reads, for each pixel, the map entry under it:
//
//   bits  0..7   u of the texel whose colour the pixel takes (in its page)
//   bits  8..15  v of that texel
//   bits 16..23  coverage, 0..255 (the pixel blends over what is under it)
//   bits 24..31  0 leaves the pixel out; 1 blends it over what is under the
//                rectangle; 2 over the region's back texel (a label's plate),
//                kept in the word before the map (u | v << 8, 0 none)
//
// So the shape is the map's, sharp at the target's resolution, while the
// colour still comes from the game's texture through its CLUT: palettes,
// selection colours, gradients and fades stay the game's. VRAM is never
// changed. The GPU backend reads the maps from the VRAM buffer, past VRAM
// (REPLACE_WORDS words); the software target draws covered pixels whole.
package psx_render

import "core:fmt"

import "core:slice"

// Room for every map, in u32 entries (the world map's place and region
// names alone take about 1.5M).
REPLACE_WORDS :: 1 << 23

@(private)
Replace_Region :: struct {
	tex_x, tex_y: i32, // the texture page's VRAM origin
	tp:           u32, // its colour depth (0 4-bit, 1 8-bit, 2 15-bit)
	u0, v0, w, h: i32, // the region, in texels
	scale:        u32, // log2 entries per texel
	at:           i32, // its first entry in replace_map
	// The art it was made over (tex_hash_vram when set): the same place in
	// VRAM holds other art on other screens (the save screen's "Memory Card"
	// where a battle has "Attack"), so it applies only while that art is
	// there, checked again whenever its cells change (vram_gen_sig).
	hash:         u64,
	sig:          u32,
	art_ok:       bool,
	// Applies inside any rectangle drawn over it (a word drawn as part of a
	// larger box, as the battle's HP gauge draws its Hp and Ap).
	loose:        bool,
	// Its CLUT, or clut_x -1 any: VRAM keeps a screen's art after it, and
	// another screen draws the same texels with its own CLUT (the world
	// map's Menu panel over the title's words, still in page 640).
	clut_x, clut_y: i32,
}

@(private)
replace: struct {
	regions: [dynamic]Replace_Region,
	map_:    [dynamic]u32,
	dirty:   bool, // the GPU's copy is behind
	on:      bool,
}

// Add or replace the map of a region; entries are w << scale by h << scale,
// row by row.
replace_set :: proc(tex_x, tex_y: i32, tp: u32, u0, v0, w, h: i32, scale: u32, entries: []u32, back: u32 = 0, loose := false, clut_x: i32 = -1, clut_y: i32 = -1) -> bool {
	n := int(w << scale) * int(h << scale)
	if len(entries) != n {
		return false
	}
	art := tex_hash_vram(tex_x, tex_y, tp, u0, v0, u0 + w - 1, v0 + h - 1)
	for &r in replace.regions {
		if r.tex_x == tex_x && r.tex_y == tex_y && r.tp == tp && r.u0 == u0 && r.v0 == v0 && r.w == w && r.h == h && r.scale == scale {
			copy(replace.map_[r.at:][:n], entries)
			replace.map_[r.at - 1] = back
			r.hash, r.sig, r.art_ok, r.loose = art, ~u32(0), false, loose
			r.clut_x, r.clut_y = clut_x, clut_y
			replace.dirty = true
			return true
		}
	}
	if len(replace.map_) + n + 1 > REPLACE_WORDS {
		// Said once: a full map silently dropped every label after it.
		@(static) told := false
		if !told {
			told = true
			fmt.eprintln("replace: map full, some redrawn words are left out")
		}
		return false
	}
	append(&replace.map_, back)
	at := i32(len(replace.map_))
	append(&replace.map_, ..entries)
	append(&replace.regions, Replace_Region{tex_x, tex_y, tp, u0, v0, w, h, scale, at, art, ~u32(0), false, loose, clut_x, clut_y})
	replace.dirty = true
	return true
}

// Turn every replacement on or off (the regions stay).
replace_enable :: proc(on: bool) {
	replace.on = on
}

// The region a rectangle drawn with texels u..u+w-1, v..v+h-1 of the
// current texture page is drawn round, if any: its pixels inside the region
// read the map, the rest the game's texels as always.
@(private)
replace_find :: proc(st: ^Draw_State, m: ^Prim_Mode, u, v, w, h: i32) -> (^Replace_Region, bool) {
	if !replace.on || !m.textured || st.flip_x || st.flip_y {
		return nil, false
	}
	// A texture window (E2) tiles a few texels elsewhere on the page: the
	// draw's u, v are not the texels it shows (the battle's name box, a
	// frame tiled over u 0..72 that would cross the HUD's "HP.").
	if st.tw_mask_x != 0 || st.tw_mask_y != 0 {
		return nil, false
	}
	for &r in replace.regions {
		if r.tex_x == st.tex_x && r.tex_y == st.tex_y && r.tp == st.tp &&
		   (r.clut_x < 0 || r.tp == 2 || r.clut_x == m.clut_x && r.clut_y == m.clut_y) &&
		   u < r.u0 + r.w && v < r.v0 + r.h && u + w > r.u0 && v + h > r.v0 &&
		   // Drawn round the region (a label's slot is wider than its word),
		   // not a larger piece of the page that happens to cross it (an
		   // atlas's window frames): starting at most a cell before it and
		   // reaching at most a few cells past it.
		   (!rect_pieces || r.loose && u >= r.u0 && v >= r.v0 && u + w <= r.u0 + r.w && v + h <= r.v0 + r.h) &&
		   (r.loose || u >= r.u0 - 8 && v >= r.v0 - 4 && u + w <= r.u0 + r.w + 32 && v + h <= r.v0 + r.h + 4) &&
		   // A word is drawn from its start: a piece starting inside it is
		   // other art reading those texels (a battle effect over the
		   // title's words left in VRAM showed "SIO" of PRESSIONE). Taller
		   // regions are glyph sheets, drawn a letter at a time.
		   (r.loose || r.h > 24 || u <= r.u0 + 4 && v <= r.v0 + 4) {
			hx0, hx1 := tex_hx(r.tp, r.u0), tex_hx(r.tp, r.u0 + r.w - 1)
			sig := vram_gen_sig(r.tex_x + hx0, r.tex_y + r.v0, hx1 - hx0 + 1, r.h)
			if sig != r.sig {
				r.sig = sig
				r.art_ok = tex_hash_vram(r.tex_x, r.tex_y, r.tp, r.u0, r.v0, r.u0 + r.w - 1, r.v0 + r.h - 1) == r.hash
			}
			if !r.art_ok {
				continue
			}
			if sprites_on() {
				sprite_word_seen(&r, m.clut_x, m.clut_y)
			}
			return &r, true
		}
	}
	return nil, false
}

// The map entry for target pixel (x, y) of a rectangle at VRAM (x0, y0)
// starting at texel (u0, v0), the target k times finer than VRAM.
// inside is false past the map: the pixel takes the game's texel.
@(private)
replace_entry :: #force_inline proc(r: ^Replace_Region, k: i32, x, y, x0, y0, u0, v0: i32) -> (e: u32, inside: bool) {
	s := r.scale
	// The pixel's centre, in map entries from the rectangle's origin.
	// (As Odin binds `>>` before `+`, only the half step is scaled down.)
	fx := (x << s) + floor_div((i32(1) << s) >> 1, k) - (x0 << s)
	fy := (y << s) + floor_div((i32(1) << s) >> 1, k) - (y0 << s)
	mu := ((u0 - r.u0) << s) + fx
	mv := ((v0 - r.v0) << s) + fy
	mw, mh := r.w << s, r.h << s
	if mu < 0 || mv < 0 || mu >= mw || mv >= mh {
		return 0, false
	}
	return replace.map_[r.at + mv * mw + mu], true
}

// A replaced rectangle on the software hi-res target: each pixel the map
// covers (at least half) takes its texel's colour; the rest are left.
@(private)
replace_rect_cpu :: proc(ra: ^Raster, m: ^Prim_Mode, r: ^Replace_Region, x0, y0, w, h, cr, cg, cb, u0, v0: i32) #no_bounds_check {
	st := &ra.e.st
	ra.tm = texel_map(st, m)
	k := ra.t.scale
	xs := max(x0, st.x1) * k
	xe := ((min(x0 + w - 1, st.x2) + 1) * k) - 1
	ys := max(y0, st.y1) * k
	ye := ((min(y0 + h - 1, st.y2) + 1) * k) - 1
	for y := ys; y <= ye; y += 1 {
		if !raster_mine(ra, y) {
			continue
		}
		for x := xs; x <= xe; x += 1 {
			e, inside := replace_entry(r, k, x, y, x0, y0, u0, v0)
			if !inside {
				plot(u32, {.Generic}, ra, m, x, y, cr, cg, cb, u0 + floor_div(x, k) - x0, v0 + floor_div(y, k) - y0, 0)
				continue
			}
			if e >> 24 == 0 || (e >> 16) & 255 < 128 {
				continue
			}
			plot(u32, {.Generic}, ra, m, x, y, cr, cg, cb, i32(e & 255), i32((e >> 8) & 255), 0)
		}
	}
}

// Where a rectangle (texels u.., v.., w x h of the current page) is cut so
// that each loose region it covers (a word inside a larger box) gets a
// piece of its own: offsets from its corner, 0 and w (h) at the ends.
// Without two or more such regions, the one piece.
// Set while a rectangle is drawn in those pieces: a piece takes only the
// loose region it lies in, not another word that its small size would fit.
rect_pieces := false

replace_cuts :: proc(st: ^Draw_State, m: ^Prim_Mode, u, v, w, h: i32) -> (cu, cv: []i32) {
	@(static) bu, bv: [10]i32
	nu, nv := 1, 1
	bu[0], bv[0] = 0, 0
	if replace.on && m.textured && !st.flip_x && !st.flip_y {
		hits := 0
		for &r in replace.regions {
			if !r.loose || r.tex_x != st.tex_x || r.tex_y != st.tex_y || r.tp != st.tp ||
			   u >= r.u0 + r.w || v >= r.v0 + r.h || u + w <= r.u0 || v + h <= r.v0 {
				continue
			}
			hits += 1
			for c in ([2]i32{r.u0 - u, r.u0 + r.w - u}) {
				if c > 0 && c < w && nu < len(bu) - 1 {
					bu[nu] = c
					nu += 1
				}
			}
			for c in ([2]i32{r.v0 - v, r.v0 + r.h - v}) {
				if c > 0 && c < h && nv < len(bv) - 1 {
					bv[nv] = c
					nv += 1
				}
			}
		}
		if hits < 2 {
			nu, nv = 1, 1
		}
	}
	bu[nu], bv[nv] = w, h
	nu += 1
	nv += 1
	slice.sort(bu[:nu])
	slice.sort(bv[:nv])
	return dedup(bu[:nu]), dedup(bv[:nv])
}

@(private = "file")
dedup :: proc(a: []i32) -> []i32 {
	n := 0
	for x, i in a {
		if i == 0 || x != a[n - 1] {
			a[n] = x
			n += 1
		}
	}
	return a[:n]
}

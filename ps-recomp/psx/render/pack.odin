// Texture packs (not a PS1 feature): upscaled art drawn in full colour in
// the hi-res target. An image covers a rectangle of one texture page as
// drawn with one CLUT (the in-game dump's names, render/sprite_dump.odin),
// at 2^scale pixels a texel; a textured pixel inside it takes the image's
// pixel under its place within the texel (16ths, from the primitive's
// interpolated u, v) instead of the game's texel, then is shaded, faded and
// blended as the texel would be. Alpha 0 leaves a hole, partial alpha blends
// over what is under. Only the GPU backend draws them; VRAM is not changed.
//
// The pack buffer (draw.frag's pc.pack), u32 words:
//
//   [0]            images, 0 when none
//   [1 .. 2048]    per 16x16-halfword VRAM cell (64 a row): its list, 0 none
//   lists          count, then each image's record offset
//   records        8 words each: page x | y << 16, depth, CLUT x | y << 16,
//                  u0 | v0 << 8 | (w-1) << 16 | (h-1) << 24, pixels' offset,
//                  scale, on (the art it replaces is in VRAM), 0
//   pixels         ARGB, (w << scale) a row
package psx_render

import "core:strings"
import "core:time"

Pack_Image :: struct {
	tex_x, tex_y:   i32,
	tp:             u32,
	clut_x, clut_y: i32,
	u0, v0, w, h:   i32,
	scale:          u32,
	argb:           []u32, // (w << scale) x (h << scale)
	// tex_hash_vram of the art it replaces (0: drawn whatever VRAM holds).
	hash:           u64,
	// The file it came from (pack_inspect).
	name:           string,
}

@(private)
tex_pack: struct {
	words: [dynamic]u32,
	dirty: bool,
	// Each hashed image: where its record is and what to check it against.
	checks: [dynamic]Pack_Check,
	gen:    u32, // vram_gen_any when last checked
	// Where the records start, and each image's file (pack_inspect).
	recs:   int,
	names:  [dynamic]string,
}

@(private)
Pack_Check :: struct {
	rec:                     int,
	tex_x, tex_y:            i32,
	tp:                      u32,
	u0, v0, u1, v1:          i32,
	hash:                    u64,
	sig:                     u32,
	active:                  bool,
	// How many hashes in a row came within CHURN_WAIT of the last, and
	// when it was last hashed: an area rewritten every frame (a screen
	// copy) is hashed at most every CHURN_WAIT.
	churn:                   u8,
	at:                      time.Tick,
}

@(private = "file")
PACK_CELLS :: 64 * 32

// Lay the images out in the pack buffer (none clears it).
pack_build :: proc(imgs: []Pack_Image) {
	clear(&tex_pack.words)
	clear(&tex_pack.checks)
	for n in tex_pack.names {
		delete(n)
	}
	clear(&tex_pack.names)
	tex_pack.dirty = true
	tex_pack.gen = vram_gen_any - 1
	if len(imgs) == 0 {
		return
	}
	cells: [PACK_CELLS][dynamic]int
	defer for &c in cells {
		delete(c)
	}
	for im, i in imgs {
		shift := im.tp == 0 ? 2 : im.tp == 1 ? 1 : 0
		hx0, hx1 := im.tex_x + (im.u0 >> u32(shift)), im.tex_x + ((im.u0 + im.w - 1) >> u32(shift))
		hy0, hy1 := im.tex_y + im.v0, im.tex_y + im.v0 + im.h - 1
		for cy := hy0 >> 4; cy <= hy1 >> 4; cy += 1 {
			for cx := hx0 >> 4; cx <= hx1 >> 4; cx += 1 {
				append(&cells[(cy & 31) * 64 + (cx & 63)], i)
			}
		}
	}
	resize(&tex_pack.words, 1 + PACK_CELLS)
	tex_pack.words[0] = u32(len(imgs))
	for c, n in cells {
		if len(c) == 0 {
			continue
		}
		tex_pack.words[1 + n] = u32(len(tex_pack.words))
		append(&tex_pack.words, u32(len(c)))
		for i in c {
			append(&tex_pack.words, 0) // the record's offset, below
		}
	}
	recs := len(tex_pack.words)
	tex_pack.recs = recs
	for im in imgs {
		append(&tex_pack.names, strings.clone(im.name))
	}
	resize(&tex_pack.words, recs + 8 * len(imgs))
	for c, n in cells {
		if len(c) == 0 {
			continue
		}
		at := int(tex_pack.words[1 + n]) + 1
		for i, j in c {
			tex_pack.words[at + j] = u32(recs + 8 * i)
		}
	}
	for im, i in imgs {
		r := tex_pack.words[recs + 8 * i:][:8]
		r[0] = u32(im.tex_x) | u32(im.tex_y) << 16
		r[1] = im.tp
		r[2] = u32(im.clut_x) | u32(im.clut_y) << 16
		r[3] = u32(im.u0) | u32(im.v0) << 8 | u32(im.w - 1) << 16 | u32(im.h - 1) << 24
		r[4] = u32(len(tex_pack.words))
		r[5] = im.scale
		// Record word 6: on. A hashed image starts off, until VRAM is seen
		// to hold its art (pack_check).
		r[6] = im.hash == 0 ? 1 : 0
		if im.hash != 0 {
			append(&tex_pack.checks, Pack_Check{recs + 8 * i, im.tex_x, im.tex_y, im.tp, im.u0, im.v0, im.u0 + im.w - 1, im.v0 + im.h - 1, im.hash, ~u32(0), false, 0, {}})
		}
		append(&tex_pack.words, ..im.argb)
	}
}

// Words the pack takes now.
pack_words :: proc() -> int {
	return len(tex_pack.words)
}

// Turn each hashed image on while VRAM holds the art it was made from,
// checking those whose cells changed since the last call. Calls set(word,
// value) for each record word changed.
@(private = "file")
CHURN_AFTER :: 8
@(private = "file")
CHURN_WAIT :: 100 * time.Millisecond

pack_check :: proc(set: proc(at: int, v: u32), reads: ^Cells = nil) {
	if len(tex_pack.checks) == 0 || vram_gen_any == tex_pack.gen {
		return
	}
	// With reads, only the pictures those cells hold are hashed again: a
	// copy that rewrites a texture page every frame (the crater's screen
	// copy) would otherwise rehash its pictures on every draw. The others
	// wait for a draw that reads them.
	skipped := false
	// Pictures of one area under other CLUTs hash the same texels: once.
	Area :: struct {
		x, y: i32,
		tp:   u32,
		u0, v0, u1, v1: i32,
	}
	now := time.tick_now()
	@(static) seen: map[Area]u64
	clear(&seen)
	for &c in tex_pack.checks {
		hx0, hx1 := tex_hx(c.tp, c.u0), tex_hx(c.tp, c.u1)
		x, y, w, h := c.tex_x + hx0, c.tex_y + c.v0, hx1 - hx0 + 1, c.v1 - c.v0 + 1
		if reads != nil && !cells_any(reads, x, y, w, h) {
			skipped = true
			continue
		}
		sig := vram_gen_sig(x, y, w, h)
		if sig == c.sig {
			continue
		}
		if c.churn >= CHURN_AFTER && time.tick_diff(c.at, now) < CHURN_WAIT {
			skipped = true
			continue
		}
		c.churn = time.tick_diff(c.at, now) < CHURN_WAIT ? min(c.churn + 1, CHURN_AFTER) : 0
		c.sig = sig
		c.at = now
		key := Area{c.tex_x, c.tex_y, c.tp, c.u0, c.v0, c.u1, c.v1}
		hash, ok := seen[key]
		if !ok {
			hash = tex_hash_vram(c.tex_x, c.tex_y, c.tp, c.u0, c.v0, c.u1, c.v1)
			seen[key] = hash
		}
		on := hash == c.hash
		if on != c.active {
			c.active = on
			tex_pack.words[c.rec + 6] = u32(on)
			set(c.rec + 6, u32(on))
		}
	}
	if !skipped {
		tex_pack.gen = vram_gen_any
	}
}

// Whether any of VRAM area x, y, w x h's 8x8 cells is set in m.
cells_any :: proc(m: ^Cells, x, y, w, h: i32) -> bool {
	x0, x1 := max(x, 0) / 8, min(x + w - 1, VRAM_W - 1) / 8
	y0, y1 := max(y, 0) / 8, min(y + h - 1, VRAM_H - 1) / 8
	if x0 > x1 || y0 > y1 {
		return false
	}
	bits := (~u128(0) >> u32(127 - (x1 - x0))) << u32(x0)
	for cy in y0 ..= y1 {
		if m[cy] & bits != 0 {
			return true
		}
	}
	return false
}

// Whether an active picture of the pack covers texels u0..u1, v0..v1 of a
// page with that CLUT: a word redrawn there (qol/labels.odin) shows that cleaned
// picture round its letters instead of a plate.
pack_covers :: proc(tex_x, tex_y: i32, tp: u32, clut_x, clut_y, u0, v0, u1, v1: i32) -> bool {
	for c in tex_pack.checks {
		if c.active && c.tex_x == tex_x && c.tex_y == tex_y && c.tp == tp && tex_pack.words[c.rec + 2] == u32(clut_x) | u32(clut_y) << 16 && c.u0 <= u0 && c.v0 <= v0 && c.u1 >= u1 && c.v1 >= v1 {
			return true
		}
	}
	return false
}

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
//                  scale, on (the art it replaces is in VRAM), tone (r | g <<
//                  8 | b << 16, 128 for 1x; 0 none)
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
	// For the tone match (pack_tone): the image's CLUT, the average colour
	// of its own opaque pixels, the average of the art it replaces when
	// that was last read whole, and the average of the palette then (a
	// fade rewrites the palette, which scales the art with it).
	clut_x, clut_y:          i32,
	mean:                    [3]f32,
	art:                     [3]f32,
	art_clut:                [3]f32,
	tone:                    u32,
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
			append(
				&tex_pack.checks,
				Pack_Check {
					rec = recs + 8 * i,
					tex_x = im.tex_x,
					tex_y = im.tex_y,
					tp = im.tp,
					u0 = im.u0,
					v0 = im.v0,
					u1 = im.u0 + im.w - 1,
					v1 = im.v0 + im.h - 1,
					hash = im.hash,
					sig = ~u32(0),
					clut_x = im.clut_x,
					clut_y = im.clut_y,
					mean = argb_mean(im.argb),
				},
			)
		}
		append(&tex_pack.words, ..im.argb)
	}
}

// Keep an upscaled picture at the tone of the art it replaces: an upscaler
// that lightened or tinted a picture leaves it beside the game's own art
// (the half of a battle arena's ground the pack has no picture for), and
// the two meet along a straight seam. The picture's own detail is kept:
// only its average is brought back to the original's.
pack_tone: bool = true

// Least and most the tone may scale a channel.
@(private = "file")
TONE_LO :: 0.4
@(private = "file")
TONE_HI :: 2.5
// Below this the average is too dark to divide by.
@(private = "file")
TONE_FLOOR :: 4.0

// The average colour of the opaque pixels of argb.
@(private = "file")
argb_mean :: proc(argb: []u32) -> (m: [3]f32) {
	n := 0
	sum: [3]f64
	for p in argb {
		if p >> 24 < 128 {
			continue
		}
		sum += {f64((p >> 16) & 0xff), f64((p >> 8) & 0xff), f64(p & 0xff)}
		n += 1
	}
	if n == 0 {
		return
	}
	for i in 0 ..< 3 {
		m[i] = f32(sum[i] / f64(n))
	}
	return
}

// The average colour of the art c replaces, as VRAM holds it now.
@(private = "file")
vram_mean :: proc(c: ^Pack_Check) -> (m: [3]f32) {
	n := 0
	sum: [3]f64
	for v in c.v0 ..= c.v1 {
		for u in c.u0 ..= c.u1 {
			t := tex_texel(c.tex_x, c.tex_y, c.tp, c.clut_x, c.clut_y, u, v)
			if t == 0 {
				continue
			}
			r := f64((t & 31) << 3 | (t & 31) >> 2)
			g := f64(((t >> 5) & 31) << 3 | ((t >> 5) & 31) >> 2)
			b := f64(((t >> 10) & 31) << 3 | ((t >> 10) & 31) >> 2)
			sum += {r, g, b}
			n += 1
		}
	}
	if n == 0 {
		return
	}
	for i in 0 ..< 3 {
		m[i] = f32(sum[i] / f64(n))
	}
	return
}

// What a 32x32 patch of the page in use looks like: its mean colour, and
// whether it is flat, almost one colour with nothing drawn on it. The
// battle arena's blank filler is flat and the port leaves it undrawn, while
// the stage's own patches give the colour the ground past it is filled with
// (port arena_ground.odin); a patch of real ground is never flat, so a
// floor is never taken away by mistake. Measured over every fourth texel.
PATCH_FLAT :: 14
patch_look :: proc(tex_x, tex_y: i32, clut_x, clut_y, u0, v0: i32) -> (mean: [3]f32, flat: bool) {
	n := 0
	sum: [3]f32
	cols: [64][3]f32
	for v := v0; v < v0 + 32; v += 4 {
		for u := u0; u < u0 + 32; u += 4 {
			t := tex_texel(tex_x, tex_y, gpu.tp, clut_x, clut_y, u, v)
			if t == 0 {
				continue
			}
			c := [3]f32 {
				f32((t & 31) << 3 | (t & 31) >> 2),
				f32(((t >> 5) & 31) << 3 | ((t >> 5) & 31) >> 2),
				f32(((t >> 10) & 31) << 3 | ((t >> 10) & 31) >> 2),
			}
			cols[n] = c
			sum += c
			n += 1
		}
	}
	// Nothing drawn at all is not a floor to keep either.
	if n < 32 {
		return {}, true
	}
	mean = sum / f32(n)
	off: f32
	for c in cols[:n] {
		off += abs(c.r - mean.r) + abs(c.g - mean.g) + abs(c.b - mean.b)
	}
	return mean, off / f32(n * 3) < PATCH_FLAT
}

// The 16-bit texel at u, v of a page, through a CLUT (0 is the clear one).
@(private = "file")
tex_texel :: proc(tex_x, tex_y: i32, tp: u32, clut_x, clut_y, u, v: i32) -> u16 {
	row := ((tex_y + v) & (VRAM_H - 1)) * VRAM_W
	index: i32
	switch tp {
	case 0:
		w := vram[row + ((tex_x + (u >> 2)) & (VRAM_W - 1))]
		index = i32(w >> (u32(u & 3) * 4)) & 0xf
	case 1:
		w := vram[row + ((tex_x + (u >> 1)) & (VRAM_W - 1))]
		index = i32(w >> (u32(u & 1) * 8)) & 0xff
	case:
		return vram[row + ((tex_x + u) & (VRAM_W - 1))]
	}
	return vram[(clut_y & (VRAM_H - 1)) * VRAM_W + ((clut_x + index) & (VRAM_W - 1))]
}

// Write c's tone word from the averages measured for it.
@(private = "file")
pack_tone_set :: proc(c: ^Pack_Check, set: proc(at: int, v: u32)) {
	tone := pack_tone_of(c)
	if tone == c.tone {
		return
	}
	c.tone = tone
	tex_pack.words[c.rec + 7] = tone
	set(c.rec + 7, tone)
}

@(private = "file")
pack_tone_of :: proc(c: ^Pack_Check) -> u32 {
	if !pack_tone || !c.active {
		return 0
	}
	want := c.art
	have := c.mean
	k: [3]u32
	for i in 0 ..< 3 {
		if have[i] < TONE_FLOOR || want[i] < TONE_FLOOR {
			return 0
		}
		g := clamp(want[i] / have[i], TONE_LO, TONE_HI)
		k[i] = u32(clamp(g * 128 + 0.5, 1, 255))
	}
	if k == {128, 128, 128} {
		return 0
	}
	return k[0] | k[1] << 8 | k[2] << 16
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
			if on {
				c.art, c.art_clut = vram_mean(&c), clut_mean(&c)
			}
			pack_tone_set(&c, set)
		}
	}
	if !skipped {
		tex_pack.gen = vram_gen_any
	}
	// A fade rewrites the palette without touching the page, so the art an
	// image replaces changes colour while its texels stay: the tone follows
	// by the palette's own average, which costs 256 reads and no more.
	if pack_tone {
		for &c in tex_pack.checks {
			if !c.active {
				continue
			}
			now := clut_mean(&c)
			if abs(now.r - c.art_clut.r) + abs(now.g - c.art_clut.g) + abs(now.b - c.art_clut.b) < 1 {
				continue
			}
			for i in 0 ..< 3 {
				if c.art_clut[i] > TONE_FLOOR {
					c.art[i] *= now[i] / c.art_clut[i]
				}
			}
			c.art_clut = now
			pack_tone_set(&c, set)
		}
	}
}

// The average colour of c's palette, skipping its clear entries.
@(private = "file")
clut_mean :: proc(c: ^Pack_Check) -> (m: [3]f32) {
	if c.tp > 1 {
		return {1, 1, 1}
	}
	n := c.tp == 0 ? i32(16) : 256
	sum: [3]f64
	k := 0
	for i in 0 ..< n {
		t := vram[(c.clut_y & (VRAM_H - 1)) * VRAM_W + ((c.clut_x + i) & (VRAM_W - 1))]
		if t == 0 {
			continue
		}
		sum += {f64(t & 31), f64((t >> 5) & 31), f64((t >> 10) & 31)}
		k += 1
	}
	if k == 0 {
		return
	}
	for i in 0 ..< 3 {
		m[i] = f32(sum[i] / f64(k))
	}
	return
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

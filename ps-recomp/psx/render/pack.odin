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
//                  scale, 0, 0
//   pixels         ARGB, (w << scale) a row
package psx_render

Pack_Image :: struct {
	tex_x, tex_y:   i32,
	tp:             u32,
	clut_x, clut_y: i32,
	u0, v0, w, h:   i32,
	scale:          u32,
	argb:           []u32, // (w << scale) x (h << scale)
}

@(private)
tex_pack: struct {
	words: [dynamic]u32,
	dirty: bool,
}

@(private = "file")
PACK_CELLS :: 64 * 32

// Lay the images out in the pack buffer (none clears it).
pack_build :: proc(imgs: []Pack_Image) {
	clear(&tex_pack.words)
	tex_pack.dirty = true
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
		append(&tex_pack.words, ..im.argb)
	}
}

// Words the pack takes now.
pack_words :: proc() -> int {
	return len(tex_pack.words)
}

// A screen's backdrop on its own (not a PS1 feature), for widescreen: while
// backdrop_clut names a CLUT word (a menu's backdrop, set by the game's port),
// every textured polygon drawn with it is also drawn here, from VRAM, into a
// 320x240 picture of the backdrop alone: no windows or text over it. The
// host widens the screen with it (window.odin edges_fill).
//
// The backdrop pieces are axis-aligned quads, some mirrored; each pixel takes
// the texel its centre maps to, as the PS1 draws a rectangle's texels.
package psx_render

BACKDROP_W :: 320
BACKDROP_H :: 240

// The CLUT word whose polygons make the backdrop; -1 none.
backdrop_clut: i32 = -1

// The backdrop picture (ARGB, 0 where nothing was drawn), and how many
// polygons drew into it since the host last took it.
backdrop_pix: [BACKDROP_W * BACKDROP_H]u32
backdrop_drawn: int
// Every backdrop polygon ever drawn: a change says the backdrop is on screen.
backdrop_total: u64

@(private)
backdrop_add :: proc(vs: []Vertex, m: ^Prim_Mode) {
	if backdrop_clut < 0 || !m.textured || len(vs) != 4 {
		return
	}
	if m.clut_x != (backdrop_clut & 0x3f) * 16 || m.clut_y != (backdrop_clut >> 6) & 0x1ff {
		return
	}
	// Corner 0, its neighbour along x (1) and along y (2).
	a, b, c := vs[0], vs[1], vs[2]
	if a.y != b.y || a.x != c.x || a.x == b.x || a.y == c.y {
		return
	}
	x0, x1 := min(a.x, b.x), max(a.x, b.x)
	y0, y1 := min(a.y, c.y), max(a.y, c.y)
	for py in y0 ..< y1 {
		ty := (f32(py) + 0.5 - f32(a.y)) / f32(c.y - a.y)
		v := i32(f32(a.v) + ty * f32(c.v - a.v))
		oy := py - gpu.off_y
		if oy < 0 || oy >= BACKDROP_H {
			continue
		}
		for px in x0 ..< x1 {
			ox := px - gpu.off_x
			if ox < 0 || ox >= BACKDROP_W {
				continue
			}
			tx := (f32(px) + 0.5 - f32(a.x)) / f32(b.x - a.x)
			u := i32(f32(a.u) + tx * f32(b.u - a.u))
			if c := backdrop_texel(u, v, m); c != 0 {
				backdrop_pix[oy * BACKDROP_W + ox] = c
			}
		}
	}
	backdrop_drawn += 1
	backdrop_total += 1
}

// The texel at (u, v) of the current texture page through the polygon's
// CLUT, as ARGB; 0 for the transparent colour.
@(private = "file")
backdrop_texel :: proc(u, v: i32, m: ^Prim_Mode) -> u32 {
	u, v := u & 0xff, v & 0xff
	row := ((gpu.tex_y + v) & (VRAM_H - 1)) * VRAM_W
	index: i32
	switch gpu.tp {
	case 0:
		w := vram[row + ((gpu.tex_x + u >> 2) & (VRAM_W - 1))]
		index = i32(w >> (u32(u & 3) * 4)) & 0xf
	case 1:
		w := vram[row + ((gpu.tex_x + u >> 1) & (VRAM_W - 1))]
		index = i32(w >> (u32(u & 1) * 8)) & 0xff
	case:
		c := vram[row + ((gpu.tex_x + u) & (VRAM_W - 1))]
		return backdrop_argb(c)
	}
	c := vram[(m.clut_y & (VRAM_H - 1)) * VRAM_W + ((m.clut_x + index) & (VRAM_W - 1))]
	return backdrop_argb(c)
}

@(private = "file")
backdrop_argb :: proc(c: u16) -> u32 {
	if c == 0 {
		return 0
	}
	r := u32(c & 31) << 3
	g := u32((c >> 5) & 31) << 3
	b := u32((c >> 10) & 31) << 3
	return 0xff000000 | (r | r >> 5) << 16 | (g | g >> 5) << 8 | (b | b >> 5)
}

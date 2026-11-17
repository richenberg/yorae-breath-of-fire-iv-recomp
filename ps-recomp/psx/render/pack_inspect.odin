// Which texture-pack images (pack.odin) the frames draw, and where: for
// finding the upscaled picture behind something that looks wrong (the
// host's F9). While pack_inspect.on, every textured draw is matched on the
// CPU against the pack's active records the way draw.frag matches it (the
// page, depth, CLUT and an overlap of the texel rectangles), and the
// screen box each image was drawn over is kept.
package psx_render

// An image of the pack and the VRAM drawing area it was drawn over (lo ..
// hi inclusive, drawing coordinates, offset applied).
Pack_Hit :: struct {
	img:    int,
	lo, hi: [2]i32,
}

pack_inspect: struct {
	on:   bool,
	hits: [dynamic]Pack_Hit,
}

// The file an image of the pack came from ("" when not named).
pack_image_name :: proc(img: int) -> string {
	if img < 0 || img >= len(tex_pack.names) {
		return ""
	}
	return tex_pack.names[img]
}

// Match d against the pack's active images.
@(private)
pack_inspect_draw :: proc(d: ^Draw) #no_bounds_check {
	if !d.m.textured || len(tex_pack.names) == 0 {
		return
	}
	u0, v0, u1, v1: i32
	lo, hi: [2]i32
	switch d.kind {
	case .Triangle:
		t := &d.tri
		u0, u1 = min(t.v0.u, t.v1.u, t.v2.u), max(t.v0.u, t.v1.u, t.v2.u)
		v0, v1 = min(t.v0.v, t.v1.v, t.v2.v), max(t.v0.v, t.v1.v, t.v2.v)
		lo = {min(t.v0.x, t.v1.x, t.v2.x), min(t.v0.y, t.v1.y, t.v2.y)}
		hi = {max(t.v0.x, t.v1.x, t.v2.x), max(t.v0.y, t.v1.y, t.v2.y)}
	case .Rect:
		r := &d.rect
		if r.w <= 0 || r.h <= 0 {
			return
		}
		u0, v0, u1, v1 = r.u, r.v, r.u + r.w - 1, r.v + r.h - 1
		lo, hi = {r.x, r.y}, {r.x + r.w - 1, r.y + r.h - 1}
	case .Line, .Ghost:
		return
	}
	st := &d.env.st
	page := u32(st.tex_x) | u32(st.tex_y) << 16
	clut := u32(d.m.clut_x) | u32(d.m.clut_y) << 16
	for i in 0 ..< len(tex_pack.names) {
		at := tex_pack.recs + 8 * i
		if at + 8 > len(tex_pack.words) {
			break
		}
		r := tex_pack.words[at:][:8]
		if r[6] == 0 || r[0] != page || r[1] != st.tp || (st.tp < 2 && r[2] != clut) {
			continue
		}
		iu0, iv0 := i32(r[3] & 0xff), i32(r[3] >> 8 & 0xff)
		iu1, iv1 := iu0 + i32(r[3] >> 16 & 0xff), iv0 + i32(r[3] >> 24)
		if u1 < iu0 || u0 > iu1 || v1 < iv0 || v0 > iv1 {
			continue
		}
		// Each draw on its own: the host keeps those on the displayed
		// buffer and merges them per image.
		append(&pack_inspect.hits, Pack_Hit{i, lo, hi})
	}
}

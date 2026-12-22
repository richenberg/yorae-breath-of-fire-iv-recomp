// Water faces (not a PS1 feature): on a map water_hook says has water, a
// textured world face whose texture is water's is marked (Prim_Mode.water),
// and the hi-res drawing keeps that in the depth buffer's word (its lowest
// bit), so the frame pass mirrors the scene in the water's own pixels and
// nowhere else (frame.comp water_at), not in whatever is blue.
//
// A texture is water's when most of the face's texels are water-coloured
// (blue to teal, as frame.comp water_texel), decided once per texture (its
// page, depth, CLUT and the texel rectangle the face takes) and kept;
// water_override (a port's table, by water_key) says yes or no for a
// texture outright (a blue roof that is no water, a water the colour misses).
package psx_render

import "core:fmt"
import cpu "ps:psx/cpu"

// A texture's key: page, depth, CLUT and the texel rectangle a face takes
// (a map's textures share one page and CLUT, water beside wood).
water_key :: proc(tex_x, tex_y: i32, tp: u32, clut_x, clut_y, u0, v0, u1, v1: i32) -> u64 {
	return u64(tex_x >> 6) | u64(tex_y >> 8) << 4 | u64(tp) << 5 | u64(clut_x >> 4) << 7 | u64(clut_y & 511) << 13 | u64(u0 & 255) << 22 | u64(v0 & 255) << 30 | u64(u1 & 255) << 38 | u64(v1 & 255) << 46
}

// The port's say on a texture (water_key): true water, false not.
water_override: map[u64]bool
// Print each texture decided, its key and whether it is water
// (BOF4_WATER_DEBUG), to fill water_override's table.
water_debug: bool

@(private = "file")
wf: struct {
	seen:  map[u64]bool,
	stamp: u64, // the vblank the cache was last used
}

// Whether the water faces are being marked now.
water_on :: #force_inline proc() -> bool {
	if water_reflections <= 0 || !scene_3d || water_hook == nil {
		return false
	}
	ok, _ := water_hook()
	return ok
}

// Whether the world face vs (its texture st, m) is water.
@(private)
water_face :: proc(vs: []Vertex, st: ^Draw_State, m: ^Prim_Mode) -> bool {
	// A cache left unused a second (another map, a battle) starts again: the
	// same VRAM place holds other textures there.
	now := cpu.vblanks()
	if now - wf.stamp > 60 {
		clear(&wf.seen)
	}
	wf.stamp = now
	u0, v0, u1, v1 := i32(255), i32(255), i32(0), i32(0)
	for v in vs {
		u0, v0, u1, v1 = min(u0, v.u), min(v0, v.v), max(u1, v.u), max(v1, v.v)
	}
	key := water_key(st.tex_x, st.tex_y, st.tp, m.clut_x, m.clut_y, u0, v0, u1, v1)
	if w, ok := water_override[key]; ok {
		return w
	}
	if w, ok := wf.seen[key]; ok {
		return w
	}
	tm := texel_map(st, m)
	n := 0
	for j in 0 ..< 5 {
		for i in 0 ..< 5 {
			u := u0 + (u1 - u0) * (2 * i32(i) + 1) / 10
			v := v0 + (v1 - v0) * (2 * i32(j) + 1) / 10
			t := map_texel(&tm, u, v)
			if t != 0 && water_colour(t) {
				n += 1
			}
		}
	}
	// A third: a water texture's darker ripples miss the colour; wood and
	// stone have none.
	w := n >= 8
	wf.seen[key] = w
	if water_debug {
		fmt.eprintfln("water: key %x %s (%d/25 water texels, semi %v, page %d,%d tp %d clut %d,%d uv %d,%d-%d,%d)", key, w ? "WATER" : "no", n, m.semi, st.tex_x, st.tex_y, st.tp, m.clut_x, m.clut_y, u0, v0, u1, v1)
	}
	return w
}

// A 15-bit texel coloured as water (frame.comp water_texel, 8-bit scaled).
@(private = "file")
water_colour :: #force_inline proc(t: u16) -> bool {
	r, g, b := f32(t & 31) * 8.226, f32((t >> 5) & 31) * 8.226, f32((t >> 10) & 31) * 8.226
	hi := max(r, g, b)
	return hi > 36 && b > r * 1.12 + 10 && b > g * 0.7 && g > r * 0.85
}

// Sprites lit by their surroundings (not a PS1 feature): each frame shown is
// averaged into a coarse grid of colours (ambient_feed), and a character
// sprite (a textured quad without depth, or a host-camera sprite) drawn in
// the field or a battle takes, at light_sprites strength, the hue and
// brightness of the grid under its feet in the frame before: warm beside a
// fire, dim and blue in a cave. Its vertex colours carry it, so both
// backends draw it as the game's own shading.
package psx_render

import "core:slice"

light_sprites: i32 = 0 // 256ths, 0 off

// Ask for one grid even with the sprite light off: the battle's backdrop
// reads the ground's colour out of it (backdrop.odin). The ask is spent by
// the next frame read, so a later clear in the same frame cannot withdraw
// it: the hook runs again for every small fill of the interface.
ambient_extra: bool

// How much of the ground's hue a sprite takes, and the ground's level a
// sprite is drawn as is at (darker ground dims it, brighter barely lifts it).
@(private = "file")
AMB_HUE :: 0.35
@(private = "file")
AMB_MID :: 140

@(private = "file")
AMB_W :: 32
@(private = "file")
AMB_H :: 24

@(private = "file")
ambient: struct {
	grid: [AMB_H][AMB_W][3]i32,
	ok:   bool,
}

// The frame just shown (XRGB, w x h), averaged into the grid.
// Reading the frame for the grid alone is worth doing a few times a second,
// not every frame: a floor does not change colour in an eighth of a second.
@(private = "file")
AMB_EVERY :: 8

// Asks counted, not frames: the scene is drawn every other present, so a
// count of presents would fall in step with that and never meet an ask.
@(private = "file")
ambient_asks: u64

// The battle arena's own ground colour, measured by the port on the stage's
// texture patches as the game draws them (port arena_ground.odin), and used
// to fill the ground past the stage's edge (port backdrop.odin). It is
// measured and not read back from the picture because the fill is most of
// what the picture shows out there: a tone read off the frame fed itself.
arena_floor: struct {
	col: [3]f32,
	ok:  bool,
}

arena_tone :: proc(col: [3]f32) {
	arena_floor = {col, true}
}

arena_tone_clear :: proc() {
	arena_floor.ok = false
}

// Whether ambient_feed needs the picture's pixels.
ambient_wanted :: proc() -> bool {
	return light_sprites != 0 || ambient_extra && ambient_asks % AMB_EVERY == 0
}

// The pixels ambient_feed reads of a w x h frame, as offsets into it (so the
// frame can be fetched from the device a point at a time: gpu_frame_points).
ambient_points :: proc(w, h: i32, out: ^[dynamic]int) {
	clear(out)
	if w < AMB_W || h < AMB_H {
		return
	}
	for y4 in 0 ..< i32(AMB_H * 4) {
		y := y4 * h / (AMB_H * 4)
		for x4 in 0 ..< i32(AMB_W * 4) {
			append(out, int(y * w + x4 * w / (AMB_W * 4)))
		}
	}
}

ambient_feed :: proc(pix: []u32, w, h: i32) #no_bounds_check {
	asked := ambient_wanted()
	if ambient_extra {
		ambient_asks += 1
	}
	ambient_extra = false
	// A frame that was not read leaves the grid as it was: it is read a few
	// times a second and what it stands for, the light of the place, does
	// not change faster than that. Only a frame that cannot be read at all
	// takes the grid away.
	if !asked {
		return
	}
	if w < AMB_W || h < AMB_H || len(pix) < int(w * h) {
		ambient.ok = false
		return
	}
	for gy in 0 ..< i32(AMB_H) {
		for gx in 0 ..< i32(AMB_W) {
			sum: [3]i32
			n: i32
			for sy in 0 ..< i32(4) {
				y := (gy * 4 + sy) * h / (AMB_H * 4)
				for sx in 0 ..< i32(4) {
					x := (gx * 4 + sx) * w / (AMB_W * 4)
					c := pix[y * w + x]
					sum += {i32(c >> 16 & 255), i32(c >> 8 & 255), i32(c & 255)}
					n += 1
				}
			}
			ambient.grid[gy][gx] = sum / n
		}
	}
	ambient.ok = true
}

// One colour standing for the ground in the frame just shown: the middle
// cell, by brightness, of the picture's lower half. The middle one rather
// than the average, so the black past the arena's edge and the dark boxes of
// the interface do not drag it down, and a fire or a spell in the middle of
// the floor does not lift it.
ambient_ground :: proc() -> ([3]f32, bool) {
	if !ambient.ok {
		return {}, false
	}
	cells: [AMB_W * AMB_H]([4]i32)
	n := 0
	for gy in i32(AMB_H / 2) ..< i32(AMB_H) {
		for gx in i32(0) ..< i32(AMB_W) {
			c := ambient.grid[gy][gx]
			cells[n] = {c[0] + c[1] + c[2], c[0], c[1], c[2]}
			n += 1
		}
	}
	if n == 0 {
		return {}, false
	}
	slice.sort_by(cells[:n], proc(a, b: [4]i32) -> bool {
		return a[0] < b[0]
	})
	m := cells[n / 2]
	return {f32(m[1]), f32(m[2]), f32(m[3])}, true
}

// A sprite's corners tinted by the ground under it.
@(private)
ambient_tint :: proc(vs: []Vertex, m: ^Prim_Mode) {
	if !ambient.ok || !scene_3d {
		return
	}
	x0, x1, y1 := vs[0].x, vs[0].x, vs[0].y
	for v in vs[1:] {
		x0, x1, y1 = min(x0, v.x), max(x1, v.x), max(y1, v.y)
	}
	aw, ah := gpu.x2 - gpu.x1 + 1, gpu.y2 - gpu.y1 + 1
	if aw <= 0 || ah <= 0 {
		return
	}
	// The ground round its feet: three cells along the bottom edge.
	amb: [3]i32
	for k in i32(0) ..< 3 {
		x := x0 + (x1 - x0) * (k + 1) / 4 - gpu.x1
		y := y1 + 2 - gpu.y1
		gx := clamp(x * AMB_W / aw, 0, AMB_W - 1)
		gy := clamp(y * AMB_H / ah, 0, AMB_H - 1)
		amb += ambient.grid[gy][gx]
	}
	amb /= 3
	mean := max((amb[0] + amb[1] + amb[2]) / 3, 1)
	// Hue: each channel against the mean; brightness: the ground's against
	// a mid level, kept within a sensible range.
	// At least 0.8: dark painted ground (a cart's ruts) and the sprite's own
	// shadow at its feet are not shade, and darkened it too much.
	lit := clamp(f32(mean) / AMB_MID, 0.8, 1.05)
	if m.raw {
		m.raw = false
		for &v in vs {
			v.r, v.g, v.b = 0x80, 0x80, 0x80
		}
	}
	s := f32(light_sprites) / 256
	for c in 0 ..< 3 {
		t := clamp((1 + (f32(amb[c]) / f32(mean) - 1) * AMB_HUE) * lit, 0.4, 1.3)
		f := 1 + (t - 1) * s
		for &v in vs {
			p := c == 0 ? &v.r : c == 1 ? &v.g : &v.b
			p^ = clamp(i32(f32(p^) * f + 0.5), 0, 255)
		}
	}
}

// Picture effects in the style of HD-2D (not a PS1 feature), worked into
// the shown area as it is converted for the window, on the hi-res target
// only and while the host camera is up (see_through):
//
// - Depth of field: each pixel mixes toward a blurred copy of the picture
//   by how far its depth (HI_DEPTH) stands from the focus's, so the focus
//   and what is round it stay sharp while the far end of the scene and what
//   passes close by the lens go soft. Pixels without depth (menus, text,
//   character sprites, the sky) stay sharp. The blur is the glow's
//   (bloom.odin): the area averaged down to the PS1's resolution, blurred
//   across then down and stretched back bilinearly.
// - Colour grading: each channel out a mix of the three in, plus an offset,
//   as the field's map asks (Grade, set by the port's field code).
// - Vignette: the picture darkens toward its corners.
//
// They go on in that order, the glow added after the depth of field. The
// target itself is left as drawn. Integer arithmetic throughout, the same as
// the GPU's (shaders/bloom.comp and frame.comp), so both give the same
// pixels. Set from the config ([window] depth_of_field, vignette; the grade's
// own switch is the field code's).
package psx_render

import "core:math"

import "core:simd"
import cpu "../cpu"

depth_of_field := false
vignette := false

// Each channel out (r, g, b) in 256ths of each channel in, plus an offset
// in 256ths of a step; on while set again within GRADE_VBLANKS.
Grade :: struct {
	on:    bool,
	m:     [3][3]i32,
	add:   [3]i32,
	stamp: u64,
}
grade: Grade
@(private)
GRADE_VBLANKS :: 8

// The player's picture adjustments, applied after the grade on every screen
// (not only the field's): set by adjust_set.
adjust: Grade

// Brightness (-1..1 of full scale), contrast and saturation (1 as drawn),
// temperature (-1 cool .. 1 warm), as one matrix in adjust.
adjust_set :: proc(brightness, contrast, saturation, temperature: f64, colorblind := 0) {
	L := [3]f64{0.299, 0.587, 0.114}
	warm := [3]f64{1 + 0.12 * temperature, 1 + 0.02 * temperature, 1 - 0.12 * temperature}
	g := Grade{}
	for i in 0 ..< 3 {
		for j in 0 ..< 3 {
			v := (1 - saturation) * L[j]
			if i == j {
				v += saturation
			}
			g.m[i][j] = i32(math.round(v * contrast * warm[i] * 256))
		}
		g.add[i] = i32(math.round(((1 - contrast) * 128 + brightness * 255) * 256 * warm[i]))
	}
	g.on = brightness != 0 || contrast != 1 || saturation != 1 || temperature != 0
	// Colour-blind correction (daltonize): what the eye loses (the colour
	// less its simulation) shifted into channels it still tells apart.
	if colorblind >= 1 && colorblind <= 3 {
		sims := [3][3][3]f64 {
			{{0.567, 0.433, 0}, {0.558, 0.442, 0}, {0, 0.242, 0.758}}, // protan
			{{0.625, 0.375, 0}, {0.7, 0.3, 0}, {0, 0.3, 0.7}}, // deutan
			{{0.95, 0.05, 0}, {0, 0.433, 0.567}, {0, 0.475, 0.525}}, // tritan
		}
		S := sims[colorblind - 1]
		E := [3][3]f64{{0, 0, 0}, {0.7, 1, 0}, {0.7, 0, 1}}
		D: [3][3]f64
		for i in 0 ..< 3 {
			for j in 0 ..< 3 {
				v: f64 = i == j ? 1 : 0
				for k in 0 ..< 3 {
					v += E[i][k] * ((k == j ? 1 : 0) - S[k][j])
				}
				D[i][j] = v
			}
		}
		dg := Grade{on = true}
		for i in 0 ..< 3 {
			for j in 0 ..< 3 {
				dg.m[i][j] = i32(math.round(D[i][j] * 256))
			}
		}
		if !g.on {
			g = {on = true, m = {{256, 0, 0}, {0, 256, 0}, {0, 0, 256}}}
		}
		g = grade_then(g, dg)
	}
	adjust = g
}

// a after b, as one grade.
@(private)
grade_then :: proc(b, a: Grade) -> Grade {
	out := Grade{on = true}
	for i in 0 ..< 3 {
		for j in 0 ..< 3 {
			s: i32
			for k in 0 ..< 3 {
				s += a.m[i][k] * b.m[k][j]
			}
			out.m[i][j] = (s + 128) >> 8
		}
		s := a.add[i] * 256
		for k in 0 ..< 3 {
			s += a.m[i][k] * b.add[k]
		}
		out.add[i] = (s + 128) >> 8
	}
	return out
}

// Depth steps (HI_DEPTH, 64 view units) either side of the focus kept
// sharp, the steps past those over which the blur comes in in full, and
// how long the host camera's view (see_through) holds the focus.
@(private)
DOF_BAND :: 2
@(private)
DOF_RAMP :: 8
@(private)
DOF_VBLANKS :: 8

// How far from the middle (256ths of the half diagonal, squared) the
// vignette starts, and how dark it gets at the corners (256ths).
@(private)
VIGNETTE_FROM :: 128
@(private)
VIGNETTE_MOST :: 80

// The effects for one conversion: the focus's depth step (0 no depth of
// field), whether to darken the corners, the grade (off when not on).
Post :: struct {
	focus:    i32,
	vignette: bool,
	grade:    Grade,
	// The picture effects (not the field's): tilt-shift blur and the
	// scene's glow (both off the blur, 256ths), dust motes (GPU only),
	// scanlines and the aperture mask (256ths), anti-aliasing.
	tilt:      i32,
	glow:      i32,
	motes:     i32,
	// Contact shadows from the picture's depth (256ths, GPU only).
	ao:        i32,
	scan:      i32,
	mask:      i32,
	aa:        bool,
	// The scanlines and the mask only where the picture has no depth
	// (crt_selective): the software path reads it from here, as the Vulkan
	// one reads the global, so the two show the same picture.
	selective: bool,
	// God rays (256ths, GPU only) from rays_at (area pixels, often off the
	// area), and the heat haze (256ths, GPU only).
	rays:      i32,
	rays_at:   [2]i32,
	haze:      i32,
	// Sky rays (256ths, GPU only): shafts of sunlight from above the top
	// edge, sky_slope their drift sideways per pixel down (256ths).
	sky:       i32,
	sky_slope: i32,
	// sky_beams_hook's beams, 16ths of a PS1 pixel; widths with the
	// strength in bits 20 up (0: none).
	beams:     [SKY_BEAMS][4]i32,
	beam_w:    [SKY_BEAMS]i32,
	sky_dim:   i32, // 256ths the scene round the beams is dimmed by
	sky_cave:  bool, // the beams are a cave's shafts of daylight (cave_rays_hook)
	clouds:    i32, // cloud shadows' strength, 256ths
	canopy:    i32, // the tree crowns' shadows, 256ths (forest_hook)
	leaves:    i32, // falling leaves, 256ths (forest_hook)
	water:     i32, // water reflections, 256ths (water_hook)
	lamp:      i32, // the cave lantern's strength, 256ths (lantern)
	lamp_at:   [3]f32, // its place, world x, y, z
	ground:    [3][3]f32, // ground_hook's map
	// world_hook's map from (sx * z, sy * z, z, 1) to world x, y, z (rows),
	// and whether it holds (else the shader stays on the ground plane).
	world:     [3][4]f32,
	world_on:  bool,
	// The see-through focus on screen (PS1 pixels from the view's centre),
	// its cone's radius there in pixels and its view depth; radius 0: none.
	focus_scr: [4]f32,
	// The shown target's scale.
	k:         i32,
}

// The picture effects, set from the config: tilt-shift, glow and motes only while
// scene_3d (the field or a battle, set by the port), the rest everywhere.
tilt_shift: i32 = 0
scene_glow: i32 = 0
dust_motes: i32 = 0
contact_shadows: i32 = 0
// Radiant glow (glow_rays): light shafts streaming from the bright parts
// of the scene away from the sun (light_dir), added in frame.comp (GPU
// only), halved under reduce_flashes. God rays: shafts of sunlight coming
// down from the sky, slanted by the sun's side, blocked by what stands
// before them (frame.comp sky_rays; GPU only), halved under
// reduce_flashes. Heat haze: the air's shimmer, the picture's pixels
// nudged by an animated wave, more toward the top and the far end (GPU
// only); heat_haze_hook, when set, says whether the scene now shimmers
// (nil: always, while heat_haze is on).
god_rays: i32 = 0
glow_rays: i32 = 0
heat_haze: i32 = 0
heat_haze_hook: proc() -> bool
// Cloud shadows (not a PS1 feature; GPU only): soft dark patches of drifting
// noise on the ground, held to the world through ground_hook, the map from
// the screen (PS1 pixels from the view's centre, 1) to the ground plane's
// world x, z (homogeneous; ok false: no view). cloud_shadows_hook, when set,
// says whether the scene has a sky (nil: always). 256ths.
cloud_shadows: i32 = 0
// The world map: its clouds' shadows are drawn much smaller (its scale is a
// map's, not a place's).
cloud_small := false
// Forests (not a PS1 feature; GPU only): the crowns' dappled shadows on
// the ground, held to the world as the clouds' are, swaying a little, and
// leaves tumbling down on the wind. forest_hook says whether the scene
// has them (nil: never). 256ths.
canopy_shadows: i32 = 0
falling_leaves: i32 = 0
forest_hook: proc() -> (leaves, canopy: bool, ground: [3]f32)
cloud_shadows_hook: proc() -> bool
// Water reflections (not a PS1 feature; GPU only): on a map water_hook says
// has water (ground: the leader's place, as forest_hook's), the scene
// mirrored in the water's pixels, rippling (frame.comp water_at). 256ths.
water_reflections: i32 = 0
water_hook: proc() -> (ok: bool, ground: [3]f32)
// The cave lantern (not a PS1 feature; GPU only): a dark place lit by a
// lamp the leader carries, as Octopath's caves. lantern_hook, when set,
// gives the lamp's place (world x, y, z, as ground_hook's units) and
// its strength 0..1 (the flame's flicker in it); ok false: no lantern. Far
// from it the scene falls into a cool penumbra, near it a warm pool. Its
// strength follows point_lights (off at 0).
lantern_hook: proc() -> (at: [3]f32, k: f32, ok: bool)
ground_hook: proc() -> (m: [3][3]f32, ok: bool)
// World coordinates per pixel (GPU only): the map from a scene pixel's
// screen place (PS1 pixels from the view's centre) times its view depth,
// its depth and 1 to world x, y, z (ground_hook's units), so the effects
// held to the world (lantern, cloud shadows) see walls and tall things
// where they stand, not on the ground plane. ok false: no view. A pixel
// with no depth (the game's fixed cameras, flat draws) falls back to the
// ground plane.
world_hook: proc() -> (m: [3][4]f32, ok: bool)
// Whether the last frame's effects wanted the scene's depths (world_hook),
// so the walk keeps them (see_begin) without contact shadows.
world_depth: bool
// Print the frame pass's depth keys once a second (BOF4_LAMP_DEBUG).
world_debug: bool
// god_rays_hook, when set, says whether the scene has a sky for them (nil: always).
god_rays_hook: proc() -> bool
// cave_rays_hook, when set, says whether the beams are a cave's: a few
// narrow, cool, nearly upright shafts through openings above, with a bright
// pool where they land and no dimming round them.
cave_rays_hook: proc() -> bool
// The sky's beams, held to the world: sky_beams_hook fills each beam's foot
// on the ground and a point up it toward the sun, on screen (PS1 pixels from
// the view's centre), and its half width there; it returns how many (none:
// no beams). The game side places them on the map (qol/sun.odin).
SKY_BEAMS :: 8
// The scene round the beams dimmed by this share (256ths) at full strength.
SKY_DIM :: 110
sky_beams_hook: proc(at: ^[SKY_BEAMS][4]f32, w, fade: ^[SKY_BEAMS]f32) -> int
crt_scan: i32 = 0
crt_mask: i32 = 0
// The scanlines and mask only where the picture has no depth (character
// sprites, menus, text, 2D screens), not on the 3D scenery (Vulkan).
crt_selective := false
anti_alias := false
// The pixel-art scaler in the GPU's hi-res drawing (EPX at each pixel's
// quarter of its texel): 0 off, 1 sprites and 2D, 2 every texture.
pixel_art: i32 = 0
scene_3d := false

// Whether p needs the blurred picture (dof_prepare).
post_blurs :: proc(p: ^Post) -> bool {
	return p.focus > 0 || p.tilt > 0 || p.glow > 0
}

// The effects due now: only under the host camera.
post_now :: proc() -> Post {
	p := post_field()
	if scene_3d && !p.grade.on && grade.on && cpu.vblanks() - grade.stamp <= GRADE_VBLANKS {
		p.grade = grade
	}
	if scene_3d {
		p.tilt, p.motes, p.ao = tilt_shift, dust_motes, contact_shadows
		if glow_rays > 0 {
			p.rays = reduce_flashes ? glow_rays / 2 : glow_rays
		}
		if god_rays > 0 && (god_rays_hook == nil || god_rays_hook()) {
			p.sky = reduce_flashes ? god_rays / 2 : god_rays
			at: [SKY_BEAMS][4]f32
			w, fade: [SKY_BEAMS]f32
			n := sky_beams_hook != nil ? sky_beams_hook(&at, &w, &fade) : 0
			if n == 0 {
				p.sky = 0
			}
			// The dimming round the beams, by the strength.
			p.sky_dim = p.sky * SKY_DIM / 256
			if cave_rays_hook != nil && cave_rays_hook() {
				p.sky_cave, p.sky_dim = true, 0
			}
			for i in 0 ..< n {
				for k in 0 ..< 4 {
					p.beams[i][k] = i32(at[i][k] * 16)
				}
				// Half width in 16ths (low 20 bits), strength in 255ths above.
				p.beam_w[i] = min(i32(w[i] * 16), 0xfffff) | i32(clamp(fade[i], 0, 1) * 255) << 20
			}
		}
		if cloud_shadows > 0 && ground_hook != nil && (cloud_shadows_hook == nil || cloud_shadows_hook()) {
			if m, ok := ground_hook(); ok {
				p.clouds, p.ground = cloud_shadows | (cloud_small ? 1 << 16 : 0), m
			}
		}
		if (canopy_shadows > 0 || falling_leaves > 0) && forest_hook != nil {
			leaves, canopy, at := forest_hook()
			if leaves && falling_leaves > 0 {
				p.leaves = falling_leaves
			}
			if canopy && canopy_shadows > 0 && ground_hook != nil {
				if m, ok := ground_hook(); ok {
					// lamp_at (the lantern's, when there is one, overrides
					// it) gives the shader the ground's height, so the
					// shade keeps to the ground.
					p.canopy, p.ground, p.lamp_at = canopy_shadows, m, at
				}
			}
		}
		if water_reflections > 0 && water_hook != nil && ground_hook != nil {
			if ok, at := water_hook(); ok {
				if m, gok := ground_hook(); gok {
					p.water, p.ground = water_reflections, m
					if p.canopy == 0 {
						p.lamp_at = at
					}
				}
			}
		}
		world_on := false
		lamp_view = {}
		if point_lights > 0 && scene_light > 0 && lantern_hook != nil && ground_hook != nil {
			if at, k, ok := lantern_hook(); ok {
				if m, gok := ground_hook(); gok {
					p.ground = m
					p.lamp = i32(clamp(k * min(point_lights * 2, 1), 0, 1) * 256)
					p.lamp_at = at
					// The see-through hole round the focus, where the
					// occluders before it are ghosted: the lantern lights
					// them by their distance from it on screen, so its
					// light runs on across the hole's edge.
					st := &see_through
					if st.on && cpu.vblanks() - st.stamp <= SEE_VBLANKS && st.h > 0 && st.target.z > 0 && see_fade.radius > 0 {
						p.focus_scr = {st.h * st.target.x / st.target.z, st.h * st.target.y / st.target.z, see_fade.radius * st.h / st.target.z, st.target.z}
					}
				}
			}
		}
		if (p.clouds > 0 || p.lamp > 0 || p.canopy > 0 || p.water > 0 || p.motes > 0) && world_hook != nil {
			if m, ok := world_hook(); ok {
				p.world, p.world_on, world_on = m, true, true
			}
		}
		world_depth = world_on
		if heat_haze > 0 && (heat_haze_hook == nil || heat_haze_hook()) {
			p.haze = heat_haze
		}
		// The game's own fixed cameras leave no depth in the picture (only
		// the host camera's world has it): Focus there blurs as tilt-shift
		// does, the far top and the near bottom, the leader's middle sharp.
		if depth_of_field && p.focus == 0 && p.tilt == 0 {
			p.tilt = FOCUS_TILT
		}
	}
	// The glow only on the 3D scene: on the title and menus it whitens art
	// that is already bright.
	// Not on the world map: its bright parchment would all glow.
	p.glow = scene_3d && !world_map ? scene_glow : 0
	p.scan, p.mask, p.aa, p.selective = crt_scan, crt_mask, anti_alias, crt_selective
	p.k = shown_target().scale
	if adjust.on {
		if !p.grade.on {
			p.grade = {on = true, m = {{256, 0, 0}, {0, 256, 0}, {0, 0, 256}}}
		}
		p.grade = grade_then(p.grade, adjust)
	}
	return p
}

// Where the god rays come from on a w x h area (its pixels): the sun's
// direction (light_dir, view space: x right, y down, z away) projected on
// the screen. A sun ahead of the camera lands where it projects (a focal
// length of about the area's height); one beside or behind the camera
// (BoF IV's usual light, from the upper left and the viewer's side) is
// put past the edge, its way on screen, so the shafts come in from there.
rays_origin :: proc(w, h: i32) -> [2]i32 {
	l := light_dir()
	cx, cy := f32(w) / 2, f32(h) / 2
	far := math.sqrt(cx * cx + cy * cy) * RAYS_OFF
	d := [2]f32{l.x, l.y}
	n := math.sqrt(d.x * d.x + d.y * d.y)
	if n < 1e-3 {
		// Straight ahead or behind: from the top.
		return {i32(cx), i32(cy - far)}
	}
	r := far
	if l.z > 0.05 {
		r = min(n / l.z * f32(h), far)
	}
	return {i32(cx + d.x / n * r), i32(cy + d.y / n * r)}
}

// The sky rays' drift sideways per pixel down (256ths): away from the
// sun's side (light_dir points to it), steeper the lower the sun, at most
// SKY_SLANT.
sky_slope :: proc() -> i32 {
	l := light_dir()
	s := clamp(-l.x / max(abs(l.y), 0.35), -SKY_SLANT, SKY_SLANT)
	return i32(s * 256)
}

@(private)
SKY_SLANT :: 0.7

// How far past the middle an origin off the screen lies, in half diagonals.
@(private)
RAYS_OFF :: 1.15

@(private)
post_field :: proc() -> Post {
	s := &see_through
	if !s.on || cpu.vblanks() - s.stamp > DOF_VBLANKS || s.target.z <= 0 {
		return {}
	}
	p := Post {
		vignette = vignette,
	}
	if depth_of_field {
		p.focus = i32(depth_bits(s.target.z) >> HI_DEPTH_SHIFT)
	}
	if grade.on && cpu.vblanks() - grade.stamp <= GRADE_VBLANKS {
		p.grade = grade
	}
	return p
}

// The blurred picture of the area being converted at the PS1's resolution,
// w x h, packed as hi-res pixels: averaged (avg), blurred across (across)
// and down (down). x, y is the area's corner in target pixels, k the
// target's scale.
@(private)
dof: struct {
	avg, across, down: [dynamic]u32,
	w, h, x, y, k:     i32,
}

// Blur the shown target's area x, y, w x h (VRAM pixels).
dof_prepare :: proc(x, y, w, h: i32) {
	d := &dof
	k := shown_target().scale
	d.w, d.h, d.x, d.y, d.k = w, h, x * k, y * k, k
	n := int(w * h)
	resize(&d.avg, n)
	resize(&d.across, n)
	resize(&d.down, n)
	raster_parallel(proc(band, bands: i32, _: rawptr) {
			y0, y1 := band_run(0, dof.h, band, bands)
			dof_average(y0, y1)
		}, nil)
	raster_parallel(proc(band, bands: i32, _: rawptr) {
			y0, y1 := band_run(0, dof.h, band, bands)
			bloom_blur(dof.avg[:], dof.across[:], dof.w, dof.h, y0, y1, 1, 0)
		}, nil)
	raster_parallel(proc(band, bands: i32, _: rawptr) {
			y0, y1 := band_run(0, dof.h, band, bands)
			bloom_blur(dof.across[:], dof.down[:], dof.w, dof.h, y0, y1, 0, 1)
		}, nil)
}

// Average each PS1 pixel's block of target pixels, rows y0 ..< y1.
@(private)
dof_average :: proc(y0, y1: i32) #no_bounds_check {
	d := &dof
	t := shown_target()
	k := d.k
	s := k
	half := Lanes(u32(s * s) >> 1)
	for cy in y0 ..< y1 {
		for cx in 0 ..< d.w {
			sum: Lanes
			for dy in 0 ..< s {
				line := t.rgb[wrap(d.y + cy * k + dy, t.h) * t.w:][:t.w]
				for dx in 0 ..< s {
					sum += lanes(line[wrap(d.x + cx * k + dx, t.w)])
				}
			}
			d.avg[cy * d.w + cx] = pack(lanes_div(sum + half, u32(s * s)))
		}
	}
}

// Target pixel c (with its depth) of the area's column px, row row, mixed
// toward the blurred picture by how far it stands from depth step `focus`.
@(private)
dof_mix :: #force_inline proc(c: u32, focus, px, row: i32) -> u32 {
	z := i32(c >> HI_DEPTH_SHIFT & 63)
	if z == 0 {
		return c
	}
	w := clamp((abs(z - focus) - DOF_BAND) * 256 / DOF_RAMP, 0, 256)
	if w == 0 {
		return c
	}
	b := bloom_sample(dof.down[:], dof.w, dof.h, dof.k, px, row)
	return pack(simd.shr(lanes(c) * Lanes(u32(256 - w)) + b * Lanes(u32(w)) + 128, Lanes(8)))
}

@(private)
Signed :: #simd[4]i32

// Pixel c graded by g.
@(private)
grade_apply :: #force_inline proc(c: u32, g: ^Grade) -> u32 {
	r, gr, b := i32(c >> 16 & 255), i32(c >> 8 & 255), i32(c & 255)
	m := &g.m
	v := Signed{m[0][0], m[1][0], m[2][0], 0} * r + Signed{m[0][1], m[1][1], m[2][1], 0} * gr
	v += Signed{m[0][2], m[1][2], m[2][2], 0} * b + Signed{g.add[0], g.add[1], g.add[2], 0} + 128
	v = simd.clamp(v, Signed(0), Signed(255 * 256 + 255))
	return pack(simd.shr(transmute(Lanes)v, Lanes(8)))
}

// Pixel c at the area's column px, row row (fw x fh pixels) darkened
// toward the corners.
@(private)
vignette_apply :: #force_inline proc(c: u32, px, row, fw, fh: i32) -> u32 {
	nx := abs(2 * px + 1 - fw) * 256 / fw
	ny := abs(2 * row + 1 - fh) * 256 / fh
	r2 := (nx * nx + ny * ny) >> 8
	dark := clamp((r2 - VIGNETTE_FROM) * VIGNETTE_MOST / (512 - VIGNETTE_FROM), 0, VIGNETTE_MOST)
	if dark == 0 {
		return c
	}
	return pack(simd.shr(lanes(c) * Lanes(u32(256 - dark)) + 128, Lanes(8)))
}

// Target pixel c of the area's column px, row row (fw x fh pixels) with the
// effects of p and, with `bloom`, the glow worked in, as XRGB8888.
post_pixel :: #force_inline proc(c: u32, p: ^Post, bloom: bool, px, row, fw, fh: i32) -> u32 {
	out := c
	if p.focus > 0 {
		out = dof_mix(out, p.focus, px, row)
	}
	if p.tilt > 0 || p.glow > 0 {
		out = picture_blur(out, p, px, row, fh)
	}
	if bloom {
		out = bloom_add(out, px, row)
	}
	if p.grade.on {
		out = grade_apply(out, &p.grade)
	}
	if p.vignette {
		out = vignette_apply(out, px, row, fw, fh)
	}
	if (p.scan > 0 || p.mask > 0) && !(p.selective && c >> HI_DEPTH_SHIFT & 63 != 0) {
		out = crt_apply(out, p, px, row)
	}
	return out & 0xffffff
}

// Contrast-adaptive sharpening (AMD FidelityFX CAS / FSR 1's RCAS, not a
// PS1 feature), 0..256: each pixel of the hi-res picture pushed away from
// its four neighbours as much as its local contrast allows, before the
// window's smooth upscale, so the picture keeps its edges on a large
// display. The GPU backend does the same in frame.comp (vig.w).
sharpen: i32 = 0

// Pixel c sharpened against its neighbours n, s, w, e (XRGB8888).
cas_pixel :: proc(c, n, s, w, e: u32) -> u32 {
	if sharpen <= 0 {
		return c
	}
	out: u32 = 0
	peak := -1 / (8 - 3 * f32(sharpen) / 256)
	for sh in ([3]u32{16, 8, 0}) {
		cc := f32(c >> sh & 255)
		nn, ss, ww, ee := f32(n >> sh & 255), f32(s >> sh & 255), f32(w >> sh & 255), f32(e >> sh & 255)
		mn := min(cc, nn, ss, ww, ee)
		mx := max(cc, nn, ss, ww, ee)
		amp := math.sqrt(clamp(min(mn, 255 - mx) / max(mx, 1), 0, 1))
		k := amp * peak
		v := (cc + k * (nn + ss + ww + ee)) / (1 + 4 * k)
		out |= u32(clamp(v + 0.5, 0, 255)) << sh
	}
	return out | c & 0xff000000
}

// Tilt-shift (the top and bottom of the picture blurred, a miniature's
// look) and the scene's glow (the blur's bright parts added back), as
// frame.comp does them.
@(private)
picture_blur :: #force_inline proc(c: u32, p: ^Post, px, row, fh: i32) -> u32 {
	b := bloom_sample(dof.down[:], dof.w, dof.h, dof.k, px, row)
	out := lanes(c)
	if p.tilt > 0 {
		ty := abs(2 * row + 1 - fh) * 256 / fh
		w := u32(clamp((ty - TILT_FROM) * p.tilt / (256 - TILT_FROM), 0, p.tilt))
		out = simd.shr(out * Lanes(256 - w) + b * Lanes(w) + 128, Lanes(8))
	}
	if p.glow > 0 {
		hi := simd.max(b, Lanes(GLOW_FROM)) - Lanes(GLOW_FROM)
		out = simd.min(out + simd.shr(hi * Lanes(u32(p.glow)) * 2, Lanes(8)), Lanes(255))
	}
	return pack(out)
}

// Where the tilt-shift starts (256ths of the half height from the middle)
// and the blur's level the glow starts from.
TILT_FROM :: 72
// Focus's tilt-shift under the game's cameras.
FOCUS_TILT :: 170
GLOW_FROM :: 150

// Scanlines (the lower half of each PS1 line darkened, at k > 1) and an
// aperture grille (columns of red, green, blue), brightened back.
@(private)
crt_apply :: #force_inline proc(c: u32, p: ^Post, px, row: i32) -> u32 {
	v := lanes(c)
	dark: u32 = 0
	if p.k > 1 {
		n := p.k
		fy := (row %% n) * 256 / n // 0 .. 256 down the line
		if fy >= 128 {
			dark = u32((fy - 128 + 256 / n) * p.scan / 128) * 3 / 4
		}
	}
	m := u32(p.mask) * 3 / 8
	ma := [4]u32{256 - m, 256 - m, 256 - m, 0}
	ma[2 - px % 3] = 256
	mk := transmute(Lanes)ma
	lift := 256 + u32(p.scan) / 5 + u32(p.mask) / 6
	v = simd.shr(v * mk, Lanes(8))
	v = simd.shr(v * Lanes(256 - min(dark, 256)), Lanes(8))
	return pack(simd.min(simd.shr(v * Lanes(lift), Lanes(8)), Lanes(255)))
}

// FXAA-lite: a pixel on an edge (by its luma against the four around it)
// mixed with its neighbours across the edge.
fxaa_pixel :: proc(c, n, s, w, e: u32) -> u32 {
	luma :: #force_inline proc(c: u32) -> i32 {
		return i32(c >> 16 & 255) * 77 + i32(c >> 8 & 255) * 150 + i32(c & 255) * 29 >> 8
	}
	lc, ln, ls, lw, le := luma(c), luma(n), luma(s), luma(w), luma(e)
	mn := min(lc, ln, ls, lw, le)
	mx := max(lc, ln, ls, lw, le)
	rng := mx - mn
	if rng < max(8, mx >> 3) {
		return c
	}
	avg := (ln + ls + lw + le) >> 2
	sub := min(abs(avg - lc) * 256 / rng, 256)
	sub = sub * sub >> 8 * 3 / 4
	a, b := n, s
	if abs(ln + ls - 2 * lc) < abs(lw + le - 2 * lc) {
		a, b = w, e
	}
	pair := simd.shr(lanes(a) + lanes(b), Lanes(1))
	f := u32(sub)
	return c & 0xff000000 | pack(simd.shr(lanes(c) * Lanes(256 - f) + pair * Lanes(f) + 128, Lanes(8)))
}

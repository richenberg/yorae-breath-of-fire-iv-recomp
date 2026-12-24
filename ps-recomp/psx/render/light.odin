// HD-2D-style lighting on the Vulkan target (not a PS1 feature): the
// world's polygons lit by a directional "sun" from their own geometry, and
// world sprites given a thin bright rim on the side the light comes from.
// No normal maps: a polygon's flat normal is worked out when it is queued
// (queue_tri) from its corners unprojected to view space with the GTE's
// projection, and hi_draw.glsl shades the textured colour with it. With
// both strengths 0 nothing changes. The software target ignores it.
package psx_render

import "core:fmt"
import "core:math"
import "core:math/linalg"
import cpu "../cpu"
import gte "../gte"

// Strengths in 0 ..= 1 (0 off): the scene light and the sprites' rim.
scene_light: f32 = 0
// The world map: its glows (the cursor's, the places') make no point lights,
// which would flicker over the map like a fire.
world_map := false
sprite_rim: f32 = 0
// The rim as a soft-light blend over the texel instead of a lerp to white
// (packed into the shader's rim as +2, vk_target.odin).
sprite_rim_soft := false
// Sprite relief (not a PS1 feature): each sprite texel's normal guessed from
// the art itself (its distance to the sprite's clear edge as a dome, and the
// brightness of its neighbours), shaded by the sun and the point lights.
// No textures made. 0 off.
sprite_relief: f32 = 0
// The cave lantern in view space (x, y, z; w its strength 0..1, 0 none),
// set by the port each frame its lantern_hook lights: the sprite relief
// turns sprites near it toward it (vk_target.odin lamp_scr).
lamp_view: [4]f32

// Character shadows (not a PS1 feature; Octopath-style): each world sprite
// (the ones taking the rim, Prim_Mode.shadow) first casts its silhouette on
// the ground, the sprite's quad with its bottom edge kept at the feet and
// each corner moved, by its height above them, along the ground away from
// the sun as the screen shows that way (SHADOW_LEN of the sprite's
// height, its way kept between SHADOW_RISE and SHADOW_UP up the screen, at
// most SHADOW_DOWN down; only where the ground is: hi_draw.glsl): drawn as a
// darkening by the texels' opacity (blurred more toward the far end and
// fading out there, hi_draw.glsl). Without a view, up the screen (squashed
// by SHADOW_FLAT) and sideways away from the light (SHADOW_SKEW of its
// screen direction). Strength 0 ..= 1, 0 off (nothing queued: the picture
// as before).
sprite_shadows: f32 = 0
SHADOW_FLAT :: 0.58
SHADOW_SKEW :: 0.9
// Its width, a multiple of the sprite's round the middle of its feet: a
// soft patch the body's shape, not a thin streak.
SHADOW_WIDE :: 1.3
// Its length, a share of the sprite's height on screen, and its way kept
// between SHADOW_RISE and SHADOW_UP of it up the screen (SHADOW_DOWN down).
SHADOW_LEN :: 0.6
SHADOW_RISE :: 0.45
SHADOW_UP :: 0.5
SHADOW_DOWN :: 0.8
// The darkening at full strength, at the feet.
SHADOW_ALPHA :: 0.8
// The game's own blob shadow kept under the silhouettes as a contact shadow
// while they are on: its strength, 0 ..= 1 (1 as the game draws it, 0 not
// drawn; its place still lays a jumping sprite's shadow), and drawn below 1
// at SHADOW_BLOB_SCALE of its size round its middle.
blob_shadow: f32 = 1
SHADOW_BLOB_SCALE :: 0.8

// Whether world sprites take a view depth for the lighting: the depth at
// their anchor (Prim_Shape anchor), filed by the game for every sprite, kept
// in their pixels (HI_DEPTH) as the scenery's is. The scenery has the GTE's
// depth at every corner; a sprite is built on the CPU round its anchor, the
// one point of it the game projects. With the lighting and the shadows off
// none is taken and the picture is as before.
sprite_depth :: proc() -> bool {
	return scene_light > 0 || sprite_rim > 0 || sprite_relief > 0 || sprite_shadows > 0
}

// The sun: a direction toward the light fixed in the world (the game's
// world axes, as its view rotation takes them), so the lit sides, the rim
// and the shadows stay on the same side of the world as the camera turns.
// Each draw turns it into view space (x right, y down, z away from the
// camera) with the view's rotation, which the game hands over through
// light_view_hook (world to view, by rows; its columns may be scaled), as
// it turns world_up, the world's up, for the shadows' ground. Without a
// sun or a view (none built: all zero) the light keeps LIGHT_VIEW_DEFAULT,
// from the upper left and a little from the viewer's side.
sun_world: [3]f32
world_up: [3]f32
light_view_hook: proc() -> (m: [3][3]f32, ok: bool)
LIGHT_VIEW_DEFAULT :: [3]f32{-0.55, -0.72, -0.42}

// The sun and the world's up in view space now (unit); ok false when there
// is no view to turn them with.
@(private)
light_view :: proc() -> (l, up: [3]f32, ok: bool) {
	if light_view_hook == nil || sun_world == {} {
		return
	}
	m := light_view_hook() or_return
	// The rotation's columns unscaled: m = rotation * diag(scale).
	c: [3]f32
	for j in 0 ..< 3 {
		c[j] = math.sqrt(m[0][j] * m[0][j] + m[1][j] * m[1][j] + m[2][j] * m[2][j])
		if !(c[j] > 1e-3) {
			return
		}
	}
	turn :: proc(m: [3][3]f32, c, w: [3]f32) -> [3]f32 {
		d: [3]f32
		for i in 0 ..< 3 {
			d[i] = m[i][0] * w[0] / c[0] + m[i][1] * w[1] / c[1] + m[i][2] * w[2] / c[2]
		}
		n := linalg.length(d)
		return n > 1e-3 ? d / n : {}
	}
	l, up = turn(m, c, sun_world), turn(m, c, world_up)
	return l, up, l != {}
}

// Direction toward the light in view space, now.
light_dir :: proc() -> [3]f32 {
	if l, _, ok := light_view(); ok {
		return l
	}
	return LIGHT_VIEW_DEFAULT
}

// A world triangle's flat normal in view space, facing the camera, packed
// as three 8-bit components (n * 127 + 128) in a whole number a float holds
// exactly (Gpu_Prim.z.w); 0 when it has none.
@(private)
light_normal :: proc(v0, v1, v2: Vertex, off_x, off_y: i32) -> f32 {
	h := see_through.h
	of := see_through.of
	if h <= 0 {
		h = f32(gte.state.h)
		of = [2]f32{f32(gte.state.ofx), f32(gte.state.ofy)} / 0x10000
	}
	if h <= 0 || v0.z <= 0 || v1.z <= 0 || v2.z <= 0 {
		return 0
	}
	pt :: proc(v: Vertex, ox, oy: i32, h: f32, of: [2]f32) -> [3]f32 {
		return unproject(f32(v.sx) / gte.SUB_PIXEL - f32(ox), f32(v.sy) / gte.SUB_PIXEL - f32(oy), v.z, h, of)
	}
	p0, p1, p2 := pt(v0, off_x, off_y, h, of), pt(v1, off_x, off_y, h, of), pt(v2, off_x, off_y, h, of)
	n := linalg.cross(p1 - p0, p2 - p0)
	l := linalg.length(n)
	if !(l > 1e-6) {
		return 0
	}
	n /= l
	// Toward the camera (at the origin).
	if linalg.dot(n, p0) > 0 {
		n = -n
	}
	q: u32
	for c, i in n {
		q |= u32(clamp(i32(c * 127 + 128.5), 1, 255)) << (8 * u32(i))
	}
	return f32(q)
}


// Automatic point lights (not a PS1 feature): the game's own glowing draws
// (torches, fires, braziers, magic: textured, additive, in the 3D scene)
// become point lights that light the world faces and tint the sprites
// near them. Each frame's glowing polygons (point_light_seen) are merged
// into clusters on screen, matched to the lights kept from earlier frames
// and smoothed: a light shows only after two frames in a row and fades in
// and out, so sparks and flicker do not strobe. A light has a place on
// screen (with a radius in pixels) and, when its depth is known, in view
// space: faces with a normal and a depth are lit in view space, the rest
// (sprites, scenery drawn without depth) by distance on screen. 0 off.
point_lights: f32 = 0

// Lava (not a PS1 feature): on a map lava_hook says has it, the bright warm
// texels of opaque world faces glow (hi_draw.glsl: not shaded, lit up, marked
// HI_GLOW so the post pass leaves them out of the contact shadows and clouds
// and the bloom takes them), and those faces are point lights (lava_seen)
// with a slow pulse rather than a fire's flicker. Its strength follows
// point_lights; off with it or the scene light.
lava_hook: proc() -> bool

@(private)
lava_on :: #force_inline proc() -> bool {
	return point_lights > 0 && scene_light > 0 && scene_3d && lava_hook != nil && lava_hook()
}

// The lava's glow for the draws (0 off): its strength, pulsing slowly.
@(private)
lava_glow :: proc() -> f32 {
	if !lava_on() {
		return 0
	}
	tm := f32(cpu.vblanks() % 600000) / 60
	pulse := 1 + (reduce_flashes ? 0.04 : 0.12) * math.sin(tm * 0.4 * math.TAU)
	return min(point_lights * 1.2, 1) * pulse
}

POINT_LIGHTS :: 8
@(private = "file")
POINT_TRACKS :: 32
@(private = "file")
POINT_SEEN_MAX :: 256

// A glowing polygon seen this frame: its centre and size on screen (PS1
// pixels from the drawing offset), view-space centre and size when its
// depth is known (pos.z > 0), colour (0..1) and brightness.
@(private = "file")
Point_Seen :: struct {
	at:     [2]f32,
	px:     f32,
	pos:    [3]f32,
	size:   f32,
	col:    [3]f32,
	bright: f32,
	// Drawn without depth: the depth under it is looked for at the step
	// (point_seen_depth), at its centre in the target (off: the drawing
	// offset), unprojected with h and of.
	flat:   bool,
	wh:     [2]f32,
	off:    [2]f32,
	h:      f32,
	of:     [2]f32,
	lava:   bool,
}

// A light kept across frames.
@(private = "file")
Point_Track :: struct {
	at:     [2]f32,
	srad:   f32,
	pos:    [3]f32,
	radius: f32,
	col:    [3]f32,
	bright: f32,
	// Frames seen in a row, frames since last seen, frames alive; fade
	// 0..1 and the flicker's phase (from where it first showed).
	hits, miss, age: i32,
	fade, phase:     f32,
	lava:            bool,
}

@(private = "file")
point_state: struct {
	seen:    [POINT_SEEN_MAX]Point_Seen,
	seen_n:  int,
	track:   [POINT_TRACKS]Point_Track,
	track_n: int,
	stamp:   u64,
	// What the draws read: view position and radius (z 0: on screen
	// only), colour times intensity, screen place and radius.
	pos, col, scr: [POINT_LIGHTS][4]f32,
	n:       i32,
}

// The projection's distance and centre, as light_normal takes them.
@(private)
view_projection :: proc() -> (h: f32, of: [2]f32) {
	h, of = see_through.h, see_through.of
	if h <= 0 {
		h = f32(gte.state.h)
		of = [2]f32{f32(gte.state.ofx), f32(gte.state.ofy)} / 0x10000
	}
	return
}

// Step the lights once a frame (the vblank count changed): the polygons
// seen in the frame before are clustered and merged into the tracks.
@(private = "file")
point_lights_step :: proc() {
	ps := &point_state
	now := cpu.vblanks()
	if now == ps.stamp {
		return
	}
	ps.stamp = now
	// Clusters: greedy on screen, each polygon joining the first cluster
	// within reach, weighted by brightness * size.
	Cl :: struct {
		at:               [2]f32,
		pos, col:         [3]f32,
		w, zw:            f32,
		px, size, bright: f32,
		lava:             bool,
	}
	cl: [POINT_SEEN_MAX]Cl
	cn := 0
	for &s in ps.seen[:ps.seen_n] {
		if s.flat {
			point_seen_depth(&s)
		}
		w := max(s.bright * s.px, 1e-3)
		j := -1
		for c, i in cl[:cn] {
			if linalg.length(c.at / c.w - s.at) < max(c.px, s.px) * 2 {
				j = i
				break
			}
		}
		if j < 0 {
			cl[cn] = {}
			j = cn
			cn += 1
		}
		c := &cl[j]
		c.at += s.at * w
		c.col += s.col * w
		c.w += w
		if s.pos.z > 0 {
			c.pos += s.pos * w
			c.zw += w
			c.size = max(c.size, s.size)
		}
		c.px = max(c.px, s.px, linalg.length(c.at / c.w - s.at) + s.px * 0.5)
		c.bright = max(c.bright, s.bright)
		c.lava = c.lava || s.lava
	}
	ps.seen_n = 0
	for &t in ps.track[:ps.track_n] {
		t.miss += 1
	}
	for &c in cl[:cn] {
		at, col := c.at / c.w, c.col / c.w
		pos := c.zw > 0 ? c.pos / c.zw : [3]f32{}
		srad := min(c.px * 9, 165)
		radius := c.size * 9
		// The nearest track within reach takes it.
		best, bd := -1, f32(1e30)
		for &t, i in ps.track[:ps.track_n] {
			if t.miss == 0 {
				continue
			}
			d := linalg.length(t.at - at)
			if d < max(t.srad, srad) * 0.4 && d < bd {
				best, bd = i, d
			}
		}
		if best < 0 {
			if ps.track_n == POINT_TRACKS {
				continue
			}
			// A phase hashed from the rounded place: torches do not
			// flicker in step.
			hx := u32(i32(at.x / 8)) * 73856093 ~ u32(i32(at.y / 8)) * 19349663
			ps.track[ps.track_n] = {at = at, srad = srad, pos = pos, radius = radius, col = col, bright = c.bright, miss = 1, phase = f32(hx % 6283) / 1000}
			best = ps.track_n
			ps.track_n += 1
		}
		t := &ps.track[best]
		// Smoothed: flicker in size and colour evens out.
		t.at += (at - t.at) * 0.5
		t.srad += (srad - t.srad) * 0.15
		if pos.z > 0 {
			t.pos = t.pos.z > 0 ? t.pos + (pos - t.pos) * 0.5 : pos
			t.radius = t.radius > 0 ? t.radius + (radius - t.radius) * 0.15 : radius
		}
		t.col += (col - t.col) * 0.15
		t.bright += (c.bright - t.bright) * 0.15
		t.lava = c.lava
		t.hits += 1
		t.miss = 0
		t.age += 1
	}
	// Fade: a spell's light is not late, two frames in a row bring a light
	// in over three (over ten with reduce_flashes); out over about ten.
	n := 0
	for i in 0 ..< ps.track_n {
		t := ps.track[i]
		if t.miss > 0 {
			t.hits = 0
		}
		on := t.miss <= 2 && (t.hits >= 2 || t.fade > 0)
		t.fade = clamp(t.fade + (on ? (reduce_flashes ? 0.1 : 0.34) : -0.1), 0, 1)
		if t.fade > 0 || t.miss == 0 {
			ps.track[n] = t
			n += 1
		}
	}
	ps.track_n = n
	// The strongest lights go to the draws.
	order: [POINT_TRACKS]int
	for i in 0 ..< n {
		order[i] = i
	}
	weight :: proc(t: Point_Track) -> f32 {return t.fade * t.bright * t.srad}
	for i in 1 ..< n {
		for j := i; j > 0 && weight(ps.track[order[j]]) > weight(ps.track[order[j - 1]]); j -= 1 {
			order[j], order[j - 1] = order[j - 1], order[j]
		}
	}
	ps.n = 0
	for i in 0 ..< min(n, POINT_LIGHTS) {
		t := &ps.track[order[i]]
		if t.fade <= 0 {
			break
		}
		// A fire (warm, in place for over a second) flickers: three sines
		// at unrelated rates (about 3.7, 5.9 and 8.3 Hz) on game time, so
		// runs repeat; spells and cold lights stay steady.
		fl: f32 = 0
		if t.lava {
			// Lava breathes: a slow swell (about 0.3 Hz), out of step place
			// to place.
			tm := f32(now % 600000) / 60 * math.TAU
			fl = (reduce_flashes ? 0.04 : 0.15) * math.sin(0.3 * tm + t.phase)
		} else if t.age > 30 && t.col.r >= t.col.g && t.col.r > t.col.b * 1.5 {
			tm := f32(now % 600000) / 60 * math.TAU
			ph := t.phase
			fl = 0.5 * math.sin(3.7 * tm + ph) + 0.3 * math.sin(5.9 * tm + 1.7 * ph) + 0.2 * math.sin(8.3 * tm + 2.3 * ph)
			fl *= reduce_flashes ? 0.04 : 0.13
		}
		ps.pos[ps.n] = {t.pos.x, t.pos.y, t.pos.z, t.radius * (1 + 0.4 * fl)}
		ps.scr[ps.n] = {t.at.x, t.at.y, t.srad * (1 + 0.4 * fl), 0}
		k := t.fade * t.bright * (reduce_flashes ? 0.35 : 1) * (1 + fl)
		ps.col[ps.n] = {t.col.x * k, t.col.y * k, t.col.z * k, 0}
		ps.n += 1
	}
}

// A textured additive polygon in the 3D scene (exec_poly): a glow, seen
// as a light if it persists.
@(private)
point_light_seen :: proc(vs: []Vertex, st: ^Draw_State, m: ^Prim_Mode, ot_z: f32 = 0) {
	point_lights_step()
	ps := &point_state
	if ps.seen_n == POINT_SEEN_MAX {
		return
	}
	h, of := view_projection()
	if h <= 0 {
		return
	}
	x0, y0, x1, y1 := f32(1e9), f32(1e9), f32(-1e9), f32(-1e9)
	u0, v0, u1, v1 := i32(255), i32(255), i32(0), i32(0)
	z: f32
	col: [3]f32
	for v in vs {
		x, y := f32(v.sx) / gte.SUB_PIXEL - f32(st.off_x), f32(v.sy) / gte.SUB_PIXEL - f32(st.off_y)
		x0, y0, x1, y1 = min(x0, x), min(y0, y), max(x1, x), max(y1, y)
		u0, v0, u1, v1 = min(u0, v.u), min(v0, v.v), max(u1, v.u), max(v1, v.v)
		z += v.z
		col += {f32(v.r), f32(v.g), f32(v.b)}
	}
	n := f32(len(vs))
	z /= n
	// None projected: the depth its ordering-table bucket gives (ot_fit).
	if z <= 0 && ot_z > 0 {
		z = ot_z
	}
	col /= n * 128
	w, hh := x1 - x0, y1 - y0
	// Sparks (a few pixels) and screen-wide flashes are not lights.
	if w * hh < 12 || w > 160 || hh > 120 {
		return
	}
	// The texture's average colour, coarsely (a 4 x 4 grid of texels).
	tm := texel_map(st, m)
	tex: [3]f32
	cnt: f32
	for j in 0 ..< 4 {
		for i in 0 ..< 4 {
			u := u0 + (u1 - u0) * (2 * i32(i) + 1) / 8
			v := v0 + (v1 - v0) * (2 * i32(j) + 1) / 8
			t := map_texel(&tm, u, v)
			if t == 0 {
				continue
			}
			tex += {f32(t & 31), f32((t >> 5) & 31), f32((t >> 10) & 31)} / 31
			cnt += 1
		}
	}
	if cnt == 0 {
		return
	}
	// Bright texels over more of the polygon make a brighter light.
	tex /= cnt
	col *= tex
	bright := min(max(col.r, col.g, col.b) * (0.4 + 0.6 * cnt / 16), 1)
	if bright < 0.06 {
		return
	}
	// A dim grey glow is dust (the footstep and running puffs), not a light:
	// torches and spells are coloured or bright.
	hi, lo := max(col.r, col.g, col.b), min(col.r, col.g, col.b)
	if hi - lo < 0.15 * hi && bright < 0.5 {
		return
	}
	col /= max(col.r, col.g, col.b)
	s := Point_Seen {
		at     = {(x0 + x1) / 2, (y0 + y1) / 2},
		px     = math.sqrt(w * hh),
		col    = col,
		bright = bright,
	}
	if z > 0 {
		s.pos = unproject(s.at.x, s.at.y, z, h, of)
		s.size = s.px * max(z, h * DIVIDE_MAX) / h
	} else {
		s.flat, s.wh, s.off, s.h, s.of = true, {w, hh}, {f32(st.off_x), f32(st.off_y)}, h, of
	}
	ps.seen[ps.seen_n] = s
	ps.seen_n += 1
}

// An opaque world face on a lava map (exec_poly): a light if most of its
// texels are lava's (bright, warm: lava_texel).
@(private)
lava_seen :: proc(vs: []Vertex, st: ^Draw_State, m: ^Prim_Mode) {
	point_lights_step()
	ps := &point_state
	if ps.seen_n == POINT_SEEN_MAX {
		return
	}
	h, of := view_projection()
	if h <= 0 {
		return
	}
	x0, y0, x1, y1 := f32(1e9), f32(1e9), f32(-1e9), f32(-1e9)
	u0, v0, u1, v1 := i32(255), i32(255), i32(0), i32(0)
	z: f32
	for v in vs {
		x, y := f32(v.sx) / gte.SUB_PIXEL - f32(st.off_x), f32(v.sy) / gte.SUB_PIXEL - f32(st.off_y)
		x0, y0, x1, y1 = min(x0, x), min(y0, y), max(x1, x), max(y1, y)
		u0, v0, u1, v1 = min(u0, v.u), min(v0, v.v), max(u1, v.u), max(v1, v.v)
		z += v.z
	}
	z /= f32(len(vs))
	w, hh := x1 - x0, y1 - y0
	if w * hh < 12 || z <= 0 {
		return
	}
	tm := texel_map(st, m)
	col: [3]f32
	hot: f32
	for j in 0 ..< 4 {
		for i in 0 ..< 4 {
			u := u0 + (u1 - u0) * (2 * i32(i) + 1) / 8
			v := v0 + (v1 - v0) * (2 * i32(j) + 1) / 8
			t := map_texel(&tm, u, v)
			c := [3]f32{f32(t & 31), f32((t >> 5) & 31), f32((t >> 10) & 31)} / 31
			if t != 0 && c.r > 0.55 && c.g < c.r * 0.8 && c.b < c.r * 0.45 {
				col += c
				hot += 1
			}
		}
	}
	if hot < 6 {
		return
	}
	col /= max(col.r, col.g, col.b)
	s := Point_Seen {
		at     = {(x0 + x1) / 2, (y0 + y1) / 2},
		px     = min(math.sqrt(w * hh), 40),
		col    = col,
		bright = 0.22 * hot / 16,
		lava   = true,
	}
	s.pos = unproject(s.at.x, s.at.y, z, h, of)
	s.size = s.px * max(z, h * DIVIDE_MAX) / h
	ps.seen[ps.seen_n] = s
	ps.seen_n += 1
}

// A glow drawn without depth: its depth from the target's pixels under its
// centre and lower half (a fire stands on the ground), the nearest found;
// none when nothing there has depth (a scene drawn without it).
@(private = "file")
point_seen_depth :: proc(s: ^Point_Seen) {
	t := &targets[1]
	if !t.vk || len(t.rgb) == 0 {
		return
	}
	z: u32 = 0xffff_ffff
	for j in 0 ..< 3 {
		for i in -1 ..= 1 {
			x := i32((s.at.x + s.off.x + f32(i) * s.wh.x * 0.25) * f32(t.scale))
			y := i32((s.at.y + s.off.y + f32(j) * s.wh.y * 0.2) * f32(t.scale))
			if x < 0 || y < 0 || x >= t.w || y >= t.h {
				continue
			}
			if d := t.rgb[y * t.w + x] & HI_DEPTH; d != 0 {
				z = min(z, d)
			}
		}
	}
	if z == 0xffff_ffff {
		return
	}
	zf := f32(z >> HI_DEPTH_SHIFT) * 64 + 32
	s.pos = unproject(s.at.x, s.at.y, zf, s.h, s.of)
	s.size = s.px * max(zf, s.h * DIVIDE_MAX) / s.h
}

// The lights for a submit's uniforms (vk_target_submit).
@(private)
point_lights_now :: proc() -> (n: i32, pos, col, scr: ^[POINT_LIGHTS][4]f32) {
	ps := &point_state
	if point_lights <= 0 || scene_light <= 0 {
		return 0, &ps.pos, &ps.col, &ps.scr
	}
	point_lights_step()
	return ps.n, &ps.pos, &ps.col, &ps.scr
}

// Depth from the ordering table (not a PS1 feature): the game files each
// polygon in a bucket of its frame's ordering table by its depth, but many
// battle effects are built on the CPU with no projected corner the depth
// cache knows. Each frame the polygons that do have depths fit a line
// depth = a * bucket + c (least squares); the frame after, a polygon without
// depth takes the line's depth at its bucket for the lighting only: its
// glow's place as a point light and its pixels' depth (light_z). The GPU
// list walk names the bucket it is in (ot_now, -1 outside one).
ot_now: i32 = -1

@(private = "file")
ot_fit: struct {
	stamp:             u64,
	n:                 f64,
	sb, sz, sbb, sbz:  f64,
	lo, hi:            i32,
	a, c:              f32,
	b_lo, b_hi:        i32,
	ok:                bool,
}

@(private = "file")
OT_FIT_MIN :: 24

@(private = "file")
ot_fit_step :: proc() {
	f := &ot_fit
	now := cpu.vblanks()
	if now == f.stamp {
		return
	}
	f.stamp = now
	f.ok = false
	if f.n >= OT_FIT_MIN {
		d := f.n * f.sbb - f.sb * f.sb
		if d > 1e-6 {
			a := (f.n * f.sbz - f.sb * f.sz) / d
			// Farther polygons go in later buckets (or earlier): either way
			// the line must slope.
			if abs(a) > 1e-4 {
				f.a, f.c = f32(a), f32((f.sz - a * f.sb) / f.n)
				f.b_lo, f.b_hi = f.lo, f.hi
				f.ok = true
			}
		}
	}
	f.n, f.sb, f.sz, f.sbb, f.sbz = 0, 0, 0, 0, 0
	f.lo, f.hi = max(i32), min(i32)
}

// A polygon with depth z (its corners' mean) in the bucket being walked.
@(private)
ot_fit_add :: proc(z: f32) {
	if ot_now < 0 || z <= 0 {
		return
	}
	ot_fit_step()
	f := &ot_fit
	b := f64(ot_now)
	f.n += 1
	f.sb += b
	f.sz += f64(z)
	f.sbb += b * b
	f.sbz += b * f64(z)
	f.lo, f.hi = min(f.lo, ot_now), max(f.hi, ot_now)
}

// The depth the last frame's line gives the bucket being walked; 0 for none
// (no line, or a bucket outside the ones it was fitted on: the HUD's).
@(private)
ot_fit_depth :: proc() -> f32 {
	if ot_now < 0 {
		return 0
	}
	ot_fit_step()
	f := &ot_fit
	if !f.ok || ot_now < f.b_lo || ot_now > f.b_hi {
		return 0
	}
	return max(f.a * f32(ot_now) + f.c, 0)
}

// Torch shadows (not a PS1 feature): a world sprite near a strong point
// light casts a second ground shadow away from it (gpu.odin shadow_draw),
// torch_shadows its strength (0 off; needs sprite_shadows on).
// TORCH_ALPHA of the sun shadow's darkness at full strength; the sun's
// own weakens by TORCH_OVER of the torch's; the length from TORCH_LEN_NEAR
// (at the light) to + TORCH_LEN_FAR (at its reach) of SHADOW_LEN.
torch_shadows: f32 = 0
// Sun blocked (not a PS1 feature; Vulkan): a sprite pixel, or the ground
// under a sprite's sun shadow, whose way to the sun is blocked in the depth
// buffer (a roof, an arch, a wall: hi_draw.glsl sun_occ, a short march in
// view space toward the sun) loses the sun's light on it (relief, rim) and
// the sun shadow there; torches and the lantern stay. 0 off, 1 full.
sun_occlusion: f32 = 0
// Scenery shadows (not a PS1 feature; Vulkan): the same march, run over
// the faces of the world instead of over sprites, so a post, a roof or a
// crate lays its shadow across the ground. The PS1 game has none: what it
// paints under a thing is a flat oval, and with this on those ovals of the
// scenery are left out, because a painted oval beside a real shadow reads
// as a smudge. 0 off, 1 full.
scenery_shadows: f32 = 0
sun_occl_debug := false
torch_debug := false
TORCH_ALPHA :: 1.2
// A light's colour times its strength (point_state col) is about 0.2 for a
// campfire: scaled so a fire's shadow is full.
TORCH_GAIN :: 4
// Full strength from 1 / TORCH_FULL of the way in from its reach.
TORCH_FULL :: 1.6
TORCH_OVER :: 0.8
TORCH_LEN_NEAR :: 1.0
TORCH_LEN_FAR :: 0.8
// Its width round the feet: narrower than the sun's, the body's own shape.
TORCH_WIDE :: 1.0
// Within TORCH_REACH of a light's screen radius, softly to none; nearer
// than TORCH_SELF pixels the light is the sprite's own (a spell on it).
TORCH_REACH :: 1.1
TORCH_SELF :: 6

// The strongest point light round screen place at (PS1 pixels from the
// drawing offset): the way from it to at on screen (y down), its strength
// there (0 none) and how far at is through its reach (0..1).
point_light_way :: proc(at: [2]f32) -> (way: [2]f32, k, reach: f32) {
	ps := &point_state
	@(static) calls: int
	calls += 1
	if torch_debug && calls % 200 == 1 {
		fmt.eprintfln("torch: at %v n %d k %v %v %v scr %v col %v", at, ps.n, torch_shadows, point_lights, scene_light, ps.scr[:ps.n], ps.col[:ps.n])
	}
	if torch_shadows <= 0 || point_lights <= 0 || scene_light <= 0 || sprite_shadows <= 0 {
		return
	}
	for i in 0 ..< int(ps.n) {
		s := ps.scr[i]
		r := s.z * TORCH_REACH
		if r <= 0 {
			continue
		}
		d := at - s.xy
		dist := linalg.length(d)
		if dist < TORCH_SELF || dist >= r {
			continue
		}
		c := ps.col[i]
		f := 1 - dist / r
		w := min(f * TORCH_FULL, 1) * min(max(c.x, c.y, c.z) * TORCH_GAIN, 1) * min(point_lights * 1.5, 1)
		if w > k {
			way, k, reach = d / dist, w, dist / r
		}
	}
	return
}

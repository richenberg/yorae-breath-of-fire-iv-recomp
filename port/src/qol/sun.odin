// The scene light's sun fixed in the world (render light.odin): the renderer
// lights in view space, so it asks here for the view's rotation and turns
// the world sun into the view each time it draws. The lit sides of the
// scenery, the sprites' rim and the characters' shadows then stay on the
// same side of the world while the camera turns.
//
// The view is CAM_MATRIX, which VIEW_BUILD fills for the field and for
// battle alike (the battle's frame loads it into the GTE from there, as the
// field's does), and which a smooth-motion pass rebuilds from its blended
// camera. The drawing reaches the renderer while that frame's view is still
// in RAM. Where nothing built a view (title, menus: all zero) the renderer
// keeps its fixed view-space light.
package qol

import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:os"
import cpu "ps:psx/cpu"
import gte "ps:psx/gte"
import render "ps:psx/render"

// The sun's height above the horizon and its bearing in the world's ground
// plane (degrees; from world x toward world z). World y is up. Chosen so
// that from the field's usual camera (map 080c's opening view) the light
// stays near the old view-space one, from the upper left and a little from
// the viewer's side, with the shadows falling to the right and a little up
// the screen.
@(private = "file")
SUN_ELEVATION :: 55
@(private = "file")
SUN_AZIMUTH :: -100

// On a night map (assets/map_tags.tsv) the moon: lower and from the other
// side of the usual camera, so the night does not keep the day's shadows.
@(private = "file")
MOON_ELEVATION :: 35
@(private = "file")
MOON_AZIMUTH :: -60

@(private)
sun_init :: proc() {
	sun_set(false)
	render.world_up = {0, 1, 0}
	render.light_view_hook = sun_view
	render.sky_beams_hook = sky_beams
	render.ground_hook = ground_map
	render.world_hook = world_map
	sky_debug = os.get_env("BOF4_SKY_DEBUG", context.temp_allocator) != ""
}

// BOF4_SKY_DEBUG: print the beams found, once a second.
@(private = "file")
sky_debug: bool

// The sky's beams, fixed on the map: the ground is cut in cells of
// BEAM_CELL world units (256 a tile), and a cell given a beam by its hash
// (BEAM_SHARE of them, the same every visit) holds a pair, a broad shaft and
// a thin one beside it. Each beam rises from its foot (on the leader's
// ground level) toward the sun; its foot and a point BEAM_HEIGHT up it are
// projected with the game's view, so the beams stay where they are in the
// world and pass out of sight as the leader walks on.
@(private = "file")
BEAM_CELL :: 1536
@(private = "file")
BEAM_SHARE :: 28 // in 100
// How far the beams lean toward the sun's side, for each unit up.
@(private = "file")
BEAM_LEAN :: 0.12
// On screen: the slant (pixels across per pixel up) and the rise from the
// foot to the point the beam's light thins out (PS1 pixels).
@(private = "file")
BEAM_SLANT :: 0.45
@(private = "file")
BEAM_RISE :: 320
// A beam fades out as its foot leaves the view (PS1 pixels from its
// centre), so it is seen to end on the ground, not cut by the screen's edge.
@(private = "file")
BEAM_FOOT_X :: 300
@(private = "file")
BEAM_FOOT_Y :: 135
// Half widths in world units, and the thin one's distance from the broad.
@(private = "file")
BEAM_BROAD :: 420
@(private = "file")
BEAM_THIN :: 45
// A cave's shafts of daylight (tag cave_rays): the sky's beams, the same
// shape, a little more often (CAVE_SHARE) and looked for further out
// (CAVE_REACH cells), so one or two valid ones usually show.
@(private = "file")
CAVE_SHARE :: 45 // in 100
@(private = "file")
CAVE_REACH :: 3
@(private = "file")
CAVE_MAX :: 3
// A cave's shaft no nearer the leader than this (world units).
@(private = "file")
CAVE_NEAR :: 700
@(private = "file")
BEAM_APART :: 330

@(private = "file")
sky_beams :: proc(at: ^[render.SKY_BEAMS][4]f32, w, fade: ^[render.SKY_BEAMS]f32) -> int {
	m, _ := sun_view()
	if m == {} {
		return 0
	}
	tr := [3]f32{f32(i32(cpu.lw(CAM_TR))), f32(i32(cpu.lw(CAM_TR + 4))), f32(i32(cpu.lw(CAM_TR + 8)))}
	h := f32(gte.state.h)
	target := [3]f32{f32(i16(cpu.lhu(CAM_TARGET))), f32(i16(cpu.lhu(CAM_TARGET + 2))), f32(i16(cpu.lhu(CAM_TARGET + 4)))}
	// CAM_TARGET's units are half the view's (the target maps to the view's
	// centre at half its value).
	view :: proc(m: [3][3]f32, tr, q: [3]f32) -> [3]f32 {
		p := q * 0.5
		return {
			m[0][0] * p.x + m[0][1] * p.y + m[0][2] * p.z + tr.x,
			m[1][0] * p.x + m[1][1] * p.y + m[1][2] * p.z + tr.y,
			m[2][0] * p.x + m[2][1] * p.y + m[2][2] * p.z + tr.z,
		}
	}
	// The beams' way: up, leaning a little toward the sun's side (the
	// field's camera looks down steeply, so the sun's own slant would lay
	// them almost flat on the screen).
	sun := [3]f32{render.sun_world.x * BEAM_LEAN, 1, render.sun_world.z * BEAM_LEAN}
	sun /= math.sqrt(sun.x * sun.x + sun.y * sun.y + sun.z * sun.z)
	// On screen the beams come down slanted from the sun's side (BEAM_SLANT
	// across for each pixel down), as Octopath's do: the world's own slant
	// would stand them upright under the field's steep camera.
	lean: f32 = -BEAM_SLANT
	{
		a, b := view(m, tr, target), view(m, tr, target + render.sun_world * 1000)
		if a.z > 64 && b.z > 64 && b.x * h / b.z > a.x * h / a.z {
			lean = BEAM_SLANT
		}
	}
	cave := map_has(.Cave_Rays)
	cell: f32 = BEAM_CELL
	share: u32 = cave ? CAVE_SHARE : BEAM_SHARE
	broad: f32 = BEAM_BROAD
	rise: f32 = BEAM_RISE
	reach: i32 = cave ? CAVE_REACH : 2
	map_id := u32(cpu.lhu(MAP_ID))
	Beam :: struct {
		at:   [4]f32,
		w:    f32,
		fade: f32,
		dist: f32,
	}
	found: [64]Beam
	nf := 0
	ground := beam_ground()
	cx0, cz0 := i32(math.floor(target.x / cell)), i32(math.floor(target.z / cell))
	for cz in cz0 - reach ..= cz0 + reach {
		for cx in cx0 - reach ..= cx0 + reach {
			hash := (u32(cx) * 73856093) ~ (u32(cz) * 19349663) ~ (map_id * 83492791)
			hash ~= hash >> 13
			hash *= 0x5bd1e995
			hash ~= hash >> 15
			if hash % 100 >= share {
				continue
			}
			fx := (f32(cx) + 0.2 + 0.6 * f32(hash >> 8 & 255) / 255) * cell
			fz := (f32(cz) + 0.2 + 0.6 * f32(hash >> 16 & 255) / 255) * cell
			// The thin one beside the broad, across the sun's way.
			side := [2]f32{-sun.z, sun.x}
			if n := math.sqrt(side.x * side.x + side.y * side.y); n > 1e-3 {
				side /= n
			}
			sgn: f32 = hash & 1 == 0 ? 1 : -1
			for k in 0 ..< 1 {
				foot := [3]f32{fx, target.y + beam_rise_at(fx, fz, ground), fz}
				half: f32 = broad
				if k == 1 {
					foot.x += side.x * BEAM_APART * sgn
					foot.z += side.y * BEAM_APART * sgn
					half = BEAM_THIN
				}
				a := view(m, tr, foot)
				if a.z < 64 || nf == len(found) {
					continue
				}
				fsx, fsy := a.x * h / a.z, a.y * h / a.z
				// A cave's shaft keeps off the lantern's pool round the leader.
				if cave && (fx - target.x) * (fx - target.x) + (fz - target.z) * (fz - target.z) < CAVE_NEAR * CAVE_NEAR {
					continue
				}
				// A cave's shaft does not cross the leader on screen (it would
				// wash the lantern's warm light off them).
				if cave {
					lt := view(m, tr, target)
					if lt.z > 64 {
						lx, ly := lt.x * h / lt.z, lt.y * h / lt.z
						if ly < fsy + 30 && ly > fsy - rise {
							t := (fsy - ly) / rise
							if abs(lx - (fsx + lean * rise * t)) < half * 0.5 * h / a.z * 0.8 + 12 {
								continue
							}
						}
					}
				}
				// Faded out as its foot leaves the view.
				off := max(abs(a.x * h / a.z) / BEAM_FOOT_X, abs(a.y * h / a.z) / BEAM_FOOT_Y)
				fade := 1 - clamp((off - 0.85) / 0.45, 0, 1)
				if fade <= 0 {
					continue
				}
				found[nf] = {
					at   = {fsx, fsy, fsx + lean * rise, fsy - rise},
					w    = half * 0.5 * h / a.z,
					fade = fade * fade * (3 - 2 * fade),
					dist = (fx - target.x) * (fx - target.x) + (fz - target.z) * (fz - target.z),
				}
				nf += 1
			}
		}
	}
	if sky_debug && cpu.vblanks() % 60 == 0 {
		vt := view(m, tr, target)
		vu := view(m, tr, target + {0, 1000, 0})
		fmt.eprintln("beams", nf, "target", target, "tr", tr, "h", h, "target on screen", vt.x * h / vt.z, vt.y * h / vt.z, vt.z, "1000 up", vu.x * h / vu.z, vu.y * h / vu.z, "m", m)
		for i in 0 ..< min(nf, 4) {
			fmt.eprintln("  ", found[i].at, found[i].w)
		}
	}
	// The nearest, as many as the picture takes.
	n := 0
	for n < (cave ? CAVE_MAX : render.SKY_BEAMS) && n < nf {
		best := n
		for i in n + 1 ..< nf {
			if found[i].dist < found[best].dist {
				best = i
			}
		}
		found[n], found[best] = found[best], found[n]
		at[n], w[n], fade[n] = found[n].at, found[n].w, found[n].fade
		n += 1
	}
	return n
}

// The sun, or the moon at night.
@(private)
sun_set :: proc(night: bool) {
	e := f32(night ? MOON_ELEVATION : SUN_ELEVATION) * math.RAD_PER_DEG
	a := f32(night ? MOON_AZIMUTH : SUN_AZIMUTH) * math.RAD_PER_DEG
	render.sun_world = {math.cos(e) * math.cos(a), math.sin(e), math.cos(e) * math.sin(a)}
}

// The view's rotation (world to view, by rows), 4.12 as the game keeps it.
@(private = "file")
sun_view :: proc() -> (m: [3][3]f32, ok: bool) {
	for i in 0 ..< 3 {
		for j in 0 ..< 3 {
			m[i][j] = f32(i16(cpu.lhu(CAM_MATRIX + u32(2 * (3 * i + j))))) / 4096
		}
	}
	return m, true
}

// A world place (CAM_TARGET's units) in view space (the view takes half
// those units): v = 0.5 * M * w + tr.
world_to_view :: proc(w: [3]f32) -> [3]f32 {
	m, _ := sun_view()
	tr := [3]f32{f32(i32(cpu.lw(CAM_TR))), f32(i32(cpu.lw(CAM_TR + 4))), f32(i32(cpu.lw(CAM_TR + 8)))}
	p := w * 0.5
	return {
		m[0][0] * p.x + m[0][1] * p.y + m[0][2] * p.z + tr.x,
		m[1][0] * p.x + m[1][1] * p.y + m[1][2] * p.z + tr.y,
		m[2][0] * p.x + m[2][1] * p.y + m[2][2] * p.z + tr.z,
	}
}

// The map from the screen (PS1 pixels from the view's centre, 1) to the
// ground plane at the leader's level, as world x, z (CAM_TARGET's units),
// for the cloud shadows: the inverse of the plane's projection (a 3x3
// homography; the view takes half CAM_TARGET's units).
@(private = "file")
ground_map :: proc() -> (g: [3][3]f32, ok: bool) {
	m, _ := sun_view()
	if m == {} {
		return
	}
	tr := [3]f32{f32(i32(cpu.lw(CAM_TR))), f32(i32(cpu.lw(CAM_TR + 4))), f32(i32(cpu.lw(CAM_TR + 8)))}
	h := f32(gte.state.h)
	y0 := f32(i16(cpu.lhu(CAM_TARGET + 2)))
	a := matrix[3, 3]f32{
		h * 0.5 * m[0][0], h * 0.5 * m[0][2], h * (0.5 * m[0][1] * y0 + tr.x),
		h * 0.5 * m[1][0], h * 0.5 * m[1][2], h * (0.5 * m[1][1] * y0 + tr.y),
		0.5 * m[2][0], 0.5 * m[2][2], 0.5 * m[2][1] * y0 + tr.z,
	}
	if abs(linalg.determinant(a)) < 1e-6 {
		return
	}
	inv := linalg.inverse(a)
	for i in 0 ..< 3 {
		for j in 0 ..< 3 {
			g[i][j] = inv[i, j]
		}
	}
	return g, true
}

// The map from a pixel's screen place times its view depth, its depth and 1
// (sx * z, sy * z, z, 1) to world x, y, z in CAM_TARGET's units, for the
// effects held to the world (render.world_hook): the view is
// v = 0.5 * M * w + tr and the screen s = h * v.xy / v.z, so
// w = 2 * M^-1 * ((sx z / h, sy z / h, z) - tr).
@(private = "file")
world_map :: proc() -> (w: [3][4]f32, ok: bool) {
	m, _ := sun_view()
	if m == {} {
		return
	}
	h := f32(gte.state.h)
	if h <= 0 {
		return
	}
	a := matrix[3, 3]f32{
		m[0][0], m[0][1], m[0][2],
		m[1][0], m[1][1], m[1][2],
		m[2][0], m[2][1], m[2][2],
	}
	if abs(linalg.determinant(a)) < 1e-6 {
		return
	}
	inv := linalg.inverse(a) * 2
	tr := [3]f32{f32(i32(cpu.lw(CAM_TR))), f32(i32(cpu.lw(CAM_TR + 4))), f32(i32(cpu.lw(CAM_TR + 8)))}
	for i in 0 ..< 3 {
		w[i][0] = inv[i, 0] / h
		w[i][1] = inv[i, 1] / h
		w[i][2] = inv[i, 2]
		w[i][3] = -(inv[i, 0] * tr.x + inv[i, 1] * tr.y + inv[i, 2] * tr.z)
	}
	return w, true
}

// The leader's floor for the beams' feet: its layer descriptor and the
// ground under the leader's cell (CAM_TARGET's units), desc 0 when unknown.
@(private = "file")
Beam_Ground :: struct {
	desc:  u32,
	under: i32,
}

@(private = "file")
beam_ground :: proc() -> (g: Beam_Ground) {
	pos := leader_obj() + 0xc
	desc := layer_desc(cpu.lbu(MAP_SECTION) + cpu.lbu(pos + 12))
	if desc == 0 {
		return
	}
	cx := (i32(cpu.lw(pos)) + 0x8000) >> 16
	cz := (i32(cpu.lw(pos + 8)) + 0x8000) >> 16
	under := ground_probe(desc, cx, cz)
	if under == 0 {
		return
	}
	return {desc, under}
}

// The most a beam's foot is moved from the leader's ground level (a cell is
// 256): a floor further off is taken for another storey or a wall's top.
@(private = "file")
BEAM_GROUND_REACH :: 3 * 256

// How far the ground under (x, z) lies from the leader's (CAM_TARGET's
// units, its y), 0 when unknown or off the grid.
@(private = "file")
beam_rise_at :: proc(x, z: f32, g: Beam_Ground) -> f32 {
	if g.desc == 0 {
		return 0
	}
	y := ground_probe(g.desc, i32(math.floor(x / 256 + 0.5)), i32(math.floor(z / 256 + 0.5)))
	if y == 0 || abs(y - g.under) > BEAM_GROUND_REACH {
		return 0
	}
	return f32(y - g.under)
}

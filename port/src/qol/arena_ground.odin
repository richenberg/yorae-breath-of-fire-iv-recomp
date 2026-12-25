// The battle arena's floor past the built stage.
//
// The game lays the arena's ground as a grid of quads, each reading its own
// 32x32 patch of the background's texture page. The stage itself, the
// diamond of detailed earth the 4:3 camera frames, uses a patch per cell;
// every cell outside it repeats one blank patch of the same page, pale and
// almost featureless. On the PlayStation that filler only showed when a
// spell swung the camera; widescreen shows it all the time, as a second,
// lighter floor meeting the stage along a straight seam.
//
// Those quads keep their place, their depth, their shape and the shading
// the game put on their corners, which fades the ground out at the arena's
// edge. Two things change: the patch they read, one and the same patch of
// the stage's own earth, the plainest of them; and their colour, lifted or
// dropped by the one gain that carries that patch's own average to the
// stage's average. Without the gain the whole ground outside sits at the
// tone of the single patch it repeats, which is a tone off the ground
// inside; with it the outside is the inside's own tone, still fading out
// at the edge as the game faded it.
//
// One patch for every cell, and not the nearest patch drawn, which was the
// first try: with a texture pack loaded an upscale gives each 32x32 patch
// far more contrast than the art it replaces, so cells reading different
// patches came out as a chequerboard of light and dark diamonds.
//
// The plainest patch, because whatever is drawn on it is drawn again in
// every cell. Plainest among the page's earth: the flattest patches of a
// page are its empty corners, dark and blank, and spreading one of those
// puts the arena back in a slab. What tells a blank corner from earth is
// its brightness, not how plain it is, so that is the test, and the pick
// is then free to be as plain as the page allows. Asking instead for a
// patch with some drawing on it, which is what this did at first, forces a
// patch with a feature in it: on 080c it picked one with a dark smudge
// (spread 14.4 against the 7.7 of the plainest earth there), and that
// smudge came back in every cell as a lattice of identical stamps, which
// is the chequerboard of corner squares the fix was meant to remove.
//
// Two other ways were tried and are worse. Rewriting the quads' colour
// instead, all of them to the stage's tone, throws away the game's own
// fade with them and leaves a flat slab a shade off the ground around it.
// Leaving the quads undrawn, for the battle's clear colour to show through
// (backdrop.odin), leaves a straight edge where that colour meets the earth
// and takes their depth out of the picture.
//
// The colour backdrop.odin lays past the arena is measured here too, and on
// the filler cells themselves, not on the stage: they are the ground at the
// arena's rim, already darkened by the game's own fade, and the fill picks
// up exactly where they stop. Measured on the stage instead, the fill came
// out a good deal lighter than the ground beside it and the arena ended in
// a pale wedge. Reading it back off the picture is worse still: out there
// the fill is most of what the picture shows, so it fed itself.
//
// Which patch is the filler is not listed by map: it is the one the frame
// repeats. A walk counts the patches it draws and the next walk uses the
// most repeated one, so each background brings its own. It is only taken
// for the filler if it is also flat (render.patch_look), almost one colour
// with nothing drawn on it, so real ground is never painted over.
//
// Only in widescreen (`arena_ground`, on by default): in 4:3 the view is
// the game's own and the filler stays as the game drew it.
package qol

import cpu "ps:psx/cpu"
import render "ps:psx/render"

// Side of a ground patch in texels, and the patches a walk may count.
@(private = "file")
PATCH :: 32
@(private = "file")
PATCHES :: 192
// Least times a patch must repeat in a walk to be read as the filler.
@(private = "file")
FILLER_LEAST :: 4
// The game mode a battle runs in (game.odin GAME_MODE).
@(private = "file")
MODE_FIGHT :: 5

@(private = "file")
Patch :: struct {
	page: [2]i32,
	clut: [2]i32,
	uv:   [2]i32,
}

@(private = "file")
arena_ground: struct {
	// The vblank the counts below belong to.
	at:      u64,
	seen:    [PATCHES]struct {
		patch:  Patch,
		n:      int,
		mean:   [3]f32,
		spread: f32,
	},
	seen_n:  int,
	// The filler the last walk settled on.
	filler:   Patch,
	have:     bool,
	// The stage's own colour, summed over this walk's real patches, and
	// what the last walk settled on.
	tone_sum: [3]f32,
	tone_n:   int,
	tone:     [3]f32,
	tone_ok:  bool,
	// The patch of real earth every filler cell reads, and how much its
	// colour has to be lifted or dropped to sit at the stage's own
	// average.
	earth:      Patch,
	earth_mean: [3]f32,
	earth_ok:   bool,
	gain:       [3]f32,
}

@(private)
arena_ground_init :: proc() {
	render.quad_patch_hook = quad_patch
}

// The 32x32 ground patch a quad reads, if it reads one whole.
@(private = "file")
patch_of :: proc(vs: []render.Vertex, m: ^render.Prim_Mode, page: [2]i32) -> (p: Patch, ok: bool) {
	if m.semi || len(vs) != 4 {
		return
	}
	u0, u1 := vs[0].u, vs[0].u
	v0, v1 := vs[0].v, vs[0].v
	for v in vs[1:] {
		u0, u1 = min(u0, v.u), max(u1, v.u)
		v0, v1 = min(v0, v.v), max(v1, v.v)
	}
	if u1 - u0 != PATCH - 1 || v1 - v0 != PATCH - 1 || u0 % PATCH != 0 || v0 % PATCH != 0 {
		return
	}
	return {page = page, clut = {m.clut_x, m.clut_y}, uv = {u0, v0}}, true
}

// Count p in this walk.
@(private = "file")
count_patch :: proc(p: Patch) {
	g := &arena_ground
	for &s in g.seen[:g.seen_n] {
		if s.patch == p {
			s.n += 1
			return
		}
	}
	if g.seen_n < PATCHES {
		// Its art is read once a walk, not once a quad: the walk draws the
		// same few patches over and over.
		mean, spread := render.patch_look(p.page.x, p.page.y, p.clut.x, p.clut.y, p.uv.x, p.uv.y)
		g.seen[g.seen_n] = {p, 1, mean, spread}
		g.seen_n += 1
	}
}

// How bright a patch has to be, against the page's own patches, to count as
// earth and not one of the page's empty corners.
@(private = "file")
EARTH_SHARE :: 0.65

@(private = "file")
lum :: proc(c: [3]f32) -> f32 {
	return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b
}

// The walk is over: its most repeated patch is the filler of the next one.
@(private = "file")
settle :: proc() {
	g := &arena_ground
	best, n, ties := Patch{}, 0, 0
	for s in g.seen[:g.seen_n] {
		if s.n > n {
			best, n, ties = s.patch, s.n, 1
		} else if s.n == n {
			ties += 1
		}
	}
	g.have = n >= FILLER_LEAST && ties == 1
	if g.have {
		g.filler = best
	}
	// The stage's own tone, and the patch to spread over the cells outside
	// it. Both are taken from the patches of the filler's own page: the
	// tone is their average weighted by the cells each covers, which is
	// what the stage looks like as a whole; the patch is the flattest of
	// them, the one with the least drawn on it, because whatever is drawn
	// on it is drawn again in every cell.
	//
	// Flattest among the page's earth, not among all of it: the flattest
	// patches of a page are its empty corners, dark and blank, and
	// spreading one of those puts the arena back in a slab. What tells
	// them apart is their brightness, not how plain they are, so the test
	// is brightness (EARTH_SHARE of the page's own average) and the pick
	// is then free to be as plain as the page allows. Asking for a patch
	// with some drawing on it instead, which is what this did at first,
	// forces a patch with a feature in it, and that feature comes back as
	// a lattice of identical stamps across the whole ground outside.
	if g.have {
		sum, weight := [3]f32{}, f32(0)
		for s in g.seen[:g.seen_n] {
			if s.patch == g.filler || s.patch.page != g.filler.page || s.patch.clut != g.filler.clut {
				continue
			}
			sum += s.mean * f32(s.n)
			weight += f32(s.n)
		}
		if weight > 0 {
			page := sum / weight
			floor := EARTH_SHARE * lum(page)
			art, art_w := [3]f32{}, f32(0)
			pick, pick_mean, pick_off, pick_ok := Patch{}, [3]f32{}, f32(0), false
			for s in g.seen[:g.seen_n] {
				if s.patch == g.filler || s.patch.page != g.filler.page || s.patch.clut != g.filler.clut {
					continue
				}
				if lum(s.mean) < floor {
					continue
				}
				art += s.mean * f32(s.n)
				art_w += f32(s.n)
				if !pick_ok || s.spread < pick_off {
					pick, pick_mean, pick_off, pick_ok = s.patch, s.mean, s.spread, true
				}
			}
			if pick_ok && art_w > 0 {
				art /= art_w
				g.earth, g.earth_mean, g.earth_ok = pick, pick_mean, true
				for i in 0 ..< 3 {
					g.gain[i] = pick_mean[i] < 2 ? 1 : clamp(art[i] / pick_mean[i], TONE_LEAST, TONE_MOST)
				}
			}
		}
	}
	if g.tone_n > 0 {
		g.tone, g.tone_ok = g.tone_sum / f32(g.tone_n), true
		render.arena_tone(g.tone)
	}
	g.tone_sum, g.tone_n = {}, 0
	g.seen_n = 0
}

// Filler cells measured for the rim's colour in one walk: enough for an
// average, few enough to cost nothing.
@(private = "file")
TONE_PATCHES :: 12

// How far the filler's colour may be pushed to reach the stage's tone.
@(private = "file")
TONE_LEAST :: 0.15
@(private = "file")
TONE_MOST :: 3.0

@(private = "file")
quad_patch :: proc(vs: []render.Vertex, m: ^render.Prim_Mode, page: [2]i32) {
	if !config.window_arena_ground || !config.window.widescreen {
		return
	}
	if cpu.lhu(GAME_MODE) != MODE_FIGHT {
		if arena_ground.have || arena_ground.seen_n > 0 {
			arena_ground = {}
			render.arena_tone_clear()
		}
		return
	}
	p, ok := patch_of(vs, m, page)
	if !ok {
		return
	}
	g := &arena_ground
	if v := cpu.vblanks(); v != g.at {
		if g.seen_n > 0 {
			settle()
		}
		g.at = v
	}
	count_patch(p)
	if !g.have {
		return
	}
	if p != g.filler {
		// A patch of the stage: counted above, with its art read once a
		// walk. The tone and the patch to spread are settled at the end of
		// the walk, over the whole table.
		return
	}
	// The filler: read one and the same patch of the stage's own earth in
	// every cell. One patch, not the nearest one drawn, because an upscale
	// gives each patch far more contrast than the art it replaces, so cells
	// reading different patches came out as a chequerboard of light and
	// dark diamonds. The game's own shading on the corners is untouched, so
	// the ground still fades out at the arena's edge as it did.
	if !g.earth_ok {
		return
	}
	if _, spread := render.patch_look(p.page.x, p.page.y, p.clut.x, p.clut.y, p.uv.x, p.uv.y); spread >= render.PATCH_FLAT {
		return
	}
	if m.raw {
		// Drawn with no colour of its own: give it the one that leaves the
		// texture as it is, for the gain below to work on.
		m.raw = false
		for &v in vs {
			v.r, v.g, v.b = 128, 128, 128
		}
	}
	lit: [3]f32
	for &v in vs {
		v.u += g.earth.uv.x - p.uv.x
		v.v += g.earth.uv.y - p.uv.y
		v.r = i32(clamp(f32(v.r) * g.gain.r, 0, 255))
		v.g = i32(clamp(f32(v.g) * g.gain.g, 0, 255))
		v.b = i32(clamp(f32(v.b) * g.gain.b, 0, 255))
		lit += {f32(v.r), f32(v.g), f32(v.b)}
	}
	// The rim's own colour, for the fill that carries on past it: these
	// cells as they are now drawn.
	if g.tone_n < TONE_PATCHES {
		// lit already carries the gain, so the patch's own mean is enough.
		g.tone_sum += g.earth_mean * (lit / f32(len(vs) * 128))
		g.tone_n += 1
	}
}

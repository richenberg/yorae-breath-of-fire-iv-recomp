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
// Those quads keep their place, their depth and their shape; only their
// colour is rewritten, all of them to one tone, the tone of the stage's own
// earth. The patch they read has nothing drawn on it, so its tone is all
// that shows, and the ground past the stage becomes one quiet continuation
// of it instead of a second, paler floor.
//
// They are given one tone and not each quad's own shading multiplied,
// because the game shades these flat, a colour to a quad: on a patch with
// no drawing on it that reads as a grid of lighter and darker diamonds,
// which is what was left after the first try at this.
//
// Two other ways were tried first and are worse. Pointing the quads at the
// terrain's own patches breaks down with a texture pack loaded: an upscale
// gives every 32x32 patch much more contrast than the art it replaces, so
// earth patches repeated over the cells read as a chequerboard. Leaving the
// quads undrawn, for the battle's clear colour to show through
// (backdrop.odin), leaves a straight edge where that colour meets the
// earth, and takes their depth out of the picture with them.
//
// The stage's tone is measured here, on the stage's own patches, each one's
// mean texel shaded by its quad's own colour, exactly as the game draws it.
// Reading it back off the picture fed itself, because the fill is most of
// what the picture shows out there, so a tone once too light stayed light.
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
		patch: Patch,
		n:     int,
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
		g.seen[g.seen_n] = {p, 1}
		g.seen_n += 1
	}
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
	if g.tone_n > 0 {
		g.tone, g.tone_ok = g.tone_sum / f32(g.tone_n), true
		render.arena_tone(g.tone)
	}
	g.tone_sum, g.tone_n = {}, 0
	g.seen_n = 0
}

// Patches measured for the ground's colour in one walk: enough for an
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
		// A patch of the stage: its colour, as this quad draws it.
		if g.tone_n < TONE_PATCHES && p.page == g.filler.page && p.clut == g.filler.clut {
			mean, flat := render.patch_look(p.page.x, p.page.y, p.clut.x, p.clut.y, p.uv.x, p.uv.y)
			if !flat {
				lit: [3]f32
				for v in vs {
					lit += {f32(v.r), f32(v.g), f32(v.b)}
				}
				lit /= f32(len(vs) * 128)
				g.tone_sum += mean * lit
				g.tone_n += 1
			}
		}
		return
	}
	// The filler: give it the stage's tone.
	mean, flat := render.patch_look(p.page.x, p.page.y, p.clut.x, p.clut.y, p.uv.x, p.uv.y)
	if !flat || !g.tone_ok {
		return
	}
	gain: [3]f32
	for i in 0 ..< 3 {
		if mean[i] < 2 {
			return
		}
		gain[i] = clamp(g.tone[i] / mean[i], TONE_LEAST, TONE_MOST)
	}
	m.raw = false
	for &v in vs {
		v.r = i32(clamp(gain.r * 128, 0, 255))
		v.g = i32(clamp(gain.g * 128, 0, 255))
		v.b = i32(clamp(gain.b * 128, 0, 255))
	}
	return
}

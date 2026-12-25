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
// Those quads take the terrain's own patch instead: the last real patch
// drawn from the same page and palette, which in an ordering-table walk is
// a cell at much the same depth, so the ground carries on past the stage
// with its own earth. Nothing else changes: the geometry, the depths and
// the shadows on it stay the game's.
//
// Which patch is the filler is not listed by map: it is the one the frame
// repeats. A walk counts the patches it draws and the next walk uses the
// most repeated one, so each background brings its own.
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
	// The filler the last walk settled on, and the last real patch drawn
	// from its page and palette (kept between walks: the first cells of a
	// walk are the far ones, which are filler).
	filler:  Patch,
	have:    bool,
	last:    Patch,
	last_ok: bool,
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
	} else {
		g.last_ok = false
	}
	g.seen_n = 0
}

@(private = "file")
quad_patch :: proc(vs: []render.Vertex, m: ^render.Prim_Mode, page: [2]i32) {
	if !config.window_arena_ground || !config.window.widescreen {
		return
	}
	if cpu.lhu(GAME_MODE) != MODE_FIGHT {
		if arena_ground.have || arena_ground.seen_n > 0 {
			arena_ground = {}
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
		if p.page == g.filler.page && p.clut == g.filler.clut {
			g.last, g.last_ok = p, true
		}
		return
	}
	if !g.last_ok {
		return
	}
	for &v in vs {
		v.u += g.last.uv.x - p.uv.x
		v.v += g.last.uv.y - p.uv.y
	}
}

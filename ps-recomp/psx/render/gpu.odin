// Software GPU: 1 MiB VRAM plus a GP0 command interpreter and rasterizer.
//
// The game builds GP0 packets in RAM exactly as on hardware; DrawOTag walks the
// ordering table and feeds each packet here. Rendering targets VRAM so texture
// pages, CLUTs and framebuffers interact the same way they do on a PS1.
package psx_render

import "base:intrinsics"
import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:simd"
import "core:slice"
import gte "../gte"
import cpu "../cpu"
import io "../io"
import "ps:core"


VRAM_W :: 1024
VRAM_H :: 512

vram: [VRAM_W * VRAM_H]u16

// What the camera sees through (see_through, not a PS1 feature): faded
// pixels are drawn as usual into this layer, starting from the target pixel
// under them, the nearest keeping the pixel along with its opacity, and
// gpu_ghost_flush lays the layer over the target once.
@(private)
Ghost_Layer :: struct {
	pix:    []u16, // VRAM's
	rgb:    []u32, // the hi-res target's
	alpha:  []u8, // 0 where nothing was drawn
	z:      []f32,
	lo, hi: [2]i32, // the box touched, hi exclusive; empty when lo >= hi
}

// A buffer the rasterizer draws into: VRAM itself, or its copy at a higher
// resolution (render_scale, not a PS1 feature). Every draw goes to each
// target: VRAM stays exactly as the PS1 has it, for textures and the game's
// reads, while the display shows the finer copy. Textures are always read
// from VRAM.
@(private)
Target :: struct {
	// VRAM's pixels; the hi-res target's are true colour (rgb, hi_pixel).
	pix:   []u16,
	rgb:   []u32,
	// Pixels per VRAM pixel along each axis (1, 2, 4, 6 or 8); w, h the
	// buffer's size, unit the size of its pixel in VRAM pixels.
	scale: i32,
	w, h:  i32,
	unit:  f32,
	ghost: Ghost_Layer,
	// Per pixel, the picture whose door back drew it (picture.odin), and
	// the walk it was noted in.
	door:  []u8,
	walk:  []u16,
	// The hi-res target's depth buffer (depth_buffer.odin; on the host GPU
	// its own).
	zbuf:  []u32,
	// Rasterized on Vulkan (vk_target.odin), every draw queued; every other
	// path stays software, on planes in the Vulkan target's host-cached
	// memory, after raster_sync.
	vk:    bool,
}

targets: [2]Target
// Targets drawn into: VRAM, then the hi-res copy when there is one.
target_count := 1

@(private)
vram_layers: struct {
	ghost_pix:   [VRAM_W * VRAM_H]u16,
	ghost_alpha: [VRAM_W * VRAM_H]u8,
	ghost_z:     [VRAM_W * VRAM_H]f32,
	door:        [VRAM_W * VRAM_H]u8,
	walk:        [VRAM_W * VRAM_H]u16,
}

@(init, private)
vram_target_init :: proc "contextless" () {
	l := &vram_layers
	targets[0] = {
		pix = vram[:],
		scale = 1,
		w = VRAM_W,
		h = VRAM_H,
		unit = 1,
		ghost = {pix = l.ghost_pix[:], alpha = l.ghost_alpha[:], z = l.ghost_z[:], lo = {VRAM_W, VRAM_H}},
		door = l.door[:],
		walk = l.walk[:],
	}
}

@(private)
live_targets :: #force_inline proc() -> []Target {
	return targets[:target_count]
}

// While an in-between pass draws (hi_only_begin): its picture is taken
// from the hi-res target alone and VRAM is put back after it, so VRAM's
// draws (polygons, rectangles, lines, ghost and picture lays) are left out.
// The draw areas they would have drawn into are noted (`cells`); a texture,
// image move or VRAM read from one of those (the frame drawing into a
// texture it then reads) marks the pass `missed`, to be drawn again in full.
// Fills, image moves and uploads still go to both: they are VRAM's data.
@(private)
hi_only: struct {
	on, missed: bool,
	// The draw area now set is in `cells`.
	area_noted: bool,
	cells:      Cells,
}

// Targets a draw goes to: both, or in a hi-only pass the hi-res one alone.
@(private)
drawn_targets :: #force_inline proc() -> []Target {
	if !hi_only.on {
		return targets[:target_count]
	}
	if !hi_only.area_noted {
		hi_only.area_noted = true
		if gpu.x2 >= gpu.x1 && gpu.y2 >= gpu.y1 {
			cells_add(&hi_only.cells, gpu.x1, gpu.y1, gpu.x2 - gpu.x1 + 1, gpu.y2 - gpu.y1 + 1)
		}
	}
	return targets[1:2]
}

// Draw only the hi-res target until hi_only_end; inside a pass, with one.
// False when it does not apply (nothing changes).
hi_only_begin :: proc() -> bool {
	if target_count != 2 || !io.events_frozen {
		return false
	}
	hi_only = {on = true}
	return true
}

// End the hi-only drawing; true when the pass read VRAM it left undrawn and
// its picture must be drawn again with both targets.
hi_only_end :: proc() -> (missed: bool) {
	missed = hi_only.on && hi_only.missed
	hi_only.on = false
	return
}

// A read of VRAM pixels x, y, w x h in a hi-only pass.
hi_only_read :: #force_inline proc(x, y, w, h: i32) {
	if hi_only.on && !hi_only.missed && cells_hit(&hi_only.cells, x, y, w, h) {
		hi_only.missed = true
	}
}

// The target the display shows.
shown_target :: #force_inline proc() -> ^Target {
	return &targets[target_count - 1]
}

// Whether the shown target's picture is converted on the GPU, into a frame
// slot (vk_frame) the host shows, not into the host's buffer.

gpu_frames :: proc() -> bool {
	return shown_target().vk
}

// Convert the shown target's area into frame slot `slot` on its GPU.
gpu_frame :: proc(slot: int, x, y, w, h: i32) {
	vk_frame(slot, x, y, w, h)
}

// Frame slot `slot`'s pixels, waiting for its conversion.
gpu_frame_take :: proc(slot: int) -> []u32 {
	return vk_frame_take(slot)
}

// Frame slot `slot`'s pixels at the given offsets only (ambient_points):
// the rest of the returned frame is stale. Nil when the slot's frame is not
// w wide or the pixels are not on the device.
gpu_frame_points :: proc(slot: int, w: i32, offsets: []int) -> []u32 {
	return vk_frame_points(slot, w, offsets)
}

// Frame slot `slot`'s conversion's number, for gpu_frame_bright.
gpu_frame_mark :: proc(slot: int) -> int {
	return gpu_vk.frames[slot].mark
}

// Conversion `mark`'s outer bands (the widescreen sides of a 2D screen),
// worked out on the device: no frame read back for them.
gpu_frame_bands :: proc(mark: int) -> Frame_Bands {
	return vk_frame_bands(mark)
}

// Whether conversion `mark` has a pixel above black; `known` false when
// its flag has since been reused.
gpu_frame_bright :: proc(mark: int) -> (bright, known: bool) {
	return vk_frame_bright(mark)
}

// A hi-res target pixel holds 8-bit channels as the display shows them,
// r << 16 | g << 8 | b, and the mask bit at HI_MASK: draws shade and blend
// it at 8 bits a channel, undithered (not a PS1 feature), while VRAM keeps
// the PS1's 15-bit pixels.
@(private)
HI_MASK :: 0x8000_0000

// A hi-res target pixel's view depth, for the depth of field (post.odin):
// 64 view units a step from 1, 0 for none (menus, text, character
// sprites, fills, copies from VRAM). A see-through blend keeps the depth of
// what shows through it, and so do ghosts and pictures laid over a pixel.
@(private)
HI_DEPTH :: 0x7e00_0000
@(private)
HI_DEPTH_SHIFT :: 25

// View depth z (0 unknown) as HI_DEPTH bits.
@(private)
depth_bits :: #force_inline proc(z: f32) -> u32 {
	if z <= 0 {
		return 0
	}
	return u32(clamp(i32(min(z, 0x10000)) >> 6, 1, 63)) << HI_DEPTH_SHIFT
}

// Semi-transparent textured triangles (effects) on the hi-res target mix
// their four nearest texels instead of taking the nearest one (not a PS1
// feature). Set from the config ([window] smooth_effects).
smooth_effects := false

// All textured polygons drawn in 3D (the world, and people as see-through
// files them) on the hi-res target mix their four nearest texels too, solid
// ones included, the mix sharpened to the polygon's magnification so a
// texel stays a sharp square with a soft one-pixel edge (not a PS1 feature).
// Set from the config ([window] smooth_textures).
smooth_textures := false

// Distance fog (not a PS1 feature): on the hi-res target, a solid pixel
// with view depth z is mixed toward `color` (r << 16 | g << 8 | b) by
// most / 256 times where z stands from near to far (inv = 1 / (far - near)),
// so the far ground fades into the haze the game's backdrop draws there and the
// edge the game stops drawing at does not show. Set by the game at each frame's
// clear (stamp, vblanks) and lapsing FOG_VBLANKS after, so a screen that
// stops clearing is not left fogged; a draw keeps the fog of when it was
// queued (Plot_Env).
Fog :: struct {
	on:        bool,
	near, inv: f32,
	most:      i32,
	color:     u32,
	stamp:     u64,
}
fog: Fog
@(private)
FOG_VBLANKS :: 8

// Largest sharpness (Prim_Mode.sharp) a polygon takes: one whose texels
// are this many pixels wide or more mixes as nearest but at the edge pixel.
@(private)
SHARP_MAX :: 64 << 8

// VRAM pixel c as a hi-res target pixel.
@(private)
hi_pixel :: #force_inline proc(c: u16) -> u32 {
	return u32(c & 31) << 19 | u32(c >> 5 & 31) << 11 | u32(c >> 10 & 31) << 3 | u32(c & 0x8000) << 16
}

// What a filed sprite's additive texels lose on each channel (8 bits), for
// the hi-res target only. The footstep dust puff's soft gray runs out at
// 6 / 31, not 0, at the edges of its quad, so under the close camera it
// lifted a hard-edged box out of the focus's shadow at its feet; less
// that, its gradient meets the edges at nothing. shaders/hi_draw.glsl has it
// too.
@(private)
GLOW_FLOOR :: 6 << 3

// Additive texel t8 (hi_pixel) less GLOW_FLOOR on each channel.
@(private)
glow_floor :: #force_inline proc(t8: u32) -> u32 {
	o := t8 & HI_MASK
	for s in u32(0) ..< 3 {
		o |= u32(max(i32(t8 >> (8 * s) & 255) - GLOW_FLOOR, 0)) << (8 * s)
	}
	return o
}

// Target t's pixels as type P: u16 for VRAM, u32 for the hi-res target.
@(private)
target_pix :: #force_inline proc(t: ^Target, $P: typeid) -> []P {
	when P == u32 {return t.rgb} else {return t.pix}
}

@(private)
ghost_pix :: #force_inline proc(g: ^Ghost_Layer, $P: typeid) -> []P {
	when P == u32 {return g.rgb} else {return g.pix}
}

// The mask bit of a pixel of type P.
@(private)
pixel_mask :: #force_inline proc($P: typeid) -> P {
	when P == u32 {return HI_MASK} else {return 0x8000}
}

// The bits a pixel of type P laid over another (a ghost, a picture) takes
// from the one under it: the mask bit, and the depth (HI_DEPTH).
@(private)
pixel_kept :: #force_inline proc($P: typeid) -> P {
	when P == u32 {return HI_MASK | HI_DEPTH} else {return 0x8000}
}

// Whether pixel c is black at VRAM's precision (its 5-bit channels zero).
@(private)
pixel_black :: #force_inline proc(c: $P) -> bool {
	when P == u32 {return c & 0xf8f8f8 == 0} else {return c & 0x7fff == 0}
}

// Index of target pixel x, y (wrapping as VRAM does).
@(private)
target_index :: #force_inline proc(t: ^Target, x, y: i32) -> i32 {
	return wrap(y, t.h) * t.w + wrap(x, t.w)
}

// a wrapped into 0 ..< n (floored modulo; n > 0, any n, not only powers of
// two), the common in-range case without a division.
wrap :: #force_inline proc "contextless" (a, n: i32) -> i32 {
	if u32(a) < u32(n) {
		return a
	}
	return a %% n
}

// a / b rounded down (b > 0), as `>>` rounds a negative a.
floor_div :: #force_inline proc "contextless" (a, b: i32) -> i32 {
	q := a / b
	if a % b < 0 {
		q -= 1
	}
	return q
}

// a / b rounded up (b > 0).
ceil_div :: #force_inline proc "contextless" (a, b: i32) -> i32 {
	return -floor_div(-a, b)
}

// The odd part of target scale s: a target pixel is SUB_PIXEL * f / s of
// the rasterizers' sub-pixel steps once corners are taken f times finer, a
// whole number for every scale up to 16 (1 for powers of two).
scale_fine :: #force_inline proc "contextless" (s: i32) -> i32 {
	return s >> intrinsics.count_trailing_zeros(u32(s))
}

// Draw the hi-res target on the GPU ([window] hardware); set before
// platform_init. GPU overrides it.
hardware_renderer := true

// Start the backend drawing the hi-res target: GPU=sw (none) or vk; unset,
// vk when hardware_renderer.
// Whether the hi-res target is on Vulkan (gpu_init found a device).
gpu_vk_on :: proc() -> bool {
	return gpu_vk.on
}

// Whether gpu_init will try the Vulkan target.
gpu_wants_vk :: proc() -> bool {
	backend := core.env("GPU")
	if backend == "" {
		backend = hardware_renderer ? "vk" : "sw"
	}
	return backend == "vk"
}

gpu_init :: proc() {
	backend := core.env("GPU")
	// GL=0 and GL=1 chose sw and the GL target, which is gone.
	if gl := core.env("GL"); gl != "" {
		fmt.eprintln(core.ENV_PREFIX + "GL is gone and ignored, use " + core.ENV_PREFIX + "GPU=sw or vk:", gl)
	}
	asked := backend != ""
	if !asked {
		backend = hardware_renderer ? "vk" : "sw"
	}
	switch backend {
	case "sw":
	case "vk":
		// Without a device that will do, software.
		if !vk_init() {
			fmt.eprintln(asked ? core.ENV_PREFIX + "GPU=vk: no Vulkan device that will do (drawing in software)" : "no Vulkan device that will do (drawing in software)")
		}
	case:
		fmt.eprintln(core.ENV_PREFIX + "GPU: not sw or vk (drawing in software):", backend)
	}
}

// A forked child draws no hi-res target (it shows nothing) and leaves the
// parent's GPU backend alone.
gpu_fork_child :: proc() {
	if gpu_vk.on {
		gpu_vk = {}
		target_count = 1
	}
}

// The largest render scale (9x: 2880x2160 for the 320x240 picture, 4K).
RENDER_SCALE_MAX :: 9

// Draw at `scale` times VRAM's resolution (1, 2, 4, 6, 8 or 9): make or drop
// the hi-res target, filling a new one from VRAM. Call between walks.
render_targets_set :: proc(scale_in: i32) {
	scale := clamp(scale_in, 1, RENDER_SCALE_MAX)
	if target_count == 2 && targets[1].scale == scale {
		return
	}
	if target_count == 2 {
		raster_sync()
		t := &targets[1]
		if t.vk {
			vk_target_drop(t)
		} else {
			delete(t.rgb)
			delete(t.ghost.rgb)
			delete(t.ghost.alpha)
			delete(t.ghost.z)
			delete(t.door)
			delete(t.walk)
			delete(t.zbuf)
		}
		t^ = {}
		target_count = 1
	}
	if scale == 1 {
		return
	}
	w, h := i32(VRAM_W) * scale, i32(VRAM_H) * scale
	n := int(w * h)
	t := &targets[1]
	t^ = {
		scale = scale,
		w = w,
		h = h,
		unit = 1 / f32(scale),
		ghost = {lo = {w, h}},
	}
	if gpu_vk.on {
		t.vk = true
		vk_target_make(t)
	} else {
		t.rgb = make([]u32, n)
		t.ghost.rgb, t.ghost.alpha, t.ghost.z = make([]u32, n), make([]u8, n), make([]f32, n)
		t.door = make([]u8, n)
		t.walk = make([]u16, n)
		t.zbuf = make([]u32, n)
	}
	slice.fill(t.zbuf, Z_EMPTY)
	for y in 0 ..< h {
		for x in 0 ..< w {
			t.rgb[y * w + x] = hi_pixel(vram[(y / scale) * VRAM_W + (x / scale)])
		}
	}
	target_count = 2
}

Draw_State :: struct {
	// Drawing area, inclusive.
	x1, y1, x2, y2: i32,
	off_x, off_y:   i32,
	// Texture page (E1).
	tex_x, tex_y:   i32,
	abr:            u32,
	tp:             u32,
	// E1 bit 9: dither shaded and texture-blended pixels (see plot).
	dither:         bool,
	// E1 bits 12/13: rectangles step texture coordinates backwards.
	flip_x, flip_y: bool,
	// Texture window (E2), in 8-pixel units.
	tw_mask_x, tw_mask_y, tw_off_x, tw_off_y: u32,
	// Mask bit control (E6).
	set_mask:       bool,
	check_mask:     bool,
}

gpu: Draw_State

// What a draw reads besides its target and VRAM's textures: the draw state
// and the walk's portal, see-through and picture state as they were when it
// was issued. A queued draw (raster.odin) runs after they have moved on.
@(private)
Plot_Env :: struct {
	st:         Draw_State,
	portal:     ^Mask,
	see_active: bool,
	see_direct: bool,
	depth_on:   bool,
	fog:        Fog,
	// The walk's depth buffer key (z_walk_begin), 0 drawing without.
	z_key:      u32,
}

@(private)
plot_env :: proc() -> Plot_Env {
	return {st = gpu, portal = mask_now, see_active = see.active, see_direct = see.direct, depth_on = depth_walk.on, z_key = see.z_key, fog = fog.on && cpu.vblanks() - fog.stamp <= FOG_VBLANKS ? fog : {}}
}

// One pass drawing into a target: the rows it draws, those whose band of
// 1 << BAND_SHIFT rows, counted round `bands`, is `band`; and the box of the
// target's ghost layer it touched, merged into the layer's when done. tm is
// the texture map of the primitive being drawn, set with its plot flags
// (tri_rows, draw_rect).
@(private)
Raster :: struct {
	t:           ^Target,
	e:           ^Plot_Env,
	band, bands: i32,
	lo, hi:      [2]i32,
	tm:          Texel_Map,
}

BAND_SHIFT :: 3

@(private)
raster_make :: proc(t: ^Target, e: ^Plot_Env, band: i32 = 0, bands: i32 = 1) -> Raster {
	return {t = t, e = e, band = band, bands = bands, lo = {t.w, t.h}}
}

@(private)
raster_mine :: #force_inline proc(ra: ^Raster, y: i32) -> bool {
	return ra.bands == 1 || (y >> BAND_SHIFT) % ra.bands == ra.band
}

@(private)
raster_ghost_merge :: proc(ra: ^Raster) {
	g := &ra.t.ghost
	if ra.lo.x < ra.hi.x {
		g.lo = {min(g.lo.x, ra.lo.x), min(g.lo.y, ra.lo.y)}
		g.hi = {max(g.hi.x, ra.hi.x), max(g.hi.y, ra.hi.y)}
	}
}

Vertex :: struct {
	x, y:    i32,
	// x, y in sixteenths of a pixel: past them by the exact projection's
	// sub-pixel part when the GTE projected the vertex.
	sx, sy:  i32,
	r, g, b: i32,
	u, v:    i32,
	// View depth from the GTE (see_through), 0 when unknown.
	z:       f32,
}

Prim_Mode :: struct {
	textured:   bool,
	raw:        bool,
	semi:       bool,
	gouraud:    bool,
	dither:     bool,
	// Its vertices carry view depth: pixels are faded by see_alpha, as a
	// face covering the focus as `cover` says.
	depth:      bool,
	// Every vertex carries its own view depth (none filled in): textures
	// are mapped with perspective (not a PS1 feature) instead of warping
	// across the polygon.
	persp:      bool,
	cover:      See_Cover,
	// A sprite (Prim_Shape .Sprite): faded pixels blend straight into VRAM,
	// over any ghost behind them, so a ghost before it (a roof) does not hide
	// it.
	flat:       bool,
	// A sprite in the field or a battle: lit with a rim (light.odin).
	rim:        bool,
	// A world sprite's ground shadow (light.odin sprite_shadows): its
	// darkening at the feet (0 not one), the feet and its height on screen
	// in sixteenths of a pixel.
	shadow:     f32,
	shadow_y:   [2]f32,
	// Its middle column on screen, sixteenths: the one place the whole
	// shadow asks whether the sun reaches it (hi_draw.glsl), so every
	// pixel of it answers alike.
	shadow_mid: f32,
	// A sprite without depth of its own: the view depth at its anchor, kept
	// in its pixels for the lighting (light.odin sprite_depth); 0 for none.
	light_z:    f32,
	// Scenery lit by the point lights on screen (light.odin), without a
	// normal.
	plit:       bool,
	// The picture (index + 1) whose door back this is part of (0 none).
	door:       u8,
	// Mix the four nearest texels on the hi-res target (smooth_effects,
	// smooth_textures); solid texels too when smooth_all.
	smooth:     bool,
	smooth_all: bool,
	// VRAM pixels a texel spans, in 256ths (polygon_sharp), 0 for a plain
	// mix: the mix's weights are steepened by it on the hi-res target
	// (sharp_weight).
	sharp:      i32,
	// Mark additive see-through texels HI_GLOW (bloom_effects).
	glow:       bool,
	// Its part in the depth buffer (depth_buffer.odin), and for a sprite
	// the plane its depth is taken from (z_sprite_plane; zero for the
	// polygon's own).
	z_mode:     Z_Mode,
	z_plane:    [3]f32,
	// A world polygon drawn in 3D (Prim_Shape .World): no size limit; a
	// decal lying on another.
	world:      bool,
	decal:      bool,
	// Water's texture (water.odin water_face): the depth buffer marks it.
	water:      bool,
	clut_x:     i32,
	clut_y:     i32,
}

vram_at :: #force_inline proc(x, y: i32) -> ^u16 #no_bounds_check {
	return &vram[(y & (VRAM_H - 1)) * VRAM_W + (x & (VRAM_W - 1))]
}

// Sign-extend an 11-bit GPU coordinate.
@(private)
sx11 :: #force_inline proc(v: u32) -> i32 {
	return i32(v << 21) >> 21
}

set_tpage :: proc(tp: u32) {
	gpu.tex_x = i32(tp & 0xf) * 64
	gpu.tex_y = i32((tp >> 4) & 1) * 256
	gpu.abr = (tp >> 5) & 3
	gpu.tp = (tp >> 7) & 3
}

// Where a primitive's texels come from: its texture page, depth and CLUT,
// and the texture window (E2) as masks, a coordinate c reading
// c & and | or. Worked out once a primitive (texel_map), not each texel.
@(private)
Texel_Map :: struct {
	and_u, or_u, and_v, or_v: u32,
	tex_x, tex_y:             i32,
	tp:                       u32,
	clut_x, clut_y:           i32,
}

@(private)
texel_map :: #force_inline proc(st: ^Draw_State, m: ^Prim_Mode) -> Texel_Map {
	return {
		and_u = 0xff & ~(st.tw_mask_x * 8),
		or_u = (st.tw_off_x & st.tw_mask_x) * 8,
		and_v = 0xff & ~(st.tw_mask_y * 8),
		or_v = (st.tw_off_y & st.tw_mask_y) * 8,
		tex_x = st.tex_x,
		tex_y = st.tex_y,
		tp = st.tp,
		clut_x = m.clut_x,
		clut_y = m.clut_y,
	}
}

// The start of VRAM row y in vram, wrapped as vram_at wraps it.
@(private)
vram_row :: #force_inline proc(y: i32) -> i32 {
	return (y & (VRAM_H - 1)) * VRAM_W
}

// The texel at u (windowed) in VRAM row start row of a texture of depth TP
// (tm.tp), through the CLUT for a 4- or 8-bit one.
@(private)
tp_texel :: #force_inline proc(tm: ^Texel_Map, $TP: u32, row: i32, u: u32) -> u16 #no_bounds_check {
	when TP == 0 {
		w := vram[row + ((tm.tex_x + i32(u >> 2)) & (VRAM_W - 1))]
		idx := i32((w >> ((u & 3) * 4)) & 0xf)
		return vram_at(tm.clut_x + idx, tm.clut_y)^
	} else when TP == 1 {
		w := vram[row + ((tm.tex_x + i32(u >> 1)) & (VRAM_W - 1))]
		idx := i32((w >> ((u & 1) * 8)) & 0xff)
		return vram_at(tm.clut_x + idx, tm.clut_y)^
	} else {
		return vram[row + ((tm.tex_x + i32(u)) & (VRAM_W - 1))]
	}
}

@(private)
map_texel_row :: #force_inline proc(tm: ^Texel_Map, row: i32, u: u32) -> u16 {
	switch tm.tp {
	case 0:
		return tp_texel(tm, 0, row, u)
	case 1:
		return tp_texel(tm, 1, row, u)
	case:
		return tp_texel(tm, 2, row, u)
	}
}

// The four texels a smoothed pixel mixes (Smooth's columns u0, u1 in rows
// v0, v1, in that order) of a texture of depth TP. Each coordinate goes
// through the window on its own: next to the window's edge u1 need not
// follow u0.
@(private)
tp_texel_quad :: #force_inline proc(tm: ^Texel_Map, $TP: u32, sm: ^Smooth) -> [4]u16 {
	u0, u1 := u32(sm.u0) & tm.and_u | tm.or_u, u32(sm.u1) & tm.and_u | tm.or_u
	r0 := vram_row(tm.tex_y + i32(u32(sm.v0) & tm.and_v | tm.or_v))
	r1 := vram_row(tm.tex_y + i32(u32(sm.v1) & tm.and_v | tm.or_v))
	return {tp_texel(tm, TP, r0, u0), tp_texel(tm, TP, r0, u1), tp_texel(tm, TP, r1, u0), tp_texel(tm, TP, r1, u1)}
}

// The texel at u_in, v_in of the texture tm maps.
@(private)
map_texel :: #force_inline proc(tm: ^Texel_Map, u_in, v_in: i32) -> u16 {
	u := u32(u_in) & tm.and_u | tm.or_u
	v := u32(v_in) & tm.and_v | tm.or_v
	return map_texel_row(tm, vram_row(tm.tex_y + i32(v)), u)
}

texel :: #force_inline proc(st: ^Draw_State, m: ^Prim_Mode, u_in, v_in: i32) -> u16 {
	tm := texel_map(st, m)
	return map_texel(&tm, u_in, v_in)
}

// A smoothed pixel's texels: columns u0, u1 and rows v0, v1 around it, and
// its place between them in 256ths (fu, fv).
@(private)
Smooth :: struct {
	u0, u1, v0, v1, fu, fv: i32,
}

// An attribute stepped as attr_start rounds it (nearest texel) split for
// smoothing: the texel at or before the exact value, the one after, both
// kept within lo ..= hi, and the exact value's place between them in 256ths.
@(private)
smooth_split :: #force_inline proc(s: Attr_Step, area: i64, lo, hi: i32) -> (i0, i1, f: i32) {
	// s.q + s.r / area - 1/2 is the exact value.
	q, n := s.q, 2 * s.r - area
	if n < 0 {
		q -= 1
		n += 2 * area
	}
	return clamp(i32(q), lo, hi), clamp(i32(q) + 1, lo, hi), i32(n * 128 / area)
}

// Perspective texture mapping (not a PS1 feature) in whole numbers, worked
// out the same way by both renderers (shaders/hi_draw.glsl, persp_coord): a
// corner's weight w is its nearness to the lens against the nearest
// corner's, in PERSP_ONEths, and a pixel's coordinate is
// sum(a t w) / sum(a w) over its edge weights a, shifted right by shift
// so the sums stay well within an i64.
@(private)
Persp :: struct {
	w:     [3]i64,
	shift: u32,
}
@(private)
PERSP_ONE :: 1 << 15
@(private)
PERSP_AREA_BITS :: 29

@(private)
persp_setup :: proc(v0, v1, v2: Vertex, area: i64) -> Persp {
	near := f64(min(v0.z, v1.z, v2.z))
	w :: #force_inline proc(near: f64, z: f32) -> i64 {return max(i64(near * PERSP_ONE / f64(z) + 0.5), 1)}
	bits := 64 - i32(intrinsics.count_leading_zeros(area))
	return {{w(near, v0.z), w(near, v1.z), w(near, v2.z)}, u32(max(0, bits - PERSP_AREA_BITS))}
}

// A coordinate n / d in 256ths, rounded down; d is sum(a w) and n
// sum(a t w), with t below 256, so in range |n| < 2^54 and d < 2^46.
@(private)
persp_coord :: #force_inline proc(num, d: i64) -> i32 {
	if d <= 0 {
		return 0
	}
	n := num * 256
	if n >= d << 17 {
		return 1 << 17
	}
	if n < -(d << 16) {
		return -(1 << 16)
	}
	q := n / d
	if n % d < 0 {
		q -= 1
	}
	return i32(q)
}

// sum(a u w), sum(a v w) and sum(a w) for edge weights a0, a1, a2.
@(private)
persp_sums :: #force_inline proc(a0, a1, a2: i64, v0, v1, v2: Vertex, p: Persp) -> (u, v, d: i64) {
	q0, q1, q2 := (a0 >> p.shift) * p.w[0], (a1 >> p.shift) * p.w[1], (a2 >> p.shift) * p.w[2]
	return q0 * i64(v0.u) + q1 * i64(v1.u) + q2 * i64(v2.u), q0 * i64(v0.v) + q1 * i64(v1.v) + q2 * i64(v2.v), q0 + q1 + q2
}

// VRAM pixels a texel of polygon vs spans, in 256ths: the square root of
// its screen area over its texture area, at least one (a texture shrunk
// gets the plain mix), at most SHARP_MAX.
@(private)
polygon_sharp :: proc(vs: []Vertex) -> i32 {
	tri :: proc(a, b, c: [2]i64) -> i64 {return abs((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x))}
	xy, uv: [4][2]i64
	for v, k in vs {
		xy[k], uv[k] = {i64(v.x), i64(v.y)}, {i64(v.u), i64(v.v)}
	}
	screen, texture := tri(xy[0], xy[1], xy[2]), tri(uv[0], uv[1], uv[2])
	if len(vs) == 4 {
		screen += tri(xy[1], xy[2], xy[3])
		texture += tri(uv[1], uv[2], uv[3])
	}
	if screen * 256 * 256 >= texture * SHARP_MAX * SHARP_MAX {
		return SHARP_MAX
	}
	return max(256, i32(math.sqrt(f64(screen * 256 * 256) / f64(texture))))
}

// A mix weight f (256ths, smooth_split) steepened by sharpness k (hi-res
// pixels a texel spans, in 256ths): the blend between two texels takes one
// pixel instead of the texel's width.
@(private)
sharp_weight :: #force_inline proc(f, k: i32) -> i32 {
	return clamp(((f - 128) * k >> 8) + 128, 0, 256)
}

// Hi-res pixel c at view depth z mixed toward f's colour (Fog).
@(private)
fog_mix :: #force_inline proc(c: u32, z: f32, f: ^Fog) -> u32 {
	w := i32(clamp((z - f.near) * f.inv, 0, 1) * f32(f.most))
	if w <= 0 {
		return c
	}
	out := c & HI_MASK
	for sh in u32(0) ..< 3 {
		a, b := i32(c >> (8 * sh) & 255), i32(f.color >> (8 * sh) & 255)
		out |= u32((a * (256 - w) + b * w + 128) >> 8) << (8 * sh)
	}
	return out
}

// smooth_split for a coordinate t in 256ths (persp_coord).
@(private)
smooth_split_p :: #force_inline proc(t, lo, hi: i32) -> (i0, i1, f: i32) {
	q := t >> 8
	return clamp(q, lo, hi), clamp(q + 1, lo, hi), t & 255
}

// The four texels sm names in the texture tm maps, mixed by sm's weights, as
// a hi-res target pixel (8 bits a channel). A clear texel (0) takes the
// nearest texel's colour, so the sprite's edge stays where the nearest texel
// puts it; the mask bit is the nearest texel's.
@(private)
smooth_texel :: proc(tm: ^Texel_Map, sm: ^Smooth, near: u16) -> u32 #no_bounds_check {
	q: [4]u16
	switch tm.tp {
	case 0:
		q = tp_texel_quad(tm, 0, sm)
	case 1:
		q = tp_texel_quad(tm, 1, sm)
	case:
		q = tp_texel_quad(tm, 2, sm)
	}
	for &t in q {
		if t == 0 {
			t = near
		}
	}
	out := u32(near & 0x8000) << 16
	for i in u32(0) ..< 3 {
		c: [4]i32
		for t, j in q {
			c[j] = i32(t >> (5 * i) & 31) << 3
		}
		top := c[0] * (256 - sm.fu) + c[1] * sm.fu
		bottom := c[2] * (256 - sm.fu) + c[3] * sm.fu
		out |= u32((top * (256 - sm.fv) + bottom * sm.fv + 32768) >> 16) << (16 - 8 * i)
	}
	return out
}

@(private)
blend :: proc {
	blend5,
	blend8,
}

@(private)
blend5 :: proc(abr: u32, back, front: u16) -> u16 #no_bounds_check {
	br, bg, bb := i32(back & 31), i32((back >> 5) & 31), i32((back >> 10) & 31)
	fr, fg, fb := i32(front & 31), i32((front >> 5) & 31), i32((front >> 10) & 31)
	r, g, b: i32
	switch abr {
	case 0:
		r, g, b = (br + fr) >> 1, (bg + fg) >> 1, (bb + fb) >> 1
	case 1:
		r, g, b = br + fr, bg + fg, bb + fb
	case 2:
		r, g, b = br - fr, bg - fg, bb - fb
	case:
		r, g, b = br + (fr >> 2), bg + (fg >> 2), bb + (fb >> 2)
	}
	r = clamp(r, 0, 31)
	g = clamp(g, 0, 31)
	b = clamp(b, 0, 31)
	return u16(r) | u16(g) << 5 | u16(b) << 10 | (front & 0x8000)
}

// blend5 at 8 bits a channel (hi-res target pixels).
@(private)
blend8 :: proc(abr: u32, back, front: u32) -> u32 #no_bounds_check {
	out := front & HI_MASK
	for shift in ([3]u32{0, 8, 16}) {
		b, f := i32((back >> shift) & 255), i32((front >> shift) & 255)
		v: i32
		switch abr {
		case 0:
			v = (b + f) >> 1
		case 1:
			v = b + f
		case 2:
			v = b - f
		case:
			v = b + (f >> 2)
		}
		out |= u32(clamp(v, 0, 255)) << shift
	}
	return out
}

// Lay each target's ghost layer over it and clear it.
gpu_ghost_flush :: proc() {
	// With VRAM's draws still running on the stream, its threads lay VRAM's
	// layer after them; the GPU target's only needs its queue submitted.
	// The Vulkan target's flush is queued after its draws: only VRAM's are
	// drawn first.
	streamed := stream_live()
	if !streamed {
		sync_cause = .Ghost
		if gpu_vk.on {
			raster_native_run()
		} else {
			raster_sync()
		}
		sync_cause = .Other
	}
	for &t in drawn_targets() {
		g := &t.ghost
		if t.vk {
			queue_ghost_flush(&t)
			continue
		} else if streamed && t.scale == 1 {
			stream_ghost_flush(&t)
			continue
		} else if t.scale > 1 {
			k := t.scale
			hi_touch(floor_div(g.lo.x, k), floor_div(g.lo.y, k), floor_div(g.hi.x - 1, k) - floor_div(g.lo.x, k) + 1, floor_div(g.hi.y - 1, k) - floor_div(g.lo.y, k) + 1)
			raster_parallel(proc(band, bands: i32, data: rawptr) {
					t := (^Target)(data)
					y0, y1 := band_run(t.ghost.lo.y, t.ghost.hi.y, band, bands)
					ghost_rows(u32, t, y0, y1, t.ghost.lo.x, t.ghost.hi.x)
				}, &t)
		} else {
			ghost_rows(u16, &t, g.lo.y, g.hi.y, g.lo.x, g.hi.x)
		}
		g.lo, g.hi = {t.w, t.h}, {0, 0}
	}
}

// Lay target t's ghost layer over it in rows y0 ..< y1, columns x0 ..< x1.
@(private)
ghost_rows :: proc($P: typeid, t: ^Target, y0, y1, x0, x1: i32) #no_bounds_check {
	g := &t.ghost
	pix, gp := target_pix(t, P), ghost_pix(g, P)
	M := pixel_kept(P)
	for y in y0 ..< y1 {
		for x in x0 ..< x1 {
			i := y * t.w + x
			if a := g.alpha[i]; a != 0 {
				pix[i] = fade_mix(pix[i], gp[i], f32(a) / 255) &~ M | pix[i] & M
				g.alpha[i] = 0
			}
		}
	}
}

// Lay the rows pass ra owns of its target's ghost layer over it, in the box
// lo ..< hi joined with the ghosts ra drew, and clear them (a stream job).
@(private)
ghost_band :: proc($P: typeid, ra: ^Raster, lo, hi: [2]i32) {
	x0, y0 := min(lo.x, ra.lo.x), min(lo.y, ra.lo.y)
	x1, y1 := max(hi.x, ra.hi.x), max(hi.y, ra.hi.y)
	for y in y0 ..< y1 {
		if raster_mine(ra, y) {
			ghost_rows(P, ra.t, y, y + 1, x0, x1)
		}
	}
	ra.lo, ra.hi = {ra.t.w, ra.t.h}, {0, 0}
}

// Draw triangles too big for the PS1 GPU (1024 wide or 512 tall), which it
// leaves out, when their corners' depths are known and in front of the lens;
// set during an ordering-table walk with see_through. Under a close camera,
// floor polygons running under the lens have corners projected far off screen,
// and leaving them out leaves holes.
gpu_big_triangles: bool

// `front` over `back` at opacity a (0..1); the mask bit is front's.
@(private)
fade_mix :: proc {
	fade_mix5,
	fade_mix8,
}

@(private)
fade_mix5 :: proc(back, front: u16, a: f32) -> u16 {
	out := front & 0x8000
	for shift in ([3]u16{0, 5, 10}) {
		b, f := f32((back >> shift) & 31), f32((front >> shift) & 31)
		out |= u16(b + (f - b) * a + 0.5) << shift
	}
	return out
}

// fade_mix5 at 8 bits a channel (hi-res target pixels).
@(private)
fade_mix8 :: proc(back, front: u32, a: f32) -> u32 {
	out := front & HI_MASK
	for shift in ([3]u32{0, 8, 16}) {
		b, f := f32((back >> shift) & 255), f32((front >> shift) & 255)
		out |= u32(b + (f - b) * a + 0.5) << shift
	}
	return out
}

// Offsets the GPU adds to 8-bit colors before cutting them to 5 bits, by
// screen position (y & 3, x & 3).
@(private)
DITHER := [4][4]i32{{-4, 0, -3, 1}, {2, -2, 3, -1}, {-3, 1, -4, 0}, {3, -1, 2, -2}}

// An 8-bit color channel plus dither offset d, cut to 5 bits.
@(private)
to5 :: #force_inline proc(c, d: i32) -> u16 {
	return u16(clamp(c + d, 0, 255) >> 3)
}

// An 8-bit color channel, kept at 8 bits (hi-res target pixels).
@(private)
to8 :: #force_inline proc(c: i32) -> u32 {
	return u32(clamp(c, 0, 255))
}

// What a primitive's pixels do, made constant in plot and the loops calling
// it (Plot_Flags) so each pixel tests none of it.
@(private)
Plot_Flag :: enum u8 {
	// Draw state and mode read per pixel, the other flags unused: a
	// primitive that checks or leaves the mask bit, or a raw texture one.
	Generic,
	Textured,
	Gouraud,
	Semi,
}

@(private)
Plot_Flags :: bit_set[Plot_Flag; u8]

// The Plot_Flags a primitive of mode m drawn under st is plotted with. The
// specialized set assumes the mask bit is set, not checked, and the texture
// not raw, as games draw nearly every primitive; anything else is Generic,
// correct but unspecialized.
@(private)
plot_flags :: #force_inline proc(m: ^Prim_Mode, st: ^Draw_State) -> Plot_Flags {
	if m.raw || st.check_mask || !st.set_mask {
		return {.Generic}
	}
	f: Plot_Flags
	if m.textured {f += {.Textured}}
	if m.gouraud {f += {.Gouraud}}
	if m.semi {f += {.Semi}}
	return f
}

// Shade and write one pixel of the pass's target at its x, y. r,g,b are 8-bit
// vertex colors; z is the view depth (0 unknown), which fades the pixel by
// see_alpha, as a pixel of a face covering the focus as m.cover says. P is the
// target's pixel type (target_pix). u, v is the nearest texel; sm, when not
// nil, the texels a smoothed pixel mixes (hi-res target only). F says what
// of m and the draw state the pixel reads (Plot_Flags).
@(private)
plot :: #force_inline proc($P: typeid, $F: Plot_Flags, ra: ^Raster, m: ^Prim_Mode, x, y: i32, r, g, b: i32, u, v: i32, z: f32, sm: ^Smooth = nil) #no_bounds_check {
	t, e := ra.t, ra.e
	vx, vy := wrap(x, t.w), wrap(y, t.h)
	i := vy * t.w + vx
	M := pixel_mask(P)
	dst := &target_pix(t, P)[i]
	GENERIC :: .Generic in F
	textured := m.textured when GENERIC else .Textured in F
	raw := m.raw when GENERIC else false
	when GENERIC {
		if e.st.check_mask && dst^ & M != 0 {
			return
		}
	}
	// Where the pixel samples the scene, as packets hold positions.
	px := f32(x) * t.unit - f32(e.st.off_x)
	py := f32(y) * t.unit - f32(e.st.off_y)
	if e.portal != nil && !mask_lets(e.portal, px + 0.5 * t.unit, py + 0.5 * t.unit) {
		return
	}
	// The depth the depth buffer tests (depth_buffer.odin), 0 for none.
	when P == u32 {
		zd: f32
		if m.z_mode != .Off && e.z_key != 0 && t.zbuf != nil {
			zd = m.z_plane == {} ? z : z_on_plane(m.z_plane, py)
			if m.decal {
				zd = max(zd - Z_LIFT, 0.5 * zd)
			}
			if zd > 0 && !z_test(t, i, e.z_key, zd, m.z_plane != {}, m.world) {
				return
			}
		}
	}
	alpha := f32(1)
	if z > 0 && e.see_active {
		alpha = see_alpha(px, py, z, m.cover)
		if alpha <= 0 {
			return
		}
	}
	under := dst^
	ghost := i32(-1)
	if alpha < 1 && m.flat {
		under = ghost_settle(&t.ghost, i, under, z)
	} else if alpha < 1 && !e.see_direct {
		dst, ghost = ghost_pixel(ra, vx, vy, i, under, z)
		if ghost < 0 {
			return
		}
	}
	c: P
	semi := m.semi when GENERIC else .Semi in F
	tx: u16
	// A Generic primitive may come from a caller that set no map (draw_line,
	// plot_block).
	tm := texel_map(&e.st, m) when GENERIC else ra.tm
	if textured {
		tx = map_texel(&tm, u, v)
		if tx == 0 {
			return
		}
		semi = semi && tx & 0x8000 != 0
	}
	when P == u32 {
		if textured {
			// Only see-through texels are smoothed, unless smooth_all: a
			// sprite's solid ones stay sharp.
			t8: u32
			if sm != nil && (semi || m.smooth_all) {
				w := sm^
				if m.sharp > 0 {
					k := m.sharp * t.scale
					w.fu, w.fv = sharp_weight(w.fu, k), sharp_weight(w.fv, k)
				}
				t8 = smooth_texel(&tm, &w, tx)
			} else {
				t8 = hi_pixel(tx)
			}
			if semi && m.flat && e.st.abr == 1 {
				t8 = glow_floor(t8)
			}
			if raw {
				c = t8
			} else {
				// Texel (8 bits) times color (0x80 = 1.0), kept at 8 bits.
				cr := to8(i32(t8 >> 16 & 255) * r >> 7)
				cg := to8(i32(t8 >> 8 & 255) * g >> 7)
				cb := to8(i32(t8 & 255) * b >> 7)
				c = cr << 16 | cg << 8 | cb | t8 & HI_MASK
			}
		} else {
			c = to8(r) << 16 | to8(g) << 8 | to8(b)
		}
		if e.fog.on && z > 0 && !semi {
			c = fog_mix(c, z, &e.fog)
		}
	} else {
		d := m.dither ? DITHER[y & 3][x & 3] : 0
		if raw {
			c = tx
		} else if textured {
			// Texel (5 bits) times color (0x80 = 1.0), at 8-bit precision.
			cr := to5(i32(tx & 31) * r >> 4, d)
			cg := to5(i32((tx >> 5) & 31) * g >> 4, d)
			cb := to5(i32((tx >> 10) & 31) * b >> 4, d)
			c = cr | cg << 5 | cb << 10 | (tx & 0x8000)
		} else {
			c = to5(r, d) | to5(g, d) << 5 | to5(b, d) << 10
		}
	}
	// A pixel without depth (character sprites, shadows) drawn after a
	// ghost stands before it, the ordering table says: the ghost is laid
	// down under it now rather than over it at the flush.
	if z <= 0 && e.see_active && !e.see_direct {
		dst^ = ghost_settle(&t.ghost, i, dst^, 0)
	}
	if semi {
		c = blend(e.st.abr, dst^, c)
		when P == u32 {
			if m.glow && e.st.abr == 1 {
				c |= HI_GLOW
				bloom_mark(t, vx, vy)
			}
		}
	}
	if e.st.set_mask when GENERIC else true {
		c |= M
	}
	switch {
	case ghost >= 0:
		t.ghost.alpha[ghost] = u8(max(1, alpha * 255))
		t.ghost.z[ghost] = z
	case alpha < 1:
		c = fade_mix(under, c, alpha)
	case z > 0 && e.see_active:
		ghost_take(&t.ghost, i, z)
	}
	if e.depth_on && ghost < 0 {
		pixel_door_put(t, i, m.door)
	}
	when P == u32 {
		if ghost < 0 {
			c = c &~ HI_DEPTH | (semi ? dst^ & HI_DEPTH : depth_bits(z))
		}
		if zd > 0 && m.z_mode == .Write && ghost < 0 && alpha >= 1 && !semi {
			z_write(t, i, e.z_key, zd)
		}
	}
	dst^ = c
}

// The pass's ghost layer pixel vx, vy (index i) and its index for a
// ghost at depth z, starting from the target pixel `under` when nothing was
// drawn there yet; index -1 when a nearer ghost holds it.
@(private)
ghost_pixel :: proc(ra: ^Raster, vx, vy, i: i32, under: $P, z: f32) -> (^P, i32) #no_bounds_check {
	g := &ra.t.ghost
	gp := ghost_pix(g, P)
	if g.alpha[i] == 0 {
		gp[i] = under
		ra.lo = {min(ra.lo.x, vx), min(ra.lo.y, vy)}
		ra.hi = {max(ra.hi.x, vx + 1), max(ra.hi.y, vy + 1)}
	} else if z > g.z[i] {
		return nil, -1
	}
	return &gp[i], i
}

// The target pixel `under` at index i with any ghost behind depth z laid
// over it, that ghost spent: a faded pixel at z then blends over both.
@(private)
ghost_settle :: proc(g: ^Ghost_Layer, i: i32, under: $P, z: f32) -> P #no_bounds_check {
	if g.alpha[i] == 0 || g.z[i] <= z {
		return under
	}
	a := f32(g.alpha[i]) / 255
	g.alpha[i] = 0
	M := pixel_kept(P)
	return fade_mix(under, ghost_pix(g, P)[i], a) &~ M | under & M
}

// A solid pixel at depth z drawn at index i hides any ghost behind it there.
@(private)
ghost_take :: #force_inline proc(g: ^Ghost_Layer, i: i32, z: f32) #no_bounds_check {
	if g.alpha[i] != 0 && g.z[i] > z {
		g.alpha[i] = 0
	}
}

// Edge weight of the point px, py (sixteenths of a pixel) against a, b.
@(private)
edge :: #force_inline proc(a, b: Vertex, px, py: i32) -> i64 {
	return i64(b.sx - a.sx) * i64(py - a.sy) - i64(b.sy - a.sy) * i64(px - a.sx)
}

// Top-left fill convention: an edge owns its pixels when it is a top edge or a
// left edge.
@(private)
owns_edge :: #force_inline proc(a, b: Vertex) -> bool {
	dy := b.sy - a.sy
	dx := b.sx - a.sx
	return dy < 0 || (dy == 0 && dx > 0)
}

// A vertex attribute along a row of a triangle. At barycentric weights
// w0..w2 (summing to area) the attribute is (w0*a0 + w1*a1 + w2*a2 + area/2)
// / area: the GPU steps attributes in fixed point from a half-unit bias, so a
// value lands on the nearest whole step; truncating instead reads one texel
// short along tile seams (black lines in battle backgrounds). The numerator
// grows by a constant per pixel, so the quotient is stepped with its
// remainder instead of divided at every pixel.
@(private)
Attr_Step :: struct {
	q, r:   i64,
	dq, dr: i64,
}

// An attribute's step per pixel, numerator dn over area, as a whole part q
// and a remainder r in 0 ..< area: worked out once per triangle (tri_setup)
// rather than on every row.
@(private)
Attr_Rate :: struct {
	q, r: i64,
}

@(private)
attr_rate :: #force_inline proc(d0, d1, d2: i64, a0, a1, a2: i32, area: i64) -> Attr_Rate {
	dn := d0 * i64(a0) + d1 * i64(a1) + d2 * i64(a2)
	s := Attr_Rate{dn / area, dn % area}
	if s.r < 0 {
		s.q -= 1
		s.r += area
	}
	return s
}

// Start an attribute at numerator n (weights w0..w2 of the first pixel) with
// step d per pixel. Weights may be a little negative just outside an edge (a
// finer target's sample point, draw_triangle).
@(private)
attr_start :: #force_inline proc(w0, w1, w2: i64, a0, a1, a2: i32, d: Attr_Rate, area: i64) -> Attr_Step {
	n := w0 * i64(a0) + w1 * i64(a1) + w2 * i64(a2) + area / 2
	s := Attr_Step{n / area, n % area, d.q, d.r}
	if s.r < 0 {
		s.q -= 1
		s.r += area
	}
	return s
}

@(private)
attr_next :: #force_inline proc(s: ^Attr_Step, area: i64) {
	s.q += s.dq
	s.r += s.dr
	if s.r >= area {
		s.q += 1
		s.r -= area
	}
}

// A triangle set up for drawing into a target: corners wound one way, its
// pixel box there (draw area applied), edge biases and weight steps per
// pixel, attribute steps, and the texels it may read (texels_read).
@(private)
Tri :: struct {
	v0, v1, v2:                 Vertex,
	area:                       i64,
	min_x, max_x, min_y, max_y: i32,
	b0, b1, b2:                 i64,
	d0, d1, d2:                 i64,
	dr, dg, db, du, dv:         Attr_Rate,
	ao0, ao1, ao2:              i64,
	u_lo, u_hi, v_lo, v_hi:     i32,
	persp:                      bool,
	pw:                         Persp,
	// Corners taken this many times finer for the weights (scale_fine).
	fine:                       i32,
	read:                       Texels_Read,
}

// Set up triangle va, vb, vc for target t under draw state st into tri,
// in place (a returned Tri is zeroed and copied on every triangle); false
// when it draws nothing, leaving tri part written.
@(private)
tri_setup :: proc(tri: ^Tri, t: ^Target, st: ^Draw_State, m: ^Prim_Mode, va, vb, vc: Vertex) -> bool #no_bounds_check {
	v0, v1, v2 := va, vb, vc
	area := edge(v0, v1, v2.sx, v2.sy)
	if area == 0 {
		return false
	}
	if area < 0 {
		v1, v2 = v2, v1
		area = -area
	}
	// Target pixels sit on whole steps of `step` sixteenths of a VRAM pixel
	// (with corners taken `fine` times finer, scale_fine): the box's first
	// and last.
	k := t.scale
	fine := scale_fine(k)
	step := i32(gte.SUB_PIXEL) * fine / k
	first :: #force_inline proc(s: i32, k: i32) -> i32 {return ceil_div(s * k, gte.SUB_PIXEL)}
	last :: #force_inline proc(s: i32, k: i32) -> i32 {return floor_div(s * k, gte.SUB_PIXEL)}
	tri.min_x = max(first(min(v0.sx, v1.sx, v2.sx), k), st.x1 * k)
	tri.max_x = min(last(max(v0.sx, v1.sx, v2.sx), k), st.x2 * k + k - 1)
	tri.min_y = max(first(min(v0.sy, v1.sy, v2.sy), k), st.y1 * k)
	tri.max_y = min(last(max(v0.sy, v1.sy, v2.sy), k), st.y2 * k + k - 1)
	if tri.min_x > tri.max_x || tri.min_y > tri.max_y {
		return false
	}
	// Only a polygon whose corners all lie in front of the lens may be big:
	// one reaching behind it (filed at depth 1) was projected to nonsense.
	big := (gpu_big_triangles || m.world) && m.depth && min(va.z, vb.z, vc.z) > 1
	if !big &&
	   (max(v0.x, v1.x, v2.x) - min(v0.x, v1.x, v2.x) >= 1024 ||
			   max(v0.y, v1.y, v2.y) - min(v0.y, v1.y, v2.y) >= 512) {
		return false
	}
	// The weights are those of the finer corners: area and steps fine^2
	// times the VRAM-scale ones.
	tri.v0, tri.v1, tri.v2, tri.area, tri.fine = v0, v1, v2, area * i64(fine * fine), fine
	// Bias excludes pixels on edges that are not top/left.
	tri.b0 = owns_edge(v1, v2) ? 0 : -1
	tri.b1 = owns_edge(v2, v0) ? 0 : -1
	tri.b2 = owns_edge(v0, v1) ? 0 : -1
	// Weight change per pixel to the right.
	d0 := -i64(v2.sy - v1.sy) * i64(fine * step)
	d1 := -i64(v0.sy - v2.sy) * i64(fine * step)
	d2 := -i64(v1.sy - v0.sy) * i64(fine * step)
	tri.d0, tri.d1, tri.d2 = d0, d1, d2
	tri.persp = m.persp && m.textured && min(v0.z, v1.z, v2.z) > 1
	if tri.persp {
		tri.pw = persp_setup(v0, v1, v2, tri.area)
	}
	tri_steps(tri, m, step)
	// A finer target samples between the VRAM pixels and so can reach
	// texels the GPU never reads, such as the column past a scaled sprite's
	// edge (lines around sprites). It keeps to the texels the triangle reads
	// in VRAM. A sprite whose corners carry its anchor's sub-pixel part
	// reaches such texels at the VRAM scale too.
	off_pixel := (v0.sx | v1.sx | v2.sx | v0.sy | v1.sy | v2.sy) & (gte.SUB_PIXEL - 1) != 0
	if (k > 1 || off_pixel) && m.textured {
		// At VRAM's scale: corners as they are, a weight step per VRAM pixel.
		tri.read = texels_read(
			{v0, v1, v2},
			area,
			{tri.b0, tri.b1, tri.b2},
			{-i64(v2.sy - v1.sy) * gte.SUB_PIXEL, -i64(v0.sy - v2.sy) * gte.SUB_PIXEL, -i64(v1.sy - v0.sy) * gte.SUB_PIXEL},
			{max(first(min(v0.sx, v1.sx, v2.sx), 1), st.x1), min(last(max(v0.sx, v1.sx, v2.sx), 1), st.x2)},
			{max(first(min(v0.sy, v1.sy, v2.sy), 1), st.y1), min(last(max(v0.sy, v1.sy, v2.sy), 1), st.y2)},
			tri.persp,
			tri.pw,
		)
		if !tri.persp {
			texels_cell(&tri.read, v0, v1, v2)
		}
	} else {
		tri.read = {}
	}
	return true
}

// A sprite the host camera scales lands its pieces' edges between
// VRAM pixels, where rounding reads the texel past a piece's cell: the row
// under the top half of a body, transparent, cuts a line through the legs.
// For a triangle mapped straight onto the screen (u along x, v along y), the
// end each coordinate runs out at the right or bottom edge, which the GPU
// never draws at its own scale, is kept out of read.
@(private)
texels_cell :: proc(read: ^Texels_Read, v0, v1, v2: Vertex) {
	if !read.ok {
		return
	}
	x1, y1 := i64(v1.sx - v0.sx), i64(v1.sy - v0.sy)
	x2, y2 := i64(v2.sx - v0.sx), i64(v2.sy - v0.sy)
	area := x1 * y2 - x2 * y1
	u1, u2 := i64(v1.u - v0.u), i64(v2.u - v0.u)
	t1, t2 := i64(v1.v - v0.v), i64(v2.v - v0.v)
	// Each coordinate's change across and down, times area.
	du_x, du_y := u1 * y2 - u2 * y1, u2 * x1 - u1 * x2
	dv_x, dv_y := t1 * y2 - t2 * y1, t2 * x1 - t1 * x2
	if area == 0 || du_y != 0 || dv_x != 0 || du_x == 0 || dv_y == 0 {
		return
	}
	cell_end :: proc(r: ^[2]i32, lo, hi: i32, up: bool) {
		if up && r.y >= hi && r.y > r.x {
			r.y = hi - 1
		} else if !up && r.x <= lo && r.x < r.y {
			r.x = lo + 1
		}
	}
	cell_end(&read.u, min(v0.u, v1.u, v2.u), max(v0.u, v1.u, v2.u), (du_x > 0) == (area > 0))
	cell_end(&read.tv, min(v0.v, v1.v, v2.v), max(v0.v, v1.v, v2.v), (dv_y > 0) == (area > 0))
}

// What only tri_rows needs of a set-up triangle (the host GPU works these
// out itself): attribute steps, the sample point move, and the u, v ranges.
@(private)
tri_steps :: proc(tri: ^Tri, m: ^Prim_Mode, step: i32) #no_bounds_check {
	v0, v1, v2, area := tri.v0, tri.v1, tri.v2, tri.area
	d0, d1, d2 := tri.d0, tri.d1, tri.d2
	// Attribute change per pixel to the right, for the attributes tri_rows
	// steps: shades when gouraud, u and v when textured without perspective.
	if m.gouraud {
		tri.dr = attr_rate(d0, d1, d2, v0.r, v1.r, v2.r, area)
		tri.dg = attr_rate(d0, d1, d2, v0.g, v1.g, v2.g, area)
		tri.db = attr_rate(d0, d1, d2, v0.b, v1.b, v2.b, area)
	}
	if m.textured && !tri.persp {
		tri.du = attr_rate(d0, d1, d2, v0.u, v1.u, v2.u, area)
		tri.dv = attr_rate(d0, d1, d2, v0.v, v1.v, v2.v, area)
	}
	// The GPU reads a VRAM pixel's attributes at its top-left corner, for
	// the whole pixel. A finer target pixel reads them at its middle moved
	// back by half a VRAM pixel, so the pixels inside one VRAM pixel read
	// around its corner: a sprite's last texel column then covers its last
	// VRAM pixel whichever way u runs, instead of half of them rounding onto
	// the texel past the edge (lines around sprites). ao* are the weights'
	// change for that move.
	o := i64(step / 2 - gte.SUB_PIXEL * tri.fine / 2) * i64(tri.fine)
	tri.ao0 = o * (i64(v2.sx - v1.sx) - i64(v2.sy - v1.sy))
	tri.ao1 = o * (i64(v0.sx - v2.sx) - i64(v0.sy - v2.sy))
	tri.ao2 = o * (i64(v1.sx - v0.sx) - i64(v1.sy - v0.sy))
	tri.u_lo, tri.u_hi = min(v0.u, v1.u, v2.u), max(v0.u, v1.u, v2.u)
	tri.v_lo, tri.v_hi = min(v0.v, v1.v, v2.v), max(v0.v, v1.v, v2.v)
}

// Draw the pass's rows of a set-up triangle.
@(private)
tri_rows :: proc($P: typeid, ra: ^Raster, m: ^Prim_Mode, tri: ^Tri) #no_bounds_check {
	v0, v1, v2, area := tri.v0, tri.v1, tri.v2, tri.area
	b0, b1, b2 := tri.b0, tri.b1, tri.b2
	d0, d1, d2 := tri.d0, tri.d1, tri.d2
	ao0, ao1, ao2 := tri.ao0, tri.ao1, tri.ao2
	min_x, max_x := tri.min_x, tri.max_x
	persp := tri.persp
	linear := m.textured && !persp
	f := plot_flags(m, &ra.e.st)
	ra.tm = texel_map(&ra.e.st, m)
	fine := tri.fine
	step := i32(gte.SUB_PIXEL) * fine / ra.t.scale
	// The finer corners the weights are taken from.
	f0, f1, f2 := v0, v1, v2
	if fine != 1 {
		f0.sx, f0.sy = v0.sx * fine, v0.sy * fine
		f1.sx, f1.sy = v1.sx * fine, v1.sy * fine
		f2.sx, f2.sy = v2.sx * fine, v2.sy * fine
	}
	for y := tri.min_y; y <= tri.max_y; y += 1 {
		if !raster_mine(ra, y) {
			continue
		}
		w0 := edge(f1, f2, min_x * step, y * step)
		w1 := edge(f2, f0, min_x * step, y * step)
		w2 := edge(f0, f1, min_x * step, y * step)
		// The row's covered span: a triangle covers one contiguous span per
		// row, pixels min_x + s0 ..= min_x + s1.
		s0, s1 := i64(0), i64(max_x - min_x)
		span_clip(w0 + b0, d0, &s0, &s1)
		span_clip(w1 + b1, d1, &s0, &s1)
		span_clip(w2 + b2, d2, &s0, &s1)
		if s0 > s1 {
			continue
		}
		sp := Tri_Span {
			x     = min_x + i32(s0),
			x_end = min_x + i32(s1),
			y     = y,
		}
		w0 += d0 * s0
		w1 += d1 * s0
		w2 += d2 * s0
		// 1 / depth runs straight across the screen.
		if m.depth {
			fa := f32(area)
			sp.iz = (f32(w0) / v0.z + f32(w1) / v1.z + f32(w2) / v2.z) / fa
			sp.diz = (f32(d0) / v0.z + f32(d1) / v1.z + f32(d2) / v2.z) / fa
		}
		sp.a0, sp.a1, sp.a2 = w0 + ao0, w1 + ao1, w2 + ao2
		// Perspective texture coordinates: sum(a t w) and sum(a w) run
		// straight across the screen (persp_coord); stepped when unshifted,
		// else worked out from the stepped weights.
		if persp {
			sp.pu, sp.pv, sp.pd = persp_sums(sp.a0, sp.a1, sp.a2, v0, v1, v2, tri.pw)
			sp.dpu, sp.dpv, sp.dpd = persp_sums(d0, d1, d2, v0, v1, v2, {tri.pw.w, 0})
		}
		// Only the attributes the pixels use are stepped (tri_setup).
		if m.gouraud {
			sp.r = attr_start(sp.a0, sp.a1, sp.a2, v0.r, v1.r, v2.r, tri.dr, area)
			sp.g = attr_start(sp.a0, sp.a1, sp.a2, v0.g, v1.g, v2.g, tri.dg, area)
			sp.b = attr_start(sp.a0, sp.a1, sp.a2, v0.b, v1.b, v2.b, tri.db, area)
		}
		if linear {
			sp.u = attr_start(sp.a0, sp.a1, sp.a2, v0.u, v1.u, v2.u, tri.du, area)
			sp.v = attr_start(sp.a0, sp.a1, sp.a2, v0.v, v1.v, v2.v, tri.dv, area)
		}
		tri_span_for(P, f, persp, ra, m, tri, sp)
	}
}

// tri_span made for flags f (plot_flags) and perspective (only textured
// triangles map with it).
@(private)
tri_span_for :: #force_inline proc($P: typeid, f: Plot_Flags, persp: bool, ra: ^Raster, m: ^Prim_Mode, tri: ^Tri, sp: Tri_Span) {
	switch f {
	case {}:
		tri_span(P, false, {}, ra, m, tri, sp)
	case {.Gouraud}:
		tri_span(P, false, {.Gouraud}, ra, m, tri, sp)
	case {.Semi}:
		tri_span(P, false, {.Semi}, ra, m, tri, sp)
	case {.Gouraud, .Semi}:
		tri_span(P, false, {.Gouraud, .Semi}, ra, m, tri, sp)
	case {.Textured}:
		if persp {
			tri_span(P, true, {.Textured}, ra, m, tri, sp)
		} else {
			tri_span(P, false, {.Textured}, ra, m, tri, sp)
		}
	case {.Textured, .Gouraud}:
		if persp {
			tri_span(P, true, {.Textured, .Gouraud}, ra, m, tri, sp)
		} else {
			tri_span(P, false, {.Textured, .Gouraud}, ra, m, tri, sp)
		}
	case {.Textured, .Semi}:
		if persp {
			tri_span(P, true, {.Textured, .Semi}, ra, m, tri, sp)
		} else {
			tri_span(P, false, {.Textured, .Semi}, ra, m, tri, sp)
		}
	case {.Textured, .Gouraud, .Semi}:
		if persp {
			tri_span(P, true, {.Textured, .Gouraud, .Semi}, ra, m, tri, sp)
		} else {
			tri_span(P, false, {.Textured, .Gouraud, .Semi}, ra, m, tri, sp)
		}
	case:
		if persp {
			tri_span(P, true, {.Generic}, ra, m, tri, sp)
		} else {
			tri_span(P, false, {.Generic}, ra, m, tri, sp)
		}
	}
}

// A row's pixels x ..= x_end of a set-up triangle and its stepped values at
// x, as tri_rows starts them: edge weights a0..a2 at the attributes' sample
// point, 1 / depth, the perspective sums and the attributes.
@(private)
Tri_Span :: struct {
	x, x_end, y:   i32,
	a0, a1, a2:    i64,
	iz, diz:       f32,
	pu, pv, pd:    i64,
	dpu, dpv, dpd: i64,
	r, g, b, u, v: Attr_Step,
}

// Draw a row of a set-up triangle (with perspective: PERSP, tri.persp) with
// plot flags F. Apart from tri_rows, and made for each PERSP and F, so the
// pixel loop keeps its values in registers rather than among the row
// setup's.
@(private)
tri_span :: proc($P: typeid, $PERSP: bool, $F: Plot_Flags, ra: ^Raster, m: ^Prim_Mode, tri: ^Tri, span: Tri_Span) #no_bounds_check {
	sp := span
	v0, area := tri.v0, tri.area
	when PERSP {
		v1, v2 := tri.v1, tri.v2
		d0, d1, d2 := tri.d0, tri.d1, tri.d2
	}
	u_lo, u_hi, v_lo, v_hi := tri.u_lo, tri.u_hi, tri.v_lo, tri.v_hi
	textured := m.textured when .Generic in F else .Textured in F
	gouraud := m.gouraud when .Generic in F else .Gouraud in F
	linear := textured && !PERSP
	read := tri.read
	smooth := P == u32 && m.smooth && textured
	// The texels smoothing may read: those the triangle reads in VRAM.
	su, sv := [2]i32{u_lo, u_hi}, [2]i32{v_lo, v_hi}
	if read.ok {
		su, sv = read.u, read.tv
	}
	for x := sp.x; x <= sp.x_end; x += 1 {
		z := sp.iz > 0 ? 1 / sp.iz : 0
		tu, tv := i32(sp.u.q), i32(sp.v.q)
		sm: Smooth
		smp: ^Smooth
		when PERSP {
			if tri.pw.shift > 0 {
				sp.pu, sp.pv, sp.pd = persp_sums(sp.a0, sp.a1, sp.a2, v0, v1, v2, tri.pw)
				sp.a0 += d0
				sp.a1 += d1
				sp.a2 += d2
			}
			pt := [2]i32{persp_coord(sp.pu, sp.pd), persp_coord(sp.pv, sp.pd)}
			// Nearest texel, kept within the corners' coordinates.
			tu = clamp((pt.x + 128) >> 8, u_lo, u_hi)
			tv = clamp((pt.y + 128) >> 8, v_lo, v_hi)
			if smooth {
				sm.u0, sm.u1, sm.fu = smooth_split_p(pt.x, su.x, su.y)
				sm.v0, sm.v1, sm.fv = smooth_split_p(pt.y, sv.x, sv.y)
				smp = &sm
			}
			sp.pu += sp.dpu
			sp.pv += sp.dpv
			sp.pd += sp.dpd
		} else {
			if smooth {
				sm.u0, sm.u1, sm.fu = smooth_split(sp.u, area, su.x, su.y)
				sm.v0, sm.v1, sm.fv = smooth_split(sp.v, area, sv.x, sv.y)
				smp = &sm
			}
		}
		if read.ok {
			tu = clamp(tu, read.u.x, read.u.y)
			tv = clamp(tv, read.tv.x, read.tv.y)
		}
		if gouraud {
			plot(P, F, ra, m, x, sp.y, i32(sp.r.q), i32(sp.g.q), i32(sp.b.q), tu, tv, z, smp)
		} else {
			plot(P, F, ra, m, x, sp.y, v0.r, v0.g, v0.b, tu, tv, z, smp)
		}
		sp.iz += sp.diz
		if gouraud {
			attr_next(&sp.r, area)
			attr_next(&sp.g, area)
			attr_next(&sp.b, area)
		}
		if linear {
			attr_next(&sp.u, area)
			attr_next(&sp.v, area)
		}
	}
}

// The least and most u, v a triangle reads in VRAM; ok false when it covers
// no VRAM pixel. u and v run straight along a row (u / depth and v / depth
// with perspective), so each row's ends read its least and most.
@(private)
Texels_Read :: struct {
	ok:    bool,
	u, tv: [2]i32,
}

// For draw_triangle: corners v, edge biases b and weight steps d per VRAM
// pixel, the VRAM pixel box xs, ys (inclusive). Four rows go through at once,
// one per f64 lane: every weight, product and quotient stays a whole number
// below 2^53, so the lanes work it out exactly as the integer rows would.
@(private)
texels_read :: proc(v: [3]Vertex, area: i64, b, d: [3]i64, xs, ys: [2]i32, persp: bool, pw: Persp) -> Texels_Read #no_bounds_check {
	F :: #simd[4]f64
	LANE :: F{0, 1, 2, 3}
	// a / d rounded down, for whole a and d > 0: the quotient's rounding
	// leaves it at most one off, which the remainder puts right.
	floor_div :: #force_inline proc(a: F, d: f64) -> F {
		q := simd.floor(a / F(d))
		r := a - q * F(d)
		q = simd.select(simd.lanes_lt(r, F(0)), q - 1, q)
		return simd.select(simd.lanes_ge(r, F(d)), q + 1, q)
	}
	// span_clip in lanes.
	clip :: #force_inline proc(wv: F, b, d: f64, s0, s1: ^F) {
		w := wv + F(b)
		neg := simd.lanes_lt(w, F(0))
		switch {
		case d > 0:
			s0^ = simd.max(s0^, simd.select(neg, floor_div(-w + F(d - 1), d), F(0)))
		case d < 0:
			s1^ = simd.select(neg, F(-1), simd.min(s1^, floor_div(w, -d)))
		case:
			s1^ = simd.select(neg, F(-1), s1^)
		}
	}
	// The texels read at weights w0, w1, w2, as draw_triangle reads them.
	// A nested proc does not take texels_read's #no_bounds_check; its only
	// indexing is the 0 ..< 4 loop over [4]f64 lanes.
	at :: #force_inline proc(v0, v1, v2: Vertex, area: i64, persp: bool, pw: Persp, w0, w1, w2: F) -> [2]F #no_bounds_check {
		if persp {
			a0, a1, a2 := transmute([4]f64)w0, transmute([4]f64)w1, transmute([4]f64)w2
			tu, tv: [4]f64
			for l in 0 ..< 4 {
				u, v, d := persp_sums(i64(a0[l]), i64(a1[l]), i64(a2[l]), v0, v1, v2, pw)
				tu[l] = f64(clamp((persp_coord(u, d) + 128) >> 8, min(v0.u, v1.u, v2.u), max(v0.u, v1.u, v2.u)))
				tv[l] = f64(clamp((persp_coord(v, d) + 128) >> 8, min(v0.v, v1.v, v2.v), max(v0.v, v1.v, v2.v)))
			}
			return {transmute(F)tu, transmute(F)tv}
		}
		// Covered weights are not negative, so the integer division's
		// rounding toward zero is rounding down.
		half, fa := f64(area / 2), f64(area)
		return {
			floor_div(w0 * F(f64(v0.u)) + w1 * F(f64(v1.u)) + w2 * F(f64(v2.u)) + F(half), fa),
			floor_div(w0 * F(f64(v0.v)) + w1 * F(f64(v1.v)) + w2 * F(f64(v2.v)) + F(half), fa),
		}
	}
	v0, v1, v2 := v[0], v[1], v[2]
	px, py := xs.x * gte.SUB_PIXEL, ys.x * gte.SUB_PIXEL
	// Each edge's weight at the box's first row and its change per row.
	e0, e1, e2 := f64(edge(v1, v2, px, py)), f64(edge(v2, v0, px, py)), f64(edge(v0, v1, px, py))
	r0, r1, r2 := f64((v2.sx - v1.sx) * gte.SUB_PIXEL), f64((v0.sx - v2.sx) * gte.SUB_PIXEL), f64((v1.sx - v0.sx) * gte.SUB_PIXEL)
	b0, b1, b2 := f64(b[0]), f64(b[1]), f64(b[2])
	d0, d1, d2 := f64(d[0]), f64(d[1]), f64(d[2])
	rows, cols := f64(ys.y - ys.x), f64(xs.y - xs.x)
	BIG :: 1e18
	lo_u, hi_u, lo_v, hi_v := F(BIG), F(-BIG), F(BIG), F(-BIG)
	ok := false
	for y := f64(0); y <= rows; y += 4 {
		row := LANE + F(y)
		w0 := F(e0) + row * F(r0)
		w1 := F(e1) + row * F(r1)
		w2 := F(e2) + row * F(r2)
		s0, s1 := F(0), F(cols)
		clip(w0, b0, d0, &s0, &s1)
		clip(w1, b1, d1, &s0, &s1)
		clip(w2, b2, d2, &s0, &s1)
		live := simd.lanes_le(s0, s1) & simd.lanes_le(row, F(rows))
		if simd.reduce_or(live) == 0 {
			continue
		}
		ok = true
		// The row's two ends.
		t := at(v0, v1, v2, area, persp, pw, w0 + F(d0) * s0, w1 + F(d1) * s0, w2 + F(d2) * s0)
		e := at(v0, v1, v2, area, persp, pw, w0 + F(d0) * s1, w1 + F(d1) * s1, w2 + F(d2) * s1)
		lo_u = simd.select(live, simd.min(lo_u, simd.min(t[0], e[0])), lo_u)
		hi_u = simd.select(live, simd.max(hi_u, simd.max(t[0], e[0])), hi_u)
		lo_v = simd.select(live, simd.min(lo_v, simd.min(t[1], e[1])), lo_v)
		hi_v = simd.select(live, simd.max(hi_v, simd.max(t[1], e[1])), hi_v)
	}
	if !ok {
		return {u = {max(i32), min(i32)}, tv = {max(i32), min(i32)}}
	}
	return {
		ok = true,
		u = {i32(simd.reduce_min(lo_u)), i32(simd.reduce_max(hi_u))},
		tv = {i32(simd.reduce_min(lo_v)), i32(simd.reduce_max(hi_v))},
	}
}

// Narrow the steps s0 ..= s1 along a row to those where an edge weight w
// (bias included) growing by d per step stays non-negative.
@(private)
span_clip :: #force_inline proc(w, d: i64, s0, s1: ^i64) {
	switch {
	case d > 0:
		if w < 0 {
			s0^ = max(s0^, (-w + d - 1) / d)
		}
	case d < 0:
		if w < 0 {
			s1^ = -1
		} else {
			s1^ = min(s1^, w / -d)
		}
	case w < 0:
		s1^ = -1
	}
}

@(private)
draw_rect :: proc($P: typeid, ra: ^Raster, m: ^Prim_Mode, x0, y0, w, h: i32, r, g, b: i32, u0, v0: i32) {
	ra.tm = texel_map(&ra.e.st, m)
	// A rectangle is one color: Gouraud makes no difference to it.
	switch plot_flags(m, &ra.e.st) - {.Gouraud} {
	case {}:
		rect_rows(P, {}, ra, m, x0, y0, w, h, r, g, b, u0, v0)
	case {.Semi}:
		rect_rows(P, {.Semi}, ra, m, x0, y0, w, h, r, g, b, u0, v0)
	case {.Textured}:
		rect_rows(P, {.Textured}, ra, m, x0, y0, w, h, r, g, b, u0, v0)
	case {.Textured, .Semi}:
		rect_rows(P, {.Textured, .Semi}, ra, m, x0, y0, w, h, r, g, b, u0, v0)
	case:
		rect_rows(P, {.Generic}, ra, m, x0, y0, w, h, r, g, b, u0, v0)
	}
}

// draw_rect's pass rows with plot flags F.
@(private)
rect_rows :: proc($P: typeid, $F: Plot_Flags, ra: ^Raster, m: ^Prim_Mode, x0, y0, w, h: i32, r, g, b: i32, u0, v0: i32) #no_bounds_check {
	st := &ra.e.st
	k := ra.t.scale
	xs := max(x0, st.x1) * k
	xe := ((min(x0 + w - 1, st.x2) + 1) * k) - 1
	ys := max(y0, st.y1) * k
	ye := ((min(y0 + h - 1, st.y2) + 1) * k) - 1
	du: i32 = st.flip_x ? -1 : 1
	dv: i32 = st.flip_y ? -1 : 1
	for y := ys; y <= ye; y += 1 {
		if !raster_mine(ra, y) {
			continue
		}
		// A loop of its own for each, the plain one reading no texel.
		v := v0 + (floor_div(y, k) - y0) * dv
		if m.textured when .Generic in F else .Textured in F {
			for x := xs; x <= xe; x += 1 {
				plot(P, F, ra, m, x, y, r, g, b, u0 + (floor_div(x, k) - x0) * du, v, 0)
			}
		} else {
			for x := xs; x <= xe; x += 1 {
				plot(P, F, ra, m, x, y, r, g, b, 0, 0, 0)
			}
		}
	}
}

// Plot VRAM pixel x, y as the block of target pixels covering it.
@(private)
plot_block :: proc($P: typeid, ra: ^Raster, m: ^Prim_Mode, x, y: i32, r, g, b: i32) {
	k := ra.t.scale
	n := k
	for dy in 0 ..< n {
		if !raster_mine(ra, y * k + dy) {
			continue
		}
		for dx in 0 ..< n {
			plot(P, {.Generic}, ra, m, x * k + dx, y * k + dy, r, g, b, 0, 0, 0)
		}
	}
}

@(private)
draw_line :: proc($P: typeid, ra: ^Raster, m: ^Prim_Mode, a, b: Vertex) {
	st := &ra.e.st
	dx := b.x - a.x
	dy := b.y - a.y
	if abs(dx) >= 1024 || abs(dy) >= 512 {
		return
	}
	steps := max(abs(dx), abs(dy))
	for i: i32 = 0; i <= steps; i += 1 {
		x, y := a.x, a.y
		r, g, bl := a.r, a.g, a.b
		if steps > 0 {
			x = a.x + dx * i / steps
			y = a.y + dy * i / steps
			if m.gouraud {
				r = a.r + (b.r - a.r) * i / steps
				g = a.g + (b.g - a.g) * i / steps
				bl = a.b + (b.b - a.b) * i / steps
			}
		}
		if x >= st.x1 && x <= st.x2 && y >= st.y1 && y <= st.y2 {
			plot_block(P, ra, m, x, y, r, g, bl)
		}
	}
}

// Colours for a black fill_rect in the hi-res target, one per target row
// from the fill's top (rows[:h * scale]); false keeps the fill black. VRAM
// stays black either way. For a sky the port paints behind the host
// camera's scene (backdrop.odin).
backdrop_hook: proc(x, y, w, h: i32, scale: i32, rows: []u32) -> bool

// A textured quad about to be drawn, with the texture page it reads: the
// port may point it at another patch of the same page (the battle arena's
// blank filler, port arena_ground.odin). Corners and mode may be changed;
// the page may not.
quad_patch_hook: proc(vs: []Vertex, m: ^Prim_Mode, page: [2]i32)

@(private)
backdrop_rows: [512 * RENDER_SCALE_MAX]u32

// Fill a VRAM rectangle, ignoring draw area, offset and mask (GP0 02 /
// ClearImage).
fill_rect :: proc(x, y, w, h: i32, c: u16) {
	// The Vulkan target's fill runs on the device (vk_fill), with no copy
	// of its planes back.
	on_device := vk_fills()
	if on_device {
		raster_flush()
	} else {
		raster_sync_area(x, y, w, h)
	}
	hi_cover(x, y, w, h)
	f := Fill{x = x, y = y, w = w, h = h, c = c}
	for &t in live_targets() {
		f.t = &t
		f.rows = nil
		if t.scale > 1 && c == 0 && backdrop_hook != nil && h <= 512 {
			rows := backdrop_rows[:h * t.scale]
			if backdrop_hook(x, y, w, h, t.scale, rows) {
				f.rows = rows
			}
		}
		if on_device && t.vk && vk_fill(x, y, w, h, hi_pixel(c), f.rows, depth_walk.on, depth_walk.now) {
			continue
		}
		if t.scale > 1 {
			raster_parallel(proc(band, bands: i32, data: rawptr) {
					f := (^Fill)(data)
					y0, y1 := band_run(0, f.h * f.t.scale, band, bands)
					fill_rows(u32, f, y0, y1)
				}, &f)
		} else {
			fill_rows(u16, &f, 0, h)
		}
	}
}

@(private)
Fill :: struct {
	t:          ^Target,
	x, y, w, h: i32,
	c:          u16,
	// The hi-res target's colour per row instead of c (backdrop_hook).
	rows:       []u32,
}

// Fill rows y0 ..< y1 (target pixels from the top) of f in its target.
@(private)
fill_rows :: proc($P: typeid, f: ^Fill, y0, y1: i32) #no_bounds_check {
	t := f.t
	when P == u32 {
		c := hi_pixel(f.c)
	} else {
		c := f.c
	}
	k := t.scale
	// A row wraps at the target's right edge at most once: the part from
	// x to the edge, then the rest from column 0.
	n := min(f.w * k, t.w)
	if n <= 0 {
		return
	}
	x0 := wrap(f.x * k, t.w)
	first := min(n, t.w - x0)
	doors := depth_walk.on
	for yy in y0 ..< y1 {
		row := wrap(f.y * k + yy, t.h) * t.w
		when P == u32 {
			if f.rows != nil {
				c = f.rows[yy]
			}
		}
		fill_run(t, row + x0, first, c, doors)
		fill_run(t, row, n - first, c, doors)
	}
}

// Set n pixels of t from index i to c, and with doors their door tags to
// clear.
@(private)
fill_run :: #force_inline proc(t: ^Target, i, n: i32, c: $P, doors: bool) #no_bounds_check {
	if n <= 0 {
		return
	}
	slice.fill(target_pix(t, P)[i:][:n], c)
	if doors {
		slice.fill(t.door[i:][:n], DOOR_CLEAR)
		slice.fill(t.walk[i:][:n], depth_walk.now)
	}
}

rgb24_to_15 :: #force_inline proc(c: u32) -> u16 {
	return u16((c >> 3) & 31) | u16((c >> 11) & 31) << 5 | u16((c >> 19) & 31) << 10
}

@(private)
read_vertex :: proc(words: []u32, i: ^int, color: u32, textured: bool, m: ^Prim_Mode, first: bool) -> Vertex {
	v: Vertex
	v.r = i32(color & 0xff)
	v.g = i32((color >> 8) & 0xff)
	v.b = i32((color >> 16) & 0xff)
	xy := words[i^]
	i^ += 1
	v.x = sx11(xy) + gpu.off_x
	v.y = sx11(xy >> 16) + gpu.off_y
	v.sx = v.x * gte.SUB_PIXEL
	v.sy = v.y * gte.SUB_PIXEL
	if textured {
		uv := words[i^]
		i^ += 1
		v.u = i32(uv & 0xff)
		v.v = i32((uv >> 8) & 0xff)
		// First vertex's UV word carries the CLUT; the second carries the
		// texture page (applied by the caller).
		if first {
			hi := uv >> 16
			m.clut_x = i32(hi & 0x3f) * 16
			m.clut_y = i32((hi >> 6) & 0x1ff)
		}
	}
	return v
}

// Number of words a GP0 command occupies, or 0 for polylines (variable).
cmd_len :: proc(op: u32) -> int {
	switch op >> 5 {
	case 1:
		verts := op & 0x08 != 0 ? 4 : 3
		per := op & 0x04 != 0 ? 2 : 1
		n := 1 + verts * per
		if op & 0x10 != 0 {
			n += verts - 1
		}
		return n
	case 2:
		if op & 0x08 != 0 {
			return 0
		}
		return op & 0x10 != 0 ? 4 : 3
	case 3:
		n := 2
		if op & 0x04 != 0 {
			n += 1
		}
		if op & 0x18 == 0 {
			n += 1
		}
		return n
	case 4:
		return 4
	case 5, 6:
		return 3
	}
	switch op {
	case 0x02:
		return 3
	}
	return 1
}

// Whether two triangles va vb vc and vb vc vd (a quad's halves) cover
// distinct pixels: the corners off the shared edge lie strictly on its two
// sides.
@(private)
quad_halves_apart :: proc(va, vb, vc, vd: Vertex) -> bool {
	s0 := edge(vb, vc, va.sx, va.sy)
	s3 := edge(vb, vc, vd.sx, vd.sy)
	return s0 > 0 && s3 < 0 || s0 < 0 && s3 > 0
}

// Whether the polygon round fan is convex, so that the triangles of a fan
// over it cover distinct pixels: going round, leaving out repeated corners,
// its edges all turn one way or run straight on, and their x and y
// directions each reverse at most twice. One folded back on itself, winding
// round twice, or with a corner rounded a sixteenth of a pixel inward is
// not.
@(private)
fan_convex :: proc(fan: []Vertex) -> bool {
	n := len(fan)
	turn: i64
	first, last: [2]i64
	// The first and latest nonzero direction along x and y.
	dir0, dir: [2]i64
	flips: [2]int
	// The edges, then the first again to close the turns.
	for i in 0 ..= n {
		e := first
		if i < n {
			a, b := fan[i], fan[(i + 1) % n]
			e = {i64(b.sx) - i64(a.sx), i64(b.sy) - i64(a.sy)}
		}
		if e == {} {
			continue
		}
		if last != {} {
			cross := last.x * e.y - last.y * e.x
			if cross == 0 && last.x * e.x + last.y * e.y < 0 {
				return false
			}
			if cross != 0 {
				if turn != 0 && (cross > 0) != (turn > 0) {
					return false
				}
				turn = cross
			}
		}
		if i == n {
			break
		}
		if first == {} {
			first = e
		}
		for k in 0 ..< 2 {
			if e[k] == 0 {
				continue
			}
			if dir[k] != 0 && (e[k] > 0) != (dir[k] > 0) {
				flips[k] += 1
			}
			if dir0[k] == 0 {
				dir0[k] = e[k]
			}
			dir[k] = e[k]
		}
		last = e
	}
	for k in 0 ..< 2 {
		if dir[k] != 0 && (dir[k] > 0) != (dir0[k] > 0) {
			flips[k] += 1
		}
	}
	return flips.x <= 2 && flips.y <= 2
}

// Widescreen: the window stretches the frame across a wider canvas, so in the
// hi-res target 2D primitives (screen-space: menus, text, windows, faces)
// are narrowed about the frame's centre by narrow_k to keep their shape.
// Primitives spanning (nearly) the whole width stay, as fades and backdrops
// should fill the wide picture, and so do those with the CLUT narrow_keep (a
// menu's backdrop pieces, packed as the packet's CLUT word). 1 = off. VRAM is
// never narrowed, so what the game reads back is the PS1's.

// Spans this wide (VRAM pixels) or more fill the screen and are not narrowed.
@(private = "file")
NARROW_FULL :: 316
// World polygons drawn in this ordering-table walk so far (see_begin
// zeroes it): a picture drawn before any (a field's sky) is the scene's
// backdrop.
@(private)
world_polys_walk := 0
// A backdrop rectangle (rect_backdrop) is at least this tall.
@(private = "file")
BACKDROP_TALL :: 120

// Debug: textured rectangles still to log (RECT_LOG=N), page, CLUT, texels
// and place, to find a picture-word for labels.tsv.
rect_log_left := 0

// Narrow polygons without depth as well, untextured (the battle HUD's bars)
// or drawn with an interface CLUT (VRAM rows NARROW_UI_CLUT_Y up to
// NARROW_SPRITE_CLUT_Y: the font's, the frames'), set by the port in
// battles. The characters' sprites (CLUT rows 496, 497) and the 16-bit
// screen copies of effects keep their places.
narrow_flat := false
@(private)
NARROW_UI_CLUT_Y :: 240
@(private)
NARROW_SPRITE_CLUT_Y :: 496

@(private = "file")
narrow_centre :: #force_inline proc() -> i32 {
	return (gpu.off_x + 160) * gte.SUB_PIXEL
}

@(private = "file")
narrow_wanted :: proc(m: ^Prim_Mode, x0, x1: i32) -> bool {
	if narrow_k == 1 || x1 - x0 >= NARROW_FULL {
		return false
	}
	if narrow_keep >= 0 && m.textured && m.clut_x == (narrow_keep & 0x3f) * 16 && m.clut_y == (narrow_keep >> 6) & 0x1ff {
		return false
	}
	return true
}

@(private = "file")
narrow_vertex :: #force_inline proc(v: Vertex) -> Vertex {
	v := v
	c := narrow_centre()
	v.sx = c + i32(f32(v.sx - c) * narrow_k)
	v.x = v.sx / gte.SUB_PIXEL
	return v
}

// Reduce flashes (accessibility, not a PS1 feature): a semi-transparent
// primitive over most of the drawing area (the game's screen flashes) is
// drawn at FLASH_KEEP of its colour.
reduce_flashes := false
@(private)
FLASH_KEEP :: 77 // 256ths
@(private)
FLASH_COVER :: 70 // percent of the drawing area

@(private)
flash_covers :: proc(x0, y0, x1, y1: i32) -> bool {
	aw, ah := gpu.x2 - gpu.x1 + 1, gpu.y2 - gpu.y1 + 1
	w := min(x1, gpu.x2 + 1) - max(x0, gpu.x1)
	h := min(y1, gpu.y2 + 1) - max(y0, gpu.y1)
	return aw > 0 && ah > 0 && w > 0 && h > 0 && i64(w) * i64(h) * 100 >= i64(aw) * i64(ah) * FLASH_COVER
}

@(private)
flash_dim :: #force_inline proc(r, g, b: ^i32) {
	r^, g^, b^ = r^ * FLASH_KEEP >> 8, g^ * FLASH_KEEP >> 8, b^ * FLASH_KEEP >> 8
}

@(private)
exec_polygon :: proc(words: []u32) {
	op := words[0] >> 24
	m := Prim_Mode {
		textured = op & 0x04 != 0,
		raw      = op & 0x01 != 0,
		semi     = op & 0x02 != 0,
		gouraud  = op & 0x10 != 0,
	}
	if !m.textured {
		m.raw = false
	}
	m.dither = gpu.dither && (m.gouraud || m.textured && !m.raw)
	verts := op & 0x08 != 0 ? 4 : 3
	vs: [4]Vertex
	i := 1
	color := words[0] & 0xffffff
	for k in 0 ..< verts {
		if k > 0 && m.gouraud {
			color = words[i] & 0xffffff
			i += 1
		}
		vs[k] = read_vertex(words, &i, color, m.textured, &m, k == 0)
		if m.textured && k == 1 {
			set_tpage(words[i - 1] >> 16)
		}
	}
	if reduce_flashes && m.semi {
		x0, y0, x1, y1 := vs[0].x, vs[0].y, vs[0].x, vs[0].y
		for v in vs[1:verts] {
			x0, y0, x1, y1 = min(x0, v.x), min(y0, v.y), max(x1, v.x), max(y1, v.y)
		}
		if flash_covers(x0, y0, x1, y1) {
			if m.raw {
				m.raw = false
				for &v in vs[:verts] {
					v.r, v.g, v.b = 0x80, 0x80, 0x80
				}
			}
			for &v in vs[:verts] {
				flash_dim(&v.r, &v.g, &v.b)
			}
		}
	}
	// The game says what the packet draws (scene_hooks prim_shape).
	shape: Prim_Shape
	if scene.prim_shape != nil {
		scene.prim_shape(&vs, &verts, &shape)
	}
	if quad_patch_hook != nil && m.textured && verts == 4 {
		quad_patch_hook(vs[:verts], &m, {gpu.tex_x, gpu.tex_y})
	}
	switch shape.kind {
	case .Drop:
		return
	case .World:
		m.world, m.decal = true, shape.decal
	case .Packet:
		depth_fill(vs[:verts])
	case .Screen, .Sprite:
	}
	{
		// Scenery has the GTE's depth; a sprite or a screen picture none.
		kind := Dump_Kind.Ui
		depth := false
		for v in vs[:verts] {
			depth ||= v.z > 0
		}
		switch {
		case m.semi && shape.kind != .Screen:
			kind = .Effect
		case shape.kind == .World || depth && shape.kind != .Sprite:
			kind = .Scenery
		case shape.kind == .Sprite || shape.kind == .Packet:
			kind = .Sprite
		}
		sprite_dump(vs[:verts], &m, kind)
	}
	if rect_log_left > 0 && m.textured && shape.kind != .World {
		rect_log_left -= 1
		u0, v0, u1, v1 := vs[0].u, vs[0].v, vs[0].u, vs[0].v
		x0, y0, x1, y1 := vs[0].x, vs[0].y, vs[0].x, vs[0].y
		for q in vs[1:verts] {
			u0, v0, u1, v1 = min(u0, q.u), min(v0, q.v), max(u1, q.u), max(v1, q.v)
			x0, y0, x1, y1 = min(x0, q.x), min(y0, q.y), max(x1, q.x), max(y1, q.y)
		}
		fmt.eprintln("POLY page", gpu.tex_x, gpu.tex_y, "tp", gpu.tp, "clut", m.clut_x, m.clut_y, "uv", u0, v0, "wh", u1 - u0, v1 - v0, "at", x0, y0, "size", x1 - x0, y1 - y0, "n", verts, "kind", shape.kind)
	}
	backdrop_add(vs[:verts], &m)
	if m.textured && m.raw {
		for &v in vs {
			v.r, v.g, v.b = 0x80, 0x80, 0x80
		}
	}
	if scene.prim_drop != nil && scene.prim_drop(vs[:verts], &m) {
		return
	}
	// Corners the GTE did not project (cut by the game) take the depth of
	// those it did.
	known, sum: f32
	for v in vs[:verts] {
		if v.z > 0 {
			known += 1
			sum += v.z
		}
	}
	// A character sprite: lit by the ground round it (ambient.odin).
	if light_sprites > 0 && m.textured && !m.semi && verts == 4 && (known == 0 && shape.kind == .Packet || shape.kind == .Sprite) {
		ambient_tint(vs[:verts], &m)
	}
	// Effects are drawn in 3D: menus, text and frames have no depth and
	// stay sharp.
	m.smooth = smooth_effects && m.textured && m.semi && known > 0
	if smooth_textures && m.textured && !m.smooth {
		m.sharp = polygon_sharp(vs[:verts])
	}
	m.glow = bloom_effects && m.textured && m.semi && known > 0
	// A sprite's corners take its anchor's sub-pixel part and where it
	// stands.
	flat, front := false, false
	clear: f32
	if shape.kind == .Sprite {
		for &v in vs[:verts] {
			v.sx += i32(shape.sub[0])
			v.sy += i32(shape.sub[1])
		}
		if see.z_key != 0 && shape.at.z > 0 {
			m.z_plane = z_sprite_plane(shape.at)
			m.z_mode = m.z_plane == {} ? .Off : .Write
		}
		if see.active && shape.z > 0 {
			for &v in vs[:verts] {
				v.z = shape.z
			}
			known, sum, flat = f32(verts), shape.z * f32(verts), true
			front, clear = shape.front, shape.clear
		}
	}
	// A sprite the scene gives no depth stands, for the lighting, at its
	// anchor's (light.odin sprite_depth).
	if known == 0 && shape.anchor.z > 0 && scene_3d && sprite_depth() {
		m.light_z = shape.anchor.z
	}
	// The ordering table's depths (light.odin ot_fit): polygons with depth
	// fit them; one without (a battle effect built on the CPU) takes the
	// depth of its bucket, for the lighting.
	ot_z: f32
	if point_lights > 0 && scene_light > 0 && scene_3d {
		if known == f32(verts) {
			ot_fit_add(sum / known)
		} else if known == 0 && shape.kind == .Packet {
			ot_z = ot_fit_depth()
			if m.light_z == 0 && sprite_depth() {
				m.light_z = ot_z
			}
		}
	}
	if m.sharp > 0 && known > 0 {
		m.smooth, m.smooth_all = true, true
	}
	if known > 0 {
		m.depth = true
		m.persp = known == f32(verts) && !flat
		if see.z_key != 0 && m.persp {
			m.z_mode = .Write
		}
		corners: [4][3]f32
		for &v, k in vs[:verts] {
			if v.z <= 0 {
				v.z = sum / known
			}
			corners[k] = {f32(v.x - gpu.off_x), f32(v.y - gpu.off_y), v.z}
		}
		// The game says how the polygon covers the focus, its door
		// back, and whether it is left out (scene_hooks prim_classify).
		if scene.prim_classify != nil && !scene.prim_classify(vs[:verts], corners[:verts], &m, flat, front, clear, known == f32(verts)) {
			return
		}
	}
	e := plot_env()
	narrow := false
	// In a battle: the HUD's bars (untextured), frames and font (interface
	// CLUTs) and portraits (16-bit, small; a 16-bit quad across most of the
	// screen is an effect's copy of the picture).
	battle_ui := false
	if narrow_flat && shape.kind == .Packet && known == 0 {
		bx0, bx1 := vs[0].x, vs[0].x
		for v in vs[1:verts] {
			bx0, bx1 = min(bx0, v.x), max(bx1, v.x)
		}
		battle_ui = !m.textured || gpu.tp < 2 && m.clut_y >= NARROW_UI_CLUT_Y && m.clut_y < NARROW_SPRITE_CLUT_Y || gpu.tp == 2 && bx1 - bx0 < 120
	}
	// A character sprite (as ambient_tint takes them) takes the rim light.
	m.rim = (sprite_rim > 0 || sprite_relief > 0 || point_lights > 0 && scene_light > 0) && scene_3d && m.textured && !m.semi && verts == 4 && (shape.kind == .Sprite || known == 0 && shape.kind == .Packet && !battle_ui)
	// A world sprite casts a ground shadow (light.odin), as one taking the
	// rim.
	shadow_on := sprite_shadows > 0 && scene_3d && m.textured && !m.semi && verts == 4 && (shape.kind == .Sprite || known == 0 && shape.kind == .Packet && !battle_ui)
	sm: Prim_Mode
	if shadow_on {
		sm = m
		sm.rim, sm.plit, sm.smooth, sm.smooth_all, sm.sharp, sm.glow, sm.raw = false, false, false, false, 0, false, false
		sm.light_z = 0
		sm.semi = false
		sm.flat = false
		sm.cover = {}
		if sm.z_mode == .Write {sm.z_mode = .Test}
	}
	m.plit = point_lights > 0 && scene_light > 0 && scene_3d && m.textured && !m.semi && !battle_ui && shape.kind != .Screen && (known > 0 || m.rim)
	// A glow in the scene: a point light if it persists (light.odin).
	if point_lights > 0 && scene_light > 0 && !world_map && scene_3d && m.textured && m.semi && e.st.abr == 1 && (known == f32(verts) || known == 0 && shape.kind == .Packet) && !battle_ui {
		point_light_seen(vs[:verts], &e.st, &m, ot_z)
	}
	// A water face (water.odin): marked for the reflections.
	if m.textured && known == f32(verts) && !battle_ui && water_on() {
		m.water = water_face(vs[:verts], &e.st, &m)
	}
	// A lava face: a light (light.odin lava_seen).
	if m.textured && !m.semi && known == f32(verts) && !battle_ui && lava_on() {
		lava_seen(vs[:verts], &e.st, &m)
	}
	if known > 0 {world_polys_walk += 1}
	// Out of battle, a window's see-through fill (untextured, no depth: the
	// message box's) narrows with its frame, or it shows past it.
	window_fill := !narrow_flat && known == 0 && shape.kind == .Packet && !m.textured && m.semi
	if known == 0 && (shape.kind == .Screen || battle_ui || window_fill) {
		x0, x1 := vs[0].x, vs[0].x
		for v in vs[1:verts] {
			x0, x1 = min(x0, v.x), max(x1, v.x)
		}
		narrow = narrow_wanted(&m, x0, x1)
	}
	// Where a sprite filed with its anchor stands on screen, if anywhere.
	placed := shape.anchor.z > 0 && shape.anchor.y > ANCHOR_NOWHERE / 2
	blob_apart := false
	if !shadow_on {
		shadow_flush()
		// The game's blob shadow, drawn see-through: kept for a sprite
		// filed with no anchor.
		if (sprite_shadows > 0 || scenery_shadows > 0) && scene_3d && m.textured && verts == 4 && shape.kind != .Screen && !battle_ui {
			blob_apart = shadow_blob_seen(vs, &e, &m)
		}
	}
	// With the scenery's own shadows on (light.odin scenery_shadows), the
	// flat ovals the game paints under the things of the scene are left
	// out: these are the blobs that belong to no sprite of their own, and
	// a painted oval beside a real cast shadow reads as a smudge.
	if blob_apart && scenery_shadows > 0 {
		return
	}
	for &t in drawn_targets() {
		if blob_apart && shadow_blob_draw(&t, &e, &m, vs) {
			continue
		}
		if narrow && t.scale > 1 {
			n: [4]Vertex
			for k in 0 ..< verts {
				n[k] = narrow_vertex(vs[k])
			}
			draw_triangle(&t, &e, &m, n[0], n[1], n[2])
			if verts == 4 {
				draw_triangle(&t, &e, &m, n[1], n[2], n[3])
			}
			continue
		}
		if shape.kind == .World {
			// A fan over a convex polygon: its triangles cover distinct
			// pixels. Over any other, two of them can cover one pixel,
			// which must not read the other's write unordered.
			level_group(t.vk && shape.n > 3 && fan_convex(shape.fan[:shape.n]))
			for k in 2 ..< shape.n {
				draw_triangle(&t, &e, &m, shape.fan[0], shape.fan[k - 1], shape.fan[k])
			}
			level_group(false)
			continue
		}
		// A world sprite: held with the rest of its parts until all are
		// known, their ground shadow drawn first (shadow_flush).
		if t.vk && shadow_on {
			shadow_defer(&t, &e, &m, &sm, vs, placed ? [3]i32{i32(shape.anchor.y * 16), i32(shape.span[0] * 16), i32(shape.span[1] * 16)} + gpu.off_y * 16 : [3]i32{min(i32), 0, 0})
			continue
		}
		// The halves of a proper quad cover distinct pixels: the GPU queue
		// need not order them.
		group := t.vk && verts == 4 && quad_halves_apart(vs[0], vs[1], vs[2], vs[3])
		level_group(group)
		draw_triangle(&t, &e, &m, vs[0], vs[1], vs[2])
		if verts == 4 {
			draw_triangle(&t, &e, &m, vs[1], vs[2], vs[3])
		}
		level_group(false)
	}
}

@(private)
exec_rect :: proc(words: []u32) {
	op := words[0] >> 24
	m := Prim_Mode {
		textured = op & 0x04 != 0,
		raw      = op & 0x01 != 0,
		semi     = op & 0x02 != 0,
	}
	c := words[0]
	r, g, b := i32(c & 0xff), i32((c >> 8) & 0xff), i32((c >> 16) & 0xff)
	x := sx11(words[1]) + gpu.off_x
	y := sx11(words[1] >> 16) + gpu.off_y
	i := 2
	u, v: i32
	if m.textured {
		uv := words[i]
		i += 1
		u = i32(uv & 0xff)
		v = i32((uv >> 8) & 0xff)
		m.clut_x = i32((uv >> 16) & 0x3f) * 16
		m.clut_y = i32((uv >> 22) & 0x1ff)
		if m.raw {
			r, g, b = 0x80, 0x80, 0x80
		}
	}
	w, h: i32
	switch (op >> 3) & 3 {
	case 0:
		wh := words[i]
		w = i32(wh & 0x3ff)
		h = i32((wh >> 16) & 0x1ff)
	case 1:
		w, h = 1, 1
	case 2:
		w, h = 8, 8
	case 3:
		w, h = 16, 16
	}
	if reduce_flashes && m.semi && flash_covers(x, y, x + w, y + h) {
		m.raw = false
		flash_dim(&r, &g, &b)
	}
	sprite_rect(u, v, w, h, &m)
	if scene_3d && m.textured && (sprite_rim > 0 || sprite_relief > 0 || point_lights > 0 && scene_light > 0) {
		rect_world_light(&m, x, y, w, h, r, g, b, u, v)
	}
	if rect_log_left > 0 && m.textured {
		rect_log_left -= 1
		fmt.eprintln("RECT page", gpu.tex_x, gpu.tex_y, "tp", gpu.tp, "clut", m.clut_x, m.clut_y, "uv", u, v, "wh", w, h, "at", x - gpu.off_x, y - gpu.off_y, "semi", m.semi, gpu.abr, "raw", m.raw, "rgb", r, g, b, "mask", gpu.check_mask)
	}
	e := plot_env()
	// A backdrop (a field's sky, in tiles narrower than the screen, drawn
	// before the scene) is not narrowed: it stretches with the scene and
	// fills the wide picture's sides.
	backdrop := scene_3d && m.textured && !m.semi && h >= BACKDROP_TALL && world_polys_walk == 0
	narrow := !backdrop && narrow_wanted(&m, x, x + w)
	// Over several words the port redraws (replace.odin, loose ones inside a
	// larger box), the rectangle goes in pieces, each word's map in its own:
	// a rectangle maps texels one per pixel, so the pieces draw the same.
	cu, cv := replace_cuts(&gpu, &m, u, v, w, h)
	rect_pieces = len(cu) > 2 || len(cv) > 2
	defer rect_pieces = false
	for iy in 0 ..< len(cv) - 1 {
		for ix in 0 ..< len(cu) - 1 {
			du, dv := cu[ix], cv[iy]
			rect_draw(&e, &m, x + du, y + dv, cu[ix + 1] - du, cv[iy + 1] - dv, r, g, b, u + du, v + dv, narrow)
		}
	}
}

// A textured rectangle in the 3D scene as a sprite or a glow for the lighting
// (light.odin): taken as the world's only where the GTE projected a point
// under its bottom middle or its middle this frame (a menu, a frame or text
// never has one), at most sprite-sized and in no interface CLUT. A solid one
// takes the rim and the point lights (by distance on screen); an additive one is a
// glow, a point light if it persists.
@(private = "file")
rect_world_light :: proc(m: ^Prim_Mode, x, y, w, h, r, g, b, u, v: i32) {
	if w < 4 || h < 4 || w > 96 || h > 128 {
		return
	}
	if gpu.tp < 2 && m.clut_y >= NARROW_UI_CLUT_Y && m.clut_y < NARROW_SPRITE_CLUT_Y {
		return
	}
	cands: [DEPTH_CANDIDATES]u32
	z: f32
	for p in ([2][2]i32{{x + w / 2, y + h - 1}, {x + w / 2, y + h / 2}}) {
		if n := depth_candidates(p.x - gpu.off_x, p.y - gpu.off_y, &cands); n > 0 {
			z = depth_cache.slots[cands[n - 1]].z
			break
		}
	}
	if z <= 0 {
		return
	}
	if m.semi {
		if point_lights > 0 && scene_light > 0 && !world_map && gpu.abr == 1 {
			vs: [4]Vertex
			for &q, i in vs {
				cx, cy := x + w * i32(i & 1), y + h * i32(i >> 1)
				q = {x = cx, y = cy, sx = cx * gte.SUB_PIXEL, sy = cy * gte.SUB_PIXEL, z = z, r = r, g = g, b = b, u = u + (w - 1) * i32(i & 1), v = v + (h - 1) * i32(i >> 1)}
			}
			e := plot_env()
			point_light_seen(vs[:], &e.st, m)
		}
		return
	}
	m.rim = true
	m.plit = point_lights > 0 && scene_light > 0
}

// A rectangle into the drawn targets: as is, or narrowed for widescreen.
@(private = "file")
rect_draw :: proc(e: ^Plot_Env, m: ^Prim_Mode, x, y, w, h, r, g, b, u, v: i32, narrow: bool) {
	for &t in drawn_targets() {
		if narrow && t.scale > 1 && t.vk {
			rect_narrowed = true
			rect_issue(&t, e, m, x, y, w, h, r, g, b, u, v)
			rect_narrowed = false
			continue
		}
		if narrow && t.scale > 1 {
			// As a quad of two triangles, narrowed; texels map one per pixel
			// across the rectangle as the rectangle draws them.
			corner :: proc(x, y, u, v, r, g, b: i32) -> Vertex {
				return {x = x, y = y, sx = x * gte.SUB_PIXEL, sy = y * gte.SUB_PIXEL, r = r, g = g, b = b, u = u, v = v}
			}
			a := narrow_vertex(corner(x, y, u, v, r, g, b))
			bb := narrow_vertex(corner(x + w, y, u + w, v, r, g, b))
			c := narrow_vertex(corner(x, y + h, u, v + h, r, g, b))
			d := narrow_vertex(corner(x + w, y + h, u + w, v + h, r, g, b))
			draw_triangle(&t, e, m, a, bb, c)
			draw_triangle(&t, e, m, bb, c, d)
			continue
		}
		rect_issue(&t, e, m, x, y, w, h, r, g, b, u, v)
	}
}

@(private)
exec_env :: proc(w: u32) {
	switch w >> 24 {
	case 0xe1:
		set_tpage(w & 0x9ff)
		gpu.dither = w & 0x200 != 0
		gpu.flip_x = w & 0x1000 != 0
		gpu.flip_y = w & 0x2000 != 0
	case 0xe2:
		gpu.tw_mask_x = w & 0x1f
		gpu.tw_mask_y = (w >> 5) & 0x1f
		gpu.tw_off_x = (w >> 10) & 0x1f
		gpu.tw_off_y = (w >> 15) & 0x1f
	case 0xe3:
		gpu.x1 = i32(w & 0x3ff)
		gpu.y1 = i32((w >> 10) & 0x1ff)
		hi_only.area_noted = false
	case 0xe4:
		gpu.x2 = i32(w & 0x3ff)
		gpu.y2 = i32((w >> 10) & 0x1ff)
		hi_only.area_noted = false
	case 0xe5:
		gpu.off_x = sx11(w)
		gpu.off_y = sx11(w >> 11)
	case 0xe6:
		gpu.set_mask = w & 1 != 0
		gpu.check_mask = w & 2 != 0
	}
}

// Execute a run of GP0 words (one OT packet body).
gp0_exec :: proc(words: []u32) {
	i := 0
	for i < len(words) {
		w := words[i]
		op := w >> 24
		n := cmd_len(op)
		if n == 0 {
			// Polyline: vertices until the 0x5xxx5xxx terminator.
			m := Prim_Mode {
				semi    = op & 0x02 != 0,
				gouraud = op & 0x10 != 0,
				dither  = gpu.dither && op & 0x10 != 0,
			}
			j := i + 1
			color := w & 0xffffff
			prev: Vertex
			have := false
			for j < len(words) && words[j] & 0xf000f000 != 0x50005000 {
				if m.gouraud && have {
					color = words[j] & 0xffffff
					j += 1
					if j >= len(words) {
						break
					}
				}
				k := j
				v := read_vertex(words, &k, color, false, &m, true)
				depth_fill(([^]Vertex)(&v)[:1])
				j = k
				if have {
					e := plot_env()
					for &t in drawn_targets() {
						line_issue(&t, &e, &m, prev, v)
					}
				}
				prev = v
				have = true
			}
			i = j + 1
			continue
		}
		if i + n > len(words) {
			return
		}
		cmd := words[i:][:n]
		if op >> 5 != 1 {
			shadow_flush()
		}
		switch op >> 5 {
		case 1:
			exec_polygon(cmd)
		case 2:
			m := Prim_Mode {
				semi    = op & 0x02 != 0,
				gouraud = op & 0x10 != 0,
				dither  = gpu.dither && op & 0x10 != 0,
			}
			k := 1
			a := read_vertex(cmd, &k, w & 0xffffff, false, &m, true)
			depth_fill(([^]Vertex)(&a)[:1])
			c2 := w & 0xffffff
			if m.gouraud {
				c2 = cmd[k] & 0xffffff
				k += 1
			}
			b := read_vertex(cmd, &k, c2, false, &m, true)
			depth_fill(([^]Vertex)(&b)[:1])
			e := plot_env()
			for &t in drawn_targets() {
				line_issue(&t, &e, &m, a, b)
			}
		case 3:
			exec_rect(cmd)
		case 4:
			sx, sy := i32(cmd[1] & 0x3ff), i32((cmd[1] >> 16) & 0x1ff)
			dx, dy := i32(cmd[2] & 0x3ff), i32((cmd[2] >> 16) & 0x1ff)
			cw, ch := i32(cmd[3] & 0x3ff), i32((cmd[3] >> 16) & 0x1ff)
			move_image(sx, sy, dx, dy, cw, ch)
		case 7:
			exec_env(w)
		case 0:
			if op == 0x02 {
				x := i32(cmd[1] & 0x3f0)
				y := i32((cmd[1] >> 16) & 0x1ff)
				fw := i32(((cmd[2] & 0x3ff) + 0xf) & ~u32(0xf))
				fh := i32((cmd[2] >> 16) & 0x1ff)
				fill_rect(x, y, fw, fh, rgb24_to_15(w))
			}
		}
		i += n
	}
}

// One copy that stays inside VRAM, on the device, with its glow tiles.
move_piece_vk :: proc(sx, sy, dx, dy, w, h: i32) {
	vk_move(sx, sy, dx, dy, w, h)
	t := &targets[1]
	s := t.scale * GLOW_TILE
	for y := dy * t.scale; y < (dy + h) * t.scale; y += s {
		for x := dx * t.scale; x < (dx + w) * t.scale; x += s {
			bloom_mark(t, x, y)
		}
		bloom_mark(t, (dx + w) * t.scale - 1, y)
	}
	for x := dx * t.scale; x < (dx + w) * t.scale; x += s {
		bloom_mark(t, x, (dy + h) * t.scale - 1)
	}
	bloom_mark(t, (dx + w) * t.scale - 1, (dy + h) * t.scale - 1)
}

move_image :: proc(sx, sy, dx, dy, w, h: i32) #no_bounds_check {
	// The game moves an area onto itself every frame: no pixel changes.
	if sx == dx && sy == dy {
		return
	}
	// On the Vulkan target the hi-res picture moves on the device
	// (vk_move); VRAM's own pixels still move here.
	on_device := gpu_vk.on && vk_moves() && w <= VRAM_W && h <= VRAM_H
	if on_device {
		raster_flush()
	} else {
		raster_sync_area(sx, sy, w, h, write = false)
		raster_sync_area(dx, dy, w, h)
	}
	hi_only_read(sx, sy, w, h)
	hi_touch(sx, sy, w, h)
	hi_touch(dx, dy, w, h)
	if on_device {
		// A copy that runs past VRAM's edge wraps: cut it where the
		// source or the destination crosses an edge, into pieces that
		// do not.
		cuts :: proc(s, d, n, size: i32) -> (c: [4]i32, k: int) {
			c[0] = 0
			k = 1
			a, b := size - s % size, size - d % size
			if a > b {a, b = b, a}
			if a < n {c[k] = a; k += 1}
			if b < n && b != a {c[k] = b; k += 1}
			c[k] = n
			return
		}
		ys, ny := cuts(sy, dy, h, VRAM_H)
		xs, nx := cuts(sx, dx, w, VRAM_W)
		for j in 0 ..< ny {
			for i in 0 ..< nx {
				px, py := xs[i], ys[j]
				pw, ph := xs[i + 1] - px, ys[j + 1] - py
				move_piece_vk((sx + px) % VRAM_W, (sy + py) % VRAM_H, (dx + px) % VRAM_W, (dy + py) % VRAM_H, pw, ph)
			}
		}
	}
	for &t in live_targets() {
		if on_device && t.vk {
			continue
		}
		if t.scale > 1 {
			move_pixels(&t, t.rgb, sx, sy, dx, dy, w, h)
		} else {
			move_pixels(&t, t.pix, sx, sy, dx, dy, w, h)
		}
	}
}

// move_image's copy in target t's pixels pix.
@(private = "file")
move_pixels :: proc(t: ^Target, pix: []$P, sx, sy, dx, dy, w, h: i32) #no_bounds_check {
	k := t.scale
	for y: i32 = 0; y < h * k; y += 1 {
		for x: i32 = 0; x < w * k; x += 1 {
			c := pix[target_index(t, sx * k + x, sy * k + y)]
			pix[target_index(t, dx * k + x, dy * k + y)] = c
			when P == u32 {
				if c & HI_GLOW != 0 {
					bloom_mark(t, dx * k + x, dy * k + y)
				}
			}
		}
	}
}

// Replace all of VRAM, as when switching to another map's machine kept
// whole: the hi-res target takes the new pixels too. VRAM area `keep` (x, y,
// w, h; none when empty) keeps what it holds, in both.
vram_replace :: proc(src: ^[VRAM_W * VRAM_H]u16, keep := [4]i32{}) #no_bounds_check {
	raster_sync()
	vram_gen_bump(0, 0, VRAM_W, VRAM_H)
	x0, y0 := clamp(keep.x, 0, VRAM_W), clamp(keep.y, 0, VRAM_H)
	x1, y1 := clamp(keep.x + keep.z, x0, VRAM_W), clamp(keep.y + keep.w, y0, VRAM_H)
	for y in i32(0) ..< VRAM_H {
		row := vram[y * VRAM_W:][:VRAM_W]
		from := src[y * VRAM_W:][:VRAM_W]
		if y < y0 || y >= y1 {
			copy(row, from)
		} else {
			copy(row[:x0], from[:x0])
			copy(row[x1:], from[x1:])
		}
	}
	if target_count == 2 {
		t := &targets[1]
		k := t.scale
		// The target's boxes outside the kept area, inclusive.
		boxes := [4][4]i32{
			{0, 0, t.w - 1, y0 * k - 1},
			{0, y1 * k, t.w - 1, t.h - 1},
			{0, y0 * k, x0 * k - 1, y1 * k - 1},
			{x1 * k, y0 * k, t.w - 1, y1 * k - 1},
		}
		for b in boxes {
			if b.z < b.x || b.w < b.y {
				continue
			}
			for y in b.y ..= b.w {
				for x in b.x ..= b.z {
					t.rgb[y * t.w + x] = hi_pixel(vram[(y / k) * VRAM_W + (x / k)])
				}
			}
		}
	}
	// Extra pictures drawn from the VRAM replaced are of another world.
	extra.ready = false
}

// Write VRAM pixel x, y as the CPU does (uploads, game code poking
// textures): the hi-res target takes it as a block.
vram_put :: proc(x, y: i32, c: u16) #no_bounds_check {
	raster_flush()
	if !vk_upload(x, y) {
		raster_sync_area(x, y, 1, 1)
	}
	hi_touch(x, y, 1, 1)
	vram_at(x, y)^ = c
	if target_count == 2 {
		t := &targets[1]
		n := t.scale
		for dy in 0 ..< n {
			for dx in 0 ..< n {
				t.rgb[target_index(t, x * n + dx, y * n + dy)] = hi_pixel(c)
			}
		}
	}
}

// Most extra pictures between two game frames: one per repeated vblank of a
// game frame up to 4 vblanks long.
EXTRA_FRAMES :: 3

// Pictures drawn by passes (capture_extra_frame in platform.odin), shown by
// present in place of a game frame's repeats, in order.
extra: struct {
	// At the shown target's resolution (render_scale_apply).
	frames: [EXTRA_FRAMES][]u32,
	// VRAM area they were copied from: the draw buffer of the game frame
	// that the display shows next.
	x, y:   i32,
	w, h:   i32,
	count:  int,
	shown:  int,
	ready:  bool,
}

// World sprites held for their ground shadow (light.odin): the quads of
// one sprite (a character is drawn as strips, a battler as parts) come one
// after another, touching on screen; their shadow is cast from the ground
// under them (shadow_flush) and drawn before any of them.
@(private = "file")
SHADOW_HELD :: 32
@(private = "file")
Shadow_Item :: struct {
	vs:   [4]Vertex,
	e:    Plot_Env,
	m:    Prim_Mode,
	sm:   Prim_Mode,
	blob: bool,
	// Its sprite's anchor, top and bottom rows (sixteenths, with the
	// drawing offset; Prim_Shape anchor, span), min(i32) for none.
	at:   [3]i32,
}
@(private = "file")
shadow_held: struct {
	t:      ^Target,
	n:      int,
	lo, hi: [2]i32,
	items:  [SHADOW_HELD]Shadow_Item,
	busy:   bool,
}

// A row no sprite's anchor is at (Prim_Shape anchor): one filed with a
// depth and no place on screen.
ANCHOR_NOWHERE :: -1e6

// The game's blob shadows drawn apart from any sprite in this walk
// (depth_cache.now) and in the one before (the blob may be drawn after its
// sprite): centre and half width in sixteenths.
@(private = "file")
SHADOW_BLOBS :: 32
@(private = "file")
Shadow_Blobs :: struct {
	n:    int,
	list: [SHADOW_BLOBS]struct {
		at:   [2]i32,
		half: i32,
	},
}
@(private = "file")
shadow_blobs: struct {
	walk:      u32,
	now, last: Shadow_Blobs,
}
// Pixels below its lowest edge a sprite's shadow is laid at most; pixels
// above that edge a blob may lie and still be the one under it, and its
// anchor may and still be the ground under it.
@(private = "file")
SHADOW_DROP_MAX :: 112
@(private = "file")
SHADOW_BLOB_OVER :: 8
@(private = "file")
SHADOW_ANCHOR_OVER :: 12
// Pixels a blob shadow lies below a sprite's anchor before the sprite is
// taken to be off the ground (jumping) and its shadow laid at the blob.
@(private = "file")
SHADOW_JUMP_MIN :: 6
// A blob shadow's size on screen at most, pixels.
@(private = "file")
SHADOW_BLOB_SIZE :: 48

// Whether quad vs is the game's blob shadow: every texel it shows black.
@(private = "file")
shadow_is_blob :: proc(vs: [4]Vertex, e: ^Plot_Env, m: ^Prim_Mode) -> bool {
	u0, v0, u1, v1 := vs[0].u, vs[0].v, vs[0].u, vs[0].v
	for q in vs {
		u0, v0, u1, v1 = min(u0, q.u), min(v0, q.v), max(u1, q.u), max(v1, q.v)
	}
	seen := false
	for j in i32(0) ..= 4 {
		for i in i32(0) ..= 4 {
			c := texel(&e.st, m, u0 + (u1 - u0) * i / 4, v0 + (v1 - v0) * j / 4)
			if c == 0 {continue}
			seen = true
			if c & 0x1f > 3 || (c >> 5) & 0x1f > 3 || (c >> 10) & 0x1f > 3 {
				return false
			}
		}
	}
	return seen
}

// Hold world sprite quad vs (mode m, its shadow's sm; its sprite's anchor,
// top and bottom rows `at`, sixteenths, min(i32) for none) for target t.
@(private)
shadow_defer :: proc(t: ^Target, e: ^Plot_Env, m, sm: ^Prim_Mode, vs: [4]Vertex, at: [3]i32) {
	g := &shadow_held
	lo, hi := [2]i32{vs[0].x, vs[0].y}, [2]i32{vs[0].x, vs[0].y}
	for q in vs {
		lo, hi = {min(lo.x, q.x), min(lo.y, q.y)}, {max(hi.x, q.x), max(hi.y, q.y)}
	}
	if g.n > 0 && (g.t != t || g.n == SHADOW_HELD || lo.x > g.hi.x + 2 || hi.x < g.lo.x - 2 || lo.y > g.hi.y + 2 || hi.y < g.lo.y - 2) {
		shadow_flush()
	}
	if g.n == 0 {
		g.t, g.lo, g.hi = t, lo, hi
	}
	g.lo, g.hi = {min(g.lo.x, lo.x), min(g.lo.y, lo.y)}, {max(g.hi.x, hi.x), max(g.hi.y, hi.y)}
	blob := shadow_is_blob(vs, e, m)
	key := sprite_palette_key(e, m)
	if blob {
		blob = !sprite_palette_seen(key)
	} else {
		sprite_palette_keep(key)
	}
	g.items[g.n] = {vs, e^, m^, sm^, blob, at}
	g.n += 1
}

// The palettes (CLUT and colour depth) of world sprites' parts drawn in
// this ordering-table walk and in the one before. A big battler is drawn
// as many small parts, its own painted shadow among them: a part all black
// in a palette its other parts use is that art, not the game's blob shadow
// (which shadow_blob_draw would shrink and fade, cutting the painted one).
@(private = "file")
SPRITE_PALETTES :: 16
@(private = "file")
sprite_palettes: struct {
	walk:      u32,
	now, last: [SPRITE_PALETTES]u32,
	n_now:     int,
	n_last:    int,
}

@(private = "file")
sprite_palette_key :: #force_inline proc(e: ^Plot_Env, m: ^Prim_Mode) -> u32 {
	return u32(m.clut_x) | u32(m.clut_y) << 10 | u32(e.st.tp) << 20 | 1 << 31
}

@(private = "file")
sprite_palettes_turn :: proc() {
	p := &sprite_palettes
	if p.walk != depth_cache.now {
		if p.walk + 1 == depth_cache.now {
			p.last, p.n_last = p.now, p.n_now
		} else {
			p.n_last = 0
		}
		p.walk, p.n_now = depth_cache.now, 0
	}
}

@(private = "file")
sprite_palette_keep :: proc(key: u32) {
	sprite_palettes_turn()
	p := &sprite_palettes
	for k in p.now[:p.n_now] {
		if k == key {return}
	}
	if p.n_now < SPRITE_PALETTES {
		p.now[p.n_now] = key
		p.n_now += 1
	}
}

@(private = "file")
sprite_palette_seen :: proc(key: u32) -> bool {
	sprite_palettes_turn()
	p := &sprite_palettes
	for k in p.now[:p.n_now] {
		if k == key {return true}
	}
	for k in p.last[:p.n_last] {
		if k == key {return true}
	}
	return false
}

// A blob quad's centre and half width, sixteenths.
@(private = "file")
shadow_blob_at :: proc(vs: [4]Vertex) -> (at: [2]i32, half: i32) {
	x0, x1 := vs[0].sx, vs[0].sx
	for q in vs {
		at += {q.sx, q.sy}
		x0, x1 = min(x0, q.sx), max(x1, q.sx)
	}
	return at / 4, (x1 - x0) / 2
}

// Keep the game's blob shadow at quad vs for the sprite over it.
@(private = "file")
shadow_blob_keep :: proc(vs: [4]Vertex) {
	b := &shadow_blobs
	if b.walk != depth_cache.now {
		b.last = b.walk + 1 == depth_cache.now ? b.now : {}
		b.walk, b.now.n = depth_cache.now, 0
	}
	if b.now.n < SHADOW_BLOBS {
		at, half := shadow_blob_at(vs)
		b.now.list[b.now.n] = {at, half}
		b.now.n += 1
	}
}

// A textured quad that is no world sprite (see-through, or lying on the
// ground with depth): kept if it is the game's blob shadow.
@(private)
shadow_blob_seen :: proc(vs: [4]Vertex, e: ^Plot_Env, m: ^Prim_Mode) -> bool {
	lo, hi := [2]i32{vs[0].x, vs[0].y}, [2]i32{vs[0].x, vs[0].y}
	for q in vs {
		lo, hi = {min(lo.x, q.x), min(lo.y, q.y)}, {max(hi.x, q.x), max(hi.y, q.y)}
	}
	if hi.x - lo.x > SHADOW_BLOB_SIZE || hi.y - lo.y > SHADOW_BLOB_SIZE {
		return false
	}
	if shadow_is_blob(vs, e, m) {
		shadow_blob_keep(vs)
		return true
	}
	return false
}

// Draw the game's blob shadow, quad vs in mode m, on target t as the
// character shadows have it (light.odin blob_shadow): below full strength
// as a darkening by its texels' opacity (the shadows' way, hi_draw.glsl),
// that strength of the game's, at SHADOW_BLOB_SCALE of its size round its
// middle; at 0 not at all. False when it is to be drawn as the game draws
// it (full strength, the software target, a blend that does not darken).
@(private = "file")
shadow_blob_draw :: proc(t: ^Target, e: ^Plot_Env, m: ^Prim_Mode, vs: [4]Vertex) -> bool {
	if blob_shadow >= 1 || !t.vk {
		return false
	}
	if blob_shadow <= 0 {
		return true
	}
	// The game's darkening: a solid black quad's in full, a see-through
	// one's half (back / 2 + front / 2).
	base: f32 = 1
	if m.semi {
		if e.st.abr != 0 {
			return false
		}
		base = 0.5
	}
	sm := m^
	sm.rim, sm.plit, sm.smooth, sm.smooth_all, sm.sharp, sm.glow, sm.raw = false, false, false, false, 0, false, false
	sm.light_z = 0
	sm.semi, sm.flat = false, false
	sm.cover = {}
	if sm.z_mode == .Write {sm.z_mode = .Test}
	at, _ := shadow_blob_at(vs)
	o: [4]Vertex
	for v, i in vs {
		q := v
		q.sx = at.x + i32(f32(v.sx - at.x) * SHADOW_BLOB_SCALE)
		q.sy = at.y + i32(f32(v.sy - at.y) * SHADOW_BLOB_SCALE)
		q.x, q.y = floor_div(q.sx, 16), floor_div(q.sy, 16)
		q.r, q.g, q.b = 0x80, 0x80, 0x80
		o[i] = q
	}
	// Even all over: its far end out of reach.
	sm.shadow = blob_shadow * base
	sm.shadow_y = {f32(at.y), 1e6}
	level_group(quad_halves_apart(o[0], o[1], o[2], o[3]))
	draw_triangle(t, e, &sm, o[0], o[1], o[2])
	draw_triangle(t, e, &sm, o[1], o[2], o[3])
	level_group(false)
	return true
}

// The row of the blob shadow right under the held sprite (its lowest edge at
// `feet`, sixteenths), the nearest below among this walk's and the last's;
// min(i32) for none.
@(private = "file")
shadow_blob_under :: proc(feet: i32) -> i32 {
	g, b := &shadow_held, &shadow_blobs
	// A walk with none yet has the last one's still in `now`.
	lists: [2]^Shadow_Blobs
	switch depth_cache.now {
	case b.walk:
		lists = {&b.now, &b.last}
	case b.walk + 1:
		lists = {&b.now, nil}
	case:
		return min(i32)
	}
	mid, half := (g.lo.x + g.hi.x) * 8, (g.hi.x - g.lo.x) * 8
	for l in lists {
		if l == nil {
			continue
		}
		row := max(i32)
		for q in l.list[:l.n] {
			drop := q.at.y - feet
			if abs(q.at.x - mid) <= max(half, q.half) && drop >= -SHADOW_BLOB_OVER * 16 && drop <= SHADOW_DROP_MAX * 16 {
				row = min(row, q.at.y)
			}
		}
		if row != max(i32) {
			return row
		}
	}
	return min(i32)
}

// Draw the held sprite: its shadow, then its quads as queued. The shadow
// is laid on the ground under the sprite:
// - A sprite filed with its anchor (Prim_Shape anchor, the point the game
//   projects, where it stands): the anchor's row, for every part of it,
//   each corner cast by its height above that row; so the parts of one
//   sprite held apart (other packets drawn between them) cast one shadow,
//   and one off the ground (a flying or jumping battler, a floating part)
//   casts it on the ground, further from it the higher it is. An anchor
//   well above the sprite's bottom (a sprite hung from its anchor) gives
//   way to the bottom.
// - Else the game's blob shadow: one held with the sprite (touching it) or
//   one drawn apart right under it; the shadow, cast from the sprite's
//   lowest edge, is laid there.
// - Else at its lowest edge.
@(private)
shadow_flush :: proc() {
	g := &shadow_held
	if g.n == 0 || g.busy {
		return
	}
	g.busy = true
	t := g.t
	feet, at := min(i32), [3]i32{min(i32), 0, 0}
	// The art's own bottom (its lowest solid texel's row): the torch shadow's pivot.
	art := min(i32)
	blob := min(i32)
	// A black part in the palette of another part held with it is the
	// sprite's own art (sprite_palettes).
	for &it in g.items[:g.n] {
		if !it.blob {continue}
		key := sprite_palette_key(&it.e, &it.m)
		for &o in g.items[:g.n] {
			if !o.blob && sprite_palette_key(&o.e, &o.m) == key {
				it.blob = false
				break
			}
		}
	}
	for &it in g.items[:g.n] {
		if it.blob {
			c, _ := shadow_blob_at(it.vs)
			blob = max(blob, c.y)
			continue
		}
		for q in it.vs {feet = max(feet, q.sy)}
		art = max(art, art_bottom(&it))
		if it.at.x != min(i32) {
			at = it.at
		}
	}
	// The middle of the sprite, sixteenths: the shadow is widened round it.
	mid := (g.lo.x + g.hi.x) * 8 + 8
	switch {
	case feet == min(i32):
		// Blobs alone: kept for the sprite over them.
		for &it in g.items[:g.n] {
			shadow_blob_keep(it.vs)
		}
	case at.x != min(i32):
		ground := clamp(at.x, at.z - SHADOW_ANCHOR_OVER * 16, at.z + SHADOW_DROP_MAX * 16)
		height := max(i32(f32(ground - at.y) * SHADOW_FLAT), 16)
		// Off the ground (a jump: the game lifts the object, its anchor
		// with it): the game's blob shadow stays on the ground under it, so
		// the silhouette is laid there, cast from the feet.
		lay := blob != min(i32) ? blob : shadow_blob_under(feet)
		if lay == min(i32) || lay < ground + SHADOW_JUMP_MIN * 16 || lay > ground + SHADOW_DROP_MAX * 16 {
			lay = ground
		}
		for &it in g.items[:g.n] {
			if it.blob {continue}
			shadow_draw(t, &it, ground, lay, height, mid, feet_of(at.x, mid, art != min(i32) ? art : feet))
		}
	case:
		if blob == min(i32) {
			blob = shadow_blob_under(feet)
		}
		ground := clamp(blob, feet, feet + SHADOW_DROP_MAX * 16)
		// The whole sprite's shadow height (its top, about), so the parts
		// fade as one.
		height := max(i32(f32(feet - g.lo.y * 16) * SHADOW_FLAT), 16)
		for &it in g.items[:g.n] {
			if it.blob {continue}
			shadow_draw(t, &it, feet, ground, height, mid, art != min(i32) ? art : feet)
		}
	}
	for &it in g.items[:g.n] {
		if it.blob && shadow_blob_draw(t, &it.e, &it.m, it.vs) {
			continue
		}
		vs := it.vs
		level_group(quad_halves_apart(vs[0], vs[1], vs[2], vs[3]))
		draw_triangle(t, &it.e, &it.m, vs[0], vs[1], vs[2])
		draw_triangle(t, &it.e, &it.m, vs[1], vs[2], vs[3])
		level_group(false)
	}
	g.n = 0
	g.busy = false
}

// The screen row (sixteenths) of a held quad's lowest solid texel, its
// art's bottom: a sprite's quad often has clear rows under the feet.
// min(i32) when it has none or is not an upright quad.
@(private = "file")
art_bottom :: proc(it: ^Shadow_Item) -> i32 {
	vs := it.vs
	top, bot := vs[0], vs[0]
	for q in vs {
		if q.sy < top.sy {top = q}
		if q.sy > bot.sy {bot = q}
	}
	if bot.sy <= top.sy || bot.v == top.v {
		return min(i32)
	}
	u0, u1 := min(vs[0].u, vs[1].u, vs[2].u, vs[3].u), max(vs[0].u, vs[1].u, vs[2].u, vs[3].u)
	tm := texel_map(&it.e.st, &it.m)
	step: i32 = bot.v > top.v ? -1 : 1
	for v := bot.v; v != top.v - step; v += step {
		for u in u0 ..= u1 {
			if map_texel(&tm, u, v) != 0 {
				// The row's bottom edge, on screen.
				f := f32(v - top.v + (step < 0 ? 1 : 0)) / f32(bot.v - top.v)
				return top.sy + i32(f * f32(bot.sy - top.sy))
			}
		}
	}
	return min(i32)
}

// A character's feet row by its anchor: the game draws one in more than one
// held group (its head apart from its body), each knowing only its own
// bottom; the torch shadow pivots every group on the lowest row seen with
// that anchor this frame or the last, so the parts cast one silhouette.
@(private = "file")
feet_seen: [32]struct {
	anchor, mid, feet: i32,
	stamp:             u64,
}
@(private = "file")
feet_of :: proc(anchor, mid, feet: i32) -> i32 {
	now := cpu.vblanks()
	best, free := -1, -1
	for &f, i in feet_seen {
		if now - f.stamp > 1 {
			if free < 0 || feet_seen[free].stamp > f.stamp {free = i}
			continue
		}
		if f.anchor == anchor && abs(f.mid - mid) < 16 * 24 {
			best = i
		}
	}
	if best < 0 {
		if free < 0 {return feet}
		feet_seen[free] = {anchor, mid, feet, now}
		return feet
	}
	f := &feet_seen[best]
	if f.stamp != now && now - f.stamp == 1 && feet > f.feet {
		f.feet = feet
	}
	f.feet = max(f.feet, feet)
	f.stamp = now
	return f.feet
}

// Draw held quad `it` as its ground shadow (sprite_shadow).
@(private = "file")
// Near a strong point light (a torch, a fire: light.odin point_light_way)
// a second shadow is cast away from it, and the sun's weakens by
// TORCH_OVER of the torch's strength, so by a fire its shadow wins.
shadow_draw :: proc(t: ^Target, it: ^Shadow_Item, base, ground, height, mid, feet: i32) {
	off := [2]f32{f32(it.e.st.off_x), f32(it.e.st.off_y)}
	way, k, reach := point_light_way([2]f32{f32(mid), f32(ground)} / 16 - off)
	k *= torch_shadows
	sun := sprite_shadows * SHADOW_ALPHA * (1 - TORCH_OVER * k)
	if sun > 0.01 {
		sh := sprite_shadow(it.vs, base, ground, height, mid, &it.sm, alpha = sun)
		level_group(quad_halves_apart(sh[0], sh[1], sh[2], sh[3]))
		draw_triangle(t, &it.e, &it.sm, sh[0], sh[1], sh[2])
		draw_triangle(t, &it.e, &it.sm, sh[1], sh[2], sh[3])
		level_group(false)
	}
	if torch_debug && k > 0 {
		@(static) n: int
		n += 1
		if n % 50 == 1 {fmt.eprintfln("torch shadow: way %v k %v reach %v", way, k, reach)}
	}
	if k > 0.02 {
		sm := it.sm
		// Longer the farther from the light.
		// The shader takes a darkening of 2 up as a torch's: sharper, held
		// darker to its end (hi_draw.glsl).
		// Laid from the sprite's own bottom (its feet; every quad of it the
		// same), so the silhouette starts at the feet: the anchor or the
		// blob's row lie a few pixels lower and the shadow, often running
		// down the screen, came away from them.
		sh := sprite_shadow(it.vs, feet, feet, height, mid, &sm, way, SHADOW_LEN * (TORCH_LEN_NEAR + TORCH_LEN_FAR * reach), 2 + min(SHADOW_ALPHA * TORCH_ALPHA * k, 1), TORCH_WIDE)
		// Drawn at the walk's end (torch_flush): it often falls down the
		// screen, over ground nearer than the sprite, which the game draws
		// after it and which would cover it.
		if torch_late.n < len(torch_late.q) {
			torch_late.q[torch_late.n] = {t, it.e, sm, sh}
			torch_late.n += 1
		}
	}
}

// Torch shadows held for the walk's end (shadow_draw).
@(private = "file")
torch_late: struct {
	q: [64]struct {
		t:  ^Target,
		e:  Plot_Env,
		m:  Prim_Mode,
		vs: [4]Vertex,
	},
	n: int,
}

// Draw the torch shadows held this walk (raster_end, before its flush).
@(private)
torch_flush :: proc() {
	for i in 0 ..< torch_late.n {
		d := &torch_late.q[i]
		level_group(quad_halves_apart(d.vs[0], d.vs[1], d.vs[2], d.vs[3]))
		draw_triangle(d.t, &d.e, &d.m, d.vs[0], d.vs[1], d.vs[2])
		draw_triangle(d.t, &d.e, &d.m, d.vs[1], d.vs[2], d.vs[3])
		level_group(false)
	}
	torch_late.n = 0
}

// A world sprite's quad vs as its ground shadow (light.odin): the corners'
// heights above row `base` laid from row `ground` along the shadow's screen
// way (kx sideways, ky up the screen, per row of height; rows in
// sixteenths), widened SHADOW_WIDE round column `mid`; sm.shadow and sm.shadow_y set, the whole shadow `height`
// sixteenths up the screen at SHADOW_FLAT, about (scaled to ky, negative
// when the shadow runs down the screen).
@(private)
sprite_shadow :: proc(vs: [4]Vertex, base, ground, height, mid: i32, sm: ^Prim_Mode, way: [2]f32 = {}, length: f32 = SHADOW_LEN, alpha: f32 = -1, wide: f32 = SHADOW_WIDE) -> (o: [4]Vertex) {
	kx, ky: f32
	l, up, ok := light_view()
	if way != {} || ok && up != {} {
		// Away from the sun along the ground, in view space (a unit step):
		// its x and y are the way on screen, shortened as the ground is.
		g := way != {} ? [3]f32{way.x, way.y, 0} : -(l - linalg.dot(l, up) * up)
		// Its way on screen, then kept to the look of the sprites' games
		// (Octopath): a fixed share of the sprite's height whatever the
		// sun's angle to the view, never a long sideways streak (at least
		// SHADOW_RISE of it up or down the screen) nor straight up behind
		// the sprite (at most SHADOW_UP of it up the screen, the rest
		// sideways, on the side the sun leaves it, else the right).
		d := [2]f32{g.x, -g.y}
		if n := linalg.length(d); n > 1e-3 {
			d /= n
		} else {
			d = {1, 0}
		}
		if d.y > SHADOW_UP {
			d.y = SHADOW_UP
		} else if d.y < -SHADOW_DOWN {
			d.y = -SHADOW_DOWN
		} else if abs(d.y) < SHADOW_RISE {
			d.y = d.y < 0 ? -SHADOW_RISE : SHADOW_RISE
		}
		d.x = (d.x < -1e-3 ? -1 : 1) * math.sqrt(1 - d.y * d.y)
		kx, ky = d.x * length, d.y * length
	} else {
		ld := LIGHT_VIEW_DEFAULT
		kx = -ld.x / (abs(ld.x) + abs(ld.y)) * SHADOW_SKEW
		ky = SHADOW_FLAT
	}
	for v, i in vs {
		h := f32(base - v.sy)
		q := v
		q.sy = ground - i32(h * ky + (h * ky >= 0 ? 0.5 : -0.5))
		w := f32(v.sx - mid) * wide
		q.sx = mid + i32(w + h * kx + (w + h * kx >= 0 ? 0.5 : -0.5))
		q.y = floor_div(q.sy, 16)
		q.x = floor_div(q.sx, 16)
		q.r, q.g, q.b = 0x80, 0x80, 0x80
		o[i] = q
	}
	sm.shadow = alpha >= 0 ? alpha : sprite_shadows * SHADOW_ALPHA
	sm.shadow_y = {f32(ground), f32(height) * ky / SHADOW_FLAT}
	sm.shadow_mid = f32(mid)
	return
}

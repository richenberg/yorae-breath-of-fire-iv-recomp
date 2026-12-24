// The hi-res target on Vulkan (GPU=vk), headless: no surface, the picture
// reaches the window through present as the software target's does. Its
// draws are queued (prim_queue.odin) and drawn here by the same
// shader body (shaders/hi_draw.glsl), synchronously: the
// software target's planes are host-cached memory laid out as the GPU's
// pictures, which the GPU copies over the box the queue covers and back
// once drawn, so every other path (passes, pictures, the ghost flush,
// present) reads and writes them in place after raster_sync, staying
// software.
//
// Each level is one draw, behind a barrier: a reader of a
// cell sits above that cell's writers in the same level, so the main
// picture is read in place as an input attachment (dynamic rendering local
// read) and the ghost layer and depth buffer as buffers, a pixel at
// y * w + x.
package psx_render

import "base:intrinsics"
import "core:fmt"
import "core:mem"
import vk "vendor:vulkan"
import "ps:core"
import cpu "../cpu"
import gte "../gte"

// Conversions whose black flags are kept (gpu_frame_bright): more than
// convert in the presents an extra picture waits to be shown.
@(private)
FRAME_MARKS :: 16

@(private)
gpu_vk: struct {
	// Asked for (GPU=vk) and working.
	on:          bool,
	set_layout:  vk.DescriptorSetLayout,
	pool:        vk.DescriptorPool,
	// The main picture as draw.frag's input attachment, or with interlock
	// the three pictures as its storage images.
	set:         vk.DescriptorSet,
	layout:      vk.PipelineLayout,
	// By whether the level writes the tag (levels.depth); with interlock
	// one pipeline, the tag a push constant.
	draw:        [2]vk.Pipeline,
	// draw_lock.frag draws (the device has ordered pixel interlock, and
	// the VK_INTERLOCK setting is 1; off by default): a queue is one level
	// (levels.single).
	interlock:   bool,
	cmd:         vk.CommandBuffer,
	fence:       vk.Fence,
	// Host-visible: the queue, VRAM and the uniforms.
	prims:       core.Vk_Buf,
	ports:       core.Vk_Buf,
	order:       core.Vk_Buf,
	vram:        core.Vk_Buf,
	pack:        core.Vk_Buf, // texture packs (pack.odin)
	pack_cap:    int,
	// Words of the pack changed since it went up (pack_check), written
	// into it before the next draw (vk_pack_patches).
	pack_patches: [dynamic][2]u32,
	uni:         core.Vk_Buf,
	// VRAM as last uploaded to vram (vk_vram_sync).
	shadow:      ^[VRAM_W * VRAM_H]u16,
	// The target's pictures, made and dropped with it, as VK_IMAGES and
	// VK_BUFS list them.
	img:         [len(VK_IMAGES)]vk.Image,
	view:        [len(VK_IMAGES)]vk.ImageView,
	mem:         [len(VK_IMAGES)]vk.DeviceMemory,
	bufs:        [len(VK_BUFS)]core.Vk_Buf,
	// Host-cached: the software target's planes themselves, at VK_IMAGES'
	// and VK_BUFS' offsets.
	stage:       core.Vk_Buf,
	// The box's rows, as one buffer copy each.
	rows:        []vk.BufferCopy,
	// The conversions (vk_frame): frame.comp's and bloom.comp's pipelines
	// and layout; the area's pixels copied to the device (made with the
	// target), as two runs a row at most (copies); the glow's and the
	// depth of field's blur stages at the PS1's resolution; the uniforms,
	// the lit flag, and each frame slot's pixels read back.
	frame_layout: vk.PipelineLayout,
	frame_pipe:  vk.Pipeline,
	bloom_pipe:  vk.Pipeline,
	frame_rgb:   core.Vk_Buf,
	copies:      []vk.BufferCopy,
	glow, blur:  [2]core.Vk_Buf,
	frame_uni:   core.Vk_Buf,
	frame_lit:   core.Vk_Buf,
	frames:      [EXTRA_FRAMES + 1]Vk_Frame,
	// Whether each of the last FRAME_MARKS conversions has a lit pixel
	// (conversion n's is bright[n % FRAME_MARKS]) and the conversions made.
	bright:      [FRAME_MARKS]bool,
	// Each conversion's outer bands (frame.comp, for the widescreen sides
	// of a 2D screen): mean colour and whether plain, left and right; and
	// the last means, which the next conversion counts its odd pixels
	// against.
	bands:       [FRAME_MARKS]Frame_Bands,
	band_prev:   [2]u32,
	marks:       int,
	// Bytes copied host to device and back since the last .Perf report
	// (vk_traffic_take), and the submits.
	up, down:    int,
	submits:     int,
	// Where the planes are up to date, by tile (vk_tiles): dev_new where
	// the device's are newer than the stage's (drawn since the last pull),
	// dev_ok where the device's are the truth (dev_new among them). The
	// stage is the truth everywhere but dev_new.
	dev_new:     Vk_Tiles,
	dev_ok:      Vk_Tiles,
	// VRAM pixels the CPU wrote (vk_upload) whose hi-res blocks are newer
	// in the stage's main picture than in the device's, a bit each, and
	// the tiles holding any; the regions copying them up (vk_uploads).
	up_px:       ^[VRAM_H][VRAM_W / 64]u64,
	up_tiles:    Vk_Tiles,
	up_regions:  [dynamic]vk.BufferImageCopy,
	// A pass's main picture, saved per nesting level over the tiles the
	// pass changes (vk_pass_keep), made at the first pass.
	kept:        [2]core.Vk_Buf,
	// A device buffer the main picture's box goes through on a move
	// (vk_move), made at the first.
	move_tmp:    core.Vk_Buf,
	// The pictures' formats can be blitted (vk_fill stretches a column).
	fill_blit:   bool,
}

// A bit per tile of VK_TILE x VK_TILE VRAM pixels, a row of VRAM_W /
// VK_TILE tiles per word.
VK_TILE :: 16
@(private)
Vk_Tiles :: [VRAM_H / VK_TILE]u64

// The tiles under target pixels x0 ..< x1, y0 ..< y1 (not wrapping).
@(private = "file")
vk_tiles :: proc(t: ^Target, x0, y0, x1, y1: i32) -> (m: Vk_Tiles) {
	if x0 >= x1 || y0 >= y1 {
		return
	}
	n := VK_TILE * t.scale
	tx0, tx1 := u32(floor_div(x0, n)), u32(floor_div(x1 - 1, n))
	row := (~u64(0) >> (63 - (tx1 - tx0))) << tx0
	for ty in floor_div(y0, n) ..= floor_div(y1 - 1, n) {
		m[ty] = row
	}
	return
}

@(private = "file")
vk_tiles_any :: proc(m: ^Vk_Tiles) -> bool {
	for r in m {
		if r != 0 {
			return true
		}
	}
	return false
}

// Record copies of the tiles in m between the stage and the device's
// planes (to = true: to the device), each row's runs of tiles at once.
@(private = "file")
vk_copy_tiles :: proc(t: ^Target, m: ^Vk_Tiles, to: bool) {
	n := i32(VK_TILE) * t.scale
	for row, ty in m {
		b := u32(0)
		for b < 64 {
			r := row >> b
			if r == 0 {
				break
			}
			a := b + u32(intrinsics.count_trailing_zeros(r))
			b = a
			for b < 64 && row & (u64(1) << b) != 0 {
				b += 1
			}
			vk_copy(t, i32(a) * n, i32(ty) * n, i32(b) * n, i32(ty + 1) * n, to)
		}
	}
}

// Make the stage the truth before the CPU reads or writes the planes:
// copy back what the device drew since; the device's copy is no longer the
// truth after, as the CPU may write anywhere.
vk_host_planes :: proc() {
	g := &gpu_vk
	if target_count != 2 || !targets[1].vk {
		return
	}
	vk_pull(&g.dev_new)
	g.dev_new, g.dev_ok = {}, {}
}

// As vk_host_planes, for a CPU read (write = false) or write of VRAM area
// x, y, w x h (wrapping) alone: only its tiles come back.
vk_host_area :: proc(x, y, w, h: i32, write: bool) {
	g := &gpu_vk
	if target_count != 2 || !targets[1].vk || w <= 0 || h <= 0 {
		return
	}
	m: Vk_Tiles
	for ty in y / VK_TILE ..= (y + h - 1) / VK_TILE {
		for tx in x / VK_TILE ..= (x + w - 1) / VK_TILE {
			m[ty & (VRAM_H / VK_TILE - 1)] |= u64(1) << u32(tx & (VRAM_W / VK_TILE - 1))
		}
	}
	back: Vk_Tiles
	for r, i in m {
		back[i] = r & g.dev_new[i]
		g.dev_new[i] &~= r
		if write {
			g.dev_ok[i] &~= r
		}
	}
	vk_pull(&back)
}

// VRAM pixel x, y was written by the CPU, its hi-res block in the stage's
// main picture as well (vram_put): false when it must go through
// raster_sync_area instead (a pass draws into its own buffer). The block
// goes up to the device before the device's main picture is next used.
vk_upload :: proc(x, y: i32) -> bool {
	g := &gpu_vk
	t := &targets[1]
	if target_count != 2 || !t.vk || vk_passing(t) {
		return false
	}
	x, y := x & (VRAM_W - 1), y & (VRAM_H - 1)
	if g.up_px == nil {
		g.up_px = new([VRAM_H][VRAM_W / 64]u64)
	}
	g.up_px[y][x >> 6] |= u64(1) << u32(x & 63)
	g.up_tiles[y / VK_TILE] |= u64(1) << u32(x / VK_TILE)
	return true
}

// Whether a pass can draw in place on the device's main picture, which keeps
// what the pass changes itself (vk_pass_keep), instead of in a buffer of
// its own swapped in for the stage's.
vk_pass_in_place :: proc() -> bool {
	t := &targets[1]
	return gpu_vk.on && target_count == 2 && t.vk && !vk_passing(t)
}

// The tiles under VRAM tiles mask (as vram_tiles).
@(private = "file")
vk_hi_tiles :: proc(mask: u128) -> (m: Vk_Tiles) {
	for i in u32(0) ..< 128 {
		if mask & (u128(1) << i) != 0 {
			ty, tx := i / 16, i % 16
			for r in ty * 4 ..< ty * 4 + 4 {
				m[r] |= u64(0xf) << (tx * 4)
			}
		}
	}
	return
}

// Save the device's main picture over VRAM tiles mask into the pass's
// copy at nesting level (to = false), before the pass changes them, or put
// it back (to = true) when the pass ends.
vk_pass_keep :: proc(level: int, mask: u128, to: bool) #no_bounds_check {
	g := &gpu_vk
	t := &targets[1]
	if mask == 0 {
		return
	}
	kept := &g.kept[level]
	if kept.buf == 0 {
		kept^ = core.vk_buf_create(len(t.rgb) * 4, {.STORAGE_BUFFER, .TRANSFER_SRC, .TRANSFER_DST}, {.DEVICE_LOCAL})
	}
	m := vk_hi_tiles(mask)
	cmd := g.cmd
	core.vk_begin(cmd, g.fence)
	if !to {
		// The device's picture must be the truth over the tiles first.
		stale := m
		for &r, i in stale {
			r &~= g.dev_ok[i]
		}
		vk_copy_tiles(t, &stale, true)
		core.vk_barrier(cmd)
	}
	vk_uploads(t)
	core.vk_barrier(cmd)
	n := i32(64) * t.scale
	clear(&g.up_regions)
	for i in u32(0) ..< 128 {
		if mask & (u128(1) << i) == 0 {
			continue
		}
		x, y := i32(i % 16) * n, i32(i / 16) * n
		append(&g.up_regions, vk.BufferImageCopy {
			bufferOffset = vk.DeviceSize(y * t.w + x) * 4,
			bufferRowLength = u32(t.w),
			imageSubresource = {aspectMask = {.COLOR}, layerCount = 1},
			imageOffset = {x, y, 0},
			imageExtent = {u32(n), u32(n), 1},
		})
	}
	nr := u32(len(g.up_regions))
	if to {
		vk.CmdCopyBufferToImage(cmd, kept.buf, g.img[0], .GENERAL, nr, &g.up_regions[0])
	} else {
		vk.CmdCopyImageToBuffer(cmd, g.img[0], .GENERAL, kept.buf, nr, &g.up_regions[0])
	}
	core.vk_barrier(cmd)
	g.submits += 1
	core.vk_submit(cmd, g.fence, 0, 0)
	fence := g.fence
	core.vk_check(vk.WaitForFences(core.vkc.device, 1, &fence, true, max(u64)), "vkWaitForFences")
	for r, i in m {
		g.dev_ok[i] |= r
		if to {
			g.dev_new[i] |= r
		}
	}
}

// Whether vk_move moves on the device.
vk_moves :: proc() -> bool {
	t := &targets[1]
	return target_count == 2 && t.vk && !vk_passing(t)
}

// move_image on the device: the hi-res main picture's box under VRAM area
// sx, sy, w x h onto dx, dy (neither wrapping), through a device buffer
// (the two may overlap), without bringing it to the CPU. A screen copied
// each frame (the crater's scenes) took the box down and up again.
vk_move :: proc(sx, sy, dx, dy, w, h: i32) #no_bounds_check {
	g := &gpu_vk
	t := &targets[1]
	k := t.scale
	if g.move_tmp.buf == 0 {
		g.move_tmp = core.vk_buf_create(len(t.rgb) * 4, {.STORAGE_BUFFER, .TRANSFER_SRC, .TRANSFER_DST}, {.DEVICE_LOCAL})
	}
	src := vk_tiles(t, sx * k, sy * k, (sx + w) * k, (sy + h) * k)
	dst := vk_tiles(t, dx * k, dy * k, (dx + w) * k, (dy + h) * k)
	cmd := g.cmd
	core.vk_begin(cmd, g.fence)
	vk_uploads(t)
	core.vk_barrier(cmd)
	// The device's picture must be the truth over both boxes first (the
	// destination's tiles keep what the box does not cover).
	stale: Vk_Tiles
	for i in 0 ..< len(stale) {
		stale[i] = (src[i] | dst[i]) &~ g.dev_ok[i]
	}
	vk_copy_tiles(t, &stale, true)
	core.vk_barrier(cmd)
	r := vk.BufferImageCopy {
		bufferRowLength = u32(w * k),
		imageSubresource = {aspectMask = {.COLOR}, layerCount = 1},
		imageOffset = {sx * k, sy * k, 0},
		imageExtent = {u32(w * k), u32(h * k), 1},
	}
	vk.CmdCopyImageToBuffer(cmd, g.img[0], .GENERAL, g.move_tmp.buf, 1, &r)
	core.vk_barrier(cmd)
	r.imageOffset = {dx * k, dy * k, 0}
	vk.CmdCopyBufferToImage(cmd, g.move_tmp.buf, g.img[0], .GENERAL, 1, &r)
	core.vk_barrier(cmd)
	g.submits += 1
	core.vk_submit(cmd, g.fence, 0, 0)
	fence := g.fence
	core.vk_check(vk.WaitForFences(core.vkc.device, 1, &fence, true, max(u64)), "vkWaitForFences")
	for i in 0 ..< len(stale) {
		g.dev_ok[i] |= stale[i] | dst[i]
		g.dev_new[i] |= dst[i]
	}
}

// Whether vk_fill fills on the device.
vk_fills :: proc() -> bool {
	t := &targets[1]
	return target_count == 2 && t.vk && !vk_passing(t)
}

// Fill VRAM area x, y, w x h (wrapping) of the hi-res target on the device
// (fill_rect): its main picture with c, or row by row with rows (target
// rows from the top); with doors the door tags to DOOR_CLEAR and walk to
// walk. False when the CPU must fill the stage instead (a pass draws into
// its own buffer).
vk_fill :: proc(x, y, w, h: i32, c: u32, rows: []u32, doors: bool, walk: u16) -> bool {
	g := &gpu_vk
	t := &targets[1]
	if !vk_fills() || w <= 0 || h <= 0 {
		return false
	}
	k := t.scale
	// The area in target pixels, cut where it wraps.
	ax, ay := wrap(x * k, t.w), wrap(y * k, t.h)
	fw, fh := min(w * k, t.w), min(h * k, t.h)
	cuts: [4][4]i32 // x0, y0, x1, y1
	from: [4]i32 // the row of rows at each cut's y0
	nc := 0
	hs := [2][3]i32{{ay, min(fh, t.h - ay), 0}, {0, fh - min(fh, t.h - ay), min(fh, t.h - ay)}}
	ws := [2][2]i32{{ax, min(fw, t.w - ax)}, {0, fw - min(fw, t.w - ax)}}
	tiles: Vk_Tiles
	for py in hs {
		for px in ws {
			if px.y > 0 && py.y > 0 {
				cuts[nc] = {px.x, py.x, px.x + px.y, py.x + py.y}
				from[nc] = py.z
				m := vk_tiles(t, px.x, py.x, px.x + px.y, py.x + py.y)
				for r, i in m {
					tiles[i] |= r
				}
				nc += 1
			}
		}
	}
	g.submits += 1
	cmd := g.cmd
	core.vk_begin(cmd, g.fence)
	stale := tiles
	for &r, i in stale {
		r &~= g.dev_ok[i]
	}
	vk_copy_tiles(t, &stale, true)
	core.vk_barrier(cmd)
	vk_uploads(t)
	core.vk_barrier(cmd)
	// Each plane in turn. The stage's VK_PASS plane is scratch (but in a
	// pass). With blits: each cut's first column written there by the CPU,
	// a value per row, copied in and stretched across the cut, a few
	// commands however many rows differ (the backdrop's).
	scratch := vk.DeviceSize(VK_PASS) * vk.DeviceSize(len(t.rgb))
	for plane in 0 ..< (doors ? 3 : 1) {
		if !g.fill_blit {
			break
		}
		planes := VK_IMAGES
		size := planes[plane].y
		clear(&g.up_regions)
		off := 0
		for c4, ci in cuts[:nc] {
			col := g.stage.ptr[int(scratch) + off:]
			for j in 0 ..< int(c4.w - c4.y) {
				v := plane == 0 ? (rows != nil ? rows[int(from[ci]) + j] : c) : plane == 1 ? u32(walk) : 0xff
				switch size {
				case 4:
					(^u32)(&col[j * 4])^ = v
				case 2:
					(^u16)(&col[j * 2])^ = u16(v)
				case:
					col[j] = u8(v)
				}
			}
			append(&g.up_regions, vk.BufferImageCopy {
				bufferOffset = scratch + vk.DeviceSize(off),
				imageSubresource = {aspectMask = {.COLOR}, layerCount = 1},
				imageOffset = {c4.x, c4.y, 0},
				imageExtent = {1, u32(c4.w - c4.y), 1},
			})
			off = (off + int(c4.w - c4.y) * size + 3) &~ 3
		}
		vk.CmdCopyBufferToImage(cmd, g.stage.buf, g.img[plane], .GENERAL, u32(len(g.up_regions)), &g.up_regions[0])
		core.vk_barrier(cmd)
		for c4 in cuts[:nc] {
			if c4.z - c4.x < 2 {
				continue
			}
			b := vk.ImageBlit {
				srcSubresource = {aspectMask = {.COLOR}, layerCount = 1},
				srcOffsets     = {{c4.x, c4.y, 0}, {c4.x + 1, c4.w, 1}},
				dstSubresource = {aspectMask = {.COLOR}, layerCount = 1},
				dstOffsets     = {{c4.x + 1, c4.y, 0}, {c4.z, c4.w, 1}},
			}
			vk.CmdBlitImage(cmd, g.img[plane], .GENERAL, g.img[plane], .GENERAL, 1, &b, .NEAREST)
		}
		core.vk_barrier(cmd)
	}
	for plane in 0 ..< (doors ? 3 : 1) {
		if g.fill_blit {
			break
		}
		planes := VK_IMAGES
		size := vk.DeviceSize(planes[plane].y)
		clear(&g.up_regions)
		off := vk.DeviceSize(0)
		for c4, ci in cuts[:nc] {
			yy := c4.y
			for yy < c4.w {
				v := plane == 0 ? c : plane == 1 ? u32(walk) * 0x10001 : 0xffffffff
				end := c4.w
				if rows != nil && plane == 0 {
					v = rows[from[ci] + yy - c4.y]
					end = yy + 1
					for end < c4.w && rows[from[ci] + end - c4.y] == v {
						end += 1
					}
				}
				bytes := (vk.DeviceSize((c4.z - c4.x) * (end - yy)) * size + 3) &~ 3
				vk.CmdFillBuffer(cmd, g.stage.buf, scratch + off, bytes, v)
				append(&g.up_regions, vk.BufferImageCopy {
					bufferOffset = scratch + off,
					imageSubresource = {aspectMask = {.COLOR}, layerCount = 1},
					imageOffset = {c4.x, yy, 0},
					imageExtent = {u32(c4.z - c4.x), u32(end - yy), 1},
				})
				off += bytes
				yy = end
			}
		}
		core.vk_barrier(cmd)
		vk.CmdCopyBufferToImage(cmd, g.stage.buf, g.img[plane], .GENERAL, u32(len(g.up_regions)), &g.up_regions[0])
		core.vk_barrier(cmd)
	}
	for r, i in tiles {
		g.dev_ok[i] |= r
		g.dev_new[i] |= r
	}
	core.vk_submit(cmd, g.fence, 0, 0)
	fence := g.fence
	core.vk_check(vk.WaitForFences(core.vkc.device, 1, &fence, true, max(u64)), "vkWaitForFences")
	return true
}

// Send the whole pack to the device's copy, through a host buffer a chunk
// at a time, and wait: when it is loaded or dropped, not per frame.
@(private = "file")
vk_pack_upload :: proc() {
	g := &gpu_vk
	n := max(len(tex_pack.words), 1)
	dev := core.vkc.device
	core.vk_check(vk.DeviceWaitIdle(dev), "vkDeviceWaitIdle")
	if n > g.pack_cap {
		vk_buf_free(&g.pack)
		g.pack = core.vk_buf_create(n * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL})
		g.pack_cap = n
	}
	clear(&g.pack_patches)
	CHUNK :: 16 << 20 // words
	stage := core.vk_buf_create(min(n, CHUNK) * 4, {.TRANSFER_SRC}, {.HOST_VISIBLE, .HOST_COHERENT})
	defer vk_buf_free(&stage)
	zero := [1]u32{0}
	words := len(tex_pack.words) == 0 ? zero[:] : tex_pack.words[:]
	for at := 0; at < len(words); at += CHUNK {
		m := min(CHUNK, len(words) - at)
		copy(([^]u32)(stage.ptr)[:m], words[at:][:m])
		core.vk_begin(g.cmd, g.fence)
		c := vk.BufferCopy{0, vk.DeviceSize(at * 4), vk.DeviceSize(m * 4)}
		vk.CmdCopyBuffer(g.cmd, stage.buf, g.pack.buf, 1, &c)
		core.vk_barrier(g.cmd)
		core.vk_submit(g.cmd, g.fence, 0, 0)
		fence := g.fence
		core.vk_check(vk.WaitForFences(dev, 1, &fence, true, max(u64)), "vkWaitForFences")
		g.up += m * 4
	}
}

// Record the pack's words changed since it went up (pack_check).
@(private = "file")
vk_pack_patches :: proc(cmd: vk.CommandBuffer) {
	g := &gpu_vk
	if len(g.pack_patches) == 0 {
		return
	}
	for &p in g.pack_patches {
		vk.CmdUpdateBuffer(cmd, g.pack.buf, vk.DeviceSize(p[0]) * 4, 4, &p[1])
	}
	clear(&g.pack_patches)
	core.vk_barrier(cmd)
}

// Record the copies of the CPU's pixels (vk_upload) up to the device's main
// picture.
@(private = "file")
vk_uploads :: proc(t: ^Target) {
	g := &gpu_vk
	if !vk_tiles_any(&g.up_tiles) {
		return
	}
	k := t.scale
	at := vk.DeviceSize(VK_IMAGES[0].x) * vk.DeviceSize(len(t.rgb))
	clear(&g.up_regions)
	for tr, ty in g.up_tiles {
		if tr == 0 {
			continue
		}
		for y in i32(ty) * VK_TILE ..< i32(ty + 1) * VK_TILE {
			row := &g.up_px[y]
			x := i32(0)
			for x < VRAM_W {
				if row[x >> 6] == 0 {
					x = (x >> 6 + 1) << 6
					continue
				}
				if row[x >> 6] & (u64(1) << u32(x & 63)) == 0 {
					x += 1
					continue
				}
				x0 := x
				for x < VRAM_W && row[x >> 6] & (u64(1) << u32(x & 63)) != 0 {
					x += 1
				}
				append(&g.up_regions, vk.BufferImageCopy {
					bufferOffset = at + vk.DeviceSize((y * k) * t.w + x0 * k) * 4,
					bufferRowLength = u32(t.w),
					imageSubresource = {aspectMask = {.COLOR}, layerCount = 1},
					imageOffset = {x0 * k, y * k, 0},
					imageExtent = {u32((x - x0) * k), u32(k), 1},
				})
				g.up += int((x - x0) * k * k) * 4
			}
			row^ = {}
		}
	}
	g.up_tiles = {}
	if len(g.up_regions) > 0 {
		vk.CmdCopyBufferToImage(g.cmd, g.stage.buf, g.img[0], .GENERAL, u32(len(g.up_regions)), &g.up_regions[0])
		core.vk_barrier(g.cmd)
	}
}

// Copy the tiles in m back from the device's planes to the stage, and wait.
@(private = "file")
vk_pull :: proc(m: ^Vk_Tiles) {
	g := &gpu_vk
	if !vk_tiles_any(m) {
		return
	}
	core.vk_begin(g.cmd, g.fence)
	// The CPU's pixels first: the stage's are the truth, and the device's
	// replace them.
	vk_uploads(&targets[1])
	vk_copy_tiles(&targets[1], m, false)
	host := vk.MemoryBarrier {
		sType         = .MEMORY_BARRIER,
		srcAccessMask = {.MEMORY_WRITE},
		dstAccessMask = {.HOST_READ},
	}
	vk.CmdPipelineBarrier(g.cmd, {.ALL_COMMANDS}, {.HOST}, {}, 1, &host, 0, nil, 0, nil)
	core.vk_submit(g.cmd, g.fence, 0, 0)
	fence := g.fence
	core.vk_check(vk.WaitForFences(core.vkc.device, 1, &fence, true, max(u64)), "vkWaitForFences")
}

// Empty the device's depth buffer (depth_buffer.odin z_walk_begin, when
// the walk keys wrap): the frame pass reads it where nothing has gone up
// from the stage since, and a word left there by a walk 0xffff walks ago
// would match a key again.
vk_zbuf_clear :: proc() {
	g := &gpu_vk
	if target_count != 2 || !targets[1].vk || g.bufs[3].buf == 0 {
		return
	}
	core.vk_begin(g.cmd, g.fence)
	vk.CmdFillBuffer(g.cmd, g.bufs[3].buf, 0, vk.DeviceSize(vk.WHOLE_SIZE), Z_EMPTY)
	core.vk_barrier(g.cmd)
	g.submits += 1
	core.vk_submit(g.cmd, g.fence, 0, 0)
	fence := g.fence
	core.vk_check(vk.WaitForFences(core.vkc.device, 1, &fence, true, max(u64)), "vkWaitForFences")
}

// The bytes copied to and from the device and the submits since the last
// call.
vk_traffic_take :: proc() -> (up, down, submits: int) {
	g := &gpu_vk
	up, down, submits = g.up, g.down, g.submits
	g.up, g.down, g.submits = 0, 0, 0
	return
}

// An area of the target converted to XRGB8888 (vk_frame): its pixels, a
// row of w each, in buf (host-cached), and its conversion's number.
@(private)
Vk_Frame :: struct {
	buf:     core.Vk_Buf,
	px:      int,
	w:       i32,
	mark:    int,
	// With frames_on_device the conversion goes to dev instead, and buf
	// takes a copy only when the CPU asks for the pixels (host_ok).
	dev:     core.Vk_Buf,
	h:       i32,
	host_ok: bool,
}

// The window shows the conversions from the device (the host's Vulkan
// canvas): they stay there unless the CPU asks for them (vk_frame_take).
frames_on_device: bool

// Where each picture's plane sits in the stage: its offset, in bytes per
// target pixel, and its pixel's size. The images, draw.frag's attachments:
// main (rgb, R32UI), walk (R16UI) and door (R8UI).
@(private = "file")
VK_IMAGES :: [3][2]int{{0, 4}, {16, 2}, {18, 1}}
@(private = "file")
VK_FORMATS :: [3]vk.Format{.R32_UINT, .R16_UINT, .R8_UINT}
// The buffers: the ghost layer's rgb, alpha and z, and the depth buffer.
@(private = "file")
VK_BUFS :: [4][2]int{{8, 4}, {19, 1}, {12, 4}, {4, 4}}
// Main's plane while a pass draws into its own buffer (Pass.hi) in place
// of the target's: the box's rows go through it.
@(private = "file")
VK_PASS :: 20
@(private = "file")
VK_STAGE :: 24

// draw.frag's uniforms (std430).
@(private = "file")
Vk_Draw_Uni :: struct {
	see:   [6][4]f32,
	fog0:  [4]f32,
	fog_c: u32,
	k:     i32,
	size:  [2]f32,
	w:     i32,
	pixel_art: i32,
	// light.odin: scene light and rim strengths, direction toward the light.
	light: f32,
	rim:   f32,
	light_dir: [3]f32,
	// light.odin's point lights: count, strength, the projection (distance,
	// centre, widescreen factor), view position and radius, colour.
	pl_n:   i32,
	pl_k:   f32,
	pl_h:   f32,
	pl_of:  [2]f32,
	pl_wide: f32,
	// Contact shadows' walk key in the depth buffer (0 none).
	ao_key: u32,
	// The lava's glow (light.odin lava_glow, 0 off).
	lava:   f32,
	// Sprite relief (light.odin sprite_relief, 0 off).
	relief: f32,
	pl_pos: [POINT_LIGHTS][4]f32,
	pl_col: [POINT_LIGHTS][4]f32,
	pl_scr: [POINT_LIGHTS][4]f32,
	// The lantern on screen (PS1 pixels from the drawing offset), its
	// reach there and strength (w 0 none), for the sprite relief.
	lamp_scr: [4]f32,
	// Sun blocked (light.odin sun_occlusion): strength (0 off), the
	// projection (distance, centre), widescreen factor.
	occ: [4]f32,
	occ_wide: [4]f32,
}
// std430 puts draw_pc.glsl's vec4 arrays on 16 bytes.
#assert(offset_of(Vk_Draw_Uni, pl_pos) == 192)

// frame.comp's and bloom.comp's uniforms (shaders/frame_pc.glsl).
@(private = "file")
Vk_Frame_Uni :: struct {
	area, size_k, fx, dof, vig: [4]i32,
	grade:                      [4][4]i32,
	hd, crt:                    [4]i32,
	// God rays (strength, their origin x, y in area pixels) and the heat
	// haze's strength (post.odin Post.rays, rays_at, haze).
	rays:                       [4]i32,
	// The sky rays' strength and slope (post.odin Post.sky, sky_slope).
	sky:                        [4]i32,
	// The sky's beams (post.odin Post.beams, beam_w).
	beams:                      [SKY_BEAMS][4]i32,
	beam_w:                     [SKY_BEAMS / 4][4]i32,
	// Cloud shadows: strength (x), and the screen-to-ground map by rows.
	clouds:                     [4]i32,
	ground:                     [3][4]f32,
	// World per pixel (post.odin Post.world) and the lantern's place
	// (x, y, z; w 1 when the world map holds).
	world:                      [3][4]f32,
	lamp:                       [4]f32,
	// The see-through focus on screen, its hole's radius, its depth.
	focus:                      [4]f32,
	// Forests: the crowns' shadows and the falling leaves (256ths).
	forest:                     [4]i32,
	// Scenery shadows (light.odin scenery_shadows): strength (0 off), the
	// projection's distance on the area's scale and its centre there.
	scen:                       [4]f32,
	// Toward the sun in view space, and the widescreen factor.
	sun_dir:                    [4]f32,
}

// frame.comp's and bloom.comp's push constants (shaders/frame_pc.glsl).
@(private = "file")
Vk_Frame_Push :: struct {
	rgb, src, dst, glow, blur, px, bright, uni: vk.DeviceAddress,
	// The depth buffer (contact shadows' depths, ao_key).
	zbuf:                                       vk.DeviceAddress,
	stage, every:                               i32,
}

// draw.vert's and draw.frag's push constants (shaders/draw_pc.glsl).
@(private = "file")
Vk_Draw_Push :: struct {
	prims, ports, order, vram:              vk.DeviceAddress,
	ghost_rgb, ghost_a, ghost_z, zbuf, uni: vk.DeviceAddress,
	pack:                                   vk.DeviceAddress,
	zpass, tags:                            i32,
}

@(private = "file")
HOST :: vk.MemoryPropertyFlags{.HOST_VISIBLE, .HOST_COHERENT}
@(private = "file")
CACHED :: vk.MemoryPropertyFlags{.HOST_VISIBLE, .HOST_COHERENT, .HOST_CACHED}

// The window's instance extensions and its surface's maker, set by the host
// when the window can show the device's pictures itself (its canvas).
vk_window_exts: []cstring
vk_make_surface: proc(instance: vk.Instance) -> vk.SurfaceKHR

// Make the instance, device and pipelines: false, reported, with nothing
// left made, when there is no device that will do; a later failure ends
// the game (core's helpers).
@(private)
vk_init :: proc() -> bool {
	g := &gpu_vk
	want := core.env("VK_INTERLOCK") == "1"
	if !core.vk_instance(vk_window_exts) {
		return false
	}
	if vk_make_surface != nil {
		core.vkc.surface = vk_make_surface(core.vkc.instance)
	}
	if !core.vk_device(pixel_interlock = false, want_interlock = want) {
		return false
	}
	if !core.vkc.local_read || !core.vkc.wide {
		fmt.eprintln(core.ENV_PREFIX + "GPU=vk: the device lacks dynamic rendering local read or 64-bit shader arithmetic")
		core.vk_release()
		return false
	}
	g.interlock = core.vkc.interlock
	for f in VK_FORMATS {
		fp: vk.FormatProperties
		vk.GetPhysicalDeviceFormatProperties(core.vkc.phys, f, &fp)
		if .STORAGE_IMAGE not_in fp.optimalTilingFeatures {
			g.interlock = false
		}
	}
	levels.single = g.interlock
	g.fill_blit = true
	for f in VK_FORMATS {
		fp: vk.FormatProperties
		vk.GetPhysicalDeviceFormatProperties(core.vkc.phys, f, &fp)
		if fp.optimalTilingFeatures & {.BLIT_SRC, .BLIT_DST} != {.BLIT_SRC, .BLIT_DST} {
			g.fill_blit = false
		}
	}
	dev := core.vkc.device
	binds: [len(VK_IMAGES)]vk.DescriptorSetLayoutBinding
	for &b, i in binds {
		b = {
			binding         = u32(i),
			descriptorType  = g.interlock ? .STORAGE_IMAGE : .INPUT_ATTACHMENT,
			descriptorCount = 1,
			stageFlags      = {.FRAGMENT},
		}
	}
	linfo := vk.DescriptorSetLayoutCreateInfo {
		sType        = .DESCRIPTOR_SET_LAYOUT_CREATE_INFO,
		bindingCount = g.interlock ? len(binds) : 1,
		pBindings    = &binds[0],
	}
	core.vk_check(vk.CreateDescriptorSetLayout(dev, &linfo, nil, &g.set_layout), "vkCreateDescriptorSetLayout")
	size := vk.DescriptorPoolSize {
		type            = binds[0].descriptorType,
		descriptorCount = linfo.bindingCount,
	}
	pinfo := vk.DescriptorPoolCreateInfo {
		sType         = .DESCRIPTOR_POOL_CREATE_INFO,
		maxSets       = 1,
		poolSizeCount = 1,
		pPoolSizes    = &size,
	}
	core.vk_check(vk.CreateDescriptorPool(dev, &pinfo, nil, &g.pool), "vkCreateDescriptorPool")
	ainfo := vk.DescriptorSetAllocateInfo {
		sType              = .DESCRIPTOR_SET_ALLOCATE_INFO,
		descriptorPool     = g.pool,
		descriptorSetCount = 1,
		pSetLayouts        = &g.set_layout,
	}
	core.vk_check(vk.AllocateDescriptorSets(dev, &ainfo, &g.set), "vkAllocateDescriptorSets")
	sets := [1]vk.DescriptorSetLayout{g.set_layout}
	g.layout = core.vk_layout_create({.VERTEX, .FRAGMENT}, size_of(Vk_Draw_Push), sets[:])
	ALL :: vk.ColorComponentFlags{.R, .G, .B, .A}
	formats := VK_FORMATS
	for tag in 0 ..< 2 {
		if g.interlock {
			g.draw[tag] = core.vk_draw_pipeline(#load("shaders/draw.vert.spv"), #load("shaders/draw_lock.frag.spv"), g.layout)
			continue
		}
		masks := [3]vk.ColorComponentFlags{ALL, tag == 1 ? ALL : {}, tag == 1 ? ALL : {}}
		g.draw[tag] = core.vk_draw_pipeline(#load("shaders/draw.vert.spv"), #load("shaders/draw.frag.spv"), g.layout, formats[:], masks[:])
	}
	g.frame_layout = core.vk_layout_create({.COMPUTE}, size_of(Vk_Frame_Push))
	g.frame_pipe = core.vk_compute_pipeline(#load("shaders/frame.comp.spv"), g.frame_layout)
	g.bloom_pipe = core.vk_compute_pipeline(#load("shaders/bloom.comp.spv"), g.frame_layout)
	for i in 0 ..< 2 {
		g.glow[i] = core.vk_buf_create(VRAM_W * VRAM_H * 4, {.STORAGE_BUFFER}, {.DEVICE_LOCAL})
		g.blur[i] = core.vk_buf_create(VRAM_W * VRAM_H * 4, {.STORAGE_BUFFER}, {.DEVICE_LOCAL})
	}
	g.frame_uni = core.vk_buf_create(size_of(Vk_Frame_Uni), {.STORAGE_BUFFER}, HOST)
	g.frame_lit = core.vk_buf_create(size_of(u32) * FRAME_LIT_WORDS, {.STORAGE_BUFFER}, HOST)
	g.cmd, g.fence = core.vk_cmd_create()
	g.prims = core.vk_buf_create(size_of(prim_queue.prims), {.STORAGE_BUFFER}, HOST)
	g.ports = core.vk_buf_create(size_of(prim_queue.portals), {.STORAGE_BUFFER}, HOST)
	g.order = core.vk_buf_create(size_of(prim_queue.order), {.STORAGE_BUFFER}, HOST)
	// VRAM, then the replacement maps (replace.odin).
	g.vram = core.vk_buf_create(size_of(vram) + REPLACE_WORDS * 4, {.STORAGE_BUFFER}, HOST)
	g.uni = core.vk_buf_create(size_of(Vk_Draw_Uni), {.STORAGE_BUFFER}, HOST)
	// On the device: the draws read the pictures' texels from it.
	g.pack = core.vk_buf_create(16, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL})
	g.pack_cap = 4
	tex_pack.dirty = true
	g.shadow = new([VRAM_W * VRAM_H]u16)
	g.shadow^ = vram
	mem.copy(g.vram.ptr, &vram[0], size_of(vram))
	g.on = true
	fmt.eprintln(core.ENV_PREFIX + "GPU: vk (hi-res target drawn and converted on Vulkan)")
	fmt.eprintln(core.ENV_PREFIX + "GPU=vk:", g.interlock ? "pixel interlock, one level a queue" : "draw levels (no pixel interlock)")
	return true
}

@(private = "file")
vk_view_create :: proc(img: vk.Image, format: vk.Format) -> (v: vk.ImageView) {
	info := vk.ImageViewCreateInfo {
		sType = .IMAGE_VIEW_CREATE_INFO,
		image = img,
		viewType = .D2,
		format = format,
		subresourceRange = {aspectMask = {.COLOR}, levelCount = 1, layerCount = 1},
	}
	core.vk_check(vk.CreateImageView(core.vkc.device, &info, nil, &v), "vkCreateImageView")
	return
}

@(private = "file")
vk_buf_free :: proc(b: ^core.Vk_Buf) {
	vk.DestroyBuffer(core.vkc.device, b.buf, nil)
	vk.FreeMemory(core.vkc.device, b.mem, nil)
	b^ = {}
}

// Plane `at` (an offset of VK_IMAGES' or VK_BUFS') of an n-pixel stage.
@(private = "file")
vk_plane :: proc($T: typeid, at, n: int) -> []T {
	return ([^]T)(&gpu_vk.stage.ptr[at * n])[:n]
}

// Give target t (the hi-res one, just made) its images and buffers, the
// images in the general layout from then on, and its planes (pixels,
// walk, door, ghost layer and depth buffer) in the stage.
@(private)
vk_target_make :: proc(t: ^Target) {
	g := &gpu_vk
	USAGE :: vk.ImageUsageFlags{.COLOR_ATTACHMENT, .INPUT_ATTACHMENT, .TRANSFER_SRC, .TRANSFER_DST}
	w, h := u32(t.w), u32(t.h)
	n := int(t.w * t.h)
	for f, i in VK_FORMATS {
		g.img[i], g.mem[i] = core.vk_image_create(w, h, f, g.interlock ? USAGE + {.STORAGE} : USAGE)
		g.view[i] = vk_view_create(g.img[i], f)
	}
	BUF :: vk.BufferUsageFlags{.STORAGE_BUFFER, .TRANSFER_SRC, .TRANSFER_DST}
	for b, i in VK_BUFS {
		g.bufs[i] = core.vk_buf_create(n * b.y, BUF, {.DEVICE_LOCAL})
	}
	g.stage = core.vk_buf_create(n * VK_STAGE, {.TRANSFER_SRC, .TRANSFER_DST}, CACHED)
	// Zeroed, as make's planes are: new memory's contents are undefined.
	mem.zero(g.stage.ptr, n * VK_STAGE)
	g.rows = make([]vk.BufferCopy, t.h)
	g.dev_new, g.dev_ok = {}, {}
	g.frame_rgb = core.vk_buf_create(n * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL})
	g.copies = make([]vk.BufferCopy, 2 * t.h)
	t.rgb = vk_plane(u32, VK_IMAGES[0].x, n)
	t.walk = vk_plane(u16, VK_IMAGES[1].x, n)
	t.door = vk_plane(u8, VK_IMAGES[2].x, n)
	gh := &t.ghost
	gh.rgb = vk_plane(u32, VK_BUFS[0].x, n)
	gh.alpha = vk_plane(u8, VK_BUFS[1].x, n)
	gh.z = vk_plane(f32, VK_BUFS[2].x, n)
	t.zbuf = vk_plane(u32, VK_BUFS[3].x, n)
	imgs: [len(VK_IMAGES)]vk.DescriptorImageInfo
	for v, i in g.view {
		imgs[i] = {imageView = v, imageLayout = .GENERAL}
	}
	write := vk.WriteDescriptorSet {
		sType           = .WRITE_DESCRIPTOR_SET,
		dstSet          = g.set,
		dstBinding      = 0,
		descriptorCount = g.interlock ? len(imgs) : 1,
		descriptorType  = g.interlock ? .STORAGE_IMAGE : .INPUT_ATTACHMENT,
		pImageInfo      = &imgs[0],
	}
	vk.UpdateDescriptorSets(core.vkc.device, 1, &write, 0, nil)
	core.vk_begin(g.cmd, g.fence)
	bars: [len(VK_IMAGES)]vk.ImageMemoryBarrier
	for im, i in g.img {
		bars[i] = {
			sType = .IMAGE_MEMORY_BARRIER,
			dstAccessMask = {.MEMORY_READ, .MEMORY_WRITE},
			oldLayout = .UNDEFINED,
			newLayout = .GENERAL,
			srcQueueFamilyIndex = vk.QUEUE_FAMILY_IGNORED,
			dstQueueFamilyIndex = vk.QUEUE_FAMILY_IGNORED,
			image = im,
			subresourceRange = {aspectMask = {.COLOR}, levelCount = 1, layerCount = 1},
		}
	}
	vk.CmdPipelineBarrier(g.cmd, {.TOP_OF_PIPE}, {.ALL_COMMANDS}, {}, 0, nil, 0, nil, len(bars), &bars[0])
	core.vk_submit(g.cmd, g.fence, 0, 0)
}

// Free target t's images, buffers and with the stage its planes.
@(private)
vk_target_drop :: proc(t: ^Target) {
	g := &gpu_vk
	dev := core.vkc.device
	vk.DeviceWaitIdle(dev)
	for i in 0 ..< len(VK_IMAGES) {
		vk.DestroyImageView(dev, g.view[i], nil)
		vk.DestroyImage(dev, g.img[i], nil)
		vk.FreeMemory(dev, g.mem[i], nil)
	}
	for &b in g.bufs {
		vk_buf_free(&b)
	}
	vk_buf_free(&g.stage)
	vk_buf_free(&g.frame_rgb)
	for &b in g.kept {
		if b.buf != 0 {
			vk_buf_free(&b)
		}
	}
	g.kept = {}
	delete(g.rows)
	delete(g.copies)
	g.rows, g.copies = nil, nil
	g.img, g.view, g.mem = {}, {}, {}
	g.dev_new, g.dev_ok, g.up_tiles = {}, {}, {}
	if g.up_px != nil {
		g.up_px^ = {}
	}
}

// Whether target t's pixels are a pass's buffer, not its plane in the stage
// (which then keeps the picture saved for the pass).
@(private = "file")
vk_passing :: proc(t: ^Target) -> bool {
	return rawptr(raw_data(t.rgb)) != &gpu_vk.stage.ptr[VK_IMAGES[0].x * len(t.rgb)]
}

// The box's rows of a pass's buffer (vk_passing) to VK_PASS's plane
// (to = true) or back.
@(private = "file")
vk_pass_rows :: proc(t: ^Target, x0, y0, x1, y1: i32, to: bool) {
	plane := vk_plane(u32, VK_PASS, len(t.rgb))
	for y in y0 ..< y1 {
		row := int(y * t.w)
		a, b := plane[row + int(x0):row + int(x1)], t.rgb[row + int(x0):row + int(x1)]
		if to {
			copy(a, b)
		} else {
			copy(b, a)
		}
	}
}

// Copy the box between the planes and the drawn pictures: to them
// (to = true) or back.
@(private = "file")
vk_copy :: proc(t: ^Target, x0, y0, x1, y1: i32, to: bool) {
	g := &gpu_vk
	n := vk.DeviceSize(t.w * t.h)
	rows := g.rows[:y1 - y0]
	bufs, imgs := VK_BUFS, VK_IMAGES
	moved := int((x1 - x0) * (y1 - y0)) * VK_STAGE
	if to {
		g.up += moved
	} else {
		g.down += moved
	}
	for buf, i in g.bufs {
		at, size := vk.DeviceSize(bufs[i].x) * n, vk.DeviceSize(bufs[i].y)
		for &r, j in rows {
			px := vk.DeviceSize((y0 + i32(j)) * t.w + x0)
			r = {at + px * size, px * size, vk.DeviceSize(x1 - x0) * size}
			if !to {
				r.srcOffset, r.dstOffset = r.dstOffset, r.srcOffset
			}
		}
		if to {
			vk.CmdCopyBuffer(g.cmd, g.stage.buf, buf.buf, u32(len(rows)), &rows[0])
		} else {
			vk.CmdCopyBuffer(g.cmd, buf.buf, g.stage.buf, u32(len(rows)), &rows[0])
		}
	}
	for img, i in g.img {
		at, size := vk.DeviceSize(imgs[i].x) * n, vk.DeviceSize(imgs[i].y)
		if i == 0 && vk_passing(t) {
			at = VK_PASS * n
		}
		r := vk.BufferImageCopy {
			bufferOffset = at + vk.DeviceSize(y0 * t.w + x0) * size,
			bufferRowLength = u32(t.w),
			imageSubresource = {aspectMask = {.COLOR}, layerCount = 1},
			imageOffset = {x0, y0, 0},
			imageExtent = {u32(x1 - x0), u32(y1 - y0), 1},
		}
		if to {
			vk.CmdCopyBufferToImage(g.cmd, g.stage.buf, img, .GENERAL, 1, &r)
		} else {
			vk.CmdCopyImageToBuffer(g.cmd, img, .GENERAL, g.stage.buf, 1, &r)
		}
	}
}

// Upload the VRAM cells the queued draws read (raster.reads) that changed
// since last uploaded: the GPU's copy is idle between
// submits (vk_target_submit waits for each), so they go straight into it.
// Put the queue's read cells under VRAM area x, y, w x h on the device
// now, as they stand, before a VRAM draw writes them (raster_queue's
// Vram_War): the queue's draws then need not be drawn first. False when
// the queue is not the device's (a pass). The read cells are none VRAM's
// queued draws write (raster_queue keeps them apart), so they are final.
vk_freeze :: proc(x, y, w, h: i32) -> bool #no_bounds_check {
	g := &gpu_vk
	if !gpu_vk.on || vk_passing(&targets[1]) {
		return false
	}
	gpu := ([^]u16)(g.vram.ptr)
	box: Cells
	cells_add(&box, x, y, w, h)
	for cy in 0 ..< i32(len(Cells)) {
		row := box[cy] & raster.reads[cy] &~ raster.frozen[cy]
		raster.frozen[cy] |= row
		for row != 0 {
			a := i32(intrinsics.count_trailing_zeros(row))
			run := i32(intrinsics.count_trailing_zeros(~(row >> u32(a))))
			row &~= (~u128(0) >> u32(128 - run)) << u32(a)
			cx, cw := a * 8, run * 8
			for vy in cy * 8 ..< cy * 8 + 8 {
				i := vy * VRAM_W + cx
				copy(g.shadow[i:][:cw], vram[i:][:cw])
				mem.copy(&gpu[i], &vram[i], int(cw) * 2)
			}
		}
	}
	return true
}

@(private = "file")
vk_vram_sync :: proc() #no_bounds_check {
	g := &gpu_vk
	gpu := ([^]u16)(g.vram.ptr)
	if tex_pack.dirty {
		vk_pack_upload()
		tex_pack.dirty = false
	}
	pack_check(proc(at: int, v: u32) {
		append(&gpu_vk.pack_patches, [2]u32{u32(at), v})
	}, &raster.reads)
	if replace.dirty {
		maps := ([^]u32)(g.vram.ptr)[VRAM_W * VRAM_H / 2:]
		copy(maps[:len(replace.map_)], replace.map_[:])
		replace.dirty = false
	}
	for cy in 0 ..< i32(len(Cells)) {
		row := raster.reads[cy] &~ raster.frozen[cy]
		for row != 0 {
			a := i32(intrinsics.count_trailing_zeros(row))
			run := i32(intrinsics.count_trailing_zeros(~(row >> u32(a))))
			row &~= (~u128(0) >> u32(128 - run)) << u32(a)
			x, w := a * 8, run * 8
			for y in cy * 8 ..< cy * 8 + 8 {
				i := y * VRAM_W + x
				if mem.compare_ptrs(&vram[i], &g.shadow[i], int(w) * 2) != 0 {
					copy(g.shadow[i:][:w], vram[i:][:w])
					mem.copy(&gpu[i], &vram[i], int(w) * 2)
				}
			}
		}
	}
	raster.frozen = {}
}

// Draw the queue (raster_run, before its read cells are dropped) and wait
// for it: the planes hold what it drew on return.
@(private)

vk_target_submit :: proc() #no_bounds_check {
	g, q := &gpu_vk, &prim_queue
	if q.prim_n == 0 {
		return
	}
	t := &targets[1]
	first, top := queue_order()
	// The box drawn, with the ghost layer's.
	x0, y0, x1, y1 := t.w, t.h, i32(0), i32(0)
	if gh := &t.ghost; gh.lo.x < gh.hi.x && gh.lo.y < gh.hi.y {
		x0, y0, x1, y1 = max(gh.lo.x, 0), max(gh.lo.y, 0), min(gh.hi.x, t.w), min(gh.hi.y, t.h)
	}
	for &p in q.prims[:q.prim_n] {
		x0, y0 = min(x0, max(p.box.x, 0)), min(y0, max(p.box.y, 0))
		x1, y1 = max(x1, min(p.box.z + 1, t.w)), max(y1, min(p.box.w + 1, t.h))
	}
	if x0 >= x1 || y0 >= y1 {
		queue_reset()
		return
	}
	g.submits += 1
	mem.copy(g.prims.ptr, &q.prims[0], q.prim_n * size_of(Gpu_Prim))
	mem.copy(g.order.ptr, &q.order[0], q.prim_n * size_of(i32))
	if q.portal_n > 0 {
		mem.copy(g.ports.ptr, &q.portals[0], q.portal_n * size_of(Gpu_Portal))
	}
	vk_vram_sync()
	s, f := &see_through, &see_fade
	(^Vk_Draw_Uni)(g.uni.ptr)^ = {
		see = {
			{s.h, s.of.x, s.of.y, see.reach2},
			{s.target.x, s.target.y, s.target.z, see.stop},
			{see.across.x, see.across.y, see.across.z, see.drop},
			{f.near[0], f.near[1], f.radius - f.soft, f.radius},
			{f.floor[0], f.floor[1], f.cone_min, 0},
			{f.ghost[0], f.ghost[1], f.sprite_ghost[0], f.sprite_ghost[1]},
		},
		fog0 = {q.fog.near, q.fog.inv, f32(q.fog.most), 0},
		fog_c = q.fog.color,
		k = t.scale,
		size = {f32(t.w), f32(t.h)},
		w = t.w,
		pixel_art = pixel_art,
		light = scene_light,
		rim = sprite_rim + (sprite_rim_soft && sprite_rim > 0 ? 2 : 0),
		light_dir = light_dir(),
		ao_key = ao_key,
		lava = lava_glow(),
		relief = sprite_relief,
	}
	if pn, pp, pcol, pscr := point_lights_now(); pn > 0 {
		u := (^Vk_Draw_Uni)(g.uni.ptr)
		u.pl_n, u.pl_k = pn, point_lights
		u.pl_h, u.pl_of = view_projection()
		u.pl_wide = f32(gte.wide_k)
		u.pl_pos, u.pl_col, u.pl_scr = pp^, pcol^, pscr^
	}
	// The walk's depths: contact shadows' key, or the depth-tested walk's.
	occ_key := ao_key != 0 ? ao_key : see.z_key
	if sun_occl_debug {
		@(static) m: int
		m += 1
		if m % 120 == 1 {fmt.eprintfln("sun_occl submit: k %v key %x ao %x z %x 3d %v sh %v", sun_occlusion, occ_key, ao_key, see.z_key, scene_3d, sprite_shadows)}
	}
	if sun_occlusion > 0 && occ_key != 0 && scene_3d && (sprite_shadows > 0 || sprite_relief > 0 || sprite_rim > 0) {
		u := (^Vk_Draw_Uni)(g.uni.ptr)
		h, of := view_projection()
		if h > 0 {
			u.occ = {sun_occlusion, h, of.x, of.y}
			u.occ_wide = {f32(gte.wide_k), sun_occl_debug ? 1 : 0,
				transmute(f32)z_walk_window(occ_key), 0}
			if sun_occl_debug {
				@(static) n: int
				n += 1
				if n % 60 == 1 {fmt.eprintfln("sun_occl: k %v h %v of %v light %v key %x", sun_occlusion, h, of, light_dir(), occ_key)}
			}
		}
	}
	{
		// The scenery's shade from the point lights (hi_draw pl_occ), with
		// the torch shadows on: the walk's depths' key, 0 for none.
		u := (^Vk_Draw_Uni)(g.uni.ptr)
		u.occ_wide.w = torch_shadows > 0 && occ_key != 0 && scene_3d ? transmute(f32)z_walk_window(occ_key) : 0
	}
	if lv := lamp_view; lv.w > 0 && lv.z > 64 && sprite_relief > 0 {
		u := (^Vk_Draw_Uni)(g.uni.ptr)
		h, of := view_projection()
		if h > 0 {
			// The lamp held at the leader's chest (LAMP_UP view units up
			// the screen); its pool's reach, half the frame pass's
			// LAMP_REACH (world units, twice the view's).
			LAMP_UP :: 80
			LAMP_REACH_VIEW :: 650
			wide := f32(gte.wide_k)
			u.lamp_scr = {of.x + wide * h * lv.x / lv.z, of.y + h * lv.y / lv.z - h * LAMP_UP / lv.z, h * LAMP_REACH_VIEW / lv.z, lv.w}
		}
	}
	push := Vk_Draw_Push {
		prims     = g.prims.addr,
		ports     = g.ports.addr,
		order     = g.order.addr,
		vram      = g.vram.addr,
		ghost_rgb = g.bufs[0].addr,
		ghost_a   = g.bufs[1].addr,
		ghost_z   = g.bufs[2].addr,
		zbuf      = g.bufs[3].addr,
		uni       = g.uni.addr,
		pack      = g.pack.addr,
	}
	cmd := g.cmd
	passing := vk_passing(t)
	if passing {
		vk_pass_rows(t, x0, y0, x1, y1, true)
	}
	core.vk_begin(cmd, g.fence)
	vk_pack_patches(cmd)
	// The box's tiles the device's planes are stale on go up from the
	// stage, and what is drawn stays on the device (vk_host_planes copies
	// it back). A pass's buffer (vk_passing) stands in for the main
	// picture: then the box goes up and comes back whole, and the device's
	// main picture is the pass's after.
	tiles := vk_tiles(t, x0, y0, x1, y1)
	if passing {
		assert(!vk_tiles_any(&g.dev_new), "a pass drawn over planes not copied back")
		vk_copy(t, x0, y0, x1, y1, true)
	} else {
		stale := tiles
		for &r, i in stale {
			r &~= g.dev_ok[i]
		}
		vk_copy_tiles(t, &stale, true)
		core.vk_barrier(cmd)
		vk_uploads(t)
	}
	core.vk_barrier(cmd)
	area := vk.Rect2D{{x0, y0}, {u32(x1 - x0), u32(y1 - y0)}}
	atts: [len(VK_IMAGES)]vk.RenderingAttachmentInfo
	for v, i in g.view {
		atts[i] = {
			sType       = .RENDERING_ATTACHMENT_INFO,
			imageView   = v,
			imageLayout = .GENERAL,
			loadOp      = .LOAD,
			storeOp     = .STORE,
		}
	}
	// With interlock the pictures are storage images: no attachments.
	rinfo := vk.RenderingInfo {
		sType                = .RENDERING_INFO,
		renderArea           = area,
		layerCount           = 1,
		colorAttachmentCount = g.interlock ? 0 : len(atts),
		pColorAttachments    = &atts[0],
	}
	vk.CmdBeginRendering(cmd, &rinfo)
	view := vk.Viewport{0, 0, f32(t.w), f32(t.h), 0, 1}
	vk.CmdSetViewport(cmd, 0, 1, &view)
	vk.CmdSetScissor(cmd, 0, 1, &area)
	vk.CmdBindDescriptorSets(cmd, .GRAPHICS, g.layout, 0, 1, &g.set, 0, nil)
	// What a level drew is seen by the next, at the same pixel.
	bar := vk.MemoryBarrier2 {
		sType         = .MEMORY_BARRIER_2,
		srcStageMask  = {.FRAGMENT_SHADER, .COLOR_ATTACHMENT_OUTPUT},
		srcAccessMask = {.SHADER_STORAGE_WRITE, .COLOR_ATTACHMENT_WRITE},
		dstStageMask  = {.FRAGMENT_SHADER, .COLOR_ATTACHMENT_OUTPUT},
		dstAccessMask = {.SHADER_STORAGE_READ, .SHADER_STORAGE_WRITE, .INPUT_ATTACHMENT_READ, .COLOR_ATTACHMENT_READ, .COLOR_ATTACHMENT_WRITE},
	}
	dep := vk.DependencyInfo {
		sType              = .DEPENDENCY_INFO,
		dependencyFlags    = {.BY_REGION},
		memoryBarrierCount = 1,
		pMemoryBarriers    = &bar,
	}
	STAGES :: vk.ShaderStageFlags{.VERTEX, .FRAGMENT}
	for lv in 1 ..= top {
		n := first[lv + 1] - first[lv]
		if n == 0 {
			continue
		}
		vk.CmdPipelineBarrier2(cmd, &dep)
		vk.CmdBindPipeline(cmd, .GRAPHICS, g.draw[levels.depth[lv] ? 1 : 0])
		push.tags = i32(levels.depth[lv])
		// With interlock depths are laid as drawn (hi_draw.glsl).
		if levels.z[lv] && g.interlock {
			levels.z[lv] = false
		}
		if levels.z[lv] {
			levels.z[lv] = false
			push.zpass = 1
			vk.CmdPushConstants(cmd, g.layout, STAGES, 0, size_of(push), &push)
			vk.CmdDraw(cmd, u32(n * 6), 1, u32(first[lv] * 6), 0)
			vk.CmdPipelineBarrier2(cmd, &dep)
			push.zpass = 0
		}
		vk.CmdPushConstants(cmd, g.layout, STAGES, 0, size_of(push), &push)
		vk.CmdDraw(cmd, u32(n * 6), 1, u32(first[lv] * 6), 0)
	}
	vk.CmdEndRendering(cmd)
	core.vk_barrier(cmd)
	if passing {
		vk_copy(t, x0, y0, x1, y1, false)
		g.dev_ok = {}
	} else {
		for r, i in tiles {
			g.dev_ok[i] |= r
			g.dev_new[i] |= r
		}
	}
	host := vk.MemoryBarrier {
		sType         = .MEMORY_BARRIER,
		srcAccessMask = {.MEMORY_WRITE},
		dstAccessMask = {.HOST_READ},
	}
	vk.CmdPipelineBarrier(cmd, {.ALL_COMMANDS}, {.HOST}, {}, 1, &host, 0, nil, 0, nil)
	core.vk_submit(cmd, g.fence, 0, 0)
	fence := g.fence
	core.vk_check(vk.WaitForFences(core.vkc.device, 1, &fence, true, max(u64)), "vkWaitForFences")
	if passing {
		vk_pass_rows(t, x0, y0, x1, y1, false)
	}
	// The shader marks glowing pixels in the picture only: mark the tiles
	// (bloom_mark) under every additive glowing primitive, which
	// bloom_prepare clears again where none was drawn.
	sh := VK_TILE * t.scale
	for &p in q.prims[:q.prim_n] {
		f := transmute(Gpu_Flags)p.h.x
		if .Glow not_in f || .Semi not_in f || (p.m.x >> 2) & 3 != 1 {
			continue
		}
		for ty in max(p.box.y, 0) / sh ..= min(p.box.w, t.h - 1) / sh {
			for tx in max(p.box.x, 0) / sh ..= min(p.box.z, t.w - 1) / sh {
				glow_tiles[ty][tx] = true
			}
		}
	}
	queue_reset()
}

// Convert the target's picture over the area (target pixels, wrapping) to
// XRGB8888 (convert_area) in frame slot `slot`, and wait
// for it: the planes are read as they stand after raster_sync.
@(private)
vk_frame :: proc(slot: int, x, y, w, h: i32) {
	g := &gpu_vk
	t := shown_target()
	f := &g.frames[slot]
	assert(t.vk, "a Vulkan conversion of a target not on the device")
	assert(w > 0 && h > 0 && w <= t.w && h <= t.h, "conversion area outside the target")
	raster_flush()
	passing := vk_passing(t)
	px := int(w * h)
	if f.buf.size < px * 4 {
		if f.buf.buf != 0 {
			vk_buf_free(&f.buf)
		}
		f.buf = core.vk_buf_create(px * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, CACHED)
	}
	if frames_on_device && f.dev.size < px * 4 {
		vk.DeviceWaitIdle(core.vkc.device)
		if f.dev.buf != 0 {
			vk_buf_free(&f.dev)
		}
		f.dev = core.vk_buf_create(px * 4, {.STORAGE_BUFFER, .TRANSFER_SRC}, {.DEVICE_LOCAL})
	}
	f.px, f.w, f.h, f.mark = px, w, h, g.marks
	f.host_ok = !frames_on_device
	g.marks += 1
	post := post_now()
	if post.rays > 0 {
		post.rays_at = rays_origin(w, h)
	}
	if post.sky > 0 {
		post.sky_slope = sky_slope()
	}
	cols: [4][4]i32
	for j in 0 ..< 3 {
		cols[j] = {post.grade.m[0][j], post.grade.m[1][j], post.grade.m[2][j], 0}
	}
	cols[3] = {post.grade.add[0], post.grade.add[1], post.grade.add[2], 0}
	// The depths the frame pass reads: the contact shadows' walk, or for the
	// world per pixel a walk drawing with depth (see.z_key) when there is
	// none.
	// The scenery's own shadow marches over these depths too (frame.comp
	// scen_shade), so it asks for them as well.
	scen_on := scenery_shadows > 0 && scene_3d
	zk := post.ao > 0 || post.world_on || scen_on ? frame_z_key : 0
	// The frame pass measures the screen in PS1 pixels of a 240-high
	// picture from the area's centre; the projection (light.odin
	// view_projection) is in PS1 pixels from the drawing offset, which is
	// the area's own origin. Both are taken to the first.
	scen, sun: [4]f32
	if scen_on && zk != 0 {
		ph, pof := view_projection()
		if ph > 0 {
			sc := f32(t.scale) * 240 / f32(h)
			scen = {scenery_shadows, sc * ph,
				sc * (pof.x - f32(w) / (2 * f32(t.scale))),
				sc * (pof.y - f32(h) / (2 * f32(t.scale)))}
			d := light_dir()
			sun = {d.x, d.y, d.z, f32(gte.wide_k)}
		}
	}
	if world_debug && cpu.vblanks() % 60 == 0 {
		fmt.eprintfln("world: ao_key %x z_key %x frame_z_key %x ao %d world %v targets %d scene_3d %v", ao_key, see.z_key, frame_z_key, post.ao, post.world_on, target_count, scene_3d)
	}
	(^Vk_Frame_Uni)(g.frame_uni.ptr)^ = {
		area   = {x, y, w, h},
		size_k = {t.w, t.h, t.scale, i32(zk >> 16)},
		fx     = {i32(bloom_effects), BLOOM_GAIN, i32(post.grade.on), i32(g.band_prev[0])},
		dof    = {post.focus, DOF_BAND, DOF_RAMP, i32(g.band_prev[1])},
		vig    = {i32(post.vignette) | (world_map && gte.wide_k < 1 ? 2 : 0), VIGNETTE_FROM, VIGNETTE_MOST, sharpen},
		grade  = cols,
		hd     = {post.tilt, post.glow, post.motes, i32(cpu.vblanks() & 0x3fffffff)},
		crt    = {post.scan, post.mask, i32(post.aa) | (crt_selective ? 2 : 0), post.ao},
		rays   = {post.rays, post.rays_at.x, post.rays_at.y, post.haze},
		sky    = {post.sky, post.sky_slope, post.sky_dim, post.sky_cave ? 1 : 0},
		beams  = post.beams,
		beam_w = transmute([SKY_BEAMS / 4][4]i32)post.beam_w,
		clouds = {post.clouds, post.lamp, i32(post.lamp_at.x), i32(post.lamp_at.z)},
		world  = post.world,
		focus  = post.focus_scr,
		forest = {post.canopy, post.leaves, post.water, 0},
		scen   = scen,
		sun_dir = sun,
		lamp   = {post.lamp_at.x, post.lamp_at.y, post.lamp_at.z, post.world_on ? 1 : 0},
		ground = {{post.ground[0][0], post.ground[0][1], post.ground[0][2], 0}, {post.ground[1][0], post.ground[1][1], post.ground[1][2], 0}, {post.ground[2][0], post.ground[2][1], post.ground[2][2], 0}},
	}
	for i in 0 ..< FRAME_LIT_WORDS {
		intrinsics.volatile_store(&([^]u32)(g.frame_lit.ptr)[i], 0)
	}
	cmd := g.cmd
	core.vk_begin(cmd, g.fence)
	if !passing {
		vk_uploads(t)
	}
	// The area, cut where it wraps, into frame_rgb at the target's own
	// layout: from the device's main picture over the tiles it is the
	// truth on, from the stage over the rest; a pass's buffer (vk_passing)
	// all from the stage, through VK_PASS's plane.
	cuts: [4][4]i32
	nc := 0
	ax, ay := wrap(x, t.w), wrap(y, t.h)
	hs := [2][2]i32{{ay, min(h, t.h - ay)}, {0, h - min(h, t.h - ay)}}
	ws := [2][2]i32{{ax, min(w, t.w - ax)}, {0, w - min(w, t.w - ax)}}
	for cy in hs {
		for cx in ws {
			if cx.y > 0 && cy.y > 0 {
				cuts[nc] = {cx.x, cy.x, cx.x + cx.y, cy.x + cy.y}
				nc += 1
			}
		}
	}
	plane := vk_plane(u32, VK_PASS, len(t.rgb))
	k := VK_TILE * t.scale
	for c in cuts[:nc] {
		if passing {
			for yy in c.y ..< c.w {
				o := int(yy * t.w + c.x)
				copy(plane[o:][:c.z - c.x], t.rgb[o:][:c.z - c.x])
			}
			vk_frame_copy(t, false, true, c.x, c.y, c.z, c.w)
			continue
		}
		for ty in c.y / k ..= (c.w - 1) / k {
			ry0, ry1 := max(c.y, ty * k), min(c.w, (ty + 1) * k)
			ok := g.dev_ok[ty]
			xx := c.x
			for xx < c.z {
				dev := ok & (u64(1) << u32(xx / k)) != 0
				end := xx
				for end < c.z && (ok & (u64(1) << u32(end / k)) != 0) == dev {
					end = min(c.z, (end / k + 1) * k)
				}
				vk_frame_copy(t, dev, false, xx, ry0, end, ry1)
				xx = end
			}
		}
	}
	core.vk_barrier(cmd)
	push := Vk_Frame_Push {
		rgb    = g.frame_rgb.addr,
		glow   = g.glow[0].addr,
		blur   = g.blur[0].addr,
		px     = frames_on_device ? f.dev.addr : f.buf.addr,
		bright = g.frame_lit.addr,
		uni    = g.frame_uni.addr,
		zbuf   = g.bufs[3].addr,
	}
	if bloom_effects {
		vk_blur(&push, g.glow, false, w, h, t.scale)
	}
	if post_blurs(&post) {
		vk_blur(&push, g.blur, true, w, h, t.scale)
	}
	vk.CmdBindPipeline(cmd, .COMPUTE, g.frame_pipe)
	vk.CmdPushConstants(cmd, g.frame_layout, {.COMPUTE}, 0, size_of(push), &push)
	vk.CmdDispatch(cmd, u32(w + 15) / 16, u32(h + 15) / 16, 1)
	host := vk.MemoryBarrier {
		sType         = .MEMORY_BARRIER,
		srcAccessMask = {.MEMORY_WRITE},
		dstAccessMask = {.HOST_READ},
	}
	vk.CmdPipelineBarrier(cmd, {.ALL_COMMANDS}, {.HOST}, {}, 1, &host, 0, nil, 0, nil)
	core.vk_submit(cmd, g.fence, 0, 0)
	fence := g.fence
	core.vk_check(vk.WaitForFences(core.vkc.device, 1, &fence, true, max(u64)), "vkWaitForFences")
	g.bright[f.mark % FRAME_MARKS] = intrinsics.volatile_load((^u32)(g.frame_lit.ptr)) != 0
	// The bands: per side r, g, b sums, pixels and pixels off the last mean.
	lw := ([^]u32)(g.frame_lit.ptr)
	b: Frame_Bands
	for side in 0 ..< 2 {
		o := 1 + side * 5
		n := intrinsics.volatile_load(&lw[o + 3])
		if n == 0 {
			continue
		}
		r, gg, bb := intrinsics.volatile_load(&lw[o]) / n, intrinsics.volatile_load(&lw[o + 1]) / n, intrinsics.volatile_load(&lw[o + 2]) / n
		b.mean[side] = r << 16 | gg << 8 | bb
		// Plain as band_plain: all but 4% near the mean (the last one's: a
		// still 2D screen's bands do not change).
		b.plain[side] = b.mean[side] == g.band_prev[side] && intrinsics.volatile_load(&lw[o + 4]) * 100 < n * 4
		g.band_prev[side] = b.mean[side]
	}
	b.known = true
	g.bands[f.mark % FRAME_MARKS] = b
	if !frames_on_device {
		g.down += px * 4
	}
}

// Record a copy of target pixels x0 ..< x1, y0 ..< y1 into frame_rgb, at
// the same place: from the device's main picture (dev) or the stage's
// (passing: its VK_PASS plane).
@(private = "file")
vk_frame_copy :: proc(t: ^Target, dev, passing: bool, x0, y0, x1, y1: i32) {
	g := &gpu_vk
	if dev {
		r := vk.BufferImageCopy {
			bufferOffset = vk.DeviceSize(y0 * t.w + x0) * 4,
			bufferRowLength = u32(t.w),
			imageSubresource = {aspectMask = {.COLOR}, layerCount = 1},
			imageOffset = {x0, y0, 0},
			imageExtent = {u32(x1 - x0), u32(y1 - y0), 1},
		}
		vk.CmdCopyImageToBuffer(g.cmd, g.img[0], .GENERAL, g.frame_rgb.buf, 1, &r)
		return
	}
	at := vk.DeviceSize(passing ? VK_PASS : VK_IMAGES[0].x) * vk.DeviceSize(len(t.rgb))
	rows := g.copies[:y1 - y0]
	for &r, j in rows {
		b := vk.DeviceSize((y0 + i32(j)) * t.w + x0) * 4
		r = {at + b, b, vk.DeviceSize(x1 - x0) * 4}
	}
	g.up += int((x1 - x0) * (y1 - y0) * 4)
	vk.CmdCopyBuffer(g.cmd, g.stage.buf, g.frame_rgb.buf, u32(len(rows)), &rows[0])
}

// Record bloom.comp's stages over a w x h area into bufs, ending in
// bufs[0]: the glow, or with `every` the depth of field's blur, at the
// target's scale k.
@(private = "file")
vk_blur :: proc(push: ^Vk_Frame_Push, bufs: [2]core.Vk_Buf, every: bool, w, h: i32, k: i32) {
	g := &gpu_vk
	cmd := g.cmd
	vk.CmdBindPipeline(cmd, .COMPUTE, g.bloom_pipe)
	push.every = i32(every)
	for stage in i32(0) ..< 3 {
		push.stage = stage
		push.src, push.dst = bufs[stage & 1 ~ 1].addr, bufs[stage & 1].addr
		vk.CmdPushConstants(cmd, g.frame_layout, {.COMPUTE}, 0, size_of(push^), push)
		vk.CmdDispatch(cmd, u32((w / k) + 15) / 16, u32((h / k) + 15) / 16, 1)
		core.vk_barrier(cmd)
	}
}

// Frame slot `slot`'s pixels (vk_frame waited for them), valid until the
// slot is converted again.
@(private)
vk_frame_take :: proc(slot: int) -> []u32 {
	g := &gpu_vk
	f := &g.frames[slot]
	if !f.host_ok && f.dev.buf != 0 {
		// Only now, for the CPU: a copy from the device.
		core.vk_begin(g.cmd, g.fence)
		c := vk.BufferCopy{size = vk.DeviceSize(f.px * 4)}
		vk.CmdCopyBuffer(g.cmd, f.dev.buf, f.buf.buf, 1, &c)
		host := vk.MemoryBarrier {
			sType         = .MEMORY_BARRIER,
			srcAccessMask = {.MEMORY_WRITE},
			dstAccessMask = {.HOST_READ},
		}
		vk.CmdPipelineBarrier(g.cmd, {.ALL_COMMANDS}, {.HOST}, {}, 1, &host, 0, nil, 0, nil)
		core.vk_submit(g.cmd, g.fence, 0, 0)
		fence := g.fence
		core.vk_check(vk.WaitForFences(core.vkc.device, 1, &fence, true, max(u64)), "vkWaitForFences")
		f.host_ok = true
		g.down += f.px * 4
	}
	return ([^]u32)(f.buf.ptr)[:f.px]
}

// vk_frame_take for only the pixels at `offsets` (gpu_frame_points): a few
// thousand 4-byte copies instead of the whole frame.
@(private)
vk_frame_points :: proc(slot: int, w: i32, offsets: []int) -> []u32 {
	g := &gpu_vk
	f := &g.frames[slot]
	if f.w != w || f.px == 0 || len(offsets) == 0 {
		return nil
	}
	if f.host_ok || f.dev.buf == 0 {
		return ([^]u32)(f.buf.ptr)[:f.px]
	}
	@(static) regions: [dynamic]vk.BufferCopy
	clear(&regions)
	for o in offsets {
		if o >= 0 && o < f.px {
			b := vk.DeviceSize(o * 4)
			append(&regions, vk.BufferCopy{b, b, 4})
		}
	}
	if len(regions) == 0 {
		return nil
	}
	core.vk_begin(g.cmd, g.fence)
	vk.CmdCopyBuffer(g.cmd, f.dev.buf, f.buf.buf, u32(len(regions)), &regions[0])
	host := vk.MemoryBarrier {
		sType         = .MEMORY_BARRIER,
		srcAccessMask = {.MEMORY_WRITE},
		dstAccessMask = {.HOST_READ},
	}
	vk.CmdPipelineBarrier(g.cmd, {.ALL_COMMANDS}, {.HOST}, {}, 1, &host, 0, nil, 0, nil)
	core.vk_submit(g.cmd, g.fence, 0, 0)
	fence := g.fence
	core.vk_check(vk.WaitForFences(core.vkc.device, 1, &fence, true, max(u64)), "vkWaitForFences")
	g.down += len(regions) * 4
	return ([^]u32)(f.buf.ptr)[:f.px]
}

// Frame slot `slot`'s conversion on the device (frames_on_device): its
// buffer, w x h pixels tightly packed; 0 when there is none.
gpu_frame_device :: proc(slot: int) -> (buf: vk.Buffer, w, h: i32) {
	f := &gpu_vk.frames[slot]
	if !frames_on_device || f.dev.buf == 0 || f.px == 0 {
		return 0, 0, 0
	}
	return f.dev.buf, f.w, f.h
}

// The frame pass's results buffer: the lit flag, then each side's band
// sums (frame.comp).
@(private)
FRAME_LIT_WORDS :: 11

// A conversion's outer bands, left and right: mean colour and whether
// plain (all but a few pixels near it).
Frame_Bands :: struct {
	mean:  [2]u32,
	plain: [2]bool,
	known: bool,
}

// Conversion `mark`'s bands; known false when they have since been reused.
@(private)
vk_frame_bands :: proc(mark: int) -> Frame_Bands {
	g := &gpu_vk
	if mark < 0 || mark >= g.marks || g.marks - mark > FRAME_MARKS {
		return {}
	}
	return g.bands[mark % FRAME_MARKS]
}

// Whether conversion `mark` (Vk_Frame.mark) has a pixel above black;
// `known` false when its flag has since been reused.
@(private)
vk_frame_bright :: proc(mark: int) -> (bright, known: bool) {
	g := &gpu_vk
	if mark < 0 || mark >= g.marks || g.marks - mark > FRAME_MARKS {
		return false, false
	}
	return g.bright[mark % FRAME_MARKS], true
}



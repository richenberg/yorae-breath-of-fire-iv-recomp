// The window's canvas: the few drawing calls the window, the on-screen
// display and the movies make, on SDL's renderer or, with the hi-res target
// on Vulkan and a Vulkan window (canvas_vk), on the same device, so the
// game's picture goes from the GPU to the window without coming back to
// the CPU. Coordinates are logical (canvas_logical), as SDL's renderer
// takes them: the logical canvas is letterboxed into the window, scaled
// by a whole number with integer scaling on.
package psx_host

import "core:fmt"
import "core:mem"
import vk "vendor:vulkan"
import sdl "vendor:sdl2"

import "ps:core"
import render "../render"

// Pixel layouts, as SDL names them: ARGB8888 and XRGB8888 are B, G, R, A
// in memory (XRGB's alpha ignored), ABGR8888 R, G, B, A.
Canvas_Format :: enum {
	ARGB8888,
	XRGB8888,
	ABGR8888,
}

Canvas_Tex :: struct {
	sdl:    ^sdl.Texture,
	w, h:   i32,
	format: Canvas_Format,
	linear: bool,
	alpha:  u8,
	// Vulkan: the pixels, host-visible for a texture the CPU fills, or on
	// the device for the game's picture (canvas_tex_from_gpu).
	buf:    core.Vk_Buf,
	device: bool,
}

// On Vulkan: the window was made for it and the hi-res target's device
// presents (canvas_vk_start).
canvas_vk: bool

@(private = "file")
cv: struct {
	logical:       [2]i32,
	integer:       bool,
	color:         u32, // r, g, b, a from the low byte
	vsync:         bool,
	// Vulkan.
	cmd:           vk.CommandBuffer,
	fence:         vk.Fence,
	acquire:       vk.Semaphore,
	layout:        vk.PipelineLayout,
	pipe:          vk.Pipeline,
	out:           core.Vk_Buf, // the window's picture, out_w x out_h
	out_w, out_h:  i32,
	read:          core.Vk_Buf, // host copy of out, for canvas_read_rgb24
	recording:     bool,
	swap_stale:    bool,
}

// Push constants of shaders/canvas.comp.
@(private = "file")
Canvas_Push :: struct {
	src, dst:  vk.DeviceAddress,
	src_rect:  [4]f32,
	dst_rect:  [4]i32,
	clip:      [4]i32,
	src_pitch: i32,
	src_w:     i32,
	src_h:     i32,
	out_w:     i32,
	flags:     u32,
	alpha:     u32,
	color:     u32,
	pad:       u32,
	crt:       [4]i32,
	pic:       [4]i32,
}

@(private = "file")
F_FILL :: 1
@(private = "file")
F_LINEAR :: 2
@(private = "file")
F_FLIP :: 4
@(private = "file")
F_OPAQUE :: 8
@(private = "file")
F_ABGR :: 16
@(private = "file")
F_OUT_RGBA :: 32
@(private = "file")
F_CRT :: 64

// Start the Vulkan canvas on the hi-res target's device, whose instance has
// the window's surface: false when it cannot present there.
@(private)
canvas_vk_start :: proc() -> bool {
	if core.vkc.surface == 0 || core.vkc.device == nil {
		return false
	}
	cv.cmd, cv.fence = core.vk_cmd_create()
	sinfo := vk.SemaphoreCreateInfo {
		sType = .SEMAPHORE_CREATE_INFO,
	}
	core.vk_check(vk.CreateSemaphore(core.vkc.device, &sinfo, nil, &cv.acquire), "vkCreateSemaphore")
	cv.layout = core.vk_layout_create({.COMPUTE}, size_of(Canvas_Push))
	cv.pipe = core.vk_compute_pipeline(#load("shaders/canvas.comp.spv"), cv.layout)
	core.vk_swap_create(cv.vsync)
	canvas_vk = true
	return true
}

// The swapchain's size and the window's picture with it.
@(private = "file")
canvas_vk_size :: proc() {
	if cv.swap_stale {
		core.vk_swap_create(cv.vsync)
		cv.swap_stale = false
	}
	w, h := i32(core.vkc.swap_ext.width), i32(core.vkc.swap_ext.height)
	if w == cv.out_w && h == cv.out_h && cv.out.buf != 0 {
		return
	}
	vk.DeviceWaitIdle(core.vkc.device)
	canvas_buf_free(&cv.out)
	canvas_buf_free(&cv.read)
	cv.out_w, cv.out_h = w, h
	if w > 0 && h > 0 {
		cv.out = core.vk_buf_create(int(w * h) * 4, {.STORAGE_BUFFER, .TRANSFER_SRC, .TRANSFER_DST}, {.DEVICE_LOCAL})
	}
}

@(private = "file")
canvas_buf_free :: proc(b: ^core.Vk_Buf) {
	if b.buf != 0 {
		vk.DestroyBuffer(core.vkc.device, b.buf, nil)
		vk.FreeMemory(core.vkc.device, b.mem, nil)
	}
	b^ = {}
}

// Start recording the next picture: the last one's commands are done (so
// textures may be written) once this returns.
@(private = "file")
canvas_vk_begin :: proc() {
	if cv.recording {
		return
	}
	canvas_vk_size()
	core.vk_begin(cv.cmd, cv.fence)
	// What the hi-res target's commands wrote (the game's picture) before.
	core.vk_barrier(cv.cmd)
	cv.recording = true
}

// The letterboxed viewport: output pixels per logical pixel and the
// logical canvas's corner in the window.
@(private = "file")
canvas_view :: proc(out_w, out_h: i32) -> (scale: f32, ox, oy: f32) {
	lw, lh := f32(max(cv.logical.x, 1)), f32(max(cv.logical.y, 1))
	scale = min(f32(out_w) / lw, f32(out_h) / lh)
	if cv.integer && scale >= 1 {
		scale = f32(i32(scale))
	}
	ox, oy = (f32(out_w) - lw * scale) / 2, (f32(out_h) - lh * scale) / 2
	return
}

// Record one layer: tex's src (nil: all) to logical dst (nil: the whole
// canvas), or a fill of the draw colour when tex is nil.
@(private = "file")
canvas_vk_layer :: proc(tex: ^Canvas_Tex, src, dst: ^sdl.Rect, flip: bool) {
	canvas_vk_begin()
	if cv.out.buf == 0 {
		return
	}
	scale, ox, oy := canvas_view(cv.out_w, cv.out_h)
	d := dst != nil ? dst^ : sdl.Rect{0, 0, cv.logical.x, cv.logical.y}
	x0, y0 := ox + f32(d.x) * scale, oy + f32(d.y) * scale
	x1, y1 := ox + f32(d.x + d.w) * scale, oy + f32(d.y + d.h) * scale
	r := [4]i32{i32(x0 + 0.5), i32(y0 + 0.5), 0, 0}
	r.z, r.w = i32(x1 + 0.5) - r.x, i32(y1 + 0.5) - r.y
	// Inside the viewport and the window.
	vx0, vy0 := i32(ox + 0.5), i32(oy + 0.5)
	vx1, vy1 := i32(ox + f32(cv.logical.x) * scale + 0.5), i32(oy + f32(cv.logical.y) * scale + 0.5)
	clip := [4]i32{max(r.x, vx0, 0), max(r.y, vy0, 0), min(r.x + r.z, vx1, cv.out_w), min(r.y + r.w, vy1, cv.out_h)}
	if clip.x >= clip.z || clip.y >= clip.w || r.z <= 0 || r.w <= 0 {
		return
	}
	p := Canvas_Push {
		dst      = cv.out.addr,
		dst_rect = r,
		clip     = clip,
		out_w    = cv.out_w,
		alpha    = 255,
	}
	if core.vkc.swap_fmt == .R8G8B8A8_UNORM {
		p.flags |= F_OUT_RGBA
	}
	if tex == nil {
		p.flags |= F_FILL
		p.color = cv.color
		p.src = cv.out.addr
	} else {
		if tex.buf.buf == 0 {
			return
		}
		s := src != nil ? src^ : sdl.Rect{0, 0, tex.w, tex.h}
		p.src = tex.buf.addr
		p.src_rect = {f32(s.x), f32(s.y), f32(s.w), f32(s.h)}
		p.src_pitch, p.src_w, p.src_h = tex.w, tex.w, tex.h
		p.alpha = u32(tex.alpha)
		if tex.linear {
			p.flags |= F_LINEAR
		}
		if flip {
			p.flags |= F_FLIP
		}
		switch tex.format {
		case .XRGB8888:
			p.flags |= F_OPAQUE
		case .ABGR8888:
			p.flags |= F_ABGR
		case .ARGB8888:
		}
	}
	vk.CmdBindPipeline(cv.cmd, .COMPUTE, cv.pipe)
	vk.CmdPushConstants(cv.cmd, cv.layout, {.COMPUTE}, 0, size_of(p), &p)
	vk.CmdDispatch(cv.cmd, u32(clip.z - clip.x + 15) / 16, u32(clip.w - clip.y + 15) / 16, 1)
	core.vk_barrier(cv.cmd)
}

// ------------------------------------------------------------ the calls

// A w x h texture in format (STREAMING, blended).
canvas_tex_create :: proc(w, h: i32, format: Canvas_Format) -> ^Canvas_Tex {
	t := new(Canvas_Tex)
	t.w, t.h, t.format, t.alpha = w, h, format, 255
	if canvas_vk {
		t.buf = core.vk_buf_create(int(w * h) * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.HOST_VISIBLE, .HOST_COHERENT})
		return t
	}
	f: sdl.PixelFormatEnum = format == .ARGB8888 ? .ARGB8888 : format == .XRGB8888 ? .XRGB8888 : .ABGR8888
	t.sdl = sdl.CreateTexture(host.renderer, f, .STREAMING, w, h)
	if t.sdl == nil {
		fmt.eprintln("SDL_CreateTexture:", sdl.GetError())
		free(t)
		return nil
	}
	if sdl.SetTextureBlendMode(t.sdl, .BLEND) != 0 {
		fmt.eprintln("SDL_SetTextureBlendMode:", sdl.GetError())
	}
	return t
}

canvas_tex_destroy :: proc(t: ^Canvas_Tex) {
	if t == nil {
		return
	}
	if canvas_vk {
		vk.DeviceWaitIdle(core.vkc.device)
		canvas_buf_free(&t.buf)
	} else if t.sdl != nil {
		sdl.DestroyTexture(t.sdl)
	}
	free(t)
}

// Write rows of pixels (pitch bytes apart) into rect (nil: all) of t.
canvas_tex_update :: proc(t: ^Canvas_Tex, rect: ^sdl.Rect, pixels: rawptr, pitch: i32) {
	if t == nil {
		return
	}
	if !canvas_vk {
		sdl.UpdateTexture(t.sdl, rect, pixels, pitch)
		return
	}
	// The last picture's commands may still read the texture.
	canvas_vk_begin()
	r := rect != nil ? rect^ : sdl.Rect{0, 0, t.w, t.h}
	// Fed from the device until now (canvas_tex_from_gpu): back to a
	// buffer the CPU writes (a 24-bit movie frame comes from the CPU).
	if t.device {
		vk.DeviceWaitIdle(core.vkc.device)
		canvas_buf_free(&t.buf)
		t.buf = core.vk_buf_create(int(t.w * t.h) * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.HOST_VISIBLE, .HOST_COHERENT})
		t.device = false
	}
	for y in 0 ..< r.h {
		from := mem.ptr_offset((^u8)(pixels), int(y * pitch))
		to := &t.buf.ptr[int(((r.y + y) * t.w + r.x) * 4)]
		mem.copy(to, from, int(r.w * 4))
	}
}

// Point t at the hi-res target's GPU frame slot `slot` (fw x fh, the game's
// picture): copied on the device, never through the CPU.
canvas_tex_from_gpu :: proc(t: ^Canvas_Tex, slot: int, fw, fh: i32) {
	canvas_vk_begin()
	if !t.device || t.buf.size < int(fw * fh) * 4 {
		vk.DeviceWaitIdle(core.vkc.device)
		canvas_buf_free(&t.buf)
		t.buf = core.vk_buf_create(int(t.w * t.h) * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL})
		t.device = true
	}
	buf, w, h := render.gpu_frame_device(slot)
	if buf == 0 || w != fw || h != fh {
		return
	}
	// Row by row: the texture's rows are t.w apart, the slot's fw.
	rows := make([]vk.BufferCopy, fh, context.temp_allocator)
	for &r, y in rows {
		r = {vk.DeviceSize(y * int(fw) * 4), vk.DeviceSize(y * int(t.w) * 4), vk.DeviceSize(fw * 4)}
	}
	if fw == t.w {
		rows = rows[:1]
		rows[0].size = vk.DeviceSize(fw * fh * 4)
	}
	vk.CmdCopyBuffer(cv.cmd, buf, t.buf.buf, u32(len(rows)), &rows[0])
	core.vk_barrier(cv.cmd)
}

// The window's picture height in pixels (0 unknown: not on Vulkan).
canvas_out_h :: proc() -> i32 {
	return canvas_vk ? cv.out_h : 0
}

canvas_tex_linear :: proc(t: ^Canvas_Tex, linear: bool) {
	if t == nil {
		return
	}
	t.linear = linear
	if !canvas_vk {
		sdl.SetTextureScaleMode(t.sdl, linear ? .Linear : .Nearest)
	}
}

canvas_tex_alpha :: proc(t: ^Canvas_Tex, a: u8) {
	if t == nil {
		return
	}
	t.alpha = a
	if !canvas_vk {
		sdl.SetTextureAlphaMod(t.sdl, a)
	}
}

canvas_logical :: proc(w, h: i32) -> bool {
	cv.logical = {w, h}
	if !canvas_vk && sdl.RenderSetLogicalSize(host.renderer, w, h) != 0 {
		fmt.eprintln("SDL_RenderSetLogicalSize:", sdl.GetError())
		return false
	}
	return true
}

canvas_integer_scale :: proc(on: bool) -> bool {
	cv.integer = on
	if !canvas_vk && sdl.RenderSetIntegerScale(host.renderer, sdl.bool(on)) != 0 {
		fmt.eprintln("SDL_RenderSetIntegerScale:", sdl.GetError())
		return false
	}
	return true
}

// The colour canvas_clear and canvas_fill use (blended by a).
canvas_color :: proc(r, g, b, a: u8) {
	cv.color = u32(r) | u32(g) << 8 | u32(b) << 16 | u32(a) << 24
	if !canvas_vk {
		sdl.SetRenderDrawColor(host.renderer, r, g, b, a)
	}
}

// The whole window to the draw colour.
canvas_clear :: proc() {
	if !canvas_vk {
		sdl.RenderClear(host.renderer)
		return
	}
	canvas_vk_begin()
	if cv.out.buf != 0 {
		c := cv.color | 0xff000000
		if core.vkc.swap_fmt != .R8G8B8A8_UNORM {
			c = c & 0xff00ff00 | (c & 0xff) << 16 | (c >> 16) & 0xff
		}
		vk.CmdFillBuffer(cv.cmd, cv.out.buf, 0, vk.DeviceSize(cv.out.size), c)
		core.vk_barrier(cv.cmd)
	}
}

// rect (nil: the logical canvas) blended with the draw colour.
canvas_fill :: proc(rect: ^sdl.Rect) {
	if !canvas_vk {
		sdl.RenderFillRect(host.renderer, rect)
		return
	}
	canvas_vk_layer(nil, nil, rect, false)
}

// t's src (nil: all) to dst (nil: the canvas), mirrored left to right with
// flip.
canvas_copy :: proc(t: ^Canvas_Tex, src, dst: ^sdl.Rect, flip := false) {
	if t == nil {
		return
	}
	if !canvas_vk {
		if flip {
			sdl.RenderCopyEx(host.renderer, t.sdl, src, dst, 0, nil, .HORIZONTAL)
		} else {
			sdl.RenderCopy(host.renderer, t.sdl, src, dst)
		}
		return
	}
	canvas_vk_layer(t, src, dst, flip)
}

// Show the picture drawn.
canvas_present :: proc() {
	if !canvas_vk {
		sdl.RenderPresent(host.renderer)
		return
	}
	canvas_vk_begin()
	cmd := cv.cmd
	cv.recording = false
	img: u32
	acquired := false
	if cv.out.buf != 0 {
		r := vk.AcquireNextImageKHR(core.vkc.device, core.vkc.swap, max(u64), cv.acquire, 0, &img)
		if r == .ERROR_OUT_OF_DATE_KHR {
			cv.swap_stale = true
		} else {
			acquired = r == .SUCCESS || r == .SUBOPTIMAL_KHR
		}
	}
	if acquired {
		dst := core.vkc.swap_imgs[img]
		canvas_image_barrier(cmd, dst, .UNDEFINED, .TRANSFER_DST_OPTIMAL)
		region := vk.BufferImageCopy {
			imageSubresource = {aspectMask = {.COLOR}, layerCount = 1},
			imageExtent      = {u32(cv.out_w), u32(cv.out_h), 1},
		}
		vk.CmdCopyBufferToImage(cmd, cv.out.buf, dst, .TRANSFER_DST_OPTIMAL, 1, &region)
		canvas_image_barrier(cmd, dst, .TRANSFER_DST_OPTIMAL, .PRESENT_SRC_KHR)
	}
	core.vk_barrier(cmd)
	core.vk_submit(cmd, cv.fence, acquired ? cv.acquire : 0, acquired ? core.vkc.swap_done[img] : 0)
	if acquired {
		info := vk.PresentInfoKHR {
			sType              = .PRESENT_INFO_KHR,
			waitSemaphoreCount = 1,
			pWaitSemaphores    = &core.vkc.swap_done[img],
			swapchainCount     = 1,
			pSwapchains        = &core.vkc.swap,
			pImageIndices      = &img,
		}
		r := vk.QueuePresentKHR(core.vkc.queue, &info)
		if r == .ERROR_OUT_OF_DATE_KHR || r == .SUBOPTIMAL_KHR {
			cv.swap_stale = true
		}
	}
	// A resized window: the swapchain follows at the next picture.
	dw, dh: i32
	sdl.Vulkan_GetDrawableSize(host.window, &dw, &dh)
	if dw != cv.out_w || dh != cv.out_h {
		cv.swap_stale = true
	}
}

@(private = "file")
canvas_image_barrier :: proc(cmd: vk.CommandBuffer, img: vk.Image, from, to: vk.ImageLayout) {
	b := vk.ImageMemoryBarrier {
		sType               = .IMAGE_MEMORY_BARRIER,
		srcAccessMask       = {.MEMORY_READ, .MEMORY_WRITE},
		dstAccessMask       = {.MEMORY_READ, .MEMORY_WRITE},
		oldLayout           = from,
		newLayout           = to,
		srcQueueFamilyIndex = vk.QUEUE_FAMILY_IGNORED,
		dstQueueFamilyIndex = vk.QUEUE_FAMILY_IGNORED,
		image               = img,
		subresourceRange    = {aspectMask = {.COLOR}, levelCount = 1, layerCount = 1},
	}
	vk.CmdPipelineBarrier(cmd, {.ALL_COMMANDS}, {.ALL_COMMANDS}, {}, 0, nil, 0, nil, 1, &b)
}

// A mouse event's position from window coordinates to the logical
// canvas, as SDL's renderer does with a logical size (on Vulkan only).
canvas_mouse_event :: proc(ev: ^sdl.Event) {
	if !canvas_vk {
		return
	}
	#partial switch ev.type {
	case .MOUSEBUTTONDOWN, .MOUSEBUTTONUP:
		ev.button.x, ev.button.y = canvas_to_logical(ev.button.x, ev.button.y)
	case .MOUSEMOTION:
		x, y := canvas_to_logical(ev.motion.x, ev.motion.y)
		x0, y0 := canvas_to_logical(ev.motion.x - ev.motion.xrel, ev.motion.y - ev.motion.yrel)
		ev.motion.x, ev.motion.y, ev.motion.xrel, ev.motion.yrel = x, y, x - x0, y - y0
	}
}

// Window coordinates (as SDL's events give them) on the logical canvas.
@(private = "file")
canvas_to_logical :: proc(x, y: i32) -> (i32, i32) {
	ww, wh: i32
	sdl.GetWindowSize(host.window, &ww, &wh)
	if ww <= 0 || wh <= 0 || cv.out_w <= 0 || cv.out_h <= 0 {
		return x, y
	}
	// Window points to the picture's pixels (they differ with display
	// scaling), then through the letterboxed viewport.
	px := (f32(x) + 0.5) * f32(cv.out_w) / f32(ww)
	py := (f32(y) + 0.5) * f32(cv.out_h) / f32(wh)
	scale, ox, oy := canvas_view(cv.out_w, cv.out_h)
	lx := i32((px - ox) / scale)
	ly := i32((py - oy) / scale)
	if px < ox {
		lx = i32((px - ox) / scale) - 1
	}
	if py < oy {
		ly = i32((py - oy) / scale) - 1
	}
	return lx, ly
}

// Carry the picture's scanlines and grille (scan, mask: 0 .. 256, as
// frame.comp takes them) on over the canvas beside it: the widescreen
// sides drawn round picture (logical; only those `which` names), whose
// height is pic_h of its pixels
// at the target's scale k. Vulkan only: SDL's renderer leaves the sides
// plain.
// With "CRT on 2D only" (selective) the frame pass spares the 3D scene, so
// the sides are spared with it: else the field kept a clean picture inside
// a striped border, a frame drawn round the 4:3.
canvas_crt_sides :: proc(picture: sdl.Rect, which: [2]bool, plain: bool, pic_h, k, scan, mask: i32, selective: bool) {
	if !canvas_vk || (scan <= 0 && mask <= 0) || pic_h <= 0 || (selective && render.scene_3d) {
		return
	}
	canvas_vk_begin()
	if cv.out.buf == 0 {
		return
	}
	scale, ox, oy := canvas_view(cv.out_w, cv.out_h)
	px0, py0 := i32(ox + f32(picture.x) * scale + 0.5), i32(oy + f32(picture.y) * scale + 0.5)
	px1, py1 := i32(ox + f32(picture.x + picture.w) * scale + 0.5), i32(oy + f32(picture.y + picture.h) * scale + 0.5)
	vx0, vy0 := max(i32(ox + 0.5), 0), max(i32(oy + 0.5), 0)
	vx1 := min(i32(ox + f32(cv.logical.x) * scale + 0.5), cv.out_w)
	vy1 := min(i32(oy + f32(cv.logical.y) * scale + 0.5), cv.out_h)
	sides := [2][4]i32{{vx0, vy0, px0, vy1}, {px1, vy0, vx1, vy1}}
	for c, side in sides {
		if !which[side] || c.x >= c.z || c.y >= c.w {
			continue
		}
		p := Canvas_Push {
			dst   = cv.out.addr,
			src   = cv.out.addr,
			clip  = c,
			out_w = cv.out_w,
			flags = F_CRT | (core.vkc.swap_fmt == .R8G8B8A8_UNORM ? F_OUT_RGBA : 0),
			pad   = plain ? 1 : 0,
			crt   = {scan, mask, k, pic_h},
			pic   = {px0, py0, px1 - px0, py1 - py0},
		}
		vk.CmdBindPipeline(cv.cmd, .COMPUTE, cv.pipe)
		vk.CmdPushConstants(cv.cmd, cv.layout, {.COMPUTE}, 0, size_of(p), &p)
		vk.CmdDispatch(cv.cmd, u32(c.z - c.x + 15) / 16, u32(c.w - c.y + 15) / 16, 1)
		core.vk_barrier(cv.cmd)
	}
}

// Vsync on or off: false when it cannot change.
canvas_vsync :: proc(on: bool) -> bool {
	if !canvas_vk {
		if render_set_vsync == nil {
			return false
		}
		return render_set_vsync(host.renderer, sdl.bool(on)) == 0
	}
	if cv.vsync != on {
		cv.vsync = on
		cv.swap_stale = true
	}
	return true
}

// The window's size in pixels.
canvas_output_size :: proc() -> (w, h: i32, ok: bool) {
	if !canvas_vk {
		if sdl.GetRendererOutputSize(host.renderer, &w, &h) != 0 {
			fmt.eprintln("SDL_GetRendererOutputSize:", sdl.GetError())
			return
		}
		return w, h, true
	}
	return cv.out_w, cv.out_h, cv.out_w > 0
}

// The picture drawn so far (before canvas_present) as RGB888 rows, w x h
// of canvas_output_size, into pix.
canvas_read_rgb24 :: proc(pix: []u8, w, h: i32) -> bool {
	if !canvas_vk {
		if sdl.RenderReadPixels(host.renderer, nil, u32(sdl.PixelFormatEnum.RGB24), raw_data(pix), w * 3) != 0 {
			fmt.eprintln("SDL_RenderReadPixels:", sdl.GetError())
			return false
		}
		return true
	}
	if w != cv.out_w || h != cv.out_h || cv.out.buf == 0 {
		return false
	}
	if cv.read.buf == 0 {
		cv.read = core.vk_buf_create(cv.out.size, {.TRANSFER_DST}, {.HOST_VISIBLE, .HOST_COHERENT, .HOST_CACHED})
	}
	// Run what is recorded, read back, and go on recording.
	canvas_vk_begin()
	c := vk.BufferCopy{size = vk.DeviceSize(cv.out.size)}
	vk.CmdCopyBuffer(cv.cmd, cv.out.buf, cv.read.buf, 1, &c)
	core.vk_barrier(cv.cmd)
	core.vk_submit(cv.cmd, cv.fence, 0, 0)
	fence := cv.fence
	core.vk_check(vk.WaitForFences(core.vkc.device, 1, &fence, true, max(u64)), "vkWaitForFences")
	cv.recording = false
	rgba := core.vkc.swap_fmt == .R8G8B8A8_UNORM
	src := ([^]u32)(cv.read.ptr)
	for i in 0 ..< int(w * h) {
		c := src[i]
		r, g, b := u8(c >> 16), u8(c >> 8), u8(c)
		if rgba {
			r, b = b, r
		}
		pix[i * 3], pix[i * 3 + 1], pix[i * 3 + 2] = r, g, b
	}
	// The picture so far is kept: record on from it.
	canvas_vk_begin()
	return true
}

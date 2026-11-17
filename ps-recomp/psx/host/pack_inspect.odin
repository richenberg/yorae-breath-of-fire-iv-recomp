// F9: find the upscaled pictures on screen (render/pack_inspect.odin). The
// next two frames' draws are matched against the texture pack (two, so
// the buffer shown is among them), then the picture is saved with a
// numbered box round each place a pack image was drawn in the area shown,
// and a text file names each number's PNG, under INSPECT_DIR.
package psx_host

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"

import "ps:core"
import cpu "../cpu"
import render "../render"

@(private = "file")
INSPECT_DIR :: "upscale/inspecao"

@(private = "file")
inspect: struct {
	armed:  bool, // F9 pressed: start at the next present
	frames: int, // presents left to collect
}

// F9 was pressed.
@(private)
pack_inspect_request :: proc() {
	if inspect.frames == 0 {
		inspect.armed = true
	}
}

// Every present, before the picture is converted: start, go on or finish.
@(private)
pack_inspect_present :: proc() {
	// INSPECT_AT=<present>: as F9 at that present (for scripted runs).
	if at, ok := strconv.parse_u64(core.env("INSPECT_AT", context.temp_allocator)); ok && cpu.presents == at {
		pack_inspect_request()
	}
	if inspect.armed {
		inspect.armed = false
		inspect.frames = 2
		clear(&render.pack_inspect.hits)
		render.pack_inspect.on = true
		return
	}
	if inspect.frames == 0 {
		return
	}
	inspect.frames -= 1
	if inspect.frames > 0 {
		return
	}
	render.pack_inspect.on = false
	pack_inspect_save()
	clear(&render.pack_inspect.hits)
}

// A box of the picture (picture pixels, inclusive) and its image.
@(private = "file")
Inspect_Box :: struct {
	img:    int,
	lo, hi: [2]i32,
}

@(private = "file")
pack_inspect_save :: proc() {
	// The picture shown is the last one converted, of this area.
	a := host.last_area
	dx, dy, dw, dh := a[0], a[1], a[2], a[3]
	if dw <= 0 || dh <= 0 || host.frame_slot < 0 && host.frame == nil {
		osd_toast("Inspeção: nada na tela")
		return
	}
	k := render.shown_target().scale
	fw, fh := frame_size()
	px := frame_pixels()
	if len(px) < int(fw * fh) {
		return
	}
	// The hits on the area shown, in picture pixels.
	boxes: [dynamic]Inspect_Box
	defer delete(boxes)
	for h in render.pack_inspect.hits {
		lo := [2]i32{(h.lo.x - dx) * k, (h.lo.y - dy) * k}
		hi := [2]i32{(h.hi.x - dx + 1) * k - 1, (h.hi.y - dy + 1) * k - 1}
		if hi.x < 0 || hi.y < 0 || lo.x >= fw || lo.y >= fh {
			continue
		}
		lo = {max(lo.x, 0), max(lo.y, 0)}
		hi = {min(hi.x, fw - 1), min(hi.y, fh - 1)}
		append(&boxes, Inspect_Box{h.img, lo, hi})
	}
	// Boxes of one image that touch become one; apart, they stay apart (an
	// image drawn in several places is boxed in each).
	for again := true; again; {
		again = false
		outer: for i := 0; i < len(boxes); i += 1 {
			for j := i + 1; j < len(boxes); j += 1 {
				p, q := boxes[i], boxes[j]
				if p.img != q.img || p.hi.x + k < q.lo.x || q.hi.x + k < p.lo.x || p.hi.y + k < q.lo.y || q.hi.y + k < p.lo.y {
					continue
				}
				boxes[i].lo = {min(p.lo.x, q.lo.x), min(p.lo.y, q.lo.y)}
				boxes[i].hi = {max(p.hi.x, q.hi.x), max(p.hi.y, q.hi.y)}
				unordered_remove(&boxes, j)
				again = true
				break outer
			}
		}
	}
	// A number per image, in the order first seen.
	nums: map[int]int
	defer delete(nums)
	order: [dynamic]int
	defer delete(order)
	for b in boxes {
		if b.img not_in nums {
			nums[b.img] = len(order) + 1
			append(&order, b.img)
		}
	}
	rgb := frame_rgb(px[:fw * fh])
	thick := max(k / 2, 1)
	for b in boxes {
		n := nums[b.img]
		c := INSPECT_COLORS[(n - 1) % len(INSPECT_COLORS)]
		inspect_box(rgb, fw, fh, b.lo, b.hi, thick, c)
		inspect_number(rgb, fw, fh, n, b.lo + {thick + 1, thick + 1}, max(k, 2), c)
	}
	if !os.exists(INSPECT_DIR) {
		os.make_directory_all(INSPECT_DIR)
	}
	now := time.now()
	y, mo, dd := time.date(now)
	hh, mm, ss := time.clock(now)
	base := fmt.tprintf("%s/inspecao_%04d%02d%02d_%02d%02d%02d", INSPECT_DIR, y, int(mo), dd, hh, mm, ss)
	if !core.png_write(fmt.tprintf("%s.png", base), rgb, int(fw), int(fh), 3) {
		osd_toast("Inspeção: falha ao salvar a imagem")
		return
	}
	sb := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&sb, "Texturas upscale desenhadas na tela (%dx%d), numeradas como na imagem %s.png\n\n", fw, fh, base)
	for img, n in order {
		name := render.pack_image_name(img)
		// From upscale/ on, as the folder is laid out.
		if at := strings.index(name, "upscale"); at >= 0 {
			name = name[at:]
		}
		fmt.sbprintf(&sb, "%d\t%s\n", n + 1, name)
	}
	if len(order) == 0 {
		strings.write_string(&sb, "Nenhuma textura upscale nesta tela.\n")
	}
	_ = os.write_entire_file(fmt.tprintf("%s.txt", base), transmute([]u8)strings.to_string(sb))
	osd_toast(fmt.tprintf("Inspeção: %d texturas upscale, salvo em %s.png/.txt", len(order), base))
}

@(private = "file")
INSPECT_COLORS := [?][3]u8{{255, 40, 40}, {40, 220, 40}, {60, 140, 255}, {255, 210, 0}, {255, 0, 255}, {0, 230, 230}, {255, 140, 0}, {255, 255, 255}}

@(private = "file")
inspect_put :: #force_inline proc(rgb: []u8, w, h, x, y: i32, c: [3]u8) {
	if x < 0 || y < 0 || x >= w || y >= h {
		return
	}
	i := int(y * w + x) * 3
	rgb[i], rgb[i + 1], rgb[i + 2] = c[0], c[1], c[2]
}

@(private = "file")
inspect_box :: proc(rgb: []u8, w, h: i32, lo, hi: [2]i32, t: i32, c: [3]u8) {
	for y in lo.y ..= hi.y {
		for x in lo.x ..= hi.x {
			if x - lo.x < t || hi.x - x < t || y - lo.y < t || hi.y - y < t {
				inspect_put(rgb, w, h, x, y, c)
			}
		}
	}
}

// Digits 3 wide, 5 tall: a row of 3 bits a line, top first.
@(private = "file")
INSPECT_DIGITS := [10][5]u8{
	{7, 5, 5, 5, 7}, {2, 6, 2, 2, 7}, {7, 1, 7, 4, 7}, {7, 1, 7, 1, 7}, {5, 5, 7, 1, 1},
	{7, 4, 7, 1, 7}, {7, 4, 7, 5, 7}, {7, 1, 1, 1, 1}, {7, 5, 7, 5, 7}, {7, 5, 7, 1, 7},
}

// The number n at p, each dot s pixels, on a black plate.
@(private = "file")
inspect_number :: proc(rgb: []u8, w, h: i32, n: int, p: [2]i32, s: i32, c: [3]u8) {
	digits := fmt.tprintf("%d", n)
	cw := 4 * s
	for y in p.y - s ..< p.y + 6 * s {
		for x in p.x - s ..< p.x + i32(len(digits)) * cw {
			inspect_put(rgb, w, h, x, y, {0, 0, 0})
		}
	}
	for ch, i in digits {
		g := INSPECT_DIGITS[ch - '0']
		for row in 0 ..< i32(5) {
			for col in 0 ..< i32(3) {
				if g[row] & (4 >> u32(col)) == 0 {
					continue
				}
				for dy in 0 ..< s {
					for dx in 0 ..< s {
						inspect_put(rgb, w, h, p.x + i32(i) * cw + col * s + dx, p.y + row * s + dy, c)
					}
				}
			}
		}
	}
}

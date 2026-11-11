// Loading upscaled textures (render/pack.odin): PNGs under upscale/carregar/
// (any subfolders) named as the in-game dump names them,
//
//   <page x>_<page y>_<clut x>_<clut y>_<u>_<v>_<w>x<h>[_t<depth>[_<hash>]].png
//
// at any whole multiple of the original size (2x, 4x ... up to 16x), drawn
// in their place in full colour on the GPU backend. Names without the depth
// (older dumps) are tried as 4- and 8-bit. Loaded at start and whenever
// [assets] load is turned on in the Painel.
package qol

import "core:fmt"
import "core:image"
import "core:image/png"
import "core:os"
import "core:path/filepath"
import "core:strconv"
import "core:strings"

import render "ps:psx/render"

@(private = "file")
PACK_DIR :: "upscale/carregar"

// Read every image and hand them to the renderer (or clear it when off).
@(private)
texture_pack_load :: proc() {
	if !config.assets_load {
		render.pack_build(nil)
		return
	}
	imgs: [dynamic]render.Pack_Image
	defer {
		for im in imgs {
			delete(im.argb)
		}
		delete(imgs)
	}
	if !os.exists(PACK_DIR) {
		os.make_directory_all(PACK_DIR)
	}
	w := os.walker_create_path(PACK_DIR)
	defer os.walker_destroy(&w)
	bad := 0
	for fi in os.walker_walk(&w) {
		if fi.type == .Directory || !strings.has_suffix(strings.to_lower(fi.name, context.temp_allocator), ".png") {
			continue
		}
		if !pack_image_add(&imgs, fi.fullpath, fi.name) {
			bad += 1
		}
	}
	render.pack_build(imgs[:])
	if len(imgs) > 0 || bad > 0 {
		fmt.eprintf("texture pack: %d images loaded (%d words), %d skipped\n", len(imgs), render.pack_words(), bad)
	}
}

@(private = "file")
pack_image_add :: proc(imgs: ^[dynamic]render.Pack_Image, path, name: string) -> bool {
	stem := filepath.stem(name)
	parts := strings.split(stem, "_", context.temp_allocator)
	if len(parts) < 7 {
		return false
	}
	n: [6]i32
	for i in 0 ..< 6 {
		v, ok := strconv.parse_int(parts[i])
		if !ok {
			return false
		}
		n[i] = i32(v)
	}
	wh := strings.split(parts[6], "x", context.temp_allocator)
	if len(wh) != 2 {
		return false
	}
	tw, ok1 := strconv.parse_int(wh[0])
	th, ok2 := strconv.parse_int(wh[1])
	if !ok1 || !ok2 || tw < 1 || th < 1 || tw > 256 || th > 256 {
		return false
	}
	depths := []u32{0, 1}
	if len(parts) >= 8 && strings.has_prefix(parts[7], "t") {
		d, ok := strconv.parse_int(parts[7][1:])
		if !ok || d < 0 || d > 2 {
			return false
		}
		depths = []u32{u32(d)}
	}
	// The art's hash (render/sprite_dump.odin): drawn only over that art.
	art: u64 = 0
	if len(parts) >= 9 {
		v, ok := strconv.parse_u64(parts[8], 16)
		if !ok {
			return false
		}
		art = v
	}
	img, err := png.load_from_file(path, {.alpha_add_if_missing})
	if err != nil || img == nil {
		return false
	}
	defer image.destroy(img)
	if img.depth != 8 || img.channels != 4 {
		return false
	}
	// The scale: the largest power of two the image's size reaches.
	f := min(img.width / tw, img.height / th)
	if f < 1 {
		return false
	}
	scale: u32 = 0
	for scale < 4 && (2 << scale) <= f {
		scale += 1
	}
	mw, mh := tw << scale, th << scale
	px := img.pixels.buf[:]
	for d in depths {
		argb := make([]u32, mw * mh)
		for y in 0 ..< mh {
			sy := y * img.height / mh
			for x in 0 ..< mw {
				sx := x * img.width / mw
				p := px[(sy * img.width + sx) * 4:]
				argb[y * mw + x] = u32(p[3]) << 24 | u32(p[0]) << 16 | u32(p[1]) << 8 | u32(p[2])
			}
		}
		append(imgs, render.Pack_Image {
			tex_x = n[0], tex_y = n[1], tp = d, clut_x = n[2], clut_y = n[3],
			u0 = n[4], v0 = n[5], w = i32(tw), h = i32(th), scale = scale, argb = argb, hash = art,
		})
	}
	return true
}

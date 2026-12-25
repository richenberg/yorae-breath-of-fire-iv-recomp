// Loading upscaled textures (render/pack.odin): PNGs under upscale/carregar/
// (any subfolders) named as the in-game dump names them,
//
//   <page x>_<page y>_<clut x>_<clut y>_<u>_<v>_<w>x<h>[_t<depth>[_<hash>]].png
//
// at any whole multiple of the original size (2x, 4x ... up to 16x), drawn
// in their place in full colour on the GPU backend. Names without the depth
// (older dumps) are tried as 4- and 8-bit. Loaded at start and whenever
// [assets] load is turned on in the Painel, in the background
// (texture_pack_load, texture_pack_vblank).
package qol

import "core:fmt"
import "core:image"
import "core:image/png"
import "core:os"
import "core:path/filepath"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:thread"

import host "ps:psx/host"
import render "ps:psx/render"

@(private = "file")
PACK_DIR :: "upscale/carregar"

// The loading in the background: the images are read and decoded on other
// threads while the game runs on (with the original textures), and handed
// to the renderer by texture_pack_vblank once all are in. A load started
// while one runs replaces it (gen).
@(private = "file")
pack_load: struct {
	mutex:   sync.Mutex,
	gen:     int, // the load wanted; a finished load of another is dropped
	running: bool,
	// Done, waiting for texture_pack_vblank: the images and how many failed.
	ready:   bool,
	ready_gen: int,
	imgs:    [dynamic]render.Pack_Image,
	bad:     int,
}

// Start reading the images in the background (or clear the pack at once
// when off).
@(private)
texture_pack_load :: proc() {
	sync.mutex_lock(&pack_load.mutex)
	pack_load.gen += 1
	gen := pack_load.gen
	sync.mutex_unlock(&pack_load.mutex)
	// With the pack off, the TrueType text still loads the cleaned interface
	// pictures (upscale/carregar/ui/): without them the redrawn words leave
	// holes where the game's words were erased.
	if !config.assets_load && !config.text_ttf {
		render.pack_build(nil)
		return
	}
	if !os.exists(PACK_DIR) {
		os.make_directory_all(PACK_DIR)
	}
	// It takes a few seconds in the background: say so, or turning the
	// option on looks like it did nothing.
	if gen > 1 {
		host.osd_toast(tr("Carregando texturas...", "Loading textures..."))
	}
	thread.create_and_start_with_poly_data(gen, pack_load_thread, self_cleanup = true)
}

// Hand a finished load to the renderer: every vblank.
@(private)
texture_pack_vblank :: proc() {
	if !sync.atomic_load(&pack_load.ready) {
		return
	}
	sync.mutex_lock(&pack_load.mutex)
	imgs, bad, gen := pack_load.imgs, pack_load.bad, pack_load.ready_gen
	pack_load.imgs, pack_load.ready = {}, false
	current := gen == pack_load.gen && (config.assets_load || config.text_ttf)
	sync.mutex_unlock(&pack_load.mutex)
	if current {
		render.pack_tone = config.window_upscale_tone
		render.pack_build(imgs[:])
		if len(imgs) > 0 || bad > 0 {
			fmt.eprintf("texture pack: %d images loaded (%d words), %d skipped\n", len(imgs), render.pack_words(), bad)
		}
		// A load asked for in play (not the one at start): say it is done.
		if gen > 1 {
			host.osd_toast(fmt.tprintf(tr("%d texturas carregadas", "%d textures loaded"), len(imgs)))
		}
	}
	pack_images_free(&imgs)
}

@(private = "file")
pack_images_free :: proc(imgs: ^[dynamic]render.Pack_Image) {
	for im in imgs {
		delete(im.argb)
		delete(im.name)
	}
	delete(imgs^)
	imgs^ = {}
}

// The background load: list the PNGs, decode them on a thread per core,
// keep them in the folder's order.
@(private = "file")
pack_load_thread :: proc(gen: int) {
	files: [dynamic][2]string // full path, name
	defer {
		for f in files {
			delete(f[0])
			delete(f[1])
		}
		delete(files)
	}
	// The interface pictures (upscale/carregar/ui/) are cleaned of their
	// words, which the TrueType text redraws (labels.odin): without it they
	// would show no text, so the game's own pictures stay.
	with_ui := config.text_ttf
	only_ui := !config.assets_load
	w := os.walker_create_path(PACK_DIR)
	for fi in os.walker_walk(&w) {
		if fi.type == .Directory || !strings.has_suffix(strings.to_lower(fi.name, context.temp_allocator), ".png") {
			continue
		}
		if !with_ui || only_ui {
			path, _ := strings.replace_all(strings.to_lower(fi.fullpath, context.temp_allocator), "\\", "/", context.temp_allocator)
			if strings.contains(path, "carregar/ui/") != only_ui {
				continue
			}
		}
		append(&files, [2]string{strings.clone(fi.fullpath), strings.clone(fi.name)})
	}
	os.walker_destroy(&w)
	Work :: struct {
		files: [][2]string,
		out:   [][dynamic]render.Pack_Image, // per file
		ok:    []bool,
		next:  int, // the next file to take (atomic)
	}
	work := Work {
		files = files[:],
		out   = make([][dynamic]render.Pack_Image, len(files)),
		ok    = make([]bool, len(files)),
	}
	defer delete(work.out)
	defer delete(work.ok)
	n := clamp(os.get_processor_core_count() - 1, 1, 8)
	threads := make([]^thread.Thread, n)
	defer delete(threads)
	for &t in threads {
		t = thread.create_and_start_with_poly_data(&work, proc(work: ^Work) {
			for {
				i := sync.atomic_add(&work.next, 1)
				if i >= len(work.files) {
					return
				}
				work.ok[i] = pack_image_add(&work.out[i], work.files[i][0], work.files[i][1])
				free_all(context.temp_allocator)
			}
		})
	}
	thread.join_multiple(..threads)
	for t in threads {
		thread.destroy(t)
	}
	imgs: [dynamic]render.Pack_Image
	bad := 0
	for &o, i in work.out {
		if !work.ok[i] {
			bad += 1
		}
		append(&imgs, ..o[:])
		delete(o)
	}
	sync.mutex_lock(&pack_load.mutex)
	if pack_load.ready {
		pack_images_free(&pack_load.imgs)
	}
	pack_load.imgs, pack_load.bad, pack_load.ready_gen = imgs, bad, gen
	sync.atomic_store(&pack_load.ready, true)
	sync.mutex_unlock(&pack_load.mutex)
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
			u0 = n[4], v0 = n[5], w = i32(tw), h = i32(th), scale = scale, argb = argb, hash = art, name = strings.clone(path),
		})
	}
	return true
}

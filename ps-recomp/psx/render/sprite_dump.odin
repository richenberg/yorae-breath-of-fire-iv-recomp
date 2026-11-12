// Collecting the game's art for upscaling (not a PS1 feature): with
// SPRITES=<dir> (or a port's option, sprite_dump_dir_set), every 4- or 8-bit
// texture sheet the game draws from (a texture page as drawn with one CLUT)
// is written as one PNG holding every part of it that was drawn: the texels
// a draw used are opaque in the CLUT's colours (index 0 transparent), the
// rest of the sheet's box is left clear (the texture loader takes the
// game's own texel there). One picture per sheet, not one per polygon, so an
// upscaler sees whole sprites and tiles with their neighbours.
//
// A sheet's page is copied at its first draw, so its picture is of what VRAM
// held then even after the game loads other art there; when the page
// changes (vram_gen), the sheet is written and a new one starts. Names:
//
//   <page x>_<page y>_<clut x>_<clut y>_<u>_<v>_<w>x<h>_t<depth>_<hash>.png
//
// u, v, w, h the box of the texels drawn, hash (16 hex digits) of the page's
// halfwords under that box (tex_hash): the loader (pack.odin) draws the
// upscaled copy only while VRAM holds that same art.
package psx_render

import "core:fmt"
import "core:os"
import "core:sync"

import "ps:core"

@(private = "file")
Sheet :: struct {
	tex_x, tex_y:   i32,
	tp:             u32,
	clut_x, clut_y: i32,
	sig:            u32, // vram_gen_sig of the page when copied
	page:           []u16, // the page's halfwords, PAGE_H rows of its width
	clut:           [256]u16, // the brightest the CLUT was seen
	clut_lit:       i32,
	used:           []bool, // per texel, 256 x 256
	u0, v0, u1, v1: i32, // box of the texels used, inclusive
	grown:          bool, // used more since last written
	dir:            string, // the subfolder at its first draw
	written:        string, // the file last written for it
	key:            u64,
	// Draws of it by kind (its folder: the most drawn).
	draws:          [Dump_Kind]int,
}

@(private = "file")
PAGE_H :: 256

@(private = "file")
STREAMED :: 6

@(private = "file")
sprites: struct {
	dir:    string,
	sheets: map[u64]^Sheet,
	tick:   int,
	// The words drawn as their own rectangle (a replaced region's hit, not a
	// frame drawn round it): page, CLUT, box and its texels' hash then, so a
	// sheet names only the words its art really holds (the same place shows
	// other art on other screens).
	words:  map[u64]bool,
	// A page+CLUT whose art keeps changing (a character's animation frames
	// streamed into one slot): its sheets are pieces of frames, not art to
	// upscale. Past STREAMED changes it is dropped, its files removed.
	changes:  map[u64]int,
	streamed: map[u64]bool,
	files:    map[u64][dynamic]string,
	lock:   sync.Mutex,
}

sprites_on :: #force_inline proc() -> bool {
	return sprites.dir != ""
}

@(private = "file")
word_key :: proc(tex_x, tex_y: i32, tp: u32, clut_x, clut_y, u0, v0, w, h: i32, art: u64) -> u64 {
	k := art
	for n in ([9]i64{i64(tex_x), i64(tex_y), i64(tp), i64(clut_x), i64(clut_y), i64(u0), i64(v0), i64(w), i64(h)}) {
		k = (k ~ u64(n)) * 0x100000001b3
	}
	return k
}

// A replaced region drawn as itself with this CLUT (replace_find).
sprite_word_seen :: proc(r: ^Replace_Region, clut_x, clut_y: i32) {
	art := tex_hash_vram(r.tex_x, r.tex_y, r.tp, r.u0, r.v0, r.u0 + r.w - 1, r.v0 + r.h - 1)
	k := word_key(r.tex_x, r.tex_y, r.tp, clut_x, clut_y, r.u0, r.v0, r.w, r.h, art)
	sync.mutex_lock(&sprites.lock)
	sprites.words[k] = true
	sync.mutex_unlock(&sprites.lock)
}

sprite_dump_init :: proc() {
	sprites.dir = core.env("SPRITES", context.allocator)
}

// Start or stop dumping into dir ("" stops), as SPRITES does: a port's
// option to collect the game's art for upscaling. Stopping writes what is
// pending.
sprite_dump_dir_set :: proc(dir: string) {
	if dir == sprites.dir {
		return
	}
	sprite_dump_flush(true)
	delete(sprites.dir)
	sprites.dir = dir == "" ? "" : fmt.aprintf("%s", dir)
}

// The folder under the dump directory the next sheets go to (the port
// names it by screen: field map, battle, menu), "" for the directory itself.
sprite_dump_subdir := ""

// Once a vblank (the port's): sheets that grew are written every so often,
// so the files are there while the game runs.
sprite_dump_tick :: proc() {
	sprites.tick += 1
	if sprites.tick % 30 == 0 && sprites.dir != "" {
		sprite_dump_flush(false)
	}
}

@(private)
sprite_dump :: proc(vs: []Vertex, m: ^Prim_Mode, kind: Dump_Kind) {
	if sprites.dir == "" || !m.textured || gpu.tp > 1 {
		return
	}
	u0, v0, u1, v1 := i32(255), i32(255), i32(0), i32(0)
	for v in vs {
		u0, v0 = min(u0, v.u), min(v0, v.v)
		u1, v1 = max(u1, v.u), max(v1, v.v)
	}
	sprite_rect(u0, v0, u1 - u0 + 1, v1 - v0 + 1, m, kind)
}

// What a sheet is drawn as, for its folder: a map's 3D scenery (what an
// upscaler is for), the scene's sprites (characters, enemies: pixel art),
// effects (see-through: spells, glows) or the interface (menus, HUD, portraits).
Dump_Kind :: enum {
	Ui,
	Sprite,
	Scenery,
	Effect,
}

// Halfwords a sheet's page is wide at colour depth tp.
@(private = "file")
page_w :: #force_inline proc(tp: u32) -> i32 {
	return tp == 0 ? 64 : 128
}

@(private)
sprite_rect :: proc(u0, v0, w, h: i32, m: ^Prim_Mode, kind := Dump_Kind.Ui) {
	if sprites.dir == "" || !m.textured || gpu.tp > 1 || w <= 0 || h <= 0 {
		return
	}
	tp := gpu.tp
	key := u64(gpu.tex_x) | u64(gpu.tex_y) << 10 | u64(tp) << 20 | u64(m.clut_x) << 22 | u64(m.clut_y) << 32
	sig := vram_gen_sig(gpu.tex_x, gpu.tex_y, page_w(tp), PAGE_H)
	if key in sprites.streamed {
		return
	}
	s := sprites.sheets[key]
	if s != nil && s.sig != sig {
		sprites.changes[key] += 1
		if sprites.changes[key] >= STREAMED {
			sprites.streamed[key] = true
			for f in sprites.files[key] {
				os.remove(f)
				i := len(f) - 1
				for i >= 0 && f[i] != '/' {
					i -= 1
				}
				os.remove(fmt.tprintf("%s/_palavras/%s.txt", f[:max(i, 0)], f[i + 1:len(f) - 4]))
			}
			sheet_free(s)
			delete_key(&sprites.sheets, key)
			return
		}
		sheet_write(s)
		sheet_free(s)
		delete_key(&sprites.sheets, key)
		s = nil
	}
	if s == nil {
		s = new(Sheet)
		s^ = {tex_x = gpu.tex_x, tex_y = gpu.tex_y, tp = tp, clut_x = m.clut_x, clut_y = m.clut_y, sig = sig, key = key}
		pw := page_w(tp)
		s.page = make([]u16, int(pw * PAGE_H))
		for y in i32(0) ..< PAGE_H {
			for x in i32(0) ..< pw {
				s.page[y * pw + x] = vram_at(gpu.tex_x + x, gpu.tex_y + y)^
			}
		}
		s.used = make([]bool, 256 * 256)
		s.u0, s.v0, s.u1, s.v1 = 256, 256, -1, -1
		s.clut_lit = -1
		s.dir = fmt.aprintf("%s", sprite_dump_subdir)
		sprites.sheets[key] = s
	}
	s.draws[kind] += 1
	// The CLUT at its brightest (fades darken it for a while).
	n := tp == 0 ? 16 : 256
	lit: i32 = 0
	for i in 0 ..< n {
		c := vram_at(m.clut_x + i32(i), m.clut_y)^
		lit += i32(c & 31) + i32(c >> 5 & 31) + i32(c >> 10 & 31)
	}
	if lit > s.clut_lit {
		s.clut_lit = lit
		for i in 0 ..< n {
			s.clut[i] = vram_at(m.clut_x + i32(i), m.clut_y)^
		}
	}
	for y in v0 ..< v0 + h {
		for x in u0 ..< u0 + w {
			u, v := x & 255, y & 255
			if !s.used[v * 256 + u] {
				s.used[v * 256 + u] = true
				s.grown = true
				s.u0, s.v0 = min(s.u0, u), min(s.v0, v)
				s.u1, s.v1 = max(s.u1, u), max(s.v1, v)
			}
		}
	}
}

// Write every sheet that grew; with `all`, also forget them (dumping stops).
sprite_dump_flush :: proc(all: bool) {
	for key, s in sprites.sheets {
		if s.grown {
			sheet_write(s)
		}
		if all {
			sheet_free(s)
		}
	}
	if all {
		clear(&sprites.sheets)
	}
}

@(private = "file")
sheet_free :: proc(s: ^Sheet) {
	delete(s.page)
	delete(s.used)
	delete(s.dir)
	delete(s.written)
	free(s)
}

// The texel's CLUT index in a sheet's copy of its page.
@(private = "file")
sheet_index :: #force_inline proc(s: ^Sheet, u, v: i32) -> u16 {
	pw := page_w(s.tp)
	if s.tp == 0 {
		return s.page[v * pw + (u >> 2)] >> (u32(u & 3) * 4) & 0xf
	}
	return s.page[v * pw + (u >> 1)] >> (u32(u & 1) * 8) & 0xff
}

@(private = "file")
sheet_write :: proc(s: ^Sheet) {
	s.grown = false
	if s.u1 < s.u0 || sprites.dir == "" {
		return
	}
	w, h := s.u1 - s.u0 + 1, s.v1 - s.v0 + 1
	rgba := make([]u8, w * h * 4, context.temp_allocator)
	opaque := 0
	for y in i32(0) ..< h {
		for x in i32(0) ..< w {
			u, v := s.u0 + x, s.v0 + y
			if !s.used[v * 256 + u] {
				continue
			}
			c := s.clut[sheet_index(s, u, v)]
			if c == 0 {
				continue
			}
			p := rgba[(y * w + x) * 4:]
			p[0], p[1], p[2], p[3] = u8(c & 31) << 3, u8((c >> 5) & 31) << 3, u8((c >> 10) & 31) << 3, 255
			opaque += 1
		}
	}
	if opaque == 0 {
		return
	}
	hx0, hx1 := tex_hx(s.tp, s.u0), tex_hx(s.tp, s.u1)
	pw := page_w(s.tp)
	hsh := tex_hash_rows(s.page[:], pw, hx0, hx1, s.v0, s.v1)
	// Scenery (cenario/) apart from the pixel art (sprites/, ui/).
	most := Dump_Kind.Ui
	for k in Dump_Kind {
		if s.draws[k] > s.draws[most] {
			most = k
		}
	}
	names := [Dump_Kind]string{.Ui = "ui", .Sprite = "sprites", .Scenery = "cenario", .Effect = "efeitos"}
	kind := names[most]
	dir := fmt.tprintf("%s/%s", sprites.dir, kind)
	if s.dir != "" {
		dir = fmt.tprintf("%s/%s/%s", sprites.dir, kind, s.dir)
	}
	if !os.exists(dir) {
		os.make_directory_all(dir)
	}
	path := fmt.tprintf("%s/%d_%d_%d_%d_%d_%d_%dx%d_t%d_%016x.png", dir, s.tex_x, s.tex_y, s.clut_x, s.clut_y, s.u0, s.v0, w, h, s.tp, hsh)
	if s.written != "" && s.written != path {
		os.remove(s.written)
		i := len(s.written) - 1
		for i >= 0 && s.written[i] != '/' {
			i -= 1
		}
		os.remove(fmt.tprintf("%s/_palavras/%s.txt", s.written[:max(i, 0)], s.written[i + 1:len(s.written) - 4]))
	}
	if !core.png_write(path, rgba, int(w), int(h), 4) {
		fmt.eprintln(core.ENV_PREFIX + "SPRITES: png write failed:", path)
		return
	}
	delete(s.written)
	s.written = fmt.aprintf("%s", path)
	if s.key not_in sprites.files {
		sprites.files[s.key] = {}
	}
	append(&sprites.files[s.key], fmt.aprintf("%s", path))
	sheet_words(s, dir, path)
}

// Beside the sheet, in _palavras/<name>.txt: the boxes (u v w h) of the
// words drawn with this art, for tools/assets/ui_guide.py.
@(private = "file")
sheet_words :: proc(s: ^Sheet, dir, path: string) {
	pw := page_w(s.tp)
	out: [dynamic]u8
	out.allocator = context.temp_allocator
	sync.mutex_lock(&sprites.lock)
	for &r in replace.regions {
		if r.tex_x != s.tex_x || r.tex_y != s.tex_y || r.tp != s.tp || r.v0 + r.h > PAGE_H {
			continue
		}
		art := tex_hash_rows(s.page[:], pw, tex_hx(s.tp, r.u0), tex_hx(s.tp, r.u0 + r.w - 1), r.v0, r.v0 + r.h - 1)
		if word_key(r.tex_x, r.tex_y, r.tp, s.clut_x, s.clut_y, r.u0, r.v0, r.w, r.h, art) in sprites.words {
			line := fmt.tprintf("%d %d %d %d\n", r.u0, r.v0, r.w, r.h)
			append(&out, ..transmute([]u8)line)
		}
	}
	sync.mutex_unlock(&sprites.lock)
	wdir := fmt.tprintf("%s/_palavras", dir)
	name := path[len(dir) + 1:]
	txt := fmt.tprintf("%s/%s.txt", wdir, name[:len(name) - 4])
	if len(out) == 0 {
		os.remove(txt)
		return
	}
	if !os.exists(wdir) {
		os.make_directory_all(wdir)
	}
	_ = os.write_entire_file(txt, out[:])
}

// The halfword column of texel u at depth tp.
tex_hx :: #force_inline proc(tp: u32, u: i32) -> i32 {
	return tp == 0 ? u >> 2 : tp == 1 ? u >> 1 : u
}

// Hash of halfwords hx0..hx1, rows y0..y1 (inclusive) of rows w wide.
tex_hash_rows :: proc(rows: []u16, w, hx0, hx1, y0, y1: i32) -> u64 {
	h: u64 = 0xcbf29ce484222325
	for y in y0 ..= y1 {
		for x in hx0 ..= hx1 {
			c := rows[y * w + x]
			h = (h ~ u64(c & 0xff)) * 0x100000001b3
			h = (h ~ u64(c >> 8)) * 0x100000001b3
		}
	}
	return h
}

// The same hash over VRAM: texels u0..u1, v0..v1 of the page at tex_x, tex_y.
tex_hash_vram :: proc(tex_x, tex_y: i32, tp: u32, u0, v0, u1, v1: i32) -> u64 {
	h: u64 = 0xcbf29ce484222325
	for y in v0 ..= v1 {
		for x in tex_hx(tp, u0) ..= tex_hx(tp, u1) {
			c := vram_at(tex_x + x, tex_y + y)^
			h = (h ~ u64(c & 0xff)) * 0x100000001b3
			h = (h ~ u64(c >> 8)) * 0x100000001b3
		}
	}
	return h
}

// VRAM's generations: a counter per 64 x 64 halfword cell, bumped by every
// write there (hi_touch), so a sheet or an upscaled picture can tell when
// its page changed.
@(private = "file")
GEN_SHIFT :: 6
vram_gen: [VRAM_H >> GEN_SHIFT][VRAM_W >> GEN_SHIFT]u32
vram_gen_any: u32

@(private)
vram_gen_bump :: #force_inline proc(x, y, w, h: i32) #no_bounds_check {
	if w <= 0 || h <= 0 {
		return
	}
	cx0, cx1 := (x & (VRAM_W - 1)) >> GEN_SHIFT, ((x + w - 1) & (VRAM_W - 1)) >> GEN_SHIFT
	cy0, cy1 := (y & (VRAM_H - 1)) >> GEN_SHIFT, ((y + h - 1) & (VRAM_H - 1)) >> GEN_SHIFT
	if cx1 < cx0 {cx0, cx1 = 0, (VRAM_W >> GEN_SHIFT) - 1}
	if cy1 < cy0 {cy0, cy1 = 0, (VRAM_H >> GEN_SHIFT) - 1}
	for cy in cy0 ..= cy1 {
		for cx in cx0 ..= cx1 {
			vram_gen[cy][cx] += 1
		}
	}
	vram_gen_any += 1
}

// A signature of the generations of the cells under an area.
vram_gen_sig :: proc(x, y, w, h: i32) -> u32 #no_bounds_check {
	s: u32 = 0
	for cy in (y >> GEN_SHIFT) ..= ((y + h - 1) >> GEN_SHIFT) {
		for cx in (x >> GEN_SHIFT) ..= ((x + w - 1) >> GEN_SHIFT) {
			s = s * 31 + vram_gen[cy & (VRAM_H >> GEN_SHIFT - 1)][cx & (VRAM_W >> GEN_SHIFT - 1)]
		}
	}
	return s
}

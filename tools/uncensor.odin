// Restore the scenes the US release censored, from the "Breath of Fire IV
// Uncensored" patcher (Navarchos, Lazarus_DS, FlamePurge; GPLv2), into this
// checkout's own disc image, so the port recompiles and plays the uncensored
// game. The Odin form of tools/uncensor.py, for the installer, which has no
// Python.
//
// Run from the top of the checkout after setup (disc/ extracted). The patcher
// itself is not shipped with this project: the player supplies it. What this
// does, as the patcher does it, but on the image in place:
//
// - applies its xdelta patches (the patcher's xdelta3.exe) to GAME.EMI,
//   AREAM027.EMI, AREAM031.EMI and AREAD157.EMI; its Identify patches are
//   left out (the port restores Identify itself);
// - copies the textures the patcher's transfer0 copies (AREAD013 into
//   AREAM027);
// - writes each file back into "Breath of Fire IV (Track 1).bin" (the original
//   kept as "... (Track 1).bin.orig"): in its own sectors when its size is
//   unchanged, else at the end of the track with the executable's file table
//   pointed there; and into disc/;
// - marks disc/.uncensored with the new executable's SHA-1 (setup accepts it)
//   and removes overlays/ so setup extracts them again.
//
// With --jp, the third scene too (Emperor Soniel's death, AREAD145.EMI), as
// the patcher's transfer1 builds it from the Japanese release (SLPS-02728):
// the US file's sections, the Japanese portraits and two pieces of the
// scene's script, the patcher's byte and pointer fixes, then its xdelta; and
// GAME2's pointer in GAME.EMI to the script's moved part.
//
// The sectors written keep the headers of sector 16 with only the time code
// changed, and the EDC and ECC of sector 16 as they are: as uncensor.py does,
// and the port and emulators read the user data only.
package tools

import "core:os"
import "core:strings"

UNCENSOR_USAGE :: `Usage: bof4tools uncensor <patcher folder> [--jp <Japanese Track 1 .bin>]
  Run from the top of the checkout after setup. Then run setup again.`

UNCENSOR_TABLE :: "tools/file_table.tsv"
UNCENSOR_TMP :: "disc_uncensor_tmp"
// In SLUS_013.24 (loaded at 0x800f8800).
UNCENSOR_FILE_TABLE_OFF :: FILE_TABLE - FILE_TABLE_EXE_BASE + 0x800

// The patcher's executable patches (SLUS_013.24*.xdelta) only move the file
// table's entries for its own rebuilt image (every file after a grown one a
// sector later): an image patched in place keeps the files where they are,
// so the executable takes only the moved files' new places.
Uncensor_Patch :: struct {
	xdelta: string,
	path:   string, // under disc/
}

UNCENSOR_PATCHES := [?]Uncensor_Patch {
	{"GAME.EMI.xdelta", "BIN/SYSTEM/GAME.EMI"},
	{"AREAM027.EMI.xdelta", "BIN/WORLD/AREAM027.EMI"},
	{"AREAM031.EMI.xdelta", "BIN/WORLD/AREAM031.EMI"},
	{"AREAD157.EMI.xdelta", "BIN/WORLD/AREAD157.EMI"},
}

// A patched file: its path under disc/ and where it is now.
Uncensor_Out :: struct {
	path: string,
	src:  string,
}

uncensor_main :: proc(args: []string) {
	args := args
	jp := ""
	for i in 0 ..< len(args) {
		if args[i] == "--jp" {
			if i + 1 >= len(args) {
				fail("%s", UNCENSOR_USAGE)
			}
			jp = args[i + 1]
			args = slice_remove(args, i, 2)
			break
		}
	}
	usage(args, UNCENSOR_USAGE, 1)
	res := join(args[0], "resources")
	xd := join(res, "xdelta3.exe")
	if !os.is_file(xd) {
		fail("not the patcher's folder (resources/xdelta3.exe missing)")
	}
	if !os.is_file("disc/SLUS_013.24") {
		fail("run setup first (disc/ missing)")
	}
	if os.is_file("disc/.uncensored") {
		fail("already uncensored (disc/.uncensored)")
	}
	lbas := uncensor_file_lbas()
	orig := concat(SETUP_BIN, ".orig")
	if !os.is_file(orig) {
		if err := os.copy_file(orig, SETUP_BIN); err != nil {
			fail("%s: %v", orig, err)
		}
	}
	make_dirs(UNCENSOR_TMP)
	out: [dynamic]Uncensor_Out
	for p in UNCENSOR_PATCHES {
		dst := join(UNCENSOR_TMP, filepath_base(p.path))
		uncensor_xdelta(xd, join("disc", p.path), join(res, p.xdelta), dst)
		append(&out, Uncensor_Out{p.path, dst})
		print("patched %s", p.path)
	}
	uncensor_transfer0(read_file("disc/BIN/WORLD/AREAD013.EMI"), uncensor_find(&out, "BIN/WORLD/AREAM027.EMI"))
	print("transfer0: AREAD013 -> AREAM027")
	if jp != "" {
		jp_file := uncensor_iso_file(jp, "BIN/WORLD/AREAD145.EMI")
		built := join(UNCENSOR_TMP, "AREAD145tmp.EMI")
		write_file(built, uncensor_transfer1(read_file("disc/BIN/WORLD/AREAD145.EMI"), jp_file))
		dst := join(UNCENSOR_TMP, "AREAD145.EMI")
		uncensor_xdelta(xd, built, join(res, "AREAD145.EMI.xdelta"), dst)
		append(&out, Uncensor_Out{"BIN/WORLD/AREAD145.EMI", dst})
		print("third scene: AREAD145 from the Japanese release")
		// GAME2: GAME.EMI's pointer into the scene's script, 200 bytes on.
		game := uncensor_find(&out, "BIN/SYSTEM/GAME.EMI")
		game2 := join(UNCENSOR_TMP, "GAME2.EMI")
		uncensor_xdelta(xd, game^, join(res, "GAME2.EMI.xdelta"), game2)
		game^ = game2
		print("third scene: GAME.EMI pointer")
	}

	img, err := os.open(SETUP_BIN, {.Read, .Write})
	if err != nil {
		fail("%s: %v", SETUP_BIN, err)
	}
	template := make([]u8, RAW_SECTOR) // a Form 1 data sector to copy headers from
	os.read_at(img, template, PVD_SECTOR * RAW_SECTOR)
	size, _ := os.file_size(img)
	end := int(size) / RAW_SECTOR
	slus := read_file("disc/SLUS_013.24")
	Moved :: struct {
		path:     string,
		from, to: int,
	}
	moved: [dynamic]Moved
	for o in out {
		new := read_file(o.src)
		old_size := len(read_file(join("disc", o.path)))
		entry, found := lbas[o.path]
		if !found {
			fail("%s is not in %s", o.path, UNCENSOR_TABLE)
		}
		index, lba := entry[0], entry[1]
		if (len(new) + 2047) / 2048 <= (old_size + 2047) / 2048 {
			uncensor_write_sectors(img, lba, new, template)
		} else {
			at := UNCENSOR_FILE_TABLE_OFF + index * 4
			if int(u32le(slus, at)) != lba {
				fail("the executable's file table does not hold %s at %d: not touching the image", o.path, lba)
			}
			uncensor_write_sectors(img, end, new, template)
			put_u32(slus, at, u32(end))
			append(&moved, Moved{o.path, lba, end})
			end += (len(new) + 2047) / 2048
		}
	}
	// The executable, found in the ISO directory (it is not in the game's
	// own table).
	uncensor_write_sectors(img, uncensor_slus_lba(img), slus, template)
	os.close(img)
	write_file("disc/SLUS_013.24", slus)
	for o in out {
		write_file(join("disc", o.path), read_file(o.src))
	}
	os.remove_all(UNCENSOR_TMP)
	for m in moved {
		print("moved %s from LBA %d to %d", m.path, m.from, m.to)
	}
	sha := sha1_hex(slus)
	write_file("disc/.uncensored", transmute([]u8)concat(sha, "\n"))
	if os.is_dir("overlays") {
		os.remove_all("overlays")
	}
	print("uncensored; executable %s - now run setup again to recompile", sha)
}

// The path's last element.
filepath_base :: proc(path: string) -> string {
	i := strings.last_index_byte(path, '/')
	return i < 0 ? path : path[i + 1:]
}

// `s` without the `n` elements from `at`.
slice_remove :: proc(s: []string, at, n: int) -> []string {
	r := make([dynamic]string)
	append(&r, ..s[:at])
	append(&r, ..s[at + n:])
	return r[:]
}

// Where the patched file `path` is now, for transfer0 to change in place and
// GAME2 to replace.
uncensor_find :: proc(out: ^[dynamic]Uncensor_Out, path: string) -> ^string {
	for &o in out {
		if o.path == path {
			return &o.src
		}
	}
	fail("%s was not patched", path)
}

// Runs the patcher's xdelta3 to apply `patch` to `src`, writing `dst`.
uncensor_xdelta :: proc(xd, src, patch, dst: string) {
	state, _, _, err := os.process_exec({command = {xd, "-d", "-f", "-s", src, patch, dst}}, context.allocator)
	if err != nil || !state.success {
		fail("%s failed on %s", xd, patch)
	}
}

// file_table.tsv as path -> (index, lba).
uncensor_file_lbas :: proc() -> map[string][2]int {
	lbas: map[string][2]int
	for line in strings.split_lines(string(read_file(UNCENSOR_TABLE))) {
		f := strings.split(line, "\t")
		if len(f) >= 3 {
			lbas[f[2]] = {int(parse_hex(f[0])), parse_int(f[1])}
		}
	}
	return lbas
}

// `d[from:to]` with the end held to the data's, as Python slices.
uncensor_sub :: proc(d: []u8, from, to: int) -> []u8 {
	return d[min(from, len(d)):min(to, len(d))]
}

// transfer0.c: three runs of 16 x 20 bytes, every 64, AREAD013 -> AREAM027.
uncensor_transfer0 :: proc(s: []u8, dst: ^string) {
	SB :: 0xA4000
	TB :: 0xBB000
	t := read_file(dst^)
	bases := [3][2]int {
		{SB + 0x2C, TB + 0x1C14},
		{SB + 0x2C + 16 * 64, TB + 0x2814},
		{SB + 0x102C, TB + 0x2814 + 16 * 64},
	}
	for b in bases {
		for i in 0 ..< 16 {
			copy(t[b[1] + i * 64:b[1] + i * 64 + 20], s[b[0] + i * 64:b[0] + i * 64 + 20])
		}
	}
	write_file(dst^, t)
}

// A file's bytes from a Mode 2 disc image, by its ISO 9660 path.
uncensor_iso_file :: proc(image, path: string) -> []u8 {
	img := image_open(image)
	lba, size := iso_root(img)
	for part in strings.split(strings.to_upper(path), "/") {
		found := false
		for r in iso_records(img, lba, size) {
			if r.name == part {
				lba, size = r.lba, r.size
				found = true
				break
			}
		}
		if !found {
			fail("%s: %s not found", image, path)
		}
	}
	return image_extent(img, lba, size)
}

// transfer1.c: the third scene's AREAD145.EMI from the US and JP files.
uncensor_transfer1 :: proc(us, jp: []u8) -> []u8 {
	JP_PORTRAIT :: 0xD7800
	JP_INSERT0 :: 0xDFDDC
	JP_INSERT1 :: 0xDFE70
	EN_JUMP :: 0xD5800
	t: [dynamic]u8
	append(&t, ..uncensor_sub(us, 0, 2048))
	addr := 0x800
	for i in 0 ..< 11 {
		size := int(u32le(us, 0x10 + i * 16))
		if size % 2048 != 0 {
			size += 2048 - size % 2048
		}
		append(&t, ..uncensor_sub(us, addr, addr + size))
		addr += size
	}
	append(&t, ..uncensor_sub(jp, JP_PORTRAIT, JP_PORTRAIT + 28672))
	o := EN_JUMP
	for n in ([2]int{2048, 3564}) {
		append(&t, ..uncensor_sub(us, o, o + n))
		o += n
	}
	append(&t, ..uncensor_sub(jp, JP_INSERT0, JP_INSERT0 + 4))
	append(&t, ..uncensor_sub(us, o, o + 144))
	o += 144
	append(&t, ..uncensor_sub(jp, JP_INSERT1, JP_INSERT1 + 196))
	append(&t, ..uncensor_sub(us, o, o + 6332))
	t[0xC0], t[0xC1] = 0x00, 0x70
	t[0xE0], t[0xE1] = 0x4c, 0x22
	Fix :: struct {
		value: u8,
		offs:  []int,
	}
	fixes := [?]Fix {
		{0xD1, {0xD6778, 0xD682C, 0xD6908, 0xD6A48, 0xD6BF4, 0xD6CE4, 0xD6DBC, 0xD6E80}},
		{0x8F, {0xD6D04}},
		{0x8A, {0xD6D18}},
		{0x5B, {0xD6DD4}},
		{0x28, {0xD6DE8}},
		{0x12, {0xD6DEC, 0xD6E88, 0xD6EC8, 0xD6F28}},
		{0xB8, {0xD6E8D}},
		{0x46, {0xD6E95, 0xD6EA9, 0xD6F3D}},
		{0xA9, {0xD6ECD, 0xD6F35}},
		{0x72, {0xD6F2D, 0xD6F41}},
	}
	for f in fixes {
		for off in f.offs {
			t[0x2000 + off] = f.value
		}
	}
	bump :: proc(t: []u8, at: int) {
		put_u32(t, at, u32le(t, at) + 200)
	}
	for off in ([?]int{0xD6FA4, 0xD6FA8, 0xD6FB0, 0xD6FD8, 0xD6FFC, 0xD7030, 0xD7068, 0xD7E8C}) {
		bump(t[:], 0x2000 + off)
	}
	Table :: struct {
		off, n: int,
	}
	for tb in ([?]Table{{0xD70C4, 12}, {0xD7B10, 31}, {0xD7E18, 23}, {0xD820C, 13}}) {
		for j in 0 ..< tb.n {
			at := 0x2000 + tb.off + j * 4
			if u32le(t[:], at) > 0x801F1680 {
				bump(t[:], at)
			}
		}
	}
	return t[:]
}

uncensor_bcd :: proc(n: int) -> u8 {
	return u8(n / 10 << 4 | n % 10)
}

// `data` into sectors from `lba` (user data only), headers from `template`.
uncensor_write_sectors :: proc(img: ^os.File, lba: int, data: []u8, template: []u8) {
	sec := make([]u8, RAW_SECTOR)
	for k := 0; k < len(data); k += USER_SIZE {
		copy(sec, template)
		n := min(USER_SIZE, len(data) - k)
		copy(sec[USER_OFFSET:USER_OFFSET + USER_SIZE], data[k:k + n])
		for i in USER_OFFSET + n ..< USER_OFFSET + USER_SIZE {
			sec[i] = 0
		}
		a := lba + k / USER_SIZE + 150
		sec[12], sec[13], sec[14] = uncensor_bcd(a / 4500), uncensor_bcd(a / 75 % 60), uncensor_bcd(a % 75)
		os.write_at(img, sec, i64(lba + k / USER_SIZE) * RAW_SECTOR)
	}
}

// The executable's LBA from the ISO 9660 root directory.
uncensor_slus_lba :: proc(img: ^os.File) -> int {
	size, _ := os.file_size(img)
	im := Image{SETUP_BIN, img, int(size) / RAW_SECTOR}
	root, root_len := iso_root(im)
	for r in iso_records(im, root, root_len) {
		if strings.has_prefix(r.name, "SLUS_013.24") {
			return r.lba
		}
	}
	fail("SLUS_013.24 not found in the image's root directory")
}

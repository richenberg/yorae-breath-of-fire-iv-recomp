// Debug warp: BOF4_WARP=map[.section][:x,z] makes every save the game loads
// resume on another field map. `map` is the map id in hex as the game stores
// it (one high-byte bit picks the area: 0x10 AREAM, 0x02 AREAS, 0x04 AREAD,
// 0x08 AREAE; low byte is the file number, so 0824 = AREAE036). `section` is the
// map's section index in decimal (0x8011c946 in RAM, default 0); the saved one
// belongs to the old map, and a section the new map lacks sends the exit
// check through garbage until the game hangs. `x,z` are the leader's tile
// coordinates in decimal; without them the saved tile is kept, which may be
// inside a wall on the new map.
//
// The save stores the resume map and tile in its game region. The patch is
// made to RAM as the game reads the file (bios.card_read_hook), with the save's
// XOR checksum corrected to match, so the card image is never changed.
package qol

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"

import bios "ps:psx/bios"
import cpu "ps:psx/cpu"

import "ps:core"

@(private = "file")
SAVE_PREFIX :: "BASLUS-01324BOF4"
// File offset of the resume section (u8), map id (u16), then tile x (u16)
// and z (u16): header 0x180 + game region offset 0xe75.
@(private = "file")
WARP_OFFSET :: 0x180 + 0xe75
@(private = "file")
WARP_MAX :: 7
@(private = "file")
WARP_CHECKSUM :: 0x184f // u8, XOR of the bytes before it

@(private = "file")
warp: struct {
	bytes: [WARP_MAX]u8,
	count: u32, // 3 (section and map) or 7 (and tile)
	// Of the current file read: patched bytes so far, and the XOR of
	// original ^ patched over them, to correct the checksum.
	done:  u32,
	delta: u8,
	// BOF4_WARP set: it wins over the CHEATS tab's warp.
	from_env: bool,
	// The CHEATS tab's warp patched a save: once the party stands on the
	// new map, move it off a wall (warp_vblank); vblanks left to wait.
	settle:   int,
}

// How long warp_vblank waits for the field after a warped load.
@(private = "file")
SETTLE_VBLANKS :: 60 * 60
@(private = "file")
W_OBJ_POS :: 0xc
@(private = "file")
OBJ_DIRECTION_W :: 0x4c
// How far (cells) warp_vblank looks for a floor round the saved tile.
@(private = "file")
SETTLE_REACH :: 48

// The CHEATS tab's room warp: map m (0 none), the save's section and tile
// kept.
@(private)
warp_set_map :: proc(m: int) {
	if warp.from_env {
		return
	}
	if m <= 0 || m > 0xffff {
		bios.card_read_hook = nil
		return
	}
	warp.bytes[0] = 0
	warp.bytes[1], warp.bytes[2] = u8(m), u8(m >> 8)
	warp.count = 3
	bios.card_read_hook = warp_read
}

@(private)
warp_init :: proc() -> bool {
	spec := os.get_env("BOF4_WARP", context.temp_allocator)
	if spec == "" {
		// The CHEATS tab's room warp ([cheats] warp_map), read before this.
		cheats_warp_apply()
		return true
	}
	warp.from_env = true
	if !parse_warp(spec) {
		fmt.eprintln("BOF4_WARP: expected map[.section][:x,z], map in hex, the rest in decimal; got", spec)
		return false
	}
	bios.card_read_hook = warp_read
	return true
}

@(private = "file")
parse_warp :: proc(spec: string) -> bool {
	head, _, pos := strings.partition(spec, ":")
	map_s, dot, section_s := strings.partition(head, ".")
	m, ok := strconv.parse_uint(map_s, 16)
	if !ok || m > 0xffff {
		return false
	}
	section: uint
	if dot != "" {
		section, ok = strconv.parse_uint(section_s, 10)
		if !ok || section > 0xff {
			return false
		}
	}
	warp.bytes[0] = u8(section)
	vals := [3]u64{u64(m), 0, 0}
	warp.count = 3
	if pos != "" {
		x_s, _, z_s := strings.partition(pos, ",")
		x, x_ok := strconv.parse_uint(x_s, 10)
		z, z_ok := strconv.parse_uint(z_s, 10)
		if !x_ok || !z_ok || x > 0xffff || z > 0xffff {
			return false
		}
		vals[1], vals[2] = u64(x), u64(z)
		warp.count = WARP_MAX
	}
	for v, i in vals {
		warp.bytes[1 + i * 2], warp.bytes[2 + i * 2] = u8(v), u8(v >> 8)
	}
	return true
}

@(private = "file")
warp_read :: proc(name: string, file_pos: u32, buf: u32, length: u32) {
	if !strings.has_prefix(name, SAVE_PREFIX) {
		return
	}
	if file_pos == 0 {
		warp.done, warp.delta = 0, 0
	}
	for i in 0 ..< warp.count {
		off := u32(WARP_OFFSET) + i
		if off >= file_pos && off < file_pos + length {
			orig := u8(cpu.lbu(buf + off - file_pos))
			cpu.sb(buf + off - file_pos, u32(warp.bytes[i]))
			warp.delta ~= orig ~ warp.bytes[i]
			warp.done += 1
		}
	}
	if WARP_CHECKSUM < file_pos || WARP_CHECKSUM >= file_pos + length {
		return
	}
	if warp.done != warp.count {
		fmt.eprintfln("BOF4_WARP: %s checksum read before the resume position; not warped", name)
		return
	}
	at := buf + WARP_CHECKSUM - file_pos
	cpu.sb(at, cpu.lbu(at) ~ u32(warp.delta))
	if !warp.from_env {
		warp.settle = SETTLE_VBLANKS
	}
	if .Game in core.trace.active {
		core.tracef(.Game, "warp: %s resumes on map %02x%02x.%d", name, warp.bytes[2], warp.bytes[1], warp.bytes[0])
	}
}

// Once per vblank (cheats_vblank): after the CHEATS tab's warp, the save's
// tile belongs to the old map and may lie in a wall or off the grid on the
// new one. When the player first has control, a leader not on floor is
// sent by the game's map request to the nearest floor cell (attribute high
// nibble 0) of its layer on the same map.
@(private)
warp_vblank :: proc() {
	if warp.settle == 0 {
		return
	}
	warp.settle -= 1
	if !player_control() {
		return
	}
	warp.settle = 0
	pos := leader_obj() + W_OBJ_POS
	layer := cpu.lbu(pos + 12)
	g, ok := grid_of(layer)
	if !ok {
		return
	}
	lx := (i32(cpu.lw(pos)) + 0x8000) >> 16
	lz := (i32(cpu.lw(pos + 8)) + 0x8000) >> 16
	if attr_at(g, lx, lz) >> 4 == 0 {
		return
	}
	best, best_d := [2]i32{-1, -1}, max(i32)
	for z in max(lz - SETTLE_REACH, 0) ..< min(lz + SETTLE_REACH + 1, g.h) {
		for x in max(lx - SETTLE_REACH, 0) ..< min(lx + SETTLE_REACH + 1, g.w) {
			if attr_at(g, x, z) >> 4 != 0 {
				continue
			}
			// Not a lone floor cell inside walls: a neighbour is floor too.
			if attr_at(g, x + 1, z) >> 4 != 0 && attr_at(g, x - 1, z) >> 4 != 0 && attr_at(g, x, z + 1) >> 4 != 0 && attr_at(g, x, z - 1) >> 4 != 0 {
				continue
			}
			if d := (x - lx) * (x - lx) + (z - lz) * (z - lz); d < best_d {
				best, best_d = {x, z}, d
			}
		}
	}
	if best.x < 0 {
		return
	}
	// The game's own map request to the same map, on the floor cell: it
	// places the party and the camera as an arrival does.
	script_request(u32(cpu.lhu(MAP_ID)), u32(cpu.lbu(MAP_SECTION)), best.x << 8, best.y << 8, u32(cpu.lbu(leader_obj() + OBJ_DIRECTION_W) & 7))
	if .Game in core.trace.active {
		core.tracef(.Game, "warp: leader moved off a wall from %d,%d to %d,%d", lx, lz, best.x, best.y)
	}
}

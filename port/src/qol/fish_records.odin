// Fishing records for the Painel's Guide (its third page, after the
// achievements): each fish kind's record in points, as the game keeps it
// (the counters Gyosil's rank sums, masters.odin), and its name from the
// game's own item names (a fish kind k is item FISH_ITEM_FIRST + k), read
// live so it follows the game's language.
package qol

import "core:strings"

import cpu "ps:psx/cpu"

FISH_RECORD_KINDS :: 30

@(private = "file")
FISH_RECORD_POINTS :: 0x8011b95c // u16 per kind
// The item names block (translate.odin NAMES_AT): u32 offsets of its tables,
// the items' first: a u16 offset per item, from the table, to its name.
@(private = "file")
ITEM_NAMES_BLOCK :: 0x80021800
@(private = "file")
FISH_ITEM_FIRST :: 45
@(private = "file")
NAME_MAX :: 24

Fish_Record :: struct {
	name:   string,
	points: int,
}

@(private)
fish_records :: proc() -> [FISH_RECORD_KINDS]Fish_Record {
	out: [FISH_RECORD_KINDS]Fish_Record
	table := ITEM_NAMES_BLOCK + cpu.lw(ITEM_NAMES_BLOCK)
	for k in 0 ..< u32(FISH_RECORD_KINDS) {
		out[k].points = int(cpu.lhu(FISH_RECORD_POINTS + k * 2))
		at := table + cpu.lhu(table + (FISH_ITEM_FIRST + k) * 2)
		b := strings.builder_make(context.temp_allocator)
		for i in u32(0) ..< NAME_MAX {
			c := u8(cpu.lbu(at + i))
			if c == 0 {
				break
			}
			if r := accent_rune(c); r != 0 {
				strings.write_rune(&b, r)
			} else {
				strings.write_byte(&b, c)
			}
		}
		out[k].name = strings.to_string(b)
	}
	return out
}

// The bestiary (not a game feature): every enemy kind the player has met,
// with what the battle knows of it, for the Painel's Guide tab.
//
// The game keeps enemy data only while a battle runs (the area's records in
// BWORLD, copied into the combatants), so the bestiary records each enemy
// from the live combatants at the command menu, as Examine reads them
// (examine.odin): name, max HP, EXP, Zenny, element and kind levels, and the
// skills it uses that can be learned. Enemies are keyed by their 8-byte name.
//
// The list is kept in bestiary.txt beside the config file, one enemy per
// line, rewritten when an enemy is met for the first time. It is per install,
// not per save.
package qol

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"

import cpu "ps:psx/cpu"

@(private = "file")
BESTIARY_PATH :: "bestiary.txt"
@(private)
BESTIARY_MAX :: 256

@(private = "file")
COMMAND_ID :: 0x33 // the command menu's overlay in SLOT_ENGINE
@(private = "file")
MODE_BATTLE_ :: 5

// Combatant fields (docs/battle.md).
@(private = "file")
ENEMY_NAME :: 0x9c // 8 bytes, NUL-padded
@(private = "file")
ENEMY_EXP :: 0xa8 // u32
@(private = "file")
ENEMY_KINDS :: 0xe6 // 4 levels: slash, ranged, magic, dragon
@(private = "file")
ENEMY_ELEMENTS :: 0xea // 8 levels: fire, wind, water, earth, holy, mind, status, death
@(private = "file")
ENEMY_ZENNY :: 0x11e // u16
@(private = "file")
ENEMY_SKILLS :: 0x12c // 8 skill ids
@(private = "file")
SKILL_DATA_SIZE :: 12
@(private = "file")
LEARN_LEVEL :: 2

@(private)
Beast :: struct {
	name:     [8]u8,
	hp:       u32,
	exp:      u32,
	zenny:    u32,
	kinds:    [4]u8,
	elements: [8]u8,
	skills:   [8]u8, // the learnable ones, skill_count of them
	skill_count: int,
}

@(private)
bestiary: struct {
	beasts: [BESTIARY_MAX]Beast,
	count:  int,
	loaded: bool,
}

@(private)
beast_name :: proc(b: ^Beast) -> string {
	n := 0
	for n < len(b.name) && b.name[n] != 0 {
		n += 1
	}
	return string(b.name[:n])
}

@(private)
bestiary_init :: proc() -> bool {
	bestiary_load()
	return true
}

// Every vblank: at the command menu, note the enemies on the field.
@(private)
bestiary_vblank :: proc() {
	if cpu.lhu(GAME_MODE) != MODE_BATTLE_ || cpu.lw(SLOT_ENGINE) != COMMAND_ID {
		return
	}
	changed := false
	for e in u32(0) ..< ENEMY_IDS {
		p := enemy_combatant(e)
		if cpu.lbu(p + ENEMY_NAME) == 0 || cpu.lw(p + COMBATANT_HP) == 0 {
			continue
		}
		b: Beast
		for k in u32(0) ..< 8 {
			b.name[k] = u8(cpu.lbu(p + ENEMY_NAME + k))
			b.elements[k] = u8(cpu.lbu(p + ENEMY_ELEMENTS + k))
		}
		for k in u32(0) ..< 4 {
			b.kinds[k] = u8(cpu.lbu(p + ENEMY_KINDS + k))
		}
		b.hp = cpu.lw(p + COMBATANT_HP_MAX)
		b.exp = cpu.lw(p + ENEMY_EXP)
		b.zenny = cpu.lhu(p + ENEMY_ZENNY)
		for k in u32(0) ..< 8 {
			skill := u8(cpu.lbu(p + ENEMY_SKILLS + k))
			if cpu.lbu(SKILL_DATA + u32(skill) * SKILL_DATA_SIZE + LEARN_LEVEL) & 0xf == 0 {
				continue
			}
			listed := false
			for s in b.skills[:b.skill_count] {
				listed ||= s == skill
			}
			if !listed {
				b.skills[b.skill_count] = skill
				b.skill_count += 1
			}
		}
		changed |= bestiary_note(b)
	}
	if changed {
		bestiary_save()
	}
}

// Add an enemy, or merge what was seen now into the one already listed;
// reports whether the list changed.
@(private = "file")
bestiary_note :: proc(b: Beast) -> bool {
	b := b
	for &old in bestiary.beasts[:bestiary.count] {
		if old.name != b.name {
			continue
		}
		changed := false
		for s in b.skills[:b.skill_count] {
			listed := false
			for o in old.skills[:old.skill_count] {
				listed ||= o == s
			}
			if !listed && old.skill_count < len(old.skills) {
				old.skills[old.skill_count] = s
				old.skill_count += 1
				changed = true
			}
		}
		return changed
	}
	if bestiary.count == BESTIARY_MAX {
		return false
	}
	// Keep the list in name order.
	at := bestiary.count
	for i in 0 ..< bestiary.count {
		if string(b.name[:]) < string(bestiary.beasts[i].name[:]) {
			at = i
			break
		}
	}
	copy(bestiary.beasts[at + 1:bestiary.count + 1], bestiary.beasts[at:bestiary.count])
	bestiary.beasts[at] = b
	bestiary.count += 1
	return true
}

// name|hp|exp|zenny|kinds hex|elements hex|skills hex
@(private = "file")
bestiary_save :: proc() {
	sb := strings.builder_make(context.temp_allocator)
	for &b in bestiary.beasts[:bestiary.count] {
		fmt.sbprintf(&sb, "%s|%d|%d|%d|", beast_name(&b), b.hp, b.exp, b.zenny)
		for k in b.kinds {
			fmt.sbprintf(&sb, "%02x", k)
		}
		strings.write_byte(&sb, '|')
		for e in b.elements {
			fmt.sbprintf(&sb, "%02x", e)
		}
		strings.write_byte(&sb, '|')
		for s in b.skills[:b.skill_count] {
			fmt.sbprintf(&sb, "%02x", s)
		}
		strings.write_byte(&sb, '\n')
	}
	if err := os.write_entire_file(BESTIARY_PATH, transmute([]u8)strings.to_string(sb)); err != nil {
		fmt.eprintln("bestiary: cannot write", BESTIARY_PATH, err)
	}
}

@(private = "file")
bestiary_load :: proc() {
	data, err := os.read_entire_file(BESTIARY_PATH, context.temp_allocator)
	if err != nil {
		return
	}
	for line in strings.split_lines(string(data), context.temp_allocator) {
		f := strings.split(line, "|", context.temp_allocator)
		if len(f) != 7 || bestiary.count == BESTIARY_MAX {
			continue
		}
		b: Beast
		copy(b.name[:], f[0])
		b.hp = u32(strconv.parse_uint(f[1]) or_else 0)
		b.exp = u32(strconv.parse_uint(f[2]) or_else 0)
		b.zenny = u32(strconv.parse_uint(f[3]) or_else 0)
		hex_bytes(f[4], b.kinds[:])
		hex_bytes(f[5], b.elements[:])
		b.skill_count = hex_bytes(f[6], b.skills[:])
		bestiary_note(b)
	}
}

// Parse pairs of hex digits into out; returns how many were read.
@(private = "file")
hex_bytes :: proc(s: string, out: []u8) -> int {
	n := 0
	for n < len(out) && 2 * n + 2 <= len(s) {
		v, ok := strconv.parse_uint(s[2 * n:2 * n + 2], 16)
		if !ok {
			break
		}
		out[n] = u8(v)
		n += 1
	}
	return n
}

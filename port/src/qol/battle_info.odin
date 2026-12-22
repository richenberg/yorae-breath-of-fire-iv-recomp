// Battle info (not a game feature; `[battle] enemy_info`, off by default):
// at the command menu, a window with each living enemy already met in an
// earlier battle (in the bestiary before this battle began): its name, HP
// now and at most, and the elements it is weak to (levels as Identify reads
// them: 0..1 weak, holy two higher); and a damage log, the last hits the
// enemies and the party took. Enemies met for the first time show nothing until scanned
// with Identify (identify.odin calls battle_info_identified).
package qol

import "core:fmt"
import "core:strings"

import cpu "ps:psx/cpu"

@(private = "file")
COMMAND_ID :: 0x33
@(private = "file")
MODE_FIGHT :: 5
@(private = "file")
ENEMY_NAME :: 0x9c // 8 bytes, NUL-padded
@(private = "file")
ENEMY_ELEMENTS :: 0xea // 8 levels
@(private = "file")
HOLY :: 4
@(private = "file")
LOG_MAX :: 4
@(private = "file")
BOX_X :: 8
@(private = "file")
BOX_Y :: 8
@(private = "file")
BOX_PAD :: 8
@(private = "file")
ELEMENT_WORDS := [6][2]string{{"Fogo", "Fire"}, {"Vento", "Wind"}, {"Agua", "Water"}, {"Terra", "Earth"}, {"Sagrado", "Holy"}, {"Mente", "Mind"}}

@(private = "file")
Hit :: struct {
	name:   [8]u8,
	amount: int, // HP lost (negative: healed)
}

@(private = "file")
info: struct {
	in_battle: bool,
	// Names in the bestiary when the battle began.
	known:     [BESTIARY_MAX][8]u8,
	known_n:   int,
	last_hp:   [ENEMY_IDS]u32,
	party_hp:  [3]u32,
	log:       [LOG_MAX]Hit,
	log_n:     int,
}

@(private = "file")
name_at :: proc(p: u32) -> (n: [8]u8) {
	for k in u32(0) ..< 8 {
		n[k] = u8(cpu.lbu(p + ENEMY_NAME + k))
	}
	return
}

@(private = "file")
name_text :: proc(n: ^[8]u8) -> string {
	l := 0
	for l < 8 && n[l] != 0 {
		l += 1
	}
	return string(n[:l])
}

@(private = "file")
known :: proc(n: [8]u8) -> bool {
	for k in info.known[:info.known_n] {
		if k == n {
			return true
		}
	}
	return false
}

// An enemy scanned with Identify this battle (identify.odin data_draw):
// shown from then on, as one already met.
@(private)
battle_info_identified :: proc(who: u32) {
	if !info.in_battle || cpu.lbu(who + ENEMY_NAME) == 0 {
		return
	}
	n := name_at(who)
	if known(n) || info.known_n == len(info.known) {
		return
	}
	info.known[info.known_n] = n
	info.known_n += 1
}

@(private = "file")
log_hit :: proc(name: [8]u8, amount: int) {
	if info.log_n == LOG_MAX {
		copy(info.log[:], info.log[1:])
		info.log_n -= 1
	}
	info.log[info.log_n] = {name, amount}
	info.log_n += 1
}

// Called every frame end; true while the window is up.
@(private)
battle_info_draws :: proc() -> bool {
	if cpu.lhu(GAME_MODE) != MODE_FIGHT {
		info.in_battle = false
		return false
	}
	if !info.in_battle {
		// The battle begins: who was known before it, a fresh log.
		info.in_battle = true
		info.known_n = bestiary.count
		for b, i in bestiary.beasts[:bestiary.count] {
			info.known[i] = b.name
		}
		info.log_n = 0
		for e in u32(0) ..< ENEMY_IDS {
			info.last_hp[e] = cpu.lw(enemy_combatant(e) + COMBATANT_HP)
		}
		for m in u32(0) ..< 3 {
			info.party_hp[m] = cpu.lw(party_combatant(m) + COMBATANT_HP)
		}
	}
	if !config.battle_enemy_info {
		return false
	}
	// The damage log: each enemy's HP against the last frame's.
	for e in u32(0) ..< ENEMY_IDS {
		p := enemy_combatant(e)
		hp := cpu.lw(p + COMBATANT_HP)
		// From 0: the combatant being filled in as the battle sets up.
		if hp != info.last_hp[e] && info.last_hp[e] != 0 && cpu.lbu(p + ENEMY_NAME) != 0 && known(name_at(p)) {
			log_hit(name_at(p), int(info.last_hp[e]) - int(hp))
		}
		info.last_hp[e] = hp
	}
	// And the party's.
	for m in u32(0) ..< 3 {
		p := party_combatant(m)
		hp := cpu.lw(p + COMBATANT_HP)
		if hp != info.party_hp[m] && info.party_hp[m] != 0 && cpu.lbu(p + ENEMY_NAME) != 0 {
			log_hit(name_at(p), int(info.party_hp[m]) - int(hp))
		}
		info.party_hp[m] = hp
	}
	return cpu.lw(SLOT_ENGINE) == COMMAND_ID && (enemy_lines(false) > 0 || info.log_n > 0)
}

// The enemies' lines (drawn with draw at y), and their count.
@(private = "file")
enemy_lines :: proc(draw: bool, y := 0) -> int {
	rows := 0
	for e in u32(0) ..< ENEMY_IDS {
		p := enemy_combatant(e)
		hp := cpu.lw(p + COMBATANT_HP)
		if cpu.lbu(p + ENEMY_NAME) == 0 || hp == 0 {
			continue
		}
		n := name_at(p)
		if !known(n) {
			continue
		}
		if draw {
			b := strings.builder_make(context.temp_allocator)
			first := true
			for w, i in ELEMENT_WORDS {
				level := int(cpu.lbu(p + ENEMY_ELEMENTS + u32(i)))
				if i == HOLY {
					level -= 2
				}
				if level <= 1 {
					strings.write_string(&b, first ? "" : ", ")
					strings.write_string(&b, tr(w[0], w[1]))
					first = false
				}
			}
			ly := y + rows * MENU_LINE_H
			x := menu_text(BOX_X + BOX_PAD, ly, name_text(&n))
			x = menu_text(max(x + 8, BOX_X + BOX_PAD + 72), ly, fmt.tprintf("%d/%d", hp, cpu.lw(p + COMBATANT_HP_MAX)))
			if !first {
				menu_text(x + 8, ly, strings.to_string(b), MENU_RED)
			}
		}
		rows += 1
	}
	return rows
}

@(private)
battle_info_draw :: proc() {
	rows := enemy_lines(false)
	logs := info.log_n > 0 ? 1 : 0
	menu_window(BOX_X, BOX_Y, 300, 2 * BOX_PAD + (rows + logs) * MENU_LINE_H)
	enemy_lines(true, BOX_Y + BOX_PAD)
	if logs > 0 {
		b := strings.builder_make(context.temp_allocator)
		for &h, i in info.log[:info.log_n] {
			if i > 0 {
				strings.write_string(&b, "  ")
			}
			fmt.sbprintf(&b, "%s %+d", name_text(&h.name), -h.amount)
		}
		menu_text(BOX_X + BOX_PAD, BOX_Y + BOX_PAD + rows * MENU_LINE_H, strings.to_string(b), MENU_GREY)
	}
}

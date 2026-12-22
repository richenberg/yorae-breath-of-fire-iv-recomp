// Cheats, on the Painel's hidden CHEATS tab (shown with [cheats] enabled in
// bof4.ini; all off by default): the party's HP kept full (the character
// records, and in battle the combatants), AP kept full in battle, Zenny at
// its most, enemies at 1 HP in battle, and a room warp, the map a save
// resumes on when loaded (warp.odin, as BOF4_WARP). No achievement is earned
// while one is on (cheats_active).
package qol

import cpu "ps:psx/cpu"

// A character record's HP (u16; its max is RECORD_HP_MAX).
@(private = "file")
RECORD_HP :: 20
@(private = "file")
COMBATANT_AP :: 0xb4 // u32
@(private = "file")
COMBATANT_AP_MAX :: 0xd8 // u32
@(private = "file")
BATTLE_PARTY :: 3
@(private = "file")
MODE_FIGHT :: 5

@(private = "file")
ZENNY_MAX :: 999_999

// Whether a cheat that changes the game is on.
@(private)
cheats_active :: proc() -> bool {
	return config.cheats_enabled && (config.cheats_hp || config.cheats_ap || config.cheats_zenny || config.cheats_one_hit)
}

// Once per vblank, from config.odin's vblank.
@(private)
cheats_vblank :: proc() {
	warp_vblank()
	if !cheats_active() {
		return
	}
	if config.cheats_zenny {
		cpu.sw(ZENNY, ZENNY_MAX)
	}
	if config.cheats_hp {
		for i in u32(0) ..< PARTY_SLOT_COUNT {
			index := cpu.lbu(PARTY_SLOTS + i)
			if index >= CHAR_COUNT {
				continue
			}
			rec := char_record(index)
			// A knocked-out member stays out (the game's KO marks).
			if hp := cpu.lhu(rec + RECORD_HP); hp > 0 {
				cpu.sh(rec + RECORD_HP, cpu.lhu(rec + RECORD_HP_MAX))
			}
		}
	}
	if cpu.lhu(GAME_MODE) != MODE_FIGHT {
		return
	}
	if config.cheats_one_hit {
		for slot in u32(0) ..< ENEMY_IDS {
			e := enemy_combatant(slot)
			if cpu.lw(e + COMBATANT_HP) > 1 {
				cpu.sw(e + COMBATANT_HP, 1)
			}
		}
	}
	for member in u32(0) ..< BATTLE_PARTY {
		p := party_combatant(member)
		if cpu.lw(p + COMBATANT_HP) == 0 {
			continue
		}
		if config.cheats_hp {
			cpu.sw(p + COMBATANT_HP, cpu.lw(p + COMBATANT_HP_MAX))
		}
		if config.cheats_ap {
			cpu.sw(p + COMBATANT_AP, cpu.lw(p + COMBATANT_AP_MAX))
		}
	}
}

// Hand the room warp to warp.odin (0, or the CHEATS tab hidden: none).
@(private)
cheats_warp_apply :: proc() {
	m := config.cheats_enabled ? config.cheats_warp : 0
	warp_set_map(m)
}

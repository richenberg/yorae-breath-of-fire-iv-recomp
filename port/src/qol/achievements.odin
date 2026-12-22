// Local achievements (not a game feature): goals checked against the game's
// RAM a few times a second in the field and in battle, and on the events the
// port already hooks (each hit's damage, a combo performed, a round's start).
// Unlocked ones are kept in ACHIEVEMENTS_FILE, one id and the Unix time per
// line, for every save on this computer; each unlock shows a notice. The
// Painel's Guide tab lists them (Square switches from the Bestiary).
package qol

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"

import cpu "ps:psx/cpu"
import host "ps:psx/host"

@(private = "file")
ACHIEVEMENTS_FILE :: "conquistas.txt"

Achievement :: struct {
	id:          string,
	name, desc:  [2]string, // Portuguese, English
}

ACHIEVEMENTS := [?]Achievement {
	{"master_1", {"Aprendiz", "Apprentice"}, {"Conheça o primeiro Mestre.", "Meet your first Master."}},
	{"master_6", {"Discípulo dedicado", "Devoted Disciple"}, {"Conheça 6 Mestres.", "Meet 6 Masters."}},
	{"master_all", {"Todos os Mestres", "Every Master"}, {"Conheça os 12 Mestres.", "Meet all 12 Masters."}},
	{"master_done", {"Lição completa", "Lesson Learned"}, {"Receba todos os ensinamentos de um Mestre.", "Receive every reward of one Master."}},
	{"combo_1", {"Primeiro combo", "First Combo"}, {"Faça um combo de magias na batalha.", "Perform a spell combo in battle."}},
	{"combo_10k", {"Combo de 10.000", "10,000 Combo"}, {"Cause 10.000 de dano ou mais numa rodada com combo.", "Deal 10,000 damage or more in a round with a combo."}},
	{"hit_1000", {"Mil de dano", "A Thousand"}, {"Cause 1.000 de dano num só golpe.", "Deal 1,000 damage in one hit."}},
	{"hit_9999", {"Dano máximo", "Maximum Damage"}, {"Cause 9.999 de dano num só golpe.", "Deal 9,999 damage in one hit."}},
	{"dragon", {"Despertar", "Awakening"}, {"Ganhe a primeira forma de dragão.", "Gain your first dragon form."}},
	{"level_30", {"Veterano", "Veteran"}, {"Leve Ryu ao nível 30.", "Bring Ryu to level 30."}},
	{"level_60", {"Lenda", "Legend"}, {"Leve Ryu ao nível 60.", "Bring Ryu to level 60."}},
	{"zenny_100k", {"Bolso cheio", "Deep Pockets"}, {"Junte 100.000 Zenny.", "Hold 100,000 Zenny."}},
	{"zenny_500k", {"Magnata", "Tycoon"}, {"Junte 500.000 Zenny.", "Hold 500,000 Zenny."}},
	{"masters_done", {"Todos os ensinamentos", "Every Lesson"}, {"Receba todos os ensinamentos dos 12 Mestres.", "Receive every reward of all 12 Masters."}},
	{"chain_10", {"Corrente", "Chain"}, {"Faça um combo de 10 golpes.", "Land a 10-hit combo."}},
	{"chain_20", {"Corrente perfeita", "Perfect Chain"}, {"Faça um combo de 20 golpes.", "Land a 20-hit combo."}},
	{"battles_100", {"Batalhador", "Fighter"}, {"Lute 100 batalhas.", "Fight 100 battles."}},
	{"battles_600", {"Veterano de guerra", "War Veteran"}, {"Lute 600 batalhas.", "Fight 600 battles."}},
	{"species_50", {"Pesquisador", "Researcher"}, {"Enfrente 50 espécies de inimigos.", "Face 50 enemy species."}},
	{"species_100", {"Enciclopédia", "Encyclopedia"}, {"Enfrente 100 espécies de inimigos.", "Face 100 enemy species."}},
	{"faeries_20", {"Rainha das fadas", "Faerie Queen"}, {"Reúna as 20 fadas na vila.", "Gather all 20 faeries in the village."}},
	{"fish_1", {"Primeira fisgada", "First Bite"}, {"Pesque o primeiro peixe.", "Catch your first fish."}},
	{"fish_9500", {"Mestre pescador", "Master Angler"}, {"Some 9.500 pontos de pesca.", "Score 9,500 fishing points."}},
	{"items_120", {"Colecionador", "Collector"}, {"Tenha 120 tipos de itens.", "Hold 120 kinds of items."}},
	{"ball_platinum", {"Bola de platina", "Platinum Ball"}, {"Chegue à categoria Platina da bola.", "Reach the ball's Platinum rank."}},
	{"hours_50", {"Viajante incansável", "Tireless Traveler"}, {"Jogue 50 horas.", "Play for 50 hours."}},
	{"dragons_all", {"Todos os dragões", "Every Dragon"}, {"Ganhe as 6 formas de dragão de Ryu.", "Gain all 6 of Ryu's dragon forms."}},
	{"dragons_up", {"Dragões despertos", "Dragons Awakened"}, {"Evolua as 6 formas de dragão.", "Upgrade all 6 dragon forms."}},
	{"level_99", {"Nível máximo", "Level Cap"}, {"Leve Ryu ao nível 99.", "Bring Ryu to level 99."}},
	{"zenny_max", {"Cofre cheio", "Full Vault"}, {"Junte 999.999 Zenny.", "Hold 999,999 Zenny."}},
	{"ending", {"Fim da jornada", "Journey's End"}, {"Termine o jogo.", "Finish the game."}},
	// Last: every other one.
	{"platinum", {"Platina", "Platinum"}, {"Ganhe todas as outras conquistas.", "Earn every other achievement."}},
}

ACHIEVEMENT_COUNT :: len(ACHIEVEMENTS)

achievements: struct {
	unlocked:    [ACHIEVEMENT_COUNT]i64, // Unix time, 0 locked
	loaded:      bool,
	tick:        int,
	// The round's damage to enemies, and whether a combo went off in it.
	round_dealt: i64,
	round_combo: bool,
}

@(private = "file")
ACHIEVEMENT_CHECK_VBLANKS :: 15

@(private = "file")
DRAGON_RECORDS :: 0x8011b8d8 // Ryu's dragon forms, 6 bytes each, +0 bit 0 owned
@(private = "file")
DRAGON_FORMS :: 6
@(private = "file")
FIELD_ENGINE :: 0x0f
// The save offered after the ending's credits (docs/story-and-maps.md).
@(private = "file")
ENDING_SAVE_MAP :: 0x048f

@(private = "file")
achievement_index :: proc(id: string) -> int {
	for a, i in ACHIEVEMENTS {
		if a.id == id {
			return i
		}
	}
	return -1
}

@(private = "file")
achievements_load :: proc() {
	achievements.loaded = true
	data, err := os.read_entire_file(ACHIEVEMENTS_FILE, context.temp_allocator)
	if err != nil {
		return
	}
	for line in strings.split_lines(string(data), context.temp_allocator) {
		f := strings.fields(line, context.temp_allocator)
		if len(f) < 2 {
			continue
		}
		if i := achievement_index(f[0]); i >= 0 {
			achievements.unlocked[i], _ = strconv.parse_i64(f[1])
		}
	}
}

@(private = "file")
achievements_save :: proc() {
	sb := strings.builder_make(context.temp_allocator)
	for a, i in ACHIEVEMENTS {
		if achievements.unlocked[i] != 0 {
			fmt.sbprintf(&sb, "%s %d\n", a.id, achievements.unlocked[i])
		}
	}
	_ = os.write_entire_file(ACHIEVEMENTS_FILE, transmute([]u8)strings.to_string(sb))
}

// Unlock achievement id (once), with its notice.
achievement_unlock :: proc(id: string) {
	// None earned while a cheat is on.
	if cheats_active() {
		return
	}
	if !achievements.loaded {
		achievements_load()
	}
	i := achievement_index(id)
	if i < 0 || achievements.unlocked[i] != 0 {
		return
	}
	achievements.unlocked[i] = time.time_to_unix(time.now())
	achievements_save()
	pt := config.ui_language == .Portuguese
	host.osd_toast(fmt.tprintf("%s: %s", pt ? "Conquista" : "Achievement", ACHIEVEMENTS[i].name[pt ? 0 : 1]))
	if id != "platinum" && achievements_unlocked() == ACHIEVEMENT_COUNT - 1 {
		achievement_unlock("platinum")
	}
}

achievements_unlocked :: proc() -> int {
	if !achievements.loaded {
		achievements_load()
	}
	n := 0
	for t in achievements.unlocked {
		n += int(t != 0)
	}
	return n
}

// Once a vblank: the goals read from RAM, a few times a second, while a
// game runs (the field or a battle).
achievements_vblank :: proc() {
	achievements.tick += 1
	if achievements.tick % ACHIEVEMENT_CHECK_VBLANKS != 0 {
		return
	}
	if cpu.lhu(MAP_ID) == ENDING_SAVE_MAP {
		achievement_unlock("ending")
	}
	if cpu.lw(SLOT_ENGINE) != FIELD_ENGINE && cpu.lhu(GAME_MODE) != MODE_BATTLE {
		return
	}
	met, done := masters_counts()
	if done >= 12 {achievement_unlock("masters_done")}
	at :: proc(c: Counter, n: u32, id: string) {
		if counter_read(c) >= n {
			achievement_unlock(id)
		}
	}
	at(.Combo_Hits, 10, "chain_10")
	at(.Combo_Hits, 20, "chain_20")
	at(.Encounters, 100, "battles_100")
	at(.Encounters, 600, "battles_600")
	at(.Species, 50, "species_50")
	at(.Species, 100, "species_100")
	at(.Faeries, 20, "faeries_20")
	at(.Fish_Points, 1, "fish_1")
	at(.Fish_Points, 9500, "fish_9500")
	at(.Inventory, 120, "items_120")
	at(.Ball_Rank, 10, "ball_platinum")
	at(.Hours, 50, "hours_50")
	at(.Combo_Damage, 10_000, "combo_10k")
	at(.Hit_Damage, 1000, "hit_1000")
	at(.Hit_Damage, 9999, "hit_9999")
	if met >= 1 {achievement_unlock("master_1")}
	if met >= 6 {achievement_unlock("master_6")}
	if met >= 12 {achievement_unlock("master_all")}
	if done >= 1 {achievement_unlock("master_done")}
	level := cpu.lhu(RYU_LEVEL)
	if level >= 30 && level < 100 {achievement_unlock("level_30")}
	if level >= 60 && level < 100 {achievement_unlock("level_60")}
	if level == 99 {achievement_unlock("level_99")}
	zenny := cpu.lw(ZENNY)
	if zenny >= 100_000 && zenny <= 999_999 {achievement_unlock("zenny_100k")}
	if zenny >= 500_000 && zenny <= 999_999 {achievement_unlock("zenny_500k")}
	if zenny == 999_999 {achievement_unlock("zenny_max")}
	owned, upgraded := 0, 0
	for i in u32(0) ..< DRAGON_FORMS {
		f := cpu.lbu(DRAGON_RECORDS + i * 6)
		owned += int(f & 1)
		upgraded += int(f & 0x81 == 0x81)
	}
	if owned >= 1 {achievement_unlock("dragon")}
	if owned == DRAGON_FORMS {achievement_unlock("dragons_all")}
	if upgraded == DRAGON_FORMS {achievement_unlock("dragons_up")}
}

// A hit of `dealt` HP on an enemy (damage.odin).
achievements_hit :: proc(dealt: i32) {
	if dealt >= 1000 {achievement_unlock("hit_1000")}
	if dealt >= 9999 {achievement_unlock("hit_9999")}
	achievements.round_dealt += i64(dealt)
	if achievements.round_combo && achievements.round_dealt >= 10_000 {
		achievement_unlock("combo_10k")
	}
}

// A combo went off (combos.odin).
achievements_combo :: proc() {
	achievement_unlock("combo_1")
	achievements.round_combo = true
	if achievements.round_dealt >= 10_000 {
		achievement_unlock("combo_10k")
	}
}

// A round starts (combo_menu.odin's turn order).
achievements_round :: proc() {
	achievements.round_dealt, achievements.round_combo = 0, false
}

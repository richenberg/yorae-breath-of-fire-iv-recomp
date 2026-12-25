// The config's options as the camp menu's Setting screen shows them: one row
// per option, grouped into pages, each changed in place and written back to
// the config file. The Extras command lists the pages up to EXTRAS_LAST and the Screen
// command opens Display (setting_menu.odin); the Options page's rows sit
// among the game's own in its Options screen (options_screen.odin).
//
// Changes apply at once: features read `config` as they run, and options the
// host owns (window, audio, loading, the mouse) are handed over on change.
// Two take effect only on the next start: smooth_motion, whose draw hooks
// are installed at boot, and hardware, the renderer made with the window.
//
// The config file is edited line by line: a `key = value` line under its
// section gets the new value and every other line (comments) stays; a key
// not in the file is added at the end of its section, a missing section at
// the end of the file. The file is written to a temporary name and renamed
// over the old one.
package qol

import "core:encoding/ini"
import "core:path/filepath"
import "core:slice"
import "core:fmt"
import "core:math"
import "core:os"
import "core:strings"

import gte "ps:psx/gte"
import host "ps:psx/host"
import render "ps:psx/render"

import "ps:core"

@(private)
Options_Page :: enum u8 {
	// The Extras pages.
	Field,
	Battle,
	Balance,
	Enemies,
	// What the US release cut, restored (dengeki.odin, restored.odin,
	// identify.odin); the Painel heads the section with its own list.
	Restored,
	Pace,
	System,
	Look,
	// The Setting screen's Screen command.
	Display,
	// Rows of the game's own Options screen (options_screen.odin).
	Options,
	// The picture's effects, shown only in the Painel.
	Picture,
	// The hidden CHEATS tab ([cheats] enabled).
	Cheats,
}

// Extras lists the pages up to this one.
@(private)
EXTRAS_LAST :: Options_Page.Look
@(private)
EXTRAS_COUNT :: int(EXTRAS_LAST) + 1

@(private)
OPTIONS_PAGE_NAMES := [Options_Page]string {
	.Field   = "Field",
	.Battle  = "Battle",
	.Balance = "Balance",
	.Enemies = "Enemies",
	.Restored = "Restored",
	.Pace    = "Pace",
	.System  = "System",
	.Look    = "Look",
	.Display = "Display",
	.Options = "Options",
	.Picture = "Picture",
	.Cheats  = "Cheats",
}

@(private)
Option_Value :: union {
	^bool,
	^f64,
	^int,
	^host.Scale_Mode,
	^host.Filter,
	^host.Detail,
	^host.Aspect,
	^host.Window_Size,
	^Enemy_AI,
	^Ko_Hp_Loss,
	^Language,
	^Colorblind,
	^Pixel_Art,
}

@(private)
Option :: struct {
	page:         Options_Page,
	section, key: string,
	label, help:  string,
	value:        Option_Value,
	// Numbers: range and step; format shows the value (times 100 when
	// percent).
	lo, hi, step: f64,
	format:       string,
	percent:      bool,
	// Hands the new value to the host; nil when features read it live.
	apply:        proc(),
	// Whether the value now set waits for a restart; nil: never.
	restart:      proc() -> bool,
}

// Most options on one page.
@(private)
OPTIONS_PAGE_MAX :: 10

// Options in all; checked against the table as it is built.
@(private)
OPTION_COUNT :: 132

@(private)
options: [OPTION_COUNT]Option

// Fill the option table (it points into `config`, so it is built at run time).
@(private)
options_init :: proc() {
	table := [?]Option {
		{page = .Field, section = "field", key = "encounter_rate", label = "Encounters", help = "Random battles: 0 none, x2 double", value = &config.encounter_rate, lo = 0, hi = MAX_RATE, step = 0.25, format = "x%.2f"},
		{page = .Field, section = "field", key = "minimap", label = "Minimap", help = "Corner map; Select toggles it", value = &config.field_minimap},
		{page = .Field, section = "field", key = "instant_doors", label = "Quick doors", help = "Rooms seen before open with no load", value = &config.field_instant_doors},
		{page = .Field, section = "field", key = "teacher", label = "Combo dog", help = "A dog in towns teaches magic combos", value = &config.field_teacher},
		{page = .Field, section = "battle", key = "combo_mastery", label = "Combo training", help = "Combos performed chain more often, then always", value = &config.battle_combo_mastery},
		{page = .Field, section = "move", key = "instant_start", label = "Quick start", help = "Walk on the first frame held", value = &config.move_instant_start},
		{page = .Field, section = "audio", key = "positional", label = "Positional sound", help = "Sound effects lean to the side of the screen their source is on and fade with distance", value = &config.audio_positional},
		{page = .Restored, section = "field", key = "dengeki", label = "Dengeki", help = "Cut Manillo store south-west of Mt. Glom, with the village of Noritake", value = &config.field_dengeki},
		{page = .Restored, section = "field", key = "restored_items", label = "Cut goods", help = "Shops sell the four items the US release never gives", value = &config.field_restored_items},
		{page = .Restored, section = "battle", key = "identify", label = "Identify", help = "Scias knows Identify (enemy data) from level 3", value = &config.battle_identify},
		{page = .Battle, section = "battle", key = "speed", label = "Speed", help = "Real-time speed of battles", value = &config.battle_speed, lo = 1, hi = MAX_SPEED, step = 0.5, format = "x%.1f"},
		{page = .Battle, section = "battle", key = "quick_turns", label = "Quick turns", help = "No wait between actions", value = &config.battle_quick_turns},
		{page = .Battle, section = "battle", key = "quick_idle", label = "Quick idle", help = "No wait while a round only idles", value = &config.battle_quick_idle},
		{page = .Battle, section = "battle", key = "quick_victory", label = "Quick victory", help = "Short counts; results go on by themselves", value = &config.battle_quick_victory},
		{page = .Battle, section = "battle", key = "hide_damage", label = "Hide damage", help = "Hide the damage and healing numbers (off: as in the original)", value = &config.battle_hide_damage},
		{page = .Battle, section = "battle", key = "sure_learn", label = "Sure learn", help = "Seeing an enemy skill learns it, no Guard", value = &config.battle_sure_learn},
		{page = .Battle, section = "battle", key = "guard_ap", label = "Guard AP", help = "Guarding a round regains a fifth of max AP", value = &config.battle_guard_ap},
		{page = .Battle, section = "battle", key = "examine", label = "Examine", help = "List enemy skills to learn at battle start", value = &config.battle_examine},
		{page = .Battle, section = "battle", key = "combo_command", label = "Combo menu", help = "Combos in Special's Magic list (or Select) set up a combo", value = &config.battle_combo_command},
		{page = .Balance, section = "battle", key = "exp_rate", label = "EXP", help = "EXP from battles: 0 none, x2 double", value = &config.battle_exp_rate, lo = 0, hi = MAX_RATE, step = 0.25, format = "x%.2f"},
		{page = .Balance, section = "battle", key = "zenny_rate", label = "Zenny", help = "Zenny from battles: 0 none, x2 double", value = &config.battle_zenny_rate, lo = 0, hi = MAX_RATE, step = 0.25, format = "x%.2f"},
		{page = .Balance, section = "battle", key = "damage_dealt", label = "Dmg dealt", help = "Damage the party deals", value = &config.battle_damage_dealt, lo = MIN_DAMAGE_RATE, hi = MAX_RATE, step = 0.25, format = "x%.2f"},
		{page = .Balance, section = "battle", key = "damage_taken", label = "Dmg taken", help = "Damage the party takes", value = &config.battle_damage_taken, lo = MIN_DAMAGE_RATE, hi = MAX_RATE, step = 0.25, format = "x%.2f"},
		{page = .Balance, section = "battle", key = "status_rate", label = "Debuffs", help = "Chance party status effects land on enemies", value = &config.battle_status_rate, lo = 0, hi = MAX_STATUS_RATE, step = 0.25, format = "x%.2f"},
		{page = .Balance, section = "battle", key = "ko_hp_loss", label = "KO HP loss", help = "KO costs max HP until an inn, or a camp", value = &config.battle_ko_hp_loss},
		{page = .Balance, section = "battle", key = "timed_attacks", label = "Timed attacks", help = "Press as an attack lands for bonus damage", value = &config.battle_timed_attacks},
		{page = .Balance, section = "battle", key = "timed_parry", label = "Parry", help = "Press as an enemy attack lands to block it", value = &config.battle_timed_parry},
		{page = .Balance, section = "battle", key = "balance", label = "Rebalance", help = "Tougher enemies, magic pays, less late cash", value = &config.battle_balance},
		{page = .Picture, section = "assets", key = "load", label = "Upscales", help = "Draw the upscaled textures in upscale/carregar/ (GPU)", value = &config.assets_load, apply = texture_pack_load},
		{page = .Picture, section = "window", key = "colorblind", label = "Colour-blind", help = "Shift colours lost to protanopia, deuteranopia or tritanopia", value = &config.window_colorblind, apply = apply_adjust},
		{page = .Picture, section = "window", key = "reduce_flashes", label = "Reduce flashes", help = "Dim the screen-wide flashes of spells and events", value = &config.window_reduce_flashes, apply = apply_picture},
		{page = .Picture, section = "text", key = "font_scale", label = "Text size", help = "Size of the TrueType text (Fonte TrueType on)", value = &config.text_font_scale, lo = 0.7, hi = 1.6, step = 0.05, format = "%.0f%%", percent = true},
		{page = .Picture, section = "window", key = "light_sprites", label = "Sprite light", help = "Characters take the colour and light of the ground around them", value = &config.window_light_sprites, lo = 0, hi = 1, step = 0.1, format = "%.0f%%", percent = true, apply = apply_picture},
		{page = .Picture, section = "window", key = "lighting", label = "Lighting", help = "Light the scenery from its shape: lit and shaded sides (GPU)", value = &config.window_lighting, lo = 0, hi = 1, step = 0.1, format = "%.0f%%", percent = true, apply = apply_picture},
		{page = .Picture, section = "window", key = "sprite_rim", label = "Sprite rim", help = "A thin bright edge on the characters' lit side (GPU)", value = &config.window_sprite_rim, lo = 0, hi = 1, step = 0.1, format = "%.0f%%", percent = true, apply = apply_picture},
		{page = .Picture, section = "window", key = "rim_soft", label = "Soft rim", help = "The sprite rim lights the colour under it (soft light) instead of painting it white (GPU)", value = &config.window_rim_soft, apply = apply_picture},
		{page = .Picture, section = "window", key = "sub_nclip", label = "Seal thin cracks", help = "Thin triangles the game drops by whole-pixel rounding are kept (cracks in high resolution); changes game culling slightly", value = &config.window_sub_nclip, apply = apply_picture},
		{page = .Picture, section = "window", key = "sprite_relief", label = "Sprite relief", help = "Soft volume on the characters, guessed from the art, lit by the sun and lights (GPU)", value = &config.window_sprite_relief, lo = 0, hi = 1, step = 0.1, format = "%.0f%%", percent = true, apply = apply_picture},
		{page = .Picture, section = "window", key = "point_lights", label = "Automatic lights", help = "Torches, fires and magic light the walls and characters near them (needs Lighting, GPU)", value = &config.window_point_lights, lo = 0, hi = 1, step = 0.1, format = "%.0f%%", percent = true, apply = apply_picture},
		{page = .Picture, section = "window", key = "sprite_shadows", label = "Character shadows", help = "Characters cast a soft shadow on the ground, away from the light (GPU)", value = &config.window_sprite_shadows, lo = 0, hi = 1, step = 0.1, format = "%.0f%%", percent = true, apply = apply_picture},
		{page = .Picture, section = "window", key = "torch_shadows", label = "Torch shadows", help = "By a torch or fire, characters cast a second shadow away from it (GPU)", value = &config.window_torch_shadows, lo = 0, hi = 1, step = 0.1, format = "%.0f%%", percent = true, apply = apply_picture},
		{page = .Picture, section = "window", key = "sun_occlusion", label = "Shade from the sun", help = "Under a roof, an arch or a wall, characters lose the sun's light and shadow (GPU)", value = &config.window_sun_occlusion, lo = 0, hi = 1, step = 0.1, format = "%.0f%%", percent = true, apply = apply_picture},
		{page = .Picture, section = "window", key = "scenery_shadows", label = "Scenery shadows", help = "Posts, roofs and crates lay their own shadow on the ground, and the game's painted ovals under them go (GPU)", value = &config.window_scenery_shadows, lo = 0, hi = 1, step = 0.1, format = "%.0f%%", percent = true, apply = apply_picture},
		{page = .Picture, section = "window", key = "blob_shadow", label = "Original shadow", help = "The game's round shadow under the characters while Character shadows is on (0% hides it; GPU)", value = &config.window_blob_shadow, lo = 0, hi = 1, step = 0.1, format = "%.0f%%", percent = true, apply = apply_picture},
		{page = .Picture, section = "window", key = "contact_shadows", label = "Contact shadows", help = "Soft darkening where walls meet the floor and at the feet of things (field, battle; GPU)", value = &config.window_contact_shadows, lo = 0, hi = 1, step = 0.1, format = "%.0f%%", percent = true, apply = apply_picture},
		{page = .Picture, section = "window", key = "pixel_art", label = "Pixel art", help = "Round the pixel art's diagonals as it is enlarged (GPU)", value = &config.window_pixel_art, apply = apply_picture},
		{page = .Picture, section = "window", key = "tilt_shift", label = "Tilt-shift", help = "Blur the top and bottom: a miniature's look (field, battle)", value = &config.window_tilt_shift, lo = 0, hi = 1, step = 0.1, format = "%.0f%%", percent = true, apply = apply_picture},
		{page = .Picture, section = "window", key = "scene_glow", label = "Scene glow", help = "Soft light around the bright parts of the scene", value = &config.window_scene_glow, lo = 0, hi = 1, step = 0.1, format = "%.0f%%", percent = true, apply = apply_picture},
		{page = .Picture, section = "window", key = "dust_motes", label = "Dust motes", help = "Specks of light drifting up (field, battle; GPU)", value = &config.window_dust_motes, lo = 0, hi = 1, step = 0.1, format = "%.0f%%", percent = true, apply = apply_picture},
		{page = .Picture, section = "window", key = "god_rays", label = "God rays", help = "Shafts of sunlight coming down from the sky, slanted by the sun, blocked by what stands in their way (field, battle; GPU)", value = &config.window_god_rays, lo = 0, hi = 1, step = 0.1, format = "%.0f%%", percent = true, apply = apply_picture},
		{page = .Picture, section = "window", key = "glow_rays", label = "Radiant glow", help = "Soft shafts of light streaming from the bright parts of the scene, from the sun's side (field, battle; GPU)", value = &config.window_glow_rays, lo = 0, hi = 1, step = 0.1, format = "%.0f%%", percent = true, apply = apply_picture},
		{page = .Picture, section = "window", key = "cloud_shadows", label = "Cloud shadows", help = "Shadows of clouds drifting over the ground, on maps under an open sky; the god rays show between them (field, battle; GPU)", value = &config.window_cloud_shadows, lo = 0, hi = 1, step = 0.1, format = "%.0f%%", percent = true, apply = apply_picture},
		{page = .Picture, section = "window", key = "canopy_shadows", label = "Tree shadows", help = "Dappled shadows of the tree crowns swaying on the ground, in forests (field; GPU)", value = &config.window_canopy_shadows, lo = 0, hi = 1, step = 0.1, format = "%.0f%%", percent = true, apply = apply_picture},
		{page = .Picture, section = "window", key = "falling_leaves", label = "Falling leaves", help = "Leaves tumbling down on the wind, in forests (field; GPU)", value = &config.window_falling_leaves, lo = 0, hi = 1, step = 0.1, format = "%.0f%%", percent = true, apply = apply_picture},
		{page = .Picture, section = "window", key = "water_reflections", label = "Water reflections", help = "The scene mirrored in water, rippling, on maps with water (field; GPU)", value = &config.window_water_reflections, lo = 0, hi = 1, step = 0.1, format = "%.0f%%", percent = true, apply = apply_picture},
		{page = .Picture, section = "window", key = "heat_haze", label = "Heat haze", help = "The air shimmers a little, more in the distance (field, battle; GPU)", value = &config.window_heat_haze, lo = 0, hi = 1, step = 0.1, format = "%.0f%%", percent = true, apply = apply_picture},
		{page = .Picture, section = "window", key = "anti_alias", label = "Anti-aliasing", help = "Smooths jagged edges (FXAA)", value = &config.window_anti_alias, apply = apply_picture},
		{page = .Picture, section = "window", key = "scanlines", label = "Scanlines", help = "A CRT TV's dark lines between the picture's lines", value = &config.window_scanlines, lo = 0, hi = 1, step = 0.1, format = "%.0f%%", percent = true, apply = apply_picture},
		{page = .Picture, section = "window", key = "arena_ground", label = "Full arena floor", help = "In widescreen, the battle ground past the arena carries on with the stage's earth instead of the game's blank filler", value = &config.window_arena_ground},
		{page = .Picture, section = "window", key = "upscale_tone", label = "Upscale tone", help = "Keep an upscaled texture at the tone of the art it replaces, so it does not meet the game's own art along a lighter patch", value = &config.window_upscale_tone, apply = texture_pack_load},
		{page = .Picture, section = "window", key = "crt_selective", label = "CRT on 2D only", help = "Scanlines and mask only on the characters, menus and text, not on the 3D scenery (GPU)", value = &config.window_crt_selective, apply = apply_picture},
		{page = .Picture, section = "window", key = "crt_mask", label = "CRT mask", help = "A CRT TV's red, green and blue columns", value = &config.window_crt_mask, lo = 0, hi = 1, step = 0.1, format = "%.0f%%", percent = true, apply = apply_picture},
		{page = .Picture, section = "window", key = "sharpen", label = "Sharpen", help = "Edge sharpening (FidelityFX CAS) before the upscale to the window", value = &config.window_sharpen, lo = 0, hi = 1, step = 0.1, format = "%.0f%%", percent = true, apply = apply_sharpen},
		{page = .Picture, section = "window", key = "brightness", label = "Brightness", help = "Picture brightness", value = &config.window_brightness, lo = -0.5, hi = 0.5, step = 0.05, format = "%.0f%%", percent = true, apply = apply_adjust},
		{page = .Picture, section = "window", key = "contrast", label = "Contrast", help = "Picture contrast", value = &config.window_contrast, lo = 0.5, hi = 1.5, step = 0.05, format = "%.0f%%", percent = true, apply = apply_adjust},
		{page = .Picture, section = "window", key = "saturation", label = "Saturation", help = "Colour strength", value = &config.window_saturation, lo = 0, hi = 2, step = 0.1, format = "%.0f%%", percent = true, apply = apply_adjust},
		{page = .Picture, section = "window", key = "temperature", label = "Temperature", help = "Cooler (bluer) or warmer (yellower)", value = &config.window_temperature, lo = -1, hi = 1, step = 0.1, format = "%.0f%%", percent = true, apply = apply_adjust},
		{page = .Enemies, section = "battle", key = "enemy_info", label = "Enemy info", help = "At the command menu: HP and weaknesses of enemies met before, and a log of the last hits", value = &config.battle_enemy_info},
		{page = .Enemies, section = "battle", key = "repeat", label = "Repeat (R2)", help = "R2 at the command menu repeats last round's spell or skill", value = &config.battle_repeat},
		{page = .Enemies, section = "battle", key = "enemy_ai", label = "Enemy AI", help = "Enemy smarts: targets, heals, elements, buffs", value = &config.battle_enemy_ai},
		{page = .Enemies, section = "battle", key = "ai_by_strength", label = "By strength", help = "Tougher enemies think harder, up to Enemy AI", value = &config.battle_ai_by_strength},
		{page = .Enemies, section = "battle", key = "ai_moods", label = "Moods", help = "Enemy personalities react to how the fight goes", value = &config.battle_ai_moods},
		{page = .Pace, section = "audio", key = "surround", label = "Surround 5.1", help = "Upmix to 5.1: centre, subwoofer and rear ambience", value = &config.audio_surround, apply = apply_surround},
		{page = .Pace, section = "disc", key = "instant_loading", label = "Fast loads", help = "Skip loads behind a still screen", value = &config.disc_instant_loading, apply = apply_disc},
		{page = .Pace, section = "disc", key = "skip_black", label = "Skip black", help = "Full speed while the screen is black", value = &config.disc_skip_black, apply = apply_disc},
		{page = .Pace, section = "minigame", key = "speed", label = "Minigames", help = "Fishing, Sandflier hunt and Kecak", value = &config.minigame_speed, lo = core.AUDIO_MIN_SPEED, hi = 1, step = 0.25, format = "x%.2f"},
		{page = .Pace, section = "turbo", key = "speed", label = "Turbo", help = "Speed while F or R3 is held (or toggled)", value = &config.turbo_speed, lo = 1.5, hi = MAX_SPEED, step = 0.5, format = "x%.1f"},
		{page = .Pace, section = "turbo", key = "toggle", label = "Turbo toggle", help = "F or R3 turns turbo on and off instead of holding", value = &config.turbo_toggle},
		{page = .Pace, section = "text", key = "scene_skip", label = "Skip scenes", help = "Hold Start in a scene to rush through it", value = &config.scene_skip},
		{page = .Pace, section = "battle", key = "skip_seen", label = "Skip seen", help = "Hurry through skill cinematics seen once", value = &config.battle_skip_seen},
		{page = .Pace, section = "speedrun", key = "timer", label = "Timer", help = "The game's play clock in the top-left corner (for speedruns)", value = &config.speedrun_timer},
		{page = .Pace, section = "speedrun", key = "livesplit", label = "LiveSplit", help = "Keep the play clock where a LiveSplit autosplitter reads it (docs/livesplit)", value = &config.speedrun_livesplit},
		{page = .System, section = "ui", key = "language", label = "Language", help = "Language of the Painel and the port's notices", value = &config.ui_language},
		{page = .System, section = "assets", key = "dump", label = "Dump art", help = "Write the textures drawn to upscale/texturas/ for upscaling", value = &config.assets_dump},
		{page = .System, section = "text", key = "game_language", label = "Game text", help = "Language of the game's text (translations/ from extract.py)", value = &config.game_language},
		{page = .System, section = "audio", key = "pc_music", label = "HQ music", help = "High-quality music from the GOG PC release (pc_dir in bof4.ini names its folder)", value = &config.audio_pc_music, restart = restart_pc_music},
		{page = .System, section = "audio", key = "music_volume", label = "Music vol", help = "Volume of the high-quality music", value = &config.audio_music_volume, lo = 0, hi = 2, step = 0.1, format = "%.0f%%", percent = true},
		{page = .System, section = "save", key = "anywhere", label = "Save anywhere", help = "The camp menu's Save works everywhere", value = &config.save_anywhere},
		{page = .System, section = "save", key = "autosave", label = "Autosave", help = "Save on each new map, to card 2", value = &config.autosave},
		{page = .System, section = "save", key = "autosave_slot", label = "Auto slot", help = "Save number autosave uses on card 2", value = &config.autosave_slot, lo = 1, hi = MAX_SAVE_SLOT, step = 1, format = "%.0f"},
		{page = .System, section = "masters", key = "tracker", label = "Masters", help = "Masters command in the camp menu", value = &config.masters_tracker, apply = apply_masters},
		{page = .System, section = "masters", key = "alerts", label = "Master alerts", help = "Notice when a master can teach", value = &config.masters_alerts},
		{page = .Look, section = "window", key = "depth_of_field", label = "Focus", help = "Soften what stands far from the leader", value = &config.window_depth_of_field, apply = apply_effects},
		{page = .Look, section = "window", key = "color_grade", label = "Grade", help = "Colour each town as its light", value = &config.window_color_grade, apply = apply_effects},
		{page = .Look, section = "window", key = "vignette", label = "Vignette", help = "Darken the corners of the field", value = &config.window_vignette, apply = apply_effects},
		{page = .Look, section = "window", key = "aspect", label = "Aspect", help = "Screen shape: the game picture stays centred", value = &config.window.aspect, apply = apply_window},
		{page = .Look, section = "window", key = "widescreen", label = "Widescreen", help = "Widen the 3D view to the aspect (experimental: 2D stretches)", value = &config.window.widescreen, apply = apply_window},
		{page = .Look, section = "window", key = "size", label = "Window size", help = "Size of the window when not fullscreen", value = &config.window.size, apply = apply_window},
		{page = .Look, section = "text", key = "ttf", label = "TrueType text", help = "The game's text in a TrueType font ([text] font)", value = &config.text_ttf, apply = texture_pack_load},
		{page = .Look, section = "window", key = "fps_counter", label = "FPS", help = "Frames drawn per second, in the top-right corner", value = &config.fps_counter, apply = apply_fps},
		{page = .Look, section = "text", key = "subtitles", label = "Subtitles", help = "English lines in the opening movie", value = &config.text_subtitles},
		{page = .Look, section = "text", key = "descriptions", label = "Gear text", help = "Gear descriptions show hidden effects", value = &config.text_descriptions},
		{page = .Cheats, section = "cheats", key = "infinite_hp", label = "Infinite HP", help = "The party's HP kept full, in the field and in battle", value = &config.cheats_hp},
		{page = .Cheats, section = "cheats", key = "infinite_ap", label = "Infinite AP", help = "The party's AP kept full in battle", value = &config.cheats_ap},
		{page = .Cheats, section = "cheats", key = "max_zenny", label = "Max Zenny", help = "Zenny kept at 999,999", value = &config.cheats_zenny},
		{page = .Cheats, section = "cheats", key = "one_hit", label = "One-hit enemies", help = "Enemies keep only 1 HP in battle: any hit fells them", value = &config.cheats_one_hit},
		{page = .Cheats, section = "cheats", key = "warp_map", label = "Room warp", help = "Map (hex) a save resumes on when loaded; Off for none (the party is moved off a wall to the nearest floor)", value = &config.cheats_warp, lo = 0, hi = 0xffff, step = 1, format = "hex", apply = cheats_warp_apply},
		{page = .Display, section = "window", key = "fullscreen", label = "Fullscreen", help = "Fill the screen (F11 also toggles)", value = &config.window.fullscreen, apply = apply_window},
		{page = .Display, section = "window", key = "scale", label = "Scale", help = "Fit, or whole multiples of 640x480", value = &config.window.scale, apply = apply_window},
		{page = .Display, section = "window", key = "detail", label = "Detail", help = "Draw the scene at 1, 2, 4, 6, 8 or 9x resolution (6x, 1920x1440, suits 1440p screens; 9x, 2880x2160, 4K; 8x and 9x need about 1.6 and 2 GB of video memory)", value = &config.window.detail, apply = apply_window},
		{page = .Display, section = "window", key = "filter", label = "Filter", help = "Sharp pixels, or smoothed", value = &config.window.filter, apply = apply_window},
		{page = .Display, section = "window", key = "pause_unfocused", label = "Auto pause", help = "Pause while another window is active", value = &config.window.pause_unfocused, apply = apply_window},
		{page = .Display, section = "window", key = "smooth_motion", label = "60 fps", help = "Draw in-between frames: 60 fps motion", value = &config.window_smooth_motion, restart = restart_smooth_motion},
		{page = .Display, section = "window", key = "hardware", label = "GPU draw", help = "Draw on the graphics card: smoother", value = &config.window_hardware, restart = restart_hardware},
		{page = .Display, section = "window", key = "smooth_effects", label = "Soft FX", help = "Soften see-through effect textures", value = &config.window_smooth_effects, apply = apply_effects},
		{page = .Display, section = "window", key = "smooth_textures", label = "Soft texels", help = "Smooth texel edges of the world and people", value = &config.window_smooth_textures, apply = apply_effects},
		{page = .Display, section = "window", key = "bloom_effects", label = "Glow FX", help = "Light around glowing effects", value = &config.window_bloom_effects, apply = apply_effects},
		{page = .Options, section = "audio", key = "latency_ms", label = "Latency", help = "Lower answers sooner; raise if crackly", value = &config.audio_latency_ms, lo = core.AUDIO_LATENCY_MIN, hi = core.AUDIO_LATENCY_MAX, step = 10, format = "%.0f ms", apply = apply_audio},
		{page = .Options, section = "text", key = "instant", label = "Instant", help = "Show each page of a message at once", value = &config.text_instant},
		{page = .Options, section = "text", key = "hold_to_advance", label = "Hold msg", help = "Holding confirm turns the pages", value = &config.text_hold_to_advance},
		{page = .Options, section = "move", key = "stick", label = "Analog", help = "Left stick walks at its exact angle", value = &config.move_stick},
		{page = .Options, section = "move", key = "run_tilt", label = "Run tilt", help = "Stick tilt that runs; lighter walks", value = &config.move_run_tilt, lo = 0, hi = 1, step = 0.05, format = "%.0f%%", percent = true},
		{page = .Options, section = "camera", key = "rotate_speed", label = "Turn", help = "Speed of the L1/R1 camera turn", value = &config.camera_rotate_speed, lo = 1, hi = MAX_SPEED, step = 0.5, format = "x%.1f"},
		{page = .Options, section = "camera", key = "hold_to_spin", label = "Spin", help = "Keep turning while L1/R1 is held", value = &config.camera_hold_to_spin},
		{page = .Options, section = "camera", key = "stick", label = "R-stick", help = "Right stick turns the camera", value = &config.camera_stick},
		{page = .Options, section = "camera", key = "stick_speed", label = "R speed", help = "Degrees per second at full tilt", value = &config.camera_stick_speed, lo = 1, hi = MAX_STICK_SPEED, step = 10, format = "%.0f/s"},
		{page = .Options, section = "camera", key = "stick_all_maps", label = "All maps", help = "Free turning on fixed-angle maps too", value = &config.camera_stick_all_maps},
		{page = .Options, section = "camera", key = "mouse", label = "Mouse", help = "Right-button drag turns the camera", value = &config.camera_mouse, apply = apply_mouse},
		{page = .Options, section = "camera", key = "mouse_speed", label = "M speed", help = "Degrees per pixel of drag", value = &config.camera_mouse_speed, lo = 0.01, hi = MAX_MOUSE_SPEED, step = 0.05, format = "%.2f"},
		{page = .Options, section = "mouse", key = "menus", label = "M menus", help = "Pointer picks menu rows", value = &config.mouse_menus},
		{page = .Options, section = "camera", key = "screen_shake", label = "Shake", help = "Camera shake of attacks and events", value = &config.camera_screen_shake},
		{page = .Options, section = "camera", key = "third_person", label = "3rd cam", help = "Camera follows behind the leader on the field", value = &config.camera_third_person},
	}
	#assert(len(table) == OPTION_COUNT)
	options = table
}


// The config as it was at start, for options that wait for a restart.
@(private)
config_boot: Config

// Rows of options on a page: the first index and the count.
@(private)
options_on :: proc(page: Options_Page) -> (first, count: int) {
	first = -1
	for o, i in options {
		if o.page == page {
			if first < 0 {
				first = i
			}
			assert(i == first + count, "options page split")
			count += 1
		}
	}
	// The Options page is the game's scrolling Options screen, not a list.
	assert(first >= 0, "options page empty")
	assert(page == .Options || page == .Picture || count <= OPTIONS_PAGE_MAX, "options page too long")
	return first, count
}

@(private)
ASPECT_TEXT := [host.Aspect]string {
	.Original   = "4:3",
	.Wide_16_10 = "16:10",
	.Wide_16_9  = "16:9",
	.Ultra_21_9 = "21:9",
	.Super_32_9 = "32:9",
	.Monitor    = "Monitor",
}

@(private)
ASPECT_KEYS := [host.Aspect]string {
	.Original   = "4:3",
	.Wide_16_10 = "16:10",
	.Wide_16_9  = "16:9",
	.Ultra_21_9 = "21:9",
	.Super_32_9 = "32:9",
	.Monitor    = "monitor",
}

@(private = "file")
DETAIL_TEXT := [host.Detail]string {
	.X1 = "x1",
	.X2 = "x2",
	.X4 = "x4",
	.X6 = "x6",
	.X8 = "x8",
	.X9 = "x9",
}

// The value as the menu shows it.
@(private)
option_text :: proc(o: Option) -> string {
	switch v in o.value {
	case ^bool:
		return v^ ? "On" : "Off"
	case ^host.Scale_Mode:
		return v^ == .Fit ? "Fit" : "Integer"
	case ^host.Filter:
		return v^ == .Nearest ? "Sharp" : "Smooth"
	case ^host.Detail:
		return DETAIL_TEXT[v^]
	case ^host.Aspect:
		return ASPECT_TEXT[v^]
	case ^host.Window_Size:
		s := host.WINDOW_SIZES[v^]
		return fmt.tprintf("%dx%d", s.x, s.y)
	case ^Enemy_AI:
		return ENEMY_AI_TEXT[v^]
	case ^Colorblind:
		return COLORBLIND_TEXT[v^]
	case ^Pixel_Art:
		return PIXEL_ART_TEXT[v^]
	case ^Ko_Hp_Loss:
		return KO_HP_LOSS_TEXT[v^]
	case ^Language:
		return LANGUAGE_TEXT[v^]
	case ^f64:
		if o.percent && v^ == 0 {
			return "Off"
		}
		return fmt.tprintf(o.format, o.percent ? v^ * 100 : v^)
	case ^int:
		if o.format == "hex" {
			return v^ == 0 ? "Off" : fmt.tprintf("%04x", v^)
		}
		return fmt.tprintf(o.format, f64(v^))
	}
	return ""
}

// The value as the config file holds it.
@(private)
option_ini_text :: proc(o: Option) -> string {
	switch v in o.value {
	case ^bool:
		return v^ ? "true" : "false"
	case ^host.Scale_Mode:
		return v^ == .Fit ? "fit" : "integer"
	case ^host.Filter:
		return v^ == .Nearest ? "nearest" : "linear"
	case ^host.Detail:
		return DETAIL_TEXT[v^][1:]
	case ^host.Aspect:
		return ASPECT_KEYS[v^]
	case ^host.Window_Size:
		s := host.WINDOW_SIZES[v^]
		return fmt.tprintf("%dx%d", s.x, s.y)
	case ^Enemy_AI:
		return ENEMY_AI_KEYS[v^]
	case ^Colorblind:
		return COLORBLIND_KEYS[v^]
	case ^Pixel_Art:
		return PIXEL_ART_KEYS[v^]
	case ^Ko_Hp_Loss:
		return KO_HP_LOSS_KEYS[v^]
	case ^Language:
		return LANGUAGE_KEYS[v^]
	case ^f64:
		text := fmt.tprintf("%.4f", v^)
		text = strings.trim_right(text, "0")
		return strings.trim_right(text, ".")
	case ^int:
		if o.format == "hex" {
			return fmt.tprintf("%x", v^)
		}
		return fmt.tprintf("%d", v^)
	}
	return ""
}

// Step the value by `dir` (+1 or -1); a toggle flips either way. Returns
// false, changing nothing, at the end of the range.
@(private)
option_step :: proc(o: Option, dir: int) -> bool {
	assert(dir == 1 || dir == -1)
	switch v in o.value {
	case ^bool:
		v^ = !v^
	case ^host.Scale_Mode:
		v^ = v^ == .Fit ? .Integer : .Fit
	case ^host.Filter:
		v^ = v^ == .Nearest ? .Linear : .Nearest
	case ^host.Detail:
		next := int(v^) + dir
		if next < 0 || next > int(max(host.Detail)) {
			return false
		}
		v^ = host.Detail(next)
	case ^host.Aspect:
		next := int(v^) + dir
		if next < 0 || next > int(max(host.Aspect)) {
			return false
		}
		v^ = host.Aspect(next)
	case ^host.Window_Size:
		next := int(v^) + dir
		if next < 0 || next > int(max(host.Window_Size)) {
			return false
		}
		v^ = host.Window_Size(next)
	case ^Enemy_AI:
		next := int(v^) + dir
		if next < 0 || next > int(max(Enemy_AI)) {
			return false
		}
		v^ = Enemy_AI(next)
	case ^Colorblind:
		next := int(v^) + dir
		if next < 0 || next > int(max(Colorblind)) {
			return false
		}
		v^ = Colorblind(next)
	case ^Pixel_Art:
		next := int(v^) + dir
		if next < 0 || next > int(max(Pixel_Art)) {
			return false
		}
		v^ = Pixel_Art(next)
	case ^Ko_Hp_Loss:
		next := int(v^) + dir
		if next < 0 || next > int(max(Ko_Hp_Loss)) {
			return false
		}
		v^ = Ko_Hp_Loss(next)
	case ^Language:
		v^ = v^ == .Portuguese ? .English : .Portuguese
	case ^f64:
		next := clamp(math.round(v^ / o.step + f64(dir)) * o.step, o.lo, o.hi)
		if abs(next - v^) < o.step / 1000 {
			return false
		}
		v^ = next
	case ^int:
		next := int(clamp(math.round(f64(v^) / o.step + f64(dir)) * o.step, o.lo, o.hi))
		if next == v^ {
			return false
		}
		v^ = next
	}
	if o.apply != nil {
		o.apply()
	}
	return true
}

// Set a numeric option to fraction t (0..1) of its range, on its step (the
// Painel's slider dragged with the mouse); false when it did not change.
@(private)
option_set_fraction :: proc(o: Option, t: f64) -> bool {
	if o.hi <= o.lo || o.step <= 0 {
		return false
	}
	want := o.lo + clamp(t, 0, 1) * (o.hi - o.lo)
	#partial switch v in o.value {
	case ^f64:
		next := clamp(math.round((want - o.lo) / o.step) * o.step + o.lo, o.lo, o.hi)
		if abs(next - v^) < o.step / 1000 {
			return false
		}
		v^ = next
	case ^int:
		next := int(clamp(math.round((want - o.lo) / o.step) * o.step + o.lo, o.lo, o.hi))
		if next == v^ {
			return false
		}
		v^ = next
	case:
		return false
	}
	if o.apply != nil {
		o.apply()
	}
	return true
}

// Whether the option toggles (confirm flips it) rather than counts.
@(private)
option_toggles :: proc(o: Option) -> bool {
	#partial switch _ in o.value {
	case ^f64, ^int, ^host.Detail, ^host.Aspect, ^host.Window_Size, ^Enemy_AI, ^Ko_Hp_Loss, ^Colorblind, ^Pixel_Art:
		return false
	}
	return true
}

@(private = "file")
apply_window :: proc() {
	if !host.window_apply(config.window) {
		host.osd_toast("Display change failed")
	}
}

@(private = "file")
apply_audio :: proc() {
	core.audio_apply(config.audio_latency_ms)
}

@(private = "file")
apply_disc :: proc() {
	host.instant_loading = config.disc_instant_loading
	host.skip_black = config.disc_skip_black
}

@(private = "file")
apply_effects :: proc() {
	render.smooth_effects = config.window_smooth_effects
	render.smooth_textures = config.window_smooth_textures
	render.bloom_effects = config.window_bloom_effects
	render.depth_of_field = config.window_depth_of_field
	render.vignette = config.window_vignette
}

@(private = "file")
apply_fps :: proc() {
	host.fps_shown = config.fps_counter
}

@(private = "file")
apply_surround :: proc() {
	core.audio_surround = config.audio_surround
	core.audio_apply(config.audio_latency_ms)
}

@(private = "file")
apply_picture :: proc() {
	picture_effects_apply()
}

// Picture presets: one choice that sets the picture's effects at once (the
// Painel's first Graphics row). Colour-blind, flashes, text size, upscales
// and the display are not part of them.
@(private)
Picture_Preset :: enum u8 {
	Original,
	HD2D,
	HD2D_Soft,
	HD2D_Strong,
	CRT,
	Sharp,
	Cinema,
	Vivid,
	Soft,
	Custom,
}

@(private)
PICTURE_PRESET_TEXT := [Picture_Preset][2]string {
	.Original = {"Original", "Original"},
	.HD2D     = {"HD-2D", "HD-2D"},
	.HD2D_Soft = {"HD-2D suave", "HD-2D soft"},
	.HD2D_Strong = {"HD-2D forte", "HD-2D strong"},
	.CRT      = {"CRT", "CRT"},
	.Sharp    = {"Nítido", "Sharp"},
	.Cinema   = {"Cinema", "Cinema"},
	.Vivid    = {"Vívido", "Vivid"},
	.Soft     = {"Suave", "Soft"},
	.Custom   = {"Personalizado", "Custom"},
}

// The values a picture preset sets.
@(private = "file")
Picture_Values :: struct {
	tilt_shift, scene_glow, dust_motes, light_sprites: f64,
	lighting, sprite_rim, sprite_relief, point_lights, sprite_shadows, torch_shadows, sun_occlusion: f64,
	scenery_shadows: f64,
	contact_shadows, blob_shadow, god_rays, glow_rays: f64,
	cloud_shadows, canopy_shadows, falling_leaves, water_reflections: f64,
	contrast, saturation, temperature, brightness:     f64,
	scanlines, crt_mask, sharpen:                      f64,
	heat_haze:                                         f64,
	vignette, anti_alias, crt_selective:               bool,
	pixel_art:                                         Pixel_Art,
}

@(private = "file")
picture_values :: proc(p: Picture_Preset) -> Picture_Values {
	v := Picture_Values {
		contrast    = 1,
		saturation  = 1,
		blob_shadow = 1,
	}
	// The HD-2D look stronger: its effects scaled, the colour less.
	if p == .HD2D_Strong {
		v = picture_values(.HD2D)
		e: f64 = 1.5
		cl: f64 = 1.4
		fx := [?]^f64{&v.tilt_shift, &v.scene_glow, &v.dust_motes, &v.light_sprites, &v.lighting, &v.sprite_rim, &v.sprite_relief, &v.sprite_shadows, &v.torch_shadows, &v.point_lights, &v.contact_shadows, &v.god_rays, &v.cloud_shadows, &v.canopy_shadows, &v.falling_leaves, &v.water_reflections, &v.sharpen}
		for f in fx {
			f^ = min(math.round(f^ * e * 10) / 10, 1)
		}
		v.contrast = 1 + (v.contrast - 1) * cl
		v.saturation = 1 + (v.saturation - 1) * cl
		v.temperature = min(v.temperature * cl, 1)
		v.blob_shadow = 0.2
		return v
	}
	#partial switch p {
	case .HD2D_Soft:
		// Hand-tuned on the Wyndia harbour, 23/12: less sprite relief and rim,
		// more water and haze, a touch of CRT and sharpen, colour almost flat.
		v.tilt_shift = 0.5
		v.scene_glow = 0.3
		v.dust_motes = 0.5
		v.light_sprites = 0.3
		v.lighting = 0.5
		v.sprite_rim = 0.2
		v.sprite_relief = 0.1
		v.sprite_shadows = 0.5
		v.torch_shadows = 0.3
		v.sun_occlusion = 0.7
		// Posts, roofs and palms lay their own shadow (24/12): at 0.6
		// the pier loses about three levels of mean brightness, where
		// the whole of it takes five.
		v.scenery_shadows = 0.6
		v.point_lights = 0.4
		v.contact_shadows = 0.3
		v.blob_shadow = 0.5
		v.god_rays = 0.4
		v.glow_rays = 0.4
		v.cloud_shadows = 0.4
		v.canopy_shadows = 0.3
		v.falling_leaves = 0.4
		v.water_reflections = 0.8
		v.heat_haze = 0.4
		v.anti_alias = true
		v.scanlines = 0.2
		v.crt_mask = 0.5
		v.sharpen = 0.6
		v.contrast = 1.05
		v.saturation = 1.1
	case .HD2D:
		v.tilt_shift = 0.6
		v.scene_glow = 0.5
		v.dust_motes = 0.5
		v.light_sprites = 0.6
		v.lighting = 0.6
		v.sprite_rim = 0.5
		v.sprite_relief = 0.6
		v.sprite_shadows = 0.6
		v.torch_shadows = 0.6
		v.sun_occlusion = 1
		v.scenery_shadows = 1
		v.point_lights = 0.7
		v.contact_shadows = 0.5
		v.god_rays = 0.4
		v.cloud_shadows = 0.5
		v.canopy_shadows = 0.5
		v.falling_leaves = 0.5
		v.water_reflections = 0.6
		v.blob_shadow = 0.4
		v.contrast = 1.1
		v.saturation = 1.2
		v.temperature = 0.3
		v.vignette = true
		v.sharpen = 0.5
	case .CRT:
		// No scanlines: at most scales they beat into a visible pattern.
		v.crt_mask = 0.5
	case .Cinema:
		v.tilt_shift = 0.4
		v.scene_glow = 0.4
		v.contrast = 1.15
		v.saturation = 0.9
		v.temperature = 0.15
		v.sharpen = 0.3
		v.vignette = true
	case .Vivid:
		v.contrast = 1.1
		v.saturation = 1.3
		v.sharpen = 0.4
		v.anti_alias = true
	case .Soft:
		v.scene_glow = 0.3
		v.anti_alias = true
		v.pixel_art = .Sprites
		v.saturation = 1.05
		v.temperature = 0.1
	case .Sharp:
		v.sharpen = 0.5
		v.anti_alias = true
		v.pixel_art = .Sprites
	}
	return v
}

@(private = "file")
picture_values_of :: proc(c: ^Config) -> Picture_Values {
	return {
		tilt_shift    = c.window_tilt_shift,
		scene_glow    = c.window_scene_glow,
		dust_motes    = c.window_dust_motes,
		light_sprites = c.window_light_sprites,
		lighting      = c.window_lighting,
		sprite_rim    = c.window_sprite_rim,
		sprite_relief = c.window_sprite_relief,
		sprite_shadows = c.window_sprite_shadows,
		torch_shadows = c.window_torch_shadows,
		sun_occlusion = c.window_sun_occlusion,
		scenery_shadows = c.window_scenery_shadows,
		point_lights  = c.window_point_lights,
		contact_shadows = c.window_contact_shadows,
		god_rays      = c.window_god_rays,
		cloud_shadows = c.window_cloud_shadows,
		canopy_shadows = c.window_canopy_shadows,
		falling_leaves = c.window_falling_leaves,
		water_reflections = c.window_water_reflections,
		glow_rays     = c.window_glow_rays,
		heat_haze     = c.window_heat_haze,
		blob_shadow   = c.window_blob_shadow,
		contrast      = c.window_contrast,
		saturation    = c.window_saturation,
		temperature   = c.window_temperature,
		brightness    = c.window_brightness,
		scanlines     = c.window_scanlines,
		crt_mask      = c.window_crt_mask,
		sharpen       = c.window_sharpen,
		vignette      = c.window_vignette,
		anti_alias    = c.window_anti_alias,
		crt_selective = c.window_crt_selective,
		pixel_art     = c.window_pixel_art,
	}
}

@(private = "file")
picture_values_equal :: proc(a, b: Picture_Values) -> bool {
	near :: proc(x, y: f64) -> bool {return abs(x - y) < 0.001}
	return near(a.tilt_shift, b.tilt_shift) && near(a.scene_glow, b.scene_glow) && near(a.dust_motes, b.dust_motes) && near(a.light_sprites, b.light_sprites) && near(a.lighting, b.lighting) && near(a.sprite_rim, b.sprite_rim) && near(a.sprite_relief, b.sprite_relief) && near(a.point_lights, b.point_lights) && near(a.sprite_shadows, b.sprite_shadows) && near(a.torch_shadows, b.torch_shadows) && near(a.sun_occlusion, b.sun_occlusion) && near(a.scenery_shadows, b.scenery_shadows) && near(a.contact_shadows, b.contact_shadows) && near(a.god_rays, b.god_rays) && near(a.cloud_shadows, b.cloud_shadows) && near(a.canopy_shadows, b.canopy_shadows) && near(a.falling_leaves, b.falling_leaves) && near(a.water_reflections, b.water_reflections) && near(a.glow_rays, b.glow_rays) && near(a.heat_haze, b.heat_haze) && near(a.blob_shadow, b.blob_shadow) && near(a.contrast, b.contrast) && near(a.saturation, b.saturation) && near(a.temperature, b.temperature) && near(a.brightness, b.brightness) && near(a.scanlines, b.scanlines) && near(a.crt_mask, b.crt_mask) && near(a.sharpen, b.sharpen) && a.vignette == b.vignette && a.anti_alias == b.anti_alias && a.crt_selective == b.crt_selective && a.pixel_art == b.pixel_art
}

// The picture preset the config now matches.
@(private)
picture_preset_now :: proc() -> Picture_Preset {
	now := picture_values_of(&config)
	for p in Picture_Preset.Original ..= Picture_Preset.Soft {
		if picture_values_equal(now, picture_values(p)) {
			return p
		}
	}
	return .Custom
}

// Write a picture preset's values into the config (no apply).
@(private = "file")
picture_fields_set :: proc(v: Picture_Values) {
	config.window_tilt_shift = v.tilt_shift
	config.window_scene_glow = v.scene_glow
	config.window_dust_motes = v.dust_motes
	config.window_light_sprites = v.light_sprites
	config.window_lighting = v.lighting
	config.window_sprite_rim = v.sprite_rim
	config.window_sprite_relief = v.sprite_relief
	config.window_sprite_shadows = v.sprite_shadows
	config.window_torch_shadows = v.torch_shadows
	config.window_sun_occlusion = v.sun_occlusion
	config.window_scenery_shadows = v.scenery_shadows
	config.window_point_lights = v.point_lights
	config.window_contact_shadows = v.contact_shadows
	config.window_god_rays = v.god_rays
	config.window_cloud_shadows = v.cloud_shadows
	config.window_canopy_shadows = v.canopy_shadows
	config.window_water_reflections = v.water_reflections
	config.window_falling_leaves = v.falling_leaves
	config.window_glow_rays = v.glow_rays
	config.window_heat_haze = v.heat_haze
	config.window_blob_shadow = v.blob_shadow
	config.window_contrast = v.contrast
	config.window_saturation = v.saturation
	config.window_temperature = v.temperature
	config.window_brightness = v.brightness
	config.window_scanlines = v.scanlines
	config.window_crt_mask = v.crt_mask
	config.window_sharpen = v.sharpen
	config.window_vignette = v.vignette
	config.window_anti_alias = v.anti_alias
	config.window_crt_selective = v.crt_selective
	config.window_pixel_art = v.pixel_art
}

// Set a picture preset's values (or, with defaults, the built-in ones),
// apply them and mark the options changed.
@(private)
picture_preset_apply :: proc(p: Picture_Preset, changed: []bool, defaults: ^Config = nil, values: Maybe(Picture_Values) = nil) {
	v := defaults != nil ? picture_values_of(defaults) : picture_values(p)
	if given, has := values.?; has {
		v = given
	}
	old := config
	picture_fields_set(v)
	render.vignette = v.vignette
	apply_adjust()
	apply_sharpen()
	picture_effects_apply()
	// Mark the options whose field changed.
	for o, i in options {
		offset: uintptr
		size: int
		switch f in o.value {
		case ^bool: offset, size = uintptr(f) - uintptr(&config), size_of(f^)
		case ^f64: offset, size = uintptr(f) - uintptr(&config), size_of(f^)
		case ^int: offset, size = uintptr(f) - uintptr(&config), size_of(f^)
		case ^host.Scale_Mode, ^host.Filter, ^host.Detail, ^host.Aspect, ^host.Window_Size, ^Enemy_AI, ^Ko_Hp_Loss, ^Language, ^Colorblind:
			continue
		case ^Pixel_Art: offset, size = uintptr(f) - uintptr(&config), size_of(f^)
		}
		a := ([^]u8)(uintptr(&config) + offset)
		b := ([^]u8)(uintptr(&old) + offset)
		for k in 0 ..< size {
			if a[k] != b[k] {
				changed[i] = true
				break
			}
		}
	}
}

@(private = "file")
apply_adjust :: proc() {
	render.adjust_set(config.window_brightness, config.window_contrast, config.window_saturation, config.window_temperature, int(config.window_colorblind))
}

@(private = "file")
apply_sharpen :: proc() {
	render.sharpen = i32(config.window_sharpen * 256)
}

@(private = "file")
apply_mouse :: proc() {
	host.mouse_drag = config.camera_mouse
}

@(private = "file")
apply_masters :: proc() {
	masters_init()
	if host.osd_panel_page >= host.osd_panel_pages {
		host.osd_hide_panel()
		host.osd_panel_page = PANEL_JOURNAL
	}
}

@(private = "file")
restart_smooth_motion :: proc() -> bool {
	return config.window_smooth_motion != config_boot.window_smooth_motion
}

@(private = "file")
restart_pc_music :: proc() -> bool {
	return config.audio_pc_music != config_boot.audio_pc_music
}

@(private = "file")
restart_hardware :: proc() -> bool {
	return config.window_hardware != config_boot.window_hardware
}

// The config file: BOF4_CONFIG, or bof4.ini in the working directory.
@(private)
config_path :: proc() -> (path: string, named: bool) {
	path = os.get_env("BOF4_CONFIG", context.temp_allocator)
	if path != "" {
		return path, true
	}
	return DEFAULT_CONFIG_PATH, false
}

// Longest config file the writer takes, in lines.
@(private = "file")
INI_MAX_LINES :: 4096

// Write the changed options into the config file. Returns false, with the
// error printed and the file untouched, when it cannot be read or written.
@(private)
options_save :: proc(changed: []bool) -> bool {
	assert(len(changed) == len(options))
	entries := make([dynamic]Config_Entry, context.temp_allocator)
	for o, i in options {
		if changed[i] {
			append(&entries, Config_Entry{o.section, o.key, option_ini_text(o)})
		}
	}
	return config_write(entries[:])
}

@(private)
Config_Entry :: struct {
	section, key, value: string,
}

// Set each entry's `key = value` in the config file, keeping its other lines.
// Returns false, with the error printed and the file untouched, when it
// cannot be read or written.
@(private)
config_write :: proc(entries: []Config_Entry) -> bool {
	path, _ := config_path()
	old := ""
	if os.exists(path) {
		data, err := os.read_entire_file(path, context.temp_allocator)
		if err != nil {
			fmt.eprintln("config: cannot read", path, err)
			return false
		}
		old = string(data)
	}
	lines := make([dynamic]string, context.temp_allocator)
	for line in strings.split_lines(old, context.temp_allocator) {
		append(&lines, line)
	}
	if len(lines) > INI_MAX_LINES {
		fmt.eprintln("config: too long to edit:", path)
		return false
	}
	// split_lines leaves an empty last line for the final newline.
	if len(lines) > 0 && lines[len(lines) - 1] == "" {
		pop(&lines)
	}
	for e in entries {
		ini_set(&lines, e.section, e.key, e.value)
	}
	text := strings.join(lines[:], "\n", context.temp_allocator)
	return ini_replace(path, strings.concatenate({text, "\n"}, context.temp_allocator))
}

// Set `key = value` under [section], editing the line in place when there is
// one.
@(private = "file")
ini_set :: proc(lines: ^[dynamic]string, section, key, value: string) {
	entry := fmt.tprintf("%s = %s", key, value)
	current := ""
	section_end := -1 // index after the section's last key line
	for line, i in lines {
		t := strings.trim_space(line)
		if strings.has_prefix(t, "[") {
			current = strings.trim_space(strings.trim_suffix(strings.trim_prefix(t, "["), "]"))
			continue
		}
		if current != section || t == "" || t[0] == ';' || t[0] == '#' {
			continue
		}
		section_end = i + 1
		eq := strings.index_byte(t, '=')
		if eq < 0 || strings.trim_space(t[:eq]) != key {
			continue
		}
		lines[i] = entry
		return
	}
	if section_end < 0 {
		// Section missing, or present with no keys: add the key after the
		// header, or a new section at the end.
		for line, i in lines {
			t := strings.trim_space(line)
			if strings.has_prefix(t, "[") && strings.trim_space(t[1:len(t) - 1]) == section {
				inject_at(lines, i + 1, entry)
				return
			}
		}
		if len(lines) > 0 && strings.trim_space(lines[len(lines) - 1]) != "" {
			append(lines, "")
		}
		append(lines, fmt.tprintf("[%s]", section), entry)
		return
	}
	inject_at(lines, section_end, entry)
}

// Replace the file's contents through a temporary file and a rename, so a
// failure leaves the old file whole.
@(private = "file")
ini_replace :: proc(path, text: string) -> bool {
	temp := fmt.tprintf("%s.tmp", path)
	if err := os.write_entire_file(temp, transmute([]u8)text); err != nil {
		fmt.eprintln("config: cannot write", temp, err)
		return false
	}
	if err := os.rename(temp, path); err != nil {
		fmt.eprintln("config: cannot replace", path, err)
		return false
	}
	return true
}

// The picture effects of the config into render.
picture_effects_apply :: proc() {
	render.tilt_shift = i32(config.window_tilt_shift * 256)
	render.scene_glow = i32(config.window_scene_glow * 256)
	render.dust_motes = i32(config.window_dust_motes * 256)
	render.contact_shadows = i32(config.window_contact_shadows * 256)
	render.god_rays = i32(config.window_god_rays * 256)
	render.glow_rays = i32(config.window_glow_rays * 256)
	render.heat_haze = i32(config.window_heat_haze * 256)
	render.cloud_shadows = i32(config.window_cloud_shadows * 256)
	render.canopy_shadows = i32(config.window_canopy_shadows * 256)
	render.water_reflections = i32(config.window_water_reflections * 256)
	render.falling_leaves = i32(config.window_falling_leaves * 256)
	render.crt_scan = i32(config.window_scanlines * 256)
	render.crt_mask = i32(config.window_crt_mask * 256)
	render.crt_selective = config.window_crt_selective
	render.sprite_rim_soft = config.window_rim_soft
	gte.sub_nclip = config.window_sub_nclip
	render.anti_alias = config.window_anti_alias
	render.reduce_flashes = config.window_reduce_flashes
	render.pixel_art = i32(config.window_pixel_art)
	render.light_sprites = i32(config.window_light_sprites * 256)
	render.scene_light = f32(config.window_lighting)
	render.sprite_rim = f32(config.window_sprite_rim)
	render.sprite_relief = f32(config.window_sprite_relief)
	render.sprite_shadows = f32(config.window_sprite_shadows)
	render.torch_shadows = f32(config.window_torch_shadows)
	render.sun_occlusion = f32(config.window_sun_occlusion)
	render.scenery_shadows = f32(config.window_scenery_shadows)
	render.blob_shadow = f32(config.window_blob_shadow)
	render.point_lights = f32(config.window_point_lights)
	map_night_apply()
}

// Colour-blind correction (render.adjust_set's colorblind).
Colorblind :: enum u8 {
	Off,
	Protan,
	Deutan,
	Tritan,
}

@(private)
COLORBLIND_KEYS := [Colorblind]string {
	.Off    = "off",
	.Protan = "protanopia",
	.Deutan = "deuteranopia",
	.Tritan = "tritanopia",
}

@(private)
COLORBLIND_TEXT := [Colorblind]string {
	.Off    = "Off",
	.Protan = "Protanopia",
	.Deutan = "Deuteranopia",
	.Tritan = "Tritanopia",
}

// The pixel-art scaler (render.pixel_art).
Pixel_Art :: enum u8 {
	Off,
	Sprites,
	All,
}

@(private)
PIXEL_ART_KEYS := [Pixel_Art]string {
	.Off     = "off",
	.Sprites = "sprites",
	.All     = "all",
}

@(private)
PIXEL_ART_TEXT := [Pixel_Art]string {
	.Off     = "Off",
	.Sprites = "Sprites & 2D",
	.All     = "Everything",
}

// Picture presets as files: presets/*.ini, one each, in file-name order
// ("01 HD-2D.ini"), a [preset] section with name (and name_en) and the
// [window] picture keys (a key left out takes the Original value). The
// built-in ones are written there when the folder is missing, so they can
// be edited, copied or deleted; Original stays built in. `[preset.<name>]`
// sections of bof4.ini count too. The Painel saves the picture now as a new
// file (picture_preset_save).
@(private)
PRESETS_DIR :: "presets"

@(private)
User_Preset :: struct {
	name, name_en: string,
	pairs:         [dynamic][2]string,
}

@(private)
user_presets: [dynamic]User_Preset

// A `[preset.<name>]` key read from the config file (config.odin).
@(private)
user_preset_add :: proc(name, key, value: string) {
	for &u in user_presets {
		if u.name == name {
			append(&u.pairs, [2]string{strings.clone(key), strings.clone(value)})
			return
		}
	}
	u := User_Preset{name = strings.clone(name)}
	append(&u.pairs, [2]string{strings.clone(key), strings.clone(value)})
	append(&user_presets, u)
}

// The picture keys and values of v, as the config file has them.
@(private = "file")
picture_ini_lines :: proc(v: Picture_Values) -> string {
	saved := config
	picture_fields_set(v)
	b := strings.builder_make(context.temp_allocator)
	for o in options {
		if o.page == .Picture && o.section == "window" && o.key != "rim_soft" && o.key != "sub_nclip" && o.key != "colorblind" && o.key != "reduce_flashes" {
			fmt.sbprintf(&b, "%s = %s\n", o.key, option_ini_text(o))
		}
	}
	config = saved
	return strings.to_string(b)
}

@(private = "file")
preset_file_write :: proc(path, name, name_en: string, lines: string) -> bool {
	text := fmt.tprintf("# Picture preset (Painel: Imagem > Predefinicao). Keys as in bof4.ini [window].\n[preset]\nname = %s\nname_en = %s\n%s", name, name_en, lines)
	return os.write_entire_file(path, transmute([]u8)text) == nil
}

// Read presets/ (writing the built-in presets there first when missing).
@(private)
presets_load :: proc() {
	if !os.exists(PRESETS_DIR) {
		os.make_directory_all(PRESETS_DIR)
		BUILT :: [?]Picture_Preset{.HD2D, .HD2D_Soft, .HD2D_Strong, .CRT, .Sharp, .Cinema, .Vivid, .Soft}
		for p, i in BUILT {
			n := PICTURE_PRESET_TEXT[p]
			path := fmt.tprintf("%s/%02d %s.ini", PRESETS_DIR, i + 1, n[0])
			preset_file_write(path, n[0], n[1], picture_ini_lines(picture_values(p)))
		}
	}
	names := make([dynamic]string, context.temp_allocator)
	w := os.walker_create_path(PRESETS_DIR)
	for fi in os.walker_walk(&w) {
		if fi.type != .Directory && strings.has_suffix(strings.to_lower(fi.name, context.temp_allocator), ".ini") {
			append(&names, strings.clone(fi.fullpath, context.temp_allocator))
		}
	}
	os.walker_destroy(&w)
	slice.sort(names[:])
	files := make([dynamic]User_Preset)
	for path in names {
		m, err, ok := ini.load_map_from_path(path, context.temp_allocator)
		if err != nil || !ok {
			continue
		}
		sec, has := m["preset"]
		if !has {
			continue
		}
		u := User_Preset{name = strings.clone(sec["name"] or_else filepath.stem(path))}
		u.name_en = strings.clone(sec["name_en"] or_else u.name)
		for k, v in sec {
			if k != "name" && k != "name_en" {
				append(&u.pairs, [2]string{strings.clone(k), strings.clone(v)})
			}
		}
		append(&files, u)
	}
	// Files first, then bof4.ini's [preset.<name>] sections.
	append(&files, ..user_presets[:])
	delete(user_presets)
	user_presets = files
}

@(private = "file")
user_preset_values :: proc(u: User_Preset) -> Picture_Values {
	saved := config
	picture_fields_set(picture_values(.Original))
	for kv in u.pairs {
		apply_setting("window", kv[0], kv[1])
	}
	v := picture_values_of(&config)
	config = saved
	return v
}

// The cycle: 0 Original (built in), then user_presets; -1 Custom.
@(private)
picture_preset_count :: proc() -> int {
	return 1 + len(user_presets)
}

@(private)
picture_preset_index_now :: proc() -> int {
	now := picture_values_of(&config)
	if picture_values_equal(now, picture_values(.Original)) {
		return 0
	}
	for u, i in user_presets {
		if picture_values_equal(now, user_preset_values(u)) {
			return 1 + i
		}
	}
	return -1
}

@(private)
picture_preset_index_apply :: proc(i: int, changed: []bool) {
	if i <= 0 {
		picture_preset_apply(.Original, changed)
		return
	}
	picture_preset_apply(.Custom, changed, nil, user_preset_values(user_presets[i - 1]))
}

@(private)
picture_preset_index_name :: proc(i: int) -> string {
	switch {
	case i < 0:
		n := PICTURE_PRESET_TEXT[.Custom]
		return tr(n[0], n[1])
	case i == 0:
		n := PICTURE_PRESET_TEXT[.Original]
		return tr(n[0], n[1])
	}
	u := user_presets[i - 1]
	return tr(u.name, u.name_en)
}

// Save the picture now as presets/Minha N.ini.
@(private)
picture_preset_save :: proc() -> (name: string, ok: bool) {
	os.make_directory_all(PRESETS_DIR)
	n := 1
	for {
		name = fmt.aprintf("Minha %d", n)
		if !os.exists(fmt.tprintf("%s/%s.ini", PRESETS_DIR, name)) {
			break
		}
		n += 1
	}
	lines := picture_ini_lines(picture_values_of(&config))
	if !preset_file_write(fmt.tprintf("%s/%s.ini", PRESETS_DIR, name), name, name, lines) {
		return name, false
	}
	u := User_Preset{name = name, name_en = name}
	for line in strings.split_lines(lines, context.temp_allocator) {
		k, _, v := strings.partition(line, " = ")
		if k != "" {
			append(&u.pairs, [2]string{strings.clone(k), strings.clone(v)})
		}
	}
	append(&user_presets, u)
	return name, true
}

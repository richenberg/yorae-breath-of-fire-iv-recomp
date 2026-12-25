// Quality-of-life features layered on the recompiled game: native
// replacements for game functions (cpu.hook_overlay) driven by a config file.
//
// Settings come from bof4.ini in the working directory, or the file named by
// BOF4_CONFIG. A missing file means defaults; a malformed value is an error.
// The camp menu's Setting > Extras page changes all but [keys] and [pad]
// bindings in game and writes them back here (options.odin).
//
//   [window]
//   fullscreen = false     ; desktop fullscreen; Alt+Enter or F11 toggles
//   scale = fit            ; fit, or integer (whole multiples of 640x480)
//   filter = nearest       ; nearest (sharp pixels) or linear (smoothed)
//   detail = 2             ; draw the scene at 1, 2, 4, 6, 8 or 9 times the PS1's
//                          ; resolution
//   pause_unfocused = false ; pause while another window has focus
//   smooth_motion = false  ; draw an in-between picture for each repeated
//                          ; frame (30 fps logic shown at 60): field maps
//                          ; and battles redraw the scene, other screens
//                          ; blend prims
//   live_preview = true    ; with the Painel open, a control that changes
//                          ; how the scene is drawn (lighting, shadows,
//                          ; rim, point lights, rays) draws the held frame
//                          ; again at once, instead of waiting for the
//                          ; Painel to close. Needs smooth_motion
//   hardware = true        ; draw the hi-res picture on the graphics card
//                          ; (Vulkan 1.3); false = on the CPU. Read at start
//   smooth_effects = false ; semi-transparent effects mix their texels
//                          ; (bilinear) at detail 2 and 4
//   smooth_textures = false ; the world's textures and people mix their
//                          ; texels at detail 2 and 4, sharpened so texels
//                          ; stay square with soft edges
//   bloom_effects = false  ; additive (glowing) effects light up around
//                          ; them, at detail 2 and 4
//   depth_of_field = false ; third-person field: what stands far from the
//                          ; leader goes soft, at detail 2 and 4
//   color_grade = false    ; third-person field: each map's colour grade
//   vignette = false       ; third-person field: darkened corners
//
//   [audio]
//   latency_ms = 50        ; from a sound being mixed to the speakers, 20..250
//   positional = false     ; sound effects lean to their object's side of the
//                          ; screen and fade with distance (field, battle)
//
//   [retroachievements]   ; the official set, softcore only (not a validated client)
//   enabled = false
//   user =                 ; the RetroAchievements user name
//   token =                ; from the log after a first login with password =
//
//   [disc]
//   instant_loading = true ; run at full host speed while the disc loads
//                          ; behind a still picture
//   skip_black = true      ; run at full host speed while the screen is black
//
//   [field]
//   encounter_rate = 1.0   ; random battle frequency, 0 = none, 2 = double
//   minimap = false        ; round map in the top-left corner; Select
//                          ; toggles it on the field
//   instant_doors = true   ; a town door to a room seen before switches to
//                          ; it at once, with no load
//   dengeki = false        ; open the Dengeki store (cut from the US release),
//                          ; a forest south-west of Mt. Glom on the world map
//                          ; (text in English when dengeki/ holds the files
//                          ; `bof4tools dengeki-patch` builds from the fan patch)
//   restored_items = false ; shops also sell the equipment and items the US
//                          ; release never hands out (Ershin's cut armor, Pole,
//                          ; Slayer, three seeds, Wassail, Draught, Spanner)
//   teacher = true         ; a travelling dog in towns along the story
//                          ; teaches the magic combos, a level at a time
//
//   [text]
//   instant = false        ; show each page of a message at once
//   hold_to_advance = true ; holding confirm reveals and turns pages
//   subtitles = true       ; English lines under the opening movie's
//                          ; Japanese voices
//   descriptions = true    ; gear descriptions name the hidden effects the
//                          ; battle code gives (Render's growth, Dragon
//                          ; Blade vs. dragons, Divine Helm's immunity...)
//   label_plates = false   ; a filled tab round a redrawn picture-word
//                          ; hiding the old word; off, the word is outlined
//                          ; in the tab's colour (clean the art: see
//                          ; docs/projeto/ui-texto-pendente.md)
//
//   [battle]
//   speed = 1.0            ; real-time speed of battles, 1 to MAX_SPEED
//   quick_turns = true     ; no wait between one action and the next
//   quick_idle = true      ; no wait while a round only idles (combatants
//                          ; at rest, a damage number settling)
//   quick_victory = true   ; short EXP and zenny counts, and the results
//                          ; go on by themselves after a moment
//   hide_damage = false    ; hide the damage and healing numbers over
//                          ; combatants (old key: damage_numbers, inverted)
//   skip_seen = true       ; hurry through a skill's cinematic (a dragon
//                          ; transformation) after it has played once
//   sure_learn = true      ; seeing a learnable enemy skill always teaches
//                          ; it, no Guard needed (a guarding member learns
//                          ; first); with the skill slots full it goes to the
//                          ; skills reassigned at camp
//   guard_ap = true        ; a member who guards a round (half damage from
//                          ; attacks) regains a fifth of its max AP
//   examine = true         ; the first command input lists each enemy's
//                          ; learnable skills, green until learned
//   identify = true        ; Scias knows Identify (skill 239, cut from the
//                          ; US release: an enemy's HP, resistances and
//                          ; spoils) from level 3; kept in saves once given
//   exp_rate = 1.0         ; EXP from a won battle, 0 = none, 2 = double
//   zenny_rate = 1.0       ; zenny from a won battle, 0 = none, 2 = double
//   damage_dealt = 1.0     ; damage the party deals, 0.25..16
//   damage_taken = 1.0     ; damage the party takes, 0.25..16
//   enemy_ai = original    ; enemy smarts, 7 tiers each adding to the last:
//                          ; original, aware (no wasted heals, no immune
//                          ; targets), smart (mostly the weakest, heal hurt
//                          ; allies), clever (hit elemental weaknesses),
//                          ; tactical (focus fire, buff allies), cunning
//                          ; (debuff/status the party), ruthless (always the
//                          ; lowest HP, strongest skill), mastermind (more
//                          ; support, damage where it hurts most)
//   ai_by_strength = false ; each enemy's tier follows its max HP against
//                          ; the party's average: under half aware, then a
//                          ; tier per doubling, mastermind from 16 times;
//                          ; enemy_ai is the highest tier any enemy gets
//   ai_moods = false       ; each kind of enemy has a personality (brute,
//                          ; coward, devoted, pack, trickster, proud,
//                          ; machine, steady) and moods from the fight:
//                          ; desperate, enraged, cautious, cocky
//   status_rate = 1.0      ; chance of the party's status effects (and
//                          ; death) landing on enemies, 0..4; immune stays
//                          ; immune
//   ko_hp_loss = inn       ; a member KO'd at the end of a battle loses a
//                          ; tenth of max HP (up to 5 times) until an inn;
//                          ; camp: opening the camp menu gives it back too;
//                          ; off: no loss, and what was lost comes back
//   timed_attacks = false  ; a press as a plain attack lands: x1.5 perfect,
//                          ; x1.2 good (a square cues it once seen)
//   timed_parry = false    ; a press as an enemy's plain attack lands:
//                          ; no damage perfect, half good
//   seen = 0               ; the cinematics played so far (bit per file,
//                          ; kept by the port)
//   combos = 0             ; the magic combos performed so far (bit per
//                          ; combo, kept by the port; F2 Combos page)
//   combo_command = true   ; Combos line in Special's Magic list (or Select) lists the combos
//                          ; the party can cast this round (unseen ones as ???);
//                          ; picking one sets both members' spells and puts
//                          ; the second right behind the first
//   combo_mastery = true   ; each combo performed trains it: 5 levels (1, 3,
//                          ; 6, 10, 15 uses), +5 chain chance each, the
//                          ; fifth sure; a combo never performed chains for sure
//   combo_uses = 0,...     ; times each of the 16 combos was performed
//                          ; (kept by the port, up to 15)
//   balance = false        ; rebalanced mode: enemies x1.5 HP, spells and
//                          ; growth retuned, staves/robes/rings give Wisdom,
//                          ; less late zenny, no gold-enemy EXP farms
//
//   [minigame]
//   speed = 1.0            ; real-time speed of fishing, the Sandflier hunt
//                          ; and Kecak, 0.25 to 1 (0.5 = half speed)
//
//   [camera]
//   rotate_speed = 3.0     ; speed of the L1/R1 camera turn, 1 to MAX_SPEED
//   hold_to_spin = false   ; keep turning while L1/R1 stays held
//   stick = true           ; right stick turns the camera on free-angle maps
//   stick_speed = 120      ; degrees per second at full tilt
//   stick_all_maps = false ; also on maps limited to fixed angles (stick
//                          ; and mouse)
//   mouse = true           ; right-button drag turns the camera: freely where
//                          ; the stick may, else one L1/R1 turn per drag
//   mouse_speed = 0.3      ; degrees per window pixel of drag (0.01 to 4)
//   screen_shake = true    ; camera shake of attacks and events
//   third_person = true    ; camera following behind the leader while walking the
//                          ; field: free turning on every map, L1/R1 (the
//                          ; mouse wheel) zoom
//
//   [mouse]
//   menus = true           ; moving the pointer over a menu row moves the
//                          ; cursor there (qol/mouse_menus.odin)
//
//   [move]
//   stick = true           ; left stick walks toward its exact angle
//   run_tilt = 0.7         ; stick tilt (0..1) that runs; lighter walks
//   instant_start = true   ; walk on the first frame a direction is held
//
//   [save]
//   anywhere = true        ; the camp menu's Save works on every map
//   autosave = true        ; save on entering each field map, to the slot 2
//                          ; card (bof4_slot2.mcd, or BOF4_MCD2)
//   autosave_slot = 15     ; save number on that card used by autosave
//
//   [speedrun]
//   timer = false          ; the play clock in the top-left corner
//   livesplit = false      ; the clock for a LiveSplit autosplitter
//                          ; (timer.odin, docs/livesplit/bof4.asl)
//
//   [cheats]
//   enabled = false        ; show the Painel's CHEATS tab (cheats.odin)
//   infinite_hp = false    ; the party's HP kept full
//   infinite_ap = false    ; the party's AP kept full in battle
//   max_zenny = false      ; Zenny kept at 999,999
//   one_hit = false        ; enemies down to 1 HP in battle
//   warp_map = 0           ; hex map id: a save loaded resumes there (0 off)
//
//   [masters]
//   tracker = true         ; the camp menu's Masters command shows
//                          ; every master's pupil, counter, rewards and
//                          ; level-up bonus
//   alerts = true          ; notice when an apprentice's master has a new
//                          ; skill (or item) ready to teach
//
//   [keys]                 ; console button = keyboard keys (SDL names) and
//   cross = E, Mouse Left  ; mouse: Mouse Left/Middle/Right/X1/X2,
//                          ; Wheel Up/Down (a notch taps the button);
//                          ; an empty value leaves the button unbound
//
//   [pad]                  ; console button = controller buttons (SDL names)
//   cross = a
//
//   [controller]           ; the game's action buttons, set from Setting >
//   custom = off           ; Controls: off uses the game's Type; otherwise
//                          ; nine console buttons for Confirm, Cancel,
//                          ; Action, Menu, Dash, Turn R/L, Rank R/L
//
// The game's own Setting > Options cover what the port does not repeat:
// Dash (Auto runs unless the dash button is held), Camera (Reverse also
// reverses stick and mouse turning) and Vib (the pad is always a DualShock).
package qol

import "core:encoding/ini"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"

import bios "ps:psx/bios"
import host "ps:psx/host"
import render "ps:psx/render"

import "ps:core"

Config :: struct {
	window:                host.Window_Options,
	window_smooth_motion:  bool,
	// Draw the held frame again when an option changes with the Painel
	// open, so what the renderer bakes while drawing follows the control
	// (inbetween.odin inbetween_redraw). Needs smooth_motion, which is
	// what keeps the frame notes.
	window_live_preview:   bool,
	window_hardware:       bool,
	window_smooth_effects: bool,
	window_smooth_textures: bool,
	window_bloom_effects:  bool,
	window_depth_of_field: bool,
	window_color_grade:    bool,
	window_vignette:       bool,
	audio_latency_ms:      int,
	disc_instant_loading:  bool,
	disc_skip_black:       bool,
	encounter_rate:        f64,
	field_minimap:         bool,
	field_instant_doors:   bool,
	field_dengeki:         bool,
	field_restored_items:  bool,
	field_teacher:         bool,
	text_instant:          bool,
	text_hold_to_advance:  bool,
	text_subtitles:        bool,
	text_descriptions:     bool,
	battle_speed:          f64,
	battle_quick_turns:    bool,
	battle_quick_idle:     bool,
	battle_quick_victory:  bool,
	battle_hide_damage: bool,
	battle_skip_seen:      bool,
	battle_sure_learn:     bool,
	battle_guard_ap:       bool,
	battle_examine:        bool,
	battle_identify:       bool,
	battle_exp_rate:       f64,
	battle_damage_dealt:   f64,
	battle_damage_taken:   f64,
	battle_enemy_ai:       Enemy_AI,
	battle_ai_by_strength: bool,
	battle_ai_moods:       bool,
	battle_ko_hp_loss:     Ko_Hp_Loss,
	battle_timed_attacks:  bool,
	battle_timed_parry:    bool,
	battle_status_rate:    f64,
	battle_zenny_rate:     f64,
	battle_seen:           int,
	battle_combos:         int,
	battle_combo_command:  bool,
	battle_combo_mastery:  bool,
	battle_combo_uses:     [16]int,
	battle_balance:        bool,
	minigame_speed:        f64,
	camera_rotate_speed:   f64,
	camera_hold_to_spin:   bool,
	camera_stick:          bool,
	camera_stick_speed:    f64,
	camera_stick_all_maps: bool,
	camera_mouse:          bool,
	camera_mouse_speed:    f64,
	mouse_menus:           bool,
	camera_screen_shake:   bool,
	camera_third_person:   bool,
	move_stick:            bool,
	move_run_tilt:         f64,
	move_instant_start:    bool,
	save_anywhere:         bool,
	autosave:              bool,
	autosave_slot:         int,
	masters_tracker:       bool,
	masters_alerts:        bool,
	turbo_speed:           f64,
	turbo_toggle:          bool,
	fps_counter:           bool,
	// [cheats] (cheats.odin): the Painel's hidden CHEATS tab and its rows.
	cheats_enabled:        bool,
	cheats_hp:             bool,
	cheats_ap:             bool,
	cheats_warp:           int,
	cheats_zenny:          bool,
	cheats_one_hit:        bool,
	// [speedrun] (timer.odin)
	speedrun_timer:        bool,
	// [battle] enemy_info (battle_info.odin)
	battle_enemy_info:     bool,
	speedrun_livesplit:    bool,
	scene_skip:            bool,
	ui_language:           Language,
	audio_pc_music:        bool,
	audio_pc_dir:          string,
	ra_enabled:            bool,
	ra_user:               string,
	ra_password:           string,
	ra_token:              string,
	audio_music_volume:    f64,
	game_language:         Language,
	text_ttf:              bool,
	text_label_plates:     bool,
	text_font:             string,
	text_title_font:       string,
	text_label_font:       string,
	text_font_scale:       f64,
	window_sharpen:        f64,
	window_brightness:     f64,
	window_hd2d:           bool,
	window_arena_ground:   bool,
	window_upscale_tone:   bool,
	assets_load:           bool,
	battle_repeat:         bool,
	window_colorblind:     Colorblind,
	window_pixel_art:      Pixel_Art,
	window_light_sprites:  f64,
	window_lighting:       f64,
	window_sprite_rim:     f64,
	window_sprite_relief:  f64,
	window_sprite_shadows: f64,
	window_torch_shadows:  f64,
	window_sun_occlusion:  f64,
	window_scenery_shadows: f64,
	window_blob_shadow:    f64,
	window_point_lights:   f64,
	window_contact_shadows: f64,
	window_god_rays:        f64,
	window_glow_rays:       f64,
	window_heat_haze:       f64,
	window_cloud_shadows:   f64,
	window_canopy_shadows:  f64,
	window_falling_leaves:  f64,
	window_water_reflections: f64,
	audio_surround:        bool,
	audio_positional:      bool,
	window_reduce_flashes: bool,
	window_tilt_shift:     f64,
	window_scene_glow:     f64,
	window_dust_motes:     f64,
	window_scanlines:      f64,
	window_crt_mask:       f64,
	window_crt_selective:  bool,
	window_rim_soft:       bool,
	window_sub_nclip:      bool,
	window_anti_alias:     bool,
	window_contrast:       f64,
	window_saturation:     f64,
	window_temperature:    f64,
	assets_dump:           bool,
}

config := Config {
	window                 = {pause_unfocused = false, detail = .X4, filter = .Linear, size = .S1280x960},
	window_hardware        = true,
	window_live_preview    = true,
	audio_latency_ms       = 50,
	disc_instant_loading   = true,
	disc_skip_black        = true,
	encounter_rate         = 1,
	field_minimap          = false,
	field_instant_doors    = true,
	field_teacher          = true,
	text_hold_to_advance   = true,
	text_subtitles         = true,
	text_descriptions      = true,
	battle_speed           = 1,
	battle_quick_turns     = true,
	battle_quick_idle      = true,
	battle_quick_victory   = true,
	battle_hide_damage     = false,
	battle_skip_seen       = true,
	battle_sure_learn      = true,
	battle_guard_ap        = true,
	battle_examine         = true,
	battle_identify        = true,
	battle_combo_command   = true,
	battle_combo_mastery   = true,
	battle_exp_rate        = 1,
	battle_damage_dealt    = 1,
	battle_damage_taken    = 1,
	battle_status_rate     = 1,
	battle_zenny_rate      = 1,
	minigame_speed         = 1,
	camera_rotate_speed    = 3,
	camera_stick           = true,
	camera_stick_speed     = 120,
	camera_mouse           = true,
	camera_mouse_speed     = 0.3,
	mouse_menus            = true,
	camera_screen_shake    = true,
	camera_third_person    = true,
	move_stick             = true,
	move_run_tilt          = 0.7,
	move_instant_start     = true,
	save_anywhere          = true,
	autosave               = true,
	autosave_slot          = MAX_SAVE_SLOT,
	masters_tracker        = true,
	masters_alerts         = true,
	turbo_speed            = 3,
	scene_skip             = true,
	audio_pc_music         = true,
	audio_music_volume     = 1,
	game_language          = .English,
	text_ttf               = true,
	text_label_plates      = false,
	text_font_scale        = 1.15,
	window_sharpen         = 0.5,
	window_contrast        = 1,
	assets_load            = true,
	battle_repeat          = true,
	window_saturation      = 1,
	window_blob_shadow     = 1,
	window_arena_ground    = true,
	window_upscale_tone    = true,
}

@(private)
DEFAULT_CONFIG_PATH :: "bof4.ini"

// Upper bound for rates: beyond this the game's counters saturate anyway.
@(private)
MAX_RATE :: 16
// Damage cannot be cut further: below this a battle may not end.
@(private)
MIN_DAMAGE_RATE :: 0.25
// Past 4 every status chance short of immune reaches 100%.
@(private)
MAX_STATUS_RATE :: 4

// Upper bound for speed-ups: past this the host cannot keep up anyway.
@(private)
MAX_SPEED :: 8

// Save numbers per memory card, as the game's save screen shows them.
@(private)
MAX_SAVE_SLOT :: 15

// Fastest right-stick camera turn, degrees per second.
@(private)
MAX_STICK_SPEED :: 720

// Fastest mouse-drag camera turn, degrees per window pixel.
@(private)
MAX_MOUSE_SPEED :: 4

// Load the config file: before host.platform_init, which reads the renderer
// choice.
boot :: proc() -> bool {
	config_defaults = config
	if !load_config() {
		return false
	}
	config_boot = config
	render.hardware_renderer = config.window_hardware
	return true
}

// Install every feature hook (after boot and host.platform_init).
init :: proc() -> bool {
	masters_init()
	retroachievements_init(disc_image("../Breath of Fire IV.cue"))
	host.vblank_hook = vblank
	host.instant_loading = config.disc_instant_loading
	render.smooth_effects = config.window_smooth_effects
	render.smooth_textures = config.window_smooth_textures
	render.bloom_effects = config.window_bloom_effects
	render.depth_of_field = config.window_depth_of_field
	render.vignette = config.window_vignette
	host.skip_black = config.disc_skip_black
	core.audio_surround = config.audio_surround
	core.audio_apply(config.audio_latency_ms)
	bios.pad_set_rumble(1)
	host.mouse_drag = config.camera_mouse
	host.fps_shown = config.fps_counter
	render.sharpen = i32(config.window_sharpen * 256)
	render.adjust_set(config.window_brightness, config.window_contrast, config.window_saturation, config.window_temperature, int(config.window_colorblind))
	picture_effects_apply()
	texture_pack_load()
	return host.window_apply(config.window) && encounter_init() && text_init() && camera_init() && movement_init() && save_init() && tracker_init() && popup_init() && learning_init() && combo_menu_init() && guard_init() && rewards_init() && damage_init() && ai_init() && ko_loss_init() && status_init() && victory_init() && quick_battle_init() && shake_init() && warp_init() && menu_draw_init() && button_text_init() && identify_init() && balance_init() && camp_menu_init() && setting_menu_init() && map_geometry_init() && collision_init() && sections_init() && fade_init() && inbetween_init() && interiors_init() && map_mods_init() && map_editor_init() && mouse_menus_init() && dengeki_init() && restored_init() && teacher_init() && descriptions_init() && npc_swap_init() && cinematics_init() && autoplay_init() && scene_skip_init() && bestiary_init() && pc_music_init() && translate_init() && font_replace_init() && labels_init() && map_tags_init() && painel_init() && battle_portrait_init()
}

// Follow the game's state once per emulated vblank.
@(private = "file")
vblank :: proc() {
	speed_follow_mode()
	wide_follow_mode()
	achievements_vblank()
	map_tags_vblank()
	grade_follow()
	painel_vblank()
	scene_skip_vblank()
	bestiary_vblank()
	translate_vblank()
	font_replace_vblank()
	labels_vblank()
	assets_dump_vblank()
	texture_pack_vblank()
	controls_vblank()
	button_icons_vblank()
	tracker_vblank()
	dengeki_vblank()
	restored_vblank()
	village_vblank()
	minimap_vblank()
	map_editor_vblank()
	cinematics_vblank()
	subtitles_vblank()
	cheats_vblank()
	positional_audio_vblank()
	retroachievements_vblank()
	timer_vblank()
	combos_vblank()
	combo_menu_vblank()
	balance_vblank()
	autoplay_vblank()
	interiors_vblank()
	pressed := panel_vblank()
	journal_select(pressed)
	combos_select(pressed)
	if masters_active() {
		masters_vblank(pressed)
	}
}

@(private)
load_config :: proc() -> bool {
	path, named := config_path()
	if !named && !os.exists(path) {
		return true
	}
	m, err, ok := ini.load_map_from_path(path, context.temp_allocator)
	if err != nil || !ok {
		fmt.eprintln("config: cannot read", path, err)
		return false
	}
	// A setting this version does not know (one removed since, or a typo) or
	// cannot parse is skipped with a warning and keeps its default, so a
	// file from an older version still starts the game.
	clear(&user_presets)
	for section, pairs in m {
		for key, value in pairs {
			// The player's picture presets (options.odin).
			if strings.has_prefix(section, "preset.") {
				user_preset_add(section[len("preset."):], key, value)
				continue
			}
			if !apply_setting(section, key, value) {
				fmt.eprintf("config: %s: ignoring bad setting [%s] %s = %s\n", path, section, key, value)
			}
		}
	}
	// Before glow_rays, [window] god_rays was the shafts from the bright
	// parts (god_rays now comes from the sky): an older file's value
	// carries over to both.
	if w, has := m["window"]; has {
		if _, old := w["god_rays"]; old {
			if _, glow := w["glow_rays"]; !glow {
				config.window_glow_rays = config.window_god_rays
			}
		}
	}
	return true
}

@(private)
apply_setting :: proc(section, key, value: string) -> bool {
	switch {
	case section == "keys" || section == "pad":
		return parse_binding(section, key, value)
	case section == "controller" && key == "custom":
		return parse_controller_custom(value)
	case section == "window" && key == "smooth_motion":
		return parse_bool(value, &config.window_smooth_motion)
	case section == "window" && key == "live_preview":
		return parse_bool(value, &config.window_live_preview)
	case section == "window" && key == "hardware":
		return parse_bool(value, &config.window_hardware)
	case section == "window" && key == "smooth_effects":
		return parse_bool(value, &config.window_smooth_effects)
	case section == "window" && key == "smooth_textures":
		return parse_bool(value, &config.window_smooth_textures)
	case section == "window" && key == "bloom_effects":
		return parse_bool(value, &config.window_bloom_effects)
	case section == "window" && key == "depth_of_field":
		return parse_bool(value, &config.window_depth_of_field)
	case section == "window" && key == "color_grade":
		return parse_bool(value, &config.window_color_grade)
	case section == "window" && key == "vignette":
		return parse_bool(value, &config.window_vignette)
	case section == "window" && key == "fps_counter":
		return parse_bool(value, &config.fps_counter)
	case section == "window":
		return apply_window_setting(key, value)
	case section == "audio" && key == "positional":
		return parse_bool(value, &config.audio_positional)
	case section == "audio" && key == "surround":
		return parse_bool(value, &config.audio_surround)
	case section == "audio" && key == "latency_ms":
		return parse_int(value, core.AUDIO_LATENCY_MIN, core.AUDIO_LATENCY_MAX, &config.audio_latency_ms)
	case section == "disc" && key == "instant_loading":
		return parse_bool(value, &config.disc_instant_loading)
	case section == "disc" && key == "skip_black":
		return parse_bool(value, &config.disc_skip_black)
	case section == "field" && key == "encounter_rate":
		return parse_range(value, 0, MAX_RATE, &config.encounter_rate)
	case section == "field" && key == "minimap":
		return parse_bool(value, &config.field_minimap)
	case section == "field" && key == "instant_doors":
		return parse_bool(value, &config.field_instant_doors)
	case section == "field" && key == "dengeki":
		return parse_bool(value, &config.field_dengeki)
	case section == "field" && key == "restored_items":
		return parse_bool(value, &config.field_restored_items)
	case section == "field" && key == "teacher":
		return parse_bool(value, &config.field_teacher)
	case section == "battle" && key == "speed":
		return parse_speed(value, &config.battle_speed)
	case section == "battle" && key == "quick_turns":
		return parse_bool(value, &config.battle_quick_turns)
	case section == "battle" && key == "quick_idle":
		return parse_bool(value, &config.battle_quick_idle)
	case section == "battle" && key == "quick_victory":
		return parse_bool(value, &config.battle_quick_victory)
	case section == "battle" && key == "hide_damage":
		hide_damage_seen = true
		return parse_bool(value, &config.battle_hide_damage)
	case section == "battle" && key == "damage_numbers":
		// The old key, the other way round; hide_damage wins when both are there.
		show: bool
		ok := parse_bool(value, &show)
		if ok && !hide_damage_seen {
			config.battle_hide_damage = !show
		}
		return ok
	case section == "battle" && key == "skip_seen":
		return parse_bool(value, &config.battle_skip_seen)
	case section == "battle" && key == "sure_learn":
		return parse_bool(value, &config.battle_sure_learn)
	case section == "battle" && key == "guard_ap":
		return parse_bool(value, &config.battle_guard_ap)
	case section == "battle" && key == "examine":
		return parse_bool(value, &config.battle_examine)
	case section == "battle" && key == "identify":
		return parse_bool(value, &config.battle_identify)
	case section == "battle" && key == "damage_dealt":
		return parse_range(value, MIN_DAMAGE_RATE, MAX_RATE, &config.battle_damage_dealt)
	case section == "battle" && key == "damage_taken":
		return parse_range(value, MIN_DAMAGE_RATE, MAX_RATE, &config.battle_damage_taken)
	case section == "battle" && key == "enemy_ai":
		for name, tier in ENEMY_AI_KEYS {
			if value == name {
				config.battle_enemy_ai = tier
				return true
			}
		}
		return false
	case section == "battle" && key == "ai_by_strength":
		return parse_bool(value, &config.battle_ai_by_strength)
	case section == "battle" && key == "ai_moods":
		return parse_bool(value, &config.battle_ai_moods)
	case section == "battle" && key == "status_rate":
		return parse_range(value, 0, MAX_STATUS_RATE, &config.battle_status_rate)
	case section == "battle" && key == "timed_attacks":
		return parse_bool(value, &config.battle_timed_attacks)
	case section == "battle" && key == "timed_parry":
		return parse_bool(value, &config.battle_timed_parry)
	case section == "ui" && key == "language":
		for name, lang in LANGUAGE_KEYS {
			if value == name {
				config.ui_language = lang
				return true
			}
		}
		return false
	case section == "battle" && key == "ko_hp_loss":
		for name, mode in KO_HP_LOSS_KEYS {
			if value == name {
				config.battle_ko_hp_loss = mode
				return true
			}
		}
		return false
	case section == "battle" && key == "exp_rate":
		return parse_range(value, 0, MAX_RATE, &config.battle_exp_rate)
	case section == "battle" && key == "zenny_rate":
		return parse_range(value, 0, MAX_RATE, &config.battle_zenny_rate)
	case section == "battle" && key == "seen":
		return parse_int(value, 0, CINEMATICS_ALL, &config.battle_seen)
	case section == "battle" && key == "combos":
		return parse_int(value, 0, COMBOS_ALL, &config.battle_combos)
	case section == "battle" && key == "combo_command":
		return parse_bool(value, &config.battle_combo_command)
	case section == "battle" && key == "combo_mastery":
		return parse_bool(value, &config.battle_combo_mastery)
	case section == "battle" && key == "balance":
		return parse_bool(value, &config.battle_balance)
	case section == "battle" && key == "combo_uses":
		return parse_combo_uses(value, &config.battle_combo_uses)
	case section == "minigame" && key == "speed":
		return parse_range(value, core.AUDIO_MIN_SPEED, 1, &config.minigame_speed)
	case section == "text" && key == "instant":
		return parse_bool(value, &config.text_instant)
	case section == "text" && key == "hold_to_advance":
		return parse_bool(value, &config.text_hold_to_advance)
	case section == "text" && key == "subtitles":
		return parse_bool(value, &config.text_subtitles)
	case section == "text" && key == "descriptions":
		return parse_bool(value, &config.text_descriptions)
	case section == "camera" && key == "rotate_speed":
		return parse_speed(value, &config.camera_rotate_speed)
	case section == "camera" && key == "hold_to_spin":
		return parse_bool(value, &config.camera_hold_to_spin)
	case section == "camera" && key == "stick":
		return parse_bool(value, &config.camera_stick)
	case section == "camera" && key == "stick_speed":
		return parse_range(value, 1, MAX_STICK_SPEED, &config.camera_stick_speed)
	case section == "mouse" && key == "menus":
		return parse_bool(value, &config.mouse_menus)
	case section == "camera" && key == "mouse":
		return parse_bool(value, &config.camera_mouse)
	case section == "camera" && key == "mouse_speed":
		return parse_range(value, 0.01, MAX_MOUSE_SPEED, &config.camera_mouse_speed)
	case section == "camera" && key == "stick_all_maps":
		return parse_bool(value, &config.camera_stick_all_maps)
	case section == "camera" && key == "screen_shake":
		return parse_bool(value, &config.camera_screen_shake)
	case section == "camera" && key == "third_person":
		return parse_bool(value, &config.camera_third_person)
	case section == "move" && key == "stick":
		return parse_bool(value, &config.move_stick)
	case section == "move" && key == "run_tilt":
		return parse_range(value, 0, 1, &config.move_run_tilt)
	case section == "move" && key == "instant_start":
		return parse_bool(value, &config.move_instant_start)
	case section == "move" && key == "free":
		// Free walk is always on now; older files may still set it.
		return true
	case section == "save" && key == "anywhere":
		return parse_bool(value, &config.save_anywhere)
	case section == "save" && key == "autosave":
		return parse_bool(value, &config.autosave)
	case section == "save" && key == "autosave_slot":
		return parse_int(value, 1, MAX_SAVE_SLOT, &config.autosave_slot)
	case section == "masters" && key == "tracker":
		return parse_bool(value, &config.masters_tracker)
	case section == "masters" && key == "alerts":
		return parse_bool(value, &config.masters_alerts)
	case section == "turbo" && key == "speed":
		return parse_range(value, 1.5, MAX_SPEED, &config.turbo_speed)
	case section == "turbo" && key == "toggle":
		return parse_bool(value, &config.turbo_toggle)
	case section == "battle" && key == "enemy_info":
		return parse_bool(value, &config.battle_enemy_info)
	case section == "speedrun" && key == "timer":
		return parse_bool(value, &config.speedrun_timer)
	case section == "speedrun" && key == "livesplit":
		return parse_bool(value, &config.speedrun_livesplit)
	case section == "cheats" && key == "enabled":
		return parse_bool(value, &config.cheats_enabled)
	case section == "cheats" && key == "infinite_hp":
		return parse_bool(value, &config.cheats_hp)
	case section == "cheats" && key == "infinite_ap":
		return parse_bool(value, &config.cheats_ap)
	case section == "cheats" && key == "max_zenny":
		return parse_bool(value, &config.cheats_zenny)
	case section == "cheats" && key == "one_hit":
		return parse_bool(value, &config.cheats_one_hit)
	case section == "cheats" && key == "warp_map":
		v, ok := strconv.parse_int(value, 16)
		if !ok || v < 0 || v > 0xffff {
			return false
		}
		config.cheats_warp = v
		return true
	case section == "battle" && key == "repeat":
		return parse_bool(value, &config.battle_repeat)
	case section == "assets" && key == "load":
		return parse_bool(value, &config.assets_load)
	case section == "assets" && key == "dump":
		return parse_bool(value, &config.assets_dump)
	case section == "text" && key == "ttf":
		return parse_bool(value, &config.text_ttf)
	case section == "text" && key == "label_plates":
		return parse_bool(value, &config.text_label_plates)
	case section == "text" && key == "font_scale":
		return parse_range(value, 0.7, 1.6, &config.text_font_scale)
	case section == "text" && key == "label_font":
		config.text_label_font = strings.clone(value)
		return true
	case section == "text" && key == "title_font":
		config.text_title_font = strings.clone(value)
		return true
	case section == "text" && key == "font":
		config.text_font = strings.clone(value)
		return true
	case section == "text" && key == "game_language":
		for name, lang in LANGUAGE_KEYS {
			if value == name {
				config.game_language = lang
				return true
			}
		}
		return false
	case section == "disc" && key == "image":
		// Read before the machine starts (disc_image.odin).
		return true
	case section == "audio" && key == "pc_music":
		return parse_bool(value, &config.audio_pc_music)
	case section == "retroachievements" && key == "enabled":
		return parse_bool(value, &config.ra_enabled)
	case section == "retroachievements" && key == "user":
		config.ra_user = strings.clone(value)
		return true
	case section == "retroachievements" && key == "password":
		config.ra_password = strings.clone(value)
		return true
	case section == "retroachievements" && key == "token":
		config.ra_token = strings.clone(value)
		return true
	case section == "audio" && key == "pc_dir":
		config.audio_pc_dir = strings.clone(value)
		return true
	case section == "audio" && key == "music_volume":
		return parse_range(value, 0, 2, &config.audio_music_volume)
	case section == "text" && key == "scene_skip":
		return parse_bool(value, &config.scene_skip)
	}
	return false
}

@(private)
apply_window_setting :: proc(key, value: string) -> bool {
	w := &config.window
	switch key {
	case "sharpen":
		return parse_range(value, 0, 1, &config.window_sharpen)
	case "colorblind":
		for name, v in COLORBLIND_KEYS {
			if value == name {
				config.window_colorblind = v
				return true
			}
		}
		return false
	case "light_sprites":
		return parse_range(value, 0, 1, &config.window_light_sprites)
	case "lighting":
		return parse_range(value, 0, 1, &config.window_lighting)
	case "sprite_rim":
		return parse_range(value, 0, 1, &config.window_sprite_rim)
	case "sprite_relief":
		return parse_range(value, 0, 1, &config.window_sprite_relief)
	case "sprite_shadows":
		return parse_range(value, 0, 1, &config.window_sprite_shadows)
	case "torch_shadows":
		return parse_range(value, 0, 1, &config.window_torch_shadows)
	case "sun_occlusion":
		return parse_range(value, 0, 1, &config.window_sun_occlusion)
	case "scenery_shadows":
		return parse_range(value, 0, 1, &config.window_scenery_shadows)
	case "blob_shadow":
		return parse_range(value, 0, 1, &config.window_blob_shadow)
	case "point_lights":
		return parse_range(value, 0, 1, &config.window_point_lights)
	case "pixel_art":
		for name, v in PIXEL_ART_KEYS {
			if value == name {
				config.window_pixel_art = v
				return true
			}
		}
		return false
	case "reduce_flashes":
		return parse_bool(value, &config.window_reduce_flashes)
	case "hd2d":
		return parse_bool(value, &config.window_hd2d)
	case "tilt_shift":
		return parse_range(value, 0, 1, &config.window_tilt_shift)
	case "scene_glow":
		return parse_range(value, 0, 1, &config.window_scene_glow)
	case "contact_shadows":
		return parse_range(value, 0, 1, &config.window_contact_shadows)
	case "god_rays":
		return parse_range(value, 0, 1, &config.window_god_rays)
	case "glow_rays":
		return parse_range(value, 0, 1, &config.window_glow_rays)
	case "heat_haze":
		return parse_range(value, 0, 1, &config.window_heat_haze)
	case "cloud_shadows":
		return parse_range(value, 0, 1, &config.window_cloud_shadows)
	case "canopy_shadows":
		return parse_range(value, 0, 1, &config.window_canopy_shadows)
	case "falling_leaves":
		return parse_range(value, 0, 1, &config.window_falling_leaves)
	case "water_reflections":
		return parse_range(value, 0, 1, &config.window_water_reflections)
	case "dust_motes":
		return parse_range(value, 0, 1, &config.window_dust_motes)
	case "scanlines":
		return parse_range(value, 0, 1, &config.window_scanlines)
	case "upscale_tone":
		return parse_bool(value, &config.window_upscale_tone)
	case "arena_ground":
		return parse_bool(value, &config.window_arena_ground)
	case "crt_selective":
		return parse_bool(value, &config.window_crt_selective)
	case "rim_soft":
		return parse_bool(value, &config.window_rim_soft)
	case "sub_nclip":
		return parse_bool(value, &config.window_sub_nclip)
	case "crt_mask":
		return parse_range(value, 0, 1, &config.window_crt_mask)
	case "anti_alias":
		return parse_bool(value, &config.window_anti_alias)
	case "brightness":
		return parse_range(value, -0.5, 0.5, &config.window_brightness)
	case "contrast":
		return parse_range(value, 0.5, 1.5, &config.window_contrast)
	case "saturation":
		return parse_range(value, 0, 2, &config.window_saturation)
	case "temperature":
		return parse_range(value, -1, 1, &config.window_temperature)
	case "fullscreen":
		return parse_bool(value, &w.fullscreen)
	case "pause_unfocused":
		return parse_bool(value, &w.pause_unfocused)
	case "scale":
		switch value {
		case "fit":
			w.scale = .Fit
		case "integer":
			w.scale = .Integer
		case:
			return false
		}
		return true
	case "widescreen":
		return parse_bool(value, &w.widescreen)
	case "aspect":
		for name, a in ASPECT_KEYS {
			if value == name {
				w.aspect = a
				return true
			}
		}
		return false
	case "size":
		for s, size in host.WINDOW_SIZES {
			if value == fmt.tprintf("%dx%d", s.x, s.y) {
				w.size = size
				return true
			}
		}
		return false
	case "detail":
		switch value {
		case "1":
			w.detail = .X1
		case "2":
			w.detail = .X2
		case "4":
			w.detail = .X4
		case "6":
			w.detail = .X6
		case "8":
			w.detail = .X8
		case "9":
			w.detail = .X9
		case:
			return false
		}
		return true
	case "filter":
		switch value {
		case "nearest":
			w.filter = .Nearest
		case "linear":
			w.filter = .Linear
		case:
			return false
		}
		return true
	}
	return false
}

// A comma-separated list of keyboard keys or controller buttons for one
// console button; it replaces that button's default sources (an empty list
// leaves it unbound).
@(private)
parse_binding :: proc(section, key, value: string) -> bool {
	bit := host.pad_bit_from_name(key) or_return
	names := make([dynamic]string, context.temp_allocator)
	for n in strings.split(value, ",", context.temp_allocator) {
		if t := strings.trim_space(n); t != "" {
			append(&names, t)
		}
	}
	if section == "keys" {
		return host.bind_keys(bit, names[:])
	}
	return host.bind_buttons(bit, names[:])
}

@(private)
parse_bool :: proc(value: string, out: ^bool) -> bool {
	switch value {
	case "true":
		out^ = true
	case "false":
		out^ = false
	case:
		return false
	}
	return true
}

@(private)
parse_speed :: proc(value: string, out: ^f64) -> bool {
	return parse_range(value, 1, MAX_SPEED, out)
}

@(private)
parse_int :: proc(value: string, lo, hi: int, out: ^int) -> bool {
	v, ok := strconv.parse_int(value, 10)
	if !ok || v < lo || v > hi {
		return false
	}
	out^ = v
	return true
}

@(private)
parse_range :: proc(value: string, lo, hi: f64, out: ^f64) -> bool {
	v, ok := strconv.parse_f64(value)
	if !ok || v < lo || v > hi {
		return false
	}
	out^ = v
	return true
}

// [battle] hide_damage was read: the old damage_numbers key no longer applies.
@(private = "file")
hide_damage_seen: bool

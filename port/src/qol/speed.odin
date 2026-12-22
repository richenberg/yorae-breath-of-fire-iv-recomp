// Battle speed and minigame slow motion.
//
// Battles run with emulated time sped up relative to real time, and
// minigames slowed down (host.set_speed), so every animation, timer and sound
// effect keeps its in-game length in ticks and only passes faster or slower
// on the wall clock. Nothing assumes a presentation rate: the speed is
// applied to the console's own vblank clock.
//
// Quick turns and quick idle (quick_battle.odin) do not touch the clock:
// they cut game frames instead, so nothing on screen changes pace.
//
// A minigame is recognised by its code overlay being resident: each overlay's
// first word is its global id (see cpu.Ovl_Entry), so reading the slot says
// which one is loaded.
package qol

import "core:os"
import "core:strconv"
import sdl "vendor:sdl2"

import "ps:core"
import cpu "ps:psx/cpu"
import host "ps:psx/host"
import render "ps:psx/render"
import scene "../scene"

@(private)
GAME_MODE_FIELD :: 2
@(private)
GAME_FRAME :: 0x80116b20 // u32, counts game frames

@(private)
MODE_BATTLE :: 5

@(private = "file")
Minigame :: struct {
	slot: u32,
	id:   u32,
}

// Minigame code overlays. Fishing: loaded by the fishing-spot maps (AREAE000
// etc.), the only code reading the fish records at 0x8011b920. Sandflier hunt:
// AREAE036 (map 0x0824), whose clock byte 0x801f7c07 is the one the known
// "clock stopped" cheat freezes. Kecak: SYSTEM/COMMU09B.EMI, the Faerie
// Village games house entry that carries its own instrument bank and a rising
// u16 beat table at 0x801eb000.
@(private = "file")
MINIGAMES :: [?]Minigame {
	{0x801aa000, 24},  // fishing
	{0x801f0800, 585}, // Sandflier hunt
	{0x801aa000, 37},  // Kecak
}

// Set the speed for the current game mode; called every vblank.
@(private)
speed_follow_mode :: proc() {
	speed := 1.0
	if cpu.lhu(GAME_MODE) == MODE_BATTLE {
		speed = config.battle_speed
	} else if minigame_resident() {
		speed = config.minigame_speed
	}
	if turbo_active() {
		speed = clamp(speed * config.turbo_speed, 1, MAX_SPEED)
	}
	host.set_speed(speed)
}

@(private = "file")
turbo: struct {
	on:   bool, // toggled on (turbo_toggle)
	prev: bool, // the turbo control was held last vblank
}

// Turbo: the whole game sped up while F or a controller's right stick button
// (R3, which the PS1 digital pad never sees) is held, or toggled on and off
// by it with turbo_toggle. F counts only when the config has not bound it to
// a pad button.
@(private = "file")
turbo_active :: proc() -> bool {
	held := false
	if core.input.keys[sdl.Scancode.F] == {} {
		held = sdl.GetKeyboardState(nil)[sdl.Scancode.F] != 0
	}
	for pad in core.input.pads {
		if pad != nil && sdl.GameControllerGetButton(pad, .RIGHTSTICK) != 0 {
			held = true
		}
	}
	pressed := held && !turbo.prev
	turbo.prev = held
	if host.menu_open {
		return false
	}
	if !config.turbo_toggle {
		turbo.on = false
		return held
	}
	if pressed {
		turbo.on = !turbo.on
	}
	return turbo.on
}

@(private = "file")
minigame_resident :: proc() -> bool {
	games := MINIGAMES
	for g in games {
		if cpu.lw(g.slot) == g.id {
			return true
		}
	}
	return false
}

// Widescreen where the port knows the screen: the field and its events
// (FLD_MAIN in the engine slot) see wider, with their text boxes narrowed
// back. Logos, the title, movies, battles and the world map stay 4:3, their sides
// filled from the picture's edges (host edges_fill).
@(private)
wide_follow_mode :: proc() {
	mode := cpu.lhu(GAME_MODE)
	engine := cpu.lw(SLOT_ENGINE)
	// Every mode but battle while FLD_MAIN runs: the field also draws while
	// the mode still says loading (fading in after a menu or a door).
	// The camp menu runs over FLD_MAIN: its backdrop drawn last frame says it
	// is the screen shown (the mode says 3 through its fade back to the field
	// too, so the mode cannot tell). It stays 4:3, its backdrop drawn on its
	// own widening the sides: narrowing its windows leaves stale pieces, as it
	// redraws only what changed.
	render.backdrop_clut = cpu.lw(SLOT_MENU) == CAMP_MENU_ID ? CAMP_BACKDROP_CLUT : -1
	// It draws on every other vblank: shown while drawn in the last few.
	if render.backdrop_total != wide_backdrop_seen {
		wide_backdrop_seen = render.backdrop_total
		wide_backdrop_age = 0
	} else if wide_backdrop_age < BACKDROP_HOLD {
		wide_backdrop_age += 1
	}
	menu := wide_backdrop_age < BACKDROP_HOLD
	field := engine == FLD_MAIN && mode != MODE_BATTLE && !menu
	// Text boxes are narrowed only where the field redraws all of its picture
	// each frame (control, events, camera turns): a menu fading in under mode 3
	// keeps what it drew, so a narrowed piece would stay.
	narrow := mode == GAME_MODE_FIELD || mode == 4 || mode == 6
	// A battle is the same 3D scene: widened too, its HUD (drawn whole each
	// frame) narrowed back to shape.
	battle := mode == MODE_BATTLE
	// Debug (BOF4_RECT_LOG=N): log N textured rectangles once a battle has
	// drawn for a while, to find the HUD's picture-words.
	@(static) rect_wait := 0
	if (battle || os.get_env("BOF4_RECT_LOG_ANY", context.temp_allocator) != "") && rect_wait >= 0 {
		rect_wait += 1
		at, at_ok := strconv.parse_int(os.get_env("BOF4_RECT_LOG_AT", context.temp_allocator))
		if rect_wait == (at_ok ? at : 600) {
			n, _ := strconv.parse_int(os.get_env("BOF4_RECT_LOG", context.temp_allocator))
			render.rect_log_left = n
			rect_wait = -1
		}
	}
	render.narrow_flat = battle
	render.cloud_small = on_world_map()
	render.world_map = render.cloud_small
	host.wide_set(field || battle, field || battle, narrow || battle)
	render.scene_3d = field || mode == MODE_BATTLE
}


@(private = "file")
FLD_MAIN :: 0x0f // FLD_MAIN.EMI's overlay id, as the engine slot's first word

@(private = "file")
wide_backdrop_seen: u64
@(private = "file")
wide_backdrop_age: int = BACKDROP_HOLD
@(private = "file")
BACKDROP_HOLD :: 4

@(private = "file")
CAMP_MENU_ID :: 0x11 // the camp menu's overlay id in SLOT_MENU
@(private = "file")
CAMP_BACKDROP_CLUT :: 0x3f80 // the CLUT word of the camp menu's backdrop pieces

// The battle's portraits (the command window's and the HP gauges') are 2D
// drawn with the characters' CLUT rows, so the widescreen narrowing cannot
// tell them from the characters by their look: their packets are filed as
// screen drawing (scene.screen_add), as the dialogue portraits are.
@(private = "file")
BATTLE_PORTRAIT_DRAW :: 0x801514a8

@(private = "file")
battle_portrait: cpu.Func_Proc

@(private)
battle_portrait_init :: proc() -> bool {
	ok: bool
	battle_portrait, ok = cpu.hook(BATTLE_PORTRAIT_DRAW, battle_portrait_draw)
	return ok
}

@(private = "file")
battle_portrait_draw :: proc() {
	lo := cpu.lw(SPRITE_PACKETS)
	battle_portrait()
	scene.screen_add(lo, cpu.lw(SPRITE_PACKETS))
}

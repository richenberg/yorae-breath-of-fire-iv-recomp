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

import sdl "vendor:sdl2"

import "ps:core"
import cpu "ps:psx/cpu"
import host "ps:psx/host"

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
	field := engine == FLD_MAIN && mode != MODE_BATTLE
	// The camp menu redraws only what changed and reuses what VRAM holds, so
	// narrowing its windows in the hi-res target leaves stale pieces: it stays
	// 4:3 with filled sides until its windows can be told apart reliably.
	host.wide_set(field, field)
}


@(private = "file")
FLD_MAIN :: 0x0f // FLD_MAIN.EMI's overlay id, as the engine slot's first word

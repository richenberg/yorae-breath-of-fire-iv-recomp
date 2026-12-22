// Positional sound (not a game feature; `[audio] positional`, off by
// default): a sound effect leans to the side of the screen its source is on
// and fades a little with its distance from the view's centre, as the
// camera turns. The game's own voice volumes are left as they are: the pan
// is a host gain on each of the slot's voices (spu.voice_gain), applied as
// the SPU mixes.
//
// The source: on the field, the object the game ties the sound to
// (SOUND_SLOT +0x10, SOUND_PLAY's a2); only lasting sounds (a fountain, a
// mill) carry one. In battle no sound carries an object (every slot of an
// 080c battle had object 0), so a sound that starts while a combatant acts
// (BATTLE_STATE at ROUND_ACTION) is given that actor (ACTION +0), and
// follows the actor's battle object (the battle's object pools, byte +1 the
// combatant id, position at +0xc) as it runs to its target and back. Sounds
// with no source (menus, music, the command window) are untouched.
package qol

import "core:math"

import cpu "ps:psx/cpu"
import spu "ps:psx/spu"

@(private = "file")
SOUND_SLOT :: 0x8011ce10
@(private = "file")
SOUND_SLOTS :: 24
@(private = "file")
SOUND_SLOT_SIZE :: 0x14
@(private = "file")
SLOT_FIRST_VOICE :: 2
@(private = "file")
SLOT_VOICES :: 3
@(private = "file")
SLOT_SOUND :: 4
@(private = "file")
SLOT_OBJECT :: 0x10
@(private = "file")
OBJ_POS :: 0xc // s32 x, y, z, 16.16 a cell
// The object pools of the scene (as inbetween.odin reads them): OBJECT_SET
// picks a list of {base, stride, count}, base 0 ending it.
@(private = "file")
OBJECT_SET :: 0x80116fad
@(private = "file")
OBJECT_SETS :: 0x801744f8
@(private = "file")
OBJECT_ACTIVE :: 0x02 // byte 0 flag
@(private = "file")
OBJECT_ID :: 1 // battle objects: the combatant id (ACTION's actor)
@(private = "file")
MODE_BATTLE :: 5
@(private = "file")
ROUND_ACTION :: 0x0303
@(private = "file")
NO_ACTOR :: 0xff
@(private = "file")
UNITY :: 0x8000
// How much the far side drops for a sound fully to one side (0..1).
@(private = "file")
PAN_DEPTH :: 0.7
// Screen x (view x / depth) taken as fully to one side.
@(private = "file")
PAN_FULL :: 0.6
// Distance from the camera's target (CAM_TARGET units, 256 a cell) where
// the fade starts and where it reaches its floor, and that floor.
@(private = "file")
FADE_NEAR :: 4 * 256
@(private = "file")
FADE_FAR :: 20 * 256
@(private = "file")
FADE_FLOOR :: 0.4

@(private = "file")
positional: struct {
	on:    bool, // gains were set last frame
	// Per slot: what it played when last seen (sound and first voice, to
	// tell a new sound), and the battle actor it was given.
	seen:  [SOUND_SLOTS]u32,
	actor: [SOUND_SLOTS]u8,
}

// Once per vblank (config.odin).
@(private)
positional_audio_vblank :: proc() {
	if !config.audio_positional {
		if positional.on {
			spu.voice_gain = {}
			positional.on = false
		}
		return
	}
	positional.on = true
	gains: [len(spu.voice_gain)][2]i32
	target := [3]f32{f32(i16(cpu.lhu(CAM_TARGET))), f32(i16(cpu.lhu(CAM_TARGET + 2))), f32(i16(cpu.lhu(CAM_TARGET + 4)))}
	battle := cpu.lhu(GAME_MODE) == MODE_BATTLE
	acting := battle && cpu.lhu(BATTLE_STATE) == ROUND_ACTION
	for i in u32(0) ..< SOUND_SLOTS {
		slot := SOUND_SLOT + i * SOUND_SLOT_SIZE
		if cpu.lbu(slot) == 0 {
			positional.seen[i] = 0
			continue
		}
		first, count := cpu.lbu(slot + SLOT_FIRST_VOICE), cpu.lbu(slot + SLOT_VOICES)
		// A new sound in the slot: in battle, its actor.
		key := 1 << 31 | cpu.lhu(slot + SLOT_SOUND) << 8 | first
		if key != positional.seen[i] {
			positional.seen[i] = key
			positional.actor[i] = acting ? u8(cpu.lbu(ACTION)) : NO_ACTOR
		}
		obj := cpu.lw(slot + SLOT_OBJECT)
		if !in_ram(obj) && battle && positional.actor[i] != NO_ACTOR {
			obj = battle_object(positional.actor[i])
		}
		if !in_ram(obj) {
			continue
		}
		w := [3]f32{
			f32(i32(cpu.lw(obj + OBJ_POS))) / 256,
			f32(i32(cpu.lw(obj + OBJ_POS + 4))) / 256,
			f32(i32(cpu.lw(obj + OBJ_POS + 8))) / 256,
		}
		g, ok := pan_gains(w, target)
		if !ok {
			continue
		}
		for v in first ..< min(first + count, u32(len(gains))) {
			gains[v] = g
		}
	}
	spu.voice_gain = gains
}

// The battle object of combatant `id`, 0 when none is up.
@(private = "file")
battle_object :: proc(id: u8) -> u32 {
	list := cpu.lw(OBJECT_SETS + 4 * u32(cpu.lbu(OBJECT_SET)))
	if !in_ram(list) {
		return 0
	}
	for g := list; in_ram(g) && cpu.lw(g) != 0; g += 12 {
		base, stride, count := cpu.lw(g), cpu.lw(g + 4), cpu.lw(g + 8)
		// The combatants' pools (party 0x1a4, enemies 0x1c8 a object), not
		// the effects' (0x9c), whose byte +1 is not a combatant.
		if !in_ram(base) || count > 64 || stride < 0x100 {
			continue
		}
		for k in u32(0) ..< count {
			o := base + k * stride
			if cpu.lbu(o) & OBJECT_ACTIVE != 0 && u8(cpu.lbu(o + OBJECT_ID)) == id && cpu.lw(o + OBJ_POS) != 0 {
				return o
			}
		}
	}
	return 0
}

// The left and right gains for a sound at world place w (CAM_TARGET's
// units); false when it is not in front of the view.
@(private = "file")
pan_gains :: proc(w, target: [3]f32) -> (g: [2]i32, ok: bool) {
	v := world_to_view(w)
	if v.z < 16 {
		return
	}
	pan := clamp(v.x / v.z / PAN_FULL, -1, 1)
	left := 1 - PAN_DEPTH * max(pan, 0)
	right := 1 - PAN_DEPTH * max(-pan, 0)
	d := w - target
	dist := math.sqrt(d.x * d.x + d.z * d.z)
	fade := 1 - (1 - FADE_FLOOR) * clamp((dist - FADE_NEAR) / (FADE_FAR - FADE_NEAR), 0, 1)
	return {i32(left * fade * UNITY), i32(right * fade * UNITY)}, true
}

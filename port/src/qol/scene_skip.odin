// Skipping story scenes (not a game feature).
//
// When an event (GAME_MODE 4) starts, a prompt in the corner says how to skip
// it, for a few seconds and again after any button press. Holding Start (Enter
// on the keyboard) for SKIP_HOLD fills its bar and skips the rest of the
// scene: the picture from that moment is held on screen with a notice,
// emulated time runs unpaced with the sound muted (host.skipping), and message
// pages turn by themselves (text.odin presses confirm on printing and page-end
// states only). The game itself runs every frame of the scene, as the
// cutscene skip of a PC port has to: the story's flags, items and moves all
// happen exactly as if it had been watched; nothing of it is seen.
//
// A choice (message box state 2) stops the hurry: the live picture and the
// sound come back and the player answers it; once it closes the skip goes on
// by itself. It ends when the event does, or when Start is pressed again.
// Start stays hidden from the game until released, so the press does not
// open the camp menu once control returns.
//
// The prompt and the notice are drawn in the host's menu picture (smooth
// text, menu_font.odin), which the Painel also uses; they hide while it is
// open.
package qol

import "core:time"

import "ps:core"
import cpu "ps:psx/cpu"
import host "ps:psx/host"

@(private = "file")
MODE_EVENT :: 4
@(private = "file")
BOX_STATE_CHOICE :: 2 // u8 box +0: a choice is open

// Real time Start must be held in a scene to start skipping.
@(private = "file")
SKIP_HOLD :: 600 * time.Millisecond

// Real time the corner prompt stays once it shows.
@(private = "file")
PROMPT_SHOW :: 4 * time.Second

// Real time a scene must have run before the prompt shows: short scenes and
// quick exchanges of lines never show it (holding Start still does).
@(private = "file")
LONG_SCENE :: 10 * time.Second

// Steps of the prompt's bar (the picture is redrawn only when it changes).
@(private = "file")
FILL_STEPS :: 24

// Message pages turn by themselves while a scene is skipped (text.odin).
@(private)
scene_skipping := false

@(private = "file")
Shown :: enum u8 {
	Nothing,
	Prompt,
	Skipping,
}

@(private = "file")
scene: struct {
	start_from: time.Tick, // when Start went down in a scene
	start_held: bool,
	prev:       u16,
	hide_start: bool, // Start stays from the game until released
	choosing:   bool, // the skip waits on a choice the player answers
	was_event:  bool,
	prompt_at:  time.Tick, // the prompt shows until PROMPT_SHOW after this
	event_from: time.Tick, // when the scene started
	prompted:   bool, // the prompt was shown in this scene
	shown:      Shown, // what the menu picture shows
	fill:       int, // the prompt's bar, 0..FILL_STEPS, as drawn
	keyboard:   bool, // the prompt names the keyboard's key, as drawn
	next_pad:   proc(held: u16) -> u16,
}

@(private)
scene_skip_init :: proc() -> bool {
	scene.next_pad = host.pad_hook
	host.pad_hook = scene_pad
	return true
}

@(private)
scene_skip_vblank :: proc() {
	held := host.pad_buttons()
	pressed := held &~ scene.prev
	scene.prev = held
	in_event := cpu.lhu(GAME_MODE) == MODE_EVENT
	start := held & host.PAD_START != 0
	box := cpu.lw(TEXT_BOX)
	choice := box != 0 && cpu.lbu(box) == BOX_STATE_CHOICE
	defer scene.was_event = in_event

	if host.menu_open {
		// The Painel owns the menu picture; draw again once it closes.
		if scene_skipping {
			scene_skip_stop()
		}
		scene.shown = .Nothing
		scene.start_held = false
		return
	}

	if scene_skipping {
		if !in_event || (pressed & host.PAD_START != 0 && !scene.hide_start) {
			scene_skip_stop()
			return
		}
		if choice != scene.choosing {
			scene.choosing = choice
			host.skipping = !choice
			show(choice ? .Nothing : .Skipping, 0)
		}
		if !choice {
			// The host counts the hold down each vblank.
			host.hold_picture = max(host.hold_picture, 1)
		}
		return
	}

	if !config.scene_skip || !in_event {
		scene.start_held = false
		show(.Nothing, 0)
		return
	}
	if !scene.was_event {
		scene.event_from = time.tick_now()
		scene.prompted = false
	}
	if !scene.prompted && time.tick_since(scene.event_from) >= LONG_SCENE {
		scene.prompted = true
		scene.prompt_at = time.tick_now()
	}
	if start && !scene.start_held {
		scene.start_from = time.tick_now()
	}
	scene.start_held = start && held & host.PAD_SELECT == 0
	held_for := scene.start_held ? time.tick_since(scene.start_from) : 0
	if held_for >= SKIP_HOLD {
		scene_skipping = true
		scene.hide_start = true
		scene.choosing = false
		host.skipping = true
		host.hold_picture = 1
		show(.Skipping, 0)
		return
	}
	visible := !choice && (scene.start_held || (scene.prompted && time.tick_since(scene.prompt_at) < PROMPT_SHOW))
	fill := int(f64(held_for) / f64(SKIP_HOLD) * FILL_STEPS)
	show(visible ? .Prompt : .Nothing, fill)
}

@(private = "file")
scene_skip_stop :: proc() {
	scene_skipping = false
	scene.start_held = false
	scene.choosing = false
	host.skipping = false
	host.hold_picture = 0
	show(.Nothing, 0)
}

// Draw what the menu picture should show, when it differs from what it does.
@(private = "file")
show :: proc(what: Shown, fill: int) {
	keyboard := core.input.device == .Keyboard
	if what == scene.shown && fill == scene.fill && keyboard == scene.keyboard {
		return
	}
	scene.shown = what
	scene.fill = fill
	scene.keyboard = keyboard
	host.menu_pixels = {}
	host.menu_align_right = what == .Prompt
	host.menu_offset = {}
	switch what {
	case .Nothing:
		host.menu_shown = false
	case .Prompt:
		text := keyboard ? tr("Segure Enter para pular a cena", "Hold Enter to skip the scene") : tr("Segure Start para pular a cena", "Hold Start to skip the scene")
		w := font_width(text) + 24
		x := host.WINDOW_W - 16 - w
		y := host.WINDOW_H - 16 - 26
		font_fill(x, y, w, 26, 0xc0101614)
		font_text(text, x + 12, y + 5, 0xffe4e8e6)
		font_fill(x + 12, y + 20, w - 24, 2, 0xff34403c)
		font_fill(x + 12, y + 20, (w - 24) * fill / FILL_STEPS, 2, 0xff5ac88a)
		host.menu_shown = true
	case .Skipping:
		text := tr("Pulando cena...", "Skipping scene...")
		w := font_width(text, .Title) + 32
		x := (host.WINDOW_W - w) / 2
		y := host.WINDOW_H / 2 - 16
		font_fill(x, y, w, 32, 0xd0101614)
		font_text(text, x + 16, y + 7, 0xffe4e8e6, .Title)
		host.menu_shown = true
	}
	host.menu_changed()
}

// host.pad_hook: Start is hidden from the game while it is held in a scene
// (so holding it to skip does nothing else) and after a skip until released.
@(private = "file")
scene_pad :: proc(held: u16) -> u16 {
	held := held
	if scene.hide_start {
		if held & host.PAD_START == 0 {
			scene.hide_start = false
		} else {
			held &~= host.PAD_START
		}
	}
	return scene.next_pad != nil ? scene.next_pad(held) : held
}

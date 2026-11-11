// Collecting the game's art for upscaling (not a game feature): with
// `[assets] dump`, every distinct texture rectangle the game draws is written
// as a PNG in the colours it is drawn with (render/sprite_dump.odin) under
// upscale/texturas/, in a folder per screen:
//
//   campo/mapa_XXXX   a field map (its id, docs/story-and-maps.md)
//   batalha           battles
//   menus             the camp and other menus
//   outros            title, logos, the world map and the rest
//
// Play through what you want collected; names say the texture page, CLUT and
// rectangle, so a replacement can find its way back. The files come from the
// player's own disc: they stay out of git.
package qol

import "core:fmt"

import cpu "ps:psx/cpu"
import render "ps:psx/render"

@(private = "file")
DUMP_DIR :: "upscale/texturas"

@(private = "file")
dumping := false
// The field folder's name, kept between frames (the dump reads it later).
@(private = "file")
field_dir: [32]u8

@(private)
assets_dump_vblank :: proc() {
	if config.assets_dump != dumping {
		dumping = config.assets_dump
		render.sprite_dump_dir_set(dumping ? DUMP_DIR : "")
	}
	render.sprite_dump_tick()
	if !dumping {
		return
	}
	mode := cpu.lhu(GAME_MODE)
	switch {
	case mode == 5:
		render.sprite_dump_subdir = "batalha"
	case mode == 3:
		render.sprite_dump_subdir = "menus"
	case cpu.lw(SLOT_ENGINE) == 0x0f:
		render.sprite_dump_subdir = fmt.bprintf(field_dir[:], "campo/mapa_%04x", cpu.lhu(MAP_ID))
	case:
		render.sprite_dump_subdir = "outros"
	}
}

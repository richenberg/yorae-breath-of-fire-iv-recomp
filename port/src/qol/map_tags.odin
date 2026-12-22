// Tags per map (assets/map_tags.tsv): what a map is like, so effects that
// only fit some places hold to them. God rays need an open sky ("sky"), the
// heat haze a desert ("desert"); a night map ("night") is graded cool,
// lit by the moon, its fires stronger; a cave dim and dusty with deep AO, an
// interior lamp-lit (map_night_apply). A map not listed has no tags: the effect
// stays off there. BOF4_MAP_TAGS prints each map's id as it loads, to fill
// the table while playing.
//
// Line: map id in hex, then tags separated by commas, then (optional) a
// comment. "# ..." lines are skipped.
package qol

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:math"
import cpu "ps:psx/cpu"
import render "ps:psx/render"

Map_Tag :: enum u8 {
	Sky,      // open sky above: god rays (later: cloud shadows)
	Desert,   // hot and dry: heat haze
	Cave,     // underground
	Interior, // a room, no sky
	Night,    // after dark
	Forest,   // trees all round: falling leaves, canopy shadows
	Lava,     // molten rock: it glows and lights the place
	Cave_Rays, // a cave with openings above: a few shafts of daylight fall in
	Water,    // a lake, river or sea in view: the scene mirrored in it
}

Map_Tags :: bit_set[Map_Tag]

@(private = "file")
mt: struct {
	maps:  map[u16]Map_Tags,
	now:   Map_Tags, // the loaded map's
	last:  u16,
	print: bool,
}

@(private)
map_tags_init :: proc() -> bool {
	mt.print = os.get_env("BOF4_MAP_TAGS", context.temp_allocator) != ""
	render.torch_debug = os.get_env("BOF4_TORCH_DEBUG", context.temp_allocator) != ""
	render.sun_occl_debug = os.get_env("BOF4_SUN_OCCL_DEBUG", context.temp_allocator) != ""
	render.water_debug = os.get_env("BOF4_WATER_DEBUG", context.temp_allocator) != ""
	water_textures_load()
	mt.last = 0xffff
	// Sunbeams need the sun: none on a night map.
	// In a cave with openings (cave_rays), a few shafts of daylight.
	render.god_rays_hook = proc() -> bool {return (.Sky in mt.now || .Cave_Rays in mt.now) && .Night not_in mt.now}
	render.cave_rays_hook = proc() -> bool {return .Cave_Rays in mt.now && .Night not_in mt.now}
	render.heat_haze_hook = proc() -> bool {return .Desert in mt.now}
	render.lava_hook = proc() -> bool {return .Lava in mt.now}
	render.lantern_hook = cave_lantern
	// Leaves fall in any forest; the crowns' shadows need the sun.
	render.forest_hook = proc() -> (leaves, canopy: bool, ground: [3]f32) {return .Forest in mt.now, .Forest in mt.now && .Night not_in mt.now, lantern_place()}
	render.water_hook = proc() -> (ok: bool, ground: [3]f32) {return .Water in mt.now, lantern_place()}
	render.cloud_shadows_hook = proc() -> bool {return .Sky in mt.now && .Night not_in mt.now}
	// BOF4_MAP_TAGS_FILE: another table (tests).
	path := os.get_env("BOF4_MAP_TAGS_FILE", context.temp_allocator)
	if path == "" {
		path = asset_path("map_tags.tsv")
	}
	data, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil {
		fmt.eprintln("map_tags: no assets/map_tags.tsv")
		return true
	}
	for line in strings.split_lines(string(data), context.temp_allocator) {
		if line == "" || line[0] == '#' {
			continue
		}
		f := strings.split(line, "\t", context.temp_allocator)
		if len(f) < 2 {
			continue
		}
		id, ok := strconv.parse_uint(strings.trim_space(f[0]), 16)
		if !ok {
			fmt.eprintln("map_tags: bad map id", f[0])
			continue
		}
		tags: Map_Tags
		for t in strings.split(f[1], ",", context.temp_allocator) {
			switch strings.to_lower(strings.trim_space(t), context.temp_allocator) {
			case "sky":      tags += {.Sky}
			case "desert":   tags += {.Desert}
			case "cave":     tags += {.Cave}
			case "interior": tags += {.Interior}
			case "night":    tags += {.Night}
			case "forest":   tags += {.Forest}
			case "lava":     tags += {.Lava}
			case "cave_rays": tags += {.Cave_Rays}
			case "water":    tags += {.Water}
			case "":
			case:            fmt.eprintln("map_tags: unknown tag", t, "on", f[0])
			}
		}
		mt.maps[u16(id)] = tags
	}
	return true
}

// Whether the map loaded has tag t.
map_has :: proc(t: Map_Tag) -> bool {
	return t in mt.now
}

// Once a vblank: the loaded map's tags.
@(private)
map_tags_vblank :: proc() {
	id := u16(cpu.lhu(MAP_ID))
	if id == mt.last {
		return
	}
	mt.last = id
	LIT :: Map_Tags{.Night, .Cave, .Interior}
	before := mt.now & LIT
	mt.now = mt.maps[id] or_else {}
	if before != mt.now & LIT {
		picture_effects_apply()
	}
	if mt.print {
		fmt.eprintfln("map_tags: map %04x %v", id, mt.now)
	}
}

// A night map's light (over picture_effects_apply's): the moon for the sun,
// the scene light and the rim weaker (moonlight is faint), the game's fires
// and lamps stronger, so they light the place. A cave: dim, the rim faint,
// the torches strong, the contact shadows (AO) deeper, more dust in the air.
// An interior: a little dimmer, its lamps stronger, AO deeper, dust in the
// light. Neither changes the colours (no grade: only night has one). Off any option left at 0.
@(private = "file")
Place_Light :: struct {
	scene, rim, points, motes, ao: f32,
}

@(private = "file")
NIGHT_LIGHT :: Place_Light{0.7, 0.6, 1.6, 1, 1}
@(private = "file")
CAVE_LIGHT :: Place_Light{0.95, 0.7, 1.5, 1.6, 1.6}
@(private = "file")
INTERIOR_LIGHT :: Place_Light{0.95, 0.85, 1.25, 1.3, 1.4}

@(private)
map_night_apply :: proc() {
	night := .Night in mt.now
	sun_set(night)
	l: Place_Light
	switch {
	case night:                l = NIGHT_LIGHT
	case .Cave in mt.now:      l = CAVE_LIGHT
	case .Interior in mt.now:  l = INTERIOR_LIGHT
	case:                      return
	}
	render.scene_light *= l.scene
	render.sprite_rim *= l.rim
	render.point_lights = min(render.point_lights * l.points, 1)
	render.dust_motes = min(i32(f32(render.dust_motes) * l.motes), 256)
	render.contact_shadows = min(i32(f32(render.contact_shadows) * l.ao), 256)
}

// Where the lamp is: on the party's first member (the leader's field
// object, 16.16 a cell, so >> 8 in CAM_TARGET's 256 a cell), which holds
// under the game's fixed cameras too; CAM_TARGET when that object is empty.
// BOF4_LAMP_DEBUG prints both once a second.
@(private = "file")
LAMP_POS :: 0xc // the object's s32 x, y, z

@(private = "file")
lantern_place :: proc() -> [3]f32 {
	target := [3]f32{f32(i16(cpu.lhu(CAM_TARGET))), f32(i16(cpu.lhu(CAM_TARGET + 2))), f32(i16(cpu.lhu(CAM_TARGET + 4)))}
	obj := [3]f32{
		f32(i32(cpu.lw(PARTY_OBJ + LAMP_POS)) >> 8),
		f32(i32(cpu.lw(PARTY_OBJ + LAMP_POS + 4)) >> 8),
		f32(i32(cpu.lw(PARTY_OBJ + LAMP_POS + 8)) >> 8),
	}
	@(static) debug := -1
	if debug < 0 {
		debug = os.get_env("BOF4_LAMP_DEBUG", context.temp_allocator) != "" ? 1 : 0
		render.world_debug = debug == 1
	}
	if debug == 1 && cpu.vblanks() % 60 == 0 {
		fmt.eprintfln("lamp: target %v leader %v", target, obj)
	}
	if obj == {} {
		return target
	}
	return obj
}

// A cave's lantern (render.lantern_hook): the leader carries a lamp, so the
// cave is dark but round them. At the camera's target (the leader), its
// flame flickering faintly (three sines at unrelated rates on game time;
// less with reduce_flashes).
@(private = "file")
cave_lantern :: proc() -> (at: [3]f32, k: f32, ok: bool) {
	if .Cave not_in mt.now || .Night in mt.now || .Lava in mt.now {
		return
	}
	at = lantern_place()
	t := f32(cpu.vblanks() % 600000) / 60 * math.TAU
	fl := 0.5 * math.sin(2.9 * t) + 0.3 * math.sin(4.7 * t + 1.3) + 0.2 * math.sin(7.9 * t + 2.1)
	k = 1 + fl * (render.reduce_flashes ? 0.01 : 0.04)
	v := world_to_view(at)
	render.lamp_view = {v.x, v.y, v.z, min(k, 1)}
	return at, min(k, 1), true
}

// The water textures' table (assets/water_textures.tsv): a texture's key
// (render.water_key, hex, as BOF4_WATER_DEBUG prints it) and yes or no,
// over the colour's guess (a blue roof that is no water, a water it
// misses).
@(private = "file")
water_textures_load :: proc() {
	data, err := os.read_entire_file(asset_path("water_textures.tsv"), context.temp_allocator)
	if err != nil {
		return
	}
	for line in strings.split_lines(string(data), context.temp_allocator) {
		if line == "" || line[0] == '#' {
			continue
		}
		f := strings.split(line, "	", context.temp_allocator)
		if len(f) < 2 {
			continue
		}
		key, ok := strconv.parse_u64(strings.trim_space(f[0]), 16)
		if !ok {
			fmt.eprintln("water_textures: bad key", f[0])
			continue
		}
		render.water_override[key] = strings.trim_space(f[1]) == "yes"
	}
}

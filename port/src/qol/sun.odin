// The scene light's sun fixed in the world (render light.odin): the renderer
// lights in view space, so it asks here for the view's rotation and turns
// the world sun into the view each time it draws. The lit sides of the
// scenery, the sprites' rim and the characters' shadows then stay on the
// same side of the world while the camera turns.
//
// The view is CAM_MATRIX, which VIEW_BUILD fills for the field and for
// battle alike (the battle's frame loads it into the GTE from there, as the
// field's does), and which a smooth-motion pass rebuilds from its blended
// camera. The drawing reaches the renderer while that frame's view is still
// in RAM. Where nothing built a view (title, menus: all zero) the renderer
// keeps its fixed view-space light.
package qol

import "core:math"
import cpu "ps:psx/cpu"
import render "ps:psx/render"

// The sun's height above the horizon and its bearing in the world's ground
// plane (degrees; from world x toward world z). World y is up. Chosen so
// that from the field's usual camera (map 080c's opening view) the light
// stays near the old view-space one, from the upper left and a little from
// the viewer's side, with the shadows falling to the right and a little up
// the screen.
@(private = "file")
SUN_ELEVATION :: 55
@(private = "file")
SUN_AZIMUTH :: -100

@(private)
sun_init :: proc() {
	e, a := f32(SUN_ELEVATION) * math.RAD_PER_DEG, f32(SUN_AZIMUTH) * math.RAD_PER_DEG
	render.sun_world = {math.cos(e) * math.cos(a), math.sin(e), math.cos(e) * math.sin(a)}
	render.world_up = {0, 1, 0}
	render.light_view_hook = sun_view
}

// The view's rotation (world to view, by rows), 4.12 as the game keeps it.
@(private = "file")
sun_view :: proc() -> (m: [3][3]f32, ok: bool) {
	for i in 0 ..< 3 {
		for j in 0 ..< 3 {
			m[i][j] = f32(i16(cpu.lhu(CAM_MATRIX + u32(2 * (3 * i + j))))) / 4096
		}
	}
	return m, true
}

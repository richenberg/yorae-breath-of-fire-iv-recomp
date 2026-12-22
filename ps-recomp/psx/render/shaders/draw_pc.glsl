// The push constants of draw.vert and draw.frag (vk_target.odin's
// Vk_Draw_Push): the queue, VRAM, the target's ghost layer (rgb, alpha and
// z's bits) and depth buffer, a row of the target's pixels each as the
// software target keeps them, and the uniforms. READ is readonly in the
// vertex shader, which only reads.
layout(buffer_reference, std430, buffer_reference_align = 16) readonly buffer Prims { Prim v[]; };
layout(buffer_reference, std430, buffer_reference_align = 16) readonly buffer Ports { Port v[]; };
layout(buffer_reference, std430, buffer_reference_align = 4) readonly buffer Order { int v[]; };
layout(buffer_reference, std430, buffer_reference_align = 4) readonly buffer Vram { uint v[]; };
// A plane of the target; the ghost layer's alpha has four pixels a word.
layout(buffer_reference, std430, buffer_reference_align = 4) READ coherent buffer Plane { uint v[]; };
// vk_target_submit's uniforms; k is the target's scale (1, 2, 4, 6 or 8),
// w its width.
layout(buffer_reference, std430, buffer_reference_align = 16) readonly buffer Uni {
	vec4 see[6];
	vec4 fog0;
	uint fog_c;
	int k;
	vec2 size;
	int w;
	// The pixel-art scaler (post.odin pixel_art): 0 off, 1 2D, 2 all.
	int pixel_art;
	// light.odin: scene light and sprite rim strengths (0 off), and the
	// direction toward the light in view space.
	float light;
	float rim;
	float light_x, light_y, light_z;
	// light.odin's point lights (pl_n of them, 0 off): strength, the
	// projection, view position and radius, colour times intensity.
	int pl_n;
	float pl_k, pl_h, pl_ofx, pl_ofy, pl_wide;
	// Contact shadows: the walk key their depths go in the depth buffer
	// under (0 none; vk_target.odin ao_key).
	uint ao_key;
	// The lava's glow (light.odin lava_glow, 0 off).
	float lava;
	// Sprite relief (light.odin sprite_relief, 0 off).
	float relief;
	vec4 pl_pos[8];
	vec4 pl_col[8];
	// Each light's place on screen (PS1 pixels from the drawing offset)
	// and radius there.
	vec4 pl_scr[8];
	// The cave lantern on screen, its reach there, strength (w 0 none).
	vec4 lamp_scr;
	// Sun blocked (light.odin sun_occlusion): x strength (0 off), y the
	// projection's distance, zw its centre; occ_wide.x the widescreen factor.
	vec4 occ;
	vec4 occ_wide;
};
layout(push_constant) uniform Push {
	Prims prims;
	Ports ports;
	Order order;
	Vram vram;
	Plane ghost_rgb;
	Plane ghost_a;
	Plane ghost_z;
	Plane z;
	Uni u;
	// Texture packs (pack.odin): upscaled textures in full colour.
	Vram pack;
	// 1 while a level lays down its depths (vk_target_submit).
	int zpass;
#ifdef INTERLOCK
	// 1 when the level writes walk and door (its depth_on).
	int tags;
#endif
} pc;

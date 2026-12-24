// The push constants of frame.comp and bloom.comp (vk_target.odin's
// Vk_Frame_Push): the target's picture (rgb, a row of t.w pixels each, as
// the software target keeps it), a blur stage's source and destination,
// the glow and the depth of field's blur, the converted pixels, the
// conversion's lit flag and the uniforms; all but rgb and the uniforms are
// rows of their area's width.
layout(buffer_reference, std430, buffer_reference_align = 4) buffer Buf { uint v[]; };
// vk_frame's uniforms: the area (target pixels, wrapping), the target's
// size and scale, the effects (post_pixel) and the grade's columns 0..2,
// then its offset.
layout(buffer_reference, std430, buffer_reference_align = 16) readonly buffer Uni {
	ivec4 area;
	ivec4 size_k;
	ivec4 fx;
	ivec4 dof;
	ivec4 vig;
	ivec4 grade[4];
	// The picture effects (post.odin Post): tilt, glow, motes, time in
	// 60ths; scanlines, mask, anti-aliasing.
	ivec4 hd;
	ivec4 crt;
	// God rays' strength and origin (area pixels, may lie off the area),
	// the heat haze's strength (post.odin Post.rays, rays_at, haze).
	ivec4 rays;
	// The sky rays' strength and slope (post.odin Post.sky, sky_slope).
	ivec4 sky;
	// The sky's beams: foot x, y and a point up toward the sun, 16ths of a
	// PS1 pixel from the view's centre; half widths (0 none), 4 a vector.
	ivec4 beams[8];
	ivec4 beam_w[2];
	// Cloud shadows' strength (x, 256ths) and the map from the screen (PS1
	// pixels from the view's centre, 1) to the ground's world x, z.
	ivec4 clouds;
	vec4 ground[3];
	// World per pixel: (sx * z, sy * z, z, 1) to world x, y, z by rows;
	// the lantern's world place, w 1 when the world map holds.
	vec4 world[3];
	vec4 lamp;
	// The see-through focus (PS1 pixels from the view's centre), its
	// hole's radius in pixels (0 none) and its view depth.
	vec4 focus;
	// Forests: the crowns' shadows (x) and falling leaves (y); water
	// reflections (z), 256ths.
	ivec4 forest;
	// Scenery shadows (light.odin scenery_shadows): x the strength (0
	// off), y the projection's distance on the area's own scale, zw its
	// centre there (PS1 pixels of a 240-high picture, from the area's
	// centre).
	vec4 scen;
	// The direction toward the sun in view space (xyz) and the widescreen
	// factor (w).
	vec4 sun_dir;
};
layout(push_constant) uniform Push {
	Buf rgb;
	Buf src;
	Buf dst;
	Buf glow;
	Buf blur;
	Buf px;
	Buf bright;
	Uni u;
	// The depth buffer: contact shadows' depths under walk key size_k.w
	// (vk_target.odin ao_key; quarter view units).
	Buf z;
	// bloom.comp's stage, and whether it averages every pixel.
	int stage;
	int every;
} pc;

ivec3 lanes(uint c) {
	return ivec3(c >> 16 & 255u, c >> 8 & 255u, c & 255u);
}

uint pack(ivec3 v) {
	return uint(v.x) << 16 | uint(v.y) << 8 | uint(v.z);
}

// The target's pixel at p (wrapping; floored, as p may be negative).
uint rgb_at(ivec2 p) {
	ivec2 s = pc.u.size_k.xy;
	p -= s * ivec2(floor(vec2(p) / vec2(s)));
	p = clamp(p, ivec2(0), s - 1);
	return pc.rgb.v[p.y * s.x + p.x];
}

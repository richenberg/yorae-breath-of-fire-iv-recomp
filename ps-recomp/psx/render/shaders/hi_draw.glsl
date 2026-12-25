const int F_RECT = 1 << 0, F_TEXTURED = 1 << 1, F_RAW = 1 << 2, F_SEMI = 1 << 3,
	F_GOURAUD = 1 << 4, F_RIM = 1 << 5, F_DEPTH = 1 << 6, F_PERSP = 1 << 7,
	F_FLAT = 1 << 8, F_SPRITE = 1 << 9, F_SET_MASK = 1 << 10, F_CHECK_MASK = 1 << 11,
	F_SEE_ACTIVE = 1 << 12, F_SEE_DIRECT = 1 << 13, F_READ_OK = 1 << 14,
	F_FLIP_X = 1 << 15, F_FLIP_Y = 1 << 16, F_GHOST_ACC = 1 << 18, F_SMOOTH = 1 << 22,
	F_GLOW = 1 << 23, F_SMOOTH_ALL = 1 << 24, F_FOG = 1 << 25, F_Z_TEST = 1 << 26,
	F_Z_WRITE = 1 << 27, F_Z_PLANE = 1 << 28, F_Z_EXACT = 1 << 29, F_Z_DECAL = 1 << 30;
// depth_buffer.odin's Z_BIAS, Z_BIAS_SPRITE, Z_BIAS_SHIFT, Z_LIFT.
const uint Z_BIAS = 8u, Z_BIAS_SPRITE = 192u, Z_BIAS_SHIFT = 7u;
const float Z_LIFT = 4.0;
// gpu.odin's GLOW_FLOOR.
const int GLOW_FLOOR = 48;

// View depth z as a depth step (z_step).
uint z_step(float z) {
	precise float q = clamp(z * 4.0 + 0.5, 1.0, 65535.0);
	return uint(q);
}
// A depth step with a water face's mark in its lowest bit (water.odin; the
// primitive's m.x bit 4), for frame.comp's reflections.
uint z_step_w(float z, int mx) {
	return z_step(z) & ~1u | uint(mx >> 4 & 1);
}


int64_t edge(ivec2 a, ivec2 b, int64_t px, int64_t py) {
	return int64_t(b.x - a.x) * (py - int64_t(a.y)) - int64_t(b.y - a.y) * (px - int64_t(a.x));
}

// floor((w0 a0 + w1 a1 + w2 a2 + area / 2) / area), as attr_start.
int attr(int64_t w0, int64_t w1, int64_t w2, int a0, int a1, int a2, int64_t area) {
	int64_t n = w0 * int64_t(a0) + w1 * int64_t(a1) + w2 * int64_t(a2) + (area >> 1);
	int64_t q = int64_t(floor(double(n) / double(area)));
	int64_t r = n - q * area;
	if (r < 0) {
		q -= 1;
	} else if (r >= area) {
		q += 1;
	}
	return int(q);
}

// attr split for smoothing (smooth_split): the texel at or before the
// exact value, the one after, within lo ..= hi, and the place between them
// in 256ths.
ivec3 attr_split(int64_t w0, int64_t w1, int64_t w2, int a0, int a1, int a2, int64_t area, int lo, int hi) {
	int64_t n = w0 * int64_t(a0) + w1 * int64_t(a1) + w2 * int64_t(a2) + (area >> 1);
	int64_t q = int64_t(floor(double(n) / double(area)));
	int64_t r = n - q * area;
	if (r < 0) {
		q -= 1;
		r += area;
	} else if (r >= area) {
		q += 1;
		r -= area;
	}
	int64_t h = 2l * r - area;
	if (h < 0) {
		q -= 1;
		h += 2l * area;
	}
	int64_t fn = h * 128l;
	int64_t f = int64_t(floor(double(fn) / double(area)));
	int64_t fr = fn - f * area;
	if (fr < 0) {
		f -= 1;
	} else if (fr >= area) {
		f += 1;
	}
	return ivec3(clamp(int(q), lo, hi), clamp(int(q) + 1, lo, hi), int(f));
}

// persp_coord: n / d in 256ths, rounded down (gpu.odin).
int persp_coord(int64_t n, int64_t d) {
	if (d <= 0l) {
		return 0;
	}
	n *= 256l;
	if (n >= (d << 17)) {
		return 1 << 17;
	}
	if (n < -(d << 16)) {
		return -(1 << 16);
	}
	int64_t q = int64_t(floor(double(n) / double(d)));
	int64_t r = n - q * d;
	if (r < 0l) {
		q -= 1l;
	} else if (r >= d) {
		q += 1l;
	}
	return int(q);
}

// smooth_split_p: a coordinate t in 256ths split for smoothing.
ivec3 split_p(int t, int lo, int hi) {
	int q = t >> 8;
	return ivec3(clamp(q, lo, hi), clamp(q + 1, lo, hi), t & 255);
}

float smooth_step(float lo, float hi, float v) {
	precise float t = clamp((v - lo) / (hi - lo), 0.0, 1.0);
	precise float s = t * t * (3.0 - 2.0 * t);
	return s;
}

float see_cover_alpha(float x, float y, float z, float weight, bool sprite) {
	precise float near = smooth_step(see3.x, see3.y, z);
	if (weight <= 0.0 || near <= 0.0) {
		return near;
	}
	// As unproject (depth.odin): the GTE's divide stops at 0x1ffff.
	precise float k = max(z, see0.x * (65536.0 / 131071.0)) / see0.x;
	precise vec3 p = vec3((x - see0.y) * k, (y - see0.z) * k, z);
	precise float t = (p.x * see1.x + p.y * see1.y + p.z * see1.z) / see0.w;
	if (t >= see1.w) {
		return near;
	}
	t = max(t, 0.0);
	precise vec3 q = p - see1.xyz * t;
	precise float d = sqrt(q.x * q.x + q.y * q.y + q.z * q.z);
	precise float r = max(t, see4.z);
	precise float below = -(q.x * see2.x + q.y * see2.y + q.z * see2.z) - see2.w * r;
	precise float inside = weight * (1.0 - smooth_step(see3.z * r, see3.w * r, d)) * (1.0 - smooth_step(see4.x * r, see4.y * r, below));
	vec2 g = sprite ? see5.zw : see5.xy;
	precise float ghost = g.x + (g.y - g.x) * t / see1.w;
	precise float a = min(near, 1.0 - inside * (1.0 - ghost));
	return a;
}

float see_alpha(float x, float y, float z, vec4 e, bool sprite) {
	precise float a = see_cover_alpha(x, y, z, e.x, sprite) * (1.0 - e.z);
	return a;
}

vec2 port_corner(int pi, int i) {
	vec4 c = ports[pi].corner[i >> 1];
	return (i & 1) != 0 ? c.zw : c.xy;
}

bool portal_lets(int pi, vec2 at) {
	int n = int(ports[pi].info.x);
	float turn = ports[pi].info.y;
	bool holds = n >= 3;
	for (int i = 0; i < n && holds; i++) {
		vec2 a = port_corner(pi, i);
		vec2 b = port_corner(pi, (i + 1) % n);
		precise float c = ((b.x - a.x) * (at.y - a.y) - (b.y - a.y) * (at.x - a.x)) * turn;
		if (c < 0.0) {
			holds = false;
		}
	}
	return holds == (ports[pi].info.z != 0.0);
}

// An 8-bit color channel, kept at 8 bits (to8).
uint to8(int c) {
	return uint(clamp(c, 0, 255));
}

uint blend(int abr, uint back, uint front) {
	ivec3 b = ivec3(back & 255u, (back >> 8) & 255u, (back >> 16) & 255u);
	ivec3 f = ivec3(front & 255u, (front >> 8) & 255u, (front >> 16) & 255u);
	ivec3 o;
	if (abr == 0) {
		o = (b + f) >> 1;
	} else if (abr == 1) {
		o = b + f;
	} else if (abr == 2) {
		o = b - f;
	} else {
		o = b + (f >> 2);
	}
	o = clamp(o, 0, 255);
	return uint(o.r) | uint(o.g) << 8 | uint(o.b) << 16 | (front & HI_MASK);
}

// A texture pack's entry (pack.odin) for texel u, v of P's page at 16ths
// fu, fv within it: ARGB, alpha 0 a hole. False when no image covers it.
bool pack_find(Prim P, int u, int v, int fu, int fv, out uint e) {
	e = 0u;
	if (pc.pack.v[0] == 0u) {
		return false;
	}
	// The texture window (E2), as texel() applies it: a frame tiled from a
	// few texels takes those texels' picture, not the page past them.
	uint tw = uint(P.m.y);
	uint mx = tw & 31u, my = (tw >> 5) & 31u, ox = (tw >> 10) & 31u, oy = (tw >> 15) & 31u;
	u = int((uint(u) & 0xffu & ~(mx * 8u)) | ((ox & mx) * 8u));
	v = int((uint(v) & 0xffu & ~(my * 8u)) | ((oy & my) * 8u));
	int tp = P.m.x & 3;
	int hx = (P.t.x + (tp == 0 ? u >> 2 : tp == 1 ? u >> 1 : u)) & 1023;
	int hy = (P.t.y + v) & 511;
	uint list = pc.pack.v[1 + (hy >> 4) * 64 + (hx >> 4)];
	if (list == 0u) {
		return false;
	}
	uint n = min(pc.pack.v[list], 32u);
	for (uint i = 0u; i < n; i++) {
		uint r = pc.pack.v[list + 1u + i];
		if (pc.pack.v[r + 6u] == 0u || pc.pack.v[r] != uint(P.t.x | P.t.y << 16) || pc.pack.v[r + 1u] != uint(tp) ||
			(tp < 2 && pc.pack.v[r + 2u] != uint(P.t.z | P.t.w << 16))) {
			continue;
		}
		uint rect = pc.pack.v[r + 3u];
		int du = u - int(rect & 255u), dv = v - int(rect >> 8 & 255u);
		int w = int(rect >> 16 & 255u) + 1, h = int(rect >> 24) + 1;
		// A polygon's last texel past the bounds its vertices give (the dump's
		// rectangle) takes the image's edge.
		if (du < 0 || dv < 0 || du > w || dv > h) {
			continue;
		}
		int s = int(pc.pack.v[r + 5u]);
		int mu = min((du << s) + (fu >> (4 - s)), (w << s) - 1), mv = min((dv << s) + (fv >> (4 - s)), (h << s) - 1);
		e = pc.pack.v[pc.pack.v[r + 4u] + uint(mv * (w << s) + mu)];
		// The picture kept at the tone of the art it replaces (pack.odin
		// pack_tone): each channel scaled, 128 being 1x, 0 the word for none.
		uint tone = pc.pack.v[r + 7u];
		if (tone != 0u) {
			uvec3 c = uvec3(e >> 16 & 255u, e >> 8 & 255u, e & 255u);
			uvec3 g = uvec3(tone & 255u, tone >> 8 & 255u, tone >> 16 & 255u);
			c = min(c * g >> 7, uvec3(255u));
			e = e & 0xff000000u | c.r << 16 | c.g << 8 | c.b;
		}
		return true;
	}
	return false;
}

uint texel(Prim P, int u_in, int v_in) {
	uint tw = uint(P.m.y);
	uint mx = tw & 31u, my = (tw >> 5) & 31u, ox = (tw >> 10) & 31u, oy = (tw >> 15) & 31u;
	uint u = (uint(u_in) & 0xffu & ~(mx * 8u)) | ((ox & mx) * 8u);
	uint v = (uint(v_in) & 0xffu & ~(my * 8u)) | ((oy & my) * 8u);
	int tp = P.m.x & 3;
	if (tp == 0) {
		uint w = vfetch(P.t.x + int(u >> 2), P.t.y + int(v));
		int idx = int((w >> ((u & 3u) * 4u)) & 0xfu);
		return vfetch(P.t.z + idx, P.t.w);
	}
	if (tp == 1) {
		uint w = vfetch(P.t.x + int(u >> 1), P.t.y + int(v));
		int idx = int((w >> ((u & 1u) * 8u)) & 0xffu);
		return vfetch(P.t.z + idx, P.t.w);
	}
	return vfetch(P.t.x + int(u), P.t.y + int(v));
}

// The four texels s (u0, u1, v0, v1) names mixed by weights f, as a hi-res
// pixel (smooth_texel).
uint smooth_texel(Prim P, ivec4 s, ivec2 f, uint near) {
	uint q[4] = uint[4](texel(P, s.x, s.z), texel(P, s.y, s.z), texel(P, s.x, s.w), texel(P, s.y, s.w));
	uint o = (near & 0x8000u) << 16;
	for (int i = 0; i < 3; i++) {
		int c[4];
		for (int j = 0; j < 4; j++) {
			uint t = q[j] == 0u ? near : q[j];
			c[j] = int((t >> (5 * i)) & 31u) << 3;
		}
		int top = c[0] * (256 - f.x) + c[1] * f.x;
		int bottom = c[2] * (256 - f.x) + c[3] * f.x;
		o |= uint((top * (256 - f.y) + bottom * f.y + 32768) >> 16) << (16 - 8 * i);
	}
	return o;
}

// Sun blocked (light.odin sun_occlusion): from the view point at screen
// place sp (PS1 pixels from the drawing offset) and depth z, a march toward
// the sun in view space, each step projected back to the screen and tested
// against the depth buffer (this scene walk's depths, ao_key, and the walks
// before it that z_walk_window counts in the key's low bits: what is drawn
// later this frame was there two frames before, the last ones drawn at this
// drawing offset).
// 0 open .. 1 blocked: the nearer the blocker, the fuller; steps blocked
// in a row count, so one stray pixel does not.
// The march itself, with the projection and the strength handed in. The
// scenery's own shadow on the ground is the same walk, but it cannot be
// run from here: the floor is drawn before the post standing on it, so at
// the floor's pixel the post's depth is not in the buffer yet. It is run
// in the frame pass instead, over the finished depths (frame.comp
// scen_shade).
float occ_march(vec2 sp, float z, vec2 off, vec4 oc, float wide, uint okey) {
	if (oc.x <= 0.0 || okey == 0u || z <= 0.0) {
		return 0.0;
	}
	float h = oc.y;
	vec3 p = vec3((sp.x - oc.z) * z / (h * wide), (sp.y - oc.w) * z / h, z);
	vec3 L = normalize(vec3(pc.u.light_x, pc.u.light_y, pc.u.light_z));
	const int STEPS = 10;
	const float STEP = 110.0, START = 70.0, BIAS = 48.0, THICK = 900.0;
	uint key = okey >> 16;
	// How far back this march may read (depth_buffer.odin z_walk_window):
	// to the start of the frame two before, the last one drawn here.
	uint span = okey & 0xffffu;
	float hit = 0.0;
	int run = 0;
	for (int i = 0; i < STEPS; i++) {
		vec3 q = p + L * (START + STEP * float(i));
		if (q.z < 32.0) {
			break;
		}
		vec2 s = vec2(q.x * h * wide / q.z + oc.z, q.y * h / q.z + oc.w);
		ivec2 px = ivec2((s + off) * float(pc.u.k));
		if (px.x < 0 || px.y < 0 || px.x >= int(pc.u.size.x) || px.y >= int(pc.u.size.y)) {
			break;
		}
		uint w = z_at(px);
		uint wk = w >> 16;
		if (wk < key || wk > key + span) {
			run = 0;
			continue;
		}
		float d = float(w & 0xffffu) / 4.0;
		if (d < q.z - BIAS && d > q.z - THICK) {
			run++;
			if (run >= 2) {
				hit = max(hit, 1.0 - float(i) / float(STEPS) * 0.4);
			}
		} else {
			run = 0;
		}
	}
	return hit * min(oc.x, 1.0);
}

// The sun blocked over a sprite pixel.
float sun_occ(vec2 sp, float z, vec2 off) {
	return occ_march(sp, z, off, pc.u.occ, pc.u.occ_wide.x,
	                 floatBitsToUint(pc.u.occ_wide.z));
}


// A point light blocked (scenery between a face and a torch): from view
// point p a march toward the light at view place L, each step back on the
// screen and tested against the depth buffer as sun_occ does (same walk
// keys; occ_wide.w, set with the torch shadows on). 0 open .. 1 blocked.
const float PL_SHADE = 0.7;
float pl_occ(vec3 p, vec3 L, vec2 off) {
	uint okey = floatBitsToUint(pc.u.occ_wide.w);
	if (okey == 0u || p.z <= 0.0 || L.z <= 0.0) {
		return 0.0;
	}
	const int STEPS = 8;
	const float BIAS = 48.0, THICK = 600.0;
	uint key = okey >> 16;
	// How far back this march may read (depth_buffer.odin z_walk_window):
	// to the start of the frame two before, the last one drawn here.
	uint span = okey & 0xffffu;
	int run = 0;
	for (int i = 1; i < STEPS; i++) {
		vec3 q = mix(p, L, float(i) / float(STEPS));
		if (q.z < 32.0) {
			break;
		}
		vec2 s = vec2(q.x * pc.u.pl_wide * pc.u.pl_h / q.z + pc.u.pl_ofx, q.y * pc.u.pl_h / q.z + pc.u.pl_ofy);
		ivec2 px = ivec2((s + off) * float(pc.u.k));
		if (px.x < 0 || px.y < 0 || px.x >= int(pc.u.size.x) || px.y >= int(pc.u.size.y)) {
			break;
		}
		uint w = z_at(px);
		uint wk = w >> 16;
		if (wk < key || wk > key + span) {
			run = 0;
			continue;
		}
		float d = float(w & 0xffffu) / 4.0;
		if (d < q.z - BIAS && d > q.z - THICK) {
			if (++run >= 2) {
				return 1.0;
			}
		} else {
			run = 0;
		}
	}
	return 0.0;
}

void main() {
	Prim P = prims[pid];
	int fl = P.h.x;
	if (zpass != 0 && (fl & F_Z_WRITE) == 0) {
		discard;
	}
	ivec2 xy = ivec2(gl_FragCoord.xy);
	int x = xy.x, y = xy.y;
	int r, g, b, u = 0, v = 0;
	float z = 0.0;
	bool soft = false;
	ivec4 su;
	ivec2 sf;
	ivec2 sp = ivec2(0);
	// The pixel's place within its texel in 16ths (pack_find).
	int fu = 8, fv = 8;
	// A replaced region's coverage of this pixel (replace.odin); 1 if none.
	float rep_cov = 1.0;
	// A replaced word's pixel: its new letter (the game's colour, never a
	// texture pack's), or none (a cleaned picture in the pack shows there,
	// else nothing).
	bool rep_glyph = false, rep_none = false;
	// Blend over the region's back texel (rep_back) rather than the picture.
	bool rep_on_back = false;
	ivec2 rep_back = ivec2(0);
	// A rimmed sprite (F_RIM): its texels' bounds and the texel step toward
	// the light (light.odin).
	ivec4 rim_lo = ivec4(0);
	ivec2 rim_d = ivec2(0);
	// The texel step for a screen step right and down (sprite relief).
	ivec2 tex_s = ivec2(1);
	if ((fl & F_RECT) == 0) {
		// A pixel is st sixteenths of a PS1 pixel with the corners taken f
		// times finer (gpu.odin's scale_fine): whole for any scale k.
		int f = k >> findLSB(k);
		int st = 16 * f / k;
		ivec2 p0 = P.a.xy * f, p1 = P.a.zw * f, p2 = P.b.xy * f;
		int64_t px = int64_t(x * st), py = int64_t(y * st);
		int64_t w0 = edge(p1, p2, px, py);
		int64_t w1 = edge(p2, p0, px, py);
		int64_t w2 = edge(p0, p1, px, py);
		int64_t b0 = (fl & (1 << 19)) != 0 ? -1l : 0l;
		int64_t b1 = (fl & (1 << 20)) != 0 ? -1l : 0l;
		int64_t b2 = (fl & (1 << 21)) != 0 ? -1l : 0l;
		if (w0 + b0 < 0l || w1 + b1 < 0l || w2 + b2 < 0l) {
			discard;
		}
		int64_t area = edge(p0, p1, int64_t(p2.x), int64_t(p2.y));
		int64_t o = int64_t(st / 2 - 8 * f);
		int64_t a0 = w0 + o * int64_t((p2.x - p1.x) - (p2.y - p1.y));
		int64_t a1 = w1 + o * int64_t((p0.x - p2.x) - (p0.y - p2.y));
		int64_t a2 = w2 + o * int64_t((p1.x - p0.x) - (p1.y - p0.y));
		ivec3 c0 = ivec3(P.b.z & 255, (P.b.z >> 8) & 255, (P.b.z >> 16) & 255);
		// Laying down depths needs no colour or smoothing.
		if ((fl & F_GOURAUD) != 0 && zpass == 0) {
			ivec3 c1 = ivec3(P.b.w & 255, (P.b.w >> 8) & 255, (P.b.w >> 16) & 255);
			ivec3 c2 = ivec3(P.c.x & 255, (P.c.x >> 8) & 255, (P.c.x >> 16) & 255);
			r = attr(a0, a1, a2, c0.r, c1.r, c2.r, area);
			g = attr(a0, a1, a2, c0.g, c1.g, c2.g, area);
			b = attr(a0, a1, a2, c0.b, c1.b, c2.b, area);
		} else {
			r = c0.r;
			g = c0.g;
			b = c0.b;
		}
		ivec3 us = ivec3(P.c.y & 255, P.c.z & 255, P.c.w & 255);
		ivec3 vs = ivec3((P.c.y >> 8) & 255, (P.c.z >> 8) & 255, (P.c.w >> 8) & 255);
		if ((fl & F_RIM) != 0 && (pc.u.rim > 0.0 || pc.u.relief > 0.0) && zpass == 0) {
			// The texel step toward the light on screen: u's and v's slope
			// across the screen give which way the sprite's texels run.
			ivec2 e1 = P.a.zw - P.a.xy, e2 = P.b.xy - P.a.xy;
			float det = float(e1.x) * float(e2.y) - float(e2.x) * float(e1.y);
			float dudx = (float(us.y - us.x) * float(e2.y) - float(us.z - us.x) * float(e1.y)) * det;
			float dvdy = (float(e1.x) * float(vs.z - vs.x) - float(e2.x) * float(vs.y - vs.x)) * det;
			tex_s = ivec2(dudx < 0.0 ? -1 : 1, dvdy < 0.0 ? -1 : 1);
			rim_d = ivec2(pc.u.light_x < 0.0 ? -1 : 1, pc.u.light_y < 0.0 ? -1 : 1) * tex_s;
			rim_lo = ivec4(min(us.x, min(us.y, us.z)), max(us.x, max(us.y, us.z)), min(vs.x, min(vs.y, vs.z)), max(vs.x, max(vs.y, vs.z)));
		}
		// Mapped with perspective, u and v come below.
		if ((fl & F_TEXTURED) != 0 && (fl & (F_DEPTH | F_PERSP)) != (F_DEPTH | F_PERSP)) {
			u = attr(a0, a1, a2, us.x, us.y, us.z, area);
			v = attr(a0, a1, a2, vs.x, vs.y, vs.z, area);
		}
		if ((fl & F_DEPTH) != 0) {
			precise float fa = float(area);
			precise float iz = (float(w0) / P.z.x + float(w1) / P.z.y + float(w2) / P.z.z) / fa;
			z = iz > 0.0 ? 1.0 / iz : 0.0;
			if ((fl & F_PERSP) != 0) {
				int64_t q0 = (a0 >> P.w.w) * int64_t(P.w.x);
				int64_t q1 = (a1 >> P.w.w) * int64_t(P.w.y);
				int64_t q2 = (a2 >> P.w.w) * int64_t(P.w.z);
				int64_t pd = q0 + q1 + q2;
				sp = ivec2(persp_coord(q0 * int64_t(us.x) + q1 * int64_t(us.y) + q2 * int64_t(us.z), pd),
					persp_coord(q0 * int64_t(vs.x) + q1 * int64_t(vs.y) + q2 * int64_t(vs.z), pd));
				u = clamp((sp.x + 128) >> 8, min(us.x, min(us.y, us.z)), max(us.x, max(us.y, us.z)));
				v = clamp((sp.y + 128) >> 8, min(vs.x, min(vs.y, vs.z)), max(vs.x, max(vs.y, vs.z)));
			}
		}
		bool poly_rep = (fl & (F_TEXTURED | F_DEPTH | F_PERSP | F_Z_PLANE)) == F_TEXTURED && P.w.y != 0;
		if ((fl & F_TEXTURED) != 0 && (pc.pack.v[0] != 0u || pc.u.pixel_art != 0 || poly_rep) && zpass == 0) {
			if ((fl & (F_DEPTH | F_PERSP)) == (F_DEPTH | F_PERSP)) {
				fu = clamp((sp.x - (u << 8) + 128) >> 4, 0, 15);
				fv = clamp((sp.y - (v << 8) + 128) >> 4, 0, 15);
			} else {
				fu = clamp(attr(a0, a1, a2, us.x << 4, us.y << 4, us.z << 4, area) - (u << 4) + 8, 0, 15);
				fv = clamp(attr(a0, a1, a2, vs.x << 4, vs.y << 4, vs.z << 4, area) - (v << 4) + 8, 0, 15);
			}
		}
		if ((fl & F_READ_OK) != 0) {
			u = clamp(u, (P.m.z << 16) >> 16, P.m.z >> 16);
			v = clamp(v, (P.m.w << 16) >> 16, P.m.w >> 16);
		}
		// A replaced region under a flat polygon (prim_queue's queue_tri):
		// its map entry by texture coordinate, as a rectangle's.
		if (poly_rep && zpass == 0) {
			int S = (P.w.z >> 16) & 15;
			int mu = ((u - (P.w.z & 255)) << S) + (fu >> (4 - S));
			int mv = ((v - ((P.w.z >> 8) & 255)) << S) + (fv >> (4 - S));
			if (mu >= 0 && mv >= 0 && mu < P.w.y && mv < P.w.w) {
				uint e = pc.vram.v[P.w.x + mv * P.w.y + mu];
				if ((e >> 24) == 0u) {
					rep_none = true;
				} else {
					rep_glyph = true;
					u = int(e & 255u);
					v = int((e >> 8) & 255u);
					rep_cov = float((e >> 16) & 255u) / 255.0;
					if ((e >> 24) == 2u) {
						uint b = pc.vram.v[P.w.x - 1];
						rep_on_back = true;
						rep_back = ivec2(int(b & 255u), int((b >> 8) & 255u));
					}
				}
			}
		}
		if ((fl & (F_SMOOTH | F_TEXTURED)) == (F_SMOOTH | F_TEXTURED) && zpass == 0) {
			ivec4 lo = ivec4(min(us.x, min(us.y, us.z)), max(us.x, max(us.y, us.z)),
				min(vs.x, min(vs.y, vs.z)), max(vs.x, max(vs.y, vs.z)));
			if ((fl & F_READ_OK) != 0) {
				lo = ivec4((P.m.z << 16) >> 16, P.m.z >> 16, (P.m.w << 16) >> 16, P.m.w >> 16);
			}
			ivec3 a, c;
			if ((fl & F_PERSP) != 0) {
				a = split_p(sp.x, lo.x, lo.y);
				c = split_p(sp.y, lo.z, lo.w);
			} else {
				a = attr_split(a0, a1, a2, us.x, us.y, us.z, area, lo.x, lo.y);
				c = attr_split(a0, a1, a2, vs.x, vs.y, vs.z, area, lo.z, lo.w);
			}
			su = ivec4(a.xy, c.xy);
			sf = ivec2(a.z, c.z);
			soft = true;
		}
	} else {
		r = P.b.z & 255;
		g = (P.b.z >> 8) & 255;
		b = (P.b.z >> 16) & 255;
		int du = (fl & F_FLIP_X) != 0 ? -1 : 1;
		int dv = (fl & F_FLIP_Y) != 0 ? -1 : 1;
		// The pixel's centre across the rectangle in 16ths of a PS1 pixel;
		// a narrowed rectangle (widescreen) maps it back to where it stood
		// unnarrowed (w.x the inverse scale in 65536ths, w.y the centre).
		int ex16 = ((x << 4) + 8) / k;
		if (P.w.x != 0) {
			ex16 = P.w.y + int((int64_t(ex16 - P.w.y) * int64_t(P.w.x)) >> 16);
			ex16 = clamp(ex16, P.w.w, P.w.z - 1);
		}
		u = P.a.z + ((ex16 >> 4) - P.a.x) * du;
		v = P.a.w + ((y / k) - P.a.y) * dv;
		fu = ex16 & 15;
		fv = (((y % k) << 4) + 8) / k;
		fu = du < 0 ? 15 - fu : fu;
		fv = dv < 0 ? 15 - fv : fv;
		// A world sprite drawn as a rectangle: its rim over its texels'
		// bounds (m.z, m.w; prim_queue's queue_rect), toward the light.
		if ((fl & F_RIM) != 0 && (pc.u.rim > 0.0 || pc.u.relief > 0.0) && zpass == 0) {
			tex_s = ivec2(du, dv);
			rim_d = ivec2(pc.u.light_x < 0.0 ? -du : du, pc.u.light_y < 0.0 ? -dv : dv);
			rim_lo = ivec4(P.m.z & 0xffff, P.m.z >> 16, P.m.w & 0xffff, P.m.w >> 16);
		}
		// A replaced region: the map entry under the pixel's centre names the
		// texel whose colour it takes and how much it covers.
		if (P.c.w != 0) {
			int S = (P.c.z >> 16) & 15;
			int fx = ((ex16 << S) >> 4) - (P.a.x << S);
			int fy = (((y << S) + ((1 << S) >> 1)) / k) - (P.a.y << S);
			int mu = ((P.a.z - (P.c.z & 255)) << S) + fx;
			int mv = ((P.a.w - ((P.c.z >> 8) & 255)) << S) + fy;
			// Past the map (c.w its height) the game's texel stays.
			if (mu >= 0 && mv >= 0 && mu < P.c.y && mv < P.c.w) {
				uint e = pc.vram.v[P.c.x + mv * P.c.y + mu];
				if ((e >> 24) == 0u) {
					rep_none = true;
				} else {
					rep_glyph = true;
				}
				// No letter: u, v stay, where a cleaned picture of the box
				// (a texture pack) shows.
				if (!rep_none) {
					u = int(e & 255u);
					v = int((e >> 8) & 255u);
					rep_cov = float((e >> 16) & 255u) / 255.0;
					if ((e >> 24) == 2u) {
						uint b = pc.vram.v[P.c.x - 1];
						rep_on_back = true;
						rep_back = ivec2(int(b & 255u), int((b >> 8) & 255u));
					}
				}
			}
		}
	}
	// plot
	uint dst = 0u;
	bool have = false;
	if ((fl & F_CHECK_MASK) != 0) {
		dst = main_at(xy);
		have = true;
		if ((dst & HI_MASK) != 0u) {
			discard;
		}
	}
	precise float unit = 1.0 / float(k);
	precise float sx = float(x) * unit - float(P.h.y);
	precise float sy = float(y) * unit - float(P.h.z);
	if (P.h.w >= 0 && !portal_lets(P.h.w, vec2(sx + 0.5 * unit, sy + 0.5 * unit))) {
		discard;
	}
	// The depth buffer (plot, z_test).
	uint zw = 0u;
	if ((fl & F_Z_TEST) != 0) {
		float zd = z;
		if ((fl & F_Z_PLANE) != 0) {
			precise float iz = max(intBitsToFloat(P.w.x) * sy + intBitsToFloat(P.w.y), intBitsToFloat(P.w.z));
			zd = iz > 0.0 ? 1.0 / iz : 0.0;
		}
		if ((fl & F_Z_DECAL) != 0) {
			zd = max(zd - Z_LIFT, 0.5 * zd);
		}
		if (zd > 0.0) {
			uint key = uint(P.e.y) << 16;
			zw = key | z_step_w(zd, P.m.x);
			uint s = z_at(xy);
			uint d = s & 0xffffu;
			bool sprite = (fl & F_Z_PLANE) != 0;
			// A torch's shadow (z.w -2, e.x 2 up) often falls down the screen,
			// before the sprite's plane: the ground there is nearer, so it
			// is not tested (its own ground test below keeps it off walls).
			if (zpass == 0 && (s >> 16) == (key >> 16) && !(P.z.w == -2.0 && P.e.x >= 2.0) &&
				(zw & 0xffffu) > d + (sprite ? Z_BIAS_SPRITE : Z_BIAS) + ((fl & F_Z_EXACT) != 0 ? 0u : d >> Z_BIAS_SHIFT)) {
				discard;
			}
		}
	}
	// A sprite's ground shadow (light.odin, prim_queue's queue_tri, z.w -2):
	// what is there darkened by the sprite's opacity round the texel,
	// blurred wider and fading out toward its far end.
	if (P.z.w == -2.0) {
		if ((fl & F_TEXTURED) == 0) {
			discard;
		}
		ivec3 us = ivec3(P.c.y & 255, P.c.z & 255, P.c.w & 255);
		ivec3 vs = ivec3((P.c.y >> 8) & 255, (P.c.z >> 8) & 255, (P.c.w >> 8) & 255);
		ivec4 lo = ivec4(min(us.x, min(us.y, us.z)), max(us.x, max(us.y, us.z)), min(vs.x, min(vs.y, vs.z)), max(vs.x, max(vs.y, vs.z)));
		float t = clamp((P.e.z - (float(y) + 0.5) * 16.0 / float(k)) / P.e.w, 0.0, 1.0);
		// 5 x 5 taps (weights 1 2 3 2 1 across), 1 texel apart at the feet,
		// 4 at the far end.
		// A torch's (e.x 2 up): a sharper silhouette, darker, held to its end.
		bool torch = P.e.x >= 2.0;
		float sa = torch ? P.e.x - 2.0 : P.e.x;
		// Never 0 for a torch: with rr 0 the 25 taps below all fall on the
		// one texel, and the silhouette comes out as a hard-edged streak
		// laid over the finished picture (it is drawn at the walk's end,
		// without the depth test).
		float rr = torch ? 0.7 + t * 1.5 : 1.0 + t * 3.0;
		float o = 0.0;
		for (int j = -2; j <= 2; j++) {
			for (int i = -2; i <= 2; i++) {
				ivec2 q = ivec2(u + int(round(float(i) * rr)), v + int(round(float(j) * rr)));
				float w = float(3 - abs(i)) * float(3 - abs(j));
				if (q.x >= lo.x && q.x <= lo.y && q.y >= lo.z && q.y <= lo.w && texel(P, q.x, q.y) != 0u) {
					o += w;
				}
			}
		}
		o /= 81.0;
		float a = torch ? min(sa * min(o * 1.8, 1.0) * (1.0 - t * 0.45), 0.92) : sa * o * (1.0 - t * 0.7);
		// The sun's shadow where the ground is out of the sun (a roof, an
		// arch over it): much weaker, the game's blob left to carry it.
		// One place for the whole shadow (its feet: w.w the middle column,
		// e.z the ground row) and three taps across, as a sprite's own
		// sun_occ already takes it, and never the whole of it. A march per
		// pixel answered differently from pixel to pixel and from one frame
		// to the next -- on a stair, and wherever another character walked
		// through the march's way, since a sprite lays its feet's depth over
		// its whole silhouette -- and the shadow blinked.
		if (!torch && a > 0.004 && pc.u.occ.x > 0.0) {
			const float SOCC_SPREAD = 6.0, SOCC_MOST = 0.75;
			vec2 fs = vec2(intBitsToFloat(P.w.w), P.e.z) / 16.0;
			ivec2 fpx = clamp(ivec2(fs * float(k)), ivec2(0), ivec2(pc.u.size) - 1);
			uint gw = z_at(fpx) >> 16, okey = floatBitsToUint(pc.u.occ_wide.z) >> 16;
			// This walk's depths or a few walks before, the window sun_occ
			// itself takes: the ground in front of a sprite is drawn after
			// it, so asking for the exact key turned the whole thing on and
			// off with the drawing order.
			if (gw >= okey && gw - okey <= 4u) {
				float zg = float(z_at(fpx) & 0xffffu) / 4.0;
				vec2 sp0 = fs - vec2(P.h.yz);
				float oc = (sun_occ(sp0 - vec2(SOCC_SPREAD, 0.0), zg, vec2(P.h.yz))
					+ sun_occ(sp0, zg, vec2(P.h.yz))
					+ sun_occ(sp0 + vec2(SOCC_SPREAD, 0.0), zg, vec2(P.h.yz))) / 3.0;
				a *= 1.0 - SOCC_MOST * oc;
			}
		}
		if (a <= 0.004) {
			discard;
		}
		// Only on the ground: where the depth buffer has this walk's depth
		// here and a few rows below (e.y its key), the ground comes nearer
		// down the screen; a wall or a standing thing does not.
		// A torch's, drawn at the walk's end: only over this walk's scene
		// (not text or a panel drawn over it).
		if (torch && P.e.y != 0.0 && (z_at(xy) >> 16) != uint(P.e.y)) {
			discard;
		}
		if (P.e.y != 0.0 && zpass == 0) {
			uint key = uint(P.e.y);
			uint s0 = z_at(xy);
			if ((s0 >> 16) == key) {
				// One row, three PS1 pixels down, used to answer this on its
				// own, and the depth steps are coarse: on a stair, where
				// treads and risers follow one another down the screen, the
				// answer turned over as the camera moved by a fraction of a
				// pixel and the shadow blinked. Three rows apart vote, and
				// the vote fades the shadow instead of cutting it, so the
				// edge of the ground comes out soft and the picture steady.
				// A row counts as a wall only when it is clearly farther,
				// past the quarter-unit depth step: a bare >= called a tie a
				// wall, and on a facade, whose depth hardly moves over three
				// rows, the step rounded to equal in some bands of rows and
				// not in others, leaving stripes that walked with the camera.
				const uint WALL_MARGIN = 2u;
				int wall = 0, seen = 0;
				for (int r = 2; r <= 6; r += 2) {
					ivec2 b = ivec2(xy.x, min(xy.y + r * k, int(pc.u.size.y) - 1));
					if (b.y <= xy.y) {
						continue;
					}
					uint s1 = z_at(b);
					if ((s1 >> 16) != key) {
						continue;
					}
					seen++;
					if ((s1 & 0xffffu) >= (s0 & 0xffffu) + WALL_MARGIN) {
						wall++;
					}
				}
				if (seen > 0) {
					a *= 1.0 - float(wall) / float(seen);
					if (a <= 0.004) {
						discard;
					}
				}
			}
		}
		uint d0 = have ? dst : main_at(xy);
		uint o8 = d0 & ~0xffffffu;
		vec3 tint = vec3(1.0, 1.0, 1.0) - a * vec3(0.9, 0.97, 1.0);
		for (int i = 0; i < 3; i++) {
			o8 |= to8(int(float((d0 >> (8 * i)) & 255u) * tint[i] + 0.5)) << (8 * i);
		}
		out_c = o8;
		out_tag = (uint(P.m.x) >> 16) << 8 | ((uint(P.m.x) >> 8) & 255u);
		return;
	}
	bool see_active = (fl & F_SEE_ACTIVE) != 0;
	float alpha = 1.0;
	if (z > 0.0 && see_active) {
		alpha = see_alpha(sx, sy, z, P.e, (fl & F_SPRITE) != 0);
		if (alpha <= 0.0) {
			discard;
		}
	}
	bool semi = (fl & F_SEMI) != 0;
	// Laying down depths: only solid pixels drawn in full, after the texel
	// (below) when textured.
	if (zpass != 0 && (alpha < 1.0 || (fl & F_TEXTURED) == 0)) {
		if (alpha >= 1.0 && !semi && zw != 0u) {
			z_min(xy, zw);
		}
		discard;
	}
#ifdef INTERLOCK
	// In queue order (draw.frag's interlock): a solid pixel drawn in full
	// lays its depth as it draws, as the software target's z_write.
	if ((fl & (F_Z_WRITE | F_TEXTURED)) == F_Z_WRITE && alpha >= 1.0 && !semi && zw != 0u) {
		z_min(xy, zw);
	}
#endif
	if (!have && (alpha < 1.0 || semi)) {
		dst = main_at(xy);
	}
	uint under = dst;
	bool ghost = false;
	if (alpha < 1.0 && (fl & F_FLAT) != 0) {
		uvec2 gv = ghost_at(xy);
		uint ga = gv.x >> 24;
		if (ga != 0u && uintBitsToFloat(gv.y) > z) {
			ghost_put(xy, uvec2(gv.x & 0xffffffu, gv.y));
			under = fade_mix(under, gv.x & 0xffffffu, float(ga) / 255.0) & 0xffffffu | under & HI_KEPT;
		}
	} else if (alpha < 1.0 && (fl & F_SEE_DIRECT) == 0) {
		uvec2 gv = ghost_at(xy);
		if ((gv.x >> 24) == 0u) {
			dst = under;
		} else if (z > uintBitsToFloat(gv.y)) {
			discard;
		} else {
			dst = gv.x & 0xffffffu;
		}
		ghost = true;
	}
	uint c;
	if ((fl & F_TEXTURED) != 0) {
		uint tx = texel(P, u, v);
		// The pixel-art scaler: the pixel's corner of its texel takes the
		// neighbour both sides toward it share (EPX / Scale2x).
		if (pc.u.pixel_art != 0 && rep_cov >= 1.0 && (pc.u.pixel_art == 2 || (fl & F_DEPTH) == 0)) {
			int du = fu < 8 ? -1 : 1, dv = fv < 8 ? -1 : 1;
			// How far toward that corner, 0 at the texel's middle, 8 at it:
			// past the diagonal between the two sides' middles (a 45-degree
			// cut, finer the more pixels a texel has).
			int cx = du < 0 ? 8 - fu : fu - 7, cy = dv < 0 ? 8 - fv : fv - 7;
			uint hn = texel(P, u + du, v), vn = texel(P, u, v + dv);
			if (cx + cy >= 8 && hn == vn && hn != tx && hn != texel(P, u - du, v) && vn != texel(P, u, v - dv)) {
				tx = hn;
			}
		}
		// A texture pack's colour in place of the texel's (pack.odin).
		uint pe;
		bool packed = rep_cov >= 1.0 && !rep_glyph && pack_find(P, u, v, fu, fv, pe);
		// A clear pixel of the picture: the part it has no art for, the
		// game's own texel shows.
		if (packed && (pe >> 24) == 0u) {
			packed = false;
		}
		// Where the game's texel is clear the picture is too: the game draws
		// clear parts of a sheet as spacers over other art (a cleaned picture
		// painted there would cover the text under them).
		if (packed && tx == 0u) {
			packed = false;
		}
		if (rep_none && !packed) {
			discard;
		}
		if (packed) {
			// A partly clear pixel of the picture over an opaque texel of the
			// game (an upscaler's soft edge) blends with that texel, not with
			// what is under it: a hole there let the canyon's backdrop show
			// through its cliffs as blue streaks. Where the game's texel is
			// clear the picture is not used (above).
			uint pa = pe >> 24;
			if (pa < 255u) {
				pe = fade_mix(hi(tx) & 0xffffffu, pe & 0xffffffu, float(pa) / 255.0) & 0xffffffu | 0xff000000u;
			}
		} else if (tx == 0u) {
			discard;
		}
		// Under a redrawn word the cleaned picture shows where the old letters
		// were (where it differs from the game's texel): their texels lack the
		// see-through bit the box round them has, so it blends as the box does.
		bool erased = packed && rep_none && ((pe >> 3) & 0x1f1f1fu) != ((hi(tx) >> 3) & 0x1f1f1fu);
		semi = semi && ((tx & 0x8000u) != 0u || erased);
		if (zpass != 0) {
			if (!semi && zw != 0u) {
				z_min(xy, zw);
			}
			discard;
		}
#ifdef INTERLOCK
		if ((fl & F_Z_WRITE) != 0 && alpha >= 1.0 && !semi && zw != 0u) {
			z_min(xy, zw);
		}
#endif
		uint t8;
		if (packed) {
			t8 = pe & 0xffffffu | hi(tx) & ~0xffffffu;
		} else if (soft && (semi || (fl & F_SMOOTH_ALL) != 0)) {
			int sk = int(P.e.w);
			if (sk > 0) {
				sk *= k;
				sf = clamp(((sf - 128) * sk >> 8) + 128, 0, 256);
			}
			t8 = smooth_texel(P, su, sf, tx);
		} else {
			t8 = hi(tx);
		}
		// A filed sprite's additive texels less GLOW_FLOOR (glow_floor).
		if (semi && (fl & F_FLAT) != 0 && ((P.m.x >> 2) & 3) == 1) {
			uint o = t8 & HI_MASK;
			for (int i = 0; i < 3; i++) {
				o |= uint(max(int((t8 >> (8 * i)) & 255u) - GLOW_FLOOR, 0)) << (8 * i);
			}
			t8 = o;
		}
		if ((fl & F_RAW) != 0) {
			c = t8;
		} else {
			uint cr = to8((int((t8 >> 16) & 255u) * r) >> 7);
			uint cg = to8((int((t8 >> 8) & 255u) * g) >> 7);
			uint cb = to8((int(t8 & 255u) * b) >> 7);
			c = cr << 16 | cg << 8 | cb | t8 & HI_MASK;
		}
		// Lava (light.odin lava_hook): a bright warm texel of an opaque
		// world face glows; it is not shaded.
		float lava = 0.0;
		if (pc.u.lava > 0.0 && !semi && (fl & (F_DEPTH | F_FLAT)) == F_DEPTH) {
			vec3 tc = vec3(ivec3(int((t8 >> 16) & 255u), int((t8 >> 8) & 255u), int(t8 & 255u))) / 255.0;
			lava = smoothstep(0.45, 0.75, tc.r) * (1.0 - smoothstep(0.7, 0.9, tc.g / max(tc.r, 1e-3))) * (1.0 - smoothstep(0.35, 0.55, tc.b / max(tc.r, 1e-3)));
		}
		// The scene light (light.odin): a world face shaded by its normal
		// (Gpu_Prim.z.w), kept near its painted brightness on average.
		if (pc.u.light > 0.0 && !semi && lava < 0.5 && (fl & (F_DEPTH | F_FLAT)) == F_DEPTH && P.z.w > 0.0) {
			uint q = uint(P.z.w);
			vec3 n = normalize(vec3(ivec3(int(q & 255u), int((q >> 8) & 255u), int((q >> 16) & 255u)) - 128));
			vec3 L = normalize(vec3(pc.u.light_x, pc.u.light_y, pc.u.light_z));
			float d = max(dot(n, L), 0.0);
			// Ambient plus diffuse over its value at a face well toward the
			// light (d 0.9): the ground and tops keep their painted
			// brightness, faces turned away go darker.
			float f = mix(1.0, min((0.35 + 0.65 * d) / (0.35 + 0.65 * 0.9), 1.08), pc.u.light);
			// Gentle slopes of the ground (mounds, dunes) are low polygons:
			// shaded as walls they show as hard light and dark triangles, so
			// a near-horizontal face is pulled toward one value its
			// neighbours share. That value used to be 1.0, which is no light
			// at all: on a map that is nearly all deck and water almost every
			// face was pulled to unshaded, and Lighting from 0.5 to 0.95
			// moved the picture by about 2 levels in 255 (the harbour,
			// 23/12). It is the value a face lying flat would take instead,
			// so neighbours still agree -- the hard triangles stay gone --
			// while the ground as a whole answers the sun's height and the
			// slider.
			float w = 0.85 * smoothstep(0.7, 0.92, abs(n.y));
			float df = max(L.y * (n.y < 0.0 ? -1.0 : 1.0), 0.0);
			float ff = mix(1.0, min((0.35 + 0.65 * df) / (0.35 + 0.65 * 0.9), 1.08), pc.u.light);
			f = mix(f, ff, w);
			// A touch warm where the sun reaches, cool where it does not, on
			// how much the face faces the sun and not on how bright it came
			// out. The old test asked f > 0.97, which sits almost exactly on
			// the value flat ground takes at the sun's own height: lowering
			// the sun tipped every floor over to the cool side at once and
			// sand went green. Crossing over is smooth too, so there is no
			// longer a hard line across a curved surface.
			float dl = mix(d, df, w);
			vec3 tint = mix(vec3(0.97, 0.99, 1.04), vec3(1.03, 1.0, 0.95),
			                smoothstep(0.25, 0.75, dl));
			vec3 m = vec3(f) * mix(vec3(1.0), tint, pc.u.light);
			uint o = c & ~0xffffffu;
			for (int i = 0; i < 3; i++) {
				o |= to8(int(float((c >> (16 - 8 * i)) & 255u) * m[i] + 0.5)) << (16 - 8 * i);
			}
			c = o;
		}
		// Sprite relief (light.odin sprite_relief): the texel's normal guessed
		// from the art, on screen (x right, y down, z toward the viewer):
		// its distance to the sprite's clear edge each way (up to RELIEF_R
		// texels) bends it outward near the edge, a dome; the brightness of
		// its four neighbours adds the fine relief. Shaded by the sun over
		// its value on a flat sprite, so the average stays.
		// The sun blocked over this sprite pixel (sun_occ): its sun light
		// (relief, rim) goes; torches and the lantern stay.
		float socc = 0.0;
		if ((fl & F_RIM) != 0 && pc.u.occ.x > 0.0 && !semi && zpass == 0) {
			float zs = P.z.x > 0.0 ? P.z.x : z;
			// One place for the whole part, so it is in the sun or out of it
			// as one: a triangle's box (its quad's) across the middle, a
			// third of the way down; a rectangle per pixel.
			vec2 at = gl_FragCoord.xy / float(k);
			if ((fl & F_RECT) == 0) {
				vec2 lo = vec2(min(P.a.xy, min(P.a.zw, P.b.xy))) / 16.0;
				vec2 hi = vec2(max(P.a.xy, max(P.a.zw, P.b.xy))) / 16.0;
				at = vec2((lo.x + hi.x) * 0.5, mix(lo.y, hi.y, 0.35));
				// A standing sprite (F_Z_PLANE): its feet's row (where its
				// depth stops, w.z) is shared by its quads, so the place is
				// taken from there, a body's height up: the whole character
				// in or out as one.
				float wa = intBitsToFloat(P.w.x);
				if ((fl & F_Z_PLANE) != 0 && abs(wa) > 1e-12) {
					float feet = (intBitsToFloat(P.w.z) - intBitsToFloat(P.w.y)) / wa + float(P.h.z);
					if (feet > lo.y - 64.0 && feet < hi.y + 96.0) {
						at.y = feet - 22.0;
					}
				}
			}
			// A penumbra: three points across the body (SOCC_SPREAD PS1
			// pixels apart), so walking into the shade darkens in steps
			// instead of at once.
			const float SOCC_SPREAD = 6.0;
			vec2 sp0 = at - vec2(P.h.yz);
			socc = (sun_occ(sp0 - vec2(SOCC_SPREAD, 0.0), zs, vec2(P.h.yz)) + sun_occ(sp0, zs, vec2(P.h.yz)) + sun_occ(sp0 + vec2(SOCC_SPREAD, 0.0), zs, vec2(P.h.yz))) / 3.0;
		}
		// A sprite's black texels (a battler's painted shadow, drawn among
		// its parts) take no light: relief, point lights and rim would turn
		// the shadow grey.
		float art_lit = 1.0;
		if ((fl & F_RIM) != 0) {
			art_lit = smoothstep(0.02, 0.08, (0.3 * float((c >> 16) & 255u) + 0.59 * float((c >> 8) & 255u) + 0.11 * float(c & 255u)) / 255.0);
		}
		vec3 rn = vec3(0.0, 0.0, 1.0);
		bool relief_on = (fl & F_RIM) != 0 && pc.u.relief > 0.0 && !semi && zpass == 0;
		if (relief_on) {
			const int RELIEF_R = 4;
			ivec2 dirs[4] = ivec2[4](ivec2(-tex_s.x, 0), ivec2(tex_s.x, 0), ivec2(0, -tex_s.y), ivec2(0, tex_s.y));
			float dist[4];
			float lumn[4];
			for (int j = 0; j < 4; j++) {
				dist[j] = float(RELIEF_R + 1);
				lumn[j] = -1.0;
				for (int s2 = 1; s2 <= RELIEF_R; s2++) {
					ivec2 q = ivec2(u, v) + dirs[j] * s2;
					// Past the quad's own texels is not the sprite's edge: a
					// character is two quads stacked, and their shared side
					// would show as a line across the body. Taken as solid.
					bool out_ = q.x < rim_lo.x || q.x > rim_lo.y || q.y < rim_lo.z || q.y > rim_lo.w;
					if (out_) {
						break;
					}
					uint tq = texel(P, q.x, q.y);
					if (s2 == 1 && tq != 0u) {
						lumn[j] = (0.3 * float(tq & 31u) + 0.59 * float((tq >> 5) & 31u) + 0.11 * float((tq >> 10) & 31u)) / 31.0;
					}
					if (tq == 0u) {
						dist[j] = float(s2);
						break;
					}
				}
			}
			// The edge each way, 1 at the edge to 0 deep inside.
			vec4 e = clamp((float(RELIEF_R + 1) - vec4(dist[0], dist[1], dist[2], dist[3])) / float(RELIEF_R), 0.0, 1.0);
			vec2 nd = vec2(e.y - e.x, e.w - e.z);
			// Brightness: a neighbour missing (clear) takes this texel's.
			float l0 = (0.3 * float((c >> 16) & 255u) + 0.59 * float((c >> 8) & 255u) + 0.11 * float(c & 255u)) / 255.0;
			for (int j = 0; j < 4; j++) {
				lumn[j] = lumn[j] < 0.0 ? l0 : lumn[j];
			}
			vec2 ng = vec2(lumn[1] - lumn[0], lumn[3] - lumn[2]);
			vec2 nxy = nd * 0.95 + ng * 0.45;
			float m2 = min(dot(nxy, nxy), 0.81);
			nxy *= m2 > 0.0 ? sqrt(m2 / max(dot(nxy, nxy), 1e-6)) : 1.0;
			rn = vec3(nxy, sqrt(1.0 - min(dot(nxy, nxy), 0.81)));
			// The light mostly across the picture plane, so the sides show.
			vec3 L = normalize(vec3(pc.u.light_x, pc.u.light_y, abs(pc.u.light_z) * 0.5 + 0.15));
			// Near the cave lantern its light turns the sprite instead:
			// lit on the side toward it, the leader from the front.
			float la = 0.0;
			if (pc.u.lamp_scr.w > 0.0) {
				vec2 lsp = gl_FragCoord.xy / float(k) - vec2(P.h.yz);
				vec2 dl2 = pc.u.lamp_scr.xy - lsp;
				float dd = length(dl2) / max(pc.u.lamp_scr.z, 1.0);
				la = exp(-1.8 * dd * dd) * pc.u.lamp_scr.w;
				vec3 Ll = normalize(vec3(dl2 / max(length(dl2), 6.0), 0.9));
				L = normalize(mix(L, Ll, la));
			}
			// Never darker than the art: the side toward the light gets the
			// light screened over it (warm white from the sun, the lantern's
			// orange near it), most where it faces the light past a flat
			// sprite and toward the dome's edge (rim-like), soft.
			float d = max(dot(rn, L), 0.0);
			float flat_d = L.z * mix(0.6, 0.35, la);
			float facing = clamp((d - flat_d) / max(1.0 - flat_d, 0.05), 0.0, 1.0);
			float edge = clamp(length(rn.xy) / 0.9, 0.0, 1.0);
			float amt = facing * facing * (0.45 + 0.55 * edge) * 0.5 * pc.u.relief * art_lit;
			vec3 lc = mix(vec3(1.0, 0.95, 0.82), vec3(1.0, 0.7, 0.38), la);
			// In a cave no sun: only the lantern's light, by its reach.
			if (pc.u.lamp_scr.w > 0.0) { amt = min(amt * la * 1.8, 0.75); } else { amt *= 1.0 - socc; }
			uint o = c & ~0xffffffu;
			for (int i = 0; i < 3; i++) {
				float x = float((c >> (16 - 8 * i)) & 255u) / 255.0;
				x = 1.0 - (1.0 - x) * (1.0 - lc[i] * amt);
				o |= to8(int(x * 255.0 + 0.5)) << (16 - 8 * i);
			}
			c = o;
		}
		// Point lights (light.odin): the glows near a lit face add their
		// colour by its normal toward each light in view space; sprites and
		// scenery without a normal or depth (P.z.w -1) take it by distance
		// on screen.
		bool pl_face = (fl & (F_DEPTH | F_FLAT)) == F_DEPTH && P.z.w > 0.0 && pc.u.light > 0.0 && z > 0.0;
		if (pc.u.pl_n > 0 && !semi && zpass == 0 && (pl_face || (fl & F_RIM) != 0 || P.z.w < 0.0)) {
			vec2 sp = gl_FragCoord.xy / float(k) - vec2(P.h.yz);
			vec3 p = vec3(0.0), n = vec3(0.0);
			if (pl_face) {
				float kk = max(z, pc.u.pl_h * (65536.0 / 131071.0)) / pc.u.pl_h;
				p = vec3((sp.x - pc.u.pl_ofx) * kk / pc.u.pl_wide, (sp.y - pc.u.pl_ofy) * kk, z);
				uint q = uint(P.z.w);
				n = normalize(vec3(ivec3(int(q & 255u), int((q >> 8) & 255u), int((q >> 16) & 255u)) - 128));
			}
			vec3 add = vec3(0.0);
			for (int i = 0; i < pc.u.pl_n; i++) {
				// Reach by distance on screen (the scenery may be drawn
				// without depth); a face with a normal is turned toward the
				// light or away from it in view space.
				float a = clamp(1.0 - length(sp - pc.u.pl_scr[i].xy) / pc.u.pl_scr[i].z, 0.0, 1.0);
				float lam = (fl & F_RIM) != 0 ? 0.8 : 0.6;
				// A relief sprite: turned toward the light on screen or away.
				if (relief_on) {
					vec2 dl2 = pc.u.pl_scr[i].xy - sp;
					vec3 dl = normalize(vec3(dl2 / max(length(dl2), 1.0), 0.6));
					lam = mix(lam, 0.8 * (0.3 + 0.9 * max(dot(rn, dl), 0.0)), pc.u.relief);
				}
				if (pl_face && pc.u.pl_pos[i].z > 0.0) {
					vec3 dl = normalize(pc.u.pl_pos[i].xyz - p);
					lam = 0.25 + 0.75 * max(dot(n, dl), 0.0);
					// Scenery between the face and the light shades it.
					if (a > 0.0) {
						lam *= 1.0 - PL_SHADE * pl_occ(p, pc.u.pl_pos[i].xyz, vec2(P.h.yz));
					}
				}
				add += pc.u.pl_col[i].rgb * (a * a * lam);
			}
			add = min(add * (pc.u.pl_k * 6.0), vec3(1.2));
			// Less where the pixel is bright already: a sprite inside a
			// spell's own glow (a Flare pillar) is not driven to white.
			float lum = (0.3 * float((c >> 16) & 255u) + 0.59 * float((c >> 8) & 255u) + 0.11 * float(c & 255u)) / 255.0;
			add *= (1.0 - smoothstep(0.35, 0.9, lum)) * art_lit;
			uint o = c & ~0xffffffu;
			for (int i = 0; i < 3; i++) {
				float ch = float((c >> (16 - 8 * i)) & 255u);
				o |= to8(int(min(ch * (1.0 + add[i]) + add[i] * 40.0, max(ch, 235.0)) + 0.5)) << (16 - 8 * i);
			}
			c = o;
		}
		// Lava's glow: lit up from within (more red and orange than white),
		// HI_GLOW so the post pass spares it the shadows and blooms it.
		if (lava > 0.0) {
			float e = lava * pc.u.lava;
			vec3 gain = vec3(1.0 + 0.28 * e, 1.0 + 0.14 * e, 1.0);
			vec3 lift = vec3(14.0, 4.0, 0.0) * e;
			uint o = c & ~0xffffffu;
			for (int i = 0; i < 3; i++) {
				float ch = float((c >> (16 - 8 * i)) & 255u);
				o |= to8(int(min(ch * gain[i] + lift[i], 255.0) + 0.5)) << (16 - 8 * i);
			}
			c = o;
			if (lava > 0.8) {
				c |= HI_GLOW;
			}
		}
		// The sprite's rim (light.odin): a texel whose neighbour toward the
		// light is clear (or past the sprite) is brightened.
		if ((fl & F_RIM) != 0 && pc.u.rim > 0.0 && !semi) {
			// Two texels deep: the edge texel in full, the next at half.
			float lx = abs(pc.u.light_x), ly = abs(pc.u.light_y);
			float a = 0.0;
			for (int s = 1; s <= 2; s++) {
				ivec2 hn = ivec2(u + rim_d.x * s, v), vn = ivec2(u, v + rim_d.y * s);
				// Past the quad's texels counts as solid (the seam between a
				// character's two quads is not an edge).
				bool hc = hn.x >= rim_lo.x && hn.x <= rim_lo.y && texel(P, hn.x, hn.y) == 0u;
				bool vc = vn.y >= rim_lo.z && vn.y <= rim_lo.w && texel(P, vn.x, vn.y) == 0u;
				float e = ((hc ? lx : 0.0) + (vc ? ly : 0.0)) / max(lx + ly, 1e-3);
				a = max(a, s == 1 ? e : e * 0.5);
			}
			// rim > 1.5: the soft-light mode (vk_target.odin packs it as +2).
			bool soft = pc.u.rim > 1.5;
			a *= 1.1 * (soft ? pc.u.rim - 2.0 : pc.u.rim) * (1.0 - socc) * art_lit;
			if (a > 0.0) {
				uint o = c & ~0xffffffu;
				vec3 lc = vec3(255.0, 246.0, 222.0);
				for (int i = 0; i < 3; i++) {
					float ch = float((c >> (16 - 8 * i)) & 255u);
					float t = lc[i];
					if (soft) {
						// Soft light of the warm light colour over the texel:
						// the art's hue stays, its lit edge brightens.
						float bb = ch / 255.0, l = lc[i] / 255.0;
						float d = bb <= 0.25 ? ((16.0 * bb - 12.0) * bb + 4.0) * bb : sqrt(bb);
						float sl = l <= 0.5 ? bb - (1.0 - 2.0 * l) * bb * (1.0 - bb) : bb + (2.0 * l - 1.0) * (d - bb);
						// Soft light alone is faint on mid tones: a little screen on top.
						float sc = 1.0 - (1.0 - bb) * (1.0 - l * 0.5);
						t = 255.0 * max(sl, sc);
					}
					o |= to8(int(ch + (t - ch) * a + 0.5)) << (16 - 8 * i);
				}
				c = o;
			}
		}
		// Out of the sun the character is in shade, as the ground under a
		// roof is: a little darker and cooler (at most SHADE_DARK off, a
		// multiply, so the art's contrast stays), torches and the lantern
		// already added.
		if (socc > 0.0) {
			const float SHADE_DARK = 0.2;
			vec3 m = vec3(1.0) - socc * SHADE_DARK * vec3(1.0, 0.92, 0.75);
			uint o = c & ~0xffffffu;
			for (int i = 0; i < 3; i++) {
				o |= to8(int(float((c >> (16 - 8 * i)) & 255u) * m[i] + 0.5)) << (16 - 8 * i);
			}
			c = o;
		}
		// BOF4_SUN_OCCL_DEBUG: sprite pixels out of the sun tinted magenta.
		// (The scenery's own shade is tinted where it is worked out, above.)
		if (pc.u.occ_wide.y > 0.0 && socc > 0.0) {
			c = (c & ~0xffffffu) | to8(int(255.0 * socc)) << 16 | to8(int(float((c >> 8) & 255u) * (1.0 - socc))) << 8 | to8(int(255.0 * socc));
		}
	} else {
		c = to8(r) << 16 | to8(g) << 8 | to8(b);
	}
	// Distance fog (fog_mix).
	if ((fl & F_FOG) != 0 && z > 0.0 && !semi) {
		precise float ft = clamp((z - fog0.x) * fog0.y, 0.0, 1.0);
		precise float fw = ft * fog0.z;
		int w = int(fw);
		if (w > 0) {
			uint o = c & ~0xffffffu;
			for (int i = 0; i < 3; i++) {
				int a = int((c >> (8 * i)) & 255u), b = int((fog_c >> (8 * i)) & 255u);
				o |= uint((a * (256 - w) + b * w + 128) >> 8) << (8 * i);
			}
			c = o;
		}
	}
	// A pixel without depth drawn after a ghost: the ghost is laid down
	// under it (ghost_settle).
	if (z <= 0.0 && see_active && (fl & F_GHOST_ACC) != 0 && (fl & F_SEE_DIRECT) == 0) {
		uvec2 gv = ghost_at(xy);
		uint ga = gv.x >> 24;
		if (ga != 0u) {
			ghost_put(xy, uvec2(gv.x & 0xffffffu, gv.y));
			if (semi) {
				dst = fade_mix(dst, gv.x & 0xffffffu, float(ga) / 255.0) & 0xffffffu | dst & HI_KEPT;
			}
		}
	}
	if (semi) {
		// What an additive texel adds: grey and not bright (dust puffs,
		// running dust) is not a glow; fire, spells and sparks are.
		ivec3 add = ivec3(int(c & 255u), int((c >> 8) & 255u), int((c >> 16) & 255u));
		int amax = max(add.r, max(add.g, add.b)), amin = min(add.r, min(add.g, add.b));
		bool glowing = amax - amin > 40 || amax > 200;
		c = blend((P.m.x >> 2) & 3, dst, c);
		if ((fl & F_GLOW) != 0 && ((P.m.x >> 2) & 3) == 1 && glowing) {
			c |= HI_GLOW;
		}
	}
	if ((fl & F_SET_MASK) != 0) {
		c |= HI_MASK;
	}
	if (ghost) {
		precise float fa = max(1.0, alpha * 255.0);
		ghost_put(xy, uvec2(c & 0xffffffu | uint(fa) << 24, floatBitsToUint(z)));
		discard;
	}
	if (alpha < 1.0) {
		c = fade_mix(under, c, alpha);
	} else if (z > 0.0 && see_active && (fl & F_GHOST_ACC) != 0) {
		uvec2 gv = ghost_at(xy);
		if ((gv.x >> 24) != 0u && uintBitsToFloat(gv.y) > z) {
			ghost_put(xy, uvec2(gv.x & 0xffffffu, gv.y));
		}
	}
	if (rep_cov < 1.0) {
		uint under = main_at(xy);
		// A see-through prim blends its colour with what is there: the edge
		// mixes with that, not with an unblended back texel (a dark ring round
		// letters the game draws invisible, added in black).
		if (rep_on_back && !semi) {
			// The back texel coloured as the pixel's own texel is.
			uint bt = hi(texel(P, rep_back.x, rep_back.y));
			if ((fl & F_RAW) != 0) {
				under = bt;
			} else {
				under = to8((int((bt >> 16) & 255u) * r) >> 7) << 16 | to8((int((bt >> 8) & 255u) * g) >> 7) << 8 | to8((int(bt & 255u) * b) >> 7);
			}
		}
		c = fade_mix(under, c, rep_cov) & 0xffffffu | c & ~0xffffffu;
	}
	// A sprite without depth keeps its anchor's (light.odin sprite_depth;
	// prim_queue's queue_tri, z.x of a triangle without F_DEPTH).
	float zk = (fl & (F_RECT | F_DEPTH)) == 0 ? P.z.x : z;
	out_c = c & ~HI_DEPTH | (semi ? dst & HI_DEPTH : depth_bits(zk));
	// Contact shadows' depth (vk_target.odin ao_key): the nearest solid
	// pixel's full depth, as the depth buffer keeps it, for frame.comp.
	if (pc.u.ao_key != 0u && !semi && alpha >= 1.0 && zk > 0.0) {
		z_min(xy, pc.u.ao_key | z_step_w(zk, P.m.x));
	}
	out_tag = (uint(P.m.x) >> 16) << 8 | ((uint(P.m.x) >> 8) & 255u);
}

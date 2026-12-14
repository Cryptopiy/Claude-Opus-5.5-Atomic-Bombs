// Shared helpers of shaders/range_v2.gdshader: deterministic randoms, blast relations (GLSL twins
// of scripts/physics/blast_physics.gd), thermal pulse table, rotations, and the ground exactly as
// the clipmap terrain draws it (copied from destructible.gdshader; D004: anything that sits on or
// lands on the terrain must use the same LOD triangles, or it floats / sinks at distance).
// Include once, after terrain_common.gdshaderinc.

global uniform float g_blast_age;
global uniform vec3 g_blast_center;
global uniform vec4 g_crater;       // radius, depth, rim height, progress 0..1
global uniform vec4 g_dome;         // radius, height, 0, 0
global uniform vec4 g_patch;        // terrain patch around ground zero: x, z, half extent, outer spacing

uniform vec3 burst_pos = vec3(0.0, -10000.0, 0.0);
uniform vec3 terrain_focus = vec3(0.0);
uniform sampler2D height_grid : hint_default_black, filter_nearest, repeat_disable;
uniform float terrain_match = 1.0;    // 1: sit on the clipmap's LOD triangles, 0: exact height
uniform float t2 = 0.1;               // time of the second thermal maximum (s)
uniform float th_cdf[32];             // cumulative thermal pulse, see th_frac()
uniform float w13 = 2.5;              // cube root of the blast yield (kt), positive-phase scaling
uniform float surface_burst = 0.0;    // 1: surface burst (positive-phase fit)
// Per-frame state written by range_v2.gd (_update_flash) into one shared 4 x 1 RGBA32F texture (all
// materials see it, one upload per frame); a pure function of the explosion age and the camera:
//   texel 0: fireball colour (linear, unit luminance) rgb, a = K: thermal irradiance in noon suns per
//            cal/cm2 of the object's total fluence at this age (flash_illuminance / thermal_fluence)
//   texel 1: xyz = direction of travel of the range's FlashLight (burst -> camera ground point),
//            w = its irradiance (noon suns; 0 when it is off): the built-in light already delivers that
//   texel 2: x = sun left by the blast dust over the camera region (1 clear .. 0), y = its age weight
uniform sampler2D rv2_frame : hint_default_black, filter_nearest, repeat_disable;
const float SUN_E = 3.2;              // light energy of one noon sun (environment_ctl.gd, NOON sun_e)

float sat(float x) {
	return clamp(x, 0.0, 1.0);
}

// Mirrored in range_v2.gd (rr()): per-instance random numbers from the f32 seed.
float rr(float seed, float k) {
	return fract(seed * (1.0 + 6.17 * k) + 0.31 * k);
}

// Integer hash (PCG): the same on every GPU.
uint pcg_hash(uint v) {
	uint s = v * 747796405u + 2891336453u;
	uint w = ((s >> ((s >> 28u) + 4u)) ^ s) * 277803737u;
	return (w >> 22u) ^ w;
}

float hrand(float seed, float a, float b) {
	uint h = pcg_hash(uint(seed * 16777216.0) ^ pcg_hash(uint(a) * 1597u + uint(b) * 7919u + 17u));
	return float(h & 0xFFFFFFu) / 16777216.0;
}

float ease_out2(float x) {
	float u = 1.0 - sat(x);
	return 1.0 - u * u;
}

// Toppling under a blast push plus gravity: starts with velocity a, accelerates, reaches 1 at
// x = 1, then a small damped rebound.
float topple(float x, float a) {
	if (x <= 0.0) {
		return 0.0;
	}
	if (x < 1.0) {
		return a * x + (1.0 - a) * x * x;
	}
	float b = x - 1.0;
	return 1.0 - 0.035 * sin(b * 9.0) * exp(-b * 5.0);
}

// ---- blast relations (BlastPhysics twins; p in psi)
float dyn_q(float p) {
	return 2.5 * p * p / (7.0 * 14.7 + p);
}

float shock_speed(float p) {
	return 343.0 * sqrt(1.0 + 6.0 * p / (7.0 * 14.7));
}

float peak_wind(float p) {
	return 5.0 * p / (7.0 * 14.7) * 343.0 / sqrt(1.0 + 6.0 * p / (7.0 * 14.7));
}

float rho_shock(float p) {
	float x = p / 14.7;
	return 1.2 * (7.0 + 6.0 * x) / (7.0 + x);
}

const float PP_P[7] = float[](1.0, 2.5, 5.0, 10.0, 20.0, 50.0, 100.0);
const float PP_C[7] = float[](0.505, 0.401, 0.331, 0.267, 0.208, 0.139, 0.097);

// Positive-phase duration (s): BlastPhysics.positive_phase.
float positive_phase(float p) {
	if (surface_burst > 0.5) {
		return 0.569 * pow(clamp(p, 2.5, 90.0), -0.381) * w13;
	}
	float q = clamp(p, 1.0, 100.0);
	float c = PP_C[6];
	for (int i = 1; i < 7; i++) {
		if (q <= PP_P[i]) {
			float t = (log(q) - log(PP_P[i - 1])) / (log(PP_P[i]) - log(PP_P[i - 1]));
			c = mix(PP_C[i - 1], PP_C[i], t);
			break;
		}
	}
	return c * w13;
}

// Fraction of the thermal energy radiated by x = t / t2 (table of BlastPhysics.thermal_fraction at
// log10(x) = -2 .. 2, 32 entries, set by range_v2.gd).
float th_frac(float x) {
	if (x <= 0.0) {
		return 0.0;
	}
	float u = (log(x) * 0.4342945 + 2.0) * 0.25 * 31.0;
	if (u <= 0.0) {
		return th_cdf[0] * clamp(x * 100.0, 0.0, 1.0);
	}
	if (u >= 31.0) {
		return th_cdf[31];
	}
	int i = int(u);
	return mix(th_cdf[i], th_cdf[i + 1], u - float(i));
}

mat3 rot_axis(vec3 u, float a) {
	float s = sin(a);
	float c = cos(a);
	float oc = 1.0 - c;
	return mat3(
		vec3(oc * u.x * u.x + c, oc * u.x * u.y + u.z * s, oc * u.z * u.x - u.y * s),
		vec3(oc * u.x * u.y - u.z * s, oc * u.y * u.y + c, oc * u.y * u.z + u.x * s),
		vec3(oc * u.z * u.x + u.y * s, oc * u.y * u.z - u.x * s, oc * u.z * u.z + c));
}

mat3 rot_y(float a) {
	float c = cos(a);
	float s = sin(a);
	return mat3(vec3(c, 0.0, -s), vec3(0.0, 1.0, 0.0), vec3(s, 0.0, c));
}

vec3 oct_decode(vec2 e) {
	vec3 v = vec3(e.x, e.y, 1.0 - abs(e.x) - abs(e.y));
	if (v.z < 0.0) {
		v.xy = (1.0 - abs(v.yx)) * vec2(v.x >= 0.0 ? 1.0 : -1.0, v.y >= 0.0 ? 1.0 : -1.0);
	}
	return normalize(v);
}

// ------------------------------------------------------------------ ground (matches terrain.gdshader)

float blast_deform(vec2 xz) {
	if (g_blast_age < 0.0) {
		return 0.0;
	}
	float r = length(xz - g_blast_center.xz);
	float off = 0.0;
	if (g_crater.x > 0.0) {
		float x = r / g_crater.x;
		float bowl = x < 1.0 ? -g_crater.y * (1.0 - x * x) : 0.0;
		float rim = g_crater.z * exp(-pow((x - 1.0) / 0.35, 2.0)) * (x > 0.6 ? 1.0 : 0.0);
		float ejecta = g_crater.z * 0.35 * exp(-max(x - 1.0, 0.0) * 1.6) * (x > 1.0 ? 1.0 : 0.0);
		off += (bowl + rim + ejecta) * g_crater.w;
	}
	if (g_dome.x > 0.0) {
		float x = r / g_dome.x;
		off += g_dome.y * exp(-x * x * 2.2);
	}
	return off;
}

float ground_exact(vec2 xz) {
	return t_height(xz) + blast_deform(xz);
}

// All instances share the same 14+6 height tiles. Form the three sample
// coordinates of a triangle in the local level and read only those texels.
float grid_h(ivec2 cell, int level, vec2 center, float step_m) {
	ivec2 at = clamp(cell + ivec2(68), ivec2(0), ivec2(135));
	at.y += level * 136;
	float h = texelFetch(height_grid, at, 0).r;
	if (g_crater.w > 0.0 || g_dome.x > 0.0) {
		h += blast_deform(center + vec2(cell) * step_m);
	}
	return h;
}

float tri_interp_h(vec2 c, float s, vec2 g, int level, int stride) {
	vec2 p = g / float(stride);
	ivec2 lo = ivec2(floor(p)) * stride;
	vec2 f = fract(p);
	bool flip = f.x + f.y >= 1.0;
	ivec2 a = flip ? lo + ivec2(stride) : lo;
	int dir = flip ? -stride : stride;
	vec2 uv = flip ? vec2(1.0) - f : f;
	float h = grid_h(a,level,c,s);
	float b = grid_h(a + ivec2(dir,0),level,c,s);
	float d = grid_h(a + ivec2(0,dir),level,c,s);
	return h + (b-h)*uv.x + (d-h)*uv.y;
}

float level_h(vec2 c, float s, vec2 xz, int level) {
	vec2 g = (xz - c) / s;
	float de = 64.0 - max(abs(g.x), abs(g.y));
	float morph = 1.0 - smoothstep(2.0, 19.2, de);
	float h = tri_interp_h(c, s, g, level, 1);
	if (morph > 0.001) {
		h = mix(h, tri_interp_h(c, s, g, level, 2), morph);
	}
	return h;
}

float round_away(float x) {
	return sign(x) * floor(abs(x) + 0.5);
}

float rendered_ground(vec2 xz) {
	if (terrain_match < 0.5) {
		return ground_exact(xz);
	}
	float s = 1.0;
	vec2 c = vec2(0.0);
	int clip_level = 13;
	for (int l = 0; l < 14; l++) {
		s = exp2(float(l));
		c = floor(terrain_focus.xz / (2.0 * s)) * (2.0 * s);
		vec2 q = abs(xz - c);
		if (max(q.x, q.y) < 62.5 * s || l == 13) {
			clip_level = l;
			break;
		}
	}
	bool overlap = false;
	float hp = -1e12;
	if (g_patch.w > 0.0) {
		vec2 qp = abs(xz - g_patch.xy);
		float s5 = g_patch.w;
		vec2 c5 = vec2(round_away(burst_pos.x / (2.0 * s5)), round_away(burst_pos.z / (2.0 * s5))) * (2.0 * s5);
		vec2 dc = abs(c5 - g_patch.xy);
		if (max(qp.x, qp.y) < g_patch.z - s5 * 0.75 && max(dc.x, dc.y) < 0.5 * s5) {
			float sp = s5;
			vec2 cp = g_patch.xy;
			int patch_level = 19;
			for (int l = 0; l < 5; l++) {
				float sl = s5 * exp2(float(l - 5));
				vec2 cl = vec2(round_away(burst_pos.x / (2.0 * sl)), round_away(burst_pos.z / (2.0 * sl))) * (2.0 * sl);
				vec2 q = abs(xz - cl);
				if (max(q.x, q.y) < 62.5 * sl) {
					sp = sl;
					cp = cl;
					patch_level = 14 + l;
					break;
				}
			}
			hp = level_h(cp, sp, xz, patch_level);
			if (s > s5 && max(qp.x, qp.y) < g_patch.z - s * 0.75) {
				return hp;
			}
			overlap = true;
		}
	}
	float h = level_h(c, s, xz, clip_level);
	return overlap ? max(hp,h) : h;
}

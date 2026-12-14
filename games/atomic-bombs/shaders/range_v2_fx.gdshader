// Range v2 effects drawn with alpha blending (rv2_fx.gd builds the instances on the layout worker):
// one camera-facing vertical strip per instance, every state a pure function of g_blast_age.
//
// Instance data: origin = world position; COLOR = instance colour (the strip mesh is white);
// INSTANCE_CUSTOM.w = kind + seed * 0.999. Colours are radiances: lit here from the sun / sky globals
// and the fireball (rv2_frame), then scaled by the camera exposure like the lead's unshaded effects.
//   K_THERMAL (1) smoke from the lit faces during the thermal pulse (G&D 7.28: the front of the Annie
//       house "became covered with a thick black smoke" and it "ceased" within ~2 s, before the blast):
//       COLOR = (width m, object height m, floor(100 albedo) + intensity 0..0.999, peak psi), CUSTOM =
//       (onset s, end of the pulse s, shock arrival s). Painted wood smokes white-grey, tar black. The
//       front tears it away downwind.
//   K_COLUMN (2) smoke plume of one burning object (or of a cell of burning plants): COLOR = (base
//       radius m, max height m, vegetation share, psi), CUSTOM = (fire start s, fuel weight, shock
//       arrival s). Rising curls drift sideways, shear at different heights and
//       scatter light at their edges. Separate volumes light the base.
//   K_POPCORN (3) siliceous sand "popcorning" (G&D T 7.40): a turbulent dust skin 0.5-2 m thick over
//       the ground during the pulse; COLOR = (width m, height scale, intensity, 0), CUSTOM = (onset s,
//       t2, shock arrival s).
//   K_DUST (4) staggered dust at structural failure and again at impact.
//       COLOR = (width m, height m, intensity,
//       psi), CUSTOM = (onset s, material 0 wood / 1 masonry / 2 metal, shock arrival s).
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled, fog_disabled;

#include "res://shaders/terrain_common.gdshaderinc"
#include "res://shaders/atmos.gdshaderinc"
#include "res://shaders/range_v2_common.gdshaderinc"

global uniform vec4 g_sun_light;
global uniform vec4 g_ambient;
global uniform float g_night;

uniform vec3 wind = vec3(2.5, 0.0, -1.5);     // ambient wind (m/s), the cloud drift of the bomb profile
// thermal fluence at a distance d (m): th_q.x exp(-th_q.y (d/1000)^0.44) / d^2 cal/cm2 (BlastPhysics)
uniform vec2 th_q = vec2(0.0, 0.19);
uniform float fx_hidden = 0.0;
// Isolate a visual family without changing world state, unrelated particles or layout.
uniform int v3_skip_kind = 0;
uniform sampler3D turbulence : filter_linear, repeat_enable;
uniform sampler3D cells : filter_linear, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;

const int K_THERMAL = 1;
const int K_COLUMN = 2;
const int K_POPCORN = 3;
const int K_DUST = 4;

varying float v_a;
varying float v_h;
varying float v_fire;
varying vec2 v_uv;
varying vec3 v_wp;
varying float v_seed;
varying flat int v_kind;
varying float v_size;
varying float v_veg;
varying float v_heat;
varying float v_time;
varying float v_alb;          // smoke albedo (thermal smoke), or the dust material
varying float v_lean;         // per-plume seed values (columns)

void vertex() {
	vec4 ic = INSTANCE_CUSTOM;
	vec4 cd = COLOR;
	float age = g_blast_age;
	int kind = int(floor(ic.w + 1e-3));
	float seed = fract(ic.w);
	vec3 o = MODEL_MATRIX[3].xyz;
	v_kind = kind;
	v_seed = seed;
	v_a = 0.0;
	v_fire = 0.0;
	v_h = 0.0;
	v_size = 1.0;
	v_uv = UV;
	v_veg = 0.0;
	v_heat = 0.0;
	v_time = age - ic.x;
	v_alb = 0.1;
	v_lean = 0.0;
	vec3 wpos = o;
	vec3 right = normalize(vec3(INV_VIEW_MATRIX[0].x, 0.0, INV_VIEW_MATRIX[0].z) + vec3(1e-5, 0.0, 0.0));
	vec3 wd = o - burst_pos;
	vec3 push = length(wd.xz) > 0.1 ? normalize(vec3(wd.x, 0.0, wd.z)) : vec3(1.0, 0.0, 0.0);
	vec3 wdir = length(wind.xz) > 0.01 ? normalize(vec3(wind.x, 0.0, wind.z)) : vec3(1.0, 0.0, 0.0);
	float wsp = length(wind.xz);
	if (age >= 0.0 && fx_hidden < 0.5 && kind != v3_skip_kind) {
		if (kind == K_THERMAL) {
			float t_on = ic.x;
			float t_off = ic.y;
			float arr = ic.z;
			float width = cd.r;
			float hgt = max(cd.g, 1.5);
			float I = fract(cd.b);
			v_alb = floor(cd.b) / 100.0;
			float psi = cd.a;
			float ti = age - t_on;
			if (ti > 0.0 && age < arr + 0.5 && age - t_off < 7.0) {
				float dur = max(t_off - t_on, 0.05);
				float grow = sat(ti / (dur + 1.2));
				float H = min(hgt * (0.6 + 0.9 * grow) + 2.5 * ti, hgt * 2.6 + 10.0);
				float y = UV.y * H;
				float w = width * (0.85 + 0.45 * UV.y * UV.y + 0.15 * grow);
				vec3 drift = wdir * (y * y / max(H, 1.0)) * 0.15 * (0.4 + wsp * 0.2);
				float e = sat(ti / (0.08 * dur + 0.03)) * exp(-max(age - t_off, 0.0) / (0.7 + 0.5 * dur));
				float tb = age - arr;
				float fade = 1.0;
				if (tb > 0.0) {
					// the front tears the smoke off and mixes it into its own dust
					drift += push * min(peak_wind(psi) * 0.4 * tb, 120.0) * (0.3 + 0.7 * UV.y);
					fade = 1.0 - sat(tb / 0.45);
				}
				wpos = o + right * (UV.x - 0.5) * w + vec3(0.0, y - 0.15 * hgt * (1.0 - UV.y), 0.0) + drift;
				v_h = y;
				v_size = max(width, 2.0);
				v_a = I * e * fade * 0.51;
				v_heat = exp(-max(age - t_off, 0.0) / 0.6);
			}
		} else if (kind == K_COLUMN) {
			float ti = age - ic.x;
			float hmax = cd.g;
			float r0 = cd.r;
			float brush = cd.b;
			float a = fract(seed * 7.31 + 0.13);
			float b = fract(seed * 13.7 + 0.71);
			float c = fract(seed * 3.97 + 0.37);
			v_lean = b;
			v_veg = brush;
			if (ti > 0.0 && (brush < 0.5 || ti < 40.0)) {
				float rise = 1.65 + 0.42 * sqrt(max(ic.y, 0.1)) + a * 0.8;
				float H = hmax * (1.0 - exp(-rise * ti / hmax));
				float y = UV.y * H;
				float s = y / max(r0, 0.42);
				// Widen the column from the root, curling it across the wind as
				// well as along it. Material near the top is older and diffuses.
				float advect = ti - y / rise;
				float wave = sin(advect * (0.62 + 0.4 * a) + seed * 12.5);
				float w = (r0 * 2.62 + y * (0.51 + a * 0.31)) * (0.97 + 0.17 * wave);
				vec3 lateral = vec3(-wdir.z, 0.0, wdir.x);
				float lift = smoothstep(0.0, 9.0 + 5.0 * b, s);
				float bend = y * (0.11 + 0.31 * lift) / rise * (0.72 + a * 0.45);
				vec3 drift = wind * bend;
				drift += lateral * (b - 0.5) * 0.21 * y;
				drift += lateral * sin(0.59 * advect + 8.0 * c) * w * 0.071 * lift;
				drift += wdir * wave * w * 0.046 * lift;
				wpos = o + right * (UV.x - 0.5) * w + vec3(0.0, y - 0.1, 0.0) + drift;
				v_h = y;
				v_size = r0;
				float fade = brush > 0.5 ? 1.0 - smoothstep(9.0, 40.0, ti)
					: 1.0 - 0.58 * smoothstep(160.0, 900.0, ti);
				float swept = 1.0;
				if (ic.x < ic.z && age > ic.z) {
					float since = age - ic.z;
					swept = 1.0 - smoothstep(0.0, 0.2, since) * exp(-since * 0.62);
					wpos += push * min(since * 6.0, 6.0) * exp(-since * 0.5) * lift;
				}
				v_a = fade * swept * smoothstep(0.0, 2.1, ti) * (0.69 + 0.26 * b);
				v_fire = fade * swept * smoothstep(0.0, 1.5, ti);
			}
		} else if (kind == K_DUST) {
			float t_on = ic.x;
			float arr = ic.z;
			float width = cd.r;
			float hgt = max(cd.g, 2.0);
			float I = cd.b;
			float psi = cd.a;
			float ti = age - t_on;
			v_alb = ic.y;
			if (ti > 0.0) {
				float g = rendered_ground(o.xz);
				float u = peak_wind(psi);
				float tp = positive_phase(max(psi, 0.5));
				// the burst: as wide as the house at once, growing and rising slowly
				float gw = 1.0 - exp(-ti / 0.25);
				float H = hgt * (0.24 + 0.81 * gw) + 0.42 * ti;
				float y = UV.y * H;
				float w = width * (0.51 + 0.8 * gw) + 1.21 * ti + 0.13 * y;
				// carried downwind by the blast wind, later by the ambient wind
				float D = min(u * tp * 0.21 * (1.0 - exp(-ti / tp)), 22.0);
				vec3 drift = push * D * (0.14 + 0.47 * UV.y) + wind * max(ti - tp, 0.0) * 0.38;
				drift += vec3(-push.z, 0.0, push.x) * (seed - 0.5) * gw * width * 0.65;
				wpos = vec3(o.x, g, o.z) + right * (UV.x - 0.5) * w + vec3(0.0, y - 0.3, 0.0) + drift;
				v_h = y;
				v_size = max(width, 2.0);
				v_a = I * smoothstep(0.0, 0.19, ti) * exp(-max(ti - 1.3, 0.0) / 2.2);
				v_heat = exp(-ti / 0.5);
			}
		} else if (kind == K_POPCORN) {
			float t_on = ic.x;
			float arr = ic.z;
			float width = cd.r;
			float I = cd.b;
			float ti = age - t_on;
			if (ti > 0.0) {
				float g = rendered_ground(o.xz);
				// a turbulent skin 0.5-2 m thick (G&D: the sand "explodes" and hangs low)
				float H = (0.5 + 1.5 * sat(ti / 1.0)) * cd.g;
				float y = UV.y * H;
				float tb = age - arr;
				vec3 drift = wdir * min(wsp * ti * 0.3, 20.0);
				wpos = vec3(o.x, g, o.z) + right * (UV.x - 0.5) * width + vec3(0.0, y - 0.4, 0.0) + drift;
				v_h = y;
				v_size = width;
				v_a = I * sat(ti / 0.12) * exp(-max(ti - 1.5, 0.0) / 6.0) * (1.0 - sat(tb / 0.35));
				v_heat = exp(-ti / 0.8);
			}
		}
	}
	// A near-intersection fade also avoids projecting a broad distant
	// vegetation cell over a close street camera.
	float clearance = v_kind == K_COLUMN ? max(v_size * 1.6, 0.7) : min(10.0, v_size * 0.34);
	v_a *= smoothstep(clearance, clearance * 2.8 + 0.05, length(o - CAMERA_POSITION_WORLD));
	if (v_a <= 0.002) {
		wpos = o;      // zero-area strip: nothing drawn
	}
	VERTEX = wpos - o;
	v_wp = wpos;
}

// Samples of two seamless 3D fields shared with the volume renderer.
// The slow field warps the faster one, bringing scalloped edges to the plume.
vec3 curl_noise(vec3 p) {
	float warp = textureLod(turbulence, p * 0.67, 0.0).r - 0.52;
	vec3 q = p + vec3(0.21, 0.16, -0.15) * warp;
	float lobe = textureLod(cells, q, 0.0).r;
	float fine = textureLod(turbulence, q * 2.37, 0.0).r;
	float density = 0.63 * lobe + 0.37 * fine + 0.24 * warp;
	float above = textureLod(cells, q + g_sun_dir * 0.048, 0.0).r;
	return vec3(density, sat(0.52 + 1.7 * (lobe - above)), fine);
}

void fragment() {
	float age = max(g_blast_age, 0.0);
	vec2 uv = v_uv;
	float xs = (uv.x - 0.5) * 2.0;
	// a scattering medium lit by the sky (greyed: thick smoke sees the ground and the sky alike) and
	// the sun, as radiance per unit albedo, plus the fireball's thermal flash (range_v2.gd rv2_frame)
	vec3 sky = g_ambient.rgb * g_ambient.w;
	sky = mix(vec3(dot(sky, vec3(0.3, 0.4, 0.3))), sky, 0.5);
	vec3 lit = sky * 0.9 + g_sun_light.rgb * max(g_sun_dir.y, 0.0) * 0.55;
	vec4 fr0 = texelFetch(rv2_frame, ivec2(0, 0), 0);
	if (fr0.a > 0.0) {
		vec3 fc = texelFetch(rv2_frame, ivec2(2, 0), 0).xyz;
		float d = max(length(fc - v_wp), 1.0);
		float q = th_q.x * exp(-th_q.y * pow(d / 1000.0, 0.44)) / (d * d);
		lit += fr0.rgb * fr0.a * q * SUN_E * 0.5;
	}
	vec3 col;
	vec3 emis = vec3(0.0);
	float a;
	vec3 sequence = vec3(v_seed * 2.41, v_seed * 8.33, v_seed * 5.73);
	float age_local = max(v_time, 0.0);
	if (v_kind == K_THERMAL) {
		float scale = max(v_size * 0.4, 1.0);
		vec3 tex = vec3(uv.x * 0.99, v_h / scale * 0.38 - age_local * 0.4, age_local * 0.08);
		vec3 n = curl_noise(sequence + tex);
		float edge = 1.0 - smoothstep(0.16, 0.99, abs(xs) + (0.5 - n.x) * 1.03);
		float top = 1.0 - smoothstep(0.28, 1.0, uv.y + (0.5 - n.x) * 0.3);
		a = edge * top * smoothstep(0.17, 0.76, n.x) * v_a;
		col = mix(vec3(v_alb), vec3(0.42), 0.29) * vec3(1.0, 0.97, 0.93) * lit * (0.65 + 0.68 * n.y);
		emis = vec3(0.57, 0.19, 0.04) * v_heat * exp(-v_h / 1.2);
	} else if (v_kind == K_POPCORN) {
		vec3 tex = vec3(uv.x * 2.6, uv.y * 0.61 - age_local * 0.19, age_local * 0.1);
		vec3 n = curl_noise(sequence + tex);
		float edge = 1.0 - smoothstep(0.45, 0.98, abs(xs) + (n.z - 0.5) * 0.46);
		float top = 1.0 - smoothstep(0.05, 0.97, uv.y + (n.z - 0.5) * 0.8);
		a = edge * top * smoothstep(0.04, 0.74, n.x) * v_a * 0.53;
		col = vec3(0.62, 0.55, 0.44) * lit * (0.81 + 0.38 * n.y);
		emis = vec3(1.0, 0.9, 0.75) * v_heat * smoothstep(0.75, 0.95, n.z) * 1.5;
	} else if (v_kind == K_DUST) {
		float scale = max(v_size * 0.35, 1.0);
		vec3 tex = vec3(uv.x * 0.93, v_h / scale * 0.39 - age_local * 0.091, age_local * 0.12);
		vec3 n = curl_noise(sequence + tex);
		float edge = 1.0 - smoothstep(0.18, 0.94, abs(xs) + (0.5 - n.x) * 1.15);
		float top = 1.0 - smoothstep(0.14, 0.97, uv.y + (0.5 - n.x) * 0.74);
		float puff = smoothstep(0.14, 0.66, n.x);
		a = edge * top * (0.27 + 0.68 * puff) * v_a;
		vec3 dc = v_alb < 0.5 ? vec3(0.43, 0.37, 0.31) : (v_alb < 1.5 ? vec3(0.54, 0.51, 0.44) : vec3(0.36, 0.34, 0.31));
		// Light grazes the loose, upper edges while the base gathers a
		// darker layer around the footings. The last wisps go transparent.
		float low = 1.0 - smoothstep(0.0,0.44,uv.y);
		float rim = smoothstep(0.42,0.86,n.y+0.19*uv.y-0.18*puff);
		float settle = smoothstep(0.45,3.87,age_local);
		a *= mix(1.09,0.49+0.63*low,settle);
		col = dc * lit * (0.62 + 0.43*n.y + 0.35*rim) * (1.0-0.35*low);
		col += vec3(0.011,0.014,0.023)*g_night*(0.3 + 0.71*rim);
	} else {
		float z = v_h / max(v_size, 0.4);
		// Match the vertical noise scale to the expanding cross-section.
		// Older curls spread into broad lobes instead of repeated ribbons.
		float height_term = log(1.0 + z * 0.267);
		float speed = 0.096 + v_lean * 0.038;
		vec3 tex = vec3(xs * 0.37, height_term * 0.81 - age_local * speed, 0.042 * age_local);
		vec3 n = curl_noise(sequence + tex);
		float edge = 1.0 - smoothstep(0.17, 0.95, abs(xs) + (0.5 - n.x) * 1.13);
		float top = 1.0 - smoothstep(0.53, 1.0, uv.y + (0.5 - n.x) * 0.54);
		float bottom = smoothstep(0.03, 1.26, z);
		float puff = smoothstep(0.11, 0.69, n.x);
		float dil = 1.0 - 0.56 * smoothstep(0.2, 1.0, uv.y);
		a = edge * top * bottom * dil * puff * v_a * mix(1.11, 0.54, v_veg);
		vec3 base = mix(vec3(0.115, 0.108, 0.099), vec3(0.27, 0.25, 0.22), v_veg);
		base = mix(base, vec3(0.34, 0.32, 0.30), 0.44 * uv.y + 0.21 * (1.0 - puff));
		float silver = 0.13 * n.y * smoothstep(0.35, 0.85, abs(xs));
		col = (base * (0.44 + 0.93 * n.y) + silver) * lit;
		float glow = v_fire * exp(-z * 0.67);
		float pulse = 0.78 + 0.22 * sin(age * 5.0 + v_seed * 41.0) * sin(age * 3.3 + xs * 4.0);
		emis = vec3(1.0, 0.28, 0.045) * glow * pulse * 1.27 * (0.54 + 0.64 * puff);
	}
	// Noise can vary along each edge. Every edge must still fade completely.
	a *= (1.0 - smoothstep(0.81, 0.995, abs(xs))) * (1.0 - smoothstep(0.87, 0.998, uv.y));
	a *= smoothstep(0.0, 0.054, uv.y);
	// soft intersection with the ground and the objects
	float zd = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	vec4 sv = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, zd, 1.0);
	float scene_d = -sv.z / max(sv.w, 1e-8);
	a *= sat((scene_d + VERTEX.z) / clamp(v_size * 0.25, 0.8, 4.0));
	vec4 fog = atm_fog(CAMERA_POSITION_WORLD, v_wp);
	ALBEDO = mix((col + emis) * g_exposure, fog.rgb, fog.a);
	ALPHA = sat(a);
}

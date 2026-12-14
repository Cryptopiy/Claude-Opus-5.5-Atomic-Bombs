// Range v2 additive sprites (rv2_fx.gd): night lights and electric arcs, every state a pure function of
// g_blast_age (only the beacon blink and the lamp shimmer before the detonation run on the ambient
// clock). Each instance is a camera-facing quad, never smaller than a few pixels, so the lights of a
// town 10 km away still read through the binoculars and go out ring by ring as the front passes.
//
// Instance data: origin = world position (height above the exact ground; moved onto the rendered
// clipmap ground), COLOR = (r, g, b, size m), INSTANCE_CUSTOM.w = kind + seed * 0.999.
//   G_LAMP (1) street lamp / canopy light: CUSTOM = (off s, intensity, light height)
//   G_BEACON (2) red obstruction light on a tall structure: CUSTOM = (off s, intensity, blink period s)
//   G_WINDOWS (3) lit windows of a building, for distant views only: CUSTOM = (off s, intensity)
//   G_ARC (4) arc on a power line as the front snaps it: a jagged blue-white arc across the crossarm
//       for 50-150 ms (re-struck once or twice), a small core glow, sparks falling from it;
//       CUSTOM = (arc time s, intensity)
//   G_CINDER (5) isolated embers carried above a local fire, CUSTOM =
//       (start s, source height, lifetime s). Visible flames are separate 3D volumes.
// Radiances (lamps calibrated at the night exposure, NIGHT_EXP) are scaled by the camera exposure, so
// the lights dim with the eye's adaptation to the flash like the lit windows do.
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, shadows_disabled, fog_disabled;

#include "res://shaders/terrain_common.gdshaderinc"
#include "res://shaders/atmos.gdshaderinc"
#include "res://shaders/range_v2_common.gdshaderinc"

global uniform float g_night;

uniform float ambient_time = -1.0;
uniform float fx_hidden = 0.0;
uniform float gain = 1.0;
const float NIGHT_EXP = 3.2;    // environment_ctl.gd night exposure: the lamps were tuned at it

const int G_LAMP = 1;
const int G_BEACON = 2;
const int G_WINDOWS = 3;
const int G_ARC = 4;
const int G_CINDER = 5;
uniform vec3 wind = vec3(2.5, 0.0, -1.5);

varying vec3 v_col;
varying vec2 v_q;
varying flat int v_kind;
varying float v_seed;
varying vec3 v_wp;
varying float v_core;
varying float v_t;
varying vec4 v_beam; // horizontal offset, drop, suspension height, wind time

float light_alive(float age, float off, float seed) {
	if (age < 0.0) {
		return 1.0;
	}
	if (age >= off) {
		return 0.0;
	}
	float on = 1.0;
	if (age < 0.3) {
		on = 0.35 + 0.65 * step(0.45, fract(sin(floor(age * 40.0) * 12.9898 + seed * 78.233) * 43758.5453));
	}
	if (age > off - 0.02) {
		on *= step(0.4, fract((off - age) * 230.0 + seed * 3.1));
	}
	return on;
}

void vertex() {
	vec4 ic = INSTANCE_CUSTOM;
	vec4 cd = COLOR;
	int kind = int(floor(ic.w + 1e-3));
	float seed = fract(ic.w);
	float age = g_blast_age;
	float tw = ambient_time >= 0.0 ? ambient_time : TIME;
	vec3 o = MODEL_MATRIX[3].xyz;
	o.y += rendered_ground(o.xz) - ground_exact(o.xz);
	float lights_on = max(sat(g_night * 3.0), smoothstep(0.09, 0.02, g_sun_dir.y));
	float I = 0.0;
	float size = cd.a;
	float min_px = 2.0;
	float core = 0.35;
	vec3 col = cd.rgb;
	// pulled toward the camera so the sprite is not hidden by its own lamp / mast (a little) or building
	float pull = 0.0;
	float dist = length(o - CAMERA_POSITION_WORLD);
	// metres per pixel at the light
	float px = 2.0 * dist / max(abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y, 1.0);
	v_t = 0.0;
	if (fx_hidden < 0.5) {
		if (kind == G_LAMP) {
			I = ic.y * light_alive(age, ic.x, seed) * lights_on * (0.975 + 0.025 * sin(tw * 9.0 + seed * 20.0)) * 7.3;
			// A small incandescent core, edged by warm scattering in the dust.
			if (col.r > col.b) {
				col *= vec3(1.0, 0.57, 0.25);
			}
			size *= 2.15;
			min_px = 2.5;
		} else if (kind == G_BEACON) {
			float t = age >= 0.0 ? age : tw;
			float ph = fract(t / max(ic.z, 0.3) + seed);
			float blink = smoothstep(0.0, 0.04, ph) * (1.0 - smoothstep(0.36, 0.44, ph));
			I = ic.y * blink * light_alive(age, ic.x, seed) * lights_on * 14.0;
			size *= 2.0;
			min_px = 2.2;
		} else if (kind == G_WINDOWS) {
			// a point of light for the whole lit building, once its windows are smaller than a pixel (close
			// up the windows themselves glow). Its light matches theirs: ~0.35 x n_glass in units of the
			// window emission (li 2.6 x v_win, 55 % of the windows lit, half of them facing the camera)
			I = ic.y * light_alive(age, ic.x, seed) * lights_on * smoothstep(0.35, 1.1, px) * 14.0;
			size *= 0.3;
			min_px = 2.0;
			core = 0.6;
			// from the middle of the building to its face toward the camera
			pull = cd.a * 1.1;
		} else if (kind == G_ARC) {
			// the arc lives 50-150 ms (by seed); a second strike 120-250 ms later on half the poles
			float t = age - ic.x;
			float dur = 0.05 + 0.1 * seed;
			float t2s = 0.12 + 0.13 * fract(seed * 7.7);
			float f = 0.0;
			if (t > 0.0) {
				f = smoothstep(0.0, 0.004, t) * (1.0 - smoothstep(dur * 0.6, dur, t));
				float tr = t - t2s;
				f += step(0.5, fract(seed * 3.3)) * 0.8 * smoothstep(0.0, 0.004, tr) * (1.0 - smoothstep(dur * 0.4, dur * 0.7, tr));
				// sparks keep falling for ~0.6 s
				f = max(f, 0.06 * step(0.0, t) * (1.0 - smoothstep(0.3, 0.6, t)));
			}
			I = ic.y * f * 30.0;
			size = 3.2;
			min_px = 3.0;
			core = 0.2;
			v_t = t;
		} else if (kind == G_CINDER) {
			float elapsed = age - ic.x;
			float h = ic.y;
			float period = 1.1 + 1.2 * seed;
			float phase = elapsed / period + seed * 1.93;
			float t = fract(phase);
			float cycle = floor(phase);
			float s = fract(0.517 * cycle + seed * 7.31);
			float a = 6.283 * (s + t * (0.25 + 0.2 * seed));
			vec2 wobble = vec2(cos(a), sin(a));
			o.xz += wobble * h * (0.16 + 0.19 * s + t * 0.13) + wind.xz * (t * t * period * 0.32);
			o.y += h * (0.12 + (t * 2.0 - t * t * 0.6) * (0.75 + 0.8 * s));
			float fade = ic.z > 0.0 ? 1.0 - smoothstep(ic.z * 0.42, ic.z, elapsed) : 1.0;
			I = 13.0 * smoothstep(0.0, 0.5, elapsed) * fade * smoothstep(0.03, 0.13, t)
				* (1.0 - smoothstep(0.57, 0.94, t)) * (1.0 - smoothstep(65.0, 170.0, dist));
			min_px = 0.9;
			core = 0.6;
			v_t = t;
		}
	}
	// never smaller than min_px on screen
	float r = max(size * 0.5, 0.5 * min_px * px);
	// a sprite drawn bigger than the light keeps its energy: dimmer per pixel
	I *= min(1.0, pow(size * 0.5 / r, 2.0) * 0.85 + 0.15);
	vec3 cam_r = INV_VIEW_MATRIX[0].xyz;
	vec3 cam_u = INV_VIEW_MATRIX[1].xyz;
	vec2 q = UV * 2.0 - 1.0;
	// The shaft and the filament share a clock, point and draw call.
	// Only nearby downward-facing lamps get a larger footprint.
	float height = kind == G_LAMP ? ic.z : 0.0;
	float soft = (1.0-smoothstep(275.0,590.0,dist)) * (1.0-smoothstep(0.37,0.72,abs(cam_u.y-1.0)));
	float span = max(r, height*soft*1.12);
	vec3 rel = (cam_r * q.x + cam_u * q.y) * span;
	vec3 wpos = o + rel;
	v_beam = vec4(q.x*span,-rel.y,height*soft,age < 0.0 ? tw : age);
	q *= span / max(r, 0.00001);
	if (kind == G_CINDER) {
		wpos += cam_u * q.y * r * (0.9 + v_t) + cam_r * q.y * r * (seed - 0.5);
	} else {
		wpos += normalize(CAMERA_POSITION_WORLD - o) * (pull > 0.0 ? pull : min(r, 2.0));
	}
	if (I <= 1e-4) {
		wpos = o;
	}
	VERTEX = wpos - MODEL_MATRIX[3].xyz;
	v_col = col * I;
	v_q = q;
	v_kind = kind;
	v_seed = seed;
	v_wp = wpos;
	v_core = core;
}

float gh(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float gn(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(gh(i), gh(i + vec2(1.0, 0.0)), u.x), mix(gh(i + vec2(0.0, 1.0)), gh(i + vec2(1.0, 1.0)), u.x), u.y);
}

void fragment() {
	float d = length(v_q);
	float k;
	vec3 tint = vec3(1.0);
	if (v_kind == G_CINDER) {
		k = exp(-d * d * 6.0) * (1.0 - smoothstep(0.75, 1.0, d));
		tint = mix(vec3(1.0), vec3(0.73, 0.31, 0.06), v_t);
	} else {
		float shaft = 0.0;
		if (v_kind == G_LAMP && v_beam.z > 0.2 && v_beam.y > 0.0) {
			// Soft radial extinction and suspended dust, down to the road.
			float h = v_beam.y / v_beam.z;
			float x = v_beam.x / (0.25 + 0.65*v_beam.y);
			float cloud = gn(vec2(v_beam.x*0.68 - v_beam.w*0.39, v_beam.y*1.28 + 52.0*v_seed));
			float cone = exp(-x*x*2.1) * (1.0-smoothstep(0.72,1.05,abs(x)));
			float spread = exp(-0.73*v_beam.y) + 0.058;
			shaft = cone*spread*(0.008 + 0.009*cloud)*smoothstep(0.0,0.05,h)*(1.0-smoothstep(0.86,1.06,h));
			shaft *= smoothstep(0.4,3.0,v_beam.z);
		}
		if (d > 1.0 && shaft < 0.000006) {
			discard;
		}
		float g = exp(-d * d * 4.5) * (1.0 - smoothstep(0.85, 1.0, d));
		float c = exp(-d * d / (v_core * v_core * 0.25));
		k = 0.45 * g + c;
		if (v_kind == G_LAMP) {
			float bulb = exp(-dot(v_q*vec2(1.0,2.1),v_q*vec2(1.0,2.1))*46.0);
			k = 0.068*g + 0.42*c + 1.48*bulb + shaft;
		}
		if (v_kind == G_ARC) {
			// a jagged arc across the crossarm (re-drawn every ~15 ms), a small core, falling sparks
			float st = floor(max(v_t, 0.0) / 0.015);
			float x = v_q.x;
			float yl = 0.35 + (gn(vec2(x * 4.0 + st * 3.7, v_seed * 40.0)) - 0.5) * 0.35 + (gn(vec2(x * 11.0 - st * 1.3, v_seed * 13.0)) - 0.5) * 0.15;
			float on = v_t < 0.16 ? 1.0 : 0.0;
			float arc = exp(-abs(v_q.y - yl) / 0.018) * (1.0 - smoothstep(0.55, 0.75, abs(x))) * on;
			float core = exp(-dot(v_q - vec2(0.0, 0.35), v_q - vec2(0.0, 0.35)) / 0.02) * on;
			float sp = 0.0;
			for (int i = 0; i < 6; i++) {
				float fi = float(i);
				float vx = (gh(vec2(fi, v_seed * 77.0)) - 0.5) * 1.2;
				float t = max(v_t - 0.01 * fi, 0.0);
				vec2 pp = vec2(vx * t * 2.0, 0.35 - 1.5 * t * t - 0.2 * t);
				sp += exp(-dot(v_q - pp, v_q - pp) / 0.0012) * step(0.0, v_t - 0.01 * fi) * (1.0 - smoothstep(0.35, 0.6, t));
			}
			k = arc * 2.0 + core * 1.2 + sp * 25.0;
		}
	}
	vec4 fog = atm_fog(CAMERA_POSITION_WORLD, v_wp);
	ALBEDO = v_col * tint * k * gain * g_exposure / NIGHT_EXP * (1.0 - fog.a);
}

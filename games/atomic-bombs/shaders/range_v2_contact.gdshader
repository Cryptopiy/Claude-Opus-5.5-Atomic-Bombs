// One thin projector per support. The receiver can be sand, pavement,
// gravel or a collapsed slab. The vehicle footprint moves with its chassis.
// COLOR = half footprint X/Z, yaw, shape with an optional vehicle slide.
// INSTANCE_CUSTOM = arrival, strength, ignition, damage state and seed.
shader_type spatial;
render_mode blend_mix, depth_draw_never, depth_test_disabled, cull_front, unshaded, shadows_disabled, fog_disabled;

#include "res://shaders/terrain_common.gdshaderinc"
#include "res://shaders/atmos.gdshaderinc"
#include "res://shaders/range_v2_common.gdshaderinc"

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform float fx_hidden = 0.0;

const int C_HOUSE = 1;
const int C_CAR = 2;
const int C_BUSH = 3;
const int C_STEPS = 4;
const int C_CYCLE = 5;

varying vec3 v_eye;
varying vec4 v_patch;
varying vec4 v_state;
varying vec2 v_weather;
varying flat int v_shape;

void vertex() {
	vec4 c = COLOR;
	vec4 i = INSTANCE_CUSTOM;
	vec3 start = MODEL_MATRIX[3].xyz;
	vec3 center = start;
	float t = g_blast_age - i.x;
	float seed = fract(i.w);
	int mode = int(floor(c.a));
	v_shape = mode;
	float major = max(c.x, c.y);
	float px = major * abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y / max(length(start - CAMERA_POSITION_WORLD), 0.15);
	float gain = smoothstep(2.15, 9.0, px);
	// The observation lot already has broad baked occlusion in the terrain.
	// Keep just the short penumbra at the edge of each foot there.
	if (mode != C_CAR && mode != C_CYCLE) {
		gain *= mix(0.48, 1.0, smoothstep(273.0, 290.0, length(start.xz)));
	}
	float settled = smoothstep(0.19, 1.53, t) * step(2.0, i.w);
	float burn = i.z < 0.0 ? 0.0 : smoothstep(0.62, 10.1, g_blast_age - i.z);
	if (mode == C_CAR && i.y > 1.5 && i.y < 999.0 && t > 0.0) {
		vec2 away = normalize(start.xz - burst_pos.xz + vec2(0.0001));
		float travel = min(3.0, 10.0 * fract(c.a) * dyn_q(i.y));
		center.xz += away * travel * (1.0 - exp(-t / 0.3)) * sat(t / 0.03);
	}
	if (i.y >= 999.0) {
		gain *= 1.0 - smoothstep(0.0, 0.4, t);
	}
	float co = cos(c.z);
	float si = sin(c.z);
	float lift_limit = clamp(0.22 + 0.031 * major, 0.23, 1.20);
	v_patch = vec4(c.xy, co, si);
	v_state = vec4(gain, seed, settled, burn);
	v_weather = vec2(lift_limit, t);
	if (gain > 0.003 && fx_hidden < 0.5) {
		center.y = rendered_ground(center.xz);
		vec2 box = VERTEX.xz * (c.xy * 1.48 + vec2(0.49));
		VERTEX = vec3(co * box.x + si * box.y, VERTEX.y * (0.18 + lift_limit), co * box.y - si * box.x);
		VERTEX += center - start;
	} else {
		VERTEX = vec3(0.0);
	}
	v_eye = CAMERA_POSITION_WORLD - center;
}

float perimeter(vec2 xz, vec2 h, float radius) {
	vec2 d = abs(xz) - h + radius;
	return min(max(d.x, d.y), 0.0) + length(max(d, vec2(0.0))) - radius;
}

float grain(vec2 p) {
	vec3 k = fract(vec3(p.x, p.y, p.x) * vec3(0.1031, 0.1030, 0.0973));
	k += dot(k, k.yzx + vec3(33.33));
	return fract((k.x + k.y) * k.z);
}

float grit(vec2 p) {
	vec2 c = floor(p);
	vec2 u = fract(p);
	u *= u * (3.0 - 2.0 * u);
	return mix(mix(grain(c), grain(c + vec2(1.0, 0.0)), u.x),
		mix(grain(c + vec2(0.0, 1.0)), grain(c + vec2(1.0)), u.x), u.y);
}

void fragment() {
	float z = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	vec4 depth = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, z, 1.0);
	// Subtract the origin before adding view-space depth. The last few
	// millimetres matter at the foot of the stairs on a distant lot.
	vec3 local = mat3(INV_VIEW_MATRIX) * (depth.xyz / max(1e-8, depth.w)) + v_eye;
	vec2 xz = vec2(local.x * v_patch.z - local.z * v_patch.w, local.z * v_patch.z + local.x * v_patch.w);
	vec2 half_size = v_patch.xy;
	float gap = 1.0 - smoothstep(0.074, v_weather.x, abs(local.y - 0.012));
	// Contact belongs on the receiver below the tyres and the porch. Avoid
	// black paint on the walls of the foundation or the faces of the rims.
	vec3 facing = cross(dFdx(local), dFdy(local));
	float slope = abs(facing.y) / max(length(facing), 0.00000001);
	gap *= smoothstep(0.21, 0.81, slope);
	if (gap < 0.001) {
		discard;
	}
	vec2 uv = xz / max(half_size, vec2(0.035));
	float seed = v_state.y;
	float damaged = v_state.z;
	float burnt = v_state.w;
	float shade = 0.0;
	if (v_shape == C_CAR) {
		float edge = perimeter(xz, half_size * vec2(0.85, 0.90), 0.23);
		float h = 1.0 - smoothstep(-0.49, 0.53, edge);
		// Four tight spots directly beneath the tyres inside a much softer
		// penumbra cast by the floor and wheel wells.
		vec2 wheel_pair = (abs(uv - vec2(0.0, 0.056)) - vec2(0.81, 0.548)) * half_size;
		float wheel = length(wheel_pair * vec2(0.94, 0.69));
		float tyre = 1.0 - smoothstep(0.023, 0.31, wheel);
		shade = (0.49 * h + 0.41 * tyre) * (1.0 - 0.84 * damaged);
	} else if (v_shape == C_HOUSE || v_shape == C_STEPS) {
		float edge = perimeter(xz, half_size, 0.145);
		float sill = 1.0 - smoothstep(-0.047, 0.36, edge);
		float soft = 1.0 - smoothstep(-0.26, 0.88, edge);
		shade = (0.30 * sill + 0.16 * soft) * (1.0 - 0.49 * damaged);
	} else if (v_shape == C_CYCLE) {
		float axle = length((abs(xz) - vec2(0.546, 0.0)) * vec2(0.69, 1.0));
		shade = 0.65 * (1.0 - smoothstep(0.021, 0.118, axle)) + 0.16 * (1.0 - smoothstep(0.12, 1.3, length(uv)));
		shade *= 1.0 - 0.87 * smoothstep(0.0, 0.26, v_weather.y) * damaged;
	} else {
		float r = length(uv);
		shade = 0.31 * (1.0 - smoothstep(0.08, 1.15, r));
		shade += 0.33 * (1.0 - smoothstep(0.09, 0.53, r));
		if (v_shape == C_BUSH) {
			shade *= 0.8 - 0.46 * damaged;
		}
	}
	if ((burnt > 0.002 || damaged > 0.002) && v_shape <= C_STEPS) {
		// A feathered, irregular stain remains when the material has gone.
		vec2 p = xz * 1.59 + vec2(43.1, -49.0) * seed;
		float n = 0.67 * grit(p) + 0.33 * grit(p * 4.65);
		float wreck = v_shape == C_HOUSE ? damaged : 0.0;
		float scale = max(wreck, burnt);
		vec2 a = abs(uv);
		a *= a;
		float r = sqrt(length(a)) + 0.56 * (n - 0.54);
		float soot = (1.0 - smoothstep(0.07 + 0.62 * scale, 0.63 + 0.63 * scale, r)) * (0.73 + 0.44 * n);
		shade += (1.0 - shade) * (0.49 * burnt + 0.33 * wreck) * soot;
	}
	ALBEDO = vec3(0.0027, 0.0019, 0.0013);
	ALPHA = clamp(shade * gap * v_state.x, 0.0, 0.87);
}

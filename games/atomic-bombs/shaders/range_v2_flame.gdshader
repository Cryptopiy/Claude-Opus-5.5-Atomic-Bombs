// Small, bounded fires in a room, a wreck or a plant. Each box is in world
// space. March from its front face to the scene depth or exit, so fragments
// can run between planks and behind metalwork in every camera.
// COLOR = half footprint X, height, half footprint Z, gain.
// CUSTOM = start time, lifetime (zero for persistent fires), seed, variation.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, unshaded, shadows_disabled, fog_disabled;

#include "res://shaders/terrain_common.gdshaderinc"
#include "res://shaders/atmos.gdshaderinc"
#include "res://shaders/range_v2_common.gdshaderinc"

uniform sampler3D turbulence : filter_linear, repeat_enable;
uniform sampler3D cells : filter_linear, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec3 wind = vec3(2.5, 0.0, -1.5);
uniform float fx_hidden = 0.0;
uniform float gain = 1.0;

varying vec3 v_box;
varying vec3 v_eye;
varying vec3 v_half;
varying vec3 v_center;
varying vec4 v_state;
varying float v_pixels;

void vertex() {
	vec4 c = COLOR;
	vec4 i = INSTANCE_CUSTOM;
	float t = g_blast_age - i.x;
	float strength = smoothstep(0.0, mix(0.18, 1.2, i.w), t);
	if (i.y > 0.0) {
		strength *= 1.0 - smoothstep(i.y * 0.36, i.y, t);
	} else {
		strength *= 1.0 - 0.63 * smoothstep(130.0, 980.0, t);
	}
	vec3 origin = MODEL_MATRIX[3].xyz;
	float dist = length(CAMERA_POSITION_WORLD - origin);
	float px = 0.5 * abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y / max(dist, 0.01);
	v_pixels = c.g * px;
	strength *= smoothstep(0.42, 1.8, v_pixels) * smoothstep(1.35, 3.25, dist / c.r);
	v_box = VERTEX;
	v_half = max(vec3(c.r, c.g * 0.5 * (0.32 + 0.68 * strength), c.b), vec3(0.015));
	v_center = origin;
	if (strength > 0.002 && fx_hidden < 0.5) {
		v_center.y += rendered_ground(origin.xz) - ground_exact(origin.xz) + v_half.y - 0.033;
		VERTEX = v_box * v_half + (v_center - origin);
	} else {
		VERTEX = vec3(0.0);
	}
	v_eye = (CAMERA_POSITION_WORLD - v_center) / v_half;
	v_state = vec4(t, i.z, i.w, c.a * strength);
}

void fragment() {
	vec3 dir = normalize(v_box - v_eye);
	vec3 exit_d = (1.0 - v_box * sign(dir)) / max(abs(dir), vec3(0.00001));
	float travel = min(exit_d.x, min(exit_d.y, exit_d.z));
	float z = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	vec4 p_view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, z, 1.0);
	float scene_z = -p_view.z / max(p_view.w, 1e-8);
	float forward_scale = length(dir * v_half) * max(-VERTEX.z / length(VERTEX), 0.01);
	travel = min(travel, (scene_z + VERTEX.z) / max(forward_scale, 0.0001));
	if (travel <= 0.001) {
		discard;
	}
	float t = v_state.x;
	float seed = v_state.y;
	float flutter = v_state.z;
	float flow = t * (0.57 + flutter * 0.31);
	vec2 lean = wind.xz * (0.061 + flutter * 0.021);
	vec2 axis = vec2(cos(seed * 26.4), sin(seed * 26.4));
	float pulse = 0.5 + 0.5 * sin(t * (6.2 + 3.1 * flutter) + seed * 12.0);
	vec2 roots = axis * (0.17 + 0.14 * flutter + 0.047 * pulse);
	// A fixed phase along the ray keeps a paused or reversed shot stable.
	int steps = int(clamp(3.0 + v_pixels * 0.1, 4.0, 16.0));
	float stride = travel / float(steps);
	vec3 p = v_box + dir * (0.5 * stride);
	vec3 shift = vec3(seed * 3.19, seed * 6.14, seed * 2.03);
	vec3 sum = vec3(0.0);
	float trans = 1.0;
	for (int k = 0; k < steps; k++) {
		float y = p.y * 0.5 + 0.5;
		vec2 local = p.xz - lean * y * y;
		float side = 1.0 - smoothstep(0.77, 1.0, max(abs(p.x), abs(p.z)));
		if (side > 0.001) {
			// A slow rolling displacement, narrow rising columns and an
			// independently advected high-frequency sheet break up the edges.
			vec3 uvw = vec3(local.x, y - flow, local.y) * vec3(0.26, 0.46, 0.29) + shift;
			float roll = textureLod(turbulence, uvw, 0.0).r - 0.52;
			float spiral = textureLod(turbulence, uvw.zyx + 0.337, 0.0).r - 0.52;
			vec2 curl = vec2(roll, spiral) * mix(0.41, 0.96, y);
			uvw.xz += curl * 0.3;
			vec2 d = local + curl;
			// Two uneven, overlapping roots rise from separate points in the
			// same spill. Stretch and tear the tips independently as they rise.
			vec2 d1 = d - roots;
			vec2 d2 = d + roots * 1.15;
			float edge = min(dot(d1, d1) * 1.31, dot(d2, d2) * (1.43 + 0.38 * pulse));
			float core = textureLod(cells, uvw * vec3(1.69, 0.78, 1.61)
				+ vec3(0.0, -0.11 * flow, 0.0), 0.0).r;
			float wisps = textureLod(turbulence, uvw * 3.17 + vec3(0.0, -0.28 * flow, 0.0), 0.0).r;
			float fuel = 0.59 * core + 0.58 * roll + 0.37 * wisps + 0.065;
			// A thin orange boundary curls over a darker pocket. Keep the
			// fine structure out of remote fires where it would sparkle.
			float detail = smoothstep(33.0, 116.0, v_pixels);
			float tongue = 0.0;
			if (detail > 0.001) {
				vec3 sheets = uvw * vec3(4.68,2.53,4.82) + vec3(spiral,-flow*.21,roll)*.57;
				float torn = textureLod(cells, sheets, 0.0).r;
				tongue = (torn - 0.53 + 0.19*spiral)*detail;
				fuel += 0.29*tongue + (0.058*detail)*sin((core+0.27*roll)*14.2+1.75*wisps);
			}
			float heat = fuel - y * (0.71 - 0.058 * pulse) - edge * 0.81;
			float bottom = smoothstep(0.0, 0.115, y + 0.064 * roll - 0.19 * edge);
			float density = smoothstep(0.019, 0.31, heat) * side * bottom
				* (1.0 - smoothstep(0.62, 0.99, y)) * (1.0 - smoothstep(0.44, 0.91, edge));
			float opacity = 1.0 - exp(-density * stride * 3.19);
			// Dim orange fringes, much hotter yellow interiors and occasional
			// pale cores. Hollow spaces reveal the fire on the far side.
			vec3 light = mix(vec3(0.21, 0.012, 0.003), vec3(2.8, 0.34, 0.012),
				smoothstep(0.01, 0.2, heat));
			light = mix(light, vec3(6.1, 1.72, 0.08), smoothstep(0.22, 0.53, heat));
			light = mix(light, vec3(8.7, 4.20, 0.74), smoothstep(0.54, 0.77, heat));
			light *= mix(vec3(1.),vec3(1.,.68,.48),smoothstep(.0,.31,-tongue)*.87);
			sum += trans * opacity * light;
			trans *= 1.0 - opacity;
			if (trans < 0.014) {
				break;
			}
		}
		p += dir * stride;
	}
	float alpha = 1.0 - trans;
	if (alpha < 0.003) {
		discard;
	}
	vec4 fog = atm_fog(CAMERA_POSITION_WORLD, v_center);
	float exposure = g_exposure / (1.0 + 0.62 * g_exposure);
	ALBEDO = mix(sum * (exposure * gain * v_state.a / max(alpha, 0.01)), fog.rgb, fog.a);
	ALPHA = alpha * smoothstep(0.0, 0.35, v_state.a);
}

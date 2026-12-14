// Near sedan panes. Share the opaque pass's exact panel and fragment poses
// so the steering wheel, seats and street stay visible through actual glass.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, specular_schlick_ggx;

#define RV2_PANES
#include "res://shaders/range_v2_body.gdshaderinc"
#include "res://shaders/range_v2_weather.gdshaderinc"
#include "res://shaders/range_v2_coachwork.gdshaderinc"

void fragment() {
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 nw = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
	vec3 vdir = normalize(wp - CAMERA_POSITION_WORLD);
	vec3 refl = reflect(vdir, nw);
	float grazing = pow(sat(1.0 - abs(dot(nw, vdir))), 2.71);
	float daylight = smoothstep(-0.15, 0.27, g_sun_dir.y) * (1.0 - 0.987 * g_night);
	float streak = vnoise3(v_local * vec3(18.0, 3.1, 21.3));
	float grit = vnoise3(v_local * 76.0 + vec3(3.1, 0.07, 0.3));
	float top = smoothstep(0.65, 0.93, v_local.y / max(0.1, obj_h));
	// The wipers leave a clean arc inside a thin trace of desert dust.
	vec2 xy = vec2(abs(v_local.x) - 0.24, (v_local.y - obj_h * 0.54) * 1.11);
	float arc = length(xy);
	float sweep = (1.0 - smoothstep(0.449, 0.463, arc)) * smoothstep(0.61, 0.74, v_local.z);
	float rim = coach_line(arc - 0.458, 0.006, max(fwidth(arc), 0.0003)) * step(0.52, v_local.z);
	float soil = (0.28 + 0.36 * grit + 0.36 * streak) * (1.0 - 0.81 * sweep) + 0.64 * rim;
	float dust = sat(soil * 0.153 + 0.23 * v_dust + v_char * 0.14);
	vec3 sky = coach_sky(refl, v_local, 0.22);
	float glint = pow(sat(dot(refl, g_sun_dir)), 89.0);
	float reflection = mix(0.092, 0.49, grazing) * (0.67 + 0.66 * top + 0.27 * streak);
	vec3 luminous = sky * reflection + glint * vec3(4.5, 3.9, 3.1);
	luminous += v_glass * (0.13 + 0.36 * grazing) * vec3(0.56, 0.73, 0.92);
	luminous *= daylight;
	if (g_fireball_color.w > 0.0) {
		float source = pow(sat(dot(refl, normalize(g_fireball.xyz - wp))), 29.0);
		luminous += g_fireball_color.rgb * min(33.0, g_fireball_color.w * 0.32) * source;
	}
	float flicker = 0.54 + 0.22 * sin(11.9 * g_blast_age + 19.0 * v_local.x);
	luminous += vec3(1.5, 0.34, 0.024) * flicker * v_inner * (1.0 - v_glass);
	ALBEDO = mix(vec3(0.021, 0.044, 0.048), vec3(0.41, 0.316, 0.181), dust);
	ROUGHNESS = 0.091 + 0.34 * dust;
	SPECULAR = 0.71;
	EMISSION = luminous;
	ALPHA = sat(0.19 + 0.087 * top + 0.41 * grazing + dust + 0.12 * v_glass + 0.17 * glint);
	FOG = atm_fog(CAMERA_POSITION_WORLD, wp);
}

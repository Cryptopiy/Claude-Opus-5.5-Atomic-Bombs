// Bunker viewing pane: thick laminated glass, slight green tint, dirt and smudges,
// projected room reflections, procedural cracks and frost of shattering.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx, ambient_light_disabled;

uniform float crack = 0.0;          // 0..1 crack propagation
uniform float shatter = 0.0;        // 1 = blown out
uniform vec2 pane_size = vec2(4.0, 1.6);
uniform vec4 impact = vec4(0.3, 0.6, 0.7, 0.25); // two impact points in UV
uniform float dirt = 1.0;
uniform float seed = 0.0;
uniform sampler2D residue : repeat_enable, filter_linear_mipmap;
uniform float flex = 0.0;
uniform float power = 1.0;
uniform vec3 shade = vec3(0.,2.02,-.66);
global uniform vec4 g_ambient;
global uniform float g_night;
varying vec3 room_point;

void vertex() {
	VERTEX.z += flex * sin(PI*UV.x) * sin(PI*UV.y);
	room_point = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
}

float h21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec2 h22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

float vn(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), u.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), u.x), u.y);
}

float fbm(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		s += a * vn(p);
		p = p * 2.03 + 7.1;
		a *= 0.5;
	}
	return s;
}

// distance to the nearest Voronoi edge (for crack networks)
float voronoi_edge(vec2 x) {
	vec2 n = floor(x);
	vec2 f = fract(x);
	vec2 mg;
	vec2 mr;
	float md = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 o = h22(n + g + seed);
			vec2 r = g + o - f;
			float d = dot(r, r);
			if (d < md) {
				md = d;
				mr = r;
				mg = g;
			}
		}
	}
	md = 8.0;
	for (int j = -2; j <= 2; j++) {
		for (int i = -2; i <= 2; i++) {
			vec2 g = mg + vec2(float(i), float(j));
			vec2 o = h22(n + g + seed);
			vec2 r = g + o - f;
			if (dot(mr - r, mr - r) > 0.00001) {
				md = min(md, dot(0.5 * (mr + r), normalize(r - mr)));
			}
		}
	}
	return md;
}

float crack_lines(vec2 uv_m, vec2 c, float reach) {
	vec2 d = uv_m - c;
	float r = length(d);
	float a = atan(d.y, d.x);
	// radial cracks
	float rays = 14.0;
	float k = a / (2.0 * PI) * rays + fbm(vec2(r * 2.0, a * 3.0)) * 0.6;
	float radial = abs(fract(k) - 0.5) * 2.0 * r * (2.0 * PI / rays);
	float rad_line = 1.0 - smoothstep(0.0, 0.004 + 0.002 * r, radial);
	// concentric rings
	float ring_k = r * 7.0 + fbm(d * 6.0) * 0.8;
	float ring = abs(fract(ring_k) - 0.5) / 7.0;
	float ring_line = (1.0 - smoothstep(0.0, 0.003, ring)) * step(0.5, h21(floor(vec2(ring_k, k))));
	float m = max(rad_line, ring_line * 0.8);
	return m * (1.0 - smoothstep(reach * 0.85, reach, r));
}

void fragment() {
	vec2 uv_m = UV * pane_size; // metres
	// dirt: smudges, streaks from rain, dust at the bottom edge
	float smudge = texture(residue, uv_m*.67+seed).r;
	float streak = texture(residue, uv_m*vec2(1.65,.53)-seed).r;
	float abscissa = min(UV.x, 1.-UV.x)*pane_size.x;
	float height = min(UV.y, 1.-UV.y)*pane_size.y;
	float lip = 1.-smoothstep(0., .054, min(abscissa,height));
	float edge_dust = 1.-smoothstep(.0,.32, min(abscissa,height));
	float mineral = texture(residue,uv_m*vec2(.31,.47)+seed*1.478).r;
	float film = 1.0-smoothstep(.0,.57,min(abscissa,height));
	float d = clamp((smudge*.52+streak*.40)*(.135 + edge_dust*1.68)+.24*lip + .36*mineral*film, .0,1.) * dirt;

	// cracks
	float cm = 0.0;
	if (crack > 0.0) {
		float reach = crack * 1.6 * max(pane_size.x, pane_size.y);
		cm = crack_lines(uv_m, impact.xy * pane_size, reach);
		cm = max(cm, crack_lines(uv_m, impact.zw * pane_size, reach * 0.8));
		float web = 1.0 - smoothstep(0.0, 0.012, voronoi_edge(uv_m * 3.0));
		float web_mask = smoothstep(0.5, 1.0, crack) * step(0.6, h21(floor(uv_m * 3.0)));
		cm = max(cm, web * web_mask * 0.7);
	}
	ALBEDO = mix(vec3(0.015, 0.019, 0.021), vec3(0.32, 0.3, 0.25), d);
	ROUGHNESS = mix(0.22, 0.6, d);
	METALLIC = 0.0;
	SPECULAR = 0.18;
	float a = .014 + .45*d;
	// Reflected instruments near the foot of the window. Project a ray onto the real
	// instrument plane so the reflections slide out of frame as the player comes closer.
	vec3 v = normalize(room_point-CAMERA_POSITION_WORLD);
	vec3 ray = vec3(v.xy,-v.z);
	vec3 hit = room_point + ray * max(0., (-2.06-room_point.z)/max(.01,ray.z));
	float u = mod(hit.x+.532,1.064)-.532;
	float monitor = exp(-24.*abs(hit.y+.35)) * (1.-smoothstep(.14,.215,abs(u+.17)));
	float lamp = min(1.,.00031/(.00018+dot(vec2(u-.183,hit.y+.29),vec2(u-.183,hit.y+.29))));
	EMISSION = (vec3(.14,.48,.21)*monitor + vec3(2.,.65,.11)*lamp)*power*(1.-smoothstep(1.49,1.74,abs(hit.x)));
	// The lamp is seen twice, faintly, in the two skins. Trace the middle
	// fixture to its moving suspension point. Keep the centre clear at rest.
	float k = clamp(round((room_point.x+ray.x*2.9/max(.01,ray.z))/4.4), -1., 1.);
	vec3 tube = mix(shade, vec3(k*4.4,2.02,-.48),abs(k));
	vec2 p = (room_point + ray*max(.0,(tube.z-room_point.z)/max(.01,ray.z)) - tube).xy;
	p.y += (streak-.25)*.017;
	float tube_w = .023 + fwidth(p.y);
	float shine = exp(-abs(p.y)/tube_w)+.41*exp(-abs(p.y-.047)/tube_w);
	shine *= 1.-smoothstep(.525,.64,abs(p.x));
	EMISSION += vec3(.38,.275,.16)*shine*power*(.11+.32*abs(k)+.59*d);
	EMISSION += g_ambient.rgb*d*(.018+.046*lip);
	EMISSION += g_ambient.rgb * smoothstep(.16,.71,d) * .14;
	// A narrow weathered gasket and the lamp caught in residue near the
	// mullions frame the view. The optical centre stays clear.
	float dust = clamp(d*(1.35+film*2.1),0.,1.);
	a += .108*film*dust;
	EMISSION += mix(vec3(.14,.134,.116),vec3(.021,.026,.035),g_night)*dust*film;
	EMISSION += vec3(.084,.049,.022)*dust*power*film*g_night*(.36+.64*streak);
	// crack lines catch light
	ALBEDO = mix(ALBEDO, vec3(0.85), cm);
	a = max(a, cm * 0.85);
	ALPHA = a * (1.0 - shatter);
	if (shatter > 0.5) {
		discard;
	}
}

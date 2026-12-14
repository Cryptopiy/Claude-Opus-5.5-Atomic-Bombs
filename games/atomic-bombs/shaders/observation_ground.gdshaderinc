// Additional strata on the same clipmap surface, in world metres. Retain the
// existing ground height, deformation, snow, flashes, shadowing and fog.
// Lines fade by their projected coverage, including in the elevated cameras.
global uniform float g_night;
uniform sampler2D ground_stones : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D ground_gravel : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D ground_relief : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D asphalt : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D asphalt_relief : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D ground_contact : hint_default_black, repeat_disable, filter_linear_mipmap;
uniform bool observation_road = false;
uniform vec4 roadside_lamps[19];

// Three overlapping, skewed patches of the same gravel. A vertex of the
// triangular grid has a single offset shared by every triangle touching it.
// The offsets stay fixed as the lens, light and camera position change.
vec2 gravel_origin(ivec2 cell) {
	uint packed = t_hash(cell.x, cell.y);
	return vec2(float(packed & 65535u), float(packed >> 16u)) / 65536.0;
}

vec3 desert_stone(vec2 xz, vec3 base, float fp, float hills, inout vec3 n) {
	vec2 dx = dFdx(xz);
	vec2 dy = dFdy(xz);
	float major = max(length(dx),length(dy));
	float footprint = max(fp, major*0.43);
	float weight = 1.0 - smoothstep(0.19, 1.46, footprint);
	float detail = 1.0 - smoothstep(0.031,0.28,footprint);
	// Low frequencies are world-space deposits, never baked into the tile.
	mat2 axis = mat2(vec2(.8,.6),vec2(-.6,.8));
	vec2 ground = axis*xz;
	float field = t_value_noise(ground*.0037+34.0);
	vec2 meander = vec2(field, t_value_noise(xz*.0063-4.1));
	float banks = t_value_noise(xz*.014 + meander*1.6);
	float coarse = t_value_noise(ground*.068 + 0.41*meander);
	float fine = t_value_noise(axis*ground*.21 + meander*.45);
	float shore = (1.0-smoothstep(12.,50.,footprint))*banks;
	coarse *= 1.0-smoothstep(2.,11.,footprint);
	fine *= 1.0-smoothstep(.43,2.4,footprint);
	float streak = abs(shore + .24*coarse + .08*fine);
	float wash = (1.0-smoothstep(.0,.13+min(.5,fwidth(streak)),streak))*(1.0-smoothstep(5.,29.,footprint));
	float rough = smoothstep(-.73,.54, -.38*field + .54*shore + .73*coarse - .31*fine);
	vec3 avg = vec3(.223,.183,.143);
	vec3 soil = avg;
	if (weight > .001) {
		mat2 skew = mat2(vec2(1.,.0), vec2(-.57735027,1.15470054));
		vec2 tri = (skew*ground)*.351;
		ivec2 cell = ivec2(floor(tri));
		vec2 f = fract(tri);
		int hi = int(step(1.0,f.x+f.y));
		ivec2 a = cell + ivec2(hi);
		ivec2 b = cell + ivec2(1-hi,hi);
		ivec2 c = cell + ivec2(hi,1-hi);
		vec2 v = abs(f-vec2(float(hi)));
		vec3 w = max(vec3(1.-v.x-v.y, v.x,v.y),vec3(0.));
		w = w*w;
		w /= max(w.x+w.y+w.z, .0001);
		vec2 uv = fract(ground*.196);
		vec2 ddx = axis * dx * .196;
		vec2 ddy = axis * dy * .196;
		vec2 ta = uv + gravel_origin(a);
		vec2 tb = uv + gravel_origin(b);
		vec2 tc = uv + gravel_origin(c);
		vec3 dry_t = textureGrad(ground_stones,ta,ddx,ddy).rgb*w.x
			+ textureGrad(ground_stones,tb,ddx,ddy).rgb*w.y
			+ textureGrad(ground_stones,tc,ddx,ddy).rgb*w.z;
		vec2 guv = fract(axis * ground * .334);
		vec3 grit = textureGrad(ground_gravel,guv,axis*ddx*1.704,axis*ddy*1.704).rgb;
		vec3 stones = dry_t * vec3(0.695, 0.965, 1.59);
		vec3 dust = grit * vec3(0.69, 1.03, 1.62);
		vec3 soil_t = mix(dust,stones,.28+.69*rough);
		soil = mix(avg,soil_t,weight);
		if (detail > .001) {
			vec2 xy = textureGrad(ground_relief,ta,ddx,ddy).rg*w.x
				+ textureGrad(ground_relief,tb,ddx,ddy).rg*w.y
				+ textureGrad(ground_relief,tc,ddx,ddy).rg*w.z;
			vec2 offset = transpose(axis)*((xy*2.-1.)*vec2(1.,-1.));
			n = normalize(n + vec3(offset.x, 0., offset.y)*detail*(.27+.54*rough));
		}
	}
	vec3 scale = clamp(base / vec3(.57,.485,.40), vec3(.25), vec3(1.7));
	float mottling = 1.0 + .13*field - .105*shore - .115*coarse + .055*fine + .080*wash;
	vec3 dry = soil * scale * mottling;
	dry *= mix(vec3(.91,.95,1.04),vec3(1.11,1.18,1.27), smoothstep(270.,2700.,length(xz)));
	return mix(dry, base * vec3(.66,.71,.79), hills * .77);
}

void access_road(vec2 xz, vec2 fw, inout vec3 c, inout vec3 n, inout vec3 lit) {
	// Distance along the surveyed road is measured on world -Z. At 940 m
	// the weathered surface meets the authored full-geometry road pieces.
	float d = -xz.y;
	float u = xz.x + 16.0 + 0.095 * d;
	float fw_u = max(fwidth(u), 0.001);
	float fw_v = max(fw.y, 0.001);
	vec2 road_uv = vec2(u, d * 1.00450) / 5.6;
	vec2 dx = dFdx(road_uv);
	vec2 dy = dFdy(road_uv);
	vec2 occ_uv = vec2(xz.x, d) * (1.75 / vec2(1024.0, 512.0)) + vec2(0.5, 0.0);
	float occlusion = texture(ground_contact, occ_uv).r;
	if (abs(u) < 14.0 + fw_u && d < 941.0 + fw_v && d > -44.0 - fw_v) {
		float road_end = band_cov(d - 448.3, 492.3, fw_v);
		if (g_water.z > 0.) {
			float margin = length(xz-g_water.xy)-g_water.z*1.05;
			road_end *= smoothstep(.0, max(4.5,fw_v), margin);
		}
		float edge_jitter = (vnoise(road_uv * 8.7) - 0.5) * 0.21 * (1.0 - smoothstep(0.3, 1.2, fw_v));
		float stripe = band_cov(u, 3.8 + edge_jitter, fw_u) * road_end;
		float shoulder = band_cov(u, 4.95 + edge_jitter, fw_u + 0.55) * road_end;
		vec3 grains = textureGrad(asphalt, road_uv, dx, dy).rgb;
		vec2 normal_xz = textureGrad(asphalt_relief, road_uv, dx, dy).rg * 2.0 - 1.0;
		// Coarse swept shoulders, tyre-worn tracks, faded centre and edge paint.
		float fissures = smoothstep(0.13, 0.3, grains.g);
		float tire = band_cov(abs(abs(u) - 1.82) - 0.77, 0.21, fw_u + 0.26);
		vec3 tar = grains * vec3(0.265, 0.301, 0.338) * (1.0 - 0.25 * tire);
		tar += vec3(0.052, 0.037, 0.022) * smoothstep(3.2, 4.0, abs(u));
		float dashed = band_cov(mod(d + 4.9, 10.0) - 5.0, 1.62, fw_v);
		dashed = mix(dashed, 0.324, smoothstep(4.0, 10.0, fw_v));
		float wear = mix(0.16, 0.83, fissures);
		tar = mix(tar, vec3(0.69, 0.45, 0.12), wear * band_cov(u, 0.071, fw_u) * dashed);
		tar = mix(tar, vec3(0.63, 0.61, 0.55), wear * band_cov(abs(u) - 3.43, 0.074, fw_u));
		c = mix(c, c * 0.5 + grains * vec3(0.31, 0.29, 0.25), shoulder);
		c = mix(c, tar, stripe);
		n = normalize(mix(n, vec3(normal_xz.x * 0.38, 1.0, normal_xz.y * 0.38), stripe * 0.93));
		// Pooled light stays visible after individual shadowless omnis have
		// left the dynamic light budget. The timeline is shared with the bulb.
		int k = clamp(int(floor(d / 48.0 + 0.5)) - 1, 0, 18);
		vec4 lamp = roadside_lamps[k];
		if (lamp.w >= 0.0 && g_blast_age < lamp.w) {
			float power = max(clamp(g_night * 3.0, 0.0, 1.0), 1.0 - smoothstep(0.02, 0.09, g_sun_dir.y));
			vec2 local = (xz - lamp.xz - vec2(1.1, 0.0)) / vec2(4.0, 5.35);
			float rr = dot(local, local);
			float spill = (exp(-rr) + 0.18 * exp(-rr * 0.36)) * (1.0 - smoothstep(4.5, 8.0, rr));
			lit += vec3(1.0, 0.39, 0.119) * power * spill * (0.041 + 0.81 * c);
		}
	}
	float footprint = occlusion * (1.0 - smoothstep(273.0, 290.0, length(xz)));
	c *= 1.0 - 0.84 * footprint;
	lit *= 1.0 - 0.76 * footprint;
}

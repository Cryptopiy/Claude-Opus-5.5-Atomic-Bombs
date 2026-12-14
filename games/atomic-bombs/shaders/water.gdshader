// Lagoon water: small wind waves + the explosion's outgoing ring wave train (scrubbable),
// fresnel sky reflection approximated with the haze colour, foam on crests.
// Underwater burst first beats (Baker, refs 08_underwater_baker; all pure functions of the age; the
// sizes and times come from the profile and the yield through the 'burst' uniform):
//  1. a blue-white glow of the bubble seen through the water for a few decay times (~20 ms, Baker);
//  2. the 'slick': a dark ring racing out at the speed of sound in water (~1.5 km/s) - the
//     underwater shock reaching the surface darkens and roughens it;
//  3. the 'crack': a white disc of cavitation spray following the slick (~0.8 km for Baker);
//  4. a white shock disc on the water around the rising spray dome where the air shock passes.
// No orange or red at any stage.
shader_type spatial;
// cull_disabled: the polar disc in water_pond.gd is wound counter-clockwise (Godot front faces are
// clockwise), so cull_back hid the whole lagoon from above (cycle 3: "no visible lagoon")
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/atmos.gdshaderinc"

global uniform float g_blast_age;
global uniform vec3 g_blast_center;
global uniform vec4 g_shock;        // air shock ground radius, strength, width, dust
global uniform vec4 g_dome;         // x = spray dome radius (m)


// first beats of the burst (water_pond.gd set_burst, from explosion.gd: profile + yield): x = spray
// dome foot radius (m), y = crack disc radius (m), z = bubble glow size (m), w = glow decay time (s)
uniform vec4 burst = vec4(0.0);
uniform float pond_radius = 4000.0;
uniform float wave_h0 = 29.0;      // crest height at 300 m (Baker first wave 94 ft)
uniform float wave_speed = 23.0;   // shallow-water speed sqrt(g*55 m)

global uniform vec4 g_cloud_pos;
global uniform vec4 g_cloud_shape;
global uniform float g_night;
varying vec3 v_world;
varying vec2 v_local;
varying float v_foam;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

// value noise (no texture needed), for ragged edges of the slick and the crack
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float ring_wave(float r, float t) {
	if (t <= 0.0) {
		return 0.0;
	}
	float front = wave_speed * t + 120.0;
	float x = (r - front);
	float env = exp(-max(x, 0.0) / 30.0) * exp(min(x, 0.0) / 400.0);
	float amp = wave_h0 * clamp(300.0 / max(r, 150.0), 0.0, 2.0);
	return amp * env * cos(x / 60.0 * 6.2831);
}

// Slope of smooth, non-repeating wind ripples. Filter each band in
// screen space before lighting it. A flat geometric normal on each
// polar triangle gives a pinwheel of broken highlights at sunrise.
vec2 ripple(vec2 p, vec2 freq, float time, float speed, float amount) {
	float phase = dot(freq, p) + speed * time;
	float width = abs(dFdx(phase)) + abs(dFdy(phase));
	return normalize(freq) * (amount * cos(phase) * (1.0 - smoothstep(0.65, 3.05, width)));
}

vec2 noise_slope(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 k = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1., 0.));
	float c = hash21(i + vec2(0., 1.));
	float d = hash21(i + 1.);
	return 6.0 * f * (1.0 - f) * vec2(mix(b-a, d-c, k.y), mix(c-a, d-b, k.x));
}

void vertex() {
	v_local = VERTEX.xz;
	float r = length(v_local);
	float h = ring_wave(r, g_blast_age - 3.0);
	h *= 1.0 - smoothstep(pond_radius * 0.88, pond_radius, r);
	VERTEX.y += h;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_foam = clamp(h / 8.0, 0.0, 1.0);
}

void fragment() {
	float t = g_blast_age;
	float clock = max(t, 0.0);
	vec2 p = v_local;
	float rad = length(p);
	float shore = smoothstep(pond_radius * 0.78, pond_radius, rad);
	float footprint = max(length(dFdx(p)), length(dFdy(p)));
	float cell = vnoise(p * vec2(0.0037, 0.0081) - vec2(0.004, 0.011) * clock);
	vec2 drift = p - vec2(1.9, 0.74) * clock;
	vec2 tilt = ripple(p, vec2(0.038, 0.054), clock, -0.79, 0.013);
	tilt += ripple(p, vec2(-0.086, 0.065), clock, -0.91, 0.011);
	tilt += ripple(p, vec2(0.161, 0.288), clock, -1.54, 0.012);
	tilt += ripple(p, vec2(0.39, -0.23), clock, 1.95, 0.010);
	tilt += noise_slope(drift * vec2(0.026, 0.065)) * (0.025 * (1.0-smoothstep(6., 41., footprint)));
	tilt += noise_slope(drift.yx * vec2(0.29, 0.17) + vec2(clock * 0.27,0.0)).yx
		 * (0.053 * (1.0-smoothstep(1.15, 6.3, footprint)));
	tilt += noise_slope(drift * vec2(0.57, 1.24) + vec2(0.0, clock * 0.31))
		 * (0.063 * (1.0-smoothstep(0.19, 1.9, footprint)));
	tilt *= 0.69 + 0.60 * cell;
	float slope = (ring_wave(rad + 0.67, t - 3.0) - ring_wave(rad - 0.67, t - 3.0)) / 1.34;
	tilt += p / max(rad,1.0) * clamp(slope, -1.4, 1.4) * (1.0-shore) * (1.0-smoothstep(10., 62., footprint));
	vec3 n = normalize(vec3(-tilt.x, 1.0, -tilt.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	vec3 to_eye = normalize(CAMERA_POSITION_WORLD - v_world);
	float incidence = clamp(dot(n, to_eye), 0.0, 1.0);
	float fresnel = 0.028 + 0.85 * pow(1.0-incidence, 4.1);
	float chop = vnoise(drift * 0.103 + vec2(5.2,7.3));
	float lace = vnoise(drift * vec2(0.26,0.58) + 0.7);
	float crest = smoothstep(0.40,0.86,0.49*chop+0.32*cell+0.19*lace+v_foam*0.44);
	float foam = v_foam * (0.27+0.73*crest);
	float flecks = smoothstep(0.70,0.94,0.32*cell + 0.41*chop + 0.27*lace);
	foam += flecks*(0.18+0.30*shore)*(1.0-smoothstep(0.75,7.0,footprint));
	vec3 deep = mix(vec3(0.009,0.043,0.063), vec3(0.019,0.094,0.116), cell);
	vec3 shallow = vec3(0.083,0.213,0.197);
	vec3 alb = mix(deep, shallow, shore*(0.41+0.49*cell));
	float rough = mix(0.176+0.059*cell+0.045*smoothstep(1.,14.,footprint), 0.62, foam);
	float spec = mix(0.37,0.13,foam);
	vec3 refl = reflect(-to_eye,n);
	float sky = smoothstep(-0.08,0.58,refl.y);
	vec3 air = mix(g_fog_color.rgb,vec3(0.081,0.20,0.365),sky);
	float sun_side = pow(max(dot(refl, g_sun_dir),0.0),7.0);
	air = mix(air,g_fog_sun.rgb,0.51*sun_side);
	vec3 emit = air * (0.20 * fresnel * (1.0 - 0.976 * g_night));
	// The broad wash on the water belongs to the moving sky, even
	// when the reflected cloud lies entirely outside the picture.
	vec3 hc = g_cloud_pos.xyz - v_world;
	float radius = max(g_cloud_shape.x, 1.0);
	float along = max(dot(hc,refl),0.0);
	vec3 offset = hc - refl * along;
	float ellipse = length(vec3(offset.x,offset.y*radius/max(g_cloud_shape.y,1.0),offset.z)) / radius;
	float reflected = (1.0 - smoothstep(0.59,1.12,ellipse + 0.18*(cell-0.5))) * g_cloud_pos.w;
	float shadow = (1.0 - smoothstep(0.37,1.15,length(hc.xz+g_sun_dir.xz*hc.y/max(g_sun_dir.y,0.17))/radius))
		* g_cloud_pos.w * smoothstep(0.01,0.23,g_sun_dir.y);
	alb *= 1.0 - 0.58 * shadow;
	emit += vec3(0.24,0.28,0.32)*reflected*fresnel*(1.0-0.99*g_night);
	alb = mix(alb, vec3(0.57,0.66,0.68),min(foam,1.0));
	if (t > 0.0) {
		vec2 dxz = v_world.xz - g_blast_center.xz;
		float r = length(dxz);
		float n1 = vnoise(dxz / 35.0);
		float n2 = vnoise(dxz / 9.0 + 7.3);
		float nn = n1 * 0.65 + n2 * 0.35;
		// 1. bubble glow through the water (blue-white, a few decay times)
		float tg = max(burst.w, 1e-4);
		float sg = max(burst.z, 1.0);
		float glow = exp(-t / tg) * (1.0 - smoothstep(2.0 * tg, 3.7 * tg, t));
		// light leaving the water: weak at grazing view angles (Fresnel, long path in the water)
		float mu = clamp(dot(n, normalize(CAMERA_POSITION_WORLD - v_world)), 0.0, 1.0);
		emit += vec3(0.45, 0.70, 1.0) * glow * exp(-r * r / (2.0 * sg * sg)) * 14.0 * (0.12 + 0.88 * sqrt(mu));
		// 2. slick: dark, roughened ring at the water shock (c ~ 1.5 km/s), fading within ~1.5 s
		float rs = 1500.0 * t;
		float wr = 25.0 + 0.04 * rs;
		float band = (r - rs + (nn - 0.5) * wr * 1.2) / wr;
		float ring = exp(-band * band) * (1.0 - smoothstep(0.7, 1.6, t));
		float inside = (1.0 - smoothstep(rs - wr * 2.0, rs + wr, r)) * exp(-t / 2.5);
		float slick = clamp(ring * 0.75 + inside * 0.3, 0.0, 0.85);
		alb *= 1.0 - slick * 0.7;
		spec *= 1.0 - slick * 0.8;
		rough = mix(rough, 0.35, slick);
		// 3. crack: white cavitation spray disc following the slick, ragged edge, lasting seconds
		float rc0 = max(burst.y, 0.0);
		float rc = rc0 * (0.9 + 0.2 * n1);
		float crack = rc0 > 1.0 ? (1.0 - smoothstep(rc - 60.0, rc + 15.0, r)) * smoothstep(0.003, 0.03, t) : 0.0;
		crack *= (0.55 + 0.6 * smoothstep(0.35, 0.75, nn)) * (1.0 - smoothstep(2.0, 15.0, t));
		crack *= 1.0 - 0.6 * smoothstep(0.0, 1.0, r / max(rc0, 1.0));
		// 4. shock disc around the spray dome: the air shock whitens the surface it crosses
		float rd = g_dome.x > 1.0 ? g_dome.x : burst.x;
		float ra = g_shock.y > 0.0 ? g_shock.x : 0.0;
		float sdisc = 0.0;
		if (ra > rd) {
			sdisc = (1.0 - smoothstep(ra - 40.0, ra + 10.0, r)) * smoothstep(rd * 0.9, rd * 1.2, r);
			sdisc *= exp(-max(r - rd, 0.0) / 600.0) * (1.0 - smoothstep(0.4, 2.5, t)) * (0.6 + 0.5 * nn);
		}
		float white = clamp(max(crack, sdisc * 0.8), 0.0, 1.0);
		alb = mix(alb, vec3(0.86, 0.89, 0.92), white);
		rough = mix(rough, 0.8, white);
		spec = mix(spec, 0.25, white);
	}
	ALBEDO = alb;
	ROUGHNESS = rough;
	SPECULAR = spec;
	METALLIC = 0.0;
	EMISSION = emit;
	FOG = atm_fog(CAMERA_POSITION_WORLD, v_world);
}

// Shared aerial perspective: exponential-height haze (Mie) + thin Rayleigh layer.
// Used by terrain, objects, the explosion volumes and the sky so that everything fades consistently.

global uniform vec4 g_fog;        // x: haze extinction at the playa (1/m), y: haze scale height (m), z: rayleigh extinction, w: unused
global uniform vec4 g_fog_color;  // rgb: in-scattered haze colour (away from the sun), w: brightness
global uniform vec4 g_fog_sun;    // rgb: colour toward the sun (forward scattering), w: unused
global uniform vec3 g_sun_dir;
global uniform vec4 g_fireball;        // xyz world pos, w radius
global uniform vec4 g_fireball_color;  // rgb colour, w luminous intensity
// Fireball light (v2.2, Explosion._update_lights). The DirectionalLight "FireKey" shines from the
// fireball through the camera with the irradiance at the camera; shaders rescale it per point.
global uniform vec4 g_fb_light;   // xyz: world direction from the camera toward the fireball, w: its distance (m), 0 = off
global uniform vec4 g_fb_irr;     // rgb: linear colour x irradiance at the camera, w: irradiance at the camera (noon suns)
// Near-field fireball shadows (v2.3): the OmniLight3D "FireLight" at the ball carries only a shadow
// map (energy ~0) for the ground around ground zero; x: its range (m, 0 = off), y / z: distances from
// the ball (fractions of the range) over which the FireKey's camera-ray shadow takes over again,
// w: height of the light above the ball's centre (m).
global uniform vec4 g_fb_shadow;
// Camera exposure multiplier. Godot folds the exposure into lit shading but NOT into unshaded
// output or custom FOG colours, so those must be multiplied explicitly.
global uniform float g_exposure;

const float ATM_GROUND_Y = -22.0;
// Apparent (haze-attenuated) radiance of the fireball surface per unit of g_fireball_color.w,
// calibrated on the explosion volume for the megaton shots at their viewing distance.
const float ATM_FB_RADIANCE = 3.0;

// Optical depth of an exponential layer between two points (straight segment).
float atm_layer_od(vec3 a, vec3 b, float sigma0, float H) {
	float L = length(b - a);
	float ha = max(a.y - ATM_GROUND_Y, 0.0);
	float hb = max(b.y - ATM_GROUND_Y, 0.0);
	float dh = hb - ha;
	float ea = exp(-ha / H);
	if (abs(dh) < 1.0) {
		return sigma0 * ea * L;
	}
	float eb = exp(-hb / H);
	return sigma0 * L * H * (ea - eb) / dh;
}

// Relative humidity recovered from the haze scale height (EnvironmentCtl: lerp(2200, 1400, h)).
float atm_humidity() {
	return clamp((2200.0 - g_fog.y) / 800.0, 0.0, 1.0);
}

// ---- fireball light (v2.2)
// "Noon sun" units: the noon sun's DirectionalLight energy.
const float ATM_SUN_ENERGY = 3.2;
// Hemisphere-mean radiance of the noon sky per noon sun (sky.gdshader at noon, sky_i 22).
const vec3 ATM_SKY_PER_SUN = vec3(0.33, 0.51, 0.87);
// Display knee of the fireball light (Explosion.fb_knee mirrors it). Exposed irradiance x below ~1
// stays linear; above, a Reinhard shoulder at ATM_FB_KNEE plus a slow logarithmic tail, so lit
// surfaces stay below display white (albedo 0.25: ~0.6 at x = 10, ~0.9 at x = 100) and keep their
// shading and their inverse-square falloff (near objects stay brighter than far ones) instead of
// all clipping to one flat colour (c2 review: HE flames lit trees and houses lime / white).
const float ATM_FB_KNEE = 2.5;
const float ATM_FB_TAIL = 0.35;

// Haze transmittance over a slant distance d (BlastPhysics.transmittance).
float atm_fb_transmittance(float d) {
	float k = mix(0.14, 0.24, clamp((2200.0 - g_fog.y) / 800.0, 0.0, 1.0));
	return exp(-k * pow(max(d, 0.0) / 1000.0, 0.44));
}

// Irradiance (noon suns, normal incidence) of the fireball at world point p: inverse square from
// the value at the camera, through the haze. l = unit direction from p toward the ball.
float atm_fb_irradiance(vec3 p, out vec3 l) {
	vec3 v = g_fireball.xyz - p;
	float d = max(length(v), 1e-3);
	l = v / d;
	if (g_fb_light.w <= 0.0 || g_fb_irr.w <= 0.0) {
		return 0.0;
	}
	float r = max(g_fireball.w, 1.0);
	float dd = max(d, r);
	float dr = max(g_fb_light.w, r);
	return g_fb_irr.w * (dr * dr) / (dd * dd) * atm_fb_transmittance(dd) / atm_fb_transmittance(dr);
}

// Soft display knee for an irradiance e (suns): the factor that maps e to the displayed value.
float atm_fb_knee(float e) {
	float x = max(e * ATM_SUN_ENERGY * g_exposure, 0.0);
	if (x < 1e-4) {
		return 1.0;
	}
	float y = x / (1.0 + x / ATM_FB_KNEE) + ATM_FB_TAIL * log(1.0 + x / ATM_FB_KNEE);
	// (below the knee the tail adds ~ATM_FB_TAIL / ATM_FB_KNEE: keep the linear part at 1)
	return y / (x * (1.0 + ATM_FB_TAIL / ATM_FB_KNEE));
}

// Weight (0..1) of the near-field shadow light at world point p (g_fb_shadow).
float atm_fb_near_w(vec3 p) {
	if (g_fb_shadow.x <= 0.0) {
		return 0.0;
	}
	return 1.0 - smoothstep(g_fb_shadow.y, g_fb_shadow.z, length(p - g_fireball.xyz) / g_fb_shadow.x);
}

// The whole sky lit by the fireball: its light at the camera scattered by the air above (Rayleigh-
// blued, brighter toward and away from the ball and at the horizon). A low source lights the air
// above the observer side-on (Rayleigh phase near its minimum) and only up to its own distance:
// ~0.35 of the noon sky per sun for a distant ball, less for a near one (the lit air path is about
// as long as the distance to the ball: 1 - exp(-d / 3 km), the low haze layer). Radiance, not exposed.
vec3 atm_flash_sky(vec3 v) {
	if (g_fb_irr.w <= 0.0) {
		return vec3(0.0);
	}
	vec3 c = g_fb_irr.rgb / g_fb_irr.w;
	c /= max(dot(c, vec3(0.2126, 0.7152, 0.0722)), 1e-4);
	float mu = dot(v, g_fb_light.xyz);
	float shape = 0.75 * (1.0 + mu * mu) * (1.0 + 1.2 * exp(-max(v.y, 0.0) * 6.0)) / 1.5;
	return g_fb_irr.w * 0.35 * (1.0 - exp(-g_fb_light.w / 3000.0)) * shape * c * ATM_SKY_PER_SUN;
}

// Ambient sky reflections are cached by the renderer. Their horizon must
// depend on the sky preset, never on a transient from the last camera cut.
vec3 atm_base_haze_color(vec3 v) {
	float mu = max(dot(v, normalize(g_sun_dir)), 0.0);
	float sun_k = pow(mu, 6.0) * 0.8 + pow(mu, 40.0) * 1.5;
	return (g_fog_color.rgb + g_fog_sun.rgb * sun_k) * g_fog_color.w;
}

vec3 atm_haze_color(vec3 v) {
	return atm_base_haze_color(v) + atm_flash_sky(v);
}

// Colour (unit luminance) of the fireball light scattered by the air: the incandescence
// (sRGB-like Kelvin colour -> linear), reddened along the Rayleigh path to the ball. The scattered
// light travels about twice that path, so it is redder than the ball itself (orange-brown glow in
// the Tsar frame); this also keeps a faint glow on a blue sky from mixing into olive.
// g_fireball_color.w already carries the grey transmittance, so the luminance is kept.
vec3 atm_fireball_tint(vec3 cam) {
	vec3 c = pow(max(g_fireball_color.rgb, vec3(0.0)), vec3(2.2));
	float od_r = atm_layer_od(cam, g_fireball.xyz, g_fog.z, 8000.0);
	vec3 tr = exp(-2.0 * od_r * vec3(0.43, 1.0, 2.45)) * c;
	return tr / max(dot(tr, vec3(0.2126, 0.7152, 0.0722)), 1e-3);
}

// Light of the fireball scattered by the air, seen from `cam` in direction `v` (radiance, not
// exposed). Normalised to the ball's own radiance: at the limb it is ~4.5 % of it in dry air and
// ~7 % in saturated air, and it falls off over several ball radii (forward-scattering aureole),
// as in the Tsar / Ivy Mike / Bravo photographs. Zero when g_fireball_color.w is 0.
// near_w weights the near-field part (the glowing air around the ball): 1 for the sky and for
// points at or beyond the fireball, 0 for points well in front of it.
vec3 atm_fireball_glow(vec3 cam, vec3 v, float near_w) {
	if (g_fireball_color.w <= 0.0 || g_fireball.w <= 0.0) {
		return vec3(0.0);
	}
	vec3 to = g_fireball.xyz - cam;
	float D = max(length(to), 1.0);
	vec3 fd = to / D;
	float ang_r = asin(clamp(g_fireball.w / D, 1e-5, 0.999));
	// angle between v and the ball centre (stable for tiny angles)
	float ang = 2.0 * asin(clamp(0.5 * length(v - fd), 0.0, 1.0));
	float x = max(ang - ang_r, 0.0) / ang_r;          // distance from the limb in ball radii
	float hum = atm_humidity();
	// near field: air around the ball lit by it (falls off within ~1 radius)
	float near_f = exp(-x / (0.55 + 0.35 * hum));
	// aureole: forward (Mie) scattering of the ball's light by the haze along the line of sight
	float aur = 1.0 / ((1.0 + x) * (1.0 + x));
	// broad glow of the whole sky around the ball
	float wide = exp(-ang / 0.25);
	// limb: ~4.5 % of the ball at 35 % humidity, ~7 % in saturated air; ~1 % one radius out,
	// ~0.2 % three radii out (Tsar 1961 frame)
	float rel = near_w * 0.03 * (0.7 + 0.9 * hum) * near_f
			+ 0.012 * (0.6 + 1.2 * hum) * aur
			+ 0.0003 * (0.5 + 1.5 * hum) * wide;
	return atm_fireball_tint(cam) * (g_fireball_color.w * ATM_FB_RADIANCE * rel);
}

// Returns vec4(fog colour, fog amount 0..1) for the segment camera -> point.
vec4 atm_fog(vec3 cam, vec3 p) {
	float od = atm_layer_od(cam, p, g_fog.x, g_fog.y) + atm_layer_od(cam, p, g_fog.z, 8000.0);
	float amount = 1.0 - exp(-od);
	vec3 v = normalize(p - cam);
	vec3 col = atm_haze_color(v);
	// the air around the explosion glows: the aureole along the whole segment, and the near-field
	// glow only for points close to or beyond the fireball
	if (g_fireball_color.w > 0.0) {
		float dp = length(p - cam);
		float dfb = length(g_fireball.xyz - cam);
		float near_w = smoothstep(dfb - 4.0 * g_fireball.w, dfb - 0.5 * g_fireball.w, dp);
		col += atm_fireball_glow(cam, v, near_w);
	}
	return vec4(col * g_exposure, amount);
}

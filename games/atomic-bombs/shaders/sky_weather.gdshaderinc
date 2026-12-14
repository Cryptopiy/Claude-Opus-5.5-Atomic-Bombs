// Three staggered silhouettes and a wind-sheared layer of desert weather.
// The skylines fill only the distant sky. All real geometry still depth tests
// against the terrain clipmap. A clear central basin remains visible.
global uniform float g_blast_age;
uniform sampler2D ridge_profile : repeat_enable, filter_linear;
uniform sampler3D weather_fbm : repeat_enable, filter_linear;
uniform float atmosphere_detail = 1.0;

float weather_n(vec3 p) {
	return textureLod(weather_fbm,p,0.0).r;
}

#include "res://shaders/compute/weather_layers.gdshaderinc"

float horizon_position(vec2 ray) {
	return atan(ray.x,-ray.y) * 0.15915494309 + 0.5;
}

vec3 uplands(vec3 sky_c, vec3 ray, vec3 eye, vec3 light, float dawn, vec3 fire) {
	vec2 xz = normalize(ray.xz + vec2(0.000001,0.0));
	vec2 cross_axis = vec2(-xz.y,xz.x);
	float base = horizon_position(xz);
	// A distant line of hills follows a moving view more slowly than the
	// nearest ridge. Keep the angular origin fixed when viewing from above.
	vec3 layers = vec3(130000.0,85000.0,51000.0);
	vec3 u = base + 0.15915494309 * dot(eye.xz,cross_axis) / layers;
	vec3 peaks = vec3(textureLod(ridge_profile,vec2(u.x,0.5),0.0).r,
		textureLod(ridge_profile,vec2(u.y,0.5),0.0).g,
		textureLod(ridge_profile,vec2(u.z,0.5),0.0).b);
	peaks -= (eye.y+2.4) / layers;
	float mu = max(0.0,dot(xz,normalize(light.xz+vec2(0.0001))));
	float east = pow(mu,5.0);
	vec3 edge = peaks - ray.y;
	vec3 w = clamp(fwidth(edge)*0.77,vec3(0.00036),vec3(0.0028));
	vec3 mask = smoothstep(-w,w,edge);
	float hot = east*(0.23 + 0.77*dawn);
	float day = smoothstep(-0.15,0.02,light.y);
	float blue = 1.0 - day;
	float foot = exp(-max(ray.y,0.0)*39.0);
	vec3 haze = max(sky_c - fire,vec3(0.0));
	vec3 high = mix(vec3(0.42,0.51,0.65),vec3(0.060,0.073,0.099),dawn);
	vec3 low = mix(vec3(0.26,0.345,0.426),vec3(0.034,0.046,0.062),dawn);
	high *= day;
	low *= day;
	high += blue * vec3(0.0065,0.0105,0.018);
	low += blue * vec3(0.0041,0.0071,0.012);
	vec3 blush = day*hot*vec3(0.056,0.025,0.018);
	float ridge = weather_n(vec3(16.0*xz.x,ray.y*11.7,16.0*xz.y));
	float light_face = weather_n(vec3(7.0*xz.x+ray.y*4.0,ray.y*9.0,7.0*xz.y));
	// Shallow cross-lit fans break up the nearest foothills. Their
	// projected origin follows the ridge itself, including in a moving view.
	float h = max(ray.y + (eye.y+2.4)/layers.z,0.0);
	vec3 fold = vec3(u.z*119.0+h*9.5,h*8.7,0.76);
	float gully = weather_n(fold+0.21*light_face);
	float lit = weather_n(fold+0.21*light_face+vec3(0.036,0.015,0.0));
	float spur = clamp(0.61*(gully-0.5)+1.47*(gully-lit),-0.36,0.41);
	vec3 far_c = high + blush;
	far_c = mix(far_c,min(haze,high*2.2),0.17 + 0.08*ridge);
	vec3 mid_c = mix(high,low,0.50) + blush*0.43;
	mid_c *= 0.90 + 0.14*light_face + 0.08*ridge + 0.19*spur;
	vec3 near_c = low*(0.75+0.27*light_face+0.19*ridge+0.42*spur) + blush*0.16;
	// Two veils settle into the basin, leaving the ridge tops clear.
	float veil = exp(-max(0.0,h+0.018*(ridge-0.52))*48.0);
	vec3 basin = mix(high*1.16,low,0.11) + blush*0.58;
	near_c = mix(near_c,basin,veil*0.68);
	mid_c = mix(mid_c,basin,veil*0.41);
	vec3 result = mix(sky_c, far_c + fire*0.94, mask.x);
	result = mix(result, mid_c + fire*0.80, mask.y);
	result = mix(result, near_c + fire*0.72, mask.z);
	// Dust suspended between the two low ridges, most visible at grazing angles.
	float haze_weight = clamp(0.88*foot + 0.16*ridge*mask.z,0.0,0.98);
	result = mix(result, mix(high,low,0.28)+blush*0.27+fire, haze_weight);
	float view_weight = (1.0 - smoothstep(4100.0,14500.0,eye.y)) * (1.0-smoothstep(0.10,0.15,ray.y));
	return mix(sky_c,result,view_weight);
}

vec3 weather_sky(vec3 clear, vec3 ray, vec3 eye, vec3 L, vec3 fire) {
	float y = max(ray.y,0.0);
	float low_sun = (1.0-smoothstep(0.045,0.285,L.y))*smoothstep(-0.12,0.018,L.y);
	float side = max(0.0,dot(ray,L));
	float east = side*side*side;
	vec3 sky_c = clear;
	// Cold dry air in the west, a thinner orange band toward the sun.
	float horizon = exp(-y*12.0);
	vec3 blues = mix(vec3(0.53,0.65,0.83),vec3(0.28,0.40,0.64),horizon);
	sky_c *= mix(vec3(1.0),mix(blues,vec3(1.05,0.85,0.72),east),low_sun);
	sky_c += vec3(0.161,0.033,0.012)*low_sun*east*horizon;
	sky_c += fire;

	sky_c = weather_strata(sky_c,ray,eye,L,fire,max(g_blast_age,0.0),1e9);
	if (ray.y < 0.15 && ray.y > -0.5) {
		sky_c = uplands(sky_c,ray,eye,L,low_sun,fire);
	}
	return sky_c;
}

// Close surfaces on the five street cars. The wheel profile, lamp rim and
// hubcap are modelled. Local radial coordinates keep the smaller features
// attached even when a cap or a wheel turns on its side.

float coach_line(float d, float half_width, float aa) {
	return (1.0 - smoothstep(half_width - aa, half_width + aa, abs(d))) * min(1.0, half_width / aa);
}

vec3 coach_sky(vec3 reflected, vec3 point, float chrome) {
	// A narrow dark horizon separates the ground from the sky.
	float y = reflected.y + 0.017 * sin(reflected.x * 12.0 + point.z) + 0.009 * cos(reflected.z * 16.0);
	float skyline = smoothstep(-0.027, 0.086, y);
	vec3 ground = mix(vec3(0.25, 0.173, 0.106), vec3(0.47, 0.36, 0.225), smoothstep(-0.8, -0.07, y));
	vec3 sky = mix(vec3(0.71, 0.81, 0.94), vec3(0.134, 0.264, 0.451), smoothstep(0.03, 0.72, y));
	float ridge = 1.0 - smoothstep(0.019, 0.043 + 0.073 * (1.0 - chrome), abs(y - 0.026));
	float extent = 0.5 + 0.5 * sin(reflected.x * 19.0 - 4.1 * reflected.z);
	float buildings = smoothstep(0.29, 0.84, extent) * (1.0 - smoothstep(0.075, 0.17, abs(y - 0.047)));
	vec3 light = mix(ground, sky, skyline) * (1.0 - 0.81 * ridge) * (1.0 - 0.67 * buildings);
	float metal = pow(sat(dot(reflected, g_sun_dir)), mix(36.0, 77.0, chrome));
	return light + vec3(1.0, 0.89, 0.73) * metal * (1.08 + 4.35 * chrome);
}

void dress_steel(inout vec3 alb, inout vec3 emis, inout float rough,
		inout float spec, inout float metal, inout vec2 nxy, vec3 local,
		vec3 view_dir, vec3 normal_world, vec2 radial, int layer,
		int role, float gloss, float daylight) {
	bool chrome = layer == 22;
	float ct = chrome ? 1.0 : 0.0;
	float fresnel = pow(sat(1.0 + dot(view_dir, normal_world)), 3.0);
	vec3 ref = reflect(view_dir, normal_world);
	vec3 env_col = coach_sky(ref, local, ct);
	if (chrome || (role == R_BODY && layer == 0)) {
		float coat = chrome ? 0.70 : (0.057 + 0.29 * fresnel);
		vec3 enamel = mix(vec3(0.71, 0.80, 0.85), vec3(1.0), fresnel);
		vec3 wash = chrome ? enamel : mix(vec3(0.7), min(alb * 1.83 + 0.28, vec3(1.0)), 0.33);
		emis += env_col * wash * coat * daylight * gloss;
		rough = mix(rough, chrome ? 0.154 : 0.241, gloss);
		spec = mix(spec, 0.66, gloss);
		nxy = mix(nxy, vec2(0.5), 0.81 * gloss);
		if (chrome) {
			metal = max(metal, 0.86 * gloss);
			// A cap has a circular stamped relief inside the rolled lip.
			if (radial.y > 3.5) {
				vec2 p = radial - vec2(0.0, 5.0);
				float r = length(p);
				float aa = max(fwidth(r) * 0.61, 0.006);
				float grooves = coach_line(r - 0.798, 0.031, aa) + coach_line(r - 0.666, 0.022, aa);
				float highlight = coach_line(r - 0.748, 0.019, aa);
				emis *= 1.0 - 0.83 * grooves;
				emis += vec3(0.56, 0.59, 0.67) * highlight * daylight * gloss;
				alb *= 1.0 - 0.44 * grooves;
			}
		} else {
			// A little sky fill in the shadow of each door and wing.
			emis += alb * daylight * (0.052 + 0.066 * smoothstep(0.29, 0.91, local.y));
		}
	} else if (role == R_METAL && layer == 0 && radial.y > 7.5) {
		// Fluted headlamp with a darker reflector around the centre.
		vec2 uv = radial - vec2(0.0, 9.0);
		float r = length(uv);
		float aa = max(0.005, fwidth(r) * 0.7);
		float ribs = (0.5 + 0.5 * cos(uv.x * 47.1)) * (1.0 - smoothstep(0.026, 0.10, fwidth(uv.x)));
		float line = coach_line(r - 0.827, 0.036, aa);
		float dark = coach_line(r - 0.686, 0.117, aa);
		float bulb = 1.0 - smoothstep(0.13, 0.29, length(uv + vec2(0.01, 0.06)));
		vec3 base = mix(vec3(0.103, 0.097, 0.081), vec3(0.66, 0.612, 0.46), ribs);
		alb = mix(alb, base * (1.0 - 0.68 * dark), 0.91);
		emis += daylight * gloss * (env_col * (0.19 + 0.39 * ribs) + vec3(0.56) * line + vec3(0.47) * bulb);
		rough = 0.21;
		spec = 0.71;
	}
}

void dress_wheel(inout vec3 alb, inout vec3 emis, inout float rough, inout float spec,
		inout float metal, vec2 p, vec2 axial, float daylight, float dirt) {
	float r = max(length(p), 0.00001);
	float aa = max(fwidth(r) * 0.56, 0.001);
	float face = smoothstep(0.3, 0.44, axial.x);
	float wear = 1.0 - smoothstep(0.69, 0.98, r);
	float a = atan(p.y, p.x + 0.000001);
	vec3 rubber = mix(vec3(0.022, 0.019, 0.017), vec3(0.049, 0.048, 0.042), wear);
	float lip = coach_line(r - 0.851, 0.012, aa) + coach_line(r - 0.889, 0.009, aa);
	float read = 1.0 - smoothstep(0.08, 0.19, aa);
	float band = (smoothstep(0.61 - aa, 0.61 + aa, r) - smoothstep(0.799 - aa, 0.799 + aa, r)) * face * axial.y;
	float grooves = coach_line(abs(axial.x) - 0.166, 0.029, aa);
	float blocks = smoothstep(0.17, 0.44, cos(a * 54.0 + abs(axial.x) * 9.0));
	float tread = max(grooves, 0.52 * blocks) * smoothstep(0.92, 0.98, r);
	float lug = smoothstep(0.88, 1.0, cos(a * 5.0)) * coach_line(r - 0.24, 0.051, aa);
	float slot = smoothstep(0.31, 0.71, sin(a * 5.0 + 1.28)) * coach_line(r - 0.467, 0.047, aa);
	vec3 steel = vec3(0.41, 0.39, 0.33) * (0.56 + 0.24 * p.y);
	steel *= 1.0 - 0.87 * slot;
	steel *= 1.0 - 0.51 * coach_line(r - 0.157, 0.049, aa);
	rubber *= 1.0 + 0.36 * lip * read - 0.65 * tread * read;
	rubber = mix(rubber, vec3(0.71, 0.661, 0.519), band);
	float hub = 1.0 - smoothstep(0.56 - aa, 0.56 + aa, r);
	vec3 material = mix(rubber, steel, hub);
	alb = mix(material, alb, sat(0.51 * dirt));
	float line = coach_line(r - 0.552, 0.031, aa);
	emis += (material * 0.18 + (0.23 * lug + 0.29 * line) * read) * daylight * (1.0 - 0.79 * dirt);
	rough = mix(0.84, 0.38, hub);
	metal = 0.31 * hub;
	spec = mix(0.145, 0.51, hub);
}

// Both the distant sky and the image inside the volume silhouette use
// exactly the same world-space strata, ambient light, wind and time.
// clip_distance is the distance to the shaded surface along the actual ray.
vec3 weather_strata(vec3 surface, vec3 ray, vec3 eye, vec3 L, vec3 fire, float t, float clip_distance) {
	float y = max(ray.y,0.0);
	float low_sun = (1.0-smoothstep(0.045,0.285,L.y))*smoothstep(-0.12,0.018,L.y);
	float side = max(0.0,dot(ray,L));
	float east = side*side*side;
	vec3 sky_c = surface;
	if (ray.y > 0.007 && eye.y < 11500.0) {
		// Intersect a high, stretched sheet of cirrus. A small elevation term
		// softens the tangent projection near the curved horizon.
		float layer_dist = max(1.0,8300.0 - eye.y) / sqrt(y*y + 0.013);
		vec2 wind = vec2(6.7,-2.3)*t;
		vec2 ground = ray.xz * layer_dist + eye.xz - wind;
		vec3 p = vec3((ground.x + 0.29*ground.y)*0.000008,0.72+t*0.000047 + ray.y*0.17,
			(ground.y - 0.14*ground.x)*0.000019);
		float curls = weather_n(p*vec3(1.3,1.0,1.1));
		float broad = weather_n(p*0.45+vec3(0.8,0.6,0.3));
		float hair = weather_n(p * vec3(2.6,2.1,4.0)+vec3(0.01,0.0,curls*0.085));
		float cover = clamp(0.54*broad+0.31*curls+0.15*hair,0.0,1.0);
		// Keep the upper sky quiet so a growing silhouette is always readable.
		float sky_fade = smoothstep(0.018,0.123,y)*(1.0 - smoothstep(0.31,0.79,y));
		float veil = (smoothstep(0.40,0.71,cover)*0.59+0.012)*sky_fade;
		float blue_hour = 1.0 - smoothstep(-0.14,0.0,L.y);
		vec3 cooler = mix(vec3(0.62,0.76,0.93),vec3(0.125,0.132,0.180),low_sun);
		vec3 warmer = mix(vec3(1.05,1.05,1.08),vec3(0.46,0.258,0.192),low_sun);
		vec3 ice = mix(cooler,warmer,clamp((curls*0.8+hair*0.32)*east+0.09,0.0,1.0));
		ice = mix(ice,vec3(0.016,0.023,0.038),blue_hour);
		float out_high = 1.0 - smoothstep(6300.0,8400.0,eye.y);
		sky_c = mix(sky_c,ice+1.18*fire,veil*out_high*smoothstep(layer_dist*0.91,layer_dist*1.08,clip_distance));

		// A separate bank lower down, passing through the light at a grazing
		// angle. Offset sampling yields a silver or peach upper edge.
		if (y < 0.36 && eye.y < 3500.0) {
			float d = max(1.0,3050.0 - eye.y)/sqrt(y*y+0.0015);
			// A gently curved deck avoids stretching a horizontal sheet to
			// infinity. Its altitude still determines the near occlusion test.
			float dome = max(1.0, 3050.0-eye.y)/sqrt(y*y+0.036);
			vec2 world = eye.xz + ray.xz*dome - 0.49*wind;
			vec3 p2 = vec3(world.x*0.000048,0.27+t*0.00005+ray.y*1.26,world.y*0.000033);
			float ca = weather_n(p2*0.55+0.4);
			vec3 texel = p2+vec3(0.5+ca*0.065,ca*0.089,0.3);
			float cb = weather_n(texel);
			float cc = weather_n(p2*vec3(3.6,3.8,2.2)+0.23+0.12*cb);
			float v = ca*0.39 + cb*0.42 + cc*0.19;
			float k = smoothstep(0.45,0.65,v);
			float bank = smoothstep(0.021,0.081,y)*(1.0 - smoothstep(0.16,0.36,y));
			float shadow = weather_n(texel+vec3(L.x*0.013,0.029,0.014));
			float edge = clamp(0.41 + 2.12*(cb-shadow) + 0.57*(0.5-cc),0.0,1.0);
			vec3 cloud = mix(ice*0.46,ice*(1.49+east*0.47),edge);
			cloud += low_sun*east*edge*vec3(0.19,0.086,0.037);
			cloud += fire*(0.95+edge*0.58);
			sky_c = mix(sky_c,cloud,smoothstep(d*0.92,d*1.08,clip_distance)*bank*k*0.74*(1.0-smoothstep(2050.0,3050.0,eye.y)));
		}
		// A narrow patch of low scud. This is a finite cloud bank with two
		// dissolving ends, visible between the eye and the rising plume.
		if (y < 0.28 && eye.y < 2180.0) {
			float ds = max(1.0,2040.0-eye.y) / sqrt(y*y+0.00036);
			vec2 sc = eye.xz + ray.xz * ds - wind * 0.61;
			vec3 p3 = vec3((sc.x+sc.y*0.08)*0.000032,0.38 + t*0.000069,sc.y*0.000033);
			float folds = weather_n(p3 + vec3(0.62,0.4,0.14));
			float bits = weather_n(p3*vec3(3.2,1.3,1.72) + folds*0.067);
			float wisps = weather_n(p3*vec3(6.7,1.14,3.8) + 0.3);
			float c = clamp(0.61*folds+0.28*bits+0.11*wisps,0.0,1.0);
			float local_weight = 1.0 - smoothstep(0.0,1.0,
				abs(sc.y+17800.0+2680.0*(c-0.52)+0.085*sc.x)/1860.0);
			float ends = 1.0 - smoothstep(7400.0,14400.0,abs(sc.x+280.0));
			float edge = clamp(0.43+(sc.y+17740.0)*0.00059+0.55*(bits-0.5),0.0,1.0);
			float k = smoothstep(0.27,0.62,c)*local_weight*ends*0.28;
			k *= smoothstep(ds*0.958,ds*1.042,clip_distance);
			k *= smoothstep(0.02,0.075,y)*(1.0-smoothstep(0.18,0.265,y));
			vec3 spray = mix(ice*0.65,ice*1.52,edge);
			spray += mix(vec3(0.13,0.14,0.16),vec3(0.23,0.124,0.068),low_sun)*edge*(1.0-blue_hour);
			sky_c = mix(sky_c,spray+fire*1.12,k);
		}
	}
	return sky_c;
}

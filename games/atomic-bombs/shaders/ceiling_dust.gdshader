// A few grains at the beam joints, a larger shower at the front. Analytic particle paths
// allow reverse playback as well as a genuinely still pause. All coordinates in room metres.
shader_type spatial;
render_mode cull_disabled, depth_draw_never, ambient_light_disabled;
uniform vec2 ages = vec2(-1.);
uniform float force = 0.;
uniform float light = 1.;
uniform float ceiling = 3.74;
uniform int seam_base = 2150;
uniform float first_tap = 3.24;
varying float fog;
varying float glint;
varying float opacity;

float hash(float n) {
	vec3 v = fract(n*vec3(.1031,.1021,.0973));
	v += dot(v,v.yzx+33.33);
	return fract((v.x+v.y)*v.z);
}

void vertex() {
	float id = float(INSTANCE_ID)+27.;
	float v1 = hash(id);
	float v2 = hash(id+22.);
	float v3 = hash(id+203.);
	float v4 = hash(id+330.);
	bool early = v3 < .115;
	float t = early ? ages.x : ages.y;
	bool chip = v1 > .924;
	bool puff = v1 < .023;
	float speed = mix(2.2,6.,v2);
	float offset = .038 + 1.36*pow(hash(id+48.),3.);
	if (early) offset = .06+1.86*hash(id+74.);
	float age = max(.0,t-offset);
	float fall = 4.9*age*age/(1.+age*speed);
	if (chip) fall = 4.9*age*age/(1.+age*.42);
	vec3 p = vec3((hash(id+74.1)-.5)*7.8, ceiling - fall - .12, mix(-3.15,-.65,v4));
	if (early || puff) {
		float seam = floor(hash(id+7.)*7.);
		p.x = -2.63 + seam*.876 + .08*(v2-.5);
		p.z = -3.08 + .27*v4;
	}
	float h = clamp(age, .0, 9.);
	p.z += (early ? .06 : .23)*force*h + .09*sin(h*2.7+v1*64.)*h;
	p.x += .093*cos(h*1.6+v3*49.)*h;
	float r = mix(.00095,.0041,v3);
	if (chip) r = .006 + .007*v4;
	if (early) r *= .8;
	if (puff) r = .055 + .15*h;
	bool plaster = INSTANCE_ID >= seam_base;
	if (plaster) {
		// Once the first shower has died away, two imperfect seams give
		// up their grip. The first large flake lands on the sill with the
		// grit recording. Everything is a direct sample of the room clock.
		float sign_x = v2 < .42 ? -1. : 1.;
		float second = v3 > .81 ? .57 : 0.;
		float delay = float(INSTANCE_ID == seam_base ? 0. : second + .43*v4*v4);
		float span = .72 + .26*v1;
		float hit = ages.y - first_tap - delay;
		float fall_age = clamp(1.+hit/span,0.,1.);
		float hop = max(hit,0.);
		float wave = min(hop,.61);
		float settle = abs(sin(19.*wave))*exp(-wave*7.)*(1.-smoothstep(.38,.61,wave));
		float edge = sign_x*(v3>.81 ? .87 : 1.49);
		p = vec3(edge+.112*(v1-.5),mix(2.396,-.467,fall_age*fall_age),-3.101+.14*v4);
		p.x += (.14+.22*v2)*sign_x*(v3-.4)*(fall_age+wave)+.031*sin(v3*8.+fall_age*6.2);
		p.y += (.17+.23*v3)*settle;
		p.z += .06*fall_age+.09*wave;
		age = hit+span;
		h = clamp(age,0.,span+.61);
		r = .0036+.0092*v1*v1;
		early = false;
		puff = false;
		chip = true;
	}
	vec3 sz = vec3(r,chip ? r*.53 : r*1.2,1.);
	float a = h*(chip ? 21. : .45)+v1*35.;
	vec2 q = mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a))) * (VERTEX.xy * sz.xy);
	vec3 view = (VIEW_MATRIX*vec4(p,1.)).xyz;
	float far_enough = smoothstep(.60,1.3,-view.z);
	opacity = smoothstep(.0,.08,age)*(1.-smoothstep(3.,7.,age))*smoothstep(-1.68,-1.3,p.y);
	opacity *= far_enough * (early ? .68 : 1.) * smoothstep(.0,.42,force+v2*.28);
	opacity *= smoothstep(v2-.15,v2+.15, force*1.68);
	if (puff) opacity *= .065;
	if (plaster) {
		opacity = far_enough*smoothstep(.0,.06,age)*smoothstep(.01,.47,force);
		opacity *= (1.-smoothstep(5.4,8.5,ages.y))*(.67+.33*v1);
	}
	glint = .24+.42*v4+.28*pow(max(0.,sin(h*15.+v4*12.)),4.);
	if (plaster) glint = min(1.,glint*1.57);
	fog = puff ? 1. : 0.;
	if (opacity < .0008) q = vec2(0.);
	VERTEX = (INV_VIEW_MATRIX * vec4(view+vec3(q,.0),1.)).xyz;
	NORMAL = (INV_VIEW_MATRIX*vec4(.0,.0,1.,.0)).xyz;
}

void fragment() {
	vec2 uv = UV*2.-1.;
	float d = dot(uv,uv);
	float feather = mix(.7,.0,fog);
	ALPHA = opacity * (1.-smoothstep(feather,1.,d)) * mix(1.,exp(-d*4.),fog);
	ALBEDO = vec3(.34,.285,.212)*glint;
	EMISSION = ALBEDO*(.08+light*.23);
	ROUGHNESS = .91;
	SPECULAR = .09;
}

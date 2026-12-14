// A street camera and two live traces. Unlike synthetic text painted on a flat quad,
// a frozen launch and a backwards seek recover the same point on the phosphor and trace.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, ambient_light_disabled;

uniform sampler2D street_camera : source_color, filter_linear, repeat_disable;
uniform int channel = 0;
uniform float signal_age = 0.;
uniform float ground_time = -1.;
uniform float air_time = -1.;
uniform float street_time = -1.;
uniform float shake_level = 1.;
uniform float power = 1.;
uniform float signal_live = 0.;
uniform float night_gain = 1.;
uniform float camera_gain = 1.;
uniform float relay = 0.;
uniform float search_time = -1.;
uniform float standby = 0.;

float hash(vec2 p) {
	vec3 v = fract(vec3(p.xyx)*vec3(.1031,.1021,.0973));
	v += dot(v,v.yzx+33.33);
	return fract((v.x+v.y)*v.z);
}
float signal(float at, float wind, float x) {
	bool air = channel == 2;
	float q = x*(air ? 3.64 : 4.1) + signal_age*(air ? .33 : .59) + (air ? 8.21 : 0.);
	float t = at - (1.-x)*3.38;
	float envelope = step(0., t) * (exp(-max(0.,t)*1.32)*.37 + exp(-max(0.,t)*.24)*.066);
	float attack = exp(-640.*t*t);
	float amplitude = shake_level * (envelope*(sin(t*38.) + .42*cos(t*89.) + .30*cos(t*137.)) + attack);
	float tremor = sin(q*4.5)*.018 + cos(q*19.)*.006 + .011*sin(q*2.7);
	if (air) {
		tremor = tremor*.46 + .008*sin(q*2.3)*sin(q*37.) + .009*cos(q*12.);
	}
	return .52 + .018*(hash(vec2(floor(q*71.),777.))-.5) + tremor + wind * .032 * sin(q*125.) + amplitude;
}
float line_trace(float ts, float wind, vec2 st) {
	float y = signal(ts,wind,st.x);
	float d = abs(y-st.y);
	float w = max(.002, .50*fwidth(st.y)) + .33*min(.13, fwidth(y));
	return (1.-smoothstep(.0, w*1.52, d))*.96 + exp(-d*43.)*.23;
}

void fragment() {
	vec2 xy = UV * 2. - 1.;
	vec2 st = xy * (1. + dot(xy,xy)*.026) * .5 + .5;
	float edge = clamp(1. - .24*dot(xy,xy),.25,1.);
	float lines = .945 + .055*cos(st.y*804.0)/(1.+fwidth(st.y)*36.);
	float noise = hash(floor(vec2(225.,148.)*st) + vec2(floor(signal_age*24.), 6.));
	vec3 glow;
	if (channel == 0 && signal_live > .5) {
		float drop = smoothstep(.02,.24,street_time);
		float cut = 1.-smoothstep(.45,1.15,street_time);
		float jump = exp(-abs(street_time-.13)*11.);
		float streak = hash(vec2(floor(st.y*34.),floor(signal_age*17.)));
		vec2 fetch = st + vec2(streak*jump*.12, jump*.084);
		float roll = exp(-24.*abs(st.y - (signal_age+5.88)*1.95));
		fetch += vec2((streak-.5)*.008+roll*.06,.014*sin(signal_age*32.))*relay;
		float luma = dot(texture(street_camera, clamp(fetch, vec2(0.), vec2(1.))).rgb, vec3(.22,.67,.11));
		float screen = 1. - exp(-luma*camera_gain);
		float collapse = smoothstep(.30,.64,street_time);
		float ghost = exp(-abs(st.y-.5)*68.)*collapse*cut;
		float fog = mix(.011+.047*noise, .068*noise+.14*streak, jump);
		float line = ((mix(screen*.49,noise*.23,drop)+fog)*(1.-collapse)+ghost);
		// Once the street is gone, never replay its final frame. A narrow
		// raster opens on noise, rolls down once and pinches to a weak dot.
		// The afterglow follows the launch clock, even on a backward seek.
		float s = search_time;
		if (s > 0. && s < 1.67) {
			float rise = smoothstep(.014,.29,s);
			float fall = smoothstep(.71,1.,s);
			float width = mix(.029,.456,rise)*(1.-.94*fall);
			float height = .006 + (.34+.029*sin(s*12.))*rise*(1.-fall);
			float centre = .5+.047*sin(s*5.2)*rise*(1.-fall);
			vec2 off = st - vec2(.5,centre);
			off.x += (streak-.5)*.084*rise*(1.-fall);
			float skirt = 1.-smoothstep(.84,1.,abs(off.x)/width);
			float gate = skirt*(1.-smoothstep(.77,1.04,abs(off.y)/height));
			float sweep = exp(-24.*abs(off.y+.31-.69*s));
			float bar = exp(-abs(off.y)*115.)*skirt*(1.-rise+fall);
			float hiss = .022+.104*noise+.046*streak+.146*sweep;
			float dot_hold = exp(-length(st-.5)*77.)*.54*fall*exp(-max(0.,s-1.)*7.);
			line += smoothstep(0.,.07,s)*(1.-smoothstep(1.,1.16,s))*(gate*hiss+.34*bar)
				+ dot_hold*(1.-smoothstep(1.43,1.67,s));
		}
		glow = vec3(.44,1.,.74) * (line*(1.-relay*.67) + (noise*.034+roll*.075)*relay);
	} else if (channel == 0) {
		glow = vec3(.002,.003,.004);
	} else {
		vec2 grid = vec2(16.,8.);
		vec2 g = abs(fract(st*grid+.5)-.5);
		vec2 width = fwidth(st * grid);
		vec2 wire = 1.-smoothstep(vec2(.0), width*.77+.011, g);
		float gain = .34 + .24*st.x + .24*hash(vec2(floor(st.x*134.),2.));
		float trace = line_trace(channel == 1 ? ground_time : air_time,channel == 1 ? .15 : .065,st);
		float centre = exp(-180.*abs(st.y-.5));
		float dot_mark = exp(-80.*abs(st.x-.977)) * trace;
		vec3 phosphor = channel == 1 ? vec3(.34,1.,.53) : vec3(.60,1.,.36);
		glow = phosphor * (.013+.016*max(wire.x,wire.y)+.012*centre+gain*trace+.69*dot_mark);
	}
	EMISSION = glow * (lines*power*night_gain*edge) * vec3(.87,1.,.93);
	if (channel == 0 && signal_live > .5 && street_time > .24) {
		// With the raster gone the convex tube shows the swinging lamp,
		// a cold strip from the window and the pilot below the screen.
		float when = max(air_time,0.);
		float swing = shake_level * sin(when*3.45)*exp(-when*.224);
		vec2 pos = st + VIEW.xy*vec2(.236,.35);
		float arc = pos.y-.235-.091*pow(pos.x-.53,2.)+.058*swing;
		float bar = exp(-abs(arc)*64.)*(1.-smoothstep(.13,.32,abs(pos.x-.52-.087*swing)));
		float slit = exp(-abs(pos.y-.41+.035*xy.x)*13.)*(1.-smoothstep(.0,.8,abs(pos.x-.42)));
		float led = exp(-19.*length(pos-vec2(.84,.68)));
		float fade = smoothstep(.36,.98,street_time);
		EMISSION += fade*edge*(vec3(.014,.026,.032)*slit + vec3(.105,.071,.042)*bar*power
			+ vec3(.15,.016,.004)*(led+.066)*standby)*night_gain;
	}
	ALBEDO = vec3(.008,.015,.011)*edge;
	ROUGHNESS = .24;
	METALLIC = .015;
	SPECULAR = .24;
}

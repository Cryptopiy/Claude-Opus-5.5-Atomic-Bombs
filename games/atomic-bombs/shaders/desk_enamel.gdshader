// The worn edges are geometric. UV2 contains bevel exposure and a short ray visibility bake.
// The desk only reflects local sources, with a planar solution for the illuminated instruments.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, ambient_light_disabled;

uniform sampler2D enamel : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D finish : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D enamel_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D marks : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool bench = false;
uniform vec3 lamp_weights = vec3(1.);
uniform float receiver_glow = 0.;
uniform float dimmer = 1.;
uniform vec3 glass_base;
uniform vec3 pen;
uniform float angle;
uniform float power = 1.;
uniform float light_leak = 0.0;
uniform float standby = 0.;
global uniform vec4 g_ambient;
global uniform float g_night;
varying vec3 place;
varying vec3 world_n;

void vertex() {
	place = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
	world_n = mat3(MODEL_MATRIX) * NORMAL;
}

float sat(float v) { return clamp(v, 0.0, 1.0); }

void fragment() {
	vec2 uv = UV * 1.18;
	vec3 raw = texture(enamel, uv).rgb;
	vec3 normal = texture(enamel_normal, uv).xyz;
	float finish0 = texture(finish, uv).r;
	float streak = texture(marks, uv * vec2(.68, .47)).r;
	float pits = texture(marks, uv * vec2(3.2, 2.4)).r;
	float rust = sat(17. * (raw.r - raw.g + .004)) * smoothstep(.042, .11, raw.r);
	float graze = smoothstep(.19, .45, streak + pits * .62);
	float bare = sat(graze * (.18 + .70 * UV2.x) + UV2.x * .31 + .76 * rust);
	float occ = mix(.13, 1., smoothstep(.0, 1., UV2.y));
	vec3 pigment = raw * vec3(1.48, .98, 1.0) * (.92 + streak * .72);
	if (bench) pigment *= vec3(.73, .79, .95);
	ALBEDO = mix(pigment, mix(vec3(.24, .225, .18), vec3(.19, .049, .014), rust), bare);
	if (bench && world_n.y > .65) {
		// The horizontal return is recessed below the screen bank and collects dust on that seam.
		occ *= mix(.19, 1., smoothstep(0., .09, place.z + 1.979));
		vec2 d = place.xz - glass_base.xz;
		float r = length(d);
		occ *= .26 + .74*smoothstep(.03, .074, r);
		// Soft contact, and the elongated reflection of the foot seen here at a grazing angle.
		float shade = length(vec2(d.x + .50*d.y, (d.y-.046)*.47));
		occ *= .60 + .40 * smoothstep(.016, .066, shade);
		d = place.xz - pen.xz;
		vec2 axis = vec2(cos(angle), -sin(angle));
		d -= axis * clamp(dot(axis, d), -.102, .103);
		occ *= 1.0 - .79*(1.-smoothstep(.002, .013, length(d)))*(1.-smoothstep(.01,.08,abs(pen.y-place.y)));
	}
	// The three steel inserts are pitched back 38 degrees. Register the
	// marks to the casting so the moving eye sees the real panel plane.
	float polish = 0.;
	float dye = 0.;
	vec2 yz = place.yz + vec2(.354,2.064);
	float depth = dot(yz,vec2(.615661,.788011));
	vec2 face = vec2(place.x,dot(yz,vec2(.788011,-.615661)));
	vec2 aa = max(vec2(.00034),fwidth(face)*.55);
	if (!bench && abs(depth-.007)<.0009 && abs(place.x)<1.527 && abs(face.y)<.149) {
		float rack = round(face.x/1.064);
		face.x -= 1.064*rack;
		// A thumb polishes an arc next to a knob. Dust collects under it.
		vec2 dial = vec2(abs(face.x-.2445)-.0615,face.y+.054);
		float r = length(dial);
		float rim = r+.004*(.5-pits)+.008*(.32-streak);
		polish = (1.-smoothstep(.034,.062,rim))*(.38+.62*smoothstep(-.022,.017,-dial.y));
		occ *= .54+.46*smoothstep(.031,.049,r);
		vec2 light_pos = dial-vec2(0.,.108);
		occ *= .6+.4*smoothstep(.023,.035,length(light_pos));
		vec2 aa2 = max(aa,vec2(.0005));
		float wear = .71+.29*smoothstep(.06,.41,pits+.24*streak);
		// Worn ivory calibration arcs with dark red end stops.
		float slot = smoothstep(-.018,-.012,dial.y);
		float arc = (1.-smoothstep(.00072,.00102+aa2.x,abs(r-.0425)))*slot;
		float tick = 1.-smoothstep(.0018,.0023+aa2.x,abs(dial.x));
		dye = max(arc,tick*smoothstep(.041,.042,dial.y)*(1.-smoothstep(.047,.048,dial.y)));
		// The channel code is a strip of one, two or three bars. It stays
		// readable from both sides of the desk without any UI overlay.
		float code = clamp(round((face.x-.131)/.012),0.,rack+1.);
		float bar = 1.-smoothstep(.0024,.0030+aa2.x,abs(face.x-.131-.012*code));
		bar *= 1.-smoothstep(.006,.0064+aa2.y,abs(face.y-.114));
		float stop = (1.-smoothstep(.0018,.0028+aa2.x,abs(dial.x+.039)))*
				(1.-smoothstep(.005,.006+aa2.y,abs(dial.y-.001)));
		float readable = 1.-smoothstep(.004,.012,aa.y);
		dye = max(dye,bar)*wear*readable;
		ALBEDO = mix(ALBEDO,vec3(.18,.137,.078),polish*(.58+.42*graze));
		ALBEDO = mix(ALBEDO,vec3(.67,.58,.39),dye);
		ALBEDO = mix(ALBEDO,vec3(.36,.038,.018),stop*wear*readable);
	}
	ALBEDO *= occ;
	ROUGHNESS = clamp(finish0 * (bench ? .66 : .94) + .43*(streak-.17) - .17*bare, .14, .84);
	ROUGHNESS = mix(ROUGHNESS,.26,.63*polish);
	METALLIC = mix(mix(bench ? .38 : .14, .82, max(bare,polish)),.05,dye);
	NORMAL_MAP = vec3(mix(vec2(.5), normal.xy, 1.55), 1.);
	SPECULAR = .54;
	vec3 n = normalize(world_n);
	vec3 sky = g_ambient.rgb * g_ambient.a;
	EMISSION = ALBEDO * (sky * (.026 + .26 * sat(n.y - n.z)) + vec3(.031,.026,.016)*power);
	// The task lamps graze the control bank. Preserve its olive paint
	// between indicators without washing out the unlit faces of the CRTs.
	float panel = exp(-abs(place.z+2.02)*1.64) * exp(-abs(place.y+.31)*2.3);
	float wax = smoothstep(.03,.62,streak+.28*pits);
	EMISSION += power*g_night*panel*(ALBEDO*vec3(.18,.153,.116)
		+ vec3(.0038,.0037,.0028)*occ*(.63+.89*wax));
	// The red lamp behind the observer reaches the bench before the
	// ceiling tubes catch. The location is fixed, including during a pan.
	float red = exp(-abs(place.x-1.38)*.57)*(.61+.39*graze);
	EMISSION += standby * vec3(.057,.0041,.0019)*red*occ*(.47+2.8*ALBEDO);
	// A shallow diffuse bounce below the panel lamps and a reflected line on the worn steel.
	if (bench && n.y > .6) {
		vec3 eye = normalize(CAMERA_POSITION_WORLD - place);
		vec3 ray = reflect(-eye, normalize(n + vec3(normal.x-.5, 0., normal.y-.5) * 1.85));
		vec3 hi = vec3(0.);
		for (int k = 0; k < 3; k++) {
			float x0 = float(k-1)*1.064;
			vec3 delta = vec3(x0+.183, -.297, -2.078) - place;
			float len = length(delta);
			float cs = sat(dot(ray, normalize(delta)));
			float show = exp(-abs(len-.47)*3.9);
			hi += vec3(1., .32, .047)*lamp_weights[k] * (pow(cs,380.+1700.*(1.-ROUGHNESS))*1.74 + pow(cs,120.)*.19 + .025*exp(-len*4.)) * show;
			vec3 intercept = place + ray * max(.0, (-2.05-place.z)/min(-.01,ray.z));
			float dx = abs(intercept.x - x0 + .168);
			// The dark receiver cannot leave a green stain on the desk.
			// The separate traces on the two right tubes keep running.
			float live = k == 0 ? receiver_glow : 1.;
			hi += vec3(.16,.88,.39)*exp(-25.*max(.0, dx-.13))*exp(-43.*abs(intercept.y+.36))*.034*live;
			if (k == 0) {
				vec3 red_dir = normalize(vec3(x0+.306,-.297,-2.078)-place);
				float pilot = pow(sat(dot(ray,red_dir)),245.)+.044*exp(-len*4.);
				hi += vec3(.68,.031,.009)*(1.-lamp_weights[k])*pilot*show;
			}
		}
		// The bright strip low on the sky is wider and cooler than the indicator reflections.
		EMISSION += hi * occ * dimmer * power;
		EMISSION += sky * .11 * (1.-.35*g_night) * occ * sat(-ray.z) * (.82+.4*graze);
		vec2 dw = place.xz - glass_base.xz;
		float seam = exp(-abs(place.z+1.68)*3.7);
		vec3 wash = mix(vec3(.0041,.0068,.0107),vec3(.0126,.0078,.0036),exp(-abs(dw.x)*4.3));
		EMISSION += wash*occ*(.44+.29*wax+.47*graze)*g_night*seam*(.31+.69*power);
		float ring = length(vec2(dw.x + .43*dw.y, dw.y*.7));
		EMISSION += vec3(1.0,.48,.13)*exp(-400.*abs(ring-.05)) * (.13 + light_leak*.1) * dimmer;
	}
}

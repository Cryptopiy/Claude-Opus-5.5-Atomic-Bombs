// Concentric capillary waves, lateral slosh and a raised meniscus.
// The front shell distorts the actual bench. A bright strip in the rim is
// the image of the window, while the nearby pilot is reflected on its right.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, specular_schlick_ggx, ambient_light_disabled;
uniform sampler2D opaque : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D mist : filter_linear_mipmap, repeat_enable;
uniform int part = 0; // 0 walls, 1 lip and foot, 2 water column, 3 free surface
uniform vec2 times;
uniform float strength = 1.;
uniform float light = 1.;
uniform float reflection = 1.;
global uniform vec4 g_ambient;
varying vec3 local;
varying vec3 world_normal;
varying vec3 in_room;

float packet(vec2 x, float t, float speed) {
	float d = length(x - vec2(.003,-.009));
	float ray = t-d*8.6;
	float arrival = max(.0, ray);
	float a = smoothstep(.0,.067,ray) * exp(-arrival*1.65);
	return a * sin(arrival*49.2*speed) * (1.-.39*smoothstep(.0,.06,d));
}

float surface(vec2 x) {
	float a = max(times.x,0.);
	float b = max(times.y,0.);
	float slow = sin(a*18.)*exp(-a*1.1) * .029;
	float fast = sin(b*19.31)*exp(-b*1.32) * .255;
	float wave = packet(x, times.x, 1.) + .42*packet(x, times.x-.43, 1.15);
	wave += 1.75*packet(x,times.y,.87) + .62*packet(x,times.y-.28,.97);
	return strength*((x.y+.33*x.x)*(fast+slow) + .00174*wave + .00045*sin(20.*a)*exp(-a));
}

void vertex() {
	if (part == 2 || part == 3) {
		VERTEX.y += surface(VERTEX.xz) * smoothstep(.022,.11,VERTEX.y);
		if (part == 3) {
			float h = surface(VERTEX.xz);
			vec2 d = vec2(.00023,.0);
			vec2 slope = vec2(h-surface(VERTEX.xz+d),h-surface(VERTEX.xz+d.yx))/d.x;
			float lip = smoothstep(.0495,.052,length(VERTEX.xz));
			NORMAL = normalize(vec3(slope.x,1.,slope.y) - vec3(VERTEX.x,.0,VERTEX.z)*lip*17.);
		}
	}
	local = VERTEX;
	world_normal = mat3(MODEL_MATRIX)*NORMAL;
	in_room = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
}

void fragment() {
	vec3 n = normalize(world_normal);
	vec3 eye = normalize((INV_VIEW_MATRIX * vec4(VIEW,0.)).xyz);
	float fresnel = pow(1.-clamp(dot(n,eye),.0,1.), 4.);
	vec3 ray = reflect(-eye,n);
	float rim = 1.-smoothstep(.0,.0036,abs(local.y-.1775));
	float foot = 1.-smoothstep(.0,.013,abs(local.y-.0105));
	float l = max(light,.06);
	// Match the width of the cylinder on screen at both normal eye level
	// and when bringing the lens in to examine the water. Glass sides alone
	// displace the image very little. The filled part acts as a curved lens.
	float width = .0265*PROJECTION_MATRIX[0][0]/max(.08,length(in_room-CAMERA_POSITION_WORLD));
	vec2 bend = vec2(-NORMAL.x*width*(part == 2 ? 1.37 : .088), .00045*NORMAL.y);
	if (part == 3) {
		vec3 through_ray = refract(-eye,n, .7502);
		vec3 under = in_room + through_ray*clamp((in_room.y+.47)/max(.015,-through_ray.y),0.,.122);
		vec4 desk_uv = PROJECTION_MATRIX*VIEW_MATRIX*vec4(under,1.);
		vec2 local_uv = desk_uv.xy/max(.01,desk_uv.w);
		bend = clamp(vec2(.5+local_uv.x*.5,.5-local_uv.y*.5)-SCREEN_UV, vec2(-.07),vec2(.07));
	}
	vec3 through = textureLod(opaque, clamp(SCREEN_UV + bend, vec2(.001), vec2(.999)), 0.).rgb;
	vec3 window = g_ambient.rgb * (.35 + g_ambient.a*1.15) + vec3(.016,.020,.027);
	vec3 lamp = vec3(1.,.372,.073)*l;
	float key = pow(max(.0,dot(normalize(vec2(ray.x,ray.z)+.0001),normalize(vec2(.46,-.84)))),85.);
	float beam = smoothstep(-.2,.06,ray.y)*(1.-smoothstep(.60,.78,ray.y));
	float contact = smoothstep(.0,.008,local.y);
	ALBEDO = vec3(.01,.015,.022);
	ROUGHNESS = .27;
	SPECULAR = .19;
	METALLIC = .05;
	vec3 sky_strip = window*beam*smoothstep(-.41,.4,-ray.z);
	vec3 glow = (through*vec3(.87,.96,.96) + key * lamp * .66) * contact;
	glow += sky_strip*(.15+.81*fresnel);
	glow += foot*window*.18 + lamp*(.1+fresnel)*(.04+.12*foot);
	glow += lamp*pow(max(0.,dot(n,normalize(vec3(.29,.0,1.)))),53.)*.086;
	float alpha = clamp(.13+fresnel*.78+.52*foot,.0,.93);
	if (part == 1) {
		float rebate = pow(abs(n.y),5.);
		glow = through*.52 + window*(.11+.42*rebate) + lamp*key*1.76 + lamp*(.04+fresnel*.25);
		glow *= .46+.54*beam;
		alpha = .51+.24*rebate;
	} else if (part == 2) {
		glow *= vec3(.67,.84,.93);
		alpha += .63;
	} else if (part == 3) {
		// Intersect the actual opening. The reflection of the dark mullion
		// bends into several arcs with the first travelling ripple.
		vec2 pane = in_room.xy + ray.xy * (in_room.z+3.38)/max(.04,-ray.z);
		float frame = abs(abs(pane.x)-2.424);
		float strip = 1.-smoothstep(.015,.103,frame);
		float sky = smoothstep(-.44,-.25,pane.y)*(1.-smoothstep(2.42,2.52,pane.y));
		sky *= smoothstep(.04,.31,-ray.z)*(1.-strip*.92);
		vec3 glint = min(window,vec3(.34)) * vec3(.45,.71,1.09)*(.12+smoothstep(-.29,.87,pane.y));
		float facet = smoothstep(.0,.62,abs(n.x)+abs(n.z));
		float ring = smoothstep(.0495,.052,length(local.xz));
		vec3 bounced = (glint+.029*vec3(.29,.50,.96))*sky + lamp * (.004+.12*strip+.36*key);
		float reflectivity = clamp(.082+.84*fresnel+.17*facet,.0,.91);
		glow = mix(through*vec3(.56,.74,.72),bounced,reflectivity);
		glow += ring*(.095*window+.074*lamp) + (glint+.1*lamp)*facet*.42;
		glow += (.15*window+.33*lamp)*smoothstep(.064,.12,abs(n.x-.31*n.z)) * (.19+sky*key);
		alpha = .75+.13*ring;
		SPECULAR = .071;
		ROUGHNESS = .105;
		ALBEDO = vec3(.002,.003,.004);
	} else {
		vec2 layer = vec2(atan(local.x, local.z)*.063, local.y);
		float residue = smoothstep(.188,.51,texture(mist,layer*4.31).r);
		vec2 uv = layer*254.;
		vec2 id = floor(uv);
		vec3 rng = fract(vec3(id.xyx)*vec3(.1031,.1021,.0973));
		rng += dot(rng,rng.yzx+31.71);
		rng = fract((rng.xxy+rng.yzz)*rng.zyx);
		float rad = .071+.158*rng.y;
		vec2 q = fract(uv)-.5 + .38*(rng.xy-.5);
		float dd = length(q);
		float feather = clamp(.48*length(fwidth(uv)),.009,.35);
		float bubbles = smoothstep(.975,.997,rng.z) * (1.-smoothstep(rad-feather,rad+feather,dd));
		bubbles *= (1.-smoothstep(.085,.113,local.y))*smoothstep(.019,.028,local.y);
		bubbles *= (.15+.85*smoothstep(-rad,.5*rad,q.y-.28*q.x))*min(1.,.112/feather);
		glow += (lamp * .22 + window * .72)*(residue*.26 + bubbles*.82) + lamp*pow(fresnel,2.)*.18;
		alpha += residue*.16 + bubbles*.19;
	}
	EMISSION = glow + window*.059*rim*reflection;
	ALPHA = min(1.,alpha);
}

// Splintered studs, short timbers and torn panels over a crushed core.
// COLOR = footprint half extents, yaw, final height.
// INSTANCE_CUSTOM = arrival, main material, ignition, seed.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_disabled;

#include "res://shaders/terrain_common.gdshaderinc"
#include "res://shaders/atmos.gdshaderinc"
#include "res://shaders/range_v2_common.gdshaderinc"

#include "res://shaders/range_v2_weather.gdshaderinc"

uniform sampler2DArray cladding : source_color, filter_linear_mipmap, repeat_enable;
uniform float fx_hidden = 0.0;
varying vec4 v_finish;
varying vec3 v_piece;
varying vec3 v_pos;

void vertex() {
	vec4 c = COLOR;
	vec4 i = INSTANCE_CUSTOM;
	vec3 start = MODEL_MATRIX[3].xyz;
	float t = g_blast_age - i.x;
	float cover = smoothstep(0.27, 1.27, t);
	float px = max(c.x, c.y) * abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y / max(length(start - CAMERA_POSITION_WORLD), 0.5);
	float charred = i.z < 0.0 ? 0.0 : smoothstep(0.0, mix(6.6, 14.0, i.w), g_blast_age - i.z);
	v_piece = vec3(UV2, i.y);
	v_finish = vec4(i.w, charred, t, VERTEX.y);
	v_pos = VERTEX;
	if (UV2.x > 4.5) {
		// The big pieces hit first. A few curling sheets escape through
		// the open frame and stay aloft after the dust has moved on.
		// Seed every path from its own lot and let it land on local ground.
		float id = floor(24.*UV2.y+.5);
		float j = hrand(i.w,id,11.);
		float a = hrand(i.w,id,12.);
		float u = hrand(i.w,id,13.);
		float life = t - (.21 + 1.94*j*j);
		float visibility = smoothstep(25.,78.,px);
		if (life > 0. && visibility > 0. && fx_hidden < .5 && !IN_SHADOW_PASS) {
			float span = 4.14 + 5.18*a;
			float f = sat(life/span);
			float age = min(life,span);
			float settle = 1.-smoothstep(.76,1.,f);
			float turn = age*(2.15+1.6*u) + 6.28*j;
			float swirl = sin(turn*.83+4.31*a);
			float az = id*2.39996 + i.w*3.1;
			vec2 local = vec2(cos(az),sin(az))*c.xy;
			vec2 foot = mat2(vec2(cos(c.z),-sin(c.z)),vec2(sin(c.z),cos(c.z)))*local;
			vec2 travel = vec2(.8,.33)*(.37+u);
			foot += travel * (age + 1.2*sin(3.14*f));
			foot += vec2(-.34,.83)*sin(1.74*turn+swirl)*(.31+.36*a)*settle;
			float flutter = sin(2.31*turn+1.44*swirl);
			float loft = mix(1.56,3.54,u)*(1.-f)
				+ sin(3.14159265*f)*(.81+2.3*a+.28*swirl+.13*flutter);
			float pitch = (1.43*sin(turn)+.91*flutter)*settle;
			mat3 tilt = rot_axis(vec3(0.,1.,0.), .64*turn+.31*swirl)
				*rot_axis(normalize(vec3(.4+u,0.,1.)),pitch);
			vec3 sheet = VERTEX*visibility*smoothstep(.0,.11,life);
			sheet.y += sheet.x*sheet.z*(3.74*flutter*settle);
			float ground = rendered_ground(start.xz + foot);
			VERTEX = vec3(foot.x,ground-start.y+loft+.018,foot.y) + tilt*sheet;
			NORMAL = tilt*NORMAL;
			v_pos = sheet+vec3(u,j,a)*8.6;
			v_finish.w = .34 + .55*settle;
		} else {
			VERTEX = vec3(0.);
		}
	} else if (UV2.x > 3.5) {
		// These smaller pieces leave the eaves in several waves. A compact
		// closed-form arc and two short hops let them come to rest on the
		// actual local terrain. No simulation state survives a seek or reset.
		float id = floor(57.0*UV2.y + 0.5);
		float j = hrand(i.w,id,7.0);
		float a = hrand(i.w,id,8.0);
		float u = hrand(i.w,id,9.0);
		float elapsed = t - (0.055 + 0.55*j*j);
		float visibility = IN_SHADOW_PASS ? 1.0 : smoothstep(8.0,34.0,px);
		if (elapsed > 0.0 && visibility > 0.0 && fx_hidden < 0.5) {
			float theta = 2.39996*id + (i.w-0.5)*1.21;
			vec2 r = vec2(cos(theta),sin(theta));
			r /= max(abs(r.x),abs(r.y));
			float co = cos(c.z);
			float si = sin(c.z);
			vec2 edge = mat2(vec2(co,-si),vec2(si,co))*(r*c.xy);
			vec2 out_dir = normalize(edge+vec2(0.001,0.0));
			vec2 drift = normalize(start.xz-g_blast_center.xz+vec2(0.0,0.001));
			float flight = 0.75 + 0.76*u + 0.16*a;
			float f = sat(elapsed/flight);
			float tail = max(0.0,elapsed-flight);
			float b1 = sat(tail/(0.23+0.22*u));
			float b2 = sat((tail-0.23-0.22*u)/0.16);
			float hop = (0.54+u)*b1*(1.0-b1) + 0.32*b2*(1.0-b2);
			float slide = f*(1.78-0.78*f)+0.083*b1+0.029*b2;
			vec2 toss = out_dir*(1.61+4.91*a) + drift*(1.17 + 3.95*u);
			vec2 foot = edge*(0.79+0.23*j) + toss*slide;
			float above = mix(1.75,3.81,a) * clamp(c.w,0.61,1.54);
			float lift = above*(1.0-f) + 4.0*(0.52+1.75*u)*f*(1.0-f) + hop;
			float rest = 6.2831853*(j + 0.12*id);
			float spin = 6.2831853*(2.0+u*3.0)*(1.0-f) + hop*2.1;
			mat3 tilt = rot_axis(vec3(0.0,1.0,0.0), rest+spin*0.73) *
				rot_axis(normalize(vec3(0.28+a,0.0,1.0)),spin);
			vec3 local = VERTEX*visibility*smoothstep(0.0,0.032,elapsed);
			float ground = rendered_ground(start.xz + foot);
			VERTEX = vec3(foot.x,ground-start.y+lift+0.012,foot.y)+tilt*local;
			NORMAL = tilt*NORMAL;
			v_pos = local+vec3(u,j,a)*7.9;
			v_finish.w = 0.78-0.39*b1;
		} else {
			VERTEX = vec3(0.0);
		}
	} else if (cover > 0.003 && (IN_SHADOW_PASS || px > 1.35) && fx_hidden < 0.5) {
		vec3 coord = VERTEX;
		vec3 n = NORMAL;
		// Mirror both axes together to preserve the winding of the boards.
		float flip = i.w < 0.5 ? -1.0 : 1.0;
		coord.xz *= flip;
		n.xz *= flip;
		if (i.w > 0.25 && i.w < 0.75) {
			coord.xz = vec2(coord.z, -coord.x);
			n.xz = vec2(n.z, -n.x);
		}
		vec3 scale = vec3(c.x, c.w, c.y);
		float co = cos(c.z);
		float si = sin(c.z);
		mat2 az = mat2(vec2(co, -si), vec2(si, co));
		vec2 foot = az * (coord.xz * c.xy);
		float phase = UV2.x > 0.5 ? 0.10 * UV2.y : 0.0;
		float fill = smoothstep(0.27 + phase, 1.27 + phase, t);
		float lift = mix(-0.15, coord.y * c.w, fill);
		if (UV2.x > 0.5) {
			// A last short settling movement after the heavy joists arrive.
			float wobble = max(0.0, t - 0.97 - phase);
			lift += 0.11 * UV2.y * abs(sin(13.0 * wobble)) * exp(-4.4 * wobble);
		}
		float ground = rendered_ground(start.xz + foot);
		VERTEX = vec3(foot.x, ground - start.y + lift, foot.y);
		n /= max(scale, vec3(0.05));
		n.xz = az * n.xz;
		NORMAL = normalize(n);
		v_pos = coord * scale;
	} else {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 n = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
	float part = v_piece.x;
	float pick = fract(v_piece.y + v_finish.x);
	float surface = v_piece.z;
	float seed = v_finish.x;
	float weather = vnoise3(v_pos * 0.97 + vec3(seed * 26.0));
	float grain = vnoise3(v_pos * 5.7 + vec3(0.13, 1.53, 0.83));
	float fuel = v_finish.y;
	float soot = (0.18 + 0.80 * fuel) * smoothstep(0.14, 0.71, weather * 0.79 + grain * 0.21);
	bool core = part < 0.5;
	bool stone = surface > 0.5 && surface < 1.5 && (part > 1.5 || pick < 0.54);
	bool tin = surface > 1.5 && pick < 0.73;
	vec2 tile = core ? v_pos.xz * 0.79 : UV * vec2(0.91, 0.17) + vec2(0.15, 0.54) * pick;
	float id = core ? 25.0 : (pick < 0.64 ? 31.0 : 32.0);
	if (stone) {
		id = pick < 0.44 ? 11.0 : 7.0;
	} else if (tin) {
		id = pick < 0.32 ? 16.0 : 17.0;
	} else if (part > 3.5) {
		id = pick < 0.17 ? 25.0 : (pick < 0.6 ? 32.0 : 31.0);
	} else if (part > 2.5) {
		id = 32.0;
	}
	vec3 grain_col = texture(cladding, vec3(tile, id)).rgb;
	vec3 char_col = texture(cladding, vec3(v_pos.xz * 1.51, 33.0)).rgb;
	vec3 alb = core ? grain_col * vec3(0.49, 0.40, 0.315) : grain_col * 0.81;
	if (!core && !stone && !tin && pick > 0.82) {
		alb = mix(alb, vec3(0.37, 0.39, 0.317), 0.71);
	}
	alb *= mix(0.58, 1.25, pick);
	alb = mix(alb, vec3(0.24, 0.192, 0.142) * (0.71 + grain * 0.38), (core ? 0.18 : 0.11) + 0.11 * max(n.y, 0.0));
	alb = mix(alb, char_col * 0.34 + vec3(0.019, 0.014, 0.011), soot);
	float shade = mix(0.38, 1.0, smoothstep(0.02, 0.74, v_finish.w));
	if (core) {
		shade *= 0.74;
	}
	float pockets = smoothstep(0.63, 0.81, grain) * smoothstep(0.55, 0.72, weather) * fuel;
	// The gaps stay warm after the timbers land. Let each strip of
	// exposed grain catch, dim under ash and lift again independently.
	float bed = max(v_finish.z, 0.0);
	float ember = 0.5 + 0.5 * sin(1.37 * bed + 13.0 * weather + seed * 32.0);
	float flutter = 0.5 + 0.5 * sin((6.4 + 2.9 * grain) * bed + 24.0 * pick);
	float flicker = (0.59 + 0.41 * flutter) * (0.35 + 0.65 * ember);
	float ash = exp(-bed / 128.0);
	EMISSION = vec3(2.81, 0.311, 0.039) * pockets * flicker * ash;
	if (!tin && !stone && fuel > 0.012 && part < 3.5) {
		float split = vnoise3(v_pos * vec3(13.6, 8.4, 9.1) + vec3(seed*17.0));
		float crack = 1.0 - smoothstep(0.015,0.099,abs(split-0.47+0.19*(grain-0.5)));
		float bank = smoothstep(0.49,0.72,0.47*grain+0.53*weather+0.048*ember);
		float exposed = mix(0.54,1.0,smoothstep(0.2,0.95,-n.y));
		float heat = bank * fuel * ash * exposed * smoothstep(0.36,1.44,bed);
		EMISSION += heat*(vec3(0.98,0.10,0.012)*(0.38+flicker)
				+ vec3(3.7,0.62,0.038)*crack*(0.32+0.79*ember));
	}
	if (part > 4.5) {
		// Never bright white confetti. Alternate dusty fibre and roof felt;
		// warm one ragged edge, then let it cool well before landing.
		vec3 fibre = mix(vec3(.061,.047,.034),vec3(.48,.394,.267),smoothstep(.33,.73,pick));
		float edge = smoothstep(.5,.79,grain*.72+weather*.28);
		alb = mix(fibre*(.72+.38*grain),char_col*.26,(.16+.74*fuel)*edge);
		EMISSION = vec3(.32,.048,.007)*edge*fuel*(1.-smoothstep(.82,4.7,bed));
	}
	ALBEDO = alb * shade;
	ROUGHNESS = tin ? 0.69 : 0.94;
	SPECULAR = 0.0;
	AO = shade;
	AO_LIGHT_AFFECT = 0.31;
	FOG = atm_fog(CAMERA_POSITION_WORLD, wp);
}

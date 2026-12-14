// V3 / Salt Light. Bounded world-space density, no billboard basis, no cross-faded quads.
// The incoming buffer only supplies artistic cue start times, sizes and a deterministic phase.
// The optional stage clock is independent of every gameplay/system clock.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_front, depth_test_disabled, unshaded, shadows_disabled, fog_disabled;
#include "res://shaders/atmos.gdshaderinc"
global uniform vec4 g_sun_light;
global uniform vec4 g_ambient;
global uniform float g_night;
global uniform float g_blast_age;
uniform sampler3D turbulence : filter_linear, repeat_enable;
uniform sampler3D cells : filter_linear, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform int v3_skip_kind = 0;
uniform float fx_hidden = 0.0;
uniform bool stage = false;
uniform float stage_seconds = 0.0;
uniform float stage_glint = 0.0;
uniform float gain = 1.;
uniform int sample_cap = 12;
varying flat vec3 extent;
varying flat vec3 center;
varying flat vec3 paint;
varying flat vec4 style;
varying flat float px;
varying flat int family;
varying vec3 surface;

void vertex() {
	vec4 c = COLOR;
	vec4 cue = INSTANCE_CUSTOM;
	float clock = stage ? stage_seconds : g_blast_age;
	float age = clock - cue.x;
	float t = max(0.,age);
	float seed = fract(cue.w);
	int kind = int(floor(cue.w + 0.0001));
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 mid = origin;
	vec3 radius = vec3(1.);
	float strength = 0.;
	vec3 tint = vec3(0.39,0.335,0.27);
	float bend = 0.0;
	// Each source changes shape in its own local frame. Wide groups are shallow,
	// with different lengths on both horizontal axes, never aligned to the lens.
	float size = max(c.x,.5);
	float feath = fract(seed*37.31+.075);
	float wobble = fract(seed*97.72+.21);
	if(kind == 1) {
		float r = max(1.05,size*(.225+.13*feath));
		float open = smoothstep(0.,1.4+wobble,t);
		float h = clamp(c.y*(.24+.4*open)+min(t,4.)*(.46+.47*feath),1.2,r*3.1+3.4);
		float spread = 1.+.23*open;
		radius = vec3(r*spread,h*.69,r*(.69+.38*wobble)*spread);
		mid += vec3(.51*open*r, .36*h, (feath-.54)*r);
		float tail = min(cue.y+1.65+1.8*seed, cue.z+.48);
		strength = fract(c.z)*smoothstep(0.,.32,t)*(1.-smoothstep(tail-1.6,tail,clock))*(.45+.56*feath);
		tint = mix(vec3(.24,.215,.198),vec3(.69,.64,.59),clamp(floor(c.z)*.01+.15,0.,1.));
		bend = .41;
	} else if (kind == 2) {
		float h = max(1.,min(c.y,(1.9+feath)*t+1.));
		float r = 1.32*size+h*(.25+.13*wobble);
		radius=vec3(r,.58*h,r*(.68+.37*feath));
		mid+=vec3(.20*h,.46*h,-.09*h)+(vec3(seed-.5,0.,wobble-.5))*.15*h;
		strength=smoothstep(0.,2.+feath,t)*(1.-smoothstep(9.,42.,t)*step(.5,c.z))*(.92+.64*seed);
		tint=mix(vec3(.125,.111,.094),vec3(.255,.239,.226),c.z);
		bend=.52;
	} else if (kind == 3) {
		float w = size*(.43+.09*feath);
		radius=vec3(w,max(.6,c.y*(1.1+.77*seed)),w*(.57+.25*wobble));
		mid+=vec3(min(8.,.45*t),.31*radius.y,-min(4.,.23*t));
		strength = c.z*.65*smoothstep(0.,.3,t)*(1.-smoothstep(1.2,9.+seed*4.,t))*(1.-smoothstep(cue.z,cue.z+.35,clock));
		tint=vec3(.53,.465,.355);
	} else if (kind == 4) {
		float open = smoothstep(.0,.97,t);
		float w = size*(.29+.40*open)+.61*t;
		float h = max(1.,c.y*(.18+.53*open)+.19*t);
		radius=vec3(w,h,w*(.58+.42*feath));
		mid+=vec3(.38*t+.38*w*(wobble-.5),h*.43,-.24*t+.31*w*(seed-.5));
		strength = c.z*1.73*smoothstep(.0,.28,t)*(1.-smoothstep(1.05,7.85,t));
		tint=cue.y<.5?vec3(.44,.347,.26):vec3(.49,.448,.401);
		bend=.18;
	} else if (kind == 5 || kind == 6 || (stage && kind == 7)) {
		// Purely authored cloud / market motifs: local half-widths, opacity,
		// appearance cue and fade, independent from range geometry or events.
		float open = smoothstep(0.,max(.08,cue.y),t);
		radius=max(vec3(.12),c.xyz*(.24+.76*open));
		mid += vec3(.09,.44,-.06)*c.y*open;
		strength = c.w*smoothstep(0.,min(.55,cue.y*.39),t)*(1.-smoothstep(cue.z*.57,cue.z,t));
		if(stage && kind==6 && c.y<2.86){
			// Local curls drift and settle instead of stopping in mid-air.
			float roll=smoothstep(.08,max(.57,cue.z-.23),t);
			mid.xz+=vec2(seed-.5,.31+seed*.91)*roll*1.31;
			mid.y-=c.y*.223*roll;
			radius.xz*=1.+.32*roll;
			radius.y*=1.-.33*roll;
			strength*=1.-.29*roll;
		}
		tint=kind==5?vec3(.32,.33,.365):vec3(.54,.44,.36);
		bend=kind==5?.16:.23;
	}
	float dist=max(.2,length(mid-CAMERA_POSITION_WORLD));
	float scale = .5*abs(PROJECTION_MATRIX[1][1])*VIEWPORT_SIZE.y/dist;
	px = scale*max(radius.x,radius.y);
	strength *= smoothstep(.34,1.9,px);
	if (kind==v3_skip_kind || age<=0. || fx_hidden>.5 || strength<.001 || clock<0.) strength=0.;
	extent=max(vec3(.06),radius);
	center=mid;
	family=kind;
	style=vec4(t,seed,strength,bend);
	paint=tint;
	surface=VERTEX*extent;
	VERTEX=strength>.0 ? mid-origin+surface : vec3(0.);
}

void fragment() {
	vec3 eye=CAMERA_POSITION_WORLD-center;
	vec3 dir=normalize(surface-eye);
	vec3 den=sign(dir)*max(abs(dir),vec3(.00001));
	den=mix(den,vec3(.00001),lessThan(abs(den),vec3(.000001)));
	vec3 a=(-extent-eye)/den;
	vec3 b=( extent-eye)/den;
	vec3 lo=min(a,b);
	vec3 hi=max(a,b);
	float start=max(0.,max(lo.x,max(lo.y,lo.z)));
	float finish=min(hi.x,min(hi.y,hi.z));
	float z=textureLod(depth_tex,SCREEN_UV,0.).r;
	vec4 scene=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,z,1.);
	float depth=length(scene.xyz)/max(scene.w,1e-8);
	finish=min(finish,depth);
	if(finish<=start+.001)discard;
	int taps=min(sample_cap, px<8.?3:(px<34.?5:(px<120.?8:12)));
	vec3 step3=(dir/extent)*((finish-start)/float(taps));
	vec3 p=(eye+dir*start)/extent;
	// Stable quadrature (not a time-varying screen dither). The scalar measure
	// is in normalized volume units to keep shallow patches readable from above.
	float ds=length(step3);
	float t=style.x, seed=style.y;
	vec3 scroll=vec3(3.2*seed-.009*t,6.8*seed-t*.046,2.1*seed+.008*t);
	vec3 shear=vec3(style.w,0.,style.w*(seed-.8));
	vec3 total=vec3(0.);
	float tr=1.;
	float glint=stage?stage_glint:0.;
	float coarseness=(family==3 || family==7 || (family==1 && extent.x>12.))?1.18:(family==5?.81:.57);
	if(stage && family==6){
		scroll+=vec3(.079*t,.051*t,-.113*t);
		coarseness=mix(.763,1.13,seed);
	}
	for(int i=0;i<12;i++){
		if(i>=taps||tr<.032)break;
		vec3 u=p+step3*(float(i)+.5);
		vec3 q=u-shear*u.y;
		q.x+=.12*sin(2.4*u.y+seed*6.28+.47*t);
		q.z+=.08*sin(4.4*u.y+seed*8.3+.38*t);
		float border=max(max(abs(u.x),abs(u.y)),abs(u.z));
		float taper=family==2?mix(.24,1.,smoothstep(-1.,.51,u.y)):1.;
		q.xz/=taper;
		vec3 field=q*coarseness+scroll;
		float warp=textureLod(turbulence,field*.73,0.).r-.48;
		float grains=textureLod(cells,field+vec3(.13,-.25,.31)*warp,0.).r;
		float mass=dot(q,q)+.63*warp+.50*(grains-.5);
		float envelope=(1.-smoothstep(.13,1.04,mass))*(1.-smoothstep(.68,.995,border));
		float density=envelope*max(.0,.47+.77*grains+.53*warp);
		if(family==1){
			float scallop=textureLod(turbulence,field*2.35+scroll*.24,0.).r;
			density*=smoothstep(.21,.76,.58*grains+.42*scallop-.61*warp);
		}
		if(family==3||family==4||family==6)density*=1.-.52*smoothstep(-.3,.96,u.y);
		if(family==5||family==7){
			float granule=textureLod(turbulence,field*2.7+scroll*.91,0.).r;
			density*=smoothstep(.19,.62,.32*granule+.64*grains-.38*warp);
			density*=family==7?.77:1.28;
		}
		float opacity=1.-exp(-density*style.z*ds*gain);
		float rim=clamp(.45+.34*u.y+.43*warp+.18*grains,.08,1.);
		vec3 l=paint*(.40+rim*1.11);
		if(family==5){
			float light_side=clamp(.19+.62*rim+.25*dot(q,normalize(vec3(-.75,.71,.21)))+.23*warp,.03,1.);
			l=mix(vec3(.049,.061,.092),vec3(.76,.55,.365),pow(light_side,1.62));
			l+=vec3(1.45,.75,.34)*(glint+.23*exp(-.65*t))*(.23+rim);
		}
		if(family==7){
			l=mix(vec3(.02,.037,.081),vec3(.163,.221,.329),rim);
			l+=vec3(.96,.41,.178)*glint*(.27+rim*.88);
		}
		if(family==6)l*=vec3(.64,.68,.74)*(.61+rim*.65+warp*.45);
		if(family==2)l+=vec3(1.,.31,.064)*exp(-5.*(1.+u.y))*(.62+grains);
		total+=tr*opacity*l;
		tr*=1.-opacity;
	}
	float alpha=1.-tr;
	if(alpha<.001)discard;
	vec3 sky=g_ambient.rgb*g_ambient.w*.91+g_sun_light.rgb*max(g_sun_dir.y,.0)*.49;
	vec3 lit=max(sky*g_exposure,vec3(.066,.075,.097));
	if(stage)lit=mix(vec3(.51,.58,.71),vec3(1.22,1.07,.92),clamp(glint+.2,0.,1.));
	vec4 fog=atm_fog(CAMERA_POSITION_WORLD,center);
	vec3 result=total/max(alpha,.001)*lit;
	if(family==1)result+=vec3(.69,.505,.356)*(.42+.47*style.y);
	ALBEDO=mix(result,fog.rgb,clamp(fog.a,0.,stage?.31:1.));
	ALPHA=clamp(alpha,0.,.991);
}

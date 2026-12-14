shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled, fog_disabled;
#include "res://shaders/salt_beat.gdshaderinc"
global uniform float g_night;
uniform float story_clock=0.;
uniform float flash=0.;
uniform float night_ctl=0.;
uniform float darkness=0.;
varying flat float code;
varying flat float pane;
varying vec3 glass_point;
varying vec2 tile;
void vertex(){
	code=round(COLOR.a*255.);
	pane=fract(INSTANCE_CUSTOM.w);
	tile=VERTEX.xy+.5;
	mat3 xf=mat3(MODEL_MATRIX);
	vec3 center=MODEL_MATRIX[3].xyz;
	vec3 rel=SLpose(xf*VERTEX,center,INSTANCE_CUSTOM,code,story_clock,pane,xf);
	glass_point=center+rel;
	VERTEX=inverse(xf)*rel;
}
void fragment(){
	float grade=SLband(code);
	float age=story_clock-SLstart(code)-pane*.38;
	vec2 site=vec2(.28+.47*pane,.34+.21*fract(pane*12.));
	vec2 delta=tile-site;
	float a=atan(delta.y,delta.x)+pane*6.28;
	float radius=length(delta);
	float tear=age>.0 && grade>.5 && pane+.24*grade>.63?1.:0.;
	float fracture=.0;
	if(tear>.5){
		// Adjacent chords share a vertex. The missing glass has straight torn
		// facets instead of a continuous luminous sine-wave edge.
		float width=6.28318530718/13.;
		float index=floor(a/width);
		float within=a-index*width;
		float h0=fract(sin(mod(index,13.)*41.735+pane*87.61)*258.3);
		float h1=fract(sin(mod(index+1.,13.)*41.735+pane*87.61)*258.3);
		float r0=.159+.144*grade+h0*.215;
		float r1=.159+.144*grade+h1*.215;
		float span=r0*r1*sin(width)/max(.001,r0*sin(within)+r1*sin(width-within));
		float gap=radius-span;
		if(age>.29 && gap<.0)discard;
		float joint=radius*abs(sin(min(within,width-within)));
		fracture=max(1.-smoothstep(.0016,.0048,abs(gap)),.34*(1.-smoothstep(.0007,.0025,joint)));
	}
	vec3 v=normalize(CAMERA_POSITION_WORLD-glass_point);
	vec3 n=normalize(mat3(INV_VIEW_MATRIX)*NORMAL);
	vec3 r=reflect(-v,n);
	float rim=pow(1.-clamp(abs(dot(v,n)),.0,1.),3.);
	float night=max(g_night,night_ctl);
	vec3 air=mix(vec3(.34,.48,.61),vec3(.031,.062,.105),night);
	float sky=smoothstep(.04,.51,r.y);
	vec2 ghost=vec2(atan(r.x,r.z)*8.6+glass_point.x*.017,r.y*14.1+glass_point.y*.14);
	vec2 mask=abs(fract(ghost)-.5);
	float room=(1.-smoothstep(.19,.28,max(mask.x,mask.y)))*step(.05,sin(floor(ghost.x)*7.+floor(ghost.y)*.45));
	float reflection=room*(1.-sky)*(1.-darkness)*step(-.07,r.y);
	vec3 tint=air*(.56+.64*sky)+vec3(.3,.17,.061)*reflection+vec3(.32,.23,.14)*flash;
	tint=mix(tint,mix(vec3(.067,.093,.092),vec3(.019,.032,.039),night),tear*(.61+.28*fracture));
	ALBEDO=tint;
	ALPHA=clamp(.115+.24*rim+.033*sky+.072*tear*fracture,.074,.47);
}

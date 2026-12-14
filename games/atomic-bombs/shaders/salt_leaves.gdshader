shader_type spatial;
render_mode cull_disabled, ambient_light_disabled, fog_disabled;
#include "res://shaders/atmos.gdshaderinc"
#include "res://shaders/salt_urban.gdshaderinc"
global uniform float g_night;
uniform float story_clock=0.;
uniform float night_ctl=0.;
uniform float flash=0.;
uniform float darkness=0.;
varying vec3 world_p;
varying vec3 tint;
void vertex(){
	tint=COLOR.rgb;
	world_p=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	float twig=smoothstep(.35,.9,VERTEX.y);
	VERTEX.x+=.0049*twig*sin(story_clock*1.41+world_p.x*1.87+world_p.y);
}
void fragment(){
	float night=max(g_night,step(.5,night_ctl));
	vec4 air=atm_fog(CAMERA_POSITION_WORLD,world_p);
	float d=SLdepth(air.a,distance(CAMERA_POSITION_WORLD,world_p),night);
	vec3 sky=SLair(air.rgb,night);
	vec3 n=normalize(mat3(INV_VIEW_MATRIX)*NORMAL);
	vec3 rim=tint*(.61+.28*abs(n.y));
	ALBEDO=tint*(1.-d);
	EMISSION=mix(rim*(mix(vec3(1.),SLkey(n,.07)+SLpool(SLurban(world_p.xz),world_p.xz,story_clock,night,.52),night)+vec3(1.34,.83,.47)*flash),sky,d);
	ROUGHNESS=.86;
}
void light(){
	float nl=abs(dot(NORMAL,LIGHT));
	float night=max(g_night,step(.5,night_ctl));
	vec3 l=min(LIGHT_COLOR,vec3(16.))*ATTENUATION*mix(1.,LIGHT_IS_DIRECTIONAL?.054:.197,night);
	DIFFUSE_LIGHT+=(.18+.82*nl)*l*(LIGHT_IS_DIRECTIONAL?.093:.234);
}

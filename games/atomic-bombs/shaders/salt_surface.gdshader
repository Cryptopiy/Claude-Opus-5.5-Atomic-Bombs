// Salt Light : textured masonry, warm rooms, street markings and neon.
// The five light circuits are animation channels only. No post-screen halos.
shader_type spatial;
render_mode cull_back, ambient_light_disabled, fog_disabled;
#include "res://shaders/atmos.gdshaderinc"
#include "res://shaders/salt_urban.gdshaderinc"
global uniform float g_night;
global uniform vec4 g_ambient;
global uniform vec4 g_sun_light;
uniform vec4 lights = vec4(1.);
uniform float glint = 0.;
uniform float stage = 0.;
uniform float darken = 0.;
uniform int audit_group = -1;
uniform float time_s = 0.;
uniform sampler2D asphalt : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D mineral : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
varying flat vec3 paint;
varying flat vec3 size3;
varying flat int family;
varying flat int circuit;
varying flat float phase;
varying vec3 world;
varying vec3 local;
varying vec3 norm;
varying vec3 face;

void vertex() {
	world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	face=NORMAL;
	norm=normalize(MODEL_NORMAL_MATRIX*NORMAL);
	size3=INSTANCE_CUSTOM.xyz;
	local=VERTEX*size3;
	paint=COLOR.rgb;
	family=int(floor(INSTANCE_CUSTOM.w));
	phase=fract(INSTANCE_CUSTOM.w);
	circuit=int(round(COLOR.a*8.));
}
float hash21(vec2 a){
	vec3 p=fract(vec3(a.xyx)*vec3(.1031,.1030,.0973));
	p+=dot(p,p.yzx+33.33);
	return fract((p.x+p.y)*p.z);
}
float rectwin(vec2 f, vec2 h, vec2 aa){
	vec2 t=1.-smoothstep(h-aa,h+aa,abs(f-.5));
	return t.x*t.y;
}
void fragment() {
	vec3 v=CAMERA_POSITION_WORLD-world;
	float dist=max(1.,length(v));
	v/=dist;
	float night=max(g_night,stage);
	vec3 rgb=paint;
	vec3 emission=vec3(0.);
	vec3 n=normalize(norm);
	float sunlight=clamp(dot(n,g_sun_dir),0.,1.);
	float under=clamp(dot(n,normalize(vec3(-.84,.6,.51)))*.38+.55,.18,.98);
	float rim=pow(1.-clamp(dot(v,n),0.,1.),4.);
	float depth=local.y/max(.1,size3.y)+.5;
	float circuit_on=circuit==1 ? lights.x:(circuit==2 ? lights.y:(circuit==3 ? lights.z:(circuit==4 ? lights.w:1.-darken*.95)));
	float h=fract(phase*131.);
	vec4 lot=SLurban(world.xz);
	float grit=SLsoil(world.xz,lot,time_s,1.-smoothstep(47.,160.,dist));
	float marked=0.;
	vec3 warm=mix(vec3(1.,.51,.185),vec3(.56,.81,.97),step(.74,h));
	float tex_lod=1.-smoothstep(230.,720.,dist);
	vec2 uv=abs(face.y)>.6?world.xz:(abs(face.x)>.6?world.zy:world.xy);
	float grain=1.;
	if(tex_lod>.0){
		vec3 rock=texture(mineral,uv*.127).rgb;
		grain=mix(1.,.79+.41*clamp((rock.r+rock.g+rock.b)*1.5,0.,1.),tex_lod);
	}
	if(family==1 && abs(face.y)<.5){
		// Varied rhythms; lower arcade, mullions, recess, lintel and crown.
		float side=abs(face.x)>.5?local.z:local.x;
		float span=abs(face.x)>.5?size3.z:size3.x;
		float floors=max(1.,floor(size3.y/(3.08+.31*h)));
		float bays=max(2.,floor(span/(2.42+1.12*phase)));
		vec2 f=vec2((side/span+.5)*bays,depth*floors);
		vec2 fw=max(vec2(.003),fwidth(f)*.72);
		vec2 cell=floor(f);
		vec2 tile=fract(f);
		float low=1.-step(1.,cell.y);
		float coin=hash21(cell+phase*225.);
		float block=hash21(vec2(floor(cell.x*.33),floor(cell.y*.5))+phase*31.);
		float near=(1.-smoothstep(.26,.87,max(fw.x,fw.y)))*(1.-smoothstep(880.,3260.,dist));
		float broad=1.-smoothstep(.36,1.14,fw.y*.42);
		vec2 half_size=vec2(.258+.10*step(.54,h)+.063*low,.264+.105*low);
		float glass=rectwin(tile,half_size,fw);
		float trim=rectwin(tile,half_size+.045,fw)-glass;
		float sash=1.-smoothstep(.012,.024+fw.x,abs(tile.x-.49));
		float inset=.51+.49*smoothstep(.15,.55,tile.y);
		float band=1.-smoothstep(.015,.045+fw.y,abs(tile.y-.05));
		rgb*=.82+.19*depth+.07*block;
		rgb=mix(rgb,rgb*.46,low*.33+band*.56*near);
		rgb+=vec3(.14,.125,.095)*trim*near;
		vec2 inner=tile+vec2(dot(v,abs(face.x)>.5?vec3(0.,0.,1.):vec3(1.,0.,0.)),v.y)*.105;
		float blind=step(.51,block)*(.38+.62*smoothstep(.08,.14,abs(inner.x-.35)));
		float floor_reflection=pow(max(0.,1.-abs(inner.y-.28)*6.),3.);
		vec3 panes=mix(vec3(.034,.064,.098),vec3(.197,.34,.401),clamp(rim+coin*.19+floor_reflection*.29,.0,1.))*inset;
		panes+=vec3(.079,.063,.034)*(1.-blind)*glass;
		rgb=mix(rgb,panes,glass*near);
		float roll=step(.49,coin+.18*step(.6,block))*inset*(1.-sash*.83);
		float ribbon=.11+.75*rectwin(fract(f*vec2(.26,.51)),vec2(.42,.27),max(vec2(.025),fw*vec2(.26,.51)));
		float banded=mix(.27,ribbon,broad)*(.26+.36*step(.45,block))*(.45+.55*step(.27,phase));
		float room=mix(banded,roll*glass*(.82+.14*blind+.16*floor_reflection),near);
		float course=1.-smoothstep(.006,.026+fw.x,abs(fract(side/6.4)-.5));
		rgb*=1.-course*.25*near;
		rgb*=mix(.48,1.,smoothstep(.0,.31,depth));
		rgb+=vec3(.072,.103,.119)*rim*glass*near;
		float lintel=1.-smoothstep(.025,.055+fw.y,abs(tile.y-.82));
		rgb*=1.-.27*lintel*near;
		marked=room;
		emission=warm*room*circuit_on*(.025+night*.48)*(1.-.16*coin);
		emission+=vec3(.012,.024,.044)*glass*near*(1.-circuit_on)*(.38+rim);
	}else if(family==2){
		if(tex_lod>.0)rgb*=mix(vec3(1.),.66+texture(asphalt,world.xz*.099).rgb*2.7,tex_lod);
		if(n.y>.5){
			float line=max(0.,abs(local.x)-size3.x*.5+.32);
			float edge=smoothstep(.02,.13,line)*(1.-smoothstep(.19,.28,line));
			float dash=(1.-smoothstep(.07,.115+fwidth(local.x),abs(local.x)))*step(.32,fract(local.z/5.));
			rgb=mix(rgb,vec3(.73,.65,.45),clamp(max(edge,dash)*tex_lod*.68,0.,1.));
			float patch=texture(mineral,world.xz*.041).g;
			float pool=exp(-abs(fract((world.z+2166.)/28.)-.5)*8.)*(1.-smoothstep(.2,.52,abs(local.x)/size3.x));
			rgb+=vec3(.08,.11,.14)*rim*(.45+patch);
			emission+=vec3(.086,.045,.018)*night*rim*(.12+smoothstep(.11,.35,patch)*.4+pool*.62)*circuit_on;
		}
	}else if(family==3 && tex_lod>.1){
		vec2 p=fract(world.xz*vec2(.88,1.56));
		rgb*=1.-.33*(1.-smoothstep(.018,.04,min(p.x,p.y)))*tex_lod;
	}else if(family==4 || family==8 || family==9){
		float bead=abs(fract(dot(world.xz,vec2(.46,.51)))-.5);
		float shade=mix(1.,.51+.49*smoothstep(.028,.058,bead),tex_lod*step(1.9,size3.x+size3.z));
		float partition=1.;
		if(family==4 && size3.x>5.){
			float bay=fract(local.x/2.63);
			partition=(.28+.72*step(.43,hash21(floor(vec2(local.x/2.63,world.y/3.7))+phase)))*smoothstep(.028,.075,bay);
		}
		emission=partition*shade*(family==9?vec3(.046,.109,.13):warm)*(family==8?.94:.54)*circuit_on*(.15+.85*night);
		rgb*=.31+.47*circuit_on;
		marked=1.;
	}else if(family==27){
		emission=vec3(1.,.51,.19)*SLglow(world.xz,time_s)*(.071+night*1.53);
		rgb*=.14;
	}else if(family==6){
		// Amber glass. Reflection is local to the lamp faces and cuts with the same window group.
		float xw=abs(face.x)>.5?local.z/size3.z:local.x/size3.x;
		float bevel=1.-smoothstep(.26,.497,abs(xw));
		float flame=exp(-19.*abs(xw+.05*sin(depth*4.)))*smoothstep(.05,.46,depth);
		float windows=step(.53,fract((xw+.14*v.x)*8.))*(1.-smoothstep(.08,.11,abs(depth-.35)));
		vec3 lead=vec3(.99,.44,.151)*(.38+1.11*bevel+.68*flame)*(.58+.62*depth);
		emission=lead*(1.-.025*sin(4.1*time_s))+vec3(.45,.69,1.15)*windows*lights.z;
		emission+=vec3(1.,.79,.4)*rim*.42;
		marked=1.;
	}else if(family==7){
		rgb=mix(rgb,vec3(.05,.07,.08),.5*step(.4,fract((world.x+world.z+world.y)*1.65)));
	}else if(family==10){
		float shutter=step(.73,fract(uv.x/3.2+phase*.18));
		float jamb=smoothstep(.021,.055,abs(fract(uv.x/1.82)-.5));
		float reflection=.5+.5*cos(3.1*uv.x+2.6*v.x+depth*1.9);
		emission=vec3(.003,.007,.013)*(1.+rim*.72+reflection*.36);
		emission+=vec3(.254,.127,.053)*circuit_on*(.41+.56*h)*(.28+.72*shutter)*smoothstep(.12,.83,depth);
		emission*=.38+.62*jamb;
		emission+=vec3(.017,.029,.048)*exp(-17.*abs(depth-.63+.23*v.y))*jamb;
	}else if(family==11){
		rgb*=.84+.16*step(.031,fract(uv.x*5.2));
	}else if(family==12){
		emission=vec3(.21,.125,.055)*(1.-smoothstep(.1,.52,length(local.xz/max(size3.xz,vec2(.04)))));
	}
	if(family==13){
		// Low planted hedges and tree crowns use soft tonal clusters, not emissive cards.
		float twig=hash21(floor(uv*vec2(4.,4.)));
		rgb*=.57+.76*twig+.34*depth;
	}
	if(family==20){
		vec2 course=uv*vec2(2.83,6.52);
		course.x+=.5*mod(floor(course.y),2.);
		float m=min(fract(course.x),fract(course.y));
		rgb*=.7+.3*hash21(floor(course));
		rgb=mix(rgb,vec3(.39,.32,.253),(1.-smoothstep(.03,.086,m))*tex_lod*.74);
	}
	if(family==22){
		float flutes=abs(fract(uv.x*3.1)-.5);
		rgb*=.69+.34*smoothstep(.04,.23,flutes)*tex_lod;
	}
	if(family==28){
		vec3 parking=local;
		float bay=1.-smoothstep(.038,.063+min(.25,fwidth(parking.x)),abs(fract(parking.x/2.83+.5)-.5)*2.83);
		float edge=abs(parking.z)-size3.z*.5;
		float endcap=1.-smoothstep(.043,.069+min(.21,fwidth(parking.z)),abs(edge+.61));
		float stripe=max(bay*smoothstep(-5.3,-4.91,edge),endcap);
		rgb=mix(rgb,vec3(.54,.476,.32),stripe*.67*(1.-smoothstep(.5,1.97,fwidth(parking.z))));
		rgb*=.74+1.98*texture(asphalt,uv*.14).rgb;
	}
	if(family==25){
		vec3 s=texture(mineral,uv*.21).rgb;
		float r=hash21(floor(uv*11.));
		rgb*=.76+.89*s+.23*r;
		rgb*=.84+.21*hash21(floor(uv*1.08));
		rgb*=.76+.31*phase+.21*texture(mineral,uv*.021).g;
		if(paint.g>paint.r*1.11)rgb*=vec3(.72,.72,.69);
	}
	if(family==14){
		float island=1.-smoothstep(.29,.50,length(local.xz/max(size3.xz,vec2(.01))));
		rgb*=.44+island*.19;
	}
	if(family==0 && size3.y>4. && abs(face.y)<.5){
		float joins=smoothstep(.012,.034+fwidth(world.y),abs(fract(world.y*.64)-.5));
		float seam=smoothstep(.012,.028+fwidth(uv.x),abs(fract(uv.x*.37+floor(world.y*.64)*.39)-.5));
		rgb*=mix(1.,.75+.25*min(joins,seam),tex_lod);
		rgb*=.67+.33*smoothstep(.0,.37,depth);
	}
	vec3 day_light=clamp((g_ambient.rgb*g_ambient.w*.84+g_sun_light.rgb*(.18+sunlight*.61))*g_exposure,vec3(.24),vec3(2.3));
	float low=1.-smoothstep(-22.,-10.,world.y);
	float dust_mask=clamp(grit*(.49+grain*.48+hash21(floor(uv*6.71))*.216),0.,.87);
	if(n.y>.41 && low>.21 && size3.y<1.6){
		rgb=mix(rgb,vec3(.42,.325,.245)*grain,dust_mask);
		rgb*=1.-.64*lot.r;
	}
	if(n.y>.4 && size3.y<.85 && low<.15){
		vec2 seam=abs(fract(world.xz*vec2(.17,.43))-.5);
		rgb*=.76+.16*smoothstep(.009,.046,min(seam.x,seam.y))+.21*phase;
	}
	vec3 moon=SLkey(n,rim);
	if(n.y>.48 && low>.21)moon+=vec3(.025,.038,.051);
	if(family==0 && size3.y>9.)moon*=.77+.23*depth;
	vec3 fill=SLpool(lot,world.xz,time_s,night,low)*(.09+low*.54)*(.54+.46*max(.0,n.y));
	if(n.y<-.01)fill*=.24;
	moon+=fill;
	vec3 light=mix(day_light,moon,night);
	float flash_dir=.19+.9*clamp(dot(n,normalize(vec3(-.43,.68,-.56))),0.,1.);
	vec3 color=rgb*grain*(light+glint*vec3(1.86,1.19,.74)*flash_dir)+emission;
	color+=rim*glint*.14;
	if(n.y>.5 && dist<500. && world.x>1880. && world.x<1960. && world.z< -2130. && world.z> -2326.){
		float path=length(vec2(abs(world.x-1920.)-12.,mod(world.z+2180.,28.)-14.));
		float splash=exp(-pow(path*.17,1.68));
		float lamp=exp(-.094*dot(world.xz-vec2(1904.,-2308.),world.xz-vec2(1904.,-2308.)));
		color+=vec3(.069,.035,.012)*night*(splash*lights.z+lamp*1.97);
	}
	if(family==3 && dist<370.)color+=vec3(.005,.007,.011)*rim*night;
	if(family!=6)color*=mix(1.,.82+.18*smoothstep(.03,.31,depth),night);
	vec4 fog=atm_fog(CAMERA_POSITION_WORLD,world);
	float haze=SLdepth(fog.a,dist,night);
	vec3 air=SLair(fog.rgb,night);
	color=mix(color,air,haze);
	if (audit_group>=0){
		int group_id = audit_group>10 ? audit_group-10 : audit_group;
		vec2 addr=group_id==1 ? vec2(4400.,-6400.):(group_id==2?vec2(2840.,-3780.):(group_id==3?vec2(1920.,-2360.):vec2(1020.,-1164.)));
		bool member=circuit==group_id && marked>.07;
		if (audit_group>10)member=member&&distance(world.xz,addr)<63.;
		if (audit_group==23)member=family==15;
		color=member ? vec3(1.,.12,.62):vec3(0.);
	}
	ALBEDO=audit_group<0 ? rgb*(1.-haze)*grain : vec3(.0);
	EMISSION=max(color,vec3(.0))*(audit_group<0?mix(.69,.94,night):1.);
	ROUGHNESS=family==10?.28:.78;
}

void light(){
	float nl=max(0.,dot(NORMAL,LIGHT));
	float night=max(g_night,stage);
	vec3 l=min(LIGHT_COLOR,vec3(17.))*ATTENUATION*mix(1.,LIGHT_IS_DIRECTIONAL?.022:.196,night);
	DIFFUSE_LIGHT+=nl*l*(LIGHT_IS_DIRECTIONAL?.071:.237);
}

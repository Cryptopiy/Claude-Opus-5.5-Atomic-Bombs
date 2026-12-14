// Salt Light street solids. Cast and receive the actual scene shadows. The
// distant window pattern is swapped out, not overlaid on a near pane.
shader_type spatial;
render_mode cull_back, ambient_light_disabled, fog_disabled;
#include "res://shaders/atmos.gdshaderinc"
#include "res://shaders/salt_beat.gdshaderinc"
#include "res://shaders/salt_urban.gdshaderinc"
global uniform float g_night;
uniform float story_clock=0.;
uniform float night_ctl=0.;
uniform float flash=0.;
uniform float darkness=0.;
uniform sampler2D stone:source_color,repeat_enable,filter_linear_mipmap_anisotropic;
uniform sampler2D grain_map:source_color,repeat_enable,filter_linear_mipmap_anisotropic;
uniform sampler2D plaques:filter_nearest,repeat_disable;
varying flat int material_id;
varying flat float rooftop;
varying flat vec3 nominal;
varying flat float parcel_code;
varying flat float fleck;
varying flat int cue;
varying vec3 position_w;
varying vec3 local_v;
varying vec3 face_n;

float salted(vec2 p){
	vec3 z=fract(p.xyx*vec3(.1031,.1030,.0973));
	z+=dot(z,z.yzx+33.33);
	return fract((z.x+z.y)*z.z);
}
void vertex(){
	nominal=vec3(length(MODEL_MATRIX[0].xyz),length(MODEL_MATRIX[1].xyz),length(MODEL_MATRIX[2].xyz));
	material_id=int(floor(INSTANCE_CUSTOM.w));
	parcel_code=round(COLOR.a*255.);
	fleck=fract(INSTANCE_CUSTOM.w);
	cue=int(floor(mod(INSTANCE_CUSTOM.z,128.)*.25+.001));
	rooftop=(INSTANCE_CUSTOM.x<-.5 || cue==28 || cue==29 || cue==30)?1.:.0;
	local_v=VERTEX;
	face_n=NORMAL;
	mat3 transform=mat3(MODEL_MATRIX);
	vec3 origin=MODEL_MATRIX[3].xyz;
	vec3 body=VERTEX;
	if(material_id==23){
		float band=SLband(parcel_code);
		int piece=int(floor(UV.x));
		if(band>1.5 && piece!=2 && piece!=3 && piece!=9){
			// A sculpted dent on one side of the roof; all four tyres stay
			// planted on the bay. Same silhouette in reflections and shadows.
			float f=smoothstep(.35+fleck*.38,1.45+fleck*.5,story_clock-SLstart(parcel_code));
			float d=f*(band>2.5?1.:.54);
			float side=step(.49,fleck)*2.-1.;
			float high=smoothstep(.23,1.67,body.y);
			float dent=1.-smoothstep(.0,1.47,abs(body.z-.66*side));
			float pressure=d*high*(.303+.381*dent+.176*side*body.x);
			body.y-=pressure*.546;
			body.x-=side*pressure*.216;
			body.z+=d*high*.041*sin(body.x*5.6+body.z*4.85+fleck*6.28);
		}
	}
	vec3 rel=SLpose(transform*body,origin,INSTANCE_CUSTOM,parcel_code,story_clock,fleck,transform);
	VERTEX=inverse(transform)*rel;
	position_w=origin+rel;
}
vec2 gaps(vec2 p,float width){
	vec2 aa=clamp(fwidth(p)*.69,vec2(.001),vec2(.5));
	vec2 f=abs(fract(p)-.5);
	return smoothstep(vec2(.5-width)-aa,vec2(.5)+aa,f);
}
void fragment(){
	vec3 ray=CAMERA_POSITION_WORLD-position_w;
	float dist=max(.03,length(ray));ray/=dist;
	vec3 wn=normalize(mat3(INV_VIEW_MATRIX)*NORMAL);
	if((cue>0 || material_id==23) && story_clock>SLstart(parcel_code)){
		vec3 f=cross(dFdx(position_w),dFdy(position_w));
		if(length(f)>.00000001){
			wn=normalize(f)*sign(dot(f,ray));
			NORMAL=normalize(mat3(VIEW_MATRIX)*wn);
		}
	}
	float night=max(g_night,step(.5,night_ctl));
	float near=1.-smoothstep(80.,290.,dist);
	vec3 paint=COLOR.rgb;
	float age=story_clock-SLstart(parcel_code);
	float grade=SLband(parcel_code);
	vec4 lot=SLurban(position_w.xz);
	float live=SLon(parcel_code,story_clock)*(1.-darkness)*(.36+.64*SLglow(position_w.xz,story_clock));
	float grit=SLgrit(lot,story_clock);
	if(material_id==4 || material_id==22)grit=SLsoil(position_w.xz,lot,story_clock,near);
	float low=1.-smoothstep(-22.,-10.,position_w.y);
	float fres=pow(max(0.,1.-abs(dot(wn,ray))),4.);
	vec3 warm=mix(vec3(.86,.43,.112),vec3(.55,.706,.843),step(.73,fleck));
	vec2 uv=abs(wn.y)>.62?position_w.xz:(abs(wn.x)>.62?position_w.zy:position_w.xy);
	vec3 texture_color=near>.01?texture(stone,uv*.211).rgb:vec3(.22);
	float salt=clamp(dot(texture_color,vec3(.67,1.12,.41)),.0,1.);
	float wear=near*(salt-.44);
	vec3 bloom=vec3(.0);
	float rough=.79;
	float metal=.0;
	int m=material_id;
	if(m==23){
		int piece=int(floor(UV.x));
		float damage=step(1.5,grade)*smoothstep(.22,.91,age);
		vec3 reflection=reflect(-ray,wn);
		float sky=smoothstep(-.13,.584,reflection.y);
		float strip=1.-smoothstep(.028,.112,abs(reflection.y-.111+.014*sin(position_w.z*3.)));
		vec3 environment=mix(vec3(.018,.021,.022),vec3(.39,.48,.573),sky);
		environment+=vec3(.094,.144,.171)*strip;
		environment=mix(environment,vec3(.014,.028,.055)*(.31+sky)+vec3(.12,.068,.017)*live*lot.g,night);
		if(piece==0){
			paint*=.703+.061*salt+.272*local_v.y;
			float line=1.-smoothstep(.008,.018+fwidth(local_v.z)*.45,min(abs(abs(local_v.z+.047)-.995),abs(local_v.z+.116)));
			paint*=1.-line*step(.81,abs(face_n.x))*.53;
			paint=mix(paint,vec3(.275,.228,.201)*(.52+.61*salt),damage*.44);
			bloom+=environment*(.177+.346*fres+.142*strip);
			rough=.24+.29*damage;
			metal=.26;
		}else if(piece==1){
			float broken=damage*step(.37,UV.y+.119*grade);
			if(broken>.72 && (UV.y>.4 || (grade>2.5 && UV.y>.154)))discard;
			float wallReflection=.25+.60*smoothstep(.155,.78,fract(reflection.x*4.3+reflection.z*2.7+position_w.x*.021));
			float lower=.43+.57*smoothstep(.91,1.52,local_v.y);
			paint=vec3(.031,.062,.083)*(.53+.348*sky)*lower;
			bloom+=environment*(.386+.407*fres)*(.89-.73*broken)*(.746+.254*wallReflection)*lower;
			paint+=vec3(.048,.059,.063)*broken*step(.112,UV.y);
			metal=.19;rough=.127+.44*broken;
		}else if(piece==2 || piece==7 || piece==4){
			paint=(piece==4?vec3(.213,.168,.13):vec3(.039,.042,.044))*(.64+.44*salt);
			rough=.784;
		}else if(piece==3){
			paint=vec3(.37,.37,.352)*(.67+.34*salt);
			bloom+=environment*.24;
			metal=.72;rough=.29;
		}else if(piece==9){
			float edge=pow(abs(local_v.x)*1.12,4.)+pow(abs(local_v.z)*.501,4.);
			if(edge>.58+.38*salted(floor(position_w.xz*32.)))discard;
			paint=vec3(.037,.042,.049)*(.67+.78*edge);rough=.966;
		}else{
			paint=piece==5?vec3(.522,.516,.422):vec3(.473,.029,.016);
			bloom+=environment*.21;rough=.26;
		}
	}else if(m==1 && abs(face_n.y)<.5){
		float span=abs(face_n.x)>.5?nominal.z:nominal.x;
		float crosspart=abs(face_n.x)>.5?local_v.z:local_v.x;
		vec2 f=vec2((crosspart+.5)*max(2.,floor(span/(2.48+.92*fleck))),(local_v.y+.5)*max(1.,floor(nominal.y/3.45)));
		vec2 cell=floor(f);
		vec2 aa=clamp(fwidth(f)*.72,vec2(.003),vec2(.39));
		vec2 half_size=vec2(.269+.067*step(.44,fleck),.264);
		vec2 q=abs(fract(f)-.5);
		vec2 glass=1.-smoothstep(half_size-aa,half_size+aa,q);
		float pane=glass.x*glass.y;
		float lamp=salted(cell+fleck*107.);
		float interior=1.-smoothstep(.65,1.7,fwidth(f.y));
		float floor_group=salted(vec2(floor(cell.x*.36),floor(cell.y*.51))+parcel_code*.73);
		float stained=step(.39+.26*floor_group,lamp)*(.53+.47*lamp);
		float broken=step(.5,grade)*step(.015,age)*step(.59-.09*grade,salted(cell+parcel_code));
		vec3 room=vec3(.062,.112,.148)+vec3(.064,.102,.174)*fres;
		room=mix(room,vec3(.009,.007,.006),broken);
		float rim_line=glass.x*glass.y*(1.-smoothstep(.006,.026+aa.x,abs(fract(f.x)-.5)));
		float trim=(1.-smoothstep(.018,.064+aa.x,max(abs(q.x-half_size.x),max(0.,q.y-half_size.y))))*near;
		room=mix(room,vec3(.225,.179,.136),.27*lamp*(1.-broken));
		paint=mix(paint*(.83+.18*lamp),room,pane);
		paint=mix(paint,vec3(.37,.32,.27),clamp(rim_line*.41+trim*.23,.0,.58));
		float lit=mix(.053,pane*stained,interior)*(1.-broken);
		if(grade>1.5 && cue==9){
			float turn=smoothstep(.11,.65,abs(wn.y));
			paint=mix(paint,vec3(.23,.18,.148)*(.554+.881*salt),turn);
			lit*=1.-turn;
		}
		bloom=warm*lit*live*(.027+.48*night);
		rough=mix(.8,.3,pane);
	}else if(m==2 || m==9 || m==0){
		vec2 course=uv*vec2(m==9?.72:1.55,m==9?1.32:2.99);
		course.x+=.5*mod(floor(course.y),2.);
		vec2 seam=gaps(course,m==9?.021:.048);
		paint*=.84+.23*salt+.16*salted(floor(course))*near;
		paint*=1.-near*max(seam.x,seam.y)*(m==0?.062:.34);
		if(grade>.5 && age>.21 && near>.12){
			// A crack travels from a corner over a short masonry course.
			// Independent endpoints on an address grid, with a second branch.
			// Never repeat a whole-wall sine or cut through every face.
			vec2 local=uv*.781+vec2(fleck*15.3,parcel_code*.143);
			vec2 cell=floor(local);
			float coin=salted(cell+parcel_code);
			if(coin>.614){
				vec2 c=fract(local);
				if(coin>.821)c=c.yx;
				float j=c.y*7.;
				float knot=floor(j);
				float next0=salted(cell+.157*knot);
				float next1=salted(cell+.157*(knot+1.));
				float axis=.323+.258*mix(next0,next1,fract(j))+(coin-.761)*(c.y-.5);
				float reach=smoothstep(.04,.18,c.y)*(1.-smoothstep(.72,.958,c.y));
				float w=.006+fwidth(c.x)*.453;
				float cut=(1.-smoothstep(.0,w,abs(c.x-axis)))*reach;
				float fork=abs(c.x-axis-.474*(c.y-.534));
				cut+=.68*(1.-smoothstep(.0,w*.71,fork))*smoothstep(.53,.632,c.y)*reach;
				paint*=1.-.461*cut*near*smoothstep(.212,.66,age);
			}
		}
	}else if(m==3){
		float bands=sin(uv.x*33.+sin(uv.y*3.+uv.x*11.)*1.72+salt*4.);
		paint*=.83+.18*bands*near+.27*wear;
		paint*=1.-.39*near*gaps(uv*vec2(4.93,.21),.06).x;
		rough=.64;
	}else if(m==4){
		vec2 slab=uv*vec2(1.34,1.82);
		slab.x+=mod(floor(slab.y),2.)*.5;
		vec2 grout=gaps(slab,.035);
		paint*=.73+.38*salt+.19*near*salted(floor(slab));
		paint*=1.-near*.42*max(grout.x,grout.y);
	}else if(m==5||m==6||m==11||m==15||m==16){
		float joint=abs(fract(uv.x*2.08+uv.y*.12)-.5);
		float folded=(1.-smoothstep(.03,.055+fwidth(uv.x),joint))*near;
		paint*=.94+.49*wear;
		if(m==11)paint*=1.-.43*folded;
		if(m==15)paint=mix(paint,vec3(.444,.152,.048),near*step(.63,salt)*.43);
		rough=m==16?.21:(m==6?.31:.51);
		metal=m==16?.19:.37;
		bloom+=vec3(.037,.061,.092)*fres*(.13+.66*near);
		if(wn.y>.4 && m==11){
			vec2 plate=uv*vec2(.41,.174);
			vec2 edge=gaps(plate,.042);
			paint*=(.73+.29*salted(floor(plate*.36))-.27*max(edge.x,edge.y)*near);
			paint*=.76+.32*fleck+.22*texture(grain_map,uv*.083).g;
		}
	}else if(m==7||m==13){
		float folds=sin(uv.x*26.+salt*3.);
		paint*=m==7?(.83+.29*salt):(.75+.19*folds+.18*wear);
		rough=.76;
	}else if(m==8||m==10||m==18||m==19){
		float rows=.73+.27*smoothstep(.02,.07,abs(fract(uv.y*8.)-.5));
		float room=m==10?.43:(m==18?1.56:.87);
		float pulse=1.-.63*step(.5,grade)*smoothstep(.08,.50,age)*(1.-smoothstep(.51,.89,age))*step(.02,sin(62.*age));
		bloom=paint*live*room*(.051+.91*night)*pulse*rows;
		paint*=m==10?.36:.75;
		rough=.41;
	}else if(m==14){
		float leaf=salted(floor(uv*vec2(8.,7.)));
		paint*=.74+.28*salt+.39*leaf+.22*local_v.y;
	}else if(m==17){
		float text_id=floor(fleck*32.+.02);
		vec2 st=vec2(local_v.x+.5,.5-local_v.y);
		float logo=texture(plaques,vec2(st.x,(text_id+st.y)/32.)).r*step(.78,face_n.z);
		bloom=logo*warm*live*(.24+.74*night);
		paint=mix(paint,vec3(.998,.874,.628),logo);
		rough=.41;
	}else if(m==20){
		// Lower wall in handmade brick, distinct from coarse far windows.
		vec2 pu=uv*vec2(3.13,7.44);
		pu.x+=.5*mod(floor(pu.y),2.);
		vec2 joints=gaps(pu,.081);
		paint=mix(paint*(.83+.33*salted(floor(pu))),vec3(.302,.261,.209),max(joints.x,joints.y)*near*.71);
	}else if(m==22){
		float ash=salted(floor(uv*16.));
		vec2 v=local_v.xz;
		float r=length(v)*2.+.099*sin(13.*v.y+3.1*salt)+.071*sin(17.*v.x+fleck*7.);
		if(r>.18+salt*.24+ash*.467 || face_n.y<.3)discard;
		paint*=.64+.35*salt+.21*salted(floor(uv*15.));
	}else if(m==21){
		vec2 course=uv*vec2(.91,4.62);
		float rash=gaps(course,.09).y;
		paint*=.88+.08*salt-.36*rash*near;
	}
	float height_ao=clamp(local_v.y+.5,0.,1.);
	paint*=.76+.24*smoothstep(.0,.44,height_ao);
	paint*=1.+wear*(m==23?.048:.28);
	if(m==12)paint*=.52;
	vec4 fog=atm_fog(CAMERA_POSITION_WORLD,position_w);
	float haze=SLdepth(fog.a,dist,night);
	vec3 air=SLair(fog.rgb,night);
	if(m!=8 && m!=18 && m!=17){
		if(m==4 || m==9 || m==22 || m==20 || m==2 || m==0){
			float ash=grit*(.71+.56*salt);
			paint=mix(paint,vec3(.41,.316,.231)*(.62+.48*salt),clamp(ash*low*(.67+.26*wn.y),0.,.92));
		}
		float base_shadow=lot.r*low*clamp(.65+.37*wn.y,0.,1.);
		paint*=1.-.56*base_shadow;
	}
	vec3 dayfill=vec3(.65,.69,.74)*(.67+.33*clamp(wn.y+.5,.0,1.));
	vec3 bounce=mix(dayfill,SLkey(wn,fres),night);
	bounce+=SLpool(lot,position_w.xz,story_clock,night,low)*(.14+.72*low);
	if(m==22 || cue==4 || cue==12 || cue==13 || cue==18)bounce+=night*vec3(.049,.058,.071);
	if(rooftop>.5){
		float topFace=clamp(.24+.79*wn.y,.0,1.);
		float leftBehind=smoothstep(.58,2.38,age);
		float mottled=.61+.37*salt+.215*salted(floor(position_w.xz*4.79));
		vec3 silt=mix(vec3(.246,.198,.16),vec3(.512,.456,.374),fleck)*mottled;
		float tint=.57+.55*salted(floor(position_w.xz*.396+vec2(fleck*3.,.0)));
		paint=mix(paint,silt*tint,leftBehind*(.186+.157*topFace));
		float innerShade=mix(.41,1.,smoothstep(.0,.64,local_v.y+.51));
		bounce+=night*vec3(.014,.019,.027)*(.31+.76*topFace)*leftBehind*innerShade;
	}
	vec3 incident=paint*(bounce+flash*vec3(1.83,1.13,.77)*(.67+.34*wn.y));
	ALBEDO=max(paint,vec3(.0))*(1.-haze);
	ROUGHNESS=rough;
	METALLIC=metal;
	SPECULAR=.48;
	EMISSION=mix(incident+bloom,air,haze);
}
void light(){
	float nl=max(0.,dot(NORMAL,LIGHT));
	float night=max(g_night,step(.5,night_ctl));
	vec3 L=min(LIGHT_COLOR,vec3(17.))*ATTENUATION*mix(1.,LIGHT_IS_DIRECTIONAL?.022:.216,night);
	DIFFUSE_LIGHT+=nl*L*(LIGHT_IS_DIRECTIONAL?.103:.289);
	float glint=pow(max(0.,dot(NORMAL,normalize(LIGHT+VIEW))),mix(90.,11.,ROUGHNESS));
	SPECULAR_LIGHT+=L*glint*(1.-ROUGHNESS)*.063;
}

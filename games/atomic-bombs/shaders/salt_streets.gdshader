// Salt Light street construction. Every polygon belongs to one road interval,
// a junction surface, a rolled curb, a socket or a walk. No decal crosses the hub.
shader_type spatial;
render_mode cull_disabled, ambient_light_disabled, fog_disabled;
#include "res://shaders/atmos.gdshaderinc"
#include "res://shaders/salt_urban.gdshaderinc"
global uniform float g_night;
uniform sampler2D asphalt:source_color,repeat_enable,filter_linear_mipmap_anisotropic;
uniform sampler2D mineral:source_color,repeat_enable,filter_linear_mipmap_anisotropic;
uniform float time_s=0.;
uniform float stage=0.;
uniform float glint=0.;
uniform float darken=0.;
varying vec3 world_p;
varying flat int surface_kind;
varying flat vec2 zebra;
varying flat float phase;
void vertex(){
	world_p=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	surface_kind=int(round(COLOR.r*32.));
	zebra=COLOR.gb;
	phase=COLOR.a;
}
float rnd(vec2 p){
	vec3 z=fract(p.xyx*vec3(.1031,.1030,.0973));
	z+=dot(z,z.yzx+33.33);
	return fract((z.x+z.y)*z.z);
}
float mark(float s,float lo,float hi,float aa){
	return smoothstep(lo-aa,lo+aa,s)*(1.-smoothstep(hi-aa,hi+aa,s));
}
void fragment(){
	vec3 ray=CAMERA_POSITION_WORLD-world_p;
	float dist=max(.03,length(ray));
	float close=1.-smoothstep(220.,650.,dist);
	vec2 st=world_p.xz;
	vec3 grain=texture(asphalt,st*.119).rgb;
	vec3 stone=texture(mineral,st*.226).rgb;
	float salt=clamp(dot(stone,vec3(.26,.65,.09))*4.,0.,1.);
	float wet=clamp(.05+.65*smoothstep(.04,.31,texture(mineral,st*.037).g),.05,.82);
	vec3 m=vec3(.066,.070,.076)*(.57+1.91*grain)+vec3(.013,.013,.012)*salt;
	float ink=0.;
	vec3 line=vec3(.8,.748,.54);
	if(surface_kind==1){
		float u=UV.x;
		float t=UV.y;
		float d=min(t,UV2.y-t);
		float w=UV2.x;
		float aa=clamp(fwidth(u)*.6,.01,.68);
		float b=min(.64,max(.015,fwidth(t)*.55));
		float edge=w-abs(u);
		float end=min(t-5.8*zebra.x,UV2.y-t-5.8*zebra.y);
		float shoulders=mark(edge,.21,.33,aa)*smoothstep(.72,1.31,end);
		float dash=1.-smoothstep(.064,.101+aa,abs(u));
		dash*=smoothstep(.11,.34,fract((t+.9)/5.7))*smoothstep(.51,1.14,end);
		float crossing=mark(t,1.36,3.98,b)*zebra.x+mark(UV2.y-t,1.36,3.98,b)*zebra.y;
		float bar=1.-smoothstep(.20,.246+aa,abs(fract((u+.3)/.93)-.5));
		float stop=max(mark(t,4.90,5.20,b)*zebra.x*step(.18,u),mark(UV2.y-t,4.90,5.20,b)*zebra.y*step(u,-.18));
		float worn=clamp(.97-1.6*grain.r+.2*salt,.54,1.);
		ink=clamp(max(max(dash,shoulders),max(crossing*bar,stop)*smoothstep(.41,.6,edge))*worn,0.,1.);
		line=mix(line,vec3(.83,.839,.796),max(crossing,stop));
		float rut=1.-smoothstep(.08,.51,abs(abs(abs(u)-w*.45)-.78));
		m*=1.-.18*rut*close*smoothstep(.4,5.,d);
		m*=1.-.34*(1.-smoothstep(.0,.48,edge))*close;
		m+=vec3(.027,.018,.009)*smoothstep(.2,.65,salt)*(1.-smoothstep(.05,.3,edge));
	} else if(surface_kind==2 || surface_kind==4) {
		vec2 uv=st*vec2(1.34,1.82);
		uv.x+=.5*mod(floor(uv.y),2.);
		vec2 f=abs(fract(uv)-.5);
		vec2 da=max(fwidth(uv),vec2(.004));
		vec2 crease=smoothstep(vec2(.478)-da,vec2(.498),f);
		float h=rnd(floor(uv));
		m=vec3(.262,.238,.201)*(.72+.38*salt+.21*h);
		m*=1.-.4*max(crease.x,crease.y)*(1.-smoothstep(.07,.53,max(da.x,da.y)));
		if(surface_kind==4){
			m=vec3(.41,.397,.355)*(.66+salt*.46);
			m*=.7+.3*smoothstep(.0,.025+min(.3,da.x),abs(fract((st.x+st.y)/.89)-.5));
		}
		wet*=.42;
	}else if(surface_kind==3){
		m=vec3(.19,.178,.168)*(.46+.72*salt);
		wet*=.19;
	}
	float night=clamp(max(g_night,stage),0.,1.);
	vec4 lot=SLurban(st);
	float hush=SLglow(st,time_s);
	float grit=SLsoil(st,lot,time_s,close);
	if(surface_kind==5){
		// Irregular, wind-coloured salt flats beyond the town; sandy alleys
		// and patchwork beds inside. Noise is in metres, not flying UVs.
		vec2 p=vec2(st.x,-st.y);
		float edge=min(min((p.x-.60*p.y-208.)*.85,5440.-p.x),min(p.y-720.,6720.-p.y));
		vec2 offset=vec2(sin(p.y*.0083+p.x*.004),cos(p.x*.011-p.y*.0049))*84.;
		float wave=.5+.5*sin(p.x*.0131+p.y*.0169+1.67*sin(p.y*.022)+.43*sin(p.x*.037));
		vec3 sampleA=texture(mineral,(p+offset)*.00186).rgb;
		float grove=smoothstep(.031,.28,sampleA.g+wave*.074-.049);
		float yard=smoothstep(-13.,17.,edge);
		vec2 axis=vec2(.879,.477);
		vec2 field=vec2(dot(p,axis),dot(p,vec2(-axis.y,axis.x)))+offset*.22;
		vec2 rows=field/vec2(79.,132.);
		float hue=.5+.24*sin(rows.y*2.7+wave*.79)+.18*cos(rows.x*3.1+sampleA.r*2.4);
		float saltbed=field.y+185.*sin(field.x*.0034+field.y*.0011)+58.*cos(field.x*.00913-field.y*.0043)+13.*sin(field.x*.029+field.y*.0175);
		saltbed+=93.*cos(field.x*.00141+field.y*.00364);
		float seam=1.-smoothstep(.004,.033,abs(fract(saltbed/524.+sampleA.r*.051)-.5));
		float ravine=1.-smoothstep(.039,.25,abs(fract(saltbed/524.+sampleA.r*.03)-.5));
		vec3 fair=mix(vec3(.172,.127,.089),vec3(.055,.105,.064),grove*.68+hue*.31);
		fair=mix(fair,vec3(.049,.087,.067),ravine*.66);
		fair=mix(fair,vec3(.26,.205,.152),seam*(.48+.38*wave));
		fair*=.66+.37*hue+.28*wave+.68*sampleA;
		float cells=rnd(floor(p*vec2(.0233,.0191)));
		vec3 paving=mix(vec3(.142,.153,.151),vec3(.263,.204,.137),.57*cells+.27*grove);
		paving=mix(paving,vec3(.107,.141,.064),grove*step(.47,cells)*.82);
		paving=mix(paving,vec3(.29,.259,.211),1.-smoothstep(66.,127.,length((p-vec2(1920.,2360.))*vec2(.93,.73))));
		m=mix(fair,paving,yard)*(.71+.31*salt+grain*.64);
		m*=1.-.21*seam*(1.-yard);
		wet*=.12;
	}
	float spec=pow(clamp(1.-abs(ray.y/dist),0.,1.),5.)*wet;
	m=mix(m,line,ink*mix(.24,.91,close));
	vec3 shale=mix(vec3(.264,.201,.153),vec3(.575,.488,.357),salt)*(.79+.49*grain);
	float scar=grit*(.63+.29*salt+.63*rnd(floor(st*vec2(3.2,3.8))));
	m=mix(m,shale,clamp(scar,.0,.95));
	if(surface_kind==1)m*=.8+.2*smoothstep(.0,.63,abs(UV.x));
	m*=1.-.73*lot.r;
	float warm=clamp(lot.g*1.12,0.,1.)*hush;
	vec3 sky=m*mix(vec3(.43,.48,.54),surface_kind==5?vec3(.094,.119,.149):vec3(.085,.116,.169),night);
	sky+=grit*night*vec3(.041,.032,.024)*(.56+.38*salt);
	vec3 reflected=mix(vec3(.16,.18,.2),vec3(.023,.045,.086),night)*spec;
	reflected+=night*vec3(.141,.074,.026)*warm*(.46+.33*salt+1.92*spec)*(.46+1.48*m)*(1.-.49*lot.r);
	float station=distance(st,vec2(1904.,-2308.));
	float circle=(1.-smoothstep(.3,12.4,station))*exp(-.03*station*station);
	reflected+=vec3(.19,.083,.027)*night*circle*(1.15+1.82*spec);
	if(abs(st.x-1920.)<26. && st.y< -2145. && st.y> -2300.){
		float path=length(vec2(abs(st.x-1920.)-12.,mod(-st.y-2166.+14.,28.)-14.));
		reflected+=vec3(.116,.062,.025)*night*hush*exp(-.028*path*path);
	}
	vec4 fog=atm_fog(CAMERA_POSITION_WORLD,world_p);
	float haze=SLdepth(fog.a,dist,night);
	vec3 air=SLair(fog.rgb,night);
	ALBEDO=m*(1.-haze);
	ROUGHNESS=clamp(.87-.61*wet,.24,.97);
	SPECULAR=.48;
	EMISSION=mix(sky+reflected+glint*m*vec3(1.73,1.27,.82),air,haze);
}
void light(){
	float nl=max(0.,dot(NORMAL,LIGHT));
	float night=max(g_night,stage);
	vec3 L=min(LIGHT_COLOR,vec3(20.))*ATTENUATION*mix(1.,LIGHT_IS_DIRECTIONAL?.026:.175,night);
	DIFFUSE_LIGHT+=nl*L*(LIGHT_IS_DIRECTIONAL?.091:.31);
	vec3 half_d=normalize(LIGHT+VIEW);
	float coat=pow(max(0.,dot(NORMAL,half_d)),mix(90.,8.,ROUGHNESS));
	SPECULAR_LIGHT+=L*coat*(1.-ROUGHNESS)*.047;
}

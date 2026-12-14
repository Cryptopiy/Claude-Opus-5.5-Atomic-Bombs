// Authored on the layout thread from real lots, street lights and facades.
// R: ground contact, G: pool, B: grit, A: premultiplied reveal phase.
uniform sampler2D urban : repeat_disable, filter_linear_mipmap;
vec4 SLurban(vec2 s){
	return texture(urban,vec2(s.x,-s.y)/vec2(6144.,6912.));
}
float SLgrit(vec4 patch,float t){
	// B stores coverage and A stores coverage multiplied by cue time.
	// Interpolating a raw wraparound tag made a little rectangular island
	// at the winning address. Premultiplied time is continuous at the rim.
	float cue=13.40+clamp(patch.a/max(.004,patch.b),.0,1.)*2.835;
	return patch.b*smoothstep(.23,1.84,t-cue);
}
float SLsoil(vec2 xz,vec4 patch,float t,float close){
	float base=SLgrit(patch,t);
	if(t<13.56 || close<.03 || patch.b<.003)return base;
	vec2 d=vec2(sin(xz.y*1.63+xz.x*.58)+.49*cos(xz.x*3.7-xz.y*.21),
		cos(xz.x*1.07-xz.y*.46)+.34*sin(xz.y*4.11+xz.x*2.31));
	float a=SLgrit(SLurban(xz+.713*d),t);
	float b=SLgrit(SLurban(xz+vec2(-d.y,d.x)*1.103),t);
	float f=.34*base+.42*a+.24*b;
	float edge=smoothstep(.0,.47,f);
	float depth=clamp(f*(.827+.196*edge)+.036*d.y*edge,0.,.946);
	return mix(base,depth,close);
}
float SLglow(vec2 xz,float t){
	vec2 p=vec2(xz.x,-xz.y);
	float sector=step(3000.,p.x)*.29+step(3200.,p.y)*.65+step(4800.,p.y)*.25;
	float off=15.45+sector+.16*step(.5,fract((p.x+p.y)*.002));
	if(abs(p.x-1920.)<211. && abs(p.y-2360.)<221.)off=16.;
	float blink=1.-.49*smoothstep(off-.21,off-.16,t)*(1.-smoothstep(off-.14,off-.096,t));
	return (1.-step(off,t))*blink;
}
vec3 SLkey(vec3 n,float rim){
	float beam=max(.0,dot(n,normalize(vec3(-.72,.65,.38))));
	float sky=smoothstep(-.85,.89,n.y);
	return vec3(.009,.015,.029)*(.58+.71*sky)+vec3(.039,.062,.094)*beam+vec3(.002,.005,.009)*rim;
}
float SLdepth(float atm,float distance_m,float night){
	float cool=1.-exp(-.00065*max(distance_m-45.,0.));
	return mix(min(.83,atm+.23*cool),min(.91,atm*.44+cool*.80),night);
}
vec3 SLair(vec3 atm,float night){return mix(atm,vec3(.006,.011,.021),night);}
vec3 SLpool(vec4 patch,vec2 xz,float t,float night,float low){
	float f=patch.g*SLglow(xz,t)*night;
	return vec3(.166,.078,.024)*f*(.19+.81*low);
}

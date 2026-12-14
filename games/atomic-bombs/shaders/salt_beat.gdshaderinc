// Salt Light: a small library of sculpted poses. No pose depends on TIME,
// a previous position or a camera. Tags are the same bytes as salt_cadence.gd.
float SLstart(float tag){return 13.40+mod(tag,64.)*.045;}
float SLband(float tag){return floor(tag/64.);}
float SLon(float tag,float t){
	float n=SLband(tag);
	float age=t-SLstart(tag);
	float fade=n<.5? .23*(1.-step(.32,fract(tag*.117))):smoothstep(.02,.26,age);
	return 1.-fade*smoothstep(13.45,16.9,t);
}
mat3 SLxy(float a){
	return mat3(vec3(cos(a),sin(a),0.),vec3(-sin(a),cos(a),0.),vec3(0.,0.,1.));
}
mat3 SLyz(float a){
	return mat3(vec3(1.,0.,0.),vec3(0.,cos(a),sin(a)),vec3(0.,-sin(a),cos(a)));
}
// A rigid set, not a hole cut out of the picture. Translate the whole
// oriented piece above or beside the public arcade. The same transform
// is used for visible walls, glass and the shadow-map pass.
vec3 SLreserve(vec3 vertex, mat3 tilt, mat3 axes, vec3 delta, vec4 spec){
	float row=floor(spec.z/128.);
	bool lateral=row>=8192.;
	float x0=(mod(row,8192.)-4096.)/64.;
	vec3 radius=.5*(abs(tilt*axes[0])+abs(tilt*axes[1])+abs(tilt*axes[2]));
	float coordinate=x0+(lateral?delta.z:delta.x);
	float xMargin=1.49+(lateral?radius.z:radius.x)-abs(coordinate);
	float yMargin=2.698+radius.y-(spec.y+delta.y);
	if(xMargin>.0 && yMargin>.0){
		float push=coordinate<.0?-xMargin:xMargin;
		if(yMargin<xMargin+.024 || abs(x0)<1.07)delta.y+=yMargin;
		else if(lateral)delta.z+=push;
		else delta.x+=push;
	}
	return tilt*vertex+delta;
}
vec3 SLpose(vec3 v, vec3 base, vec4 spec,float tag,float timeNow,float phase,mat3 axes){
	int kind=int(floor(mod(spec.z,128.)*.25+.001));
	int side=int(round(mod(spec.z,4.)));
	float grade=SLband(tag);
	float age=timeNow-SLstart(tag);
	if(kind==0)return v;
	if(kind==18){
		// Side piles match the two shoulder contacts in the pedestrian grid.
		if(grade<1.5 || age<=.41)return vec3(0.);
		return v;
	}
	if(kind==19){
		if(grade<1.5 || age<=.35+phase*.49)return vec3(0.);
		return v+vec3(0.,-.64*(1.-smoothstep(.35+phase*.49,1.19+phase*.49,age)),0.);
	}
	if(kind==20){
		// Short bollards crumple into the shoulder, never across an arcade.
		if(grade<1.5)return v;
		float u=smoothstep(.22+phase*.48,1.2+phase*.4,age);
		vec3 anchor=vec3(0.,spec.y,0.);
		return SLxy((side==1?-1.:1.)*1.22*u)*(v+anchor)-anchor;
	}
	if(kind==16){
		// Passage lintel, matching Beat.clear_height(): width and thickness stay fixed.
		if(grade<2.5)return v;
		float gate=smoothstep(.45,1.55,age);
		return v+vec3(0.,-2.16*gate,0.);
	}
	if(kind==17){
		if(grade<2.5 || age<.91)return vec3(0.);
		return v-vec3(0.,(1.-smoothstep(.91,1.53,age))*(spec.y*2.+.72),0.);
	}
	if(kind==14){
		age-=phase*.38;
		if(grade<.5 || phase+.24*grade<=.63 || age<=.0)return vec3(0.);
		float f=smoothstep(.04+phase*.18,.95+phase*.69,age);
		float twist=sin(f*3.14159265)*(3.1+phase*2.9);
		vec2 drift=(vec2(floor(spec.x/256.),mod(spec.x,256.))-vec2(128.))*.01;
		float contact=.5*length(axes[1])-.009;
		return SLyz(twist)*SLxy(twist*.71)*v+f*vec3(drift.x,contact-spec.y,drift.y);
	}
	if(kind==15)return vec3(0.,-.1,0.);
	if(kind==30){
		// A ceiling cap enters from ABOVE the passage. Even while the
		// performance is playing, the eye-level route stays unobstructed.
		float f=smoothstep(.72+.21*phase,1.66+.21*phase,age);
		if(f<.001)return vec3(0.);
		return v+vec3(0.,(1.-f)*(4.13+phase*1.12),0.);
	}
	if(kind==28 || kind==29){
		float offset=(side==2?.419:.0)+phase*.221;
		float u=smoothstep(.193+offset,.908+offset,age);
		if(u<.001)return vec3(0.);
		return v-vec3(0.,(1.-u)*(spec.y*2.+1.073),0.);
	}
	if(kind==4 || kind==12 || kind==13){
		float opening=smoothstep(.35+phase,1.35+phase,age);
		if(grade<(kind==13?.5:1.5) || opening<.001)return vec3(0.,-180.,0.);
		if(kind==13){
			float t=smoothstep(.28+.61*phase,1.51+phase*.97,age);
			float cast=phase*31.112;
			float back=(1.-t)*(.81+.66*phase);
			float hop=.627*sin(3.141593*t)+.088*abs(sin(t*12.56637))*(1.-t);
			return v+vec3(cos(cast)*back,-.86*(1.-t)+hop,sin(cast)*back);
		}
		return v+vec3(0.,-(kind==12 ? (spec.y*2.+.7) : .93)*(1.-opening),0.);
	}
	if(grade<.5 || age<.0)return v;
	if(kind==7 || kind==8){
		if(phase+.19*grade<.71)return v;
		float u=smoothstep(.1+phase*.47,1.15+phase*.5,age);
		vec3 anchor=vec3(0.,spec.y,0.);
		vec3 q=v+anchor;
		float a=(1.34+.16*phase)*u;
		if(kind==8){
			float tilt=u*mix(.24,1.527,step(1.5,grade));
			q.xy=mat2(vec2(cos(tilt),sin(tilt)),vec2(-sin(tilt),cos(tilt)))*q.xy;
			q.y+=.072*u;
		}else{
			q.xz=mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a)))*q.xz;
			q.y-=max(.0,spec.y-.12)*u;
			q.z+=u*1.9;
		}
		return q-anchor;
	}
	if(kind==26 || kind==27){
		if(grade<2.5)return v;
		float u=smoothstep(.842+.48*phase,1.65+.54*phase,age);
		if(kind==27){
			// Roof strip and fixtures use identical offsets. The arcade
			// always keeps a safe lower face except at its scored entrance.
			return v-vec3(0.,(.103+.458*phase)*u,0.);
		}
		float s=side==1?-1.:1.;
		return SLxy(s*.231*u)*v+u*vec3(s*.341,-1.28-.315*phase,.178*(phase-.5));
	}
	if(kind==21){
		if(grade<1.5)return v;
		float t=smoothstep(.054+.31*phase,.834+.467*phase,age);
		// Hanging fabric falls on the courtyard pavers. Remove its
		// original pitch before settling on the broad face.
		float pitch=atan(axes[1].z,max(.001,axes[1].y));
		vec3 loose=SLyz((1.57079633-pitch)*t)*v;
		loose.y+=.174*sin(t*3.14159265);
		return loose+t*vec3((phase-.5)*1.81,.056-spec.y,.594*(phase-.4));
	}
	if(kind==3){
		float stepT=smoothstep(.06+phase*.52,1.11+.9*phase,age);
		if(kind==3 && grade<1.5 && phase<.52)return v;
		float twist=(phase*3.+1.27)*stepT;
		v.xy=mat2(vec2(cos(twist),sin(twist)),vec2(-sin(twist),cos(twist)))*v.xy;
		v.yz=mat2(vec2(cos(twist),sin(twist)),vec2(-sin(twist),cos(twist)))*v.yz;
		float a=phase*31.4;
		mat3 settle=SLyz(twist)*SLxy(twist);
		float heel=.5*(abs((settle*axes[0]).y)+abs((settle*axes[1]).y)+abs((settle*axes[2]).y));
		float support=.021+min(.147,heel*.71);
		v+=vec3(cos(a)*(1.43+phase*2.7),support-spec.y,sin(a)*3.11)*stepT;
		return v;
	}
	if(grade<1.5)return v;
	float left=smoothstep(.04,1.67,age);
	float right=smoothstep(.55,2.38,age)*step(2.5,grade);
	float pose_u=side==1 ? left:(side==2 ? right:(side==3 ? .63*right:0.));
	if(pose_u<.0001)return v;
	float h=max(3.2,spec.x);
	// All transforms below this point are rigid. The intact shell, openings,
	// roof ribbons and individual ledges are never rescaled vertically.
	float local_y=spec.y;
	float weight=clamp(local_y/max(h,.4),0.,1.4);
	float dx=side==1?-1.:1.;
	float seam=fract(phase*11.83+tag*.713);
	if(kind==6 || kind==12)return v;
	// Fracture islands follow the address, never the camera. The roof,
	// cornices and floor pieces share a broad low and high side, but the
	// delays and the face sheets differ. No matrix scales a whole storey.
	float shelf=clamp(floor((local_y+.331)/3.18),1.,7.);
	float ripple=sin(dot(base.xz,vec2(.521,-.392))+tag*1.193);
	float ridge=smoothstep(-.79,.61,ripple);
	float band=fract(dot(floor(base.xz*.202),vec2(.312,.517))+.183*tag);
	float splitPart=kind==22||kind==24?-1.:(kind==23||kind==25?1.:0.);
	float lag=.181*band+.236*seam+.053*(splitPart+1.);
	if(kind==22 || kind==23)kind=9;
	if(kind==24 || kind==25)kind=11;
	float fall=smoothstep(lag,.716+.284*band,pose_u);
	float spread=.022*sin(tag*4.113+float(side)*.552);
	float stopAt=grade>2.5?1.18:2.74;
	float skew=dx*(.019+spread);
	float rowId=floor(spec.z/128.);
	float lateralPos=(mod(rowId,8192.)-4096.)/64.;
	float outSign=sign(lateralPos);
	float support=.13+.87*ridge;
	// Negative x is a packed artistic landing mark in a large courtyard.
	// Original, near and distant batches use one bounded pair of terraces.
	// No expanded bounds are calculated from the height of the facade.
	if(spec.x<-.5){
		float packedMark=-1.-spec.x;
		float shiftX=(floor(packedMark/65536.)-128.)*.125;
		float shiftZ=(mod(floor(packedMark/256.),256.)-128.)*.125;
		float top=mod(packedMark,256.)*.03125;
		float grain=fract(tag*.199+phase*3.51+local_y*.035);
		vec3 size=abs(axes[0])+abs(axes[1])+abs(axes[2]);
		bool face=kind==9;
		bool lintel=kind==1;
		bool cover=kind==11;
		bool longX=size.x>size.z;
		float leanSign=grain>.43?1.:-1.;
		float a=leanSign*(.106+.172*band);
		float b=(.171+.127*grain)*sign(ripple);
		if(face){
			float bend=(1.124+.409*seam)*leanSign;
			a=longX?.051*b:bend;
			b=longX?bend:.035*a;
		}
		if(lintel){
			a=.281*ripple;
			b=.407*(band-.575);
		}
		if(cover){
			a*=1.33;b*=.86;
			if(size.y>.59){a*=.31;b*=.23;}
		}
		// Closed 3-D fragments turn at different times. Embed their
		// centre seam into the actual pad, not into empty air over it.
		float sway=sin(3.14159265*fall)*(.167+grain*.21);
		mat3 tilt=SLyz(b*fall+leanSign*sway)*SLxy(a*fall-sway*.76);
		float lip=face?min(size.x,size.z):size.y;
		float inset=.059+.061*grain;
		float rest=top+min(.39*lip,.247)-inset;
		if(cover && size.y>.59)rest=top+size.y*.27-.174;
		float bury=smoothstep(.537,.978,grain);
		rest-=bury*(.35+.91*seam);
		if(!(cover||face||lintel)){
			// Interior trim is buried in the dark heart, not left lying
			// intact over the openings. The structure remains around it.
			if(longX)tilt=SLyz(1.528*fall);
			else tilt=SLxy(1.528*fall);
			rest=top-.49-min(.5,min(size.x,size.z)*.46);
		}
		vec3 slide=fall*vec3(shiftX,rest-local_y,shiftZ);
		return tilt*v+slide;
	}
	if(kind==1){
		float rack=.192+shelf*.277*support;
		float yrest=(grade>2.5?rack:rack*1.217);
		float lean=fall*(skew+.114*(band-.46));
		vec3 slide=fall*vec3(dx*(.089+.164*weight),yrest-local_y,.21*(seam-.36));
		return SLreserve(v,SLyz((.076*ripple+.014)*fall)*SLxy(lean),axes,slide,spec);
	}
	if(kind==11){
		// Shingle islands end on the local course, one low corner resting
		// on the pile. Long fasciae are split at the same joints as the roof.
		float floors=clamp(floor((h-.215)/3.35),1.,7.);
		float rack=.055+floors*.239*support;
		float restore=atan(axes[0].y/max(.001,abs(axes[0].x)))*sign(axes[0].x);
		restore*=step(.15,length(axes[0]))*step(.23,abs(normalize(axes[0]).x));
		float baseSlope=clamp(restore,-.778,.778);
		float tiltNow=.166*sin(3.141593*fall)*(.41+band)*sign(seam-.5);
		float a=fall*(-baseSlope-outSign*(.073+.165*ridge))+tiltNow;
		float b=(.178*ripple+.163*(band-.5)+splitPart*sign(axes[2].z)*.123)*fall+tiltNow*.92;
		mat3 tilt=SLyz(b)*SLxy(a);
		float heel=.5*(abs((tilt*axes[0]).y)+abs((tilt*axes[1]).y)+abs((tilt*axes[2]).y));
		float yrest=rack+heel-.216+.227*(seam-.431);
		vec3 slide=fall*vec3(-outSign*(.17+.824*(1.-ridge)),yrest-local_y,.54*(seam-.5));
		slide+=normalize(axes[2])*(fall*splitPart*.218);
		return SLreserve(v,tilt,axes,slide,spec);
	}
	if(kind==9){
		// Pick the thin direction in world space (the same mesh is used on
		// four differently oriented walls). Fold alternate courses inwards.
		float widthX=abs(axes[0].x)+abs(axes[2].x);
		float widthZ=abs(axes[0].z)+abs(axes[2].z);
		bool alongX=widthX>widthZ;
		bool low=local_y<stopAt+.361;
		float bend=low?.092:1.381+.17*band;
		float curl=alongX?dx:outSign;
		mat3 rot=alongX?SLyz(curl*bend*fall):SLxy(curl*bend*fall);
		float heel=.5*(abs((rot*axes[0]).y)+abs((rot*axes[1]).y)+abs((rot*axes[2]).y));
		float layer=low?.0:.028+.122*ridge;
		vec3 slide=fall*vec3(-outSign*(.095+.448*band),heel+layer-.113-local_y,.211*(phase-.5));
		slide+=normalize(axes[0])*(fall*splitPart*.138);
		return SLreserve(v,rot,axes,slide,spec);
	}
	// The plinth and short piers remain upright. Upper reveals move as
	// a shared front into the rubble; wall stubs and floors stay separate.
	float keep=1.-smoothstep(.413*stopAt,.786*stopAt,local_y);
	float hinge=fall*(1.-keep);
	float outer=step(.55,min(length(axes[0]),length(axes[1])));
	float angle=(.021+spread)*dx*hinge;
	float ground=-.142+.081*seam+.044*outer;
	vec3 slide=hinge*vec3(dx*.131,ground-local_y,.085*(phase-.5));
	// Low returns are already outside the through arch, so do not lift
	// individual frames to form a disconnected bar across the front.
	float row=floor(spec.z/128.);
	float x0=(mod(row,8192.)-4096.)/64.;
	float margin=row>=8192.?abs(axes[0].z)+abs(axes[2].z):abs(axes[0].x)+abs(axes[2].x);
	if(abs(x0)-margin*.5<1.475 && local_y>2.5){
		slide.y=hinge*(-local_y-abs(axes[1].y)*.55-.151);
	}
	return SLxy(angle)*v+slide;
}

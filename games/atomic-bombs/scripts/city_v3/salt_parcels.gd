extends RefCounted
## Parcel footprints, lane reservations, permanent roofscape and distant uses.
## All positions are chosen in the same worker as the original 7319 plan. This
## class never touches the scene tree and never advances the planning RNG.
const Terrace:=preload("res://scripts/city_v3/salt_terrace.gd")
const Actor:=preload("res://scripts/city_v3/salt_actor.gd")
const Beat:=preload("res://scripts/city_v3/salt_cadence.gd")
var structural:Dictionary={}
var shell_tiles:Dictionary={}
var dust:Dictionary={}
var classes:Dictionary={}
var roofing:=false
var brush
var roof_home:=Vector3.ZERO
var roof_tangent:=Vector3.RIGHT
const ZONE_IDS:={"A":0,"B":1,"C":2,"D":3,"E":4,"F":5}
const COPPER:=Color(.107,.285,.239)
const TILE:=Color(.37,.131,.071)
const ZINC:=Color(.22,.29,.315)
const PALE:=Color(.548,.516,.421)
const RUST:=Color(.477,.195,.112)
const YARD:=Color(.103,.111,.113)
const TAR:=Color(.045,.054,.064)
const SHADOW:=Color(.041,.045,.045)
const PLANT:=Color(.116,.172,.074)
var lots:Array=[]
var lookup:Dictionary={}
var canopy:Dictionary={}
var solids:Array=[]
var station_ids:Array=[]
var yards:=0
var vacant:=0
var greens:=0

static func cell(p:Vector3)->Vector2i:
	return Vector2i(floori(p.x/96.),floori(-p.z/96.))

static func seed_at(x:float,s:float)->float:
	return fposmod(x*.27238+s*.37175,1.)

func shape(src,kind:int,p:Vector3,size:Vector3,color:Color,family:int,group:int,rot:=Basis.IDENTITY,variant:float=-1.)->void:
	if roofing:
		cap(kind,p,size,color,family,rot,variant)
		return
	var span:=128. if kind>=8 else 448.
	var key:=Vector3i(floori(p.x/span),floori(-p.z/span),kind)
	if not canopy.has(key):canopy[key]=[]
	var dst:Array=canopy[key]
	var x:=rot.x*size.x
	var y:=rot.y*size.y
	var z:=rot.z*size.z
	var v:=variant if variant>=0. else seed_at(p.x,-p.z)
	dst.append_array([x.x,y.x,z.x,p.x,x.y,y.y,z.y,p.y,x.z,y.z,z.z,p.z,
		color.r,color.g,color.b,float(group)/8.,size.x,size.y,size.z,float(family)+v*.996])
	src.total_parts+=1

func cap(kind:int,p:Vector3,size:Vector3,col:Color,family:int,rot:Basis,variant:float)->void:
	var material:=11 if family in [21,22] else (5 if family==0 else (10 if family in [9,26] else 2))
	var split:=Beat.band(brush.tag)>=2
	var n:=clampi(ceili(size.x/(7.3 if split else 20.)),1,6)
	var m:=clampi(ceili(size.z/((4.19 if size.x<.49 else 6.09) if split else 20.)),1,6)
	if split and brush.terrace:
		n=clampi(ceili(size.x/5.38),1,12)
		m=clampi(ceili(size.z/5.51),1,15)
	if not split or kind==1:
		n=1
		m=1
	for i in n:
		for j in m:
			var part:=Vector3(size.x/n,size.y,size.z/m)
			var center:=p+rot*Vector3((i+.5)*part.x-size.x*.5,0.,(j+.5)*part.z-size.z*.5)
			var sector:=1 if (center-roof_home).dot(roof_tangent)<0. else 2
			var phase:=seed_at(center.x,-center.z)
			if split and kind==0 and part.x>2.27 and part.z>3.64 and part.y<.46:
				for k in 2:brush.place(center,part,col,material,27+k,rot,24+k,sector,fposmod(.384*k+.726*phase,1.))
			else:
				brush.place(center,part,col,material,kind,rot,11,sector,phase)

func finish()->void:
	for reg in [structural,shell_tiles]:
		for actor in reg.values():actor.end()
	for k in dust:dust[k]=PackedFloat32Array(dust[k])
	for k in canopy:canopy[k]=PackedFloat32Array(canopy[k])

func add_obstacle(position:Vector3,w:float,d:float)->void:
	solids.append(Rect2(position.x-w*.5,-position.z-d*.5,w,d))

func tree(src,pos:Vector3,h:float,phase:float,g:int,thin:bool=false)->void:
	var kind:=9 if thin else (8 if phase<.52 else 10)
	var yaw:=phase*6.28
	var size:=Vector3(h,h,h)
	shape(src,kind,pos,size,Color.WHITE,13,g,Basis(Vector3.UP,yaw))
	add_obstacle(pos,.057*h,.057*h)
	greens+=1

func _roof(src,p:Vector3,w:float,d:float,h:float,angle:float,id:String,v:float,g:int,col:Color)->void:
	var rot:=Basis(Vector3.UP,angle)
	var top:=p+Vector3.UP*h
	var metal:=ZINC.lerp(COPPER,v*.74)
	var slate:=TAR.lerp(ZINC,.38+v*.28)
	var pitch:=clampf(w*.139,1.31,4.1)
	if id=="A" and v>.12:
		var tile:=TILE.lerp(metal,stepf(v,.57))
		for j in 2:
			var width:=(w+.81)*.5
			var offset:=width*(-.5 if j==0 else .5)
			var roof_angle:=rot*Basis(Vector3.BACK,atan2(pitch,width)*(1. if j==0 else -1.))
			var span:=Vector2(width,pitch).length()+.14
			cap(0,top+rot*Vector3(offset,pitch*.5-.02,0.),Vector3(span,.203,d+.96),tile,22,roof_angle,v)
			for e in [-1.,1.]:
				var at:=top+rot*Vector3(offset,pitch*.5-.06,(d*.5-.12)*e)
				var axes:=rot if j==0 else rot*Basis(Vector3.UP,PI)
				brush.place(at,Vector3(width-.115,pitch,.26),col,20,4,axes,11,j+1,seed_at(at.x,-at.z))
		src.block(top+Vector3.UP*(pitch+.015),Vector3(.25,.18,d+1.12),slate,0,g,rot)
		src.block(top+rot*Vector3(w*.18,pitch*.57,d*(v-.5)*.71),Vector3(.91,pitch+.95,.85),col,20,g,rot)
		for j in [-1.,1.]:
			src.block(top+rot*Vector3(j*(w*.5+.35),-.012,0.),Vector3(.18,.22,d+1.16),metal,0,g,rot,true)
			if v>.41:
				shape(src,3,top+rot*Vector3(w*.27*j,pitch*.66,-d*.13),Vector3(2.6,1.22,2.52),slate,21,g,rot*Basis(Vector3.UP,PI*.5))
	elif id in ["B","E"]:
		var n:=clampi(floori(w/9.),2,7)
		var rw:=w/float(n)
		var strip:=clampf(rw*.21,1.22,2.84)
		for i in n:
			var x:=(i+.5)*rw-w*.5
			var width:=Vector2(rw,strip).length()+.06
			var roof_basis:=rot*Basis(Vector3.BACK,atan2(strip,rw))
			cap(0,top+rot*Vector3(x,strip*.5-.03,0.),Vector3(width,.29,d+.66),metal.lerp(slate,.087*float(i%3)),22,roof_basis,v)
			cap(0,top+rot*Vector3(x+rw*.5-.075,strip*.5,0.),Vector3(.16,strip,d+.41),slate,9,rot,v)
			for edge in [-1.,1.]:
				cap(4,top+rot*Vector3(x,strip*.5-.05,edge*(d*.5-.12)),Vector3(rw,strip,.25),col,20,rot,v)
			src.block(top+rot*Vector3(x+rw*.29,strip*.85,0.),Vector3(rw*.23,.176,d*.86),Color(.107,.184,.198),9,g,rot*Basis(Vector3.BACK,.2))
		if v>.5:
			for i in 2:
				var at:=top+rot*Vector3(-w*.39+i*2.7,strip+1.52,-d*.3)
				shape(src,1,at,Vector3(1.34,6.3,1.34),RUST,0,g,rot)
				shape(src,1,at+Vector3.UP*3.13,Vector3(1.55,.47,1.55),PALE,0,g,rot)
	else:
		src.block(top,Vector3(w+.49,.36,d+.49),slate,22,g,rot)
		var terrace:=id in ["D","C"] and v<.78
		if terrace:
			var ph:=clampf(h*(.07+.047*v),1.01,5.1)
			var t:=top+rot*Vector3(w*(v-.48)*.35,ph*.5+.15,-d*.17)
			if brush.terrace:
				brush.terrace.loft(brush,Vector3(w*(v-.48)*.35,h-.435+ph*.5+.15,-d*.17),w*.58,ph,d*.43,col.lerp(ZINC,.12),1)
			else:src.block(t,Vector3(w*.58,ph,d*.43),col.lerp(ZINC,.12),1,g,rot,false,v)
			src.block(t+Vector3.UP*ph*.51,Vector3(w*.60,.29,d*.46),metal,22,g,rot)
		for j in [-1.,1.]:
			src.block(top+rot*Vector3(j*(w*.5-.1),.47,0.),Vector3(.29,.62,d+.17),col,0,g,rot,true)
			src.block(top+rot*Vector3(0.,.47,j*(d*.5-.1)),Vector3(w,.62,.27),col,0,g,rot,true)
		var plant:=top+rot*Vector3(-w*.26,.99,d*.21)
		src.block(plant,Vector3(minf(5.,w*.28),1.73,2.29),metal,22,g,rot)
		for i in 2:
			shape(src,1,plant+rot*Vector3(-.72+float(i)*1.44,.95,0.),Vector3(1.22,.21,1.22),TAR,0,g,rot)
		if v>.25 and h>8.:
			var solar:=rot*Basis(Vector3.RIGHT,-.21)
			for i in 3:
				src.block(top+rot*Vector3(w*.23,.77,d*.07+i*1.48),Vector3(minf(w*.35,7.),.12,1.31),Color(.038,.085,.131),26,g,solar)
		if v>.77:
			shape(src,1,top+rot*Vector3(w*.22,1.91,-d*.2),Vector3(2.93,3.54,2.93),COPPER,22,g,rot)
			shape(src,1,top+rot*Vector3(w*.22,3.78,-d*.2),Vector3(3.11,.28,3.11),slate,0,g,rot)

func stepf(x:float,y:float)->float:
	return 0. if x<y else .86

var aprons:Dictionary={}

func record(src,p:Vector3,w:float,d:float,h:float,col:Color,v:float,g:int,id:String,angle:float=0.,station:bool=false,arcade:bool=false,detached:bool=false)->void:
	var bounds:=Vector2(w+9.,d+9.)
	var parcel:=Vector2(p.x,-p.z)
	var front:=Vector2(p.x,-p.z)
	var right_hand:=false
	var tile_pos:=Vector2(p.x,-p.z)
	var edge:=0.
	if not station and not detached and ZONE_IDS.has(id):
		var z:Array=src.ZONES[ZONE_IDS[id]]
		var dx:=float(z[5])/(3. if id in ["A","C","E"] else 2.)
		var dz:=float(z[6])*.5
		var a:=floori((float(z[4])-p.x)/dx)
		var b:=floori((-p.z-float(z[1]))/dz)
		var count_x:=3 if id in ["A","C","E"] else 2
		var ix:=a%count_x
		var is_back:=b%2==1
		var x1:=float(z[4])-a*dx
		var s1:=float(z[1])+b*dz
		var lane:=8. if id=="A" else 10.
		var street_x:=floori(float(a)/count_x)
		var street_s:=floori(float(b+1)*.5)
		var r_side:=(lane+(3. if street_x%4==0 else .0))*.5
		var l_side:=(lane+(3. if (street_x+1)%4==0 else .0))*.5
		edge=(lane+(4. if street_s%4==0 else .0))*.5
		var xmin:=x1-dx+(.32 if ix<count_x-1 else l_side+2.35)
		var xmax:=x1-(.32 if ix!=0 else r_side+2.35)
		var smin:=s1+(.33 if is_back else edge+2.35)
		var smax:=s1+dz-(edge+2.35 if is_back else .33)
		w=minf(w,2.*minf(p.x-xmin-1.6,xmax-p.x-1.6))
		d=minf(d,2.*minf(-p.z-smin-2.,smax+p.z-2.))
		w=maxf(w,9.82)
		d=maxf(d,10.36)
		if is_back:angle=PI
		parcel=Vector2((xmin+xmax)*.5,(smin+smax)*.5)
		bounds=Vector2(xmax-xmin,smax-smin)
		front=Vector2(p.x,smax if is_back else smin)
		right_hand=(ix==0 or ix==count_x-1)
		tile_pos=Vector2(x1-dx,s1+dz)
		var strip_y:=p.y+.213
		src.block(Vector3(parcel.x,strip_y,-parcel.y),Vector3(bounds.x,.25,bounds.y),YARD if id!="A" else PLANT,25,g,Basis.IDENTITY,false,v)
		# A joined lane through the centre of each block, with the pedestrian edge kept clear.
		for sign_x in [-1.,1.]:
			if sign_x<0. and ix==count_x-1 or sign_x>0. and ix==0:continue
			var x:=x1 if sign_x>0. else x1-dx
			var run:=smax-smin+.648
			src.block(Vector3(x+sign_x*(-1.275),strip_y+.032,-parcel.y),Vector3(2.562,.215,run+.035),Color(.159,.153,.142),25,g)
			# Slightly crowned gravel transition instead of a black vertical lip.
			src.block(Vector3(x-sign_x*2.581,strip_y+.044,-parcel.y),Vector3(.32,.147,run+.042),Color(.214,.202,.171),25,g,Basis(Vector3.BACK,sign_x*.164))
		src.block(Vector3(parcel.x,strip_y+.07,-(smin+1.59 if is_back else smax-1.59)),Vector3(bounds.x+.624,.241,3.87),Color(.134,.137,.129),25,g)
		# Broad, pale stone thresholds bridge the central service lane. One
		# continuous top for both facing courts instead of two open slits.
		var joint_s:=s1 if is_back else s1+dz
		var shared:=Vector2i(roundi(parcel.x*10.),roundi(joint_s*10.))
		if not aprons.has(shared):
			aprons[shared]=true
			var bridge_y:float=src.height(parcel.x,joint_s)+.337
			src.block(Vector3(parcel.x,bridge_y,-joint_s),Vector3(bounds.x+.647,.318,.472),Color(.332,.307,.261),3,g)
		var entry_dist:=maxf(.14,absf(front.y+p.z)-d*.5)
		var door_s:=front.y+(-.5 if is_back else .5)*entry_dist
		src.block(Vector3(p.x,p.y+.354,-door_s),Vector3(4.05,.152,entry_dist+.37),PALE,3,g)
		if id=="A" or v>.6:
			var planting:=Vector3(p.x+(-1. if v<.57 else 1.)*minf(4.51,w*.34),p.y+.405,-door_s)
			if entry_dist>4.1:tree(src,planting,4.24+v*1.54,v,g)
		yards+=1
	var index:=lots.size()
	var rot:=Basis(Vector3.UP,angle)
	var cue:=Beat.code(p)
	if station:
		if arcade:cue=posmod(cue+index*17,172)
		elif v<.4:cue=cue%102
	var tally:="Station" if station else id
	if not classes.has(tally):classes[tally]=[0,0,0,0]
	classes[tally][Beat.band(cue)]+=1
	var terrain_key:=Vector2i(floori(p.x/352.),floori(-p.z/352.))
	if not structural.has(terrain_key):structural[terrain_key]=Actor.new()
	if not shell_tiles.has(terrain_key):shell_tiles[terrain_key]=Actor.new()
	var shellkeeper:RefCounted=shell_tiles[terrain_key]
	brush=structural[terrain_key]
	var large:RefCounted
	if Terrace.applies(id,w,d,h,station):
		large=Terrace.new()
		large.call("fit",p,w,d,h,angle,cue,v)
	brush.begin(p,angle,h-.435,cue,large)
	shellkeeper.call("begin",p,angle,h-.435,cue,large)
	var shell_start:int=shellkeeper.get("count")
	_shell(shellkeeper,p,w,d,h,col,v,cue,id,angle)
	var shell_end:int=shellkeeper.get("count")
	_stage(terrain_key,brush,p,w,d,h,v,cue,col)
	var rec:={"index":index,"terrace":large,"p":p,"w":w,"d":d,"h":h,"col":col,"v":v,"group":g,"id":id,
		"angle":angle,"rect":Rect2(parcel-bounds*.5,bounds),"front":front,"station":station,"arcade":arcade,
		"key":terrain_key,"slot":shell_start,"end":shell_end,"tag":cue,"corner":right_hand,"tile":tile_pos,"lane":edge,"seed":seed_at(p.x,-p.z)}
	lots.append(rec)
	var akey:=cell(p)
	if not lookup.has(akey):lookup[akey]=[]
	lookup[akey].append(index)
	if station:station_ids.append(index)
	roof_home=p
	roof_tangent=rot.x
	roofing=true
	_roof(src,p,w,d,h,angle,id,v,g,col)
	if large and id=="D":large.call("crown",brush,w,d,h,col)
	roofing=false
	brush=null
	if not arcade:
		var pad:=p+Vector3.UP*.248
		src.block(pad,Vector3(w+1.63,.37,d+1.63),Color(.31,.294,.258),3,g,rot)
		# Thin cast contact at the footprint. The real near mesh casts directional shadows.
		src.block(p+Vector3.UP*.44,Vector3(w+.59,.012,d+.59),SHADOW,0,g,rot)

func _shell(a,p:Vector3,w:float,d:float,h:float,col:Color,v:float,cue:int,id:String,angle:float)->void:
	# Independently cut courses, not scaled architecture. The skin is swapped
	# atomically at close range. The rear remains and roof pieces never swap.
	var depth:=d*.5
	var half:=w*.5
	var grade:=Beat.band(cue)
	var total:=h-.435
	for j in 2:
		var x:=half*(-.5 if j==0 else .5)
		var side:=1+j
		var split:=grade==3 or (grade==2 and j==0)
		var rows:=clampi(roundi(total/3.45),2,5) if split else 1
		if split and a.terrace:rows=clampi(ceili(total/3.76),3,21)
		var rw:=total/rows
		var segments:=clampi(ceili(half/8.4),1,3) if split else 1
		var across:=clampi(ceili(d/8.),2,4) if split else 1
		if split and a.terrace:
			segments=clampi(ceili(half/5.83),2,6)
			across=clampi(ceili(d/6.24),3,13)
		for row in rows:
			var y:=rw*(row+.5)
			for k in segments:
				var span:=half/segments
				var lx:=x-half*.5+(k+.5)*span
				for e in [-1.,1.]:
					var phase:=fposmod(.451+v*.54+k*.71+row*.31+e*.29+j*.37,1.)
					a.item(lx,y,e*(depth-.23),span+.003,rw+.012,.46,col.lerp(SHADOW,.081*absf(e-1.)),1,0,Basis.IDENTITY,9,side,.49+phase*.49)
			for k in across:
				var span:=(d-.87)/across
				var z:=(k+.5)*span-depth+.435
				var phase:=fposmod(v+k*.331+row*.603+j*.281,1.)
				a.item((half-.23)*(-1. if j==0 else 1.),y,z,.46,rw+.012,span+.007,col,1,0,Basis.IDENTITY,9,side,.038+.39*phase)
		if not split:
			a.item(x,(h-.51)*.5,0.,w*.47,h-.64,d-1.48,col.darkened(.73),0,0,Basis.IDENTITY,9,side,v)

	# Large distant facades need their own depth. All of these box sections
	# stay in the coarse shell batch and disappear atomically at the near swap.
	if w>19.47 and h>8.6:
		for j in 2:
			var side:=1+j
			var sign_x:=(-1. if j==0 else 1.)
			var x:=sign_x*w*.246
			var frame_tint:=COPPER.lerp(TILE,v) if id!="A" else TAR
			var gap:=2.17
			var span:=w*.489-gap
			var center:=sign_x*(gap+span*.5)
			var phase:=fposmod(.297*j+.69*v,1.)
			var runs:=maxi(1,ceili(span/5.7)) if a.terrace else 1
			var shutter:=span/runs
			for run in runs:
				var cx:=center+sign_x*((run+.5)*shutter-span*.5)
				var pane_key:=fposmod(phase+.337*run,1.)
				a.item(cx,1.61,depth+.079,shutter*.932,2.774,.26,ZINC,10,0,Basis.IDENTITY,9,side,pane_key)
				a.item(cx,3.28,depth+.83,shutter,.238,1.94,frame_tint,5,0,Basis.IDENTITY,9,side,pane_key)
				a.item(cx,3.13,depth+1.756,shutter,.27,.112,PALE,2,0,Basis.IDENTITY,9,side,pane_key)
			for k in 3:
				var fx:=sign_x*(gap+.32+(span-.64)*float(k)*.5)
				a.item(fx,1.62,depth+.26,.308,3.19,.47,PALE,2,0,Basis.IDENTITY,9,side,phase)
			if v>.314:
				var height_steps:=clampi(floori(h/3.6),2,7)
				for k in range(2,height_steps,2):
					var y:=float(k)*3.49
					for run in runs:
						var cx:=x+sign_x*((run+.5)/runs-.5)*w*.369
						var rail_key:=fposmod(phase+.291*run+.011*k if a.terrace else phase,1.)
						a.item(cx,y,depth+.37,w*.367/runs,.237,.97,TAR,9,0,Basis.IDENTITY,9,side,rail_key)
						a.item(cx,y+.462,depth+.733,w*.369/runs,.687,.087,frame_tint,5,0,Basis.IDENTITY,9,side,rail_key)
			else:
				for k in 2:
					var z:=d*(.235 if k==0 else -.235)
					var ribs:=clampi(ceili(h*.9/3.62),2,22) if a.terrace and (grade==3 or (grade==2 and j==0)) else 1
					var rise:=h*.9/ribs
					for rib in ribs:
						var y:=h*.06+rise*(rib+.5)
						a.item(sign_x*(half+.13),y,z,.45,rise,.661,PALE,2,0,Basis.IDENTITY,9,side,fposmod(phase+rib*.31,1.))

func _stage(key:Vector2i,a,p:Vector3,w:float,d:float,h:float,v:float,tag:int,col:Color)->void:
	if Beat.band(tag)<2:return
	if a.terrace:
		a.terrace.courses(a,h,col)
	else:
		_small_court(a,w,d,h,v,tag,col)
	# One to three stable, camera-independent puffs per address. Clipped by the same
	# depth buffer as the existing market; no particle simulation or per-frame spawning.
	if not dust.has(key):dust[key]=[]
	var list:Array=dust[key]
	for i in range(3 if Beat.band(tag)==3 else 2):
		var seed:=fposmod(v*.651+float(i)*.437,1.)
		var where:Vector3=p+a.basis*Vector3((-.29+.32*i)*w,.83+seed*2.7,d*(.15+.18*cos(seed*8.)))
		var r:=clampf(w*.45,5.6,17.)
		var height2:=clampf(h*.38,4.,16.)
		var depth2:=clampf(d*.44,5.8,15.)
		list.append_array([1.,0.,0.,where.x,0.,1.,0.,where.y,0.,0.,1.,where.z,r,height2,depth2,.9+seed*.6,
			Beat.start(tag)+.21+float(i)*.485,1.16+seed*.47,3.54+seed*1.01,6.+seed*.94])
	# Coarse dust remains in the world. Small, late side clouds tug along
	# individual gutters. Obscured volume is clipped against real scene depth.
	for j in (2 if Beat.band(tag)>2 else 1):
		var s:=1. if j>0 else -1.
		var seed:=fposmod(.831*v+.327*j+.116,1.)
		var where:Vector3=p+a.basis*Vector3(s*(.5*w+.73),.693+seed*.363,(seed-.48)*d*.741)
		var delay:=.741+seed*.315+.48*float(j)
		var radius:=clampf(.271*d,3.8,7.23)
		list.append_array([1.,0.,0.,where.x,0.,1.,0.,where.y,0.,0.,1.,where.z,
			2.67+seed*1.72,1.61+seed*1.13,radius,1.08+seed*.717,
			Beat.start(tag)+delay,.832+seed*.38,3.33+seed*1.67,6.+seed*.94])

func _small_court(a,w:float,d:float,h:float,v:float,tag:int,col:Color)->void:
	var height:=h-.51
	var floors:=clampi(floori(height/3.5),2,7)
	var depth:=d*.5
	for wing in 2:
		var sign_x:=(-1. if wing==0 else 1.)
		if wing==1 and Beat.band(tag)<3:continue
		var tier:=.58 if Beat.band(tag)==2 else (.29 if wing==0 else .42)
		for j in range(1,floors):
			var level:=maxf(3.84,height*float(j)/float(floors))
			var shift:=sin(float(j)*1.71+v)*w*.024
			for i in 2:
				var phase:=fposmod(wing*.831+i*.42+j*.36+v,1.)
				a.item(w*.244*sign_x+shift,level,d*(-.24 if i==0 else .24),w*.462,.228,d*.47,PALE,9,0,Basis.IDENTITY,1,wing+1,phase)
		# Stepped pieces of plaster, torn brickwork, fluted lintels and aprons.
		for j in 5:
			var x:=maxf(1.812+w*.053,(.068+j*.095)*w)*sign_x
			var phase:=fposmod(.17*j*j+v+wing*.17,1.)
			var y:=maxf(1.03,height*tier*(.31+1.12*phase))
			var z:=(.41 if j%2==1 else -.31)*d
			var axes:=Basis(Vector3.BACK,(phase-.5)*.11)
			var kind:=20 if j%2==1 else 9
			a.item(x,y*.5,z,w*.096,y,.384,col,kind,0,axes,12,wing+1,phase)
			a.item(x,y+.11,z,w*.105,.25,.45,PALE,9,5,Basis(Vector3.BACK,.064+phase*.114),12,wing+1,phase)
			if j%2==0:
				# Stepped room returns: a solid half-lot panel used to read
				# as one unbroken box in the middle of the settled address.
				var depth_cut:=d*.461
				var wing_key:=fposmod(.28+v*.913+j*.366+wing*.43,1.)
				var low_span:=depth_cut*(.193+.105*phase)
				var high_span:=depth_cut*(.337+.115*wing_key)
				var z_left:=z*.39-(depth_cut-low_span)*.5
				var z_right:=z*.39+(depth_cut-high_span)*.5
				var high:=maxf(.74,y*(.614+.21*wing_key))
				var low:=maxf(.44,y*(.214+.26*phase))
				var tone:=col.lerp(PALE,.248+phase*.284)
				var lining:=Color(.124,.251,.254).lerp(Color(.43,.26,.136),wing_key).lerp(PALE,.173)
				a.item(x,low*.5-.026,z_left,.367,low,low_span,tone,20,0,Basis.IDENTITY,12,wing+1,phase)
				a.item(x,high*.5-.027,z_right,.371,high,high_span,tone,20,0,Basis.IDENTITY,12,wing+1,phase)
				var gap:=depth_cut-low_span-high_span
				var center:=z_left+(low_span+gap)*.5
				var stub:=minf(low*.557,.657)
				a.item(x,stub*.5,center,.388,stub,gap+.017,tone,9,0,Basis.IDENTITY,12,wing+1,phase)
				var incline:=Basis(Vector3.RIGHT,(.106+.258*phase)*(-1. if wing_key>.5 else 1.))
				a.item(x,high-.014,z_right,.467,.462,high_span*.96,col.lerp(PALE,.37),9,22+(j+wing)%3,incline,12,wing+1,phase)
				if j==4:
					var plaster_height:=high*(.627+.132*phase)
					a.item(x+sign_x*.183,.5*plaster_height,z_right,.067,plaster_height,high_span*.93,lining,0,0,Basis.IDENTITY,12,wing+1,phase)
					a.item(x+sign_x*.217,plaster_height-.091,z_right,.098,.103,high_span*.91,PALE,2,0,Basis.IDENTITY,12,wing+1,phase)
					a.item(x+sign_x*.132,low-.042,z_left,.477,.418,low_span*.94,PALE,9,23,incline,12,wing+1,phase)
					var angle0:=Basis(Vector3.RIGHT,-.386-.277*phase)
					a.item(x+sign_x*.18,stub*.432,center,.361,.397,gap*.868,lining,3,5,angle0,12,wing+1,phase)
		for j in 9:
			var seed:=fposmod(v*.581+float(j)*.719,1.)
			var z:=d*(.13+.432*sin(j*3.61))
			var x:=w*(.14+seed*.39)*sign_x
			a.item(x,.15+seed*.247,z,.67+seed*1.22,.31+.36*seed,1.12,PALE.lerp(YARD,v),9,5,
				Basis.from_euler(Vector3(seed*.53,seed*6.28,seed*.56)),4,wing+1,seed)

func disused(src,b:Vector4,id:String,g:int)->void:
	var p:Vector3=src.world(b.x,b.y,.239)
	var v:=seed_at(b.x,b.y)
	var w:=b.z
	var d:=b.w
	var industrial:=id in ["B","E","F"]
	var base:=YARD if industrial else PLANT.lerp(Color(.195,.232,.098),v)
	var z:Array=src.ZONES[ZONE_IDS[id]]
	var offset:=Vector2(float(z[4]),float(z[1]))
	var colstep:=float(z[5])
	var rowstep:=float(z[6])
	var offx:=fposmod(offset.x-b.x,colstep)
	var offs:=fposmod(b.y-offset.y,rowstep)
	var xspace:=minf(offx,colstep-offx)
	var sspace:=minf(offs,rowstep-offs)
	w=minf(w,2.*maxf(3.2,xspace-(8.22 if id=="A" else 9.22)))
	d=minf(d,2.*maxf(3.2,sspace-(8.53 if id=="A" else 9.53)))
	src.block(p,Vector3(w+.55,.22,d+.55),base,25,g)
	for e in [-1.,1.]:
		src.block(p+Vector3(w*.5*e,.195,0.),Vector3(.19,.28,d+.26),PALE,3,g)
		src.block(p+Vector3(0.,.195,d*.5*e),Vector3(w+.15,.28,.19),PALE,3,g)
	if industrial or (id in ["C","D"] and v>.56):
		if v<.52:
			for j in range(2+int(v*4.)):
				var at:=p+Vector3(-w*.35+4.46*j,.97,-d*.13)
				var tint:=COPPER if (j+int(v*11.))%2==0 else RUST
				src.block(at,Vector3(3.19,2.18,minf(d*.51,11.)),tint,22,g)
				src.block(at+Vector3.UP*1.12,Vector3(3.32,.16,minf(d*.51,11.)),TAR,0,g)
				add_obstacle(at,3.2,minf(d*.51,11.))
		else:
			var dims:=Vector3(w*.72,3.86,d*.63)
			src.block(p+Vector3.UP*1.94,dims,PALE,20,g)
			shape(src,3,p+Vector3.UP*4.68,Vector3(dims.x+1.5,1.76,dims.z+.8),ZINC,22,g)
			add_obstacle(p,dims.x,dims.z)
			for i in 3:
				src.block(p+Vector3((i-1)*dims.x*.26,1.69,dims.z*.5+.08),Vector3(dims.x*.21,3.21,.2),COPPER,22,g,Basis.IDENTITY,true)
	else:
		for i in 3:
			var at:=p+Vector3(-w*.278+i*w*.25,.14,(v-.5)*d*.46)
			tree(src,at,4.51+v*2.22,v+.088*float(i),g,v<.34)
		src.block(p+Vector3(0.,.14,d*.31),Vector3(w*.86,.068,2.4),PALE,3,g)
	vacant+=1

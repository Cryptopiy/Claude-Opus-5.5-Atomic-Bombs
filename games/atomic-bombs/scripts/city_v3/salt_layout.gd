extends RefCounted
## Pure worker-side street graph and geometry. Positions in the plan are (X,S), S=-Z.
## No resource loading, viewport access or global random stream on this thread.
const SEED := 7319
const Streets:=preload("res://scripts/city_v3/salt_roads.gd")
var roads=Streets.new()
var neighbourhood=preload("res://scripts/city_v3/salt_neighbourhood.gd").new()
const Parcels:=preload("res://scripts/city_v3/salt_parcels.gd")
var parcels=Parcels.new()
const TRACK := [Vector2(950,780),Vector2(1470,1530),Vector2(1920,2140),Vector2(1920,2290),
	Vector2(1840,2340),Vector2(1920,2460),Vector2(2360,3120),Vector2(3020,3930),
	Vector2(3560,4780),Vector2(4300,5500),Vector2(4700,6400)]
const ZONES := [
	["A",720,1920,0,3000,104,80,6,14,1080,4],["B",720,3120,3640,5440,210,160,8,24,216,0],
	["C",1920,3120,0,3000,96,112,18,42,276,3],["D",3120,4800,0,4120,130,170,26,64,258,2],
	["E",3120,4800,4120,5440,140,100,12,26,377,0],["F",4800,6720,0,5440,150,174,6,22,307,1]
]
const CLAY := Color(.53,.36,.25)
const STONE := Color(.58,.54,.43)
const BLUE := Color(.181,.251,.274)
const OXIDE := Color(.137,.287,.246)
const ROAD := Color(.092,.096,.106)
const IRON := Color(.067,.093,.10)
const WALK := Color(.32,.294,.258)
const AMBER := Color(.76,.44,.155)
const MILK := Color(.89,.8,.58)
const LEAF := Color(.105,.181,.115)
const PAL := [STONE,CLAY,Color(.31,.252,.24),Color(.51,.481,.442),Color(.46,.395,.283),Color(.265,.339,.36),Color(.635,.51,.388)]
var main_cells:Dictionary={}
var detail_cells:Dictionary={}
var counts:Dictionary={}
var segments:=0
var length_m:=0.
var total_parts:=0
var fine_parts:=0
var terrain_cache:Dictionary={}
var layout_hash:=0
var rng:=RandomNumberGenerator.new()
var clock_ms:=0.
var addresses:=PackedVector3Array()
var canceled:=false
var _heartbeat:=Mutex.new()
var _phase:=0
var _serial:=0
var _stopped:=false

func milestone(stage:int)->bool:
	_heartbeat.lock()
	_phase=stage
	_serial+=1
	var stop:=_stopped
	_heartbeat.unlock()
	canceled=stop
	return stop

func status_sample()->Vector2i:
	_heartbeat.lock()
	var sample:=Vector2i(_phase,_serial)
	_heartbeat.unlock()
	return sample

func stop_work()->void:
	_heartbeat.lock()
	_stopped=true
	_heartbeat.unlock()

var infill:Array=[]
var greensward:Array=[]

func height(x:float,s:float)->float:
	var key:=Vector2i(roundi(x/4.),roundi(s/4.))
	if not terrain_cache.has(key):
		terrain_cache[key]=TerrainMath.height(key.x*4.,-key.y*4.)
	return terrain_cache[key]

func world(x:float,s:float,h:float=0.)->Vector3:
	return Vector3(x,height(x,s)+h,-s)

func block(pos:Vector3,dims:Vector3,col:Color,kind:int=0,zone:int=0,rot:Basis=Basis.IDENTITY,detail:bool=false,variant:float=-1.)->void:
	if parcels.roofing:
		parcels.cap(0,pos,dims,col,kind,rot,variant)
		return
	var pool:Dictionary=detail_cells if detail else main_cells
	var span:=160. if detail else 640.
	var key:=Vector2i(floori(pos.x/span),floori(-pos.z/span))
	if not pool.has(key):pool[key]=[]
	var buf:Array=pool[key]
	var p:=rot.x*dims.x
	var u:=rot.y*dims.y
	var v:=rot.z*dims.z
	var seed:=variant if variant>=0. else fposmod(pos.x*.0184+pos.z*.03172+pos.y*.257,1.)
	buf.append_array([p.x,u.x,v.x,pos.x,p.y,u.y,v.y,pos.y,p.z,u.z,v.z,pos.z,
		col.r,col.g,col.b,float(zone)/8.,dims.x,dims.y,dims.z,float(kind)+seed*.997])
	total_parts+=1
	if detail:fine_parts+=1

func rect(x:float,s:float,h:float,w:float,y:float,d:float,col:Color,kind:int=0,zone:int=0,fine:bool=false)->void:
	block(world(x,s,h),Vector3(w,y,d),col,kind,zone,Basis.IDENTITY,fine)

func line(a:Vector2,b:Vector2,w:float,col:Color=ROAD,kind:int=2,sidewalk:bool=false,level:float=.15,chunk:float=46.,fine:bool=false)->void:
	var length:=a.distance_to(b)
	if length<.1:return
	if kind==2:
		segments+=1
		length_m+=length
		roads.record(a,b,w)
		return
	var n:=maxi(1,ceili(length/chunk))
	var ab:=b-a
	var phase:=float(segments%137)*.00031
	var pa:=world(a.x,a.y,level+phase)
	var edge:=.12 if kind==2 else .08
	for i in n:
		var v:=a+ab*float(i+1)/float(n)
		var pb:=world(v.x,v.y,level+phase)
		var forward:Vector3=pa.direction_to(pb)
		var side:=Vector3.UP.cross(forward).normalized()
		var basis:=Basis(side,forward.cross(side).normalized(),forward)
		var l:=pa.distance_to(pb)
		var m:=pa.lerp(pb,.5)
		block(m-Vector3.UP*edge,Vector3(w,edge*2.,l+.13),col,kind,0,basis,fine)
		if sidewalk:
			for j in [-1.,1.]:
				var sp:=m+side*float(j)*(w*.5+.84)
				block(sp,Vector3(1.7,.26,l+.12),WALK,3,0,basis,true)
		pa=pb

func _allowed(p:Vector2,r:float)->bool:
	if p.x<208.+.6*p.y+1.18*r or p.x+r>5440. or p.y-r<720. or p.y+r>6720.:return false
	if p.x>1730.-r and p.x<2110.+r and p.y>2140.-r and p.y<2580.+r:return false
	if p.y<2360. and absf(p.x-.81356*p.y)<8.+.01356*p.y+r:return false
	if p.y<1164. and absf(p.x-.87629*p.y)<6.+.038*p.y+r:return false
	if p.y<3720. and absf(p.x-.75132*p.y)<6.+.0165*p.y+r:return false
	if p.y<6300. and absf(p.x-.6875*p.y)<6.+.0114*p.y+r:return false
	if p.x>1680. and absf(p.y-2324.)<14.+r:return false
	if absf(p.y-5500.)<12.+r:return false
	for i in TRACK.size()-1:
		if p.y<TRACK[i].y-r-24. or p.y>TRACK[i+1].y+r+24.:continue
		if Geometry2D.get_closest_point_to_segment(p,TRACK[i],TRACK[i+1]).distance_to(p)<r+18.:return false
	return true

func _streets(z:Array)->void:
	var start_x:float=z[3]
	var start_s:float=z[1]
	var end_x:float=z[4]
	var end_s:float=z[2]
	var step_x:float=z[5]
	var step_s:float=z[6]
	var x:=end_x
	var w:=8. if z[0]=="A" else 10.
	var j:=0
	while x>=maxf(start_x,208.+.6*start_s):
		var last:=minf(end_s,(x-208.)/.6)
		if last>start_s+8. and (x<1728. or x>2115. or start_s>2580. or end_s<2140.):
			line(Vector2(x,start_s),Vector2(x,last),w+(3. if j%4==0 else .0),ROAD,2,j%2==0,.18)
		elif last>start_s+8.:
			line(Vector2(x,start_s),Vector2(x,2144.),w,ROAD,2,false,.18)
			if last>2592.:line(Vector2(x,2592.),Vector2(x,last),w,ROAD,2,false,.18)
		j+=1
		x-=step_x
	var s:=start_s
	j=0
	while s<end_s-1.:
		var left:=maxf(start_x,208.+.6*s)
		if s<2140. or s>2580. or left>2115.:
			line(Vector2(left,s),Vector2(end_x,s),w+(4. if j%4==0 else 0.),ROAD,2,j%2==0,.21)
		else:
			if left<1728.:line(Vector2(left,s),Vector2(1728,s),w)
			line(Vector2(2115,s),Vector2(end_x,s),w)
		s+=step_s
		j+=1

func _district(z:Array)->void:
	rng.seed=SEED*101+int(String(z[0]).unicode_at(0))
	_streets(z)
	var start_x:float=z[3]
	var start_s:float=z[1]
	var end_x:float=z[4]
	var end_s:float=z[2]
	var step_x:float=z[5]
	var step_s:float=z[6]
	var eligible:Array=[]
	var s:=start_s
	var columns:=3 if z[0] in ["A","C","E"] else 2
	var dx:=step_x/columns
	var ds:=step_s*.5
	while s<end_s:
		var x:=end_x
		while x>maxf(start_x,208.+.6*s):
			for i in columns:
				for j in 2:
					var ax:=x-(i+.5)*dx+rng.randf_range(-.044,.044)*dx
					var az:=s+(j+.5)*ds+rng.randf_range(-.04,.04)*ds
					var w:=minf(dx-17.,rng.randf_range(.43,.75)*dx)
					var d:=minf(ds-17.,rng.randf_range(.37,.79)*ds)
					var radius:=.5*Vector2(w,d).length()
					if ax-w*.5<start_x+6. or az+d*.5>end_s-6. or not _allowed(Vector2(ax,az),radius):continue
					if not _reserved(Vector2(ax,az),radius):
						eligible.append(Vector4(ax,az,w,d))
			x-=step_x
		s+=step_s
	for j in range(eligible.size()-1,0,-1):
		var k:=rng.randi_range(0,j)
		var tmp:Vector4=eligible[j]
		eligible[j]=eligible[k]
		eligible[k]=tmp
	var count:=mini(eligible.size(),int(z[9]))
	for i in count:
		if i%96==0 and milestone(_phase):return
		var b:Vector4=eligible[i]
		var h:=rng.randf_range(z[7],z[8])
		var pos:=world(b.x,b.y)
		var w:=b.z
		var d:=b.w
		var group:int=z[10]
		var col:Color=PAL[rng.randi_range(0,PAL.size()-1)]
		var v:=rng.randf()
		if z[0]=="B":col=col.lerp(BLUE,.48)
		if z[0]=="D":col=col.lerp(STONE,.42)
		if z[0]=="E":col=col.lerp(CLAY,.34)
		parcels.record(self,pos,w,d,h,col,v,group,z[0])
		addresses.append(Vector3(b.x,h,b.y))
		layout_hash=(layout_hash*31+roundi(b.x*13.+b.y*41.+h*7.))%2147483629
	counts[z[0]]=count
	for n in range(count,eligible.size()):
		var lot:Vector4=eligible[n]
		if n%5!=0:
			var a:=parcels.seed_at(lot.x,lot.y)
			if a<(.61 if z[0]=="C" else (.46 if z[0] in ["D","E","F"] else .255)):
				infill.append([lot,z[0],z[10],a])
			else:parcels.disused(self,lot,z[0],z[10])
			if a>=(.61 if z[0]=="C" else (.46 if z[0] in ["D","E","F"] else .255)):neighbourhood.open_space.append([lot,z[0],z[10]])
		else:greensward.append([lot,z[0],z[10]])

func _reserved(p:Vector2,r:float)->bool:
	for a in [Vector2(4400,6400),Vector2(2840,3780),Vector2(1020,1164)]:
		if p.distance_to(a)<(50. if a.y<2000. else 64.)+r:return true
	return false

func _house(pos:Vector3,w:float,d:float,h:float,col:Color,v:float,g:int,id:String)->void:
	var upper:=Y(h)
	var cap:Color=IRON.lerp(BLUE,v)
	block(pos+Y((h-.7)*.5),Vector3(w,h+.7,d),col,1,g,Basis.IDENTITY,false,v)
	if id=="A" and v>.19:
		# Two sloping sides with a genuine ridge. No painted roof triangle.
		for sign_x in [-1.,1.]:
			var pitch:=float(sign_x)
			block(pos+upper+Vector3(w*.248*pitch,w*.059,0),Vector3(w*.558,.39,d+.78),cap.lerp(CLAY,v*.31),0,g,Basis(Vector3.BACK,-.24*pitch))
	else:
		block(pos+upper,Vector3(w+.46,.73,d+.57),cap,0,g)
		if id=="D" or v>.73:
			block(pos+upper+Y(1.05),Vector3(w*.54,2.1,d*.52),col.darkened(.29),0,g)
		if id=="B":
			for j in 3:
				block(pos+upper+Vector3(w*(float(j)-1.)*.245,.76,0.),Vector3(w*.13,1.66,d*.83),BLUE,9,g,Basis(Vector3.BACK,.24),true)
	# Break the outline at the scale of a street as well as an aerial view.
	var dark:=col.lerp(IRON,.74)
	if id in ["B","D","E","C","F"]:
		var shift:=w*.13*(-1. if v<.5 else 1.)
		var rise:=clampf(h*(.044+.061*v),.55,3.8)
		if id=="D" or (id=="C" and v<.66):
			block(pos+upper+Vector3(shift,rise*.52,-d*.13),Vector3(w*.58,rise,d*.46),dark,1,g,Basis.IDENTITY,false,v)
			block(pos+upper+Vector3(shift,rise+.07,-d*.13),Vector3(w*.61,.21,d*.5),OXIDE,0,g)
			block(pos+Vector3(-w*.24,h*.51,d*.501),Vector3(w*.112,h*.93,1.34),dark,1,g,Basis.IDENTITY,false,1.-v)
		elif id=="B" or id=="E":
			for k in 3:
				block(pos+upper+Vector3(w*(k-1)*.28,.79,d*.09),Vector3(w*.172,1.7,d*.65),cap,0,g,Basis(Vector3.BACK,.13))
			block(pos+Vector3(w*.25,h*.56,-d*.5),Vector3(w*.22,h*1.12,2.1),dark)
		elif id=="F" and v<.5:
			block(pos+upper+Vector3(w*.2,.78,0.),Vector3(w*.46,1.74,d*.82),dark,1,g)
		if v>.53:
			block(pos+Vector3(0.,h*.15,d*.5+.42),Vector3(w*.96,h*.28,1.),dark,10,g,Basis.IDENTITY,true)
			block(pos+Vector3(0.,h*.29,d*.5+.84),Vector3(w*1.01,.36,2.4),cap,0,g,Basis.IDENTITY,true)
		if v>.72:
			block(pos+Vector3(w*.5+.17,h*.48,-d*.33),Vector3(.88,h*.94,1.37),STONE,0,g)
	if id=="A" and v>.61:
		block(pos+upper+Vector3(-w*.22,w*.104,-d*.21),Vector3(1.37,1.56,1.62),STONE)
	# A solid foundation and a low apron ground even a distant building in the terrain.
	block(pos+Y(-.07),Vector3(w+3.,.27,d+3.),Color(.067,.082,.086),14,g)
	if id!="light" and (v<.22 or v>.81):
		var tree:=pos+Vector3((.47 if v<.23 else -.38)*w,0.,d*.5+3.45)
		_crown(tree,3.1+minf(4.5,h*.19),v,g)
	var entry:=pos+Vector3((v-.5)*w*.46,0.,d*.5)
	block(entry+Y(1.51),Vector3(2.94,3.04,.34),IRON,10,g,Basis.IDENTITY,true)
	block(entry+Vector3(0,3.34,.83),Vector3(4.66,.25,2.02),cap,0,g,Basis.IDENTITY,true)
	for j in [-1.,1.]:
		block(entry+Vector3(float(j)*1.56,1.55,.29),Vector3(.23,3.14,.42),STONE,0,g,Basis.IDENTITY,true)
	if v>.52:
		block(pos+upper+Vector3(w*.22,1.,-d*.11),Vector3(1.84,2.02,2.22),WALK,0,g,Basis.IDENTITY,true)
	elif h>10.:
		for j in mini(6,floori(h/4.)-1):
			block(entry+Vector3(-w*.1,4.1+j*3.6,.59),Vector3(w*.34,.17,1.54),STONE,0,g,Basis.IDENTITY,true)
			block(entry+Vector3(-w*.1,4.56+j*3.6,1.28),Vector3(w*.34,.71,.12),BLUE,0,g,Basis.IDENTITY,true)
	# Roof trim, utility seams and a real recessed first-floor jamb.
	block(pos+Vector3(-w*.5-.07,h*.45,d*.28),Vector3(.24,h*.91,.26),IRON,0,g,Basis.IDENTITY,true)
	block(pos+Vector3(0.,-.19,0.),Vector3(w+1.6,.46,d+1.65),WALK,3,g,Basis.IDENTITY,true)

func _crown(p:Vector3,h:float,phase:float,g:int)->void:
	parcels.tree(self,p,h,phase,g)

func Y(h:float)->Vector3:
	return Vector3.UP*h

func _avenues()->void:
	for i in TRACK.size()-1:
		if i==3:
			# Leave the corner lamp on a pedestrian island instead of the roadway.
			# Approach the plaza from its shoulders, not across the tips of
			# the two acute corners. Both mouths now meet the cross street at 90°.
			line(TRACK[i],Vector2(1884,2298),13.,ROAD,2,true,.33,24.)
			line(Vector2(1884,2298),Vector2(1846,2300),13.,ROAD,2,true,.33,24.)
			line(Vector2(1846,2300),Vector2(1846,2324),17.,ROAD,2,true,.33,24.)
		elif i==4:
			# Curve outside the old-market footings. The plaza remains a pedestrian island.
			line(Vector2(1846,2324),Vector2(1846,2397),17.,ROAD,2,true,.33,24.)
			line(Vector2(1846,2397),TRACK[i+1],17.,ROAD,2,true,.33,24.)
		else:
			line(TRACK[i],TRACK[i+1],22.,ROAD,2,true,.33,24.)
	line(TRACK[3],Vector2(1956,2298),13.,ROAD,2,true,.33,24.)
	line(Vector2(1956,2298),Vector2(1989,2300),13.,ROAD,2,true,.33,24.)
	line(Vector2(1989,2300),Vector2(1989,2355),17.,ROAD,2,true,.33,24.)
	line(Vector2(1989,2355),TRACK[5],17.,ROAD,2,true,.33,24.)
	# Close the two service loops around the old market. All stopped grid
	# segments now meet a perimeter street; the west side joins the coast road.
	line(Vector2(1728,2144),Vector2(1728,2533.33333),9.)
	line(Vector2(2115,2144),Vector2(2115,2592),9.)
	line(Vector2(1728,2144),Vector2(2115,2144),10.)
	line(Vector2(1728,2324),Vector2(5440,2324),15.,ROAD,2,true,.365,24.)
	line(Vector2(1728,2413),Vector2(1846,2397),8.)
	line(Vector2(640,720),Vector2(4240,6720),11.,ROAD,2,true,.245)
	line(Vector2(4240,6720),Vector2(5440,6720),11.,ROAD,2,false,.22)
	line(Vector2(3000,720),Vector2(3640,720),12.,ROAD,2,true,.22)
	line(Vector2(3000,3120),Vector2(3640,3120),12.,ROAD,2,true,.22)
	line(Vector2(3320,720),Vector2(3320,3120),12.,ROAD,2,true,.24)
	for s in [1164.,1760.,2760.]:
		line(Vector2(3000.,s),Vector2(3640.,s),7.,ROAD,2,true,.255)
	line(Vector2(3508,5500),Vector2(5440,5500),14.,ROAD,2,true,.27)
	# Dry swale: footpaths, clustered canopies, disused rail ties and light wells.
	for x in [3090.,3502.]:
		for i in 12:
			var a:=Vector2(x+sin(i*.79)*48.,720.+i*200.)
			var b:=Vector2(x+sin((i+1)*.79)*48.,920.+i*200.)
			line(a,b,3.5,WALK,3,false,.18)
			for k in 6:
				var p:=a.lerp(b,(k+.2)/6.)+Vector2(6.+rng.randf()*6.,0.)
				if absf(p.y-2324.)<18.:continue
				var root:=world(p.x,p.y)
				var h:=rng.randf_range(3.,7.8)
				block(root+Y(h*.42),Vector3(.41,.84*h,.43),IRON,11,0,Basis.IDENTITY,true)
				block(root+Y(h*.78),Vector3(4.3,h*.52,3.8),LEAF.lerp(OXIDE,.3*rng.randf()),0,0,Basis(Vector3.UP,rng.randf()))
				block(root+Vector3(-1.,h*.91,1.),Vector3(3.3,h*.38,2.9),LEAF,0,0,Basis(Vector3.UP,rng.randf()),true)
	for par in [-1.,1.]:
		var delta:float=par*.82
		line(Vector2(3320.+delta,720),Vector2(3320.+delta,3120),.11,STONE,0,false,.35,22.,true)
	# Three independent groups physically placed on long sight lines from the post.
	for a:Vector4 in [Vector4(4400,6400,38,1),Vector4(2840,3780,56,2),Vector4(1020,1164,14,4)]:
		for i in 3:
			var x:=a.x+(i-1)*(29. if a.w==4. else 42.)+(10. if a.w==1. else 0.)
			var s:=a.y-(i-1)*(14. if a.w==1. else .0)
			var p:=world(x,s)
			var h:=a.z-float(i%2)*2.
			_house(p,20.,19.,h,STONE,.38+.1*i,int(a.w),"light")
			# Three high clerestories in the distant workshops, an exception to the 6–22 m townscape.
			var roof_windows:=6 if a.w==1. else 3
			for j in roof_windows:
				block(p+Vector3(0.,h-1.6-j*2.9,9.61),Vector3(18.,2.05,.26),MILK,8,int(a.w))
				block(p+Vector3(-10.11,h-1.6-j*2.9,0.),Vector3(.26,2.05,16.),MILK,8,int(a.w))

func _entry()->void:
	# Return of the copper colour before the first street. All points from the proposal.
	line(Vector2(199,335),Vector2(237,353),.61,STONE,3,false,.45,4.)
	line(Vector2(368,450),Vector2(428,586),2.1,WALK,3,false,.16,8.)
	line(Vector2(428,586),Vector2(670,760),2.1,WALK,3,false,.16,8.)
	line(Vector2(670,760),Vector2(694,764),2.1,WALK,3,false,.16,8.)
	line(Vector2(694,764),Vector2(950,780),7.8,ROAD,2,true,.26,18.)
	rect(396,418,.77,.1,1.6,.16,IRON)
	rect(396,418,1.31,.86,.61,.09,CLAY)
	rect(396,417.94,1.31,.76,.53,.03,MILK,3)
	for j in 6:
		rect(395.97,417.918,1.47-.06*j,.54,.014,.012,IRON)
	for i in [-1.,1.]:
		rect(428.+i*1.98,586,1.26,.13,2.52,.13,OXIDE)
	rect(428,586,2.52,5.6,.18,2.8,OXIDE)
	rect(428,585.16,2.39,4.7,.095,.15,MILK,4,4)
	rect(428,586.25,.45,3.44,.14,.53,CLAY,11)
	rect(428,586.78,1.27,3.94,2.18,.12,BLUE)
	rect(428,585.1,.19,5.5,.04,2.1,AMBER,12,4)
	rect(694,770,3.3,18.,7.,8.,STONE,1,4)
	rect(694,765.88,1.82,13.4,2.96,.21,BLUE,10,4)
	rect(694,765.34,3.64,15.,.41,1.67,OXIDE)
	for i in 7:rect(688+i*2.,765.75,1.86,.13,3.14,.14,IRON)

func build()->void:
	var start:=Time.get_ticks_usec()
	rng.seed=SEED
	for i in ZONES.size():
		if milestone(i+1):return
		_district(ZONES[i])
	if milestone(7):return
	_avenues()
	_entry()
	var landmark=preload("res://scripts/city_v3/salt_station.gd").new()
	landmark.dress(self)
	_small_streets()
	if milestone(8):return
	roads.build(self)
	if milestone(9):return
	neighbourhood.dress(self)
	if milestone(10):return
	parcels.finish()
	for pool:Dictionary in [main_cells,detail_cells]:
		for key in pool:pool[key]=PackedFloat32Array(pool[key])
	terrain_cache.clear()
	clock_ms=(Time.get_ticks_usec()-start)/1000.
	milestone(11)

func _small_streets()->void:
	# Leave the original 2514 addresses (and their hash) byte-for-byte stable.
	# Infill uses a separate planning list, after the last original address.
	for row in infill:
		var b:Vector4=row[0]
		var id:String=row[1]
		var group:int=row[2]
		var v:=fposmod(float(row[3])*3.871+parcels.seed_at(b.y,b.x),1.)
		var h:=lerpf(7.14,12.81,v)
		if id=="D":h+=6.38
		elif id=="C":h+=2.21
		var shade:=Color(.391,.318,.243).lerp(STONE,v)
		var width:=minf(b.z*.94,29.3)
		var deep:=minf(b.w*.881,27.7)
		parcels.record(self,world(b.x,b.y),width,deep,h,shade,v,group,id)
	for row in greensward:
		var b:Vector4=row[0]
		var v:=parcels.seed_at(b.y,b.x)
		var x:=b.x
		var s:=b.y
		var g:int=row[2]
		var w:=minf(b.z*.71,24.)
		var d:=minf(b.w*.64,23.)
		var p:=world(x,s)
		var green:=Color(.152,.208,.091).lerp(Color(.134,.145,.116),v)
		block(p+Y(.203),Vector3(w,.212,d),green,25,g)
		block(p+Y(.335),Vector3(w+.32,.049,1.9),WALK,3,g)
		for edge in [-1.,1.]:
			var pos:=p+Vector3(w*.297*edge,.274,d*.282*edge)
			parcels.tree(self,pos,4.62+v*1.35,v,g)
			block(pos+Vector3(w*.18*edge,.23,.0),Vector3(.687,.53,d*.38),LEAF,13,g)
			block(pos+Vector3(-1.5,.32,-1.47*edge),Vector3(2.03,.451,.55),CLAY,11,g,Basis.IDENTITY,true)
	# Civic square and low stalls keep the white band on the crown-view
	# lines free. No address placed within the four protected sight cones.
	for side in [-1.,1.]:
		var x:float=1920.+side*51.41
		for i in 4:
			var s:=2194.+i*28.
			var p:=world(x,s)
			block(p+Y(.272),Vector3(21.3,.275,26.86),Color(.166,.201,.094),25,3)
			block(p+Y(.389),Vector3(4.09,.093,27.1),WALK,3,3)
			for k in [-1.,1.]:
				var s1:float=s+7.13*k
				var at:=world(x+side*7.26,s1,.431)
				parcels.tree(self,at,4.11+.69*(i%3),fposmod(.41*i+.19*k,1.),3)
				var bench:=world(x+side*4.01,s1,.649)
				block(bench,Vector3(.62,.44,2.77),CLAY,11,3,Basis.IDENTITY,true)
				parcels.add_obstacle(bench,.62,2.77)
	# The rail-station service yards run alongside, never across, the arterial.
	for i in 8:
		var a:=.134*i
		var x:=2075.+float(i)*4.09
		var y:=2447.+8.54*sin(.841*i)
		var p:=world(x,y)
		block(p+Y(1.11),Vector3(3.21,2.19,7.23),CLAY.lerp(OXIDE,a),22,3)
		block(p+Y(2.29),Vector3(3.33,.183,7.41),IRON,0,3)
		parcels.add_obstacle(p,3.21,7.23)
	for i in 7:
		var x:=2079.+float(i%2)*18.3
		var s:=2169.+i*23.32
		var p:=world(x,s)
		block(p+Y(.261),Vector3(16.,.297,19.84),Color(.178,.222,.103),25,3)
		for k in [-1.,1.]:
			parcels.tree(self,p+Vector3(k*4.38,.421,4.37),5.73+i*.26,fposmod(.2084*i+.27*k,1.),3)
		block(p+Y(1.74),Vector3(8.42,3.18,5.7),CLAY,20,3)
		block(p+Y(3.45),Vector3(9.68,.314,6.43),OXIDE,22,3)
		parcels.add_obstacle(p,8.42,5.71)
		for k in 3:block(p+Vector3((k-1)*2.56,1.78,2.932),Vector3(1.91,2.41,.174),BLUE,10,3,Basis.IDENTITY,true)
	print("V3 INFILL extra_addresses=",infill.size()," greens=",greensward.size()," all=",parcels.lots.size())

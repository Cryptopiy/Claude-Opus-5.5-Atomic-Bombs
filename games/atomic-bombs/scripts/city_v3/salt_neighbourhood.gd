extends RefCounted
## Worker-side town dressing. Metric plan coordinates (X, S = -Z). The immutable
## urban atlas is derived from these same props, not a crop of a particular shot.
const Motor:=preload("res://scripts/city_v3/salt_motor.gd")
const WIDTH:=2048
const HEIGHT:=2304
const STEP:=3.
const STONE:=Color(.381,.339,.278)
const OCHRE:=Color(.454,.214,.108)
const SLATE:=Color(.087,.114,.133)
const TREE:=Color(.078,.149,.061)
const IRON:=Color(.071,.087,.091)
const COPPER:=Color(.098,.242,.192)
const PAVE:=Color(.237,.235,.216)
const IVORY:=Color(.691,.596,.437)
const Actor:=preload("res://scripts/city_v3/salt_actor.gd")
const Beat:=preload("res://scripts/city_v3/salt_cadence.gd")
var open_space:Array=[]
var pixels:=PackedByteArray()
var frame:Image
var source
var lamps:=0
var light_marks:=PackedVector4Array()
var additions:=0
var squares:=0
var annexes:=0
var vehicles:=0
var scars:=0
var rubble:=0
var edge_woods:=0
var excluded:Dictionary={}
var stream:=RandomNumberGenerator.new()

func _contact(p:Vector2,w:float,d:float,pad:=3.7,amount:=.87)->void:
	var x0:=maxi(0,floori((p.x-.5*w-pad)/STEP))
	var x1:=mini(WIDTH,ceili((p.x+.5*w+pad)/STEP))
	var y0:=maxi(0,floori((p.y-.5*d-pad)/STEP))
	var y1:=mini(HEIGHT,ceili((p.y+.5*d+pad)/STEP))
	for j in range(y0,y1):
		var oy:=maxf(.0,absf((j+.5)*STEP-p.y)-.5*d)
		for i in range(x0,x1):
			var ox:=maxf(.0,absf((i+.5)*STEP-p.x)-.5*w)
			var n:=roundi(255.*amount*(1.-smoothstep(.0,pad,sqrt(ox*ox+oy*oy))))
			var k:=(j*WIDTH+i)*4
			if n>pixels[k]:pixels[k]=n

func _dab(p:Vector2,rx:float,ry:float,channel:int,intensity:float,tag:int=0)->void:
	var x0:=maxi(0,floori((p.x-rx)/STEP))
	var x1:=mini(WIDTH,ceili((p.x+rx)/STEP))
	var y0:=maxi(0,floori((p.y-ry)/STEP))
	var y1:=mini(HEIGHT,ceili((p.y+ry)/STEP))
	for j in range(y0,y1):
		var oy:=((j+.5)*STEP-p.y)/ry
		for i in range(x0,x1):
			var ox:=((i+.5)*STEP-p.x)/rx
			var weight:=1.-ox*ox-oy*oy
			if weight<=0.:continue
			var k:=(j*WIDTH+i)*4+channel
			var v:=roundi(255.*intensity*weight*(weight if channel==1 else .78+.21*absf(sin(i*12.+j*4.7))))
			if pixels[k]<v:
				pixels[k]=mini(v,255)
				if channel==2:pixels[k+1]=roundi(mini(v,255)*float(tag%64)/63.)

func _bed()->void:
	# Open, gently undulating apron between parcels. Share indexed vertices
	# within each road tile and keep it beneath both the asphalt and walks.
	for iz in range(1,16):
		for ix in range(0,12):
			var center:=Vector2((ix+.5)*512.,(iz+.5)*512.)
			if center.x>5720. and center.y>6880.:continue
			var tile=source.roads._tile(center)
			var first:int=tile.points.size()
			for j in 17:
				for i in 17:
					var v:Vector3=source.world(ix*512.+i*32.,iz*512.+j*32.,.138)
					tile.add(v,Color(5./32.,.0,.0),Vector2.ZERO,Vector2.ZERO)
					if i<16 and j<16:
						var k:=first+j*17+i
						tile.index.append_array(PackedInt32Array([k,k+18,k+1,k,k+17,k+18]))

func _pole(p:Vector2,inward:Vector2,r:float,h:float,bank:int)->void:
	var pos:Vector3=source.world(p.x,p.y,.407)
	var dir:=Vector3(inward.x,0.,-inward.y)
	var basis:=Basis(dir,Vector3.UP,dir.cross(Vector3.UP))
	var shade:=Color(.298,.284,.237) if bank==0 else Color(.177,.214,.237)
	source.parcels.shape(source,1,pos+Vector3.UP*(h*.5),Vector3(.141,h,.141),shade,0,0,basis)
	source.block(pos+Vector3.UP*(h-.17)+dir*.811,Vector3(1.87,.138,.169),shade,0,0,basis)
	source.block(pos+Vector3.UP*(h-.31)+dir*1.53,Vector3(1.09,.221,.507),IVORY,27,0,basis)
	source.parcels.shape(source,1,pos+Vector3.UP*.458,Vector3(.236,.967,.236),SLATE.lerp(shade,.61),0,0,basis)
	source.block(pos+Vector3.UP*.963,Vector3(.247,.062,.247),OCHRE,0,0,basis,true)
	source.block(pos+Vector3.UP*.072,Vector3(.352,.165,.352),shade,0,0,basis,true)
	source.block(pos+Vector3.UP*(h-.37)+dir*.39,Vector3(1.08,.087,.11),shade,0,0,basis*Basis(Vector3.BACK,.61),true)
	source.parcels.add_obstacle(pos,.35,.35)
	_dab(p+inward*1.89,r,r*.936,1,.92)
	lamps+=1

func _street_lights()->void:
	for e in source.roads.links:
		var a:Vector2=source.roads.nodes[e.u].at
		var b:Vector2=source.roads.nodes[e.v].at
		var d:=a.direction_to(b)
		var n:=Vector2(-d.y,d.x)
		var half:float=e.r
		var l:float=e.length-e.trim[0]-e.trim[1]
		if l<18.:continue
		var count:=maxi(1,roundi(l/(35. if half>=6. else 54.)))
		var district:=int(a.x*.061+a.y*.071)%3
		for j in count:
			var side:=1. if (j+district)%2==0 else -1.
			var at:=a+d*(float(e.trim[0])+l*(j+.5)/count)
			if absf(at.x-1920.)<19. and at.y<2300. and at.y>2140.:continue
			if at.distance_squared_to(Vector2(1904.,2308.))<420.:continue
			var along:=n*side
			# One verge, not a row through the usable width of the pavement.
			# Keep the middle of every residential entry clear on both sides.
			var old_point:=at+along*(half+1.86)
			var point:=at+along*(half+.507)
			if absf(d.x)>.97 and at.y<1920. and at.x<3000.:
				var lane:=104./3.
				var at_door:=3000.-roundf((3000.-point.x)/lane)*lane
				var clearance:=point.x-at_door
				if absf(clearance)<5.4 and l>24.:
					# Prefer the far shoulder of the approach. This leaves an
					# open view beside the existing short frontage light, without
					# pushing a neighbouring post into a junction or driveway.
					var offset:=5.512 if clearance>.0 else -5.512
					var alt:=at_door-offset
					var start_x:float=a.x+d.x*float(e.trim[0])
					if absf(alt-start_x)>3.27 and absf(alt-start_x)<l-3.27:point.x=alt
					else:point.x=at_door+offset
			light_marks.append(Vector4(old_point.x,old_point.y,point.x,point.y))
			_pole(point,-along,11.8+half*.333,5.08+.31*half,district)
	for x in [1908.,1932.]:
		for j in 5:_dab(Vector2(x,2166.+j*28.),12.,13.41,1,1.)
	_contact(Vector2(1924.4,2260.),3.81,22.17,2.4,.99)
	_contact(Vector2(1898.,2360.),20.,46.,10.)
	_contact(Vector2(1942.,2360.),20.,46.,10.)
	_contact(Vector2(1872.,2368.),28.,44.,5.74)
	for j in 6:_dab(Vector2(1859.+(j%2)*19.,2348.+(j/2)*15.),9.,12.,2,1.,203)
func _car(pos:Vector3,tone:float,east:bool=false)->void:
	var rot:=Basis(Vector3.UP,(PI*.5 if east else .0)+(PI if tone>.325 else .0))
	var cell:=Vector2i(floori(pos.x/352.),floori(-pos.z/352.))
	if not source.parcels.structural.has(cell):source.parcels.structural[cell]=Actor.new()
	var brush:RefCounted=source.parcels.structural[cell]
	brush.call("begin",pos-Vector3.UP*.435,.0,1.66,Beat.code(pos))
	var k:=Motor.chassis(brush,pos,rot,false)
	var width:=2.*float(Motor.WIDTH[k])+.13
	var length:=2.*float(Motor.HALF[k])+.142
	source.parcels.add_obstacle(pos,length if east else width,width if east else length)
	_contact(Vector2(pos.x,-pos.z),length if east else width,width if east else length,1.21,.56)
	vehicles+=1


func _park(base:Vector2,w:float,d:float,v:float,g:int,car_lot:bool)->void:
	var p:Vector3=source.world(base.x,base.y,.224)
	if car_lot:
		var usable:=floorf(w/2.83)*2.83
		source.block(p,Vector3(usable,.276,d),Color(.078,.081,.09),28,g)
		var bays:=floori(usable/2.83)
		for j in bays:
			var coin:=fposmod(v+j*.6893,1.)
			if coin>.59:continue
			var x:=base.x+2.83*(j+.5)-usable*.5
			var s:=base.y+(-.5*d+3.09 if coin>.17 else .5*d-3.09)
			_car(Vector3(x,p.y+.138,-s),coin)
		var border:=p+Vector3(usable*.5,.23,.0)
		source.block(border,Vector3(.33,.226,d),STONE,3,g)
	else:
		var tint:=TREE.lerp(Color(.219,.213,.124),v)
		source.block(p,Vector3(w,.263,d),tint,25,g,Basis.IDENTITY,false,v)
		source.block(p+Vector3(.0,.123,.0),Vector3(w,.085,2.57),PAVE,3,g)
		source.block(p+Vector3((v-.5)*w*.67,.123,.0),Vector3(2.139,.083,d),STONE,3,g)
		for j in 3:
			var x:=base.x+(-.312+float(j)*.31)*w
			var s:=base.y+d*(.263 if j==1 else -.26)
			var at:Vector3=source.world(x,s,.367)
			var size:=minf(4.05+v*3.48+float(j)*.37,w*.283)
			source.parcels.tree(source,at,size,fposmod(.342*j+v,1.),g,j==1)
			_dab(Vector2(x,s),size*.51,size*.57,0,.61)
			var stone:=at+Vector3(.0,.247,1.72 if j==1 else -1.72)
			source.block(stone,Vector3(2.29,.49,.59),OCHRE,11,g,Basis.IDENTITY,true)
			source.parcels.add_obstacle(stone,2.29,.592)
		for j in 2:
			var at:=p+Vector3((j-.5)*w*.8,.327,(.29 if j==1 else -.32)*d)
			source.block(at,Vector3(w*.081,.62,d*.21),tint.darkened(.29),13,g)
	squares+=1

func _reclaim()->void:
	# Continue the lot all the way to its own driveway instead of ending in
	# a lone walled rectangle. The far end stays below the pedestrian kerb.
	for row in open_space:
		var b:Vector4=row[0]
		var id:String=row[1]
		var z:Array=source.ZONES[source.parcels.ZONE_IDS[id]]
		var pitch:=float(z[5])/(3. if id in ["A","C","E"] else 2.)
		var depth:=float(z[6])*.5
		var col:=floori((float(z[4])-b.x)/pitch)
		var y:=floori((b.y-float(z[1]))/depth)
		var parity:=y%2
		var road:=float(z[1])+depth*(y+parity)
		var side:=1. if parity==0 else -1.
		var n:=col%(3 if id in ["A","C","E"] else 2)
		var edge:=(4. if id=="A" else 5.)+(2. if (y+parity)%8==0 else .0)
		var face:=road+side*(edge+2.37)
		var back:=road+side*(depth-.51)
		var west:=float(z[4])-(col+1)*pitch+(9.11 if n==(2 if id in ["A","C","E"] else 1) else .43)
		var east:=float(z[4])-col*pitch-(9.11 if n==0 else .43)
		var mid:=Vector2((west+east)*.5,(face+back)*.5)
		var v:float=source.parcels.seed_at(b.x,b.y)
		var parcel_size:=Vector2(east-west,absf(face-back))
		var lane_x:=west+2.67 if b.x>mid.x else east-2.67
		var industrial:=id in ["E","B","F"]
		var paving:=SLATE.lerp(STONE,.22+v*.39) if industrial else TREE.lerp(PAVE,.21+v*.38)
		source.block(source.world(mid.x,mid.y,.199),Vector3(parcel_size.x,.168,parcel_size.y),paving,25,row[2],Basis.IDENTITY,false,v)
		source.block(source.world(lane_x,mid.y,.264),Vector3(4.87,.154,parcel_size.y+.43),PAVE,3,row[2])
		var line_s:=back-side*1.431
		source.block(source.world(mid.x,line_s,.247),Vector3(parcel_size.x,.175,2.87),STONE,3,row[2])
		if parcel_size.x>38. and parcel_size.y>42.:
			var gap:=b.x-b.z*.5-west if b.x<mid.x else east-b.x-b.z*.5
			if gap>10.9:
				var lane:=b.x-b.z*.5-gap*.5 if b.x<mid.x else b.x+b.z*.5+gap*.5
				_park(Vector2(lane,face+side*9.37),gap-.61,16.,v,row[2],true)
		if not industrial and v>.46:
			var tree_x:=east-1.82 if b.x>mid.x else west+1.82
			var foot:Vector3=source.world(tree_x,face+side*3.32,.292)
			source.parcels.tree(source,foot,4.41+v*1.88,v,row[2])
	open_space.clear()

func _wing(lot:Dictionary,brush:RefCounted)->void:
	if lot.station or lot.arcade:return
	var w:float=lot.w
	var d:float=lot.d
	var rect:Rect2=lot.rect
	var side:=1. if float(lot.v)>.483 else -1.
	var sign_global:=side*(1. if is_zero_approx(lot.angle) else -1.)
	var edge:float=rect.end.x-lot.p.x if sign_global>0 else lot.p.x-rect.position.x
	var margin:=edge-w*.5
	var clear:=3.52
	if margin<clear+4.41 or d<12.5:return
	var width:=minf(12.,margin-clear-.24)
	var depth:=minf(d*.72,19.5)
	var v:float=lot.v
	var pos:=Vector3(side*(w+width)*.5,.0,d*(v-.5)*.23)
	var h:=minf(float(lot.h)*.696,3.54+v*3.9)
	var wing:=1 if side<.0 else 2
	var col:Color=lot.col.lerp(SLATE,.28 if lot.id in ["B","E"] else .13)
	# The attached workshop retains a stone base with the exact body
	# footprint even after its upper shell opens.
	brush.item(pos.x,.49,pos.z,width,1.021,depth,col.darkened(.29),20,0,Basis.IDENTITY,0,wing,v)
	brush.item(pos.x,h*.5+.472,pos.z,width,h-.947,depth,col,1,0,Basis.IDENTITY,9,wing,v)
	brush.item(pos.x,h+.128,pos.z,width+.48,.294,depth+.57,SLATE.lerp(COPPER,v),11,0,Basis.IDENTITY,11,wing,v)
	brush.item(pos.x,h+.52,pos.z,1.41,.671,depth*.31,STONE,5,0,Basis.IDENTITY,11,wing,v)
	brush.item(pos.x,1.38,pos.z+depth*.5+.068,width*.63,2.76,.188,COPPER,11,0,Basis.IDENTITY,9,wing,v)
	brush.item(pos.x,2.89,pos.z+depth*.5+.593,width*.89,.21,1.68,IVORY,5,0,Basis.IDENTITY,11,wing,v)
	var foot:Vector3=lot.p+brush.get("basis")*pos
	source.parcels.add_obstacle(foot,width,depth)
	_contact(Vector2(foot.x,-foot.z),width,depth)
	annexes+=1

func _address(lot:Dictionary)->void:
	var origin:Vector3=lot.p
	var p:=Vector2(origin.x,-origin.z)
	var w:float=lot.w
	var d:float=lot.d
	var v:float=lot.v
	var tag:int=lot.tag
	var grade:=Beat.band(tag)
	var axes:=Basis(Vector3.UP,lot.angle)
	var sideways:=absf(axes.x.z)>.5
	_contact(p,d if sideways else w,w if sideways else d,clampf(float(lot.h)*.23+2.32,3.8,11.))
	var brush:RefCounted=source.parcels.structural[lot.key]
	brush.call("begin",origin,float(lot.angle),float(lot.h)-.435,tag)
	_wing(lot,brush)
	if grade<2:return
	var door_distance:=absf(float(lot.front.y)-p.y)
	if lot.station or door_distance<d*.5+1.:door_distance=d*.5+3.11
	door_distance=minf(door_distance,d*.5+31.)
	# Rubble clustered around the two existing contacts, never a new full
	# wall. Broad persistent fragments share the same batch at every LOD.
	for edge in [-1.,1.]:
		var sign_x:=float(edge)
		var wing:=1 if sign_x<0. else 2
		var shoulder:=sign_x*maxf(2.74,w*.277)
		var rich:=grade==3 or wing==1
		var tint:Color=lot.col.lerp(STONE,.61)
		brush.item(shoulder,.332,d*.5+.67,1.108,.82,1.2,tint,9,5,Basis(Vector3.UP,.071),18,wing,v)
		brush.item(shoulder+.061,.522,d*.5+.43,.88,.234,.913,IVORY,9,0,Basis(Vector3.BACK,-.24*sign_x),18,wing,v)
		var base:=maxf(2.501,w*(.253+.082*v))*sign_x
		var line:=door_distance+(1.33 if rich else .0)
		var start:=origin+axes*Vector3(base,0.,d*.5+.72)
		var finish:=origin+axes*Vector3(base,0.,line)
		var mark:=start.lerp(finish,.44)
		var half:=clampf(w*.367,4.27,11.6)
		var long_side:=maxf(7.46,(line-d*.5)*.676+6.53)
		_dab(Vector2(mark.x,-mark.z),long_side if sideways else half,half if sideways else long_side,2,.81 if rich else .47,tag)
		_dab(Vector2(finish.x,-finish.z),7.8,6.6,2,.88 if rich else .51,tag)
		if rich:
			var flank:=origin+axes*Vector3(sign_x*(w*.5+.17),0.,d*(.27-v*.46))
			_dab(Vector2(flank.x,-flank.z),minf(d*.51,13.2) if sideways else 8.4,8.4 if sideways else minf(d*.51,13.2),2,.93,tag)
			_dab(Vector2(p.x,p.y),w*.73,d*.79,2,.72,tag)
		var count:=15 if rich else 6
		for i in count:
			var f:=fposmod(.7139*i+v*.831+wing*.23,1.)
			var b:=fposmod(.3247*i+v*.492,1.)
			var cluster:=.92 if i%3==0 else (.49 if i%3==1 else 1.014)
			var x:=base+(f-.5)*minf(w*.521,9.12)
			var z:=lerpf(d*.5+.707,line,cluster)+(b-.5)*4.67
			x=sign_x*maxf(2.31,absf(x))
			var at:=origin+axes*Vector3(x,.0,z)
			var rim:=.417 if z>=door_distance and z<=door_distance+2.34 else (.269 if z>door_distance+2.34 else .319)
			if lot.station:rim=.239
			var size:=(.36+.77*f if i<5 else .12+.54*f)*(.81 if not rich else 1.)
			var rise:=.062+size*.22
			at.y=source.height(at.x,-at.z)+rim+rise*.39
			var basis:=axes*Basis.from_euler(Vector3((b-.5)*.337,TAU*f,(b-.41)*.32))
			brush.place(at,Vector3(size*1.41,rise,size*.79),tint.lerp(IVORY,b*.57),9,5 if i%3==0 else 0,basis,19,wing,b)
			rubble+=1
		if rich and w>13.:
			var xpost:=sign_x*(w*.5-.69)
			var post_z:=door_distance-.771
			brush.item(xpost,.319,post_z,.23,.62,.23,COPPER,5,0,Basis.IDENTITY,20,wing,v)
			brush.item(xpost,.613,post_z,.254,.103,.261,IVORY,15,0,Basis.IDENTITY,20,wing,v)
	scars+=1

func _reserve(area:Rect2)->void:
	var lo:=Vector2i((area.position-Vector2.ONE*1.6)/64.)
	var hi:=Vector2i((area.end+Vector2.ONE*1.6)/64.)
	for y in range(lo.y,hi.y+1):
		for x in range(lo.x,hi.x+1):
			var key:=Vector2i(x,y)
			if not excluded.has(key):excluded[key]=[]
			excluded[key].append(area)

func _empty(area:Rect2)->bool:
	var lo:=Vector2i(area.position/64.)
	var hi:=Vector2i(area.end/64.)
	for y in range(lo.y,hi.y+1):
		for x in range(lo.x,hi.x+1):
			var key:=Vector2i(x,y)
			for r in excluded.get(key,[]):
				if area.intersects(r):return false
	return true

func _clear_road(p:Vector2,size:Vector2)->bool:
	# Projection on the cross-street normal accounts for the footprint,
	# rather than rejecting a whole square just because a diagonal clips it.
	for road in source.roads.raw:
		var a:Vector2=road[0]
		var b:Vector2=road[1]
		var margin:=float(road[2])*.5+2.55
		if p.x<minf(a.x,b.x)-margin-size.x*.5 or p.x>maxf(a.x,b.x)+margin+size.x*.5:continue
		if p.y<minf(a.y,b.y)-margin-size.y*.5 or p.y>maxf(a.y,b.y)+margin+size.y*.5:continue
		var point:=Geometry2D.get_closest_point_to_segment(p,a,b)
		var d:=p-point
		if d.length()<margin+.5*d.normalized().abs().dot(size):return false
	return true

func _district(p:Vector2)->String:
	if p.y<1920.:return "A"
	if p.y<3120.:return "C" if p.x<3000. else "B"
	if p.y<4800.:return "D" if p.x<4120. else "E"
	return "F"

func _sight(p:Vector2,r:float)->bool:
	if p.y<2360. and absf(p.x-.81356*p.y)<8.+.01356*p.y+r:return true
	if p.y<1164. and absf(p.x-.87629*p.y)<6.+.038*p.y+r:return true
	if p.y<3720. and absf(p.x-.75132*p.y)<6.+.0165*p.y+r:return true
	if p.y<6300. and absf(p.x-.6875*p.y)<6.+.0114*p.y+r:return true
	return false

func _candidate(p:Vector2,w:float,d:float,v:float)->void:
	if p.x<208.+.6*p.y+.5*w+.33*d+8.7 or p.x+w*.5>5431. or p.y>6691.:return
	var area:=Rect2(p-Vector2(w,d)*.5,Vector2(w,d))
	if not _empty(area.grow(1.7)):return
	if not _clear_road(p,area.size):return
	var r:=.5*area.size.length()
	if source._reserved(p,r+3.1):return
	var id:=_district(p)
	var bank:int={"A":4,"B":0,"C":3,"D":2,"E":0,"F":1}[id]
	var protected_view:=_sight(p,r)
	var foot:Vector3=source.world(p.x,p.y,.0)
	var choice:=fposmod(p.x*.317+p.y*.473,1.)
	var clear_of_post:=p.y>=2390. and (p.y>=3740. or absf(p.x-.75132*p.y)>r+11.) and absf(p.x-.6875*p.y)>r+8.
	var low_market:=protected_view and clear_of_post and choice<.51
	if (not protected_view or low_market) and choice<.763 and w>16.9 and d>17.:
		var h:=lerpf(7.84,18.632,v)+(5.4 if id=="D" else .0)
		if low_market:h=6.942+v*.439
		var col:Color=[STONE,OCHRE,IVORY,Color(.31,.237,.194),Color(.195,.238,.242)][int(v*31.)%5]
		var tall:=minf(d-7.89,21.88)
		var side:=minf(w-5.77,29.3)
		source.parcels.record(source,foot,side,tall,h,col,v,bank,id,.0,false,false,true)
		source.block(foot+Vector3.UP*.231,Vector3(w,.229,d),PAVE,25,bank)
		var at:=foot+Vector3(.0,.323,tall*.25+d*.25)
		source.block(at,Vector3(3.92,.166,(d-tall)*.5+.32),IVORY,3,bank)
		additions+=1
	elif protected_view:
		# No roof may intrude into a post sight line. A colonnade is not
		# faked here: use low planting beds, paving, parking and real aprons.
		if choice<.32 or w<16.:
			_park(p,w,d,v,bank,true)
		else:
			source.block(foot+Vector3.UP*.231,Vector3(w,.199,d),TREE.lerp(STONE,.23+v*.47),25,bank)
			source.block(foot+Vector3.UP*.311,Vector3(w,.102,2.77),PAVE,3,bank)
			for j in 3:
				var x:=w*(j-1)*.31
				var s:=d*(.22 if j==1 else -.26)
				var at:=foot+Vector3(x,.692,s)
				source.parcels.shape(source,2,at,Vector3(3.87+v,.93,2.48+v*1.61),TREE,13,bank)
			squares+=1
	else:_park(p,w,d,v,bank,choice>.825)
	_reserve(area)



func _arcade_fronts()->void:
	# The original late-LOD market row, visible from high on the station.
	# Each patio reaches the local street, with the centre walkway kept clear.
	for spec:Vector4 in [Vector4(1858.,2467.,44.,43.),Vector4(1868.,2531.,38.,35.),Vector4(1999.,2466.,38.,45.),
			Vector4(1994.,2183.,21.,38.),Vector4(2048.,2530.,44.,48.),Vector4(2055.,2467.,36.,44.)]:
		var entry:=spec.y-spec.w*.5
		var deep:=9.21 if spec.x!=1858. else 14.19
		var walk:=Vector2(spec.x,entry-deep*.5)
		var size:=Vector2(spec.z+1.41,deep)
		if not _clear_road(walk,size):continue
		source.block(source.world(walk.x,walk.y,.221),Vector3(size.x,.25,size.y+.13),PAVE,3,3)
		source.block(source.world(walk.x,walk.y,.315),Vector3(4.693,.148,size.y+.19),IVORY,3,3)
		for j in 4:
			var x:=spec.x+spec.z*(float(j)-1.5)*.255
			var s:=entry-.731*deep
			var foot:Vector3=source.world(x,s,.344)
			source.parcels.shape(source,1,foot+Vector3.UP*.172,Vector3(2.42,.344,2.38),IVORY,3,3)
			source.parcels.tree(source,foot+Vector3.UP*.251,4.81+.28*j,fposmod(.123*j+.18*spec.x,1.),3,j==1)
			source.parcels.add_obstacle(foot,2.28,2.28)
			_dab(Vector2(x,s),3.38,4.,0,.64)
			var bench:=foot+Vector3(.0,.234,-2.27)
			source.block(bench,Vector3(2.89,.44,.61),OCHRE,11,3)
			source.parcels.add_obstacle(bench,2.89,.61)
			if j==0 or j==3:
				source.block(foot+Vector3(1.81,.247,-.13),Vector3(1.49,.491,1.31),COPPER,13,3)
				_dab(Vector2(x,s),6.,7.,1,.81)
		_reserve(Rect2(walk-size*.5,size))
	# A cafe pavilion, low sheds, a folded zinc roof and table clusters.
	for row:Vector3 in [Vector3(1846.,2429.,.0),Vector3(1886.,2479.,1.),Vector3(1808.,2306.,.0),Vector3(2013.,2414.,1.)]:
		var p:=Vector2(row.x,row.y)
		var dims:=Vector2(12.,6.1) if row.z<.5 else Vector2(6.1,12.)
		if not _clear_road(p,dims):continue
		var rect:=Rect2(p-dims*.5,dims)
		if not _empty(rect):continue
		var at:Vector3=source.world(p.x,p.y,.321)
		var axes:=Basis(Vector3.UP,PI*.5*row.z)
		source.block(at+Vector3.UP*.037,Vector3(12.1,.139,6.17),PAVE,3,3,axes)
		source.block(at+Vector3.UP*1.52-axes.z*.87,Vector3(8.67,3.09,3.42),OCHRE,20,3,axes)
		for j in range(3):
			var bay:=at+axes*Vector3((j-1)*2.831,1.71,.921)
			source.block(bay,Vector3(2.57,2.164,.152),SLATE,10,3,axes)
			source.block(bay+axes*Vector3(.0,1.22,.09),Vector3(2.49,.137,.16),IVORY,4,3,axes)
		for side in [-1.,1.]:
			var wing:Basis=axes*Basis(Vector3.BACK,-.183*side)
			source.block(at+Vector3.UP*3.59+axes.x*2.844*side,Vector3(5.86,.24,6.47),COPPER,22,3,wing)
			source.block(at+axes*Vector3(4.19*side,1.65,2.4),Vector3(.139,3.31,.139),STONE,0,3,axes)
		var foot:=at-axes.z*.87
		source.parcels.add_obstacle(foot,8.67 if row.z<.5 else 3.42,3.42 if row.z<.5 else 8.67)
		_contact(p,dims.x,dims.y)
		_reserve(rect)

func _plaza_edge()->void:
	# Hand-built connections in the irregular blocks nearest the station.
	# Each forecourt meets the real street. Leave the crosswalk landings clear.
	for r in [Vector4(1785.,2301.,76.,24.),Vector4(1823.,2371.,22.,62.),Vector4(1747.,2372.,19.,56.),
			Vector4(1827.,2450.,20.,43.),Vector4(2081.,2371.,44.,59.),Vector4(1994.,2306.,12.,16.),
			Vector4(2048.,2307.,55.,12.),Vector4(1817.,2223.,32.,15.),Vector4(2054.,2225.,42.,12.)]:
		var lot:=Rect2(r.x-r.z*.5,r.y-r.w*.5,r.z,r.w)
		if not _clear_road(lot.get_center(),lot.size):continue
		source.block(source.world(r.x,r.y,.205),Vector3(r.z,.199,r.w),PAVE,3,3)
		_reserve(lot)
	for row in [[1822.55,2386.4,16.,24.,true],[1822.75,2351.2,17.42,24.51,false],
				[1747.,2372.,17.,33.,true],[1780.,2303.,41.,16.,true],[1826.,2453.,17.,31.,false],
				[2072.,2368.,23.,45.,false],[2044.,2307.,40.,12.,true],[1770.,2217.,23.,20.,false]]:
		var p:=Vector2(row[0],row[1])
		var w:float=row[2]
		var d:float=row[3]
		if not _clear_road(p,Vector2(w,d)):continue
		_park(p,w,d,fposmod(.221*p.x+.145*p.y,1.),3,row[4])
		_reserve(Rect2(p-Vector2(w,d)*.5,Vector2(w,d)))
	# Bench arcade, low planters and bike rails, along the small gallery.
	for x in [1768.,1780.,1797.,1809.,2015.,2026.,2040.,2051.]:
		var at:Vector3=source.world(x,2339.66,.35)
		source.block(at+Vector3.UP*.211,Vector3(3.13,.561,1.914),STONE,3,3)
		source.parcels.tree(source,at+Vector3.UP*.431,4.27+1.23*sin(x),fposmod(x*.714,1.),3)
		source.parcels.add_obstacle(at,3.13,1.914)
		source.block(at+Vector3(.0,.081,1.42),Vector3(4.01,.22,.52),SLATE,3,3)
		source.block(at+Vector3(.0,.313,1.42),Vector3(3.83,.21,.576),OCHRE,11,3)
		_dab(Vector2(x,2339.66),3.7,3.4,0,.78)
	# An actual entrance down the side off the main road, parallel to
	# the market, with the entrance to each existing arch in the centre.
	for x in [1788.,2031.]:
		source.block(source.world(x,2339.15,.261),Vector3(49.,.165,11.67),PAVE,3,3)
		source.block(source.world(x,2339.46,.33),Vector3(5.2,.131,11.94),IVORY,3,3)
	for j in 3:
		var x:=1817.14+float(j)*4.29
		source.block(source.world(x,2371.,.254),Vector3(4.29,.201,4.87),STONE,3,3)
	var facades:=[Vector4(1749.,2187.,14.,27.),Vector4(1749.,2264.,14.,39.),Vector4(2083.,2409.,24.,18.),
		Vector4(1906.,2510.,19.,24.),Vector4(2010.,2546.,18.,26.),Vector4(1967.,2503.,19.,24.),
		Vector4(2090.,2533.,17.,32.),Vector4(2027.,2422.,24.,18.),Vector4(1840.,2483.,9.,14.)]
	for f in facades:
		var p:=Vector2(f.x,f.y)
		var area:=Rect2(p-Vector2(f.z,f.w)*.5,Vector2(f.z,f.w))
		if f.z<11. or not _empty(area.grow(1.37)) or not _clear_road(p,area.size):continue
		if _sight(p,area.size.length()*.5):continue
		var variation:=fposmod(f.x*.19+f.y*.22,1.)
		var at:Vector3=source.world(f.x,f.y)
		source.parcels.record(source,at,f.z,f.w,8.+variation*7.,OCHRE.lerp(IVORY,variation),variation,3,"C",0.,false,false,true)
		_reserve(area.grow(2.4))
		additions+=1

func _pockets()->void:
	# On formerly bare seams reserve a second band of small sites. The
	# pedestrian crossing and protected sightline centres stay unobstructed.
	for j in range(0,98):
		var s:=2050.+j*23.37
		var x0:=208.+s*.6
		for i in 12:
			var p:=Vector2(x0+22.4+i*21.44,s+cos(i*.9)*3.95)
			var ext:=Vector2(13.71,14.31)
			if not _empty(Rect2(p-ext*.5,ext).grow(1.12)):continue
			if not _clear_road(p,ext):continue
			var rect:=Rect2(p-ext*.5,ext)
			if source._reserved(p,13.):continue
			var v:=fposmod(i*.71627+j*.3619,1.)
			var at:Vector3=source.world(p.x,p.y,.247)
			if _sight(p,12.):
				source.block(at,Vector3(13.71,.159,14.31),TREE.lerp(PAVE,v*.64),25,3)
				source.block(at+Vector3.UP*.076,Vector3(2.52,.092,14.31),IVORY,3,3)
				for k in [-1.,1.]:
					var loc:=at+Vector3(3.716*k,.571,k*2.771)
					source.parcels.shape(source,2,loc,Vector3(2.81,.94,5.63),TREE,13,3)
				squares+=1
			elif v<.55:
				_park(p,ext.x,ext.y,v,3,false)
			else:
				var base:=at-Vector3.UP*.247
				source.parcels.record(source,base,10.93,11.85,7.497+3.49*v,IVORY.lerp(OCHRE,v),v,3,_district(p),0.,false,false,true)
				additions+=1
			_reserve(rect)

func _seams()->void:
	# Preserve the old ID/seed sequence: add new addresses only after the
	# original 3106. Reserve extents in plan coordinates, incl. shop rows.
	for rec in source.parcels.lots:
		var box:Rect2=rec.rect
		if rec.arcade:box=Rect2(rec.p.x-rec.d*.5-2.,-rec.p.z-rec.w*.5-2.,rec.d+4.,rec.w+4.)
		_reserve(box)
	for list in [open_space,source.greensward]:
		for row in list:
			var p:Vector4=row[0]
			_reserve(Rect2(p.x-p.z*.5-4.,p.y-p.w*.5-4.,p.z+8.,p.w+8.))
	for r in source.parcels.solids:_reserve(r.grow(.417))
	_reserve(Rect2(1848.,2329.,114.,69.))
	_reserve(Rect2(1860.,2172.,122.,143.))
	_reserve(Rect2(1870.,2294.,101.,36.))
	_reserve(Rect2(2063.,2150.,42.,168.))
	_reserve(Rect2(2063.,2433.,52.,39.))
	# Both sides of the old market and the long, previously vacant wedge
	# across the rail line. Alternative footprints ensure an irregular rhythm.
	_plaza_edge()
	_arcade_fronts()
	for j in range(0,83):
		var s:=1984.+float(j)*29.3
		var left:=208.+s*.6
		var extent:=941. if s<3180. else 487.
		for i in range(0,ceili(extent/29.)):
			var v:=stream.randf()
			var x:=left+23.4+i*29.+sin(j*.917)*5.82
			var p:=Vector2(x,s+v*6.37)
			_candidate(p,19.1+v*6.81,20.87+stream.randf()*6.41,v)
	for j in range(0,63):
		var s:=1202.+float(j)*87.631
		for i in 6:
			var p:=Vector2(208.+s*.6+float(i)*56.86+27.,s+stream.randf()*42.)
			_candidate(p,15.2,17.1,stream.randf())
	_pockets()
	excluded.clear()

func _fringe()->void:
	# Low islands of salt scrub outside the playable edge. Three low-poly
	# ellipsoids share a batch and approach the road only in small groups.
	for i in 276:
		var s:=stream.randf_range(840.,7120.)
		var x:=208.+s*.6-stream.randf_range(49.,1250.)
		if x<17.:continue
		var n:=stream.randi_range(5,16)
		var tone:=TREE.lerp(Color(.266,.216,.139),stream.randf()*.65)
		for j in n:
			var point:=Vector2(x+stream.randf_range(-32.,32.),s+stream.randf_range(-65.,65.))
			if point.x>208.+point.y*.6-19. or _sight(point,7.):continue
			var v:=stream.randf()
			var r:=4.37+v*8.83
			var at:Vector3=source.world(point.x,point.y,.258+r*.19)
			source.parcels.shape(source,2,at,Vector3(r,.59*r,r*.83),tone.lerp(TREE,v),13,0,Basis(Vector3.UP,v*TAU))
			_dab(point,r*.74,r*.61,0,.62)
			edge_woods+=1

func _square()->void:
	# The last light and the market sit on paved islands, not loose squares
	# at a different height. The junction itself is left clear.
	var tile=source.roads._tile(Vector2(1904.,2308.))
	var stone:=Color(2./32.,0.,0.)
	var a:Vector3=source.world(1857.51,2314.12,.409)
	var b:Vector3=source.world(1907.8,2304.89,.409)
	var c:Vector3=source.world(1916.4,2304.35,.409)
	var d:Vector3=source.world(1977.41,2314.13,.409)
	tile.polygon(a,b,c,d,stone)
	for ix in 7:
		var x:=1872.+ix*8.+(33. if ix>3 else 0.)
		source.block(source.world(x,2312.43,.527),Vector3(6.78,.29,1.05),PAVE,3,3)
		source.block(source.world(x,2312.43,.774),Vector3(6.36,.42,.716),TREE,13,3)
		source.parcels.add_obstacle(source.world(x,2312.43),6.78,1.05)
	for m in [Vector4(1872.,2368.,30.,47.),Vector4(1920.,2359.,67.,51.),Vector4(1907.,2397.,84.,19.)]:
		source.block(source.world(m.x,m.y,.239),Vector3(m.z,.218,m.w),PAVE,3,3)
	# Hand-built row behind the civic arcade and an active forecourt.
	for j in 5:
		var x:=1872.+j*13.1
		var at:Vector3=source.world(x,2397.2,.368)
		source.parcels.tree(source,at,4.27+(j%3)*1.13,.17*j,3)
		source.block(at+Vector3(2.17,.239,-.3),Vector3(2.82,.48,.72),OCHRE,11,3)
		source.parcels.add_obstacle(at+Vector3(2.17,.239,-.3),2.82,.72)
	for i in 2:
		var brush:=Actor.new()
		var base:Vector3=source.world(1872.,2368.)
		var key:=Vector2i(floori(1872./352.),floori(2368./352.))
		if source.parcels.structural.has(key):brush=source.parcels.structural[key]
		else:source.parcels.structural[key]=brush
		brush.begin(base,0.,8.18,203)
		for j in 98:
			var x:=(-1. if i==0 else 1.)*(11.91+stream.randf()*8.61)
			var z:=stream.randf_range(-21.34,26.8)
			var h:=stream.randf()
			var r:=.41+h*1.83
			var rot:=Basis.from_euler(Vector3(h*.36,h*TAU,.131*h))
			var tint:=COPPER if j%3==0 else IVORY.lerp(OCHRE,h)
			brush.item(x,-.027+r*.076,z,r,.118+r*.17,r*.693,tint,9,5 if j%2==1 else 0,rot,19,i+1,h)
			# Broken tile and dirty grout collect on both sides of each main
			# rib. Vary their size, never scale the market roof into a pile.
			for k in 6:
				var spread:=stream.randf_range(.27,2.51)
				var grain:=stream.randf_range(.061,.381)
				var where:=base+Vector3(x+spread*cos(k*2.11+h),.0,z+spread*sin(k*2.11+h))
				where.y=source.height(where.x,-where.z)+.344+grain*.19
				brush.place(where,Vector3(grain*1.41,.03+grain*.39,grain*.72),STONE.lerp(tint,h),9,5,rot,19,i+1,h)
				rubble+=1
			if j%8==1:
				brush.item(x,.043,z,2.17+h*1.21,.097,.248,COPPER,5,0,Basis.from_euler(Vector3(.041,h*5.77,.061)),19,i+1,h)

func dress(plan)->void:
	source=plan
	stream.seed=0x5a17ca11
	var start:=Time.get_ticks_usec()
	pixels.resize(WIDTH*HEIGHT*4)
	_bed()
	_seams()
	_square()
	_reclaim()
	_street_lights()
	for lot in source.parcels.lots:
		if int(lot.index)%126==0 and source.milestone(9):return
		_address(lot)
	_fringe()
	frame=Image.create_from_data(WIDTH,HEIGHT,false,Image.FORMAT_RGBA8,pixels)
	frame.generate_mipmaps()
	pixels=PackedByteArray()
	print("V3 ATLAS houses=",source.parcels.lots.size()," additional=",additions," annexes=",annexes," parks=",squares,
		" cars=",vehicles," lights=",lamps," footprints=",scars," street_debris=",rubble," scrub=",edge_woods," ms=",(Time.get_ticks_usec()-start)*.001)
	source=null

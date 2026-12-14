extends RefCounted
## Plan-space pedestrian volumes. X is east, S=-Z. No movement through a
## closed room, even while the high-detail visual representation is pending.
const Survey:=preload("res://scripts/tools/street_inspect.gd")
const Beat:=preload("res://scripts/city_v3/salt_cadence.gd")
const Lots:=preload("res://scripts/city_v3/salt_parcels.gd")
const RADIUS:=.271
const ROUTES:=["A","C","B","D","E","F","S"]
const TITLES:=["Сады","Торговые ряды","Северное депо","Башни","Ткацкая слобода","Причалы","Соляной вокзал"]
const EN:=["Gardens","Market","North depot","Towers","Weavers","Quays","Salt station"]
var town:Node
var plan:RefCounted
var solids:Dictionary={}
var routes:Array=[]
var position:=Vector2.ZERO
var yaw:=0.
var pitch:=.024
var where:=0
var travelled:=0.
var hits:=0
var walks:=0
var walls:Array=[]
var artifacts:Array=[]
var eye_level:=1.649
var old_key:=Vector2i(-200,-200)
var old_patches:=-1
var old_removals:=-1
var old_pose:=-1
var contacts:Array=[]
var blocked_portals:Array=[]
var escapes:=0

func _fixed(rect:Rect2)->void:
	var lo:=Vector2i(floori((rect.position.x-1.)/48.),floori((rect.position.y-1.)/48.))
	var hi:=Vector2i(floori((rect.end.x+1.)/48.),floori((rect.end.y+1.)/48.))
	for x in range(lo.x,hi.x+1):
		for z in range(lo.y,hi.y+1):
			var k:=Vector2i(x,z)
			if not solids.has(k):solids[k]=[]
			solids[k].append(rect.grow(RADIUS))

func start(host:Node)->void:
	town=host
	plan=host.plan
	for obj in plan.get("parcels").solids:_fixed(obj)
	for x in [1888.,1932.]:_fixed(Rect2(x,2336.,20.,47.6))
	_fixed(Rect2(1857.,2346.,29.,43.))
	_fixed(Rect2(1903.74,2307.74,.52,.52))
	for x in [1906.,1934.]:
		for i in 5:_fixed(Rect2(x-.17,2165.83+i*28.,.34,.34))
	for x in [1905.,1935.]:
		for i in 5:_fixed(Rect2(x-.64,2175.17+i*27.3,1.28,3.67))
	_fixed(Rect2(1934.35,2226.91,.37,8.18))
	for id in ROUTES:
		var recipe:=Survey.route(plan,id) if id!="S" else {"id":"S","anchor":Vector2(1920.,2360.),"spawn":Vector2(1919.4,2200.)}
		if id!="S":recipe.spawn=Vector2(recipe.anchor.x,recipe.corner.y+recipe.lane.y*.5+1.23)
		routes.append(recipe)
	# Body and solid props are indexed just once, including places out of view.
	for r in plan.get("parcels").lots:
		var basis:=Basis(Vector3.UP,r.angle)
		var rot:=basis.x.abs()
		var width:float=r.w
		var deep:float=r.d
		var mouth:=(1.92 if width>16. else 1.623)-.34
		var span:=width*.5-mouth
		for e in [-1.,1.]:
			var center:Vector3=r.p+basis.x*e*(mouth+span*.5)
			var extent:=Vector2(rot.x*span+rot.z*deep,rot.z*span+rot.x*deep)
			_fixed(Rect2(Vector2(center.x,-center.z)-extent*.5,extent))

func select(index:int)->void:
	where=posmod(index,ROUTES.size())
	var r:Dictionary=routes[where]
	position=r.spawn
	yaw=.0
	pitch=.033
	old_key=Vector2i(-200,-200)
	_refresh()

func _refresh()->void:
	var k:=Vector2i(floori(position.x/48.),floori(position.y/48.))
	var blocks=town.blocks
	var state:=floori(clampf(float(town._cur)-803.,.0,321.)*6.)
	if k==old_key and old_patches==blocks.patches and old_removals==blocks.restores and state==old_pose:return
	walls=solids.get(k,[])
	old_key=k
	old_pose=state
	old_patches=blocks.patches
	old_removals=blocks.restores
	artifacts.clear()
	blocked_portals.clear()
	for i in blocks.handles:
		var kit=blocks.daily[i]
		var lot:Dictionary=plan.get("parcels").lots[i]
		if Vector2(lot.p.x,-lot.p.z).distance_squared_to(position)>119.*119.:continue
		for r in kit.bounds:artifacts.append(r.grow(RADIUS))
		if int(lot.tag)>=128 and float(town._cur)/60.>Beat.start(lot.tag)+.41:
			# Unbroken and mild openings stay clear. Only a visible low
			# lintel closes the front. There is no block at the rear.
			var yaw_axis:=Basis(Vector3.UP,lot.angle)
			if Beat.blocked(lot.tag,float(town._cur)/60.):
				var center:Vector3=lot.p+yaw_axis.z*(float(lot.d)*.5+.43)
				var footprint:=yaw_axis.x.abs()*4.17+yaw_axis.z.abs()*2.38
				var region:=Vector2(footprint.x,footprint.z)
				blocked_portals.append(Rect2(Vector2(center.x,-center.z)-region*.5,region))
			for e in [-1.,1.]:
				var p:Vector3=lot.p+yaw_axis*Vector3(e*maxf(2.74,lot.w*.277),0.,lot.d*.5+.67)
				var dims:=Vector2(1.11,1.21)
				artifacts.append(Rect2(Vector2(p.x,-p.z)-dims*.5,dims).grow(RADIUS))

	# Resolve just the occupied threshold, never an entire building. An
	# occupant elsewhere in the through-passage keeps the exact position.
	for portal:Rect2 in blocked_portals:
		if not portal.has_point(position):continue
		var point:=portal.get_center()
		var axis:=Vector2.DOWN if portal.size.x>portal.size.y else Vector2.RIGHT
		var edge:=portal.size.dot(axis)*.5+.125
		var direction:=1. if axis.dot(position-point)>.0 else -1.
		var along:=axis.dot(position-point)
		var candidates:=[position+axis*(direction*edge-along),position+axis*(-direction*edge-along),
			point+axis*direction*edge,point-axis*direction*edge]
		for target:Vector2 in candidates:
			if _open(target):
				position=target
				escapes+=1
				break

func _open(p:Vector2)->bool:
	if p.x<208.+.6*p.y or p.x>5440. or p.y<716. or p.y>6722.:return false
	# No re-entry from either side. If the threshold closes around an
	# existing occupant, permit the step out. The rear remains unobstructed.
	for portal in blocked_portals:
		if portal.has_point(p):return false
	for r in walls:
		if r.has_point(p):return false
	for r in artifacts:
		if r.has_point(p):return false
	return true

func allowed(p:Vector2)->bool:
	_refresh()
	return _open(p)

func move(delta:Vector2)->float:
	var amount:=delta.length()
	if amount<=.00001:return .0
	var n:=ceili(amount/.16)
	var step:=delta/float(n)
	var begin:=position
	for i in n:
		_refresh()
		var x:=Vector2(position.x+step.x,position.y)
		if _open(x):position=x
		elif absf(step.x)>.0001:hits+=1
		var z:=Vector2(position.x,position.y+step.y)
		if _open(z):position=z
		elif absf(step.y)>.0001:hits+=1
	var length:=begin.distance_to(position)
	travelled+=length
	walks+=1
	return length

func view()->Transform3D:
	_refresh()
	var p:=Vector3(position.x,TerrainMath.height(position.x,-position.y)+.432+eye_level,-position.y)
	var axis:=Vector3(sin(yaw)*cos(pitch),sin(pitch),-cos(yaw)*cos(pitch))
	return Transform3D(Basis.IDENTITY,p).looking_at(p+axis,Vector3.UP)

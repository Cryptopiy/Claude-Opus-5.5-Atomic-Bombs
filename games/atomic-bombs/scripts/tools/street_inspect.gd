extends RefCounted
## Matched pedestrian surveys. The sampler moves PlayerCamera, never swaps a picture.
## The two chosen rows in each district must contain a real generated address.
const Layout:=preload("res://scripts/city_v3/salt_layout.gd")
const Lens:=preload("res://scripts/city_v3/salt_lens.gd")
const TARGETS:={"A":Vector2(2240,1130),"B":Vector2(4560,1650),"C":Vector2(2595,2620),
	"D":Vector2(3440,3710),"E":Vector2(4930,3940),"F":Vector2(4800,5860)}
var town:Node
var main:Node
var cam:PlayerCamera
var tree:SceneTree
var root:String
var log:FileAccess
var day:=false
var frames:=0
var suffix:=""

static func route(plan:RefCounted,id:String)->Dictionary:
	var offset:=0
	var zone:Array=[]
	for z in Layout.ZONES:
		if z[0]==id:
			zone=z
			break
		offset+=int(plan.get("counts").get(z[0],0))
	if zone.is_empty():return {}
	var step_x:=float(zone[5])
	var step_s:=float(zone[6])
	var width:=8. if id=="A" else 10.
	var gridx:=float(zone[4])
	var grids:=float(zone[1])
	var cellx:=step_x/(3. if id in ["A","C","E"] else 2.)
	var cells:=step_s*.5
	var best:=INF
	var found:=Vector2.ZERO
	var p:=Vector2.ZERO
	var wx:=0.
	var wz:=0.
	var addr:PackedVector3Array=plan.get("addresses")
	for i in range(offset,offset+int(plan.get("counts").get(id,0))):
		var pos:=Vector2(addr[i].x,addr[i].z)
		var a:=floori((gridx-pos.x)/step_x)
		var b:=floori((pos.y-grids)/step_s)
		var corner:=Vector2(gridx-a*step_x,grids+b*step_s)
		if a<1 or b<1:continue
		if absf(pos.x-(corner.x-cellx*.5))>cellx*.13 or absf(pos.y-(corner.y+cells*.5))>cells*.13:continue
		if corner.x-1.6*cellx<208.+.6*(corner.y+step_s):continue
		if absf(corner.y-2324.)<150. or absf(corner.y-5500.)<150.:continue
		var metric:=pos.distance_squared_to(TARGETS[id])
		if metric<best:
			found=pos
			p=corner
			wx=width+(3. if a%4==0 else .0)
			wz=width+(4. if b%4==0 else .0)
			best=metric
	if not is_finite(best):return {}
	var x:=p.x
	var s:=p.y
	var ax:=x-cellx
	var az:=s+cells
	var cx:=wx*.5+1.23
	var cs:=wz*.5+1.27
	var near_s:=s+cs
	var way:=[Vector2(x+cx,s-18.),Vector2(x+cx,s-cs),Vector2(x+cx,s+cs),Vector2(x,near_s),
		Vector2(x-cx,near_s),Vector2(found.x+2.1,near_s),Vector2(ax,near_s),
		Vector2(ax,found.y-1.),Vector2(ax,az),Vector2(found.x,az)]
	var aims:=[Vector2(x+1.6,s+19.),Vector2(x+cx,s+12.),Vector2(found.x,s+cs),Vector2(found.x,found.y),
		found,found,Vector2(ax,az),found,found,found]
	return {"id":id,"anchor":found,"corner":p,"lane":Vector2(wx,wz),"step":Vector2(cellx,cells),"path":way,"aims":aims}

func _place(feet:Vector2,aim:Vector2,level:float=2.41)->void:
	var eye:=Vector3(feet.x,TerrainMath.height(feet.x,-feet.y)+1.998,-feet.y)
	var at:=Vector3(aim.x,TerrainMath.height(aim.x,-aim.y)+level,-aim.y)
	Lens.apply(cam,{"xf":Transform3D(Basis.IDENTITY,eye).looking_at(at,Vector3.UP),"fov":79.,"post":false})

func _pin(frame:int)->void:
	town.call("seek",frame,true)
	if Args.has("walk_hide_prop"):town.get("hero").get("eclipse").visible=false
	if day:
		town.get("paint").set_shader_parameter("stage",0.)
		town.get("roads_material").set_shader_parameter("stage",0.)
		town.get("blocks").call("seek",frame/60.,false,0.)
	if main.range_objs and "ambient_time" in main.range_objs:main.range_objs.ambient_time=frame/60.

func _shot(key:String,frame:int)->bool:
	await town.call("settle",cam.global_position)
	if VolumeFX.current:VolumeFX.current.request_reset()
	for j in 7:await tree.process_frame
	await RenderingServer.frame_post_draw
	var image:=main.get_viewport().get_texture().get_image()
	var file:=key+"_%04d"%frame+suffix+".png"
	if image.save_png(root.path_join(file))!=OK:return false
	var eye:=cam.global_position
	var axis:Vector3=-cam.global_basis.z
	var rec:={"file":file,"frame":frame,"size":[image.get_width(),image.get_height()],"day":day,
		"eye":[eye.x,eye.y,eye.z],"axis":[axis.x,axis.y,axis.z],"fov":cam.fov,"report":town.call("report")}
	log.store_line(JSON.stringify(rec,"",true,true))
	log.flush()
	frames+=1
	return true

func _walk(r:Dictionary,frame:int,reverse:bool=false)->bool:
	_pin(frame)
	var path:Array=r.path
	var aims:Array=r.aims
	var steps:=clampi(Args.get_int("walk_steps",6),0,100)
	for j in path.size():
		var i:=path.size()-j-1 if reverse else j
		if j>0 and steps>0:
			var prev:=i+1 if reverse else i-1
			var p0:Vector2=path[prev]
			var p1:Vector2=path[i]
			var a0:Vector2=aims[prev]
			var a1:Vector2=aims[i]
			for k in range(1,steps):
				var u:=float(k)/float(steps)
				_place(p0.lerp(p1,u),a0.lerp(a1,u))
				await tree.process_frame
		_place(path[i],aims[i],2.20 if i in [3,5,7,9] else 2.71)
		if not await _shot(String(r.id)+"_%02d"%i,frame):return false
	print("WALK ",r.id," frame=",frame," corner=",r.corner," parcel=",r.anchor," lane=",r.lane," day=",day)
	return true

func inspect(host:Node,out:String)->bool:
	main=host
	town=host.salt_city
	cam=host.cam
	tree=host.get_tree()
	if not town or not town.get("built"):return false
	root=out
	day=Args.has("v3_day")
	cam.set_process(false)
	log=FileAccess.open(root.path_join("walk.ndjson"),FileAccess.WRITE)
	if log==null:return false
	var map_file:=FileAccess.open(root.path_join("routes.json"),FileAccess.WRITE)
	if map_file==null:return false
	var specs:Array=[]
	for name in Args.get_str("v3_walk","A,C,B").split(",",false):
		var r:=route(town.get("plan"),name)
		if r.is_empty():
			push_error("No walkable probe parcel for "+name)
			return false
		specs.append(r)
	map_file.store_string(JSON.stringify(specs,"  ",true,true))
	map_file.close()
	if Args.has("walk_station_only"):specs.clear()
	for r in specs:
		var seen:Dictionary={}
		for f in Args.get_str("walk_times","540,1200").split(",",false):
			suffix="" if not seen.has(f) else "_return"+str(seen[f])
			seen[f]=int(seen.get(f,0))+1
			if not await _walk(r,int(f)):return false
			if Args.has("walk_roundtrip"):
				suffix+="_reverse"
				if not await _walk(r,int(f),true):return false
		suffix=""
	if not Args.has("walk_skip_station"):
		var show:=Args.get_str("walk_station_times","960")
		var seen_station:Dictionary={}
		for stamp in show.split(",",false):
			var aperture:=int(stamp)
			suffix="" if not seen_station.has(stamp) else "_return"+str(seen_station[stamp])
			seen_station[stamp]=int(seen_station.get(stamp,0))+1
			_pin(aperture)
			for i in [2,4,7]:
				# Freeze every lens at the recorded 72-cinema composition, move only world time.
				Lens.apply(cam,Lens.pose(i,16.))
				if not await _shot(["","","street","","roof","","","overhead"][i],aperture):return false
		suffix=""
		if Args.has("walk_plan"):
			_pin(540)
			var pos:=Lens.at(1910,2326,159)
			Lens.apply(cam,{"xf":Transform3D(Basis.IDENTITY,pos).looking_at(pos-Vector3.UP,Vector3.FORWARD),"fov":55.,"post":false})
			if not await _shot("junction",540):return false
		if Args.has("walk_triptych_only"):
			log.close()
			print("V3 TRIPTYCH READY frames=",frames," day=",day)
			town.call("seek",0,false)
			cam.set_process(true)
			return frames>0
		for f in [540,1200]:
			_pin(f)
			_place(Vector2(1935.3,2226.),Vector2(1940,2228.),1.79)
			if not await _shot("shop",f):return false
			_place(Vector2(1918.,2245.),Vector2(1925.,2253.),2.55)
			if not await _shot("tram",f):return false
			_place(Vector2(1892.,2305.),Vector2(1904.,2308.),2.24)
			if not await _shot("square",f):return false
	log.close()
	print("V3 WALK READY frames=",frames," day=",day," layout=",town.get("plan").get("layout_hash"))
	town.call("seek",0,false)
	cam.set_process(true)
	return frames>0

extends Node3D
## Versioned city on the existing terrain. A worker computes a reproducible street
## graph; only the main thread uploads bounded MultiMesh cells.
const Layout:=preload("res://scripts/city_v3/salt_layout.gd")
const Surface:=preload("res://shaders/salt_surface.gdshader")
const Lens:=preload("res://scripts/city_v3/salt_lens.gd")
var host:Node
var plan=Layout.new()
var paint:=ShaderMaterial.new()
var roads_material:=ShaderMaterial.new()
const Foley:=preload("res://scripts/city_v3/salt_foley.gd")
var foley=Foley.new()
var walker:Node
const Blocks:=preload("res://scripts/city_v3/salt_blocks.gd")
var blocks=Blocks.new()
var road_keys:Array=[]
var road_index:=0
var cube:=BoxMesh.new()
var built:=false
var job:=-1
var main_keys:Array=[]
var active:Dictionary={}
var queue:Array=[]
var last_eye:=Vector3.INF
var fixed_tiles:=false
var hero:Node3D
var director:Node
var retained:=0
var peak_upload_ms:=0.
var _cur:=-1.
var _timed:=false
var _cinema:=false
var _cursor:=0
var _upload_total:=0.
var _batch_count:=0
var _cold_cast:=0.
var _hero_cells:Dictionary={}
var _hot_peak:=0.
var _request_peak:=0.
const StageClock:=preload("res://scripts/city_v3/salt_readiness.gd")
const Loading:=preload("res://scripts/city_v3/salt_loading.gd")
var world_clock:=StageClock.new()
var visit_clock:=StageClock.new()
var strip:CanvasLayer
var failed:=false
var failure_reason:=""
var visit_pending:=false
var last_stage:=-1
var first_world_ms:=0
var visit_high:=0
var visits:=0

func _fail(reason:String)->void:
	if failed:return
	failed=true
	failure_reason=reason
	plan.stop_work()
	push_error("Salt Light: "+reason)
	if Args.has("entry_test") or Args.has("shots") or DisplayServer.get_name()=="headless":
		get_tree().quit(1)
		return
	if is_instance_valid(strip):
		strip.call("fail",reason)
	else:get_tree().quit(1)

func _heartbeat()->void:
	var now:=Time.get_ticks_msec()
	var stage:int=11
	var token:int=1000000+_cursor+road_index+blocks.cold_n
	var total:int=main_keys.size()+road_keys.size()+blocks.cold.size()
	if job>=0:
		var state:Vector2i=plan.status_sample()
		stage=state.x
		token=state.y
		total=0
	var problem:=world_clock.inspect(now,token)
	if not problem.is_empty():
		_fail("Строительство города остановилось / map: "+problem+" ("+str(stage)+")")
		return
	if stage!=last_stage:
		last_stage=stage
		print("V3 LOADING phase=",stage," elapsed_ms=",world_clock.age(now)," progress=",token)
	if is_instance_valid(strip) and world_clock.age(now)>620:
		strip.call("status",stage,world_clock.age(now),_cursor+road_index+blocks.cold_n,total)

func _quiet_frame()->bool:
	if failed:return true
	if Args.has("shots") or Game.is_test_rig:return true
	if is_instance_valid(director) and director.recording:return true
	if is_instance_valid(walker) and walker.clean:return true
	return false

func _view_check()->void:
	# User street changes and freely selected Cinema views use a fresh,
	# bounded wait. Continuous walking is still streamed, never frozen.
	if failed:return
	var need:bool=is_instance_valid(director) and director.pending_view and not director.recording
	need=need or (is_instance_valid(walker) and walker.opened and walker.boot_counter<4 and not walker.menu.visible)
	var now:=Time.get_ticks_msec()
	if need and (not queue.is_empty() or blocks.waiting()):
		if not visit_pending:
			visit_clock.begin(now,false)
			visit_pending=true
		var issue:=visit_clock.inspect(now,blocks.patches+blocks.restores+active.size())
		if issue!="":
			_fail("Не удалось открыть улицу / street: "+issue)
			return
		if is_instance_valid(strip) and not _quiet_frame() and visit_clock.age(now)>840:
			strip.call("status",12,visit_clock.age(now),blocks.handles.size(),blocks.target.size())
		return
	if visit_pending:
		visits+=1
		visit_high=maxi(visit_high,visit_clock.age(now))
		if visit_clock.age(now)>480:print("V3 LOAD STREET elapsed_ms=",visit_clock.age(now)," loaded=",blocks.handles.size()," target=",blocks.target.size())
		visit_pending=false
	if is_instance_valid(strip) and strip.visible:strip.hide()


static func enabled()->bool:
	return Args.get_str("range","v2")!="v1" and not Args.has("norange") and not Args.has("v2_base") and not Args.has("v3_probe") and not Args.has("no_city")

func start(m:Node)->void:
	host=m
	world_clock.begin(Time.get_ticks_msec(),true)
	if DisplayServer.get_name()!="headless" and not Args.has("shots"):
		strip=Loading.new()
		strip.name="SaltLoading"
		add_child(strip)
	cube.size=Vector3.ONE
	paint.shader=Surface
	roads_material.shader=preload("res://shaders/salt_streets.gdshader")
	if DisplayServer.get_name()!="headless":
		paint.set_shader_parameter("asphalt",load("res://assets/forecourt/asphalt_04_diffuse_2k.jpg"))
		paint.set_shader_parameter("mineral",load("res://assets/forecourt/dry_ground_rocks_diffuse_2k.jpg"))
		for uniform in ["asphalt","mineral"]:roads_material.set_shader_parameter(uniform,paint.get_shader_parameter(uniform))
	blocks.name="SaltAddresses"
	add_child(blocks)
	blocks.create(self)
	foley.name="StreetFoley"
	add_child(foley)
	foley.start(plan)
	job=WorkerThreadPool.add_task(plan.build,false,"Salt Light: blocks and street graph")
	if job<0:_fail("Не удалось запустить карту / worker could not start")

func _piece(key:Vector2i,buf:PackedFloat32Array,fine:bool)->MultiMeshInstance3D:
	var mesh:=MultiMesh.new()
	mesh.transform_format=MultiMesh.TRANSFORM_3D
	mesh.use_colors=true
	mesh.use_custom_data=true
	mesh.mesh=cube
	mesh.instance_count=buf.size()/20
	mesh.buffer=buf
	var a:=MultiMeshInstance3D.new()
	a.name=("Close_" if fine else "Skyline_")+str(key.x)+"_"+str(key.y)
	a.multimesh=mesh
	a.material_override=paint
	a.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	a.gi_mode=GeometryInstance3D.GI_MODE_DISABLED
	var span:=160. if fine else 640.
	a.custom_aabb=AABB(Vector3(key.x*span-72.,-68.,-(key.y+1)*span-72.),Vector3(span+144.,213.,span+144.))
	add_child(a)
	return a

func _process(_delta:float)->void:
	if failed:return
	if not built:
		_heartbeat()
		if failed:return
	if job>=0:
		if not WorkerThreadPool.is_task_completed(job):return
		WorkerThreadPool.wait_for_task_completion(job)
		job=-1
		if plan.status_sample().x!=11 or plan.clock_ms<=0.:
			_fail("Неполная карта / worker stopped before publishing")
			return
		main_keys=plan.main_cells.keys()
		road_keys=plan.roads.cells.keys()
		var baked:Image=plan.neighbourhood.frame
		if baked and DisplayServer.get_name()!="headless":
			var atlas:=ImageTexture.create_from_image(baked)
			for mat:ShaderMaterial in [paint,roads_material,blocks.skin,blocks.leaves]:
				mat.set_shader_parameter("urban",atlas)
		plan.neighbourhood.frame=null
		blocks.prepare()
		if main_keys.is_empty():
			_fail("Город пуст / street worker yielded no cells")
			return
	var t0:=Time.get_ticks_usec()
	if not built:
		while _cursor<main_keys.size():
			var key:Vector2i=main_keys[_cursor]
			_piece(key,plan.main_cells[key],false)
			_cursor+=1
			if Time.get_ticks_usec()-t0>=870:break
		while _cursor==main_keys.size() and road_index<road_keys.size() and Time.get_ticks_usec()-t0<870:
			var rk:Vector2i=road_keys[road_index]
			var deck:=ArrayMesh.new()
			deck.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,plan.roads.cells[rk].mesh())
			var street:=MeshInstance3D.new()
			street.name="Road_"+str(rk.x)+"_"+str(rk.y)
			street.mesh=deck
			street.material_override=roads_material
			street.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			street.gi_mode=GeometryInstance3D.GI_MODE_DISABLED
			add_child(street)
			plan.roads.cells.erase(rk)
			road_index+=1
		if _cursor==main_keys.size() and road_index==road_keys.size() and not blocks.ready_base:blocks.upload(t0)
		_time_upload(t0)
		if _cursor==main_keys.size() and road_index==road_keys.size() and blocks.ready_base:
			plan.main_cells.clear()
			first_world_ms=world_clock.age(Time.get_ticks_msec())
			built=true
			if is_instance_valid(strip):strip.hide()
			print("V3 LOAD BASE ready_ms=",first_world_ms," worker_ms=",plan.clock_ms," phase=11")
			print("V3 CITY districts=",plan.counts," lots=",plan.addresses.size()," hash=",plan.layout_hash,
				" roads=",plan.segments," link_m=",roundi(plan.length_m)," parts=",plan.total_parts,
				" fine=",plan.fine_parts," cells=",_cursor,"/",plan.detail_cells.size()," worker_ms=",plan.clock_ms)
			var cast_at:=Time.get_ticks_usec()
			for k:Vector2i in plan.detail_cells:
				if ((Vector2(k)+Vector2(.5,.5))*160.).distance_squared_to(Vector2(1920,2360))<325.*325.:_hero_cells[k]=true
			_spawn_hero()
			seek(0,false)
			_cold_cast=float(Time.get_ticks_usec()-cast_at)*.001
		return
	if is_instance_valid(host.cam):
		request(host.cam.global_position)
		blocks.tick()
		_view_check()
		while not queue.is_empty() and Time.get_ticks_usec()-t0<1400:
			var k:Vector2i=queue.pop_back()
			if not active.has(k):
				active[k]=_piece(k,plan.detail_cells[k],true)
	_time_upload(t0)
	_hot_peak=maxf(_hot_peak,float(Time.get_ticks_usec()-t0)*.001)
	if not _cinema:
		var frame:=.0
		if is_instance_valid(walker) and walker.local_clock:
			frame=walker.cursor
		elif is_instance_valid(host.explosion) and host.explosion.age>=0.:
			frame=clampi(720+roundi(host.explosion.age*60.),720,1439)
		if _cur!=frame:seek(frame,false)
		var listening:=not Game.paused
		if is_instance_valid(walker) and walker.local_clock:listening=walker.playing and not walker.menu.visible
		foley.mix_live(frame/60.,host.cam.global_position,listening,1.)
	elif is_instance_valid(director):
		foley.mix_live(_cur/60.,host.cam.global_position,director.running and not director.recording and director.edit.mic==2,1./director.edit.divisor)
	else:foley.mute()

func _time_upload(start_us:int)->void:
	var spent:=(Time.get_ticks_usec()-start_us)*.001
	peak_upload_ms=maxf(peak_upload_ms,spent)
	_upload_total+=spent
	_batch_count+=1

func request(eye:Vector3,force:bool=false)->void:
	if built:blocks.request(eye,force)
	var fixed:=force or _cinema
	if not built:return
	if not force and (fixed==fixed_tiles or not fixed) and (last_eye==eye if fixed else last_eye.distance_squared_to(eye)<28.*28.):return
	fixed_tiles=fixed
	var at_start:=Time.get_ticks_usec()
	last_eye=eye
	queue.clear()
	var p:=Vector2(eye.x,-eye.z)
	var radius:=440. if Game.quality<=Game.Quality.MEDIUM else 665.
	# The hero block stays resident across abrupt edits, including the post monitor.
	for key:Vector2i in active.keys():
		if _hero_cells.has(key):continue
		var center:=(Vector2(key)+Vector2(.5,.5))*160.
		var limit:=radius+(.0 if fixed else 184.)
		if p.distance_squared_to(center)>=limit*limit:
			active[key].queue_free()
			active.erase(key)
	for k:Vector2i in _hero_cells:
		if not active.has(k):queue.append(k)
	var cell:=Vector2i(floori(p.x/160.),floori(p.y/160.))
	var span:=ceili(radius/160.)+1
	for y in range(cell.y-span,cell.y+span+1):
		for x in range(cell.x-span,cell.x+span+1):
			var k:=Vector2i(x,y)
			if _hero_cells.has(k) or active.has(k) or not plan.detail_cells.has(k):continue
			if p.distance_squared_to((Vector2(k)+Vector2(.5,.5))*160.)<radius*radius:queue.append(k)
	_request_peak=maxf(_request_peak,(Time.get_ticks_usec()-at_start)*.001)
	retained=maxi(retained,active.size()+queue.size())

func _spawn_hero()->void:
	if not ResourceLoader.exists("res://scripts/city_v3/salt_stage.gd"):return
	hero=load("res://scripts/city_v3/salt_stage.gd").new()
	hero.name="ClockMarket"
	add_child(hero)
	hero.call("mount",self)

func seek(frame:float,cinema:bool)->void:
	_cur=frame
	_cinema=cinema
	var t:=float(frame)/60.
	var f:=Vector4(1. if frame<900 else 0.,1. if frame<930 else 0.,1. if frame<960 else 0.,1. if frame<990 else 0.)
	var flash:=0.
	if cinema and t>=12.:
		flash=(.13+.87*exp(-1.6*(t-12.)))*(1.-smoothstep(15.,18.,t))
		if Game.comfort.flash!=Game.comfort.FULL:flash*=.26
	# Bright first cut, then retain a cool key. Match the clock carried by
	# all shots, not how long a particular camera has been open.
	var bounce:=flash*lerpf(1.,.092,smoothstep(12.32,15.14,t))
	roads_material.set_shader_parameter("stage",1. if cinema else 0.)
	roads_material.set_shader_parameter("time_s",t)
	roads_material.set_shader_parameter("darken",smoothstep(15.7,16.9,t))
	roads_material.set_shader_parameter("glint",bounce)
	paint.set_shader_parameter("time_s",t)
	paint.set_shader_parameter("lights",f)
	paint.set_shader_parameter("glint",bounce)
	paint.set_shader_parameter("stage",1. if cinema else 0.)
	paint.set_shader_parameter("darken",smoothstep(15.7,16.9,t))
	blocks.seek(t,cinema,bounce)
	if is_instance_valid(hero):
		hero.call("pose",t,cinema,flash)
		if not cinema:hero.eclipse.visible=false

func plate_ready(eye:Vector3)->bool:
	return built and fixed_tiles and blocks.frozen_sample and last_eye==eye and blocks.last_eye==eye and queue.is_empty() and not blocks.waiting() and blocks.target.size()==blocks.handles.size()

func tile_hash()->int:
	var ids:Array=[]
	for cell:Vector2i in active:ids.append((cell.x+64)*16384+cell.y+64)
	ids.sort()
	var digest:=0
	for i in ids:digest=(digest*173+int(i)+1)%2147483629
	return digest

func settle(eye:Vector3)->bool:
	# _process carries the world progress clock. Detail gets its own entire
	# interval after the geometry and all base batches are actually ready.
	while not built and not failed:
		await get_tree().process_frame
	if failed:return false
	var detail:=StageClock.new()
	detail.begin(Time.get_ticks_msec(),false)
	request(eye,true)
	while not queue.is_empty() or blocks.waiting():
		if failed:return false
		var message:=detail.inspect(Time.get_ticks_msec(),blocks.patches+active.size())
		if message!="":
			_fail("Не загрузились детали кадра / detail: "+message)
			return false
		await get_tree().process_frame
	if not plate_ready(eye) or blocks.visible_hash!=blocks.attached_hash():
		_fail("Неполный набор окружения / street detail set mismatch")
		return false
	return true

func report()->Dictionary:
	return {"load_ms":first_world_ms,"visits":visits,"visit_peak_ms":visit_high,"blocks":blocks.report(),"lots":plan.addresses.size(),"districts":plan.counts,"hash":plan.layout_hash,
		"roads":plan.segments,"street_m":plan.length_m,"links":plan.roads.links.size(),"junctions":plan.roads.joins,"network_components":plan.roads.components,"parts":plan.total_parts,"details":plan.fine_parts,
		"near_cells":active.size(),"near_tile_hash":tile_hash(),"near_peak":retained,"worker_ms":plan.clock_ms,
		"cold_hero_ms":_cold_cast,"hot_upload_peak_ms":_hot_peak,"request_peak_ms":_request_peak,"upload_peak_ms":peak_upload_ms,"upload_avg_ms":_upload_total/maxi(_batch_count,1)}

func _exit_tree()->void:
	plan.stop_work()
	if job>=0:
		WorkerThreadPool.wait_for_task_completion(job)
		job=-1

func lead_walk(from_title:bool=true)->void:
	if not built or is_instance_valid(director) or is_instance_valid(walker):return
	walker=load("res://scripts/city_v3/salt_walk.gd").new()
	walker.name="SaltWalk"
	host.add_child(walker)
	walker.call("start",host,from_title)

func _unhandled_input(e:InputEvent)->void:
	if not built or not host.lobby or host.lobby.title.active or is_instance_valid(walker) or is_instance_valid(director):return
	if not e is InputEventKey or not e.pressed or e.echo or e.keycode!=KEY_U:return
	if host.ui.is_menu_visible() or host.ui.controls.visible or host.ui.is_quit_dialog_open():return
	lead_walk(false)
	get_viewport().set_input_as_handled()

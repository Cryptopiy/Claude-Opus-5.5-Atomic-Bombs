extends Node3D
## Street renderer. Low and high meshes share the same per-address score.
## The high-detail swap is atomic; a late worker cannot clear a visible home.
const FacadeMaterial:=preload("res://shaders/salt_buildings.gdshader")
const Glass:=preload("res://shaders/salt_glazing.gdshader")
const Grove:=preload("res://scripts/city_v3/salt_grove.gd")
const Fog:=preload("res://shaders/salt_volume.gdshader")
const Parcel:=preload("res://scripts/city_v3/salt_parcels.gd")
const Beat:=preload("res://scripts/city_v3/salt_cadence.gd")
var town:Node
var plan:RefCounted
var district:RefCounted
var leaves:=ShaderMaterial.new()
var skin:=ShaderMaterial.new()
var glazing:=ShaderMaterial.new()
var dust:=ShaderMaterial.new()
var mesh_bank:Array=[]
var cold:Array=[]
var cold_n:=0
var ready_base:=false
var shells:Dictionary={}
var base_count:=0
var near_count:=0
var detail_source:Script
var preparing:Dictionary={}
var requests:Array=[]
var daily:Dictionary={}
var handles:Dictionary={}
var target:Dictionary={}
var lru:Array=[]
var last_eye:=Vector3.INF
var frozen_sample:=false
var leaf_fades:Array=[]
var visible_hash:=0
var loading_peak:=0.
var upload_peak:=0.
var patches:=0
var restores:=0
var peak_count:=0
var first:=true
var previous:=-99.
var at_night:=false
var near_lights:Array=[]
var emit_list:Array=[]
var dust_nodes:Array=[]
var exposure:=0.
var flash_value:=0.
var initialized:=false

func create(t:Node)->void:
	town=t
	plan=t.get("plan")
	district=plan.get("parcels")
	var cube:=BoxMesh.new()
	cube.size=Vector3.ONE
	var post:=CylinderMesh.new()
	post.top_radius=.5
	post.bottom_radius=.5
	post.height=1.
	post.radial_segments=10
	post.rings=1
	var crown:=SphereMesh.new()
	crown.radius=.5
	crown.height=1.
	crown.radial_segments=9
	crown.rings=4
	var gable:=PrismMesh.new()
	gable.left_to_right=.5
	gable.size=Vector3.ONE
	var shed:=PrismMesh.new()
	shed.left_to_right=.986
	shed.size=Vector3.ONE
	var shard:=PrismMesh.new()
	shard.left_to_right=.317
	shard.size=Vector3.ONE
	var doubled:=BoxMesh.new()
	doubled.size=Vector3.ONE*2.
	mesh_bank=[cube,post,crown,gable,shed,shard,cube,doubled]
	for near in [false,true]:
		for i in 3:mesh_bank.append(Grove.new().build(i,near))
	for close:bool in [true,false]:
		for i in 4:mesh_bank.append(preload("res://scripts/city_v3/salt_motor.gd").new().build(i,close))
	for i in 3:mesh_bank.append(preload("res://scripts/city_v3/salt_scoria.gd").new().build(i))
	for i in 4:mesh_bank.append(preload("res://scripts/city_v3/salt_fracture.gd").new().build(i))
	for i in 3:mesh_bank.append(preload("res://scripts/city_v3/salt_scoria.gd").new().bed(i))
	leaves.shader=preload("res://shaders/salt_leaves.gdshader")
	skin.shader=FacadeMaterial
	glazing.shader=Glass
	dust.shader=Fog
	skin.set_shader_parameter("stone",town.get("paint").get_shader_parameter("mineral"))
	skin.set_shader_parameter("grain_map",town.get("paint").get_shader_parameter("asphalt"))
	dust.set_shader_parameter("stage",true)
	dust.set_shader_parameter("sample_cap",8)
	if DisplayServer.get_name()!="headless":
		dust.set_shader_parameter("turbulence",FxResources.noise_fbm())
		dust.set_shader_parameter("cells",FxResources.noise_billow())
	if ResourceLoader.exists("res://scripts/city_v3/salt_shopkit.gd"):
		detail_source=load("res://scripts/city_v3/salt_shopkit.gd")
	if ResourceLoader.exists("res://scripts/city_v3/salt_signs.gd") and DisplayServer.get_name()!="headless":
		skin.set_shader_parameter("plaques",load("res://scripts/city_v3/salt_signs.gd").atlas())
	initialized=true

func prepare()->void:
	var lots:Dictionary=district.get("shell_tiles")
	for key in lots:
		cold.append([0,key,0,lots[key].batches[0]])
	for key in district.get("structural"):
		var book:Dictionary=district.get("structural")[key].batches
		for h in book:cold.append([1,key,h,book[h]])
	for key in district.get("canopy"):
		cold.append([2,key,int(key.z),district.get("canopy")[key]])
	for key in district.get("dust"):
		cold.append([3,key,7,district.get("dust")[key]])
	print("V3 PARCEL broad=",cold.size()," courtyards=",district.get("yards")," yards=",district.get("vacant"),
		" trees=",district.get("greens")," damage=",district.get("classes"))

func _piece(buf:PackedFloat32Array,shape:int,mat:ShaderMaterial,parent:Node,cast:bool=true,pad:float=0.)->MultiMeshInstance3D:
	var mesh:=MultiMesh.new()
	mesh.transform_format=MultiMesh.TRANSFORM_3D
	mesh.use_colors=true
	mesh.use_custom_data=true
	mesh.mesh=mesh_bank[shape]
	mesh.instance_count=int(buf.size()/20)
	mesh.buffer=buf
	var a:=MultiMeshInstance3D.new()
	a.multimesh=mesh
	a.material_override=mat
	a.gi_mode=GeometryInstance3D.GI_MODE_DISABLED
	if cast:a.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	else:a.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if pad>.0:a.extra_cull_margin=pad
	parent.add_child(a)
	return a

func upload(start:int)->void:
	while cold_n<cold.size() and Time.get_ticks_usec()-start<1160:
		var job:Array=cold[cold_n]
		var family:int=job[0]
		var shape:int=job[2]
		var mat:ShaderMaterial=skin
		if family==2:mat=town.get("paint")
		elif family==3:mat=dust
		if family==2 and shape>=8:
			mat=leaves
			var fine:=_piece(job[3],shape+3,leaves,self,true,2.)
			fine.visibility_range_end=229.
			fine.visibility_range_end_margin=26.
			leaf_fades.append(fine)
		var node:=_piece(job[3],shape,mat,self,family!=3,40. if family==3 else 6.)
		if family==0:shells[job[1]]=node.multimesh
		if family==3:
			dust_nodes.append(node)
			node.visible=false
		base_count+=node.multimesh.instance_count
		cold_n+=1
	if cold_n==cold.size():
		cold.clear()
		district.get("structural").clear()
		district.get("canopy").clear()
		district.get("dust").clear()
		ready_base=true
		print("V3 PARCEL READY resident=",base_count," nodes=",get_child_count()," shells=",shells.size())

func _toggle(rec:Dictionary,coarse:bool)->void:
	var mesh:MultiMesh=shells[rec.key]
	var original:PackedFloat32Array=district.get("shell_tiles")[rec.key].batches[0]
	for i in range(rec.slot,rec.end):
		var k:=i*20+16
		var data:=Color(original[k],original[k+1],original[k+2] if coarse else 60.,original[k+3])
		mesh.set_instance_custom_data(i,data)

func request(eye:Vector3,force:bool=false)->void:
	if not ready_base or not detail_source:return
	var fixed:=force or bool(town.get("_cinema"))
	if not force and (fixed==frozen_sample or not fixed) and (last_eye==eye if fixed else last_eye.distance_squared_to(eye)<8.*8.):return
	if fixed!=frozen_sample:
		# Godot's margin is also hysteresis. Keep it on foot, never when
		# sampling the same tree line from opposite directions on a cut.
		for twig in leaf_fades:twig.visibility_range_end_margin=0. if fixed else 26.
	frozen_sample=fixed
	last_eye=eye
	var begin:=Time.get_ticks_usec()
	var key:=Parcel.cell(eye)
	var radius:=114. if Game.quality<=Game.Quality.MEDIUM else 158.
	requests.clear()
	target.clear()
	var candidates:Dictionary=district.get("lookup")
	var lots:Array=district.get("lots")
	for j in range(key.y-3,key.y+4):
		for i in range(key.x-3,key.x+4):
			var k:=Vector2i(i,j)
			if not candidates.has(k):continue
			for idx in candidates[k]:
				var rec:Dictionary=lots[idx]
				var delta:Vector3=eye-rec.p
				delta.y=maxf(.0,absf(delta.y)-float(rec.h)*.74)
				var d:=delta.length()-maxf(float(rec.w),float(rec.d))*.36
				var limit:=radius+(38. if not fixed and handles.has(idx) else .0)
				if d>limit:continue
				target[idx]=d
				if not handles.has(idx) and not preparing.has(idx):requests.append(idx)
	for idx in handles.keys():
		if not target.has(idx):
			var record:Dictionary=lots[idx]
			_toggle(record,true)
			near_count-=daily[idx].count
			handles[idx].queue_free()
			handles.erase(idx)
			restores+=1
	requests.sort_custom(func(a,b):return target[a]>target[b] if target[a]!=target[b] else a>b)
	var ids:=target.keys()
	ids.sort()
	visible_hash=0
	for i in ids:visible_hash=(visible_hash*173+int(i)+1)%2147483629
	loading_peak=maxf(loading_peak,(Time.get_ticks_usec()-begin)*.001)
	_light_select()

func _activate(idx:int)->void:
	var rec:Dictionary=district.get("lots")[idx]
	var actor:RefCounted=daily[idx]
	var pack:=Node3D.new()
	pack.name="Address_"+str(idx)
	add_child(pack)
	for k in actor.get("batches"):
		var buf:PackedFloat32Array=actor.get("batches")[k]
		_piece(buf,k,glazing if k==6 else skin,pack,k!=6,7.)
	handles[idx]=pack
	_toggle(rec,false)
	patches+=1
	near_count+=int(actor.get("count"))
	peak_count=maxi(peak_count,near_count)
	lru.erase(idx)
	lru.append(idx)
	_light_select()

func tick()->void:
	if not ready_base or not detail_source:return
	var begin:=Time.get_ticks_usec()
	for idx in preparing.keys():
		if not WorkerThreadPool.is_task_completed(preparing[idx][0]):continue
		WorkerThreadPool.wait_for_task_completion(preparing[idx][0])
		daily[idx]=preparing[idx][1]
		preparing.erase(idx)
		if target.has(idx) and not handles.has(idx):_activate(idx)
		else:lru.append(idx)
		if Time.get_ticks_usec()-begin>1120:break
	var guard:=0
	while daily.size()>106 and guard<16 and not lru.is_empty():
		var id:int=lru.pop_front()
		if not handles.has(id):daily.erase(id)
		else:lru.append(id)
		guard+=1
	while preparing.size()<3 and not requests.is_empty() and Time.get_ticks_usec()-begin<1150:
		var idx:int=requests.pop_back()
		if handles.has(idx) or preparing.has(idx) or not target.has(idx):continue
		if daily.has(idx):_activate(idx)
		else:
			var actor:RefCounted=detail_source.new()
			var data:Dictionary=district.get("lots")[idx]
			var task:=WorkerThreadPool.add_task(Callable(actor,"compose").bind(data),false,"Street: "+str(idx))
			preparing[idx]=[task,actor]
	upload_peak=maxf(upload_peak,float(Time.get_ticks_usec()-begin)*.001)

func waiting()->bool:
	return not requests.is_empty() or not preparing.is_empty()

func seek(t:float,night:bool,glow:float)->void:
	previous=t
	at_night=night
	flash_value=glow
	for material in [skin,glazing,leaves]:
		material.set_shader_parameter("story_clock",t)
		material.set_shader_parameter("night_ctl",.91 if night else .0)
		material.set_shader_parameter("flash",glow)
		material.set_shader_parameter("darkness",smoothstep(15.7,16.9,t))
	dust.set_shader_parameter("stage_seconds",t)
	dust.set_shader_parameter("stage_glint",glow)
	var vis:=t>=13.45 and t<22.5 and not Args.has("v3_no_cloud")
	if not dust_nodes.is_empty() and dust_nodes[0].visible!=vis:
		for node in dust_nodes:node.visible=vis
	_light_pose()

func _light_select()->void:
	if not ready_base:return
	var best:Array=[]
	var order:=handles.keys()
	order.sort()
	for idx in order:
		var actor:RefCounted=daily[idx]
		for lamp in actor.get("emitters"):
			var p:Vector3=lamp[0]
			var d:=last_eye.distance_squared_to(p)
			if d<39.*39.:best.append([d,lamp])
	best.sort_custom(func(a,b):return a[0]<b[0])
	emit_list.clear()
	for i in mini(9,best.size()):emit_list.append(best[i][1])
	while near_lights.size()<emit_list.size():
		var lamp:=OmniLight3D.new()
		lamp.visible=false
		lamp.omni_attenuation=1.84
		lamp.shadow_enabled=near_lights.size()<2 and Game.quality>Game.Quality.MEDIUM
		lamp.shadow_normal_bias=.63
		lamp.light_cull_mask &= ~2
		add_child(lamp)
		near_lights.append(lamp)
	_light_pose()

func _light_pose()->void:
	for i in near_lights.size():
		var node:OmniLight3D=near_lights[i]
		if i>=emit_list.size():
			node.visible=false
			continue
		var lamp:Array=emit_list[i]
		var tag:int=lamp[1]
		var active:=Beat.state(tag,previous)
		var energy:=float(lamp[3])*(.12+.88*float(at_night or Game.tod==Game.TimeOfDay.NIGHT))*(1.-active.x)
		node.position=lamp[0]
		node.light_color=lamp[2]
		node.omni_range=lamp[4]
		node.light_energy=energy
		node.visible=energy>.01

func attached_hash()->int:
	var ids:=handles.keys()
	ids.sort()
	var digest:=0
	for i in ids:digest=(digest*173+int(i)+1)%2147483629
	return digest

func report()->Dictionary:
	return {"id_hash":visible_hash,"drawn_hash":attached_hash(),"settled":not waiting() and handles.size()==target.size(),"fixed":frozen_sample,"resident":base_count,"near":near_count,"peak":peak_count,"active":handles.size(),
		"cached":daily.size(),"uploads":patches,"unloads":restores,"query_ms":loading_peak,"upload_ms":upload_peak}

func _exit_tree()->void:
	for job in preparing.values():WorkerThreadPool.wait_for_task_completion(job[0])
	preparing.clear()

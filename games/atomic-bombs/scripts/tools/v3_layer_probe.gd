extends RefCounted
## Visual QA only. Freeze the same authored state and move one camera.
## U is along the existing road, V points to the houses, H is above the terrain.
const SLOTS := {"thermal":1,"column":2,"ground":3,"dust":4}
const EXTRA := ["smoke","contacts","remains","flames","glow"]
const TRACK := [Vector3(-115,-142,165),Vector3(-48,-20,185),Vector3(70,80,96),
	Vector3(32,48,17),Vector3(-8,31,3),Vector3(-35,17,2)]
const TIMES := [0,240,480,720,900,1080]
var anchor := Vector2(-88.,-196.)

func pose(cam: PlayerCamera, n:int) -> void:
	var j := 0
	while j<4 and n>=TIMES[j+1]:
		j+=1
	var f := float(n-TIMES[j])/float(TIMES[j+1]-TIMES[j])
	var a:Vector3=TRACK[j]
	var b:Vector3=TRACK[j+1]
	var uvh:=a.cubic_interpolate(b,TRACK[maxi(0,j-1)],TRACK[mini(5,j+2)],f)
	var u:=Vector2(-0.095,-1.).normalized()
	var v:=Vector2(-u.y,u.x)
	var pos:=anchor+u*uvh.x+v*uvh.y
	var at:=anchor.lerp(anchor+Vector2(-7.,6.),smoothstep(715.,1050.,float(n)))
	var eye:=Vector3(pos.x,TerrainMath.height(pos.x,pos.y)+uvh.z,pos.y)
	var aim:=Vector3(at.x,TerrainMath.height(at.x,at.y)+4.,at.y)
	if n == -1:
		# Reconstructed establishing shot. The delivered PNG has no original camera metadata.
		var dir:=Vector2(-.73,-.684).normalized()
		var right:=Vector2(-dir.y,dir.x)
		var center:=anchor-dir*Args.get_float("v3_screen_y",30.)-right*Args.get_float("v3_screen_x",14.)
		var p2:=center-dir*Args.get_float("v3_dolly",190.)
		eye=Vector3(p2.x,TerrainMath.height(anchor.x,anchor.y)+Args.get_float("v3_h",173.),p2.y)
		aim=Vector3(center.x,TerrainMath.height(anchor.x,anchor.y)+2.,center.y)
	var d:=eye.direction_to(aim)
	cam.shake=0.
	cam.tremor=0.
	cam.fov=56.
	cam.target_fov=56.
	cam.global_position=eye
	cam.set_look(atan2(-d.x,-d.z),asin(clampf(d.y,-1.,1.)))

func _select(r:Node,layer:String,vis:Dictionary) -> void:
	var mat:ShaderMaterial=r.get("_fx_mat")
	mat.set_shader_parameter("v3_skip_kind",int(SLOTS.get(layer,0)))
	for node:Node3D in r.get("_fx_nodes"):
		node.visible=vis[node] and String(node.get_meta(&"salt_fx_group",""))!="fx_"+layer

func capture(main:Node,out:String,label:String) -> bool:
	var tree:=main.get_tree()
	anchor=Vector2(Args.get_float("v3_x",-88.),-Args.get_float("v3_s",196.))
	if Args.has("v3_snow"):
		RenderingServer.global_shader_parameter_set("g_snow",1.)
	var r:Node=main.range_objs
	if not r or not r.get("_fx_mat"):
		return false
	var cam:PlayerCamera=main.cam
	var saved:Dictionary={}
	for node:Node3D in r.get("_fx_nodes"):
		saved[node]=node.visible
		if node.get_meta(&"salt_fx_group","")=="fx_smoke":
			var mm:MultiMesh=node.get("multimesh")
			var buf:=mm.buffer
			var kinds:=[0,0,0,0,0]
			for i in mm.instance_count:
				var p:=Vector2(buf[i*20+3],buf[i*20+11])
				if p.distance_to(anchor)<195.:
					kinds[clampi(int(buf[i*20+19]+.001),0,4)]+=1
			print("V3 VISUAL SOURCES near route ",kinds)
	var log:=FileAccess.open(out.path_join(label+"_route.ndjson"),FileAccess.WRITE)
	if log==null:
		return false
	cam.set_cine(true)
	var picks:=Args.get_str("v3_frames","0,120,240,360,480,600,720,840,960,1079").split(",",false)
	var fly:=Args.has("v3_continuous")
	var stride:=clampi(Args.get_int("v3_step",1),1,120)
	var loops:=Args.get_str("v3_layers","all,thermal,column,ground,dust,glow,smoke,contacts,flames,remains,restore").split(",",false)
	for layer in loops:
		if not layer in ["all","restore"] and not layer in SLOTS and not layer in EXTRA:
			log.close()
			return false
		_select(r,"all",saved)
		pose(cam,0)
		await tree.process_frame
		_select(r,layer,saved)
		if VolumeFX.current:
			VolumeFX.current.request_reset()
		for j in 8:
			await tree.process_frame
		var folder:=out.path_join(label+"_"+layer)
		DirAccess.make_dir_recursive_absolute(folder)
		var frames:=0
		for n in range(-1,1080):
			var snap:bool=str(n) in picks
			if n<0 and not snap:
				continue
			if not snap and (not fly or n%stride!=0):
				continue
			pose(cam,n)
			if not fly and VolumeFX.current:
				VolumeFX.current.request_reset()
			for j in (1 if fly else 6):
				await tree.process_frame
			if snap:
				await RenderingServer.frame_post_draw
				var img:=main.get_viewport().get_texture().get_image()
				var name:="match.png" if n<0 else "%04d.png"%n
				if img.save_png(folder.path_join(name))!=OK:
					log.close()
					return false
				var a:Vector3=cam.global_position
				var b:Vector3=-cam.global_basis.z
				log.store_line(JSON.stringify({"file":folder.get_file()+"/"+name,"skip":layer,"f":n,
					"eye":[a.x,a.y,a.z],"axis":[b.x,b.y,b.z],"hfov":cam.fov,"age":label,
					"size":[img.get_width(),img.get_height()],"exposure":main.env_ctl.current_exposure()}, "",true,true))
				log.flush()
				frames+=1
		print("V3 ROUTE ",label," remove=",layer," shots=",frames," continuous=",fly," stride=",stride)
	_select(r,"all",saved)
	log.close()
	return true

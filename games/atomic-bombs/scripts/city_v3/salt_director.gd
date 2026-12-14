extends Node
## A non-destructive edit over one authored, seekable, 24 second scene.
## The observer and the programme sound are independent of every camera.
const Lens:=preload("res://scripts/city_v3/salt_lens.gd")
const Edit:=preload("res://scripts/city_v3/salt_edit.gd")
const FilmDesk:=preload("res://scripts/city_v3/salt_panel.gd")
const TRACKS:=["last_lamp","over_roofs","inside","street"]
const DIVISORS:=[1,2,4,10]
var host:Node
var town:Node3D
var cam:PlayerCamera
var panel:=FilmDesk.new()
var edit:=Edit.new()
var player:=AudioStreamPlayer.new()
var frame:=0
var cursor:=0.
var preview:=-1
var running:=false
var loop:=true
var orbiting:=false
var focus:=0
var point:=Vector3.ZERO
var yaw:=0.
var pitch:=.2
var distance:=125.
var zoom:=52.
var dragging:=false
var recording:=false
var cancel:=false
var last_cam:=-2
var saved:Dictionary={}
var muted:Array=[]
var disabled:Array=[]
var eye:Camera3D
var feed:SubViewport
var current_track:=""
var save_dir:=Edit.SAVED
var out_dir:="user://SaltLight/Terrace34/Renders"
var recent_export:Dictionary={}
var capture_bus:AudioEffectCapture
var bus:=-1
var has_started:=false
var pending_view:=false
var bar_bookmark:=-1
var bar_angle:=-1
var lens_at:Dictionary={}

func start(main:Node)->void:
	host=main
	town=host.salt_city
	cam=host.cam
	edit.layout_id=town.plan.layout_hash
	saved={"input":cam.take_input,"look":cam.look_enabled,"process":cam.is_processing(),"host":host.is_processing(),
		"events":host.is_processing_unhandled_input(),"xf":cam.global_transform,"fov":cam.fov,"yaw":cam.yaw,"pitch":cam.pitch,
		"visible":host.ui.visible,"mouse":Input.mouse_mode,"cam_attr":cam.attributes}
	if host.range_objs and "ambient_time" in host.range_objs:saved.wind=host.range_objs.ambient_time
	host.set_process(false)
	host.set_process_unhandled_input(false)
	cam.set_process(false)
	cam.take_input=false
	cam.look_enabled=false
	host.ui.visible=false
	for node in [host.video,host.ui,host.sound]:
		if not is_instance_valid(node):continue
		disabled.append([node,node.process_mode])
		for p in node.find_children("*","",true,false):
			if p is AudioStreamPlayer or p is AudioStreamPlayer3D or p is AudioStreamPlayer2D:
				muted.append([p,p.stream_paused])
				p.stream_paused=true
		node.process_mode=Node.PROCESS_MODE_DISABLED
	town.foley.bind_camera(cam,host.sound)
	feed=host.bunker.station.get("_street")
	eye=host.bunker.station.get("_eye")
	if eye:
		saved.eye_xf=eye.global_transform
		saved.eye_fov=eye.fov
		saved.eye_aspect=eye.keep_aspect
		eye.keep_aspect=Camera3D.KEEP_WIDTH
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	player.name="Programme"
	add_child(player)
	player.volume_db=linear_to_db(clampf(Game.comfort.volume,0.,1.))
	if Args.has("v3_qa") and Args.has("entry_test"):
		var output:=Args.get_str("out","")
		save_dir=output.path_join("Cuts")
		out_dir=output.path_join("Renders")
		bus=AudioServer.bus_count
		AudioServer.add_bus()
		AudioServer.set_bus_name(bus,"SaltLightQA")
		capture_bus=AudioEffectCapture.new()
		capture_bus.buffer_length=3.
		AudioServer.add_bus_effect(bus,capture_bus)
		player.bus="SaltLightQA"
	add_child(panel)
	panel.start(self)
	change_sound()
	has_started=true
	jump(0)
	panel.update_view()
	print("V3 CINEMA ready seed=",Lens.SEED," layout=",edit.layout_id," audio=",current_track," rate=",AudioServer.get_mix_rate())

func leave()->void:
	if recording:
		cancel=true
		return
	if not has_started:return
	has_started=false
	player.stop()
	if bus>=0 and bus<AudioServer.bus_count and AudioServer.get_bus_name(bus)=="SaltLightQA":
		player.bus="Master"
		AudioServer.remove_bus(bus)
		bus=-1
	town.foley.unbind_camera()
	town.foley.mute()
	town.seek(0,false)
	if saved.has("wind") and host.range_objs:host.range_objs.ambient_time=saved.wind
	if eye:
		eye.global_transform=saved.eye_xf
		eye.fov=saved.eye_fov
		eye.keep_aspect=saved.eye_aspect
		feed.render_target_update_mode=SubViewport.UPDATE_ONCE
	cam.set_cine(false)
	cam.attributes=saved.cam_attr
	cam.global_transform=saved.xf
	cam.fov=saved.fov
	cam.target_fov=cam.fov
	cam.set_look(saved.yaw,saved.pitch)
	cam.take_input=saved.input
	cam.look_enabled=saved.look
	cam.set_process(saved.process)
	for r in disabled:
		if is_instance_valid(r[0]):r[0].process_mode=r[1]
	for r in muted:
		if is_instance_valid(r[0]):r[0].stream_paused=r[1]
	host.ui.visible=saved.visible
	host.set_process(saved.host)
	host.set_process_unhandled_input(saved.events)
	Input.mouse_mode=saved.mouse
	host.lobby.title.present()
	host._update_mouse()
	town.director=null
	panel.hide()
	queue_free()

func change_sound()->void:
	var name_id:int=edit.mic+1 if edit.mic>0 else (1 if edit.epic else 0)
	if not Game.comfort.ringing and name_id!=2:name_id=2
	var track:String=TRACKS[name_id]
	if track==current_track:return
	player.stop()
	player.stream=load("res://assets/audio/salt_v3/"+track+".wav") as AudioStreamWAV
	current_track=track
	if running:resync()

func resync()->void:
	player.pitch_scale=1./edit.divisor
	if running and player.stream and not recording and not pending_view:
		player.play(cursor/60.)
		player.stream_paused=false
	else:
		player.stream_paused=true

func pause()->void:
	running=false
	player.stream_paused=true

func play()->void:
	if frame<edit.first or frame>=edit.last-1:
		cursor=float(edit.first)
		sample(cursor)
	running=true
	resync()

func current_camera()->int:
	if orbiting:return -1
	if preview>=0:return preview
	return Lens.cut_at(edit.cuts,frame)

func set_angle(n:int)->void:
	orbiting=false
	preview=clampi(n,-1,10)
	sample(cursor)

func target(seconds:float)->Vector3:
	match focus:
		0:return Lens.arch()
		1:return Lens.vapor()
		2:return Lens.object_pose(seconds).origin
		3:return Lens.lamp()
	return point

func orbit_pose(t:float)->Dictionary:
	var aim:=target(t)
	var p:=aim+Vector3(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch))*distance
	p.y=maxf(p.y,TerrainMath.height(p.x,p.z)+1.4)
	if p.distance_squared_to(aim)<.04:p.z+=.34
	var result:=Transform3D(Basis.IDENTITY,p).looking_at(aim,Vector3.UP)
	return {"xf":result,"fov":zoom,"post":false}

func orbit(id:int,canonical:=true)->void:
	if id==4:
		point=cam.global_position-cam.global_basis.z*clampf(distance,6.,360.)
	focus=posmod(id,5)
	var delta:=cam.global_position-target(cursor/60.)
	var base:float=[165.,875.,105.,12.,clampf(distance,6.,360.)][focus]
	distance=base if canonical else clampf(delta.length(),1.1,4600.)
	yaw=-.29 if canonical else atan2(delta.x,delta.z)
	pitch=.16 if canonical else asin(clampf(delta.normalized().y,-.985,.985))
	zoom=53. if canonical else clampf(cam.fov,9.,100.)
	orbiting=true
	sample(cursor)

func jump(f:int)->void:
	cursor=float(clampi(f,0,1439))
	sample(cursor)
	if running:resync()

func sample(f:float)->void:
	frame=clampi(floori(f),0,1439)
	var t:=f/60.
	# Legacy wires, cloth, shrubs and beacons must use the replay clock too.
	if saved.has("wind") and host.range_objs.ambient_time!=t:
		host.range_objs.ambient_time=t
	town.seek(f,true)
	if not edit.epic and preview not in [8,9,10] and not (orbiting and focus==2):town.hero.eclipse.visible=false
	var index:=current_camera()
	var pose:Dictionary
	if index<0:pose=orbit_pose(t)
	elif index==11:pose=edit.keyed_pose(f)
	else:pose=Lens.pose(index,t)
	Lens.apply(cam,pose)
	lens_at=pose
	if index==0 and eye and feed:
		var street:=Lens.pose(2,t)
		eye.global_transform=street.xf
		eye.fov=street.fov
		feed.render_target_update_mode=SubViewport.UPDATE_ONCE
	if index!=last_cam:
		last_cam=index
		if VolumeFX.current:VolumeFX.current.request_reset()
	town.request(cam.global_position)
	var waiting:bool=not town.plate_ready(cam.global_position)
	if not recording and waiting!=pending_view:
		pending_view=waiting
		if running:resync()
	panel.update_view()

func _process(delta:float)->void:
	if not has_started or recording:return
	# A discontinuity must not advance city or sound while the new address
	# is being assembled. A paused or manually moving camera stays free.
	if pending_view and town.plate_ready(cam.global_position):
		pending_view=false
		if running:resync()
	var moved:=false
	if orbiting and not Input.is_key_pressed(KEY_CTRL):
		var d:=Vector3(float(Input.is_key_pressed(KEY_D))-float(Input.is_key_pressed(KEY_A)),
			float(Input.is_key_pressed(KEY_E))-float(Input.is_key_pressed(KEY_Q)),
			float(Input.is_key_pressed(KEY_S))-float(Input.is_key_pressed(KEY_W)))
		if d.length_squared()>.01:
			if focus!=4:
				point=target(cursor/60.)
				focus=4
			point+=cam.global_basis*d.normalized()*delta*maxf(2.,distance*.64)*(3. if Input.is_key_pressed(KEY_SHIFT) else 1.)
			moved=true
	if running and not pending_view:
		cursor+=delta*60./edit.divisor
		if cursor>=edit.last:
			if loop:
				cursor=edit.first+fposmod(cursor-edit.first,float(edit.last-edit.first))
				resync()
			else:
				cursor=edit.last-1.
				pause()
		moved=true
	if moved:sample(cursor)
	panel.update_view()

func notify(a:String,b:String)->void:
	panel.notify(a if Game.lang=="ru" else b)

func _reset_view()->void:
	edit.first=clampi(edit.first,0,1439)
	edit.last=clampi(edit.last,edit.first+1,1440)
	change_sound()
	set_angle(-1)
	jump(clampi(frame,edit.first,edit.last-1))

func action(id:String)->void:
	if not has_started:return
	if recording:
		if id=="exit":cancel=true
		return
	match id:
		"exit":
			leave()
			return
		"play":
			if running:pause()
			else:play()
		"quiet","epic":
			pause()
			edit.change_variant(id=="epic")
			change_sound()
			set_angle(-1)
			jump(edit.first)
		"audio":
			edit.remember()
			edit.mic=(edit.mic+1)%3
			change_sound()
			if not Game.comfort.ringing:notify("Из-за настройки звона выбран приглушённый микс","Ringing disabled: the mellow mix is selected")
		"next","prev","left","right","home","end","960":
			pause()
			match id:
				"home":jump(edit.first)
				"end":jump(edit.last-1)
				"960":jump(960)
				"left","right":jump(edit.next_cut(frame,1 if id=="right" else -1))
				_:jump(frame+(1 if id=="next" else -1))
		"speed":
			edit.remember()
			edit.divisor=DIVISORS[(DIVISORS.find(edit.divisor)+1)%DIVISORS.size()]
			resync()
		"loop":loop=not loop
		"in","out","reset":
			edit.remember()
			if id=="in":
				edit.first=frame
				edit.last=maxi(frame+1,edit.last)
			elif id=="out":
				edit.last=frame+1
				edit.first=mini(frame,edit.first)
			else:
				edit.first=0
				edit.last=1440
		"edit":set_angle(-1)
		"cut":
			if orbiting:
				action("key")
				return
			edit.put_cut(frame,current_camera())
			set_angle(-1)
			notify("Вставлена склейка на кадре %d"%frame,"Cut added at %d"%frame)
		"key":
			edit.key(frame,cam,target(cursor/60.))
			set_angle(-1)
			notify("Ключ камеры сохранён: %d"%frame,"Camera key stored: %d"%frame)
		"swap_l","swap_r":
			if edit.move_slot(frame,-1 if id=="swap_l" else 1):set_angle(-1)
		"erase":
			if edit.erase_at(frame):set_angle(-1)
		"focus":orbit((focus+1)%5 if orbiting else 0)
		"undo":
			if edit.undo():_reset_view()
		"save":
			var path:=edit.save(save_dir)
			if path!="":notify("Сохранено: "+path,"Saved: "+path)
			else:notify("Не удалось создать файл монтажа","Could not save an edit")
		"open","older":
			if edit.open_recent(save_dir,id=="older"):
				_reset_view()
				notify("Открыт: "+edit.recent_file.get_file(),"Opened: "+edit.recent_file.get_file())
			else:notify("Нет подходящей версии монтажа","No compatible saved edit")
		"clean":panel.visible=not panel.visible
		"mark":
			bar_bookmark=frame
			bar_angle=current_camera()
			notify("Закладка: %d"%frame,"Bookmark: %d"%frame)
		"recall","recall_angle":
			if bar_bookmark>=0:
				if id=="recall_angle" and bar_angle>=0 and bar_angle<11:set_angle(bar_angle)
				jump(bar_bookmark)
		"export":
			if orbiting or preview>=0:
				notify("Записывается монтаж. Сначала X или K для вставки, J для просмотра.","Recording uses the edit. X or K to insert, J to preview first.")
				return
			begin_record()
		_:
			if id.begins_with("c") and id.substr(1).is_valid_int():
				set_angle(int(id.substr(1)))
	panel.dirty=""
	panel.update_view()

func begin_record(size:=Vector2i(3840,2160))->Dictionary:
	if recording:return {}
	var writer:RefCounted=load("res://scripts/city_v3/salt_capture.gd").new()
	recent_export=await writer.run(self,size)
	var path:String=recent_export.get("path","")
	if recent_export.get("ok",false):notify("Готово: "+path,"Recorded: "+path)
	else:notify("Запись прервана: "+str(recent_export.get("reason","")),"Recording stopped: "+str(recent_export.get("reason","")))
	return recent_export

func _input(e:InputEvent)->void:
	if not has_started:return
	if recording:
		if e is InputEventKey and e.pressed and e.keycode==KEY_ESCAPE:cancel=true
		get_viewport().set_input_as_handled()
		return
	if panel.route(e):
		get_viewport().set_input_as_handled()
		return
	if e is InputEventMouseButton:
		if e.button_index==MOUSE_BUTTON_RIGHT:
			dragging=e.pressed
			if dragging and not orbiting:orbit(focus,false)
		elif e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			if not orbiting:orbit(focus,false)
			var k:=.874 if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1./.874
			if e.ctrl_pressed:zoom=clampf(zoom*k,5.,110.)
			else:distance=clampf(distance*k,.8,5600.)
			sample(cursor)
		else:return
	elif e is InputEventMouseMotion and dragging:
		yaw-=e.relative.x*.006
		pitch=clampf(pitch+e.relative.y*.006,-1.47,1.51)
		sample(cursor)
	elif e is InputEventKey and e.pressed and not e.echo:
		if e.ctrl_pressed:
			match e.keycode:
				KEY_S:action("save")
				KEY_L:action("older" if e.shift_pressed else "open")
				KEY_R:action("export")
				KEY_Z:action("undo")
				KEY_BACKSPACE:action("reset")
				_:return
		elif e.alt_pressed or e.meta_pressed:return
		elif e.keycode>=KEY_F1 and e.keycode<=KEY_F9:
			set_angle(e.keycode-KEY_F1)
		else:
			match e.keycode:
				KEY_ESCAPE:action("exit")
				KEY_SPACE:action("play")
				KEY_LEFT:action("swap_l" if e.shift_pressed else "prev")
				KEY_RIGHT:action("swap_r" if e.shift_pressed else "next")
				KEY_HOME:action("home")
				KEY_END:action("end")
				KEY_BRACKETLEFT:action("left")
				KEY_BRACKETRIGHT:action("right")
				KEY_T:action("960")
				KEY_M:action("speed")
				KEY_R:action("loop")
				KEY_I:action("in")
				KEY_O:action("out")
				KEY_J:action("edit")
				KEY_X:action("cut")
				KEY_K:action("key")
				KEY_DELETE:action("erase")
				KEY_F:
					if e.shift_pressed:orbit(4,false)
					else:action("focus")
				KEY_H:action("clean")
				KEY_B:action("mark")
				KEY_N:action("recall_angle" if e.shift_pressed else "recall")
				KEY_TAB:action("quiet" if edit.epic else "epic")
				KEY_9:set_angle(9)
				KEY_0:set_angle(10)
				_:return
	else:return
	get_viewport().set_input_as_handled()

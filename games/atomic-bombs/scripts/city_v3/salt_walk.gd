extends CanvasLayer
## Normal game mode, outside the editing desk. A continuous step, handrails
## and doors are governed by the same plan as the rendered parcel.
const Pavement:=preload("res://scripts/city_v3/salt_pavement.gd")
const Lane:=preload("res://scripts/city_v3/salt_lane.gd")
var tracking:=false
var lane_lens:=69.5
const Lens:=preload("res://scripts/city_v3/salt_lens.gd")
var body:=Pavement.new()
var town:Node
var main:Node
var camera:PlayerCamera
var menu:=PanelContainer.new()
var labels:Array=[]
var title:Label
var instructions:Label
var status:Label
var home:Dictionary={}
var disabled:Array=[]
var ru:=true
var playing:=false
var local_clock:=true
var day:=true
var active:=false
var dragging:=false
var clean:=false
var chosen:=-1
var cursor:=0.
var last_place:=-1
var motion:=Vector2.ZERO
var route_log:=0.
var opened:=false
var allow_input:=true
var boot_counter:=0
var muted:Array=[]

func _label(key:String,english:String,size:int)->Label:
	var l:=Label.new()
	l.text=key if ru else english
	l.add_theme_font_size_override("font_size",size)
	l.add_theme_color_override("font_color",Color(.924,.908,.866))
	l.mouse_filter=Control.MOUSE_FILTER_IGNORE
	return l

func _arrange()->void:
	var size:=get_viewport().get_visible_rect().size
	menu.position=(size-menu.size)*.5
	title.position=Vector2(29,23)
	status.position=Vector2(29,61)
	instructions.position=Vector2(29,maxf(155.,size.y-89.))

func _build_ui()->void:
	var panel:=StyleBoxFlat.new()
	panel.bg_color=Color(.031,.046,.054,.966)
	panel.content_margin_left=26
	panel.content_margin_right=26
	panel.content_margin_top=20
	panel.content_margin_bottom=21
	panel.border_color=Color(.86,.619,.309,.67)
	panel.border_width_top=3
	panel.set_corner_radius_all(7)
	menu.add_theme_stylebox_override("panel",panel)
	add_child(menu)
	var rows:=VBoxContainer.new()
	rows.add_theme_constant_override("separation",7)
	menu.add_child(rows)
	rows.add_child(_label("ГОРОД   /   ПРОГУЛКА","CITY   /   ON FOOT",25))
	rows.add_child(_label("Выберите район. Цифры 1–7 переносят к его улице.","Choose an area. Keys 1–7 go to its street.",16))
	var info:Array=["Жилой квартал","Кафе и книжные","Погрузочные дворы","Деловой центр","Фабрики и магазины","Склады и рынок","Вокзал и трамвай"] if ru else ["Residential","Cafes and books","Loading yards","Offices","Mills and shops","Stores and market","Tram concourse"]
	for i in 7:
		var b:=Button.new()
		b.text="  %d    %s    ·    %s   "%[i+1,Pavement.TITLES[i] if ru else Pavement.EN[i],info[i]]
		b.custom_minimum_size=Vector2(490,42)
		b.alignment=HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size",18)
		b.focus_mode=Control.FOCUS_NONE
		b.pressed.connect(choose.bind(i))
		rows.add_child(b)
		labels.append(b)
	if local_clock:
		var go:=Button.new()
		go.text="  V    Сады   ·   Проезд одним планом, 14 с" if ru else "  V    Gardens   ·   Continuous walk, 14 s"
		go.alignment=HORIZONTAL_ALIGNMENT_LEFT
		go.custom_minimum_size=Vector2(490,39)
		go.focus_mode=Control.FOCUS_NONE
		go.add_theme_font_size_override("font_size",17)
		go.pressed.connect(begin_lane)
		rows.add_child(go)
	var leave_button:=Button.new()
	leave_button.text="Вернуться  ·  Esc" if ru else "Back  ·  Esc"
	leave_button.pressed.connect(leave)
	leave_button.focus_mode=Control.FOCUS_NONE
	rows.add_child(leave_button)
	title=_label("","",21)
	status=_label("","",17)
	instructions=_label("WASD  ходьба    Shift  быстрее    ПКМ  осмотр    Tab  районы    H  скрыть\nEnter  событие    Пробел  пауза    ← →  время    Home  вернуть    L  свет    Esc  выход",
		"WASD  move    Shift  run    RMB  look    Tab  areas    H  hide\nEnter  scene    Space  pause    ← →  time    Home  reset    L  light    Esc  leave",16)
	for l in [title,status,instructions]:
		add_child(l)
		l.add_theme_constant_override("outline_size",6)
		l.add_theme_color_override("font_outline_color",Color(.026,.034,.039,.85))
		l.visible=false
	get_viewport().size_changed.connect(_arrange)
	menu.reset_size()
	_arrange.call_deferred()

func start(host:Node,independent:bool=true)->void:
	local_clock=independent
	main=host
	town=host.salt_city
	camera=host.cam
	ru=Game.lang=="ru"
	layer=19
	home={"xf":camera.global_transform,"yaw":camera.yaw,"pitch":camera.pitch,"fov":camera.fov,"attr":camera.attributes,
		"look":camera.look_enabled,"take":camera.take_input,"cine":camera.cine,"mouse":Input.mouse_mode,"cam":camera.is_processing(),
		"ui":main.ui.visible,"events":main.is_processing_unhandled_input(),"host":main.is_processing(),"tod":Game.tod}
	if main.range_objs and "ambient_time" in main.range_objs:home.wind=main.range_objs.ambient_time
	if local_clock:main.set_process(false)
	main.set_process_unhandled_input(false)
	main.ui.visible=false
	for node in [main.video,main.ui,main.sound]:
		if not is_instance_valid(node):continue
		if node==main.sound and not local_clock:continue
		disabled.append([node,node.process_mode])
		if node==main.sound:
			for source in node.find_children("*","",true,false):
				if source is AudioStreamPlayer or source is AudioStreamPlayer3D:
					muted.append([source,source.stream_paused])
					source.stream_paused=true
		node.process_mode=Node.PROCESS_MODE_DISABLED
	camera.set_process(false)
	camera.take_input=false
	camera.look_enabled=false
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	town.foley.bind_camera(camera,main.sound)
	body.start(town)
	_build_ui()
	active=true
	day=Game.tod!=Game.TimeOfDay.NIGHT
	if local_clock:light(true)
	print("V3 WALK-IN ready map=",town.plan.layout_hash," local_story=",local_clock," title=",main.lobby.title.active," cinema=",town._cinema)

func light(enable:bool)->void:
	day=enable
	Game.tod=Game.TimeOfDay.NOON if day else Game.TimeOfDay.NIGHT
	main.env_ctl.apply_tod(Game.tod)
	main.bunker.set_night(not day,main.env_ctl.base_exposure)
	if VolumeFX.current:VolumeFX.current.request_reset()

func choose(index:int)->void:
	if index<0 or index>6:return
	tracking=false
	body.eye_level=1.649
	chosen=index
	menu.hide()
	body.select(index)
	opened=true
	boot_counter=0
	dragging=false
	clean=false
	_update_view()
	town.request(camera.global_position,true)
	if VolumeFX.current:VolumeFX.current.request_reset()
	print("V3 WALK-IN chosen=",Pavement.ROUTES[index]," feet=",body.position," eye=",camera.global_position," FOV=",camera.fov," time=",cursor/60.," clock=",town._cinema)

func _pick()->void:
	free_walk()
	if menu.visible and chosen>=0:menu.hide()
	else:
		menu.show()
		_arrange()
		dragging=false
		playing=false

func lane_view(frame:float,initial:bool=false,legacy:bool=false)->bool:
	var pose:=Lane.view(body.routes[0],frame,legacy)
	var point:Vector2=pose.feet
	var old_hits:int=body.hits
	if initial:
		body.position=point
		body.old_key=Vector2i(-200,-200)
		if not body.allowed(point):return false
	else:
		# Follow the same collision volumes even when the editor seeks many
		# frames back. Absolute substeps avoid accumulating float error at X>2k.
		var origin:Vector2=body.position
		var sections:=maxi(1,ceili(origin.distance_to(point)/.14))
		var step:=.0
		for i in sections:
			var segment:=origin.lerp(point,float(i+1)/sections)
			step+=body.move(segment-body.position)
			if body.hits!=old_hits:return false
		if step>.00001 and playing and allow_input:town.foley.step(camera.global_position,step)
		if body.hits!=old_hits or body.position.distance_to(point)>.007:return false
	body.yaw=pose.yaw
	body.pitch=pose.pitch
	body.eye_level=pose.level
	lane_lens=pose.fov
	cursor=frame
	if home.has("wind") and main.range_objs:main.range_objs.ambient_time=frame/60.
	town.seek(cursor,false)
	Lens.apply(camera,{"xf":body.view(),"fov":lane_lens,"post":false})
	return true

func begin_lane()->void:
	if not local_clock:return
	choose(0)
	tracking=true
	clean=true
	rewind(float(Lane.FIRST))
	if not lane_view(cursor,true):
		choose(0)
		push_error("Gardens start is occupied")
		return
	playing=true
	town.request(camera.global_position,true)
	_update_view()
	print("V3 WALK-IN Gardens travelling start=",body.position," heading=",body.yaw)

func free_walk()->void:
	if not tracking:return
	tracking=false
	playing=false
	clean=false
	_update_view()
	print("V3 WALK-IN Gardens travelling stop=",body.position," time=",cursor/60.)

func rewind(frame:float)->void:
	if not local_clock:return
	cursor=clampf(frame,.0,1439.)
	if tracking:
		cursor=clampf(cursor,float(Lane.FIRST),float(Lane.LAST))
		if not lane_view(cursor,true):free_walk()
	town.seek(cursor,false)
	if home.has("wind") and main.range_objs:main.range_objs.ambient_time=cursor/60.
	if is_instance_valid(town.hero):town.hero.eclipse.visible=false
	if VolumeFX.current:VolumeFX.current.request_reset()

func _update_view()->void:
	if not active:return
	var visible_now:=not menu.visible and not clean
	for l in [title,status,instructions]:l.visible=visible_now
	if chosen<0 or menu.visible:return
	Lens.apply(camera,{"xf":body.view(),"fov":lane_lens if tracking else 77.,"post":false})
	if not visible_now:return
	var time_s:=cursor/60. if local_clock else float(town._cur)/60.
	var place:String=Pavement.TITLES[chosen] if ru else Pavement.EN[chosen]
	title.text=("%02d   /   %s"%[chosen+1,place]).to_upper()
	var sky:=("День" if day else "Ночь") if ru else ("Day" if day else "Night")
	var mode:=("Идёт" if playing else "Пауза") if ru else ("Play" if playing else "Paused")
	if time_s<.001:mode="Двор сквозь арку" if ru else "Courtyard through the arch"
	if not local_clock:mode="Наблюдение" if ru else "Live"
	status.text="%s   ·   %s   ·   %.2f s"%( [sky,mode,time_s] )
	if not local_clock:instructions.text="WASD   ·   Shift   ·   ПКМ   ·   Tab   ·   L   ·   H   ·   Esc" if ru else "WASD   ·   Shift   ·   RMB   ·   Tab   ·   L   ·   H   ·   Esc"

func advance(delta:float,dir:Vector2,fast:bool=false)->void:
	if tracking and dir.length_squared()>.0:free_walk()
	if tracking:
		if playing:
			var next:=minf(float(Lane.LAST),cursor+60.*delta)
			if not lane_view(next):
				print("V3 WALK-IN Gardens stopped at visible obstruction ",body.position)
				free_walk()
			elif next>=Lane.LAST:playing=false
		_update_view()
		return
	if local_clock and playing:
		cursor=minf(1439.,cursor+60.*delta)
		if home.has("wind") and main.range_objs:main.range_objs.ambient_time=cursor/60.
		if cursor>=1439.:playing=false
	var step:=Vector2(sin(body.yaw),cos(body.yaw))*dir.y+Vector2(cos(body.yaw),-sin(body.yaw))*dir.x
	var moved:=body.move(step.limit_length(1.)*delta*(5.2 if fast else 2.67))
	if moved>.0001:
		town.foley.step(camera.global_position,moved)
		route_log+=moved
		if route_log>5.:
			route_log=.0
			print("V3 WALK-IN travelled=",snappedf(body.travelled,.01)," mode=",Pavement.ROUTES[chosen]," feet=",body.position," stops=",body.hits)
	_update_view()

func _process(delta:float)->void:
	if not active or not allow_input:return
	if chosen<0 or menu.visible:
		_update_view()
		return
	if boot_counter<4:
		if town.blocks.waiting():return
		boot_counter+=1
	var input:=Vector2(float(Input.is_physical_key_pressed(KEY_D))-float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_W))-float(Input.is_physical_key_pressed(KEY_S)))
	advance(minf(delta,.17),input,Input.is_key_pressed(KEY_SHIFT))

func _input(e:InputEvent)->void:
	if not active:return
	if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_RIGHT:
		if e.pressed:free_walk()
		dragging=e.pressed and not menu.visible
		get_viewport().set_input_as_handled()
		return
	if e is InputEventMouseMotion and dragging:
		body.yaw+=e.relative.x*.0034
		body.pitch=clampf(body.pitch-e.relative.y*.0034,-1.34,1.34)
		_update_view()
		get_viewport().set_input_as_handled()
		return
	if not e is InputEventKey or not e.pressed or e.echo:return
	var key:int=e.physical_keycode if e.physical_keycode else e.keycode
	if key==KEY_V and local_clock:
		if tracking and cursor<Lane.LAST:free_walk()
		else:begin_lane()
	elif key>=KEY_1 and key<=KEY_7:choose(key-KEY_1)
	elif key==KEY_ESCAPE:leave()
	elif key==KEY_TAB:_pick()
	elif menu.visible and key in [KEY_ENTER,KEY_KP_ENTER]:choose(maxi(0,chosen))
	elif not menu.visible:
		match key:
			KEY_HOME:
				free_walk()
				playing=false
				rewind(.0)
				print("V3 WALK-IN restore sky=",day)
			KEY_L:light(not day)
			KEY_R:choose(chosen)
			KEY_H:clean=not clean
			KEY_ENTER,KEY_KP_ENTER:
				if local_clock:
					free_walk()
					rewind(720.)
					playing=true
					print("V3 WALK-IN scene begin @12 s")
			KEY_SPACE:
				if local_clock:
					if tracking and cursor>=Lane.LAST:rewind(float(Lane.FIRST))
					playing=not playing
			KEY_LEFT,KEY_RIGHT:
				playing=false
				rewind(cursor+(60. if e.shift_pressed else 1.)*(-1. if key==KEY_LEFT else 1.))
			_:return
	_update_view()
	get_viewport().set_input_as_handled()

func leave()->void:
	if not active:return
	active=false
	dragging=false
	town.foley.mute()
	town.foley.unbind_camera()
	if local_clock:town.seek(0.,false)
	if home.has("wind") and main.range_objs:main.range_objs.ambient_time=home.wind
	Game.tod=home.tod
	main.env_ctl.apply_tod(Game.tod)
	main.bunker.set_night(Game.tod==Game.TimeOfDay.NIGHT,main.env_ctl.base_exposure)
	camera.set_cine(home.cine)
	camera.global_transform=home.xf
	camera.set_look(home.yaw,home.pitch)
	camera.attributes=home.attr
	camera.fov=home.fov
	camera.target_fov=home.fov
	camera.take_input=home.take
	camera.look_enabled=home.look
	camera.set_process(home.cam)
	for r in disabled:
		if is_instance_valid(r[0]):r[0].process_mode=r[1]
	for r in muted:
		if is_instance_valid(r[0]):r[0].stream_paused=r[1]
	main.ui.visible=home.ui
	main.set_process(home.host)
	main.set_process_unhandled_input(home.events)
	Input.mouse_mode=home.mouse
	town.walker=null
	hide()
	if local_clock:main.lobby.title.present()
	main._update_mouse()
	print("V3 WALK-IN closed route=",chosen," travel=",body.travelled," blocked=",body.hits," film=",town._cinema," audio=",town.foley.started)
	queue_free()

extends "res://scripts/tools/salt_qa.gd"
## Runs from the real title, sends ordinary controls. No desktop input.
const FloorPlan:=preload("res://scripts/city_v3/salt_pavement.gd")
const Beat:=preload("res://scripts/city_v3/salt_cadence.gd")
var w:Node
var tap:AudioEffectCapture
var aux:=-1
var places:FileAccess
var snapshots:=0

func note(label:String)->void:
	var ear:Vector3=host.cam.global_position
	var ray:Vector3=-host.cam.global_basis.z
	var row:={"name":label,"eye":[ear.x,ear.y,ear.z],"axis":[ray.x,ray.y,ray.z],
		"fov":host.cam.fov,"time":town._cur/60.,"cinema":town._cinema,"blocks":town.blocks.report()}
	if w and is_instance_valid(w):
		row["walk"]={"travelled":w.body.travelled,"hits":w.body.hits,"feet":str(w.body.position),"local":w.local_clock}
	places.store_line(JSON.stringify(row,"",true,true))
	places.flush()
	snapshots+=1

func pin(label:String)->void:
	# Headless has no texture but it must still wait for the requested
	# address, including after a district unload. snap does so on GPU.
	if DisplayServer.get_name()=="headless":await town.settle(host.cam.global_position)
	await snap(label)
	if label not in ["title","districts","return_title"]:
		expect(town.plate_ready(host.cam.global_position) and town.blocks.visible_hash==town.blocks.attached_hash(),"loaded visible set "+label)
	note(label)

func audio_start()->void:
	aux=AudioServer.bus_count
	AudioServer.add_bus()
	AudioServer.set_bus_name(aux,"SaltWalkQA")
	tap=AudioEffectCapture.new()
	tap.buffer_length=12.
	AudioServer.add_bus_effect(aux,tap)
	town.foley.output("SaltWalkQA")

func audio_stop()->void:
	var audio:=tap.get_buffer(tap.get_frames_available())
	var bytes:=PackedByteArray()
	bytes.resize(audio.size()*4)
	var peak:=0.
	var balance:=0.
	for i in audio.size():
		var pair:=audio[i]
		peak=maxf(peak,maxf(absf(pair.x),absf(pair.y)))
		balance+=absf(pair.x-pair.y)
		bytes.encode_s16(i*4,clampi(roundi(pair.x*32767.),-32767,32767))
		bytes.encode_s16(i*4+2,clampi(roundi(pair.y*32767.),-32767,32767))
	var wave:=AudioStreamWAV.new()
	wave.mix_rate=roundi(AudioServer.get_mix_rate())
	wave.format=AudioStreamWAV.FORMAT_16_BITS
	wave.stereo=true
	wave.data=bytes
	expect(wave.save_to_wav(out.path_join("walk_stereo.wav"))==OK,"output buffered game bus")
	expect(town.foley.started>3 and peak>.002 and balance>.01,"spatial output not silent or mono")
	var file:=FileAccess.open(out.path_join("foley.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify({"sources":town.foley.log,"peak":peak,"difference":balance,
		"rate":wave.mix_rate,"samples":audio.size(),"discarded":tap.get_discarded_frames()},"  "))
	file.close()
	print("V3 LOCAL AUDIO active=",town.foley.started," simultaneous=",town.foley.peak," peak=",peak," lr=",balance," pairs=",audio.size()," dropped=",tap.get_discarded_frames())
	town.foley.output("Master")
	AudioServer.remove_bus(aux)

func enter()->bool:
	await frames(9)
	await pin("title")
	await key(KEY_F8)
	w=town.walker
	expect(is_instance_valid(w) and w.active and w.menu.visible and not town._cinema,"F8 district picker without cinema")
	if not bad.is_empty():return false
	w.allow_input=false
	await pin("districts")
	await key(KEY_1)
	await town.settle(host.cam.global_position)
	expect(w.chosen==0 and not w.menu.visible and w.day,"1 enters Gardens at noon")
	await pin("walk_ui")
	await key(KEY_H)
	expect(w.clean,"H clean view")
	return bad.is_empty()

func promenade(test_sound:bool=true)->void:
	for index in (1 if Args.has("walk_short") else 7):
		if index>0:
			await key(KEY_TAB)
			expect(w.menu.visible,"Tab district picker")
			await key(KEY_1+index)
			await key(KEY_H)
			await town.settle(host.cam.global_position)
		var r:Dictionary=w.body.routes[index]
		var name_id:String=FloorPlan.ROUTES[index]
		expect(w.chosen==index and not town._cinema,"walk outside cinema "+name_id)
		var from:Vector2=w.body.position
		expect(w.body.allowed(from),"spawn clear "+name_id)
		await pin(name_id+"_entrance")
		if index==6:
			w.advance(1.,Vector2(0,1),true)
			await pin("station_street")
			continue
		var distance:float=r.anchor.y-from.y
		var back:float=r.corner.y+r.step.y-from.y-.32
		var n:=ceili(back/.64)
		for j in n:
			w.advance(back/float(n)/5.2,Vector2(0.,1.),true)
			if j==int(n*.47):
				await pin(name_id+"_under")
				var here:Vector2=w.body.position
				var stopped:int=w.body.hits
				w.advance(.97,Vector2(1.,0.),true)
				expect(w.body.hits>stopped and w.body.position.x-here.x<2.1,"wall stops "+name_id)
				w.body.move(here-w.body.position)
			await tree.process_frame
		var delta:float=w.body.position.y-from.y
		expect(absf(delta-back)<.075,"continuous courtyard "+name_id+" "+str(delta)+"/"+str(back))
		w.body.yaw=PI-.91
		w.advance(.0,Vector2.ZERO)
		await pin(name_id+"_yard_angle")
		w.body.yaw=PI
		w.advance(.0,Vector2.ZERO)
		await pin(name_id+"_yard")
		for j in n:
			w.advance(back/float(n)/5.2,Vector2(0,1),true)
			await tree.process_frame
		expect(w.body.position.distance_to(from)<.106,"same doorway back "+name_id)
		w.body.yaw=.0
		w.advance(.0,Vector2.ZERO)
		await key(KEY_L)
		await pin(name_id+"_after_dark")
		await key(KEY_L)
		print("V3 PASSAGE ",name_id," distance=",back," crossed=",delta," hits=",w.body.hits," misses=",bad.size())
	if test_sound:
		await key(KEY_1)
		await key(KEY_H)
		await town.settle(host.cam.global_position)
		audio_start()
		await key(KEY_ENTER)
		expect(w.playing and not town._cinema,"Enter begins ordinary play")
		w.allow_input=true
		var t:=Time.get_ticks_msec()
		while w.cursor<1212. and Time.get_ticks_msec()-t<11000:
			await tree.process_frame
		w.allow_input=false
		await key(KEY_SPACE)
		expect(not w.playing and w.cursor>1150.,"Space pauses ordinary game")
		audio_stop()
		await pin("ordinary_after")
		await key(KEY_HOME)
		await pin("ordinary_restored")
		expect(town._cur==.0 and not town._cinema,"Home restores normal scene")

func run(main:Node)->void:
	host=main
	tree=host.get_tree()
	town=host.salt_city
	mode=Args.get_str("v3_qa","walkway")
	out=Args.get_str("out","")
	log=FileAccess.open(out.path_join("checks.ndjson"),FileAccess.WRITE)
	places=FileAccess.open(out.path_join("places.ndjson"),FileAccess.WRITE)
	expect(host.lobby.title.active and town.built and not town.failed and places!=null,"real normal menu")
	expect(preload("res://scripts/city_v3/salt_readiness.gd").new().verify(),"separate geometry and street clocks; stall and finite caps")
	if await enter():
		if mode=="districts":
			if Args.has("walk_tower"):await _tower()
			else:await _grades()
		else:
			if mode=="ordinary":await _gates()
			elif mode=="drive":
				if Args.has("walk_gallery"):await _gallery()
				elif Args.has("walk_profile"):await _performance()
				else:await _drive()
			else:await promenade()
			await key(KEY_ESCAPE)
			w=null
		await frames(3)
		expect(host.lobby.title.active and not is_instance_valid(town.walker) and host.cam.is_processing(),"walk closes to menu")
		await pin("return_title")
	places.close()
	log.close()
	print("V3 PEDESTRIAN checks=",checks," errors=",bad.size()," views=",snapshots," mode=",mode)
	tree.quit(0 if bad.is_empty() else 1)

func _pick_record(id:String,grade:int,from:Vector2)->Dictionary:
	var best:=INF
	var found:Dictionary={}
	for p in town.plan.parcels.lots:
		if p.station or p.id!=id or Beat.band(p.tag)!=grade:continue
		var point:=Vector2(p.p.x,-p.p.z)
		var value:=point.distance_squared_to(from)
		if value<best:
			best=value
			found=p
	return found

func _stand(p:Dictionary)->Vector2:
	var hands:=1. if p.angle==.0 else -1.
	var pos:=Vector2(p.p.x,p.front.y-hands*1.22)
	w.body.position=pos
	w.body.yaw=.0 if hands>0. else PI
	w.body.pitch=.103
	w.advance(.0,Vector2.ZERO)
	return pos

# Reproduce the actual walking and aerial lenses before looking at any
# material isolation. The separate QA-only shader exists for these frames
# only. The first and last view always use the stock material untouched.
# Only --walk_tower. Compact catalogue of the actual set pieces plus a
# narrow readback of the selected address, never recorded during a sweep.
func _tower_catalogue(p:Dictionary)->void:
	var court:=FileAccess.open(out.path_join("tower-courts.ndjson"),FileAccess.WRITE)
	var active:=0
	var large:=0
	var count:=0
	for b in town.plan.parcels.lots:
		if b.station or b.id!="D":continue
		count+=1
		var hdr:={"id":b.index,"h":b.h,"w":b.w,"d":b.d,"tag":b.tag,"location":str(b.p)}
		if b.terrace:
			large+=1
			var rig:RefCounted=b.terrace
			hdr["floors"]=rig.storeys
			hdr["facade"]=rig.variant
			hdr["size"]=[rig.nx,rig.nz]
			hdr["bounds"]=[rig.hw,rig.hd]
			hdr["levels"]=Array(rig.pads)
			if not rig.pads.is_empty():active+=1
		court.store_line(JSON.stringify(hdr,"",true,true))
	court.close()
	print("V3 TOWER sets=",large," all=",count," stepped=",active)
	expect(large>=1 and active>0 and p.terrace!=null,"D stepped sets identified")
	if p.terrace==null:return
	var file:=FileAccess.open(out.path_join("tower-solids.ndjson"),FileAccess.WRITE)
	var coarse:PackedFloat32Array=town.plan.parcels.shell_tiles[p.key].batches[0]
	var shell:=coarse.slice(int(p.slot)*20,int(p.end)*20)
	var n:=_store_cells(file,p,"shell",shell)
	var detail:Dictionary=town.blocks.daily[p.index].batches
	for k in detail:
		n+=_store_cells(file,p,"street",detail[k])
	var group:Array=town.blocks.shells.values()
	var focus:=AABB(p.p-Vector3(p.w*.5,1.,p.d*.5),Vector3(p.w,p.h+12.,p.d))
	for node in town.blocks.get_children():
		if not (node is MultiMeshInstance3D):continue
		if node.material_override!=town.blocks.skin or group.has(node.multimesh):continue
		if not node.get_aabb().intersects(focus):continue
		var cells:PackedFloat32Array=node.multimesh.buffer
		n+=_store_cells(file,p,"shared",cells)
	file.close()
	print("V3 TOWER tagged pieces=",n)
	expect(n>80,"authored silhouettes and terrace counts")

func _store_cells(fp:FileAccess,p:Dictionary,source:String,m:PackedFloat32Array)->int:
	var count:=0
	var home:Vector3=p.p
	for j in range(0,m.size(),20):
		if roundi(m[j+15]*255.)!=int(p.tag):continue
		var x:=m[j+3]-home.x
		var z:=m[j+11]-home.z
		if absf(x)>p.w*.5+2.8 or absf(z)>p.d*.5+3.:continue
		var mark:=m[j+16]
		var track:=(roundi(m[j+18])%128)>>2
		if mark>=.0 and track!=28 and track!=29 and track!=30:continue
		var tx:Vector3=Vector3(m[j],m[j+4],m[j+8])
		var ty:Vector3=Vector3(m[j+1],m[j+5],m[j+9])
		var tz:Vector3=Vector3(m[j+2],m[j+6],m[j+10])
		var packet:=[source,track,mark,x,z,m[j+17],tx.length(),ty.length(),tz.length(),
			tx.x,tx.y,tx.z,ty.x,ty.y,ty.z,tz.x,tz.y,tz.z,m[j+19],roundi(m[j+18])%4]
		fp.store_line(JSON.stringify(packet,"",true,true))
		count+=1
	return count

func _tower_sweep(aerial:bool)->void:
	if not Args.has("walk_tower_time"):return
	var label:="sky" if aerial else "feet"
	var fp:=FileAccess.open(out.path_join("tower-time-"+label+".ndjson"),FileAccess.WRITE)
	for run in 2:
		if aerial:desk.jump(895)
		else:w.rewind(895.)
		await town.settle(host.cam.global_position)
		await frames(19)
		await RenderingServer.frame_post_draw
		var last:=Time.get_ticks_usec()
		var values:=PackedFloat32Array()
		for j in range(895,1201):
			if aerial:desk.jump(j)
			else:w.rewind(float(j))
			await RenderingServer.frame_post_draw
			var now:=Time.get_ticks_usec()
			values.append((now-last)*.001)
			last=now
		var stats:=_stats(values)
		stats["ms"]=values
		stats["pass"]=run
		stats["first"]=895
		stats["end"]=1200
		stats["screen"]=str(host.get_viewport().get_texture().get_size())
		fp.store_line(JSON.stringify(stats))
		print("V3 TOWER PERF ",label," pass=",run," frames=",values.size()," p95=",stats.p95," FPS=",stats.fps)
	fp.close()

func _tower_probe(label:String)->void:
	await pin(label+"_1380")
	if not Args.has("walk_trace_tower"):return
	var skin:ShaderMaterial=town.blocks.skin
	var source:Shader=skin.shader
	var probe:=Shader.new()
	var uniforms:Dictionary={}
	for k in ["stone","grain_map","plaques","story_clock","night_ctl","flash","darkness"]:
		uniforms[k]=skin.get_shader_parameter(k)
	var code:=source.code
	expect(code.contains("position_w=origin+rel;") and code.contains("void vertex(){"),"probe hooks")
	code=code.replace("void vertex(){","uniform int isolate_layer=-1;\nvoid vertex(){")
	code=code.replace("VERTEX=inverse(transform)*rel;", """
		bool drop_layer=(cue==isolate_layer);
		if(isolate_layer==11 && (cue==24 || cue==25))drop_layer=true;
		if(isolate_layer==9 && (cue==22 || cue==23))drop_layer=true;
		if(isolate_layer==3 && cue==14)drop_layer=true;
		if(drop_layer)rel=vec3(0.);
		VERTEX=inverse(transform)*rel;
	""")
	probe.code=code
	skin.shader=probe
	for k in uniforms:skin.set_shader_parameter(k,uniforms[k])
	for group in [-1,12,9,1,11,2,3,28,29]:
		skin.set_shader_parameter("isolate_layer",group)
		await pin(label+"_probe_"+str(group))
	skin.shader=source
	for k in uniforms:skin.set_shader_parameter(k,uniforms[k])
	await pin(label+"_restored")

func _tower()->void:
	var r:Dictionary=w.body.routes[3]
	expect(r.id=="D","D district address")
	await key(KEY_4)
	await key(KEY_H)
	var p:=_pick_record(r.id,3,r.anchor)
	var pos:=_stand(p)
	w.rewind(540.)
	await pin("D_g3_0540")
	expect(w.body.allowed(pos) and town.blocks.handles.has(p.index),"tower loaded on foot")
	var record:={"index":p.index,"anchor":str(p.p),"w":p.w,"h":p.h,"d":p.d,"rect":str(p.rect),
		"tag":p.tag,"angle":p.angle,"view":str(pos),"near":town.blocks.report()}
	var file:=FileAccess.open(out.path_join("tower.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify(record,"  ",true,true))
	file.close()
	print("V3 TOWER sample=",record)
	_tower_catalogue(p)
	for f in [1009,1062,1134]:
		w.rewind(float(f))
		await pin("D_g3_%04d"%f)
	w.rewind(1380.)
	await _tower_probe("D_g3")
	await _tower_sweep(false)
	w.rewind(540.)
	await pin("D_g3_0540_return")
	await key(KEY_ESCAPE)
	w=null
	await frames(5)
	await key(KEY_F10)
	desk=town.director
	expect(is_instance_valid(desk) and desk.has_started,"switch to cinema")
	await key(KEY_H)
	desk.orbiting=true
	desk.focus=4
	var terrain:Vector3=p.p
	desk.point=terrain+Vector3.UP*minf(8.,p.h*.52)
	desk.pitch=.735
	desk.yaw=.29
	desk.distance=347.
	desk.zoom=59.
	for f in [540,960,1062,1134]:
		desk.jump(f)
		await pin("D_sky_%04d"%f)
	desk.jump(1380)
	await _tower_probe("D_sky")
	await _tower_sweep(true)
	desk.jump(540)
	await pin("D_sky_0540_return")
	desk.distance=81.29
	desk.yaw=-.514
	desk.pitch=.634
	desk.zoom=67.
	for f in [540,1012,1078,1380]:
		desk.jump(f)
		await pin("D_oblique_%04d"%f)
	desk.pitch=1.469
	desk.yaw=.0
	desk.distance=129.
	for f in [540,1380]:
		desk.jump(f)
		await pin("D_plan_%04d"%f)
	await key(KEY_ESCAPE)
	desk=null
	await frames(4)
	expect(host.lobby.title.active,"back from tower")

func _grades()->void:
	var lots:Dictionary={}
	var cases:=FileAccess.open(out.path_join("addresses.ndjson"),FileAccess.WRITE)
	for index in 6:
		var given:Dictionary=w.body.routes[index]
		await key(KEY_1+index)
		await key(KEY_H)
		lots[given.id]=[]
		for band in 4:
			var p:=_pick_record(given.id,band,given.anchor)
			var pos:=_stand(p)
			await town.settle(host.cam.global_position)
			var token:=String(given.id)+"_g"+str(band)
			var cue:=Beat.start(p.tag)
			var during:=roundi((cue+.856)*60.)
			expect(w.body.allowed(pos) and town.blocks.handles.has(p.index),"near and clear "+token)
			cases.store_line(JSON.stringify({"id":given.id,"class":band,"address":p.index,"p":str(p.p),"width":p.w,"depth":p.d,
				"tag":p.tag,"cue":cue,"t":during,"view":"ordinary","pos":str(pos)}))
			lots[given.id].append(p)
			for value in [540,during,1380,540]:
				w.rewind(float(value))
				var label:=token+"_%04d"%value
				if FileAccess.file_exists(out.path_join(label+".png")):label+="_return"
				await pin(label)
				expect(not town._cinema and absf(town._cur-value)<.0001 and town.blocks.handles.has(p.index),"pose "+label)
			print("V3 ADDRESS district=",given.id," grade=",band," tag=",p.tag," cue=",cue," awake=",town.blocks.handles.has(p.index)," index=",p.index)
	cases.close()
	var route_list:Array=w.body.routes
	var prior:=int(town.blocks.restores)
	for r in route_list.slice(0,6):
		var subj:Dictionary=lots[r.id][3]
		_stand(subj)
		w.rewind(1380.)
		await pin(r.id+"_g3_reloaded")
		expect(town.blocks.handles.has(subj.index),"reloaded "+r.id)
	expect(town.blocks.restores>prior,"stream out and reload")
	await key(KEY_ESCAPE)
	w=null
	await frames(5)
	await key(KEY_F10)
	desk=town.director
	expect(is_instance_valid(desk) and desk.has_started,"switch to cinema")
	await key(KEY_H)
	desk.orbiting=true
	desk.focus=4
	for r in route_list.slice(0,6):
		var p:Dictionary=lots[r.id][3]
		var terrain:Vector3=p.p
		desk.point=terrain+Vector3.UP*minf(8.,p.h*.52)
		desk.pitch=.735
		desk.yaw=.29
		desk.distance=347. if r.id in ["B","D","F"] else 267.
		desk.zoom=59.
		for frame in [540,960,1380,540]:
			desk.jump(frame)
			var label:=String(r.id)+"_sky_%04d"%frame
			if FileAccess.file_exists(out.path_join(label+".png")):label+="_return"
			await pin(label)
			expect(town._cinema and town._cur==frame,"aerial "+label)
		desk.point=p.p+Vector3.UP*2.35
		desk.yaw=.0 if p.angle==.0 else PI
		desk.pitch=.0
		desk.distance=absf(p.front.y+p.p.z)+1.22
		desk.zoom=77.
		for frame in [540,1380]:
			desk.jump(frame)
			await pin(String(r.id)+"_film_%04d"%frame)
		print("V3 SKY group=",r.id," camera=",desk.current_camera()," clock=",town._cur," bodies=",town.blocks.report())
	await key(KEY_ESCAPE)
	desk=null
	await frames(4)
	expect(host.lobby.title.active,"back from aerial")

func _door_test(p:Dictionary,frame:int,label:String,blocked:bool)->void:
	var hand:=1. if p.angle==.0 else -1.
	var front:=Vector2(p.p.x,-p.p.z-hand*p.d*.5)
	var from:=front-Vector2(0.,hand*4.52)
	w.body.position=from
	w.body.yaw=.0 if hand>0. else PI
	w.body.pitch=.0
	w.rewind(float(frame))
	w.advance(.0,Vector2.ZERO)
	await pin(label+"_view")
	var start_hits:int=w.body.hits
	var walked:=.0
	for j in 35:
		walked+=w.body.move(Vector2(.0,hand*.217))
		w.advance(.0,Vector2.ZERO)
		await tree.process_frame
	var steps:int=w.body.hits-start_hits
	var stop:float=hand*(front.y-w.body.position.y)
	var clearance:=Beat.clear_height(p.tag,float(frame)/60.)
	expect(Beat.blocked(p.tag,float(frame)/60.)==blocked,label+" consistent visible gate")
	if blocked:expect(stop>1.47 and stop<1.84 and steps>0,label+" stopped at placed threshold "+str(stop))
	else:expect(stop< -2.72 and steps==0,label+" continuous opening "+str(stop))
	await pin(label+"_feet")
	var retreat:float=w.body.move(from-w.body.position)
	expect(w.body.position.distance_to(from)<.086,label+" retreat")
	print("V3 GATE label=",label," id=",p.index," tag=",p.tag," f=",frame," lower=",clearance," inside=", -stop," travel=",walked," contacts=",steps," back=",retreat)

func _gates()->void:
	var r:Dictionary=w.body.routes[0]
	var p:=_pick_record("A",3,r.anchor)
	var weak:=_pick_record("A",1,r.anchor)
	expect(Vector2(p.p.x,-p.p.z).distance_to(r.anchor)<.1,"same Gardens address")
	var t:=Beat.start(p.tag)
	var f0:=floori((t+.79)*60.)
	var f1:=ceili((t+1.31)*60.)
	await _door_test(p,540,"arch_before",false)
	await _door_test(p,f0,"arch_early",false)
	await _door_test(p,f1,"arch_late",true)
	await _door_test(p,1200,"arch_after",true)
	await key(KEY_HOME)
	await _door_test(p,0,"arch_home",false)
	await _door_test(weak,1200,"light_after",false)
	await _door_test(p,1380,"strong_after",true)
	await _door_test(p,540,"arch_rewind",false)
	w.body.position=Vector2(p.p.x,-p.p.z)
	w.body.yaw=PI
	w.rewind(540.)
	w.advance(.0,Vector2.ZERO)
	await pin("inside_before")
	w.rewind(1200.)
	w.advance(.0,Vector2.ZERO)
	await pin("inside_after")
	var blocked:int=w.body.hits
	var distance:float=p.d*.5+3.29
	var inside_advance:float=w.body.move(Vector2(.0,-distance))
	expect(w.body.hits>blocked and inside_advance<p.d*.5+.32,"no reverse clipping through blocked lintel")
	w.body.yaw=.0
	w.advance(.0,Vector2.ZERO)
	var rear:float=-p.p.z+p.d*.5+2.32
	var count:=0
	while w.body.position.y<rear and count<430:
		w.advance(.044,Vector2(0.,1.),true)
		count+=1
		await tree.process_frame
	expect(w.body.position.y>=rear,"occupant exits through the courtyard")
	await pin("inside_safe_yard")
	# Straddle the lip at the instant it becomes occupied. Resolve outward
	# under the same rules as a regular step; re-entry is still blocked.
	w.rewind(540.)
	var lip:=Vector2(p.p.x,-p.p.z-p.d*.5-.43-.19)
	w.body.position=lip
	w.body.yaw=.0
	w.advance(.0,Vector2.ZERO)
	var count_safe:int=w.body.escapes
	await pin("lip_before")
	w.rewind(1200.)
	w.advance(.0,Vector2.ZERO)
	var same:Vector2=w.body.position
	expect(w.body.escapes==count_safe+1 and w.body.position.y<lip.y-.96 and w.body.allowed(w.body.position),"clear occupied threshold toward the street")
	await pin("lip_safe")
	expect(w.body.move(Vector2(.0,1.92))<.28,"cannot step back into fallen lip")
	expect(w.body.move(Vector2(.0,-1.89))>1.82,"free to back away after recovery")
	w.rewind(540.)
	w.body.position=lip
	w.advance(.0,Vector2.ZERO)
	w.rewind(1200.)
	w.advance(.0,Vector2.ZERO)
	expect(w.body.position.distance_to(same)<.006,"threshold recovery repeats")
	await key(KEY_3)
	await town.settle(host.cam.global_position)
	expect(not town.blocks.handles.has(p.index),"original address unloaded")
	await key(KEY_1)
	await key(KEY_H)
	await town.settle(host.cam.global_position)
	expect(town.blocks.handles.has(p.index),"original address reloaded")
	await _door_test(p,1200,"arch_reloaded",true)
	await _door_test(p,540,"arch_return",false)

func _gate_measure()->void:
	var eye:Vector3=host.cam.global_position
	for mark:Vector4 in town.plan.neighbourhood.light_marks:
		var old:=Vector3(mark.x,eye.y,-mark.y)
		if old.distance_squared_to(eye)>14.*14.:continue
		var point:=Vector3(mark.z,eye.y,-mark.w)
		var inverse:Transform3D=host.cam.global_transform.affine_inverse()
		var a:=inverse*old
		var b:=inverse*point
		if a.z>-.02:continue
		var pixels:float=(960. if host.cam.keep_aspect==Camera3D.KEEP_WIDTH else 540.)/tan(deg_to_rad(host.cam.fov*.5))
		print("V3 POST keep_width=",host.cam.keep_aspect==Camera3D.KEEP_WIDTH," source_projection=",host.cam.unproject_position(old)," new_projection=",host.cam.unproject_position(point)," behind=",host.cam.is_position_behind(point))
		print("V3 POST old=",old," new=",point," projected_px=",960.+pixels*a.x/(-a.z),
			" new_px=",960.+pixels*b.x/(-b.z) if b.z<-.02 else -1.," near_m=",old.distance_to(eye)," now_m=",point.distance_to(eye))

func _anchors()->void:
	# Prop provenance at the 105 reference pose. A tiny strip looked like
	# it came from the car. Log the old scored point, not just its tint.
	for k in town.blocks.handles:
		var kit=town.blocks.daily[k]
		for shape_id in kit.batches:
			var data:PackedFloat32Array=kit.batches[shape_id]
			for i in range(0,data.size(),20):
				var center:=Vector3(data[i+3],data[i+7],data[i+11])
				if center.distance_squared_to(host.cam.global_position)>38.*38.:continue
				var code:=int(roundf(255.*data[i+15]))
				var track_id:=int(fposmod(data[i+18],128.)/4.)
				var old:=center
				var fleck:=fposmod(data[i+19],1.)
				var col:=Vector3(data[i+12],data[i+13],data[i+14])
				var xb:=Vector3(data[i],data[i+4],data[i+8])
				var yb:=Vector3(data[i+1],data[i+5],data[i+9])
				var zb:=Vector3(data[i+2],data[i+6],data[i+10])
				if track_id in [3,14,21]:
					old+=Vector3(cos(fleck*31.4)*(1.43+fleck*2.7),.135-data[i+17]+fleck*.096,sin(fleck*31.4)*3.11)
				elif track_id==8:
					old+=Vector3(-sin(1.518)*data[i+17],(cos(1.518)-1.)*data[i+17]+.087,0.)
				elif track_id!=13 and int(data[i+19])!=23:continue
				if host.cam.is_position_behind(old):continue
				var screen:Vector2=host.cam.unproject_position(old)
				var green:=screen.distance_to(Vector2(752.,613.))<60.
				var beside:=screen.distance_to(Vector2(1178.,651.))<53.
				if not green and not beside and int(data[i+19])!=23:continue
				if int(data[i+19])==23 and not Rect2(300,300,900,500).has_point(screen):continue
				print("V3 PROP screen=",screen," lot=",k," id=",track_id," shape=",shape_id," mat=",int(data[i+19])," color=",col," old=",old," original=",center," size=",Vector3(xb.length(),yb.length(),zb.length())," tag=",code)

func _cars()->void:
	var positions:=[]
	var styles:={}
	var ref:Vector3=host.cam.global_position
	for k in town.blocks.handles:
		var kit=town.blocks.daily[k]
		for shape_id in kit.batches:
			if shape_id<14 or shape_id>17:continue
			var data:PackedFloat32Array=kit.batches[shape_id]
			for i in range(0,data.size(),20):
				var center:=Vector3(data[i+3],data[i+7],data[i+11])
				var at:=Vector2(center.x,-center.z)
				var grade:=int(roundf(255.*data[i+15]))/64
				var distance:=center.distance_to(ref)
				if distance<43.:
					print("V3 YARD CAR id=",k," center=",center," model=",shape_id-14," grade=",grade," rgb=",Vector3(data[i+12],data[i+13],data[i+14]))
				positions.append([distance,at,grade,shape_id-14,k])
	positions.sort_custom(func(a,b):return a[0]<b[0])
	var seen_heavy:=false
	for car in positions:
		var shape:int=car[3]
		if styles.has(shape) and (seen_heavy or int(car[2])<3):continue
		var at:Vector2=car[1]
		var point:=at+Vector2(-4.37,-2.841)
		var found:=false
		for off:Vector2 in [Vector2(-4.37,-2.841),Vector2(-4.74,2.77),Vector2(4.34,2.91),Vector2(4.61,-2.57)]:
			w.body.position=at+off
			w.body.old_key=Vector2i(-200,-200)
			if not w.body.allowed(w.body.position):continue
			var open:=true
			for i in 6:
				if not w.body.allowed(at+off*(.446+.1*i)):open=false
			if open:
				point=at+off
				found=true
				break
		if not found:continue
		var dir:=at-point
		w.body.yaw=atan2(dir.x,dir.y)
		w.body.pitch=-.205
		w.body.eye_level=1.493
		w.lane_lens=52.
		for phase:int in [540,1360,540]:
			var stem:="vehicle_%d_%d_%04d"%[shape,car[4],phase]
			if phase==540 and styles.has("seen"+stem):stem+="_return"
			styles["seen"+stem]=true
			w.cursor=float(phase)
			town.seek(w.cursor,false)
			w._update_view()
			await pin(stem)
		styles[shape]=true
		if int(car[2])>=3:seen_heavy=true
		if styles.has(0) and styles.has(1) and styles.has(2) and styles.has(3) and seen_heavy:break
	expect(seen_heavy,"strong artistic car state sampled")
	for i in 4:expect(styles.has(i),"car profile "+str(i))

func _gallery()->void:
	w.playing=false
	for k:int in [0,406,820]:
		var f:=540+k
		expect(w.lane_view(float(f),true,true),"old camera accessible "+str(k))
		await pin("same_%06d"%k)
		if k==0:_gate_measure()
	await key(KEY_V)
	expect(w.tracking and w.playing and w.clean,"visible V choice enters clean lane")
	await key(KEY_SPACE)
	expect(w.tracking and not w.playing,"pause V")
	var hits:int=w.body.hits
	var begun:float=w.body.travelled
	var shots:=[0,136,246,300,318,326,337,350,362,380,394,406,426,460,492,538,540,647,739,820,839]
	for k:int in shots:
		expect(w.lane_view(540.+k,false),"continuous unobstructed "+str(k))
		await pin("lane_%06d"%k)
		if k==820 and DisplayServer.get_name()!="headless":_anchors()
	var meters:float=w.body.travelled-begun
	expect(w.body.hits==hits and meters>31.,"new lane has no intersections")
	print("V3 GARDENS length=",meters," stopped=",w.body.hits-hits)
	for k:int in [820,406,0]:
		expect(w.lane_view(540.+k,false),"reverse path "+str(k))
		await pin("lane_%06d_return"%k)
	await key(KEY_TAB)
	await key(KEY_4)
	await town.settle(host.cam.global_position)
	await key(KEY_V)
	await key(KEY_SPACE)
	expect(w.lane_view(1360.,true),"reloaded courtyard")
	await pin("lane_000820_reloaded")
	await _cars()
	await key(KEY_HOME)
	expect(not w.tracking and not w.playing and is_zero_approx(w.cursor),"Home releases V rail")
	await key(KEY_1)
	await key(KEY_H)
	await pin("free_again")

func _performance()->void:
	var file:=FileAccess.open(out.path_join("walk-timings.csv"),FileAccess.WRITE)
	if not file:
		expect(false,"frame-time output")
		return
	file.store_line("pass,world_frame,ms,x,s,models,settled,draw_calls,primitives")
	for loop_id in 2:
		await key(KEY_V)
		expect(w.tracking and w.playing,"play V for profile")
		await town.settle(host.cam.global_position)
		await frames(9)
		var start:=Time.get_ticks_usec()
		var last:=start
		var n:=0
		var hits:int=w.body.hits
		var distance:float=w.body.travelled
		w.allow_input=true
		while w.tracking and w.playing and Time.get_ticks_usec()-start<34000000:
			await tree.process_frame
			var now:=Time.get_ticks_usec()
			var point:Vector2=w.body.position
			file.store_line("%d,%.4f,%.4f,%.4f,%.4f,%d,%d,%d,%d"%[loop_id,w.cursor,(now-last)*.001,point.x,point.y,town.blocks.handles.size(),
				int(not town.blocks.waiting()),int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
				int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))])
			n+=1
			last=now
		w.allow_input=false
		file.flush()
		print("V3 WALK PROFILE pass=",loop_id," wall_ms=",(last-start)*.001," frames=",n," end=",w.cursor," distance=",w.body.travelled-distance," contacts=",w.body.hits-hits)
		expect(w.tracking and w.cursor>=1379. and w.body.hits==hits and n>0,"full playable V path")
		await pin("profile_end_"+str(loop_id))
	file.close()

func _drive()->void:
	# A real continuous player-camera track down the lane beside the sampled
	# home. Same eye, heading and lane throughout. No cuts or invisible resets.
	const Writer:=preload("res://scripts/city_v3/salt_capture.gd")
	var write:=Writer.new()
	var id:=Time.get_datetime_string_from_system().replace(":","")
	write.root=out.path_join("Renders").path_join("Arcade_"+id)
	write.tree=tree
	write.spatial=town.foley
	expect(DirAccess.make_dir_recursive_absolute(write.root)==OK,"unique walk plates")
	var table:=FileAccess.open(write.root.path_join("frames.csv"),FileAccess.WRITE)
	if not table:
		expect(false,"drive manifest")
		return
	table.store_line("frame,file,world_frame,camera,master_sample,source_sample,seed,layout,eye_x,eye_y,eye_z,fov,near_ids")
	var start:int=Args.get_int("walk_lo",540)
	var finish:int=Args.get_int("walk_hi",1380)
	if start<540 or finish>1380 or finish<start+2:
		expect(false,"range outside authored route")
		return
	var count:=finish-start
	await key(KEY_V)
	expect(w.tracking and w.playing and w.clean,"ordinary V enables travelling")
	await key(KEY_SPACE)
	expect(not w.playing,"freeze between offline frames")
	expect(w.lane_view(float(start),true),"lane start on the pavement")
	await town.settle(host.cam.global_position)
	await frames(9)
	expect(w.clean and w.body.allowed(w.body.position) and not town._cinema,"clean live lane at eye level")
	var stopped:int=w.body.hits
	var t:=Time.get_ticks_msec()
	for j in count:
		while write.pending.size()>=4:await write._drain()
		if write.error!="":break
		var f:=start+j
		if not w.lane_view(float(f),false) or w.body.hits!=stopped:
			print("V3 DRIVE obstruction at ",f," point=",w.body.position)
			write.error="blocked"
			break
		if host.range_objs and "ambient_time" in host.range_objs:host.range_objs.ambient_time=f/60.
		var eye:Vector3=host.cam.global_position
		await town.settle(eye)
		await RenderingServer.frame_post_draw
		if not town.plate_ready(eye) or town.blocks.attached_hash()!=town.blocks.visible_hash:
			write.error="unsettled address at "+str(f)
			break
		var img:Image=host.get_viewport().get_texture().get_image()
		if j==0 or j%60==0:
			print("V3 DRIVE frame=",j,"/",count," world=",f," size=",img.get_size()," walk=",w.body.position," secs=",(Time.get_ticks_msec()-t)*.001)
			table.flush()
		var filename:="salt_%06d.png"%j
		var plate:=Writer.Plate.new()
		plate.id=WorkerThreadPool.add_task(plate.write.bind(img,write.root.path_join(filename)),true,"Street picture")
		write.pending.append(plate)
		write.paths.append(host.cam.global_transform)
		table.store_line("%d,%s,%d,foot,%d,%d,7319,%d,%.5f,%.5f,%.5f,%.4f,%d"%[j,filename,f,j*800,f*800,town.plan.layout_hash,eye.x,eye.y,eye.z,host.cam.fov,town.blocks.visible_hash])
	while not write.pending.is_empty():await write._drain()
	table.close()
	expect(write.error=="" and write.done==count,"continuous PNG lane "+str(write.done))
	var track:=load("res://assets/audio/salt_v3/street.wav") as AudioStreamWAV
	if write.error=="":
		expect(await write._audio(track,start,finish,1),"spatial street mix at each recorded eye")
	var dims:Vector2i=host.get_viewport().get_texture().get_image().get_size()
	var report:={"frames":write.done,"ok":bad.is_empty(),"reason":write.error,"mix":"walk","fps":60,"size":[dims.x,dims.y],
		"samples":write.done*800,"rate":48000,"first":start,"last_exclusive":finish,"seconds":(Time.get_ticks_msec()-t)*.001,
		"near":town.blocks.report(),"cut_count":0,"collisions":w.body.hits-stopped}
	write._json("result.json",report)
	print("V3 DRIVE END ",report)

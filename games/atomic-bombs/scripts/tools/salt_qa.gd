extends RefCounted
## Always enter through the real menu. No preferences, desktop input or external renderer.
const Lens:=preload("res://scripts/city_v3/salt_lens.gd")
var host:Node
var town:Node
var desk:Node
var tree:SceneTree
var out:String
var checks:=0
var bad:Array=[]
var log:FileAccess
var mode:=""

func expect(ok:bool,what:String)->void:
	checks+=1
	if not ok:
		bad.append(what)
		print("FAIL V3 ",what)
	log.store_line(JSON.stringify({"ok":ok,"check":what}))
	log.flush()

func frames(n:int)->void:
	for j in n:await tree.process_frame

func key(code:Key,ctrl:=false,shift:=false)->void:
	var e:=InputEventKey.new()
	e.keycode=code
	e.pressed=true
	e.ctrl_pressed=ctrl
	e.shift_pressed=shift
	host.get_viewport().push_input(e)
	e=e.duplicate() as InputEventKey
	e.pressed=false
	host.get_viewport().push_input(e)
	await tree.process_frame

func snap(label:String)->void:
	if DisplayServer.get_name()=="headless":return
	await town.settle(host.cam.global_position)
	await frames(9)
	await RenderingServer.frame_post_draw
	var img:=host.get_viewport().get_texture().get_image()
	expect(img.save_png(out.path_join(label+".png"))==OK,"saved "+label+" "+str(img.get_size()))

func mapping()->Array:
	var ids:Array=[]
	for i in 1440:ids.append(Lens.cut_at(desk.edit.cuts,i))
	return ids

func test_ui()->void:
	await snap("desk")
	await key(KEY_T)
	expect(desk.frame==960 and desk.current_camera()==6 and not desk.running,"matched cut #960")
	var state:Array=town.hero.fingerprint()
	await key(KEY_H)
	await snap("lamp")
	await key(KEY_F1)
	await snap("post")
	await key(KEY_F3)
	await snap("street")
	await key(KEY_F5)
	await snap("roof")
	await key(KEY_F8)
	await snap("overhead")
	expect(town.hero.fingerprint()==state and desk.frame==960 and not desk.panel.visible,"views retain world frame")
	await key(KEY_H)
	await key(KEY_F)
	expect(desk.orbiting and desk.focus==0,"station orbit")
	var eye:Transform3D=host.cam.global_transform
	for i in 24:
		desk.yaw+=TAU/24.
		desk.sample(960.)
		await tree.process_frame
	expect(eye.is_equal_approx(host.cam.global_transform) and town.hero.fingerprint()==state and desk.frame==960,"pause full orbit without time drift")
	await key(KEY_F)
	expect(desk.orbiting and desk.focus==1,"cloud lock")
	expect(is_equal_approx(host.range_objs.ambient_time,16.),"wires, shrubs and beacons also freeze at 960")
	await key(KEY_K)
	await key(KEY_RIGHT)
	await key(KEY_F)
	desk.orbit(2)
	await key(KEY_K)
	expect(desk.edit.keys.size()==2 and desk.current_camera()==11,"two custom camera keys")
	await key(KEY_Z,true)
	await key(KEY_Z,true)
	await key(KEY_TAB)
	expect(desk.edit.epic and desk.frame==0 and desk.current_camera()==8,"epic montage")
	await key(KEY_H)
	for f in [91,360,625,799,959,1270]:
		desk.jump(f)
		await snap("epic_%04d"%f)
	await key(KEY_H)
	desk.jump(960)
	await key(KEY_F1)
	await key(KEY_X)
	var selected:=mapping()
	await key(KEY_S,true)
	expect(FileAccess.file_exists(desk.edit.recent_file),"edit stored")
	await key(KEY_DELETE)
	expect(mapping()!=selected,"remove cut")
	await key(KEY_L,true)
	expect(mapping()==selected,"reload all 1440 camera addresses")
	var corrupt:Dictionary=desk.edit.pack()
	corrupt.cuts[1].f=0
	expect(not desk.edit.restore(corrupt) and mapping()==selected,"reject overlapping edit")
	desk.jump(540)
	desk.orbit(2)
	await key(KEY_K)
	desk.jump(690)
	desk.orbit(1)
	await key(KEY_K)
	desk.jump(615)
	var midpoint:Vector3=host.cam.global_position
	desk.jump(540)
	var start:Vector3=host.cam.global_position
	desk.jump(690)
	var end:Vector3=host.cam.global_position
	expect((start+end).distance_to(2.*midpoint)<.009 and start.distance_to(end)>10.,"smooth camera midpoint")
	await key(KEY_S,true)
	await key(KEY_L,true)
	expect(desk.edit.keys.size()==2,"round trip quaternion keys")
	var wrong:Dictionary=desk.edit.pack()
	wrong.cuts[1].cam=3.35
	expect(not desk.edit.restore(wrong),"reject fractional camera id")
	wrong=desk.edit.pack()
	wrong["keys"][0].focus=["error",0,0]
	expect(not desk.edit.restore(wrong),"reject invalid focus")
	await key(KEY_L,true,true)
	expect(desk.edit.keys.is_empty() and mapping()==selected,"open an older copy")
	await key(KEY_L,true)
	expect(desk.edit.keys.size()==2,"return to latest copy")
	var t0:=Time.get_ticks_msec()
	for i in 3:await key(KEY_M)
	expect(desk.edit.divisor==10,"0.1x")
	desk.jump(601)
	await key(KEY_SPACE)
	t0=Time.get_ticks_msec()
	while Time.get_ticks_msec()-t0<620:await tree.process_frame
	await key(KEY_SPACE)
	expect(not desk.running and desk.frame>=603 and desk.frame<=609,"slow preview advances 6 frames per second")
	await key(KEY_M)
	await key(KEY_I)
	desk.jump(705)
	await key(KEY_O)
	expect(desk.edit.last==706 and desk.edit.first>601,"In/Out frame precision")
	await key(KEY_BACKSPACE,true)
	expect(desk.edit.first==0 and desk.edit.last==1440,"restore all frames")
	await key(KEY_TAB)
	expect(not desk.edit.epic and desk.edit.keys.size()==0,"non-destructive variants")
	await test_audio()
	await test_repeat()
	await snap("desk_after")

func test_audio()->void:
	var tap:AudioEffectCapture=desk.capture_bus
	if not tap:
		expect(false,"programme bus")
		return
	var rate:=int(AudioServer.get_mix_rate())
	var pcm:AudioStreamWAV=desk.player.stream
	expect(pcm and pcm.stereo and pcm.mix_rate==48000 and pcm.format==AudioStreamWAV.FORMAT_16_BITS and pcm.data.size()==4608000,"runtime PCM16 48 kHz stereo")
	desk.jump(927)
	tap.clear_buffer()
	await key(KEY_SPACE)
	var start:=Time.get_ticks_msec()
	while Time.get_ticks_msec()-start<1160:await tree.process_frame
	await key(KEY_SPACE)
	var n:=tap.get_frames_available()
	var a:=tap.get_buffer(n)
	var peak:=0.
	var stereo:=0.
	var packed:=PackedVector2Array()
	for s in a:
		peak=maxf(peak,maxf(absf(s.x),absf(s.y)))
		stereo+=absf(s.x-s.y)
		packed.append(s)
	var fp:=FileAccess.open(out.path_join("runtime_"+str(rate)+"_f927.f32"),FileAccess.WRITE)
	fp.store_buffer(packed.to_byte_array())
	fp.close()
	print("V3 CAPTURE rate=",rate," n=",n," peak=",peak," side=",stereo/maxi(n,1))
	expect(n>rate*.74 and peak>.035 and peak<=1.05 and stereo/maxi(n,1)>.0001,"non-silent stereo from programme bus")
	await tree.create_timer(.19).timeout
	tap.clear_buffer()
	await tree.create_timer(.22).timeout
	var silent:=tap.get_buffer(tap.get_frames_available())
	var residual:=0.
	for s in silent:residual=maxf(residual,s.length())
	expect(residual<.0002,"pause is silent")

func test_repeat()->void:
	var signatures:Dictionary={}
	var rss0:=OS.get_static_memory_usage()
	var rss1:=rss0
	var ok:=true
	for i in 20:
		for f in [0,617,719,753,869,875,899,900,930,959,960,990,1200,1439,960,389]:
			desk.jump(f)
			var stamp:Array=town.hero.fingerprint()+[str(host.cam.global_transform),town.paint.get_shader_parameter("lights")]
			if signatures.has(f) and signatures[f]!=stamp:ok=false
			signatures[f]=stamp
		desk.jump(960)
		await frames(2)
		if i==5:rss1=OS.get_static_memory_usage()
	var mem_delta:float=float(OS.get_static_memory_usage()-rss1)/1048576.
	print("V3 REPEAT 20x stamps=",signatures.size()," static warm drift MiB=",mem_delta," total MiB=",float(OS.get_static_memory_usage()-rss0)/1048576.)
	expect(ok,"20 repeat seek passes: actor, lights, camera and market")
	expect(mem_delta<96.,"static warm memory drift below 96 MiB")

func _stats(raw:PackedFloat32Array)->Dictionary:
	var n:=raw.size()
	var total:=.0
	var spikes:=0
	var a:=raw.duplicate()
	a.sort()
	for v in a:
		total+=v
		if v>50.:spikes+=1
	return {"n":n,"fps":1000.*n/maxf(total,.01),"avg":total/n,"median":a[n/2],"p95":a[ceili(.95*n)-1],
		"p99":a[ceili(.99*n)-1],"max":a[n-1],"spikes50":spikes}

func cue_sheet()->void:
	var win:=host.get_window()
	win.content_scale_size=Vector2i(2560,1440)
	win.content_scale_aspect=Window.CONTENT_SCALE_ASPECT_KEEP
	win.content_scale_mode=Window.CONTENT_SCALE_MODE_VIEWPORT
	desk.panel.hide()
	var fp:=FileAccess.open(out.path_join("cues.ndjson"),FileAccess.WRITE)
	var sig:Dictionary={}
	for backward in [false,true]:
		var positions:=[899,900,929,930,959,960,989,990,1020]
		if backward:positions.reverse()
		for f in positions:
			desk.jump(f)
			var light=town.paint.get_shader_parameter("lights")
			for id in [0,2,4]:
				desk.set_angle(id)
				var pose:Array=town.hero.fingerprint()
				var mark:Array=pose+[str(light)]
				if not sig.has(f):sig[f]=mark
				expect(mark==sig[f],"same world %d from camera %d reverse=%s"%[f,id,backward])
				var name:="mark_%d_%d_%s"%[id,f,"back" if backward else "forward"]
				if VolumeFX.current:VolumeFX.current.request_reset()
				await snap(name)
				fp.store_line(JSON.stringify({"file":name+".png","frame":f,"reverse":backward,"cam":id,"lights":str(light),
					"pose":pose,"eye":str(host.cam.global_transform),"hash":town.plan.layout_hash,"screen":str(host.get_viewport().get_texture().get_size())}))
			print("V3 MARK ",f," ",light," backwards=",backward)
	for id in [1,2,4,0,1,7,0,1]:
		desk.set_angle(id)
		await town.settle(host.cam.global_position)
		await frames(2)
		expect(town.plan.layout_hash==desk.edit.layout_id and town.queue.is_empty(),"stable reload "+str(id))
	fp.close()
	desk.panel.show()

func benchmark()->void:
	var win:=host.get_window()
	var target:=Vector2i(2560,1440)
	win.content_scale_size=target
	win.content_scale_aspect=Window.CONTENT_SCALE_ASPECT_KEEP
	win.content_scale_mode=Window.CONTENT_SCALE_MODE_VIEWPORT
	desk.panel.hide()
	desk.pause()
	await frames(9)
	await RenderingServer.frame_post_draw
	expect(win.get_texture().get_size()==Vector2(target),"actual 2560x1440")
	expect(Game.quality==Game.Quality.HIGH,"High preset")
	var fp:=FileAccess.open(out.path_join("frames.ndjson"),FileAccess.WRITE)
	var route:=[[0,810,183],[1,257,174],[2,880,213],[3,860,181],[4,1040,195],[5,1290,144],[6,952,125],[7,716,181],[8,60,147],[9,266,138],[10,505,169]]
	var stats:Dictionary={}
	for k in 4:
		for step in route:
			var id:int=step[0]
			var a:int=step[1]
			var n:int=step[2]
			var dt:=PackedFloat32Array()
			var last:=Time.get_ticks_usec()
			desk.set_angle(id)
			for i in n:
				desk.jump(a+i)
				await RenderingServer.frame_post_draw
				var now:=Time.get_ticks_usec()
				dt.append((now-last)*.001)
				last=now
			var record:=_stats(dt)
			record["pass"]=k
			record["cam"]=id
			record["first"]=a
			record["cell_count"]=town.active.size()
			record["vram_bytes"]=RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)
			print("V3 PERF pass=%d cam=%d fps=%.1f median=%.2f p95=%.2f p99=%.2f max=%.2f spikes=%d"%[k,id,record.fps,record.median,record.p95,record.p99,record.max,record.spikes50])
			record["ms"]=dt
			fp.store_line(JSON.stringify(record))
			fp.flush()
			if k>0:
				if not stats.has(id):stats[id]=PackedFloat32Array()
				var pooled:PackedFloat32Array=stats[id]
				pooled.append_array(dt)
				stats[id]=pooled
	for id in stats:
		print("V3 WARM ",id," ",_stats(stats[id]))
	# Alternate the identical scene in one process. Hiding geometry measures its draw cost,
	# not the footprint of a fresh V2 session; use a separate launch for that comparison.
	desk.set_angle(0)
	desk.jump(895)
	for enabled in [true,false,true,false,true,false]:
		town.visible=enabled
		await frames(17)
		var holds:=PackedFloat32Array()
		var t:=Time.get_ticks_usec()
		for j in 122:
			await RenderingServer.frame_post_draw
			var now:=Time.get_ticks_usec()
			holds.append((now-t)*.001)
			t=now
		var audit:=_stats(holds)
		audit["enabled"]=enabled
		audit["stationary"]=895
		print("V3 POST enabled=",enabled," median=",audit.median," max=",audit.max)
		audit["ms"]=holds
		fp.store_line(JSON.stringify(audit))
		fp.flush()
	town.visible=true
	fp.close()
	desk.panel.show()
	expect(stats.size()==11,"three hot passes per camera")

func test_capture()->void:
	var small:=mode=="short"
	var slow:=mode=="slow"
	var clip:=mode=="clip"
	if mode=="wide":desk.action("epic")
	if small or slow:
		desk.edit.first=956
		desk.edit.last=965
		if slow:desk.edit.divisor=10
	elif clip:
		desk.edit.first=708
		desk.edit.last=1008
	elif mode=="wide" or mode=="full":
		desk.edit.first=0
		desk.edit.last=1440
	var n:int=(desk.edit.last-desk.edit.first)*desk.edit.divisor
	var size:=Vector2i(1280,720) if slow else Vector2i(3840,2160)
	var report:Dictionary=await desk.begin_record(size)
	expect(report.get("ok",false),"clean offline export")
	expect(report.get("frames",0)==n,"consecutive frames")
	expect(report.get("samples",0)==n*800,"exact 48 kHz timeline")
	expect(desk.panel.visible and not desk.recording and not desk.running,"restore editor after export")

func run(main:Node)->void:
	host=main
	tree=host.get_tree()
	town=host.salt_city
	mode=Args.get_str("v3_qa","route")
	out=Args.get_str("out","")
	if out.is_empty() or not town or not town.built:
		print("FAIL V3 requires town and isolated output")
		tree.quit(1)
		return
	log=FileAccess.open(out.path_join("checks.ndjson"),FileAccess.WRITE)
	if not log:
		print("FAIL V3 output")
		tree.quit(1)
		return
	expect(host.lobby.title.active and not host.lobby.title.is_loading,"real menu")
	await frames(6)
	if mode=="route":
		await tree.create_timer(.72).timeout
		await snap("title")
	await key(KEY_F10)
	desk=town.director
	expect(is_instance_valid(desk) and desk.has_started and not host.lobby.title.active,"F10 opens cinema")
	if not bad.is_empty():
		tree.quit(1)
		return
	match mode:
		"route":await test_ui()
		"bench":await benchmark()
		"marks":await cue_sheet()
		"short","slow","clip","full","wide":await test_capture()
		_:expect(false,"unknown QA mode")
	await key(KEY_ESCAPE)
	await frames(3)
	expect(host.lobby.title.active and not is_instance_valid(town.director) and host.cam.is_processing(),"return to menu")
	print("V3 QA mode=",mode," checks=",checks," failures=",bad.size()," city=",town.report())
	log.close()
	tree.quit(0 if bad.is_empty() else 1)

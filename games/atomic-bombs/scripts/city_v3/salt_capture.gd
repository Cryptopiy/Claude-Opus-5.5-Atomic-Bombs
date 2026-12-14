extends RefCounted
## In-process, fixed timeline. No second renderer, encoder dependency or microphone.
## Runtime PCM is sliced at frame boundaries; preview device latency is not baked in.
const FPS:=60
const HZ:=48000
const SPF:=800
const LIMIT:=5
class Plate:
	extends RefCounted
	var id:=-1
	var ms:=0.
	var ok:=false
	func write(image:Image,path:String)->void:
		var started:=Time.get_ticks_usec()
		ok=image.save_png(path)==OK
		ms=float(Time.get_ticks_usec()-started)/1000.
var pending:Array=[]
var error:=""
var done:=0
var encode_ms:=0.
var readback_ms:=0.
var tree:SceneTree
var root:String

func _drain()->void:
	var plate:Plate=pending.pop_front()
	while not WorkerThreadPool.is_task_completed(plate.id):
		await tree.process_frame
	WorkerThreadPool.wait_for_task_completion(plate.id)
	encode_ms+=plate.ms
	if not plate.ok:error="PNG"
	else:done+=1

func _fail(reason:String)->Dictionary:
	print("V3 EXPORT stopped: ",reason)
	return {"ok":false,"reason":reason,"path":root,"frames":done}

func _json(file:String,d:Dictionary)->bool:
	var fp:=FileAccess.open(root.path_join(file),FileAccess.WRITE)
	if not fp:return false
	fp.store_string(JSON.stringify(d,"  ",true,true)+"\n")
	fp.close()
	return true

var paths:Array=[]
var spatial=null
func _audio(stream:AudioStreamWAV,a:int,b:int,divisor:int)->bool:
	if not stream or not stream.stereo or stream.format!=AudioStreamWAV.FORMAT_16_BITS or stream.mix_rate!=HZ:return false
	var pcm:=stream.data.slice(a*SPF*4,b*SPF*4)
	if pcm.size()!=(b-a)*SPF*4:return false
	if divisor!=1:
		# Slow versions use the exact same source-time mapping as the picture.
		# Interpolate PCM once, not the already resampled output of the sound card.
		var stretched:=PackedByteArray()
		stretched.resize(pcm.size()*divisor)
		for i in range(0,pcm.size(),4):
			var j:=mini(i+4,pcm.size()-4)
			var left:=pcm.decode_s16(i)
			var right:=pcm.decode_s16(i+2)
			var dl:=(pcm.decode_s16(j)-left)/float(divisor)
			var dr:=(pcm.decode_s16(j+2)-right)/float(divisor)
			var base:=i*divisor
			for r in divisor:
				stretched.encode_s16(base+r*4,roundi(left+r*dl))
				stretched.encode_s16(base+r*4+2,roundi(right+r*dr))
			if i%960000==0:await tree.process_frame
		pcm=stretched
	var soundtrack:=AudioStreamWAV.new()
	soundtrack.format=AudioStreamWAV.FORMAT_16_BITS
	soundtrack.mix_rate=HZ
	soundtrack.stereo=true
	if spatial and paths.size()==(b-a)*divisor:
		for i in paths.size():
			var cursor:=float(a)+float(i)/float(divisor)
			if cursor<799. or cursor>1218.:continue
			var start:=i*SPF*4
			var chunk:=pcm.slice(start,start+SPF*4)
			spatial.offline_frame(paths[i],cursor,divisor,chunk)
			for k in chunk.size():pcm[start+k]=chunk[k]
	soundtrack.data=pcm
	return soundtrack.save_to_wav(root.path_join("sound.wav"))==OK

func run(d:Node,size:Vector2i)->Dictionary:
	var ed=d.edit
	if ed.mic==2:spatial=d.town.foley
	var total:int=(ed.last-ed.first)*ed.divisor
	var base:=ProjectSettings.globalize_path(d.out_dir)
	if DirAccess.make_dir_recursive_absolute(base)!=OK:return _fail("folder")
	var dir:=DirAccess.open(base)
	if not dir:return _fail("access")
	var remaining:=dir.get_space_left()
	var need:=size.x*size.y*4*total+256000000
	if remaining>0 and remaining<need:return _fail("disk: "+str(ceili(float(need)/1e9))+" GB")
	var name:=("Roofs_" if ed.epic else "Lamp_")+Time.get_datetime_string_from_system().replace(":","")+"_%06d"%(Time.get_ticks_usec()%1000000)
	root=base.path_join(name)
	if DirAccess.dir_exists_absolute(root) or DirAccess.make_dir_absolute(root)!=OK:return _fail("unique take")
	if not _json("cuts.json",ed.pack()):return _fail("edit")
	var table:=FileAccess.open(root.path_join("frames.csv"),FileAccess.WRITE)
	if not table:return _fail("timeline")
	table.store_line("frame,file,world_frame,camera,master_sample,source_sample,seed,layout,eye_x,eye_y,eye_z,fov,visible_addresses,near_ids,tile_hash,settled")
	tree=d.get_tree()
	var win:=d.get_window()
	var old:=[win.content_scale_size,win.content_scale_mode,win.content_scale_aspect,d.cursor,d.running,d.orbiting,d.preview,Input.mouse_mode]
	var start:=Time.get_ticks_msec()
	var title:=win.title
	var vis:Array=[]
	d.recording=true
	d.cancel=false
	d.dragging=false
	d.pause()
	d.orbiting=false
	d.preview=-1
	Input.mouse_mode=Input.MOUSE_MODE_HIDDEN
	for layer in d.host.find_children("*","CanvasLayer",true,false):
		if layer.visible:
			vis.append(layer)
			layer.hide()
	win.content_scale_size=size
	win.content_scale_aspect=Window.CONTENT_SCALE_ASPECT_KEEP
	win.content_scale_mode=Window.CONTENT_SCALE_MODE_VIEWPORT
	print("V3 EXPORT begin size=",size," frames=",total," track=",d.current_track," camera_edit=",ed.cuts," path=",root)
	for cold in 4:await tree.process_frame
	var prev:=-99
	for i in total:
		if d.cancel:
			error="Esc"
			break
		while pending.size()>=LIMIT:await _drain()
		if error!="":break
		var address:float=float(ed.first)+float(i)/float(ed.divisor)
		d.cursor=address
		d.sample(address)
		var cam:int=d.current_camera()
		var cut:=i==0 or cam!=prev
		prev=cam
		if cut or not d.town.plate_ready(d.cam.global_position):
			await d.town.settle(d.cam.global_position)
			if not d.town.plate_ready(d.cam.global_position):
				error="city not ready"
				break
		if cut:
			if VolumeFX.current:VolumeFX.current.request_reset()
			for w in 8:await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var drawn:int=d.town.blocks.attached_hash()
		if drawn!=d.town.blocks.visible_hash or not d.town.plate_ready(d.cam.global_position):
			error="unstable city sample at "+str(i)
			break
		var t_read:=Time.get_ticks_usec()
		var pic:Image=win.get_texture().get_image()
		readback_ms+=float(Time.get_ticks_usec()-t_read)/1000.
		if pic==null or pic.is_empty() or pic.get_size()!=size:
			error="viewport "+str(pic.get_size() if pic else Vector2i.ZERO)
			break
		var filename:="salt_%06d.png"%i
		var item:=Plate.new()
		item.id=WorkerThreadPool.add_task(item.write.bind(pic,root.path_join(filename)),true,"Salt Light: PNG")
		if item.id<0:
			error="worker"
			break
		pending.append(item)
		if spatial:paths.append(d.cam.global_transform)
		var eye:Vector3=d.cam.global_position
		table.store_line("%d,%s,%.4f,%d,%d,%.3f,%d,%d,%.5f,%.5f,%.5f,%.4f,%d,%d,%d,1"%[i,filename,address,cam,i*SPF,address*SPF,7319,ed.layout_id,eye.x,eye.y,eye.z,d.cam.fov,d.town.blocks.handles.size(),drawn,d.town.tile_hash()])
		if i%5==0:
			win.title=("Соляной свет  •  Запись   %d/%d   •   Esc: стоп" if Game.lang=="ru" else "Salt Light  •  Recording   %d/%d   •   Esc: stop")%[i+1,total]
		if i%30==0:
			table.flush()
			print("V3 EXPORT frame=",i,"/",total," world=",address," camera=",cam," seconds=",(Time.get_ticks_msec()-start)*.001)
	while not pending.is_empty():await _drain()
	table.close()
	if error=="" and done==total:
		if not await _audio(d.player.stream,ed.first,ed.last,ed.divisor):error="PCM 48 kHz"
	elif error=="":error="frame count"
	var elapsed:=(Time.get_ticks_msec()-start)*.001
	var result:={"frames":done,"fps":FPS,"size":[size.x,size.y],"rate":HZ,"samples":done*SPF if error=="" else 0,
		"stereo":true,"mix":d.current_track,"offline_seconds":elapsed,"PNG_mean_ms":encode_ms/maxi(done,1),"read_mean_ms":readback_ms/maxi(done,1),"ok":error=="","reason":error,
		"seed":7319,"in":ed.first,"out":ed.last,"divisor":ed.divisor,"layers_hidden":vis.size()}
	if not _json("result.json",result):
		result.ok=false
		result.reason="metadata"
	win.title=title
	win.content_scale_size=old[0]
	win.content_scale_mode=old[1]
	win.content_scale_aspect=old[2]
	d.cursor=old[3]
	d.orbiting=old[5]
	d.preview=old[6]
	Input.mouse_mode=old[7]
	d.recording=false
	d.sample(d.cursor)
	for layer in vis:
		if is_instance_valid(layer):layer.show()
	d.cancel=false
	if old[4]:d.play()
	result.path=root
	print("V3 EXPORT end ",result)
	return result

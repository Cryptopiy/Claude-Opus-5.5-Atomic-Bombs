extends RefCounted
const Lens:=preload("res://scripts/city_v3/salt_lens.gd")
func inspect(main:Node,out:String)->bool:
	if Args.has("v3_walk"):
		var walk:RefCounted=load("res://scripts/tools/street_inspect.gd").new()
		return await walk.inspect(main,out)
	var town:Node=main.salt_city
	var camera:PlayerCamera=main.cam
	var tree:=main.get_tree()
	if not town or not town.built:return false
	camera.set_process(false)
	var ids:=Args.get_str("v3_cam","0,1,2,3,4,5,6,7").split(",",false)
	var state:=FileAccess.open(out.path_join("views.ndjson"),FileAccess.WRITE)
	if not state:return false
	for k in ids:
		var tags:=k.split(":")
		var index:=int(tags[0])
		var frame:=int(tags[1]) if tags.size()>1 else 600
		var t:=float(frame)/60.
		var lens:=Lens.pose(index,t)
		var present:=not Args.has("v3_day")
		town.seek(frame,true)
		if not present:town.paint.set_shader_parameter("stage",0.)
		Lens.apply(camera,lens)
		await town.settle(camera.global_position)
		if tags.size()>2:town.paint.set_shader_parameter("audit_group",int(tags[2]))
		else:town.paint.set_shader_parameter("audit_group",-1)
		if VolumeFX.current:VolumeFX.current.request_reset()
		for q in 7:await tree.process_frame
		await RenderingServer.frame_post_draw
		var image:=main.get_viewport().get_texture().get_image()
		var base:="city_"+k.replace(":","_")
		if image.save_png(out.path_join(base+".png"))!=OK:
			state.close()
			return false
		print("V3 SHOT ",base," eye=",camera.global_position," size=",image.get_size()," loaded=",town.active.size())
		state.store_line(JSON.stringify({"file":base+".png","world_frame":frame,"camera":index,"eye":str(camera.global_position),
			"basis":str(camera.global_basis),"fov":camera.fov,"report":town.report()}))
		state.flush()
	town.paint.set_shader_parameter("audit_group",-1)
	town.seek(0,false)
	camera.set_process(true)
	state.close()
	print("V3 CITY READY ",town.report())
	return true

class_name ShotRig
extends Node
## Deterministic screenshot rig.
## Args (after --): --bomb N (1..20) --dist KM --tod dawn|noon|dusk|night --humidity 0..1
##   --quality low|medium|high|cine (default high; cine for the video camera views, as Movie Maker)
##   --shots t1,t2,... --out DIR [--view bunker|cine|side|low|orbit|zoom]
##   (v2 video views: house|house_front|town|target|glass|bridge|rail|airfield|tower|fireball|split)
##   [--fov DEG] [--sheet name] [--quit]
## Saves <out>/<prefix>_t<age>.png and an optional contact sheet.

var main: Node


var _shot_ages: Array = []
var _lenses: Array = []

func run() -> void:
	if Args.has("render_size"):
		# Keep the 3D render target exact even when the desktop work area
		# clamps the height of a window. Only presentation is letterboxed.
		var parts := Args.get_str("render_size").split("x")
		if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
			push_error("Expected render_size WIDTHxHEIGHT")
			get_tree().quit(1)
			return
		var target := Vector2i(parts[0].to_int(), parts[1].to_int())
		if target.x < 128 or target.y < 72 or target.x > 3840 or target.y > 2160:
			push_error("Render size outside capture limits")
			get_tree().quit(1)
			return
		var window := get_window()
		if window.size != target:
			window.content_scale_size = target
			window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
			window.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
			await get_tree().process_frame
			await get_tree().process_frame
		print("RIG presentation=", window.size, " requested=", target, " mode=", window.content_scale_mode)
	if Args.has("shot_batch"):
		if not await _batch(Args.get_str("shot_batch")):
			get_tree().quit(1)
			return
	else:
		await _capture()
	print("READY")
	get_tree().quit()


## One device and asset cache per group of stills. Release the entire take
## before the next row. Each row owns its lens, view and output directory.
## Window dimensions, environment flags and range mode remain process-wide.
func _batch(path: String) -> bool:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Array or parsed.is_empty():
		push_error("ShotRig expects a nonempty JSON array of shot sets")
		return false
	var cfg := Args.get_all()
	var base := cfg.duplicate()
	for i in parsed.size():
		var row: Variant = parsed[i]
		if not row is Dictionary or not row.has("out") or not row.has("shots"):
			push_error("ShotRig missing out or shots in row " + str(i))
			return false
		cfg.clear()
		cfg.merge(base)
		for k: String in row.keys():
			if k in ["norange", "range", "shot_batch", "weather", "no_foreground", "nocctv"]:
				push_error("Use the process-wide option for --" + k)
				return false
			cfg[k] = str(row[k])
		Game.comfort.flash = Game.comfort.FULL
		Game.comfort.motion = 1.
		Game.comfort.apply_args()
		main.cam.motion_strength = Game.comfort.motion
		var view := Args.get_str("view", "bunker")
		var v := view if VideoCameras.is_known_view(view) else "bunker"
		VideoSettings.set_value("view",v)
		print("BATCH %d/%d view=%s" % [i+1, parsed.size(), view])
		await _capture()
		main.video.on_reset()
		main.clear_explosion()
		main.cam.force_embrasure = false
		main.cam.set_cine(false)
		main.cam.face_window()
		main.cam.set_lean(0.)
		for j in 2:
			await get_tree().process_frame
		main.boot_mark("released_take_%02d" % (i+1))
	cfg.clear()
	cfg.merge(base)
	return true


func _capture() -> void:
	var out := Args.get_str("out", OS.get_user_data_dir().path_join("shots"))
	DirAccess.make_dir_recursive_absolute(out)
	var bomb_n := Args.get_int("bomb", 11)
	var dist := Args.get_float("dist", -1.0)
	var bd: Dictionary = Game.bomb(bomb_n - 1)
	if dist <= 0.0:
		dist = float(bd.get("rec_km", 20.0))
	var tod_s := Args.get_str("tod", "noon")
	var tod_i := Game.TOD_NAMES.find(tod_s)
	if tod_i < 0:
		tod_i = 1
	# (review c2 #1: video views render with the movie's cinematic preset by default)
	var q_def := "cine" if VideoCameras.is_ground_view(Args.get_str("view", "bunker")) or Args.get_str("view", "") == "split" else "high"
	var q := Game.QUALITY_NAMES.find(Args.get_str("quality", q_def))
	Game.quality = q if q >= 0 else Game.Quality.HIGH
	Game.auto_quality = false
	Game.humidity = Args.get_float("humidity", Game.site_humidity(bd))
	var view := Args.get_str("view", "bunker")
	var prefix := Args.get_str("prefix", "b%02d_%s_%skm_%s_%s" % [bomb_n, bd.get("id", "x"), _fmt(dist), tod_s, view])
	var shots := Args.get_float_list("shots")
	if shots.is_empty():
		shots = PackedFloat64Array([0.002, 0.02, 0.1, 0.5, 1, 2, 5, 10, 20, 40, 90, 180, 360])
	_shot_ages = Array(shots)
	_lenses = []
	if Args.has("match_lens"):
		# The archive rig chose a different auto frame for each phase. Reuse
		# the actual recorded pose for paired screenshots, before metering.
		var lens_list: Variant = JSON.parse_string(FileAccess.get_file_as_string(Args.get_str("match_lens")))
		if view != "zoom" or not lens_list is Array or lens_list.size() != shots.size():
			push_error("ShotRig expects one archived zoom pose for each time")
			return
		for j in shots.size():
			var lens: Dictionary = lens_list[j]
			if lens.get("profile") != bd["id"] or lens.get("tod") != tod_s or absf(float(lens["distance_km"]) - dist) > 0.00001 or absf(float(lens["t"]) - shots[j]) > 0.00001:
				push_error("ShotRig mismatched comparison take at index " + str(j))
				return
		_lenses = lens_list
	Game.select_bomb(bomb_n - 1)
	Game.distance_km = dist
	Game.azimuth_deg = Args.get_float("az", 0.0)
	print("RIG bomb=%d dist=%.2f tod=%s view=%s shots=%s" % [bomb_n, dist, tod_s, view, str(shots)])
	await main.prepare_world(tod_i, bomb_n - 1)
	var ex: Explosion = main.detonate_now(bomb_n - 1, dist, Game.azimuth_deg)
	if main.range_objs and "ambient_time" in main.range_objs:
		main.range_objs.ambient_time = 0.0
	_setup_view(view, ex)
	main.boot_mark("shot_camera")
	# warm-up frames
	for i in 8:
		await get_tree().process_frame
		if i<4 or i==7:
			main.boot_mark("shot_warm_%d"%i)
	var files: Array[String] = []
	var audit: Array = []
	var prev := 0.0
	for t in shots:
		if not files.is_empty():
			# Resume each shot before processing the frame, including after a readback.
			await get_tree().process_frame
		# frame the view for this age first: the eye's meter and glare read the camera's field of
		# view (the binocular framing of the previous phase used to meter the first shot of a phase)
		var a0 := ex.age
		ex.age = t
		var cam: PlayerCamera = main.cam
		cam.shake = 0.0
		cam.tremor = 0.0
		cam.h_offset = 0.0
		cam.v_offset = 0.0
		if main.range_objs and "ambient_time" in main.range_objs:
			main.range_objs.ambient_time = maxf(t, 0.0)
		if _lenses.is_empty():
			_setup_view_dynamic(view, ex)
		else:
			var lens: Dictionary = _lenses[files.size()]
			cam.fov = float(lens["hfov"])
			cam.target_fov = cam.fov
			cam.set_look(float(lens["yaw"]), float(lens["pitch"]))
		cam.apply_pose_now()
		if Args.has("rv2_cam") and main.range_objs and main.range_objs.has_method("_debug_camera"):
			main.range_objs.call("_debug_camera")
		ex.age = a0
		var video: VideoDirector = main.get("video")
		if video:
			video.pre_age(ex, t, 0.0)
		ex.seek_exposure(t)
		ex.set_age(t, t - prev)
		main.after_age_set(ex, t - prev)
		if not cam.pose_source.is_valid() and not Args.has("reaction"):
			cam.shake = 0.0
			cam.tremor = 0.0
		if video and video.refine_age(ex, t):
			# (the camera exposure depends on the explosion state at this age: refresh the volume)
			ex.set_age(t, 0.0)
			main.after_age_set(ex, 0.0)
		prev = t
		if main._whiteout:
			main._whiteout.color.a = clampf(main.env_ctl.white_out * 0.9, 0.0, 0.95)
		if Args.has("v3_cam"):
			var survey:RefCounted=load("res://scripts/tools/salt_inspect.gd").new()
			if not await survey.inspect(main,out):
				push_error("V3 city survey failed")
				return
		if Args.has("v3_probe"):
			var probe: RefCounted = load("res://scripts/tools/v3_layer_probe.gd").new()
			if not await probe.capture(main,out,prefix+"_t"+_fmt(t)):
				push_error("V3 layer capture unavailable")
				return
		# the compute volume accumulates its jittered march over a few frames after the history reset
		var settle := 3
		if VolumeFX.current:
			VolumeFX.current.request_reset()
			settle = Args.get_int("settle", VolumeFX.current.settle_frames)
		for i in settle:
			await get_tree().process_frame
		var timing := ""
		if Args.has("fps_hold"):
			# real-time cost at this age: render N frames and time them (vsync is off)
			var n := clampi(Args.get_int("fps_hold", 120), 2, 10000)
			var ms := PackedFloat64Array()
			ms.resize(n)
			# A complete post-draw to post-draw interval for every sample.
			await RenderingServer.frame_post_draw
			var t0 := Time.get_ticks_usec()
			var last := t0
			for i in n:
				await RenderingServer.frame_post_draw
				var now := Time.get_ticks_usec()
				ms[i] = (now - last) / 1000.0
				last = now
			var avg_ms := (last - t0) / 1000.0 / n
			ms.sort()
			timing = "FPS bomb=%d age=%s avg_fps=%.1f avg_ms=%.2f worst_ms=%.2f p95_ms=%.2f p99_ms=%.2f" % [
				bomb_n, _fmt(t), 1000.0 / avg_ms, avg_ms, ms[n - 1], ms[ceili(n * .95) - 1],
				ms[ceili(n * .99) - 1]]
		await RenderingServer.frame_post_draw
		if files.is_empty():
			main.boot_mark("shot_readback")
		var img := get_viewport().get_texture().get_image()
		if not timing.is_empty():
			# ViewportTexture reports logical size with canvas stretch on some
			# displays. Image dimensions are the actual frame read back.
			print(timing + " res=%dx%d quality=%s" % [img.get_width(),img.get_height(),Game.QUALITY_NAMES[Game.quality]])
		var path := out.path_join("%s_t%s.png" % [prefix, _fmt(t)])
		var err := img.save_png(path)
		if err != OK:
			push_error("Cannot save " + path + " (" + error_string(err) + ")")
		if Args.has("state_dump"):
			var eye := cam.global_position
			var az := -cam.global_basis.z
			audit.append({"t": t, "view": view, "profile": bd["id"], "tod": tod_s,
				"quality": Game.quality, "distance_km": dist, "humidity": Game.humidity,
				"eye": [eye.x, eye.y, eye.z], "axis": [az.x, az.y, az.z],
				"size": [img.get_width(), img.get_height()], "offset": [cam.h_offset, cam.v_offset],
				"lift": cam.frustum_offset.y if cam.projection == Camera3D.PROJECTION_FRUSTUM else 0.,
				"seismic": ex.t_seismic_obs, "arrival": ex.t_shock_obs,
				"hfov": cam.fov, "exposure": main.env_ctl.current_exposure(),
				"gain": ex.flash_gain, "room_key": main.bunker.flash_light.light_energy if main.bunker.flash_light.visible else 0.0,
				"adaptation": main.env_ctl.adapt_log, "ambient": main.env_ctl.scene_ambient(),
				"volume": VolumeFX.current.stats() if VolumeFX.current else {}})
			if Args.has("light_dump"):
				# Color and pose can drift independently. Keep effective lamp
				# values in the optional capture audit as well as the lens.
				var refs: Dictionary = {}
				for light in main.find_children("*","Light3D",true,false):
					if not light.is_visible_in_tree() or light.light_energy <= .00001:
						continue
					var lamp := light as Light3D
					refs[str(lamp.name)] = [str(lamp.global_position),str(lamp.light_color),lamp.light_energy,str(lamp.global_basis.z)]
				var room = main.env_ctl
				audit.back()["lighting"] = {"visible": refs, "bounce": str(room.globals.get("g_ambient")),
					"sky": room.env.ambient_light_energy, "horizon": room.sun_occlusion,
					"world_key": str(room.globals.get("g_fb_irr")), "camera": str(room.globals.get("g_fb_light"))}
		files.append(path)
		if Args.has("dbgstate"):
			print("VOL dust=", ex.vol.get_v4("dust"), " fb=", ex.vol.get_v4("fb"), " fb_look=", ex.vol.get_v4("fb_look"), " head=", ex.vol.get_v4("head"), " head_heat=", ex.vol.get_v4("head_heat"), " stem=", ex.vol.get_v4("stem"), " skirt=", ex.vol.get_v4("skirt"), " box=", ex.vol.get_v4("box_min"), ex.vol.get_v4("box_max"), " lbox=", ex.vol.get_v4("lbox_min"), ex.vol.get_v4("lbox_max"), " vortex=", ex.vol.get_v4("vortex"))
			if VolumeFX.current:
				print("VOLFX ", VolumeFX.current.stats())
			print("STATE t=", t, " fb=", ex.prof.fireball_state(t), " head=", ex.prof.head_state(t))
		print("SHOT ", path, " err=", err, " exp=%.5f adapt=%.2f maxc=%.1f flash=%.1f" % [main.env_ctl.current_exposure(), main.env_ctl.adapt_log, main.env_ctl.max_comp, main.env_ctl.flash_lum])
	if not audit.is_empty():
		var dump := Args.get_str("state_dump")
		if dump == "true":
			dump = out.path_join(prefix + "_state.json")
		var fp := FileAccess.open(dump, FileAccess.WRITE)
		if fp == null:
			push_error("Cannot write shot states " + dump)
		else:
			fp.store_string(JSON.stringify(audit, "\t", true, true) + "\n")
			fp.close()
	if Args.has("sheet"):
		_contact_sheet(files, shots, out.path_join("%s_sheet.png" % prefix))
	# Don't free the scene from a post-draw callback while pipeline work is outstanding.
	await get_tree().process_frame


func _fmt(v: float) -> String:
	var s := ("%.4f" % v) if absf(v) < 0.1 else ("%.3f" % v)
	while s.ends_with("0"):
		s = s.substr(0, s.length() - 1)
	if s.ends_with("."):
		s = s.substr(0, s.length() - 1)
	return s


func _setup_view(view: String, ex: Explosion) -> void:
	var cam: PlayerCamera = main.cam
	# v2 video views (scripts/video/video_director.gd): ground cameras, the close fireball camera,
	# the 2x2 split view; --overlays rings,scale,countdown,timecode draws the video overlays too
	if main.get("video") != null and (VideoCameras.is_ground_view(view) or view == "split"):
		main.video.rig_view(view, ex)
		return
	var to := ex.gz
	var hs := ex.prof
	cam.set_cine(view != "bunker" and view != "zoom")
	cam.force_embrasure = view == "zoom"
	match view:
		"bunker", "zoom":
			var d := Vector2(to.x, to.z)
			var yaw := atan2(-to.x, -to.z)
			cam.set_look(yaw + deg_to_rad(Args.get_float("pan", 0.)), deg_to_rad(Args.get_float("pitch", PlayerCamera.DESK_PITCH)))
			cam.set_lean(Args.get_float("lean",0.))
		"side":
			cam.director_angle(2, ex.gz, hs.cloud_top, hs.cap_r)
		"low":
			cam.director_angle(3, ex.gz, hs.cloud_top, hs.cap_r)
		"orbit":
			cam.director_angle(4, ex.gz, hs.cloud_top, hs.cap_r)
		"cine":
			cam.director_angle(1, ex.gz, hs.cloud_top, hs.cap_r)
		"near":
			# camera between the bunker and ground zero at --near metres from it, --cam_h above ground
			var fwd := Vector3(ex.gz.x, 0, ex.gz.z).normalized()
			var nd := Args.get_float("near", 1000.0)
			var p := ex.gz - fwd * nd
			p.y = TerrainMath.height(p.x, p.z) + Args.get_float("cam_h", 20.0)
			cam.position = p
			var aim := ex.gz + Vector3(0, Args.get_float("look_h", 50.0), 0)
			var d := (aim - p).normalized()
			# keep the ground-zero horizon inside the frame (>= 10% above the bottom edge)
			var hf := deg_to_rad(Args.get_float("fov", 55.0))
			var vf := 2.0 * atan(tan(hf * 0.5) * 9.0 / 16.0)
			var gzd := (ex.gz - p)
			var el_gz := atan2(gzd.y, Vector2(gzd.x, gzd.z).length())
			var pitch := minf(asin(clampf(d.y, -1.0, 1.0)), el_gz + vf * 0.4)
			cam.set_look(atan2(-d.x, -d.z), pitch)
	var fov := Args.get_float("fov", -1.0)
	if fov > 0.0:
		cam.fov = fov
		cam.target_fov = fov
	else:
		cam.fov = cam.target_fov


func _setup_view_dynamic(view: String, ex: Explosion) -> void:
	if view != "zoom" and view != "near":
		return
	# Binocular (zoom) and outside (near) framing with ONE fixed field of view per phase, fitted to the
	# largest extent reached in that phase, so the scale progression stays readable within a phase
	# (review c2). Phases are cut so that none spans much more than ~6x growth (review c3). Angular
	# sizes use the cloud's NEAR edge (d - R). The binocular view is limited to 58 deg (wider, the
	# embrasure lintel enters the frame); the outside camera widens up to 100 deg.
	var cam: PlayerCamera = main.cam
	var prof := ex.prof
	var near := view == "near"
	var fov_min := 3.0
	var fov_max := 100.0 if near else 58.0
	var bounds := _phase_bounds(prof)
	var ph := _phase_of(ex.age, bounds)
	# A buried shot can switch to a very wide torn crown while the
	# contact sheet still contains only its first close-up. Leave air
	# above the tips; neither the player nor archived lenses use this.
	if not near and ph == 1 and prof.art.has("dome_r"):
		fov_min = 5.85
	if near:
		fov_min = 12.0 if ph <= 1 else Args.get_float("fov", 55.0)
	var a_top := 0.0
	var a_w := 0.0
	var ages: Array = []
	for t in _shot_ages:
		if _phase_of(t, bounds) == ph:
			ages.append(t)
	if ages.is_empty():
		ages.append(ex.age)
	var d := Vector2(ex.gz.x - cam.global_position.x, ex.gz.z - cam.global_position.z).length()
	var cone := float(prof.a("col_cone", 0.0)) if prof.is_column_kind() else 0.0
	for t in ages:
		var hs := prof.head_state(t)
		var fs := prof.fireball_state(t)
		var ss := prof.stem_state(t)
		var hr := float(hs["radius"]) if float(hs["density"]) > 0.01 else 0.0
		var fr := float(fs["radius"]) if float(fs["opacity"]) > 0.01 else 0.0
		var top := maxf(float(hs["center_y"]) + float(hs["half"]) * 1.25 if hr > 0.0 else 0.0, float(fs["center_y"]) + fr * 1.15)
		var stop := float(ss["top"]) * (1.35 if cone > 0.0 else 1.0) if float(ss["radius"]) > 0.0 else 0.0
		top = maxf(top, stop)
		var w := maxf(maxf(hr * 1.2, fr * 1.15) * 2.0, float(ss["radius"]) * 2.0 * maxf(1.0 + cone, 1.0))
		# Early fans can be wider than they are tall. Leave vertical
		# space for the uneven tips outside the smooth column envelope.
		if cone > 0.0 and prof.art.has("jet_fade_s"):
			top = maxf(top, 0.96 * w * prof.column_crown_weight(t))
		# soil dome (buried shots)
		var dm := prof.dome_state(t)
		if dm.y > 0.05:
			top = maxf(top, dm.y * 3.0)
			w = maxf(w, dm.x * 3.0)
		# condensation rings and ice caps belong to the cloud too
		for rg in prof.rings_state(t):
			if rg.w > 0.0:
				top = maxf(top, rg.x + rg.z)
				w = maxf(w, rg.y * 2.0)
		for k in 2:
			var ic := prof.ice_state(t, k)
			if ic.w > 0.0:
				top = maxf(top, ic.x + ic.z)
				w = maxf(w, ic.y * 2.0)
		top = maxf(top, 30.0 if prof.nuclear else 8.0)
		var dn := maxf(d - w * 0.5, d * 0.35)
		a_top = maxf(a_top, atan(top / dn))
		a_w = maxf(a_w, 2.0 * atan(w * 0.5 / dn))
	# ground zero sits 22% above the bottom edge, the top of the cloud ~8% below the top edge
	var vfov := maxf(a_top / 0.70, a_w / (16.0 / 9.0) * 1.15)
	var hfov := rad_to_deg(2.0 * atan(tan(vfov * 0.5) * 16.0 / 9.0))
	cam.fov = clampf(hfov, fov_min, fov_max)
	cam.target_fov = cam.fov
	var vf := 2.0 * atan(tan(deg_to_rad(cam.fov) * 0.5) * 9.0 / 16.0)
	var dir := (ex.gz - cam.global_position)
	# elevation of ground zero seen from the eye (negative: below the horizontal; includes the
	# terrain drop from Earth curvature, which the terrain applies)
	var el_gz := atan2(dir.y, Vector2(dir.x, dir.z).length())
	var pitch := el_gz + vf * 0.28
	if a_top > vf * 0.70:
		# widest field of view reached: tilt up a little, but ground zero stays >= 18% above the bottom
		pitch = minf(el_gz + a_top - vf * 0.45, el_gz + vf * 0.32)
	pitch = minf(pitch, deg_to_rad(40.0))
	cam.set_look(atan2(-dir.x, -dir.z), pitch)


## Phase boundaries (s) for the per-phase framing: fireball / early cloud / growing cloud / mature
## cloud; profiles may override them with frame_phase_s.
func _phase_bounds(prof: ExplosionProfile) -> Array:
	if prof.art.has("frame_phase_s"):
		return Array(prof.art["frame_phase_s"])
	var t_a := maxf(3.0 * prof.t_fb_max, 0.1)
	if prof.is_column_kind():
		# buried / underwater / column shots: the heave and vent before the eruption get their own frame
		t_a = minf(t_a, float(prof.a("col_delay", 0.05)) + 0.1)
	var t_b := maxf(0.25 * prof.t_stab, t_a * 8.0)
	var out := [t_a]
	var t_m := 0.03 * prof.t_stab
	if t_m > t_a * 2.5 and t_m < t_b / 2.5:
		out.append(t_m)
	out.append(t_b)
	return out


func _phase_of(t: float, bounds: Array) -> int:
	for i in bounds.size():
		if t < float(bounds[i]):
			return i
	return bounds.size()


func _contact_sheet(files: Array[String], shots: PackedFloat64Array, path: String) -> void:
	var cols := 4
	var rows := int(ceil(files.size() / float(cols)))
	var tw := 480
	var th := 270
	var sheet := Image.create_empty(tw * cols, th * rows, false, Image.FORMAT_RGB8)
	sheet.fill(Color(0.05, 0.05, 0.05))
	for i in files.size():
		var img := Image.load_from_file(files[i])
		if img == null:
			continue
		img.convert(Image.FORMAT_RGB8)
		img.resize(tw, th, Image.INTERPOLATE_BILINEAR)
		sheet.blit_rect(img, Rect2i(0, 0, tw, th), Vector2i((i % cols) * tw, (i / cols) * th))
	var err := sheet.save_png(path)
	print("SHEET ", path, " err=", err)

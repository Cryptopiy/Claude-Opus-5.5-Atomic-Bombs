class_name QaDriver
extends Node
## QA matrix driver (task section 11.6): in ONE game session, launches every bomb at the
## recommended / 3x closer / 3x farther distance at noon and at night, through the real flight ->
## detonation path, runs the explosion at accelerated time, toggles features (slow motion, pause,
## cinematographer camera, HUD, RU/EN, time of day) and records FPS, node counts and errors.
## Use tools/godot_run.py with --windowed --path . -- --qa_matrix
## [--bombs 1,2] [--secs 3] [--out DIR]. --repeat 20 --dists rec
## repeats one fixture in a single process and samples the idle menu.

var main: Node
var results: Array = []
var _errors_before := 0
var _log: ErrCounter


## Counts engine/script/shader errors in-process, so each QA run can assert "no errors in the log".
class ErrCounter extends Logger:
	var errors := 0
	var warnings := 0
	var samples: Array = []
	var _m := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
		_m.lock()
		if error_type == Logger.ERROR_TYPE_WARNING:
			warnings += 1
		else:
			errors += 1
			if samples.size() < 20:
				samples.append("%s:%d %s %s %s" % [file, line, function, code, rationale])
		_m.unlock()

	func _log_message(message: String, error: bool) -> void:
		pass


func _nodes() -> int:
	# range objects are rebuilt per bomb (their count depends on the yield), so they are excluded
	var n := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	if main.range_objs:
		n -= _count(main.range_objs)
	return n


func _count(nd: Node) -> int:
	var c := 1
	for ch in nd.get_children():
		c += _count(ch)
	return c


func run() -> void:
	_log = ErrCounter.new()
	OS.add_logger(_log)
	var out := Args.get_str("out", OS.get_user_data_dir().path_join("qa"))
	DirAccess.make_dir_recursive_absolute(out)
	var bombs: Array = []
	if Args.has("bombs"):
		for s in Args.get_str("bombs").split(",", false):
			bombs.append(s.to_int())
	else:
		for i in 20:
			bombs.append(i + 1)
	var tods := ["noon", "night"]
	if Args.has("tods"):
		tods = Array(Args.get_str("tods").split(",", false))
	var dists := Array(Args.get_str("dists","rec,near,far").split(",",false))
	var repeats := clampi(Args.get_int("repeat",1),1,100)
	if repeats > 1:
		if bombs.size()!=1 or dists.size()!=1 or tods.size()!=1:
			push_error("Use one scene, distance and time for --repeat")
			get_tree().quit(1)
			return
		for j in repeats-1:
			bombs.append(bombs[0])
	var hold := Args.get_float("secs", 3.0)
	# A filtered reproduction may run just one launch. Still compare with
	# its real idle count rather than the uninitialised (zero) baseline.
	var baseline_run := mini(2, bombs.size() * dists.size() * tods.size())
	if baseline_run == 0:
		push_error("No QA cases selected")
		get_tree().quit(1)
		return
	await main.prepare_world(Game.TimeOfDay.NOON, 0)
	var nodes_start := 0
	var mem_start := 0.0
	var run_i := 0
	var t_all := Time.get_ticks_msec()
	for tod_s in tods:
		var tod_i := Game.TOD_NAMES.find(tod_s)
		Game.tod = tod_i
		main.env_ctl.apply_tod(tod_i)
		main.bunker.set_night(tod_i == Game.TimeOfDay.NIGHT, main.env_ctl.base_exposure)
		for n in bombs:
			var b: Dictionary = Game.bomb(n - 1)
			for dm in dists:
				var rec := float(b.get("rec_km", 20.0))
				var d := clampf({"rec": rec, "near": rec / 3.0, "far": rec * 3.0}[dm], 0.5, 200.0)
				var r := await _one(n, d, dm, tod_s, hold, run_i, out)
				results.append(r)
				run_i += 1
				if run_i == baseline_run:
					nodes_start = _nodes()
					mem_start = Performance.get_monitor(Performance.MEMORY_STATIC)
				print("QA %s" % JSON.stringify(r))
	# Do not charge a split screen and a new profile to a leak test.
	var launches := results.size()
	if repeats == 1:
		await _features(out)
	main.reset_scene()
	for i in 10:
		await get_tree().process_frame
	var nodes_end := _nodes()
	var mem_end := Performance.get_monitor(Performance.MEMORY_STATIC)
	var fails := 0
	for r in results:
		if not r["ok"]:
			fails += 1
	var summary := {"launches": launches, "runs": results.size(), "fails": fails, "nodes_start": nodes_start, "nodes_end": nodes_end,
		"mem_start_mb": snappedf(mem_start / 1048576.0, 0.1), "mem_end_mb": snappedf(mem_end / 1048576.0, 0.1),
		"minutes": snappedf((Time.get_ticks_msec() - t_all) / 60000.0, 0.1),
		"errors": _log.errors, "warnings": _log.warnings, "error_samples": _log.samples}
	if repeats > 1:
		var stable: Array = results.slice(mini(3,repeats-1))
		var min_nodes := 1 << 30
		var max_nodes := 0
		var min_memory := INF
		var max_memory := 0.
		for sample: Dictionary in stable:
			min_nodes = mini(min_nodes,sample["idle_all_nodes"])
			max_nodes = maxi(max_nodes,sample["idle_all_nodes"])
			min_memory = minf(min_memory,sample["idle_mb"])
			max_memory = maxf(max_memory,sample["idle_mb"])
		summary["steady_nodes"] = [min_nodes,max_nodes]
		summary["steady_mb"] = [min_memory,max_memory]
		summary["delta_mb"] = snappedf(float(stable.back()["idle_mb"])-float(stable.front()["idle_mb"]),.01)
	print("QA_SUMMARY %s" % JSON.stringify(summary))
	var f := FileAccess.open(out.path_join("qa_results.json"), FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"summary": summary, "runs": results}, "\t"))
		f.close()
	OS.remove_logger(_log)
	var clean := fails == 0 and _log.errors == 0 and nodes_end <= nodes_start + 50
	print("READY" if clean else "FAIL")
	get_tree().quit(0 if clean else 1)


func _one(n: int, d: float, dm: String, tod_s: String, hold: float, idx: int, out: String) -> Dictionary:
	var r := {"index": idx+1, "bomb": n, "dist_km": snappedf(d, 0.01), "mode": dm, "tod": tod_s, "ok": false}
	var err0 := _log.errors
	if Args.has("trace_matrix"):
		print("QA BEGIN ", idx + 1, " scene=", n, " ", dm, " ", tod_s)
	Game.time_scale = 1.0
	Game.paused = false
	var launch_us := Time.get_ticks_usec()
	main.launch(n - 1, d, 0.0)
	r["request_ms"] = snappedf((Time.get_ticks_usec()-launch_us)/1000.,.01)
	# fly at 8x until detonation
	Game.time_scale = 8.0
	var t0 := Time.get_ticks_msec()
	while main.state == main.State.FLIGHT and Time.get_ticks_msec() - t0 < 30000:
		await get_tree().process_frame
	r["detonated"] = main.explosion != null and not main._waiting_for_range
	r["flight_and_layout_ms"] = Time.get_ticks_msec()-t0
	if Args.has("trace_matrix"):
		print("QA FX ", idx + 1, " state=", main.state)
	# watch the explosion: real-time first second (flash), then accelerated
	Game.time_scale = 1.0
	var frames := 0
	var t1 := Time.get_ticks_msec()
	var worst := 0.0
	var last := t1
	while Time.get_ticks_msec() - t1 < int(hold * 1000.0):
		if Time.get_ticks_msec() - t1 > 800:
			Game.time_scale = 16.0
		await get_tree().process_frame
		var now := Time.get_ticks_msec()
		worst = maxf(worst, float(now - last))
		last = now
		frames += 1
	var secs := (Time.get_ticks_msec() - t1) / 1000.0
	r["fps"] = snappedf(frames / maxf(secs, 0.001), 0.1)
	if main.explosion and Args.has("arrival_check"):
		var arrival: float = main.explosion.t_shock_obs
		if main.state == main.State.EXPLOSION and main.explosion.age < arrival-.32:
			main._seek_replay(arrival-.32)
			Game.time_scale = 1.
			Game.paused = false
		var mark := Time.get_ticks_msec()
		while main.state == main.State.EXPLOSION and main.explosion.age < arrival+.51 and Time.get_ticks_msec()-mark < 4000:
			await get_tree().process_frame
		r["reached"] = main.state == main.State.DESTROYED or main.explosion.age >= arrival
	r["worst_ms"] = worst
	r["age"] = snappedf(main.explosion.age if main.explosion else -1.0, 0.1)
	r["p_bunker_psi"] = snappedf(main.explosion.p_obs if main.explosion else 0.0, 0.001)
	r["destroyed"] = main.state == main.State.DESTROYED
	r["errors"] = _log.errors - err0
	r["nodes"] = _nodes()
	# every bomb has a recording: the explosion must play it (sample mode, decided at detonation)
	var snd: Node = main.get("sound")
	r["audio"] = String(snd.get("_mode")) if snd else "none"
	r["ok"] = bool(r["detonated"]) and float(r["age"]) > 0.0 and int(r["errors"]) == 0 \
			and snd != null and r["audio"] == "sample" and bool(r.get("reached",true))
	if idx % 6 == 0 and not Args.has("repeat"):
		if Args.has("trace_matrix"):
			print("QA CAPTURE ", idx + 1, " drawable=", DisplayServer.window_can_draw())
		await _capture(out.path_join("qa_%02d_%s_%s.png" % [n, dm, tod_s]))
	Game.time_scale = 1.0
	main.reset_scene()
	if Args.has("trace_matrix"):
		print("QA RESET ", idx + 1)
	var settle := 24 if Args.has("repeat") else 5
	for j in settle:
		await get_tree().process_frame
	r["idle_nodes"] = _nodes()
	r["idle_all_nodes"] = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	r["idle_mb"] = snappedf(Performance.get_monitor(Performance.MEMORY_STATIC)/1048576.,.01)
	r["idle_video_mb"] = snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)/1048576.,.01)
	return r


# A hidden window can stop emitting frame_post_draw while the engine is
# still ticking. Do not silently drop evidence or hang the entire matrix.
func _capture(path: String) -> void:
	var deadline := Time.get_ticks_msec() + 12000
	var draw := [false]
	var seen := func() -> void: draw[0] = true
	RenderingServer.frame_post_draw.connect(seen, CONNECT_ONE_SHOT)
	while not draw[0] and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if not draw[0]:
		if RenderingServer.frame_post_draw.is_connected(seen):
			RenderingServer.frame_post_draw.disconnect(seen)
		push_error("QA capture stalled: %s drawable=%s" % [path.get_file(), DisplayServer.window_can_draw()])
		return
	var img := get_viewport().get_texture().get_image()
	if img == null or img.is_empty() or img.save_png(path) != OK:
		push_error("QA capture did not save: " + path.get_file())


func _features(out: String) -> void:
	# slow motion, pause, cinematographer, director angles, HUD, language, time of day, humidity
	main.launch(10, 25.0, 10.0)
	Game.time_scale = 8.0
	var limit := Time.get_ticks_msec()+45000
	while main.state == main.State.FLIGHT and Time.get_ticks_msec()<limit:
		await get_tree().process_frame
	if not main.explosion:
		results.append({"feature_test":true,"ok":false,"error":"feature launch timed out"})
		return
	Game.time_scale = 0.05
	for i in 20:
		await get_tree().process_frame
	var a0: float = main.explosion.age
	Game.paused = true
	for i in 20:
		await get_tree().process_frame
	var paused_ok: bool = absf(main.explosion.age - a0) < 0.01 + 0.05 * 20.0 / 60.0
	Game.paused = false
	Game.time_scale = 4.0
	main.cam.set_cine(true)
	for k in [1, 2, 3, 4]:
		main.cam.director_angle(k, main.explosion.gz, main.explosion.prof.cloud_top, main.explosion.prof.cap_r)
		for i in 15:
			await get_tree().process_frame
	main.cam.set_cine(false)
	var video_ok := await _video_features(out)
	if main.ui:
		main.ui.set_hud_visible(false)
		await get_tree().process_frame
		main.ui.set_hud_visible(true)
		Game.set_language("en")
		await get_tree().process_frame
		await _capture(out.path_join("qa_hud_en.png"))
		Game.set_language("ru")
	for t in 4:
		Game.tod = t
		main.env_ctl.apply_tod(t)
		await get_tree().process_frame
	main.env_ctl.set_humidity(0.9)
	await get_tree().process_frame
	main.env_ctl.set_humidity(0.55)
	results.append({"feature_test": true, "paused_ok": paused_ok, "video_ok": video_ok, "ok": paused_ok and video_ok})
	print("QA features paused_ok=%s video_ok=%s" % [paused_ok, video_ok])


## v2 video tools on the running explosion: every view (ground cameras, fireball, binoculars, split,
## director angles), the overlays, the slow-motion hold; back to the bunker at the end.
func _video_features(out: String) -> bool:
	var vd: VideoDirector = main.get("video")
	if vd == null or main.explosion == null:
		return false
	var ok := true
	var saved := {}
	for k: String in ["rings", "scale", "countdown", "timecode"]:
		saved[k] = VideoSettings.get_value(k)
		VideoSettings.set_value(k, true)
	for v: String in VideoCameras.ALL_VIEWS:
		vd.set_view(v)
		for i in 12:
			await get_tree().process_frame
		var cp: Vector3 = main.cam.global_position
		var good := true
		if VideoCameras.is_ground_view(v):
			good = main.cam.pose_source.is_valid() and cp.length() > 50.0 and main.cam.cine
		elif v == "split":
			good = vd.split != null and vd.split.visible and get_viewport().disable_3d
		elif v == "bunker":
			good = not main.cam.cine and cp.length() < 5.0
		elif v == "zoom":
			good = main.cam.pose_source.is_valid() and cp.length() < 5.0 and main.cam.fov < 60.0
		if v in ["house", "split"]:
			await _capture(out.path_join("qa_video_%s.png" % v))
		print("QA video view=%s ok=%s cam=%s fov=%.1f" % [v, good, str(cp.round()), main.cam.fov])
		ok = ok and good
	# slow-motion hold and release
	vd.set_view("bunker")
	Game.time_scale = 1.0
	vd.toggle_slowmo()
	# (the hold ramps in over 0.5 s of video and the release ramps out: review c1)
	var held := false
	for i in 120:
		await get_tree().process_frame
		if vd.slowmo.enabled and vd.rate < 0.1:
			held = true
			break
	var r_held := vd.rate
	vd.toggle_slowmo()
	var released := false
	for i in 400:
		await get_tree().process_frame
		if vd.rate > 0.9:
			released = true
			break
	print("QA video slowmo_hold=%s rate=%.3f released=%s rate=%.3f" % [held, r_held, released, vd.rate])
	ok = ok and held and released and not get_viewport().disable_3d
	for k: String in saved:
		VideoSettings.set_value(k, saved[k])
	return ok

extends RefCounted
## --entry_test [--out path] drives both routes from the real main scene.
## No preference file or simulated Windows input. Use a Dummy driver for stills.
const RoomCues := preload("res://scripts/core/room_cues.gd")
var host: Node
var tree: SceneTree
var failures := 0
var checks := 0


func expect(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FAIL watch ", label)


func key(code: Key) -> void:
	var press := InputEventKey.new()
	press.keycode = code
	press.pressed = true
	var release := press.duplicate() as InputEventKey
	release.pressed = false
	host.get_viewport().push_input(press)
	host.get_viewport().push_input(release)
	await tree.process_frame


func capture(label: String) -> void:
	if not Args.has("out") or DisplayServer.get_name() == "headless":
		return
	for i in 12:
		await tree.process_frame
	await RenderingServer.frame_post_draw
	var img := host.get_viewport().get_texture().get_image()
	var dir := Args.get_str("out", OS.get_user_data_dir())
	DirAccess.make_dir_recursive_absolute(dir)
	expect(img.save_png(dir.path_join(label + ".png")) == OK, "saved " + label)


func glance_at(code: Key, id: int, label: String) -> void:
	await key(code)
	var limit := Time.get_ticks_msec()+2600
	while not host.cam._glide.is_empty() and Time.get_ticks_msec() < limit:
		await tree.process_frame
	expect(host.cam.glance == id and host.cam._glide.is_empty(),label)
	await capture(label)
	print("WATCH glance=",label," pose=",host.cam.global_position," yaw=",rad_to_deg(host.cam.yaw)," pitch=",rad_to_deg(host.cam.pitch)," lens=",host.cam.fov)


func title_up() -> void:
	var started := Time.get_ticks_msec()
	while host.lobby.title.is_loading and Time.get_ticks_msec() - started < 45000:
		await tree.process_frame
	expect(host.lobby.title.active and not host.lobby.title.is_loading, "ready to choose")
	expect(not host.ui.is_menu_visible() and not host.ui.is_hud_visible(), "no overlays")
	expect(not host.cam.look_enabled and not host.video.is_processing_unhandled_input(), "no camera input")
	expect(not host.launcher.visible and host.explosion == null, "no flight")
	expect(host.ui._toasts.get_child_count() == 0, "no stale toasts")
	expect(Game.tod == Game.TimeOfDay.NIGHT, "night")
	expect(Game.selected_bomb == host.lobby.EXHIBIT, "watch scene")
	if DisplayServer.get_name() != "headless":
		while host.lobby.title._open < .999 and Time.get_ticks_msec() - started < 45000:
			await tree.process_frame


func run(parent: Node) -> void:
	host = parent
	tree = host.get_tree()
	if Args.has("device_probe"):
		expect(AudioServer.is_bus_mute(0), "native probe is silent")
	var home: Node = host.lobby.title
	var first: int = host.lobby._saved.bomb
	var menu: Node = host.ui.menu
	await title_up()
	if Args.has("watch_timing"):
		# Make sure an exception in the sampler cannot strand an open
		# test window while the runner waits for its external timeout.
		var limit := 42.0 if Args.has("short_timing") else 125.0
		tree.create_timer(limit).timeout.connect(_timing_expired)
		await measure_watch()
		return
	expect(not home.muted or not OS.has_environment("AB_SILENT_CAPTURE"), "intentional stills")
	await capture("watch_ru")
	await key(KEY_L)
	expect(Game.lang == "en", "language")
	await key(KEY_DOWN)
	expect(home.cursor == 1, "selection")
	await capture("watch_en")
	await key(KEY_F9)
	expect(home.modal and host.ui.controls.visible and Game.paused, "settings block")
	await key(KEY_DOWN)
	expect(home.cursor == 1, "no bleed into menu")
	await capture("watch_settings")
	await key(KEY_ESCAPE)
	expect(not home.modal and not Game.paused, "close settings")
	await key(KEY_ESCAPE)
	expect(host.ui.is_quit_dialog_open() and home.modal, "quit modal")
	await key(KEY_ESCAPE)
	await key(KEY_L)
	await key(KEY_UP)
	await key(KEY_ENTER)
	expect(host.lobby.episode and not home.active and host.cam.look_enabled, "start")
	expect(host.flight_remaining() > 5. and host.video._age() < -5., "negative time")
	expect(not host.launcher.visible and not host.ui.is_hud_visible(), "room only")
	await key(KEY_SPACE)
	var frozen: float = host.flight_remaining()
	for i in 6:
		await tree.process_frame
	expect(Game.paused and is_equal_approx(frozen, host.flight_remaining()), "prelude pause")
	await capture("watch_open")
	var origin: Transform3D = host.cam.global_transform
	var width: float = host.cam.fov
	await glance_at(KEY_Z,1,"watch_monitor")
	expect(is_equal_approx(host.cam.fov,29.),"monitor lens")
	await glance_at(KEY_X,2,"watch_glass")
	expect(is_equal_approx(host.cam.fov,27.),"glass lens")
	await glance_at(KEY_X,0,"watch_return")
	expect(host.cam.global_transform.is_equal_approx(origin) and is_equal_approx(width,host.cam.fov),"return player pose")
	expect(Game.paused and is_equal_approx(frozen, host.flight_remaining()),"inspection never advances a pause")
	await key(KEY_SPACE)
	if not Args.has("entry_realtime"):
		host.lobby.prelude = .04
	var deadline := Time.get_ticks_msec() + 18000
	while (host.explosion == null or host.explosion.age < .6) and Time.get_ticks_msec() < deadline:
		await tree.process_frame
	expect(host.explosion != null and not host.launcher.visible, "single event")
	if host.explosion:
		await key(KEY_SPACE)
		expect(Game.paused and host.video._age() > .5, "running watch")
		await capture("watch_event")
		host._seek_replay(12.)
		await capture("watch_12s")
		await glance_at(KEY_Z,1,"watch_offline")
		var receiver: Node = host.bunker.station
		var cut: float = receiver.monitor_cut(host.video)
		var search := RoomCues.rescan(cut,host.explosion.t_shock_obs)
		expect(not is_finite(RoomCues.rescan(INF,23.)), "no receiver without a street")
		expect(not is_finite(RoomCues.rescan(2.,6.)), "no search in a short scene")
		expect(is_finite(search), "lost porch attempts sync in the opening watch")
		if is_finite(search):
			host._seek_replay(search+.45)
			await capture("watch_search")
			var scan: float = receiver.screens[0].get_shader_parameter("search_time")
			expect(absf(scan-.45/RoomCues.SEEK_RELEASE)<.002,"search on timeline")
			expect(float(receiver.desk.get_shader_parameter("receiver_glow"))>.5,"search catches worn steel")
			expect(receiver._street == null or receiver._street.render_target_update_mode == SubViewport.UPDATE_DISABLED,"no stale porch render")
			host._seek_replay(search+2.)
			await capture("watch_silent")
			expect(float(receiver.screens[0].get_shader_parameter("search_time"))>1.67,"search release")
			expect(is_zero_approx(float(receiver.desk.get_shader_parameter("receiver_glow"))),"dark receiver no green bounce")
			host._seek_replay(search+.45)
			await capture("watch_search_reverse")
			expect(is_equal_approx(float(receiver.screens[0].get_shader_parameter("search_time")),scan),"same tube on a reverse seek")
		await key(KEY_HOME)
		expect(host.cam.glance == 0 and host.cam.target_fov > 72.,"home resets inspection")
		var at_wall: float = host.explosion.t_shock_obs
		host._seek_replay(at_wall+RoomCues.GRIT-.29)
		await capture("watch_grit")
		expect(host.bunker.dust.visible,"delayed plaster in the window")
		host._seek_replay(at_wall+RoomCues.GRIT+.14)
		await capture("watch_sill")
		host._seek_replay(at_wall+10.)
		expect(not host.bunker.dust.visible,"no shower retained in a later frame")
		host._seek_replay(12.)
		await key(KEY_F1)
		expect(host.ui.is_hud_visible(), "optional hud")
	await key(KEY_TAB)
	await title_up()
	await key(KEY_TAB)
	expect(not home.active and not host.lobby.episode and menu.visible, "terminal")
	expect(Game.selected_bomb == first and menu.home_button.visible, "restore default")
	await capture("terminal_ru")
	Game.set_language("en")
	await capture("terminal_en")
	Game.set_language("ru")
	menu.select_bomb(6)
	menu.set_distance(3.)
	menu.set_azimuth(16.)
	VideoSettings.set_value("rings", true)
	menu.home_button.pressed.emit()
	await title_up()
	await key(KEY_TAB)
	expect(Game.selected_bomb == 6 and is_equal_approx(Game.distance_km, 3.), "saved selection")
	expect(is_equal_approx(Game.azimuth_deg, 16.) and VideoSettings.rings, "saved view")
	menu.home_button.pressed.emit()
	await title_up()
	home._list[0].pressed.emit()
	await tree.process_frame
	expect(host.lobby.episode and host.flight_remaining() > 5., "repeat from start")
	await key(KEY_R)
	await title_up()
	await tree.process_frame
	print("WATCH ", checks - failures, " passed, ", failures, " failed")
	tree.quit(0 if failures == 0 else 1)


## A continuous real-time pass through the production title. Keep every
## frame interval in memory. Readback and disk I/O follow the last sample.
## --feed_off is an A/B measurement of the small receiver, in this test only.
func measure_watch() -> void:
	var win := tree.root
	var target := Vector2i(2560,1440)
	if win.size != target:
		win.content_scale_size = target
		win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		win.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	var station: Node = host.bunker.station
	var on := not Args.has("feed_off")
	station.set_monitor(on)
	for i in 75:
		await RenderingServer.frame_post_draw
	var ready := win.get_texture().get_image()
	expect(ready.get_size() == target,"1440p title")
	for i in 15:
		await RenderingServer.frame_post_draw
	var times := PackedFloat64Array()
	var steps := PackedFloat64Array()
	var qualities := PackedInt32Array()
	var steps_scale := PackedFloat32Array()
	var feeds := PackedInt32Array()
	var maximum := Time.get_ticks_msec()+132000
	var end := 18. if Args.has("short_timing") else 110.
	var arrival := 0.
	var ground := 0.
	var signal_end := 0.
	var pre := [0]
	var sample := func() -> void: pre[0] = Time.get_ticks_usec()
	RenderingServer.frame_pre_draw.connect(sample)
	var slices := PackedFloat64Array()
	var start := Time.get_ticks_usec()
	var last := start
	await key(KEY_ENTER)
	expect(host.lobby.episode,"real-time entry")
	while Time.get_ticks_msec() < maximum:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		var t: float = host.video._age()
		times.append(t)
		steps.append((now-last)*0.001)
		slices.append((now-int(pre[0]))*0.001)
		qualities.append(Game.quality)
		steps_scale.append(host._q_live)
		feeds.append(station._video_frame)
		last = now
		if host.explosion and arrival <= 0.:
			arrival = host.explosion.t_shock_obs
			ground = host.explosion.t_seismic_obs
			signal_end = station._cut
			end = 7. if Args.has("short_timing") else arrival+9.
		if t >= end:
			break
	RenderingServer.frame_pre_draw.disconnect(sample)
	var proof := win.get_texture().get_image()
	var stat: Dictionary = VolumeFX.current.stats() if VolumeFX.current else {}
	expect(proof.get_size() == target and stat.get("full",Vector2i.ZERO) == target,"1440p scene")
	expect(arrival > 0. and times[-1] >= end,"complete timeline")
	var out := Args.get_str("out","")
	expect(not out.is_empty(),"timing output directory")
	if not out.is_empty():
		DirAccess.make_dir_recursive_absolute(out)
		var result := {"age": times, "ms": steps, "draw_ms": slices, "quality": qualities, "steps_scale": steps_scale, "feed": feeds, "monitor": on,
				"arrival": arrival, "seismic": ground, "signal_end": signal_end, "readback": str(proof.get_size()),
				"wall_s": (last-start)*.000001, "volume": stat, "title": str(ready.get_size())}
		var file := FileAccess.open(out.path_join("watch_timing.json"),FileAccess.WRITE)
		expect(file != null,"open timing file")
		if file:
			file.store_string(JSON.stringify(result))
			file.close()
		expect(proof.save_png(out.path_join("last.png")) == OK,"end image")
	print("CONTINUOUS frames=",times.size()," feed=",on," arrival=",arrival," end=",times[-1]," target=",stat.get("full","")," wall_ms=",(last-start)*.001)
	print("WATCH ", checks-failures," passed, ",failures," failed")
	tree.quit(0 if failures == 0 else 1)


func _timing_expired() -> void:
	push_error("Continuous title sampler timed out")
	tree.quit(1)

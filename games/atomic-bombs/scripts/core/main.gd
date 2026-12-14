extends Node3D
## Main scene: builds the world, bunker, camera, launcher, explosion system, range objects,
## UI and audio; runs the game loop (menu -> flight -> explosion), input, auto-quality,
## movie/cinematic mode and the deterministic test rig.

const BlastParams = preload("res://scripts/audio/blast_params.gd")
const BlastSamples = preload("res://scripts/audio/blast_samples.gd")

enum State { MENU, FLIGHT, EXPLOSION, DESTROYED }

const UI_PATH := "res://scripts/ui/ui_root.gd"
const SOUND_PATH := "res://scripts/audio/sound_manager.gd"
const RANGE_PATH := "res://scripts/world/range_objects.gd"
## [range v2] the v2 range (scripts/world/range_v2, WS_RANGE) is the default; `--range v1` selects v1
const RANGE_V2_PATH := "res://scripts/world/range_v2/range_v2.gd"
const QA_DRIVER := preload("res://scripts/tools/qa_driver.gd")
const WatchClock := preload("res://scripts/core/watch_clock.gd")
const FirstWatch := preload("res://scripts/core/first_watch.gd")
var lobby: FirstWatch

## v2: the first frame after a detonation advances only to the first thermal peak (R7 trap 1)
var _first_explosion_frame := false
var env_ctl: EnvironmentCtl
var terrain: Terrain
var salt_city: Node3D
const SaltCity:=preload("res://scripts/city_v3/salt_town.gd")
var bunker: Bunker
var cam: PlayerCamera
var launcher: Launcher
var explosion: Explosion
var water: Node3D
var ui: Node
var sound: Node
var _windowed_mode := DisplayServer.WINDOW_MODE_WINDOWED   # restored when leaving full screen
var range_objs: Node3D

var state: int = State.MENU
var target_gz := Vector3.ZERO
var burst_point := Vector3.ZERO
var _world_ready := false
var _fps_acc := 0.0
var _fps_frames := 0
var _quality_cooldown := 0.0
var _q_live := 1.0               # current raymarch quality scale (g_quality)
var _destroyed_shown := false
var _shot_counter := 0
var _flight_bomb := -1
var _whiteout: ColorRect
var _whistling := false
## v2 video: cinematic views, slow motion, overlays (scripts/video, docs/v2/VIDEO_TOOLS.md)
var video: VideoDirector
var _room_mic_right := Vector3.RIGHT
var _launch_serial := 0
var _waiting_for_range := false
var _watch := WatchClock.new()
var _comparison := {}
var _resample := false
var _mic_resynced := false
var _trace_boot := false


func boot_mark(label: String) -> void:
	if not _trace_boot:
		return
	var rs := RenderingServer
	print("BOOTMARK ms=%d frame=%d step=%s mem_mib=%.1f tex_mib=%.1f mesh=%d surface=%d draw=%d special=%d" % [
		Time.get_ticks_msec(), Engine.get_frames_drawn(), label,
		OS.get_static_memory_usage()/1048576.,
		rs.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)/1048576.,
		rs.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_MESH),
		rs.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE),
		rs.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW),
		rs.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SPECIALIZATION)])


func _ready() -> void:
	print("BOOT main")
	# A package test can exercise the Windows driver without playing through
	# anyone's speakers. Only the test process's own Master bus is muted.
	if Args.has("entry_test") and Args.has("device_probe"):
		AudioServer.set_bus_mute(0, true)
		print("AUDIO DEVICE driver=", AudioServer.get_driver_name(), " muted=", AudioServer.is_bus_mute(0), " rate=", AudioServer.get_mix_rate())
	if Args.has("verify_package"):
		set_process(false)
		set_process_unhandled_input(false)
		var audit: RefCounted = load("res://scripts/tools/package_audit.gd").new()
		var valid: bool = audit.verify()
		print("READY" if valid else "FAIL package")
		get_tree().quit(0 if valid else 1)
		return
	var interactive := scene_file_path == "res://scenes/main.tscn" and not Game.is_movie
	interactive = interactive and not DisplayServer.get_name() == "headless"
	for arg in ["shots", "qa_matrix", "world_test", "autolaunch", "menu_drive", "ui_shot", "test_ui", "no_prefs"]:
		interactive = interactive and not Args.has(arg)
	Game.comfort.prepare(interactive and not Args.has("entry_test"))
	_trace_boot = Args.has("trace_boot")
	boot_mark("begin")
	if (interactive or Args.has("entry_test")) and not Args.has("terminal"):
		set_process(false)
		set_process_unhandled_input(false)
		lobby = FirstWatch.new(self)
		await lobby.stage(0)
	env_ctl = EnvironmentCtl.new()
	env_ctl.name = "Environment"
	add_child(env_ctl)
	if lobby:
		await lobby.stage(1)
	terrain = Terrain.new()
	terrain.name = "Terrain"
	add_child(terrain)
	boot_mark("terrain")
	bunker = Bunker.new()
	bunker.name = "Bunker"
	add_child(bunker)
	boot_mark("room")
	cam = PlayerCamera.new()
	cam.name = "Camera"
	cam.take_input = not (Args.has("shots") or Game.is_movie or Args.has("qa_matrix"))
	add_child(cam)
	launcher = Launcher.new()
	launcher.name = "Launcher"
	add_child(launcher)
	launcher.detonated.connect(_on_detonated)
	env_ctl.set_humidity(Game.humidity)
	if lobby:
		cam.look_enabled = false
		await lobby.stage(2)
	_load_optional_modules()
	_apply_comfort()
	boot_mark("modules")
	# eye white-out / glare from the flash (also present in movie and test-rig renders)
	var wl := CanvasLayer.new()
	wl.layer = 50
	add_child(wl)
	_whiteout = ColorRect.new()
	_whiteout.set_anchors_preset(Control.PRESET_FULL_RECT)
	_whiteout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_whiteout.color = Color(1.0, 0.98, 0.95, 0.0)
	wl.add_child(_whiteout)
	# v2 video: created after the camera, the range and the UI (its _process runs after theirs)
	video = VideoDirector.new()
	video.name = "Video"
	video.main = self
	video.microphone_changed.connect(_on_microphone_changed)
	video.replay_requested.connect(_seek_replay)
	video.comparison_changed.connect(_compare)
	add_child(video)
	if SaltCity.enabled():
		salt_city=SaltCity.new()
		salt_city.name="SaltLight"
		add_child(salt_city)
		salt_city.call("start",self)
	if Args.has("qa_matrix"):
		Game.is_test_rig = false
		var qa: Node = QA_DRIVER.new()
		qa.set("main", self)
		add_child(qa)
		qa.call_deferred("run")
		return
	if Args.has("shots"):
		Game.is_test_rig = true
		var rig := ShotRig.new()
		rig.main = self
		add_child(rig)
		rig.run.call_deferred()
		return
	if Args.has("world_test"):
		_run_world_test()
		return
	_start_game.call_deferred()


func _load_optional_modules() -> void:
	# [range v2] same node name and API either way (R7 8.3)
	var range_path := RANGE_PATH if Args.get_str("range", "v2") == "v1" else RANGE_V2_PATH
	if ResourceLoader.exists(range_path):
		var rs: Script = load(range_path)
		if rs:
			range_objs = rs.new()
			range_objs.name = "RangeObjects"
			add_child(range_objs)
			if range_objs.has_method("observation"):
				range_objs.layout_ready.connect(_dress_lot)
	if ResourceLoader.exists(SOUND_PATH):
		var ss: Script = load(SOUND_PATH)
		if ss:
			sound = ss.new()
			sound.name = "Sound"
			add_child(sound)
			sound.setup()
			# --audio_log: print every scheduled sound layer (and whether the synthesized event was used)
			sound.log_events = Args.has("audio_log")
	if ResourceLoader.exists(UI_PATH) and not Args.has("shots"):
		var us: Script = load(UI_PATH)
		if us:
			ui = us.new()
			ui.name = "UI"
			# main owns the mouse mode and the Tab key (camera look must follow the menu state)
			ui.manage_mouse = false
			ui.handle_tab_key = false
			add_child(ui)
			ui.setup(Game.bombs)
			ui.launch_requested.connect(_on_launch_requested)
			ui.reset_requested.connect(reset_scene)
			ui.quit_requested.connect(func() -> void: get_tree().quit())
			# the quit dialog pauses the game and needs the mouse cursor
			ui.quit_dialog_changed.connect(func(_open: bool) -> void: _update_mouse())
			ui.controls_changed.connect(func(_open: bool) -> void: _update_mouse())
			ui.setting_changed.connect(_on_setting_changed)
			ui.menu_visibility_changed.connect(func(_open: bool) -> void: _update_mouse())
			if lobby:
				ui.menu.home_button.show()
				ui.menu.home_pressed.connect(lobby.back)
				ui.show_menu(false)
				ui.set_hud_visible(false)


func _start_game() -> void:
	# Preload the requested scene once. A movie should never spend its first recorded
	# seconds rebuilding a completely different layout chosen by the menu.
	if Game.is_movie or Args.has("autolaunch"):
		Game.quality = Game.Quality.CINEMATIC
		Game.auto_quality = false
		Game.select_bomb(Args.get_int("bomb", 20) - 1)
		Game.distance_km = Args.get_float("dist", float(Game.bomb().get("rec_km", 20.0)))
		Game.azimuth_deg = Args.get_float("az", 0.0)
		Game.humidity = Args.get_float("humidity", Game.site_humidity(Game.bomb()))
		Game.humidity_manual = Args.has("humidity")
		var ti := Game.TOD_NAMES.find(Args.get_str("tod", Game.TOD_NAMES[Game.tod]))
		if ti >= 0:
			Game.tod = ti
	if lobby:
		await lobby.stage(3)
	await prepare_world(Game.tod, Game.selected_bomb)
	if salt_city and salt_city.get("failed"):return
	launcher.load_bomb(Game.bomb())
	if lobby:
		await lobby.stage(4)
	_place_range(Game.selected_bomb, Game.distance_km, Game.azimuth_deg)
	if sound:
		sound.set_ambience(true)
	if Game.is_movie or Args.has("autolaunch"):
		_movie_autopilot()
		return
	if lobby:
		await lobby.ready()
		set_process(true)
		set_process_unhandled_input(true)
		print("READY")
		if Args.has("entry_test") and Args.get_str("v3_qa","") in ["walkway","districts","drive","ordinary"]:
			var survey: RefCounted = load("res://scripts/tools/salt_prom_check.gd").new()
			await survey.call("run",self)
			return
		if Args.has("entry_test") and Args.has("v3_qa"):
			var audit: RefCounted = load("res://scripts/tools/salt_qa.gd").new()
			await audit.call("run", self)
			return
		if Args.has("entry_test"):
			var check: RefCounted = load("res://scripts/tools/entrance_test.gd").new()
			await check.run(self)
		elif Args.has("episode"):
			lobby._on_choice("play")
		return
	if ui:
		ui.show_menu(true)
	_update_mouse()
	print("READY")
	if Args.has("menu_drive"):
		_menu_drive()
	if Args.has("ui_shot"):
		# QA: screenshot of the terminal menu (optionally in English / another bomb)
		if Args.has("lang"):
			Game.set_language(Args.get_str("lang", "ru"))
		for i in 90:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var out := Args.get_str("out", OS.get_user_data_dir())
		DirAccess.make_dir_recursive_absolute(out)
		var p := out.path_join("ui_menu_%s.png" % Game.lang)
		print("SHOT ", p, " err=", get_viewport().get_texture().get_image().save_png(p))
		get_tree().quit()


## QA (clean-launch test via run.bat): drives the REAL terminal menu like a player would: selects a
## bomb, moves the logarithmic range slider, presses the Launch button, waits for the detonation and
## takes screenshots of every step. Run: run.bat -- --menu_drive [--bomb N] [--out DIR]
func _menu_drive() -> void:
	var out := Args.get_str("out", OS.get_user_data_dir().path_join("menu_drive"))
	DirAccess.make_dir_recursive_absolute(out)
	for i in 60:
		await get_tree().process_frame
	var ok := ui != null and ui.get("menu") != null
	print("MENU_DRIVE ui=", ok)
	if not ok:
		print("FAIL")
		get_tree().quit()
		return
	var menu: Node = ui.get("menu")
	await _menu_shot(out, "1_menu")
	menu.call("select_bomb", Args.get_int("bomb", 10) - 1)
	await get_tree().process_frame
	var slider: HSlider = menu.get("_dist_slider")
	slider.value = 0.57
	for i in 10:
		await get_tree().process_frame
	print("MENU_DRIVE bomb=", Game.selected_bomb + 1, " dist_km=", snappedf(Game.distance_km, 0.01))
	await _menu_shot(out, "2_slider")
	var btn: Button = menu.get("_launch_btn")
	btn.pressed.emit()
	var t0 := Time.get_ticks_msec()
	while state == State.FLIGHT and Time.get_ticks_msec() - t0 < 60000:
		await get_tree().process_frame
	await _menu_shot(out, "3_detonation")
	var t1 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t1 < 8000:
		await get_tree().process_frame
	await _menu_shot(out, "4_explosion")
	var good := explosion != null and explosion.age > 5.0
	print("MENU_DRIVE launched=", explosion != null, " age=", snappedf(explosion.age if explosion else -1.0, 0.1))
	if sound:
		# the blast usually arrives later than 8 s: report whether its recording (or, for a bomb
		# without one, its synthesized event) is ready
		var syn: Dictionary = sound.call("_synth_ready", sound.get("_syn_key"))
		var smp: Dictionary = sound.get("_smp_plan")
		print("MENU_DRIVE audio sample=", not smp.is_empty(), " synth_ready=", not syn.is_empty(), " mode=", sound.get("_mode"))
		if Args.has("audio_log"):
			# wait for the blast to reach the bunker: the recording (front + tail) must be what plays
			var t2 := Time.get_ticks_msec()
			while not _blast_heard() and Time.get_ticks_msec() - t2 < 120000:
				await get_tree().process_frame
			await _menu_shot(out, "5_blast")
			print("MENU_DRIVE audio at blast arrival: mode=", sound.get("_mode"), " age=", snappedf(explosion.age if explosion else -1.0, 0.1))
			good = good and _blast_heard() and String(sound.get("_mode")) == ("sample" if not smp.is_empty() else "synth")
	print("READY" if good else "FAIL")
	get_tree().quit()


## The blast has reached the bunker: a recording's front fired, or the synthesized/generic mode
## was decided at the arrival.
func _blast_heard() -> bool:
	var m := String(sound.get("_mode"))
	if m == "sample":
		for ev: Array in sound.get("event_log"):
			if String(ev[1]) == "smp_front":
				return true
		return false
	return m != ""


func _menu_shot(out: String, name: String) -> void:
	await RenderingServer.frame_post_draw
	var p := out.path_join("menu_drive_%s.png" % name)
	print("SHOT ", p, " err=", get_viewport().get_texture().get_image().save_png(p))


# ------------------------------------------------------------------ world / targets

func prepare_world(tod_i: int, bomb_idx: int) -> void:
	Game.tod = tod_i
	env_ctl.apply_tod(tod_i)
	env_ctl.set_humidity(Game.humidity)
	bunker.set_night(tod_i == Game.TimeOfDay.NIGHT, env_ctl.base_exposure)
	var b := Game.bomb(bomb_idx)
	var snow := 1.0 if (bool(b.get("snow", false)) and Game.snow_override != 0) or Game.snow_override == 1 else 0.0
	RenderingServer.global_shader_parameter_set("g_snow", snow)
	_set_quality_scale(Game.quality_steps_scale())
	if not _world_ready:
		await FxResources.wait_ready(get_tree())
		boot_mark("noise")
		_warm_up_shaders()
		_world_ready = true
	for i in 3:
		await get_tree().process_frame
	if salt_city and not salt_city.get("built"):
		await salt_city.call("settle",Vector3.ZERO)
	boot_mark("world")


func _warm_up_shaders() -> void:
	# compile every explosion shader once (invisible, tiny) so the first detonation never hitches
	var b := Game.bomb(9)
	var ex := Explosion.new()
	ex.observer = Vector3.ZERO
	add_child(ex)
	ex.setup(b, Vector3(0, -5000, -400000), null, null, null)
	ex.set_age(1.0)
	await get_tree().process_frame
	await get_tree().process_frame
	ex.cleanup_globals()
	ex.queue_free()


func target_position(dist_km: float, az_deg: float) -> Vector3:
	var d := dist_km * 1000.0
	var az := deg_to_rad(az_deg)
	var x := sin(az) * d
	var z := -cos(az) * d
	return Vector3(x, TerrainMath.height(x, z), z)


func _burst_point(b: Dictionary, gz: Vector3) -> Vector3:
	var hob := float(b.get("burst_height_m", 0.0))
	return gz + Vector3(0, maxf(hob, 0.0), 0)


func _patch_extent(b: Dictionary) -> float:
	var prof := ExplosionProfile.new(b)
	var r := maxf(prof.crater_r * 4.0, float(b.get("profile", {}).get("dome_r", 0.0)) * 4.0)
	r = maxf(r, BlastPhysics.radius_for_pressure(prof.w_kt, 5.0, prof.surface) * 1.2)
	return clampf(r, 250.0, 6000.0)


func _place_range(bomb_idx: int, dist_km: float, az: float) -> void:
	var b := Game.bomb(bomb_idx)
	target_gz = target_position(dist_km, az)
	_setup_water(b, target_gz)
	terrain.set_patch(target_gz, _patch_extent(b))
	_setup_range_objects(b, target_gz)


func _dress_lot() -> void:
	terrain.dress_lot(range_objs.observation())


func _setup_range_objects(b: Dictionary, gz: Vector3) -> void:
	bunker.station.begin_take()
	if range_objs == null or not range_objs.has_method("setup") or Args.has("norange"):
		return
	var prof := ExplosionProfile.new(b)
	var exclude := 0.0
	if water:
		exclude = (water as WaterPond).radius
	var opts := {
		"nuclear": prof.nuclear, "conventional": prof.conventional,
		"fireball_r": prof.r_fb_max, "crater_r": prof.crater_r,
		"blast_scale": prof.blast_yield() / maxf(prof.w_kt, 1e-9),
		"exclude_r": exclude,
		"tower": prof.kind == ExplosionProfile.Kind.NUCLEAR_TOWER,   # [range v2] shot tower at ground zero
		"wind": prof.a("wind", [2.5, -1.5]),   # [range v2] smoke columns drift like the cloud (explosion.gd wind_v)
		"sync": Game.is_test_rig or Game.is_movie or Args.has("autolaunch")}
	# [v2-video] camera views pin the range density: the same anchors at every quality preset
	opts = VideoDirector.range_setup_opts(opts)
	opts["observation_set"] = not Args.has("no_foreground")
	boot_mark("layout_begin")
	range_objs.setup(gz, prof.w_kt, prof.hob, prof.surface, Game.humidity, opts)
	boot_mark("layout_requested")


func _setup_water(b: Dictionary, gz: Vector3) -> void:
	if water:
		water.queue_free()
		water = null
	RenderingServer.global_shader_parameter_set("g_water", Vector4(0, 0, 0, -10000))
	if String(b.get("medium", "")) != "water":
		return
	water = WaterPond.new()
	add_child(water)
	var base := float(b.get("profile", {}).get("pond_radius_m", 4000.0))
	(water as WaterPond).setup(gz, WaterPond.effective_radius(gz, base))


func detonate_now(bomb_idx: int, dist_km: float, az_deg: float) -> Explosion:
	clear_explosion()
	var b := Game.bomb(bomb_idx)
	var gz := target_position(dist_km, az_deg)
	target_gz = gz
	_setup_water(b, gz)
	terrain.set_patch(gz, _patch_extent(b))
	_setup_range_objects(b, gz)
	explosion = Explosion.new()
	explosion.name = "Explosion"
	explosion.observer = Vector3.ZERO
	add_child(explosion)
	explosion.setup(b, gz, env_ctl, bunker, cam)
	launcher.visible = false
	return explosion


func clear_explosion() -> void:
	_watch.clear()
	_comparison.clear()
	_resample = false
	_first_explosion_frame = false
	if explosion:
		explosion.cleanup_globals()
		explosion.queue_free()
		explosion = null
	env_ctl.reset_adaptation()
	cam.sample_reaction(-1., -1., 0.)
	bunker.station.begin_take()
	bunker.reset_state()
	if sound:
		sound.stop_all()
	if range_objs and "ambient_time" in range_objs:
		range_objs.ambient_time = -1.


func after_age_set(_ex: Explosion, _dt: float) -> void:
	if range_objs and range_objs.has_method("set_age") and explosion:
		if "flash_gain" in range_objs:
			range_objs.flash_gain = explosion.flash_gain
		if "ambient_time" in range_objs and range_objs.ambient_time != maxf(_ex.age, 0.):
			range_objs.ambient_time = maxf(_ex.age, 0.)
		range_objs.set_age(explosion.age)
	if video and not video.is_comparing():
		video.on_age(_ex)   # v2 video
	bunker.station.update_feed(video, cam, _ex.age, Game.is_test_rig)
	bunker.station_pose(_ex.age, _ex.age-_ex.t_seismic_obs, _ex.age-_ex.t_shock_obs, _ex.p_obs)
	if cam.cine or cam.pose_source.is_valid():
		# External shots provide their own motion. An echo sampled in the room
		# must never freeze on the free camera when switching during a shake.
		cam.shake = 0.
		cam.tremor = 0.
	elif not Game.is_test_rig or Args.has("reaction"):
		cam.sample_reaction(_ex.age-_ex.t_seismic_obs, _ex.age-_ex.t_shock_obs, _ex.p_obs)


# ------------------------------------------------------------------ game flow

func _playback_rate() -> float:
	return _watch.speed * Game.time_scale * (video.rate if video else 1.)


func _watch_cuts() -> PackedFloat64Array:
	var points := PackedFloat64Array([explosion.t_seismic_obs,
		bunker.station.monitor_cut(video), explosion.t_shock_obs])
	if video:
		points.append(video.get_watch_cut())
	return points


func _toggle_wait() -> void:
	var label := "watch.cancel"
	if _watch.active:
		_watch.clear()
	elif video and video.slowmo.enabled:
		label = "watch.slow"
	elif _watch.arm(explosion.age, _watch_cuts(), explosion.t_shock_obs):
		label = "watch.on"
		Game.time_scale = 1.
		Game.paused = false
	else:
		label = "watch.close"
	if ui:
		ui.show_toast(Game.tr_key(label))


## Seek across picture, ear, room, street and weather on the same display
## frame. The camera may have changed, so meter the requested age again.
func _seek_replay(t: float) -> void:
	if not is_finite(t) or t < 0. or not explosion or state != State.EXPLOSION:
		return
	if not _comparison.is_empty() or Game.is_movie:
		return
	Game.paused = true
	_first_explosion_frame = false
	_watch.clear()
	# Free-running GPU particles cannot be rewound to a different take.
	launcher.smoke.visible = false
	_resample = true
	_mic_resynced = false
	if sound:
		sound.update_age(explosion.age, 0.)
	if video:
		video.pre_age(explosion, t, 0.)
	explosion.display_dt = 0.
	explosion.seek_exposure(t)
	explosion.set_age(t)
	after_age_set(explosion, 0.)
	if video and video.refine_age(explosion, t):
		explosion.set_age(t)
		after_age_set(explosion, 0.)
	if VolumeFX.current:
		VolumeFX.current.request_reset()
	if sound and not _mic_resynced:
		sound.resync_age(t)
	_resample = false
	_update_hud()


## B freezes the actual take. Only the image visits the undisturbed set.
## Do not switch a severed microphone back to the street, seek live players,
## replace the replay marker or re-arm an already heard cue on release.
func _compare(before: bool, restore_t: float) -> void:
	if not explosion or Game.is_movie:
		return
	if before:
		_comparison = {"eye": explosion.snapshot_eye(), "paused": Game.paused, "trail": launcher.smoke.visible,
			"hud": ui.hud.visible if ui else false}
		launcher.smoke.visible = false
		launcher.smoke.speed_scale = 0.
		Game.paused = true
		if sound:
			sound.update_age(restore_t, 0.)
		if ui:
			ui.hud.visible = false
		explosion.display_dt = 0.
		env_ctl.exposure_override = -1.
		explosion.seek_exposure(-1.)
		explosion.set_age(-1.)
		after_age_set(explosion, 0.)
		_whiteout.color.a = 0.
	elif not _comparison.is_empty():
		Game.paused = _comparison.paused
		launcher.smoke.visible = _comparison.trail
		launcher.smoke.speed_scale = 0. if Game.paused else _playback_rate()
		if ui:
			ui.hud.visible = _comparison.hud
		explosion.restore_eye(_comparison.eye)
		explosion.set_age(restore_t)
		after_age_set(explosion, 0.)
		_comparison.clear()
		if sound:
			sound.update_age(restore_t, 0. if Game.paused else _playback_rate())
		_update_hud()
	if VolumeFX.current:
		VolumeFX.current.request_reset()


func _on_launch_requested(bomb_index: int, dist_km: float, az_deg: float) -> void:
	launch(bomb_index, dist_km, az_deg)


## The opening watch starts in a room that is already lit and populated.
## Keep the normal clock, camera and listening point, with no flight in progress.
func start_observation() -> void:
	var t0 := Time.get_ticks_usec()
	_launch_serial += 1
	_flight_bomb = Game.selected_bomb
	burst_point = _burst_point(Game.bomb(), target_gz)
	_destroyed_shown = false
	_waiting_for_range = false
	launcher.visible = false
	state = State.FLIGHT
	if sound:
		sound.set_microphone(Vector3.ZERO, cam.global_basis.x, false)
	if video:
		video.on_launch(_flight_bomb)
	var t1 := Time.get_ticks_usec()
	if sound:
		_prepare_blast_sound(_flight_bomb)
		if sound.has_method("begin_observation"):
			sound.begin_observation()
	var t2 := Time.get_ticks_usec()
	_update_mouse()
	if _trace_boot:
		print("CUE start us camera=",t1-t0," sound=",t2-t1," input=",Time.get_ticks_usec()-t2)


func flight_remaining() -> float:
	return lobby.prelude if lobby and lobby.episode else launcher.time_to_detonation()


func launch(bomb_index: int, dist_km: float, az_deg: float) -> void:
	if lobby:
		lobby.end_episode()
	if video and video.is_comparing():
		video.compare_before(false)
	Game.paused = false
	_launch_serial += 1
	var request := _launch_serial
	Game.selected_bomb = bomb_index
	Game.distance_km = dist_km
	Game.azimuth_deg = az_deg
	clear_explosion()
	_destroyed_shown = false
	var b := Game.bomb(bomb_index)
	if not Game.humidity_manual:
		# historical site conditions by default (Wilson clouds over the Pacific shots, dry Nevada)
		env_ctl.set_humidity(Game.site_humidity(b))
	var snow := 1.0 if (bool(b.get("snow", false)) and Game.snow_override != 0) or Game.snow_override == 1 else 0.0
	RenderingServer.global_shader_parameter_set("g_snow", snow)
	launcher.visible = true
	launcher.load_bomb(b)
	_place_range(bomb_index, dist_km, az_deg)
	burst_point = _burst_point(b, target_gz)
	_flight_bomb = bomb_index
	cam.home_yaw = deg_to_rad(-az_deg)
	if not (cam.cine or cam.pose_source.is_valid() or Game.is_movie or Args.has("autolaunch")):
		cam.set_look(cam.home_yaw,deg_to_rad(PlayerCamera.DESK_PITCH))
	state = State.FLIGHT
	if ui:
		ui.show_menu(false)
		if ui.has_method("show_destroyed"):
			ui.show_destroyed(false)
	_update_mouse()
	# A snapshot must exist before the camera and microphone are chosen. Late
	# callbacks from a cancelled launch must never start another take.
	_waiting_for_range = range_objs != null and not Args.has("norange") and range_objs.has_method("is_ready")
	if _waiting_for_range:
		while not range_objs.is_ready():
			await get_tree().process_frame
			if request != _launch_serial:
				return
		_waiting_for_range = false
	if sound and sound.has_method("set_microphone"):
		sound.set_microphone(Vector3.ZERO, cam.global_basis.x, false)
	if video:
		video.on_launch(bomb_index)   # v2 video: the view's camera (and listening point) for this launch
	var contact := float(b.get("burst_height_m", 0.0)) <= 3.0
	launcher.launch(target_gz, burst_point, dist_km, contact)
	_whistling = false
	if sound:
		# (no UI "launch" chirp here: the player asked for the beep at the rocket launch to go;
		# the launch is heard as the recorded rocket ignition)
		sound.rocket_start(launcher.current_position())
		_prepare_blast_sound(bomb_index)


func _on_detonated(_burst: Vector3) -> void:
	var t0 := Time.get_ticks_usec()
	var b := Game.bomb(_flight_bomb)
	explosion = Explosion.new()
	explosion.name = "Explosion"
	explosion.observer = Vector3.ZERO
	add_child(explosion)
	explosion.setup(b, target_gz, env_ctl, bunker, cam)
	var t1 := Time.get_ticks_usec()
	_first_explosion_frame = true
	state = State.EXPLOSION
	if sound:
		_room_mic_right = cam.global_basis.x
		sound.rocket_stop()
		sound.whistle_stop()
		if String(sound.get("_syn_key")) != _synth_key(_flight_bomb, _listen_ground_m()):
			# time of day or humidity changed during the flight: adapt the recording to the new
			# atmosphere now (cheap; a bomb without a recording starts its synthesis late)
			_prepare_blast_sound(_flight_bomb)
		sound.on_detonation(_sound_event())
	if _trace_boot:
		print("CUE event us layers=",t1-t0," sound=",Time.get_ticks_usec()-t1)


func _sound_event() -> Dictionary:
	var sd := {
		"yield_kt": explosion.prof.w_kt, "distance_m": explosion.obs_dist,
		"t_seismic": explosion.t_seismic_obs, "t_shock": explosion.t_shock_obs,
		"p_psi": explosion.p_obs, "nuclear": explosion.prof.nuclear,
		"kind": String(Game.bomb(_flight_bomb).get("burst_type", "")), "megaton": explosion.prof.w_kt >= 1000.0,
		"hob_m": maxf(explosion.prof.hob, 0.0),
		"synth_key": _synth_key(_flight_bomb, _listen_ground_m()),
		"range_node": range_objs if not Args.has("norange") else null,
		"sound_seed": Args.get_int("sound_seed", 0),
		"listener": explosion.observer, "listener_right": _room_mic_right,
		"monitor_cut": bunker.station.monitor_cut(video),
		"external_mic": false, "humidity": Game.humidity,
	}
	return video.listener_override(sd, explosion) if video else sd


## Loss of the street feed and a seek back through the same transition both
## need a full cue sheet at the new listener and the original room orientation.
func _on_microphone_changed(age: float) -> void:
	if not sound or not is_instance_valid(explosion) or state != State.EXPLOSION:
		return
	sound.switch_microphone(_prepared_blast(_flight_bomb), _sound_event(), age, Game.paused)
	_mic_resynced = _resample


## The blast this bomb makes at this distance: its recording adapted to the distance, time of day,
## humidity and bearing (BlastSamples); a bomb without a recording is synthesized while the booster
## flies (BlastSynth).
func _prepare_blast_sound(bomb_index: int) -> void:
	sound.prepare_blast(_prepared_blast(bomb_index))


func _prepared_blast(bomb_index: int) -> Dictionary:
	var b := Game.bomb(bomb_index)
	var gd := _listen_ground_m()
	var tod_s := String(Game.TOD_NAMES[Game.tod])
	var sp := BlastParams.params_for(b, gd, Game.humidity, tod_s)
	sp["key"] = _synth_key(bomb_index, gd)
	sp["sample"] = BlastSamples.plan(b, gd, Game.humidity, tod_s, Game.azimuth_deg)
	return sp


## Ground distance of the listening point from ground zero: the bunker, or the camera of a v2 video
## ground view (VideoDirector.listen_ground_m).
func _listen_ground_m() -> float:
	var gd := Vector2(target_gz.x, target_gz.z).length()
	return video.listen_ground_m(gd) if video else gd


func _synth_key(bomb_index: int, ground_m: float) -> String:
	# the atmosphere (time of day, humidity) changes the event too
	return "%d_%d_%d_%d" % [bomb_index, int(ground_m), Game.tod, int(Game.humidity * 100.0)]


func reset_scene() -> void:
	if lobby and lobby.episode:
		lobby.back()
		return
	if video and video.is_comparing():
		video.compare_before(false)
	Game.paused = false
	Game.time_scale = 1.
	_launch_serial += 1
	_waiting_for_range = false
	if video:
		video.on_reset()   # v2 video
	clear_explosion()
	state = State.MENU
	_destroyed_shown = false
	launcher.visible = true
	launcher.reset()
	launcher.load_bomb(Game.bomb())
	if sound:
		sound.rocket_stop()
		sound.whistle_stop()
	if ui:
		if ui.has_method("show_destroyed"):
			ui.show_destroyed(false)
		ui.show_menu(true)
	if cam.cine:
		cam.set_cine(false)
	cam.face_window()
	cam.set_lean(0.)
	cam.fov = PlayerCamera.FOV_DEFAULT
	_update_mouse()


func _apply_comfort() -> void:
	var prefs := Game.comfort
	cam.motion_strength = prefs.motion
	if sound:
		sound.tinnitus_enabled = prefs.ringing
		sound.dynamic_range = prefs.mix
		AudioServer.set_bus_volume_db(0, linear_to_db(prefs.volume) if prefs.volume > .0001 else -100.)
	if bunker:
		bunker.station.set_monitor(prefs.monitor)


func _on_setting_changed(key: String, value: Variant) -> void:
	match key:
		"motion", "volume", "ringing", "mix", "flash", "monitor":
			Game.comfort.change(key, value)
			_apply_comfort()
		"tod":
			Game.tod = int(value)
			env_ctl.apply_tod(Game.tod)
			bunker.set_night(Game.tod == Game.TimeOfDay.NIGHT, env_ctl.base_exposure)
		"humidity":
			Game.humidity_manual = true
			env_ctl.set_humidity(float(value))
		"quality":
			Game.quality = int(value)
			Game.auto_quality = false
			_set_quality_scale(Game.quality_steps_scale())
		"lang":
			Game.set_language(String(value))
		"hud":
			Game.hud_visible = bool(value)
		"grain":
			Game.film_grain = bool(value)
		"clouds":
			Game.high_clouds = bool(value)


func _update_mouse() -> void:
	var menu_open: bool = ui != null and (ui.is_menu_visible() or ui.is_quit_dialog_open())
	if lobby:
		lobby.title.modal = ui != null and (ui.controls.visible or ui.is_quit_dialog_open())
		menu_open = menu_open or lobby.title.active
	if menu_open or state == State.DESTROYED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		cam.look_enabled = false
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		cam.look_enabled = true


## F11 / Alt+Enter: full screen <-> window (in _input, so a focused menu control cannot eat it).
func _input(event: InputEvent) -> void:
	if Game.is_test_rig or Game.is_movie or not (event is InputEventKey):
		return
	var ke := event as InputEventKey
	if not ke.pressed or ke.echo:
		return
	if ke.keycode == KEY_F11 or (ke.alt_pressed and (ke.keycode == KEY_ENTER or ke.keycode == KEY_KP_ENTER)):
		toggle_fullscreen()
		get_viewport().set_input_as_handled()


func toggle_fullscreen() -> void:
	var m := DisplayServer.window_get_mode()
	var full := m == DisplayServer.WINDOW_MODE_FULLSCREEN or m == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	if full:
		DisplayServer.window_set_mode(_windowed_mode)
	else:
		_windowed_mode = m if m == DisplayServer.WINDOW_MODE_MAXIMIZED else DisplayServer.WINDOW_MODE_WINDOWED
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	if ui and ui.has_method("show_toast"):
		ui.show_toast(Game.tr_key("fs.off" if full else "fs.on"))


func _unhandled_input(event: InputEvent) -> void:
	if Game.is_test_rig or Game.is_movie or (lobby and lobby.title.active):
		return
	if ui and (ui.is_quit_dialog_open() or ui.controls.visible):
		return   # the quit dialog is modal: no hotkeys behind it
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		if ui and not ui.is_menu_visible():
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if state == State.EXPLOSION and (not ui or not ui.is_menu_visible()):
		var key: int = event.physical_keycode if event.physical_keycode else event.keycode
		if key == KEY_G:
			_toggle_wait()
			get_viewport().set_input_as_handled()
			return
		if key == KEY_LEFT or key == KEY_RIGHT:
			var amount := 1. if event.shift_pressed else 1. / 60.
			_seek_replay(maxf(0., explosion.age + (amount if key == KEY_RIGHT else -amount)))
			get_viewport().set_input_as_handled()
			return
	match event.keycode:
		KEY_ESCAPE:
			# (the UI opens its quit dialog in _input; without a UI Esc quits directly)
			if ui:
				ui.show_quit_dialog(true)
			else:
				get_tree().quit()
		KEY_TAB:
			if lobby and lobby.episode:
				lobby.back()
			elif ui:
				ui.toggle_menu()
				_update_mouse()
		KEY_R:
			reset_scene()
		KEY_SPACE:
			Game.paused = not Game.paused
		KEY_BRACKETLEFT:
			_watch.clear()
			Game.time_scale = maxf(0.05, Game.time_scale / 2.0)
		KEY_BRACKETRIGHT:
			_watch.clear()
			Game.time_scale = minf(4.0, Game.time_scale * 2.0)
		KEY_C:
			cam.set_cine(not cam.cine)
			bunker.get_node("OuterShell").visible = cam.cine
		KEY_T:
			Game.tod = (Game.tod + 1) % 4
			env_ctl.apply_tod(Game.tod)
			bunker.set_night(Game.tod == Game.TimeOfDay.NIGHT, env_ctl.base_exposure)
			if ui and ui.has_method("show_toast"):
				ui.show_toast(Game.tr_key("tod." + Game.TOD_NAMES[Game.tod]))
		KEY_H:
			var h := fposmod(Game.humidity + 0.25, 1.25)
			Game.humidity_manual = true
			env_ctl.set_humidity(h)
			if ui and ui.has_method("show_toast"):
				ui.show_toast("%s %d%%" % [Game.tr_key("set.humidity"), int(h * 100.0)])
		KEY_F1:
			Game.hud_visible = not Game.hud_visible
			if ui:
				ui.set_hud_visible(Game.hud_visible)
		KEY_F12:
			_screenshot()
		KEY_1, KEY_2, KEY_3, KEY_4:
			if explosion:
				var idx: int = event.keycode - KEY_0
				cam.director_angle(idx, explosion.gz, explosion.prof.cloud_top, explosion.prof.cap_r)
				bunker.get_node("OuterShell").visible = true


func _screenshot() -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var dir := OS.get_user_data_dir().path_join("screenshots")
	DirAccess.make_dir_recursive_absolute(dir)
	_shot_counter += 1
	var p := dir.path_join("shot_%s_%03d.png" % [Time.get_datetime_string_from_system().replace(":", "-"), _shot_counter])
	img.save_png(p)
	if ui and ui.has_method("show_toast"):
		ui.show_toast(p)


# ------------------------------------------------------------------ per-frame

func _exit_tree() -> void:
	Game.comfort.save()
	FxResources.release()
	for path in ["res://scripts/ui/ui_theme.gd", "res://scripts/bombs/bomb_models.gd"]:
		if ResourceLoader.exists(path):
			var sc: Script = load(path)
			if sc and sc.has_method("release"):
				sc.call("release")


func _process(delta: float) -> void:
	if lobby and lobby.title.active:
		lobby.idle(delta)
		return
	if Game.is_test_rig or _waiting_for_range or not _comparison.is_empty():
		return
	if sound and not (cam.cine or cam.pose_source.is_valid()):
		sound.set_bunker_position(clampf(-cam.position.z / -PlayerCamera.WINDOW_EYE.z,.0,1.))
	# (in Movie Maker mode --fixed-fps already makes delta exactly 1 / fps; assuming 60 fps here made
	# game time run at half speed against the recorded audio in a 30 fps render)
	var dt := 0.0 if Game.paused else delta * Game.time_scale
	if _watch.active and explosion and dt > 0.0:
		if video and video.slowmo.enabled:
			_watch.clear()
		else:
			dt = _watch.step(explosion.age, dt, _watch_cuts(), explosion.t_shock_obs)
	var opening := lobby != null and lobby.episode
	if state == State.FLIGHT and opening:
		lobby.prelude = maxf(0., lobby.prelude-dt)
		bunker.station.prelude_relay(lobby.prelude)
		if sound and sound.has_method("observation_update"):
			sound.observation_update(lobby.prelude)
		if dt > 0. and lobby.prelude <= 0.:
			_on_detonated(burst_point)
	else:
		launcher.advance(dt)
	launcher.smoke.speed_scale = 0. if Game.paused else _playback_rate()
	if state == State.FLIGHT and explosion == null:
		var before := -flight_remaining()
		bunker.station.update_feed(video, cam, before)
		bunker.station_pose(before, -1., -1., 0.)
	if state == State.FLIGHT and sound and not opening:
		sound.rocket_update(launcher.current_position())
		sound.flight_update(launcher.time_to_detonation())   # [sound v2] the bunker radio's countdown pips
		# falling-bomb whistle over the last seconds (air-dropped / parachute phase)
		if not _whistling and launcher.time_to_detonation() < 4.0 and not launcher.chute_on:
			_whistling = true
			sound.whistle_start()
	if explosion:
		var inspect := _first_explosion_frame and _trace_boot
		var t0 := Time.get_ticks_usec() if inspect else 0
		var edt := dt
		if _first_explosion_frame and dt > 0.0:
			_first_explosion_frame = false
			edt = explosion.first_frame_age(dt)
		explosion.display_dt = 0.0 if Game.paused else delta
		if video:
			edt = video.explosion_step(explosion, edt, dt)   # v2 video: slow motion
		var t1 := Time.get_ticks_usec() if inspect else 0
		explosion.advance(edt)
		explosion.step_exposure(explosion.age, edt)
		var t2 := Time.get_ticks_usec() if inspect else 0
		after_age_set(explosion, edt)
		var t3 := Time.get_ticks_usec() if inspect else 0
		if sound:
			sound.update_age(explosion.age, 0.0 if Game.paused else _playback_rate())
		if inspect:
			print("CUE first frame us video=",t1-t0," layers=",t2-t1," range=",t3-t2," playback=",Time.get_ticks_usec()-t3)
		if explosion.shock_done and explosion.p_obs >= 25.0 and not _destroyed_shown:
			_destroyed_shown = true
			state = State.DESTROYED
			if ui and ui.has_method("show_destroyed"):
				ui.show_destroyed(true)
			_update_mouse()
	_update_hud()
	_auto_quality(delta)
	if _whiteout:
		var fg := explosion.flash_gain if explosion else 1.0
		_whiteout.color.a = clampf(env_ctl.white_out * 0.9 * fg, 0.0, 0.95)


func _update_hud() -> void:
	if ui == null:
		return
	var info := {"phase": "idle", "time_scale": _playback_rate(), "paused": Game.paused, "cine": cam.cine,
		"bomb_index": Game.selected_bomb, "dist_km": Game.distance_km}
	if state == State.FLIGHT:
		info["phase"] = "flight"
		info["t_plus"] = -flight_remaining()
		info["stage"] = ""
	elif explosion:
		info["phase"] = "explosion"
		var a := explosion.age
		info["t_plus"] = a
		info["stage"] = explosion.stage
		info["eta_light"] = explosion.obs_dist / 299792458.0 - a
		info["eta_heat"] = explosion.prof.t2 - a if explosion.prof.nuclear else -1.0
		info["eta_blast"] = explosion.t_shock_obs - a
		info["eta_sound"] = explosion.t_sound_obs - a
		info["p_psi"] = explosion.p_obs
	ui.update_hud(info)


func _auto_quality(delta: float) -> void:
	if not Game.auto_quality or Game.is_movie:
		return
	_fps_acc += delta
	_fps_frames += 1
	_quality_cooldown -= delta
	if _fps_acc < 1.0:
		return
	var fps := _fps_frames / _fps_acc
	_fps_acc = 0.0
	_fps_frames = 0
	if _quality_cooldown > 0.0:
		return
	var q := _q_live
	if fps < 50.0 and q > 0.4:
		q = maxf(0.4, q * 0.8)
		_quality_cooldown = 2.0
	elif fps > 85.0 and q < Game.quality_steps_scale():
		q = minf(Game.quality_steps_scale(), q * 1.15)
		_quality_cooldown = 3.0
	_set_quality_scale(q)


func _set_quality_scale(q: float) -> void:
	_q_live = q
	env_ctl.apply_detail()
	RenderingServer.global_shader_parameter_set("g_quality", q)
	# compute volume: preset from the menu quality (resolution, light volume), live step scale from
	# auto-quality (no history reset); --volq forces a preset for tests
	if VolumeFX.current and not Args.has("volq"):
		VolumeFX.current.set_quality(["low", "medium", "high", "cinematic"][clampi(Game.quality, 0, 3)], q / maxf(Game.quality_steps_scale(), 0.01))


# ------------------------------------------------------------------ movie / cinematic

func _movie_autopilot() -> void:
	# run_cinematic.bat: --write-movie ... -- --bomb N [--dist KM] [--tod T] [--view V]
	Game.quality = Game.Quality.CINEMATIC
	Game.auto_quality = false
	_set_quality_scale(Game.quality_steps_scale())
	var n := Args.get_int("bomb", 20) - 1
	var b := Game.bomb(n)
	var d := Args.get_float("dist", float(b.get("rec_km", 20.0)))
	var tod_i := Game.TOD_NAMES.find(Args.get_str("tod", Game.TOD_NAMES[Game.tod]))
	if tod_i >= 0:
		Game.tod = tod_i
		env_ctl.apply_tod(tod_i)
		bunker.set_night(tod_i == Game.TimeOfDay.NIGHT, env_ctl.base_exposure)
	if ui:
		ui.show_menu(false)
		ui.set_hud_visible(Args.has("hud"))
	# (v2 video: aims at the --az bearing too, R7 trap 19; --view is applied by VideoDirector)
	var to := target_position(d, Args.get_float("az", 0.0))
	cam.set_look(atan2(-to.x, -to.z), deg_to_rad(Args.get_float("pitch", 5.0)))
	print("READY")
	await get_tree().create_timer(1.0).timeout
	launch(n, d, Args.get_float("az", 0.0))
	if Args.has("live_shots"):
		_live_capture()


## Real-time capture during an actual launch (QA): --autolaunch --live_shots 2,10,20 --out DIR
func _live_capture() -> void:
	var out := Args.get_str("out", OS.get_user_data_dir().path_join("live"))
	DirAccess.make_dir_recursive_absolute(out)
	var t0 := Time.get_ticks_msec()
	var fps_log: Array = []
	for ts in Args.get_float_list("live_shots"):
		while (Time.get_ticks_msec() - t0) / 1000.0 < ts:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var p := out.path_join("live_b%02d_t%05.1f.png" % [Game.selected_bomb + 1, ts])
		print("SHOT ", p, " err=", img.save_png(p), " fps=", Engine.get_frames_per_second(), " state=", state, " age=", explosion.age if explosion else -1.0)
	print("LIVE_DONE")
	get_tree().quit()


func _run_world_test() -> void:
	var out := Args.get_str("out", OS.get_user_data_dir().path_join("shots"))
	DirAccess.make_dir_recursive_absolute(out)
	var tods := ["dawn", "noon", "dusk", "night"]
	for i in tods.size():
		Game.tod = i
		env_ctl.apply_tod(i)
		bunker.set_night(i == 3, env_ctl.base_exposure)
		for f in 30:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var p := out.path_join("world_%s.png" % tods[i])
		print("SHOT ", p, " err=", img.save_png(p))
	print("READY")
	get_tree().quit()

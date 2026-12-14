extends RefCounted
## Interactive opening. Movie and still jobs never instantiate this object.
## It borrows the main camera and layout and owns no second copy of the range.
const Entrance := preload("res://scripts/ui/entrance.gd")
const EXHIBIT := 9
const LEAD := 9.40
const CAMERA_OPTIONS := ["view", "slowmo", "rings", "scale", "countdown", "timecode", "size_bar"]
var main: Node
var title: Entrance
var episode := false
var prelude := -1.
var _saved := {}
var _video := {}
var _idle := 0.
var _revision := 0


func _init(host: Node) -> void:
	main = host
	title = Entrance.new()
	main.add_child(title)
	title.selected.connect(_on_choice)
	_capture_terminal()
	_night()


func _capture_terminal() -> void:
	_saved = {"bomb": Game.selected_bomb, "distance": Game.distance_km, "bearing": Game.azimuth_deg,
		"tod": Game.tod, "manual": Game.humidity_manual, "humidity": Game.humidity, "hud": Game.hud_visible,
		"snow": Game.snow_override}
	_video.clear()
	for k: String in CAMERA_OPTIONS:
		_video[k] = VideoSettings.get_value(k)


func _night() -> void:
	Game.selected_bomb = EXHIBIT
	Game.distance_km = float(Game.bomb()["rec_km"])
	Game.azimuth_deg = 0.
	Game.tod = Game.TimeOfDay.NIGHT
	Game.humidity_manual = false
	Game.humidity = Game.site_humidity(Game.bomb())
	Game.snow_override = 0
	VideoSettings.view = "bunker"
	VideoSettings.timecode = "off"
	VideoSettings.rings = false
	VideoSettings.scale = false
	VideoSettings.slowmo = false
	VideoSettings.countdown = false
	VideoSettings.size_bar = false
	VideoSettings.version += 1


func stage(index: int) -> void:
	title.progress(index)
	# Present a completed frame before starting the next synchronous activity.
	await main.get_tree().process_frame
	await main.get_tree().process_frame


func _range_in_progress() -> bool:
	var r: Node = main.range_objs
	return not Args.has("norange") and r != null and r.has_method("is_ready") and not r.is_ready()


func wait_for_street() -> void:
	var ticket := _revision
	while _range_in_progress():
		await main.get_tree().process_frame
		if ticket != _revision:
			return


func ready() -> void:
	var ticket := _revision
	main.ui.show_menu(false)
	main.ui.set_hud_visible(false)
	main.launcher.visible = false
	main.video.set_process_unhandled_input(false)
	main.cam.look_enabled = false
	await wait_for_street()
	if ticket != _revision:
		return
	await stage(5)
	if ticket != _revision:
		return
	if main.sound and main.sound.has_method("output_unavailable"):
		title.muted = main.sound.output_unavailable()
	if main.sound and main.sound.has_method("warm_recording"):
		var prepared: Dictionary = main._prepared_blast(EXHIBIT)
		main.sound.warm_recording(prepared.get("sample", {}))
	main.bunker.station.update_feed(main.video, main.cam, -LEAD, true)
	main.bunker.station_pose(-LEAD, -1., -1., 0.)
	_idle = -LEAD
	title.present()
	main._update_mouse()
	main.boot_mark("title")


func idle(delta: float) -> void:
	if not title.active or title.is_loading or title.modal:
		return
	_idle += delta
	main.bunker.station.update_feed(main.video, main.cam, _idle - 3600.)
	main.bunker.station_pose(_idle - 3600., -1., -1., 0.)


func _on_choice(item: String) -> void:
	if not title.active or title.modal or title.is_loading:
		return
	match item:
		"play":
			_start_shift()
		"terminal":
			_open_terminal()
		"street":
			if not main.salt_city or not main.salt_city.built:
				return
			title.dismiss()
			main.salt_city.call("lead_walk",true)
		"cinema":
			if not main.salt_city or is_instance_valid(main.salt_city.director):
				return
			var desk: Node = load("res://scripts/city_v3/salt_director.gd").new()
			title.dismiss()
			desk.name = "SaltEditor"
			main.salt_city.director = desk
			main.add_child(desk)
			desk.call("start", main)
		"controls":
			main.ui.show_controls(true)
		"quit":
			main.ui.show_quit_dialog(true)


func _start_shift() -> void:
	_revision += 1
	episode = true
	prelude = LEAD
	title.dismiss()
	main.video.set_process_unhandled_input(true)
	Game.paused = false
	Game.time_scale = 1.
	main.cam.home_yaw = 0.
	main.cam.face_window()
	main.cam.set_lean(0.)
	main.cam.fov = PlayerCamera.FOV_DEFAULT
	main.ui.set_hud_visible(false)
	main.ui.show_menu(false)
	main.start_observation()
	main.ui.show_toast(Game.tr_key("home.guide"))


func _open_terminal() -> void:
	_revision += 1
	episode = false
	prelude = -1.
	title.dismiss()
	Game.select_bomb(_saved.bomb)
	Game.distance_km = _saved.distance
	Game.azimuth_deg = _saved.bearing
	Game.tod = _saved.tod
	Game.humidity_manual = _saved.manual
	Game.humidity = _saved.humidity
	Game.snow_override = _saved.snow
	for k: String in _video:
		VideoSettings.set_value(k, _video[k])
	main.env_ctl.apply_tod(Game.tod)
	main.env_ctl.set_humidity(Game.humidity)
	main.bunker.set_night(Game.tod == Game.TimeOfDay.NIGHT, main.env_ctl.base_exposure)
	main.video.set_process_unhandled_input(true)
	main.launcher.visible = true
	main.launcher.load_bomb(Game.bomb())
	main.ui.set_hud_visible(_saved.hud)
	main.ui.menu.select_bomb(Game.selected_bomb)
	main.ui.menu.set_distance(Game.distance_km)
	main.ui.menu.set_azimuth(Game.azimuth_deg)
	main.ui.show_menu(true)
	main._update_mouse()


func end_episode() -> void:
	episode = false
	prelude = -1.


func back() -> void:
	if title.active:
		return
	_revision += 1
	var ticket := _revision
	if not episode:
		_capture_terminal()
	end_episode()
	main.reset_scene()
	main.ui.clear_toasts()
	main.ui.show_menu(false)
	main.ui.set_hud_visible(false)
	main.launcher.visible = false
	main.video.set_process_unhandled_input(false)
	title.begin()
	main._update_mouse()
	_night()
	await stage(4)
	await main.prepare_world(Game.tod, Game.selected_bomb)
	if ticket != _revision:
		return
	main._place_range(Game.selected_bomb, Game.distance_km, 0.)
	await ready()

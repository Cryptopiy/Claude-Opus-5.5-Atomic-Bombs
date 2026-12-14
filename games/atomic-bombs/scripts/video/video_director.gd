class_name VideoDirector
extends Node
## v2 video tools (docs/v2/VIDEO_TOOLS.md): cinematic ground cameras, the binocular auto-framed
## view, an elevated map view, the 2x2 split view, slow motion with a microsecond timecode, the
## optional overlays (damage-zone rings, height scale, countdown, timecode) and the camera exposure
## model of the camera views. Created by main.gd; everything it drives is a function of the
## explosion age, so Movie Maker renders are repeatable frame for frame.
##
## Command line (after --): --view NAME, --slowmo [first100|flash|breakaway|fireball|contact|t0,t1],
## --slowmo_secs S, --slowmo_step_us US, --overlays rings,scale,countdown,timecode|all,
## --timecode [auto|off|badge|full] (bare: full), --timecode_at camera, --overlay_scale K,
## --overlay_pass (transparent overlay-only frames), --listen view|ground|bunker|street|cctv|panel1..4,
## --flight_lead S, --video_log [frames.csv].
## Keys: V / Shift+V cycle the views, 5 house, 6 town, 7 target, 8 fireball, 9 split, 0 bunker,
## M slow motion, F2 rings, F3 scale, F4 countdown, F5 timecode, F6 microphone (1-4 and C stay the v1
## director angles and free camera). F7 marks a frame. F8 seeks in the current view, Shift+F8
## restores the saved camera too. Holding B compares the same lens before the flash.

## Emitted once per crossing, including backwards seeks. The host re-prepares
## the requested sound plan and resumes it at this same animation age.
signal microphone_changed(age: float)

## The host owns the shared clock, world state and audio. The director
## owns the shot selection and camera parameters on either side of a seek.
signal replay_requested(age: float)
signal comparison_changed(before: bool, return_age: float)

const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const ReplayCamera = preload("res://scripts/video/replay_camera.gd")

## Match the end of the picture-to-static transition in shaders/crt.gdshader.
const CCTV_DROPOUT := 0.24
const LINK_FADE_OUT := 0.070
const LINK_FADE_IN := 0.090
const SPLIT_LIGHT_REFERENCE := 4

## slow rate of the interactive hold (M during an explosion)
const HOLD_SLOW := 0.02
const KEY_VIEWS := {KEY_5: "house", KEY_6: "town", KEY_7: "target", KEY_8: "fireball", KEY_9: "split", KEY_0: "bunker"}
const DEFAULT_CORNERS := {"countdown": "tr", "timecode": "bl"}
const CD_PREF := ["tr", "tl", "br", "bl"]
const TC_PREF := ["bl", "br", "bc", "tl", "tr", "tc"]

var main: Node
var slowmo := SlowMotion.new()
## current d(age)/d(video time) from the slow motion (1 = real time)
var rate := 1.0
## the explosion sound is heard at the active view's camera ("view"), in the bunker, or at a split
## panel's camera ("panel1".."panel4"); default: the view in Movie Maker, the bunker in the game
var listen := "view"
## A manual change during the flight applies to the next take.
## Only the linked street camera returns to the room on signal loss.
var _microphone: Dictionary = {}
var _street_link: Dictionary = {}
var _link_end := INF
var _link_gain := 1.0
var _room_right := Vector3.RIGHT
var _layout_key := ""
var _layout_objects: Array = []
var _layout_anchors: Dictionary = {}
var _layout_street: Dictionary = {}
var ctx: Dictionary = {}
var shot: Dictionary = {}
var overlay: VideoOverlay
var split: SplitView
## camera exposure model of the active camera view (and one per split panel)
var cam_model := VideoCameraModel.new()
var panel_models: Array = []
## overlay pass: transparent frames with the overlays only (no 3D, no HUD), for compositing
var overlay_pass := false

var _ctx_key := ""
var _shot_key := ""
var _applied_key := ""
var _pose_active := false
## Movie Maker / --autolaunch pre-roll (the black curtain until the movie's view stands)
var _preroll := false
var _curtain: ColorRect
## the player took the camera (C free flight, 1-4 director angles) out of a video view
var _user_cam := false
var _split_on := false
var _layer: CanvasLayer
var _split_layer: CanvasLayer
var _slow_ex: Object = null
var _flight_lead := -1.0
var _lead_done := false
var _last_step := 0.0
var _launch_n := 0
var _in_launch := false
var _log_frames := false
var _log_file: FileAccess
var _corners: Dictionary = DEFAULT_CORNERS
var _corners_key := ""
var _expo_view := ""
var _display_prefs: Object
var _core_gain := 1.0
var _override_on := false
var _resync_pending := false
var _panel_gain: Array = [1.0, 1.0, 1.0, 1.0]
var _panel_meter := SPLIT_LIGHT_REFERENCE - 1
var _last_comp := 0.0
var _replay: ReplayCamera


## Range object density of the camera views (the cinematic preset's): review c2 #1, the range layout
## (and with it the anchor house, the camera and its front time) changed with the quality preset
## (range_objects.gd density 0.55 / 0.8 / 1.0 / 1.25), so Movie Maker (cinematic) and the shot rig
## (high) framed different houses.
const RANGE_DENSITY := 1.25


## The options main.gd passes to RangeObjects.setup(), with the density pinned to RANGE_DENSITY while
## a video camera view (or the split view) is selected, or a movie / auto-launched render runs: the
## anchors, cameras and times are then the same at every quality preset. The bunker view of the game
## keeps the preset's density. (Read at each range placement, i.e. at every launch.)
static func range_setup_opts(opts: Dictionary) -> Dictionary:
	var v := VideoSettings.view
	if VideoCameras.is_ground_view(v) or v == "split" or Game.is_movie or Args.has("autolaunch"):
		var o := opts.duplicate()
		o["density"] = RANGE_DENSITY
		return o
	return opts


func _ready() -> void:
	_parse_args()
	_replay = ReplayCamera.new()
	_replay.name = "ReplayCamera"
	_replay.restore_frame.connect(_late_replay_frame)
	add_child(_replay)
	_layer = CanvasLayer.new()
	_layer.layer = 55   # above the flash white-out (50): the overlays are "post-production"
	_layer.name = "VideoOverlayLayer"
	add_child(_layer)
	overlay = VideoOverlay.new()
	overlay.name = "VideoOverlay"
	_layer.add_child(overlay)
	if main and main.get("ui") != null and main.ui.has_signal("setting_changed"):
		main.ui.setting_changed.connect(_on_setting_changed)
	if Game.is_movie or Args.has("autolaunch"):
		_movie_preroll()


func _parse_args() -> void:
	if Args.has("view"):
		var v := Args.get_str("view", "bunker")
		if VideoCameras.is_known_view(v):
			VideoSettings.set_value("view", v)
		elif v != "near":
			push_warning("VideoDirector: unknown --view '%s' (known: %s)" % [v, ", ".join(VideoCameras.ALL_VIEWS)])
	if Args.has("slowmo"):
		var w := Args.get_str("slowmo", "true")
		VideoSettings.set_value("slowmo", w != "off" and w != "0" and w != "false")
		if w != "true" and w != "off" and w != "0" and w != "false":
			VideoSettings.set_value("slowmo_window", w)
	if Args.has("slowmo_secs"):
		VideoSettings.slowmo_secs = maxf(Args.get_float("slowmo_secs", 10.0), 0.1)
	if Args.has("slowmo_step_us"):
		slowmo.step_us = maxf(Args.get_float("slowmo_step_us", 0.0), 0.0)
	if Args.has("overlays"):
		# (separators , + ; : - a comma splits arguments in a .bat file: use rings+countdown there)
		var o := Args.get_str("overlays", "all").replace("+", ",").replace(";", ",").replace(":", ",")
		for k: String in ["rings", "scale", "countdown", "timecode"]:
			if o == "all" or o == "true" or k in o.split(","):
				VideoSettings.set_value(k, true)
	if Args.has("timecode"):
		var m := Args.get_str("timecode", "true")
		VideoSettings.set_value("timecode", "full" if m == "true" or m == "on" else m)
	if Args.get_str("timecode_at", "") == "camera":
		VideoSettings.set_value("tc_at_camera", true)
	if Args.get_str("size_bar", "") in ["off", "0", "false"]:
		VideoSettings.set_value("size_bar", false)
	if Args.has("clean"):
		for key: String in ["rings", "scale", "countdown", "size_bar"]:
			VideoSettings.set_value(key, false)
		VideoSettings.set_value("timecode", "off")
	if Args.has("lang"):
		Game.set_language(Args.get_str("lang", "ru"))
	if Args.has("overlay_scale"):
		VideoSettings.set_value("overlay_scale", Args.get_float("overlay_scale", 1.0))
	listen = Args.get_str("listen", "view" if Game.is_movie else "bunker")
	if listen == "ground":
		listen = "view"
	if listen not in ["view", "bunker", "street", "cctv", "panel1", "panel2", "panel3", "panel4"]:
		push_warning("VideoDirector: unknown microphone '%s', using bunker" % listen)
		listen = "bunker"
	_flight_lead = Args.get_float("flight_lead", -1.0)
	_log_frames = Args.has("video_log")
	overlay_pass = Args.has("overlay_pass")
	if _log_frames:
		var p := Args.get_str("video_log", "true")
		if p != "true":
			DirAccess.make_dir_recursive_absolute(p.get_base_dir())
			_log_file = FileAccess.open(p, FileAccess.WRITE)
			if _log_file:
				_log_file.store_line("frame,age_s,rate,view,explosion,exposure,comp_stops,timecode,prepared,subject_id,local_age_s,angle")


## Movie Maker / --autolaunch: the pre-roll before the launch already shows the movie's bomb (the
## countdown, the anchors and the view's camera use --bomb / --dist / --az from frame 0) with the
## menu and the HUD hidden (review c1: the menu showed in the first two frames, the overlays used the
## menu's bomb and the timecode read T+0 before the launch).
func _movie_preroll() -> void:
	var n := clampi(Args.get_int("bomb", 20) - 1, 0, maxi(Game.bombs.size() - 1, 0))
	var b := Game.bomb(n)
	Game.selected_bomb = n
	Game.distance_km = Args.get_float("dist", float(b.get("rec_km", 20.0)))
	Game.azimuth_deg = Args.get_float("az", 0.0)
	# the range layout depends on the humidity (the launch sets the site's) and on the quality (object
	# density; the movie autopilot sets cinematic): the same here, before the range is first placed,
	# so the pre-roll shows the same objects (and camera) as after the launch
	if main and main.get("env_ctl") != null and not Game.humidity_manual:
		main.env_ctl.set_humidity(Game.site_humidity(b))
	if Game.is_movie or Args.has("autolaunch"):
		Game.quality = Game.Quality.CINEMATIC
		Game.auto_quality = false
	if main and main.get("ui") != null:
		if main.ui.has_method("show_menu"):
			main.ui.show_menu(false)
		if main.ui.has_method("set_hud_visible"):
			main.ui.set_hud_visible(Args.has("hud"))
	if overlay_pass:
		_setup_overlay_pass()
	_preroll = true
	# a black curtain over the first frames, until the range of the movie's bomb is placed and the
	# view's camera stands (review c1: the first frames showed the menu / the bunker)
	_curtain = ColorRect.new()
	_curtain.name = "PrerollCurtain"
	_curtain.color = Color(0.0, 0.0, 0.0, 0.0 if overlay_pass else 1.0)
	_curtain.set_anchors_preset(Control.PRESET_FULL_RECT)
	_curtain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cl := CanvasLayer.new()
	cl.layer = 120
	cl.name = "PrerollCurtainLayer"
	add_child(cl)
	cl.add_child(_curtain)


## The movie's world is ready: the range placed around the movie's ground zero.
func _preroll_ready() -> bool:
	if main == null:
		return false
	var rn: Node = main.get("range_objs")
	if not Args.has("norange") and rn != null and rn.has_method("is_ready") and not bool(rn.call("is_ready")):
		return false
	var tg: Variant = main.get("target_gz")
	if not (tg is Vector3) or (tg as Vector3) == Vector3.ZERO:
		return false
	var want: Vector3 = main.target_position(Game.distance_km, Game.azimuth_deg) if main.has_method("target_position") else (tg as Vector3)
	return Vector2((tg as Vector3).x - want.x, (tg as Vector3).z - want.z).length() < 1.0


## --overlay_pass: transparent background, no 3D, only the video overlays drawn (to composite over a
## clean plate rendered with the same arguments).
func _setup_overlay_pass() -> void:
	var vp := get_viewport()
	vp.transparent_bg = true
	vp.disable_3d = true
	if main:
		for c in main.get_children():
			if c is CanvasLayer and c != _layer and c != _split_layer:
				(c as CanvasLayer).visible = false
		if main.get("ui") != null and main.ui is CanvasItem:
			(main.ui as CanvasItem).visible = false
		elif main.get("ui") != null and main.ui is CanvasLayer:
			(main.ui as CanvasLayer).visible = false


func _exit_tree() -> void:
	if _log_file:
		_log_file.close()
		_log_file = null


# ------------------------------------------------------------------ context

func _explosion() -> Explosion:
	var ex: Variant = main.get("explosion") if main else null
	return ex as Explosion if ex != null and is_instance_valid(ex) else null


func _aspect() -> float:
	var r := get_viewport().get_visible_rect().size
	return r.x / maxf(r.y, 1.0)


## Approximate tropopause height over the test site (m; climatology): tropical Pacific ~16.5 km,
## Hiroshima in August ~16 km, mid-latitude ~12 km (US Standard Atmosphere 11 km), Semipalatinsk in
## November ~10.5 km, Novaya Zemlya (Arctic) ~9.5 km. A profile can set "tropopause_m".
static func tropopause_for(prof: ExplosionProfile) -> float:
	var v := float(prof.a("tropopause_m", 0.0))
	if v > 0.0:
		return v
	var id := String(prof.bomb.get("id", ""))
	if id in ["tsar", "test219"]:
		return 9500.0
	if id == "rds37":
		return 10500.0
	if id == "little_boy":
		return 16000.0
	if prof.humid_site:
		return 16500.0
	return 12000.0


func make_ctx(prof: ExplosionProfile, gz: Vector3, ex: Explosion) -> Dictionary:
	var c := {"prof": prof, "gz": gz, "observer": Vector3.ZERO, "humidity": Game.humidity,
		"range": main.get("range_objs") if main else null, "aspect": _aspect(), "hold_t": 0.0,
		"continuous": Args.has("continuous"), "clean": Args.has("clean")}
	if main != null and main.get("env_ctl") != null:
		c["sun_dir"] = main.env_ctl.globals.get("g_sun_dir", Vector3.UP)
	# The range can contain thousands of props. Reuse its immutable snapshot across
	# pre-roll, flight and detonation. A new generation invalidates even a same-site launch.
	var key := "%s@%s@%s@%s" % [_range_sig(), str(gz), prof.bomb.get("id", ""), Game.tod]
	# The control desk, prelude and first live frame use the same
	# camera guides. Only reuse them for a genuine, unchanged layout.
	var same := key == _layout_key and not VideoCameras.provider.is_valid()
	var reuse: bool = same and not ctx.is_empty() and float(ctx.get("humidity",-1.)) == Game.humidity
	if not same:
		_layout_key = key
		_layout_street = {}
		_layout_objects = VideoCameras.objects_from_range(c["range"] as Node)
		c["objects"] = _layout_objects
		_layout_anchors = VideoCameras.collect_anchors(c)
	c["objects"] = _layout_objects
	c["anchors"] = _layout_anchors
	if reuse and ctx.get("layout_key","") == key:
		for field in ["zones","tropopause","final_top","final_w","arrival_tbl"]:
			c[field] = ctx[field]
	else:
		c["zones"] = DamageZones.compute(prof, Game.humidity)
		c["tropopause"] = tropopause_for(prof)
		c["final_top"] = maxf(prof.cloud_top, VideoCameras.cloud_extent(prof, maxf(prof.t_stab, 5.0)).x)
		c["final_w"] = prof.cap_r * 2.0
		if ex == null:
			c["arrival_tbl"] = DamageZones.front_table(prof)
	if ex != null:
		c["arrival_tbl"] = ex.arrival_tbl
	c["layout_key"] = key
	if VideoSettings.view == "split" or listen.begins_with("panel"):
		c["split"] = VideoCameras.split_rigs(c)
	return c


func _range_sig() -> String:
	var rn: Variant = main.get("range_objs") if main else null
	if rn == null or not is_instance_valid(rn):
		return "-"
	if (rn as Object).has_method("layout_id"):
		return "%d_%d" % [(rn as Object).get_instance_id(), int((rn as Object).call("layout_id"))]
	var bk: Variant = (rn as Object).get("_buckets")
	return "%d_%d" % [(rn as Object).get_instance_id(), (bk as Dictionary).size() if bk is Dictionary else 0]


func _ensure_ctx() -> void:
	var ex := _explosion()
	var key := ""
	if ex != null:
		key = "ex%d_%s" % [ex.get_instance_id(), _range_sig()]
	elif main and (int(main.get("state")) == 1 or _in_launch):
		key = "fl%d_%s" % [_launch_n, _range_sig()]
	elif main:
		key = "menu%d_%s_%s_%d" % [Game.selected_bomb, str(main.get("target_gz")), _range_sig(), Game.tod]
	if key == _ctx_key:
		return
	_ctx_key = key
	if ex != null:
		ctx = make_ctx(ex.prof, ex.gz, ex)
	elif key.begins_with("fl"):
		ctx = make_ctx(ExplosionProfile.new(Game.bomb(int(main.get("_flight_bomb")))), main.get("target_gz"), null)
	else:
		ctx = make_ctx(ExplosionProfile.new(Game.bomb(Game.selected_bomb)), main.get("target_gz"), null)
	ctx["hold_t"] = _steady_lens_until()
	_shot_key = ""
	_applied_key = ""
	_corners_key = ""


## Bunker CCTV and --view street share a locked, straight 16:9 lens. A monitor is a
## Camera3D with KEEP_HEIGHT (vertical field), unlike PlayerCamera's horizontal field.
## Return no picture until a real house has been published by this range.
func street_pose() -> Dictionary:
	if main == null:
		return {}
	var rn: Node = main.get("range_objs")
	if not is_instance_valid(rn) or (rn.has_method("is_ready") and not bool(rn.call("is_ready"))):
		return {}
	_ensure_ctx()
	if not _layout_street.is_empty():
		return _layout_street
	var anchor: Dictionary = _layout_anchors.get("house", {})
	if anchor.get("source", "") != "range":
		return {}
	var shot_ctx := ctx.duplicate()
	shot_ctx["aspect"] = 16.0 / 9.0
	var street := VideoCameras.build_shot("street", shot_ctx)
	if street.is_empty():
		return {}
	var pose := VideoCameras.pose_at(street, shot_ctx, 0.0)
	var xf: Transform3D = pose["xf"]
	var vertical := rad_to_deg(2.0 * atan(tan(deg_to_rad(float(pose["fov"])) * 0.5) * 9.0 / 16.0))
	_layout_street = {"pos": xf.origin, "basis": xf.basis, "fov": vertical, "anchor": anchor,
		"arrival": street["t_sub"], "settle": street["settle"], "mic": xf.origin}
	return _layout_street


func _age() -> float:
	var ex := _explosion()
	if ex != null:
		return ex.age
	var l: Variant = main.get("launcher") if main else null
	if l != null and int(main.get("state")) == 1:
		if main.has_method("flight_remaining"):
			return -float(main.call("flight_remaining"))
		return -float((l as Launcher).time_to_detonation())
	return 0.0


# ------------------------------------------------------------------ hooks from main.gd

## main.launch(): a new flight (before the blast sound is prepared for the listening point).
func on_launch(_bomb_index: int) -> void:
	_clear_replay()
	_clear_link()
	if _log_frames:
		print("VIDEO take tod=%s" % Game.TOD_NAMES[Game.tod])
	_launch_n += 1
	_lead_done = false
	_in_launch = true
	_ctx_key = ""
	_ensure_ctx()
	_apply_view(false)
	_microphone = _select_microphone()
	var mic_pos: Vector3 = _microphone.get("pos", Vector3.ZERO)
	_microphone["arrival"] = DamageZones.front_time(ctx["prof"], Vector2(mic_pos.x - ctx["gz"].x, mic_pos.z - ctx["gz"].z).length())
	if listen == "cctv" and has_external_mic():
		_street_link = _microphone
		_link_end = float(_microphone["disconnect"])
		_room_right = main.cam.global_basis.x.normalized()
	var snd: Node = main.get("sound")
	if has_external_mic() and snd != null and snd.has_method("set_microphone"):
		snd.call("set_microphone", _microphone["pos"], _microphone["right"], true)
	_in_launch = false


## main.reset_scene()
func on_reset() -> void:
	_clear_replay()
	_clear_link()
	_microphone = {}
	slowmo.enabled = false
	slowmo.hold = false
	rate = 1.0
	_slow_ex = null
	_last_step = 0.0
	_last_comp = 0.0
	# C or a director shortcut hands this take to the player. The next
	# launch must honor the menu's camera even after cancelling mid-window.
	_user_cam = false
	_in_launch = false
	_lead_done = false
	_ctx_key = ""
	_shot_key = ""
	_applied_key = ""
	_corners_key = ""
	_resync_pending = false
	cam_model.reset()
	for m: VideoCameraModel in panel_models:
		m.reset()
	_release_exposure()
	if _split_on:
		_set_split(false)
	if _pose_active:
		_pose_active = false
		main.cam.pose_source = Callable()
	shot = {}
	ctx = {}


## main.after_age_set(): the explosion age changed (game loop or test rig).
func on_age(ex: Explosion) -> void:
	_sync_explosion(ex)
	if ex == null:
		return
	if _camera_view_now():
		# a camera has no eye: no white-out, glare or after-image (the bunker view keeps them)
		_eye_off()
	var changed := _update_link(ex.age)
	if _resync_pending:
		_resync_pending = false
		if not changed and Args.get_str("audio_resync", "on") != "off":   # (off: the sync check's control clip)
			_resync_audio(ex.age)


func _sync_explosion(ex: Explosion) -> void:
	if ex == null or ex == _slow_ex:
		return
	_slow_ex = ex
	_ctx_key = ""
	_ensure_ctx()
	cam_model.reset()
	for m: VideoCameraModel in panel_models:
		m.reset()
	if VideoSettings.slowmo and not Game.is_test_rig:
		arm_window(VideoSettings.slowmo_window, ex.prof)
	else:
		slowmo.enabled = false
	_apply_view(false)


## Pick the event once when the take starts. Switching views or moving the
## recorder later must leave every other camera and the soundtrack in sync.
func _contact_age() -> float:
	var view := VideoSettings.view
	if ctx.is_empty():
		return 0.0
	if view == "split" and ctx.has("split"):
		var rigs: Array = ctx["split"]
		var id := String(_microphone.get("panel_id", _microphone.get("id", listen)))
		var panel := id.substr(5).to_int() - 1 if id.begins_with("panel") else 0
		if panel >= 0 and panel < rigs.size():
			return float(rigs[panel]["state"]["t_blast"])
	if VideoCameras.is_ground_view(view) and view != "map":
		# The range owns the animation clock. For group shots the shot
		# solver derives the cue at the group's centre.
		var spec: Dictionary = VideoCameras.VIEW_SPECS.get(view, {})
		var anchors: Dictionary = ctx.get("anchors", {})
		var anchor: Dictionary = anchors.get(spec.get("anchor", ""), {})
		var arrival := float(anchor.get("arrival", -1.0))
		if not bool(spec.get("group", false)) and arrival >= 0.0 and is_finite(arrival):
			return arrival
		var staged := VideoCameras.build_shot(view, ctx)
		return float(staged.get("t_sub", staged.get("t_arr", 0.0)))
	var room := DamageZones.point_state(ctx["prof"], ctx["gz"], ctx["observer"], Game.humidity)
	return float(room["t_blast"])


## A late event on the range must not lock the first frame of the binocular
## view to a cloud that will not enter the shot for many seconds.
func _steady_lens_until() -> float:
	return slowmo.t1 if slowmo.enabled and not slowmo.hold and slowmo.label != "contact" else 0.0


## Configures the slow-motion schedule for a named window of this take.
func arm_window(name: String, prof: ExplosionProfile) -> void:
	var w := SlowMotion.window_for(name, prof, _contact_age() if name == "contact" else 0.0)
	var t0 := float(w[0])
	var t1 := float(w[1])
	var secs := maxf(VideoSettings.slowmo_secs, 0.1)
	slowmo.configure(t0, t1, (t1 - t0) / secs, 1.5)
	slowmo.label = name
	if not ctx.is_empty():
		ctx["hold_t"] = _steady_lens_until()
	if _log_frames:
		print("VIDEO slowmo window=%s start=%.9f end=%.9f rate=%.9f step_us=%.9f" % [name, t0, t1, slowmo.slow, slowmo.step_us])


## main._process(): the age step of this frame (slow motion), dt = the frame's game time. Also
## sets the camera exposure for the new age before the explosion advances (the compute volume
## reads the exposure while it updates).
func explosion_step(ex: Explosion, edt: float, dt: float) -> float:
	_sync_explosion(ex)
	var s := edt
	if not slowmo.enabled:
		rate = 1.0
	elif slowmo.finished(ex.age):
		# (ctx.hold_t stays: the auto framing converges to its real-time rule by twice the window end)
		slowmo.enabled = false
		rate = 1.0
		# the voices ran at rate^0.3 while the picture ran at rate: put them back on the age
		_resync_pending = true
	elif dt <= 0.0:
		rate = slowmo.rate(ex.age)
		s = 0.0
	else:
		s = slowmo.step(ex.age, dt)
		if ex.age <= 0.0:
			s = minf(s, edt)   # first frame: never past the first thermal peak
		rate = s / dt
	if s > 0.0 or dt > 0.0:
		_last_step = s
	if s > 0.0:
		_camera_exposure(ex, ex.age + s)
	return s


## Shot rig: the exposure for the next still (before Explosion.set_age).
func pre_age(ex: Explosion, t: float, _dt: float) -> void:
	_sync_explosion(ex)
	_camera_exposure(ex, t)
	if main and main.env_ctl and _camera_view_now():
		main.env_ctl.resample_sky()


## The meter already used the requested age. Restore it only if the environment
## replaced the override while setting up a still or changing light presets.
func refine_age(_ex: Explosion, _t: float) -> bool:
	if not _override_on or main == null or main.env_ctl == null:
		return false
	var env: EnvironmentCtl = main.env_ctl
	var expected := VideoCameraModel.exposure(env.base_exposure, _last_comp)
	if absf(env.exposure_override - expected) <= 1.0e-6 * maxf(expected, 1.0e-6):
		return false
	env.exposure_override = expected
	return true


func _camera_view_now() -> bool:
	return VideoCameras.is_camera_view(VideoSettings.view) and (_pose_active or _split_on) and not _user_cam


func _eye_off() -> void:
	if EyeFX.current:
		EyeFX.current.clear()
	if main and main.env_ctl:
		main.env_ctl.white_out = 0.0
	if main and main.get("_whiteout") != null:
		main._whiteout.color.a = 0.0


func _release_exposure() -> void:
	if _override_on and main and main.env_ctl:
		main.env_ctl.exposure_override = -1.0
	_override_on = false
	_expo_view = ""
	if split:
		split.set_gains([1.0, 1.0, 1.0, 1.0], false)


## Light at a camera position from the cloud: stops it opens up for the cloud's shadow (sun and sky
## occlusion as Explosion._update_occlusion computes them for the main camera).
func _shadow_open_at(ex: Explosion, pos: Vector3, t: float) -> float:
	if t <= 0.0 or ex.prof.kind == ExplosionProfile.Kind.NUCLEAR_UNDERWATER:
		return 0.0
	var o := pos - ex.gz
	var sun_occ := 1.0
	if ex.has_method("_cloud_tau") and main.env_ctl:
		var sd: Vector3 = main.env_ctl.globals.get("g_sun_dir", Vector3.UP)
		sun_occ = clampf(exp(-float(ex.call("_cloud_tau", o, sd.normalized(), t))), 0.04, 1.0)
	var hs := ex.prof.head_state(t)
	var cov := 0.0
	var hr := float(hs["radius"])
	if hr > 0.0 and float(hs["density"]) > 0.05:
		var rel := Vector3(0.0, float(hs["center_y"]) - float(hs["half"]), 0.0) - o
		cov = (1.0 - cos(atan(hr / maxf(rel.length(), 1.0)))) * clampf(float(hs["density"]), 0.0, 1.0)
	var sky_occ := clampf(1.0 - cov * 0.7, 0.35, 1.0)
	if Game.ambient_level() < 0.5:
		return 0.0   # night: the camera is set for the dark scene already
	return VideoCameraModel.shadow_open(sun_occ, sky_occ)


## The v2 renderer supplies its animated key light at an arbitrary age.
## Sample it before updating any scene nodes. The original range uses the
## legacy sky meter in VideoCameraModel when this API is absent.
func _scene_light(ex: Explosion, center: Vector3, t: float) -> float:
	if not ex.has_method("fireball_irradiance"):
		return -1.0
	var frame := ex.prof.fireball_state(t)
	var light := ex.gz + Vector3.UP * float(frame["center_y"])
	var d := maxf(center.distance_to(light), 1.0)
	var emitted := float(ex.call("fireball_irradiance", t, d))
	if _display_prefs != null:
		# Match Explosion._update_lights at the sampled instant. The four
		# split stations share the same world light. Metering the untrimmed
		# value here would close the iris on a nearly unlit facade.
		var room_distance := maxf(ex.observer.distance_to(light), 1.0)
		var room_light := float(ex.call("fireball_irradiance", t, room_distance))
		emitted *= float(_display_prefs.call("light_gain", maxf(room_light, emitted), Game.ambient_level()))
	# Film metering favours the front-lit terrain, which occupies less of
	# the picture on an upward angle. Leave some room for a specular flare.
	return maxf(emitted, 0.0) * VideoCameraModel.SCENE_KEY_SHARE / maxf(Game.ambient_level(), 0.001)


## The renderer uses the main camera's lighting for all four panels. Derive
## that position at the requested time, even while seeking through an edit.
## Never meter a volume texture or a world light left over from the previous age.
func _ground_reading(ex: Explosion, pose: Dictionary, aspect: float, t: float, panel: bool) -> Vector2:
	var cam := (pose["xf"] as Transform3D).origin
	var key_pos := cam
	if panel:
		var ref: Dictionary = ctx["split"][_panel_meter]
		key_pos = ref["mast"] if t >= float(ref.get("cut_t", INF)) else ref["cam"]
	var shadow := _shadow_open_at(ex, key_pos, t)
	var rg := Vector2(cam.x - ex.gz.x, cam.z - ex.gz.z).length()
	var shock_r := ex.prof.shock_ground_radius(t, ex.arrival_tbl)
	var veil := VideoCameraModel.skirt_open(ex.prof, t, shock_r, rg, cam.y - TerrainMath.height_at(cam))
	# Sunlit dust scatters light over the scene. Raising the gain as though this
	# were a black curtain loses siding, windows and airborne debris to white.
	var daylight := smoothstep(0.10, 0.60, Game.ambient_level())
	var open := minf(1.35, shadow * 0.72) + veil * lerpf(0.12, -0.22, daylight)
	var input := {"prof": ex.prof, "gz": ex.gz, "cam": cam, "pose": pose, "aspect": aspect, "d_obs": ex.obs_dist,
		"scene_lum": _scene_light(ex, key_pos, t), "core_gain": _core_gain,
		"humidity": Game.humidity, "amb": Game.ambient_level(), "base": main.env_ctl.base_exposure, "open": open}
	return Vector2(VideoCameraModel.ground_target(input, t), float(pose.get("cut", 0)))


func _camera_exposure(ex: Explosion, t: float) -> void:
	if main == null or main.env_ctl == null or ex == null:
		return
	if not _camera_view_now() or overlay_pass:
		_release_exposure()
		return
	var v := VideoSettings.view
	var env: EnvironmentCtl = main.env_ctl
	var base := env.base_exposure
	var asp := _aspect()
	var fixed_until := float(ctx.get("hold_t", 0.0))
	# Changing the display preference invalidates past integration samples,
	# including when the same frame is revisited in a paused replay.
	var comfort: Variant = Game.get("comfort")
	var trim := int(comfort.flash) if comfort is Object and "flash" in comfort else 0
	_display_prefs = comfort as Object if trim != 0 else null
	_core_gain = float(_display_prefs.call("core_gain")) if _display_prefs != null else 1.0
	var key := "%s@%s@%s@%s@%s@%s@%s" % [v, _ctx_key, asp, base, fixed_until, trim, _panel_meter]
	if key != _expo_view:
		_expo_view = key
		cam_model.reset()
		for m: VideoCameraModel in panel_models:
			m.reset()
	var comp := 0.0
	if v == "split":
		comp = _split_exposure(ex, t)
	elif v == "fireball" and _display_prefs == null:
		cam_model.mode = "fireball"
		var pos: Vector3 = shot.get("cam", Vector3.ZERO)
		var d_cam := maxf(pos.distance_to(VideoCameras.burst_point(ex.prof, ex.gz)), 1.0)
		var read := func(ta: float) -> Vector2:
			var scene := VideoCameraModel.render_flash(ex.prof, ta, ex.obs_dist, d_cam, Game.humidity, Game.ambient_level())
			return Vector2(VideoCameraModel.fireball_target(ex.prof, ta, base, scene), 0.0)
		comp = cam_model.sample_at(t, read, fixed_until)
	elif not shot.is_empty():
		# In reduced modes the emitter is already compressed for display.
		# Use the common scene meter, including for the dedicated close-up.
		cam_model.mode = "ground"
		comp = cam_model.sample_at(t, func(ta: float) -> Vector2:
			return _ground_reading(ex, VideoCameras.pose_at(shot, ctx, ta), asp, ta, false))
	_last_comp = comp
	env.exposure_override = VideoCameraModel.exposure(base, comp)
	_override_on = true


## Split view: one camera model per panel; the scene is pre-exposed for the most stopped-down
## panel (the compute volume uses this exposure) and each panel gets the rest as a post gain.
func _split_exposure(ex: Explosion, t: float) -> float:
	var rigs: Array = ctx.get("split", [])
	while panel_models.size() < rigs.size():
		panel_models.append(VideoCameraModel.new())
	var comps: Array = []
	var aspect := 16.0 / 9.0
	for i in rigs.size():
		var rig: Dictionary = rigs[i]
		var m: VideoCameraModel = panel_models[i]
		m.mode = "ground"
		comps.append(m.sample_at(t, func(ta: float) -> Vector2:
			return _ground_reading(ex, VideoCameras.rig_pose(rig, ctx, ta, aspect), aspect, ta, true)))
	var cmax := -100.0
	for c: float in comps:
		cmax = maxf(cmax, c)
	for i in comps.size():
		_panel_gain[i] = pow(2.0, cmax - float(comps[i]))
	return cmax


# ------------------------------------------------------------------ audio

## The explosion's voices are anchored to the age (each started at its event time); slow motion
## plays them at rate^0.3 while the picture runs at the rate, so after a window they run ahead of
## the picture. Puts every playing voice back at (age - event time) x pitch.
func _resync_audio(age: float) -> void:
	var snd: Variant = main.get("sound") if main else null
	if snd == null or not is_instance_valid(snd):
		return
	if (snd as Object).has_method("resync_age"):
		(snd as Object).call("resync_age", age)
		if _log_frames:
			print("VIDEO audio_resync age=%.6f" % age)
		return
	# Compatibility with the original sound manager while running --range v1 builds.
	var evs: Variant = (snd as Object).get("_events")
	var players: Variant = (snd as Object).get("_p")
	if not (evs is Array) or not (players is Dictionary):
		push_error("VideoDirector: audio does not implement resync_age")
		return
	var last: Dictionary = {}
	for ev: Variant in evs:
		if ev is Dictionary and bool((ev as Dictionary).get("fired", false)):
			var id := String((ev as Dictionary).get("id", ""))
			if not last.has(id) or float((ev as Dictionary)["t"]) >= float((last[id] as Dictionary)["t"]):
				last[id] = ev
	var n := 0
	for id: String in last:
		var pl: Variant = (players as Dictionary).get(id)
		if not (pl is AudioStreamPlayer):
			continue
		var p := pl as AudioStreamPlayer
		if not p.playing or p.stream == null:
			continue
		var ev2: Dictionary = last[id]
		var pos := (age - float(ev2["t"])) * float(ev2.get("pitch", 1.0))
		if pos >= p.stream.get_length():
			p.stop()
		else:
			p.seek(maxf(pos, 0.0))
		n += 1
	if _log_frames:
		print("VIDEO audio_resync age=%.6f voices=%d" % [age, n])


# ------------------------------------------------------------------ listening point

## Only the linked monitor follows the CRT failure. Preserve the selected link
## for this whole take so a later F6 edit or a reverse seek cannot retarget it.
func _update_link(age: float) -> bool:
	if _street_link.is_empty():
		return false
	var remaining := _link_end - age
	var remote := remaining > 0.0
	var changed := remote != has_external_mic()
	if changed:
		_set_link_gain(0.0)
		_microphone = _street_link if remote else {"id": "bunker"}
		microphone_changed.emit(age)
		if _log_frames:
			print("VIDEO link at=%s age=%.9f signal_end=%.9f" % [_microphone["id"], age, _link_end])
	var duration := LINK_FADE_OUT if remote else LINK_FADE_IN
	_set_link_gain(clampf(absf(remaining) / duration, 0.0, 1.0))
	return changed


func _set_link_gain(gain: float) -> void:
	if _link_gain == gain:
		return
	_link_gain = gain
	var snd: Node = main.get("sound") if main else null
	if snd != null and snd.has_method("set_link_gain"):
		snd.call("set_link_gain", gain)


func _clear_link() -> void:
	_set_link_gain(1.0)
	_street_link = {}
	_link_end = INF
	_room_right = Vector3.RIGHT


## Ground distance (m) at which the explosion is heard (main._prepare_blast_sound / _on_detonated).
func listen_ground_m(bunker_gd: float) -> float:
	var p: Variant = _listen_point()
	if p == null:
		return bunker_gd
	var gz: Vector3 = ctx["gz"]
	return Vector2((p as Vector3).x - gz.x, (p as Vector3).z - gz.z).length()


## The sound event for the listening point: distance, arrival times and overpressure of the view's
## camera (or a split panel's) instead of the bunker's. Fixed at the launch: a later change of
## view keeps the listening point (docs/v2/VIDEO_TOOLS.md).
func listener_override(d: Dictionary, ex: Explosion) -> Dictionary:
	if _log_frames and VideoSettings.view in ["bunker", "zoom"]:
		# Editorial captions read the same schedule as the room and mixer.
		# Assign a cue only if its age is reached in the recorded frames.
		var cut := float(d.get("monitor_cut", INF))
		print("VIDEO room monitor=%.9f tremor=%.9f impact=%.9f" % [
			cut + CCTV_DROPOUT, float(d.get("t_seismic", INF)), float(d["t_shock"])])
	var p: Variant = _listen_point()
	if p == null:
		if not _microphone.is_empty():
			_microphone["arrival"] = d["t_shock"]
		if _log_frames:
			print("VIDEO sound at=bunker distance_m=%.1f t_shock=%.4f p_psi=%.4f" % [float(d["distance_m"]), float(d["t_shock"]), float(d["p_psi"])])
		if not _street_link.is_empty():
			var room := d.duplicate()
			room["external_mic"] = false
			room["listener_right"] = _room_right
			return room
		return d
	var st := DamageZones.point_state(ex.prof, ex.gz, p as Vector3, Game.humidity)
	var o := d.duplicate()
	var mic := _active_microphone()
	o["listener"] = p
	o["listener_right"] = mic["right"]
	o["external_mic"] = true
	o["distance_m"] = float(st["slant"])
	o["t_shock"] = float(st["t_blast"])
	if not _microphone.is_empty():
		_microphone["arrival"] = o["t_shock"]
	o["t_seismic"] = float(st["t_seismic"])
	o["p_psi"] = float(st["p"])
	if _log_frames:
		print("VIDEO sound at=%s distance_m=%.1f t_shock=%.4f p_psi=%.4f" % [mic["id"],
			float(o["distance_m"]), float(o["t_shock"]), float(o["p_psi"])])
	return o


func has_external_mic() -> bool:
	return _microphone.has("pos")


## Absolute animation age for the host's wait shortcut. Read just the
## staged shot and actual listener. The host tracks its room independently.
## An editorial cut or a change of overlay never creates an impact.
func get_watch_cut() -> float:
	var ex := _explosion()
	if ex == null or is_comparing():
		return -1.0
	var now := ex.age
	var times: Array[float] = []
	if has_external_mic():
		var arrival := float(_microphone.get("arrival", INF))
		if arrival <= _link_end:
			times.append(arrival)
		if not _street_link.is_empty():
			times.append(_link_end)
	if _split_on and split:
		for rig: Dictionary in split.rigs:
			times.append(float(rig["state"]["t_blast"]))
	elif _pose_active and VideoCameras.is_ground_view(VideoSettings.view) and (
			VideoSettings.view != "map" and shot.get("view", "") == VideoSettings.view):
		var wide := float(shot.get("wide_t", INF))
		var subject := float(shot.get("t_sub", INF))
		if subject < wide:
			times.append(subject)
		var first := float(shot.get("t_arr", INF))
		if first < float(shot.get("cut_t", INF)):
			times.append(first)
		var last := float(shot.get("t_arr2", INF))
		if last >= wide:
			times.append(last)
	var next := INF
	for t in times:
		if t > now and is_finite(t):
			next = minf(next, t)
	return next if is_finite(next) else -1.0


func _active_microphone() -> Dictionary:
	return _microphone if not _microphone.is_empty() else _select_microphone()


func _listen_point() -> Variant:
	return _active_microphone().get("pos", null)


static func station_label(id: String) -> String:
	if id.begins_with("panel"):
		return Game.tr_key("cd.panel").format({"n": id.substr(5)})
	if id == "house":
		return Game.tr_key("cd.house_yard")
	return VideoSettings.view_label(id)


func toggle_microphone() -> void:
	var choices := ["bunker", "view"]
	var current := listen
	if VideoSettings.view == "split":
		choices = ["bunker", "panel1", "panel2", "panel3"]
	elif VideoSettings.view in ["bunker", "zoom"]:
		choices = ["bunker", "cctv"]
		if current == "view":
			current = "cctv" if has_external_mic() else "bunker"
	listen = choices[posmod(choices.find(current) + 1, choices.size())]
	var label := station_label(listen) if listen.begins_with("panel") else Game.tr_key("vid.mic_" + listen)
	_toast(label if _microphone.is_empty() else Game.tr_key("vid.mic_next").format({"mic": label}))


func _select_microphone() -> Dictionary:
	var bunker := {"id": "bunker"}
	if ctx.is_empty():
		return bunker
	if listen in ["street", "cctv"]:
		if Args.has("norange") or (listen == "cctv" and Args.has("nocctv")):
			return bunker
		var feed := street_pose()
		if feed.is_empty():
			return bunker
		return {"id": "street", "pos": feed["mic"], "right": (feed["basis"] as Basis).x.normalized(),
			"disconnect": float(feed["arrival"]) + CCTV_DROPOUT}
	if listen.begins_with("panel"):
		var i := listen.substr(5).to_int() - 1
		if not ctx.has("split"):
			ctx["split"] = VideoCameras.split_rigs(ctx)
		var rigs: Array = ctx.get("split", [])
		if i < 0 or i >= rigs.size():
			return bunker
		if bool((rigs[i] as Dictionary)["bunker"]):
			# Keep the selected panel's timing while using the room mix.
			bunker["panel_id"] = listen
			return bunker
		var pose := VideoCameras.rig_pose(rigs[i], ctx, 0.0, float(ctx["aspect"]))
		return {"id": listen, "pos": (rigs[i] as Dictionary)["cam"], "right": (pose["xf"] as Transform3D).basis.x.normalized()}
	if listen != "view":
		return bunker
	var v := VideoSettings.view
	if not VideoCameras.is_ground_view(v) or v == "map":
		return bunker
	var s := shot if _shot_key.ends_with(":" + v) else VideoCameras.build_shot(v, ctx)
	if s.is_empty():
		return bunker
	var frame := VideoCameras.pose_at(s, ctx, 0.0)
	return {"id": v, "pos": s["cam"], "right": (frame["xf"] as Transform3D).basis.x.normalized()}


# ------------------------------------------------------------------ replay

func is_comparing() -> bool:
	return _replay != null and not _replay.comparison.is_empty()


func marker_age() -> float:
	return float(_replay.marker.get("age", -1.0)) if _replay else -1.0


func _marker_label() -> String:
	return "T+ " + VideoOverlay.fmt_timecode(marker_age()) + " " + Game.tr_key("unit.s")


func _menu_open() -> bool:
	if main == null or main.ui == null:
		return false
	return (main.ui.has_method("is_menu_visible") and main.ui.is_menu_visible()) or (
		main.ui.has_method("is_quit_dialog_open") and main.ui.is_quit_dialog_open())


func _can_mark() -> bool:
	if not _replay or Game.is_movie or main == null or is_comparing() or _menu_open():
		return false
	if int(main.get("state")) != 2 or _explosion() == null:
		_toast(Game.tr_key("vid.wait_mark"))
		return false
	return true


func _replay_panels() -> Array[Camera3D]:
	if _split_on and split:
		return split.cameras()
	var empty: Array[Camera3D] = []
	return empty


func _snapshot() -> Dictionary:
	return ReplayCamera.snapshot(main.cam, _replay_panels(), VideoSettings.view, _age(), _user_cam)


func _restore_frame(saved: Dictionary) -> void:
	if main == null or saved.is_empty():
		return
	ReplayCamera.restore_camera(main.cam, _replay_panels(), saved)


func _late_replay_frame(saved: Dictionary) -> void:
	# Frame stepping is a seek even while paused. The camera must resume
	# tracking the new age instead of holding the previous marker's pose.
	if not is_comparing() and (VideoSettings.view != saved["view"] or absf(_age() - float(saved["age"])) > 1.0e-9):
		_replay.unpin()
		return
	_restore_frame(saved)


func _clear_replay() -> void:
	if _replay == null:
		return
	if is_comparing():
		# Reset owns the world transition. Never seek the new launch back
		# to the old marker or restore a retired split viewport.
		_replay.release(main.cam)
	_replay.unpin()
	_replay.marker = {}


func save_marker() -> bool:
	if not _can_mark():
		return false
	_replay.marker = _snapshot()
	_toast(Game.tr_key("vid.mark_saved").format({"time": _marker_label()}))
	return true


func jump_marker(restore_view := false) -> bool:
	if not _can_mark():
		return false
	if _replay.marker.is_empty():
		_toast(Game.tr_key("vid.no_mark"))
		return false
	var saved := _replay.marker
	_replay.unpin()
	if restore_view:
		set_view(saved["view"])
		_user_cam = bool(saved["manual"])
		_restore_frame(saved)
	# The new shot is ready when the host re-samples the world at this age.
	replay_requested.emit(saved["age"])
	if restore_view:
		_restore_frame(saved)
		# An in-progress zoom, lean or orbit would otherwise keep moving
		# at a paused marker. The next camera gesture releases this hold.
		_replay.pin(saved)
	var key := "vid.mark_camera" if restore_view else "vid.mark_loaded"
	_toast(Game.tr_key(key).format({"time": _marker_label()}))
	return true


func compare_before(active: bool) -> bool:
	if active == is_comparing():
		return false
	if active:
		if not _can_mark():
			return false
		var frame := _snapshot()
		frame["layer_visible"] = _layer.visible
		_replay.hold(main.cam, frame)
		_layer.visible = false
		if _split_on and split:
			split.show_before()
		comparison_changed.emit(true, frame["age"])
		_restore_frame(frame)
		_toast(Game.tr_key("vid.before"))
	else:
		var frame := _replay.comparison
		_replay.release(main.cam)
		_layer.visible = bool(frame["layer_visible"])
		_restore_frame(frame)
		comparison_changed.emit(false, frame["age"])
		_restore_frame(frame)
	return true


static func _comparison_key(key: InputEventKey) -> bool:
	return (key.physical_keycode if key.physical_keycode else key.keycode) == KEY_B


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and is_comparing():
		compare_before(false)


func _input(event: InputEvent) -> void:
	if not _replay or not _replay.is_processing():
		return
	if is_comparing():
		if event is InputEventKey:
			if _comparison_key(event) and not event.pressed:
				compare_before(false)
			elif event.keycode in [KEY_ESCAPE, KEY_TAB, KEY_R]:
				compare_before(false)
				return
			elif event.keycode in [KEY_F11, KEY_F12]:
				return
		if event is InputEventKey or event is InputEventMouse:
			get_viewport().set_input_as_handled()
		return
	# A paused marker is still a usable camera. Mouse motion over the menu
	# and the release of the original shortcut do not alter the framing.
	if _menu_open():
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if event.relative != Vector2.ZERO:
			_replay.unpin()
	elif event is InputEventMouseButton and event.pressed:
		_replay.unpin()
	elif event is InputEventKey and event.pressed and not event.echo:
		var code: int = event.physical_keycode if event.physical_keycode else event.keycode
		if code in [KEY_C, KEY_W, KEY_A, KEY_S, KEY_D, KEY_E, KEY_Q, KEY_HOME, KEY_1, KEY_2, KEY_3, KEY_4]:
			_replay.unpin()


# ------------------------------------------------------------------ views

func set_view(v: String, toast: bool = false) -> void:
	if not VideoCameras.is_known_view(v):
		return
	if is_comparing():
		compare_before(false)
	if _replay:
		_replay.unpin()
	VideoSettings.set_value("view", v)
	_apply_view(true)
	if toast:
		_toast(Game.tr_key("vid.view").format({"v": VideoSettings.view_label(v)}))


## Puts the camera into the selected view. explicit: the view was just chosen (key, menu, command
## line); otherwise the launch / explosion changed and only video-driven views are rebuilt (a free
## camera or a v1 director angle the player set stays where it is).
func _apply_view(explicit: bool) -> void:
	if main == null:
		return
	# ShotRig owns still framing for the original angles. Never override its binocular
	# FOV after the exposure meter has read it. Movie views still use the director.
	if Game.is_test_rig and Args.has("shots") and not VideoCameras.is_camera_view(VideoSettings.view):
		return
	_ensure_ctx()
	var cam: PlayerCamera = main.cam
	var v := VideoSettings.view
	var key := _ctx_key + ":" + v
	if key == _applied_key and not explicit:
		return
	_applied_key = key
	if _user_cam and not explicit:
		return
	if not explicit and _explosion() == null and int(main.get("state")) == 0 and not _in_launch and not Game.is_movie:
		return   # menu after a reset: the camera goes to the selected view at the next launch
	if _preroll and not _preroll_ready():
		_applied_key = ""
		return   # (Movie Maker: the range is not placed for the movie's bomb yet; the curtain is up)
	_user_cam = false
	var shell: Node3D = main.bunker.get_node_or_null("OuterShell")
	if v != "split" and _split_on:
		_set_split(false)
	if _pose_active:
		_pose_active = false
		cam.pose_source = Callable()
	_corners_key = ""
	match v:
		"bunker":
			if explicit and cam.cine:
				cam.set_cine(false)
			if explicit and shell:
				shell.visible = false
		"cine", "side":
			var prof: ExplosionProfile = ctx["prof"]
			cam.director_angle(int(VideoCameras.DIRECTOR_VIEWS[v]), ctx["gz"], prof.cloud_top, prof.cap_r)
			if shell:
				shell.visible = true
		"split":
			_set_split(true)
			if shell:
				# The fourth camera looks through the embrasure. The exterior
				# shell would put a black strip across its upper quarter.
				shell.visible = false
		_:
			shot = VideoCameras.build_shot(v, ctx)
			_shot_key = key
			if shot.is_empty():
				return
			var ground := v != "zoom"
			if cam.cine != ground:
				cam.set_cine(ground)
			cam.set_pose_source(_pose)
			cam.apply_pose_now()
			_pose_active = true
			if shell:
				shell.visible = ground
			if _log_frames:
				var an_d: Dictionary = shot.get("anchor", {})
				print("VIDEO shot view=%s cam=%s fov=%.1f shift=%.3f clear=%s nudge=%.0f t_arr=%.3f p=%.3f gz=%s anchor=%s kind=%s bomb=%d ctx=%s cut=%.2f t_skirt=%.3f witness=%s cam2=%s t_arr2=%.3f quality=%d" % [v,
					str(shot["cam"]), float(shot["fov"]), float(shot.get("shift", 0.0)), str(shot.get("clear", true)),
					float(shot.get("nudge", 0.0)), float(shot["t_arr"]), float(shot["p"]), str(ctx.get("gz", Vector3.ZERO)),
					str(an_d.get("pos", Vector3.ZERO)), String(an_d.get("kind", "")), Game.selected_bomb + 1, _ctx_key,
					float(shot.get("cut_t", -1.0)), float(shot.get("t_skirt", -1.0)), str(shot.get("witness", false)),
					str(shot.get("cam2", Vector3.ZERO)), float(shot.get("t_arr2", -1.0)), Game.quality])
				if not an_d.is_empty():
					var witness: Dictionary = shot.get("close", {})
					var xf: Transform3D = witness.get("xf", Transform3D.IDENTITY)
					print("VIDEO address id=%d model=%s hero=%s pos=%s arrival=%.9f settled=%.9f close=%s wide=%.9f continuous=%s" % [
						int(an_d.get("object_id", -1)), an_d.get("variant", an_d["kind"]), str(an_d.get("hero", false)),
						str(an_d["pos"]), float(shot["t_sub"]), float(shot["settle"]), str(xf.origin),
						float(shot.get("wide_t", -1.0)), str(ctx.get("continuous", false))])


func _pose() -> Dictionary:
	if shot.is_empty() or ctx.is_empty():
		return {}
	ctx["aspect"] = _aspect()
	return VideoCameras.pose_at(shot, ctx, _age())


## Borrowed, read-only list for the range's distance/LOD pass.
func active_cameras() -> Array[Camera3D]:
	if _split_on and split != null:
		return split.cameras()
	var current: Array[Camera3D] = []
	if main != null and main.get("cam") != null:
		current.append(main.cam)
	return current


func _set_split(on: bool) -> void:
	_split_on = on
	var cam: PlayerCamera = main.cam
	if on:
		if not ctx.has("split"):
			ctx["split"] = VideoCameras.split_rigs(ctx)
		if split == null:
			_split_layer = CanvasLayer.new()
			_split_layer.layer = 1
			_split_layer.name = "SplitLayer"
			add_child(_split_layer)
			split = SplitView.new()
			split.name = "Split"
			split.overlay_pass = overlay_pass
			_split_layer.add_child(split)
		_split_layer.visible = true
		split.rigs = ctx.get("split", [])
		get_viewport().disable_3d = true
		# The hidden camera sets shared world lighting and the terrain
		# clipmap. This is independent of the four lenses and the audio.
		# Use the observer for the shared sky and terrain by default. A
		# close light reference hides road and foreground detail in the
		# distant cameras for more than a second in a daylight take.
		var meter := Args.get_int("panel_meter", SPLIT_LIGHT_REFERENCE) - 1
		_panel_meter = meter if meter >= 0 and meter < split.rigs.size() else split.rigs.size() - 1
		if _log_frames:
			print("VIDEO split light reference panel=%d" % [_panel_meter + 1])
		cam.set_cine(true)
		cam.set_pose_source(_split_reference_pose)
		_pose_active = true
	else:
		if _split_layer:
			split.shutdown()
			_split_layer.queue_free()
			_split_layer = null
			split = null
			panel_models.clear()
			_panel_gain = [1.0, 1.0, 1.0, 1.0]
		get_viewport().disable_3d = overlay_pass
		if _pose_active:
			cam.pose_source = Callable()
			_pose_active = false


func _split_reference_pose() -> Dictionary:
	if ctx.is_empty() or split == null or split.rigs.is_empty():
		return {}
	return VideoCameras.rig_pose(split.rigs[_panel_meter], ctx, maxf(_age(), 0.0), 16.0 / 9.0)


## Shot rig (--shots ... --view NAME): set a video view for a test detonation.
func rig_view(v: String, ex: Explosion) -> void:
	_sync_explosion(ex)
	set_view(v)


## Overlay corners for the active shot: the countdown and the timecode go to the corners that
## cover the least of the subject (weight 3), the fireball (2) and the cloud (1) over the clip
## (review c1: the slow-motion panel covered the house). A view spec can fix them ("corners").
func _layout_corners() -> Dictionary:
	if shot.is_empty() or not _pose_active or _split_on:
		return DEFAULT_CORNERS
	if shot.has("corners"):
		return shot["corners"]
	var vp := get_viewport().get_visible_rect().size
	var k := VideoOverlay.layout_scale(vp.y)
	if VideoSettings.view == "map":
		return DEFAULT_CORNERS
	var has_cd := VideoSettings.countdown
	var has_tc := VideoSettings.timecode in ["full", "badge"] or slowmo.enabled and VideoSettings.timecode == "auto"
	var strip := has_cd and shot.has("subject")
	if not has_cd and not has_tc:
		return DEFAULT_CORNERS
	var key := "%s:%s:%.2f:%s:%s:%s" % [_shot_key, vp, k, VideoSettings.timecode, has_cd, has_tc]
	if key == _corners_key:
		return _corners
	_corners_key = key
	ctx["aspect"] = _aspect()
	var ko := VideoCameras.keepouts(shot, ctx)
	var prof: ExplosionProfile = ctx["prof"]
	var thermal := prof.nuclear and not prof.is_column_kind()
	var cd_sz := VideoOverlay.countdown_size_1080(5) * k / vp if has_cd else Vector2.ZERO
	if strip:
		cd_sz = VideoOverlay.strip_size(vp, k) / vp
	var tc_mode := "full" if VideoSettings.timecode == "full" else "badge"
	var tc_sz := VideoOverlay.timecode_size_1080(tc_mode, thermal) * k / vp if has_tc else Vector2.ZERO
	var m := Vector2(VideoOverlay.MARGIN, VideoOverlay.MARGIN) * k / vp
	var best := DEFAULT_CORNERS
	var best_cost := INF
	var cd_pref := ["tc", "bc"] if strip else CD_PREF
	for i in cd_pref.size():
		var c1: String = cd_pref[i]
		var r1 := _corner_rect(c1, cd_sz, m)
		for j in TC_PREF.size():
			var c2: String = TC_PREF[j]
			if has_cd and has_tc and c2 == c1:
				continue
			var r2 := _corner_rect(c2, tc_sz, m)
			if has_cd and has_tc and r1.intersects(r2):
				continue
			var cost := 0.004 * i + 0.003 * j
			for e: Array in ko:
				var kr: Rect2 = e[0]
				var w := float(e[1])
				cost += w * (_overlap(r1, kr) / maxf(r1.get_area(), 1.0e-6) * 0.6 + _overlap(r2, kr) / maxf(r2.get_area(), 1.0e-6))
			if cost < best_cost:
				best_cost = cost
				best = {"countdown": c1, "timecode": c2, "strip": strip}
	_corners = best
	if _log_frames:
		print("VIDEO corners view=%s countdown=%s timecode=%s cost=%.3f" % [VideoSettings.view, best["countdown"], best["timecode"], best_cost])
	return _corners


static func _corner_rect(c: String, sz: Vector2, m: Vector2) -> Rect2:
	var p := Vector2(m.x, m.y)
	match c:
		"tr":
			p = Vector2(1.0 - m.x - sz.x, m.y)
		"bl":
			p = Vector2(m.x, 1.0 - m.y - sz.y)
		"br":
			p = Vector2(1.0 - m.x - sz.x, 1.0 - m.y - sz.y)
		"bc":
			p = Vector2((1.0 - sz.x) * 0.5, 1.0 - m.y - sz.y)
		"tc":
			p = Vector2((1.0 - sz.x) * 0.5, m.y)
	return Rect2(p, sz)


static func _overlap(a: Rect2, b: Rect2) -> float:
	var i := a.intersection(b)
	return i.get_area() if i.has_area() else 0.0


# ------------------------------------------------------------------ per frame

func _process(_delta: float) -> void:
	if main == null:
		return
	if is_comparing():
		if _menu_open():
			compare_before(false)
		else:
			return
	var cam: PlayerCamera = main.cam
	# the player left a video view with C (free camera) or 1-4 (director angles)
	if _pose_active and not cam.pose_source.is_valid():
		_pose_active = false
		if _split_on:
			_set_split(false)
		VideoSettings.set_value("view", "cine" if cam.cine else "bunker")
		_applied_key = _ctx_key + ":" + VideoSettings.view
		_user_cam = true
	_ensure_ctx()
	_apply_view(false)
	if _curtain and _curtain.get_parent().visible:
		var v_now := VideoSettings.view
		var needs_pose := (VideoCameras.is_ground_view(v_now) or v_now == "zoom") and not _pose_active
		var up := not _preroll_ready() or needs_pose or (v_now == "split" and not _split_on)
		if not up:
			_curtain.get_parent().visible = false
	# --flight_lead S: skip the flight to S seconds before the detonation (short test renders)
	if _flight_lead >= 0.0 and not _lead_done and int(main.get("state")) == 1:
		_lead_done = true
		var l: Launcher = main.launcher
		var skip := l.time_to_detonation() - _flight_lead
		if skip > 0.0:
			l.advance(skip)
	var ex := _explosion()
	var has_ex := ex != null
	var age := ex.age if has_ex else _age()
	var cam_view := _camera_view_now()
	if not cam_view and _override_on:
		_release_exposure()
	if cam_view and has_ex:
		_eye_off()
	var launched := has_ex or int(main.get("state")) == 1
	var near_window := slowmo.enabled and has_ex and (slowmo.hold or age >= slowmo.t0 - slowmo.ramp_age() - 1.0)
	var tc := VideoSettings.timecode_shown(near_window) if launched else "off"
	if _log_frames:
		# --video_log: the age of every rendered frame (Movie Maker checks of the timecode / sync)
		var expo: float = main.env_ctl.current_exposure() if main.env_ctl else 1.0
		var subject_id := -1
		var local_age := 0.0
		var angle := 0
		if _pose_active and not _split_on and shot.has("subject") and _shot_key.ends_with(":" + VideoSettings.view):
			subject_id = int(shot["anchor"].get("object_id", -1))
			local_age = age - float(shot["t_sub"])
			if age >= float(shot.get("cut_t", INF)):
				angle = 2 if age >= float(shot.get("wide_t", INF)) else 1
			print("VIDEO pose frame=%d id=%d local_age=%.9f angle=%d pos=%s" % [
				Engine.get_process_frames(), subject_id, local_age, angle, str(main.cam.global_position)])
		print("VIDEO frame=%d age=%.9f rate=%.6f view=%s ex=%s expo=%.6f comp=%.3f" % [Engine.get_process_frames(), age, rate, VideoSettings.view, has_ex, expo, _last_comp if _override_on else 0.0])
		if _log_file:
			var prepared := _curtain == null or not bool(_curtain.get_parent().visible)
			_log_file.store_line("%d,%.9f,%.6f,%s,%d,%.6f,%.3f,%s,%d,%d,%.9f,%d" % [Engine.get_process_frames(), age, rate,
				VideoSettings.view, int(has_ex), expo, _last_comp if _override_on else 0.0, tc, int(prepared),
				subject_id, local_age, angle])
			_log_file.flush()
	var menu_open: bool = main.ui != null and main.ui.has_method("is_menu_visible") and main.ui.is_menu_visible()
	# (Movie Maker: nothing drawn over the pre-roll before the launch)
	_layer.visible = not menu_open and (launched or not Game.is_movie)
	if _split_layer:
		_split_layer.visible = _split_on
	if _split_on and split:
		_update_split(age, has_ex, tc)
		return
	var bar := VideoSettings.view == "fireball" and VideoSettings.size_bar and has_ex
	overlay.visible = VideoSettings.rings or VideoSettings.scale or VideoSettings.countdown or tc != "off" or bar
	if not overlay.visible:
		return
	_fill_overlay(overlay, ex, age, has_ex, tc)
	overlay.show_rings = VideoSettings.rings
	overlay.show_scale = VideoSettings.scale
	overlay.show_countdown = VideoSettings.countdown and launched
	overlay.corners = _layout_corners()
	overlay.size_bar = bar
	if VideoSettings.countdown and not ctx.is_empty() and overlay.cam:
		var p := overlay.cam.global_position
		var at_bunker := VideoSettings.view in ["bunker", "zoom", "map"]
		var cam1 := not at_bunker and not shot.is_empty() and _shot_key.ends_with(":" + VideoSettings.view)
		if at_bunker:
			p = Vector3.ZERO   # (the map camera hangs in the air: its countdown is the bunker's)
		elif cam1:
			# camera 1 of the shot, also after the dust cut: where the sound is heard (review c2 #8)
			p = shot["cam"]
		if cam1:
			overlay.point = (shot["state"] as Dictionary).duplicate()
		else:
			overlay.point = DamageZones.point_state(ctx["prof"], ctx["gz"], p, Game.humidity)
		var mic := _active_microphone()
		var lp: Variant = mic.get("pos", null)
		overlay.mic_label = station_label(String(mic["id"]))
		overlay.point["external_mic"] = lp != null
		overlay.point["sound"] = (lp == null) if at_bunker else (lp != null and (lp as Vector3).distance_to(p) < 1.0)
		if not bool(overlay.point["sound"]) and mic.has("arrival"):
			overlay.point["t_audio"] = mic["arrival"]
		if cam1 and shot.has("cut_t") and age >= float(shot["cut_t"]):
			# Label the picture separately. The timing stays at the original station.
			overlay.view_label = Game.tr_key("cd.wide" if age >= float(shot["wide_t"]) else "cd.close")
		if at_bunker and has_ex:
			# the bunker's countdown runs on what the bunker hears: the explosion's own event times
			# (the sound manager plays the blast at t_shock_obs and the rumble at t_seismic_obs)
			overlay.point["t_blast"] = ex.t_shock_obs
			overlay.point["t_seismic"] = ex.t_seismic_obs
	overlay.queue_redraw()


func _fill_overlay(ov: VideoOverlay, ex: Explosion, age: float, has_ex: bool, tc: String) -> void:
	ov.cam = get_viewport().get_camera_3d()
	ov.ctx = ctx
	ov.age = age
	ov.has_explosion = has_ex
	ov.rate = rate
	ov.last_step = _last_step
	ov.tc_mode = tc
	ov.tc_at_camera = VideoSettings.tc_at_camera
	ov.view_label = station_label(VideoSettings.view)
	ov.stage_key = DamageZones.stage_key(ctx["prof"], age) if has_ex and not ctx.is_empty() else ""
	if ov.cam and not ctx.is_empty():
		ov.cam_slant = ov.cam.global_position.distance_to(VideoCameras.burst_point(ctx["prof"], ctx["gz"]))
	if has_ex:
		ctx["stage"] = ex.stage


## Split view: the panels (titles, compact countdowns, per-panel exposure gain) and one timecode
## badge in the middle of the frame where the four panels meet.
func _update_split(age: float, has_ex: bool, tc: String) -> void:
	var gains: Array = _panel_gain if (_override_on and has_ex) else [1.0, 1.0, 1.0, 1.0]
	var on := _override_on and has_ex
	var mult: float = main.env_ctl.current_exposure() if main.env_ctl else 1.0
	if Args.has("panel_gain_test"):
		# (test of the per-panel post gain: fixed gains a+b+c+d against mN, unit gains with the
		# shared pre-exposure times N, the reference for gain N; docs/v2/review/video/c2 README)
		gains = [1.0, 1.0, 1.0, 1.0]
		var gt := Args.get_str("panel_gain_test")
		on = gt != "off"
		if gt.begins_with("m"):
			mult *= gt.substr(1).to_float()
		elif on:
			gains = []
			for x in gt.split("+"):
				gains.append(x.to_float())
	split.set_gains(gains, on, mult)
	split.update_panels(ctx, maxf(age, 0.0) if has_ex else age, has_ex, VideoSettings.countdown,
		String(_active_microphone()["id"]))
	overlay.visible = tc != "off"
	if not overlay.visible:
		return
	_fill_overlay(overlay, null if not has_ex else _explosion(), age, has_ex, "badge")
	overlay.cam = null
	overlay.show_rings = false
	overlay.show_scale = false
	overlay.show_countdown = false
	overlay.size_bar = false
	overlay.corners = {"countdown": "tr", "timecode": "c"}
	overlay.queue_redraw()


# ------------------------------------------------------------------ input

func _unhandled_input(event: InputEvent) -> void:
	if Game.is_test_rig or Game.is_movie or main == null:
		return
	if main.ui and main.ui.has_method("is_quit_dialog_open") and main.ui.is_quit_dialog_open():
		return
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var ke := event as InputEventKey
	var kc := ke.keycode
	if not ke.ctrl_pressed and not ke.alt_pressed and not ke.meta_pressed and (
			kc in [KEY_F7, KEY_F8] or _comparison_key(ke)):
		if _menu_open():
			return
		if kc == KEY_F7:
			save_marker()
		elif kc == KEY_F8:
			jump_marker(ke.shift_pressed)
		else:
			compare_before(true)
		get_viewport().set_input_as_handled()
		return
	if KEY_VIEWS.has(kc) and not ke.ctrl_pressed and not ke.alt_pressed:
		set_view(String(KEY_VIEWS[kc]), true)
		get_viewport().set_input_as_handled()
		return
	match kc:
		KEY_V:
			var views: Array = VideoSettings.MENU_VIEWS
			var i := views.find(VideoSettings.view)
			i = posmod(i + (-1 if ke.shift_pressed else 1), views.size())
			set_view(String(views[i]), true)
		KEY_M:
			toggle_slowmo()
		KEY_F2:
			_toggle("rings")
		KEY_F3:
			_toggle("scale")
		KEY_F4:
			_toggle("countdown")
		KEY_F6:
			toggle_microphone()
		KEY_F5:
			var modes: Array = VideoSettings.TC_MODES
			var j := posmod(modes.find(VideoSettings.timecode) + 1, modes.size())
			VideoSettings.set_value("timecode", String(modes[j]))
			_toast(Game.tr_key("vid.timecode") + ": " + Game.tr_key("vtc." + String(modes[j])))
		_:
			return
	get_viewport().set_input_as_handled()


func _toggle(key: String) -> void:
	var v := not bool(VideoSettings.get_value(key))
	VideoSettings.set_value(key, v)
	_toast(Game.tr_key("vid." + key) + ": " + Game.tr_key("vid.on" if v else "vid.off"))


## M: before a detonation arms / disarms the slow-motion window; during an explosion eases into a
## slow-motion hold from the current age (M again eases back to real time). M while a window plays
## cancels it with the same ease back (review c1: no hard speed jumps).
func toggle_slowmo() -> void:
	var ex := _explosion()
	if ex == null:
		VideoSettings.set_value("slowmo", not VideoSettings.slowmo)
		_toast(Game.tr_key("vid.slowmo_armed" if VideoSettings.slowmo else "vid.slowmo_off").format(
			{"w": Game.tr_key("vwin." + VideoSettings.slowmo_window)}))
		return
	if slowmo.enabled and slowmo.hold:
		ease_out(ex.age)
		_toast(Game.tr_key("vid.slowmo_release"))
	elif slowmo.enabled:
		ease_out(ex.age)
		_toast(Game.tr_key("vid.slowmo_off").format({"w": ""}))
	else:
		hold_from(ex.age)
		_toast(Game.tr_key("vid.slowmo_hold").format({"k": UiTheme.fmt_sig(1.0 / HOLD_SLOW, 3)}))


## Starts a hold that eases in from real time at `age` (the rate falls to HOLD_SLOW over ~0.5 s of
## video instead of jumping).
func hold_from(age: float) -> void:
	slowmo.configure(age, age, HOLD_SLOW, 0.5)
	var t0 := age + (1.0 - HOLD_SLOW) * slowmo.ramp_age()
	slowmo.t0 = t0
	slowmo.t1 = t0
	slowmo.hold = true
	slowmo.label = "hold"


## Ends the hold or the window at `age`, easing back from the current rate to real time.
func ease_out(age: float) -> void:
	if not slowmo.enabled:
		return
	var r := slowmo.rate(age)
	var t1 := age - maxf(r - slowmo.slow, 0.0) * slowmo.ramp_age()
	slowmo.hold = false
	slowmo.t0 = minf(slowmo.t0, t1)
	slowmo.t1 = t1


func _on_setting_changed(key: String, value: Variant) -> void:
	match key:
		"vid_view":
			set_view(String(value))
		"vid_slowmo":
			VideoSettings.set_value("slowmo", bool(value))
		"vid_window":
			VideoSettings.set_value("slowmo_window", String(value))
		"vid_rings":
			VideoSettings.set_value("rings", bool(value))
		"vid_scale":
			VideoSettings.set_value("scale", bool(value))
		"vid_countdown":
			VideoSettings.set_value("countdown", bool(value))
		"vid_timecode":
			VideoSettings.set_value("timecode", bool(value))


func _toast(s: String) -> void:
	if main and main.ui and main.ui.has_method("show_toast"):
		main.ui.show_toast(s)

class_name SplitView
extends GridContainer
## 2x2 split view of the v2 video tools: four synchronized cameras at increasing distances from
## ground zero (near the 20, 5 and 1 psi rings, and the observer's embrasure), each with its own
## title and countdown. The SubViewports share the main world (terrain, range, explosion volume:
## the volume compositor keeps its state per render target). Poses come from
## VideoCameras.rig_pose(), a function of the explosion age.

const UiTheme = preload("res://scripts/ui/ui_theme.gd")

## Auto-exposure clamp luminance of CameraAttributesPractical at ISO 100: Godot clamps the measured
## average to ISO x (12.5 / 100) / exposure_sensitivity (100) and the tonemapper multiplies by
## auto_exposure_scale / clamp (luminance_multiplier 1 in Forward+), so with min = max = ISO 100 a
## panel's post gain is auto_exposure_scale / PANEL_CLAMP_L: the per-panel exposure of the camera
## model on top of the shared pre-exposure (the compute volume uses that one, so the volume and the
## scene of a panel stay in step).
const PANEL_CLAMP_L := 0.125

var rigs: Array = []
## --overlay_pass: the panels draw no 3D (titles and countdowns only, transparent)
var overlay_pass := false
var _subs: Array[SubViewport] = []
var _cams: Array[Camera3D] = []
var _ovs: Array[VideoOverlay] = []
var _attrs: Array[CameraAttributesPractical] = []
var _gains: Array = [1.0, 1.0, 1.0, 1.0]
var _gain_on := false
var _mult := 1.0


func _init() -> void:
	columns = 2
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("h_separation", 2)
	add_theme_constant_override("v_separation", 2)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var root := get_tree().root
	for i in 4:
		var box := SubViewportContainer.new()
		box.stretch = true
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.size_flags_vertical = Control.SIZE_EXPAND_FILL
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(box)
		var sv := SubViewport.new()
		sv.own_world_3d = false
		sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		sv.screen_space_aa = root.screen_space_aa
		sv.msaa_3d = root.msaa_3d
		sv.use_taa = root.use_taa
		sv.use_debanding = root.use_debanding
		sv.positional_shadow_atlas_size = 2048
		sv.audio_listener_enable_3d = false
		box.add_child(sv)
		var c := Camera3D.new()
		c.keep_aspect = Camera3D.KEEP_WIDTH
		c.near = 0.1
		c.far = 420000.0
		c.fov = 50.0
		sv.add_child(c)
		c.current = true
		var at := CameraAttributesPractical.new()
		at.auto_exposure_enabled = false
		at.auto_exposure_min_sensitivity = 100.0
		at.auto_exposure_max_sensitivity = 100.0
		at.auto_exposure_speed = 64.0
		_attrs.append(at)
		if overlay_pass:
			sv.disable_3d = true
			sv.transparent_bg = true
		var ov := VideoOverlay.new()
		ov.mode = "panel"
		ov.panel_side = "l" if i % 2 == 0 else "r"
		box.add_child(ov)
		_subs.append(sv)
		_cams.append(c)
		_ovs.append(ov)


func camera(i: int) -> Camera3D:
	return _cams[i] if i >= 0 and i < _cams.size() else null


func cameras() -> Array[Camera3D]:
	return _cams


## Keep all four cameras where the comparison started, with the current
## world's clean lighting and no countdown from the later point in time.
## Normal panel updates restore the gains and overlays on release.
func show_before() -> void:
	for i in _cams.size():
		_cams[i].attributes = null
		_ovs[i].visible = false


## Retire the views before the layer leaves the tree. A hidden container can otherwise
## keep updating four worlds and their exposure textures while the player is in the bunker.
func shutdown() -> void:
	visible = false
	for c: Camera3D in _cams:
		c.attributes = null
		c.current = false
	for sv: SubViewport in _subs:
		sv.render_target_update_mode = SubViewport.UPDATE_DISABLED
		sv.disable_3d = true
	_attrs.clear()
	rigs = []


## Post gains of the panels (camera exposure model); on = false: the shared exposure only.
func set_gains(g: Array, on: bool, exposure: float = 1.0) -> void:
	_gains = g.duplicate()
	_gain_on = on
	_mult = exposure


func gain(i: int) -> float:
	return float(_gains[i]) if _gain_on and i < _gains.size() else 1.0


## Per-frame update from the director.
func update_panels(ctx: Dictionary, age: float, has_ex: bool, cd: bool, mic: String = "bunker") -> void:
	if ctx.is_empty() or rigs.is_empty():
		return
	for i in mini(4, rigs.size()):
		var rig: Dictionary = rigs[i]
		var sv := _subs[i]
		var aspect := float(sv.size.x) / maxf(float(sv.size.y), 1.0)
		var pose := VideoCameras.rig_pose(rig, ctx, age if has_ex else 0.0, aspect)
		_cams[i].global_transform = pose["xf"]
		_cams[i].fov = float(pose["fov"])
		# the shared pre-exposure plus this panel's post gain (auto-exposure clamp, see PANEL_CLAMP_L)
		if _gain_on:
			var at := _attrs[i]
			at.exposure_multiplier = _mult
			at.auto_exposure_enabled = true
			at.auto_exposure_scale = PANEL_CLAMP_L * gain(i)
			_cams[i].attributes = at
		elif _cams[i].attributes != null:
			_cams[i].attributes = null
		var ov := _ovs[i]
		ov.visible = not bool(ctx.get("clean", false))
		if not ov.visible:
			continue
		ov.cam = _cams[i]
		ov.ctx = ctx
		ov.age = age
		ov.has_explosion = has_ex
		ov.point = (rig["state"] as Dictionary).duplicate()
		var listening := (mic == "bunker" and bool(rig["bunker"])) or mic == "panel%d" % (i + 1)
		ov.point["sound"] = listening
		ov.show_countdown = cd and (has_ex or age < 0.0)
		var st: Dictionary = rig["state"]
		if bool(rig["bunker"]):
			ov.panel_title = Game.tr_key("split.bunker").format({"d": UiTheme.fmt_dist_m(float(st["ground"]))})
		else:
			ov.panel_title = UiTheme.fmt_dist_m(float(st["ground"]))
		if bool(pose.get("cut", false)):
			ov.panel_title += " · " + Game.tr_key("split.mast")
		if listening:
			ov.panel_title += " · " + Game.tr_key("cd.mic")
		ov.panel_title = "%02d  %s" % [i + 1, ov.panel_title]
		ov.queue_redraw()

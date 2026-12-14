class_name PlayerCamera
extends Camera3D
## Observer camera: mouse look inside the bunker, smooth binocular zoom (wheel, FOV 86 -> 3),
## blast shake, and the cinematographer mode (free flight, director angles).

signal mode_changed(cine: bool)

const FOV_DEFAULT := 86.0
const FOV_MIN := 3.0
const BUNKER_EYE := Vector3.ZERO
const DESK_PITCH := 7.65
const WINDOW_EYE := Vector3(0., .205, -2.695)
const EMBRASURE_EYE := Vector3(0.0, 0.3, -3.55)

var yaw := 0.0
var pitch := deg_to_rad(DESK_PITCH)
var home_yaw := 0.0
var window_weight := 0.0
var window_target := 0.0
# Player-requested close looks. Remember one return pose across both props.
var glance := 0
var _return_look := Vector4.ZERO
var _return_eye := Vector3.ZERO
var _glide := {}
var _glide_age := 0.
var take_input := true
var motion_strength := 1.0
var _level_lens := false
var _last_bunker := Vector4(0., deg_to_rad(DESK_PITCH), FOV_DEFAULT, FOV_DEFAULT)
var _clocked := false
var target_fov := FOV_DEFAULT
var cine := false
var cine_speed := 60.0
var look_enabled := true
var shake := 0.0            # current shake amplitude (0..1+)
var tremor := 0.0           # low-frequency ground tremor
var _shake_t := 0.0
var _noise := FastNoiseLite.new()
var force_embrasure := false   # test rig: binocular view from the embrasure regardless of FOV
var _orbit := false
var _orbit_target := Vector3.ZERO
var _orbit_angle := 0.0
var _orbit_radius := 1000.0
var _orbit_height := 300.0
## v2 video (scripts/video/video_director.gd): an external pose source drives the camera in the
## ground / fireball / binocular / split views. Callable() -> {xf: Transform3D, fov: float}; the
## mouse adds a look offset and the wheel a zoom factor on top of it.
var pose_source := Callable()
var _ext_look := Vector2.ZERO
var _ext_zoom := 1.0


func _ready() -> void:
	keep_aspect = Camera3D.KEEP_WIDTH
	fov = FOV_DEFAULT
	near = 0.05
	far = 420000.0
	_noise.seed = 7
	_noise.frequency = 1.0
	_apply_rotation()
	current = true


func set_look(y: float, p: float) -> void:
	yaw = y
	pitch = p
	_apply_rotation()


func _apply_rotation() -> void:
	if not cine:
		yaw = wrapf(yaw, -PI, PI)
		pitch = clampf(pitch, deg_to_rad(-70.0), deg_to_rad(72.0))
	else:
		pitch = clampf(pitch, deg_to_rad(-89.0), deg_to_rad(89.0))
	# Give the desk camera the effect of a view camera's rising front. Vertical
	# window bars stay vertical. Zoom and off-centre looks smoothly lose the shift.
	var lift := _desk_lift()
	basis = Basis.from_euler(Vector3(pitch - lift, yaw, 0.0), EULER_ORDER_YXZ)
	if lift > .00001:
		var width := 2. * near * tan(deg_to_rad(fov)*.5)
		set_frustum(width, Vector2(0., near*tan(lift)), near, far)
		_level_lens = true
	elif _level_lens:
		projection = Camera3D.PROJECTION_PERSPECTIVE
		_level_lens = false


func _desk_lift() -> float:
	if cine or force_embrasure or pose_source.is_valid() or Args.has("pin_lens"):
		return 0.
	var fade := smoothstep(51., 85., fov) * smoothstep(.5,.91,cos(yaw))
	return deg_to_rad(DESK_PITCH)*fade


## v2 video: drive the camera from an external pose (see pose_source); an invalid Callable ends it.
func set_pose_source(c: Callable) -> void:
	clear_glance()
	pose_source = c
	_ext_look = Vector2.ZERO
	_ext_zoom = 1.0
	_orbit = false


func _unhandled_input(event: InputEvent) -> void:
	if not take_input or not look_enabled:
		return
	if pose_source.is_valid():
		if event is InputEventMouseMotion and look_enabled and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			var sens := 0.0022 * (fov / FOV_DEFAULT)
			_ext_look.x -= event.relative.x * sens
			_ext_look.y = clampf(_ext_look.y - event.relative.y * sens, deg_to_rad(-60.0), deg_to_rad(60.0))
		elif event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				_ext_zoom = maxf(0.05, _ext_zoom / 1.18)
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_ext_zoom = minf(1.6, _ext_zoom * 1.18)
			elif event.button_index == MOUSE_BUTTON_MIDDLE:
				_ext_zoom = 1.0
				_ext_look = Vector2.ZERO
		return
	if not cine and event is InputEventKey and event.pressed and not event.echo:
		var code: int = event.physical_keycode if event.physical_keycode else event.keycode
		match code:
			KEY_Z, KEY_X:
				inspect_prop(1 if code == KEY_Z else 2)
				get_viewport().set_input_as_handled()
			KEY_W, KEY_S:
				if glance != 0 or not _glide.is_empty():
					face_window()
				window_target = 1. if code == KEY_W else 0.
			KEY_HOME:
				face_window()
	if event is InputEventMouseMotion and look_enabled and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var sens := 0.0022 * (fov / FOV_DEFAULT)
		var turn := Vector4(-event.relative.x*sens,-event.relative.y*sens,0.,0.)
		yaw += turn.x
		pitch += turn.y
		if not _glide.is_empty():
			# Look around even while leaning. Cursor jitter from a captured
			# window must never abort the lens halfway into a close-up.
			_glide.from = (_glide.from as Vector4) + turn
			_glide.to = (_glide.to as Vector4) + turn
		_apply_rotation()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			target_fov = maxf(FOV_MIN, target_fov / 1.18)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			target_fov = minf(FOV_DEFAULT, target_fov * 1.18)
		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			target_fov = FOV_DEFAULT
		if not _glide.is_empty():
			var adjusted: Vector4 = _glide.to
			adjusted.z = target_fov
			_glide.to = adjusted


func clear_glance() -> void:
	_glide.clear()
	glance = 0


func inspect_prop(which: int) -> void:
	if cine or pose_source.is_valid() or not look_enabled or not take_input:
		return
	if glance == 0 and _glide.is_empty():
		_return_look = Vector4(yaw,pitch,target_fov,window_target)
		_return_eye = position
	glance = 0 if glance == which else which
	var dest := _return_look
	var dest_eye := _return_eye
	if glance > 0:
		# KEEP_WIDTH. Both views leave some instrument panel in frame as
		# a visual anchor. The receiver remains a real moving SubViewport.
		dest = Vector4(deg_to_rad(30.4),deg_to_rad(-8.1),29.,0.) if glance == 1 else Vector4(deg_to_rad(-31.8),deg_to_rad(-12.8),27.,0.)
		dest_eye = BUNKER_EYE
	_glide = {"from": Vector4(yaw,pitch,fov,window_weight), "to": dest,
		"pos": position, "end": dest_eye,
		"duration": (.39 + .22*position.distance_to(dest_eye))*clampf(motion_strength,0.,1.)}
	_glide_age = 0.
	window_target = dest.w
	target_fov = dest.z
	_advance_glance(0.)


func _advance_glance(dt: float) -> void:
	_glide_age += dt
	var d: float = _glide.duration
	var s := 1. if d <= .001 else clampf(_glide_age/d,0.,1.)
	var w := smoothstep(0.,1.,s)
	var a: Vector4 = _glide.from
	var b: Vector4 = _glide.to
	yaw = lerp_angle(a.x,b.x,w)
	pitch = lerpf(a.y,b.y,w)
	fov = lerpf(a.z,b.z,w)
	window_weight = lerpf(a.w,b.w,w)
	var origin: Vector3 = _glide.pos
	position = origin.lerp(_glide.end,w)
	position.y += .08 * sin(w*PI) * minf(1.,origin.distance_to(_glide.end))
	if s >= 1.:
		_glide.clear()
	_apply_rotation()


func set_cine(on: bool) -> void:
	clear_glance()
	var restore := cine and not on
	if on and not cine and not pose_source.is_valid():
		_last_bunker = Vector4(yaw, pitch, fov, target_fov)
	cine = on
	_orbit = false
	pose_source = Callable()
	if not on:
		if restore:
			yaw = _last_bunker.x
			pitch = _last_bunker.y
			fov = _last_bunker.z
			target_fov = _last_bunker.w
		_place_eye(0.)
		_apply_rotation()
	mode_changed.emit(on)


func face_window() -> void:
	clear_glance()
	target_fov = FOV_DEFAULT
	window_target = 0.
	set_look(home_yaw, deg_to_rad(DESK_PITCH))


func set_lean(k: float) -> void:
	window_target = clampf(k,0.,1.)
	window_weight = window_target
	if not cine and not pose_source.is_valid():
		_place_eye(0.)


func _place_eye(dt: float) -> void:
	# The observer stands up slightly before leaning over the instruments.
	window_weight = move_toward(window_weight, window_target, dt / 1.18)
	var w := smoothstep(.0, 1., window_weight)
	var pos := BUNKER_EYE.lerp(WINDOW_EYE, w)
	pos.y += sin(w*PI)*.091
	var zoom := smoothstep(.0, 1., clampf((55.0-fov)/35.0, .0, 1.))
	zoom *= smoothstep(.15,.6,cos(yaw))
	# A closer look at a glass or a live trace must not move the observer
	# through that instrument. Only a look out of the window leans forward.
	zoom *= smoothstep(-.1396,-.0305,pitch)
	position = pos.lerp(EMBRASURE_EYE, 1.0 if force_embrasure else zoom)


## Reconstruct shake from the simulation clock. Holding, reversing or skipping
## time has exactly the same geometry as projecting a recorded frame at that age.
func sample_reaction(ground: float, air: float, peak: float) -> void:
	_clocked = true
	_shake_t = fposmod(air, 90.) if air >= 0. else fposmod(ground,90.)
	var t := maxf(air,0.)
	var u := maxf(ground,0.)
	var response := clampf(0.1+peak*.35,0.,3.)
	var a := clampf(.15+log(1.+peak)*.25, .0, 1.2)
	var short := exp(-t*3.1)
	var room := .31*exp(-t*1.21) + .13*exp(-absf(t-.31)*11.)
	shake = response*(short+room)*motion_strength if air>=0. else 0.
	tremor = a*exp(-u*1.59)*motion_strength if ground>=0. else 0.
	if air>=0.:
		tremor += response*.19*exp(-t*.98)*motion_strength


func director_angle(idx: int, blast_pos: Vector3, cloud_h: float, cap_r: float) -> void:
	# 1 bunker, 2 side view of the shock wave, 3 low angle at the cloud, 4 orbit
	if not cine:
		set_cine(true)
	_orbit = false
	pose_source = Callable()
	var to_blast := blast_pos - BUNKER_EYE
	var dist := Vector2(to_blast.x, to_blast.z).length()
	var fwd := Vector3(to_blast.x, 0, to_blast.z).normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	match idx:
		1:
			position = BUNKER_EYE + Vector3(0, 0, -6.0)
			_look_at(blast_pos + Vector3(0, cloud_h * 0.35, 0))
		2:
			var side_d := maxf(cap_r * 3.0, dist * 0.6)
			position = blast_pos + right * side_d - fwd * dist * 0.15
			position.y = TerrainMath.height(position.x, position.z) + 30.0
			_look_at(blast_pos + Vector3(0, cloud_h * 0.3, 0))
		3:
			position = blast_pos - fwd * maxf(cap_r * 2.2, 2000.0)
			position.y = TerrainMath.height(position.x, position.z) + 4.0
			_look_at(blast_pos + Vector3(0, cloud_h * 0.75, 0))
		4:
			_orbit = true
			_orbit_target = blast_pos
			_orbit_radius = maxf(cap_r * 3.5, 1500.0)
			_orbit_height = maxf(cloud_h * 0.25, 200.0)
			_orbit_angle = atan2(-fwd.x, -fwd.z)
	target_fov = 60.0


func _look_at(p: Vector3) -> void:
	var d := (p - global_position).normalized()
	yaw = atan2(-d.x, -d.z)
	pitch = asin(clampf(d.y, -1.0, 1.0))
	_apply_rotation()


func _process(delta: float) -> void:
	var rdelta := delta / maxf(Engine.time_scale, 0.0001) if Engine.time_scale > 0.0 else delta
	if pose_source.is_valid() and _apply_external(rdelta):
		return
	if projection != Camera3D.PROJECTION_PERSPECTIVE and not _level_lens:
		projection = Camera3D.PROJECTION_PERSPECTIVE   # (a video view's lens shift ended)
	# smooth, stabilised zoom
	if not _glide.is_empty():
		_advance_glance(rdelta)
	else:
		fov = lerpf(fov, target_fov, 1.0 - exp(-rdelta * 6.0))
		if not cine:
			_place_eye(rdelta)
	if cine and take_input and look_enabled:
		_cine_move(rdelta)
	# shake (applied as a small rotation + position jitter around the base pose)
	if not _clocked:
		_shake_t += rdelta
	_apply_rotation()
	var amp := shake
	var trem := tremor
	h_offset = 0.0
	v_offset = 0.0
	if amp > 0.0005 or trem > 0.0005:
		var zoom_k := fov / FOV_DEFAULT
		var sx := _noise.get_noise_2d(_shake_t * 23.0, 0.0) * amp + _noise.get_noise_2d(_shake_t * 4.0, 50.0) * trem
		var sy := _noise.get_noise_2d(0.0, _shake_t * 21.0) * amp + _noise.get_noise_2d(70.0, _shake_t * 5.0) * trem
		var sr := _noise.get_noise_2d(_shake_t * 17.0, 99.0) * amp
		basis = Basis.from_euler(Vector3(pitch - _desk_lift() + sy * 0.05 * zoom_k, yaw + sx * 0.05 * zoom_k, sr * 0.03), EULER_ORDER_YXZ)
		h_offset = sx * 0.06
		v_offset = sy * 0.06
	if not _clocked:
		shake = maxf(shake - rdelta * (0.6 + shake * 0.8), 0.0)
		tremor = maxf(tremor - rdelta * 0.35, 0.0)


## v2 video: applies the external pose now (a view set after this camera's _process in the frame
## would otherwise show the previous camera in that frame: the Movie Maker pre-roll's first frame).
func apply_pose_now() -> void:
	if pose_source.is_valid():
		_apply_external(0.0)


## v2 video: pose from pose_source (its own age-driven shake included). False = no pose yet.
func _apply_external(rdelta: float) -> bool:
	var p: Variant = pose_source.call()
	if not (p is Dictionary) or (p as Dictionary).is_empty():
		return false
	var xf: Transform3D = p["xf"]
	var b := xf.basis
	if _ext_look != Vector2.ZERO:
		b = Basis(Vector3.UP, _ext_look.x) * b * Basis(Vector3.RIGHT, _ext_look.y)
	global_transform = Transform3D(b, xf.origin)
	fov = clampf(float(p["fov"]) * _ext_zoom, 0.5, 120.0)
	target_fov = clampf(fov, FOV_MIN, FOV_DEFAULT)
	# vertical lens shift (s half-heights, "shift"): an off-axis frustum keeps the verticals vertical
	# where a tilt would make them converge (the ground cameras look up at the cloud)
	var s := float(p.get("shift", 0.0))
	if absf(s) > 1.0e-4:
		var vp := get_viewport().get_visible_rect().size if is_inside_tree() else Vector2(16.0, 9.0)
		var aspect := vp.x / maxf(vp.y, 1.0)
		var w := 2.0 * near * tan(deg_to_rad(fov) * 0.5)
		set_frustum(w, Vector2(0.0, s * w / aspect * 0.5), near, far)
	elif projection != Camera3D.PROJECTION_PERSPECTIVE:
		projection = Camera3D.PROJECTION_PERSPECTIVE
	h_offset = 0.0
	v_offset = 0.0
	# the bunker's own shake (set by the explosion at the bunker) does not apply out here
	shake = maxf(shake - rdelta * (0.6 + shake * 0.8), 0.0)
	tremor = maxf(tremor - rdelta * 0.35, 0.0)
	return true


func _cine_move(delta: float) -> void:
	if _orbit:
		_orbit_angle += delta * 0.08
		position = _orbit_target + Vector3(sin(_orbit_angle) * _orbit_radius, _orbit_height, cos(_orbit_angle) * _orbit_radius)
		_look_at(_orbit_target + Vector3(0, _orbit_height * 1.5, 0))
		return
	var v := Vector3.ZERO
	if Input.is_key_pressed(KEY_W):
		v -= basis.z
	if Input.is_key_pressed(KEY_S):
		v += basis.z
	if Input.is_key_pressed(KEY_A):
		v -= basis.x
	if Input.is_key_pressed(KEY_D):
		v += basis.x
	if Input.is_key_pressed(KEY_E):
		v += Vector3.UP
	if Input.is_key_pressed(KEY_Q):
		v -= Vector3.UP
	if v.length_squared() > 0.0:
		var spd := cine_speed
		if Input.is_key_pressed(KEY_SHIFT):
			spd *= 12.0
		if Input.is_key_pressed(KEY_CTRL):
			spd *= 0.15
		position += v.normalized() * spd * delta
		var g := TerrainMath.height(position.x, position.z) + 1.5
		if position.y < g:
			position.y = g

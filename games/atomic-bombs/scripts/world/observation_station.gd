extends Node3D
## Last Light. Everything below is driven by the launch clock, including very
## small movements. There are no timers, stateful rigid bodies or TIME uniforms.
const MODEL := preload("res://assets/observatory/station.glb")
const ENAMEL := preload("res://shaders/desk_enamel.gdshader")
const GLASS := preload("res://shaders/tumbler.gdshader")
const PILOT := preload("res://shaders/pilot.gdshader")
const TUBE := preload("res://shaders/crt.gdshader")
const GREEN := preload("res://assets/observatory/enamel.jpg")
const BUMP := preload("res://assets/observatory/enamel_normal.png")
const ROUGH := preload("res://assets/observatory/enamel_rough.jpg")
const RESIDUE := preload("res://assets/observatory/residue.jpg")
const BLOCK := 2
const SURFACE := -0.470
const GLASS_AT := Vector3(.974, SURFACE + 0.0004, -1.61)
const CHAIN_AT := Vector3(-2.694, 1.24, -3.186)
const PEN_AXIS := -.245
const PEN_FLOOR := -1.693
const PEN_HIT := 7.40
const PEN_DROP := PEN_HIT - 0.498
const LOOKS := {
	# colour, metallic, roughness
	"Iron": ["373638", .63, .38], "Nickel": ["a69c89", .78, .27],
	"Rubber": ["151519", .02, .72], "Bakelite": ["27221d", .13, .33],
	"Brass": ["a87945", .67, .31], "Ivory": ["afa383", .08, .53],
	"Hatch": ["635f54", .27, .61], "Latch": ["70685a", .62, .35],
	"PullChain": ["9f907c", .66, .34], "PullWeight": ["ca984a", .66, .31],
	"Paint": ["ffac18", .14, .40], "Lead": ["282128", .11, .38],
	"Cedar": ["edc98e", .06, .71], "Ferrule": ["cebc95", .67, .27],
	"Eraser": ["bd6450", .0, .74], "Ink": ["45280b", .0, .54]
}
const PENCIL := ["Paint", "Lead", "Cedar", "Ferrule", "Eraser", "Ink"]
const WATER := ["Glass", "Rim", "Liquid", "Meniscus"]
const TUBES := ["VideoTube", "GroundTube", "AirTube"]

var pencil := Node3D.new()
var tumbler := Node3D.new()
var chain := Node3D.new()
var door := Node3D.new()
var enamel := ShaderMaterial.new()
var desk := ShaderMaterial.new()
var liquid: Array[ShaderMaterial] = []
var screens: Array[ShaderMaterial] = []
var bulbs: Array[ShaderMaterial] = []
var spills: Array[OmniLight3D] = []
var _dim := 1.
var _level := 1.
var _street: SubViewport
var _eye: Camera3D
var _pose: Dictionary
var _video_frame := -99999999
var _cut := 1.0e6
var _monitor_enabled := true
var _tuned := false
var _gain := 2.45


func _ready() -> void:
	pencil.name = "Pencil"
	tumbler.name = "Tumbler"
	chain.name = "Chain"
	door.name = "Door"
	for pivot: Node3D in [pencil, tumbler, chain, door]:
		add_child(pivot)
	chain.position = CHAIN_AT
	tumbler.position = GLASS_AT
	screens.resize(3)
	bulbs.resize(6)
	for m in [enamel, desk]:
		m.shader = ENAMEL
		m.set_shader_parameter("enamel", GREEN)
		m.set_shader_parameter("enamel_normal", BUMP)
		m.set_shader_parameter("finish", ROUGH)
		m.set_shader_parameter("marks", RESIDUE)
	desk.set_shader_parameter("bench", true)
	var visual := MODEL.instantiate()
	add_child(visual)
	for child in visual.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		var part := String(mi.name)
		mi.layers = BLOCK
		mi.lod_bias = 4.
		mi.material_override = _look_for(part)
		if part in PENCIL:
			mi.reparent(pencil, false)
		elif part in WATER:
			mi.reparent(tumbler, false)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif part in ["PullChain", "PullWeight"]:
			mi.reparent(chain, false)
		elif part in ["Hatch", "Latch"]:
			mi.reparent(door, false)
	for i in 3:
		var l := OmniLight3D.new()
		l.position = Vector3((i - 1) * 1.064 + .183, -.29, -1.987)
		l.light_color = Color(1., .57, .215)
		l.light_energy = .011
		l.light_specular = .45
		l.omni_range = .37
		l.omni_attenuation = 1.35
		l.light_cull_mask = BLOCK
		add_child(l)
		spills.append(l)
	begin_take()
	sample(-1., -1., -1., 0.)


func _look_for(part: String) -> Material:
	if part == "Bench":
		return desk
	if part == "Enamel":
		return enamel
	if part in TUBES:
		var m := ShaderMaterial.new()
		m.shader = TUBE
		var i := TUBES.find(part)
		m.set_shader_parameter("channel", i)
		screens[i] = m
		return m
	if part in WATER:
		var m := ShaderMaterial.new()
		m.shader = GLASS
		m.set_shader_parameter("mist", RESIDUE)
		var i := WATER.find(part)
		m.set_shader_parameter("part", i)
		m.render_priority = [6, 7, 4, 5][i]
		liquid.append(m)
		return m
	if part.begins_with("Pilot") or part.begins_with("Reserve"):
		var m := ShaderMaterial.new()
		m.shader = PILOT
		var alarm := part.begins_with("Reserve")
		bulbs[int(part.right(1)) + (3 if alarm else 0)] = m
		m.set_shader_parameter("hue", Color("e0350e") if alarm else Color("ff8b23"))
		return m
	var mat := StandardMaterial3D.new()
	var entry: Array = LOOKS[part]
	mat.albedo_color = Color(entry[0])
	mat.metallic = float(entry[1])
	mat.roughness = float(entry[2])
	mat.disable_ambient_light = true
	return mat


## Reset only when changing the actual take. A seek can keep the selected camera.
func begin_take() -> void:
	_pose = {}
	_cut = 1.0e6
	_tuned = false
	_video_frame = -99999999
	if _street:
		_street.render_target_update_mode = SubViewport.UPDATE_DISABLED
	screens[0].set_shader_parameter("signal_live", 0.)
	screens[0].set_shader_parameter("relay", 0.)
	screens[0].set_shader_parameter("search_time", -1.)


## A brief horizontal hold correction on the same clock as the switch in
## the left monitor. The shot rig, menu and other launches never trigger it.
func prelude_relay(remaining: float) -> void:
	var age := 5.83 - remaining
	var wobble := smoothstep(.0,.19,age)*(1.-smoothstep(.19,.65,age))
	screens[0].set_shader_parameter("relay", wobble)


const RoomCues := preload("res://scripts/core/room_cues.gd")
var _red := -1.


func emergency_glow(value: float) -> void:
	if is_equal_approx(value, _red):
		return
	_red = value
	for surface in [enamel,desk]:
		surface.set_shader_parameter("standby",value)
	if not screens.is_empty():
		screens[0].set_shader_parameter("standby",value)


func lights(level: float, night: bool, base: float) -> void:
	_level = clampf(level, 0., 1.)
	_dim = .32 if night else clampf(1.35/base, .34, 2.12)
	_gain = 9.0 if night else 2.45
	desk.set_shader_parameter("power", _level)
	desk.set_shader_parameter("dimmer", _dim)
	enamel.set_shader_parameter("power", _level)
	for tube in screens:
		tube.set_shader_parameter("night_gain", _dim)
		tube.set_shader_parameter("power", .19+.81*_level)
	for mat in liquid:
		mat.set_shader_parameter("light", _dim*(.19+.81*_level))


func _light_state(ts: float, tr: float) -> void:
	var a := 1.0 - smoothstep(.08, .25, tr)
	var b := 1.0 - .88*smoothstep(.04, .13, ts)
	var c := 1.0 - .97*smoothstep(.0, .06, ts)
	var weights := Vector3(a, b, c)
	desk.set_shader_parameter("lamp_weights", weights)
	for i in 3:
		bulbs[i].set_shader_parameter("watt", weights[i]*_dim*3.0*(.06+.94*_level))
		bulbs[i+3].set_shader_parameter("watt", (1.0-weights[i])*_dim*.88*(.39+.61*_level))
		spills[i].light_energy = .009*weights[i]*_dim*_level


func set_monitor(on: bool) -> void:
	if on == _monitor_enabled:
		return
	_monitor_enabled = on
	_video_frame = -99999999
	if not on and _street:
		_street.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if not screens.is_empty():
		screens[0].set_shader_parameter("signal_live", 1. if on and not _pose.is_empty() else 0.)


## A narrow lens can skip the expensive screen render, while the actual
## receiver still fails on schedule. The mixer uses the same event time.
func monitor_cut(video: Node) -> float:
	if not video or Args.has("norange") or Args.has("nocctv"):
		return INF
	if _pose.is_empty():
		_pose = video.street_pose()
		if _pose.is_empty():
			return INF
		_cut = float(_pose["arrival"])
		screens[0].set_shader_parameter("signal_live", 1. if _monitor_enabled else 0.)
	return _cut


## Render the actual, once-selected porch into the left tube. There is deliberately
## no recursive room layer, native audio listener, extra compositor or full-screen HUD.
func update_feed(video: Node, cam: PlayerCamera, t: float, forced := false) -> void:
	if not is_inside_tree() or DisplayServer.get_name() == "headless":
		return
	var enabled := _monitor_enabled and is_finite(monitor_cut(video))
	enabled = enabled and cam != null and not cam.cine and not cam.pose_source.is_valid()
	enabled = enabled and cam.position.z > -1.91
	# Binocular framing can point down at the actual receiver. Do not
	# freeze it when the user is inspecting the door on a narrow lens.
	if enabled and cam.fov < 41.:
		enabled = false
		for x in [-1.39,-1.232,-1.08]:
			if cam.is_position_in_frustum(Vector3(x,-.345,-2.055)):
				enabled = true
				break
	if not enabled or t > _cut + .5:
		if _street:
			_street.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_video_frame = -99999999
		return
	if not _tuned:
		_tuned = true
		if _street == null:
			_create_feed()
		_eye.global_transform = Transform3D(_pose["basis"], _pose["pos"])
		_eye.fov = float(_pose["fov"])
	# Update on the same clock as the live view so a pause really freezes the tube.
	var frame := floori(t*15.0)
	if frame != _video_frame or forced:
		_street.render_target_update_mode = SubViewport.UPDATE_ONCE
		_video_frame = frame


func _create_feed() -> void:
	_street = SubViewport.new()
	_street.name = "StreetFeed"
	_street.size = Vector2i(256,144)
	_street.disable_3d = false
	_street.gui_disable_input = true
	_street.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_street.audio_listener_enable_3d = false
	_street.positional_shadow_atlas_size = 0
	add_child(_street)
	_eye = Camera3D.new()
	_eye.name = "Porch"
	_eye.compositor = Compositor.new()
	_eye.keep_aspect = Camera3D.KEEP_HEIGHT
	_eye.cull_mask = ((1<<20)-1) & ~BLOCK
	_eye.near = .12
	_eye.far = 6000.
	_street.add_child(_eye)
	_eye.make_current()
	screens[0].set_shader_parameter("street_camera", _street.get_texture())


func sample(t: float, tg: float, ts: float, p: float) -> void:
	# Synchronized to sound_drama.gd, including for weak arrivals.
	var level := clampf(pow(maxf(.0,p)/1.8, .41), 0., 1.)
	var u := maxf(ts, 0.)
	var ground := maxf(tg, 0.)
	var r := t-_cut
	var shake := sin(u*33.) * exp(-u*3.6)
	var ring := sin(u*21.) * exp(-u*1.72)
	var touch := maxf(0.,tg-.92)
	var wobble := (shake*.036 + ring*.024 + sin(touch*81.)*exp(-touch*8.)*.0024)*level
	tumbler.rotation.z = wobble
	tumbler.position = GLASS_AT + Vector3(.003*shake, absf(wobble)*.043, .019*smoothstep(.0,.37,ts))*level
	chain.rotation = Vector3(level*(.28*sin(3.21*u)*exp(-u*.21)+.012*sin(3.38*ground)*exp(-ground*.41)),
			.09*sin(2.3*u)*exp(-u*.46), level*.19*sin(3.15*u)*exp(-u*.24))
	var catch_age := maxf(0.,ts-RoomCues.LINK)
	for contact in [0.,.313,.705]:
		var link := maxf(0.,catch_age-float(contact))
		chain.rotation.z += level*.044*sin(link*65.)*exp(-link*18.-float(contact)*2.)
	var slam := maxf(0.,ts-.31)
	door.position.z = level*.036*(sin(10.03*minf(u,.313)) + .29*sin(slam*60.)*exp(-slam*8.))
	_move_pencil(tg, ts, level)
	desk.set_shader_parameter("glass_base", tumbler.position)
	desk.set_shader_parameter("pen", pencil.position)
	desk.set_shader_parameter("angle", pencil.rotation.y)
	for m in liquid:
		m.set_shader_parameter("times", Vector2(tg,ts))
		m.set_shader_parameter("strength", level)
	for tube in screens:
		tube.set_shader_parameter("signal_age", t)
		tube.set_shader_parameter("ground_time", tg)
		tube.set_shader_parameter("air_time", ts)
		tube.set_shader_parameter("street_time", r)
		tube.set_shader_parameter("shake_level", level)
	# No new camera render: only the receiver has power. One analytic
	# interval drives both the spring contact and the deflection coils.
	var attempt := RoomCues.rescan(_cut, t - ts)
	var scan := t - attempt if is_finite(attempt) else -1.
	var phase := scan / RoomCues.SEEK_RELEASE
	var search_glow := smoothstep(.015,.27,phase)*(1.-smoothstep(.72,1.08,phase))
	var bounce := 1.-smoothstep(.18,.61,r)+.78*search_glow
	desk.set_shader_parameter("receiver_glow", bounce if _monitor_enabled and not _pose.is_empty() else 0.)
	screens[0].set_shader_parameter("search_time", phase)
	screens[0].set_shader_parameter("camera_gain", _gain)
	_light_state(ts,r)


func _move_pencil(tg: float, ts: float, level: float) -> void:
	var axis := Vector3(cos(PEN_AXIS), .0, -sin(PEN_AXIS))
	var ortho := Vector3(sin(PEN_AXIS), .0, cos(PEN_AXIS))
	var end := GLASS_AT + axis*.093 + ortho*.0603
	var roll := clampf((tg-.18)/.74,0.,1.)
	var travel := .068 + .062*level
	var kick := maxf(.0,tg-.92)
	var retreat := .012*exp(-kick*6.)*sin(kick*20.)*level
	var offset := travel*(1.-roll*roll)+retreat
	var pos := end + offset*ortho
	var slide := smoothstep(.0,.32,ts)
	var approach := .78*smoothstep(.12,1.26,ts)+.16*smoothstep(1.42,5.66,ts)+.06*smoothstep(5.84,PEN_DROP,ts)
	pos.x = lerpf(pos.x, 1.116, slide)
	pos.y += .0057 + absf(sin(clampf(ts, .0,.24)*PI/.24)) * .012 * level
	pos.z = lerpf(pos.z, -1.367, approach)
	var theta := PEN_AXIS + .166*slide + .082*approach
	var spin := (offset-.151*approach)/.006
	if ts > PEN_DROP:
		var fall := minf(ts-PEN_DROP,.498)
		pos.y = lerpf(SURFACE+.006,PEN_FLOOR, (fall/.498)*(fall/.498))
		var bounce := maxf(0.,ts-PEN_HIT)
		if bounce < .13:
			pos.y += 4.9*bounce*(.13-bounce)
		elif bounce < .20:
			pos.y += 4.9*(bounce-.13)*(.20-bounce)
		pos.z += .59*fall+.13*minf(bounce,.28)
		pos.x += .093*fall
		theta += .74*fall
		spin += fall*30.+minf(bounce,.33)*12.
	pencil.position = pos
	pencil.rotation = Vector3(spin,theta,0.)

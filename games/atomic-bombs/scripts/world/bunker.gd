class_name Bunker
extends Node3D
## Procedural concrete observation bunker with a panoramic window, console desk,
## ceiling lights, emergency light, glass panes (crack/shatter), ceiling dust and shake response.

const LAYER_BUNKER := 2           # bit index 1 -> value 2
const ROOM_X := 7.2
const ROOM_Z_FRONT := -3.2
const ROOM_Z_BACK := 4.2
const FLOOR_Y := -1.7
const CEIL_Y := 3.74
const WIN_X := 6.4
const WIN_Y0 := -0.48
const WIN_Y1 := 2.55
const GLASS_Z := -3.382
const WALL_T := 1.4
const MULLIONS := [-4.43, -3.103, -2.424, 2.424, 4.43]
const PANE_HALF := 2.424 - .039
const EDGE_Y := 2.462

var concrete: StandardMaterial3D
var concrete_floor: StandardMaterial3D
var steel: StandardMaterial3D
var glass_mats: Array[ShaderMaterial] = []
var lamps: Array[OmniLight3D] = []
var lamp_meshes: Array[MeshInstance3D] = []
var lamp_mat: StandardMaterial3D
var emergency: OmniLight3D
var emergency_mat: StandardMaterial3D
var dust := preload("res://scripts/world/ceiling_dust.gd").new()
var station := preload("res://scripts/world/observation_station.gd").new()
var swinging_light: Node3D
var _power := 1.0
var _base := 1.
var _bounce := OmniLight3D.new()
var flash_light: DirectionalLight3D
## v2.2: the flash entering through the window, scattered by the room (first bounces): a soft fill
var bounce_light: OmniLight3D

var lights_health := 1.0        # 1 = fine, 0 = dead
var crack := 0.0
var shattered := false
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 1337
	_make_materials()
	_build_room()
	_build_window()
	station.name = "Station"
	add_child(station)
	_build_lights()
	_build_dust()
	_build_flash_light()
	# All three reflective surfaces use the actual lamp and prop positions.
	# No cached cubemaps. Their frozen lighting used to survive a power cut.


func _make_materials() -> void:
	concrete = StandardMaterial3D.new()
	concrete.albedo_texture = preload("res://assets/observatory/cast.jpg")
	concrete.normal_enabled = true
	concrete.normal_texture = preload("res://assets/observatory/cast_normal.jpg")
	concrete.normal_scale = .68
	concrete.roughness = .88
	concrete.uv1_triplanar = true
	concrete.uv1_world_triplanar = true
	concrete.uv1_scale = Vector3.ONE*.32
	concrete.disable_ambient_light = true
	concrete_floor = concrete.duplicate()
	concrete_floor.albedo_color = Color(0.72, 0.72, 0.72)
	concrete_floor.roughness = 0.8
	steel = StandardMaterial3D.new()
	steel.albedo_color = Color(0.20, 0.22, 0.20)
	steel.metallic = 0.6
	steel.roughness = 0.5
	steel.disable_ambient_light = true
	lamp_mat = StandardMaterial3D.new()
	lamp_mat.albedo_color = Color(1, 1, 1)
	lamp_mat.emission_enabled = true
	lamp_mat.emission = Color(1.0, 0.92, 0.78)
	lamp_mat.emission_energy_multiplier = 6.0
	emergency_mat = StandardMaterial3D.new()
	emergency_mat.albedo_color = Color(0.3, 0.02, 0.02)
	emergency_mat.emission_enabled = true
	emergency_mat.emission = Color(1.0, 0.08, 0.04)
	emergency_mat.emission_energy_multiplier = 0.0


func _box(size: Vector3, pos: Vector3, mat: Material, parent: Node3D = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	mi.layers = LAYER_BUNKER
	parent.add_child(mi)
	return mi


func _build_room() -> void:
	var w := ROOM_X * 2.0
	var depth := ROOM_Z_BACK - ROOM_Z_FRONT
	var zc := (ROOM_Z_BACK + ROOM_Z_FRONT) * 0.5
	var t := 0.6
	# floor, ceiling, back and side walls
	_box(Vector3(w + 2 * t, t, depth + WALL_T + t), Vector3(0, FLOOR_Y - t * 0.5, zc - WALL_T * 0.5), concrete_floor)
	_box(Vector3(w + 2 * t, 1.6, depth + WALL_T + t), Vector3(0, CEIL_Y + 0.8, zc - WALL_T * 0.5), concrete)
	_box(Vector3(w + 2 * t, CEIL_Y - FLOOR_Y, t), Vector3(0, (CEIL_Y + FLOOR_Y) * 0.5, ROOM_Z_BACK + t * 0.5), concrete)
	_box(Vector3(t, CEIL_Y - FLOOR_Y, depth + WALL_T), Vector3(-ROOM_X - t * 0.5, (CEIL_Y + FLOOR_Y) * 0.5, zc - WALL_T * 0.5), concrete)
	_box(Vector3(t, CEIL_Y - FLOOR_Y, depth + WALL_T), Vector3(ROOM_X + t * 0.5, (CEIL_Y + FLOOR_Y) * 0.5, zc - WALL_T * 0.5), concrete)
	# front wall around the window opening
	var fz := ROOM_Z_FRONT - WALL_T * 0.5
	_box(Vector3(w, WIN_Y0 - FLOOR_Y, WALL_T), Vector3(0, (WIN_Y0 + FLOOR_Y) * 0.5, fz), concrete)
	# The top reveal rises outwards and overlaps the roof slab at both ends.
	# Its lower edge sits above the top gasket at the glass plane. A monolithic
	# shadow-casting solid avoids light leaks where the lining meets the ceiling.
	const RISE := .81
	const MID := WIN_Y1 + RISE * (GLASS_Z - (ROOM_Z_FRONT - WALL_T*.5))
	var head := _box(Vector3(w,1.58,WALL_T), Vector3(0, MID + .79,fz),concrete)
	head.name = "RakedLintel"
	head.basis = Basis(Vector3.RIGHT, Vector3.UP, Vector3(0.,-RISE,1.))
	var side_w := ROOM_X - WIN_X
	_box(Vector3(side_w, CEIL_Y - WIN_Y0, WALL_T), Vector3(-ROOM_X + side_w * 0.5, (WIN_Y0 + CEIL_Y) * 0.5, fz), concrete)
	_box(Vector3(side_w, CEIL_Y - WIN_Y0, WALL_T), Vector3(ROOM_X - side_w * 0.5, (WIN_Y0 + CEIL_Y) * 0.5, fz), concrete)
	# outer shell: thick earth-covered concrete mass so the bunker looks solid from outside
	var shell := _box(Vector3(w + 6.0, CEIL_Y - FLOOR_Y + 3.0, depth + WALL_T + 5.0), Vector3(0, (CEIL_Y + FLOOR_Y) * 0.5 + 0.6, zc - WALL_T * 0.5 + 1.2), concrete)
	shell.layers = 1 # visible from the cine camera; hidden from inside by the room walls
	var sm := shell.mesh as BoxMesh
	sm.flip_faces = false
	shell.visible = false # enabled in cine mode by main
	shell.name = "OuterShell"
	# ceiling beams
	for i in 5:
		var x := -ROOM_X + 1.4 + i * (ROOM_X * 2.0 - 2.8) / 4.0
		_box(Vector3(0.35, 0.35, depth), Vector3(x, CEIL_Y - 0.175, zc), concrete)
	# conduit pipes along the ceiling
	for k in 2:
		var pipe := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.05
		cm.bottom_radius = 0.05
		cm.height = ROOM_X * 2.0
		pipe.mesh = cm
		pipe.rotation_degrees = Vector3(0, 0, 90)
		pipe.position = Vector3(0, CEIL_Y - 0.45 - k * 0.14, ROOM_Z_BACK - 0.4)
		pipe.material_override = steel
		pipe.layers = LAYER_BUNKER
		add_child(pipe)


func _build_window() -> void:
	var fz := GLASS_Z
	var glass_shader: Shader = preload("res://shaders/glass.gdshader")
	var fr := .072
	var xs: Array = [-WIN_X] + MULLIONS + [WIN_X]
	# panes
	for i in xs.size() - 1:
		var x0: float = xs[i]
		var x1: float = xs[i + 1]
		var pw := x1 - x0 - .060
		var ph := WIN_Y1 - WIN_Y0 - fr * 2.0
		var mi := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(pw, ph)
		qm.subdivide_width = 16
		qm.subdivide_depth = 8
		mi.mesh = qm
		mi.position = Vector3((x0 + x1) * 0.5, (WIN_Y0 + WIN_Y1) * 0.5, fz)
		var mat := ShaderMaterial.new()
		mat.shader = glass_shader
		mat.set_shader_parameter("residue", preload("res://assets/observatory/residue.jpg"))
		mat.set_shader_parameter("pane_size", Vector2(pw, ph))
		mat.set_shader_parameter("seed", float(i) * 13.7)
		mat.set_shader_parameter("impact", Vector4(_rng.randf_range(0.2, 0.8), _rng.randf_range(0.3, 0.8), _rng.randf_range(0.1, 0.9), _rng.randf_range(0.2, 0.7)))
		mi.material_override = mat
		mi.layers = LAYER_BUNKER
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = not Args.has("noglass")
		add_child(mi)
		glass_mats.append(mat)
	# window sill (sloped concrete ledge)
	_box(Vector3(WIN_X * 2.0, 0.08, 0.6), Vector3(0, WIN_Y0 - 0.04, ROOM_Z_FRONT - 0.1), concrete)


func station_pose(t: float, tg: float, ts: float, p: float) -> void:
	station.sample(t,tg,ts,p)
	dust.sample(tg,ts,p,_power)
	var u := maxf(ts,0.)
	var k := clampf(pow(maxf(.0,p)/1.8, .41), 0., 1.)
	var flex := k*.018*exp(-u*16.)*sin(u*81.)
	swinging_light.rotation.x = k*.45*sin(u*3.59)*exp(-u*.265)
	swinging_light.rotation.z = k*.31*sin(u*3.45)*exp(-u*.224)
	var shade := swinging_light.transform * Vector3(0.,-1.47,0.)
	for m in glass_mats:
		m.set_shader_parameter("flex", flex)
		m.set_shader_parameter("shade", shade)
	# Reset on an arbitrary backwards seek as well as a fresh launch.
	if ts < 0.0 and (crack != 0.0 or shattered):
		crack = 0.0
		shattered = false
		for m in glass_mats:
			m.set_shader_parameter("crack", 0.0)
			m.set_shader_parameter("shatter", 0.0)


func _build_lights() -> void:
	_bounce.position = Vector3(-.69,.75,.22)
	_bounce.light_cull_mask = LAYER_BUNKER
	_bounce.light_color = Color(.67,.795,1.)
	_bounce.omni_range = 9.
	_bounce.omni_attenuation = .0
	_bounce.light_specular = .145
	add_child(_bounce)
	swinging_light = Node3D.new()
	swinging_light.position = Vector3(0,CEIL_Y-.25,-.66)
	add_child(swinging_light)
	for i in 3:
		var x := -4.4 + i * 4.4
		var l := OmniLight3D.new()
		var holder := swinging_light if i == 1 else self
		var point := Vector3(0,-1.47,0) if i == 1 else Vector3(x, 2.02, -.48)
		l.position = point-Vector3.UP*.13
		l.light_color = Color(1.0, 0.84, 0.685)
		l.light_energy = 1.3
		l.light_specular = .31
		l.omni_range = 11.0
		l.shadow_enabled = i == 1
		l.light_cull_mask = LAYER_BUNKER
		holder.add_child(l)
		lamps.append(l)
		var m := _box(Vector3(1.2, .039, .135), point, lamp_mat, holder)
		_box(Vector3(1.28, .091, .22), point+Vector3.UP*.066, steel, holder)
		for side in [-.48,.48]:
			_box(Vector3(.009,1.49,.008), point+Vector3(side,.856,0.), steel, holder)
		lamp_meshes.append(m)
	emergency = OmniLight3D.new()
	emergency.position = Vector3(1.38,1.1,ROOM_Z_BACK-.69)
	emergency.light_color = Color(1.0, 0.1, 0.05)
	emergency.light_energy = 0.0
	emergency.omni_range = 14.0
	emergency.light_cull_mask = LAYER_BUNKER
	add_child(emergency)
	_box(Vector3(0.25, 0.15, 0.15), Vector3(1.38, 1.18, ROOM_Z_BACK - 0.2), emergency_mat)


func _build_dust() -> void:
	dust.name = "Grains"
	dust.setup(CEIL_Y,LAYER_BUNKER)
	add_child(dust)


func _build_flash_light() -> void:
	# Directional light representing the explosion as seen from the bunker (only affects the
	# bunker layer so the window frame throws crisp moving shadows into the room).
	flash_light = DirectionalLight3D.new()
	flash_light.name = "FlashLight"
	flash_light.light_cull_mask = LAYER_BUNKER
	flash_light.shadow_caster_mask = LAYER_BUNKER
	flash_light.shadow_enabled = true
	flash_light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	flash_light.directional_shadow_max_distance = 30.0
	flash_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	flash_light.light_energy = 0.0
	flash_light.visible = false
	add_child(flash_light)
	bounce_light = OmniLight3D.new()
	bounce_light.name = "FlashBounce"
	bounce_light.light_cull_mask = LAYER_BUNKER
	bounce_light.position = Vector3(0.0, (CEIL_Y + FLOOR_Y) * 0.5, (ROOM_Z_BACK + ROOM_Z_FRONT) * 0.5 - 0.6)
	bounce_light.omni_range = 16.0
	bounce_light.omni_attenuation = 0.0
	bounce_light.shadow_enabled = false
	bounce_light.light_specular = 0.0
	bounce_light.light_energy = 0.0
	bounce_light.visible = false
	add_child(bounce_light)


## Fraction of the window's flash that lights the room diffusely after bouncing: window area
## (12.8 x 1.67 m) x concrete albedo 0.45 / room surface (~360 m2) / (1 - 0.45) for repeated bounces.
const BOUNCE_K := 0.05


## Called every frame by the explosion manager.
## dir_to_blast: unit vector from the observer to the fireball; energy: the fireball's irradiance at
## the bunker in light-energy units (noon sun = 3.2), no cap: the exposure handles the rest.
func set_flash(dir_to_blast: Vector3, energy: float, color: Color) -> void:
	if energy <= 0.0001:
		flash_light.visible = false
		bounce_light.visible = false
		return
	flash_light.visible = true
	var up := Vector3.UP if absf(dir_to_blast.y) < 0.98 else Vector3.FORWARD
	var xf := Transform3D(Basis.looking_at(-dir_to_blast, up), Vector3.ZERO)
	if flash_light.is_inside_tree():
		flash_light.global_transform = xf
	else:
		flash_light.transform = xf
	flash_light.light_energy = energy
	flash_light.light_color = color
	# only light that comes in through the window bounces (the fireball in front of the window)
	var facing := clampf(-dir_to_blast.z, 0.0, 1.0)
	bounce_light.visible = energy * facing > 0.0001
	bounce_light.light_energy = energy * BOUNCE_K * facing
	bounce_light.light_color = color


## Shock response. pressure_psi: peak overpressure at the bunker (window rating 10 psi).
func apply_shock(pressure_psi: float) -> void:
	if pressure_psi >= 10.0:
		crack = clampf(0.35 + (pressure_psi - 10.0) / 15.0, 0.0, 1.0)
	elif pressure_psi >= 4.0:
		crack = maxf(crack, (pressure_psi - 4.0) / 6.0 * 0.25)
	for m in glass_mats:
		m.set_shader_parameter("crack", crack)
	if pressure_psi >= 25.0:
		shattered = true
		for m in glass_mats:
			m.set_shader_parameter("shatter", 1.0)
	dust.amount_ratio = clampf(pressure_psi / 3.0, 0.0, 1.0)


## Use age for every cue. A seek can begin in the dark or in the middle
## of the recovery. Damaged fittings cannot relight above their surviving level.
const RoomCues := preload("res://scripts/core/room_cues.gd")


func update_lamps(ts: float, p: float, elapsed := -1.) -> void:
	if ts < 0.0:
		dust.amount_ratio = 0.
		if lights_health != 1.0 or _power != 1.0 or emergency.light_energy != 0.0:
			lights_health = 1.0
			_apply_lamps(1.0)
			emergency.light_energy = 0.0
			emergency_mat.emission_energy_multiplier = 0.0
		station.emergency_glow(0.)
		return
	var delay := elapsed-ts
	lights_health = clampf(1.0 - (p - 0.5) / 3.0, 0.0, 1.0)
	var level := lights_health * RoomCues.loading(ts,delay)
	# A damaged mounting has a single staggered loss and return. The old
	# 12 Hz random gate could flash several times inside one second.
	if p >= .3:
		var drop := smoothstep(.0,.056,ts) * (1. - smoothstep(.18,.46,ts))
		level *= 1. - drop*.72
	if not is_equal_approx(level,_power):
		_apply_lamps(level)
	dust.amount_ratio = maxf(clampf(p / 3.0, 0.0, 1.0) - 0.12 * ts, 0.0)
	var pulse := RoomCues.emergency(ts,delay)
	if lights_health < .6:
		pulse = maxf(pulse, .5+.5*sin(ts*6.))
	emergency.light_energy = 1.2 * pulse
	emergency_mat.emission_energy_multiplier = 4.0 * pulse
	station.emergency_glow(pulse)


var night_mode := false


## Amber task light at night. Red is reserved for a change in emergency power.
func set_night(on: bool, base_exposure := 1.0) -> void:
	night_mode = on
	_base = maxf(.2,base_exposure)
	_bounce.light_energy = (.295 if on else .31)/_base
	for l in lamps:
		l.light_color = Color(1.0, .74, .49) if on else Color(1.0, .91, .81)
	lamp_mat.emission = Color(1.0, 0.61, 0.34) if on else Color(1.0, 0.92, 0.78)
	_apply_lamps(lights_health)


func reset_state() -> void:
	station_pose(-1., -1., -1., 0.)
	crack = 0.0
	shattered = false
	lights_health = 1.0
	dust.amount_ratio = 0.0
	for m in glass_mats:
		m.set_shader_parameter("crack", 0.0)
		m.set_shader_parameter("shatter", 0.0)
	_apply_lamps(1.0)
	emergency.light_energy = 0.0
	emergency_mat.emission_energy_multiplier = 0.0
	station.emergency_glow(0.)


func _apply_lamps(level: float) -> void:
	var k := (.79 if night_mode else 1.)/_base
	for l in lamps:
		l.light_energy = .74 * level * k
	lamp_mat.emission_energy_multiplier = 4.0 * level * (0.25 if night_mode else 1.0)
	_power = level
	station.lights(level,night_mode,_base)
	for m in glass_mats:
		m.set_shader_parameter("power", level * (.46 if night_mode else 1.))

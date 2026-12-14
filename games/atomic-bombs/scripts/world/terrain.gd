class_name Terrain
extends Node3D
## Addon-free geometry clipmap. LEVELS nested N x N grids, level L has spacing BASE*2^L,
## snapped to 2*spacing around the active camera. Shader: res://shaders/terrain.gdshader.

const N := 128                 # quads per side per level (must be divisible by 4)
const BASE_SPACING := 1.0
const LEVELS := 14             # outer extent: 64 * 2^13 m = 524 km
const Ground := preload("res://scripts/world/observation_ground.gd")
const GROUND_TEXTURES := {
	"ground_stones": "dry_ground_rocks_diffuse_2k.jpg",
	"ground_gravel": "sandy_gravel_02_diffuse_2k.jpg",
	"ground_relief": "dry_ground_rocks_nor_gl_2k.png",
	"asphalt": "asphalt_04_diffuse_2k.jpg",
	"asphalt_relief": "asphalt_04_nor_gl_2k.png",
}

var _ground_maps := {}
var _ground_contact: ImageTexture
var _bulbs := PackedVector4Array()
var patch_tiles := PackedVector3Array()

var _levels: Array[MeshInstance3D] = []
var _materials: Array[ShaderMaterial] = []
var _patch_levels: Array[MeshInstance3D] = []
var _patch_mats: Array[ShaderMaterial] = []
const PATCH_LEVELS := 6
var _grid_mesh: ArrayMesh
var _shader: Shader
var _focus := Vector3.ZERO


func _ready() -> void:
	_shader = load("res://shaders/terrain.gdshader")
	if DisplayServer.get_name() != "headless":
		for slot: String in GROUND_TEXTURES:
			_ground_maps[slot] = load("res://assets/forecourt/" + GROUND_TEXTURES[slot])
	var mesh := _build_grid_mesh()
	_grid_mesh = mesh
	for l in LEVELS:
		var mi := MeshInstance3D.new()
		mi.name = "Level%d" % l
		mi.mesh = mesh
		var mat := _material()
		mi.material_override = mat
		mi.extra_cull_margin = 16384.0
		mi.custom_aabb = AABB(Vector3(-600000, -20000, -600000), Vector3(1200000, 40000, 1200000))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.layers = 1
		add_child(mi)
		_levels.append(mi)
		_materials.append(mat)
	update_focus(Vector3.ZERO, true)


func _material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = _shader
	mat.set_shader_parameter("half_n", float(N / 2))
	for slot: String in _ground_maps:
		mat.set_shader_parameter(slot,_ground_maps[slot])
	_bind_lot(mat)
	return mat


func _bind_lot(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("observation_road",_ground_contact != null)
	mat.set_shader_parameter("ground_contact",_ground_contact)
	if _ground_contact:
		mat.set_shader_parameter("roadside_lamps",_bulbs)


func dress_lot(stage: Dictionary) -> void:
	if DisplayServer.get_name()=="headless":
		return
	if stage.is_empty():
		_ground_contact = null
	else:
		var shade := Image.create_from_data(Ground.MAP_WIDTH, Ground.MAP_HEIGHT, false, Image.FORMAT_R8, stage.contacts)
		shade.generate_mipmaps()
		if _ground_contact:
			_ground_contact.update(shade)
		else:
			_ground_contact = ImageTexture.create_from_image(shade)
		_bulbs.resize(19)
		_bulbs.fill(Vector4(0.,0.,0.,-1.))
		if Args.get_int("rv2_fx",1)!=0:
			for pt: Vector4 in stage.lamps:
				var k := clampi(roundi(-pt.z/Ground.LAMP_STEP)-1,0,_bulbs.size()-1)
				_bulbs[k] = pt
	for mat: ShaderMaterial in _materials+_patch_mats:
		_bind_lot(mat)


func _build_grid_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	var h := N / 2
	verts.resize((N + 1) * (N + 1))
	var k := 0
	for z in range(-h, h + 1):
		for x in range(-h, h + 1):
			verts[k] = Vector3(x, 0, z)
			k += 1
	idx.resize(N * N * 6)
	k = 0
	for z in N:
		for x in N:
			var i0 := z * (N + 1) + x
			var i1 := i0 + 1
			var i2 := i0 + (N + 1)
			var i3 := i2 + 1
			idx[k] = i0; idx[k + 1] = i1; idx[k + 2] = i2
			idx[k + 3] = i1; idx[k + 4] = i3; idx[k + 5] = i2
			k += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	m.custom_aabb = AABB(Vector3(-600000, -20000, -600000), Vector3(1200000, 40000, 1200000))
	return m


func update_focus(cam_pos: Vector3, force := false) -> void:
	if not force and cam_pos.distance_squared_to(_focus) < 0.25:
		return
	_focus = cam_pos
	var prev_center := Vector2.ZERO
	var prev_half := 0.0
	for l in LEVELS:
		var s := BASE_SPACING * pow(2.0, l)
		var snap := 2.0 * s
		var c := Vector2(floorf(cam_pos.x / snap) * snap, floorf(cam_pos.z / snap) * snap)
		var mat := _materials[l]
		mat.set_shader_parameter("spacing", s)
		mat.set_shader_parameter("level_center", c)
		mat.set_shader_parameter("inner_half_extent", prev_half)
		mat.set_shader_parameter("inner_center", prev_center)
		prev_center = c
		prev_half = s * N * 0.5


## High-resolution terrain patch around ground zero so craters, domes and scorch marks are
## resolved in geometry even 100+ km away. half_extent: metres covered by the outer patch level.
func set_patch(center: Vector3, half_extent: float) -> void:
	clear_patch()
	var s0 := maxf(half_extent / (float(N) * 0.5 * pow(2.0, PATCH_LEVELS - 1)), 0.05)
	var prev_center := Vector2.ZERO
	var prev_half := 0.0
	for l in PATCH_LEVELS:
		var s := s0 * pow(2.0, l)
		var snap := 2.0 * s
		var c := Vector2(roundf(center.x / snap) * snap, roundf(center.z / snap) * snap)
		patch_tiles.append(Vector3(c.x,c.y,s))
		var mi := MeshInstance3D.new()
		mi.name = "Patch%d" % l
		mi.mesh = _grid_mesh
		var mat := _material()
		mat.set_shader_parameter("spacing", s)
		mat.set_shader_parameter("level_center", c)
		mat.set_shader_parameter("inner_half_extent", prev_half)
		mat.set_shader_parameter("inner_center", prev_center)
		mat.set_shader_parameter("is_patch", true)
		mi.material_override = mat
		mi.extra_cull_margin = 16384.0
		mi.custom_aabb = AABB(Vector3(-600000, -20000, -600000), Vector3(1200000, 40000, 1200000))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_patch_levels.append(mi)
		_patch_mats.append(mat)
		prev_center = c
		prev_half = s * N * 0.5
	RenderingServer.global_shader_parameter_set("g_patch", Vector4(prev_center.x, prev_center.y, prev_half, s0 * pow(2.0, PATCH_LEVELS - 1)))


func clear_patch() -> void:
	patch_tiles.clear()
	for mi in _patch_levels:
		mi.queue_free()
	_patch_levels.clear()
	_patch_mats.clear()
	RenderingServer.global_shader_parameter_set("g_patch", Vector4.ZERO)


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam:
		update_focus(cam.global_position)

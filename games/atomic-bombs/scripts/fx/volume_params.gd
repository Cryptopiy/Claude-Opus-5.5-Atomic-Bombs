class_name VolumeParams
extends RefCounted
## CPU side of the v2 volume parameter block (shaders/compute/vol_params.glh, std140).
## Every member is a vec4 (or a mat4 = 4 vec4 columns), so the byte layout is the member order
## below x 16 bytes. Explosion fills the explosion part every frame (a pure function of the
## explosion age: deterministic); VolumeFX fills the view part in the render callback.

const LAYOUT := [
	["inv_proj", 4], ["cam_basis", 4], ["prev_view_proj", 4], ["cam_local", 1], ["sizes", 1], ["frame_misc", 1],
	["origin", 1], ["box_min", 1], ["box_max", 1], ["lbox_min", 1], ["lbox_max", 1], ["lv_dims", 1],
	["sun_dir", 1], ["sun_light", 1], ["ambient", 1], ["fog", 1], ["fog_color", 1], ["fog_sun", 1],
	["fireball_local", 1], ["fireball_color", 1],
	["fb", 1], ["fb_look", 1], ["fb_shape", 1], ["fb_tint", 1], ["fb_misc", 1],
	["head", 1], ["head_shape", 1], ["head_col_a", 1], ["head_col_b", 1], ["head_heat", 1], ["head_detail", 1], ["vortex", 1],
	["stem", 1], ["stem_shape", 1], ["stem_col", 1], ["stem_misc", 1], ["stem_wake", 1], ["misc", 1],
	["dome_col", 1], ["dome_u", 1], ["skirt", 1], ["skirt_col", 1], ["rings", 4], ["ice", 1], ["ice2", 1],
	["ground_col", 1], ["wind", 1], ["dust", 1], ["dust_misc", 1], ["dust_col", 1], ["wilson", 1], ["wilson_misc", 1],
	["shock", 1], ["shock_misc", 1], ["shock_refl", 1], ["shock_rim", 1], ["haze", 1], ["debug", 1],
	["roil", 1], ["plume", 1],
	["weather", 1], ["flash_irr", 1], ["flash_dir", 1],
]

static var _offsets := {}
static var _size := 0

var data := PackedFloat32Array()
## explosion-side values that the view pass needs too (box for culling etc.)
var visible := false


static func _init_layout() -> void:
	if _size > 0:
		return
	var o := 0
	for e in LAYOUT:
		_offsets[e[0]] = o
		o += int(e[1]) * 4
	_size = o


func _init() -> void:
	_init_layout()
	data.resize(_size)
	data.fill(0.0)
	set_v4("fb_shape", Vector4(1, 0, 6, 0))
	set_v4("head", Vector4(0, -1e6, 0, 0))
	set_v4("stem_wake", Vector4(1e9, 0, 0, 1))
	set_v4("fb_misc", Vector4(-1e9, 0, 0, 0))
	set_v4("dome_col", Vector4(-1, -1, -1, 0))


static func size_bytes() -> int:
	_init_layout()
	return _size * 4


func set_v4(key: String, v: Vector4) -> void:
	var o: int = _offsets[key]
	data[o] = v.x
	data[o + 1] = v.y
	data[o + 2] = v.z
	data[o + 3] = v.w


func set_v3(key: String, v: Vector3, w: float = 0.0) -> void:
	set_v4(key, Vector4(v.x, v.y, v.z, w))


func set_x(key: String, comp: int, value: float) -> void:
	data[int(_offsets[key]) + comp] = value


func get_v4(key: String) -> Vector4:
	var o: int = _offsets[key]
	return Vector4(data[o], data[o + 1], data[o + 2], data[o + 3])


func set_rings(rings: Array) -> void:
	var o: int = _offsets["rings"]
	for i in 4:
		var r: Vector4 = rings[i] if i < rings.size() else Vector4.ZERO
		data[o + i * 4] = r.x
		data[o + i * 4 + 1] = r.y
		data[o + i * 4 + 2] = r.z
		data[o + i * 4 + 3] = r.w


func get_rings() -> Array[Vector4]:
	var out: Array[Vector4] = []
	var o: int = _offsets["rings"]
	for i in 4:
		out.append(Vector4(data[o + i * 4], data[o + i * 4 + 1], data[o + i * 4 + 2], data[o + i * 4 + 3]))
	return out


## std140 mat4: 4 columns of vec4.
static func write_mat(arr: PackedFloat32Array, key: String, m: Projection) -> void:
	var o: int = _offsets[key]
	var cols := [m.x, m.y, m.z, m.w]
	for c in 4:
		var v: Vector4 = cols[c]
		arr[o + c * 4] = v.x
		arr[o + c * 4 + 1] = v.y
		arr[o + c * 4 + 2] = v.z
		arr[o + c * 4 + 3] = v.w


static func write_v4(arr: PackedFloat32Array, key: String, v: Vector4) -> void:
	var o: int = _offsets[key]
	arr[o] = v.x
	arr[o + 1] = v.y
	arr[o + 2] = v.z
	arr[o + 3] = v.w


static func read_v4(arr: PackedFloat32Array, key: String) -> Vector4:
	var o: int = _offsets[key]
	return Vector4(arr[o], arr[o + 1], arr[o + 2], arr[o + 3])

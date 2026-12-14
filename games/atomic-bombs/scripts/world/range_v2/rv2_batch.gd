extends RefCounted
## A batch has one variant, three LODs and an optional near glass pass.
## Cameras share the same world, so the closest relevant view wins. Only props
## whose membership changed are uploaded when a camera walks or zooms.

const REF_WIDTH := 2560.0
const HIDDEN := 3
const L0_PX := 150.0
const L1_PX := 20.0
const L2_PX := 1.5


class Lens:
	var origin := Vector3.ZERO
	var forward := Vector3.FORWARD
	var projection := REF_WIDTH / (2.0 * tan(deg_to_rad(35.0)))
	var cone := 1.0
	var background := false

	func _init(cam: Camera3D, root_width: float = REF_WIDTH) -> void:
		if cam == null:
			# Headless layout checks have no camera.
			background = true
			return
		origin = cam.global_position
		forward = -cam.global_basis.z
		var vs := cam.get_viewport().get_visible_rect().size
		var aspect := maxf(vs.x, 1.0) / maxf(vs.y, 1.0)
		var half := tan(deg_to_rad(clampf(cam.fov, 0.5, 170.0)) * 0.5)
		if cam.keep_aspect == Camera3D.KEEP_HEIGHT:
			half *= aspect
		# Preserve detail in the master view. Secondary viewports use a lower
		# reference width proportional to their share of the output.
		var scale := clampf(vs.x / maxf(root_width, 1.0), 0.38, 1.0)
		projection = REF_WIDTH * scale / (2.0 * half)
		cone = 1.08 * half * sqrt(1.0 + 1.0 / (aspect * aspect)) + 0.006

	func same_view(older: Lens) -> bool:
		return background == older.background and origin.distance_squared_to(older.origin) < 0.36 \
			and absf(projection / older.projection - 1.0) < 0.02 \
			and absf(cone / older.cone - 1.0) < 0.02 \
			and forward.distance_squared_to(older.forward) < minf(0.0016, 0.0025 * cone * cone)


var nodes: Array[MultiMeshInstance3D] = []
var counts := PackedInt32Array([0, 0, 0])
var assignment := PackedByteArray()
var _sources := PackedInt32Array()
var _slots := PackedInt32Array()
var _xf: Array[Transform3D]
var _custom: PackedColorArray
var _positions: PackedVector3Array
var _size: float
var _pad: Vector3
var _guard: float
var _n: int


func _init(b: Dictionary, variant: Dictionary, mats: Array, layers: int, shadow_lods: int) -> void:
	_n = b["n"]
	_size = float(variant["size"])
	_positions = b["positions"]
	_xf = b["xf"]
	_custom = b["data"]
	# All three LODs retain the same world-space padding. Keep shadows from
	# adjacent streets and allow animated debris to travel into shot.
	var wide := 320.0 + float(variant["radius"])
	_pad = Vector3(wide, 160.0 + float(variant["height"]), wide)
	_guard = clampf(_size * 15.0, 72.0, 320.0)
	if not (variant["veg"] as Dictionary).is_empty():
		_guard = clampf(_size * 6.0, 18.0, 95.0)
	assignment.resize(_n)
	assignment.fill(HIDDEN)
	_slots.resize(_n)
	_sources.resize(3 * _n)
	for lod in 3:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = (variant["meshes"] as Array)[lod]
		mm.instance_count = _n
		mm.visible_instance_count = 0
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "%s_L%d" % [variant["name"], lod]
		mmi.multimesh = mm
		mmi.material_override = mats[0 if mats.size() == 1 else lod]
		if lod == 0 and mats.size() > 3:
			mmi.material_overlay = mats[3]
		if lod >= shadow_lods:
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.layers = layers
		mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		mmi.visible = false
		nodes.append(mmi)


## Membership occupies a dense prefix. Removing a member copies just the last
## one into its place. The source index stays stable for cameras and sound.
func _put(lod: int, slot: int, source: int) -> void:
	_sources[lod * _n + slot] = source
	_slots[source] = slot
	var mm := nodes[lod].multimesh
	mm.set_instance_transform(slot, _xf[source])
	mm.set_instance_custom_data(slot, _custom[source])


func refresh(lenses: Array, forced: int) -> void:
	var levels := PackedByteArray()
	levels.resize(_n)
	levels.fill(HIDDEN)
	for lens: Lens in lenses:
		var cp := lens.origin
		var forward := lens.forward
		var cone := lens.cone
		var guard := _guard
		var scale := _size * lens.projection
		var d0 := scale * scale / (L0_PX * L0_PX)
		var d1 := scale * scale / (L1_PX * L1_PX)
		var d2 := scale * scale / (L2_PX * L2_PX)
		var no_cull := lens.background
		for i in _n:
			var rel := _positions[i] - cp
			var d := rel.length_squared()
			if d > d2 and forced < 0:
				continue
			if not no_cull:
				var depth := rel.dot(forward)
				if depth < -guard:
					continue
				var radius := maxf(depth, 0.0) * cone + guard
				if d - depth * depth > radius * radius:
					continue
			var wanted := forced if forced >= 0 else (0 if d <= d0 else (1 if d <= d1 else 2))
			if wanted < levels[i]:
				levels[i] = wanted
	if levels == assignment:
		return
	var dirty := 0
	for i in _n:
		var old := assignment[i]
		var level := levels[i]
		if level == old:
			continue
		if old < HIDDEN:
			var slot := _slots[i]
			var last := counts[old] - 1
			if slot != last:
				_put(old, slot, _sources[old * _n + last])
			counts[old] = last
			dirty |= 1 << old
		if level < HIDDEN:
			_put(level, counts[level], i)
			counts[level] += 1
			dirty |= 1 << level
	assignment = levels
	for lod in 3:
		if not dirty & (1 << lod):
			continue
		var mmi := nodes[lod]
		var n := counts[lod]
		if n > 0:
			var lo := _positions[_sources[lod * _n]]
			var hi := lo
			for j in range(1, n):
				var pos := _positions[_sources[lod * _n + j]]
				lo = lo.min(pos)
				hi = hi.max(pos)
			var bounds := AABB(lo - _pad, hi - lo + _pad * 2.0)
			mmi.multimesh.custom_aabb = bounds
			mmi.custom_aabb = bounds
		mmi.multimesh.visible_instance_count = n
		mmi.visible = n > 0

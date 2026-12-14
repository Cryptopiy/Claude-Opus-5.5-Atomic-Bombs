extends RefCounted
## Shared mesh for the smaller material underneath a structure's falling
## components. Model coordinates run from -1 to 1 across the foundation and
## from 0 to 1 through the height of the tangled framing. The shader scales
## and mirrors this mesh to fit each property.

const SIDES := 19
const RINGS := [0.18, 0.39, 0.56, 0.74, 0.88, 0.96, 1.055]
const SEED := 347192

var _rng := RandomNumberGenerator.new()
var _points := PackedVector3Array()
var _normals := PackedVector3Array()
var _grain := PackedVector2Array()
var _face := PackedVector2Array()
var _colours := PackedColorArray()


func mesh() -> ArrayMesh:
	_rng.seed = SEED
	_core()
	_fallout()
	_chips()
	_lining()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _points
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_TEX_UV] = _grain
	arrays[Mesh.ARRAY_TEX_UV2] = _face
	arrays[Mesh.ARRAY_COLOR] = _colours
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return result


func _vertex(pos: Vector3, n: Vector3, uv: Vector2, part: Vector2) -> void:
	_points.append(pos)
	_normals.append(n)
	_grain.append(uv)
	_face.append(part)
	_colours.append(Color.WHITE)


func _core_face(a: Vector3, b: Vector3, c: Vector3) -> void:
	var n := (c - a).cross(b - a).normalized()
	if n.y < 0.0:
		var temp := b
		b = c
		c = temp
		n = -n
	var part := Vector2(0, _rng.randf())
	_vertex(a, n, Vector2(a.x, a.z), part)
	_vertex(b, n, Vector2(b.x, b.z), part)
	_vertex(c, n, Vector2(c.x, c.z), part)


## Concentric irregular courses. A rounded rectangle in plan follows the
## motion shader's resting envelope. The outer skirt sinks below the lot.
func _core() -> void:
	var prev := PackedVector3Array()
	for k in RINGS.size():
		var ring := PackedVector3Array()
		var radius := float(RINGS[k])
		for i in SIDES:
			var angle := (float(i) + _rng.randf_range(-0.15, 0.15)) * TAU / SIDES
			var unit := Vector2(cos(angle), sin(angle))
			var curved := unit / sqrt((unit * unit).length())
			var r := radius + _rng.randf_range(-0.024, 0.024)
			var y := sqrt(maxf(1.0 - r * r, 0.0)) * _rng.randf_range(0.82, 0.99)
			if k == RINGS.size() - 1:
				y = -0.116
			ring.append(Vector3(curved.x * r, y, curved.y * r))
		for i in SIDES:
			var j := (i + 1) % SIDES
			if k == 0:
				_core_face(Vector3(0, 0.984, 0), ring[i], ring[j])
			else:
				_core_face(prev[i], ring[i], ring[j])
				_core_face(prev[i], ring[j], prev[j])
		prev = ring


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, tag: Vector2) -> void:
	var n := (d - a).cross(b - a).normalized()
	_vertex(a, n, Vector2.ZERO, tag)
	_vertex(b, n, Vector2.RIGHT, tag)
	_vertex(c, n, Vector2.ONE, tag)
	_vertex(a, n, Vector2.ZERO, tag)
	_vertex(c, n, Vector2.ONE, tag)
	_vertex(d, n, Vector2.DOWN, tag)


## Thin split boards and heavier splintered blocks. The exposed end of
## each solid is cut obliquely. The back end is embedded in the heap.
func _fallout() -> void:
	for i in 84:
		var az := float(i) * 2.39996323
		var radial := Vector2(cos(az), sin(az))
		radial /= sqrt((radial * radial).length())
		var r := _rng.randf_range(0.26, 1.07)
		var loc := Vector3(radial.x * r, sqrt(maxf(1.0 - r * r, 0.0)), radial.y * r)
		loc.y *= _rng.randf_range(0.81, 0.995)
		loc.y -= _rng.randf_range(0.012, 0.064)
		var stick := i % 4 != 0
		var half := _rng.randf_range(0.09, 0.26) if stick else _rng.randf_range(0.026, 0.099)
		var thick := _rng.randf_range(0.018, 0.043) if stick else _rng.randf_range(0.04, 0.079)
		var width := _rng.randf_range(0.010, 0.027) if stick else _rng.randf_range(0.025, 0.063)
		var yaw := az + _rng.randf_range(-0.86, 0.86)
		var long := Vector3(cos(yaw), 0.0, sin(yaw))
		var side := long.cross(Vector3.UP)
		var grade := clampf(0.5 * r / maxf(loc.y, 0.13), 0.0, 1.45)
		var dip := _rng.randf_range(-0.053, 0.055) - half * grade
		var x := long * half + Vector3.UP * dip
		var z := side * width + Vector3.UP * _rng.randf_range(-0.017, 0.017)
		var y := Vector3.UP * thick
		# The support penetrates the shell where two courses meet.
		var a := loc - x - z
		var b := loc + x - z
		var c := loc + x + z - x * _rng.randf_range(0.01, 0.27)
		var d := loc - x + z + x * 0.086
		var tag := Vector2(1.0 if stick else 2.0, _rng.randf())
		_quad(a + y, b + y, c + y, d + y, tag)
		_quad(d - y, c - y, b - y, a - y, tag)
		_quad(a - y, b - y, b + y, a + y, tag)
		_quad(c - y, d - y, d + y, c + y, tag)
		tag.x = 3.0
		_quad(d - y, a - y, a + y, d + y, tag)
		_quad(b - y, c - y, c + y, b + y, tag)


## Lightweight torn wallpaper and tar paper. Two triangles, one folding
## seam. These share the rubble instance and never allocate scene nodes.
func _lining() -> void:
	for k in 23:
		var long := _rng.randf_range(.074,.236)
		var wide := _rng.randf_range(.038,.117)
		var a := Vector3(-long,0.,-wide)
		var b := Vector3(long,0.,-wide*.57)
		var c := Vector3(long*_rng.randf_range(.18,.8),.032,wide)
		var d := Vector3(-.72*long,0.,wide*.61)
		var tag := Vector2(5.,float(k+1)/24.)
		_chip_face(a,c,b,tag)
		_chip_face(a,d,c,tag)


func _chip_face(a: Vector3, b: Vector3, c: Vector3, tag: Vector2) -> void:
	var n := (c - a).cross(b - a).normalized()
	_vertex(a, n, Vector2.ZERO, tag)
	_vertex(b, n, Vector2.RIGHT, tag)
	_vertex(c, n, Vector2(0.31, 1.0), tag)


## Ragged laths, slates and chips of plaster. Each four-sided solid has
## its own origin. The vertex stage handles the full path and resting pose
## using the same seed for all four faces, even while time runs backwards.
func _chips() -> void:
	for k in 56:
		var slate := k % 4 == 0
		var long := _rng.randf_range(0.052, 0.193) if slate else _rng.randf_range(0.08, 0.32)
		var wide := _rng.randf_range(0.063, 0.131) if slate else _rng.randf_range(0.014, 0.049)
		var a := Vector3(-long, 0, -wide)
		var b := Vector3(long, 0, -wide * 0.26)
		var c := Vector3(long * _rng.randf_range(-0.84, 0.57), 0, wide)
		var d := Vector3(0, _rng.randf_range(0.014, 0.057), 0)
		var tag := Vector2(4.0, float(k + 1) / 57.0)
		_chip_face(a, c, b, tag)
		_chip_face(a, b, d, tag)
		_chip_face(b, c, d, tag)
		_chip_face(c, a, d, tag)

extends RefCounted
## Streets use a common survey grid. Positive local X follows the road, positive Y
## goes to the first row of houses. No house, fence or driveway points at the
## centre of a circle. Road connections, yards, lamps and wire spans all share
## this frame. The script runs only in the placement worker.

const HOMES := ["frame_house", "ranch_house", "brick_house", "precast_house", "block_house"]
const CARS := ["car_us", "car_us", "car_us", "truck_ford_f100"]
const GARDEN := ["dry_grass", "dry_grass", "sagebrush", "stone_scatter", "desert_brush"]
const EDGE := ["juniper", "joshua_tree", "sagebrush", "rock_cluster"]
const LOT := 26.0
const FRONT := 22.0

var _s: Dictionary
var _place: Callable
var _rng: RandomNumberGenerator
var _origin: Vector2
var _across: Vector2
var _along: Vector2
var _rich := false
var _compact := false
var _paved := false
var _density := 1.0
var _specs := {}


func _point(x: float, y: float) -> Vector2:
	return _origin + _along * x + _across * y


## All normal placement tests still apply, including the terrain and the open view
## from the bunker. The geometry of a lot decides internal spacing.
func _prop(family: String, x: float, y: float, angle: float = 0.0, variant: String = "",
		featured: bool = false) -> bool:
	var key := family + variant
	if not _specs.has(key):
		var def := {"family": family, "check": false, "occupy": false, "face": "along",
			"flat": family == "street", "yaw_jitter": 0.0}
		if variant != "":
			def["variants"] = [variant]
		_specs[key] = def
	var spec: Dictionary = _specs[key]
	spec["yaw"] = angle
	spec["porch"] = featured
	var count: int = _s["n"]
	_place.call(_s, spec, _point(x, y), _along, _across, false, false)
	return count < int(_s["n"])


func _pick(options: Array) -> String:
	return String(options[_rng.randi() % options.size()])


func _clump(x: float, y: float, spread: float, amount: int, tree: String = "") -> void:
	if tree != "":
		_prop(tree, x, y, _rng.randf_range(-180.0, 180.0))
	for j in roundi(amount * _density):
		var d := Vector2.from_angle(_rng.randf() * TAU) * sqrt(_rng.randf()) * spread
		var fam := _pick(GARDEN)
		_prop(fam, x + d.x, y + d.y, _rng.randf_range(-180.0, 180.0),
			_pick(["v1", "v3", "v3"]) if fam == "dry_grass" else "")


func _yard(x: float, side: float, featured: bool, home: String, skin: String) -> void:
	var yaw := 0.0 if side > 0 else 180.0
	var y := (FRONT if featured else FRONT + _rng.randf_range(-1.3, 2.5)) * side
	var paint := "v2" if featured else skin
	if not _prop(home, x, y, yaw, paint, featured):
		return
	var drive := 9.7 * side
	_prop("street", x + drive, 10.1 * side, 90.0, "v2")
	_prop("street", x + drive, 21.1 * side, 90.0, "v2")
	if featured or _rng.randf() < 0.76:
		var heading := yaw + (180.0 if _rng.randf() < 0.4 else 0.0)
		_prop("car_us" if featured else _pick(CARS), x + drive, side * (15.3 + _rng.randf() * 2.4),
			heading + _rng.randf_range(-4.0, 4.0), "v1" if featured else "")
	if featured or _rng.randf() > 0.32:
		_prop("picket_fence", x - 6.05 * side, 11.6 * side, yaw, "v0" if featured else "")
		if featured or _rng.randf() > 0.56:
			_prop("picket_fence", x - 11.0 * side, 16.65 * side, yaw + 90.0, "v1")
	if featured or _rng.randf() > 0.16:
		_prop("mailbox", x - 1.55 * side, 7.6 * side, yaw + _rng.randf_range(-7.0, 5.0))
	if not featured and _rng.randf() < 0.16:
		_prop("mannequin", x + 3.2 * side, 14.6 * side, yaw + _rng.randf_range(-65.0, 65.0))
	var many := _rich and absf(x) < 33.0
	_clump(x - 8.4 * side, y + 0.8 * side, 2.0, 7 if many else 2, "juniper" if featured else _pick(EDGE))
	_clump(x + 5.7 * side, y - 5.6 * side, 1.5, 6 if many else 2, "sagebrush")
	if many:
		_clump(x - 6.8 * side, 10.6 * side, 1.3, 6)
		_clump(x - 2.7 * side, 11.9 * side, 1.5, 5)
		_clump(x + 6.1 * side, 10.9 * side, 1.6, 8)
		_clump(x - 3.5 * side, y - 5.0 * side, 1.2, 6)
		_clump(x - 10.4 * side, y + 9.1 * side, 3.5, 8, "joshua_tree")
		_clump(x + 10.6 * side, 7.1 * side, 1.2, 3)
	if featured:
		# Extra props must not reshuffle any of the established lots.
		var saved := _rng.state
		_prop("street", -0.22, 11.06, 90.0, "v4")
		_prop("bicycle", x - 2.45, 11.15, 0.0, "v0")
		_rng.state = saved
		_clump(x + 8.6, y + 5.5, 1.5, 5, "juniper")
		_clump(x - 6.9, y - 7.3, 1.7, 6, "desert_brush")


## Avoid cloning an adjacent house. The row on the opposite side has staggered lots.
func _lots(side: float) -> void:
	var prev := ""
	for i in range(-3, 4 if side > 0.0 else 3):
		var x := (i + (0.5 if side < 0.0 else 0.0)) * LOT
		var featured := _rich and i == 0 and side > 0.0
		if side < 0.0 and _compact and absf(x) < 35.0:
			continue
		if not featured and absf(x) > 25.0 and _rng.randf() < 0.18:
			_clump(x, side * FRONT, 7.5, 12, "joshua_tree")
			continue
		var home := "frame_house" if featured else _pick(HOMES)
		if home == prev and not featured:
			home = HOMES[(HOMES.find(home) + 1) % HOMES.size()]
		if _rich and side > 0.0 and absi(i) == 1:
			home = "ranch_house" if i > 0 else "brick_house"
		prev = home
		_yard(x, side, featured, home, _pick(["v0", "v1", "v2", "v3"]))


func _roads() -> void:
	# A turn off the main road, with both surfaces meeting at the edge of the pavement.
	for j in range(-3, 4):
		var skin := "v0" if _paved else "v1"
		_prop("street", j * 30.0, 0.0, 0.0, "v5" if _rich and j == -3 else skin)
		if _paved and j > -3:
			# One segment between driveway cuts. Opposite lots are staggered.
			_prop("street", (j - 0.5) * LOT + 3.3, -5.56, 180.0, "v7")
			_prop("street", j * LOT - 3.3, 5.56, 0.0, "v7")
	if _rich:
		for i in range(3):
			_prop("street", -95.0, 18.6 + i * 30.0, 90.0, "v1")
		_prop("road_sign", -90.4, 6.3, -6.0, "v0")
		_prop("road_sign", 80.4, -5.8, -90.0, "v1")
	for i in range(-3, 4):
		var side := 1.0 if (i & 1) == 0 else -1.0
		_prop("street_lamp", 13.0 + 26.0 * i, side * (5.1 if _paved else 4.1), -90.0 * side, "v0" if _paved else "v2")
	for k in range(6):
		_prop("utility_pole", -100.0 + 40.0 * k, 36.0, 0.0, "v6" if k == 5 else ("v1" if _paved else "v0"))


func build(s: Dictionary, place: Callable, origin: Vector2, axis: Vector2, rich: bool, compact: bool,
		paved: bool) -> void:
	_s = s
	_place = place
	_rng = s["rng"]
	_origin = origin
	_across = axis
	_along = Vector2(-axis.y, axis.x)
	_rich = rich
	_compact = compact
	_paved = paved
	_density = clampf(float(s["density"]), 0.5, 1.25)
	_roads()
	_lots(1.0)
	_lots(-1.0)
	if _rich:
		_prop("flagpole", 45.0, 10.5, -12.0, "v0")
		_prop("shelter", 63.0, 44.0, 0.0)
		_prop("gas_station", -73.0, 73.0, -90.0, "v0")
		_prop("street", -86.2, 70.0, 0.0, "v2")
		_prop("street", -86.2, 76.0, 0.0, "v2")
		var saved := _rng.state
		_prop("street", -80.0, 73.0, 0.0, "v6")
		_rng.state = saved
		_prop("utility_building", -66.0, 50.0, -90.0)
		_prop("truck_utility_us", -85.0, 55.0, 85.0)
		_prop("truck_fire_us", -82.0, 47.0, 94.0)
		for j in range(14):
			var side := 1.0 if j % 2 == 0 else -1.0
			_clump(_rng.randf_range(-95.0, 92.0), side * _rng.randf_range(31.0, 43.0), 3.0, 4, _pick(EDGE))
	for j in range(9 if _rich else 3):
		_clump(_rng.randf_range(-87.0, 87.0), _rng.randf_range(37.0, 50.0), 4.5, 5)

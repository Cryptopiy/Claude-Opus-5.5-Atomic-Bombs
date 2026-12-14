extends RefCounted
## Fixed continuation of the observation road. Position is a survey station
## measured along world -Z, independent of the selected azimuth. Mesh lengths
## include the sideways component. The first span meets the foreground cable
## at station 968, 8.70 m above ground.

const JOIN := 940.0
const END := 6220.0
const SLOPE := 0.095
const LENGTH := 30.0
const STEP := LENGTH / sqrt(1.0 + SLOPE * SLOPE)
const LAMP_STEP := 48.0
const POLE_STEP := 54.0


static func _point(station: float, across: float = 0.0) -> Vector2:
	return Vector2(-16.0 - SLOPE * station + across, -station)


## First intersection with the bank along the line of survey, allowing for
## the verge and the wires. Do not resume a broken line on the opposite bank.
static func shore_stop(gz: Vector2, shore: float) -> float:
	if shore <= 0.0:
		return INF
	var origin := _point(0.0) - gz
	var axis := Vector2(-SLOPE, -1.0)
	var width := shore + 12.0
	var c := origin.length_squared() - width * width
	if c <= 0.0:
		return 0.0
	var b := origin.dot(axis)
	var discriminant := b * b - axis.length_squared() * c
	if b >= 0.0 or discriminant < 0.0:
		return INF
	return maxf((-b - sqrt(discriminant)) / axis.length_squared(), 0.0)


static func _clear(p: Vector2, s: Dictionary) -> bool:
	var gz: Vector2 = s["gz2"]
	if p.distance_to(gz) < 42.0 + float(s["p"]["r_min"]):
		return false
	for block: Array in s["districts"]:
		var delta := p - (block[0] as Vector2)
		var axis: Vector2 = block[1]
		if absf(delta.dot(axis)) < block[3] + 20.0 and absf(delta.cross(axis)) < block[2] + 20.0:
			return false
	return TerrainMath.normal_at(p.x, p.y, 4.0).y > 0.985


static func build(s: Dictionary, place: Callable) -> void:
	var axis := Vector2(-SLOPE, -1.0).normalized()
	var across := Vector2(-axis.y, axis.x)
	var gz: Vector2 = s["gz2"]
	var shore := shore_stop(gz, s["shore"])
	if shore < JOIN:
		s["road_end"] = shore
		return
	var limit := minf(shore, clampf(gz.length() * 0.76, 1180.0, END))
	var rng: RandomNumberGenerator = s["rng"]
	var saved := rng.state
	rng.seed = 19770831
	var props := func(family: String, skin: String, station: float, offset: float, angle: float) -> bool:
		var spec := {"family": family, "approach": true, "check": false, "occupy": false, "face": "along",
			"flat": family == "street", "yaw": angle, "yaw_jitter": 0.0}
		if skin != "":
			spec["variants"] = [skin]
		var n: int = s["n"]
		place.call(s, spec, _point(station, offset), axis, across, false, false)
		return n < int(s["n"])
	var edge := JOIN
	while edge + STEP <= limit:
		var mid := edge + STEP * 0.5
		if not _clear(_point(mid), s) or not props.call("street", "v0", mid, 0.0, 0.0):
			break
		edge += STEP
	s["road_end"] = edge
	# The nearest lamps and poles must line up with the end of the permanent set.
	var d := 960.0
	while d < edge:
		props.call("street_lamp", "v0", d, -5.1, -90.0)
		d += LAMP_STEP
	d = 968.0
	while d < edge:
		props.call("utility_pole", "v4" if d + POLE_STEP < edge else "v5", d, -8.2, 0.0)
		d += POLE_STEP
	# The staggered shoulders have gaps. Small groups of brush collect on
	# either side of the graded surface and each turnout has its own marker.
	for e: Array in [[1164.0, 1.0], [1664.0, -1.0], [2776.0, 1.0], [5178.0, 1.0]]:
		var station: float = e[0]
		var side: float = e[1]
		if station + 36.0 > edge:
			break
		props.call("road_sign", "v1", station - 28.0, side * 6.7, 0.0)
		props.call("street", "v2", station, side * 9.35, -90.0)
		props.call("street", "v6", station, side * 19.5, 0.0)
		props.call("truck_utility_us", "", station + 2.0, side * 19.5, 90.0 + rng.randf_range(-4.0, 4.0))
		props.call("instrument_station", "", station - 5.0, side * 23.8, 0.0)
	var verge := JOIN + 12.0
	while verge < minf(edge, 2300.0):
		var sign_x := -1.0 if rng.randf() > 0.53 else 1.0
		var shoulder := sign_x * rng.randf_range(12.0, 29.0)
		for i in rng.randi_range(2, 6):
			var fam: String = ["sagebrush", "stone_scatter", "dry_grass", "desert_brush"][rng.randi() % 4]
			props.call(fam, "", verge + rng.randf_range(-3.2, 4.5), shoulder + rng.randf_range(-2.0, 2.0),
				rng.randf_range(-180.0, 180.0))
		verge += rng.randf_range(14.0, 53.0)
	rng.state = saved

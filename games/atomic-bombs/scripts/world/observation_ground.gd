extends RefCounted
## The permanent set seen from the desk. The same ordinary objects are present
## in every take. Keep the editor's random street generator away from the set.
## This function runs on the layout worker. The two callbacks assign the usual
## animation and sound clocks, then add a transform to the normal LOD buckets.

const LOT_R := 285.
const LAMP_STEP := 48.
const POST_STEP := 54.
const Fx := preload("res://scripts/world/range_v2/rv2_fx.gd")
const MAP_WIDTH := 1024
const MAP_HEIGHT := 512
const PIXELS_PER_METER := 1.75
const SEED := 556729
const LAMP_OFFSET := 5.1
const WIRE_OFFSET := 8.2
const LANE := .095
const SIDE := 16.
const LANDMARKS := [
	# X, range distance, facing angle, model. The tank and three low gables
	# make it possible to read the growth of the cloud even with the HUD hidden.
	[123.,236.,  7., "water_tower_v0"],
	[ 47.,174.,-23., "ranch_house_v3"],
	[ 64.,157.,-31., "ranch_house_v0"],
	[129.,199., -4., "ranch_house_v1"],
	[ 53.,166.,  3., "mailbox_v3"],
	[ 55.,151., -6., "mailbox_v0"],
	[123.,191., 18., "mailbox_v1"],
	[ 38.,173., 46., "car_us_v2"],
	[ 73.,154.,-90., "truck_ford_f100_v1"],
	[108.,242., 14., "utility_building_v1"],
	[ 40.,183., 36., "juniper_v1"],
	[ 78.,162., 12., "joshua_tree_v0"],
	[ 95.,197., 27., "joshua_tree_v1"],
	[140.,195.,-62., "juniper_v3"],
	[ -9., 98.,  8., "joshua_tree_v3"],
	[-48.,112., -4., "juniper_v0"],
	[-68.,145.,-12., "joshua_tree_v0"],
	[-78.,149., 32., "joshua_tree_v3"],
	[-94.,190., 74., "ranch_house_v2"],
	[-82.,202.,-16., "utility_building_v2"],
	[-65., 91.,-65., "boulder_v2"],
	[-26., 37., 14., "sagebrush_v3"],
	[-19., 92.,-23., "road_sign_v1"],
	[-28.,189.,-23., "road_sign_v0"]
]
const DESERT := [
	"sagebrush_v3","sagebrush_v1","desert_brush_v0","desert_brush_v1",
	"desert_brush_v3","dry_grass_v0","dry_grass_v1","dry_grass_v3",
	"dry_grass_v3","dry_grass_v3","rock_cluster_v3","rock_cluster_v1",
	"stone_scatter_v3","stone_scatter_v0","stone_scatter_v2","stone_scatter_v1"
]

var _site: Dictionary
var _catalogue: Dictionary
var _clock: Callable
var _append: Callable
var _rng := RandomNumberGenerator.new()
var _lots: Array[Vector3] = []
var _bounds := PackedVector4Array()
var _poles := PackedVector4Array()
var _lamps := PackedVector4Array()


static func road_x(distance: float) -> float:
	return -SIDE-LANE*distance


func populate(site: Dictionary, read_clock: Callable, append: Callable) -> void:
	_site = site
	_rng.seed = SEED
	_clock = read_clock
	_append = append
	var variants: Array = site["variants"]
	for i in variants.size():
		_catalogue[variants[i]["name"]] = i
	var first := int(site["n"])
	for landmark: Array in LANDMARKS:
		var vi := int(_catalogue[landmark[3]])
		var radius := float(variants[vi]["radius"])
		var where := Vector2(landmark[0], -landmark[1])
		_lots.append(Vector3(where.x, where.y, radius))
		_place(vi, where, deg_to_rad(landmark[2]),_rng.randf())
	var v_lamp := int(_catalogue["street_lamp_v0"])
	for j in range(1,20):
		var d := LAMP_STEP*j
		_place(v_lamp,Vector2(road_x(d)-LAMP_OFFSET,-d), atan(LANE), _rng.randf())
	# One pole behind the left edge carries the wires into frame. End each
	# interrupted line with a terminal post so the free end cannot hang in air.
	var line := int(_catalogue["utility_pole_v4"])
	var last := int(_catalogue["utility_pole_v5"])
	var pole: Dictionary = variants[line]
	for j in 18:
		var d := -4.+POST_STEP*j
		var next := d+POST_STEP
		var end := Vector2(road_x(next)-WIRE_OFFSET,-next)
		var terminal := next >= float(site["road_end"]) or _blocks_view(end,pole)
		_place(last if terminal else line,Vector2(road_x(d)-WIRE_OFFSET,-d),PI*.5+atan(LANE),_rng.randf())
	# Fences follow two front yards. A gap at each driveway leaves the car a way out.
	for f in [[Vector2(43.,-165.), -23.], [Vector2(64.,-148.), -31.], [Vector2(132.,-191.),-4.]]:
		var v_fence := int(_catalogue["picket_fence_v0"])
		var len_x := (variants[v_fence]["aabb"] as AABB).size.x
		var yaw := deg_to_rad(float(f[1]))
		for i in range(-2,3):
			if i != -1:
				_place(v_fence, f[0]+Vector2(cos(yaw),-sin(yaw))*len_x*i, yaw, _rng.randf())
	# Patchy scrub. Sample depth roughly logarithmically so the first few metres
	# still read while the ground in the long lens remains a quiet middle value.
	for j in 470:
		if (j & 31) == 0 and site["cancel"] != null and site["cancel"].stopped():
			return
		var f := _rng.randf()
		var d := 9.+f*(38.+f*202.)
		var x := _rng.randf_range(-1.37,1.37)*d
		if j < 72:
			d = 16.+f*193.
			x = road_x(d)+(_rng.randf_range(5.4,11.8) if j%2==0 else _rng.randf_range(-13.,-5.3))
		var group := Vector2(x,-d)
		var count := _rng.randi_range(1,5)
		for _k in count:
			var spot := group+Vector2(_rng.randfn(0.,2.05),_rng.randfn(0.,1.4))
			var index := _rng.randi_range(0, DESERT.size()-1)
			var vi := int(_catalogue[DESERT[index]])
			var yaw := _rng.randf()*TAU
			var seed_v := _rng.randf()
			var radius := float(variants[vi]["radius"])
			if spot.length_squared() > LOT_R*LOT_R or spot.y > -6.:
				continue
			if absf(spot.x-road_x(-spot.y)) < 4.65+radius:
				continue
			var fits := true
			for r in _lots:
				if Vector2(spot.x-r.x,spot.y-r.y).length_squared() < (r.z+radius)*(r.z+radius):
					fits = false
					break
			if fits:
				_place(vi,spot,yaw,seed_v)
	var p: Dictionary = site["p"]
	p["observation"] = {"start":first, "count":int(site["n"])-first,
		"contacts":_bake_shade(), "lamps":_lamps, "poles":_poles}
	# A placement is a worker-local temporary. Do not retain references to the job.
	_site = {}
	_clock = Callable()
	_append = Callable()


func _blocks_view(spot: Vector2, info: Dictionary) -> bool:
	var target: Vector2 = _site["gz2"]
	var az := target.normalized()
	var in_front := spot.dot(az) > .0 and spot.dot(az)<target.length()
	return in_front and float(info["height"]) > 1.24 and absf(az.cross(spot)) < float(info["radius"])+2.6+spot.length()*.011


func _place(vi: int, spot: Vector2, yaw: float, key: float) -> void:
	var p: Dictionary = _site["p"]
	var info: Dictionary = _site["variants"][vi]
	var size := float(info["radius"])
	var high := float(info["height"])
	# Narrow stalks and low clumps are below the sightline. Skip tall foreground
	# silhouettes if the viewer explicitly points the take right through them.
	if _blocks_view(spot,info):
		return
	if int(_site["n"]) >= 60000:
		return
	var loc := Vector3(spot.x, TerrainMath.height(spot.x,spot.y), spot.y)
	var data: Color = _clock.call(p,info,loc,key)
	# Only a foot on dry land may cast a contact or switch a real bulb.
	if not _append.call(_site,vi,loc,yaw,.0,data,false):
		return
	# Contact radius and strength are artistic penumbrae, independent of the visible LOD.
	var ground_r := minf(6.6,maxf(.19,size*.75))
	var density := clampf(high*.64,.21,.76)
	if String(info["family"]) == "street_lamp":
		ground_r = .49
		var lens: Vector3 = loc+Basis(Vector3.UP,yaw)*(info["lights"][0] as Vector3)
		var off := data.r + (.05*Fx.rr(data.a-floorf(data.a),32.) if data.g<999. else .0)
		_lamps.append(Vector4(lens.x,lens.y,lens.z,off))
	elif String(info["family"]) == "utility_pole":
		ground_r = .76
		_poles.append(Vector4(loc.x,loc.y,loc.z,data.r))
	if high>.04:
		_bounds.append(Vector4(loc.x,loc.z,ground_r,density))


## A compact independent occlusion map costs a single filtered texture lookup
## for all the close props. Build the bytes with the rest of the placement job,
## including a footprint at least half a pixel wide for each clump of scrub.
func _bake_shade() -> PackedByteArray:
	var texels := PackedByteArray()
	texels.resize(MAP_WIDTH*MAP_HEIGHT)
	for spot in _bounds:
		var cx := spot.x*PIXELS_PER_METER + .5*MAP_WIDTH - .5
		var cy := -spot.y*PIXELS_PER_METER - .5
		var r := maxf(1.45,spot.z*PIXELS_PER_METER*1.52)
		var inv := 1./(r*r)
		for y in range(maxi(0,ceili(cy-r)),mini(MAP_HEIGHT,floori(cy+r)+1)):
			var dy2 := (y-cy)*(y-cy)
			for x in range(maxi(0,ceili(cx-r)),mini(MAP_WIDTH,floori(cx+r)+1)):
				var k := 1.-((x-cx)*(x-cx)+dy2)*inv
				if k > .0:
					var i := y*MAP_WIDTH+x
					texels[i] = maxi(texels[i],roundi(255.*spot.w*k*k))
	return texels

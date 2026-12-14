extends RefCounted
## Range v2 effects, sound events and lights, built on the layout worker (rv2_layout.gd calls
## build() after the placement) from the placed objects. Plain data in, plain data out; a pure
## function of the job, like the layout (same inputs -> identical buffers, events and lights).
##
## Writes into the job `p`:
##   p.fx_smoke   {n, buf, lo, hi}: alpha-blended effects (shaders/range_v2_fx.gdshader), one
##                vertical camera-facing strip per instance:
##                  K_THERMAL  facade / roof / crown smoke during the thermal pulse (per object, or per
##                             cell for small objects and vegetation), torn away by the front
##                  K_COLUMN   wind-carried smoke from a real fire pocket
##                  K_POPCORN  low sand skin where the ground "popcorns" (siliceous sand, G&D T 7.40)
##                  K_DUST     loose dust kicked up at failure and impact
##   p.fx_glow    {n, buf, lo, hi}: additive sprites (shaders/range_v2_glow.gdshader): street lamps,
##                beacons, lit-window glow of whole buildings for distant views, arcs on power lines,
##                airborne cinders
##   p.fx_flames  local fire volumes (shaders/range_v2_flame.gdshader)
##   p.fx_contacts soft ground occlusion and scorch marks (shaders/range_v2_contact.gdshader)
##   p.fx_remains opaque rubble under a collapsed frame (shaders/range_v2_remains.gdshader)
##   p.ev_t, p.ev_pos, p.ev_type, p.ev_size, p.ev_source  sound events sorted by t and placement, as
##                packed arrays (type = index into EV_TYPES). Keep the worker's event dictionaries as
##                a frozen audio snapshot and retire them in slices on reset as for the render batches.
##   p.lights     night lights [{pos, type, off, color}] (type lamp / beacon / windows)
##   p.fires      burning cells [{pos, t, size}] (the columns' sources)
## Buffer layout per instance (20 floats): transform 3x4 (identity basis, origin = world position),
## COLOR (4), INSTANCE_CUSTOM (4). Encodings in the two shaders' headers.

const Thermal := preload("res://scripts/world/range_v2/rv2_thermal.gd")

## Keep the animated supports and the ground silhouettes on one set of dimensions.
const HEAP_H := {
	"frame_house": 2.0, "ranch_house": 1.6, "brick_house": 2.2, "block_house": 1.5, "precast_house": 1.2,
	"motel": 1.4, "gas_station": 1.2, "utility_building": 1.2, "soviet_brick": 3.0, "factory": 2.5,
	"rc_frame": 2.5, "hangar": 1.0, "shelter": 0.8,
}
## Slide of soft-skinned vehicles (m per unit of dynamic pressure psi, capped at 3 m); they also dish in.
const SLIDE_K := {
	"car_us": 2.6, "car_gaz_m20": 2.6, "truck_ford_f100": 2.2, "truck_gaz51": 1.8, "truck_zis150": 1.7,
	"truck_utility_us": 1.8, "truck_fire_us": 1.4,
}

const K_THERMAL := 1
const K_COLUMN := 2
const K_POPCORN := 3
const K_DUST := 4
const G_LAMP := 1
const G_BEACON := 2
const G_WINDOWS := 3
const G_ARC := 4
const G_CINDER := 5
const MAX_GRASS_FIRES := 800

const C_HOUSE := 1
const C_CAR := 2
const C_BUSH := 3
const C_STEPS := 4
const C_CYCLE := 5
const C_GROUND := 6
const GROUND_PROPS := {
	"street_lamp": 0.39, "utility_pole": 0.47, "mailbox": 0.32, "road_sign": 0.29,
	"tree_stump": 0.56, "fire_hydrant": 0.37, "gas_pump": 0.66,
}

const MAX_THERMAL := 1600
const MAX_COLUMNS := 28        # vegetation fire cells
const MAX_PLUMES := 170        # burning buildings and vehicles (one plume each, largest first)
const MAX_DUST := 260          # failing buildings with a dust burst (largest first; 1-5 strips each)
const MAX_POPCORN := 700
const COLUMN_CELL := 80.0
const SMALL_CELL := 90.0       # small objects and vegetation: one smoke sheet per cell
# painted / tarred / wooden surfaces smoke well below their "flaming during exposure" threshold (the
# family's smoke material; G&D 7.28: the Annie house smoked thickly at ~25 cal/cm2 without igniting):
# onset at this share of it, dense from ~2.5 x the onset (plants: their ignition threshold)
const SMOKE_ONSET := 0.55
const ARC_PSI := 2.0           # power lines arc from here (wires clash / snap)
## share of lit buildings at night (the shader uses the same numbers, range_v2_body.gdshaderinc)
const LIT_HOME := 0.85
const LIT_WORKS := 0.6
## albedo of the smoke from the lit faces, by the family's smoke material: painted wood and metal
## smoke white-grey, roll roofing and tyres black, plants grey-brown
const SMOKE_ALB := {"plywood": 0.5, "blister": 0.42, "roofing": 0.07, "rubber": 0.05, "needles": 0.3,
	"leaves": 0.32, "grass": 0.35, "cotton": 0.4, "punk": 0.38, "wood": 0.4, "drapery": 0.4}
## buildings that burst into dust and splinters when they fail: 0 wood, 1 masonry, 2 metal sheds
const DUST_FAM := {"frame_house": 0, "ranch_house": 0, "motel": 0, "gas_station": 0, "camera_tower": 0,
	"rail_wagon": 0, "brick_house": 1, "block_house": 1, "precast_house": 1, "soviet_brick": 1, "rc_frame": 1,
	"factory": 1, "grain_elevator": 1, "gusak": 1, "utility_building": 2, "hangar": 2}

## sound-event material of a family (structural damage); "" = no structural event
const EV_TYPES := ["glass", "wood", "masonry", "metal", "tree", "wire", "tank", "fire"]
const EVENT_TYPE := {
	"frame_house": "wood", "ranch_house": "wood", "motel": "wood", "gas_station": "wood", "picket_fence": "wood",
	"rail_wagon": "wood", "camera_tower": "wood", "mannequin": "wood", "flagpole": "metal",
	"brick_house": "masonry", "block_house": "masonry", "precast_house": "masonry", "soviet_brick": "masonry",
	"rc_frame": "masonry", "gusak": "masonry", "bunker": "masonry", "concrete_bridge": "masonry",
	"grain_elevator": "masonry", "factory": "masonry", "shelter": "masonry",
	"pine": "tree", "juniper": "tree", "joshua_tree": "tree",
	"pol_tank": "tank", "lpg_tank": "tank",
}


## Fluence (cal/cm2) from INSTANCE_CUSTOM.w (rv2_layout.gd q_code: 8 log2(100 Q) + seed).
static func q_decode(code: float) -> float:
	var c := floorf(code)
	return pow(2.0, c / 8.0) * 0.01 if c > 0.5 else 0.0


static func rr(seed: float, k: float) -> float:
	return fposmod(seed * (1.0 + 6.17 * k) + 0.31 * k, 1.0)


## CPU mirror of the shader's whole-object state (RangeV2.state_for): 0 intact, 1 damaged, 2 destroyed.
static func state_of(vinfo: Dictionary, psi: float, seed: float) -> int:
	if psi >= 999.0:
		return 2
	var rk: Vector4 = vinfo["rack"]
	if psi >= float(vinfo["rack_p_hi"]) * (0.88 + 0.16 * rr(seed, 3.0)):
		return 2
	if psi >= rk.x + 1.1 * rr(seed, 2.0):
		return 1
	return 0


static func event_type(fam: String, group: String) -> String:
	if EVENT_TYPE.has(fam):
		return EVENT_TYPE[fam]
	if group == "vegetation":
		return ""
	return "metal"


## Keep the original material key for clients which use it, and give the mixer a finer tag.
static func event_sub(fam: String, ty: String) -> String:
	if ty == "fire":
		return "fire_ignite"
	if ty == "wire" and fam == "utility_pole":
		return "powerline"
	if ty != "metal":
		return ty
	if fam.ends_with("_tower") or fam == "hangar":
		return "metal_groan"
	if fam.begins_with("truck_") or fam.begins_with("car_") or fam.begins_with("aircraft_") or fam.begins_with("heli_"):
		return "metal_light"
	if fam in ["street_lamp", "road_sign", "mailbox", "instrument_station", "flagpole", "chainlink_fence"]:
		return "metal_light"
	return "metal_heavy"


static func th_frac(x: float) -> float:
	if x <= 0.0:
		return 0.0
	return BlastPhysics.thermal_fraction(1.0, x * BlastPhysics.t_second_max(1.0))


## Time (s) at which the cumulative exposure q * F(t / t2) reaches `thr` (-1: never).
static func time_of(t2: float, q: float, thr: float) -> float:
	if thr <= 0.0 or q <= thr:
		return -1.0
	return x_of(thr / q) * t2


## x = t / t2 at which the thermal fraction reaches f.
static func x_of(f: float) -> float:
	var lo := 0.0
	var hi := 100.0
	for i in 34:
		var mid := 0.5 * (lo + hi)
		if th_frac(mid) < f:
			lo = mid
		else:
			hi = mid
	return hi


## Rows go into an Array (a reference type: appending to a PackedFloat32Array held in a Dictionary
## would copy it every time); _finish() packs them into the MultiMesh buffer.
static func _push(dst: Dictionary, pos: Vector3, col: Color, cust: Color) -> void:
	(dst["rows"] as Array).append(PackedFloat32Array([1.0, 0.0, 0.0, pos.x, 0.0, 1.0, 0.0, pos.y, 0.0, 0.0, 1.0, pos.z,
		col.r, col.g, col.b, col.a, cust.r, cust.g, cust.b, cust.a]))
	if int(dst["n"]) == 0:
		dst["lo"] = pos
		dst["hi"] = pos
	else:
		dst["lo"] = (dst["lo"] as Vector3).min(pos)
		dst["hi"] = (dst["hi"] as Vector3).max(pos)
	dst["n"] = int(dst["n"]) + 1


static func _finish(dst: Dictionary) -> void:
	var rows: Array = dst["rows"]
	var buf := PackedFloat32Array()
	buf.resize(rows.size() * 20)
	var o := 0
	for r: PackedFloat32Array in rows:
		for k in 20:
			buf[o + k] = r[k]
		o += 20
	dst["buf"] = buf
	dst.erase("rows")


## A fire occupies several small volumes, each with a separate root, width,
## lifetime and ignition clock. Burning brush has no common flame at the
## centre of a cell. It must start on an actual plant.
static func _pocket(flames: Dictionary, glow: Dictionary, root: Vector3, start: float,
		span: float, h: float, energy: float, seed: float, lifetime: float, sparks: int) -> void:
	_push(flames, root, Color(span, h, span * (0.65 + 0.55 * rr(seed, 9.0)), energy),
		Color(start, lifetime, seed, rr(seed, 5.0)))
	for k in sparks:
		var phase := fposmod(seed + 0.381966 * k, 1.0)
		_push(glow, root, Color(1.0, 0.32 + 0.26 * rr(phase, 1.0), 0.05, clampf(0.018 * h, 0.014, 0.075)),
			Color(start, h, lifetime, G_CINDER + phase * 0.999))


## Emit smoke and flame at debris level. An intact house starts with interior
## fire (window shader). The exterior pockets appear later, in separate rooms.
static func _fire_spread(e: Array, smoke: Dictionary, flames: Dictionary, glow: Dictionary,
		fires: Array) -> void:
	var c: Vector3 = e[2]
	var size: float = e[3]
	var weight: float = e[4]
	var t0: float = e[5]
	var arr: float = e[6]
	var seed: float = e[8]
	var basis: Basis = e[9]
	var box: AABB = e[10]
	var cls: int = e[11]
	var wreck: bool = e[12]
	var heap: Vector3 = e[13]
	var car := cls == 2
	var fuel := cls == 5
	var w := clampf(box.size.x, 0.75, 38.0)
	var d := clampf(box.size.z, 0.75, 24.0)
	var h := clampf(box.size.y, 0.7, 18.0)
	var delay := 0.2 if fuel else (1.1 + 1.9 * rr(seed, 9.0))
	if wreck:
		t0 = maxf(t0, arr + delay)
	elif not fuel:
		t0 += 3.2 + 6.0 * rr(seed, 7.0)
	var base := clampf(size * 0.116, 0.48, 2.4)
	var heat := clampf(sqrt(weight), 0.6, 2.5)
	var n := 5 if car or fuel else clampi(roundi(size * 0.39), 3, 7)
	var height := clampf(h * 0.41, 1.9, 4.65) if not car else clampf(h * 0.69, 0.84, 1.8)
	var crown := clampf(28.0 + 24.0 * heat, 28.0, 116.0)
	var smoke_count := 1 if car else (3 if fuel else 2)
	var first := c
	for k in n:
		var sd := fposmod(seed * 1.15 + k * 0.618034, 1.0)
		var a := sd * TAU
		var size_k := (0.43 + 0.63 * rr(sd, 6.0)) if k > 0 else 1.0
		var r := 0.24 + 0.17 * rr(sd, 5.0)
		var x := w * r * cos(a)
		var z := d * r * sin(a)
		var offset := -0.07 if wreck else 0.31
		if car:
			# One irregular spill under the shifted chassis, with a warm
			# centre and shorter tongues along its edge. It remains at the
			# road surface if a door or the entire body is thrown clear.
			var radius := 0.084 if k == 0 else (0.16 + 0.18 * rr(sd, 3.0))
			x = w * radius * cos(a)
			z = d * (radius * 0.59 * sin(a) + 0.075)
			offset = -0.038
			if k > 0:
				size_k *= 0.51 + 0.21 * rr(sd, 7.0)
		elif heap.y > 0.0:
			# Follow the same rounded-rectangle profile as the crushed core.
			# The roots are deliberately embedded below the debris surface.
			var uv := Vector2(x / heap.x, z / heap.z)
			var profile := sqrt(maxf(0.0, 1.0 - (uv * uv).length()))
			offset = maxf(0.0, heap.y * 0.47 * profile - 0.16)
		elif not wreck and not fuel:
			z = d * (0.41 if k % 2 == 0 else -0.41)
			offset = h * (0.14 if k < 2 else 0.5)
		var origin := c + basis * Vector3(x, offset, z)
		if car or heap.y > 0.0:
			origin.y = TerrainMath.height(origin.x, origin.z) + offset
		var start := t0 + float(k) * (0.45 + 1.15 * rr(sd, 4.0))
		if car:
			start = t0 + float(k) * (0.22 + 0.39 * rr(sd, 4.0))
		if k == 0:
			first = origin
		var span := base * (1.13 if fuel else 1.07) * size_k
		if car:
			span = minf(2.4, base * (1.43 if k == 0 else 0.74 + size_k * 0.73))
		var flame_h := height * (1.24 if fuel else 0.91 + 0.27 * rr(sd, 8.0)) * size_k
		var gain := 0.88 + 0.28 * rr(sd, 3.0)
		var lifetime := 71.0 + 56.0 * rr(sd, 39.0) if car and k > 0 else 0.0
		_pocket(flames, glow, origin, start, span, flame_h, gain * (0.81 if car else 1.0),
			sd, lifetime, 5 if k == 0 else 2)
		if k < smoke_count:
			var max_h := crown * (1.46 if fuel else 1.0) * (0.65 + 0.72 * rr(sd, 2.0))
			var radius := span * (1.76 if car else 1.31)
			_push(smoke, origin, Color(radius, max_h, 0.0, float(e[7])),
				Color(start - 0.55, weight, arr, K_COLUMN + sd * 0.999))
	fires.append({"pos": first, "t": t0, "size": heat * height, "height": height})


## Keep the visible support and the resting plane of a released piece in
## agreement. An open porch or forecourt is outside the heavy structure.
static func support_extents(v: Dictionary) -> Vector2:
	var ab: AABB = v["aabb"]
	match String(v["family"]):
		"frame_house":
			return Vector2(5.62, 4.42)
		"gas_station":
			return Vector2(7.23, 4.16)
	return Vector2(ab.size.x, ab.size.z) * 0.575


## The projector records yaw plus dimensions, with no cloned geometry. Short
## strips under the porch and steps follow the same damage clock as the house.
static func _ground_marks(dst: Dictionary, v: Dictionary, origin: Vector3, yaw: float,
		bs: Basis, cu: Color, state: int, seed: float) -> void:
	var fam: String = v["family"]
	var ab: AABB = v["aabb"]
	var data := Color(cu.r, cu.g, cu.b, float(state) + seed * 0.999)
	if fam == "bicycle":
		_push(dst, origin, Color(0.94, 0.12, yaw, C_CYCLE), data)
	elif SLIDE_K.has(fam):
		var mode := C_CAR + 0.1 * float(SLIDE_K[fam])
		_push(dst, origin, Color(ab.size.x * 0.5, ab.size.z * 0.5, yaw, mode), data)
	elif HEAP_H.has(fam):
		if fam == "frame_house":
			_push(dst, origin, Color(5.15, 3.92, yaw, C_HOUSE), data)
			_push(dst, origin + bs * Vector3(0, 0, 4.92), Color(3.71, 1.14, yaw, C_STEPS), data)
			_push(dst, origin + bs * Vector3(-0.39, 0, 6.37), Color(0.87, 0.46, yaw, C_STEPS), data)
		else:
			var offset := ab.get_center()
			offset.y = 0.0
			var d := Vector2(ab.size.x, ab.size.z) * 0.48
			if fam == "gas_station":
				offset = Vector3.ZERO
				d = Vector2(6.7, 3.8)
			_push(dst, origin + bs * offset, Color(d.x, d.y, yaw, C_HOUSE), data)
	elif GROUND_PROPS.has(fam):
		var radius := float(GROUND_PROPS[fam])
		_push(dst, origin, Color(radius, radius, yaw, C_GROUND), data)
	elif fam in ["sagebrush", "desert_brush", "juniper", "joshua_tree", "pine", "boulder"]:
		var size := float(v["radius"])
		if fam == "joshua_tree" or fam == "pine":
			size = clampf(size * 0.48, 0.38, 1.48)
		elif fam == "boulder":
			size *= 0.82
		_push(dst, origin, Color(size, size, yaw, C_BUSH), data)


## inst rows: [ground position, yaw, variant index, INSTANCE_CUSTOM (Color), lift]
static func build(p: Dictionary, inst: Array, variants: Array) -> void:
	var cancel: RefCounted = p.get("cancel")
	var smoke := {"n": 0, "rows": [], "lo": Vector3.ZERO, "hi": Vector3.ZERO}
	var glow := {"n": 0, "rows": [], "lo": Vector3.ZERO, "hi": Vector3.ZERO}
	var flames := {"n": 0, "rows": [], "lo": Vector3.ZERO, "hi": Vector3.ZERO}
	var contacts := {"n": 0, "rows": [], "lo": Vector3.ZERO, "hi": Vector3.ZERO}
	var remains := {"n": 0, "rows": [], "lo": Vector3.ZERO, "hi": Vector3.ZERO}
	var events: Array = []
	var lights: Array = []
	var fires: Array = []
	var w: float = p["w"]
	var t2: float = p["t2"]
	var burst: Vector3 = p["burst"]
	var nuclear := bool(p["nuclear"]) and float(p["hob"]) >= 0.0
	var dens := clampf(float(p["density"]), 0.4, 1.5)
	var thr_cache := {}
	var x85 := x_of(0.85)
	var sheets: Array = []          # [priority, index, pos, Color col, Color cust]
	var dusts: Array = []           # [priority, index, [pos, Color col, Color cust] x n]
	var plumes: Array = []          # [priority, index, pos, size, weight, fire, arr, psi, seed]
	var small := {}                 # Vector3i cell -> accumulator
	var cols := {}                  # Vector2i cell -> accumulator
	var ev_i := 0
	var vfires := {}                # Vector2i cell -> burning plants (one sound event per cell)
	for i in inst.size():
		if (i & 127) == 0 and cancel != null and cancel.stopped():
			return
		var row: Array = inst[i]
		var pos: Vector3 = row[0]
		var yaw: float = row[1]
		var vi: int = row[2]
		var cu: Color = row[3]
		var lift: float = row[4]
		var v: Dictionary = variants[vi]
		var fam: String = v["family"]
		var th: Dictionary = Thermal.family(fam)
		var arr := cu.r
		var psi := cu.g
		var fire := cu.b
		var q := q_decode(cu.a)
		var seed := cu.a - floorf(cu.a)
		var bs := Basis(Vector3.UP, yaw)
		var size: float = v["size"]
		var height: float = v["height"]
		var radius: float = v["radius"]
		var veg := bool(v["veg"])
		# ---- thermal smoke from the lit faces (organic paint, roofing, crowns, dry plants)
		var sm := String(th["smoke"])
		if sm != "" and nuclear and psi < 999.0 and q > 0.0:
			if not thr_cache.has(sm):
				thr_cache[sm] = Thermal.threshold(sm, w)
			var q_on: float = float(thr_cache[sm]) * float(th["smoke_k"]) * (1.0 if veg else SMOKE_ONSET)
			if q > q_on:
				var I := clampf((q / q_on - 1.0) / 1.5, 0.15, 1.0)
				var t_on := time_of(t2, q, q_on)
				var dir := burst - pos
				dir.y = 0.0
				dir = dir.normalized() if dir.length() > 0.5 else Vector3.FORWARD
				var c := pos + dir * radius * 0.45 + Vector3(0.0, lift, 0.0)
				if veg or size < 5.0:
					var key := Vector3i(floori(c.x / SMALL_CELL), floori(c.z / SMALL_CELL), 1 if height > 8.0 else 0)
					if not small.has(key):
						small[key] = {"n": 0, "I": 0.0, "t_on": INF, "sum": Vector3.ZERO, "lo": c, "hi": c, "h": 0.0,
							"arr": INF, "psi": 0.0, "seed": seed, "first": i}
					var a: Dictionary = small[key]
					a["n"] = int(a["n"]) + 1
					a["I"] = float(a["I"]) + I
					a["alb"] = float(a.get("alb", 0.0)) + float(SMOKE_ALB.get(sm, 0.35))
					a["t_on"] = minf(float(a["t_on"]), t_on)
					a["sum"] = (a["sum"] as Vector3) + c
					a["lo"] = (a["lo"] as Vector3).min(c)
					a["hi"] = (a["hi"] as Vector3).max(c)
					a["h"] = maxf(float(a["h"]), height)
					a["arr"] = minf(float(a["arr"]), arr)
					a["psi"] = maxf(float(a["psi"]), psi)
				else:
					var wd := clampf(size * 0.45, 1.2, 15.0)
					var alb := float(SMOKE_ALB.get(sm, 0.35))
					sheets.append([I * wd, i, c + Vector3.UP * 0.25 * height, Color(wd, height, floorf(alb * 100.0) + minf(I, 0.999), psi),
						Color(t_on, maxf(x85 * t2, t_on + 0.05), arr, K_THERMAL + seed * 0.999)])
		# ---- Local fire at wrecks, brush and actual room positions. Isolated
		# poles and fences can char without producing a building-sized plume.
		var cls := int(th["fire"])
		if fire >= 0.0 and psi < 999.0 and not veg and (cls in [1, 2, 5] or fam in ["utility_building", "hangar"]):
			var pw := maxf(float(v["smoke"]), 0.5)
			var priority := pw * sqrt(size) + (5.0 if String(v["name"]) == "frame_house_v2" else 0.0)
			var state := state_of(v, psi, seed)
			var root := pos + Vector3(0.0, lift, 0.0)
			var heap := Vector3.ZERO
			if state == 2 and HEAP_H.has(fam):
				var half_size := support_extents(v)
				heap = Vector3(half_size.x, float(HEAP_H[fam]), half_size.y)
			if cls == 2 and psi > 1.5 and SLIDE_K.has(fam) and (state > 0 or fire >= arr):
				# The contact shader moves the burn mark to this same point.
				var away := Vector3(pos.x - burst.x, 0.0, pos.z - burst.z).normalized()
				root += away * minf(float(SLIDE_K[fam]) * BlastPhysics.dynamic_pressure(psi), 3.0)
			plumes.append([priority, i, root, size, pw, fire, arr, psi, seed,
				bs, v["aabb"], cls, state > 0, heap])
		elif fire >= 0.0 and psi < 999.0 and veg:
			var wgt := maxf(float(v["smoke"]), 0.3) * 0.45
			var tall := height > 2.5
			if int(flames["n"]) < MAX_GRASS_FIRES and (tall or rr(seed, 33.0) < 0.23):
				var leaf_h := clampf(height * (0.46 if tall else 1.3), 0.18, 2.2)
				var lifetime := (14.0 + seed * 22.0) if tall else (2.1 + seed * 5.6)
				_pocket(flames, glow, pos, fire + 0.25 * seed, clampf(size * 0.33, 0.14, 1.1),
					leaf_h, 0.66, seed, lifetime, 2 if tall else 0)
			var ck := Vector2i(floori(pos.x / COLUMN_CELL), floori(pos.z / COLUMN_CELL))
			if not cols.has(ck):
				cols[ck] = {"W": 0.0, "root": pos, "top": -1.0, "t": fire, "arr": arr, "psi": psi, "seed": seed}
			var ca: Dictionary = cols[ck]
			ca["W"] = float(ca["W"]) + wgt
			if height > float(ca["top"]):
				ca["top"] = height
				ca["root"] = pos
				ca["t"] = fire
				ca["arr"] = arr
				ca["psi"] = psi
				ca["seed"] = seed
		# ---- night lights
		var nk: int = v["night"]
		# every light dies at the front's arrival at its own object + 0..50 ms (the shaders use the
		# same offsets), so the lights go out ring by ring
		var off := arr + (0.05 * rr(seed, 32.0) if psi < 999.0 else 0.0)
		for lp: Vector3 in v["lights"]:
			var lw := pos + bs * lp + Vector3(0.0, lift, 0.0)
			var col := Color(1.0, 0.72, 0.42) if nk != 4 else Color(0.78, 0.92, 1.0)
			var shaft := lp.y if String(v["family"]) == "street_lamp" else 0.0
			_push(glow, lw, Color(col.r, col.g, col.b, 0.9), Color(off, 1.0, shaft, G_LAMP + seed * 0.999))
			lights.append({"pos": lw, "type": "lamp", "off": off, "color": col})
		var bc: Vector3 = v["beacon"]
		if is_finite(bc.x):
			var bw := pos + bs * bc + Vector3(0.0, lift, 0.0)
			var boff := arr + 0.05 * rr(seed, 34.0)
			_push(glow, bw, Color(1.0, 0.08, 0.03, 1.4), Color(boff, 1.0, 1.0 + 0.4 * rr(seed, 35.0), G_BEACON + seed * 0.999))
			lights.append({"pos": bw, "type": "beacon", "off": boff, "color": Color(1.0, 0.08, 0.03)})
		if (nk == 1 or nk == 2) and int(v["n_glass"]) > 0:
			var lit_p := LIT_HOME if nk == 1 else LIT_WORKS
			if rr(seed, 9.0) < lit_p:
				var ww := pos + Vector3(0.0, minf(float(v["center_h"]) + 0.5, 7.0) + lift, 0.0)
				var woff := arr + 0.005 + 0.045 * rr(seed, 33.0)
				var wcol := Color(1.0, 0.70, 0.40) if nk == 1 else Color(0.95, 0.85, 0.70)
				_push(glow, ww, Color(wcol.r, wcol.g, wcol.b, clampf(size * 0.5, 3.0, 25.0)),
					Color(woff, clampf(sqrt(float(v["n_glass"])) / 5.0, 0.3, 1.6), 0.0, G_WINDOWS + seed * 0.999))
				var front := pos + bs * Vector3(0.0, 2.45 + lift, (v["aabb"] as AABB).end.z + 0.3)
				if String(v["name"]) == "frame_house_v2":
					front = pos + bs * Vector3(-1.0, 2.4 + lift, 4.55)
				lights.append({"pos": ww, "type": "windows", "off": woff, "color": wcol, "front": front})
		# ---- arcs on the power lines and the sound events
		if psi < 0.05:
			continue
		var et := event_type(fam, String(v["group"]))
		if fam == "utility_pole":
			if psi >= ARC_PSI and psi < 999.0:
				var ta := arr + 0.04 + 0.22 * rr(seed, 31.0)
				var aw := pos + bs * Vector3(0.0, 11.8, 0.0) + Vector3(0.0, lift, 0.0)
				_push(glow, aw, Color(0.75, 0.85, 1.0, 2.5), Color(ta, clampf(psi / 4.0, 0.5, 1.5), 0.0, G_ARC + seed * 0.999))
				events.append([ta, ev_i, {"t": ta, "pos": aw, "type": "wire", "size": clampf(psi / 5.0, 0.2, 1.0)}, i])
				ev_i += 1
			et = "wood" if String(th["ignite"]) != "" else "masonry"
		if int(v["n_glass"]) > 0 and psi < 999.0 and psi >= 0.9 * float(v["glass_plo"]):
			var tg := arr + 0.005 + 0.03 * rr(seed, 21.0)
			events.append([tg, ev_i, {"t": tg, "pos": pos + Vector3(0.0, lift + float(v["center_h"]), 0.0), "type": "glass",
				"size": clampf(sqrt(float(v["n_glass"])) / 6.0, 0.05, 1.5)}, i])
			ev_i += 1
		var st := state_of(v, psi, seed)
		if lift < 0.21:
			_ground_marks(contacts, v, pos, yaw, bs, cu, st, seed)
		if st == 2 and psi < 999.0 and HEAP_H.has(fam):
			var bounds := support_extents(v)
			var surface := float(DUST_FAM.get(fam, 1))
			_push(remains, pos, Color(bounds.x, bounds.y, yaw, float(HEAP_H[fam])),
				Color(arr, surface, fire, seed))
		if st >= 1 and DUST_FAM.has(fam) and psi < 999.0:
			var mat := int(DUST_FAM[fam])
			var nd := clampi(roundi(size / 6.0), 2, 5) if st == 2 else 1
			var strips: Array = []
			for j in nd:
				var sj := fposmod(seed + 0.618034 * float(j + 1), 1.0)
				var ang := sj * TAU
				var off_d := radius * 0.45 * sqrt(rr(sj, 3.0)) if nd > 1 else 0.0
				var dp := pos + Vector3(cos(ang), 0.0, sin(ang)) * off_d + Vector3(0.0, lift, 0.0)
				var td := arr + 0.08 + 0.17 * rr(sj, 5.0) + (0.15 if st == 1 else 0.0)
				if j > 0 and st == 2:
					td += 0.46 + 0.58 * rr(sj, 7.0)
				strips.append([dp, Color(clampf(size * (0.5 if nd > 1 else 0.7), 4.0, 32.0), height * (0.61 if j == 0 else 0.4), 0.85 if st == 2 else 0.36, psi),
					Color(td, float(mat), arr, K_DUST + sj * 0.999)])
			dusts.append([size * (1.0 if st == 2 else 0.35), i, strips])
		if st >= 1 and et != "" and psi < 999.0:
			var ts := arr + (0.08 + 0.35 * rr(seed, 22.0)) * (1.0 if st == 2 else 1.3)
			events.append([ts, ev_i, {"t": ts, "pos": pos + Vector3(0.0, lift + float(v["center_h"]), 0.0), "type": et,
				"size": clampf(size / 20.0, 0.05, 3.0) * (1.0 if st == 2 else 0.5)}, i])
			ev_i += 1
		if fire >= 0.0 and not veg:
			events.append([fire, ev_i, {"t": fire, "pos": pos + Vector3(0.0, lift + 1.0, 0.0), "type": "fire",
				"size": clampf(float(v["smoke"]) / 4.0, 0.1, 2.0)}, i])
			ev_i += 1
		elif fire >= 0.0:
			# plants catch fire by the hundred in the flash: one event per cell (the first ignition)
			var fk := Vector2i(floori(pos.x / SMALL_CELL), floori(pos.z / SMALL_CELL))
			if not vfires.has(fk):
				vfires[fk] = {"t": fire, "sum": Vector3.ZERO, "n": 0, "size": 0.0, "source": i}
			var fa: Dictionary = vfires[fk]
			if fire < float(fa["t"]):
				fa["source"] = i
			fa["t"] = minf(float(fa["t"]), fire)
			fa["sum"] = (fa["sum"] as Vector3) + pos
			fa["n"] = int(fa["n"]) + 1
			fa["size"] = float(fa["size"]) + clampf(float(v["smoke"]) / 4.0, 0.1, 2.0) * 0.4
	if cancel != null and cancel.stopped():
		return
	var fkeys := vfires.keys()
	fkeys.sort()
	for fk: Vector2i in fkeys:
		var fa: Dictionary = vfires[fk]
		events.append([float(fa["t"]), ev_i, {"t": float(fa["t"]), "pos": (fa["sum"] as Vector3) / float(fa["n"]) + Vector3(0.0, 1.0, 0.0),
			"type": "fire", "size": clampf(float(fa["size"]), 0.1, 3.0)}, fa["source"]])
		ev_i += 1
	# ---- small objects / vegetation: one thermal sheet per cell
	var skeys := small.keys()
	skeys.sort()
	for key: Vector3i in skeys:
		var a: Dictionary = small[key]
		var n: int = a["n"]
		var c: Vector3 = (a["sum"] as Vector3) / float(n)
		var ext: Vector3 = (a["hi"] as Vector3) - (a["lo"] as Vector3)
		var wd := clampf(maxf(ext.x, ext.z) + 6.0, 4.0, SMALL_CELL * 1.1)
		var I := clampf(float(a["I"]) / float(n) * clampf(sqrt(float(n)) / 3.0, 0.35, 1.0), 0.1, 1.0)
		var hh := clampf(float(a["h"]), 1.5, 25.0)
		var salb := float(a.get("alb", 0.35 * n)) / float(n)
		sheets.append([I * wd * 0.6, int(a["first"]), c, Color(wd, hh, floorf(salb * 100.0) + minf(I, 0.999), float(a["psi"])),
			Color(float(a["t_on"]), maxf(x85 * t2, float(a["t_on"]) + 0.05), float(a["arr"]), K_THERMAL + float(a["seed"]) * 0.999)])
	sheets.sort_custom(func(x: Array, y: Array) -> bool:
		return float(x[0]) > float(y[0]) or (float(x[0]) == float(y[0]) and int(x[1]) < int(y[1])))
	var n_th := mini(sheets.size(), roundi(MAX_THERMAL * dens))
	for k in n_th:
		var e: Array = sheets[k]
		_push(smoke, e[2], e[3], e[4])
	# ---- dust and splinter bursts of the failing buildings (the largest first)
	dusts.sort_custom(func(x: Array, y: Array) -> bool:
		return float(x[0]) > float(y[0]) or (float(x[0]) == float(y[0]) and int(x[1]) < int(y[1])))
	for k in mini(dusts.size(), roundi(MAX_DUST * dens)):
		for e: Array in dusts[k][2]:
			_push(smoke, e[0], e[1], e[2])
	# ---- a plume per burning building / vehicle (the largest first) with flames at its foot
	plumes.sort_custom(func(x: Array, y: Array) -> bool:
		return float(x[0]) > float(y[0]) or (float(x[0]) == float(y[0]) and int(x[1]) < int(y[1])))
	for k in mini(plumes.size(), roundi(MAX_PLUMES * dens)):
		_fire_spread(plumes[k], smoke, flames, glow, fires)
	# ---- smoke columns over the burning plant cells (the largest few)
	var clist: Array = []
	var ckeys := cols.keys()
	ckeys.sort()
	for ck: Vector2i in ckeys:
		var ca: Dictionary = cols[ck]
		if float(ca["W"]) >= 2.0:
			clist.append([float(ca["W"]), clist.size(), ca])
	clist.sort_custom(func(x: Array, y: Array) -> bool:
		return float(x[0]) > float(y[0]) or (float(x[0]) == float(y[0]) and int(x[1]) < int(y[1])))
	var n_col := mini(clist.size(), roundi(MAX_COLUMNS * dens))
	for k in n_col:
		var ca: Dictionary = clist[k][2]
		var W: float = ca["W"]
		var c: Vector3 = ca["root"]
		var r0 := clampf(0.35 + 0.1 * sqrt(W), 0.35, 1.5)
		var tallest: float = ca["top"]
		var hmax := clampf(5.0 + tallest * 1.5 + 2.0 * sqrt(W), 5.0, 38.0)
		var sd: float = ca["seed"]
		var t0: float = ca["t"]
		_push(smoke, c, Color(r0, hmax, 1.0, float(ca["psi"])),
			Color(t0, minf(W, 3.0), float(ca["arr"]), K_COLUMN + sd * 0.999))
		fires.append({"pos": c, "t": t0, "size": minf(2.0, W), "height": r0, "lifetime": 14.0 + sd * 22.0})
	# ---- sand popcorning: low haze over the ground where the exposure passes the sand threshold
	if nuclear:
		_popcorn(p, smoke)
	# ---- events in time order
	events.sort_custom(func(x: Array, y: Array) -> bool:
		return float(x[0]) < float(y[0]) or (float(x[0]) == float(y[0]) and int(x[1]) < int(y[1])))
	var ev_t := PackedFloat32Array()
	var ev_pos := PackedVector3Array()
	var ev_type := PackedByteArray()
	var ev_size := PackedFloat32Array()
	var ev_source := PackedInt32Array()
	ev_t.resize(events.size())
	ev_pos.resize(events.size())
	ev_type.resize(events.size())
	ev_size.resize(events.size())
	ev_source.resize(events.size())
	var audio: Array = []
	audio.resize(events.size())
	for i in events.size():
		var d: Dictionary = events[i][2]
		ev_t[i] = float(d["t"])
		ev_pos[i] = d["pos"]
		ev_type[i] = maxi(EV_TYPES.find(String(d["type"])), 0)
		ev_size[i] = float(d["size"])
		ev_source[i] = int(events[i][3])
		# Reuse the original dictionaries. Round times and gains exactly as
		# in events_between(), including the original float32 seed.
		var row: Array = inst[ev_source[i]]
		var fam: String = variants[row[2]]["family"]
		var cu: Color = row[3]
		d["t"] = float(ev_t[i])
		d["size"] = float(ev_size[i])
		d["type"] = EV_TYPES[ev_type[i]]
		d["source"] = ev_source[i]
		d["family"] = fam
		d["sub"] = event_sub(fam, d["type"])
		d["seed"] = cu.a - floorf(cu.a)
		d.make_read_only()
		audio[i] = d
	p["audio_events"] = audio
	_finish(smoke)
	_finish(glow)
	_finish(flames)
	_finish(contacts)
	_finish(remains)
	p["fx_remains"] = remains
	p["fx_contacts"] = contacts
	p["fx_flames"] = flames
	p["fx_smoke"] = smoke
	p["fx_glow"] = glow
	p["ev_t"] = ev_t
	p["ev_pos"] = ev_pos
	p["ev_type"] = ev_type
	p["ev_size"] = ev_size
	p["ev_source"] = ev_source
	p["lights"] = lights
	p["fires"] = fires


static func _popcorn(p: Dictionary, smoke: Dictionary) -> void:
	var w: float = p["w"]
	var t2: float = p["t2"]
	var hum: float = p["humidity"]
	var gz: Vector3 = p["gz"]
	var burst: Vector3 = p["burst"]
	var hb := maxf(float(p["hob"]), 0.0)
	var thr := Thermal.threshold("sand", w)
	var r0 := maxf(float(p["r_min"]) * 1.05, 40.0)
	if BlastPhysics.thermal_fluence(w, sqrt(r0 * r0 + hb * hb), hum) <= thr:
		return
	# radius where the exposure falls to the threshold
	var lo := r0
	var hi := 250000.0
	for i in 40:
		var mid := sqrt(lo * hi)
		if BlastPhysics.thermal_fluence(w, sqrt(mid * mid + hb * hb), hum) > thr:
			lo = mid
		else:
			hi = mid
	var r1 := lo
	# rings with a radial step of k * r and patches as wide as the step: about 2 pi / k patches per ring
	var k := 0.2
	var n_est := 0.0
	for it in 12:
		n_est = (TAU / k) * log(r1 / r0) / log(1.0 + k)
		if n_est <= MAX_POPCORN:
			break
		k *= 1.25
	var gz2 := Vector2(gz.x, gz.z)
	var r := r0
	var ring := 0
	while r < r1 and int(smoke["n"]) < 100000:
		var dr := r * k
		var rc := r + 0.5 * dr
		var na := maxi(6, ceili(TAU * rc / dr))
		for j in na:
			var seed := fposmod(0.618034 * float(ring * 977 + j) + 0.137, 1.0)
			var a := (float(j) + 0.5 * float(ring % 2) + 0.3 * (seed - 0.5)) / float(na) * TAU
			var xz := gz2 + Vector2(cos(a), sin(a)) * (rc + (seed - 0.5) * 0.4 * dr)
			if xz.length() < 450.0:
				continue
			var y := TerrainMath.height(xz.x, xz.y)
			var pos := Vector3(xz.x, y, xz.y)
			var sl := pos.distance_to(burst)
			var q := BlastPhysics.thermal_fluence(w, sl, hum)
			if q <= thr:
				continue
			var t_on := time_of(t2, q, thr)
			var arr := BlastPhysics.arrival_time(w, maxf(sl, 0.01), bool(p["surface"]), bool(p["conventional"]))
			var I := clampf((q / thr - 1.0) / 3.0, 0.2, 1.0)
			_push(smoke, pos, Color(dr * 1.15, 1.0 + 0.6 * seed, I, 0.0), Color(t_on, t2, arr, K_POPCORN + seed * 0.999))
		r += dr
		ring += 1

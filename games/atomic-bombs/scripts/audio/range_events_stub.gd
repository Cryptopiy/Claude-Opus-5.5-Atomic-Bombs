extends RefCounted
## Range events for the sound (docs/v2/briefs/WS_SOUND.md, deliverable 3).
##
## RangeV2.events() supplies timed destruction and thermal events once the layout is ready.
## Older scenes can derive the same list from v1 (scripts/world/range_objects.gd) using each
## instance's shock arrival,
## peak overpressure, damage state (RangeObjects.state_for) and ignition time.
##
## Event: {"t": float, "pos": Vector3, "type": String, "size": float, "kind": "destruction"|"thermal",
##         "seed": float (0..1)}
## Types: glass, wood, masonry, metal_light, metal_heavy, metal_groan, tree, wire, powerline, tank,
##        fire_ignite
## All functions are static and pure (the same range gives the same list).
## Usage (no class_name on purpose): const RangeEvents = preload("res://scripts/audio/range_events_stub.gd")

const TYPES := ["glass", "wood", "masonry", "metal_light", "metal_heavy", "metal_groan", "tree",
		"wire", "powerline", "tank", "fire_ignite"]
## v1 type index (range_objects.gd TYPE_NAMES) -> ignition source size of a burning object.
const FIRE_SIZE := [1.0, 0.8, 0.35, 0.2, 0.5, 0.6, 0.0, 0.0, 0.0, 0.25, 0.0, 0.0, 0.0, 0.0, 0.7, 0.5, 0.0]
const WINDOW_PSI := 0.7          # ordinary window glass breaks (research: 0.5-1 psi)


## The range's events: RangeV2.events() when the node has it, else the v1 derivation.
static func collect(range_node: Object) -> Array:
	if not is_instance_valid(range_node):
		return []
	if range_node.has_method("is_ready") and not bool(range_node.call("is_ready")):
		return []
	if range_node.has_method("events"):
		var ev: Variant = range_node.call("events")
		if ev is Array:
			return normalize(ev)
	return from_v1(range_node)


## RangeV2 events into this module's form (time/position/type keys, type names mapped).
static func normalize(src: Array) -> Array:
	var out: Array = []
	for e: Variant in src:
		if not (e is Dictionary):
			continue
		var d: Dictionary = e
		var t := float(d.get("t", d.get("time", -1.0)))
		var pv: Variant = d.get("pos", d.get("position", null))
		if t < 0.0 or not is_finite(t) or not (pv is Vector3) or not (pv as Vector3).is_finite():
			continue
		var ty := map_type(String(d.get("sub", "")))
		if ty == "":
			ty = map_type(String(d.get("type", "")))
		if ty == "":
			continue
		var kind := String(d.get("kind", "thermal" if ty == "fire_ignite" else "destruction"))
		var size := float(d.get("size", 1.0))
		if not is_finite(size) or size <= 0.0:
			continue
		out.append({"t": t, "pos": pv, "type": ty, "size": size, "kind": kind,
				"family": String(d.get("family", "")), "source": int(d.get("source", -1)),
				"seed": fposmod(float(d.get("seed", hash(pv) % 1000 / 1000.0)), 1.0)})
	return out


static func map_type(s: String) -> String:
	var k := s.to_lower()
	if k.is_empty():
		return ""
	if k in TYPES:
		return k
	for pair: Array in [["glass", "glass"], ["window", "glass"], ["wood", "wood"], ["house", "wood"],
			["brick", "masonry"], ["concrete", "masonry"], ["masonry", "masonry"], ["bunker", "masonry"],
			["groan", "metal_groan"], ["tower", "metal_groan"], ["mast", "metal_groan"], ["fuel", "tank"],
			["car", "metal_light"], ["truck", "metal_light"], ["aircraft", "metal_light"], ["metal", "metal_heavy"],
			["steel", "metal_heavy"], ["bridge", "metal_heavy"], ["hangar", "metal_heavy"], ["rail", "metal_heavy"],
			["tree", "tree"], ["juniper", "tree"], ["pole", "powerline"], ["power", "powerline"], ["wire", "wire"],
			["cable", "wire"], ["fire", "fire_ignite"], ["ignit", "fire_ignite"], ["thermal", "fire_ignite"]]:
		if k.contains(String(pair[0])):
			return String(pair[1])
	return ""


## Derived from the v1 range: buckets {type, xf: [Transform3D], cu: [Color(arrival, psi, ignition,
## fluence + seed)]} (range_objects.gd _push). Obliterated objects (psi >= 999, inside the fireball or
## the crater) make no sound of their own.
static func from_v1(rn: Object) -> Array:
	var out: Array = []
	var buckets: Variant = rn.get("_buckets")
	if not (buckets is Dictionary):
		return out
	for key: Variant in buckets:
		var b: Dictionary = buckets[key]
		var ty := int(b.get("type", -1))
		var xfs: Array = b.get("xf", [])
		var cus: Array = b.get("cu", [])
		for i in mini(xfs.size(), cus.size()):
			var xf: Transform3D = xfs[i]
			var cu: Color = cus[i]
			var arr := cu.r
			var psi := cu.g
			var ign := cu.b
			var seed := fposmod(cu.a, 1.0)
			if psi >= 999.0 or arr < 0.0:
				continue
			var st := int(rn.call("state_for", ty, psi, seed))
			var pos := xf.origin + Vector3(0.0, 2.0, 0.0)
			var sc := clampf(xf.basis.get_scale().x, 0.5, 2.0)
			_v1_events(out, ty, st, psi, arr, pos, sc, seed)
			if ign >= 0.0 and float(FIRE_SIZE[ty]) > 0.0:
				out.append({"t": ign + 0.3 + 1.5 * seed, "pos": pos, "type": "fire_ignite",
						"size": float(FIRE_SIZE[ty]) * sc, "kind": "thermal", "seed": seed})
	return out


static func _v1_events(out: Array, ty: int, st: int, psi: float, arr: float, pos: Vector3, sc: float, seed: float) -> void:
	var ev := func(dt: float, type: String, size: float) -> void:
		out.append({"t": arr + dt, "pos": pos, "type": type, "size": size * sc, "kind": "destruction",
				"seed": fposmod(seed * 7.13 + float(type.length()) * 0.37, 1.0)})
	match ty:
		0:  # wood house
			if psi >= WINDOW_PSI:
				ev.call(0.01, "glass", 0.6)
			if st >= 1:
				ev.call(0.08 + 0.2 * seed, "wood", 1.0 if st == 2 else 0.45)
		1:  # brick house
			if psi >= WINDOW_PSI:
				ev.call(0.01, "glass", 0.8)
			if st >= 1:
				ev.call(0.15 + 0.3 * seed, "masonry", 1.0 if st == 2 else 0.4)
		2, 3:  # tree, juniper
			if st == 2:
				ev.call(0.05 + 0.25 * seed, "tree", 1.0 if ty == 2 else 0.45)
		4, 5:  # car, truck
			if psi >= 1.0:
				ev.call(0.01, "glass", 0.25)
			if st >= 1:
				ev.call(0.1 + 0.3 * seed, "metal_light", (0.6 if ty == 4 else 0.9) * (1.0 if st == 2 else 0.5))
		6:  # tank
			if st >= 1:
				ev.call(0.05, "metal_heavy", 0.8)
		7, 8:  # tower, mast
			if st >= 1:
				ev.call(0.1, "metal_groan", 1.0)
			if st == 2:
				ev.call(0.9 + 0.8 * seed, "metal_heavy", 1.0)
		9:  # pole (carries the wires)
			if st == 2:
				ev.call(0.05, "tree", 0.4)
				ev.call(0.12, "powerline", 0.7)
		10:  # wire
			if psi >= 3.0:
				ev.call(0.02 + 0.2 * seed, "wire", 0.5)
		11:  # bridge
			if st >= 1:
				ev.call(0.1, "metal_heavy", 1.3 if st == 2 else 0.6)
		12:  # bunker
			if st >= 1:
				ev.call(0.05, "masonry", 0.8)
		13:  # hangar
			if st >= 1:
				ev.call(0.05, "metal_groan", 1.2)
			if st == 2:
				ev.call(0.6 + 0.6 * seed, "metal_heavy", 1.3)
		14:  # aircraft
			if st >= 1:
				ev.call(0.05, "metal_light", 0.8)
			if st == 2:
				ev.call(0.3 + 0.5 * seed, "tank", 0.8)
		15:  # railcar
			if st >= 1:
				ev.call(0.1, "metal_heavy", 0.9)

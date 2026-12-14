class_name VideoCameras
extends RefCounted
## Cinematic cameras of the v2 video tools (docs/v2/VIDEO_TOOLS.md): ground cameras at the range
## towns and targets, a close "rapatronic" fireball camera, the auto-framed binocular view, an
## elevated map view for the damage zones, and the camera rigs of the 2x2 split view. Everything
## here is a pure function of the explosion age plus static inputs (bomb profile, ground zero,
## observer, the range layout, aspect ratio), so Movie Maker renders and scrubbing are exact; the
## camera shake is age-driven too (it slows down with slow motion and replays identically).
##
## Anchors are data-driven: ANCHOR_SPECS names the station (preferred overpressure, object kinds,
## bearing from the ground-zero -> observer direction). They resolve, in this order, through
##   1. VideoCameras.provider (Callable(ctx: Dictionary) -> Dictionary name -> anchor), a hook the
##      v2 range (or a test) can set;
##   2. range_node.video_anchors() -> same Dictionary, if the range module implements it;
##   3. the range's objects: range_node.video_objects() -> [{kind, pos, size, basis?}] (v2 range),
##      or the v1 range_objects.gd MultiMesh buckets (the v1 default) - the object of a matching
##      kind whose overpressure is closest to the spec's (the town: the densest cluster of houses);
##   4. the analytic ring position (ground range of the spec's overpressure at the spec's bearing).
## An anchor is {name, pos (world, on the ground), size, kind, psi, basis, source}.
## The town also has a group centroid and group_r (the radius including the outermost building).
##
## Every ground camera is checked against the range objects: it stands outside their footprints and
## sees its subject (and, for the views that frame it, the burst) without another object in the
## way; otherwise it is nudged around the subject until it does (VideoCameras.clear_spot).

## Views handled by VideoDirector (the director angles cine and side stay in PlayerCamera; low and
## orbit are age-driven shots here: PlayerCamera's static low angle looked at the sky over the early
## fireball and its orbit ran on wall-clock time, review c2 stills).
const GROUND_VIEWS := ["fireball", "house", "house_front", "street", "window", "town", "target", "glass", "bridge", "rail",
	"airfield", "tower", "map", "low", "orbit"]
const DIRECTOR_VIEWS := {"cine": 1, "side": 2}
const ALL_VIEWS := ["bunker", "zoom", "fireball", "house", "house_front", "street", "window", "town", "target", "glass",
	"bridge", "rail", "airfield", "tower", "map", "cine", "side", "low", "orbit", "split"]

## psi: preferred station overpressure; types: object kinds, most preferred first (substring match
## on the range's kind names); phi: preferred bearing (deg) from the ground-zero -> observer line.
## (glass: ~1.8 psi breaks every pane, 0.5-1.3 psi, while a brick house stands, 3+ psi)
const ANCHOR_SPECS := {
	"house": {"psi": 4.5, "types": ["frame_house", "wood_house", "house"], "phi": 72.0},
	"town": {"psi": 3.0, "types": ["frame_house", "wood_house", "brick_house", "house"], "phi": 72.0, "cluster": true},
	"target": {"psi": 15.0, "types": ["truck", "car_", "tank", "bunker"], "phi": 72.0},
	"glass": {"psi": 1.8, "types": ["brick_house", "frame_house", "wood_house", "house"], "phi": 72.0},
	"bridge": {"psi": 14.0, "types": ["bridge"], "phi": 90.0},
	"rail": {"psi": 7.5, "types": ["loco_steam", "rail_wagon", "railcar", "locomotive", "track"], "phi": 50.0},
	"airfield": {"psi": 2.5, "types": ["aircraft", "hangar"], "phi": 100.0},
	"tower": {"psi": 5.0, "types": ["water_tower", "tower", "mast"], "phi": 150.0},
}

## Framing of each ground view. mode: behind = ground zero beyond the subject (the front comes
## toward the camera through the subject, the fireball and cloud above it); front = the lit facade
## with ground zero behind the camera (the Doom Town films); facade = the windows of the facade that
## faces ground zero, from a 3/4 angle close by; side = the front crosses the frame; fireball =
## close camera on the burst; map = elevated drone over the damage zones. dist: camera distance
## from the subject (m, at least size * dist_size; target: a fraction of its ground range); h:
## camera height above the ground (m); side: lateral offset (x dist); fov: horizontal field of view
## (deg), fov_max: the widest lens (vertical lens shift before any wider); follow: tilt up to the
## cloud after the front has passed; corners: optional fixed overlay corners {countdown, timecode};
## subject_first: the subject large in the lower third, the fireball top not a framing constraint
## (target: a protected camera 42 m behind the vehicle with a 45 degree lens, review c2 #4: at 228 m
## with 80 degrees the tank was ~10 px tall in a frame of sky).
const VIEW_SPECS := {
	"house": {"anchor": "house", "mode": "behind", "dist": 34.0, "dist_size": 4.5, "h": 1.9, "side": 0.42, "fov": 74.0, "fov_max": 80.0, "follow": true},
	"house_front": {"anchor": "house", "mode": "front", "dist": 24.0, "dist_size": 2.45, "h": 1.8, "side": 0.30, "fov": 54.0, "follow": false},
	"street": {"anchor": "house", "mode": "front", "dist": 23.0, "dist_size": 2.30, "h": 4.1, "side": -0.46, "fov": 55.0, "follow": false},
	# Framing for an unknown building. The modelled timber house has a dedicated lens below.
	"window": {"anchor": "house", "mode": "front", "dist": 19.0, "dist_size": 2.45, "h": 3.8, "side": 0.30, "fov": 52.0, "follow": false},
	"town": {"anchor": "town", "mode": "behind", "dist": 60.0, "dist_size": 0.0, "h": 8.0, "side": 0.30, "fov": 66.0, "fov_max": 80.0, "follow": true, "group": true},
	"target": {"anchor": "target", "mode": "behind", "dist": 42.0, "dist_size": 0.0, "h": 1.6, "side": 0.22, "fov": 45.0, "fov_max": 50.0, "follow": true, "subject_first": true},
	"glass": {"anchor": "glass", "mode": "facade", "dist": 17.0, "dist_size": 2.3, "h": 1.7, "side": 0.0, "fov": 64.0, "follow": false},
	"bridge": {"anchor": "bridge", "mode": "side", "dist": 110.0, "dist_size": 3.0, "h": 4.0, "side": 0.0, "fov": 60.0, "follow": true},
	"rail": {"anchor": "rail", "mode": "side", "dist": 75.0, "dist_size": 4.0, "h": 2.5, "side": 0.0, "fov": 62.0, "follow": true},
	"airfield": {"anchor": "airfield", "mode": "side", "dist": 150.0, "dist_size": 3.0, "h": 4.0, "side": 0.0, "fov": 62.0, "follow": true},
	"tower": {"anchor": "tower", "mode": "behind", "dist": 70.0, "dist_size": 6.0, "h": 2.5, "side": 0.30, "fov": 74.0, "fov_max": 80.0, "follow": true},
	"fireball": {"anchor": "", "mode": "fireball", "dist": 0.0, "dist_size": 0.0, "h": 2.0, "side": 0.0, "fov": 40.0, "follow": false},
	"map": {"anchor": "", "mode": "map", "dist": 0.0, "dist_size": 0.0, "h": 0.0, "side": 0.0, "fov": 60.0, "follow": false},
	"low": {"anchor": "", "mode": "low", "dist": 0.0, "dist_size": 0.0, "h": 4.0, "side": 0.0, "fov": 60.0, "follow": false},
	"orbit": {"anchor": "", "mode": "orbit", "dist": 0.0, "dist_size": 0.0, "h": 0.0, "side": 0.0, "fov": 60.0, "follow": false},
}

## Object heights (m) for the line-of-sight checks (v1 range kinds; others default to 6 m).
const KIND_H := {"wood_house": 7.5, "brick_house": 9.0, "tree": 12.0, "juniper": 3.0, "car": 1.6, "truck": 3.2,
	"tank": 2.8, "tower": 40.0, "mast": 36.0, "pole": 9.0, "wire": 0.0, "bridge": 11.0, "bunker": 3.0,
	"hangar": 14.0, "aircraft": 5.0, "railcar": 4.5, "track": 0.0}
## Half extents (x, z) of the house models (range_objects.gd _build_wood / _build_brick).
const HOUSE_HALF := {"wood_house": Vector2(4.0, 3.0), "brick_house": Vector2(5.0, 4.0)}
## kinds that do not count as obstacles (thin or flat)
const NOT_SOLID := ["wire", "track", "pole"]

## Radius (m) of a "town": the houses, vehicles and sheds of one range station around the anchor.
const TOWN_R := 120.0

## Hook for the range (or tests): Callable(ctx: Dictionary) -> Dictionary name -> anchor.
static var provider := Callable()


static func is_ground_view(v: String) -> bool:
	return v in GROUND_VIEWS


static func is_known_view(v: String) -> bool:
	return v in ALL_VIEWS


## Views filmed by a camera (camera exposure model, no eye effects): the ground views, the fireball
## camera, the map and the split panels. The bunker, the binoculars and the v1 director angles keep
## the observer's eye.
static func is_camera_view(v: String) -> bool:
	return v in GROUND_VIEWS or v == "split"


static func burst_point(prof: ExplosionProfile, gz: Vector3) -> Vector3:
	return gz + Vector3(0.0, maxf(prof.hob, 0.0), 0.0)


static func _horiz(v: Vector3) -> Vector3:
	var h := Vector3(v.x, 0.0, v.z)
	return h.normalized() if h.length_squared() > 1e-8 else Vector3(0.0, 0.0, 1.0)


static func _ground(xz: Vector3, h: float) -> Vector3:
	return Vector3(xz.x, TerrainMath.height(xz.x, xz.z) + h, xz.z)


## Unit direction from ground zero toward the observer, rotated by phi degrees about the vertical.
static func _bearing(gz: Vector3, observer: Vector3, phi_deg: float) -> Vector3:
	var u := _horiz(observer - gz)
	return u.rotated(Vector3.UP, deg_to_rad(phi_deg))


# ================================================================ anchors

## Anchors of every spec for this launch. ctx needs prof, gz, observer, humidity and optionally
## range (the range module node).
static func collect_anchors(ctx: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	if provider.is_valid():
		var pv: Variant = provider.call(ctx)
		if pv is Dictionary:
			out = (pv as Dictionary).duplicate(true)
	var rn: Node = ctx.get("range") as Node
	if out.is_empty() and rn != null and is_instance_valid(rn) and rn.has_method("video_anchors"):
		var rv: Variant = rn.call("video_anchors")
		if rv is Dictionary:
			out = (rv as Dictionary).duplicate(true)
	var objs: Array = ctx.get("objects", []) if ctx.has("objects") else objects_from_range(rn)
	# Resolve each family only once, keeping the original layout order for ties.
	# Most of a large town consists of small props with no associated camera.
	var by_kind := {}
	var candidates := {}
	for name: String in ANCHOR_SPECS:
		candidates[name] = []
	for o: Array in objs:
		var kind := String(o[0])
		if not by_kind.has(kind):
			var matches := []
			for name: String in ANCHOR_SPECS:
				if not out.has(name) and _type_rank(kind, ANCHOR_SPECS[name]["types"]) >= 0:
					matches.append(name)
			by_kind[kind] = matches
		for name: String in by_kind[kind]:
			(candidates[name] as Array).append(o)
	for name: String in ANCHOR_SPECS:
		if out.has(name):
			continue
		var spec: Dictionary = ANCHOR_SPECS[name]
		var an := _pick(name, spec, candidates[name], objs, ctx)
		if an.is_empty():
			an = analytic_anchor(name, spec, ctx)
		if not an.is_empty():
			out[name] = an
	return out


## The first four fields also work with the original range. Keep a reference to the immutable
## placement record at index 4 for the local AABB, variant, stable id and animation times.
static func objects_from_range(rn: Node) -> Array:
	var out: Array = []
	if rn == null or not is_instance_valid(rn):
		return out
	if rn.has_method("video_objects"):
		var v: Variant = rn.call("video_objects")
		if v is Array:
			for o: Variant in v:
				if o is Dictionary:
					var od: Dictionary = o
					var b: Basis = od.get("basis", Basis.IDENTITY) if od.get("basis") is Basis else Basis(Vector3.UP, float(od.get("yaw", 0.0)))
					out.append([String(od.get("kind", "")), od.get("pos", Vector3.ZERO) as Vector3, float(od.get("size", 5.0)), b, od])
			return out
	# v1 default: scripts/world/range_objects.gd keeps its instance transforms per bucket
	var bk: Variant = rn.get("_buckets")
	var sc: Script = rn.get_script() as Script
	if not (bk is Dictionary) or sc == null:
		return out
	var consts := sc.get_script_constant_map()
	var names: Array = consts.get("TYPE_NAMES", [])
	var foot: Array = consts.get("FOOT", [])
	for key: Variant in bk:
		var b: Dictionary = (bk as Dictionary)[key]
		var t := int(b.get("type", -1))
		if t < 0 or t >= names.size():
			continue
		var kind := String(names[t])
		var fs := float(foot[t]) if t < foot.size() else 5.0
		for xf: Variant in b.get("xf", []):
			if xf is Transform3D:
				var tx: Transform3D = xf
				out.append([kind, tx.origin, maxf(fs * tx.basis.get_scale().x, 1.0), tx.basis])
	return out


static func _type_rank(kind: String, types: Array) -> int:
	for i in types.size():
		if kind == String(types[i]) or kind.contains(String(types[i])):
			return i
	return -1


## Peak overpressure (psi) on the ground at an object (v2: overpressure_at, real burst height).
static func _psi_at(prof: ExplosionProfile, gz: Vector3, pos: Vector3) -> float:
	return DamageZones.overpressure(prof, Vector2(pos.x - gz.x, pos.z - gz.z).length())


static func _is_house(kind: String) -> bool:
	return kind.contains("house")


static func _pick(name: String, spec: Dictionary, candidates: Array, objs: Array, ctx: Dictionary) -> Dictionary:
	var prof: ExplosionProfile = ctx["prof"]
	var gz: Vector3 = ctx["gz"]
	var obs: Vector3 = ctx.get("observer", Vector3.ZERO)
	var types: Array = spec.get("types", [])
	var want := float(spec.get("psi", 5.0))
	var cluster := bool(spec.get("cluster", false))
	var u_obs := _horiz(obs - gz)
	var phi_w := deg_to_rad(float(spec.get("phi", 72.0)))
	var fb_ground := DamageZones.ground_range(prof.r_fb_max, prof.hob) if prof.nuclear else 0.0
	var keep_out := maxf(maxf(fb_ground * 1.2, prof.crater_r * 1.6), 5.0)
	var houses := {}
	var sun: Vector3 = ctx.get("sun_dir", Vector3.UP)
	if cluster:
		for o: Array in candidates:
			var p: Vector3 = o[1]
			var cell := Vector2i(floori(p.x / TOWN_R), floori(p.z / TOWN_R))
			if not houses.has(cell):
				houses[cell] = []
			(houses[cell] as Array).append(p)
	var best: Array = []
	var best_s := INF
	var best_n := 0
	for o: Array in candidates:
		var meta: Dictionary = o[4] if o.size() > 4 else {}
		# The range marks a single dressed porch lot. The street monitor, close-up and
		# reverse angle must still be filming that same lot when the player cuts between them.
		if name == "house" and bool(meta.get("hero", false)) and _is_house(String(o[0])):
			best = o
			break
		var rank := _type_rank(String(o[0]), types)
		if rank < 0:
			continue
		var pos: Vector3 = o[1]
		var rg := Vector2(pos.x - gz.x, pos.z - gz.z).length()
		if rg < keep_out:
			continue
		var psi := _psi_at(prof, gz, pos)
		if psi <= 0.0 or not is_finite(psi):
			continue
		var phi := acos(clampf(_horiz(pos - gz).dot(u_obs), -1.0, 1.0))
		var s := absf(log(psi / want)) + 0.3 * rank + 0.12 * absf(phi - phi_w)
		if name == "glass":
			# Put the glint on the window and keep the sun behind the photographer.
			var front := _horiz((o[3] as Basis).z)
			var incoming := _horiz(gz - pos)
			s -= 0.30 * absf(front.dot(incoming))
			if sun.y > 0.0:
				s -= 0.55 * incoming.dot(sun)
		var n := 0
		if cluster:
			# the town: the densest cluster of houses (count within TOWN_R) wins over a lone house
			var cell := Vector2i(floori(pos.x / TOWN_R), floori(pos.z / TOWN_R))
			for dx in range(-1, 2):
				for dz in range(-1, 2):
					for q: Vector3 in houses.get(cell + Vector2i(dx, dz), []):
						if Vector2(q.x - pos.x, q.z - pos.z).length_squared() <= TOWN_R * TOWN_R:
							n += 1
			s -= 0.35 * float(n)
		if s < best_s:
			best_s = s
			best = o
			best_n = n
	if best.is_empty():
		return {}
	var p: Vector3 = best[1]
	# Only the wide town shot uses a group. Include vehicles and sheds near its centre.
	var acc := Vector3.ZERO
	var n2 := 0
	var members: Array = []
	for o2: Array in (objs if cluster else []):
		var kind2 := String(o2[0])
		if kind2 in ["wire", "track", "juniper", "tree", "pole"]:
			continue
		var q2: Vector3 = o2[1]
		if Vector2(q2.x - p.x, q2.z - p.z).length_squared() <= TOWN_R * TOWN_R:
			acc += q2
			n2 += 1
			members.append(o2)
	var group: Vector3 = acc / float(n2) if n2 > 0 else p
	var ext := float(best[2])
	for m: Array in members:
		var q3: Vector3 = m[1]
		ext = maxf(ext, Vector2(q3.x - group.x, q3.z - group.z).length() + float(m[2]))
	var anchor := {"name": name, "pos": p, "size": float(best[2]), "kind": String(best[0]), "psi": _psi_at(prof, gz, p),
		"group": group, "group_r": ext, "group_n": n2, "cluster_n": best_n,
		"basis": best[3] if best.size() > 3 else Basis.IDENTITY, "source": "range"}
	if best.size() > 4:
		var record: Dictionary = best[4]
		anchor["object_id"] = int(record.get("source", -1))
		for key: String in ["height", "aabb", "arrival", "settle_s", "hero", "variant"]:
			if record.has(key):
				anchor[key] = record[key]
	return anchor


## Fallback without range objects: the spec's overpressure ring at the spec's bearing.
static func analytic_anchor(name: String, spec: Dictionary, ctx: Dictionary) -> Dictionary:
	var prof: ExplosionProfile = ctx["prof"]
	var gz: Vector3 = ctx["gz"]
	var obs: Vector3 = ctx.get("observer", Vector3.ZERO)
	var want := float(spec.get("psi", 5.0))
	var r := DamageZones.radius_for(prof, want)
	var fb_ground := DamageZones.ground_range(prof.r_fb_max, prof.hob) if prof.nuclear else 0.0
	r = maxf(r, maxf(maxf(fb_ground * 1.3, prof.crater_r * 2.0), 30.0))
	var dir := _bearing(gz, obs, float(spec.get("phi", 72.0)))
	var p := _ground(gz + dir * r, 0.0)
	return {"name": name, "pos": p, "size": 7.0, "kind": "", "psi": _psi_at(prof, gz, p), "group": p,
		"group_r": 40.0, "group_n": 0, "cluster_n": 0, "basis": Basis(Vector3.UP, atan2(-dir.x, -dir.z)), "source": "analytic"}


# ================================================================ clearance

static func _kind_h(kind: String) -> float:
	for k: String in KIND_H:
		if kind == k or kind.contains(k):
			return float(KIND_H[k])
	return 6.0


## True when cam stands outside every object footprint (plus a margin).
static func footprint_clear(cam: Vector3, objs: Array, margin: float = 1.5) -> bool:
	for o: Array in objs:
		if String(o[0]) in NOT_SOLID:
			continue
		var q: Vector3 = o[1]
		var r := float(o[2]) + margin
		if absf(q.x - cam.x) < r and absf(q.z - cam.z) < r and Vector2(q.x - cam.x, q.z - cam.z).length_squared() < r * r:
			if o.size() > 4 and (o[4] as Dictionary).has("aabb"):
				var box: AABB = o[4]["aabb"]
				var local := (o[3] as Basis).inverse() * (cam - q)
				if box.grow(margin).has_point(local):
					return false
				continue
			if cam.y - q.y < _kind_h(String(o[0])) + 2.0:
				return false
	return true


## True when the segment a -> b passes no object (a vertical cylinder: footprint radius x 0.8,
## height by kind), except those within `skip_r` of `skip` (the subject itself) and beyond `max_d`
## from a (far objects are a few pixels).
static func los_clear(a: Vector3, b: Vector3, objs: Array, skip: Vector3, skip_r: float, max_d: float = 1.0e9) -> bool:
	var d := b - a
	var dh := Vector2(d.x, d.z)
	var len2 := dh.length_squared()
	if len2 < 1.0e-6:
		return true
	var len_h := sqrt(len2)
	for o: Array in objs:
		var kind := String(o[0])
		if kind in NOT_SOLID:
			continue
		var q: Vector3 = o[1]
		if Vector2(q.x - skip.x, q.z - skip.z).length() < skip_r:
			continue
		var rel := Vector2(q.x - a.x, q.z - a.z)
		var t := clampf(rel.dot(dh) / len2, 0.0, 1.0)
		if t * len_h > max_d or t <= 0.0:
			continue
		var r := float(o[2]) * 0.8
		var off2 := (rel - dh * t).length_squared()
		if o.size() > 4 and (o[4] as Dictionary).has("aabb"):
			if off2 > float(o[2]) * float(o[2]):
				continue
			var inv := (o[3] as Basis).inverse()
			var box: AABB = o[4]["aabb"]
			if box.intersects_segment(inv * (a - q), inv * (b - q)) != null:
				return false
			continue
		if off2 < r * r and a.y + d.y * t < q.y + _kind_h(kind):
			return false
	return true


## A camera spot near `cam` that stands clear of the range objects and sees `look` (and `far`, the
## burst, within 400 m of the camera when given) past them: the spot itself if it is clear,
## otherwise the first clear one rotated around `pivot` by +-8 .. +-56 degrees, then raised, then
## moved in / out (0.7x, 1.4x the distance).
## Returns [position, nudge_deg, clear].
static func clear_spot(cam: Vector3, pivot: Vector3, look: Vector3, far: Variant, objs: Array, skip_r: float,
		fixed_range: bool = false) -> Array:
	if objs.is_empty():
		return [cam, 0.0, true]
	# All rotated candidates lie inside this disc and all lines to the far subject
	# only test the first 400 m. Never revisit thousands of irrelevant props on
	# every nudge of a camera in the middle of a street.
	var dist := Vector2(cam.x - pivot.x, cam.z - pivot.z).length()
	var near := maxf(dist - 403.0, 0.0) if fixed_range else 0.0
	var sweep := dist * (1.0 if fixed_range else 1.4) + (400.0 if far != null else 0.0) + 3.0
	var local := []
	for o: Array in objs:
		if String(o[0]) in NOT_SOLID:
			continue
		var q: Vector3 = o[1]
		var off2 := Vector2(q.x - pivot.x, q.z - pivot.z).length_squared()
		var inner := maxf(near - float(o[2]), 0.0)
		var outer := sweep + float(o[2])
		if off2 >= inner * inner and off2 <= outer * outer:
			local.append(o)
	if local.is_empty():
		return [cam, 0.0, true]
	var h := cam.y - TerrainMath.height(cam.x, cam.z)
	var scales := [1.0] if fixed_range else [1.0, 0.7, 1.4]
	# In a dense block another building can hide the entire distant horizon.
	# Preserve a clear view of the principal subject in that case.
	for background: Variant in ([far, null] if far != null else [null]):
		for sc: float in scales:
			for dh: float in [0.0, 1.5, 4.0, 8.0]:
				var r := _clear_ring(cam, pivot, look, background, local, skip_r, h + dh, sc, fixed_range)
				if not r.is_empty():
					return r
	return [cam, 0.0, false]


static func _clear_ring(cam: Vector3, pivot: Vector3, look: Vector3, far: Variant, objs: Array, skip_r: float, h: float,
		sc: float, fixed_range: bool) -> Array:
	for deg: float in [0.0, 8.0, -8.0, 16.0, -16.0, 24.0, -24.0, 32.0, -32.0, 40.0, -40.0, 48.0, -48.0, 56.0, -56.0]:
		var off := Vector3(cam.x - pivot.x, 0.0, cam.z - pivot.z).rotated(Vector3.UP, deg_to_rad(deg)) * sc
		var c := _ground(pivot + off, h)
		if not footprint_clear(c, objs):
			continue
		if not los_clear(c, look, objs, pivot, skip_r, 400.0 if fixed_range else 1.0e9):
			continue
		# (the burst: objects near ground zero are part of the scene, only the camera's surroundings count)
		if far != null and not los_clear(c, far as Vector3, objs, pivot, skip_r, minf(400.0, 0.8 * c.distance_to(far as Vector3))):
			continue
		return [c, deg, true]
	return []


# ================================================================ shots (static part of a view)

## Builds the static part of a ground / fireball / zoom / map view for this launch: camera
## position, initial aim, field of view, lens shift, and the local physics (front arrival,
## overpressure) for the shake. ctx: prof, gz, observer, humidity, anchors, aspect, hold_t
## (slow-motion window end or 0), objects (range objects, for the clearance).
static func build_shot(view: String, ctx: Dictionary) -> Dictionary:
	var prof: ExplosionProfile = ctx["prof"]
	var gz: Vector3 = ctx["gz"]
	var obs: Vector3 = ctx.get("observer", Vector3.ZERO)
	var aspect := float(ctx.get("aspect", 16.0 / 9.0))
	var objs: Array = ctx.get("objects", [])
	var burst := burst_point(prof, gz)
	var shot := {"view": view, "mode": "", "cam": Vector3.ZERO, "yaw0": 0.0, "pitch0": 0.0, "fov": 60.0,
		"shift": 0.0, "follow": false, "fov_min": 1.0, "fov_max": 100.0, "seed": float(hash(view) % 997),
		"clear": true, "nudge": 0.0}
	if view == "zoom":
		shot["mode"] = "frame"
		shot["cam"] = obs + PlayerCamera.EMBRASURE_EYE
		shot["fov_min"] = 1.0
		shot["fov_max"] = 58.0
		shot["shake"] = false
	elif VIEW_SPECS.has(view):
		var spec: Dictionary = VIEW_SPECS[view]
		var mode := String(spec["mode"])
		shot["mode"] = mode
		shot["follow"] = bool(spec.get("follow", false))
		shot["fov"] = float(spec["fov"])
		if spec.has("corners"):
			shot["corners"] = spec["corners"]
		if mode == "fireball":
			# a protected camera a few maximum fireball radii away on the observer side (like the
			# rapatronic cameras): fixed lens over the slow-motion window, then it widens with the cloud
			var r_fb := maxf(prof.r_fb_max, 1.0)
			var d := maxf(9.0 * r_fb, 260.0) if prof.nuclear else maxf(14.0 * r_fb, 120.0)
			d = minf(d, maxf(Vector2(gz.x - obs.x, gz.z - obs.z).length() * 0.7, 60.0))
			var sk := skirt_final(prof)
			if sk.y >= SKIRT_DENS:
				d = maxf(d, sk.x * 1.30 + sk.z * 2.0)
			var dir := _bearing(gz, obs, 14.0)
			var eye := _ground(gz + dir * d, maxf(float(spec["h"]), minf(0.055 * d, 40.0)))
			var spot := clear_spot(eye, gz, burst + Vector3.UP * r_fb * 0.40, null, objs, 0.0, true)
			shot["cam"] = spot[0]
			shot["nudge"] = spot[1]
			shot["clear"] = spot[2]
			shot["mode"] = "frame"
			shot["shake"] = false
			shot["fov_min"] = 1.0
			shot["fov_max"] = 100.0
		elif mode == "map":
			_build_map(shot, ctx)
		elif mode == "low" or mode == "orbit":
			# director angles: a low camera on the ground and a drone circling ground zero (0.08 rad
			# per second of age), both outside the dust wall, framing the cloud
			var skf := skirt_final(prof)
			var r_out := maxf(maxf(prof.cap_r * 2.2, 2000.0) if prof.nuclear else maxf(prof.cap_r * 2.2, 300.0),
				skf.x * 1.3 + 2.5 * skf.z if skf.y >= 0.3 else 0.0)
			var dir := _bearing(gz, obs, -40.0 if mode == "low" else 0.0)
			if mode == "low":
				shot["cam"] = _ground(gz + dir * r_out, float(spec["h"]))
			else:
				r_out = maxf(r_out, maxf(prof.cap_r * 3.5, 1500.0 if prof.nuclear else 200.0))
				shot["orbit_r"] = r_out
				shot["orbit_h"] = maxf(prof.cloud_top * 0.25, 200.0 if prof.nuclear else 40.0)
				shot["orbit_a0"] = atan2(dir.x, dir.z)
				shot["cam"] = orbit_cam(shot, gz, 0.0)
				shot["shake"] = false
			shot["fov_min"] = 20.0
			shot["fov_max"] = 90.0
		else:
			_build_ground(shot, spec, ctx, objs, burst, aspect)
	else:
		return {}
	var cam_pos: Vector3 = shot["cam"]
	var ps := DamageZones.point_state(prof, gz, cam_pos, float(ctx.get("humidity", Game.humidity)))
	shot["t_arr"] = float(ps["t_blast"])
	shot["t_seis"] = float(ps["t_seismic"])
	shot["p"] = float(ps["p"])
	shot["state"] = ps
	if view == "street":
		shot["shake"] = false
	elif bool(ctx.get("continuous", false)):
		shot["follow"] = false
	elif String(shot["mode"]) in ["behind", "front", "facade", "side"]:
		_dust_cut(shot, ctx, objs)
	if not shot.has("shake"):
		shot["shake"] = String(shot["mode"]) != "map"
	return shot


## Elevated drone over the damage zones: 38 degrees down from the observer's side, far enough
## (2.3x the outermost ring) that the rings read as circles; a fixed camera, tilted up a little
## as the cloud rises so ground zero stays in the lower half.
static func _build_map(shot: Dictionary, ctx: Dictionary) -> void:
	var prof: ExplosionProfile = ctx["prof"]
	var gz: Vector3 = ctx["gz"]
	var obs: Vector3 = ctx.get("observer", Vector3.ZERO)
	var aspect := float(ctx.get("aspect", 16.0 / 9.0))
	var r_out := 0.0
	for z: Dictionary in ctx.get("zones", DamageZones.compute(prof, float(ctx.get("humidity", Game.humidity)))):
		r_out = maxf(r_out, float(z["r"]))
	r_out = maxf(r_out, maxf(prof.r_fb_max * 2.0, 60.0))
	var el := deg_to_rad(38.0)
	var dist := 2.3 * r_out
	var dir := _bearing(gz, obs, -25.0)
	var cam := gz + dir * (dist * cos(el)) + Vector3(0.0, dist * sin(el), 0.0)
	cam.y = maxf(cam.y, TerrainMath.height(cam.x, cam.z) + 30.0)
	shot["cam"] = cam
	shot["mode"] = "map"
	shot["r_out"] = r_out
	# the outermost ring spans ~70 % of the frame width; ground zero a little above the centre (the
	# near side of the rings comes closer to the camera and reaches lower in the frame)
	var hf := 2.0 * atan(r_out / (dist * 0.70))
	shot["fov"] = clampf(rad_to_deg(hf), 20.0, 90.0)
	shot["yaw0"] = _yaw_of(gz - cam)
	shot["pitch0"] = _elev(cam, gz) - _vfov(float(shot["fov"]), aspect) * 0.10


## Upper floor of the same model filmed by the street monitor. The frame house
## generator publishes the transform at the centre of its footprint. The two
## outside openings in tools/rangegen/families/doomtown/frame_house.py are
## 1.22 × 1.27 units. Keep the glass and the leading edges of both shutters
## in the shot. A blocked or unfamiliar lot retains the wider facade view.
static func _upper_window(shot: Dictionary, an: Dictionary, objs: Array, aspect: float) -> bool:
	var model := String(an.get("variant", ""))
	var cue := float(an.get("arrival", -1.0))
	if model not in ["frame_house_v0", "frame_house_v1", "frame_house_v2", "frame_house_v3"] or not an.has("object_id") or cue < 0.0 or not is_finite(cue):
		return false
	var origin: Vector3 = an["pos"]
	var basis: Basis = an["basis"]
	var mirror := -1.0 if model == "frame_house_v3" else 1.0
	for x: float in [2.47, -3.0]:
		var centre := origin + basis * Vector3(x * mirror, 4.445, 3.685)
		var eye_offset := basis * Vector3(signf(x) * 2.25 * mirror, 0.0, 3.565)
		for distance: float in [1.0, 1.35, 1.75]:
			var eye := centre + eye_offset * distance - Vector3.UP * 0.405
			if eye.y <= TerrainMath.height(eye.x, eye.z) + 0.65 or not footprint_clear(eye, objs, 1.05):
				continue
			if not los_clear(eye, centre, objs, origin, 0.1):
				continue
			var corners := []
			for dx: float in [-0.61, 0.61]:
				for dy: float in [-0.635, 0.635]:
					corners.append(centre + basis * Vector3(dx, dy, 0.0))
			var lens := rad_to_deg(2.0 * atan(maxf(1.22, aspect * 1.27) / (1.36 * eye.distance_to(centre))))
			# As the sash falls, tilt and open the lens in place. Include the
			# sill and the porch floor without leaving this side of the house.
			var high := _elev(eye, centre + Vector3.UP * 0.635)
			var low := _elev(eye, Vector3(centre.x, origin.y + 0.35, centre.z))
			var open_lens := rad_to_deg(2.0 * atan(tan((high - low) * 0.56) * aspect))
			shot.merge({"mode": "window", "cam": eye, "anchor": an, "follow": true,
				"subject": centre - Vector3.UP * 0.635, "subject_h": 1.27, "subject_r": 0.61,
				"opening": corners, "t_sub": cue, "settle": cue + maxf(float(an.get("settle_s", 4.5)), 4.5),
				"yaw0": _yaw_of(centre - eye), "pitch0": _elev(eye, centre), "fov": lens,
				"open_pitch": (high + low) * 0.5, "open_fov": maxf(lens, open_lens)}, true)
			return true
	return false


static func _build_ground(shot: Dictionary, spec: Dictionary, ctx: Dictionary, objs: Array, burst: Vector3, aspect: float) -> void:
	var prof: ExplosionProfile = ctx["prof"]
	var gz: Vector3 = ctx["gz"]
	var obs: Vector3 = ctx.get("observer", Vector3.ZERO)
	var mode := String(spec["mode"])
	var anchors: Dictionary = ctx.get("anchors", {})
	var an: Dictionary = anchors.get(String(spec["anchor"]), {})
	if an.is_empty():
		an = analytic_anchor(String(spec["anchor"]), ANCHOR_SPECS.get(String(spec["anchor"]), {}), ctx)
	if String(shot["view"]) == "window" and _upper_window(shot, an, objs, aspect):
		return
	var grp := bool(spec.get("group", false))
	var a: Vector3 = an["group"] if grp else an["pos"]
	var size := float(an.get("size", 7.0))
	var u_out := _horiz(a - gz)
	# lateral axis on the observer's side of the radial line (open ground toward the bunker)
	var u_t := Vector3(-u_out.z, 0.0, u_out.x)
	if u_t.dot(_horiz(obs - a)) < 0.0:
		u_t = -u_t
	var d := maxf(float(spec["dist"]), size * float(spec.get("dist_size", 0.0)))
	var ra := Vector2(a.x - gz.x, a.z - gz.z).length()
	if spec.has("dist_range"):
		# (target) far enough out that the camera is not inside the dust sheet with its subject and
		# an 80 degree lens can hold the vehicles and the fireball
		d = clampf(maxf(d, ra * float(spec["dist_range"])), float(spec["dist"]), float(spec.get("dist_max", 300.0)))
	var hfov := float(shot["fov"])
	var h_cam := float(spec["h"])
	var porch_reverse := mode == "behind" and String(shot["view"]) == "house" and bool(an.get("hero", false))
	if porch_reverse:
		# Stand closer to the service line behind the timber house. This
		# raises the crossing wires in the frame and leaves room for the disc.
		d = maxf(26.5, size * 3.25)
		h_cam = 1.65
	# subject height: towers and masts are tall and thin (their footprint says nothing about it)
	var sub_h := float(an.get("height", maxf(size * 0.9, _kind_h(String(an.get("kind", ""))) if String(an.get("kind", "")) != "" else 0.0)))
	if bool(spec.get("subject_first", false)):
		# Size the shot from the actual height of this particular vehicle. A parked
		# car should fill the same part of the frame as a taller truck.
		d = minf(d, maxf(2.0 * size, sub_h / (0.25 * tan(_vfov(hfov, aspect) * 0.5))))
	var skip_r := size + 1.0
	if grp:
		# the town: frame the group's real extent with the lens (it spans ~70 % of the width)
		var ext := maxf(float(an.get("group_r", 40.0)), 20.0)
		d = maxf(d, ext / tan(deg_to_rad(hfov) * 0.5 * 0.7) * 0.85)
		d = minf(d, 320.0)
		h_cam = clampf(0.05 * d, 4.0, 12.0)
		sub_h = 7.0
		skip_r = ext + 2.0
	if mode == "front" and not an.has("object_id"):
		# between the subject and ground zero: stay out of the fireball and the crater
		var fb_g := DamageZones.ground_range(prof.r_fb_max, prof.hob) if prof.nuclear else prof.r_fb_max
		var keep := maxf(maxf(fb_g * 1.5, prof.crater_r * 3.0), 6.0)
		d = clampf(ra - keep, size * 1.5, d)
	var sd := d * float(spec.get("side", 0.0))
	var cam := Vector3.ZERO
	var look := Vector3.ZERO
	var a_g := a if an.has("object_id") and not grp else _ground(a, 0.0)
	match mode:
		"behind":
			cam = a + u_out * d + u_t * sd
		"front":
			if an.has("object_id"):
				var front := _horiz((an["basis"] as Basis).z)
				var across := _horiz((an["basis"] as Basis).x)
				# Look across the porch so posts, eaves and the front wheel of the
				# bicycle separate. Preserve which side of the street we are on.
				var lit: Vector3 = ctx.get("sun_dir", Vector3.UP)
				cam = a + front * d + across * (sd if across.dot(lit) >= 0.0 else -sd)
			else:
				cam = a - u_out * d + u_t * sd
		"facade":
			var fc := _facade(an, gz, ctx.get("sun_dir", Vector3.UP))
			var n: Vector3 = fc[1]
			a_g = fc[0] if an.has("object_id") else _ground(fc[0], 0.0)
			# 3/4 view: 38 degrees off the facade normal, on the observer's side
			var off := n.rotated(Vector3.UP, deg_to_rad(38.0))
			if off.dot(_horiz(obs - a)) < n.rotated(Vector3.UP, deg_to_rad(-38.0)).dot(_horiz(obs - a)):
				off = n.rotated(Vector3.UP, deg_to_rad(-38.0))
			cam = fc[0] + off * d
			sub_h = 4.5
			skip_r = size + 1.0
		_:
			cam = a + u_t * d + u_out * (d * 0.12)
	cam = _ground(cam, h_cam)
	# clear of the other objects, with a free line of sight to the subject (and the burst)
	var look_pt := a_g + Vector3(0.0, sub_h * 0.5, 0.0)
	var far: Variant = burst + Vector3(0.0, maxf(prof.r_fb_max, 8.0), 0.0) if mode == "behind" and not bool(spec.get("subject_first", false)) else null
	var cs := clear_spot(cam, a_g, look_pt, far, objs, skip_r)
	cam = cs[0]
	shot["nudge"] = cs[1]
	shot["clear"] = cs[2]
	shot["subject"] = a_g
	shot["subject_h"] = sub_h
	shot["subject_r"] = maxf(size, float(an.get("group_r", size))) if grp else size
	shot["anchor"] = an
	var subject_clock := float(an.get("arrival", -1.0))
	if subject_clock < 0.0 or not is_finite(subject_clock) or grp:
		subject_clock = DamageZones.front_time(prof, ra)
	shot["t_sub"] = subject_clock
	shot["settle"] = subject_clock + maxf(float(an.get("settle_s", 4.5)), 4.5)
	var vf := _vfov(hfov, aspect)
	if mode == "behind":
		var fov_max := float(spec.get("fov_max", spec["fov"]))
		var el_base := _elev(cam, a_g)
		var y_s := _yaw_of(look_pt - cam)
		var y_b := _yaw_of(burst - cam)
		if bool(spec.get("subject_first", false)):
			# (target) the vehicle large in the lower third, looking toward ground zero over it: the
			# front comes at the camera through the subject; the fireball above the frame lights it
			var el_sub_top := _elev(cam, a_g + Vector3(0.0, sub_h, 0.0))
			var t_v := minf(tan(vf * 0.5), (tan(el_sub_top) - tan(el_base)) / 0.22)
			hfov = clampf(rad_to_deg(2.0 * atan(t_v * aspect)), 12.0, fov_max)
			t_v = tan(_vfov(hfov, aspect) * 0.5)
			var pitch := el_base - atan(-0.70 * t_v)
			pitch = clampf(pitch, deg_to_rad(-12.0), deg_to_rad(14.0))
			shot["fov"] = hfov
			shot["yaw0"] = y_s
			shot["pitch0"] = pitch
			shot["shift"] = 0.0
			shot["subject_first"] = true
			shot["subject_frac"] = (tan(el_sub_top - pitch) - tan(el_base - pitch)) / (2.0 * t_v)
		else:
			# subject in the lower part of the frame; the top of the fireball (and the head rising
			# from it) up to the moment the front has passed the camera is a hard limit 8 % below
			# the top edge (review c2 #3: the c2 house frames cut the rising ball at the top edge);
			# solved with a vertical lens shift (verticals stay vertical), then tilt (<= 18 degrees),
			# then a wider lens up to fov_max
			var d_cam := Vector2(cam.x - gz.x, cam.z - gz.z).length()
			var t_end := DamageZones.front_time(prof, d_cam) + 1.6
			var top := fireball_top_max(prof, t_end)
			shot["fb_top"] = top
			shot["fb_t_end"] = t_end
			# the subject and the burst both inside the width (aim between their bearings)
			var sep := absf(angle_difference(y_s, y_b))
			var yaw := y_b + angle_difference(y_b, y_s) * 0.5
			# Account for the shorter forward depth of objects off the optical axis.
			var forward := Vector3(-sin(yaw), 0.0, -cos(yaw))
			el_base = atan2(a_g.y - cam.y, (a_g - cam).dot(forward))
			var el_top := atan2(gz.y + top - cam.y, (gz - cam).dot(forward))
			el_top = maxf(el_top, atan2(a_g.y + sub_h - cam.y, (a_g - cam).dot(forward)))
			var h_sep := rad_to_deg(sep / 0.78)
			if h_sep > hfov:
				hfov = minf(h_sep, maxf(fov_max, hfov))
			var top_limit := 0.72 if porch_reverse else Y_TOP_MAX
			var fr := solve_frame(el_base, el_top, hfov, maxf(fov_max, hfov), aspect, deg_to_rad(18.0), 0.6, top_limit)
			shot["fov"] = float(fr["fov"])
			shot["pitch0"] = float(fr["pitch"])
			shot["shift"] = float(fr["shift"])
			shot["frame_ok"] = bool(fr["ok"])
			shot["yaw0"] = yaw
	elif mode == "front" or mode == "facade":
		look = a_g + Vector3(0.0, sub_h * 0.45, 0.0)
		shot["yaw0"] = _yaw_of(look - cam)
		shot["pitch0"] = clampf(_elev(cam, look), deg_to_rad(-20.0), deg_to_rad(30.0))
	else:
		look = a_g - u_out * (d * 0.18) + Vector3(0.0, sub_h * 0.4, 0.0)
		shot["yaw0"] = _yaw_of(look - cam)
		shot["pitch0"] = clampf(_elev(cam, look) + vf * 0.08, deg_to_rad(-20.0), deg_to_rad(30.0))
	shot["cam"] = cam


## Film the same address through the last large debris. When drifting dust will cross the optical
## path, cut *before* the crossing to a closer side angle on the same lot. A distant telephoto
## camera has more dust between it and the subject and cannot resolve a porch after the crossing.
## The wide establishing shot is available only after the local animation and a short pause.
const SKIRT_LEAD := 0.30
const SETTLE_HOLD := 0.75

static func _dust_cut(shot: Dictionary, ctx: Dictionary, objs: Array) -> void:
	var prof: ExplosionProfile = ctx["prof"]
	var gz: Vector3 = ctx["gz"]
	var sk := skirt_final(prof)
	var cam: Vector3 = shot["cam"]
	var rg := Vector2(cam.x - gz.x, cam.z - gz.z).length()
	var cam_h := cam.y - TerrainMath.height(cam.x, cam.z)
	var t_arr := float(shot["t_arr"])
	var t_sk := skirt_arrival(prof, rg, cam_h, t_arr + 60.0) if sk.y >= SKIRT_DENS else 1.0e9
	shot["t_skirt"] = t_sk
	var wall := sk.y >= SKIRT_DENS and rg < sk.x * 1.3 + 0.5 * sk.z + 3.0 * sk.z
	if t_sk > 1.0e8 and not wall:
		return
	var t_sub := float(shot["t_sub"])
	var wide_t := float(shot["settle"]) + SETTLE_HOLD
	var cut_t := wide_t
	if t_sk < wide_t + SKIRT_LEAD:
		# Do not change angles in the middle of the collapse.
		cut_t = maxf(minf(t_sk - SKIRT_LEAD, t_sub - 0.70), 0.05)
	var u := _horiz(cam - gz)
	var g2 := maxf(maxf(sk.x * 1.3 + 0.5 * sk.z + 2.0 * sk.z, sk.x + 60.0), rg + 2.0 * sk.z)
	var cam2 := _ground(gz + u * g2, maxf(6.0, sk.z * 0.42))
	var witness := cut_t < wide_t
	if witness:
		shot["close"] = _close_angle(shot, ctx, objs)
	else:
		# The primary shot stays put until the wide shot when the dust only
		# reaches the far side of the town.
		shot["follow"] = false
	var ps := DamageZones.point_state(prof, gz, cam2, float(ctx.get("humidity", Game.humidity)))
	shot["cut_t"] = cut_t
	shot["wide_t"] = wide_t
	shot["cam2"] = cam2
	shot["witness"] = witness
	shot["t_sub"] = t_sub
	shot["t_arr2"] = float(ps["t_blast"])
	shot["t_seis2"] = float(ps["t_seismic"])
	shot["p2"] = float(ps["p"])


## Short slant path, three-quarter angle, space above the eaves and on both sides for debris.
## Keep the base in frame when the roof drops. The town uses an elevated view along the street.
static func _close_angle(shot: Dictionary, ctx: Dictionary, objs: Array) -> Dictionary:
	var sp: Vector3 = shot["subject"]
	var orig: Vector3 = shot["cam"]
	var gz: Vector3 = ctx["gz"]
	var h := float(shot["subject_h"])
	var r := float(shot["subject_r"])
	var group := String(shot["view"]) == "town"
	var a: Dictionary = shot["anchor"]
	var dir := _horiz(orig - sp)
	var normal := _horiz(sp - gz)
	if a.has("object_id") and String(shot["view"]) in ["house", "house_front"]:
		dir = _horiz((a["basis"] as Basis).z)
	var left := dir.rotated(Vector3.UP, deg_to_rad(38.0))
	var right := dir.rotated(Vector3.UP, deg_to_rad(-38.0))
	var facing := left if left.dot(normal) >= right.dot(normal) else right
	var extent := maxf(maxf(r, h * 1.20), 4.5)
	var distance := extent * (1.78 if group else 2.25)
	var high := maxf(5.5, 0.78 * h) if not group else maxf(24.0, extent * 0.44)
	var porch := a.has("object_id") and String(shot["view"]) in ["house", "house_front"]
	if porch:
		# Use the known clear side of the road. A higher angle reveals the porch
		# steps and the floor of the house between the last pieces of the roof.
		var street := build_shot("street", ctx)
		var offset: Vector3 = street["cam"] - sp
		facing = _horiz(offset)
		distance = Vector2(offset.x, offset.z).length() * 1.04
		high = maxf(high, 6.7)
	var eye := _ground(sp + facing * distance, high)
	var focus := sp + Vector3.UP * h * (0.42 if porch else (0.50 if group else 0.53))
	var clear := clear_spot(eye, sp, focus, null, objs, r + 1.0)
	eye = clear[0]
	var ar := float(ctx.get("aspect", 16.0 / 9.0))
	var half_width := maxf(r * 1.56, h * ar * 0.98)
	half_width = maxf(half_width, 5.0)
	var lens := rad_to_deg(2.0 * atan(half_width / maxf(eye.distance_to(focus), 1.0)))
	return {"xf": Transform3D(Basis.looking_at(focus - eye, Vector3.UP), eye),
		"fov": clampf(lens, 24.0, 95.0), "shift": 0.0, "cut": 1, "clear": bool(clear[2])}


static func _cut_pose(shot: Dictionary, ctx: Dictionary, age: float) -> Dictionary:
	if bool(shot.get("witness", false)) and age < float(shot["wide_t"]):
		return shot["close"]
	var prof: ExplosionProfile = ctx["prof"]
	var gz: Vector3 = ctx["gz"]
	var aspect := float(ctx.get("aspect", 16.0 / 9.0))
	var a := maxf(age, 0.0)
	var cam2: Vector3 = shot["cam2"]
	var now := cloud_extent(prof, a)
	var fr := frame_cloud(prof, gz, cam2, fit_age(a, 0.0), 6.0, 75.0, aspect, now)
	# The wide lens leads the rising cloud. On the tallest takes it can
	# tilt far enough to crop the body that is still in the frame now.
	# Hold the anticipated upper edge and reserve room below the body.
	var vf := _vfov(float(fr["fov"]), aspect)
	var leading_edge := float(fr["pitch"]) + vf * 0.45
	var body := _elev(cam2, gz + Vector3.UP * 0.60 * now.x)
	var needed := minf((leading_edge - body) / 0.82, _vfov(112.0, aspect))
	if needed > vf:
		fr["pitch"] = leading_edge - needed * 0.45
		fr["fov"] = rad_to_deg(2.0 * atan(tan(needed * 0.5) * aspect))
	var sh := shake_at(age, float(shot["t_arr2"]), float(shot["p2"]), float(shot["t_seis2"]), float(shot["seed"]))
	# Preserve the original wide-cut framing of existing offline reels.
	# Interactive and explicitly adjusted takes use the mount directly.
	if not Args.has("motion") and (Game.is_movie or Game.is_test_rig or Args.has("autolaunch")):
		sh *= clampf(float(fr["fov"]) / 60.0, 0.05, 1.0)
	var b2 := Basis.from_euler(Vector3(float(fr["pitch"]) + sh.y, float(fr["yaw"]) + sh.x, sh.z), EULER_ORDER_YXZ)
	return {"xf": Transform3D(b2, cam2), "fov": clampf(float(fr["fov"]), 1.0, 120.0), "shift": 0.0, "cut": 2}


## Final ground radius (m, x), the largest density (y) and height (z, m) of the dust skirt around
## ground zero (ExplosionProfile.skirt_state; the skirt follows the front out to ~3 psi).
static func skirt_final(prof: ExplosionProfile) -> Vector3:
	var r := 0.0
	var dmax := 0.0
	var hmax := 0.0
	for t: float in [maxf(prof.t_fb_max, 0.5) * 2.0, 10.0, 30.0, 60.0, 120.0]:
		var ks := prof.skirt_state(t, 1.0e9)
		r = maxf(r, float(ks["radius"]))
		dmax = maxf(dmax, float(ks["density"]))
		hmax = maxf(hmax, float(ks["height"]))
	return Vector3(r, dmax, hmax)


## The facade of a house that faces ground zero: [centre (on the ground), outward normal].
static func _facade(an: Dictionary, gz: Vector3, sun: Vector3 = Vector3.UP) -> Array:
	var p: Vector3 = an["pos"]
	var b: Basis = an.get("basis", Basis.IDENTITY)
	var half: Vector2 = HOUSE_HALF.get(String(an.get("kind", "")), Vector2(4.5, 3.5))
	var sc := b.get_scale().x
	var to_gz := _horiz(gz - p)
	var best := Vector3.FORWARD
	var best_d := -2.0
	var best_e := half.y
	var box: AABB = an.get("aabb", AABB(Vector3(-half.x, 0.0, -half.y), Vector3(half.x * 2.0, 1.0, half.y * 2.0)))
	for e: Array in [[b.x, box.end.x], [-b.x, -box.position.x], [b.z, box.end.z], [-b.z, -box.position.z]]:
		var n := _horiz(e[0] as Vector3)
		var dd := n.dot(to_gz)
		if sun.y > 0.0 and dd > 0.0:
			dd += 0.5 * n.dot(sun)
		if dd > best_d:
			best_d = dd
			best = n
			best_e = float(e[1])
	return [p + best * (best_e * sc + 0.3), best]


## Highest point (m above ground zero) of the fireball and the head rising from it up to age t_end
## (sampled log-spaced from 0.1 ms).
static func fireball_top_max(prof: ExplosionProfile, t_end: float) -> float:
	var top := maxf(prof.hob, 0.0)
	var t0 := 1.0e-4
	var t1 := maxf(t_end, t0 * 2.0)
	for i in 64:
		var t := t0 * pow(t1 / t0, float(i) / 63.0)
		var fs := prof.fireball_state(t)
		if float(fs["opacity"]) > 0.01:
			top = maxf(top, float(fs["center_y"]) + float(fs["radius"]))
		var hs := prof.head_state(t)
		if float(hs["density"]) > 0.01:
			top = maxf(top, float(hs["center_y"]) + float(hs["half"]))
	return top


## Lens (horizontal deg), tilt and vertical shift that hold a subject base at elevation el_base at
## or above Y_BASE_MIN of the frame (wanted at Y_BASE_WANT, the lower third) and a top at el_top at
## or below Y_TOP_MAX (8 % under the top edge): the shift first (verticals stay vertical), then the
## tilt, then a wider lens from hfov0 up to fov_cap. {fov, pitch, shift, ok}; when even the widest
## lens cannot hold both, use a centered wide lens. An exceptional tall cloud can exceed
## that field of view too. In that case the house remains the subject of this shot.
const Y_TOP_MAX := 0.84
const Y_BASE_MIN := -0.86
const Y_BASE_WANT := -0.74

static func solve_frame(el_base: float, el_top: float, hfov0: float, fov_cap: float, aspect: float,
		max_tilt: float, max_shift: float, top_limit: float = Y_TOP_MAX) -> Dictionary:
	var hf := hfov0
	while true:
		var vf := _vfov(hf, aspect)
		var t := tan(vf * 0.5)
		var best := {}
		var best_cost := INF
		for i in 61:
			var p := lerpf(deg_to_rad(-6.0), max_tilt, float(i) / 60.0)
			var s_lo := maxf(tan(el_top - p) / t - top_limit, 0.0)
			var s_hi := minf(tan(el_base - p) / t - Y_BASE_MIN, max_shift)
			if s_lo > s_hi:
				continue
			var s := clampf(tan(el_base - p) / t - Y_BASE_WANT, s_lo, s_hi)
			var y_b := tan(el_base - p) / t - s
			var cost := absf(p) * 2.0 + absf(y_b - Y_BASE_WANT) * 0.6 + s * 0.1
			if cost < best_cost:
				best_cost = cost
				best = {"fov": hf, "pitch": p, "shift": s, "ok": true}
		if not best.is_empty():
			return best
		if hf >= fov_cap - 1.0e-3:
			break
		hf = minf(hf + 1.0, fov_cap)
	# The midpoint minimizes the necessary vertical field. Use the resulting lens only
	# for unusually tall shots. The camera stays in the same place beside the house.
	var p2 := (el_top + el_base) * 0.5
	var half_tan := tan((el_top - el_base) * 0.5) / top_limit
	var required := rad_to_deg(2.0 * atan(half_tan * aspect))
	var wide := clampf(required, fov_cap, 116.0)
	var limit := el_base + atan(-Y_BASE_MIN * tan(_vfov(wide, aspect) * 0.5))
	return {"fov": wide, "pitch": minf(p2, limit), "shift": 0.0, "ok": required <= wide + 0.001}


## Age (s) at which the dust skirt the renderer draws (vol_fields.glh skirt_density: the layer is
## h * skirt_profile(r / R) * (0.55 .. 1.45) high and runs out to 1.3 R + h / 2, ahead of the shock
## front) stands over a camera at ground range `ground`, cam_h metres up: the skirt density at least
## SKIRT_DENS and its thinnest side higher than the camera. 1e9: never (within t_max).
const SKIRT_DENS := 0.3

static func skirt_arrival(prof: ExplosionProfile, ground: float, cam_h: float, t_max: float) -> float:
	var inside := func(t: float) -> bool:
		var ks := prof.skirt_state(t, DamageZones.front_radius(prof, t))
		var r := float(ks["radius"])
		if r <= 1.0 or float(ks["density"]) < SKIRT_DENS:
			return false
		return float(ks["height"]) * VideoCameraModel.skirt_profile(ground / r) * 0.55 >= cam_h
	var dt := 0.05
	var t := dt
	while t <= t_max:
		if inside.call(t):
			var lo := t - dt
			var hi := t
			for i in 16:
				var mid := 0.5 * (lo + hi)
				if inside.call(mid):
					hi = mid
				else:
					lo = mid
			return hi
		t += dt if t < 20.0 else 0.25
	return 1.0e9


## Pose of a shot at this age: {xf: Transform3D, fov: float (horizontal deg), shift: float}.
static func pose_at(shot: Dictionary, ctx: Dictionary, age: float) -> Dictionary:
	if shot.is_empty():
		return {}
	var prof: ExplosionProfile = ctx["prof"]
	var gz: Vector3 = ctx["gz"]
	var aspect := float(ctx.get("aspect", 16.0 / 9.0))
	var cam: Vector3 = shot["cam"]
	var yaw := float(shot["yaw0"])
	var pitch := float(shot["pitch0"])
	var fov := float(shot["fov"])
	var shift := float(shot.get("shift", 0.0))
	var a := maxf(age, 0.0)
	var md := String(shot["mode"])
	if shot.has("cut_t") and age >= float(shot["cut_t"]):
		# (after the dust cut: camera 2 outside the skirt, _dust_cut)
		return _cut_pose(shot, ctx, age)
	if md == "low" or md == "orbit":
		if md == "orbit":
			cam = orbit_cam(shot, gz, a)
		var current := cloud_extent(prof, a) if prof.is_column_kind() else Vector2.ZERO
		var frl := frame_cloud(prof, gz, cam, fit_age(a, float(ctx.get("hold_t", 0.0))), float(shot["fov_min"]), float(shot["fov_max"]), aspect, current)
		yaw = frl["yaw"]
		pitch = frl["pitch"]
		fov = frl["fov"]
	elif md == "frame":
		var t_fit := fit_age(a, float(ctx.get("hold_t", 0.0)))
		var current := cloud_extent(prof, a) if prof.is_column_kind() else Vector2.ZERO
		var fr := frame_cloud(prof, gz, cam, t_fit, float(shot["fov_min"]), float(shot["fov_max"]), aspect, current)
		if String(shot["view"]) == "fireball" and not prof.is_column_kind():
			var hold_t := float(ctx.get("hold_t", 0.0))
			var tk := maxf(prof.t_fb_max, 1.0) if prof.nuclear else maxf(prof.conventional_fb_duration(), 0.20)
			tk = maxf(tk, hold_t)
			var k := smoothstep(tk, tk + maxf(1.0, tk * 2.0), a)
			if k < 1.0:
				var fb := frame_ball(prof, gz, cam, a, float(shot["fov_min"]), float(shot["fov_max"]), aspect, hold_t)
				fr = {"yaw": fb["yaw"], "pitch": lerpf(float(fb["pitch"]), float(fr["pitch"]), k),
					"fov": exp(lerpf(log(float(fb["fov"])), log(float(fr["fov"])), k))}
		yaw = fr["yaw"]
		pitch = fr["pitch"]
		fov = fr["fov"]
	elif md == "map":
		# tilt up a little with the rising cloud (ground zero stays in the lower half)
		var ext := cloud_extent(prof, a)
		var vf := _vfov(fov, aspect)
		var el_top := _elev(cam, gz + Vector3(0.0, ext.x, 0.0))
		pitch = clampf(maxf(pitch, el_top - vf * 0.45), pitch, _elev(cam, gz) + vf * 0.3)
	elif md == "window" and bool(shot["follow"]):
		# Keep every shard at the same scale while the sash starts to move.
		# One animation clock drives both lens axes at any playback speed.
		var k := smoothstep(0.16, 1.42, a - float(shot["t_sub"]))
		if k > 0.0:
			pitch = lerpf(pitch, float(shot["open_pitch"]), k)
			var f0 := tan(deg_to_rad(fov) * 0.5)
			var f1 := tan(deg_to_rad(float(shot["open_fov"])) * 0.5)
			fov = rad_to_deg(2.0 * atan(exp(lerpf(log(f0), log(f1), k))))
	elif bool(shot["follow"]) and age > 0.0:
		var settled := float(shot.get("settle", float(shot["t_arr"]) + 4.5))
		var k := smoothstep(settled, settled + 7.5, a)
		if k > 0.0:
			var vf := _vfov(fov, aspect)
			var hs := prof.head_state(a)
			var fs := prof.fireball_state(a)
			var top := maxf(float(hs["center_y"]) + float(hs["half"]) if float(hs["density"]) > 0.01 else 0.0,
				float(fs["center_y"]) + float(fs["radius"]))
			# (with the lens shift the frame centre sits shift half-heights above the optical axis)
			var el_top := _elev(cam, gz + Vector3(0.0, top, 0.0)) - atan(shift * tan(vf * 0.5))
			var p1 := minf(maxf(pitch, el_top - vf * 0.42), deg_to_rad(48.0))
			var y1 := _yaw_of(gz - cam)
			pitch = lerpf(pitch, p1, k)
			yaw = lerp_angle(yaw, y1, k * 0.7)
	var sh := Vector3.ZERO
	if bool(shot.get("shake", true)):
		sh = shake_at(age, float(shot["t_arr"]), float(shot["p"]), float(shot["t_seis"]), float(shot["seed"]))
	var basis := Basis.from_euler(Vector3(pitch + sh.y, yaw + sh.x, sh.z), EULER_ORDER_YXZ)
	return {"xf": Transform3D(basis, cam), "fov": clampf(fov, 1.0, 120.0), "shift": shift}


## Position of the orbit view's drone at this age (0.08 rad per second of age: scrubbable).
static func orbit_cam(shot: Dictionary, gz: Vector3, age: float) -> Vector3:
	var ang := float(shot["orbit_a0"]) + 0.08 * maxf(age, 0.0)
	var r := float(shot["orbit_r"])
	var p := gz + Vector3(sin(ang) * r, 0.0, cos(ang) * r)
	p.y = maxf(gz.y + float(shot["orbit_h"]), TerrainMath.height(p.x, p.z) + 30.0)
	return p


## Age at which the cloud is measured for the auto framing: ahead of the current age (the lens
## widens before the cloud reaches the frame edge); held at the slow-motion window end while the
## window plays (one fixed lens: the fireball visibly grows inside it).
static func fit_age(age: float, hold_t: float) -> float:
	if hold_t > 0.0:
		var base := maxf(age, hold_t)
		return base * (1.0 + 0.35 * smoothstep(hold_t, 2.0 * hold_t, age))
	return age * 1.35 + 1.0e-4


static func _vfov(hfov_deg: float, aspect: float) -> float:
	return 2.0 * atan(tan(deg_to_rad(hfov_deg) * 0.5) / aspect)


static func _yaw_of(d: Vector3) -> float:
	return atan2(-d.x, -d.z)


static func _elev(from: Vector3, to: Vector3) -> float:
	var d := to - from
	return atan2(d.y, Vector2(d.x, d.z).length())


## Height above ground zero (top) and width (m) of everything the explosion shows at age t
## (fireball, cap, stem, soil dome, condensation rings, ice caps); the shot rig's framing rule.
static func cloud_extent(prof: ExplosionProfile, t: float) -> Vector2:
	var hs := prof.head_state(t)
	var fs := prof.fireball_state(t)
	var ss := prof.stem_state(t)
	var hr := float(hs["radius"]) if float(hs["density"]) > 0.01 else 0.0
	var fr := float(fs["radius"]) if float(fs["opacity"]) > 0.01 else 0.0
	var cone := float(prof.a("col_cone", 0.0)) if prof.is_column_kind() else 0.0
	var top := maxf(float(hs["center_y"]) + float(hs["half"]) * 1.25 if hr > 0.0 else 0.0, float(fs["center_y"]) + fr * 1.15)
	var stop := float(ss["top"]) * (1.35 if cone > 0.0 else 1.0) if float(ss["radius"]) > 0.0 else 0.0
	top = maxf(top, stop)
	var w := maxf(maxf(hr * 1.2, fr * 1.15) * 2.0, float(ss["radius"]) * 2.0 * maxf(1.0 + cone, 1.0))
	var dm := prof.dome_state(t)
	if dm.y > 0.05:
		top = maxf(top, dm.y * 3.0)
		w = maxf(w, dm.x * 3.0)
	for rg in prof.rings_state(t):
		if rg.w > 0.0:
			top = maxf(top, rg.x + rg.z)
			w = maxf(w, rg.y * 2.0)
	for k in 2:
		var ic := prof.ice_state(t, k)
		if ic.w > 0.0:
			top = maxf(top, ic.x + ic.z)
			w = maxf(w, ic.y * 2.0)
	if prof.hob > 0.0 and fr > 0.0:
		# an air burst: the ball hangs above ground zero
		top = maxf(top, prof.hob + fr * 1.15)
	top = maxf(top, 6.0 if prof.nuclear else 3.0)
	return Vector2(top, maxf(w, 2.0))


## Framing of the explosion from cam_pos fitted to its extent at age t_fit: ground zero ~22 % above
## the bottom edge, the top ~8 % below the top edge (as the shot rig), widening up to fov_max and
## tilting up once the cloud no longer fits (the top stays in, ground zero leaves the frame first:
## a camera close under an air burst keeps the whole fireball rather than the ground below it).
static func frame_cloud(prof: ExplosionProfile, gz: Vector3, cam_pos: Vector3, t_fit: float, fov_min: float,
		fov_max: float, aspect: float, current: Vector2 = Vector2.ZERO) -> Dictionary:
	# A falling water column may be almost gone at the look-ahead age.
	# Keep room for the current column until its animation catches up.
	var ext := cloud_extent(prof, t_fit).max(current)
	var top := ext.x
	var w := ext.y
	var d := maxf(Vector2(gz.x - cam_pos.x, gz.z - cam_pos.z).length(), 1.0)
	var dn := maxf(d - w * 0.5, d * 0.35)
	var el_gz := atan2(gz.y - cam_pos.y, d)
	var el_top := atan2(gz.y + top - cam_pos.y, dn)
	var a_top := maxf(el_top - el_gz, 1.0e-5)
	var a_w := 2.0 * atan(w * 0.5 / dn)
	var vfov := maxf(a_top / 0.70, a_w / aspect * 1.15)
	var hfov := rad_to_deg(2.0 * atan(tan(vfov * 0.5) * aspect))
	hfov = clampf(hfov, fov_min, fov_max)
	var vf := _vfov(hfov, aspect)
	var pitch := el_gz + vf * 0.28
	if a_top > vf * 0.70:
		# the content no longer fits: the top stays in the frame and ground zero drops toward / below
		# the bottom edge (review c1: the 20 psi split panel cut the fireball)
		pitch = el_gz + a_top - vf * 0.45
	pitch = minf(pitch, deg_to_rad(65.0))
	return {"yaw": _yaw_of(gz - cam_pos), "pitch": pitch, "fov": hfov}


## Lock the lens through the first 100 ms (or a longer requested slow-motion window).
## Afterwards increase the tangent of the viewing angle more slowly than the apparent
## radius. The pull starts with zero slope and the image keeps growing. A single
## screen-space centre avoids the old switch between ground and isolated framing.
static func frame_ball(prof: ExplosionProfile, gz: Vector3, cam_pos: Vector3, age: float, fov_min: float,
		fov_max: float, aspect: float, hold_t: float = 0.0) -> Dictionary:
	var lock_end := maxf(0.10, hold_t)
	var ref := prof.fireball_state(lock_end)
	var c0 := gz + Vector3.UP * float(ref["center_y"])
	var r0 := maxf(float(ref["radius"]), 0.2 * prof.r_fb_max)
	if float(ref["radius"]) <= 0.0:
		r0 = maxf(prof.r_fb_max, 1.0)
	var base := r0 / maxf(cam_pos.distance_to(c0), r0 * 1.5)
	var fs := prof.fireball_state(maxf(age, 1.0e-6))
	var center := gz + Vector3.UP * float(fs["center_y"])
	var radius := float(fs["radius"])
	var apparent := radius / maxf(cam_pos.distance_to(center), 1.0)
	var x := maxf(apparent / maxf(base, 1.0e-6) - 1.0, 0.0) if age > lock_end else 0.0
	var pull := 1.0 + 0.68 * x * x / (x + 0.12)
	var lens := clampf(rad_to_deg(2.0 * atan(aspect * base / 0.53 * pull)), fov_min, fov_max)
	var centre_y := 0.45 if prof.hob >= 0.75 * prof.r_fb_max else 0.55
	var aim := _elev(cam_pos, center) + atan((2.0 * centre_y - 1.0) * tan(_vfov(lens, aspect) * 0.5))
	return {"yaw": _yaw_of(center - cam_pos), "pitch": aim, "fov": lens}


## An interactive preference changes only the shake, independently of
## camera travel, framing and zoom. Offline recordings stay reproducible.
static func motion_strength() -> float:
	if Args.has("motion"):
		return clampf(Args.get_float("motion", 1.0), 0.0, 1.0)
	if Game.is_movie or Game.is_test_rig or Args.has("autolaunch"):
		return 1.0
	var comfort: Variant = Game.get("comfort")
	if comfort is Dictionary:
		return clampf(float(comfort.get("motion", 1.0)), 0.0, 1.0)
	if comfort is Object and "motion" in comfort:
		return clampf(float(comfort.get("motion")), 0.0, 1.0)
	return 1.0


## A damped camera mount. The sharp rattle dies out first, leaving a slower
## sway. Use separate frequencies on the three axes so foreground edges
## follow a continuous path between 60 fps samples, even at the first kick.
## Evaluate directly from the shared age for seeks and high-speed film.
static func shake_at(age: float, t_arr: float, p: float, t_seis: float, seed: float) -> Vector3:
	if age <= minf(t_arr, t_seis):
		return Vector3.ZERO
	var strength := motion_strength()
	if strength <= 0.0:
		return Vector3.ZERO
	var tuning := sin(seed * 1.713)
	var side := 1.0 if cos(seed * 2.031) >= 0.0 else -1.0
	var s := Vector3.ZERO
	if age >= t_arr and p > 0.005:
		var x := age - t_arr
		var a := clampf(0.12 + 0.34 * log(1.0 + p), 0.0, 1.6) * exp(-x / 0.6) * deg_to_rad(1.7)
		var phase := TAU * x * (1.0 + 0.08 * tuning)
		var rattle := exp(-x / 0.15)
		var mount := Vector3(
			side * (0.25 * sin(phase * 4.65) + rattle * 0.066 * sin(phase * 8.15)),
			0.43 * sin(phase * 5.70) + rattle * 0.065 * sin(phase * 10.40),
			side * (0.15 * sin(phase * 3.80) - rattle * 0.038 * sin(phase * 7.30)))
		s += mount * (a * (1.0 - exp(-x / 0.018)))
	if age >= t_seis and t_seis < t_arr:
		var y := age - t_seis
		var b := clampf(0.05 + 0.1 * log(1.0 + p), 0.0, 0.5) * exp(-y / 3.0) * deg_to_rad(0.5)
		var phase := TAU * y * (1.0 - 0.09 * tuning)
		var tremor := Vector3(
			side * (0.32 * sin(phase * 3.15) - 0.18 * sin(phase * 4.77)),
			0.36 * sin(phase * 4.10) + 0.12 * sin(phase * 6.32), 0.0)
		s += tremor * (b * smoothstep(0.0, 0.085, y))
	return s * strength


# ================================================================ projection (overlay layout)

## Screen position of a world point for a pose, normalized (0..1 from the top left), with z = the
## depth in front of the camera (<= 0: behind it).
static func project(pose: Dictionary, p: Vector3, aspect: float) -> Vector3:
	var xf: Transform3D = pose["xf"]
	var lc := xf.basis.inverse() * (p - xf.origin)
	if lc.z >= -1.0e-3:
		return Vector3(0.5, 0.5, -1.0)
	var tx := tan(deg_to_rad(float(pose["fov"])) * 0.5)
	var ty := tx / aspect
	var x := (lc.x / -lc.z) / tx
	var y := (lc.y / -lc.z) / ty - float(pose.get("shift", 0.0))
	return Vector3(0.5 + 0.5 * x, 0.5 - 0.5 * y, -lc.z)


## Screen rectangle (normalized) of a set of world points for a pose (empty: all behind).
static func project_box(pose: Dictionary, pts: Array, aspect: float) -> Rect2:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	var n := 0
	for p: Vector3 in pts:
		var s := project(pose, p, aspect)
		if s.z <= 0.0:
			continue
		lo = lo.min(Vector2(s.x, s.y))
		hi = hi.max(Vector2(s.x, s.y))
		n += 1
	if n == 0:
		return Rect2()
	return Rect2(lo, hi - lo)


## Regions of the frame the overlay panels should not cover, for a shot: the subject (weight 3),
## the fireball (2) and the cloud (1) at a few ages of the clip: [[Rect2 normalized, weight]].
static func keepouts(shot: Dictionary, ctx: Dictionary) -> Array:
	var out: Array = []
	if shot.is_empty():
		return out
	var prof: ExplosionProfile = ctx["prof"]
	var gz: Vector3 = ctx["gz"]
	var aspect := float(ctx.get("aspect", 16.0 / 9.0))
	var t_arr := float(shot.get("t_arr", 5.0))
	var ages := [0.02, prof.t_fb_max, minf(t_arr, 120.0), minf(t_arr + 2.5, 125.0), minf(t_arr + 8.0, 130.0)]
	if shot.has("settle"):
		ages.append(float(shot["t_sub"]) + 0.15)
		ages.append(float(shot["settle"]))
	for t: float in ages:
		var pose := pose_at(shot, ctx, t)
		if shot.has("subject") and t < float(shot.get("wide_t", INF)):
			var s: Vector3 = shot["subject"]
			var r := float(shot.get("subject_r", 6.0))
			var h := float(shot.get("subject_h", 6.0)) * 1.2
			var pts: Array = []
			var an: Dictionary = shot.get("anchor", {})
			if shot.has("opening"):
				pts = shot["opening"]
			elif an.has("aabb") and String(shot["view"]) != "town":
				var box: AABB = an["aabb"]
				for i in 8:
					pts.append((an["pos"] as Vector3) + (an["basis"] as Basis) * box.get_endpoint(i))
			else:
				for dx: float in [-r, r]:
					for dz: float in [-r, r]:
						for dy: float in [0.0, h]:
							pts.append(s + Vector3(dx, dy, dz))
			var rb := project_box(pose, pts, aspect)
			if rb.has_area():
				out.append([rb, 3.0])
		var fs := prof.fireball_state(maxf(t, 1.0e-4))
		var rf := float(fs["radius"])
		if rf > 0.0 and float(fs["opacity"]) > 0.05:
			var c := gz + Vector3(0.0, float(fs["center_y"]), 0.0)
			var rb2 := project_box(pose, [c + Vector3(-rf, -rf, 0.0), c + Vector3(rf, rf, 0.0), c + Vector3(0.0, 0.0, rf), c + Vector3(0.0, 0.0, -rf)], aspect)
			if rb2.has_area():
				out.append([rb2, 2.0])
		var ext := cloud_extent(prof, t)
		var hw := ext.y * 0.5
		var rb3 := project_box(pose, [gz + Vector3(-hw, 0.0, 0.0), gz + Vector3(hw, ext.x, 0.0), gz + Vector3(0.0, ext.x, hw), gz + Vector3(0.0, 0.0, -hw)], aspect)
		if rb3.has_area():
			out.append([rb3, 1.0])
	return out


# ================================================================ split view

## Four synchronized cameras at increasing distances: near the 20, 5 and 1 psi rings (on the
## observer's side of ground zero, staggered in bearing so none stands in another's view) and the
## observer's embrasure. One fixed lens for the entire take, chosen once at the nearest
## camera. A pedestal above a dusty station keeps its map position and microphone fixed.
static func split_rigs(ctx: Dictionary) -> Array:
	var prof: ExplosionProfile = ctx["prof"]
	var gz: Vector3 = ctx["gz"]
	var obs: Vector3 = ctx.get("observer", Vector3.ZERO)
	var hum := float(ctx.get("humidity", Game.humidity))
	var objs: Array = ctx.get("objects", [])
	var d_obs := maxf(Vector2(gz.x - obs.x, gz.z - obs.z).length(), 100.0)
	var fb_ground := DamageZones.ground_range(prof.r_fb_max, prof.hob) if prof.nuclear else prof.r_fb_max
	var r_min := maxf(maxf(fb_ground * 1.6, prof.crater_r * 2.0), maxf(30.0, d_obs * 0.02))
	var framing_radius := prof.r_fb_max
	if prof.kind == ExplosionProfile.Kind.NUCLEAR_UNDERWATER:
		# The white spray fills a much wider volume than the opening glow.
		# Set the common lens and camera spacing from the animated crown
		# once, before the launch. Keep the nearest lens outside the spray.
		var spread := float(prof.a("col_rise", 2.0)) + float(prof.a("cap_grow_time", 40.0))
		var rim := float(prof.head_state(spread)["radius"])
		r_min = maxf(r_min, 1.15 * rim)
		framing_radius = maxf(framing_radius, 0.5 * rim)
	# the 20 / 5 / 1 psi ground ranges, kept between r_min and 0.8 x the observer distance and at
	# least 1.6x apart; geometric spacing when the rings do not fit
	var lo := r_min
	var hi := d_obs * 0.80
	lo = minf(lo, hi / 2.6)
	var ds: Array = []
	for p: float in [20.0, 5.0, 1.0]:
		ds.append(clampf(DamageZones.radius_for(prof, p), lo, hi))
	for k in range(1, 3):
		ds[k] = maxf(float(ds[k]), float(ds[k - 1]) * 1.6)
	if float(ds[2]) > hi:
		for k in 3:
			ds[k] = lo * pow(hi / lo, float(k) / 2.0)
	var rigs: Array = []
	var phis := [22.0, -16.0, 9.0]
	var sk := skirt_final(prof)
	for k in 3:
		var r := float(ds[k])
		var dir := _bearing(gz, obs, float(phis[k]))
		var h := 2.5 + 0.0004 * r
		var cam := _ground(gz + dir * r, h)
		var burst := burst_point(prof, gz) + Vector3(0.0, prof.r_fb_max * 0.5, 0.0)
		var cs := clear_spot(cam, gz, burst, null, objs, 0.0, true)
		cam = cs[0]
		var st := DamageZones.point_state(prof, gz, cam, hum)
		var rig := {"r": r, "cam": cam, "bunker": false, "state": st, "seed": float(31 * (k + 1)), "near": k == 0}
		if not bool(ctx.get("continuous", false)) and sk.y >= SKIRT_DENS and r < 1.23 * sk.x:
			var arrival := float(st["t_blast"])
			var skirt_t := skirt_arrival(prof, r, cam.y - TerrainMath.height_at(cam), arrival + 2.0)
			rig["cut_t"] = maxf(minf(skirt_t - SKIRT_LEAD, arrival - 0.12), 0.05)
			# The volume's conservative bound is 2.42 times the skirt height.
			# Keep the mast above that envelope, even over a valley.
			var high := cam
			high.y = maxf(cam.y + 8.0, gz.y + 2.50 * sk.z + 4.0)
			rig["mast"] = high
		rigs.append(rig)
	var bc := obs + PlayerCamera.EMBRASURE_EYE
	rigs.append({"r": d_obs, "cam": bc, "bunker": true,
		"state": DamageZones.point_state(prof, gz, obs, hum), "seed": 131.0})
	var subject := burst_point(prof, gz)
	var distance := INF
	for rig: Dictionary in rigs:
		for pos: Vector3 in [rig["cam"], rig.get("mast", rig["cam"])]:
			distance = minf(distance, pos.distance_to(subject))
	var angle := asin(clampf(framing_radius / maxf(distance, 1.0), 0.01, 0.9))
	var lens := rad_to_deg(2.0 * atan(tan(angle) * float(ctx.get("aspect", 16.0 / 9.0)) / 0.62))
	lens = clampf(lens + (3.0 if lens > 55.0 else 0.0), 36.0, 110.0)
	for rig: Dictionary in rigs:
		rig["fov"] = lens
	return rigs


## Track the rising subject with pitch only. Every camera retains exactly the same focal
## length, preserving relative scale through the flash, the lift and the later wide view.
static func rig_pose(rig: Dictionary, ctx: Dictionary, age: float, aspect: float) -> Dictionary:
	var prof: ExplosionProfile = ctx["prof"]
	var gz: Vector3 = ctx["gz"]
	var mast := age >= float(rig.get("cut_t", INF))
	var cam: Vector3 = rig["mast"] if mast else rig["cam"]
	var lens := float(rig["fov"])
	var half_tan := tan(_vfov(lens, aspect) * 0.5)
	var base := _elev(cam, gz) + atan(half_tan * 0.42)
	var center := burst_point(prof, gz)
	var radius := asin(clampf(prof.r_fb_max / maxf(center.distance_to(cam), 1.0), 0.0, 0.95))
	var pitch := maxf(base, _elev(cam, center) + radius - atan(half_tan * 0.74))
	var close := bool(rig.get("near", false))
	if close:
		# The nearest frame often has sky all the way to its bottom edge.
		# Follow the changing centre of the glowing subject, leaving room
		# for the raised relief around its crown, clear of the panel title.
		var fire := prof.fireball_state(maxf(age, 0.0))
		var y := maxf(float(fire["center_y"]), center.y - gz.y)
		pitch = maxf(pitch, _elev(cam, gz + Vector3.UP * y) + atan(half_tan * 0.02))
	var head := prof.head_state(maxf(age, 0.0))
	if float(head["density"]) > 0.0:
		var lift := smoothstep(0.0, 0.60, float(head["density"]))
		var mid := gz + Vector3.UP * float(head["center_y"])
		var crown := mid + Vector3.UP * float(head["half"])
		var sky := maxf(_elev(cam, mid) - atan(half_tan * (-0.08 if close else 0.26)), _elev(cam, crown) - atan(half_tan * 0.74))
		pitch = lerpf(pitch, maxf(pitch, sky), lift)
	pitch = clampf(pitch, deg_to_rad(-79.0), deg_to_rad(84.0))
	var st: Dictionary = rig["state"]
	var sh := shake_at(age, float(st["t_blast"]), float(st["p"]), float(st["t_seismic"]), float(rig["seed"]))
	var basis := Basis.from_euler(Vector3(pitch + sh.y, _yaw_of(gz - cam) + sh.x, sh.z), EULER_ORDER_YXZ)
	return {"xf": Transform3D(basis, cam), "fov": lens, "shift": 0.0, "cut": int(mast)}

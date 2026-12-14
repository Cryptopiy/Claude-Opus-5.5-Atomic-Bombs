extends RefCounted
## Range v2 placement and per-instance damage inputs. run(p) is a pure function of the plain-data
## job dictionary `p` (built by range_v2.gd) and runs on a WorkerThreadPool thread: it reads only
## `p`, TerrainMath and BlastPhysics statics (BlastPhysics' thermal CDF is warmed on the main
## thread first), and writes its results back into `p`:
##   p.buckets   Array of {variant, n, xf, positions, data} for per-camera MultiMesh batching
##   p.objects   Array of [variant, psi, arrival, seed_gpu] (seed as the GPU reads it, f32)
##   p.places    Array of [Vector3 position, yaw, variant, psi, arrival]
##   p.video_objects   world-space camera subjects and occluders, keyed by placement index
##   p.rings     Array of {psi, r, arrival}
##   p.psi_lr / p.psi_lp  the log-log pressure table (built here unless the job brings one)
##   p.fx_smoke, p.fx_glow, p.ev_t / ev_pos / ev_type / ev_size, p.lights, p.fires: effects, sound
##               events and night lights
##               (rv2_fx.gd, built from the placed objects)
## Placement rules (R7 8.3 "keep" 6): range side only (z < 0), > 300 m from the bunker, the bunker ->
## ground zero line of sight stays clear, the crater / fireball / exclude_r keep-outs, no mountains,
## flat ground.
##
## data/range_v2_layout.json (version 2): groups of rows (R4 5.5).
##   group: name, anchor "ring" (default: at the ground radius of each `psi`, at each azimuth `phi`
##          (deg from the ground zero -> bunker direction), turned by `phi_step` per ring) | "bunker"
##          (at each `pos` [right, forward] m from the bunker, forward = toward ground zero; skipped
##          beyond `max_frac` (0.9) of the way to ground zero, the whole group below `min_gl` m) | "gz"
##          (at ground zero, keep-outs ignored: the shot tower of a tower burst); `when` {tower,
##          nuclear}: conditions; rows.
##   row:   kind "line" (default) | "lot" (members repeated along the row) | "grid" | "scatter" |
##          "train" (families end to end); family or families (+ weights); variants (ids, e.g.
##          ["v0"]) or pick "tower_height" (closest to the burst height); count (x density unless
##          density = false), spacing, axis "tangent" (default) | "radial", offset [along the
##          tangent, radial (> 0 away from ground zero)]; face gz | away | side | random | mix (gz /
##          side / random) | along (+X along the row) | across (+Z along the row) | x_gz | x_away |
##          gz_or_away; yaw (deg), yaw_jitter (rad), jitter [along, across] m, prob, flip_last (the
##          last member turned 180 deg: pole spans), skip_center (m: gap around the row centre),
##          lift (m above the ground: wagons on rails or on a bridge deck), check (false: may
##          overlap what is already placed), occupy (false: reserve no space), flat (true: streets and
##          driveways, which do not block the line of sight).
##          grid: grid [n_along, n_across], spacing [along, across], stagger; scatter: area
##          [along, across]; lot: members [{family/families, offset [along, across], face, ...}],
##          gap_prob (share of empty lots);
##          train: families in order, gap (m).

const Fx := preload("res://scripts/world/range_v2/rv2_fx.gd")
const Thermal := preload("res://scripts/world/range_v2/rv2_thermal.gd")
const Street := preload("res://scripts/world/range_v2/rv2_street.gd")
const Approach := preload("res://scripts/world/range_v2/rv2_approach.gd")
const ObservationGround := preload("res://scripts/world/observation_ground.gd")

const GRID := 20.0
const MAX_RING_R := 120000.0
const MAX_INSTANCES := 60000
const LIFT_K := 1.0e-4         # instance basis scaled by 1 + lift * LIFT_K (decoded in the shader)


## A superseded worker releases its own placement data, then the main thread
## starts only the most recent request. This token is the only mutable state
## shared across threads before completion.
class Cancellation:
	var _lock := Mutex.new()
	var _aborted := false

	func stop() -> void:
		_lock.lock()
		_aborted = true
		_lock.unlock()

	func stopped() -> bool:
		_lock.lock()
		var done := _aborted
		_lock.unlock()
		return done


static func run(p: Dictionary) -> void:
	var t0 := Time.get_ticks_usec()
	var cancel: Cancellation = p.get("cancel")
	if cancel != null and cancel.stopped():
		return
	p["start_us"] = t0
	if not p.has("psi_lr"):
		var tb := psi_table(float(p["w_blast"]), bool(p["surface"]), bool(p["conventional"]))
		p["psi_lr"] = tb[0]
		p["psi_lp"] = tb[1]
	var rng := RandomNumberGenerator.new()
	rng.seed = int(p["seed"])
	var gz: Vector3 = p["gz"]
	var gz2 := Vector2(gz.x, gz.z)
	var gl := gz2.length()
	var ub := (-gz2 / gl) if gl > 1.0 else Vector2(0, 1)
	var s := {
		"p": p, "rng": rng, "grid": {}, "buckets": {}, "objects": [], "places": [],
		"variants": (p["info"] as Dictionary)["variants"], "by_family": (p["info"] as Dictionary)["by_family"],
		"automatic": (p["info"] as Dictionary).get("automatic", {}), "road_end": Approach.JOIN,
		"shore": float(p.get("shore", 0.0)),
		"gz2": gz2, "ub": ub, "density": float(p["density"]), "n": 0, "inst": [],
		"porch_lots": {}, "districts": [], "building_street": false, "cancel": cancel,
	}
	var layout: Dictionary = p["layout"]
	var rings: Array = []
	var ring_seen := {}
	var upv := Vector2(-ub.y, ub.x)
	var fwd := -ub
	var right := Vector2(-fwd.y, fwd.x)
	var compact := false
	var avenue := Vector2.ZERO
	for g: Dictionary in layout.get("groups", []):
		if cancel != null and cancel.stopped():
			return
		if not _when_ok(p, g.get("when", {})):
			continue
		if compact and String(g["name"]) in ["outer_ring_towns", "flags_cue_street_a", "flags_cue_street_b"]:
			continue
		var anchor := String(g.get("anchor", "ring"))
		if anchor == "gz":
			_place_group(s, g, gz2, true)
			continue
		if anchor == "approach":
			Approach.build(s, _place_one)
			continue
		if anchor == "bunker":
			if gl < float(g.get("min_gl", 0.0)):
				continue
			for e: Array in g.get("pos", [[0.0, 600.0]]):
				if float(e[1]) > float(g.get("max_frac", 0.9)) * gl:
					continue
				var c := right * float(e[0]) + fwd * float(e[1])
				if _area_ok(c):
					_place_group(s, g, c, false)
			continue
		var rows: Array = g.get("psi", [])
		var pavement := String(g.get("neighbourhood", ""))
		var primary := int(g.get("porch_row", -1))
		if pavement != "" and primary >= 0:
			compact = ring_r(p, rows[primary]) < 425.0
		for ring_i in rows.size():
			if cancel != null and cancel.stopped():
				return
			var psi_v := float(rows[ring_i])
			var r := ring_r(p, psi_v)
			if r < float(p["r_min"]) or r > MAX_RING_R or r < 0.0:
				continue
			if not ring_seen.has(psi_v):
				ring_seen[psi_v] = true
				var hb := maxf(float(p["hob"]), 0.0)
				rings.append({"psi": psi_v, "r": r, "arrival": arrival_at(p, sqrt(r * r + hb * hb))})
			for phi: float in g.get("phi", [0.0]):
				var a := deg_to_rad(phi + float(g.get("phi_step", 0.0)) * ring_i)
				var axis := ub * cos(a) + upv * sin(a)
				var center := gz2 + axis * r
				if pavement != "":
					var featured := ring_i == primary
					if compact:
						# Two distinct avenues replace overlapping arcs on small layouts. They
						# turn together and leave a clear line for the porch and reverse shots.
						if not featured and (pavement == "asphalt" or ring_i != 2):
							continue
						axis = -ub * 0.8829476 + upv * 0.4694716
						if featured:
							avenue = gz2 + axis * maxf(r - Street.FRONT, float(p["r_min"]) + 4.0)
						if avenue == Vector2.ZERO:
							continue
						center = avenue if featured else avenue + axis * 154.0
					elif featured:
						center -= axis * Street.FRONT
					if _area_ok(center):
						s["building_street"] = true
						var street := Street.new()
						street.build(s, _place_one, center, axis, featured, compact, pavement == "asphalt")
						s["building_street"] = false
						(s["districts"] as Array).append([center, axis, 109.0, 40.0])
						if featured:
							var leg := center + axis * 68.0 - Vector2(-axis.y, axis.x) * 75.0
							(s["districts"] as Array).append([leg, axis, 26.0, 30.0])
					continue
				if _area_ok(center):
					_place_group(s, g, center, false)
	if cancel != null and cancel.stopped():
		return
	# Append the permanent near-field set only after the distant street lots.
	# This preserves the placement IDs used by the video and sound recorders.
	if bool(p.get("observation_set",false)):
		ObservationGround.new().populate(s, instance_data, append_instance)
		if cancel != null and cancel.stopped():
			return
	var out: Array = []
	var buckets: Dictionary = s["buckets"]
	var keys := buckets.keys()
	keys.sort()
	for k: int in keys:
		out.append(buckets[k])
	p["buckets"] = out
	p["road_end"] = s["road_end"]
	p["objects"] = s["objects"]
	p["places"] = s["places"]
	p["video_objects"] = _camera_objects(s)
	if cancel != null and cancel.stopped():
		return
	rings.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return float(x["psi"]) > float(y["psi"]))
	p["rings"] = rings
	var t1 := Time.get_ticks_usec()
	Fx.build(p, s["inst"], s["variants"])
	p["fx_ms"] = (Time.get_ticks_usec() - t1) / 1000.0
	p["layout_ms"] = (Time.get_ticks_usec() - t0) / 1000.0


## Both cameras and the sound mixer refer to a prop by its index in the original placement list.
## A house faces +local Z. The local AABB includes projections such as porches, while 'size'
## is the catalogue footprint radius. Flat pieces and small vegetation never block an eye ray.
static func _camera_objects(s: Dictionary) -> Array:
	var inst: Array = s["inst"]
	var variants: Array = s["variants"]
	var shots: Array = []
	var hero := -1
	var top := -INF
	for i in inst.size():
		if (i & 255) == 0 and s["cancel"] != null and s["cancel"].stopped():
			return []
		var row: Array = inst[i]
		var v: Dictionary = variants[row[2]]
		var fam: String = v["family"]
		var height: float = v["height"]
		if height < 1.2 or fam in ["street", "track_section", "utility_pole", "street_lamp", "road_sign", "flagpole", "chainlink_fence", "picket_fence"]:
			continue
		var cu: Color = row[3]
		var pos: Vector3 = row[0] + Vector3.UP * float(row[4])
		var basis := Basis(Vector3.UP, float(row[1]))
		if fam == "frame_house" and cu.g < 999.0:
			# One named porch lot. Prefer a house with a complete animation on this layout.
			var score := 6.0 if (s["porch_lots"] as Dictionary).has(i) else 0.0
			score += 3.0 if String(v["name"]) == "frame_house_v2" else 0.0
			score += 2.0 * Fx.state_of(v, cu.g, cu.a - floorf(cu.a))
			score += basis.z.dot(pos.direction_to(s["p"]["gz"]))
			if score > top:
				hero = shots.size()
				top = score
		shots.append({"kind": fam, "variant": String(v["name"]), "source": i, "pos": pos,
			"basis": basis, "height": height, "size": float(v["radius"]), "aabb": v["aabb"],
			"arrival": cu.r, "settle_s": clampf(3.0 + 0.2 * height, 4.5, 9.0), "hero": false})
	if hero >= 0:
		shots[hero]["hero"] = true
	return shots


static func _when_ok(p: Dictionary, w: Dictionary) -> bool:
	if w.has("tower") and bool(w["tower"]) != bool(p.get("tower", false)):
		return false
	if w.has("nuclear") and bool(w["nuclear"]) != bool(p.get("nuclear", true)):
		return false
	return true


static func _place_group(s: Dictionary, g: Dictionary, center: Vector2, at_gz: bool) -> void:
	var gz2: Vector2 = s["gz2"]
	var d := center - gz2
	var u_r: Vector2 = d / d.length() if d.length() > 1.0 else (s["ub"] as Vector2)
	var u_t := Vector2(-u_r.y, u_r.x)
	for row: Dictionary in g.get("rows", []):
		_place_row(s, row, center, u_r, u_t, at_gz)


static func _place_row(s: Dictionary, row: Dictionary, center: Vector2, u_r: Vector2, u_t: Vector2, at_gz: bool) -> void:
	var rng: RandomNumberGenerator = s["rng"]
	var kind := String(row.get("kind", "line"))
	var dens: float = s["density"] if bool(row.get("density", true)) else 1.0
	var off: Array = row.get("offset", [0.0, 0.0])
	var base := center + u_t * float(off[0]) + u_r * float(off[1])
	var radial := String(row.get("axis", "tangent")) == "radial"
	var ax := u_r if radial else u_t
	var cr := u_t if radial else u_r          # across the row (radial rows: along the tangent)
	match kind:
		"grid":
			var gn: Array = row.get("grid", [4, 4])
			var sp: Array = row.get("spacing", [10.0, 10.0])
			var na := int(gn[0])
			var nb := int(gn[1])
			for j in nb:
				for i in na:
					var a := (float(i) - 0.5 * float(na - 1)) * float(sp[0])
					if bool(row.get("stagger", false)) and j % 2 == 1:
						a += 0.5 * float(sp[0])
					var b := (float(j) - 0.5 * float(nb - 1)) * float(sp[1])
					_place_one(s, row, base + ax * a + cr * b, ax, cr, at_gz, false)
		"scatter":
			var area: Array = row.get("area", [100.0, 100.0])
			var n := maxi(0, roundi(float(row.get("count", 10)) * dens))
			for k in n:
				var a := rng.randf_range(-0.5, 0.5) * float(area[0])
				var b := rng.randf_range(-0.5, 0.5) * float(area[1])
				_place_one(s, row, base + ax * a + cr * b, ax, cr, at_gz, false)
		"train":
			_place_train(s, row, base, ax, cr, at_gz)
		_:
			var n := maxi(1, roundi(float(row.get("count", 1)) * dens))
			var spacing := float(row.get("spacing", 30.0))
			var gap := float(row.get("skip_center", 0.0))
			for k in n:
				var tt := (float(k) - 0.5 * float(n - 1)) * spacing
				if gap > 0.0 and absf(tt) < gap:
					continue
				var pos := base + ax * tt
				if kind == "lot":
					# empty lots (gap_prob): street blocks with gaps, not a copy-pasted row
					if row.has("gap_prob") and rng.randf() < float(row["gap_prob"]):
						continue
					for m: Dictionary in row.get("members", []):
						var mo: Array = m.get("offset", [0.0, 0.0])
						var spec := m.duplicate()
						for key in ["prob_all", "lift", "check", "occupy"]:
							if row.has(key) and not spec.has(key):
								spec[key] = row[key]
						_place_one(s, spec, pos + ax * float(mo[0]) + cr * float(mo[1]), ax, cr, at_gz, false)
				elif row.has("sequence"):
					var sequence: Array = row["sequence"]
					var spec := row.duplicate()
					spec["family"] = sequence[k % sequence.size()]
					_place_one(s, spec, pos, ax, cr, at_gz, k == n - 1)
				else:
					_place_one(s, row, pos, ax, cr, at_gz, k == n - 1)


## Families placed end to end along the row (a train on a track), centred on `base`.
static func _place_train(s: Dictionary, row: Dictionary, base: Vector2, ax: Vector2, cr: Vector2, at_gz: bool) -> void:
	var variants: Array = s["variants"]
	var picks: Array = []
	var total := 0.0
	var gap := float(row.get("gap", 1.2))
	for fam: String in row.get("families", []):
		var vi := _pick_variant(s, {"family": fam, "variants": row.get("variants", [])})
		if vi < 0:
			continue
		var L: float = variants[vi]["length"]
		picks.append([vi, L])
		total += L + gap
	var cursor := -0.5 * total
	for e: Array in picks:
		var L: float = e[1]
		var spec := row.duplicate()
		spec["force_variant"] = e[0]
		_place_one(s, spec, base + ax * (cursor + 0.5 * L), ax, cr, at_gz, false)
		cursor += L + gap


static func _pick_variant(s: Dictionary, spec: Dictionary) -> int:
	if spec.has("force_variant"):
		return int(spec["force_variant"])
	var rng: RandomNumberGenerator = s["rng"]
	var by_family: Dictionary = s["by_family"]
	var variants: Array = s["variants"]
	var fam := String(spec.get("family", ""))
	if spec.has("families"):
		var fl: Array = spec["families"]
		var wl: Array = spec.get("weights", [])
		var tot := 0.0
		for i in fl.size():
			tot += float(wl[i]) if i < wl.size() else 1.0
		var x := rng.randf() * tot
		fam = String(fl[fl.size() - 1])
		for i in fl.size():
			x -= float(wl[i]) if i < wl.size() else 1.0
			if x <= 0.0:
				fam = String(fl[i])
				break
	if not by_family.has(fam):
		return -1
	var vlist: PackedInt32Array = by_family[fam]
	var allowed: Array = spec.get("variants", [])
	if allowed.is_empty():
		vlist = (s["automatic"] as Dictionary).get(fam, vlist)
	if String(spec.get("pick", "")) == "tower_height":
		var hob := maxf(float((s["p"] as Dictionary)["hob"]), 0.0)
		var best := -1
		var bd := INF
		for vi in vlist:
			var dh := absf(float(variants[vi]["tower_height"]) - hob)
			if dh < bd:
				bd = dh
				best = vi
		return best
	if not allowed.is_empty():
		var sub: Array = []
		for vi in vlist:
			for vid: String in allowed:
				if String(variants[vi]["name"]) == fam + "_" + vid:
					sub.append(vi)
		if not sub.is_empty():
			return int(sub[rng.randi() % sub.size()])
	return vlist[rng.randi() % vlist.size()]


static func _place_one(s: Dictionary, spec: Dictionary, pos2: Vector2, ax: Vector2, cr: Vector2, at_gz: bool, last: bool) -> void:
	var p: Dictionary = s["p"]
	var rng: RandomNumberGenerator = s["rng"]
	if int(s["n"]) >= MAX_INSTANCES:
		return
	if (int(s["n"]) & 31) == 0 and s["cancel"] != null and s["cancel"].stopped():
		return
	# always draw the same random numbers, placed or not, so one rejected site does not reshuffle the rest
	var r_prob := rng.randf()
	var vi := _pick_variant(s, spec)
	var r_face := rng.randf()
	var r_yaw := rng.randf()
	var r_j1 := rng.randf_range(-1.0, 1.0)
	var r_j2 := rng.randf_range(-1.0, 1.0)
	var seed_r := rng.randf()
	if vi < 0 or r_prob > float(spec.get("prob", 1.0)):
		return
	var variants: Array = s["variants"]
	var vinfo: Dictionary = variants[vi]
	var jit: Array = spec.get("jitter", [0.0, 0.0])
	pos2 += ax * float(jit[0]) * r_j1 + cr * float(jit[1]) * r_j2
	var gz2: Vector2 = s["gz2"]
	var to_gz := gz2 - pos2
	if to_gz.length() < 1.0:
		to_gz = -(s["ub"] as Vector2)
	var yaw := _yaw_of(to_gz.normalized())
	var face := String(spec.get("face", "gz"))
	if face == "mix":
		face = ["gz", "side", "random"][int(r_face * 3.0) % 3]
	elif face == "gz_or_away":
		face = "gz" if r_face < 0.5 else "away"
	match face:
		"away":
			yaw += PI
		"side":
			yaw += PI * 0.5 * (1.0 if r_face < 0.5 else -1.0)
		"random":
			yaw = r_face * TAU
		"along":
			yaw = atan2(-ax.y, ax.x)
		"across":
			yaw = _yaw_of(ax)
		"x_gz":
			var d := to_gz.normalized()
			yaw = atan2(-d.y, d.x)
		"x_away":
			var d := -to_gz.normalized()
			yaw = atan2(-d.y, d.x)
	yaw += deg_to_rad(float(spec.get("yaw", 0.0)))
	if last and bool(spec.get("flip_last", false)):
		yaw += PI
	var yj := float(spec.get("yaw_jitter", 0.05))
	yaw += (r_yaw * 2.0 - 1.0) * yj
	var foot: float = vinfo["radius"]
	# Reserve only the new streets from optional scatter. Authored sites, the
	# original roadside set and all legacy passes retain their original rules.
	if p.get("salt_city",false) and not at_gz and not s["building_street"] and not spec.get("approach",false):
		var st:float=-pos2.y
		if st>720.-foot and st<6720.+foot and pos2.x>208.+.6*st-1.17*foot and pos2.x<5440.+foot:
			return
	if not at_gz and not bool(s["building_street"]):
		for block: Array in s["districts"]:
			var local := pos2 - (block[0] as Vector2)
			if local.length_squared() < (130.0 + foot) * (130.0 + foot):
				var across: Vector2 = block[1]
				if absf(local.dot(across)) < float(block[3]) + foot and absf(local.cross(across)) < float(block[2]) + foot:
					return
	# The close roadside set belongs to the bunker and stays put as the range turns. Keep
	# this clearance in world coordinates, including when a street crosses at an angle.
	if not at_gz and not bool(spec.get("approach", false)) and -pos2.y < float(s["road_end"]) + foot:
		if absf(pos2.x + 16.0 - 0.095 * pos2.y) < (5.0 if bool(vinfo["veg"]) else 10.1) + foot:
			return
	var check := bool(spec.get("check", true))
	# flat pieces (streets, driveways: `flat`) do not block the line of sight: a 1 m footprint there
	if not _site_ok(p, s["grid"], pos2, minf(foot, 1.0) if bool(spec.get("flat", false)) else foot, gz2, check, at_gz):
		return
	var y := TerrainMath.height(pos2.x, pos2.y)
	var pos := Vector3(pos2.x, y, pos2.y)
	var lift := maxf(float(spec.get("lift", 0.0)), 0.0)
	var cu := instance_data(p, vinfo, pos + Vector3(0, lift, 0), seed_r)
	if not append_instance(s, vi, pos, yaw, lift, cu, bool(spec.get("porch", false))):
		return
	if bool(spec.get("occupy", true)):
		_occupy(s["grid"], pos2, foot)
	if not bool(s["building_street"]) and vinfo["name"] in ["street_v0", "street_v1"]:
		var road := Vector2(cos(yaw), -sin(yaw))
		for j in range(-3, 4):
			_occupy(s["grid"], pos2 + road * 5.0 * j, 4.4 if vinfo["name"] == "street_v0" else 3.5)


## Clearance must include the complete model, including off-centre verandas,
## driveways and the outgoing wire of a post. Work in the model's XZ plane.
static func _above_shore(s: Dictionary, v: Dictionary, loc: Vector2, yaw: float) -> bool:
	var shore: float = s["shore"]
	if -loc.y < Approach.JOIN and -loc.y >= float(s["road_end"]):
		if absf(loc.x + 16.0 - Approach.SLOPE * loc.y) < 10.1 and v["family"] in ["utility_pole", "street_lamp"]:
			return false
	var ab: AABB = v["aabb"]
	var target: Vector2 = s["gz2"] - loc
	var u := target.rotated(yaw)
	var nearest := Vector2(clampf(u.x, ab.position.x, ab.end.x), clampf(u.y, ab.position.z, ab.end.z))
	return u.distance_squared_to(nearest) > shore * shore


## Shared insertion path for procedural streets and the hand-placed observation
## area. Position is the base ground point. Only lifted props need a nonzero lift.
static func append_instance(s: Dictionary, vi: int, pos: Vector3, yaw: float, lift: float,
		cu: Color, featured: bool = false) -> bool:
	if float(s.get("shore", 0.0)) > 0.0 and not _above_shore(s, s["variants"][vi], Vector2(pos.x, pos.z), yaw):
		return false
	var bs := Basis(Vector3.UP, yaw)
	if lift > 0.0:
		bs = bs.scaled(Vector3.ONE * (1.0 + lift * LIFT_K))
	var buckets: Dictionary = s["buckets"]
	if not buckets.has(vi):
		var transforms: Array[Transform3D] = []
		buckets[vi] = {"variant": vi, "n": 0, "xf": transforms, "positions": PackedVector3Array(), "data": PackedColorArray()}
	var b: Dictionary = buckets[vi]
	b["xf"].append(Transform3D(bs, pos))
	b["positions"].append(pos)
	b["data"].append(cu)
	b["n"] = int(b["n"]) + 1
	var seed_gpu := cu.a - floorf(cu.a)
	if featured:
		s["porch_lots"][int(s["n"])] = true
	(s["objects"] as Array).append([vi, cu.g, cu.r, seed_gpu])
	(s["places"] as Array).append([pos, yaw, vi, cu.g, cu.r])
	(s["inst"] as Array).append([pos, yaw, vi, cu, lift])
	s["n"] = int(s["n"]) + 1
	return true


## Log-log table radius -> peak overpressure: BlastPhysics.radius_for_pressure inverted at 160
## pressures from 1e5 to 0.005 psi (strictly increasing radii). [PackedFloat64Array lr, lp].
static func psi_table(w_blast: float, surface: bool, conventional: bool) -> Array:
	var lrs := PackedFloat64Array()
	var lps := PackedFloat64Array()
	var n := 160
	for i in n:
		var lp := lerpf(log(1.0e5), log(0.005), float(i) / (n - 1))
		var r := BlastPhysics.radius_for_pressure(w_blast, exp(lp), surface, conventional)
		var lr := log(maxf(r, 1e-3))
		if lrs.size() > 0 and lr <= lrs[lrs.size() - 1]:
			continue
		lrs.append(lr)
		lps.append(lp)
	return [lrs, lps]


## Fluence (cal/cm2) as the integer part of INSTANCE_CUSTOM.w: 8 log2(100 Q) rounded (9 % steps from
## 0.01 to 9999 cal/cm2: the flash lights objects 20 km away, which get ~0.05 cal/cm2), 0 for none.
static func q_code(q: float) -> float:
	if q < 0.0095:
		return 0.0
	return clampf(roundf(8.0 * log(q * 100.0) / log(2.0)), 1.0, 200.0)


static func q_decode(code: float) -> float:
	var c := floorf(code)
	return pow(2.0, c / 8.0) * 0.01 if c > 0.5 else 0.0


## INSTANCE_CUSTOM of one object: arrival (s), psi (>= 999 obliterated), ignition time (s, -1
## never), fluence code (q_code) + seed, packed as float32 (the shader reads the same seed).
static func instance_data(p: Dictionary, vinfo: Dictionary, pos: Vector3, seed_r: float) -> Color:
	var burst: Vector3 = p["burst"]
	var gz: Vector3 = p["gz"]
	var sample := pos + Vector3(0, float(vinfo["center_h"]), 0)
	var slant := maxf(sample.distance_to(burst), 0.5)
	var ground_d := Vector2(sample.x - gz.x, sample.z - gz.z).length()
	var psi := psi_at(p, slant)
	var arr := arrival_at(p, slant)
	var fb_r: float = p["fb_r"]
	var crater_r: float = p["crater_r"]
	var hob: float = p["hob"]
	if (fb_r > 0.0 and slant < fb_r * 0.92) or (crater_r > 0.0 and ground_d < crater_r * 1.35):
		psi = 1000.0
	var q := 0.0
	if bool(p["nuclear"]) and hob >= 0.0:
		q = BlastPhysics.thermal_fluence(float(p["w"]), slant, float(p["humidity"]))
	if fb_r > 0.0 and slant < fb_r * 1.3 and hob >= 0.0:
		q = maxf(q, 60.0)
	q = minf(q, 9999.0)
	var wv := f32(q_code(q) + seed_r * 0.999)
	psi = minf(psi, 1000.0)
	var fire := fire_start(p, vinfo, q, psi, arr, wv - floorf(wv))
	return Color(arr, psi, fire, wv)


## Time (s) the object starts to burn, -1 never: the thermal ignition of its most ignitable material
## (curtains behind the windows, upholstery, dry plants; rv2_thermal.gd, G&D tables 7.35 / 7.40 by
## yield, times the variant's ignite_k), or a fire started by the blast in a wrecked object (stoves,
## fuel, wiring; probability per family, seeded), whichever comes first. Obliterated objects do not burn.
static func fire_start(p: Dictionary, vinfo: Dictionary, q: float, psi: float, arr: float, seed: float) -> float:
	if psi >= 999.0:
		return -1.0
	var th: Dictionary = Thermal.family(String(vinfo["family"]))
	var t := -1.0
	var mat := String(th["ignite"])
	if mat != "" and q > 0.0 and bool(p["nuclear"]):
		var k := float(vinfo["ignite_k"])
		var thr := Thermal.threshold(mat, float(p["w"])) * (k if k > 0.0 else 1.0)
		t = ign_time(p, q, thr)
	var pb := float(th["blast_fire"])
	if pb > 0.0:
		var cls := int(th["fire"])
		if Fx.state_of(vinfo, psi, seed) >= (1 if cls == 5 else 2) and Fx.rr(seed, 13.0) < pb:
			var u := Fx.rr(seed, 14.0)
			var tb := arr + (0.3 + 2.5 * u if cls == 5 else 1.5 + 22.0 * u * u)
			t = tb if t < 0.0 else minf(t, tb)
	return t


static func f32(x: float) -> float:
	var a := PackedFloat32Array([x])
	return a[0]


static func psi_at(p: Dictionary, slant: float) -> float:
	var lrs: PackedFloat64Array = p["psi_lr"]
	var lps: PackedFloat64Array = p["psi_lp"]
	var lr := log(maxf(slant, 0.01))
	var n := lrs.size()
	if n < 2:
		return BlastPhysics.overpressure(float(p["w_blast"]), slant, bool(p["surface"]), bool(p["conventional"]))
	if lr <= lrs[0]:
		return exp(lps[0])
	if lr >= lrs[n - 1]:
		return exp(lps[n - 1] - (lr - lrs[n - 1]))
	var lo := 0
	var hi := n - 1
	while hi - lo > 1:
		var mid := (lo + hi) >> 1
		if lrs[mid] <= lr:
			lo = mid
		else:
			hi = mid
	var f := (lr - lrs[lo]) / (lrs[hi] - lrs[lo])
	return exp(lerpf(lps[lo], lps[hi], f))


static func arrival_at(p: Dictionary, slant: float) -> float:
	return BlastPhysics.arrival_time(float(p["w"]), maxf(slant, 0.01), bool(p["surface"]), bool(p["conventional"]))


static func ring_r(p: Dictionary, p_psi: float) -> float:
	var R := BlastPhysics.radius_for_pressure(float(p["w_blast"]), p_psi, bool(p["surface"]), bool(p["conventional"]))
	var h := maxf(float(p["hob"]), 0.0) + 2.0
	if R <= h:
		return -1.0
	return sqrt(R * R - h * h)


static func th_frac(x: float) -> float:
	if x <= 0.0:
		return 0.0
	return BlastPhysics.thermal_fraction(1.0, x * BlastPhysics.t_second_max(1.0))


static func ign_time(p: Dictionary, q: float, thr: float) -> float:
	if thr <= 0.0 or q <= thr:
		return -1.0
	var target := thr / q
	var lo := 0.0
	var hi := 100.0
	for i in 34:
		var mid := 0.5 * (lo + hi)
		if th_frac(mid) < target:
			lo = mid
		else:
			hi = mid
	return hi * float(p["t2"])


static func _yaw_of(d: Vector2) -> float:
	# yaw that maps local +Z onto the 2D world direction d (x, z)
	return atan2(d.x, d.y)


static func _site_ok(p: Dictionary, grid: Dictionary, xz: Vector2, foot: float, gz2: Vector2, check: bool, at_gz: bool) -> bool:
	if xz.y > 0.0:
		return false
	if xz.length() < 300.0 + foot:
		return false
	var gl := gz2.length()
	if gl > 1.0 and not at_gz:
		var t := xz.dot(gz2) / (gl * gl)
		if t > 0.0 and t < 1.0:
			var perp := (xz - gz2 * t).length()
			if perp < 20.0 + foot + 0.005 * t * gl:
				return false
	if not at_gz and xz.distance_to(gz2) < float(p["r_min"]) * 0.9:
		return false
	if TerrainMath.normal_at(xz.x, xz.y, 4.0).y < 0.985:
		return false
	return not check or _grid_free(grid, xz, foot)


static func _area_ok(xz: Vector2) -> bool:
	if TerrainMath.mountain_mask(xz.x, xz.y) > 0.02:
		return false
	if xz.y > 0.0 or xz.length() < 250.0:
		return false
	if xz.length() > 190000.0:
		return false
	return TerrainMath.normal_at(xz.x, xz.y, 4.0).y > 0.985


static func _grid_free(grid: Dictionary, xz: Vector2, r: float) -> bool:
	var reach := int(ceil((r + 50.0) / GRID))
	var cx := floori(xz.x / GRID)
	var cz := floori(xz.y / GRID)
	for dx in range(-reach, reach + 1):
		for dz in range(-reach, reach + 1):
			var arr: Variant = grid.get(Vector2i(cx + dx, cz + dz))
			if arr == null:
				continue
			for e: Vector3 in arr:
				if xz.distance_to(Vector2(e.x, e.y)) < r + e.z:
					return false
	return true


static func _occupy(grid: Dictionary, xz: Vector2, r: float) -> void:
	var key := Vector2i(floori(xz.x / GRID), floori(xz.y / GRID))
	if not grid.has(key):
		grid[key] = []
	(grid[key] as Array).append(Vector3(xz.x, xz.y, r))

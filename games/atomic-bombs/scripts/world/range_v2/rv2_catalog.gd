extends RefCounted
## Range v2 asset catalog: assets/range_v2/catalog.json (written by tools/rangegen/build.py) and the
## resources it names, loaded once per run and shared (meshes per variant and LOD, the per-variant
## part table as an RGBA32F texture, the trajectory LUT, the three texture arrays, per-layer tile
## sizes). Main thread only (resource loading + scene instancing).

const CATALOG := "res://assets/range_v2/catalog.json"
const N_LAYERS := 48
## night-light kinds (range_v2_body.gdshaderinc NK_*): lit windows of homes, of works / offices,
## street-lamp refractors (incandescent / mercury vapour)
const NIGHT_NONE := 0
const NIGHT_HOME := 1
const NIGHT_WORKS := 2
const NIGHT_LAMP_WARM := 3
const NIGHT_LAMP_MERCURY := 4
const NIGHT_FAMILIES := {
	"frame_house": NIGHT_HOME, "ranch_house": NIGHT_HOME, "brick_house": NIGHT_HOME, "block_house": NIGHT_HOME,
	"precast_house": NIGHT_HOME, "motel": NIGHT_HOME, "soviet_brick": NIGHT_HOME, "gas_station": NIGHT_WORKS,
	"rc_frame": NIGHT_WORKS, "factory": NIGHT_WORKS, "gusak": NIGHT_WORKS, "utility_building": NIGHT_WORKS,
	"hangar": NIGHT_WORKS, "grain_elevator": NIGHT_WORKS, "bunker": NIGHT_WORKS,
}
## tall structures with a red obstruction beacon on top
const BEACON_FAMILIES := ["shot_tower", "water_tower", "grain_elevator", "factory", "camera_tower", "gusak"]

static var _shared: RefCounted = null

var ok := false
var error := ""
## One entry per variant, in catalog order: {name, family, group, meshes: [Mesh x3], parts: ImageTexture,
## n_parts, size, radius, height, center_h, ignite, ignite_k, smoke, rack: Vector4, rack_p_hi, aabb: AABB,
## veg: Dictionary (vegetation meta, {} otherwise), cards (bool: alpha-tested vegetation cards),
## lights: Array of Vector3 (lamp positions), tower_height, cell (placement cell size m),
## glass_plo (lowest glass-part threshold, psi; 0: no glass), n_glass (glass parts), beacon (Vector3
## object-space top of a tall structure for its red obstruction light, or Vector3(INF..) for none),
## span (utility-pole wire span m, 0 otherwise), night (night-light kind, see NIGHT_*)}
var variants: Array = []
var by_family := {}            # family name -> PackedInt32Array of variant indices
var automatic := {}            # excludes road junctions, end posts and other specific pieces
var lut: ImageTexture
var lut_meta := Vector4(-4.0, 3.0, 3.0, 0.0)
var albedo: Texture
var normal: Texture
var orm: Texture
var layer_tile := PackedVector2Array()
var layer_metal := PackedFloat32Array()
var veg_albedo: Texture        # vegetation card arrays (tools/rangegen/families/vegetation/_bake.py)
var veg_normal: Texture


static func get_shared() -> RefCounted:
	if _shared == null:
		_shared = (load("res://scripts/world/range_v2/rv2_catalog.gd") as GDScript).new()
		_shared.call("_load")
	return _shared


func _load() -> void:
	var f := FileAccess.open(CATALOG, FileAccess.READ)
	if f == null:
		error = "no catalog " + CATALOG
		push_error("range v2: " + error)
		return
	var cat: Variant = JSON.parse_string(f.get_as_text())
	if not (cat is Dictionary):
		error = "catalog is not valid JSON"
		push_error("range v2: " + error)
		return
	var vs: Dictionary = cat["variants"]
	var names: Array = vs.keys()
	names.sort()
	for nm: String in names:
		var e: Dictionary = vs[nm]
		var meshes: Array[Mesh] = []
		for p: String in e["lods"]:
			var m := _mesh_of(p)
			if m == null:
				error = "missing mesh " + p
				push_error("range v2: " + error)
				return
			meshes.append(m)
		var n_parts := int(e["part_count"])
		var tab := PackedFloat32Array(e["part_table"])
		if tab.size() != n_parts * 24:
			error = "%s: part table size %d" % [nm, tab.size()]
			push_error("range v2: " + error)
			return
		var img := Image.create_from_data(6, n_parts, false, Image.FORMAT_RGBAF, tab.to_byte_array())
		var rk: Array = e.get("rack", [2.9, 0.5, 0.2, 0.75])
		var ab: Array = e["aabb"]
		var lo := Vector3(ab[0][0], ab[0][1], ab[0][2])
		var hi := Vector3(ab[1][0], ab[1][1], ab[1][2])
		var fam := String(e["family"])
		var vi := variants.size()
		var veg: Dictionary = e.get("veg", {})
		var lights: Array = []
		for l: Array in e.get("lights", []):
			lights.append(Vector3(l[0], l[1], l[2]))
		if bool(veg.get("cards", false)) and veg_albedo == null:
			var arrs: Dictionary = veg.get("arrays", {})
			veg_albedo = load(String(arrs.get("albedo", "")))
			veg_normal = load(String(arrs.get("normal", "")))
		# lowest glass threshold (part table texel 0 .w = mode, texel 1 .w = p_lo; mode 1 = GLASS)
		var glass_plo := 0.0
		var n_glass := 0
		for k in n_parts:
			if int(tab[k * 24 + 3] + 0.5) == 1:
				var pl := tab[k * 24 + 7]
				glass_plo = pl if n_glass == 0 else minf(glass_plo, pl)
				n_glass += 1
		var beacon := Vector3(INF, INF, INF)
		if BEACON_FAMILIES.has(fam):
			beacon = _top_point(meshes[1])
		var night := int(NIGHT_FAMILIES.get(fam, NIGHT_NONE))
		if fam == "street_lamp":
			night = NIGHT_LAMP_WARM if String(e.get("variant", "")) == "v0" else NIGHT_LAMP_MERCURY
		variants.append({
			"name": nm, "family": fam, "group": String(e["group"]), "meshes": meshes,
			"parts": ImageTexture.create_from_image(img), "n_parts": n_parts, "parts_info": e.get("parts", []),
			"size": float(e.get("size", 10.0)), "radius": float(e.get("radius", 6.0)),
			"height": float(e.get("height", 8.0)), "center_h": float(e.get("center_h", 2.5)),
			"ignite": String(e.get("ignite", "")), "ignite_k": float(e.get("ignite_k", 1.0)),
			"smoke": float(e.get("smoke", 0.0)),
			"rack": Vector4(rk[0], rk[1], rk[2], rk[3]), "rack_p_hi": float(e.get("rack_p_hi", 4.8)),
			"aabb": AABB(lo, hi - lo), "veg": veg, "cards": bool(veg.get("cards", false)), "lights": lights,
			"tower_height": float(e.get("tower_height", 0.0)),
			"glass_plo": glass_plo, "n_glass": n_glass, "beacon": beacon, "night": night,
			"span": float(e.get("span", 0.0)),
		})
		if not by_family.has(fam):
			by_family[fam] = PackedInt32Array()
		var arr: PackedInt32Array = by_family[fam]
		arr.append(vi)
		by_family[fam] = arr
		if not bool(e.get("fixed", false)):
			var pool: PackedInt32Array = automatic.get(fam, PackedInt32Array())
			pool.append(vi)
			automatic[fam] = pool
	# trajectory LUT
	var lm: Dictionary = cat["lut"]
	var bytes := FileAccess.get_file_as_bytes(String(lm["file"]))
	var nk := int(lm["nk"])
	var nt := int(lm["nt"])
	if bytes.size() != nk * nt * 16:
		error = "traj_lut.bin size %d" % bytes.size()
		push_error("range v2: " + error)
		return
	lut = ImageTexture.create_from_image(Image.create_from_data(nt, nk, false, Image.FORMAT_RGBAF, bytes))
	lut_meta = Vector4(float(lm["logk0"]), float(lm["logk1"]), float(lm["t_end"]), 0.0)
	# texture arrays and per-layer tiles
	var tx: Dictionary = cat["textures"]
	albedo = load(String(tx["files"]["albedo"]))
	normal = load(String(tx["files"]["normal"]))
	orm = load(String(tx["files"]["orm"]))
	layer_tile.resize(N_LAYERS)
	layer_metal.resize(N_LAYERS)
	for i in N_LAYERS:
		layer_tile[i] = Vector2(1.0, 1.0)
	for m: Dictionary in cat["materials"]:
		var id := int(m["id"])
		if id < N_LAYERS:
			layer_tile[id] = Vector2(float(m["tile"][0]), float(m["tile"][1]))
			layer_metal[id] = float(m.get("metal", 0.0))
	ok = albedo != null and normal != null and orm != null and not variants.is_empty()
	for v: Dictionary in variants:
		if bool(v["cards"]) and (veg_albedo == null or veg_normal == null):
			ok = false
	if not ok:
		error = "texture arrays or variants missing"
		push_error("range v2: " + error)


static func _mesh_of(path: String) -> Mesh:
	var ps := load(path) as PackedScene
	if ps == null:
		return null
	var root := ps.instantiate()
	var m: Mesh = null
	var stack: Array[Node] = [root]
	while not stack.is_empty() and m == null:
		var nd: Node = stack.pop_back()
		if nd is MeshInstance3D:
			m = (nd as MeshInstance3D).mesh
		for c in nd.get_children():
			stack.append(c)
	root.free()
	return m


## Object-space centre of the topmost vertices of a mesh (within 0.25 m of the highest one): where a
## beacon sits on a tower, a tank or a chimney.
static func _top_point(m: Mesh) -> Vector3:
	var top := -INF
	var acc := Vector3.ZERO
	var n := 0
	for si in m.get_surface_count():
		var vtx: PackedVector3Array = m.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]
		for p in vtx:
			top = maxf(top, p.y)
	for si in m.get_surface_count():
		var vtx: PackedVector3Array = m.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]
		for p in vtx:
			if p.y > top - 0.25:
				acc += p
				n += 1
	if n == 0:
		return Vector3(INF, INF, INF)
	var c := acc / n
	return Vector3(c.x, top + 0.25, c.z)


## Plain-data copy of what the layout worker needs (no resources: safe to read on a thread).
func worker_info() -> Dictionary:
	var vs: Array = []
	for v: Dictionary in variants:
		var ab: AABB = v["aabb"]
		vs.append({"name": v["name"], "family": v["family"], "group": v["group"], "radius": v["radius"],
			"center_h": v["center_h"], "ignite": v["ignite"], "ignite_k": v["ignite_k"], "height": v["height"],
			"size": v["size"], "smoke": v["smoke"], "aabb": ab, "length": ab.size.z,
			"tower_height": v["tower_height"], "rack": v["rack"], "rack_p_hi": v["rack_p_hi"],
			"glass_plo": v["glass_plo"], "n_glass": v["n_glass"], "beacon": v["beacon"], "night": v["night"],
			"lights": (v["lights"] as Array).duplicate(), "span": v["span"], "veg": not (v["veg"] as Dictionary).is_empty()})
	return {"variants": vs, "by_family": by_family.duplicate(true), "automatic": automatic.duplicate(true)}

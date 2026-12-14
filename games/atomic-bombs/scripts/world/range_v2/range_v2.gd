extends Node3D
## Range v2 runtime (the default range; `--range v1` selects scripts/world/range_objects.gd).
##
## Pre-fractured assets from tools/rangegen (assets/range_v2/catalog.json) are placed in groups on
## the range and drawn in batches by variant and LOD. Each active camera can
## request a higher LOD for an individual prop (150, 20 and 1.5 pixels at
## 2560 wide) including during split-screen shots. Batches stream only changed
## members. Every motion happens in shaders/range_v2.gdshader as a pure function
## of g_blast_age; per instance the CPU stores (arrival s, peak psi, ignition s, fluence + seed) in
## INSTANCE_CUSTOM, exactly like v1.
##
## Setup runs off the main thread: placement and the MultiMesh buffers are built in the
## WorkerThreadPool (rv2_layout.gd), the nodes are created on the main thread from the finished
## placement data (rv2_batch.gd). opts.sync = true (the shot rig) finishes in
## setup(). psi_at / arrival_at / rings work as soon as setup() returns; instance_total and
## damage_summary once the layout is committed (is_ready()).
##
## API (v1-compatible; main.gd duck-types it):
##   setup(gz, w_kt, hob, surface, humidity, opts := {}), clear(), set_age(age), rings(),
##   instance_total(), damage_summary(age), psi_at(slant), arrival_at(slant), state_for(v, psi, seed),
##   rr(seed, k), is_ready()
## plus, for the sound workstream and the night (scripts/world/range_v2/README.md):
##   events(), events_between(t0, t1), lights(), fires(), video_objects(), layout_id(), layout_ready
## opts: as v1 (nuclear, conventional, blast_scale, fireball_r, crater_r, exclude_r, density, seed)
##   plus sync (bool: build at once, the shot rig), tower (bool: a tower shot, the shot tower
##   stands at ground zero) and wind (Vector3 or [x, z] m/s: the ambient wind of the bomb profile,
##   which bends the smoke columns like the cloud drifts).
##
## Thermal pulse, fires, night (rv2_thermal.gd, rv2_fx.gd, shaders/range_v2_fx / _glow): before the
## front, lit faces char and blister and smoke by the G&D material thresholds at the bomb's yield,
## curtains / upholstery / dry plants ignite; afterwards a few large smoke columns rise over the
## burning cells and stay; at night windows, street lamps and beacons are lit and go out as the front
## reaches each of them (arcs on the power lines); a small pool of real OmniLights follows the camera
## (the nearest lamps and fires).
## Debug (command line, after `--`): --rv2_cam PSI [--rv2_cam_family a,b --rv2_cam_d M --rv2_cam_h M --rv2_cam_fov DEG
##   --rv2_cam_side 1|-1 --rv2_cam_look_h M --rv2_cam_angle DEG] aims the current camera at the placed
##   house closest to PSI on every set_age (shot rig views side/low/cine; --rv2_cam_angle: the doorstep
##   view, on the ground-zero side DEG off the blast line), --rv2_cam_hero selects the porch lot.
##   --rv2_debug_lod tints by LOD; --rv2_lod N
##   forces one LOD everywhere; --rv2_shadow_lods N: only LODs below N cast shadows (default 2);
##   --rv2_meter 1: review cameras inside the range meter the flash at the camera (meter_local).

## Published on the main thread once per completed layout, including synchronous setup.
signal layout_ready

const Catalog := preload("res://scripts/world/range_v2/rv2_catalog.gd")
const Layout := preload("res://scripts/world/range_v2/rv2_layout.gd")
const SHADER := preload("res://shaders/range_v2.gdshader")
const SHADER_VEG := preload("res://shaders/range_v2_veg.gdshader")
const SHADER_FX := preload("res://shaders/range_v2_fx.gdshader")
const SALT_VOLUME := preload("res://shaders/salt_volume.gdshader")
const SHADER_GLOW := preload("res://shaders/range_v2_glow.gdshader")
const SHADER_FLAME := preload("res://shaders/range_v2_flame.gdshader")
const SHADER_CONTACT := preload("res://shaders/range_v2_contact.gdshader")
const SHADER_REMAINS := preload("res://shaders/range_v2_remains.gdshader")
const SHADER_PANES := preload("res://shaders/range_v2_panes.gdshader")
const Remains := preload("res://scripts/world/range_v2/rv2_remains.gd")
const Thermal := preload("res://scripts/world/range_v2/rv2_thermal.gd")
const Fx := preload("res://scripts/world/range_v2/rv2_fx.gd")
const LAYOUT_PATH := "res://data/range_v2_layout.json"

const Batch := preload("res://scripts/world/range_v2/rv2_batch.gd")
const COMMIT_BUDGET_MS := 3.5   # review c1: <= 3-4 ms per frame (one bucket may overshoot by ~0.2 ms)
const TH_N := 32
const TH_LO := -2.0
const TH_HI := 2.0
const FREE_SLICE := 400        # old MultiMesh nodes freed per frame after a clear() (~1.5 ms)
const POOL_N := 16             # real OmniLights for the nearest lamps / fires
const POOL_R := 700.0          # ... within this distance of the camera
## Range objects use layer 20 so the shared key can include them but exclude the bunker.
const FLASH_LAYER := 1 << 19
const FLASH_MIN_E := 2.0e-4
var flash_gain := 1.0

var density := 1.0
var terrain_match := true
## Debris heap height (m) of a destroyed building: the rubble piles on its own footprint (review c1:
## "heap 1.5-2.5 m"; Glasstone & Dolan Fig 5.12-5.18, the Cue houses at 5 psi).
const HEAP_H := Fx.HEAP_H
const SLIDE_K := Fx.SLIDE_K
## Armoured vehicles: below ~11 psi only stowage, fenders, antennas and paint go (G&D Table 5.139).
const ARMOURED := ["tank_t34", "tank_t54", "apc_btr152", "howitzer_m30"]
## Review cameras inside the range (--rv2_meter 1): the exposure meters the light of the flash on the
## ground in front of the camera (a camera standing in the town, not the bunker observer's eye):
## base / (1 + c e base), c 6 near the pulse maximum, 2 (mid grey) for the glowing fireball after it.
## Off in the game. Sets EnvironmentCtl.exposure_override only while the flash is on.
var meter_local := false
var _metered := false
var flash_tint_gain := 1.0
var fire_gain := 1.0
## >= 0: freezes the ambient wind clock of the vegetation sway (determinism tests); < 0: TIME
var ambient_time := -1.0:
	set(v):
		ambient_time = v
		for arr: Array in _mats:
			for m: ShaderMaterial in arr:
				m.set_shader_parameter("ambient_time", v)
		if _glow_mat != null:
			_glow_mat.set_shader_parameter("ambient_time", v)

var _cat: RefCounted = null
var lod_materials := false      # enable per-LOD debug tinting for the review rig
var _mats: Array = []           # Per variant. One shared, or three LODs and an optional close glass overlay.
var _nodes: Array[Node] = []
var _holder: Node3D = null       # parent of the current MultiMesh nodes
var _dying: Array = []           # [holder, its nodes, hidden through the tree] of cleared layouts, freed a slice per frame
var _key := ""                   # inputs of the current layout (an identical setup() keeps it)
var _layout_cache: Dictionary = {}   # data/range_v2_layout.json, parsed once (read-only for the worker)
var _info_cache: Dictionary = {}     # the catalog's worker_info, built once
var _psi_key := ""
var _mmis: Array = []            # [MultiMeshInstance3D, variant, lod]
var _objects: Array = []         # [variant, psi, arrival, seed_gpu]
var _places: Array = []          # [pos, yaw, variant, psi, arrival]
var _rings: Array = []
var _job: Dictionary = {}
var _task := -1
var _retiring := -1
var _queued := false
var _cancel: Layout.Cancellation
var _ready_flag := false
var _generation := 0
var _video_objects: Array = []
var _age := -1.0
var _lenses: Array = []
var _batches: Array[Batch] = []
var _cameras: Array[Camera3D] = []
var _lod_ms := 0.0
var _focus := Vector3(INF, INF, INF)
var _terrain: Node = null
var _height_grid := preload("res://scripts/world/terrain_height_grid.gd").new()
var _terrain_searched := false
var _forced_lod := -1
var _shadow_lods := 2           # LODs below this cast shadows (--rv2_shadow_lods N: debug / profiling)

var _gz := Vector3.ZERO
var _burst := Vector3.ZERO
var _w := 1.0
var _w_blast := 1.0
var _hob := 0.0
var _surface := false
var _conventional := false
var _nuclear := true
var _t2 := 0.1
var _psi_lr := PackedFloat64Array()
var _psi_lp := PackedFloat64Array()
var _setup_ms := 0.0
var _commit_ms := 0.0
var _commit_max_ms := 0.0
var _commit_frames := 0
var _pending: Array = []
var _pending_i := 0
var _fx_mat: ShaderMaterial = null
var _glow_mat: ShaderMaterial = null
var _flame_mat: ShaderMaterial = null
var _contact_mat: ShaderMaterial = null
var _remains_mat: ShaderMaterial = null
var _fx_nodes: Array[Node] = []
var _ev_t := PackedFloat32Array()
var _ev_pos := PackedVector3Array()
var _ev_type := PackedByteArray()
var _ev_size := PackedFloat32Array()
var _ev_source := PackedInt32Array()
var _lights: Array = []
var _fires: Array = []
var _wind := Vector3(2.5, 0.0, -1.5)
var _pool: Array[OmniLight3D] = []
var _th_keys := {}
var _humidity := 0.5
# Shared frame data for the local smoke.
var _no_fx := false
var _frame_img: Image = null
var _frame_tex: ImageTexture = null
var _frame_data := PackedFloat32Array()


func _ready() -> void:
	for node in get_tree().root.find_children("*", "Camera3D", true, false):
		_track_camera(node)
	get_tree().node_added.connect(_track_camera)
	top_level = true
	global_transform = Transform3D.IDENTITY
	if Args.has("rv2_lod"):
		_forced_lod = clampi(Args.get_int("rv2_lod", 0), 0, 2)
	if Args.has("rv2_shadow_lods"):
		_shadow_lods = clampi(Args.get_int("rv2_shadow_lods", 2), 0, 3)
	_no_fx = Args.get_int("rv2_fx", 1) == 0
	meter_local = Args.get_int("rv2_meter", 0) != 0


func _track_camera(node: Node) -> void:
	if node is Camera3D and not _cameras.has(node):
		_cameras.append(node)


func _exit_tree() -> void:
	if get_tree().node_added.is_connected(_track_camera):
		get_tree().node_added.disconnect(_track_camera)
	_cameras.clear()
	_cancel_worker()
	_wait_task()
	_height_grid.shutdown()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_dying.clear()   # the hidden holders are children: freed with the node


## Frees a slice of the hidden nodes of cleared layouts (through the node list: get_child() after
## each removal would rebuild the parent's child cache, O(n) per call), then their arrays a slice of
## elements per frame.
func _free_dying() -> void:
	var budget := FREE_SLICE
	var elems := FREE_SLICE * 8
	while budget > 0 and elems > 0 and not _dying.is_empty():
		var e: Array = _dying[0]
		var nodes: Array = e[1]
		while budget > 0 and not nodes.is_empty():
			var n: Node = nodes.pop_back()
			if is_instance_valid(n):
				n.free()
			budget -= 1
		if not nodes.is_empty():
			break
		for a: Array in e[3]:
			var k := mini(a.size(), elems)
			a.resize(a.size() - k)
			elems -= k
			if elems <= 0:
				break
		var done := true
		for a: Array in e[3]:
			if not a.is_empty():
				done = false
		if done:
			if e[0] != null and is_instance_valid(e[0]):
				(e[0] as Node3D).free()
			_dying.pop_front()


# =================================================================== public API

func setup(gz: Vector3, w_kt: float, hob: float, surface: bool, humidity: float, opts: Dictionary = {}) -> void:
	var t0 := Time.get_ticks_usec()
	# the layout is a pure function of these inputs: a launch of the bomb already placed for the menu
	# keeps it (no work, no hitch); opts.force rebuilds anyway
	var o2 := opts.duplicate()
	o2.erase("sync")
	o2.erase("force")
	var game: Node = get_node_or_null("/root/Game")
	var dens := density
	if game != null and not opts.has("density"):
		dens = [0.55, 0.8, 1.0, 1.25][clampi(int(game.get("quality")), 0, 3)]
	var key := var_to_str([gz, w_kt, hob, surface, humidity, o2, dens])
	if key == _key and not bool(opts.get("force", false)) and (_ready_flag or _task >= 0 or _queued or not _pending.is_empty()):
		if bool(opts.get("sync", false)):
			_wait_task()
			if not _ready_flag:
				_commit(0.0)
		_setup_ms = (Time.get_ticks_usec() - t0) / 1000.0
		return
	clear()
	_key = key
	if _cat == null:
		_cat = Catalog.get_shared()
	if not bool(_cat.get("ok")):
		push_error("range v2: catalog not available (%s)" % str(_cat.get("error")))
		return
	_gz = gz
	_w = maxf(w_kt, 1e-7)
	_hob = hob
	_humidity = humidity
	_surface = surface
	_nuclear = bool(opts.get("nuclear", w_kt >= 0.05))
	_conventional = bool(opts.get("conventional", not _nuclear))
	_w_blast = _w * float(opts.get("blast_scale", 1.0))
	var hob_eff := maxf(hob, 0.0)
	_burst = gz + Vector3(0, hob_eff, 0)
	var wv: Variant = opts.get("wind", Vector3(2.5, 0.0, -1.5))
	if wv is Array and (wv as Array).size() >= 2:
		_wind = Vector3(float(wv[0]), 0.0, float(wv[1]))
	elif wv is Vector3:
		_wind = wv
	var fb_r := 0.0
	if _nuclear:
		_t2 = BlastPhysics.t_second_max(_w)
		fb_r = float(opts.get("fireball_r", BlastPhysics.fireball_r_max(_w, surface)))
	else:
		var kg := _w * 1.0e6
		_t2 = maxf(BlastPhysics.conventional_fireball_duration(kg) * 0.3, 0.01)
		fb_r = float(opts.get("fireball_r", BlastPhysics.conventional_fireball_radius(kg)))
	if hob < 0.0:
		fb_r = float(opts.get("fireball_r", 0.0))
	var fb_ground := sqrt(maxf(fb_r * fb_r - hob_eff * hob_eff, 0.0))
	var def_crater := 0.0
	if surface or hob < 0.0:
		if _nuclear:
			def_crater = BlastPhysics.crater_radius_nuclear(_w)
		else:
			def_crater = BlastPhysics.crater_diameter_conventional(_w * 1000.0) * 0.5
	var crater_r := float(opts.get("crater_r", def_crater))
	density = clampf(float(opts.get("density", dens)), 0.2, 400.0)
	var seed_v: int = int(opts.get("seed", hash(Vector3i(roundi(gz.x), roundi(gz.z), roundi(log(_w) * 100.0)))))
	var r_min := maxf(maxf(fb_ground * 1.15, crater_r * 1.6), 8.0)
	# The lagoon mesh ends at 1.02 and the transition in the sand at 1.05.
	# Include the bank, then test each oriented footprint against its edge.
	var pond := float(opts.get("exclude_r", 0.0))
	var shore := 1.05 * pond + 1.25 if pond > 0.0 else 0.0
	r_min = maxf(r_min, shore)
	var pk := var_to_str([_w_blast, _surface, _conventional])
	if pk != _psi_key:
		_psi_lr = PackedFloat64Array()
		_psi_lp = PackedFloat64Array()
		_psi_key = pk
	# warm BlastPhysics' lazily built static tables on the main thread before the worker reads them
	BlastPhysics.thermal_fraction(1.0, 0.01)
	if _layout_cache.is_empty():
		var lf := FileAccess.open(LAYOUT_PATH, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(lf.get_as_text()) if lf != null else null
		if parsed is Dictionary:
			_layout_cache = parsed
		else:
			push_error("range v2: bad layout " + LAYOUT_PATH)
	if _info_cache.is_empty():
		_info_cache = _cat.call("worker_info")
	var layout: Dictionary = _layout_cache
	_job = {
		"observation_set": bool(opts.get("observation_set",false)),
		"salt_city": not (Args.has("v2_base") or Args.has("v3_probe") or Args.has("no_city")),
		"seed": seed_v, "info": _info_cache, "layout": layout, "gz": gz, "burst": _burst,
		"w": _w, "w_blast": _w_blast, "hob": hob, "surface": surface, "conventional": _conventional,
		"nuclear": _nuclear, "humidity": humidity, "t2": _t2, "fb_r": fb_r, "crater_r": crater_r,
		"r_min": r_min, "density": density, "shore": shore,
		"tower": bool(opts.get("tower", false)),
	}
	if not _psi_lr.is_empty():
		_job["psi_lr"] = _psi_lr
		_job["psi_lp"] = _psi_lp
	_ensure_materials()
	_update_material_params()
	if bool(opts.get("sync", false)):
		_wait_task()
		Layout.run(_job)
		_commit(0.0)
	else:
		_queued = true
		_job["queued_us"] = Time.get_ticks_usec()
		_start_worker()
	_setup_ms = (Time.get_ticks_usec() - t0) / 1000.0


func clear() -> void:
	_cancel_worker()
	# Hiding a small set of batches takes a fraction of a millisecond. One
	# material per variant can be reused immediately. Free the nodes and large
	# placement arrays over several frames.
	if _holder != null:
		_holder.visible = false
	if _holder != null or not _job.is_empty() or not _mmis.is_empty():
		_dying.append([_holder, _nodes, false, [_mmis, _job.get("objects", _objects),
			_job.get("places", _places), _job.get("buckets", []), _job.get("audio_events", [])]])
	_holder = null
	_nodes = []
	_mmis = []
	_objects = []
	_places = []
	_video_objects = []
	if _metered:
		_meter(0.0)
	# the effect nodes are hidden now and freed with the slices (freeing them here can cost ms)
	for n in _fx_nodes:
		if is_instance_valid(n):
			(n as Node3D).visible = false
	if not _fx_nodes.is_empty():
		_dying.append([null, _fx_nodes, true, []])
	_fx_nodes = []
	_ev_t = PackedFloat32Array()
	_ev_pos = PackedVector3Array()
	_ev_type = PackedByteArray()
	_ev_size = PackedFloat32Array()
	_ev_source = PackedInt32Array()
	_lights = []
	_fires = []
	for l in _pool:
		l.visible = false
	_key = ""
	_lenses.clear()
	_batches.clear()
	_lod_ms = 0.0
	_rings.clear()
	_ready_flag = false
	_job = {}
	_pending = []
	_pending_i = 0
	_commit_ms = 0.0
	_commit_max_ms = 0.0
	_commit_frames = 0


func is_ready() -> bool:
	return _ready_flag


func observation() -> Dictionary:
	return _job.get("observation", {}) if _ready_flag else {}


## Cache key for a camera plan. Repeating setup with the same inputs keeps the same id.
## During placement there is no public view of the old or the half-committed layout.
func layout_id() -> int:
	return _generation if _ready_flag else 0


## Camera subjects and potential obstructions. Read-only snapshot for the lifetime of this
## layout, also safe to retain across clear(). See rv2_layout.gd for fields and axes.
func video_objects() -> Array:
	return _video_objects if _ready_flag else []


## Sound events of the current layout (once is_ready()): Array of {t (s after the detonation), pos
## (world), type (glass / wood / masonry / metal / tree / wire / tank / fire), size (0.05..3, rough
## loudness scale)}, in time order; deterministic (a pure function of the setup inputs). Built anew on
## every call from packed arrays (a few ms for thousands of events): call it once per layout, or poll
## events_between() per frame.
func events() -> Array:
	return events_between(-INF, INF)


## The mixer can hold its own shallow array during retirement of this
## layout. The worker freezes the dictionaries before handing them off.
func audio_events() -> Array:
	if not _ready_flag:
		return []
	return (_job.get("audio_events", []) as Array).duplicate()


## The number of events of the current layout.
func event_count() -> int:
	return _ev_t.size()


## The events with t0 <= t < t1 (for a per-frame poll: events_between(prev_age, age)), in time order.
func events_between(t0: float, t1: float) -> Array:
	var out: Array = []
	if _ev_t.is_empty() or t1 <= t0:
		return out
	var i := 0 if t0 == -INF else _ev_t.bsearch(t0)
	var n := _ev_t.size()
	while i < n and float(_ev_t[i]) < t1:
		var src := _ev_source[i]
		var inst: Array = _objects[src]
		var fam: String = _info_cache["variants"][inst[0]]["family"]
		var ty: String = Fx.EV_TYPES[_ev_type[i]]
		out.append({"t": float(_ev_t[i]), "pos": _ev_pos[i], "type": ty, "size": float(_ev_size[i]),
			"source": src, "family": fam, "sub": Fx.event_sub(fam, ty), "seed": float(inst[3])})
		i += 1
	return out


## Night lights of the current layout: Array of {pos (world), type (lamp / beacon / windows: one
## entry per lit building), off (s after the detonation: dark from then on), color}. Lit only at
## night (dusk / night / predawn); the same list in daylight.
func lights() -> Array:
	return _lights


## Burning cells (the sources of the smoke columns): Array of {pos, t (fire start s), size (fuel weight)}.
func fires() -> Array:
	return _fires


func set_age(age: float) -> void:
	_age = age
	if Args.has("rv2_cam"):
		_debug_camera()
	_update_flash()


func rings() -> Array:
	if _ready_flag:
		return _rings.duplicate(true)
	return []


func instance_total() -> int:
	return _objects.size()


## Counts per family: total, reached by the shock, damaged, destroyed at the given age (CPU mirror
## of the shader's whole-frame thresholds: racked = damaged, blown away = destroyed).
func damage_summary(age: float) -> Dictionary:
	var out := {}
	for o in _objects:
		var vi: int = o[0]
		var nm: String = (_cat.get("variants") as Array)[vi]["family"]
		if not out.has(nm):
			out[nm] = {"total": 0, "hit": 0, "damaged": 0, "destroyed": 0}
		var d: Dictionary = out[nm]
		d["total"] += 1
		if age < 0.0 or age < float(o[2]):
			continue
		d["hit"] += 1
		var st := state_for(vi, float(o[1]), float(o[3]))
		if st >= 1:
			d["damaged"] += 1
		if st >= 2:
			d["destroyed"] += 1
	return out


## 0 intact (at most glass and doors), 1 damaged (frame racked), 2 destroyed (blown away).
## Mirrors range_v2.gdshader: p_r = rack.x + 1.1 rr(seed, 2); destroyed (the rest collapses) above rack_p_hi (0.88 + 0.16 rr(seed, 3)).
func state_for(vi: int, psi: float, seed: float) -> int:
	if psi >= 999.0:
		return 2
	var v: Dictionary = (_cat.get("variants") as Array)[vi]
	var rk: Vector4 = v["rack"]
	if psi >= float(v["rack_p_hi"]) * (0.88 + 0.16 * rr(seed, 3.0)):
		return 2
	if psi >= rk.x + 1.1 * rr(seed, 2.0):
		return 1
	return 0


static func rr(seed: float, k: float) -> float:
	return fposmod(seed * (1.0 + 6.17 * k) + 0.31 * k, 1.0)


## Peak overpressure (psi) at a slant distance from the burst point (blast_scale applied).
func psi_at(slant: float) -> float:
	_ensure_psi_table()
	return Layout.psi_at({"psi_lr": _psi_lr, "psi_lp": _psi_lp, "w_blast": _w_blast, "surface": _surface,
		"conventional": _conventional}, slant)


## Shock arrival time (s) at a slant distance (full yield, like explosion.gd).
func arrival_at(slant: float) -> float:
	return BlastPhysics.arrival_time(_w, maxf(slant, 0.01), _surface, _conventional)


func timings() -> Dictionary:
	var wait_ms := 0.0
	var completed := _job if _task < 0 else {}
	if completed.has("queued_us") and completed.has("start_us"):
		wait_ms = (int(_job["start_us"]) - int(_job["queued_us"])) / 1000.0
	return {"setup_ms": _setup_ms, "wait_ms": wait_ms, "layout_ms": float(completed.get("layout_ms", 0.0)), "commit_ms": _commit_ms,
		"commit_max_ms": _commit_max_ms, "commit_frames": _commit_frames, "multimeshes": _mmis.size(),
		"fx_ms": float(completed.get("fx_ms", 0.0))}


# =================================================================== per frame

func _process(_delta: float) -> void:
	if not _dying.is_empty():
		_free_dying()
	if _retiring >= 0 and WorkerThreadPool.is_task_completed(_retiring):
		WorkerThreadPool.wait_for_task_completion(_retiring)
		_retiring = -1
		_start_worker()
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_commit(COMMIT_BUDGET_MS)
	elif _task < 0 and not _pending.is_empty():
		_commit(COMMIT_BUDGET_MS)
	if not _ready_flag:
		return
	_update_focus(false)
	_update_lod_ranges(false)
	_update_light_pool()
	_update_flash()


func _start_worker() -> void:
	if not _queued or _retiring >= 0:
		return
	_queued = false
	_cancel = Layout.Cancellation.new()
	_job["cancel"] = _cancel
	_task = WorkerThreadPool.add_task(Layout.run.bind(_job), false, "range v2 layout")


func _cancel_worker() -> void:
	if _task >= 0:
		_cancel.stop()
		_retiring = _task
		_task = -1
		# Never read or empty arrays while the worker is writing them.
		_job = {}
	_queued = false
	_cancel = null


func _wait_task() -> void:
	if _retiring >= 0:
		WorkerThreadPool.wait_for_task_completion(_retiring)
		_retiring = -1
	_start_worker()
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## Create one MultiMesh per variant and detail level, regardless of scene extent.
## In the game it is time-sliced (COMMIT_BUDGET_MS per frame), so a large layout never hitches.
func _commit(budget_ms: float) -> void:
	var t0 := Time.get_ticks_usec()
	if _pending.is_empty() and not _ready_flag and _pending_i == 0:
		_pending = _job.get("buckets", [])
		_objects = _job.get("objects", [])
		_places = _job.get("places", [])
		_rings = _job.get("rings", [])
		_update_lod_ranges(true)
	var variants: Array = _cat.get("variants")
	while _pending_i < _pending.size():
		var b: Dictionary = _pending[_pending_i]
		_pending_i += 1
		var vi: int = b["variant"]
		var batch := Batch.new(b, variants[vi], _mats[vi], FLASH_LAYER, _shadow_lods)
		_batches.append(batch)
		batch.refresh(_lenses, _forced_lod)
		if _holder == null:
			_holder = Node3D.new()
			_holder.name = "Batches"
			add_child(_holder)
		for lod in 3:
			var mmi := batch.nodes[lod]
			_holder.add_child(mmi)
			_nodes.append(mmi)
			_mmis.append([mmi, vi, lod])
		if budget_ms > 0.0 and (Time.get_ticks_usec() - t0) / 1000.0 > budget_ms:
			break
	var dt := (Time.get_ticks_usec() - t0) / 1000.0
	_commit_ms += dt
	_commit_max_ms = maxf(_commit_max_ms, dt)
	_commit_frames += 1
	if _pending_i < _pending.size():
		return
	_pending = []
	_pending_i = 0
	_make_fx()
	_video_objects = _job.get("video_objects", [])
	_generation += 1
	_ready_flag = true
	_focus = Vector3(INF, INF, INF)
	_terrain_searched = false
	_update_focus(true)
	print("range v2: %d instances in %d MultiMeshes (setup %.1f ms, worker start after %.1f ms, layout %.1f ms on a worker, commit %.1f ms in %d frames, max %.1f ms)" % [
		_objects.size(), _mmis.size(), _setup_ms, float(timings()["wait_ms"]), float(_job.get("layout_ms", 0.0)), _commit_ms, _commit_frames, _commit_max_ms])
	print("range v2 fx: %d smoke strips, %d glow sprites, %d events, %d lights, %d fire cells (%.1f ms on the worker)" % [
		int((_job.get("fx_smoke", {}) as Dictionary).get("n", 0)), int((_job.get("fx_glow", {}) as Dictionary).get("n", 0)),
		_ev_t.size(), _lights.size(), _fires.size(), float(_job.get("fx_ms", 0.0))])
	if Args.has("rv2_meter"):
		print("range v2 draw ", draw_stats())
	layout_ready.emit()


func _ensure_materials() -> void:
	_height_grid.setup()
	_ensure_frame_tex()
	if _fx_mat == null:
		# Prepare shared geometry at startup. Publishing a completed layout
		# then only needs the packed instance buffers from the worker.
		if not _no_fx:
			_fx_meshes()
		_fx_mat = ShaderMaterial.new()
		_fx_mat.shader = SHADER_FX if Args.has("v2_fx") or Args.has("v2_base") else SALT_VOLUME
		_glow_mat = ShaderMaterial.new()
		_glow_mat.shader = SHADER_GLOW
		_flame_mat = ShaderMaterial.new()
		_flame_mat.shader = SHADER_FLAME
		_contact_mat = ShaderMaterial.new()
		_contact_mat.shader = SHADER_CONTACT
		_contact_mat.render_priority = -4
		_remains_mat = ShaderMaterial.new()
		_remains_mat.shader = SHADER_REMAINS
		_remains_mat.set_shader_parameter("cladding", _cat.get("albedo"))
		_glow_mat.set_shader_parameter("ambient_time", ambient_time)
		for m: ShaderMaterial in _fx_materials():
			m.set_shader_parameter("rv2_frame", _frame_tex)
			m.set_shader_parameter("height_grid", _height_grid.texture)
		if DisplayServer.get_name() != "headless":
			for m: ShaderMaterial in [_fx_mat, _flame_mat]:
				m.set_shader_parameter("turbulence", FxResources.noise_fbm())
				m.set_shader_parameter("cells", FxResources.noise_billow())
		_flame_mat.set_shader_parameter("gain", fire_gain)
		_flame_mat.render_priority = 1
		_glow_mat.render_priority = 2
	if not _mats.is_empty():
		return
	_mats = _make_materials()


func _fx_materials() -> Array:
	return [_fx_mat, _glow_mat, _flame_mat, _contact_mat, _remains_mat] if _fx_mat != null else []


func _make_materials() -> Array:
	var out: Array = []
	var dbg := Args.has("rv2_debug_lod")
	for v: Dictionary in _cat.get("variants"):
		var arr: Array = []
		var cards := bool(v["cards"])
		var veg: Dictionary = v["veg"]
		var sedan := String(v["family"]) in ["car_us", "car_gaz_m20"]
		var passes := 4 if sedan else (3 if dbg or lod_materials else 1)
		for lod in passes:
			var m := ShaderMaterial.new()
			m.shader = SHADER_PANES if lod == 3 else (SHADER_VEG if cards else SHADER)
			if sedan and lod == 0:
				m.set_shader_parameter("cabin_glazing", true)
			if lod == 3:
				m.render_priority = -1
			if cards:
				m.set_shader_parameter("veg_albedo", _cat.get("veg_albedo"))
				m.set_shader_parameter("veg_normal", _cat.get("veg_normal"))
				var sw: Dictionary = veg.get("sway", {})
				m.set_shader_parameter("sway", Vector3(float(sw.get("freq", 0.5)), float(sw.get("amp_bend", 0.05)), float(sw.get("amp_flutter", 0.05))))
				m.set_shader_parameter("veg_height", float(v["height"]))
			m.set_shader_parameter("ambient_time", ambient_time)
			m.set_shader_parameter("rv2_frame", _frame_tex)
			m.set_shader_parameter("parts", v["parts"])
			m.set_shader_parameter("height_grid", _height_grid.texture)
			m.set_shader_parameter("traj_lut", _cat.get("lut"))
			m.set_shader_parameter("lut_meta", _cat.get("lut_meta"))
			m.set_shader_parameter("albedo_arr", _cat.get("albedo"))
			m.set_shader_parameter("normal_arr", _cat.get("normal"))
			m.set_shader_parameter("orm_arr", _cat.get("orm"))
			m.set_shader_parameter("layer_tile", _cat.get("layer_tile"))
			m.set_shader_parameter("layer_metal", _cat.get("layer_metal"))
			m.set_shader_parameter("rack_p", v["rack"])
			m.set_shader_parameter("rack_p_hi", v["rack_p_hi"])
			m.set_shader_parameter("debug_lod", float(lod) if dbg else -1.0)
			var th: Dictionary = Thermal.family(String(v["family"]))
			m.set_shader_parameter("night_kind", int(v["night"]))
			m.set_shader_parameter("fire_cls", int(th["fire"]))
			m.set_shader_parameter("blister_on", 1.0 if bool(th["blister"]) else 0.0)
			m.set_shader_parameter("wire_span", float(v["span"]))
			var ab: AABB = v["aabb"]
			var fam := String(v["family"])
			var bounds := Fx.support_extents(v)
			m.set_shader_parameter("obj_box", Vector4(bounds.x, bounds.y,
					float(HEAP_H.get(fam, 0.0)), float(SLIDE_K.get(fam, 0.0))))
			m.set_shader_parameter("obj_h", ab.size.y)
			m.set_shader_parameter("obj_crush", 1.0 if SLIDE_K.has(fam) else 0.0)
			m.set_shader_parameter("armour", 1.0 if fam in ARMOURED else 0.0)
			arr.append(m)
		out.append(arr)
	return out


func _update_material_params() -> void:
	var th := PackedFloat32Array()
	th.resize(TH_N)
	for i in TH_N:
		th[i] = Layout.th_frac(pow(10.0, lerpf(TH_LO, TH_HI, float(i) / (TH_N - 1))))
	# thermal thresholds at this yield (G&D T 7.35 / 7.40, rv2_thermal.gd) per variant
	var t_bl := Thermal.threshold("blister", _w)
	var t_wood := Thermal.threshold("wood", _w)
	var t_drape := Thermal.threshold("drapery", _w)
	var variants: Array = _cat.get("variants")
	# Skip material family work when only the camera or placement changed.
	var set_id := (_mats[0][0] as Object).get_instance_id() if not _mats.is_empty() else 0
	var th_key := var_to_str([_w, _wind])
	if String(_th_keys.get(set_id, "")) == th_key:
		variants = []
	_th_keys[set_id] = th_key
	for vi in (_mats.size() if not variants.is_empty() else 0):
		var v: Dictionary = variants[vi]
		var tf: Dictionary = Thermal.family(String(v["family"]))
		var sm := String(tf["smoke"])
		if bool(v["cards"]) and String(tf["ignite"]) != "":
			sm = String(tf["ignite"])
		var t_sm := Thermal.threshold(sm, _w) * float(tf["smoke_k"]) if sm != "" else 1.0e6
		var thv := Vector4(t_sm, t_bl, t_wood, t_drape)
		for m: ShaderMaterial in _mats[vi]:
			m.set_shader_parameter("th_mat", thv)
			m.set_shader_parameter("amb_wind", _wind.normalized() if _wind.length() > 0.01 else Vector3(1, 0, 0))
	var thq := Vector2(0.35 * _w * 1.0e12 / (4.0 * PI * 1.0e4) if _nuclear else 0.0, lerpf(0.14, 0.24, clampf(_humidity, 0.0, 1.0)))
	for m: ShaderMaterial in _fx_materials():
		m.set_shader_parameter("th_q", thq)
		m.set_shader_parameter("burst_pos", _burst)
		m.set_shader_parameter("t2", _t2)
		m.set_shader_parameter("w13", pow(_w_blast, 1.0 / 3.0))
		m.set_shader_parameter("surface_burst", 1.0 if _surface else 0.0)
		m.set_shader_parameter("terrain_match", 1.0 if terrain_match else 0.0)
		m.set_shader_parameter("wind", _wind)
	for arr: Array in _mats:
		for m: ShaderMaterial in arr:
			m.set_shader_parameter("burst_pos", _burst)
			m.set_shader_parameter("t2", _t2)
			m.set_shader_parameter("th_cdf", th)
			m.set_shader_parameter("w13", pow(_w_blast, 1.0 / 3.0))
			m.set_shader_parameter("surface_burst", 1.0 if _surface else 0.0)
			m.set_shader_parameter("terrain_match", 1.0 if terrain_match else 0.0)
			m.set_shader_parameter("flash_tint_gain", flash_tint_gain)
			m.set_shader_parameter("fire_gain", fire_gain)


## Querying a live layout must never block or consume its pending publication.
func _ensure_psi_table() -> void:
	if not _psi_lr.is_empty():
		return
	if _task < 0 and _job.has("psi_lr"):
		_psi_lr = _job["psi_lr"]
		_psi_lp = _job["psi_lp"]
	else:
		var tb := Layout.psi_table(_w_blast, _surface, _conventional)
		_psi_lr = tb[0]
		_psi_lp = tb[1]


# Terrain focus for rendered_ground (D004): the clipmap's focus, copied when it changes.
func _update_focus(force: bool) -> void:
	if not is_inside_tree() or _mats.is_empty():
		return
	var p := _focus
	if not _terrain_searched or (_terrain != null and not is_instance_valid(_terrain)):
		_terrain_searched = true
		_terrain = get_tree().root.find_child("Terrain", true, false)
		if _terrain != null and not (_terrain.get("_focus") is Vector3):
			_terrain = null
	if _terrain != null:
		p = _terrain.get("_focus")
	else:
		var cam := get_viewport().get_camera_3d()
		if cam == null:
			return
		var cp := cam.global_position
		if force or cp.distance_squared_to(_focus) >= 0.25:
			p = cp
	if force or p != _focus:
		_focus = p
		var tiles := PackedVector3Array()
		if _terrain is Terrain:
			tiles = _terrain.patch_tiles
		_height_grid.refresh(p,tiles)
		for arr: Array in _mats:
			for m: ShaderMaterial in arr:
				m.set_shader_parameter("terrain_focus", p)
		for m: ShaderMaterial in _fx_materials():
			m.set_shader_parameter("terrain_focus", p)


## Track cameras in the same World3D, including a bunker feed or a split
## screen. All of them receive the highest requested LOD of each visible prop.
func _update_lod_ranges(force: bool) -> void:
	var current: Array = []
	var root_width := get_viewport().get_visible_rect().size.x
	var world := get_world_3d()
	for i in range(_cameras.size() - 1, -1, -1):
		if not is_instance_valid(_cameras[i]):
			_cameras.remove_at(i)
			continue
		var cam := _cameras[i]
		if not cam.is_inside_tree() or cam.get_world_3d() != world:
			continue
		var vp := cam.get_viewport()
		if vp.get_camera_3d() != cam:
			continue
		if vp is SubViewport and vp.render_target_update_mode == SubViewport.UPDATE_DISABLED:
			continue
		current.append(Batch.Lens.new(cam, root_width))
	if current.is_empty():
		current.append(Batch.Lens.new(null))
	if not force and _lenses.size() == current.size():
		var same := true
		for i in current.size():
			if not current[i].same_view(_lenses[i]):
				same = false
				break
		if same:
			return
	var t0 := Time.get_ticks_usec()
	_lenses = current
	for batch in _batches:
		batch.refresh(_lenses, _forced_lod)
	_lod_ms = (Time.get_ticks_usec() - t0) * 0.001


## Debug counters are computed on demand so the ordinary frame loop does not
## need a second pass over every draw.
func draw_stats() -> Dictionary:
	var counts := Vector3i.ZERO
	var draws := 0
	for batch in _batches:
		for lod in 3:
			counts[lod] += batch.counts[lod]
			draws += int(batch.counts[lod] > 0)
		if batch.nodes[0].material_overlay != null and batch.counts[0] > 0:
			draws += 1
	return {"lenses": _lenses.size(), "lod_ms": _lod_ms, "counts": counts, "draws": draws,
		"culled": _objects.size() - counts.x - counts.y - counts.z}


# =================================================================== effects and lights

static var _strip_mesh: ArrayMesh = null
static var _quad_mesh: ArrayMesh = null
static var _volume_mesh: BoxMesh = null
static var _remains_mesh: ArrayMesh = null


## A vertical strip (UV.x across, UV.y up, 12 segments) and a quad; the effect shaders place every
## vertex themselves, the mesh only carries the UVs (white vertex colours: COLOR = the instance colour).
static func _fx_meshes() -> void:
	if _strip_mesh != null:
		return
	_volume_mesh = BoxMesh.new()
	_volume_mesh.size = Vector3.ONE * 2.0
	_remains_mesh = Remains.new().mesh()
	var segs := 24
	var va := PackedVector3Array()
	var uv := PackedVector2Array()
	var cl := PackedColorArray()
	var idx := PackedInt32Array()
	for j in segs + 1:
		for i in 2:
			va.append(Vector3(float(i) - 0.5, float(j) / segs, 0.0))
			uv.append(Vector2(float(i), float(j) / segs))
			cl.append(Color.WHITE)
	for j in segs:
		var a := j * 2
		idx.append_array([a, a + 2, a + 1, a + 1, a + 2, a + 3])
	var arrs := []
	arrs.resize(Mesh.ARRAY_MAX)
	arrs[Mesh.ARRAY_VERTEX] = va
	arrs[Mesh.ARRAY_TEX_UV] = uv
	arrs[Mesh.ARRAY_COLOR] = cl
	arrs[Mesh.ARRAY_INDEX] = idx
	_strip_mesh = ArrayMesh.new()
	_strip_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrs)
	var qa := []
	qa.resize(Mesh.ARRAY_MAX)
	qa[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-0.5, -0.5, 0), Vector3(0.5, -0.5, 0), Vector3(0.5, 0.5, 0), Vector3(-0.5, 0.5, 0)])
	qa[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	qa[Mesh.ARRAY_COLOR] = PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE])
	qa[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	_quad_mesh = ArrayMesh.new()
	_quad_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, qa)


## Main-thread half of the effects: two MultiMeshes from the worker's buffers, and the event / light
## tables.
func _make_fx() -> void:
	_ev_t = _job.get("ev_t", PackedFloat32Array())
	_ev_pos = _job.get("ev_pos", PackedVector3Array())
	_ev_type = _job.get("ev_type", PackedByteArray())
	_ev_size = _job.get("ev_size", PackedFloat32Array())
	_ev_source = _job.get("ev_source", PackedInt32Array())
	_lights = _job.get("lights", [])
	_fires = _job.get("fires", [])
	if _no_fx:
		return
	_fx_meshes()
	var smoke_mesh: Mesh = _volume_mesh if _fx_mat.shader == SALT_VOLUME else _strip_mesh
	for spec: Array in [["fx_smoke", smoke_mesh, _fx_mat, 1500.0],
			["fx_contacts", _volume_mesh, _contact_mat, 6.0],
			["fx_remains", _remains_mesh, _remains_mat, 6.0],
			["fx_flames", _volume_mesh, _flame_mat, 35.0], ["fx_glow", _quad_mesh, _glow_mat, 300.0]]:
		var d: Dictionary = _job.get(spec[0], {})
		var n := int(d.get("n", 0))
		if n <= 0:
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = spec[1]
		mm.instance_count = n
		mm.buffer = d["buf"]
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "FX_" + String(spec[0])
		mmi.set_meta(&"salt_fx_group",String(spec[0]))
		mmi.multimesh = mm
		mmi.material_override = spec[2]
		if spec[0] != "fx_remains":
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		mmi.layers = FLASH_LAYER
		var lo: Vector3 = d["lo"]
		var hi: Vector3 = d["hi"]
		var pad := Vector3(700.0, 60.0, 700.0)
		mmi.custom_aabb = AABB(lo - pad, hi - lo + pad * 2.0 + Vector3(0.0, float(spec[3]), 0.0))
		add_child(mmi)
		_fx_nodes.append(mmi)


# =================================================================== the flash

## The 4 x 1 RGBA32F texture every range material reads (shaders/range_v2_common.gdshaderinc,
## rv2_frame): one upload per frame instead of a uniform on ~1000 materials.
func _ensure_frame_tex() -> void:
	if _frame_tex != null:
		return
	_frame_data.resize(16)
	_frame_data.fill(0.0)
	_frame_img = Image.create_from_data(4, 1, false, Image.FORMAT_RGBAF, _frame_data.to_byte_array())
	_frame_tex = ImageTexture.create_from_image(_frame_img)


## Fireball colour from its temperature (K): the blackbody approximation explosion.gd uses
## (_bb_color), converted to linear and normalised to unit luminance.
static func flash_color(temp: float) -> Color:
	var t := clampf(temp, 1000.0, 40000.0) / 100.0
	var r := 1.0 if t <= 66.0 else clampf(1.29293618606 * pow(t - 60.0, -0.1332047592), 0.0, 1.0)
	var g := clampf(0.39008157876 * log(t) - 0.63184144378, 0.0, 1.0) if t <= 66.0 else clampf(1.12989086089 * pow(t - 60.0, -0.0755148492), 0.0, 1.0)
	var b := 1.0 if t >= 66.0 else (0.0 if t <= 19.0 else clampf(0.54320678911 * log(t - 10.0) - 1.19625408914, 0.0, 1.0))
	var c := Color(pow(r, 2.2), pow(g, 2.2), pow(b, 2.2))
	var lum := maxf(0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b, 0.02)
	return Color(c.r / lum, c.g / lum, c.b / lum)


## Luminous share of thermal radiation at a blackbody temperature, relative to sunlight (5800 K): the
## luminous efficacy (683 lm/W x the CIE photopic curve over the Planck spectrum, integrated offline:
## 2.6 lm/W at 2000 K, 20.6 at 3000 K, 92.4 for the sun). The pulse's late tail is mostly infrared:
## at 4 s a 16 kt fireball (~1850 K) still radiates ~9 noon suns of heat at 1.8 km, but only ~0.06
## suns of light; without this the ground stayed lit deep red for a minute (review c2 renders).
const _EFF_T := [1000.0, 1200.0, 1500.0, 1800.0, 2000.0, 2500.0, 3000.0, 3500.0, 4000.0, 5000.0, 6000.0, 8000.0, 10000.0, 20000.0]
const _EFF_V := [1.0e-6, 4.0e-5, 9.0e-4, 6.6e-3, 0.0172, 0.0856, 0.222, 0.404, 0.591, 0.881, 1.0, 0.977, 0.799, 0.236]


static func luminous_share(temp: float) -> float:
	if temp <= 1000.0:
		return 0.0
	if temp >= 20000.0:
		return 0.236 * pow(20000.0 / temp, 2.0)
	for i in range(1, _EFF_T.size()):
		var t1: float = _EFF_T[i]
		if temp <= t1:
			var t0: float = _EFF_T[i - 1]
			var v0: float = _EFF_V[i - 1]
			var v1: float = _EFF_V[i]
			return exp(lerpf(log(v0), log(v1), (temp - t0) / (t1 - t0)))
	return 0.236


## Thermal irradiance of the flash (noon suns) per cal/cm2 of total fluence at this age: the share of
## the pulse's energy radiated per second now (BlastPhysics.flash_illuminance / thermal_fluence, the
## distance and the transmittance cancel). 0 before the detonation and for conventional charges.
func flash_k(age: float) -> float:
	if not _nuclear or _hob < 0.0 or age <= 0.0:
		return 0.0
	var q := BlastPhysics.thermal_fluence(_w, 1000.0, _humidity)
	return BlastPhysics.flash_illuminance(_w, age, 1000.0, _humidity) / maxf(q, 1e-12)


## The global FireKey lights terrain, buildings and debris in a single shadow pass.
## Local smoke uses a compact frame texture with the same screen flash limiting.
func _update_flash() -> void:
	if _frame_tex == null:
		return
	var age := _age
	# the light of the flash (noon suns of visible light per cal/cm2): the thermal share x its luminous share
	var k := flash_k(age) * flash_gain
	var col := Color(1, 1, 1)
	if k > 0.0:
		var temp := BlastPhysics.fireball_temperature(_w, age, _surface)
		col = flash_color(temp)
		k *= luminous_share(temp)
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	var focus := _burst + Vector3(1.0e6, 0.0, 0.0)
	if cam != null:
		var cp := cam.global_position
		focus = Vector3(cp.x, _gz.y, cp.z)
		var fwd := -cam.global_transform.basis.z
		var fh := Vector3(fwd.x, 0.0, fwd.z)
		if fh.length() > 0.05 and cp.y - _gz.y < 400.0:
			focus += fh.normalized() * 80.0
	# the light comes from the fireball's centre (a surface burst's fireball sits on the ground)
	var centre := _burst
	if _surface and k > 0.0:
		centre.y += 0.5 * BlastPhysics.fireball_radius(_w, age, true)
	var to_f := focus - centre
	var d := maxf(to_f.length(), 1.0)
	var dir := to_f / d
	var e_f := k * BlastPhysics.thermal_fluence(_w, d, _humidity)
	var on := e_f > FLASH_MIN_E
	var e_dl := e_f if on else 0.0
	_frame_data[0] = col.r
	_frame_data[1] = col.g
	_frame_data[2] = col.b
	_frame_data[3] = k
	_frame_data[4] = dir.x
	_frame_data[5] = dir.y
	_frame_data[6] = dir.z
	_frame_data[7] = e_dl
	_frame_data[8] = centre.x
	_frame_data[9] = centre.y
	_frame_data[10] = centre.z
	_frame_img.set_data(4, 1, false, Image.FORMAT_RGBAF, _frame_data.to_byte_array())
	_frame_tex.update(_frame_img)
	if meter_local:
		_meter(e_dl)


## Local metering for review cameras inside the range: a camera with auto exposure in front of
## ground lit by `e_suns` (noon suns) of flash. Exposure = base / (1 + 6 e base): the walls that face
## the fireball (white paint, ~3x the irradiance of the ground under a 20 deg fireball) stay below
## white, the ground a dark grey; never brighter than the observer's own adaptation.
func _meter(e_suns: float) -> void:
	var main := get_tree().current_scene if is_inside_tree() else null
	if main == null or not ("env_ctl" in main):
		return
	var ec: Node = main.get("env_ctl")
	if ec == null:
		return
	if e_suns <= 0.0:
		if _metered:
			ec.set("exposure_override", -1.0)
			_metered = false
		return
	# the camera meters the scene it looks at, not the flash-blinded observer's eyes in the bunker
	# (EnvironmentCtl's adaptation): otherwise the shock's arrival at night is lost in black
	var base: float = ec.get("base_exposure")
	# a mid-grey meter (factor ~2) for the glowing fireball after the pulse, so the noon sky does not
	# go black and the ground keeps its daylight; near the pulse maximum the walls that face the burst
	# set the exposure (factor 6, verified: they do not clip at night t2)
	var c := lerpf(2.0, 6.0, smoothstep(20.0, 300.0, e_suns))
	ec.set("exposure_override", base / (1.0 + c * e_suns * base))
	_metered = true


## Lights on at this time of day (CPU twin of the shaders' lights_on, by Game.tod).
func _lights_on() -> float:
	var game: Node = get_node_or_null("/root/Game")
	if game == null:
		return 1.0
	match int(game.get("tod")):
		1:
			return 0.0
		2:
			return 0.85
		3:
			return 1.0
		4:
			return 0.45
	return 0.25


func _light_distance(p: Vector3) -> float:
	var best := INF
	for lens: Batch.Lens in _lenses:
		if not lens.background:
			best = minf(best, (p - lens.origin).length_squared())
	return sqrt(best)


## A few real OmniLights (no shadows) on the street lamps and fires nearest to the camera, so lamps
## light the street and fires the ruins around them. Their energies are pure functions of the age.
func _update_light_pool() -> void:
	if _no_fx or (_lights.is_empty() and _fires.is_empty()):
		for l in _pool:
			l.visible = false
		return
	var age := _age
	var on := _lights_on()
	var cand: Array = []
	if on > 0.0:
		for l: Dictionary in _lights:
			if String(l["type"]) == "beacon":
				continue
			if age >= 0.0 and age >= float(l["off"]):
				continue
			var d := _light_distance(l["pos"])
			if d < 145.0 and l["type"] == "windows":
				cand.append([d + 4.0, l["front"], l["color"], 1.05 * on, 6.5])
			elif d < POOL_R and l["type"] == "lamp":
				cand.append([d, l["pos"], l["color"], 5.2 * on, 24.0])
	for f: Dictionary in _fires:
		var t := age - float(f["t"])
		if age < 0.0 or t <= 0.0:
			continue
		var d := _light_distance(f["pos"])
		if d > POOL_R * 1.5:
			continue
		var k := smoothstep(0.0, 1.45, t) * lerpf(1.0, 0.5, smoothstep(120.0, 900.0, t))
		if f.has("lifetime"):
			var lifetime: float = f["lifetime"]
			k *= 1.0 - smoothstep(lifetime * 0.4, lifetime, t)
			if k < 0.01:
				continue
		var ph := float(f["size"]) * 3.1
		k *= 0.87 + 0.13 * sin(age * 4.1 + ph) * sin(age * 2.1 + ph * 0.7) + 0.04 * sin(age * 7.0 + ph)
		var height: float = f["height"]
		var e := clampf(sqrt(float(f["size"])), 0.8, 4.0) * k * (0.89 - 0.37 * on) * 4.4
		var source := (f["pos"] as Vector3) + Vector3.UP * clampf(height * 0.58, 0.4, 2.5)
		cand.append([d, source, Color(1.0, 0.56, 0.23), e, 8.0 + 4.5 * height])
	cand.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	while _pool.size() < mini(POOL_N, cand.size()):
		var ol := OmniLight3D.new()
		ol.name = "PoolLight%d" % _pool.size()
		ol.shadow_enabled = false
		ol.omni_attenuation = 1.6
		add_child(ol)
		_pool.append(ol)
	for i in _pool.size():
		var ol := _pool[i]
		if i < cand.size():
			var c: Array = cand[i]
			ol.global_position = c[1]
			ol.light_color = c[2]
			ol.light_energy = c[3]
			ol.omni_range = c[4]
			ol.visible = true
		else:
			ol.visible = false


## Debug camera for verification renders: look at the placed object closest to --rv2_cam psi.
func _debug_camera() -> void:
	if not _ready_flag or _places.is_empty():
		return
	if Args.has("rv2_scenery_only") and VolumeFX.current:
		VolumeFX.current.set_active(false)
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var target := Args.get_float("rv2_cam", 5.0)
	var fams := Args.get_str("rv2_cam_family", "").split(",", false)
	var variants: Array = _cat.get("variants")
	var best := INF
	var pick: Array = []
	if Args.has("rv2_cam_hero"):
		for o: Dictionary in _video_objects:
			if o.hero:
				pick = _places[o.source]
				best = -1.0
				break
	for e: Array in _places:
		if best < 0.0:
			break
		var psi: float = e[3]
		if psi >= 999.0:
			continue
		if not fams.is_empty() and not fams.has(String(variants[e[2]]["family"])):
			continue
		var d := absf(log(psi / target))
		if d < best:
			best = d
			pick = e
	if pick.is_empty():
		return
	var pos: Vector3 = pick[0]
	var o := Vector2(pos.x, pos.z)
	var gz2 := Vector2(_gz.x, _gz.z)
	var u_r := (o - gz2).normalized()
	var u_t := Vector2(-u_r.y, u_r.x)
	var dist := Args.get_float("rv2_cam_d", 45.0)
	var side := Args.get_float("rv2_cam_side", 1.0)
	var c2 := o + u_t * side * dist + u_r * dist * 0.35
	var look := pos + Vector3(u_r.x, 0, u_r.y) * 4.0 + Vector3(0, Args.get_float("rv2_cam_look_h", 4.0), 0)
	if Args.has("rv2_cam_angle"):
		# doorstep view: on the ground-zero side of the house, ANGLE degrees off the blast line, so
		# the facade that faces the burst is in view (and the light and the shadows fall across it)
		var an := deg_to_rad(Args.get_float("rv2_cam_angle", 60.0))
		c2 = o - u_r * dist * cos(an) + u_t * side * dist * sin(an)
		look = pos + Vector3(0, Args.get_float("rv2_cam_look_h", 4.0), 0)
	var eye := Vector3(c2.x, TerrainMath.height(c2.x, c2.y) + Args.get_float("rv2_cam_h", 10.0), c2.y)
	var d3 := (look - eye).normalized()
	cam.global_position = eye
	if cam.has_method("set_look"):
		cam.set("shake", 0.0)
		cam.set("tremor", 0.0)
		cam.call("set_look", atan2(-d3.x, -d3.z), asin(clampf(d3.y, -1.0, 1.0)))
	else:
		cam.look_at_from_position(eye, look)
	var fov := Args.get_float("rv2_cam_fov", 50.0)
	cam.fov = fov
	if "target_fov" in cam:
		cam.set("target_fov", fov)
	if not get_meta("rv2_cam_printed", false):
		set_meta("rv2_cam_printed", true)
		print("RV2CAM variant=%s psi=%.2f arrival=%.3f pos=%s dist=%.0f" % [
			(_cat.get("variants") as Array)[pick[2]]["name"], pick[3], pick[4], str(pos), dist])

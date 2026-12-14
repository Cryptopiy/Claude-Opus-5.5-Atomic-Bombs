extends Node
## A replay marker owns a value snapshot. In particular it never holds an old
## SubViewport or a Callable from a later-retired camera. The video director
## recreates the selected rig before restoring these optical values.

signal restore_frame(saved: Dictionary)

const PLAYER_FIELDS := [
	"yaw", "pitch", "target_fov", "window_weight", "window_target", "force_embrasure",
	"_level_lens", "_last_bunker", "_ext_look", "_ext_zoom",
	"_orbit", "_orbit_target", "_orbit_angle", "_orbit_radius", "_orbit_height",
	"shake", "tremor", "_shake_t", "_clocked",
]

var marker: Dictionary = {}
var comparison: Dictionary = {}
var _paused: Dictionary = {}
var _prior_process := false
var _prior_input := false


func _ready() -> void:
	# Run after player motion, auto-framing and the four panel updates.
	process_priority = 120
	set_process(false)


func _process(_delta: float) -> void:
	if not comparison.is_empty():
		restore_frame.emit(comparison)
	elif not _paused.is_empty() and Game.paused:
		restore_frame.emit(_paused)
	else:
		unpin()


func pin(saved: Dictionary) -> void:
	_paused = saved
	set_process(true)


func unpin() -> void:
	_paused = {}
	set_process(not comparison.is_empty())


static func optics(cam: Camera3D) -> Dictionary:
	var parent := cam.get_parent_node_3d()
	return {
		"xf": cam.global_transform, "local": cam.transform,
		"parent": parent.global_transform if parent else Transform3D.IDENTITY,
		"projection": cam.projection, "aspect": cam.keep_aspect,
		"near": cam.near, "far": cam.far, "fov": cam.fov, "size": cam.size,
		"frustum_offset": cam.frustum_offset, "h": cam.h_offset, "v": cam.v_offset,
	}


static func restore_optics(cam: Camera3D, saved: Dictionary) -> void:
	# Camera3D normalizes its global basis. Saving and writing back that
	# normalized basis twice changes a few low bits on steeply tilted rigs.
	# Use the original local transform whenever the parent is unchanged.
	var parent := cam.get_parent_node_3d()
	var parent_xf := parent.global_transform if parent else Transform3D.IDENTITY
	if parent_xf == saved["parent"]:
		cam.transform = saved["local"]
	else:
		cam.global_transform = saved["xf"]
	cam.keep_aspect = saved["aspect"]
	cam.fov = saved["fov"]
	cam.size = saved["size"]
	cam.frustum_offset = saved["frustum_offset"]
	cam.near = saved["near"]
	cam.far = saved["far"]
	cam.projection = saved["projection"]
	cam.h_offset = saved["h"]
	cam.v_offset = saved["v"]


static func snapshot(cam: PlayerCamera, panels: Array[Camera3D], view: String, age: float,
		manual: bool) -> Dictionary:
	var fields: Dictionary = {}
	for field: String in PLAYER_FIELDS:
		if field in cam:
			fields[field] = cam.get(field)
	var lenses: Array[Dictionary] = []
	for panel in panels:
		lenses.append(optics(panel))
	return {
		"view": view, "manual": manual, "cine": cam.cine, "age": age, "camera": optics(cam),
		"panels": lenses, "fields": fields,
	}


static func restore_camera(cam: PlayerCamera, panels: Array[Camera3D], saved: Dictionary) -> void:
	for field: String in saved["fields"]:
		cam.set(field, saved["fields"][field])
	restore_optics(cam, saved["camera"])
	if panels.size() == (saved["panels"] as Array).size():
		for i in panels.size():
			restore_optics(panels[i], saved["panels"][i])


func hold(cam: PlayerCamera, saved: Dictionary) -> void:
	if not comparison.is_empty():
		return
	comparison = saved
	_prior_process = cam.is_processing()
	_prior_input = cam.is_processing_unhandled_input()
	cam.set_process(false)
	cam.set_process_unhandled_input(false)
	set_process(true)


func release(cam: PlayerCamera) -> void:
	if comparison.is_empty():
		return
	comparison = {}
	cam.set_process(_prior_process)
	cam.set_process_unhandled_input(_prior_input)
	set_process(not _paused.is_empty())

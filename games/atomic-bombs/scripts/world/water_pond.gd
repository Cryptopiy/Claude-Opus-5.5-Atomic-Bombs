class_name WaterPond
extends Node3D
## Local lagoon for the underwater burst (Baker): a disc of water a few km across around the
## target, with an outgoing ring wave train driven by the explosion age (global g_blast_age).

const SHADER := preload("res://shaders/water.gdshader")

## The lagoon of the current underwater burst (explosion.gd drives its first beats through it).
static var current: WaterPond

var mesh_inst: MeshInstance3D
var mat: ShaderMaterial
var radius := 4000.0


## The disc extends to 1.02 and the transition in the terrain to 1.05.
## Reserve room for the entire gradient as well as the dry observation apron.
## Very close cameras see a short shore instead of standing under the water.
static func effective_radius(gz: Vector3, base: float) -> float:
	var d := Vector2(gz.x,gz.z).length()
	return minf(maxf(base,d-1000.),maxf(d-1000.,.42*d)/1.052)


func _enter_tree() -> void:
	current = self


func _exit_tree() -> void:
	if current == self:
		current = null


## First beats of the burst under the water, all pure functions of the explosion age (computed by
## explosion.gd from the profile and the yield): x = foot radius of the spray dome (m), y = radius of
## the white 'crack' disc (m), z = size of the bubble glow seen through the water (m, sigma),
## w = decay time of that glow (s).
func set_burst(v: Vector4) -> void:
	if mat:
		mat.set_shader_parameter("burst", v)


func setup(gz: Vector3, r: float) -> void:
	radius = r
	var level := gz.y + 0.6
	global_position = Vector3(gz.x, level, gz.z)
	RenderingServer.global_shader_parameter_set("g_water", Vector4(gz.x, gz.z, r, level))
	mesh_inst = MeshInstance3D.new()
	mesh_inst.mesh = _disc_mesh(r * 1.02, 160, 256)
	mat = ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("pond_radius", r)
	mesh_inst.material_override = mat
	mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh_inst.extra_cull_margin = 5000.0
	add_child(mesh_inst)


## Polar disc with denser rings near the centre (where the waves are tall).
func _disc_mesh(r: float, rings: int, segs: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	verts.append(Vector3.ZERO)
	for i in range(1, rings + 1):
		var f := float(i) / rings
		var rr := r * f * f * 0.85 + r * f * 0.15
		for s in segs:
			var a := TAU * s / segs
			verts.append(Vector3(cos(a) * rr, 0.0, sin(a) * rr))
	for s in segs:
		idx.append_array([0, 1 + (s + 1) % segs, 1 + s])
	for i in range(1, rings):
		var b0 := 1 + (i - 1) * segs
		var b1 := 1 + i * segs
		for s in segs:
			var s1 := (s + 1) % segs
			idx.append_array([b0 + s, b0 + s1, b1 + s])
			idx.append_array([b0 + s1, b1 + s1, b1 + s])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m

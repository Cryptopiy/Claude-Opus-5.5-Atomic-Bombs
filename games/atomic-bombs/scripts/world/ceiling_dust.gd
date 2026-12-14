extends MultiMeshInstance3D
## No simulation step or emission accumulator. A seek can start inside a shower.
const RoomCues := preload("res://scripts/core/room_cues.gd")
const CEILING_COUNT := 2150
const SILL_COUNT := 86
var material := ShaderMaterial.new()
var amount_ratio := 0.


func setup(top: float, mask: int) -> void:
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = QuadMesh.new()
	multimesh.instance_count = CEILING_COUNT + SILL_COUNT
	for i in multimesh.instance_count:
		multimesh.set_instance_transform(i, Transform3D.IDENTITY)
	material.shader = preload("res://shaders/ceiling_dust.gdshader")
	material.set_shader_parameter("ceiling", top)
	material.set_shader_parameter("seam_base", CEILING_COUNT)
	material.set_shader_parameter("first_tap", RoomCues.GRIT)
	material.render_priority = 1
	material_override = material
	custom_aabb = AABB(Vector3(-5.,-1.8,-3.3),Vector3(10.,top+2.,5.))
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	layers = mask
	visible = false


func sample(ground: float, air: float, peak: float, power: float) -> void:
	visible = (ground >= 0. and ground < 9.) or (air >= 0. and air < 9.)
	if visible:
		material.set_shader_parameter("ages", Vector2(ground, air))
		material.set_shader_parameter("force", clampf(pow(maxf(.0,peak)/1.8,.41),0.,1.))
		material.set_shader_parameter("light",power)

extends RefCounted
## Cache the static height of the camera clipmap and the six finer patch levels.
## Walkers, props, wires and debris use the same source as the visible terrain.
## Only the levels whose cell origin changed need to run again. Animated ground
## displacement is added later, at each interpolation vertex, in the range shader.
##
## This project uses the main-thread renderer. All creation and submission goes
## through the render thread entry point, using the main RenderingDevice.

const Heights := preload("res://shaders/terrain_common.gdshaderinc")
const SIDE := 136  # 129 grid vertices plus guard samples for 2:1 rim interpolation
const LEVELS := 14
const PATCHES := 6
const TOTAL := LEVELS + PATCHES
const PROGRAM := """
layout(local_size_x=8, local_size_y=8, local_size_z=1) in;
layout(set=0, binding=0, r32f) uniform restrict writeonly image2D grid;
layout(push_constant, std430) uniform Tile {
	vec2 center;
	float spacing;
	float level;
} tile;
void main() {
	ivec2 cell = ivec2(gl_GlobalInvocationID.xy);
	vec2 xz = tile.center + vec2(cell - ivec2(68)) * tile.spacing;
	float h = t_height(xz);
	imageStore(grid, cell + ivec2(0, int(tile.level) * 136), vec4(h, 0.0, 0.0, 0.0));
}
"""

var texture: Texture2DRD
var dispatches := 0
var _rd: RenderingDevice
var _grid := RID()
var _shader := RID()
var _pipeline := RID()
var _set := RID()
var _prev := PackedVector3Array()
var _inspect := false


func setup() -> void:
	if DisplayServer.get_name()=="headless" or texture!=null:
		return
	_prev.resize(TOTAL)
	_inspect = Args.has("check_heights")
	texture = Texture2DRD.new()
	RenderingServer.call_on_render_thread(_start)


func _start() -> void:
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		return
	var code := RDShaderSource.new()
	code.source_compute = "#version 450\n" + Heights.code + "\n" + PROGRAM
	var spirv := _rd.shader_compile_spirv_from_source(code)
	if spirv == null or not spirv.compile_error_compute.is_empty():
		push_error("Height grid shader failed " + (spirv.compile_error_compute if spirv else "null SPIR-V"))
		return
	_shader = _rd.shader_create_from_spirv(spirv,"terrain_height_grid")
	if not _shader.is_valid():
		push_error("Unable to create the height grid shader")
		return
	_pipeline = _rd.compute_pipeline_create(_shader)
	var fmt := RDTextureFormat.new()
	fmt.format = RenderingDevice.DATA_FORMAT_R32_SFLOAT
	fmt.width = SIDE
	fmt.height = SIDE*TOTAL
	fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
	if _inspect:
		fmt.usage_bits |= RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	_grid = _rd.texture_create(fmt,RDTextureView.new())
	_rd.set_resource_name(_grid,"Clipmap surface grid")
	var output := RDUniform.new()
	output.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	output.binding = 0
	output.add_id(_grid)
	_set = _rd.uniform_set_create([output],_shader,0)
	texture.texture_rd_rid = _grid


func refresh(focus: Vector3, patches: PackedVector3Array) -> void:
	if texture==null or not focus.is_finite():
		return
	var dirty := PackedVector4Array()
	for i in LEVELS+patches.size():
		var tile: Vector3
		if i<LEVELS:
			var step := float(1<<i)
			tile = Vector3(floorf(focus.x/(2.*step))*2.*step,floorf(focus.z/(2.*step))*2.*step,step)
		else:
			tile = patches[i-LEVELS]
		if tile != _prev[i]:
			_prev[i] = tile
			dirty.append(Vector4(tile.x,tile.y,tile.z,float(i)))
	if not dirty.is_empty():
		dispatches += dirty.size()
		RenderingServer.call_on_render_thread(_write.bind(dirty))
		if _inspect:
			RenderingServer.call_on_render_thread(_audit.bind(_prev.duplicate()))


func _write(dirty: PackedVector4Array) -> void:
	if not _set.is_valid():
		return
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list,_pipeline)
	_rd.compute_list_bind_uniform_set(list,_set,0)
	for tile in dirty:
		var record := PackedFloat32Array([tile.x,tile.y,tile.z,tile.w]).to_byte_array()
		_rd.compute_list_set_push_constant(list,record,record.size())
		_rd.compute_list_dispatch(list,SIDE/8,SIDE/8,1)
	_rd.compute_list_end()


## Opt-in comparison of the actual GPU values with the CPU terrain twin.
## Never request a readback while playing or exporting.
func _audit(tiles: PackedVector3Array) -> void:
	if not _grid.is_valid():
		return
	var data := _rd.texture_get_data(_grid,0).to_float32_array()
	if data.size()!=SIDE*SIDE*TOTAL:
		push_error("Height grid readback size mismatch")
		return
	var largest := .0
	var worst := Vector2.ZERO
	var near_delta := .0
	var checks := 0
	var failed := 0
	for i in tiles.size():
		var tile := tiles[i]
		if tile.z==.0:
			continue
		for j in 35:
			var u := (j*23+9)%SIDE
			var v := (j*57+3)%SIDE
			var xz := Vector2(tile.x,tile.y)+Vector2(u-SIDE/2,v-SIDE/2)*tile.z
			var expected := TerrainMath.height(xz.x,xz.y)
			var actual := data[(i*SIDE+v)*SIDE+u]
			var diff := absf(actual-expected)
			if diff > largest:
				largest = diff
				worst = xz
			# The CPU uses 64-bit floats, the shader uses 32. Compare the
			# near strip at millimetre precision. On the remote ridges, allow
			# the horizontal float rounding error to carry through the slope.
			var radius := xz.length()
			if radius<6000.:
				near_delta = maxf(near_delta,diff)
			var mountain := TerrainMath.mountain_mask(xz.x,xz.y)
			var tolerance := .001 + radius*(1.5e-7 + mountain*1.1e-6)
			if not is_finite(actual) or diff>tolerance:
				if failed<4:
					print("HEIGHTGRID deviation level=",i," xz=",xz," gpu=",actual," cpu=",expected," limit=",tolerance)
				failed += 1
			checks += 1
	print("HEIGHTGRID tested=%d worst_delta=%.6f worst_at=%s nearby=%.6f mismatch=%d dispatches=%d" % [checks,largest,worst,near_delta,failed,dispatches])
	if failed>0:
		push_error("Height grid disagrees with terrain at %d samples"%failed)


func shutdown() -> void:
	if texture:
		texture.texture_rd_rid = RID()
		texture = null
		RenderingServer.call_on_render_thread(_free)


func _free() -> void:
	if not _rd:
		return
	if _set.is_valid():
		_rd.free_rid(_set)
	if _pipeline.is_valid():
		_rd.free_rid(_pipeline)
	if _shader.is_valid():
		_rd.free_rid(_shader)
	if _grid.is_valid():
		_rd.free_rid(_grid)
	_set = RID()
	_pipeline = RID()
	_shader = RID()
	_grid = RID()
	_rd = null

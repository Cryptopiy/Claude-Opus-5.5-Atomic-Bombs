class_name EyeFX
extends CompositorEffect
## v2 eye / camera effects on the HDR colour buffer (shaders/compute/eye_fx.comp): physically
## scaled veiling glare of the fireball with a ciliary corona, the retinal after-image of the flash
## and a short chromatic aberration. Runs after transparent geometry and before tone mapping /
## glow. Explosion drives it with set_state() as a pure function of the explosion age.

const SHADER_PATH := "res://shaders/compute/eye_fx.comp"
const COPY_PATH := "res://shaders/compute/vol_copy.comp"
const CTX := &"eye_fx"
const UBO_FLOATS := 16 * 3 + 4 * 6

static var current: EyeFX

var _mutex := Mutex.new()
## state from the main thread: fireball world position (xyz) + radius, glare rgb + streaks,
## after-image anchor world point + angular radius, (positive, negative, CA px, glare cap), active
var _fb_world := Vector4.ZERO
var _glare := Vector4.ZERO
var _ai_point := Vector4.ZERO
var _ai := Vector4.ZERO
var _active := false

var rd: RenderingDevice
var _ok := false
var _shader := RID()
var _pipeline := RID()
var _copy_shader := RID()
var _copy_pipeline := RID()
var _ubo := RID()
var _s_near := RID()
var _s_lin := RID()


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	current = self
	RenderingServer.call_on_render_thread(_init_rd)


## fb_world: fireball centre (world) and radius (m); glare: x gain, y the ball's exposed physical
## luminance, z 1 = always visible (a source the HDR buffer does not show), w corona streak amount; ai_point: world point the after-image is anchored on + its
## angular radius (rad); ai: positive, negative, chromatic aberration (px at 1080p), glare soft knee
## (exposed units).
func set_state(fb_world: Vector4, glare: Vector4, ai_point: Vector4, ai: Vector4) -> void:
	_mutex.lock()
	_fb_world = fb_world
	_glare = glare
	_ai_point = ai_point
	_ai = ai
	_active = glare.x + glare.y + glare.z > 0.0 or ai.x > 0.0 or ai.y > 0.0 or ai.z > 0.0
	_mutex.unlock()


func clear() -> void:
	_mutex.lock()
	_active = false
	_mutex.unlock()


func shutdown() -> void:
	if current == self:
		current = null
	_ok = false
	if rd == null:
		return
	for r in [_ubo, _s_near, _s_lin, _shader, _copy_shader]:
		if r.is_valid():
			rd.free_rid(r)
	rd = null


func _compile(path: String) -> RID:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("EyeFX: missing " + path)
		return RID()
	var src := RDShaderSource.new()
	src.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	src.source_compute = "#version 450\n" + f.get_as_text()
	var spirv := rd.shader_compile_spirv_from_source(src)
	if spirv == null or spirv.compile_error_compute != "":
		push_error("EyeFX: compile error in %s:\n%s" % [path, spirv.compile_error_compute if spirv else "null"])
		return RID()
	return rd.shader_create_from_spirv(spirv, path.get_file())


func _init_rd() -> void:
	rd = RenderingServer.get_rendering_device()
	if rd == null:
		return
	_shader = _compile(SHADER_PATH)
	_copy_shader = _compile(COPY_PATH)
	if not _shader.is_valid() or not _copy_shader.is_valid():
		return
	_pipeline = rd.compute_pipeline_create(_shader)
	_copy_pipeline = rd.compute_pipeline_create(_copy_shader)
	_ubo = rd.uniform_buffer_create(UBO_FLOATS * 4)
	var s := RDSamplerState.new()
	_s_near = rd.sampler_create(s)
	s.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	s.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	_s_lin = rd.sampler_create(s)
	_ok = true


static func _put_mat(a: PackedFloat32Array, o: int, m: Projection) -> void:
	var cols := [m.x, m.y, m.z, m.w]
	for c in 4:
		var v: Vector4 = cols[c]
		a[o + c * 4] = v.x
		a[o + c * 4 + 1] = v.y
		a[o + c * 4 + 2] = v.z
		a[o + c * 4 + 3] = v.w


static func _put_v4(a: PackedFloat32Array, o: int, v: Vector4) -> void:
	a[o] = v.x
	a[o + 1] = v.y
	a[o + 2] = v.z
	a[o + 3] = v.w


func _u(type: int, binding: int, ids: Array) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = type
	u.binding = binding
	for i in ids:
		u.add_id(i)
	return u


func _render_callback(cb_type: int, render_data: RenderData) -> void:
	if not _ok or cb_type != effect_callback_type:
		return
	_mutex.lock()
	var active := _active
	var fbw := _fb_world
	var glare := _glare
	var aip := _ai_point
	var ai := _ai
	_mutex.unlock()
	if not active:
		return
	var rsb := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	var rsd := render_data.get_render_scene_data() as RenderSceneDataRD
	if rsb == null or rsd == null:
		return
	var size := rsb.get_internal_size()
	if size.x < 4 or size.y < 4:
		return
	var cam := rsd.get_cam_transform()
	var proj := rsd.get_view_projection(0)
	var color := rsb.get_color_layer(0)
	var depth := rsb.get_depth_layer(0)
	var u := PackedFloat32Array()
	u.resize(UBO_FLOATS)
	_put_mat(u, 0, proj.inverse())
	_put_mat(u, 16, Projection(Transform3D(cam.basis, Vector3.ZERO)))
	_put_mat(u, 32, proj * Projection(cam.affine_inverse() * Transform3D(Basis.IDENTITY, cam.origin)))
	_put_v4(u, 48, Vector4(size.x, size.y, 0, 0))
	var rel := Vector3(fbw.x, fbw.y, fbw.z) - cam.origin
	_put_v4(u, 52, Vector4(rel.x, rel.y, rel.z, fbw.w))
	_put_v4(u, 56, glare)
	var ad := (Vector3(aip.x, aip.y, aip.z) - cam.origin).normalized()
	_put_v4(u, 60, Vector4(ad.x, ad.y, ad.z, aip.w))
	_put_v4(u, 64, ai)
	# corona rotation is fixed (deterministic); K = 10 (Stiles-Holladay); minimum angle 0.15 deg
	_put_v4(u, 68, Vector4(0.37, 10.0, 0.15, 0.0))
	rd.buffer_update(_ubo, 0, UBO_FLOATS * 4, u.to_byte_array())
	var copy := color
	# the copy feeds the chromatic aberration and the glare's source measurement
	if ai.z > 0.0 or glare.x > 0.0:
		if not rsb.has_texture(CTX, &"copy") or rsb.get_texture_slice_size(CTX, &"copy", 0) != size:
			if rsb.has_texture(CTX, &"copy"):
				rsb.clear_context(CTX)
			rsb.create_texture(CTX, &"copy", RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
				RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT,
				RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)
		copy = rsb.get_texture(CTX, &"copy")
		var cset := UniformSetCacheRD.get_cache(_copy_shader, 0, [_u(RenderingDevice.UNIFORM_TYPE_IMAGE, 0, [color]), _u(RenderingDevice.UNIFORM_TYPE_IMAGE, 1, [copy])])
		var pc := PackedFloat32Array([size.x, size.y, 0.0, 0.0]).to_byte_array()
		var cl0 := rd.compute_list_begin()
		rd.compute_list_bind_compute_pipeline(cl0, _copy_pipeline)
		rd.compute_list_bind_uniform_set(cl0, cset, 0)
		rd.compute_list_set_push_constant(cl0, pc, pc.size())
		rd.compute_list_dispatch(cl0, (size.x + 7) / 8, (size.y + 7) / 8, 1)
		rd.compute_list_end()
	elif not rsb.has_texture(CTX, &"copy"):
		# the shader always declares the copy sampler: bind a 1x1 stand-in until CA is used
		rsb.create_texture(CTX, &"copy", RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
			RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT,
			RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)
	copy = rsb.get_texture(CTX, &"copy")
	var uset := UniformSetCacheRD.get_cache(_shader, 0, [
		_u(RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, 0, [_ubo]),
		_u(RenderingDevice.UNIFORM_TYPE_IMAGE, 1, [color]),
		_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 2, [_s_near, depth]),
		_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 3, [_s_lin, copy])])
	var cl := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(cl, _pipeline)
	rd.compute_list_bind_uniform_set(cl, uset, 0)
	rd.compute_list_dispatch(cl, (size.x + 7) / 8, (size.y + 7) / 8, 1)
	rd.compute_list_end()

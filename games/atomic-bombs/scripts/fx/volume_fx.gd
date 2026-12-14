class_name VolumeFX
extends CompositorEffect
## v2 explosion volume renderer (D046). RenderingDevice compute passes run from the compositor
## before transparent geometry:
##   1. vol_density  : coarse extinction of the cloud structures into a 3D light volume
##   2. vol_transmit : optical depths toward the sun, the fireball and the sky per voxel
##   3. vol_march    : full-detail ray march at reduced resolution (blue-noise jittered)
##   4. vol_temporal : reprojected temporal accumulation with variance clipping
##   5. vol_copy     : scene colour copy (only while the shock lens refracts the background)
##   6. vol_composite: depth-aware upsampling + shock refraction lens + over-compositing
## Explosion fills a VolumeParams block on the main thread and hands it over with set_params();
## the render thread adds the per-view camera data. Everything the passes see is a function of
## the explosion age and the camera, so Movie Maker and the shot rig stay deterministic (the
## temporal history is reset on cuts, age jumps and size changes).

const SHADER_DIR := "res://shaders/compute/"
const CTX := &"vol_fx"
const NOISE_SIZE := 96
const NOISE_MIPS := 7

## quality presets: low-res scale, march step multiplier, light volume size, light ray steps
const PRESETS := {
	"low": {"res": 0.25, "steps": 0.55, "light": 40, "lsteps": 28},
	"medium": {"res": 0.35, "steps": 0.75, "light": 52, "lsteps": 36},
	"high": {"res": 0.5, "steps": 1.0, "light": 64, "lsteps": 48},
	"cinematic": {"res": 0.5, "steps": 1.5, "light": 96, "lsteps": 64},
}

static var current: VolumeFX

var preset := "high"
var res_scale := 0.5
var steps_scale := 1.0
var light_dims := 64
var light_steps := 48
var temporal_blend := 0.12
var jitter := true
## frames of accumulation the shot rig waits after a history reset
var settle_frames := 32

# ---- shared state (main thread writes, render thread reads under the mutex)
var _mutex := Mutex.new()
var _params := PackedFloat32Array()
var _active := false
var _reset_req := true
var _stats := {}

# ---- render-thread state
var rd: RenderingDevice
var _ok := false
var _failed := false
var _shaders := {}
var _noise_bytes: Array[PackedByteArray] = []
var _blue_bytes := PackedByteArray()
var _blue_size := Vector2i(64, 64)
var _noise_a := RID()
var _noise_b := RID()
var _blue := RID()
var _sigma := RID()
var _tau := RID()
var _lv_built := 0
var _ubo_light := RID()
var _s_lin_rep := RID()
var _s_lin_clamp := RID()
var _s_near_clamp := RID()
var _s_near_rep := RID()
var _views := {}
var _light_frame := -1
var _warned_fmt := false


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_PRE_TRANSPARENT
	needs_motion_vectors = false
	current = self
	apply_preset(preset)
	# file data is read here (main thread); GPU objects are created on the render thread
	for p in ["res://data/noise_fbm.bin", "res://data/noise_billow.bin"]:
		var b := FileAccess.get_file_as_bytes(p)
		if b.size() != NOISE_SIZE * NOISE_SIZE * NOISE_SIZE:
			push_error("VolumeFX: noise volume missing or wrong size: " + p)
			_failed = true
		_noise_bytes.append(b)
	var bt = load("res://data/bluenoise64.png")
	if bt is Texture2D:
		var img: Image = bt.get_image()
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RGBA8)
		_blue_size = img.get_size()
		_blue_bytes = img.get_data()
	else:
		push_error("VolumeFX: data/bluenoise64.png missing")
		_failed = true
	if not _failed:
		RenderingServer.call_on_render_thread(_init_rd)


## Releases the GPU objects while the renderer is still alive (called when the environment leaves
## the tree; the static `current` reference would otherwise outlive the RenderingServer at exit).
func shutdown() -> void:
	if current == self:
		current = null
	_ok = false
	# the project renders on the main thread (thread model "safe"): free right away
	_free_rd()
	if Args.has("vfx_verbose"):
		print("VolumeFX: shutdown")


func _notification(what: int) -> void:
	# (no method calls here: the script instance is already being torn down at PREDELETE)
	if what == NOTIFICATION_PREDELETE and rd != null:
		push_warning("VolumeFX freed without shutdown(): GPU objects leak until exit")


func _free_rd() -> void:
	if rd == null:
		return
	_ok = false
	for r in [_noise_a, _noise_b, _blue, _sigma, _tau, _ubo_light, _s_lin_rep, _s_lin_clamp, _s_near_clamp, _s_near_rep]:
		if r.is_valid():
			rd.free_rid(r)
	for k in _views:
		var st: Dictionary = _views[k]
		if st.ubo.is_valid():
			rd.free_rid(st.ubo)
	for n in _shaders:
		if _shaders[n].shader.is_valid():
			rd.free_rid(_shaders[n].shader)
	_shaders.clear()
	_views.clear()
	_noise_a = RID()
	_noise_b = RID()
	_blue = RID()
	_sigma = RID()
	_tau = RID()
	_ubo_light = RID()
	rd = null


# =====================================================================================
# main-thread API

func apply_preset(name: String) -> void:
	var p: Dictionary = PRESETS.get(name, PRESETS["high"])
	preset = name if PRESETS.has(name) else "high"
	_mutex.lock()
	res_scale = p.res
	steps_scale = p.steps
	light_dims = p.light
	light_steps = p.lsteps
	_reset_req = true
	_mutex.unlock()


## Menu quality -> preset (resets the history only when the preset changes); `rel` scales the march
## steps live (auto-quality, 0.4..1).
func set_quality(preset_name: String, rel: float) -> void:
	if preset_name != preset:
		apply_preset(preset_name)
	var p: Dictionary = PRESETS[preset]
	_mutex.lock()
	steps_scale = float(p.steps) * clampf(rel, 0.3, 1.5)
	_mutex.unlock()


## Hands the explosion's parameter block to the renderer (snapshot; packed arrays are values).
func set_params(params: PackedFloat32Array, active: bool) -> void:
	_mutex.lock()
	_params = params
	_active = active
	_mutex.unlock()


func set_active(active: bool) -> void:
	_mutex.lock()
	_active = active
	if not active:
		_reset_req = true
	_mutex.unlock()


## Drops the temporal history (camera cut, age jump, new explosion).
func request_reset() -> void:
	_mutex.lock()
	_reset_req = true
	_mutex.unlock()


func is_ready() -> bool:
	return _ok


func stats() -> Dictionary:
	_mutex.lock()
	var s := _stats.duplicate()
	_mutex.unlock()
	return s


# =====================================================================================
# render thread: setup

const WEATHER_LAYERS: ShaderInclude = preload("res://shaders/compute/weather_layers.gdshaderinc")


func _read_source(name: String, depth: int = 0) -> String:
	if name == "weather_layers.gdshaderinc":
		return WEATHER_LAYERS.code
	if depth > 8:
		push_error("VolumeFX: include depth exceeded at " + name)
		return ""
	var path := SHADER_DIR + name
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("VolumeFX: missing shader source " + path)
		return ""
	var out := PackedStringArray()
	for line in f.get_as_text().split("\n"):
		var s := line.strip_edges()
		if s.begins_with("#include"):
			out.append(_read_source(s.get_slice("\"", 1), depth + 1))
		else:
			out.append(line)
	return "\n".join(out)


func _compile(name: String) -> bool:
	var src := RDShaderSource.new()
	src.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	var text := _read_source(name + ".comp")
	if text == "":
		return false
	src.source_compute = "#version 450\n" + text
	var spirv := rd.shader_compile_spirv_from_source(src)
	if spirv == null or spirv.compile_error_compute != "":
		var err: String = spirv.compile_error_compute if spirv != null else "null"
		push_error("VolumeFX: compile error in %s:\n%s" % [name, err])
		return false
	var sh := rd.shader_create_from_spirv(spirv, "vol_" + name)
	if not sh.is_valid():
		push_error("VolumeFX: shader_create_from_spirv failed for " + name)
		return false
	var pl := rd.compute_pipeline_create(sh)
	_shaders[name] = {"shader": sh, "pipeline": pl}
	return true


func _sampler(filter: int, repeat: bool, mip: bool) -> RID:
	var s := RDSamplerState.new()
	s.min_filter = filter
	s.mag_filter = filter
	s.mip_filter = RenderingDevice.SAMPLER_FILTER_LINEAR if mip else RenderingDevice.SAMPLER_FILTER_NEAREST
	var rep := RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT if repeat else RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	s.repeat_u = rep
	s.repeat_v = rep
	s.repeat_w = rep
	if not mip:
		s.max_lod = 0.0
	return rd.sampler_create(s)


func _init_rd() -> void:
	rd = RenderingServer.get_rendering_device()
	if rd == null:
		push_error("VolumeFX: no RenderingDevice (Forward+/Mobile renderer required)")
		return
	var t0 := Time.get_ticks_usec()
	for n in ["vol_density", "vol_transmit", "vol_march", "vol_temporal", "vol_composite", "vol_copy", "vol_mip"]:
		if not _compile(n):
			_failed = true
			return
	_s_lin_rep = _sampler(RenderingDevice.SAMPLER_FILTER_LINEAR, true, true)
	_s_lin_clamp = _sampler(RenderingDevice.SAMPLER_FILTER_LINEAR, false, false)
	_s_near_clamp = _sampler(RenderingDevice.SAMPLER_FILTER_NEAREST, false, false)
	_s_near_rep = _sampler(RenderingDevice.SAMPLER_FILTER_NEAREST, true, false)
	_noise_a = _make_noise(_noise_bytes[0])
	_noise_b = _make_noise(_noise_bytes[1])
	_noise_bytes.clear()
	var bf := RDTextureFormat.new()
	bf.format = RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
	bf.width = _blue_size.x
	bf.height = _blue_size.y
	bf.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
	_blue = rd.texture_create(bf, RDTextureView.new(), [_blue_bytes])
	_ubo_light = rd.uniform_buffer_create(VolumeParams.size_bytes())
	_ok = _noise_a.is_valid() and _noise_b.is_valid() and _blue.is_valid() and _ubo_light.is_valid()
	print("VolumeFX: init %s in %.1f ms" % ["ok" if _ok else "FAILED", (Time.get_ticks_usec() - t0) / 1000.0])


func _make_noise(bytes: PackedByteArray) -> RID:
	var fmt := RDTextureFormat.new()
	fmt.texture_type = RenderingDevice.TEXTURE_TYPE_3D
	fmt.format = RenderingDevice.DATA_FORMAT_R8_UNORM
	fmt.width = NOISE_SIZE
	fmt.height = NOISE_SIZE
	fmt.depth = NOISE_SIZE
	fmt.mipmaps = NOISE_MIPS
	fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
	var dims: Array[int] = []
	var total := 0
	var s := NOISE_SIZE
	for i in NOISE_MIPS:
		dims.append(s)
		total += s * s * s
		s = maxi(s / 2, 1)
	var data := bytes.duplicate()
	data.resize(total)
	var tex := rd.texture_create(fmt, RDTextureView.new(), [data])
	if not tex.is_valid():
		push_error("VolumeFX: noise texture creation failed")
		return tex
	var sh: Dictionary = _shaders["vol_mip"]
	for i in range(1, NOISE_MIPS):
		var src := rd.texture_create_shared_from_slice(RDTextureView.new(), tex, 0, i - 1, 1, RenderingDevice.TEXTURE_SLICE_3D)
		var dst := rd.texture_create_shared_from_slice(RDTextureView.new(), tex, 0, i, 1, RenderingDevice.TEXTURE_SLICE_3D)
		var pc := PackedInt32Array([dims[i - 1], dims[i - 1], dims[i - 1], 0, dims[i], dims[i], dims[i], 0]).to_byte_array()
		var g := (dims[i] + 3) / 4
		_dispatch_raw(sh, [_u_img(0, src), _u_img(1, dst)], g, g, g, pc)
		rd.free_rid(src)
		rd.free_rid(dst)
	return tex


func _ensure_light_volume() -> void:
	if _lv_built == light_dims and _sigma.is_valid():
		return
	if _sigma.is_valid():
		rd.free_rid(_sigma)
	if _tau.is_valid():
		rd.free_rid(_tau)
	var f := RDTextureFormat.new()
	f.texture_type = RenderingDevice.TEXTURE_TYPE_3D
	f.width = light_dims
	f.height = light_dims
	f.depth = light_dims
	f.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
	f.format = RenderingDevice.DATA_FORMAT_R16_SFLOAT
	_sigma = rd.texture_create(f, RDTextureView.new())
	f.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	_tau = rd.texture_create(f, RDTextureView.new())
	_lv_built = light_dims


# =====================================================================================
# render thread: helpers

func _u_buf(binding: int, rid: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER
	u.binding = binding
	u.add_id(rid)
	return u


func _u_tex(binding: int, sampler: RID, tex: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	u.binding = binding
	u.add_id(sampler)
	u.add_id(tex)
	return u


func _u_img(binding: int, tex: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	u.binding = binding
	u.add_id(tex)
	return u


func _dispatch(name: String, uniforms: Array, gx: int, gy: int, gz: int) -> void:
	_dispatch_raw(_shaders[name], uniforms, gx, gy, gz, PackedByteArray())


func _dispatch_raw(sh: Dictionary, uniforms: Array, gx: int, gy: int, gz: int, pc: PackedByteArray) -> void:
	var uset := UniformSetCacheRD.get_cache(sh.shader, 0, uniforms)
	var cl := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(cl, sh.pipeline)
	rd.compute_list_bind_uniform_set(cl, uset, 0)
	if pc.size() > 0:
		rd.compute_list_set_push_constant(cl, pc, pc.size())
	rd.compute_list_dispatch(cl, gx, gy, gz)
	rd.compute_list_end()


## RenderSceneData's projection is already depth-corrected (y flipped for the top-row-first
## images, reversed Z remapped to 0..1, the layout the depth buffer uses), so the matrices go to the
## shaders as they are. --vfx_corr applies the OpenGL->RD correction on top (diagnostics only).
static func _depth_correction() -> Projection:
	if Args.has("vfx_corr"):
		return Projection(Vector4(1, 0, 0, 0), Vector4(0, -1, 0, 0), Vector4(0, 0, -0.5, 0), Vector4(0, 0, 0.5, 1))
	return Projection.IDENTITY


static func _basis_mat(b: Basis) -> Projection:
	return Projection(Transform3D(b, Vector3.ZERO))


# =====================================================================================
# render thread: per frame

func _render_callback(cb_type: int, render_data: RenderData) -> void:
	if not _ok or cb_type != effect_callback_type:
		return
	_mutex.lock()
	var active := _active
	var params := _params
	var reset := _reset_req
	_reset_req = false
	var lres := res_scale
	var lsteps := light_steps
	var sscale := steps_scale
	_mutex.unlock()
	var fr := Engine.get_frames_drawn()
	# All viewports must discard history on a seek, including the split panels rendered
	# after the first callback. RenderSceneBuffers owns the images, we own each UBO.
	if reset:
		for k in _views:
			_views[k].reset = true
	if (fr & 31) == 0:
		for k in _views.keys():
			var old: Dictionary = _views[k]
			if fr - int(old.get("last_draw", fr)) > 48:
				if old.ubo.is_valid():
					rd.free_rid(old.ubo)
				_views.erase(k)
	# Keep buffers owned by a visible viewport warm during the quiet
	# countdown. Before this, the 48-frame eviction also discarded the
	# main view and recreated five textures on the first bright frame.
	var rsb := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	var rsd := render_data.get_render_scene_data() as RenderSceneDataRD
	if rsb == null or rsd == null:
		return
	var full := rsb.get_internal_size()
	if full.x < 4 or full.y < 4:
		return
	var t0 := Time.get_ticks_usec()
	var lo := Vector2i(maxi(2, ceili(full.x * lres)), maxi(2, ceili(full.y * lres)))
	var key := rsb.get_render_target()
	var st: Dictionary = _views.get(key, {})
	if st.is_empty() or st.full != full or st.lo != lo or not rsb.has_texture(CTX, &"lo_color"):
		if rsb.has_texture(CTX, &"lo_color"):
			rsb.clear_context(CTX)
		var usage := RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
		var ms := RenderingDevice.TEXTURE_SAMPLES_1
		rsb.create_texture(CTX, &"lo_color", RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT, usage, ms, lo, 1, 1, true, false)
		rsb.create_texture(CTX, &"lo_depth", RenderingDevice.DATA_FORMAT_R32G32_SFLOAT, usage, ms, lo, 1, 1, true, false)
		rsb.create_texture(CTX, &"hist0", RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT, usage, ms, lo, 1, 1, true, false)
		rsb.create_texture(CTX, &"hist1", RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT, usage, ms, lo, 1, 1, true, false)
		rsb.create_texture(CTX, &"scene_copy", RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT, usage, ms, full, 1, 1, true, false)
		var ubo: RID = st.get("ubo", RID())
		if not ubo.is_valid():
			ubo = rd.uniform_buffer_create(VolumeParams.size_bytes())
		st = {"full": full, "lo": lo, "ubo": ubo, "cur": 0, "frame": 0, "reset": true,
			"prev_vp": Projection.IDENTITY, "prev_xf": Transform3D.IDENTITY}
		_views[key] = st
	st.last_draw = fr
	if not active or params.size() < VolumeParams.size_bytes()/4:
		st.reset = true
		return
	var color := rsb.get_color_layer(0)
	var depth := rsb.get_depth_layer(0)
	if not _warned_fmt:
		_warned_fmt = true
		var cf := rd.texture_get_format(color)
		if cf != null and cf.format != RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT:
			push_warning("VolumeFX: colour buffer format %d is not RGBA16F" % cf.format)

	# ---- light volume (view independent, once per drawn frame)
	_ensure_light_volume()
	var lp := params.duplicate()
	VolumeParams.write_v4(lp, "lv_dims", Vector4(light_dims, light_dims, light_dims, lsteps))
	if _light_frame != fr:
		_light_frame = fr
		rd.buffer_update(_ubo_light, 0, VolumeParams.size_bytes(), lp.to_byte_array())
		var g := (light_dims + 3) / 4
		_dispatch("vol_density", [_u_buf(0, _ubo_light), _u_tex(1, _s_lin_rep, _noise_a), _u_tex(2, _s_lin_rep, _noise_b), _u_img(3, _sigma)], g, g, g)
		_dispatch("vol_transmit", [_u_buf(0, _ubo_light), _u_tex(1, _s_lin_clamp, _sigma), _u_img(2, _tau)], g, g, g)

	# ---- view data
	var cam_xf := rsd.get_cam_transform()
	var vp := _depth_correction() * rsd.get_view_projection(0)
	var origin := VolumeParams.read_v4(params, "origin")
	var cam_local := cam_xf.origin - Vector3(origin.x, origin.y, origin.z)
	var prev_xf: Transform3D = st.prev_xf
	if not reset and not st.reset:
		# camera cut detection (teleports, view switches)
		var jump := cam_xf.origin.distance_to(prev_xf.origin)
		var turn := cam_xf.basis.z.normalized().dot(prev_xf.basis.z.normalized())
		if jump > 25.0 or turn < 0.97:
			reset = true
	reset = reset or st.reset
	# progressive averaging while nothing moves (shot rig, pause): blend 1/n is unbiased and keeps
	# converging (R2 section 4.4); any change of age or camera falls back to the moving average
	var age_now := origin.w
	var still := not reset and absf(age_now - float(st.get("age", -1.0))) < 1e-7 \
		and cam_xf.origin.distance_to(prev_xf.origin) < 1e-4 \
		and cam_xf.basis.z.normalized().dot(prev_xf.basis.z.normalized()) > 0.9999999
	st.still_n = int(st.get("still_n", 0)) + 1 if still else 1
	st.age = age_now
	var blend := temporal_blend
	if still:
		blend = maxf(1.0 / float(st.still_n), 1.0 / 256.0)
	var prev_vp: Projection = st.prev_vp
	var prev_rel := prev_vp * Projection(prev_xf.affine_inverse() * Transform3D(Basis.IDENTITY, cam_xf.origin))
	if reset:
		prev_rel = vp * Projection(cam_xf.affine_inverse() * Transform3D(Basis.IDENTITY, cam_xf.origin))
	# A fixed initial sample sequence also makes captures independent of earlier takes.
	st.frame = 1 if reset else int(st.frame) + 1
	VolumeParams.write_mat(lp, "inv_proj", vp.inverse())
	VolumeParams.write_mat(lp, "cam_basis", _basis_mat(cam_xf.basis))
	VolumeParams.write_mat(lp, "prev_view_proj", prev_rel)
	VolumeParams.write_v4(lp, "cam_local", Vector4(cam_local.x, cam_local.y, cam_local.z, float(st.frame % 4096)))
	VolumeParams.write_v4(lp, "sizes", Vector4(lo.x, lo.y, full.x, full.y))
	# y: 1 = reset, 2 = still (progressive, no neighbourhood clip), 0 = moving
	VolumeParams.write_v4(lp, "frame_misc", Vector4(blend, 1.0 if reset else (2.0 if still else 0.0), 1.0 if jitter else 0.0, lres))
	var bmax := VolumeParams.read_v4(params, "box_max")
	VolumeParams.write_v4(lp, "box_max", Vector4(bmax.x, bmax.y, bmax.z, bmax.w * sscale))
	rd.buffer_update(st.ubo, 0, VolumeParams.size_bytes(), lp.to_byte_array())
	st.prev_vp = vp
	st.prev_xf = cam_xf
	st.reset = false

	var lo_color := rsb.get_texture(CTX, &"lo_color")
	var lo_depth := rsb.get_texture(CTX, &"lo_depth")
	var cur := int(st.cur)
	var h_new := rsb.get_texture(CTX, &"hist1" if cur == 0 else &"hist0")
	var h_old := rsb.get_texture(CTX, &"hist0" if cur == 0 else &"hist1")
	st.cur = 1 - cur
	var scene_copy := rsb.get_texture(CTX, &"scene_copy")
	var ubo: RID = st.ubo

	var lgx := (lo.x + 7) / 8
	var lgy := (lo.y + 7) / 8
	_dispatch("vol_march", [_u_buf(0, ubo), _u_tex(1, _s_lin_rep, _noise_a), _u_tex(2, _s_lin_rep, _noise_b),
		_u_tex(3, _s_lin_clamp, _tau), _u_tex(4, _s_near_rep, _blue), _u_tex(5, _s_near_clamp, depth),
		_u_img(6, lo_color), _u_img(7, lo_depth)], lgx, lgy, 1)
	_dispatch("vol_temporal", [_u_buf(0, ubo), _u_tex(1, _s_near_clamp, lo_color), _u_tex(2, _s_near_clamp, lo_depth),
		_u_tex(3, _s_lin_clamp, h_old), _u_img(4, h_new)], lgx, lgy, 1)
	var fgx := (full.x + 7) / 8
	var fgy := (full.y + 7) / 8
	var shock := VolumeParams.read_v4(params, "shock")
	var haze := VolumeParams.read_v4(params, "haze")
	if (shock.z > 0.0 and shock.x > 1.0) or haze.x > 0.0:
		var pc := PackedFloat32Array([full.x, full.y, 0.0, 0.0]).to_byte_array()
		_dispatch_raw(_shaders["vol_copy"], [_u_img(0, color), _u_img(1, scene_copy)], fgx, fgy, 1, pc)
	_dispatch("vol_composite", [_u_buf(0, ubo), _u_tex(1, _s_near_clamp, h_new), _u_tex(2, _s_near_clamp, lo_depth),
		_u_tex(3, _s_near_clamp, depth), _u_tex(4, _s_lin_clamp, scene_copy), _u_img(5, color),
		_u_tex(6, _s_lin_rep, _noise_b)], fgx, fgy, 1)

	_mutex.lock()
	_stats = {"cpu_us": Time.get_ticks_usec() - t0, "lo": lo, "full": full, "light": light_dims, "frame": st.frame, "reset": reset, "views": _views.size()}
	_mutex.unlock()

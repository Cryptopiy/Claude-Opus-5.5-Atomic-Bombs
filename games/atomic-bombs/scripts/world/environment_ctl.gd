class_name EnvironmentCtl
extends Node3D
## WorldEnvironment, sun/moon, procedural sky, fog/aerial perspective, time-of-day presets
## and the eye-adaptation (exposure) model driven by the explosion's light at the observer.

const SKY_SHADER := preload("res://shaders/sky.gdshader")

var env: Environment
var world_env: WorldEnvironment
## last values of the shader globals set through set_global() (the compute volume reads them)
var globals := {}
var vol_fx: VolumeFX
## v2 after-blast: the cloud between the observer and the sun dims the sunlight; the cloud covering
## the sky dims the sky light (set every frame by Explosion, 1 = clear)
var sun_occlusion := 1.0
var sky_occlusion := 1.0
var _sun_e_base := 1.0
var _amb_base := 1.0
var eye_fx: EyeFX
var cam_attr: CameraAttributesPractical
var sun: DirectionalLight3D
var moon: DirectionalLight3D
var sky_mat: ShaderMaterial
var weather := Vector4(0.,1.,0.,1.)

## Base exposure per time of day (multiplier) and current adaptation state.
var base_exposure := 1.0
var adapt_log := 0.0          # log2 of the luminance the eye is adapted to (relative to base)
var flash_lum := 0.0          # current metered luminance of the view relative to the ambient scene
## v2.2: always 0. The flash is light (the fireball key light, the lit sky) plus the eye's veiling
## glare (EyeFX), never a uniform overlay (main.gd / ShotRig keep reading it).
var white_out := 0.0
var exposure_override := -1.0
var max_comp := 2.0           # max stops of stop-down (set per time of day, see apply_tod)
var extra_comp := 0.0         # further stops when a nuclear ball dominates the view (apply_tod)
const EXTRA_COMP := 1.5
## bound of the further stop-down (Explosion.step_exposure), to exposure ~0.026: the explosion volume's
## fireball emission is an art scale tuned for exposures >= ~0.03; further down the ball itself would
## turn a dull brown while the ground it lights stays bright (b10 near night: 11 stops at 0.5 s)
const MAX_EXTRA := 2.0
## a scene lit by this many noon suns looks like a normal noon at EXPOSURE_FLOOR (0.42 / 0.105)
const FLOOR_SCENE := 4.0
## fraction of the metered brightening the eye / camera compensates (partial adaptation)
const ADAPT_K := 0.85
## the darkest exposure the eye / camera stops down to (noon base / 4): a flash never makes a night
## scene darker than a stopped-down noon. Only a scene lit beyond FLOOR_SCENE noon suns, or (not at
## noon) a nuclear ball filling the view, goes below it (step_adaptation's `extra`).
const EXPOSURE_FLOOR := 0.105
var _amb_col_base := Color(0.3, 0.38, 0.52)
var _amb_scale_base := 1.0

var tod_params := {}
var _seek_sky_frames := 0


func _ready() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = SKY_SHADER
	if DisplayServer.get_name()!="headless":
		sky_mat.set_shader_parameter("ridge_profile",preload("res://scripts/world/skylines.gd").make())
		sky_mat.set_shader_parameter("weather_fbm",FxResources.noise_fbm())
		weather.w = clampf(Args.get_float("weather",1.),0.,1.)
		sky_mat.set_shader_parameter("atmosphere_detail", weather.w)
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	sky.process_mode = Sky.PROCESS_MODE_AUTOMATIC
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_white = 12.0
	env.tonemap_agx_white = Args.get_float("agxw", 16.0)
	env.tonemap_agx_contrast = Args.get_float("agxc", 1.9)
	if Args.get_str("tonemap", "") == "aces":
		env.tonemap_mode = Environment.TONE_MAPPER_ACES
		env.tonemap_white = 8.0
	env.glow_enabled = not Args.has("noglow")
	env.glow_normalized = false
	env.glow_intensity = 0.3
	env.glow_strength = 1.0
	env.glow_bloom = 0.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.glow_hdr_threshold = 1.8
	env.glow_hdr_scale = 1.2
	env.glow_hdr_luminance_cap = 6.0
	for i in 7:
		env.set_glow_level(i, [0.0, 1.0, 0.7, 0.35, 0.12, 0.05, 0.02][i])
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_density = 0.00003
	env.fog_aerial_perspective = 0.75
	env.fog_sky_affect = 0.0
	env.fog_sun_scatter = 0.25
	env.fog_height = 400.0
	env.fog_height_density = 0.0
	# A small near-field radius anchors feet, loose panels and the
	# instruments without putting a halo around the distant cloud.
	env.ssao_enabled = false
	env.ssao_radius = .54
	env.ssao_intensity = 1.62
	env.ssao_power = 1.33
	env.ssao_detail = .48
	env.ssao_light_affect = .18
	env.ssao_ao_channel_affect = .13
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.02
	env.adjustment_contrast = 1.03
	world_env = WorldEnvironment.new()
	world_env.environment = env
	cam_attr = CameraAttributesPractical.new()
	cam_attr.auto_exposure_enabled = false
	cam_attr.exposure_multiplier = 1.0
	world_env.camera_attributes = cam_attr
	# A headless game-logic run has no GPU. Still create the environment and
	# real lights so tests can cover setup, exposure and cleanup at runtime.
	if DisplayServer.get_name() != "headless":
		vol_fx = VolumeFX.new()
		vol_fx.apply_preset(Args.get_str("volq", "high"))
		var comp := Compositor.new()
		eye_fx = EyeFX.new()
		var effects: Array[CompositorEffect] = [vol_fx, eye_fx]
		comp.compositor_effects = effects
		world_env.compositor = comp
	add_child(world_env)

	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_cull_mask &= ~2
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 3000.0
	sun.directional_shadow_split_1 = 0.01
	sun.directional_shadow_split_2 = 0.06
	sun.directional_shadow_split_3 = 0.3
	sun.shadow_blur = 1.0
	sun.light_angular_distance = 0.53
	sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_AND_SKY
	add_child(sun)
	moon = DirectionalLight3D.new()
	moon.name = "Moon"
	moon.light_cull_mask &= ~2
	moon.shadow_enabled = false
	moon.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	moon.light_color = Color(0.62, 0.72, 1.0)
	add_child(moon)
	apply_tod(Game.tod)


func apply_detail() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var high := Game.quality >= Game.Quality.HIGH
	env.ssao_enabled = high and not Args.has("no_contact")
	# Screen-space AA preserves the depth buffer used by the volume pass.
	var mode := Viewport.SCREEN_SPACE_AA_DISABLED
	if Game.quality > Game.Quality.LOW and not Args.has("no_edge"):
		mode = Viewport.SCREEN_SPACE_AA_SMAA if high else Viewport.SCREEN_SPACE_AA_FXAA
	get_viewport().screen_space_aa = mode


static func dir_from_az_el(az_deg: float, el_deg: float) -> Vector3:
	## az measured from north (-Z) clockwise toward east (+X). Returns direction TOWARD the body.
	var az := deg_to_rad(az_deg)
	var el := deg_to_rad(el_deg)
	return Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el)).normalized()


func _orient_light(l: DirectionalLight3D, to_body: Vector3) -> void:
	# DirectionalLight3D shines along its -Z axis.
	var up := Vector3.UP if absf(to_body.y) < 0.99 else Vector3.FORWARD
	l.global_transform = Transform3D(Basis.looking_at(-to_body, up), Vector3.ZERO)


func apply_tod(t: int) -> void:
	# The haze colours (g_fog_color / g_fog_sun) are derived from the sky model (see _haze_colors);
	# "fog_bright" scales them (1 = distant terrain fades exactly into the horizon sky).
	var p := {}
	match t:
		Game.TimeOfDay.DAWN:
			p = {"az": 68.0, "el": 1.6, "sun_col": Color(1.0, 0.80, 0.55), "sun_e": 1.6, "sky_i": 20.0,
				"exposure": 1.5, "fog": 0.000028, "turb": 1.6, "night": 0.0, "amb": 1.0,
				"amb_col": Color(0.22, 0.24, 0.32), "amb_scale": 1.0, "fog_bright": 1.0}
		Game.TimeOfDay.NOON:
			p = {"az": 100.0, "el": 46.0, "sun_col": Color(1.0, 0.96, 0.9), "sun_e": 3.2, "sky_i": 22.0,
				"exposure": 0.42, "fog": 0.000018, "turb": 1.0, "night": 0.0, "amb": 1.0,
				"amb_col": Color(0.30, 0.38, 0.52), "amb_scale": 1.0, "fog_bright": 1.0}
		Game.TimeOfDay.DUSK:
			p = {"az": 292.0, "el": 2.2, "sun_col": Color(1.0, 0.74, 0.48), "sun_e": 1.5, "sky_i": 20.0,
				"exposure": 1.6, "fog": 0.00003, "turb": 1.8, "night": 0.0, "amb": 1.0,
				"amb_col": Color(0.25, 0.22, 0.30), "amb_scale": 1.0, "fog_bright": 1.0}
		Game.TimeOfDay.PREDAWN:
			# Trinity, 1945-07-16 05:29:45 MWT at 33.68 N 106.48 W: the sun 7.5 deg below the horizon at
			# azimuth 58 (nautical twilight). Deep blue sky, a warm band only low in the east, no moon,
			# a few stars; the clouds get the twilight sky as a soft key from the east plus its ambient
			# (derived from the sky model in _twilight_light, no fake sun). Day-for-night: the sky is
			# scaled up (sky_i) so that it reads at an exposure the bunker and the fireball also work at.
			p = {"az": 58.0, "el": -7.5, "sun_col": Color(1.0, 0.8, 0.6), "sun_e": 0.0, "sky_i": 350.0,
				"exposure": 3.0, "fog": 0.000022, "turb": 1.4, "night": 0.0, "amb": 0.7,
				"stars": 15.0, "amb_scale": 1.0, "fog_bright": 1.0, "twilight": true}
		_:
			# night: moonlight; the clouds get the moon and the night sky's own ambient (v2.2: the
			# former ambient was ~10x the sky's radiance, so dust and smoke glowed like lit fog)
			p = {"az": 0.0, "el": -28.0, "sun_col": Color(1.0, 0.8, 0.6), "sun_e": 0.0, "sky_i": 20.0,
				"exposure": 3.2, "fog": 0.000018, "turb": 1.0, "night": 1.0, "amb": 0.83,
				"amb_col": Color(0.0053, 0.0090, 0.0171), "amb_scale": 1.0, "fog_bright": 1.0}
	tod_params = p
	var sd := dir_from_az_el(p["az"], p["el"])
	_orient_light(sun, sd)
	sun.light_color = p["sun_col"]
	sun.light_energy = p["sun_e"]
	_sun_e_base = float(p["sun_e"])
	sun.visible = p["sun_e"] > 0.0
	sun.shadow_enabled = p["sun_e"] > 0.0
	var md := dir_from_az_el(135.0, 34.0)
	_orient_light(moon, md)
	moon.light_energy = 0.112 * float(p["night"])
	moon.visible = p["night"] > 0.0
	sky_mat.set_shader_parameter("sun_dir", sd)
	weather = Vector4(sd.x, sd.y, sd.z, weather.w)
	sky_mat.set_shader_parameter("moon_dir", md)
	sky_mat.set_shader_parameter("sun_intensity", p["sky_i"])
	sky_mat.set_shader_parameter("turbidity", p["turb"])
	sky_mat.set_shader_parameter("star_intensity", float(p.get("stars", 60.0 * float(p["night"]))))
	var light_dir := sd if sd.y > 0.0 else md
	var tw := []
	if p.get("twilight", false):
		tw = _twilight_light(sd, md, p)
		light_dir = tw[0]
	set_global("g_sun_dir", light_dir)
	set_global("g_night", float(p["night"]))
	env.ambient_light_sky_contribution = 1.0
	env.ambient_light_energy = float(p["amb"])
	_amb_base = float(p["amb"])
	base_exposure = p["exposure"]
	adapt_log = 0.0
	# stop-down allowed by the eye / camera: down to EXPOSURE_FLOOR, the stopped-down noon (2 stops at
	# noon, ~3.8 at dawn and dusk, ~4.9 at night): a flash-lit scene ends up exposed like a flash-lit noon
	max_comp = maxf(log(base_exposure / EXPOSURE_FLOOR) / log(2.0), 2.0)
	# a dark-adapted eye (dawn, dusk, night) that looks straight at a nuclear ball filling the view
	# (Explosion.meter_big) stops down further, up to EXTRA_COMP below the stopped-down noon (c2: the
	# zoomed megaton balls at dawn stayed a featureless glow); at noon the eye is light-adapted: none
	extra_comp = clampf(log(base_exposure / 0.42) / log(2.0), 0.0, EXTRA_COMP)
	# globals for custom shaders (volumes, terrain fog)
	var sc: Color = p["sun_col"]
	var se: float = p["sun_e"]
	var night: float = p["night"]
	var sun_light := Vector4(sc.r * se, sc.g * se, sc.b * se, 1.0)
	var amb: Color = p.get("amb_col", Color(0.32, 0.42, 0.58))
	if tw.size() > 0:
		var tk: Vector3 = tw[1]
		var ta: Vector3 = tw[2]
		sun_light = Vector4(tk.x, tk.y, tk.z, 1.0)
		amb = Color(ta.x, ta.y, ta.z)
	elif night > 0.0:
		# the same moon that lights the terrain (moon.light_energy)
		var me := 0.112 * night
		sun_light = Vector4(0.62 * me, 0.72 * me, 1.0 * me, 1.0)
	set_global("g_sun_light", sun_light)
	var amb_s: float = p.get("amb_scale", 1.0)
	_amb_col_base = amb
	_amb_scale_base = amb_s
	set_global("g_ambient", Vector4(amb.r, amb.g, amb.b, amb_s))
	if Args.has("envdbg"):
		print("LIGHT tod=%d key_dir=%s key=%s amb=%s" % [t, light_dir, sun_light, amb])
	# Haze colours for the aerial perspective, taken from the sky itself just above the horizon so
	# that distant terrain fades into exactly the sky colour behind it (no horizon seam, no grey band).
	var haze := _haze_colors(sd, md, p)
	var fc: Color = haze[0]
	var fsun: Color = haze[1]
	if Args.has("envdbg"):
		print("HAZE tod=%d away=%s fwd=%s zenith=%s" % [t, fc, fsun, _sky_radiance(Vector3.UP, sd, md, p)])
	set_global("g_fog_color", Vector4(fc.r, fc.g, fc.b, p.get("fog_bright", 1.0)))
	# In twilight the broad key is above the horizon but the sun is below it.
	# Preserve the actual solar elevation for the low layer in the valley.
	set_global("g_fog_sun", Vector4(fsun.r, fsun.g, fsun.b, sd.y))
	_apply_fog_density()


## Twilight light for the clouds (sun below the horizon): [direction of the key, key irradiance
## (rgb, light-energy units), ambient radiance (rgb)] from the sky model itself. The key is the
## bright low eastern sky (the 75-deg-wide wedge around the sun's azimuth, 0-20 deg high, integrated
## over its solid angle, minus the hemisphere mean that the ambient already carries); the ambient is
## 0.75 x the mean sky radiance (the volume's convention: noon amb_col ~ 0.75 x the noon sky mean).
func _twilight_light(sd: Vector3, md: Vector3, p: Dictionary) -> Array:
	var sun_az := atan2(sd.x, -sd.z)
	var mean := Vector3.ZERO
	var wsum := 0.0
	for ia in 12:
		var a := TAU * (ia + 0.5) / 12.0
		for el in [3.0, 10.0, 22.0, 40.0, 62.0, 84.0]:
			var e := deg_to_rad(el)
			var w := cos(e)
			mean += _sky_radiance(Vector3(sin(a) * cos(e), sin(e), -cos(a) * cos(e)), sd, md, p) * w
			wsum += w
	mean /= wsum
	var key := Vector3.ZERO
	var kdir := Vector3.ZERO
	var dw := deg_to_rad(15.0) * deg_to_rad(5.0)
	for ia in 5:
		var a: float = sun_az + deg_to_rad(-30.0 + 15.0 * ia)
		for el in [2.5, 7.5, 12.5, 17.5]:
			var e := deg_to_rad(el)
			var dir := Vector3(sin(a) * cos(e), sin(e), -cos(a) * cos(e))
			var rad := _sky_radiance(dir, sd, md, p) - mean
			rad = Vector3(maxf(rad.x, 0.0), maxf(rad.y, 0.0), maxf(rad.z, 0.0))
			key += rad * dw * cos(e)
			kdir += dir * (rad.x + rad.y + rad.z)
	if kdir.length() < 1e-9:
		kdir = dir_from_az_el(rad_to_deg(sun_az), 8.0)
	# (the volumes' key is a sun-like light: Lambert x phase; the sky's own wedge acts as an area light)
	return [kdir.normalized(), key, mean * 0.75]


## g_fog_color = mean horizon radiance away from the sun (90, 180, 270 deg of azimuth from it);
## g_fog_sun = forward lobe fitted 30 deg from the sun with the atm_haze_color() shape.
func _haze_colors(sd: Vector3, md: Vector3, p: Dictionary) -> Array:
	var el := deg_to_rad(0.6)
	var sun_az := atan2(sd.x, -sd.z)
	var away := Vector3.ZERO
	for k in [0.5, 1.0, 1.5]:
		var a: float = sun_az + PI * k
		away += _sky_radiance(Vector3(sin(a) * cos(el), sin(el), -cos(a) * cos(el)), sd, md, p) / 3.0
	var a30 := sun_az + deg_to_rad(30.0)
	var d30 := Vector3(sin(a30) * cos(el), sin(el), -cos(a30) * cos(el))
	var c30 := _sky_radiance(d30, sd, md, p)
	var mu: float = maxf(d30.dot(sd), 0.0)
	var sun_k := pow(mu, 6.0) * 0.8 + pow(mu, 40.0) * 1.5
	var fwd := Vector3.ZERO
	if sun_k > 1e-3:
		fwd = (c30 - away) / sun_k
		fwd = Vector3(maxf(fwd.x, 0.0), maxf(fwd.y, 0.0), maxf(fwd.z, 0.0))
	return [Color(away.x, away.y, away.z), Color(fwd.x, fwd.y, fwd.z)]


## Radiance of the sky shader (without sun disc, stars and explosion) in direction `dir`.
func _sky_radiance(dir: Vector3, sd: Vector3, md: Vector3, p: Dictionary) -> Vector3:
	var col := Vector3.ZERO
	if sd.y > -0.2:
		col = sky_scatter(dir, sd, float(p["sky_i"]), float(p["turb"]))
	var night: float = p["night"]
	if night > 0.0:
		col += sky_scatter(dir, md, 0.012, float(p["turb"])) * night
		col += Vector3(0.0064, 0.0099, 0.0161) * (1.0 + 1.25 * exp(-maxf(dir.y, 0.0) * 8.0)) * night
	return col


# ---------------------------------------------------------------- CPU twin of shaders/sky.gdshader
const SKY_R_E := 6360e3
const SKY_R_A := 6420e3
const SKY_BETA_R := Vector3(5.8e-6, 13.5e-6, 33.1e-6)
const SKY_BETA_M := 21e-6
const SKY_BETA_O := Vector3(0.650e-6, 1.881e-6, 0.085e-6)
const SKY_H_R := 7994.0
const SKY_H_M := 1200.0
const SKY_R_OZ := 6385e3
const SKY_OZ_COL := 15000.0
const SKY_MS := 0.03
const SKY_MS_TINT := Vector3(0.6, 0.8, 1.0)
const SKY_MS_TINT_LOW := Vector3(0.35, 0.6, 1.0)
const SKY_OZ_IN := 6377.5e3
const SKY_OZ_OUT := 6392.5e3
const SKY_TW_COL := Vector3(0.22, 0.45, 1.0)
const SKY_TW_K := 0.0025
const SKY_TW_DEG := 2.2


static func _vexp(v: Vector3) -> Vector3:
	return Vector3(exp(v.x), exp(v.y), exp(v.z))


static func _ch_up(x: float, mu: float) -> float:
	var c := sqrt(0.5 * PI * x)
	return c / ((c - 1.0) * mu + 1.0)


static func _chapman_od(r: float, mu: float, h: float) -> float:
	var e := exp(-(r - SKY_R_E) / h)
	if mu >= 0.0:
		return h * e * _ch_up(r / h, mu)
	var r0 := r * sqrt(maxf(1.0 - mu * mu, 0.0))
	if r0 < SKY_R_E:
		return 1e7
	return h * (2.0 * exp(-(r0 - SKY_R_E) / h) * sqrt(0.5 * PI * r0 / h) - e * _ch_up(r / h, -mu))


static func _len_in(r: float, mu: float, rs: float) -> float:
	var d := r * r * (mu * mu - 1.0) + rs * rs
	if d < 0.0:
		return 0.0
	var sq := sqrt(d)
	if r < rs:
		return -r * mu + sq
	return 2.0 * sq if mu < 0.0 else 0.0


static func _light_tau(r: float, mu: float, bm: float, ly := 1.0) -> Vector3:
	var rr := minf(r / SKY_R_OZ, 0.999)
	var od_o := SKY_OZ_COL / sqrt(maxf(1.0 - rr * rr * (1.0 - mu * mu), 0.0081))
	var k_sh := smoothstep(-0.03, 0.0, ly)
	if k_sh < 1.0:
		var shell := maxf(_len_in(r, mu, SKY_OZ_OUT) - _len_in(r, mu, SKY_OZ_IN), 0.0)
		od_o = lerpf(shell, od_o, k_sh)
	return SKY_BETA_R * _chapman_od(r, mu, SKY_H_R) + Vector3.ONE * (bm * 1.1 * _chapman_od(r, mu, SKY_H_M)) + SKY_BETA_O * od_o


static func sky_scatter(rd: Vector3, l: Vector3, intensity: float, turb: float) -> Vector3:
	var r0 := SKY_R_E + 30.0
	var b := r0 * rd.y
	var t_end := -b + sqrt(b * b - (r0 * r0 - SKY_R_A * SKY_R_A))
	var dg := b * b - (r0 * r0 - SKY_R_E * SKY_R_E)
	if dg >= 0.0 and -b - sqrt(dg) > 0.0:
		t_end = minf(t_end, -b - sqrt(dg))
	var mu := rd.dot(l)
	var pr := 3.0 / (16.0 * PI) * (1.0 + mu * mu)
	var g := 0.76
	var pm := 3.0 / (8.0 * PI) * ((1.0 - g * g) * (1.0 + mu * mu)) / ((2.0 + g * g) * pow(1.0 + g * g - 2.0 * g * mu, 1.5))
	var bm := SKY_BETA_M * turb
	var t_hi := _vexp(-_light_tau(SKY_R_E + 12000.0, l.y, bm, l.y))
	var tint := SKY_MS_TINT_LOW.lerp(SKY_MS_TINT, smoothstep(0.05, 0.4, l.y))
	var ms := t_hi * tint * (SKY_MS * clampf(l.y * 4.0 + 0.6, 0.0, 1.0))
	var dep := maxf(-rad_to_deg(asin(clampf(l.y, -1.0, 1.0))), 0.0)
	ms += SKY_TW_COL * (SKY_TW_K * exp(-dep / SKY_TW_DEG) * (1.0 - smoothstep(-0.02, 0.0, l.y)))
	var tau_v := Vector3.ZERO
	var sum_r := Vector3.ZERO
	var sum_m := Vector3.ZERO
	var sum_ms := Vector3.ZERO
	var t_prev := 0.0
	for i in 16:
		var x1 := float(i + 1) / 16.0
		var t_cur := t_end * x1 * x1 * x1
		var seg := t_cur - t_prev
		var tm := 0.5 * (t_prev + t_cur)
		t_prev = t_cur
		var px := rd.x * tm
		var py := r0 + rd.y * tm
		var pz := rd.z * tm
		var r := sqrt(px * px + py * py + pz * pz)
		var h := r - SKY_R_E
		var dr := exp(-h / SKY_H_R) * seg
		var dm := exp(-h / SKY_H_M) * seg
		var d_o := maxf(0.0, 1.0 - absf(h - 25000.0) / 15000.0) * seg
		var dtau := SKY_BETA_R * dr + Vector3.ONE * (bm * 1.1 * dm) + SKY_BETA_O * d_o
		var tv := _vexp(-(tau_v + dtau * 0.5))
		var att := tv * _vexp(-_light_tau(r, (px * l.x + py * l.y + pz * l.z) / r, bm, l.y))
		sum_r += att * dr
		sum_m += att * dm
		sum_ms += (SKY_BETA_R * dr + Vector3.ONE * (bm * dm)) * tv
		tau_v += dtau
	return (sum_r * SKY_BETA_R * pr + sum_m * (bm * pm) + sum_ms * ms) * intensity


func set_humidity(h: float) -> void:
	Game.humidity = h
	_apply_fog_density()
	set_global("g_humidity", h)


func _apply_fog_density() -> void:
	var base: float = tod_params.get("fog", 0.00003)
	var k := lerpf(0.6, 1.5, Game.humidity)
	env.fog_density = 0.0000005
	set_global("g_fog", Vector4(base * k, lerpf(2200.0, 1400.0, Game.humidity), 5e-6, 0.0))


## Scene illuminance (noon suns) that the base exposure of this time of day renders as a normally
## exposed scene: the meter's reference (noon 1, dawn ~0.28, night / predawn ~0.13).
func scene_ambient() -> float:
	return 0.42 / maxf(base_exposure, 1e-3)


## Advances the eye-adaptation model (v2.2). `lum` is the metered (log-average) luminance of the view
## relative to scene_ambient() minus 1 (0 = nothing brighter than the ambient scene). The eye / camera
## stops down by ADAPT_K of the metered stops (partial adaptation, so a flash still reads as a flash),
## at most max_comp stops (or `cap`) plus `extra` (Explosion.step_exposure: a nuclear ball that
## dominates the view, a scene lit beyond noon); quickly (~0.04 s) toward brighter, slowly (~1.2 s;
## ~0.4 s above max_comp) back: no pumping.
func step_adaptation(lum: float, dt: float, cap := 99.0, extra := 0.0) -> void:
	flash_lum = lum
	var lim := minf(max_comp + clampf(extra, 0.0, MAX_EXTRA), cap)
	var target := clampf(ADAPT_K * log(1.0 + maxf(lum, 0.0)) / log(2.0), 0.0, lim)
	if target > adapt_log:
		adapt_log = lerpf(adapt_log, target, 1.0 - exp(-dt / 0.04))
	else:
		# the stop-down beyond max_comp (squinting at a ball that fills the view, a scene lit beyond
		# noon) relaxes in ~0.4 s once the source dims; the adaptation below it in ~1.2 s (c2: after
		# Tsar's first pulse the dawn scene stayed black through the thermal minimum)
		var tau := 0.4 if adapt_log > max_comp else 1.2
		adapt_log = lerpf(adapt_log, target, 1.0 - exp(-dt / tau))
	white_out = 0.0


func reset_adaptation() -> void:
	adapt_log = 0.0
	flash_lum = 0.0
	white_out = 0.0
	set_flash_sky(0.0, Color.WHITE)


## The sky lit by the fireball also lights the clouds and dust from all sides: the volumes' ambient
## gets the flash sky (atm_flash_sky's mean: e suns x 0.35 x the noon sky per sun, x 0.75 like the
## base ambient). e = fireball irradiance at the camera (noon suns), col = the ball's colour.
func set_flash_sky(e: float, col: Color) -> void:
	var a := _amb_col_base
	if e > 0.0:
		var c := col.srgb_to_linear()
		var lum := maxf(0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b, 1e-4)
		var k := e * 0.35 * 0.75 / lum / maxf(_amb_scale_base, 1e-3)
		a = Color(a.r + k * c.r * 0.33, a.g + k * c.g * 0.51, a.b + k * c.b * 0.87)
	set_global("g_ambient", Vector4(a.r, a.g, a.b, _amb_scale_base))


func current_exposure() -> float:
	if Args.has("expo"):
		return Args.get_float("expo", 1.0)
	if exposure_override > 0.0:
		return exposure_override
	var comp := clampf(adapt_log, 0.0, max_comp + MAX_EXTRA)
	return base_exposure * pow(2.0, -comp)


## A hard cut may bake the sky with the previous camera's exposure.
## Republish the same preset once the new pose and meter have settled.
## This does not change exposure or redraw the radiance map every frame.
func resample_sky() -> void:
	_seek_sky_frames = 2


func _process(_delta: float) -> void:
	if sun and sun.visible:
		sun.light_energy = _sun_e_base * sun_occlusion
	if env:
		env.ambient_light_energy = _amb_base * sky_occlusion
	var e := current_exposure()
	cam_attr.exposure_multiplier = e
	set_global("g_exposure", e)
	if _seek_sky_frames > 0:
		_seek_sky_frames -= 1
		if _seek_sky_frames == 0 and sky_mat and not tod_params.is_empty():
			sky_mat.set_shader_parameter("turbidity",tod_params["turb"])


## Sets a global shader parameter and remembers it for the compute passes (VolumeFX).
func set_global(n: String, v: Variant) -> void:
	globals[n] = v
	RenderingServer.global_shader_parameter_set(n, v)


func _exit_tree() -> void:
	if vol_fx:
		vol_fx.shutdown()
	if eye_fx:
		eye_fx.shutdown()

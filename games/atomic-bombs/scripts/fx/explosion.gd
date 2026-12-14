class_name Explosion
extends Node3D
## One explosion instance. Everything is a function of `age` (seconds since detonation):
## set_age() can scrub to any time (test rig), advance() plays it with the game's time scale.

signal shock_arrived(pressure_psi: float)
signal stage_changed(stage: String)

var prof: ExplosionProfile
var bomb: Dictionary
var gz := Vector3.ZERO            # ground zero (world, on the terrain surface)
var age := -1.0
var observer := Vector3.ZERO      # bunker eye position
var obs_dist := 1000.0            # slant distance burst -> observer
var obs_ground_dist := 1000.0
var arrival_tbl: PackedFloat64Array
var t_shock_obs := 0.0            # blast arrival at the bunker
var t_sound_obs := 0.0
var t_seismic_obs := 0.0
var p_obs := 0.0                  # peak overpressure at the bunker (psi)
var q_obs := 0.0                  # thermal fluence at the bunker (cal/cm2)
var shock_done := false
var seismic_done := false
var stage := ""

var env_ctl: EnvironmentCtl
var bunker: Bunker
var cam: Camera3D

var vol: VolumeParams             # v2 compute volume parameter block (VolumeFX renders it)
var vol_visible := false
var base_steps := 72.0
var fire_light: OmniLight3D
var layers: Array = []            # extra layer nodes with update(age) methods
var wind_v := Vector3.ZERO        # cloud drift velocity (m/s) at mid-cloud height
## photosensitivity safety (<= 3 full-screen flashes per second of display time, D053); main sets
## display_dt to the frame time before advance() (0 when paused / scrubbed / shot rig: bypass)
var governor := FlashGovernor.new()
var display_dt := 0.0
var flash_gain := 1.0


func setup(b: Dictionary, ground_zero: Vector3, p_env: EnvironmentCtl, p_bunker: Bunker, p_cam: Camera3D) -> void:
	bomb = b
	prof = ExplosionProfile.new(b)
	gz = ground_zero
	env_ctl = p_env
	bunker = p_bunker
	cam = p_cam
	arrival_tbl = prof.build_arrival_table()
	var burst := gz + Vector3(0, maxf(prof.hob, 0.0), 0)
	obs_dist = burst.distance_to(observer)
	obs_ground_dist = Vector2(gz.x, gz.z).length()
	t_shock_obs = BlastPhysics.arrival_time(prof.w_kt, obs_dist, prof.surface, prof.conventional)
	p_obs = BlastPhysics.overpressure(prof.blast_yield(), obs_dist, prof.surface, prof.conventional)
	t_sound_obs = maxf(t_shock_obs, 0.0)
	t_seismic_obs = BlastPhysics.seismic_delay(obs_ground_dist)
	q_obs = BlastPhysics.thermal_fluence(prof.w_kt, obs_dist, Game.humidity) if prof.nuclear else 0.0
	_build()
	set_age(0.0)


func _build() -> void:
	vol = VolumeParams.new()
	vol.set_x("box_min", 3, float(int(bomb.get("num", 1)) * 3.17))
	_apply_art_static()
	_setup_front_layers()

	_build_layers()

	fire_light = OmniLight3D.new()
	fire_light.name = "FireLight"
	fire_light.light_cull_mask = OUTDOOR_LAYERS
	fire_light.shadow_enabled = true
	fire_light.omni_attenuation = 1.0
	fire_light.light_energy = 0.0
	add_child(fire_light)
	if VolumeFX.current:
		VolumeFX.current.request_reset()


func _build_layers() -> void:
	var k := prof.kind
	# (v2: the shock lens, the dust wall and the Wilson cloud are part of the compute volume)
	# ejecta / fragments for ground-coupled bursts
	var deb_n := int(prof.a("debris_count", 0))
	# (not for an underwater burst: Baker threw water, not rock - no boulders rising from the lagoon)
	if deb_n == 0 and k != ExplosionProfile.Kind.NUCLEAR_UNDERWATER and (prof.surface or k in [ExplosionProfile.Kind.NUCLEAR_BURIED, ExplosionProfile.Kind.CONVENTIONAL_BURIED, ExplosionProfile.Kind.CONVENTIONAL_SURFACE]):
		deb_n = 2500
	if deb_n > 0:
		var deb := FxLayersLib.DebrisLayer.new()
		deb.name = "Debris"
		add_child(deb)
		var spd := float(prof.a("debris_speed", clampf(sqrt(prof.crater_r * 9.81 * 2.0) * 1.6, 15.0, 400.0)))
		var dc: Array = prof.a("debris_color", [0.33, 0.27, 0.21])
		var size := float(prof.a("debris_size", clampf(prof.crater_r * 0.025, 0.15, 25.0)))
		var ddelay := float(prof.a("debris_delay", float(prof.a("dome_burst", 0.0))))
		deb.setup(self, deb_n, spd, float(prof.a("debris_cone", 50.0)), size, Vector3(dc[0], dc[1], dc[2]), float(prof.a("debris_hot", 0.0)), prof.crater_r * 0.6, ddelay)
		layers.append(deb)


## Slant radius of the shock front at time t (from the cumulative arrival table).
func shock_slant_radius(t: float) -> float:
	if t <= 0.0:
		return 0.0
	var n := arrival_tbl.size()
	for k in n:
		if arrival_tbl[k] >= t:
			if k == 0:
				return 10.0 * t / maxf(arrival_tbl[0], 1e-6)
			var r0 := 10.0 * pow(1.06, k - 1)
			var r1 := 10.0 * pow(1.06, k)
			var f := (t - arrival_tbl[k - 1]) / maxf(arrival_tbl[k] - arrival_tbl[k - 1], 1e-9)
			return lerpf(r0, r1, f)
	return 10.0 * pow(1.06, n - 1)


func _apply_art_static() -> void:
	var c := func(key: String, def: Array) -> Vector3:
		var v: Array = prof.a(key, def)
		return Vector3(v[0], v[1], v[2])
	var ca: Vector3 = c.call("head_color_early", [0.34, 0.17, 0.08] if not prof.dusty else [0.32, 0.20, 0.11])
	# late cap: condensate + smoke (near-white in the archive photos of air bursts: Hiroshima,
	# Nagasaki, Grable), dust-laden for surface/underground bursts
	var cb: Vector3 = c.call("head_color_late", [0.80, 0.77, 0.73] if not prof.dusty else [0.52, 0.44, 0.36])
	vol.set_v4("head_col_a", Vector4(ca.x, ca.y, ca.z, 0.0))
	vol.set_v4("head_col_b", Vector4(cb.x, cb.y, cb.z, float(prof.a("dark_base", 0.6))))
	var sc: Vector3 = c.call("stem_color", [0.27, 0.20, 0.14] if prof.dusty else [0.42, 0.36, 0.30])
	vol.set_v4("stem_col", Vector4(sc.x, sc.y, sc.z, float(prof.a("stem_stretch", 1.1))))
	var kc: Vector3 = c.call("skirt_color", [0.60, 0.55, 0.48] if (prof.surface or prof.dusty) else [0.52, 0.48, 0.43])
	# a dry-land skirt is lofted soil: never brighter than the dust wall (davy's 700 m near-white
	# 'snowbank'); coral, water and snow sites keep their white skirts
	var land := not prof.humid_site and not bool(prof.bomb.get("snow", false)) and prof.kind != ExplosionProfile.Kind.NUCLEAR_UNDERWATER
	if land and 0.2126 * kc.x + 0.7152 * kc.y + 0.0722 * kc.z > 0.45:
		var kd := dust_albedo(Color(kc.x, kc.y, kc.z), 0.45, 0.5)
		kc = Vector3(kd.r, kd.g, kd.b)
	# afterwind: the rising cloud pulls the base surge / dust back toward ground zero
	vol.set_v4("skirt_col", Vector4(kc.x, kc.y, kc.z, float(prof.a("skirt_inflow", 0.5 if prof.nuclear else 0.0))))
	# ground under the cloud (bounce light, dome colour): the terrain's sand, or its snow on the snow
	# sites (r1 review: Tsar / Test 219 bounced beige desert light; terrain.gdshader snow colour)
	var snow_site := (bool(prof.bomb.get("snow", false)) and Game.snow_override != 0) or Game.snow_override == 1
	var gcv: Vector3 = c.call("ground_color", [0.86, 0.89, 0.93] if snow_site else [0.55, 0.47, 0.38])
	# w (set per frame in _update_volume): scale of the bounce on the physical 2 rho cos(theta)
	# (vol_march), such that the bounce's luminance is the effective albedo _bounce_albedo(): the
	# site's colour only tints it (sand warm, snow cold)
	_gnd_lum = maxf(gcv.x * 0.2126 + gcv.y * 0.7152 + gcv.z * 0.0722, 0.05)
	vol.set_v4("ground_col", Vector4(gcv.x, gcv.y, gcv.z, _bounce_albedo(0.0) / _gnd_lum))
	var tint: Array = prof.a("fireball_tint", [1.0, 1.0, 1.0, 0.0])
	vol.set_v4("fb_tint", Vector4(tint[0], tint[1], tint[2], tint[3]))
	# NO2 (Glasstone 2.123): the young nuclear cloud is red-brown before it whitens
	var no2_def := 0.8 if (prof.nuclear and not prof.is_column_kind() and prof.kind != ExplosionProfile.Kind.NUCLEAR_UNDERWATER) else 0.0
	vol.set_v4("head_detail", Vector4(float(prof.a("head_noise_amp", 0.30)), float(prof.a("billow_sharp", 1.3)), float(prof.a("erosion", 0.8)), float(prof.a("no2", no2_def))))
	base_steps = float(prof.a("steps", 72.0))
	var wv: Array = prof.a("wind", [2.5, -1.5])
	wind_v = Vector3(float(wv[0]), 0.0, float(wv[1]))
	vol.set_v4("wind", Vector4(wind_v.x, 0.0, wind_v.z, maxf(prof.cloud_top * 0.5, 50.0)))
	# boiling speed (noise cells / s): nuclear clouds scale with their stabilisation time; HE smoke
	# and ejecta columns boil on an absolute (seconds) scale or they freeze for seconds (review c2)
	var churn := float(prof.a("churn_abs", 0.12))
	if prof.nuclear and not prof.is_column_kind():
		churn = float(prof.a("churn", 1.2)) / maxf(prof.t_stab, 10.0)
	vol.set_v4("misc", Vector4(float(prof.a("head_lobes", 0.0)), float(prof.a("col_detail", 0.0)), 1.0 if prof.is_column_kind() else 0.0, churn))
	vol.set_v4("debug", Vector4(Args.get_int("vdebug", 0), 0, 0, 0))
	# x flat cut y, y HE flame 0/1, z unburnt FAE aerosol (front + 1, 0 = none) (HE) or thermal-minimum
	# weight (nuclear), w flame churn phase (HE) or surface roughness (nuclear)
	vol.set_v4("fb_misc", Vector4(-1e9, 0.0 if prof.nuclear else 1.0, 0.0, 0.0))
	var dcol: Array = prof.a("dome_color", [-1.0, -1.0, -1.0])
	vol.set_v4("dome_col", Vector4(dcol[0], dcol[1], dcol[2], float(prof.a("soot", 0.0))))
	# attached nuclear stems meander a little by default (straight pipes read as CG)
	var cone := float(prof.a("col_cone", 0.0)) if prof.is_column_kind() else 0.0
	var top_flare := 0.0 if prof.is_column_kind() else float(prof.a("stem_top_flare", 0.0))
	vol.set_v4("stem_misc", Vector4(cone, top_flare, float(prof.a("stem_twist", 0.0)), float(prof.a("stem_wobble", 0.35 if (prof.nuclear and not prof.is_column_kind()) else 0.0))))
	# toroidal vortex: ring radius rel. R, Lamb-Oseen core rel. H; accumulated angle and phase per frame
	vol.set_v4("vortex", Vector4(float(prof.a("vortex_ring", 0.62)), float(prof.a("vortex_core", 0.5)), 0.0, 0.0))
	vol.set_rings([])


# ---------------------------------------------------------------- blast-front structures (v2)
# Shock lens, dust wall and Wilson cloud: same physics as the v1 layer nodes, now fields of the
# compute volume (depth-tested, lit like the cloud, no proxy meshes).

var _gnd_lum := 0.48              # luminance of the ground colour (bounce light)

# Effective ground albedo of the bounce light under a cap of radius r (m): profile key ground_bounce
# (default 0.7) under clouds up to ~2.5 km wide, falling to ground_bounce_wide (default 0.25) of it
# for caps of 16 km and more. Art scale tuned to the review: with the terrain's art albedos (sand
# 0.48, snow 0.89 in luminance) the undersides of 20-50 km caps came out as bright as their tops
# (lit/shadow 2.3x on Tsar at noon, 3.6x on Bravo), while small dense clouds (Davy Crockett, Little
# Boy) need the full bounce (r1: 4.5-6x, before 10-15x). A wide cap sees mostly the ground under
# itself, which lies under its dust and its stem's skirt and, off noon, in its shadow; the light
# volume (64^3 over the whole cloud, ~1 km voxels on Tsar) resolves neither. The ground's colour
# tints the bounce only: snow at the snow sites, sand elsewhere. Pure function of the cap radius
# (head_state, i.e. of the age).
func _bounce_albedo(r: float) -> float:
	var k := float(prof.a("ground_bounce", 0.7))
	var wide := float(prof.a("ground_bounce_wide", 0.25))
	return k * lerpf(1.0, wide, smoothstep(2500.0, 16000.0, r))

var _fx_shock_amp := 1.0
var _fx_shock_rim := 0.06
var _fx_tp_h := 0.0
var _fx_x_m := 1e9
var _fx_cond_k := 0.0
var _fx_dust_amount := 1.0
var _fx_dust_hes := 1.0
var _fx_dust_hcap := 4.0
var _fx_dust_tau := 1.0
var _fx_dust_t0 := 0.0
var _fx_dust_p0 := 1.0
var _fx_dust_prec := false
var _fx_dust_ragged := 0.45
var _fx_dust_col := Color(0.6, 0.53, 0.44)
var _fx_wil_t0 := 0.0
var _fx_wil_dur := 1.0
var _fx_wil_amount := 0.0
var _fx_wil_flatten := 1.0
var _fx_wil_clear := 1.0
var _fx_wil_tau := 1.0
var _fx_wil_thick := 0.3
var _fx_wil_discs := 0.0


func _setup_front_layers() -> void:
	# shock: at kilometres an HE or sub-kiloton front is a faint shimmer, not a line
	_fx_shock_amp = 0.2 if prof.conventional else lerpf(0.2, 1.0, smoothstep(0.5, 3.0, prof.blast_yield()))
	if prof.kind == ExplosionProfile.Kind.NUCLEAR_UNDERWATER:
		_fx_shock_amp *= 0.2
	_fx_shock_amp *= float(prof.a("shock_refraction", 1.0))
	# schlieren rim (art key): a uniform sky does not change under a pure shift, so the front gets a
	# faint edge scaled by its physical deflection (weak for the air shock of an underwater burst)
	_fx_shock_rim = float(prof.a("shock_rim", 0.06)) * (0.3 if prof.kind == ExplosionProfile.Kind.NUCLEAR_UNDERWATER else 1.0)
	# a visible condensation band in the front is only justified for big yields in humid air
	_fx_cond_k = (smoothstep(300.0, 5000.0, prof.w_kt) if prof.nuclear else 0.0) * float(prof.a("shock_condensation", 1.0))
	# dust wall
	_fx_dust_amount = 1.0 if (prof.surface or prof.dusty) else 0.55
	if prof.kind == ExplosionProfile.Kind.NUCLEAR_UNDERWATER:
		_fx_dust_amount = 0.0
	_fx_dust_amount *= float(prof.a("dust_wall", 1.0))
	var dc: Array = prof.a("dust_color", [0.66, 0.58, 0.48])
	var dcol := dust_albedo(Color(float(dc[0]), float(dc[1]), float(dc[2])))
	_fx_dust_col = dcol
	vol.set_v4("dust_col", Vector4(dcol.r, dcol.g, dcol.b, 0.0))
	# thermal precursor (G&D 3.79-3.80): the thermal pulse heats a layer over heat-absorbing ground
	# that the blast wave then outruns: nuclear, scaled HOB below ~800 ft (244 m/kt^1/3), enough
	# yield for the thermal layer, not over water, snow or wet ground (p > 6 psi is checked per frame)
	var sh := maxf(prof.hob, 0.0) / pow(maxf(prof.w_kt, 1e-6), 1.0 / 3.0)
	var dry: bool = Game.humidity < 0.6 and not prof.humid_site and not bool(prof.bomb.get("snow", false))
	var auto_prec := prof.nuclear and not buried_kind() and prof.kind != ExplosionProfile.Kind.NUCLEAR_UNDERWATER \
		and prof.hob > 0.0 and sh < 244.0 and prof.w_kt >= 1.0 and dry
	_fx_dust_prec = bool(prof.a("precursor", auto_prec))
	_fx_dust_ragged = 1.0 if _fx_dust_prec else (0.6 if prof.conventional else 0.45)
	_fx_dust_hes = FxLayersLib.he_scale(prof)
	var wc := pow(maxf(prof.blast_yield(), 1e-6), 1.0 / 3.0)
	_fx_dust_hcap = 4.0 * _fx_dust_hes if prof.conventional else 20.0 * wc * (1.8 if _fx_dust_prec else 1.0)
	_fx_dust_hcap = float(prof.a("dust_wall_h_max", _fx_dust_hcap))
	# fade time once the ring forms: HE ~0.25 s (Mk 82) .. 1.2 s (MOAB); nuclear 2.5 s x W^1/3
	_fx_dust_tau = float(prof.a("dust_wall_tau", (5.4 if prof.conventional else 2.5) * wc))
	_fx_dust_p0 = 0.6 if _fx_dust_prec else 1.0
	var r_on := prof.r_fb_max * 1.5
	var hb := maxf(prof.hob, 0.0)
	_fx_dust_t0 = BlastPhysics.arrival_time(prof.w_kt, sqrt(r_on * r_on + hb * hb), prof.surface, prof.conventional)
	# Wilson cloud: the rarefaction behind the front cools humid air (RH > ~0.55); a spherical shell
	# is a kiloton phenomenon, above ~150 kt only bombs whose profile asks for it get one
	var big := prof.w_kt > 150.0
	_fx_wil_amount = clampf((maxf(Game.humidity, float(prof.a("wilson_hum_min", 0.0))) - 0.45) / 0.35, 0.0, 1.0) * float(prof.a("wilson", 0.0 if big else 1.0))
	_fx_wil_dur = maxf(prof.wilson_t, 0.25) * float(prof.a("wilson_duration", 1.0))
	if prof.art.has("wilson_dur_s"):
		_fx_wil_dur = float(prof.art["wilson_dur_s"])
	_fx_wil_t0 = float(prof.a("wilson_start", 0.0))
	if _fx_wil_t0 <= 0.0:
		_fx_wil_t0 = prof.wilson_t0
	_fx_wil_flatten = float(prof.a("wilson_flatten", 0.55 if big else (0.9 if prof.surface else 0.75)))
	_fx_wil_thick = float(prof.a("wilson_thick", 0.3))
	_fx_wil_discs = float(prof.a("wilson_discs", 0.6 if big else (0.0 if prof.surface else 0.3)))
	_fx_wil_clear = float(prof.a("wilson_clear", 1.0 if prof.surface else 0.4))
	_fx_wil_tau = float(prof.a("wilson_opacity", 1.4 if prof.surface else 0.9))


## Colour of the burst's light: blackbody of the fireball; an underwater burst has no fireball in
## the air - its first light is the blue-white glow of the bubble seen through the water (never
## orange: Baker has no orange/red at any stage).
func _fire_color(temp: float) -> Color:
	if prof.kind == ExplosionProfile.Kind.NUCLEAR_UNDERWATER:
		return Color(0.72, 0.84, 1.0)
	return _bb_color(temp)


func buried_kind() -> bool:
	return prof.kind == ExplosionProfile.Kind.NUCLEAR_BURIED or prof.kind == ExplosionProfile.Kind.CONVENTIONAL_BURIED


## Lofted dust is the site soil seen as a cloud of fine particles: a tan, a little darker and more
## saturated than the bright soil colour some profiles give (near-white 'snowbank' otherwise).
static func dust_albedo(c: Color, cap := 0.52, k_tan := 0.4) -> Color:
	var lum := 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
	var tan := Color(1.0, 0.84, 0.62)
	var tl := 0.2126 * tan.r + 0.7152 * tan.g + 0.0722 * tan.b
	var l2 := minf(lum, cap)
	var out := c * (l2 / maxf(lum, 1e-4))
	return out.lerp(tan * (l2 / tl), k_tan)


## Refractive index step across a shock of p psi: (n0 - 1) (rho2/rho1 - 1) with Rankine-Hugoniot
## rho2/rho1 = (7 + 6x)/(7 + x), x = p/P0, n0 - 1 = 2.77e-4 (1.33e-5 at 1 psi).
static func shock_dn(p_psi: float) -> float:
	var x := maxf(p_psi, 0.0) / BlastPhysics.P0_PSI
	return 1.384e-3 * x / (7.0 + x)


func _update_fronts(t: float) -> void:
	var w := prof.blast_yield()
	var buried := prof.kind == ExplosionProfile.Kind.NUCLEAR_BURIED or prof.kind == ExplosionProfile.Kind.CONVENTIONAL_BURIED
	var burst_y := maxf(prof.hob, 0.0)
	var fsr: float = prof.fireball_state(maxf(t, 0.0))["radius"]
	# ---- the physical front (independent of the lens switches: the triple point also sets how high
	# the dust behind the Mach stem climbs). Mach reflection (air bursts): beyond the formation range
	# x_m the incident and the ground-reflected fronts fuse into the Mach stem up to the triple point,
	# which rises as the front runs out (shape of G&D fig. 3.73: ~0.15 HOB ((x - x_m) / HOB)^1.2).
	_fx_tp_h = 0.0
	_fx_x_m = 1e9
	var hob := maxf(prof.hob, 0.0)
	var slant := 0.0
	var p := 0.0
	var tp := 0.0
	var thick := 0.0
	var mach := false
	if t > 0.0 and not buried:
		slant = shock_slant_radius(t)
		p = BlastPhysics.overpressure(w, slant, prof.surface, prof.conventional)
		if slant > 1.0 and p > 0.05:
			tp = BlastPhysics.positive_phase(w, p, prof.surface)
			thick = clampf(0.15 * BlastPhysics.C0 * tp, 0.1, slant * 0.08)
			mach = hob > maxf(4.0 * thick, 0.02 * slant) and slant > hob * 1.02
			if mach:
				var xg := sqrt(slant * slant - hob * hob)
				_fx_x_m = BlastPhysics.mach_stem_range(w, hob)
				if xg > _fx_x_m:
					_fx_tp_h = minf(0.15 * hob * pow((xg - _fx_x_m) / hob, 1.2), slant * 0.8)
	# ---- shock lens (R2 8.2): index step from Rankine-Hugoniot, Mach stem, ground-reflected front
	vol.set_v4("shock", Vector4.ZERO)
	vol.set_v4("shock_misc", Vector4.ZERO)
	vol.set_v4("shock_refl", Vector4.ZERO)
	vol.set_v4("shock_rim", Vector4.ZERO)
	if t > 0.0 and not buried and not FxLayersLib.is_off("shock") and _fx_shock_amp > 0.0:
		# the front is not separable from the fireball until it has left it
		var out := smoothstep(1.2, 1.6, slant / maxf(fsr, 1.0))
		if slant > 1.0 and p > 0.05 and out > 0.0:
			var dn := shock_dn(p)
			var refl := Vector4.ZERO
			if mach:
				# The stem carries about the front of a 2W surface reflection. The reflected front is a
				# shell around the image point under the ground; it runs through air the incident
				# front has already compressed and heated, so it is faster and catches up: its radius
				# makes it meet the incident front exactly at the triple point (R_r^2 = R^2 + 4 HOB
				# h_tp; equal radii, meeting at the ground, inside x_m: regular reflection)
				var p_stem := BlastPhysics.overpressure(2.0 * w, slant, false, prof.conventional)
				var stem_gain := clampf(shock_dn(p_stem) / maxf(dn, 1e-9) - 1.0, 0.0, 2.0)
				var dn_r := maxf(shock_dn(BlastPhysics.reflected_pressure(p)) - dn, 0.0)
				refl = Vector4(sqrt(slant * slant + 4.0 * hob * _fx_tp_h), dn_r * out, _fx_x_m, stem_gain)
			var hum := clampf((Game.humidity - 0.45) / 0.35, 0.0, 1.0)
			var t_end := 40.0 if prof.w_kt > 10000.0 else 12.0
			var cond := _fx_cond_k * hum * smoothstep(4.0 if prof.w_kt <= 10000.0 else 1.5, 10.0, p) * (1.0 - smoothstep(t_end * 0.5, t_end, t)) * out
			vol.set_v4("shock", Vector4(slant, burst_y, dn * _fx_shock_amp * out, thick))
			# condensation sheet: forms where the negative phase starts, ~C0 t+ behind the front
			vol.set_v4("shock_misc", Vector4(_fx_tp_h, cond, clampf(BlastPhysics.C0 * tp * 0.6, thick * 2.0, slant * 0.12), float(prof.a("shock_max_px", 9.0))))
			vol.set_v4("shock_refl", refl)
			# veil: dust lofted at ground zero rides the reflected front as a pale dome under the
			# ball (where the ground pressure, doubled by the reflection, drives a strong wind: from a
			# few psi, the dust wall starts at ~1; it thins as the dome grows)
			var veil := 0.0
			if refl.x > 0.0 and not prof.conventional:
				veil = float(prof.a("refl_dome", 0.35)) * smoothstep(3.0, 30.0, BlastPhysics.overpressure(w, hob, false, false)) * (1.0 - smoothstep(0.6, 1.0, _fx_tp_h / maxf(hob, 1.0))) * out
			vol.set_v4("shock_rim", Vector4(_fx_shock_rim * out, dn * out, _fx_shock_rim * out, veil))
	# ---- dust wall
	vol.set_v4("dust", Vector4.ZERO)
	vol.set_v4("dust_misc", Vector4.ZERO)
	if _fx_dust_amount > 0.0 and t > 0.0 and not FxLayersLib.is_off("dust"):
		if buried:
			_update_dust_buried(t, w)
		else:
			_update_dust_wall(t, t, w, burst_y, fsr, 1.0)
	# ---- Wilson cloud
	vol.set_v4("wilson", Vector4.ZERO)
	if _fx_wil_amount > 0.0 and t >= _fx_wil_t0 and t <= _fx_wil_t0 + _fx_wil_dur * 2.2 and not FxLayersLib.is_off("wilson"):
		var x := (t - _fx_wil_t0) / _fx_wil_dur
		var opw := smoothstep(0.0, 0.15, x) * (1.0 - smoothstep(0.9, 2.2, x)) * _fx_wil_amount
		if opw > 0.005:
			# forms in the air the front has just crossed and stays in that air
			var wr := shock_slant_radius(minf(t, _fx_wil_t0 + _fx_wil_dur * 0.6)) * 0.92
			var cy := 0.0 if prof.kind == ExplosionProfile.Kind.NUCLEAR_UNDERWATER else burst_y
			vol.set_v4("wilson", Vector4(wr, _fx_wil_flatten, _fx_wil_thick, _fx_wil_tau * opw))
			vol.set_v4("wilson_misc", Vector4(smoothstep(0.35, 2.0, x), lerpf(-1.2, 0.55, smoothstep(0.3, 1.8, x) * _fx_wil_clear), _fx_wil_discs, cy))


# dust raised by the wind behind the ground shock; te: time since the air shock started
func _update_dust_wall(t: float, te: float, w: float, burst_y: float, fsr: float, k: float) -> void:
	var r := prof.shock_ground_radius(te, arrival_tbl)
	if r <= 1.0:
		return
	var slant2 := sqrt(r * r + burst_y * burst_y)
	var p2 := BlastPhysics.overpressure(w, slant2, prof.surface, prof.conventional)
	# dust is raised only where the wind behind the front is strong (> ~1 psi)
	var op := clampf((p2 - _fx_dust_p0) / 2.5, 0.0, 1.0) * _fx_dust_amount * k
	# never inside or hugging the fireball (the old grey 'puck' under the ball)
	var r_ref := maxf(fsr, prof.r_fb_max if prof.conventional else 0.0)
	op *= smoothstep(1.3, 1.8, slant2 / maxf(r_ref, 0.5))
	if prof.conventional:
		op *= exp(-r / (120.0 * _fx_dust_hes))
	# the ring thins out as it races away (dust settles / spreads behind the front)
	op *= exp(-maxf(te - _fx_dust_t0, 0.0) / maxf(_fx_dust_tau, 0.05))
	if op <= 0.01:
		return
	var h: float
	if prof.conventional:
		h = clampf(r * 0.02, 1.0 * _fx_dust_hes, 4.0 * _fx_dust_hes)
	else:
		h = clampf(r * 0.02, 2.0, _fx_dust_hcap) * (1.0 + clampf(p2 / 10.0, 0.0, 1.0))
		if _fx_dust_prec:
			h *= 1.8
		# behind the Mach stem the flow is uniform up to the triple point: the dust climbs with it
		if _fx_tp_h > 0.0:
			h = maxf(h, minf(_fx_tp_h * 0.5, _fx_dust_hcap * 1.5))
	h = minf(h, _fx_dust_hcap * (1.5 if _fx_tp_h > 0.0 else 1.0))
	# thermal precursor: only where the thermal layer outruns the front (strong, low bursts
	# over heat-absorbing ground, p > 6 psi)
	var prec := _fx_dust_prec and p2 > 6.0
	# lofted tail: dust carried by the wind behind the front, longer for big fronts
	var tail := clampf(r * 0.08, h * 4.0, h * 16.0)
	vol.set_v4("dust", Vector4(r, h, op, _fx_dust_ragged))
	vol.set_v4("dust_misc", Vector4(minf(h * 2.0 / r, 0.15), h * 2.2 if prec else 0.0, minf(r * 0.06, 400.0) if prec else 0.0, tail))


# Buried charge: the first beat is the heave of the ground (dome, not mine) with a thin skin of
# spalled soil over it; the gas vents at col_delay and only then drives a (weak) air shock that
# raises a dust ring. Before, a flat dust slab raced out at air-shock speed from t = 0.
func _update_dust_buried(t: float, w: float) -> void:
	var depth := absf(prof.hob)
	var t_vent := float(prof.a("col_delay", prof.a("dome_burst", 0.3)))
	var r_sp := maxf(depth * 1.6, 3.0)
	if t < t_vent * 1.3:
		# spall: the surface jumps within ~depth / c_soil, rises to a few metres and falls back
		var t_up := minf(t_vent * 0.15, 0.05)
		var hs := r_sp * 0.12 * smoothstep(0.0, t_up * 3.0, t) * (1.0 - smoothstep(t_vent * 0.8, t_vent * 1.3, t))
		if hs > 0.05:
			vol.set_v4("dust", Vector4(r_sp * (0.85 + 0.15 * smoothstep(0.0, t_vent, t)), hs, 0.7 * _fx_dust_amount, 0.5))
			vol.set_v4("dust_misc", Vector4(0.0, 0.0, 0.0, -1.0))
			# the heaved skin is coarse soil and clods, darker than the fine dust lofted later
			var sc := _fx_dust_col * 0.6
			vol.set_v4("dust_col", Vector4(sc.r, sc.g, sc.b, 0.0))
		return
	vol.set_v4("dust_col", Vector4(_fx_dust_col.r, _fx_dust_col.g, _fx_dust_col.b, 0.0))
	# vented: a weak air shock from the vent (scaled down by the buried coupling in blast_yield)
	_update_dust_wall(t, t - t_vent, w, 0.0, 0.0, 0.6)


func current_stage(t: float) -> String:
	if t < 0.0:
		return ""
	if not prof.nuclear:
		if t < prof.fb_duration * 0.4:
			return "flash"
		if t < prof.fb_duration * 1.2:
			return "fireball"
		if t < prof.t_stab * 0.5:
			return "rise"
		return "stabilization"
	if t < prof.tmin * 3.0:
		return "flash"
	if t < prof.t_fb_max * 2.0:
		return "fireball"
	if t < prof.t_fb_max * 6.0:
		return "breakaway"
	if t < prof.t_stab * 0.8:
		return "rise"
	return "stabilization"


func advance(dt: float) -> void:
	set_age(age + dt, dt)


func set_age(t: float, dt: float = 0.0) -> void:
	var prev := age
	age = t
	if VolumeFX.current and absf(t - prev) > 1e-6 and (dt <= 0.0 or dt > 0.5 or absf(t - prev - dt) > 0.05):
		# scrubbed / jumped (shot rig, menu restart): the temporal history no longer matches
		VolumeFX.current.request_reset()
	_update_lights(t)
	_update_globals(t)
	_update_volume(t)
	_update_eye(t)
	_update_occlusion(t)
	for l in layers:
		l.update(t)
	var s := current_stage(t)
	if s != stage:
		stage = s
		stage_changed.emit(s)
	# observer events
	if not seismic_done and t >= t_seismic_obs:
		seismic_done = true
		if cam is PlayerCamera:
			(cam as PlayerCamera).tremor = clampf(0.15 + log(1.0 + p_obs) * 0.25, 0.0, 1.2)
	if not shock_done and t >= t_shock_obs:
		shock_done = true
		shock_arrived.emit(p_obs)
		if bunker:
			bunker.apply_shock(p_obs)
		if cam is PlayerCamera:
			(cam as PlayerCamera).shake = clampf(0.1 + p_obs * 0.35, 0.0, 3.0)
	if prev > t:
		# scrubbed backwards
		shock_done = t >= t_shock_obs
		seismic_done = t >= t_seismic_obs


func _update_volume(t: float) -> void:
	var fs := prof.fireball_state(t)
	var hs := prof.head_state(t)
	var ss := prof.stem_state(t)
	var shock_r := prof.shock_ground_radius(t, arrival_tbl)
	var ks := prof.skirt_state(t, shock_r)
	vol.set_v4("origin", Vector4(gz.x, gz.y, gz.z, t))
	var fr: float = fs["radius"]
	if float(fs["opacity"]) <= 0.001:
		fr = 0.0
	vol.set_v4("fb", Vector4(0.0, fs["center_y"], 0.0, fr))
	vol.set_v4("fb_look", Vector4(fs["temp"], fs["emis"], float(prof.a("fireball_noise", 0.14)), fs["opacity"]))
	vol.set_v4("fb_shape", Vector4(fs["squash"], fs["mottle"], float(prof.a("fireball_noise_scale", 10.0)), fs["skin"]))
	vol.set_x("fb_misc", 0, prof.fireball_cut_y(t))
	# HE / FAE flame: unburnt aerosol (thermobaric ignition front) and the churn phase of its flow
	# noise; nuclear ball: thermal-minimum weight of the display knee and the surface roughness
	vol.set_x("fb_misc", 2, prof.fireball_tmin_weight(t) if prof.nuclear else float(fs.get("aerosol", 0.0)))
	vol.set_x("fb_misc", 3, prof.fireball_roughness(t) if prof.nuclear else prof.flame_phase(t))
	var tint: Array = prof.a("fireball_tint", [1.0, 1.0, 1.0, 0.0])
	if float(tint[3]) > 0.0:
		var tw := float(tint[3]) * clampf(1.0 - t / float(prof.a("tint_time", 5.0)), 0.0, 1.0)
		vol.set_v4("fb_tint", Vector4(tint[0], tint[1], tint[2], tw))
	var hr: float = hs["radius"] if float(hs["density"]) > 0.001 else 0.0
	var hh: float = hs["half"]
	vol.set_v4("head", Vector4(0.0, hs["center_y"], 0.0, hr))
	vol.set_x("ground_col", 3, _bounce_albedo(float(hs["radius"])) / _gnd_lum)
	vol.set_v4("head_shape", Vector4(hh, hs["torus"], hs["density"], hs["roll"]))
	vol.set_x("head_col_a", 3, hs["col_mix"])
	var core_r := lerpf(0.6, float(prof.a("core_radius", 0.28)), clampf(t / maxf(prof.t_stab * 0.06, 1.0), 0.0, 1.0))
	vol.set_v4("head_heat", Vector4(hs["heat_temp"], hs["heat_glow"], core_r, float(prof.a("head_noise_scale", 0.55))))
	_update_vortex(t, hr, hh)
	var sr: float = ss["radius"] if float(ss["density"]) > 0.001 and float(ss["top"]) > 1.0 else 0.0
	vol.set_v4("stem", Vector4(ss["bottom"], ss["top"], sr, ss["density"]))
	vol.set_v4("stem_shape", Vector4(ss["flare"], ss["waist"], ss["hollow"], ss["rise"]))
	# Flow, radiance and rolling shoulders belong to the take. Keep the
	# spatial envelope and the light volume on precisely the same tracks.
	var column := prof.is_column_kind()
	var phase := log(1.0 + 14.0 * maxf(0.0, t) / maxf(prof.t_stab, 1.0))
	var gathering := smoothstep(0.0, 0.8, phase)
	var sculpt := prof.art_at("rim_sculpt", t, 0.0 if column else 0.95)
	var br := prof.art_at("stem_bolus", t, 0.15 if column else 0.62)
	var underside := prof.art_at("rim_overhang", t, 0.65)
	var swell := prof.art_at("stem_bulge", t, 0.0)
	vol.set_v4("roil", Vector4(sculpt, underside, br * gathering, swell))
	var glow := prof.art_at("bank_glow", t, 0.0)
	var stem_noise := prof.art_at("stem_noise_amp", t, 0.63 if column else 0.88)
	vol.set_v4("plume", Vector4(phase, glow, stem_noise, float(prof.a("shoulder_level", 0.52))))
	vol.set_x("head_detail", 0, prof.art_at("head_noise_amp", t, 0.30))
	if not column:
		vol.set_x("stem_misc", 3, prof.art_at("stem_wobble", t, 0.35 if prof.nuclear else 0.0))
	var cone_eff := 0.0
	if ss.has("front"):
		vol.set_v4("stem_wake", Vector4(ss["front"], ss["wake_bottom"], ss["wake"], ss["dust_ramp"]))
	elif not prof.is_column_kind():
		# no stem yet (it starts later): no dust front, no wake. Never the column flag, which
		# switched the head into column-burst mode until the front appeared (review r1: a colour /
		# shape pop on MOAB at 7.65 s, Ivy Mike, B83, Bravo)
		vol.set_v4("stem_wake", Vector4(-1.0e4, 0.0, 0.0, 0.0))
	else:
		# column kinds: x = 1e9 flag, y = jet amount (number / length of the discrete jets), z = jet
		# presence (time fade x crown weight), w = crown weight (1 crown .. 0 dispersing trail)
		var jfade := 1.0
		if prof.art.has("jet_fade_s"):
			var jf: Array = prof.art["jet_fade_s"]
			jfade = 1.0 - smoothstep(float(jf[0]), float(jf[1]), t)
		var cw := float(ss.get("crown", 1.0))
		vol.set_v4("stem_wake", Vector4(1.0e9, float(prof.a("jet_amount", 1.0)), jfade * cw, cw))
		if prof.is_column_kind():
			cone_eff = float(prof.a("col_cone", 0.0)) * cw
			vol.set_x("stem_misc", 0, cone_eff)
			vol.set_x("stem_misc", 1, float(ss.get("top_flare", 0.0)))
			vol.set_x("stem_misc", 3, float(prof.a("stem_wobble", 0.0)) + 0.3 * (1.0 - cw))
	var dm := prof.dome_state(t)
	vol.set_v4("dome_u", Vector4(dm.x, dm.y, clampf((t - float(prof.a("dome_time", 1.0)) * 0.6) / maxf(float(prof.a("dome_time", 1.0)), 0.1), 0.0, 1.0), 0.0))
	var kr: float = ks["radius"] if float(ks["density"]) > 0.001 else 0.0
	vol.set_v4("skirt", Vector4(kr, ks["height"], ks["density"], ks["inner"]))
	var rings := prof.rings_state(t)
	vol.set_rings(rings)
	var ice0 := prof.ice_state(t, 0)
	var ice1 := prof.ice_state(t, 1)
	vol.set_v4("ice", ice0)
	vol.set_v4("ice2", ice1)
	_update_fronts(t)
	_update_vol_env()
	# heat haze: strong while the ball is hot (> ~1500 K), fading with the glowing head
	var haze := 0.0
	if fr > 0.0:
		haze = smoothstep(1200.0, 3500.0, float(fs["temp"])) * float(fs["opacity"])
	haze = maxf(haze, smoothstep(900.0, 2000.0, float(hs["heat_temp"])) * 0.5 if float(hs["heat_glow"]) > 0.0 and hr > 0.0 else 0.0)
	haze *= float(prof.a("heat_haze", 1.0 if prof.nuclear else 0.35))
	var hz_r := maxf(fr, hr) * 2.2
	var screen_trim := 1.0 - Game.comfort.core_gain()
	vol.set_v4("haze", Vector4(haze, hz_r, maxf(float(fs["center_y"]), float(hs["center_y"])) if hr > 0.0 else float(fs["center_y"]), screen_trim))

	# ---- bounds (local, relative to ground zero). Cloud structures -> light box too.
	var mn := Vector3(1e9, 1e9, 1e9)
	var mx := Vector3(-1e9, -1e9, -1e9)
	if fr > 0.0:
		var e := fr * (1.0 + float(prof.a("fireball_noise", 0.14)) * 2.0) + 2.0
		mn = mn.min(Vector3(-e, float(fs["center_y"]) - e, -e))
		mx = mx.max(Vector3(e, float(fs["center_y"]) + e, e))
	if hr > 0.0:
		# lobes reach ~1.1 R and the noise displacement ~amp beyond: the box must not cut them
		var amp := prof.art_at("head_noise_amp", t, 0.30) * minf(hr, hh * 1.8) * 1.2 + hh * 0.3
		var exh := hr * 1.15 + amp
		mn = mn.min(Vector3(-exh, float(hs["center_y"]) - hh * 1.1 - amp, -exh))
		mx = mx.max(Vector3(exh, float(hs["center_y"]) + hh * 1.1 + amp, exh))
	if sr > 0.0:
		var se: float = sr * maxf(float(ss["flare"]), 1.0 + cone_eff) * 1.6
		if not column:
			se = maxf(se, sr * (2.1 + swell + br))
		var tf := 1.0 + maxf(float(prof.a("stem_top_flare", 0.0)), float(ss.get("top_flare", 0.0)))
		var stop: float = float(ss["top"]) * (1.4 if cone_eff > 0.0 else 1.0) + sr
		if cone_eff > 0.0:
			# discrete crown jets (vol_fields crown_jet_dist): lateral reach of the widest jet
			var phimax := minf(atan((1.0 + cone_eff) * sr / maxf(float(ss["top"]) + 5.0, 1.0)) * 1.25, 1.05)
			se = maxf(se, float(ss["top"]) * 1.4 * tan(phimax) + sr * 2.4)
		mn = mn.min(Vector3(-se * tf, ss["bottom"], -se * tf))
		mx = mx.max(Vector3(se * tf, stop, se * tf))
	if kr > 0.0:
		var kh: float = ks["height"]
		# envelope of skirt_density / sdf_skirt (ragged toe inside 1.23 R, billowed top to 2.42 h)
		mn = mn.min(Vector3(-kr * 1.25, -kh * 0.3, -kr * 1.25))
		mx = mx.max(Vector3(kr * 1.25, kh * 2.45, kr * 1.25))
	for rg in rings:
		if rg.w > 0.0:
			var e2: float = rg.y + rg.z * 3.0 + 500.0
			mn = mn.min(Vector3(-e2, rg.x - rg.z * 2.0 - 500.0, -e2))
			mx = mx.max(Vector3(e2, rg.x + rg.z * 2.0 + 500.0, e2))
	for sh in [ice0, ice1]:
		if sh.w > 0.0:
			var e3: float = sh.y * 1.1
			mn = mn.min(Vector3(-e3, sh.x - sh.z * 0.3, -e3))
			mx = mx.max(Vector3(e3, sh.x + sh.z * 1.2, e3))
	if dm.y > 0.05:
		mn = mn.min(Vector3(-dm.x * 1.7, -1.0, -dm.x * 1.7))
		mx = mx.max(Vector3(dm.x * 1.7, dm.y * 1.3 + 1.0, dm.x * 1.7))
	var wil := vol.get_v4("wilson")
	if wil.w > 0.0:
		var wm := vol.get_v4("wilson_misc")
		# envelope of wilson_density (wilson_scale in vol_fields.glh, soft ragged rim, bell flare)
		var wrx := wil.x * 1.17
		var wry := wil.x * lerpf(1.0, wil.y, 0.35) * 1.14
		mn = mn.min(Vector3(-wrx, maxf(wm.w - wry, -2.0), -wrx))
		mx = mx.max(Vector3(wrx, wm.w + wry, wrx))
	if mn.x < mx.x:
		var drift := wind_v * t * 2.1
		mn = mn.min(mn + Vector3(drift.x, 0.0, drift.z))
		mx = mx.max(mx + Vector3(drift.x, 0.0, drift.z))
	var lmn := mn
	var lmx := mx
	var du := vol.get_v4("dust")
	if du.z > 0.0:
		var dmisc := vol.get_v4("dust_misc")
		var de: float = du.x + dmisc.z * 1.15 + maxf(du.y, dmisc.y * 0.4) + 4.0
		# envelope of dust_density (dust_top_max and sdf_dust in vol_fields.glh)
		var top: float = maxf(du.y * (2.2 + 0.7 * du.w) * 1.66 + 1.0, dmisc.y * 2.25) + 2.0
		mn = mn.min(Vector3(-de, -2.0, -de))
		mx = mx.max(Vector3(de, top, de))
	vol_visible = mn.x < mx.x
	if vol_visible:
		vol.set_v4("box_min", Vector4(mn.x, mn.y, mn.z, vol.get_v4("box_min").w))
		vol.set_v4("box_max", Vector4(mx.x, mx.y, mx.z, base_steps * 1.6))
		var lvalid := lmn.x < lmx.x
		if lvalid:
			# light box: a little margin so the coarse field is not clipped at the voxel centres
			var pad := (lmx - lmn) * 0.04 + Vector3.ONE * 2.0
			lmn -= pad
			lmx += pad
			var ext := lmx - lmn
			vol.set_v4("lbox_min", Vector4(lmn.x, lmn.y, lmn.z, 1.0))
			vol.set_v4("lbox_max", Vector4(lmx.x, lmx.y, lmx.z, maxf(maxf(ext.x, ext.y), ext.z) / 64.0))
		else:
			vol.set_x("lbox_min", 3, 0.0)
	if VolumeFX.current:
		VolumeFX.current.set_params(vol.data, vol_visible)


## Vortex-ring roll of the cap (Rankine core): angular speed from the rise of the cap, so it turns
## fast while the cloud climbs and keeps a slow residual circulation once it stabilises.
## Core angular rate of the cap's vortex ring at age t (rad/s): Kelvin's thin ring
## w0 = 2 R U / (a_c^2 (ln(8R/a_c) - 1/4)) once the head is a torus, Hill's spherical vortex
## 3U / (sqrt(2) r) while it is still a ball (R2 section 3.1); x vortex_spin/0.8 (art); a small
## residual turn that fades out by the stabilisation time.
func _omega_core(t: float) -> float:
	var hs := prof.head_state(t)
	var hr: float = hs["radius"]
	var hh: float = hs["half"]
	if hr <= 0.0:
		return 0.0
	var dtt := maxf(t * 0.02, 0.25)
	var y0: float = prof.head_state(maxf(t - dtt, 0.0))["center_y"]
	var y1: float = prof.head_state(t + dtt)["center_y"]
	var u := maxf((y1 - y0) / (2.0 * dtt), 0.0)
	var big_r := maxf(hr * float(prof.a("vortex_ring", 0.62)), 1.0)
	var a_c := maxf(hh * float(prof.a("vortex_core", 0.5)), 1.0)
	var kelvin := 2.0 * big_r * u / (a_c * a_c * maxf(log(8.0 * big_r / a_c) - 0.25, 0.3))
	var hill := 3.0 * u / (sqrt(2.0) * maxf(hr, 1.0))
	var w := lerpf(hill, kelvin, clampf(float(hs["torus"]), 0.0, 1.0))
	var floor_w := 4.5 / a_c * (1.0 - smoothstep(0.3, 1.0, t / maxf(prof.t_stab, 1.0)))
	return maxf(w, floor_w) * float(prof.a("vortex_spin", 0.8)) / 0.8


## Accumulated core angle Phi(t) = integral of w0 from the formation time (monotonic: the roll can
## never run backwards; R2 section 3.2). Tabulated lazily in steps of PHI_DT, so it is a pure
## function of the age (shot rig, Movie Maker and replays agree) and costs ~nothing per frame.
const PHI_DT := 0.05
var _phi := PackedFloat32Array()
var _phi_w_last := 0.0


func _phi_at(t: float) -> float:
	var t_form := float(prof.a("vortex_form", prof.t_fb_max * 2.0))
	var x := maxf(t - t_form, 0.0) / PHI_DT
	var need := int(ceil(x)) + 2
	if _phi.is_empty():
		_phi.append(0.0)
		_phi_w_last = _omega_core(t_form)
	while _phi.size() < need:
		var i := _phi.size()
		var w1 := _omega_core(t_form + i * PHI_DT)
		_phi.append(_phi[i - 1] + 0.5 * (_phi_w_last + w1) * PHI_DT)
		_phi_w_last = w1
	var i0 := int(x)
	return lerpf(_phi[i0], _phi[i0 + 1], x - float(i0))


func _update_vortex(t: float, hr: float, hh: float) -> void:
	if hr <= 0.0 or prof.is_column_kind():
		vol.set_x("vortex", 2, 0.0)
		return
	# z = accumulated core angle Phi (rad), w = phase length Phi_P (rad)
	vol.set_x("vortex", 2, _phi_at(t))
	vol.set_x("vortex", 3, float(prof.a("vortex_phase", 1.3)))


## Sun, sky, haze and exposure for the compute passes (the spatial shaders read these as globals).
func _update_vol_env() -> void:
	if env_ctl == null:
		return
	var g: Dictionary = env_ctl.globals
	var sd: Vector3 = g.get("g_sun_dir", Vector3.UP)
	sd = sd.normalized()
	vol.set_v4("sun_dir", Vector4(sd.x, sd.y, sd.z, float(g.get("g_night", 0.0))))
	var sl: Vector4 = g.get("g_sun_light", Vector4(1, 1, 1, 1))
	vol.set_v4("sun_light", Vector4(sl.x, sl.y, sl.z, env_ctl.current_exposure()))
	var am: Vector4 = g.get("g_ambient", Vector4(0.3, 0.4, 0.6, 1.0))
	vol.set_v4("ambient", Vector4(am.x * am.w, am.y * am.w, am.z * am.w, Game.humidity))
	vol.set_v4("fog", g.get("g_fog", Vector4(3e-5, 2000.0, 5e-6, 0.0)))
	vol.set_v4("fog_color", g.get("g_fog_color", Vector4(0.6, 0.7, 0.8, 1.0)))
	vol.set_v4("fog_sun", g.get("g_fog_sun", Vector4.ZERO))
	vol.set_v4("weather", env_ctl.weather)
	vol.set_v4("flash_irr", g.get("g_fb_irr", Vector4.ZERO))
	vol.set_v4("flash_dir", g.get("g_fb_light", Vector4.ZERO))
	var fbw: Vector4 = g.get("g_fireball", Vector4.ZERO)
	vol.set_v4("fireball_local", Vector4(fbw.x - gz.x, fbw.y - gz.y, fbw.z - gz.z, fbw.w))
	vol.set_v4("fireball_color", g.get("g_fireball_color", Vector4.ZERO))


func fireball_world() -> Vector3:
	var fs := prof.fireball_state(maxf(age, 0.0))
	return gz + Vector3(0, fs["center_y"], 0)


# ---------------------------------------------------------------- sun / sky occlusion (v2)

## Optical depth of the cloud head + stem along the ray from `o` in direction `d` (local coords).
func _cloud_tau(o: Vector3, d: Vector3, t: float) -> float:
	var tau := 0.0
	var hs := prof.head_state(t)
	var hr: float = hs["radius"]
	var hh: float = hs["half"]
	var dens: float = hs["density"]
	if hr > 0.0 and dens > 0.001:
		var hc: float = hs["center_y"]
		var drift := wind_v * t * clampf(hc / maxf(prof.cloud_top * 0.5, 50.0), 0.0, 1.5)
		var c := Vector3(drift.x, hc, drift.z)
		# ray / ellipsoid chord in the scaled space
		var sc := Vector3(1.0 / hr, 1.0 / hh, 1.0 / hr)
		var oo := (o - c) * sc
		var dd := d * sc
		var a := dd.dot(dd)
		var b := oo.dot(dd)
		var cc := oo.dot(oo) - 1.0
		var disc := b * b - a * cc
		if disc > 0.0:
			var sq := sqrt(disc)
			var t0 := maxf((-b - sq) / a, 0.0)
			var t1 := (-b + sq) / a
			if t1 > t0:
				# extinction ~22 per min(R, 2H) at density 1 (vol_fields k_head); the cauliflower
				# lobes leave holes: about half of the chord is effectively cloud
				tau += (t1 - t0) * 22.0 / minf(hr, 2.0 * hh) * dens * 0.5
	return tau


func _update_occlusion(t: float) -> void:
	if env_ctl == null:
		return
	if t <= 0.0 or prof.kind == ExplosionProfile.Kind.NUCLEAR_UNDERWATER:
		env_ctl.sun_occlusion = 1.0
		env_ctl.sky_occlusion = 1.0
		return
	var o := (cam.global_position if cam else observer) - gz
	var sd: Vector3 = env_ctl.globals.get("g_sun_dir", Vector3.UP)
	var tau := _cloud_tau(o, sd.normalized(), t)
	env_ctl.sun_occlusion = clampf(exp(-tau), 0.04, 1.0)
	# sky: fraction of the upper hemisphere covered by the cap (solid angle of a disc seen from o)
	var hs := prof.head_state(t)
	var hr: float = hs["radius"]
	var cov := 0.0
	if hr > 0.0 and float(hs["density"]) > 0.05:
		var rel := Vector3(0.0, float(hs["center_y"]) - float(hs["half"]), 0.0) - o
		var dist := rel.length()
		var half_ang := atan(hr / maxf(dist, 1.0))
		cov = (1.0 - cos(half_ang)) * clampf(float(hs["density"]), 0.0, 1.0)
	env_ctl.sky_occlusion = clampf(1.0 - cov * 0.7, 0.35, 1.0)


# ---------------------------------------------------------------- eye / camera (v2, EyeFX)
var _ai_captured := false
var _ai_dir_cam := Vector3.ZERO
var _ai_ang := 0.0
var _ai_strength := -1.0


## Strength 0..1 of the retinal after-image: log of the peak flash luminance over the ambient scene.
func _after_image_strength() -> float:
	if _ai_strength >= 0.0:
		return _ai_strength
	var amb := Game.ambient_level()
	var peak := 0.0
	if prof.nuclear and not prof.is_column_kind():
		for i in 48:
			var ti := prof.t2 * (0.2 + 0.1 * i)
			peak = maxf(peak, BlastPhysics.flash_illuminance(prof.w_kt, ti, obs_dist, Game.humidity) / amb)
		_ai_strength = clampf(log(1.0 + peak) / log(10.0) / 3.5, 0.0, 1.0)
	else:
		_ai_strength = 0.0
	return _ai_strength


func _update_eye(t: float) -> void:
	var efx := EyeFX.current
	if efx == null:
		return
	if t <= 0.0:
		efx.clear()
		_ai_captured = false
		return
	var fs := prof.fireball_state(t)
	var fr: float = fs["radius"]
	var fpos := gz + Vector3(0, float(fs["center_y"]), 0)
	var expo := env_ctl.current_exposure() if env_ctl else 1.0
	# physical luminance of the ball, exposed: its radiance E d^2 / (pi r^2) relative to a white
	# Lambertian surface under the same irradiance, in the units the lit scene is rendered in
	# (irradiance x SUN_ENERGY x exposure). NOT the volume's display-compressed emission: the glare is
	# the light the eye receives. Includes the photosensitivity governor (fb_irr_cam).
	var cpos := cam.global_position if cam else observer
	var dc := maxf(fpos.distance_to(cpos), 1.0)
	var lum := fb_irr_cam * pow(dc / maxf(fr, 1.0), 2.0) * SUN_ENERGY * expo
	# perceptual knee: the true veil of a nuclear ball (L ~ 1e5 x the scene) would white out the whole
	# binocular view; above GLARE_KNEE the veil grows no more, so the ball and the lit range stay
	# readable while the 1/theta^2 shape is kept
	# (HE flames are not blinding, D028: a lower knee)
	var knee := GLARE_KNEE if prof.nuclear else GLARE_KNEE * 0.3
	# The veil's pattern scales with the ball's size on screen (it is a function of theta / ball radius),
	# so a ball that fills the binoculars spreads the same veil over the whole frame (c2 review: Ivy Mike,
	# Bravo, King and Tsar washed out to a featureless frame for 1.5-25 s). The knee drops with the
	# ball's angular radius in units of the vertical half field of view beyond GLARE_S_REF: the veil
	# stays a halo around the ball (beyond 1.5 radii <= ~0.3 display units in the zoomed views).
	var s_scr := 0.0
	if cam:
		var hf := deg_to_rad(clampf(cam.fov, 1.0, 170.0) * 0.5)
		var vs := cam.get_viewport().get_visible_rect().size if cam.is_inside_tree() else Vector2(16.0, 9.0)
		var tvf := tan(hf) * vs.y / maxf(vs.x, 1.0)
		s_scr = fr / maxf(sqrt(maxf(dc * dc - fr * fr, 1.0)), 1.0) / maxf(tvf, 1e-4)
	knee *= clampf(GLARE_S_REF / maxf(s_scr, 1e-6), 0.02, 1.0)
	var lum_g := lum / (1.0 + lum / knee)
	if Args.has("fxdbg"):
		print("FXDBG t=", t, " e_cam=", fb_irr_cam, " e_obs=", fb_irr_obs, " gain=", flash_gain, " expo=", expo, " r=", fr, " d=", dc, " s_scr=", s_scr, " knee=", knee, " lum=", lum, " lum_g=", lum_g, " T=", fs["temp"])
	# x gain, y source luminance, w corona streaks
	var glare := Vector4(float(prof.a("glare_gain", 1.0)), lum_g, 0.0, float(prof.a("glare_streaks", 0.25)))
	if fr <= 0.0 or float(fs["opacity"]) <= 0.01:
		glare = Vector4.ZERO
	if prof.kind == ExplosionProfile.Kind.NUCLEAR_UNDERWATER and fb_irr_cam > 0.0:
		# Baker: no ball, only the water surface over the burst lit from below for a few ms (a patch
		# about the burst depth across). A faint glow: a low knee, no corona; the buffer does not show
		# the patch, so the shader takes it as visible (z = 1)
		fpos = gz
		fr = 30.0
		lum = fb_irr_cam * pow(maxf(fpos.distance_to(cpos), 1.0) / fr, 2.0) * SUN_ENERGY * expo
		glare = Vector4(1.0, lum / (1.0 + lum / 20.0), 1.0, 0.0)
	# after-image: captured (retina-anchored, camera space) once the flash has peaked; the retinal
	# image has the ball's angular size at that moment (magnified in the binoculars like the ball)
	var a0 := _after_image_strength()
	var t_f := prof.t2 * 3.0
	var pos := 0.0
	var neg := 0.0
	var ca := 0.0
	if a0 > 0.0 and cam:
		if t < t_f:
			_ai_captured = false
		elif not _ai_captured:
			_ai_captured = true
			var fs_f := prof.fireball_state(t_f)
			var burst := gz + Vector3(0, float(fs_f["center_y"]), 0)
			var dv := burst - cam.global_position
			var dw := dv.normalized()
			var fwd := -cam.global_transform.basis.z
			_ai_ang = atan(float(fs_f["radius"]) / maxf(dv.length(), 1.0)) * 1.15
			# only an image the eye actually received (inside the field of view)
			if acos(clampf(fwd.dot(dw), -1.0, 1.0)) < deg_to_rad(cam.fov * 0.6):
				_ai_dir_cam = cam.global_transform.basis.inverse() * dw
			else:
				_ai_dir_cam = Vector3.ZERO
		if _ai_captured and _ai_dir_cam != Vector3.ZERO:
			# subtle: a short faint warm positive image, then a soft darker negative one
			var x := t - t_f
			pos = a0 * 0.12 * exp(-x / 0.5)
			neg = a0 * 0.45 * (1.0 - exp(-x / 0.6)) * exp(-x / 8.0)
		ca = a0 * 3.5 * exp(-t / 0.3) if t < 1.5 else 0.0
	var ai_world := Vector4.ZERO
	if _ai_captured and _ai_dir_cam != Vector3.ZERO and cam:
		var dwn := cam.global_transform.basis * _ai_dir_cam
		var pnt := cam.global_position + dwn * 1000.0
		ai_world = Vector4(pnt.x, pnt.y, pnt.z, _ai_ang)
	# w: soft knee of the glare (exposed units), far above display white: no plateau, no edge
	var headroom := Game.comfort.glare_gain()
	glare.x *= headroom
	efx.set_state(Vector4(fpos.x, fpos.y, fpos.z, fr), glare, ai_world,
		Vector4(pos * headroom, neg * headroom, ca * headroom, 200.0))


# ---------------------------------------------------------------- fireball light (v2.2)
## The fireball is the dominant light (task 5.1). Irradiance is counted in "noon suns" (1 = the noon
## sun, whose DirectionalLight carries SUN_ENERGY). A DirectionalLight from the fireball through the
## camera carries the irradiance at the camera with shadows (the long moving shadows of the near
## field, penumbra of the ball's angular size); the terrain and range-object shaders rescale it per
## fragment to the true direction and inverse-square falloff (g_fb_light / g_fb_irr, see
## atmos.gdshaderinc), so the ground around ground zero gets its full light too. Power from the
## thermal pulse P(t), colour and visible efficacy from the ball's temperature T(t). The bunker room
## gets its own directional flash and a bounce fill (Bunker.set_flash).
const OUTDOOR_LAYERS := 1 | (1 << 19)
const SUN_ENERGY := 3.2
## knee of the glare source luminance (exposed units), see _update_eye
const GLARE_KNEE := 300.0
## ball radius on screen (fraction of the vertical half field of view) up to which the knee holds
const GLARE_S_REF := 0.04
## radiance of the sun's disc in "suns per steradian" (1 / its solid angle of 6.8e-5 sr)
const SUN_RADIANCE := 14700.0
## photopic luminous efficacy of black-body radiation relative to 5800 K (integrated numerically)
const _ETA_T := [1000.0, 1500.0, 2000.0, 2500.0, 2900.0, 3300.0, 4000.0, 5000.0, 5800.0, 7000.0, 8000.0, 10000.0, 20000.0]
const _ETA_V := [1.0e-6, 0.0008, 0.0162, 0.082, 0.184, 0.32, 0.582, 0.876, 1.0, 1.036, 0.986, 0.81, 0.259]
var fire_key: DirectionalLight3D
var fb_irr_cam := 0.0       # fireball irradiance at the camera (suns, after the flash governor)
var fb_irr_obs := 0.0       # the same at the bunker eye


static func bb_efficacy(temp: float) -> float:
	if temp <= _ETA_T[0]:
		return _ETA_V[0]
	for i in range(1, _ETA_T.size()):
		if temp <= _ETA_T[i]:
			var f := (temp - float(_ETA_T[i - 1])) / (float(_ETA_T[i]) - float(_ETA_T[i - 1]))
			return exp(lerpf(log(float(_ETA_V[i - 1])), log(float(_ETA_V[i])), f))
	return _ETA_V[_ETA_V.size() - 1]


## Visible irradiance of the fireball (noon suns) at slant distance d (m), age t. Nuclear: the thermal
## pulse P(t) (G&D eq. 7.85) through the haze times the visible efficacy at the ball's temperature (the
## dissolved ball goes on glowing in the head). HE flames, vents: a Lambertian ball of radius R and
## radiance eps * L_sun * (T / 5800)^4 * eta(T), eps = 0.5 (soot-laden flames are grey bodies).
## Baker (underwater): only a faint glow through the water for < 20 ms.
func fireball_irradiance(t: float, d: float) -> float:
	if t <= 0.0:
		return 0.0
	var fs := prof.fireball_state(t)
	var r := maxf(float(fs["radius"]), 1.0)
	d = maxf(d, r)
	if prof.kind == ExplosionProfile.Kind.NUCLEAR_UNDERWATER:
		return 0.002 * exp(-t / 0.006) * pow(8000.0 / d, 2.0) * BlastPhysics.transmittance(d, Game.humidity)
	if prof.nuclear and not prof.is_column_kind():
		var op := float(fs["opacity"])
		var eta := op * bb_efficacy(float(fs["temp"]))
		var hs := prof.head_state(t)
		if float(hs["heat_glow"]) > 0.0:
			eta += (1.0 - op) * bb_efficacy(float(hs["heat_temp"]))
		return BlastPhysics.flash_illuminance(prof.w_kt, t, d, Game.humidity) * eta
	var temp := float(fs["temp"])
	if float(fs["radius"]) <= 0.0 or temp <= 0.0:
		return 0.0
	var x := temp / 5800.0
	# (emis / emission_scale: profile brightness and the thermobaric ignition flash)
	var bright := float(fs["emis"]) / maxf(prof.emission_scale, 1e-3)
	var rad := 0.5 * SUN_RADIANCE * x * x * x * x * bb_efficacy(temp) * float(fs["opacity"]) * bright
	if not prof.nuclear:
		rad *= _flame_visibility(t, fs)
	return rad * PI * r * r / (d * d) * BlastPhysics.transmittance(d, Game.humidity)


## HE flame: the part of its light that gets out. The soot skin the volume shader draws over the
## ball (85 % darker on ~half of the surface once complete) and, late in the burn, the smoke head
## that forms around it: light leaves sideways (toward the range) through the head's shell from the
## ball surface outward (extinction as _cloud_tau).
func _flame_visibility(t: float, fs: Dictionary) -> float:
	var v := 1.0 - 0.4 * clampf(float(fs["skin"]), 0.0, 1.0)
	var hs := prof.head_state(t)
	var hr: float = hs["radius"]
	var hh: float = hs["half"]
	var dens: float = hs["density"]
	if hr > 0.0 and dens > 0.001:
		var dy := (float(fs["center_y"]) - float(hs["center_y"])) / maxf(hh, 1.0)
		if absf(dy) < 1.0:
			var path := maxf(hr * sqrt(1.0 - dy * dy) - float(fs["radius"]), 0.0)
			v *= exp(-path * 22.0 / minf(hr, 2.0 * hh) * dens * 0.5)
	return v


## Display knee of the fireball light: exposed irradiance x (irradiance x SUN_ENERGY x exposure) ->
## the factor that maps it to the displayed value (atmos.gdshaderinc atm_fb_knee, the same curve):
## linear below ~1, a Reinhard shoulder at FB_KNEE and a slow logarithmic tail above, so lit
## surfaces stay below display white and keep their shading and falloff.
const FB_KNEE := 2.5
const FB_TAIL := 0.35


static func fb_knee(x: float) -> float:
	if x < 1e-4:
		return 1.0
	var y := x / (1.0 + x / FB_KNEE) + FB_TAIL * log(1.0 + x / FB_KNEE)
	return y / (x * (1.0 + FB_TAIL / FB_KNEE))


## Near-field fireball shadows (v2.3, task 5.1 "long moving shadows"): the FireKey's shadow map is
## cast along the camera ray and reaches only 6 km from the camera, so the range around ground zero
## (2-150 km away in the binocular views) got none. The v1 OmniLight3D "FireLight" now sits at the ball
## with no energy of its own and carries a dual-paraboloid shadow map over NEAR_SHADOW_K x the largest
## fireball radius (clamped to NEAR_SHADOW_R); terrain.gdshader turns it into the fireball light with
## the per-pixel inverse-square irradiance (radial shadows of trees, houses, towers on the ground) and
## hands over to the key's shadow between 60 and 85 % of that range (g_fb_shadow).
const NEAR_SHADOW_K := 15.0
const NEAR_SHADOW_R := Vector2(1200.0, 20000.0)
var fb_shadow_range := 0.0


func _ensure_fire_key() -> void:
	if fire_key != null:
		return
	fire_key = DirectionalLight3D.new()
	fire_key.name = "FireKey"
	fire_key.light_cull_mask = OUTDOOR_LAYERS             # the range; the bunker room has its own flash light
	fire_key.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	fire_key.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	fire_key.directional_shadow_max_distance = 6000.0
	fire_key.directional_shadow_split_1 = 0.02
	fire_key.directional_shadow_split_2 = 0.07
	fire_key.directional_shadow_split_3 = 0.25
	fire_key.shadow_blur = 1.0
	fire_key.shadow_normal_bias = 2.5
	fire_key.shadow_caster_mask = OUTDOOR_LAYERS           # the bunker shell around the camera casts nothing
	# shadows stay on (toggling them re-lays out the directional shadow atlas); soft penumbra as
	# the sun's (the same shader variant)
	fire_key.shadow_enabled = true
	fire_key.light_angular_distance = 0.53
	fire_key.light_energy = 0.0
	fire_key.visible = false
	add_child(fire_key)
	fb_shadow_range = clampf(NEAR_SHADOW_K * prof.r_fb_max, NEAR_SHADOW_R.x, NEAR_SHADOW_R.y)
	if fire_light:
		# energy ~0 (LIGHT_COLOR = energy x PI x exposure < 1e-4 marks it for terrain.gdshader; standard
		# materials get nothing visible), no falloff of its own (omni_attenuation 0: the shader divides
		# the range window out)
		fire_light.light_energy = 1e-6
		fire_light.light_specular = 0.0
		fire_light.light_color = Color.WHITE
		fire_light.omni_attenuation = 0.0
		fire_light.omni_range = fb_shadow_range
		fire_light.omni_shadow_mode = OmniLight3D.SHADOW_DUAL_PARABOLOID
		fire_light.shadow_enabled = true
		fire_light.shadow_bias = 0.03
		fire_light.shadow_normal_bias = 0.0
		fire_light.shadow_blur = 1.5
		fire_light.light_cull_mask = OUTDOOR_LAYERS
		fire_light.shadow_caster_mask = OUTDOOR_LAYERS
		fire_light.visible = false


func _update_lights(t: float) -> void:
	var fs := prof.fireball_state(maxf(t, 0.0))
	var fpos := gz + Vector3(0, float(fs["center_y"]), 0)
	var col := _fire_color(maxf(float(fs["temp"]), 1500.0))
	var amb := Game.ambient_level()
	var d_obs := maxf(fpos.distance_to(observer), 1.0)
	var e_obs := fireball_irradiance(t, d_obs)
	# photosensitivity governor on the screen-wide flash level (scene illuminance / ambient, D053)
	flash_gain = governor.gain(e_obs / maxf(amb, 1e-6), display_dt) if e_obs > 0.0 else 1.0
	var cpos := cam.global_position if cam else observer
	var to_cam := cpos - fpos
	var d_cam := maxf(to_cam.length(), 1.0)
	var raw_cam := fireball_irradiance(t, d_cam)
	flash_gain *= Game.comfort.light_gain(maxf(e_obs, raw_cam), amb)
	e_obs *= flash_gain
	fb_irr_obs = e_obs
	var e_cam := raw_cam * flash_gain
	fb_irr_cam = e_cam
	_ensure_fire_key()
	var on := e_cam > 1e-4 * amb
	# warm-up (no light yet: the detonation frame, main._warm_up_shaders' dummy explosion): both lights
	# visible with their shadows and no energy, so the shader variants and shadow passes they need are
	# built before the flash (c2 review: an 18 ms frame at the first flash frame)
	var warm := t <= 0.0 or (cam == null and env_ctl == null)
	var expo := env_ctl.current_exposure() if env_ctl else 1.0
	var dir := to_cam / d_cam
	var up := Vector3.UP if absf(dir.y) < 0.98 else Vector3.FORWARD
	var xf := Transform3D(Basis.looking_at(dir, up), Vector3.ZERO)
	if fire_key.is_inside_tree():
		fire_key.global_transform = xf
	else:
		fire_key.transform = xf
	fire_key.visible = on or warm
	if on:
		# the display knee of the fireball light (atmos.gdshaderinc atm_fb_knee), applied here so that
		# lit objects that use Godot's own lighting match the terrain
		fire_key.light_energy = e_cam * SUN_ENERGY * fb_knee(e_cam * SUN_ENERGY * expo)
		fire_key.light_color = col
		# Diffuse illumination through the lagoon should not leave a line of point highlights.
		fire_key.light_specular = 0.0 if prof.kind == ExplosionProfile.Kind.NUCLEAR_UNDERWATER else 1.0
		fire_key.light_angular_distance = clampf(rad_to_deg(2.0 * atan(maxf(float(fs["radius"]), 1.0) / d_cam)), 0.05, 3.0)
		var cl := col.srgb_to_linear()
		_gset("g_fb_light", Vector4(-dir.x, -dir.y, -dir.z, d_cam))
		_gset("g_fb_irr", Vector4(cl.r * e_cam, cl.g * e_cam, cl.b * e_cam, e_cam))
	else:
		# (warm-up: a negligible energy rather than exactly 0 while it is visible with shadows)
		fire_key.light_energy = 1e-6
		_gset("g_fb_light", Vector4(0.0, 1.0, 0.0, 0.0))
		_gset("g_fb_irr", Vector4.ZERO)
	# near-field shadows while the ball's light at half the range rivals the ambient light
	var near_on := false
	var lift := 0.0
	if fire_light:
		near_on = on and prof.kind != ExplosionProfile.Kind.NUCLEAR_UNDERWATER \
				and fireball_irradiance(t, maxf(0.5 * fb_shadow_range, float(fs["radius"]))) > 0.05 * amb
		fire_light.visible = near_on or warm
		# a flame centred on the ground (HE, contact bursts) is lifted to half its radius: the ground
		# must not lie in the seam plane of the dual-paraboloid map
		lift = maxf(0.5 * float(fs["radius"]) - float(fs["center_y"]), 0.0)
		var lp := fpos + Vector3(0.0, lift, 0.0) if (near_on or cam != null) else observer + Vector3(0.0, 300.0, -0.5 * fb_shadow_range)
		# dual paraboloid axis vertical: the seam lies in the horizontal plane through the ball
		var lxf := Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), lp)
		if fire_light.is_inside_tree():
			fire_light.global_transform = lxf
		else:
			fire_light.transform = lxf
	_gset("g_fb_shadow", Vector4(fb_shadow_range, 0.6, 0.85, lift) if near_on else Vector4.ZERO)
	if env_ctl:
		# (the flash sky's lit air path, as atm_flash_sky)
		env_ctl.set_flash_sky(e_cam * (1.0 - exp(-d_cam / 3000.0)) if on else 0.0, col)
	if bunker:
		bunker.set_flash((fpos - observer) / d_obs, e_obs * SUN_ENERGY, col)
		bunker.update_lamps(t - t_shock_obs if t > 0.0 else -1.0, p_obs, t)


var _last_adapt_age := 0.0


## A held comparison is a temporary view. Keep the eye's prior adaptation
## and retinal direction even if the player looked away since the flash.
func snapshot_eye() -> Dictionary:
	return {"log": env_ctl.adapt_log, "lum": env_ctl.flash_lum,
		"override": env_ctl.exposure_override, "captured": _ai_captured,
		"dir": _ai_dir_cam, "ang": _ai_ang, "strength": _ai_strength}


func restore_eye(saved: Dictionary) -> void:
	env_ctl.adapt_log = saved.log
	env_ctl.flash_lum = saved.lum
	env_ctl.exposure_override = saved.override
	_ai_captured = saved.captured
	_ai_dir_cam = saved.dir
	_ai_ang = saved.ang
	_ai_strength = saved.strength


## Still frames and timeline jumps meter from one reproducible history at the current
## camera pose. Twelve seconds span ten of the slow recovery time constants.
func seek_exposure(t: float) -> void:
	if env_ctl == null:
		return
	env_ctl.reset_adaptation()
	_ai_captured = false
	seismic_done = false
	shock_done = false
	if bunker:
		bunker.reset_state()
	if t > 0.0:
		step_exposure(t, minf(t, 12.0))


## Integrates the eye adaptation from the last update to `t` (deterministic for scrubbing).
func step_exposure(t: float, dt: float) -> void:
	if env_ctl == null:
		return
	if dt <= 0.0:
		return
	var amb := Game.ambient_level()
	var steps := maxi(1, int(ceil(dt / 0.02)))
	if dt > 60.0:
		steps = maxi(1, int(ceil(dt / 0.25)))
	var h := dt / steps
	var t0 := t - dt
	# HE flames are not bright enough to make an eye / camera stop down hard (cycle 3: ~1 stop at
	# noon was too much): half a stop at most
	var cap := 99.0 if prof.nuclear else 0.5
	for i in steps:
		var ti := t0 + h * (i + 1)
		var lum := metered_luminance(ti, amb)
		# beyond the stopped-down noon (EnvironmentCtl.EXPOSURE_FLOOR), whichever is larger: (1) a
		# dark-adapted eye looking at a nuclear ball that fills the view (extra_comp, none at noon);
		# (2) a scene lit by the flash beyond FLOOR_SCENE noon suns, which the floor would show brighter
		# than a normal noon (c2: the zoomed megaton balls and the near views within a few km were a
		# featureless white for seconds)
		var extra := 0.0
		if prof.nuclear:
			extra = maxf(meter_big * env_ctl.extra_comp,
					log(maxf(meter_scene / EnvironmentCtl.FLOOR_SCENE, 1.0)) / log(2.0))
		env_ctl.step_adaptation(lum, h, cap, extra)


## Camera / eye metering (v2.2): the log-average (geometric mean) luminance of the view, centre-
## weighted, relative to the scene the base exposure is made for (EnvironmentCtl.scene_ambient). The
## scene is the actual ambient light plus the fireball's light at the camera; the ball's own disc
## enters with its centre-weighted share of the frame, so a small bright ball barely moves the meter
## (no spot metering on the ball) while a ball filling the binoculars does. EnvironmentCtl adapts only
## partly and caps the stop-down (<= 2 stops with the sun up). A pure function of the age (no
## governor state), so scrubbing is deterministic.
var meter_big := 0.0     # 0..1: how much the ball dominates the metered view (set by metered_luminance)
var meter_scene := 0.0   # light on the scene without the ball's disc (noon suns; metered_luminance)


func metered_luminance(ti: float, amb: float) -> float:
	meter_big = 0.0
	var s_norm := env_ctl.scene_ambient() if env_ctl else amb
	var s_act := minf(amb, s_norm)
	var cpos := cam.global_position if cam else observer
	var fs := prof.fireball_state(ti)
	var fpos := gz + Vector3(0, float(fs["center_y"]), 0)
	var d := maxf(fpos.distance_to(cpos), 1.0)
	var e := fireball_irradiance(ti, d)
	e *= Game.comfort.light_gain(e, amb)
	var s_scene := s_act + e
	meter_scene = s_scene
	var log_s := log(s_scene)
	var r := float(fs["radius"])
	if cam and r > 0.0 and float(fs["opacity"]) > 0.02 and e > 0.0:
		var to := (fpos - cpos) / d
		var fwd := -cam.global_transform.basis.z
		# Camera.keep_aspect is KEEP_WIDTH: fov is the horizontal angle
		var hf := deg_to_rad(clampf(cam.fov, 1.0, 170.0) * 0.5)
		var vs := cam.get_viewport().get_visible_rect().size if cam.is_inside_tree() else Vector2(16.0, 9.0)
		var tvf := tan(hf) * vs.y / maxf(vs.x, 1.0)
		var ang := acos(clampf(fwd.dot(to), -1.0, 1.0))
		var ang_r := atan(r / d)
		if ang < hf + ang_r:
			# share of the frame (small-angle), weighted toward the centre
			var w_c := exp(-2.0 * pow(ang / hf, 2.0))
			var cov := PI * ang_r * ang_r / (4.0 * tan(hf) * maxf(tvf, 1e-4))
			cov = clampf(cov * 1.5 * w_c, 0.0, 0.9)
			# centre-weighted: the eye looks at the ball in the middle of the binoculars; its share of
			# the central spot (30 % of the vertical half field) counts up to half
			var spot := clampf(pow(ang_r / maxf(0.3 * atan(tvf), 1e-5), 2.0), 0.0, 1.0)
			cov = maxf(cov, 0.5 * spot * w_c)
			# the ball's luminance in scene units (its radiance over that of a 25 % albedo ground lit by
			# the same irradiance). A small ball is clamped to 4x the scene like a meter that ignores
			# specular highlights, so the eye keeps reading the range (c1: the spot-weighted meter turned
			# the scene black for seconds); a ball that covers a large centre-weighted share of the view
			# (cov 0.12 -> 0.45) counts with its full luminance: the eye adapts to what it looks at
			# (c2: at night the zoomed megaton ball stayed overexposed for 25 s). The stop-down stays
			# limited by EnvironmentCtl.EXPOSURE_FLOOR (2 stops at noon).
			var l_full := e * pow(d / maxf(r, 1.0), 2.0) / 0.25
			meter_big = smoothstep(0.12, 0.45, cov)
			var hi := 4.0 * s_scene * pow(maxf(l_full / (4.0 * s_scene), 1.0), meter_big)
			var l_ball := clampf(l_full, s_scene, maxf(hi, s_scene))
			log_s = lerpf(log_s, log(l_ball), cov)
	return maxf(exp(log_s) / s_norm - 1.0, 0.0)


func _bb_color(temp: float) -> Color:
	var t := clampf(temp, 1000.0, 40000.0) / 100.0
	var r := 1.0 if t <= 66.0 else clampf(1.29293618606 * pow(t - 60.0, -0.1332047592), 0.0, 1.0)
	var g := clampf(0.39008157876 * log(t) - 0.63184144378, 0.0, 1.0) if t <= 66.0 else clampf(1.12989086089 * pow(t - 60.0, -0.0755148492), 0.0, 1.0)
	var b := 1.0 if t >= 66.0 else (0.0 if t <= 19.0 else clampf(0.54320678911 * log(t - 10.0) - 1.19625408914, 0.0, 1.0))
	return Color(r, g, b)


func _update_globals(t: float) -> void:
	RenderingServer.global_shader_parameter_set("g_blast_center", gz)
	RenderingServer.global_shader_parameter_set("g_blast_age", t)
	var fs := prof.fireball_state(maxf(t, 0.0))
	var fpos := gz + Vector3(0, float(fs["center_y"]), 0)
	_gset("g_fireball", Vector4(fpos.x, fpos.y, fpos.z, float(fs["radius"]) if float(fs["opacity"]) > 0.02 or prof.conventional else 0.0))
	var pw := prof.light_power(t)
	if prof.is_column_kind():
		pw *= 0.05
	if prof.nuclear and not prof.is_column_kind():
		var hs0 := prof.head_state(t)
		pw *= maxf(float(fs["opacity"]), 0.3 if float(hs0["heat_glow"]) > 0.0 else 0.0)
	var col := _fire_color(maxf(float(fs["temp"]), 1500.0))
	var inten := pw * pow(maxf(prof.w_kt, 0.0001), 0.33) * 40.0 * BlastPhysics.transmittance(obs_dist, Game.humidity)
	if prof.nuclear and not prof.is_column_kind():
		var tphys := BlastPhysics.fireball_temperature(prof.w_kt, maxf(t, 1e-4), prof.surface)
		inten *= float(prof.a("fireball_brightness", 1.0)) * clampf(pow(float(fs["temp"]) / maxf(tphys, 1.0), 4.0), 0.0, 1.0)
	if prof.conventional:
		inten *= 0.12
	var crim := float(prof.a("crimson", 0.0))
	if crim > 0.0:
		# Bravo: the flash dyed the sky and clouds crimson (dark maroon/orange, not a red filter),
		# fading by ~2.5 min
		col = col.lerp(Color(0.80, 0.28, 0.12), crim * 0.75)
		inten = maxf(inten, crim * 6.0 * exp(-t / 45.0) * clampf(t / 0.5, 0.0, 1.0) * (1.0 - smoothstep(60.0, 150.0, t)))
	_gset("g_fireball_color", Vector4(col.r, col.g, col.b, inten * flash_gain))
	var gflash := clampf(pw * pow(maxf(prof.w_kt, 0.0001), 0.3) * BlastPhysics.transmittance(obs_dist, Game.humidity) * 0.3, 0.0, 20.0)
	if prof.conventional:
		gflash *= 0.2
	RenderingServer.global_shader_parameter_set("g_flash", gflash * flash_gain)
	# cloud shadow on the ground
	var hs := prof.head_state(t)
	var ss := prof.stem_state(t)
	var opacity := clampf(float(hs["density"]) * 0.85, 0.0, 0.85)
	var hc: float = float(hs["center_y"])
	var drift := wind_v * t * pow(clampf(maxf(hc, 0.0) / maxf(prof.cloud_top * 0.5, 50.0), 0.0, 1.5), 1.0)
	RenderingServer.global_shader_parameter_set("g_cloud_pos", Vector4(gz.x + drift.x, gz.y + hc, gz.z + drift.z, opacity))
	RenderingServer.global_shader_parameter_set("g_cloud_shape", Vector4(hs["radius"], hs["half"], ss["radius"], gz.y + float(ss["top"])))
	# crater forms during the first moments (excavation ~ a few seconds)
	var cr_prog := 0.0
	if prof.a("crater", prof.surface or prof.kind in [ExplosionProfile.Kind.NUCLEAR_BURIED, ExplosionProfile.Kind.CONVENTIONAL_BURIED]):
		# a buried charge opens its crater only when the dome bursts / the column vents (c1: Sedan's
		# crater was drawn from t = 0, a 'puddle' at ground zero 3 s before the dome burst)
		var c0 := float(prof.a("crater_start", -1.0))
		if c0 < 0.0:
			c0 = 0.0
			if prof.kind in [ExplosionProfile.Kind.NUCLEAR_BURIED, ExplosionProfile.Kind.CONVENTIONAL_BURIED]:
				c0 = float(prof.a("dome_burst", prof.a("col_delay", 0.0)))
		cr_prog = clampf((t - c0) / maxf(float(prof.a("crater_time", 2.0)), 0.05), 0.0, 1.0)
		cr_prog = 1.0 - pow(1.0 - cr_prog, 3.0)
		RenderingServer.global_shader_parameter_set("g_crater", Vector4(prof.crater_r, prof.crater_depth, prof.crater_r * 0.12, cr_prog))
	else:
		RenderingServer.global_shader_parameter_set("g_crater", Vector4(0, 0, 0, 0))
	# scorched ground: char radius where fluence > ~35 cal/cm2, burn radius ~ 10 cal/cm2
	if prof.nuclear and prof.kind != ExplosionProfile.Kind.NUCLEAR_UNDERWATER and prof.kind != ExplosionProfile.Kind.NUCLEAR_BURIED:
		var frac := BlastPhysics.thermal_fraction(prof.w_kt, t)
		var r_char := _fluence_radius(35.0)
		var r_burn := _fluence_radius(10.0)
		var glow := clampf(1.0 - t / maxf(prof.t2 * 30.0, 1.0), 0.0, 1.0) * clampf(t / maxf(prof.t2, 0.001), 0.0, 1.0)
		RenderingServer.global_shader_parameter_set("g_scorch", Vector4(r_char * frac, r_burn * frac, glow, float(prof.a("trinitite", 0.0))))
	else:
		RenderingServer.global_shader_parameter_set("g_scorch", Vector4(0, 0, 0, 0))
	var shock_r := prof.shock_ground_radius(t, arrival_tbl)
	RenderingServer.global_shader_parameter_set("g_shock", Vector4(shock_r, 1.0, maxf(shock_r * 0.02, 5.0), 1.0 if (prof.surface or prof.dusty) else 0.4))
	var dmv := prof.dome_state(t)
	RenderingServer.global_shader_parameter_set("g_dome", Vector4(dmv.x, 0.0, 0.0, 0.0))
	if prof.kind == ExplosionProfile.Kind.NUCLEAR_UNDERWATER and WaterPond.current:
		WaterPond.current.set_burst(underwater_beats(t))


## First beats on the water of an underwater burst (water.gdshader), pure functions of the age.
## Cube-root scaled from Baker (23 kt, 27 m deep: glow ~75 m / 6 ms, crack ~1.1 km/s out to ~0.8 km):
## x = spray dome foot radius (the profile's column, growing over the first half of its rise),
## y = crack disc radius, z = bubble glow size (sigma, m), w = glow decay time (s).
func underwater_beats(t: float) -> Vector4:
	var s3 := pow(maxf(prof.w_kt, 1e-6), 1.0 / 3.0)
	var col_r := float(prof.a("col_radius", 20.0)) * float(prof.a("col_flare", 1.5))
	var dome_r := col_r * clampf(sqrt(maxf(t, 0.0) / maxf(float(prof.a("col_rise", 2.0)) * 0.5, 0.05)), 0.15, 1.0)
	var crack_r := minf(0.73 * 1500.0 * maxf(t, 0.0), 280.0 * s3)
	return Vector4(dome_r, crack_r, 26.0 * s3, 0.0021 * s3)


func _fluence_radius(q: float) -> float:
	# solve thermal_fluence(W, r) = q by bisection (monotonic)
	var lo := 1.0
	var hi := 500000.0
	for i in 40:
		var mid := sqrt(lo * hi)
		if BlastPhysics.thermal_fluence(prof.w_kt, mid, Game.humidity) > q:
			lo = mid
		else:
			hi = mid
	var r2 := lo * lo - maxf(prof.hob, 0.0) * maxf(prof.hob, 0.0)
	return sqrt(maxf(r2, 0.0))


## Age of the first rendered frame after the detonation (v2): the frame lands on the peak of the
## first (shock-front) thermal pulse, so the double flash reads even at 60 fps (R7 trap 1).
func first_frame_age(dt: float) -> float:
	if prof.nuclear and not prof.is_column_kind():
		return clampf(BlastPhysics.t_min(prof.w_kt) / 6.0, 0.0003, dt)
	return minf(dt, 0.003)


func cleanup_globals() -> void:
	if VolumeFX.current:
		VolumeFX.current.set_active(false)
	if EyeFX.current:
		EyeFX.current.clear()
	if env_ctl:
		env_ctl.sun_occlusion = 1.0
		env_ctl.sky_occlusion = 1.0
		env_ctl.set_flash_sky(0.0, Color.WHITE)
	if fire_key:
		fire_key.visible = false
	if fire_light:
		fire_light.visible = false
	_gset("g_fb_shadow", Vector4.ZERO)
	_gset("g_fb_light", Vector4(0.0, 1.0, 0.0, 0.0))
	_gset("g_fb_irr", Vector4.ZERO)
	RenderingServer.global_shader_parameter_set("g_blast_age", -1.0)
	_gset("g_fireball_color", Vector4(0, 0, 0, 0))
	_gset("g_fireball", Vector4(0, -10000, 0, 0))
	RenderingServer.global_shader_parameter_set("g_cloud_shape", Vector4(0, 0, 0, 0))
	RenderingServer.global_shader_parameter_set("g_flash", 0.0)
	RenderingServer.global_shader_parameter_set("g_cloud_pos", Vector4(0, -10000, 0, 0))
	RenderingServer.global_shader_parameter_set("g_crater", Vector4(0, 0, 0, 0))
	RenderingServer.global_shader_parameter_set("g_scorch", Vector4(0, 0, 0, 0))
	RenderingServer.global_shader_parameter_set("g_shock", Vector4(0, 0, 0, 0))
	RenderingServer.global_shader_parameter_set("g_dome", Vector4(0, 0, 0, 0))
	if bunker:
		bunker.set_flash(Vector3.FORWARD, 0.0, Color.WHITE)
		bunker.update_lamps(-1.0, 0.0)


func _gset(n: String, v: Variant) -> void:
	if env_ctl:
		env_ctl.set_global(n, v)
	else:
		RenderingServer.global_shader_parameter_set(n, v)

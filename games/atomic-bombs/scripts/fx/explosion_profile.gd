class_name ExplosionProfile
extends RefCounted
## Derives every size/time of an explosion from BlastPhysics (yield + burst type) and exposes
## the state of each visual layer as a pure function of the explosion's age (seconds).
## Art parameters (colours, noise, special features) come from the bomb's "profile" in bombs.json.

enum Kind {
	CONVENTIONAL_SURFACE, CONVENTIONAL_BURIED, THERMOBARIC,
	NUCLEAR_AIR, NUCLEAR_LOW_AIR, NUCLEAR_TOWER, NUCLEAR_SURFACE,
	NUCLEAR_BURIED, NUCLEAR_UNDERWATER, NUCLEAR_HIGH_AIR,
}

var bomb: Dictionary
var art: Dictionary          # bomb["profile"]
var kind: int
var w_kt := 1.0
var hob := 0.0               # height of burst (m), negative = depth
var nuclear := true
var conventional := false    # HE (TNT charge: v1 HE curve, Kingery-Bulmash wind)
var surface := false         # fireball touches the ground (surface/tower/contact)
var humid_site := false      # Pacific/tropical test site (higher cloud tops)
var charge_kg := 0.0

# derived physics
var r_fb_max := 0.0
var t_fb_max := 0.0
var t2 := 0.0
var tmin := 0.0
var cloud_top := 0.0         # m above ground zero
var cap_r := 0.0             # final cap radius
var cap_half := 0.0          # final cap half thickness
var t_stab := 0.0
var stem_r := 0.0
var crater_r := 0.0
var crater_depth := 0.0
var rise_tau := 100.0
var fb_formula_max := 1.0     # formula R_max for this burst geometry
var fb_scale := 1.0           # measured / formula size ratio applied over the whole growth
var dusty := false           # burst low enough to raise heavy dust
var fb_duration := 0.0       # conventional fireball lifetime
var wilson_r := 0.0
var wilson_t := 0.0
var wilson_t0 := 0.0
var emission_scale := 3000.0
var ground_nonideal := false  # heat-absorbing ground (desert sand): a blast precursor can form
var skirt_r3 := 0.0           # 3-psi ground range (m) for the dust skirt, once per profile (_derive)


static var _v2_cache := {}


## The v2 per-bomb overrides (keys starting with "_" are comments and are ignored).
static func load_v2_overrides(id: String) -> Dictionary:
	if id == "":
		return {}
	var overlay := Args.get_str("profile_overlay")
	var key := overlay.path_join(id) if not overlay.is_empty() else id
	if _v2_cache.has(key):
		return _v2_cache[key]
	var out := {}
	var dirs := ["res://data/profiles_v2"]
	if not overlay.is_empty():
		dirs.append(overlay)
	for folder: String in dirs:
		var path := folder.path_join(id + ".json")
		if not FileAccess.file_exists(path):
			continue
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
			push_error("Cannot read profile " + path)
			continue
		var parsed: Variant = JSON.parse_string(f.get_as_text())
		if parsed is Dictionary:
			for k in parsed:
				if not String(k).begins_with("_"):
					out[k] = parsed[k]
		else:
			push_error("profiles_v2: cannot parse " + path)
	_v2_cache[key] = out
	return out


static func kind_from_string(s: String) -> int:
	var k: int = Kind.get(s, -1)
	return k if k >= 0 else Kind.NUCLEAR_AIR


func _init(b: Dictionary) -> void:
	bomb = b
	art = b.get("profile", {}).duplicate()
	# v2 per-bomb tuning: data/profiles_v2/<id>.json overrides the generated profile (one file per
	# bomb, so the per-bomb art passes never touch the same file)
	var ov := load_v2_overrides(String(b.get("id", "")))
	for k in ov:
		art[k] = ov[k]
	kind = kind_from_string(String(b.get("burst_type", "NUCLEAR_AIR")))
	w_kt = float(b.get("yield_kt", 1.0))
	hob = float(b.get("burst_height_m", 0.0))
	charge_kg = float(b.get("charge_kg", 0.0))
	nuclear = kind >= Kind.NUCLEAR_AIR
	conventional = not nuclear
	surface = kind in [Kind.NUCLEAR_SURFACE, Kind.NUCLEAR_TOWER, Kind.CONVENTIONAL_SURFACE, Kind.CONVENTIONAL_BURIED, Kind.NUCLEAR_BURIED, Kind.NUCLEAR_UNDERWATER]
	humid_site = bool(art.get("humid_site", false))
	_derive()


func a(key: String, def: Variant) -> Variant:
	return art.get(key, def)


## Optional art tracks use scene time. They never integrate from a previous
## frame, even when seeking back. Track times are strictly increasing.
func art_at(key: String, t: float, fallback: float) -> float:
	var track: Array = art.get(key + "_keys", [])
	if track.is_empty():
		return float(art.get(key, fallback))
	return _keys_lin(track, t)


func _derive() -> void:
	# build BlastPhysics' lazy tables here, on the thread that creates the profile (the main thread in
	# the game), so later calls from worker threads only read them (review cycle 4 #6)
	BlastPhysics.warm_up()
	tmin = BlastPhysics.t_min(w_kt)
	t2 = BlastPhysics.t_second_max(w_kt)
	t_fb_max = BlastPhysics.t_fireball_max(w_kt)
	if nuclear:
		var r_air := BlastPhysics.fireball_r_max(w_kt, false)
		var r_con := BlastPhysics.fireball_r_max(w_kt, true)
		if surface:
			r_fb_max = r_con
		elif hob < r_air:
			# fireball touching the ground: interpolate between contact and free-air sizes
			r_fb_max = lerpf(r_con, r_air, clampf(hob / r_air, 0.0, 1.0))
		else:
			r_fb_max = r_air
	else:
		var w_t := w_kt * 1000.0
		var m := charge_kg if charge_kg > 0.0 else w_t * 1000.0
		r_fb_max = BlastPhysics.conventional_fireball_radius(m)
		fb_duration = BlastPhysics.conventional_fireball_duration(m)
		t_fb_max = fb_duration * 0.35
		if kind == Kind.THERMOBARIC:
			r_fb_max = BlastPhysics.thermobaric_cloud_diameter(m) * 0.5
			fb_duration = BlastPhysics.thermobaric_duration(m)
			t_fb_max = fb_duration * 0.3
	fb_formula_max = r_fb_max
	r_fb_max *= float(a("fireball_scale", 1.0))
	if art.has("fireball_r_m") and float(art["fireball_r_m"]) > 0.0:
		r_fb_max = float(art["fireball_r_m"])
	fb_scale = r_fb_max / maxf(fb_formula_max, 1e-3)
	cloud_top = float(a("cloud_top_m", BlastPhysics.cloud_top(w_kt, humid_site)))
	cap_r = float(a("cap_radius_m", BlastPhysics.cloud_cap_radius(w_kt)))
	cap_half = float(a("cap_half_m", clampf(cloud_top * 0.2, 12.0, 14000.0)))
	if art.has("t_stab_s") or not nuclear:
		# art timeline set per bomb (or HE: the v1 180 s timeline); rise keeps the v1 art relation
		t_stab = float(a("t_stab_s", 180.0))
		rise_tau = float(a("rise_tau_s", t_stab / 3.0))
	else:
		# physics v2: H(t) = H_top tanh(t / tau_r), tau_r = 121 s (W/1 Mt)^0.1 (G&D Table 2.12),
		# stabilisation 5 tau_r (~10 min at 1 Mt, G&D s2.15)
		rise_tau = float(a("rise_tau_s", BlastPhysics.cloud_rise_tau(w_kt)))
		t_stab = BlastPhysics.cloud_stabilization_time(w_kt)
	stem_r = float(a("stem_radius_m", BlastPhysics.stem_radius(w_kt) * (cap_r / BlastPhysics.cloud_cap_radius(w_kt))))
	dusty = hob < BlastPhysics.dust_height_threshold(w_kt) * 1.3
	if nuclear:
		# physics v2: apparent crater shrinks as exp(-h_s / 15 ft) with the scaled burst height (G&D Fig
		# 6.72a; air bursts make no crater, s2.21); bursts below ground use the contact value. Medium
		# (BlastPhysics.CRATER_MEDIA): wet soil under water (saturated lagoon sediment), dry soil
		# otherwise; profile/art key "crater_medium". (Bikini BAKER: G&D 1964 s6.45 measured a
		# depression ~2,000 ft across and up to 32 ft deep - a per-bomb art override, crater_r_m.)
		var medium := String(a("crater_medium", "wet_soil" if kind == Kind.NUCLEAR_UNDERWATER else "dry_soil"))
		crater_r = BlastPhysics.crater_radius_hob(w_kt, hob, medium) * float(a("crater_scale", 1.0))
		crater_depth = BlastPhysics.crater_depth_hob(w_kt, hob, medium) * float(a("crater_scale", 1.0))
	else:
		crater_r = BlastPhysics.crater_diameter_conventional(w_kt * 1000.0) * 0.5 * float(a("crater_scale", 1.0))
		crater_depth = crater_r * 0.6
	if art.has("crater_r_m"):
		crater_r = float(art["crater_r_m"])
	if art.has("crater_depth_m"):
		crater_depth = float(art["crater_depth_m"])
	# thermally non-ideal (heat-absorbing) ground for the blast precursor (G&D Table 3.83): the desert
	# range everywhere except over water (underwater bursts); art/profile key "ground_nonideal"
	ground_nonideal = bool(a("ground_nonideal", nuclear and kind != Kind.NUCLEAR_UNDERWATER))
	wilson_r = BlastPhysics.wilson_radius(w_kt)
	wilson_t = BlastPhysics.wilson_duration(w_kt)
	wilson_t0 = BlastPhysics.wilson_time(w_kt)
	emission_scale = float(a("emission", 1600.0 if nuclear else 160.0))
	# 3-psi ground range of the dust skirt at the actual burst height (blast yield), computed once here
	# and only when the art key skirt_max_r does not override it (review cycle 2: skirt_state evaluated
	# radius_for_pressure_hob, ~0.4 ms, on every frame)
	if not art.has("skirt_max_r") and not is_column_kind():
		var wb := blast_yield()
		skirt_r3 = BlastPhysics.radius_for_pressure(wb, 3.0, surface, true) if conventional else BlastPhysics.radius_for_pressure_hob(wb, 3.0, hob)


# ------------------------------------------------------------------ fireball

## Returns {center_y, radius, temp, opacity, emis, mottle, squash, skin}
func fireball_state(t: float) -> Dictionary:
	var st := {"center_y": hob, "radius": 0.0, "temp": 0.0, "opacity": 0.0, "emis": 0.0, "mottle": 0.0, "squash": 1.0, "skin": 0.0}
	if t <= 0.0:
		return st
	if kind == Kind.NUCLEAR_UNDERWATER or kind == Kind.NUCLEAR_BURIED or kind == Kind.CONVENTIONAL_BURIED:
		return _hidden_fireball(t)
	if not nuclear:
		return _conventional_fireball(t)
	var r := BlastPhysics.fireball_radius(w_kt, t, surface or hob < fb_formula_max) * fb_scale
	r = minf(r, r_fb_max)
	var temp := BlastPhysics.fireball_temperature(w_kt, t, surface)
	if art.has("fb_temp_keys"):
		temp = _keys_log(art["fb_temp_keys"], t)
	elif art.has("fb_cool_s"):
		var cw: Array = art["fb_cool_s"]
		temp *= lerpf(1.0, 0.7, smoothstep(float(cw[0]), float(cw[1]), t))
	# no generic art cooling: the radiating temperature of BlastPhysics reaches ~1400 K at ~65 t2,
	# in line with Glasstone 2.05 (a 1 Mt ball stops glowing after about a minute, ~69 t2); the
	# former x0.8 from 3 to 12 t2 ended the incandescence about twice too early (c1 Trinity)
	st["radius"] = r
	st["temp"] = temp
	# the ball IS the base of the rising head (same centre): no stacked "egg" of two spheres.
	# Surface bursts start as a hemisphere centred on the ground and lift off later.
	st["center_y"] = head_center_eff(t)
	# opacity: cools below ~2100 K, and in any case dissolves into the cloud between 1.5 and 6 t_max
	# (cycle-2 review: megaton balls stayed bare and opaque for minutes)
	var fade_temp := clampf((temp - 1250.0) / 900.0, 0.0, 1.0)
	var fade_time := 1.0 - smoothstep(1.5 * t_fb_max, 6.0 * t_fb_max, t)
	if art.has("fb_fade_s"):
		var fw: Array = art["fb_fade_s"]
		fade_time = 1.0 - smoothstep(float(fw[0]), float(fw[1]), t)
	st["opacity"] = minf(fade_temp, fade_time)
	st["emis"] = emission_scale * float(a("fireball_brightness", 1.0))
	st["mottle"] = clampf(1.0 - t / maxf(t2 * float(a("mottle_t2", 2.5)), 1e-4), 0.0, 1.0)
	# smoke skin forms as the ball cools (dark patches, NOx brown), ~8..40 t2
	st["skin"] = clampf((t / t2 - 8.0) / 32.0, 0.0, 1.0) * float(a("skin", 1.0))
	# a rising fireball flattens slightly (onset of the vortex)
	var tf := clampf((t - t_fb_max) / maxf(t_stab * 0.08, 0.5), 0.0, 1.0)
	st["squash"] = lerpf(1.0, 0.82, tf)
	if t > t_fb_max:
		st["radius"] = r_fb_max * (1.0 + 0.15 * tf)
	var sq := float(a("fireball_squash", 1.0))
	if sq != 1.0:
		st["squash"] = float(st["squash"]) * sq
	return st


## Height (local y) below which the fireball is cut flat by the reflected shock (-1e9 = none).
func fireball_cut_y(t: float) -> float:
	var tr := float(a("reflect_cut_t", 0.0))
	if tr <= 0.0 or t < tr:
		return -1e9
	var fs := fireball_state(t)
	return float(fs["center_y"]) - float(fs["radius"]) * lerpf(1.0, 0.72, clampf((t - tr) / (tr * 2.0), 0.0, 1.0))


func conventional_fb_duration() -> float:
	return float(a("fb_duration_s", fb_duration))


func _conventional_fireball(t: float) -> Dictionary:
	var st := {"center_y": maxf(hob, 0.0), "radius": 0.0, "temp": 0.0, "opacity": 0.0, "emis": 0.0, "mottle": 0.0, "squash": 1.0, "skin": 0.0, "aerosol": 0.0}
	var sq := float(a("fireball_squash", 0.85 if kind != Kind.THERMOBARIC else 0.75))
	var fae := fae_delay()
	# thermobaric two-phase event (c1 FOAB): the dispersal charge spreads a grey, non-glowing fuel
	# aerosol pancake (fae_aerosol = [radius m, half thickness m], on the ground) that ignites as a
	# whole at fae_delay: the ignition front sweeps the cloud from its centre in fae_ignite_s, then
	# the flame swells from the pancake to the fireball size and shape (fb_grow_s)
	var r_a := 0.0
	var h_a := 0.0
	if fae > 0.0:
		var ar: Array = a("fae_aerosol", [r_fb_max * 0.85, 6.0])
		r_a = float(ar[0])
		h_a = float(ar[1])
		if t < fae:
			var gd := 1.0 - exp(-3.0 * t / fae)
			st["radius"] = r_a * (0.15 + 0.85 * gd)
			st["squash"] = clampf(h_a / maxf(float(st["radius"]), 1.0), 0.04, 1.0)
			# ~0.9 of the pancake above the terrain (10-15 m visible thickness at h_a 6-8 m)
			st["center_y"] = h_a * 0.8
			st["opacity"] = clampf(t / (fae * 0.3), 0.0, 1.0) * float(a("fae_aerosol_opacity", 0.85))
			st["aerosol"] = 0.7
			return st
		t -= fae
	var dur := conventional_fb_duration()
	var t_grow := float(a("fb_grow_s", minf(t_fb_max, dur * 0.3)))
	var x := t / maxf(t_grow, 1e-4)
	var grow := 1.0 - exp(-x * 2.5)
	var r0 := 0.25 if fae <= 0.0 else clampf(r_a / maxf(r_fb_max, 1.0), 0.25, 1.0)
	st["radius"] = r_fb_max * (r0 + (1.0 - r0) * grow) * (1.0 + 0.12 * clampf((t - t_grow) / maxf(dur, 0.01), 0.0, 1.5))
	var life := clampf(t / maxf(dur, 1e-3), 0.0, 1.6)
	var t_peak := float(a("fb_temp_peak", 3000.0 if kind != Kind.THERMOBARIC else 2600.0))
	if String(a("explosive", "tnt")) == "aluminized" and not art.has("fb_temp_peak"):
		t_peak = 3300.0
	# stays yellow-orange (>2200 K) for most of the burn, then the flame dies into soot; the shader
	# keeps hot pockets inside the cooling flame (cell contrast), so it glows until it is gone
	if kind == Kind.THERMOBARIC:
		st["temp"] = lerpf(t_peak, 1550.0, smoothstep(0.12, 0.95, life))
	else:
		st["temp"] = lerpf(t_peak, 1550.0, smoothstep(0.35, 1.15, life))
	st["opacity"] = clampf(1.0 - (life - 0.75) / 0.3, 0.0, 1.0)
	st["emis"] = emission_scale * float(a("fireball_brightness", 1.0))
	if fae > 0.0:
		# whole-cloud ignition flash (x3 at ignition), the front sweeps the aerosol in fae_ignite_s
		st["emis"] = float(st["emis"]) * (1.0 + 2.0 * exp(-t / 0.1))
		var ign := float(a("fae_ignite_s", 0.06))
		var front := -0.3 + 1.8 * t / maxf(ign, 1e-3)
		# shader code: ignition front radius (lq units) + 1; 0 = no unburnt aerosol left
		st["aerosol"] = front + 1.0 if front < 1.6 else 0.0
		st["opacity"] = lerpf(float(a("fae_aerosol_opacity", 0.85)), float(st["opacity"]), smoothstep(0.0, ign, t))
	st["mottle"] = 0.0
	var sk0 := float(a("skin_start", 0.03 if kind != Kind.THERMOBARIC else 0.12))
	st["skin"] = clampf((life - sk0) / 0.45, 0.0, 1.0) * float(a("skin", 1.0))
	# the flame sits ON the ground: ~45 % of the (squashed) ellipsoid is below the terrain (cycle 3:
	# squashed flames floated 10-20 m up like a saucer); its base dissolves into churned dust (shader)
	var base_y := maxf(hob, 0.0) + float(st["radius"]) * sq * 0.45
	if fae > 0.0:
		# the burning pancake swells upward from the ground (the burnt gas expands several times
		# within ~0.1-0.2 s), then grows on the flame's own time scale
		var gs := smoothstep(0.0, 1.0, t / minf(t_grow * 0.3, 0.2))
		sq = lerpf(clampf(h_a / maxf(r_a, 1.0), 0.04, 1.0), sq, gs)
		base_y = lerpf(h_a * 0.8, maxf(hob, 0.0) + float(st["radius"]) * sq * 0.45, gs)
	# the burning ball rises with (and into) the smoke head, late in its life
	st["center_y"] = lerpf(base_y, head_center_eff(t), smoothstep(0.35, 1.2, life))
	st["squash"] = sq
	return st


## Dispersal-to-ignition delay of a thermobaric (fuel-air) charge: the fuel cloud forms first and
## ignites ~0.1-0.2 s later (c1 FOAB); 0 = a condensed charge that burns at once.
func fae_delay() -> float:
	return float(a("fae_delay", 0.15 if kind == Kind.THERMOBARIC else 0.0))


## Surface roughness of a nuclear ball 0..1 (pure in age): bounded by the shock front it is smooth
## (silhouette noise ~2-3 % of R); it turns lumpy as it cools, rises and becomes turbulent
## (3..25 t2: ~0.4..3.5 s at 16 kt). fb_rough_t2 = [start, end] in units of t2.
func fireball_roughness(t: float) -> float:
	var rw: Array = a("fb_rough_t2", [3.0, 25.0])
	return smoothstep(float(rw[0]) * t2, float(rw[1]) * t2, t)


## Churn phase of an HE / FAE flame's flow noise (pure function of the age): one unit per turnover
## time of the turbulent flame (flame_churn_s; default a quarter of the burn, 0.06-0.8 s: the lobes
## of the large FAE / MOAB flames turn over within a fraction of a second, c1 FOAB review).
func flame_phase(t: float) -> float:
	if nuclear:
		return 0.0
	var tf := maxf(t - fae_delay(), 0.0)
	var turn := float(a("flame_churn_s", clampf(conventional_fb_duration() * 0.25, 0.06, 0.8)))
	return tf / maxf(turn, 0.01)


## Weight 0..1 of the thermal minimum of a nuclear ball (pure in age): 1 up to 1.4 t_min, 0 from
## 2 t_min. Only then the shader holds the ball well under white and darkens its blotches
## (Trinity 16 ms, Brixner: a crisp dome with blotches); otherwise it is near white, the brightest
## thing in the frame (no 'full Moon' at noon).
func fireball_tmin_weight(t: float) -> float:
	if not nuclear:
		return 0.0
	var tm := BlastPhysics.t_min(w_kt)
	return 1.0 - smoothstep(1.4 * tm, 2.0 * tm, t)


func _hidden_fireball(t: float) -> Dictionary:
	# buried / underwater: a brief glow venting (Sedan, Grand Slam), otherwise nothing
	var st := {"center_y": 0.0, "radius": 0.0, "temp": 0.0, "opacity": 0.0, "emis": 0.0, "mottle": 0.0, "squash": 1.0, "skin": 0.0}
	var vent := float(a("vent_glow", 0.0))
	if vent <= 0.0:
		return st
	var t0 := float(a("vent_time", 0.5))
	var dur := float(a("vent_duration", 0.6))
	var x := (t - t0) / dur
	if x < 0.0 or x > 1.0:
		return st
	st["radius"] = float(a("vent_radius", 30.0)) * (0.5 + 0.5 * x)
	st["center_y"] = float(a("vent_height", 20.0)) * (0.3 + 0.7 * x)
	var vt: Array = a("vent_temp", [3200.0, 1400.0])
	st["temp"] = lerpf(float(vt[0]), float(vt[1]), x)
	st["opacity"] = vent * (1.0 - x)
	st["emis"] = emission_scale
	st["squash"] = 0.6
	return st


## Visible luminous power (relative, 0..~1) driving lights and exposure.
func light_power(t: float) -> float:
	if t <= 0.0:
		return 0.0
	if nuclear:
		if kind == Kind.NUCLEAR_UNDERWATER:
			return 0.02 * exp(-t / 0.2)
		if kind == Kind.NUCLEAR_BURIED:
			var fs := fireball_state(t)
			return 0.002 * float(fs["opacity"])
		return BlastPhysics.thermal_power(w_kt, t)
	var fs2 := fireball_state(t)
	if float(fs2["radius"]) <= 0.0:
		return 0.0
	var tt: float = fs2["temp"]
	return float(fs2["opacity"]) * pow(tt / 3300.0, 4.0)


# ------------------------------------------------------------------ cloud head

func rise_norm(t: float) -> float:
	return tanh(maxf(t, 0.0) / maxf(rise_tau, 1.0))


func head_center_final() -> float:
	return cloud_top - cap_half


func head_center_y(t: float) -> float:
	var start := maxf(hob, 0.0)
	if surface and nuclear:
		start = 0.0
	elif not nuclear:
		start = maxf(hob, 0.0) + r_fb_max * 0.5
	var target := head_center_final()
	var rk := float(a("rise_k", 0.0))
	if rk > 0.0:
		# buoyant thermal from a conventional charge: z ~ k sqrt(t) (Church 1969 TNT analogues)
		var te := maxf(t - float(a("rise_delay", 0.0)), 0.0)
		return minf(start + rk * sqrt(te), target + cap_half * 0.3)
	var t_rise := t
	if surface and nuclear:
		t_rise = maxf(t - 0.8 * t_fb_max, 0.0)
	var f := rise_norm(t_rise)
	var y := lerpf(start, target, f)
	# overshoot and settling for megaton clouds (research A5.3)
	var ov := float(a("overshoot", 0.0 if w_kt < 200.0 else 0.06))
	if ov > 0.0:
		y += target * ov * exp(-pow((t - 2.0 * rise_tau) / rise_tau, 2.0))
	return y


## Head radius / half-thickness (x, y) and the "current fireball" radius it grows from (z).
func _head_rh(t: float) -> Vector3:
	var x := t / maxf(t_stab, 1.0)
	var r_now := r_fb_max
	if nuclear:
		# the cloud grows OUT of the ball: start inside it so the shell never swallows the fireball
		r_now = minf(BlastPhysics.fireball_radius(w_kt, t, surface or hob < fb_formula_max) * fb_scale, r_fb_max) * 0.9
	else:
		r_now = r_fb_max * 0.9
	var g := clampf(pow(x, 0.8), 0.0, 1.0)
	var r := lerpf(r_now, cap_r, g)
	if x > 1.0:
		r *= 1.0 + float(a("late_spread", 0.12)) * minf(x - 1.0, 3.0)
	if art.has("cap_d_keys"):
		r = maxf(r_now, _keys_log(art["cap_d_keys"], t) * 0.5)
	var asp := float(a("cap_aspect_max", 0.75))
	if art.has("cap_aspect_keys"):
		asp = _keys_log(art["cap_aspect_keys"], t)
	var h_final := minf(cap_half, cap_r * asp)
	var h := lerpf(r_now * 0.95, h_final, g)
	if art.has("cap_d_keys"):
		h = minf(h, r * asp)
	return Vector3(r, h, r_now)


## One centre for the fireball, the head, the stem top, rings, ice caps and the camera framing:
## the tanh rise, blended into the measured cloud-top keyframes after the fireball phase.
func head_center_eff(t: float) -> float:
	var y := head_center_y(t)
	if art.has("top_keys") and not is_column_kind():
		var k0 := float(art["top_keys"][0][0])
		if t > 0.5 * k0:
			var h := _head_rh(t).y
			var yk := maxf(_keys_log(art["top_keys"], t) - h, y * 0.5)
			y = lerpf(y, yk, smoothstep(0.5 * k0, k0, t))
	return y


## Returns {center_y, radius, half, torus, density, roll, col_mix, heat_temp, heat_glow}
func head_state(t: float) -> Dictionary:
	var st := {"center_y": -1e6, "radius": 0.0, "half": 1.0, "torus": 0.0, "density": 0.0, "roll": 0.0,
		"col_mix": 0.0, "heat_temp": 0.0, "heat_glow": 0.0}
	if t <= 0.0:
		return st
	if is_column_kind():
		return _column_head(t, st)
	var x := t / maxf(t_stab, 1.0)
	var appear := 0.0
	if nuclear:
		# the cooling ball turns into the cloud head between ~4 and ~18 t2 (Tsar: 20-90 s)
		appear = clampf((t / t2 - 4.0) / 14.0, 0.0, 1.0)
		if art.has("head_appear_s"):
			var aw: Array = art["head_appear_s"]
			appear = clampf((t - float(aw[0])) / maxf(float(aw[1]) - float(aw[0]), 0.1), 0.0, 1.0)
	else:
		var dur := conventional_fb_duration()
		appear = clampf((t - dur * float(a("head_appear_rel", 0.25))) / maxf(dur * 0.6, 0.05), 0.0, 1.0)
	# lateral growth: power law in time (King: ~3.4 km at 60 s of a 13.5 km final cap),
	# or the measured cap diameters (dossier keyframes)
	var rh := _head_rh(t)
	var r := rh.x
	var h := rh.y
	if nuclear:
		# while the ball is still opaque the cloud IS the ball: the head may not balloon into a
		# translucent shell around it (cycle 3: a grey blotchy 'egg' around Little Boy / King at
		# 5-20 s). It grows to its own size as the fireball fades.
		var fsb := fireball_state(t)
		var fo := clampf(float(fsb["opacity"]) * 1.4, 0.0, 1.0)
		var rb := maxf(float(fsb["radius"]), rh.z) * 1.04
		r = lerpf(r, minf(r, rb), fo)
		h = lerpf(h, minf(h, rb * float(fsb["squash"])), fo)
	st["center_y"] = head_center_eff(t)
	st["radius"] = r
	st["half"] = h
	# vortex roll-up: by default complete at ~4 % of t_stab (a rolling torus by ~20 s for megatons)
	var tor := float(a("torus", 1.0))
	if nuclear:
		# a nuclear cap that rolls up at all is a vortex ring: partial values (B61-12 0.5, Little Boy
		# 0.7) left a lumpy ball halfway between the ellipsoid and the toroid (r1 review: 'pompom',
		# 'round cauliflower ball'); the shape follows 1 - (1 - torus)^2 (0.5 -> 0.75, 0.7 -> 0.91)
		tor = 1.0 - (1.0 - clampf(tor, 0.0, 1.0)) * (1.0 - clampf(tor, 0.0, 1.0))
	st["torus"] = clampf((x - float(a("torus_x0", 0.008))) / float(a("torus_dx", 0.03)), 0.0, 1.0) * tor
	st["density"] = appear * art_at("head_density", t, 1.0) * (1.0 - clampf((x - float(a("dissipate_at", 6.0))) / 3.0, 0.0, 0.85))
	st["roll"] = float(a("roll", 2.2)) * (1.0 - exp(-x / 0.25))
	st["col_mix"] = clampf((x - 0.04) / float(a("whiten_time", 0.5)), 0.0, 1.0)
	if art.has("whiten_start_s"):
		st["col_mix"] = clampf((t - float(art["whiten_start_s"])) / maxf(float(a("whiten_time", 0.5)) * t_stab, 0.1), 0.0, 1.0)
	if nuclear and kind != Kind.NUCLEAR_UNDERWATER and kind != Kind.NUCLEAR_BURIED:
		# the vortex core stays incandescent longer than the fireball surface (absolute time scale)
		var tt := BlastPhysics.fireball_temperature(w_kt, t, surface)
		var cool := float(a("core_cool_s", 2.5 * pow(w_kt, 0.35)))
		var core_t := lerpf(2300.0, 950.0, smoothstep(0.0, 1.0, t / cool))
		var fo := float(fireball_state(t)["opacity"])
		var tc := maxf(lerpf(core_t, tt, clampf(fo, 0.0, 1.0)), core_t)
		st["heat_temp"] = tc
		st["heat_glow"] = emission_scale * 0.9 * clampf((tc - 950.0) / 500.0, 0.0, 1.0) * float(a("core_glow", 0.7))
	elif not nuclear and kind != Kind.CONVENTIONAL_BURIED:
		var fs := fireball_state(t)
		st["heat_temp"] = maxf(float(fs["temp"]), 900.0)
		# no glowing core before the fuel burns (thermobaric aerosol: temp 0)
		st["heat_glow"] = emission_scale * 0.4 * float(fs["opacity"]) * smoothstep(1000.0, 1400.0, float(fs["temp"]))
	return st


# ------------------------------------------------------------------ stem

## Returns {bottom, top, radius, density, flare, waist, hollow, rise}
func stem_state(t: float) -> Dictionary:
	var st := {"bottom": 0.0, "top": 0.0, "radius": 0.0, "density": 0.0, "flare": 2.0, "waist": 0.25, "hollow": 0.0, "rise": 0.0}
	if t <= 0.0:
		return st
	if is_column_kind():
		return _column_stem(t, st)
	var dens := art_at("stem_density", t, 0.9 if (surface or dusty) else 0.35)
	if dens <= 0.0:
		return _trail_stem(t, st)
	var hs := head_state(t)
	var head_bottom: float = float(hs["center_y"]) - float(hs["half"]) * 0.5
	var t_start := float(a("stem_delay", 0.0))
	if t_start <= 0.0:
		if surface or dusty:
			t_start = t_fb_max * 0.5
		else:
			# dust starts rising after the shock reflects from the ground
			t_start = BlastPhysics.arrival_time(w_kt, maxf(hob, 1.0), false, conventional) + t_fb_max
	var v := float(a("stem_speed_rel", 0.75))
	var avg_speed := head_center_final() / maxf(t_stab * 0.35, 1.0)
	var rising := (t - t_start) * avg_speed * v + r_fb_max * 0.3
	var connected := float(hs["center_y"]) + float(hs["half"]) * 0.2
	var top := minf(connected, rising)
	var dust_ramp := clampf((t - t_start) / maxf(t_fb_max * 2.0, 0.5), 0.0, 1.0)
	var fade_late := 1.0 - clampf((t / t_stab - 2.0) / 3.0, 0.0, 0.8)
	# wake chimney: the rising fireball/torus drags a thin column of smoke and condensed debris behind
	# it right from the start, so the cap is never a free-floating ball; the ground dust climbs it later
	var wake := float(a("stem_wake", 0.45))
	var detached := bool(a("stem_detached", false))
	if detached:
		top = minf(rising, head_bottom * float(a("stem_detached_frac", 0.6)))
		wake = 0.0
	var wake_bottom := maxf(hob - r_fb_max * 0.4, 0.0)
	var wake_on := wake > 0.0 and connected > wake_bottom + r_fb_max * 0.5
	if t < t_start and not wake_on:
		return st
	if wake_on:
		top = connected
	var rx := clampf(t / maxf(t_stab * 0.4, 1.0), 0.0, 1.0)
	st["bottom"] = -5.0
	st["top"] = maxf(top, 0.0)
	st["radius"] = minf(lerpf(maxf(r_fb_max * 0.35, stem_r * 0.35), stem_r, sqrt(rx)),
		float(hs["radius"]) * art_at("stem_cap_ratio", t, 0.3))
	st["density"] = dens * fade_late * (1.0 if wake_on else dust_ramp)
	if art.has("stem_fade_s"):
		# v2 (c1: Trinity's stem vanished by 420 s and left an isolated cumulus): the stem disperses
		# (wider, thinner) but never disappears while the cloud is in view (task 5.4)
		var sf: Array = art["stem_fade_s"]
		var fk := smoothstep(float(sf[0]), float(sf[1]), t)
		st["density"] = float(st["density"]) * lerpf(1.0, float(a("stem_fade_floor", 0.3)), fk)
		st["radius"] = float(st["radius"]) * (1.0 + 0.35 * fk)
	st["front"] = maxf(rising, 0.0) if t >= t_start else -1.0e4
	st["wake_bottom"] = wake_bottom
	var window: Array = art.get("wake_ramp_s", [])
	var start := float(window[0]) if window.size() >= 2 else t_fb_max
	var span := float(window[1]) - start if window.size() >= 2 else maxf(t_fb_max * 4.0, 0.5)
	st["wake"] = art_at("stem_wake", t, wake) * clampf((t - start) / maxf(span, 0.05), 0.0, 1.0) if wake_on else 0.0
	st["dust_ramp"] = dust_ramp
	st["flare"] = art_at("stem_flare", t, 1.6 if (surface or dusty) else 1.3)
	st["waist"] = art_at("stem_waist", t, 0.3)
	st["rise"] = avg_speed * 0.4
	return st


## A ground-coupled cloud without a stem of its own (MOAB-type HE thermals, stem_density 0) still
## leaves a dirty trail: dust and smoke dragged up behind the thermal once it lifts off the ground,
## thin and ragged, widening and thinning with time (c1 review: free cumulus over clean ground).
func _trail_stem(t: float, st: Dictionary) -> Dictionary:
	var amt := float(a("trail", 0.14 if (surface or dusty) else 0.0))
	if amt <= 0.0:
		return st
	var hs := head_state(t)
	var hr: float = hs["radius"]
	var hh: float = hs["half"]
	if hr <= 0.0 or float(hs["density"]) < 0.01:
		return st
	var hc: float = hs["center_y"]
	# only once the head has lifted off the ground (before that the cloud stands on its own foot)
	var lift := smoothstep(0.0, hh * 0.8, hc - hh)
	if lift <= 0.0:
		return st
	var decay := 1.0 - 0.6 * smoothstep(t_stab * 0.5, t_stab * 2.5, t)
	st["bottom"] = -5.0
	st["top"] = hc
	st["radius"] = hr * float(a("trail_radius_rel", 0.33)) * (1.0 + 0.4 * smoothstep(0.0, t_stab * 2.0, t))
	st["density"] = amt * lift * decay * float(hs["density"])
	st["front"] = hc
	st["wake_bottom"] = 0.0
	st["wake"] = 0.0
	st["dust_ramp"] = 1.0
	st["flare"] = float(a("stem_flare", 2.0))
	st["waist"] = 0.15
	st["rise"] = hr * 0.02
	return st


# ------------------------------------------------------------------ ground skirt / dust

## Returns {radius, height, density, inner}
func skirt_state(t: float, shock_r: float) -> Dictionary:
	var st := {"radius": 0.0, "height": 0.0, "density": 0.0, "inner": 0.0}
	if is_column_kind():
		return _base_surge(t, st)
	var amt := float(a("skirt", 1.0 if (surface or dusty) else 0.25))
	if t <= 0.0 or amt <= 0.0:
		return st
	# 3-psi ground range at the actual burst height (v1 used the optimum-height envelope; blast yield,
	# blast_yield()), precomputed in _derive() as skirt_r3
	var rmax := float(art["skirt_max_r"]) if art.has("skirt_max_r") else skirt_r3 * 0.9
	var r := minf(shock_r, rmax)
	if r <= 0.0:
		return st
	var t_hit := BlastPhysics.arrival_time(w_kt, maxf(hob, 1.0), false, conventional)
	if not bool(a("skirt_early", false)):
		t_hit = maxf(t_hit, t_fb_max * 0.5)
	if t < t_hit:
		return st
	var grow := clampf(r / maxf(rmax, 1.0), 0.0, 1.0)
	st["radius"] = r + minf(t - t_hit, 40.0) * 1.0
	var hk := 1.0 if (surface or dusty) else 0.45
	st["height"] = maxf(r * 0.05, r_fb_max * 0.1) * float(a("skirt_height", 1.0)) * hk * (0.55 + 0.45 * grow) + minf(t, 6.0) * 0.6
	var fade := 1.0 - smoothstep(0.3 * t_stab, 1.6 * t_stab, t)
	if art.has("skirt_fade_s"):
		var kf: Array = art["skirt_fade_s"]
		fade = 1.0 - smoothstep(float(kf[0]), float(kf[1]), t)
	st["density"] = amt * fade * clampf((t - t_hit) / maxf(t_fb_max, 0.2), 0.0, 1.0)
	st["inner"] = 0.0
	return st


# ------------------------------------------------------------------ shock wave

## Ground range of the shock front at time t (m).
func shock_ground_radius(t: float, table: PackedFloat64Array) -> float:
	# table: arrival times at radii R_k = 10 * 1.06^k (built by explosion.gd)
	if t <= 0.0:
		return 0.0
	var n := table.size()
	for k in n:
		if table[k] >= t:
			if k == 0:
				return 10.0 * t / maxf(table[0], 1e-6)
			var r0 := 10.0 * pow(1.06, k - 1)
			var r1 := 10.0 * pow(1.06, k)
			var f := (t - table[k - 1]) / maxf(table[k] - table[k - 1], 1e-9)
			var slant := lerpf(r0, r1, f)
			var h := maxf(hob, 0.0)
			return sqrt(maxf(slant * slant - h * h, 0.0))
	return 10.0 * pow(1.06, n - 1)


func build_arrival_table() -> PackedFloat64Array:
	# DNA time of arrival on the slant radii 10 * 1.06^k
	var tbl := PackedFloat64Array()
	var r := 10.0
	while r < 420000.0:
		tbl.append(BlastPhysics.arrival_time(w_kt, r, surface, conventional))
		r *= 1.06
	return tbl


# ------------------------------------------------------------------ physics v2 helpers (pure in t)
# Coupled-yield rule: every AIR-BLAST helper below uses blast_yield() (buried bursts couple ~8 % and
# underwater bursts ~30 % of the yield into the air blast; full yield otherwise). Thermal, fireball,
# cloud, crater and base-surge helpers keep the full yield w_kt (their sources scale with the total yield).

## Blast precursor at age t (BlastPhysics.precursor_state): {strength, main_r, front_r, lead, height};
## strength 0 for HE, ideal ground (water) or burst heights/pressures outside G&D s3.79-3.85.
func precursor_state(t: float) -> Dictionary:
	if not nuclear or hob <= 0.0:
		return {"strength": 0.0, "main_r": 0.0, "front_r": 0.0, "lead": 0.0, "height": 0.0}
	return BlastPhysics.precursor_state(blast_yield(), hob, t, ground_nonideal)


## Triple point at age t: Vector2(ground range, height) in metres of the point where the Mach stem meets the
## blast front, on that front (BlastPhysics.triple_point). While the reflection is regular: Vector2(foot
## range, 0). Nuclear bursts at or below the ground (surface, tower base, buried, underwater: hob <= 0):
## Vector2(0, x_foot), the top of the hemispherical front, the same sentinel as BlastPhysics (review cycle 4
## #2: c3 returned Vector2.ZERO). HE bombs: Vector2.ZERO (no Mach-stem model for HE charges).
func triple_point(t: float) -> Vector2:
	if not nuclear:
		return Vector2.ZERO
	return BlastPhysics.triple_point(blast_yield(), hob, t)


## Mach stem at age t: Vector3(x_foot, x_T, H_T) in metres (BlastPhysics.mach_stem): draw the stem from the
## foot (x_foot, 0) to the triple point (x_T, H_T) on the blast front of blast_front(t) (for Hc >= 1 the
## incident sphere of radius BlastPhysics.incident_shock_radius(blast_yield(), t) around (0, hob)). Nuclear
## hob <= 0: Vector3(x_foot, 0, x_foot), the whole hemispherical front is the stem (review cycle 4 #2: c3
## returned Vector3.ZERO). HE bombs: Vector3.ZERO.
func mach_stem(t: float) -> Vector3:
	if not nuclear:
		return Vector3.ZERO
	return BlastPhysics.mach_stem(blast_yield(), hob, t)


## Blast front at age t: Vector3(x_foot, z_c, R) in metres (BlastPhysics.blast_front): the foot range and the
## circle (centre (0, z_c) above ground zero, radius R) the triple point of mach_stem(t) lies on; nuclear
## hob <= 0: (x_foot, 0, x_foot). HE bombs: Vector3.ZERO. Review cycle 4 (new).
func blast_front(t: float) -> Vector3:
	if not nuclear:
		return Vector3.ZERO
	return BlastPhysics.blast_front(blast_yield(), hob, t)


## Ground reflection regime at ground range r: BlastPhysics.REG_REGULAR or REG_MACH.
func reflection_regime(r: float) -> int:
	return BlastPhysics.reflection_regime(blast_yield(), maxf(hob, 0.0), r)


## Radial ground wind (m/s, + outward) at ground range r and age t: BlastPhysics.wind_at with the blast
## yield (blast_yield()), this burst's height (buried / underwater: 0) and ground; HE: the Kingery-Bulmash
## peak with the TM 5-1300 Figs 2-15/2-16 positive and negative phases and the same reverse/feeble cycle
## (BlastPhysics.wind_params_he; review cycle 4 #3: c3 used the v1 HE curve, so the net wind near an HE
## charge was inward). HE: 0 before the arrival. Stateless and thread-safe (review cycle 4 #6: the c3 HE
## memo _he_wind_r / _he_wind_prm is gone; wind_params_he costs a few us now that the KB peak needs no
## bisection). For many rings per frame, cache BlastPhysics.wind_params(_he) per ring and call
## BlastPhysics.wind_from_params. The afterwind is separate: afterwind_at.
func wind_at(r: float, t: float) -> float:
	var wb := blast_yield()
	if nuclear:
		return BlastPhysics.wind_at(wb, maxf(hob, 0.0), r, t, ground_nonideal)
	if t <= BlastPhysics.arrival_time(wb, sqrt(r * r + hob * hob), true, true):
		return 0.0
	return BlastPhysics.wind_from_params(BlastPhysics.wind_params_he(wb, r, hob), t)


## Afterwind (m/s, <= 0: toward ground zero) at ground range r and age t, after the blast-wind cycle there:
## BlastPhysics.afterwind_from_cloud with this profile's cloud (cloud_top, rise_tau, stem_r: the art-tuned
## values the volume renderer draws) and the onset BlastPhysics.afterwind_onset (arrival + wind_end_time
## with this profile's ground_nonideal, the same wind cycle as wind_at; review cycle 4 #7c: c3 took the
## onset from the ideal-ground cycle; ~20 us, cache it per ring for many rings). UNVERIFIED magnitudes (see
## BlastPhysics.afterwind_at). 0 for HE bombs and buried / underwater bursts. Ground dust, smoke and
## vegetation: wind_at(r, t) + afterwind_at(r, t) (review cycle 3).
func afterwind_at(r: float, t: float) -> float:
	if not nuclear or kind == Kind.NUCLEAR_BURIED or kind == Kind.NUCLEAR_UNDERWATER:
		return 0.0
	var wb := blast_yield()
	var h := maxf(hob, 0.0)
	return BlastPhysics.afterwind_from_cloud(r, t, BlastPhysics.afterwind_onset(wb, h, r, ground_nonideal), cloud_top, rise_tau, stem_r, h)


## Radiant exposure (cal/cm^2) on the ground at ground range r (m) from this burst, with its real burst
## height and thermal partition: BlastPhysics.thermal_fluence_at(w_kt, r, max(hob, 0), humidity); humidity
## < 0 = Game.humidity. 0 for conventional (HE) bombs and for buried / underwater bursts (no thermal pulse
## reaches the ground). Review cycle 2 hand-over: the drop-in replacement for the v1-signature
## BlastPhysics.thermal_fluence(w, slant, humidity) in explosion.gd (q_obs, _fluence_radius),
## terminal_menu.gd and range_objects.gd, which assumes an air burst at 200 W^0.4 ft with partition 0.35
## (2-10x too high at the bunkers of the surface bursts; docs/v2/PHYSICS_V2.md 6).
func thermal_fluence_at(r: float, humidity := -1.0) -> float:
	if not nuclear or kind == Kind.NUCLEAR_BURIED or kind == Kind.NUCLEAR_UNDERWATER:
		return 0.0
	var hum: float = Game.humidity if humidity < 0.0 else humidity
	return BlastPhysics.thermal_fluence_at(w_kt, maxf(r, 0.0), maxf(hob, 0.0), hum)


## thermal_fluence_at for a target on the ground at slant distance d (m) from the burst point (ground range
## sqrt(d^2 - hob^2)); for callers that measure the slant distance, like the v1 thermal_fluence.
func thermal_fluence_slant(d: float, humidity := -1.0) -> float:
	var h := maxf(hob, 0.0)
	return thermal_fluence_at(sqrt(maxf(d * d - h * h, 0.0)), humidity)


## Base surge outer radius / height (m) at age t from BlastPhysics (BAKER scaling) for underwater and
## buried nuclear bursts; 0 otherwise. The drawn surge uses the art keys (surge_*) in _base_surge.
func base_surge_physics(t: float) -> Vector2:
	if kind == Kind.NUCLEAR_UNDERWATER:
		return Vector2(BlastPhysics.base_surge_radius(w_kt, t), BlastPhysics.base_surge_height(w_kt, t))
	if kind == Kind.NUCLEAR_BURIED:
		return Vector2(BlastPhysics.base_surge_radius(w_kt, t, true), BlastPhysics.base_surge_height(w_kt, t, true))
	return Vector2.ZERO


# ------------------------------------------------------------------ columns (buried / underwater)

func is_column_kind() -> bool:
	return kind in [Kind.CONVENTIONAL_BURIED, Kind.NUCLEAR_BURIED, Kind.NUCLEAR_UNDERWATER] or art.has("col_height")


## Height of the ejecta / water column at time t: fast rise, then (optionally) collapse.
func column_height(t: float) -> float:
	if art.has("col_top_keys"):
		return _keys_lin(art["col_top_keys"], t)
	var hmax := float(a("col_height", 100.0))
	var t0 := float(a("col_delay", 0.05))
	var tr := float(a("col_rise", 2.0))
	if t < t0:
		return 0.0
	var x := (t - t0) / tr
	var h := hmax * (1.0 - exp(-3.0 * x)) / (1.0 - exp(-3.0))
	h = minf(h, hmax * (1.0 + 0.04 * maxf(x - 1.0, 0.0)))
	var tf := float(a("col_fall", 0.0))
	if tf > 0.0 and t > tf:
		var y := (t - tf) / float(a("col_fall_time", 6.0))
		h *= clampf(1.0 - 0.75 * y * y, 0.25, 1.0)
	return h


## Column height without the collapse: the cloud keeps the height the ejecta reached.
func column_peak(t: float) -> float:
	if art.has("col_top_keys"):
		return _keys_lin(art["col_top_keys"], t)
	var hmax := float(a("col_height", 100.0))
	var t0 := float(a("col_delay", 0.05))
	if t < t0:
		return 0.0
	var x := (t - t0) / float(a("col_rise", 2.0))
	return minf(hmax * (1.0 - exp(-3.0 * x)) / (1.0 - exp(-3.0)), hmax * (1.0 + 0.04 * maxf(x - 1.0, 0.0)))


## Crown -> trail window of a column burst (s): [start, end]. The ejecta crown / water column
## collapses (col_fall) or fades (col_fade), in that order of priority; a column that does neither
## (Sedan: the dust column is the cloud) keeps its crown for good ([1e9, 1e9]).
func column_crown_window() -> Vector2:
	var tf := float(a("col_fall", 0.0))
	if tf > 0.0:
		return Vector2(tf, tf + float(a("col_fall_time", 6.0)) * 2.0)
	var fade_at := float(a("col_fade", 1e9))
	if fade_at < 1e8:
		return Vector2(fade_at, fade_at * 2.0)
	return Vector2(1e9, 1e9)


## Weight of the ejecta crown in the column (1 = crown with jets, 0 = dispersing trail column).
func column_crown_weight(t: float) -> float:
	var w := column_crown_window()
	if w.x >= 1e8:
		return 1.0
	return 1.0 - smoothstep(w.x, w.y, t)


func _column_stem(t: float, st: Dictionary) -> Dictionary:
	var h := column_height(t)
	if h <= 1.0:
		return st
	var r := float(a("col_radius", 20.0))
	var spread := 1.0 + float(a("col_spread", 0.3)) * clampf(t / maxf(float(a("col_rise", 2.0)) * 4.0, 0.1), 0.0, 2.0)
	var dens := float(a("col_density", 1.0))
	var tf := float(a("col_fall", 0.0))
	if tf > 0.0 and t > tf:
		dens *= clampf(1.0 - (t - tf) / (float(a("col_fall_time", 6.0)) * 2.0), 0.0, 1.0)
	var fade_at := float(a("col_fade", 1e9))
	if t > fade_at:
		dens *= clampf(1.0 - (t - fade_at) / maxf(fade_at, 1.0), 0.0, 1.0)
	# v2 (c1 review, task 5.4: no floating-ball endings): once the crown has fallen back / faded, the
	# column does not vanish under a free-floating puff. It turns into a dispersing dust / smoke trail
	# from the ground into the rising cloud: the jets die, the fan narrows, the top climbs into the
	# head, the column widens as it disperses and thins slowly (fall-out veil, dirty trail).
	var g := column_crown_weight(t)
	var top := h
	var rad := r * spread
	var top_flare := 0.0
	if g < 1.0:
		var win := column_crown_window()
		var hs := _column_head(t, {"center_y": -1e6, "radius": 0.0, "half": 1.0, "torus": 0.0, "density": 0.0,
			"roll": 0.0, "col_mix": 0.0, "heat_temp": 0.0, "heat_glow": 0.0})
		var head_ok := float(hs["radius"]) > 0.0 and float(hs["density"]) > 0.005
		var trail_top := float(hs["center_y"]) if head_ok else column_peak(t)
		var trail_r := maxf(r * spread, float(hs["radius"]) * 0.42 if head_ok else 0.0)
		# trail density relative to col_density: HE smoke/dust 0.3, dust columns 0.45, water mist 0.15
		var tr_def := 0.3 if conventional else (0.15 if kind == Kind.NUCLEAR_UNDERWATER else 0.45)
		var life := float(a("trail_life_s", maxf(float(a("cap_fade", 60.0)) * 1.5, 60.0) if conventional else 300.0))
		var trail := float(a("col_trail", tr_def)) * float(a("col_density", 1.0))
		trail *= 1.0 - 0.7 * smoothstep(win.y, win.y + life, t)
		# and it goes with its cloud: no lone pillar once the cap has dispersed
		var cf := float(a("cap_fade", 1e9))
		if t > cf:
			trail *= clampf(1.0 - (t - cf) / maxf(cf * 2.0, 1.0), 0.0, 1.0)
		# disperses: the trail widens by ~60 % over its life
		trail_r *= 1.0 + 0.6 * smoothstep(win.x, win.y + life, t)
		# the trail reaches up into its cloud early in the morph (a linear blend left the trail top
		# under a cloud still hovering above the falling crown: a gap at night, a floating ball)
		top = maxf(lerpf(trail_top, h, g), lerpf(trail_top, h, g * g))
		rad = lerpf(trail_r, r * spread, g)
		dens = maxf(dens, trail * (1.0 - g))
		top_flare = 0.8 * (1.0 - g)
	st["bottom"] = -5.0
	st["top"] = top
	st["radius"] = rad
	st["density"] = dens
	st["crown"] = g
	st["top_flare"] = top_flare
	st["flare"] = lerpf(maxf(minf(float(a("col_flare", 1.5)), 2.0), 1.3), float(a("col_flare", 1.5)), g)
	st["waist"] = lerpf(0.1, float(a("col_waist", -0.2)), g)
	st["hollow"] = float(a("col_wall", 0.0)) * g
	st["rise"] = h / maxf(float(a("col_rise", 2.0)), 0.5) * 0.3
	return st


func _column_head(t: float, st: Dictionary) -> Dictionary:
	var h := column_peak(t)
	if h <= 1.0:
		return st
	var cap := float(a("col_cap_r", float(a("col_radius", 20.0)) * 1.6))
	var grow := clampf(h / maxf(float(a("col_height", 100.0)), 1.0), 0.0, 1.0)
	var late := sqrt(clampf((t - float(a("col_rise", 2.0))) / maxf(float(a("cap_grow_time", 20.0)), 1.0), 0.0, 1.0))
	var r := cap * (0.35 + 0.65 * grow) * (1.0 + float(a("cap_late_grow", 0.6)) * late)
	var rise_extra := float(a("cap_rise", 0.0)) * late
	# the cloud keeps the height the ejecta reached (it does not sink with the collapsing column)
	st["center_y"] = h * float(a("cap_center_k", 0.92)) + rise_extra
	st["radius"] = r
	st["half"] = r * float(a("cap_aspect", 0.55))
	st["torus"] = float(a("torus", 0.0)) * late
	var app0 := float(a("cap_appear", 0.0))
	if app0 > 0.0:
		r = lerpf(float(a("col_radius", 20.0)) * 1.1, r, smoothstep(0.0, 1.0, (t - float(a("col_delay", 0.05))) / app0))
		st["radius"] = r
		st["half"] = r * float(a("cap_aspect", 0.55))
	var dens := float(a("head_density", 1.0)) * clampf(grow * 1.5, 0.0, 1.0)
	# the puff dilutes as it entrains air while growing
	dens *= clampf(pow(1.0 / (1.0 + float(a("cap_late_grow", 0.6)) * late), 1.2), 0.3, 1.0)
	var app := float(a("cap_appear", 0.0))
	if app > 0.0:
		# smoke/dust condenses out of the crown instead of popping in as a ball
		dens *= smoothstep(0.0, 1.0, (t - float(a("col_delay", 0.05))) / app)
	var fade_at := float(a("cap_fade", 1e9))
	if t > fade_at:
		dens *= clampf(1.0 - (t - fade_at) / maxf(fade_at, 1.0), 0.05, 1.0)
	st["density"] = dens
	st["roll"] = float(a("roll", 0.6)) * late
	st["col_mix"] = clampf(t / maxf(float(a("whiten_s", 60.0)), 1.0), 0.0, 1.0)
	st["heat_temp"] = 0.0
	st["heat_glow"] = 0.0
	var vent := float(a("vent_glow", 0.0))
	if vent > 0.0:
		var fs := fireball_state(t)
		st["heat_temp"] = maxf(float(fs["temp"]), 900.0)
		st["heat_glow"] = emission_scale * 0.3 * float(fs["opacity"])
	# A cloud its dust column runs up through (Sedan) is the column's spreading top: a flatter crown
	# (the column's own top fade carries the outline above it), no round dome. The top comes down by
	# col_through_flat x half, the underside stays (was a shader-only squash in r1: the rendered top
	# sat 0.2 half under head_state's, review r1).
	var flat := float(a("col_through_flat", 0.2))
	if flat > 0.0 and float(st["radius"]) > 0.0:
		var cy: float = st["center_y"]
		var hh: float = st["half"]
		var thr := smoothstep(cy, cy + 0.5 * hh, _column_top(t, cy))
		if thr > 0.0:
			st["half"] = hh * (1.0 - 0.5 * flat * thr)
			st["center_y"] = cy - 0.5 * flat * thr * hh
	return st


## Top of the column at t for a head centred at head_cy (the column_stem rule without the head).
func _column_top(t: float, head_cy: float) -> float:
	var h := column_height(t)
	if h <= 1.0:
		return 0.0
	var g := column_crown_weight(t)
	if g >= 1.0:
		return h
	return maxf(lerpf(head_cy, h, g), lerpf(head_cy, h, g * g))


func _base_surge(t: float, st: Dictionary) -> Dictionary:
	var t0 := float(a("surge_start", 1e9))
	if t < t0:
		return st
	var tau := float(a("surge_tau", 60.0))
	var rmax := float(a("surge_r", 1000.0))
	var x := t - t0
	var r := rmax * (1.0 - exp(-x / tau)) + float(a("col_radius", 20.0))
	# v2 (c1: the Tallboy surge vanished between 15 and 30 s): the rolling surge dies after ~4-8 tau,
	# but its dust does not disappear: it settles slowly as a thin, growing haze layer (fall time of
	# fine dust: minutes), so ground zero is never suddenly clean
	var haze_life := float(a("surge_haze_s", maxf(tau * 25.0, 60.0)))
	var settle := clampf((x - tau * 4.0) / (tau * 4.0), 0.0, 1.0)
	st["radius"] = r * (1.0 + 0.25 * smoothstep(tau * 4.0, tau * 4.0 + haze_life, x))
	st["height"] = lerpf(float(a("surge_h0", 50.0)), float(a("surge_h1", 150.0)), clampf(x / (tau * 3.0), 0.0, 1.0)) * (1.0 + 0.6 * settle)
	var main := clampf(1.0 - (x - tau * 4.0) / (tau * 4.0), 0.0, 1.0)
	var haze := float(a("surge_haze", 0.3)) * exp(-maxf(x - tau * 4.0, 0.0) / haze_life)
	st["density"] = float(a("surge_density", 0.9)) * clampf(x / 3.0, 0.0, 1.0) * maxf(main, haze)
	st["inner"] = float(a("surge_inner", 0.0)) * clampf(x / (tau * 2.0), 0.0, 1.0)
	return st


## Ground heave (Sedan dome, camouflet bulge): Vector4(radius, height, 0, 0) for g_dome.
func dome_state(t: float) -> Vector4:
	var dr := float(a("dome_r", 0.0))
	if dr <= 0.0 or t <= 0.0:
		return Vector4.ZERO
	var dh := float(a("dome_h", 0.0))
	var trise := float(a("dome_time", 1.0))
	var tburst := float(a("dome_burst", trise))
	var x := clampf(t / trise, 0.0, 1.0)
	var h := dh * pow(x, 1.7)
	if t > tburst:
		h *= clampf(1.0 - (t - tburst) / 0.4, 0.0, 1.0)
	return Vector4(dr, h, 0, 0)


# ------------------------------------------------------------------ megaton condensation features

## Up to 4 condensation rings around the stem: Array of Vector4(y, radius, thickness, opacity).
func rings_state(t: float) -> Array[Vector4]:
	var out: Array[Vector4] = [Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO]
	var hum := clampf((Game.humidity - 0.3) / 0.5, 0.15, 1.0)
	if art.has("ring_list"):
		# explicit documented rings: [t_on, life, y, radius, half_thickness]
		var lst: Array = art["ring_list"]
		for i in mini(lst.size(), 4):
			var rg: Array = lst[i]
			var x0 := (t - float(rg[0])) / maxf(float(rg[1]), 1.0)
			if x0 < 0.0 or x0 > 1.6:
				continue
			var op0 := smoothstep(0.0, 0.12, x0) * (1.0 - smoothstep(0.7, 1.6, x0)) * maxf(hum, 0.6)
			var ry := float(rg[2]) + float(rg[2]) * 0.15 * x0
			var hsr := head_state(t)
			if float(hsr["density"]) > 0.05 and ry < float(hsr["center_y"]):
				ry = minf(ry, float(hsr["center_y"]) - float(hsr["half"]) - 2.0 * float(rg[4]))
			if rg.size() > 5:
				op0 *= float(rg[5])
			out[i] = Vector4(ry, float(rg[3]) * (1.0 + 0.25 * x0), float(rg[4]), op0)
		return out
	var n := int(a("rings", 0))
	if n <= 0:
		return out
	var r_t0 := float(a("ring_t0", 0.03))
	var r_life := float(a("ring_life", 0.12))
	for i in mini(n, 4):
		var fr := 0.25 + 0.13 * i
		var t_on := t_stab * (r_t0 + 0.02 * i)
		var life := t_stab * r_life
		if t < t_on or t > t_on + life * 2.0:
			continue
		var x := (t - t_on) / life
		var op := smoothstep(0.0, 0.2, x) * (1.0 - smoothstep(0.8, 2.0, x)) * hum
		var y := cloud_top * fr * (0.6 + 0.4 * rise_norm(t))
		var ss := stem_state(t)
		var rr := maxf(float(ss["radius"]), stem_r * 0.5) * (2.2 + 0.4 * i) * (1.0 + 0.3 * x)
		out[i] = Vector4(y, rr, clampf(rr * 0.05, 60.0, 400.0), op)
	return out


## Ice cap / pileus shells. which = 0 (pileus over the head), 1 (second tier / bell skirt).
func ice_state(t: float, which: int) -> Vector4:
	var key := "ice_cap" if which == 0 else "tier2"
	var cfg: Dictionary = a(key, {})
	if cfg.is_empty():
		return Vector4.ZERO
	var t_on := float(cfg.get("t_on", 0.06)) * t_stab
	var dur := float(cfg.get("dur", 0.35)) * t_stab
	if t < t_on:
		return Vector4.ZERO
	var x := (t - t_on) / dur
	var op := smoothstep(0.0, 0.15, x) * (1.0 - smoothstep(0.7, 1.4, x)) * float(cfg.get("opacity", 0.8))
	if op <= 0.0:
		return Vector4.ZERO
	var hs := head_state(t)
	var top: float = float(hs["center_y"]) + float(hs["half"])
	if which == 0:
		var r: float = float(hs["radius"]) * float(cfg.get("r_rel", 1.1))
		var y: float = top + float(hs["half"]) * float(cfg.get("lift", 0.1)) - r * 0.25
		return Vector4(y, r, r * 0.3, op)
	var r2 := float(cfg.get("radius_m", cap_r * 1.4)) * clampf(0.3 + 0.7 * x, 0.0, 1.0)
	var y2 := cloud_top * float(cfg.get("height_rel", 0.7))
	return Vector4(y2, r2, float(cfg.get("half_m", 3000.0)), op)


## Yield driving the AIR blast: buried and underwater shots couple most energy into the ground/water.
func blast_yield() -> float:
	match kind:
		Kind.NUCLEAR_BURIED, Kind.CONVENTIONAL_BURIED:
			return w_kt * float(a("air_coupling", 0.08))
		Kind.NUCLEAR_UNDERWATER:
			return w_kt * float(a("air_coupling", 0.3))
	return w_kt


## Linear interpolation of [[t_s, value], ...] keyframes (clamped at the ends).
func _keys_lin(keys: Array, t: float) -> float:
	if keys.is_empty():
		return 0.0
	if t <= float(keys[0][0]):
		return float(keys[0][1])
	for i in range(1, keys.size()):
		var t1 := float(keys[i][0])
		if t <= t1:
			var t0 := float(keys[i - 1][0])
			return lerpf(float(keys[i - 1][1]), float(keys[i][1]), (t - t0) / maxf(t1 - t0, 1e-6))
	return float(keys[keys.size() - 1][1])


## Log-time interpolation of [[t_s, value], ...] keyframes (clamped at the ends).
func _keys_log(keys: Array, t: float) -> float:
	if keys.is_empty():
		return 0.0
	var tt := maxf(t, 0.001)
	if tt <= float(keys[0][0]):
		return float(keys[0][1]) * sqrt(tt / float(keys[0][0]))
	for i in range(1, keys.size()):
		var t1 := float(keys[i][0])
		if tt <= t1:
			var t0 := float(keys[i - 1][0])
			var f := (log(tt) - log(t0)) / maxf(log(t1) - log(t0), 1e-6)
			return lerpf(float(keys[i - 1][1]), float(keys[i][1]), f)
	return float(keys[keys.size() - 1][1])

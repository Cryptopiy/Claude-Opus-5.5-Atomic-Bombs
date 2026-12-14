class_name DamageZones
extends RefCounted
## Damage-zone rings for the video overlay, from the v2 physics (BlastPhysics *_at / *_hob functions,
## docs/v2/PHYSICS_V2.md section 12): overpressure rings (20 / 5 / 1 psi on the ground for the real
## burst height and the coupled blast yield), thermal rings from ONE fluence function
## (ExplosionProfile.thermal_fluence_at: real burst height, thermal partition, the humidity's
## visibility) with the newspaper-ignition threshold (G&D table 7.40) and a yield-dependent
## third-degree-burn threshold, the fireball (only where it touches the ground) and the crater. Each
## ring carries its ground radius and the age at which its effect happens there (the shock front on
## the ground; 80 % of the thermal energy delivered), so the overlay can light the rings
## up in the right order (the front clock: the rendered front, see front_time). Everything is a
## function of the bomb, ground zero and humidity: no state.
##
## Review c2 (#2): the c2 rings, the front label, the split distances and the countdown used the v1
## optimum-height envelope (radius_for_pressure / overpressure / arrival_time on the slant range).
## Review c2 (#9): the burn ring used the clear-air burn_radius while the paper ring used the
## fluence with humidity, so the Tsar's burn ring (75.8 km) lay outside its paper ring (59.5 km).

const C_FIREBALL := Color(1.0, 0.93, 0.72)
const C_CRATER := Color(0.82, 0.62, 0.42)
const C_P20 := Color(1.0, 0.28, 0.22)
const C_P5 := Color(1.0, 0.58, 0.18)
const C_P1 := Color(0.45, 0.82, 1.0)
const C_PAPER := Color(1.0, 0.86, 0.32)
const C_BURN := Color(1.0, 0.45, 0.62)
## nominal overpressure rings (psi)
const P_RINGS := [[20.0, "p20"], [5.0, "p5"], [1.0, "p1"]]
## Third-degree skin burns (bare skin, cal/cm^2) at the 35 kt, 1.4 Mt and 20 Mt columns: the longer
## pulse of a larger yield needs more energy, as for the ignition thresholds of G&D table 7.40.
## Sources: "roughly 8-10 cal/cm^2" for third-degree burns (Physics Today 36(3) 32, summarising
## Glasstone & Dolan), review c2 #9 "about 8-12 cal/cm^2". The three cells are UNVERIFIED against G&D's
## own burn table (not read); interpolated in ln W like ignition_threshold. For comparison the v2
## fluence at the clear-air BlastPhysics.burn_radius(w, 3) is 9.0 (20 kt), 12.3 (1 Mt) and
## 14.9 cal/cm^2 (20 Mt) (docs/v2/tmp/probe/probe1.log).
const BURN3 := [8.0, 10.0, 12.0]


## Ground range (m) for a slant radius R from a burst at height h (-1: never reaches the ground).
static func ground_range(slant: float, hob: float) -> float:
	var h := maxf(hob, 0.0)
	if slant <= h:
		return -1.0
	return sqrt(slant * slant - h * h)


# ------------------------------------------------------------------ v2 physics at a ground point

## Height of burst (m) the ground functions take: buried and underwater bursts at 0 (PHYSICS_V2 s12.5).
static func hob_of(prof: ExplosionProfile) -> float:
	return maxf(prof.hob, 0.0)


## Peak overpressure (psi) on the ground at ground range `ground`: BlastPhysics.overpressure_at with
## the coupled blast yield and the real burst height (HE: the v1 HE curve on the slant range).
static func overpressure(prof: ExplosionProfile, ground: float) -> float:
	return BlastPhysics.overpressure_at(prof.blast_yield(), maxf(ground, 0.0), hob_of(prof), prof.conventional)


## Ground range (m) of a peak overpressure p (psi): BlastPhysics.radius_for_pressure_at (0: never).
static func radius_for(prof: ExplosionProfile, p_psi: float) -> float:
	return BlastPhysics.radius_for_pressure_at(prof.blast_yield(), p_psi, hob_of(prof), prof.conventional)


## Shock arrival on the ground at ground range `ground` (s) by the v2 physics: arrival_time_hob (DNA with
## the Mach-region slant factor) for nuclear bursts; HE charges keep the v1 HE arrival on the slant range
## (the v2 physics has no HE arrival function; PHYSICS_V2 s12). Reported next to the front clock.
static func arrival_v2(prof: ExplosionProfile, ground: float) -> float:
	var h := hob_of(prof)
	if prof.conventional:
		return BlastPhysics.arrival_time(prof.w_kt, sqrt(ground * ground + h * h), prof.surface, true)
	return BlastPhysics.arrival_time_hob(prof.blast_yield(), maxf(ground, 0.0), h)


## The arrival table of the rendered shock front (ExplosionProfile.build_arrival_table, the one
## explosion.gd draws the dust wall with and the bunker hears), cached on the profile.
static func front_table(prof: ExplosionProfile) -> PackedFloat64Array:
	if not prof.has_meta("video_front_tbl"):
		prof.set_meta("video_front_tbl", prof.build_arrival_table())
	return prof.get_meta("video_front_tbl")


## Ground range (m) of the RENDERED shock front at age t (0 before it touches down): the renderer's
## own function, so the moving ring sits on the dust wall in the picture.
static func front_radius(prof: ExplosionProfile, t: float) -> float:
	if t <= 0.0:
		return 0.0
	return prof.shock_ground_radius(t, front_table(prof))


## Age (s) at which the RENDERED front reaches ground range `ground` (the inverse of front_radius).
## The front clock of the video: ring lighting, camera shake, the dust cut, the sound at a camera and
## the countdown all use it, so they coincide with the dust wall the renderer draws and with the
## bunker's own sound (explosion.gd t_shock_obs). The renderer still runs the v1 DNA arrival on the
## slant range; arrival_v2 (arrival_time_hob) is up to ~4 % earlier for Little Boy at 2 km and ~7 %
## for the Tsar at 20 km (docs/v2/VIDEO_TOOLS.md, "Physics"). When explosion.gd moves its front to
## ground_shock_radius_hob, this clock follows without a change here.
static func front_time(prof: ExplosionProfile, ground: float) -> float:
	var g := maxf(ground, 0.01)   # (> 0: under an air burst the front touches down at hob, not at t = 0)
	var lo := 0.0
	var hi := 1.0
	while front_radius(prof, hi) < g and hi < 1.0e5:
		hi *= 2.0
	for i in 48:
		var mid := 0.5 * (lo + hi)
		if front_radius(prof, mid) < g:
			lo = mid
		else:
			hi = mid
	return hi


## Shock arrival on the ground at ground range `ground` (s): the front clock (front_time).
static func arrival(prof: ExplosionProfile, ground: float) -> float:
	return front_time(prof, ground)


## Radiant exposure (cal/cm^2) on the ground at ground range `ground` (0 for HE, buried, underwater).
static func fluence(prof: ExplosionProfile, ground: float, humidity: float) -> float:
	return prof.thermal_fluence_at(maxf(ground, 0.0), humidity)


## Third-degree burn threshold (cal/cm^2) for yield w (BURN3, linear in ln W between the columns,
## held below 35 kt and above 20 Mt).
static func burn3_threshold(w_kt: float) -> float:
	var lw := log(maxf(w_kt, 1.0e-9))
	var l1 := log(35.0)
	var l2 := log(1400.0)
	var l3 := log(20000.0)
	if lw <= l1:
		return float(BURN3[0])
	if lw <= l2:
		return lerpf(float(BURN3[0]), float(BURN3[1]), (lw - l1) / (l2 - l1))
	return lerpf(float(BURN3[1]), float(BURN3[2]), minf((lw - l2) / (l3 - l2), 1.0))


## Ground range (m) where the fluence falls to q (bisection on the monotonic fluence; 0: never).
static func fluence_radius(prof: ExplosionProfile, q: float, humidity: float) -> float:
	if fluence(prof, 0.0, humidity) <= q:
		return 0.0
	var lo := 1.0
	var hi := 1.0e6
	for i in 56:
		var mid := sqrt(lo * hi)
		if fluence(prof, mid, humidity) > q:
			lo = mid
		else:
			hi = mid
	return lo


## Age at which the given fraction of the thermal pulse has been radiated.
static func thermal_time(w_kt: float, fraction: float) -> float:
	var lo := 0.0
	var hi := 1000.0 * BlastPhysics.t_second_max(w_kt)
	if BlastPhysics.thermal_fraction(w_kt, hi) < fraction:
		return hi
	for i in 50:
		var mid := 0.5 * (lo + hi)
		if BlastPhysics.thermal_fraction(w_kt, mid) < fraction:
			lo = mid
		else:
			hi = mid
	return hi


## Rings sorted by radius: [{id, r (ground m), t (s), color, value (psi or cal/cm2), unit}].
static func compute(prof: ExplosionProfile, humidity: float) -> Array:
	var out: Array = []
	if prof == null:
		return out
	var h := hob_of(prof)
	for e: Array in P_RINGS:
		var p: float = e[0]
		var r := radius_for(prof, p)
		if r <= 1.0:
			continue
		out.append({"id": e[1], "r": r, "t": arrival(prof, r), "color": _ring_color(String(e[1])), "value": p, "unit": "psi"})
	# thermal (nuclear bursts in the air or at the surface; buried / underwater shots radiate little):
	# both rings from the same fluence, so their order follows their thresholds
	if prof.nuclear and not prof.is_column_kind() and prof.hob >= 0.0:
		var t80 := thermal_time(prof.w_kt, 0.8)
		var q_paper := BlastPhysics.ignition_threshold(prof.w_kt, "paper")
		var rp := fluence_radius(prof, q_paper, humidity)
		if rp > 1.0:
			out.append({"id": "paper", "r": rp, "t": t80, "color": C_PAPER, "value": q_paper, "unit": "cal"})
		var q_burn := burn3_threshold(prof.w_kt)
		var rb := fluence_radius(prof, q_burn, humidity)
		if rb > 1.0:
			out.append({"id": "burn3", "r": rb, "t": t80, "color": C_BURN, "value": q_burn, "unit": "cal"})
		# the luminous ball only marks the ground where it touches it
		var rf := ground_range(prof.r_fb_max, h)
		if rf > 1.0:
			out.append({"id": "fireball", "r": rf, "t": prof.t_fb_max, "color": C_FIREBALL, "value": -1.0, "unit": ""})
	# the crater only where the explosion digs one (surface, near-surface and buried shots: the same
	# rule as explosion.gd's g_crater), never under an air burst
	if prof.crater_r > 0.5 and has_crater(prof):
		out.append({"id": "crater", "r": prof.crater_r, "t": float(prof.a("crater_time", 2.0)), "color": C_CRATER,
			"value": -1.0, "unit": ""})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["r"]) < float(b["r"]))
	return out


static func _ring_color(id: String) -> Color:
	match id:
		"p20":
			return C_P20
		"p5":
			return C_P5
	return C_P1


## True when the explosion digs a crater (explosion.gd draws g_crater with the same rule).
static func has_crater(prof: ExplosionProfile) -> bool:
	return bool(prof.a("crater", prof.surface or prof.kind in [ExplosionProfile.Kind.NUCLEAR_BURIED,
		ExplosionProfile.Kind.CONVENTIONAL_BURIED]))


## Arrival of the ground shock at a ground range (s): a surface / buried burst couples into the
## ground at once; an air burst only when its blast reaches the ground under it (the v2 arrival on
## the ground at ground zero), then the wave runs through the ground at BlastPhysics.SEISMIC_V. (For
## a 580 m air burst the air blast needs ~0.8 s to reach ground zero, so nothing shakes before that.)
## Composed here from the v2 physics (review c2 #2: the c2 branch had added seismic_arrival to
## blast_physics.gd, outside this workstream; the bunker's own value is Explosion.t_seismic_obs).
static func seismic_time(prof: ExplosionProfile, ground: float) -> float:
	var t0 := 0.0
	if prof.hob > 0.0 and not prof.surface:
		t0 = front_time(prof, 0.0)
	return t0 + BlastPhysics.seismic_delay(maxf(ground, 0.0))


## Stage of the explosion at age t for the timecode, from the physics times (G&D ch. 2 and 7):
## the luminous shock front (first pulse) up to the brightness minimum t_min, the shock breakaway
## around t_min .. 1.36 t_min, the second pulse rising to its maximum t2, the fireball growing and
## cooling to its maximum size, then the rising and stabilizing cloud. Conventional and column
## (buried / underwater) shots: flash, fireball, cloud rise, stabilization.
static func stage_key(prof: ExplosionProfile, t: float) -> String:
	if prof == null or t < 0.0:
		return ""
	var thermal := prof.nuclear and not prof.is_column_kind()
	if not thermal:
		var dur := prof.conventional_fb_duration() if prof.conventional else maxf(prof.t_fb_max, 0.05)
		if t < dur * 0.4:
			return "flash"
		if t < dur * 1.2:
			return "fireball"
		if t < prof.t_stab * 0.8:
			return "rise"
		return "stab"
	var tmin := BlastPhysics.t_min(prof.w_kt)
	var tbk := BlastPhysics.t_breakaway(prof.w_kt)
	if t < 0.7 * tmin:
		return "pulse1"
	if t < 1.5 * tbk:
		return "breakaway"
	if t < 0.7 * prof.t2:
		return "pulse2"
	if t < 2.5 * prof.t2:
		return "tmax2"
	if t < prof.t_fb_max:
		return "cooling"
	if t < prof.t_stab * 0.8:
		return "rise"
	return "stab"


## Physical state at a point for the countdowns: slant distance, arrival times and loads.
## Light: slant / c; heat: the second thermal maximum (+ light time); ground: the ground shock
## (seismic_time); blast: the rendered front on the ground (front_time; t_blast_v2: arrival_time_hob);
## p: peak overpressure (v2 overpressure_at, coupled yield, real burst height); q: thermal fluence
## (cal/cm2, v2 thermal_fluence_at with the humidity) for nuclear bursts.
static func point_state(prof: ExplosionProfile, gz: Vector3, pos: Vector3, humidity: float) -> Dictionary:
	var burst := gz + Vector3(0.0, maxf(prof.hob, 0.0), 0.0)
	var slant := maxf(burst.distance_to(pos), 0.5)
	var ground := Vector2(pos.x - gz.x, pos.z - gz.z).length()
	var t_light := slant / 299792458.0
	var thermal := prof.nuclear and not prof.is_column_kind()
	return {
		"slant": slant, "ground": ground,
		"t_light": t_light,
		"t_heat": (prof.t2 + t_light) if thermal else -1.0,
		"t_seismic": seismic_time(prof, ground),
		"t_blast": front_time(prof, ground),
		"t_blast_v2": arrival_v2(prof, ground),
		"p": overpressure(prof, ground),
		"q": fluence(prof, ground, humidity) if thermal else 0.0,
	}

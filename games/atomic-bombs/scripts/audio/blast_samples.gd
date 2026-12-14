extends RefCounted
## BlastSamples: the recorded blast of every bomb (ElevenLabs sound effects generated from
## docs/ELEVENLABS_PROMPTS.md, cut and measured by tools/process_samples.py) and how it is adapted to
## the event the player sets up. Each recording is the blast heard at the bomb's recommended
## recording distance (sample_ref_km or the original rec_km) under its historical time of day and
## site humidity (the reference event); the
## game plays it for any distance, time of day and humidity by changing, against that reference:
##   - level: a loudness map of the effective peak SPL at the bunker (overpressure from the game's
##     blast physics, minus the daytime shadow zone), compressive for loud events, steeper towards
##     the threshold of hearing (a 100 kg bomb 15 km away by day is a faint thud, 50 km away silence);
##   - spectrum: ISO 9613-1 air absorption of the extra (or missing) path at the site humidity and the
##     high-frequency loss of the shadow zone, as six EQ bands (32 Hz .. 10 kHz) on the sample bus;
##   - direct-to-rumble balance: the recording is split into FRONT (the report) and TAIL (the rolling
##     rumble); far away the rumble is relatively stronger (research: about -25 dB within 2 km,
##     -9..-15 dB beyond 20 km);
##   - extra arrivals: a ground inversion (dawn, pre-dawn, night) beyond 3 km adds a later, duller
##     arrival when the reference had none;
##   - the long megaton rumble past the 30 s recordings (a looped bed), the bunker window rattle
##     below the debris threshold, and a slight pan towards the burst's bearing.
## All functions are static and pure (plan() can run on any thread once meta() is loaded).
## Usage (no class_name on purpose): const BlastSamples = preload("res://scripts/audio/blast_samples.gd")

const BlastParams = preload("res://scripts/audio/blast_params.gd")
const BlastSynth = preload("res://scripts/audio/blast_synth.gd")
const BlastDSP = preload("res://scripts/audio/blast_dsp.gd")

const MANIFEST := "res://assets/audio/samples/samples.json"
## Centre frequencies of AudioEffectEQ6 (the sample bus).
const EQ_BANDS: Array[float] = [32.0, 100.0, 320.0, 1000.0, 3200.0, 10000.0]
const PA_PER_PSI := 6894.76
## Direct recording only, in maximum momentary LUFS (400 ms). Shape the top
## for the recordings remastered with tools/sound_master.py. The independent
## tools/sound_levels.py check includes the master's 22 Hz filter. Later
## layers and the integrated level of the full scene are metered separately.
const MAP_SPL: Array[float] = [80.0, 95.0, 110.0, 130.0, 146.0, 156.0, 164.0, 180.0]
const MAP_LUFS: Array[float] = [-80.0, -46.0, -26.0, -12.5, -10.0, -7.2, -6.8, -5.95]
const YIELD_LU_PER_DECADE := 0.3
const YIELD_LU_MIN := -0.9
## Never louder than this momentary loudness (headroom for the EQ and the ears' muffling).
const MAX_LUFS := -5.95
## Over 1 psi the recording's peak may pass the cap by up to this much (all of it from 2.5 psi): the
## master limiter takes it (review c2 issue 3: at 2.4 psi the arrival was the quietest nuclear one).
const PEAK_RELAX_DB := 1.5
## The recording's peak may reach this level before the master limiter (dBFS; = the ceiling: the
## recording alone never drives the limiter, the layers stacked on it stay within R5 section 4.3's 3 dB;
## measured in docs/v2/review/sound).
const PEAK_MAX_DBFS := -1.5
const EQ6_REGROW_DB := 1.5
## K-weighting (ITU-R BS.1770) at the six EQ bands, dB: to keep the loudness of a brightened
## (closer) event on target. The band energies of each recording are in samples.json.
const K_WEIGHT_DB: Array[float] = [-5.0, -0.5, 0.0, 0.5, 3.5, 4.0]
const BAND_KEYS: Array[String] = ["20-60", "60-150", "150-500", "500-2000", "2000-6000", "6000-20000"]
## Shadow zone (research: excess attenuation 5-15 dB below ~100 Hz, 20-30 dB above a few hundred Hz):
## a broadband part on the level, the rest as a high-frequency shelf on the EQ.
const SHADOW_BROAD_DB := 12.0
const SHADOW_LF_DB := 8.0
const SHADOW_HF_DB := 26.0

static var _meta: Dictionary = {}


## The parsed samples.json (loaded once; call from the main thread first).
static func meta() -> Dictionary:
	if _meta.is_empty() and FileAccess.file_exists(MANIFEST):
		var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
		if v is Dictionary:
			_meta = v
	return _meta


static func entry(bomb_id: String) -> Dictionary:
	var bombs: Dictionary = meta().get("bombs", {})
	return bombs.get(bomb_id, {})


static func extra(name: String) -> Dictionary:
	var ex: Dictionary = meta().get("extra", {})
	return ex.get(name, {})


static func has_sample(bomb_id: String) -> bool:
	var e := entry(bomb_id)
	return not e.is_empty() and ResourceLoader.exists(String(e.get("front", ""))) \
			and ResourceLoader.exists(String(e.get("tail", "")))


## Max momentary loudness (LUFS) of an event with this effective peak SPL (piecewise linear) and
## yield (kt; below 1 kt a little lower, see YIELD_LU_PER_DECADE).
static func target_lufs(spl_eff: float, yield_kt: float = 1.0) -> float:
	var yl := clampf(YIELD_LU_PER_DECADE * log(maxf(yield_kt, 1.0e-6)) / log(10.0), YIELD_LU_MIN, 0.0)
	if spl_eff <= MAP_SPL[0]:
		return MAP_LUFS[0]
	for i in range(1, MAP_SPL.size()):
		if spl_eff <= MAP_SPL[i]:
			return minf(lerpf(MAP_LUFS[i - 1], MAP_LUFS[i], (spl_eff - MAP_SPL[i - 1]) / (MAP_SPL[i] - MAP_SPL[i - 1])) + yl, MAX_LUFS)
	return minf(MAP_LUFS[-1] + yl, MAX_LUFS)


static func spl_db(psi: float) -> float:
	return 20.0 * log(maxf(psi * PA_PER_PSI, 1.0e-6) / 2.0e-5) / log(10.0)


## Rumble relative to the direct report (dB) at distance d (research; as BlastSynth's local echoes).
static func rumble_db(d: float) -> float:
	return clampf(-25.0 + 12.0 * log(maxf(d / 2000.0, 1.0)) / log(10.0), -25.0, -9.0)


## Air absorption (dB, positive) at frequency f over d metres (ISO 9613-1, 15 C, rh %). A strong
## shock (peak > ~150 Pa) stays steep - nonlinear steepening keeps re-creating the high frequencies
## that absorption takes - so its absorption is capped at 6 dB, as in BlastSynth; a front diffracted
## into the shadow zone (s01 -> 1) gets the full absorption.
static func absorption_db(f: float, d: float, rh: float, dp_pa: float, s01: float) -> float:
	var att := BlastDSP.iso9613_db_per_m(f, 15.0, rh) * d
	var floor_g := db_to_linear(-6.0) * smoothstep(100.0, 150.0, dp_pa) * (1.0 - clampf(s01, 0.0, 1.0))
	# capped in dB (a linear floor would saturate both terms of a difference at ~180 dB)
	return minf(att, -linear_to_db(floor_g)) if floor_g > 0.0 else att


## Shadow-zone attenuation (dB, positive) at frequency f for shadow depth s01 (0..1), beyond the
## broadband part already taken off the level.
static func shadow_eq_db(f: float, s01: float) -> float:
	var hf := smoothstep(log(80.0), log(400.0), log(f))
	return s01 * (SHADOW_LF_DB + SHADOW_HF_DB * hf - SHADOW_BROAD_DB)


## Everything the sound manager needs to play bomb `b`'s recording for a burst at ground range
## ground_m (m) with the given humidity (0..1), time of day ("dawn", "noon", ...) and bearing
## (deg, 0 = straight out of the bunker window, positive = to the right). {} when there is no
## recording for this bomb.
static func plan(b: Dictionary, ground_m: float, humidity: float, tod: String, az_deg: float = 0.0) -> Dictionary:
	var id := String(b.get("id", ""))
	var e := entry(id)
	if e.is_empty():
		return {}
	var p := BlastParams.params_for(b, ground_m, humidity, tod)
	var prof: Dictionary = b.get("profile", {})
	var ref_hum := float(prof.get("site_humidity", 0.35))
	var ref_tod := String(prof.get("tod_hist", "noon"))
	var q := BlastParams.params_for(b, reference_km(b) * 1000.0, ref_hum, ref_tod)
	var s_p := BlastSynth.shadow_of(p) / 0.6
	var s_q := BlastSynth.shadow_of(q) / 0.6
	var spl_p := spl_db(float(p["p_psi"]))
	var spl_q := spl_db(float(q["p_psi"]))
	var eff_p := spl_p - SHADOW_BROAD_DB * s_p
	var eff_q := spl_q - SHADOW_BROAD_DB * s_q
	var lufs := target_lufs(eff_p, float(p["yield_kt"]))
	var d_p := float(p["distance_m"])
	var d_q := float(q["distance_m"])
	# rumble share: more rumble far away and in the shadow (the scattered energy is not shadowed)
	var tail_rel := clampf(0.6 * (rumble_db(d_p) - rumble_db(d_q)) + 3.0 * (s_p - s_q), -4.0, 4.0)
	# the loudest moment as played: the report, or a later blow inside the tail (RDS-37's focused
	# second blow, Castle Bravo's run of bangs, Sedan's venting) at the tail's gain
	# (v2 review c2 issue 7: measured through the master's 22 Hz high-pass, as the game plays them: it
	# takes 0.2-1.0 LU off the loudest window, so the realised arrival fell under the plan)
	var m_front := float(e.get("m_front_hp", e.get("m_front", e.get("m_max", -10.0))))
	var m_tail := float(e.get("m_tail_hp", e.get("m_tail", -30.0)))
	if m_tail > m_front - 3.0:
		# that later blow is a direct arrival, not rumble: closer it is not turned down
		tail_rel = maxf(tail_rel, 0.0)
	var m_play := maxf(m_front, m_tail + tail_rel)
	var gain := lufs - m_play
	# spectrum: air absorption of the path difference at each site humidity, shadow HF loss
	var eq: Array[float] = []
	var rh_p := clampf(float(p["humidity"]), 0.05, 1.0) * 100.0
	var rh_q := clampf(ref_hum, 0.05, 1.0) * 100.0
	var dp_p := float(p["p_psi"]) * PA_PER_PSI
	var dp_q := float(q["p_psi"]) * PA_PER_PSI
	for f: float in EQ_BANDS:
		var a := absorption_db(f, d_p, rh_p, dp_p, s_p) - absorption_db(f, d_q, rh_q, dp_q, s_q)
		var g := -a - shadow_eq_db(f, s_p) + shadow_eq_db(f, s_q)
		eq.append(clampf(g, -40.0, 6.0))
	# v2 review c2 (issue 7): a boost costs headroom (the peak cap below takes the largest boost plus
	# the EQ6's regrowth): below 1 kHz, where the recording's peaks live, a closer event is not boosted
	# (the closeness is heard in the crack: the N-wave layer); above, only a boost of >= 2 dB is kept
	# (a smaller one cost more level than it gave brightness: Grable at night -2.9 dB for +1.4 dB)
	var hf_boost := 0.0
	for i in range(3, EQ_BANDS.size()):
		hf_boost = maxf(hf_boost, eq[i])
	for i in EQ_BANDS.size():
		if eq[i] > 0.0 and (i < 3 or hf_boost < 2.0):
			eq[i] = 0.0
	# a brightened event (closer than the recording) keeps its loudness target: the boost changes
	# the timbre, the level map already made it louder (a duller one keeps its physical loss)
	# the sample's peak (-0.5 dBFS) never goes over PEAK_MAX_DBFS after the EQ's boost, in front or
	# tail (v2: a boosted band regrows the peaks: measured in renders)
	# (an active EQ6 also regrows them through the phase of its six summed bands: up to ~2.7 dB
	# measured with all gains at 0; EQ6_REGROW_DB is kept back whenever the EQ is on; 1.0 -> 1.5 dB
	# after the c8 render measured the limiter before it: grable at night 4.5 dB of gain reduction)
	# (v2 review c2: the boost's peak growth is estimated from the recording's band levels - band
	# amplitudes summed in phase, the worst case - instead of the largest band gain: a +6 dB boost
	# above 1 kHz of a recording whose peaks live under 500 Hz raises its peak ~1 dB, not 6; c11 held
	# Davy Crockett at 1 km 7.5 dB under its target for it. And a boost is kept only while the
	# loudness target still fits under the cap: where it does not, the level is worth more than the
	# brightness, the EQ goes flat (and is bypassed) - so the level as played never grows with distance)
	var bands: Dictionary = e.get("bands_db", {})
	var gain0 := gain
	var eq_lufs := 0.0
	var cap := 0.0
	var eq_on := false
	var relax := PEAK_RELAX_DB * smoothstep(0.0, 0.4, log(maxf(float(p["p_psi"]), 1.0e-6)) / log(10.0))
	for attempt in 2:
		# (an EQ within +-1.5 dB everywhere is flattened: the bypassed EQ6 saves its 1.5 dB of regrowth,
		# worth more than a 1 dB tilt; c11: Davy Crockett's -1.1 dB at 32 Hz cost it 1.5 dB of level)
		var eq_max := 0.0
		for g: float in eq:
			eq_max = maxf(eq_max, absf(g))
		if eq_max < 1.5:
			for i in EQ_BANDS.size():
				eq[i] = 0.0
		var e0 := 0.0
		var e1 := 0.0
		var a0 := 0.0
		var a1 := 0.0
		var boosted := false
		eq_on = false
		for i in EQ_BANDS.size():
			var be := db_to_linear(2.0 * (float(bands.get(BAND_KEYS[i], -30.0)) + K_WEIGHT_DB[i]))
			e0 += be
			e1 += be * db_to_linear(2.0 * eq[i])
			var ba := db_to_linear(float(bands.get(BAND_KEYS[i], -30.0)))
			a0 += ba
			a1 += ba * db_to_linear(maxf(eq[i], 0.0))
			eq_on = eq_on or absf(eq[i]) >= 0.3
			boosted = boosted or eq[i] > 0.0
		eq_lufs = 10.0 * log(maxf(e1, 1.0e-12) / maxf(e0, 1.0e-12)) / log(10.0)
		gain = gain0 - maxf(eq_lufs, 0.0)
		var eq_boost := 20.0 * log(maxf(a1, 1.0e-9) / maxf(a0, 1.0e-9)) / log(10.0)
		cap = -float(e.get("peak_dbfs", -0.5)) + PEAK_MAX_DBFS - eq_boost - (EQ6_REGROW_DB if eq_on else 0.0) + relax
		if not boosted or gain + maxf(tail_rel, 0.0) <= cap:
			break
		for i in EQ_BANDS.size():
			eq[i] = minf(eq[i], 0.0)
	var cap_loss := maxf(gain + maxf(tail_rel, 0.0) - cap, 0.0)
	gain = minf(gain, cap - maxf(tail_rel, 0.0))
	var kind := String(p.get("kind", ""))
	var buried := kind.contains("BURIED")
	# Keep the distant inversion return distinct from the direct arrival.
	var inv := func(t: String) -> bool: return t in ["dawn", "predawn", "night"]
	var rng := BlastDSP.Rng.new(int(b.get("num", 1)) * 7919 + int(ground_m))
	var echo := {}
	if inv.call(String(p["tod"])) and not inv.call(String(q["tod"])) and d_p > 3000.0 and not buried:
		# relative to the report as played: the echo (Blast bus, low-passed only) must not keep the
		# loudness the direct path lost to absorption and the shadow zone
		echo = {"delay_s": rng.range(1.5, 3.5), "db": gain + minf(eq_lufs, 0.0) + linear_to_db(rng.range(0.24, 0.39)),
				"lp_hz": clampf(BlastDSP.absorption_cutoff(d_p * 2.0, 6.0, rh_p, 15.0), 250.0, 2500.0)}
	else:
		rng.f()
		rng.f()
	# megatons: the rumble goes on for minutes (RDS-37: ~3 min at 70 km); a looped bed takes over
	# before the recording ends. v2: nuclear bursts from 5 kt seen from 3 km on get a shorter bed too
	# (the rolling rumble of the terrain reflections and the extended source, 14-30 s)
	var w := float(p["yield_kt"])
	var ext := {}
	var rl := extra("rumble_loop")
	var nuclear_kt := w >= 5.0 and kind.begins_with("NUCLEAR") and d_p >= 3000.0
	# (v2 review c1: a per-bomb rolling-roar bed, SoundDrama, replaces it where the recording has one)
	if (w >= 400.0 or nuclear_kt) and not rl.is_empty() and not e.has("roar"):
		var t_end := float(e.get("dur_s", 20.0))
		var mt := w >= 400.0
		ext = {"t0_s": maxf(t_end - 9.0, 4.0) if mt else maxf(t_end - 6.0, 3.0), "att_s": 6.0 if mt else 4.0,
				"dur_s": clampf(30.0 + 18.0 * log(w / 400.0) / log(10.0), 30.0, 75.0) if mt
						else clampf(30.0 + 14.0 * log(w / 400.0) / log(10.0), 20.0, 30.0),
				"shape": 1.4 if mt else 1.0,
				"db": gain + tail_rel + float(e.get("m_tail", -14.0)) - (9.0 if mt else 6.0) - float(rl.get("m_mean", -22.0)),
				"pitch": clampf(1.04 - 0.06 * log(w / 400.0) / log(10.0), 0.85, 1.04) if mt else 1.04}
	# window and fittings rattle (about 125-145 dB): below the debris layer's threshold
	var rattle := {}
	var rt := extra("rattle")
	var psi := float(p["p_psi"])
	var spl_out := spl_p - SHADOW_BROAD_DB * s_p
	if psi < 0.15 and spl_out >= 125.0 and not rt.is_empty():
		var rdb := lufs - 18.0 + 0.6 * minf(spl_out - 125.0, 15.0) - (6.0 if buried else 0.0)
		rattle = {"db": rdb - float(rt.get("m_max", -14.0)), "delay_s": 0.012,
				"pitch": clampf(1.0 + 0.05 * rng.s1(), 0.9, 1.1)}
	return {"id": id, "num": int(b.get("num", 0)), "front": String(e["front"]), "tail": String(e["tail"]),
		"tail_offset_s": float(e.get("tail_offset_s", 0.5)), "front_db": gain, "tail_db": gain + tail_rel,
		"tail_rel_db": tail_rel, "eq_db": eq, "pan": clampf(sin(deg_to_rad(az_deg)) * 0.35, -0.35, 0.35),
		"lufs": lufs, "cap_loss_db": cap_loss, "eq_lufs_db": eq_lufs,
		"play_lufs": maxf(m_front + gain, m_tail + gain + tail_rel) + eq_lufs, "spl_db": spl_p, "spl_eff_db": eff_p, "ref_spl_eff_db": eff_q,
		"shadow": s_p, "ref_shadow": s_q, "distance_m": d_p, "ref_distance_m": d_q, "tod": String(p["tod"]),
		"echo": echo, "ext": ext, "rattle": rattle, "dur_s": float(e.get("dur_s", 10.0))}


## The player can be moved without moving the mic that captured a source file.
static func reference_km(b: Dictionary) -> float:
	var profile: Dictionary = b.get("profile", {})
	var km := float(b.get("sample_ref_km", profile.get("sample_ref_km", b.get("rec_km", 10.0))))
	return km if is_finite(km) and km > 0.0 else maxf(float(b.get("rec_km", 10.0)), 0.001)

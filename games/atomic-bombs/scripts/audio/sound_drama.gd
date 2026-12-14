extends Node
## SoundDrama: the v2 dramaturgy around the blast arrival (docs/v2/SOUND_V2.md; plan:
## docs/v2/research/R5_SOUND_V2.md; review cycle 1: docs/v2/review/sound/review_c1.json). The bomb's
## own recording (SoundManager "sample" mode) stays the arrival; this module adds everything around
## it, every level and time a pure function of the explosion age plus the static inputs (yield,
## distance, arrival times, overpressure, the recording's loudness target and envelope):
##   life before       gusting wind / insects / far machinery, a vehicle across the range, the bunker
##                     radio's countdown pips, the rocket (Ambience, Rocket buses: -26..-30 LUFS)
##   flash (age 0)     the world drops ~32 dB in 50 ms and HOLDS a real silence for 1.3 s; then a
##                     gasp (or, for a faint far flash, a held breath) at ~1.2 s and the heart from
##                     ~2 s (Body bus: never muffled); a racing Geiger counter if close (own clicks)
##   t_seismic         the ground arrives first: a jolt felt through the floor (+ its harmonic bass),
##                     the shelves, lamp chain and latch rattle, grit trickles, the concrete creaks; the
##                     heart is ducked 8 dB for ~2.5 s
##   the wait          a rising bed under close desk sounds and one of four sequences of small
##                     room noises. On long waits there is a second, steeper build and a short
##                     breath of silence. The reverse swell follows the same envelope.
##   t_shock           (the recording) + a synthesized N-wave front, its harmonic-bass layer, the
##                     concrete thump, the steel door's rattle or ring, the lamp, debris patter
##   t_shock + t+      negative phase: air rushing back past the entrance, set against the recording's
##                     own envelope; the door groans back (from 0.1 psi, scaled)
##   tail              the rolling roar of the terrain (per-bomb bed from T+2, World), time-smeared terrain
##                     echoes, afterwind gusting toward the cloud, distant fires, a siren winding down,
##                     a distant collapse, debris settling; the range destruction (RangeAudio)
## k (tension, 0..1) comes from the physics: k = 0.85 + 0.25 log10(psi) + 0.045 log10(W_kt)
## (Mk 82 at 2 km 0.25, MOAB 8 km 0.37, Little Boy 20 km 0.73, B83 55 km 0.79, Tsar 150 km 0.97,
## Little Boy 3 km 1.0).
## Buses (SoundManager._setup_buses): Body -> Master; Bunker, World -> Ears; Echo, Roar, BlastSmp ->
## World; Ambience, Precursor, Rocket -> Duck -> Ears.
##
## v2 review c2 (docs/v2/review/sound/review_c2.json):
##   - the tail is levelled from the REALISED arrival (lufs_real: the recording as played after its
##     peak cap) and its estimated short-term loudness over [T, T+3] (s_arr, from the recording's
##     first 3 s): the roar holds ROAR_UNDER + ROAR_UNDER_K (1 - k) LU under s_arr, so the arrival
##     stays the climax (the tail >= 3 LU under it) - c11 levelled it from the map's target, which the
##     capped recordings never reached (Little Boy at 3 km: the tail 2 LU over its arrival);
##   - the roar on its own bus (Roar), ducked with the echoes and the recording's tail 3-6 dB for
##     150-300 ms under every range cluster heard after T+1.2 (RangeAudio.duck_list);
##   - the shock front by overpressure class (world/nwave_r0..r4: rise 0.1-4 ms, a 15-40 ms 2-8 kHz
##     tail) set below the recording's peak, the recording ducked briefly under it. The only
##     second crack is the N-wave's rear shock at T + t+ + t- (t- = 1.2 t+), 9 dB under the front,
##     where t+ >= 0.3 s;
##   - room tone that drops with the flash. The outside comes back after 20-30 s on long waits.
##   - a faint flash (k < 0.4) dips the world 6-12 dB with no hold;
##   - the seismic rattle floor scales with the ground motion; the door groans back with the reverse
##     wind, 9 LU under the local mix (floor -30 LUFS from 0.15 psi);
##   - echoes in the order a, d, b, e, c, f (never the same file twice in a row);
##   - every gust from seeded value noise of the explosion age (no sines: no period).

const SoundBank = preload("res://scripts/audio/sound_bank.gd")
const RoomCues = preload("res://scripts/core/room_cues.gd")

const POLY_BUSES := ["Body", "Bunker", "World", "Echo", "BlastSmp", "Ambience", "Roar", "Precursor",
		"Window", "Desk", "Lamp", "Door", "Monitor", "Harmonics"]
const ROOM_BUSES := ["Bunker", "Desk", "Door", "Lamp", "Window", "Monitor"]
## (v2 review c2: 32 -> 64 voices per bus; a refused voice is logged)
const POLYPHONY := 64
const LOOPS := {
	"room": ["bunker/room_tone", "Precursor"],
	"amb_wind": ["amb/wind_day", "Ambience"], "amb_mach": ["amb/machinery_far", "Ambience"],
	"amb_insects": ["amb/insects_night", "Ambience"], "precursor": ["world/precursor_loop", "Precursor"],
	"wait": ["world/wait_rumble", "Precursor"],
	"afterwind": ["amb/afterwind", "World"], "fires": ["amb/fires_far", "World"],
}
## Ambience by time of day: LUFS (median momentary) of each bed before the flash (review c1: life
## before the flash at -26..-30 LUFS, so the flash silence is a real drop).
const AMB := {
	"noon": {"amb_wind": -30.0, "amb_mach": -39.0},
	"dawn": {"amb_wind": -31.5, "amb_insects": -36.5, "amb_mach": -40.5},
	"dusk": {"amb_wind": -34.0, "amb_insects": -34.0},
	"night": {"amb_wind": -39.0, "amb_insects": -31.5},
	"predawn": {"amb_wind": -39.0, "amb_insects": -32.5},
}
## Times of day with traffic on the range roads (a vehicle passes every 25-45 s).
const TRAFFIC := ["noon", "dawn", "dusk"]
const SEISMIC_V := 1800.0
## The flash silence: drop (dB, nuclear / conventional), held this long before anything else plays.
const FLASH_DROP := [-32.0, -26.0]
const FLASH_HOLD := 1.3
## A faint flash (tension under FLASH_SOFT_K): a dip of 6-12 dB, no hold, back in ~1.5 s.
const FLASH_SOFT_K := 0.4
## The bunker's room tone (LUFS): always there, under everything.
const ROOM_LUFS := -36.8
## The roar's hold under the arrival's short-term loudness: ROAR_UNDER + ROAR_UNDER_K (1 - k) LU;
## when the bed's short-term maximum over the render's tail window is known (roar_s_max), that
## maximum sits ROAR_S_UNDER + ROAR_UNDER_K (1 - k) LU under the arrival instead (c12a: a flat bed
## carries the tail's loudness, its loudest 3 s never within 3 LU of the arrival; review c2 issue 2)
const ROAR_UNDER := 5.0
const ROAR_UNDER_K := 2.5
const ROAR_S_UNDER := 4.25
const ROAR_LONG_UNDER := 3.06
## The recording's own tail kept this far under the arrival's short-term loudness from T+5 (it eases
## down over T+1.5..T+3.5 by what its momentary envelope says it needs, at most REC_RECEDE_MAX dB;
## review c2 issue 3: the tail never above the impact)
const REC_UNDER := 7.5
const REC_RECEDE_MAX := 11.0
## Short-term loudness of the arrival over [T, T+3] as rendered vs the file estimate (s3 + gain).
const S3_RENDER := -0.4
## The ears' muffle (from 1 psi) lowers the arrival's short-term loudness by MUFFLE_S3_DIP x its
## dip (the dip eases in over 0.8 s) plus this much (the low-pass over the first 3 s).
const MUFFLE_S3_LP := 1.75
const MUFFLE_S3_DIP := 0.6
## The shock front's peak this far under the recording's (c12a: its peak is the 1.5-6 kHz crack,
## the low jump 10 dB under it; at 3 dB under, crack + recording drove the master limiter to 2.5 dB
## and its release took ~1.5 LU off the first 400 ms); the recording ducked this much under it.
const NWAVE_UNDER := 6.05
const SMP_DUCK_DB := -3.5
## The N-wave's rear shock (t+ >= REAR_MIN_TPLUS): this much under the front crack.
const REAR_DB := -9.0
const REAR_MIN_TPLUS := 0.3
const GEIGER_CLICKS := ["bunker/geiger_click_a", "bunker/geiger_click_b", "bunker/geiger_click_c"]
const DUSTS := ["bunker/dust", "bunker/dust_b", "bunker/dust_c"]
## Each set has a different focus of attention in the otherwise empty room.
## Last field is a trim relative to the quiet room, in dB.
const WAIT_SOUNDS := [
	[["tick_a", "Desk", 1.0], ["tick_b", "Desk", -2.0], ["creak", "Door", -2.0],
			["light_wire", "Lamp", -2.5], ["grit", "Window", -3.0]],
	[["light_wire", "Lamp", 1.0], ["dust_b", "Window", -3.0], ["strain", "Door", -1.0],
			["tick_a", "Desk", -1.5], ["grit", "Window", -1.0]],
	[["creak", "Door", -0.5], ["strain", "Door", 0.0], ["tick_b", "Desk", 1.0],
			["dust", "Window", -4.0], ["tick_a", "Desk", -2.5]],
	[["dust_c", "Window", -3.0], ["light_wire", "Lamp", -1.0], ["tick_a", "Desk", -1.0],
			["creak", "Door", -3.0], ["tick_b", "Desk", -3.5]],
]
## Seconds before T, asset, location, maximum momentary level. A tiny noise
## from a different part of the room can make the wait feel much longer.
const ROOM_SCORES := [
	[[5.96, "tick_a", "Desk", -34.5], [5.17, "strain", "Door", -32.0],
			[3.78, "tick_b", "Desk", -34.0], [2.37, "light_wire", "Lamp", -32.5],
			[0.88, "tick_a", "Desk", -37.5]],
	[[8.20, "light_wire", "Lamp", -34.0], [4.55, "grit", "Window", -31.0],
			[1.46, "tick_b", "Desk", -33.5]],
	[[6.23, "tick_b", "Desk", -32.5], [5.94, "tick_a", "Desk", -37.0],
			[3.94, "creak", "Door", -30.5]],
	[[8.42, "strain", "Door", -34.0], [3.04, "light_wire", "Lamp", -32.0]],
]

var log_events := false
## Review renders (SoundManager.set_solo): the World layers are silenced at their players (the range
## buses send through World, so the bus itself stays on).
var world_muted := false
## Every fired layer: [age, id, asset, volume_db, pitch, late_s]
var drama_log: Array = []
var active := false
var external_mic := false
var envelopes := {}
var range_fires := 0
var range_fire_t0 := INF
## Range clusters to duck the roar under: [t, depth_db, dur_s] sorted by t (set before start()).
var range_ducks: Array = []
## Voices the polyphonic players refused (all slots busy).
var refused := 0

var _poly: Dictionary = {}        # bus -> AudioStreamPlayer (AudioStreamPolyphonic)
var _loop_pl: Dictionary = {}     # loop id -> AudioStreamPlayer
var _events: Array = []           # {t, id, asset, st, pre, bus, db, pitch, fired}, by start time
var _next := 0                    # first event not fired yet (the list is sorted)
var _amb_on := false
var _amb_gain := 0.0
var _tod := "noon"
var _slow := 1.0
var _age := -1.0e9
var _clock_logged := false
# explosion
var _w := 1.0
var _d := 1000.0
var _psi := 0.0
var _t_shock := 1.0
var _t_seis := 0.5
var _t_neg := 1.0
var _nuclear := true
var _k := 0.0                    # tension 0..1 (how strong the coming arrival is)
var _lufs := -30.0               # the arrival's loudness target (max momentary)
var _lr := -30.0                 # the arrival's loudness as played (the recording after its peak cap)
var _s_arr := -33.0              # the arrival's estimated short-term loudness over [T, T+3]
var _rec_recede := 0.0           # the recording's tail eased down by this much from T+1.5 (dB, <= 0)
var _flash_soft := false
var _gseed := 0.0                # seed of the gust noise
var _l_seis := -80.0             # ground-motion layers' loudness
var _geiger_db := -80.0
var _aw_db := -80.0
var _fire_db := -80.0
var _fire_t := INF
var _wait_end := -40.0           # the wait bed's level just before the arrival (LUFS)
var _insects_back := false
var _room_score := 0
var _take := 0
var _mid_lift := 0.0
var _close_lift := 0.0
var _front_space := 0.0
var _contact_trim := 0.0
var _roar_curve: Array = []
var _roar_step := 0.25
var _roar_seed := 0.0
var _roar_near := 0.0
var _broad := 0.0
# ambience clock (real seconds since setup; drives the gusts and the traffic, not the explosion)
var _amb_t := 0.0
var _veh_next := 6.0
var _veh_n := 0
var _pip_last := -1


func setup() -> void:
	for b: String in POLY_BUSES:
		var p := AudioStreamPlayer.new()
		p.name = "Drama_" + b
		p.bus = b
		var poly := AudioStreamPolyphonic.new()
		poly.polyphony = POLYPHONY
		p.stream = poly
		add_child(p)
		_poly[b] = p
	for id: String in LOOPS:
		var p := AudioStreamPlayer.new()
		p.name = "Loop_" + id
		p.bus = String(LOOPS[id][1])
		p.stream = SoundBank.stream(String(LOOPS[id][0]))
		add_child(p)
		_loop_pl[id] = p


func set_ambience(on: bool) -> void:
	_amb_on = on


## Schedules the soundtrack around the arrival. p: yield_kt, distance_m (slant), ground_m, t_seismic,
## t_shock, t_plus (positive phase, s), p_psi, nuclear, lufs (arrival loudness target), lufs_real
## (as played), plan (the recording's BlastSamples plan or {}), couple (seismic coupling dB),
## muffle_m (the ears' muffle depth 0..1, -1: none), high_air, hob_m (logged only).
func start(p: Dictionary) -> void:
	stop()
	_w = maxf(float(p.get("yield_kt", 1.0)), 1.0e-6)
	_d = maxf(float(p.get("distance_m", 1000.0)), 1.0)
	_psi = maxf(float(p.get("p_psi", 0.0)), 0.0)
	_t_shock = maxf(float(p.get("t_shock", _d / 343.0)), 0.0)
	_t_seis = clampf(float(p.get("t_seismic", _d / SEISMIC_V)), 0.0, _t_shock)
	var t_plus := clampf(float(p.get("t_plus", 0.3)), 0.05, 3.0)
	_t_neg = _t_shock + t_plus
	_nuclear = bool(p.get("nuclear", true))
	_lufs = float(p.get("lufs", -30.0))
	_lr = float(p.get("lufs_real", _lufs))
	var plan: Dictionary = p.get("plan", {})
	var couple := float(p.get("couple", -6.0))
	var mm := float(p.get("muffle_m", -1.0))
	# (the ears' dip as SoundManager sets it: -3..-5 dB from 1 psi)
	var mdip := (3.0 + 2.0 * mm) if mm >= 0.0 else 0.0
	var close := smoothstep(0.35, 1.8, _psi)
	var loud := smoothstep(-8.6, -6.8, _lr)
	_front_space = 0.46 * loud + 1.1 * smoothstep(-7.32, -6.75, _lr)
	# These recordings have a crest under the first room reflections.
	# The same monitor pass at 48 kHz measured 4.00 and 3.03 dB of
	# reduction. Give the room that space before the limiter works.
	_contact_trim = float({"sedan": 1.52, "castle_bravo": 0.54}.get(plan.get("id", ""), 0.0))
	_contact_trim *= smoothstep(-12.0, -8.0, _lr)
	# tension from the physics (review c1 issue 9): overpressure and yield, not the loudness target
	_k = clampf(0.85 + 0.25 * _lg(maxf(_psi, 1.0e-6)) + 0.045 * _lg(_w), 0.0, 1.0)
	_flash_soft = _k < FLASH_SOFT_K
	_gseed = fposmod(_w * 0.731 + _d * 0.0137, 97.0)
	_take = posmod(int(p.get("sound_seed", 0)), 1048576)
	_room_score = posmod(int(plan.get("num", int(_w * 1001.0))) + floori(_d / 8100.0)
			+ _take, ROOM_SCORES.size())
	_broad = smoothstep(0.35, 0.7, _k) * smoothstep(0.04, 2.5, _w)
	_roar_seed = float(plan.get("num", 0)) + 0.731
	_roar_near = smoothstep(0.52, 2.25, _psi)
	var T := _t_shock
	var h := func(i: int) -> float: return fposmod(sin(float(i) * 12.9898 + _w * 0.731 + _d * 0.0137) * 43758.5453, 1.0)
	# --- flash: a real silence (FLASH_HOLD), then a gasp (a held breath for a faint flash) and the
	# heart (Body: never muffled)
	if not external_mic and _k >= 0.12:
		var intake := FLASH_HOLD - 0.1 + 0.2 * _choice(30)
		if _t_seis > 1.1 and _t_seis < 2.8:
			intake = _t_seis + 0.31
		# One reaction per take. A held breath leaves the failed receiver
		# exposed. Never play the second exhale across its motor run-down.
		var held := _room_score == 2 or _room_score == 3
		if _k >= 0.4 and not held:
			_ev(intake, "breath_in", "body/breath_in", "Body",
					-32.6 + 3.0 * _k - 1.4 * close, 0.94 + 0.11 * _choice(31))
		else:
			_ev(intake + 0.05, "breath_in", "body/breath_soft", "Body",
					-39.0 + 6.0 * _k, 0.935 + 0.13 * _choice(31))
		if T > 25.0 and _t_seis > 10.0:
			var let_go := 7.27 + 0.98 * _choice(20)
			if _room_score == 0:
				_ev(let_go, "sleeve", "bunker/watch_sleeve", "Desk", -36.4, 0.87 + 0.10 * _choice(21))
			elif _room_score == 1:
				_ev(let_go, "breath_out", "body/breath_out", "Body", -38.7, 0.91 + 0.09 * _choice(21))
		_ev(T + 2.46 + 4.0 * _k + 0.18 * _choice(32), "breath_out", "body/breath_out",
				"Body", -35.0 + 3.0 * _k, 0.97 + 0.07 * _choice(33))
		var tb := 2.0
		var n := 0
		while tb < T + 16.0 and n < 900:
			var a := _heart_amp(tb)
			# the startle: the heart skips the beat at the ground jolt and at the arrival (this also
			# keeps both onsets clean for the render's onset check; the "dub" comes ~0.47 s after the beat)
			var skip := (tb > _t_seis - 1.1 and tb < _t_seis + 0.15) or (tb > T - 1.0 and tb < T + 0.15)
			if a > 0.06 and not skip:
				_ev(tb, "heart", "body/heart_a" if n % 3 != 2 else "body/heart_b", "Body",
						-38.0 + 6.0 * _k + linear_to_db(a), 0.97 + 0.06 * _choice(200 + n))
			tb += (60.0 / _bpm(tb)) * (0.975 + 0.05 * _choice(1700 + n))
			n += 1
	# Geiger counter: prompt radiation within ~3.5 km of a nuclear burst: single clicks at a constant
	# pitch from a seeded schedule (review c1 issue 19), racing after the silence, slowing down
	_geiger_db = -80.0
	if not external_mic and _nuclear and _d < 3500.0:
		_geiger_db = -38.0 + 8.0 * (1.0 - _d / 3500.0)
		var r0 := 4.0 + 10.0 * (1.0 - _d / 3500.0)
		var tg := FLASH_HOLD + 0.1
		var ng := 0
		while tg < T + 40.0 and ng < 700:
			var rate := r0 * (0.25 + 2.0 * exp(-(tg - FLASH_HOLD) / 6.0))
			var hv := float(h.call(200 + ng))
			if tg < T - 0.65 or tg > T + 0.1:
				_ev(tg, "geiger", String(GEIGER_CLICKS[ng % 3]), "Bunker", _geiger_db - 6.0 + 4.0 * hv, 1.0)
			tg += -log(maxf(1.0 - float(h.call(900 + ng)), 0.02)) / rate
			ng += 1
	# --- the ground arrives first (seismic P wave, faster than the air blast)
	var tdb := -14.0 + 6.0 * _lg(_w) - 10.0 * _lg(maxf(_d, 300.0) / 1000.0) + couple
	_l_seis = clampf(-25.0 + 0.8 * (tdb + 14.0), -60.0, -19.0)
	if _l_seis > -52.0 and T - _t_seis > 0.15:
		# the sub jolt and its harmonic bass (100-400 Hz: the jolt on small speakers); the mid-band
		# bunker reaction (rattling shelf, lamp chain and latch, grit, creak) at about -28 LUFS at the
		# reference distance (review c1 issue 4), scaled with the ground motion; a felt jolt (L_seis >
		# -46) rattles at least at a floor that follows the ground motion (review c2 issue 11: -29 LUFS
		# from L_seis -36 down to -35 at -46; c11 held -29 for every felt jolt)
		var mid := minf(_l_seis + 8.4, -24.5)
		if _l_seis > -46.0:
			mid = maxf(mid, clampf(-29.0 - 0.6 * (-36.0 - _l_seis), -35.0, -29.0))
		var contact := clampf(0.65 * (-24.0 - _l_seis), 0.0, 6.5) * smoothstep(-50.0, -39.0, _l_seis)
		_ev(_t_seis, "seis_jolt", "body/seis_jolt", "Body", _l_seis + contact, 1.0)
		_ev(_t_seis, "jolt_hb", "body/jolt_hb", "Body", _l_seis + contact - 2.0, 1.0)
		_ev(_t_seis, "floor", "bunker/floor", "Bunker", mid - 1.0, 1.0)
		# Let the five-second shelf rattle settle underneath the shorter
		# details. In a short wait it otherwise lasts right up to the wave.
		_ev(_t_seis + 0.12, "rattle_seis", "bunker/rattle_seis", "Bunker",
				mid - 5.2 * close, 0.95 + 0.1 * h.call(1))
		_ev(_t_seis + 0.2, "chain", "bunker/chain", "Bunker",
				mid - 1.0 - 2.6 * close, 0.95 + 0.1 * h.call(8))
		if _l_seis > -46.0:
			_ev(_t_seis + 0.6, "dust", String(DUSTS[int(h.call(9) * 3.0) % 3]), "Bunker", mid - 6.0, 1.0)
		if _l_seis > -40.0:
			_ev(_t_seis + 1.4, "creak", "bunker/creak", "Bunker", mid - 4.0 - 2.0 * close, 1.0)
	# the wait: a rising bed (loop, _update_buses) and, on long waits, sparse seeded creaks and ticks
	# growing with the wait (review c1 issue 5)
	_wait_end = lerpf(-40.0, -27.0, smoothstep(0.2, 0.7, _k))
	var wait := T - _t_seis
	_room_actions(T, wait)
	var monitor := float(p.get("monitor_cut", INF))
	if is_finite(monitor) and monitor >= 0.0 and not external_mic:
		# The picture is obscured at +.24 s. The receiver loses lock
		# during the handoff. Its relay opens at +.45 as the raster fades.
		var cut := monitor + 0.25
		var space := smoothstep(0.0, 1.5, absf(T - cut))
		_ev(cut, "monitor", "bunker/monitor", "Monitor", lerpf(-43.0, -35.5, space), 1.0)
		if T > monitor + 3.:
			_ev(monitor + RoomCues.COAST, "coast", "bunker/coast", "Monitor", -37.4, 1.)
		var attempt := RoomCues.rescan(monitor, T)
		if is_finite(attempt):
			# The motor starts on the left. One dry release, then nothing.
			_ev(attempt, "scan_motor", "bunker/watch_relay", "Monitor", -34.8, .86)
			_ev(attempt + RoomCues.SEEK_RELEASE, "scan_release", "bunker/watch_switch", "Monitor", -38.2, .92)
	if wait > 30.0 and not external_mic:
		_long_wait(T, wait)
	_insects_back = wait > 30.0
	# the report, reversed, swelling into the arrival (ends 60 ms before it; review c1 issue 3: 5 dB
	# lower than in c1, so the arrival steps up >= 10 LU)
	var e: Dictionary = SoundBank.sample_entry(String(plan.get("id", ""))) if not plan.is_empty() else {}
	var front_db := float(plan.get("front_db", 0.0))
	var eq_l := minf(float(plan.get("eq_lufs_db", 0.0)), 0.0)
	# the arrival's short-term loudness over [T, T+3] (the recording's first 3 s as played; the ears'
	# muffle takes its dip and the low-pass's share)
	_s_arr = _lr - 2.5
	if e.has("s3"):
		_s_arr = float(e["s3"]) + front_db + eq_l + S3_RENDER
	# The dry crest is short. Open up the lower part of the recording
	# for a second after that crest, before letting it fall into the tail.
	_mid_lift = clampf((_lr - _s_arr - 2.25) * 0.9, 0.0, 1.65) if _nuclear else 0.0
	_s_arr += 0.34 * _mid_lift
	_close_lift = 0.0
	if mm >= 0.0:
		# Restore some of the weight as the high end goes away. The gain
		# comes in as the hearing cut takes hold.
		_close_lift = 3.25 * close
		_s_arr -= MUFFLE_S3_DIP * mdip + MUFFLE_S3_LP - 0.4 * _close_lift
	# the recording's own short-term loudness over [T+5, T+15] as played (its momentary envelope, the
	# front's gain to the split, the tail's after): eased down to REC_UNDER under the arrival
	_rec_recede = 0.0
	var envr: Array = e.get("m_env", [])
	if envr.size() >= 60:
		var split := float(e.get("split_s", 2.5))
		var tail_db := float(plan.get("tail_db", front_db))
		var s_max := -100.0
		for k5 in range(50, mini(envr.size(), 150) - 26, 5):
			var en := 0.0
			for i in range(k5 - 26, k5):
				en += db_to_linear(float(envr[i]) + (front_db if i * 0.1 < split else tail_db) + eq_l) ** 2
			s_max = maxf(s_max, 10.0 * log(en / 26.0) / log(10.0))
		_rec_recede = clampf((_s_arr - REC_UNDER) - s_max, -REC_RECEDE_MAX, 0.0)
	if not e.is_empty() and _k >= 0.3 and T - _t_seis > 1.5:
		var sw := SoundBank.stream_path(String(e.get("swell", "")))
		if sw != null:
			var dur := float(e.get("swell_dur_s", 1.2))
			# (from 1 psi the ears close on the arrival: the swell goes down by the same dip, so the
			# step into the muffled arrival stays >= 10 LU; c9: 7 LU at 3 km)
			_ev_st(T - 0.06 - dur, "swell", "swell", sw, 0.0, "Precursor", _lr - 15.0 - mdip - float(e.get("swell_m_max", -15.0)), 1.0)
	# --- the arrival
	var pre := float(e.get("preroll_s", 0.0))
	if not e.is_empty():
		var hb := SoundBank.stream_path(String(e.get("hb", "")))
		var eq: Array = plan.get("eq_db", [0, 0, 0, 0, 0, 0])
		if hb != null:
			var eq_lf := 0.5 * (float(eq[1]) + float(eq[2])) if eq.size() >= 3 else 0.0
			# (+2.5 dB vs c1: the impact on small speakers, review c1 issue 18)
			var body_trim := 1.5 * smoothstep(0.5, 2.0, _psi)
			_ev_st(T, "hb", "hb", hb, pre, "Body", front_db - 3.0 - body_trim + minf(eq_lf, 0.0), 1.0)
		# the shock front itself (review c2 issue 8: the crack): a synthesized jump whose rise time
		# and bright 2-8 kHz tail follow the overpressure class (r0 >= 1 psi .. r4 < 0.03 psi), its
		# peak NWAVE_UNDER dB under the recording's (which is ducked SMP_DUCK_DB under it; see
		# _update_buses). Review c2 issue 9: the only second crack is the far-field N-wave's rear
		# shock, t+ + t- (t- = 1.2 t+, BlastSynth's negative lobe) after the front, REAR_DB under it,
		# where t+ >= REAR_MIN_TPLUS (the c11 high-air "report2" had no physical basis)
		var cls := 0 if _psi >= 1.0 else (1 if _psi >= 0.3 else (2 if _psi >= 0.1 else (3 if _psi >= 0.03 else 4)))
		var nw := "world/nwave_r%d" % cls
		if SoundBank.has(nw):
			var nv := front_db + float(e.get("peak_dbfs", -0.5)) - NWAVE_UNDER - float(SoundBank.entry(nw).get("peak_dbfs", -1.0))
			_ev_st(T, "nwave", nw, SoundBank.stream(nw), SoundBank.pre_roll(nw), "World", nv, 1.0)
			var nr := "world/nwave_r%d" % mini(cls + 1, 4)
			if t_plus >= REAR_MIN_TPLUS and SoundBank.has(nr):
				var nrv := nv + REAR_DB + float(SoundBank.entry(nw).get("peak_dbfs", -1.0)) - float(SoundBank.entry(nr).get("peak_dbfs", -1.0))
				_ev_st(T + 2.2 * t_plus, "rear_shock", nr, SoundBank.stream(nr), SoundBank.pre_roll(nr), "World", nrv, 0.97)
	# (35 ms after the report: the structure answers the load; also keeps the transients from
	# stacking into the master limiter)
	# Scale the structure with the arrival as played. An exterior microphone
	# keeps the recording and its overtones without the concrete response.
	if _psi >= 0.02 and not external_mic:
		_ev(T + 0.035, "thump", "body/thump", "Body",
				_lr - 15.0 - 2.0 * close - 1.1 * loud, clampf(pow(_w / 15.0, -0.03), 0.85, 1.1))
	# the steel door: a latch-and-hinge rattle from 0.05 psi, the full ring from 0.25 psi; the lamp
	# from 0.1 psi; a light debris patter from 0.15 psi (review c1 issue 7: scaled, no hard gates)
	if _psi >= 0.25:
		_ev(T + 0.06, "door_ring", "bunker/door_ring", "Bunker",
				minf(_lr - 13.0 + 3.0 * _lg(_psi / 0.25), _lr - 8.0) - 2.1 * close - 2.6 * loud,
				0.97 + 0.06 * h.call(2))
	elif _psi >= 0.05:
		_ev(T + 0.06, "door_rattle", "bunker/door_rattle", "Bunker", _lr - 21.0 + 8.0 * _lg(_psi / 0.05), 0.96 + 0.08 * h.call(2))
	if _psi >= 0.1:
		# (c9, c10: the lamp's relay click and filament buzz are the brightest layer of a dark far
		# arrival, with the grit: -41 LUFS at 0.1 psi, -31 at 1 psi)
		_ev(T + 0.03, "lamp", "bunker/lamp", "Bunker", clampf(-41.0 + 10.0 * _lg(_psi / 0.1), -41.0, -26.0), 1.0)
	if _psi >= 1.0:
		_ev(T + 0.7 + 0.5 * h.call(3), "debris_roof", "bunker/debris_roof", "Bunker", _lr - 14.0, 1.0)
		_ev(T + 1.8 + 0.6 * h.call(4), "creak2", "bunker/creak", "Bunker", _lr - 15.0, 0.92)
	elif _psi >= 0.15:
		_ev(T + 0.45 + 0.3 * h.call(3), "patter", "bunker/patter", "Bunker", minf(_lr - 22.0 + 6.0 * _lg(_psi / 0.15), _lr - 14.0), 1.0)
	# --- negative phase: the air rushing back, 7 LU under the mix it plays into (the recording's own
	# momentary envelope at that time), and not before the recording's loudest moment has passed
	# (review c1 issue 6); never within 12 LU of the arrival (review c2: B83's 3 s positive phase put
	# it at the tail's loudest moment). The door groans back WITH it (review c2 issue 14: c11 fired it
	# 0.12 s after t_neg, before the wind, at -33 LUFS), 9 LU under the local mix, at least -30 LUFS
	# from 0.15 psi (lower under it: -30 dB per decade)
	if _psi >= 0.05:
		var t_rw := _t_neg
		var m_local := _lr - 8.5
		var env: Array = e.get("m_env", [])
		if not env.is_empty():
			t_rw = maxf(_t_neg, T + float(e.get("m_max_t", 0.3)) + 0.4)
			var i_env := clampi(int((t_rw - T) / 0.1), 0, env.size() - 1)
			m_local = float(env[i_env]) + front_db + eq_l
		var rw_db := minf(m_local - 7.0, _lr - 12.0)
		_ev(t_rw, "reverse_wind", "world/reverse_wind", "World", rw_db, 0.95 + 0.1 * h.call(5))
		if _psi >= 0.1:
			var gr := maxf(m_local - 9.0, -30.0) - 30.0 * maxf(_lg(0.15 / _psi), 0.0)
			_ev(t_rw + 0.05, "door_groan", "bunker/door_groan", "Bunker", minf(gr, _lr - 8.0), 1.0)
	# --- tail: the rolling roar of the terrain (per-bomb bed: the recording's tail through desert
	# canyon responses, crest-limited; review c1 issue 1; rolls without a period: review c2 issue 1),
	# from T+2, on its own bus (Roar: ducked under the range clusters)
	_roar_curve = e.get("roar_ride_db", [])
	_roar_step = maxf(0.05, float(e.get("roar_ride_step_s", 0.25)))
	var room_target := _s_arr - _roar_margin()
	if not e.is_empty() and e.has("roar"):
		var rs := SoundBank.stream_path(String(e.get("roar", "")))
		if rs != null:
			# (not on BlastSmp: the terrain's roar takes neither the recording's distance EQ nor its
			# bearing; c8 measured the close-in EQ's brightening as +2..3 dB on the roar at 3 km)
			var rv := _s_arr - ROAR_UNDER - ROAR_UNDER_K * (1.0 - _k) - float(e.get("roar_m_hold", -12.0))
			if e.has("roar_s_max"):
				var source_s := lerpf(float(e["roar_s_max"]), float(e.get("roar_s_hp", e["roar_s_max"])), _broad)
				rv = room_target - source_s
			_ev_st(T + 2.0, "roar", "roar", rs, 0.0, "Roar", rv, 1.0)
	# rolling echoes from the terrain, each its own player and time-smeared (per-bomb variants through
	# Canyon Soundings responses: a, b for the first echoes, c (the rumble) later; review c1 issue 15)
	if not plan.is_empty() and _d >= 1500.0 and (_nuclear or _w >= 0.005):
		var vars: Dictionary = e.get("echoes", {})
		var te: float = T + 2.0 + 1.5 * float(h.call(6)) + _d / 20000.0
		# (a night inversion already brings the v1 echo of the report: the first terrain echo keeps
		# >= 0.8 s from it, the rest 2 dB lower; review c1 issue 14)
		var inv: Dictionary = plan.get("echo", {})
		var g0 := 0.0
		if not inv.is_empty():
			g0 = -2.0
			te = maxf(te, T + float(inv.get("delay_s", 2.0)) + 0.8)
		var gains := [-13.0, -15.5, -16.5, -18.5, -20.0, -23.0] if _nuclear and _w >= 5.0 else [-13.0, -17.0, -21.0]
		var m_front := float(e.get("m_front_hp", e.get("m_max", -8.0)))
		g0 += minf(_s_arr - _lr + 3.0, 0.0)
		# (review c2 issue 12: six variants, never the same file twice in a row; c11 played a, a, b, b, c, c)
		var order := ["a", "d", "b", "e", "c", "f"] if gains.size() > 3 else ["a", "b", "c"]
		for i in gains.size():
			var v: String = order[i]
			if not vars.has(v):
				v = ["a", "b", "c"][mini(i / 2, 2)]
			var ve: Dictionary = vars.get(v, {})
			var est: AudioStream = SoundBank.stream_path(String(ve.get("path", ""))) if not ve.is_empty() else null
			if est != null:
				_ev_st(te, "echo%d" % i, "echo_" + v, est, 0.0, "Echo",
						front_db + float(gains[i]) + g0 + m_front - float(ve.get("m_max", m_front)), 0.98 - 0.015 * i)
			else:
				var fst := SoundBank.stream_path(String(plan.get("front", "")))
				if fst != null:
					_ev_st(te, "echo%d" % i, "echo", fst, pre, "Echo", front_db + float(gains[i]) + g0, 0.97 - 0.02 * i)
			te += 1.6 + 1.6 * float(h.call(7 + i)) + 0.5 * float(i)
	# afterwind toward the rising cloud (-28..-30 LUFS at 20 km with gusts; review c1 issue 13)
	# (review c2: afterwind, fires and the late events from the arrival as played)
	_aw_db = -80.0
	if _nuclear and _w >= 0.05:
		_aw_db = clampf(_lr - 18.0 + 2.0 * _lg(_w / 15.0) - 4.0 * _lg(maxf(_d, 2000.0) / 5000.0), -40.0, -26.0)
	set_range(range_fires, range_fire_t0, range_ducks)
	# sparse late events: debris settling outside, a distant collapse, a siren losing its power and
	# winding down (nuclear; research section 2 item 5)
	if _psi >= 0.05:
		_ev(T + 6.0 + 3.0 * h.call(50), "settle", "world/settle_far", "World", clampf(_lr - 23.0, -40.0, -30.0), 0.95 + 0.1 * h.call(51))
	if _psi >= 0.1:
		_ev(T + 13.0 + 6.0 * h.call(52), "collapse", "world/collapse_far", "World", clampf(_lr - 20.0, -38.0, -28.0), 0.9 + 0.1 * h.call(53))
	if _nuclear and _w >= 1.0 and _d < 60000.0:
		_ev(T + 9.0 + 5.0 * h.call(54), "siren", "world/siren_far", "World", clampf(-30.0 - 6.0 * _lg(_d / 10000.0), -38.0, -28.0), 0.94 + 0.1 * h.call(55))
	_events.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["t"]) - float(a["pre"]) < float(b["t"]) - float(b["pre"]))
	active = true
	_age = -1.0e9
	_clock_logged = false
	if log_events:
		print("AUDIO2 detonation t_seis=%.4f t_shock=%.4f t_neg=%.4f psi=%.4f w=%.6f d=%.1f lufs=%.1f k=%.2f l_seis=%.1f events=%d" % [
				_t_seis, _t_shock, _t_neg, _psi, _w, _d, _lufs, _k, _l_seis, _events.size()])
		print("AUDIO2 levels lufs_real=%.2f s_arr=%.2f roar_s_max=%.2f rec_recede=%.2f ducks=%d rear=%s" % [_lr, _s_arr,
				room_target, _rec_recede, range_ducks.size(), str(t_plus >= REAR_MIN_TPLUS)])


func _roar_margin() -> float:
	var short := ROAR_S_UNDER + ROAR_UNDER_K * (1.0 - _k)
	var wide := ROAR_LONG_UNDER + 0.6 * (1.0 - _k)
	return lerpf(short, wide, _broad)


## Broad recordings have distinct decays. A slow gain curve supports
## only the middle rolls, retaining the initial gap and final fall.
func _roar_ride(s: float) -> float:
	if _roar_curve.size() < 2 or s <= 0.0:
		return 0.0
	var frame := s / _roar_step
	var i := floori(frame)
	if i + 1 >= _roar_curve.size():
		return 0.0
	var gain := lerpf(float(_roar_curve[i]), float(_roar_curve[i + 1]), frame - float(i))
	# In the near field the early echoes end sooner. Break up the long
	# rolls underneath them and leave space for the individual impacts.
	var shape := smoothstep(5.0, 9.0, s) * (1.0 - smoothstep(32.0, 37.0, s))
	# A broad, short-wait take formerly rose back to within 2.9 LU of
	# the hit in the middle roll. Keep the attack and distant room intact.
	gain += _roar_near * shape * (1.8 * (_vnoise(s / 1.3, _roar_seed) - .72) - .55)
	return _broad * gain


## An indexed random choice is stable if the listener scrubs backwards or
## a late exterior sound arrives. Only the room and body use the take seed.
func _choice(index: int) -> float:
	return fposmod(sin(float(index) * 12.9898 + _gseed + float(_take) * 0.9143) * 43758.5453, 1.0)


func _long_wait(T: float, wait: float) -> void:
	var sounds: Array = WAIT_SOUNDS[_room_score]
	var x := _t_seis + 6.1 + 4.7 * _choice(40)
	var index := 0
	var last_breath := 0.0
	for i in 80:
		if x > T - 11.6:
			break
		var key := 3000 + 8 * i
		# Open on this room's main sound. Never play the same file twice
		# in succession. Occasionally a quieter reply crosses the room.
		if i > 0:
			index = (index + 1 + floori(_choice(key) * (sounds.size() - 1))) % sounds.size()
		var item: Array = sounds[index]
		var u := clampf((x - _t_seis) / wait, 0.0, 1.0)
		var gain := -39.6 + 4.8 * u - 5.0 * (1.0 - _k)
		_ev(x, "wait_ev", "bunker/" + String(item[0]), String(item[1]),
				gain + float(item[2]), 0.87 + 0.17 * _choice(key + 1))
		if _room_score != 3 and _choice(key + 2) > 0.54:
			index = (index + 2) % sounds.size()
			var other: Array = sounds[index]
			_ev(x + 0.37 + 0.95 * _choice(key + 3), "wait_reply", "bunker/" + String(other[0]),
					String(other[1]), gain - 3.9 + float(other[2]), 0.9 + 0.16 * _choice(key + 4))
		# A quiet intake can break a very long silence while the heart fades.
		if _k > 0.35 and x > last_breath + 33.0 and x < T - 19.0 and _choice(key + 5) > 0.25:
			last_breath = x + 3.0 + _choice(key + 6)
			_ev(last_breath, "soft_breath", "body/breath_soft", "Body",
					-41.0 + 1.9 * _k, 0.92 + 0.12 * _choice(key + 3))
		x += 9.0 + 12.8 * _choice(key + 7) + (4.4 if _room_score == 3 else 0.0)


## These seven hard sync points belong to the same objects as the room
## animation. Vary the small sounds between them, leaving their timing alone.
func _room_actions(T: float, wait: float) -> void:
	if external_mic or _psi <= 0.0:
		return
	var weight := clampf(pow(_psi / 1.8, 0.41), 0.0, 1.0)
	var level := linear_to_db(maxf(weight, 0.00001))
	var touch := 0.42 * level
	_ev(_t_seis + 0.18, "pencil_roll", "bunker/pencil_roll", "Desk", -29.5 + touch, 1.0)
	_ev(_t_seis + 0.92, "cup_tap", "bunker/cup_tap", "Desk", -25.0 + touch, 1.0)
	_ev(T + 0.077, "pane", "bunker/pane", "Window", -23.0 + touch, 1.0)
	_ev(T + 0.31, "door_catch", "bunker/catch", "Door", -17.5 + touch, 1.0)
	_ev(T + 7.40, "pencil_land", "bunker/pencil_land", "Desk", -26.0 + 0.15 * level, 1.0)
	_ev(T + 7.53, "pencil_skip", "bunker/pencil_skip", "Desk", -30.0 + 0.15 * level, 1.0)
	_ev(T + 7.60, "pencil_stop", "bunker/pencil_stop", "Desk", -33.0 + 0.15 * level, 1.0)
	_ev(T + RoomCues.GRIT, "grit", "bunker/grit", "Window", -28.0 + touch, 1.0)
	var transfer := RoomCues.transfer(T)
	if transfer > .05:
		_ev(T + RoomCues.STARTER, "starter", "bunker/starter", "Lamp", -26.1 + linear_to_db(transfer), 1.)
	if _room_score != 3:
		_ev(T + RoomCues.LINK, "chain_stop", "bunker/chain_stop", "Lamp", -30.0+touch, 1.)
	if _room_score == 0:
		_ev(T + 4.72, "cool", "bunker/tick_b", "Desk", -29.0 + touch, 0.85)
		_ev(T + 5.49, "cool", "bunker/tick_a", "Desk", -33.0 + touch, 0.91)
	elif _room_score == 1:
		_ev(T + 5.27, "cool", "bunker/light_wire", "Lamp", -30.0 + touch, 0.87)
	elif _room_score == 2:
		_ev(T + 4.58, "cool", "bunker/strain", "Door", -29.0 + touch, 0.86)
	for line: Array in ROOM_SCORES[_room_score]:
		var before := float(line[0])
		if wait < before + 4.8:
			continue
		var tone := _vnoise(before, _gseed + 2.4)
		_ev(T - before, "listen", "bunker/" + String(line[1]), String(line[2]),
				float(line[3]) - 5.0 * (1.0 - _k), 1.0 + 0.09 * tone)


## Late layout completion changes the exterior track only. Keep the old play
## cursors intact so a new array of range events never restarts the entire take.
func set_range(fires: int, first_heard: float, ducks: Array) -> void:
	range_fires = fires
	range_fire_t0 = first_heard
	range_ducks = ducks
	_fire_db = -80.0
	_fire_t = INF
	if range_fires > 0 or (_nuclear and _w >= 1.0):
		var start := _t_shock + 5.0
		_fire_t = maxf(start, range_fire_t0) if range_fires > 0 else start
		_fire_db = clampf(_lr - 29.0 + 2.0 * _lg(float(range_fires) + 1.0), -42.0, -32.0) if range_fires > 0 else clampf(_lr - 31.0, -42.0, -38.0)


static func _lg(x: float) -> float:
	return log(x) / log(10.0)


## Heartbeat amplitude 0..1 at age x: in from ~2 s (after the flash silence); ducked ~8 dB for 2.5 s
## at the ground jolt; a long wait calms it and fades it out, it comes back in the last 14 s; after
## the arrival it holds 1..5 s by the tension and fades.
func _heart_amp(x: float) -> float:
	var T := _t_shock
	var a := smoothstep(1.9, 3.2, x)
	if T > 30.0:
		a *= maxf(1.0 - smoothstep(18.0, 28.0, x), smoothstep(T - 14.0, T - 6.0, x))
	var dk := smoothstep(_t_seis - 0.3, _t_seis, x) * (1.0 - smoothstep(_t_seis + 2.2, _t_seis + 2.8, x))
	a *= 1.0 - 0.6 * dk
	var hold := 1.0 + 4.0 * _k
	if x > T + hold:
		a *= exp(-(x - T - hold) / (2.0 + 3.0 * _k))
	return a


## Heart rate (beats per minute) at age x: peak 92 + 30 k at the arrival.
func _bpm(x: float) -> float:
	var T := _t_shock
	var b := lerpf(72.0 + 10.0 * _k, 80.0 + 12.0 * _k, smoothstep(2.0, 6.0, x))
	if T > 30.0:
		b = lerpf(b, 78.0, smoothstep(10.0, 25.0, x))
	b = lerpf(b, 92.0 + 30.0 * _k, smoothstep(T - 10.0, T - 0.5, x))
	if x > T:
		b = lerpf(96.0 + 28.0 * _k, 84.0, smoothstep(T, T + 6.0 + 10.0 * _k, x))
	return b


func _ev(t: float, id: String, asset: String, bus: String, lufs: float, pitch: float) -> void:
	if external_mic and bus in ROOM_BUSES:
		return
	if not SoundBank.has(asset):
		return
	if bus == "Bunker":
		if asset.begins_with("bunker/door") or asset.contains("creak"):
			bus = "Door"
		elif asset.contains("lamp") or asset.contains("chain"):
			bus = "Lamp"
		elif asset.contains("tick") or asset.contains("geiger"):
			bus = "Desk"
		elif asset.contains("dust") or asset.contains("patter"):
			bus = "Window"
	if id == "jolt_hb":
		bus = "Harmonics"
	_events.append({"t": t, "id": id, "asset": asset, "st": SoundBank.stream(asset), "pre": SoundBank.pre_roll(asset),
			"bus": bus, "db": SoundBank.vol(asset, lufs), "pitch": pitch, "fired": false})


func _ev_st(t: float, id: String, label: String, st: AudioStream, pre: float, bus: String, db: float, pitch: float) -> void:
	if id == "hb":
		bus = "Harmonics"
	_events.append({"t": t, "id": id, "asset": label, "st": st, "pre": pre, "bus": bus, "db": db, "pitch": pitch, "fired": false})


## On a short wait the initial floor noise, desk, breath and exterior
## fronts can all overlap. Keep the floor legible, settle into the room
## and restore the whole mix before the first attack.
func room_trim(age: float) -> float:
	if not active or external_mic:
		return 0.0
	var x := age - _t_shock
	if x >= 0.0:
		return -_contact_trim * smoothstep(0.018, 0.061, x) * (1.0 - smoothstep(0.481, 0.565, x))
	var gap := _t_shock - _t_seis
	var weight := smoothstep(0.75, 1.8, gap) * (1.0 - smoothstep(7.5, 17.0, gap))
	weight *= smoothstep(-37.0, -30.0, _l_seis)
	if weight <= 0.0:
		return 0.0
	var tight := 1.0 - smoothstep(2.4, 5.75, gap)
	var lead := age - _t_seis
	var depth := lerpf(2.1 + 4.45 * tight, 6.6 + 0.9 * tight, smoothstep(0.15, 0.62, lead))
	var back := lerpf(-0.90, -0.067, tight)
	var full := lerpf(-0.09, -0.012, tight)
	return -weight * depth * smoothstep(-0.48, -0.08, lead) * (1.0 - smoothstep(back, full, x))


## Drives the soundtrack (explosion age in game seconds); slow: the slow-motion pitch factor.
func update(age: float, slow: float, seeking := false) -> void:
	if not active:
		return
	_slow = slow
	if not _clock_logged:
		_clock_logged = true
		if log_events:
			print("AUDIO2 clock frame=%d age=%.5f" % [Engine.get_process_frames(), age])
	var backwards := age < _age - 1.0e-4
	for b: String in _poly:
		(_poly[b] as AudioStreamPlayer).pitch_scale = slow
	if not backwards:
		while _next < _events.size():
			var ev: Dictionary = _events[_next]
			var t0 := float(ev["t"]) - float(ev["pre"])
			if age < t0:
				break
			ev["fired"] = true
			_next += 1
			_fire(ev, age - t0, age, seeking)
	_update_buses(age)
	_age = age


func _fire(ev: Dictionary, late: float, age: float, seeking: bool) -> void:
	var st: AudioStream = ev["st"]
	var pitch := float(ev["pitch"])
	var pre := float(ev["pre"])
	var off := maxf(pre + (late - pre) * pitch, 0.0)
	if ev["id"] == "nwave" or ev["id"] == "hb":
		off = SoundBank.attack_offset(pre, late, pitch, seeking)
	if st == null or off >= st.get_length():
		return
	var pl: AudioStreamPlayer = _poly[String(ev["bus"])]
	if world_muted and String(ev["bus"]) == "World":
		return
	if not pl.playing:
		pl.play()
	var pb := pl.get_stream_playback() as AudioStreamPlaybackPolyphonic
	if pb == null:
		return
	var id := pb.play_stream(st, off, float(ev["db"]), pitch)
	if id == AudioStreamPlaybackPolyphonic.INVALID_ID:
		refused += 1
		if log_events:
			print("AUDIO2 ev refused t=%.4f %s bus %s" % [age, ev["id"], ev["bus"]])
		return
	drama_log.append([age, ev["id"], ev["asset"], float(ev["db"]), pitch, late - float(ev["pre"])])
	if log_events and String(ev["id"]) != "geiger":
		print("AUDIO2 ev t=%.4f %s (%s) bus %s %.1f dB pitch %.2f late %.4f" % [age, ev["id"], ev["asset"], ev["bus"],
				float(ev["db"]), pitch, late - float(ev["pre"])])


## Bus envelopes (flash silence on Ambience and Rocket, pre-duck on Duck) and the loop levels at age
## `age`.
func _update_buses(age: float) -> void:
	var T := _t_shock
	var x := age
	# flash: the world drops 32 dB (nuclear; conventional 26 dB) in 50 ms and holds a real silence for
	# FLASH_HOLD s (review c1 issue 2); then it comes partly back (-14 / -8 dB); over a long wait
	# toward -8 dB from 20-30 s (review c2 issue 6: the outside returns on every wait over 30 s). A
	# faint flash (k < FLASH_SOFT_K) only dips 6-12 dB, no hold (review c2 issue 11).
	var fk := clampf(0.6 + _k, 0.8, 1.0)
	var drop := float(FLASH_DROP[0] if _nuclear else FLASH_DROP[1]) * fk
	var rec := (-14.0 if _nuclear else -8.0) * fk
	if x < T:
		rec = lerpf(rec, -8.0 * fk, smoothstep(20.0, 30.0, x))
		# a long wait: as the rumble grows the world recedes (4 dB over 45..62 % of the wait), so the
		# last third rises out of a quieter floor
		var W := T - _t_seis
		if W > 30.0:
			rec -= 4.0 * fk * smoothstep(_t_seis + 0.45 * W, _t_seis + 0.62 * W, x)
			if _room_score == 3 and not external_mic:
				rec -= 8.0 * smoothstep(T - 11.0, T - 4.8, x)
	var amb_db := _flash_env(x, drop, rec)
	_set_bus("Ambience", amb_db)
	# the rocket (and the whistle) are cut by the flash and never come back
	_set_bus("Rocket", (drop * minf(x / 0.05, 1.0)) if x >= 0.0 else 0.0)
	# All beds and the short reverse swell take a sharp dip before the hit.
	# The second part of the curve keeps the outside quiet under the recording.
	var depth := 12.0 * clampf(_k * 1.5, 0.0, 1.0)
	var duck := 0.0
	if x >= T - 0.75:
		var pause := 1.0 + 1.18 * smoothstep(4.0, 12.0, T - _t_seis)
		duck = -depth * smoothstep(T - 0.75, T - 0.37, x) * lerpf(pause, 1.0, smoothstep(T, T + 0.2, x))
		if x > T + 1.5:
			duck = lerpf(-depth, -0.5 * depth, smoothstep(T + 1.5, T + 4.5, x))
	elif _t_seis > 3.0 and x >= _t_seis - 1.85:
		duck = -3.2 * smoothstep(_t_seis - 1.85, _t_seis - 0.55, x) * (1.0 - smoothstep(_t_seis, _t_seis + 0.44, x))
	_set_bus("Duck", duck)
	# precursor rumble: the seismic burst decaying (5 s), gone before its 10 s loop would come round
	# (review c2 issue 10: no bed repeats)
	var g := 0.0
	if _l_seis > -52.0 and x >= _t_seis and x < T - 0.06:
		var xs := x - _t_seis
		g = smoothstep(0.0, 0.4, xs) * exp(-xs / 5.0) * (1.0 - smoothstep(7.0, 9.8, xs)) * db_to_linear(_l_seis - 8.0)
	_loop("precursor", g, x - _t_seis)
	# Let the room settle before a steep final rise. For a very long wait
	# keep that last movement short enough to preserve a quiet middle.
	var gw := 0.0
	if _l_seis > -60.0 and x >= _t_seis and x < T - 0.06 and T - _t_seis > 0.5:
		var u := clampf((x - _t_seis) / (T - _t_seis), 0.0, 1.0)
		var db := lerpf(-46.0, _wait_end, smoothstep(0.45, 1.12, u))
		if T - _t_seis > 60.0:
			# Let the rumble breathe gently in the middle of a long wait.
			var middle := smoothstep(_t_seis + 9.0, _t_seis + 25.0, x) * (1.0 - smoothstep(T - 25.0, T - 10.0, x))
			db += 1.35 * middle * _vnoise((x - _t_seis) / 5.7, _gseed + _take * 0.041)
		var accent := smoothstep(T - 5.65, T - 2.3, x)
		db += 6.8 * accent * smoothstep(12.0, 25.0, T - _t_seis) * smoothstep(0.33, 0.7, _k)
		gw = smoothstep(0.0, 1.5, x - _t_seis) * db_to_linear(db)
	_loop("wait", gw, x - _t_seis)
	# afterwind toward the cloud from T+4, gusting (seeded value noise of the age: no period),
	# swelling over 10-30 s
	var aw := 0.0
	if _aw_db > -79.0 and x > T + 4.0:
		var xa := x - T - 4.0
		var gust := 0.65 * _vnoise(xa / 3.1, _gseed) + 0.35 * _vnoise(xa / 1.3, _gseed + 17.0)
		aw = smoothstep(0.0, 6.0, xa) * db_to_linear(_aw_db - 4.0 + 4.0 * smoothstep(6.0, 26.0, xa) + 3.0 * gust)
		# Let the foreground gusts fall away, leaving scattered fires.
		aw *= db_to_linear(-9.0 * smoothstep(42.0, 165.0, xa))
	_loop("afterwind", aw, x - T - 4.0)
	# Clear a little space for the leading transient and for the pencil
	# hitting the floor. The swell after the crest comes from the same take.
	var sd := 0.0
	if x >= T - 0.045 and x < T + 0.095:
		sd = SMP_DUCK_DB * (1.0 - smoothstep(T + 0.035, T + 0.095, x))
	elif x > T + 0.65:
		sd = _mid_lift * smoothstep(T + 0.65, T + 1.22, x) * (1.0 - smoothstep(T + 1.54, T + 2.45, x))
		sd += _rec_recede * smoothstep(T + 1.85, T + 3.3, x)
	if x >= T - 0.045 and x < T + 0.46:
		# This is where the recorded front, door and concrete overlap.
		# Give the transients room before the output limiter has to act.
		var fade_end := 0.29 if _close_lift > 0.0 else 0.46
		sd -= _front_space * smoothstep(T + 0.018, T + 0.072, x)
		sd += _front_space * smoothstep(T + fade_end - 0.08, T + fade_end, x)
	if _close_lift > 0.0:
		sd += _close_lift * smoothstep(T + 0.268, T + 0.33, x) * (1.0 - smoothstep(T + 0.58, T + 1.92, x))
	# the roar, the echoes and the recording's tail ducked under the range clusters heard after
	# T+1.2 (review c2 issue 5): depth and length from RangeAudio, 15 ms in, 120 ms out
	var rd := _range_duck(x)
	if x > T + 1.2:
		if rd < 0.0:
			sd = minf(sd, rd)
		if not external_mic:
			var room_gap := smoothstep(T + 6.9, T + 7.33, x) * (1.0 - smoothstep(T + 7.65, T + 8.3, x))
			rd -= 4.0 * room_gap
			sd -= 3.0 * room_gap
	_set_bus("BlastSmp", sd)
	var close := _k * (1.0 - smoothstep(T + 5.0, T + 8.75, x))
	_set_bus("Roar", rd - (2.6 + 2.5 * _broad) * close + _roar_ride(x - T - 2.0))
	_set_bus("Echo", rd - 1.6 * close)
	var fg := 0.0
	if _fire_db > -79.0 and x > _fire_t:
		fg = smoothstep(0.0, 15.0, x - _fire_t) * db_to_linear(_fire_db)
		var embers := x - maxf(_fire_t, T)
		var air := 2.8 * _vnoise(embers / 5.9, _gseed + 0.23) - 0.9
		fg *= db_to_linear(air * smoothstep(41.0, 57.0, embers))
	_loop("fires", fg, x - _fire_t)


## The flash envelope (dB) at age x of a world dropping by `drop` and coming back to `rec`: a real
## silence held FLASH_HOLD s, back with a 4 s time constant; a faint flash (k < FLASH_SOFT_K) dips
## 6-12 dB with no hold and is back within ~1.5 s (review c2 issue 11).
func _flash_env(x: float, drop: float, rec: float) -> float:
	if x < 0.0:
		return 0.0
	if _flash_soft:
		var dip := -6.0 - 6.0 * clampf(_k / FLASH_SOFT_K, 0.0, 1.0)
		if x < 0.05:
			return dip * x / 0.05
		return lerpf(dip, maxf(rec, dip) * 0.35, 1.0 - exp(-(x - 0.05) / 1.5))
	if x < 0.05:
		return drop * x / 0.05
	if x < FLASH_HOLD + 0.05:
		return drop
	return lerpf(drop, rec, 1.0 - exp(-(x - FLASH_HOLD - 0.05) / 4.0))


## The room tone includes transformer harmonics. Its supply follows
## Bunker.update_lamps on the shared clock, including the red reserve
## light. The air in the room remains when all ordinary lights die.
func _power_gain(seconds: float) -> float:
	if seconds < 0.0 or _psi < 0.3:
		return 1.0
	var health := clampf(1.0 - (_psi - 0.5) / 3.0, 0.0, 1.0)
	var level := health
	if seconds < 3.0 + _psi:
		var h := absf(fmod(sin(floorf(seconds * 12.0) * 12.9898 + 4.1) * 43758.5453, 1.0))
		if h < 0.35:
			level *= h / 0.35 * 0.6
	var reserve := 0.0
	if health < 0.6:
		reserve = (1.0 - health) * (0.075 + 0.055 * sin(seconds * 6.0))
	return 0.16 + 0.84 * level + reserve


## The flash envelope briefly drops even the room's own air.
func _room_env(x: float) -> float:
	if not active or x < 0.0:
		return 0.0
	var fk := clampf(0.6 + _k, 0.8, 1.0)
	var drop := float(FLASH_DROP[0] if _nuclear else FLASH_DROP[1]) * fk
	if _flash_soft:
		return _flash_env(x, drop, 0.0)
	if x < 0.05:
		return drop * x / 0.05
	if x < FLASH_HOLD + 0.05:
		return drop
	return drop * (1.0 - smoothstep(FLASH_HOLD + 0.05, FLASH_HOLD + 1.2, x))


## The range ducks at age x (dB, <= 0).
func _range_duck(x: float) -> float:
	var rd := 0.0
	for dk: Array in range_ducks:
		var t0 := float(dk[0])
		if t0 > x + 0.02:
			break
		var dur := float(dk[2])
		if x < t0 + dur + 0.12:
			var a := smoothstep(t0 - 0.015, t0, x) * (1.0 - smoothstep(t0 + dur, t0 + dur + 0.12, x))
			rd = minf(rd, -float(dk[1]) * a)
	return rd


## Smooth seeded value noise in -1..1 (no period): a pure function of x and the seed.
static func _vnoise(x: float, seed: float) -> float:
	var i := floorf(x)
	var f := x - i
	var a := fposmod(sin(i * 12.9898 + seed * 78.233) * 43758.5453, 1.0) * 2.0 - 1.0
	var b := fposmod(sin((i + 1.0) * 12.9898 + seed * 78.233) * 43758.5453, 1.0) * 2.0 - 1.0
	return lerpf(a, b, f * f * (3.0 - 2.0 * f))


## Ambience beds (every frame, with or without an explosion): fade in/out with set_ambience; gusts on
## the wind (seeded value noise of the ambience clock: no period); a vehicle across the range now and
## then (by day); the insects stop at the flash and, on a wait over 30 s, come back weakly after
## 20-30 s; the bunker's room tone under everything.
func process_ambience(delta: float, tod: String) -> void:
	_tod = tod
	_amb_t = maxf(_age, 0.0) if active else _amb_t + delta
	_amb_gain = move_toward(_amb_gain, 1.0 if _amb_on else 0.0, delta / 1.5)
	var lv: Dictionary = AMB.get(tod, AMB["noon"])
	for id: String in ["amb_wind", "amb_mach", "amb_insects"]:
		var g := 0.0
		if lv.has(id):
			g = _amb_gain * db_to_linear(float(lv[id]))
			if id == "amb_wind":
				var gu := 0.6 * _vnoise(_amb_t / 4.3, 3.0) + 0.4 * _vnoise(_amb_t / 1.7, 11.0)
				g *= db_to_linear(3.5 * gu)
			if id == "amb_insects" and active and _age >= 0.0:
				var back := 0.6 * smoothstep(20.0, 30.0, _age) if _insects_back and _age < _t_shock else 0.0
				g *= maxf(1.0 - smoothstep(0.0, 0.4, _age), back)
			if id == "amb_mach" and active and _age > _t_shock:
				var loss := smoothstep(0.2, 1.6, _psi)
				g *= 1.0 - loss * smoothstep(0.05, 2.4, _age - _t_shock)
		_loop(id, g, _amb_t)
	var room := _amb_gain * db_to_linear(ROOM_LUFS + _room_env(_age))
	if active:
		room *= _power_gain(_age - _t_shock)
	_loop("room", 0.0 if external_mic else room, _amb_t)
	if not active:
		_set_bus("Ambience", 0.0)
		_set_bus("Duck", 0.0)
		_set_bus("Rocket", 0.0)
	# traffic on the range roads (not once the flash has come)
	if _amb_gain > 0.5 and tod in TRAFFIC and _amb_t >= _veh_next and not (active and _age >= 0.0):
		_play_now("Ambience", "amb/vehicle_far", -33.0 + 3.0 * fposmod(sin(float(_veh_n) * 7.7) * 91.3, 1.0), 0.95 + 0.1 * fposmod(float(_veh_n) * 0.618, 1.0))
		_veh_n += 1
		_veh_next = _amb_t + 25.0 + 20.0 * fposmod(sin(float(_veh_n) * 3.1) * 517.7, 1.0)


## The bunker radio during the flight: a squelch at -10 s, time pips at -5..-1 s (t: seconds to the
## detonation, from main.gd while the weapon flies).
func flight_update(t: float) -> void:
	if external_mic:
		return
	if t <= 0.0 or t > 12.0:
		_pip_last = -1 if t > 12.0 else _pip_last
		return
	var s := int(ceil(t))
	if s == _pip_last:
		return
	_pip_last = s
	if s == 10:
		_play_now("Ambience", "amb/radio_squelch", -33.0, 1.0)
	elif s >= 1 and s <= 5:
		_play_now("Ambience", "amb/radio_pip", -31.0 if s > 1 else -29.0, 1.0 if s > 1 else 0.5)


## Plays a bank asset right away on a polyphonic bus player (ambience details outside the schedule).
func _play_now(bus: String, asset: String, lufs: float, pitch: float) -> void:
	if not SoundBank.has(asset) or not _poly.has(bus):
		return
	var pl: AudioStreamPlayer = _poly[bus]
	if not pl.playing:
		pl.play()
	var pb := pl.get_stream_playback() as AudioStreamPlaybackPolyphonic
	if pb != null:
		pb.play_stream(SoundBank.stream(asset), 0.0, SoundBank.vol(asset, lufs), pitch)
		if log_events:
			print("AUDIO2 amb %s %.1f LUFS at %.2f" % [asset, lufs, _amb_t])


## The wait recording lasts just over a minute. Vary its clock gently so
## later passes never repeat a previous waveform. The derivative gives the
## playback rate. Evaluating the position directly also works after a seek.
func _wait_cursor(seconds: float, shift := 0.0) -> Vector2:
	var phase := fposmod(_gseed + float(_take) * 0.618034 + shift, TAU)
	var a := seconds * 0.1275 + phase
	var b := seconds * 0.2031 - phase * 0.7
	var c := seconds * 0.317 + phase * 2.0
	var offset := 0.102 * (sin(a) - sin(phase)) + 0.037 * (sin(b) + sin(phase * 0.7))
	offset += 0.017 * (sin(c) - sin(phase * 2.0))
	var rate := 1.0 + 0.102 * 0.1275 * cos(a) + 0.037 * 0.2031 * cos(b) + 0.017 * 0.317 * cos(c)
	return Vector2(seconds + offset, rate)


## Give the two long beds different playback clocks after their first
## forty seconds. The slope of the blend keeps the seek and play
## positions in agreement during the transition.
func _weather_cursor(seconds: float, shift: float) -> Vector2:
	var x := seconds - 40.0
	if x <= 0.0:
		return Vector2(seconds, 1.0)
	var c := _wait_cursor(x, shift)
	var t := minf(1.0, x / 11.0)
	var weight := smoothstep(0.0, 1.0, t)
	var offset := c.x - x
	var derivative := 6.0 * t * (1.0 - t) / 11.0
	var speed := lerpf(1.0, c.y, weight) + derivative * offset
	return Vector2(seconds + weight * offset, speed)


## Plays loop `id` at linear loudness g (LUFS as a linear factor); stops it below -70 dB.
func _loop(id: String, g: float, x: float) -> void:
	var pl: AudioStreamPlayer = _loop_pl[id]
	if pl.stream == null:
		return
	if world_muted and String(LOOPS[id][1]) == "World":
		g = 0.0
	if g < db_to_linear(-70.0):
		if pl.playing:
			pl.stop()
		return
	pl.volume_db = SoundBank.vol(String(LOOPS[id][0]), linear_to_db(g))
	if id == "wait" and _t_shock - _t_seis > 60.0:
		var cursor := _wait_cursor(maxf(x, 0.0))
		x = cursor.x
		pl.pitch_scale = _slow * cursor.y
	elif id == "afterwind" or id == "fires":
		var cursor := _weather_cursor(maxf(x, 0.0), 0.71 if id == "fires" else 3.61)
		x = cursor.x
		pl.pitch_scale = _slow * cursor.y
	else:
		pl.pitch_scale = _slow
	if not pl.playing:
		pl.stream_paused = false
		pl.play(fposmod(maxf(x, 0.0), pl.stream.get_length()))


func _set_bus(bus: String, db: float) -> void:
	var amp: AudioEffectAmplify = envelopes.get(bus)
	if amp != null:
		if not is_equal_approx(amp.volume_db, db):
			amp.volume_db = db
		return
	var i := AudioServer.get_bus_index(bus)
	if i > 0:
		AudioServer.set_bus_volume_db(i, db)


func set_paused(p: bool) -> void:
	for c in get_children():
		if c is AudioStreamPlayer:
			(c as AudioStreamPlayer).stream_paused = p


func stop() -> void:
	active = false
	_events.clear()
	rewind()
	_amb_t = 0.0
	_veh_next = 6.0
	_veh_n = 0
	_pip_last = -1
	_slow = 1.0


func rewind() -> void:
	_next = 0
	drama_log.clear()
	_age = -1.0e9
	for ev: Dictionary in _events:
		ev["fired"] = false
	for b: String in _poly:
		(_poly[b] as AudioStreamPlayer).stop()
	for id: String in _loop_pl:
		var pl: AudioStreamPlayer = _loop_pl.get(id)
		if pl:
			pl.stop()
			pl.stream_paused = false
	_set_bus("Ambience", 0.0)
	_set_bus("Duck", 0.0)
	_set_bus("Rocket", 0.0)
	_set_bus("BlastSmp", 0.0)
	_set_bus("Roar", 0.0)
	_set_bus("Echo", 0.0)
	refused = 0


## Everything off (movie end, exit).
func stop_everything() -> void:
	stop()
	for c in get_children():
		if c is AudioStreamPlayer:
			(c as AudioStreamPlayer).stop()


func describe() -> String:
	var s := "AUDIO2 plan k=%.2f lufs=%.1f t_seis=%.2f t_shock=%.2f t_neg=%.2f l_seis=%.1f wait_end=%.1f geiger=%.1f afterwind=%.1f fires=%.1f@%.1f" % [
			_k, _lufs, _t_seis, _t_shock, _t_neg, _l_seis, _wait_end, _geiger_db, _aw_db, _fire_db, _fire_t]
	for ev: Dictionary in _events:
		if String(ev["id"]) != "heart" and String(ev["id"]) != "geiger":
			s += "\n  ev2 %-12s %-22s t=%8.3f %-6s %6.1f dB" % [ev["id"], ev["asset"], ev["t"], ev["bus"], ev["db"]]
	s += "\n  heartbeats: %d, geiger clicks: %d" % [_events.filter(func(e: Dictionary) -> bool: return String(e["id"]) == "heart").size(),
			_events.filter(func(e: Dictionary) -> bool: return String(e["id"]) == "geiger").size()]
	return s

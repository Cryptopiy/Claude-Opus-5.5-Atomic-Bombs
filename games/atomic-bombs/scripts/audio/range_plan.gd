extends RefCounted
## Worker-side layout to voice conversion. All inputs are read-only snapshots and
## only this plan is mutated. Audio streams and scene nodes stay on the main thread.
## RangeAudio: the range's destruction heard from the bunker (docs/v2/SOUND_V2.md, "Range").
##
## Every range event (range_events_stub.gd: failure or ignition time, position, type, size) is heard
## at t + |pos - listener| / c. Its level comes from a source level per type (dB SPL at 100 m) with
## spherical spreading and ISO 9613-1 absorption (at 1 kHz near, 500 Hz far, 250 Hz very far: the
## band the bus still passes), mapped to a voice loudness (LUFS = K + 0.6 (L - 100)); for the bunker
## view a dramatic floor lifts the whole list (up to FLOOR_MAX_DB) until its loudest voice after the
## arrival's masking reaches FLOOR_LUFS (review c1 issue 12); the distance band picks the bus
## (RangeNear < 300 m, RangeMid < 1 km low-passed 3 kHz, RangeFar < 3 km 1.2 kHz, RangeVFar 450 Hz).
## Events of the same type, band, sector (45 deg; 90 deg very far) and time bin (20 ms; 40 / 60 ms
## far / very far) are merged into one cluster (energy sum): a town of windows becomes a cascade, not
## a thousand voices. Under the arrival itself ([t_shock - 0.3, t_shock + 1.2] s) at most MASK_KEEP
## voices play (the blast masks the rest). Each distance band has a centre and two side players.
## Their pan follows the fixed microphone's right axis, independently of camera cuts and zoom.
## Everything is a pure function of the explosion age plus the static event list.
##
## v2 review c2 (issues 4, 5):
##   - polyphony POLYPHONY (Godot refuses a voice when every slot is busy: c11 lost 17-54 % of them);
##     the schedule is built against concurrency (every voice holds its slot for its asset's length):
##     at most CONC_MAX voices overlap per band, an overflowing voice is merged (energy sum) into the
##     band's latest accepted voice (the cascade / collapse bed it belongs to); play_stream's result is
##     checked and a refused voice is logged ("AUDIO2 range refused");
##   - clusters of MICRO_MIN_N or more events are split into 2-4 micro-clusters 30-120 ms apart (a
##     cascade, not one smooth hit);
##   - a 1-3 kHz presence transient (range/presence_*) on RangeMid for the big clusters of the far
##     bands (their low-passes left nothing a small speaker or the ear picks out of the roar);
##   - a failed structure keeps collapsing: 2-4 debris voices over 0.4-4 s after each big cluster;
##   - duck_list(): the clusters heard after t_shock + 1.2 s above DUCK_MIN_LUFS, for SoundDrama to
##     duck the roar, the echoes and the recording's tail 3-6 dB for 150-300 ms under each;
##   - the dramatic floor raised to FLOOR_LUFS -24 (lift up to 20 dB).

const RangeEvents = preload("res://scripts/audio/range_events_stub.gd")
const SoundBank = preload("res://scripts/audio/sound_bank.gd")
const BlastDSP = preload("res://scripts/audio/blast_dsp.gd")

const C := 343.0
const BANDS := ["RangeNear", "RangeMid", "RangeFar", "RangeVFar"]
const SIDES := ["", "_L", "_R"]
const PAN := [0.55, 0.47, 0.36, 0.25]
const BAND_R := [300.0, 1000.0, 3000.0]
## Source level (dB SPL at 100 m) of one event of size 1, and its sound variants.
const SRC := {
	"glass": [96.0, ["range/glass_a", "range/glass_b"]],
	"wood": [104.0, ["range/wood_a", "range/wood_b"]],
	"masonry": [108.0, ["range/masonry_a", "range/masonry_b"]],
	"metal_light": [100.0, ["range/metal_light"]],
	"metal_heavy": [108.0, ["range/metal_heavy"]],
	"metal_groan": [100.0, ["range/metal_groan"]],
	"tree": [100.0, ["range/tree_a", "range/tree_b"]],
	"wire": [94.0, ["range/wire"]],
	"powerline": [96.0, ["range/powerline"]],
	"tank": [112.0, ["range/tank"]],
	"fire_ignite": [94.0, ["range/fire_ignite"]],
}
## Many windows in one cluster: the cascade instead of a single break.
const CASCADE_N := 6
const K_LUFS := -30.0
const MAX_LUFS := -18.0
## Quieter voices are not scheduled (inaudible under the mix; they only took polyphony slots).
const MIN_LUFS := -56.0
## Absorption frequency per band (Hz): what the band's low-pass still lets through.
const BAND_F := [1000.0, 1000.0, 500.0, 250.0]
## Merge bins per band: time (s) and sectors around the listener.
const BIN_S := [0.02, 0.02, 0.04, 0.06]
const SECTORS := [8, 8, 8, 4]
## Dramatic floor: the loudest voice heard after the arrival's masking reaches this (LUFS), the
## whole list lifted by at most FLOOR_MAX_DB.
## (v2 review c2 issue 5: -30 -> -24 LUFS, lift up to 20 dB: the destruction was not perceptible in
## the mix)
const FLOOR_LUFS := -24.0
const FLOOR_MAX_DB := 20.0
const MAX_VOICES := 480
const MASK_KEEP := 8
const POLYPHONY := 128
const CONC_MAX := POLYPHONY - 8
## Micro-clusters: a cluster of >= MICRO_MIN_N events plays as 2..MICRO_MAX voices 30-120 ms apart.
const MICRO_MIN_N := 3
const MICRO_MAX := 4
## Presence layer of the far bands' big clusters (1-3 kHz transients on RangeMid).
const PRESENCE := ["range/presence_a", "range/presence_b", "range/presence_c"]
const PRESENCE_MIN_LUFS := -46.0
const PRESENCE_DB := -4.0
const PRESENCE_TYPES := ["glass", "wood", "masonry", "metal_light", "metal_heavy", "metal_groan", "tree", "powerline", "tank"]
## Roar / echo ducks under the clusters heard after t_shock + 1.2 s.
const DUCK_MIN_LUFS := -40.0
## A failed structure keeps collapsing (v2 review c2 issue 5): every cluster of these types at
## AFTER_MIN_LUFS or more is followed by 2-4 smaller debris voices over the next 0.4-4 s (beams,
## masonry and glass falling back), each AFTER_DB lower than the one before.
const AFTER_TYPES := ["wood", "masonry", "metal_heavy", "metal_light", "tank", "tree"]
const AFTER_MIN_LUFS := -40.0
const AFTER_DB := -3.0

var log_events := false
## Scheduled voices: {t, asset, band, db, lufs, pitch, fired, n, type}
var voices: Array = []
## Ignitions heard (for the distant-fires bed): count and the first time.
var fire_count := 0
var fire_t0 := INF
## The dramatic floor's lift of the last schedule (dB).
var floor_db := 0.0
## Concurrency report of the last schedule: voices merged into a bed for lack of a slot, the peak
## number of overlapping voices per band, micro-cluster and presence voices; refused at run time.
var merged := 0
var peak_conc: Array = [0, 0, 0, 0]
var n_micro := 0
var n_presence := 0
## [t, depth_db, dur_s] for SoundDrama (sorted by t).
var ducks: Array = []

static func _hash01(x: float) -> float:
	return fposmod(sin(x * 12.9898 + 78.233) * 43758.5453, 1.0)


## Builds the voice list for an explosion: events from RangeEvents.collect, listener position,
## arrival time at the bunker, relative humidity (0..1).
func build(input: Array, listener: Vector3, t_shock: float, humidity: float,
		right: Vector3, normalize: bool) -> void:
	var events := RangeEvents.normalize(input) if normalize else input
	var start_us := Time.get_ticks_usec()
	var rh := clampf(humidity, 0.05, 1.0) * 100.0
	var ab: Array[float] = []
	for f: float in BAND_F:
		ab.append(BlastDSP.iso9613_db_per_m(f, 15.0, rh))
	var clusters := {}
	fire_count = 0
	fire_t0 = INF
	for e: Dictionary in events:
		var ty := String(e["type"])
		if not SRC.has(ty):
			continue
		var pos: Vector3 = e["pos"]
		var d := pos - listener
		var distance := d.length()
		# The gain has a near-field floor. Time remains continuous down to the microphone.
		var r := maxf(distance, 10.0)
		var t_hear := float(e["t"]) + distance / C
		var band := 3
		for i in BAND_R.size():
			if r < float(BAND_R[i]):
				band = i
				break
		var size := maxf(float(e.get("size", 1.0)), 0.01)
		var l_spl := float(SRC[ty][0]) + 10.0 * log(size) / log(10.0) - 20.0 * log(r / 100.0) / log(10.0) - ab[band] * r
		if ty == "fire_ignite":
			fire_count += 1
			fire_t0 = minf(fire_t0, t_hear)
		var ns := int(SECTORS[band])
		var sector := int(floor((atan2(d.x, d.z) + PI) / (TAU / float(ns)))) % ns
		var key := "%s|%d|%d|%d" % [ty, band, sector, int(floor(t_hear / float(BIN_S[band])))]
		if not clusters.has(key):
			var lateral := d.dot(right) / maxf(distance, 0.01)
			var side := 1 if lateral < -0.14 else (2 if lateral > 0.14 else 0)
			clusters[key] = {"t": t_hear, "e": 0.0, "n": 0, "type": ty, "band": band,
					"seed": float(e.get("seed", 0.5)), "r": r, "side": side}
		var c: Dictionary = clusters[key]
		c["t"] = minf(float(c["t"]), t_hear)
		c["e"] = float(c["e"]) + pow(10.0, l_spl / 10.0)
		c["n"] = int(c["n"]) + 1
	# Raise structural sounds after the arrival. Hundreds of early fires
	# together already make a bed. Boosting them by the same amount can
	# drown the listener's room throughout the wait.
	var top := -INF
	for key: String in clusters:
		var c: Dictionary = clusters[key]
		if float(c["t"]) > t_shock + 1.2 and String(c["type"]) != "fire_ignite":
			top = maxf(top, K_LUFS + 0.6 * (10.0 * log(maxf(float(c["e"]), 1.0e-12)) / log(10.0) - 100.0))
	floor_db = clampf(FLOOR_LUFS - top, 0.0, FLOOR_MAX_DB) if top > -INF else 0.0
	var list: Array = []
	for key: String in clusters:
		var c: Dictionary = clusters[key]
		var l := 10.0 * log(maxf(float(c["e"]), 1.0e-12)) / log(10.0)
		var ty := String(c["type"])
		var reveal := smoothstep(t_shock - 0.1, t_shock + 1.2, float(c["t"]))
		var lift := floor_db
		if ty == "fire_ignite":
			lift = floor_db * lerpf(0.1, 0.43, reveal)
		var lufs := minf(K_LUFS + 0.6 * (l - 100.0) + lift, MAX_LUFS)
		if lufs < MIN_LUFS:
			continue
		var vars: Array = SRC[ty][1]
		var h := fposmod(float(c["seed"]) * 13.7 + float(key.hash() % 997) / 997.0, 1.0)
		var nn := int(c["n"])
		# micro-clusters: 2..MICRO_MAX voices 30-120 ms apart sharing the cluster's energy
		var k := 1
		if nn >= MICRO_MIN_N and ty != "fire_ignite":
			k = clampi(int(sqrt(float(nn))), 2, MICRO_MAX)
		var t := float(c["t"])
		for j in k:
			var hj := _hash01(h * 91.7 + float(j) * 7.31)
			var asset := String(vars[(int(h * vars.size()) + j) % vars.size()])
			if ty == "glass" and nn >= CASCADE_N and j == 0:
				asset = "range/glass_cascade"
			if SoundBank.entry(asset).is_empty():
				continue
			var lv := lufs - 6.0 * log(float(k)) / log(10.0)
			# bigger clusters a little lower, a little variation per voice
			var pitch := clampf((0.94 + 0.12 * hj) * pow(maxf(float(nn) / float(k), 1.0), -0.02), 0.8, 1.1)
			list.append({"t": t, "asset": asset, "band": int(c["band"]), "side": c["side"], "lufs": lv, "db": SoundBank.vol(asset, lv),
					"pitch": pitch, "fired": false, "n": maxi(int(float(nn) / float(k)), 1), "type": ty, "micro": j > 0})
			# far bands: the presence transient of a big cluster (the first micro-voice carries it)
			if j == 0 and int(c["band"]) >= 2 and lv >= PRESENCE_MIN_LUFS and t > t_shock + 1.2 and ty in PRESENCE_TYPES:
				var pa := String(PRESENCE[int(hj * PRESENCE.size()) % PRESENCE.size()])
				if not SoundBank.entry(pa).is_empty():
					list.append({"t": t, "asset": pa, "band": 1, "side": c["side"], "lufs": lv + PRESENCE_DB, "db": SoundBank.vol(pa, lv + PRESENCE_DB),
							"pitch": 0.9 + 0.2 * _hash01(hj * 33.1), "fired": false, "n": nn, "type": "presence", "micro": false})
			t += 0.03 + 0.09 * hj
		# the collapse goes on: debris voices after the cluster (deterministic from its hash)
		if ty in AFTER_TYPES and lufs >= AFTER_MIN_LUFS:
			var na := 2 + int(_hash01(h * 17.3) * 3.0)
			var ta := float(c["t"]) + 0.4 + 0.5 * _hash01(h * 5.9)
			for j in na:
				var hj := _hash01(h * 29.1 + float(j) * 3.7)
				var own := String(vars[(int(h * vars.size()) + j + 1) % vars.size()])
				var asset := String(PRESENCE[int(hj * PRESENCE.size()) % PRESENCE.size()]) if j % 2 == 0 else own
				if not SoundBank.entry(asset).is_empty():
					var lv := lufs - 4.0 + AFTER_DB * float(j) - 2.0 * hj
					var bd := mini(int(c["band"]), 1) if asset.begins_with("range/presence") else int(c["band"])
					list.append({"t": ta, "asset": asset, "band": bd, "side": c["side"], "lufs": lv, "db": SoundBank.vol(asset, lv),
							"pitch": 0.8 + 0.25 * _hash01(hj * 13.3), "fired": false, "n": 1, "type": "after", "micro": false})
				ta += 0.3 + 0.9 * hj
	# under the arrival only the loudest few; overall the loudest MAX_VOICES
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["lufs"]) > float(b["lufs"]))
	var keep: Array = []
	var in_mask := 0
	for v: Dictionary in list:
		var t := float(v["t"])
		if t >= t_shock - 0.3 and t <= t_shock + 1.2:
			in_mask += 1
			if in_mask > MASK_KEEP:
				continue
		if int(v["band"]) <= 1 and t < t_shock + 1.2:
			# Select the closest contacts before making space for the
			# recording. A distant cluster must never displace a pane or
			# wire at the microphone just because it has more gain.
			var reveal := smoothstep(t_shock - 0.1, t_shock + 1.2, t)
			var ceiling := lerpf(-32.0, MAX_LUFS, reveal)
			v["lufs"] = minf(float(v["lufs"]), ceiling)
			v["db"] = SoundBank.vol(String(v["asset"]), float(v["lufs"]))
		v["pre"] = SoundBank.pre_roll(String(v["asset"]))
		v["start"] = float(v["t"]) - float(v["pre"])
		keep.append(v)
		if keep.size() >= MAX_VOICES:
			break
	keep.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["start"]) < float(b["start"]))
	# concurrency: every voice holds its band's slot from its start to its end; an overflow merges
	# into the band's latest accepted voice (energy sum)
	merged = 0
	peak_conc = [0, 0, 0, 0]
	n_micro = 0
	n_presence = 0
	var ends: Array = [[], [], [], []]
	var last: Array = [null, null, null, null]
	for v: Dictionary in keep:
		var b := int(v["band"])
		var t0 := float(v["start"])
		var dur := float(SoundBank.entry(String(v["asset"])).get("dur_s", 2.0)) / maxf(float(v["pitch"]), 0.5)
		var act: Array = ends[b]
		var still: Array = []
		for e_t: float in act:
			if e_t > t0:
				still.append(e_t)
		ends[b] = still
		if still.size() >= CONC_MAX and last[b] != null:
			var lv: Dictionary = last[b]
			var sum := 10.0 * log(pow(10.0, float(lv["lufs"]) / 10.0) + pow(10.0, float(v["lufs"]) / 10.0)) / log(10.0)
			sum = minf(sum, MAX_LUFS)
			lv["db"] = float(lv["db"]) + sum - float(lv["lufs"])
			lv["lufs"] = sum
			lv["n"] = int(lv["n"]) + int(v["n"])
			merged += 1
			continue
		(ends[b] as Array).append(t0 + dur)
		peak_conc[b] = maxi(int(peak_conc[b]), (ends[b] as Array).size())
		last[b] = v
		voices.append(v)
		if bool(v["micro"]):
			n_micro += 1
		if String(v["type"]) == "presence":
			n_presence += 1
	# Worker and main threads can differ in the last bit of transcendental
	# functions. Canonicalize the playback parameters at sub-sample precision.
	for v: Dictionary in voices:
		for key: String in ["t", "start", "pitch", "lufs", "db"]:
			v[key] = snappedf(float(v[key]), 1.0e-7)
	# the ducks for SoundDrama (clusters heard after the arrival's masking, presence voices excluded)
	ducks.clear()
	for v: Dictionary in voices:
		var t := float(v["t"])
		var lv := float(v["lufs"])
		if t <= t_shock + 1.2 or lv < DUCK_MIN_LUFS or String(v["type"]) == "presence":
			continue
		var u := clampf((lv - DUCK_MIN_LUFS) / 12.0, 0.0, 1.0)
		var dk := [t, 3.0 + 3.0 * u, 0.15 + 0.15 * u]
		if not ducks.is_empty() and t - float(ducks[-1][0]) < 0.08:
			ducks[-1][1] = maxf(float(ducks[-1][1]), float(dk[1]))
			ducks[-1][2] = maxf(float(ducks[-1][2]), t + float(dk[2]) - float(ducks[-1][0]))
		else:
			ducks.append(dk)
	ducks.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	if log_events:
		print("AUDIO2 range planning %.2f ms" % ((Time.get_ticks_usec() - start_us) * 0.001))
		print("AUDIO2 range: %d events -> %d clusters -> %d voices, %d ignitions, floor %+.1f dB" % [events.size(), clusters.size(), voices.size(), fire_count, floor_db])
		print("AUDIO2 range poly: polyphony %d, max %d per band, peak concurrency %s, merged %d, micro %d, presence %d, ducks %d" % [
				POLYPHONY, CONC_MAX, str(peak_conc), merged, n_micro, n_presence, ducks.size()])

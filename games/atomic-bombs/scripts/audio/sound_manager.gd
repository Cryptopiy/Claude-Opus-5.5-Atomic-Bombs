extends Node
## SoundManager: procedural audio for the whole game (task section 8).
##
## setup() builds the bus layout and synthesizes every stream (AudioSynth, threaded on the
## WorkerThreadPool). The explosion soundtrack is driven entirely by the explosion's AGE in game
## seconds (update_age), so slow motion, pause, jumps and --write-movie stay deterministic:
##   t_seismic            ground tremor (+ rattle) on the Bunker bus
##   t_shock              crack (+ second report for high bursts), thump, infrasonic thump
##                        (megatons), rumble tail with terrain echoes, bunker debris/glass
##   t_shock + ...        fireball roar (close only), distant thunder rolls, cloud afterwind
##   p_psi > 2            "ringing in the ears": the Ears bus is low-passed and ducked for a few
##                        seconds while a 4 kHz tinnitus tone fades in and out (Master direct)
## Bus layout:  Master [HardLimiter -0.3 dB]  <-  Ears [LowPass, muffling]  <-  Blast [LowPass by
## distance + Reverb], BlastSyn (synthesized front + tail: they carry their own absorption and
## echoes, no effects), BlastSmp (the bomb's recording: EQ6 for air absorption / shadow zone +
## Panner for the bearing), World (rocket, whistle), Bunker (ambience, tremor, debris, rattle);
## UI -> Master.
## Every bomb has a recording (assets/audio/samples, see BlastSamples): when main.gd passes its plan
## to prepare_blast(), the explosion plays in "sample" mode - the recording's front at the arrival,
## its rumble tail, an inversion echo, the megaton rumble bed and the window rattle - instead of the
## generic layers and the per-event synthesis (both remain for events without a recording).
## Blast layers use non-positional AudioStreamPlayer (the sound is the observer's), the rocket
## uses AudioStreamPlayer3D. One-shot events never retrigger on backward scrubbing or at
## time_scale 0; a forward jump starts a layer at the matching offset or skips it if it is over.
##
## v2 (docs/v2/SOUND_V2.md): the bus graph of R5 (Master [HP 22 Hz, HardLimiter -1.5 dB] <- Ears
## [muffle LP 24 dB] <- Duck <- Ambience / Precursor / Rocket; World, Bunker, Echo, Range bands ->
## Ears; Body and Tinnitus -> Master, never muffled), the dramaturgy around the arrival
## (SoundDrama: flash drop, heartbeat, seismic precursor, reverse swell, arrival layers, negative
## phase, echoes, afterwind), the range destruction (RangeAudio) and the ears v2 (muffle 1500-500 Hz
## recovering over 4-10 s, a 4.2 kHz tinnitus that can be switched off). Every per-bomb file and v2
## one-shot starts with a short pre-roll of silence and is started that much early, so the
## frame-quantised start never cuts its onset.

const AudioSynth = preload("res://scripts/audio/audio_synth.gd")
const BlastSynth = preload("res://scripts/audio/blast_synth.gd")
const SoundBank = preload("res://scripts/audio/sound_bank.gd")
const SoundDrama = preload("res://scripts/audio/sound_drama.gd")
const ObservationScore = preload("res://scripts/audio/observation_score.gd")
const RangeAudio = preload("res://scripts/audio/range_audio.gd")
const RangeEvents = preload("res://scripts/audio/range_events_stub.gd")
const BUNKER_EAR := Vector3(0.0, 1.6, 0.0)
## The desk and rear hatch are on the right, the porch screen and
## suspended chain on the left. Keep the rear return nearer the centre.
const ROOM_PAN := {"Desk": 0.39, "Window": 0.20, "Door": 0.31, "Lamp": -0.47, "Monitor": -0.43}
enum Dynamics { CINEMA, NIGHT, SMALL_SPEAKERS }

const SOUND_SPEED := 343.0
const LN10 := 2.302585092994046
# bunker ambience: OFF. The player asked for a silent bunker - first the ventilation fan noise (heard
# as a constant hiss under the blasts), then the faint electrical hum too. The loops, their duck
# under a strong blast and the fan spin-down of a destroyed bunker stay in the code (VENT_ON /
# HUM_ON switch them back on: vent about -42 LUFS, hum about -46 LUFS momentary).
const VENT_ON := false
const HUM_ON := false
const VENT_DB := -30.0
const HUM_DB := -39.0
const DUCK_MAX_DB := 6.0
const ROCKET_DB := 16.0          # synthesized rocket: +6 dB vs the old loop (crest factor ~12)
## Recorded rocket (assets/audio/samples): in-game momentary loudness at the pad (~420 m from the
## bunker; AudioStreamPlayer3D inverse-distance attenuation there: ROCKET_PAD_ATT_DB).
const ROCKET_IGN_LUFS := -19.0
const ROCKET_LOOP_LUFS := -21.0
const ROCKET_PAD_ATT_DB := -16.9
## The recorded ignition fades out from 4.0 to 6.5 s; the flight loop fades in over this window.
const ROCKET_HANDOFF := Vector2(3.6, 6.2)
const ROCKET_IGN_PATH := "res://assets/audio/samples/rocket_ignite.ogg"
const ROCKET_LOOP_PATH := "res://assets/audio/samples/rocket_loop.wav"
const RATTLE_PATH := "res://assets/audio/samples/bunker_rattle.ogg"
const RUMBLE_LOOP_PATH := "res://assets/audio/samples/rumble_loop.wav"
## Loudness metadata of the recordings (tools/process_samples.py; read here directly so the sound
## manager does not depend on the game's physics scripts, see BlastSamples).
const SAMPLES_JSON := "res://assets/audio/samples/samples.json"
const WHISTLE_DB := -18.0         # -9 dB (2026-11-08): at -9 the rush of a bomb falling 2 km away
                                 # (~-21 LUFS) was as loud as its own explosion with the recordings
## The falling-bomb whistle keeps its full level up to this distance, then falls off as 1/r
## (floored at WHISTLE_MIN_DB so it stays a faint cue at long range).
const WHISTLE_REF_M := 1500.0
const WHISTLE_MIN_DB := -24.0
const UI_DB := -10.0
const UI_KINDS := ["click", "select", "launch", "warn", "error"]
const MAX_THUNDER := 7
## The concussion cut (v2 review c2 issue 3): the ears close this long after the shock arrives, in
## MUFFLE_ATTACK s.
const MUFFLE_DELAY := 0.255
## The world's dip eases in over this long from the muffle's onset (c12a: at the full dip within
## 20 ms, the muffled 3 km arrival measured 2.3 LU under the 20 km one in its first 600 ms)
const MUFFLE_DIP_IN := 0.8
const MUFFLE_ATTACK := 0.025
const EXIT_DRAIN_MS := 130
## One player per thunder roll: reusing a playing player would cut its tail (set_stream stops it).
const BLAST_IDS := ["crack", "crack2", "thump", "infra", "rumble", "thunder0", "thunder1",
		"thunder2", "thunder3", "thunder4", "thunder5", "thunder6", "roar", "wind",
		"blast_front", "blast_tail"]
## Generic layers replaced by the per-event synthesis (BlastSynth) when it is ready in time.
const GENERIC_IDS := ["crack", "crack2", "thump", "rumble", "thunder0", "thunder1", "thunder2",
		"thunder3", "thunder4", "thunder5", "thunder6"]
## The bomb's recording: front and tail on BlastSmp, the inversion echo on Blast (low-passed +
## reverb), the megaton rumble bed (a loop) on BlastSmp; the window rattle is a Bunker layer.
const SMP_IDS := ["smp_front", "smp_tail", "smp_echo", "smp_ext"]
const BUNKER_IDS := ["tremor", "debris", "glass", "rattle"]
const LOOP_STREAM := {"roar": "roar", "wind": "wind"}

## Generated streams {name: AudioStreamWAV} (see AudioSynth.NAMES).
var sounds: Dictionary = {}
## Wall-clock generation time of setup() in milliseconds.
var gen_ms := 0.0
var is_setup := false
## Generate on the WorkerThreadPool (falls back to the main thread for anything missing).
var use_threads := true
## Every fired one-shot event: [age, id, stream, volume_db, pitch, late_s] (for tests/debug).
var event_log: Array = []
var log_events := false

var bus_ears := -1
var bus_blast := -1
var bus_world := -1
var bus_bunker := -1
var bus_ui := -1
var limiter: AudioEffectHardLimiter
var lp_blast: AudioEffectLowPassFilter
var reverb_blast: AudioEffectReverb
var lp_ears: AudioEffectLowPassFilter
var eq_smp: AudioEffectEQ6         # BlastSmp: absorption / shadow-zone spectrum of the recording
var pan_smp: AudioEffectPanner     # BlastSmp: bearing of the burst
var bus_smp := -1

var _p: Dictionary = {}            # layer id -> AudioStreamPlayer
var _base_pitch: Dictionary = {}   # layer id -> pitch before the slow-motion factor
var _ui: Dictionary = {}
var _vent: AudioStreamPlayer
var _hum: AudioStreamPlayer
var _whistle: AudioStreamPlayer
var _tinnitus: AudioStreamPlayer
var _rocket_ign: AudioStreamPlayer3D
var _rocket_loop: AudioStreamPlayer3D

var _own_limiter := false
var _gen_names: Array = []
var _gen_out: Dictionary = {}
var _gen_mutex: Mutex

# explosion state
var _active := false
var _events: Array = []            # {t, id, stream, db, pitch, fired}
var _loops: Dictionary = {}        # id -> {t0, dur, att, shape, db, pitch}
var _last_age := -1.0e9
var _slow := 1.0
var _pause_age := false
var _pause_game := false
var _paused := false
var _w := 1.0
var _d := 1000.0
var _psi := 0.0
var _kind := ""
var _t_shock := 0.0
var _lvl := 0.0
var _mf_on := false
# per-event blast synthesis (BlastSynth on the WorkerThreadPool, started at launch)
var _syn_key := ""                 # key of the prepared event (bomb + distance)
var _syn_task := -1
var _syn_res: Dictionary = {}
var _syn_res_key := ""
var _syn_want := ""
var _movie_quit_frame := -1        # --quit-after of an offline render (see setup)
var _movie_silenced := false                # the newest request: an older task finishing late is discarded
var _syn_mutex := Mutex.new()
var _syn_pending: Array[int] = []  # finished-or-running task ids still to be waited for
var _mode := ""                    # "", "synth" or "generic" (decided when the blast arrives), or
                                   # "sample" (the bomb's recording, decided at the detonation)
var _syn_stream: Dictionary = {}   # id -> AudioStreamWAV for the synthesized layers
# the bomb's recording (BlastSamples.plan from main.gd at launch, for the event _syn_key)
var _smp_plan: Dictionary = {}
var _smp_stream: Dictionary = {}   # id -> AudioStream for smp_* and rattle
var _smp_cache: Dictionary = {}    # res path -> loaded AudioStream
var _rk_sample := false            # the rocket uses the recorded ignition + flight loop
var _rk_t := 0.0                   # game time since the ignition was heard
var _rk_ign_db := ROCKET_DB
var _rk_loop_db := ROCKET_DB
var _duck_db := 0.0                # current ambience duck (dB, <= 0)
var _rk_fade := 1.0                # rocket fade-out after rocket_stop()
var _mf_rec := 4.0
var _mf_min := 1000.0
var _mf_dip := -6.0
var _mf_body := 4.0
var _tin_db := -18.0
var _tin_tau := 4.0
var _muffle := 0.0
# v2
var drama: SoundDrama
var _observation := ObservationScore.new()
var range_audio: RangeAudio
## Tinnitus after a strong blast (a menu option can switch it off; --no_tinnitus does).
var tinnitus_enabled := true:
	set(value):
		tinnitus_enabled = value and not OS.get_cmdline_user_args().has("--no_tinnitus")
		if not tinnitus_enabled and is_instance_valid(_tinnitus):
			_tinnitus.stop()
## 0 cinema, 1 night, 2 small speakers. Changes also take effect while playing.
var dynamic_range: int = Dynamics.CINEMA:
	set(value):
		dynamic_range = clampi(value, Dynamics.CINEMA, Dynamics.SMALL_SPEAKERS)
		if is_setup:
			_apply_mix(_last_age)
var _mix_trim := 0.0
var _link_gain_db := 0.0
var _link_amp := AudioEffectAmplify.new()
var _envelopes := {}
var _dip_db := 0.0
var _body_db := 0.0
var _window_weight := 0.0
var _listener := BUNKER_EAR
var _listener_right := Vector3.RIGHT
var _mic_external := false
var _audio_listener: AudioListener3D
var _pending_range: WeakRef
var _range_humidity := 0.35
var _position_effects: Array[AudioEffect] = []
var _closing := false
var _seek_target := -INF
var _mf_hold := 0.3
var _tin_m := 0.0
var _t_seis := 0.0
var _hp_master: AudioEffectHighPassFilter
var _lp_bands: Array[AudioEffectLowPassFilter] = []
var _lp_echo: AudioEffectLowPassFilter
var _capture: AudioEffectCapture
var _meter_peak := 0.0
var _meter_frame := 0
var _meter_offset := 0
var _meter_t := 0.0
var _meter_max_gr := 0.0
var _meter_on := false
var _preroll := 0.0                # pre-roll of the bomb's recording (samples.json)

# ambience
var _amb_on := false
var _amb_gain := 0.0
var _amb_mod_vent := 1.0
var _amb_mod_hum := 1.0
var _vent_pitch := 1.0

# rocket / whistle
var _rk_state := 0                 # 0 off, 1 waiting for the sound to arrive, 2 on, 3 fading
var _rk_delay := 0.0
var _rk_gain := 0.0
var _wh_state := 0                 # 0 off, 1 falling, 2 fading
var _wh_t := 0.0
var _wh_gain := 0.0
var _src_pos := Vector3.ZERO       # last rocket_start/rocket_update position (the flying payload)
var _src_known := false


# =============================================================================== public API

## The driver is chosen before this node starts. A live session can
## reach the menu with a working mixer but no physical output.
func output_unavailable() -> bool:
	var game := get_node_or_null("/root/Game") if is_inside_tree() else null
	var automated := OS.has_feature("movie")
	if game != null:
		automated = automated or bool(game.get("is_test_rig")) or bool(game.get("is_movie"))
	automated = automated or not Engine.get_write_movie_path().is_empty() or Engine.is_editor_hint()
	automated = automated or OS.get_environment("AB_SILENT_CAPTURE") == "1"
	var args := OS.get_cmdline_args()
	args.append_array(OS.get_cmdline_user_args())
	return _unexpected_dummy(AudioServer.get_driver_name(), DisplayServer.get_name(), automated, args)


static func _unexpected_dummy(driver: String, display: String, automated: bool, args: PackedStringArray) -> bool:
	if driver != "Dummy" or display == "headless" or automated:
		return false
	for value in args:
		var flag := value.get_slice("=", 0)
		if flag in ["--headless", "--audio-driver", "--write-movie", "--script", "-s", "--no_prefs",
				"--no_audio_warning", "--shots", "--qa_matrix", "--world_test", "--autolaunch",
				"--menu_drive", "--ui_shot", "--test_ui", "--live_shots", "--video_log",
				"--trace_boot", "--selftest", "--quit-after", "--suite", "--entry_test", "--terminal"]:
			return false
	return true


## Creates the buses (Master limiter, Ears, Blast, World, Bunker, UI) and generates all sounds.
func setup() -> void:
	if is_setup:
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ua := OS.get_cmdline_user_args()
	tinnitus_enabled = tinnitus_enabled and not ua.has("--no_tinnitus")
	_meter_on = ua.has("--audio_meter")
	_setup_buses()
	_generate()
	# Preload small shared cues during setup, keeping file IO off the frame
	# that first needs a glass, pencil or crowd of range voices.
	for key: String in SoundBank.meta():
		SoundBank.stream(key)
	_make_players()
	drama = SoundDrama.new()
	drama.name = "Drama"
	drama.envelopes = _envelopes
	add_child(drama)
	drama.setup()
	drama.log_events = log_events
	range_audio = RangeAudio.new()
	range_audio.name = "RangeAudio"
	add_child(range_audio)
	_audio_listener = AudioListener3D.new()
	_audio_listener.name = "Microphone"
	add_child(_audio_listener)
	# offline render (--write-movie ... --quit-after N): the movie writer mixes audio on the main
	# thread once per frame, so voices still playing when the engine quits are never released
	# (leaked AudioStreamPlayback instances at exit). Note the last frame to fade out before it.
	# (--quit-after is consumed by the engine and not visible to scripts: run_cinematic.bat passes the
	# same frame count as the user argument --movie_frames)
	if not Engine.get_write_movie_path().is_empty():
		var a := OS.get_cmdline_user_args()
		var qi := a.find("--movie_frames")
		if qi >= 0 and qi + 1 < a.size():
			_movie_quit_frame = int(a[qi + 1])
	is_setup = true
	var initial_window := _window_weight
	_window_weight = -1.0
	set_bunker_position(initial_window)
	_apply_mix(-INF)


## Fix the recording position for a take, including the 3D flight voices. Changing
## the lens or cutting between pictures then leaves the recording clock alone.
func set_microphone(listener: Vector3, listener_right: Vector3 = Vector3.RIGHT, external: bool = false) -> void:
	_listener = listener if listener.is_finite() else BUNKER_EAR
	var right := Vector3(listener_right.x, 0.0, listener_right.z)
	_listener_right = right.normalized() if right.is_finite() and right.length_squared() > 0.0001 else Vector3.RIGHT
	_mic_external = external
	if external:
		_observation.cancel()
	if not is_setup:
		return
	_audio_listener.global_transform = Transform3D(Basis(_listener_right, Vector3.UP, _listener_right.cross(Vector3.UP)), _listener)
	_audio_listener.make_current()
	drama.external_mic = external
	_apply_mix(_last_age)


## A linked camera can lose its feed. Dip the programme around the edit
## without changing UI sounds or the player's listening preset. Silence
## here is below one unit in a 16-bit movie, even for an overloaded input.
func set_link_gain(gain: float) -> void:
	var amount := clampf(gain, 0.0, 1.0) if is_finite(gain) else 1.0
	var db := linear_to_db(maxf(amount, 0.000001))
	if is_equal_approx(_link_gain_db, db):
		return
	_link_gain_db = db
	if is_setup:
		_apply_mix(_last_age)


## Rebuild the same event at the other end of a camera link. Keep a
## caller's fade in force until the next set_link_gain(), in either
## direction. An explicitly independent remote recorder never calls this.
func switch_microphone(prepared: Dictionary, sd: Dictionary, age: float, paused := false) -> void:
	if not is_finite(age):
		return
	if not is_setup:
		setup()
	var params := sd.duplicate()
	params["synth_key"] = String(prepared.get("key", sd.get("synth_key", "")))
	params["start_paused"] = paused or _pause_age
	prepare_blast(prepared)
	on_detonation(params)
	resync_age(age)
	_apply_mix(age)


## Blend smoothly between the desk (0) and the glass (1). The listener remains
## in the room. Zoom, the exterior camera's field of view and loudness are independent.
func set_bunker_position(window_weight: float) -> void:
	var amount := clampf(window_weight, 0.0, 1.0) if is_finite(window_weight) else 0.0
	if is_equal_approx(_window_weight, amount):
		return
	_window_weight = amount
	if is_setup:
		_envelope("Window", lerpf(-2.0, 3.0, amount))
		_envelope("Desk", lerpf(0.0, -4.5, amount))
		_envelope("Door", lerpf(0.0, -5.0, amount))
		_envelope("Lamp", lerpf(0.0, -2.0, amount))
		_envelope("Monitor", lerpf(0.0, -4.5, amount))


func _envelope(bus: String, db: float) -> void:
	var amp: AudioEffectAmplify = _envelopes[bus]
	if not is_equal_approx(amp.volume_db, db):
		amp.volume_db = db


## Gain at the end of the next mixer block. Include the link envelope
## and any volume trim on the bus. Parent buses are measured separately.
func bus_level_db(bus: String) -> float:
	var index := AudioServer.get_bus_index(bus)
	if index < 0:
		return -INF
	var db := AudioServer.get_bus_volume_db(index)
	for slot in AudioServer.get_bus_effect_count(index):
		var amp := AudioServer.get_bus_effect(index, slot) as AudioEffectAmplify
		if amp != null and AudioServer.is_bus_effect_enabled(index, slot):
			db += amp.volume_db
	return db


## A predictable gain envelope keeps Night free of compressor pumping. The phone
## setting makes room for the parallel harmonic layer and quiet close-up details.
func _apply_mix(age: float) -> void:
	if not is_setup or bus_ears < 0:
		return
	var x := age - _t_shock if _active else -INF
	var impact := smoothstep(-0.55, -0.08, x)
	var phone := dynamic_range == Dynamics.SMALL_SPEAKERS
	_mix_trim = 0.0
	if dynamic_range == Dynamics.NIGHT:
		# Keep the long rolls down as well. A fast release here brings
		# the tail up above the reduced impact.
		impact *= 1.0 - smoothstep(29.0, 48.0, x)
		_mix_trim = lerpf(1.0, -9.0, impact)
	elif phone:
		impact *= 1.0 - smoothstep(3.0, 26.0, x)
		_mix_trim = lerpf(1.0, 0.0, impact)
	# Mixer bus volume jumps at a block boundary. Amplify interpolates
	# per sample, so the link can drop under a loud exterior recording.
	if not is_equal_approx(_link_amp.volume_db, _link_gain_db):
		_link_amp.volume_db = _link_gain_db
	var cutoff := 76.0 if phone else 22.0
	if not is_equal_approx(_hp_master.cutoff_hz, cutoff):
		_hp_master.cutoff_hz = cutoff
	# The close room and the last pulse settle before the direct recording.
	# Leave enough room after the floor cue, even in a very short scene.
	var quiet := 0.0
	if not _mic_external and x > -0.75 and x < -0.045:
		quiet = -12.0 * smoothstep(-0.75, -0.48, x) * (1.0 - smoothstep(-0.12, -0.045, x))
		quiet *= smoothstep(0.75, 1.55, _t_shock - _t_seis)
	var room := drama.room_trim(age) if _active and drama else 0.0
	_envelope("Ears", _mix_trim + _dip_db + room)
	_envelope("Body", _mix_trim + _body_db + quiet + room)
	_envelope("Tinnitus", _mix_trim)
	_envelope("Harmonics", 5.0 if phone else 0.0)
	_envelope("Bunker", -80.0 if _mic_external else (1.5 if phone else 0.0) + quiet)


## Bunker ventilation + electrical hum (fades in/out over ~1.5 s); both are switched off by
## VENT_ON / HUM_ON (a silent bunker), so this only arms them.
func set_ambience(on: bool) -> void:
	if not on:
		_observation.cancel()
	# Movie takes may have different lengths of silence between them.
	# Start the limiter history on the first frame of the room each time.
	if on and not _amb_on and is_setup and not _active and not Engine.get_write_movie_path().is_empty():
		_reset_dsp()
	_amb_on = on
	if drama:
		drama.set_ambience(on)


## Terminal sounds: "click", "select", "launch", "warn", "error".
func play_ui(kind: String) -> void:
	if not is_setup:
		return
	var p: AudioStreamPlayer = _ui.get(kind, _ui.get("click"))
	if p:
		p.play()


## Starts the booster sound at world_pos; it is heard after distance / 343 m/s (game time).
func rocket_start(world_pos: Vector3) -> void:
	if not is_setup:
		return
	_observation.cancel()
	_rocket_ign.stop()
	_rocket_loop.stop()
	_rk_delay = 0.0
	_src_known = _finite3(world_pos)
	if _src_known:
		_rocket_ign.position = world_pos
		_rocket_loop.position = world_pos
		_src_pos = world_pos
		_rk_delay = world_pos.distance_to(_listener_pos()) / SOUND_SPEED
	_rk_state = 1
	_rk_gain = 0.0


## Moves the booster sound; also the source position of the falling-bomb whistle.
func rocket_update(world_pos: Vector3) -> void:
	if not is_setup or not _finite3(world_pos):
		return
	_rocket_ign.position = world_pos
	_rocket_loop.position = world_pos
	_src_pos = world_pos
	_src_known = true


## [sound v2] Seconds to the detonation while the weapon flies (main.gd): the bunker radio's
## countdown pips.
func flight_update(t_to_det: float) -> void:
	if is_setup and drama:
		drama.flight_update(t_to_det)


## A quiet start in the observation room, without a flight or a countdown.
func begin_observation() -> void:
	if not is_setup or _active or _mic_external:
		return
	_observation.begin(drama)
	observation_update(ObservationScore.LEAD)


func observation_update(remaining: float) -> void:
	if not _observation.running:
		return
	var game := get_node_or_null("/root/Game")
	var rate := float(game.get("time_scale")) if game != null else 1.0
	var hold := bool(game.get("paused")) if game != null else _paused
	_observation.update(remaining, rate, hold)


## Review renders: hear one part of the mix alone. "range": only the range destruction buses (its
## stem can be measured); "": everything.
func set_solo(kind: String) -> void:
	var keep: Array = []
	if kind == "range":
		keep = ["Master", "Ears", "World"] + RangeAudio.BANDS
		for b: String in RangeAudio.BANDS:
			keep.append(b + "_L")
			keep.append(b + "_R")
	for i in range(1, AudioServer.bus_count):
		AudioServer.set_bus_mute(i, not keep.is_empty() and not (String(AudioServer.get_bus_name(i)) in keep))
	# the range buses send through World: the drama's own World layers (swell, N-wave, roar, reverse
	# wind, afterwind, late events) are silenced at their players instead
	if drama:
		drama.world_muted = not keep.is_empty()


func rocket_stop() -> void:
	if _rk_state == 1:
		_rk_state = 0
	elif _rk_state == 2:
		_rk_state = 3


## Falling-bomb whistle: a looped tone whose pitch slides down while it plays.
func whistle_start() -> void:
	if not is_setup:
		return
	_wh_state = 1
	_wh_t = 0.0
	_wh_gain = 0.0
	_whistle.volume_db = -80.0
	_whistle.stream_paused = false
	_whistle.play()


func whistle_stop() -> void:
	if _wh_state == 1:
		_wh_state = 2


## Starts synthesizing the blast heard at the bunker for the coming detonation (call at launch;
## params from BlastSynth.params_for plus "key"). Runs on the WorkerThreadPool while the booster
## flies; on_detonation() with the same "synth_key" uses it if it is ready when the blast arrives.
func prepare_blast(params: Dictionary) -> void:
	if not is_setup:
		return
	_syn_key = String(params.get("key", ""))
	# the bomb's recording: nothing to synthesize, only its streams to load (OGG, a few ms)
	_smp_plan = {}
	var plan: Dictionary = params.get("sample", {})
	var loaded := warm_recording(plan)
	if not loaded.is_empty():
		_smp_stream = loaded
		_smp_plan = plan
		return
	_syn_mutex.lock()
	_syn_want = _syn_key
	var have := _syn_res_key == _syn_key and not _syn_res.is_empty()
	_syn_mutex.unlock()
	if have:
		return   # the same event (bomb, range, atmosphere) is already synthesized
	if not use_threads:
		_synth_job(params, _syn_key)
		return
	_syn_task = WorkerThreadPool.add_task(_synth_job.bind(params, _syn_key), false, "BlastSynth")
	_syn_pending.append(_syn_task)


## Populate the cache without starting a take or changing its listener.
## The opening can safely call this while the loading indicator is visible.
func warm_recording(plan: Dictionary) -> Dictionary:
	if not plan.is_empty():
		# Fetch all companion streams before the detonation frame.
		var details := SoundBank.sample_entry(String(plan.get("id", "")))
		for key: String in ["swell", "hb", "roar"]:
			SoundBank.stream_path(String(details.get(key, "")))
		for echo: Dictionary in (details.get("echoes", {}) as Dictionary).values():
			SoundBank.stream_path(String(echo.get("path", "")))
		var fs := _smp_load(String(plan.get("front", "")))
		var ts := _smp_load(String(plan.get("tail", "")))
		if fs != null and ts != null:
			return {"smp_front": fs, "smp_tail": ts, "smp_echo": fs,
					"smp_ext": _smp_load(RUMBLE_LOOP_PATH), "rattle": _smp_load(RATTLE_PATH)}
	return {}


## Load each available stream once, caching missing paths as null.
func _smp_load(path: String) -> AudioStream:
	if path == "":
		return null
	if not _smp_cache.has(path):
		var st: AudioStream = load(path) if ResourceLoader.exists(path) else null
		if st is AudioStreamWAV and path in [ROCKET_LOOP_PATH, RUMBLE_LOOP_PATH]:
			# the loops are imported with loop_mode Forward; keep them looping even if an import
			# setting is lost
			var w := st as AudioStreamWAV
			if w.loop_mode == AudioStreamWAV.LOOP_DISABLED:
				w.loop_mode = AudioStreamWAV.LOOP_FORWARD
				w.loop_begin = 0
				w.loop_end = int(w.get_length() * w.mix_rate)
		_smp_cache[path] = st
	return _smp_cache[path]


func _synth_job(params: Dictionary, key: String) -> void:
	var r := BlastSynth.make_event(params)
	_syn_mutex.lock()
	if key == _syn_want:
		_syn_res = r
		_syn_res_key = key
	_syn_mutex.unlock()


## The synthesized event for `key`, or {} if it is not finished (never blocks).
func _synth_ready(key: String) -> Dictionary:
	if key == "" or key != _syn_key:
		return {}
	_syn_mutex.lock()
	var r := _syn_res if _syn_res_key == key else {}
	_syn_mutex.unlock()
	return r


## Schedules the explosion soundtrack. Keys: yield_kt, distance_m (slant), t_seismic, t_shock,
## p_psi, nuclear, kind, megaton; optional hob_m (burst height; logged, it adds no report: v2 review
## c2 issue 9). Missing keys get physical defaults. Call update_age() every frame afterwards.
func on_detonation(p: Dictionary) -> void:
	if not is_setup:
		setup()
	_stop_layers()
	_seek_target = -INF
	set_microphone(p.get("listener", _listener), p.get("listener_right", _listener_right),
			bool(p.get("external_mic", _mic_external)))
	whistle_stop()
	event_log.clear()
	# NaN / inf / missing values fall back to physical defaults (never reach a volume or a timer)
	_w = maxf(_num(p, "yield_kt", 1.0), 1.0e-6)
	_d = maxf(_num(p, "distance_m", 10000.0), 1.0)
	_kind = String(p.get("kind", "NUCLEAR_AIR"))
	var surface := _kind.contains("SURFACE") or _kind.contains("TOWER") or _kind.contains("BURIED") \
			or _kind.contains("UNDERWATER")
	_t_shock = maxf(_num(p, "t_shock", _d / SOUND_SPEED), 0.0)
	var t_seis := maxf(_num(p, "t_seismic", _d / BlastPhysics.SEISMIC_V), 0.0)
	_psi = _num(p, "p_psi", -1.0)
	if _psi < 0.0:
		_psi = BlastPhysics.overpressure(_w, _d, surface)
	if is_nan(_psi) or is_inf(_psi):
		_psi = 0.0
	var nuclear := bool(p.get("nuclear", _w >= 0.01))
	var mega := bool(p.get("megaton", _w >= 1000.0))
	var hob := _num(p, "hob_m", 0.0)
	var lw := _log10(_w / 15.0)
	var mods := _kind_mods(_kind)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2i(int(_w * 1000.0), int(_d)))

	# Overall level of the fallback procedural layers.
	_lvl = clampf(-8.0 + 9.0 * _log10(maxf(_psi, 1.0e-6)), -38.0, 3.0)
	# air absorption: 8 kHz at 1 km down to 250 Hz at 100+ km
	var cut := clampf(8000.0 * pow(_d / 1000.0, -0.7526), 250.0, 16000.0) * float(mods["cut"])
	lp_blast.cutoff_hz = maxf(cut, 180.0)
	reverb_blast.wet = clampf(0.1 + 0.08 * _log10(_d / 1000.0), 0.08, 0.3)
	reverb_blast.room_size = clampf(0.7 + 0.06 * _log10(_d / 1000.0), 0.6, 0.9)

	var pc := clampf(pow(_w / 15.0, -0.045), 0.7, 1.35)
	var pt := clampf(pow(_w / 15.0, -0.07), 0.6, 1.5)
	var pr := clampf(pow(_w / 15.0, -0.05) * pow(_d / 20000.0, -0.04), 0.6, 1.25)
	_events.clear()
	_loops.clear()
	# the bomb's recording for this event (prepared at launch with the same key)
	var skey := String(p.get("synth_key", ""))
	var sample := skey != "" and skey == _syn_key and not _smp_plan.is_empty()

	# ground tremor arrives first (P-wave), stronger for coupled bursts; a surface charge of a few
	# tonnes shakes nothing perceptibly kilometres away (Oldebroek, 1 t at 1.5 km: 'no ground
	# shaking'), so with the recordings it needs -32 dB rather than -40 dB
	var tdb := -14.0 + 6.0 * _log10(_w) - 10.0 * _log10(maxf(_d, 300.0) / 1000.0) + float(mods["couple"])
	var t_min := -32.0 if sample and not nuclear and not _kind.contains("BURIED") else -40.0
	if tdb > t_min:
		_add_ev(t_seis, "tremor", "tremor", minf(tdb, 0.0), clampf(pow(_w / 15.0, -0.04), 0.7, 1.3))
	# the air blast
	# (a layer pitched down by p lasts 1/p longer: 10*log10(p) keeps its energy comparable)
	_add_ev(_t_shock, "crack", "crack", _lvl + float(mods["crack"]) + _e_comp(pc), pc)
	# (v2: a ground observer hears a single front: incident and reflected waves meet AT the ground,
	# so hob_m alone adds no report. v2 review c2 issue 9: the only second crack is the far-field
	# N-wave's rear shock, t+ + t- (t- = 1.2 t+, the blast model's negative lobe) after the front, 9 dB
	# under it, where t+ >= 0.3 s - for every burst type, as SoundDrama does in sample mode)
	var t_pos := clampf(BlastPhysics.positive_phase(_w, maxf(_psi, 0.01), surface), 0.05, 3.0)
	if t_pos >= 0.3:
		_add_ev(_t_shock + 2.2 * t_pos, "crack2", "crack",
				_lvl + float(mods["crack"]) - 9.0 + _e_comp(pc), pc * 0.92)
	_add_ev(_t_shock + 0.004, "thump", "thump",
			_lvl + float(mods["thump"]) + (0.0 if nuclear else -2.0) + _e_comp(pt), pt)
	if mega or _w >= 500.0:
		var pi := clampf(pow(_w / 1000.0, -0.05), 0.75, 1.1)
		_add_ev(_t_shock + 0.01, "infra", "infra", _lvl - (1.0 if mega else 3.0) + _e_comp(pi), pi)
	_add_ev(_t_shock + 0.03, "rumble", "rumble",
			_lvl + clampf(-2.0 + 1.5 * lw, -9.0, 2.0) + float(mods["rumble"]) + _e_comp(pr), pr)
	# bunker reaction (v2: the bank's recorded layers when present, levelled from the arrival's
	# loudness target; the window cracks from 4 psi as bunker.gd shows it)
	var l_arr := _arrival_lufs(sample)
	if _psi >= 0.15:
		# (T + 0.3: the grit is shaken loose and falls; at T + 0.04 its grains stacked on the report's
		# peak: 0.7 dB of the limiter's 3.4 dB on Tsar Bomba at 150 km, c9 render)
		_add_ev(_t_shock + 0.3, "debris", "debris", clampf(-18.0 + 9.0 * _log10(_psi / 0.15), -24.0, 0.0), 1.0)
		# v2 review c1 (issue 8): a band-limited grit / pebble trickle (three variants by the event),
		# 11 dB lower than c1's hiss, scaled with the overpressure
		var dv: String = ["bunker/dust", "bunker/dust_b", "bunker/dust_c"][posmod(int(_w * 7.0) + int(_d / 97.0), 3)]
		_v2_asset(_events[-1], dv, minf(l_arr - 25.0 + 6.0 * _log10(_psi / 0.15), l_arr - 16.0))
	if _psi >= 25.0:
		_add_ev(_t_shock, "glass", "glass_shatter", 0.0, 1.0)
		_v2_asset(_events[-1], "bunker/glass_shatter", l_arr - 4.0)
	elif _psi >= 4.0:
		_add_ev(_t_shock + 0.01, "glass", "glass_crack", -2.0, 1.0)
		_v2_asset(_events[-1], "bunker/glass_crack", l_arr - 9.0 + 3.0 * clampf(_log10(_psi / 4.0), 0.0, 1.0))
	# distant thunder rolls / echoes from the ranges
	var n_th := 0
	if nuclear:
		n_th = clampi(2 + int(1.3 * _log10(maxf(_w, 1.0))), 2, MAX_THUNDER)
	else:
		n_th = 1 if _w < 0.005 else 2
	var tt := _t_shock + rng.randf_range(2.5, 4.0)
	for k in n_th:
		var tdb2 := _lvl - 5.0 - 2.2 * k + (2.0 if mega else 0.0) - (4.0 if not nuclear else 0.0)
		_add_ev(tt, "thunder%d" % k, "thunder_a" if k % 2 == 0 else "thunder_b", tdb2,
				clampf(pt * rng.randf_range(0.85, 1.12), 0.5, 1.5))
		tt += rng.randf_range(1.6, 4.5) * (1.0 + 0.12 * _log10(maxf(_w, 1.0)))

	# fireball roar: only close, fades with distance (reference distance grows with the fireball)
	var d_ref := 700.0 * maxf(1.0, pow(_w / 15.0, 0.3))
	var roar_dur := clampf(4.0 * pow(_w, 0.3), 3.0, 90.0)
	if not nuclear:
		d_ref = 300.0 * pow(maxf(_w * 1.0e6 / 100.0, 1.0), 0.25)
		roar_dur = maxf(0.8, 3.0 * BlastPhysics.conventional_fireball_duration(_w * 1.0e6))
	if float(mods["roar_dur"]) > 0.0:
		roar_dur = float(mods["roar_dur"])
	var g := pow(clampf(1.0 - _log10(maxf(_d, 1.0) / d_ref) / _log10(30.0), 0.0, 1.0), 1.5)
	# (with the recordings neither the roar nor the afterwind loop plays: both were broadband hiss
	# far beyond the distances where a fireball or a cloud is heard)
	if g > 0.01 and not sample:
		_loops["roar"] = {"t0": _t_shock + 0.15, "dur": roar_dur, "att": 0.4, "shape": 1.6,
				"db": _lvl - 3.0 + float(mods["roar"]) + linear_to_db(g),
				"pitch": clampf(pow(_w / 15.0, -0.06), 0.6, 1.4)}
	# afterwind of the rising cloud
	if nuclear and _w >= 0.05 and not sample:
		var wdb := clampf(-12.0 + 2.0 * lw - 8.0 * _log10(maxf(_d, 2000.0) / 5000.0), -34.0, -5.0)
		_loops["wind"] = {"t0": _t_shock + 1.5,
				"dur": clampf(BlastPhysics.cloud_stabilization_time(_w) * 0.5, 20.0, 180.0),
				"att": 8.0, "shape": 0.7, "db": wdb, "pitch": clampf(pow(_w / 15.0, -0.04), 0.75, 1.15)}
	# per-event synthesis: front just before the arrival (zero-phase pre-roll), tail at the arrival
	_mode = ""
	_syn_stream.clear()
	if sample:
		_mode = "sample"
		_start_sample(_smp_plan)
	elif skey != "" and skey == _syn_key:
		_add_ev(_t_shock - BlastSynth.FRONT_PRE, "blast_front", "", _lvl + 2.0, 1.0)
		_add_ev(_t_shock, "blast_tail", "", _lvl + 2.0, 1.0)
	else:
		_mode = "generic"
	for id: String in _loops:
		var st: AudioStream = _smp_stream.get(id) if id.begins_with("smp_") else sounds[LOOP_STREAM[id]]
		(_p[id] as AudioStreamPlayer).stream = st
		_base_pitch[id] = float(_loops[id]["pitch"])

	# ears v2 (R5 section 4.2): from 1 psi outside the bunker the hearing is muffled - a low-pass
	# down to 900..450 Hz, held 0.5..0.8 s, recovering exponentially over 4..10 s - and a 4.2 kHz
	# tinnitus rings (-40..-30 LUFS, masked by -6 dB once the low-pass is back above 4 kHz)
	# (v2 review c1 issue 10: deeper where it triggers: m over 1..10 psi, 900 -> 450 Hz, held
	# 0.5-0.8 s) (v2 review c2 issue 3, the concussion cut: the ears close MUFFLE_DELAY s after the
	# shock in MUFFLE_ATTACK s, so the crack, the thump and the door ring are heard in full; the dip is
	# -3..-5 dB (c11: -4..-14 made the closest nuclear arrival the quietest one) and the Body bus,
	# never muffled, is lifted 4..6 dB meanwhile: felt, not heard)
	_mf_on = _psi >= 1.0 and not _mic_external
	if _mf_on:
		var m := clampf(_log10(_psi), 0.0, 1.0)
		_mf_rec = 4.0 + 6.0 * m
		_mf_min = exp(lerpf(log(900.0), log(450.0), m))
		_mf_dip = -3.0 - 2.0 * m
		_mf_body = 4.0 + 2.0 * m
		_mf_hold = 0.5 + 0.3 * m
		_tin_m = m
		_tin_db = lerpf(-40.0, -30.0, m)
		_tin_tau = 3.0 + 4.0 * m
	_t_seis = t_seis
	# v2 dramaturgy and the range destruction
	var plan_used: Dictionary = _smp_plan if sample else {}
	drama.log_events = log_events
	range_audio.log_events = log_events
	_pending_range = null
	_range_humidity = _num(p, "humidity", 0.35)
	var rev: Array = p.get("range_events", [])
	var normalize := false
	var rn: Object = p.get("range_node")
	if is_instance_valid(rn):
		if rn.has_method("is_ready") and not bool(rn.call("is_ready")):
			_pending_range = weakref(rn)
			rev = []
		elif rn.has_method("events"):
			rev = rn.call("audio_events" if rn.has_method("audio_events") else "events")
			normalize = true
		else:
			rev = RangeEvents.collect(rn)
	range_audio.schedule(rev, _listener, _t_shock, _range_humidity, _listener_right, use_threads, normalize)
	drama.range_fires = range_audio.fire_count
	drama.range_fire_t0 = range_audio.fire_t0
	# (v2 review c2 issue 3: the tail is levelled from the REALISED arrival - the recording's loudness
	# as played after the peak cap - and the ears' muffle, not from the map's target)
	var l_real := float(_smp_plan.get("play_lufs", l_arr)) if sample else l_arr
	drama.range_ducks = range_audio.duck_list(_t_shock)
	drama.start({"yield_kt": _w, "distance_m": _d, "t_seismic": t_seis, "t_shock": _t_shock,
			"t_plus": BlastPhysics.positive_phase(_w, maxf(_psi, 0.01), surface), "p_psi": _psi,
			"nuclear": nuclear, "lufs": l_arr, "lufs_real": l_real, "plan": plan_used, "couple": float(mods["couple"]),
			"sound_seed": int(p.get("sound_seed", 0)),
			"monitor_cut": float(p.get("monitor_cut", INF)),
			"high_air": _kind == "NUCLEAR_HIGH_AIR", "hob_m": hob,
			"muffle_m": clampf(_log10(maxf(_psi, 1.0e-6)), 0.0, 1.0) if _mf_on else -1.0})
	_active = true
	_last_age = -1.0e9
	_pause_age = bool(p.get("start_paused", false))
	_refresh_pause()
	_apply_mix(0.0)


func _poll_range(age: float) -> void:
	var ready := false
	if _pending_range != null:
		var node: Object = _pending_range.get_ref()
		if not is_instance_valid(node):
			_pending_range = null
		elif bool(node.call("is_ready")):
			_pending_range = null
			var getter := "audio_events" if node.has_method("audio_events") else "events"
			var source: Array = node.call(getter) if node.has_method(getter) else RangeEvents.collect(node)
			range_audio.schedule(source, _listener, _t_shock, _range_humidity, _listener_right, use_threads, true)
			ready = range_audio._task == -1
	# Wait only on a jump, in offline mode, or when the next event could be imminent.
	if range_audio.poll(age >= minf(0.25, 0.5 * _t_shock) or _seek_target > -INF or
			not Engine.get_write_movie_path().is_empty()) or ready:
		drama.set_range(range_audio.fire_count, range_audio.fire_t0, range_audio.duck_list(_t_shock))


## Explicit editor/replay seek. Ordinary age updates preserve v1's no-retrigger
## scrub semantics. A seek rebuilds the active voices, including polyphonic tails.
## Paused seeks release the old take immediately and coalesce until playback resumes.
func resync_age(age: float) -> void:
	if not _active or not is_finite(age):
		return
	_seek_target = maxf(age, 0.0)
	for id: String in _p:
		(_p[id] as AudioStreamPlayer).stop()
	_tinnitus.stop()
	_rocket_loop.stop()
	_rocket_ign.stop()
	_whistle.stop()
	_rk_state = 0
	_wh_state = 0
	drama.rewind()
	range_audio.rewind()
	for ev: Dictionary in _events:
		ev["fired"] = false
	event_log.clear()
	_last_age = -1.0e9
	_set_muffle(0.0)
	_refresh_pause()
	if not _paused:
		_sync_voices(_seek_target, 1.0)
	if log_events:
		print("AUDIO2 resync age=%.6f paused=%s" % [age, str(_paused)])


## Drive the soundtrack with the explosion age (game seconds) every frame.
## time_scale 0 (or Game.paused) pauses every explosion/flight player.
func update_age(age: float, time_scale: float) -> void:
	if not _active:
		return
	_pause_age = time_scale <= 0.0
	_refresh_pause()
	if _paused:
		return
	_sync_voices(age, time_scale)


func _sync_voices(age: float, time_scale: float) -> void:
	_poll_range(age)
	_slow = _slow_factor(time_scale)
	var backwards := age < _last_age - 1.0e-4
	if not backwards:
		for ev: Dictionary in _events:
			if not ev["fired"] and age >= float(ev["t"]) - float(ev.get("pre", 0.0)):
				var id: String = ev["id"]
				var grp := "synth" if id.begins_with("blast_") else ("generic" if id in GENERIC_IDS else
						("sample" if id.begins_with("smp_") else ""))
				if grp != "" and _mode == "":
					_resolve_mode()
				ev["fired"] = true
				if grp != "" and grp != _mode:
					continue
				_fire(ev, age - float(ev["t"]) + float(ev.get("pre", 0.0)), age)
	if _mode == "sample" and _loops.has("smp_ext"):
		var pt := _p["smp_tail"] as AudioStreamPlayer
		if pt.playing and not pt.stream_paused and time_scale > 0.0:
			var lx: Dictionary = _loops["smp_ext"]
			lx["t0"] = age + (float(lx["t0_s"]) - pt.get_playback_position()) * time_scale / maxf(_slow, 1.0e-3)
	_update_loops(age, not backwards)
	_update_ears(age)
	_apply_mix(age)
	_update_amb_mod(age)
	drama.update(age, _slow, _seek_target > -INF)
	if _seek_target > -INF:
		drama.process_ambience(0.0, drama._tod)
		_seek_target = -INF
	range_audio.update(age, _last_age, _slow)
	for id: String in _p:
		var pl: AudioStreamPlayer = _p[id]
		if pl.playing:
			pl.pitch_scale = float(_base_pitch.get(id, 1.0)) * _slow
	_last_age = age


## Silences everything explosion/flight related and resets the state between launches.
## The ambience keeps its on/off state.
func stop_all() -> void:
	var reset_mixer := is_setup and _active and not _closing
	_active = false
	_pending_range = null
	_seek_target = -INF
	_events.clear()
	_loops.clear()
	_stop_layers()
	if drama:
		drama.stop()
	if range_audio:
		range_audio.stop()
	if is_setup:
		_rocket_ign.stop()
		_rocket_loop.stop()
		_whistle.stop()
		_rocket_ign.stream_paused = false
		_rocket_loop.stream_paused = false
		_whistle.stream_paused = false
	_rk_state = 0
	_wh_state = 0
	_src_known = false
	_pause_age = false
	_paused = false
	_slow = 1.0
	_amb_mod_vent = 1.0
	_amb_mod_hum = 1.0
	_vent_pitch = 1.0
	_last_age = -1.0e9
	_mic_external = false
	_link_gain_db = 0.0
	_link_amp.volume_db = 0.0
	_listener = BUNKER_EAR
	_listener_right = Vector3.RIGHT
	if is_setup:
		_audio_listener.clear_current()
		drama.external_mic = false
		if reset_mixer:
			_reset_dsp()
		_apply_mix(-INF)


# =============================================================================== setup

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_release_effects()


func _exit_tree() -> void:
	# stop every voice so the AudioServer drops its playbacks before the engine shuts down
	if not is_setup:
		return
	_closing = true
	for tid in _syn_pending:
		WorkerThreadPool.wait_for_task_completion(tid)
	_syn_pending.clear()
	stop_all()
	if drama:
		drama.stop_everything()
	for c in get_children():
		if c is AudioStreamPlayer:
			(c as AudioStreamPlayer).stop()
		elif c is AudioStreamPlayer3D:
			(c as AudioStreamPlayer3D).stop()
	SoundBank.clear_cache()
	# The AudioServer frees stopped playbacks on its mix thread one or two periods later; quitting
	# right away reports them (and their streams) as leaked ObjectDB instances. Give the mix thread
	# that time once here. (--write-movie mixes on the main thread per frame: waiting cannot help.)
	if Engine.get_write_movie_path().is_empty():
		OS.delay_msec(EXIT_DRAIN_MS)


func _owned_effects() -> Array:
	var all_fx: Array = [limiter, lp_ears, lp_blast, reverb_blast, eq_smp, pan_smp, _hp_master, _lp_echo, _capture]
	all_fx.append_array(_lp_bands)
	all_fx.append_array(_position_effects)
	all_fx.append(_link_amp)
	all_fx.append_array(_envelopes.values())
	return all_fx


## Playback stops do not flush the limiter's gain history or the state of
## disabled filters. A fresh processor instance for each effect isolates the
## next take while preserving its bus index, resource settings and bypass.
func _reset_dsp() -> void:
	var owned := _owned_effects()
	for b in AudioServer.bus_count:
		for i in AudioServer.get_bus_effect_count(b):
			var fx := AudioServer.get_bus_effect(b, i)
			if not owned.has(fx) or (fx == limiter and not _own_limiter):
				continue
			var enabled := AudioServer.is_bus_effect_enabled(b, i)
			AudioServer.remove_bus_effect(b, i)
			AudioServer.add_bus_effect(b, fx, i)
			AudioServer.set_bus_effect_enabled(b, i, enabled)
	_meter_peak = 0.0
	_meter_max_gr = 0.0
	_meter_t = 0.0


## Takes our effects off the AudioServer buses (they would otherwise outlive the scene tree
## and be reported as leaked ObjectDB instances at exit).
func _release_effects() -> void:
	for fx: AudioEffect in _owned_effects():
		if fx == null or (fx == limiter and not _own_limiter):
			continue
		for b in AudioServer.bus_count:
			for i in range(AudioServer.get_bus_effect_count(b) - 1, -1, -1):
				if AudioServer.get_bus_effect(b, i) == fx:
					AudioServer.remove_bus_effect(b, i)
	bus_ears = -1


func _setup_buses() -> void:
	limiter = null
	for i in AudioServer.get_bus_effect_count(0):
		var fx := AudioServer.get_bus_effect(0, i)
		if fx is AudioEffectHardLimiter:
			limiter = fx as AudioEffectHardLimiter
	if limiter == null:
		limiter = AudioEffectHardLimiter.new()
		AudioServer.add_bus_effect(0, limiter)
		_own_limiter = true
	# v2: -1.5 dB sample-peak ceiling (<= -1 dBTP after the inter-sample overshoot); a 22 Hz
	# high-pass before it (sub-sonic energy only costs headroom)
	limiter.ceiling_db = -1.5
	limiter.pre_gain_db = 0.0
	# (c12a: 0.25 s, was 0.6: the limiter's linear release after a crack held 1-2 dB off the
	# arrival's first 400 ms; the review's renders never show it working more than a few blocks)
	limiter.release = 0.25
	if _hp_master == null:
		_hp_master = AudioEffectHighPassFilter.new()
		_hp_master.cutoff_hz = 22.0
		_hp_master.resonance = 0.5
		_hp_master.db = AudioEffectFilter.FILTER_12DB
		AudioServer.add_bus_effect(0, _hp_master, 0)
	if (_meter_on or OS.has_feature("movie")) and _capture == null:
		# pre-limiter peak meter (GR estimate): directly before the limiter, after the high-pass
		# (review c1 issue 17: it measured before the high-pass)
		_capture = AudioEffectCapture.new()
		_capture.buffer_length = 0.25
		var li := 0
		for i in AudioServer.get_bus_effect_count(0):
			if AudioServer.get_bus_effect(0, i) == limiter:
				li = i
		AudioServer.add_bus_effect(0, _capture, li)
	# debug (review renders): the limiter off, to compare the mix with and without its gain riding
	if OS.get_cmdline_user_args().has("--no_limiter"):
		for i in AudioServer.get_bus_effect_count(0):
			if AudioServer.get_bus_effect(0, i) == limiter:
				AudioServer.set_bus_effect_enabled(0, i, false)
	# R5 bus graph (a bus can only send to a lower index: created in this order)
	_make_bus("Ears", "Master")
	_make_bus("Body", "Master")
	_make_bus("Tinnitus", "Master")
	_make_bus("UI", "Master")
	_make_bus("Duck", "Ears")
	_make_bus("World", "Ears")
	_make_bus("Bunker", "Ears")
	_make_bus("Blast", "World")
	_make_bus("BlastSyn", "World")
	_make_bus("BlastSmp", "World")
	_make_bus("Ambience", "Duck")
	_make_bus("Precursor", "Duck")
	_make_bus("Rocket", "Duck")
	for b: String in RangeAudio.BANDS:
		_make_bus(b, "World")
	_make_bus("Echo", "World")
	# v2 review c2: the rolling roar on its own bus (SoundDrama ducks it and the echoes under the range
	# destruction's clusters)
	_make_bus("Roar", "World")
	_make_bus("Harmonics", "Body")
	_position_effects.clear()
	for room_bus: String in ROOM_PAN:
		_panned_bus(room_bus, "Bunker", float(ROOM_PAN[room_bus]))
	for b in RangeAudio.BANDS.size():
		var band := String(RangeAudio.BANDS[b])
		var pan := float(RangeAudio.PAN[b])
		_panned_bus(band + "_L", band, -pan)
		_panned_bus(band + "_R", band, pan)
	_lp_bands.clear()
	for i in RangeAudio.BANDS.size():
		var lpb := AudioEffectLowPassFilter.new()
		lpb.cutoff_hz = [6250.0, 3000.0, 1200.0, 450.0][i]
		lpb.resonance = 0.5
		lpb.db = AudioEffectFilter.FILTER_24DB if i == 0 else AudioEffectFilter.FILTER_12DB
		_lp_bands.append(lpb)
		AudioServer.add_bus_effect(AudioServer.get_bus_index(RangeAudio.BANDS[i]), lpb)
	_lp_echo = AudioEffectLowPassFilter.new()
	# (v2 review c1: the terrain echoes are pre-convolved and low-passed by path length offline)
	_lp_echo.cutoff_hz = 4500.0
	_lp_echo.resonance = 0.5
	_lp_echo.db = AudioEffectFilter.FILTER_12DB
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Echo"), _lp_echo)
	bus_ears = AudioServer.get_bus_index("Ears")
	bus_blast = AudioServer.get_bus_index("Blast")
	bus_world = AudioServer.get_bus_index("World")
	bus_bunker = AudioServer.get_bus_index("Bunker")
	# Subdue brittle highs on the glass recordings, counter and lamp.
	# Keep their mid-band attacks distinct from the recording outside.
	var pane := AudioEffectLowPassFilter.new()
	pane.cutoff_hz = 5700.0
	pane.resonance = 0.5
	pane.db = AudioEffectFilter.FILTER_24DB
	AudioServer.add_bus_effect(bus_bunker, pane)
	_position_effects.append(pane)
	bus_ui = AudioServer.get_bus_index("UI")
	bus_smp = AudioServer.get_bus_index("BlastSmp")
	eq_smp = AudioEffectEQ6.new()
	AudioServer.add_bus_effect(bus_smp, eq_smp)
	pan_smp = AudioEffectPanner.new()
	AudioServer.add_bus_effect(bus_smp, pan_smp)
	lp_ears = AudioEffectLowPassFilter.new()
	lp_ears.cutoff_hz = 20000.0
	lp_ears.resonance = 0.5
	lp_ears.db = AudioEffectFilter.FILTER_24DB
	AudioServer.add_bus_effect(bus_ears, lp_ears)
	AudioServer.set_bus_effect_enabled(bus_ears, 0, false)
	# Bus sliders step once per block. Interpolate time-varying trims
	# between samples, especially on the heavy recorded front and roar.
	_envelopes.clear()
	for bus_name: String in ["Ears", "Body", "Tinnitus", "Bunker", "Harmonics",
			"Window", "Desk", "Door", "Lamp", "Monitor", "Ambience", "Rocket",
			"Duck", "BlastSmp", "Roar", "Echo"]:
		var amp := AudioEffectAmplify.new()
		AudioServer.add_bus_effect(AudioServer.get_bus_index(bus_name), amp)
		_envelopes[bus_name] = amp
	# One envelope, independent mixer instances. UI bypasses the link.
	for name: String in ["Ears", "Body", "Tinnitus"]:
		AudioServer.add_bus_effect(AudioServer.get_bus_index(name), _link_amp)
	lp_blast = AudioEffectLowPassFilter.new()
	lp_blast.cutoff_hz = 8000.0
	lp_blast.resonance = 0.5
	lp_blast.db = AudioEffectFilter.FILTER_12DB
	AudioServer.add_bus_effect(bus_blast, lp_blast)
	reverb_blast = AudioEffectReverb.new()
	reverb_blast.room_size = 0.75
	reverb_blast.damping = 0.55
	reverb_blast.spread = 1.0
	reverb_blast.hipass = 0.0
	reverb_blast.dry = 1.0
	reverb_blast.wet = 0.15
	reverb_blast.predelay_msec = 120.0
	reverb_blast.predelay_feedback = 0.35
	AudioServer.add_bus_effect(bus_blast, reverb_blast)


## Creates (or reuses) a bus that sends to `send`; a bus can only send to a lower index.
func _panned_bus(bus_name: String, send: String, amount: float) -> void:
	_make_bus(bus_name, send)
	var pan := AudioEffectPanner.new()
	pan.pan = amount
	AudioServer.add_bus_effect(AudioServer.get_bus_index(bus_name), pan)
	_position_effects.append(pan)


func _make_bus(bus_name: String, send: String) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx != -1 and idx <= AudioServer.get_bus_index(send):
		AudioServer.remove_bus(idx)
		idx = -1
	if idx == -1:
		AudioServer.add_bus()
		idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, bus_name)
	while AudioServer.get_bus_effect_count(idx) > 0:
		AudioServer.remove_bus_effect(idx, 0)
	AudioServer.set_bus_send(idx, send)
	AudioServer.set_bus_volume_db(idx, 0.0)
	AudioServer.set_bus_mute(idx, false)


func _generate() -> void:
	var t0 := Time.get_ticks_usec()
	_gen_names = AudioSynth.NAMES.duplicate()
	_gen_out = {}
	var threaded := use_threads and OS.get_processor_count() > 1
	if threaded:
		_gen_mutex = Mutex.new()
		var gid := WorkerThreadPool.add_group_task(_gen_job, _gen_names.size(), -1, true, "AudioSynth")
		WorkerThreadPool.wait_for_group_task_completion(gid)
	for nm: String in _gen_names:
		if _gen_out.get(nm) == null:
			_gen_out[nm] = AudioSynth.make(nm)
	sounds = _gen_out
	gen_ms = float(Time.get_ticks_usec() - t0) / 1000.0
	print("AUDIO generated %d sounds in %.1f ms (%s)" % [sounds.size(), gen_ms,
			"threaded" if threaded else "single thread"])


func _gen_job(i: int) -> void:
	var nm: String = _gen_names[i]
	var s: AudioStreamWAV = AudioSynth.make(nm)
	_gen_mutex.lock()
	_gen_out[nm] = s
	_gen_mutex.unlock()


func _make_players() -> void:
	for id: String in BLAST_IDS:
		_p[id] = _player("L_" + id, "BlastSyn" if id.begins_with("blast_") else "Blast", 1)
	for id: String in SMP_IDS:
		_p[id] = _player("L_" + id, "Blast" if id == "smp_echo" else "BlastSmp", 1)
	for id: String in BUNKER_IDS:
		_p[id] = _player("L_" + id, "Window" if id in ["glass", "rattle"] else "Bunker", 1)
	_tinnitus = _player("Tinnitus", "Tinnitus", 1)
	_tinnitus.stream = SoundBank.stream("ears/tinnitus") if SoundBank.has("ears/tinnitus") else sounds["tinnitus"]
	_vent = _player("Vent", "Bunker", 1)
	_vent.stream = sounds["vent"]
	_hum = _player("Hum", "Bunker", 1)
	_hum.stream = sounds["hum"]
	_whistle = _player("Whistle", "Rocket", 1)
	_whistle.stream = sounds["whistle"]
	for kind: String in UI_KINDS:
		var u := _player("UI_" + kind, "UI", 3)
		u.stream = sounds["ui_" + kind]
		u.volume_db = UI_DB
		_ui[kind] = u
	# the recorded rocket (ignition + flight loop) when present, else the synthesized one
	var ign := _smp_load(ROCKET_IGN_PATH)
	var flt := _smp_load(ROCKET_LOOP_PATH)
	_rk_sample = ign != null and flt != null
	_rocket_ign = _player3d("RocketIgnite", ign if _rk_sample else sounds["rocket_ignite"])
	_rocket_loop = _player3d("RocketLoop", flt if _rk_sample else sounds["rocket_loop"])
	if _rk_sample:
		var ex: Dictionary = {}
		if FileAccess.file_exists(SAMPLES_JSON):
			var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAMPLES_JSON))
			if v is Dictionary:
				ex = (v as Dictionary).get("extra", {})
		_rk_ign_db = ROCKET_IGN_LUFS - ROCKET_PAD_ATT_DB - float(ex.get("rocket_ignite", {}).get("m_max", -12.0))
		_rk_loop_db = ROCKET_LOOP_LUFS - ROCKET_PAD_ATT_DB - float(ex.get("rocket_loop", {}).get("m_mean", -11.0))


func _player(pname: String, bus: String, poly: int) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = pname
	p.bus = bus
	p.max_polyphony = poly
	add_child(p)
	return p


func _player3d(pname: String, st: AudioStream) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.name = pname
	p.stream = st
	p.bus = "Rocket"
	# physical 1/r spreading (Godot's ATTENUATION_LOGARITHMIC is -20*ln(d/u), far too steep for km)
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	p.unit_size = 60.0
	p.max_db = 10.0
	p.max_distance = 0.0
	p.volume_db = ROCKET_DB
	p.attenuation_filter_cutoff_hz = 7000.0
	p.attenuation_filter_db = -18.0
	p.panning_strength = 1.0
	add_child(p)
	return p


# =============================================================================== runtime

func _process(delta: float) -> void:
	if not is_setup:
		return
	if _movie_quit_frame > 0 and not _movie_silenced and Engine.get_process_frames() >= _movie_quit_frame - 4:
		# a few frames before the movie ends: stop every voice so the mixer frees the playbacks
		_movie_silenced = true
		stop_all()
		set_ambience(false)
		if drama:
			drama.stop_everything()
		if _meter_on:
			print("AUDIO2 meter end max_gr=%.2f dB" % _meter_max_gr)
		for c in get_children():
			if c is AudioStreamPlayer:
				(c as AudioStreamPlayer).stop()
			elif c is AudioStreamPlayer3D:
				(c as AudioStreamPlayer3D).stop()
		return
	if _movie_silenced:
		return
	var ts := 1.0
	_pause_game = false
	var g := get_node_or_null("/root/Game")
	if g:
		var v: Variant = g.get("time_scale")
		if v != null:
			ts = float(v)
		var pv: Variant = g.get("paused")
		if pv != null:
			_pause_game = bool(pv)
	_refresh_pause()
	var dt_game := 0.0 if _paused else delta * ts
	_update_ambience(delta)
	if drama and not _paused:
		var tod := "noon"
		if g:
			var tv: Variant = g.get("tod")
			var names: Variant = g.get("TOD_NAMES")
			if tv != null and names is Array and int(tv) >= 0 and int(tv) < (names as Array).size():
				tod = String((names as Array)[int(tv)])
		drama.process_ambience(delta, tod)
	_update_meter(delta)
	# reap finished synthesis tasks (WorkerThreadPool requires every task to be waited for)
	for i in range(_syn_pending.size() - 1, -1, -1):
		var tid := _syn_pending[i]
		if WorkerThreadPool.is_task_completed(tid):
			WorkerThreadPool.wait_for_task_completion(tid)
			_syn_pending.remove_at(i)
	_update_rocket(delta, dt_game, ts)
	_update_whistle(delta, dt_game, ts)


func _refresh_pause() -> void:
	var want := _pause_age or _pause_game
	if want == _paused:
		return
	_paused = want
	for id: String in _p:
		(_p[id] as AudioStreamPlayer).stream_paused = want
	if is_setup:
		_tinnitus.stream_paused = want
		_whistle.stream_paused = want
		if drama:
			drama.set_paused(want)
		if range_audio:
			range_audio.set_paused(want)
		_rocket_ign.stream_paused = want
		_rocket_loop.stream_paused = want


## Schedules the bomb's recording (plan from BlastSamples.plan): the front at the arrival, the
## rumble tail at its crossfade offset, the inversion echo (Blast bus: low-passed + reverb), the
## window rattle (Bunker) and the megaton rumble bed (a loop); sets the BlastSmp spectrum and pan.
## The generic layers stay scheduled but never fire (their group is not the mode).
func _start_sample(pl: Dictionary) -> void:
	# front and tail start in the same frame (the tail file is silent up to its crossfade), so they
	# stay sample-aligned at any time scale, through pause and forward jumps; v2: both files start
	# with `pre` s of silence and are started that much early (the onset is never cut)
	_preroll = float(SoundBank.sample_entry(String(pl.get("id", ""))).get("preroll_s", 0.0))
	var pre := _preroll
	_add_ev(_t_shock, "smp_front", "", float(pl["front_db"]), 1.0)
	_events[-1]["pre"] = pre
	_add_ev(_t_shock + float(pl.get("tail_offset_s", 0.0)), "smp_tail", "", float(pl["tail_db"]), 1.0)
	_events[-1]["pre"] = pre
	var echo: Dictionary = pl.get("echo", {})
	if not echo.is_empty():
		_add_ev(_t_shock + float(echo["delay_s"]), "smp_echo", "", float(echo["db"]), 1.0)
		_events[-1]["pre"] = pre
		lp_blast.cutoff_hz = float(echo["lp_hz"])
		reverb_blast.wet = 0.25
	var rt: Dictionary = pl.get("rattle", {})
	if not rt.is_empty() and _smp_stream.get("rattle") != null:
		_add_ev(_t_shock + float(rt["delay_s"]), "rattle", "", float(rt["db"]), float(rt["pitch"]))
	var ext: Dictionary = pl.get("ext", {})
	if not ext.is_empty() and _smp_stream.get("smp_ext") != null:
		# t0_s is a time in the recording: re-timed against the tail's stream clock while it plays
		# (slow motion plays the recording at pitch ts^0.3, not at the game's time scale)
		_loops["smp_ext"] = {"t0": _t_shock + float(ext["t0_s"]), "t0_s": float(ext["t0_s"]) + pre,
				"dur": float(ext["dur_s"]), "att": float(ext["att_s"]), "shape": float(ext.get("shape", 1.4)), "db": float(ext["db"]),
				"pitch": float(ext["pitch"])}
	for ev: Dictionary in _events:
		if ev["id"] == "infra":
			# megatons: the felt sub-bass thump stays, well under the recording
			ev["db"] = float(ev["db"]) - 6.0
	var eq: Array = pl.get("eq_db", [])
	var flat := true
	for i in mini(eq.size(), eq_smp.get_band_count()):
		eq_smp.set_band_gain_db(i, float(eq[i]))
		flat = flat and absf(float(eq[i])) < 0.3
	# v2: a flat EQ6 is bypassed. Godot's EQ6 sums six band filters: even at 0 dB its phase spread
	# regrows the peaks the recording was limited to (measured +2.7 dB at the master: limiter work)
	AudioServer.set_bus_effect_enabled(bus_smp, 0, not flat)
	pan_smp.pan = float(pl.get("pan", 0.0))
	if log_events:
		print("AUDIO sample %s: %.1f km (ref %.1f km) spl %.1f dB eff %.1f (ref %.1f) shadow %.2f -> %.1f LUFS, front %.1f dB, tail %+.1f dB, eq %s, echo %s, rattle %s, ext %s" % [
			pl["id"], float(pl["distance_m"]) / 1000.0, float(pl["ref_distance_m"]) / 1000.0, float(pl["spl_db"]),
			float(pl["spl_eff_db"]), float(pl["ref_spl_eff_db"]), float(pl["shadow"]), float(pl["lufs"]),
			float(pl["front_db"]), float(pl["tail_rel_db"]), str(eq), str(not echo.is_empty()), str(not rt.is_empty()), str(not ext.is_empty())])


## Decides once per explosion (when the blast arrives) between the synthesized event and the
## generic layers; the synthesized one is used only if it finished in time.
func _resolve_mode() -> void:
	if not Engine.get_write_movie_path().is_empty() and _syn_task in _syn_pending:
		# offline render: game time does not follow the wall clock, so wait for the synthesis
		# (otherwise the same shot could get the synthesized or the generic sound)
		WorkerThreadPool.wait_for_task_completion(_syn_task)
		_syn_pending.erase(_syn_task)
	var r := _synth_ready(_syn_key)
	if r.is_empty() or r.get("front") == null:
		_mode = "generic"
		return
	_mode = "synth"
	_syn_stream["blast_front"] = r["front"]
	_syn_stream["blast_tail"] = r["tail"]
	# levels: the front's peak from the physical peak SPL (compressive map, BlastSynth._map_spl),
	# the tail at its physical ratio to the front
	var fdb := float(r.get("front_db", _lvl))
	for ev: Dictionary in _events:
		if ev["id"] == "blast_front":
			ev["db"] = fdb
		elif ev["id"] == "blast_tail":
			ev["db"] = fdb + float(r.get("tail_gain_db", -10.0))
		elif ev["id"] == "infra" and _w >= 1000.0:
			# megatons: keep a felt, saturated infrasonic thump under the synthesized front, 5 dB down
			ev["db"] = float(ev["db"]) - 5.0
	# the synthesized streams play on their own effect-free bus (BlastSyn): the distance low-pass
	# and reverb of the Blast bus stay as they are for the generic roar / wind / infra layers
	if log_events:
		print("AUDIO synth event used: tail %.1f dB, rise %.5f s" % [float(r.get("tail_gain_db", 0.0)), float(r.get("rise_s", 0.0))])


func _add_ev(t: float, id: String, stream: String, db: float, pitch: float) -> void:
	_events.append({"t": t, "id": id, "stream": stream, "db": db, "pitch": pitch, "fired": false})


func _fire(ev: Dictionary, late: float, age: float) -> void:
	var id: String = ev["id"]
	var pl: AudioStreamPlayer = _p[id]
	var st: AudioStream = ev.get("st")
	if st != null:
		pass
	elif id.begins_with("blast_"):
		st = _syn_stream.get(id)
	elif id.begins_with("smp_") or id == "rattle":
		st = _smp_stream.get(id)
	else:
		st = sounds.get(String(ev["stream"]))
	if st == null:
		return
	var pitch: float = ev["pitch"]
	var pre := float(ev.get("pre", 0.0))
	var pos := maxf(pre + (late - pre) * pitch, 0.0)
	if id == "smp_front" or id == "smp_tail":
		pos = SoundBank.attack_offset(pre, late, pitch, _seek_target > -INF)
	if pos >= st.get_length():
		return   # the layer would already be over (forward jump): skip it
	pl.stream = st
	_base_pitch[id] = pitch
	pl.pitch_scale = pitch * _slow
	pl.volume_db = float(ev["db"])
	pl.stream_paused = false
	pl.play(pos)
	var late_t := late - float(ev.get("pre", 0.0))
	event_log.append([age, id, ev["stream"], float(ev["db"]), pitch, late_t])
	if log_events:
		print("AUDIO ev t=%.4f %s (%s) %.1f dB pitch %.2f late %.4f" % [age, id, ev["stream"], float(ev["db"]), pitch, late_t])


func _update_loops(age: float, allow_start: bool) -> void:
	for id: String in _loops:
		var lp: Dictionary = _loops[id]
		var pl: AudioStreamPlayer = _p[id]
		var x := age - float(lp["t0"])
		var dur: float = lp["dur"]
		var env := 0.0
		if x >= 0.0 and x <= dur:
			env = smoothstep(0.0, float(lp["att"]), x) * pow(1.0 - x / dur, float(lp["shape"]))
		if env < 0.001:
			if pl.playing:
				pl.stop()
			continue
		pl.volume_db = float(lp["db"]) + linear_to_db(env)
		if not pl.playing and allow_start:
			pl.pitch_scale = float(lp["pitch"]) * _slow
			pl.stream_paused = false
			pl.play(fmod(x * float(lp["pitch"]), pl.stream.get_length()))


func _update_ears(age: float) -> void:
	if not _mf_on:
		_set_muffle(0.0)
		if _tinnitus.playing:
			_tinnitus.stop()
		return
	# muffle: down in MUFFLE_ATTACK s from MUFFLE_DELAY s after the arrival (the concussion cut),
	# held, then f(t) = f_min (20k / f_min)^(1 - e^(-3t/T))
	var x := age - (_t_shock + MUFFLE_DELAY)
	var a := 0.0
	# Warm the open filter during the quiet just before the front. A cold
	# low-pass inserted at full amplitude can create a second sharp edge.
	var warm := x >= -MUFFLE_DELAY - 0.08 and x <= 0.0
	if x >= 0.0:
		if x < MUFFLE_ATTACK:
			a = x / MUFFLE_ATTACK
		elif x < MUFFLE_ATTACK + _mf_hold:
			a = 1.0
		else:
			var tr := x - MUFFLE_ATTACK - _mf_hold
			a = exp(-3.0 * tr / _mf_rec)
			if a < 0.05:
				a = 0.0     # back above ~17 kHz: recovered (R5: f(T) = f_min (20k/f_min)^0.95)
	_set_muffle(a, smoothstep(0.0, MUFFLE_DIP_IN, x), warm)
	# tinnitus: attack 0.35 s from t_shock + 0.08, hold 0.8 s, decay tau; -6 dB once the hearing
	# is back above 4 kHz (the outside world masks it again)
	var xt := age - (_t_shock + 0.08)
	var gt := 0.0
	if xt >= 0.0 and tinnitus_enabled:
		gt = clampf(xt / 0.35, 0.0, 1.0)
		if xt > 1.15:
			gt *= exp(-(xt - 1.15) / _tin_tau)
		var fc := lp_ears.cutoff_hz if _muffle > 0.0 else 20000.0
		gt *= lerpf(1.0, 0.5, smoothstep(3000.0, 5000.0, fc)) if xt > 0.5 else 1.0
	if gt < 0.003:
		if _tinnitus.playing:
			_tinnitus.stop()
		return
	_tinnitus.volume_db = SoundBank.vol("ears/tinnitus", _tin_db) + linear_to_db(gt) if SoundBank.has("ears/tinnitus") \
			else _tin_db + linear_to_db(gt)
	if not _tinnitus.playing:
		_tinnitus.stream_paused = false
		_tinnitus.play(fposmod(xt, maxf(_tinnitus.stream.get_length(), 0.001)))


func _set_muffle(a: float, dip_in := 1.0, warm := false) -> void:
	if bus_ears < 0:
		return
	if a <= 0.001:
		_dip_db = 0.0
		_body_db = 0.0
		if _muffle > 0.0 or warm != AudioServer.is_bus_effect_enabled(bus_ears, 0):
			lp_ears.cutoff_hz = 20000.0
			AudioServer.set_bus_effect_enabled(bus_ears, 0, warm)
		_muffle = 0.0
		return
	if _muffle <= 0.0 and not AudioServer.is_bus_effect_enabled(bus_ears, 0):
		AudioServer.set_bus_effect_enabled(bus_ears, 0, true)
	_muffle = a
	lp_ears.cutoff_hz = exp(lerpf(log(20000.0), log(_mf_min), a))
	_dip_db = _mf_dip * minf(a * 1.5, 1.0) * dip_in
	_body_db = _mf_body * a


func _update_amb_mod(age: float) -> void:
	var x := age - _t_shock
	_amb_mod_vent = 1.0
	_amb_mod_hum = 1.0
	_vent_pitch = 1.0
	_duck_db = 0.0
	if x < 0.0:
		return
	# the room tone ducks under a strong blast (up to DUCK_MAX_DB from ~120 dB peak at the bunker):
	# 10 ms down, held 0.3 s, back with a 1.2 s release
	var spl := 20.0 * _log10(maxf(_psi, 1.0e-6) * 6894.76 / 2.0e-5)
	var dmax := clampf(0.5 * (spl - 120.0), 0.0, DUCK_MAX_DB)
	if dmax > 0.0:
		_duck_db = -dmax * (clampf(x / 0.01, 0.0, 1.0) if x < 0.3 else exp(-(x - 0.3) / 1.2))
		var dg := db_to_linear(_duck_db)
		_amb_mod_vent = dg
		_amb_mod_hum = dg
	if _psi >= 25.0:
		# bunker destroyed: power lost, the fan spins down
		var k := clampf(x / 4.0, 0.0, 1.0)
		_amb_mod_hum *= 0.0 if x > 0.4 else (1.0 if sin(x * 61.0) > 0.0 else 0.1)
		_amb_mod_vent *= 1.0 - k
		_vent_pitch = lerpf(1.0, 0.45, k)
	elif _psi >= 1.0 and x < 1.4:
		# the shock jolts the power: hum drops out with the flickering lights
		_amb_mod_hum *= 0.15 if sin(x * 61.0) * sin(x * 23.0 + 1.3) > 0.25 else 1.0
		_amb_mod_vent *= 0.85


func _update_ambience(delta: float) -> void:
	_amb_gain = move_toward(_amb_gain, 1.0 if _amb_on else 0.0, delta / 1.5)
	_set_loop(_vent, VENT_DB, _amb_gain * _amb_mod_vent if VENT_ON else 0.0)
	_set_loop(_hum, HUM_DB, _amb_gain * _amb_mod_hum if HUM_ON else 0.0)
	_vent.pitch_scale = _vent_pitch


func _set_loop(pl: AudioStreamPlayer, base_db: float, gain: float) -> void:
	if gain <= 0.0005:
		if pl.playing:
			pl.stop()
		return
	pl.volume_db = base_db + linear_to_db(gain)
	if not pl.playing:
		pl.play()


func _update_rocket(delta: float, dt_game: float, ts: float) -> void:
	match _rk_state:
		1:
			_rk_delay -= dt_game
			if _rk_delay <= 0.0:
				_rocket_ign.volume_db = _rk_ign_db
				_rocket_ign.stream_paused = false
				_rocket_ign.play()
				_rocket_loop.volume_db = -80.0
				_rocket_loop.stream_paused = false
				_rocket_loop.play()
				_rk_state = 2
				_rk_t = 0.0
				_rk_fade = 1.0
		2:
			if _rk_sample:
				# the recorded ignition fades out (4.0-6.5 s, baked in) while the flight loop comes in:
				# counted on the ignition's own stream clock (it plays at pitch ts^0.3, not at ts)
				_rk_t += 0.0 if _paused else delta * _slow_factor(ts)
				var u := clampf((_rk_t - ROCKET_HANDOFF.x) / (ROCKET_HANDOFF.y - ROCKET_HANDOFF.x), 0.0, 1.0)
				_rk_gain = sin(0.5 * PI * u)
			else:
				_rk_t += dt_game
				_rk_gain = move_toward(_rk_gain, 1.0, dt_game / 0.9)
		3:
			_rk_fade = move_toward(_rk_fade, 0.0, delta / 0.4)
			if _rk_fade <= 0.0:
				_rocket_loop.stop()
				_rocket_ign.stop()
				_rk_state = 0
	if _rk_state >= 2:
		_rocket_loop.volume_db = _rk_loop_db + linear_to_db(maxf(_rk_gain * _rk_fade, 1.0e-4))
		_rocket_ign.volume_db = _rk_ign_db + linear_to_db(maxf(_rk_fade, 1.0e-4))
		var sf := _slow_factor(ts)
		_rocket_loop.pitch_scale = sf
		_rocket_ign.pitch_scale = sf


func _update_whistle(delta: float, dt_game: float, ts: float) -> void:
	if _wh_state == 0:
		return
	if _wh_state == 1:
		_wh_t += dt_game
		_wh_gain = move_toward(_wh_gain, 1.0, dt_game / 2.5)
	else:
		_wh_gain = move_toward(_wh_gain, 0.0, delta / 0.15)
		if _wh_gain <= 0.0:
			_whistle.stop()
			_wh_state = 0
			return
	_whistle.volume_db = WHISTLE_DB + _whistle_dist_db() + linear_to_db(maxf(_wh_gain, 1.0e-4))
	_whistle.pitch_scale = (0.7 + 0.62 * exp(-_wh_t / 5.0)) * _slow_factor(ts)


func _stop_layers() -> void:
	_observation.cancel()
	for id: String in _p:
		var pl: AudioStreamPlayer = _p[id]
		pl.stop()
		pl.stream_paused = false
	if is_setup:
		_tinnitus.stop()
		_tinnitus.stream_paused = false
	_mf_on = false
	_set_muffle(0.0)
	if bus_ears >= 0:
		AudioServer.set_bus_effect_enabled(bus_ears, 0, false)


# =============================================================================== helpers

## Relative dB per layer, seismic coupling (dB), distance-filter scale, roar duration (<0 auto).
func _kind_mods(kind: String) -> Dictionary:
	var m := {"crack": 0.0, "thump": 0.0, "rumble": 0.0, "roar": 0.0, "roar_dur": -1.0,
			"couple": -6.0, "cut": 1.0}
	match kind:
		"NUCLEAR_HIGH_AIR":
			m["crack"] = -1.0
			m["thump"] = 1.0
			m["rumble"] = 1.0
			m["couple"] = -8.0
		"NUCLEAR_LOW_AIR":
			m["crack"] = 1.0
			m["couple"] = -2.0
		"NUCLEAR_TOWER":
			m["couple"] = 2.0
		"NUCLEAR_SURFACE":
			m["thump"] = 1.0
			m["rumble"] = 2.0
			m["couple"] = 5.0
		"NUCLEAR_BURIED":
			m["crack"] = -10.0
			m["thump"] = 3.0
			m["rumble"] = 2.0
			m["roar"] = -8.0
			m["roar_dur"] = 4.0
			m["couple"] = 12.0
			m["cut"] = 0.5
		"NUCLEAR_UNDERWATER":
			m["crack"] = -6.0
			m["thump"] = 2.0
			m["rumble"] = 1.0
			m["roar"] = -5.0
			m["roar_dur"] = 8.0
			m["couple"] = 6.0
			m["cut"] = 0.7
		"CONVENTIONAL_SURFACE":
			m["crack"] = 1.0
			m["thump"] = -2.0
			m["rumble"] = -4.0
			m["roar"] = -2.0
			m["couple"] = 2.0
		"CONVENTIONAL_BURIED":
			m["crack"] = -8.0
			m["thump"] = 2.0
			m["rumble"] = -2.0
			m["roar"] = -8.0
			m["roar_dur"] = 2.5
			m["couple"] = 10.0
			m["cut"] = 0.55
		"THERMOBARIC":
			m["crack"] = -1.0
			m["rumble"] = -1.0
			m["roar"] = 3.0
			m["roar_dur"] = 9.0
			m["couple"] = -4.0
	return m


## Slow motion lowers the pitch a little (cinematic, keeps the sound in step with the picture).
func _slow_factor(ts: float) -> float:
	return clampf(pow(maxf(ts, 1.0e-4), 0.3), 0.45, 1.3)


func _listener_pos() -> Vector3:
	if _audio_listener and _audio_listener.is_current():
		return _listener
	if is_inside_tree():
		var cam := get_viewport().get_camera_3d()
		if cam:
			return cam.global_position
	return Vector3.ZERO


func _log10(x: float) -> float:
	return log(x) / LN10


## p[key] as a float; `def` when missing, NaN or infinite.
func _num(p: Dictionary, key: String, def: float) -> float:
	var v: Variant = p.get(key, def)
	if not (v is float or v is int):
		return def
	var f := float(v)
	return def if is_nan(f) or is_inf(f) else f


func _finite3(v: Vector3) -> bool:
	return is_finite(v.x) and is_finite(v.y) and is_finite(v.z)


## Distance attenuation (dB) of the falling-bomb whistle from the last known payload position.
func _whistle_dist_db() -> float:
	if not _src_known:
		return 0.0
	var d := _src_pos.distance_to(_listener_pos())
	# research: never louder than ~70-80 dB at 1 km and inaudible beyond ~3-5 km
	if d >= 5000.0:
		return -80.0
	var db := -20.0 * _log10(maxf(d, WHISTLE_REF_M) / WHISTLE_REF_M)
	return db + linear_to_db(maxf(1.0 - smoothstep(3000.0, 5000.0, d), 1.0e-4))


## Energy compensation for a pitched layer (it lasts 1/pitch longer).
func _e_comp(pitch: float) -> float:
	return 10.0 * _log10(pitch)


## The arrival's loudness target (max momentary LUFS): the recording's plan, else the same map
## from the peak overpressure.
func _arrival_lufs(sample: bool) -> float:
	if sample and _smp_plan.has("lufs"):
		return float(_smp_plan["lufs"])
	return SoundBank.lufs_for_psi(_psi, _w)


## Plays a v1 event with a v2 bank layer instead of its synthesized stream, at a loudness target.
func _v2_asset(ev: Dictionary, asset: String, lufs: float) -> void:
	if not SoundBank.has(asset):
		return
	ev["st"] = SoundBank.stream(asset)
	ev["pre"] = SoundBank.pre_roll(asset)
	ev["db"] = SoundBank.vol(asset, lufs)


## Pre-limiter peak meter (--audio_meter or a movie render): prints the estimated limiter gain
## reduction every 0.5 s while it is above 0.1 dB, and its maximum at the end.
func _update_meter(delta: float) -> void:
	if _capture == null:
		return
	var n := _capture.get_frames_available()
	if n > 0:
		var buf := _capture.get_buffer(n)
		var before := _meter_peak
		for i in n:
			var v := buf[i]
			var peak := maxf(absf(v.x), absf(v.y))
			if peak > _meter_peak:
				_meter_peak = peak
				_meter_offset = i - n
		if _meter_peak > before:
			_meter_frame = Engine.get_process_frames()
	_meter_t += delta
	if _meter_t >= 0.5:
		var pk := linear_to_db(maxf(_meter_peak, 1.0e-9))
		var gr := maxf(pk - limiter.ceiling_db, 0.0)
		_meter_max_gr = maxf(_meter_max_gr, gr)
		if _meter_on and gr > 0.1:
			print("AUDIO2 meter frame=%d peak=%.2f dBFS gr=%.2f dB" % [Engine.get_process_frames(), pk, gr])
			if gr > 1.5:
				print("AUDIO2 crest frame=%d offset_samples=%d" % [_meter_frame, _meter_offset])
		_meter_peak = 0.0
		_meter_t = 0.0


## Debug summary of the scheduled soundtrack (for tests and the lead's logs).
func describe() -> String:
	var s := "AUDIO plan W=%s kt d=%.0f m psi=%.4f lvl=%.1f dB cutoff=%.0f Hz t_shock=%.2f s" % [
			str(snappedf(_w, 0.0001)), _d, _psi, _lvl, lp_blast.cutoff_hz if lp_blast else 0.0, _t_shock]
	for ev: Dictionary in _events:
		s += "\n  ev %-8s %-13s t=%7.2f  %6.1f dB  pitch %.2f" % [ev["id"], ev["stream"], ev["t"], ev["db"], ev["pitch"]]
	for id: String in _loops:
		var lp: Dictionary = _loops[id]
		s += "\n  loop %-6s t0=%7.2f dur=%6.1f  %6.1f dB  pitch %.2f" % [id, lp["t0"], lp["dur"], lp["db"], lp["pitch"]]
	if _mf_on:
		s += "\n  ears: muffle to %.0f Hz %.1f dB hold %.2f s, recovery %.1f s, tinnitus %.1f LUFS tau %.1f s%s" % [
				_mf_min, _mf_dip, _mf_hold, _mf_rec, _tin_db, _tin_tau, "" if tinnitus_enabled else " (off)"]
	if drama:
		s += "\n" + drama.describe()
	return s

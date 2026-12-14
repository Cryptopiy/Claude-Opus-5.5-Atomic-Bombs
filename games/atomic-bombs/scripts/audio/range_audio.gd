extends Node
## Plays a bounded set of range voices. The disposable planner sees immutable
## event data and metadata only. Resource loading and all playback stay here.
const SoundBank = preload("res://scripts/audio/sound_bank.gd")
const RangePlan = preload("res://scripts/audio/range_plan.gd")
const BANDS := RangePlan.BANDS
const PAN := RangePlan.PAN
const SIDES := RangePlan.SIDES
const POLYPHONY := RangePlan.POLYPHONY
const CONC_MAX := RangePlan.CONC_MAX
const MASK_KEEP := RangePlan.MASK_KEEP
const MAX_VOICES := RangePlan.MAX_VOICES
const FLOOR_MAX_DB := RangePlan.FLOOR_MAX_DB

var _job: RangePlan
var _task := -1

var log_events := false
## Scheduled voices: {t, asset, band, db, lufs, pitch, fired, n, type}
var voices: Array = []
## Fired voices: [age, type, asset, band, db, n]
var fired_log: Array = []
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
var refused := 0
## [t, depth_db, dur_s] for SoundDrama (sorted by t).
var ducks: Array = []

var _next := 0                    # first voice not fired yet (sorted by start)
var _players: Array[AudioStreamPlayer] = []
var _pb: Array = []


func _ready() -> void:
	for b: String in BANDS:
		for side: String in SIDES:
			var p := AudioStreamPlayer.new()
			p.name = "Range_" + b + side
			p.bus = b + side
			var poly := AudioStreamPolyphonic.new()
			poly.polyphony = POLYPHONY
			p.stream = poly
			add_child(p)
			_players.append(p)
			_pb.append(null)


func _exit_tree() -> void:
	_finish_job()


func _finish_job() -> void:
	if _task != -1:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## Small test arrays can be scheduled synchronously. Real layouts normally
## finish during the opening silence. A seek or movie may need the plan earlier.
func schedule(events: Array, listener: Vector3, t_shock: float, humidity: float,
		right: Vector3 = Vector3.RIGHT, threaded := false, normalize := false) -> void:
	stop()
	if events.is_empty():
		return
	SoundBank.meta()
	_job = RangePlan.new()
	_job.log_events = log_events
	if threaded and events.size() > 64:
		_task = WorkerThreadPool.add_task(_job.build.bind(events, listener, t_shock, humidity, right, normalize),
				false, "Range audio")
	else:
		_job.build(events, listener, t_shock, humidity, right, normalize)
		_accept_job()


func poll(wait: bool) -> bool:
	if _task < 0 or (not wait and not WorkerThreadPool.is_task_completed(_task)):
		return false
	_finish_job()
	_accept_job()
	return true


func _accept_job() -> void:
	voices = _job.voices
	ducks = _job.ducks
	fire_count = _job.fire_count
	fire_t0 = _job.fire_t0
	floor_db = _job.floor_db
	peak_conc = _job.peak_conc
	merged = _job.merged
	n_micro = _job.n_micro
	n_presence = _job.n_presence
	_job = null


## The roar / echo ducks of the last schedule: [t, depth_db, dur_s] sorted by t.
func duck_list(_t_shock: float) -> Array:
	return ducks.duplicate(true)


## Fires the voices whose time has come (forward only; a jump past a voice starts it at its offset
## or skips it when it would be over).
func update(age: float, last_age: float, slow: float) -> void:
	if voices.is_empty():
		return
	var backwards := age < last_age - 1.0e-4
	for i in _players.size():
		_players[i].pitch_scale = slow
	if backwards:
		return
	while _next < voices.size():
		var v: Dictionary = voices[_next]
		var pre := float(v["pre"])
		var t0 := float(v["t"]) - pre
		if age < t0:
			break
		v["fired"] = true
		_next += 1
		var pitch := float(v["pitch"])
		var off := maxf(pre + (age - float(v["t"])) * pitch, 0.0)
		var st: AudioStream = SoundBank.stream(String(v["asset"]))
		if st == null or off >= st.get_length():
			continue
		var b := int(v["band"])
		var index := b * SIDES.size() + int(v["side"])
		var pl := _players[index]
		if not pl.playing:
			pl.play()
			_pb[index] = pl.get_stream_playback()
		var pb := _pb[index] as AudioStreamPlaybackPolyphonic
		if pb == null:
			continue
		var id := pb.play_stream(st, off, float(v["db"]), pitch)
		if id == AudioStreamPlaybackPolyphonic.INVALID_ID:
			refused += 1
			if log_events:
				print("AUDIO2 range refused t=%.3f %s band %d" % [age, v["asset"], b])
			continue
		fired_log.append([age, v["type"], v["asset"], b, float(v["db"]), int(v["n"])])
		if log_events:
			print("AUDIO2 range t=%.3f %s %s band %d %.1f dB n=%d" % [age, v["type"], v["asset"], b, float(v["db"]), int(v["n"])])


func set_paused(p: bool) -> void:
	for pl in _players:
		pl.stream_paused = p


func stop() -> void:
	_finish_job()
	_job = null
	voices.clear()
	ducks.clear()
	fire_count = 0
	fire_t0 = INF
	rewind()


## Release all voices while preserving the launch schedule for an explicit seek.
func rewind() -> void:
	_next = 0
	fired_log.clear()
	refused = 0
	for v: Dictionary in voices:
		v["fired"] = false
	for i in _players.size():
		_players[i].stop()
		_players[i].stream_paused = false
		_pb[i] = null

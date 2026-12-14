extends RefCounted
## SoundBank: the v2 sound layers built by tools/sound_build_assets.py (assets/audio/v2/bank.json):
## streams by name ("body/thump", "amb/wind_day", ...), their pre-roll (silence before the onset) and
## loudness, so callers set levels as LUFS targets: volume_db = target - m_max (one-shots) or
## target - m_mean (loops). All functions are static; streams are loaded once and cached.
## Usage (no class_name on purpose): const SoundBank = preload("res://scripts/audio/sound_bank.gd")

const BANK_JSON := "res://assets/audio/v2/bank.json"
## The per-bomb recordings' metadata (tools/process_samples.py). Read here directly: BlastSamples
## depends on the game's physics/profile scripts, which need the Game autoload (absent in tools).
const SAMPLES_JSON := "res://assets/audio/samples/samples.json"
## Same loudness map as BlastSamples.MAP_SPL / MAP_LUFS (effective peak SPL -> max momentary LUFS).
## (v2 review c2: the top re-based to what the recordings reach, -8..-10 LUFS; see BlastSamples)
const MAP_SPL: Array[float] = [80.0, 95.0, 110.0, 130.0, 146.0, 156.0, 164.0, 180.0]
const MAP_LUFS: Array[float] = [-80.0, -46.0, -26.0, -12.5, -10.3, -9.1, -8.6, -8.0]

static var _meta: Dictionary = {}
static var _samples: Dictionary = {}
static var _cache: Dictionary = {}


static func meta() -> Dictionary:
	if _meta.is_empty() and FileAccess.file_exists(BANK_JSON):
		var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(BANK_JSON))
		if v is Dictionary:
			_meta = (v as Dictionary).get("assets", {})
	return _meta


static func has(name: String) -> bool:
	return meta().has(name) and stream(name) != null


static func entry(name: String) -> Dictionary:
	return meta().get(name, {})


## The asset's stream (loops set to loop), or null when it is missing.
static func stream(name: String) -> AudioStream:
	if _cache.has(name):
		return _cache[name]
	var e := entry(name)
	var st: AudioStream = null
	var path := String(e.get("path", ""))
	if path != "" and ResourceLoader.exists(path):
		st = load(path)
		if st is AudioStreamOggVorbis and bool(e.get("loop", false)):
			(st as AudioStreamOggVorbis).loop = true
	_cache[name] = st
	return st


## A stream by resource path (per-bomb layers in samples.json), cached; null when missing.
static func stream_path(path: String) -> AudioStream:
	if path == "":
		return null
	if not _cache.has(path):
		_cache[path] = load(path) if ResourceLoader.exists(path) else null
	return _cache[path]


static func pre_roll(name: String) -> float:
	return float(entry(name).get("pre_roll_s", 0.0))


## A live mixer block can run past the pre-roll. Starting a few
## milliseconds into a full-scale attack creates a new abrupt edge.
## Keep that attack intact within one short frame. A scrub or a larger
## jump must land at the requested offset, including mid-recording.
static func attack_offset(pre: float, late: float, pitch: float, seeking: bool) -> float:
	var past := late - pre
	if not seeking and pre >= 0.001 and past > 0.0 and past <= 0.020:
		return pre - 0.00075
	return maxf(pre + past * pitch, 0.0)


## volume_db that makes the asset play at `lufs` (max momentary for one-shots, median for loops).
static func vol(name: String, lufs: float) -> float:
	var e := entry(name)
	var ref := float(e.get("m_mean", -20.0)) if bool(e.get("loop", false)) else float(e.get("m_max", -14.0))
	return lufs - ref


## samples.json entry of a bomb's recording ({} when missing).
static func sample_entry(bomb_id: String) -> Dictionary:
	if _samples.is_empty() and FileAccess.file_exists(SAMPLES_JSON):
		var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAMPLES_JSON))
		if v is Dictionary:
			_samples = (v as Dictionary).get("bombs", {})
	return _samples.get(bomb_id, {})


## The arrival's loudness target for a peak overpressure (psi) and yield (kt) without a recording's
## plan (as BlastSamples.target_lufs).
static func lufs_for_psi(psi: float, yield_kt: float = 1.0) -> float:
	var spl := 20.0 * log(maxf(psi * 6894.76, 1.0e-6) / 2.0e-5) / log(10.0)
	var yl := clampf(0.3 * log(maxf(yield_kt, 1.0e-6)) / log(10.0), -0.9, 0.0)
	if spl <= MAP_SPL[0]:
		return MAP_LUFS[0]
	for i in range(1, MAP_SPL.size()):
		if spl <= MAP_SPL[i]:
			return lerpf(MAP_LUFS[i - 1], MAP_LUFS[i], (spl - MAP_SPL[i - 1]) / (MAP_SPL[i] - MAP_SPL[i - 1])) + yl
	return MAP_LUFS[-1] + yl


static func clear_cache() -> void:
	_cache.clear()

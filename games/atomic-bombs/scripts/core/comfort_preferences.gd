extends RefCounted
## Interactive display and monitoring preferences. No overrides from a previous
## play session may silently affect a film, still, benchmark or test fixture.
const FILE := "user://observation_v2.cfg"
const SECTION := "comfort"
const FULL := 0
const REDUCED := 1
const SUBDUED := 2

var flash := FULL
var motion := 1.0
var volume := 1.0
var ringing := true
var mix := 0
var monitor := true
var remember := false
var dirty := false


func _number(value: Variant, fallback: float, ceiling := 1.0) -> float:
	if value is float or value is int:
		var n := float(value)
		if is_finite(n):
			return clampf(n, 0., ceiling)
	return fallback


func _flag(value: Variant, fallback: bool) -> bool:
	return bool(value) if value is bool else fallback


func decode(cfg: ConfigFile) -> void:
	motion = _number(cfg.get_value(SECTION, "motion", 1.), 1.)
	volume = _number(cfg.get_value(SECTION, "volume", 1.), 1.)
	ringing = _flag(cfg.get_value(SECTION, "ringing", true), true)
	monitor = _flag(cfg.get_value(SECTION, "monitor", true), true)
	flash = int(_number(cfg.get_value(SECTION, "flash", FULL), FULL, SUBDUED))
	mix = int(_number(cfg.get_value(SECTION, "mix", 0), 0, 2.))


func encode() -> ConfigFile:
	var cfg := ConfigFile.new()
	for key in ["motion", "volume", "ringing", "monitor", "mix", "flash"]:
		cfg.set_value(SECTION, key, get(key))
	return cfg


func apply_args() -> void:
	if Args.has("motion"):
		motion = _number(Args.get_float("motion", motion), motion)
	if Args.has("flash_mode"):
		flash = clampi(Args.get_int("flash_mode", 0), FULL, SUBDUED)
	if Args.has("no_tinnitus"):
		ringing = false
	if Args.has("nocctv"):
		monitor = false
	if Args.has("mix"):
		var idx := ["cinema", "night", "small"].find(Args.get_str("mix"))
		if idx >= 0:
			mix = idx


func prepare(interactive: bool) -> void:
	remember = interactive
	if interactive:
		var cfg := ConfigFile.new()
		if cfg.load(FILE) == OK:
			decode(cfg)
	apply_args()


func save() -> void:
	if not remember or not dirty:
		return
	var cfg := encode()
	var err := cfg.save(FILE)
	if err == OK:
		dirty = false
	else:
		push_warning("Could not save listening preferences (%s)" % error_string(err))


func change(key: String, value: Variant) -> void:
	match key:
		"motion", "volume":
			set(key, _number(value, float(get(key))))
		"mix", "flash":
			set(key, int(_number(value, float(get(key)), 2.)))
		"ringing", "monitor":
			set(key, _flag(value, bool(get(key))))
		_:
			return
	dirty = true


## Smooth highlight shoulder for the visible lighting and the eye meter.
## Maintain the low end to avoid abruptly dimming the entire aftermath.
func light_gain(raw: float, ambient: float) -> float:
	if flash == FULL or raw <= 0.:
		return 1.
	var roll := maxf(.001, ambient) * (3.2 if flash == REDUCED else .32)
	return roll / (roll + raw)


func glare_gain() -> float:
	return 1.0 if flash == FULL else (.19 if flash == REDUCED else 0.)


func core_gain() -> float:
	return 1.0 if flash == FULL else (.34 if flash == REDUCED else .075)

extends RefCounted
## --verify_package runs inside the executable. Check raw data using FileAccess
## and imported files through their resource remaps, including dynamic loads.
const CONFIGS := [
	"data/bombs.json", "data/locale.json", "data/damage_v2.json", "data/range_v2_layout.json",
	"assets/audio/samples/samples.json", "assets/audio/v2/bank.json", "assets/range_v2/catalog.json"
]
const COMPUTE := [
	"eye_fx.comp", "vol_copy.comp", "vol_composite.comp", "vol_density.comp", "vol_march.comp",
	"vol_mip.comp", "vol_temporal.comp", "vol_transmit.comp", "vol_atmos.glh", "vol_fields.glh",
	"vol_fire.glh", "vol_light.glh", "vol_params.glh"
]

var _seen := {}
var _missing := PackedStringArray()
var _raw := 0
var _converted := 0


func _file(name: String, expected := -1) -> void:
	var path := "res://" + name
	if _seen.has(path):
		return
	_seen[path] = true
	_raw += 1
	var f := FileAccess.open(path,FileAccess.READ)
	if f == null or f.get_length() == 0 or (expected >= 0 and f.get_length() != expected):
		_missing.append(path)
	elif path.ends_with(".json"):
		var data: Variant = JSON.parse_string(f.get_as_text())
		if data is Dictionary and not data.is_empty():
			_resources(data)
		else:
			_missing.append(path + " (invalid text)")


func _resources(data: Variant) -> void:
	if data is Dictionary:
		for value: Variant in data.values():
			_resources(value)
	elif data is Array:
		for item: Variant in data:
			_resources(item)
	elif data is String and data.begins_with("res://") and not _seen.has(data):
		if data.ends_with(".bin"):
			_file(data.substr(6))
			return
		_seen[data] = true
		_converted += 1
		if not ResourceLoader.exists(data):
			_missing.append(data)


func verify() -> bool:
	for name in CONFIGS:
		_file(name)
	for entry: Dictionary in Game.bombs:
		_file("data/profiles_v2/%s.json"%entry.id)
	for shader in COMPUTE:
		_file("shaders/compute/"+shader)
	for pattern in ["fbm","billow"]:
		_file("data/noise_%s.bin"%pattern,96*96*96)
	_file("assets/range_v2/traj_lut.bin")
	_resources(["res://assets/observatory/station.glb", "res://scripts/ui/ui_root.gd",
		"res://scripts/world/range_v2/range_v2.gd", "res://scripts/audio/sound_manager.gd",
		"res://scripts/tools/entrance_test.gd","res://shaders/compute/weather_layers.gdshaderinc"])
	for module in ["salt_town","salt_layout","salt_stage","salt_lens","salt_station","salt_director","salt_edit","salt_panel","salt_capture"]:
		_resources("res://scripts/city_v3/"+module+".gd")
	for shader in ["salt_volume","salt_surface","salt_silhouette"]:
		_resources("res://shaders/"+shader+".gdshader")
	_resources(["res://assets/forecourt/asphalt_04_diffuse_2k.jpg",
		"res://assets/forecourt/dry_ground_rocks_diffuse_2k.jpg","res://scripts/tools/salt_qa.gd"])
	for name in ["last_lamp","over_roofs","inside","street"]:
		var path: String="res://assets/audio/salt_v3/"+name+".wav"
		_resources(path)
		if ResourceLoader.exists(path):
			var master:=load(path) as AudioStreamWAV
			if not master or master.mix_rate!=48000 or not master.stereo or master.format!=AudioStreamWAV.FORMAT_16_BITS or master.data.size()!=4608000:
				_missing.append(path+" (not the complete 24s stereo master)")
	if Game.bombs.size() != 20 or Game.locale.is_empty():
		_missing.append("catalogue or translations")
	if _converted < 920:
		_missing.append("truncated range or sound catalogues")
	for path in _missing:
		push_error("Missing or unreadable in game package " + path)
	print("PACKAGE files=%d resources=%d scenes=%d missing=%d standalone=%s" %
		[_raw,_converted,Game.bombs.size(),_missing.size(),str(not OS.has_feature("editor"))])
	return _missing.is_empty()

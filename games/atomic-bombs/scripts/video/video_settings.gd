class_name VideoSettings
extends RefCounted
## Settings of the v2 video tools, shared by the terminal menu, the hotkeys, the command line and
## VideoDirector (static: the Game autoload belongs to the core). See docs/v2/VIDEO_TOOLS.md.

## Views offered in the menu (the command line accepts every name in VideoCameras.ALL_VIEWS).
const MENU_VIEWS := ["bunker", "zoom", "fireball", "house", "house_front", "street", "window", "town", "target", "glass",
	"bridge", "rail", "airfield", "tower", "map", "cine", "side", "low", "orbit", "split"]
## VideoDirector.arm_window resolves a named interval when the take starts.
const WINDOWS := ["first100", "flash", "breakaway", "fireball", "contact"]
## Timecode modes: auto = the one-line badge while slow motion runs, nothing otherwise; off = never
## (a clean plate even in slow motion); badge = always the one-line badge; full = always the panel
## with the light curve.
const TC_MODES := ["auto", "off", "badge", "full"]

## view used from the next launch on (and right away during an explosion)
static var view := "bunker"
## the slow-motion window is armed for the next detonation
static var slowmo := false
static var slowmo_window := "first100"
## video seconds the slow-motion window lasts (sets the slow rate; --slowmo_step_us overrides)
static var slowmo_secs := 10.0
## overlays
static var rings := false
static var scale := false
static var countdown := false
## the fireball view's size bar (the ball's diameter against a round length; its scale reference)
static var size_bar := true
## timecode mode (TC_MODES)
static var timecode := "auto"
## the timecode shows the time at the camera (age minus the light travel time) instead of the age
static var tc_at_camera := false
## overlay size factor on top of the resolution scaling (--overlay_scale)
static var overlay_scale := 1.0
## bumped on every change so the menu can re-sync its controls
static var version := 0


static func set_value(key: String, v: Variant) -> void:
	match key:
		"view":
			view = String(v)
		"slowmo":
			slowmo = bool(v)
		"slowmo_window":
			slowmo_window = String(v)
		"rings":
			rings = bool(v)
		"scale":
			scale = bool(v)
		"countdown":
			countdown = bool(v)
		"timecode":
			# (bool: the menu checkbox and --overlays ...timecode: true = full panel, false = auto)
			if v is bool:
				timecode = "full" if v else "auto"
			elif String(v) in TC_MODES:
				timecode = String(v)
			else:
				return
		"tc_at_camera":
			tc_at_camera = bool(v)
		"size_bar":
			size_bar = bool(v)
		"overlay_scale":
			overlay_scale = clampf(float(v), 0.25, 4.0)
		_:
			return
	version += 1


static func get_value(key: String) -> Variant:
	match key:
		"view":
			return view
		"slowmo":
			return slowmo
		"slowmo_window":
			return slowmo_window
		"rings":
			return rings
		"scale":
			return scale
		"countdown":
			return countdown
		"timecode":
			return timecode
		"tc_at_camera":
			return tc_at_camera
		"size_bar":
			return size_bar
		"overlay_scale":
			return overlay_scale
	return null


## The timecode drawn now: "off", "badge" or "full" (auto: the badge while slow motion runs).
static func timecode_shown(slow_running: bool) -> String:
	match timecode:
		"off":
			return "off"
		"badge", "full":
			return timecode
	return "badge" if slow_running else "off"


## Localized display name of a view (menu, toasts).
static func view_label(v: String) -> String:
	return Game.tr_key("vview." + v)

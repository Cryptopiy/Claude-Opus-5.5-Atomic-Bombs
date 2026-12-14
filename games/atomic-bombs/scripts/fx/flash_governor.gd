class_name FlashGovernor
extends RefCounted
## Photosensitivity safety net (task section 5: at most three full-screen flashes per second; WCAG 2.3.1
## "three flashes or below threshold"). Filters the screen-wide flash level (flash illuminance relative
## to the scene's ambient level) in DISPLAY time - the frame time of real-time play, the video time of a
## Movie Maker render. A flash is a rise of the level by more than RISE_RATIO over its running minimum
## (WCAG counts a pair of opposing changes of >= 10 % relative luminance; the eye adapts, so a factor
## 1.25 in scene illuminance is the smallest change that shows as a full-screen flash). After three such
## rises within one second, further rises are held at the current level until the window clears.
##
## The explosion model stays a pure function of the age; this filter only acts on continuous playback
## (display_dt > 0). Scrubbing, paused frames and the shot rig (display_dt = 0) bypass it, so stills and
## review renders are unaffected. A real double flash is two rises within ~1 s and is never held.

const RISE_RATIO := 1.25
const MIN_LEVEL := 0.05
# one second plus a margin: a closed 1 s window must never hold four rises (frame quantisation)
const WINDOW_S := 1.05
const MAX_RISES := 3

var enabled := true
var _rises: Array[float] = []
var _clock := 0.0
var _out := 0.0
var _floor := 0.0
var _peak := 0.0
var _rising := false


func reset() -> void:
	_rises.clear()
	_clock = 0.0
	_out = 0.0
	_floor = 0.0
	_peak = 0.0
	_rising = false


## Filtered level for a raw level; dt_display is the frame time (0 = paused / scrubbed: bypass).
func filter(level: float, dt_display: float) -> float:
	if not enabled or dt_display <= 0.0:
		return level
	_clock += dt_display
	while not _rises.is_empty() and _clock - _rises[0] > WINDOW_S:
		_rises.pop_front()
	var out := level
	if level <= _out:
		if _rising and level < _peak / RISE_RATIO:
			_rising = false
			_floor = level
		_floor = minf(_floor, level)
	else:
		if not _rising and level > maxf(_floor, MIN_LEVEL) * RISE_RATIO:
			if _rises.size() >= MAX_RISES:
				out = _out
			else:
				_rises.append(_clock)
				_rising = true
				_peak = level
		if _rising:
			_peak = maxf(_peak, out)
	_out = out
	return out


## Gain (0..1) that turns the raw level into the filtered one.
func gain(level: float, dt_display: float) -> float:
	var f := filter(level, dt_display)
	return 1.0 if level <= 1e-9 else clampf(f / level, 0.0, 1.0)


## Rises counted in the last second (for tests / HUD debug).
func rises_in_window() -> int:
	return _rises.size()

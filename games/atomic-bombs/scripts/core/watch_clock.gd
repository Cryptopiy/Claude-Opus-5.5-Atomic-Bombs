extends RefCounted
## Interactive wait between cues. An edit never changes the footage time base.
## The host calls step once per displayed frame and uses the resulting time
## increment for *all* world, ear and camera clocks. No scenes are reloaded.
const MAX_SPEED := 24.0
const MAX_STEP := .40
const QUIET_TAIL := 1.65
const EASE_DISTANCE := 1.80
const START_AT := 1.5

var active := false
var speed := 1.0
var ease_end := INF
var _ramp := 0.0


func clear() -> void:
	active = false
	speed = 1.0
	ease_end = INF
	_ramp = 0.0


## All entries are times on the game timeline. No real-world estimates are
## computed here. Preserve short actions and the final seconds of the drive.
func _boundary(at: float, cuts: PackedFloat64Array, last: float) -> float:
	var end := INF
	for cue: float in cuts:
		if cue < 0. or not is_finite(cue):
			continue
		if cue <= at:
			if at - cue < .95:
				return at
			continue
		var lead := 4.5 if is_equal_approx(cue, last) else QUIET_TAIL
		end = minf(end, cue - lead)
	return end


func arm(at: float, cuts: PackedFloat64Array, last: float) -> bool:
	clear()
	var t0 := maxf(at, START_AT)
	var t1 := _boundary(at, cuts, last)
	if not is_finite(t1) or t1 - t0 < 2.0:
		return false
	ease_end = t1
	active = true
	return true


func step(at: float, delta: float, cuts: PackedFloat64Array, last: float) -> float:
	if not active or delta <= 0.0:
		return delta
	# A view change may reveal a nearer cue while fast-forwarding.
	ease_end = minf(ease_end, _boundary(at, cuts, last))
	var gap := ease_end - at
	if gap <= 0. or not is_finite(gap):
		clear()
		return delta
	if at < START_AT:
		return delta
	_ramp = minf(1., _ramp + delta * 1.3)
	var boost := (MAX_SPEED - 1.) * smoothstep(0., 1., _ramp)
	# Square-root taper gives a bounded deceleration when the clock is close.
	# Be no faster than a 1x frame by the start of the protected interval.
	var k := minf(1., maxf(gap, 0.) / EASE_DISTANCE)
	var ceiling := 1. + minf(1.7 * gap, 7. * sqrt(gap)) * smoothstep(0., 1., k)
	var step_time := maxf(delta, minf(minf(MAX_STEP, gap), delta * minf(1. + boost, ceiling)))
	speed = step_time / delta
	if step_time >= gap:
		clear()
	return step_time

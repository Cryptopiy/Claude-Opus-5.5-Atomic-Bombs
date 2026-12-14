class_name SlowMotion
extends RefCounted
## Slow-motion schedule of the explosion age (v2 video tools, docs/v2/VIDEO_TOOLS.md).
##
## rate(age) = d(age) / d(video time) is a pure function of the explosion age: `slow` inside the
## window [t0, t1]; outside it the rate grows linearly with the age distance from the window,
## rate = slow + d / T, which in video time is an exponential ease (the speed doubles at equal
## intervals) from `slow` to 1 within `ramp_s` seconds of video (T = ramp_s / ln(1 / slow)). Movie
## Maker gives every frame exactly 1/fps of video time, so a render with the same arguments always
## produces the identical sequence of ages; inside the window the age advances by the fixed step
## slow / fps per frame.

var enabled := false
var t0 := 0.0
var t1 := 0.1
var slow := 0.01
var ramp_s := 1.5
## interactive hold (M during an explosion): slow from t0 with no end until released
var hold := false
## fixed age step per frame in microseconds (> 0 overrides `slow` from the frame time)
var step_us := 0.0
var label := "first100"


func configure(p_t0: float, p_t1: float, p_slow: float, p_ramp_s: float = 1.5) -> void:
	t0 = maxf(p_t0, 0.0)
	t1 = maxf(p_t1, t0)
	slow = clampf(p_slow, 1.0e-6, 1.0)
	ramp_s = maxf(p_ramp_s, 0.0)
	hold = false
	enabled = true


## Video-time derivative of the age at this age (1 = real time).
func rate(age: float) -> float:
	if not enabled:
		return 1.0
	var d := t0 - age
	if not hold:
		d = maxf(d, age - t1)
	if d <= 0.0:
		return slow
	return minf(1.0, slow + d / ramp_age())


## Age span (s) of each ramp's time constant: the ramp covers (1 - slow) * T of age in ramp_s of video.
func ramp_age() -> float:
	var ln := log(1.0 / slow) if slow < 0.999 else 1.0
	return maxf(ramp_s, 1.0e-3) / ln


## True while the schedule changes the speed at this age (inside the window or its ramps).
func engaged(age: float) -> bool:
	return enabled and rate(age) < 1.0 - 1.0e-9


## True once the age has left the window and its ramp-out (the schedule has ended).
func finished(age: float) -> bool:
	return enabled and not hold and age > t1 and rate(age) >= 1.0 - 1.0e-9


## Age increment over `dt` seconds of video starting at `age` (RK4 with sub-steps: the rate
## changes exponentially in the ramps; inside the window the step is exactly slow * dt).
func step(age: float, dt: float) -> float:
	if dt <= 0.0:
		return 0.0
	if step_us > 0.0:
		slow = clampf(step_us * 1.0e-6 / dt, 1.0e-6, 1.0)
	if rate(age) == slow and rate(age + slow * dt) == slow:
		return slow * dt
	var a := age
	var n := 8
	var h := dt / n
	for i in n:
		var k1 := rate(a)
		var k2 := rate(a + 0.5 * h * k1)
		var k3 := rate(a + 0.5 * h * k2)
		var k4 := rate(a + h * k3)
		a += h * (k1 + 2.0 * k2 + 2.0 * k3 + k4) / 6.0
	return a - age


## Video seconds the schedule spends between ages a and b (for docs and tests).
func video_seconds(a: float, b: float, dt: float = 1.0 / 60.0) -> float:
	var t := 0.0
	var age := a
	var guard := 0
	while age < b and guard < 2000000:
		age += step(age, dt)
		t += dt
		guard += 1
	return t


## Window [t0, t1] (s, as two 64-bit floats: a Vector2 would round a window like 0.0123456,0.0123789
## to float32) of a named slow-motion preset for this explosion, from the physics:
## first100 = the first 100 ms; flash = the double flash (first pulse, the brightness dip at
## t_min, the second maximum t2); breakaway = shock breakaway from the luminous ball;
## fireball = growth to the maximum size. contact = 40 ms before the selected
## subject starts moving through the following 120 ms of the same animation.
## "a,b" or "a:b" = any window in seconds.
static func window_for(name: String, prof: ExplosionProfile, contact_age: float = 0.0) -> Array[float]:
	var thermal := prof != null and prof.nuclear and not prof.is_column_kind()
	match name:
		"contact":
			var cue := maxf(contact_age, 0.0) if is_finite(contact_age) else 0.0
			return [maxf(0.0, cue - 0.040), cue + 0.120]
		"first100", "true", "":
			return [0.0, 0.1]
		"flash":
			if thermal:
				return [0.0, 3.0 * prof.t2]
			return [0.0, maxf(prof.conventional_fb_duration() if prof else 0.1, 0.05)]
		"breakaway":
			if thermal:
				return [0.0, 3.0 * BlastPhysics.t_breakaway(prof.w_kt)]
			return [0.0, 0.05]
		"fireball":
			if prof == null:
				return [0.0, 1.0]
			if prof.nuclear:
				return [0.0, maxf(prof.t_fb_max, 0.05)]
			return [0.0, maxf(prof.conventional_fb_duration(), 0.05)]
	# custom window "t0,t1" (or "t0:t1": a comma splits arguments in a .bat file)
	var parts := name.replace(":", ",").split(",", false)
	if parts.size() == 2 and parts[0].is_valid_float() and parts[1].is_valid_float():
		var a := maxf(parts[0].to_float(), 0.0)
		var b := maxf(parts[1].to_float(), a + 1.0e-5)
		return [a, b]
	return [0.0, 0.1]

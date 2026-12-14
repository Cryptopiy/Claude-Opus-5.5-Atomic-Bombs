class_name VideoCameraModel
extends RefCounted
## Camera model of the v2 video views (docs/v2/VIDEO_TOOLS.md, review c1): the ground cameras, the
## close fireball camera and the split-view panels are cameras, not the bunker observer's eye. The
## bunker keeps its eye model (Explosion.step_exposure, EyeFX white-out / glare / after-image); in a
## camera view the director turns the eye effects off and drives the exposure from this model:
##
##   ground cameras: a film-like auto exposure metered AT THE CAMERA on what the renderer shows: the
##     flash as it brightens the rendered frame (the sky's scattered flash g_flash and the fire
##     light, which reaches the ground with the renderer's 1/d law; not the physical illuminance the
##     bunker eye adapts to: the frame would go black, review c1), the fireball in its frame
##     (average metering: coverage x the ball's surface luminance, highlights capped at +4 EV), and
##     it opens up under the cloud's shadow. A daylight dust veil needs highlight protection.
##     Integrated over the age with a short attack (log-time) and a ~1 s release.
##   fireball camera: a fixed neutral-density filter: the ball's surface sits at about +2 EV for the
##     window end while a slow-motion window plays (the brightness dip and the second pulse stay
##     visible), and follows the ball in log-time otherwise; no auto exposure on top.
##
## The result is a compensation in stops below the time-of-day base exposure. Everything is a
## function of the explosion age and static inputs. Rendering at another frame rate or jumping
## back to an earlier frame reuses the same integration samples.

const C_LIGHT := 299792458.0
## exposed surface luminance the fireball camera aims for (~+2 EV over middle grey 0.18)
const FB_TARGET := 0.75
## Average contribution of the animated outdoor key to the camera's picture.
## The rest of the frame is sky, backlit walls and ambient fill.
const SCENE_KEY_SHARE := 0.035
## compensation limits (stops below the base exposure; negative = opened up)
const MAX_COMP := 14.0
## the fireball camera's ND range (the first thermal pulse of a megaton ball is ~2^24 over noon)
const MAX_ND := 26.0
const MIN_COMP := -3.5

var mode := "ground"
var comp := 0.0
var _t := -1.0e9
## index of the camera after cuts (VideoCameras pose "cut"): a cut starts the meter settled
var cut := 0
var _times := PackedFloat64Array()
var _compensations := PackedFloat64Array()
var _cuts := PackedInt32Array()


func reset() -> void:
	comp = 0.0
	_t = -1.0e9
	cut = 0
	_times.clear()
	_compensations.clear()
	_cuts.clear()


## The sample grid belongs to the scene clock. Build its prefix once and interpolate
## the final fraction of a step without inserting any render-frame times in the grid.
## This keeps seeks, pauses, stills, Movie Maker and interactive playback in sync.
## read(t) returns Vector2(target stops, camera number). A new angle has a settled meter.
## An optical filter can instead hold a fixed value through fixed_until.
func sample_at(t: float, read: Callable, fixed_until: float = 0.0) -> float:
	if t <= 0.0:
		comp = 0.0
		cut = 0
		_t = 0.0
		return comp
	if _times.is_empty():
		_times.append(0.0)
		_compensations.append(0.0)
		_cuts.append(0)
	while _times[-1] < t and _times.size() < 1024:
		var prev := _times[-1]
		# Fine ticks for the onset, logarithmic spacing for prolonged exposure.
		# 393 samples cover 360 s. A four-panel comparison uses under 80 KiB.
		var next := prev + 0.0001 + 0.03 * prev
		if prev < fixed_until:
			next = fixed_until
		if next > t:
			break
		var value: Vector2 = read.call(next)
		var level := _to_sample(next, _times.size() - 1, value, fixed_until)
		_times.append(next)
		_compensations.append(level)
		_cuts.append(int(value.y))
	var i := _times.bsearch(t, false) - 1
	if _times[i] == t:
		comp = _compensations[i]
		cut = _cuts[i]
	else:
		var value: Vector2 = read.call(maxf(t, fixed_until))
		comp = _to_sample(t, i, value, fixed_until)
		cut = int(value.y)
	_t = t
	return comp


func _to_sample(t: float, i: int, value: Vector2, fixed_until: float) -> float:
	if t <= fixed_until or int(value.y) != _cuts[i]:
		return value.x
	return _integrate(_compensations[i], value.x, t, t - _times[i])


func _integrate(start: float, target: float, t: float, dt: float) -> float:
	var tau := (0.25 * t + 0.002) if target > start else (1.0 + 0.1 * t)
	if mode == "fireball":
		tau = 0.3 * t + 0.001
	var value := lerpf(start, target, 1.0 - exp(-dt / tau))
	# Let the flash flare briefly, then recover the foreground. An unrestricted
	# release after a large change can leave the entire street black for seconds.
	if mode == "ground" and target < start:
		value = minf(value, target + 0.55)
	return value


## Surface luminance of the fireball in the volume's emission units (bb_lum(T) x emission scale x
## opacity, the same law as vol_march.comp before the exposure).
static func ball_lum(prof: ExplosionProfile, t: float) -> float:
	if t <= 0.0:
		return 0.0
	var fs := prof.fireball_state(t)
	if float(fs["radius"]) <= 0.0:
		return 0.0
	var temp := float(fs["temp"])
	var x := temp / 8000.0
	return x * x * x * x * smoothstep(650.0, 1500.0, temp) * float(fs["emis"]) * float(fs["opacity"])


## Brightening of the rendered frame by the flash relative to the daylight scene (the sky's
## scattered flash, Explosion._update_globals: g_flash, sky + 0.4 g_flash over about half of the
## frame; the fire light at the camera, Explosion._update_lights: omni, attenuation 1/d).
static func render_flash(prof: ExplosionProfile, t: float, d_obs: float, d_cam: float, humidity: float, amb: float) -> float:
	if t <= 0.0:
		return 0.0
	var fs := prof.fireball_state(t)
	var pw := prof.light_power(t)
	if prof.is_column_kind():
		pw *= 0.05
	if prof.nuclear and not prof.is_column_kind():
		var hs0 := prof.head_state(t)
		pw *= maxf(float(fs["opacity"]), 0.3 if float(hs0["heat_glow"]) > 0.0 else 0.0)
	var gflash := clampf(pw * pow(maxf(prof.w_kt, 0.0001), 0.3) * BlastPhysics.transmittance(d_obs, humidity) * 0.3, 0.0, 20.0)
	if prof.conventional:
		gflash *= 0.2
	var illum := flash_at_bunker(prof, t, d_obs, humidity)
	var rng := clampf(d_obs * 3.0, 2000.0, 400000.0)
	var energy := illum * 18.0 * d_obs * d_obs / (rng * rng)
	var nd := d_cam / rng
	nd = maxf(1.0 - nd * nd * nd * nd, 0.0)
	var fire := energy * nd * nd / maxf(d_cam, 1.0)
	return (0.2 * gflash + fire) / maxf(amb, 1.0e-3)


## Illuminance of the flash at the bunker (in "noon suns"), as Explosion._update_lights computes it.
static func flash_at_bunker(prof: ExplosionProfile, t: float, d_obs: float, humidity: float) -> float:
	if t <= 0.0:
		return 0.0
	if prof.nuclear and not prof.is_column_kind():
		return BlastPhysics.flash_illuminance(prof.w_kt, t, d_obs, humidity)
	if prof.nuclear:
		return prof.light_power(t) * 50.0 * BlastPhysics.transmittance(d_obs, humidity)
	var fr := float(prof.fireball_state(t)["radius"])
	return prof.light_power(t) * 20.0 * fr * fr / maxf(d_obs * d_obs, 1.0) * 1000.0 * BlastPhysics.transmittance(d_obs, humidity)


## Fraction of the frame the fireball covers for a pose {xf, fov (horizontal deg)} (0..1).
static func ball_coverage(prof: ExplosionProfile, gz: Vector3, pose: Dictionary, t: float, aspect: float) -> float:
	if pose.is_empty() or t <= 0.0:
		return 0.0
	var fs := prof.fireball_state(t)
	var r := float(fs["radius"])
	if r <= 0.0 or float(fs["opacity"]) <= 0.05:
		return 0.0
	var xf: Transform3D = pose["xf"]
	var c := gz + Vector3(0.0, float(fs["center_y"]), 0.0)
	var d := c - xf.origin
	var dist := maxf(d.length(), r * 1.05)
	var ang_r := asin(clampf(r / dist, 0.0, 1.0))
	var hf := deg_to_rad(float(pose["fov"])) * 0.5
	var vf := atan(tan(hf) / aspect)
	var lc := xf.basis.inverse() * d
	if lc.z >= 0.0:
		return 0.0
	# angular distance of the ball centre from the frame centre (shifted frustum: its centre)
	var sh := float(pose.get("shift", 0.0))
	var ax := atan(lc.x / -lc.z)
	var ay := atan(lc.y / -lc.z) - atan(sh * tan(vf))
	if absf(ax) > hf + ang_r or absf(ay) > vf + ang_r:
		return 0.0
	var area := PI * ang_r * ang_r
	return clampf(area / (4.0 * hf * vf), 0.0, 1.0)


## Stops the camera opens up for the dust sheet behind the shock front around it (the same ring the
## compute volume draws: dust = (front radius, sheet height, opacity, ragged), vol_fields.glh).
static func dust_open(dust: Vector4, cam_ground: float) -> float:
	if dust.z <= 0.0 or dust.x <= 1.0:
		return 0.0
	var h := maxf(dust.y, 0.5)
	var x := dust.x - cam_ground
	var dens := smoothstep(-h * 0.6, h * 0.5, x) * exp(-maxf(x, 0.0) / maxf(h * 4.0 + dust.x * 0.04, 1.0)) * dust.z
	return 3.0 * (1.0 - exp(-3.0 * dens))


## Stops the camera opens up inside the dust skirt around ground zero (ExplosionProfile.skirt_state:
## radius, height, density) for a camera at ground range cam_ground, cam_h above the ground. The
## skirt thins toward its toe as the volume draws it (skirt_profile in shaders/compute/
## vol_fields.glh): the layer's height and the opening scale with it (review c2: the split view's
## 5 psi panel near the toe opened 2.7 stops for a thin haze and its sunlit ground burned out).
static func skirt_open(prof: ExplosionProfile, t: float, shock_r: float, cam_ground: float, cam_h: float) -> float:
	var ks := prof.skirt_state(t, shock_r)
	var r := float(ks["radius"])
	var dens := float(ks["density"])
	if r <= 1.0 or dens <= 0.0:
		return 0.0
	var h := float(ks["height"])
	var x := cam_ground / r
	var pr := skirt_profile(x)
	# beyond the toe the volume's noise still draws a low dust layer out to 1.3 R + h / 2 (the wall
	# that reaches a camera outside the skirt's radius well before its front, skirt_density)
	var edge := 1.3 + 0.5 * h / r
	pr = maxf(pr, 0.35 * (1.0 - smoothstep(edge - 0.15, edge, x)))
	var hh := h * pr
	var inside := (1.0 - smoothstep(hh * 0.7, maxf(hh * 1.1, hh * 0.7 + 0.1), cam_h))
	return 3.0 * (1.0 - exp(-1.5 * dens * pr * inside))


## The skirt's relative height at x = ground range / skirt radius: highest at the cloud foot,
## tapering to the toe (a copy of skirt_profile in shaders/compute/vol_fields.glh, base surge
## variant left out).
static func skirt_profile(x: float) -> float:
	return lerpf(1.0, 0.3, smoothstep(0.15, 1.0, x)) * (1.0 - smoothstep(0.72, 1.25, x))


## Stops the camera opens up in the cloud's shadow (sun / sky occlusion 0..1 at the camera).
static func shadow_open(sun_occ: float, sky_occ: float) -> float:
	var lit := clampf(0.75 * sun_occ + 0.25 * sky_occ, 0.02, 1.0)
	return minf(log(1.0 / lit) / log(2.0), 3.0)


## Target compensation (stops) of a ground camera at age t.
## m: {prof, gz, cam (position), pose (at t), aspect, d_obs (bunker slant), humidity, amb,
##     base (base exposure), open (stops: dust + shadow, measured now)}
static func ground_target(m: Dictionary, t: float) -> float:
	var prof: ExplosionProfile = m["prof"]
	var gz: Vector3 = m["gz"]
	var cam: Vector3 = m["cam"]
	var burst := gz + Vector3(0.0, maxf(prof.hob, 0.0), 0.0)
	var d_cam := maxf(burst.distance_to(cam), 1.0)
	var d_obs := maxf(float(m["d_obs"]), 1.0)
	var amb := maxf(float(m["amb"]), 1.0e-3)
	var lum := float(m.get("scene_lum", -1.0))
	if lum < 0.0:
		lum = render_flash(prof, t, d_obs, d_cam, float(m["humidity"]), amb)
	var cov := ball_coverage(prof, gz, m.get("pose", {}), t, float(m.get("aspect", 16.0 / 9.0)))
	var lb := ball_lum(prof, t) * float(m["base"]) / 0.18
	var highlight := clampf(lb, 1.0 + lum, 16.0 * (1.0 + lum))
	# The accessibility trim is applied after the highlight knee. Only
	# the part above the surrounding light level contributes to glare.
	var core_gain := float(m.get("core_gain", 1.0))
	if core_gain < 1.0:
		highlight = lerpf(1.0 + lum, highlight, core_gain)
	var metered := (1.0 - cov) * (1.0 + lum) + cov * highlight
	return clampf(log(maxf(metered, 1.0e-6)) / log(2.0) - float(m.get("open", 0.0)), MIN_COMP, MAX_COMP)


## Target compensation (stops) of the fireball camera: the ball's surface at FB_TARGET.
static func fireball_target(prof: ExplosionProfile, t: float, base: float, scene_lum: float) -> float:
	var lb := ball_lum(prof, t) * base
	var c_ball := log(maxf(lb / FB_TARGET, 1.0e-6)) / log(2.0)
	var c_scene := log(1.0 + maxf(scene_lum, 0.0)) / log(2.0)
	return clampf(maxf(c_ball, c_scene), 0.0, MAX_ND)


## Advances the compensation to age t (dt = the age step) toward `target` (stops). Attack in
## log-time (0.25 t + 2 ms: each thermal pulse over-exposes for a moment, like a camera's meter
## lagging behind), release over ~1 s; a backward jump restarts the meter at the target.
func step(t: float, dt: float, target: float) -> float:
	if dt <= 0.0 or t < _t - 1.0e-6 or _t < -1.0e8:
		comp = target if t > 0.0 else 0.0
		_t = t
		return comp
	var n := clampi(int(ceil(dt / 0.02)), 1, 400)
	var h := dt / n
	for i in n:
		var ti := t - dt + h * (i + 1)
		comp = _integrate(comp, target, maxf(ti, 0.0), h)
	_t = t
	return comp


## Exposure multiplier for a compensation (stops) on the time-of-day base exposure.
static func exposure(base: float, c: float) -> float:
	return base * pow(2.0, -c)

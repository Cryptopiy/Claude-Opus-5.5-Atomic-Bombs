class_name BlastPhysics
extends RefCounted
## Explosion physics: closed-form fits from Glasstone & Dolan (1962/1977), Fletcher 1963,
## the DNA 1-kt standard, Brode 1986, Miller 1963 (cloud, as coded in NUKEMAP), Sublette's Nuclear
## Weapons FAQ, Sedov-Taylor; conventional HE: the v1 scaled nuclear envelope (HE_RADIUS_FACTOR) and, since
## review cycle 4, Kingery-Bulmash (Swisdak 1994 fit) with TM 5-1300 Figs 2-15/2-16. Sources and the resolution
## of disputed values: docs/RESEARCH_NOTES.md, docs/v2/research/R3_PHYSICS_V2.md and docs/v2/PHYSICS_V2.md
## (every v2 formula with its source, validity range and selftest). Thread safety: call warm_up() once on
## the main thread before using BlastPhysics from worker threads (ExplosionProfile._derive does it).
## W is the yield in KILOTONS of TNT. Distances in metres, times in seconds, pressure in psi,
## speeds in m/s, radiant exposure in cal/cm^2, angles in degrees unless marked.
## Everything here is a pure function of its arguments (determinism contract, R7 section 5).

const FT := 0.3048
const MI := 1609.344
const KT_J := 4.184e12
const RHO_AIR := 1.2
const C0 := 343.0
const P0_PSI := 14.7
const PSI_PA := 6894.76
const GAMMA := 1.4
const SEISMIC_V := 1800.0     # m/s, P-wave in alluvium (arrives before the air wave); Yucca Flat 1200-2000 m/s
## v1 HE radii = 0.82 x the nuclear optimum-HOB envelope at the same yield (181 m vs 220 m at 1 t, 1 psi). Not
## Kingery-Bulmash (review cycle 4 #3, label corrected): the resulting HE peak is 0.40 / 0.68 / 0.88 / 1.07 /
## 1.18 / 1.20 / 1.15 / 1.08 / 1.05 x KB (kb_incident_pressure) at Z 3 / 5 / 7 / 10 / 15 / 20 / 30 / 40 / 80
## ft/lb^1/3. Kept for the v1 callers (radius_for_pressure, overpressure, arrival_time with conventional).
const HE_RADIUS_FACTOR := 0.82
const EARTH_R := 6371000.0
const REFRACTION_K := 0.13    # visible-light refraction coefficient (R_eff = R / (1 - k)); UNVERIFIED, R3 9.6
const VIS_GD_KM := 19.31      # G&D Fig 7.42 / 7.98 'typical clear day' visibility (12 miles)

## reflection regimes on the ground (reflection_regime)
const REG_REGULAR := 0
const REG_MACH := 1

# Lazily built statics (review cycle 4 #6): built once under _mx (thermal-pulse CDF, damage database) and
# read-only afterwards; warm_up() builds them up front on the main thread. _mx also guards the first-pulse
# memo (_fp_w, _fp_k) and the ignition warning set (_ign_warned).
static var _mx := Mutex.new()
static var _pulse_cdf := PackedFloat64Array()
static var _pulse_total := 0.0
static var _pulse_ready := false
static var _damage_db := {}
static var _db_ready := false

# Knee of the v2 HOB overpressure (tools/physics_tables.py): for p = 10^(-1 + 5 i / 125) psi the
# largest 1-kt ground range (m) over all burst heights, and the 1-kt optimum burst height (m): up to
# 20 psi the weighted centroid of the heights whose range is >= 0.98 of the maximum (smooth where the
# range hardly depends on HOB), from 40 psi up G&D's knee (middle of the >= 0.99 band of each digitised
# Fig 3.73 contour, docs/v2/physics_data/gd77_fig3_73_knee.csv), log-blended over 20-40 psi.
const _KNEE_LAST := 125
const _KNEE_R := [10750.0, 9964.0, 9240.0, 8613.0, 8058.0, 7547.0, 7094.0, 6673.0, 6279.0, 5907.0, 5555.0, 5221.0, 4902.0, 4599.0, 4311.0, 4038.0, 3780.0, 3537.0, 3310.0, 3098.0, 2898.0, 2710.0, 2532.0, 2361.0, 2197.0, 2040.0, 1891.0, 1754.0, 1628.0, 1524.0, 1435.0, 1352.0, 1274.0, 1201.0, 1131.0, 1064.0, 1001.0, 941.0, 883.8, 829.6, 778.3, 729.9, 684.4, 641.7, 602.1, 566.1, 534.1, 506.4, 482.5, 461.8, 443.0, 425.5, 408.4, 390.6, 370.7, 347.6, 323.5, 298.4, 273.4, 250.2, 230.1, 212.9, 198.1, 185.1, 173.5, 163.3, 155.2, 149.1, 143.3, 137.8, 132.5, 127.5, 122.8, 118.2, 113.9, 109.8, 105.8, 102.0, 98.41, 94.95, 91.64, 88.47, 85.43, 82.51, 79.71, 77.02, 74.44, 71.96, 69.57, 67.3, 65.19, 63.15, 61.19, 59.3, 57.48, 55.72, 54.15, 52.68, 51.25, 49.88, 48.54, 47.26, 46.01, 44.8, 43.64, 42.5, 41.41, 40.34, 39.31, 38.31, 37.34, 36.39, 35.48, 34.59, 33.72, 32.88, 32.06, 31.27, 30.5, 29.74, 29.01, 28.3, 27.6, 26.92, 26.26, 25.62]
const _KNEE_H := [1486.0, 1515.0, 1520.0, 1503.0, 1498.0, 1442.0, 1359.0, 1280.0, 1211.0, 1149.0, 1091.0, 1035.0, 980.0, 925.7, 871.7, 817.7, 764.1, 711.5, 661.1, 616.1, 579.9, 552.5, 531.7, 514.4, 497.4, 477.4, 455.8, 435.1, 415.4, 396.5, 378.5, 361.3, 344.9, 336.6, 336.5, 336.4, 336.4, 336.3, 336.2, 336.2, 336.1, 325.2, 314.1, 303.4, 293.1, 281.6, 269.4, 257.7, 246.5, 235.8, 225.6, 219.2, 213.1, 207.1, 201.2, 196.2, 191.7, 187.3, 181.9, 175.5, 169.2, 163.2, 157.1, 147.9, 139.1, 130.9, 123.2, 115.9, 108.4, 100.7, 93.61, 86.99, 80.85, 75.13, 69.83, 64.89, 60.55, 56.49, 52.71, 49.18, 45.88, 42.81, 39.94, 38.25, 37.72, 37.19, 36.67, 36.15, 35.65, 35.15, 34.66, 34.17, 33.69, 33.04, 32.25, 31.48, 30.73, 29.99, 29.27, 28.57, 27.89, 27.05, 26.23, 25.44, 24.67, 23.92, 23.2, 22.5, 21.82, 21.16, 20.52, 19.9, 19.29, 18.71, 18.15, 17.6, 17.06, 16.55, 16.05, 15.56, 15.09, 14.64, 14.19, 13.76, 13.35, 12.95]

# G&D 1977 Tables 7.35 / 7.40: radiant exposure (cal/cm^2) for ignition / damage at the
# 35 kt, 1.4 Mt and 20 Mt yield columns.
const IGNITION := {
	"newspaper_shredded": [4.0, 6.0, 11.0], "newspaper_dark_picture": [5.0, 7.0, 12.0],
	"newspaper_printed": [6.0, 8.0, 15.0], "kraft_paper": [10.0, 13.0, 20.0], "bond_paper": [24.0, 30.0, 50.0],
	"deciduous_leaves": [4.0, 6.0, 8.0], "fine_grass": [5.0, 8.0, 10.0], "coarse_grass": [6.0, 9.0, 11.0],
	"pine_needles": [10.0, 16.0, 21.0], "cotton_rags": [10.0, 15.0, 20.0], "cotton_shirting": [14.0, 21.0, 28.0],
	"denim": [12.0, 27.0, 44.0], "khaki_cotton": [20.0, 30.0, 39.0], "rayon_acetate_drapery": [9.0, 22.0, 28.0],
	"heavy_cotton_drapery": [15.0, 18.0, 34.0], "muslin_window_shade": [7.0, 13.0, 19.0],
	"canvas_white": [13.0, 28.0, 51.0], "canvas_olive": [12.0, 18.0, 28.0], "rayon_black": [9.0, 20.0, 26.0],
	"plywood_flaming": [9.0, 16.0, 20.0], "black_rubber": [10.0, 20.0, 25.0],
	"aircraft_white_paint_blister": [15.0, 30.0, 40.0], "coral_sand_popcorn": [15.0, 27.0, 47.0],
	"siliceous_sand_popcorn": [11.0, 19.0, 35.0],
}
## v1 material names (range_objects.gd) -> G&D rows with the same (or the nearest) values
const IGNITION_ALIAS := {
	"paper": "newspaper_shredded", "leaves": "deciduous_leaves", "grass": "fine_grass",
	"cotton": "canvas_olive", "wood": "plywood_flaming",
}

# G&D 1977 Fig 5.146 (drag-sensitive targets, optimum HOB): damage range D = D1 W^n (ft, W in kt),
# [severe D1, severe n, moderate D1, moderate n]; digitised in R3 section 7.2 (+-20 %).
const DRAG_ITEMS := {
	1: [639.0, 0.401, 845.0, 0.401], 2: [557.0, 0.401, 639.0, 0.401], 3: [557.0, 0.401, 616.0, 0.401],
	4: [1699.0, 0.401, 1985.0, 0.401], 5: [1254.0, 0.401, 1404.0, 0.401], 6: [479.0, 0.401, 801.0, 0.401],
	7: [1194.0, 0.401, 1194.0, 0.401], 8: [1585.0, 0.401, 1585.0, 0.401], 9: [1891.0, 0.395, 2454.0, 0.390],
	10: [2716.0, 0.386, 3559.0, 0.369], 11: [655.0, 0.334, 746.0, 0.334], 12: [339.0, 0.334, 533.0, 0.334],
	13: [559.0, 0.334, 638.0, 0.334],
}


# ---------------------------------------------------------------- fireball

## Roll-off above 1 Mt: min(1, (W/1000)^-0.03) (Bravo 6.8 km, Tsar 8.2 km diameters).
static func megaton_factor(w_kt: float) -> float:
	return minf(1.0, pow(maxf(w_kt, 1e-9) / 1000.0, -0.03))


## Maximum luminous fireball radius (m): 61 m W^0.4 in free air, 79 m W^0.4 for contact bursts.
static func fireball_r_max(w_kt: float, surface: bool) -> float:
	return (79.0 if surface else 61.0) * pow(w_kt, 0.4) * megaton_factor(w_kt)


## Radius at shock breakaway: 33.5 / 44.2 m W^0.4 (G&D eq. 2.127.1: 110 / 145 W^0.4 ft).
static func fireball_r_breakaway(w_kt: float, surface: bool) -> float:
	return (44.2 if surface else 33.5) * pow(w_kt, 0.4) * megaton_factor(w_kt)


## First thermal minimum: 3.5 ms W^0.4 (v1 law, kept by D060 / R8 L-5): Brode 1968 eq. 28 and Small & Brode
## give 60 W_Mt^0.4 ms +-35 % (3.8 ms W_kt^0.4, no density term); G&D 1977 s2.125-2.126: 11 ms at 20 kt,
## times scaling about as W^0.4. 11.6 ms at 20 kt, 55 ms at 1 Mt, 0.198 s at 24.2 Mt, 0.27 s at 50 Mt.
## The 2.5 ms W^0.5 law (G&D 1962/64 s2.116; 79 ms at 1 Mt, 0.56 s at 50 Mt) is superseded: G&D 1977
## dropped it together with its W^0.5 t_max, and it lies outside Brode's band above ~1 Mt.
static func t_min(w_kt: float) -> float:
	return 0.0035 * pow(maxf(w_kt, 0.0), 0.4)


## Second thermal maximum: 0.0417 W^0.44 s (G&D eq. 7.85.1).
static func t_second_max(w_kt: float) -> float:
	return 0.0417 * pow(w_kt, 0.44)


static func t_breakaway(w_kt: float) -> float:
	return 1.36 * t_min(w_kt)


## Time to the maximum luminous size ~ 10 t2.
static func t_fireball_max(w_kt: float) -> float:
	return 10.0 * t_second_max(w_kt)


## Sedov-Taylor blast radius. Free air uses E = 0.5 W (hydrodynamic share); a surface/tower
## hemisphere behaves like a sphere of ~E = W (Trinity's measured 138 m at 25 ms).
static func sedov_taylor_r(w_kt: float, t: float, surface := false) -> float:
	if t <= 0.0:
		return 0.0
	var e := w_kt * KT_J * (1.0 if surface else 0.5)
	return 1.033 * pow(e * t * t / RHO_AIR, 0.2)


## Luminous fireball radius vs time: Sedov-Taylor early, smoothly limited by R_max.
static func fireball_radius(w_kt: float, t: float, surface: bool) -> float:
	if t <= 0.0:
		return 0.0
	var rst := sedov_taylor_r(w_kt, t, surface)
	var rmax := fireball_r_max(w_kt, surface)
	var n := 4.0
	return pow(pow(rst, -n) + pow(rmax, -n), -1.0 / n)


## Normalised thermal power of the main pulse P/Pmax vs tau = t/t_max (G&D Fig 7.84):
## tau <= 1: (1+k) tau^m / (1 + k tau^n), m 1.8814, n 3.8301, k = m/(n-m) (P(1) = 1, P'(1) = 0; R3 6.2);
## 1 < tau <= 10: 1 / (1 + 1.353 (tau-1)^e), e = 1.3715 + 0.7305 exp(-(tau-1)/0.6374) (review cycle 1 refit:
## the exponent is larger just after the maximum, where the old 1/(1 + 1.3385 (tau-1)^1.3649) was up to
## 0.08 low; max |e| 0.014 for 0.5 <= tau <= 2);
## beyond: P(10) (tau/10)^-1.666, the exponent set so that E(10 t_max) = 0.80 (G&D s7.85).
const _PULSE_TAIL := 1.66602
static func pulse_shape(tau: float) -> float:
	if tau <= 0.0:
		return 0.0
	if tau <= 1.0:
		var m := 1.8814
		var n := 3.8301
		var k := m / (n - m)
		return (1.0 + k) * pow(tau, m) / (1.0 + k * pow(tau, n))
	if tau <= 10.0:
		var u := tau - 1.0
		return 1.0 / (1.0 + 1.353 * pow(u, 1.3715 + 0.7305 * exp(-u / 0.6374)))
	return _pulse_p10() * pow(tau / 10.0, -_PULSE_TAIL)


static func _pulse_p10() -> float:
	return 1.0 / (1.0 + 1.353 * pow(9.0, 1.3715 + 0.7305 * exp(-9.0 / 0.6374)))


## Normalised thermal power (1 at the second maximum) including the first (UV) pulse spike
## (~1 % of the energy, NWFAQ): p1 = 0.9 y e^(1-y), y = k t / t_min, with k chosen per yield so that the
## minimum of p1 + p2 falls exactly at t_min (G&D 1977 2.125: ~11 ms at 20 kt; Brode 1968: 60 ms at 1 Mt +-35 %).
static func thermal_power(w_kt: float, t: float) -> float:
	if t <= 0.0:
		return 0.0
	var tm := t_min(w_kt)
	var p2 := pulse_shape(t / t_second_max(w_kt))
	var y := t * _first_pulse_k(w_kt) / tm
	var p1 := 0.9 * y * exp(1.0 - y)
	return p1 + p2


static var _fp_w := -1.0
static var _fp_k := 6.0


## Builds every lazily initialised static of BlastPhysics now (thermal-pulse CDF _pulse_cdf, damage database
## _damage_db; ~5 ms the first time, then two flag checks). Call it once on the main thread before
## BlastPhysics is used from worker threads; ExplosionProfile._derive calls it. Review cycle 4 #6: c3 built
## these (and the waveform_integral table, now the constant _WF_INT) on first use, unsynchronised. The lazy
## paths are mutex-guarded too, so a missing warm-up costs time, not correctness.
static func warm_up() -> void:
	_ensure_cdf()
	_db()


## Decay constant k of the first pulse: d(p1 + p2)/dt = 0 at t_min, i.e. 0.9 k (k-1) e^(1-k) = t_min dP2/dt
## (bisection on the falling branch k > 2.618; memoised per yield, a pure function of w).
static func _first_pulse_k(w_kt: float) -> float:
	_mx.lock()
	var hit := w_kt == _fp_w
	var kk := _fp_k
	_mx.unlock()
	if hit:
		return kk
	var tm := t_min(w_kt)
	var tx := t_second_max(w_kt)
	var tau := tm / tx
	var h := 1e-4 * tau
	var target := (pulse_shape(tau + h) - pulse_shape(tau - h)) / (2.0 * h) * tau
	var lo := 2.618
	var hi := 60.0
	for i in 60:
		var k := 0.5 * (lo + hi)
		if 0.9 * k * (k - 1.0) * exp(1.0 - k) > target:
			lo = k
		else:
			hi = k
	var k_out := 0.5 * (lo + hi)
	_mx.lock()
	_fp_w = w_kt
	_fp_k = k_out
	_mx.unlock()
	return k_out


static func _ensure_cdf() -> void:
	if _pulse_ready:
		return
	_mx.lock()
	if _pulse_ready:
		_mx.unlock()
		return
	# cumulative integral of pulse_shape on a log grid tau = 10^(-3..1), 400 entries; analytic tail
	# beyond tau = 10: P10 * 10 / (a - 1), a = _PULSE_TAIL (G&D normalisation: E(10 t_max) = 0.80)
	var n := 400
	var cdf := PackedFloat64Array()
	cdf.resize(n)
	var acc := 0.0
	var prev_tau := 0.0
	var prev_p := 0.0
	for i in n:
		var tau := pow(10.0, -3.0 + 4.0 * float(i) / (n - 1))
		var p := pulse_shape(tau)
		acc += 0.5 * (p + prev_p) * (tau - prev_tau)
		cdf[i] = acc
		prev_tau = tau
		prev_p = p
	var total := acc + _pulse_p10() * 10.0 / (_PULSE_TAIL - 1.0)
	for i in n:
		cdf[i] /= total
	_pulse_total = total
	_pulse_cdf = cdf
	_pulse_ready = true
	_mx.unlock()


## Fraction of the thermal energy (main pulse) radiated by time t (G&D Fig 7.84 'E', 0.80 at 10 t_max).
static func thermal_fraction(w_kt: float, t: float) -> float:
	if t <= 0.0:
		return 0.0
	_ensure_cdf()
	var tau := t / t_second_max(w_kt)
	if tau > 10.0:
		var tail := _pulse_p10() * 10.0 / (_PULSE_TAIL - 1.0) * (1.0 - pow(tau / 10.0, 1.0 - _PULSE_TAIL))
		return _pulse_cdf[_pulse_cdf.size() - 1] + tail / _pulse_total
	var n := _pulse_cdf.size()
	var x := (log(tau) / log(10.0) + 3.0) / 4.0 * float(n - 1)
	if x <= 0.0:
		return 0.0
	if x >= float(n - 1):
		return _pulse_cdf[n - 1]
	var i := int(x)
	return lerpf(_pulse_cdf[i], _pulse_cdf[i + 1], x - i)


## Time by which 80 % of the thermal energy has been emitted: 10 t_max (G&D s7.85).
static func t_thermal_80(w_kt: float) -> float:
	return 10.0 * t_second_max(w_kt)


## Apparent (brightness) temperature: Stefan-Boltzmann with P = 4 pi sigma T^4 R^2 anchored
## to 8000 K at the second maximum; early shock-front temperatures before t_min.
static func fireball_temperature(w_kt: float, t: float, surface := false) -> float:
	if t <= 0.0:
		return 100000.0
	var tm := t_min(w_kt)
	var t2 := t_second_max(w_kt)
	if t < tm:
		var x := clampf(log(t / (tm * 0.01)) / log(100.0), 0.0, 1.0)
		return exp(lerpf(log(60000.0), log(3300.0), x))
	if t < t2:
		var x2 := clampf(log(t / tm) / log(t2 / tm), 0.0, 1.0)
		return lerpf(3300.0, 8000.0, x2 * x2 * (3.0 - 2.0 * x2))
	var r2 := fireball_radius(w_kt, t2, surface)
	var r := fireball_radius(w_kt, t, surface)
	var temp := 8000.0 * pow(pulse_shape(t / t2), 0.25) * sqrt(r2 / maxf(r, 1e-3))
	return maxf(temp, 600.0)


# ---------------------------------------------------------------- blast wave (v1 envelope, kept)

## Optimum-HOB airburst radius for a pressure (Sublette/G&D: 2.2, 1.0, 0.71, 0.45, 0.28 km W^1/3).
static func _r_opt(w_kt: float, p_psi: float) -> float:
	var k := 2200.0 * pow(w_kt, 1.0 / 3.0)
	if p_psi >= 1.0:
		return k * pow(p_psi, -2.0 / 3.0)
	# far field: DNA free-air shape spliced at 1 psi (falls as 1/(R sqrt(ln R)))
	var lo := k
	# (bracket up to 1e5 k: with 2000 k the search saturated for small HE charges beyond ~170 km and
	# overpressure() fell to its 1e-5 psi floor - a 25 dB step)
	var hi := k * 1.0e5
	for i in 70:
		var mid := sqrt(lo * hi)
		if _far_field(w_kt, mid) > p_psi:
			lo = mid
		else:
			hi = mid
	return sqrt(lo * hi)


static func _dna_free_air_pa(r_scaled: float) -> float:
	var r := maxf(r_scaled, 1.0)
	var a := r / 445.42
	return 3.04e11 / (r * r * r) + 1.13e9 / (r * r) + 7.9e6 / (r * sqrt(log(a + 3.0 * exp(-sqrt(a) / 3.0))))


## Overpressure below 1 psi: DNA curve stretched so that 1 psi falls at the optimum-HOB radius.
static func _far_field(w_kt: float, r: float) -> float:
	var k := 2200.0 * pow(w_kt, 1.0 / 3.0)
	var stretch := 1129.0 / 2200.0            # DNA free-air 1 psi radius / optimum fit radius (1 kt)
	var rs := r / pow(w_kt, 1.0 / 3.0) * stretch
	var r1 := k / pow(w_kt, 1.0 / 3.0) * stretch
	return _dna_free_air_pa(rs) / _dna_free_air_pa(r1)


## Contact-surface / optimum-HOB radius ratio, pressure dependent (Fletcher eq. 2.5 / G&D 1962).
static func surface_factor(p_psi: float) -> float:
	var ps := [1.0, 3.0, 5.0, 10.0, 20.0, 50.0, 100.0]
	var fs := [0.55, 0.60, 0.64, 0.70, 0.77, 0.85, 0.90]
	return _interp_log(clampf(p_psi, 1.0, 100.0), ps, fs)


## Radius (m) at which the given peak overpressure is reached. v1 OPTIMUM-HOB ENVELOPE for air bursts
## (every point as if the burst were at the best height for it); new code: radius_for_pressure_at().
static func radius_for_pressure(w_kt: float, p_psi: float, surface := false, conventional := false) -> float:
	var r := _r_opt(w_kt, p_psi)
	if conventional:
		# v1 HE: the nuclear envelope at 0.82 x the range (18.2 m M^(1/3) at 1 psi; NOT Kingery-Bulmash, see
		# HE_RADIUS_FACTOR; the KB peak is kb_incident_pressure)
		return r * HE_RADIUS_FACTOR
	if surface:
		r *= surface_factor(p_psi)
	return r


## Peak overpressure (psi) at slant distance r (m). v1 OPTIMUM-HOB ENVELOPE for air bursts (ignores the
## real burst height; R3 1.1: +60..85 % at moderate range for low and high bursts). Kept unchanged
## for its callers; new code: overpressure_at() / overpressure_hob().
static func overpressure(w_kt: float, r: float, surface := false, conventional := false) -> float:
	if r <= 1.0:
		r = 1.0
	if not surface and not conventional:
		var k := 2200.0 * pow(w_kt, 1.0 / 3.0)
		if r <= k:
			return pow(k / r, 1.5)
		return _far_field(w_kt, r)
	# invert radius_for_pressure (monotonic) in log space
	var lo := log(1e-5)
	var hi := log(1e5)
	for i in 50:
		var mid := 0.5 * (lo + hi)
		if radius_for_pressure(w_kt, exp(mid), surface, conventional) > r:
			lo = mid
		else:
			hi = mid
	return exp(0.5 * (lo + hi))


## Shock front speed (m/s), Rankine-Hugoniot, ideal gas (G&D 3.55).
static func shock_speed(p_psi: float) -> float:
	return C0 * sqrt(1.0 + 6.0 * p_psi / (7.0 * P0_PSI))


## Peak dynamic pressure q = 5 p^2 / (2 (7 P0 + p)) (psi; G&D eq. 3.55.2, Table 3.07).
static func dynamic_pressure(p_psi: float) -> float:
	return 2.5 * p_psi * p_psi / (7.0 * P0_PSI + p_psi)


## Normally reflected overpressure p_r = 2 p (7 P0 + 4 p) / (7 P0 + p) (psi; G&D eq. 3.56.1; -> 8 p).
static func reflected_pressure(p_psi: float) -> float:
	return 2.0 * p_psi * (7.0 * P0_PSI + 4.0 * p_psi) / (7.0 * P0_PSI + p_psi)


## Peak wind speed behind the front (m/s), Rankine-Hugoniot.
static func peak_wind(p_psi: float) -> float:
	return 5.0 * p_psi / (7.0 * P0_PSI) * C0 / sqrt(1.0 + 6.0 * p_psi / (7.0 * P0_PSI))


## DNA 1-kt time of arrival t1(r) for scaled distance r (m).
static func _dna_t1(r: float) -> float:
	return r * r * (6.7 + r) / (7.12e6 + 7.32e4 * r + 340.5 * r * r)


## Shock arrival time (s) at slant distance r. Free air W; ideal surface burst 2W (G&D checks:
## 20 kt 3.1 s at 1 mi, 1 Mt 4.5 s at 2 mi).
static func arrival_time(w_kt: float, r: float, surface := false, conventional := false) -> float:
	if r <= 0.0:
		return 0.0
	var we := w_kt * (2.0 if surface else 1.0)
	if conventional:
		we = w_kt * pow(HE_RADIUS_FACTOR, 3.0) * (2.0 if surface else 1.0)
	var s := pow(we, 1.0 / 3.0)
	return s * _dna_t1(r / s)


## Inverse of arrival_time: shock (slant) radius at time t.
static func shock_radius(w_kt: float, t: float, surface := false, conventional := false) -> float:
	if t <= 0.0:
		return 0.0
	var lo := 0.01
	var hi := 2.0e6
	for i in 60:
		var mid := sqrt(lo * hi)
		if arrival_time(w_kt, mid, surface, conventional) < t:
			lo = mid
		else:
			hi = mid
	return sqrt(lo * hi)


## Positive-phase duration (Fletcher 2.68 optimum HOB; surface 0.569 p^-0.381). v1, depends on p only;
## new code: positive_phase_hob() (DNA, ground range and burst height).
static func positive_phase(w_kt: float, p_psi: float, surface := false) -> float:
	if surface:
		return 0.569 * pow(clampf(p_psi, 2.5, 90.0), -0.381) * pow(w_kt, 1.0 / 3.0)
	var ps := [1.0, 2.5, 5.0, 10.0, 20.0, 50.0, 100.0]
	var cs := [0.505, 0.401, 0.331, 0.267, 0.208, 0.139, 0.097]
	return _interp_log(clampf(p_psi, 1.0, 100.0), ps, cs) * pow(w_kt, 1.0 / 3.0)


## Mach stem formation ground range (DNA): x_m = h^2.5/5822 + 2.09 h^0.75 (scaled metres).
static func mach_stem_range(w_kt: float, hob: float) -> float:
	var s := pow(w_kt, 1.0 / 3.0)
	var h := maxf(hob, 0.0) / s
	return (pow(h, 2.5) / 5822.0 + 2.09 * pow(h, 0.75)) * s


static func sound_delay(d: float) -> float:
	return d / C0


static func seismic_delay(d: float) -> float:
	return d / SEISMIC_V


# ---------------------------------------------------------------- v2: height of burst (R3 item 1)

static func _cbrt(w_kt: float) -> float:
	return pow(maxf(w_kt, 1e-12), 1.0 / 3.0)


## Brode (1986) 1-kt height-of-burst fit (psi); x = ground range, y = burst height, both in kilofeet
## per kt^1/3 (glasstone/overpressure.py::_brode, MIT).
static func _brode_psi(x_kft: float, y_kft: float) -> float:
	var x := maxf(x_kft, 1e-3)
	var y := maxf(y_kft, 1e-6)
	var z := y / x
	var r := sqrt(x * x + y * y)
	var z2 := z * z
	var z5 := pow(z, 5.0)
	var z17 := pow(z, 17.0)
	var z18 := z17 * z
	var a := 1.22 - 3.908 * z2 / (1.0 + 810.2 * z5)
	var b := 2.321 + 6.195 * z18 / (1.0 + 1.113 * z18) - 0.03831 * z17 / (1.0 + 0.02415 * z17) + 0.6692 / (1.0 + 4164.0 * pow(z, 8.0))
	var c := 4.153 - 1.149 * z18 / (1.0 + 1.641 * z18) - 1.1 / (1.0 + 2.771 * pow(z, 2.5))
	var d := -4.166 + 25.76 * pow(z, 1.75) / (1.0 + 1.382 * z18) + 8.257 * z / (1.0 + 3.219 * z)
	var e := 1.0 - 0.004642 * z18 / (1.0 + 0.003886 * z18)
	var f := 0.6096 + 2.879 * pow(z, 9.25) / (1.0 + 2.359 * pow(z, 14.5)) - 17.5 * z2 / (1.0 + 71.66 * z2 * z)
	var g := 1.83 + 5.361 * z2 / (1.0 + 0.3139 * pow(z, 6.0))
	var h := 8.808 * pow(z, 1.5) / (1.0 + 154.5 * pow(z, 3.5)) - (0.2905 + 64.67 * z5) / (1.0 + 441.5 * z5) \
		- 1.389 * z / (1.0 + 49.03 * z5) \
		+ 1.094 * r * r / ((781.2 - 123.4 * r + 37.98 * pow(r, 1.5) + r * r) * (1.0 + 2.0 * y))
	var y4 := y * y * y * y
	var j := 0.000629 * y4 / (3.493e-9 + y4) - 2.67 * y * y / (1.0 + 1e7 * pow(y, 4.3))
	var k := 5.18 + 0.2803 * pow(y, 3.5) / (3.788e-6 + y4)
	return 10.47 / pow(r, a) + b / pow(r, c) + d * e / (1.0 + f * pow(r, g)) + h + j / pow(r, k)


## Multiplicative correction of Brode toward G&D 1977 Figs 3.73a-c (refit in physics v2 review cycle 1 on
## the 2992 digitised contour points, tools/physics_fit_hob.py, Python mirror tools/physics_ref.py CORR):
## three smooth factors of Brode's own pressure pb and z = HOB / ground range (no switch steeper than (z0/z)^6):
##   regular side  1 - 0.2583 s / (1 + (pb/5.975)^2.768),  s = 1 / (1 + (0.5734 (pb/4)^0.6789 / z)^6)
##   Mach side near the ground, < 2 psi  1 - 0.2199 (1 - s) e^(-z/0.1) / (1 + (pb/1.681)^6)
##       (contact 1-psi range 3,995 ft vs G&D 3,950 ft; Brode alone 4,330 ft)
##   knee bump of the 5-30 psi contours  1 + 0.2532 exp(-(ln(pb/11.72)/w)^2 - (ln(z/(0.58 (pb/15)^0.3946))/0.3378)^2),
##       w = 0.3232 below 11.72 psi, 0.6 above (Brode is 10-20 % low there for 300-900 ft bursts; the
##       upper width keeps the knee table smooth).
## Residuals per pressure band: docs/v2/PHYSICS_V2.md section 2 (10-20 psi bias -1.2 %).
static func _gd_correction(pb: float, z: float) -> float:
	var p := maxf(pb, 1e-6)
	var zz := maxf(z, 1e-6)
	var s := 1.0 / (1.0 + pow(0.5734 * pow(p / 4.0, 0.6789) / zz, 6.0))
	var lp := log(p / 11.72)
	var lz := log(zz / (0.58 * pow(p / 15.0, 0.3946)))
	var wp := 0.6 if lp > 0.0 else 0.3232
	return (1.0 - 0.2583 * s / (1.0 + pow(p / 5.975, 2.768))) \
		* (1.0 - 0.2199 * (1.0 - s) * exp(-zz / 0.1) / (1.0 + pow(p / 1.681, 6.0))) \
		* (1.0 + 0.2532 * exp(-(lp / wp) * (lp / wp) - (lz / 0.3378) * (lz / 0.3378)))


## DNA regular-reflection factor pr/p at elevation angle elev (rad; pi/2 = normal incidence).
static func _dna_reflect_factor(p_inc: float, elev: float) -> float:
	var rn := 2.0 * (7.0 * P0_PSI + 4.0 * p_inc) / (7.0 * P0_PSI + p_inc)
	var f := p_inc * PSI_PA / 75842.0
	var f6 := pow(f, 6.0)
	var d := f6 * (1.2 + 0.07 * sqrt(f)) / (f6 + 1.0)
	return (rn - 2.0) * pow(sin(elev), d) + 2.0


## DNA Mach-stem formation range in scaled metres for a scaled burst height (m).
static func _xm_scaled(h: float) -> float:
	var hh := maxf(h, 0.0)
	return pow(hh, 2.5) / 5822.0 + 2.09 * pow(hh, 0.75)


## Low-pressure (< 1 psi) tail, 1 kt, scaled metres (DNA airburst peak overpressure, glasstone
## _DNAairburstpeakop): sigma p_reg + (1 - sigma) p_mach with the DNA switching parameter sigma
## (reflection_sigma), p_reg = DNA free-air standard x DNA reflection factor, p_mach = DNA Mach form.
static func _dna_tail_psi(x_m: float, h_m: float) -> float:
	var x := maxf(x_m, 1.0)
	var elev := atan2(h_m, x)
	var p_inc := _dna_free_air_pa(sqrt(x * x + h_m * h_m)) / PSI_PA
	var p_reg := p_inc * _dna_reflect_factor(p_inc, elev)
	var a := minf(3.7 - 0.94 * log(x), 0.7)
	var b := 0.77 * log(x) - 3.8 - 18.0 / x
	var c := maxf(a, b)
	var p_mach := _dna_free_air_pa(x / pow(2.0, 1.0 / 3.0)) / PSI_PA / maxf(1.0 - c * sin(elev), 0.3)
	var sg := reflection_sigma(1.0, h_m, x)
	return sg * p_reg + (1.0 - sg) * p_mach


# < 1 psi tail (review cycle 2): the DNA tail x _TAIL_K, _TAIL_K = 1 / _dna_tail_psi at the contact-burst
# 1-psi range of the corrected Brode fit (tools/physics_ref.py tail_k()), geometric-blended with the corrected
# Brode value pb by smoothstep(log10(pb / _TAIL_PLO)): pb alone at 1 psi, the scaled tail alone below 0.1 psi.
# Replaces the c1 height table k(h) (0.81 at contact, 1.02 at ~1,200 ft, 0.72 at 2,300 ft scaled), which
# never relaxed with range, so the far-field pressure dipped 15-20 % and recovered with burst height.
const _TAIL_K := 0.812589
const _TAIL_PLO := 0.1


## Peak overpressure (psi) on the ground at ground range `ground_m` from ground zero for a burst at
## height `hob_m` (negative = treated as contact). Brode 1986 x G&D-1977 correction (_gd_correction) at
## and above 1 psi. Below 1 psi exp(w ln pb + (1 - w) ln pt), w = smoothstep(0, 1, log10(pb / 0.1)),
## pt = 0.812589 x the DNA tail (_dna_tail_psi): continuous at 1 psi (pb), the scaled DNA tail below
## 0.1 psi; p(h) at fixed range has no interior minimum (1 kt, 3-20 km, HOB 1,000-5,000 ft). Verified against
## G&D Figs 3.73a-c for 1-1000 psi, scaled HOB 0-5,000 ft (0-1,525 m; the digitised contours; median |e|
## 3.0 %, 90th percentile 9.3 %; docs/v2/PHYSICS_V2.md 2). The < 1 psi tail and bursts above 5,000 ft
## scaled are UNVERIFIED (DNA source, no G&D contour).
static func overpressure_hob(w_kt: float, ground_m: float, hob_m: float) -> float:
	var s := _cbrt(w_kt)
	var hob := maxf(hob_m, 0.0)
	var x := maxf(ground_m, 0.0) / s / FT / 1000.0
	var y := hob / s / FT / 1000.0
	var pb := _brode_psi(x, y)
	var p := pb * _gd_correction(pb, y / maxf(x, 1e-6)) if pb > 0.0 else 0.0
	if p >= 1.0:
		return clampf(p, 1e-5, 1e5)
	var pt := _TAIL_K * _dna_tail_psi(maxf(ground_m, 0.0) / s, hob / s)
	if p <= _TAIL_PLO:
		return clampf(pt, 1e-5, 1e5)
	var t := smoothstep(0.0, 1.0, log(p / _TAIL_PLO) / log(1.0 / _TAIL_PLO))
	return clampf(exp(t * log(p) + (1.0 - t) * log(pt)), 1e-5, 1e5)


## Peak overpressure on the ground for any explosion of the game: nuclear -> overpressure_hob (actual
## burst height), conventional HE -> the v1 HE curve (HE_RADIUS_FACTOR; not Kingery-Bulmash, review c4 #3)
## at the slant range. Unchanged for its callers; the KB peak is he_peak_overpressure_kb.
static func overpressure_at(w_kt: float, ground_m: float, hob_m: float, conventional := false) -> float:
	if conventional:
		var h := maxf(hob_m, 0.0)
		return overpressure(w_kt, sqrt(ground_m * ground_m + h * h), true, true)
	return overpressure_hob(w_kt, ground_m, hob_m)


## Ground range (m) at which the peak overpressure p is reached for a burst at hob_m (the outermost
## crossing; 0 if p is not reached even at ground zero). 64 log-spaced samples + 40 bisections.
static func radius_for_pressure_hob(w_kt: float, p_psi: float, hob_m: float) -> float:
	var s := _cbrt(w_kt)
	var r_hi := 1.0e6 * s
	var r_lo := 0.5 * s
	var prev := -1.0
	for i in 64:
		var r := r_hi * pow(r_lo / r_hi, float(i) / 63.0)
		if overpressure_hob(w_kt, r, hob_m) >= p_psi:
			if prev < 0.0:
				return r
			var lo := r
			var hi := prev
			for k in 40:
				var mid := sqrt(lo * hi)
				if overpressure_hob(w_kt, mid, hob_m) >= p_psi:
					lo = mid
				else:
					hi = mid
			return lo
		prev = r
	return 0.0


## Ground range for pressure p for any explosion of the game (nuclear: HOB-aware; HE: the v1 HE curve,
## HE_RADIUS_FACTOR).
static func radius_for_pressure_at(w_kt: float, p_psi: float, hob_m: float, conventional := false) -> float:
	if conventional:
		var r := radius_for_pressure(w_kt, p_psi, true, true)
		var h := maxf(hob_m, 0.0)
		return sqrt(maxf(r * r - h * h, 0.0))
	return radius_for_pressure_hob(w_kt, p_psi, hob_m)


static func _knee_index(p_psi: float) -> float:
	return clampf((log(maxf(p_psi, 1e-9)) / log(10.0) + 1.0) / 5.0 * _KNEE_LAST, 0.0, _KNEE_LAST)


## Optimum-height ground range (m) for pressure p: the largest range over all burst heights of the
## v2 HOB overpressure (the 'knee' of G&D Figs 3.73; R3 1.4). Replaces the v1 single power law.
static func optimum_radius(w_kt: float, p_psi: float) -> float:
	var x := _knee_index(p_psi)
	var i := mini(int(x), _KNEE_LAST - 1)
	var f := x - i
	return exp(lerpf(log(_KNEE_R[i]), log(_KNEE_R[i + 1]), f)) * _cbrt(w_kt)


## G&D Figs 3.73a-c knee points (docs/v2/physics_data/gd77_fig3_73_knee.csv, tools/physics_tables.py): the
## contour pressures (psi) and the knee burst height (ft at 1 kt: middle of the HOB band whose ground range is
## >= 0.99 of the contour maximum); the 8 psi contour is left out (its digitised nose has a gap).
const _GD_KNEE_P := [1.0, 2.0, 4.0, 6.0, 10.0, 15.0, 20.0, 30.0, 50.0, 100.0, 200.0, 500.0, 1000.0]
const _GD_KNEE_H_FT := [1566.0, 1104.0, 1103.0, 947.0, 740.0, 653.0, 607.0, 518.0, 370.0, 213.0, 126.0, 110.0, 92.0]


## Optimum burst height (m) for pressure p (the knee of G&D Figs 3.73). From 1 psi up G&D's own knee points
## (_GD_KNEE_P / _GD_KNEE_H_FT, log-log between the contours: 1,566 ft at 1 psi, 1,104 at 2, 1,103 at 4, 947 at
## 6, 740 at 10, 607 at 20, 370 at 50, 213 at 100, 126 at 200, 110 at 500, 92 ft at 1,000 psi, scaled; review
## cycle 4 #4: interpolated directly, c3 sampled them onto the 25-per-decade _KNEE_H grid first, +1.2 % at
## 2 psi and +1.7 % at 200 psi). Above 1,000 psi x (p/1000)^-1/3 (UNVERIFIED). Below 1 psi the table _KNEE_H:
## the model's knee (the weighted centroid of the burst heights whose ground range is >= 0.98 of the maximum)
## below 0.5 psi, rising to ~4,900 ft at 0.1-0.15 psi, where the range varies < 2 % over 3,500-6,000 ft
## (UNVERIFIED, DNA tail), log-blended over 0.5-1 psi with G&D's 1-2 psi slope continued (the table meets the
## G&D value at 1 psi within 0.02 %). Max step of _KNEE_H 7.1 % per table entry (at ~52 psi); optimum_hob moves
## by <= 2.2 % per 2.7 % in p over 0.3-1,000 psi. optimum_radius is the maximum range itself (the model's),
## not the range at this height; the model's range at G&D's knee HOB is >= 0.987 of that maximum at 1-30 psi
## (the contour tops are flat) and 0.94-0.98 at 50-300 psi (since c2: the model's 50-200 psi range is
## flattest at 0-20 ft HOB there).
static func optimum_hob(w_kt: float, p_psi: float) -> float:
	if p_psi >= 1.0:
		if p_psi >= 1000.0:
			return _GD_KNEE_H_FT[12] * FT * pow(p_psi / 1000.0, -1.0 / 3.0) * _cbrt(w_kt)
		return _loglog(p_psi, _GD_KNEE_P, _GD_KNEE_H_FT, false) * FT * _cbrt(w_kt)
	var x := _knee_index(p_psi)
	var i := mini(int(x), _KNEE_LAST - 1)
	return lerpf(_KNEE_H[i], _KNEE_H[i + 1], x - i) * _cbrt(w_kt)


# ---------------------------------------------------------------- v2: reflection (R3 items 2, 3)

## Two-shock detachment angle alpha_d (deg) of _two_shock_cr for p = 10^(-2 + 0.05 i) psi, i = 0..120
## (0.01-10,000 psi): the largest incidence with a regular-reflection solution, by 60-step bisection in the
## Python mirror of _two_shock_cr (review cycle 3; linear in log p between the entries: < 0.007 deg).
const _ALPHA_D := [87.2371, 87.0739, 86.9012, 86.7183, 86.5247, 86.3199, 86.1031, 85.8737, 85.6310, 85.3742, 85.1026, 84.8154, 84.5117, 84.1907, 83.8514, 83.4930, 83.1144, 82.7146, 82.2927, 81.8475, 81.3781, 80.8833, 80.3622, 79.8135, 79.2364, 78.6297, 77.9926, 77.3242, 76.6236, 75.8902, 75.1235, 74.3229, 73.4884, 72.6199, 71.7177, 70.7823, 69.8146, 68.8156, 67.7870, 66.7306, 65.6487, 64.5440, 63.4194, 62.2785, 61.1250, 59.9630, 58.7970, 57.6314, 56.4712, 55.3211, 54.1863, 53.0715, 51.9817, 50.9214, 49.8951, 48.9069, 47.9606, 47.0594, 46.2063, 45.4036, 44.6532, 43.9563, 43.3137, 42.7255, 42.1914, 41.7106, 41.2816, 40.9026, 40.5715, 40.2856, 40.0422, 39.8381, 39.6702, 39.5351, 39.4294, 39.3500, 39.2935, 39.2568, 39.2371, 39.2315, 39.2377, 39.2532, 39.2760, 39.3044, 39.3369, 39.3720, 39.4087, 39.4461, 39.4833, 39.5199, 39.5554, 39.5894, 39.6217, 39.6522, 39.6807, 39.7073, 39.7319, 39.7546, 39.7754, 39.7945, 39.8120, 39.8278, 39.8422, 39.8553, 39.8671, 39.8778, 39.8875, 39.8961, 39.9039, 39.9110, 39.9173, 39.9229, 39.9280, 39.9325, 39.9366, 39.9402, 39.9435, 39.9464, 39.9490, 39.9513, 39.9534]


## Two-shock detachment angle alpha_c (deg from the surface normal) above which regular reflection is
## impossible (ideal gas): the exact detachment angle of _two_shock_cr, the same function reflected_oblique
## uses (table _ALPHA_D; < 0.01 deg between the entries). 87.2 deg at 0.01 psi, 81.4 at 0.1, 65.65 at 1,
## 49.92 at 5, 44.65 at 10, 41.27 at 20, a minimum of 39.23 at ~60 psi, 39.81 at 1,000 and 39.95 at 10,000 psi.
## Review cycle 3: c1/c2 used the R3 2.1 closed form 39.22 + 37.95 / (1 + (p/2.128)^1.176), which differs from
## the detachment angle by -0.7..+0.7 deg at 1-10,000 psi (+0.52 deg at 5 psi: reflected_oblique still rose
## past it) and by -10 deg at 0.01 psi; regular_reflection_possible switched there.
static func alpha_c(p_psi: float) -> float:
	var x := clampf((log(maxf(p_psi, 1e-9)) / log(10.0) + 2.0) * 20.0, 0.0, 120.0)
	var i := mini(int(x), 119)
	return lerpf(_ALPHA_D[i], _ALPHA_D[i + 1], x - i)


## Incidence angle (deg from the vertical) of the blast wave at ground range `ground_m` for a burst at hob_m.
static func incidence_angle(ground_m: float, hob_m: float) -> float:
	return rad_to_deg(atan2(maxf(ground_m, 0.0), maxf(hob_m, 0.0)))


## Ground reflection regime at ground range `ground_m`: REG_REGULAR inside the DNA Mach-stem formation
## range x_m, REG_MACH beyond it (contact bursts: Mach everywhere). Gameplay uses x_m (R3 2.2); the
## visual-only two-shock criterion is regular_reflection_possible().
static func reflection_regime(w_kt: float, hob_m: float, ground_m: float) -> int:
	if hob_m <= 0.0:
		return REG_MACH
	return REG_MACH if ground_m > mach_stem_range(w_kt, hob_m) else REG_REGULAR


## True while regular reflection is possible for incident overpressure p at incidence alpha (deg): alpha below
## the two-shock detachment angle alpha_c(p), where reflected_oblique switches from the regular-reflection
## value to the Mach-region fall (review cycle 3: the same angle; c2 switched up to 0.7 deg off).
static func regular_reflection_possible(p_psi: float, alpha_deg: float) -> bool:
	return alpha_deg < alpha_c(p_psi)


## DNA regular/Mach switching parameter sigma in [0, 1] (1 = regular reflection near ground zero,
## 0 = Mach region) from the merge angle of the incident wave (glasstone _regular_mach_switching_parameter).
static func reflection_sigma(w_kt: float, hob_m: float, ground_m: float) -> float:
	if hob_m <= 0.0:
		return 0.0
	var s := _cbrt(w_kt)
	var sgr := maxf(ground_m, 0.01) / s
	var shob := hob_m / s
	var pfree := _dna_free_air_pa(sqrt(sgr * sgr + shob * shob))
	var tt := 340.0 / pow(pfree, 0.55)
	var u := 1.0 / (7782.0 * pow(pfree, 0.7) + 0.9)
	var merge := atan(1.0 / (tt + u))
	var ww := 1.0 / (7473.0 * pow(pfree, 0.5) + 6.6)
	var v := 1.0 / (647.0 * pow(pfree, 0.8) + ww)
	var width := atan(1.0 / (tt + v))
	var alpha := atan(shob / sgr)
	var s0 := clampf((alpha - merge) / width, -1.0, 1.0)
	return 0.5 * (sin(0.5 * PI * s0) + 1.0)


## TM 5-1300 (1990) Fig 2-13 "Scaled height of triple point" (DTIC ADA243272 p. 2-55, digitised in
## docs/v2/physics_data/tm5_1300_fig2_13_triple_point.csv): triple-point height H_T / W^1/3 (ft/lb^1/3) of a
## spherical TNT charge at scaled height Hc / W^1/3 (rows _TP_HC) against the scaled horizontal distance of
## the triple point itself, 0, 0.5 .. 18 ft/lb^1/3 (columns): a triple-point PATH (review cycle 4 #1). Each row
## is the digitised curve (3-point smoothed), a linear ramp from its start (the first 1.5 ft/lb^1/3 above 0.25
## extrapolated to 0; re-mapped to start at the DNA x_m by _tp_row_st) and, past the chart's last point, the
## last slope limited to 1 (UNVERIFIED extension; the chart stops at H_T = 10 or x = 18).
const _TP_HC := [1.0, 1.5, 2.0, 2.5, 3.0, 3.5, 4.0, 5.0, 6.0, 7.0]
const _TP_HT := [
	0.000, 0.000, 0.000, 0.000, 0.172, 0.582, 0.919, 1.291, 1.721, 2.218, 2.780, 3.411, 4.159, 4.951, 5.840, 6.790, 7.885, 9.064, 9.942, 10.442, 10.942, 11.442, 11.942, 12.442, 12.942, 13.442, 13.942, 14.442, 14.942, 15.442, 15.942, 16.442, 16.942, 17.442, 17.942, 18.442, 18.942,  # Hc 1
	0.000, 0.000, 0.000, 0.000, 0.000, 0.249, 0.459, 0.666, 0.904, 1.206, 1.547, 1.945, 2.369, 2.852, 3.434, 4.087, 4.765, 5.502, 6.299, 7.129, 7.998, 8.752, 9.252, 9.752, 10.252, 10.752, 11.252, 11.752, 12.252, 12.752, 13.252, 13.752, 14.252, 14.752, 15.252, 15.752, 16.252,  # Hc 1.5
	0.000, 0.000, 0.000, 0.000, 0.000, 0.042, 0.235, 0.371, 0.494, 0.656, 0.835, 1.043, 1.286, 1.565, 1.875, 2.202, 2.547, 2.917, 3.299, 3.736, 4.163, 4.657, 5.178, 5.747, 6.297, 6.898, 7.530, 8.225, 8.825, 9.325, 9.825, 10.325, 10.825, 11.325, 11.825, 12.325, 12.825,  # Hc 2
	0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.011, 0.172, 0.299, 0.429, 0.589, 0.763, 0.947, 1.171, 1.400, 1.652, 1.902, 2.195, 2.460, 2.774, 3.113, 3.469, 3.864, 4.313, 4.819, 5.410, 6.037, 6.640, 7.165, 7.665, 8.165, 8.665, 9.165, 9.665, 10.165, 10.665,  # Hc 2.5
	0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.053, 0.187, 0.328, 0.419, 0.581, 0.736, 0.902, 1.076, 1.276, 1.477, 1.685, 1.897, 2.144, 2.425, 2.705, 2.990, 3.263, 3.571, 3.866, 4.177, 4.508, 4.820, 5.195, 5.551, 5.939, 6.353, 6.813, 7.274,  # Hc 3
	0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.089, 0.201, 0.312, 0.424, 0.542, 0.634, 0.752, 0.873, 1.000, 1.149, 1.315, 1.500, 1.689, 1.872, 2.079, 2.285, 2.494, 2.716, 2.963, 3.207, 3.457, 3.738, 4.024, 4.350, 4.717, 5.130, 5.539,  # Hc 3.5
	0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.014, 0.086, 0.158, 0.230, 0.318, 0.385, 0.458, 0.562, 0.661, 0.782, 0.894, 1.009, 1.147, 1.283, 1.440, 1.614, 1.774, 1.948, 2.130, 2.305, 2.471, 2.635, 2.805, 2.970, 3.114, 3.279, 3.409,  # Hc 4
	0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.023, 0.078, 0.134, 0.190, 0.246, 0.305, 0.363, 0.410, 0.487, 0.565, 0.638, 0.739, 0.821, 0.936, 1.025, 1.152, 1.271, 1.386, 1.519, 1.666, 1.798, 1.945, 2.058, 2.188,  # Hc 5
	0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.041, 0.090, 0.139, 0.188, 0.237, 0.286, 0.340, 0.388, 0.435, 0.503, 0.563, 0.614, 0.686, 0.765, 0.827, 0.910, 0.993, 1.081, 1.189,  # Hc 6
	0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.000, 0.014, 0.048, 0.081, 0.114, 0.148, 0.181, 0.215, 0.248, 0.286, 0.322, 0.354, 0.381, 0.417, 0.463, 0.532, 0.591, 0.639,  # Hc 7
]
const _TP_DX := 0.5
## Metres per ft/lb^1/3 at 1 kt with 1 kt = 2.0e6 lb TNT (0.3048 * 2e6^(1/3)). Convention of this file for
## every TM 5-1300 chart (Fig 2-13 here, Figs 2-15 / 2-16 in the HE phases): 1 kt = 2.0e6 lb (short-ton
## kiloton; 1 t = 2,000 lb). The metric kiloton (1e6 kg = 2.2046e6 lb) would give 39.67 m, 3.3 % longer
## lengths and times (W^1/3 scaling) - inside the HE-to-nuclear uncertainty of these charts (a blast factor
## of 0.5-2 shifts every scaled length by 0.79-1.26).
const TP_FT_LB13_M := 38.402


## x (ft/lb^1/3) of the last leading zero entry of each _TP_HT row (_TP_X0) and of its last leading entry
## below 0.25 ft/lb^1/3 (_TP_X1): the part of the digitised curve that lies on the axis and cannot be read.
const _TP_X0 := [1.5, 2.0, 2.0, 3.0, 4.0, 4.5, 4.5, 6.0, 8.5, 9.5]
const _TP_X1 := [2.0, 2.5, 3.0, 4.0, 5.0, 5.5, 6.5, 8.5, 11.0, 13.5]


## H_T / W^1/3 (ft/lb^1/3) of the TM 5-1300 row r at scaled distance x: linear in x, the last segment's
## slope past 18 ft/lb^1/3.
static func _tp_row(r: int, x: float) -> float:
	var n: int = _TP_HT.size() / _TP_HC.size()
	var row := r * n
	if x <= 0.0:
		return 0.0
	var f := x / _TP_DX
	var i := mini(int(f), n - 2)
	return maxf(lerpf(_TP_HT[row + i], _TP_HT[row + i + 1], f - i), 0.0)


## Row r with its unreadable foot re-mapped so that the triple point starts exactly at xm (ft/lb^1/3, the DNA
## Mach-stem formation range of the burst; review cycle 4 #5): 0 up to xm, then the row's own ramp
## _TP_X0.._TP_X1 stretched linearly onto xm.._TP_X1, the digitised curve unchanged from _TP_X1 on (so every
## chart point with H_T >= 0.25 keeps its value).
static func _tp_row_st(r: int, x: float, xm: float) -> float:
	var x1: float = _TP_X1[r]
	if x >= x1:
		return _tp_row(r, x)
	if x <= xm:
		return 0.0
	var x0: float = _TP_X0[r]
	return _tp_row(r, x0 + (x - xm) * (x1 - x0) / (x1 - xm))


## Triple-point path in scaled units: H_T / W^1/3 (ft/lb^1/3) when the triple point is at the scaled horizontal
## distance x (ft/lb^1/3) of a burst at scaled height hc > 0 (ft/lb^1/3). Hc 1-7: bilinear between the chart
## rows; above 7: the Hc-7 row stretched by Hc/7 in height and x_m(Hc)/x_m(7) in range; below 1: the Hc-1 row
## times Hc in height and x_m(Hc)/x_m(1) in range (both UNVERIFIED extensions).
static func _tp_path_scaled(hc: float, x: float) -> float:
	return _tp_path_eval(_tp_path_setup(hc), x)


## The per-burst part of _tp_path_scaled: [g, range stretch, row j, weight u, xm] (mach_stem evaluates the
## path ~36 times per call with one setup).
static func _tp_path_setup(hc: float) -> PackedFloat64Array:
	var g := 1.0
	var sx := 1.0
	if hc > 7.0:
		g = hc / 7.0
		sx = _xm_scaled(hc * TP_FT_LB13_M) / _xm_scaled(7.0 * TP_FT_LB13_M)
		hc = 7.0
	elif hc < 1.0:
		g = hc
		sx = _xm_scaled(hc * TP_FT_LB13_M) / _xm_scaled(TP_FT_LB13_M)
		hc = 1.0
	var j := 0
	while j < _TP_HC.size() - 2 and hc > _TP_HC[j + 1]:
		j += 1
	var u := clampf((hc - _TP_HC[j]) / (_TP_HC[j + 1] - _TP_HC[j]), 0.0, 1.0)
	return PackedFloat64Array([g, sx, float(j), u, _xm_scaled(hc * TP_FT_LB13_M) / TP_FT_LB13_M])


static func _tp_path_eval(su: PackedFloat64Array, x: float) -> float:
	var xs := x / su[1]
	var j := int(su[2])
	return lerpf(_tp_row_st(j, xs, su[4]), _tp_row_st(j + 1, xs, su[4]), su[3]) * su[0]


## Height (m) of the Mach stem over ground range ground_m: the height of the triple point when it passes over
## ground_m (TM 5-1300 Fig 2-13 is a triple-point PATH: H_T against the triple point's own horizontal distance;
## TM 5-1300 s2-13.3 reads it at the structure's range R_G: a target at R_G lower than H_T(R_G) is loaded by the
## plane Mach wave). Fig 2-13 (HE chart, see _TP_HT) with the nuclear yield taken as the same TNT mass
## (1 kt = 2e6 lb, TP_FT_LB13_M; an HE-to-nuclear blast factor k shifts every scaled length by k^1/3: 0.79-1.26
## for k = 0.5-2), Hc = HOB / W^1/3 in ft/lb^1/3:
##   1-7: the chart, bilinear in (Hc, x) between its curves (every digitised point with H_T >= 0.25 within
##     0.1 ft/lb^1/3 + 3 %); no cap (review cycle 4 #1: c3 capped H_T at HOB + R_free(t_a), which only binds when
##     H_T is wrongly read as the height when the FOOT is at ground_m; every chart point is reached by the
##     incident sphere while it is still inside the foot, so the path needs no cap);
##   above 7: the Hc = 7 curve stretched by Hc/7 in height and x_m(Hc)/x_m(7) in range (UNVERIFIED; no game
##     bomb is above Hc 6.2);
##   below 1: the Hc = 1 curve times Hc in height and x_m(Hc)/x_m(1) in range, blended with weight
##     wc = 1 - smoothstep(0.25, 1, Hc) into the contact limit: the triple-point height of the contact
##     construction of mach_stem() when the foot passes ground_m (the top of the blast front, blast_front();
##     UNVERIFIED shape, the limit is the contact burst's single hemispherical wave, G&D 1977 ch. 3).
## The stem starts at x_m = mach_stem_range (the DNA formation range, which matches the G&D Figs 3.73b,c Mach
## boundary) for every Hc: the first 0.25 ft/lb^1/3 of each chart curve lies on the axis and cannot be read, so
## the row's foot is stretched to start at x_m (_tp_row_st; review cycle 4 #5, c3 known issue 9: the chart's
## own extrapolated start was +7 % .. +70 % beyond x_m). Contact bursts (HOB <= 0): ground_m (the whole
## hemispherical front is the stem; review cycle 4 #2, c3 returned 0). Visual and loading use (fx Mach stem,
## mach_stem()). Cost ~2 us for Hc >= 1 (closed form), ~30 us below Hc 1 (one arrival + front).
static func triple_point_height(w_kt: float, hob_m: float, ground_m: float) -> float:
	var x := maxf(ground_m, 0.0)
	if hob_m <= 0.0:
		return x
	var k := _cbrt(w_kt) * TP_FT_LB13_M
	var hc := hob_m / k
	var h := _tp_path_scaled(hc, x / k) * k
	var wc := 1.0 - smoothstep(0.25, 1.0, hc)
	if wc <= 0.0 or x <= mach_stem_range(w_kt, hob_m):
		return h
	var t := arrival_time_hob(w_kt, x, hob_m)
	var fs := _front_state(w_kt, hob_m, t, x)
	var hcon: float
	if x <= fs[4]:
		hcon = maxf(hob_m - sqrt(maxf(fs[4] * fs[4] - x * x, 0.0)), 0.0)
	else:
		hcon = fs[0] + fs[1] * cos(0.5 * PI * (1.0 - fs[3]))
	return lerpf(h, hcon, wc)


## Height (m) of the Mach stem at ground range r (= triple_point_height; for the explosion visuals).
static func mach_stem_height(w_kt: float, hob_m: float, r: float) -> float:
	return triple_point_height(w_kt, hob_m, r)


## Free-air (incident) shock radius (m) at time t after the burst: the DNA 1-kt time of arrival _dna_t1
## inverted (the slant radius that arrival_time_hob uses in the regular-reflection region; review cycle 3).
## 0 for t <= 0. 48 bisection steps in log r (~10 us).
static func incident_shock_radius(w_kt: float, t: float) -> float:
	if t <= 0.0:
		return 0.0
	var s := _cbrt(w_kt)
	var ts := t / s
	var lo := 1e-4
	var hi := 340.5 * ts + 1000.0
	for i in 48:
		var mid := sqrt(lo * hi)
		if _dna_t1(mid) < ts:
			lo = mid
		else:
			hi = mid
	return sqrt(lo * hi) * s


## [centre height z_c, radius R, wc, rho, R_free] of the blast front when the foot is at xf (m) at time t, for
## hob_m > 0. wc = 1 - smoothstep(0.25, 1, Hc) is the contact weight (0 for Hc >= 1); rho = smoothstep(1,
## 1 + d, xf / R_free) is 0 while the foot is inside the incident sphere's equator (no ground wave ahead of it
## yet) and 1 once it runs ahead by d = max(0.015, 0.1 smoothstep(0.05, 0.25, Hc)) (the band narrows toward
## contact so that the front's top stays >= 0.985 x_foot at Hc <= 0.05); b = wc rho blends the incident
## sphere (centre HOB, radius R_free) into the contact hemisphere (centre ground zero, radius x_foot):
## z_c = (1 - b) HOB, R = (1 - b) R_free + b x_foot (review cycle 4 #2).
static func _front_state(w_kt: float, hob_m: float, t: float, xf: float) -> PackedFloat64Array:
	var k := _cbrt(w_kt) * TP_FT_LB13_M
	var hc := hob_m / k
	var wc := 1.0 - smoothstep(0.25, 1.0, hc)
	var rf := incident_shock_radius(w_kt, t)
	var rho := 0.0
	if wc > 0.0 and rf > 0.0:
		rho = smoothstep(1.0, 1.0 + maxf(0.015, 0.1 * smoothstep(0.05, 0.25, hc)), xf / rf)
	var b := wc * rho
	return PackedFloat64Array([(1.0 - b) * hob_m, (1.0 - b) * rf + b * xf, wc, rho, rf])


## Blast front at time t after the burst, for the visuals: Vector3(x_foot, z_c, R) in metres: the foot range
## on the ground (ground_shock_radius_hob) and the circle (centre (0, z_c) above ground zero, radius R) that
## the triple point lies on (mach_stem). Hc >= 1: the incident sphere (z_c = HOB, R = R_free =
## incident_shock_radius). Below Hc 1 it blends toward the contact hemisphere (z_c = 0, R = x_foot) with
## weight wc rho (_front_state; review cycle 4 #2), and HOB <= 0 gives (x_foot, 0, x_foot). Before the shock
## touches the ground: (0, HOB, R_free); t <= 0: Vector3.ZERO. Cost ~90 us (ground_shock_radius_hob).
static func blast_front(w_kt: float, hob_m: float, t: float) -> Vector3:
	if t <= 0.0:
		return Vector3.ZERO
	var xf := ground_shock_radius_hob(w_kt, maxf(hob_m, 0.0), t)
	if hob_m <= 0.0:
		return Vector3(xf, 0.0, xf)
	var fs := _front_state(w_kt, hob_m, t, xf)
	return Vector3(xf, fs[0], fs[1])


## Mach stem at time t after the burst: Vector3(x_foot, x_T, H_T) in metres. x_foot = ground range of the
## shock on the ground (ground_shock_radius_hob). The triple point (x_T, H_T) is where the Fig 2-13 path
## (x, triple_point_height path(x)) crosses the blast front (blast_front(): for Hc >= 1 the incident sphere,
## centre (0, HOB), radius R_free = incident_shock_radius(t)): 36-step bisection in x on [0, R]
## (review cycle 4 #1: c3 put H_T = path(x_foot), the path read at the FOOT range, 1.02-1.44 x the path
## height at the triple point's own range). Before the stem forms the path is 0 up to x_m, so the point is
## the sphere's ground point (sqrt(R_free^2 - HOB^2), 0) = (x_foot, 0) (regular reflection; review c4 #5).
## Below Hc 1 the point is rotated on the blended front toward the contact construction with weight wc:
## while the foot is inside the incident sphere (x_foot <= R_free) the vertical stem's top, where the sphere
## crosses x_foot below the burst (not below the ground); once the foot runs ahead, from the equator to the
## top of the front as rho goes 0 -> 1. HOB <= 0 (contact, review c4 #2; Hc -> 0 limit): (x_foot, 0, x_foot),
## the whole hemisphere is the stem. Before touchdown: Vector3.ZERO. Checked (selftest, _c4_mach_stem): every
## Fig 2-13 point with H_T >= 0.25 (Hc 1-7) is reproduced as the triple point at the time the sphere reaches it
## within 0.1 ft/lb^1/3 + 3 %; |TP - centre| / R = 1 and x_T <= x_foot for every nuclear burst; the triple point
## moves by <= 1 % R_free per 0.1 % of t from the foot at 0.5 x_m on (Hc >= 1); continuous in HOB at 0.
## Cost ~120-190 us (ground_shock_radius_hob + incident_shock_radius + 36 path evaluations; bench_headless.log).
static func mach_stem(w_kt: float, hob_m: float, t: float) -> Vector3:
	var xf := ground_shock_radius_hob(w_kt, maxf(hob_m, 0.0), t)
	if xf <= 0.0:
		return Vector3.ZERO
	if hob_m <= 0.0:
		return Vector3(xf, 0.0, xf)
	var fs := _front_state(w_kt, hob_m, t, xf)
	if xf <= mach_stem_range(w_kt, hob_m):
		# regular reflection (no stem yet): the incident sphere's ground point (= x_foot up to round-off)
		return Vector3(xf, sqrt(maxf(fs[4] * fs[4] - hob_m * hob_m, 0.0)), 0.0)
	var c := fs[0]
	var r := fs[1]
	var k := _cbrt(w_kt) * TP_FT_LB13_M
	var su := _tp_path_setup(hob_m / k)
	var lo := 0.0
	var hi := r
	for i in 36:
		var mid := 0.5 * (lo + hi)
		var dz := _tp_path_eval(su, mid / k) * k - c
		if mid * mid + dz * dz < r * r:
			lo = mid
		else:
			hi = mid
	var xt := 0.5 * (lo + hi)
	var ht := _tp_path_eval(su, xt / k) * k
	var wc := fs[2]
	if wc > 0.0:
		var thp := atan2(xt, ht - c)
		var rf := fs[4]
		var thc: float
		if xf <= rf:
			var thg := atan2(sqrt(maxf(rf * rf - hob_m * hob_m, 0.0)), -hob_m)
			thc = minf(PI - asin(clampf(xf / rf, 0.0, 1.0)), thg)
		else:
			thc = 0.5 * PI * (1.0 - fs[3])
		var th := lerpf(thp, thc, wc)
		xt = r * sin(th)
		ht = maxf(c + r * cos(th), 0.0)
	return Vector3(xf, xt, ht)


## Triple point at time t after the burst: Vector2(ground range (m), height (m)) of the point where the
## Mach stem meets the blast front, ON that front (mach_stem().y, .z); while the reflection is regular
## (no stem): the front's ground point (x_foot, 0). HOB <= 0: (0, x_foot), the top of the hemisphere.
## Before touchdown: Vector2.ZERO.
static func triple_point(w_kt: float, hob_m: float, t: float) -> Vector2:
	var m := mach_stem(w_kt, hob_m, t)
	return Vector2(m.y, m.z)


## Oblique regular reflection: reflected overpressure (psi) of an incident shock p at incidence alpha
## (deg from the normal), two-shock theory for the ideal gas (gamma 1.4) that reflected_pressure() uses
## (so alpha = 0 is exactly the normal reflection). Flat to within 2-5 % up to ~alpha_c - 5 deg, then the
## rise to the detachment value (Cr 2.95 at 1 psi, 2.94 at 2 psi, 3.14 at 10 psi, 3.45 at 20 psi, 4.19 at 50 psi;
## 1 deg before it 2.51, 2.54, 2.77, 3.07, 3.77). Checked
## against TM 5-1300 (1990) Fig 2-193 (DTIC ADA243272/ADA446084 p. 2-235; 5, 10 and 20 psi digitised over
## 10 deg .. alpha_c - 1 deg in docs/v2/physics_data/tm5_1300_fig2_193_reflection.csv: within 5 %) and
## G&D Fig 3.78b (50 psi, 35 deg: 180 psi). Past detachment (alpha >= the two-shock detachment angle alpha_d =
## alpha_c(), review cycle 3; c2's closed-form alpha_c was up to 0.7 deg off it), in the Mach region, it falls
## from the detachment value Cr_d to the side-on
## value 1 at grazing incidence: Cr = 1 + (Cr_d - 1)(1 - u)^1.5, u = (alpha - alpha_d)/(90 - alpha_d). Checked
## against the falling 20 psi branch of Fig 2-193 (rough trace of the dithered scan, 44-62 deg, within 8 %;
## docs/v2/physics_data/tm5_1300_fig2_193_mach_branch.csv) and the bundle of all curves at Cr 1.0-1.4 at
## 80-88 deg. The Mach-region hump of Fig 2-193 (above Cr_d at low pressure) and the other branches could not
## be read (1-bit, ~13 px per degree, 10 curves within 1 Cr): UNVERIFIED.
## Replaces the v1/c1 DNA form (p (rn - 2) cos(alpha)^d + 2 p), which fell 11 % below Fig 2-193 at 20 psi
## and 40 deg. Not for per-frame use near alpha_c (bisection, ~1,000 trig calls).
static func reflected_oblique(p_psi: float, alpha_deg: float) -> float:
	var p := maxf(p_psi, 1e-6)
	var a := clampf(alpha_deg, 0.0, 90.0)
	var c := _two_shock_cr(p, a)
	if c < 0.0:
		var lo := maxf(alpha_c(p) - 2.0, 0.0)
		while lo > 0.0 and _two_shock_cr(p, lo) < 0.0:
			lo = maxf(lo - 2.0, 0.0)
		var hi := a
		for i in 24:
			var mid := 0.5 * (lo + hi)
			if _two_shock_cr(p, mid) < 0.0:
				hi = mid
			else:
				lo = mid
		c = _two_shock_cr(p, lo)
		# Mach region: from the detachment value down to the side-on pressure at grazing incidence
		var u := clampf((a - lo) / maxf(90.0 - lo, 1e-6), 0.0, 1.0)
		c = 1.0 + (c - 1.0) * pow(1.0 - u, 1.5)
	return p * c


## Two-shock regular reflection (ideal gas, GAMMA): reflected / incident overpressure for an incident shock
## p at incidence alpha (deg from the normal), or -1 when no regular reflection exists (detached). In the
## frame of the reflection point the flow (Mach M1 = Ms / sin(alpha)) crosses the incident shock at angle
## alpha, turns by theta1, and the reflected shock (weak solution) turns it back parallel to the surface.
static func _two_shock_cr(p_psi: float, alpha_deg: float) -> float:
	var p := maxf(p_psi, 1e-6)
	if alpha_deg <= 1e-3:
		return reflected_pressure(p) / p
	var g := GAMMA
	var r := 1.0 + p / P0_PSI
	var ms2 := (g + 1.0) / (2.0 * g) * (r - 1.0) + 1.0
	var b1 := deg_to_rad(clampf(alpha_deg, 1e-3, 89.99))
	var m1sq := ms2 / pow(sin(b1), 2.0)
	var th1 := _deflection(m1sq, b1)
	var mn2sq := (1.0 + 0.5 * (g - 1.0) * ms2) / (g * ms2 - 0.5 * (g - 1.0))
	var m2sq := mn2sq / pow(sin(b1 - th1), 2.0)
	if m2sq <= 1.0:
		return -1.0
	var a4 := (g + 1.0) / 4.0 * m2sq - 1.0
	var s2 := (a4 + sqrt((g + 1.0) * ((g + 1.0) / 16.0 * m2sq * m2sq + 0.5 * (g - 1.0) * m2sq + 1.0))) / (g * m2sq)
	var bmax := asin(sqrt(clampf(s2, 0.0, 1.0)))
	if _deflection(m2sq, bmax) < th1:
		return -1.0
	var lo := asin(1.0 / sqrt(m2sq))
	var hi := bmax
	for i in 40:
		var mid := 0.5 * (lo + hi)
		if _deflection(m2sq, mid) < th1:
			lo = mid
		else:
			hi = mid
	var p32 := 1.0 + 2.0 * g / (g + 1.0) * (m2sq * pow(sin(0.5 * (lo + hi)), 2.0) - 1.0)
	return (r * p32 - 1.0) / (r - 1.0)


## Oblique-shock flow deflection (rad) for upstream Mach^2 msq and shock angle beta (rad).
static func _deflection(msq: float, beta: float) -> float:
	var s := sin(beta)
	return atan(2.0 / tan(beta) * (msq * s * s - 1.0) / (msq * (GAMMA + cos(2.0 * beta)) + 2.0))


## Face-on reflected overpressure (psi) on a vertical wall at ground range ground_m that faces ground
## zero: normal reflection of the ground overpressure (G&D 3.78: use the Mach-stem value times the
## normal reflection factor). In a precursor region (strength s > 0.5) the factor is capped at 2
## (G&D s3.84).
static func reflected_pressure_wall(w_kt: float, ground_m: float, hob_m: float, precursor_s := 0.0) -> float:
	var p := overpressure_hob(w_kt, ground_m, hob_m) * (1.0 - 0.25 * clampf(precursor_s, 0.0, 1.0))
	var pr := reflected_pressure(p)
	if precursor_s > 0.5:
		pr = minf(pr, 2.0 * p)
	return pr


# ---------------------------------------------------------------- v2: precursor (R3 item 4)

## G&D Table 3.83: true for thermally non-ideal (heat-absorbing) surfaces where a precursor may form.
static func ground_thermally_nonideal(surface_kind: String) -> bool:
	return surface_kind in ["desert", "desert_sand", "sand", "coral", "asphalt", "thick_low_vegetation",
		"dark_smoke", "agricultural", "dry_soil", "dry_soil_sparse_vegetation"]


## Precursor predicate (G&D s3.79-3.85): true exactly when precursor_strength() > 0, i.e. non-ideal
## surface, scaled HOB above the contact limit (5 ft/kt^1/3) and below 800 ft/kt^1/3, and peak
## overpressure above 6 psi (G&D s3.83).
static func precursor_active(w_kt: float, hob_m: float, p_psi: float, nonideal_surface: bool) -> bool:
	return precursor_strength(w_kt, hob_m, p_psi, nonideal_surface) > 0.0


## Precursor strength s in [0, 1] for a peak overpressure p (no ground-range ramp; see
## precursor_strength_at): smoothstep(6, 10 psi) x (1 - smoothstep(600, 800 ft/kt^1/3)) x
## smoothstep(5, 75 ft/kt^1/3). G&D s3.83 gives the limits (no precursor above 800 ft scaled or below
## ~6 psi; 'thermal effects ... small for contact surface bursts'); the ramp widths are UNVERIFIED (the
## 5-75 ft ramp gives Trinity, 37 ft scaled, s = 0.44 and Davy Crockett, 12 ft, s = 0.03).
static func precursor_strength(w_kt: float, hob_m: float, p_psi: float, nonideal_surface: bool) -> float:
	if not nonideal_surface:
		return 0.0
	var hs_ft := hob_m / FT / _cbrt(w_kt)
	return smoothstep(6.0, 10.0, p_psi) * (1.0 - smoothstep(600.0, 800.0, hs_ft)) * smoothstep(5.0, 75.0, hs_ft)


## Ground-range ramp of the precursor: it forms where the reflected wave runs over the heated surface
## layer and grows with range, smoothstep(0, 1, x / max(HOB, 100 ft W^1/3)) (G&D s3.80-3.81, Fig 3.81
## schematic; shape UNVERIFIED). Zero at ground zero.
static func _precursor_range_ramp(w_kt: float, hob_m: float, ground_m: float) -> float:
	var l := maxf(maxf(hob_m, 0.0), 100.0 * FT * _cbrt(w_kt))
	return smoothstep(0.0, 1.0, maxf(ground_m, 0.0) / l)


static func _precursor_s(w_kt: float, hob_m: float, ground_m: float, p_psi: float) -> float:
	return precursor_strength(w_kt, hob_m, p_psi, true) * _precursor_range_ramp(w_kt, hob_m, ground_m)


## Precursor strength at ground range ground_m: precursor_strength of the local peak overpressure times
## the ground-range ramp (0 at ground zero, full beyond ~1 HOB). This is the value overpressure_time,
## dynamic_pressure_time, wind_at and precursor_state use.
static func precursor_strength_at(w_kt: float, hob_m: float, ground_m: float, nonideal_surface: bool) -> float:
	if not nonideal_surface:
		return 0.0
	return _precursor_s(w_kt, hob_m, ground_m, overpressure_hob(w_kt, ground_m, hob_m))


## Precursor geometry at time t: {strength, main_r (ground range of the main shock, m), front_r (ground
## range of the precursor front, m), lead (m), height (dust curtain height, m)}. strength =
## precursor_strength_at(main_r) (grows from 0 at touchdown); lead = 0.1 main_r s; height = (30 m +
## 0.1 main_r) s (G&D s3.81: dust 'may billow to heights of more than 100 feet'); magnitudes UNVERIFIED (R3 4).
static func precursor_state(w_kt: float, hob_m: float, t: float, nonideal_surface: bool) -> Dictionary:
	var out := {"strength": 0.0, "main_r": 0.0, "front_r": 0.0, "lead": 0.0, "height": 0.0}
	var x := ground_shock_radius_hob(w_kt, hob_m, t)
	out["main_r"] = x
	out["front_r"] = x
	if not nonideal_surface or x <= 0.0:
		return out
	var s := precursor_strength_at(w_kt, hob_m, x, true)
	out["strength"] = s
	out["lead"] = 0.1 * x * s
	out["front_r"] = x + 0.1 * x * s
	out["height"] = (30.0 + 0.1 * x) * s
	return out


# ---------------------------------------------------------------- v2: phases, waveform, wind (R3 item 5)

static func _dna_slant_factor(sgr: float, shob: float) -> float:
	var xm := _xm_scaled(shob)
	return 1.0 if sgr <= xm else 1.26 - 0.26 * xm / sgr


## Shock arrival time (s) on the ground at ground range ground_m for a burst at hob_m (DNA, with the
## Mach-region slant-range factor; G&D Fig 3.77b example within 1.4 %).
static func arrival_time_hob(w_kt: float, ground_m: float, hob_m: float) -> float:
	var s := _cbrt(w_kt)
	var sgr := maxf(ground_m, 0.0) / s
	var shob := maxf(hob_m, 0.0) / s
	var v := _dna_slant_factor(sgr, shob)
	return _dna_t1(sqrt(sgr * sgr + shob * shob) / v) * v * s


## Ground range (m) of the shock front on the ground at time t (0 before it touches down).
static func ground_shock_radius_hob(w_kt: float, hob_m: float, t: float) -> float:
	if t <= arrival_time_hob(w_kt, 0.0, hob_m):
		return 0.0
	var lo := 0.0
	var hi := 2.0e6
	for i in 60:
		var mid := 0.5 * (lo + hi)
		if arrival_time_hob(w_kt, mid, hob_m) < t:
			lo = mid
		else:
			hi = mid
	return 0.5 * (lo + hi)


static func _dna_ta_scaled(sgr: float, shob: float) -> float:
	var v := _dna_slant_factor(sgr, shob)
	return maxf(_dna_t1(sqrt(sgr * sgr + shob * shob) / v) * v, 1e-7)


# G&D Fig 3.76 contour labels t+ (t+q) for 1 kt: t+q is constant along each t+ contour, so t+q is a
# function of t+. Last entry: the far-field end of positive_phase_hob (0.4705 s) with t+q = 1.2 t+ (UNVERIFIED).
const _TPQ_T := [0.10, 0.15, 0.20, 0.25, 0.30, 0.35, 0.40, 0.4705]
const _TPQ_Q := [0.25, 0.33, 0.34, 0.35, 0.39, 0.43, 0.49, 0.5646]


## Positive-phase duration (s) of the overpressure on the ground. DNA surface-burst curve of the scaled
## arrival time ta (glasstone _scaledopposphasedur, ta with the Mach slant factor; held at its peak,
## 0.4705 s W^1/3, beyond ta = 9.5 s W^1/3 where the DNA curve would fall again - UNVERIFIED) times a
## burst-height factor fitted to G&D Fig 3.76 (all seven t+ contours, 2456 digitised points, 1 kt,
## ground range and HOB 0-3,000 ft scaled; median |e| 4.7 %, 90th percentile 8.9 %, max 16.9 %; tools/physics_fit_phase.py):
##   exp(-S (0.1318 + 0.7782 / (1 + (ta/0.2761)^6)) - 0.1989 / (1 + (ta/0.1061)^6)),
##   S = y^2.8613 / (y^2.8613 + 0.3686^2.8613), y = scaled HOB in kft.
## (Review cycle 0 used the DNA HOB modifier x 1.16 exp(-|h_ft - 156|/1062): median 17 %, max 68 % vs Fig 3.76.)
static func positive_phase_hob(w_kt: float, ground_m: float, hob_m: float) -> float:
	var s := _cbrt(w_kt)
	var sgr := maxf(ground_m, 0.0) / s
	var shob := maxf(hob_m, 0.0) / s
	var ta := _dna_ta_scaled(sgr, shob)
	var t0 := log(1000.0 * minf(ta, 9.5)) / 3.77
	var dp_surf := (155.0 * exp(-20.8 * ta) + exp(-t0 * t0 + 4.86 * t0 + 0.25)) / 1000.0
	var yn := pow(shob / FT / 1000.0, 2.8613)
	var sh := yn / (yn + pow(0.3686, 2.8613))
	var f := exp(-sh * (0.1318 + 0.7782 / (1.0 + pow(ta / 0.2761, 6.0))) - 0.1989 / (1.0 + pow(ta / 0.1061, 6.0)))
	return dp_surf * f * s


## Scaled (1 kt) t+q for a scaled t+ (G&D Fig 3.76 labels, linear between them; below 0.10 s
## t+q = 2.5 t+, beyond the far-field end t+q = 1.2 t+). The label map alone; _tplusq() adds the
## low-pressure fall of the ratio.
static func _tplusq_scaled(tp: float) -> float:
	var n := _TPQ_T.size()
	if tp <= _TPQ_T[0]:
		return _TPQ_Q[0] / _TPQ_T[0] * tp
	if tp >= _TPQ_T[n - 1]:
		return _TPQ_Q[n - 1] / _TPQ_T[n - 1] * tp
	var i := 0
	while tp > _TPQ_T[i + 1]:
		i += 1
	return lerpf(_TPQ_Q[i], _TPQ_Q[i + 1], (tp - _TPQ_T[i]) / (_TPQ_T[i + 1] - _TPQ_T[i]))


## Scaled t+q (1 kt) for a scaled t+ and the peak overpressure p: the Fig 3.76 label ratio
## r_l = _tplusq_scaled(t+)/t+ (2.5 near ground zero, 1.225 on the outermost 0.40 s contour at ~2-3 psi),
## falling with p to 1.04: ratio = 1.04 + (r_l - 1.04) smoothstep(0.3, 2.0, p). G&D s3.14: 'When the peak
## pressures are high, the positive phase of the dynamic pressure may be more than twice as long as for
## the overpressure. At low peak pressures, on the other hand, the difference is only a few percent.'
## (review cycle 2; c1 held 1.2 below 2 psi). The 1.04 end value is UNVERIFIED ('a few percent').
static func _tplusq(tp: float, p_psi: float) -> float:
	var rl := _tplusq_scaled(tp) / maxf(tp, 1e-9)
	return (1.04 + (rl - 1.04) * smoothstep(0.3, 2.0, p_psi)) * tp


## Positive-phase duration (s) of the dynamic pressure / outward wind on the ground: t+q of the G&D
## Fig 3.76 contour that has this t+ (_TPQ_T/_TPQ_Q), with the ratio t+q/t+ falling to 1.04 below
## ~1 psi (_tplusq, G&D s3.14). vs the digitised Fig 3.76 points: median |e| 2.1 %, max 10.8 %.
## t+q / t+ is 2.5 near ground zero (> 40 psi), ~1.2 at 2-3 psi and 1.04-1.08 below 0.5 psi, so the
## reverse wind of wind_at() starts soon after the overpressure turns negative. (Review cycle 0 used
## the DNA dp_q fit, which grows linearly with range: +265 % at ground zero of a 1,200 ft burst and
## longer than the whole overpressure cycle at long range.)
static func dynamic_phase_hob(w_kt: float, ground_m: float, hob_m: float) -> float:
	var s := _cbrt(w_kt)
	return _tplusq(positive_phase_hob(w_kt, ground_m, hob_m) / s, overpressure_hob(w_kt, ground_m, hob_m)) * s


## Normalised overpressure waveform p(t)/p_peak for tau = t/t+ in [0, 1]: stretched Friedlander
## (1 - tau) exp(-b tau^g), b = 0.9014 p^0.2922 - 0.728, g = 1.0544 - 0.1953 log10 p (G&D Fig 3.57; p clamped
## to 1-3000 psi). Max error 0.045 of the peak up to 75 psi; above 100 psi the early part (tau < 0.15) is
## off by up to 0.10 (150 psi, model above the figure) and 0.05 (750 psi), so the positive-phase impulse
## p t+ int(waveform) is uncertain by ~10-15 % above 100 psi (UNVERIFIED there). A refit weighting the
## early high-pressure points was tried and rejected: it moves the 15-75 psi errors to 0.06-0.09.
static func waveform(p_psi: float, tau: float) -> float:
	if tau <= 0.0:
		return 1.0
	if tau >= 1.0:
		return 0.0
	var p := clampf(p_psi, 1.0, 3000.0)
	var b := 0.9014 * pow(p, 0.2922) - 0.728
	var g := 1.0544 - 0.1953 * log(p) / log(10.0)
	return (1.0 - tau) * exp(-b * pow(tau, g))


## Normalised dynamic-pressure waveform q(t)/q_peak for tau_q = t/t+q: the square of waveform()
## (q ~ u^2; shape UNVERIFIED, peak and duration verified; R3 5.2).
static func dynamic_waveform(p_psi: float, tau_q: float) -> float:
	var f := waveform(p_psi, tau_q)
	return f * f


## Integral of waveform(p, tau) over tau in [0, 1] (the positive impulse is p t+ waveform_integral(p)):
## 0.47 at <= 1 psi, 0.42 at 3 psi, 0.35 at 10 psi, 0.18 at 100 psi, 0.04 at 1,000 psi. Table _WF_INT of 97
## log-spaced pressures over 1-3,000 psi (Simpson, 600 steps in tau = u^3; log-p interpolation), a constant
## since review cycle 4 #6 (c3 built it lazily on first use, ~50 ms, unsynchronised): written by the Python
## mirror of waveform() (tools/physics_fit_underpressure.py --wf-table); the selftest rebuilds it with the
## GDScript waveform() (_wf_table) and requires agreement within 1e-9.
static func waveform_integral(p_psi: float) -> float:
	const N := 97
	var x := clampf(log(maxf(p_psi, 1.0)) / log(3000.0) * float(N - 1), 0.0, float(N - 1))
	var j := mini(int(x), N - 2)
	return lerpf(_WF_INT[j], _WF_INT[j + 1], x - float(j))


## waveform_integral's table recomputed in GDScript with waveform() (Simpson as in the doc above), for the
## selftest against the constant _WF_INT.
static func _wf_table() -> PackedFloat64Array:
	const N := 97
	var tbl := PackedFloat64Array()
	tbl.resize(N)
	for i in N:
		var p := pow(3000.0, float(i) / float(N - 1))
		var acc := 0.0
		for k in 601:
			var u := float(k) / 600.0
			var wk := 1.0 if (k == 0 or k == 600) else (4.0 if k % 2 == 1 else 2.0)
			acc += wk * waveform(p, u * u * u) * 3.0 * u * u
		tbl[i] = acc / 1800.0
	return tbl


const _WF_INT := [0.47350401952, 0.470095812893, 0.466605395317, 0.463032017276, 0.459374984441, 0.455633661684, 0.451807477199, 0.447895926729, 0.443898577892, 0.439815074595, 0.435645141533, 0.431388588767, 0.42704531636, 0.42261531907, 0.418098691083, 0.413495630776, 0.40880644549, 0.4040315563, 0.399171502769, 0.394226947659, 0.389198681584, 0.384087627584, 0.378894845601, 0.373621536818, 0.368269047857, 0.362838874795, 0.357332666974, 0.35175223058, 0.346099531953, 0.340376700607, 0.334586031921, 0.328729989472, 0.322811206973, 0.316832489789, 0.31079681599, 0.304707336911, 0.298567377189, 0.292380434227, 0.286150177077, 0.279880444689, 0.273575243504, 0.26723874436, 0.260875278689, 0.25448933396, 0.248085548378, 0.241668704781, 0.235243723748, 0.22881565589, 0.222389673313, 0.215971060253, 0.209565202884, 0.203177578293, 0.196813742639, 0.190479318515, 0.184179981517, 0.177921446068, 0.17170945051, 0.16554974152, 0.159448057882, 0.153410113681, 0.147441580967, 0.141548071955, 0.13573512085, 0.130008165347, 0.124372527919, 0.118833396969, 0.113395807935, 0.108064624468, 0.102844519776, 0.09773995824, 0.0927551774206, 0.0878941705722, 0.0831606697717, 0.0785581297868, 0.0740897127965, 0.0697582740833, 0.0655663488077, 0.0615161399803, 0.0576095077364, 0.0538479600172, 0.0502326447559, 0.0467643436576, 0.0434434676577, 0.040270054133, 0.0372437659311, 0.0343638922737, 0.0316293515772, 0.0290386962255, 0.0265901193138, 0.0242814633711, 0.0221102310571, 0.020073597811, 0.0181684264207, 0.0163912834597, 0.0147384575297, 0.0132059792265, 0.0117896427333]


## Peak underpressure (psi, positive number) of the negative phase: min(4, p/(1 + 1.8 sqrt p)). G&D s3.05
## limits: never above ~4 psi, approaches p at low pressure. The coefficient 1.8 is fitted (review cycle 4
## #3; tools/physics_fit_underpressure.py) to TM 5-1300 Fig 2-16 at equal peak overpressure on the
## Kingery-Bulmash HE peak: P_so-(Z) against kb_incident_pressure(Z) at the ten Fig 2-16 rows Z 10-80
## ft/lb^1/3 (p 0.48-9.6 psi), least squares in ln p-: c = 1.804 (per-row c 1.71-1.98, mean 1.82, rms
## 3.7 % in p-). c3 fitted 2 on the v1 HE curve (which is 1.05-1.20 x KB there); c1/c2 used 1.5. The
## negative phase itself (with the impulse balance) is negative_phase(); conventional charges use
## negative_phase_he (the figure itself).
const UNDERPRESSURE_C := 1.8
static func underpressure(p_psi: float) -> float:
	var p := maxf(p_psi, 0.0)
	return minf(4.0, p / (1.0 + UNDERPRESSURE_C * sqrt(p)))


## Negative phase of a point whose positive phase has peak p (psi) and duration t+ (s): Vector2(p-, t-),
## overpressure -p- sin(pi (t - t+)/t-). Depth p- = underpressure(p) (G&D s3.05: 'generally not more
## than about 4 pounds per square inch', the peaks 'approach equality when the peak pressures have decayed
## to a very low level'; magnitude fitted to TM 5-1300 Fig 2-16); duration from the impulse balance
## t- = i+ / (2/pi p-), i+ = p t+ waveform_integral(p) (or i_plus when given), clamped to [1, 6] t+ (G&D
## s3.05 'somewhat longer than the positive phase', glossary 'Blast wave': 'may be several times the
## duration of the positive phase'; TM 5-1300 Figs 2-15/2-16: t0-/t0 = 3.7 at Z 10, 4.7 at Z 8, 6.3 at Z 6
## (p ~20 psi), 2.3 at Z 40). A far-field (acoustic) pulse from a source that ends at rest has zero net
## impulse, so i- = i+ wherever the clamp does not bind (TM Fig 2-16 i_s- vs the HE i+: 0.82-0.97 at Z
## 10-40, see negative_phase_he); where t- would fall below t+ (p < 0.04 psi) the depth is lowered instead
## to keep i- = i+ (p-/p -> 0.74 there). Review cycle 3 (c2: p/(1 + 1.5 sqrt p) and [1, 4] t+). t-/t+:
## 1.2 at 0.1 psi, 2.2 at 1 psi, 3.0 at 3 psi, 4.0 at 10 psi, 4.7 at 20 psi, 5.5 at 50 psi, 6 from ~85 psi
## up (i-/i+ 0.87 at 100 psi, 0.60 at 200 psi there). Checked against Fig 2-16 at the blast-equivalent Z
## (the HE charge with the same peak at the same range) for a 1-kt surface burst, p 1.4-11 psi: p- and
## t- within 15 % (tools/physics_selftest.gd, _c3_negative_phase).
static func negative_phase(p_psi: float, t_plus: float, i_plus := -1.0) -> Vector2:
	var p := maxf(p_psi, 0.0)
	var tp := maxf(t_plus, 0.0)
	var ip := i_plus if i_plus >= 0.0 else p * tp * waveform_integral(p)
	var pm := underpressure(p)
	if pm <= 0.0 or tp <= 0.0:
		return Vector2(0.0, tp)
	var tn := ip / (2.0 / PI * pm)
	if tn < tp:
		tn = tp
		pm = ip / (2.0 / PI * tp)
	return Vector2(pm, minf(tn, 6.0 * tp))


## Negative-phase duration (s) for the positive phase (p, t+): negative_phase(p, t+).y. (Review cycle 2
## added p: the duration follows from the impulse balance; the c1 form max(2 t+, W^1/3 s) is gone.)
## Review cycle 3: p_psi is optional again, so the c1 two-argument call negative_duration(w, t+) parses;
## p_psi < 0 looks p up from t+ along a surface burst of yield w (peak_for_positive_phase).
static func negative_duration(w_kt: float, t_plus: float, p_psi := -1.0) -> float:
	var p := p_psi if p_psi >= 0.0 else peak_for_positive_phase(w_kt, t_plus)
	return negative_phase(p, t_plus).y


## Peak overpressure (psi) on the ground where a surface burst of yield w has the positive-phase duration
## t_plus (positive_phase_hob(w, x, 0) = t+ on its outer branch, ground range x >= 50 m W^1/3, where t+
## grows with range; 48 bisection steps). t+ beyond the far-field end (0.4705 s W^1/3) -> the pressure at
## 3,300 m W^1/3 (ta = 9.5 s W^1/3); shorter than at 50 m W^1/3 -> the pressure there. For
## negative_duration(w, t+) without p (review cycle 3).
static func peak_for_positive_phase(w_kt: float, t_plus: float) -> float:
	var s := _cbrt(w_kt)
	var lo := 50.0
	var hi := 3300.0
	if t_plus <= positive_phase_hob(1.0, lo, 0.0) * s:
		return overpressure_hob(1.0, lo, 0.0)
	if t_plus >= positive_phase_hob(1.0, hi, 0.0) * s:
		return overpressure_hob(1.0, hi, 0.0)
	for i in 48:
		var mid := sqrt(lo * hi)
		if positive_phase_hob(1.0, mid, 0.0) * s < t_plus:
			lo = mid
		else:
			hi = mid
	return overpressure_hob(1.0, sqrt(lo * hi), 0.0)


## Peak reverse (inward) wind speed (m/s) of the negative phase, acoustic: u = p- c0 / (gamma P0).
static func reverse_wind(p_minus_psi: float) -> float:
	return maxf(p_minus_psi, 0.0) * C0 / (GAMMA * P0_PSI)


## Horizontal-flow factor (0..1) of the dynamic pressure on the ground: 1 - sigma_h sin^2 elev, the DNA
## QAIR form (glasstone _DNAairburstpeakdyn) with sigma_h = max(sigma, sin^2 elev). The max() is a v2
## addition: the DNA switching parameter stays ~0.8 directly under an air burst, which would leave a
## horizontal wind at ground zero, where symmetry (and the stagnating flow behind a normally reflected
## shock) requires none. It changes the DNA value only at elevations above ~50 deg.
static func horizontal_flow_factor(w_kt: float, ground_m: float, hob_m: float) -> float:
	if hob_m <= 0.0:
		return 1.0
	var elev := atan2(hob_m, maxf(ground_m, 0.01))
	var s2 := sin(elev) * sin(elev)
	var sg := maxf(reflection_sigma(w_kt, hob_m, ground_m), s2)
	return clampf(1.0 - sg * s2, 0.0, 1.0)


## Peak horizontal dynamic pressure on the ground (psi): RH q of the ground overpressure times
## horizontal_flow_factor (DNA QAIR form: in the regular region only the horizontal flow loads drag
## targets; zero directly under an air burst).
static func dynamic_pressure_ground(w_kt: float, ground_m: float, hob_m: float) -> float:
	return dynamic_pressure(overpressure_hob(w_kt, ground_m, hob_m)) * horizontal_flow_factor(w_kt, ground_m, hob_m)


## Peak horizontal (radial, outward) wind speed on the ground (m/s), consistent with
## dynamic_pressure_ground: peak_wind(p) sqrt(horizontal_flow_factor).
static func peak_wind_ground(w_kt: float, ground_m: float, hob_m: float) -> float:
	return peak_wind(overpressure_hob(w_kt, ground_m, hob_m)) * sqrt(horizontal_flow_factor(w_kt, ground_m, hob_m))


# 16-point Gauss-Legendre rule on [-1, 1]: the 8 positive nodes and their weights.
const _GL16_X := [0.0950125098376374, 0.2816035507792589, 0.4580167776572274, 0.6178762444026438,
	0.7554044083550030, 0.8656312023878318, 0.9445750230732326, 0.9894009349916499]
const _GL16_W := [0.1894506104550685, 0.1826034150449236, 0.1691565193950025, 0.1495959888165767,
	0.1246289712555339, 0.0951585116824928, 0.0622535239386479, 0.0271524594117541]


## Positive impulse (psi s) of the precursor waveform of overpressure_time: p (1 - 0.25 s) t+ times
## int_0^1 waveform(p, tau) smoothstep(tau / rho) dtau, rho = 0.15 s (the rounded rise), evaluated as
## waveform_integral(p) - rho int_0^1 waveform(p, rho u)(1 - smoothstep(u)) du with a fixed 16-point
## Gauss-Legendre rule (the deficit integrand is smooth; exact to < 1e-6 of i+). s = 0: p t+ waveform_integral(p).
## Review cycle 3: c2 used p (1 - 0.25 s)(t+ W(p) - 0.075 t+ s), which over-counted the rise deficit, so the
## negative lobe balanced only 0.87-0.96 of the precursor's positive impulse (Grable desert, 300-600 m).
static func precursor_positive_impulse(p_psi: float, t_plus: float, s: float) -> float:
	var p := maxf(p_psi, 0.0)
	var wi := waveform_integral(p)
	if s <= 0.0:
		return p * t_plus * wi
	var rho := 0.15 * clampf(s, 0.0, 1.0)
	var def := 0.0
	for i in 16:
		var u: float = 0.5 * (1.0 + (1.0 if i < 8 else -1.0) * float(_GL16_X[i % 8]))
		def += 0.5 * float(_GL16_W[i % 8]) * waveform(p, rho * u) * (1.0 - u * u * (3.0 - 2.0 * u))
	return p * (1.0 - 0.25 * clampf(s, 0.0, 1.0)) * t_plus * (wi - rho * def)


## Overpressure (psi, signed) on the ground at ground range ground_m and time t after the burst:
## 0 before the arrival, stretched Friedlander over t+, then the negative phase -p- sin(pi x) over t-
## (negative_phase: zero net impulse where t- is not clamped). nonideal_surface: inside a precursor region
## the peak is lowered by 25 % s and the rise takes 0.15 t+ s (G&D s3.82; magnitudes UNVERIFIED); the
## negative phase then balances the reduced positive impulse precursor_positive_impulse(p, t+, s) (review
## cycle 3: exact; wind_params uses the same i+).
static func overpressure_time(w_kt: float, ground_m: float, hob_m: float, t: float, nonideal_surface := false) -> float:
	var ta := arrival_time_hob(w_kt, ground_m, hob_m)
	if t <= ta:
		return 0.0
	var p := overpressure_hob(w_kt, ground_m, hob_m)
	var tp := positive_phase_hob(w_kt, ground_m, hob_m)
	var dt := t - ta
	var s := _precursor_s(w_kt, hob_m, ground_m, p) if nonideal_surface else 0.0
	if dt < tp:
		var v := p * waveform(p, dt / tp)
		if s > 0.0:
			var rise := 0.15 * tp * s
			v *= (1.0 - 0.25 * s) * smoothstep(0.0, 1.0, dt / maxf(rise, 1e-6))
		return v
	var ip := -1.0
	if s > 0.0:
		ip = precursor_positive_impulse(p, tp, s)
	var neg := negative_phase(p, tp, ip)
	if dt < tp + neg.y:
		return -neg.x * sin(PI * (dt - tp) / neg.y)
	return 0.0


## Horizontal dynamic pressure (psi, >= 0) on the ground at time t: q_peak dynamic_waveform over t+q,
## then the small dynamic pressure of the reverse wind. In a precursor region q_peak x (1 + 2 s)
## (G&D s3.82 'several times'; UNVERIFIED) and the same rounded rise as wind_at, squared (q ~ u^2):
## q = 0 at the arrival and peaks after the rise 0.15 t+ s (G&D s3.82; review cycle 2).
static func dynamic_pressure_time(w_kt: float, ground_m: float, hob_m: float, t: float, nonideal_surface := false) -> float:
	var u := wind_at(w_kt, hob_m, ground_m, t, nonideal_surface)
	if u == 0.0:
		return 0.0
	var ta := arrival_time_hob(w_kt, ground_m, hob_m)
	var tq := dynamic_phase_hob(w_kt, ground_m, hob_m)
	var dt := t - ta
	if dt < tq:
		var p := overpressure_hob(w_kt, ground_m, hob_m)
		var q := dynamic_pressure_ground(w_kt, ground_m, hob_m) * dynamic_waveform(p, dt / tq)
		if nonideal_surface:
			var s := _precursor_s(w_kt, hob_m, ground_m, p)
			if s > 0.0:
				var tp := positive_phase_hob(w_kt, ground_m, hob_m)
				var rise := smoothstep(0.0, 1.0, dt / maxf(0.15 * tp * s, 1e-6))
				q *= (1.0 + 2.0 * s) * rise * rise
		return q
	return 0.5 * RHO_AIR * u * u / PSI_PA


## Radial wind speed on the ground (m/s, + outward from ground zero) at ground range r and time t
## after the burst; a pure function for dust, smoke, vegetation and debris (G&D s3.16):
##   before the arrival 0;
##   outward blast wind u_pk waveform(p, (t - ta)/t+q) over the dynamic phase t+q (dynamic_phase_hob);
##   reverse (inward) wind -u- sin(pi x) from t+q to t_r = t+q + 0.85 (t_end - t+q), t_end = max(t+ + t-,
##   t+q + 0.5 t-): it starts when the outward flow stops ('by the time the wind ceases blowing away from
##   the explosion, the overpressure is definitely negative') and ends past the overpressure minimum;
##   then 'a feeble outward wind' +0.1 u- sin(pi y) from t_r to t_end; then 0.
## u_pk = peak_wind_ground (zero under the burst point). (p-, t-) = negative_phase(p, t+), the same as
## overpressure_time; u- = reverse_wind(p-) sqrt(horizontal_flow_factor) / 0.835: the net inward
## displacement of the shortened reverse lobe and the feeble wind, (2/pi) u- 0.835 (t_end - t+q), equals
## the acoustic negative-phase displacement (2/pi) p- t- / (rho c) when t+q ~ t+ (far field), so the
## inward/outward displacement ratio follows i-/i+ (~0.93-1 below 1 psi). Review cycle 2; the 0.85 / 0.1
## split is UNVERIFIED.
static func wind_at(w_kt: float, hob_m: float, r: float, t: float, nonideal_surface := false) -> float:
	var ta := arrival_time_hob(w_kt, r, hob_m)
	if t <= ta:
		return 0.0
	return wind_from_params(wind_params(w_kt, hob_m, r, nonideal_surface), t)


## Factor of the reverse-wind amplitude over the acoustic p-/(rho c) (see wind_at).
const _REV_SPLIT := 0.85
const _REV_NORM := 1.0 / (_REV_SPLIT - 0.1 * (1.0 - _REV_SPLIT))


## End (s after the arrival) of the wind cycle of wind_at at ground range r: calm from then on (apart from
## the afterwind, afterwind_at).
static func wind_end_time(w_kt: float, hob_m: float, r: float, nonideal_surface := false) -> float:
	var prm := wind_params(w_kt, hob_m, r, nonideal_surface)
	return maxf(prm[2] + prm[4], prm[3] + 0.5 * prm[4])


## Afterwind (review cycle 3, UNVERIFIED magnitudes): the radial ground inflow (m/s, negative = toward
## ground zero) that feeds the updraft under the rising cloud (G&D s2.09 'a strong updraft with inflowing
## winds, called afterwinds'; glossary: 'directed toward the burst center, resulting from the updraft
## accompanying the rise of the fireball'; s2.37: the blast winds are 'very much stronger'). Sink flow (R2
## 3.4): the stem of radius r_s draws the volume flux Q = pi r_s^2 w_s e from a ground layer of thickness
## r_s, so u = -Q / (2 pi r h) = -(e/2) w_s r_s / r beyond r_s and -(e/2) w_s r / r_s inside it, e = 0.5
## (UNVERIFIED), w_s(t) = (H_top / tau) sech^2(t / tau) = the rise speed of the tanh cloud top
## (cloud_top, cloud_rise_tau; 0 after stabilisation), times hfac = r_s^2 / (r_s^2 + HOB^2) (high bursts pull
## less from the ground, G&D s2.09 'depending on the height of burst'). It starts when the blast-wind cycle
## at r has ended (onset afterwind_onset = arrival + wind_end_time) and ramps in over 0.25 tau. 1 Mt surface
## (physics_dump afterwind_c3.csv): strongest -16.7 m/s at 1 km (36 s), -26.7 m/s at 3 km (44 s), -6.9 m/s at
## 10 km (64 s; the blast wind peaks at 22.6 m/s there, G&D s2.37); -31 m/s at the stem edge (2.2 km) at 60 s;
## below 3 m/s after ~200 s. A pure function of t (R7 5). Nuclear only; callers add it to wind_at (it is 0
## while wind_at is not). ExplosionProfile.afterwind_at uses the profile's own cloud (cloud_top, rise_tau, stem_r).
static func afterwind_at(w_kt: float, hob_m: float, r: float, t: float) -> float:
	return afterwind_from_cloud(r, t, afterwind_onset(w_kt, hob_m, r), cloud_top(w_kt), cloud_rise_tau(w_kt), stem_radius(w_kt), hob_m)


## Time (s after the burst) at which the afterwind starts at ground range r: arrival + wind_end_time
## (the end of the blast-wind cycle there), on the same ground as wind_at: nonideal_surface = true for a
## heat-absorbing (precursor) surface (review cycle 4 #7c: added, default false = the c3 behaviour;
## ExplosionProfile.afterwind_at passes its ground_nonideal). ~20 us.
static func afterwind_onset(w_kt: float, hob_m: float, r: float, nonideal_surface := false) -> float:
	var h := maxf(hob_m, 0.0)
	return arrival_time_hob(w_kt, r, h) + wind_end_time(w_kt, h, r, nonideal_surface)


## Afterwind (m/s, <= 0) from explicit cloud parameters (see afterwind_at): onset t_on (s), cloud top
## H_top (m), rise time constant tau (s), stem radius r_s (m), burst height (m). A few arithmetic operations.
static func afterwind_from_cloud(r: float, t: float, t_on: float, h_top: float, tau: float, r_s: float, hob_m: float) -> float:
	if t <= t_on or r_s <= 0.0 or tau <= 0.0:
		return 0.0
	var c := cosh(minf(t / tau, 30.0))
	var ws := h_top / tau / (c * c)
	var h := maxf(hob_m, 0.0)
	var hfac := r_s * r_s / (r_s * r_s + h * h)
	var rr := maxf(r, 0.0)
	var shape := rr / r_s if rr < r_s else r_s / rr
	var ramp := smoothstep(0.0, 1.0, (t - t_on) / (0.25 * tau))
	return -0.25 * ws * shape * hfac * ramp


## Per-ring wind parameters for wind_from_params (cache once per ground range on detonation):
## [ta, p, t+, t+q, t-, u_pk, u-, precursor s] (s, psi, s, s, s, m/s, m/s, 0..1); t- from
## negative_phase(p, t+, i+) with the i+ of overpressure_time (precursor_positive_impulse; review cycle 3:
## c2 used the ideal i+ also in a precursor region) and u- the reverse-wind amplitude of wind_at. wind_at
## itself evaluates these (~20 us: overpressure_hob and the phase fits); wind_from_params(params, t) is a few
## arithmetic operations, so wind_from_params(wind_params(...), t) == wind_at(...) exactly.
static func wind_params(w_kt: float, hob_m: float, r: float, nonideal_surface := false) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	out.resize(8)
	var s := _cbrt(w_kt)
	var p := overpressure_hob(w_kt, r, hob_m)
	var tp := positive_phase_hob(w_kt, r, hob_m)
	var ps := _precursor_s(w_kt, hob_m, r, p) if nonideal_surface else 0.0
	var neg := negative_phase(p, tp, precursor_positive_impulse(p, tp, ps) if ps > 0.0 else -1.0)
	var hff := horizontal_flow_factor(w_kt, r, hob_m)
	out[0] = arrival_time_hob(w_kt, r, hob_m)
	out[1] = p
	out[2] = tp
	out[3] = _tplusq(tp / s, p) * s
	out[4] = neg.y
	out[5] = peak_wind(p) * sqrt(hff)
	out[6] = reverse_wind(neg.x) * sqrt(hff) * _REV_NORM
	out[7] = ps
	return out


## TM 5-1300 (1990) Fig 2-16, hemispherical TNT surface burst at sea level, negative phase vs the scaled
## ground distance Z (ft/lb^1/3): peak incident underpressure P_so- (psi), scaled incident negative impulse
## i_s-/W^1/3 (psi-ms/lb^1/3) and scaled duration t0-/W^1/3 (ms/lb^1/3). Digitised (review cycle 3) by
## tools/physics_digitize_tm2_15_16.py from DTIC ADA446084 p. 2-58 (docs/v2/physics_data/
## tm5_1300_fig2_16_negative_phase.csv, overlay tm5_1300_fig2_16_overlay.png; +-3 %). P_so- below Z 2 is the
## figure's 14.7 psi plateau (digitised 14.4-14.7); the i_s- entry at Z 80 is extrapolated from Z 60-70.
const _HE_NZ := [1.0, 1.5, 2.0, 2.5, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 10.0, 12.0, 15.0, 20.0, 25.0, 30.0, 40.0, 50.0, 60.0, 80.0]
const _HE_NP := [14.7, 14.7, 14.7, 11.57, 8.541, 5.502, 3.348, 2.634, 2.128, 1.905, 1.521, 1.25, 0.99, 0.7343, 0.5795, 0.4914, 0.4016, 0.3112, 0.2686, 0.2111]
const _HE_NI := [66.4, 60.95, 46.44, 37.34, 29.92, 21.82, 17.22, 14.51, 12.84, 11.19, 9.351, 7.518, 6.044, 4.521, 3.463, 2.875, 2.198, 1.839, 1.556, 1.168]
const _HE_NT := [8.258, 8.65, 8.985, 9.229, 9.573, 9.727, 10.02, 10.12, 10.11, 10.17, 10.21, 10.31, 10.35, 10.31, 10.32, 10.30, 10.17, 10.17, 9.947, 10.14]
## TM 5-1300 Fig 2-15 (same burst), scaled positive-phase duration t0/W^1/3 (ms/lb^1/3) over Z 6-50
## (digitised as above from p. 2-57, +-10 %: the scan is dense there; tm5_1300_fig2_15_positive_phase.csv).
const _HE_PZ := [6.0, 7.0, 8.0, 10.0, 12.0, 15.0, 20.0, 25.0, 30.0, 40.0, 50.0]
const _HE_PT := [1.594, 1.894, 2.154, 2.729, 2.942, 3.164, 3.601, 3.822, 4.027, 4.367, 4.483]
## Pounds of TNT per kiloton in the HE scaling (the TM 5-1300 / TP_FT_LB13_M convention, 1 kt = 2.0e6 lb).
const HE_LB_PER_KT := 2.0e6


## Log-log interpolation in a table (xs ascending); beyond the ends the end segments are continued
## (extrapolate) or the end values held.
static func _loglog(x: float, xs: Array, ys: Array, extrapolate: bool) -> float:
	var n := xs.size()
	var lx := log(maxf(x, 1e-9))
	var i := 0
	if x <= float(xs[0]):
		if not extrapolate:
			return float(ys[0])
		i = 0
	elif x >= float(xs[n - 1]):
		if not extrapolate:
			return float(ys[n - 1])
		i = n - 2
	else:
		while i < n - 2 and x > float(xs[i + 1]):
			i += 1
	var x0 := log(float(xs[i]))
	var x1 := log(float(xs[i + 1]))
	var y0 := log(float(ys[i]))
	var y1 := log(float(ys[i + 1]))
	return exp(y0 + (y1 - y0) * (lx - x0) / (x1 - x0))


## Scaled distance Z (ft/lb^1/3) of a conventional (TNT) charge of w_kt kt at slant range r (m), with
## 1 kt = HE_LB_PER_KT lb (TM 5-1300 scaling).
static func he_scaled_distance(w_kt: float, r: float) -> float:
	return (maxf(r, 0.0) / FT) / pow(maxf(w_kt, 1e-12) * HE_LB_PER_KT, 1.0 / 3.0)


## Kingery-Bulmash hemispherical TNT surface burst at sea level (Kingery & Bulmash 1984, ARBRL-TR-02555;
## US Government work), in the simplified polynomial form of Swisdak 1994 ("Simplified Kingery Airblast
## Calculations", NSWC, DTIC ADA526744): y = exp(sum_i c_i (ln Z)^i), Z in m/kg^1/3, per segment; incident
## overpressure in kPa (_KB_P_*), scaled incident positive impulse in kPa-ms/kg^1/3 (_KB_I_*). Segment bounds
## in _KB_*_ZB (lower bound of the first segment, then the upper bound of each). The fits jump by up to 0.7 %
## (P at 23.8) and 2.4 % (i at 2.38) between segments; _kb_fit blends ln y over +-3 % in Z there. Checked
## (selftest): P_so 134.8 / 42.1 / 19.8 / 9.54 / 4.68 / 2.99 / 1.71 / 1.18 / 0.48 psi at Z 3 / 5 / 7 / 10 /
## 15 / 20 / 30 / 40 / 80 ft/lb^1/3 (the KB 1984 values, within 0.65 %). Review cycle 4 #3.
const _KB_P_ZB := [0.2, 2.9, 23.8, 198.5]
const _KB_P_C := [[7.2106, -2.1069, -0.3229, 0.1117, 0.0685], [7.5938, -3.0523, 0.40977, 0.0261, -0.01267], [6.0536, -1.4066]]
const _KB_I_ZB := [0.2, 0.96, 2.38, 33.7, 158.7]
const _KB_I_C := [[5.522, 1.117, 0.6, -0.292, -0.087], [5.465, -0.308, -1.464, 1.362, -0.432], [5.2749, -0.4677, -0.2499, 0.0588, -0.00554], [5.9825, -1.062]]
## Z (m/kg^1/3) per Z (ft/lb^1/3): 0.3048 / 0.45359237^1/3.
const KB_Z_M_KG13 := 0.396714
## psi per kPa and lb^1/3 per kg^1/3 factor of the scaled impulse (kg^1/3 = 0.768 lb^1/3).
const _KPA_PSI := 0.1450377
const _KG13_LB13 := 0.7683


static func _kb_seg(l: float, c: Array) -> float:
	var y := 0.0
	var lp := 1.0
	for ci in c:
		y += float(ci) * lp
		lp *= l
	return y


## Swisdak segment fit at zm (m/kg^1/3): exp of the segment polynomial in ln zm, blended over +-3 % in zm at
## the internal segment bounds; below the first bound the first bound's value is held, past the last bound the
## last segment (a power law, the acoustic decay) is continued.
static func _kb_fit(zm: float, zb: Array, cs: Array) -> float:
	var l := log(maxf(zm, float(zb[0])))
	var n := cs.size()
	var i := 0
	while i < n - 1 and l > log(float(zb[i + 1])):
		i += 1
	const D := 0.03
	var y := _kb_seg(l, cs[i])
	if i > 0 and l < log(float(zb[i])) + D:
		var lb := log(float(zb[i]))
		y = lerpf(_kb_seg(l, cs[i - 1]), y, smoothstep(lb - D, lb + D, l))
	elif i < n - 1 and l > log(float(zb[i + 1])) - D:
		var lb := log(float(zb[i + 1]))
		y = lerpf(y, _kb_seg(l, cs[i + 1]), smoothstep(lb - D, lb + D, l))
	return exp(y)


## Kingery-Bulmash peak incident (side-on) overpressure (psi) of a hemispherical TNT surface burst at scaled
## distance z (ft/lb^1/3): 1,006 psi at Z 1, 134.8 at 3, 9.56 at 10, 3.00 at 20, 1.18 at 40, 0.48 at 80
## (Swisdak 1994 fit of KB 1984, valid Z 0.5-500 ft/lb^1/3; held below 0.5, power law Z^-1.41 beyond 500).
## Review cycle 4 #3: the HE peak of wind_params_he. The v1 HE curve (overpressure(.., conventional = true),
## the nuclear optimum-HOB envelope at 0.82 x the range) is 0.40 / 0.68 / 0.88 / 1.07 / 1.18 / 1.20 / 1.15 /
## 1.08 / 1.05 x this at Z 3 / 5 / 7 / 10 / 15 / 20 / 30 / 40 / 80 and is kept for its v1 callers.
static func kb_incident_pressure(z_ft_lb13: float) -> float:
	return _kb_fit(maxf(z_ft_lb13, 0.0) * KB_Z_M_KG13, _KB_P_ZB, _KB_P_C) * _KPA_PSI


## Kingery-Bulmash scaled incident positive impulse i_s / W^1/3 (psi-ms/lb^1/3) of a hemispherical TNT
## surface burst at scaled distance z (ft/lb^1/3): 19.6 at Z 1, 24.0 at 3, 8.13 at 10, 4.31 at 20, 2.22 at 40,
## 1.12 at 80 (Swisdak 1994; agrees with the KB 1984 log10 polynomial within 1.8 % at Z 1-100, max 1.76 % at
## Z 6.2 next to Swisdak's 2.4 % segment jump at 2.38 m/kg^1/3, blended; held below
## 0.5, Z^-1.06 beyond 400). Review cycle 4 #3.
static func kb_incident_impulse(z_ft_lb13: float) -> float:
	return _kb_fit(maxf(z_ft_lb13, 0.0) * KB_Z_M_KG13, _KB_I_ZB, _KB_I_C) * _KPA_PSI * _KG13_LB13


## Kingery-Bulmash peak incident overpressure (psi) of a conventional (TNT, hemispherical surface) charge of
## w_kt kt (1 kt = HE_LB_PER_KT lb) at ground range ground_m and burst height hob_m (slant range). Review c4.
static func he_peak_overpressure_kb(w_kt: float, ground_m: float, hob_m: float) -> float:
	return kb_incident_pressure(he_scaled_distance(w_kt, sqrt(ground_m * ground_m + hob_m * hob_m)))


## Kingery-Bulmash incident positive impulse (psi s) of the same charge at the same point. Review c4.
static func he_positive_impulse_kb(w_kt: float, ground_m: float, hob_m: float) -> float:
	var s := pow(maxf(w_kt, 1e-12) * HE_LB_PER_KT, 1.0 / 3.0)
	return kb_incident_impulse(he_scaled_distance(w_kt, sqrt(ground_m * ground_m + hob_m * hob_m))) * s * 1e-3


## Negative phase of a conventional (HE, hemispherical surface) charge at ground range ground_m and burst
## height hob_m (slant range used): Vector3(p- psi, t- s, i- psi s) from TM 5-1300 Fig 2-16 (P_so-, t0-,
## i_s- at Z = he_scaled_distance; log-log interpolation; Z < 1 holds the Z 1 values, Z > 80 continues the
## Z 60-80 slopes for p- and i- (acoustic ~1/Z) and holds t-). Review cycle 3 (c2 derived the HE negative
## phase from the nuclear negative_phase(p, t+) with the v1 HE t+: t- ~0.5x and i- 28-38 % below Fig 2-16 at
## Z 15-40). Times and impulses scale with W^1/3 (lb).
static func negative_phase_he(w_kt: float, ground_m: float, hob_m: float) -> Vector3:
	var s := pow(maxf(w_kt, 1e-12) * HE_LB_PER_KT, 1.0 / 3.0)
	var z := maxf(he_scaled_distance(w_kt, sqrt(ground_m * ground_m + hob_m * hob_m)), 1.0)
	var pm := _loglog(z, _HE_NZ, _HE_NP, true)
	var tn := _loglog(z, _HE_NZ, _HE_NT, false) * s * 1e-3
	var im := _loglog(z, _HE_NZ, _HE_NI, true) * s * 1e-3
	return Vector3(pm, tn, im)


## Positive-phase duration (s) of a conventional (HE, hemispherical surface) charge at ground range
## ground_m, burst height hob_m (slant range): TM 5-1300 Fig 2-15 t0/W^1/3 at Z = he_scaled_distance, Z 6-50
## log-log; Z < 6 holds the Z 6 value and Z > 50 continues the Z 40-50 slope (both UNVERIFIED; Fig 2-15 has a
## minimum of t0 near Z 4-5 and a hump near Z 2). Review cycle 3: replaces the v1 HE value
## positive_phase(0.82^3 W, p, true) in wind_params_he, which is ~40 % shorter than Fig 2-15 at Z 10-40.
static func positive_phase_he(w_kt: float, ground_m: float, hob_m: float) -> float:
	var s := pow(maxf(w_kt, 1e-12) * HE_LB_PER_KT, 1.0 / 3.0)
	var z := he_scaled_distance(w_kt, sqrt(ground_m * ground_m + hob_m * hob_m))
	var t := _loglog(maxf(z, 6.0), _HE_PZ, _HE_PT, true)
	return t * s * 1e-3


## wind_params for a conventional (HE) explosion (review cycle 4 #3): the Kingery-Bulmash peak
## kb_incident_pressure at the slant Z (c3 used the v1 HE curve, the nuclear envelope at 0.82 x the range:
## 0.40-0.88 x KB at Z 3-7, so the outward wind was too weak and the net wind near the charge was inward,
## inward/outward 4.0 at Z 2, 2.2 at Z 5), the TM 5-1300 Fig 2-15 positive phase positive_phase_he
## (t+q = t+), the Fig 2-16 negative-phase duration t- (negative_phase_he) and the reverse-wind amplitude u-
## scaled so that the net inward displacement of the reverse/feeble cycle of wind_at, (2/pi) u- 0.835
## (t_end - t+q), is the outward displacement u_pk t+q waveform_integral(p) times R = i_s-(Fig 2-16) /
## i_s+(KB) at max(Z, 3) (R 1.25 at Z 3, 1.14 at Z 5, 1.15 at Z 10, 1.05 at Z 20, 0.98-1.04 at Z 25-80;
## below Z 3 the Fig 2-16 / KB ratio climbs to 2.1 at Z 2 next to the figure's 14.7 psi P_so- plateau:
## held at its Z 3 value, UNVERIFIED). So inward/outward = R within 0.98-1.25 at every Z (selftest: Z 2-80
## within [0.7, 1.3], = R within 2 %). ExplosionProfile.wind_at uses it for HE bombs. A few us (no
## bisection), pure and thread-safe.
static func wind_params_he(w_kt: float, ground_m: float, hob_m: float) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	out.resize(8)
	var slant := sqrt(ground_m * ground_m + hob_m * hob_m)
	var z := he_scaled_distance(w_kt, slant)
	var p := kb_incident_pressure(z)
	var tp := positive_phase_he(w_kt, ground_m, hob_m)
	var neg := negative_phase_he(w_kt, ground_m, hob_m)
	var tn := neg.y
	var upk := peak_wind(p)
	var ratio := he_impulse_ratio(z)
	var t_end := maxf(tp + tn, tp + 0.5 * tn)
	out[0] = arrival_time(w_kt, slant, true, true)
	out[1] = p
	out[2] = tp
	out[3] = tp
	out[4] = tn
	out[5] = upk
	out[6] = ratio * upk * tp * waveform_integral(p) * _REV_NORM / (2.0 / PI * maxf(t_end - tp, 1e-9))
	out[7] = 0.0
	return out


## Ratio R = i_s- (TM 5-1300 Fig 2-16) / i_s+ (Kingery-Bulmash) at scaled distance z (ft/lb^1/3), evaluated
## at max(z, 3): the HE inward/outward wind-displacement ratio of wind_params_he. Review cycle 4.
static func he_impulse_ratio(z_ft_lb13: float) -> float:
	var zr := maxf(z_ft_lb13, 3.0)
	return _loglog(zr, _HE_NZ, _HE_NI, true) / kb_incident_impulse(zr)


## wind_at evaluated from cached wind_params (same timing and shapes; pure in t).
static func wind_from_params(prm: PackedFloat64Array, t: float) -> float:
	var dt := t - prm[0]
	if dt <= 0.0:
		return 0.0
	var tp := prm[2]
	var tq := prm[3]
	var tn := prm[4]
	if dt < tq:
		var u := prm[5] * waveform(prm[1], dt / tq)
		if prm[7] > 0.0:
			u *= smoothstep(0.0, 1.0, dt / maxf(0.15 * tp * prm[7], 1e-6))
		return u
	var t_end := maxf(tp + tn, tq + 0.5 * tn)
	if dt >= t_end:
		return 0.0
	var t_r := tq + _REV_SPLIT * (t_end - tq)
	if dt < t_r:
		return -prm[6] * sin(PI * (dt - tq) / (t_r - tq))
	return 0.1 * prm[6] * sin(PI * (dt - t_r) / (t_end - t_r))


## Ground blast table for shaders and per-instance setup (one row per ground range r_i, log-spaced
## from r_min to r_max): [r, arrival, p, t+, t+q, p-, t-, u_peak, q_peak] (stride 9, SI/psi units);
## p- and t- = negative_phase(p, t+) (the overpressure_time values). Consumers interpolate instead of
## re-implementing the formulas in GLSL (R7 8.5 rule).
static func ground_blast_table(w_kt: float, hob_m: float, r_min: float, r_max: float, n: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	n = maxi(n, 2)
	out.resize(n * 9)
	var s := _cbrt(w_kt)
	for i in n:
		var r := r_min * pow(r_max / maxf(r_min, 1e-3), float(i) / float(n - 1))
		var p := overpressure_hob(w_kt, r, hob_m)
		var tp := positive_phase_hob(w_kt, r, hob_m)
		var neg := negative_phase(p, tp)
		var hff := horizontal_flow_factor(w_kt, r, hob_m)
		out[i * 9 + 0] = r
		out[i * 9 + 1] = arrival_time_hob(w_kt, r, hob_m)
		out[i * 9 + 2] = p
		out[i * 9 + 3] = tp
		out[i * 9 + 4] = _tplusq(tp / s, p) * s
		out[i * 9 + 5] = neg.x
		out[i * 9 + 6] = neg.y
		out[i * 9 + 7] = peak_wind(p) * sqrt(hff)
		out[i * 9 + 8] = dynamic_pressure(p) * hff
	return out


# ---------------------------------------------------------------- thermal

## Atmospheric transmittance tau = exp(-k d_km^0.44); k = 0.14 very clear .. 0.24 hazy. v1 VISUAL curve
## (drives the flash lights in explosion.gd; kept unchanged). Physics: transmittance_hob() / _vis().
static func transmittance(d_m: float, humidity: float = 0.5) -> float:
	var k := lerpf(0.14, 0.24, clampf(humidity, 0.0, 1.0))
	return exp(-k * pow(maxf(d_m, 0.0) / 1000.0, 0.44))


## Visibility (km) for the game's humidity slider: 100 km x 10^-h (0 -> 100 km exceptionally clear,
## 0.25 Nevada -> 56 km, 0.71 -> 19.3 km = G&D 'typical clear day', 1 -> 10 km hazy). UNVERIFIED map.
static func visibility_km(humidity: float) -> float:
	return 100.0 * pow(10.0, -clampf(humidity, 0.0, 1.0))


## Total (direct + scattered) transmittance along a slant range d (m) for visibility V (km), low
## bursts: exp(-1.45 D/V) (fit to G&D Fig 7.42, rms 4.5 %, R3 6.4; 1/V scaling UNVERIFIED).
static func transmittance_vis(d_m: float, vis_km: float = VIS_GD_KM) -> float:
	return exp(-1.45 * maxf(d_m, 0.0) / 1000.0 / maxf(vis_km, 0.1))


static func _layer_g(x: float) -> float:
	return 1.0 if x < 1e-6 else (1.0 - exp(-x)) / x


## Path-averaged density factor of a well-mixed haze layer of depth 1.1304 km with a 0.2 km exponential
## top, for a slant path from the ground up to height h_km: 1 inside the layer, (1.1304 + 0.2 (1 -
## e^-((h-1.1304)/0.2))) / h above it (C1-continuous at the top).
static func _mixed_layer_g(h_km: float) -> float:
	if h_km <= 1.1304:
		return 1.0
	return (1.1304 + 0.2 * (1.0 - exp(-(h_km - 1.1304) / 0.2))) / h_km


## Low-level extinction coefficient (1/km, 12-mile visibility) of transmittance_hob: 0.0617 + 0.0168.
const _TAU_K0 := 0.0785


## Transmittance to a target on the ground at ground range ground_m from a burst at height hob_m, typical
## clear day scaled by 19.31/V: tau = exp(-(19.31/V) D [0.0617 L(H) + 0.0168 g(H/4.5701)]), D slant range km,
## H burst height km, L = _mixed_layer_g (haze layer ~1.1 km deep), g(x) = (1 - e^-x)/x (exponential layer
## of scale height 4.57 km). Review cycle 1 refit, jointly to G&D Fig 7.98 (contours tau >= 0.1 at
## H >= 5 kft; below 5 kft the printed contours crowd into < 28 px and cannot be read) and to the
## transmittance implied by G&D Fig 7.42 (which G&D s7.99 says was computed from Fig 7.98 at H =
## 200 W^0.4 ft with the partition 0.35; tools/physics_fit_thermal.py): Fig 7.98 median 1.2 %, p90 3.7 %;
## Fig 7.42 rms 5.2 %.
## (Cycle 0 fitted two exponential layers to Fig 7.98 alone, which was 15-38 % too transparent for the
## 1-1.5 km bursts of Fig 7.42's 1-3 Mt lines.) High bursts see much clearer air (G&D s7.100: 'most
## attenuation occurs within a few thousand feet of the surface').
## UNVERIFIED: ground ranges beyond 370 kft (113 km, the edge of Fig 7.98) and the Earth's curvature (a
## straight path over a flat Earth; the curved path runs lower, through more haze). Estimated curvature
## factor on tau at the bunkers (tools/physics_bomb_table.gd): Tsar (4 km, 150 km) 0.66, Test 219 (3.75 km,
## 120 km) 0.80, RDS-37 (1.55 km, 60 km) 0.95, bursts inside the haze layer 1.00. A refit with curvature made
## Fig 7.98 worse (p90 3.7 % -> 5.2-7.4 %), so it is not applied.
static func transmittance_hob(ground_m: float, hob_m: float, vis_km: float = VIS_GD_KM) -> float:
	var h := maxf(hob_m, 0.0) / 1000.0
	var d := sqrt(ground_m * ground_m + hob_m * hob_m) / 1000.0
	var od := d * (0.0617 * _mixed_layer_g(h) + 0.0168 * _layer_g(h / 4.5701))
	return exp(-od * VIS_GD_KM / maxf(vis_km, 0.1))


## Effective thermal partition (fraction of the yield emitted as thermal radiation): 0.35 for air bursts
## below 15,000 ft (G&D Table 7.88), 0.18 for contact surface bursts (G&D s7.101), linear in the scaled
## height between: min(0.35, 0.18 + 0.00085 H_ft / W^1/3) (Table 7.101 max |e| 10 %). Below ground it
## falls to 0 by -20 ft/kt^1/3 (UNVERIFIED; buried bursts emit no thermal pulse).
static func thermal_partition(w_kt: float, hob_m: float) -> float:
	var hs_ft := hob_m / FT / _cbrt(w_kt)
	if hs_ft < -5.0:
		return 0.18 * clampf((hs_ft + 20.0) / 15.0, 0.0, 1.0)
	return minf(0.35, 0.18 + 0.00085 * maxf(hs_ft, 0.0))


## Thermal fluence (cal/cm^2) at slant distance d (m): Q = f W 10^12 tau / (4 pi d^2) (same meaning as
## v1). tau = transmittance_hob for the burst height G&D Fig 7.42 assumes, H = 200 W^0.4 ft (G&D s7.42 /
## s7.99), at visibility_km(humidity), so this slant-only form equals thermal_fluence_hob for that
## height: Fig 7.42 rms 5.2 % (0.1-25 mi; 7 kt-3 Mt). For a burst of known height use
## ExplosionProfile.thermal_fluence_at(r) / thermal_fluence_at() / thermal_fluence_hob().
## VALIDITY (review cycle 2, measured against thermal_fluence_at with the real HOB and partition): within
## 15 % for air bursts at 175-250 W^0.4 ft out to 45 km; at 150 W^0.4 ft +18 % (1-30 km) rising to +79 %
## at 113 km, at 300 W^0.4 ft -7 % at 10 km falling to -54 % at 113 km. Surface and near-surface bursts
## get partition 0.35 instead of 0.18-0.2 and the clear 200 W^0.4 ft path; buried and underwater bursts
## get a pulse they do not have; HE bombs too. At the bunker (rec_km, humidity 0.35) this form over the
## profile helper is: Castle Bravo 9.72, Ivy Mike 6.79, B83 2.03, Davy Crockett 1.85, Trinity 1.67,
## Tsar 1.24, Ivy King 1.05, Little Boy 0.99, B61 1.00, Grable 1.00, Test 219 0.89, RDS-37 0.77 (Baker,
## Sedan: 0.76 and 1.34 cal/cm2 instead of 0). The scorch radii of explosion.gd's _fluence_radius come
## out 28-53 % too large for the surface bursts: 35 cal/cm2 Bravo 27.1 vs 18.2 km, Mike 22.9 vs 15.8,
## B83 8.5 vs 6.3, Trinity 1.27 vs 0.99 km; 10 cal/cm2 Bravo 43.8 vs 28.6 km (tools/physics_bomb_table.gd). (Cycle 0 used
## transmittance_vis, the ground-level exponential, which at the long ranges of high-yield bursts
## underestimated the fluence by orders of magnitude: 150 km from Tsar 0.047 of the HOB value.)
## Callers still on this form (other workstreams; migrate to thermal_fluence_at with the real HOB):
## scripts/fx/explosion.gd (~:58, ~:901), scripts/ui/terminal_menu.gd (~:376-402),
## scripts/world/range_objects.gd (~:544).
static func thermal_fluence(w_kt: float, d: float, humidity := 0.5, fraction := 0.35) -> float:
	var dd := maxf(d, 1.0)
	var h := minf(200.0 * pow(maxf(w_kt, 1e-9), 0.4) * FT, dd)
	var ground := sqrt(maxf(dd * dd - h * h, 0.0))
	var dcm := dd * 100.0
	return fraction * w_kt * 1e12 * transmittance_hob(ground, h, visibility_km(humidity)) / (4.0 * PI * dcm * dcm)


## Radiant exposure (cal/cm^2) at slant range slant_m from a burst at hob_m (G&D eq. 7.96.2 with the
## partition of thermal_partition() and the transmittance of Fig 7.98). env_factor: x1.5 for a cloud
## layer above the burst or snow on the ground, x2.25 for both (G&D s7.100).
static func thermal_fluence_hob(w_kt: float, slant_m: float, hob_m: float, vis_km: float = VIS_GD_KM, env_factor := 1.0) -> float:
	var h := maxf(hob_m, 0.0)
	var d := maxf(slant_m, maxf(h, 1.0))
	var ground := sqrt(maxf(d * d - h * h, 0.0))
	var dcm := d * 100.0
	return thermal_partition(w_kt, hob_m) * w_kt * 1e12 * transmittance_hob(ground, h, vis_km) * env_factor / (4.0 * PI * dcm * dcm)


## Radiant exposure (cal/cm^2) at ground range ground_m for the game's humidity slider (target on the
## ground, burst at hob_m; target height ignored).
static func thermal_fluence_at(w_kt: float, ground_m: float, hob_m: float, humidity := 0.35, env_factor := 1.0) -> float:
	var h := maxf(hob_m, 0.0)
	return thermal_fluence_hob(w_kt, sqrt(ground_m * ground_m + h * h), hob_m, visibility_km(humidity), env_factor)


## Burn ranges (m), clear air (NUKEMAP-consistent): R3 = 0.65 W^0.44, R2 = 0.79 W^0.44, R1 = 1.12 W^0.43 km.
static func burn_radius(w_kt: float, degree: int) -> float:
	match degree:
		1:
			return 1120.0 * pow(w_kt, 0.43)
		2:
			return 790.0 * pow(w_kt, 0.44)
		_:
			return 650.0 * pow(w_kt, 0.44)


## The IGNITION row of a material name (a G&D key or a v1 alias of IGNITION_ALIAS), or "" when the name is
## unknown (review cycle 3).
static func ignition_key(material: String) -> String:
	var key: String = IGNITION_ALIAS.get(material, material)
	return key if IGNITION.has(key) else ""


static var _ign_warned := {}


## Ignition / damage threshold (cal/cm^2) of a material for yield W (G&D Tables 7.35 / 7.40, all rows,
## see IGNITION; v1 names via IGNITION_ALIAS). Linear in ln W between the 35 kt, 1.4 Mt and 20 Mt
## columns; below 35 kt the 35 kt -> 1.4 Mt slope is extended (shorter pulses need less energy),
## floored at 0.7 x the 35 kt value (UNVERIFIED); clamped above 20 Mt. Unknown names (ignition_key = ""):
## INF, so nothing ignites, with one push_warning per name (review cycle 3; v1/c2 silently used fine grass,
## which ignites at about half the energy of wood, so a typo in a material name lit the object early).
static func ignition_threshold(w_kt: float, material: String) -> float:
	var key := ignition_key(material)
	if key == "":
		_mx.lock()
		var first := not _ign_warned.has(material)
		if first:
			_ign_warned[material] = true
		_mx.unlock()
		if first:
			push_warning("BlastPhysics.ignition_threshold: unknown material '%s' (no IGNITION key or alias): never ignites" % material)
		return INF
	var v: Array = IGNITION[key]
	var a := float(v[0])
	var b := float(v[1])
	var c := float(v[2])
	var lw := log(maxf(w_kt, 1e-9))
	var l1 := log(35.0)
	var l2 := log(1400.0)
	var l3 := log(20000.0)
	if w_kt <= 1400.0:
		return maxf(a + (b - a) * (lw - l1) / (l2 - l1), 0.7 * a)
	return b + (c - b) * minf(lw - l2, l3 - l2) / (l3 - l2)


## Every material key accepted by ignition_threshold() (G&D rows; the v1 aliases also work).
static func ignition_materials() -> Array:
	return IGNITION.keys()


## Radiant exposure over the ignition threshold of a material at ground range ground_m (>= 1 ignites).
static func ignition_ratio(w_kt: float, ground_m: float, hob_m: float, material: String, humidity := 0.35) -> float:
	return thermal_fluence_at(w_kt, ground_m, hob_m, humidity) / maxf(ignition_threshold(w_kt, material), 1e-6)


## Peak thermal power Pmax = 3.18 W^0.56 kt/s (G&D eq. 7.85.2).
static func peak_thermal_power_w(w_kt: float) -> float:
	return 3.18 * pow(w_kt, 0.56) * KT_J


## Irradiance of the flash at the observer in multiples of the noon sun (1000 W/m^2).
## 1 Mt at 10 km peaks at ~300x (research A4.4). Uses the v1 visual transmittance.
static func flash_illuminance(w_kt: float, t: float, d: float, humidity := 0.5) -> float:
	var p := thermal_power(w_kt, t)
	return peak_thermal_power_w(w_kt) * p * transmittance(d, humidity) / (4.0 * PI * maxf(d * d, 1.0)) / 1000.0


# ---------------------------------------------------------------- v2: damage (R3 item 7, data/damage_v2.json)

## Damage range (m) of a drag-sensitive target of G&D Fig 5.146 (item 1-13; see DRAG_ITEMS and
## data/damage_v2.json) for severe (true) or moderate (false) damage at the optimum burst height;
## surface bursts x3/4 for items 1-8, x1/2 for items 9-10 (G&D Fig 5.146 notes; +-20 %).
static func drag_damage_range(item: int, severe: bool, w_kt: float, surface := false) -> float:
	var row: Array = DRAG_ITEMS.get(item, DRAG_ITEMS[3])
	var d1 := float(row[0] if severe else row[2])
	var n := float(row[1] if severe else row[3])
	var d := d1 * pow(maxf(w_kt, 1e-9), n) * FT
	if surface:
		if item <= 8:
			d *= 0.75
		elif item <= 10:
			d *= 0.5
	return d


static func _db() -> Dictionary:
	if _db_ready:
		return _damage_db
	_mx.lock()
	if not _db_ready:
		var db := {}
		var path := "res://data/damage_v2.json"
		if FileAccess.file_exists(path):
			var f := FileAccess.open(path, FileAccess.READ)
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				db = parsed
		if db.is_empty():
			db = {"targets": {}}
		_damage_db = db
		_db_ready = true
	_mx.unlock()
	return _damage_db


## The target classes of data/damage_v2.json (name -> definition).
static func damage_targets() -> Dictionary:
	return _db().get("targets", {})


## The highest peak overpressure (psi) that any burst height gives at ground range ground_m (inverse of
## optimum_radius; the 'optimum height of burst' value used by the G&D damage nomograms).
static func optimum_pressure(w_kt: float, ground_m: float) -> float:
	var x := maxf(ground_m, 1e-3) / _cbrt(w_kt)
	var n := _KNEE_LAST
	var dlp := 5.0 / float(n) * log(10.0)     # log-pressure step of the table
	if x >= _KNEE_R[0]:
		# beyond the table: continue with the end slope in log-log
		return 0.1 * pow(x / _KNEE_R[0], dlp / log(_KNEE_R[1] / _KNEE_R[0]))
	if x <= _KNEE_R[n]:
		return 1.0e4 * pow(x / _KNEE_R[n], dlp / log(_KNEE_R[n] / _KNEE_R[n - 1]))
	var lo := 0
	var hi := n
	while hi - lo > 1:
		var mid := (lo + hi) / 2
		if _KNEE_R[mid] > x:
			lo = mid
		else:
			hi = mid
	var f := log(x / _KNEE_R[lo]) / log(_KNEE_R[hi] / _KNEE_R[lo])
	return pow(10.0, -1.0 + 5.0 * (float(lo) + f) / float(n))


## Damage thresholds of a data/damage_v2.json class for yield W: [light, moderate, severe] in psi - peak
## overpressure for 'diffraction' classes, peak dynamic pressure for 'drag' classes; 0 = level not defined.
## Nomogram classes (G&D Figs 5.140 / 5.146, D = D1 W^n ft at the optimum height): the pressure that the
## optimum burst gives at D (optimum_pressure), q = dynamic_pressure(p) for drag classes. The yield
## scales of both nomograms end at 30 Mt (where the severe and moderate scales of Fig 5.140 meet), so
## the thresholds are held at their 30-Mt values above it; below 1 kt the power laws are extrapolated
## (UNVERIFIED, used for the HE bombs). Levels are kept ordered: light <= moderate <= severe.
const NOMOGRAM_W_MAX := 30000.0
static func damage_thresholds(target: String, w_kt: float) -> PackedFloat64Array:
	var out := PackedFloat64Array([0.0, 0.0, 0.0])
	var def: Dictionary = damage_targets().get(target, {})
	if def.is_empty():
		return out
	var drag := String(def.get("type", "diffraction")) == "drag"
	var lp := float(def.get("light_p_psi", 0.0))
	var lq := float(def.get("light_q_psi", 0.0))
	if drag:
		out[0] = lq if lq > 0.0 else (dynamic_pressure(lp) if lp > 0.0 else 0.0)
	else:
		out[0] = lp
	if def.has("p_psi"):
		var th: Array = def["p_psi"]
		out[1] = float(th[1])
		out[2] = float(th[2])
	elif def.has("nomogram_ft"):
		var nm: Dictionary = def["nomogram_ft"]
		var i := 1
		for lvl in ["moderate", "severe"]:
			var row: Array = nm[lvl]
			var wn := clampf(w_kt, 1e-9, NOMOGRAM_W_MAX)
			var d := float(row[0]) * pow(wn, float(row[1])) * FT
			var p := optimum_pressure(wn, d)
			out[i] = dynamic_pressure(p) if drag else p
			i += 1
	out[1] = maxf(out[1], out[0])
	out[2] = maxf(out[2], out[1])
	return out


## Overpressure ('crush') thresholds [light, moderate, severe] (psi) of a drag class of data/damage_v2.json
## for yield W (0 = level not defined; diffraction classes: all 0). Under an air burst the flow near
## ground zero is vertical, so the horizontal dynamic pressure that the G&D drag nomograms use is ~0
## there, while the overpressure crushes the target from above. damage_level takes the higher of the
## drag level and this overpressure level. Values: light = G&D light level (s5.90, 5.92, Table 5.149;
## crush_p_psi[0]); moderate/severe = max(crush_p_psi[i], p_RH(q_i(W))): crush_p_psi is the Mach-region
## overpressure whose Rankine-Hugoniot q equals the nomogram threshold of a 20 kt burst, p_RH(q_i(W)) the
## overpressure whose RH q is this yield's own threshold (damage_thresholds). So in the Mach region the
## crush level coincides with the drag level at every yield and bites only where the horizontal q -> 0
## under an air burst (review cycle 2: c1 used crush_p_psi at every yield, which put the drag-class
## radii of sub-20-kt surface bursts up to 1.9x beyond G&D Fig 5.146). UNVERIFIED rule (G&D gives no
## ground-zero criteria for drag targets), checked against G&D s5.89 (truck destroyed at 30 psi) and
## s5.92 (boxcars 2-7.5 psi). w_kt defaults to 20 kt (the crush_p_psi values themselves).
static func damage_crush_thresholds(target: String, w_kt := 20.0) -> PackedFloat64Array:
	var out := PackedFloat64Array([0.0, 0.0, 0.0])
	var def: Dictionary = damage_targets().get(target, {})
	var c: Array = def.get("crush_p_psi", [])
	if c.is_empty():
		return out
	var th := damage_thresholds(target, w_kt)
	for i in mini(c.size(), 3):
		out[i] = float(c[i])
		if i > 0 and th[i] > 0.0:
			out[i] = maxf(out[i], pressure_for_dynamic(th[i]))
	out[1] = maxf(out[1], out[0])
	out[2] = maxf(out[2], out[1])
	return out


## Peak overpressure (psi) whose Rankine-Hugoniot dynamic pressure is q (inverse of dynamic_pressure):
## p = (q + sqrt(q^2 + 70 P0 q)) / 5.
static func pressure_for_dynamic(q_psi: float) -> float:
	var q := maxf(q_psi, 0.0)
	return (q + sqrt(q * q + 70.0 * P0_PSI * q)) / 5.0


static func _level_of(v: float, th: PackedFloat64Array) -> int:
	var lvl := 0
	for i in 3:
		if th[i] > 0.0 and v >= th[i]:
			lvl = i + 1
	return lvl


## Damage level of a data/damage_v2.json class at ground range ground_m from a burst of yield W at
## hob_m: 0 none, 1 light, 2 moderate, 3 severe (G&D Tables 5.139a/b). Diffraction classes compare the
## peak overpressure on the ground (overpressure_at) with damage_thresholds(); drag classes take the
## higher of the drag level (peak horizontal dynamic pressure dynamic_pressure_ground; HE: dynamic_pressure
## of the HE overpressure) and the overpressure ('crush') level of damage_crush_thresholds().
## precursor_s (0..1): the precursor lowers the peak overpressure by 25 % s and raises q by (1 + 2 s)
## (G&D s3.82-3.84; magnitudes UNVERIFIED) - applied to every overpressure and q comparison.
static func damage_level(target: String, w_kt: float, ground_m: float, hob_m: float, precursor_s := 0.0, conventional := false) -> int:
	var def: Dictionary = damage_targets().get(target, {})
	if def.is_empty():
		return 0
	var s := clampf(precursor_s, 0.0, 1.0)
	var p := overpressure_at(w_kt, ground_m, hob_m, conventional) * (1.0 - 0.25 * s)
	if String(def.get("type", "diffraction")) != "drag":
		return _level_of(p, damage_thresholds(target, w_kt))
	var q := 0.0
	if conventional:
		q = dynamic_pressure(overpressure_at(w_kt, ground_m, hob_m, true))
	else:
		q = dynamic_pressure_ground(w_kt, ground_m, hob_m)
	q *= 1.0 + 2.0 * s
	return maxi(_level_of(q, damage_thresholds(target, w_kt)), _level_of(p, damage_crush_thresholds(target, w_kt)))


## Ground range (m) out to which a class of data/damage_v2.json reaches at least `level` (1..3) for a
## burst at hob_m (outermost crossing, 0 if never; no precursor). Diffraction: radius_for_pressure_at of
## the threshold; drag: the larger of the dynamic-pressure range (scan + bisection on
## dynamic_pressure_ground) and the overpressure range of the crush threshold.
## Cost: ~0.5 ms (radius_for_pressure_hob, 104 evaluations of overpressure_hob): call once per class and
## yield (e.g. on detonation) and cache, never per object per frame.
static func damage_radius(target: String, level: int, w_kt: float, hob_m: float, conventional := false) -> float:
	var th := damage_thresholds(target, w_kt)
	var lv := clampi(level, 1, 3) - 1
	var def: Dictionary = damage_targets().get(target, {})
	if String(def.get("type", "diffraction")) != "drag":
		if th[lv] <= 0.0:
			return 0.0
		return radius_for_pressure_at(w_kt, th[lv], hob_m, conventional)
	var r_crush := 0.0
	var crush := damage_crush_thresholds(target, w_kt)
	if crush[lv] > 0.0:
		r_crush = radius_for_pressure_at(w_kt, crush[lv], hob_m, conventional)
	if th[lv] <= 0.0:
		return r_crush
	# drag: q falls monotonically beyond the regular-reflection zone; scan inward, then bisect
	var sc := _cbrt(w_kt)
	var r_hi := 1.0e6 * sc
	var prev := -1.0
	for i in 64:
		var r := r_hi * pow(0.5 * sc / r_hi, float(i) / 63.0)
		var q := dynamic_pressure(overpressure_at(w_kt, r, hob_m, true)) if conventional else dynamic_pressure_ground(w_kt, r, hob_m)
		if q >= th[lv]:
			if prev < 0.0:
				return maxf(r, r_crush)
			var lo := r
			var hi := prev
			for k in 40:
				var mid := sqrt(lo * hi)
				var qm := dynamic_pressure(overpressure_at(w_kt, mid, hob_m, true)) if conventional else dynamic_pressure_ground(w_kt, mid, hob_m)
				if qm >= th[lv]:
					lo = mid
				else:
					hi = mid
			return maxf(lo, r_crush)
		prev = r
	return r_crush


## True when the radiant exposure at ground range ground_m reaches the ignition threshold of a material.
static func ignites(w_kt: float, ground_m: float, hob_m: float, material: String, humidity := 0.35) -> bool:
	return ignition_ratio(w_kt, ground_m, hob_m, material, humidity) >= 1.0


# ---------------------------------------------------------------- v2: shielding (R3 item 8)

## Fraction of the open-ground radiant exposure received behind an opaque shield (wall, crest, trunk):
## half of the scattered part, max(0, 0.5 (tau - tau_dir)/tau), tau_dir = exp(-3.912 D/V) (Koschmieder)
## (G&D s7.18-7.19; R3 8; qualitative). Thermal line of sight itself is geometric (the range does it).
static func shadow_fraction(d_m: float, vis_km: float = VIS_GD_KM) -> float:
	var tau := transmittance_vis(d_m, vis_km)
	var tdir := exp(-3.912 * maxf(d_m, 0.0) / 1000.0 / maxf(vis_km, 0.1))
	return maxf(0.0, 0.5 * (tau - tdir) / maxf(tau, 1e-12))


## shadow_fraction for a burst of known height: tau from transmittance_hob, tau_dir = tau^(3.912/1.516)
## (the same altitude profile for the direct beam; 1.516/V = 19.31 _TAU_K0 / V, the low-level total
## extinction of the transmittance_hob fit).
static func shadow_fraction_hob(ground_m: float, hob_m: float, vis_km: float = VIS_GD_KM) -> float:
	var tau := transmittance_hob(ground_m, hob_m, vis_km)
	return maxf(0.0, 0.5 * (1.0 - pow(tau, 3.912 / (_TAU_K0 * VIS_GD_KM) - 1.0)))


## Peak-overpressure factor on terrain sloping toward (+deg) or away from (-deg) the burst:
## front 1 + (pr/p - 1) sin^2 theta (vertical wall -> normal reflection), back max(0.6, 1 - 0.5 sin|theta|)
## (G&D s3.35-3.37 give the signs; magnitudes UNVERIFIED, R3 8).
static func hill_factor(p_psi: float, slope_deg: float) -> float:
	var th := deg_to_rad(absf(slope_deg))
	if slope_deg >= 0.0:
		return 1.0 + (reflected_pressure(p_psi) / maxf(p_psi, 1e-9) - 1.0) * sin(th) * sin(th)
	return maxf(0.6, 1.0 - 0.5 * sin(th))


## Dynamic-pressure factor on a slope. Back slopes: hill_factor squared (q ~ p^2; >= 0.36; back slopes
## and the lee of mounds protect drag targets, G&D s3.37). Front slopes: hill_factor squared, capped at 2,
## fading back to 1 between 30 and 60 deg (on steep faces the flow stagnates: the overpressure there is
## the reflected pressure, which reflected_pressure_wall / hill_factor give, not a stronger wind).
## Magnitudes UNVERIFIED.
static func terrain_q_factor(p_psi: float, slope_deg: float) -> float:
	var f := hill_factor(p_psi, slope_deg)
	if slope_deg <= 0.0:
		return f * f
	return lerpf(minf(f * f, 2.0), 1.0, smoothstep(30.0, 60.0, slope_deg))


## Lee reduction factor (0..1) of the dynamic pressure at a distance dist_m downstream (on the side away
## from ground zero) of an obstacle of height h_m and cross-wind width width_m: near wake (x <= 2 L)
## u = 0.25 U, recovering as u/U = 1 - 0.75 exp(-(x - 2L)/(6L)), L = min(h, width); q ~ u^2.
## The blast flow behind the shock is quasi-steady for obstacles much smaller than c0 t+q (G&D s4.12),
## so the steady bluff-body wake shape is used. UNVERIFIED magnitudes (G&D s3.37 gives the sign:
## 'excavations and steep mounds protect movable objects against drag'); diffraction (overpressure)
## loading is NOT reduced (s3.36-3.37).
static func lee_q_factor(dist_m: float, h_m: float, width_m := 1.0e9) -> float:
	var l := maxf(minf(h_m, width_m), 0.01)
	var x := maxf(dist_m, 0.0)
	var u := 0.25 if x <= 2.0 * l else 1.0 - 0.75 * exp(-(x - 2.0 * l) / (6.0 * l))
	return clampf(u * u, 0.0, 1.0)


# ---------------------------------------------------------------- cloud

## Cloud top (m above ground). Dry (default): G&D Fig 2.16 fit (cloud_top_gd: land surface / low air
## bursts, continental US); humid = Miller 1963 (NUKEMAP) for Pacific / tropical sites, unchanged from
## v1. Measured per-bomb overrides live in the bomb profiles (all 20 bombs set cloud_top_m).
static func cloud_top(w_kt: float, humid := false) -> float:
	if not humid:
		return cloud_top_gd(w_kt)
	var h := 0.0
	if w_kt <= 1.0:
		h = 2440.0 * pow(maxf(w_kt, 1e-6), 0.3)
	elif w_kt <= 1000.0:
		var hc := 2010.0 * pow(w_kt, 0.445) if w_kt <= 28.0 else 5120.0 * pow(w_kt, 0.164)
		h = hc + 427.0 * pow(w_kt, 0.431)
	else:
		h = 24300.0 * pow(w_kt / 1000.0, 0.2)
	return h


## Stabilised cloud-top height (m), G&D Fig 2.16: log10 H[kft] = 0.9171 + 0.3869 L - 0.02917 L^2,
## L = log10 W, 1 kt - 28 Mt (all 87 digitised points within 7.5 %); below 1 kt H(1 kt) W^0.387
## (UNVERIFIED). The flattening at 20-100 kt is the tropopause (G&D s2.16).
static func cloud_top_gd(w_kt: float) -> float:
	var w := maxf(w_kt, 1e-9)
	if w < 1.0:
		return pow(10.0, 0.9171) * 1000.0 * FT * pow(w, 0.3869)
	var l := log(minf(w, 28000.0)) / log(10.0)
	var h := pow(10.0, 0.9171 + 0.3869 * l - 0.02917 * l * l) * 1000.0 * FT
	if w > 28000.0:
		h *= pow(w / 28000.0, 0.21)
	return h


## Tropopause height (m) by latitude: 7.6 km + 9.2 km cos^2(lat) (G&D s2.14 footnote: 25,000 ft near the
## poles to 55,000 ft at the equator; the cos^2 shape between is UNVERIFIED).
static func tropopause_height(latitude_deg: float) -> float:
	var c := cos(deg_to_rad(latitude_deg))
	return 7620.0 + 9150.0 * c * c


## Cap radius at ~10 min: a = 0.713 km W^0.431 (Miller, DELFIC-checked), sub-kt continuation.
static func cloud_cap_radius(w_kt: float) -> float:
	return 713.0 * pow(maxf(w_kt, 1e-6), 0.431)


## Rise time constant tau_r = 121 s (W/1 Mt)^0.1 clamped to [45, 185] s: H(t) = H_top tanh(t/tau_r)
## fits G&D Table 2.12 (1 Mt: 2 mi at 0.3 min ... 12 mi at 3.8 min) within 9 % (R3 9.2; v1 was 165 s,
## -33 % at 18 s). The yield exponent 0.1 is UNVERIFIED (only 1 Mt data).
static func cloud_rise_tau(w_kt: float) -> float:
	return clampf(121.0 * pow(maxf(w_kt, 1e-6) / 1000.0, 0.1), 45.0, 185.0)


## Normalised cloud-top rise z/H: tanh(t / tau_r).
static func cloud_rise_fraction(t: float, w_kt: float) -> float:
	return tanh(maxf(t, 0.0) / cloud_rise_tau(w_kt))


## Stabilisation time: 5 tau_r (~10 min at 1 Mt, G&D s2.15 'about 10 minutes'; v1 3 tau_r).
static func cloud_stabilization_time(w_kt: float) -> float:
	return 5.0 * cloud_rise_tau(w_kt)


## Stem radius: a clamp(0.5 - 0.2 log10(W/20), 0.1, 0.5).
static func stem_radius(w_kt: float) -> float:
	return cloud_cap_radius(w_kt) * clampf(0.5 - 0.2 * log(maxf(w_kt, 1e-6) / 20.0) / log(10.0), 0.1, 0.5)


## Height of burst below which the fireball raises a heavy dust stem: 55 m W^0.4 (+-30%).
static func dust_height_threshold(w_kt: float) -> float:
	return 55.0 * pow(w_kt, 0.4)


## Base surge outer radius (m) at time t: R = 204.3 m k (sqrt(t - t0 + t1) - sqrt(t1)), k = (W/23)^0.3,
## t0 = 11 s (W/23)^0.15 (formation), t1 = 2 s (W/23)^0.15 (finite initial speed, 72 m/s k / (W/23)^0.075).
## BAKER (23 kt, underwater, G&D s2.73): 2816 m at 4 min ('nearly 3 1/2 miles across'), 31 m/s at 20 s
## ('more than a mile a minute'). Yield scaling UNVERIFIED; land surface bursts (dust surge): half the
## radius (UNVERIFIED). 0 before formation.
static func base_surge_radius(w_kt: float, t: float, land := false) -> float:
	var ws := maxf(w_kt, 1e-6) / 23.0
	var k := pow(ws, 0.3)
	var t0 := 11.0 * pow(ws, 0.15)
	var t1 := 2.0 * pow(ws, 0.15)
	if t <= t0:
		return 0.0
	return 204.3 * k * (sqrt(t - t0 + t1) - sqrt(t1)) * (0.5 if land else 1.0)


## Base surge height (m): rises from 0 to 274 m over the first 4 s (W/23)^0.15 after formation, then
## 274 m -> 549 m linearly until 240 s (W/23)^0.15 for BAKER (G&D s2.73: 'rapidly attained a height of
## 900 feet' ... 1,800 ft at 4 min), x (W/23)^0.3 (UNVERIFIED shape and scaling).
static func base_surge_height(w_kt: float, t: float, land := false) -> float:
	var ws := maxf(w_kt, 1e-6) / 23.0
	var k := pow(ws, 0.3)
	var t0 := 11.0 * pow(ws, 0.15)
	if t <= t0:
		return 0.0
	var tt := 240.0 * pow(ws, 0.15)
	var rise := smoothstep(0.0, 1.0, (t - t0) / (4.0 * pow(ws, 0.15)))
	return lerpf(274.0, 549.0, clampf((t - t0) / maxf(tt - t0, 1.0), 0.0, 1.0)) * rise * k * (0.5 if land else 1.0)


## Base surge outward speed (m/s): dR/dt = 102.15 m k / sqrt(t - t0 + t1) (31 m/s at 20 s for BAKER,
## G&D 'more than a mile a minute'; 72 m/s at formation).
static func base_surge_speed(w_kt: float, t: float, land := false) -> float:
	var ws := maxf(w_kt, 1e-6) / 23.0
	var k := pow(ws, 0.3)
	var t0 := 11.0 * pow(ws, 0.15)
	var t1 := 2.0 * pow(ws, 0.15)
	if t <= t0:
		return 0.0
	return 0.5 * 204.3 * k / sqrt(t - t0 + t1) * (0.5 if land else 1.0)


# ---------------------------------------------------------------- craters, conventional

## Dry-soil contact-burst crater radius: R = 18.3 m W^0.3 (G&D Fig 6.72a: 61 ft at 1 kt).
static func crater_radius_nuclear(w_kt: float) -> float:
	return 18.3 * pow(w_kt, 0.3)


## Dry-soil contact-burst crater depth: D = 8.53 m W^0.3 (G&D Fig 6.72b: 28 ft at 1 kt; v1 9.1 m).
static func crater_depth_nuclear(w_kt: float) -> float:
	return 8.53 * pow(w_kt, 0.3)


## Contact-burst crater radius / depth (ft, 1 kt) by medium (G&D Figs 6.72a,b).
const CRATER_MEDIA := {
	"wet_soil": [82.0, 31.0], "dry_soil": [61.0, 28.0], "wet_rock": [58.0, 28.0], "dry_rock": [49.0, 22.0],
}


## Apparent crater radius (m) of a near-surface nuclear burst: R1 W^0.3 exp(-h_s / 15 ft), h_s = HOB_ft /
## W^0.3 (G&D Fig 6.72a: 16 ft at 20 ft above ground for 1 kt; s2.21: no appreciable crater for 1 Mt
## above ~450 ft). Bursts below ground use the contact value (deeper bursts: the bomb profiles).
static func crater_radius_hob(w_kt: float, hob_m: float, medium := "dry_soil") -> float:
	var row: Array = CRATER_MEDIA.get(medium, CRATER_MEDIA["dry_soil"])
	var hs := maxf(hob_m, 0.0) / FT / pow(maxf(w_kt, 1e-9), 0.3)
	return float(row[0]) * FT * pow(maxf(w_kt, 1e-9), 0.3) * exp(-hs / 15.0)


## Apparent crater depth (m), same height reduction as the radius (UNVERIFIED for the depth).
static func crater_depth_hob(w_kt: float, hob_m: float, medium := "dry_soil") -> float:
	var row: Array = CRATER_MEDIA.get(medium, CRATER_MEDIA["dry_soil"])
	var hs := maxf(hob_m, 0.0) / FT / pow(maxf(w_kt, 1e-9), 0.3)
	return float(row[1]) * FT * pow(maxf(w_kt, 1e-9), 0.3) * exp(-hs / 15.0)


## Crater lip and ejecta geometry for an apparent radius R and depth D (G&D s6.71-6.75): lip crest at
## 1.25 R, apparent lip height 0.25 D, continuous ejecta to 2.5 R (G&D 'two to three times'), ejecta
## mass ~55 % of the apparent crater mass.
static func crater_geometry(radius_m: float, depth_m: float) -> Dictionary:
	return {"lip_r": 1.25 * radius_m, "lip_h": 0.25 * depth_m, "ejecta_r": 2.5 * radius_m, "ejecta_mass_frac": 0.55}


static func crater_diameter_conventional(w_t: float) -> float:
	return 9.5 * pow(w_t, 1.0 / 3.0)


static func conventional_fireball_radius(charge_kg: float) -> float:
	return 1.0 * pow(charge_kg, 1.0 / 3.0)


static func conventional_fireball_duration(charge_kg: float) -> float:
	return 0.04 * pow(charge_kg, 1.0 / 3.0)


static func thermobaric_cloud_diameter(fuel_kg: float) -> float:
	return 5.8 * pow(fuel_kg, 1.0 / 3.0)


static func thermobaric_duration(fuel_kg: float) -> float:
	return 0.45 * pow(fuel_kg, 1.0 / 3.0)


## Wilson cloud (G&D 2.48-2.50, game model): appears at (W/20)^(1/3) s, lasts 1.5 (W/20)^(1/3) s.
static func wilson_time(w_kt: float) -> float:
	return pow(maxf(w_kt, 1e-6) / 20.0, 1.0 / 3.0)


static func wilson_duration(w_kt: float) -> float:
	return 1.5 * pow(maxf(w_kt, 1e-6) / 20.0, 1.0 / 3.0)


static func wilson_radius(w_kt: float) -> float:
	return 0.85 * shock_radius(w_kt, wilson_time(w_kt))


# ---------------------------------------------------------------- v2: Earth curvature (R3 9.6)

## Effective Earth radius for visible light: R / (1 - k), k = 0.13 (R_eff = 7.32e6 m; UNVERIFIED k).
static func earth_radius_eff(k := REFRACTION_K) -> float:
	return EARTH_R / (1.0 - k)


## Drop of the Earth's surface below the tangent plane at distance d (m): d^2 / (2 R_eff).
static func curvature_drop(d_m: float, k := REFRACTION_K) -> float:
	return d_m * d_m / (2.0 * earth_radius_eff(k))


## Height (m) hidden below the horizon at distance d for an eye at height eye_h above the ground:
## (d - d_h)^2 / (2 R_eff) beyond the horizon distance d_h = sqrt(2 R_eff eye_h), else 0.
static func hidden_height(d_m: float, eye_h_m: float, k := REFRACTION_K) -> float:
	var re := earth_radius_eff(k)
	var dh := sqrt(2.0 * re * maxf(eye_h_m, 0.0))
	if d_m <= dh:
		return 0.0
	return (d_m - dh) * (d_m - dh) / (2.0 * re)


# ---------------------------------------------------------------- helpers

static func _interp_lin(x: float, xs: Array, ys: Array) -> float:
	if x <= xs[0]:
		return ys[0]
	for i in range(1, xs.size()):
		if x <= xs[i]:
			var t: float = (x - xs[i - 1]) / (xs[i] - xs[i - 1])
			return lerpf(ys[i - 1], ys[i], t)
	return ys[ys.size() - 1]


static func _interp_log(x: float, xs: Array, ys: Array) -> float:
	var lx := log(maxf(x, 1e-12))
	if x <= xs[0]:
		return ys[0]
	for i in range(1, xs.size()):
		if x <= xs[i]:
			var t: float = (lx - log(xs[i - 1])) / (log(xs[i]) - log(xs[i - 1]))
			return lerpf(ys[i - 1], ys[i], t)
	return ys[ys.size() - 1]


static func is_finite_num(v: float) -> bool:
	return not (is_nan(v) or is_inf(v))

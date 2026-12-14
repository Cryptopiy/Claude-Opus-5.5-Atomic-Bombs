extends RefCounted
## Range v2 thermal thresholds: radiant exposures (cal/cm2) for the responses of materials to the
## thermal pulse, from Glasstone & Dolan 1977, Table 7.35 (fabrics) and Table 7.40 (other materials),
## "low air bursts" columns 35 kt / 1.4 Mt / 20 Mt, interpolated log-log in the yield. Static, plain
## data: safe on the layout worker thread.
##
## Below 35 kt the table has no column. The pulse is shorter there, so the same effect needs less
## energy (G&D 7.30); the 35 kt -> 1.4 Mt slope is extrapolated downward, but never below FLOOR x the
## 35 kt value (the steepest slopes would otherwise halve the thresholds for 1 kt). Decision D-RV2-T1.
##
## Values (35 kt, 1.4 Mt, 20 Mt) and the table rows they come from:
##   drapery      9, 22, 28   rayon-acetate drapery, wine (T 7.35): curtains behind the windows
##   shade        7, 13, 19   cotton muslin window shade, green (T 7.35)
##   cotton      12, 18, 28   canvas, olive drab (T 7.35): upholstery, tarpaulins, flags
##   newspaper    4,  6, 11   newspaper, shredded (T 7.40)
##   grass        5,  8, 10   fine grass, cheat (T 7.40): dry grass
##   leaves       4,  6,  8   deciduous leaves, beech (T 7.40): dry brush, dead leaf skirts
##   needles     10, 16, 21   pine needles, brown, ponderosa (T 7.40): conifer crowns
##   punk         4,  6,  8   dry rotted wood punk, fir (T 7.40): weathered fence boards, stumps
##   plywood      9, 16, 20   plywood, douglas fir, "flaming during exposure" (T 7.40): facades smoke
##   wood        10, 15, 20   visible charring of unpainted pine / fir (G&D 7.38: 10-15 cal/cm2)
##   rubber      10, 20, 25   rubber, black (T 7.40): tyres
##   roofing     20, 30, 77   roll roofing, smooth surface (T 7.40; no 35 kt value: 20 is an estimate)
##   blister     15, 30, 40   aluminium aircraft skin with white paint, "blisters" (T 7.40)
##   sand        11, 19, 35   siliceous sand, "explodes (popcorning)" (T 7.40)

const W_COLS := [35.0, 1400.0, 20000.0]
const FLOOR := 0.7
const TABLE := {
	"drapery": [9.0, 22.0, 28.0], "shade": [7.0, 13.0, 19.0], "cotton": [12.0, 18.0, 28.0],
	"newspaper": [4.0, 6.0, 11.0], "grass": [5.0, 8.0, 10.0], "leaves": [4.0, 6.0, 8.0],
	"needles": [10.0, 16.0, 21.0], "punk": [4.0, 6.0, 8.0], "plywood": [9.0, 16.0, 20.0],
	"wood": [10.0, 15.0, 20.0], "rubber": [10.0, 20.0, 25.0], "roofing": [20.0, 30.0, 77.0],
	"blister": [15.0, 30.0, 40.0], "sand": [11.0, 19.0, 35.0],
}

## Thermal behaviour per family: which material ignites (and so starts the object's fire), the
## facade smoke material, whether the surfaces blister, and the fire class the shader uses
## (range_v2_body.gdshaderinc FC_*): 1 building (curtains first, fire spreads to the walls),
## 2 vehicle (upholstery / tyres, then the body burns), 3 vegetation (flash fire, burns out),
## 4 wooden structure (smoulders, flames later), 5 fuel (ruptured tanks / pumps burn hard).
## smoke_k scales the facade-smoke onset (painted white houses smoke later than raw wood);
## blast_fire: probability that a destroyed object catches fire from the blast (stoves, fuel,
## shorted wiring), deterministic per instance seed.
const FAMILY := {
	"frame_house": {"ignite": "drapery", "smoke": "plywood", "smoke_k": 1.0, "blister": true, "fire": 1, "blast_fire": 0.45},
	"ranch_house": {"ignite": "drapery", "smoke": "plywood", "smoke_k": 1.0, "blister": true, "fire": 1, "blast_fire": 0.45},
	"brick_house": {"ignite": "drapery", "smoke": "roofing", "smoke_k": 1.0, "blister": true, "fire": 1, "blast_fire": 0.35},
	"block_house": {"ignite": "drapery", "smoke": "roofing", "smoke_k": 1.0, "blister": true, "fire": 1, "blast_fire": 0.25},
	"precast_house": {"ignite": "drapery", "smoke": "roofing", "smoke_k": 1.1, "blister": true, "fire": 1, "blast_fire": 0.25},
	"motel": {"ignite": "drapery", "smoke": "plywood", "smoke_k": 1.0, "blister": true, "fire": 1, "blast_fire": 0.4},
	"gas_station": {"ignite": "drapery", "smoke": "plywood", "smoke_k": 1.0, "blister": true, "fire": 5, "blast_fire": 0.85},
	"utility_building": {"ignite": "", "smoke": "blister", "smoke_k": 1.4, "blister": true, "fire": 4, "blast_fire": 0.1},
	"shelter": {"ignite": "", "smoke": "", "smoke_k": 1.0, "blister": false, "fire": 0, "blast_fire": 0.0},
	"soviet_brick": {"ignite": "drapery", "smoke": "roofing", "smoke_k": 1.0, "blister": true, "fire": 1, "blast_fire": 0.35},
	"rc_frame": {"ignite": "drapery", "smoke": "roofing", "smoke_k": 1.3, "blister": true, "fire": 1, "blast_fire": 0.2},
	"gusak": {"ignite": "", "smoke": "", "smoke_k": 1.0, "blister": true, "fire": 0, "blast_fire": 0.0},
	"factory": {"ignite": "drapery", "smoke": "roofing", "smoke_k": 1.2, "blister": true, "fire": 1, "blast_fire": 0.35},
	"grain_elevator": {"ignite": "", "smoke": "", "smoke_k": 1.0, "blister": true, "fire": 4, "blast_fire": 0.15},
	"hangar": {"ignite": "", "smoke": "blister", "smoke_k": 1.4, "blister": true, "fire": 4, "blast_fire": 0.15},
	"water_tower": {"ignite": "", "smoke": "blister", "smoke_k": 1.5, "blister": true, "fire": 0, "blast_fire": 0.0},
	"shot_tower": {"ignite": "", "smoke": "blister", "smoke_k": 1.5, "blister": true, "fire": 0, "blast_fire": 0.0},
	"camera_tower": {"ignite": "punk", "smoke": "plywood", "smoke_k": 1.0, "blister": false, "fire": 4, "blast_fire": 0.1},
	"instrument_station": {"ignite": "", "smoke": "", "smoke_k": 1.0, "blister": true, "fire": 0, "blast_fire": 0.0},
	"bunker": {"ignite": "", "smoke": "", "smoke_k": 1.0, "blister": false, "fire": 0, "blast_fire": 0.0},
	"pol_tank": {"ignite": "", "smoke": "blister", "smoke_k": 1.3, "blister": true, "fire": 5, "blast_fire": 0.75},
	"lpg_tank": {"ignite": "", "smoke": "", "smoke_k": 1.0, "blister": true, "fire": 5, "blast_fire": 0.6},
	"truss_bridge": {"ignite": "", "smoke": "blister", "smoke_k": 1.2, "blister": true, "fire": 0, "blast_fire": 0.0},
	"concrete_bridge": {"ignite": "", "smoke": "", "smoke_k": 1.0, "blister": false, "fire": 0, "blast_fire": 0.0},
	"utility_pole": {"ignite": "punk", "smoke": "plywood", "smoke_k": 1.3, "blister": false, "fire": 4, "blast_fire": 0.0},
	"street_lamp": {"ignite": "", "smoke": "", "smoke_k": 1.0, "blister": true, "fire": 0, "blast_fire": 0.0},
	"picket_fence": {"ignite": "punk", "smoke": "plywood", "smoke_k": 1.0, "blister": true, "fire": 4, "blast_fire": 0.0},
	"chainlink_fence": {"ignite": "", "smoke": "", "smoke_k": 1.0, "blister": false, "fire": 0, "blast_fire": 0.0},
	"mailbox": {"ignite": "", "smoke": "", "smoke_k": 1.0, "blister": true, "fire": 0, "blast_fire": 0.0},
	"road_sign": {"ignite": "", "smoke": "", "smoke_k": 1.0, "blister": true, "fire": 0, "blast_fire": 0.0},
	"street": {"ignite": "", "smoke": "", "smoke_k": 1.0, "blister": false, "fire": 0, "blast_fire": 0.0},
	"mannequin": {"ignite": "cotton", "smoke": "cotton", "smoke_k": 1.0, "blister": false, "fire": 4, "blast_fire": 0.0},
	"flagpole": {"ignite": "cotton", "smoke": "", "smoke_k": 1.0, "blister": false, "fire": 3, "blast_fire": 0.0},
	"car_us": {"ignite": "cotton", "smoke": "blister", "smoke_k": 1.0, "blister": true, "fire": 2, "blast_fire": 0.3},
	"car_gaz_m20": {"ignite": "cotton", "smoke": "blister", "smoke_k": 1.0, "blister": true, "fire": 2, "blast_fire": 0.3},
	"truck_ford_f100": {"ignite": "cotton", "smoke": "blister", "smoke_k": 1.0, "blister": true, "fire": 2, "blast_fire": 0.35},
	"truck_utility_us": {"ignite": "cotton", "smoke": "blister", "smoke_k": 1.0, "blister": true, "fire": 2, "blast_fire": 0.35},
	"truck_fire_us": {"ignite": "cotton", "smoke": "blister", "smoke_k": 1.0, "blister": true, "fire": 2, "blast_fire": 0.35},
	"truck_gaz51": {"ignite": "cotton", "smoke": "plywood", "smoke_k": 1.0, "blister": true, "fire": 2, "blast_fire": 0.35},
	"truck_zis150": {"ignite": "cotton", "smoke": "plywood", "smoke_k": 1.0, "blister": true, "fire": 2, "blast_fire": 0.35},
	"tank_t34": {"ignite": "", "smoke": "blister", "smoke_k": 1.6, "blister": true, "fire": 2, "blast_fire": 0.15},
	"tank_t54": {"ignite": "", "smoke": "blister", "smoke_k": 1.6, "blister": true, "fire": 2, "blast_fire": 0.15},
	"apc_btr152": {"ignite": "rubber", "smoke": "blister", "smoke_k": 1.3, "blister": true, "fire": 2, "blast_fire": 0.25},
	"howitzer_m30": {"ignite": "rubber", "smoke": "blister", "smoke_k": 1.5, "blister": true, "fire": 0, "blast_fire": 0.0},
	"aircraft_tu4": {"ignite": "cotton", "smoke": "blister", "smoke_k": 0.9, "blister": true, "fire": 2, "blast_fire": 0.6},
	"aircraft_il28": {"ignite": "cotton", "smoke": "blister", "smoke_k": 0.9, "blister": true, "fire": 2, "blast_fire": 0.6},
	"aircraft_mig15": {"ignite": "cotton", "smoke": "blister", "smoke_k": 0.9, "blister": true, "fire": 2, "blast_fire": 0.6},
	"heli_mi4": {"ignite": "cotton", "smoke": "blister", "smoke_k": 0.9, "blister": true, "fire": 2, "blast_fire": 0.6},
	"loco_steam": {"ignite": "", "smoke": "blister", "smoke_k": 1.5, "blister": true, "fire": 0, "blast_fire": 0.0},
	"loco_tender": {"ignite": "", "smoke": "blister", "smoke_k": 1.5, "blister": true, "fire": 0, "blast_fire": 0.0},
	"rail_wagon": {"ignite": "punk", "smoke": "plywood", "smoke_k": 1.0, "blister": true, "fire": 4, "blast_fire": 0.2},
	"track_section": {"ignite": "", "smoke": "", "smoke_k": 1.0, "blister": false, "fire": 0, "blast_fire": 0.0},
	"pine": {"ignite": "needles", "smoke": "needles", "smoke_k": 0.6, "blister": false, "fire": 3, "blast_fire": 0.0},
	"juniper": {"ignite": "leaves", "smoke": "leaves", "smoke_k": 0.8, "blister": false, "fire": 3, "blast_fire": 0.0},
	"joshua_tree": {"ignite": "leaves", "smoke": "leaves", "smoke_k": 0.8, "blister": false, "fire": 3, "blast_fire": 0.0},
	"dry_grass": {"ignite": "grass", "smoke": "grass", "smoke_k": 1.0, "blister": false, "fire": 3, "blast_fire": 0.0},
	"desert_brush": {"ignite": "leaves", "smoke": "leaves", "smoke_k": 1.0, "blister": false, "fire": 3, "blast_fire": 0.0},
	"sagebrush": {"ignite": "leaves", "smoke": "leaves", "smoke_k": 1.0, "blister": false, "fire": 3, "blast_fire": 0.0},
	"tree_stump": {"ignite": "punk", "smoke": "", "smoke_k": 1.0, "blister": false, "fire": 4, "blast_fire": 0.0},
	"fallen_log": {"ignite": "punk", "smoke": "", "smoke_k": 1.0, "blister": false, "fire": 4, "blast_fire": 0.0},
}
const DEFAULT := {"ignite": "", "smoke": "", "smoke_k": 1.0, "blister": false, "fire": 0, "blast_fire": 0.0}


## Radiant exposure (cal/cm2) for `material` at a yield (kt); 0 for an unknown material.
static func threshold(material: String, w_kt: float) -> float:
	if not TABLE.has(material):
		return 0.0
	var v: Array = TABLE[material]
	var w := maxf(w_kt, 1e-6)
	if w >= W_COLS[0]:
		return _interp_log(minf(w, W_COLS[2]), v)
	# below 35 kt: the 35 kt -> 1.4 Mt slope extended, floored at FLOOR x the 35 kt value
	var slope := log(float(v[1]) / float(v[0])) / log(W_COLS[1] / W_COLS[0])
	return float(v[0]) * maxf(pow(w / W_COLS[0], slope), FLOOR)


static func family(fam: String) -> Dictionary:
	return FAMILY.get(fam, DEFAULT)


static func _interp_log(w: float, v: Array) -> float:
	var lw := log(w)
	for i in 2:
		var a := log(W_COLS[i])
		var b := log(W_COLS[i + 1])
		if lw <= b or i == 1:
			var f := clampf((lw - a) / (b - a), 0.0, 1.0)
			return exp(lerpf(log(float(v[i])), log(float(v[i + 1])), f))
	return float(v[2])

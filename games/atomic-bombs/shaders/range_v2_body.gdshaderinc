// Body of shaders/range_v2.gdshader (opaque) and shaders/range_v2_veg.gdshader (#define RV2_VEG:
// two-sided, alpha-tested vegetation cards, wind sway). Include once, after shader_type / render_mode.

#include "res://shaders/terrain_common.gdshaderinc"
#include "res://shaders/atmos.gdshaderinc"
#include "res://shaders/range_v2_common.gdshaderinc"

const int M_STATIC = 0;
const int M_GLASS = 1;
const int M_HINGE = 2;
const int M_FLY = 3;
const int M_ROOF = 4;
const int M_TOPPLE = 5;
const int F_DISH = 1;
const int F_OUTWARD = 2;
const int F_RACK = 4;
const int F_SHRINK = 8;

// roles (mesh.py ROLES)
const int R_BODY = 0;
const int R_GLASS = 1;
const int R_ROOF = 2;
const int R_WALL = 3;
const int R_LEAVES = 4;
const int R_TRUNK = 5;
const int R_WHEEL = 6;
const int R_FRAME = 7;
const int R_FOUND = 8;
const int R_CHIMNEY = 14;
const int R_STUMP = 15;
const int R_DOOR = 17;
const int R_WIRE = 22;
const int R_GROUND = 25;
const int R_METAL = 26;
const int R_TRIM = 27;
const int R_SHUTTER = 28;
const int R_SASH = 29;
const int R_INTERIOR = 30;
const int R_GUTTER = 31;
const int R_FLOOR = 32;
const int R_MASONRY = 34;
const int R_CONCRETE = 35;
const int R_LOUVRE = 36;
const int R_SHINGLE = 37;
const int R_WINDOW_L2 = 38;
const int R_CLOTH = 39;

// night-light kinds (rv2_catalog.gd NIGHT_*) and fire classes (rv2_thermal.gd FAMILY.fire)
const int NK_HOME = 1;
const int NK_WORKS = 2;
const int NK_LAMP_WARM = 3;
const int NK_LAMP_MERCURY = 4;
const int FC_BUILDING = 1;
const int FC_VEHICLE = 2;
const int FC_VEG = 3;
const int FC_WOOD = 4;
const int FC_FUEL = 5;
// share of lit buildings at night: the same numbers as rv2_fx.gd LIT_HOME / LIT_WORKS
const float LIT_HOME = 0.85;
const float LIT_WORKS = 0.6;
const float WIN_HOME = 0.8;      // share of the windows lit in a lit building
const float WIN_WORKS = 0.55;

global uniform float g_night;

uniform sampler2D parts : filter_nearest, repeat_disable;      // RGBA32F, 6 x n_parts
uniform sampler2D traj_lut : filter_nearest, repeat_disable;   // RGBA32F, NT x NK
uniform vec4 lut_meta = vec4(-4.0, 3.0, 3.0, 0.0);              // log10 K0, log10 K1, t'_end
uniform sampler2DArray albedo_arr : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_arr : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray orm_arr : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 layer_tile[48];
uniform float layer_metal[48];
uniform vec4 rack_p = vec4(2.9, 0.56, 0.2, 0.75);   // psi threshold, base height, angle at threshold / blow-away
uniform float rack_p_hi = 4.8;
uniform float flash_tint_gain = 1.0;
uniform float fire_gain = 1.0;
uniform float debug_lod = -1.0;                     // >= 0: tint by LOD (0 red, 1 green, 2 blue)
uniform float rv2_hidden = 0.0;                     // 1: the material set of a cleared layout (nothing drawn)
uniform float wire_px = 1.10;                       // diagonal of a square cable (px)
uniform float ambient_time = -1.0;                  // >= 0: frozen ambient wind clock (tests), else TIME
uniform int night_kind = 0;                         // NK_*: what lights up at night (glass of windows / lamps)
uniform int fire_cls = 0;                           // FC_*: how a fire develops (rv2_thermal.gd)
// thermal thresholds (cal/cm2, G&D tables 7.35 / 7.40 at this yield, rv2_thermal.gd): x facade smoke
// onset (foliage: the leaf / needle / grass threshold), y paint blisters, z visible charring of wood,
// w curtains (drapery) ignite
uniform vec4 th_mat = vec4(9.0, 15.0, 10.0, 9.0);
uniform float blister_on = 0.0;                     // 1: painted surfaces blister (G&D T 7.40)
uniform float wire_span = 0.0;                      // utility-pole span (m, local +X): wires sway in the wind
uniform vec3 amb_wind = vec3(0.8, 0.0, 0.6);        // ambient wind direction (world, horizontal)
// per variant (range_v2.gd _make_materials): x, y footprint half extents (m, object x / z), z rubble
// heap height (m; 0: the debris of this object does not heap: vehicles, plants, towers), w slide (m
// per psi of dynamic pressure: vehicles pushed along the ground)
uniform vec4 obj_box = vec4(5.0, 5.0, 0.0, 0.0);
uniform float obj_h = 5.0;                          // object height (m)
uniform float obj_crush = 0.0;                      // 1: soft-skinned vehicles: roof and burst side dish in
uniform bool cabin_glazing = false;                 // the near sedan uses a second pass for its panes
uniform float armour = 0.0;                         // 1: armoured vehicles (only small parts go below ~11 psi)
#ifdef RV2_VEG
global uniform vec4 g_ambient;
uniform sampler2DArray veg_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2DArray veg_normal : filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 sway = vec3(0.5, 0.05, 0.05);          // ambient wind: frequency (Hz), bend amplitude (m), flutter amplitude (m)
uniform float veg_height = 5.0;                     // plant height (m): blast-wind bend amplitude
#endif

varying vec3 v_tint;
varying flat int v_role;
varying flat int v_layer;
// (packed four to a varying: Forward+ allows 32 varyings, the built-ins take most of them)
varying vec4 v_pa;
varying vec4 v_pb;
varying vec4 v_pc;
varying vec4 v_pd;
#define v_face v_pa.x
#define v_char v_pa.y
#define v_burn v_pa.z
#define v_glass v_pa.w
#define v_seed v_pb.x
#define v_oblit v_pb.y
#define v_dust v_pb.z
#define v_win v_pb.w          // night light behind this pane (0..1)
#define v_inner v_pc.x        // fire behind this pane (curtains / upholstery burning)
#define v_blister v_pc.y      // paint blistered (0..1; lit faces only, in fragment)
#define v_free v_pc.w         // 1: a released piece of debris (dusty, charred where it burns)
#define v_ember v_pd.x        // embers allowed here (burning debris on the heap / burning wreck, 0..1)
#define v_hgt v_pd.y          // height above the local ground now (m)
#define v_pane v_pd.zw        // across both sashes. V bias is 1, or 5 with edge coordinates.
varying vec3 v_local;
varying vec2 v_uv;

// ------------------------------------------------------------------ trajectory LUT

// (X', V') = dimensionless distance and speed of a piece released at t' = 0 in the blast wind
// u_p f(t'); bilinear inside the table, analytic still-air tail after t'_end (traj_lut.eval_lut).
vec2 traj(float K, float tp) {
	ivec2 sz = textureSize(traj_lut, 0);
	float nk = float(sz.y);
	float nt = float(sz.x);
	float lk = (log(max(K, 1e-12)) * 0.4342945 - lut_meta.x) / (lut_meta.y - lut_meta.x) * (nk - 1.0);
	lk = clamp(lk, 0.0, nk - 1.0);
	float tc = clamp(tp, 0.0, lut_meta.z) / lut_meta.z * (nt - 1.0);
	int k0 = int(floor(lk));
	int k1 = min(k0 + 1, sz.y - 1);
	float fk = lk - float(k0);
	int t0 = int(floor(tc));
	int t1 = min(t0 + 1, sz.x - 1);
	float ft = tc - float(t0);
	vec2 a = mix(texelFetch(traj_lut, ivec2(t0, k0), 0).xy, texelFetch(traj_lut, ivec2(t1, k0), 0).xy, ft);
	vec2 b = mix(texelFetch(traj_lut, ivec2(t0, k1), 0).xy, texelFetch(traj_lut, ivec2(t1, k1), 0).xy, ft);
	vec2 r = mix(a, b, fk);
	if (tp > lut_meta.z) {
		float Kc = pow(10.0, lut_meta.x + lk / (nk - 1.0) * (lut_meta.y - lut_meta.x));
		float dt = tp - lut_meta.z;
		float av = abs(r.y);
		r.x += sign(r.y) * log(1.0 + Kc * av * dt) / Kc;
		r.y = r.y / (1.0 + Kc * av * dt);
	}
	return r;
}

// ------------------------------------------------------------------ motions

// Rigid rotation of a vertex (and its frame) about a point.
void rotate_about(inout vec3 v, inout vec3 n, inout vec3 tg, inout vec3 bn, vec3 c, mat3 R) {
	v = c + R * (v - c);
	n = R * n;
	tg = R * tg;
	bn = R * bn;
}

// Racking of a frame building: points at height y above the base move downwind by y sin(th) and
// drop to y cos(th) (walls across the push rotate about their sills, side walls shear).
void rack(inout vec3 v, inout vec3 n, inout vec3 tg, inout vec3 bn, float th, vec3 lpush, vec3 laxis, float base_y) {
	float y = v.y - base_y;
	if (y > 0.0) {
		v += lpush * (y * sin(th));
		v.y = base_y + y * cos(th);
		mat3 R = rot_axis(laxis, th);
		n = R * n;
		tg = R * tg;
		bn = R * bn;
	}
}

// Rubble heap over the footprint of a collapsed building (object space xz): a low rounded-box dome of
// obj_box.z metres over the footprint (half extents obj_box.xy; 0 outside it).
float heap_at(vec2 p) {
	if (obj_box.z <= 0.0) {
		return 0.0;
	}
	vec2 u = p / max(obj_box.xy, vec2(0.5));
	u *= u;
	float q = 1.0 - sqrt(u.x * u.x + u.y * u.y);
	return q > 0.0 ? obj_box.z * pow(q, 0.5) : 0.0;
}

// Slide distance (m) of the shaft of a rest pose: debris stops within ~2 s and at most 5 m.
float slide_of(float v_l, out float tau_s) {
	tau_s = min(0.12 + 0.005 * abs(v_l), 0.45);
	return sign(v_l) * min(abs(v_l) * tau_s, 5.0);
}

// One rigid piece on the drag trajectory (horizontal: LUT; vertical: launch speed + gravity), then
// sliding to rest; it tumbles into its rest pose (thinnest axis vertical) while airborne. All in
// object space with y = 0 at the instance origin; returns with the ground offset included.
// throw_k scales the throw (pieces that stay on the heap: ~0.1); `thin` (< 1) thins the piece along
// its rest axis while it is released (wall and roof slabs read as boards and sheathing, not as
// sandwich panels); `tilt` (rad) leans it at rest (pieces lying on the heap rest on each other).
void fly(inout vec3 v, inout vec3 n, inout vec3 tg, inout vec3 bn, vec3 pv, float t, float beta,
		vec3 dir, float vy0, vec3 kick, vec3 rax, float rang, float hh, float shrink, vec3 rnd,
		float up, float rho_s, float tp, float hfs, vec3 inst_o, mat3 m3, float base_g, float lift,
		float throw_k, float thin, float tilt, float shell) {
	float K = beta * rho_s * up * tp * 0.5;
	float L = up * tp * (0.15 + 0.85 * hfs) * throw_k;   // beneath an air burst the push is mostly downward
	const float G = 9.8;
	float y0 = pv.y + base_g + lift;
	float hr = hh * thin;
	// landing: first with the local ground, then with the ground (and the heap) at the estimated rest point
	float y1 = base_g + hr;
	float T = max((vy0 + sqrt(vy0 * vy0 + 2.0 * G * max(y0 - y1, 0.0))) / G, 0.05);
	vec2 XV = traj(K, T / tp);
	float tau_s;
	float x_end = XV.x * L + slide_of(XV.y * L / tp, tau_s);
	vec3 land_l = pv + dir * x_end + kick;
	vec3 land_w = inst_o + m3 * land_l;
	float g_land = rendered_ground(land_w.xz) - inst_o.y + shell * heap_at(land_l.xz);
	y1 = g_land + hr;
	T = max((vy0 + sqrt(vy0 * vy0 + 2.0 * G * max(y0 - y1, 0.0))) / G, 0.05);
	XV = traj(K, T / tp);
	float x_l = XV.x * L;
	float v_l = XV.y * L / tp;
	float sl = slide_of(v_l, tau_s);
	x_end = x_l + sl;
	float X;
	if (t < T) {
		X = traj(K, t / tp).x * L;
	} else {
		X = x_l + sl * (1.0 - exp(-(t - T) / tau_s));
	}
	float y = t < T ? y0 + vy0 * t - 0.5 * G * t * t : y1;
	vec3 P = pv + dir * X + kick * (1.0 - exp(-t / 0.35));
	// The estimate used for the time aloft includes the whole skid. On a
	// sloped roof pile the actual endpoint can be on the other side of a
	// ledge. Read the height at the current pivot and settle on that surface.
	vec3 W = inst_o + m3 * P;
	float deck = shell * heap_at(P.xz);
	float support = rendered_ground(W.xz) - inst_o.y + deck + hr;
	float rebound = max(t - T, 0.0);
	float bounce = min(0.19, 0.012 * abs(vy0 - G * T)) * abs(sin(13.9 * rebound)) * exp(-4.9 * rebound);
	y = mix(max(y, support), support + bounce, smoothstep(max(T - 0.09, 0.0), T, t));
	P.y = y;
	// tumble into the rest pose (flipped or not), with extra turns on long throws
	float f = sat(t / T);
	float flips = floor(rnd.x * 2.0) * PI;
	float turns = floor(rnd.y * clamp(abs(x_end) / 12.0, 0.0, 3.0)) * 2.0 * PI;
	float A = (rang + flips + turns) * ease_out2(f);
	float yaw = (rnd.z - 0.5) * 2.5 * sat(abs(x_end) / 6.0) * f + (rnd.z - 0.5) * 3.0 * (1.0 - throw_k) * f;
	mat3 R = rot_y(yaw) * rot_axis(rax, A);
	if (thin < 0.999) {
		// Loose floor boards roll through a second axis as they clear
		// the frame. The extra angle vanishes at both ends of the arc.
		float wobble = sin(PI*f) * (1.61*rnd.x-0.83) * sin(4.21*f+5.6*rnd.z);
		vec3 axis = normalize(vec3(rnd.z-0.5,0.21,rnd.y-0.5));
		R = rot_axis(axis,wobble) * R;
	}
	if (tilt > 0.0) {
		vec3 ta = normalize(vec3(rnd.y - 0.5, 0.0, rnd.x - 0.5) + vec3(1e-4, 0.0, 0.0));
		R = rot_axis(ta, tilt * ease_out2(f) * smoothstep(0.0, 0.49, deck)) * R;
	}
	vec3 d = v - pv;
	if (thin < 0.999) {
		// rest axis in the piece's own frame: the axis the rest rotation turns vertical
		vec3 ax = transpose(rot_axis(rax, rang)) * vec3(0.0, 1.0, 0.0);
		d -= ax * (dot(d, ax) * (1.0 - thin) * sat(t / 0.12));
	}
	float s = 1.0;
	if (shrink > 0.0) {
		s = 1.0 - sat(t / shrink);
	}
	v = P + R * d * s;
	n = R * n;
	tg = R * tg;
	bn = R * bn;
}

bool flammable(int role) {
	return role == R_WALL || role == R_ROOF || role == R_DOOR || role == R_TRIM || role == R_SHUTTER
		|| role == R_SASH || role == R_SHINGLE || role == R_FRAME || role == R_FLOOR || role == R_LOUVRE
		|| role == R_INTERIOR || role == R_LEAVES || role == R_TRUNK || role == R_STUMP || role == R_CLOTH;
}

// Charring by the thermal pulse, from the material thresholds at this yield (th_mat): wood chars
// visibly from th_mat.z (G&D 7.38: 10-15 cal/cm2 for unpainted pine / fir), foliage scorches from
// its ignition threshold, glass, masonry and metal only at many times that.
float char_amount(int role, float Q) {
	float k = th_mat.z / 10.0;                 // the yield scaling of the 35 kt values
	vec2 c = vec2(th_mat.z * 0.9, th_mat.z * 4.0);
	if (role == R_LEAVES) {
		c = vec2(th_mat.x * 0.8, th_mat.x * 4.5);   // scorched brown at the low end, black at the top end
	} else if (role == R_GLASS || role == R_WINDOW_L2) {
		c = vec2(60.0, 300.0) * k;
	} else if (role == R_FOUND || role == R_CHIMNEY || role == R_MASONRY || role == R_CONCRETE) {
		c = vec2(35.0, 220.0) * k;
	} else if (role == R_GUTTER || role == 26 || role == 0 || role == 13 || role == 16) {
		c = vec2(th_mat.y * 1.2, th_mat.y * 6.0);   // painted metal: blisters first, then soot
	}
	return smoothstep(c.x, c.y, Q);
}

// Night lights: 1 when the light at this age is on (before the front, with the power surge flicker of
// a nuclear detonation in the first 0.3 s and a dying flicker just before `off`).
float light_alive(float age, float off, float seed) {
	if (age < 0.0) {
		return 1.0;
	}
	if (age >= off) {
		return 0.0;
	}
	float on = 1.0;
	if (age < 0.3) {
		on = 0.35 + 0.65 * step(0.45, fract(sin(floor(age * 40.0) * 12.9898 + seed * 78.233) * 43758.5453));
	}
	if (age > off - 0.02) {
		on *= step(0.4, fract((off - age) * 230.0 + seed * 3.1));
	}
	return on;
}

// ------------------------------------------------------------------ vertex

void vertex() {
	vec4 ic = INSTANCE_CUSTOM;
	float arrival = ic.x;
	float psi = ic.y;
	float ign = ic.z;
	// INSTANCE_CUSTOM.w = fluence code + seed: code = 8 log2(100 Q), Q in cal/cm2 (rv2_layout q_code)
	float qc = floor(ic.w);
	float fl = qc > 0.5 ? exp2(qc / 8.0) * 0.01 : 0.0;
	float seed = fract(ic.w);
	int role = int(COLOR.a * 255.0 + 0.5);
#ifdef RV2_PANES
	// All vertices of a triangle agree on their material. Skip everything
	// except the glass before fetching part data or calculating motion.
	if (role == R_GLASS) {
#endif
	int pid = int(CUSTOM1.x + 0.5);
	float cid = floor(CUSTOM0.w);
	float hh = fract(CUSTOM0.w);
	vec3 pv = CUSTOM0.xyz;
	float thr = CUSTOM1.y;
	float beta = CUSTOM1.z;
	vec3 rax = oct_decode(CUSTOM2.xy);
	float rang = CUSTOM2.z;
	float delay = CUSTOM2.w;

	vec4 T0 = texelFetch(parts, ivec2(0, pid), 0);   // part pivot, mode
	vec4 T1 = texelFetch(parts, ivec2(1, pid), 0);   // hinge, p_lo
	vec4 T2 = texelFetch(parts, ivec2(2, pid), 0);   // axis, p_hi
	vec4 T3 = texelFetch(parts, ivec2(3, pid), 0);   // normal, beta
	vec4 T5 = texelFetch(parts, ivec2(5, pid), 0);   // lag, lift, theta_max, flags
	int mode = int(T0.w + 0.5);
	int flags = int(T5.w + 0.5);

	mat3 m3 = mat3(MODEL_MATRIX);
	vec3 inst_o = MODEL_MATRIX[3].xyz;
	// objects standing on other objects (wagons on rails or on a bridge deck): the layout scales the
	// instance basis by 1 + lift * 1e-4 (invisible), the lift (m) is added to the ground height
	float lift = max((length(MODEL_MATRIX[1].xyz) - 1.0) * 10000.0, 0.0);
	lift = lift > 0.02 ? lift : 0.0;
	vec3 to_b = burst_pos - inst_o;
	v_pa = vec4(0.0);
	v_pb = vec4(0.0);
	v_pc = vec4(0.0);
	v_pd = vec4(0.0);
	if ((role == R_GLASS || role == R_METAL || role == R_WHEEL) && UV2.y < -1.5) {
		v_pane = vec2(UV2.x, -UV2.y - 1.0);
	}
	v_face = dot(normalize(m3 * NORMAL), normalize(to_b));
	v_tint = pow(COLOR.rgb, vec3(2.2));
	v_role = role;
	v_layer = int(CUSTOM1.w + 0.5);
	v_seed = seed;
	v_local = VERTEX;
	v_uv = UV;
	v_oblit = 0.0;
	v_glass = 0.0;
	v_dust = 0.0;
	v_win = 0.0;
	v_inner = 0.0;
	v_blister = 0.0;
	v_free = 0.0;
	v_ember = 1.0;

	float age = g_blast_age;
	float tau = age - arrival;
	bool hit = age >= 0.0 && tau > -0.2;

	vec3 wd = inst_o - burst_pos;
	float hl = length(wd.xz);
	float hfs = smoothstep(0.15, 0.75, hl / max(length(wd), 1.0));
	vec3 wpush = hl > 0.01 ? vec3(wd.x, 0.0, wd.z) / hl : vec3(1.0, 0.0, 0.0);
	vec3 lpush = transpose(m3) * wpush;
	lpush.y = 0.0;
	lpush = normalize(lpush + vec3(1e-6, 0.0, 0.0));
	vec3 laxis = normalize(cross(vec3(0.0, 1.0, 0.0), lpush));

	vec3 v = VERTEX;
	vec3 n = NORMAL;
	vec3 tg = TANGENT;
	vec3 bn = BINORMAL;
	float surface_y = rendered_ground(inst_o.xz);
	float ground_l = surface_y - inst_o.y;
	float base_g = ground_l + lift;
	if (role == R_GROUND) {
		// street surfaces (rangegen street): every vertex onto the rendered terrain, so a 30 m piece
		// neither floats nor sinks where the ground is not flat
		vec3 wv = inst_o + m3 * vec3(v.x, 0.0, v.z);
		v.y += rendered_ground(wv.xz) - surface_y;
	}
	if (role == R_WIRE && UV2.y < -0.5 && !IN_SHADOW_PASS) {
		// wires (rangegen infra wire(): NORMAL points away from the centre line, UV2.x = distance
		// from it): inflated to a minimum on-screen width so they neither vanish nor flicker (not in
		// the shadow pass: its projection is the light's, so wires keep their true width there)
		vec3 wpos = inst_o + m3 * (v + vec3(0.0, base_g, 0.0));
		float px = 2.0 * length(wpos - CAMERA_POSITION_WORLD) / max(abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y, 1.0);
		float r0 = max(UV2.x, 1e-3);
		float diameter_px = wire_span > 52.0 ? wire_px : max(wire_px, 1.78);
		v += n * (max(0.5 * diameter_px * px, r0) - r0);
	}
	if (role == R_WIRE && wire_span > 0.0 && psi < 999.0) {
		// life before the blast: the spans sway in the wind (largest at mid-span); then they whip as
		// the front passes (a damped swing, pure function of the age)
		float s = clamp(v.x / wire_span, 0.0, 1.0);
		vec3 next_o = inst_o + m3 * vec3(wire_span, 0.0, 0.0);
		v.y += s * (rendered_ground(next_o.xz) - surface_y);
		float bow = sin(PI * s);
		float tw = ambient_time >= 0.0 ? ambient_time : TIME;
		float ph = seed * 6.2832 + dot(inst_o.xz, vec2(0.021, 0.013));
		float gust = 0.55 + 0.45 * sin(tw * 0.23 + dot(inst_o.xz, vec2(0.004, 0.003)));
		float sw = bow * gust * (0.09 + 0.05 * sin(tw * 0.7 + ph)) * sin(tw * 1.15 + ph);
		v.z += sw;
		v.y -= abs(sw) * 0.25;
		if (hit && tau > 0.0 && psi > 0.05) {
			float A = min(0.012 * peak_wind(psi), 1.6) * exp(-tau / 1.4) * sat(tau / 0.05);
			v += lpush * (A * bow * sin(6.2832 * 1.6 * tau + ph));
			v.y += 0.45 * A * bow * sin(6.2832 * 2.3 * tau + ph);
		}
	}
	if (role == R_CLOTH && psi < 999.0) {
		// life before the blast: flags and windsocks (rangegen flagpole: hoist on the pole axis, the
		// cloth along local +X) stream downwind and flutter on the ambient clock; when the front
		// passes they snap into the blast wind (until they tear off: part mode FLY)
		float tw = ambient_time >= 0.0 ? ambient_time : TIME;
		float ph = seed * 6.2832;
		float gust = 0.62 + 0.38 * sin(tw * 0.31 + ph) * sin(tw * 0.17 + 1.3 + dot(inst_o.xz, vec2(0.003, 0.002)));
		vec3 cw = amb_wind;
		float flut = 1.0;
		if (hit && tau > 0.0) {
			float bw = sat(tau / 0.03) * exp(-tau / max(positive_phase(psi), 0.05));
			cw = normalize(mix(cw, wpush, bw) + vec3(1e-4, 0.0, 0.0));
			flut = 1.0 + 3.0 * bw;
		}
		vec3 lw = transpose(m3) * cw;
		vec2 d2 = normalize(lw.xz + vec2(1e-4, 0.0));
		float xr = max(v.x, 0.0);
		float kx = 3.4;
		float arg = kx * xr - 7.5 * (0.75 + 0.25 * gust) * flut * tw + ph + v.y * 0.7;
		float amp = 0.07 * gust * flut;
		float wz = amp * xr * sin(arg);
		float dzdx = amp * (sin(arg) + xr * kx * cos(arg));
		v.z += wz;
		v.y -= 0.035 * xr * xr / (1.0 + xr) * (1.2 - gust);
		n = normalize(vec3(n.x - dzdx * n.z, n.y, n.z));
		mat3 rot = mat3(vec3(d2.x, 0.0, d2.y), vec3(0.0, 1.0, 0.0), vec3(-d2.y, 0.0, d2.x));
		v = rot * v;
		n = rot * n;
		tg = rot * tg;
		bn = rot * bn;
	}
	bool absolute = false;
	bool released = false;
	vec3 slide = vec3(0.0);

	if (obj_box.w > 0.0 && hit && tau > 0.0 && psi > 1.5 && psi < 999.0) {
		// vehicles (Glasstone & Dolan 5.85: battered, tops pushed in, pushed along): the roof and the
		// side that faces the burst dish in, then the body slides a little with the dynamic pressure
		float tl = tau - dot(v, lpush) / shock_speed(psi);
		if (obj_crush > 0.5) {
			// The outer pillars kink after the panes go. Keep the wheels round
			// and the front and backrest distinct when the roof folds down.
			float c = smoothstep(2.0, 9.0, psi) * smoothstep(0.018, 0.173, tl);
			float hy = smoothstep(obj_h * 0.50, obj_h * 0.92, v.y);
			vec2 u = v.xz / max(obj_box.xy * vec2(0.82, 0.54), vec2(0.3));
			float mid = sat(1.0 - dot(u, u));
			float buckle = 0.5 + 0.5 * sin(u.y * 6.7 + seed * 9.0 + u.x * 2.35);
			v.y -= c * (0.16 + 0.32 * mid + 0.073 * buckle) * hy;
			v.xz += lpush.xz * c * (0.17 + 0.13 * buckle) * hy;
			float side = dot(v.xz, -lpush.xz);
			float hs = sat(side / max(min(obj_box.x, obj_box.y) * 0.6, 0.3)) * sat(v.y / max(obj_h * 0.3, 0.1)) * (1.0 - 0.5 * hy);
			float along = abs(dot(v.xz, laxis.xz)) / max(max(obj_box.x, obj_box.y) * 0.8, 0.5);
			if (role != R_WHEEL) {
				v.xz += lpush.xz * c * 0.18 * hs * sat(1.0 - along * along);
			}
		}
		float D = min(obj_box.w * dyn_q(psi), 3.0);
		slide = lpush * D * (1.0 - exp(-max(tl, 0.0) / 0.3)) * sat(tl / 0.03);
	}

	if (psi >= 999.0) {
		if (age >= 0.0 && tau > 0.0) {
			float ob = sat(tau / 0.4);
			v.y = v.y * mix(1.0, 0.04, ob) - 0.3 * ob;
			v.xz *= mix(1.0, 1.25, ob);
			v_oblit = ob;
		}
	} else if (hit && psi > 0.05) {
		float up = peak_wind(psi);
		float rho_s = rho_shock(psi);
		float tp = positive_phase(psi);
		float us = shock_speed(psi);
		float jp = 0.9 + 0.2 * rr(seed, 1.0 + float(pid) * 0.618);
		float p_lo = T1.w * jp;
		float p_hi = T2.w * jp;
		vec3 pn = T3.xyz;
		vec2 pnh = length(pn.xz) > 0.05 ? normalize(pn.xz) : vec2(0.0);
		float facing = dot(pnh, lpush.xz);      // < 0: faces the blast
		float lag = T5.x * (0.8 + 0.4 * rr(seed, 2.0 + float(pid) * 0.37));
		// local time since this chunk was released: the front sweeps across the object
		float t_front = dot(pv, lpush) / us;
		float t = tau - t_front - lag - delay;
		float t_struct = tau - t_front;          // for continuous structural motion (no lag)
		vec3 hp = T1.xyz;
		float L = max(2.0 * (T0.y - hp.y), 0.3);
		// fall direction of hinged panels: top downwind, or outward (internal pressure)
		vec3 fall_d = (flags & F_OUTWARD) != 0 ? normalize(vec3(pn.x, 0.0, pn.z) + vec3(1e-6, 0.0, 0.0)) : lpush;
		bool outward = dot(fall_d.xz, pn.xz) > 0.0;
		bool side_wall = (flags & F_OUTWARD) == 0 && abs(facing) < 0.4;
		bool windward_roof = facing < 0.0 || hfs < 0.3;
		// threshold above which the chunk is thrown
		float fly_thr = p_hi * thr;
		if (mode == M_FLY || mode == M_GLASS) {
			fly_thr = p_lo * thr;
		} else if (mode == M_ROOF) {
			fly_thr = (windward_roof ? p_hi : p_lo) * thr;
		} else if (mode == M_HINGE && outward && !side_wall && hp.y > 0.8 * L) {
			fly_thr = min(fly_thr, p_lo * thr);
		}
		if (armour > 0.5 && mode == M_FLY && pid > 1) {
			// tanks are essentially undamaged at a few psi: external fuel tanks and drums stay on below
			// ~11 psi (stowage, fenders and hatches keep their own, higher thresholds)
			fly_thr = max(fly_thr, 11.0 * jp * thr);
		}
		float p_c = rack_p_hi * (0.88 + 0.16 * rr(seed, 3.0));
		// The compact core has its own visible mesh. Both attached and
		// detached fragments must follow it only on fully collapsed lots.
		float shell = (psi >= p_c && obj_box.z > 0.0) ? 0.91 * smoothstep(0.27, 1.27, tau) : 0.0;
		if (psi >= fly_thr && t > 0.0) {
			// ---- thrown
			float r1 = hrand(seed, cid, 1.0);
			float r2 = hrand(seed, cid, 2.0);
			float r3 = hrand(seed, cid, 3.0);
			float r4 = hrand(seed, cid, 6.0);
			vec3 dir = normalize(lpush + laxis * 0.35 * (r1 * 2.0 - 1.0));
			// the blast wind carries the pieces mostly sideways: little vertical launch (a roof lifts more)
			float vy0 = min(T5.y * up / 100.0 * (0.6 + 0.8 * r2), mode == M_ROOF ? 4.5 : 2.5) * hfs;
			vec3 kick = vec3(0.0);
			if ((flags & F_OUTWARD) != 0) {
				kick = fall_d * (1.0 + 1.5 * r3);
			}
			if (mode == M_GLASS) {
				// Slivers rotate about different axes while still close to
				// the muntins. The high spin settles into the longer tumble.
				vec3 wobble = normalize(vec3(2.0 * r1 - 1.0, 0.41 + 0.43 * r3, 2.0 * r4 - 1.0));
				float twist = (r2 - 0.5) * 2.37 * (1.0 - exp(-t / 0.064)) * exp(-t / 0.33);
				rotate_about(v, n, tg, bn, pv, rot_axis(wobble, twist));
				kick += laxis * (r4 - 0.5) * 0.54;
			}
			float shrink = (flags & F_SHRINK) != 0 ? 0.35 + 0.35 * r2 : 0.0;
			// collapsing buildings (F_RACK parts with a heap): about half the pieces stay on the footprint
			// as a rubble heap (short throw, leaning on each other), the rest spread downwind; wood
			// slabs thin out to boards and sheathing
			float throw_k = 1.0;
			float tilt = 0.0;
			float thin = 1.0;
			bool rubble = obj_box.z > 0.0 && (flags & F_RACK) != 0;
			if (rubble) {
				float share = 0.55 + 0.25 * sat((rack_p_hi * 1.6 - psi) / max(rack_p_hi, 1.0));
				if (r4 < share) {
					throw_k = 0.05 + 0.1 * r3;
					tilt = 0.05 + 0.315 * r1;
					vy0 *= 0.3;
				}
				// All faces of a solid must keep the same thickness in motion.
				thin = mix(0.94, 0.63, smoothstep(0.041, 0.16, hh));
				// Launch from the leaning frame. Taking the original pose
				// here makes the joists jump back as soon as they detach.
				float p_r = rack_p.x + 1.1 * rr(seed, 2.0);
				if (psi >= p_r && t_struct > t) {
					float th = mix(rack_p.z, rack_p.w, sat((psi - p_r) / max(rack_p_hi - p_r, 0.1)));
					float theta = th * topple((t_struct - t) / 1.3, 0.45) * hfs;
					rack(v, n, tg, bn, theta, lpush, laxis, rack_p.y);
					float h = max(0.0, pv.y - rack_p.y);
					pv += lpush * (h * sin(theta));
					pv.y += h * (cos(theta) - 1.0);
				}
			}
#ifdef RV2_VEG
			// A sparse tuft rests well inside its original bounding box.
			if (role == R_LEAVES || (role == R_TRUNK && v_layer == 0)) {
				hh *= 0.32;
			}
#endif
			fly(v, n, tg, bn, pv, t, beta, dir, vy0, kick, rax, rang, hh, shrink, vec3(r1, r2, r3),
				up, rho_s, tp, hfs, inst_o, m3, ground_l, lift, throw_k, thin, tilt, shell);
			absolute = true;
			released = true;
			v_free = 1.0;
			// embers only on the pieces that stay on the heap (a burning ruin), not on the scattered field
			v_ember = throw_k < 0.5 ? 1.0 : 0.0;
			if (mode == M_GLASS || role == R_GLASS) {
				v_glass = smoothstep(0.0, 0.033 + 0.017 * r1, t);
				v_tint.r = r3;
			}
		} else {
			// ---- structural motion of the part (continuous from the arrival of the front)
			if ((flags & F_DISH) != 0 && (facing < -0.3 || mode == M_ROOF && windward_roof)) {
				float d = smoothstep(0.55 * p_lo, p_lo, psi) * sat(t_struct / 0.12);
				vec2 u2 = UV2;
				float amp = (mode == M_ROOF ? 0.22 : 0.12) * d;
				v -= pn * amp * sin(PI * u2.x) * sin(PI * u2.y);
			}
			if (psi >= p_lo && t > 0.0) {
				if (mode == M_HINGE && !side_wall) {
					vec3 ax = normalize(T2.xyz);
					float sgn = dot(cross(ax, vec3(0.0, 1.0, 0.0)), fall_d) >= 0.0 ? 1.0 : -1.0;
					float thmax = T5.z;
					if (outward) {
						thmax = min(thmax * 1.3, acos(clamp(-hp.y / L, -1.0, 1.0)));
					}
					float T = 1.3 * sqrt(2.0 * L / 9.8) / (1.0 + 0.25 * max(psi / p_lo - 1.0, 0.0));
					float th = thmax * topple(t / T, 0.45);
					rotate_about(v, n, tg, bn, hp, rot_axis(ax, sgn * th));
				} else if (mode == M_ROOF && windward_roof) {
					vec3 ax = normalize(T2.xyz);
					float sgn = cross(ax, T0.xyz - hp).y > 0.0 ? -1.0 : 1.0;
					float T = 0.9 / (1.0 + 0.3 * max(psi / p_lo - 1.0, 0.0));
					float th = T5.z * topple(t / T, 0.5);
					rotate_about(v, n, tg, bn, hp, rot_axis(ax, sgn * th));
				} else if (mode == M_TOPPLE) {
					float sgn = dot(cross(laxis, vec3(0.0, 1.0, 0.0)), lpush) >= 0.0 ? 1.0 : -1.0;
					float T = 1.3 * sqrt(2.0 * L / 9.8);
					float th = T5.z * topple(t / T, 0.3);
					rotate_about(v, n, tg, bn, hp, rot_axis(laxis, sgn * th));
					if (role == R_CHIMNEY && hp.y > 0.81 && psi >= p_c) {
						// The floor under the upper courses has already gone.
						// Carry their hinge down as the section tips, and let
						// neighbouring blocks settle at slightly different angles.
						float phase = smoothstep(0.0,1.28,t);
						float rot = smoothstep(0.0,1.06,t);
						vec3 side = normalize(laxis + lpush*0.27);
						float cant = (hrand(seed,cid,22.0)-0.5)*0.59*rot;
						rotate_about(v,n,tg,bn,hp,rot_axis(side,cant));
						v += (0.33 + 0.26*hp.y)*lpush*phase;
						float support = 0.35 + shell*heap_at(hp.xz+lpush.xz*phase);
						float td = max(t - 0.16, 0.0);
						v.y -= min(4.9*td*td, max(hp.y-support,0.0));
						v.y = max(v.y,0.042);
					} else {
						float td = max(t - T, 0.0);
						v.y -= min(4.9 * td * td, max(hp.y - 0.4, 0.0));
					}
				}
			}
			if (mode == M_GLASS && psi >= p_lo * thr && t > 0.0) {
				v_glass = 1.0;
			}
		}
		// whole-frame racking (parts still attached to the frame)
		if (!released && (flags & F_RACK) != 0) {
			float p_r = rack_p.x + 1.1 * rr(seed, 2.0);
			if (psi >= p_r && t_struct > 0.0) {
				float th = mix(rack_p.z, rack_p.w, sat((psi - p_r) / max(rack_p_hi - p_r, 0.1)));
				float f = topple(t_struct / 1.3, 0.45);
				rack(v, n, tg, bn, th * f * hfs, lpush, laxis, rack_p.y);
#ifndef RV2_VEG
				// vertical blast (beneath an air burst): crushed in place instead (plants lean, never pancake)
				float crush = mix(1.0, 0.25, f * (1.0 - hfs) * sat((psi - p_r) / 2.0));
				v.y = rack_p.y + (v.y - rack_p.y) * crush;
#endif
			}
		}
		// destroyed frame (CPU mirror: RangeV2.state_for == 2): whatever is left standing after the
		// walls went (floors, partitions, roof remains) drops onto the foundation instead of hovering
		if (!released && psi >= p_c && mode != M_STATIC && mode != M_TOPPLE && mode != M_GLASS) {
			float h0 = max(T0.y - rack_p.y, 0.0);
			float tc = max(t_struct - 0.3 - 0.15 * rr(seed, 4.0 + float(pid) * 0.53), 0.0);
			float dd = min(4.9 * tc * tc, 0.92 * h0);
			v.y -= dd;
			// The supporting heap grows as pieces land. Applying its final
			// height before release lifts the lower walls off their sill.
			if (tc > 0.0) {
				float heap = heap_at(v.xz) * shell;
				float floor_y = max(rack_p.y - 0.061, heap - 0.064 + 0.11 * hrand(seed, cid, 5.0));
				v.y = max(v.y, floor_y);
			}
			v_free = max(v_free, sat(dd / max(0.5 * h0, 0.3)));
		}
		if (role == R_WIRE && wire_span > 0.0 && !released && t > 0.0
				&& (psi >= p_c || psi >= p_lo*thr)) {
			// As the supports give way, the middle of a length goes slack
			// first. Keep the cross section and catch it on uneven ground.
			float s = sat(v_local.x / wire_span);
			float sag = sin(PI*s);
			float offset = hrand(seed,cid,8.0);
			float drop = smoothstep(0.035,0.86+0.18*offset,t);
			float slack = sag * drop;
			v.z += slack*(0.68*sin(6.283*s+offset*3.1) + sin(10.6*t-5.2*s)*exp(-1.62*t));
			vec3 footing = inst_o + m3*vec3(v.x,0.0,v.z);
			float rest = rendered_ground(footing.xz)-surface_y + 0.015 + n.y*max(UV2.x,0.007);
			v.y = max(rest, mix(v.y - 3.48*slack,rest,smoothstep(0.41,1.48+0.15*offset,t)));
		}
		if (tau > 0.0) {
			v_dust = 0.3 * sat(psi / 4.0) * smoothstep(0.0, 0.6, tau);
			// debris and wrecks: coated in the dust of the collapse
			v_dust = max(v_dust, v_free * 0.55 * smoothstep(0.0, 1.5, tau));
		}
		if (role == R_WINDOW_L2 && tau > 0.0 && psi >= 0.8 * (0.8 + 0.4 * rr(seed, 7.0))) {
			v_glass = 1.0;
		}
	}
#ifdef RV2_VEG
	// wind: ambient sway (UV2.x = bend weight, UV2.y = flutter weight) and the blast wind, which bends
	// the plant downwind over the positive phase and brings it back a little in the negative phase
	if (!released && psi < 999.0) {
		vec2 sw = UV2;
		// Tufts across a wide grass patch must each meet the local slope.
		if (veg_height <= 0.41) {
			vec3 root = inst_o + m3 * vec3(v.x, 0.0, v.z);
			v.y += rendered_ground(root.xz) - (inst_o.y + ground_l);
		}
		float tw = ambient_time >= 0.0 ? ambient_time : TIME;
		float ph = seed * 6.2832 + dot(inst_o.xz, vec2(0.031, 0.017));
		// Share a moving gust envelope across the verge. Each stem has its
		// own return period while the high leaves ripple along the wind.
		float field = dot(inst_o.xz, amb_wind.xz);
		float gust = 0.66 + 0.27 * sin(tw * 1.03 - 0.127 * field) + 0.17 * sin(tw * 2.71 - 0.4 * field + 1.27);
		vec3 wl = transpose(m3) * amb_wind;
		wl.y = 0.0;
		wl = normalize(wl + vec3(1e-6, 0.0, 0.0));
		float rhythm = tw * sway.x * mix(0.88, 1.12, seed);
		vec3 off = wl * sway.y * sw.x * (0.73 + 0.63 * sin(rhythm * 6.2832 + ph)) * gust;
		float ripple = ph - dot(v.xz, wl.xz) * 2.8;
		off += (wl * sin(rhythm * 8.3 + ripple) + vec3(-wl.z, 0.0, wl.x) * (0.54 * cos(rhythm * 5.91 + ripple))) * sway.z * sw.y * gust;
		off.y -= min(0.05, 0.14 * length(off.xz)) * sw.y;
		if (age >= 0.0 && tau > 0.0 && psi > 0.05) {
			float x = tau / positive_phase(psi);
			float f = x < 1.0 ? (1.0 - x) * sat(x * 25.0) : -0.25 * sin(PI * sat((x - 1.0) / 1.5));
			float uw = peak_wind(psi);
			float amp = veg_height * 0.3 * sat(uw / 50.0);
			off += lpush * (f * amp * sw.x);
			off.y -= abs(f) * amp * sw.x * 0.3;
			float fl = sat(uw / 25.0) * sw.y * 0.12 * max(f, 0.0);
			off += vec3(sin(age * 31.0 + v.y * 5.0 + ph), 0.0, cos(age * 27.0 + v.x * 5.0 + ph)) * fl;
		}
		v += off;
	}
#endif
	if (!absolute) {
		if (obj_crush > 0.5 && tau > 0.0 && psi < 999.0 && dot(slide, slide) > 0.00001) {
			// A loose lid rocks on its hinge. The body pitches, climbs on the
			// loaded pair of tyres and returns on a short, damped suspension arc.
			float jolt = smoothstep(0.02, 0.98, length(slide) * 3.2);
			if (mode == M_FLY && pid != 0 && T3.y > 0.86 && abs(pv.z) > 0.31 * obj_box.y && pv.y < 0.75 * obj_h) {
				float flap = 0.39 * sin(13.2 * tau) * exp(-2.87 * tau) + 0.071 * smoothstep(0.03, 0.33, tau);
				vec3 hinge = vec3(0.0, pv.y, pv.z - 0.21 * obj_box.y * sign(pv.z));
				rotate_about(v, n, tg, bn, hinge, rot_axis(vec3(1.0, 0.0, 0.0), -sign(pv.z) * jolt * max(flap, -0.02)));
			}
			float swing = (0.129 * sin(12.1 * tau) * exp(-2.28 * tau) + 0.014) * jolt;
			float support = dot(abs(lpush.xz), obj_box.xy * vec2(0.67, 0.516));
			rotate_about(v, n, tg, bn, vec3(0.0), rot_axis(laxis, swing));
			v.y += support * abs(sin(swing));
		}
		v.y += base_g;
		v += slide;
	}
	v_hgt = v.y - ground_l;
	VERTEX = v;
	NORMAL = n;
	TANGENT = tg;
	BINORMAL = bn;

	// ---- thermal: char and blisters by the material thresholds (yield-scaled G&D values)
	float Q = age > 0.0 ? fl * th_frac(age / max(t2, 1e-4)) : 0.0;
	v_char = char_amount(role, Q);
	if (blister_on > 0.5 && role != R_GLASS && role != R_WINDOW_L2 && role != R_LEAVES && role != R_MASONRY
			&& role != R_CONCRETE && role != R_FOUND) {
		v_blister = smoothstep(th_mat.y, th_mat.y * 2.2, Q);
	}
	// ---- fires (INSTANCE_CUSTOM.z = the time the object starts to burn, rv2_layout.fire_start):
	// thermal fires (before the front) start behind the windows (curtains, upholstery) or flash through
	// dry plants; buildings then burn through over minutes unless the blast wrecks them first, wrecks
	// burn from a few seconds after the front (rekindled debris, stoves, fuel)
	v_burn = 0.0;
	bool is_win = role == R_GLASS || role == R_WINDOW_L2;
	if (ign >= 0.0 && age > ign && psi < 999.0) {
		float tf = age - ign;
		bool thermal_fire = ign < arrival;
		bool wrecked = psi >= rack_p_hi * (0.88 + 0.16 * rr(seed, 3.0)) || psi >= rack_p.x + 1.1 * rr(seed, 2.0);
		float blown = 1.0;
		if (tau > 0.0 && psi > 1.5) {
			// the blast wind blows the flames out for a few seconds
			blown = 1.0 - 0.9 * smoothstep(0.0, 0.12, tau) * exp(-tau / 5.0);
		}
		float b = 0.0;
		float fade = mix(1.0, 0.45, smoothstep(120.0, 900.0, tf));
		if (fire_cls == FC_VEG) {
			// flash fire: flames at once, the dry fuel is gone within ~20 s, embers after
			b = smoothstep(0.0, 0.2, tf) * (0.25 + 0.75 * exp(-tf / 7.0)) * (1.0 - 0.8 * smoothstep(30.0, 90.0, tf)) * blown;
		} else if (fire_cls == FC_FUEL) {
			b = smoothstep(0.0, 0.6, tf) * 1.3 * fade * (thermal_fire ? blown : 1.0);
		} else if (fire_cls == FC_WOOD) {
			b = 0.55 * smoothstep(0.0, 3.0, tf) * fade * blown;
		} else {
			float t_ext = ign;
			if (thermal_fire) {
				// the room burns first; the walls catch it later (or right after the wreck)
				t_ext = ign + (fire_cls == FC_VEHICLE ? 15.0 : 30.0) + 60.0 * rr(seed, 15.0);
				if (wrecked) {
					t_ext = min(t_ext, arrival + 2.0 + 6.0 * rr(seed, 16.0));
				}
			}
			b = smoothstep(t_ext, t_ext + (fire_cls == FC_VEHICLE ? 6.0 : 14.0), age) * fade;
			if (is_win) {
				float open = wrecked ? 1.0 - smoothstep(0.0, 0.072, tau) : 1.0;
				v_inner = smoothstep(0.0, 1.2, tf) * (thermal_fire ? blown : 1.0) * fade * open;
			}
		}
		if (flammable(role)) {
			v_burn = b * v_ember;
		}
	}
	// ---- night: lit windows and lamps, out when the front passes (ring by ring)
	float lights_on = max(sat(g_night * 3.0), smoothstep(0.09, 0.02, g_sun_dir.y));
	if (night_kind > 0 && lights_on > 0.0 && is_win) {
		bool lamp = night_kind >= NK_LAMP_WARM;
		bool bldg_lit = lamp || rr(seed, 9.0) < (night_kind == NK_HOME ? LIT_HOME : LIT_WORKS);
		// one window = the panes sharing x, z and storey (both sashes of a double-hung window)
		float wid = floor(T0.x * 1.1 + 500.0) * 7.0 + floor(T0.z * 1.1 + 500.0) * 13.0 + floor(T0.y / 2.6) * 29.0;
		bool win_lit = lamp || hrand(seed, wid, 3.0) < (night_kind == NK_HOME ? WIN_HOME : WIN_WORKS);
		if (bldg_lit && win_lit) {
			// each light dies at the front's arrival at its own building + 0..50 ms (rv2_fx.gd: same offsets)
			float off = arrival + (lamp ? 0.05 * rr(seed, 32.0) : 0.005 + 0.045 * rr(seed, 33.0));
			v_win = lights_on * light_alive(age, off, seed) * (lamp ? 1.0 : 0.6 + 0.4 * hrand(seed, wid, 4.0));
		}
	}
	// Once a span is well below a pixel, forcing a cable radius projects a row
	// of disconnected black slivers over a zoomed horizon. Cull the whole span,
	// end caps included, at one distance instead of clipping it vertex by vertex.
	if (role == R_WIRE && wire_span > 0.0 && !IN_SHADOW_PASS) {
		vec3 midpoint = inst_o + m3 * vec3(0.5 * wire_span, 10.0, 0.0);
		float diameter = 0.011 * abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y;
		float limit = wire_span > 52.0 ? 0.065 : 0.28;
		if (diameter < limit * length(midpoint - CAMERA_POSITION_WORLD)) {
			VERTEX = vec3(0.0);
		}
	}
	if (rv2_hidden > 0.5) {
		// a cleared layout whose nodes are still being freed: zero-area triangles draw nothing
		VERTEX = vec3(0.0);
	}
#ifdef RV2_PANES
	} else {
		VERTEX = vec3(0.0);
	}
#else
	if (cabin_glazing && role == R_GLASS) {
		VERTEX = vec3(0.0);
	}
#endif
}

// ------------------------------------------------------------------ fragment

#ifndef RV2_PANES
#include "res://shaders/range_v2_weather.gdshaderinc"
#include "res://shaders/range_v2_coachwork.gdshaderinc"

// Painted lines follow the asphalt itself. Their measured pixel coverage
// prevents a distant broken line from sparkling between adjacent terrain LODs.
float road_line(float d, float half_width, float aa) {
	return (1.0 - smoothstep(half_width - aa, half_width + aa, abs(d))) * min(1.0, half_width / aa);
}

vec3 street_finish(vec3 alb, vec3 point, vec3 local, int layer) {
	float lum = dot(alb, vec3(0.26, 0.58, 0.16));
	float broad = vnoise3(point * 0.27);
	float grit = vnoise3(point * 12.1);
	float weather = broad * 0.69 + grit * 0.31;
	if (layer == 23 || layer == 24) {
		float z = abs(local.z);
		float aa = max(fwidth(local.z) * 0.57, 0.004);
		float ax = max(fwidth(local.x) * 0.57, 0.008);
		float scuff = 1.0 - smoothstep(0.08, 0.37, abs(abs(z - 1.82) - 0.72));
		float sand = smoothstep(3.2, 4.0, z + weather * 0.36);
		alb = mix(alb, vec3(lum * 0.94, lum, lum * 1.02), 0.44);
		alb = (alb + vec3(0.021, 0.022, 0.023)) * (0.73 + 0.47 * weather - 0.16 * scuff);
		alb = mix(alb, vec3(0.28, 0.22, 0.15), 0.53 * sand * weather);
		float phase = abs(mod(local.x, 10.0) - 5.0);
		float dash = 1.0 - smoothstep(1.62 - ax, 1.62 + ax, phase);
		float white = road_line(z - 3.53, 0.057, aa);
		if (layer == 24 && local.z < 0.0) {
			white *= smoothstep(3.26, 3.42, abs(local.x + 5.0));
		}
		float worn = mix(0.23, 0.91, smoothstep(0.12, 0.69, weather)) * (0.68 + 0.32 * grit);
		alb = mix(alb, vec3(0.78, 0.73, 0.61), white * worn);
		alb = mix(alb, vec3(0.74, 0.43, 0.075), road_line(z, 0.064, aa) * dash * worn);
	} else if (layer == 28 || layer == 26 || layer == 25) {
		// The native gravel plate is red. Sun-bleached sand fills its gaps.
		vec3 dust = (layer == 25) ? vec3(0.34, 0.29, 0.225) : vec3(0.44, 0.37, 0.285);
		alb = mix(vec3(lum) * vec3(1.04, 0.97, 0.88), dust * (0.58 + 0.68 * weather), 0.54);
		if (layer == 25) {
			// Two compressed, darker tracks across the softer gravel apron.
			float z = abs(local.z + 0.034 * sin(point.x * 0.43 + point.z * 0.24));
			float tyre = 1.0 - smoothstep(0.073, 0.24, abs(z - 0.735) + (grit - 0.5) * 0.115);
			float sand = smoothstep(0.77, 1.38, z + (weather - 0.5) * 0.34);
			alb *= 1.0 - 0.16 * tyre * (0.79 + 0.37 * grit);
			alb = mix(alb, vec3(0.42, 0.37, 0.298) * (0.7 + 0.57 * weather), 0.66 * sand);
		}
	} else if (layer == 11) {
		alb = mix(vec3(lum), vec3(0.45, 0.423, 0.375) * (0.75 + 0.39 * weather), 0.41);
	}
	return alb;
}

// A room behind a double-hung sash. Gathered drapes sit nearer the glass
// than the reading light. Each layer slides in perspective as the lens moves.
vec4 room_light(vec2 pane, vec3 ray, float s, float age) {
	vec2 parallax = ray.xy / max(ray.z, 0.29);
	vec2 uv = pane - parallax * 0.077;
	float t = ambient_time >= 0.0 ? ambient_time : (age < 0.0 ? TIME : age);
	float pull = pow(abs(uv.y - 0.39), 1.27);
	float drape = abs(uv.x - 0.5) + 0.34 * pull + 0.013 * sin(uv.y * 3.2 + t * 1.1 + s * 4.0);
	float hem = 0.393 + 0.041 * sin(s * 31.0);
	float aa = clamp(fwidth(uv.x) * 0.53, 0.0011, 0.043);
	float fine = 1.0 - smoothstep(0.0048, 0.021, aa);
	float seam = drape - hem;
	float lace = uv.y + 0.011 * cos(uv.x * 32.0) + 0.004 * cos(uv.x * 109.0) - 0.901;
	float frill = smoothstep(-aa, aa, lace);
	float cloth = max(smoothstep(-aa, aa, seam), frill);
	float u = drape + 0.005 * sin(uv.y * 19.0 + s * 4.7);
	float pleat = sin(u * 86.0);
	float ribs = sin(u * 150.0 + 1.3);
	float fold = 0.67 + 0.19 * pleat + 0.061 * ribs - 0.11 * smoothstep(0.84, 0.981, ribs);
	fold = mix(fold, 0.68 + 0.18 * cos(uv.x * 97.0) + 0.071 * cos(uv.x * 164.0), frill);
	float thread = (0.46 * cos(uv.y * 302.0) + 0.54 * cos(u * 357.0)) * fine;
	float ribbon = road_line(seam - 0.014, 0.0039, aa) + road_line(seam - 0.024, 0.0017, aa);
	ribbon = mix(ribbon, road_line(lace - 0.013, 0.0036, aa), frill);
	float dot_pattern = length(fract(vec2(u * 13.0 + 0.18 * sin(uv.y * 74.0), uv.y * 14.0)) - 0.5);
	float stitch = (1.0 - smoothstep(0.043, 0.089, dot_pattern)) * fine;
	float pull_y = uv.y - 0.389 - 0.015 * sin(drape * 19.0);
	float tie = road_line(pull_y, 0.016, aa);
	float piping = road_line(abs(pull_y) - 0.012, 0.002, aa);
	vec3 textile = mix(vec3(0.62, 0.447, 0.269), vec3(0.87, 0.759, 0.533), s);
	textile *= fold * (1.0 + 0.12 * thread - 0.44 * stitch);
	textile = mix(textile, vec3(0.148, 0.078, 0.042), 0.79 * sat(ribbon));
	textile = mix(textile, vec3(0.047, 0.103, 0.091) * fold + 0.19 * piping, tie);
	// A framed print and a shelf sit farther into the room. Keep their
	// silhouettes visible, including during the early orange light.
	vec2 rear = pane - parallax * 0.42;
	float trim = road_line(rear.x - 0.797, 0.012, aa);
	vec2 art = abs(rear - vec2(0.301, 0.65)) - vec2(0.136, 0.106);
	float picture = max(art.x, art.y);
	float frame = road_line(picture, 0.009, aa);
	float inside = 1.0 - smoothstep(-aa, aa, picture);
	float horizon = 1.0 - smoothstep(-aa, aa, rear.y - 0.628 + 0.026 * sin(20.0 * rear.x) + 0.013 * sin(45.0 * rear.x));
	vec2 lp = rear - vec2(0.26 + 0.42 * s, 0.32);
	float shade = 1.0 - smoothstep(-aa, aa, max(abs(lp.x) - (0.114 - lp.y * 0.26), abs(lp.y) - 0.066));
	float silk = 0.96 + 0.043 * fine * cos(lp.x * 159.0) - 0.49 * road_line(abs(lp.y) - 0.06, 0.0036, aa);
	float stand = road_line(lp.x, 0.011, aa) * (1.0 - smoothstep(-0.08, -0.06, lp.y));
	float books = 0.0;
	for (int k = 0; k < 4; k++) {
		float offset = float(k) * 0.031;
		books += road_line(rear.x - (0.139 + offset), 0.013, aa)
			* (1.0 - smoothstep(-aa, aa, rear.y - (0.218 + 0.018 * sin(31.0 * s + 71.0 * offset))));
	}
	float furniture = 1.0 - smoothstep(0.132 - aa, 0.132 + aa, rear.y);
	float occlusion = max(stand, max(furniture, max(frame, 0.68 * sat(books))));
	float grain = vnoise3(vec3(rear * 38.0, s)) - 0.5;
	float room = (0.327 + 0.25 * rear.y + 0.114 * grain) * (1.0 - 0.51 * trim);
	room *= 1.0 - 0.91 * occlusion;
	room *= mix(1.0, 0.73 - 0.61 * horizon, inside);
	vec3 interior = vec3(0.17, 0.11, 0.069) * max(room, 0.0) + vec3(0.55, 0.34, 0.161) * shade * silk;
	float glow = max(0.021, room + 0.81 * shade * silk + 0.38 * exp(-9.0 * length(lp)));
	float fabric_light = 0.23 * fold * (1.0 - tie) * (1.0 - 0.78 * sat(ribbon));
	return vec4(mix(interior, textile, cloth), mix(glow, fabric_light, cloth));
}

#ifdef RV2_VEG
// The photo cards are lit on both sides and include baked shadows. Rebuild
// diffuse reflectance before applying the moving outdoor key. Keep the silver
// wax on sagebrush and the yellow tips of the dry grass distinct at a distance.
vec3 plant_pigment(int atlas, vec3 sample_rgb, vec3 tint_rgb, float seed, float crown) {
	bool straw = atlas == 10 || atlas == 11 || atlas == 19;
	bool twig = atlas == 8 || atlas == 13 || atlas == 15 || atlas == 17 || atlas == 18;
	vec3 base = vec3(0.081, 0.114, 0.057);
	if (straw) {
		base = mix(vec3(0.227, 0.161, 0.088), vec3(0.44, 0.316, 0.143), crown);
	} else if (twig) {
		base = atlas == 8 ? vec3(0.159, 0.118, 0.073) : vec3(0.118, 0.081, 0.052);
	} else if (atlas == 12) {
		base = mix(vec3(0.127, 0.144, 0.094), vec3(0.217, 0.249, 0.176), crown);
	} else if (atlas == 14 || atlas == 16) {
		base = mix(vec3(0.12, 0.132, 0.053), vec3(0.205, 0.177, 0.076), seed);
	} else if (atlas == 7) {
		base = vec3(0.153, 0.183, 0.069);
	} else if (atlas >= 4 && atlas <= 6) {
		base = vec3(0.088, 0.127, 0.085);
	}
	float lum = dot(sample_rgb, vec3(0.27, 0.61, 0.12));
	float slope = straw || atlas == 12 ? 6.2 : 11.6;
	float detail = clamp(0.62 + slope * lum, 0.60, 1.53);
	vec3 reflectance = mix(base * detail, min(sample_rgb * 1.52, vec3(0.58)), 0.29);
	return reflectance * mix(tint_rgb, vec3(1.0), 0.49);
}
#endif

void fragment() {
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 nw = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	int role = v_role;
	int layer = v_layer;
	vec3 tuv = vec3(v_uv / max(layer_tile[layer], vec2(0.01)), float(layer));
	vec3 alb = texture(albedo_arr, tuv).rgb * v_tint;
	vec3 orm = texture(orm_arr, tuv).rgb;
	vec2 nxy = texture(normal_arr, tuv).rg;
	float rough = orm.g;
	float metal = max(orm.b, layer_metal[layer]);
	float ao = orm.r;
	float spec = 0.5;
	vec3 emis = vec3(0.0);
	float age = g_blast_age;
	float s = v_seed;
#ifdef RV2_VEG
	bool solid_leaf = role == R_TRUNK && layer == 0;
	if (role == R_LEAVES || solid_leaf) {
		// Twig and leaf cards have different densities. On distant crossed
		// cards the common boost used to turn both layers into one solid blob.
		vec3 cuv = vec3(v_uv, float(layer));
		vec4 c = solid_leaf ? vec4(v_tint, 1.0) : texture(veg_albedo, cuv);
		vec2 tdx = dFdx(v_uv * 512.0);
		vec2 tdy = dFdy(v_uv * 512.0);
		float lod = 0.5 * log2(max(max(dot(tdx, tdx), dot(tdy, tdy)), 1.0));
		bool twig = layer == 13 || layer == 15 || layer == 17;
		bool grass = layer == 10 || layer == 11 || layer == 19;
		float bias = twig ? 0.024 : (grass ? 0.32 : 0.157);
		float cut = 0.487 / (1.0 + bias * min(lod, 7.0));
		if (c.a < cut) {
			discard;
		}
		float crown = smoothstep(0.012, 0.81, v_local.y / max(veg_height, 0.15));
		vec3 leaf = solid_leaf ? vec3(0.5, 0.5, 0.91) : texture(veg_normal, cuv).rgb;
		alb = solid_leaf ? c.rgb : plant_pigment(layer, c.rgb, v_tint, s, crown);
		float occlusion = mix(grass ? 0.54 : 0.46, 1.06, crown);
		alb *= mix(occlusion, 1.0, v_free);
		ao = mix(0.61, 1.0, leaf.b);
		rough = 0.95;
		metal = 0.0;
		spec = 0.0;
		nxy = vec2(0.5);
		// Back faces share the outward normal of the clump. Bias the canopy
		// toward the sky, with the smaller ripples of the baked needles.
		vec3 n = FRONT_FACING ? nw : -nw;
		vec2 relief = leaf.rg - vec2(0.5);
		n += mat3(INV_VIEW_MATRIX) * (TANGENT * relief.x + BINORMAL * relief.y) * 0.44;
		n.y = n.y * 0.62 + mix(0.48, 0.76, crown);
		nw = normalize(n);
		NORMAL = mat3(VIEW_MATRIX) * nw;
		float through = pow(sat(dot(normalize(wp - CAMERA_POSITION_WORLD), g_sun_dir)), 4.0);
		vec3 bounce = g_ambient.rgb * g_ambient.w * mix(0.72, 1.21, crown);
		vec3 scatter = vec3(0.45, 0.291, 0.109) * through * (twig ? 0.14 : 1.0);
		scatter *= smoothstep(-0.12, 0.26, g_sun_dir.y) * (1.0 - 0.989 * g_night);
		emis += alb * (bounce + scatter) * (1.0 - 0.93 * v_burn) * (1.0 - 0.89 * v_char) * ao;
	}
#endif
	// per-instance paint variety
	alb *= 0.94 + 0.12 * rr(s, 4.0);
	// weathering (review c1: clean, flat materials): wind-blown desert dust in world-space patches,
	// heavier on faces turned up; a splash-dirt band along the foot of the walls; roughness variation
	if (role == R_GROUND) {
		alb = street_finish(alb, wp, v_local, layer);
		metal = 0.0;
	} else if (role != R_GLASS && role != R_WINDOW_L2 && role != R_LEAVES && role != R_WIRE) {
		float wn = vnoise3(wp * 0.21 + vec3(3.1, 0.0, 7.7)) * 0.6 + vnoise3(wp * 1.3) * 0.4;
		float dust_w = smoothstep(0.42, 0.8, wn) * (0.1 + 0.22 * max(nw.y, 0.0));
		alb = mix(alb, vec3(0.50, 0.43, 0.34), dust_w);
		float foot = (1.0 - smoothstep(0.05, 0.75 + 0.25 * wn, v_hgt)) * (1.0 - abs(nw.y));
		alb = mix(alb, alb * vec3(0.62, 0.55, 0.47) + vec3(0.06, 0.05, 0.035), foot * 0.75);
		rough = clamp(rough + (wn - 0.5) * 0.25 + dust_w * 0.4, 0.04, 1.0);
		if ((role == R_ROOF || role == R_SHINGLE) && layer == 5) {
			// Keep courses continuous across the separate strips and the
			// underlying slab. Offset every other row, with a tar line at
			// the lap and a sharp broken notch between adjacent tabs.
			vec2 units = vec2(v_local.x, abs(v_local.z)) / vec2(0.302, 0.137);
			vec2 aa = clamp(fwidth(units) * 0.54, vec2(0.014), vec2(0.42));
			float fine = 1.0 - smoothstep(0.38, 1.16, fwidth(units.y));
			units.x += 0.5 * mod(floor(units.y), 2.0);
			vec2 tab = fract(units);
			float tint = hash31(vec3(floor(units), s));
			float lap = road_line(tab.y - 0.912, 0.076, aa.y);
			float joint = road_line(tab.x - 0.47, 0.015, aa.x) * smoothstep(0.21, 0.37, tab.y);
			float flecks = vnoise3(v_local * 25.0 + vec3(1.37, 0.0, s));
			float weather = 0.75 + 0.26 * flecks + 0.24 * wn;
			vec3 asphalt = v_tint * 0.63 + vec3(0.013, 0.015, 0.017);
			alb = asphalt * weather * (1.0 + fine * (0.37 * (tint - 0.5) - 0.58 * lap - 0.62 * joint));
			ao = 0.9 - 0.22 * lap * fine;
			nxy = mix(vec2(0.5), nxy, 0.16);
			nxy.y += fine * lap * 0.115;
			rough = 0.91;
			spec = 0.1;
		}
		if (role == R_MASONRY && layer == 14) {
			// Rocks in the foreground should pick up the tones of the
			// basin without the white edge of a polished mineral.
			rough = 0.98;
			spec = 0.021;
			metal = 0.0;
			alb *= mix(0.46, 0.84, smoothstep(0.0, 0.38, v_hgt));
		}
		if (role == R_SHUTTER || role == R_LOUVRE) {
			float blade = v_local.y / 0.087;
			float close_lens = 1.0 - smoothstep(0.26, 0.79, fwidth(blade));
			float row = smoothstep(0.13, 0.83, fract(blade));
			alb *= 1.0 + (row - 0.5) * close_lens * 0.61;
			nxy.y += (row - 0.5) * close_lens * 0.25;
		}
	}

	// ---- dust coat left by the shock front (thicker on faces turned up and to the blast)
	float dcoat = v_dust * (role == R_GLASS ? 0.2 : 1.0) * (0.55 + 0.45 * max(nw.y, 0.0) + 0.25 * max(v_face, 0.0));
	if (fire_cls == FC_VEHICLE) {
		dcoat *= role == R_INTERIOR || role == R_WHEEL ? 0.13 : 0.72;
	}
	alb = mix(alb, vec3(0.42, 0.36, 0.29), sat(dcoat));
	rough = mix(rough, 0.95, sat(dcoat));

	// ---- glass: dark and glossy with glints of the fireball; broken = dark empty openings
	vec3 vdir = normalize(wp - CAMERA_POSITION_WORLD);
	if (fire_cls == FC_VEHICLE) {
		float daylight = smoothstep(-0.14, 0.34, g_sun_dir.y) * (1.0 - 0.988 * g_night);
		float gloss = (1.0 - 0.83 * v_burn) * (1.0 - 0.69 * dcoat) * (1.0 - 0.89 * v_char);
		if (role == R_BODY || role == R_METAL) {
			dress_steel(alb, emis, rough, spec, metal, nxy, v_local, vdir, nw, v_pane, layer, role, gloss, daylight);
		}
		if (role == R_WHEEL && v_pane.y > 3.5) {
			dress_wheel(alb, emis, rough, spec, metal, v_pane - vec2(0.0, 5.0), v_uv, daylight, dcoat);
		}
	}
	float window_light = 1.0;
	if (role == R_GLASS || role == R_WINDOW_L2) {
		if (v_glass < 1.0) {
			alb = vec3(0.03, 0.035, 0.04);
			rough = 0.05;
			spec = 0.9;
			metal = 0.0;
			float facing = max(dot(-vdir, nw), 0.0);
			vec3 reflected = reflect(vdir, nw);
			float sky = smoothstep(-0.08, 0.18, reflected.y);
			float daylight = smoothstep(-0.16, 0.32, g_sun_dir.y) * (1.0 - 0.99 * g_night);
			vec3 sky_glass = mix(vec3(0.24, 0.186, 0.124), vec3(0.13, 0.26, 0.48), sky);
			if (fire_cls == FC_VEHICLE) {
				vec3 at = v_local / max(vec3(obj_box.x, obj_h, obj_box.y), vec3(0.11));
				vec2 uv = vec2(abs(at.z) > 0.27 ? at.x : at.z * 2.1, at.y);
				// Cool reflection up high, darker behind the roof edge. The
				// broad upright bands are the far side pillars of the cabin.
				float grit = vnoise3(v_local * vec3(8.0, 1.81, 3.9));
				float band = 0.72 + 0.28 * smoothstep(0.63, 0.87, uv.y) - 0.31 * smoothstep(0.88, 0.98, uv.y);
				float post = 1.0 - smoothstep(0.014, 0.073, abs(abs(uv.x + reflected.x * 0.33) - 0.54));
				float bench = 1.0 - smoothstep(0.659, 0.699, uv.y + 0.021 * uv.x * uv.x);
				float grazing = pow(sat(1.0 - facing), 2.35);
				vec3 cabin = mix(vec3(0.014, 0.019, 0.024), vec3(0.061, 0.043, 0.029), bench);
				alb = cabin * (1.0 - 0.62 * post) * (0.85 + 0.3 * grit);
				emis += sky_glass * (0.076 + 0.22 * grazing) * daylight * band;
				emis += (1.0 - post) * daylight * vec3(0.087, 0.075, 0.056) * (0.12 + 0.24 * grit);
				rough = 0.178;
				spec = 0.60;
			} else {
				emis += sky_glass * (0.12 + 0.38 * pow(1.0 - facing, 3.0)) * daylight;
			}
			if (v_pane.y > 0.5) {
				vec3 ray = vec3(dot(TANGENT, VIEW), dot(-BINORMAL, VIEW), facing);
				float room_s = fract(s * 23.45 + floor(v_local.y / 2.66) * 0.42 + step(0.56, v_local.x) * 0.27);
				float offset = v_pane.y > 4.5 ? 5.0 : 1.0;
				vec4 room = room_light(v_pane - vec2(0.0, offset), ray, room_s, age);
				window_light = room.a;
				alb = room.rgb * 0.46;
				emis += room.rgb * (0.038 + 0.084 * daylight);
				rough = 0.13;
			}
			if (v_win > 0.0) {
				// a lit room (warm, a few cooler ones and a blue TV flicker) or a lamp refractor
				vec3 lc;
				float li;
				if (night_kind == NK_LAMP_WARM) {
					lc = vec3(1.0, 0.80, 0.52);
					li = 26.0;
				} else if (night_kind == NK_LAMP_MERCURY) {
					lc = vec3(0.74, 0.90, 1.0);
					li = 30.0;
				} else {
					float h = fract(s * 91.7 + floor(v_local.x * 1.1) * 0.37 + floor(v_local.y / 2.6) * 0.53);
					lc = h < 0.75 ? mix(vec3(1.0, 0.56, 0.24), vec3(1.0, 0.70, 0.40), h / 0.75) : vec3(0.95, 0.86, 0.72);
					li = night_kind == NK_HOME ? 0.39 : 0.48;
					if (h > 0.94 && night_kind == NK_HOME) {
						float tw = ambient_time >= 0.0 ? ambient_time : TIME;
						lc = vec3(0.45, 0.58, 1.0) * (0.65 + 0.35 * sin(tw * 7.3 + s * 40.0) * sin(tw * 2.9));
					}
					// drawn curtains: darker sides of the pane
					float cu = smoothstep(0.32, 0.5, abs(fract(v_uv.x * 0.83 + s * 3.0) - 0.5));
					li *= 1.0 - 0.45 * cu;
				}
				emis += lc * li * v_win * window_light;
			}
			if (g_fireball_color.w > 0.0) {
				vec3 lf = normalize(g_fireball.xyz - wp);
				vec3 rf = reflect(vdir, nw);
				float gl = pow(max(dot(rf, lf), 0.0), 24.0);
				emis += g_fireball_color.rgb * gl * min(g_fireball_color.w * 0.3, 60.0);
			}
		}
		if (v_glass > 0.0) {
			// Retain the warm room for the first few frames, then catch a
			// cold highlight on the broken edges as the fragments turn.
			float facet = v_tint.r;
			float transition = v_glass;
			float edge = pow(sat(1.0 - abs(dot(nw, vdir))), 2.7);
			float bevel = 0.0;
			if (v_pane.y > 4.5) {
				vec3 bary = vec3(v_uv, 1.0 - v_uv.x - v_uv.y);
				vec3 px = max(fwidth(bary), vec3(0.0001));
				vec3 d = bary / px;
				bevel = 1.0 - smoothstep(0.11, 0.94, min(d.x, min(d.y, d.z)));
				bevel *= 1.0 - smoothstep(0.12, 0.68, max(px.x, max(px.y, px.z)));
			}
			vec3 refl = reflect(vdir, nw);
			float bright = pow(sat(dot(refl, g_sun_dir)), 29.0);
			float noon = smoothstep(-0.14, 0.27, g_sun_dir.y) * (1.0 - 0.966 * g_night);
			float colour = smoothstep(-0.047, 0.136, refl.y);
			vec3 sheen = mix(vec3(0.193, 0.161, 0.116), vec3(0.186, 0.339, 0.523), colour);
			vec3 shadow = mix(vec3(0.018, 0.031, 0.033), vec3(0.134, 0.084, 0.046), facet);
			vec3 rim = vec3(0.69, 0.87, 0.94) * (0.32 * edge + bright * 4.7 + bevel * (0.33 + 0.63 * facet));
			vec3 skylight = noon * (sheen * (0.09 + 0.29 * facet + 0.25 * edge) + rim);
			float ambient = 0.56 + 0.37 * sin(13.6 * v_local.y + 3.1 * v_local.x + 14.0 * facet);
			alb = mix(alb, shadow * ambient, transition);
			emis = mix(emis, skylight + vec3(0.21, 0.069, 0.018) * v_inner * ambient, transition);
			rough = mix(rough, 0.09, transition);
			spec = mix(spec, 0.82, transition);
			metal = 0.0;
		}
	}

	// ---- thermal: blistered paint and scorch on the side that faced the fireball (thermal line of
	// sight: faces turned away from the burst keep their paint, so the char line follows the corners)
	float face = smoothstep(-0.05, 0.2, v_face);
	if (v_blister > 0.0) {
		float bl = v_blister * face;
		float sp = vnoise3(v_local * 3.1 + s * 17.0) * 0.65 + vnoise3(v_local * 9.7 + s * 5.0) * 0.35;
		float spot = smoothstep(0.62 - 0.22 * bl, 0.74 - 0.18 * bl, sp) * bl;
		alb = mix(alb, alb * vec3(0.30, 0.27, 0.24), spot * 0.85);
		alb = mix(alb, alb * vec3(1.05, 0.97, 0.86), bl * 0.35);
		rough = mix(rough, 0.95, bl);
		nxy += (vec2(vnoise3(v_local * 23.0), vnoise3(v_local * 23.0 + 7.0)) - 0.5) * 0.35 * bl;
	}
	float chr = v_char * face;
	alb = mix(alb, vec3(0.03, 0.026, 0.022), chr * 0.92);
	rough = mix(rough, 1.0, chr);
	metal *= 1.0 - chr;

	// ---- fire behind the windows (curtains, upholstery): an orange flickering room
	if (v_inner > 0.001 && (role == R_GLASS || role == R_WINDOW_L2) && v_glass < 1.0) {
		vec3 fq = vec3(wp.x * 2.1, wp.y * 1.2 - age * 1.7, wp.z * 2.1) + s * 37.0;
		float n1 = vnoise3(fq);
		float flick = 0.7 + 0.3 * sin(age * 13.0 + s * 50.0 + wp.x * 0.9);
		float tongues = smoothstep(0.38, 0.83, n1 + 0.32 * vnoise3(fq * 3.7));
		emis += mix(vec3(1.0, 0.17, 0.017), vec3(1.0, 0.47, 0.11), tongues) * v_inner
			* (0.19 + 1.74 * tongues) * flick * window_light * fire_gain * (1.0 - v_glass);
	}
	// ---- burning: the surface chars near-black; flames lick up from the lower parts in patches;
	// embers glow only in the cracks and on faces turned up (a burning heap), flickering and dying
	// down with the fuel (review c1: no glowing "lava boxes", no ember speckle on poles)
	if (v_burn > 0.001 && role != R_GLASS && role != R_WINDOW_L2) {
		vec3 fq = vec3(wp.x * 1.3, wp.y * 0.45 - age * 2.3, wp.z * 1.3) + s * 37.0;
		float n1 = vnoise3(fq);
		float n2 = vnoise3(fq * 2.6 + vec3(0.0, -age * 1.9, 0.0));
		float tongue = smoothstep(0.66, 0.92, n1 * 0.7 + n2 * 0.42);
		float low = exp(-max(v_hgt, 0.0) / (v_free > 0.5 ? 1.2 : 3.0));
		float flick = 0.75 + 0.25 * sin(age * 11.0 + s * 50.0 + wp.x * 0.7);
		vec3 fcol = mix(vec3(1.0, 0.30, 0.05), vec3(1.0, 0.62, 0.22), n2);
		float vert = 1.0 - 0.85 * smoothstep(0.5, 0.85, nw.y);
		float mask = (0.4 + 0.6 * face) * vert * (v_free > 0.5 ? 0.35 : 1.0);
		float fuel = fire_cls == FC_VEG ? 1.8 : 0.58;
		emis += fcol * tongue * low * mask * v_burn * flick * fuel * fire_gain;
		float upf = smoothstep(0.35, 0.8, nw.y);
		float crev = 1.0 - smoothstep(0.08, 0.3, dot(texture(albedo_arr, tuv).rgb, vec3(0.3, 0.5, 0.2)));
		float en = vnoise3(wp * 2.3 + s * 11.0) * 0.7 + vnoise3(wp * 7.1 - vec3(0.0, age * 0.15, 0.0)) * 0.3;
		float em = smoothstep(0.58, 0.85, en) * max(upf * (0.6 + 0.4 * (1.0 - smoothstep(0.0, 1.5, v_hgt))), crev * 0.7);
		float pulse = 0.65 + 0.35 * sin(age * 2.7 + en * 23.0 + s * 9.0);
		// standing poles, fences and towers (FC_WOOD) char and flame at the foot, without ember speckle
		em *= (fire_cls == FC_WOOD && v_free < 0.5) ? 0.0 : 1.0;
		emis += vec3(1.0, 0.17, 0.024) * em * v_burn * pulse * 0.48 * fire_gain;
		alb = mix(alb, vec3(0.03, 0.026, 0.022), 0.9 * sat(v_burn * 1.5));
		rough = mix(rough, 1.0, v_burn);
	}

	// ---- fireball light (v2.2): the FireKey light carries the irradiance at the camera along the
	// camera ray (with shadows); this tops it up to the true inverse-square irradiance and direction
	// at this point (objects near ground zero get many times the camera's light)
	if (g_fb_irr.w > 0.0 && g_fb_light.w > 0.0) {
		vec3 lw;
		float e = atm_fb_irradiance(wp, lw);
		float e_ref = g_fb_irr.w;
		float ndl_t = max(dot(nw, lw), 0.0);
		float ndl_r = max(dot(nw, g_fb_light.xyz), 0.0);
		float top = e * atm_fb_knee(e) * ndl_t - e_ref * atm_fb_knee(e_ref) * ndl_r;
		vec3 fcol = g_fb_irr.rgb / e_ref;
		emis += alb * fcol * max(top, 0.0) * ATM_SUN_ENERGY * flash_tint_gain;
	}

	// ---- engulfed by the fireball: black glassy remains, glowing for a while
	if (v_oblit > 0.0) {
		alb = mix(alb, vec3(0.025, 0.02, 0.018), v_oblit);
		rough = mix(rough, 0.5, v_oblit);
		emis += vec3(1.0, 0.25, 0.05) * 5.0 * v_oblit * exp(-max(age, 0.0) / 25.0) * (0.6 + 0.4 * vnoise3(wp * 0.4));
	}
	if (debug_lod >= 0.0) {
		alb = mix(alb, debug_lod < 0.5 ? vec3(0.8, 0.1, 0.1) : (debug_lod < 1.5 ? vec3(0.1, 0.7, 0.1) : vec3(0.1, 0.2, 0.9)), 0.6);
	}

	if (role == R_FOUND && layer == 11) {
		vec2 uv = vec2(v_local.x + v_local.z, v_local.y);
		float pits = vnoise3(vec3(uv * 16.0, s * 12.0));
		float base = 0.79 + 0.31 * pits;
		float seam = coach_line(fract(uv.x * 0.86) - 0.5, 0.004, max(fwidth(uv.x) * 0.51, 0.003));
		alb = mix(alb, vec3(0.271, 0.234, 0.197) * base, 0.43) * (1.0 - 0.28 * seam);
		float sand = smoothstep(-0.09, 0.28, v_hgt);
		emis += alb * (0.048 + 0.081 * sand) * (1.0 - g_night) * (1.0 - 0.89 * v_oblit);
	}
	if (role == R_GROUND) {
		// streets and driveways are as matt as the terrain around them: no mirror glare of the low
		// fireball across the road (the terrain beside it has none either)
		rough = max(rough, 0.95);
		spec = 0.15;
	}
#ifdef RV2_VEG
	spec = 0.0;
	if (role == R_TRUNK && !solid_leaf) {
		rough = 0.97;
		metal = 0.0;
		emis += alb * g_ambient.rgb * g_ambient.w * 0.57 * (1.0 - v_char);
	}
#endif
	ALBEDO = alb;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = spec;
	AO = ao;
	AO_LIGHT_AFFECT = 0.3;
	NORMAL_MAP = vec3(nxy, 1.0);
	EMISSION = emis;
	FOG = atm_fog(CAMERA_POSITION_WORLD, wp);
}
#endif

class_name VideoOverlay
extends Control
## v2 video overlays drawn over a 3D view (docs/v2/VIDEO_TOOLS.md): damage-zone rings on the
## ground with physics labels, a height scale beside the cloud (a size bar in the fireball view),
## the countdown to light / heat / ground shock / blast at the camera, and the microsecond timecode
## (a one-line badge, or the full panel with the light curve).
## mode "full" draws over the main view; mode "panel" draws one split-view panel (title on a plate
## and a compact countdown for that panel's camera). Everything shown is a function of the explosion
## age.
##
## Layout is resolution independent: every size below is in pixels of a 1920x1080 frame and is
## multiplied by k = viewport height / 1080 x VideoSettings.overlay_scale, so a 720p preview, a 2K
## and a 4K render show the same layout. The countdown and the timecode go into the corners the
## director chose away from the shot's subject and the burst (`corners`).

const UiTheme = preload("res://scripts/ui/ui_theme.gd")

const C_TEXT := Color(0.86, 1.0, 0.9)
const C_SHADOW := Color(0.0, 0.0, 0.0, 0.85)
const C_PANEL := Color(0.008, 0.032, 0.026, 0.86)
const C_PLATE := Color(0.008, 0.021, 0.018, 0.85)
const C_EDGE := Color(0.32, 0.88, 0.48, 0.55)
const C_FRONT := Color(1.0, 1.0, 1.0)
const C_TOP := Color(1.0, 0.76, 0.3)

## sizes on the 1080p canvas (YouTube: labels >= 24 px, countdown >= 32 px, timecode >= 60 px)
const F_LABEL := 24
const F_AXIS := 22
const F_ROW := 28
const F_VALUE := 34
const F_TITLE := 26
const F_TC := 64
const F_TC_BADGE := 60
const F_TC_SUB := 28
const F_COMPACT := 24
const MARGIN := 36.0
const PAD := 18.0
## a ring narrower than this on screen (minor axis, 1080p px) is drawn as a bracket on the ground line
const RING_MIN_PX := 20.0
const KPA_PER_PSI := 6.894757

## height markers: id, height (m); the tropopause comes from the site (VideoDirector)
const MARKERS := [["house", 7.0], ["liberty", 93.0], ["eiffel", 330.0], ["burj", 828.0], ["everest", 8849.0],
	["airliner", 10700.0], ["stratopause", 50000.0]]

var mode := "full"
## set by the director every frame
var cam: Camera3D
var ctx: Dictionary = {}
var age := 0.0
var has_explosion := false
var rate := 1.0
## age step of the last frame (s), shown in slow motion
var last_step := 0.0
var show_rings := false
var show_scale := false
var show_countdown := false
## "off" | "badge" (one line) | "full" (panel with the light curve)
var tc_mode := "off"
## the timecode shows the time at the camera (age - slant / c) instead of the age at the burst
var tc_at_camera := false
## slant distance of the camera from the burst (m), for tc_at_camera
var cam_slant := 0.0
var view_label := ""
var mic_label := ""
## countdown target: DamageZones.point_state() of the camera position (empty = no panel)
var point: Dictionary = {}
var panel_title := ""
## split panel: the side of the frame the panel sits on ("l" / "r"); its title and countdown go to
## the outer corners (the middle of the frame holds the shared timecode badge)
var panel_side := "l"
## corner of each panel: "tl" | "tr" | "bl" | "br" | "bc" (bottom centre) | "c" (centre)
var corners := {"countdown": "tr", "timecode": "bl"}
## the fireball view: the height scale becomes a size bar next to the ball
var size_bar := false
## the director's per-shot stage (DamageZones.stage_key) and the explosion's own stage (fallback)
var stage_key := ""

## scale of the 1080p layout to this viewport (set at the start of every _draw)
var k := 1.0
var _labels: Array[Rect2] = []
var _last_rect := Rect2()
var _ring_strokes: Array = []
var _curve_source: ExplosionProfile
var _curve_values := PackedFloat64Array()
var _curve_max := 1.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Layout scale: the height of the whole frame (the root viewport: the output size in Movie Maker,
## the 1080p base canvas in the game) over 1080, times the user's --overlay_scale.
static func layout_scale(vp_h: float) -> float:
	return maxf(vp_h, 1.0) / 1080.0 * clampf(VideoSettings.overlay_scale, 0.25, 4.0)


# ------------------------------------------------------------------ text helpers

func _font(bold: bool = false) -> Font:
	return UiTheme.font(bold)


func _fs(base: float) -> int:
	return maxi(int(roundf(base * k)), 7)


func _fit(text: String, base: float, width: float, bold := false) -> int:
	var fs := _fs(base)
	while fs > 7 and _tw(text, fs, bold) > width:
		fs -= 1
	return fs


func _text(pos: Vector2, s: String, size: int, col: Color, bold: bool = false, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var f := _font(bold)
	var p := pos
	if align == HORIZONTAL_ALIGNMENT_RIGHT:
		p.x -= f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	elif align == HORIZONTAL_ALIGNMENT_CENTER:
		p.x -= f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x * 0.5
	draw_string_outline(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, maxi(3, size / 6), C_SHADOW)
	draw_string(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, col)


## Text on a translucent dark plate (labels over bright sky and ground); returns the plate.
func _text_box(pos: Vector2, s: String, size: int, col: Color, bold: bool = false, right := false, reserve := false) -> Rect2:
	var w := _tw(s, size, bold)
	var p := pos - Vector2(w, 0.0) if right else pos
	var box := Rect2(p + Vector2(-5.0 * k, -size * 0.98), Vector2(w + 10.0 * k, size * 1.36))
	draw_rect(box, C_PLATE)
	_text(p, s, size, col, bold)
	if reserve:
		_labels.append(box)   # (later flags, e.g. the ring labels, are placed around it)
	return box


## The plate _text_box would draw for these arguments (without drawing it).
func _box_at(pos: Vector2, s: String, size: int, bold := false, right := false) -> Rect2:
	var w := _tw(s, size, bold)
	var p := pos - Vector2(w, 0.0) if right else pos
	return Rect2(p + Vector2(-5.0 * k, -size * 0.98), Vector2(w + 10.0 * k, size * 1.36))


## True when the box is on screen and clear of the panels and labels placed so far.
func _box_free(box: Rect2) -> bool:
	if box.position.x < 0.0 or box.position.y < 0.0 or box.end.x > size.x or box.end.y > size.y:
		return false
	for o: Rect2 in _labels:
		if o.intersects(box):
			return false
	return true


## Pieces of a line along one axis (horizontal at y = at from a to b, or vertical at x = at) that do
## not run under the panels and plates placed so far (and the extra boxes): the lines are broken
## around them instead of showing through the translucent plates (review c2: the bracket lines
## crossed their own labels and the timecode panel).
func _free_spans(a: float, b: float, at: float, vertical := false, extra: Array = []) -> Array:
	var spans: Array = [Vector2(minf(a, b), maxf(a, b))]
	var boxes: Array = []
	boxes.append_array(_labels)
	boxes.append_array(extra)
	for o: Rect2 in boxes:
		var lo := o.position.y if vertical else o.position.x
		var hi := o.end.y if vertical else o.end.x
		var c0 := o.position.x if vertical else o.position.y
		var c1 := o.end.x if vertical else o.end.y
		if at < c0 or at > c1:
			continue
		var out: Array = []
		for sp: Vector2 in spans:
			if hi <= sp.x or lo >= sp.y:
				out.append(sp)
				continue
			if lo > sp.x:
				out.append(Vector2(sp.x, lo))
			if hi < sp.y:
				out.append(Vector2(hi, sp.y))
		spans = out
	return spans


func _tw(s: String, size: int, bold: bool = false) -> float:
	return _font(bold).get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


## Time interval with a sensible unit: µs below 1 ms, ms below 1 s.
static func fmt_dt(s: float) -> String:
	var a := absf(s)
	if a < 1.0e-3:
		return UiTheme.fmt_fixed(a * 1.0e6, 1 if a < 1.0e-4 else 0) + " " + Game.tr_key("unit.us")
	if a < 1.0:
		return UiTheme.fmt_fixed(a * 1.0e3, 1 if a < 0.1 else 0) + " " + Game.tr_key("unit.ms")
	if a < 100.0:
		return UiTheme.fmt_fixed(a, 1 if a >= 10.0 else 2) + " " + Game.tr_key("unit.s")
	return UiTheme.fmt_fixed(a, 0) + " " + Game.tr_key("unit.s")


## Decade label of the light-curve axis (10 µs, 100 µs, 1 ms ... 10 s): integers, one style.
static func fmt_decade(d: int) -> String:
	if d < -3:
		return str(roundi(pow(10.0, d + 6))) + " " + Game.tr_key("unit.us")
	if d < 0:
		return str(roundi(pow(10.0, d + 3))) + " " + Game.tr_key("unit.ms")
	return str(roundi(pow(10.0, d))) + " " + Game.tr_key("unit.s")


## Timecode "T+ 0,012 345 s": six decimals grouped in threes (milli / micro).
static func fmt_timecode(t: float) -> String:
	var us := int(roundf(absf(t) * 1.0e6))
	var whole := us / 1000000
	var frac := us % 1000000
	var dec := "," if Game.lang == "ru" else "."
	var ip := UiTheme.fmt_fixed(float(whole), 0)
	var fs := "%06d" % frac
	return ("−" if t < 0.0 else "") + ip + dec + fs.substr(0, 3) + " " + fs.substr(3, 3)


## Overpressure in both units: "32 кПа (4,7 psi)" in Russian, "4.7 psi (32 kPa)" in English.
static func fmt_p(p_psi: float) -> String:
	var kpa := p_psi * KPA_PER_PSI
	var ks := UiTheme.fmt_sig(kpa, 2) if kpa < 10.0 else UiTheme.fmt_fixed(kpa, 0)
	var ps := UiTheme.fmt_sig(p_psi, 2) if p_psi < 10.0 else UiTheme.fmt_fixed(p_psi, 0)
	if p_psi > 0.0 and p_psi < 0.01:
		ps = "< 0" + ("," if Game.lang == "ru" else ".") + "01"
	if Game.lang == "ru":
		return ks + " " + Game.tr_key("unit.kpa") + " (" + ps + " psi)"
	return ps + " psi (" + ks + " " + Game.tr_key("unit.kpa") + ")"


# ------------------------------------------------------------------ projection

func _cam_ok() -> bool:
	return cam != null and is_instance_valid(cam) and cam.is_inside_tree()


func _depth(p: Vector3) -> float:
	var xf := cam.global_transform
	return (p - xf.origin).dot(-xf.basis.z)


## Screen polyline segments of a world polyline, clipped at the near plane.
func _project_poly(pts: PackedVector3Array, closed: bool) -> Array:
	var segs: Array = []
	var cur := PackedVector2Array()
	var eps := maxf(cam.near * 4.0, 0.5)
	var n := pts.size()
	var last := n if closed else n - 1
	for i in last:
		var a := pts[i]
		var b := pts[(i + 1) % n]
		var da := _depth(a)
		var db := _depth(b)
		if da < eps and db < eps:
			if cur.size() > 1:
				segs.append(cur)
			cur = PackedVector2Array()
			continue
		var pa := a
		var pb := b
		if da < eps:
			pa = a.lerp(b, (eps - da) / (db - da))
		if db < eps:
			pb = a.lerp(b, (eps - da) / (db - da))
		var sa := cam.unproject_position(pa)
		var sb := cam.unproject_position(pb)
		if cur.is_empty() or da < eps:
			if cur.size() > 1:
				segs.append(cur)
			cur = PackedVector2Array([sa])
		cur.append(sb)
		if db < eps:
			if cur.size() > 1:
				segs.append(cur)
			cur = PackedVector2Array()
	if cur.size() > 1:
		segs.append(cur)
	return segs


func _on_screen(p: Vector2, margin: float = 0.0) -> bool:
	return p.x >= margin and p.y >= margin and p.x <= size.x - margin and p.y <= size.y - margin


## Places a label of size (w, h) as a flag next to the anchor point: above it to the right, else
## the nearest free slot stepping up and down (right of the anchor, then left of it) that stays on
## screen and clear of the panels and earlier labels (review c2: the map's ring flags were pushed up
## past the countdown panel and piled on each other at the top edge). Returns the text baseline
## position; the label's rect is left in _last_rect (for the leader line).
func _place_label(anchor: Vector2, w: float, h: float) -> Vector2:
	var step := h + 3.0 * k
	var lo := Vector2(4.0, 4.0)
	var hi := Vector2(maxf(size.x - w - 4.0, 4.0), maxf(size.y - h - 4.0, 4.0))
	var first := Rect2()
	var found := false
	for n in 25:
		# 0, -1, +1, -2, +2 ... rows from the flag above the anchor; the rows below start under it
		var m := (n + 1) / 2
		var y := anchor.y - 22.0 * k - h - float(m) * step
		if n % 2 == 1:
			y = anchor.y + 22.0 * k + float(m - 1) * step
		for x: float in [anchor.x + 8.0 * k, anchor.x - 8.0 * k - w]:
			var r := Rect2(Vector2(clampf(x, lo.x, hi.x), y), Vector2(w, h))
			if y < lo.y or y > hi.y:
				continue
			if n == 0 and x == anchor.x + 8.0 * k:
				first = r
			var hit := r.has_point(anchor)
			for o: Rect2 in _labels:
				if hit:
					break
				hit = o.intersects(r)
			if not hit:
				first = r
				found = true
				break
		if found:
			break
	if not found and not first.has_area():
		first = Rect2(Vector2(clampf(anchor.x + 8.0 * k, lo.x, hi.x), clampf(anchor.y - 22.0 * k - h, lo.y, hi.y)), Vector2(w, h))
	_labels.append(first)
	_last_rect = first
	return first.position + Vector2(5.0 * k, h * 0.76)


# ------------------------------------------------------------------ panel geometry

## Top-left corner of a panel of size sz in the given corner of this control.
func corner_pos(corner: String, sz: Vector2) -> Vector2:
	var m := MARGIN * k
	match corner:
		"tl":
			return Vector2(m, m)
		"tr":
			return Vector2(size.x - m - sz.x, m)
		"bl":
			return Vector2(m, size.y - m - sz.y)
		"br":
			return Vector2(size.x - m - sz.x, size.y - m - sz.y)
		"bc":
			return Vector2((size.x - sz.x) * 0.5, size.y - m - sz.y)
		"tc":
			return Vector2((size.x - sz.x) * 0.5, m)
		"c":
			return (size - sz) * 0.5
	return Vector2(m, m)


## Panel sizes on the 1080p canvas (unscaled), used by the director's corner layout too.
static func countdown_size_1080(rows: int) -> Vector2:
	return Vector2(640.0, PAD * 2.0 + 72.0 + rows * 50.0 + 40.0)


static func strip_size(vp: Vector2, scale: float) -> Vector2:
	return Vector2(minf(vp.x - 2.0 * MARGIN * scale, 1650.0 * scale), 96.0 * scale)


static func timecode_size_1080(tc: String, thermal: bool) -> Vector2:
	if tc == "badge":
		return Vector2(760.0, 92.0)
	return Vector2(700.0, 150.0 + (200.0 if thermal else 0.0))


func _rows_count() -> int:
	return _countdown_rows().size() if not point.is_empty() else 4


func _thermal() -> bool:
	var prof: ExplosionProfile = ctx.get("prof")
	return prof != null and prof.nuclear and not prof.is_column_kind()


# ------------------------------------------------------------------ drawing

func _draw() -> void:
	_labels.clear()
	k = layout_scale(get_viewport_rect().size.y)
	if mode == "panel":
		_draw_panel_mode()
		return
	if ctx.is_empty():
		return
	# the panels first: the scale and the ring flags are placed around them
	var cd_rect := Rect2()
	var tc_rect := Rect2()
	var strip := bool(corners.get("strip", false))
	if show_countdown and not point.is_empty():
		var sz := strip_size(size, k) if strip else countdown_size_1080(_rows_count()) * k
		cd_rect = Rect2(corner_pos(String(corners.get("countdown", "tr")), sz), sz)
		_labels.append(cd_rect.grow(6.0 * k))
	if tc_mode != "off":
		var sz2 := timecode_size_1080(tc_mode, _thermal()) * k
		if tc_mode == "badge":
			# Cut the ring paths at the visible border, including a changing
			# number of digits when we enter and leave slow motion.
			sz2.x = _badge_width()
		var c2 := String(corners.get("timecode", "bl"))
		tc_rect = Rect2(corner_pos(c2, sz2), sz2)
		if cd_rect.has_area() and tc_rect.intersects(cd_rect):
			# same side: stack the timecode under / over the countdown
			if c2.begins_with("t"):
				tc_rect.position.y = cd_rect.end.y + 12.0 * k
			else:
				tc_rect.position.y = cd_rect.position.y - tc_rect.size.y - 12.0 * k
		_labels.append(tc_rect.grow(6.0 * k))
	if _cam_ok():
		if size_bar:
			_draw_size_bar()
		elif show_scale:
			_draw_scale()
		if show_rings:
			_draw_rings()
	if cd_rect.has_area():
		if strip:
			_draw_strip(cd_rect)
		else:
			_draw_countdown(cd_rect)
	if tc_rect.has_area():
		if tc_mode == "badge":
			_draw_badge(tc_rect)
		else:
			_draw_timecode(tc_rect)


func _ring_points(gz: Vector3, r: float, n: int) -> PackedVector3Array:
	var pts := PackedVector3Array()
	pts.resize(n)
	for i in n:
		var a := TAU * float(i) / float(n)
		var x := gz.x + cos(a) * r
		var z := gz.z + sin(a) * r
		pts[i] = Vector3(x, TerrainMath.height(x, z) + 0.6, z)
	return pts


## Screen extent of a projected ring (the minor axis of its ellipse): the smaller side of the
## bounding box of its points in front of the camera (0 when it is behind the camera).
func ring_minor_px(gz: Vector3, r: float) -> float:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	var n := 0
	for p: Vector3 in _ring_points(gz, r, 48):
		if _depth(p) <= maxf(cam.near * 4.0, 0.5):
			continue
		var s := cam.unproject_position(p)
		lo = lo.min(s)
		hi = hi.max(s)
		n += 1
	if n < 24:
		return INF   # the camera is inside / above the ring: it reads as a ring
	return minf(hi.x - lo.x, hi.y - lo.y)


func _draw_ring(gz: Vector3, r: float, col: Color, width: float, label: String, dashed: bool) -> void:
	var segs := _project_poly(_ring_points(gz, r, 192), true)
	_ring_strokes.append([segs, col, width, dashed])
	if label == "":
		return
	var best := Vector2(-1.0, -1.0)
	var fs := _fs(F_LABEL)
	var lw := _tw(label, fs) + 10.0 * k
	for s: PackedVector2Array in segs:
		for p: Vector2 in s:
			if _on_screen(p, 6.0) and p.x <= size.x - lw * 0.5 and p.y > size.y * 0.12 and p.x > best.x:
				best = p
	if label != "" and best.x >= 0.0:
		draw_circle(best, 5.0 * k, col)
		var pos := _place_label(best, lw, fs * 1.36)
		var lc := Color(col.r, col.g, col.b, maxf(col.a, 0.85))
		var lr := _last_rect
		var tip := Vector2(clampf(best.x, lr.position.x, lr.end.x), clampf(best.y, lr.position.y, lr.end.y))
		draw_line(best, tip, Color(lc, 0.6), maxf(1.5 * k, 1.0), true)
		_text_box(pos, label, fs, lc, false)


## Cut the actual line geometry at every reserved plate. Drawing the labels last
## still lets a bright ring shine through their translucent backgrounds.
static func clip_paths(paths: Array, boxes: Array[Rect2], pad: float) -> Array:
	var result := paths
	for box: Rect2 in boxes:
		var b := box.grow(pad)
		var polygon := PackedVector2Array([b.position, Vector2(b.end.x, b.position.y),
			b.end, Vector2(b.position.x, b.end.y)])
		var next := []
		for path: PackedVector2Array in result:
			if path.size() < 2:
				continue
			next.append_array(Geometry2D.clip_polyline_with_polygon(path, polygon))
		result = next
	return result


func _stroke_rings() -> void:
	for info: Array in _ring_strokes:
		var c: Color = info[1]
		var width := maxf(1.0, float(info[2]))
		var border := width + maxf(1.4, 2.4 * k)
		for path: PackedVector2Array in clip_paths(info[0], _labels, 4.0 * k):
			if path.size() < 2:
				continue
			if bool(info[3]):
				if path.size() % 2:
					path.resize(path.size() - 1)
				draw_multiline(path, Color(C_SHADOW, 0.42), border, true)
				draw_multiline(path, c, width, true)
			else:
				draw_polyline(path, Color(C_SHADOW, 0.54), border, true)
				draw_polyline(path, c, width, true)
	_ring_strokes.clear()


func _map_name(zone: Dictionary) -> String:
	var text := Game.tr_key("zone." + String(zone["id"]))
	# The legend has a dedicated distance column. Use the existing localized
	# event caption and leave the full technical label on individual flags.
	if text.begins_with("{p}: "):
		return text.trim_prefix("{p}: ")
	if text.contains(" ({q}"):
		return text.get_slice(" ({q}", 0)
	return text


func _map_legend(rows: Array) -> void:
	if rows.is_empty():
		return
	var pad := PAD * k
	var line := 43.0 * k
	var span := minf(670.0 * k, size.x * 0.36)
	var box := Rect2(Vector2.ONE * MARGIN * k, Vector2(span, line * (rows.size() + 1) + pad))
	if not _box_free(box):
		return
	_labels.append(box)
	draw_rect(box, Color(C_PANEL, 0.93))
	var x := box.position.x + pad
	var xr := box.end.x - pad
	var y := box.position.y + line * 0.85
	var title := Game.tr_key("map.legend")
	_text(Vector2(x, y), title, _fit(title, F_TITLE, 0.72 * span, true), UiTheme.GREEN_BRIGHT, true)
	_text(Vector2(xr, y), Game.tr_key("map.radius"), _fs(F_LABEL), UiTheme.GREEN, false, HORIZONTAL_ALIGNMENT_RIGHT)
	var space := span - 2.0 * pad
	draw_line(Vector2(x, y + pad * 0.6), Vector2(xr, y + pad * 0.6), C_EDGE, maxf(1.0, k))
	for row: Array in rows:
		y += line
		var color: Color = row[0]
		var center := Vector2(x, y - _fs(F_LABEL) * 0.32)
		var end := center + Vector2(32.0 * k, 0.0)
		if bool(row[3]):
			draw_line(center, end, color, 4.0 * k, true)
			draw_circle((center + end) * 0.5, 6.0 * k, color)
		else:
			draw_dashed_line(center, end, color, 3.0 * k, 7.0 * k, true, true)
		_text(Vector2(end.x + 14.0 * k, y), row[1], _fit(row[1], F_LABEL, space * 0.66), C_TEXT)
		_text(Vector2(xr, y), row[2], _fit(row[2], F_LABEL, space * 0.23, true), color, true, HORIZONTAL_ALIGNMENT_RIGHT)


func _map_scale(gz: Vector3) -> void:
	if _depth(gz) < 1.0:
		return
	var right := cam.global_transform.basis.x
	var cp := cam.unproject_position(gz)
	var px_per_m := absf(cam.unproject_position(gz + right * 100.0).x - cp.x) / 100.0
	if px_per_m <= 0.0:
		return
	var distance := scale_length(size.x * 0.20 / px_per_m)
	var span := distance * px_per_m
	var label := Game.tr_key("map.scale") + " · " + UiTheme.fmt_dist_m(distance)
	var fs := _fs(F_LABEL)
	var sz := Vector2(maxf(span, _tw(label, fs)) + 2.0 * PAD * k, 79.0 * k)
	var box := Rect2(corner_pos("br", sz), sz)
	if not _box_free(box):
		return
	_labels.append(box)
	draw_rect(box, C_PLATE)
	var mid := box.get_center().x
	var y := box.position.y + 24.0 * k
	var l := mid - span * 0.5
	for i in 4:
		var p := Vector2(l + span * 0.25 * i, y)
		draw_rect(Rect2(p, Vector2(span * 0.25, 7.0 * k)), C_TEXT if i % 2 == 0 else UiTheme.GREEN_DIM)
	for x: float in [l, mid, l + span]:
		draw_line(Vector2(x, y - 9.0 * k), Vector2(x, y + 9.0 * k), C_TEXT, maxf(k * 2.0, 1.0), true)
	_text(Vector2(mid, box.end.y - PAD * k), label, fs, C_TEXT, false, HORIZONTAL_ALIGNMENT_CENTER)


func _zone_text(z: Dictionary) -> String:
	var txt := Game.tr_key("zone." + String(z["id"]))
	if String(z["unit"]) == "cal":
		txt = txt.format({"q": UiTheme.fmt_sig(float(z["value"]), 2)})
	elif String(z["unit"]) == "psi":
		txt = txt.format({"p": fmt_p(float(z["value"]))})
	return txt + " · " + UiTheme.fmt_dist_m(float(z["r"]))


func _draw_rings() -> void:
	var prof: ExplosionProfile = ctx["prof"]
	var gz: Vector3 = ctx["gz"]
	var zones: Array = ctx.get("zones", [])
	var thin: Array = []
	var map := VideoSettings.view == "map"
	var rows: Array = []
	for z: Dictionary in zones:
		var reached := has_explosion and age >= float(z["t"])
		var c: Color = z["color"]
		c.a = 0.95 if reached else 0.5
		var r := float(z["r"])
		if map:
			rows.append([Color(c, 1.0).lightened(0.20), _map_name(z), UiTheme.fmt_dist_m(r), reached])
		elif ring_minor_px(gz, r) < RING_MIN_PX * k:
			thin.append([z, c, reached])
			continue
		_draw_ring(gz, r, c, (3.2 if reached else 2.0) * k, "" if map else _zone_text(z), not reached)
	if not thin.is_empty():
		_draw_ring_brackets(gz, thin)
	# the shock front itself, with the overpressure it carries now
	if has_explosion and age > 0.0:
		# (the rendered front, DamageZones.front_radius, with the v2 overpressure_at it carries there;
		# review c2 #2)
		var rs := DamageZones.front_radius(prof, age)
		var max_r := 0.0
		for z2: Dictionary in zones:
			max_r = maxf(max_r, float(z2["r"]))
		if rs > 1.0 and rs < max_r * 1.6 and ring_minor_px(gz, rs) >= RING_MIN_PX * k:
			var p := DamageZones.overpressure(prof, rs)
			var txt2 := Game.tr_key("zone.front").format({"p": fmt_p(p)})
			_draw_ring(gz, rs, Color(C_FRONT, 0.9), 2.6 * k, "" if map else txt2, false)
			if map:
				rows.append([C_FRONT, Game.tr_key("map.front") + " · " + fmt_p(p), UiTheme.fmt_dist_m(rs), true])
	if map:
		_map_legend(rows)
		_map_scale(gz)
	_stroke_rings()


## Rings seen edge-on (low cameras far away) collapse into the horizon line: instead, each is drawn
## as a bracket across ground zero on the ground line (its true width on screen), stacked below the
## horizon from the smallest to the largest, with its label at the right end; when the rows do not
## fit under the ground line (a long lens with the horizon near the bottom edge) they stack upward
## from it instead (review c2: the larger rings' brackets fell off the bottom of the zoom view).
func _draw_ring_brackets(gz: Vector3, thin: Array) -> void:
	if _depth(gz) < 1.0:
		return
	var right := cam.global_transform.basis.x
	right = Vector3(right.x, 0.0, right.z).normalized()
	var g := cam.unproject_position(gz)
	var fs := _fs(F_LABEL)
	var row := fs * 1.5
	var y := g.y + row * 0.9
	var dir := 1.0
	if y + row * float(thin.size()) > size.y - 8.0 * k and g.y - row * 0.9 - row * float(thin.size()) > size.y * 0.15:
		dir = -1.0
		y = g.y - row * 0.9
	var y_other := 0.0
	for e: Array in thin:
		var z: Dictionary = e[0]
		var c: Color = e[1]
		var reached: bool = e[2]
		var r := float(z["r"])
		var xl := cam.unproject_position(gz - right * r).x
		var xr := cam.unproject_position(gz + right * r).x
		if xr < xl:
			var t := xl
			xl = xr
			xr = t
		var label := _zone_text(z)
		var lw := _tw(label, fs)
		var xa := clampf(xl, 4.0, size.x - 4.0)
		var xb := clampf(xr, 4.0, size.x - 4.0)
		# the label right of the bracket, else left of it, else inside it (at its right end, its left
		# end, the right edge of the frame); the row moves on past the ring flags and panels already
		# placed (review c2: the crater bracket's label was drawn over the 20 psi flag in the map
		# view), and when the rows run out of the frame they stack up from above the ground line
		# (review c2: the timecode panel pushed the zoom view's rows off the bottom edge)
		var xs: Array = [xb + 10.0 * k, xa - 10.0 * k - lw, xb - lw, xa, size.x - 8.0 * k - lw]
		var tx := -1.0
		var ty := y
		for pass_i in 2:
			var d := dir if pass_i == 0 else -dir
			var yy := y if pass_i == 0 else (g.y - row * 0.9 if dir > 0.0 else g.y + row * 0.9)
			if pass_i == 1 and y_other != 0.0:
				yy = y_other
			while tx < 0.0 and yy >= fs * 1.2 and yy <= size.y - 8.0 * k:
				for x0: float in xs:
					var xc := clampf(x0, 8.0 * k, size.x - lw - 8.0 * k)
					if _box_free(_box_at(Vector2(xc, yy + fs * 0.36), label, fs)):
						tx = xc
						break
				if tx < 0.0:
					yy += row * d
			if tx >= 0.0:
				ty = yy
				if pass_i == 0:
					y = yy + row * dir
				else:
					y_other = yy - row * dir
				break
		if tx < 0.0:
			continue   # (no free row left: the bracket is left out rather than drawn over a panel)
		var y_row := y
		y = ty
		var own := _box_at(Vector2(tx, y + fs * 0.36), label, fs).grow(4.0 * k)
		var w := (3.0 if reached else 2.0) * k
		for sp: Vector2 in _free_spans(xa, xb, y, false, [own]):
			if sp.y - sp.x < 2.0 * k:
				continue
			if reached:
				draw_line(Vector2(sp.x, y), Vector2(sp.y, y), c, w, true)
			else:
				draw_dashed_line(Vector2(sp.x, y), Vector2(sp.y, y), c, w, 10.0 * k, true, true)
		for qx: float in [xa, xb]:
			if (qx == xa and xl < 4.0) or (qx == xb and xr > size.x - 4.0):
				continue   # (the ring goes on past the frame edge: no end tick there)
			var tick := Rect2(Vector2(qx - w, y - 7.0 * k), Vector2(2.0 * w, 14.0 * k))
			if _box_free(tick) and not own.intersects(tick):
				draw_line(Vector2(qx, y - 7.0 * k), Vector2(qx, y + 7.0 * k), c, w, true)
		_text_box(Vector2(tx, y + fs * 0.36), label, fs, Color(c, maxf(c.a, 0.85)), false, false, true)
		y = y_row


func _marker_list() -> Array:
	var out: Array = []
	for m: Array in MARKERS:
		out.append([String(m[0]), float(m[1])])
	out.append(["tropopause", float(ctx.get("tropopause", 12000.0))])
	out.sort_custom(func(a: Array, b: Array) -> bool: return float(a[1]) < float(b[1]))
	return out


func _free_x(x: float, w: float, y0: float, y1: float) -> bool:
	var r := Rect2(Vector2(x, y0), Vector2(w, maxf(y1 - y0, 1.0)))
	for o: Rect2 in _labels:
		if o.intersects(r):
			return false
	return true


func _draw_scale() -> void:
	var prof: ExplosionProfile = ctx["prof"]
	var gz: Vector3 = ctx["gz"]
	var ext := VideoCameras.cloud_extent(prof, maxf(age, 0.0)) if has_explosion else Vector2(0.0, 0.0)
	var final_top := maxf(float(ctx.get("final_top", prof.cloud_top)), 30.0)
	# markers relevant to this cloud: from 2 % of its final top to the first one above it
	var marks: Array = []
	var above_added := false
	for m: Array in _marker_list():
		var h: float = m[1]
		if h < final_top * 0.02:
			continue
		if h > final_top * 1.15:
			if above_added:
				break
			above_added = true
		marks.append(m)
	if marks.is_empty() or _depth(gz) < 1.0:
		return   # (ground zero behind the camera: no scale)
	# a vertical ruler in screen space beside the cloud; heights are measured over ground zero
	var right := cam.global_transform.basis.x
	right = Vector3(right.x, 0.0, right.z).normalized()
	var gz_px := cam.unproject_position(gz)
	var half_w := maxf(ext.y * 0.5, float(ctx.get("final_w", 0.0)) * 0.15)
	var hw_px := absf(cam.unproject_position(gz + right * half_w).x - gz_px.x)
	hw_px = clampf(hw_px, 40.0 * k, size.x * 0.4)
	var fs := _fs(F_LABEL)
	var lab_w := 0.0
	for m: Array in marks:
		lab_w = maxf(lab_w, _tw(Game.tr_key("marker." + String(m[0])) + " · " + UiTheme.fmt_dist_m(float(m[1])), fs))
	lab_w += 30.0 * k
	# the ruler column: right of the cloud, else left of it, else a free column at the frame edge,
	# never under the countdown / timecode panels
	var y_hi := 0.0
	var y_lo := size.y
	var x_r := gz_px.x + hw_px + 50.0 * k
	var labels_right := true
	if x_r + lab_w > size.x - 20.0 * k or not _free_x(x_r, lab_w, y_hi, y_lo):
		var x_l := gz_px.x - hw_px - 50.0 * k
		if x_l - lab_w >= 20.0 * k and _free_x(x_l - lab_w, lab_w, y_hi, y_lo):
			x_r = x_l
			labels_right = false
		else:
			# the cloud fills the frame: a fixed column at the edge, over the cloud
			x_r = size.x - lab_w - 30.0 * k
			if not _free_x(x_r, lab_w, size.y * 0.25, size.y * 0.75):
				x_r = 30.0 * k
				labels_right = true
	x_r = clampf(x_r, 20.0 * k, size.x - 20.0 * k)
	var col := Color(0.86, 0.95, 1.0, 0.9)
	var y0 := gz_px.y
	var h_top: float = float(marks[marks.size() - 1][1])
	var pt := gz + Vector3(0.0, h_top, 0.0)
	var y_top := cam.unproject_position(pt).y if _depth(pt) > 1.0 else -10.0
	for sp: Vector2 in _free_spans(clampf(y0, -10.0, size.y + 10.0), clampf(y_top, -10.0, size.y + 10.0), x_r, true):
		draw_line(Vector2(x_r, sp.x), Vector2(x_r, sp.y), col, 2.4 * k, true)
	var dir := 1.0 if labels_right else -1.0
	# the top of the explosion right now (on the cloud side of the ruler), placed before the fixed
	# markers: their labels give way to it
	if has_explosion and age > 0.0 and ext.x > 0.0:
		var p2 := gz + Vector3(0.0, ext.x, 0.0)
		if _depth(p2) > 1.0:
			var yt := cam.unproject_position(p2).y
			if yt > 10.0 * k and yt < size.y - 6.0 * k:
				# on the cloud side of the ruler; on the other side when it would leave the frame or
				# hit a panel (review c2: the ruler at the left edge pushed it off screen)
				var lab := Game.tr_key("marker.top") + " " + UiTheme.fmt_dist_m(ext.x)
				var side := -dir
				var box := _box_at(Vector2(x_r + 26.0 * k * side, yt + fs * 0.36), lab, fs, true, side < 0.0)
				if not _box_free(box):
					var box2 := _box_at(Vector2(x_r - 26.0 * k * side, yt + fs * 0.36), lab, fs, true, side > 0.0)
					if _box_free(box2) or box.position.x < 0.0 or box.end.x > size.x:
						side = -side
				var tip := Vector2(x_r + 4.0 * k * side, yt)
				var tri := PackedVector2Array([tip, tip + Vector2(16.0 * k * side, -9.0 * k), tip + Vector2(16.0 * k * side, 9.0 * k)])
				draw_colored_polygon(tri, C_TOP)
				_text_box(Vector2(tip.x + 22.0 * k * side, yt + fs * 0.36), lab, fs, C_TOP, true, side < 0.0, true)
	for m: Array in marks:
		var h: float = m[1]
		var p := gz + Vector3(0.0, h, 0.0)
		if _depth(p) < 1.0:
			continue
		var y := cam.unproject_position(p).y
		if y < 10.0 * k or y > size.y - 6.0 * k:
			continue
		var id := String(m[0])
		var c := Color(0.65, 0.85, 1.0) if id in ["tropopause", "stratopause"] else col
		var label := Game.tr_key("marker." + id) + " · " + UiTheme.fmt_dist_m(h)
		var tick := Rect2(Vector2(minf(x_r - 10.0 * k * dir, x_r + 12.0 * k * dir), y - 2.0 * k), Vector2(22.0 * k, 4.0 * k))
		if not _box_free(tick):
			continue   # (under a panel: review c2, the Eiffel tower label under the timecode panel)
		draw_line(Vector2(x_r - 10.0 * k * dir, y), Vector2(x_r + 12.0 * k * dir, y), c, 2.4 * k, true)
		if id == "tropopause":
			# the cloud spreads out under the tropopause: a dashed level across the cloud
			var xa := gz_px.x - (hw_px * 1.6 + 20.0 * k) * dir
			draw_dashed_line(Vector2(xa, y), Vector2(x_r, y), Color(c, 0.6), 2.0 * k, 12.0 * k, true, true)
		# the label only where it is free (under a panel, or where the moving cloud-top label passes
		# the marker: review c2, the top label covered "airliner cruising altitude" in zoom_tsar)
		if _box_free(_box_at(Vector2(x_r + 18.0 * k * dir, y + fs * 0.36), label, fs, false, not labels_right)):
			_text_box(Vector2(x_r + 18.0 * k * dir, y + fs * 0.36), label, fs, c, false, not labels_right, true)


## Fireball view: a horizontal size bar at the ball's distance (100 m, 200 m, 500 m, 1 km ...) under
## the ball, so the close-up has a scale even when the ground is out of the frame.
## Keep one unit through the take. The ruler itself shortens with the lens pull.
static func scale_length(want: float) -> float:
	var decade := pow(10.0, floorf(log(maxf(want, 0.001)) / log(10.0)))
	var units := want / decade
	return decade * (5.0 if units >= 5.0 else (2.0 if units >= 2.0 else 1.0))


func _draw_size_bar() -> void:
	var prof: ExplosionProfile = ctx["prof"]
	var gz: Vector3 = ctx["gz"]
	if not has_explosion or age <= 0.0:
		return
	var fs_st := prof.fireball_state(maxf(age, 1.0e-6))
	var rb := float(fs_st["radius"])
	if rb <= 0.0 or float(fs_st["opacity"]) <= 0.02 or prof.is_column_kind():
		return
	var c := gz + Vector3(0.0, float(fs_st["center_y"]), 0.0)
	if _depth(c) < 1.0:
		return
	var right := cam.global_transform.basis.x
	right = Vector3(right.x, 0.0, right.z).normalized()
	var cp := cam.unproject_position(c)
	var px_per_m := absf(cam.unproject_position(c + right * 100.0).x - cp.x) / 100.0
	if px_per_m <= 0.0:
		return
	var lock_end := maxf(float(ctx.get("hold_t", 0.0)), 0.10)
	var ref := prof.fireball_state(lock_end)
	var nice := scale_length(maxf(float(ref["radius"]), 0.20 * prof.r_fb_max) * 1.75)
	var w := nice * px_per_m
	var y := size.y - 86.0 * k
	var col := Color(0.92, 0.97, 1.0, 0.95)
	var label := UiTheme.fmt_dist_round(nice) + " · " + Game.tr_key("tc.diam").format({"d": UiTheme.fmt_dist_m(rb * 2.0)})
	var box_w := maxf(w, _tw(label, _fs(F_LABEL))) + 24.0 * k
	var box_h := 32.0 * k + _fs(F_LABEL) * 1.3
	var plate := Rect2()
	for xmid: float in [0.50, 0.70, 0.30]:
		var opt := Rect2(Vector2(size.x * xmid - 0.5 * box_w, y - 16.0 * k), Vector2(box_w, box_h))
		if _box_free(opt):
			plate = opt
			break
	if not plate.has_area():
		return
	var x0 := plate.get_center().x - w * 0.5
	_labels.append(plate)
	draw_rect(plate, C_PLATE)
	draw_line(Vector2(x0, y), Vector2(x0 + w, y), col, 3.0 * k, true)
	for x: float in [x0, x0 + w]:
		draw_line(Vector2(x, y - 10.0 * k), Vector2(x, y + 10.0 * k), col, 3.0 * k, true)
	_text(Vector2(x0 + w * 0.5, y + 12.0 * k + _fs(F_LABEL)), label, _fs(F_LABEL), col, false, HORIZONTAL_ALIGNMENT_CENTER)
	# A graduated ground tick remains legible even when the neutral-density filter
	# leaves the terrain almost black. Only show it at the ground's actual projection.
	if _depth(gz) > 0.0:
		var gy := cam.unproject_position(gz).y
		var tag := Game.tr_key("tc.ground")
		var fs := _fs(F_AXIS)
		var start := Vector2(size.x * 0.83, gy)
		var name_box := _box_at(start + Vector2(10.0 * k, 0.33 * fs), tag, fs)
		if _box_free(name_box.grow(6.0 * k)):
			draw_line(start - Vector2(98.0 * k, 0), start, col, maxf(1.0, 2.0 * k), true)
			draw_line(start - Vector2(0, 6.0 * k), start + Vector2(0, 6.0 * k), col, maxf(1.0, 2.0 * k), true)
			_text_box(start + Vector2(10.0 * k, 0.33 * fs), tag, fs, col, false, false, true)


## Countdown rows for a point (the camera): light, heat, ground shock, blast + sound.
func _countdown_rows() -> Array:
	var rows: Array = []
	var st := point
	rows.append(["light", float(st["t_light"]), Color(1.0, 0.97, 0.8)])
	if float(st["t_heat"]) > 0.0:
		rows.append(["heat", float(st["t_heat"]), Color(1.0, 0.62, 0.3)])
	if float(st["t_seismic"]) < float(st["t_blast"]) * 0.95:
		rows.append(["ground", float(st["t_seismic"]), Color(0.85, 0.75, 0.55)])
	# "and sound" only where the sound is heard (review c2 #8: after the dust cut the countdown moved to
	# camera 2 and promised the sound there, which had played at camera 1)
	rows.append(["blast" if bool(st.get("sound", true)) else "blast_only", float(st["t_blast"]), Color(1.0, 0.4, 0.32)])
	if st.has("t_audio"):
		rows.append(["audio", float(st["t_audio"]), Color(0.9, 0.86, 0.53)])
	return rows


## The value column of a countdown row: the time to go, or the arrival time once reached.
func _row_value(t_ev: float, known: bool, a: float) -> String:
	if not known:
		return fmt_dt(t_ev)
	if has_explosion and a >= t_ev:
		return "✓ T+" + fmt_dt(t_ev)
	return Game.tr_key("cd.in") + " " + fmt_dt(t_ev - a)


func _station_reading() -> String:
	var s := fmt_p(float(point["p"]))
	var q := float(point["q"])
	if q > 0.0:
		s += " · " + UiTheme.fmt_sig(q, 2) + " " + Game.tr_key("unit.cal")
	return s


func _row_progress(t_ev: float) -> float:
	if not has_explosion or age <= 0.0:
		return 0.0
	return clampf(1.0 + log(age / maxf(t_ev, 1.0e-9)) / log(1000.0), 0.0, 1.0)


func _microphone_line() -> String:
	if view_label == mic_label and bool(point.get("sound", false)):
		return Game.tr_key("cd.camera_sound" if bool(point.get("external_mic", false)) else "vid.mic_bunker")
	return Game.tr_key("cd.mic") + " · " + mic_label


## A single shallow row keeps labels off the door, eaves and flying boards.
## The picture and microphone can be different after a cut.
func _draw_strip(r: Rect2) -> void:
	var rows := _countdown_rows()
	var pad := PAD * k
	var head := r.size.x * 0.265
	var cell := (r.size.x - head) / float(rows.size())
	var x := r.position.x + pad
	var y := r.position.y
	var title := view_label + " · " + UiTheme.fmt_dist_m(float(point["ground"]))
	var mic := _microphone_line()
	var reading := _station_reading()
	var width := head - 2.0 * pad
	draw_rect(r, Color(C_PANEL, 0.92))
	draw_rect(Rect2(r.position, Vector2(5.0 * k, r.size.y)), C_EDGE)
	_text(Vector2(x, y + 29.0 * k), title, _fit(title, F_TITLE, width, true), UiTheme.GREEN_BRIGHT, true)
	_text(Vector2(x, y + 57.0 * k), mic, _fit(mic, F_LABEL, width), C_TEXT)
	_text(Vector2(x, y + 83.0 * k), reading, _fit(reading, F_AXIS, width), UiTheme.GREEN)
	var known := has_explosion or age < 0.0
	x = r.position.x + head
	width = cell - 1.50 * pad
	for row: Array in rows:
		var t: float = row[1]
		var c: Color = row[2]
		var label := Game.tr_key("cd." + String(row[0]))
		var value := _row_value(t, known, age)
		var mid := x + cell * 0.5
		var done := has_explosion and age >= t
		draw_line(Vector2(x, y + pad), Vector2(x, r.end.y - pad), Color(C_EDGE, 0.38), maxf(1.0, k))
		_text(Vector2(mid, y + 32.0 * k), label, _fit(label, F_LABEL, width), c, false, HORIZONTAL_ALIGNMENT_CENTER)
		_text(Vector2(mid, y + 75.0 * k), value, _fit(value, F_VALUE, width, true),
			c if done else C_TEXT, true, HORIZONTAL_ALIGNMENT_CENTER)
		var base := Vector2(mid - width * 0.5, r.end.y - 5.0 * k)
		draw_rect(Rect2(base, Vector2(width, 3.0 * k)), Color(c, 0.20))
		draw_rect(Rect2(base, Vector2(width * _row_progress(t), 3.0 * k)), c)
		x += cell


func _draw_countdown(r: Rect2) -> void:
	var rows := _countdown_rows()
	draw_rect(r, C_PANEL)
	draw_rect(r, C_EDGE, false, maxf(1.5 * k, 1.0))
	var x := r.position.x + PAD * k
	var xr := r.end.x - PAD * k
	var y := r.position.y + PAD * k + _fs(F_TITLE) * 0.9
	var t := view_label + " · " + UiTheme.fmt_dist_m(float(point["ground"]))
	_text(Vector2(x, y), t, _fit(t, F_TITLE, xr - x, true), UiTheme.GREEN_BRIGHT, true)
	y += 34.0 * k
	var mic := _microphone_line()
	_text(Vector2(x, y), mic, _fit(mic, F_LABEL, xr - x), C_TEXT)
	y += 50.0 * k
	# (before the detonation the age is negative during the flight: "in" counts the flight too)
	var known := has_explosion or age < 0.0
	var a := age if known else -1.0
	for row: Array in rows:
		var t_ev: float = row[1]
		var c: Color = row[2]
		var arrived := has_explosion and a >= t_ev
		var cc := c if arrived else Color(c, 0.8)
		draw_circle(Vector2(x + 8.0 * k, y - _fs(F_ROW) * 0.34), (7.0 if arrived else 5.0) * k, cc)
		_text(Vector2(x + 26.0 * k, y), Game.tr_key("cd." + String(row[0])), _fs(F_ROW), cc, arrived)
		_text(Vector2(xr, y), _row_value(t_ev, known, a), _fs(F_VALUE), cc, true, HORIZONTAL_ALIGNMENT_RIGHT)
		# progress bar (logarithmic in time: microseconds and minutes in one panel)
		var frac := _row_progress(t_ev)
		var bx := x + 26.0 * k
		var bw := xr - bx
		draw_rect(Rect2(Vector2(bx, y + 7.0 * k), Vector2(bw, 3.0 * k)), Color(c, 0.2))
		draw_rect(Rect2(Vector2(bx, y + 7.0 * k), Vector2(bw * frac, 3.0 * k)), Color(c, 0.75))
		y += 50.0 * k
	_text(Vector2(x, y - 4.0 * k), _station_reading(), _fs(F_LABEL), UiTheme.GREEN)


func _tc_age() -> float:
	var a := age if has_explosion else minf(age, 0.0)
	if tc_at_camera and has_explosion:
		a -= cam_slant / 299792458.0
	return a


func _tc_string(a: float) -> String:
	return ("T+ " + fmt_timecode(a) if a >= 0.0 else "T− " + fmt_timecode(-a)) + " " + Game.tr_key("unit.s")


func _rate_string() -> String:
	if rate < 0.999:
		var s := "×1/" + UiTheme.fmt_sig(1.0 / maxf(rate, 1.0e-9), 3)
		if last_step > 0.0:
			s += " · " + fmt_dt(last_step) + Game.tr_key("tc.per_frame")
		return s
	return ""


func _badge_width() -> float:
	var title := _tw(_tc_string(_tc_age()), _fs(F_TC_BADGE), true)
	var sub := _rate_string()
	var subtitle := _tw(sub, _fs(F_TC_SUB), true) + 26.0 * k if sub != "" else 0.0
	return title + subtitle + 2.0 * PAD * k


func _draw_badge(box: Rect2) -> void:
	var tc := _tc_string(_tc_age())
	var sub := _rate_string()
	var f1 := _fs(F_TC_BADGE)
	var f2 := _fs(F_TC_SUB)
	draw_rect(box, C_PANEL)
	draw_rect(box, C_EDGE, false, maxf(1.5 * k, 1.0))
	var yb := box.position.y + box.size.y * 0.5 + f1 * 0.36
	_text(Vector2(box.position.x + PAD * k, yb), tc, f1, UiTheme.GREEN_BRIGHT, true)
	if sub != "":
		_text(Vector2(box.end.x - PAD * k, yb), sub, f2, UiTheme.AMBER, true, HORIZONTAL_ALIGNMENT_RIGHT)


func _draw_timecode(r: Rect2) -> void:
	var prof: ExplosionProfile = ctx.get("prof")
	var thermal := _thermal()
	draw_rect(r, C_PANEL)
	draw_rect(r, C_EDGE, false, maxf(1.5 * k, 1.0))
	var x := r.position.x + PAD * k
	var a := _tc_age()
	_text(Vector2(x, r.position.y + 70.0 * k), _tc_string(a), _fs(F_TC), UiTheme.GREEN_BRIGHT, true)
	var sub := _rate_string()
	if sub == "":
		sub = Game.tr_key("tc.real")
	else:
		sub = Game.tr_key("tc.slow_word") + " " + sub
	if tc_at_camera:
		sub += " · " + Game.tr_key("tc.at_camera")
	_text(Vector2(x, r.position.y + 108.0 * k), sub, _fit(sub, F_TC_SUB, r.size.x - 2.0 * PAD * k),
		UiTheme.AMBER if rate < 0.999 else UiTheme.GREEN)
	if prof != null and has_explosion:
		var info := ""
		if stage_key != "":
			info = Game.tr_key("tcs." + stage_key)
		var fs := prof.fireball_state(maxf(a, 1.0e-7))
		if float(fs["radius"]) > 0.0 and float(fs["opacity"]) > 0.02:
			var fb := Game.tr_key("tc.fireball").format({"r": UiTheme.fmt_dist_m(float(fs["radius"])),
				"t": UiTheme.fmt_fixed(roundf(float(fs["temp"]) / 100.0) * 100.0, 0)})
			info = fb if info == "" else info + " · " + fb
		_text(Vector2(x, r.position.y + 140.0 * k), info, _fit(info, F_LABEL, r.size.x - 2.0 * PAD * k), UiTheme.GREEN)
	if thermal:
		_draw_light_curve(Rect2(Vector2(x, r.position.y + 196.0 * k), Vector2(r.size.x - PAD * 2.0 * k, 110.0 * k)), prof, a)


func _draw_light_curve(r: Rect2, prof: ExplosionProfile, a: float) -> void:
	var lt0 := -5.0
	var lt1 := 1.0
	var pts := PackedVector2Array()
	var n := 140
	if _curve_source != prof:
		_curve_source = prof
		_curve_values.clear()
		_curve_max = 1.0e-12
		for i in n + 1:
			var t := pow(10.0, lerpf(lt0, lt1, float(i) / n))
			var v := prof.light_power(t)
			_curve_values.append(v)
			_curve_max = maxf(_curve_max, v)
	for i in n + 1:
		var fx := float(i) / n
		pts.append(Vector2(r.position.x + fx * r.size.x, r.end.y - (_curve_values[i] / _curve_max) * r.size.y * 0.9))
	draw_line(Vector2(r.position.x, r.end.y), Vector2(r.end.x, r.end.y), Color(UiTheme.GREEN_FAINT, 0.9), maxf(1.5 * k, 1.0))
	draw_polyline(pts, Color(1.0, 0.85, 0.45, 0.92), 2.6 * k, true)
	# decades on the time axis (labels kept inside the panel)
	var fa := _fs(F_AXIS)
	for d in range(int(lt0), int(lt1) + 1):
		var fx2 := (float(d) - lt0) / (lt1 - lt0)
		var px := r.position.x + fx2 * r.size.x
		draw_line(Vector2(px, r.end.y), Vector2(px, r.end.y + 6.0 * k), UiTheme.GREEN_DIM, maxf(1.5 * k, 1.0))
		if (d - int(lt0)) % 2 == 1:
			continue   # every other decade: 10 µs, 1 ms, 100 ms, 10 s
		var lab := fmt_decade(d)
		var lw := _tw(lab, fa)
		var lx := clampf(px - lw * 0.5, r.position.x - 4.0 * k, r.end.x + 4.0 * k - lw)
		_text(Vector2(lx, r.end.y + 8.0 * k + fa), lab, fa, UiTheme.GREEN)
	# Keep both landmark labels in a row above the graph. The leader ends on
	# the curve while the cursor is free to cross it without crossing text.
	var title := Game.tr_key("tc.light")
	var baseline := r.position.y - 14.0 * k
	_text(Vector2(r.position.x, baseline), title, _fit(title, F_AXIS, 0.35 * r.size.x), UiTheme.GREEN)
	for e: Array in [[BlastPhysics.t_min(prof.w_kt), "tc.tmin"], [prof.t2, "tc.tmax2"]]:
		var te: float = e[0]
		if te <= 0.0:
			continue
		var fx3 := (log(te) / log(10.0) - lt0) / (lt1 - lt0)
		if fx3 < 0.0 or fx3 > 1.0:
			continue
		var px3 := r.position.x + fx3 * r.size.x
		var lab3 := Game.tr_key(String(e[1]))
		var left := r.position.x + (0.36 if String(e[1]) == "tc.tmin" else 0.66) * r.size.x
		var space := (0.28 if String(e[1]) == "tc.tmin" else 0.34) * r.size.x
		var font_size := _fit(lab3, F_AXIS, space)
		var w := _tw(lab3, font_size)
		var lx := clampf(px3 - 0.5 * w, left, left + space - w)
		var landmark := Vector2(px3, r.end.y - prof.light_power(te) * r.size.y * 0.9 / _curve_max)
		var tip := Vector2(px3, r.position.y + 2.0 * k)
		draw_line(Vector2(lx + 0.5 * w, baseline + 5.0 * k), tip, UiTheme.GREEN, maxf(1.5 * k, 1.0))
		draw_dashed_line(tip, landmark, UiTheme.GREEN, maxf(1.5 * k, 1.0), 5.0 * k)
		draw_circle(landmark, 4.5 * k, C_TEXT)
		_text(Vector2(lx, baseline), lab3, font_size, C_TEXT)
	# cursor at the current age
	if a > 0.0:
		var fx4 := clampf((log(a) / log(10.0) - lt0) / (lt1 - lt0), 0.0, 1.0)
		var px4 := r.position.x + fx4 * r.size.x
		draw_line(Vector2(px4, r.position.y - 4.0 * k), Vector2(px4, r.end.y), UiTheme.GREEN_BRIGHT, 2.6 * k)
		var v4 := prof.light_power(a) / _curve_max
		draw_circle(Vector2(px4, r.end.y - v4 * r.size.y * 0.9), 6.0 * k, UiTheme.GREEN_BRIGHT)


func _draw_panel_mode() -> void:
	# The numbered station uses the same fixed side as its countdown.
	var ft := _fs(F_TITLE)
	if panel_side == "r":
		_text_box(Vector2(size.x - 16.0 * k, 16.0 * k + ft), panel_title, ft, UiTheme.GREEN_BRIGHT, true, true)
	else:
		_text_box(Vector2(16.0 * k, 16.0 * k + ft), panel_title, ft, UiTheme.GREEN_BRIGHT, true)
	if show_countdown and not point.is_empty():
		_draw_compact_countdown()


## Compact countdown at the bottom left of a split panel: short names, value column aligned.
func _draw_compact_countdown() -> void:
	var rows := _countdown_rows()
	var fs := _fs(F_COMPACT)
	var lh := fs * 1.42
	var name_w := 0.0
	for row: Array in rows:
		name_w = maxf(name_w, _tw(Game.tr_key("cds." + String(row[0])), fs))
	var val_w := maxf(_tw(Game.tr_key("cd.in") + " 00,0 " + Game.tr_key("unit.us"), fs, true), _tw("✓ T+00,00 " + Game.tr_key("unit.s"), fs, true))
	var w := PAD * k + 18.0 * k + name_w + 22.0 * k + val_w + PAD * k
	var h := lh * rows.size() + PAD * k * 1.2
	var o := Vector2(14.0 * k, size.y - h - 14.0 * k)
	if panel_side == "r":
		o.x = size.x - w - 14.0 * k
	draw_rect(Rect2(o, Vector2(w, h)), C_PANEL)
	draw_rect(Rect2(o, Vector2(w, h)), C_EDGE, false, maxf(1.5 * k, 1.0))
	var known := has_explosion or age < 0.0
	var a := age if known else -1.0
	var y := o.y + PAD * k * 0.6 + fs * 1.0
	for row: Array in rows:
		var t_ev: float = row[1]
		var c: Color = row[2]
		var arrived := has_explosion and a >= t_ev
		var cc := c if arrived else Color(c, 0.8)
		draw_circle(Vector2(o.x + PAD * k + 5.0 * k, y - fs * 0.34), (5.5 if arrived else 4.0) * k, cc)
		_text(Vector2(o.x + PAD * k + 18.0 * k, y), Game.tr_key("cds." + String(row[0])), fs, cc, arrived)
		_text(Vector2(o.x + w - PAD * k, y), _row_value(t_ev, known, a), fs, cc, true, HORIZONTAL_ALIGNMENT_RIGHT)
		y += lh

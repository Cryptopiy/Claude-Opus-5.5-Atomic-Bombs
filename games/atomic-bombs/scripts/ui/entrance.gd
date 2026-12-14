extends CanvasLayer
## Title and warm-up. The scene behind the title is the same live scene the
## player enters. The layer has no 3D camera, video texture or audio listener.
signal selected(item: String)

const PAPER := Color("#ede6d7")
const LOW := Color("#a7b3b0")
const LIGHT := Color("#ffb761")
const NIGHT := Color("#091219")
var TRACKS := ["play", "terminal", "controls", "quit"]
const STEPS := ["room", "light", "sound", "air", "street", "ready"]

var active := false
var modal := false
var muted := false
var is_loading := true
var step := 0
var cursor := 0
var _list: Array[Button] = []
var _language: Button
var _ink: Control
var _display: SystemFont
var _body: SystemFont
var _label: SystemFont
var _back: ColorRect
var _wash: TextureRect
var _open := 0.
var _time := 0.
var _idle := 0.
var _safety: Label
var _origin := Vector2.ZERO


func _font(names: Array, weight: int) -> SystemFont:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(names)
	f.font_weight = weight
	f.hinting = TextServer.HINTING_LIGHT
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	return f


func _ready() -> void:
	name = "Entrance"
	if preload("res://scripts/city_v3/salt_town.gd").enabled():
		TRACKS.insert(2, "cinema")
		TRACKS.insert(3, "street")
	layer = 8
	_display = _font(["Bahnschrift", "Arial", "sans-serif"], 800)
	_display.font_stretch = 76
	_body = _font(["Segoe UI", "Arial", "sans-serif"], 560)
	_label = _font(["Consolas", "Cascadia Mono", "monospace"], 500)
	_back = ColorRect.new()
	_back.color = NIGHT
	_cover(_back)
	_wash = TextureRect.new()
	var ramp := GradientTexture2D.new()
	ramp.gradient = Gradient.new()
	ramp.gradient.offsets = PackedFloat32Array([0., .18, .35, .57, .81, 1.])
	ramp.gradient.colors = PackedColorArray([Color("#050c11f9"), Color("#070f15f1"),
			Color("#08121bbc"), Color("#09121b38"), Color("#09121b07"), Color("#00000018")])
	ramp.width = 512
	ramp.height = 2
	ramp.fill_from = Vector2(.0,.0)
	ramp.fill_to = Vector2(1.,.0)
	_wash.texture = ramp
	_cover(_wash)
	_ink = Control.new()
	_ink.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover(_ink)
	_ink.draw.connect(_art)
	_ink.resized.connect(_arrange)
	for i in TRACKS.size():
		var b := _hit_area()
		b.mouse_entered.connect(_point.bind(i))
		b.pressed.connect(_choose.bind(i))
		_list.append(b)
	_language = _hit_area()
	_language.pressed.connect(_flip)
	_safety = Label.new()
	_safety.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_safety.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_safety.add_theme_font_override("font", _body)
	_safety.add_theme_font_size_override("font_size", 20)
	_safety.add_theme_color_override("font_color", LOW)
	add_child(_safety)
	Game.language_changed.connect(_refresh)
	_arrange()
	begin()


func _cover(c: Control) -> void:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(c)


func _hit_area() -> Button:
	var btn := Button.new()
	btn.flat = true
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.focus_mode = Control.FOCUS_NONE
	for suffix in ["normal", "hover", "pressed", "disabled"]:
		btn.add_theme_stylebox_override(suffix, StyleBoxEmpty.new())
	add_child(btn)
	return btn


func _arrange() -> void:
	if not is_instance_valid(_ink) or not is_instance_valid(_safety):
		return
	var sz := _ink.size
	_origin = Vector2(roundf(sz.x*.061), roundf(sz.y*.5 - 392.))
	for i in _list.size():
		_list[i].position = _origin + Vector2(0., (345. + 62.*i) if TRACKS.size()==5 else (374. + 70.*i))
		_list[i].size = Vector2(524., 61. if TRACKS.size()==5 else 66.)
		if TRACKS.size()==6:
			_list[i].position = _origin + Vector2(0.,320.+58.*i)
			_list[i].size = Vector2(524.,58.)
	_language.position = Vector2(sz.x-247., 51.)
	_language.size = Vector2(176., 52.)
	_safety.size = Vector2(580., 88.)
	_safety.position = Vector2(_origin.x, sz.y-110.)
	_ink.queue_redraw()


func begin() -> void:
	active = true
	is_loading = true
	visible = true
	step = 0
	_open = 0.
	_back.color = NIGHT
	_wash.visible = false
	_safety.visible = false
	_language.visible = false
	for b in _list:
		b.visible = false
	_ink.queue_redraw()


func progress(index: int) -> void:
	step = clampi(index,0,STEPS.size()-1)
	_ink.queue_redraw()


func present() -> void:
	active = true
	visible = true
	is_loading = false
	cursor = 0
	_idle = 0.
	_open = 0.
	_wash.visible = true
	_safety.visible = true
	_language.visible = true
	for b in _list:
		b.visible = true
	_refresh()
	_arrange()


func dismiss() -> void:
	active = false
	visible = false


func _caption(i: int, tip := false) -> String:
	if TRACKS[i] == "street":
		if tip:return "Шесть районов и вокзал. Ходьба на уровне глаз." if Game.lang=="ru" else "Explore six neighbourhoods and the station on foot."
		return "Прогулка по городу   ·   F8" if Game.lang=="ru" else "Explore on foot   ·   F8"
	if TRACKS[i] == "cinema":
		if tip:
			return "Свободная камера, монтаж и запись 4K • 60" if Game.lang=="ru" else "Orbit, edit and record 4K • 60"
		return "Кино  /  Соляной свет" if Game.lang=="ru" else "Cinema  /  Salt Light"
	return Game.tr_key(("home.tip_" if tip else "home.") + TRACKS[i])


func _refresh() -> void:
	_safety.text = Game.tr_key("home.warning")
	for i in _list.size():
		_list[i].tooltip_text = _caption(i)
	_language.tooltip_text = "RU / EN"
	_ink.queue_redraw()


func _point(i: int) -> void:
	if active and not modal:
		cursor = i
		_ink.queue_redraw()


func _flip() -> void:
	if active and not modal:
		Game.toggle_language()


func _choose(i: int) -> void:
	if active and not is_loading and not modal:
		cursor = i
		selected.emit(TRACKS[i])


func _input(event: InputEvent) -> void:
	if not active or is_loading or modal or not event is InputEventKey:
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo or k.alt_pressed or k.ctrl_pressed or k.meta_pressed:
		return
	match k.keycode:
		KEY_UP:
			_point(posmod(cursor-1, TRACKS.size()))
		KEY_DOWN:
			_point(posmod(cursor+1, TRACKS.size()))
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			_choose(cursor)
		KEY_TAB:
			_choose(1)
		KEY_F8:
			if TRACKS.has("street"):
				_choose(TRACKS.find("street"))
		KEY_F10:
			if TRACKS.has("cinema"):
				_choose(TRACKS.find("cinema"))
		KEY_L:
			_flip()
		_:
			return
	get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not active or modal:
		return
	_time += delta
	if not is_loading:
		_open = minf(_open + delta*1.45, 1.)
		_back.color = Color(NIGHT, 1. - smoothstep(.0,1.,_open))
	_idle += delta
	if is_loading or _idle >= 1./24.:
		_idle = .0
		_ink.queue_redraw()


func _type(face: Font, text: String, p: Vector2, height: int, color: Color) -> void:
	_ink.draw_string(face, p.round(), text, HORIZONTAL_ALIGNMENT_LEFT, -1, height, color)


func _art() -> void:
	var size := _ink.size
	if is_loading:
		var p := (size*.5 - Vector2(300., 40.)).round()
		_type(_display, "ATOMIC BOMBS", p, 61, PAPER)
		var stage := Game.tr_key("load." + STEPS[step])
		_type(_label, "%02d / %02d" % [step + 1, STEPS.size()], p+Vector2(0,112), 21, LIGHT)
		_type(_body, stage, p+Vector2(126.,112.), 22, LOW)
		var x := p.x
		var y := p.y + 49.
		var gap := 7.
		var w := (600.-gap*(STEPS.size()-1))/STEPS.size()
		for i in STEPS.size():
			var c := LIGHT if i <= step else Color(PAPER, .15)
			if i == step:
				c = c.lerp(PAPER, .36 + .28*sin(_time*3.1))
			_ink.draw_rect(Rect2(x, y, w, 3.), c)
			x += w+gap
		return
	var anchor := _origin
	_ink.draw_line(anchor+Vector2(1,21), anchor+Vector2(37,21), LIGHT, 3.)
	_type(_label, Game.tr_key("home.station"), anchor+Vector2(57,28), 21, LIGHT)
	_type(_display, "ATOMIC", anchor+Vector2(-6,163), 137, PAPER)
	_type(_display, "BOMBS", anchor+Vector2(-6,284), 137, PAPER)
	var left := _language.position
	_ink.draw_rect(Rect2(left, _language.size), Color(NIGHT,.76))
	_type(_label,"RU",left+Vector2(25,34),22,LIGHT if Game.lang=="ru" else LOW)
	_type(_label,"/",left+Vector2(80,34),22,Color(LOW,.45))
	_type(_label,"EN",left+Vector2(126,34),22,LIGHT if Game.lang=="en" else LOW)
	for i in TRACKS.size():
		var chosen := cursor == i
		var c := LIGHT if chosen else PAPER
		var from := _list[i].position
		if chosen:
			_ink.draw_rect(Rect2(from+Vector2(0,9),Vector2(4,48)), LIGHT)
			_ink.draw_rect(Rect2(from+Vector2(4,9),Vector2(520,48)), Color(LIGHT,.062))
		_type(_body, _caption(i), from+Vector2(26.,43.), 28, c)
		if chosen:
			_type(_label, "↵", from + Vector2(472.,45.), 27, LIGHT)
	var note := _caption(cursor, true)
	_type(_body, note, anchor + Vector2(0,719), 21, LOW)
	if muted:
		var txt := Game.tr_key("home.no_output")
		var w := _body.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT,-1,22).x
		var start := Vector2(size.x - w - 80., size.y - 88.)
		_ink.draw_rect(Rect2(start - Vector2(16, 5), Vector2(w+32., 47.)), Color(NIGHT,.88))
		_type(_body, txt, start + Vector2(0,27.), 22, LIGHT)

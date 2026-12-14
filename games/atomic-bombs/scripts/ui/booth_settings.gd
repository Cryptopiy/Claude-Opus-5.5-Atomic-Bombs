extends ColorRect
## F9. A pause sheet shared by the terminal and the observation room.
## Rebuild on language change so option labels and the keycaps travel together.
signal setting_changed(key: String, value: Variant)
signal closed

const Ui := preload("res://scripts/ui/ui_theme.gd")
const INK := Color("#e0e6df")
const DIM := Color("#a3b6b1")
const GOLD := Color("#f6c379")
const AQUA := Color("#81dfbf")
const RULE := Color("#354944")
const OPTIONS := {
	"mix": ["ctrl.mix.cine", "ctrl.mix.night", "ctrl.mix.small"],
	"flash": ["ctrl.flash.full", "ctrl.flash.low", "ctrl.flash.min"]
}
const ROOM := [
	["keycap.mouse", "key.mouse"], ["keycap.wheel", "key.wheel"],
	["W / S", "key.lean"], ["Z / X", "key.inspection"], ["Home", "key.home"], ["T", "key.t"],
	["H", "key.h"], ["Tab", "key.tab"], ["R", "key.r"], ["Esc", "key.esc"]
]
const TIME := [
	["keycap.space", "key.space"], ["G", "key.wait"], ["[  ]", "key.brackets"],
	["M", "ctrl.slow"], ["←  →", "key.step"], ["Shift + ← →", "key.second"],
	["F7", "vid.mark"], ["F8", "vid.jump"], ["Shift + F8", "vid.jump_view"], ["B", "vid.compare"]
]
const CAMERA := [
	["C", "ctrl.cine"], ["WASD / QE", "ctrl.fly"], ["1 – 4", "key.num"],
	["V", "ctrl.cam"], ["5 – 9, 0", "ctrl.pick"], ["F6", "key.mic"],
	["F11", "key.f11"], ["F12", "key.f12"]
]
const OVERLAYS := [
	["F1", "key.f1"], ["F2", "ctrl.rings"], ["F3", "ctrl.scale"],
	["F4", "ctrl.count"], ["F5", "ctrl.tc"]
]
var inputs := {}
var _center: CenterContainer
var _panel: PanelContainer
var _lang := ""
var _syncing := false
var _done: Button
var _readouts := {}


func _init() -> void:
	name = "Comfort"
	color = Color(.006,.010,.013,.88)
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = Ui.get_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func show_controls() -> void:
	if _lang != Game.lang or _center == null:
		_build()
	_sync()
	visible = true
	_done.grab_focus()


func _build() -> void:
	_lang = Game.lang
	inputs = {}
	_readouts = {}
	if _center:
		remove_child(_center)
		_center.queue_free()
	_center = CenterContainer.new()
	_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_center)
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", Ui.box(Color("#101d20"), RULE, 1, 45, 28))
	_center.add_child(_panel)
	var column := _column(_panel, 20)
	var head := _row(column)
	var title := _text(head, Game.tr_key("ctrl.title"), 34, INK, true)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	_text(head, "ATOMIC BOMBS   /   02", 18, DIM, true)
	_rule(column)
	var body := _row(column, 38)
	var settings := _column(body, 13)
	settings.custom_minimum_size.x = 498
	_heading(settings, "ctrl.picture")
	_dropdown(settings, "ctrl.flash", "flash")
	_slider(settings, "ctrl.shake", "motion")
	_check(settings, "ctrl.monitor", "monitor")
	_space(settings, 11)
	_heading(settings, "ctrl.sound")
	_slider(settings, "ctrl.volume", "volume")
	_dropdown(settings, "ctrl.mix", "mix")
	_check(settings, "ctrl.ring", "ringing")
	_space(settings, 8)
	_para(settings, "ctrl.note", DIM, 17)
	_vertical(body)
	var a := _column(body, 14)
	a.custom_minimum_size.x = 420
	_keys(a, "ctrl.atdesk", ROOM)
	_space(a, 2)
	_keys(a, "ctrl.shoot", CAMERA)
	_vertical(body)
	var b := _column(body, 14)
	b.custom_minimum_size.x = 510
	_keys(b, "ctrl.time", TIME)
	_space(b, 2)
	_keys(b, "ctrl.overlays", OVERLAYS)
	_rule(column)
	var foot := _row(column, 17)
	var hint := _para(foot, "ctrl.tip", DIM, 17)
	hint.size_flags_horizontal = SIZE_EXPAND_FILL
	hint.size_flags_vertical = SIZE_SHRINK_CENTER
	_button(foot, "ctrl.reset", _defaults)
	_done = _button(foot, "ctrl.save", func(): closed.emit())
	_done.add_theme_color_override("font_color", GOLD)


func _sync() -> void:
	_syncing = true
	for key: String in inputs:
		var control: Control = inputs[key]
		var value: Variant = Game.comfort.get(key)
		if control is OptionButton:
			control.select(int(value))
		elif control is CheckBox:
			control.set_pressed_no_signal(value)
		elif control is HSlider:
			control.set_value_no_signal(float(value) * 100.)
			_readouts[key].text = "%d %%" % roundi(float(value) * 100.)
	_syncing = false


func _defaults() -> void:
	for key: String in ["mix", "flash"]:
		setting_changed.emit(key, 0)
	for key: String in ["motion", "volume"]:
		setting_changed.emit(key, 1.)
	for key: String in ["ringing", "monitor"]:
		setting_changed.emit(key, true)
	_sync()


func _heading(parent: Control, key: String) -> void:
	var l := _text(parent, Game.tr_key(key).to_upper(), 21, AQUA, true)
	l.custom_minimum_size.y = 31


func _keys(parent: Control, key: String, entries: Array) -> void:
	_heading(parent, key)
	var list := _column(parent, 5)
	for entry: Array in entries:
		var row := _row(list, 10)
		var cap := String(entry[0])
		var label := _text(row, Game.tr_key(cap) if cap.begins_with("keycap.") else cap, 18, GOLD, true)
		label.custom_minimum_size = Vector2(129, 25)
		var d := _para(row, entry[1], INK, 18)
		d.size_flags_horizontal = SIZE_EXPAND_FILL


func _para(parent: Control, key: String, shade: Color, fs: int) -> Label:
	var l := _text(parent, Game.tr_key(key), fs, shade)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _text(parent: Control, title: String, size_px: int, shade: Color, bold := false) -> Label:
	var l := Label.new()
	l.text = title
	l.add_theme_font_override("font", Ui.font(bold))
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", shade)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	parent.add_child(l)
	return l


func _column(parent: Control, separation: int) -> VBoxContainer:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", separation)
	parent.add_child(col)
	return col


func _row(parent: Control, separation := 12) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", separation)
	parent.add_child(row)
	return row


func _rule(parent: Control) -> void:
	var c := ColorRect.new()
	c.custom_minimum_size.y = 1.
	c.color = RULE
	parent.add_child(c)


func _vertical(parent: Control) -> void:
	var c := ColorRect.new()
	c.custom_minimum_size.x = 1.
	c.color = RULE
	parent.add_child(c)


func _space(parent: Control, pixels: int) -> void:
	var s := Control.new()
	s.custom_minimum_size.y = pixels
	parent.add_child(s)


func _button(parent: Control, key: String, action: Callable) -> Button:
	var btn := Button.new()
	btn.text = Game.tr_key(key)
	btn.custom_minimum_size = Vector2(210, 43)
	btn.pressed.connect(action)
	parent.add_child(btn)
	return btn


func _dropdown(parent: Control, title: String, key: String) -> void:
	var row := _row(parent)
	_text(row, Game.tr_key(title), 20, INK).size_flags_horizontal = SIZE_EXPAND_FILL
	var opt := OptionButton.new()
	opt.custom_minimum_size = Vector2(245, 40)
	for k: String in OPTIONS[key]:
		opt.add_item(Game.tr_key(k))
	opt.item_selected.connect(func(i: int):
		if not _syncing:
			setting_changed.emit(key, i))
	inputs[key] = opt
	row.add_child(opt)


func _slider(parent: Control, title: String, key: String) -> void:
	var row := _row(parent)
	_text(row, Game.tr_key(title), 20, INK).size_flags_horizontal = SIZE_EXPAND_FILL
	var display := _text(row, "", 20, GOLD, true)
	_readouts[key] = display
	var slider := HSlider.new()
	slider.custom_minimum_size = Vector2(0, 27)
	slider.min_value = 0.
	slider.max_value = 100.
	slider.step = 1.
	slider.value_changed.connect(func(value: float):
		if not _syncing:
			setting_changed.emit(key, value / 100.)
			display.text = "%d %%" % roundi(value))
	inputs[key] = slider
	parent.add_child(slider)


func _check(parent: Control, title: String, key: String) -> void:
	var cb := CheckBox.new()
	cb.text = Game.tr_key(title)
	cb.custom_minimum_size.y = 38.
	cb.toggled.connect(func(on: bool):
		if not _syncing:
			setting_changed.emit(key, on))
	inputs[key] = cb
	parent.add_child(cb)

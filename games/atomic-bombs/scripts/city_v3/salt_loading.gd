extends CanvasLayer
## Local progress line under the existing title. It never covers an output
## plate. An unrecoverable load error stays visible and has a keyboard exit.
const RU:=["Подготовка карты","Сады","Северное депо","Торговые ряды","Башни","Ткацкая слобода","Причалы","Вокзал и малые улицы","Перекрёстки","Дворы и освещение","Подготовка видов","Установка кварталов","Ближние фасады"]
const EN:=["Preparing the map","Gardens","North depot","Market","Towers","Weavers","Quays","Station and side lanes","Intersections","Courts and lights","Preparing views","Placing blocks","Street detail"]
var text:=Label.new()
var box:=PanelContainer.new()
var failed:=false
var ru:=true
var previous:=""

func _ready()->void:
	layer=218
	process_mode=Node.PROCESS_MODE_ALWAYS
	ru=Game.lang=="ru"
	var style:=StyleBoxFlat.new()
	style.bg_color=Color(.036,.054,.062,.953)
	style.content_margin_top=12
	style.content_margin_bottom=12
	style.content_margin_left=22
	style.content_margin_right=22
	style.border_width_left=3
	style.border_color=Color(.981,.647,.304)
	box.add_theme_stylebox_override("panel",style)
	box.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(box)
	text.mouse_filter=Control.MOUSE_FILTER_IGNORE
	text.add_theme_color_override("font_color",Color(.921,.878,.756))
	text.add_theme_font_size_override("font_size",19)
	box.add_child(text)
	hide()
	get_viewport().size_changed.connect(_layout)

func _layout()->void:
	var size:=get_viewport().get_visible_rect().size
	box.reset_size()
	box.position=Vector2(maxf(6.,(size.x-box.size.x)*.5),minf(size.y-box.size.y-16.,size.y*.5+128.))

func status(phase:int,elapsed:int,done:int=0,total:int=0)->void:
	if failed:return
	var title:String=RU[phase] if ru else EN[phase]
	var count:=("   %d / %d"%[mini(done,total),total]) if total>0 else ""
	var state:="Город" if ru else "City"
	var label:="%s   ·   %s%s     %d:%02d"%( [state,title,count,elapsed/60000,(elapsed/1000)%60] )
	if label!=previous:
		previous=label
		text.text=label
		_layout()
	show()

func fail(reason:String)->void:
	failed=true
	text.text=("Карта не готова. "+reason+"\nЗакройте игру клавишей Esc и откройте «Play v3.bat» повторно." if ru else
		"Map unavailable. "+reason+"\nPress Esc to exit and run Play v3.bat again.")
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	_layout()
	show()

func _input(e:InputEvent)->void:
	if not failed:return
	if e is InputEventKey and e.pressed and e.keycode in [KEY_ESCAPE,KEY_ENTER,KEY_KP_ENTER]:
		get_viewport().set_input_as_handled()
		get_tree().quit(1)

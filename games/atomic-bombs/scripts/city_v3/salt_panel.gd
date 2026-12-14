extends CanvasLayer
## Film desk. One logical 1920 × 1080 layout; masks and tooltips stay outside the capture.
const Lens:=preload("res://scripts/city_v3/salt_lens.gd")
const BG:=Color("#081119ed")
const CUT:=Color("#f9b359")
const INK:=Color("#f8f2e7")
const LOW:=Color("#a4b8c0")
const SEL:=Color("#253b45")
var editor:Node
var sheet:=Control.new()
var font:=SystemFont.new()
var bold:=SystemFont.new()
var mono:=SystemFont.new()
var buttons:Dictionary={}
var hover:=""
var message:=""
var until:=0
var scrub:=false
var dirty:=""
var ru:=true

func tr2(a:String,b:String)->String:return a if ru else b
func _font(names:Array,w:int)->SystemFont:
	var f:=SystemFont.new()
	f.font_names=PackedStringArray(names)
	f.font_weight=w
	return f

func start(d:Node)->void:
	editor=d
	ru=Game.lang=="ru"
	layer=40
	font=_font(["Segoe UI","Arial","sans-serif"],540)
	bold=_font(["Bahnschrift","Segoe UI","Arial"],680)
	mono=_font(["Cascadia Mono","Consolas","monospace"],480)
	sheet.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(sheet)
	sheet.size=Vector2(1920,1080)
	sheet.draw.connect(_art)
	get_viewport().size_changed.connect(_fit)
	_fit()
	_button("quiet",290,24,269,tr2("Последний фонарь","The last lamp"))
	_button("epic",566,24,252,tr2("Небо над крышами","Sky over the roofs"))
	_button("audio",833,24,214,"")
	_button("save",1065,24,148,tr2("Сохранить","Save"),"Ctrl+S")
	_button("open",1220,24,147,tr2("Открыть","Open"),tr2("Ctrl+L: последняя копия • Ctrl+Shift+L: раньше","Ctrl+L: latest • Ctrl+Shift+L: earlier"))
	_button("export",1385,24,255,tr2("Запись   4K • 60","Record   4K • 60"),tr2("Ctrl+R: записать In…Out. Во время записи Esc останавливает дубль.","Ctrl+R: render In…Out. Esc stops the take."))
	_button("exit",1659,24,219,tr2("В меню    Esc","Menu    Esc"))
	var x:=42.
	var names:=Lens.NAMES if ru else Lens.EN
	for i in names.size():
		var w:float=[98,128,112,127,116,100,126,126,236,255,262][i]
		_button("c"+str(i),x,852,w,names[i],"F"+str(i+1) if i<9 else ("9" if i==9 else "0"))
		x+=w+9.
	_button("play",42,990,144,"","Space")
	_button("prev",195,990,68,"−1","←")
	_button("next",271,990,68,"+1","→")
	_button("speed",353,990,111,"","M")
	_button("loop",473,990,142,tr2("Повтор","Loop"),"R")
	_button("in",626,990,70,"In","I")
	_button("out",705,990,76,"Out","O")
	_button("960",796,990,107,"960","T")
	_button("edit",918,990,147,tr2("Монтаж","Edit"),"J")
	_button("cut",1074,990,146,tr2("Склейка","Cut"),"X")
	_button("key",1229,990,125,tr2("Ключ","Key"),"K")
	_button("focus",1363,990,236,"","F")
	_button("undo",1608,990,123,tr2("Отмена","Undo"),"Ctrl+Z")
	_button("clean",1740,990,138,tr2("Чисто  H","Hide  H"),"H")
	sheet.queue_redraw()

func _fit()->void:
	var size:=get_viewport().get_visible_rect().size
	var k:=minf(size.x/1920.,size.y/1080.)
	sheet.scale=Vector2(k,k)
	sheet.position=(size-sheet.size*k)*.5

func _button(id:String,x:float,y:float,w:float,txt:String,hint:String="")->void:
	var b:=Button.new()
	b.position=Vector2(x,y)
	b.size=Vector2(w,49)
	b.focus_mode=Control.FOCUS_NONE
	b.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
	b.flat=true
	b.tooltip_text=hint
	for s in ["normal","hover","pressed","disabled","focus"]:b.add_theme_stylebox_override(s,StyleBoxEmpty.new())
	b.pressed.connect(func()->void:editor.action(id))
	b.mouse_entered.connect(func()->void:hover=id;sheet.queue_redraw())
	b.mouse_exited.connect(func()->void:hover="";sheet.queue_redraw())
	sheet.add_child(b)
	buttons[id]=[b,txt]

func notify(txt:String)->void:
	message=txt
	until=Time.get_ticks_msec()+5200
	sheet.queue_redraw()

func update_view()->void:
	if not visible:return
	if message!="" and Time.get_ticks_msec()>until:message=""
	var state:=str([editor.frame,editor.running,editor.pending_view,editor.loop,editor.orbiting,editor.focus,editor.preview,editor.edit.epic,editor.edit.divisor,editor.edit.mic,editor.edit.first,editor.edit.last,editor.edit.cuts.size(),message])
	if state!=dirty:
		dirty=state
		sheet.queue_redraw()

func route(e:InputEvent)->bool:
	if not visible:return false
	if not e is InputEventMouseButton and not e is InputEventMouseMotion:return false
	var p:=sheet.get_local_mouse_position()
	if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT:
		if not e.pressed:
			var was:=scrub
			scrub=false
			return was
		scrub=p.x>=32. and p.x<=1888. and p.y>=907. and p.y<980.
	if scrub:
		editor.pause()
		editor.jump(clampi(roundi((p.x-42.)/1836.*1439),0,1439))
		return true
	return false

func _txt(p:Vector2,s:String,size:int,c:Color,f:Font,width:float=-1,center:=false)->void:
	sheet.draw_string(f,p,s,HORIZONTAL_ALIGNMENT_CENTER if center else HORIZONTAL_ALIGNMENT_LEFT,width,size,c)

func _art()->void:
	if not editor or buttons.size()<30:return
	var ed=editor.edit
	var f:int=editor.frame
	var cam:int=editor.current_camera()
	var view:=tr2("Свободно","Orbit") if editor.orbiting else tr2("Ключи","Keyed") if cam==11 else str(Lens.NAMES[cam] if ru else Lens.EN[cam])
	if editor.pending_view:view=tr2("Сборка ракурса…","Loading view…")
	var names:Array=["Вокзал","Облако","Силуэт","Фонарь","Точка"] if ru else ["Station","Cloud","Silhouette","Lamp","Point"]
	var mics:Array=["Авторский","Из комнаты","С улицы"] if ru else ["Master","Room","Street"]
	buttons.audio[1]="♪  "+mics[ed.mic]
	buttons.focus[1]=tr2("Фокус: ","Focus: ")+names[editor.focus]
	buttons.speed[1]=str(1./float(ed.divisor))+"×"
	buttons.play[1]=(tr2("Пауза","Pause") if editor.running else tr2("Старт","Play"))
	sheet.draw_rect(Rect2(0,0,1920,97),BG)
	sheet.draw_rect(Rect2(0,777,1920,303),BG)
	sheet.draw_rect(Rect2(42,33,5,31),CUT)
	_txt(Vector2(62,58),tr2("СОЛЯНОЙ СВЕТ","SALT LIGHT"),25,INK,bold)
	_txt(Vector2(42,824),"%02d:%02d   #%04d"%[f/60,f%60,f],27,CUT,mono)
	_txt(Vector2(305,824),view,24,INK,bold,302.)
	_txt(Vector2(617,823),tr2("ПКМ орбита   •   колесо наезд   •   F фокус   •   ← → кадр   •   [ ] склейки","RMB orbit   •   wheel zoom   •   F focus   •   ← → step   •   [ ] cuts"),20,LOW,font,924.)
	_txt(Vector2(1560,823),"IN %04d   OUT %04d"%[ed.first,ed.last],21,INK,mono)
	for id:String in buttons:
		var b:Button=buttons[id][0]
		var on:bool=(id=="epic" and ed.epic) or (id=="quiet" and not ed.epic) or id=="c"+str(cam) or (id=="edit" and editor.preview<0 and not editor.orbiting) or (id=="loop" and editor.loop)
		var rect:=Rect2(b.position,b.size)
		sheet.draw_rect(rect,CUT if on else SEL if id==hover else Color("#14232e"))
		if id=="export":sheet.draw_rect(rect,CUT,false,1.5)
		_txt(rect.position+Vector2(0,32),buttons[id][1],20,BG if on else CUT if id==hover or id=="export" else INK,font,rect.size.x,true)
	sheet.draw_rect(Rect2(42,934,1836,8),SEL)
	var wi:=1836./1440.
	sheet.draw_rect(Rect2(42+ed.first*wi,934,(ed.last-ed.first)*wi,8),LOW)
	for i in 25:
		var x:=42.+i*76.5
		sheet.draw_line(Vector2(x,947),Vector2(x,957),LOW)
		if i<24:_txt(Vector2(x,977),str(i)+"s",15,LOW,mono)
	for c in ed.cuts:
		var x:=42.+float(c.f)*wi
		sheet.draw_rect(Rect2(x,916,3,33),INK)
		_txt(Vector2(x+6,928),str(int(c.cam)+1) if int(c.cam)<11 else "K",15,INK,mono)
	var pos:=42.+float(f)*wi
	sheet.draw_rect(Rect2(pos-2.,917,4.,48),CUT)
	sheet.draw_rect(Rect2(pos-6.,912,12.,8),CUT)
	if message!="":
		sheet.draw_rect(Rect2(40,702,1838,55),BG)
		_txt(Vector2(57,739),message,22,CUT,font,1800.)

extends RefCounted
## Compact local edit decision list. Immutable source times, replaceable views.
const Lens:=preload("res://scripts/city_v3/salt_lens.gd")
const VERSION:=3
const SAVED:="user://SaltLight/Terrace34/Cuts"
var epic:=false
var cuts:Array=[]
var keys:Array=[]
var history:Array=[]
var versions:Dictionary={}
var first:=0
var last:=1440
var mic:=0
var divisor:=1
var layout_id:=0
var title:=""
var recent_file:=""

func _init()->void:
	cuts=Lens.standard(false)

func pack()->Dictionary:
	return {"version":VERSION,"seed":Lens.SEED,"layout":layout_id,"fps":60,"epic":epic,
		"in":first,"out":last,"source_frames":1440,"mic":mic,"divisor":divisor,"lens_version":1,"scene":"salt/night","transition":"cut","exposure_ev":0.,"cuts":cuts.duplicate(true),"keys":keys.duplicate(true)}

func change_variant(next:bool)->void:
	if next==epic:return
	versions[epic]=pack()
	history.clear()
	if versions.has(next):
		restore(versions[next])
	else:
		epic=next
		first=0
		last=1440
		keys=[]
		cuts=Lens.standard(next)
		mic=0
		divisor=1

func remember()->void:
	history.append(pack())
	if history.size()>48:history.pop_front()

func undo()->bool:
	if history.is_empty():return false
	return restore(history.pop_back())

func _whole(value:Variant)->bool:
	return (value is int or value is float) and is_finite(float(value)) and absf(float(value))<=2147483648. and float(value)==floorf(float(value))

func restore(d:Dictionary)->bool:
	for k in ["version","seed","fps","layout","source_frames","in","out","mic","divisor","lens_version"]:
		if not _whole(d.get(k)):return false
	if not d.get("epic") is bool or d.get("transition","")!="cut":return false
	if int(d.get("version",-1))!=VERSION or int(d.get("layout",-1))!=layout_id or int(d.get("seed",-1))!=Lens.SEED:return false
	if int(d.get("fps",0))!=60 or int(d.get("source_frames",0))!=1440:return false
	var start:=int(d.get("in",-1))
	var end:=int(d.get("out",-1))
	var m:=int(d.get("mic",-1))
	var div:=int(d.get("divisor",1))
	if not div in [1,2,4,10] or int(d.get("lens_version",1))!=1 or d.get("scene","")!="salt/night":return false
	if start<0 or end>1440 or end<=start or m<0 or m>2:return false
	if not d.get("cuts") is Array or not d.get("keys") is Array or d.cuts.is_empty():return false
	if d.cuts.size()>1440 or d["keys"].size()>1440:return false
	var previous:=-1
	var keyed:=false
	for a in d.cuts:
		if not a is Dictionary or not _whole(a.get("f")) or not _whole(a.get("cam")):return false
		var f:=int(a.get("f",-1))
		var code:=int(a.get("cam",-1))
		if f<=previous or f<0 or f>=1440 or (previous<0 and f!=0) or code<0 or code>11:return false
		if code==11:keyed=true
		previous=f
	if keyed and d["keys"].is_empty():return false
	previous=-1
	for k in d["keys"]:
		if not k is Dictionary or not k.get("p") is Array or not k.get("r") is Array:return false
		if k.p.size()!=3 or k.r.size()!=4 or not _whole(k.get("f")):return false
		if not k.get("focus") is Array or k.focus.size()!=3:return false
		if not (k.get("lens") is float or k.get("lens") is int) or not is_finite(float(k.lens)):return false
		var f:=int(k.get("f",-1))
		if f<=previous or f<0 or f>=1440:return false
		previous=f
		for v in k.p+k.r+k.focus:
			if not (v is float or v is int) or not is_finite(float(v)) or absf(v)>30000.:return false
		var q:=Quaternion(k.r[0],k.r[1],k.r[2],k.r[3])
		if absf(q.length()-1.)>.005 or float(k.get("lens",0.))<3. or float(k.get("lens",0.))>115.:return false
	epic=bool(d.get("epic",false))
	first=start
	last=end
	mic=m
	divisor=div
	cuts=d.cuts.duplicate(true)
	keys=d["keys"].duplicate(true)
	return true

func _put(list:Array,it:Dictionary)->void:
	for j in list.size():
		if int(list[j].f)==int(it.f):
			list[j]=it
			return
		if int(list[j].f)>int(it.f):
			list.insert(j,it)
			return
	list.append(it)

func put_cut(f:int,index:int)->void:
	if index<0 or index>11 or (index==11 and keys.is_empty()):return
	remember()
	_put(cuts,{"f":clampi(f,0,1439),"cam":index})

func erase_at(f:int)->bool:
	for j in range(cuts.size()-1,0,-1):
		if int(cuts[j].f)<=f:
			remember()
			var removed:Dictionary=cuts[j]
			cuts.remove_at(j)
			if int(removed.cam)==11 and keys.size()>1:
				for k in range(keys.size()-1,-1,-1):
					if int(keys[k].f)==int(removed.f):keys.remove_at(k)
			return true
	return false

func key(f:int,cam:PlayerCamera,focus_point:Vector3=Vector3.ZERO)->void:
	remember()
	var p:=cam.global_position
	var q:=cam.global_basis.get_rotation_quaternion().normalized()
	_put(keys,{"f":f,"p":[p.x,p.y,p.z],"r":[q.x,q.y,q.z,q.w],"lens":cam.fov,"focus":[focus_point.x,focus_point.y,focus_point.z]})
	_put(cuts,{"f":f,"cam":11})

func _position(k:Dictionary)->Vector3:
	return Vector3(k.p[0],k.p[1],k.p[2])
func _rotation(k:Dictionary)->Quaternion:
	return Quaternion(k.r[0],k.r[1],k.r[2],k.r[3]).normalized()

func _focus(k:Dictionary)->Vector3:
	return Vector3(k.focus[0],k.focus[1],k.focus[2])

func _direction(p:Vector3,q:Vector3)->Quaternion:
	var v:=q-p
	if v.length_squared()<.0001 or absf(v.normalized().y)>.99995:return Quaternion.IDENTITY
	return Basis.looking_at(v,Vector3.UP).get_rotation_quaternion().normalized()

func keyed_pose(f:float)->Dictionary:
	if keys.is_empty():return Lens.pose(0,0.)
	var j:=0
	while j<keys.size()-1 and int(keys[j+1].f)<=f:j+=1
	var a:Dictionary=keys[j]
	var b:Dictionary=keys[mini(keys.size()-1,j+1)]
	var t:=clampf(float(f-int(a.f))/maxf(1.,float(b.f)-float(a.f)),0.,1.)
	t=smoothstep(.0,1.,t)
	var p:=_position(a).lerp(_position(b),t)
	# Interpolate focus and gimbal offset independently. An orbit key keeps the
	# selected point centred while a deliberate off-centre shot keeps its framing.
	var aim:=_focus(a).lerp(_focus(b),t)
	var rel_a:=_direction(_position(a),_focus(a)).inverse()*_rotation(a)
	var rel_b:=_direction(_position(b),_focus(b)).inverse()*_rotation(b)
	var rotation:=(_direction(p,aim)*rel_a.slerp(rel_b,t)).normalized()
	return {"xf":Transform3D(Basis(rotation),p),"fov":lerpf(a.lens,b.lens,t),"focus":aim,"post":false}

func next_cut(frame:int,dir:int)->int:
	if dir>0:
		for c in cuts:
			if int(c.f)>frame:return int(c.f)
		return first
	for i in range(cuts.size()-1,-1,-1):
		if int(cuts[i].f)<frame:return int(cuts[i].f)
	return 0

func move_slot(f:int,dir:int)->bool:
	var j:=0
	while j<cuts.size()-1 and int(cuts[j+1].f)<=f:j+=1
	var other:=j+dir
	if other<0 or other>=cuts.size():return false
	remember()
	var a:int=cuts[j].cam
	cuts[j].cam=cuts[other].cam
	cuts[other].cam=a
	return true

func save(dir:String=SAVED)->String:
	var base:=ProjectSettings.globalize_path(dir)
	if DirAccess.make_dir_recursive_absolute(base)!=OK:return ""
	var id:="salt_%s_%06d.json"%[Time.get_datetime_string_from_system().replace(":",""),int(Time.get_unix_time_from_system()*1000000.)%1000000]
	var path:=base.path_join(id)
	if FileAccess.file_exists(path):return ""
	var fp:=FileAccess.open(path,FileAccess.WRITE)
	if not fp:return ""
	fp.store_string(JSON.stringify(pack(),"  ",true,true)+"\n")
	fp.close()
	recent_file=path
	return path

func open_recent(dir:String=SAVED,older:=false)->bool:
	var base:=ProjectSettings.globalize_path(dir)
	if not DirAccess.dir_exists_absolute(base):return false
	var files:=DirAccess.get_files_at(base)
	files.sort()
	var top:=files.size()-1
	if older and files.has(recent_file.get_file()):top=files.find(recent_file.get_file())-1
	for j in range(top,-1,-1):
		if not files[j].begins_with("salt_") or not files[j].ends_with(".json"):continue
		var path:=base.path_join(files[j])
		var fp:=FileAccess.open(path,FileAccess.READ)
		if not fp:continue
		if fp.get_length()>2000000:
			fp.close()
			continue
		var parsed:Variant=JSON.parse_string(fp.get_as_text())
		fp.close()
		if not parsed is Dictionary:continue
		var saved:=pack()
		if not restore(parsed):continue
		history.append(saved)
		if history.size()>48:history.pop_front()
		recent_file=path
		return true
	return false


extends RefCounted
## Pure scene time. All lenses share the same world pose; no camera is parented to the prop.
const NAMES:=["Пост","Пролёт","Улица","Галерея","Крыша","Окно","Фонарь","Сверху","Боковая проводка","Силуэт с тротуара","Задние три четверти"]
const EN:=["Post","Flyover","Street","Gallery","Roof","Window","Lamp","Aerial","Side view","From below","Rear three-quarter"]
const CUTS:=[0,240,480,720,900,1260,1440]
const QUIET:=[0,1,2,3,4,5]
const EPIC:=[8,9,10,7,2,4]
const SEED:=7319
const TOTAL:=1440
const FPS:=60.

static func at(x:float,s:float,h:float)->Vector3:
	return Vector3(x,TerrainMath.height(x,-s)+h,-s)

static func arch()->Vector3:
	return at(1920,2360,38.)

static func lamp()->Vector3:
	return at(1904,2308,8.5)

static func vapor()->Vector3:
	return at(1908,2815,215.)

static func object_pose(t:float)->Transform3D:
	# Hand-authored screen performance, no simulation or controls for the fictional silhouette.
	var center:=at(1920,2560,222.)
	var u:=smoothstep(0.,11.9,t)
	var p:=center+Vector3(lerpf(-136.,136.,u),13.*sin(u*PI),-24.*cos(u*PI))
	return Transform3D(Basis.from_euler(Vector3(.083,-.53,.042-.094*u)),p)

static func standard(epic:bool)->Array:
	var out:Array=[]
	for i in 6:
		out.append({"f":CUTS[i],"cam":EPIC[i] if epic else QUIET[i]})
	if not epic:
		# A matched cut between the same windows and their reflection in the lamp.
		out.insert(4,{"f":840,"cam":0})
		out.remove_at(5)
		out.insert(5,{"f":960,"cam":6})
		out.insert(6,{"f":1020,"cam":4})
	return out

static func cut_at(cuts:Array,frame:int)->int:
	var chosen:=0
	for c in cuts:
		if int(c.f)>frame:break
		chosen=int(c.cam)
	return chosen

static func pose(index:int,t:float)->Dictionary:
	var eye:=Vector3.ZERO
	var aim:=Vector3.FORWARD
	var fov:=86.
	var u:=smoothstep(4.,8.,t)
	var p:=object_pose(t).origin
	match index:
		1:
			eye=at(3620,1640,298).lerp(at(2694,1810,187),u)
			aim=at(2018,2477,51)
			fov=49.
		2:
			eye=at(1916,2200,1.65)
			aim=arch()+Vector3.UP*9.
			fov=68.
		3:
			eye=at(1804,2324,15).lerp(at(1832,2324,14),smoothstep(12.,15.,t))
			aim=at(1875,2357,11.)
			fov=61.
		4:
			eye=at(1801,2277,39.).lerp(at(1827,2298,33.),smoothstep(17.,21.,t))
			aim=at(1880,2369,23.)
			fov=79.
		5:
			aim=at(1920,2360,41.)
			fov=18.
		6:
			eye=at(1900.1,2301.5,4.35).lerp(at(1901.6,2303.9,5.51),smoothstep(16.,17.,t))
			aim=lamp()+Vector3(.34,.18,0.)
			fov=34.
		7:
			eye=at(2472,1783,872).lerp(at(2341,1830,841),smoothstep(12.,15.,t))
			aim=at(2009,2700,155.)
			fov=58.
		8:
			eye=p+Vector3(-363.,44.,346.).lerp(Vector3(-284.,31.,258.),smoothstep(0.,4.,t))
			aim=p-Vector3.UP*35.
			fov=29.
		9:
			eye=at(1916,2200,1.65)
			aim=at(1920,2460,116.)
			fov=63.
		10:
			eye=p+Vector3(-154.,29.,48.).lerp(Vector3(-121.,22.,59.),smoothstep(8.,12.,t))
			aim=p-Vector3.UP*8.
			fov=46.
	var xf:=Transform3D(Basis.IDENTITY,eye).looking_at(aim,Vector3.UP)
	return {"xf":xf,"fov":fov,"post":index==0}

static func apply(cam:PlayerCamera,data:Dictionary)->void:
	var desk:=bool(data.get("post",false))
	if cam.cine==desk:cam.set_cine(not desk)
	cam.shake=0.
	cam.tremor=0.
	cam.h_offset=0.
	cam.v_offset=0.
	if desk:
		cam.projection=Camera3D.PROJECTION_PERSPECTIVE
		cam.global_position=Vector3.ZERO
		cam.fov=86.
		cam.target_fov=86.
		cam.set_look(0.,deg_to_rad(PlayerCamera.DESK_PITCH))
	else:
		cam.projection=Camera3D.PROJECTION_PERSPECTIVE
		cam.fov=float(data.fov)
		cam.target_fov=float(data.fov)
		cam.global_transform=data.xf

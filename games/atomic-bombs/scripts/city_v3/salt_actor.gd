extends RefCounted
## Packed instances. No Nodes, PhysicsBodies or mutable animation state are
## generated here. Worker builds immutable arrays per address.
const Beat:=preload("res://scripts/city_v3/salt_cadence.gd")
const BOX:=0
const ROUND:=1
const FOLIAGE:=2
const GABLE:=3
const SHED:=4
const SPLINTER:=5
const WINDOW:=6
const PLASTER:=0
const TERRA:=1
const STONE:=2
const TIMBER:=3
const WALK:=4
const ALLOY:=5
const BRONZE:=6
const PAPER:=7
const BULB:=8
const CEMENT:=9
const WINDOW_LIT:=10
const TILE:=11
const RUBBER:=12
const CLOTH:=13
const GREEN:=14
const TRAFFIC:=15
const CAR:=16
const DARK:=Color(.047,.054,.058)
const BRASS:=Color(.514,.297,.087)
const WOOD:=Color(.301,.141,.064)
const PINE:=Color(.125,.199,.096)
const IVORY:=Color(.745,.676,.493)
const OXIDE:=Color(.087,.275,.232)
const OCEAN:=Color(.096,.153,.196)
const BRICK:=Color(.475,.148,.073)
const STEEL:=Color(.29,.335,.325)
const LINEN:=Color(.672,.606,.477)
const DUST:=Color(.402,.395,.346)
const LIGHT:=Color(1.,.616,.233)
var batches:Dictionary={}
var bounds:Array=[]
var emitters:Array=[]
var tag:=0
var height:=0.
var datum:=0.
var origin:=Vector3.ZERO
var basis:=Basis.IDENTITY
var sector:=0
var role:=0
var phase:=0.
var count:=0
var cells:Array=[]
var terrace:RefCounted

func begin(p:Vector3,angle:float,h:float,code:int,roof_set:RefCounted=null)->void:
	terrace=roof_set
	datum=p.y+.435
	origin=Vector3(p.x,datum,p.z)
	basis=Basis(Vector3.UP,angle)
	tag=code
	height=h
	phase=fposmod(p.x*.219+p.z*.703,1.)

func place(p:Vector3,size:Vector3,tint:Color,kind:int,shape:int,axes:Basis,track:int,wing:int,key:float=-1.)->void:
	if size.x<.002 or size.y<.002 or size.z<.002:return
	if not batches.has(shape):batches[shape]=[]
	var list:Array=batches[shape]
	var x:=axes.x*size.x
	var y:=axes.y*size.y
	var z:=axes.z*size.z
	var k:=key if key>=0. else fposmod(p.x*.193+p.y*.397-p.z*.137,1.)
	# Encode the signed, camera-independent offset from the public passage
	# above the cue's low seven bits. All codes fit exactly in a float.
	var sideways:=absf(basis.x.z)>.71
	var offset:float=p.z-origin.z if sideways else p.x-origin.x
	var course:=clampi(roundi(offset*64.)+4096,1,8191)+(8192 if sideways else 0)
	var mark:=height
	if track==14:
		# Aim a small falling shard at the actual paved rim. Its resting
		# outline lies flat, its footprint stays within the 0.815-wide pad.
		var shift:=basis*Vector3(.32*sin(p.y*8.+k*8.6),.0,.448+.211*k)
		mark=float((clampi(roundi(shift.x*100.)+128,0,255)<<8)+clampi(roundi(shift.z*100.)+128,0,255))
	if terrace and (wing==1 or (wing==2 and tag>=192)) and tag>=128 and track in [1,2,5,9,11,22,23,24,25]:
		mark=terrace.call("stamp",p,size,axes,track,wing,k)
	list.append_array([x.x,y.x,z.x,p.x,x.y,y.y,z.y,p.y,x.z,y.z,z.z,p.z,
		tint.r,tint.g,tint.b,float(tag)/255.,mark,p.y-datum,float(track*4+wing+128*course),float(kind)+k*.997])
	count+=1

func item(x:float,y:float,z:float,w:float,h:float,d:float,tint:Color,kind:int=0,shape:int=0,
	axes:=Basis.IDENTITY,track:int=-1,wing:int=-1,key:float=-1.)->void:
	place(origin+basis*Vector3(x,y,z),Vector3(w,h,d),tint,kind,shape,basis*axes,
		role if track<0 else track,sector if wing<0 else wing,key)

func link(a:Vector3,b:Vector3,r:float,tint:Color,kind:int=5,round_post:bool=false,track:int=-1)->void:
	var v:=b-a
	if v.length_squared()<.0001:return
	var center:=a.lerp(b,.5)
	var up:=v.normalized()
	var x:=up.cross(Vector3.BACK if absf(up.z)<.87 else Vector3.RIGHT).normalized()
	item(center.x,center.y,center.z,r,v.length(),r,tint,kind,1 if round_post else 0,Basis(x,up,x.cross(up)),track)

func pane(x:float,y:float,z:float,w:float,h:float,key:float,wing:int=-1)->void:
	item(x,y,z,w,h,.032,Color(.134,.237,.27),10,WINDOW,Basis.IDENTITY,5,wing,key)

func obstacle(x:float,z:float,w:float,d:float)->void:
	var p:=origin+basis*Vector3(x,0,z)
	var a:=basis.x.abs()*w+basis.z.abs()*d
	bounds.append(Rect2(p.x-a.x*.5,-p.z-a.z*.5,a.x,a.z))

func end()->void:
	for k in batches:batches[k]=PackedFloat32Array(batches[k])

extends RefCounted
## Four originals for the same paved bays: short hatch, saloon, wagon and
## high-roof utility. The geometry is shared; colour and state belong to
## the address. UV.x is a trim number, UV.y an individual pane chip.
const FIRST:=14
const PALETTE:=[Color(.443,.109,.066), Color(.207,.303,.357), Color(.614,.585,.479),
	Color(.054,.175,.174), Color(.48,.269,.082), Color(.086,.126,.185),
	Color(.293,.292,.286), Color(.219,.071,.062), Color(.62,.228,.088),
	Color(.196,.304,.468), Color(.525,.471,.273), Color(.099,.124,.144)]
const HALF:=[1.863,2.24,2.183,2.208]
const WIDTH:=[.861,.914,.925,.934]
const RADIUS:=[.314,.341,.349,.36]
const AXLE:=[1.183,1.411,1.376,1.433]
const HEIGHT:=[1.516,1.403,1.628,1.991]
const PART:=23
const PAINT:=0
const GLASS:=1
const TYRE:=2
const RIM:=3
const CLOTH:=4
const LIGHT:=5
const RED:=6
const DARK:=7
const HIDE:=8
const CONTACT:=9
var xyz:=PackedVector3Array()
var normals:=PackedVector3Array()
var ids:=PackedVector2Array()
var fine:=true
var wheel:=.34
var width:=.9
var end:=2.1
var axle:=1.4
var cap:=1.4
var model:=0

static func variant(p:Vector3)->int:
	# Facing courtyards deliberately get different body classes.
	return posmod(floori((p.x+2.17)/8.3)+2*floori((-p.z+.116)/6.7)+floori(p.x*.013),4)

static func tint(p:Vector3,k:int)->Color:
	return PALETTE[k+4*posmod(roundi(p.x*7.)*17+roundi(-p.z*8.3)*13,3)]

static func chassis(actor:RefCounted,p:Vector3,axes:Basis,close:bool=true)->int:
	var k:=variant(p)
	if close:k=posmod((1 if axes.z.z<0. else 0)+2*posmod(floori((p.x+2.3)/14.41)+floori(-p.z/34.3),2),4)
	var phase:=fposmod(p.x*.6117+p.z*.3191,1.)
	actor.call("place",p,Vector3.ONE,tint(p,k),PART,FIRST+k+(0 if close else 4),axes,0,0,phase)
	return k

func _tri(a:Vector3,b:Vector3,c:Vector3,dir:Vector3,id:int,n:float=.0)->void:
	var cross:=(b-a).cross(c-a)
	if cross.length_squared()<.00000000001:return
	var flip:=cross.dot(dir)>0.
	var nor:=cross.normalized()*(1. if flip else -1.)
	xyz.append(a)
	xyz.append(c if flip else b)
	xyz.append(b if flip else c)
	for j in 3:
		normals.append(nor)
		ids.append(Vector2(float(id)+.12,n))

func _q(a:Vector3,b:Vector3,c:Vector3,d:Vector3,dir:Vector3,id:int,n:float=.0)->void:
	_tri(a,b,c,dir,id,n)
	_tri(a,c,d,dir,id,n)

func _trim(center:Vector3,extent:Vector3,id:int)->void:
	var x:=Vector3.RIGHT*extent.x*.5
	var y:=Vector3.UP*extent.y*.5
	var z:=Vector3.BACK*extent.z*.5
	for s:float in [-1.,1.]:
		var a:Vector3=center+x*s
		_q(a+y+z,a-y+z,a-y-z,a+y-z,x*s,id)
		a=center+y*s
		_q(a+x+z,a-x+z,a-x-z,a+x-z,y*s,id)
		a=center+z*s
		_q(a+x+y,a-x+y,a-x-y,a+x-y,z*s,id)

func _glass(a:Vector3,b:Vector3,c:Vector3,d:Vector3,dir:Vector3,seed:float)->void:
	# The aperture is real. Breaking the middle fan exposes seat backs.
	if not fine:
		_q(a,b,c,d,dir,GLASS,seed)
		return
	var corners:=[a,a.lerp(b,.39),b,b.lerp(c,.61),c,c.lerp(d,.46),d,d.lerp(a,.53)]
	var center:=a.lerp(b,.327).lerp(c.lerp(d,.617),.574)
	for j in 8:
		var outer:Vector3=corners[j]
		var next:Vector3=corners[(j+1)%8]
		var inner:=outer.lerp(center,.136+.24*absf(sin(j*2.7+seed)))
		var inner_next:=next.lerp(center,.136+.24*absf(sin(((j+1)%8)*2.7+seed)))
		_q(outer,next,inner_next,inner,dir,GLASS,.11+.036*float(j%3))
		_tri(inner,inner_next,center,dir,GLASS,.41+.57*fposmod(.319*j+seed,1.))

func _tyre(s:float,z:float)->void:
	var pos:=Vector3(s*(width-.09),wheel-.004,z)
	var axis:=Vector3.RIGHT*s
	var steps:=18 if fine else 9
	var cap_offset:=axis*.125
	var face:=pos+cap_offset
	for i in steps:
		var a:=float(i)*TAU/steps
		var b:=float(i+1)*TAU/steps
		var va:=Vector3(.0,sin(a),cos(a))*wheel
		var vb:=Vector3(.0,sin(b),cos(b))*wheel
		var mid:=(va+vb)*.5
		_q(pos+va-cap_offset,pos+vb-cap_offset,pos+vb+axis*.091,pos+va+axis*.091,mid,TYRE)
		_q(pos+va+axis*.091,pos+vb+axis*.091,face+vb*.871,face+va*.871,mid+axis*.47,TYRE)
		_q(face+va*.871,face+vb*.871,face+vb*.613,face+va*.613,axis,TYRE)
		_tri(face+va*.615,face+vb*.615,face,axis,RIM if not fine else DARK)
		if fine:
			_q(face+va*.612,face+vb*.612,face+vb*.531,face+va*.531,axis,RIM)
			if i%3==0:
				_q(face+axis*.011+va*.57,face+axis*.011+vb*.57,face+axis*.014+vb*.126,face+axis*.014+va*.126,axis,RIM)
			_tri(face+axis*.017+va*.178,face+axis*.017+vb*.178,face+axis*.017,axis,RIM)

func _band(z:float,low:float)->PackedVector3Array:
	var taper:=smoothstep(end-.46,end,absf(z))
	var w:=width*(1.-taper*.103)
	var y:=.924+.037*float(model)-taper*.143-.037*z/end
	return PackedVector3Array([Vector3(w-.023,low,z),Vector3(w,y-.096,z),
		Vector3(w-.093,y,z),Vector3(.0,y+.016,z)])

func _shell()->void:
	var path:=[Vector2(-end,.316),Vector2(-end+.122,.212)]
	var arc_n:=10 if fine else 5
	for s:float in [-1.,1.]:
		var z:float=axle*s
		path.append(Vector2(z-wheel-.091,.211))
		for i in range(arc_n+1):
			var a:=PI*float(i)/arc_n
			path.append(Vector2(z-(wheel+.061)*cos(a),wheel+(wheel+.055)*sin(a)))
		path.append(Vector2(z+wheel+.091,.211))
	path.append(Vector2(end-.122,.21))
	path.append(Vector2(end,.317))
	for j in range(1,path.size()):
		var prev:Vector2=path[j-1]
		var cur:Vector2=path[j]
		var head:=_band(prev.x,prev.y)
		var tail:=_band(cur.x,cur.y)
		for s:float in [-1.,1.]:
			var sign_axis:=Vector3(s,1.,1.)
			var side:=Vector3.RIGHT*s
			for i in 3:
				_q(head[i]*sign_axis,head[i+1]*sign_axis,tail[i+1]*sign_axis,tail[i]*sign_axis,side if i==0 else Vector3.UP,PAINT)
			if fine:
				var pos0:=head[0]*sign_axis
				var pos1:=tail[0]*sign_axis
				var pad:=(Vector3.UP*.021+side*.006)
				_q(pos0,pos1,pos1+pad,pos0+pad,side,DARK)
				_q(pos0,pos1,pos1-side*.16,pos0-side*.16,Vector3.DOWN,TYRE)
	for s:float in [-1.,1.]:
		var z:float=s*end
		var h:=_band(z,.316)
		var mirror:=Vector3(-1.,1.,1.)
		_q(h[0],h[0]*mirror,h[1]*mirror,h[1],Vector3.BACK*s,PAINT)
		_q(h[1],h[1]*mirror,h[2]*mirror,h[2],Vector3.BACK*s,PAINT)
		_trim(Vector3(0.,.367,z),Vector3(width*1.72,.124,.132),DARK)
		_trim(Vector3(0.,.592,z+s*.038),Vector3(width*.79,.213,.088),DARK)
		_trim(Vector3(0.,.592,z+s*.099),Vector3(.456,.129,.034),RIM)
		for e:float in [-1.,1.]:
			_trim(Vector3(e*width*.655,.673,z+s*.023),Vector3(.396,.122,.083),LIGHT if s>0. else RED)
		if fine:
			for i in 3:_trim(Vector3(.0,.507+i*.072,z+s*.088),Vector3(width*.78,.013,.012),RIM)
			_trim(Vector3(width*s,.754,0.),Vector3(.017,.041,axle*1.31),DARK)
			for k:float in [-1.,1.]:
				var p:=Vector3((width+.017)*s,.791,k*.66-.13)
				_trim(p,Vector3(.047,.036,.183),RIM)
			_trim(Vector3((width+.057)*s,1.055,.707),Vector3(.226,.111,.156),DARK)
			_trim(Vector3((width+.057)*s,1.068,.616),Vector3(.191,.073,.021),RIM)
			_trim(Vector3((width-.16)*s,.99,.695),Vector3(.322,.062,.072),PAINT)
		_tyre(s,axle)
		_tyre(s,-axle)
	_trim(Vector3(.0,.32,.0),Vector3(width*1.63,.163,2.*end-.32),TYRE)
	# Feathered contact mask, entirely in the wheelbase footprint.
	_q(Vector3(-width,.006,-end),Vector3(width,.006,-end),Vector3(width,.006,end),Vector3(-width,.006,end),Vector3.UP,CONTACT)

func _cabin()->void:
	var rear_len:float=[1.579,1.432,1.912,1.934][model]
	var rear_rise:float=[.347,.722,.21,.091][model]
	var front_len:float=[1.17,1.342,1.31,1.39][model]
	var front_rise:float=[.609,.79,.656,.577][model]
	var sill:=.909+.035*model
	var top:=cap-.116
	var lower:=width-.063
	var upper:=width-(.174 if model==3 else .221)
	var split:=.119 if model==3 else -.186
	for s:float in [-1.,1.]:
		var n:=Vector3.RIGHT*s
		var a:=Vector3(lower*s,sill,-rear_len)
		var b:=Vector3(lower*s,sill,front_len)
		var c:=Vector3(upper*s,top,front_len-front_rise)
		var d:=Vector3(upper*s,top,-rear_len+rear_rise)
		var u:=Vector3(lower*s,sill,split)
		var v:=Vector3(upper*s,top,split-.038)
		var l:=Vector3(.0,.0,.079)
		var front:=b.lerp(u,.044)
		var back:=a.lerp(u,.052)
		_q(a,back,d+l,d,n,PAINT)
		if model==3:
			_q(back,u-l,v-l,d+l,n,PAINT)
		else:_glass(back,u-l,v-l,d+l,n,.75)
		_q(u-l,u+l,v+l,v-l,n,DARK)
		_glass(u+l,front,c-l,v+l,n,.42)
		_q(front,b,c,c-l,n,PAINT)
		# Vertical frames and roof trim have real width even with the pane out.
		if fine:
			var sill_side:=Vector3(s*.004,.0,.0)
			var rail:=Vector3(.0,-.038,.0)
			_q(d+sill_side,c+sill_side,c+sill_side+rail,d+sill_side+rail,n,DARK)
			var corners:=[[a,d],[b,c]]
			for ends in corners:
				var p0:Vector3=ends[0]+sill_side
				var p1:Vector3=ends[1]+sill_side
				var inner:=Vector3(.0,.0,.081*(-1. if p0.z>0. else 1.))
				_q(p0,p1,p1+inner,p0+inner,n,DARK)
		var r:=Vector3(s*upper*.917,cap,-rear_len+rear_rise)
		var f:=Vector3(s*upper*.917,cap,front_len-front_rise)
		_q(d,c,f,r,n+Vector3.UP,PAINT)
		_q(r,f,Vector3(.0,cap+.043,f.z),Vector3(.0,cap+.043,r.z),Vector3.UP,PAINT)
		var axis:Vector3=Vector3.BACK*s
		var e:Vector3=b if s>0. else a
		var high:Vector3=c if s>0. else d
		var across:=Vector3(-1.,1.,1.)
		_glass(e,e*across,high*across,high,axis,.61)
		_q(high,high*across,Vector3(-high.x*.917,cap,high.z),Vector3(high.x*.917,cap,high.z),axis,PAINT)
		if fine:
			_trim(Vector3(s*lower,sill-.009,(front_len-rear_len)*.5),Vector3(.027,.047,rear_len+front_len),RIM)
			for j in 2:
				var z:=.16-float(j)*.89
				_trim(Vector3(s*.414,sill+.062,z),Vector3(.57,.429,.173),CLOTH)
				_trim(Vector3(s*.414,sill+.312,z),Vector3(.334,.21,.166),CLOTH)
			if model==2 or model==3:
				_trim(Vector3(s*.481,cap+.069,-.46),Vector3(.049,.058,1.97),DARK)
				for m:float in [-1.,1.]:_trim(Vector3(s*.481,cap+.047,-.46+.796*m),Vector3(.063,.093,.092),DARK)
	if fine:_trim(Vector3(.0,sill,.847),Vector3(1.43,.167,.174),DARK)

func build(k:int,close:bool)->ArrayMesh:
	model=k
	fine=close
	wheel=RADIUS[k]
	width=WIDTH[k]
	end=HALF[k]
	axle=AXLE[k]
	cap=HEIGHT[k]
	_shell()
	_cabin()
	var arr:=[]
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX]=xyz
	arr[Mesh.ARRAY_NORMAL]=normals
	arr[Mesh.ARRAY_TEX_UV]=ids
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arr)
	return mesh

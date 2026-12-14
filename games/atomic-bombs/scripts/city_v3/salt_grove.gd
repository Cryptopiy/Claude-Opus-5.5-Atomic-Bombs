extends RefCounted
## Tree templates in metre-normalised space. Separate branch knots, curved limbs
## and directional fans of leaves. Internal visibility does not depend on camera.
var vertex:=PackedVector3Array()
var normal:=PackedVector3Array()
var color:=PackedColorArray()
var rng:=RandomNumberGenerator.new()
var detail:=false
var bark:=Color(.107,.073,.043)

func _tri(a:Vector3,b:Vector3,c:Vector3,paint:Color,smooth:Vector3=Vector3.ZERO)->void:
	var n:=(c-a).cross(b-a).normalized() if smooth==Vector3.ZERO else smooth
	vertex.append(a)
	vertex.append(b)
	vertex.append(c)
	for i in 3:
		normal.append(n)
		color.append(paint)

func _wood(a:Vector3,b:Vector3,base:float,top:float,c:Color,sides:int=5)->void:
	var axis:=a.direction_to(b)
	var x:=axis.cross(Vector3.BACK if absf(axis.z)<.83 else Vector3.RIGHT).normalized()
	var y:=axis.cross(x)
	for i in sides:
		var t:=TAU*float(i)/sides
		var u:=x*cos(t)+y*sin(t)
		var v:=x*cos(t+TAU/sides)+y*sin(t+TAU/sides)
		var n:=(u+v).normalized()
		var tint:=c*(.82+.14*cos(t))
		_tri(a+u*base,a+v*base,b+u*top,tint,n)
		_tri(b+u*top,a+v*base,b+v*top,tint,n)

func _fan(center:Vector3,r:float,h:float,leaf:Color,seed:float)->void:
	var m:=5 if not detail else 14
	for i in m:
		var az:=seed+(float(i)*2.399963)
		var u:=Vector3(cos(az),0.,sin(az))
		var v:=Vector3(-sin(az),0.,cos(az))
		var q:=sin(seed*11.7+i*2.7)
		var d:=.74+.26*q
		var n:=(u+Vector3.UP*(.79+.54*q)).normalized()
		var p:=center+Vector3.UP*h*.48*q+u*r*(.77+.22*q)
		var c:=leaf*(.96+.29*q)
		if detail:
			var a:=p-v*.27*r-u*.06*r
			var b:=p+v*.27*r
			var e:=p+u*.44*r+Vector3.UP*h*(.38+.28*q)
			var f:=p-u*.33*r-Vector3.UP*h*.139
			_tri(a,e,b,c,n)
			_tri(a,b,f,c*.83,n)
			if i%4==0:_wood(center,p,.0041,.0013,bark,3)
		else:
			var base:=center+u*r*.55
			var top:=center+Vector3.UP*h*.63
			_tri(base-v*r*.38,top,p+v*r*.53,c,n)
			_tri(p+v*r*.53,center-Vector3.UP*h*.467,base-v*r*.38,c*.83,n)

func build(index:int,near:bool)->ArrayMesh:
	detail=near
	rng.seed=1771+index*313
	var trunk:=Vector3(roundf(.5-index)*.023,.337+.074*index,.031)
	var mid:=Vector3(-.052+index*.047,.602,.062)
	var tip:=Vector3(.034,1.,-.06+.055*index)
	var base:Color=[Color(.148,.224,.082),Color(.092,.166,.061),Color(.19,.254,.096)][index]
	if not detail:
		_wood(Vector3(.0,-.076,.0),trunk,.032,.019,bark,8)
		_wood(trunk,mid,.022,.012,bark,6)
		_wood(mid,tip,.014,.003,bark,5)
	var scale:float=[1.,.733,1.121][index]
	for j in 11:
		var a:=j*2.39996+rng.randf_range(-.52,.52)
		var axis:=Vector3(cos(a),0.,sin(a))
		var start:=trunk.lerp(mid,j/11.)
		var t:=j/11.
		var bend:=start+axis*(.138*scale)+Vector3.UP*.158
		var reach:=rng.randf_range(.173,.337)*scale*(1.-t*.23)
		var end:=mid.lerp(tip,t)+axis*reach+Vector3.UP*rng.randf_range(-.04,.081)
		if not detail:
			_wood(start,bend,.013,.0076,bark,4)
			_wood(bend,end,.009,.0023,bark,3)
		else:
			for k in 3:
				var pos:=end+(axis.rotated(Vector3.UP,1.79*k)*.06+Vector3.UP*(.09-.042*k))*scale
				_wood(bend.lerp(end,.57),pos,.0039,.0015,bark,3)
				_fan(pos,.068*scale,.082,base.lerp(Color(.18,.212,.064),t*.44),a+1.12*k)
		var col:=base.lerp(Color(.24,.292,.112),.34*t)
		_fan(end,.123*scale,.135,col,a)
		_fan(bend.lerp(end,.49),.092*scale,.113,col.darkened(.13),a+1.42)
	var arrays:Array=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=vertex
	arrays[Mesh.ARRAY_NORMAL]=normal
	arrays[Mesh.ARRAY_COLOR]=color
	var out:=ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return out

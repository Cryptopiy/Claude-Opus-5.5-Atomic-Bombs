extends RefCounted
## Matching solids, not alpha masks. Both cut faces are closed; indexed
## orientation is shared between their intact and broken story poses.
var points:=PackedVector3Array()
var normals:=PackedVector3Array()
var flat:=false

func _xyz(x:float,y:float,z:float)->Vector3:
	return Vector3(y,z,x) if flat else Vector3(x,y,z)

func _tri(a:Vector3,b:Vector3,c:Vector3,aim:Vector3)->void:
	var normal:=(b-a).cross(c-a).normalized()
	var flip:=normal.dot(aim)>.0
	points.append(a)
	points.append(c if flip else b)
	points.append(b if flip else c)
	if not flip:normal=-normal
	for i in 3:normals.append(normal)

func _face(a:Vector3,b:Vector3,c:Vector3,d:Vector3,aim:Vector3)->void:
	_tri(a,b,c,aim)
	_tri(a,c,d,aim)

func build(index:int)->ArrayMesh:
	flat=index>=2
	var side:=1. if index%2!=0 else -1.
	var rim:float=.5*side
	var edge:=[Vector2(.137,-.5),Vector2(.007,-.311),Vector2(.053,-.194),
		Vector2(-.087,-.048),Vector2(-.023,.121),Vector2(-.141,.267),Vector2(.039,.5)]
	for i in range(1,edge.size()):
		var low:Vector2=edge[i-1]
		var high:Vector2=edge[i]
		var a:=_xyz(rim,low.y,.5)
		var b:=_xyz(low.x,low.y,.5)
		var c:=_xyz(high.x,high.y,.5)
		var e:=_xyz(rim,high.y,.5)
		var back:=_xyz(.0,.0,1.)
		_face(a,b,c,e,back)
		_face(a-back,b-back,c-back,e-back,-back)
		_face(a,e,e-back,a-back,_xyz(side,.0,.0))
		_face(b,c,c-back,b-back,_xyz(-side,.0,.0))
		if i==1:_face(a,b,b-back,a-back,_xyz(.0,-1.,.0))
		if i==edge.size()-1:_face(e,c,c-back,e-back,_xyz(.0,1.,.0))
	var arrays:=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=points
	arrays[Mesh.ARRAY_NORMAL]=normals
	var shape:=ArrayMesh.new()
	shape.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return shape

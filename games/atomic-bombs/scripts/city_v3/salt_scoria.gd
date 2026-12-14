extends RefCounted
## An asymmetric cast fragment with a chipped crown and covered base.
## Grown in a unit box to permit grounded, rigid instance transforms.
var positions:=PackedVector3Array()
var normals:=PackedVector3Array()

func _triangle(a:Vector3,b:Vector3,c:Vector3,direction:Vector3)->void:
	var n:=(b-a).cross(c-a).normalized()
	var flip:=n.dot(direction)>.0
	if not flip:n=-n
	positions.append(a)
	positions.append(c if flip else b)
	positions.append(b if flip else c)
	for j in 3:normals.append(n)

func build(index:int)->ArrayMesh:
	var low:=[]
	var high:=[]
	var sides:=7+index
	for i in sides:
		var a:=TAU*(float(i)+.131*sin(index*3.1+i*3.6))/sides
		var r:=.447+.057*sin(float(i)*2.192+index*2.7)
		var xz:=Vector3(cos(a),0.,sin(a))*r
		var chip:=.26+.26*absf(sin(i*.617+index*2.1))
		low.append(xz-Vector3.UP*.5)
		high.append(xz*(.81+.12*cos(i*3.3))+Vector3.UP*chip)
	for i in sides:
		var j:=(i+1)%sides
		var dir:Vector3=low[i]+low[j]
		dir.y=.0
		_triangle(low[i],low[j],Vector3(0.,-.5,0.),Vector3.DOWN)
		_triangle(high[i],high[j],Vector3(.026,.49,-.031),Vector3.UP)
		_triangle(low[i],low[j],high[i],dir)
		_triangle(high[i],low[j],high[j],dir)
	var data:=[]
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX]=positions
	data[Mesh.ARRAY_NORMAL]=normals
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data)
	return mesh

# The centre is level and load-independent. Sloping shoulders close against
# the neighbouring flats; no billboard, transparent decal or open bottom.
func bed(index:int)->ArrayMesh:
	var a:=[]
	var b:=[]
	var ring:=[Vector2(-.5,-.33),Vector2(-.31,-.5),Vector2(.287,-.5),Vector2(.5,-.347),
		Vector2(.5,.293),Vector2(.317,.5),Vector2(-.283,.5),Vector2(-.5,.345)]
	for i in ring.size():
		var v:Vector2=ring[i]
		var low:=v*(.985+.014*cos(i*3.47+index))
		var high:=v*(.741+.072*sin(i*2.311+index*2.611))
		a.append(Vector3(low.x,-.5,low.y))
		b.append(Vector3(high.x,.5,high.y))
	for i in a.size():
		var j:=(i+1)%a.size()
		var outward:Vector3=a[i]+a[j]
		outward.y=.0
		_triangle(a[i],a[j],Vector3(0.,-.5,0.),Vector3.DOWN)
		_triangle(b[i],b[j],Vector3(0.,.5,0.),Vector3.UP)
		_triangle(a[i],a[j],b[j],outward)
		_triangle(a[i],b[j],b[i],outward)
	var data:=[]
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX]=positions
	data[Mesh.ARRAY_NORMAL]=normals
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data)
	return mesh

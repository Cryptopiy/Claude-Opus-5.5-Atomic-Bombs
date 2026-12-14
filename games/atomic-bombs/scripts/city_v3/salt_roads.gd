extends RefCounted
## Worker-only road graph. A kerb and its paint stop at the edge of a junction;
## turns share the same mouth points as the adjoining streets.
const BED:=.272
const WALK:=.426
const SIZE:=512.
const TOL:=.018
const HALF_PATH:=2.34
var raw:Array=[]
var cells:Dictionary={}
var nodes:Array=[]
var links:Array=[]
var _source
var _parents:Array=[]
var _addresses:Dictionary={}
var _pin:Dictionary={}
var _cache:Dictionary={}
var joins:=0
var components:=0
var short_links:=0
var crossings:=0
var curb_turns:=0
var painted:=0
var plaza_arms:Array=[]
var guarded_corners:=0

class Tile:
	var points:=PackedVector3Array()
	var normal:=PackedVector3Array()
	var mapping:=PackedVector2Array()
	var detail:=PackedVector2Array()
	var shades:=PackedColorArray()
	var index:=PackedInt32Array()
	func add(pos:Vector3,c:Color,uv:Vector2,extra:Vector2,n:=Vector3.UP)->void:
		points.append(pos)
		normal.append(n)
		mapping.append(uv)
		detail.append(extra)
		shades.append(c)
	func polygon(a:Vector3,b:Vector3,c:Vector3,d:Vector3,col:Color,info:Vector2=Vector2.ZERO,ab:=Vector2.ZERO,cd:=Vector2.ZERO)->void:
		var j:=points.size()
		var n:=Vector3.UP
		if col.r>.088 and col.r<.10:
			n=(b-a).cross(c-a).normalized()
			if n.length_squared()<.2:n=Vector3.UP
		add(a,col,Vector2(-info.x,ab.x),info,n)
		add(b,col,Vector2(info.x,ab.x),info,n)
		add(c,col,Vector2(info.x,cd.x),info,n)
		add(d,col,Vector2(-info.x,cd.x),info,n)
		if (b-a).cross(c-a).y>0.:index.append_array(PackedInt32Array([j,j+2,j+1,j,j+3,j+2]))
		else:index.append_array(PackedInt32Array([j,j+1,j+2,j,j+2,j+3]))
	func face(a:Vector3,b:Vector3,c:Vector3,col:Color)->void:
		var j:=points.size()
		add(a,col,Vector2.ZERO,Vector2.ZERO)
		add(b,col,Vector2.ZERO,Vector2.ZERO)
		add(c,col,Vector2.ZERO,Vector2.ZERO)
		if (b-a).cross(c-a).y>0.:index.append_array(PackedInt32Array([j,j+2,j+1]))
		else:index.append_array(PackedInt32Array([j,j+1,j+2]))
	func mesh()->Array:
		var a:Array=[]
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX]=points
		a[Mesh.ARRAY_NORMAL]=normal
		a[Mesh.ARRAY_TEX_UV]=mapping
		a[Mesh.ARRAY_TEX_UV2]=detail
		a[Mesh.ARRAY_COLOR]=shades
		a[Mesh.ARRAY_INDEX]=index
		return a

func record(a:Vector2,b:Vector2,w:float)->void:
	if a.distance_squared_to(b)<.04:return
	raw.append([a,b,w,[0.,1.]])
	if minf(a.x,b.x)<2035. and maxf(a.x,b.x)>1765. and minf(a.y,b.y)<2460. and maxf(a.y,b.y)>2170.:plaza_arms.append([a,b,w*.5])

func _tile(p:Vector2)->Tile:
	var k:=Vector2i(floori(p.x/SIZE),floori(p.y/SIZE))
	if not cells.has(k):cells[k]=Tile.new()
	return cells[k]

func _point(p:Vector2,h:float)->Vector3:
	var z:=Vector2i(roundi(p.x*4.),roundi(p.y*4.))
	if not _cache.has(z):_cache[z]=_source.height(p.x,p.y)
	return Vector3(p.x,float(_cache[z])+h,-p.y)

func _split(i:Array,j:Array)->void:
	var a:Vector2=i[0]
	var b:Vector2=i[1]
	var c:Vector2=j[0]
	var d:Vector2=j[1]
	if minf(a.x,b.x)>maxf(c.x,d.x)+TOL or minf(c.x,d.x)>maxf(a.x,b.x)+TOL:return
	if minf(a.y,b.y)>maxf(c.y,d.y)+TOL or minf(c.y,d.y)>maxf(a.y,b.y)+TOL:return
	var x:=b-a
	var y:=d-c
	var det:=x.cross(y)
	if absf(det)<.01:
		if absf(x.cross(c-a))>x.length()*TOL:return
		for p in [c,d]:
			var u:float=(p-a).dot(x)/x.length_squared()
			if u>0. and u<1.:i[3].append(u)
		for p in [a,b]:
			var v:float=(p-c).dot(y)/y.length_squared()
			if v>0. and v<1.:j[3].append(v)
		return
	var u:=(c-a).cross(y)/det
	var v:=(c-a).cross(x)/det
	if u>=-.00001 and u<=1.00001 and v>=-.00001 and v<=1.00001:
		i[3].append(clampf(u,0.,1.))
		j[3].append(clampf(v,0.,1.))

func _address(p:Vector2)->int:
	var key:=Vector2i(roundi(p.x*10.),roundi(p.y*10.))
	if _addresses.has(key):return _addresses[key]
	var k:=nodes.size()
	_addresses[key]=k
	nodes.append({"at":p,"arms":[]})
	_parents.append(k)
	return k

func _root(i:int)->int:
	while _parents[i]!=i:
		_parents[i]=_parents[_parents[i]]
		i=_parents[i]
	return i

func _bind(a:int,b:int)->void:
	var i:=_root(a)
	var j:=_root(b)
	if i!=j:_parents[maxi(i,j)]=mini(i,j)

func _graph()->void:
	for i in raw.size():
		for j in i:_split(raw[i],raw[j])
	var initial:Array=[]
	for line in raw:
		var params:Array=line[3]
		params.sort()
		var a:Vector2=line[0]
		var b:Vector2=line[1]
		var prev:=_address(a)
		for t in params:
			var p:=_address(a.lerp(b,float(t)))
			if p==prev:continue
			if Vector2(nodes[prev].at).distance_to(nodes[p].at)<maxf(8.7,float(line[2])*.63):
				_bind(prev,p)
				short_links+=1
			initial.append([prev,p,float(line[2])*.5])
			prev=p
	var seen:Dictionary={}
	for l in initial:
		var u:=_root(int(l[0]))
		var v:=_root(int(l[1]))
		if u==v:continue
		var key:=Vector2i(mini(u,v),maxi(u,v))
		if seen.has(key):
			var old:Dictionary=seen[key]
			old.r=maxf(float(old.r),float(l[2]))
			continue
		var length:float=nodes[u].at.distance_to(nodes[v].at)
		var link:={"u":u,"v":v,"r":l[2],"length":length,"trim":[0.,0.]}
		links.append(link)
		seen[key]=link
	for e in links:
		var dir:=Vector2(nodes[e.v].at)-Vector2(nodes[e.u].at)
		dir=dir.normalized()
		for j in 2:
			var at:int=e.u if j==0 else e.v
			var d:=dir if j==0 else -dir
			nodes[at].arms.append({"d":d,"dir":d.angle(),"r":e.r,"i":j,"edge":e})
	for node in nodes:
		var arms:Array=node.arms
		if arms.is_empty():continue
		arms.sort_custom(func(m,n):return m.dir<n.dir)
		if arms.size()>=3:joins+=1
		for a in arms:
			var trim:=.62
			if arms.size()>1:
				for other in arms:
					if a.dir==other.dir:continue
					var co:float=a.d.dot(other.d)
					if co<-.962:continue
					var si:float=absf(a.d.cross(other.d))
					var h:float=(float(other.r)+maxf(0.,co)*float(a.r))/maxf(.26,si)
					trim=maxf(trim,minf(33.,h+2.55))
			a.trim=minf(trim,float(a.edge.length)*.459)
			a.edge.trim[a.i]=a.trim
			a.crossing=arms.size()>=3 and a.edge.length>=37. and a.r>=4. and (arms.size()>=4 or a.r>=6.)
			if a.crossing:crossings+=1
	var conn:Dictionary={}
	for e in links:_bind(e.u,e.v)
	for e in links:conn[_root(e.u)]=true
	components=conn.size()

func _square_clear(p:Vector2)->bool:
	for a in plaza_arms:
		# Test the finite, trimmed strip: a radius cap at an untrimmed
		# endpoint used to erase its own corner and its connecting ramp.
		var dir:Vector2=a[1]-a[0]
		var along:=dir.dot(p-a[0])
		if along<=0. or along>=dir.length_squared():continue
		if absf(dir.cross(p-a[0]))<dir.length()*(float(a[2])-.113):return false
	return true

func _kerb(tile:Tile,a:Vector2,b:Vector2,x:Vector2,y:Vector2,drop0:float,drop1:float)->void:
	var mid:=a.lerp(b,.5)
	if mid.x<1765. or mid.x>2035. or mid.y<2170. or mid.y>2460.:
		_kerb_quad(tile,a,b,x,y,drop0,drop1)
		return
	# Clip the inner rim against every adjoining carriageway in the unequal
	# fork; one cannot extend the small mouth through a wider turning lane.
	var n:=clampi(ceili(a.distance_to(b)/.66),1,64)
	for j in n:
		var u:=float(j)/float(n)
		var v:=float(j+1)/float(n)
		var t:=(u+v)*.5
		if _square_clear(a.lerp(b,t)):
			var thickness:=1.
			while thickness>.17 and not _square_clear(a.lerp(b,t).lerp(x.lerp(y,t),thickness)):thickness-=.14
			_kerb_quad(tile,a.lerp(b,u),a.lerp(b,v),a.lerp(b,u).lerp(x.lerp(y,u),thickness),a.lerp(b,v).lerp(x.lerp(y,v),thickness),lerpf(drop0,drop1,u),lerpf(drop0,drop1,v))
		else:guarded_corners+=1

func _kerb_quad(tile:Tile,a:Vector2,b:Vector2,x:Vector2,y:Vector2,drop0:float,drop1:float)->void:
	var pa:=_point(a,WALK-drop0)
	var pb:=_point(b,WALK-drop1)
	var fa:=_point(a,BED-.12)
	var fb:=_point(b,BED-.12)
	var ia:=a.lerp(x,.104)
	var ib:=b.lerp(y,.104)
	var la:=_point(ia,WALK-drop0)
	var lb:=_point(ib,WALK-drop1)
	# End vertices are shared by the corner patch and the straight walk.
	tile.polygon(fa,fb,pb,pa,Color(3./32.,0,0))
	tile.polygon(pa,pb,lb,la,Color(4./32.,0,0))
	tile.polygon(la,lb,_point(y,WALK),_point(x,WALK),Color(2./32.,0,0))
	tile.polygon(_point(y,WALK),_point(x,WALK),_point(x,BED-.22),_point(y,BED-.22),Color(3./32.,0,0))

func _rim(a:Vector2,b:Vector2,d:Vector2,e:Vector2)->Vector2:
	var denom:=d.cross(e)
	if absf(denom)<.05:return a.lerp(b,.5)
	var control:=a+d*((b-a).cross(e)/denom)
	if control.distance_to(a)>a.distance_to(b)*1.75:return a.lerp(b,.5)
	return control

func _hub(node:Dictionary)->void:
	var arms:Array=node.arms
	if arms.is_empty():return
	var p:Vector2=node.at
	var tile:=_tile(p)
	var mid:=_point(p,BED)
	var asphalt:=Color(0,0,0)
	for i in arms.size():
		var a:Dictionary=arms[i]
		var b:Dictionary=arms[(i+1)%arms.size()]
		var d:Vector2=a.d
		var e:Vector2=b.d
		var normal:=Vector2(-d.y,d.x)
		var next:=Vector2(-e.y,e.x)
		var m:=p+d*float(a.trim)
		var pa:=m+normal*float(a.r)
		var pb:=p+e*float(b.trim)-next*float(b.r)
		tile.face(mid,_point(m-normal*float(a.r),BED),_point(pa,BED),asphalt)
		var ua:=pa+normal*HALF_PATH
		var ub:=pb-next*HALF_PATH
		var angle:=fposmod(float(b.dir)-float(a.dir),TAU)
		if arms.size()==1:angle=TAU
		var steps:=1 if absf(angle-PI)<.05 else (7 if arms.size()==1 else 3)
		var c:=_rim(pa,pb,d,e)
		var oc:=_rim(ua,ub,d,e)
		var last:=pa
		var outer:=ua
		for j in range(1,steps+1):
			var t:=float(j)/float(steps)
			var here:=pa.lerp(c,t).lerp(c.lerp(pb,t),t)
			var far:=ua.lerp(oc,t).lerp(oc.lerp(ub,t),t)
			if arms.size()==1:
				here=m+normal.rotated(PI*t)*float(a.r)
				far=m+normal.rotated(PI*t)*(float(a.r)+HALF_PATH)
			if here.distance_squared_to(last)>.0004:
				tile.face(mid,_point(last,BED),_point(here,BED),asphalt)
				if angle>.4:
					_kerb(tile,last,here,outer,far,.0,.0)
					curb_turns+=1
			last=here
			outer=far

func _ramp(s:float,span:float,ca:bool,cb:bool)->float:
	var e:=100.
	if ca:e=absf(s-2.67)
	if cb:e=minf(e,absf(span-s-2.67))
	return .135*(1.-smoothstep(1.48,2.38,e))

func _strip(e:Dictionary)->void:
	var p:Vector2=nodes[e.u].at
	var q:Vector2=nodes[e.v].at
	var d:=p.direction_to(q)
	var n:=Vector2(-d.y,d.x)
	var a:=p+d*float(e.trim[0])
	var b:=q-d*float(e.trim[1])
	var length:=a.distance_to(b)
	if length<.1:return
	var ca:bool=length>=14.9 and nodes[e.u].arms.size()>=3 and e.length>=37. and e.r>=4. and (nodes[e.u].arms.size()>=4 or e.r>=6.)
	var cb:bool=length>=14.9 and nodes[e.v].arms.size()>=3 and e.length>=37. and e.r>=4. and (nodes[e.v].arms.size()>=4 or e.r>=6.)
	var params:Array=[0.,length]
	if ca:params.append_array([1.23,4.11,5.08])
	if cb:params.append_array([length-5.08,length-4.11,length-1.23])
	for j in range(1,ceili(length/36.)):params.append(float(j)*36.)
	params.sort()
	var half:float=e.r
	var color:=Color(1./32.,float(ca),float(cb),fposmod(p.x*.11+p.y*.27,1.))
	for k in range(1,params.size()):
		var first:float=params[k-1]
		var end:float=params[k]
		if first<0. or end>length or end-first<.001:continue
		var m:=a+d*first
		var r:=a+d*end
		var tile:=_tile(m.lerp(r,.5))
		tile.polygon(_point(m-n*half,BED),_point(m+n*half,BED),_point(r+n*half,BED),_point(r-n*half,BED),
			color,Vector2(half,length),Vector2(first,0),Vector2(end,0))
		for sign_n in [-1.,1.]:
			var across:=n*float(sign_n)
			_kerb(tile,m+across*half,r+across*half,m+across*(half+HALF_PATH),r+across*(half+HALF_PATH),
				_ramp(first,length,ca,cb),_ramp(end,length,ca,cb))
		painted+=1

func build(gen)->void:
	_source=gen
	_graph()
	plaza_arms.clear()
	for link in links:
		var a:Vector2=nodes[link.u].at
		var b:Vector2=nodes[link.v].at
		if maxf(a.x,b.x)<1750. or minf(a.x,b.x)>2050. or maxf(a.y,b.y)<2150. or minf(a.y,b.y)>2480.:continue
		var axis:=a.direction_to(b)
		plaza_arms.append([a+axis*float(link.trim[0]),b-axis*float(link.trim[1]),link.r])
	for node in nodes:_hub(node)
	for e in links:_strip(e)
	_source=null
	_cache.clear()
	_parents.clear()
	_addresses.clear()
	print("V3 STREETS source=",raw.size()," links=",links.size()," nodes=",joins," components=",components," stripe_ends=",crossings," turns=",curb_turns," tiles=",cells.size()," trimmed=",guarded_corners)

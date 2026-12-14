extends RefCounted
## Salt Light: a set dresser for large addresses. The wing grids are local art
## surfaces, not a simulation. The same tops are used by both levels of detail.
## The central walk and pavements are outside the decorated rectangle.
const INNER:=2.46
const EDGE:=.62
const STONE:=Color(.311,.278,.234)
const BOND:=Color(.136,.129,.125)
const SHALE:=Color(.169,.192,.204)
const MICA:=Color(.534,.459,.37)
const STEEL:=Color(.107,.197,.221)
var home:=Vector3.ZERO
var mir:=1.
var hw:=0.
var hd:=0.
var nx:=0
var nz:=0
var sx:=0.
var sz:=0.
var tag:=0
var band:=0
var storeys:=0
var variant:=0
var seed_value:=.0
var pads:=PackedFloat32Array()

static func applies(id:String,w:float,d:float,h:float,local:bool)->bool:
	return not local and id in ["D","C","E"] and h>=24.35 and w>=14. and d>=14.

func _n(a:float,b:float=0.)->float:
	var x:=fposmod((a+seed_value)*.31971+b*.58791,1.)
	return fposmod((x+1.317)*(x+.39)*7.311+seed_value,1.)

func fit(p:Vector3,w:float,d:float,h:float,angle:float,t:int,v:float)->void:
	home=p+Vector3.UP*.435
	mir=1. if absf(angle)<.8 else -1.
	hw=w*.5-EDGE
	hd=d*.5-EDGE
	nx=clampi(ceili((hw-INNER)/5.56),1,6)
	nz=clampi(ceili(hd*2./6.32),2,13)
	sx=(hw-INNER)/nx
	sz=hd*2./nz
	tag=t
	band=floori(float(t)*.015625)
	storeys=clampi(roundi((h-.435)/3.533),6,20)
	seed_value=fposmod(v*.517+float(tag)*.0171+p.x*.1183-p.z*.271,1.)
	variant=posmod(floori(seed_value*9.)+tag,4)
	if band<2:return
	# Each wing is made from shared, closed, uneven stepped volumes. A peak
	# wanders between rows; neither the number of storeys nor their height
	# can turn a narrow standing return into a strip as tall as the house.
	for side in 2:
		var bx:=.27+.54*_n(side+6.33)
		var bz:=.27+.53*_n(side+3.78,1.)
		var rise:=2.17+2.86*_n(12.705,side)
		for ix in nx:
			for iz in nz:
				var lane:=float(ix)+.5
				var row:=float(iz)+.5
				var dist:=Vector2((lane/nx-bx)*1.242,(row/nz-bz)*1.38).length()
				var ridge:=1.-smoothstep(.028,.813,dist)
				var noise:=_n(lane*1.72+side*2.39,row*2.173)
				var swath:=_n(side*3.1+lane*.644,row*.471)
				var y:=.196+rise*ridge*(.54+.77*swath)+1.03*noise
				if iz==0 or iz==nz-1:y*=.253+.576*noise
				if ix==0:y=minf(y,2.1+noise*1.52)
				if swath<.216 or (ix==nx-1 and noise<.411):y*=.22
				y=minf(6.54,y)
				pads.append(roundf(y*32.)/32.)

func _slot(wing:int,i:int,j:int)->int:
	return (wing*nx+i)*nz+j

func _sign_x(wing:int)->float:
	return -1. if wing==0 else 1.

# Three signed/unsigned bytes exactly represented by the spare height channel.
# Protect a full margin around the vault. The offsets are translations; the
# animation library never stretches rooms, windows or floor thickness.
func stamp(at:Vector3,dims:Vector3,axes:Basis,track:int,side:int,phase:float)->float:
	var wing:=side-1
	var sign_x:=_sign_x(wing)*mir
	var u:=(at.x-home.x)*sign_x
	var z:=(at.z-home.z)*mir
	var i:=clampi(floori((u-INNER)/sx),0,nx-1)
	var j:=clampi(floori((z+hd)/sz),0,nz-1)
	# Pull some of the outer bays into the next occupied pocket. The
	# straight perimeter of the old building is no longer the top outline.
	if pads[_slot(wing,i,j)]<.98 and phase>.237:
		var inward:=maxi(0,i-1)
		var around:=clampi(j+(-1 if j>=nz-1 or (j>0 and phase<.61) else 1),0,nz-1)
		if pads[_slot(wing,inward,j)]>pads[_slot(wing,i,around)]:i=inward
		else:j=around
	var cx:=INNER+(i+.5)*sx
	var cz:=-hd+(j+.5)*sz
	var r:=_n(phase+u*.181,z*.274)
	var t:=_n(z*.521+at.y*.291,phase)
	var ax:=axes.x.abs()*dims.x+axes.y.abs()*dims.y+axes.z.abs()*dims.z
	var rx:=ax.x*.5+.147
	var rz:=ax.z*.5+.147
	# The tall wall pieces all have short courses and rotate about the
	# long edge. Include their tipped heights in the clearance calculation.
	if track in [9,22,23]:
		if ax.x>ax.z:rz=maxf(rz,ax.y*.5+.227)
		else:rx=maxf(rx,ax.y*.5+.227)
	var tx:=clampf(cx+(r-.5)*sx*.392,INNER+minf(rx,.497*(hw-INNER)),hw-minf(rx,.497*(hw-INNER)))
	var tz:=clampf(cz+(t-.5)*sz*.417,-hd+rz,hd-rz)
	var actual_i:=clampi(floori((tx-INNER)/sx),0,nx-1)
	var actual_j:=clampi(floori((tz+hd)/sz),0,nz-1)
	var top:=pads[_slot(wing,actual_i,actual_j)]
	var dx:=clampi(roundi((tx-u)*sign_x*8.)+128,0,255)
	var dz:=clampi(roundi((tz-z)*mir*8.)+128,0,255)
	var gy:=clampi(roundi(top*32.),0,255)
	return -float(1+(dx<<16)+(dz<<8)+gy)

# Independently broken but solid terraces for the long views. Pieces fill
# defined floor cells, not the road or the aperture in the street kit.
func courses(a,h:float,col:Color)->void:
	var steps:=storeys
	for side in 2:
		if side==1 and band<3:continue
		var sign_x:=_sign_x(side)
		var wing:=side+1
		var bare:=STONE.lerp(col,.37)
		for ix in nx:
			for iz in nz:
				var k:=_slot(side,ix,iz)
				var u:=_n(k*.716,3.55)
				var v:=_n(k*.183,4.217)
				var x:=sign_x*(INNER+(ix+.5)*sx)
				var z:=-hd+(iz+.5)*sz
				var y:=pads[k]
				var core:=BOND.lerp(bare,.21+.55*u)
				var toe:=Basis(Vector3.UP,(u-.5)*.177)
				var phase:=.08+.73*v
				# Sloping closed octagon, flat receiving face. Each cell has
				# an explicit footing from the surface to its individual top.
				a.item(x,(y-.061)*.5,z,sx*1.113,y+.061,sz*1.091,core,9,29+k%3,toe,28,wing,phase)
				var n:=2 if v>.513 else 1
				for g in n:
					var ax:=x+sx*(u-.5)*.72
					var az:=z+sz*(.27 if g==0 else -.24)
					var sy:=.52+(.45+.82*u)*y*.38
					var yaw:=.147*float(k%5)-.415
					a.item(ax,y-.294*sy,az,sx*(.58+.29*u),sy,sz*(.43+.32*v),bare.lerp(BOND,v*.481),9,
						22+(g+k)%3,Basis(Vector3.UP,yaw),28,wing,phase)
				# Pitched facets above the bed break up the plane between slabs.
				# Each crest has a buried lower face and a chipped perimeter.
				for shard in range(2 if u>.43 else 1):
					var f:=_n(k*.97,shard+.69)
					var g:=_n(k*1.39,shard+.04)
					var crest_h:=.47+f*.79
					var pos_x:=x+sx*(f-.48)*.476
					var pos_z:=z+sz*(.131-.26*shard)
					var ax:=Basis.from_euler(Vector3((g-.47)*.33,.68*(f-.53),.33*(u-.5)))
					var tone:=STONE.lerp(MICA,g*.64).lerp(SHALE,.23*u)
					a.item(pos_x,y+.11*crest_h,pos_z,sx*(.324+.22*u),crest_h,sz*(.292+.23*v),tone,9,
						22+(shard+k)%3,ax,29,wing,phase)
				if u>.526 and y>.69 or (iz==0 and ix==nx-1):
					# Short, broad returns, two bonded faces and a chipped
					# stepped crown. Absolute caps do not depend on h.
					var rise:=.52+2.04*v
					var breadth:=minf(sx*.833,1.93+1.57*u)
					var rx:=x+sign_x*sx*(v-.5)*.228
					var rz:=z+sz*(u-.5)*.427
					var face:=col.lerp(SHALE,.26+.32*v)
					var yaw:=.42*(u-.5)
					var turn:=Basis(Vector3.UP,yaw)
					var mid:=Vector3(rx,y-.162,rz)
					var child:=mid+turn*Vector3(sign_x*(breadth*.5-.24),.0,-.738)
					a.item(rx,mid.y+rise*.5,rz,breadth,rise,.603,face,20,0,turn,29,wing,phase)
					a.item(child.x,mid.y+rise*.319,child.z,.521,rise*.638,1.734,face.darkened(.21),9,0,turn,29,wing,phase)
					for tooth in 3:
						var f:=_n(k*.712,float(tooth)*1.57)
						var cp:=mid+turn*Vector3(float(tooth-1)*breadth*.303,rise-.083,.0)
						var jag:=.21+.786*f
						a.item(cp.x,cp.y+jag*.27,cp.z,breadth*.382,jag,.647,face.lerp(MICA,.31),9,
							22+(k+tooth)%3,turn,29,wing,phase)
				if (k+variant)%3==0:
					# A broken slab with an exposed bright rim and a dark
					# underside: real thickness, not a luminous white plane.
					var lean:=Basis.from_euler(Vector3((v-.52)*.231,.217*(u-.5),.179*(u-.397)))
					var lip:=bare.lerp(MICA,.24+.26*u)
					a.item(x,y+.094,z,sx*.696,.243,sz*.671,lip,9,27+(k%2),lean,29,wing,phase)
				if iz==clampi(floori(nz*(.194+.613*_n(side+ix*1.39))),1,nz-2) and ix%2==0:
					_cutaway(a,x,z,y,sx,sz,wing,u,v,phase)
		# The cutaway contains the intermediate storey lines behind the
		# facade, in short runs at different depths rather than one sheet.
		for floor_index in range(1,steps):
			var elevation:=(h-.435)*float(floor_index)/float(steps)
			for lateral in nx:
				var pick:=_n(lateral+side*.363,floor_index*.873)
				var x:=sign_x*(INNER+sx*(lateral+.5))
				var j:=int(floor_index*3+lateral*5+variant)%nz
				if lateral==0:j=0 if floor_index%2==0 else nz-1
				var z:=-hd+sz*(j+.5)
				var shade:=MICA.lerp(STONE,.31+.53*pick)
				a.item(x,elevation,z,sx-.024,.197+pick*.059,sz-.106,shade,9,0,Basis.IDENTITY,1,wing,pick)

	if band==3:_vault(a)

func _cutaway(a,x:float,z:float,y:float,span:float,depth:float,wing:int,u:float,v:float,f:float)->void:
	# Only occasional bays retain the back of a real room. A partially
	# exposed opening, return and broken top keep depth in the long lens.
	var wide:=minf(span*.725,3.54)
	var high:=1.89+1.4*u
	var origin:=Vector3(x,y-.209,z)
	var turn:=Basis(Vector3.UP,(v-.51)*.65)
	var t:=SHALE.lerp(Color(.381,.182,.111),u)
	var lining:=STONE.lerp(MICA,.31+v*.39)
	var sign_x:=_sign_x(wing-1)
	var child:=origin+turn*Vector3(sign_x*(wide*.5-.17),high*.431,-depth*.127)
	a.item(child.x,child.y,child.z,.49,high*.862,depth*.408,t,20,0,turn,29,wing,f)
	var across:=origin+turn*Vector3(.0,.0,depth*.094)
	a.item(across.x,across.y+high*.173,across.z,wide,high*.346,.37,lining,9,0,turn,29,wing,f)
	for side:float in [-1.,1.]:
		var edge:=across+turn*Vector3(side*wide*.381,high*.653,.0)
		a.item(edge.x,edge.y,edge.z,wide*.238,high*.694,.413,t,20,0,turn,29,wing,f)
		var tooth:=edge+Vector3.UP*(high*.352)
		a.item(tooth.x,tooth.y,tooth.z,wide*.263,.426,.499,lining,9,23,turn,29,wing,f)
	var sill:=across+turn*Vector3(.0,high*.34,.132)
	a.item(sill.x,sill.y,sill.z,wide*.593,.11,.38,STEEL,5,0,turn,29,wing,f)
	var lip:=across+turn*Vector3(.0,high*.911,.0)
	a.item(lip.x,lip.y,lip.z,wide,.333,.434,t,20,0,turn,29,wing,f)
	# A thick, chipped partial ceiling on the retained walls.
	var hood:=origin+turn*Vector3(sign_x*wide*.16,high-.126,-depth*.018)
	a.item(hood.x,hood.y,hood.z,wide*.733,.269,depth*.413,lining,9,27+(wing%2),turn,29,wing,f)

func _vault(a)->void:
	# The arcade is still open inside. Short fragments sit over the two
	# jambs, never below the ceiling, with different spans and real gaps.
	for j in range(1,nz-1):
		var v:=_n(float(j)*1.337,7.37)
		var u:=_n(float(j)*1.413,13.119)
		var z:=-hd+(j+.5)*sz
		if v<.246:continue
		var span:=sz*(.416+.283*u)
		var top:=3.448+.821*v
		var tone:=STONE.lerp(BOND,u)
		for edge:float in [-1.,1.]:
			var x:=edge*2.39
			a.item(x,top*.492-.035,z,.71,top,span,tone,20,0,Basis.IDENTITY,28,1,v)
		var turn:=Basis(Vector3.UP,.086*(u-.5))
		a.item(.0,top-.041,z,5.395,.266,span*.872,tone,9,0,turn,30,1,v)
		for i in 5:
			var phase:=_n(j*.233,i*.371)
			var x:=(i-2.)*1.18
			var ridge:=.29+1.214*phase
			var right:=z+span*.454*(phase-.38)
			a.item(x,top+.14*ridge,right,1.54+.56*phase,ridge,span*(.57+.32*u),tone.lerp(MICA,.27*phase),9,
				22+(i+j)%3,Basis(Vector3.UP,(phase-.48)*.317),30,1,v)

# The previous top storey was a solid block. Keep its silhouette intact
# before the cue, but build its sides and returns from shallow real panels.
func loft(a,c:Vector3,w:float,h:float,d:float,col:Color,finish:int,wing_hint:int=-1)->void:
	var rows:=maxi(1,ceili(h/2.63))
	var rise:=h/rows
	var span_x:=maxi(1,ceili(w/4.83))
	var span_d:=maxi(1,ceili(d/5.05))
	var dx:=w/span_x
	var dz:=d/span_d
	for row in rows:
		var y:=c.y+(row+.5)*rise-h*.5
		for edge:float in [-1.,1.]:
			for ix in span_x:
				var x:=c.x+(ix+.5)*dx-w*.5
				var wing:=wing_hint if wing_hint>0 else (1 if x<0. else 2)
				a.item(x,y,c.z+edge*(d*.5-.129),dx,rise,.258,col,finish,0,Basis.IDENTITY,9,wing,_n(x+y,edge))
			for iz in span_d:
				var x:=c.x+edge*(w*.5-.116)
				var z:=c.z+(iz+.5)*dz-d*.5
				var wing:=wing_hint if wing_hint>0 else (1 if x<0. else 2)
				a.item(x,y,z,.232,rise,dz,col.darkened(.146),finish,0,Basis.IDENTITY,9,wing,_n(z-y,edge))

func crown(a,w:float,d:float,h:float,col:Color)->void:
	# Leave the stair cap below in place. Add a stepped club floor, paired
	# lift houses, roof gallery or staggered skylights to mark the street.
	var facing:=SHALE.lerp(col,.291)
	var accent:=STEEL.lerp(Color(.543,.247,.118),seed_value)
	var roof_h:=h-.435+.18
	var fourth:=mini(4,maxi(2,roundi(w*.101)))
	for side in 2:
		var s:=_sign_x(side)
		var wing:=side+1
		var span:=(hw-.39)/float(fourth)
		var axis:=1. if variant!=3 else -1.
		for j in fourth:
			var width:=span-.044
			var x:=s*(j+.5)*span
			var z:=axis*d*.314
			var phase:=_n(j+1.5,side+.813)
			var levels:=2 if variant==0 and j<fourth-1 else 1
			if variant==1:levels=2 if j==1 else 0
			if variant==2:levels=1 if (side==0 or j<2) else 0
			if variant==3:levels=1 if j<fourth-1 else 0
			if levels==0:continue
			var deep:=minf(4.85,d*(.123 if variant!=3 else .077))
			var rise:=(1.34 if variant==3 else 3.04)
			for floor_index in levels:
				var yy:=roof_h+rise*(floor_index+.5)
				var c:=facing.lerp(accent,.184*phase)
				loft(a,Vector3(x,yy,z),width,rise,deep,c,2,wing)
				a.item(x,yy+.042,z+deep*.503,width*.944,rise*.55,.094,STEEL,10,0,Basis.IDENTITY,9,wing,phase)
			a.item(x,roof_h+rise*levels+.117,z,width+.04,.241,deep+.297,accent,11,0,Basis.IDENTITY,11,wing,phase)
		# Two short continuous bands, with corners and a different top
		# storey on each side. All are split into the same short groups.
		for r in 2:
			var y:=h-.91-(1.+variant*.39+r*(1.9+side*.71))*3.44
			if y<6.12:continue
			for i in fourth:
				var x:=s*(i+.5)*(w*.5/fourth)
				var width:=w*.5/fourth-.024
				for back in [-1.,1.]:
					a.item(x,y,back*(d*.5+.086),width,.294,.437,accent if r==0 else facing,5,0,Basis.IDENTITY,1,wing,_n(i,r))
		# Raised garden screens and ribs on a common light well.
		if variant==3 or variant==1:
			var z0:=d*.123
			for j in 3:
				var x:=s*w*(.121+j*.081)
				var pitch:=Basis(Vector3.RIGHT,-.21)
				a.item(x,roof_h+.617,z0,w*.073,.14,4.29,STEEL,11,0,pitch,11,wing,_n(j))
				a.item(x,roof_h+.54,z0-1.92,w*.071,.995,.18,accent,5,0,Basis.IDENTITY,11,wing,_n(j))

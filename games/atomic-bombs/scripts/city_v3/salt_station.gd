extends RefCounted
## A single authored landmark, built in world space. The passage through it is real.
const STONE:=Color(.67,.61,.475)
const CERAMIC:=Color(.49,.54,.53)
const COPPER:=Color(.112,.34,.298)
const BRASS:=Color(.69,.391,.17)
const DARK:=Color(.056,.076,.083)
const WINDOW:=Color(.134,.212,.235)
const LIME:=Color(.75,.735,.64)
const AMBER:=Color(1.,.61,.19)
const BRICK:=Color(.396,.236,.153)
var gen
var datum:=0.

func _box(x:float,s:float,h:float,w:float,y:float,d:float,c:Color,k:int=0,detail:bool=false,a:float=0.)->void:
	gen.block(Vector3(x,datum+h,-s),Vector3(w,y,d),c,k,3,Basis(Vector3.UP,a),detail)

func dress(source)->void:
	gen=source
	datum=gen.height(1920,2360)
	# Ribbed sandstone piers; a green copper return frames the upper void.
	_box(1898,2360,46.6,20,95.,46.,STONE,0)
	_box(1942,2360,30.,20,63.,46.,CERAMIC,0)
	_box(1897,2360,94.9,18,2.2,45.,COPPER)
	_box(1942,2360,61.37,20,1.26,46.,BRASS)
	_box(1919.5,2360,50.9,29,6.8,43.,STONE)
	_box(1911,2360,60.9,17,5.6,43.,STONE)
	_box(1929,2360,59.,11,5.3,43.,CERAMIC)
	_box(1910,2360,57.,3.8,6.,43.,STONE)
	for sign_s in [-1.,1.]:
		var f:=2360.+float(sign_s)*23.1
		for i in 8:
			_box(1889.+2.45*i,f,47.,.41,93.,1.25,LIME)
			_box(1933.+2.44*i,f,31.,.38,61.,1.1,COPPER)
		_box(1905.8,f,75.,2.8,30.,1.62,COPPER)
		_box(1911,f,62.,15.,2.6,1.66,COPPER,15)
		_box(1928.8,f,60.,10.,2.3,1.72,COPPER,15)
		_box(1897,f,90.,18.75,2.6,1.5,COPPER)
		_box(1906.1,f,76.,.72,31.,1.87,AMBER,8)
		_box(1912,f,60.,13.4,1.12,1.85,AMBER,8)
		_box(1927.8,f,58.4,10.6,1.12,1.89,AMBER,8)
		_box(1920,f,49.,25.,1.67,1.81,AMBER,8)
		for j in 10:
			_box(1897.8,f,8.+j*3.69,16.,1.33,.81,WINDOW,4)
			_box(1942,f,7.3+j*3.71,17.,1.34,.9,WINDOW,4)
		# Clock is an actual dial and hands on both frontages, no logo or signage texture.
		for j in 48:
			var a:=float(j)/48.*TAU
			var stretch:=1.27 if j%4==0 else .44
			gen.block(Vector3(1897.8+sin(a)*6.7,datum+74.+cos(a)*6.7,-f-sign_s*1.03),Vector3(.34,stretch,.24),LIME,8,3,Basis(Vector3.BACK,-a))
		for hand in [Vector2(4.4,.74),Vector2(5.5,-1.62)]:
			gen.block(Vector3(1897.8+sin(hand.y)*hand.x*.5,datum+74.+cos(hand.y)*hand.x*.5,-f-sign_s*1.14),
				Vector3(.32,hand.x,.22),DARK,0,3,Basis(Vector3.BACK,-hand.y))
	for j in 12:
		var s:=2339.+j*3.8
		_box(1887.6,s,45.4,.8,90.6,.72,COPPER)
		_box(1952.4,s,30.,.8,60.,.69,LIME)
		_box(1887.11,s,43.8,.34,4.2,2.42,AMBER,4)
		_box(1908.44,s,23.5,.87,47.,.67,BRASS,0,true)
		_box(1931.49,s,23.5,.87,47.,.67,BRASS,0,true)
	for j in 8:
		_box(1898,2333.-j*.51,.17-.072*j,18.,.73,.69,STONE,3,true)
	_box(1898,2335.6,3.8,14.,7.6,2.,DARK)
	for j in 4:
		_box(1892.9+j*3.37,2334.52,3.1,3.12,5.92,.17,WINDOW,10,true)
		_box(1892.9+j*3.37,2334.4,3.2,.09,6.2,.12,BRASS,0,true)
	_box(1898,2333.2,8.48,20.,.75,8.,COPPER)
	_box(1898,2329.19,8.25,18.3,.24,.1,AMBER,4)
	# Market plinth beside the station. Animated sections use matching centres.
	_box(1872,2368,.14,28.,1.3,44.,BRICK,3)
	_box(1872,2388,4.4,28.,8.5,1.52,DARK)
	for j in 6:
		_box(1859.3+j*5.15,2387,3.5,4.62,6.,.73,WINDOW,10)
	# Non-repeating shops around the square. Low edges protect the view over the old yards.
	var lots:=[
		[1779,2180,30,33,12],[1827,2188,36,39,19],[1984,2183,41,38,32],[2035,2187,47,44,21],
		[1788,2260,47,52,22],[1822,2291,20,31,17],[2033,2270,51,61,29],
		[1788,2374,45,57,24],[2031,2377,48,57,25],[1789,2453,49,60,24],
		[1858,2467,44,43,20],[1999,2466,38,45,18],[2048,2530,44,48,32],
		[1790,2521,48,42,37],[1868,2531,38,35,30],[2055,2467,36,44,31]]
	var idx:=0
	for lot in lots:
		var x:float=lot[0]
		var s:float=lot[1]
		var w:float=lot[2]
		var dep:float=lot[3]
		var h:float=lot[4]
		var c:Color=[BRICK,STONE,CERAMIC,Color(.31,.292,.223)][idx%4]
		gen.parcels.record(gen,gen.world(x,s),w,dep,h,c,fposmod(.132+idx*.368,1.),3,"C",0.,true)
		idx+=1
	# Stops, weathered paving, tram bed, two tracks and overhanging lights.
	for sign_x in [-1.,1.]:
		var x:=1920.+14.*float(sign_x)
		gen.line(Vector2(x,2140),Vector2(x,2290),4.4,gen.WALK,3,false,.52,8.)
		for axis in [1915.6,1924.4]:
			gen.line(Vector2(axis+.82*sign_x,2140),Vector2(axis+.82*sign_x,2290),.149,DARK,0,false,.294,8.)
			gen.line(Vector2(axis+.82*sign_x,2140),Vector2(axis+.82*sign_x,2290),.067,CERAMIC,0,false,.313,8.)
		for j in 5:
			var s:=2166.+j*28.
			gen.rect(x,s,4.27,.169,8.48,.169,DARK)
			gen.rect(x,s,.89,.41,1.58,.41,COPPER)
			gen.rect(x,s,8.29,.34,.26,.34,BRASS)
			gen.rect(x,s,8.502,.27,.15,.27,STONE)
			gen.rect(x-sign_x*.98,s,7.38,2.18,.094,.12,BRASS)
			gen.rect(x-sign_x*2.,s,7.24,.7,.21,.38,AMBER,4,3)
			gen.rect(x+sign_x*.55,s,1.,.09,2.,.09,DARK,0,3,true)
	# Low colonnades along the last approach, not large flat background walls.
	for side in [-1.,1.]:
		var x:=1920.+float(side)*29.
		for j in 6:
			var s:=2213.+j*13.8
			var h:=6.6+float((j+2)%3)*1.6
			var tint:Color=[STONE,BRICK,CERAMIC,Color(.396,.423,.361)][(j+int(side)+1)%4]
			gen.parcels.record(gen,gen.world(x,s),12.65,22.,h,tint,fposmod(.132+float(j)*.174+side*.31,1.),3,"C",-float(side)*PI*.5,true,true)
			var xx:=x-float(side)*11.12
			gen.rect(xx-side*.9,s,4.28,2.31,.32,13.07,COPPER,0,3)
			for k in [-1.,1.]:
				gen.rect(xx-side*1.84,s+float(k)*5.94,2.14,.24,4.27,.24,CERAMIC,0,3,true)
				gen.rect(xx-side*1.83,s+float(k)*5.94,3.97,.333,.132,1.27,AMBER,4,3,true)
	_street_furniture()
	_tram()
	_lamp()
	gen=null

func _street_furniture()->void:
	# Two scales of detail: market fixtures in close shots, a tide-line cornice from the roof.
	for j in 11:
		_box(1887.27,2339.1+j*3.86,23.4,.28,33.6,2.7,WINDOW,10,true)
		_box(1952.61,2339.1+j*3.86,22.9,.26,35.,2.46,WINDOW,10,true)
	for j in 6:
		_box(1887.05,2360,8.4+j*5.94,.39,.33,45.68,BRASS,0,true)
		_box(1952.84,2360,8.4+j*5.94,.44,.28,45.28,COPPER,0,true)
	for j in 8:
		var pos:=Vector3(1859.87+float(j%2)*18.7,datum+1.6,-2353.-float(j/2)*8.62)
		gen.block(pos,Vector3(5.1,1.68,2.42),COPPER,11,3,Basis.IDENTITY,true)
		gen.block(pos+Vector3.UP*.94,Vector3(5.31,.14,2.53),BRASS,0,3,Basis.IDENTITY,true)
		for a in 3:
			gen.block(pos+Vector3(-1.62+1.62*a,1.31,-.34),Vector3(1.41,.63,1.01),BRICK if (a+j)%3 else LIME,11,3,Basis.IDENTITY,true)
	# Leading lines into the station, tram rails, two shelter groups and backlit mosaics.
	for side in [-1.,1.]:
		var sign_x:=float(side)
		var x:=1920.+sign_x*15.
		for j in 5:
			var s:=2177.+j*27.3
			gen.rect(x,s,1.02,1.24,.29,3.64,BRICK,11,3,true)
			gen.rect(x+sign_x*.55,s,1.49,.12,.87,3.62,COPPER,11,3,true)
			for leg in [-1.,1.]:
				gen.rect(x+sign_x*.26,s+float(leg)*1.51,.71,.16,.51,.28,DARK,0,3,true)
			gen.rect(x-sign_x*.8,s-2.7,1.11,.57,1.14,.47,DARK,0,3,true)
			gen.rect(x-sign_x*.8,s-2.7,1.73,.65,.14,.53,COPPER,0,3,true)
			if j!=2:
				var p:Vector3=gen.world(x-sign_x*2.9,s+4.91,.37)
				gen._crown(p,4.+float((j+2)%3)*.51,.043+.17*j,3)
			for k in 4:
				gen.rect(x-sign_x*2.63,s+float(k)*1.4-1.6,.97,.16,1.23,.16,DARK,0,3,true)
	# Cables terminate at the very same pairs of masts, at the same elevation.
	for j in 5:
		var s:=2166.+j*28.
		_strut(Vector3(1906.,8.309,-s),Vector3(1934.,8.309,-s),.068,DARK)
		for edge in [-1.,1.]:
			var x:float=1920.+14.*edge
			_strut(Vector3(x,7.06,-s),Vector3(x-2.95*edge,8.309,-s),.089,BRASS)
			var c:float=1920.+4.4*edge
			gen.rect(c,s,8.139,.104,.39,.104,CERAMIC,0,3,true)
			if j==4:continue
			for i in 6:
				var z0:=float(i)/6.
				var z1:=float(i+1)/6.
				var a:=Vector3(c,7.963-.265*sin(z0*PI),-s-z0*28.)
				var b:=Vector3(c,7.963-.265*sin(z1*PI),-s-z1*28.)
				_strut(a,b,.055,DARK)
	# Stop at the corner, painted route diagram; no lettering at a distance.
	gen.rect(1934.53,2231.,2.64,.18,4.17,8.,COPPER,0,3,true)
	gen.rect(1933.17,2231.,4.71,3.17,.23,8.13,COPPER,0,3,true)
	gen.rect(1934.38,2231.,2.68,.17,3.49,4.32,WINDOW,9,3,true)
	for j in 4:
		gen.rect(1934.29,2229.7+j*.81,2.68,.05,.97+.4*j,.12,DARK,0,3,true)
	for i in 10:
		gen.rect(1919.3-7.9+1.76*i,2219.,.368,.89,.013,3.25,LIME,0,3,true)

func _strut(a:Vector3,b:Vector3,r:float,col:Color)->void:
	var v:=a.direction_to(b)
	var n:=v.cross(Vector3.UP if absf(v.y)<.96 else Vector3.BACK).normalized()
	gen.block(a.lerp(b,.5)+Vector3.UP*datum,Vector3(r,r,a.distance_to(b)),col,0,3,Basis(n,v.cross(n),v),true)

func _tram()->void:
	# Two articulated coaches, a ribbed bellows, floor, rubber and window returns.
	# Its roof frame meets the suspended cable of the right-hand track.
	var x:=1924.4
	var s:=2260.
	var red:=Color(.453,.092,.057)
	var grey:=Color(.174,.201,.207)
	var pane:=Color(.074,.131,.163)
	gen.parcels.solids.append(Rect2(x-1.6,s-11.18,3.2,22.36))
	for section in [-1.,1.]:
		var sign_s:=float(section)
		var z:=s+sign_s*5.594
		_box(x,z,.847,2.73,.442,10.19,DARK)
		_box(x,z,1.353,3.091,.806,10.23,red)
		_box(x,z,1.821,3.11,.106,10.23,STONE)
		_box(x,z,1.934,3.068,.119,10.23,BRASS)
		_box(x,z,3.431,3.115,.155,10.26,STONE)
		_box(x,z,3.644,2.9,.298,10.27,grey)
		_box(x,z,3.881,2.26,.23,5.25,CERAMIC)
		for h in 8:_box(x,z-2.31+.64*h,4.017,1.83,.091,.156,DARK,0,true)
		var end_s:=s+sign_s*11.111
		_box(x,end_s,1.28,2.214,.987,.316,red)
		_box(x,end_s+.163*sign_s,1.773,2.233,.101,.104,LIME)
		_box(x,end_s,2.556,2.228,1.441,.143,pane,10)
		_box(x,end_s,3.298,2.171,.256,.172,DARK,0,true)
		_box(x,end_s+.107*sign_s,3.33,1.473,.094,.046,AMBER,4, true)
		_box(x,end_s,3.53,2.28,.246,.41,CERAMIC)
		_box(x,end_s+.133*sign_s,.718,2.391,.177,.263,grey,0,true)
		_box(x,end_s+.087*sign_s,2.673,.093,1.531,.081,grey,0,true)
		for edge in [-1.,1.]:
			var e:=float(edge)
			var side:=x+e*1.468
			for row in 6:
				var here:=z-4.25+row*1.699
				_box(side,here,2.657,.123,1.362,1.628,pane,10)
				_box(side+e*.071,here+.814,2.634,.128,1.494,.09,CERAMIC,0,true)
				_box(side+e*.059,here,3.042,.061,.043,1.607,grey,0,true)
				if row==1 or row==4:
					_box(side+e*.099,here,1.907,.113,2.29,1.373,grey,0,true)
					for i in [-1.,1.]:
						_box(side+e*.163,here+.344*i,2.282,.078,1.411,.531,pane,10,true)
					_box(side+e*.116,here,1.092,.131,.107,1.256,BRASS,0,true)
			var midx:=x+1.317*e
			var midz:=end_s-sign_s*.236
			var angle:=-e*sign_s*.783
			_box(midx,midz,1.296,.71,.955,.212,red,0,true,angle)
			_box(midx,midz,2.599,.679,1.554,.162,pane,10,true,angle)
			_box(midx,midz,3.448,.737,.271,.194,CERAMIC,0,true,angle)
			_box(x+e*.75,end_s+.189*sign_s,1.291,.399,.241,.15,AMBER,4)
			for axle in [-3.61,-2.36,2.36,3.61]:
				var pos:=Vector3(x+e*.84,datum+.701,-z-axle)
				gen.parcels.shape(gen,1,pos,Vector3(.791,.413,.791),DARK,0,3,Basis(Vector3.BACK,PI*.5))
				gen.parcels.shape(gen,1,pos+Vector3.RIGHT*e*.231,Vector3(.399,.091,.399),grey,0,3,Basis(Vector3.BACK,PI*.5))
			_strut(Vector3(side,2.64,-end_s),Vector3(side+.412*e,2.956,-end_s+.476*sign_s),.049,DARK)
			_box(side+e*.423,end_s-sign_s*.484,2.87,.212,.352,.093,DARK,0,true)
	for j in 7:_box(x,s-.46+j*.153,2.16,2.835+float(j%2)*.14,2.581,.163 if j%2==1 else .126,grey if j%2 else DARK,0,true)
	var y:=7.963-.265*sin((2260.-2250.)/28.*PI)
	for e in [-1.,1.]:
		var px:float=x+e*.58
		_strut(Vector3(px,3.85,-2259.),Vector3(px,5.791,-2256.7),.113,grey)
		_strut(Vector3(px,5.791,-2256.7),Vector3(px,y,-2260.),.098,DARK)
	_box(x,2260.,y,1.72,.085,.173,BRASS,0,true)

func _lamp()->void:
	var x:=1904.
	var s:=2308.
	gen.rect(x,s,4.01,.135,8.12,.135,DARK)
	gen.rect(x,s,.67,.33,1.51,.33,COPPER)
	gen.rect(x,s,1.54,.22,.07,.22,BRASS)
	gen.rect(x,s,8.49,.43,.48,.43,AMBER,6)
	gen.rect(x,s,8.18,.54,.13,.54,COPPER)
	gen.rect(x,s,8.77,.65,.16,.65,COPPER)
	gen.rect(x,s,8.91,.37,.11,.37,BRASS)
	gen.rect(x,s,9.034,.093,.15,.093,DARK)
	gen.rect(x,s,8.136,.32,.053,.32,BRASS)
	gen.rect(x,s,8.038,.284,.134,.284,COPPER)
	gen.rect(x,s,7.88,.175,.038,.175,BRASS)
	for j in 5:
		gen.rect(x,s,8.812+j*.029,.60-j*.093,.033,.60-j*.093,COPPER)
	for j in [-1.,1.]:
		gen.rect(x+float(j)*.226,s,8.54,.013,.028,.442,BRASS)
		gen.rect(x,s+float(j)*.226,8.54,.443,.028,.013,BRASS)
		gen.rect(x,s+float(j)*.228,8.47,.014,.468,.017,DARK)
		gen.rect(x+float(j)*.23,s,8.47,.017,.468,.017,DARK)
	for a in [-1.,1.]:
		for b in [-1.,1.]:
			gen.rect(x+.23*a,s+.23*b,8.49,.037,.58,.037,DARK)
	# Ground light is a radial pool on the actual receiving material, not a yellow plate.
	gen.rect(x-1.45,s+.62,.892,1.82,.146,.724,BRICK,11,3)
	for e in [-1.,1.]:
		gen.rect(x-1.45+e*.688,s+.62,.59,.131,.614,.67,DARK,0,3)
		gen.rect(x-1.45+e*.688,s+.91,1.082,.096,.88,.093,DARK,0,3,true)
	for j in 3:gen.rect(x-1.45,s+.91,1.112+j*.149,1.83,.106,.091,BRICK,11,3,true)
	gen.parcels.add_obstacle(gen.world(x-1.45,s+.62),1.82,.724)

extends "res://scripts/city_v3/salt_actor.gd"
## Four elevations, a through-court, rooms, shutters and daily objects.
## Everything is built on a bounded worker. No global RNG and no physics state.
const Motor:=preload("res://scripts/city_v3/salt_motor.gd")
const TINT:=[Color(.431,.151,.093),Color(.111,.198,.186),Color(.626,.424,.129),
	Color(.097,.154,.205),Color(.36,.304,.265),Color(.25,.312,.127),Color(.642,.575,.453)]
const SHOP:={"A":[0,1,2,3,4],"B":[5,6,7,25],"C":[8,9,10,12,17,26,27,28,29,30],"D":[15,20,19,12],
	"E":[7,10,11,13,14],"F":[5,13,14,24,25]}
var home:=Basis.IDENTITY
var w:=0.
var d:=0.
var lot:Dictionary
var family:=""
var industrial:=false
var arcade:=false
var face:=0
var entrance:=1.73
var ground:=3.73
var wall:=Color.WHITE
var detail:=Color.WHITE
var paint:=Color.WHITE
var seed_value:=0.
var listing:=0
var vehicle_clear:=Rect2()

func _p(n:float)->float:
	return fposmod(seed_value+.3171*n+.183*float(face),1.)

func _wing(x:float)->int:
	if face==1:return 2
	if face==3:return 1
	return 1 if (x<0.)==(face==0) else 2

func _label(x:float,y:float,z:float,width:float,h:float,word:int,c:Color,mode:int=2)->void:
	var freq:=(float(word)+.35)/32.
	item(x,y,z,width,h,.118,c,17,BOX,Basis.IDENTITY,mode,sector,freq)

func _bulb(x:float,y:float,z:float,c:Color,energy:float,radius:float)->void:
	emitters.append([origin+basis*Vector3(x,y,z),tag,c,energy,radius])

func _glass_room(x:float,z:float,span:float,top:float,style:int,coin:float)->void:
	# A complete rear wall and side returns at different depths from the glass.
	var deep:=minf(3.43,minf(d,w)*.214)
	var center:=z-deep*.5-.34
	var back:=z-deep-.32
	var size:=minf(span-.19,4.91)
	var warm:=Color(.771,.555,.284).lerp(IVORY,coin)
	var rack:Color=TINT[(listing+style)%7]
	item(x,top*.49,back,span,top,.16,wall.lerp(IVORY,.67),PLASTER)
	item(x,.06,center,span,.082,deep+.4,LINEN if not industrial else DUST,WALK)
	item(x-span*.5+.09,top*.5,center,.132,top,deep+.4,wall.lerp(IVORY,.36),PLASTER)
	item(x,top-.24,center,size*.51,.081,.17,warm,18)
	item(x,top*.51,back+.107,size*.73,top*.54,.043,rack,WINDOW_LIT)
	if style==0:
		# Apartments: low cabinet, lamp, drape and two framed prints.
		item(x,.47,back+.49,size*.79,.79,.53,WOOD,TIMBER)
		item(x-.16*size,1.08,back+.55,.045,.49,.045,DARK,ALLOY,ROUND)
		item(x-.16*size,1.37,back+.55,.38,.27,.39,LIGHT,WINDOW_LIT,ROUND)
		for j in 2:
			item(x+(.03+.18*j)*size,1.72,back+.15,.48,.69,.057,IVORY if j==0 else WOOD,PAPER)
		item(x+span*.273,1.63,z-.624,span*.21,2.38,.074,LINEN.lerp(rack,.37),CLOTH)
	elif style==1:
		# Bread and confectionery: staggered shelves and bowls.
		item(x,.575,center+.39,size*.89,1.03,.82,WOOD,TIMBER)
		item(x,1.104,center+.39,size*.95,.091,.87,IVORY,STONE)
		for j in 6:
			var px:=x+size*(float(j%3)-1.)*.277
			var tint:=IVORY.lerp(Color(.68,.248,.055),_p(j))
			item(px,1.24,center+.21+.35*float(j/3),size*.213,.223,.275,tint,PAPER,FOLIAGE)
		for k in 3:item(x,.67+.53*k,back+.35,size*.9,.078,.54,BRASS,BRONZE)
	elif style==2:
		# On the loading side: stacked parcels, banding, a roll of canvas.
		for i in 6:
			var px:=x+size*(float(i%3)-1.)*.25
			var y:=.46+.72*float(i/3)
			item(px,y,center+.044*i,size*.23,.691,.76,LINEN.lerp(WOOD,_p(i)),PAPER)
			item(px,y,center+.044*i,.052,.695,.771,IVORY,CLOTH)
		item(x,1.73,center,.49,size*.58,.49,rack,CLOTH,ROUND,Basis(Vector3.BACK,PI*.5))
	elif style==3:
		# Cafe counter with pedestal tables, backrests and hanging shades.
		item(x,.893,center,size*.46,.103,.921,WOOD,TIMBER,ROUND)
		item(x,.46,center,.108,.82,.108,BRASS,ALLOY,ROUND)
		for i in [-1.,1.]:
			item(x+size*.285*i,.39,center,.48,.697,.47,rack,CLOTH)
			item(x+size*.34*i,.78,center,.07,.63,.47,rack,CLOTH)
		item(x,top-.717,center,.037,1.39,.037,DARK,ALLOY,ROUND)
		item(x,top-1.42,center,.562,.33,.562,LIGHT,18,FOLIAGE)
	else:
		# Books / bolts of dyed cloth. Each piece has a real spine and gap.
		for k in 3:
			var y:=.46+.55*k
			item(x,y,center,size*.92,.082,.53,WOOD,TIMBER)
			for j in 6:
				var sy:=.29+.175*_p(j*3.1+k*.731)
				var px:=x+(float(j)-2.5)*size*.134
				item(px,y+sy*.5+.052,center,size*.111,sy,.43,TINT[(k*2+j+listing)%7],PAPER if family!="E" else CLOTH)
	for post in [-1.,1.]:
		item(x+post*size*.455,1.31,back+.36,.079,2.56,.125,detail,ALLOY)

func _door(x:float,z:float,span:float,coin:float)->void:
	var width:=minf(1.61,span-.59)
	var y:=2.47
	var recess:=.65+.37*coin
	var margin:=(span-width)*.5
	for i in [-1.,1.]:
		item(x+i*(width+margin)*.5,y*.5,z-.27,margin,y,.54,wall,20)
		item(x+i*width*.5,y*.51,z-.5*recess,.155,y*1.03,recess+.14,detail,STONE)
	item(x,y+(ground-y)*.5,z-.31,span,ground-y,.62,wall,20)
	item(x,.119,z-.21,width,.186,recess+.65,LINEN,WALK)
	item(x,1.278,z-recess,width,2.421,.133,paint,TIMBER)
	item(x,1.76,z-recess+.084,width*.73,.89,.053,Color(.674,.48,.24),WINDOW_LIT)
	pane(x,1.76,z-recess+.124,width*.72,.87,coin)
	for j in [-1.,1.]:
		item(x+j*width*.26,.767,z-recess+.086,width*.41,.851,.056,paint.lightened(.057),TIMBER)
	item(x+width*.335,1.096,z-recess+.157,.057,.31,.06,BRASS,BRONZE,ROUND)
	item(x,2.71,z+.045,width+.18,.092,.26,BRASS,ALLOY)
	item(x,2.658,z+.097,width*.41,.073,.126,LIGHT,18)

func _bay(x:float,z:float,span:float,y:float,storey:float,k:int,level:int,shop:bool)->void:
	sector=_wing(x)
	role=2
	var coin:=_p(k*2.7+level*3.11)
	var frame:=.20+.14*coin
	var ground_floor:=level==0
	var sill:=(1.34 if industrial else (.321 if shop else .891)) if ground_floor else (.949 if industrial else .627)
	var lintel:=.684 if ground_floor else .507
	var glass_w:=span-2.*frame
	var glass_h:=storey-lintel-sill
	var mid:=y+sill+.5*glass_h
	if ground_floor and k==0 and not industrial:
		_door(x,z,span,coin)
		return
	if ground_floor and industrial and ((k+face)%3==0 or (face==0 and k%2==1)):
		item(x,storey*.45,z-.41,span-.18,storey*.92,.184,paint,21)
		item(x,storey*.91,z-.29,span,.18*storey,.54,wall,20)
		for sign_x in [-1.,1.]:
			item(x+sign_x*(span*.5-.125),storey*.5,z-.23,.25,storey,.52,detail,STONE)
		item(x,storey*.634,z-.262,span*.85,.35,.129,STEEL,WINDOW_LIT)
		item(x,.411,z-.188,span*.96,.159,.229,BRASS,TRAFFIC)
		return
	var kind:=21 if industrial and level==1 else (20 if (ground_floor and family not in ["C","D"]) or family=="E" else (STONE if family=="D" else PLASTER))
	item(x,y+sill*.5,z-.245,span,sill,.49,wall.lerp(detail,.103),kind)
	item(x,y+storey-lintel*.5,z-.23,span,lintel,.46,wall,kind)
	for edge in [-1.,1.]:
		var px:float=x+edge*(span-frame)*.5
		item(px,mid,z-.247,frame,glass_h,.497,wall,kind)
		item(x+edge*glass_w*.498,mid,z-.146,.085,glass_h+.05,.173,detail,ALLOY)
	item(x,y+sill-.014,z-.13,glass_w+.206,.118,.625,LINEN,STONE)
	item(x,y+storey-lintel+.022,z-.154,glass_w+.11,.099,.457,detail,ALLOY)
	item(x,mid,z-.152,.073,glass_h,.147,detail,ALLOY)
	item(x,mid+glass_h*.234,z-.166,glass_w,.067,.137,detail,ALLOY)
	pane(x,mid,z-.231,glass_w,glass_h,coin)
	# Four separate chips are born only on a pane that actually breaks. Cue
	# 14 is invisible during intact and restored poses, including the shadow pass.
	if Beat.band(tag)>0 and coin+.24*Beat.band(tag)>.63:
		for i in 3:
			var gx:=x+(i-1)*glass_w*.209
			item(gx,mid+.194*i,z-.209,.181+.031*i,.044,.211,STEEL,ALLOY,SPLINTER,
				Basis(Vector3.UP,coin*4.77+i),14,sector,coin)
	if ground_floor:
		var style:int=2 if industrial else (0 if family=="A" and not shop else ([1,3,4][(k+listing+face)%3] if listing%3 else 3))
		_glass_room(x,z,span,storey,int(style),coin)
	else:
		var inner:=minf(2.56,w*.14)
		item(x,mid,z-inner,span,glass_h+.67,.138,Color(.397,.246,.13) if coin>.33 else Color(.098,.135,.156),WINDOW_LIT)
		if coin>.63:
			item(x+glass_w*.156,y+sill+.217,z-inner*.57,glass_w*.417,.382,.469,WOOD,TIMBER)
			item(x+glass_w*.156,y+sill+.536,z-inner*.57,.21,.267,.21,LIGHT,WINDOW_LIT,ROUND)
		item(x,y+sill-.23,z-inner*.53,span,.089,inner,detail,STONE)
		item(x-span*.5+.089,mid,z-inner*.5,.14,glass_h+.36,inner,wall,PLASTER)
		if coin>.25:item(x-glass_w*.281,mid,z-.59,glass_w*.37,glass_h+.039,.06,LINEN.lerp(paint,coin*.51),CLOTH)
		if family=="A" and coin>.53:
			item(x,y+.094,z+.384,span-.12,.203,1.05,wall,STONE)
			item(x,y+.903,z+.842,span-.22,.085,.087,detail,BRONZE)
			for j in 6:item(x+float(j-2.5)*(span-.27)*.19,y+.511,z+.84,.047,.741,.044,detail,ALLOY)
			item(x+span*.212,y+.387,z+.59,.69,.27,.27,WOOD,TIMBER)
			item(x+span*.213,y+.591,z+.59,.81,.374,.43,PINE,GREEN,FOLIAGE)

func _scored_room(x:float,y:float,z:float,span:float,high:float,wing:int,coin:float)->void:
	# Two toothed lintel solids meet above an actual recessed opening.
	# Returns and cupboard backs remain visible after the pane has gone.
	var low:=y-high*.5
	var sill:=high*(.21+.077*coin)
	var beam:=high*(.172+.058*(1.-coin))
	var open:=high-sill-beam
	var wide:=span*(.476+.164*coin)
	var post:=(span-wide)*.5
	var mid:=low+sill+open*.5
	var tone:=wall.lerp(LINEN,.068+.119*coin)
	item(x,low+sill*.5,z,span,sill,.503,tone,20,BOX,Basis.IDENTITY,9,wing,coin)
	for k in 2:
		var s:=1. if k==1 else -1.
		item(x+s*(span-post)*.5,mid,z,post,open,.503,tone,20,BOX,Basis.IDENTITY,9,wing,fposmod(.167*k+coin*.721,1.))
		item(x,y+(high-beam)*.5,z,span,beam,.503,wall,20,25+k,Basis.IDENTITY,22+k,wing,fposmod(.46*k+coin*.613,1.))
	item(x,low+sill-.012,z+.144,wide+.062,.134,.391,LINEN,STONE,BOX,Basis.IDENTITY,1,wing,coin)
	pane(x,mid,z-.115,wide+.025,open,.582+coin*.401,wing)
	var deep:=1.927+.694*coin
	var fill:=Color(.236,.161,.099) if coin>.42 else Color(.099,.134,.171)
	item(x,y,z-deep,span,high,.162,fill,WINDOW_LIT,BOX,Basis.IDENTITY,2,wing,coin)
	item(x-span*.5+.068,y,z-deep*.5,.136,high,deep,tone,PLASTER,BOX,Basis.IDENTITY,2,wing,coin)
	item(x,low+.068,z-deep*.5,span,.136,deep,detail,STONE,BOX,Basis.IDENTITY,1,wing,coin)
	if coin>.47:item(x+.067*span,low+.63,z-deep*.678,span*.331,1.26,.371,TINT[listing%7],TIMBER,BOX,Basis.IDENTITY,2,wing,coin)

func _elevation(edge:int)->void:
	face=edge
	basis=home*Basis(Vector3.UP,float(edge)*PI*.5)
	var across:=edge%2==0
	var width:=w if across else d
	var depth:=(d if across else w)*.5
	var gap:=entrance if across else .0
	var store:=family=="C" or family=="D" or (family=="A" and seed_value>.59 and edge==0)
	var stairs:=clampi(roundi((height-ground)/(4.46 if industrial else 3.28)),1,20)
	var top:=(height-ground)/float(stairs)
	for j in 2:
		var sign_x:=(-1. if j==0 else 1.)
		var area:=width*.5-gap
		var units:=clampi(roundi(area/(5.2 if industrial else (4.11 if store else 3.39))),1,5)
		var bite:=area/units
		var wing:=_wing(sign_x)
		sector=wing
		role=2
		for i in units:
			var x:=sign_x*(gap+bite*(i+.5))
			var k:=i if ((j+edge)%2==0 and across and not arcade) else i+1
			_bay(x,depth,bite,.0,ground,k,0,store)
		var n:=clampi(roundi(width/(7.25 if not industrial else 9.91)),1,5)
		var unit:=width*.5/n
		for i in n:
			var x:=sign_x*unit*(i+.5)
			_bay(x,depth,unit,ground,top,i+j,1,false)
		sector=wing
		var center:=width*.25*sign_x
		if stairs>1:
			# High storeys are coursed per wing, with real spandrels, corner
			# piers and fins; the lower street windows are complete rooms.
			var groups:=clampi(stairs-1,1,16)
			var sh:=top*(stairs-1)/groups
			for i in groups:
				var sy:=ground+top+sh*(i+.5)
				var amount:=clampi(ceili(width/7.9),2,8)
				for m in amount:
					var bite2:=width*.5/amount
					var cntx:=sign_x*(m+.5)*bite2
					var offset:=.026*float((i+m)%3)
					var choice:=_p(i*4.+m)
					if (Beat.band(tag)==3 or (Beat.band(tag)==2 and wing==1)) and i<4 and sh>2.11 and bite2>1.92:
						_scored_room(cntx,sy,depth-.335-offset,bite2,sh,wing,choice)
						continue
					item(cntx,sy,depth-.521-offset,bite2,sh,.49,wall,1,BOX,Basis.IDENTITY,9,wing,.52+choice*.43 if across else choice*.399)
					item(cntx,sy-sh*.5,depth-.124,bite2,.241,.518,detail,STONE,BOX,Basis.IDENTITY,1,wing)
					item(cntx+sign_x*bite2*.438,sy,depth-.141,.292,sh,.47,wall.lightened(.15),PLASTER)
				if family=="D" and j==0:
					item(center,sy,depth-.075,.72,sh,.371,paint,ALLOY)
		if Beat.band(tag)==3 or (Beat.band(tag)==2 and wing==1):
			var pieces:=clampi(ceili(width*.161),2,7)
			var cornice:=width*.5/pieces
			for i in pieces:
				var fx:=sign_x*(i+.5)*cornice
				item(fx,ground+.061,depth-.11,cornice+.002,.204,.784,detail,STONE,BOX,Basis.IDENTITY,1,wing,_p(i*4.17))
		else:item(center,ground+.061,depth-.11,width*.5,.204,.784,detail,STONE,BOX,Basis.IDENTITY,1,wing)
		var at:=sign_x*(width*.5-.25)
		var pipes:=clampi(ceili(height/4.7),1,15 if terrace else 8)
		for p in pipes:
			var ph:=height/pipes
			item(at,ph*(p+.5),depth+.093,.141,ph,.14,detail,ALLOY,ROUND)
			item(at,ph*(p+.22),depth+.089,.19,.102,.2,BRASS,BRONZE,ROUND)
		item(at,.189,depth+.277,.17,.46,.17,detail,ALLOY,ROUND,Basis(Vector3.RIGHT,1.22))
		if industrial:
			var at_pillar:=sign_x*(width*.5-.79)
			for k in 3:
				var sy:=(k+.5)*height/3.
				item(at_pillar,sy,depth+.059,.53,height/3.,.695,detail,CEMENT)
				item(at_pillar,sy,depth+.434,.58,height/3.,.087,STEEL,ALLOY)
			if edge==0:
				var cap_x:=(gap+area*.5)*sign_x
				var cap_w:=minf(area-.12,13.4)
				item(cap_x,ground+.34,depth+1.788,cap_w,.122,3.8,paint,21,BOX,Basis(Vector3.RIGHT,.061))
				for k in 4:
					var ax:=cap_x+(k-1.5)*cap_w*.311
					var stop:=Vector3(ax,ground+.298,depth+3.46)
					link(Vector3(ax,ground+1.733,depth+.118),stop,.089,STEEL)
					link(Vector3(ax,ground+.25,depth+.02),stop,.151,detail)
				for k in 2:
					var post:=cap_x+(k-.5)*cap_w*.796
					for j2 in 4:item(post,.19+j2*.284,depth+1.05,.246,.283,.246,BRASS if j2%2 else DARK,TRAFFIC,ROUND)
			elif width>19.:
				var px:=sign_x*width*.368
				item(px,ground+1.1,depth+.216,1.43,.97,.99,STEEL,21)
				for j2 in 8:item(px-.55+.161*j2,ground+1.1,depth+.72,.067,.83,.116,DARK,ALLOY)
		if edge==0 and (store or industrial or arcade):
			var x:=(gap+area*.5)*sign_x
			var width_a:=minf(area-.31,6.43)
			var ids:Array=SHOP[family]
			var word:int=ids[(listing+j)%ids.size()]
			var canvas:Color=TINT[(listing+j*2)%7]
			_label(x,ground-.347,depth+.136,width_a,.641,word,paint if j==0 else detail,7)
			item(x,ground-.78,depth+.527,width_a,.087,1.23,canvas,CLOTH,BOX,Basis(Vector3.RIGHT,.177),2)
			for k in 7:
				var lx:=x+width_a*(float(k)-3.)/7.
				item(lx,ground-.956,depth+1.11,width_a/7.,.21,.074,canvas if k%2==0 else IVORY,CLOTH,BOX,Basis.IDENTITY,3)
			_bulb(x,ground-1.,depth+.72,LIGHT,3.8,5.83)
	if edge==0 and not lot.station:
		sector=2
		var x:=width*.5-1.11
		link(Vector3(x,3.46,depth),Vector3(x,3.46,depth+1.38),.079,DARK)
		link(Vector3(x,3.71,depth),Vector3(x,3.46,depth+.88),.058,DARK)
		for sign_x in [-1.,1.]:
			item(x+float(sign_x)*.036,2.95,depth+.87,1.04,.724,.073,paint,17,BOX,Basis(Vector3.UP,sign_x*PI*.5),7,sector,(listing+.39)/32.)

func _bay_dressing(cx:float,z:float,sign_x:float,k:int)->void:
	var x:=cx-sign_x*.301
	var y:=1.52
	if family=="A":
		# Tiles, electric meter boxes, small rails and a wall-mounted notice.
		if k%3==1:
			item(x,y,z,.097,.949,.632,paint,ALLOY)
			item(x-sign_x*.061,y+.184,z,.034,.291,.416,IVORY,PAPER)
			for i in 3:item(x-sign_x*.041,2.77,z+i*.106,.031,1.614,.034,detail,ALLOY)
		if k%3==2:
			item(x,y,z,.086,1.21,.83,detail,TIMBER)
			for i in 4:item(x-sign_x*.057,y-.273+.521*float(i/2),z-.19+.38*float(i%2),.013,.456,.34,IVORY.lerp(LINEN,.25*i),PAPER)
	elif family=="C" or family=="D":
		if k%3!=0:
			var tone:Color=TINT[(listing+k)%7]
			item(x,y,z,.086,1.91,2.32,detail if family=="D" else tone,ALLOY)
			item(x-sign_x*.058,y,z,.037,1.651,2.067,LINEN if family=="D" else IVORY,WINDOW_LIT)
			for i in 4:
				item(x-sign_x*.09,y-.469+.28*i,z+.129*sin(i),.053,.081,1.08+sin(i+listing)*.619,tone,TIMBER)
			item(x-sign_x*.113,y+.89,z,.281,.11,1.971,BRASS,BRONZE)
	elif industrial:
		if k%3!=0:
			item(x,y,z,.149,2.17,1.71,STEEL,21)
			item(x-sign_x*.128,y-.38,z,.154,.57,1.42,detail,TRAFFIC)
			for i in 4:
				item(x-sign_x*.221,.49+.479*i,z,.062,.083,1.411,BRASS if i%2 else detail,ALLOY)
		for j in 3:
			item(x-.087*sign_x,ground-.527-j*.187,z,.122,.125,minf(5.35,d*.5),BRASS if j==1 else paint,TRAFFIC,ROUND,Basis(Vector3.RIGHT,PI*.5))
	elif family=="F":
		for j in 5:item(x,y-.8+j*.328,z,.154,.163,2.37,WOOD,TIMBER)

func _passage()->void:
	basis=home
	role=0
	sector=0
	# Independent footpath. The narrow public arch runs through the building;
	# shop rooms are recessed and visible but not playable.
	item(0.,.044,0.,entrance*2.08,.067,d+1.82,DUST,WALK)
	var n:=clampi(ceili(d/5.),2,15 if terrace else 11)
	var run:=d/n
	for sign_x in [-1.,1.]:
		sector=1 if sign_x<0. else 2
		var cx:float=sign_x*(entrance+.137)
		var span:=w*.5-entrance
		obstacle(sign_x*(entrance+span*.5),0.,span,d)
		for k in n:
			var z:=(k+.5)*run-d*.5
			role=0
			var side_kind:=20 if family in ["A","C"] else (21 if industrial else (3 if family=="F" else 2))
			# Keep a solid arcade below eye level. Its upper trim breaks in
			# uneven bays; no continuous square wall is left above all the ruins.
			var tooth:=_p(1.539*k+sign_x*4.631+seed_value*3.114)
			var heel:=minf(ground-.14,2.263+.761*tooth)
			var top:=ground-heel
			item(cx,heel*.5,z,.287,heel,run+.008,wall.lerp(IVORY,.297),side_kind)
			item(cx,heel+top*.5,z,.287,top,run+.008,wall.lerp(IVORY,.297),side_kind,BOX,Basis.IDENTITY,26,sector,tooth)
			if Beat.band(tag)==3:
				# Exterior of the passage becomes the exposed room wall. A
				# torn stripe of paint, a broken corner and a few full tiles.
				var outer:float=cx+sign_x*.158
				var hue:Color=TINT[(listing+k+(1 if sign_x<0. else 4))%7].lerp(DUST,.511)
				item(outer,.949,z,.059,1.874,run*.993,hue,PLASTER)
				item(outer+sign_x*.027,1.84,z,.073,.118,run*.964,LINEN,STONE)
				for m in 3:
					var v:=_p(k*3.71+m*2.7+tooth)
					var tz:=z+run*.318*(m-1.)
					var ht:=.133+v*.621
					item(outer+sign_x*.087,heel+ht*.5-.124,tz,.386,ht,run*.316,wall.lerp(IVORY,.181),9,
						22+(k+m)%3,Basis(Vector3.RIGHT,(v-.5)*.167),12,sector,v)
					if v>.56:item(outer+sign_x*.061,1.139,tz,.068,.973,run*.218,WOOD,TIMBER)
			_bay_dressing(cx,z,sign_x,k)
			item(cx-sign_x*.081,.327,z,.283,.64,run,paint,STONE)
			item(cx-sign_x*.13,2.73,z,.274,.149,run+.04,detail,ALLOY)
			item(cx-sign_x*.16,ground*.462,z-run*.43,.323,ground*.924,.36,detail,STONE)
			if k%3==0:
				item(cx-sign_x*.186,1.264,z,.172,2.477,1.4,WOOD,TIMBER)
				item(cx-sign_x*.292,1.797,z,.052,.77,.953,LINEN,WINDOW_LIT)
				item(cx-sign_x*.349,1.14,z+.416,.094,.27,.055,BRASS,BRONZE)
				item(cx-sign_x*.251,2.66,z,.131,.126,1.72,IVORY,BRONZE)
			if k%2==1 and family=="A":
				item(cx-sign_x*.279,1.044,z-.717,.131,.091,.143,BRASS,ALLOY)
		role=0
		for k in n:
			var porch:=entrance+.193
			# Only the vault spans the passage. Side slabs break away with
			# their wing; no permanent floor left across the open street.
			var roof_score:=_p(k*4.316+seed_value*3.86)
			item(sign_x*porch*.5,ground-.107,(k+.5)*run-d*.5,porch,.21,run,LINEN,STONE,BOX,Basis.IDENTITY,27,sector,roof_score)
			var spans:=maxi(1,ceili((w*.5-porch)/5.7)) if terrace else 1
			var section:=(w*.5-porch)/spans
			for band_index in spans:
				var phase_x:=.33 if spans==1 else _p(3.73*band_index+7.13*k)
				item(sign_x*(porch+(band_index+.5)*section),ground-.107,(k+.5)*run-d*.5,section,.21,run,LINEN,STONE,BOX,Basis.IDENTITY,1,sector,phase_x)
		role=0
		for end_z in [-1.,1.]:
			var z:float=end_z*(d*.5+.042)
			item(sign_x*(entrance-.021),1.346,z,.39,2.693,.669,detail,STONE)
			if family in ["B","E","F","D"]:
				for k in 4:
					item(sign_x*entrance*(.145+.246*k),3.051,z,entrance*.25,.26,.655,BRASS if k%2==0 and industrial else detail,TRAFFIC)
				item(sign_x*entrance,1.556,z,.42,3.051,.657,STEEL if industrial else detail,ALLOY)
				# Tie the permanent cornice visibly into the two jambs when
				# the vault's ceiling moves away from its original height.
				var jamb_top:=ground-.081
				var join_h:=jamb_top-2.956
				item(sign_x*(entrance-.021),2.956+join_h*.5,z-.079*end_z,.449,join_h,.581,detail,STONE)
				item(sign_x*entrance*.5,3.126+(ground-3.274)*.5,z-.171*end_z,entrance+.041,ground-3.274,.284,detail,STONE)
			for k in (6 if family in ["A","C"] else 0):
				var a:=(k+.5)*PI/12.
				var xx:float=sign_x*(entrance+.02)*cos(a)
				var yy:=2.49+.923*sin(a)
				var ang:=atan2(.923*cos(a),-sign_x*entrance*sin(a))
				item(xx,yy,z,.36+sin(a)*.152,.361,.64,detail.lerp(IVORY,.37),STONE,BOX,Basis(Vector3.BACK,ang))
			item(sign_x*entrance*.5,ground-.087,z-.163*end_z,entrance,.32,.443,wall,STONE)
	for j in n:
		sector=1 if j%2==0 else 2
		var z:=(j+.5)*run-d*.5
		var mount:=_p(j*4.316+seed_value*3.86)
		item(.0,ground-.278,z,1.88,.113,.246,STEEL,ALLOY,BOX,Basis.IDENTITY,27,sector,mount)
		item(.0,ground-.35,z,1.63,.081,.178,LIGHT,18,BOX,Basis.IDENTITY,27,sector,mount)
		if j%2==0:_bulb(.0,ground-.643,z,Color(1.,.693,.391),4.37,5.5)
	# In the strong pose the same visible lintel blocks the street entrance.
	# Its rear equivalent and the arcade's inner vault always stay passable.
	item(0.,3.27,d*.5+.404,entrance*2.19,.52,.79,wall,STONE,BOX,Basis.IDENTITY,16,0,.5)
	if Beat.band(tag)==3:
		for i in 12:
			var q:=_p(1.184*i)
			var xx:=(i%4-1.5)*entrance*.45
			var yy:=.22+.393*float(i/4)
			var zz:=d*.5+.524+.154*cos(1.18*i)
			item(xx,yy,zz,entrance*.49,.413+q*.17,.76+q*.63,wall.lerp(DUST,q),9,
				SPLINTER if i%3==0 else BOX,Basis.from_euler(Vector3((q-.51)*.46,0.,sin(i*4.3)*.286)),17,0,q)
	sector=1
	var x:=-entrance-.46
	var z:=d*.5+.179
	for j in 6:
		item(x+.256*float(j%2),1.28+float(j/2)*.214,z,.238,.188,.19,detail,ALLOY)
		item(x+.256*float(j%2),1.31+float(j/2)*.214,z+.099,.142,.037,.032,LINEN,PAPER)
	_label(x+.08,2.161,z,.974,.298,2 if family=="A" else 23,detail)

func _bench(x:float,z:float,sign_z:float)->void:
	var wood:=WOOD.lerp(LINEN,.25)
	for k in 4:
		item(x,.511,z+(-.202+k*.138)*sign_z,2.06,.091,.119,wood,TIMBER)
		if k<3:item(x,.72+k*.176,z+.27*sign_z,2.06,.143,.078,wood,TIMBER)
	for e in [-1.,1.]:
		item(x+e*.77,.272,z,.116,.519,.47,DARK,ALLOY)
		item(x+e*.77,.819,z+.328*sign_z,.083,.696,.091,DARK,ALLOY)
	obstacle(x,z,2.11,.63)
func _car(x:float,z:float,n:float,asphalt:float=.074)->void:
	var angle:=0. if n<.89 else PI
	var feet:=origin+basis*Vector3(x,asphalt,z)
	var k:=Motor.chassis(self,feet,basis*Basis(Vector3.UP,angle))
	var bounds_car:=Vector2(float(Motor.WIDTH[k])+.61,float(Motor.HALF[k])+.59)
	vehicle_clear=Rect2(Vector2(x,z)-bounds_car,bounds_car*2.)
	obstacle(x,z,float(Motor.WIDTH[k])*2.+.13,float(Motor.HALF[k])*2.+.142)


func _lamp(x:float,z:float)->void:
	var key:=.73+.225*phase
	item(x,.266,z,.408,.532,.408,DARK,ALLOY,ROUND)
	# Shared hinge and key keep all visible pieces fixed to their post in the fall.
	item(x,2.49,z,.13,4.92,.13,STEEL,ALLOY,ROUND,Basis.IDENTITY,8,sector,key)
	item(x,4.861,z,.571,.116,.571,DARK,ALLOY,ROUND,Basis.IDENTITY,8,sector,key)
	item(x,4.692,z,.426,.267,.426,LIGHT,18,ROUND,Basis.IDENTITY,8,sector,key)
	item(x,4.527,z,.48,.132,.48,detail,ALLOY,ROUND,Basis.IDENTITY,8,sector,key)
	_bulb(x,4.31,z,Color(1.,.718,.403),11.2,10.69)
	obstacle(x,z,.347,.347)

func _bike(x:float,z:float)->void:
	# Two rims, two forks, a kickstand on the finished yard tile and one rack.
	var ground_y:=.038
	var r:=.343
	var hub:=ground_y+r+.024
	for edge:float in [-1.,1.]:
		var px:float=x+edge*.593
		for i in 18:
			var u:=float(i)*TAU/18.
			var v:=float(i+1)*TAU/18.
			var a:=Vector3(px+r*cos(u),hub+r*sin(u),z)
			var b:=Vector3(px+r*cos(v),hub+r*sin(v),z)
			link(a,b,.055,DARK,RUBBER)
			if i%2==0:link(a,Vector3(px,hub,z),.015,STEEL,ALLOY)
		item(px,hub,z,.084,.162,.084,BRASS,BRONZE,ROUND,Basis(Vector3.RIGHT,PI*.5))
		for out:float in [-1.,1.]:
			var fork:=Vector3(px,hub,z+.058*out)
			if edge>0.:
				link(fork,Vector3(x+.411,.917,z+.046*out),.038,paint,ALLOY,true)
			else:
				link(fork,Vector3(x-.095,.934,z+.026*out),.039,paint,ALLOY,true)
				link(fork,Vector3(x-.022,.439,z+.032*out),.043,STEEL,ALLOY,true)
	link(Vector3(x-.03,.442,z),Vector3(x-.13,1.015,z),.066,STEEL,ALLOY,true)
	link(Vector3(x-.094,.896,z),Vector3(x+.418,.914,z),.067,paint,ALLOY,true)
	link(Vector3(x-.03,.448,z),Vector3(x+.434,.792,z),.071,paint,ALLOY,true)
	link(Vector3(x+.458,.792,z),Vector3(x+.392,1.153,z),.058,STEEL,ALLOY,true)
	link(Vector3(x+.392,1.15,z-.241),Vector3(x+.392,1.15,z+.241),.053,DARK,ALLOY,true)
	link(Vector3(x-.021,.441,z),Vector3(x-.223,ground_y,z+.228),.032,DARK,ALLOY,true)
	item(x-.13,1.038,z,.282,.088,.164,DARK,RUBBER)
	for e:float in [-1.,1.]:
		item(x+.14*e,.443+.071*e,z+.124*e,.151,.041,.093,BRASS,BRONZE)
		item(x+e*.243,.443,z-.217,.051,.825,.051,STEEL,ALLOY,ROUND)
		item(x+e*.243,.048,z-.217,.163,.042,.163,STEEL,ALLOY,ROUND)
	link(Vector3(x-.242,.831,z-.217),Vector3(x+.242,.831,z-.217),.066,STEEL,ALLOY,true)
	obstacle(x,z,1.88,.59)

func _courtyard(dist:float,rx:float,sz:float)->void:
	var px:=maxf(2.94,minf(w*.312,7.2))
	var z:=sz-.22
	if dist<5.4:return
	if family=="A":
		if listing%2==0:
			for i in [-1.,1.]:
				var sx:=px+1.611*float(i)
				item(sx,1.022,z,.081,2.24,.088,STEEL,ALLOY,ROUND)
			item(px,2.041,z,3.37,.024,.021,DARK,ALLOY)
			for j in 4:
				var tint:Color=TINT[(listing+j*3)%7]
				var x:=px+(.635*(float(j)-1.51))
				item(x,1.611,z,.543,.821,.037,tint,CLOTH,BOX,Basis(Vector3.RIGHT,.106*sin(j)),21)
				for k in [-1.,1.]:item(x+.19*k,2.051,z,.041,.09,.037,WOOD,TIMBER)
			obstacle(px,z,3.37,.29)
		else:_bike(px,z)
	elif family in ["B","E","F"]:
		for layer in 3:
			var y:=.114+.541*layer
			item(px,y,z,2.12,.154,1.17,WOOD,TIMBER)
			for k in 3:
				item(px+(k-1)*.612,y+.263,z,.58,.366,.981,TINT[(listing+layer)%7],21 if family=="B" else TIMBER)
		obstacle(px,z,2.15,1.22)
	elif family in ["C","D"]:
		for i in 2:
			var x:=px+float(i)*1.917
			item(x,.476,z,.147,.872,.147,DARK,ALLOY,ROUND)
			item(x,.907,z,1.14,.097,1.14,IVORY if i==0 else WOOD,TIMBER,ROUND)
			for edge in [-1.,1.]:
				item(x,.39,z+.711*edge,.531,.632,.46,paint,ALLOY)
				item(x,.791,z+.901*edge,.537,.694,.092,detail,TIMBER)
			obstacle(x,z,1.19,1.91)
	if w>14.1 and dist>7.93 and not industrial:
		var gx:=-w*.448
		var sz0:=sz-.49
		for i in 2:
			var zz:=sz0+float(i)*.83
			item(gx,.622,zz,.785,1.093,.736,paint if i else detail,TRAFFIC)
			item(gx,1.183,zz,.827,.103,.771,BRASS if i else STEEL,ALLOY)
			item(gx+.406,.73,zz,.044,.23,.162,IVORY,PAPER)
		obstacle(gx,sz0+.47,.77,1.67)

func _yard()->void:
	basis=home
	role=0
	sector=0
	if lot.arcade:return
	var lot_rect:Rect2=lot.rect
	var back:float=lot_rect.end.y+origin.z if lot.angle==0. else -origin.z-lot_rect.position.y
	var front:float=-origin.z-lot_rect.position.y if lot.angle==0. else lot_rect.end.y+origin.z
	var dist:=back-d*.5
	var walk:=front-d*.5
	var rx:=minf(w*.319,6.1)
	if dist>1.3:
		var sz:=-d*.5-dist*.5
		item(.0,-.015,sz,w+.86,.106,dist+.623,DUST,WALK)
		for edge in [-1.,1.]:
			var x:float=edge*rx
			var z:=-d*.5-1.42
			if industrial or (family=="F" and edge<.0):
				for j in 3:
					item(x+float(j-1)*.579,.638,z,.564,1.22,.869,WOOD.lerp(IVORY,.33*j),TIMBER)
					item(x+float(j-1)*.579,1.26,z,.576,.088,.883,STEEL,ALLOY)
			else:
				if edge<.0:_bench(x,z,1.)
				else:
					item(x,.277,z,2.38,.514,.91,wall,20)
					for j in 4:
						item(x+(float(j)-1.5)*.546,.714,z,.791,.753,.682,PINE.lerp(detail,.12*j),GREEN,FOLIAGE)
					obstacle(x,z,2.39,.921)
		if dist>4.5:
			var px:=-rx
			var pz:=sz-.67
			if dist>7.93 and rx>2.91:
				item(px,.054,pz,2.67,.04,4.81,Color(.093,.117,.127),STONE)
				for s in [-1.,1.]:item(px+s*1.27,.082,pz,.074,.025,4.78,LINEN,TRAFFIC)
				_car(px,pz,phase)
			else:
				var count_poles:=4
				for j in count_poles:
					var ax:=rx+float(j-2)*.494
					for i in [-1.,1.]:item(ax,.437,pz+.468*i,.054,.78,.054,STEEL,ALLOY,ROUND)
					item(ax,.827,pz,.067,.067,1.014,STEEL,ALLOY)
		_courtyard(dist,rx,sz)
		if dist>3.64:_lamp(2.39,-back+1.173)
	if walk>1.09:
		var lane:=d*.5+walk
		var extent:=w*.5
		_lamp(-extent+.89,lane-.69)
		if walk>3.23:
			var x:=extent-.73
			var z:=lane-.771
			item(x,.592,z,.684,1.12,.684,paint,ALLOY,ROUND)
			item(x,1.143,z,.729,.112,.729,DARK,ALLOY,ROUND)
			item(x,1.194,z,.481,.062,.481,STEEL,ALLOY,ROUND)
			obstacle(x,z,.77,.77)
			if not industrial and family!="A" and w>14.:_bench(-extent+2.449,z,-1.)
		if walk>6.91 and w>15.:
			var x:=w*.288
			var bay:=d*.5+walk*.5
			if family!="A":
				item(x,-.013,bay,5.683,.066,walk+.24,Color(.095,.111,.135),WALK)
				for j in [-1.,0.,1.]:item(x+j*2.52,.038,bay,.093,.027,4.82,IVORY,TRAFFIC)
				_car(x+1.23,bay,phase,.021)
				if phase>.57:_car(x-1.237,bay,.53+phase,.021)
	if industrial:
		for j in 5:
			var x:=w*.5+.811
			var z:=d*.181-j*.819
			item(x,.68,z,.723,1.311,.723,DARK if j%2==0 else paint,TRAFFIC,ROUND)
			item(x,1.171,z,.731,.17,.731,IVORY,TRAFFIC,ROUND)

func _fallout()->void:
	var grade:=Beat.band(tag)
	if grade==0:return
	for edge in 4:
		face=edge
		basis=home*Basis(Vector3.UP,float(edge)*PI*.5)
		var width:=w if edge%2==0 else d
		var depth:=(d if edge%2==0 else w)*.5
		for j in 2:
			var e:=(-1. if j==0 else 1.)
			var side:=_wing(e)
			var heavy:=grade==3 or (grade==2 and side==1)
			var count_debris:=48 if heavy else 9
			var scatter:=_p(3.2+j*1.119)
			var center:=width*(.145+.176*scatter)*e
			var max_z:=6.38 if edge%2==1 else 4.77
			if edge==0 and not lot.station:max_z=maxf(3.81,absf(float(lot.front.y)+origin.z)-depth+1.33)
			for k in count_debris:
				var seed:=_p(k*2.613+j*.719)
				var tint:=DUST.lerp(wall,_p(k*.221))
				var t:=fposmod((k+1)*.1793+scatter,1.)
				var px:=center+sin(k*3.411+seed)*width*.177
				var pz:=depth+.379+max_z*pow(t,.91)
				var local:=home.inverse()*(basis*Vector3(px,0.,pz))
				# Actual tops relative to the parcel datum. A side garden is
				# lower than the rear paving and the front step.
				if vehicle_clear.has_area() and vehicle_clear.has_point(Vector2(local.x,local.z)):continue
				var py:=-.097
				if absf(local.x)<w*.5+.81 and absf(local.z)<d*.5+.81:py=-.002
				if local.z<-d*.5 and absf(local.x)<w*.5+.43:py=.038
				if local.z>d*.5 and absf(local.x)<2.06:py=-.005
				if edge==0 and pz>depth+max_z-1.49:py=-.013
				var rot:=Basis.from_euler(Vector3((t-.45)*.232,TAU*seed,(seed-.58)*.24))
				var r:=(.18+.341*seed) if k>4 else (.621+seed*.795)
				if not heavy:r=.103+.143*seed
				if k<4:
					item(px,py-.016,pz,r*2.041,.051,r*1.441,Color(.249,.204,.167),22,BOX,Basis(Vector3.UP,t*5.65),13,side,seed)
					for grain in 11:
						var tilt:=float(grain)*2.399+seed*3.
						var reach:=r*(.184+.092*grain)
						var scale:=.095+.135*_p(t*1.37+grain*.69)
						item(px+cos(tilt)*reach,py+.024,pz+sin(tilt)*reach*.59,scale,.04+.21*scale,scale*.76,tint,9,SPLINTER,Basis(Vector3.UP,tilt),13,side,seed)
				var rise:=r*(.189+.123*t)
				var width2:=r*(.463+.383*seed)
				var lift:=.387*rise+.232*(absf(rot.x.y)*r+absf(rot.z.y)*width2)
				item(px,py+lift-.013,pz,r,rise,width2,tint if heavy else STEEL,9 if heavy else ALLOY,
					22+(k+edge)%3 if k<6 and heavy else (SPLINTER if k%3==0 else BOX),rot,13,side,seed)
			if heavy:
				# Broken shoulders stay over the footprint. A patterned tooth
				# and its broken end share a ground point; no hanging islands.
				var side_start:=maxf(2.42,entrance+.75) if edge%2==0 else .33
				var span:=width*.5-side_start-.25
				if span>1.3:
					var chunks:=clampi(ceili(span/1.76),2,8)
					var bite:=span/chunks
					for j2 in chunks:
						var r0:=_p(7.73*j2+8.321*j)
						var r1:=_p(3.43+5.733*j2+j)
						var tx:=e*(side_start+bite*(j2+.5))
						var tz:=depth-.36-r1*.47
						var hh:=.346+2.786*pow(r0,1.42)
						var cw:=bite*(.79+.18*r1)
						var family_mat:=20 if family=="A" else 9
						var tone:=wall.lerp(DUST,.14+.39*r1)
						var twist:=Basis(Vector3.UP,(r1-.5)*.167)
						item(tx,hh*.5-.035,tz,cw,hh,.71,tone,family_mat,BOX,twist,12,side,r0)
						item(tx+.141*(r1-.5),hh-.018,tz,cw*.905,.351,.754,tone.lightened(.12),9,22+(j2+edge)%3,twist,12,side,r0)
						if r0>.34:
							# Sloping shoulder under the exposed brick, never a
							# free-standing panel in the path. Packed into the lot.
							var toe:=1.131+r1*.71
							var slope:=Basis.from_euler(Vector3((.263+.282*r1),.093*(r0-.5),.227*(r0-.5)))
							var rise2:=.591+hh*.44
							item(tx,.373*rise2,depth-.17,cw*1.06,rise2,toe,tone.lerp(LINEN,.25),9,22+(edge+j2+1)%3,slope,12,side,r1)
							item(tx,.118+rise2*.417,depth-.144,cw*.911,.168,.52,LINEN.lerp(wall,.29),2,22+(edge+1)%3,slope,12,side,r1)
						for piece in 3:
							var bump:=_p(7.113*r0+piece*7.62)
							var fy:=.162+bump*.393
							var at:=tx+bite*(float(piece)*.263-.211)
							var az:=depth+.102+bump*.281
							var ax:=Basis.from_euler(Vector3(.043+.098*r1,bump*.426,.12*(r0-.5)))
							item(at,fy*.412-.021,az,bite*(.21+.227*r1),fy,.643+.26*r1,tone,9,22+(piece+j2)%3,ax,13,side,r1)
				for k in 6:
					var x:=center+sin(k*.711)*width*.181
					var t:=_p(1.63*k+j)
					item(x,.57+t*.46,depth+.092,.19+t*.163,1.08+1.07*t,.316,wall,20,SPLINTER,
						Basis.from_euler(Vector3(.171+t*.22,t,-.2+t*.411)),12,side,t)

func compose(rec:Dictionary)->void:
	lot=rec
	begin(rec.p,float(rec.angle),float(rec.h)-.435,int(rec.tag),rec.get("terrace"))
	home=basis
	family=rec.id
	industrial=family in ["B","E"]
	arcade=rec.arcade
	seed_value=rec.seed
	w=rec.w
	d=rec.d
	entrance=1.92 if w>16. else 1.623
	ground=minf(height-2.111,4.37 if industrial else 3.672)
	wall=rec.col
	listing=(int(rec.index)+floori(seed_value*21.))%24
	paint=TINT[listing%7]
	detail=wall.lerp(DARK,.447+seed_value*.271)
	for i in 4:_elevation(i)
	_passage()
	_yard()
	_fallout()
	end()

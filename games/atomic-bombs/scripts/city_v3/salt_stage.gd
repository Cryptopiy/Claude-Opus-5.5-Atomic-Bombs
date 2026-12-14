extends Node3D
## Salt Light / hand-keyed theatre. A deterministic pose for every replay frame.
## These are scene props. No actor, input or simulation controls the dark sky silhouette.
const Lens:=preload("res://scripts/city_v3/salt_lens.gd")
const Layout:=preload("res://scripts/city_v3/salt_layout.gd")
const Volume:=preload("res://shaders/salt_volume.gdshader")
const Patina:=Color(.112,.31,.246)
const Wood:=Color(.377,.219,.114)
const Stone:=Color(.48,.422,.36)
const Ribbon:=Color(.74,.57,.29)
const Dark:=Color(.055,.078,.093)
var town:Node
var sections:Array=[]
var slats:Array=[]
var signboard:Node3D
var counter:MultiMeshInstance3D
var paint:ShaderMaterial
var billows:MultiMeshInstance3D
var eclipse:Node3D
var prop_mat:ShaderMaterial
var sky:MultiMeshInstance3D
var sky_mat:ShaderMaterial
var lamp:MeshInstance3D
var seed:=RandomNumberGenerator.new()
var original:=Vector3.ZERO
var deck:=0.
var previous:=-99.
var _cinematic:=false
var _ready_parts:=false

func _assembly(parts:Array,at:Vector3)->MultiMeshInstance3D:
	var mesh:=MultiMesh.new()
	mesh.transform_format=MultiMesh.TRANSFORM_3D
	mesh.use_colors=true
	mesh.use_custom_data=true
	mesh.mesh=town.cube
	mesh.instance_count=parts.size()
	for i in parts.size():
		var p:Array=parts[i]
		var dim:Vector3=p[1]
		var b:Basis=p[4] if p.size()>4 else Basis.IDENTITY
		var m:=Basis(b.x*dim.x,b.y*dim.y,b.z*dim.z)
		var c:Color=p[2]
		mesh.set_instance_transform(i,Transform3D(m,p[0]))
		mesh.set_instance_color(i,Color(c.r,c.g,c.b,.375))
		mesh.set_instance_custom_data(i,Color(dim.x,dim.y,dim.z,float(p[3])+.001+.92*float(i+1)/parts.size()))
	var piece:=MultiMeshInstance3D.new()
	piece.multimesh=mesh
	piece.material_override=town.paint
	piece.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	piece.gi_mode=GeometryInstance3D.GI_MODE_DISABLED
	piece.position=at
	add_child(piece)
	return piece

func mount(city:Node)->void:
	town=city
	seed.seed=7319
	deck=TerrainMath.height(1920,-2360)+.77
	for j in 7:
		var pieces:Array=[]
		var center:=Vector3(1872.,deck+11.,-2350.-float(j)*5.7)
		for edge in [-1.,1.]:
			var u:float=edge
			pieces.append([Vector3(u*6.86,1.66,0.),Vector3(14.44,.42,5.63),Patina,0,Basis(Vector3.BACK,-u*.216)])
			pieces.append([Vector3(u*13.58,-5.22,.13),Vector3(.51,11.4,.51),Stone,0])
			pieces.append([Vector3(u*12.7,-1.45,.12),Vector3(.45,4.52,.38),Dark,0,Basis(Vector3.BACK,u*.68)])
			pieces.append([Vector3(u*13.66,.08,.28),Vector3(.33,.51,5.57),Ribbon,0])
			pieces.append([Vector3(u*13.22,-.78,.11),Vector3(.22,.15,4.55),Ribbon,4])
			pieces.append([Vector3(u*13.24,-4.76,-1.74),Vector3(.23,6.,2.08),Dark,10])
			for i in 5:
				pieces.append([Vector3(u*(i*2.7+1.3),3.16-(i*2.7+1.3)*.214,0.),Vector3(.17,.18,5.68),Stone,0])
		pieces.append([Vector3(0.,-.13,.1),Vector3(27.5,.57,.42),Wood,11])
		pieces.append([Vector3(0.,3.05,.05),Vector3(1.,.51,5.67),Stone,0])
		pieces.append([Vector3(0.,1.29,.1),Vector3(.22,2.77,.27),Dark,0])
		for i in 8:
			pieces.append([Vector3(i*3.35-11.71,-.08,-1.43),Vector3(.15,.16,3.8),Dark,0])
		var seg:=_assembly(pieces,center)
		sections.append([seg,center,14.67+.329*j,(.59 if j%2==0 else -.41),seed.randf_range(-.24,.19),j])
	original=Vector3(1872.,deck+9.3,-2346.9)
	var logo:=[[Vector3.ZERO,Vector3(22.4,2.42,.46),Dark,0],[Vector3(0.,1.1,.28),Vector3(22.5,.12,.17),Ribbon,4]]
	for i in 6:
		logo.append([Vector3(-8.8+i*3.5,0.,.31),Vector3(2.7,.64,.12),Patina if i%2 else Ribbon,8])
	signboard=_assembly(logo,original)
	# Two canopy returns in the street foreground give an occluding edge in the low cut.
	for j in 6:
		var p:=Lens.at(1902.98,2239.+j*8.46,4.83)
		var arr:=[[Vector3(1.38,0.,0.),Vector3(3.43,.21,8.35),Patina,0],
			[Vector3(3.02,-.31,0.),Vector3(.24,.54,8.37),Wood,11],
			[Vector3(3.15,-.38,0.),Vector3(.09,.12,7.83),Ribbon,4],
			[Vector3(1.47,-.28,-3.86),Vector3(3.31,.24,.14),Stone,0]]
		slat_part(_assembly(arr,p),p,15.11+j*.31,.91+.046*j,j)
	for j in 44:
		var at:=Vector3(seed.randf_range(1859.,1885.),deck+seed.randf_range(7.,11.),-seed.randf_range(2348.,2386.))
		var parts:=[[Vector3.ZERO,Vector3(seed.randf_range(.33,3.5),.09,seed.randf_range(.15,.77)),[Stone,Wood,Patina][j%3],0]]
		slat_part(_assembly(parts,at),at,14.94+(-at.z-2348.)*.057+seed.randf_range(.0,.44),seed.randf_range(-2.,2.),j+6)
	_make_actor()
	_volumes()
	_ready_parts=true

func slat_part(node:Node3D,p:Vector3,cue:float,r:float,j:int)->void:
	slats.append([node,p,cue,r,j,seed.randf_range(-1.,1.)])

func _make_actor()->void:
	eclipse=Node3D.new()
	eclipse.name="FictionalSkyProp"
	add_child(eclipse)
	# A deliberately minimal dark studio silhouette sculpted from a single closed contour.
	var shell:=SurfaceTool.new()
	shell.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ring:=[Vector2(-1.,.096),Vector2(-.76,.123),Vector2(.44,.131),Vector2(.73,.103),Vector2(.96,.038),Vector2(1.,.006)]
	var contours:Array=[]
	for i in ring.size():
		var row:=PackedVector3Array()
		var v:Vector2=ring[i]
		for j in 16:
			var a:=TAU*float(j)/16.
			var flare:=1.+(.68*pow(abs(cos(a*2.)),12.) if i==0 else 0.)
			row.append(Vector3(v.x,v.y*flare*cos(a),v.y*flare*sin(a)))
		contours.append(row)
	for i in ring.size()-1:
		for j in 16:
			var nxt:=(j+1)%16
			for at in [contours[i][j],contours[i+1][j],contours[i][nxt],contours[i][nxt],contours[i+1][j],contours[i+1][nxt]]:
				shell.add_vertex(at)
	for row in [0,5]:
		for j in 16:
			shell.add_vertex(Vector3(ring[row].x,0.,0.))
			shell.add_vertex(contours[row][j])
			shell.add_vertex(contours[row][(j+1)%16])
	shell.generate_normals()
	var skin:=MeshInstance3D.new()
	skin.mesh=shell.commit()
	skin.scale=Vector3.ONE*22.
	skin.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	prop_mat=ShaderMaterial.new()
	prop_mat.shader=preload("res://shaders/salt_silhouette.gdshader")
	skin.material_override=prop_mat
	eclipse.add_child(skin)

func _smoke(rows:Array,mat:ShaderMaterial)->MultiMeshInstance3D:
	var mesh:=BoxMesh.new()
	mesh.size=Vector3.ONE*2.
	mat.shader=Volume
	mat.set_shader_parameter("stage",true)
	if DisplayServer.get_name()!="headless":
		mat.set_shader_parameter("turbulence",FxResources.noise_fbm())
		mat.set_shader_parameter("cells",FxResources.noise_billow())
	var mm:=MultiMesh.new()
	mm.transform_format=MultiMesh.TRANSFORM_3D
	mm.use_colors=true
	mm.use_custom_data=true
	mm.mesh=mesh
	mm.instance_count=rows.size()
	for i in rows.size():
		var entry:Array=rows[i]
		var dim:Vector3=entry[1]
		mm.set_instance_transform(i,Transform3D(Basis.IDENTITY,entry[0]))
		mm.set_instance_color(i,Color(dim.x,dim.y,dim.z,entry[2]))
		mm.set_instance_custom_data(i,Color(entry[3],entry[4],entry[5],entry[6]+seed.randf_range(.02,.974)))
	var clouds:=MultiMeshInstance3D.new()
	clouds.multimesh=mm
	clouds.material_override=mat
	clouds.custom_aabb=AABB(Vector3(1050.,-180.,-3600.),Vector3(2500.,1380.,1800.))
	clouds.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(clouds)
	return clouds

func _volumes()->void:
	var rows:Array=[]
	var p:=Lens.vapor()
	# Several offset volumes, rather than a single rotating card. The sky cue
	# is independent of the prop animation and never driven by an impact event.
	rows.append([p+Vector3(-37.,-114.,-5.),Vector3(62.,123.,58.),2.1,12.,3.2,17.,5.])
	rows.append([p+Vector3(22.,-66.,44.),Vector3(89.,87.,66.),1.84,12.1,3.8,18.,5.])
	rows.append([p+Vector3(-4.,-4.,-2.),Vector3(137.,98.,106.),2.14,12.,2.8,18.,5.])
	for j in 9:
		var az:=TAU*float(j)/9.
		var r:=seed.randf_range(42.,78.)
		rows.append([p+Vector3(cos(az)*115.,sin(az*2.7)*31.+15.,sin(az)*74.),
			Vector3(1.31*r,r,r*.75),1.41,12.37+.079*j,2.4+.12*j,16.,5.])
	for j in 7:
		var point:=Vector3(1871.+5.*cos(j*1.72),deck+1.,-2350.-float(j)*5.7)
		rows.append([point,Vector3(16.7,9.+j*.66,10.),1.31,15.03+.329*j,1.52,8.5,6.])
		rows.append([point+Vector3(9.,0.,4.),Vector3(12.,5.66,9.),1.19,15.29+.336*j,.99,5.92,6.])
	for j in 6:
		rows.append([Lens.at(1905.1,2239.+j*8.46,1.2),Vector3(5.8,4.1,7.3),1.42,15.36+j*.31,1.32,6.,6.])
	# The two transparent banks have the same world bounds, so distance is
	# an ambiguous tie breaker on a camera cut. Sky first, then the closer
	# stage veil, then street volumes. Opaque depth still clips each ray.
	paint=ShaderMaterial.new()
	paint.render_priority=-6
	billows=_smoke(rows,paint)
	sky_mat=ShaderMaterial.new()
	sky_mat.render_priority=-8
	var high:Array=[]
	for i in 11:
		high.append([Lens.at(1514+i*107.,2990.+123.*sin(i*1.3),315.+48.*sin(i*1.85)),Vector3(218.,43.,135.),.52,-4.,3.,44.,7.])
	for i in 5:
		high.append([Lens.at(2340+i*112.,2593.+109.*cos(i*1.37),230.+36.*sin(i*1.04)),Vector3(152.,49.,105.),.36,-4.,3.,44.,7.])
	sky=_smoke(high,sky_mat)
	sky_mat.set_shader_parameter("sample_cap",6)

func pose(t:float,cinema:bool,flash:float)->void:
	if not _ready_parts:return
	if absf(t-previous)<.00001 and cinema==_cinematic:return
	previous=t
	_cinematic=cinema
	eclipse.visible=cinema and t<12.
	if eclipse.visible:eclipse.transform=Lens.object_pose(t)
	billows.visible=t>=12. and not Args.has("v3_no_cloud")
	sky.visible=cinema
	if billows.visible:
		paint.set_shader_parameter("stage_seconds",t)
		paint.set_shader_parameter("stage_glint",flash)
	sky_mat.set_shader_parameter("stage_seconds",t)
	sky_mat.set_shader_parameter("stage_glint",.036+.79*flash)
	var drop:=smoothstep(14.5,15.49,t)
	var settle:=smoothstep(15.15,15.66,t)
	signboard.position=original+Vector3(-1.5*drop,-7.76*drop,2.5*drop)
	signboard.rotation=Vector3(.34*drop,0.,-.24*drop+.17*settle)
	for e in sections:
		var piece:Node3D=e[0]
		var start:Vector3=e[1]
		var local:=t-float(e[2])
		var u:=smoothstep(0.,1.02,local)
		var lower:=smoothstep(.15,1.42,local)
		var twist:=float(e[3])
		var extra:=float(e[4])
		var roll:=twist*(1.16*u-.51*lower)
		piece.rotation=Vector3(extra*u,.106*u,roll)
		piece.position=start+Vector3(twist*2.72*u,-8.4*lower+absf(twist)*1.76*u,extra*2.65*lower)
	for e in slats:
		var part:Node3D=e[0]
		var p:Vector3=e[1]
		var j:int=e[4]
		var v:=smoothstep(.0,.63+absf(e[5])*.31,t-float(e[2]))
		var r:float=e[3]
		var shift:float=e[5]
		if j<6:
			part.position=p+Vector3(.58*v,-3.16*v,shift*.59*v)
			part.rotation=Vector3(.061*v,shift*.18*v,-r*v)
		else:
			var end:=Vector3(6.*shift,deck-p.y+.47+absf(shift)*.82,4.12*r)
			part.position=p+end*v
			part.rotation=Vector3(r*v*1.78,v*4.3*shift,shift*4.9*v)

func fingerprint()->Array:
	return [str(eclipse.transform if eclipse.visible else Transform3D.IDENTITY),str(signboard.transform),
		str(sections[0][0].transform),str(sections[3][0].transform),str(slats[2][0].transform),str(slats[36][0].transform)]

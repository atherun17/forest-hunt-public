extends Node3D
## The trial's fittings in a cutaway of the pearl-stone hall.
const Kit := preload("res://fortress_demo/fortress_kit.gd")
const Landmarks := preload("res://town_landmarks.gd")
const Shell := preload("res://assets/terrain/cradle/nacre.webp")
const Paving := preload("res://assets/terrain/cradle/paving.webp")
const Weave := preload("res://assets/terrain/cradle/weave.webp")
const Light := preload("res://art/field_light.gd")
var kit := Kit.new()
var arm := Node3D.new()
var cushion := Node3D.new()
var shutter := Node3D.new()
var latch: MeshInstance3D
var wedge: MeshInstance3D
var core: MeshInstance3D
var stone := surface(Shell,Color("c9d6cc"),.66)
var trim := surface(Shell,Color("849894"),.69)
var brass := surface(Shell,Color("aa906c"),.47)
var dark := surface(Shell,Color("4a6668"),.78)
var joint := surface(Shell,Color("77b5ad"),.55)

func surface(tex: Texture2D, color: Color, rough: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.albedo_color = color
	mat.roughness = rough
	return mat

func mesh(parent: Node3D, shape: Mesh, loc: Vector3, material: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = shape
	part.material_override = material
	parent.add_child(part)
	part.position = loc
	return part

func turned(parent: Node3D, loc: Vector3, bottom: float, top: float, height: float, material: Material) -> MeshInstance3D:
	var profile := CylinderMesh.new()
	profile.bottom_radius = bottom
	profile.top_radius = top
	profile.height = height
	profile.radial_segments = 24
	profile.rings = 1
	return mesh(parent,profile,loc,material)

func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("475856")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("c5d1cd")
	env.ambient_light_energy = .48
	Light.soft_glow(env)
	var sky := WorldEnvironment.new()
	sky.environment = env
	add_child(sky)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color("f8e6cb")
	sun.light_energy = .66
	sun.rotation_degrees = Vector3(-47,-34,0)
	sun.shadow_enabled = true
	sun.shadow_blur = 1.55
	add_child(sun)
	for coat: StandardMaterial3D in [stone,trim,dark,brass,joint]:
		coat.uv1_triplanar = true
		coat.uv1_world_triplanar = true
		coat.uv1_scale = Vector3(.095,.17,.095)
	brass.metallic = .38
	joint.emission_enabled = true
	joint.emission = Color("52998a")
	joint.emission_energy_multiplier = .52
	_gallery()
	_machine()
	_door()

func _gallery() -> void:
	var pavement: Array[Material] = []
	for shade: String in ["b3b7a2","c1c2b2","aebcb0","c3c4af","b5b29f"]:
		pavement.append(kit.finish(Color(shade).darkened(.17),.015,0.0,null,true))
	kit.box(self,Vector3(36,.2,34),Vector3(0,-.20,0),dark)
	for j in range(-8,8):
		for i in range(-7,8):
			var loc := Vector3(i*2.37+posmod(j,2)*1.18,-.094,j*1.44)
			kit.box(self,Vector3(2.36,.18,1.429),loc,pavement[posmod(i*3+j*7,5)])
	var mosaic := surface(Paving,Color("9ba89f"),.84)
	var outer := turned(self,Vector3(-.45,.012,.59),3.39,3.39,.028,brass)
	outer.scale.z = .88
	turned(self,Vector3(-.45,.028,.59),3.35,3.35,.033,mosaic).scale.z = .88
	for i in range(-5,6):
		var x := i*3.65
		kit.box(self,Vector3(3.64,5.2,.45),Vector3(x,2.57,-4.15),stone)
		kit.box(self,Vector3(3.65,.36,.75),Vector3(x,.26,-3.99),trim)
		kit.box(self,Vector3(3.58,.09,.09),Vector3(x,.56,-3.86),brass)
		kit.box(self,Vector3(3.46,2.06,.13),Vector3(x,1.82,-3.88),trim)
		kit.box(self,Vector3(3.28,1.91,.14),Vector3(x,1.82,-3.82),stone)
		# Recessed double lancets leave a dark silhouette behind the pale machinery.
		if i!=1:
			for offset: float in [-.67,.67]:
				_lancet(x+offset,-3.69)
		for h: float in [.74,3.0]:
			kit.box(self,Vector3(3.49,.036,.06),Vector3(x,h,-3.77),joint)
		var col := kit.build("column_moss")
		add_child(col)
		col.position = Vector3(x-1.80,0,-3.67)
		col.scale = Vector3(.63,1.24,.66)
		(col.get_child(0) as MeshInstance3D).material_override = stone
		for h: float in [.19,2.9]:
			turned(self,Vector3(x-1.8,h,-3.67),.46,.42,.12,brass)
	for x: float in [-5.8,4.5]:
		for z: float in [-2.7,3.4]:
			kit.box(self,Vector3(4.6,.021,.038),Vector3(x,.014,z),brass)
			kit.box(self,Vector3(4.6,.022,.022),Vector3(x,.014,z+.075),trim)

func _lancet(x: float, z: float) -> void:
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corners := PackedVector2Array([Vector2(-.49,1.04),Vector2(-.49,2.13),Vector2(-.37,2.46),Vector2(0,2.73),Vector2(.37,2.46),Vector2(.49,2.13),Vector2(.49,1.04)])
	for index: int in [0,1,2,0,2,3,0,3,4,0,4,5,0,5,6]:
		var p := corners[index]
		s.set_uv(Vector2(p.x+.5,p.y*.48))
		s.set_normal(Vector3.BACK)
		s.add_vertex(Vector3(p.x,p.y,0))
	var glass := surface(Shell,Color("335458"),.81)
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh(self,s.commit(),Vector3(x,0,z),glass)
	for i in corners.size():
		var a := corners[i]
		var b := corners[(i+1)%corners.size()]
		var mid := (a+b)*.5
		var bead := kit.box(self,Vector3(.063,a.distance_to(b),.082),Vector3(x+mid.x,mid.y,z+.049),brass)
		bead.rotation.z = -atan2(b.x-a.x,b.y-a.y)
	kit.box(self,Vector3(.038,1.60,.06),Vector3(x,1.85,z+.065),trim)
	kit.box(self,Vector3(.94,.051,.067),Vector3(x,1.73,z+.065),trim)

func _machine() -> void:
	var base := Vector3(-.79,0,.06)
	for row: Array in [[.12,1.11,1.03,.24,trim],[.31,.90,.88,.15,brass],[.65,.82,.63,.62,stone],[1.02,.71,.76,.13,trim],[1.13,.70,.60,.095,brass]]:
		turned(self,base+Vector3.UP*float(row[0]),row[1],row[2],row[3],row[4])
	add_child(arm)
	arm.position = base+Vector3.UP*1.20
	var boss := turned(arm,Vector3(0,.09,0),.47,.32,.33,trim)
	turned(boss,Vector3.UP*.19,.23,.19,.065,brass)
	for s: float in [-1,1]:
		var bone := turned(arm,Vector3(s*1.39,0,0),.22,.25,1.86,trim)
		bone.rotation.z = PI*.5
		for distance_m: float in [.62,.73,1.58,1.78,2.29]:
			var band := turned(arm,Vector3(distance_m*s,0,0),.274,.267,.077,brass)
			band.rotation.z = PI*.5
		var head := turned(arm,Vector3(s*2.32,0,0),.32,.29,.35,trim)
		head.rotation.z = PI*.5
		var sleeve := preload("res://assets/models/valen-shield.glb").instantiate() as Node3D
		arm.add_child(sleeve)
		sleeve.position = Vector3(s*2.43,0,0)
		sleeve.rotation.y = s*PI*.5
		sleeve.scale = Vector3(.90,.87,.54)
		for face: MeshInstance3D in sleeve.find_children("*","MeshInstance3D",true,false):
			face.material_override = trim
	var courier := preload("res://fx/cradle/preview_art/lantern_courier.glb").instantiate() as Node3D
	add_child(courier)
	courier.position = Vector3(-1.73,.049,1.50)
	courier.scale = Vector3.ONE*.46
	courier.rotation.y = -2.35
	add_child(cushion)
	cushion.position = Vector3(-1.59,.98,1.72)
	cushion.rotation = Vector3(-.59,.42,0.03)
	var cloth := surface(Weave,Color("d6c3a6"),.95)
	cloth.cull_mode = BaseMaterial3D.CULL_DISABLED
	var back := turned(cushion,Vector3.ZERO,.51,.54,.13,brass)
	back.rotation.x = PI*.5
	mesh(cushion,_upholstery(),Vector3.ZERO,cloth)
	var crystal := surface(Landmarks.WARD_PAINT,Color("fcf1d7"),.42)
	crystal.emission_enabled = true
	crystal.emission = Color("d4e1d1")
	crystal.emission_energy_multiplier = .43
	wedge = mesh(arm,Landmarks.ward_crystal(),Vector3(1.40,.24,.21),crystal)
	wedge.scale = Vector3(.65,.54,.64)
	wedge.rotation.z = -.27
	var seat := Vector3(.51,0,1.04)
	turned(self,seat+Vector3.UP*.08,.63,.57,.16,trim)
	turned(self,seat+Vector3.UP*.18,.51,.43,.085,brass)
	var lens := surface(Landmarks.WARD_PAINT,Color("428478"),.36)
	lens.emission_enabled = true
	lens.emission = Color("67d6bb")
	lens.emission_energy_multiplier = .23
	core = mesh(self,Landmarks.ward_crystal(),seat+Vector3.UP*.47,lens)
	core.scale = Vector3(.80,.53,.76)
	core.rotation.z = -.38

# A stuffed, welted face. A shallow groove separates the piping from the pad.
func _upholstery() -> ArrayMesh:
	var surf := SurfaceTool.new()
	surf.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in 10:
		for i in 48:
			for corner: Vector2i in [Vector2i(0,0),Vector2i(1,0),Vector2i(1,1),Vector2i(0,0),Vector2i(1,1),Vector2i(0,1)]:
				var r := (j+corner.y)/10.0
				var a := TAU*(i+corner.x)/48.0
				var c := cos(a)
				var s := sin(a)
				var x := signf(c)*pow(absf(c),.78)*r
				var y := signf(s)*pow(absf(s),.78)*r
				var welt := .051*exp(-pow((r-.89)/.048,2.0))
				var tuft := .024*cos(a*11.0+r*2)*smoothstep(.42,1,r)
				var z := .081+.23*(1-pow(r,2.3))+welt+tuft
				surf.set_uv(Vector2(.5+x*.47,.5-y*.47))
				surf.add_vertex(Vector3(.57*x,.47*y,z))
	surf.generate_normals()
	return surf.commit()

func _door() -> void:
	add_child(shutter)
	shutter.position = Vector3(2.78,1.38,-2.92)
	kit.box(shutter,Vector3(3.48,2.76,.25),Vector3.ZERO,trim)
	for i in 3:
		kit.box(shutter,Vector3(1.14,2.69,.22),Vector3((i-1)*1.16,0,.071),stone)
	for x: float in [-1.90,1.90]:
		kit.box(self,Vector3(.30,3.10,.51),Vector3(2.78+x,1.55,-2.91),trim)
		kit.box(self,Vector3(.34,.14,.55),Vector3(2.78+x,2.75,-2.91),brass)
	kit.box(self,Vector3(4.1,.26,.54),Vector3(2.78,3.12,-2.94),stone)
	for x: float in [-.49,.49]:
		kit.box(self,Vector3(.19,.43,.34),Vector3(5.24+x,1.16,-3.09),brass)
	latch = turned(self,Vector3(5.24,1.17,-2.96),.12,.15,1.48,stone)
	latch.rotation.z = PI*.5
	for end: float in [-.61,.55]:
		turned(latch,Vector3(0,end,0),.16,.147,.075,brass)

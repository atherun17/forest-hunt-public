extends Node3D
## Independent MS-M03 art specimen. No gameplay scene or autoload references it.
const KIT = "res://assets/third_party/kaykit_hexagon/brent_sample/"
const NATURE = "res://assets/third_party/quaternius_nature/"
const KENNEY = KIT + "nature/"
const TERRAIN = "res://assets/terrain/brent_paint/"
const PAINT = preload("res://brent_sample/paint.gdshader")
const GROUND = preload("res://brent_sample/ground.gdshader")
var residential: ShaderMaterial
var workshop: ShaderMaterial
var camera: Camera3D
var rng := RandomNumberGenerator.new()

func _ready() -> void:
	rng.seed = 723
	residential = _paint("residential")
	workshop = _paint("workshop")
	_environment()
	_ground()
	# Original kit geometry; only uniform scale, orientation and placement.
	_piece("home", Vector3(-4.8,0,-0.6), 6.1, -8, residential)
	_piece("forge", Vector3(4.8,0,-1.6), 5.5, 12, workshop)
	# Back and side runs meet the two corner towers; the road-facing court stays open.
	for x in [-8.0,-4.0,0.0,4.0,8.0]:
		_piece("wall", Vector3(x,0,-8.0), 2.0, 0, residential)
	for x in [-10.0,10.0]:
		_piece("tower", Vector3(x,0,-8.0), 2.4, 0, residential)
		for z in [-5.6,-1.6]:
			_piece("wall", Vector3(x,0,z), 2.0, 90, residential)
	# Goods at doors, workshop cart and wood pile, with usable lane between them.
	_piece("barrel", Vector3(-6.3,0,2.4), 3.2, 15, residential)
	_piece("crate", Vector3(-5.4,0,2.6), 3.5, -9, residential)
	_piece("sack", Vector3(-4.6,0,2.8), 4.6, 35, residential)
	_piece("barrel", Vector3(3.0,0,1.8), 3.3, 15, workshop)
	_piece("crate", Vector3(3.9,0,2.0), 3.2, 18, workshop)
	_piece("sack", Vector3(4.6,0,2.4), 4.8, 54, workshop)
	_piece("cart", Vector3(7.9,0,1.8), 3.1, -48, workshop)
	_piece("lumber", Vector3(8.8,0,-1.0), 2.7, 20, workshop)
	# Storage along the inner back wall, with a clear passage through the yard.
	_piece("lumber", Vector3(7.7,0,-5.3), 3.0, 2, workshop)
	_piece("crate", Vector3(5.9,0,-5.4), 3.0, 8, workshop)
	_piece("barrel", Vector3(-6.4,0,-4.8), 3.1, 10, residential)
	_piece("crate", Vector3(-5.5,0,-5.4), 3.1, -8, residential)
	_piece("sack", Vector3(-4.7,0,-5.2), 4.6, 18, residential)
	_greenery()
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.near = 0.1
	camera.far = 120
	add_child(camera)
	camera.current = true
	_view(false)
	if "--capture-sample" in OS.get_cmdline_user_args():
		await _capture()

func _paint(district: String) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = PAINT
	mat.set_shader_parameter("painted_atlas", load(KIT + district + ".png"))
	mat.set_shader_parameter("workshop", district == "workshop")
	return mat

func _environment() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("#ac9e87")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("#b6c1ce")
	env.environment.ambient_light_energy = 0.82
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment.fog_enabled = true
	env.environment.fog_light_color = Color("#b6a48c")
	env.environment.fog_density = 0.002
	env.environment.fog_sun_scatter = 0.04
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-34,-65,0)
	sun.light_color = Color("#ffd3a0")
	sun.light_energy = 0.73
	sun.shadow_blur = 3.5
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 48
	add_child(sun)

func _ground() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(65,65)
	plane.subdivide_width = 128
	plane.subdivide_depth = 128
	var mat := ShaderMaterial.new()
	mat.shader = GROUND
	for key in ["grass","dirt","stone"]:
		mat.set_shader_parameter(key, load(TERRAIN + ("masonry" if key == "stone" else key) + ".webp"))
	mat.set_shader_parameter("strokes", load("res://assets/terrain/grass_strokes.webp"))
	plane.material = mat
	var instance := MeshInstance3D.new()
	instance.mesh = plane
	add_child(instance)

func _piece(key: String, at: Vector3, size: float, yaw: float, mat: Material) -> void:
	var packed: PackedScene = load(KIT + key + ".glb")
	var node := packed.instantiate() as Node3D
	node.name = key
	add_child(node)
	node.position = at
	node.rotation_degrees.y = yaw
	node.scale = Vector3.ONE * size
	for child in node.find_children("*","MeshInstance3D",true,false):
		child.material_override = mat
	if node is MeshInstance3D:
		node.material_override = mat

func _batch(key: String, positions: Array[Vector3], lo: float, hi: float, kenney := false, height_offset := false) -> void:
	var packed: PackedScene = load((KENNEY if kenney else NATURE) + key + ".glb")
	var source := packed.instantiate()
	var mesh: Mesh
	if source is MeshInstance3D:
		mesh = source.mesh
	else:
		mesh = source.find_children("*","MeshInstance3D",true,false)[0].mesh
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = mesh
	batch.instance_count = positions.size()
	for i in positions.size():
		var basis := Basis(Vector3.UP,rng.randf_range(-PI,PI)).scaled(Vector3.ONE*rng.randf_range(lo,hi))
		var p := positions[i]
		p.y += _height(p.x,p.z) if height_offset else 0.0
		if not height_offset: p.y = _height(p.x,p.z)
		batch.set_instance_transform(i,Transform3D(basis,p))
	var node := MultiMeshInstance3D.new()
	node.name = key
	node.multimesh = batch
	if kenney:
		var original := mesh.surface_get_material(0) as StandardMaterial3D
		if original != null:
			var tinted := original.duplicate() as StandardMaterial3D
			tinted.albedo_color *= Color(0.73,0.76,0.62)
			tinted.roughness = 1.0
			node.material_override = tinted
		add_child(node)
		source.free()
		return
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	if key in ["grass","flowers","bush","tree_a","tree_b"]:
		mat.albedo_color = Color(0.57,0.61,0.42)
	mat.roughness = 0.96
	node.material_override = mat
	add_child(node)
	source.free()

# Identical to ground vertex displacement; keep the built court level.
func _height(x: float, z: float) -> float:
	var edge := smoothstep(10.5, 19.0, maxf(absf(x),absf(z)))
	return edge * (0.8 + 0.65*sin(x*0.21+z*0.12) + 0.42*cos(z*0.31-x*0.08))

func _path_distance(x: float, z: float) -> float:
	var lane := absf(z-(3.4+1.0*sin(x*0.29)))
	var crossing := absf(x-(0.3+sin(z*0.32)*1.3))+maxf(0.0,-z-3.0)*1.8
	return minf(lane,crossing*1.25)

func _greenery() -> void:
	var grass: Array[Vector3] = []
	var herbs: Array[Vector3] = []
	var rocks: Array[Vector3] = []
	var shrubs: Array[Vector3] = []
	var foliage: Array[Vector3] = []
	# Uneven patches throughout the foreground and behind the enclosing walls.
	for i in 1550:
		var x := rng.randf_range(-20,20)
		var z := rng.randf_range(-17,16)
		if _path_distance(x,z)<1.9: continue
		if absf(x)<10.5 and z>-8.9 and z<2.5: continue
		var patch := sin(x*0.75+z*0.36)*cos(z*0.56-x*0.21)
		if patch < -0.12 and i%5!=0: continue
		var p := Vector3(x,0,z)
		grass.append(p)
		if i%2==0: herbs.append(p+Vector3(0.22,0,0.1))
		if i%13==0: rocks.append(p)
		if i%19==0 and patch>0.2 and _path_distance(x,z)>2.7: shrubs.append(p)
	for center in [Vector3(-8.4,0,1.3),Vector3(-3.0,0,-3.8),Vector3(9.1,0,-3.8),Vector3(9.3,0,0.2),Vector3(-10.9,0,-5),Vector3(10.9,0,-5)]:
		for i in 18:
			var p: Vector3 = center + Vector3(rng.randf_range(-0.7,0.7),0,rng.randf_range(-0.6,0.6))
			grass.append(p)
			if i%5==0: rocks.append(p)
	_batch("grass_large",grass,1.1,2.1,true)
	_batch("grass",herbs,0.3,0.68)
	_batch("grass_leafs",herbs,1.1,2.0,true)
	_batch("rock_b",rocks,0.18,0.48)
	shrubs.append_array([Vector3(-11.8,0,-3),Vector3(11.4,0,-4),Vector3(-12.5,0,1),Vector3(12.0,0,6),Vector3(-7.8,0,-10.0),Vector3(3.0,0,-10.2)])
	_batch("plant_bushDetailed",shrubs,1.8,3.8,true)
	# Layer the existing rounded Quaternius bush around the mature tree crowns.
	# This uses the original meshes as scene instances, not newly modelled trees.
	var trees: Array[Vector3] = [Vector3(-13,0,-5),Vector3(-11.8,0,-11.5),Vector3(14,0,-7),Vector3(8.3,0,-12.8),Vector3(-17,0,-2),Vector3(17,0,0),Vector3(-17,0,-12),Vector3(15.8,0,-13),Vector3(-4,0,-15),Vector3(1.5,0,-13.8),Vector3(17,0,-4)]
	_batch("tree_b",trees,0.84,0.95)
	for center in trees:
		for i in 11:
			var a := rng.randf_range(0,TAU)
			var r := rng.randf_range(0.25,1.05)
			foliage.append(center+Vector3(cos(a)*r,rng.randf_range(2.6,4.0),sin(a)*r))
	_batch("bush",foliage,0.8,1.45,false,true)
	_batch("bush",shrubs,0.8,1.65)


func _view(close: bool) -> void:
	camera.size = 17.8 if close else 22.5
	var target := Vector3(0,2.8,-1.2) if close else Vector3(0,2.1,-1.4)
	camera.position = target + Vector3(8,15,19)
	camera.look_at(target)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("zoom_view"):
		_view(camera.size > 20.0)

func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	var output := args[args.find("--capture-sample")+1]
	DirAccess.make_dir_recursive_absolute(output)
	for close in [false,true]:
		_view(close)
		for i in 12:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var file := "02-close.jpg" if close else "01-arrival.jpg"
		var err := img.save_jpg(output.path_join(file),0.87)
		print("MSM03 ",file," ",img.get_size()," save=",err)
		print("MSM03 visible draws=",get_viewport().get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)," visible primitives=",get_viewport().get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)," texture bytes=",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED))
	get_tree().quit()

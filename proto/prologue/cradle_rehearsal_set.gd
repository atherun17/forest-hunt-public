extends Node3D
## Scenery of the playable combat rehearsal only. The campaign supplies its own set.
const Kit := preload("res://fortress_demo/fortress_kit.gd")
const Env := preload("res://gem_env/env_kit.gd")
const Light := preload("res://art/field_light.gd")
const MASONRY := preload("res://assets/terrain/brent_paint/masonry.webp")
const GRASS := preload("res://assets/terrain/brent_paint/grass.webp")
const WARD := preload("res://assets/terrain/brent_paint/ward_crystal.webp")
# Pack staging is authored in its own coordinates (+Z is Lina's back).
const PATH_YAW := -2.84
var kit := Kit.new()
var hall := Node3D.new()
var woods := Node3D.new()
var gate := Node3D.new()
var lamps := Node3D.new()
var sun := DirectionalLight3D.new()
var env := Environment.new()
var rattle := 0.0


func _ready() -> void:
	add_child(hall)
	add_child(woods)
	hall.add_child(gate)
	hall.add_child(lamps)
	var world := WorldEnvironment.new()
	world.environment = env
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("434d50")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("cfdfdf")
	env.ambient_light_energy = 0.65
	Light.soft_glow(env)
	add_child(world)
	add_child(sun)
	sun.rotation_degrees = Vector3(-48,-38,0)
	sun.light_color = Color("fff0ce")
	sun.light_energy = 0.90
	sun.shadow_enabled = true
	sun.shadow_blur = 1.6
	var tile_paint := kit.finish(Color("777f80"), 0.085, 0.05, MASONRY, true)
	for x in range(-4, 5):
		for z in range(-3, 4):
			var tile := _place(hall, kit.build("stone_worn"), Vector3(x * 4, -0.06, z * 4))
			(tile.get_child(0) as MeshInstance3D).material_override = tile_paint
	for x in range(-3, 4):
		_place(hall, kit.build("wall_high"), Vector3(4*x, 0, -6.2))
		var column := _place(hall, kit.build("column"), Vector3(4*x - 1.3, 0, -6.13))
		column.scale.y = 1.38
		if x % 2 == 0:
			_lamp(column.position + Vector3(0.1,2.1,0.55))
	for z in range(-1, 3):
		_place(hall, kit.build("wall_high"), Vector3(-7.5, 0, z * 4)).rotation.y = PI/2
	var glaze := StandardMaterial3D.new()
	glaze.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glaze.albedo_color = Color(0.40,0.85,0.91,0.28)
	glaze.albedo_texture = WARD
	glaze.emission_enabled = true
	glaze.emission = Color("3f8281")
	glaze.emission_energy_multiplier = 0.28
	for i in 3:
		var slab := _place(gate, kit.build("wall_high"), Vector3((i-1)*2.69,0,0))
		slab.scale = Vector3(0.68,1.06,0.23)
		(slab.get_child(0) as MeshInstance3D).material_override = glaze
	gate.position.z = -2.70
	_lamp(Vector3(0.5,1.1,1.0))
	for at: Vector3 in [Vector3(-3.9,0,-2.65),Vector3(3.9,0,-2.65)]:
		_place(hall,kit.build("column_broken"),at)
	_build_woods()
	woods.hide()


func _place(parent: Node3D, n: Node3D, at: Vector3) -> Node3D:
	parent.add_child(n)
	n.position = at
	return n


func _lamp(at: Vector3) -> void:
	var lamp := OmniLight3D.new()
	_place(lamps, lamp, at)
	lamp.light_color = Color("86ded6")
	lamp.light_energy = 1.8
	lamp.omni_range = 6.2


func _build_woods() -> void:
	var soil := PlaneMesh.new()
	soil.size = Vector2(46,38)
	var ground := MeshInstance3D.new()
	ground.mesh = soil
	var paint := StandardMaterial3D.new()
	paint.albedo_texture = GRASS
	paint.albedo_color = Color("9ca9aa")
	paint.uv1_scale = Vector3(10,8,1)
	ground.material_override = paint
	woods.add_child(ground)
	_place(woods, Env.make_rock_ledge(619, 1.16), Vector3(0.95,0,2.99).rotated(Vector3.UP, PATH_YAW))
	var rng := RandomNumberGenerator.new()
	rng.seed = 679
	for i in 145:
		var pos := Vector3(rng.randf_range(-12,10),0,rng.randf_range(-11,8))
		if absf(pos.x) < 4.9 and absf(pos.z) < 3.7:
			continue
		var prop: Node3D
		if pos.z < -5.6 and i % 4 == 0:
			prop = Env.make_tree_oak(i+30, rng.randf_range(0.58,0.98))
		elif i % 5 == 0:
			prop = Env.make_rock_cluster(i+260,0.54)
		elif i % 3 == 0:
			prop = Env.make_bush_flower(i+499,0.57)
		else:
			prop = Env.make_fern_grass(i+130,0.56)
		_place(woods,prop,pos).rotation.y = rng.randf_range(-PI,PI)
	_place(woods,Env.make_bush_flower(211,1.0),Vector3(-4.6,0,-3.8).rotated(Vector3.UP, PATH_YAW))
	_place(woods,Env.make_bush_flower(213,0.88),Vector3(-5.55,0,-4.18).rotated(Vector3.UP, PATH_YAW))


func outside() -> void:
	hall.hide()
	woods.show()
	sun.light_energy = 0.83
	sun.light_color = Color("ffdbbe")
	env.ambient_light_energy = 0.66
	env.ambient_light_color = Color("ded3bb")


func step(delta: float, darkness: float) -> void:
	if not hall.visible:
		return
	rattle = maxf(0, rattle - delta)
	gate.position.z = -2.70 + sin(rattle * 72) * rattle * 0.24
	gate.position.y = -2.25 * darkness
	sun.light_energy = lerpf(0.62,0.14,darkness)
	env.ambient_light_energy = lerpf(0.65,0.28,darkness)
	lamps.visible = darkness < 0.42

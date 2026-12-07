extends Node3D
## Standalone terrain-kit example. Instances can leave lighting and camera to their host.

const Kit := preload("res://fortress_demo/fortress_kit.gd")
const FieldMap := preload("res://field_map.gd")
const OVERVIEW := Vector2(-0.5, -1.0)
const DETAIL := Vector2(3.1, -2.2)
const COMBAT := Vector2(1.4, 0.0)
const HERO := Vector2(0.05, 0.8)
const WALK_ROUTE := [Vector2(0, 14), Vector2(0, 6), Vector2(0, -2), Vector2(0, -10), Vector2(0, -14)]
const SIDE_EXITS := [Vector2(-18, 2), Vector2(18, 2)]

@export var preview_camera := true
@export var scene_lighting := true
@export var solid_ruins := true

var camera: Camera3D
var environment: Environment
var atmosphere: WorldEnvironment
var sun: DirectionalLight3D
var missing: Array[String] = []
var counts := {}
var blocked: Array[Rect2] = []
var kit := Kit.new()
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 960407
	_ground()
	_ruins()
	_relics()
	if scene_lighting:
		light(self)
	camera = Camera3D.new()
	add_child(camera)
	frame(OVERVIEW, 21.0)
	camera.current = preview_camera


static func point(at: Vector2, height := 0.0) -> Vector3:
	return Vector3(at.x, height, at.y)


func frame(at: Vector2, height := FieldMap.BASE_ORTHO_HEIGHT) -> void:
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.size = height
	camera.far = 160.0
	var focus := to_global(point(at, FieldMap.FOCUS_HEIGHT))
	camera.global_position = focus + FieldMap.CAMERA_OFFSET
	camera.look_at(focus)


func light(parent: Node3D) -> void:
	atmosphere = WorldEnvironment.new()
	environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("#493844")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#414E6A")
	environment.ambient_light_energy = 0.79
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_light_color = Color("#654447")
	environment.fog_density = 0.15
	environment.fog_depth_begin = 25.0
	environment.fog_depth_end = 54.0
	atmosphere.environment = environment
	parent.add_child(atmosphere)
	sun = DirectionalLight3D.new()
	sun.light_color = Color("#C9694A")
	sun.light_energy = 1.80
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 62.0
	sun.shadow_bias = 0.025
	sun.shadow_normal_bias = 0.65
	sun.shadow_blur = 1.65
	parent.add_child(sun)
	var from_upper_left := -FieldMap.ACROSS_N * 0.78 - FieldMap.DOWN_N * 0.64 + Vector3.UP * 0.46
	sun.look_at_from_position(parent.to_global(from_upper_left), parent.global_position)


func is_walkable(at: Vector2) -> bool:
	for wall in blocked:
		if wall.has_point(at):
			return false
	return true


func _place(id: String, at: Vector2, turn := 0, height := 0.0, number := 1) -> Node3D:
	var piece := kit.build(id, number)
	if piece == null:
		missing.append(id)
		return null
	add_child(piece)
	piece.name = id
	piece.position = point(at, height)
	piece.rotation.y = float(turn) * PI * 0.5
	counts[id] = int(counts.get(id, 0)) + 1
	return piece


func _block(at: Vector2, size: Vector2, turn := 0) -> void:
	var footprint := size if turn % 2 == 0 else Vector2(size.y, size.x)
	blocked.append(Rect2(at - footprint * 0.5, footprint))
	if not solid_ruins:
		return
	var body := StaticBody3D.new()
	body.position = point(at, 0.9)
	var shape := BoxShape3D.new()
	shape.size = Vector3(footprint.x, 1.8, footprint.y)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	add_child(body)


func _wall(id: String, at: Vector2, turn := 0) -> void:
	_place(id, at, turn)
	_block(at, Vector2(3.8, 0.88), turn)


func _column(id: String, at: Vector2, solid := true) -> void:
	_place(id, at, _rng.randi_range(0, 3))
	if solid:
		_block(at, Vector2(1.04, 1.04))


func _ground() -> void:
	var bed := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(220, 220)
	bed.mesh = plane
	bed.material_override = kit.finish(Kit.Soil, 0.10, 0.0, null, false, false, true)
	bed.position.y = -0.074
	add_child(bed)
	for z in range(-6, 6):
		for x in range(-6, 7):
			var at := Vector2(x * Kit.Module + 2.0, z * Kit.Module)
			var lane := absf(at.x) <= 2.0 and absf(at.y) <= 20.0
			var courtyard := (at / Vector2(16.0, 10.5)).length() < 1.0
			if lane or courtyard:
				var stone: String = ["stone_moss", "stone_worn", "stone_damp"][_rng.randi_range(0, 2)]
				_place(stone, at, _rng.randi_range(0, 3), -0.02)
			elif (at / Vector2(23.0, 20.0)).length() < 1.1:
				var soil := "earth_rocky" if _rng.randf() > 0.61 else "earth"
				# Bury the square base. Only embedded grit and rock silhouettes break the soil surface.
				_place(soil, at, _rng.randi_range(0, 3), -0.16)
	for at in [Vector2(-14.2, 2.3), Vector2(-9.1, 7.4), Vector2(-9.4, -7.5), Vector2(10.6, -6.2),
		Vector2(14.4, -2.3), Vector2(14.2, 3.2), Vector2(10.2, 7.4), Vector2(2.4, -14.1),
		Vector2(-2.3, -14.5), Vector2(-4.0, 10.5), Vector2(2.2, 15.9), Vector2(-2.6, 14.4)]:
		_place("road_crack_a" if _rng.randf() > 0.5 else "road_crack_b", at, _rng.randi_range(0, 3), -0.015)
	for i in 13:
		var at := Vector2(_rng.randf_range(-16.0, 17.0), _rng.randf_range(-15.0, 13.0))
		if at.distance_to(HERO) > 3.2 and absf(at.x) > 2.8:
			_place("road_crack_a" if i % 2 == 0 else "road_crack_b", at, i % 4, 0.035)
	_place("road_steps", Vector2(0, -11), 2, -0.14)
	_place("road_crack_b", Vector2(-1.4, -6.1), 1, 0.036)
	_place("road_crack_a", Vector2(1.6, 5.3), 2, 0.036)
	# Isolated fragments dissolve the grid along the exposed soil boundary.
	for at in [Vector2(-14.3, 5.7), Vector2(-10.8, 9.4), Vector2(-8.5, -10.4),
		Vector2(8.8, -10.5), Vector2(13.2, 6.4), Vector2(5.2, 10.5), Vector2(4.3, 15.6)]:
		var fragment := _place("road_crack_b", at, _rng.randi_range(0, 3), -0.068)
		if fragment != null:
			fragment.scale = Vector3(0.78, 0.88, 0.74)


func _ruins() -> void:
	_wall("wall_high", Vector2(-10, -6), 0)
	_wall("wall_collapsed", Vector2(-6, -6), 2)
	_wall("wall_low", Vector2(7, -7), 0)
	_wall("wall_high", Vector2(11, -7), 0)
	_wall("wall_broken_end", Vector2(15, -7), 2)
	_wall("wall_low", Vector2(-12, -8), 1)
	_wall("wall_collapsed", Vector2(-12, -12), 1)
	_wall("wall_broken_end", Vector2(12, 6), 1)
	_wall("wall_collapsed", Vector2(-13.2, 8), 0)
	_wall("wall_low", Vector2(-16, -1), 1)
	_wall("wall_high", Vector2(14, -11), 1)
	_place("wall_corner", Vector2(12.8, -7.2), 3)
	_block(Vector2(12.8, -7.2), Vector2(1.75, 1.75))
	_place("wall_corner", Vector2(-12.8, -6.8), 0)
	_block(Vector2(-12.8, -6.8), Vector2(1.75, 1.75))
	_column("column", Vector2(-4.3, -6.1))
	_column("column_moss", Vector2(4.4, -6.1))
	_column("column_broken", Vector2(-6.0, -2.8))
	_column("column_stump", Vector2(6.5, -1.1))
	_column("column", Vector2(-10.6, 5.8))
	_column("column_moss", Vector2(10.8, 5.1))
	_column("column_broken", Vector2(7.4, 6.6))
	_column("column", Vector2(8, -11.8))
	_column("column_moss", Vector2(-7.2, -13.0))
	_column("column_stump", Vector2(3.8, -11.7))
	var fallen := _place("column", Vector2(8.9, 7.4), 0, 0.21)
	if fallen:
		fallen.rotation.z = PI * 0.5
	for at in [Vector2(5.7, -5.6), Vector2(-5.7, -5.1), Vector2(12, 6.6),
		Vector2(-11.7, -6.8), Vector2(-9.3, 6.4), Vector2(9.8, -11.8)]:
		_place("rubble", at, _rng.randi_range(0, 3))
	for at in [Vector2(-7.6, -3.1), Vector2(-3.3, -7.3), Vector2(6.5, -4.3),
		Vector2(-6.4, 4.8), Vector2(-12.6, 6.2), Vector2(8.9, 7.9),
		Vector2(12.8, -9.0), Vector2(-10.6, -11.3), Vector2(14.3, 1.8),
		Vector2(-11.1, 10.4), Vector2(4.5, -10), Vector2(3, 4.1)]:
		_place("rubble_scatter", at, _rng.randi_range(0, 3))


func _relics() -> void:
	_place("plate", Vector2(3.2, -2.7), 1)
	_place("plate_broken", Vector2(3.2, -4.7), 2)
	_place("grate", Vector2(5.2, -2.7), 1, 0.078)
	_place("plate", Vector2(-2.7, -7.4), 0)
	_place("plate_broken", Vector2(-4.7, -7.4), 3)
	_place("plate_broken", Vector2(-6, 5.6), 0)
	_place("plate", Vector2(5.6, 6.1), 1)
	_place("conduit", Vector2(5.8, -4.3), 2)
	_place("conduit", Vector2(-3.3, -7.2), 0)
	_place("number_floor", Vector2(3.65, -2.57), 0, 0.106, 1)
	var wall_plate := _place("number_wall", Vector2(7.22, -6.45), 0, 1.03, 2)
	if wall_plate:
		wall_plate.rotation.x = PI * 0.5
	_place("number_floor", Vector2(-2.67, -6.84), 0, 0.106, 3)

extends Control
## An isolated viewport reuses the project's hero, creature art and hit feedback.

const Actors := preload("res://actors.gd")
const EnemyArt := preload("res://enemy_art.gd")
const HeroMotion := preload("res://art/hero_motion.gd")
const HitNumbers := preload("res://hit_pop.gd")
const Waves := preload("res://waves.gd")
const FieldMap := preload("res://field_map.gd")
const Arena := preload("res://mb/test_arena_adapter.gd")
const Slice := preload("res://mb/mb_c17_loadout.gd")
const SANS := preload("res://art/sans.ttf")
const GOLD := Color("#f7d28a")
const MINT := Color("#99e2bc")

var adapter: Arena
var camera := Camera3D.new()
var hero := Node3D.new()
var motion := HeroMotion.new()
var numbers := HitNumbers.new()
var overlay := Control.new()
var models := {}
var facing := Vector2.RIGHT
var moving := false
var slash_age := 0.0
var slash_duration := 0.0
var ground := Node3D.new()


func _ready() -> void:
	clip_contents = true
	mouse_default_cursor_shape = CURSOR_CROSS
	var container := SubViewportContainer.new()
	container.mouse_filter = MOUSE_FILTER_IGNORE
	container.stretch = true
	add_child(container)
	container.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	container.add_child(viewport)
	viewport.add_child(ground)
	ground.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	set_wide(false)
	camera.position = FieldMap.CAMERA_OFFSET
	camera.look_at(Vector3.ZERO)

	var sky := WorldEnvironment.new()
	sky.environment = Environment.new()
	sky.environment.background_mode = Environment.BG_COLOR
	sky.environment.background_color = Color("#334635")
	sky.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	sky.environment.ambient_light_color = Color("#d3eecc")
	sky.environment.ambient_light_energy = 0.72
	ground.add_child(sky)
	var sun := DirectionalLight3D.new()
	ground.add_child(sun)
	sun.rotation_degrees = Vector3(-52, -28, 0)
	sun.light_color = Color("#ffdfac")
	sun.light_energy = 1.1
	_build_ground()

	ground.add_child(hero)
	var figure := Actors.hero()
	hero.add_child(figure)
	motion.bind_figure(figure)
	add_child(overlay)
	overlay.mouse_filter = MOUSE_FILTER_IGNORE
	overlay.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	overlay.draw.connect(_draw_arena_overlay)
	numbers.camera = camera
	numbers.process_mode = PROCESS_MODE_INHERIT
	add_child(numbers)
	numbers.set_anchors_and_offsets_preset(PRESET_FULL_RECT)


func bind(source: Arena) -> void:
	adapter = source
	adapter.attack_started.connect(_attack)
	adapter.recorded.connect(_record)
	adapter.basic_contact.connect(_basic_contact)
	adapter.compiled_started.connect(_compiled_attack)


func set_wide(wide: bool) -> void:
	camera.size = float(Waves.rules.day_clock.camera_wide_height if wide else Waves.rules.day_clock.camera_height)


func reset() -> void:
	for model: Node3D in models.values():
		model.queue_free()
	models.clear()
	numbers.clear()
	facing = Vector2.RIGHT
	slash_age = 0.0
	equip_weapon()
	for id: int in adapter.enemies:
		var model := _dummy() if adapter.scenario == "dummy" else EnemyArt.figure("horn_boar")
		ground.add_child(model)
		models[id] = model
	_sync()


func equip_weapon() -> void:
	motion.weapon.equip_family(adapter.weapon_id, motion.player)
	Slice.bind_motion(motion.player)
	motion.cancel_strike(false)


func _build_ground() -> void:
	_shape(BoxMesh.new(), Vector3(0, -0.23, 0), Vector3(28, 0.35, 18), Color("#243b37"))
	_disc(10.1, 0.15, Vector3(0, -0.075, 0), Color("#3c5550"), Vector3(1, 1, 0.62))
	_disc(9.6, 0.15, Vector3(0, -0.065, 0), Color("#435b4d"), Vector3(1, 1, 0.61))
	_disc(8.95, 0.13, Vector3(0, -0.045, 0), Color("#526752"), Vector3(1, 1, 0.57))

	for i in 32:
		var angle := TAU * i / 32.0
		var pos := Vector3(cos(angle) * 9.9, 0.02, sin(angle) * 6.05)
		var stone := _shape(BoxMesh.new(), pos, Vector3(0.55, 0.15, 0.36), Color("#688279"))
		stone.rotation.y = -angle - PI / 2.0
	for side: float in [-1.0, 1.0]:
		for x: float in [-7.5, -4.0, 0.0, 4.0, 7.5]:
			var z := side * sqrt(1.0 - pow(x / 10.0, 2.0)) * 6.4
			var base := Vector3(x, 0.05, z)
			_shape(BoxMesh.new(), base, Vector3(0.72, 0.12, 0.72), Color("#526864"))
			_shape(BoxMesh.new(), base + Vector3.UP * 0.46, Vector3(0.36, 0.85, 0.36), Color("#71897f"))
			_disc(0.29, 0.15, base + Vector3.UP * 0.93, Color("#9ca482"))


func _shape(mesh: Mesh, pos: Vector3, dimensions: Vector3, ink: Color, parent: Node3D = null) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	var paint := StandardMaterial3D.new()
	paint.albedo_color = ink
	paint.roughness = 1.0
	node.material_override = paint
	(ground if parent == null else parent).add_child(node)
	node.position = pos
	node.scale = dimensions
	return node


func _disc(radius: float, height: float, pos: Vector3, ink: Color, dimensions := Vector3.ONE) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	_shape(mesh, pos, dimensions, ink)


func _dummy() -> Node3D:
	var model := Node3D.new()
	_shape(BoxMesh.new(), Vector3(0, 0.11, 0), Vector3(1.22, 0.22, 0.94), Color("#5c5040"), model)
	_shape(BoxMesh.new(), Vector3(0, 1.03, 0), Vector3(0.25, 2.05, 0.25), Color("#8b603f"), model)
	_shape(BoxMesh.new(), Vector3(0, 1.56, 0), Vector3(1.4, 0.23, 0.23), Color("#b78e60"), model)
	var head := SphereMesh.new()
	head.radial_segments = 16
	head.rings = 8
	_shape(head, Vector3(0, 2.12, 0), Vector3(0.59, 0.62, 0.6), Color("#d6b16b"), model)
	var shield := CylinderMesh.new()
	shield.top_radius = 0.44
	shield.bottom_radius = 0.44
	shield.height = 0.15
	var plate := _shape(shield, Vector3(0, 1.22, 0.21), Vector3.ONE, Color("#c78646"), model)
	plate.rotation.x = PI / 2.0
	return model


func _process(delta: float) -> void:
	if not is_visible_in_tree() or adapter == null or adapter.battle == null:
		return
	slash_age = maxf(0, slash_age - delta)
	_sync()


func step_motion() -> void:
	motion.step(Arena.DT, moving and slash_age == 0.0)


func _world(point: Vector2, height := 0.0) -> Vector3:
	return Vector3(point.x, height, point.y)


func _sync() -> void:
	hero.position = _world(adapter.battle.actors[Arena.HERO].position)
	hero.rotation.y = facing.angle_to(Vector2.DOWN)
	camera.position = hero.position + FieldMap.CAMERA_OFFSET + Vector3.UP * FieldMap.FOCUS_HEIGHT
	for id: int in models:
		var actor: Dictionary = adapter.battle.actors[id]
		var model: Node3D = models[id]
		model.position = _world(actor.position)
		model.visible = actor.hp > 0.0
		if adapter.scenario == "pack":
			var direction := hero.position - model.position
			if direction.length_squared() > 0.01:
				model.rotation.y = atan2(direction.x, direction.z)
	overlay.queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		pick_at(event.position)
		accept_event()


func pick_at(point: Vector2) -> bool:
	if adapter == null:
		return false
	var nearest := 0
	var distance := 49.0
	for id: int in adapter.enemies:
		if adapter.battle.actors[id].hp <= 0.0:
			continue
		var center := camera.unproject_position(_world(adapter.battle.actors[id].position, 0.85))
		var gap := center.distance_to(point)
		if gap < distance:
			distance = gap
			nearest = id
	if nearest == 0:
		return false
	adapter.select(nearest)
	return true


func _attack(_action: String) -> void:
	var origin: Vector2 = adapter.battle.actors[Arena.HERO].position
	var aim: Vector2 = adapter.battle.actors[adapter.target_id].position
	facing = (aim - origin).normalized()
	motion.strike(adapter.chain, adapter.action_row)


func _basic_contact(row: Dictionary) -> void:
	if row.get("show_cut", true):
		slash_duration = float(row.duration)
		slash_age = slash_duration


func _compiled_attack(spec: Dictionary, aim: Dictionary, windup: int, recovery: int) -> void:
	if motion.player == null or not motion.player.has_animation(spec.action.clip):
		return
	facing = aim.direction
	var marker: float = spec.action.marker
	var end: float = spec.action.get("clip_end", motion.player.get_animation(spec.action.clip).length)
	motion.strike(1, {"clip": spec.action.clip, "windup": windup / float(Arena.HZ), "duration": 0.0,
		"recovery": (windup + recovery) / float(Arena.HZ), "clip_times": [0.0, marker, marker, end], "commit_sec": 0})


func _record(event: Dictionary) -> void:
	if event.kind != "damage":
		return
	var where: Vector2 = adapter.battle.actors[event.target].position
	var model: Node3D = hero if event.target == Arena.HERO else models[event.target]
	numbers.show_hit(_world(where), event.amount, false, 1.6, model)


func _ring(center: Vector2, radius: float, ink: Color, width: float) -> void:
	var points := PackedVector2Array()
	for i in 65:
		var pos := center + Vector2.from_angle(TAU * i / 64.0) * radius
		points.append(camera.unproject_position(_world(pos, 0.025)))
	overlay.draw_polyline(points, ink, width, true)


func _draw_arena_overlay() -> void:
	if adapter == null or adapter.battle == null:
		return
	var player: Dictionary = adapter.battle.actors[Arena.HERO]
	_ring(player.position, 0.77, MINT, 2)
	var highlight: int = adapter.target_id
	for id: int in adapter.enemies:
		var actor: Dictionary = adapter.battle.actors[id]
		if actor.hp <= 0.0:
			continue
		if id == highlight:
			_ring(actor.position, 0.9, GOLD, 2)
		var center := camera.unproject_position(_world(actor.position, 2.45 if adapter.scenario == "dummy" else 1.52))
		var bar := Rect2(center - Vector2(23, 5), Vector2(46, 6))
		overlay.draw_rect(bar.grow(1), Color("#142c2d"))
		bar.size.x *= actor.hp / actor.stats.max_hp
		overlay.draw_rect(bar, GOLD if id == highlight else Color("#9ac3a1"))
	for delivery: Dictionary in adapter.compiled_visuals.values():
		if delivery.kind == "field":
			_ring(delivery.position, delivery.radius, MINT, 3)
		else:
			var point := camera.unproject_position(_world(delivery.position, 0.7))
			overlay.draw_circle(point, 5, GOLD, true, -1.0, true)
	if slash_age > 0.0:
		var points := PackedVector2Array()
		var half_arc := deg_to_rad(float(adapter.action_row.arc_deg)) * 0.5
		for i in 19:
			var angle := facing.angle() + lerpf(-half_arc, half_arc, i / 18.0)
			var at: Vector2 = player.position + Vector2.from_angle(angle) * float(adapter.action_row.radius)
			points.append(camera.unproject_position(_world(at, 0.75)))
		overlay.draw_polyline(points, Color(GOLD, slash_age / slash_duration), 4, true)

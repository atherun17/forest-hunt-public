extends Node3D

signal interacted(place: String)

const WorldLabels := preload("res://world_labels.gd")
const Art := preload("res://town_art.gd")
const Landmarks := preload("res://town_landmarks.gd")
const ResidentMotion := preload("res://art/companion_motion.gd")
const Decor := preload("res://town_decor.gd")
const FieldMap := preload("res://field_map.gd")
const ActorOcclusion := preload("res://actor_occlusion.gd")
const TreeOcclusion := preload("res://tree_occlusion.gd")
const OCCLUSION_MS := 100
const COLLISION_MARGIN := 0.001
const RECRUIT_RESIDENCES := {"valen": "guild", "lina": "inn", "kyle": "forge", "sera": "hearth"}

var map: Dictionary = {}
var words
var ground: Node3D
var hero: Node3D
var camera: Camera3D
var night := false
var places: Dictionary = {}
var labels: Dictionary = {}

var _game
var _buildings: Dictionary = {}
var _building_bounds: Dictionary[String, AABB] = {}
var _residents: Dictionary = {}
var _companion_residences: Array = []
var _pick_shapes: Dictionary = {}
var _obstacles: Array = []
var _obstacle_extent := FieldMap.SANCTUARY_RADIUS
var _resident_obstacles: Array = []
var _art_set := ""
const Chronicle := preload("res://ui/chronicle_skin.gd")
var _sign_texture: ImageTexture
var _next_occlusion := 0
var _touch_picks: Dictionary = {}
var _marker: MeshInstance3D
var occlusion_enabled := true
var _actor_ink := ActorOcclusion.new()
var _town_trees := TreeOcclusion.new()
var _companions: Array[Node3D] = []


# The field supplies its existing player, camera, camp and combat state.
func bind_field(game) -> void:
	if _game != null:
		return
	map = Art.read_map()
	if map.is_empty():
		return
	_game = game
	hero = game.hero
	camera = game.camera
	process_mode = Node.PROCESS_MODE_PAUSABLE

	ground = Node3D.new()
	ground.name = "Brent"
	add_child(ground)
	ground.global_transform = game.global_transform * Transform3D(
		Basis(FieldMap.ACROSS_N.normalized(), Vector3.UP, FieldMap.DOWN_N.normalized()),
		FieldMap.camp_world()
	)
	_art_set = str(map.default_art_set)
	if FileAccess.file_exists(map.art_set_file):
		var active := FileAccess.get_file_as_string(map.art_set_file).strip_edges()
		if active.is_valid_filename() and active not in [".", ".."]:
			_art_set = active

	var walnut := Chronicle.WALNUT.get_image()
	walnut.resize(walnut.get_width(), walnut.get_width(), Image.INTERPOLATE_LANCZOS)
	_sign_texture = ImageTexture.create_from_image(walnut)
	for row: Dictionary in map.places:
		places[row.id] = row
		_build_place(row)
	_sync_residents()
	for row: Dictionary in map.decor.houses:
		_build_structure(row)
	Art.river(ground, map.river)
	var decor := Decor.new()
	decor.build(ground, map.decor, game.forest)
	decor.paint_ground(ground, map, game.forest)
	for id: String in TreeOcclusion.SPECIES:
		var tree_batch := ground.get_node_or_null("Decor/Nature_" + id) as MultiMeshInstance3D
		if tree_batch:
			_town_trees.add(tree_batch, decor._foliage[id])
	if DisplayServer.get_name() != "headless":
		_bind_actor_ink()
	var ring := TorusMesh.new()
	ring.inner_radius = 0.34
	ring.outer_radius = 0.40
	ring.rings = 20
	ring.ring_segments = 6
	_marker = Art.mesh(ground, ring, Vector3.ZERO, "ffe0a0")
	_marker.hide()


func start(text_source, arrival: String) -> void:
	if ground == null:
		return
	words = text_source
	for id: String in labels:
		var label: Label3D = labels[id]
		label.text = words.get_text("port.places." + id + ".name")
		var ink: Sprite3D = label.get_node("Backing")
		var bounds := label.font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.font_size)
		ink.scale = Vector3((bounds.x + 48.0) * label.pixel_size, (bounds.y + 20.0) * label.pixel_size, 1)
	if not arrival.is_empty():
		var point: Array = map.arrivals.get(arrival, map.arrivals.hearth)
		var at: Vector3 = _game.to_local(ground.to_global(Vector3(point[0], 0, point[1])))
		hero.position = _game._hero_field_position(at)
		var id := near_id()
		if not id.is_empty():
			var aim := ground.to_global(_target(id)) - hero.global_position
			_game.heading = atan2(aim.x, aim.z)
		camera.h_offset = 0.0
		camera.position = _game.field_camera_target(hero.position)
	refresh_hero_model()


func frame_opening_landmark(id: String, frame: Rect2) -> void:
	var view_basis := camera.global_basis
	var to_view := view_basis.transposed()
	var feet := to_view * hero.global_position
	var bounds := Rect2(Vector2(feet.x, feet.y), Vector2.ZERO)
	# Use the individual mesh bounds so rotation does not inflate the facade into the UI.
	for shape: Array in _pick_shapes[id]:
		var to_town: Transform3D = shape[0].affine_inverse()
		var part: AABB = shape[1]
		for corner in 8:
			var point := to_view * ground.to_global(to_town * part.get_endpoint(corner))
			bounds = bounds.expand(Vector2(point.x, point.y))
	var view := get_viewport().get_visible_rect().size
	var pixels_per_meter := minf(frame.size.x / bounds.size.x, frame.size.y / bounds.size.y)
	var shift := frame.get_center() - view * 0.5
	var center := bounds.get_center() - Vector2(shift.x, -shift.y) / pixels_per_meter
	var depth := (to_view * camera.global_position).z
	camera.size = view.y / pixels_per_meter
	camera.global_position = view_basis * Vector3(center.x, center.y, depth)


func show_motive_keeper(shown: bool) -> Node3D:
	var keeper := _place_resident("hearth", night and not shown)
	_sync_resident_obstacles()
	return keeper


func set_night(value: bool) -> void:
	night = value
	_sync_residents()


func set_active_companions(ids: Array) -> void:
	var residences: Array = []
	for id in ids:
		if RECRUIT_RESIDENCES.has(id):
			residences.append(RECRUIT_RESIDENCES[id])
	if residences != _companion_residences:
		_companion_residences = residences
		_sync_residents()


func _sync_residents() -> void:
	for id: String in _residents:
		_place_resident(id, night)
	_sync_resident_obstacles()


func _place_resident(id: String, inside: bool) -> Node3D:
	var npc := _residents.get(id) as Node3D
	if npc != null:
		var row: Dictionary = places[id]
		var point: Array = row.position if inside else row.npc.position
		npc.position = Vector3(point[0], 0, point[1])
		npc.visible = not inside and id not in _companion_residences
	return npc


func _sync_resident_obstacles() -> void:
	_resident_obstacles.clear()
	for npc: Node3D in _residents.values():
		if npc.visible:
			_resident_obstacles.append([_flat(npc.position), Vector2(0.22, 0.22), 0.0])


# Model selection and binding are owned by game. Synchronize the current
# figure pose without holding a reference to figures replaced during play.
func refresh_hero_model() -> void:
	if _game == null:
		return
	_game.figure.rotation = Vector3(0.0, _game.heading, 0.0)
	_game.figure.position.y = 0.0


func near_id() -> String:
	if ground == null:
		return ""
	var here := _flat(ground.to_local(hero.global_position))
	var best := ""
	var distance := float(map.interaction_radius)
	for id: String in places:
		var candidate := here.distance_to(_flat(_target(id)))
		if id == "hearth" and candidate <= float(map.hearth_radius) or candidate < distance:
			distance = candidate
			best = id
	return best


func snapshot() -> Dictionary:
	var points := {}
	var clicks := {}
	for id: String in places:
		var target := _target(id)
		points[id] = [target.x, target.z]
		var screen := camera.unproject_position(ground.to_global(target))
		clicks[id] = [screen.x, screen.y]
	var here := _flat(ground.to_local(hero.global_position)) if ground != null else Vector2.ZERO
	return {"hero": [here.x, here.y], "near": near_id(), "points": points, "clicks": clicks}


func sign_screen_rect(id: String) -> Rect2:
	var label: Label3D = labels[id]
	var ink: Sprite3D = label.get_node("Backing")
	var pixels_per_unit := get_viewport().get_visible_rect().size.y / camera.size
	var extent := Vector2(ink.scale.x, ink.scale.y) * pixels_per_unit
	return Rect2(camera.unproject_position(label.global_position) - extent * 0.5, extent)


func _target(id: String) -> Vector3:
	if id == "hearth":
		return Vector3(0, 0.95, 0)
	if id.is_empty():
		return Vector3.ZERO
	var point: Array = places[id].npc.position
	return Vector3(point[0], 1.0, point[1])


func _model_path(file: String) -> String:
	return file if file.begins_with("res://") else str(map.art_root) + _art_set + "/" + file


func _build_structure(row: Dictionary) -> void:
	var center := Vector2(row.position[0], row.position[1])
	var building := Node3D.new()
	building.name = row.id
	building.rotation.y = deg_to_rad(float(row.yaw))
	building.position = Vector3(center.x, 0, center.y)
	ground.add_child(building)
	var landmark: bool = row.id in ["inn", "guild"]
	var procedural := landmark or not row.has("model") or not Art.model(
		building, _model_path(row.model), float(row.model_height), Art.ToonKit.INK_PROP)
	if landmark:
		Landmarks.building(building, row)
	elif procedural:
		Art.building(building, row, row.id == "house_2")
	var shapes := Art.mesh_bounds(building, ground)
	_pick_shapes[row.id] = shapes
	var bounds := AABB()
	for i in shapes.size():
		var inv: Transform3D = shapes[i][0]
		var part: AABB = inv.affine_inverse() * shapes[i][1]
		bounds = part if i == 0 else bounds.merge(part)
	_building_bounds[row.id] = bounds
	if procedural:
		Art.batch_pieces(building, 0.55 if landmark else Art.ToonKit.INK_PROP, true)
	elif row.id == "forge":
		Landmarks.paint_forge(building)
	else:
		Art.ToonKit.weather_structure(building)
	_buildings[row.id] = Art.fade_surfaces(building)
	var half := Vector2(row.collision[0], row.collision[1]) * 0.5
	if half.x > 0.0 and half.y > 0.0:
		_obstacles.append([center, half, building.rotation.y])
		_obstacle_extent = maxf(_obstacle_extent, center.length() + half.length())


func _build_place(row: Dictionary) -> void:
	var center := Vector2(row.position[0], row.position[1])
	var id: String = row.id
	if id != "hearth":
		_build_structure(row)

	var npc := Node3D.new()
	npc.name = id + "_access"
	npc.position = Vector3(row.npc.position[0], 0, row.npc.position[1])
	ground.add_child(npc)
	var model_path := _model_path(row.npc.model)
	var height := float(row.npc.get("height", ResidentMotion.BODY_HEIGHT_M))
	if not Art.model(npc, model_path, height):
		Art.person(npc, row.npc.color, height)
		Art.ink_fallback(npc, Art.ToonKit.INK_FIGURE)
	elif row.npc.has("animation") and (row.npc.animation != "idle" or
			ResidentMotion.bind(npc, model_path.get_file().get_basename()) == null):
		var player := npc.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if player and player.has_animation(row.npc.animation):
			player.get_animation(row.npc.animation).loop_mode = Animation.LOOP_LINEAR
			player.play(row.npc.animation)
	_residents[id] = npc

	var label := Label3D.new()
	WorldLabels.track(label)
	label.name = id + "_label"
	label.position = Vector3(center.x, row.label_height, center.y)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font = preload("res://art/sans.ttf")
	label.font_size = 36
	label.pixel_size = 0.0095
	label.modulate = Color("fff0cd")
	label.outline_modulate = Chronicle.INK
	label.outline_size = 4
	label.render_priority = 4
	label.outline_render_priority = 3
	var ink := Sprite3D.new()
	ink.name = "Backing"
	ink.texture = _sign_texture
	ink.pixel_size = 1.0 / _sign_texture.get_width()
	ink.modulate = Color("#e8ddd0")
	ink.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	ink.render_priority = 2
	label.add_child(ink)
	ground.add_child(label)
	labels[id] = label


# Circle versus oriented box in the field plane, with rounded clearance at
# corners. A push removes penetration along the contact normal only.
func push_out(at: Vector3, radius: float) -> Vector3:
	if ground == null:
		return at
	var reach := _obstacle_extent + radius
	if _flat(at - FieldMap.camp_world()).length_squared() > reach * reach:
		return at
	var local := ground.to_local(_game.to_global(at))
	var here := _flat(local)
	var corrected := _push_boxes(here, radius, _obstacles)
	if not _resident_obstacles.is_empty():
		var near_resident := _push_boxes(corrected, radius, _resident_obstacles)
		if not near_resident.is_equal_approx(corrected):
			corrected = _clear_doorway(near_resident, radius)
	if corrected == here:
		return at
	return _game.to_local(ground.to_global(Vector3(corrected.x, local.y, corrected.y)))


# A resident beside a doorway can push an actor back into the facade.
# Pick the nearest free side of the resident, preserving tangential movement.
func _clear_doorway(at: Vector2, radius: float) -> Vector2:
	var wall := _push_boxes(at, radius, _obstacles)
	if wall.is_equal_approx(at):
		return at
	var nearest := wall
	var best := INF
	for resident: Array in _resident_obstacles:
		var center: Vector2 = resident[0]
		var half: Vector2 = resident[1] + Vector2.ONE * (radius + 2.0 * COLLISION_MARGIN)
		var offset := at - center
		if absf(offset.x) > half.x or absf(offset.y) > half.y:
			continue
		for side: Vector2 in [Vector2(-half.x, offset.y), Vector2(half.x, offset.y),
				Vector2(offset.x, -half.y), Vector2(offset.x, half.y)]:
			var candidate := _push_boxes(center + side, radius, _obstacles)
			var travel := at.distance_squared_to(candidate)
			if travel < best and _push_boxes(candidate, radius, _resident_obstacles).is_equal_approx(candidate):
				nearest = candidate
				best = travel
	return nearest


func _push_boxes(here: Vector2, radius: float, boxes: Array) -> Vector2:
	var clearance := maxf(radius, 0.0) + COLLISION_MARGIN
	for box: Array in boxes:
		var center: Vector2 = box[0]
		var half: Vector2 = box[1]
		var yaw: float = box[2]
		var point := (here - center).rotated(yaw)
		if absf(point.x) > half.x + clearance or absf(point.y) > half.y + clearance:
			continue
		var wall := point.clamp(-half, half)
		var offset := point - wall
		var distance_sq := offset.length_squared()
		if distance_sq >= clearance * clearance:
			continue
		if distance_sq > 0.00000001:
			point = wall + offset * (clearance / sqrt(distance_sq))
		elif half.x - absf(point.x) < half.y - absf(point.y):
			point.x = (half.x + clearance) * (-1.0 if point.x < 0.0 else 1.0)
		else:
			point.y = (half.y + clearance) * (-1.0 if point.y < 0.0 else 1.0)
		here = center + point.rotated(-yaw)
	return here


func _flat(point: Vector3) -> Vector2:
	return Vector2(point.x, point.z)


func _physics_process(_delta: float) -> void:
	_update_marker()


func _update_marker() -> void:
	if _marker == null:
		return
	var id := near_id()
	_marker.visible = _can_interact() and not id.is_empty()
	if _marker.visible:
		var point := _target(id)
		_marker.position = Vector3(point.x, 0.04, point.z)
	for key: String in labels:
		labels[key].modulate = Color("ffe0a0") if key == id else Color("fff0cd")


func _can_interact() -> bool:
	if ground == null or not is_visible_in_tree() or get_tree().paused:
		return false
	return _game.mode == _game.Mode.PLAYING and not _game.hero_downed()

func _unhandled_input(event: InputEvent) -> void:
	if not _can_interact():
		return
	if event.is_action_pressed("interact"):
		_interact(near_id())
	elif event is InputEventScreenTouch:
		if event.pressed:
			var id := _pick_at(event.position)
			if not id.is_empty() and id == near_id():
				_touch_picks[event.index] = [id, event.position]
				get_viewport().set_input_as_handled()
		elif _touch_picks.has(event.index):
			var contact: Array = _touch_picks[event.index]
			var start_at: Vector2 = contact[1]
			_touch_picks.erase(event.index)
			get_viewport().set_input_as_handled()
			if not event.canceled and start_at.distance_to(event.position) <= 18.0 and _pick_at(event.position) == contact[0]:
				_interact(contact[0])
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if event.device != InputEvent.DEVICE_ID_EMULATION:
			_click(event.position)


func _interact(id: String) -> void:
	if _can_interact() and not id.is_empty() and id == near_id():
		get_viewport().set_input_as_handled()
		var game = get_parent()
		var audio = game.get("audio") if game != null else null
		if audio != null:
			audio.av.route("village.door")
			if id == "market":
				audio.av.route("village.market")
		interacted.emit(id)


func _click(pixel: Vector2) -> void:
	if not _can_interact():
		return
	var id := _pick_at(pixel)
	if not id.is_empty():
		get_viewport().set_input_as_handled()
		if id == near_id():
			_game.block_combat_input(0.0)
		_interact(id)


func _pick_at(pixel: Vector2) -> String:
	var origin := ground.to_local(camera.project_ray_origin(pixel))
	var end := origin + ground.global_basis.inverse() * camera.project_ray_normal(pixel) * camera.far
	var nearest := INF
	var picked := ""
	for id: String in places:
		var hit := _ray_depth(_pick_shapes.get(id, []), origin, end)
		if id == "hearth":
			hit = _ray_depth(Art.mesh_bounds(_game.camp.nexus_node, ground), origin, end)
		var resident: Node3D = _residents[id]
		if resident.visible:
			hit = minf(hit, _ray_depth(Art.mesh_bounds(resident, ground), origin, end))
		if hit < nearest:
			nearest = hit
			picked = id
	return picked


func _ray_depth(shapes: Array, origin: Vector3, end: Vector3) -> float:
	var nearest := INF
	for shape: Array in shapes:
		var inverse: Transform3D = shape[0]
		var bounds: AABB = shape[1]
		var local_hit = bounds.intersects_segment(inverse * origin, inverse * end)
		if local_hit != null:
			var hit: Vector3 = inverse.affine_inverse() * local_hit
			nearest = minf(nearest, origin.distance_squared_to(hit))
	return nearest


# Candidate selection shares the existing building fade cadence. The shader
# tests actual per-pixel foreground depth, and animation updates every frame.
func update_occlusion(game) -> void:
	if ground == null:
		return
	if not camera.current or not is_visible_in_tree():
		if _actor_ink.holder:
			_actor_ink.update({}, {}, hero)
			game.forest.tree_occlusion.update({}, {})
			_town_trees.update({}, {})
		return
	if _actor_ink.holder:
		_actor_ink.sync_pose()
	var now := Time.get_ticks_msec()
	if now < _next_occlusion:
		return
	_next_occlusion = now + OCCLUSION_MS
	_sample_occlusion(game)


func _sample_occlusion(game) -> void:
	var actors := _visible_actors(game) if _actor_ink.holder else {}
	var sight := {}
	var blockers := {}
	for actor: Node3D in actors if occlusion_enabled else {}:
		var figure: Node3D = actors[actor]
		if not figure.is_visible_in_tree():
			continue
		var rays := ActorOcclusion.rays(camera, actor.global_position, 1.95, 0.45)
		if rays.is_empty():
			continue
		sight[actor] = rays
		blockers[actor] = []
	if _actor_ink.holder:
		_add_borg_blocker(game, sight, blockers)
		game.forest.tree_occlusion.update(sight, blockers)
		_town_trees.update(sight, blockers)

	# Keep the existing building fade for foes, even if no actor requests ink.
	var subjects := PackedVector3Array()
	if hero.is_visible_in_tree():
		_add_subject(subjects, hero.global_position, 1.75, 0.32)
	for foe in game.enemies.nearby(game, game.to_local(ground.global_position), 25.0):
		if is_instance_valid(foe) and foe.hp > 0.0 and not foe.is_queued_for_deletion() and foe.is_visible_in_tree():
			_add_subject(subjects, foe.global_position, clampf(foe.radius * 2.0, 0.8, 3.8), foe.radius * 0.7)

	var rays: Array = []
	for target: Vector3 in subjects:
		var origin := camera.project_ray_origin(camera.unproject_position(target))
		rays.append([ground.to_local(origin), ground.to_local(target)])
	for id: String in _buildings:
		var covered := false
		var bounds: AABB = _building_bounds[id]
		for actor: Node3D in sight:
			for ray: PackedVector3Array in sight[actor]:
				var from := ground.to_local(ray[0])
				var to := ground.to_local(ray[1])
				if bounds.intersects_segment(from, to) != null and _ray_depth(_pick_shapes[id], from, to) < INF:
					blockers[actor].append((ground.global_transform * bounds).grow(0.05))
					covered = true
					break
		for ray: Array in rays:
			if bounds.intersects_segment(ray[0], ray[1]) != null and _ray_depth(_pick_shapes[id], ray[0], ray[1]) < INF:
				covered = true
				break
		Art.set_faded(_buildings[id], covered)
	if _actor_ink.holder:
		_actor_ink.update(actors, blockers, hero)


func _bind_actor_ink() -> void:
	if _actor_ink.holder:
		return
	_actor_ink.holder = Node3D.new()
	_actor_ink.holder.name = "ActorOcclusion"
	add_child(_actor_ink.holder)
	get_tree().node_added.connect(_track_companion)
	for motion in _game.find_children("CompanionMotion", "", true, false):
		_track_companion(motion)


func _track_companion(node: Node) -> void:
	if node is ResidentMotion and _game.is_ancestor_of(node) and not ground.is_ancestor_of(node):
		var actor := node.get_parent() as Node3D
		if actor != null and not _companions.has(actor):
			_companions.append(actor)


func _visible_actors(game) -> Dictionary:
	var actors := {}
	var figure: Node3D = game.figure
	if is_instance_valid(figure):
		actors[hero] = figure
	for i in range(_companions.size() - 1, -1, -1):
		var actor := _companions[i]
		if not is_instance_valid(actor) or not _game.is_ancestor_of(actor):
			_companions.remove_at(i)
			continue
		var motion := actor.get_node_or_null("CompanionMotion") as ResidentMotion
		if motion and not motion.is_down:
			actors[actor] = actor
	return actors


func _add_borg_blocker(game, sight: Dictionary, blockers: Dictionary) -> void:
	if sight.is_empty():
		return
	for core in game.bosses.active:
		if core.id != "borg" or core.hp <= 0.0 or not core.is_visible_in_tree():
			continue
		var visual: Node3D = core.visual
		if not is_instance_valid(visual) or not visual.is_visible_in_tree():
			continue
		var bounds := AABB()
		for mesh: MeshInstance3D in visual.find_children("*", "MeshInstance3D", true, false):
			if mesh.mesh and mesh.is_visible_in_tree():
				var part := mesh.global_transform * mesh.get_aabb()
				bounds = part if not bounds.has_volume() else bounds.merge(part)
		if not bounds.has_volume():
			continue
		bounds = bounds.grow(0.12)
		for actor: Node3D in sight:
			if ActorOcclusion.intersects(bounds, sight[actor]):
				blockers[actor].append(bounds)


func _add_subject(samples: PackedVector3Array, position: Vector3, height: float, half_width: float) -> void:
	var middle := position + Vector3.UP * height * 0.55
	if camera.is_position_in_frustum(middle):
		var shoulder := camera.global_basis.x * half_width
		samples.append(middle)
		samples.append(middle - shoulder)
		samples.append(middle + shoulder)
		samples.append(position + Vector3.UP * height * 0.88)

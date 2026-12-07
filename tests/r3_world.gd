extends SceneTree

# From proto: godot --headless --path . --script ../tests/r3_world.gd
# Passing -- --evidence-dir=ABS also saves native viewport images in a render run.
const Arena := preload("res://game.gd")
const Kit := preload("res://art/toon_kit.gd")
const Paths := preload("town_test_paths.gd")

var game: Arena
var town
var failures: Array[String] = []
var assertions := 0
var events: Array[String] = []
var evidence := ""


func _initialize() -> void:
	run.call_deferred()


func check(condition: bool, message: String) -> void:
	assertions += 1
	print(("PASS " if condition else "FAIL ") + message)
	if not condition:
		failures.append(message)


func here() -> Vector2:
	var at: Vector3 = town.ground.to_local(game.hero.global_position)
	return Vector2(at.x, at.z)


func point(coords: Array) -> Vector2:
	return Vector2(coords[0], coords[1])


func field(at: Vector2) -> Vector3:
	return game.to_local(town.ground.to_global(Vector3(at.x, 0, at.y)))


func pixel(at: Vector2, height: float) -> Vector2:
	return game.camera.unproject_position(town.ground.to_global(Vector3(at.x, height, at.y)))


func move_to(at: Vector2) -> void:
	game.hero.position = field(at)
	game.camera.position = game.field_camera_target(game.hero.position)


func route(goal: Vector2) -> Array[Vector2]:
	# Sample the same combined field collision used by the walking player.
	var start := Vector2i((here() * 2.0).round())
	var pending: Array[Vector2i] = [start]
	var previous := {start: start}
	var index := 0
	while index < pending.size():
		var cell := pending[index]
		index += 1
		var at := Vector2(cell) * 0.5
		if at.distance_to(goal) < 0.9:
			var path: Array[Vector2] = []
			while cell != start:
				path.push_front(Vector2(cell) * 0.5)
				cell = previous[cell]
			return path
		for direction in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next: Vector2i = cell + direction
			var next_at := Vector2(next) * 0.5
			if next_at.length() > 24.0 or previous.has(next):
				continue
			var candidate := field(next_at)
			if game._hero_field_position(candidate).distance_squared_to(candidate) < 0.000001:
				previous[next] = cell
				pending.append(next)
	return []


func walk(path: Array[Vector2]) -> bool:
	for target in path:
		for tick in 22:
			var offset := target - here()
			if offset.length() < 0.10:
				break
			game.touch_controls.axis = offset.normalized()
			game.move_hero(1.0 / 60.0)
		if here().distance_to(target) >= 0.10:
			game.touch_controls.axis = Vector2.ZERO
			return false
	game.touch_controls.axis = Vector2.ZERO
	return true


func key_e(echo := false) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_G
	event.keycode = KEY_G
	event.pressed = true
	event.echo = echo
	root.push_input(event)


func pointer(at: Vector2, touch := false) -> void:
	for down in [true, false]:
		if touch:
			var event := InputEventScreenTouch.new()
			event.index = 7
			event.position = at
			event.pressed = down
			root.push_input(event)
		else:
			var event := InputEventMouseButton.new()
			event.button_index = MOUSE_BUTTON_LEFT
			event.position = at
			event.global_position = at
			event.pressed = down
			root.push_input(event)


func capture(name: String) -> void:
	if evidence.is_empty() or DisplayServer.get_name() == "headless":
		return
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	check(image.get_size() == Vector2i(1280, 720) and image.save_png(evidence.path_join(name)) == OK,
		"1280x720 Compatibility viewport " + name)


func has_town_ink(mount: Node, width: float, painted_width := -1.0) -> bool:
	var surfaces := 0
	for piece: MeshInstance3D in mount.find_children("*", "MeshInstance3D", true, false):
		for surface in piece.mesh.get_surface_count():
			surfaces += 1
			var paint := piece.get_active_material(surface) as ShaderMaterial
			if not paint or paint.shader != Kit.TOON:
				return false
			var ink := paint.next_pass as ShaderMaterial
			if not ink or ink.shader != Kit.OUTLINE:
				return false
			var expected := width
			if painted_width >= 0.0 and paint.get_shader_parameter("use_albedo_texture") == true:
				expected = painted_width
			if not is_equal_approx(ink.get_shader_parameter("outline_px"), expected):
				return false
	return surfaces > 0

func presentation() -> void:
	# Test the authored opaque materials with actors clear of every roof.
	move_to(Vector2(5, 6))
	town._next_occlusion = 0
	town.update_occlusion(game)
	for id: String in town.places:
		if id != "hearth":
			var building := town.ground.get_node(id) as Node3D
			var inked: bool
			match id:
				"inn", "guild":
					inked = has_town_ink(building, 0.55, 0.40)
				"forge":
					inked = has_town_ink(building, 0.45)
				_:
					inked = has_town_ink(building, Kit.INK_PROP)
			check(inked, "Building keeps its assigned outlines " + id)
		check(has_town_ink(town.ground.get_node(id + "_access"), Kit.INK_FIGURE), "Resident keeps figure outlines " + id)
	var original = game.words
	for locale in ["en", "ko"]:
		var words := Arena.VillageText.new(locale)
		town.start(words, "")
		for id: String in town.labels:
			move_to(point(town.places[id].npc.position) + Vector2(0.0, 1.0))
			check(town.labels[id].text == words.get_text("port.places." + id + ".name"), locale + " landmark " + id)
	town.start(original, "guild")


func walking_contacts() -> void:
	var start := Vector2(4, 8)
	for axis: Vector2 in [Vector2.UP, Vector2(1, -1)]:
		move_to(start)
		game.touch_controls.axis = axis
		for tick in 20:
			game.move_hero(1.0 / 60.0)
		var delta := here() - start
		check(delta.distance_to(axis.normalized() * float(game.defaults.move_speed_mps) / 3.0) < 0.002, "Cardinal and diagonal input walk 1.5 metres, measured %s for %s" % [delta, axis])
	var forge: Dictionary = town.places.forge
	var direction := Vector2.DOWN.rotated(-deg_to_rad(float(forge.yaw)))
	var center := point(forge.position)
	move_to(center - direction * 4.0)
	game.touch_controls.axis = direction
	for tick in 80:
		game.move_hero(1.0 / 60.0)
	check(absf(here().distance_to(center) - (float(forge.collision[1]) * 0.5 + Arena.Enemies.HERO_RADIUS)) < 0.01,
		"The walking hero stops against the forge wall")
	var npc := point(forge.npc.position)
	move_to(npc + Vector2(1.5, 0))
	game.touch_controls.axis = Vector2.LEFT
	for tick in 45:
		game.move_hero(1.0 / 60.0)
	check(absf(here().x - npc.x - 0.22 - Arena.Enemies.HERO_RADIUS) < 0.01, "Kyle blocks a walking hero")
	game.touch_controls.axis = Vector2.ZERO
	town.start(game.words, "death")
	check(here().is_equal_approx(point(town.map.arrivals.hearth)), "Death arrival resolves to the physical hearth")
	var prior := events.size()
	pointer(point(town.snapshot().clicks.guild))
	check(events.size() == prior, "Remote click cannot open the guild")
	town.start(game.words, "unknown")
	check(here().is_equal_approx(point(town.map.arrivals.hearth)), "An unknown arrival falls back to the Wardstone")
	town.start(game.words, "guild")


func layout() -> void:
	check(town.hero == game.hero and town.camera == game.camera and game.camera.current,
		"town retains the one field hero and active game camera")
	check(town.ground.global_position.is_equal_approx(game.camp.global_position)
		and town.ground.get_node_or_null("hearth") == null, "five facilities share the existing camp hearth")
	check(town.places.size() == 5 and not town.map.arrivals.has("docks"), "five facilities and no landing arrival")
	check(town.find_children("*", "Camera3D", true, false).is_empty()
		and town.find_children("*", "Light3D", true, false).is_empty()
		and town.find_children("*", "StaticBody3D", true, false).is_empty(), "town adds only field art and analytic obstacles")
	check(town.near_id() == "guild" and here().is_equal_approx(point(town.map.arrivals.guild)), "guild arrival positions actual hero by Valen")
	var valen := town.ground.get_node("guild_access").find_child("AnimationPlayer", true, false) as AnimationPlayer
	check(valen != null and valen.current_animation == &"idle", "existing Valen GLB retains idle")
	for id: String in town.places:
		var row: Dictionary = town.places[id]
		var at := point(row.position)
		check(at.length() < 18.0, "facility inside sanctuary " + id)
		if id == "hearth":
			continue
		var half_size := point(row.collision) * 0.5
		for corner in [Vector2(-1,-1), Vector2(-1,1), Vector2(1,-1), Vector2(1,1)]:
			var bounds_corner: Vector2 = at + (corner * half_size).rotated(-deg_to_rad(float(row.yaw)))
			check(bounds_corner.length() < 18.0, "walk collider corner stays inside " + id)
	var guild := point(town.places.guild.position)
	check(guild.is_equal_approx(Vector2(13.2, 3.0)), "guild stands on the east street below the raid lane")
	for radius in [0.35, 1.2]:
		for mode in [false, true]:
			town.set_night(mode)
			check(game.camp.sanctuary_ring.is_visible_in_tree() and game.camp.get_node("SanctuaryRunes").is_visible_in_tree(), "ring and stones visible day and night")
			for id in ["market", "forge", "guild", "inn"]:
				var center := field(point(town.places[id].position))
				var pushed: Vector3 = town.push_out(center + Vector3.UP * 0.2, radius)
				check(pushed.distance_to(center) > radius and is_equal_approx(pushed.y, 0.2)
					and pushed.distance_to(town.push_out(pushed, radius)) < 0.0001, "stable push-out %s radius=%s night=%s" % [id, radius, mode])
			var lane_clear := true
			for step in range(1, 20):
				var lane := field(Vector2(step, -step * 0.67))
				lane_clear = lane_clear and town.push_out(lane, radius).is_equal_approx(lane)
			check(lane_clear, "NE lane stays open radius=%s night=%s" % [radius, mode])
	town.set_night(false)


func assert_clear(at: Vector2, radius: float, item: String) -> void:
	var gate := Arena.FieldMap.RAID_GATE
	var closest := Geometry2D.get_closest_point_to_segment(at, Vector2.ZERO, gate)
	check(at.distance_to(closest) >= float(town.map.ground.raid_road_half_width) + radius,
		item + " clears the northeast raid road")
	for tower in Arena.FieldMap.WATCHTOWERS:
		check(at.distance_to(tower) >= Arena.FieldMap.TOWER_COLLIDER_RADIUS + 1.0 + radius,
			item + " leaves walking room around tower " + str(tower))


func settlement_clearances() -> void:
	var decor: Dictionary = town.map.decor
	var buildings: Array = town.map.places.duplicate()
	buildings.append_array(decor.houses)
	for row: Dictionary in buildings:
		if row.id == "hearth":
			continue
		var center := point(row.position)
		var half_size := point(row.collision) * 0.5
		# Check the perimeter of rotated buildings, not just their origins.
		for side in [-1.0, 1.0]:
			for i in 9:
				var t := i * 0.25 - 1.0
				for unit: Vector2 in [Vector2(side, t), Vector2(t, side)]:
					assert_clear(center + (unit * half_size).rotated(-deg_to_rad(float(row.yaw))), 0.0, row.id)
	for house in decor.houses:
		var inset := point(house.collision) * 0.5 - Vector2.ONE * 0.05
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				var corner := field(point(house.position) + (inset * Vector2(sx, sy)).rotated(-deg_to_rad(float(house.yaw))))
				var pushed: Vector3 = town.push_out(corner, 0.36)
				check(corner.distance_to(pushed) > 0.35 and Arena.FieldMap.push_out_town(game, corner, 0.36).is_equal_approx(pushed), "enemy collision at " + str(house.id))
		var building_at := field(point(house.position))
		check(town.push_out(building_at, 0.35).distance_to(building_at) > 1.0, "solid house " + str(house.id))
	for entry in decor.trees:
		assert_clear(point(entry.at), 1.0, entry.id)
	for entry in decor.crates:
		assert_clear(point(entry.at), float(entry.size) * 0.71, "crate")
	for entry in decor.flowers:
		assert_clear(point(entry.at), 0.4, "wildflowers")
	for group in ["lamps", "barrels", "bushes"]:
		for coords in decor[group]:
			assert_clear(point(coords), 0.3 if group != "bushes" else 0.65, group)
	assert_clear(point(decor.well), 1.0, "well")
	for fence in decor.fences:
		for i in 11:
			assert_clear(point(fence[0]).lerp(point(fence[1]), i * 0.1), 0.08, "fence")
	for polygon in [decor.field.polygon, decor.flower_beds[0].polygon, decor.flower_beds[1].polygon]:
		for vertex in polygon:
			assert_clear(point(vertex), 0.0, "planting bed")
	for x in [decor.footbridge.x_from, decor.footbridge.x_to]:
		assert_clear(Vector2(x, decor.footbridge.y), 1.0, "footbridge")


func visit_facilities() -> void:
	move_to(Vector2(4, 8))
	var arrival := here()
	Input.action_press("east")
	for tick in 12:
		game.move_hero(1.0 / 60.0)
	Input.action_release("east")
	check(here().x > arrival.x + 0.65 and absf(here().y - arrival.y) < 0.001, "keyboard action drives the shared hero screen-right")
	town.start(game.words, "guild")
	await capture("town-guild-day.png")
	for id in ["inn", "market", "hearth", "forge", "guild"]:
		var goal := Vector2.ZERO if id == "hearth" else point(town.places[id].npc.position)
		var path := route(point(town.map.arrivals.hearth).normalized() * 2.35 if id == "hearth" else goal)
		var arrived := await walk(path) if not path.is_empty() else false
		check(arrived and town.near_id() == id, "walk across field into range of " + id)
		var count := events.size()
		var snap: Dictionary = town.snapshot()
		check(point(snap.points[id]).is_equal_approx(goal) and point(snap.hero).is_equal_approx(here()),
			"snapshot is in camp-relative metres for " + id)
		key_e(true)
		check(events.size() == count, "E echo is ignored for " + id)
		key_e()
		check(events.size() == count + 1 and game.visiting == id, "E opens " + id)
		game.close_visit()
		count = events.size()
		pointer(point(snap.clicks[id]))
		check(events.size() == count + 1 and game.visiting == id, "physical mouse opens " + id)
		game.close_visit()
		count = events.size()
		pointer(point(snap.clicks[id]), true)
		check(events.size() == count + 1 and game.visiting == id, "native touch opens " + id)
		game.close_visit()
		if id == "hearth":
			await capture("town-hearth-day.png")
		var row: Dictionary = town.places[id]
		var peak := float(row.get("model_height", 2.65))
		for height in [1.5, peak * 0.85]:
			var surface := pixel(point(row.position), height)
			count = events.size()
			pointer(surface)
			check(events.size() == count + 1 and game.visiting == id, "Physical structure responds at height %s for %s" % [height, id])
			game.close_visit()
		var before := here()
		game.touch_controls.axis = Vector2.RIGHT
		paused = true
		for tick in 2:
			await physics_frame
		count = events.size()
		key_e()
		pointer(point(snap.clicks[id]), true)
		check(here().is_equal_approx(before) and events.size() == count, "village modal locks walking and input for " + id)
		paused = false
		game.touch_controls.axis = Vector2.ZERO


func blocked_pick() -> void:
	move_to(point(town.places.market.npc.position) + Vector2(0.7, 0.6))
	var market := point(town.places.market.position)
	var target := pixel(market, 1.5)
	check(town.near_id() == "market" and town._pick_at(target) == "market", "market is visible from its entrance")
	# Overlay a foreground pick volume on the same real camera ray for this test.
	var saved: Array = town._pick_shapes.inn
	var origin: Vector3 = town.ground.to_local(game.camera.project_ray_origin(target))
	var surface := Vector3(market.x, 1.5, market.y)
	var front := surface + (origin - surface).normalized() * 5.0
	town._pick_shapes.inn = [[Transform3D.IDENTITY, AABB(front - Vector3.ONE, Vector3.ONE * 2.0)]]
	check(town._pick_at(target) == "inn", "nearer surface owns the projected hit")
	var count := events.size()
	pointer(target)
	pointer(target, true)
	check(events.size() == count and game.visiting.is_empty(), "mouse and touch cannot open a facility through another roof")
	town._pick_shapes.inn = saved


func plaza_routes() -> void:
	var goals := {}
	for id: String in town.places:
		goals[id] = point(town.map.arrivals.hearth) if id == "hearth" else point(town.places[id].npc.position)
	for direction: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		goals[str(direction)] = direction * 21.0
	for label: String in goals:
		town.start(game.words, "hearth")
		var goal: Vector2 = goals[label]
		if here().distance_to(goal) > 1.3:
			var path := route(goal)
			for target in path:
				for tick in 22:
					var delta := target - here()
					if delta.length() < 0.10:
						break
					game.touch_controls.axis = delta.normalized()
					game.move_hero(1.0 / 60.0)
			game.touch_controls.axis = Vector2.ZERO
		check(here().distance_to(goal) < 1.4, "walk from plaza to " + label)
	town.start(game.words, "docks")
	check( here().is_equal_approx(point(town.map.arrivals.hearth)), "retired arrival resolves to Wardstone")
	town.start(game.words, "guild")



func field_hearth() -> void:
	town.start(game.words, "hearth")
	check(town.near_id() == "hearth" and here().is_equal_approx(point(town.map.arrivals.hearth)), "hearth arrival puts real hero in range")
	town.start(game.words, "")
	check(here().is_equal_approx(point(town.map.arrivals.hearth)), "empty arrival retains position")
	game.set_physics_process(false)
	check(town.near_id() == "hearth", "Wardstone stays in range while the game runs")
	town.set_night(true)
	for id: String in town.places:
		check(not town.ground.get_node(id + "_access").visible and town.labels[id].visible,
			"Resident goes indoors and the sign stays visible at night: " + id)
	var hearth := point(town.snapshot().clicks.hearth)
	key_e()
	check(game.visiting == "hearth" and paused, "Ordinary E opens the wardstone at night")
	game.close_visit()
	pointer(hearth, true)
	check(game.visiting == "hearth" and paused, "Native touch opens the wardstone at night")
	game.close_visit()
	pointer(hearth)
	check(game.visiting == "hearth" and paused, "Physical mouse opens the wardstone at night")
	game.close_visit()
	move_to(point(town.map.arrivals.guild))
	key_e()
	check(town.near_id() == "guild" and game.visiting == "guild" and paused, "The guild also opens at night")
	game.close_visit()
	town.set_night(false)


func occlusion() -> void:
	var forge := point(town.places.forge.position)
	var behind := forge - Vector2(0, 2.0)
	move_to(behind)
	var mesh: MeshInstance3D = town.ground.get_node("forge").find_children("*", "MeshInstance3D", true, false)[0]
	town._next_occlusion = 0
	town.update_occlusion(game)
	var faded := mesh.get_active_material(0) as ShaderMaterial
	check(faded.shader != town.Art.ToonKit.TOON and faded.next_pass == null, "front building uses Compatibility fade for hero")
	await capture("town-fade-hero.png")
	town._next_occlusion = 0
	town.update_occlusion(game)
	move_to(point(town.map.arrivals.hearth))
	town.update_occlusion(game)
	check(mesh.get_active_material(0) == faded, "occlusion updates are throttled")
	town._next_occlusion = 0
	town.update_occlusion(game)
	check((mesh.get_active_material(0) as ShaderMaterial).shader == town.Art.ToonKit.TOON, "building restores opaque toon after hero leaves")

	# Put an actual indexed field foe on the camera ray, then kill it without
	# relocating it. A corpse must not keep the building faded.
	move_to(behind - Vector2(3.0, 0.0))
	var foe: Node3D = game.enemies._spawn(game, "charging_stag", false, field(behind))
	town._next_occlusion = 0
	town.update_occlusion(game)
	check(mesh.get_active_material(0) == faded, "living field enemy fades a foreground building")
	await capture("town-fade-enemy.png")
	foe.hp = 0.0
	town._next_occlusion = 0
	town.update_occlusion(game)
	check(mesh.get_active_material(0) != faded, "dead enemy does not fade the building")


func run() -> void:
	evidence = Paths.artifact_dir("").trim_suffix("/")
	var scratch := Paths.create("r3-world")
	root.size = Vector2i(1280, 720)
	root.content_scale_size = root.size
	game = Arena.new()
	game.profile = Arena.Profile.new(scratch + "save.json")
	game.audio.playback_enabled = false
	root.add_child(game)
	game.set_physics_process(false)
	town = game.town
	town.interacted.connect(func(id: String): events.append(id))
	await physics_frame
	layout()
	plaza_routes()
	settlement_clearances()
	presentation()
	walking_contacts()
	await visit_facilities()
	blocked_pick()
	field_hearth()
	await occlusion()
	town.start(game.words, "hearth")
	check(town.hero == game.hero and town.camera == game.camera and town.near_id() == "hearth", "return uses same field camera and hero")
	if not evidence.is_empty():
		var report := FileAccess.open(evidence.path_join("native-world-result.json"), FileAccess.WRITE)
		report.store_string(JSON.stringify({"assertions": assertions, "failures": failures,
			"engine": Engine.get_version_info().string, "display": DisplayServer.get_name()}, "  "))
	game.free()
	Paths.clear(scratch)
	print("R3_WORLD assertions=%d failures=%d" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

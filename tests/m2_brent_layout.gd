extends SceneTree

const Game := preload("res://game.gd")
const Map := preload("res://field_map.gd")
const Regions := preload("res://story_regions.gd")
const Radar := preload("res://minimap.gd")
const Enemies := preload("res://enemies.gd")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")
const Waves := preload("res://waves.gd")

var checks := 0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func layout(game: Game) -> void:
	var camp = game.camp
	check(Map.camp_world() == Vector3.ZERO and camp.position == Vector3.ZERO, "Hearth occupies the shared town origin")
	check(Map.BOUNDS.size == Vector2(400, 400) and Map.BOUNDS.position.x > -100.0, "The 400 m field stretches east of Brent")
	check(Map.SANCTUARY_RADIUS == 18.0 and camp.in_sanctuary(Map.world(Vector2(0, 17.99))) and
		not camp.in_sanctuary(Map.world(Vector2(0, 18.01))), "The buff and sanctuary ring span 18 m")
	check(camp.watchtowers.size() == 4, "Four watchtowers guard the northeast approach")
	for tower in camp.watchtowers:
		var uv: Vector2 = Map.local(tower.world_pos)
		check(uv.x > 0.0 and uv.y < 0.0 and absf(uv.length() - 18.0) < 0.2 and tower.node.visible, "Each active tower sits on the northeast edge")

	var gate := game.forest.get_node("NortheastRaidGate") as Node3D
	check(gate != null and gate.get_child_count() >= 3 and Map.local(gate.global_position).is_equal_approx(Vector2(34, -23)),
		"One visible gate is anchored in world space")
	check(Map.RAID_ENTRY == Rect2(24, -31, 20, 16), "Raid entrance has the authored 20 by 16 m footprint")
	var meadow := Rect2(-34, -48, 99, 107)
	for v in [-48, -47, -15, 0, 23, 55, 59]:
		for u in [-34, -33, 0, 32, 55, 64, 65]:
			check(game.regions.allows(Vector2(u, v)), "Full first region is walkable at (%d, %d)" % [u, v])
	for outside: Vector2 in [Vector2(-34.1, 0), Vector2(65.1, 0), Vector2(0, -48.1), Vector2(0, 59.1)]:
		check(not game.regions.allows(outside), "Locked space starts at the meadow boundary")
	var mist := game.forest.get_node("FrontierMist") as MeshInstance3D
	var vines := game.forest.get_node("FrontierVines") as MeshInstance3D
	var fog_mesh := mist.mesh
	var bounds := fog_mesh.get_aabb()
	var vertices: PackedVector3Array = fog_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var foot := AABB(Vector3(meadow.position.x, -0.25, meadow.position.y), Vector3.ZERO)
	for vertex in vertices:
		if is_equal_approx(vertex.y, -0.25):
			foot = foot.expand(vertex)
	check(Rect2(Vector2(foot.position.x, foot.position.z), Vector2(foot.size.x, foot.size.z)) == meadow and
		bounds.size.y >= 5.0 and bounds.size.x > meadow.size.x,
		"The fog foot matches movement and the curtain leans into the locked ground")
	var ground := game.forest.get_node("WindmillMeadow") as MeshInstance3D
	var paint: ShaderMaterial = game.forest.ground_materials[0]
	check(paint.get_shader_parameter("meadow_min") == meadow.position and paint.get_shader_parameter("meadow_max") == meadow.end,
		"Ground tint uses the same meadow bounds")
	game.forest.stream_at(Map.world(Vector2(59, 4)))
	var foliage: MultiMeshInstance3D = game.forest.prop_nodes[0]
	var previous_cache: Dictionary = game.forest._cells
	var previous_cell: Vector2i = game.forest._focus_cell
	game.forest.set_regions(Regions.new(2))
	check(mist == game.forest.get_node("FrontierMist") and mist.mesh != fog_mesh and vines == game.forest.get_node("FrontierVines")
		and ground == game.forest.get_node("WindmillMeadow"), "Opening Reedwood refreshes the frontier mesh on existing scene nodes")
	check(paint.get_shader_parameter("open_regions") == 2 and foliage == game.forest.prop_nodes[0] and
		not is_same(previous_cache, game.forest._cells) and game.forest._focus_cell == previous_cell
		and game.forest._cells.has(previous_cell), "Paint and foliage caches refresh immediately at the same camera focus")
	game.forest.set_regions(Regions.new(3))
	check(not mist.visible and not vines.visible and mist.mesh == null and paint.get_shader_parameter("open_regions") == 3,
		"Full unlock hides the curtain and refreshes the ground")
	game.forest.set_regions(game.regions)
	check(mist.visible and mist.mesh != null and paint.get_shader_parameter("open_regions") == 1, "The same nodes can show a locked meadow again")


func raids_and_hunts(game: Game) -> void:
	var waves = game.waves
	for opened in range(1, 4):
		game.enemies.regions = Regions.new(opened)
		for kind in ["charging_stag", "horn_boar", "briar_wolf"]:
			var foe: Enemies.Foe = game.enemies.spawn_timed_wave_foe(game, kind, int(waves.next_plan().gate))
			check(foe.spawn_gate == Map.RAID_GATE_ID and foe.goal == &"camp" and Map.contains(Map.RAID_ENTRY, Map.local(foe.position)),
				"Timed raiders use the northeast rectangle with %d open regions" % opened)
	game.enemies.regions = game.regions

	waves.wave = 4
	waves.call_next()
	var chief = game.bosses.active[0]
	check(chief.mood == &"raid" and Map.local(chief.position).is_equal_approx(Map.RAID_GATE), "First major-raid boss enters at the same gate")
	check(not waves.call_next() and chief.mood == &"raid" and game.pack.has(chief),
		"The chief continues marching from the northeast gate and blocks the next call")
	var southwest := Map.CREEP_SPOTS[2]
	check(southwest.x < 0.0 and southwest.y > 0.0 and southwest.length() >= 48.0 and southwest.length() <= 54.0,
		"The south-southwest camp remains 48 to 54 m out")
	game.hero.position = Map.world(southwest)
	game.enemies.step(0.0, game)
	var southwest_pack: Array = game.pack.filter(func(foe): return foe is Enemies.Foe and foe.creep == 2)
	check(not southwest_pack.is_empty() and southwest_pack.all(func(foe):
		var uv := Map.local(foe.home)
		return Map.contains(Map.MEADOW, uv) and not Map.in_raid_lane(uv, 0.5) and uv.length() >= 48.0 and uv.length() <= 54.0
	), "The south-southwest camp's members still fit the 48 to 54 m band and clear the raid road")
	var far := Map.INNER_SPOT_COUNT - 1
	game.hero.position = Map.world(Map.CREEP_SPOTS[far])
	game.enemies.step(0.0, game)
	var large: Array = game.pack.filter(func(foe): return foe is Enemies.Foe and foe.creep == far)
	check(large.size() >= 17, "The farthest meadow camp has at least 17 foes")
	check(large.all(func(foe):
		var uv := Map.local(foe.home)
		return Map.contains(Map.MEADOW, uv) and not Map.in_raid_lane(uv, 0.5) and uv.length() >= 48.0
	), "Every large-pack home stays at least 48 m out and clears the raid road")
	game.hero.position = Map.world(Map.CREEP_SPOTS[0])
	game.enemies.step(0.0, game)
	var nearest_pack: Array = game.pack.filter(func(foe): return foe is Enemies.Foe and foe.creep == 0)
	var nearest_range := nearest_pack.all(func(foe):
		var r: float = foe.home.length()
		return r >= 41.99 and r <= 45.0
	)
	check(Map.CREEP_SPOTS[0] == Vector2(0, -43) and nearest_pack.size() == 5 and nearest_range,
		"The closest hunting ground is 43 m north and its homes are 42 to 45 m away")
	check(Map.contains(Map.MEADOW, Map.PREY_NEST, Map.LAIR_RADIUS) and not Map.in_raid_lane(Map.PREY_NEST, Map.LAIR_RADIUS)
		and Map.PREY_NEST.length() > Map.CREEP_SPOTS[5].length(), "The remote prey nest fits within the meadow")


func reset_and_collision(game: Game) -> void:
	var camp = game.camp
	var tower = camp.watchtowers[0]
	var target: Node3D = game.pack[0]
	var original: Array[Node] = camp.get_children()
	camp.hp = 3.0
	camp.clock = 11.0
	camp.hit_at = camp.clock
	camp.hits = 3
	camp.flash_left = 0.1
	camp.jolt_left = 0.1
	camp.shots = 3
	camp.watchtower_shots = 7
	camp.bolt_target = target
	camp.bolt.show()
	tower.target = target
	tower.bolt.show()
	tower.reload = 0.99
	camp._animate(0.0)
	camp.reset_defenses()
	check(camp.get_children() == original and camp.watchtowers[0] == tower, "Reset preserves the camp, towers and bolt nodes")
	check(camp.hp == camp.max_hp and camp.clock == 0.0 and not camp.under_attack() and camp.hits == 0 and
		camp.shots == 0 and camp.watchtower_shots == 0 and camp.flash_left == 0.0 and camp.jolt_left == 0.0,
		"Reset restores defense health, clocks, counters and hit effects")
	check(camp.nexus_node.position == Vector3.ZERO and camp.nexus_crystal.rotation == Vector3.ZERO and
		camp.nexus_mat.albedo_color.is_equal_approx(Color("#6be5d2")), "Reset restores the hearth visual")
	check(camp.bolt_target == null and not camp.bolt.visible and camp.reload == 0.45 and
		tower.target == null and not tower.bolt.visible and tower.reload == 0.2, "Reset clears targets and restores launch timings")

	var block: Array = game.town._obstacles[0]
	var covered := Map.world(block[0])
	var foe: Enemies.Foe = game.enemies._spawn(game, "charging_stag", false, covered)
	foe.mood = Enemies.Mood.REST
	foe.recoil = Vector3.RIGHT * 0.5
	foe.cooldown = 2.0
	game.enemies.step(0.01, game)
	check(foe.position.distance_to(covered) > 0.2 and foe.position.is_equal_approx(game.town.push_out(foe.position, foe.radius)),
		"A moving enemy is pushed clear of a real town building before indexing")


# Optional visual evidence. The standard headless test never enters this path.
func capture_ground(game: Game, folder: String) -> void:
	var directory := DirAccess.make_dir_recursive_absolute(folder)
	check(directory == OK, "Create the screenshot destination")
	for shot: Array in [
		["04-northeast-gate.png", Map.RAID_GATE],
		["05-meadow-fog.png", Map.MEADOW.end - Vector2(6, 4)],
	]:
		game.hero.position = Map.world(shot[1])
		game.camera.position = game.field_camera_target(game.hero.position)
		game.forest.stream_at(game.hero.position)
		await process_frame
		await process_frame
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		check(image.get_size() == Vector2i(1280, 720) and image.save_png(folder.path_join(shot[0])) == OK,
			"Captured 1280 by 720 in-engine evidence for " + shot[0])


func run() -> void:
	var captures := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="):
			captures = arg.trim_prefix("--capture-dir=")
	if not captures.is_empty():
		root.size = Vector2i(1280, 720)
		root.content_scale_size = root.size
	var scratch := Scratch.create("m2-brent-layout")
	var game := Game.new()
	game.profile = Profile.new(scratch + "save.json")
	game.audio.playback_enabled = false
	root.add_child(game)
	game.set_physics_process(false)
	await process_frame
	var radar: Radar
	for child in game.hud.get_children():
		if child is Radar:
			radar = child
	check(radar != null and radar.arena() == game and radar.live(), "The shared HUD radar is visible while walking Brent")
	game.open_visit("guild")
	check(game.visiting == "guild" and not radar.live(), "The facility drawer hides radar")
	game.close_visit()
	check(radar.live(), "Closing the drawer restores radar")
	check(game.mode == Game.Mode.PLAYING and radar.live(), "Closing the guild keeps the same combat radar")
	layout(game)
	if not captures.is_empty():
		var before := game.hero.position
		await capture_ground(game, captures)
		game.hero.position = before
	raids_and_hunts(game)
	reset_and_collision(game)
	game.free()
	Scratch.clear(scratch)
	print("m2_brent_layout checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))

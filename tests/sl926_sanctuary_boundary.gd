extends SceneTree

const Game := preload("res://game.gd")
const Map := preload("res://field_map.gd")
const Boundary := preload("res://sanctuary_boundary.gd")
const Scratch := preload("test_scratch.gd")
var checks := 0
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func run() -> void:
	var scratch := Scratch.create("ward-926-regression")
	var game := Game.new()
	game.profile = Game.Profile.new(scratch.path_join("save.json"))
	game.audio.playback_enabled = false
	Game.launch_next_run = true
	root.add_child(game)
	game.set_physics_process(false)
	await process_frame
	var ring: MeshInstance3D = game.camp.sanctuary_ring
	var mesh := ring.mesh as ArrayMesh
	check(mesh != null and ring.transform.is_equal_approx(Transform3D.IDENTITY), "boundary is one flat ground mesh")
	var mat := mesh.surface_get_material(0) as StandardMaterial3D
	check(mat.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED and not mat.no_depth_test,
		"boundary participates in opaque depth testing")
	var vertices: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var boxes := Boundary.footprints(game.camp, game.town)
	var gaps := Boundary.ground_exclusions(game.town.map)
	var occupied := {}
	var flat := true
	var clear := true
	for i in range(0, vertices.size(), 6):
		var quad := PackedVector2Array()
		for j in [0, 1, 2, 5]:
			var v := vertices[i + j]
			var p := Vector2(v.x, v.z)
			quad.append(p)
			flat = flat and absf(v.y - Boundary.FLOOR_Y) < 0.001 and absf(p.length() - Map.SANCTUARY_RADIUS) <= Boundary.HALF_WIDTH + 0.001
		clear = clear and not Boundary.blocked(quad, boxes, gaps)
		var angle := fposmod((quad[0] + quad[3]).angle(), TAU)
		occupied[floori(angle / TAU * Boundary.SEGMENTS)] = true
	check(flat, "every emitted vertex lies on the ground at the actual buff radius")
	check(clear, "no emitted strip intersects a built footprint, water, field or road")
	check(occupied.size() > 150 and occupied.size() < Boundary.SEGMENTS, "open ground has visible arcs and structural gaps")
	var exact := true
	for i in Boundary.SEGMENTS:
		exact = exact and (occupied.has(i) != Boundary.blocked(Boundary.section(i), boxes, gaps))
	check(exact, "every free angular section drawn, every blocked section absent")
	for at: Vector2 in [Vector2(-17.8, -2.7), Vector2(-16.6, 4.6), Vector2(16.5, -7.2), Map.RAID_GATE]:
		var index := floori(fposmod(at.angle(), TAU) / TAU * Boundary.SEGMENTS)
		check(not occupied.has(index), "gap at bridge, house, tower or raid road: %s" % at)
	check(occupied.has(90), "open south ground keeps the 18 m boundary")
	var stones: MultiMesh = game.camp.sanctuary_runes.multimesh
	var radius := maxf(stones.mesh.get_aabb().size.x, stones.mesh.get_aabb().size.z) * 0.5
	var expected_stones := Boundary.stone_positions(radius, boxes, gaps)
	check(stones.instance_count == expected_stones.size() and stones.instance_count > 0 and stones.instance_count < 8,
		"blocked cardinal/diagonal stones are excluded even on headless renderer")
	if DisplayServer.get_name() != "headless":
		var matches := true
		for i in stones.instance_count:
			var at := stones.get_instance_transform(i).origin
			matches = matches and Vector2(at.x, at.z).is_equal_approx(expected_stones[i])
		check(matches, "actual rendered stone transforms match their ground positions")
	# #845's future fortifications register bounds by the same building path.
	# A wall/tower whose base intersects a previously clear arc must remove it.
	game.town._building_bounds["qa_wall"] = AABB(Vector3(-1, 0, 17.5), Vector3(2, 4, 1))
	var fortified := Boundary.footprints(game.camp, game.town)
	check(Boundary.blocked(Boundary.section(90), fortified, gaps),
		"new wall mesh bounds occlude a previously free ground section")
	game.town._building_bounds.erase("qa_wall")
	for night in [false, true]:
		game._set_night(night, true)
		check(ring.visible and game.camp.sanctuary_runes.visible, "boundary remains available day and night")
		check(game.camp.in_sanctuary(Map.world(Vector2(0, 17.99))) and not game.camp.in_sanctuary(Map.world(Vector2(0, 18.01))),
			"18 m gameplay radius unchanged")
	print("sl926_sanctuary_boundary sections=%d stones=%d checks=%d failures=%d" % [occupied.size(), stones.instance_count, checks, failures])
	game.free()
	Scratch.clear(scratch)
	quit(int(failures > 0))

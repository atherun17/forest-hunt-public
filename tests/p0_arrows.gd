extends SceneTree

const Arena := preload("res://game.gd")
const Enemies := preload("res://enemies.gd")
const FieldMap := preload("res://field_map.gd")
const HudEdge := preload("res://hud_edge.gd")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")
const Text := preload("res://village_text.gd")

const CAMP_CASES: Array[Vector2] = [
	Vector2(0, -40), Vector2(0, -80), Vector2(86, -33), Vector2(-62, -150),
	Vector2(190, -190), Vector2(0, 80), Vector2(150, 0), Vector2(-62, 0),
]

var checks := 0
var failures := 0
var capture_dir := ""


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func move_hero(game: Node, uv: Vector2) -> void:
	game.hero.position = FieldMap.world(uv)
	game.camera.position = game.field_camera_target(game.hero.position)
	await process_frame
	await process_frame


func capture(name: String) -> void:
	if capture_dir.is_empty():
		return
	await RenderingServer.frame_post_draw
	var saved := root.get_texture().get_image().save_png(capture_dir.path_join(name))
	check(saved == OK, "capture %s saved (%s)" % [name, saved])


func check_layout(boxes: Array[Rect2], hud_size: Vector2) -> void:
	var safe := Rect2(Vector2.ZERO, hud_size)
	for i in boxes.size():
		check(boxes[i].has_area() and safe.encloses(boxes[i]), "marker %s inside safe rect %s" % [boxes[i], safe])
		for zone in HudEdge.no_go_rects(hud_size):
			check(not boxes[i].intersects(zone), "marker %s clear of HUD and touch zone %s" % [boxes[i], zone])
		for j in range(i + 1, boxes.size()):
			check(not boxes[i].intersects(boxes[j]), "marker %s clear of marker %s" % [boxes[i], boxes[j]])


func run() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		capture_dir = args[0]
	var scratch := Scratch.create("p0-arrows")
	root.size = Vector2i(1280, 720)
	Arena.launch_next_run = true
	var game := Arena.new()
	game.profile = Profile.new(scratch + "save.json", true)
	game.profile.set_regions_for_testing(3)
	game.audio.playback_enabled = false
	game.words = Text.new("ko")
	root.add_child(game)
	game.set_physics_process(false)
	await process_frame
	await process_frame
	var camp_hud: Control
	var wave_hud: Control
	for child in game.hud.get_children():
		if child.has_method("sanctuary_rect"):
			camp_hud = child
		elif child.has_method("threat_rect_for"):
			wave_hud = child
	check(camp_hud != null and wave_hud != null, "camp and wave HUD are present")
	check(game.camera.projection == Camera3D.PROJECTION_ORTHOGONAL, "field camera is orthographic")
	if camp_hud == null or wave_hud == null:
		quit(1)
		return

	for uv in CAMP_CASES:
		await move_hero(game, uv)
		var dir: Vector2 = camp_hud.edge_dir
		var dot := dir.dot((-uv).normalized())
		var behind := game.camera.is_position_behind(game.camp.center() + Vector3.UP * 1.1)
		print("camp hero=%s behind=%s shown=%s dir=%s dot=%.6f" % [uv, behind, camp_hud.edge_shown, dir, dot])
		check(camp_hud.edge_shown and dot >= 0.9, "camp direction at %s (dot %.6f)" % [uv, dot])
		if uv == Vector2(0, -80):
			await capture("03_camp_north.png")

	var wave = game.waves
	wave.wave = 8
	check(wave.call_next(), "The major raid is accepted for the gate cue")
	game.sync_hud()
	var north_of_gate := FieldMap.RAID_GATE + Vector2.UP * 97.0
	await move_hero(game, north_of_gate)
	var gate: Dictionary = wave_hud._edge_indicators(game, wave, game.hud.words).gate
	var gate_dir: Vector2 = gate.get("dir", Vector2.ZERO)
	var gate_dot := gate_dir.dot(Vector2.DOWN)
	print("NE preview hero=%s preview=%s dir=%s dot=%.6f" % [north_of_gate, wave.preview_active(), gate_dir, gate_dot])
	check(wave.preview_active() and not gate.is_empty() and gate_dot >= 0.9, "NE gate preview points south when viewed from directly north")
	for enemy in game.pack.duplicate():
		if enemy is Enemies.Foe and enemy.raid_wave == wave.wave:
			game.enemies._remove_quietly(game, enemy)
	var foe := Enemies.Foe.new()
	foe.hp = 10.0
	game.add_child(foe)
	game.pack.append(foe)
	foe.position = FieldMap.world(north_of_gate + Vector2.DOWN * 80.0)
	var threats: Array[Dictionary] = wave_hud._edge_indicators(game, wave, game.hud.words).threats
	var threat_dir: Vector2 = threats[0].dir if not threats.is_empty() else Vector2.ZERO
	var threat_dot := threat_dir.dot(Vector2.DOWN)
	var threat_behind := game.camera.is_position_behind(foe.position + Vector3.UP * 0.5)
	print("living threat behind=%s dir=%s dot=%.6f" % [threat_behind, threat_dir, threat_dot])
	check(threat_behind and threats.size() == 1 and threat_dot >= 0.9, "living threat beyond the near plane points south")
	if not threats.is_empty() and not gate.is_empty():
		check_layout([camp_hud.edge_rect(), gate.bounds, threats[0].bounds], game.hud.size)
	foe.hp = 0.0
	threats = wave_hud._edge_indicators(game, wave, game.hud.words).threats
	check(threats.is_empty(), "dead threat has no edge marker")
	game.pack.erase(foe)
	foe.free()

	var on_raid_axis := FieldMap.RAID_GATE * 3.5
	await move_hero(game, on_raid_axis)
	var camp_box: Rect2 = camp_hud.edge_rect()
	var unreserved: Array[Rect2] = []
	var alone: Dictionary = wave_hud._preview_gate_edge(game, wave, game.hud.words, unreserved)
	gate = wave_hud._edge_indicators(game, wave, game.hud.words).gate
	check(camp_box.has_area() and not gate.is_empty() and not alone.is_empty(), "Both arrows appear when the hearth and NE gate align")
	if not gate.is_empty() and not alone.is_empty():
		check(camp_box.intersects(alone.bounds), "The unreserved gate marker competes with the hearth marker")
		check((gate.dir as Vector2).dot(alone.dir) >= 0.9999, "Gate relocation preserves the measured direction")
		check_layout([camp_box, gate.bounds], game.hud.size)
	await capture("04_camp_gate_overlap.png")

	root.size = Vector2i(1600, 720)
	await process_frame
	await process_frame
	game.hud.fit_safe_area(Vector4(60, 28, 38, 24))
	game.touch_controls.live = true
	game.touch_controls.visible = true
	game.hud.words = Text.new("en")
	game.camp.take_damage(10.0, Vector3.RIGHT)
	await move_hero(game, on_raid_axis)
	gate = wave_hud._edge_indicators(game, wave, game.hud.words).gate
	var touched_hud: Control = game.hud
	print("touch safe_rect=%s alert=%s gate=%s" % [touched_hud.get_global_rect(), camp_hud.edge_alert, gate.get("bounds", Rect2())])
	check(touched_hud.get_global_rect() == Rect2(60, 28, 1502, 668), "asymmetric touch safe area is active")
	check(camp_hud.edge_alert and not gate.is_empty(), "English alert and gate visible inside touch safe area")
	if not gate.is_empty():
		var boxes: Array[Rect2] = [camp_hud.edge_rect(), gate.bounds]
		check_layout(boxes, game.hud.size)
		var touch = game.touch_controls
		for circle in [[touch._stick(), 82.0], [touch._sword(), 55.0], [touch._dash(), 44.0], [touch._awaken(), 60.0], [touch._pause(), 31.0]]:
			var radius := Vector2.ONE * float(circle[1])
			var touch_box := Rect2(circle[0] - radius, radius * 2.0)
			for box in boxes:
				check(not box.intersects(touch_box), "marker %s clear of touch target %s" % [box, touch_box])

	# Opposing sides of each corner compete for space around the same HUD block.
	for side_x in [-1.0, 1.0]:
		for side_y in [-1.0, 1.0]:
			var boxes: Array[Rect2] = []
			var ext := Vector2(42, 30)
			for slope in [0.48, 0.52, 0.56, 0.60, 0.64, 0.68]:
				var dir := Vector2(side_x, side_y * slope)
				var at := HudEdge.safe_anchor(game.hud.size, dir, ext, ext, Vector2(8, 8), boxes)
				check(at.is_finite(), "corner %s has space for indicator %d" % [dir, boxes.size()])
				if at.is_finite():
					boxes.append(Rect2(at - ext, ext * 2.0))
			check_layout(boxes, game.hud.size)
			print("corner quadrant=(%d, %d) markers=%d" % [side_x, side_y, boxes.size()])

	game.finish(false)
	await process_frame
	await process_frame
	check(not camp_hud.drawn and not camp_hud.edge_shown and not camp_hud.edge_rect().has_area(), "result clears the combat hearth indicator")

	print("p0_arrows checks=%d failures=%d" % [checks, failures])
	game.free()
	Scratch.clear(scratch)
	quit(1 if failures else 0)

extends SceneTree

const Arena := preload("res://game.gd")
const Slot := preload("res://art/asset_slots.gd")
const Toon := preload("res://art/toon_kit.gd")
const Scratch := preload("test_scratch.gd")
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func uses_ink(model: Node3D) -> bool:
	var pieces := model.find_children("*", "MeshInstance3D", true, false)
	if pieces.is_empty():
		return false
	for piece: MeshInstance3D in pieces:
		for surface in piece.mesh.get_surface_count():
			var paint := piece.get_active_material(surface) as ShaderMaterial
			if not paint or paint.shader != Toon.TOON:
				return false
			var ink := paint.next_pass as ShaderMaterial
			if not ink or ink.shader != Toon.OUTLINE:
				return false
	return true

func check_stag_pose(body: Node3D) -> void:
	var stag_mesh := body.find_child("stag", true, false) as MeshInstance3D
	if body is MeshInstance3D:
		stag_mesh = body
	check(stag_mesh != null, "Stag has the expected crowd mesh")
	if not stag_mesh:
		return
	var coat := stag_mesh.get_active_material(0) as ShaderMaterial
	check(coat != null and coat.shader == Toon.TOON_TWO_SIDED and coat.next_pass == null and coat.get_shader_parameter("crowd_anim") == true
		and float(coat.get_shader_parameter("gait_step_height")) > 0.0, "Stag coat keeps gait and hit flash without ink")
	var feet := [INF, INF, INF, INF]
	for point: Vector3 in stag_mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		var foot := int(point.x > 0.0) + 2 * int(point.z > -0.2)
		feet[foot] = minf(feet[foot], point.y)
	for foot in feet:
		check(absf(foot) < 0.005, "Each stag hoof is level with the floor in the neutral pose")

func press_toggle(game) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_F6
	event.pressed = true
	game._unhandled_input(event)

func source_is(node: Node3D, fragment: String) -> bool:
	return str(node.get_meta("model_source", "")).contains(fragment)

func run() -> void:
	var folder := Scratch.create("a1-models")
	var game := Arena.new()
	game.profile = Arena.Profile.new(folder.path_join("save.json"))
	game.audio.playback_enabled = false
	Arena.launch_next_run = true
	root.add_child(game)
	game.set_physics_process(false)
	check(not Slot.procedural_models, "CC0 should be the default")
	check(source_is(game.figure, "models/yejun.glb"), "Default field hero")
	check(uses_ink(game.figure), "Skinned hero uses the field toon shader and ink")
	var player := game.motion.player
	check(player != null, "Bound player")
	if player:
		check(player.current_animation == &"idle", "Idle on entry")
		var skeleton := game.figure.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
		var hand := -1
		for i in skeleton.get_bone_count():
			if "hand" in skeleton.get_bone_name(i).to_lower():
				hand = i
				break
		check(hand >= 0, "Rig includes a hand")
		if hand >= 0:
			var idle_hand := skeleton.get_bone_global_pose(hand)
			game.move_hero(0.27)
			check(not skeleton.get_bone_global_pose(hand).is_equal_approx(idle_hand), "Idle animates the hand")
		var before_walking: Vector3 = game.hero.position
		Input.action_press("east")
		game.move_hero(0.15)
		if hand >= 0:
			var running_hand := skeleton.get_bone_global_pose(hand)
			game.move_hero(0.16)
			check(not skeleton.get_bone_global_pose(hand).is_equal_approx(running_hand), "Run animates the hand")
		Input.action_release("east")
		check(player.current_animation == &"run" and game.hero.position.distance_to(before_walking) > 0.1, "Movement starts the run cycle")
		var attack := InputEventAction.new()
		attack.action = &"attack"
		attack.pressed = true
		game._unhandled_input(attack)
		game.move_hero(0.04)
		check(player.current_animation == &"UAL2/Sword_Regular_A" and game.blade.chain == 1, "The first manual cut drives the rig")
		if hand >= 0:
			var start_pose := skeleton.get_bone_global_pose(hand)
			game.move_hero(0.26)
			check(not skeleton.get_bone_global_pose(hand).is_equal_approx(start_pose), "Attack moves the hand")
		for i in 18:
			game.move_hero(0.08)
		check(player.current_animation == &"idle", "Attack returns to idle")
	var stag = game.enemies._spawn(game, "charging_stag", true)
	check(source_is(stag.body, "quaternius_animals/stag.glb"), "Stag comes from the licensed pack")
	check_stag_pose(stag.body)
	var radius: float = stag.radius
	for mini in game.bosses.encounters.minibosses:
		game.bosses.spawned[mini.id] = true
	game.bosses.trigger_final_boss(game)
	game.bosses.step(0, game)
	var boss = game.bosses.active.back()
	check(source_is(boss.visual, "a1_borg/borg.tscn") and uses_ink(boss.visual), "Borg comes from the licensed pack and uses field ink")
	var animal := boss.visual.get_node_or_null("WildBoar") as Node3D
	check(animal != null and animal.scene_file_path == "res://assets/third_party/teh_bucket_boar/boar.glb", "Borg uses the licensed animal under its project-owned combat equipment")
	var part = boss.parts[0]
	game.bosses.hit(game, part, part.hp * 3.0, Vector3.ZERO)
	var fracture_name: String = Slot.slot("borg").damage_meshes[part.row.model_node]
	var inventory := game.inventory.duplicate(true)
	var hp: float = boss.hp
	check(not part.visual.visible and boss.visual.find_child(fracture_name, true, false).visible, "First fracture reveals only its damaged socket")
	press_toggle(game)
	check(source_is(game.figure, "assets/models/hero.glb") and not game.motion.player, "F6 restores original hero")
	check(source_is(stag.body, "assets/models/") and source_is(boss.visual, "assets/models/borg.glb"), "Existing field animals switch live")
	check(stag.radius == radius and boss.hp == hp and game.inventory == inventory and part.hp == 0, "Switch preserves collision, combat and drops")
	check(not part.visual.visible and boss.visual.find_child(fracture_name, true, false).visible, "Original keeps the broken socket")
	press_toggle(game)
	check(source_is(stag.body, "quaternius_animals/") and source_is(boss.visual, "a1_borg/") and game.motion.player != null, "F6 restores licensed models")
	check(not part.visual.visible and boss.visual.find_child(fracture_name, true, false).visible, "Switching back retains fracture")
	game.hud.pause_game()
	game.hud.screens.settings()
	var model_button: Button
	for button: Button in game.hud.screens.sheet.find_children("*", "Button", true, false):
		if button.text == game.words.get_text("ui.r4.models_cc0"):
			model_button = button
			break
	check(model_button != null and paused, "Paused settings offer a model switch")
	if model_button:
		model_button.pressed.emit()
		check(Slot.procedural_models and model_button.text == game.words.get_text("ui.r4.models_original") and paused, "Settings switch to the original without resuming")
		model_button.pressed.emit()
		check(not Slot.procedural_models and game.motion.player != null and paused, "Settings restore the licensed rig without resuming")
	game.hud.resume_game()
	game.town.start(game.words, "guild")
	check(game.motion.player != null and game.motion.player.current_animation == &"idle", "Same rig is present in town")
	press_toggle(game)
	check(game.motion.player == null, "Town switches back to legacy art")
	press_toggle(game)
	check(game.motion.player != null, "Town switches back to licensed art")
	game.free()
	Scratch.clear(folder)
	print("A1 MODELS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

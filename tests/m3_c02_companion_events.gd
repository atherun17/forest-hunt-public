extends SceneTree

const Game := preload("res://game.gd")
const Events := preload("res://companion_events.gd")
const Scratch := preload("test_scratch.gd")
const FieldMap := preload("res://field_map.gd")
const Clock := preload("res://day_clock.gd")

var game: Game
var event: Events
var checks := 0
var failures := 0
var folder := ""

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	print(("PASS " if ok else "FAIL ") + message)
	if not ok:
		failures += 1

func start_signal(id: String, day: int) -> void:
	game.profile.data.recruit_quests[id] = "complete"
	game.elapsed = float(Clock.RULES.day_clock.day_sec) * (day - 1)
	game._update_day_clock()
	event.step(game, 0.0)
	check(event.candidate == id and event.phase == "scheduled", "Daily draw selects the only eligible member: " + id)
	game.elapsed += event.scheduled_at
	game._update_day_clock()
	event.step(game, 0.0)
	check(event.phase == "signal" and event.last_day == day, "Signal appears in the authored window")
	game.hero.position = FieldMap.world(event.site)
	event.step(game, 0.0)
	check(event.phase == "trial" and event.foes.size() == 3, "Approach starts real trial enemies")
	game.hero.position = event.visitor.position
	event.step(game, 0.0)
	check(game.hero.position.distance_to(event.visitor.position) >= Events.VISITOR_CLEARANCE, "Visitor yields instead of overlapping the hunter")
	game.hero.position = FieldMap.world(event.site)
	event.step(game, 0.0)

func kill_pack() -> void:
	var target := int(event.event_rule().target_count)
	for i in target:
		var foe: Node3D = event.foes[0]
		game.damage_enemy(foe, 100000.0, Vector3.ZERO, 1.0, true)
		event.step(game, 0.1)
		check(event.count == i + 1 and event.foes.size() <= 3, "Only trial kills advance; wave cap remains three")
	check(event.phase == "choice", "Pack clear opens role choice")

func choose(stance: String) -> void:
	var button := event.choice_panel.find_child("Choose_" + stance, true, false) as Button
	check(button != null and not button.disabled, "Role button enabled: " + stance)
	if button != null and not button.disabled:
		button.pressed.emit()

func capture(name: String) -> void:
	if folder.is_empty():
		return
	game.camera.position = game.field_camera_target(game.hero.position)
	game.forest.stream_at(game.hero.position)
	game.sync_hud()
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := folder.path_join(name + ".jpg")
	check(image.get_size() == Vector2i(1280, 720) and image.save_jpg(path, 0.8) == OK and FileAccess.get_size(path) <= 409600,
		"1280x720 capture: " + name)

func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture="):
			folder = arg.trim_prefix("--capture=")
			DirAccess.make_dir_recursive_absolute(folder)
	root.size = Vector2i(1280, 720)
	root.content_scale_size = root.size
	var scratch := Scratch.create("m3-c02")
	Game.launch_next_run = true
	game = preload("res://main.tscn").instantiate()
	game.profile = Game.Profile.new(scratch.path_join("profile.json"))
	game.words = Game.VillageText.new("ko")
	game.audio.playback_enabled = false
	game.rng.seed = 6702
	root.add_child(game)
	await process_frame
	if game.mode == Game.Mode.PICK_WEAPON:
		game.form_ui._pick_weapon("sword")
	game.set_physics_process(false)
	game.hud.focus_pause_ready = false
	await process_frame
	event = game.companion_events
	event.step(game, 0.0)
	check(event.phase.is_empty(), "Locked roster emits no signal")
	start_signal("valen", 1)
	await capture("01-valen-trial")
	var visitor_id := event.visitor.get_instance_id()
	kill_pack()
	check(is_instance_valid(event.visitor) and event.visitor.get_instance_id() == visitor_id, "Visitor stays visible when trial clears")
	await capture("02-role-choice")
	var visitor_position := event.visitor.position
	choose("side")
	check(game.combat.companions.members.valen.body.get_instance_id() == visitor_id and game.combat.companions.members.valen.body.position.is_equal_approx(visitor_position), "Joining keeps the same visible actor at the trial position")
	check(event.joined.get("valen") == "side" and game.combat.companions.members.has("valen"), "Valen joins side slot")
	await capture("03-valen-joined")
	event.step(game, 0.0)
	check(event.phase.is_empty() and event.last_day == 1, "No second signal the same day")
	start_signal("lina", 2)
	check(FieldMap.contains(FieldMap.MEADOW, event.site, Events.LEASH) and event.site.length() > 30.0, "Lina search stays off the river, town and frontier")
	check(event.clue_markers.size() == 3 and not event.clue_markers[0] is Label3D and event.clue_markers[0].get_child_count() == 2, "Clues are grounded prop scenes, not floating words")
	var clue_scene := event.clue_markers[0]
	check(clue_scene.get_child(0).rotation.x > 1.5 and clue_scene.get_child(1).scene_file_path.ends_with("quaternius_nature/grass.glb"), "Clues use fallen wood and blade-shaped grass, not a terrain card")
	game.hero.position = clue_scene.position + FieldMap.DOWN_N * 2.0
	await capture("05-lina-clues")
	var title := game.hud.region_label()
	var before := game.hero.position
	game.hero.position = FieldMap.world(Vector2(60, 35))
	game.hud.update_region(FieldMap.local(game.hero.position))
	check(game.hud.region_label() == title, "Trial location remains stable next to the story frontier")
	game.hero.position = before
	game.hud.update_region(FieldMap.local(game.hero.position))
	for clue in event.clue_markers:
		game.hero.position = clue.position
		event.step(game, 0.1)
	check(event.phase == "choice" and event.count == 3, "Three separate clue visits clear Lina")
	choose("hearth")
	check(event.joined == {"valen": "side", "lina": "hearth"}, "Two distinct run-local slots")
	game.town.start(game.words, "hearth")
	game.open_visit("hearth")
	var roster := game.hub.find_child("CompanionRoster", true, false) as Button
	check(roster != null, "Wardstone provides roster control")
	if roster != null:
		roster.pressed.emit()
	await capture("04-wardstone-roles")
	var swap := game.hub.find_child("Role_valen_hearth", true, false) as Button
	check(swap != null and not swap.disabled, "Wardstone can change an occupied slot")
	if swap != null:
		swap.pressed.emit()
	check(event.joined == {"valen": "hearth", "lina": "side"} and game.combat.companions.members.valen.stance == "hearth"
		and game.combat.companions.members.lina.stance == "side", "Slot exchange changes real actors without duplication")
	game.close_visit()
	for i in 30:
		game.combat.companions.step(1.0 / 60.0, game)
	await capture("06-lina-in-brent")
	var saved := event.snapshot()
	check(game.profile.save_expedition_checkpoint(Game.Checkpoint.capture(game, 0)), "Real checkpoint is written to disk")
	var disk: Dictionary = Game.Profile.new(scratch.path_join("profile.json")).expedition_checkpoint()
	check(disk.get("companion_events", {}) == saved, "Checkpoint disk payload retains run companion state")
	saved = disk.get("companion_events", saved)
	game._clear_combat()
	check(event.joined.is_empty(), "Clearing combat removes run assignments")
	event.restore(game, saved)
	check(event.joined == {"valen": "hearth", "lina": "side"} and event.last_day == 2, "Restored run recovers slots and daily cursor")
	game._clear_combat()
	check(event.joined.is_empty() and event.last_day == 0 and game.profile.data.recruit_quests.valen == "complete", "New run retains unlock, not assignments")
	# The later-region unlock quests are out of scope; unlock their data directly for trial contracts.
	game.profile.data.recruit_quests.clear()
	start_signal("kyle", 1)
	event.step(game, 39.9)
	check(event.phase == "trial", "Holdout cannot finish early")
	event.step(game, 0.2)
	check(event.phase == "choice", "Holdout clears after authored forty seconds")
	choose("side")
	game._clear_combat()
	game.profile.data.recruit_quests.clear()
	start_signal("sera", 1)
	var hp := event.protected_hp
	game.enemies._refresh_allies(game, true)
	check(game.enemies.allied_positions.has(Events.PROTECT_ID), "Protection target participates in live threat routing")
	game.enemies._damage_target(game, Events.PROTECT_ID, 1.0, event.foes[0])
	check(event.protected_hp < hp, "Enemy attack route can injure the protected target")
	game.enemies._damage_target(game, Events.PROTECT_ID, 100000.0, event.foes[0])
	event.step(game, 0.0)
	check(event.phase.is_empty() and event.joined.is_empty(), "Target death fails without recruitment")
	start_signal("sera", 2)
	event.step(game, 45.0)
	check(event.phase == "choice", "Surviving protected target clears forty-five-second trial")
	choose("hearth")
	check(event.joined.get("sera") == "hearth", "Protection clear enables real station assignment")
	game._clear_combat()
	game.profile.data.recruit_quests.clear()
	start_signal("valen", 1)
	event.step(game, 45.1)
	check(event.phase.is_empty() and event.joined.is_empty() and event.foes.is_empty(), "Timeout clears only trial actors and never recruits")
	start_signal("valen", 2)
	game.hero.position = FieldMap.world(event.site + Vector2(12, 0))
	event.step(game, 0.0)
	check(event.phase == "trial" and event.leash_warned and game.hud.toast_text == game.words.get_text("ui.companion_event.leash_warning"), "Boundary warning appears before failure")
	game.hero.position = FieldMap.world(event.site + Vector2(30, 0))
	event.step(game, 0.0)
	check(event.phase.is_empty() and event.attempts.valen == 2, "Leaving trial area fails and consumes bounded retry")
	game.elapsed = 1440.0
	game._update_day_clock()
	event.step(game, 0.0)
	check(event.phase.is_empty(), "Exhausted retry cannot signal again")
	game.free()
	Scratch.clear(scratch)
	print("M3-C02 checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

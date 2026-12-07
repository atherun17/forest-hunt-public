extends SceneTree

const Game := preload("res://game.gd")
const Main := preload("res://main.tscn")
const Dialogue := preload("res://village_dialogue.gd")
const Scratch := preload("test_scratch.gd")

var game: Game
var checks := 0
var failures := 0
var output := ""
var record := false
var frame := 0


func _initialize() -> void:
	run.call_deferred()


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)


func press(id: String) -> void:
	var button := game.find_child(id, true, false) as Button
	check(button != null and button.is_visible_in_tree() and not button.disabled, "Enabled control: " + id)
	if button != null and button.is_visible_in_tree() and not button.disabled:
		button.pressed.emit()


func click(id: String) -> void:
	if output.is_empty():
		press(id)
		return
	var button := game.find_child(id, true, false) as Button
	check(button != null and button.get_global_rect().has_area(), "Visible click target: " + id)
	if button == null:
		return
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		event.position = button.get_global_rect().get_center()
		root.push_input(event)


func shot(name: String, frames := 1) -> void:
	if output.is_empty():
		return
	for i in frames:
		await process_frame
		await RenderingServer.frame_post_draw
		if record:
			root.get_texture().get_image().save_jpg(output.path_join("frames/%04d.jpg" % frame), 0.84)
			frame += 1
	var image := root.get_texture().get_image()
	check(image.get_size() == root.size and image.save_jpg(output.path_join(name + ".jpg"), 0.88) == OK, "Saved " + name)


func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture="):
			output = arg.trim_prefix("--capture=")
	var phone := "--phone" in OS.get_cmdline_user_args()
	record = "--video" in OS.get_cmdline_user_args() and not output.is_empty()
	if record:
		DirAccess.make_dir_recursive_absolute(output.path_join("frames"))
	root.size = Vector2i(1600, 720) if phone else Vector2i(1280, 720)
	root.content_scale_size = root.size
	var scratch := Scratch.create("ms-c01")
	var path := scratch.path_join("village.json")
	game = Main.instantiate()
	game.profile = Game.Profile.new(path)
	game.words = Game.VillageText.new("ko")
	game.audio.playback_enabled = false
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.town.start(game.words, "hearth")
	game.open_visit("hearth")
	check(not game.hub.borg_ending_offer, "No campaign ending before the hunt")
	game.close_visit()

	var borg := game.bosses._spawn(game, game.bosses.prey_rows[game.profile.boss_id], true, 0, true)
	game.bosses.hit(game, borg, borg.hp * 2.0, Vector3.ZERO, 1.0, true)
	check(Game.Profile.new(path).data.borg_ending == "dawn", "Borg kill and ending invitation survive opening the save")
	if not output.is_empty():
		for i in 150:
			await process_frame
	game.open_visit("hearth")
	check(not game.hub.borg_ending_offer, "The offer waits for dawn")
	game.close_visit()
	game.elapsed = float(Game.DayClock.RULES.day_clock.dawn_at_sec)
	game._update_day_clock()
	game.open_visit("hearth")
	check(game.hub.borg_ending_offer and paused, "The first dawn offers a paused campfire")
	if phone:
		game.hub.fit_safe_area(Vector4(57, 14, 38, 15))
	press("Talk")
	check(game.hub.dialogue.id == Dialogue.CAMPFIRE and game.profile.recruit_state("lina") == "ready",
		"Joining the first pot provides access to Lina's quest at the hearth")
	await shot("01-first-pot", 30)
	click("DialogueNext")
	for i in range(3):
		press("DialogueNext")
	await shot("02-wardstone", 47)
	var light := game.hub.find_child("CampfireLight", true, false) as TextureRect
	check(light != null and (output.is_empty() or light.modulate.a > 0.9), "The light settles at full strength")
	press("DialogueSkip")
	check(game.hub.dialogue.id == "recruit_lina_done" and game.hub.dialogue.scene.beats.size() == 2,
		"Lina's recruitment follows S9 without repeating the first pot")
	await shot("03-lina", 30)
	press("DialogueSkip")
	check(game.hub.dialogue.id == "after_borg" and game.profile.stock(Game.Profile.CAMPFIRE_MEAT) == 1,
		"Recruitment consumes one meat and opens the wardstone talk")
	press("DialogueNext")
	press("DialogueNext")
	await shot("04-wardstone-talk", 36)
	game.close_visit()
	game.profile = Game.Profile.new(path)
	game.open_visit("hearth")
	press("Talk")
	check(game.hub.dialogue.id == "after_borg" and game.profile.recruit_state("lina") == "complete",
		"Reopening the save resumes at the first unseen chapter")
	for i in game.hub.dialogue.scene.beats.size():
		press("DialogueNext")
	press("DialogueChoice1")
	for i in 3:
		press("DialogueNext")
	check(game.hub.dialogue.id == Dialogue.DOZING, "The chosen reaction leads to S10")
	press("DialogueNext")
	press("DialogueNext")
	await shot("05-sera", 42)
	press("DialogueNext")
	await shot("06-dozing", 34)
	press("DialogueNext")
	check(is_instance_valid(game.borg_ending) and paused and not game.hub.visible, "S10 leads to the ending screen")
	await shot("07-ending", 47)
	var elapsed := game.elapsed
	var at := game.hero.position
	game.profile._path = scratch.path_join("missing/village.json")
	press("ContinueHunting")
	check(paused and is_instance_valid(game.borg_ending) and game.borg_ending._error.visible
		and Game.Profile.new(path).data.borg_ending == "dawn", "A failed save leaves the ending and retry available")
	game.profile._path = path
	click("ContinueHunting")
	var saved := Game.Profile.new(path)
	var snapshot := saved.expedition_checkpoint()
	check(saved.data.borg_ending == "complete" and snapshot.position == at and snapshot.game.elapsed == elapsed,
		"The ending marker and the active hunt snapshot are saved together")
	check(not paused and game.hud.visible and game.mode == Game.Mode.PLAYING and game.hero.position == at
		and game.regions.count == 1, "Continuing returns to the same place and the same first region")
	game.sync_hud()
	await shot("08-continue", 32)
	game.open_visit("hearth")
	check(not game.hub.borg_ending_offer, "The campaign ending does not repeat")
	press("Chronicle")
	for id in [Dialogue.CAMPFIRE, "recruit_lina_done", "after_borg", Dialogue.DOZING]:
		check(game.hub.find_child("Replay_" + id, true, false) != null, "Replay entry exists for " + id)
	check(saved.data.dialogue_history.after_borg == 1, "The dialogue choice survives reload")

	game.free()
	Scratch.clear(scratch)
	print("MS-C01 checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))

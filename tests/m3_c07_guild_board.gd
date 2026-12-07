extends SceneTree

const Game := preload("res://game.gd")
const Scratch := preload("test_scratch.gd")
const Main := preload("res://main.tscn")

var game: Game
var checks := 0
var failures := 0
var capture := ""
var scratch := ""
var captured_frames := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func press(id: String) -> void:
	var button := game.hub.find_child(id, true, false) as Button
	check(button != null and not button.disabled, "Enabled control: " + id)
	if button != null and not button.disabled:
		button.pressed.emit()


func shot(name: String) -> void:
	if capture.is_empty():
		return
	for frame in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	check(frame.get_size() == Vector2i(1280, 720), "Native game viewport")
	check(frame.save_jpg(capture.path_join(name + ".jpg"), 0.87) == OK, "Saved " + name)


func visible_copies(id: String, place: String) -> int:
	var resident: Node3D = game.town._residents[place]
	var squad = game.combat.companions
	var follower: Node3D = squad.members[id].body if squad != null and squad.members.has(id) else null
	return int(resident.is_visible_in_tree()) + int(follower != null and follower.is_visible_in_tree())


func walk_with_valen() -> void:
	if capture.is_empty():
		return
	Input.action_press("east")
	for frame in 90:
		await process_frame
		game.step_simulation(1.0 / 30.0)
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		if image.save_jpg(capture.path_join("walk/frame-%03d.jpg" % frame), 0.85) == OK:
			captured_frames += 1
	Input.action_release("east")
	check(captured_frames == 90, "90 real gameplay frames")


func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture="):
			capture = arg.trim_prefix("--capture=")
			DirAccess.make_dir_recursive_absolute(capture.path_join("walk"))
	root.size = Vector2i(1280, 720)
	root.content_scale_size = root.size
	scratch = Scratch.create("m3-c07")
	var path := scratch.path_join("save.json")
	game = Main.instantiate()
	game.profile = Game.Profile.new(path)
	game.words = Game.VillageText.new("ko")
	game.audio.playback_enabled = false
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	var profile := game.profile
	check(profile.recruit_state("valen") == "available" and profile.recruit_state("lina") == "locked", "New save has Valen first")
	game.record_event("mini_kill", Game.Profile.TRAINING_TARGET)
	check(profile.recruit_state("valen") == "available", "Earlier kill does not count")
	game.open_visit("guild")
	check(game.hub.visible and paused, "Normal guild interaction opens the paused board")
	var first := game.hub.find_child("Recruit_valen", true, false) as Button
	var hunt := game.hub.find_child("Quest_borg", true, false) as Button
	var next_hunt := game.hub.find_child("Quest_mirage", true, false) as Button
	var sealed := game.hub.find_child("Quest_seal_room", true, false) as Button
	var difficulty := game.hub.find_child("Difficulty_normal", true, false) as Button
	check(hunt != null and next_hunt != null and sealed != null and difficulty != null and first != null
		and next_hunt.disabled and sealed.disabled and hunt.get_index() < next_hunt.get_index()
		and next_hunt.get_index() < sealed.get_index()
		and sealed.get_index() < difficulty.get_parent().get_index()
		and difficulty.get_parent().get_index() < first.get_parent().get_index(),
		"Locked destinations are grouped with hunts above difficulty and recruitment")
	if hunt != null:
		hunt.grab_focus()
	await shot("01-guild-board")
	if not capture.is_empty():
		var entries := game.hub.find_child("Entries", true, false) as ScrollContainer
		entries.scroll_vertical = int(entries.get_v_scroll_bar().max_value)
		await shot("06-guild-recruitment")
	press("Recruit_valen")
	check(profile.recruit_state("valen") == "active" and game.combat.companions != null
		and game.combat.companions.members.has("valen"), "Acceptance brings Valen along immediately")
	var valen_home: Node3D = game.town._residents.guild
	var valen_home_position := valen_home.position
	check(visible_copies("valen", "guild") == 1 and not valen_home.visible,
		"Accepting training leaves one visible Valen, the follower")
	game.town.set_night(true)
	game.town.set_night(false)
	check(visible_copies("valen", "guild") == 1 and not valen_home.visible,
		"Dawn does not bring back a resident who is following")
	check(Game.Profile.new(path).recruit_state("valen") == "active", "Acceptance persists")
	check(not profile.accept_recruit("valen") and not profile.finish_recruit("valen"), "No duplicate acceptance or premature claim")
	check(profile.data.accepted_hunt == "", "Recruitment does not overwrite the chosen hunt")
	game.close_visit()
	await walk_with_valen()
	var alpha
	for target in game.bosses.active:
		if target.id == Game.Profile.TRAINING_TARGET:
			alpha = target
			break
	if alpha == null:
		alpha = game.bosses._spawn(game, game.bosses.encounters.minibosses[0], false, 0)
	game.bosses.hit(game, alpha, alpha.hp * 2.0, Vector3.ZERO, 1.0, true)
	check(Game.Profile.new(path).recruit_state("valen") == "ready", "Training kill and ready status saved together")
	game.town.start(game.words, "guild")
	game.open_visit("guild")
	press("Recruit_valen")
	check(game.hub.reading_dialogue and game.hub.dialogue.id == "recruit_valen_done", "Report opens S7")
	press("DialogueNext")
	await shot("02-valen-s7")
	press("DialogueNext")
	check(profile.recruit_state("valen") == "complete" and profile.data.dialogue_history.has("recruit_valen_done")
		and not profile.finish_recruit("valen"), "S7 unlocks Valen and is recorded once")
	check(game.hub.find_child("Recruit_valen", true, false) == null and game.quest_companion.is_empty(),
		"Unlock ends the training escort; the next daily signal is the only route to run recruitment")
	check(visible_copies("valen", "guild") == 1 and valen_home.visible and valen_home.position == valen_home_position,
		"Unlocked but not joined Valen returns to his original guild spot")
	game.close_visit()

	check(profile.recruit_state("lina") == "locked", "No Lina request before the Borg hunt")
	var borg := game.bosses._spawn(game, game.bosses.prey_rows[profile.boss_id], true, 0, true)
	game.bosses.hit(game, borg, borg.hp * 2.0, Vector3.ZERO, 1.0, true)
	check(profile.stock(Game.Profile.CAMPFIRE_MEAT) == 2, "Real Borg rewards include neck meat for S9")
	game.open_visit("guild")
	press("Recruit_lina")
	check(profile.recruit_state("lina") == "ready", "After Borg, accept Lina's request on the same board")
	game.close_visit()
	game.town.start(game.words, "hearth")
	game.open_visit("hearth")
	check(game.hub.visible and game.hub.find_child("RecruitCampfire", true, false) == null, "No campfire before dawn")
	game.close_visit()
	game.elapsed = float(Game.DayClock.RULES.day_clock.dawn_at_sec)
	game._update_day_clock()
	game.open_visit("hearth")
	press("RecruitCampfire")
	check(game.hub.reading_dialogue and game.hub.dialogue.scene.has("still"), "Dawn opens S9 and its still")
	await shot("03-lina-s9")
	game.hub._back()
	check(profile.stock(Game.Profile.CAMPFIRE_MEAT) == 2 and profile.recruit_state("lina") == "ready", "Closing S9 spends nothing")
	press("RecruitCampfire")
	var remaining := 20
	while game.hub.reading_dialogue and game.hub.dialogue.id != "after_borg" and remaining > 0:
		press("DialogueNext")
		remaining -= 1
	var saved := Game.Profile.new(path)
	check(game.hub.reading_dialogue and game.hub.dialogue.id == "after_borg" and saved.recruit_state("lina") == "complete"
		and saved.stock(Game.Profile.CAMPFIRE_MEAT) == 1 and saved.data.dialogue_history.has("recruit_lina_done"), "S9 consumes one meat and unlocks Lina in one save")
	check(not profile.finish_recruit("lina") and profile.stock(Game.Profile.CAMPFIRE_MEAT) == 1, "No second reward or charge")
	game.close_visit()
	game.town.start(game.words, "guild")
	game.open_visit("guild")
	check(game.hub.find_child("Recruit_lina", true, false) == null and game.quest_companion.is_empty(),
		"Lina's unlock does not bypass her daily signal")
	var lina_home: Node3D = game.town._residents.inn
	check(visible_copies("lina", "inn") == 1 and lina_home.visible and valen_home.visible,
		"Unlocked residents stay in town until their signal")
	game.close_visit()
	game.finish(false)
	game.restart()
	saved = Game.Profile.new(path)
	check(game.mode == Game.Mode.PLAYING and game.quest_companion.is_empty()
		and game.companion_events.joined.is_empty()
		and saved.recruit_state("valen") == "complete" and saved.recruit_state("lina") == "complete",
		"New run retains the unlocks but not the old assignments")
	check(visible_copies("lina", "inn") == 1 and lina_home.visible,
		"Restart keeps Lina resident until her signal")
	game.free()
	Scratch.clear(scratch)
	print("M3-C07 checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))

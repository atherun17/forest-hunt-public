extends SceneTree

const Game := preload("res://game.gd")
const Dialogue := preload("res://village_dialogue.gd")
const Portrait := preload("res://dialogue_portrait.gd")
const Scratch := preload("test_scratch.gd")

var checks := 0
var failures := 0
var capture_dir := ""
var arena: Game


func _initialize() -> void:
	run.call_deferred()


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)


func find_node(id: String) -> Node:
	return arena.hub.find_child(id, true, false)


func press(id: String) -> void:
	var button := find_node(id) as Button
	check(button != null and not button.disabled, "Usable button: " + id)
	if button != null:
		button.pressed.emit()


func click(id: String) -> void:
	var button := find_node(id) as Button
	check(button != null and not button.disabled, "Clickable button: " + id)
	if button == null:
		return
	var where := button.get_global_rect().get_center()
	for pressed in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.pressed = pressed
		mouse.position = where
		root.push_input(mouse)


func action(id: String) -> void:
	var input := InputEventAction.new()
	input.action = id
	input.pressed = true
	root.push_input(input)


func visit(place: String) -> void:
	arena.town.start(arena.words, place)
	arena.forest.stream_at(arena.hero.position)
	arena.town.interacted.emit(place)
	check(paused and arena.visiting == place, "Physical facility pauses the field: " + place)


func capture(filename: String) -> void:
	if capture_dir.is_empty():
		return
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var screen := root.get_texture().get_image()
	check(screen.get_size() == Vector2i(1280, 720), "Screenshot size")
	check(screen.save_png(capture_dir.path_join(filename + ".png")) == OK, "Screenshot: " + filename)


func check_motive(repo: String) -> void:
	var packaged := "res://data/motive_ko.json"
	var original := repo.path_join("docs/story/motive_ko.json")
	# The dedicated base predates PR #420. Pin its merged blob until the
	# original is present in the checkout, then compare the two files directly.
	var expected := FileAccess.get_sha256(original) if FileAccess.file_exists(original) else \
		"a38591870fbda2436f835cb6497601c804c9713abbeee15c1f1b54f8ce1e4b17"
	check(FileAccess.get_sha256(packaged) == expected, "Motive package matches the merged author file byte for byte")

	var s2 := Dialogue.motive_scene("s2_first_morning", [])
	var s2_playback := Dialogue.new("s2_first_morning", s2)
	var places: Array[String] = []
	for index in s2.beats.size():
		if s2_playback.current().has("place"):
			places.append(s2_playback.current().place)
		s2_playback.advance()
	check(s2.stops and places == ["inn", "stone"], "S2 keeps the inn and wardstone beats in order")

	var s3 := Dialogue.motive_scene("s3_guild_notice", [])
	check(s3.beats[0].place == "guild" and s3.beats.back().objective == "북동 목초지의 흔적 따라가기",
		"S3 keeps the guild beat and the first objective")

	var s6_with := Dialogue.motive_scene("s6_borg_flees", ["valen"])
	var s6_without := Dialogue.motive_scene("s6_borg_flees", [])
	var s6_other := Dialogue.motive_scene("s6_borg_flees", ["lina"])
	check(not s6_with.stops and s6_with.beats.size() == 2 and s6_with.beats[1] == s6_with.if_side.valen[0],
		"S6 player and Valen branch comes from the caller")
	check(s6_without.beats.size() == 2 and s6_without.beats[0] == s6_with.beats[0]
		and s6_without.beats[1] == s6_with.if_not_side[0] and s6_other.beats == s6_without.beats,
		"S6 without Valen keeps the common beat and takes the absent branch")
	s6_with.beats[1].line = "test"
	check(Dialogue.motive_scene("s6_borg_flees", ["valen"]).beats[1] == s6_with.if_side.valen[0],
		"Editing a selected branch cannot change the catalog or its branch metadata")

	var s10 := Dialogue.motive_scene("s10_dozing", [])
	check(s10.beats.back().has("caption") and s10.teaser == "갈대 둑 너머로 무거운 발자국이 이어진다.",
		"S10 keeps the closing caption and teaser")
	check(Dialogue.motive_scene("missing", []).is_empty(), "Unknown motive scene returns no script")


func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="):
			capture_dir = arg.trim_prefix("--capture-dir=")
	if not capture_dir.is_empty():
		root.content_scale_size = Vector2i(1280, 720)
		root.size = root.content_scale_size
		DirAccess.make_dir_recursive_absolute(capture_dir)

	var scratch := Scratch.create("m2-c08")
	var path := scratch.path_join("village.json")
	var old_path := scratch.path_join("old.json")
	var file := FileAccess.open(old_path, FileAccess.WRITE)
	file.store_string('{"heard_hunts":["borg","borg"],"gold":13}')
	file.close()
	var old := Game.Profile.new(old_path)
	check(old.data.dialogue_history == {"after_borg": -1} and old.data.heard_hunts == ["borg"]
		and old.data.gold == 13, "Old saves restore one replay entry and preserve the wallet")

	arena = preload("res://main.tscn").instantiate() as Game
	arena.profile = Game.Profile.new(path)
	arena.words = Game.VillageText.new("ko")
	arena.audio.playback_enabled = false
	root.add_child(arena)
	current_scene = arena
	arena.form_ui._pick_weapon("sword")
	arena.set_physics_process(false)
	await process_frame

	var repo := ProjectSettings.globalize_path("res://").path_join("..")
	check_motive(repo)
	var authored: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(repo.path_join("docs/story/stone_talks_ko.json")))
	var scene := Dialogue.find_scene("after_borg", arena.words)
	check(scene == authored.after_borg, "Playable Korean scene preserves the author's JSON fields and text")
	check(not Dialogue.STONE_TALKS.data.has("zone_reed") and not Dialogue.STONE_TALKS.data.has("after_mirage"),
		"Deferred scenes are outside the runtime catalog")
	check(Dialogue.find_scene("after_borg", Game.VillageText.new("en")) == scene,
		"The author?s Korean chapter remains available before English translation")

	visit("guild")
	press("Talk")
	var portrait := find_node("DialoguePortrait") as Portrait
	check(arena.hub.reading_dialogue and portrait != null and portrait.texture.resource_path.ends_with("stand_valen_base.png"),
		"NPC opens the original text and expression")
	check(find_node("DialogueBackdrop") is ColorRect, "NPC dialogue dims the field behind the portrait")
	check((find_node("DialogueLine") as Label).text.replace("\u2060", "") == Dialogue.NPC_LINES.data.valen.first[0],
		"First talk displays the authored NPC line")
	await capture("town-dialogue")
	for speaker: String in Portrait.SPEAKERS:
		for expression: String in Portrait.EXPRESSIONS:
			portrait.show_speaker(speaker, expression, Rect2(-800, 0, 800, 720))
			check(portrait.texture.resource_path.ends_with("stand_%s_%s.png" % [speaker, expression]),
				"Expression resolves: %s/%s" % [speaker, expression])
	portrait.show_speaker("valen", "unknown", Rect2(-800, 0, 800, 720))
	check(portrait.texture.resource_path.ends_with("stand_valen_base.png"), "Unknown expression falls back to base")
	action("ui_cancel")
	check(not arena.hub.reading_dialogue and arena.profile.data.dialogue_history.is_empty() and paused,
		"Back cancels without recording and leaves the facility open")
	action("ui_cancel")
	check(not paused, "Closing the facility resumes play")

	var expressions: Array = []
	for expression: String in Portrait.EXPRESSIONS:
		expressions.append({"speaker": "valen", "line": expression, "expression": expression})
	visit("guild")
	arena.hub.dialogue = Dialogue.new("fixture", {"name": "Fixture", "beats": expressions}, true)
	arena.hub.refresh()
	for index in expressions.size():
		var node := find_node("DialoguePortrait") as Portrait
		check(node != null and node.texture.resource_path.ends_with("stand_valen_%s.png" % expressions[index].expression),
			"The dialogue box shows the authored expression on each beat")
		press("DialogueNext")
	press("CloseDrawer")

	arena.profile.data.codex_kills.borg = 1
	arena.day_phase = "night"
	visit("hearth")
	check(arena.hub.dawn_dialogue.is_empty(), "A hunt win cannot start the special dialogue outside dawn")
	press("Chronicle")
	check(find_node("ChronicleEmpty") != null and find_node("Replay_after_borg") == null,
		"Chronicle hides unread chapters")
	press("CloseDrawer")
	press("CloseDrawer")

	arena.day_phase = "dawn"
	visit("hearth")
	check(arena.hub.dawn_dialogue == "borg", "First post-hunt dawn offers Borg dialogue")
	press("Talk")
	check(find_node("DialoguePortrait") == null and (find_node("DialogueLine") as Label).text.replace("\u2060", "") == scene.beats[0].caption,
		"A caption has no speaking portrait")
	action("interact")
	check(arena.hub.dialogue.current() == scene.beats[1], "The interact key advances one beat")
	press("DialogueNext")
	var pads := Vector4(60, 10, 40, 10)
	arena.hub.fit_safe_area(pads)
	await process_frame
	var active_portrait := find_node("DialoguePortrait") as Portrait
	var safe := Rect2(Vector2(pads.x, pads.y), root.get_visible_rect().size - Vector2(pads.x + pads.z, pads.y + pads.w))
	var skip := find_node("DialogueSkip") as Button
	check(safe.encloses(active_portrait.get_global_rect()) and not active_portrait.get_global_rect().intersects(arena.hub.get_global_rect()),
		"Portrait remains inside the landscape safe area and clear of the drawer")
	check(safe.encloses(skip.get_global_rect()) and skip.size.y >= 48, "Skip is accessible inside the touch safe area")
	await capture("dawn-dialogue")
	for index in range(3, scene.beats.size() + 1):
		press("DialogueNext")
	check(arena.hub.dialogue.awaiting_choice() and find_node("DialogueChoice1") != null, "Authored choice opens after the final beat")
	action("interact")
	check(arena.hub.dialogue.awaiting_choice(), "Interact does not silently pick a choice")
	await capture("dawn-choice")
	if capture_dir.is_empty():
		press("DialogueChoice1")
	else:
		await process_frame
		click("DialogueChoice1")
	check(arena.hub.dialogue.choice == 1 and arena.hub.dialogue.current().line == scene.choice[1].line,
		"Selected choice displays its authored line")
	press("DialogueNext")
	check(arena.hub.dialogue.current() == scene.choice[1].react[0], "Choice leads to its own reaction")
	for index in scene.choice[1].react.size():
		press("DialogueNext")
	check(paused and not arena.hub.reading_dialogue and arena.hub.dawn_dialogue.is_empty(), "Completion returns to wardstone services")
	check(arena.profile.data.heard_hunts == ["borg"] and arena.profile.data.dialogue_history == {"after_borg": 1},
		"Completion commits the hunt and selected branch once")

	press("Talk")
	press("DialogueSkip")
	var sera_first := Dialogue.town_npc_id("hearth", "first")
	check(arena.profile.data.dialogue_history.get(sera_first) == -1, "Explicit skip makes the short talk replayable")
	press("CloseDrawer")
	arena.profile = Game.Profile.new(path)
	visit("hearth")
	check(arena.hub.dawn_dialogue.is_empty(), "Reloaded profile has consumed the dawn event")
	var saved := FileAccess.get_file_as_string(path)
	press("Chronicle")
	check(find_node("Replay_after_borg") != null and find_node("Replay_" + sera_first) != null, "Replay entries survive reload")
	await capture("wardstone-chronicle")
	press("Replay_after_borg")
	for index in scene.beats.size():
		press("DialogueNext")
	check(not arena.hub.dialogue.awaiting_choice() and arena.hub.dialogue.current().line == scene.choice[1].line,
		"Replay follows the original branch")
	await capture("chronicle-replay")
	for index in scene.choice[1].react.size() + 1:
		press("DialogueNext")
	check(arena.hub.chronicle_open and find_node("Replay_after_borg") != null
		and FileAccess.get_file_as_string(path) == saved, "Replay returns to the chronicle without a save or award")
	press("CloseDrawer")
	press("CloseDrawer")

	var retry_dir := scratch.path_join("retry")
	var retry_path := retry_dir.path_join("village.json")
	arena.profile = Game.Profile.new(retry_path)
	arena.profile.data.codex_kills.borg = 1
	visit("hearth")
	press("Talk")
	press("DialogueSkip")
	check(arena.hub.reading_dialogue and arena.profile.data.heard_hunts.is_empty()
		and arena.profile.data.dialogue_history.is_empty(), "A failed skip save leaves the scene open and unrecorded")
	DirAccess.make_dir_absolute(retry_dir)
	press("DialogueSkip")
	check(Game.Profile.new(retry_path).data.dialogue_history == {"after_borg": -1},
		"Retry saves a skipped scene without selecting a branch")
	press("Chronicle")
	press("Replay_after_borg")
	for index in scene.beats.size():
		press("DialogueNext")
	check(arena.hub.dialogue.awaiting_choice(), "A skipped scene can be explored later")
	press("DialogueChoice0")
	press("CloseDrawer")
	check(Game.Profile.new(retry_path).data.dialogue_history == {"after_borg": -1},
		"A branch explored only in replay does not change the save")

	press("CloseDrawer")
	press("CloseDrawer")
	visit("guild")
	press("Talk")
	check(arena.hub.dialogue.id == Dialogue.town_npc_id("guild", "first"), "Closing a first greeting leaves it unread")
	press("DialogueNext")
	check(arena.hub.dialogue.current().line == Dialogue.NPC_LINES.data.valen.first[1], "First talk advances to the second authored line")
	press("DialogueNext")
	check(arena.profile.has_seen_facility_greeting("guild"), "Finishing first talk marks the facility visited")
	press("CloseDrawer")
	visit("guild")
	press("Talk")
	check(arena.hub.dialogue.current().line == Dialogue.NPC_LINES.data.valen.after_borg[0], "Borg news is delivered after the introduction")
	press("DialogueNext")
	press("Talk")
	var returning: String = Dialogue.NPC_LINES.data.valen.idle[0]
	check((find_node("DialogueLine") as Label).text.replace("\u2060", "") == returning, "Repeat talk displays idle dialogue after the news")
	press("DialogueNext")
	press("CloseDrawer")
	visit("hearth")
	press("Chronicle")
	press("Replay_" + Dialogue.town_npc_id("guild", "idle"))
	check((find_node("DialogueLine") as Label).text.replace("\u2060", "") == returning, "Chronicle replays the exact idle line")
	press("CloseDrawer")
	press("CloseDrawer")
	press("CloseDrawer")

	arena.free()
	Scratch.clear(retry_dir)
	Scratch.clear(scratch)
	print("M2-C08 dialogue checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))

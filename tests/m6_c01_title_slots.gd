extends SceneTree

const Entry := preload("res://prologue/entry.gd")
const Game := preload("res://game.gd")
const Slots := preload("res://save_slots.gd")
const Title := preload("res://ui/title_screen.gd")
const TitleBuild := preload("res://title_build.gd")
const Checkpoint := preload("res://expedition_checkpoint.gd")
const Scratch := preload("test_scratch.gd")

var failures := 0
var count := 0
var scratch: String
var capture_dir := ""


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="):
			capture_dir = arg.trim_prefix("--capture-dir=")
	scratch = Scratch.create("m6-c01")
	node_added.connect(_freeze_field)
	check(not TitleBuild.combat_arena_enabled(), "default build leaves the combat arena off")
	await _check_title_and_slots()
	await _check_legacy()
	_check_unreadable()
	_close_scene()
	Scratch.clear(scratch)
	print("%d/%d title and save-slot checks passed" % [count - failures, count])
	quit(0 if failures == 0 else 1)


func _check_title_and_slots() -> void:
	var entry := _open_title()
	var title := _title()
	check(_button(title, "NewGame").text == "새로 하기" and _button(title, "Continue").disabled,
		"fresh title offers New Game and disables Continue")
	check(title.find_child("OpenTestArena", true, false) == null, "default title has no arena button")
	await _capture("01-title")
	_press(title, "Settings")
	var slider := title.content.get_node("MusicVolume") as HSlider
	slider.value = 0.29
	var cfg := ConfigFile.new()
	check(cfg.load(scratch.path_join("audio.cfg")) == OK and is_equal_approx(cfg.get_value("volume", "music"), 0.29),
		"title Settings writes the existing shared audio format")
	_press(title, "Back")
	_press(title, "Credits")
	check(_contains_text(title.content, "유성력 412년 제작팀")
		and _contains_text(title.content, "게임 제작 · 타이틀 그림 · 로고")
		and _contains_text(title.content, "Source Han Serif K Bold")
		and _contains_text(title.content, "pzUH")
		and not _contains_text(title.content, "M4-A17"),
		"Credits names the production, font and menu art contributors")
	check(title.page == Title.Page.CREDITS
		and _contains_text(title.content, "SIL Open Font License 1.1 · 2.003R")
		and _contains_text(title.content, "Free Fantasy Game GUI · CC0 1.0"),
		"Credits retains the logo font version and both licenses")
	await _capture("06-credits")
	_press(title, "Back")

	var positions: Array[Vector3] = []
	for slot in range(1, Slots.COUNT + 1):
		if slot != 1:
			entry = _open_title()
		title = _title()
		_press(title, "NewGame")
		if slot == 2: title.chosen_name.text = "하루"
		for index in range(1, Slots.COUNT + 1):
			check(_button(title, "Slot%d" % index).disabled == (index < slot),
				"new game %d: slot %d has the correct availability" % [slot, index])
		_press(title, "Slot%d" % slot)
		var selected := Slots.Profile.new(entry.slots.path_for(slot))
		check(entry.has_node("Cradle") and selected.has_save()
			and selected.data.player_name == ("하루" if slot == 2 else "예준")
			and selected.data.get("prologue_complete") == false,
			"new game %d opens the prologue and persists its own new profile" % slot)
		if slot == 1:
			check(FileAccess.file_exists(scratch.path_join("village.json")), "fresh slot 1 writes village.json")
			entry = _open_title()
			title = _title()
			_press(title, "Continue")
			_press(title, "Slot1")
			check(entry.has_node("Cradle"), "Continue reopens an unfinished prologue")
		if not entry.has_node("Cradle"):
			return
		entry._finish_prologue()
		var game := await _field()
		if game == null:
			return
		game = await _check_motive_opening(game, slot)
		if game == null:
			return
		check(game.mode == Game.Mode.PLAYING and game.day == 1 and not paused
			and game.form_ui.chooser == null and game.blade.weapon_id == "sword",
			"new slot %d reaches Brent on day one without a chooser" % slot)
		if slot == 1:
			await _capture("04-start-brent")
			game.hud.screens.pause_menu()
			check(game.hud.screens.find_child("OpenTestArena", true, false) == null,
				"default pause menu hides the arena button")
			await _capture("05-start-pause")
			game.hud.screens.checkpoint_dialog(720.0, false)
			check(game.hud.screens.find_child("OpenTestArena", true, false) == null,
				"default checkpoint menu hides the arena button")
		game.elapsed = float(slot * 720)
		# This fixture jumps ahead to dawn after the earlier raids have finished.
		game.waves.wave = (Game.DayClock.daylight_slots() + 1) * slot
		game.waves.wins = game.waves.wave
		game.waves.salaries_paid = game.waves.wave
		game.hero.position.x += slot * 1.25
		positions.append(game.hero.position)
		game.inventory["slime_gel"] = slot
		game.pending_gold = slot * 13
		game.waves.checkpoint_due = true
		game._save_checkpoint_if_ready()
		var saved := Slots.Profile.new(entry_path(slot))
		var checkpoint := Checkpoint.available(saved)
		check(not checkpoint.is_empty() and checkpoint.game.elapsed == slot * 720.0
			and saved.data.gold == slot * 13, "slot %d saves a distinct expedition and wallet" % slot)

	for slot in range(1, Slots.COUNT + 1):
		_open_title()
		title = _title()
		_press(title, "Continue")
		for index in range(1, Slots.COUNT + 1):
			var saved_slot := _button(title, "Slot%d" % index)
			check(not saved_slot.disabled, "saved slot %d is available" % index)
		var selected_slot := _button(title, "Slot%d" % slot)
		check(selected_slot.text == "저장 칸 %d · 브렌트 %d일째" % [slot, slot + 1],
			"saved slot %d has its location and a single space on each side of the separator" % slot)
		if slot == 1:
			await _capture("02-save-slots")
		_press(title, "Slot%d" % slot)
		var game := await _field()
		if game == null:
			return
		check(game.mode == Game.Mode.PLAYING and not paused,
			"Continue %d enters the expedition directly (mode %s, paused %s)" % [slot, game.mode, paused])
		check(absf(game.elapsed - slot * 720.0) < 2.0 and game.inventory.get("slime_gel") == slot
			and game.profile.data.gold == slot * 13 and game.hero.position.is_equal_approx(positions[slot - 1]),
			"Continue %d restores its time %s, expedition material %s and wallet %s" % [
				slot, game.elapsed, game.inventory.get("slime_gel"), game.profile.data.gold])


func _check_motive_opening(game: Game, slot: int) -> Game:
	const Opening := preload("res://motive_opening.gd")
	var opening := game.get_node_or_null("BrentOpening") as Opening
	check(opening != null and game.mode == Game.Mode.OPENING and paused and game.elapsed == 0.0
		and game.waves == null and not game.hud.visible and not game.camp.sanctuary_ring.visible,
		"Brent opens before the clock and field marks")
	if opening == null:
		return null
	check(not opening._art.visible and opening._art.texture == null
		and not opening._speaker.visible and opening._speaker.text.is_empty()
		and not opening._place.visible and not opening._portrait.visible,
		"inn narration uses the live village alone and no speaker or place heading")
	var inn_frame := opening.landmark_frame()
	check(inn_frame.position.x == 24.0 and inn_frame.size.x > 0
		and inn_frame.end.x < opening._portrait_area(root.get_visible_rect().size).position.x,
		"inn facade uses the former illustration area while reserving the portrait")
	var places: Array[String] = ["inn"]
	opening.place_changed.connect(func(place: String) -> void: places.append(place))
	if slot == 1:
		var next := opening.find_child("Next", true, false) as Button
		next.pressed.emit()
		check(opening._speaker.visible and opening._place.visible
			and opening._portrait.visible and not opening._art.visible
			and opening._art.texture == null and opening.landmark_frame() == inn_frame,
			"Lina speaks with her portrait and the same unobstructed inn shot")
		for frame in 30:
			if opening._dialogue.id != Opening.MORNING:
				break
			next.pressed.emit()
		check(places == ["inn", "stone", "guild"] and paused and game.waves == null,
			"reading S2 moves from inn to Wardstone and then to guild while time is stopped")
	else:
		(opening.find_child("Skip", true, false) as Button).pressed.emit()
	var saved := Slots.Profile.new(entry_path(slot))
	check(saved.data.dialogue_history.has(Opening.MORNING)
		and saved.has_seen_facility_greeting("hearth") and not saved.data.dialogue_history.has(Opening.GUILD),
		"S2 records the Wardstone meeting before S3")
	if slot == 2:
		check(saved.set_camera_distance(1.0), "save the far field camera distance before reloading S3")
		_open_title()
		var title := _title()
		_press(title, "Continue")
		_press(title, "Slot2")
		game = await _field()
		if game == null:
			return null
		opening = game.get_node_or_null("BrentOpening") as Opening
	check(opening != null and opening._dialogue.id == Opening.GUILD and paused,
		"guild opens after S2 or resumes at the guild after reloading the slot")
	if opening == null:
		return null
	check(not opening._speaker.visible and not opening._place.visible
		and opening._art.visible and opening._art.texture == Opening.NOTICE_ART,
		"guild caption has no speaker heading but retains the existing wanted notice")
	var next := opening.find_child("Next", true, false) as Button
	var guild_scene := preload("res://village_dialogue.gd").motive_opening(Opening.GUILD)
	var goal: String = guild_scene.beats.back().objective
	for beat in 15:
		if opening._dialogue.is_last():
			break
		next.pressed.emit()
	check(not opening._dialogue.current().has("objective") and opening.field_goal == goal,
		"S3 ends on Valen's line and holds the authored objective for play")
	next.pressed.emit()
	saved = Slots.Profile.new(entry_path(slot))
	check(saved.data.dialogue_history.has(Opening.GUILD) and Opening.next_scene(saved).is_empty()
		and not paused and game.waves != null and game.elapsed == 0.0 and game.camp.sanctuary_ring.visible,
		"S3 saves before the field starts at zero and neither scene auto-plays again")
	check(game.hud.opening_goal == goal and game.hud.opening_goal_emphasis_left > 0.0,
		"first field frame receives the authored objective")
	game.sync_hud()
	var waves_ui = game.hud.wave_hud
	var goal_rect: Rect2 = waves_ui.goal_rect()
	var goal_width: float = waves_ui.goal_text_rect(waves_ui.goal_count(game.words)).size.x
	var first_size: int = waves_ui.goal_font_size(goal, goal_width)
	check(waves_ui.goal_caption(game.words) == goal and game.hud.move_caption().is_empty()
		and waves_ui.hud_plates().has(goal_rect), "opening goal starts in the field objective plate")
	game.hud._process(game.hud.OPENING_GOAL_FULL_SEC + game.hud.OPENING_GOAL_SETTLE_SEC * 0.5)
	check(waves_ui.goal_caption(game.words) == goal and not game.hud.move_caption().is_empty()
		and waves_ui.goal_rect() == goal_rect, "movement caption returns while the goal stays in place")
	game.hud._process(game.hud.OPENING_GOAL_SETTLE_SEC)
	check(waves_ui.goal_caption(game.words) == goal and waves_ui.goal_rect() == goal_rect
		and waves_ui.goal_font_size(goal, goal_width) < first_size,
		"the authored goal settles inside the same plate")
	var framing: Dictionary = Game.Waves.rules.day_clock
	var field_height := float(framing.camera_wide_height if slot == 2 else framing.camera_height)
	if game.form_progression:
		var far_height := float(framing.camera_hunt_far_height)
		field_height = far_height if slot == 2 else (float(framing.camera_close_height) + far_height) * 0.5
	var field_position := game.field_camera_target(game.hero.position)
	check(is_equal_approx(game.camera.size, field_height) and game.camera.position.is_equal_approx(field_position),
		"slot %d returns to the field camera after the landmark shot (height %.2f/%.2f, position %s/%s)" % [
			slot, game.camera.size, field_height, game.camera.position, field_position])
	game.hub.open_at(saved, game.words, "hearth")
	game.hub._open_chronicle()
	for id: String in [Opening.MORNING, Opening.GUILD]:
		game.hub._replay_dialogue(id)
		check(game.hub.dialogue != null and game.hub.dialogue.replay and game.hub.dialogue.id == id
			and not game.hub.dialogue.current().has("place"), "Wardstone Chronicle replays " + id)
	game.hub.hide()
	return game


func _check_legacy() -> void:
	_close_scene()
	Scratch.clear(scratch)
	DirAccess.make_dir_recursive_absolute(scratch)
	var legacy := entry_path(1)
	var bytes := "{\"gold\":47,\"first_expedition_settled\":true}"
	_write(legacy, bytes)
	_open_title()
	var title := _title()
	check(FileAccess.get_file_as_string(legacy) == bytes, "title leaves the old village.json bytes intact")
	_press(title, "Continue")
	check(not _button(title, "Slot1").disabled and _button(title, "Slot2").disabled
		and _button(title, "Slot3").disabled, "legacy wallet appears only in Continue slot 1")
	check(title.slots.read(1).profile.data.gold == 47 and title.slots.read(1).profile.settled_expeditions() == 1,
		"legacy wallet and its expedition history are readable")
	_press(title, "Slot1")
	var game := await _field()
	if game != null:
		check(game.profile.data.gold == 47 and game.profile.settled_expeditions() == 1,
			"Continue brings the legacy wallet and history into Brent")


func _check_unreadable() -> void:
	var slots := Slots.new(scratch)
	var path := slots.path_for(2)
	_write(path, "interrupted write")
	check(slots.read(2).state == Slots.State.UNREADABLE and slots.start_new(2) == null
		and FileAccess.get_file_as_string(path) == "interrupted write",
		"an unreadable slot cannot be overwritten by New Game")


func entry_path(slot: int) -> String:
	return Slots.new(scratch).path_for(slot)


func _open_title() -> Entry:
	_close_scene()
	var entry := (load(ProjectSettings.get_setting("application/run/main_scene")) as PackedScene).instantiate() as Entry
	entry.slots = Slots.new(scratch)
	root.add_child(entry)
	current_scene = entry
	_title().audio.settings_path = scratch.path_join("audio.cfg")
	return entry


func _close_scene() -> void:
	paused = false
	if is_instance_valid(current_scene):
		current_scene.free()
	for key in [Slots.ACTIVE_PATH, Slots.RESUME_SELECTED]:
		if has_meta(key):
			remove_meta(key)


func _field() -> Game:
	for frame in 12:
		await process_frame
		if current_scene is Game:
			return current_scene as Game
	check(false, "campaign enters the field")
	return null


func _freeze_field(node: Node) -> void:
	if node is Game:
		node.ready.connect(node.set_physics_process.bind(false), CONNECT_ONE_SHOT)


func _title() -> Title:
	return current_scene.get_node("TitleScreen") as Title


func _button(title: Title, id: String) -> Button:
	return title.content.get_node(id) as Button


func _press(title: Title, id: String) -> void:
	var button := _button(title, id)
	if not button.disabled:
		button.pressed.emit()


func _contains_text(parent: Node, phrase: String) -> bool:
	for child in parent.get_children():
		if child is Label and phrase in child.text:
			return true
		if _contains_text(child, phrase):
			return true
	return false


func _write(path: String, contents: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(contents)
	file.close()


func _capture(filename: String) -> void:
	if capture_dir.is_empty():
		return
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	check(image.get_size() == Vector2i(1280, 720), filename + " capture is 1280×720")
	check(image.save_webp(capture_dir.path_join(filename + ".webp"), true, 0.88) == OK,
		filename + " capture saved")


func check(condition: bool, label: String) -> void:
	count += 1
	if not condition:
		failures += 1
	print("%s %s" % ["PASS" if condition else "FAIL", label])

extends SceneTree

const Game := preload("res://game.gd")
const Main := preload("res://main.tscn")
const Map := preload("res://field_map.gd")
const Profile := preload("res://village_profile.gd")
const Checkpoint := preload("res://expedition_checkpoint.gd")
const Scratch := preload("test_scratch.gd")
const Words := preload("res://village_text.gd")

var capture_dir := ""
var checks := 0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(description)


func launch(profile: Profile, rendered := false, locale := "ko") -> Game:
	var game: Game = Main.instantiate() if rendered else Game.new()
	game.profile = profile
	game.words = Words.new(locale)
	game.audio.playback_enabled = false
	root.add_child(game)
	game.set_physics_process(false)
	if game.mode == Game.Mode.PICK_WEAPON:
		game.form_ui._pick_weapon("sword")
	return game


func shot(name: String) -> void:
	if capture_dir.is_empty():
		return
	for frame in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := capture_dir.path_join(name + ".webp")
	check(image.get_size() == Vector2i(1280, 720) and image.save_webp(path, true, 0.84) == OK,
		"Write the live 1280×720 frame to " + path)
	print("CAPTURE ", path, " ", image.get_size())


func set_language(game: Game, locale: String) -> void:
	game.words = Words.new(locale)
	game.hud.words = game.words


func check_board(game: Game, locale: String, expected: PackedStringArray) -> void:
	set_language(game, locale)
	game.open_visit("guild")
	check(game.hub.visible and paused, "The normal guild interaction opens the quest board")
	var borg := game.hub.find_child("Quest_borg", true, false) as Button
	check(borg != null and not borg.disabled, "Borg can still be accepted")
	var before: Dictionary = game.profile.data.duplicate(true)
	var i := 0
	for id in ["mirage", "ark_04", "seal_room"]:
		var row := game.hub.find_child("Quest_" + id, true, false) as Button
		check(row != null and row.disabled and row.text == expected[i], "Localized locked guild row: " + id)
		if row != null:
			# Even a stale callback may not accept a locked hunt or report a save error.
			row.pressed.emit()
		check(not game.profile.accept_hunt(id), "Profile rejects direct quest acceptance: " + id)
		i += 1
	check(game.profile.data == before and game.hub._notice_key.is_empty(), "Locked rows leave the save and board alone")


func check_frontier(game: Game) -> void:
	var border := Map.MEADOW.end.x - Map.HERO_MARGIN
	game.hero.position = Map.world(Vector2(border - 2.0, 24.0))
	Input.action_press("east")
	game.blade.dash_buffer = true
	for tick in 70:
		game.move_hero(1.0 / 60.0)
	Input.action_release("east")
	var uv := Map.local(game.hero.position)
	check(is_equal_approx(uv.x, border) and game.regions.allows(uv), "Walking and dashing hit the meadow boundary")
	check(not game.regions.allows(Vector2(80, 24)) and not game.regions.allows(Vector2(150, 24)),
		"Reedwood and Citadel positions stay inaccessible")
	check(game.forest.get_node("FrontierMist").visible and game.forest.get_node("FrontierVines").visible,
		"The movement boundary keeps its fog and vines")
	for spot in range(Map.INNER_SPOT_COUNT, Map.CREEP_SPOTS.size()):
		check(not game.enemies.creep_opened[spot], "Later camp is closed: %s" % spot)
	game.camera.position = game.field_camera_target(game.hero.position)
	game.sync_hud()


func defeat_borg(game: Game) -> void:
	game.bosses.trigger_final_boss(game)
	game.bosses.hit(game, game.bosses.active.back(), 10000000, Vector3.ZERO)


func capture_english(directory: String) -> void:
	var game := launch(Profile.new(directory.path_join("english.json")), true, "en")
	check_board(game, "en", ["Mistwater Reedwood / Mirage · Next Story", "Ruined Citadel / Akra · Next Story", "Sealed Chamber · Next Story"])
	await shot("02-guild-en")
	game.close_visit()
	defeat_borg(game)
	game.elapsed = 720.0
	game._update_day_clock()
	check_frontier(game)
	await shot("04-frontier-en")
	game.free()


func check_old_saves(directory: String) -> void:
	var path := directory.path_join("old-v4.json")
	var prior := Profile.new(path, true)
	check(prior.set_regions_for_testing(3) and prior.store_run_rewards(123, {"mirage_glow_scale": 4},
		{"borg": 1, "mirage": 1, "ark_04": 1}) and prior.accept_hunt("ark_04"), "Write a full-story wallet")
	var old_game := launch(prior)
	old_game.hero.position = Map.world(Vector2(146, 113))
	var state := Checkpoint.capture(old_game, 0)
	old_game.free()
	for route: Array in [["citadel", "ark_04"], ["reedwood", "mirage"], ["citadel", "borg"], ["meadow", "borg"]]:
		state.stage = route[0]
		state.target = route[1]
		check(prior.save_expedition_checkpoint(state), "Write an old active run: %s" % [route])
		var limited := Profile.new(path)
		check(Checkpoint.available(limited).is_empty(), "Later target, stage or position prevents resuming: %s" % [route])
		check(limited.expedition_checkpoint().stage == route[0], "Reading the save leaves the checkpoint payload intact")
		check(limited.data.open_region_count == 3 and limited.data.gold == 123 and limited.stock("mirage_glow_scale") == 4
			and limited.data.codex_kills.ark_04 == 1 and limited.data.accepted_hunt == "ark_04", "Keep old progress and wallet")
	var reopened := launch(Profile.new(path))
	check(reopened.mode == Game.Mode.PLAYING and reopened.expedition_stage == "meadow"
		and reopened.expedition_target == "borg" and reopened.regions.count == 1, "Continue from a later save starts a playable meadow run")
	reopened.free()
	var legacy_path := directory.path_join("old.json")
	var file := FileAccess.open(legacy_path, FileAccess.WRITE)
	file.store_string('{"gold":30,"codex_kills":{"borg":1},"accepted_hunt":"mirage"}')
	file.close()
	var legacy := Profile.new(legacy_path)
	check(legacy.data.open_region_count == 2 and legacy.pick_hunt() == "borg"
		and not legacy.stage_available("reedwood"), "A pre-region-count save only migrates its recorded progress")


func run() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		capture_dir = args[0]
	root.size = Vector2i(1280, 720)
	root.content_scale_size = root.size
	var directory := Scratch.create("ms-c03-next-story")
	var path := directory.path_join("village.json")
	var game := launch(Profile.new(path), not capture_dir.is_empty())
	check(game.profile.available_hunts() == ["borg"] and game.profile.stage_available("meadow")
		and not game.profile.stage_available("seal_room"), "Only meadow and Borg are offered on a new save")
	check_board(game, "ko", ["물안개 갈대숲 / 미라주 · 다음 이야기", "무너진 성채의 옛 터 / 아크라 · 다음 이야기", "봉인실 · 다음 이야기"])
	await shot("01-guild-ko")
	game.close_visit()
	defeat_borg(game)
	check(game.hunt_complete and game.hunted.borg == 1 and game.mode == Game.Mode.PLAYING, "Borg victory keeps the run going")
	check(game.profile.data.codex_kills.borg == 1 and game.regions.count == 1 and not game.profile.stage_available("reedwood")
		and not game.first_acquisitions.has("region:reedwood"), "Borg victory is recorded with no playable unlock or unlock notice")
	game.elapsed = 720.0
	game._update_day_clock()
	check(game.expedition_target == "borg" and not game.hunt_complete and game.profile.pick_hunt() == "borg",
		"The next day opens another Borg hunt")
	check_frontier(game)
	check(game.hud.region_label() == "물안개 갈대숲 방면 · 다음 이야기", "Korean directions identify the closed way")
	await shot("03-frontier-ko")
	set_language(game, "en")
	check(game.hud.region_label() == "Toward Mistwater Reedwood · Next Story", "English directions identify the closed way")
	var state := Checkpoint.capture(game, 0)
	check(game.profile.save_expedition_checkpoint(state) and not Checkpoint.available(Profile.new(path)).is_empty(),
		"A compatible meadow checkpoint remains resumable after Borg")
	game.free()
	paused = false
	if capture_dir.is_empty():
		var english := launch(Profile.new(directory.path_join("english.json")), false, "en")
		check_board(english, "en", ["Mistwater Reedwood / Mirage · Next Story", "Ruined Citadel / Akra · Next Story", "Sealed Chamber · Next Story"])
		english.close_visit()
		english.free()
	else:
		await capture_english(directory)
	check_old_saves(directory)
	Scratch.clear(directory)
	print("MS_C03_NEXT_STORY checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

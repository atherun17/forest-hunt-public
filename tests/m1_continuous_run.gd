extends SceneTree

const Game := preload("res://game.gd")
const Clock := preload("res://day_clock.gd")
const Map := preload("res://field_map.gd")
const Profile := preload("res://village_profile.gd")
const Words := preload("res://village_text.gd")
const Checkpoint := preload("res://expedition_checkpoint.gd")
const Wolves := preload("res://enemies.gd")
const Main := preload("res://main.tscn")

var failures := 0
var fixture := 0


func _initialize() -> void:
	call_deferred("_run")


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func _new_game(save: Profile = null) -> Game:
	fixture += 1
	var game := Main.instantiate() as Game
	game.profile = save if save != null else Profile.new("user://clock-test-%d.json" % fixture)
	game.rng.seed = 3357
	root.add_child(game)
	if game.mode == game.Mode.PICK_WEAPON:
		game.form_ui._pick_weapon("sword")
	return game


func _close_game(game: Game) -> void:
	paused = false
	game.free()


func _position_before(game: Game, raid: int) -> void:
	game.elapsed = (Clock.raid_day(raid) - 1) * 720.0 + 479.98
	game.waves.wave = raid - 1
	game.waves.real_time = game.elapsed
	game._update_day_clock()


func _labels(node: Node) -> PackedStringArray:
	var result := PackedStringArray()
	if node is Label or node is Button:
		result.append(node.text)
	for child in node.get_children():
		result.append_array(_labels(child))
	return result


func _run() -> void:
	var game := _new_game()
	check(game.mode == Game.Mode.PLAYING and game.day == 1 and game.level == 1 and not paused,
		"01. Fresh entry is a running day-one game")
	await physics_frame
	for _i in 12:
		await process_frame
	check(game.elapsed > 0.0, "01. The opening clock advances with no input")
	game.set_physics_process(false)
	game.step_simulation(30.0 - game.elapsed)
	check(game.waves.wave == 0 and game.waves.salaries_paid == 0 and game.profile.data.gold == 0,
		"01. The old 0:30 boundary starts no raid and pays nothing")
	check(game.waves.call_next() and game.waves.wave == 1 and game.waves.salaries_paid == 0,
		"01. A player call opens the raid; only victory pays")
	print("PASS CASE 01: fresh start and daylight raid")
	_close_game(game)

	game = _new_game()
	game.set_physics_process(false)
	var first_night := Clock.daylight_slots() + 1
	_position_before(game, first_night)
	check(game.day_phase == "day", "02. The night does not start before 8:00")
	game.step_simulation(0.02)
	check(game.day_phase == "night" and game.waves.wave == first_night - 1, "02. Nightfall cannot summon the raid")
	check(game.waves.call_next(), "02. The player can call the night raid")
	var first := game.waves.current_plan()
	var first_elites := _elite_count(game, first_night)
	var first_boss_hp := _boss_hp(game, first_night)
	check(game.day_phase == "night" and first.night and first.gate == Map.RAID_GATE_ID and first_boss_hp > 0.0,
		"02. The accepted night raid brings a major northeast raid with its own boss")
	check(game.waves.recall_window_active(), "02. Night raid allows the same major-raid recall")
	var second_night := first_night * 2
	_close_game(game)
	game = _new_game()
	game.set_physics_process(false)
	_position_before(game, second_night)
	game.waves.call_next()
	game.step_simulation(0.02)
	var second := game.waves.current_plan()
	check(game.day == 2 and game.waves.scaled_count(second) == roundi(game.waves.scaled_count(first) * 1.3),
		"02. Day-two nighttime regular count increases by 1.3")
	check(_elite_count(game, second_night) == first_elites + 1 and is_equal_approx(_boss_hp(game, second_night), first_boss_hp * 1.4),
		"02. Day-two night has an additional elite and 1.4x commander HP")
	check(game.waves.raid_hp_scale(second_night, false) <= game.waves.raid_hp_scale(first_night, false) * 1.1001,
		"02. Ordinary health is limited to 10 percent daily growth")
	print("PASS CASE 02: night arrival and escalation")
	_close_game(game)

	game = _new_game()
	game.set_physics_process(false)
	_position_before(game, first_night)
	game.waves.call_next()
	game.step_simulation(0.02)
	var camp_hp: float = game.camp.hp
	game.elapsed = 659.98
	game.step_simulation(0.02)
	var path: String = game.profile._path
	var saved := Checkpoint.available(game.profile)
	check(game.day_phase == "dawn" and saved.get("game", {}).get("elapsed", -1) == 660.0,
		"03. The dawn boundary durably records one continue point")
	check(game.waves.wave == first_night and not game.waves.can_call_next(), "03. A surviving raid still blocks the next call at dawn")
	game.step_simulation(59.0)
	check(game.waves.wave == first_night, "03. No raid starts during the entire dawn interval")
	_close_game(game)
	game = _new_game(Profile.new(path))
	game.set_physics_process(false)
	check(game.mode == Game.Mode.START and paused, "03. Reopening offers the durable checkpoint")
	game.hud.checkpoint_picked.emit()
	check(game.mode == Game.Mode.PLAYING and not paused and game.elapsed == 660.0 and game.day_phase == "dawn",
		"03. Continue starts immediately at the stored dawn")
	check(game.camp.hp <= camp_hp and _boss_hp(game, first_night) > 0.0,
		"03. The checkpoint restores surviving raids")
	print("PASS CASE 03: dawn and continue")
	_close_game(game)

	game = _new_game(Profile.new("user://clock-test-full-story.json", true))
	game.set_physics_process(false)
	game.profile.set_regions_for_testing(2)
	game.profile.accept_hunt("borg")
	game.profile.remember_difficulty("easy")
	game.earn_gold(140)
	game.reward_material("boar_tusk", 8, game.hero.position)
	game.reward_material("slime_gel", 6, game.hero.position)
	check(game.profile.buy("blueprints", "bp_volley"), "04. Fixture unlocks genuine workshop blueprint")
	game.level = 7
	game.levels = {"dagger": 3}
	game.awaken.rage = 1.0
	game.form_controls.acquire("moss_charm")
	game.form_controls.change_slice_artifact("moss_charm", 0)
	game.elapsed = 661.0
	game._update_day_clock()
	game._save_checkpoint_if_ready()
	var camera := game.camera
	var hero := game.hero
	var figure := game.figure
	game.camp.take_damage(10000.0)
	check(game.has_result and game.camp.hp == 0.0 and paused and game.hud.screens.mode == "result",
		"04. Wardstone destruction opens results")
	check(game.hud.materials.size() == 2 and game.profile.expedition_checkpoint().is_empty(),
		"04. Results record collected materials and game over clears the checkpoint")
	game.restart()
	if game.mode == game.Mode.PICK_WEAPON:
		game.form_ui._pick_weapon("sword")
	check(game.mode == Game.Mode.PLAYING and game.day == 1 and game.elapsed == 0.0 and game.level == 1 and not paused,
		"04. Closing the result restarts day 1 in the existing scene")
	check(game.hero == hero and game.figure == figure and game.camera == camera and game.levels.is_empty()
		and game.awaken.rage == 0.0 and game.artifact_gold() == 0 and "moss_charm" not in game.form_controls.slice_inventory,
		"04. Restart retains the scene and empties run growth")
	check(game.profile.stock("boar_tusk") == 8 and game.profile.stock("slime_gel") == 0 and game.profile.data.gold == 0 and game.profile.data.borg_blueprints.get("bp_volley") == true and game.permanent.is_empty()
		and game.regions.count == 2 and game.expedition_target == "borg" and game.difficulty_id == "easy",
		"04. Materials, workshop equipment, unlocks, quest and next difficulty survive; D16 gold resets")
	print("PASS CASE 04: death, results and same-scene restart")
	_close_game(game)

	game = _new_game()
	game.settle_frames = 0
	check(game.town.near_id() == "guild", "05. New run starts at the guild entrance")
	game.open_visit("guild")
	var elapsed := game.elapsed
	var wave := game.waves.wave
	game.hub._open_dialogue()
	await process_frame
	game.step_simulation(30.0)
	check(game.hub.reading_dialogue and paused and game.elapsed == elapsed and game.waves.wave == wave,
		"05. A facility and its dialogue both stop time and combat")
	game.hub._close_dialogue()
	game.close_visit()
	game.set_physics_process(false)
	game.step_simulation(0.1)
	check(game.elapsed > elapsed, "05. Leaving the facility resumes simulation")
	game.elapsed = 481.0
	game._update_day_clock()
	check(not game.town._residents.guild.visible and game.town.labels.guild.visible, "05. Residents go indoors and signs stay visible")
	game.open_visit("guild")
	check(game.hub.visible and paused, "05. Facilities open during the night")
	print("PASS CASE 05: facilities, dialogue and residents")
	_close_game(game)

	# The headless window defaults to a square, unlike the desktop encounter.
	var previous_window_size := root.size
	root.size = Vector2i(1280, 720)
	game = _new_game()
	game.set_physics_process(false)
	camera = game.camera
	hero = game.hero
	var initial := camera.size
	game.hero.position = Map.world(Vector2(32, 24))
	game.step_simulation(0.1)
	game.bosses.trigger_final_boss(game)
	check(camera == game.camera and hero == game.hero and is_equal_approx(initial, game.field_camera_height(Game.Profile.DEFAULT_CAMERA_DISTANCE)) and camera.size == initial,
		"06. Crossing the sanctuary keeps the default field camera while the boss is distant")
	game.hero.position = Map.world(game.hunt_trails.nest + Vector2(-4.4, -2.0))
	var borg := game.bosses.borg_body()
	game.camera.position = game.field_camera_target(hero.position)
	var field_pose := camera.transform
	game.step_simulation(0.1)
	check(borg != null and camera == game.camera and is_equal_approx(camera.size, initial)
		and camera.transform.is_equal_approx(field_pose),
		"06. Approaching Borg keeps the same field camera at the same distance and angle")
	game.hero.position = Map.camp_world()
	game.camera.position = game.field_camera_target(hero.position)
	field_pose = camera.transform
	game.step_simulation(0.1)
	var expected := field_pose.origin.lerp(game.field_camera_target(hero.position), 1.0 - exp(-Game.CameraRig.FOLLOW_RATE * 0.1))
	check(camera.position.is_equal_approx(expected) and camera.basis.is_equal_approx(field_pose.basis)
		and is_equal_approx(camera.size, initial), "06. Leaving the prey still uses the field camera")
	game.toggle_zoom()
	var wide := camera.size
	game.hero.position = Map.camp_world()
	game.step_simulation(0.1)
	check(camera.size == wide and wide > initial and game.camp.sanctuary_ring.visible and game.camp.nexus_node.visible,
		"06. Camera zoom and wardstone markers stay consistent")
	game.toggle_zoom()
	check(camera.size == initial, "06. Z returns to the saved field distance")
	print("PASS CASE 06: one camera and the Z shortcut")
	_close_game(game)
	root.size = previous_window_size

	for locale in ["ko", "en"]:
		game = _new_game()
		game.set_physics_process(false)
		game.words = Words.new(locale)
		game.hud.words = game.words
		game.open_visit("guild")
		var guild := _labels(game.hub)
		check(game.hub.find_child("Quest_borg", true, false) != null and game.hub.find_child("Difficulty_normal", true, false) != null,
			"07. Guild has quest acceptance and a persistent difficulty preference")
		game.close_visit()
		game.town.start(game.words, "inn")
		game.open_visit("inn")
		var inn := _labels(game.hub)
		game.close_visit()
		game.bosses.trigger_final_boss(game)
		for target in game.bosses.active.duplicate():
			if target.kind == "final":
				game.bosses._defeat(game, target)
		check(game.mode == Game.Mode.PLAYING and not paused and game.hunt_complete and game.hunted.borg == 1,
			"07. A real prey kill continues in the field")
		var hud := _labels(game.hud)
		for removed in ["출정하기", "더 남기", "아침까지 자기", "Start Run", "Stay longer", "Sleep until morning"]:
			check(removed not in guild and removed not in inn and removed not in hud, "07. Removed screen text is absent: " + removed)
		_close_game(game)
	print("PASS CASE 07: obsolete controls and flows removed in Korean and English")
	quit(1 if failures else 0)


func _elite_count(game: Game, raid: int) -> int:
	return game.pack.filter(func(foe): return foe is Wolves.Foe and foe.elite and foe.raid_wave == raid).size()


func _boss_hp(game: Game, raid: int) -> float:
	for boss in game.bosses.active:
		if boss.raid_wave == raid:
			return boss.max_hp
	return 0.0

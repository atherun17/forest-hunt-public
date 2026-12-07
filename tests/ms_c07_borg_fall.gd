extends SceneTree

const Game := preload("res://game.gd")
const Scratch := preload("test_scratch.gd")
const Dialogue := preload("res://village_dialogue.gd")
const TICK := 1.0 / 60.0
const TROPHY := "edeline_rune_core"

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var path := Scratch.create("ms-c07")
	var save := path.path_join("village.json")
	hunt(save, true)
	await process_frame
	hunt(save, false)
	await process_frame
	Scratch.clear(path)
	quit(1 if failures else 0)


func hunt(save: String, first: bool) -> void:
	Game.launch_next_run = true
	var game := preload("res://main.tscn").instantiate() as Game
	game.profile = Game.Profile.new(save)
	game.profile.data.seen_village_tutorial = true
	game.profile.data.auto_blade_enabled = false
	game.audio.playback_enabled = false
	root.add_child(game)
	current_scene = game
	game.form_controls.progression.raise_to(12)
	game.form_controls._publish_progress()
	game.set_physics_process(false)
	game.motive_field.set_process(false)
	game.settle_frames = 0
	paused = false
	game.clock = 16.0
	game.elapsed = 16.0
	game.waves.real_time = 16.0
	game.enemies.spawn_in = 3600.0
	game.hunt_trails.nest_revealed = true
	game.hero.position = Game.FieldMap.world(game.hunt_trails.nest)
	game.camera.position = game.field_camera_target(game.hero.position)
	game.bosses.trigger_final_boss(game)
	var borg := game.bosses.borg_body()
	var count := 0 if first else 1
	check(borg != null and game.profile.stock(TROPHY) == count, "on-screen hunt loads the saved trophy count")
	if borg != null:
		game.camera.position = game.field_camera_target(borg.position)
		var strike := Vector3.RIGHT
		game.bosses.hit(game, borg, borg.max_hp, strike)
		var fall := game.bosses.borg_fall
		check(fall != null and game.hunt_complete, "lethal damage begins the visible fall")
		check(game.profile.stock(TROPHY) == count + 1 and game.profile.data.borg_ending == "dawn",
			"lethal damage saves one trophy and the dawn ending")
		if fall != null:
			verify_fall(game, fall, first)
	current_scene = null
	game.free()


func verify_fall(game: Game, fall: Game.Bosses.BorgFall, first: bool) -> void:
	check(fall.first == first and is_equal_approx(fall.landing, 1.35 if first else 0.55),
		"the saved kill selects the first or short repeat fall")
	check(not game.pack.has(fall.core) and not game.bosses.is_targetable(fall.core),
		"the body leaves combat before landing")
	game.motive_field._process(TICK)
	check(not game.hud.loot_is_hunt and game.motive_field._scene.is_empty(), "reward and dialogue wait for landing")
	var field_height := game.camera.size
	var field_basis := game.camera.basis
	var elapsed := game.elapsed
	for i in 5:
		game._physics_process(TICK)
	check(is_equal_approx(game.elapsed - elapsed, 0.0 if first else 5.0 * TICK),
		"only the first clear stops the simulation for the opening five ticks")
	var after_stop := game.elapsed
	for i in (36 if first else 9):
		game._physics_process(TICK)
	check(is_equal_approx(game.elapsed - after_stop, 36.0 * TICK * 0.3 if first else 9.0 * TICK),
		"first clear slows the following 0.6 seconds, repeat runs at full speed")
	var resumed := game.elapsed
	game._physics_process(TICK)
	check(is_equal_approx(game.elapsed - resumed, TICK) and Engine.time_scale == 1.0,
		"the next tick restores full simulation speed before landing")
	# Bound the wait so a stalled fall is reported rather than hanging the suite.
	for i in ceili(fall.landing / TICK) + 2:
		if fall.age >= fall.landing:
			break
		game._physics_process(TICK)
	check(fall.age >= fall.landing, "fall reaches ground contact within the tick budget")
	if fall.age < fall.landing:
		return
	game._step_camera_distance(TICK)
	check(game.camera.size < field_height and game.camera.basis.is_equal_approx(field_basis),
		"last-blow zoom runs over the field camera without reframing")
	game.motive_field._process(TICK)
	check(game.hud.loot_is_hunt and not game.hud.loot_text.is_empty(), "trophy notice appears on landing")
	check(game.audio.av.last_route.key == "boss.borg.fall_land", "landing routes the dedicated dust and sound")
	var victory := game.motive_field._scene == Dialogue.MOTIVE_VICTORY
	check(victory if first else not victory and Dialogue.MOTIVE_VICTORY not in game.motive_field.pending(),
		"S8 starts on first landing and is absent on repeat")
	for i in ceili((fall.finish - fall.landing) / TICK) + 2:
		if game.bosses.borg_fall == null:
			break
		game._physics_process(TICK)
	check(game.bosses.borg_fall == null, "fall controller exits within the return tick budget")
	if game.bosses.borg_fall != null:
		return
	game._step_camera_distance(TICK)
	check(is_equal_approx(game.camera.size, field_height) and game.camera.basis.is_equal_approx(field_basis),
		"the last-blow zoom settles back to the field camera")
	var after_fall := game.elapsed
	game._physics_process(TICK)
	check(is_equal_approx(game.elapsed - after_fall, TICK) and Engine.time_scale == 1.0,
		"normal simulation continues after the fall controller exits")


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS ", label)
	else:
		failures += 1
		printerr("FAIL ", label)

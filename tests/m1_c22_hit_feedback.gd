extends SceneTree

const Game := preload("res://game.gd")
const Scratch := preload("test_scratch.gd")
const STEP := 1.0 / 60.0
const OPTIONS := ["damage_numbers_enabled", "screen_shake_enabled", "reduced_hitstop"]

var game: Game
var scratch: String
var checks := 0
var failures := 0
var case_id := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func fresh(locale := "en", save := "") -> void:
	if game != null:
		paused = false
		game.free()
	case_id += 1
	if save.is_empty():
		save = scratch.path_join("arena%d.json" % case_id)
	Game.launch_next_run = true
	game = preload("res://main.tscn").instantiate()
	game.profile = Game.Profile.new(save)
	game.words = Game.VillageText.new(locale)
	game.audio.playback_enabled = false
	# This fixture measures the retired bracelet hit feedback as well as shared effects.
	game.form_progression = false
	root.add_child(game)
	game.hud.focus_pause_ready = false
	game.set_physics_process(false)
	game.set_process(false)
	game.settle_frames = 0
	game.profile.set_auto_blade(false)
	game.defaults.crit_chance = 0.0
	game.rng.seed = 268
	game.hero.position = Game.FieldMap.world(Vector2(23, -12))
	game.camera.position = game.field_camera_target(game.hero.position)
	game.camera.look_at(game.hero.position + Game.FIELD_FOCUS_HEIGHT)
	game.waves.real_time = 45.0
	game.elapsed = 45.0
	for foe in game.pack.duplicate():
		if foe is Game.Enemies.Foe:
			game.enemies._remove_quietly(game, foe)


func spawn(offset := Vector3.BACK, hp := 100.0) -> Game.Enemies.Foe:
	var foe := game.enemies._spawn(game, "charging_stag", false, game.hero.position + offset)
	foe.hp = hp
	foe.max_hp = hp
	return foe


func blade_hit(foe: Node3D, stage := 1, dash := false) -> void:
	game.blade.chain = stage - 1
	game.blade.dash_direction = Vector3.BACK
	game.blade._strike(game, dash, foe)
	game.combat._advance_cuts(0.16, game)
	game.blade.interrupt(game)


func labels() -> Array[int]:
	var sizes: Array[int] = []
	for i in game.hit_pop.CAP:
		if game.hit_pop.active[i]:
			sizes.append(game.hit_pop.size_px[i])
	return sizes


func basic_and_feedback() -> void:
	fresh()
	var foe := spawn()
	blade_hit(foe)
	check(foe.hp < foe.max_hp, "real first sword strike")
	check(labels().is_empty() and game.hit_pop.spark_count() == 1, "ordinary sword shows spark without a number")
	check(game.hud._update_ordinary_bars(game.camera, game.clock) == 1, "ordinary health bar appears")
	check(game.hitstop_gap == 0.0 and game.hitstop_left == 0.0 and game.rig.trauma == 0.0, "ordinary sword adds no heavy feedback")
	check(foe.squash > 0.0 and foe.hurt > 0.0 and foe.shoved.length() > 0.0, "ordinary sword retains flash and shove")
	game.defaults.crit_chance = 1.0
	foe.hp = foe.max_hp
	blade_hit(foe)
	check(labels() == [34] and game.hitstop_gap == 0.5 and game.rig.trauma > 0.0, "first critical is big")
	game.enemies._remove_quietly(game, foe)
	var other := spawn(Vector3.BACK, 100.0)
	blade_hit(other)
	check(labels() == [34, 22] and game.hitstop_gap == 0.5, "same-tick critical still shows number at normal size")
	game.combat.starting_bracelet = {}
	for i in 29:
		game._physics_process(STEP)
	check(game.hitstop_gap > 0.0, "cooldown remains after 29 physics steps")
	game.damage_enemy(other, 1.0, Vector3.ZERO)
	check(labels().count(34) == 1, "critical before 0.5 sec does not re-trigger")
	game._physics_process(STEP)
	game.damage_enemy(other, 1.0, Vector3.ZERO)
	check(labels().count(34) == 2 and game.hitstop_gap == 0.5, "30th physics step permits big hit")


func feedback_lifetime_and_movement() -> void:
	fresh()
	var elite := spawn(Vector3.BACK, 500.0)
	elite.elite = true
	game.damage_enemy(elite, 10.0, Vector3.ZERO)
	game.damage_enemy(elite, 11.0, Vector3.ZERO)
	var hit_pop := game.hit_pop
	check(labels() == [22, 22] and hit_pop.lift[1] == hit_pop.STACK_LIFT, "nearby numbers stack for the same target")
	hit_pop._process(hit_pop.SPARK_LIFE + 0.01)
	check(hit_pop.spark_count() == 0 and labels().size() == 2, "sparks finish before hit numbers")
	hit_pop._process(0.5)
	check(labels().is_empty(), "number pool expires cleanly")
	game.enemies._remove_quietly(game, elite)
	var common := spawn()
	game.defaults.crit_chance = 1.0
	blade_hit(common, 3)
	check(game.hitstop_left > 0.0 and game.blade_hitstop, "the real sword critical queues cancellable hitstop")
	var elapsed := game.elapsed
	game._physics_process(STEP)
	check(game.elapsed == elapsed, "the simulation freezes while heavy hitstop is active")
	Input.action_press(&"east")
	game._physics_process(STEP)
	Input.action_release(&"east")
	check(game.hitstop_left == 0.0 and game.elapsed > elapsed and game.hitstop_gap > 0.0,
		"movement cancels sword hitstop without resetting the heavy-hit cooldown")


func bracelet_paths() -> void:
	for weapon in ["starter", "dagger", "slash", "orb", "ancient_lightning", "thorn_whip", "sylph_flame"]:
		fresh()
		game.elapsed = 340.0
		var offset := Vector3.BACK * (2.5 if weapon in ["starter", "orb"] else 1.5)
		if weapon == "thorn_whip":
			offset = Vector3.LEFT * 1.5
		var target := spawn(offset)
		if weapon != "starter":
			game.combat.starting_bracelet = {}
			game.levels = {weapon: 1}
		game.heading = 0.0
		for i in 50:
			game.waves.real_time += STEP
			game.combat.step(STEP, game)
			if target.hp < target.max_hp:
				break
		check(target.hp < target.max_hp, weapon + " damages the common enemy")
		check(labels().is_empty() and game.hitstop_left == 0.0, weapon + " has ordinary feedback")
		if weapon == "thorn_whip":
			var before: float = target.hp
			game.combat.magic._tick_bleeds(0.5, game)
			check(target.hp < before and labels().is_empty(),
				"thorn whip bleed is basic bracelet damage, separate from equipment bleed")


func ranked_feedback() -> void:
	fresh()
	var elite := spawn()
	elite.elite = true
	game.damage_enemy(elite, 14.999, Vector3.ZERO, 1.0, false, false)
	check(labels() == [22] and game.hitstop_gap == 0.0, "elite shows a number below threshold")
	game.damage_enemy(elite, 15.0, Vector3.ZERO, 1.0, false, false)
	check(labels() == [22, 34] and game.hitstop_gap == 0.5, "elite at 15% displays big number")
	var chief := spawn(Vector3.RIGHT)
	chief.den_chief = true
	game.damage_enemy(chief, 1.0, Vector3.ZERO, 1.0, false, false)
	check(labels() == [22, 34, 22], "den chief shows a normal number")
	game.bosses._spawn(game, game.bosses.encounters.minibosses[0], false, 0)
	var named = game.bosses.active.back()
	game.damage_enemy(named, 1.0, Vector3.ZERO)
	check(labels().size() == 4, "named miniboss shows a number")
	game.bosses.trigger_final_boss(game)
	var prey = game.bosses.active.back()
	var part = prey.parts[0]
	game.hitstop_gap = 0.0
	game.damage_enemy(part, part.max_hp * 0.1, Vector3.ZERO, 2.0)
	check(labels()[-1] == 34 and is_equal_approx(part.max_hp - part.hp, part.max_hp * 0.2),
		"boss part multiplier participates in heavy classification and actual HP removed")
	game.damage_enemy(part, part.max_hp, Vector3.ZERO, 2.0)
	check(part.hp <= 0.0, "part break is damage, not a kill")
	game.damage_enemy(prey, prey.max_hp * 0.02, Vector3.ZERO)
	check(labels()[-1] == 22, "prey body displays sub-threshold number")


func settings_round_trip() -> void:
	var save := scratch.path_join("impact.json")
	var file := FileAccess.open(save, FileAccess.WRITE)
	file.store_string('{"auto_blade_enabled":true,"damage_numbers_enabled":"false","screen_shake_enabled":1}')
	file.close()
	fresh("en", save)
	check(game.profile.data.damage_numbers_enabled and game.profile.data.screen_shake_enabled and not game.profile.data.reduced_hitstop,
		"old missing or malformed preferences use defaults")
	var checkpoint := Game.Checkpoint.capture(game, 0)
	check(game.profile.save_expedition_checkpoint(checkpoint), "write a live expedition checkpoint alongside options")
	game.defaults.crit_chance = 1.0
	var foe := spawn()
	game.damage_enemy(foe, 1.0, Vector3.ZERO)
	var normal_stop := game.hitstop_left
	game.rig.step(STEP)
	check(game.rig.written and labels() == [34], "precondition: active number and camera offset")
	game.hud.pause_game()
	var settings = game.hud.screens.sheet.get_children().filter(func(node):
		return node is Button and node.text == "Settings").front()
	settings.pressed.emit()
	for key in OPTIONS:
		var toggle := game.hud.screens.sheet.get_node(key) as CheckButton
		toggle.grab_focus()
		check(toggle.has_focus() and toggle.text == game.words.get_text("ui.pause." + key), "localized focusable toggle " + key)
		var key_event := InputEventKey.new()
		key_event.keycode = KEY_ENTER
		key_event.physical_keycode = KEY_ENTER
		key_event.pressed = true
		root.push_input(key_event)
		key_event.pressed = false
		root.push_input(key_event)
	check(not game.profile.data.damage_numbers_enabled and not game.profile.data.screen_shake_enabled and game.profile.data.reduced_hitstop,
		"keyboard actions write all three preferences through Settings")
	check(Game.Profile.new(save).expedition_checkpoint() == checkpoint, "settings preserve the exact checkpoint payload")
	check(labels().is_empty() and game.hit_pop.spark_count() > 0 and not game.rig.written and game.rig.trauma == 0.0,
		"turning numbers and shake off clears active numbers and camera offset, preserving sparks")
	game.hud.resume_game()
	game.hitstop_left = 0.0
	game.hitstop_gap = 0.0
	game.damage_enemy(foe, 1.0, Vector3.ZERO)
	check(labels().is_empty() and game.hit_pop.spark_count() > 0 and game.rig.trauma == 0.0 and game.hitstop_left < normal_stop,
		"accessibility toggles affect the next real critical independently")
	fresh("ko", save)
	check(not game.profile.data.damage_numbers_enabled and not game.rig.shake_enabled and game.profile.data.reduced_hitstop,
		"new arena loads saved options before combat")
	game.hud.pause_game()
	game.hud.screens.settings()
	var words := ["\uD53C\uD574 \uC22B\uC790", "\uD654\uBA74 \uD754\uB4E4\uB9BC", "\uD0C0\uACA9 \uBA48\uCDA4 \uC57D\uD558\uAC8C"]
	for i in OPTIONS.size():
		var toggle := game.hud.screens.sheet.get_node(OPTIONS[i]) as CheckButton
		check(toggle.text == words[i], "Korean option text: " + OPTIONS[i])


	var controller_option := game.hud.screens.sheet.get_node("reduced_hitstop") as CheckButton
	controller_option.grab_focus()
	var controller := InputEventJoypadButton.new()
	controller.button_index = JOY_BUTTON_A
	controller.pressed = true
	root.push_input(controller)
	controller.pressed = false
	root.push_input(controller)
	check(not Game.Profile.new(save).data.reduced_hitstop, "controller accepts and saves a settings toggle")


func run() -> void:
	root.size = Vector2i(1280, 720)
	root.content_scale_size = root.size
	scratch = Scratch.create("m1-c22-hit-feedback")
	basic_and_feedback()
	feedback_lifetime_and_movement()
	bracelet_paths()
	ranked_feedback()
	settings_round_trip()
	paused = false
	game.free()
	Scratch.clear(scratch)
	print("m1_c22_hit_feedback checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))

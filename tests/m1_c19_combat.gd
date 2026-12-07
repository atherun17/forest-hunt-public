extends SceneTree
## Regression for the field combat rules, native inputs, and continuous save/resume.

const Arena := preload("res://game.gd")
const Scratch := preload("test_scratch.gd")
const FixedInputGame := preload("fixed_input_game.gd")
const TICK := 1.0 / 60.0
var game: Arena
var scratch: String
var checks := 0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(value: bool, description: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(description)
	else:
		print("PASS ", description)


func create() -> Arena:
	var arena := FixedInputGame.new()
	arena.profile = Arena.Profile.new(scratch + "save.json")
	arena.audio.playback_enabled = false
	arena.rng.seed = 235
	root.add_child(arena)
	arena.set_physics_process(false)
	arena.set_process(false)
	arena.hud.focus_pause_ready = false
	arena.settle_frames = 0
	return arena


func send(event: InputEvent, down: bool) -> void:
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func key(code: Key, down := true) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	send(event, down)


func pad(code: JoyButton, down := true) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = code
	send(event, down)


func stick(value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = JOY_AXIS_LEFT_X
	event.axis_value = value
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func touch(at: Vector2, finger: int, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = finger
	event.pressed = down
	event.position = game.touch_controls.get_global_transform_with_canvas() * at
	root.push_input(event, true)


func step_blade(count := 1) -> void:
	for i in count:
		game.move_hero(TICK)


func tap_key(code: Key) -> void:
	key(code)
	key(code, false)


func tap_pad(code: JoyButton) -> void:
	pad(code)
	pad(code, false)


func run() -> void:
	scratch = Scratch.create("m1-c19")
	game = create()
	check(game.profile.set_auto_blade(false), "fixture disables auto")
	game.hero.position = Arena.FieldMap.world(Vector2(26.0, -12.0))
	game.camera.position = game.field_camera_target(game.hero.position)
	test_stationarity()
	test_cards_and_inputs()
	test_damage()
	test_six_specials()
	test_ultimate_and_resume()
	game.free()
	Scratch.clear(scratch)
	print("M1-C19: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func test_stationarity() -> void:
	var start := game.hero.position
	key(KEY_D)
	tap_key(KEY_J)
	step_blade(8)
	check(game.blade.chain == 0 and start.distance_to(game.hero.position) > 0.25, "walking moves and cannot swing")
	key(KEY_D, false)
	step_blade()
	check(game.blade.chain == 1, "release movement after 133 ms executes the recent press")
	game.blade.interrupt(game)
	key(KEY_D)
	key(KEY_J)
	step_blade(10)
	key(KEY_D, false)
	step_blade()
	check(game.blade.chain == 0, "167 ms walking press expires, including a held sword")
	key(KEY_J, false)
	step_blade()
	tap_key(KEY_J)
	step_blade()
	check(game.blade.chain == 1, "new stationary press after expired hold works")
	game.blade.interrupt(game)
	for stage in [1, 2, 3]:
		game.blade.chain = stage - 1
		game.blade.chain_window = 1.0
		tap_key(KEY_J)
		step_blade()
		check(game.blade.chain == stage and game.blade.swing_delay > 0.0, "starts normal stage %d while stationary" % stage)
		var cut := game.blade.close_cut
		var wave := game.blade.sword_wave
		start = game.hero.position
		key(KEY_D)
		step_blade()
		check(game.blade.chain == 0 and game.blade.swing_delay == 0.0 and cut.is_queued_for_deletion()
			and game.motion.sword_clip == &"" and start.distance_to(game.hero.position) > 0.05, "walking cancels normal stage %d and animation" % stage)
		if stage == 3:
			check(wave.is_queued_for_deletion(), "unreleased stage-three wave is cancelled")
		key(KEY_D, false)
	game.blade.chain = 2
	game.blade.chain_window = 1.0
	tap_key(KEY_J)
	step_blade()
	var projected := game.blade.sword_wave
	game.combat._advance_cuts(float(game.blade.tuning.strikes[2].windup) + 0.01, game)
	check(projected.age >= 0.0 and game.blade.swing_delay > 0.0, "finisher has emitted its wave and remains in recovery")
	game.add_hitstop(0.075, true)
	start = game.hero.position
	key(KEY_D)
	game._physics_process(TICK)
	key(KEY_D, false)
	check(game.blade.chain == 0 and game.blade.swing_delay == 0.0 and start.distance_to(game.hero.position) > 0.05,
		"movement interrupts finisher hitstop and recovery even with auto off")
	check(is_instance_valid(projected) and not projected.is_queued_for_deletion(), "already released wave survives walking away")

	game.blade.interrupt(game)
	var foe := game.enemies._spawn(game, "horn_boar")
	foe.position = game.hero.position + Vector3(0, 0, 3.2)
	game.enemies.track(foe)
	game.profile.set_auto_blade(true)
	step_blade()
	check(game.blade.chain == 0, "auto sword does not start beyond 2.7 m")
	foe.position = game.hero.position + Vector3(0, 0, 1.8)
	game.enemies.track(foe)
	stick(0.8)
	step_blade(3)
	check(game.blade.chain == 0 and game.movement_input().x > 0.1, "pad analog movement prevents auto sword in range")
	stick(0.0)
	step_blade()
	check(game.blade.chain == 1, "auto sword uses normal combo within 2.7 m on stopping")
	game.profile.set_auto_blade(false)
	game.enemies._remove_quietly(game, foe)
	game.blade.interrupt(game)
	key(KEY_D)
	tap_key(KEY_SPACE)
	step_blade(18)
	tap_key(KEY_J)
	step_blade(3)
	check(game.blade.chain == 3 and game.blade.dash_swing, "endpoint dash slash works with movement still held")
	step_blade()
	check(game.blade.chain == 3 and is_instance_valid(game.blade.close_cut), "walking leaves the dash cut intact")
	game.blade.interrupt(game)
	game.blade.dash_cooldown = 0.0
	key(KEY_D, false)
	tap_key(KEY_J)
	step_blade()
	step_blade(ceili((game.blade.swing_delay - game.blade.dash_cancel_at) / TICK))
	tap_pad(JOY_BUTTON_A)
	step_blade()
	check(game.blade.dash_left > 0.0 and game.blade.chain == 0, "dash cancels eligible stationary sword recovery")
	game.blade.interrupt(game)

	var mobile := game.touch_controls
	mobile.show()
	mobile.set_process_input(true)
	touch(mobile._stick() + Vector2(39, 0), 9, true)
	touch(mobile._sword(), 10, true)
	step_blade(4)
	check(game.blade.chain == 0 and mobile.axis.x > 0.2, "separate touch stick and blade contacts obey stationarity")
	touch(mobile._stick(), 9, false)
	step_blade()
	check(game.blade.chain == 1, "touch stops and executes its recent sword press")
	touch(mobile._sword(), 10, false)
	game.blade.interrupt(game)


func card_count() -> int:
	return game.choices.filter(func(card): return card.get("special", false)).size()


func next_level() -> void:
	game.xp = game.xp_needed()
	game.check_level()


func test_cards_and_inputs() -> void:
	var catalog := game.specials.catalog
	check(catalog.size() == 6 and catalog.values().all(func(row):
		return (row.cooldown_sec >= 40.0 and row.cooldown_sec <= 90.0 and row.damage > 150.0
			and row.radius > 0.0 and not row.name_ko.is_empty() and not row.name_en.is_empty())), "six localized usable specials in the data table")
	next_level()
	check(game.level == 2 and game.choices.size() == 3 and card_count() == 1, "level 2 reserves exactly one special card")
	game.reroll()
	check(game.choices.size() == 3 and card_count() == 1, "reroll preserves one reserved special card")
	game.choose_upgrade(0)
	next_level()
	check(game.level == 3 and card_count() == 1, "skipped first slot catches up at level 3")
	game.choose_upgrade(2)
	var first := game.specials.equipped[0]
	next_level()
	check(game.level == 4 and card_count() == 1 and game.choices[2].id != first, "level 4 reserves a distinct second special")
	game.choose_upgrade(0)
	next_level()
	check(game.level == 5 and card_count() == 1, "skipped second slot catches up at level 5")
	game.choose_upgrade(2)
	next_level()
	check(game.level == 6 and card_count() == 0 and game.specials.equipped.size() == 2, "full slots stop special offers")
	game.choose_upgrade(0)
	for i in 30:
		game.advance_input_guard()

	tap_key(KEY_Q)
	game.specials.step(game, TICK)
	check(game.specials.casts == 1 and game.specials.remaining[0] == game.specials.slot(0).cooldown_sec
		and game.specials.remaining[1] == 0.0, "Q starts only the first cooldown")
	tap_key(KEY_Q)
	tap_key(KEY_E)
	game.specials.step(game, TICK)
	check(game.specials.casts == 2 and game.specials.remaining[0] < game.specials.slot(0).cooldown_sec
		and game.specials.remaining[1] == game.specials.slot(1).cooldown_sec, "E starts the second cooldown and Q cannot repeat")
	game.specials.step(game, 91.0)
	tap_pad(JOY_BUTTON_LEFT_SHOULDER)
	tap_pad(JOY_BUTTON_RIGHT_SHOULDER)
	game.specials.step(game, TICK)
	check(game.specials.casts == 4, "LB and RB both cast through field event routing")
	game.specials.step(game, 91.0)
	for index in 2:
		var at := game.touch_controls.special_center(index)
		touch(at, 11, true)
		touch(at, 11, false)
	game.specials.step(game, TICK)
	check(game.specials.casts == 6, "two mobile slot centers trigger their own cooldowns")

	stage_utilities()
	tap_key(KEY_1)
	check(game.profile.data.queued_meal.is_empty() and not game.meal_effects.is_empty()
		and game.profile.data.queued_consumable == "trail_tonic", "1 consumes the meal alone")
	tap_key(KEY_2)
	check(game.profile.data.queued_consumable.is_empty() and not game.expedition_effects.is_empty()
		and game.profile.stock("trail_tonic") == 0, "2 consumes one ready tonic")
	stage_utilities()
	tap_pad(JOY_BUTTON_DPAD_LEFT)
	tap_pad(JOY_BUTTON_DPAD_RIGHT)
	check(game.profile.data.queued_meal.is_empty() and game.profile.data.queued_consumable.is_empty()
		and game.movement_input().is_zero_approx(), "D-pad left and right use utilities without driving the hero")
	stage_utilities()
	for index in 2:
		var at := game.touch_controls.utility_center(index)
		touch(at, 12, true)
		touch(at, 12, false)
	check(game.profile.data.queued_meal.is_empty() and game.profile.data.queued_consumable.is_empty(),
		"native touch utility contacts consume the same meal and tonic")


func stage_utilities() -> void:
	game.profile.data.queued_meal = "hunter_stew"
	game.profile.data.queued_consumable = "trail_tonic"
	game.profile.data.consumables.trail_tonic = 1


func test_damage() -> void:
	game.defaults.crit_chance = 0.0
	game.modifiers.crit_chance_add = 0.0
	game.hero.position = Arena.FieldMap.world(Vector2(24, -12))
	game.camera.position = game.field_camera_target(game.hero.position)
	game.heading = 0.0
	var opponents: Array = []
	for kind in ["final", "part", "mini", "commander"]:
		var boss := game.bosses._target(game, {"id": kind}, kind, 3000.0, 0.3)
		boss.body = boss
		boss.phase = {"phase": 2}
		opponents.append(boss)
	var elite := game.enemies._spawn(game, "horn_boar")
	elite.elite = true
	elite.raid_wave = 9
	opponents.append(elite)
	var common := game.enemies._spawn(game, "charging_stag")
	common.raid_wave = 9
	opponents.append(common)
	for foe in opponents:
		foe.position = game.hero.position + Vector3(0, 0, 1.0)
		foe.hp = 3000.0
		game.enemies.track(foe)
	var stats := {"arc_deg": 360.0, "radius": 3.0, "duration": 0.2, "damage": 100.0, "knockback": 0.0, "part": 1.0}
	var bracelet := game.combat._cut(game, stats, 1.0)
	game.combat._touch_cut(game, bracelet)
	for i in opponents.size():
		var foe = opponents[i]
		check(is_equal_approx(foe.hp, 2950.0 if foe != common else 2900.0), "bracelet scales boss/part/raid kind only: fixture %d" % i)
		foe.hp = 3000.0
	var special := game.combat._cut(game, stats, 1.0)
	special.special = true
	game.combat._touch_cut(game, special)
	check(opponents.all(func(foe): return is_equal_approx(foe.hp, 2900.0)), "special retains full damage against every boss kind")
	for foe in opponents:
		foe.hp = 3000.0
	var blade := game.combat.manual_cut(game, stats, 1.0)
	game.combat._touch_cut(game, blade)
	check(opponents.slice(0, 5).all(func(foe): return is_equal_approx(foe.hp, 2900.0)), "normal sword retains full boss damage")
	for foe in opponents:
		game.enemies.forget(foe)
		game.pack.erase(foe)
		foe.queue_free()


func test_six_specials() -> void:
	var origin := Arena.FieldMap.world(Vector2(27, -15))
	for id in game.specials.catalog:
		var row: Dictionary = game.specials.catalog[id]
		game.hero.position = origin
		game.heading = 0.0
		game.combat.special_cut(game, row)
		var cut: Arena.Combat.Cut = game.combat.cuts.back()
		var traveled := game.hero.position.distance_to(origin)
		check(cut.special and is_equal_approx(cut.travel_speed, row.travel_speed)
			and is_equal_approx(cut.radius, row.radius)
			and is_equal_approx(traveled, float(row.lunge_m)), "data drives cast damage shape, travel and lunge: " + id)


func test_ultimate_and_resume() -> void:
	game.awaken.refresh()
	for lv in range(1, 6):
		game.level = lv
		tap_key(KEY_F)
		game.awaken.step(0.0)
		check(not game.awaken.unlocked() and not game.awaken.active() and game.awaken.rage_ratio() == 1.0, "full rage stays locked at level %d" % lv)
	game.combat_rules.ultimate_unlock_level = 0
	game.level = 1
	check(game.awaken.ready(), "zero run-rule unlock level enables legacy level-one activation")
	game.combat_rules.ultimate_unlock_level = 6
	game.level = 6
	game.levels.clear()
	game.rebuild_modifiers()
	tap_key(KEY_F)
	game.awaken.step(0.0)
	check(game.awaken.active_left == 10.0 and game.awaken.casts == 1 and game.awaken.rage == 0.0, "level 6 casts ten-second Ultimate and consumes rage")
	game.awaken.reset()
	game.levels["resonance_bell"] = 1
	game.rebuild_modifiers()
	game.awaken.refresh()
	tap_pad(JOY_BUTTON_Y)
	game.awaken.step(0.0)
	check(is_equal_approx(game.awaken.active_duration, 11.5), "Resonance Bell grows Ultimate to 11.5 seconds")
	game.awaken.reset()
	game.profile.data.armor_grades.accessory = 1
	game._refresh_equipment()
	game.awaken.refresh()
	var at := game.touch_controls._awaken()
	touch(at, 13, true)
	touch(at, 13, false)
	game.awaken.step(0.0)
	check(is_equal_approx(game.awaken.active_duration, 12.5), "equipped accessory and bell both affect mobile Ultimate")
	game.elapsed = 720.0
	game.waves.real_time = 720.0
	game._update_day_clock()
	game.awaken.step(1.0)
	game.specials.remaining[0] = 21.25
	game.specials.remaining[1] = 30.5
	var equipped := game.specials.equipped.duplicate()
	game.waves.checkpoint_due = true
	game._save_checkpoint_if_ready()
	game.free()
	game = create()
	check(game.mode == Arena.Mode.START, "continuous checkpoint offers resume")
	game.resume_expedition()
	check(game.day == 2 and game.specials.equipped == equipped and game.specials.remaining == [21.25, 30.5]
		and game.specials.casts == 6 and not game.specials.pending[0], "day 2 resumes both cards, cooldowns and count")
	check(is_equal_approx(game.awaken.active_duration, 12.5) and is_equal_approx(game.awaken.active_left, 11.5)
		and game.awaken.aura.visible, "resume preserves extended active Ultimate and its ring fraction")
	var legacy := Arena.Checkpoint.capture(game, 0)
	legacy.erase("specials")
	legacy.awaken.erase("active_duration")
	legacy.game.level = 5
	legacy.game.awaken_unlocked = true
	legacy.awaken.active_left = 4.0
	Arena.Checkpoint.restore(game, legacy)
	check(game.specials.equipped.is_empty() and game.specials.offer(5, game.rng) != ""
		and not game.awaken.active() and not game.awaken.unlocked(), "old checkpoint keeps progression and offers missing slots under new rules")

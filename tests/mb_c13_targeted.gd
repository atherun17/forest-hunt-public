extends SceneTree

const Game := preload("res://game.gd")
const Rules := preload("res://mb/combat_constants.gd")
const Arena := preload("res://mb/test_arena_adapter.gd")
const Scratch := preload("test_scratch.gd")
const DT := 1.0 / 60.0
const START := Vector3(22.0, 0.0, 9.0)
const HP := 100000.0
const CONTACT := {
	"sword": [0.240, 0.248, 0.664],
}

var game: Game
var checks := 0
var failures := 0
var ticks := 0
var releases: Array[Dictionary] = []


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr(message)


func tick(count := 1) -> void:
	for i in count:
		ticks += 1
		game.combat_core.tick = ticks
		game.move_hero(DT)
		game.combat.step_airborne(DT, game)


func key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	var action := {KEY_J: "attack", KEY_D: "east", KEY_A: "west"}.get(code, "") as String
	if not action.is_empty():
		if pressed:
			Input.action_press(action)
		else:
			Input.action_release(action)
	root.push_input(event, true)


func finger(index: int, position: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = position
	event.pressed = pressed
	root.push_input(event, true)


func drag(index: int, position: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = position
	root.push_input(event, true)


func spawn(offset: Vector3) -> Game.Enemies.Foe:
	var target := game.enemies._spawn(game, "horn_boar", false, START + offset)
	target.hp = HP
	target.max_hp = HP
	target.radius = 0.35
	return target


func place(target, offset: Vector3) -> void:
	target.position = START + offset
	game.enemies.track(target)


func remove_target(target: Game.Enemies.Foe) -> void:
	game.enemies.forget(target)
	game.pack.erase(target)
	target.free()


func reset(weapon := "sword") -> void:
	game.blade.interrupt(game)
	for cut in game.combat.cuts:
		cut.free()
	game.combat.cuts.clear()
	game.blade.dash_cooldown = 0.0
	game.motion.cancel_strike(false)
	game.touch_controls._reset()
	game.profile.set_auto_blade(false)
	game.hero.position = START
	game.heading = 0.0
	game.camera.position = game.field_camera_target(START)
	game.hitstop_left = 0.0
	game.hitstop_gap = 0.0
	game.modifiers.clear()
	releases.clear()
	check(game.equip_basic_weapon(weapon), "equipped %s" % weapon)


func record(id: int, target: Node3D) -> void:
	releases.append({"id": id, "target": target, "tick": ticks, "stage": game.blade.chain,
		"source": game.motion.player.current_animation_position, "age": game.motion.sword_age,
		"contact_age": game.motion.phase_times.x})


func targets_and_input() -> void:
	reset()
	var near := spawn(Vector3(0.0, 0.0, 1.42))
	var far := spawn(Vector3(0.20, 0.0, 1.88))
	key(KEY_J, true)
	key(KEY_J, false)
	tick(15)
	check(near.hp < HP and far.hp == HP, "button hits only the closest valid target even inside a shared sector")

	reset()
	near.hp = HP
	place(far, Vector3(3.6, 0.0, 0.0))
	var point := game.camera.unproject_position(far.position + Vector3.UP * 0.55)
	finger(9, point, true)
	finger(9, point, false)
	tick()
	check(game.blade.focus == far and game.hero.position.x > START.x and game.blade.chain == 0,
		"tap chooses a farther enemy and approaches before preparing")
	tick(40)
	check(far.hp < HP and near.hp == HP and releases.size() == 1, "tap stays locked through approach and hits once")

	reset()
	place(far, Vector3(0.0, 0.0, 1.5))
	far.hp = HP
	place(near, Vector3(0.35, 0.0, 1.6))
	point = game.camera.unproject_position(far.position + Vector3.UP * 0.55)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = point
	click.pressed = true
	# Give mouse picking two unambiguous silhouettes.
	place(near, Vector3(-1.4, 0.0, 0.0))
	root.push_input(click, true)
	click = click.duplicate()
	click.pressed = false
	root.push_input(click, true)
	tick()
	check(game.blade.focus == far, "mouse click locks the enemy under the pointer")
	far.hp = 0.0
	tick(25)
	check(near.hp == HP and releases.size() == 1, "dead target during preparation does not retarget")

	reset()
	place(near, Vector3(3.2, 0.0, 0.0))
	key(KEY_D, true)
	key(KEY_J, true)
	key(KEY_J, false)
	tick()
	check(game.hero.position == START and game.blade.chain == 1 and releases.is_empty()
		and is_equal_approx(game.heading, atan2(Game.ACROSS.x, Game.ACROSS.z)),
		"keyboard tap beats movement and a whiff uses stick heading")
	for i in 12:
		if not releases.is_empty():
			break
		tick()
	check(game.hero.position == START, "keyboard movement stays frozen through release")
	tick()
	check(game.hero.position.distance_to(START) > 0.01 and game.motion.player.current_animation == &"run",
		"keyboard movement cuts the visible recovery on the following tick")
	tick(25)
	key(KEY_D, false)
	check(releases.size() == 1, "short tap produces exactly one attack")

	reset()
	var touch := game.touch_controls
	var to_view := touch.get_global_transform_with_canvas()
	var stick: Vector2 = to_view * touch._stick()
	var attack: Vector2 = to_view * touch._sword()
	finger(1, stick, true)
	drag(1, stick + Vector2(42, 0))
	finger(2, attack, true)
	for i in 50:
		if releases.size() >= 2:
			break
		tick()
	check(releases.size() >= 2 and game.hero.position == START, "touch hold continues the combo with the stick held")
	finger(2, attack, false)
	tick(20)
	check(game.hero.position.distance_to(START) > 0.01, "touch release resumes walking after the final contact")
	finger(1, stick, false)

	reset()
	place(near, Vector3(0.0, 0.0, 1.4))
	game.profile.set_auto_blade(true)
	key(KEY_A, true)
	tick(8)
	check(game.blade.chain == 0 and releases.is_empty(), "auto never starts while walking")
	key(KEY_A, false)
	tick(15)
	check(releases.size() == 1 and near.hp < HP, "auto uses the same targeted hit when stationary")

	reset()
	near.hp = HP
	key(KEY_J, true)
	key(KEY_J, false)
	tick()
	key(KEY_K, true)
	key(KEY_K, false)
	tick()
	check(game.blade.dash_left > 0.0 and releases.is_empty() and near.hp == HP,
		"dash interrupts the uncommitted first hit immediately")
	remove_target(near)
	remove_target(far)


func timing_and_dps(weapon: String, wanted_rate: float) -> void:
	reset(weapon)
	var profile: Dictionary = game.blade.tuning.basic_weapons[weapon]
	var speed_bonus := wanted_rate - float(profile.attack_speed)
	game.modifiers.attack_speed_multiplier_add = speed_bonus
	var stats := game.combat_core.stats(profile, 1, {"attack_speed": wanted_rate - 1.0})
	var expected := float(stats.attack_base) / float(stats.attack_interval)
	var target := spawn(Vector3(0.0, 0.0, 1.32 if weapon == "sword" else 0.94))
	var amounts: Array[float] = []
	var on_damage := func(event: Dictionary):
		if event.basic:
			amounts.append(float(event.amount))
	game.combat_core.after_damage.connect(on_damage)
	key(KEY_J, true)
	var duration_ticks := ceili(61.0 * float(stats.attack_interval) / DT) + 60
	for i in duration_ticks:
		tick()
		if releases.size() == 61:
			break
	key(KEY_J, false)
	game.combat_core.after_damage.disconnect(on_damage)
	check(releases.size() == 61 and amounts.size() == 61, "%s %.2f all contacts deal damage exactly once" % [weapon, wanted_rate])
	if releases.size() != 61 or amounts.size() != 61:
		print("PARTIAL %s rate=%.2f releases=%d hits=%d" % [weapon, wanted_rate, releases.size(), amounts.size()])
		remove_target(target)
		return
	var max_lag := 0.0
	var min_source_error := INF
	var total := 0.0
	for i in releases.size():
		var row := releases[i]
		var stage: int = row.stage
		var marker: float = CONTACT[weapon][stage - 1]
		max_lag = maxf(max_lag, float(row.age) - float(row.contact_age))
		min_source_error = minf(min_source_error, float(row.source) - marker)
		if i < 60:
			total += amounts[i]
	var measured := total / (float(releases[-1].tick - releases[0].tick) * DT)
	var curve := float(Game.Waves.rules.common_combat.blade_start_mult)
	var error := absf(measured / (expected * curve) - 1.0)
	check(amounts.all(func(amount: float) -> bool: return is_equal_approx(amount, float(stats.attack_base) * curve)),
		"compiled combo gives each motion contact the same 1.0 MV")
	check(min_source_error >= -0.0001 and max_lag <= DT + 0.0001, "%s releases at the measured motion sample within one tick" % weapon)
	check(error < 0.03, "%s %.2f DPS matches the MB formula within 3%%" % [weapon, wanted_rate])
	print("TIMING %s rate=%.2f hits=%d max_contact_lag_ticks=%.3f dps=%.4f expected=%.4f error_pct=%.3f" %
		[weapon, wanted_rate, amounts.size(), max_lag / DT, measured, expected * curve, error * 100.0])
	if weapon == "sword" and wanted_rate <= Rules.MAX_ATTACK_RATE:
		compare_arena(wanted_rate, speed_bonus, measured, duration_ticks)

	remove_target(target)


func compare_arena(rate: float, speed_bonus: float, game_dps: float, duration_ticks: int) -> void:
	var arena := Arena.new()
	# The field comparison disables crits and equips no run gear.
	arena.reset(1, "dummy", speed_bonus, false)
	var contacts: Array[int] = []
	var amounts: Array[float] = []
	var on_contact := func(_row: Dictionary): contacts.append(arena.battle.core.tick)
	arena.basic_contact.connect(on_contact)
	arena.recorded.connect(func(event: Dictionary):
		if event.kind == "damage" and event.id.begins_with("blade_"):
			amounts.append(float(event.amount)))
	for i in duration_ticks:
		arena.advance(Vector2.ZERO, true)
		if contacts.size() == 61:
			break
	arena.basic_contact.disconnect(on_contact)
	check(contacts.size() == 61 and amounts.size() == 61,
		"arena sword %.2f records one hit per contact" % [rate])
	if contacts.size() != 61 or amounts.size() != 61:
		return
	var total := 0.0
	var matched_contacts := true
	for i in 61:
		# The first recorded contact fixes the time origin for both simulations.
		matched_contacts = matched_contacts and absi(
			(contacts[i] - contacts[0]) - (int(releases[i].tick) - int(releases[0].tick))) <= 1
		if i < 60:
			total += amounts[i]
	var arena_dps := total / (float(contacts[-1] - contacts[0]) * DT)
	var error := absf(arena_dps / game_dps - 1.0)
	check(matched_contacts, "arena sword %.2f contacts match field within one tick" % [rate])
	check(error <= 0.01, "arena sword %.2f DPS matches measured field DPS within 1%%" % [rate])
	print("ARENA_DPS sword rate=%.2f arena=%.4f field=%.4f error_pct=%.3f" %
		[rate, arena_dps, game_dps, error * 100.0])
	# Check the DPS displayed by the arena too, including the opening preparation.
	for i in duration_ticks:
		arena.advance(Vector2.ZERO, true)
		if arena.hit_count == 121:
			break
	var displayed := arena.dps()
	check(arena.hit_count == 121 and absf(displayed / game_dps - 1.0) <= 0.01,
		"arena sword %.2f displayed sustained DPS is within 1%%" % [rate])
	print("ARENA_DISPLAY_DPS sword rate=%.2f arena=%.4f field=%.4f error_pct=%.3f" %
		[rate, displayed, game_dps, absf(displayed / game_dps - 1.0) * 100.0])


func dash_and_wave() -> void:
	reset()
	var near := spawn(Vector3(0, 0, 1.4))
	var far := spawn(Vector3(0, 0, 4.2))
	key(KEY_J, true)
	for i in 100:
		tick()
		if releases.size() == 3:
			break
	key(KEY_J, false)
	var local_hp := near.hp
	check(releases.size() == 3 and local_hp < HP and far.hp == HP, "third contact lands without the legacy third-hit wave")
	key(KEY_K, true)
	key(KEY_K, false)
	tick()
	check(game.blade.dash_left > 0.0 and game.motion.player.current_animation == &"run",
		"dash immediately cuts the third hit's recovery")
	tick(25)
	check(near.hp == local_hp and far.hp == HP, "the third hit emits no untagged wave, even after dash")

	reset()
	remove_target(near)
	place(far, Vector3(0, 0, 5.9))
	far.hp = HP
	key(KEY_K, true)
	key(KEY_K, false)
	tick(18)
	key(KEY_J, true)
	key(KEY_J, false)
	for i in 16:
		tick()
		if not releases.is_empty():
			break
	check(releases.size() == 1 and far.hp < HP and game.motion.player.current_animation == &"UAL2/Sword_Dash_RM",
		"endpoint press keeps its dash slash and applies damage when that action releases")
	if not releases.is_empty():
		var first := releases[0]
		check(first.source >= 0.316 - 0.0001 and first.age - first.contact_age <= DT + 0.0001,
			"dash slash releases within one tick of its own contact")
	remove_target(far)


func locomotion() -> void:
	reset()
	key(KEY_D, true)
	tick()
	for speed in [1.0, 1.2, 0.55]:
		game.slow_multiplier = speed
		var start := game.hero.position
		var before := game.motion.player.current_animation_position
		tick()
		var expected := game.hero.position.distance_to(start) / float(game.blade.tuning.run_native_speed_mps)
		var advanced := game.motion.player.current_animation_position - before
		check(absf(advanced - expected) < 0.0001, "run advances by actual distance at %.2fx movement speed" % speed)
	key(KEY_D, false)


func run() -> void:
	root.size = Vector2i(1280, 720)
	var scratch := Scratch.create("mb-c13")
	Game.launch_next_run = true
	game = preload("res://main.tscn").instantiate() as Game
	game.profile = Game.Profile.new(scratch + "profile.json")
	game.rng.seed = 351
	root.add_child(game)
	await process_frame
	game.form_ui._pick_weapon("sword")
	game.set_physics_process(false)
	await process_frame
	game.hud.focus_pause_ready = false
	game.touch_controls.live = true
	game.touch_controls.show()
	game.touch_controls.set_process_input(true)
	game.hud.fit_safe_area(Vector4.ZERO)
	game.defaults.crit_chance = 0.0
	for foe in game.pack.duplicate():
		remove_target(foe)
	game.blade.action_release.connect(record)
	targets_and_input()
	dash_and_wave()
	for weapon: String in CONTACT:
		for rate in [0.2, float(game.blade.tuning.basic_weapons[weapon].attack_speed), 5.0, 7.0]:
			timing_and_dps(weapon, rate)
	locomotion()
	game.free()
	Scratch.clear(scratch)
	print("MB-C13 checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

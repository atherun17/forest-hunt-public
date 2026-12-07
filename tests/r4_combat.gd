extends SceneTree

const Arena := preload("res://game.gd")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")
var checks := 0
var fails := 0
var cues := {}

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		push_error(message)

func _initialize() -> void:
	call_deferred("run")

func key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.pressed = true
	e.physical_keycode = code
	return e

func pad(code: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.pressed = true
	e.button_index = code
	return e

func note(id: String) -> void:
	cues[id] = int(cues.get(id, 0)) + 1

func near_oracle(game, center: Vector3, radius: float) -> bool:
	var candidates: Array = game.enemies.nearby(game, center, radius)
	for foe in game.pack:
		var flat := Vector2(center.x-foe.position.x, center.z-foe.position.z)
		if flat.length() <= radius + foe.radius and not candidates.has(foe):
			return false
	return true

func run() -> void:
	var scratch := Scratch.create("r4-combat")
	Arena.launch_next_run = true
	var game := Arena.new()
	game.profile = Profile.new(scratch + "save.json")
	root.add_child(game)
	game.set_physics_process(false)
	game.combat_cue.connect(note)
	check(game.mode == Arena.Mode.PLAYING, "fresh expedition")
	for pair in [[KEY_A,"west"],[KEY_LEFT,"west"],[KEY_UP,"north"],[KEY_RIGHT,"east"],[KEY_DOWN,"south"],
			[KEY_SPACE,"dash"],[KEY_J,"attack"],[KEY_SHIFT,"dash"],[KEY_K,"dash"],
			[KEY_F3,"debug_speed"],[KEY_F4,"debug_grant"],[KEY_G,"interact"],[KEY_ESCAPE,"pause"],[KEY_T,"toggle_auto_blade"]]:
		check(key(pair[0]).is_action_pressed(pair[1]), "key %s -> %s" % pair)
	for pair in [[JOY_BUTTON_X,"attack"],[JOY_BUTTON_A,"dash"],[JOY_BUTTON_START,"pause"],
			[JOY_BUTTON_Y,"reroll"],[JOY_BUTTON_DPAD_LEFT,"utility_1"],[JOY_BUTTON_DPAD_DOWN,"toggle_auto_blade"]]:
		check(pad(pair[0]).is_action_pressed(pair[1]), "pad %s -> %s" % pair)
	check(not pad(JOY_BUTTON_DPAD_DOWN).is_action_pressed("south"), "the auto toggle does not move the hero")
	check(pad(JOY_BUTTON_DPAD_UP).is_action_pressed("recall"), "D-pad up recalls")
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = true
	check(right.is_action_pressed("dash"), "right click dash")
	right.button_index = MOUSE_BUTTON_LEFT
	check(right.is_action_pressed("attack"), "left click attack")
	var stick := InputEventJoypadMotion.new()
	stick.axis = JOY_AXIS_LEFT_X
	stick.axis_value = -0.85
	check(stick.is_action_pressed("west"), "analog left")
	stick.axis = JOY_AXIS_TRIGGER_RIGHT
	stick.axis_value = 0.9
	check(stick.is_action_pressed("dash"), "analog trigger dash")
	var before: Vector3 = game.hero.position
	game.heading = 0.0
	game._unhandled_input(key(KEY_K))
	game.move_hero(0.06)
	var life: float = game.hp
	game.take_damage(99)
	check(game.hp == life and game.blade.dash_left > 0.0, "dash prevents contact damage")
	game.move_hero(0.10)
	game.move_hero(0.12)
	check(is_equal_approx(game.hero.position.distance_to(before), float(game.blade.tuning.dash_distance_m)), "dash travels its tuned distance in 0.28 seconds")
	check(game.combat.cuts.is_empty() and cues.get("dash") == 1, "one dash cue with no automatic endpoint cut")
	game._unhandled_input(key(KEY_K))
	game.move_hero(0.1)
	check(is_zero_approx(game.blade.dash_left) and cues.dash == 1, "dash cannot recast during cooldown")
	check(game.cooldown_slots().size() == 4 and game.cooldown_slots()[0].remaining > 0.0, "four slots show live cooldown")
	game.move_hero(0.21) # Use a normal sword press for the independent touch fixture.
	var mobile := game.touch_controls
	mobile.show()
	var finger := InputEventScreenTouch.new()
	finger.pressed = true
	finger.index = 1
	finger.position = mobile._stick()+Vector2(37,0)
	mobile._input(finger)
	finger.index = 2
	finger.position = mobile._sword()
	mobile._input(finger)
	check(mobile.axis.x > 0.5 and mobile.sword_finger == 2, "two independent contacts move and attack simultaneously")
	finger.pressed = false
	mobile._input(finger)
	check(mobile.sword_finger == -1 and mobile.stick_finger == 1, "lifting sword finger preserves movement")
	finger.index = 1
	mobile._input(finger)
	check(mobile.axis == Vector2.ZERO and mobile.contacts.is_empty(), "releasing movement clears touch axes")
	game.blade.attack_buffer = 0.0
	mobile.hide()
	while game.pack.size() < 3:
		game.enemies._spawn(game, "charging_stag")
	var first = game.pack[0]
	var weak_spot = game.pack[1]
	for foe in game.pack:
		foe.position = Vector3(-7,0,-6)
		game.enemies.track(foe)
	first.position = game.hero.position + Vector3.LEFT * 0.8
	weak_spot.position = game.hero.position + Vector3.RIGHT * 1.25
	var enemy_kind: String = weak_spot.kind
	weak_spot.kind = "part"
	weak_spot.hp = 1000
	game.enemies.track(first)
	game.enemies.track(weak_spot)
	check(game.nearest(2.7) == first and game.nearest(2.7, true) == weak_spot, "sword prefers breakable targets in range")
	var previous_sword_cues := [int(cues.get("sword_1", 0)), int(cues.get("sword_2", 0)), int(cues.get("sword_3", 0))]
	for n in 3:
		var row: Dictionary = game.blade.tuning.strikes[n]
		game._unhandled_input(key(KEY_J))
		game.move_hero(0.01)
		check(game.blade.chain == n + 1, "chain hit %d" % (n + 1))
		game.combat._advance_cuts(float(row.windup), game)
		check(int(cues.get("sword_%d" % (n + 1), 0)) == previous_sword_cues[n] + 1, "stage %d emits its distinct cue" % (n + 1))
		if n < 2:
			game.move_hero(0.27)
			game.combat._advance_cuts(0.27, game)
	check(weak_spot.hp < 1000, "three inputs rotate to the weak spot and deal damage")
	var waves := 0
	for swing in game.combat.cuts:
		if swing.travel_speed > 0.0:
			waves += 1
	check(waves == 1, "finisher emits one traveling sword wave")
	var distant = game.pack[2]
	distant.position = game.hero.position + Vector3.RIGHT * 3.8
	distant.hp = 100.0
	game.enemies.track(distant)
	# This assertion measures the number of hits from their opening damage against an ordinary enemy.
	var previous_crit: float = game.defaults.crit_chance
	game.defaults.crit_chance = 0.0
	for frame in 30:
		game.combat._advance_cuts(1.0/60, game)
	check(is_equal_approx(distant.hp, 100.0 - game.blade.tuning.wave.damage * game.Waves.rules.common_combat.blade_start_mult), "traveling wave hits a distant target once, outside melee reach")
	game.defaults.crit_chance = previous_crit
	weak_spot.kind = enemy_kind
	game.move_hero(0.6)
	game._unhandled_input(key(KEY_J))
	game.move_hero(0.01)
	check(game.blade.chain == 1, "combo expires after .55 seconds")
	Input.action_press("attack")
	for i in 45:
		game.move_hero(1.0 / 60.0)
		game.combat._advance_cuts(1.0 / 60.0, game)
	Input.action_release("attack")
	for n in 3:
		check(int(cues.get("sword_%d" % (n + 1), 0)) >= previous_sword_cues[n] + 2, "holding attack continues through stage %d" % (n + 1))
	var old_weapons: Dictionary = game.weapons
	var old_passives: Dictionary = game.passives
	var old_supplies: Dictionary = game.rules.supplies
	game.weapons = {}
	game.passives = {}
	game.rules.supplies = {}
	game.specials.acquire("rush_cut")
	game.specials.acquire("whirlwind")
	check(game.make_choices().is_empty(), "empty candidate pool")
	game.xp = game.xp_needed()
	game.check_level()
	check(game.mode == Arena.Mode.PLAYING and not paused, "empty card draw never deadlocks")
	for count in [1,2]:
		game.rules.supplies = {}
		for id in old_supplies.keys().slice(0,count):
			game.rules.supplies[id] = old_supplies[id]
		check(game.make_choices().size() == count, "short pool %d" % count)
	game.rules.supplies = old_supplies
	game.weapons = old_weapons
	game.passives = old_passives
	game.levels.clear()
	for id in game.weapons:
		game.levels[id] = 1
	var old_level := game.level
	game.level = game.rules.xp_curve.size()+1
	check(game.xp_needed() == 0, "out-of-range XP is capped")
	game.level = old_level
	game.elapsed = 125
	while game.pack.size() < 72:
		game.enemies._spawn(game, "horn_boar")
	for foe in game.pack:
		foe.hp = 5000
	game.invulnerable = 60
	var samples: Array[int] = []
	var tick := 1.0/60
	var missed := 0
	for frame in 240:
		var timer := Time.get_ticks_usec()
		game.step_simulation(tick)
		samples.append(Time.get_ticks_usec()-timer)
		if not near_oracle(game, Vector3(sin(frame*0.3)*6,0,cos(frame*0.3)*5), fmod(frame,6.0)*0.5):
			missed += 1
	check(missed == 0 and game.pack.size() > 45, "72 live enemies, six spells: grid covers brute-force oracle across cell boundaries")
	samples.sort()
	print("R4 crowd headless (72 enemies / six spells / 240 ticks): median %.3f ms; p95 %.3f ms; maximum %.3f ms" % [
		samples[120]/1000.0,samples[228]/1000.0,samples.back()/1000.0])
	game.free()
	paused = false
	Scratch.clear(scratch)
	print("R4 COMBAT checks=%d failures=%d" % [checks,fails])
	quit(1 if fails else 0)

extends SceneTree

# Exercise the dash, collision, and optional endpoint strike through live arena input.
const Arena := preload("res://game.gd")
const FieldMap := preload("res://field_map.gd")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")
const TICK := 1.0 / 60.0
var checks := 0
var fails := 0
var dashes := 0

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		push_error(message)

func _initialize() -> void:
	call_deferred("run")

func note(id: String) -> void:
	if id == "dash":
		dashes += 1

func frames(game, count: int) -> void:
	for i in count:
		game.move_hero(TICK)

func dash_cuts(game) -> Array:
	var found: Array = []
	for swing in game.combat.cuts:
		if swing.dash_strike:
			found.append(swing)
	return found

func park(game, foe, at: Vector3, hp: float) -> void:
	foe.position = at
	foe.hp = hp
	foe.recoil = Vector3.ZERO
	game.enemies.track(foe)

func settle_cuts(game, seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		game.combat._advance_cuts(TICK, game)
		t += TICK

func key(game, code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	game._unhandled_input(event)


func tap(game, at: Vector2, index: int) -> void:
	var mobile = game.touch_controls
	var finger := InputEventScreenTouch.new()
	finger.index = index
	finger.pressed = true
	finger.position = mobile.get_global_transform_with_canvas() * at
	mobile._input(finger)
	finger.pressed = false
	mobile._input(finger)


func run() -> void:
	var scratch := Scratch.create("r6-dash")
	Arena.launch_next_run = true
	var game := Arena.new()
	game.profile = Profile.new(scratch + "save.json", true)
	game.profile.set_regions_for_testing(3)
	game.profile.set_auto_blade(false)  # This suite exercises explicitly pressed dash and sword inputs.
	game.audio.playback_enabled = false
	root.add_child(game)
	game.set_physics_process(false)
	game.combat_cue.connect(note)
	var tuning: Dictionary = game.blade.tuning
	var row: Dictionary = tuning.dash_cut
	var damage := float(row.damage) * (1.0 + float(game.stat("damage_multiplier_add")))
	game.defaults.crit_chance = 0.0
	game.blade.suppress_until = 0
	game.blade.wait_for_release = false
	while game.pack.size() < 6:
		game.enemies._spawn(game, "horn_boar")
	for foe in game.pack:
		park(game, foe, Vector3(7.2, 0, 5.9), 5000.0)
	var front = game.pack[0]
	var path = game.pack[1]
	var far = game.pack[2]
	var weak = game.pack[3]
	var weak_kind: String = weak.kind
	var tail = game.pack[4]
	var start := Vector3(22, 0, 9)
	var forward := Vector3.RIGHT
	var finish := start + forward * float(tuning.dash_distance_m)
	game.hero.position = start
	game.heading = PI * 0.5
	park(game, front, finish + forward * 1.2, 1000.0)
	park(game, path, start + forward * 1.0, 1000.0)
	park(game, far, finish + forward * (float(row.radius) + front.radius + 1.0), 1000.0)
	park(game, weak, finish + forward * 0.9 + Vector3(0, 0, 0.5), 5.0)

	# Walking at a large fixed tick still stops on the body's leading edge.
	game.invulnerable = 3.0
	game.touch_controls.axis = Vector2(Arena.ACROSS.normalized().x, Arena.DOWN.normalized().x)
	game.move_hero(0.40)
	var body_gap: float = Arena.Enemies.HERO_RADIUS + path.radius
	check(absf(game.hero.position.distance_to(path.position) - body_gap) < 0.001
		and game.hero.position.x < path.position.x, "walk sweep stops at the first body even with separate damage immunity")
	game.touch_controls.axis = Vector2.ZERO
	game.invulnerable = 0.0
	game.hero.position = start

	# The same path is passable during the dash i-frames, even at large ticks.
	key(game, KEY_K)
	game.move_hero(0.10)
	var first_leg := game.hero.position.distance_to(start)
	check(dashes == 1 and game.blade.dash_left > 0.0 and first_leg > 1.7
		and game.hero.position.x > path.position.x, "a fresh run starts a decelerating dash that passes the first body")
	check(not game.dash_echo.pool.is_empty() and game.dash_echo.pool[0].visible, "the dash snapshots the actual hero")
	var health := game.hp
	game.take_damage(12.0)
	check(game.hp == health and game.invulnerable > 0.0, "incoming damage is rejected during the dash i-frames")
	key(game, KEY_J)
	game.move_hero(0.10)
	check(game.hero.position.distance_to(start) - first_leg < first_leg, "the second equal time step covers less distance")
	game.move_hero(0.05)
	check(game.blade.dash_left > 0.0 and is_zero_approx(game.invulnerable), "i-frames end at 0.25 seconds while the dash still travels")
	game.take_damage(12.0)
	check(game.hp < health, "incoming damage lands during the vulnerable tail")
	game.move_hero(0.03)
	check(game.hero.position.is_equal_approx(finish) and is_zero_approx(game.blade.dash_left), "unblocked dash covers its full tuned distance in 0.28 s")
	check(is_equal_approx(game.blade.dash_stop_left, 0.05) and dash_cuts(game).is_empty(), "travel ends with a 0.05 s stop and no automatic endpoint cut")
	game.touch_controls.axis = Vector2(1, 0)
	game.move_hero(0.04)
	check(game.hero.position.is_equal_approx(finish), "movement is locked throughout the end stop")
	game.touch_controls.axis = Vector2.ZERO
	key(game, KEY_J)
	game.move_hero(0.01)
	var cuts := dash_cuts(game)
	check(cuts.size() == 1 and game.blade.chain == 3, "one new endpoint press queues the stage-three dash slash")
	if cuts.size() == 1:
		var swing = cuts[0]
		check(Vector3(swing.position.x, 0, swing.position.z).is_equal_approx(finish)
			and is_equal_approx(swing.heading, PI * 0.5), "dash cut starts at the endpoint facing down the dash")
		check(swing.blade_stage == 3 and is_equal_approx(swing.damage, damage)
			and is_equal_approx(float(swing.stats.arc_deg), float(row.arc_deg)), "dash cut carries its own arc, damage and immutable stage")
	check(game.motion.player.current_animation == &"UAL2/Sword_Dash_RM", "endpoint input plays the separate dash slash clip")
	check(is_equal_approx(front.hp, 1000.0) and is_equal_approx(path.hp, 1000.0), "startup has no hit")
	settle_cuts(game, float(row.windup) + float(row.duration) + 0.1)
	check(is_equal_approx(front.hp, 1000.0 - damage * game.Waves.rules.common_combat.blade_start_mult) and front.shoved.x > 0.0, "the forward foe takes one dash slash and is shoved")
	check(is_equal_approx(path.hp, 1000.0) and is_equal_approx(far.hp, 1000.0), "a passed foe and a foe beyond the arc take no damage")
	check(not game.pack.has(weak) and int(game.run_kills.get(weak_kind, 0)) >= 1, "the dash slash finishes a weak foe")
	check(dash_cuts(game).is_empty(), "the slash expires after the active duration")

	key(game, KEY_K)
	game.move_hero(0.14)
	check(dashes == 1 and dash_cuts(game).is_empty(), "a dash tap outside the cooldown buffer cannot dash or cut")
	while game.blade.dash_cooldown > TICK * 2.0:
		game.move_hero(TICK)
	check(dashes == 1, "no second dash before the 0.8 second cooldown")

	# A single tick crossing the 0.25 s boundary must sweep the tiny final tail.
	for foe in game.pack:
		park(game, foe, Vector3(7.2, 0, 5.9), 5000.0)
	var reach := float(tuning.dash_distance_m)
	var phased_distance := reach * (1.0 - (0.03 / 0.28) ** float(tuning.get("dash_ease_power", 2)))
	var wall_at := phased_distance + (reach - phased_distance) * 0.5
	park(game, tail, start + forward * (wall_at + Arena.Enemies.HERO_RADIUS + tail.radius), 1000.0)
	game.hero.position = start
	game.heading = PI * 0.5
	var button := InputEventJoypadButton.new()
	button.button_index = JOY_BUTTON_A
	button.pressed = true
	game._unhandled_input(button)
	frames(game, 2)
	check(dashes == 2, "pad A recasts at the first ready tick")
	game.move_hero(0.24 - TICK)
	game.move_hero(0.04)
	check(absf(game.hero.position.x - (start.x + wall_at)) < 0.001 and game.hero.position.x < finish.x,
		"post-i-frame tail stops at the enemy's leading edge even in a single straddling tick")
	check(is_zero_approx(game.blade.dash_left) and dash_cuts(game).is_empty(), "the blocked dash still ends without a slash")

	# Actual touch presses drive a dash and a follow-up; the held stick picks the direction.
	park(game, tail, Vector3(7.2, 0, 5.9), 1000.0)
	frames(game, 40)
	game.hero.position = start
	game.heading = PI * 0.5
	var mobile = game.touch_controls
	mobile.show()
	Input.action_press("north")
	tap(game, mobile._dash(), 5)
	frames(game, 17)
	Input.action_release("north")
	var north: Vector3 = -Arena.DOWN.normalized()
	check(dashes == 3 and game.blade.dash_direction.is_equal_approx(north) and dash_cuts(game).is_empty(),
		"the touch button dashes along the live direction without an automatic strike")
	tap(game, mobile._sword(), 6)
	frames(game, 4)
	cuts = dash_cuts(game)
	check(cuts.size() == 1 and is_equal_approx(cuts[0].heading, atan2(north.x, north.z)), "touch sword in the endpoint window cuts in the dash direction")
	settle_cuts(game, 0.3)

	# Map rim stops the dash regardless of the enemy pass-through state.
	frames(game, 48)
	var rim := FieldMap.BOUNDS.end.x - FieldMap.HERO_MARGIN
	game.hero.position = FieldMap.world(Vector2(rim - 0.7, 0))
	game.heading = atan2(FieldMap.ACROSS_N.x, FieldMap.ACROSS_N.z)
	key(game, KEY_K)
	frames(game, 17)
	key(game, KEY_J)
	frames(game, 4)
	cuts = dash_cuts(game)
	check(dashes == 4 and cuts.size() == 1 and absf(FieldMap.local(cuts[0].position).x - rim) < 0.01
		and absf(FieldMap.local(game.hero.position).x - rim) < 0.01, "dash respects the field rim and an explicit cut starts there")

	game.free()
	Scratch.clear(scratch)
	print("R6 DASH SLASH checks=%d failures=%d" % [checks, fails])
	quit(1 if fails else 0)

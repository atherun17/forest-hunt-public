extends SceneTree

const Arena := preload("res://game.gd")
const FieldMap := preload("res://field_map.gd")
const Profile := preload("res://village_profile.gd")
const HUD := preload("res://hud.gd")
const Rig := preload("res://camera_rig.gd")
const Scratch := preload("test_scratch.gd")
var checks := 0
var fails := 0
var picked: Array = []
var returns: Array = []
var _deadline_msec := 0

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		push_error(message)

func _initialize() -> void:
	_deadline_msec = Time.get_ticks_msec() + 45000
	call_deferred("run")

func _process(_delta: float) -> bool:
	if _deadline_msec > 0 and Time.get_ticks_msec() > _deadline_msec:
		push_error("r7_feel watchdog timeout")
		quit(124)
		return true
	return false

func tick(game, n: int) -> void:
	for i in n:
		game._physics_process(1.0 / 60.0)

func park(game, foe, at: Vector3) -> void:
	foe.position = at
	foe.shoved = Vector3.ZERO
	foe.recoil = Vector3.ZERO
	foe.mood = game.enemies.Mood.REST
	foe.windup_left = 1000.0

func run() -> void:
	var scratch := Scratch.create("r7-feel")
	Arena.launch_next_run = true
	var game := Arena.new()
	game.profile = Profile.new(scratch + "save.json")
	root.add_child(game)
	game.set_physics_process(false)
	game.settle_frames = 0
	game.defaults["crit_chance"] = 0.0
	game.invulnerable = 600.0
	var rig = game.rig
	check(rig.camera == game.camera and is_equal_approx(game.camera.size, Arena.Waves.rules.day_clock.camera_height), "rig bound at base size (%f)" % game.camera.size)

	# Trauma rises on a critical hit and decays to zero within 1 s.
	var foe = game.enemies._spawn(game, "charging_stag")
	foe.hp = 100000.0
	park(game, foe, Vector3(1, 0, 0))
	game.damage_enemy(foe, 5.0, Vector3(4, 0, 0), 1.0, true)
	check(rig.trauma == 0.0 and game.hitstop_left == 0.0, "ordinary sword hit does not trigger a big impact")
	game.defaults["crit_chance"] = 1.0
	game.damage_enemy(foe, 5.0, Vector3(4, 0, 0), 1.0, true)
	check(rig.trauma > 0.15, "critical sword hit adds trauma (%f)" % rig.trauma)
	var peak := 0.0
	for i in 20:
		rig.step(1.0 / 60.0)
		peak = maxf(peak, absf(game.camera.h_offset))
	check(peak <= Rig.MAX_OFFSET + 0.0001, "shake offset within cap (%f)" % peak)
	for i in 70:
		rig.step(1.0 / 60.0)
	check(rig.trauma == 0.0 and game.camera.h_offset == 0.0 and game.camera.v_offset == 0.0, "trauma decayed, camera offset cleared")
	rig.add_trauma(5.0)
	check(rig.trauma == 1.0, "trauma clamps at 1")
	rig.trauma = 0.0

	# A critical hit freezes elapsed and starts the shared cooldown.
	game.hitstop_left = 0.0
	game.hitstop_gap = 0.0
	game.defaults["crit_chance"] = 0.0
	game.damage_enemy(foe, 1.0, Vector3.ZERO, 1.0, false)
	check(game.hitstop_left == 0.0, "ordinary automatic hit does not freeze")
	game.defaults["crit_chance"] = 1.0
	game.damage_enemy(foe, 1.0, Vector3.ZERO, 1.0, true)
	check(is_equal_approx(game.hitstop_left, 0.075) and is_equal_approx(game.hitstop_gap, 0.5),
		"critical sword hit freezes for 75 ms with a 500 ms cooldown")
	var e0: float = game.elapsed
	tick(game, 2)
	check(game.elapsed == e0, "elapsed frozen during hitstop")
	tick(game, 4)
	check(game.elapsed > e0, "simulation resumes after hitstop")
	game.damage_enemy(foe, 1.0, Vector3.ZERO, 1.0, true)
	check(game.hitstop_left <= 0.0 and game.hitstop_gap > 0.0, "second critical hit inside the 0.5 s window is refused")
	game.hitstop_gap = 0.0
	game.damage_enemy(foe, 1.0, Vector3.ZERO, 1.0, false)
	check(is_equal_approx(game.hitstop_left, 0.075), "automatic critical hit also freezes for 75 ms")
	game.defaults["crit_chance"] = 0.0
	game.hitstop_left = 0.0
	game.hitstop_gap = 0.0

	# An isolated foe in the open meadow travels the first stage's 1.2 m.
	park(game, foe, FieldMap.world(Vector2(FieldMap.CAMP_RADIUS + 3.0, 0.0)))
	game.hero.position = FieldMap.world(Vector2(-(FieldMap.CAMP_RADIUS + 3.0), 0.0))
	var start: Vector3 = foe.position
	game.damage_enemy(foe, 1.0, FieldMap.ACROSS_N * 2.0, 1.0, true)
	for i in 40:
		game.enemies.step(1.0 / 60.0, game)
	var moved: float = foe.position.distance_to(start)
	check(absf(moved - 1.2) < 0.03, "regular foe knockback %f m" % moved)
	# Rim: a push outward from the 36x22 field edge never leaves FieldMap bounds.
	park(game, foe, FieldMap.world(Vector2(FieldMap.HALF.x - 0.55, 0.0)))
	game.damage_enemy(foe, 1.0, FieldMap.ACROSS_N * 6.0, 1.0, true)
	for i in 40:
		game.enemies.step(1.0 / 60.0, game)
	check(FieldMap.inside(foe.position, 0.45), "rim shove stays in bounds (%s)" % foe.position)
	# Squash decays back to the base scale.
	park(game, foe, Vector3(1, 0, 0))
	foe.squash = game.enemies.SQUASH_TIME
	game.enemies.step(0.01, game)
	check(not foe.body.scale.is_equal_approx(foe.base_scale), "squash changes scale")
	for i in 6:
		game.enemies.step(0.02, game)
	check(foe.body.scale.is_equal_approx(foe.base_scale), "squash returns to base scale")

	# Boss: camera zoom out and back, no knockback.

	for mini in game.bosses.encounters.minibosses:
		game.bosses.spawned[mini.id] = true
	game.bosses.trigger_final_boss(game)
	game.bosses.step(0, game)
	var core = game.bosses.active.back().body
	rig.step(0.6)
	check(is_equal_approx(game.camera.size, Arena.Waves.rules.day_clock.camera_height), "Boss entrance retains the selected camera")
	game.toggle_zoom()
	rig.step(1.6)
	check(is_equal_approx(game.camera.size, Arena.Waves.rules.day_clock.camera_wide_height), "Wide camera stays wide during combat")
	var bp: Vector3 = core.position
	game.damage_enemy(core, 5.0, Vector3(5.0, 0.0, 0.0), 1.0, true)
	for i in 30:
		game.enemies.step(1.0 / 60.0, game)
	check(core.position.distance_to(bp) < 0.1, "boss does not get knocked back")
	core.hp = 0.0
	rig.step(0.5)
	rig.step(1.0)
	check(is_equal_approx(game.camera.size, Arena.Waves.rules.day_clock.camera_wide_height), "camera stays wide after prey defeat (%f)" % game.camera.size)

	# Trail: none at idle, visible geometry during a real strike.
	var trail = game.trail
	for i in 5:
		trail.step(0.05, false)
	check(not trail.visible and trail.drawn_samples < 2, "trail empty at idle")
	check(trail.ready_to_draw(), "trail bound to the sword")
	game.blade.request_attack()
	var best := 0
	for i in 12:
		game.move_hero(1.0 / 60.0)
		best = maxi(best, trail.drawn_samples)
	check(best >= 2, "trail drew %d samples during the swing" % best)
	check(trail.mesh != null and trail.mesh.get_surface_count() <= 1, "trail is a single surface")
	for i in 40:
		trail.step(0.05, false)
	check(not trail.visible, "trail gone after the swing")

	game.free()
	paused = false

	# Cards: presses inside 0.18 s are ignored, later ones work.
	root.size = Vector2i(1280, 720)
	root.content_scale_size = root.size
	var layer := CanvasLayer.new()
	root.add_child(layer)
	var hud := HUD.new()
	layer.add_child(hud)
	var card := {"id": "slash", "name": "A", "category": "B", "description": "C", "detail": "D", "level": 1}
	hud.choice_picked.connect(func(index): picked.append(index))
	hud.retry_requested.connect(func(): returns.append("retry"))
	hud.show_choices([card, card], 2)
	var screens = hud.screens
	var shade := screens.get_child(0) as ColorRect
	check(shade.color.a == 0.0 and screens.options[0].scale.x < 0.9 and screens.sheet.modulate.a == 0.0, "cards start hidden and small")
	hud.input_after_msec = 0	# isolate the modal's own guard from the hud's
	screens.options[0].pressed.emit()
	check(picked.is_empty(), "card press inside 0.18 s is ignored by the modal")
	await create_timer(0.1).timeout
	await process_frame
	check(shade.color.a > 0.0 and screens.options[0].modulate.a > 0.0 and screens.options[1].scale.x < 1.0, "cards mid-transition (%f %f %f)" % [shade.color.a, screens.options[0].modulate.a, screens.options[1].scale.x])
	await create_timer(0.45).timeout
	check(is_equal_approx(shade.color.a, screens.SHADE.a) and screens.options[1].scale.is_equal_approx(Vector2.ONE) and screens.options[1].modulate.a == 1.0, "cards settled")
	screens.options[1].pressed.emit()
	check(picked == [1], "card press after 0.18 s picks (%s)" % [picked])
	hud.close_choices()

	# The tween runs while the tree is paused (modal is process ALWAYS).
	hud.show_choices([card, card], 2)
	paused = true
	await create_timer(0.1).timeout
	check(screens.options[0].modulate.a > 0.0, "cards animate while paused")
	paused = false
	hud.close_choices()

	# Result popup animates and its buttons work.
	hud.show_result(false, 105, 12, [])
	var sheet = screens.sheet
	check(sheet.scale.x < 1.0 and sheet.modulate.a == 0.0, "result starts small and clear")
	# A busy machine can skip past the 0.18 s fade between process frames.
	var result_tween: Tween = screens.fx
	result_tween.pause()
	result_tween.custom_step(0.15)
	check(sheet.modulate.a > 0.0 and sheet.modulate.a < 1.0 and not sheet.scale.is_equal_approx(Vector2.ONE), "result mid-drop (a=%f s=%f)" % [sheet.modulate.a, sheet.scale.x])
	result_tween.play()
	await create_timer(0.8).timeout
	check(sheet.scale.is_equal_approx(Vector2.ONE) and sheet.modulate.a == 1.0, "result settled")
	for row_node in sheet.get_children():
		check(row_node.modulate.a == 1.0, "row %s visible" % row_node.name)
	var restart := sheet.get_node("RestartRun") as Button
	check(restart.has_focus(), "Result focuses the restart action")
	while Time.get_ticks_msec() < hud.input_after_msec:
		await process_frame
	restart.pressed.emit()
	check(returns == ["retry"], "Result triggers restart after the transition")
	hud.free()
	Scratch.clear(scratch)
	print("r7_feel checks=%d failures=%d" % [checks, fails])
	quit(1 if fails else 0)

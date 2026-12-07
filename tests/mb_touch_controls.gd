extends SceneTree

const Game := preload("res://game.gd")
const Scratch := preload("test_scratch.gd")
const RESOLUTIONS := [Vector2i(2400, 1080), Vector2i(1920, 1080), Vector2i(2048, 1536)]
const NOTCH := Vector4(60, 24, 40, 20)

var game: Game
var failures := 0
var checks := 0
var resolution: Vector2i


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var scratch := Scratch.create("mb-touch")
	root.content_scale_size = Vector2i(1280, 720)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	for i in RESOLUTIONS.size():
		resolution = RESOLUTIONS[i]
		root.size = resolution
		Game.launch_next_run = true
		game = preload("res://main.tscn").instantiate() as Game
		game.profile = Game.Profile.new(scratch + "%d.json" % i)
		game.rng.seed = 346
		root.add_child(game)
		await process_frame
		game.form_ui._pick_weapon("sword")
		game.set_physics_process(false)
		game.hud.focus_pause_ready = false
		game.touch_controls.live = true
		game.touch_controls.show()
		game.touch_controls.set_process_input(true)
		game.hud.fit_safe_area(NOTCH)
		game.blade.suppress_until = 0
		game.blade.wait_for_release = false
		await process_frame
		check(root.size == resolution, "physical window size")
		var expected := Vector2(1280, resolution.y * 1280.0 / resolution.x) if resolution.x * 720 <= resolution.y * 1280 else Vector2(resolution.x * 720.0 / resolution.y, 720)
		check(root.get_visible_rect().size.distance_to(expected) < 2.0, "expanded logical viewport")
		check(game.form_controls.runner.actions.spec(1, "0").card == "crosscut",
			"new run starts with Crosscut on the touch bar")
		check_layout()
		check_stick()
		check_actions()
		game.free()
	Scratch.clear(scratch)
	print("MB_TOUCH_CONTROLS %d/%d checks" % [checks - failures, checks])
	quit(1 if failures else 0)


func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL %s %s" % [resolution, description])


func check_layout() -> void:
	var touch: Control = game.touch_controls
	var circles: Dictionary = touch.hit_circles()
	var minimums := {"attack": 80, "dash": 58, "auto_blade": 40, "pause": 31, "utility_0": 40, "utility_1": 40}
	var pause: Vector3 = circles.pause
	var pause_center := Vector2(pause.x, pause.y)
	var minimap: Control = game.hud.get_children().filter(func(child: Node): return child.has_method("map_rect"))[0]
	for hud_rect: Rect2 in [game.hud.kill_rect(), minimap.map_rect()]:
		check(pause_center.distance_to(pause_center.clamp(hud_rect.position, hud_rect.end)) >= pause.z, "pause clears top-right HUD")
	var right_thumb := ["attack", "dash"]
	for i in 4:
		minimums["skill_%d" % i] = 50
		right_thumb.append("skill_%d" % i)
	var safe := Rect2(Vector2.ZERO, touch.size).grow(-24)
	var labels := circles.keys()
	var rects: Array[Rect2] = [touch._talk_rect(), touch.auto_spend_rect()]
	check(touch.get_global_rect().position.is_equal_approx(Vector2(NOTCH.x, NOTCH.y)), "layout starts inside safe area")
	check(circles.size() == minimums.size(), "new loadout shows the skill bar and hides old rank buttons")
	for i in labels.size():
		var name: String = labels[i]
		var c: Vector3 = circles[name]
		var center := Vector2(c.x, c.y)
		check(c.z >= float(minimums[name]), name + " hit radius")
		check(safe.encloses(Rect2(center - Vector2.ONE * c.z, Vector2.ONE * 2.0 * c.z)), name + " safe margin")
		if name in right_thumb:
			check(center.distance_to(touch.size) <= 330.0, name + " right-thumb reach")
		for j in range(i + 1, labels.size()):
			var other: Vector3 = circles[labels[j]]
			check(center.distance_to(Vector2(other.x, other.y)) >= c.z + other.z, name + " separated from " + labels[j])
		for rect: Rect2 in rects:
			check(center.distance_to(center.clamp(rect.position, rect.end)) >= c.z, name + " separated from rectangular controls")
	for rect: Rect2 in rects:
		check(safe.encloses(rect), "rectangular button safe margin")
	check(rects[0].size.y >= 64 and not rects[0].intersects(rects[1]), "talk button height and separation")


func check_stick() -> void:
	var touch: Control = game.touch_controls
	var zone: Rect2 = touch.stick_zone()
	var point := zone.position + Vector2(zone.size.x * 0.45, 170.0)
	check(is_equal_approx(zone.end.x + touch.get_global_rect().position.x, root.get_visible_rect().size.x * 0.45), "left 45 percent")
	tap(Vector2(point.x, 40.0))
	var artifact_point := game.hud.get_global_transform_with_canvas() * game.hud.artifacts_rect().get_center()
	tap(touch.get_global_transform_with_canvas().affine_inverse() * artifact_point)
	check(is_instance_valid(game.form_ui.loadout_panel) and touch.stick_finger < 0,
		"Artifact HUD opens the combat set loadout without starting the stick")
	game.form_ui._close_loadout()
	game.blade.suppress_until = 0
	tap(Vector2(zone.end.x + 2.0, point.y))
	check(touch.stick_finger < 0, "HUD and right side excluded")
	send(point, true)
	check(touch.stick_finger == 0 and touch.stick_origin.is_equal_approx(point) and touch.axis == Vector2.ZERO, "stick opens under finger at neutral")
	drag(point + Vector2(6.0, 8.0))
	check(touch.axis == Vector2.ZERO, "radial deadzone")
	drag(point + Vector2(90.0, 0.0))
	check(is_equal_approx(touch.axis.length(), 1.0), "full travel")
	drag(point + Vector2(130.0, 0.0))
	check(touch.stick_origin.is_equal_approx(point + Vector2(40.0, 0.0)), "origin follows past maximum travel")
	check(touch.stick_tip.is_equal_approx(point + Vector2(130.0, 0.0)), "handle follows the finger")
	var sword: Vector2 = touch._sword()
	send(sword, true, 1)
	check(touch.sword_finger == 1 and touch.axis.length() > 0.99, "second finger attacks while stick is engaged")
	send(sword, false, 1)
	send(point + Vector2(130.0, 0.0), false)
	check(touch.stick_finger < 0 and touch.axis == Vector2.ZERO, "release returns to neutral")


func check_actions() -> void:
	var touch: Control = game.touch_controls
	var circles: Dictionary = touch.hit_circles()
	for fraction in [0.0, 0.9]:
		for name: String in circles:
			if name == "pause":
				continue
			var c: Vector3 = circles[name]
			var at := Vector2(c.x - c.z * float(fraction), c.y)
			if name == "attack":
				game.blade.attack_buffer = 0.0
				tap(at)
				check(game.blade.attack_buffer > 0, name + " input")
			elif name == "dash":
				game.blade.dash_buffer = false
				tap(at)
				check(game.blade.dash_buffer, name + " input")
			elif name == "auto_blade":
				var before: bool = game.profile.data.auto_blade_enabled
				tap(at)
				check(game.profile.data.auto_blade_enabled != before, name + " input")
			elif name == "utility_0":
				game.profile.data.queued_meal = "hunter_stew"
				tap(at)
				check(game.profile.data.queued_meal == "", name + " input")
			elif name == "utility_1":
				game.profile.data.queued_consumable = "trail_tonic"
				game.profile.data.consumables["trail_tonic"] = 1
				tap(at)
				check(game.profile.data.queued_consumable == "", name + " input")
			elif name.begins_with("skill_"):
				var slot := int(name.get_slice("_", 1))
				var host = game.form_controls
				var actions = host.runner.actions
				game.profile.set_auto_blade(false)
				game.blade.interrupt(game)
				game.blade.dash_buffer = false
				game.blade.attack_buffer = 0.0
				send(at, true)
				check(game.form_ui.press_slot == slot, name + " input")
				send(at, false)
				if slot == 0:
					check(actions.body_slot(host.HERO) == "0", "Crosscut starts on release")
				for tick in 36:
					game.move_hero(1.0 / 60.0)
					host.step(1.0 / 60.0)
				check(game.form_ui.press_slot == -1, name + " clears touch on release")
				if slot == 0:
					check(actions.cooldown_ticks(host.HERO, "0") > 0, "Crosscut casts on release")
					for tick in 365:
						game.move_hero(1.0 / 60.0)
						host.step(1.0 / 60.0)
				else:
					check(not actions.body_busy(host.HERO), name + " empty slot does not cast")
	var auto_rect: Rect2 = touch.auto_spend_rect()
	var previous_auto: bool = game.form_controls.auto_spend
	tap(auto_rect.get_center())
	check(not game.form_ui.show_auto_spend() and game.form_controls.auto_spend == previous_auto,
		"debug auto-spend is hidden and cannot be tapped on touch")
	tap(auto_rect.position + auto_rect.size * 0.95)
	check(game.form_controls.auto_spend == previous_auto, "former debug button edge does not respond")
	var pause: Vector3 = circles.pause
	for fraction in [0.0, 0.9]:
		tap(Vector2(pause.x - pause.z * float(fraction), pause.y))
		check(paused, "pause input")
		game.hud.resume_game()
	game.hero.global_position = game.town.ground.to_global(game.town._target("guild"))
	var rect: Rect2 = touch._talk_rect()
	for point in [rect.get_center(), rect.position + rect.size * 0.95]:
		tap(point)
		check(game.visiting == "guild", "talk input")
		game.close_visit()


func tap(at: Vector2) -> void:
	send(at, true)
	send(at, false)


func send(at: Vector2, down: bool, finger := 0) -> void:
	var event := InputEventScreenTouch.new()
	event.index = finger
	event.pressed = down
	event.position = game.touch_controls.get_global_transform_with_canvas() * at
	root.push_input(event, true)


func drag(at: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = 0
	event.position = game.touch_controls.get_global_transform_with_canvas() * at
	root.push_input(event, true)

extends SceneTree

# Town touch controls: walking stick + talk button, hidden on desktop.
const Arena := preload("res://game.gd")
const Profile := preload("res://village_profile.gd")
const Words := preload("res://village_text.gd")
const Scratch := preload("test_scratch.gd")
var checks := 0
var fails := 0
var heard: Array = []

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		push_error(message)

func _initialize() -> void:
	call_deferred("run")

func tap(index: int, at: Vector2, pressed := true) -> InputEventScreenTouch:
	var finger := InputEventScreenTouch.new()
	finger.index = index
	finger.position = at
	finger.pressed = pressed
	return finger

func hero_at(world) -> Vector2:
	return Vector2(world.hero.position.x, world.hero.position.z)

func place_hero(world, id: String) -> void:
	var p: Array = world.places[id].npc.position
	world.hero.position = Arena.FieldMap.world(Vector2(p[0], p[1]))

func settle() -> void:
	await process_frame
	await process_frame

func go_live(touch) -> void:
	touch.live = true
	touch.set_process(true)
	touch.set_process_input(true)
	touch.overlay.apply_touch_layout()

func run() -> void:
	var scratch := Scratch.create("r6-shared-touch")
	var game := Arena.new()
	game.profile = Profile.new(scratch + "save.json")
	root.add_child(game)
	game.set_physics_process(false)
	var hud := game.hud
	var touch := game.touch_controls
	check(not touch.live and not touch.visible, "Desktop hides the shared touch controls")
	check(touch.mouse_filter == Control.MOUSE_FILTER_IGNORE and touch.process_mode == Node.PROCESS_MODE_ALWAYS,
		"The native touch layer is shared")
	touch.live = true
	touch.set_process(true)
	touch.set_process_input(true)
	await settle()
	check(touch.visible and hud.touch_live(), "Touch controls show in town")
	var stick := touch.get_global_transform_with_canvas() * touch._stick()
	touch._input(tap(1, stick + Vector2(-37, 0)))
	check(touch.stick_finger == 1 and touch.axis.x < -0.5 and absf(touch.axis.y) < 0.01, "Stick press drives the shared hero")
	var start := game.hero.position
	for i in 30:
		game.move_hero(1.0 / 60.0)
	check(game.hero.position.distance_to(start) > 0.3, "The touch stick walks through the town")
	touch._input(tap(1, stick, false))
	check(touch.contacts.is_empty() and touch.axis == Vector2.ZERO, "Releasing zeroes the stick axis")
	game.town.start(game.words, "guild")
	var talk := touch.get_global_transform_with_canvas() * touch._talk_rect().get_center()
	touch._input(tap(2, talk))
	check(touch.talk_finger == 2 and not paused, "Talk press is held until release")
	var ghost := InputEventMouseButton.new()
	ghost.device = InputEvent.DEVICE_ID_EMULATION
	ghost.button_index = MOUSE_BUTTON_LEFT
	ghost.pressed = true
	ghost.position = talk
	root.push_input(ghost)
	check(not paused, "Emulated mouse does not trigger a duplicate")
	touch._input(tap(2, talk, false))
	check(touch.talk_finger < 0 and game.visiting == "guild" and paused, "Touch release pauses in the nearby facility")
	game.close_visit()
	await settle()
	touch._input(tap(3, talk))
	touch._input(tap(3, talk - Vector2(180, 0), false))
	check(touch.contacts.is_empty() and game.visiting.is_empty(), "Sliding off cancels the talk action")
	game.hero.position = Arena.FieldMap.world(Vector2(40, 20))
	touch._input(tap(4, talk))
	check(touch.talk_finger < 0 and game.visiting.is_empty(), "Talk does nothing away from a facility")
	hud.fit_safe_area(Vector4(60, 0, 40, 0))
	await settle()
	stick = touch.get_global_transform_with_canvas() * touch._stick()
	touch._input(tap(5, stick + Vector2(37, 0)))
	check(touch.stick_finger == 5 and touch.axis.x > 0.5, "Inset stick reads the touch where drawn")
	paused = true
	await settle()
	check(not touch.visible and touch.stick_finger < 0 and touch.axis == Vector2.ZERO, "Pausing releases touch state")
	paused = false
	await settle()
	check(touch.visible, "The same touch layer returns after the pause")
	game.sync_reroll()
	check(not hud.reroll_text.begins_with("R ") and not hud.reroll_text.is_empty(), "Touch reroll uses localized input wording")
	touch.live = false
	game.sync_reroll()
	check(hud.reroll_text.begins_with("R "), "Desktop reroll includes its key")
	for lang in ["ko", "en"]:
		var words := Words.new(lang)
		for key in ["port.town.touch_talk", "ui.r4.pick_touch"]:
			check(not words.get_text(key).is_empty(), "Touch text resolves: " + lang + " " + key)
	game.free()
	Scratch.clear(scratch)
	print("R6 TOUCH checks=%d failures=%d" % [checks, fails])
	quit(int(fails > 0))

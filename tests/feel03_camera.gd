extends SceneTree

const Game := preload("res://game.gd")
const Scratch := preload("test_scratch.gd")
const DEFAULT := Game.Profile.DEFAULT_CAMERA_DISTANCE

var game: Game
var save_path: String
var failures := 0
var total := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	root.size = Vector2i(1280, 720)
	root.content_scale_size = root.size
	var scratch := Scratch.create("feel03")
	save_path = scratch.path_join("save.json")
	var legacy := FileAccess.open(save_path, FileAccess.WRITE)
	legacy.store_string('{"gold":27}')
	legacy.close()
	open_game()
	await process_frame

	check(is_equal_approx(game.camera.size, 10.0) and game.profile.data.gold == 27,
		"old saves get the wider field default and keep their wallet")
	wheel(MOUSE_BUTTON_WHEEL_DOWN, 0.5)
	game._step_camera_distance(0.03)
	check(game.camera_distance > DEFAULT and game.framed_camera_distance > DEFAULT
		and game.framed_camera_distance < game.camera_distance, "fractional wheel input has a smooth intermediate frame")
	wheel(MOUSE_BUTTON_WHEEL_UP, 0.5)
	game._step_camera_distance(1.0)
	check(is_equal_approx(game.camera.size, 10.0), "reverse wheel restores the field default")

	game.touch_controls.set_arena_touch(true)
	game.hero.position = Game.FieldMap.world(Vector2(18, 0))
	game.camera.position = game.field_camera_target(game.hero.position)
	game.sync_hud()
	await process_frame
	var first := Vector2(490, 260)
	var second := Vector2(810, 230)
	touch(6, first, true)
	drag(6, first + Vector2(3, 0))
	check(is_equal_approx(game.camera_distance, DEFAULT), "one finger does not zoom")
	touch(7, second, true)
	drag(7, second + Vector2(98, 0))
	check(game.camera_distance < DEFAULT and game.touch_controls.axis.is_zero_approx(),
		"spread takes over an idle floating stick and zooms in")
	drag(7, second - Vector2(50, 0))
	check(game.camera_distance > DEFAULT, "pinch zooms out on a phone")
	touch(6, first, false, true)
	var released := game.camera_distance
	drag(7, second)
	touch(7, second, false)
	check(is_equal_approx(game.camera_distance, released) and game.camera_touches.is_empty(),
		"cancelled finger breaks the pair and releases the gesture")
	var stick := game.touch_controls.get_global_transform_with_canvas() * game.touch_controls.stick_zone().get_center()
	touch(6, stick, true)
	drag(6, stick + Vector2(55, 0))
	touch(7, second, true)
	drag(7, second + Vector2(56, 0))
	check(game.touch_controls.axis.x > 0.0 and is_equal_approx(game.camera_distance, released),
		"a movement finger and a free finger continue to move without zooming")
	touch(6, stick, false)
	touch(7, second, false)

	game.hud.pause_game()
	game.hud.screens.settings()
	await process_frame
	var slider := game.hud.screens.sheet.get_node("CameraDistance") as HSlider
	var target := slider.get_global_rect().position + Vector2(200, slider.size.y * 0.5)
	var motion := InputEventMouseMotion.new()
	motion.position = target
	root.push_input(motion, true)
	click(target, true)
	check(slider.value > DEFAULT and is_equal_approx(game.profile.data.camera_distance, DEFAULT),
		"the settings drag previews its value before saving")
	click(target, false)
	var saved := slider.value
	check(is_equal_approx(Game.Profile.new(save_path).data.camera_distance, saved),
		"releasing the settings slider saves the chosen value to disk")
	game.hud.resume_game()
	paused = false
	game.free()
	open_game()
	await process_frame
	check(is_equal_approx(game.camera_distance, saved) and game.camera.size > 10.0,
		"the next game starts from the saved distance")

	game.hunt_trails.nest_revealed = true
	game.hero.position = Game.FieldMap.world(game.hunt_trails.nest + Vector2(-4.4, -2.0))
	game.bosses.trigger_final_boss(game)
	check(game.bosses.borg_body() != null, "Borg is present for the distance check")
	var initial := game.camera.size
	wheel(MOUSE_BUTTON_WHEEL_DOWN, 1.0)
	game._step_camera_distance(1.0)
	check(game.camera.size > initial and is_equal_approx(game.camera.size, game.field_camera_height(game.camera_distance)),
		"wheel changes the same field zoom in the Borg encounter")
	game.hero.position = Game.FieldMap.camp_world()
	game.step_simulation(1.0 / 60.0)
	check(is_equal_approx(game.camera.size, game.field_camera_height(game.camera_distance)),
		"leaving Borg keeps the adjusted distance")
	var field_size := game.camera.size
	game.hud.pause_game()
	wheel(MOUSE_BUTTON_WHEEL_UP, 1.0)
	game._step_camera_distance(1.0)
	check(game.camera.size == field_size, "paused settings do not pass the wheel to the field")
	game.free()
	Scratch.clear(scratch)
	print("FEEL-03: %d/%d checks passed" % [total - failures, total])
	quit(0 if failures == 0 else 1)


func open_game() -> void:
	game = preload("res://main.tscn").instantiate()
	game.profile = Game.Profile.new(save_path)
	game.audio.playback_enabled = false
	Game.launch_next_run = true
	root.add_child(game)
	game.set_physics_process(false)
	game.hud.focus_pause_ready = false
	game.form_ui._pick_weapon("sword")


func check(condition: bool, description: String) -> void:
	total += 1
	failures += int(not condition)
	print("%s %s" % ["PASS" if condition else "FAIL", description])


func wheel(button: MouseButton, amount: float) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = true
	event.factor = amount
	event.position = Vector2(605, 280)
	root.push_input(event, true)


func click(at: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = at
	event.pressed = pressed
	root.push_input(event, true)


func touch(index: int, at: Vector2, pressed: bool, canceled := false) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = pressed
	event.canceled = canceled
	root.push_input(event, true)


func drag(index: int, at: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = at
	root.push_input(event, true)

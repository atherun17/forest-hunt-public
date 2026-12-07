extends SceneTree

const Demo := preload("res://ui/mb_equip_component/demo.tscn")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var directory := OS.get_environment("FH_MB_C15A_CAPTURE")
	if directory.is_empty() or not DirAccess.dir_exists_absolute(directory):
		push_error("Set FH_MB_C15A_CAPTURE to an existing capture directory.")
		quit(1)
		return

	var demo := Demo.instantiate()
	root.add_child(demo)
	await create_timer(1.25).timeout
	if not await capture(directory.path_join("01-four-slots.jpg")):
		quit(1)
		return

	var ui = demo.component
	var selections := []
	ui.slot_selected.connect(func(group, index): selections.append([group, index]))
	ui.display(demo.make_data(8))
	await create_timer(1.0).timeout
	var button: Button = ui.artifact_slots.get_child(7)
	var position := button.get_global_rect().get_center()
	for pressed in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.index = 0
		touch.position = position
		touch.pressed = pressed
		Input.parse_input_event(touch)
		await process_frame
	if selections != [["artifact", 7]] or not ui.preview_label.text.begins_with("아티팩트 8번 칸"):
		push_error("Touch selection failed: %s" % [selections])
		quit(1)
		return
	if not await capture(directory.path_join("02-eight-slots-touch.jpg")):
		quit(1)
		return
	print("PASS: native_screen_touch_artifact_8 and two 1280x720 JPEG frames")
	await create_timer(2.25).timeout
	quit(0)


func capture(path: String) -> bool:
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	if frame.get_size() != Vector2i(1280, 720):
		push_error("Unexpected frame size: %s" % frame.get_size())
		return false
	var result := frame.save_jpg(path, 0.88)
	if result != OK:
		push_error("Cannot save frame: %s (%s)" % [path, error_string(result)])
	return result == OK

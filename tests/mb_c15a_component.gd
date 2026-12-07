extends SceneTree

const Demo := preload("res://ui/mb_equip_component/demo.tscn")
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(value: bool, name: String) -> void:
	if not value:
		failures += 1
		print("FAIL: ", name)
	else:
		print("PASS: ", name)


func run() -> void:
	root.size = Vector2i(1280, 720)
	var demo := Demo.instantiate()
	root.add_child(demo)
	await process_frame
	var ui = demo.component
	check(ui.weapon_slots.get_child_count() == 3 and ui.cards.get_child_count() == 4,
		"weapon_and_card_groups")
	for card in ui.cards.get_children():
		check(card.get_child_count() == 3, "each_card_has_own_tags")
	for count in [0, 4, 6, 8]:
		ui.display(demo.make_data(count))
		check(ui.artifact_slots.get_child_count() == count, "artifact_count_%d" % count)
		check(ui.granted_labels.get_child_count() == 2
			and ui.granted_labels.get_child(0) is Label, "granted_tags_do_not_occupy_%d" % count)

	var data: Dictionary = demo.make_data(4)
	data.preview = "external preview"
	data.rejection = "external\r\nrefusal"
	ui.display(data)
	check(ui.preview_label.text == data.preview and ui.rejection_label.text == data.rejection,
		"caller_feedback_passthrough")

	var emitted := []
	ui.slot_selected.connect(func(group, index): emitted.append([group, index]))
	ui.weapon_slots.get_child(0).pressed.emit()
	ui.weapon_slots.get_child(2).pressed.emit()
	ui.cards.get_child(1).get_child(0).pressed.emit()
	ui.cards.get_child(1).get_child(2).pressed.emit()
	ui.artifact_slots.get_child(2).pressed.emit()
	check(emitted == [["weapon", 0], ["basic_tag", 1], ["card", 1], ["card_tag_1", 1], ["artifact", 2]],
		"selection_signal_routes_every_group")
	check(ui.preview_label.text.begins_with("아티팩트 3번 칸"), "caller_updates_feedback_on_selection")
	quit(1 if failures else 0)

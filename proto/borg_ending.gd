extends CanvasLayer

signal resume_requested

const Chronicle := preload("res://ui/chronicle_skin.gd")
const Dialogue := preload("res://village_dialogue.gd")
const SafeArea := preload("res://safe_area.gd")
const KoreanWrap := preload("res://ui/korean_wrap.gd")

var _error := Label.new()
var _center := CenterContainer.new()


func show_ending(words: Dialogue.Text) -> void:
	layer = 8
	process_mode = Node.PROCESS_MODE_ALWAYS
	var screen := ColorRect.new()
	screen.color = Color("#1d1713")
	add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var art := TextureRect.new()
	art.texture = Dialogue.CAMPFIRE_STILL
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.modulate = Color("#736c61")
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(art)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	screen.add_child(_center)
	_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	SafeArea.follow(_center, _fit_content)
	var wood := PanelContainer.new()
	wood.theme = Chronicle.theme(18)
	wood.add_theme_stylebox_override("panel", Chronicle.wood())
	_center.add_child(wood)
	var paper := PanelContainer.new()
	paper.add_theme_stylebox_override("panel", Chronicle.paper())
	wood.add_child(paper)
	var contents := VBoxContainer.new()
	contents.custom_minimum_size.x = 454
	contents.add_theme_constant_override("separation", 10)
	paper.add_child(contents)
	var title := _line(contents, words.get_text("ui.borg_ending.title"), 36)
	title.add_theme_font_override("font", Chronicle.Serif)
	contents.add_child(Chronicle.divider(true))
	_line(contents, words.get_text("ui.regions.next_story"), 16).add_theme_color_override("font_color", Chronicle.FADED_INK)
	_line(contents, words.get_text("port.stages.reedwood.name"), 26)
	_line(contents, Dialogue.find_scene(Dialogue.DOZING, words).teaser, 19)
	contents.add_child(Chronicle.divider(true))
	_line(contents, words.get_text("ui.borg_ending.credits"), 16).add_theme_color_override("font_color", Chronicle.FADED_INK)
	_line(contents, words.get_text("ui.borg_ending.team"), 20)
	_line(contents, words.get_text("ui.borg_ending.contributors"), 15)

	contents.add_child(_error)
	_error.text = words.get_text("ui.checkpoint.error")
	_error.add_theme_color_override("font_color", Color("#822f24"))
	_error.hide()
	var resume := Button.new()
	resume.name = "ContinueHunting"
	resume.text = words.get_text("ui.borg_ending.continue")
	resume.custom_minimum_size.y = 54
	resume.pressed.connect(resume_requested.emit)
	contents.add_child(resume)
	Chronicle.primary_action(resume)
	resume.grab_focus()
	art.modulate.a = 0.0
	_center.modulate.a = 0.0
	var curtain := create_tween().set_parallel()
	curtain.tween_property(art, "modulate:a", 1.0, 0.55)
	curtain.tween_property(_center, "modulate:a", 1.0, 0.55)


func report_save_error() -> void:
	_error.show()


func _fit_content() -> void:
	SafeArea.apply_to(_center)


func _line(parent: VBoxContainer, caption: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = KoreanWrap.keep_words(caption)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Chronicle.INK)
	parent.add_child(label)
	return label

extends CanvasLayer
## S2 and S3 use the village camera and the existing dialogue portraits.

signal place_changed(place: String)
signal viewport_resized(place: String)
signal scene_finished(id: String)
signal wardstone_flicker

const Dialogue := preload("res://village_dialogue.gd")
const Portrait := preload("res://dialogue_portrait.gd")
const NOTICE_ART := preload("res://assets/story/borg_notice.webp")
const KoreanWrap := preload("res://ui/korean_wrap.gd")
const Chronicle := preload("res://ui/chronicle_skin.gd")
const MORNING := Dialogue.MOTIVE_MORNING
const GUILD := Dialogue.MOTIVE_GUILD
const PLACE_NAMES := {"inn": "inn", "stone": "hearth", "guild": "guild"}

var field_goal := ""
var _dialogue: Dialogue
var _words
var _save: Callable
var _cover := Control.new()
var _fade := ColorRect.new()
var _transition: Tween
var _portrait := Portrait.new()
var _art := TextureRect.new()
var _place_id := ""
var _place := Label.new()
var _card := PanelContainer.new()
var _speaker := Label.new()
var _line := Label.new()
var _error := Label.new()
var _next := Button.new()
var _skip := Button.new()


static func next_scene(profile) -> String:
	if not profile.data.get("prologue_complete", false):
		return ""
	if profile.data.dialogue_history.has(MORNING):
		return "" if profile.data.dialogue_history.has(GUILD) else GUILD
	if profile.settled_expeditions() > 0 or not profile.expedition_checkpoint().is_empty():
		return ""
	return MORNING


func _ready() -> void:
	layer = 8
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_cover)
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cover.add_child(_fade)
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.color = Color("#171d1c00")
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover.add_child(_portrait)
	_cover.add_child(_art)
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_cover.add_child(_card)
	_card.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_card.offset_left = 48.0
	_card.offset_right = -48.0
	_card.offset_top = -202.0
	_card.offset_bottom = -24.0
	_card.add_theme_stylebox_override("panel", Chronicle.paper())
	_card.theme = Chronicle.theme(17)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 5)
	_card.add_child(content)
	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation", 14)
	content.add_child(heading)
	heading.add_child(_speaker)
	_speaker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(_place)
	content.add_child(Chronicle.divider(true))
	content.add_child(_line)
	content.add_child(_error)
	_place.add_theme_font_size_override("font_size", 17)
	_place.add_theme_color_override("font_color", Chronicle.FADED_INK)
	_speaker.add_theme_font_override("font", Chronicle.Serif)
	_speaker.add_theme_font_size_override("font_size", 24)
	_speaker.add_theme_color_override("font_color", Chronicle.INK)
	heading.custom_minimum_size.y = Chronicle.Serif.get_height(24)
	_line.add_theme_font_size_override("font_size", 24)
	_line.autowrap_mode = TextServer.AUTOWRAP_WORD
	_line.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_error.add_theme_color_override("font_color", Color("#822f24"))
	_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 12)
	content.add_child(buttons)
	_skip.name = "Skip"
	_next.name = "Next"
	_line.name = "StoryLine"
	for button: Button in [_skip, _next]:
		button.custom_minimum_size = Vector2(124, 48)
		buttons.add_child(button)
	Chronicle.primary_action(_next)
	_skip.pressed.connect(_finish)
	_next.pressed.connect(_advance)
	get_viewport().size_changed.connect(_on_viewport_resized)
	hide()


func play(id: String, words, save: Callable) -> void:
	var scene := Dialogue.motive_opening(id)
	assert(scene.get("stops", false))
	field_goal = ""
	if id == GUILD and scene.beats.back().has("objective"):
		field_goal = str(scene.beats.pop_back().objective)
	_words = words
	_save = save
	_dialogue = Dialogue.new(id, scene)
	_skip.text = _words.get_text("ui.dialogue.skip")
	_error.hide()
	show()
	_show_beat()
	_next.grab_focus()


func _show_beat() -> void:
	while _dialogue.current().has("place"):
		var place: String = _dialogue.current().place
		_place_id = place
		_place.text = _words.get_text("port.places." + PLACE_NAMES[place] + ".name")
		place_changed.emit(place)
		if _transition:
			_transition.kill()
		_fade.color.a = 0.88
		_transition = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_transition.tween_property(_fade, "color:a", 0.0, 0.28)
		_dialogue.advance()
	var beat := _dialogue.current()
	_speaker.text = Dialogue.speaker_name(beat.get("speaker", ""), _words)
	_speaker.visible = not _speaker.text.is_empty()
	# A location is not a narrator. Keep the heading blank on captions.
	_place.visible = _speaker.visible
	_line.text = KoreanWrap.keep_words(str(beat.get("line", beat.get("caption", beat.get("objective", "")))))
	_line.add_theme_color_override("font_color", Color("#284c45") if beat.has("objective") else Chronicle.INK)
	_next.text = _words.get_text("ui.dialogue.finish" if _dialogue.is_last() else "ui.dialogue.next")
	_art.visible = _place_id == "guild" and beat.has("caption")
	_art.texture = NOTICE_ART if _art.visible else null
	if beat.get("wardstone_flicker", false):
		wardstone_flicker.emit()
	_layout_illustrations()


func _layout_illustrations() -> void:
	var extent := get_viewport().get_visible_rect().size
	if _art.texture != null:
		var width := _art_width(extent.x)
		_art.size = Vector2(width, width * _art.texture.get_height() / _art.texture.get_width())
		var x := _art_center(extent.x) - width * 0.5
		_art.position = Vector2(x, maxf(12.0, (extent.y - 194.0 - _art.size.y) * 0.5))
	_layout_portrait()


func _on_viewport_resized() -> void:
	_layout_illustrations()
	viewport_resized.emit(_place_id)


func landmark_frame() -> Rect2:
	if _place_id not in ["inn", "guild"]:
		return Rect2()
	var extent := get_viewport().get_visible_rect().size
	var gutter := 24.0
	# The inn is the scene, not an illustration behind a photo. Reserve only
	# the future dialogue portrait on the right so the shot stays steady.
	var left := extent.x * 0.12
	var right := _art_center(extent.x) - _art_width(extent.x) * 0.5 - gutter
	if _place_id == "inn":
		left = gutter
		right = _portrait_area(extent).position.x - gutter
	return Rect2(left, gutter, right - left, extent.y + _card.offset_top - 2.0 * gutter)


func _art_width(view_width: float) -> float:
	return minf(340.0, view_width * 0.29)


func _art_center(view_width: float) -> float:
	return view_width * 0.72


func _portrait_area(extent: Vector2) -> Rect2:
	var width := minf(350.0, extent.x * 0.42)
	return Rect2(Vector2(extent.x - width - 52.0, 0), Vector2(width, maxf(0, extent.y - 155.0)))


func _layout_portrait() -> void:
	if _dialogue == null:
		return
	var beat := _dialogue.current()
	var speaker := str(beat.get("speaker", ""))
	_portrait.visible = speaker in Portrait.SPEAKERS
	if _portrait.visible:
		_portrait.show_speaker(speaker, str(beat.get("expression", "base")),
			_portrait_area(get_viewport().get_visible_rect().size))


func _advance() -> void:
	if _dialogue.is_last():
		_finish()
	else:
		_dialogue.advance()
		_show_beat()


func _finish() -> void:
	var id := _dialogue.id
	if not _save.call(id):
		_error.text = _words.get_text("ui.village.save_error")
		_error.show()
		return
	_dialogue = null
	hide()
	scene_finished.emit(id)

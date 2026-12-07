extends PanelContainer

signal slot_selected(group: String, index: int)

const Chronicle := preload("res://ui/chronicle_skin.gd")
const Icon := preload("res://art/combat_library/ledger_icon.gd")
const EMPTY_INK := Color("#6e5a43")

var english := false
var weapon_slots: HFlowContainer
var cards: VBoxContainer
var artifact_slots: HFlowContainer
var granted_labels: VBoxContainer
var preview_label: Label
var rejection_label: Label
var selected_label: Label
var detail_label: Label
var choices: HFlowContainer
var _selected := ""
var _slot_buttons := {}
var _icon_spacer: ImageTexture


func _tr(ko: String, en: String) -> String:
	return en if english else ko


func _ready() -> void:
	theme = Chronicle.theme(18, true)
	add_theme_stylebox_override(&"panel", Chronicle.wood())
	_icon_spacer = ImageTexture.create_from_image(Image.create_empty(29, 29, false, Image.FORMAT_RGBA8))

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override(&"separation", 14)
	add_child(outer)

	var title := Label.new()
	title.text = _tr("전투 장착", "Combat loadout")
	title.add_theme_font_override(&"font", Chronicle.Serif)
	title.add_theme_font_size_override(&"font_size", 30)
	title.add_theme_color_override(&"font_color", Chronicle.GOLD)
	outer.add_child(title)

	var content := HBoxContainer.new()
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override(&"separation", 14)
	outer.add_child(content)

	var left := _column(content, 1.2)
	var right := _column(content, 1.0)
	_heading(left, _tr("무기와 평타 태그", "Weapon and basic attack tags"))
	weapon_slots = _slot_row(left)
	_heading(left, _tr("기술 카드와 태그", "Skill cards and tags"))
	cards = VBoxContainer.new()
	cards.add_theme_constant_override(&"separation", 7)
	left.add_child(cards)
	var description := left.get_parent().get_parent() as VBoxContainer
	description.add_child(Chronicle.divider(true))
	selected_label = _label(description)
	selected_label.add_theme_font_size_override(&"font_size", 20)
	detail_label = _label(description)
	detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_label.max_lines_visible = 3

	_heading(right, _tr("아티팩트", "Artifacts"))
	artifact_slots = _slot_row(right)
	_heading(right, _tr("아티팩트 부여 태그", "Tags granted by artifacts"))
	granted_labels = VBoxContainer.new()
	right.add_child(granted_labels)
	_heading(right, _tr("미리보기", "Preview"))
	preview_label = _label(right)
	preview_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rejection_label = _label(right)
	rejection_label.add_theme_color_override(&"font_color", Color("#793921"))
	rejection_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	choices = _slot_row(right)


# The caller owns the build and feedback. This view only describes the slot that was pressed.
func display(data: Dictionary) -> void:
	for container in [weapon_slots, cards, artifact_slots, granted_labels]:
		_clear(container)
	_slot_buttons.clear()
	_slot(weapon_slots, data.weapon.name, "weapon", 0)
	for index in data.weapon.tags.size():
		_slot(weapon_slots, data.weapon.tags[index], "basic_tag", index)
	for card_index in data.cards.size():
		var card: Dictionary = data.cards[card_index]
		var row := _slot_row(cards)
		_slot(row, card.get("name", card), "card", card_index)
		for tag_index in card.tags.size():
			_slot(row, card.tags[tag_index], "card_tag_%d" % card_index, tag_index)
	for index in data.artifacts.size():
		_slot(artifact_slots, data.artifacts[index], "artifact", index)
	for tag: Variant in data.granted_tags:
		var label := _label(granted_labels)
		label.text = "+ " + tag
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	set_feedback(data.preview, data.rejection)


func set_feedback(preview: String, rejection: String) -> void:
	preview_label.text = preview
	rejection_label.text = rejection
	rejection_label.visible = not rejection.is_empty()


func describe(title: String, detail: String) -> void:
	selected_label.text = title
	detail_label.text = detail
	detail_label.tooltip_text = detail


func select_slot(group: String, index: int) -> void:
	_selected = "%s:%d" % [group, index]
	for key: String in _slot_buttons:
		_slot_buttons[key].set_pressed_no_signal(key == _selected)


func show_choices(rows: Array) -> void:
	_clear(choices)
	for row: Dictionary in rows:
		var button := _button(row, Vector2(132, 46))
		button.name = row.key
		if row.get("primary", false):
			Chronicle.primary_action(button, true)
		button.disabled = row.get("disabled", false)
		button.pressed.connect(row.action)
		choices.add_child(button)


func _column(parent: HBoxContainer, ratio: float) -> VBoxContainer:
	var paper := PanelContainer.new()
	paper.add_theme_stylebox_override(&"panel", Chronicle.paper())
	paper.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	paper.size_flags_stretch_ratio = ratio
	parent.add_child(paper)

	var shell := VBoxContainer.new()
	paper.add_child(shell)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	Chronicle.style_scroll(scroll, true)
	shell.add_child(scroll)

	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override(&"separation", 9)
	scroll.add_child(column)
	return column


func _heading(parent: Control, text: String) -> void:
	var label := _label(parent)
	label.text = text
	label.add_theme_font_override(&"font", Chronicle.Serif)
	label.add_theme_font_size_override(&"font_size", 22)
	parent.add_child(Chronicle.divider(true))


func _label(parent: Control) -> Label:
	var label := Label.new()
	label.add_theme_color_override(&"font_color", Chronicle.INK)
	parent.add_child(label)
	return label


func _slot_row(parent: Control) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.add_theme_constant_override(&"h_separation", 8)
	row.add_theme_constant_override(&"v_separation", 6)
	parent.add_child(row)
	return row


func _slot(parent: Control, data: Variant, group: String, index: int) -> void:
	var row: Dictionary = data if data is Dictionary else {"text": data}
	var button := _button(row, Vector2(94 if group == "artifact" else 110, 48))
	var key := "%s:%d" % [group, index]
	button.name = group + "_%d" % index
	_slot_buttons[key] = button
	button.toggle_mode = true
	button.set_pressed_no_signal(key == _selected)
	button.pressed.connect(func(): slot_selected.emit(group, index))
	parent.add_child(button)


func _button(row: Dictionary, minimum: Vector2) -> Button:
	var button := Button.new()
	button.text = row.text
	button.tooltip_text = row.text
	button.custom_minimum_size = minimum
	var text_width := Chronicle.Sans.get_string_size(row.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
	var icon_width := 34 if not row.get("icon", "").is_empty() else 0
	button.custom_minimum_size.x = maxf(minimum.x, text_width + icon_width + 22)
	button.clip_text = true
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if row.get("empty", false):
		var empty := StyleBoxFlat.new()
		empty.bg_color = Color("#58442b14")
		empty.border_color = Color("#71563865")
		empty.set_border_width_all(1)
		empty.set_corner_radius_all(4)
		empty.set_content_margin_all(6.0)
		button.add_theme_stylebox_override(&"normal", empty)
		button.add_theme_color_override(&"font_color", EMPTY_INK)
	if not row.get("icon", "").is_empty():
		var icon := Icon.new()
		if icon.bind(row.icon, row.get("rank", 1) - 1):
			button.icon = _icon_spacer
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			icon.mouse_filter = MOUSE_FILTER_IGNORE
			button.add_child(icon)
			icon.set_anchors_and_offsets_preset(PRESET_CENTER_LEFT)
			icon.offset_left = 4
			icon.offset_right = 33
			icon.offset_top = -14.5
			icon.offset_bottom = 14.5
		else:
			icon.free()
	return button


func _clear(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()

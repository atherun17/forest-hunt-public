extends Control

signal campaign_picked(slot: int, profile: RefCounted, resume_saved: bool)

const Slots := preload("res://save_slots.gd")
const Checkpoint := preload("res://expedition_checkpoint.gd")
const DayClock := preload("res://day_clock.gd")
const Audio := preload("res://act_audio.gd")
const Background := preload("res://assets/title/title_bg.png")
const Logo := preload("res://assets/title/logo_ko_en_stack.png")
const Chronicle := preload("res://ui/chronicle_skin.gd")

enum Page { HOME, NEW_GAME, CONTINUE, SETTINGS, CREDITS }

var slots := Slots.new()
var audio := Audio.new()
var page := Page.HOME
var page_root: Control
var content: VBoxContainer
var notice: Label
var chosen_name: LineEdit
var previous_button := &"NewGame"


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	theme = Chronicle.theme()
	_backdrop()
	add_child(audio)
	_show_home()


func _unhandled_input(event: InputEvent) -> void:
	if page != Page.HOME and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_show_home(previous_button)


func _backdrop() -> void:
	var background := TextureRect.new()
	background.texture = Background
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	background.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(background)
	background.set_anchors_and_offsets_preset(PRESET_FULL_RECT)

	var gradient := Gradient.new()
	gradient.colors = PackedColorArray([Color("#101e22ed"), Color("#101e2200")])
	gradient.add_point(0.31, Color("#101e22da"))
	gradient.add_point(0.68, Color("#101e2222"))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill_to = Vector2.RIGHT
	var shade := TextureRect.new()
	shade.texture = texture
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(shade)
	shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)


func _open(which: Page, top: float) -> void:
	page = which
	if is_instance_valid(page_root):
		remove_child(page_root)
		page_root.queue_free()
	content = VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	page_root = content
	if which != Page.HOME:
		var frame := PanelContainer.new()
		frame.add_theme_stylebox_override("panel", Chronicle.paper())
		frame.add_child(content)
		page_root = frame
	add_child(page_root)
	page_root.anchor_left = 0.095
	page_root.anchor_right = 0.095
	page_root.anchor_top = 0.5
	page_root.anchor_bottom = 0.5
	page_root.offset_right = 360
	page_root.offset_top = top
	page_root.offset_bottom = top


func _show_home(focus_name: StringName = &"NewGame") -> void:
	_open(Page.HOME, -257)
	var logo := TextureRect.new()
	logo.texture = Logo
	logo.custom_minimum_size.y = 190
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.mouse_filter = MOUSE_FILTER_IGNORE
	content.add_child(logo)
	content.add_child(Chronicle.divider())
	var start := _button("NewGame", "새로 하기", _show_slots.bind(false))
	Chronicle.primary_action(start)
	var resume := _button("Continue", "이어 하기", _show_slots.bind(true))
	var saved := false
	for slot in range(1, Slots.COUNT + 1):
		if slots.read(slot).state == Slots.State.SAVED:
			saved = true
			break
	resume.disabled = not saved
	_button("Settings", "설정", _show_settings)
	_button("Credits", "만든 사람", _show_credits)
	var focused := content.get_node_or_null(NodePath(focus_name)) as Button
	if focused == null or focused.disabled:
		focused = start
	focused.grab_focus()


func _show_slots(resuming: bool) -> void:
	_open(Page.CONTINUE if resuming else Page.NEW_GAME, -181)
	previous_button = &"Continue" if resuming else &"NewGame"
	_heading("이어 하기" if resuming else "새로 하기")
	if not resuming:
		_label("이름", 19, Chronicle.INK)
		chosen_name = LineEdit.new()
		Chronicle.style_input(chosen_name)
		chosen_name.name = "PlayerName"
		chosen_name.text = "예준"
		chosen_name.select_all_on_focus = true
		chosen_name.max_length = 12
		chosen_name.accessibility_name = "이름"
		chosen_name.custom_minimum_size.y = 44
		content.add_child(chosen_name)
	var first: Button
	for slot in range(1, Slots.COUNT + 1):
		var record := slots.read(slot)
		var pick := _button("Slot%d" % slot, "저장 칸 %d · %s" % [slot, _slot_summary(record)],
			_pick_slot.bind(slot, resuming))
		pick.disabled = record.state != (Slots.State.SAVED if resuming else Slots.State.EMPTY)
		if not pick.disabled and first == null:
			first = pick
	if first == null:
		_label("빈 저장 칸이 없습니다." if not resuming else "이을 저장이 없습니다.", 16, Chronicle.FADED_INK)
	var back := _back()
	notice = _label("", 16, Chronicle.INK)
	notice.hide()
	(first if first != null else back).grab_focus()


func _slot_summary(record: Dictionary) -> String:
	match record.state:
		Slots.State.EMPTY:
			return "비어 있음"
		Slots.State.UNREADABLE:
			return "저장 읽기 실패"
	var profile: Slots.Profile = record.profile
	if profile.data.get("prologue_complete", true) != true:
		return "프롤로그"
	var checkpoint := Checkpoint.available(profile)
	if not checkpoint.is_empty():
		return "브렌트 %d일째" % DayClock.day(checkpoint.game.elapsed)
	return "브렌트"


func _pick_slot(slot: int, resuming: bool) -> void:
	var profile: Slots.Profile
	if resuming:
		profile = slots.read(slot).get("profile")
	else:
		profile = slots.start_new(slot, chosen_name.text)
	if profile == null:
		notice.text = "저장 칸을 열 수 없습니다. 다시 선택해 주세요."
		notice.show()
		return
	page_root.hide()
	campaign_picked.emit(slot, profile, resuming)


func _show_settings() -> void:
	_open(Page.SETTINGS, -169)
	previous_button = &"Settings"
	_heading("설정")
	var first := _volume("음악", &"music")
	_volume("효과음", &"sfx")
	_back()
	first.grab_focus()


func _volume(caption: String, channel: StringName) -> HSlider:
	var label := _label(caption, 19, Chronicle.INK)
	var slider := HSlider.new()
	slider.name = "MusicVolume" if channel == &"music" else "EffectsVolume"
	slider.accessibility_name = label.text
	slider.custom_minimum_size.y = 32
	slider.max_value = 1.0
	slider.step = 0.01
	slider.value = audio.get_volume(channel)
	slider.value_changed.connect(func(value: float): audio.set_volume(channel, value))
	content.add_child(slider)
	return slider


func _show_credits() -> void:
	_open(Page.CREDITS, -218)
	previous_button = &"Credits"
	_heading("만든 사람")
	_credit("게임 제작 · 타이틀 그림 · 로고", "유성력 412년 제작팀")
	_credit("로고 글꼴 · 본명조 Bold", "Source Han Serif K Bold")
	_credit("메뉴 원형 · Free Fantasy Game GUI", "pzUH")
	content.add_child(Chronicle.divider(true))
	_label("라이선스", 17, Chronicle.INK)
	_label("SIL Open Font License 1.1 · 2.003R\nCopyright 2017–2022 Adobe\nReserved Font Name “Source”\nFree Fantasy Game GUI · CC0 1.0", 15, Chronicle.FADED_INK)
	_back().grab_focus()


func _credit(role: String, credit_name: String) -> void:
	var entry := VBoxContainer.new()
	entry.add_theme_constant_override("separation", 1)
	entry.add_child(_make_label(role, 16, Chronicle.FADED_INK))
	entry.add_child(_make_label(credit_name, 21, Chronicle.INK))
	content.add_child(entry)


func _heading(caption: String) -> void:
	var plaque := PanelContainer.new()
	plaque.add_theme_stylebox_override("panel", Chronicle.heading())
	var heading := _make_label(caption, 30, Chronicle.CREAM)
	heading.add_theme_font_override("font", Chronicle.Serif)
	plaque.add_child(heading)
	content.add_child(plaque)


func _label(caption: String, font_size: int, color: Color) -> Label:
	var label := _make_label(caption, font_size, color)
	content.add_child(label)
	return label


func _make_label(caption: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = caption
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", font_size)
	return label


func _button(id: String, caption: String, action: Callable) -> Button:
	var button := Button.new()
	button.name = id
	button.text = caption
	button.custom_minimum_size.y = 54
	button.pressed.connect(action)
	content.add_child(button)
	return button


func _back() -> Button:
	return _button("Back", "뒤로", _show_home.bind(previous_button))

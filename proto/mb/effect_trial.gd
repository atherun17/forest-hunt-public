extends Control

signal exit_requested

const Arena := preload("res://mb/test_arena_adapter.gd")
const Fixture := preload("res://mb/test_arena_fixture.gd")
const Stage := preload("res://mb/test_arena_stage.gd")
const CombatTouch := preload("res://combat_touch.gd")
const LoadoutPanel := preload("res://mb/loadout_panel.gd")
const Slice := preload("res://mb/mb_c17_loadout.gd")
const SKILL_SLOTS := ["0", "1", "2", "3"]
const TOUCH_SCALE := 0.65
const WORLD_RIGHT := Vector2(18, -12)
const WORLD_DOWN := Vector2(12, 18)
const SANS := preload("res://art/sans.ttf")
const SERIF := preload("res://art/serif.ttf")
const INK := Color("#e7ecd9")
const MUTED := Color("#a2bab1")
const GOLD := Color("#f3ce8b")
const MINT := Color("#a6e2bc")
const BACK := Color("#131f22")
const PANEL := Color("#1d3031")
const EDGE := Color("#3b5651")

var language := ""
var arena := Arena.new()
var stage := Stage.new()
var touch := CombatTouch.new()
var zoom: Button
var action_row: HBoxContainer
var field_help: Label
var encounter: OptionButton
var level: SpinBox
var actions := {}
var apply: Button
var exit: Button
var dps_value: Label
var amount_value: Label
var time_value: Label
var summary: Label
var health: ProgressBar
var mana: ProgressBar
var resources: Label
var log: VBoxContainer
var _dirty := false
var loadout_panel: Control
var arena_frame: MarginContainer
var equipped_summary: Label


func _ready() -> void:
	if language.is_empty():
		language = TranslationServer.get_locale().get_slice("_", 0)
	process_mode = PROCESS_MODE_ALWAYS
	theme = _theme()
	_build()
	stage.bind(arena)
	arena.recorded.connect(_render_log.unbind(1))
	_reset()


func _tr(ko: String, en: String) -> String:
	return en if language == "en" else ko


func _name(id: String) -> String:
	match id:
		"basic": return _tr("평타", "Basic attack")
		"creep": return _tr("크립 반격", "Creep attack")
	return Slice.label(id, language == "en")


func _build() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = BACK
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(PRESET_FULL_RECT)

	arena_frame = MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		arena_frame.add_theme_constant_override("margin_" + side, 20)
	add_child(arena_frame)
	arena_frame.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var screen := _column(arena_frame, 13)
	var top := _row(screen, 12)
	var title := _label(top, _tr("전투 시험장", "Combat arena"), 33, INK)
	title.add_theme_font_override("font", SERIF)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	var equip := _button(top, _tr("전투 장착", "Combat loadout"), _open_loadout, Vector2(120, 44))
	equip.name = "ArenaLoadout"
	exit = _button(top, _tr("나가기", "Exit"), _exit, Vector2(102, 38))

	var body := _row(screen, 14)
	body.size_flags_vertical = SIZE_EXPAND_FILL
	_build_conditions(_panel(body, 228))
	var field := _column(body, 8)
	field.size_flags_horizontal = SIZE_EXPAND_FILL
	_build_field(field)
	_build_metrics(_panel(body, 278))


func _build_conditions(column: VBoxContainer) -> void:
	_label(column, _tr("장착 중", "Gear equipped"), 19, GOLD)
	equipped_summary = _label(column, "", 16, INK)
	equipped_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_separator(column)
	_label(column, _tr("시험 조건", "Trial settings"), 23, GOLD)
	var row := _row(column, 8)
	var label := _label(row, _tr("레벨", "Level"), 15, MUTED)
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	level = SpinBox.new()
	level.custom_minimum_size = Vector2(115, 32)
	level.min_value = 1
	level.max_value = Fixture.MAX_LEVEL
	level.value = Fixture.DEFAULT_LEVEL
	level.rounded = true
	row.add_child(level)
	level.value_changed.connect(_mark_dirty.unbind(1))
	level.get_line_edit().text_changed.connect(_mark_dirty.unbind(1))

	_separator(column)
	_label(column, _tr("대상", "Targets"), 15, MUTED)
	encounter = _options(column, [_tr("허수아비", "Training dummy"), _tr("크립 무리 · 3마리", "Creep pack · 3 targets")])
	encounter.item_selected.connect(_mark_dirty.unbind(1))

	var space := Control.new()
	space.size_flags_vertical = SIZE_EXPAND_FILL
	column.add_child(space)
	apply = _button(column, "", _reset, Vector2(0, 45))
	apply.add_theme_stylebox_override("normal", _box(Color("#324e40"), Color("#6e997a")))
	apply.add_theme_stylebox_override("hover", _box(Color("#3d614e"), MINT))


func _build_field(column: VBoxContainer) -> void:
	var row := _row(column, 8)
	summary = _label(row, "", 19, INK)
	summary.size_flags_horizontal = SIZE_EXPAND_FILL
	zoom = _button(row, _tr("넓게 보기", "Wide view"), Callable(), Vector2(105, 36))
	zoom.toggle_mode = true
	zoom.toggled.connect(_set_wide)
	field_help = _label(column, "", 14, MUTED)
	var border := PanelContainer.new()
	border.add_theme_stylebox_override("panel", _box(EDGE, EDGE, 2))
	border.size_flags_vertical = SIZE_EXPAND_FILL
	column.add_child(border)
	border.add_child(stage)
	stage.custom_minimum_size = Vector2(230, 245)
	touch.arena = self
	stage.add_child(touch)
	touch.scale = Vector2.ONE * TOUCH_SCALE
	stage.resized.connect(_fit_touch)
	_fit_touch()

	resources = _label(column, "", 15, INK)
	var bars := _row(column, 6)
	health = _bar(bars, Color("#9bc692"))
	mana = _bar(bars, Color("#72bdcf"))
	action_row = _row(column, 8)
	for entry in [["basic", "J"], ["0", "Q"], ["1", "E"], ["2", "R"], ["3", "F"]]:
		var id: String = entry[0]
		var action := _button(action_row, "", _attack.bind(id), Vector2(0, 46))
		action.size_flags_horizontal = SIZE_EXPAND_FILL
		action.set_meta("key", entry[1])
		actions[id] = action
	set_touch_mode(touch.live)


func _set_wide(wide: bool) -> void:
	stage.set_wide(wide)
	zoom.text = _tr("기본 배율", "Default view") if wide else _tr("넓게 보기", "Wide view")


func _fit_touch() -> void:
	touch.size = stage.size / TOUCH_SCALE


func set_touch_mode(enabled: bool) -> void:
	touch.set_arena_touch(enabled)
	action_row.visible = not enabled
	field_help.text = _tr("적을 탭해 조준", "Tap an enemy to aim") if enabled else _tr(
		"WASD 이동  ·  적 클릭으로 조준", "WASD move  ·  Click a target to aim")


func _build_metrics(column: VBoxContainer) -> void:
	_label(column, _tr("측정", "Metrics"), 23, GOLD)
	_label(column, _tr("초당 피해", "Damage per second"), 15, MUTED)
	dps_value = _label(column, "", 40, MINT)
	amount_value = _label(column, "", 16, INK)
	time_value = _label(column, "", 15, MUTED)
	_separator(column)
	_label(column, _tr("피해 · 발동 기록", "Damage and procs"), 19, GOLD)
	log = _column(column, 5)


func _reset() -> void:
	if arena.battle != null:
		level.apply()
	touch._reset()
	arena.reset(roundi(level.value), Fixture.SCENARIOS.keys()[encounter.selected])
	stage.reset()
	_refresh_equipped()
	_dirty = false
	apply.text = _tr("전투 초기화", "Reset fight")
	_render_log()
	_refresh()


func _mark_dirty() -> void:
	if arena.battle == null:
		return
	_dirty = true
	apply.text = _tr("조건 적용", "Apply settings")
	_refresh()


func _physics_process(_delta: float) -> void:
	if _dirty or is_instance_valid(loadout_panel):
		stage.moving = false
		return
	var input := (Input.get_vector("west", "east", "north", "south") + touch.axis).limit_length()
	var direction := WORLD_RIGHT.normalized() * input.x + WORLD_DOWN.normalized() * input.y
	var held := touch.sword_finger >= 0 or Input.is_action_pressed("attack")
	var before: Vector2 = arena.battle.actors[Arena.HERO].position
	arena.advance(direction, held)
	stage.moving = before != arena.battle.actors[Arena.HERO].position
	if stage.moving:
		stage.facing = direction
	stage.step_motion()
	_refresh()


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	var action := ""
	match event.physical_keycode:
		KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			if is_instance_valid(loadout_panel):
				_close_loadout()
			else:
				_exit()
			return
		KEY_J: action = "basic"
		KEY_Q: action = "0"
		KEY_E: action = "1"
		KEY_R: action = "2"
		KEY_F: action = "3"
		_: return
	if not action.is_empty():
		_attack(action)
	get_viewport().set_input_as_handled()


func _attack(id: String) -> void:
	if not _dirty and not is_instance_valid(loadout_panel):
		arena.attack(id)


func touch_skills() -> Array:
	return SKILL_SLOTS


func skill_enabled(id: String) -> bool:
	return not _dirty and arena.battle.actions.has_spec(Arena.HERO, id)


func skill_caption(id: String) -> String:
	if id == "basic":
		return _name(id)
	var spec := arena.battle.actions.spec(Arena.HERO, id)
	if spec.is_empty():
		return _tr("빈 칸", "Empty")
	var item: String = spec.card if spec.evolution.is_empty() else spec.evolution
	return Slice.label(item, language == "en")


func skill_cooldown(id: String) -> float:
	return float(arena.battle.actions.spec(Arena.HERO, id).get("cooldown", 1.0))


func _open_loadout() -> void:
	if is_instance_valid(loadout_panel):
		return
	touch._reset()
	touch.hide()
	arena_frame.hide()
	var panel := LoadoutPanel.new()
	panel.name = "TrialLoadoutPanel"
	panel.host = arena
	panel.english = language == "en"
	panel.show_progression = false
	panel.dismissed.connect(_close_loadout)
	loadout_panel = panel
	add_child(panel)


func _close_loadout() -> void:
	loadout_panel.hide()
	loadout_panel.queue_free()
	loadout_panel = null
	arena_frame.show()
	touch.visible = touch.live
	stage.equip_weapon()
	_refresh_equipped()
	_refresh()


func _exit() -> void:
	if exit_requested.has_connections():
		exit_requested.emit()
	else:
		get_tree().change_scene_to_file("res://main.tscn")


func _refresh() -> void:
	var player: Dictionary = arena.battle.actors[Arena.HERO]
	health.value = 100 * player.hp / player.stats.max_hp
	mana.value = 100 * player.mana / player.stats.max_mana
	resources.text = _tr("체력 %d/%d    마나 %d/%d", "HP %d/%d    Mana %d/%d") % [
		ceili(player.hp), player.stats.max_hp, floori(player.mana), player.stats.max_mana]
	if _dirty:
		summary.text = _tr("시험 조건 적용 대기", "Trial settings pending")
	elif player.hp <= 0:
		summary.text = _tr("쓰러짐", "Defeated")
	elif arena.target_id == 0:
		summary.text = _tr("무리 격파", "Pack defeated")
	else:
		summary.text = _tr("허수아비", "Training dummy") if arena.scenario == "dummy" else _tr("크립 무리", "Creep pack")
	dps_value.text = "%.1f" % arena.dps()
	amount_value.text = _tr("총 피해 %.1f  ·  적중 %d회", "Damage %.1f  ·  %d hits") % [arena.total_damage, arena.hit_count]
	time_value.text = _tr("%.2f초  ·  아티팩트 %d회", "%.2fs  ·  %d artifact procs") % [arena.elapsed(), arena.proc_count]
	for id: String in actions:
		var button: Button = actions[id]
		var enabled: bool = id == "basic" or skill_enabled(id)
		var rest := arena.ready_in(id)
		button.disabled = _dirty or not enabled or arena.end_tick >= 0 or rest > 0
		var caption := "%s  ·  %s" % [button.get_meta("key"), skill_caption(id)]
		if enabled and rest > 0:
			caption += "  %.1f" % rest
		button.text = caption


func _refresh_equipped() -> void:
	var build := arena.runner.actions.checkpoint(Arena.HERO)
	var equipped := PackedStringArray([_name(build.weapon)])
	for id: String in SKILL_SLOTS:
		if arena.runner.actions.has_spec(Arena.HERO, id):
			equipped.append(skill_caption(id))
	var caption_text := "\n".join(equipped)
	if equipped_summary.text != caption_text:
		equipped_summary.text = caption_text


func _render_log() -> void:
	for line in log.get_children():
		log.remove_child(line)
		line.queue_free()
	if arena.history.is_empty():
		_label(log, _tr("아직 기록이 없습니다.", "No combat events yet."), 15, MUTED)
		return
	for event: Dictionary in arena.history:
		var elapsed: float = float(event.tick - arena.first_tick) / Arena.HZ
		var who := _tr("대상 %d", "Target %d") % (event.target - 1)
		if event.target == Arena.HERO:
			who = _tr("예준", "Yejun")
		var result := _tr("발동", "Proc")
		var ink := GOLD if Slice.DATA.data.artifacts.has(event.id) else MINT
		if event.kind == "damage":
			result = "%.1f" % event.amount
			ink = INK if event.source == Arena.HERO else Color("#f0a98c")
		var row := _row(log, 6)
		_label(row, "%05.2f" % elapsed, 13, MUTED)
		var description := _label(row, "%s · %s" % [_name(event.id), who], 14, ink)
		description.size_flags_horizontal = SIZE_EXPAND_FILL
		_label(row, result, 14, ink)


func _theme() -> Theme:
	var skin := Theme.new()
	skin.default_font = SANS
	skin.default_font_size = 16
	for type in ["Button", "OptionButton"]:
		skin.set_stylebox("normal", type, _box(Color("#253c3c"), EDGE, 1, 8))
		skin.set_stylebox("hover", type, _box(Color("#33534a"), MINT, 1, 8))
		skin.set_stylebox("pressed", type, _box(Color("#314c43"), MINT, 1, 8))
		skin.set_stylebox("disabled", type, _box(BACK, EDGE, 1, 8))
		skin.set_stylebox("focus", type, _box(Color.TRANSPARENT, GOLD, 2, 8))
		skin.set_color("font_color", type, INK)
		skin.set_color("font_disabled_color", type, MUTED)
	skin.set_stylebox("panel", "PopupMenu", _box(PANEL, EDGE, 1, 10))
	skin.set_stylebox("hover", "PopupMenu", _box(Color("#33534a"), MINT, 1, 8))
	skin.set_color("font_color", "PopupMenu", INK)
	return skin


static func _box(fill: Color, edge: Color, line := 1, padding := 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(line)
	style.set_corner_radius_all(7)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, padding if padding > 0 else line)
	return style


func _panel(parent: Control, width: int) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = width
	panel.add_theme_stylebox_override("panel", _box(PANEL, EDGE, 1, 13))
	parent.add_child(panel)
	return _column(panel, 7)


func _label(parent: Control, caption: String, pixels: int, ink: Color) -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", ink)
	parent.add_child(label)
	return label


func _column(parent: Control, gap: int) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", gap)
	parent.add_child(column)
	return column


func _row(parent: Control, gap: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", gap)
	parent.add_child(row)
	return row


func _button(parent: Control, caption: String, handler: Callable, minimum: Vector2) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = minimum
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	if handler.is_valid():
		button.pressed.connect(handler)
	parent.add_child(button)
	return button


func _options(parent: Control, captions: Array[String]) -> OptionButton:
	var options := OptionButton.new()
	for caption: String in captions:
		options.add_item(caption)
	parent.add_child(options)
	return options


func _bar(parent: Control, ink: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size.y = 7
	bar.size_flags_horizontal = SIZE_EXPAND_FILL
	bar.add_theme_stylebox_override("background", _box(Color("#24393a"), EDGE))
	bar.add_theme_stylebox_override("fill", _box(ink, ink))
	parent.add_child(bar)
	return bar


func _separator(parent: Control) -> void:
	var line := ColorRect.new()
	line.custom_minimum_size.y = 1
	line.color = EDGE
	line.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(line)

extends Control

const LoadoutPanel := preload("res://mb/loadout_panel.gd")
const Chronicle := preload("res://ui/chronicle_skin.gd")
const Slice := preload("res://mb/mb_c17_loadout.gd")
const TitleBuild := preload("res://title_build.gd")
const ActionRuntime := preload("res://mb/action_runtime.gd")
const CrosscutAim := preload("res://art/combat_library/crosscut_aim.gdshader")
const DRAG := 40.0
const FULL_DRAG := 120.0
const KEYS := [KEY_Q, KEY_E, KEY_R, KEY_F]
const FONT := preload("res://art/sans.ttf")
const PANEL := Color("#152c34ee")
const TEAL := Color("#86ded1")
const WHITE := Color("#f1e4ce")
const GOLD := Color("#ffd27a")
const SLOT_RADIUS := 31.0
const TOUCH_SLOT_RADIUS := 44.0
const READY_GLINT_MS := 320
const SKILL_OFFSETS := [Vector2(-141, -127), Vector2(-70, -136), Vector2(5, -129), Vector2(52, -72)]

var game
var chooser: Control
var loadout_button: Button
var loadout_panel: Control
var loadout_view: Control
var loadout_touch := -1
var press_slot := -1
var press_id := -2
var feedback_slot := -1
var press_until := 0
var press_from := Vector2.ZERO
var press_at := Vector2.ZERO
var dragged := false
var crosscut_aim: MeshInstance3D
var _cooling_card: Array[String] = ["", "", "", ""]
var _ready_glint_until: Array[int] = [0, 0, 0, 0]


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	loadout_button = Button.new()
	loadout_button.text = _localized("장착", "Loadout")
	loadout_button.name = "CombatLoadout"
	loadout_button.theme = Chronicle.theme(17, true)
	loadout_button.custom_minimum_size = Vector2(110, 42)
	Chronicle.primary_action(loadout_button, true)
	loadout_button.hide()
	loadout_button.pressed.connect(_open_loadout)
	add_child(loadout_button)


func _localized(ko: String, en: String) -> String:
	return en if game.words.locale == "en" else ko


func _open_loadout() -> void:
	if not _active() or is_instance_valid(loadout_panel):
		return
	get_tree().paused = true
	loadout_touch = -1
	game.touch_controls._reset()
	press_slot = -1
	feedback_slot = -1
	var panel := LoadoutPanel.new()
	panel.host = game.form_controls
	panel.english = game.words.locale == "en"
	panel.trial_items = TitleBuild.combat_arena_enabled()
	panel.dismissed.connect(_close_loadout)
	loadout_panel = panel
	add_child(panel)
	loadout_view = panel.loadout_view


func _close_loadout() -> void:
	if is_instance_valid(loadout_panel):
		loadout_panel.hide()
		loadout_panel.queue_free()
		loadout_panel = null
		if game.mode == game.Mode.PLAYING:
			game.block_combat_input(0.5)
			get_tree().paused = false


func _slice_name(id: String) -> String:
	match id:
		"wave":
			return _localized("검기", "Wave")
		"pierce":
			return _localized("관통", "Pierce")
		"multihit":
			return _localized("다단", "Multi-hit")
		"cone":
			return _localized("원뿔", "Cone")
		"ring":
			return _localized("고리", "Ring")
		"orbit":
			return _localized("궤도", "Orbit")
	return Slice.label(id, game.words.locale == "en")


func choose_weapon() -> void:
	if is_instance_valid(chooser):
		chooser.queue_free()
	var shade := ColorRect.new()
	shade.color = Color("#0d1a20cc")
	chooser = shade
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	shade.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	var chooser_theme := Theme.new()
	chooser_theme.default_font = FONT
	panel.theme = chooser_theme
	panel.custom_minimum_size = Vector2(370.0, 0.0)
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL
	style.border_color = Color("#ad8956")
	style.set_border_width_all(1)
	style.set_corner_radius_all(12)
	style.set_content_margin_all(24.0)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	var title := Label.new()
	title.text = _localized("시작 무기", "Starting weapon")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	box.add_child(title)
	for key: String in ["sword", "staff"]:
		var pick := Button.new()
		pick.name = "StartWeapon_" + key
		pick.text = _slice_name(key)
		pick.custom_minimum_size.y = 46
		box.add_child(pick)
		pick.pressed.connect(_pick_weapon.bind(key))
		if key == "sword":
			pick.grab_focus()
	if TitleBuild.combat_arena_enabled():
		var trial := Button.new()
		trial.name = "OpenTestArena"
		trial.text = game.hud.screens.test_arena_title()
		trial.custom_minimum_size.y = 46
		box.add_child(trial)
		trial.pressed.connect(game.hud.screens.open_test_arena.bind(chooser))


func _pick_weapon(key: String) -> void:
	if not is_instance_valid(chooser):
		return
	chooser.queue_free()
	chooser = null
	game._start_run({}, key)


func _active() -> bool:
	return game.mode == game.Mode.PLAYING and not get_tree().paused and not game.hero_downed() \
		and game.form_controls.runner != null


func _attack_center() -> Vector2:
	var touch: Control = game.touch_controls
	return _local(touch.get_global_transform_with_canvas() * touch._sword())


func _slots() -> Array[Vector2]:
	var result: Array[Vector2] = []
	if _floating_layout():
		for i in 4:
			result.append(_from_touch(game.touch_controls.skill_center(i)))
		return result
	var sword := _attack_center()
	for offset: Vector2 in SKILL_OFFSETS:
		result.append(sword + offset)
	return result


func _floating_layout() -> bool:
	return game.touch_controls.floating_layout()


func _from_touch(pos: Vector2) -> Vector2:
	return _local(game.touch_controls.get_global_transform_with_canvas() * pos)


func _auto_rect() -> Rect2:
	if _floating_layout():
		var rect: Rect2 = game.touch_controls.auto_spend_rect()
		return Rect2(_from_touch(rect.position), rect.size)
	return Rect2(_attack_center() + Vector2(-74, -221), Vector2(146, 28))


func show_auto_spend() -> bool:
	return OS.is_debug_build() and not game.hud.touch_live()


func meter_rect() -> Rect2:
	const METER_SIZE := Vector2(188, 35)
	if game.hud.touch_live():
		var skill: Vector2 = _from_touch(game.touch_controls.skill_center(1))
		return Rect2(skill - Vector2(METER_SIZE.x + 56, 104), METER_SIZE)
	return Rect2(_auto_rect().position - Vector2(METER_SIZE.x + 10, 3), METER_SIZE)


func _loadout_position() -> Vector2:
	if game.hud.touch_live():
		var skill: Vector2 = _from_touch(game.touch_controls.skill_center(1))
		return skill - Vector2(loadout_button.size.x + 50, 62)
	return _auto_rect().position + Vector2(32, -46)


func hud_plates() -> Array[Rect2]:
	var plates: Array[Rect2] = []
	if _active():
		plates.append(meter_rect())
		if show_auto_spend():
			plates.append(_auto_rect())
		if loadout_button.visible:
			plates.append(loadout_button.get_rect())
	return plates


func combat_readout_rect() -> Rect2:
	if not _active():
		return Rect2()
	return meter_rect().merge(_auto_rect()) if show_auto_spend() else meter_rect()


func _process(_delta: float) -> void:
	if crosscut_aim != null:
		crosscut_aim.hide()
	if is_instance_valid(loadout_panel) and game.mode == game.Mode.PLAYING:
		loadout_button.hide()
		queue_redraw()
		return
	if not _active():
		loadout_button.hide()
		loadout_touch = -1
		_close_loadout()
		press_slot = -1
		feedback_slot = -1
		_cooling_card.fill("")
		_ready_glint_until.fill(0)
		queue_redraw()
		return
	loadout_button.visible = game.form_controls.has_compiled_basic()
	loadout_button.text = _localized("보상 고르기", "Rewards") if game.form_controls.offer_kind == "camp" else _localized("장착", "Loadout")
	loadout_button.position = _loadout_position()
	_step_cooldown_display()
	if press_slot >= 0:
		_update_crosscut_aim()
	queue_redraw()


func _step_cooldown_display() -> void:
	var host = game.form_controls
	var actions = host.runner.actions
	var now := Time.get_ticks_msec()
	for index in KEYS.size():
		var slot := str(index)
		var ticks: int = actions.cooldown_ticks(host.HERO, slot)
		if ticks > 0:
			_cooling_card[index] = actions.spec(host.HERO, slot).card
			_ready_glint_until[index] = 0
		elif not _cooling_card[index].is_empty():
			if actions.spec(host.HERO, slot).get("card", "") != _cooling_card[index]:
				_cooling_card[index] = ""
				_ready_glint_until[index] = 0
			elif _ready_glint_until[index] == 0:
				_ready_glint_until[index] = now + READY_GLINT_MS
			elif now >= _ready_glint_until[index]:
				_cooling_card[index] = ""
				_ready_glint_until[index] = 0


func _input(event: InputEvent) -> void:
	if is_instance_valid(loadout_panel):
		if event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel"):
			_close_loadout()
			get_viewport().set_input_as_handled()
		return
	if not _active():
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode in KEYS:
		game.form_controls.cast(KEYS.find(event.keycode))
		get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch:
		var at := _local(event.position)
		if _handle_loadout_touch(event, at):
			get_viewport().set_input_as_handled()
		elif event.canceled:
			if press_id == event.index:
				press_slot = -1
				feedback_slot = -1
		else:
			_pointer(event.index, at, event.pressed)
	elif event is InputEventScreenDrag:
		if event.index == loadout_touch:
			get_viewport().set_input_as_handled()
		else:
			_motion(event.index, _local(event.position))
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		if not event.pressed or not loadout_button.visible or not loadout_button.get_rect().has_point(_local(event.position)):
			_pointer(-1, _local(event.position), event.pressed)
	elif event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION:
		_motion(-1, _local(event.position))


func _handle_loadout_touch(event: InputEventScreenTouch, at: Vector2) -> bool:
	var over_button := loadout_button.visible and loadout_button.get_rect().has_point(at)
	if event.pressed:
		if over_button and loadout_touch < 0:
			loadout_touch = event.index
		return over_button
	if event.index != loadout_touch:
		return false
	loadout_touch = -1
	if not event.canceled and over_button:
		_open_loadout()
	return true


func _local(viewport_position: Vector2) -> Vector2:
	return get_global_transform_with_canvas().affine_inverse() * viewport_position


func _pointer(id: int, pos: Vector2, down: bool) -> void:
	if not down:
		if press_slot < 0 or id != press_id:
			return
		_motion(id, pos)
		game.form_controls.cast(press_slot, _aim() if dragged else {})
		press_slot = -1
		get_viewport().set_input_as_handled()
		return
	if press_slot >= 0:
		return
	if show_auto_spend() and _auto_rect().has_point(pos):
		game.form_controls.set_auto_spend(not game.form_controls.auto_spend)
		get_viewport().set_input_as_handled()
		return
	var layout := _slots()
	var winner := ""
	if _floating_layout():
		var viewport_point := get_global_transform_with_canvas() * pos
		var touch_point: Vector2 = game.touch_controls.get_global_transform_with_canvas().affine_inverse() * viewport_point
		winner = game.touch_controls.hit_circle_at(touch_point)
	for i in layout.size():
		var center := layout[i]
		var hits_slot := winner == "skill_%d" % i if _floating_layout() else center.distance_to(pos) <= SLOT_RADIUS
		if hits_slot:
			press_slot = i
			press_id = id
			feedback_slot = i
			press_until = Time.get_ticks_msec() + Chronicle.BUTTON_PRESS_MS
			press_from = pos
			press_at = pos
			dragged = false
		else:
			continue
		get_viewport().set_input_as_handled()
		return


func _motion(id: int, pos: Vector2) -> void:
	if press_slot >= 0 and id == press_id:
		press_at = pos
		dragged = dragged or press_from.distance_to(pos) >= DRAG
		get_viewport().set_input_as_handled()


func _aim() -> Dictionary:
	var camera: Camera3D = game.camera
	var hero: Vector3 = game.hero.position
	var origin := camera.unproject_position(hero)
	var projection := Plane(Vector3.UP, hero.y)
	var canvas := get_global_transform_with_canvas()
	var drag := press_at - press_from
	var pos := origin + canvas.basis_xform(drag)
	var hit: Variant = projection.intersects_ray(camera.project_ray_origin(pos), camera.project_ray_normal(pos))
	if not hit is Vector3:
		return {}
	var direction := Vector2(hit.x - hero.x, hit.z - hero.z).normalized()
	var reach: float = game.form_controls.reach(press_slot)
	var distance := reach * minf(drag.length() / FULL_DRAG, 1.0)
	return {"point": Vector2(hero.x, hero.z) + direction * distance, "direction": direction}


func _ground_ring(center: Vector2, radius: float, tint: Color, width: float, fill: float = 0.0) -> void:
	if radius <= 0.0:
		return
	var points := PackedVector2Array()
	var camera: Camera3D = game.camera
	for i in 64:
		var edge := center + Vector2.from_angle(TAU * float(i) / 64.0) * radius
		points.append(_local(camera.unproject_position(Vector3(edge.x, game.hero.position.y, edge.y))))
	if fill > 0.0:
		draw_colored_polygon(points, Color(tint, tint.a * fill))
	points.append(points[0])
	draw_polyline(points, Color(PANEL, tint.a), width + 2.0, true)
	draw_polyline(points, tint, width, true)


func _update_crosscut_aim() -> void:
	var host = game.form_controls
	var spec: Dictionary = host.runner.actions.spec(host.HERO, str(press_slot))
	if spec.get("card") != "crosscut" or host.runner.actions.cooldown_ticks(host.HERO, str(press_slot)) > 0:
		return
	var contact: Dictionary = spec.deliveries[0]
	var direction: Vector2 = _aim().get("direction", Vector2.ZERO) if dragged else host.cast_direction()
	if direction.is_zero_approx():
		direction = Vector2(sin(game.heading), cos(game.heading))
	if crosscut_aim == null:
		crosscut_aim = MeshInstance3D.new()
		crosscut_aim.name = "CrosscutAim"
		crosscut_aim.mesh = PlaneMesh.new()
		crosscut_aim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var paint := ShaderMaterial.new()
		paint.shader = CrosscutAim
		# Cover ground shadows while the depth test still masks the paint behind bodies.
		paint.render_priority = 1
		crosscut_aim.material_override = paint
		add_child(crosscut_aim)
	var reach := float(contact.get("select_range", contact.get("range", contact.radius)))
	crosscut_aim.global_position = game.hero.global_position + Vector3.UP * 0.04
	crosscut_aim.rotation.y = atan2(direction.x, direction.y)
	crosscut_aim.scale = Vector3(reach, 1.0, reach)
	crosscut_aim.material_override.set_shader_parameter("half_angle", deg_to_rad(float(contact.angle) * 0.5))
	crosscut_aim.show()


func _label(font: Font, label: String, rect: Rect2, tint: Color, font_size: int = 14) -> void:
	draw_string(font, rect.position + Vector2(0, font_size + 3), label, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, font_size, tint)


func _draw() -> void:
	if not is_node_ready() or game == null or not _active():
		return
	var host = game.form_controls
	var layout := _slots()
	var meter := meter_rect()
	var badge := Rect2(meter.position, Vector2(50, meter.size.y))
	meter.position.x += 54
	meter.size.x -= 54
	draw_style_box(Chronicle.hud_plate(), meter)
	draw_style_box(Chronicle.hud_plate(host.progression.points > 0), badge)
	_label(FONT, str(host.progression.points), Rect2(badge.position + Vector2(14, 4), Vector2(31, 23)), GOLD, 18)
	var pip := badge.position + Vector2(13, 17)
	draw_colored_polygon(PackedVector2Array([pip + Vector2.UP * 5, pip + Vector2.RIGHT * 4,
		pip + Vector2.DOWN * 5, pip + Vector2.LEFT * 4]), GOLD)
	var mana := float(host.runner.actors[host.HERO].mana)
	var ratio := clampf(mana / float(host.MAX_MANA), 0, 1)
	var bar := Rect2(meter.position + Vector2(12, 23), Vector2(meter.size.x - 24, 6))
	draw_rect(bar, Color("#1d1814"))
	if ratio > 0.0:
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), Color("#6fb9de"))
		draw_line(bar.position, bar.position + Vector2(bar.size.x * ratio, 0), Color("#b5def0"), 1.0)
	_label(FONT, _localized("마나", "Mana"), Rect2(meter.position + Vector2(12, 0), Vector2(38, 21)), WHITE, 13)
	_label(FONT, "%d / %d" % [int(mana), int(host.MAX_MANA)], Rect2(meter.position + Vector2(48, 0),
		Vector2(meter.size.x - 57, 21)), Color("#cceaf6"), 13)
	if show_auto_spend():
		var auto_rect := _auto_rect()
		draw_style_box(Chronicle.hud_plate(host.auto_spend), auto_rect)
		_label(FONT, (_localized("자동 찍기 켬", "Auto spend ON") if host.auto_spend else _localized("자동 찍기 끔", "Auto spend OFF")), auto_rect, WHITE, 13)
	for i in layout.size():
		_draw_slot(i, layout[i])
	if press_slot >= 0 and host.runner.actions.has_spec(host.HERO, str(press_slot)) \
			and host.runner.actions.spec(host.HERO, str(press_slot)).card != "crosscut":
		var hero: Vector3 = game.hero.position
		var aim: Dictionary = _aim() if dragged else host.tap_aim(press_slot)
		_ground_ring(Vector2(hero.x, hero.z), host.reach(press_slot), Color(WHITE, 0.76), 2.0)
		if aim.has("point"):
			_ground_ring(aim.point, host.effect_radius(press_slot), TEAL, 3.0, 0.13)


func _draw_slot(index: int, center: Vector2) -> void:
	var host = game.form_controls
	var compiled: Dictionary = host.runner.actions.spec(host.HERO, str(index))
	var radius := TOUCH_SLOT_RADIUS if _floating_layout() else SLOT_RADIUS
	var now := Time.get_ticks_msec()
	var recent_press := feedback_slot == index and now < press_until
	var pressed := not compiled.is_empty() and (press_slot == index or recent_press)
	var ticks: int = host.runner.actions.cooldown_ticks(host.HERO, str(index))
	var duration := ceili(float(compiled.get("cooldown", 0.0)) * ActionRuntime.HZ)
	var cooldown := clampf(float(ticks) / maxi(1, duration), 0.0, 1.0)
	var glint := clampf(float(_ready_glint_until[index] - now) / READY_GLINT_MS, 0.0, 1.0)
	Chronicle.round_button(self, center, radius, pressed, compiled.is_empty(), 1.0, cooldown, glint)
	if compiled.is_empty():
		return
	var name := _slice_name(compiled.card)
	if not compiled.get("evolution", "").is_empty() and Slice.DATA.data.evolutions.has(compiled.evolution):
		name = _slice_name(compiled.evolution)
	var font_size := 13 if FONT.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x <= 56.0 else 10
	var content_scale := Chronicle.PRESSED_SCALE if pressed else 1.0
	draw_set_transform(center, 0.0, Vector2.ONE * content_scale)
	_label(FONT, name, Rect2(-31, -18, 62, 20), Color("#dac8ae") if ticks > 0 else WHITE, font_size)
	_label(FONT, _skill_caption(index, ticks), Rect2(-31, -1, 62, 19), Chronicle.GOLD, 14)
	draw_set_transform(Vector2.ZERO)


func skill_caption(index: int) -> String:
	var host = game.form_controls
	if not host.runner.actions.has_spec(host.HERO, str(index)):
		return ""
	return _skill_caption(index, host.runner.actions.cooldown_ticks(host.HERO, str(index)))


func _skill_caption(index: int, ticks: int) -> String:
	if ticks > 0:
		return str(ceili(float(ticks) / ActionRuntime.HZ))
	return "" if game.hud.touch_live() else OS.get_keycode_string(KEYS[index])

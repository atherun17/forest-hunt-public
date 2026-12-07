extends Control

const Chronicle := preload("res://ui/chronicle_skin.gd")

signal choice_picked(index: int)
signal checkpoint_picked
signal new_expedition_picked
signal retry_requested
signal grant_requested
signal reroll_requested
signal speed_requested
signal artifacts_requested

const Slice := preload("res://mb/mb_c17_loadout.gd")
const LoadoutPanel := preload("res://mb/loadout_panel.gd")
const LedgerIcon := preload("res://art/combat_library/ledger_icon.gd")
const SANS := preload("res://art/sans.ttf")
const SERIF := preload("res://art/serif.ttf")
const FieldMap := preload("res://field_map.gd")
const Enemies := preload("res://enemies.gd")
const Regions := preload("res://story_regions.gd")
const REGION_RISKS := ["", "1–3", "4", "5"]
const REGION_ENTRY_SEC := 2.6
const OPENING_GOAL_FULL_SEC := 2.8
const OPENING_GOAL_SETTLE_SEC := 0.24
const SafeArea := preload("res://safe_area.gd")
const PINE := Color("#203b38f7")
const DEEP := Color("#203a35")
const CREAM := Color("#fff4d8")
const GOLD := Color("#efc576")
const SAGE := Color("#bfcec0")
const PAPER := Color("#f2ead4")
const TEXT := Color("#263c35")
const TEXT_LIGHT := Color("#4c6152")
const ORDINARY_BAR_CAP := 40
const ORDINARY_BAR_SECONDS := 2.0
const ORDINARY_BAR_SIZE := Vector2(34, 6)
const ORDINARY_BAR_STRIDE := 12 # Eight 2D transform floats and four color floats.
const ENCOUNTER_BOTTOM := 164.0
const HudEdge := preload("res://hud_edge.gd")
const WorldLabels := preload("res://world_labels.gd")
const BossSigns := preload("res://art/encounter_signs.gd")

const PALETTES := {
	"slash": ["#42587b", "#afd5e4", "#fbf6d6"],
	"dagger": ["#4b4867", "#d7addd", "#fff0cd"],
	"orb": ["#275d58", "#91d5b2", "#fff0bc"],
	"whetstone": ["#74523b", "#e5ad75", "#fff1c1"],
	"feather": ["#426654", "#b7d69c", "#fff1c2"],
	"stride": ["#435b79", "#a7ccde", "#fdf1c5"],
	"magnet": ["#6f4851", "#eba59b", "#ffedbd"],
	"recover": ["#466c52", "#a6d6a3", "#f7f0c0"],
	"pulse": ["#4f547a", "#bfbce7", "#fff0c5"],
	"ward": ["#5b6145", "#c2d09c", "#fff0c5"]
}

enum ViewMode { FIELD, CARDS, RESULT, PAUSE, START }

var screens := preload("res://hud_modal.gd").new()
var camp_hud := preload("res://camp_hud.gd").new()
var wave_hud := preload("res://wave_hud.gd").new()
var minimap := preload("res://minimap.gd").new()
var input_after_msec := 0
var focus_pause_ready := false

var panel := ViewMode.FIELD
var clock_seconds := 0
var rage_progress := 0.0
var rage_active := false
var health := 100
var health_limit := 100
var experience := 0
var experience_limit := 10
var rank := 1
var kill_count := 0
var choices: Array = []
var focused := 0
var pressed := -1
var locked := false
var last_activation := -1000
var cleared := false
var time_survived := 0
var stage_name := ""
var hunt_target := "borg"
var region_id := -1
var region_entry_until := 0.0
var encounter: Dictionary = {}
var borg_intro_active := false
var borg_title_alpha := 0.0
var _borg_title_plate: StyleBoxTexture
var materials: Array = []
var words := preload("res://village_text.gd").new()
var gold_earned := 0
var save_failed := false
var reroll_text := "":
	set(value):
		reroll_text = value
		screens.refresh_reroll()
var reroll_enabled := false
var run_time := 0.0
var opening_goal := ""
var opening_goal_emphasis_left := 0.0
var overtime := false
var loot_text := ""
var loot_part := ""
var loot_is_hunt := false
var hunt_loot_side := 0
var slice_artifact_icons: Dictionary = {}
var loot_until := 0.0
var toast_text := ""
var toast_until := 0.0
var clock_label := ""	# wave HUD text from waves.gd; empty keeps the run clock
var _ordinary_hits: Dictionary[int, float] = {}
var _expired_hits: Array[int] = []
var _ordinary_bars := MultiMesh.new()
var _ordinary_bar_buffer := PackedFloat32Array()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 1 # Place world labels after the field and its indicators move.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screens.hud = self
	add_child(screens)
	add_child(camp_hud)
	add_child(wave_hud)
	add_child(minimap)
	_init_ordinary_bars()
	focus_pause_ready = true
	SafeArea.follow(self, fit_safe_area)


# Field HUD and touch buttons stay clear of a notch; modal shades still cover the whole screen.
func fit_safe_area(pads := Vector4(-1, -1, -1, -1)) -> void:
	if pads.x < 0.0:
		pads = SafeArea.insets_for(self)
	SafeArea.apply_to(self, pads)
	screens.offset_left = -pads.x
	screens.offset_top = -pads.y
	screens.offset_right = pads.z
	screens.offset_bottom = pads.w
	queue_redraw()


func update_run(remaining: float, hp: float, max_hp: float, xp: int, needed: int, level: int, kills: int) -> void:
	var seconds := ceili(maxf(0.0, remaining))
	var current_hp := ceili(maxf(0.0, hp))
	var maximum_hp := maxi(1, ceili(max_hp))
	if seconds == clock_seconds and current_hp == health and maximum_hp == health_limit and xp == experience and needed == experience_limit and level == rank and kills == kill_count:
		return
	clock_seconds = seconds
	health = current_hp
	health_limit = maximum_hp
	experience = xp
	experience_limit = maxi(1, needed)
	rank = level
	kill_count = kills
	queue_redraw()


func update_rage(progress: float, active: bool) -> void:
	if progress != rage_progress or active != rage_active:
		rage_progress = progress
		rage_active = active
		queue_redraw()


func show_checkpoint(elapsed: float, save_failed := false) -> void:
	panel = ViewMode.START
	locked = false
	screens.checkpoint_dialog(elapsed, save_failed)
	mouse_filter = Control.MOUSE_FILTER_STOP
	queue_redraw()


func close_start(guard_input := true) -> void:
	panel = ViewMode.FIELD
	locked = false
	screens.hide()
	if guard_input:
		_block_combat_input()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	queue_redraw()


func show_opening_goal(text: String) -> void:
	opening_goal = text
	opening_goal_emphasis_left = 0.0 if text.is_empty() else OPENING_GOAL_FULL_SEC + OPENING_GOAL_SETTLE_SEC


func reset_run() -> void:
	show_opening_goal("")
	_ordinary_hits.clear()
	borg_intro_active = false
	borg_title_alpha = 0.0
	_ordinary_bars.visible_instance_count = 0
	region_id = -1
	region_entry_until = 0.0
	toast_until = 0.0
	loot_until = 0.0
	toast_text = ""
	loot_text = ""
	loot_part = ""
	loot_is_hunt = false
	hunt_loot_side = 0
	choices.clear()
	materials.clear()
	gold_earned = 0
	save_failed = false
	cleared = false
	time_survived = 0
	last_activation = -1000


func show_choices(options: Array, level: int) -> void:
	choices = options.duplicate()
	rank = level
	focused = 0
	pressed = -1
	locked = false
	panel = ViewMode.CARDS
	input_after_msec = Time.get_ticks_msec() + 180
	screens.cards()
	mouse_filter = Control.MOUSE_FILTER_STOP
	queue_redraw()


func close_choices() -> void:
	panel = ViewMode.FIELD
	pressed = -1
	choices.clear()
	screens.hide()
	_block_combat_input()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	queue_redraw()


func show_result(survived: bool, elapsed: float, kills: int, loot: Array) -> void:
	materials = loot
	panel = ViewMode.RESULT
	focused = 0
	cleared = survived
	time_survived = floori(maxf(0.0, elapsed))
	kill_count = kills
	pressed = -1
	locked = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	reopen_result()

func reopen_result() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	panel = ViewMode.RESULT
	locked = false
	input_after_msec = Time.get_ticks_msec() + 800
	screens.result()
	queue_redraw()


func game() -> Node:
	return get_parent().get_parent() if get_parent() != null else null


func touch_live() -> bool:
	var arena := game()
	if arena != null and arena.get("touch_controls") != null and arena.touch_controls.live:
		return true
	return DisplayServer.is_touchscreen_available() or OS.has_feature("mobile")


func _block_combat_input() -> void:
	var arena := game()
	if arena and arena.has_method("block_combat_input"):
		arena.block_combat_input(0.5)


func pause_game() -> void:
	if panel != ViewMode.FIELD or not is_visible_in_tree() or get_tree().paused:
		return
	panel = ViewMode.PAUSE
	get_tree().paused = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	screens.pause_menu()
	queue_redraw()


func resume_game() -> void:
	if panel != ViewMode.PAUSE:
		return
	_block_combat_input()
	panel = ViewMode.FIELD
	screens.hide()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	get_tree().paused = false
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and focus_pause_ready:
		pause_game()


func _activate(index: int) -> void:
	if locked or Time.get_ticks_msec() < input_after_msec or index < 0 or Time.get_ticks_msec() - last_activation < 180:
		return
	if panel == ViewMode.CARDS and index == 3:
		if reroll_enabled:
			last_activation = Time.get_ticks_msec()
			reroll_requested.emit()
		return
	if panel == ViewMode.CARDS and index >= choices.size():
		return
	locked = true
	last_activation = Time.get_ticks_msec()
	if panel == ViewMode.RESULT:
		retry_requested.emit()
	elif panel == ViewMode.CARDS:
		choice_picked.emit(index)


func _input(event: InputEvent) -> void:
	if screens.mode == "test_arena":
		return
	if event is InputEventJoypadButton or event is InputEventJoypadMotion and absf(event.axis_value) > 0.35:
		if not screens.pad:
			screens.set_device(true)
	elif event is InputEventKey or event is InputEventMouseButton:
		if screens.pad:
			screens.set_device(false)
	if OS.is_debug_build() and event.is_action_pressed("debug_grant"):
		grant_requested.emit()
		get_viewport().set_input_as_handled()
		return
	if not is_visible_in_tree():
		return
	var arena = game()
	if OS.is_debug_build() and not touch_live() and panel == ViewMode.FIELD and event.is_action_pressed("debug_speed"):
		speed_requested.emit()
		get_viewport().set_input_as_handled()
		return
	if panel == ViewMode.FIELD and is_instance_valid(arena) and arena.get("form_ui") != null:
		var shortcut: bool = event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_I
		var pointer: bool = (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT) or event is InputEventScreenTouch
		if shortcut or (pointer and event.pressed and artifacts_rect().has_point(get_global_transform_with_canvas().affine_inverse() * event.position)):
			get_viewport().set_input_as_handled()
			artifacts_requested.emit()
			return
	if panel == ViewMode.RESULT and (event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel")):
		get_viewport().set_input_as_handled()
		_activate(0)
		return
	if event.is_action_pressed("pause") or panel == ViewMode.PAUSE and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if panel == ViewMode.FIELD:
			pause_game()
		elif panel == ViewMode.PAUSE:
			if screens.mode == "pause":
				resume_game()
			else:
				screens.pause_menu()
		return
	if panel != ViewMode.CARDS and panel != ViewMode.RESULT:
		return
	if Time.get_ticks_msec() < input_after_msec:
		if event is InputEventMouseButton or event.is_pressed():
			get_viewport().set_input_as_handled()
		return
	if panel == ViewMode.CARDS:
		for i in 3:
			if event.is_action_pressed("card_%d" % (i+1)):
				get_viewport().set_input_as_handled()
				_activate(i)
				return
		if event.is_action_pressed("reroll"):
			get_viewport().set_input_as_handled()
			_activate(3)


func _clock(seconds: int) -> String:
	return "%02d:%02d" % [floori(seconds / 60.0), seconds % 60]


func _shape(origin: Vector2, coordinates: PackedFloat32Array, color: Color, factor := 1.0) -> void:
	var points := PackedVector2Array()
	for i in range(0, coordinates.size(), 2):
		points.append(origin + Vector2(coordinates[i], coordinates[i + 1]) * factor)
	draw_colored_polygon(points, color)


func _line(origin: Vector2, ax: float, ay: float, bx: float, by: float, color: Color, width := 1.0) -> void:
	draw_line(origin + Vector2(ax, ay), origin + Vector2(bx, by), color, width, true)


func _diamond(origin: Vector2, radius: float, color: Color) -> void:
	_shape(origin, [0,-1, 0.68,0, 0,1, -0.68,0], color, radius)


func _plate(rect: Rect2, fill: Color, border: Color, cut := 7.0, edge := 1.0) -> void:
	var p := rect.position
	var w := rect.size.x
	var h := rect.size.y
	var points := PackedVector2Array([p + Vector2(cut,0), p + Vector2(w-cut,0), p + Vector2(w,cut),
		p + Vector2(w,h-cut), p + Vector2(w-cut,h), p + Vector2(cut,h), p + Vector2(0,h-cut), p + Vector2(0,cut)])
	draw_colored_polygon(points, fill)
	if border.a > 0:
		points.append(points[0])
		draw_polyline(points, border, edge, true)


func _word(font: Font, pos: Vector2, value: String, pixels: int, color: Color, width := -1.0, alignment := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(font, pos, value, alignment, width, pixels, color)


func _center(font: Font, x: float, baseline: float, width: float, value: String, pixels: int, color: Color) -> void:
	_word(font, Vector2(x, baseline), value, pixels, color, width, HORIZONTAL_ALIGNMENT_CENTER)


func _process(delta: float) -> void:
	if is_visible_in_tree() and panel == ViewMode.FIELD and not get_tree().paused:
		opening_goal_emphasis_left = maxf(0.0, opening_goal_emphasis_left - delta)
		var arena := game()
		if arena != null and arena.get("camp") != null and is_instance_valid(arena.get("hero")):
			update_region(FieldMap.local(arena.hero.position))
		queue_redraw()
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		WorldLabels.place(self, camera, field_plates())


func _init_ordinary_bars() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	_ordinary_bars.mesh = quad
	_ordinary_bars.use_colors = true
	_ordinary_bars.instance_count = ORDINARY_BAR_CAP * 2
	_ordinary_bars.visible_instance_count = 0
	_ordinary_bar_buffer.resize(_ordinary_bars.instance_count * ORDINARY_BAR_STRIDE)
	for i in _ordinary_bars.instance_count:
		var color := Color("#251b20") if i % 2 == 0 else Color("#f27d66")
		var at := i * ORDINARY_BAR_STRIDE + 8
		_ordinary_bar_buffer[at] = color.r
		_ordinary_bar_buffer[at + 1] = color.g
		_ordinary_bar_buffer[at + 2] = color.b
		_ordinary_bar_buffer[at + 3] = color.a


func note_ordinary_hit(foe: Enemies.Foe, now: float) -> void:
	if foe.is_common():
		_ordinary_hits[foe.get_instance_id()] = now + ORDINARY_BAR_SECONDS


func _update_ordinary_bars(camera: Camera3D, now: float) -> int:
	var shown := 0
	var viewport := get_viewport_rect()
	var to_local := get_global_transform_with_canvas().affine_inverse()
	_expired_hits.clear()
	for id in _ordinary_hits:
		var foe := instance_from_id(id) as Enemies.Foe
		if now >= _ordinary_hits[id] or foe == null or foe.is_queued_for_deletion() \
				or not foe.is_common() or foe.hp <= 0.0 or foe.hp >= foe.max_hp:
			_expired_hits.append(id)
			continue
		if shown == ORDINARY_BAR_CAP or not foe.is_visible_in_tree():
			continue
		var anchor := foe.global_position + Vector3.UP * foe.health_bar_height
		if camera.is_position_behind(anchor):
			continue
		var pixel := camera.unproject_position(anchor)
		if not viewport.has_point(pixel):
			continue
		var center := to_local * pixel
		var fill_width := (ORDINARY_BAR_SIZE.x - 2.0) * foe.hp / foe.max_hp
		var fill_center := center + Vector2((fill_width - ORDINARY_BAR_SIZE.x) * 0.5 + 1.0, 0.0)
		_place_ordinary_quad(shown * 2, center, ORDINARY_BAR_SIZE)
		_place_ordinary_quad(shown * 2 + 1, fill_center, Vector2(fill_width, ORDINARY_BAR_SIZE.y - 2.0))
		shown += 1
	for id in _expired_hits:
		_ordinary_hits.erase(id)
	_ordinary_bars.visible_instance_count = shown * 2
	if shown > 0:
		_ordinary_bars.buffer = _ordinary_bar_buffer
	return shown


func _place_ordinary_quad(index: int, center: Vector2, extent: Vector2) -> void:
	var at := index * ORDINARY_BAR_STRIDE
	_ordinary_bar_buffer[at] = extent.x
	_ordinary_bar_buffer[at + 3] = center.x
	_ordinary_bar_buffer[at + 5] = extent.y
	_ordinary_bar_buffer[at + 7] = center.y


func update_region(hero_uv: Vector2) -> void:
	var current := 0 if hero_uv.length() < float(Regions.rows[0].inner) else Regions.index_at(hero_uv) + 1
	if current == region_id:
		return
	region_entry_until = run_time + REGION_ENTRY_SEC if region_id >= 0 else 0.0
	region_id = current


func region_label() -> String:
	var arena := game()
	# Keep the trial location visible while fighting or searching. The next-story
	# frontier hint is not the current region and must not alternate during a trial.
	if arena != null and arena.get("companion_events") != null and arena.companion_events.phase == "trial":
		return words.get_text(Regions.name_at(arena.companion_events.site))
	if arena != null and arena.get("regions") != null and arena.get("hero") != null \
			and arena.regions.near_story_frontier(FieldMap.local(arena.hero.position), 9.0):
		return words.get_text("ui.regions.locked_direction", {
			"name": words.get_text(arena.regions.next_story_name_key),
			"status": words.get_text(Regions.NEXT_STORY_KEY)})
	if region_id < 0:
		return stage_name
	var title := words.get_text("ui.camp.sanctuary" if region_id == 0 else Regions.rows[region_id - 1].name_key)
	if region_id > 0 and run_time < region_entry_until:
		return words.get_text("ui.regions.entry", {"name": title, "risk": REGION_RISKS[region_id]})
	return title


# Field HUD rects (local UI units). Shared by _draw and tests; the right edge keeps the
# round pause button (touch r23 at size.x-44,44) free, the bottom corners keep the touch circles free.
const BRASS := Color("#b8955a")
const BRASS_DIM := Color("#7d6840")
const HUD_CREAM := Color("#f3e7c9")
const TEAL := Color("#63c2b0")
const HP_RED := Color("#d9534a")

func hp_rect() -> Rect2:
	return Rect2(16,14,300,56)


func clock_rect() -> Rect2:
	var width := 128.0 if clock_label.is_empty() else 340.0
	return Rect2((size.x - width) * 0.5, 14, width, 44)


func prep_goal_caption() -> String:
	var arena := game()
	var stage = arena.get("waves") if arena != null else null
	return opening_goal if stage != null and stage.wave == 0 and not clock_label.is_empty() else ""


func _opening_goal_emphasis() -> float:
	return smoothstep(0.0, OPENING_GOAL_SETTLE_SEC, opening_goal_emphasis_left)


func kill_rect() -> Rect2:
	var right := 94 if game() != null and game().touch_controls != null and game().touch_controls.floating_layout() else 75
	return Rect2(size.x - right - 152, 14, 152, 44)


func rage_rect() -> Rect2:
	return Rect2(16,168,210,24)


func slots_rect() -> Rect2:
	return Rect2(size.x*0.5-124,size.y-100,240,56)


func level_rect() -> Rect2:
	return Rect2(size.x*0.5-56,size.y-38,112,24)


func region_rect() -> Rect2:
	if region_id < 0 and (run_time >= 3.4 or not encounter.is_empty()):
		return Rect2()
	if camp_hud.live() and camp_hud.arena().in_sanctuary():
		return Rect2()
	var width := clampf(SERIF.get_string_size(region_label(), HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x + 48, 160, 342)
	var top := 124.0 if camp_hud.live() else hp_rect().end.y + 8.0
	return Rect2(16, top, width, 36)


func field_plates(include_edges := true, include_encounter := true) -> Array[Rect2]:
	var plates: Array[Rect2] = []
	if not is_visible_in_tree() or panel != ViewMode.FIELD or get_tree().paused:
		return plates
	plates.assign([hp_rect(), clock_rect(), kill_rect(), level_rect(), region_rect(), Rect2(0, size.y - 8, size.x, 8)])
	var arena := game()
	if arena != null and arena.get("blade") != null:
		plates.append(artifacts_rect())
	if arena == null or not arena.get("form_progression"):
		plates.append(slots_rect())
		if arena != null and arena.get("awaken") != null and not touch_live():
			plates.append(rage_rect())
	if camp_hud.live():
		plates.append(camp_hud.bar_rect())
		if camp_hud.arena().in_sanctuary():
			plates.append(camp_hud.sanctuary_rect())
	if minimap.live():
		plates.append(minimap.map_rect())
	if include_encounter and not encounter.is_empty() and not borg_intro_active:
		plates.append(encounter_rect())
		for i in encounter.get("parts", []).size():
			plates.append(encounter_part_rect(i))
	if borg_title_alpha > 0.0:
		plates.append(borg_title_rect())
	if run_time < loot_until:
		plates.append(loot_rect())
	if run_time < toast_until and not toast_text.is_empty():
		plates.append(_notice_rect(toast_text, 196.0))
	if arena != null and arena.get("form_ui") != null:
		plates.append_array(arena.form_ui.hud_plates())
	if touch_live() and arena != null and arena.touch_controls.visible and not arena.hero_downed() and not arena.town.near_id().is_empty():
		plates.append(arena.touch_controls._talk_rect())
	plates.append_array(wave_hud.hud_plates())
	if include_edges:
		plates.append(camp_hud.edge_rect())
		plates.append_array(wave_hud.edge_plates)
	return plates.filter(func(rect: Rect2) -> bool: return rect.has_area())


func borg_front_clear(regions: Array[Rect2], margin: float) -> bool:
	var occupied := field_plates(true, false)
	occupied.append(borg_title_rect())
	_add_touch_footprints(occupied, game())
	var screen_to_hud := get_global_transform_with_canvas().affine_inverse()
	for region in regions:
		var bounds := (screen_to_hud * region).grow(margin)
		if not Rect2(Vector2.ZERO, size).encloses(bounds):
			return false
		for plate in occupied:
			if bounds.intersects(plate):
				return false
	return true


func _panel(rect: Rect2, edge := BRASS) -> void:
	draw_style_box(Chronicle.hud_plate(false, edge == BRASS_DIM), rect)
	if edge != BRASS and edge != BRASS_DIM:
		_plate(rect.grow(-4), Color.TRANSPARENT, edge, 4, 1.0)

func _draw() -> void:
	if panel != ViewMode.FIELD:
		return
	if not _ordinary_hits.is_empty():
		var camera := get_viewport().get_camera_3d()
		if camera != null and _update_ordinary_bars(camera, float(game().clock)) > 0:
			# Every background and fill shares one canvas draw command.
			draw_multimesh(_ordinary_bars, null)
	var fraction := float(health) / health_limit
	var danger := fraction <= 0.30
	var wave := 0.5+0.5*sin(Time.get_ticks_msec()*TAU/(600.0 if fraction <= 0.1 else 1200.0))
	if danger:
		for i in 6:
			var inset := Vector2.ONE * (2 + i * 4)
			var edge_alpha := (1.0 - float(i)/6.0) * (0.10+0.19*wave)
			draw_rect(Rect2(inset,size-inset*2),Color(0.94,0.32,0.29,edge_alpha),false,4)
	# top-left: HP
	var hp := hp_rect()
	var hp_color := HP_RED.lightened(0.18*wave) if danger else HP_RED
	_panel(hp,hp_color if danger else BRASS)
	_crest(hp.position+Vector2(27,28))
	_word(SANS,hp.position+Vector2(54,22),words.get_text("ui.hud.hp"),14,Color("#bfcec0"))
	_word(SANS,hp.position+Vector2(100,24),"%d / %d" % [health,health_limit],19,hp_color.lightened(0.3) if danger else HUD_CREAM,190,HORIZONTAL_ALIGNMENT_RIGHT)
	_bar(hp.position+Vector2(54,33),hp.size.x-70,10,fraction,hp_color)
	var stage := region_rect()
	if stage.has_area():
		_panel(stage, GOLD if run_time < region_entry_until else BRASS)
		_word(SERIF,stage.position+Vector2(24,25),region_label(),20,HUD_CREAM,stage.size.x-34)
		_diamond(stage.position+Vector2(12,18),5,TEAL)
	# top-centre: clock; the boss bar hangs under it while an encounter runs
	var clock := clock_rect()
	_panel(clock)
	var arena_node := game()
	var stage_waves = arena_node.get("waves") if arena_node != null else null
	_clock_icon(clock.position+Vector2(22,22))
	var clock_col := GOLD if ((not clock_label and clock_seconds < 60) or (stage_waves != null and stage_waves.preview_active())) else HUD_CREAM
	_center(SANS, clock.position.x + 38, clock.position.y + 29, clock.size.x - 46,
		clock_label if clock_label else ("+" if overtime else "") + _clock(clock_seconds),
		18 if clock_label else 25, clock_col)
	if not encounter.is_empty():
		if not borg_intro_active:
			_draw_encounter()
		_draw_boss_warning_exits(arena_node)
	if run_time < loot_until:
		var loot := loot_rect()
		_panel(loot)
		if loot_is_hunt:
			_center(SANS, loot.position.x, loot.position.y + 24, loot.size.x,
				words.get_text("ui.hud.hunt_loot"), 18, GOLD)
			_center(SANS, loot.position.x, loot.position.y + 45, loot.size.x, loot_text, 15, CREAM)
		elif loot_part.is_empty():
			_center(SANS, loot.position.x, loot.position.y + 27, loot.size.x,
				words.get_text("ui.hud.break_loot", {"loot": loot_text}), 18, GOLD)
		else:
			_center(SANS, loot.position.x, loot.position.y + 24, loot.size.x,
				words.get_text("encounter.part_broken", {"name": loot_part}), 18, GOLD)
			_center(SANS, loot.position.x, loot.position.y + 45, loot.size.x, loot_text, 15, CREAM)
	if arena_node != null and arena_node.hero_downed():
		var countdown := words.get_text("ui.hud.hearth_respawning", {"sec": ceili(arena_node.respawn_time_left())})
		_draw_notice(countdown, 244.0)
	if run_time < toast_until and not toast_text.is_empty():
		_draw_notice(toast_text, 196.0)
	# top-right: kills
	var kills := kill_rect()
	_panel(kills)
	_blade_icon(kills.position+Vector2(22,22))
	_word(SANS,kills.position+Vector2(40,28),words.get_text("ui.hud.kills"),14,Color("#bfcec0"))
	_word(SANS,kills.position+Vector2(70,29),str(kill_count),21,HUD_CREAM,kills.size.x-84,HORIZONTAL_ALIGNMENT_RIGHT)
	if arena_node != null and arena_node.get("blade") != null:
		_draw_artifacts(arena_node.artifact_gold(), arena_node.blade.weapon_id)
	if arena_node != null and arena_node.get("awaken") != null and not arena_node.form_progression and not touch_live():
		_draw_rage()
		_draw_manual_slots(arena_node)
	# bottom: skills, level badge, xp along the edge
	if arena_node == null or not arena_node.form_progression:
		_draw_slots()
	var badge := level_rect()
	_panel(badge)
	_diamond(badge.position+Vector2(17,12),6,TEAL)
	_center(SANS,badge.position.x+22,badge.position.y+17,badge.size.x-28,words.get_text("ui.hud.level",{"lv":rank}),14,HUD_CREAM)
	_draw_experience_trough()
	var hint_text := move_caption()
	if not hint_text.is_empty():
		if touch_live():
			var hint_alpha := clampf(15.0 - run_time, 0.0, 1.0)
			var hint_y := slots_rect().position.y - 14.0
			draw_string_outline(SANS, Vector2(0, hint_y), hint_text, HORIZONTAL_ALIGNMENT_CENTER, size.x, 14, 4, Color(DEEP, 0.9 * hint_alpha))
			_center(SANS, 0, hint_y, size.x, hint_text, 14, Color(CREAM, hint_alpha))
		else:
			_word(SANS,Vector2(size.x-199,size.y-48),hint_text,14,CREAM,175,HORIZONTAL_ALIGNMENT_RIGHT)
	if borg_title_alpha > 0.0:
		var core = arena_node.bosses.borg_body() if arena_node != null else null
		if core != null and borg_front_clear(arena_node.bosses.borg_front_regions(arena_node.camera, core), 4.0):
			_draw_borg_title()


func borg_title_rect() -> Rect2:
	var width := minf(416.0, size.x - 32.0)
	return Rect2((size.x - width) * 0.5, size.y - 122.0, width, 66.0)


func _draw_borg_title() -> void:
	if _borg_title_plate == null:
		_borg_title_plate = Chronicle.hud_plate().duplicate()
	_borg_title_plate.modulate_color = Color(Chronicle.hud_plate().modulate_color, borg_title_alpha)
	var rect := borg_title_rect()
	draw_style_box(_borg_title_plate, rect)
	_center(SERIF, rect.position.x + 18.0, rect.position.y + 46.0, rect.size.x - 36.0,
		words.get_text("boss.borg.name"), 38, Color(CREAM, borg_title_alpha))


func move_caption() -> String:
	if opening_goal_emphasis_left > OPENING_GOAL_SETTLE_SEC and not prep_goal_caption().is_empty():
		return ""
	if touch_live():
		return words.get_text("ui.r4.move_touch") if run_time < 15 else ""
	return words.get_text("ui.r4.move_pad" if screens.pad else "ui.r4.move_keys") if run_time < 30 else ""


func loot_rect() -> Rect2:
	if loot_is_hunt:
		return _hunt_loot_rect(hunt_loot_side)
	if loot_part.is_empty():
		return Rect2(size.x * 0.5 - 210, size.y - 148, 420, 40)
	return Rect2(size.x * 0.5 - 160, size.y - 142, 320, 54)


func _hunt_loot_rect(side: int) -> Rect2:
	var x := size.x * 0.5 - 160.0
	if side != 0:
		x = 22.0 if side < 0 else size.x - 342.0
	return Rect2(x, size.y - 142.0, 320.0, 54.0)


func place_hunt_loot(camera: Camera3D, points: PackedVector3Array) -> void:
	hunt_loot_side = 0
	if points.is_empty():
		return
	var screen_to_hud := get_global_transform_with_canvas().affine_inverse()
	var body := Rect2(screen_to_hud * camera.unproject_position(points[0]), Vector2.ZERO)
	for point in points:
		body = body.expand(screen_to_hud * camera.unproject_position(point))
	body = body.grow(14.0)
	if not _hunt_loot_rect(0).intersects(body):
		return
	var occupied: Array[Rect2] = [body]
	var arena := game()
	occupied.append_array(arena.form_ui.hud_plates())
	_add_touch_footprints(occupied, arena)
	var away := 1 if body.get_center().x < size.x * 0.5 else -1
	for side: int in [away, -away]:
		var candidate := _hunt_loot_rect(side)
		if Rect2(Vector2.ZERO, size).encloses(candidate) and not occupied.any(
				func(plate: Rect2) -> bool: return candidate.intersects(plate)):
			hunt_loot_side = side
			return


func _notice_rect(notice: String, bottom_offset: float) -> Rect2:
	var text_px := 17
	var text_w := SANS.get_string_size(notice, HORIZONTAL_ALIGNMENT_LEFT, -1, text_px).x
	var max_w := maxf(280.0, size.x - 160.0)
	var box_w := clampf(text_w + 36.0, 260.0, max_w)
	var box := Rect2((size.x - box_w) * 0.5, size.y - bottom_offset, box_w, 42)
	var arena := game()
	if arena != null and arena.get("form_ui") != null:
		for plate: Rect2 in arena.form_ui.hud_plates():
			if box.intersects(plate):
				box.position.y = minf(box.position.y, plate.position.y - box.size.y - 6.0)
	return box


func _draw_notice(notice: String, bottom_offset: float) -> void:
	var box := _notice_rect(notice, bottom_offset)
	_panel(box)
	_center(SANS, box.position.x + 12.0, box.position.y + 27, box.size.x - 24.0, notice, 17, GOLD)


func artifacts_rect() -> Rect2:
	var arena := game()
	var has_items := false
	if arena != null and arena.get("form_controls") != null:
		for id: String in arena.form_controls.slice_inventory:
			if Slice.DATA.data.artifacts.has(id):
				has_items = true
				break
	return Rect2(16, 168 if touch_live() else 198, 218, 103 if has_items else 62)


func artifact_wallet_caption(gold: int) -> String:
	return words.get_text("ui.artifacts.wallet_touch" if touch_live() else "ui.artifacts.wallet", {"gold": gold})


func _draw_artifacts(gold: int, weapon: String) -> void:
	var bounds := artifacts_rect()
	var wallet := Rect2(bounds.position, Vector2(bounds.size.x, 31))
	_panel(wallet, BRASS_DIM)
	_diamond(wallet.position + Vector2(16, 15), 7, GOLD)
	var caption := artifact_wallet_caption(gold)
	_word(SANS, wallet.position + Vector2(30, 21), caption, 15, HUD_CREAM)
	var weapon_box := Rect2(bounds.position + Vector2(0, 36), Vector2(bounds.size.x, 26))
	_panel(weapon_box, BRASS)
	var name := Slice.label(weapon, words.locale == "en") if weapon == "staff" else words.get_text("ui.artifacts.weapons." + weapon)
	_word(SANS, weapon_box.position + Vector2(10, 18), words.get_text("ui.artifacts.weapon", {"name": name}), 14, HUD_CREAM)
	if bounds.size.y > 62:
		_draw_slice_artifacts(bounds)


func _draw_slice_artifacts(bounds: Rect2) -> void:
	var host = game().form_controls
	var items: Array[String] = host.equipped_slice_artifacts
	var count := int(Slice.DATA.data.slots.artifacts)
	var width := bounds.size.x / count
	for index in count:
		var slot := Rect2(bounds.position + Vector2(index * width, 68), Vector2(width - 4, 35))
		var id := items[index] if index < items.size() else ""
		_panel(slot, BRASS_DIM if id.is_empty() else BRASS)
		if id.is_empty():
			_diamond(slot.get_center(), 3, BRASS_DIM)
			continue
		if not slice_artifact_icons.has(id):
			var keys: Dictionary = LoadoutPanel.ITEM_ICONS.artifact
			var row: Array = LedgerIcon.INDEX.data.rows[keys.get(id, keys[""])]
			slice_artifact_icons[id] = load("res://art/combat_library/icons/%s.svg" % row[0])
		var center := slot.get_center()
		draw_texture_rect(slice_artifact_icons[id], Rect2(center + Vector2(-12, -16), Vector2(24, 24)), false, HUD_CREAM)
		var rank := clampi(int(host.slice_ranks.get(id, 1)), 1, 5)
		for n in rank:
			draw_circle(center + Vector2((n - (rank - 1) * 0.5) * 6, 12), 1.6, GOLD)


func _draw_rage() -> void:
	var box := rage_rect()
	var ultimate = game().awaken
	if not ultimate.unlocked():
		_panel(box, BRASS_DIM)
		var title := words.get_text("ui.hud.ultimate_locked", {"lv": ultimate.unlock_level()})
		_center(SANS, box.position.x, box.position.y + 17, box.size.x, title, 13, SAGE)
		return
	var filled := rage_progress >= 1.0
	_panel(box, GOLD if filled or rage_active else BRASS)
	_bar(box.position + Vector2(5, 17), box.size.x - 10, 3, rage_progress, GOLD)
	if filled or rage_active:
		var label := words.get_text("ui.hud.awaken") if rage_active else words.get_text("ui.hud.awaken_ready") + (" · Y" if screens.pad else " · F")
		_center(SANS,box.position.x,box.position.y+15,box.size.x,label,13,GOLD)
	else:
		_word(SANS,box.position+Vector2(10,15),words.get_text("ui.hud.awaken") + (" · Y" if screens.pad else " · F"),13,HUD_CREAM)
		_word(SANS,box.position+Vector2(110,15),"%d%%" % floori(rage_progress * 100.0),13,HUD_CREAM,90,HORIZONTAL_ALIGNMENT_RIGHT)


func _crest(c: Vector2) -> void:
	_shape(c,[-10,12,-12,3,-8,-8,0,-14,8,-8,12,3,10,12],Color("#d95637"))
	_shape(c,[-6,-2,0,-8,6,-2,5,7,0,10,-5,7],Color("#ffe9b3"))
	_diamond(c+Vector2(0,10),5,TEAL)


func _clock_icon(c: Vector2) -> void:
	draw_arc(c,9,0,TAU,24,BRASS,1.5,true)
	draw_line(c,c+Vector2(0,-6),HUD_CREAM,1.5,true)
	draw_line(c,c+Vector2(4,2),HUD_CREAM,1.5,true)


func _blade_icon(c: Vector2) -> void:
	draw_line(c+Vector2(-8,8),c+Vector2(8,-8),Color("#dfe9ea"),2.5,true)
	draw_line(c+Vector2(-9,1),c+Vector2(-1,9),BRASS,2.0,true)
	draw_line(c+Vector2(-8,8),c+Vector2(-11,11),BRASS,2.5,true)


func _lock_icon(c: Vector2) -> void:
	draw_arc(c + Vector2(0, -4), 5.0, PI, TAU, 12, SAGE, 1.8, true)
	draw_rect(Rect2(c + Vector2(-6.5, -4), Vector2(13, 10)), Color(SAGE, 0.85))
	draw_circle(c + Vector2(0, 1), 1.6, DEEP)


func _draw_manual_slots(arena) -> void:
	var ring := preload("res://special_ring.gd")
	var keys := ["LB", "RB"] if screens.pad else ["Q", "E"]
	for i in 2:
		var row: Dictionary = arena.specials.slot(i)
		var center := Vector2(size.x - 190 + i * 111, size.y - 124)
		ring.draw(self, center, 26, arena.special_name(row), keys[i],
			float(arena.specials.remaining[i]), float(row.get("cooldown_sec", 1.0)),
			words.get_text("ui.hud.level", {"lv": int(arena.specials.unlock_levels[i])}))
		var utility: Dictionary = arena.utility_display(i)
		var key: String = ["◀", "▶"][i] if screens.pad else str(i + 1)
		ring.caption(self, center + Vector2(0, 65), key + "  " + utility.label, 13, GOLD if utility.ready else SAGE)


func _draw_slots() -> void:
	var arena := game()
	if not arena or not arena.has_method("cooldown_slots"):
		return
	var rows: Array = arena.cooldown_slots()
	var origin := slots_rect().position
	for i in mini(4,rows.size()):
		var row: Dictionary = rows[i]
		var pos := origin+Vector2(i*64,0)
		var id := str(row.id)
		var active := not id.is_empty()
		var remaining := maxf(0,float(row.remaining))
		var ready := active and remaining <= 0.0
		_panel(Rect2(pos,Vector2(56,56)),BRASS if ready else BRASS_DIM)
		var center_pos := pos+Vector2(28,20)
		if active:
			draw_set_transform(center_pos,0,Vector2(0.40,0.40))
			_icon("stride" if id == "dash" else id,Vector2.ZERO,GOLD if ready else SAGE,CREAM,DEEP)
			draw_set_transform(Vector2.ZERO,0,Vector2.ONE)
			var short_key := "ui.hud.slot_names." + id
			var short_name: String = words.get_text(short_key)
			if short_name == short_key:
				short_name = id
			_center(SANS,pos.x,pos.y+51,56,short_name,11,GOLD if ready else HUD_CREAM)
		else:
			_lock_icon(center_pos)
			_center(SANS,pos.x,pos.y+51,56,words.get_text("ui.hud.slot_locked"),11,SAGE)
		if remaining > 0.0 and active:
			var ratio := clampf(remaining/maxf(0.01,float(row.duration)),0,1)
			draw_arc(center_pos,16,-PI*0.5,-PI*0.5+ratio*TAU,24,Color("#e7c76e"),2,true)
			_plate(Rect2(pos+Vector2(8,12),Vector2(40,18)),DEEP,Color.TRANSPARENT,3)
			_center(SANS,pos.x,pos.y+26,56,"%.1f" % remaining,13,CREAM)


func _encounter_width() -> float:
	return minf(510.0, size.x - 2.0 * 389.0) if size.x >= 1100 else maxf(420, size.x - 400)


func _draw_boss_warning_exits(arena: Node) -> void:
	if arena == null or not arena.form_progression:
		return
	var exits: Dictionary = arena.bosses.warning_exits(arena.camera)
	var borg: Vector2 = arena.bosses.offscreen_borg_direction(arena.camera, arena.bosses.borg_body())
	if exits.is_empty() and borg == Vector2.ZERO:
		return
	var occupied := field_plates()
	_add_touch_footprints(occupied, arena)
	if borg != Vector2.ZERO:
		_draw_boss_edge_arrow(borg, borg, Color("#f0cb75"), occupied, true)
	for directions: Array in exits.values():
		var toward: Vector2 = directions[0]
		var pointing: Vector2 = directions[1]
		_draw_boss_edge_arrow(toward, pointing, BossSigns.WARN, occupied)


func _add_touch_footprints(occupied: Array[Rect2], arena: Node) -> void:
	if arena == null or not touch_live():
		return
	for circle: Vector3 in arena.touch_controls.hit_circles().values():
		var radius := Vector2.ONE * circle.z
		occupied.append(Rect2(Vector2(circle.x, circle.y) - radius, radius * 2.0))
	if arena.touch_controls.stick_finger >= 0:
		var radius := Vector2.ONE * float(arena.touch_controls.STICK_TRAVEL)
		occupied.append(Rect2(arena.touch_controls.stick_origin - radius, radius * 2.0))


func _draw_boss_edge_arrow(toward: Vector2, pointing: Vector2, color: Color, occupied: Array[Rect2],
		edge_only := false) -> void:
	var footprint := Vector2(22, 22)
	var at := HudEdge.safe_anchor(size, toward, footprint, footprint, Vector2(3, 3), occupied, edge_only)
	if at == Vector2.INF:
		return
	var points := HudEdge.dart_points(at, pointing, 36.0, 13.0)
	draw_colored_polygon(points, color)
	points.append(points[0])
	draw_polyline(points, Color("#472b28"), 3.0, true)
	occupied.append(Rect2(at - footprint, footprint * 2.0))


func encounter_rect() -> Rect2:
	var width := _encounter_width()
	return Rect2((size.x - width) * 0.5, 74, width, 56)


func encounter_part_rect(index: int) -> Rect2:
	var count: int = encounter.get("parts", []).size()
	var chip_w := 150.0 if size.x >= 1100 else 120.0
	return Rect2((size.x - (count * (chip_w + 8) - 8)) * 0.5 + index * (chip_w + 8), 136, chip_w, 28)


func _draw_encounter() -> void:
	var box := encounter_rect()
	var width := box.size.x
	var p := box.position
	_panel(box)
	var parts: Array = encounter.get("parts",[])
	var prefix: String = words.get_text("ui.hud.miniboss") + "  " if parts.is_empty() and encounter.get("id") != "raid_commander" else ""
	var retreating: bool = encounter.get("retreating", false)
	var badge_width := 250.0 if retreating else 125.0
	var badge_at := p + Vector2(width - badge_width - 17.0, 24)
	_word(SERIF,p+Vector2(16,25),prefix+str(encounter.name),20,CREAM,width-badge_width-33.0)
	if retreating:
		_word(SANS,badge_at,encounter.notice,14,GOLD,badge_width,HORIZONTAL_ALIGNMENT_RIGHT)
	elif not parts.is_empty():
		var phase: int = encounter.get("phase",1)
		_word(SANS,badge_at,words.get_text("ui.hud.phase",{"n":phase}),14,SAGE,badge_width,HORIZONTAL_ALIGNMENT_RIGHT)
	_bar(p+Vector2(16,34),width-32,14,float(encounter.hp)/maxf(1,float(encounter.max_hp)),Color("#c9604f"))
	if not parts.is_empty():
		var threshold := float(encounter.get("phase_ratio",0.5))
		var mark := p+Vector2(16+(width-32)*threshold,34)
		draw_line(mark,mark+Vector2(0,14),CREAM,2)
	for i in parts.size():
		var part: Dictionary = parts[i]
		var chip := encounter_part_rect(i)
		var chip_w := chip.size.x
		var at := chip.position
		_plate(chip,DEEP,Color("#7a846d"),3)
		var ratio := float(part.hp)/maxf(1,float(part.max_hp))
		if ratio <= 0:
			_center(SANS,at.x+3,at.y+20,chip_w-6,words.get_text("ui.hud.broken",{"name":part.name}),14,GOLD)
		else:
			var name_w := chip_w-59
			_word(SANS,at+Vector2(6,17),str(part.name),14,CREAM,name_w)
			_bar(at+Vector2(7,18),minf(name_w-5,64),8,ratio,GOLD if ratio <= 0.3 else Color("#b5c8a0"))
			_word(SANS,at+Vector2(chip_w-49,19),"%d%%" % ceili(ratio*100),14,CREAM,42,HORIZONTAL_ALIGNMENT_RIGHT)


func _leaf(at: Vector2, bright: Color, pale: Color) -> void:
	_line(at,-7,11,7,-12,bright,2)
	_shape(at, [-1,-1,-9,-4,-13,-14,-4,-10], pale)
	_shape(at, [0,1,13,-9,13,-1,4,4], bright)


func _draw_experience_trough() -> void:
	var top := size.y - 8.0
	var trough := Rect2(0.0, top, size.x, 8.0)
	draw_texture_rect_region(Chronicle.WALNUT, trough, Rect2(23, 35, 258, 14), Color("#8a6c52"))
	var filled := size.x * clampf(float(experience) / experience_limit, 0.0, 1.0)
	if filled > 0.0:
		draw_rect(Rect2(0.0, top + 2.0, filled, 5.0), Color("#739d8d"))
		draw_line(Vector2(0.0, top + 2.5), Vector2(filled, top + 2.5), Color("#98b7a2"), 1.0)
	for i in range(1, 10):
		var tick := size.x * i / 10.0
		draw_line(Vector2(tick, top + 1.0), Vector2(tick, size.y), Color("#251911a8"), 1.0)
	draw_line(Vector2(0.0, top + 0.5), Vector2(size.x, top + 0.5), Color("#bf9866"), 1.0)
	draw_line(Vector2(0.0, size.y - 0.5), Vector2(size.x, size.y - 0.5), Color("#583e28"), 1.0)


func _bar(at: Vector2, width: float, height: float, ratio: float, accent: Color) -> void:
	draw_rect(Rect2(at, Vector2(width,height)), Color("#526558"))
	var filled := width * clampf(ratio, 0, 1)
	if filled > 0:
		draw_rect(Rect2(at, Vector2(filled,height)), accent)
		draw_line(at, at + Vector2(filled,0), accent.lightened(0.35), 1)


func _icon(id: String, c: Vector2, light: Color, white: Color, ground: Color) -> void:
	match id:
		"slash":
			_shape(c, [-31,10,-24,-8,-8,-23,12,-28,31,-25,13,-19,-4,-6,-15,10,-20,27,-25,26,-30,20], light)
			_shape(c, [-26,11,-19,-4,-4,-17,16,-24,2,-15,-13,0,-21,21], white)
			_star(c + Vector2(18,9),8,white)
			_star(c + Vector2(6,22),4,light)
		"dagger":
			_shape(c, [-29,9,-19,5,8,-24,2,-10,-17,14], light.darkened(0.24))
			_shape(c, [-13,10,10,-18,28,-27,20,-8,-4,17], white)
			_shape(c, [-4,17,28,-27,20,-8], light)
			_shape(c, [-18,4,-15,3,2,20,-1,23], light)
			_shape(c, [-14,10,-9,15,-22,29,-27,24], light)
			_line(c,-24,23,-19,27,white,2)
			_star(c + Vector2(20,19),5,white)
		"orb":
			var path := PackedVector2Array()
			for i in 49:
				var angle := TAU * i / 48.0
				path.append(c + Vector2(cos(angle) * 33, sin(angle) * 14).rotated(-0.52))
			draw_polyline(path,light,1.6,true)
			draw_arc(c,18,0,TAU,32,light.darkened(0.3),1,true)
			for distance in [Vector2(-26,13),Vector2(27,-12)]:
				draw_circle(c+distance,6,light)
				draw_circle(c+distance+Vector2(-1,-2),2,white)
			_shape(c, [0,-21,14,-3,8,13,-2,22,-15,5,-12,-7], light)
			_shape(c, [0,-21,-3,-2,-15,5,-12,-7], white)
			_shape(c, [-3,-2,14,-3,-2,22], light.darkened(0.22))
		"whetstone":
			_shape(c, [-30,9,6,-11,28,-2,-7,20], white)
			_shape(c, [-30,9,-7,20,-8,30,-30,18], light.darkened(0.20))
			_shape(c, [-7,20,28,-2,27,8,-8,30], light)
			_shape(c, [-14,-1,4,-23,20,-29,9,-14], light)
			_line(c,-8,-4,18,-26,white,1.7)
			_star(c+Vector2(-11,-7),7,white)
			_star(c+Vector2(-23,-11),3,light)
		"feather":
			_shape(c, [-23,23,-22,7,-15,-8,-2,-21,23,-29,19,-13,11,-2,6,-2,6,3,-7,14,-12,14], light)
			_shape(c, [-22,16,-16,-3,-2,-21,23,-29,5,-13,-7,0], white)
			_line(c,-28,29,14,-19,white,2)
			_line(c,-6,5,5,2,ground,1)
			_line(c,1,-4,13,-8,ground,1)
		"stride":
			_shape(c, [-8,-18,9,-22,12,-3,18,4,31,6,31,13,19,18,1,16,-8,11,-14,12,-15,5,-7,-3], light)
			_shape(c, [-11,-18,9,-23,10,-15,-9,-10], white)
			_shape(c, [-14,10,0,13,17,16,31,11,30,17,19,22,-1,20,-15,15], white)
			_line(c,-26,-8,-13,-8,light,2)
			_line(c,-31,-1,-17,-1,white,2)
			_line(c,-28,7,-20,7,light,2)
			_star(c+Vector2(20,-12),5,white)
		"magnet":
			_shape(c, [-23,-15,-12,-20,-4,7,0,11,6,11,11,7,12,1,6,-22,17,-25,24,-2,23,10,16,20,6,25,-5,24,-15,17], light)
			_shape(c, [-23,-15,-12,-20,-9,-10,-19,-6], white)
			_shape(c, [6,-22,17,-25,20,-15,9,-11], white)
			_shape(c, [-4,-21,0,-31,3,-25,0,-21,3,-19,-1,-13], white)
			_star(c+Vector2(-23,13),4,white)
		"recover":
			_shape(c, [0,-29,12,-8,19,5,17,15,9,23,-2,26,-14,21,-20,12,-19,3,-10,-11], light)
			_line(c,-11,8,-7,15,white,3)
			_star(c+Vector2(22,-12),5,white)
		"pulse":
			for radius in [12.0,22.0,30.0]:
				draw_arc(c,radius,0,TAU,48,light,2,true)
			_star(c,9,white)
		_:
			_shape(c, [-22,-17,0,-26,22,-17,19,8,11,20,0,28,-13,18,-20,6], light)
			_shape(c, [0,-20,14,-14,12,7,0,20], white)
			_line(c,-11,-8,-4,-11,white,2)


func _star(c: Vector2, s: float, color: Color) -> void:
	_shape(c,[0,-1,0.20,-0.22,0.85,0,0.20,0.21,0,1,-0.20,0.21,-0.85,0,-0.2,-0.22],color,s)

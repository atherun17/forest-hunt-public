extends Control

# Combat owns native touch contacts; UI panels continue to use Godot's normal GUI.
var game
var arena
var arena_skill_fingers := {}
var axis := Vector2.ZERO
var stick_finger := -1
var sword_finger := -1
var sword_press_until := 0
var talk_finger := -1
var talk_place := ""
var contacts := {}
var live := false
var stick_origin := Vector2.ZERO
var stick_tip := Vector2.ZERO
var show_hit_areas := false
const STICK_TRAVEL := 90.0
const STICK_DEAD_ZONE := 0.12
const STICK_HUD_GAP := 8.0
const ATTACK_HIT := 80.0
const DASH_HIT := 58.0
const SKILL_HIT := 50.0
const SECONDARY_HIT := 40.0
const SKILL_INSETS := [Vector2(306, 79), Vector2(250, 214), Vector2(170, 279), Vector2(75, 321)]
const SANS := preload("res://art/sans.ttf")
const Chronicle := preload("res://ui/chronicle_skin.gd")
# Awaken button: an eight-point burst, built once and drawn through a transform.
const BURST := [Vector2(0,-25),Vector2(6,-8),Vector2(18,-18),Vector2(8,-4),Vector2(25,0),Vector2(8,4),Vector2(18,18),Vector2(6,8),
	Vector2(0,25),Vector2(-6,8),Vector2(-18,18),Vector2(-8,4),Vector2(-25,0),Vector2(-8,-4),Vector2(-18,-18),Vector2(-6,-8)]
var burst := PackedVector2Array(BURST)
var awaken_word := ""
var attack_word := ""
var dash_word := ""
var auto_labels := PackedStringArray()
const AUTO_RADIUS := 32.0
const SPECIAL_RADIUS := 32.0
const UTILITY_RADIUS := 24.0
const SpecialRing := preload("res://special_ring.gd")

func _ready() -> void:
	if arena == null:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	live = DisplayServer.is_touchscreen_available() or OS.has_feature("mobile")
	visible = live
	set_process(live)
	set_process_input(live)

func set_arena_touch(enabled: bool) -> void:
	_reset()
	live = enabled
	visible = enabled
	set_process(enabled)
	set_process_input(enabled)


func _process(_delta: float) -> void:
	if sword_press_until > 0 and Time.get_ticks_msec() >= sword_press_until:
		sword_press_until = 0
		queue_redraw()
	if arena != null:
		queue_redraw()
		return
	var playing: bool = game.hud.is_visible_in_tree() and game.mode == game.Mode.PLAYING and not get_tree().paused
	if visible != playing:
		visible = playing
		if not playing:
			_reset()
	if visible and game.get("awaken"):
		queue_redraw()	# combo segments, rage fill and countdown update while playing

func _reset() -> void:
	stick_finger = -1
	sword_finger = -1
	sword_press_until = 0
	talk_finger = -1
	talk_place = ""
	contacts.clear()
	if game != null:
		game.camera_touches.clear()
	arena_skill_fingers.clear()
	axis = Vector2.ZERO
	queue_redraw()

func awaken_shown() -> bool:
	return game != null and not game.form_progression and game.get("awaken") != null


func floating_layout() -> bool:
	return live and (arena != null or game.form_progression)


# Both controls fill the HUD, which already tracks DisplayServer's safe area.
func skill_center(index: int) -> Vector2:
	return size - SKILL_INSETS[index]


func auto_spend_rect() -> Rect2:
	return Rect2(size - Vector2(535, 264), Vector2(146, 36))


func stick_zone() -> Rect2:
	if arena != null:
		return Rect2(0, size.y * 0.5, size.x * 0.45, size.y * 0.5)
	var view: Vector2 = get_viewport_rect().size
	var left_inset := get_global_rect().position.x
	var hud_end: float = game.hud.artifacts_rect().end.y + STICK_HUD_GAP
	return Rect2(0, hud_end, maxf(0.0, view.x * 0.45 - left_inset), maxf(0.0, size.y - hud_end))


# Shared by the combat and skill handlers so every point has a single winner.
func hit_circles() -> Dictionary:
	if arena != null:
		var buttons := {"attack": Vector3(_sword().x, _sword().y, ATTACK_HIT)}
		for i in arena.touch_skills().size():
			var center := skill_center(i)
			buttons["skill_%d" % i] = Vector3(center.x, center.y, SKILL_HIT)
		return buttons
	var circles := {
		"attack": Vector3(_sword().x, _sword().y, ATTACK_HIT),
		"dash": Vector3(_dash().x, _dash().y, DASH_HIT),
		"auto_blade": Vector3(_auto_blade().x, _auto_blade().y, SECONDARY_HIT),
		"pause": Vector3(_pause().x, _pause().y, 31.0),
	}
	for i in 2:
		var center := utility_center(i)
		circles["utility_%d" % i] = Vector3(center.x, center.y, SECONDARY_HIT)
	if game.form_ui != null and game.form_ui._active():
		for i in 4:
			var center := skill_center(i)
			circles["skill_%d" % i] = Vector3(center.x, center.y, SKILL_HIT)
	return circles


func hit_circle_at(point: Vector2) -> String:
	var winner := ""
	var nearest := INF
	var circles := hit_circles()
	for key: String in circles:
		var circle: Vector3 = circles[key]
		var distance := point.distance_squared_to(Vector2(circle.x, circle.y))
		if distance <= circle.z * circle.z and distance < nearest:
			winner = key
			nearest = distance
	return winner


func _move_stick(point: Vector2) -> void:
	if not floating_layout():
		axis = ((point - _stick()) / 58.0).limit_length()
		return
	stick_tip = point
	var offset := (point - stick_origin).limit_length(STICK_TRAVEL)
	stick_origin = point - offset
	var travel := offset.length() / STICK_TRAVEL
	axis = offset.normalized() * maxf(0.0, (travel - STICK_DEAD_ZONE) / (1.0 - STICK_DEAD_ZONE))


func _stick() -> Vector2:
	if floating_layout():
		return Vector2(132, size.y - 144)
	return Vector2(100, size.y-112)

func _sword() -> Vector2:
	if floating_layout():
		return size - Vector2(175, 105)
	return size-Vector2(86,109)

func _auto_blade() -> Vector2:
	if floating_layout():
		return size - Vector2(430, 105)
	return size-Vector2(181,83)

func _dash() -> Vector2:
	if floating_layout():
		return size - Vector2(83, 210)
	return size-Vector2(183,166)

# Above the sword, beside the dash: the right thumb reaches all three without crossing the stick.
func _awaken() -> Vector2:
	return size-Vector2(86,234)

func special_center(index: int) -> Vector2:
	return size - Vector2(270 - index * 22, 130 + index * 95)

func utility_center(index: int) -> Vector2:
	if floating_layout():
		return size - Vector2(517 + index * 87, 80)
	return size - Vector2(313 - index * 57, 49)

func _pause() -> Vector2:
	if floating_layout():
		return Vector2(size.x - 55, 55)
	return Vector2(size.x-44,44)

func _talk_rect() -> Rect2:
	if floating_layout():
		return Rect2(size - Vector2(588, 397), Vector2(108, 64))
	var right_offset := 490.0 if game.form_progression else 380.0
	return Rect2(size.x - right_offset, size.y - 296.0, 108.0, 42.0)

# Touch positions arrive in viewport coordinates; the buttons are drawn in local ones.
func _local(event: InputEvent) -> Vector2:
	return get_global_transform_with_canvas().affine_inverse() * event.position

func _input(event: InputEvent) -> void:
	if arena != null:
		_arena_input(event)
		return
	if not visible or game.mode != game.Mode.PLAYING or get_tree().paused:
		return
	if game.form_ui != null and is_instance_valid(game.form_ui.loadout_panel):
		return
	if event is InputEventScreenTouch and event.pressed and _local(event).distance_to(_pause()) <= 31.0:
		game.hud.pause_game()
		_reset()
		get_viewport().set_input_as_handled()
		return
	if game.hero_downed():
		return
	if event is InputEventScreenDrag:
		if event.index == stick_finger:
			_move_stick(_local(event))
			if not axis.is_zero_approx():
				game.camera_touches.erase(event.index)
			else:
				game._camera_pinch(event)
			queue_redraw()
			get_viewport().set_input_as_handled()
		return
	if not event is InputEventScreenTouch:
		return
	if event.pressed:
		var at := _local(event)
		var action := hit_circle_at(at) if floating_layout() else ""
		var in_stick := stick_zone().has_point(at) if floating_layout() else at.distance_to(_stick()) <= 82.0
		if talk_finger < 0 and _talk_rect().has_point(at) and not game.town.near_id().is_empty():
			talk_finger = event.index
			talk_place = game.town.near_id()
		elif in_stick and action.is_empty() and stick_finger < 0:
			if floating_layout() and game._camera_pinch(event):
				get_viewport().set_input_as_handled()
				return
			_start_stick(event.index, at)
		elif sword_finger < 0 and (action == "attack" if floating_layout() else at.distance_to(_sword()) <= 55.0):
			_press_sword(event.index)
			game.blade.request_attack()
		elif action == "auto_blade" if floating_layout() else at.distance_to(_auto_blade()) <= AUTO_RADIUS:
			game.toggle_auto_blade()
		elif action == "dash" if floating_layout() else at.distance_to(_dash()) <= 44.0:
			game.blade.request_dash()
		elif awaken_shown() and at.distance_to(_awaken()) <= 69.0:
			if game.blade.input_allowed():
				game.awaken.request()
		elif not _touch_slots(at, action):
			return
		contacts[event.index] = true
	else:
		if not contacts.erase(event.index):
			return
		if event.index == stick_finger:
			game.camera_touches.erase(event.index)
			stick_finger = -1
			axis = Vector2.ZERO
		elif event.index == sword_finger:
			sword_finger = -1
			if event.canceled:
				sword_press_until = 0
		elif event.index == talk_finger:
			var place := talk_place
			talk_finger = -1
			talk_place = ""
			if not event.canceled and _talk_rect().has_point(_local(event)):
				game.open_visit(place)
	queue_redraw()
	get_viewport().set_input_as_handled()

# A second world contact can take over a resting floating stick.
# Once the first finger drives movement it is no longer a pinch candidate.
func release_stick_for_pinch() -> void:
	if stick_finger >= 0 and game.camera_touches.has(stick_finger):
		contacts.erase(stick_finger)
		stick_finger = -1
		axis = Vector2.ZERO
		queue_redraw()


func _start_stick(index: int, point: Vector2) -> void:
	stick_finger = index
	stick_origin = point
	_move_stick(point)


func _press_sword(index: int) -> void:
	sword_finger = index
	sword_press_until = Time.get_ticks_msec() + Chronicle.BUTTON_PRESS_MS


func _arena_input(event: InputEvent) -> void:
	if not visible or not arena.is_visible_in_tree():
		return
	if event is InputEventScreenDrag:
		if event.index == stick_finger:
			_move_stick(_local(event))
		elif not contacts.has(event.index):
			return
	elif event is InputEventScreenTouch:
		var point := _local(event)
		if event.pressed:
			if not Rect2(Vector2.ZERO, size).has_point(point):
				return
			var action := hit_circle_at(point)
			if action.is_empty() and stick_finger < 0 and stick_zone().has_point(point):
				_start_stick(event.index, point)
			elif action == "attack" and sword_finger < 0:
				_press_sword(event.index)
				arena._attack("basic")
			elif action.begins_with("skill_"):
				arena_skill_fingers[event.index] = action
			elif action.is_empty():
				var stage_point: Vector2 = arena.stage.get_global_transform_with_canvas().affine_inverse() * event.position
				if not arena.stage.pick_at(stage_point):
					return
			else:
				return
			contacts[event.index] = true
		else:
			if not contacts.erase(event.index):
				return
			if event.index == stick_finger:
				stick_finger = -1
				axis = Vector2.ZERO
			elif event.index == sword_finger:
				sword_finger = -1
				if event.canceled:
					sword_press_until = 0
			elif arena_skill_fingers.has(event.index):
				var action: String = arena_skill_fingers[event.index]
				arena_skill_fingers.erase(event.index)
				if not event.canceled and action == hit_circle_at(point):
					arena._attack(arena.touch_skills()[int(action.get_slice("_", 1))])
	else:
		return
	get_viewport().set_input_as_handled()


func _touch_slots(at: Vector2, action: String) -> bool:
	for i in 2:
		if not game.form_progression and at.distance_to(special_center(i)) <= SPECIAL_RADIUS:
			game.request_special(i)
			return true
		if action == "utility_%d" % i if floating_layout() else at.distance_to(utility_center(i)) <= UTILITY_RADIUS:
			game.use_utility(i)
			return true
	return false


func _circle(center: Vector2, radius: float) -> void:
	Chronicle.round_button(self, center, radius)

func _draw() -> void:
	var ink := Color("#fff4d8")
	if arena != null:
		_draw_primary(ink)
		var layout: Array = arena.touch_skills()
		for i in layout.size():
			var id: String = layout[i]
			var selected: bool = arena.skill_enabled(id)
			SpecialRing.draw(self, skill_center(i), SPECIAL_RADIUS - 3.0, arena.skill_caption(id) if selected else "",
				"", arena.arena.ready_in(id) if selected else 0.0,
				arena.skill_cooldown(id), arena._tr("미선택", "Off"))
		return
	var p := _pause()
	_circle(p,23)
	draw_line(p+Vector2(-5,-8),p+Vector2(-5,8),ink,4,true)
	draw_line(p+Vector2(5,-8),p+Vector2(5,8),ink,4,true)
	if game.hero_downed():
		return
	_draw_primary(ink)
	_draw_auto_blade()
	var d := _dash()
	_circle(d, 44 if floating_layout() else 36)
	for dx in [-6,5]:
		draw_polyline(PackedVector2Array([d+Vector2(dx-7,-14),d+Vector2(dx+4,-4),d+Vector2(dx-7,6)]),ink,3.5,true)
	if dash_word.is_empty() and game and game.get("words"):
		dash_word = game.words.get_text("ui.hud.dash")
	if not dash_word.is_empty():
		draw_string_outline(SANS,d+Vector2(-32,26),dash_word,HORIZONTAL_ALIGNMENT_CENTER,64,13,4,Color("#203a35"))
		draw_string(SANS,d+Vector2(-32,26),dash_word,HORIZONTAL_ALIGNMENT_CENTER,64,13,ink)
	if awaken_shown():
		_draw_awaken()
	for i in 2:
		if not game.form_progression:
			var row: Dictionary = game.specials.slot(i)
			SpecialRing.draw(self, special_center(i), SPECIAL_RADIUS - 3.0, game.special_name(row), "",
				float(game.specials.remaining[i]), float(row.get("cooldown_sec", 1.0)),
				game.words.get_text("ui.hud.level", {"lv": int(game.specials.unlock_levels[i])}))
		var center := utility_center(i)
		_circle(center, 33 if floating_layout() else UTILITY_RADIUS - 2.0)
		var utility: Dictionary = game.utility_display(i, true)
		SpecialRing.caption(self, center + Vector2(0, 5), utility.label, 13, Color("#ffd27a") if utility.ready else Color("#afc3b7"))
	if not game.town.near_id().is_empty():
		var bounds := _talk_rect()
		var state := &"pressed" if talk_finger >= 0 else &"normal"
		draw_style_box(Chronicle.button_style(state, false, true), bounds)
		draw_string(SANS, bounds.position + Vector2(0, bounds.size.y * 0.5 + 6),
			game.words.get_text("port.town.touch_talk"), HORIZONTAL_ALIGNMENT_CENTER, bounds.size.x, 17, ink)
	if OS.is_debug_build() and show_hit_areas and floating_layout():
		_draw_hit_areas()


func _draw_primary(ink: Color) -> void:
	if floating_layout():
		if stick_finger >= 0:
			Chronicle.touch_stick(self, stick_origin, stick_tip, STICK_TRAVEL, true)
		else:
			Chronicle.touch_stick(self, _stick(), _stick(), 62.0, false)
	else:
		Chronicle.touch_stick(self, _stick(), _stick() + axis * 35.0, 62.0, stick_finger >= 0)
	var s := _sword()
	var radius := 62.0 if floating_layout() else 49.0
	var pressed := sword_finger >= 0 or sword_press_until > 0
	Chronicle.round_button(self, s, radius, pressed)
	var content_scale := Chronicle.PRESSED_SCALE if pressed else 1.0
	draw_set_transform(s, 0.0, Vector2.ONE * content_scale)
	_draw_combo(radius - 15.0)
	draw_colored_polygon(PackedVector2Array([Vector2(-11, 3), Vector2(13, -23),
		Vector2(22, -27), Vector2(17, -15), Vector2(-5, 10)]), ink)
	draw_line(Vector2(-16, -2), Vector2(0, 14), ink, 3.5, true)
	draw_line(Vector2(-6, 8), Vector2(-15, 17), ink, 4.5, true)
	if arena != null:
		attack_word = arena._name("basic")
	elif attack_word.is_empty() and game and game.get("words"):
		attack_word = game.words.get_text("ui.hud.attack")
	if not attack_word.is_empty():
		var caption := Vector2(-40, minf(36.0, radius - 18.0))
		draw_string_outline(SANS, caption, attack_word, HORIZONTAL_ALIGNMENT_CENTER, 80, 14, 4, Color("#261a12"))
		draw_string(SANS, caption, attack_word, HORIZONTAL_ALIGNMENT_CENTER, 80, 14, ink)
	draw_set_transform(Vector2.ZERO)


func _draw_hit_areas() -> void:
	var ink := Color("#ff7bc9e6")
	var circles := hit_circles()
	for key: String in circles:
		var circle: Vector3 = circles[key]
		var center := Vector2(circle.x, circle.y)
		draw_circle(center, circle.z, Color(ink, 0.13), true, -1.0, true)
		draw_arc(center, circle.z, 0, TAU, 64, ink, 2.0, true)
		draw_circle(center, 2.5, ink, true, -1.0, true)
	draw_rect(stick_zone(), Color("#58d8a5b3"), false, 2.0)
	if not game.town.near_id().is_empty():
		draw_rect(_talk_rect(), ink, false, 2.0)


func _draw_auto_blade() -> void:
	var center := _auto_blade()
	var enabled: bool = game.profile.data.auto_blade_enabled
	var edge := Chronicle.GOLD if enabled else Chronicle.CREAM
	var radius := 36.0 if floating_layout() else AUTO_RADIUS
	if enabled:
		draw_arc(center, radius - 1.0, 0.0, TAU, 48, Chronicle.GOLD, 2.0, true)
	Chronicle.round_button(self, center, radius - 4.0)
	if auto_labels.is_empty():
		for key in ["auto_blade_off", "auto_blade_on"]:
			auto_labels.append(game.words.get_text("ui.hud." + key))
	draw_string(SANS, center + Vector2(-28, 5), auto_labels[int(enabled)], HORIZONTAL_ALIGNMENT_CENTER, 56, 14, edge)


func combo_stage() -> int:
	if arena != null:
		return arena.arena.chain
	return game.blade.chain if game and game.get("blade") else 0


func _draw_combo(radius: float) -> void:
	var stage := combo_stage()
	for i in 3:
		var start := -PI * 0.85 + i * PI * 0.23
		var tint := Color("#ffd27a") if i < stage else Color("#829a90")
		draw_arc(Vector2.ZERO, radius, start, start + PI * 0.16, 10, tint, 3.5, true)


# Radial fill while it charges, a slow pulse and halo once ready, a gold ring that runs out
# while the awakening lasts.
func _draw_awaken() -> void:
	var awaken = game.get("awaken")
	if awaken == null:
		return
	if awaken_word.is_empty() and game.get("words"):
		awaken_word = game.words.get_text("ui.hud.awaken")
	var c := _awaken()
	if not awaken.unlocked():
		_circle(c, 51.0)
		var unlock: String = game.words.get_text("ui.hud.level", {"lv": awaken.unlock_level()})
		SpecialRing.caption(self, c + Vector2(0, -1), awaken_word, 16, Color("#afc3b7"))
		SpecialRing.caption(self, c + Vector2(0, 21), unlock, 14, Color("#afc3b7"))
		return
	var beat := 0.5+0.5*sin(Time.get_ticks_msec()*TAU/1400.0)
	var charged: bool = awaken.ready()
	var on: bool = awaken.active()
	var r := 56.0+(2.5*beat if charged else 0.0)
	draw_circle(c,r,Color("#203b38bd"),true,-1,true)
	var ink := Color("#fff4d8")
	if on:
		draw_circle(c,r-4,Color(0.94,0.66,0.24,0.42),true,-1,true)
		draw_arc(c,r+6,-PI*0.5,-PI*0.5+TAU*awaken.duration_ratio(),56,Color(1.0,0.84,0.46,0.85),7,true)
	elif charged:
		draw_circle(c,r-4,Color(0.85,0.58,0.20,0.62+0.2*beat),true,-1,true)
		draw_arc(c,r+5+3*beat,0,TAU,56,Color(1.0,0.84,0.46,0.25+0.35*beat),4,true)
	else:
		var done: float = awaken.rage_ratio()
		if done > 0.0:
			draw_arc(c,(r-4)*0.5,-PI*0.5,-PI*0.5+TAU*done,48,Color(0.72,0.58,0.35,0.42),r-4,true)
		ink = Color("#bfcec0")
	draw_arc(c,r,0,TAU,56,Color("#ffd27a") if charged or on else Color("#e8d8aacc"),3 if charged or on else 2,true)
	draw_set_transform(c+Vector2(0,-9),0.0,Vector2.ONE*(0.8 if charged or on else 0.66))
	draw_colored_polygon(burst,ink)
	draw_set_transform(Vector2.ZERO)
	var label := awaken_word if charged or on else "%d%%" % floori(100.0 * awaken.rage_ratio())
	draw_string_outline(SANS,c+Vector2(-50,35),label,HORIZONTAL_ALIGNMENT_CENTER,100,17,4,Color("#203a35"))
	draw_string(SANS,c+Vector2(-50,35),label,HORIZONTAL_ALIGNMENT_CENTER,100,17,ink)

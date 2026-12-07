extends Control

signal advance_requested
signal action_requested(id: StringName)

const Chronicle := preload("res://ui/chronicle_skin.gd")
const Wrap := preload("res://ui/korean_wrap.gd")
const Safe := preload("res://safe_area.gd")
const HUDStyle := preload("res://gem_ui/hud_style.gd")
const HERO_BASE := preload("res://assets/portraits/stand_yejun_base.png")
const HERO_SERIOUS := preload("res://assets/portraits/stand_yejun_serious.png")
const LINA_BASE := preload("res://assets/portraits/stand_lina_base.png")
const STATUS_FRAME := preload("res://assets/ui/hud_kit/status_frame.png")
const PORTRAIT_FRAME := preload("res://assets/ui/hud_kit/portrait_frame.png")
const COMPANION_FRAME := preload("res://assets/ui/hud_kit/small_ring_60.png")
const HEALTH_TRACK := preload("res://assets/ui/hud_kit/health_track.png")
const HEALTH_FILL := preload("res://assets/ui/hud_kit/health_fill_red.png")
const ATTACK_RING := preload("res://assets/ui/hud_kit/attack_ring.png")
const SMALL_RING := preload("res://assets/ui/hud_kit/small_ring_60.png")
const DASH_RING := preload("res://assets/ui/hud_kit/small_ring_64.png")
const MOVE_RING := preload("res://assets/ui/hud_kit/move_pad_ring.png")
const MOVE_KNOB := preload("res://assets/ui/hud_kit/move_pad_knob.png")
const SWORD_ICON := preload("res://assets/ui/hud_icons/sword.png")
const DASH_ICON := preload("res://assets/ui/hud_icons/dash.png")
const CROSSCUT_ICON := preload("res://assets/ui/hud_icons/crosscut.png")
const FONT := preload("res://art/serif.ttf")
var dialogue_art := NinePatchRect.new()
var card := PanelContainer.new()
var nameplate := Label.new()
var words := Label.new()
var advance := Button.new()
var backdrop := TextureRect.new()
var marker := Control.new()
var cue_key := ""
var cue_angle := 0.0
var cue_edge := false
var health_visible := false
var status_obscured := false
var health_ratio := 1.0
var health_capacity := 1.0
var skill_visible := false
var skill_cooldown := 0.0
var skill_key := ""
var touch := false
var walking := false
var action := ""
var stick := -1
var origin := Vector2.ZERO
var tip := Vector2.ZERO
var pressed := &""
var button_index := -1
var wrist_line := false
var wrist_point := Vector2.ZERO
var hero_bounds := Rect2()
var lina_bounds := Rect2()
var companion_visible := false


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	touch = DisplayServer.is_touchscreen_available() or OS.has_feature("mobile")
	theme = Chronicle.theme(21)
	for node: Control in [backdrop,marker,dialogue_art,card]:
		node.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(node); node.hide()
	backdrop.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	marker.size = Vector2(120,64)
	marker.draw.connect(_draw_marker)
	dialogue_art.texture = preload("res://assets/ui/hud_kit/dialogue_frame.png")
	dialogue_art.patch_margin_left = 390
	dialogue_art.patch_margin_top = 32
	dialogue_art.patch_margin_right = 390
	dialogue_art.patch_margin_bottom = 32
	dialogue_art.scale = Vector2(0.5, 0.5)
	var card_padding := StyleBoxEmpty.new()
	card_padding.content_margin_left = 24
	card_padding.content_margin_right = 24
	card_padding.content_margin_top = 14
	card_padding.content_margin_bottom = 14
	card.add_theme_stylebox_override("panel", card_padding)
	card.visibility_changed.connect(func(): dialogue_art.visible = card.visible)
	var column := VBoxContainer.new()
	card.add_child(column)
	column.add_child(nameplate)
	var divider := ColorRect.new()
	divider.color = HUDStyle.PINE_LIGHT
	divider.custom_minimum_size.y = 1
	column.add_child(divider)
	nameplate.add_theme_font_override("font",FONT)
	nameplate.add_theme_color_override("font_color",HUDStyle.GOLD)
	var row := HBoxContainer.new()
	column.add_child(row); row.add_child(words); row.add_child(advance)
	row.add_theme_constant_override("separation",18)
	words.size_flags_horizontal = SIZE_EXPAND_FILL
	words.autowrap_mode = TextServer.AUTOWRAP_WORD
	words.add_theme_color_override("font_color",HUDStyle.CREAM)
	words.add_theme_font_size_override("font_size",23)
	var arrow := AtlasTexture.new()
	arrow.atlas = MOVE_RING
	arrow.region = Rect2(275, 144, 25, 34)
	advance.icon = arrow
	advance.expand_icon = true
	advance.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	advance.custom_minimum_size = Vector2(43,43)
	advance.focus_mode = FOCUS_NONE
	advance.accessibility_name = "다음"
	for state in ["normal", "hover", "pressed", "focus"]:
		var ring := StyleBoxTexture.new()
		ring.texture = SMALL_RING
		advance.add_theme_stylebox_override(state, ring)
	advance.add_theme_constant_override("icon_max_width", 16)
	advance.pressed.connect(func(): advance_requested.emit())
	card.minimum_size_changed.connect(_layout)
	resized.connect(_layout)
	Safe.follow(self,_fit_safe_area)


func _fit_safe_area() -> void:
	Safe.apply_to(self)
	_layout()


func _layout() -> void:
	if wrist_line:
		card.size.x = minf(385.0,maxf(size.x-32.0,100.0))
		card.size.y = maxf(80.0,card.get_combined_minimum_size().y)
		card.position = _wrist_card_position()
	else:
		var left_inset := 232.0 if walking and health_visible else 37.0
		card.size.x = minf(880,maxf(size.x-left_inset-37.0,100))
		card.size.y = maxf(110,card.get_combined_minimum_size().y)
		card.position = Vector2(maxf(left_inset,(size.x-card.size.x)*.5),140.0 if walking and health_visible else (22.0 if walking else size.y-card.size.y-22))
	dialogue_art.position = card.position
	dialogue_art.size = card.size * 2.0
	queue_redraw()


func set_controls(enabled: bool, verb := "") -> void:
	walking = enabled; action = verb
	wrist_line = false
	if not walking: stick = -1
	button_index = -1; pressed = &""
	marker.hide(); backdrop.hide(); card.hide()
	_layout()


func show_line(speaker: String, text: String, from_wrist := false) -> void:
	wrist_line = from_wrist
	nameplate.add_theme_font_size_override("font_size",17 if wrist_line else 21)
	words.add_theme_font_size_override("font_size",19 if wrist_line else 23)
	advance.add_theme_font_size_override("font_size",17 if wrist_line else 21)
	advance.custom_minimum_size = Vector2(34,34) if wrist_line else Vector2(43,43)
	nameplate.text = speaker
	# Hangul syllables are protected by keep_words below; keep this short
	# demonstrative+noun together at narrow dialogue widths as well.
	text = text.replace("이 길", "이" + Wrap.JOINER + " " + Wrap.JOINER + "길")
	if from_wrist:
		for phrase: String in ["많이 까졌니?", "손이 어떠냐고.", "왜 아직 거기 있어요?"]:
			text = text.replace(phrase, phrase.replace(" ", Wrap.JOINER + " " + Wrap.JOINER))
	words.text = Wrap.keep_words(text)
	advance.visible = not walking
	# Keep ink and paper opaque from the first visible frame.
	card.modulate.a = 1.0
	card.show(); _layout()


func place_wrist(view_point: Vector2, hero_rect: Rect2, lina_rect: Rect2) -> void:
	var local := get_global_transform_with_canvas().affine_inverse()
	wrist_point = local * view_point
	hero_bounds = local * hero_rect
	lina_bounds = local * lina_rect
	if wrist_line and card.visible: _layout()


func _wrist_card_position() -> Vector2:
	var y := wrist_point.y - card.size.y * .68
	var left := Vector2(minf(hero_bounds.position.x, wrist_point.x) - card.size.x - 18, y)
	var right := Vector2(maxf(hero_bounds.end.x, wrist_point.x) + 18, y)
	var left_first := lina_bounds.get_center().x >= hero_bounds.get_center().x
	var people := hero_bounds.merge(lina_bounds)
	var x := wrist_point.x - card.size.x * (.80 if left_first else .20)
	var candidates: Array[Vector2] = [left if left_first else right, right if left_first else left,
		Vector2(x, people.position.y - card.size.y - 16), Vector2(x, people.end.y + 16)]
	var inset := Vector2(16,16)
	var limit := (size - card.size - inset).max(inset)
	var best := Vector2.ZERO
	var smallest_overlap := INF
	for candidate in candidates:
		var rect := Rect2(candidate.clamp(inset, limit), card.size)
		var overlap := rect.intersection(hero_bounds).get_area() + rect.intersection(lina_bounds).get_area()
		if overlap == 0: return rect.position
		if overlap < smallest_overlap:
			best = rect.position
			smallest_overlap = overlap
	return best


func _draw_wrist_tail() -> void:
	var panel := card.get_rect()
	if panel.grow(5.0).has_point(wrist_point): return
	var anchor := wrist_point.clamp(panel.position + Vector2(15,15), panel.end - Vector2(15,15))
	var edge := wrist_point.clamp(panel.position, panel.end)
	if edge.x != wrist_point.x: anchor.x = edge.x
	else: anchor.y = edge.y
	var towards := anchor.direction_to(wrist_point)
	var across := towards.orthogonal() * 4.0
	var tip_at := wrist_point - towards * 4.0
	var base := anchor - towards * 2.0
	var tail := PackedVector2Array([base + across, tip_at, base - across])
	draw_colored_polygon(tail, Color(HUDStyle.PINE, card.modulate.a))
	draw_line(base + across, tip_at, Color(HUDStyle.CREAM, card.modulate.a), 1.2, true)
	draw_line(base - across, tip_at, Color(HUDStyle.CREAM, card.modulate.a), 1.2, true)


func show_still(image: Texture2D) -> void:
	backdrop.texture = image; backdrop.visible = image != null


## A brass key plate beside the thing to use, or a brass arrow toward it. No bare letters in the world.
func point_to(view_point: Vector2, key: String, toward: float) -> void:
	cue_key = key; cue_angle = toward
	var inside := Rect2(Vector2(52,52),size-Vector2(104,104)).has_point(view_point)
	cue_edge = not inside
	var spot := view_point if inside else view_point.clamp(Vector2(52,52),size-Vector2(52,52))
	if cue_key == "" and inside: spot += Vector2(0,-62)
	elif cue_key != "":
		spot += Vector2(0,-58)
		spot.y = maxf(spot.y,104.0)
	var local := get_global_transform_with_canvas().affine_inverse()*spot
	marker.position = local.clamp(marker.size*.5,size-marker.size*.5)-marker.size*.5
	marker.visible = true
	marker.queue_redraw()


func clear_pointer() -> void:
	marker.visible = false


func _draw_marker() -> void:
	var middle := marker.size*.5
	if cue_key != "":
		var ring := Rect2(middle-Vector2.ONE*32,Vector2.ONE*64)
		marker.draw_texture_rect(DASH_RING,ring,false)
		var icon: Texture2D
		if _cue_matches_action(&"attack"):
			icon = SWORD_ICON
		elif _cue_matches_action(&"dash"):
			icon = DASH_ICON
		elif _cue_matches_action(&"special_1"):
			icon = CROSSCUT_ICON
		if icon:
			marker.draw_texture_rect(icon,Rect2(middle-Vector2.ONE*19.2,Vector2.ONE*38.4),false)
		else:
			var font_size := 22
			var text_width := FONT.get_string_size(cue_key,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x
			if text_width > 42.0: font_size = maxi(10,int(font_size*42.0/text_width))
			var baseline := middle.y + (FONT.get_ascent(font_size)-FONT.get_descent(font_size))*.5
			marker.draw_string(FONT,Vector2(middle.x-21,baseline),cue_key,HORIZONTAL_ALIGNMENT_CENTER,42,font_size,Chronicle.CREAM)
		return
	var turn := cue_angle if cue_edge else PI*.5
	var tip := Vector2.from_angle(turn)
	var side := Vector2(-tip.y,tip.x)
	var shape := PackedVector2Array([middle+tip*20,middle-tip*10+side*17,middle-tip*3,middle-tip*10-side*17])
	var shade := PackedVector2Array()
	for point: Vector2 in shape: shade.append(point+Vector2(0,3))
	marker.draw_colored_polygon(shade,Color("#1b130f",.62))
	marker.draw_colored_polygon(shape,Chronicle.GOLD)
	marker.draw_polyline(PackedVector2Array([shape[0],shape[1],shape[2],shape[3],shape[0]]),Chronicle.BRASS,2.2,true)


func _cue_matches_action(action_name: StringName) -> bool:
	for event in InputMap.action_get_events(action_name):
		if event is InputEventKey:
			var code: Key = event.physical_keycode if event.physical_keycode else event.keycode
			var key := "스페이스" if code == KEY_SPACE else OS.get_keycode_string(code)
			if cue_key == key: return true
	return false


func lesson_status(show_health: bool, ratio: float, show_skill: bool, cooldown: float, key: String, capacity := 1.0) -> void:
	var health_visibility_changed := health_visible != show_health
	health_visible=show_health
	health_ratio=clampf(ratio,0.0,1.0)
	health_capacity=clampf(capacity, 1.0, 1.5)
	skill_visible=show_skill
	skill_cooldown=clampf(cooldown,0.0,1.0)
	skill_key=key
	if health_visibility_changed: _layout()
	queue_redraw()


func set_companion_visible(value: bool) -> void:
	if companion_visible == value: return
	companion_visible = value
	queue_redraw()


func touch_axis() -> Vector2:
	return ((tip-origin)/60.0).limit_length() if stick>=0 else Vector2.ZERO


func _center(dash: bool) -> Vector2:
	return size-Vector2(210,80) if dash else size-Vector2(100,120)


func _skill_center() -> Vector2:
	return size-Vector2(230,166)


func _input(event: InputEvent) -> void:
	if event.device == InputEvent.DEVICE_ID_EMULATION: return
	if event is InputEventScreenTouch:
		touch = true
		var p: Vector2 = get_global_transform_with_canvas().affine_inverse()*event.position
		if event.pressed and walking:
			if p.x < size.x*.48 and p.y > size.y*.4 and stick<0:
				stick=event.index; origin=p; tip=p
			elif skill_visible and p.distance_to(_skill_center())<=30:
				pressed=&"special_1"
			elif action!="" and p.distance_to(_center(false))<=52:
				pressed = &"interact" if action=="use" else &"attack"
			elif action in ["encounter","skill"] and p.distance_to(_center(true))<=32: pressed=&"dash"
			if pressed!=&"" and button_index<0:
				button_index=event.index; action_requested.emit(pressed)
		elif not event.pressed:
			if stick==event.index: stick=-1
			if button_index==event.index: button_index=-1; pressed=&""
		queue_redraw()
	elif event is InputEventScreenDrag and event.index==stick:
		tip=get_global_transform_with_canvas().affine_inverse()*event.position; queue_redraw()


func _draw() -> void:
	if wrist_line and card.visible: _draw_wrist_tail()
	if companion_visible and walking:
		var inner := Rect2(442,24,48,48)
		var points := PackedVector2Array()
		var uv := PackedVector2Array()
		for i in 32:
			var direction := Vector2.from_angle(TAU * i / 32.0)
			points.append(inner.get_center() + direction * 24.0)
			uv.append((Vector2(190,0) + (direction + Vector2.ONE) * .5 * Vector2(600,600)) / LINA_BASE.get_size())
		draw_polygon(points,PackedColorArray([Color.WHITE]),uv,LINA_BASE)
		draw_texture_rect(COMPANION_FRAME,Rect2(436,18,60,60),false)
	if health_visible and not status_obscured:
		var frame := Rect2(12,12,420,116)
		_draw_status_frame(frame)
		var face := Rect2(frame.position+Vector2(27,26),Vector2(64,64))
		var points := HUDStyle._chamfer_points(face,14)
		var uv := PackedVector2Array()
		for point in points:
			uv.append((Vector2(210,0) + (point-face.position)/face.size * Vector2(600,570)) / HERO_BASE.get_size())
		draw_polygon(points,PackedColorArray([Color(0.5,0.5,0.5) if health_ratio <= 0.0 else Color.WHITE]),uv,HERO_SERIOUS if health_ratio <= 0.3 else HERO_BASE)
		draw_texture_rect(PORTRAIT_FRAME,face,false)
		draw_string(FONT,frame.position+Vector2(118,49),"예준 / Lv.%d" % get_parent().get_parent().growth.progress.level,HORIZONTAL_ALIGNMENT_LEFT,-1,18,HUDStyle.CREAM)
		var track := Rect2(frame.position+Vector2(130,66),Vector2(240 * health_capacity / 1.5,12))
		draw_texture_rect(HEALTH_TRACK,track,false)
		if health_ratio > 0.0:
			var fill := Rect2(track.position+Vector2(6,2),Vector2(track.size.x - 12,8))
			fill.size.x *= health_ratio
			draw_texture_rect_region(HEALTH_FILL,fill,Rect2(0,0,456*health_ratio,16))
	if skill_visible:
		_draw_combat_button(_skill_center(),30,SMALL_RING,CROSSCUT_ICON,pressed==&"special_1",skill_cooldown)
	if not walking or not touch: return
	var center := origin if stick>=0 else Vector2(120,size.y-106)
	_draw_stick(center, center + touch_axis() * 55)
	if action=="": return
	_draw_combat_button(_center(false),52,ATTACK_RING,SWORD_ICON,pressed in [&"attack", &"interact"])
	if action in ["encounter","skill"]:
		_draw_combat_button(_center(true),32,DASH_RING,DASH_ICON,pressed==&"dash")


func _draw_status_frame(rect: Rect2) -> void:
	# The kit's pixel margins are halved for its intended display size.
	var sx := [0.0, 250.0, 540.0, 840.0]
	var sy := [0.0, 115.0, 117.0, 232.0]
	var dx := [rect.position.x, rect.position.x + 125.0, rect.end.x - 150.0, rect.end.x]
	var dy := [rect.position.y, rect.position.y + 57.5, rect.end.y - 57.5, rect.end.y]
	for y in 3:
		for x in 3:
			draw_texture_rect_region(STATUS_FRAME, Rect2(dx[x],dy[y],dx[x+1]-dx[x],dy[y+1]-dy[y]), Rect2(sx[x],sy[y],sx[x+1]-sx[x],sy[y+1]-sy[y]))


func _draw_combat_button(at: Vector2, radius: float, ring: Texture2D, icon: Texture2D, down := false, cooldown := 0.0) -> void:
	var tint := Color(0.7, 0.85, 1.0) if down else Color.WHITE
	draw_texture_rect(ring, Rect2(at-Vector2.ONE*radius, Vector2.ONE*radius*2), false, tint)
	draw_texture_rect(icon, Rect2(at-Vector2.ONE*radius*.6, Vector2.ONE*radius*1.2), false, tint.darkened(cooldown * .55))


func _draw_stick(center: Vector2, knob: Vector2) -> void:
	draw_texture_rect(MOVE_RING, Rect2(center-Vector2.ONE*57, Vector2.ONE*114), false)
	draw_texture_rect(MOVE_KNOB, Rect2(knob-Vector2.ONE*22, Vector2.ONE*44), false)

extends RefCounted

const Sans := preload("res://art/sans.ttf")
const Serif := preload("res://art/serif.ttf")
const WALNUT := preload("res://assets/ui/chronicle/walnut.png")
const WALNUT_HOVER := preload("res://assets/ui/chronicle/walnut_hover.png")
const TEAL := preload("res://assets/ui/chronicle/teal.png")
const TEAL_HOVER := preload("res://assets/ui/chronicle/teal_hover.png")
const PRESSED := preload("res://assets/ui/chronicle/pressed.png")
const DIMMED := preload("res://assets/ui/chronicle/dimmed.png")
const PARCHMENT := preload("res://assets/ui/chronicle/parchment.png")

const CREAM := Color("#fff0d4")
const GOLD := Color("#edcd91")
const INK := Color("#342517")
const FADED_INK := Color("#594532")
const DISABLED_INK := Color("#a4a7a7")
const BRASS := Color("#a47e4f")
const BUTTON_PRESS_MS := 110
const PRESSED_SCALE := 0.93

static var _paper: StyleBoxTexture
static var _wood: StyleBoxTexture
static var _hud: StyleBoxTexture
static var _hud_accent: StyleBoxTexture
static var _hud_dim: StyleBoxTexture
static var _buttons: Dictionary[StringName, StyleBox] = {}
static var _round_face := PackedVector2Array()
static var _round_uv := PackedVector2Array()


static func paper() -> StyleBoxTexture:
	if _paper == null:
		_paper = _surface(PARCHMENT, Vector2(36, 36), Vector2(24, 22))
	return _paper


static func heading() -> StyleBoxTexture:
	return _surface(TEAL, Vector2(21, 16), Vector2(23, 11))


static func wood() -> StyleBoxTexture:
	if _wood == null:
		_wood = _surface(WALNUT, Vector2(21, 16), Vector2(20, 16))
		_wood.modulate_color = Color("#d3c8bc")
	return _wood


static func hud_plate(accent := false, dim := false) -> StyleBoxTexture:
	if _hud == null:
		_hud = _surface(WALNUT, Vector2(21, 16), Vector2(11, 4))
		_hud.modulate_color = Color("#e8ddd0")
		_hud_accent = _hud.duplicate()
		_hud_accent.texture = TEAL
		_hud_dim = _hud.duplicate()
		_hud_dim.modulate_color = Color("#aea298")
	if dim:
		return _hud_dim
	return _hud_accent if accent else _hud


static func round_button(canvas: CanvasItem, center: Vector2, radius: float,
		pressed := false, empty := false, opacity := 1.0,
		cooldown := 0.0, ready_glint := 0.0) -> void:
	if _round_face.is_empty():
		for i in 48:
			var vertex := Vector2.from_angle(TAU * i / 48.0)
			_round_face.append(vertex)
			# Sample the wood inside the rectangular skin's bevel.
			_round_uv.append(Vector2(0.5, 0.5) + vertex * Vector2(0.29, 0.24))
	if pressed:
		radius *= PRESSED_SCALE
	var rim_depth := clampf(radius * 0.23, 5.5, 10.0)
	var face_radius := radius - rim_depth
	var lip_radius := radius - 2.0
	var wood_tint := Color("#876e59") if empty else Color.WHITE
	canvas.draw_circle(center + Vector2(0, 2), radius, Color("#1b130f", opacity * 0.65), true, -1.0, true)
	canvas.draw_circle(center, radius, Color("#261a12", opacity), true, -1.0, true)
	canvas.draw_circle(center, lip_radius, Color("#987044", opacity), true, -1.0, true)
	canvas.draw_arc(center, lip_radius - 1.2, -PI, 0.0, 32, Color("#e1bf82", opacity), 2.2, true)
	canvas.draw_arc(center, lip_radius - 1.4, 0.0, PI, 32, Color("#665035", opacity), 2.5, true)
	canvas.draw_circle(center, face_radius + 1.5, Color("#362318", opacity), true, -1.0, true)
	canvas.draw_set_transform(center, 0.0, Vector2.ONE * face_radius)
	canvas.draw_polygon(_round_face, PackedColorArray([Color(wood_tint, opacity)]), _round_uv,
		PRESSED if pressed else WALNUT)
	canvas.draw_set_transform(Vector2.ZERO)
	if cooldown > 0.0:
		canvas.draw_circle(center, face_radius, Color("#211814", opacity * 0.45), true, -1.0, true)
		var sectors := maxi(1, ceili(cooldown * 48.0))
		var span := TAU * cooldown
		var shadow := Color("#100e0d", opacity * 0.64)
		if cooldown >= 1.0:
			canvas.draw_circle(center, face_radius, shadow, true, -1.0, true)
		else:
			var shutter := PackedVector2Array([center])
			for i in sectors + 1:
				shutter.append(center + Vector2.from_angle(-PI * 0.5 + span * i / sectors) * face_radius)
			canvas.draw_colored_polygon(shutter, shadow)
		canvas.draw_arc(center, face_radius - 1.0, -PI * 0.5, -PI * 0.5 + span,
			sectors + 1, Color("#bd9562", opacity * 0.88), 1.7, true)
	canvas.draw_arc(center, face_radius - 0.8, -PI, 0.0, 32, Color("#35241b", opacity), 2.0, true)
	canvas.draw_arc(center, face_radius + 0.7, 0.0, PI, 32, Color("#cfaa70", opacity), 1.1, true)
	if radius >= 29.0:
		for angle: float in [-2.38, -0.76, 0.76, 2.38]:
			var rivet := center + Vector2.from_angle(angle) * (radius - rim_depth * 0.52)
			canvas.draw_circle(rivet, 2.3, Color("#4d3825", opacity), true, -1.0, true)
			canvas.draw_circle(rivet + Vector2(-0.4, -0.5), 1.3, Color("#e0bd81", opacity), true, -1.0, true)
	if ready_glint > 0.0:
		canvas.draw_arc(center, lip_radius - 0.8, 0.0, TAU, 48,
			Color("#fff0be", opacity * ready_glint), 2.6, true)


static func touch_stick(canvas: CanvasItem, center: Vector2, tip: Vector2,
		radius: float, active: bool) -> void:
	var opacity := 0.85 if active else 0.54
	round_button(canvas, center, radius, false, true, opacity)
	for direction in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]:
		var edge: Vector2 = center + direction * (radius - 10.0)
		canvas.draw_line(edge, edge - direction * 5.0, Color(GOLD, opacity * 0.72), 2.0, true)
	round_button(canvas, tip, 22.0, active, false, opacity)


static func style_distance_slider(slider: HSlider) -> void:
	var track := StyleBoxFlat.new()
	track.bg_color = Color("#2a2018")
	track.border_color = BRASS
	track.set_border_width_all(1)
	track.content_margin_top = 5
	track.content_margin_bottom = 5
	var filled := track.duplicate() as StyleBoxFlat
	filled.bg_color = Color("#795533")
	var focused := filled.duplicate() as StyleBoxFlat
	focused.border_color = GOLD
	slider.add_theme_stylebox_override("slider", track)
	slider.add_theme_stylebox_override("grabber_area", filled)
	slider.add_theme_stylebox_override("grabber_area_highlight", focused)
	var grip := WALNUT.get_image()
	grip.resize(19, 26, Image.INTERPOLATE_LANCZOS)
	var bright := WALNUT_HOVER.get_image()
	bright.resize(19, 26, Image.INTERPOLATE_LANCZOS)
	slider.add_theme_icon_override("grabber", ImageTexture.create_from_image(grip))
	slider.add_theme_icon_override("grabber_highlight", ImageTexture.create_from_image(bright))


static func style_scroll(scroll: ScrollContainer, on_paper := false) -> void:
	var rail := scroll.get_v_scroll_bar()
	var track := StyleBoxFlat.new()
	track.bg_color = Color("#ad8b5d") if on_paper else Color("#35261c")
	track.set_corner_radius_all(4)
	track.content_margin_left = 5
	track.content_margin_right = 5
	var grip := StyleBoxFlat.new()
	grip.bg_color = Color("#765438") if on_paper else Color("#b8935e")
	grip.border_color = Color("#d3ae72")
	grip.set_border_width_all(1)
	grip.set_corner_radius_all(4)
	var hover := grip.duplicate() as StyleBoxFlat
	hover.bg_color = grip.bg_color.lightened(0.25)
	rail.add_theme_stylebox_override("scroll", track)
	rail.add_theme_stylebox_override("scroll_focus", track)
	rail.add_theme_stylebox_override("grabber", grip)
	rail.add_theme_stylebox_override("grabber_highlight", hover)
	rail.add_theme_stylebox_override("grabber_pressed", hover)
	if on_paper:
		var inset := StyleBoxEmpty.new()
		inset.content_margin_right = 10
		scroll.add_theme_stylebox_override("panel", inset)


static func theme(font_size: int = 19, compact: bool = false) -> Theme:
	var skin := Theme.new()
	skin.default_font = Sans
	skin.default_font_size = font_size
	for state: StringName in [&"normal", &"hover", &"pressed", &"disabled", &"focus"]:
		skin.set_stylebox(state, &"Button", button_style(state, false, compact))
		skin.set_stylebox(state, &"OptionButton", button_style(state, false))
	skin.set_color(&"font_color", &"Button", CREAM)
	skin.set_color(&"font_hover_color", &"Button", CREAM)
	skin.set_color(&"font_pressed_color", &"Button", GOLD)
	skin.set_color(&"font_hover_pressed_color", &"Button", GOLD)
	skin.set_color(&"font_focus_color", &"Button", CREAM)
	skin.set_color(&"font_disabled_color", &"Button", DISABLED_INK)
	for item: StringName in [&"font_color", &"font_hover_color", &"font_focus_color", &"font_pressed_color"]:
		skin.set_color(item, &"OptionButton", CREAM)
	skin.set_constant(&"arrow_margin", &"OptionButton", 15)
	skin.set_constant(&"modulate_arrow", &"OptionButton", 1)
	skin.set_stylebox(&"panel", &"PopupMenu", wood())
	skin.set_stylebox(&"hover", &"PopupMenu", button_style(&"hover", true, true))
	skin.set_color(&"font_color", &"PopupMenu", CREAM)
	skin.set_color(&"font_hover_color", &"PopupMenu", CREAM)
	skin.set_color(&"font_disabled_color", &"PopupMenu", DISABLED_INK)
	skin.set_constant(&"v_separation", &"PopupMenu", 8)
	return skin


static func primary_action(control: Button, compact: bool = false) -> void:
	for state: StringName in [&"normal", &"hover", &"pressed", &"disabled", &"focus"]:
		control.add_theme_stylebox_override(state, button_style(state, true, compact))


static func button_style(state: StringName, primary: bool, compact: bool = false) -> StyleBox:
	var key := StringName("%s:%s:%s" % [state, primary, compact])
	if _buttons.has(key):
		return _buttons[key]
	if state == &"focus":
		var focus := StyleBoxFlat.new()
		focus.draw_center = false
		focus.border_color = GOLD
		focus.set_border_width_all(2)
		focus.set_corner_radius_all(7)
		focus.set_expand_margin_all(2)
		_buttons[key] = focus
		return focus
	var texture := TEAL if primary else WALNUT
	match state:
		&"hover":
			texture = TEAL_HOVER if primary else WALNUT_HOVER
		&"pressed":
			texture = PRESSED
		&"disabled":
			texture = DIMMED
	var padding := Vector2(10, 5) if compact else Vector2(20, 7)
	var style := _surface(texture, Vector2(21, 16), padding)
	_buttons[key] = style
	return style


## A written-in line on the parchment: pressed-in paper, brass edge, ink letters.
static func style_input(field: LineEdit) -> void:
	var well := StyleBoxFlat.new()
	well.bg_color = Color("#e2cd9f")
	well.border_color = BRASS
	well.set_border_width_all(1)
	well.border_width_bottom = 2
	well.set_corner_radius_all(3)
	well.content_margin_left = 12
	well.content_margin_right = 12
	well.content_margin_top = 7
	well.content_margin_bottom = 7
	var lit := well.duplicate() as StyleBoxFlat
	lit.border_color = Color("#7c5a2e")
	lit.set_border_width_all(2)
	field.add_theme_stylebox_override("normal", well)
	field.add_theme_stylebox_override("focus", lit)
	field.add_theme_stylebox_override("read_only", well)
	field.add_theme_color_override("font_color", INK)
	field.add_theme_color_override("font_selected_color", CREAM)
	field.add_theme_color_override("selection_color", Color("#6b4f2c"))
	field.add_theme_color_override("caret_color", INK)
	field.add_theme_font_override("font", Serif)
	field.add_theme_font_size_override("font_size", 22)


static func divider(on_paper: bool = false) -> Control:
	var rule := HBoxContainer.new()
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.add_theme_constant_override(&"separation", 8)
	var pigment := Color("#906c439c") if on_paper else BRASS
	for side in range(2):
		var line := ColorRect.new()
		line.color = pigment
		line.custom_minimum_size.y = 1
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rule.add_child(line)
		if side == 0:
			var stamp := ColorRect.new()
			stamp.color = pigment
			stamp.custom_minimum_size = Vector2(5, 5)
			stamp.pivot_offset = Vector2(2.5, 2.5)
			stamp.rotation_degrees = 45
			stamp.mouse_filter = Control.MOUSE_FILTER_IGNORE
			rule.add_child(stamp)
	return rule


static func _surface(texture: Texture2D, inset: Vector2, padding: Vector2) -> StyleBoxTexture:
	var style := StyleBoxTexture.new()
	style.texture = texture
	style.texture_margin_left = inset.x
	style.texture_margin_right = inset.x
	style.texture_margin_top = inset.y
	style.texture_margin_bottom = inset.y
	style.content_margin_left = padding.x
	style.content_margin_right = padding.x
	style.content_margin_top = padding.y
	style.content_margin_bottom = padding.y
	return style

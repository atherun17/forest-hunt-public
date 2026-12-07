extends Control

const Chronicle := preload("res://ui/chronicle_skin.gd")

const SANS := preload("res://art/sans.ttf")
const SERIF := preload("res://art/serif.ttf")
const STAMP := preload("res://art/village_icon.gd")
const KoreanWrap := preload("res://ui/korean_wrap.gd")
const ResultVillage := preload("res://result_village.gd")
const Waves := preload("res://waves.gd")
const TestArena := preload("res://mb/effect_trial.tscn")
const TitleBuild := preload("res://title_build.gd")
const PINE := Color("#142638")
const CREAM := Color("#e3e5ef")
const GOLD := Color("#9edbf5")
const SAGE := Color("#b4c7d7")
const PAPER := Color("#142638")
const INK := Color("#e3e5ef")
const BORDER := Color("#718ca4")
var hud
var sheet: Control
var options: Array[Button] = []
var reroll: Button
var hint: Label
var mode := ""
var pad := false
var fx: Tween
var guard_until := 0	# ticks_msec before which card presses are ignored (a held sword tap must not pick)

const SHADE := Color("#0b1724d8")
const CARD_GUARD_MSEC := 180
const POP_DELAY := 0.07
const POP_TIME := 0.22
const RESULT_SUGGESTION_HEIGHT := 44

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	var skin := Theme.new()
	skin.default_font = SANS
	skin.default_font_size = 18
	skin.set_stylebox("normal", "Button", box(PINE, BORDER))
	skin.set_stylebox("hover", "Button", box(Color("#254ba3"), GOLD, 2))
	skin.set_stylebox("pressed", "Button", box(Color("#1c3765"), GOLD, 2))
	skin.set_stylebox("focus", "Button", box(Color.TRANSPARENT, GOLD, 3))
	skin.set_color("font_color", "Button", CREAM)
	skin.set_color("font_disabled_color", "Button", SAGE)
	theme = skin
	visibility_changed.connect(func(): if not visible: _stop_fx())
	hide()

static func box(fill: Color, edge: Color, thickness := 1) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(thickness)
	style.set_corner_radius_all(6)
	return style

func t(key: String, vars: Dictionary = {}) -> String:
	return hud.words.get_text(key, vars)

func rect(node: Control, bounds: Rect2) -> void:
	node.position = bounds.position
	node.size = bounds.size

func begin(key: String, dimensions: Vector2) -> void:
	_stop_fx()
	guard_until = 0
	for child in get_children():
		remove_child(child)
		child.queue_free()
	mode = key
	options.clear()
	hint = null
	reroll = null
	show()
	var shade := ColorRect.new()
	shade.color = SHADE
	shade.mouse_filter = MOUSE_FILTER_STOP
	add_child(shade)
	shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	sheet = Control.new()
	shade.add_child(sheet)
	sheet.set_anchors_and_offsets_preset(PRESET_CENTER)
	sheet.offset_left = -dimensions.x / 2
	sheet.offset_right = dimensions.x / 2
	sheet.offset_top = -dimensions.y / 2
	sheet.offset_bottom = dimensions.y / 2
	sheet.mouse_filter = MOUSE_FILTER_IGNORE

func label(parent: Control, bounds: Rect2, value: String, pixels: int, color: Color, title := false, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var item := Label.new()
	item.position = bounds.position
	item.size = bounds.size
	item.text = KoreanWrap.keep_words(value) if mode == "result" else value
	item.add_theme_font_override("font", SERIF if title else SANS)
	item.add_theme_font_size_override("font_size", pixels)
	item.add_theme_color_override("font_color", color)
	item.horizontal_alignment = align
	item.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	item.autowrap_mode = TextServer.AUTOWRAP_WORD if mode == "result" else TextServer.AUTOWRAP_WORD_SMART
	item.max_lines_visible = maxi(1, floori(bounds.size.y / item.get_theme_font("font").get_height(pixels)))
	item.clip_text = true
	item.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(item)
	rect(item, bounds)
	return item

func panel(parent: Control, bounds: Rect2, fill := PINE, border := BORDER, skin: StyleBox = null) -> Panel:
	var item := Panel.new()
	item.add_theme_stylebox_override("panel", skin if skin != null else box(fill, border))
	item.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(item)
	rect(item, bounds)
	return item

func button(parent: Control, bounds: Rect2, value: String, callback: Callable, primary := false) -> Button:
	var item := Button.new()
	item.text = value
	item.pressed.connect(callback)
	item.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	if primary and mode == "result":
		Chronicle.primary_action(item)
	elif primary:
		item.add_theme_stylebox_override("normal", box(GOLD, GOLD))
		item.add_theme_stylebox_override("hover", box(Color("#bce8fa"), GOLD, 2))
		item.add_theme_stylebox_override("pressed", box(GOLD.darkened(0.12), GOLD, 2))
		for key in ["font_color","font_hover_color","font_focus_color","font_pressed_color"]:
			item.add_theme_color_override(key, PINE)
	parent.add_child(item)
	rect(item, bounds)
	return item

func set_device(using_pad: bool) -> void:
	pad = using_pad
	if is_instance_valid(hint):
		hint.text = t("ui.r4.pick_pad" if pad else "ui.r4.pick_touch" if hud.touch_live() else "ui.r4.pick_keys")

func checkpoint_dialog(elapsed: float, save_failed: bool) -> void:
	begin("checkpoint", Vector2(640, 307))
	panel(sheet, Rect2(0, 0, 640, 307), PINE, BORDER)
	label(sheet, Rect2(20, 16, 600, 54), t("ui.checkpoint.title"), 30, GOLD, true, HORIZONTAL_ALIGNMENT_CENTER)
	label(sheet, Rect2(28, 73, 584, 38), t("ui.day_clock.clock", {"day": Waves.DayClock.day(elapsed), "phase": t("ui.day_clock." + Waves.DayClock.phase(elapsed)), "time": Waves._fmt(floorf(Waves.DayClock.local_time(elapsed)))}), 18, CREAM, false, HORIZONTAL_ALIGNMENT_CENTER)
	var resume := button(sheet, Rect2(36, 126, 274, 54), t("ui.checkpoint.resume"), func(): hud.checkpoint_picked.emit(), true)
	var fresh := button(sheet, Rect2(330, 126, 274, 54), t("ui.checkpoint.new_run"), func(): hud.new_expedition_picked.emit())
	resume.name = "ResumeExpedition"
	fresh.name = "NewExpedition"
	resume.focus_neighbor_right = resume.get_path_to(fresh)
	fresh.focus_neighbor_left = fresh.get_path_to(resume)
	var note := "error" if save_failed else "replace"
	label(sheet, Rect2(28, 190, 584, 42), t("ui.checkpoint." + note), 16, SAGE, false, HORIZONTAL_ALIGNMENT_CENTER)
	if TitleBuild.combat_arena_enabled():
		var trial := button(sheet, Rect2(36, 244, 568, 44), test_arena_title(), open_test_arena)
		trial.name = "OpenTestArena"
	resume.grab_focus()

func cards() -> void:
	var count: int = hud.choices.size()
	var group_w := maxf(300, count * 300 + (count - 1) * 32)
	var card_height := 278 if count > 0 and hud.choices[0].has("badge") else 360
	begin("cards", Vector2(group_w, card_height + 200))
	label(sheet,Rect2(0,-18,group_w,86),t("ui.hud.level", {"lv":hud.rank}),40,GOLD,true,HORIZONTAL_ALIGNMENT_CENTER)
	label(sheet,Rect2(0,57,group_w,34),t("ui.level_up.subtitle"),18,CREAM,false,HORIZONTAL_ALIGNMENT_CENTER)
	for i in count:
		var card: Dictionary = hud.choices[i]
		var x := i * 332
		var pick := button(sheet,Rect2(x,100,300,card_height),"",card_pressed.bind(i))
		pick.name = "Card%d" % (i + 1)
		pick.tooltip_text = str(card.name)
		pick.accessibility_name = str(card.name)
		pick.add_theme_stylebox_override("normal",box(PAPER,BORDER,1))
		pick.add_theme_stylebox_override("hover",box(PAPER.lightened(0.03),GOLD,3))
		pick.add_theme_stylebox_override("pressed",box(PAPER,GOLD,3))
		var shades: Array = hud.PALETTES.get(str(card.get("palette", card.id)), hud.PALETTES.ward)
		panel(pick,Rect2(5,5,290,82),Color(shades[0]),Color(shades[0]))
		var icon := STAMP.new()
		icon.icon_id = card.get("icon", "slash" if card.get("special", false) else str(card.id))
		pick.add_child(icon)
		rect(icon,Rect2(14,11,60,64))
		icon.mouse_filter = MOUSE_FILTER_IGNORE
		label(pick,Rect2(83,15,201,42),str(card.category),16,CREAM)
		var lv := int(card.level)
		var badge_text: String = card.get("badge", t("ui.level_up.new_tag" if lv == 1 or card.get("special", false) else "ui.hud.instant" if lv == 0 else "ui.level_up.level_tag", {"lv":lv}))
		label(pick,Rect2(83,53,201,23),badge_text,15,GOLD)
		label(pick,Rect2(18,99,264,60),str(card.name),24,INK,true,HORIZONTAL_ALIGNMENT_CENTER)
		var description := str(card.description)
		if card.has("badge"):
			description = KoreanWrap.keep_words(description)
		var description_label := label(pick,Rect2(18,163,264,65),description,16,INK,false,HORIZONTAL_ALIGNMENT_CENTER)
		if card.has("badge"):
			description_label.autowrap_mode = TextServer.AUTOWRAP_WORD
		if not str(card.detail).is_empty():
			label(pick,Rect2(18,230,264,71),str(card.detail),17,Color("#9edbf5"),false,HORIZONTAL_ALIGNMENT_CENTER)
		if not hud.touch_live():
			var badge := panel(pick,Rect2(132,card_height-50,36,34),PINE,BORDER)
			label(badge,Rect2(0,0,36,34),str(i+1),17,CREAM,false,HORIZONTAL_ALIGNMENT_CENTER)
		pick.focus_entered.connect(func(): hud.focused = i)
		options.append(pick)
	reroll = button(sheet,Rect2((group_w-300)/2,card_height+118,300,46),hud.reroll_text,hud._activate.bind(3))
	hint = label(sheet,Rect2(0,card_height+169,group_w,31),"",16,SAGE,false,HORIZONTAL_ALIGNMENT_CENTER)
	set_device(pad)
	for i in options.size():
		options[i].focus_neighbor_left = options[i].get_path_to(options[maxi(i-1,0)])
		options[i].focus_neighbor_right = options[i].get_path_to(options[mini(i+1,options.size()-1)])
		options[i].focus_neighbor_bottom = options[i].get_path_to(reroll)
		options[i].focus_neighbor_top = NodePath(".")
	if not options.is_empty():
		reroll.focus_neighbor_top = reroll.get_path_to(options[0])
		options[0].grab_focus()
	refresh_reroll()
	_pop_cards()

# Presses on the cards are dropped for the first 0.18 s; keys/pad and game.choose_upgrade
# do not go through here.
func card_pressed(index: int) -> void:
	if Time.get_ticks_msec() < guard_until:
		return
	hud._activate(index)

func _stop_fx() -> void:
	if fx and fx.is_valid():
		fx.kill()
	fx = null

# Shade fades in, the sheet text with it, then each card pops (scale 0.86 -> 1, back ease)
# from its own centre, 0.07 s apart. Runs on a tween of this node (process ALWAYS), so it
# plays while the tree is paused.
func _pop_cards() -> void:
	guard_until = Time.get_ticks_msec() + CARD_GUARD_MSEC
	var shade := get_child(0) as ColorRect
	shade.color.a = 0.0
	sheet.modulate.a = 0.0
	fx = create_tween().set_parallel(true)
	fx.tween_property(shade, "color:a", SHADE.a, 0.12)
	fx.tween_property(sheet, "modulate:a", 1.0, 0.12)
	for i in options.size():
		var card := options[i]
		card.pivot_offset = card.size / 2.0
		card.scale = Vector2(0.86, 0.86)
		card.modulate.a = 0.0
		var delay := i * POP_DELAY
		fx.tween_property(card, "scale", Vector2.ONE, POP_TIME).set_delay(delay).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		fx.tween_property(card, "modulate:a", 1.0, POP_TIME * 0.7).set_delay(delay)

func refresh_reroll() -> void:
	if mode == "cards" and is_instance_valid(reroll):
		reroll.text = hud.reroll_text
		reroll.disabled = not hud.reroll_enabled

func result() -> void:
	begin("result", Vector2(650, 545))
	sheet.theme = Chronicle.theme(18)
	panel(sheet, Rect2(0, 0, 650, 545), PINE, GOLD, Chronicle.wood())
	var title := t("ui.day_clock.clear" if hud.cleared else "ui.day_clock.game_over")
	label(sheet, Rect2(25, 20, 600, 56), title, 36, GOLD, true, HORIZONTAL_ALIGNMENT_CENTER)
	var arena = hud.game()
	var day := Waves.DayClock.day(float(hud.time_survived))
	var stats := t("ui.day_clock.survived", {"day": day, "time": hud._clock(hud.time_survived), "gold": hud.gold_earned})
	label(sheet, Rect2(25, 79, 600, 34), stats, 18, CREAM, false, HORIZONTAL_ALIGNMENT_CENTER)
	var scroll := ScrollContainer.new()
	panel(sheet, Rect2(27, 116, 596, 347), PINE, GOLD, Chronicle.paper())
	sheet.add_child(scroll)
	rect(scroll, Rect2(54, 138, 542, 290 if hud.save_failed else 304))
	Chronicle.style_scroll(scroll, true)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var entries := VBoxContainer.new()
	entries.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	entries.add_theme_constant_override("separation", 7)
	scroll.add_child(entries)
	var hunts := PackedStringArray()
	var discoveries := PackedStringArray()
	if arena != null and arena.get("hunted") is Dictionary:
		for id in arena.hunted:
			hunts.append("%s ×%d" % [hud.words.hunt_name(id), arena.hunted[id]])
		discoveries = PackedStringArray(arena.first_acquisitions.values())
	_result_section(entries, "ui.day_clock.hunted", hunts)
	var collected := PackedStringArray()
	for item: Dictionary in hud.materials:
		collected.append("%s ×%d" % [item.name, item.count])
	_result_section(entries, "ui.result.materials_earned", collected)
	_result_section(entries, "ui.day_clock.discoveries", discoveries)
	if not hud.save_failed and arena != null and arena.get("profile") != null:
		var suggestions := ResultVillage.suggestions(arena.profile, hud.words)
		var heading := Label.new()
		heading.text = t("ui.result.village.title")
		heading.add_theme_font_override("font", SERIF)
		heading.add_theme_color_override("font_color", Chronicle.FADED_INK)
		entries.add_child(heading)
		for index in suggestions.size():
			var suggestion := Label.new()
			suggestion.name = "Suggestion%d" % (index + 1)
			suggestion.text = KoreanWrap.keep_words(suggestions[index])
			suggestion.autowrap_mode = TextServer.AUTOWRAP_WORD
			suggestion.max_lines_visible = 2
			suggestion.add_theme_color_override("font_color", Chronicle.INK)
			entries.add_child(suggestion)
	if hud.save_failed:
		label(sheet, Rect2(54, 432, 542, 28), t("ui.village.save_error"), 16, Color("#822f24"), false, HORIZONTAL_ALIGNMENT_CENTER)
	var close := button(sheet, Rect2(105, 478, 440, 48), t("ui.day_clock.restart"), hud._activate.bind(0), true)
	close.name = "RestartRun"
	close.grab_focus()
	_drop_result()


func _result_section(parent: VBoxContainer, key: String, values: PackedStringArray) -> void:
	var heading := Label.new()
	heading.text = t(key)
	heading.add_theme_font_override("font", SERIF)
	heading.add_theme_color_override("font_color", Chronicle.FADED_INK)
	parent.add_child(heading)
	var detail := Label.new()
	detail.text = KoreanWrap.keep_words("  ·  ".join(values) if not values.is_empty() else t("ui.day_clock.none"))
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD
	detail.add_theme_color_override("font_color", Chronicle.INK)
	parent.add_child(detail)


func _drop_result() -> void:
	var shade := get_child(0) as ColorRect
	shade.color.a = 0.0
	sheet.pivot_offset = Vector2(sheet.size.x / 2.0, 0.0)
	sheet.scale = Vector2(0.9, 0.9)
	sheet.modulate.a = 0.0
	fx = create_tween().set_parallel(true)
	fx.tween_property(shade, "color:a", SHADE.a, 0.2)
	fx.tween_property(sheet, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	fx.tween_property(sheet, "modulate:a", 1.0, 0.18)
	var rows := sheet.get_children()
	for i in range(3, rows.size()):
		var row := rows[i] as Control
		row.modulate.a = 0.0
		fx.tween_property(row, "modulate:a", 1.0, 0.16).set_delay(0.28 + (i - 3) * 0.045)

func pause_menu() -> void:
	begin("pause", Vector2(920, 365))
	label(sheet, Rect2(0, 0, 365, 65), t("ui.pause.title"), 39, GOLD, true)
	var resume := button(sheet, Rect2(0, 92, 320, 56), t("ui.pause.resume"), hud.resume_game, true)
	button(sheet, Rect2(0, 160, 320, 56), t("ui.pause.settings"), settings)
	var row_y := 92.0
	var feedback := feedback_url()
	if not feedback.is_empty():
		var opener := button(sheet,Rect2(0,row_y+136,320,56),t("ui.pause.feedback"),func(): OS.shell_open(feedback))
		opener.name = "Feedback"
	if TitleBuild.combat_arena_enabled():
		var trial := button(sheet, Rect2(0, 228 if feedback.is_empty() else 296, 320, 56),
			test_arena_title(), open_test_arena)
		trial.name = "OpenTestArena"
	panel(sheet,Rect2(430,28,490,316))
	label(sheet,Rect2(454,48,432,54),hud.stage_name,27,CREAM,true)
	var details := [t("ui.result.survival_time")+"   "+hud._clock(floori(hud.run_time)), t("ui.hud.level",{"lv":hud.rank}), t("ui.hud.kills")+"   "+str(hud.kill_count)]
	if not hud.encounter.is_empty():
		details.append(str(hud.encounter.name))
	label(sheet,Rect2(454,118,436,200),"\n".join(details),20,SAGE)
	resume.grab_focus()

func test_arena_title() -> String:
	return "Combat arena" if hud.words.locale == "en" else "전투 시험장"


func open_test_arena(menu: Control = null) -> void:
	if mode == "test_arena":
		return
	if menu == null:
		menu = get_child(0) as Control
	var previous_mode := mode
	var was_visible := visible
	var previous_focus := get_viewport().gui_get_focus_owner()
	menu.hide()
	mode = "test_arena"
	show()
	var arena := TestArena.instantiate()
	arena.language = hud.words.locale
	add_child(arena)
	arena.exit.grab_focus()
	arena.exit_requested.connect(func() -> void:
		remove_child(arena)
		arena.queue_free()
		mode = previous_mode
		visible = was_visible
		menu.show()
		if is_instance_valid(previous_focus):
			previous_focus.grab_focus()
	, CONNECT_ONE_SHOT)


# The pause menu's feedback button opens a web form or a Telegram share link
# with the build and the current run prefilled. An empty form_url hides it.
func feedback_url(data: Variant = null) -> String:
	if data == null:
		var file := FileAccess.open("res://data/feedback.json", FileAccess.READ)
		if file == null:
			return ""
		data = JSON.parse_string(file.get_as_text())
	if not data is Dictionary or str(data.get("form_url", "")).is_empty():
		return ""
	var url := str(data.form_url)
	var fields: Dictionary = data.get("fields", {})
	var values := {
		"build": "%s %s" % [str(data.get("build", "")), OS.get_name()],
		"where": "%s · %s · Lv%s" % [hud.stage_name, hud._clock(floori(hud.run_time)), hud.rank],
	}
	values["text"] = str(data.get("text_format", "{build} · {where}")).format(values)
	var query := PackedStringArray()
	for key in values:
		var entry := str(fields.get(key, ""))
		if not entry.is_empty():
			query.append("%s=%s" % [entry, str(values[key]).strip_edges().uri_encode()])
	if not query.is_empty():
		url += ("&" if url.contains("?") else "?") + "&".join(query)
	return url

func settings() -> void:
	begin("settings", Vector2(480, 650))
	panel(sheet, Rect2(0, 0, 480, 650))
	label(sheet,Rect2(24,18,426,55),t("ui.pause.settings"),31,GOLD,true)
	var first: HSlider
	for i in 2:
		var bus := "music" if i == 0 else "sfx"
		label(sheet,Rect2(24,75+i*49,120,42),t("ui.r4."+bus),18,CREAM)
		var slider := HSlider.new()
		sheet.add_child(slider)
		rect(slider,Rect2(163,81+i*49,278,35))
		slider.step = 0.01
		slider.min_value = 0.0
		slider.max_value = 1.0
		var game = hud.game()
		if game and "audio" in game:
			slider.value = game.audio.get_volume(bus)
			slider.value_changed.connect(func(value): game.audio.set_volume(bus,value))
		if i == 0:
			first = slider
	var arena = hud.game()
	if arena and arena.has_method("toggle_character_models"):
		var slots := preload("res://art/asset_slots.gd")
		var model_button := button(sheet, Rect2(24, 175, 432, 44), t("ui.r4.models_original" if slots.procedural_models else "ui.r4.models_cc0"), func():
			arena.toggle_character_models()
		)
		model_button.pressed.connect(func():
			model_button.text = t("ui.r4.models_original" if slots.procedural_models else "ui.r4.models_cc0")
		)
	if arena and arena.get("profile") != null:
		var difficulty := button(sheet, Rect2(24, 225, 432, 44), _difficulty_label(arena), func():
			var saved: String = arena.profile.difficulty_preference("normal")
			if arena.profile.remember_difficulty("easy" if saved == "normal" else "normal"):
				settings()
			else:
				_settings_error()
		)
		difficulty.name = "DifficultyPreference"
		_camera_option(arena)
		_impact_option(arena, "damage_numbers_enabled", 329)
		_impact_option(arena, "screen_shake_enabled", 377)
		_impact_option(arena, "reduced_hitstop", 425)
		if arena.form_progression:
			_auto_spend_option(arena)
	button(sheet, Rect2(24, 582, 432, 50), t("ui.village.back_btn"), pause_menu)
	first.grab_focus()


func _auto_spend_option(arena) -> void:
	var option := CheckButton.new()
	option.name = "AutoSkillPoints"
	option.text = t("ui.level_up.hunt_auto")
	option.add_theme_font_override("font", SANS)
	option.button_pressed = arena.form_controls.auto_spend
	sheet.add_child(option)
	rect(option, Rect2(24, 473, 432, 44))
	option.toggled.connect(func(enabled: bool):
		if not arena.form_controls.set_auto_spend(enabled):
			option.set_pressed_no_signal(arena.form_controls.auto_spend)
			_settings_error()
	)


func _impact_option(arena, key: String, y: float) -> void:
	var option := CheckButton.new()
	option.name = key
	option.text = t("ui.pause." + key)
	option.add_theme_font_override("font", SANS)
	option.button_pressed = arena.profile.data[key]
	sheet.add_child(option)
	rect(option, Rect2(24, y, 432, 44))
	option.toggled.connect(func(enabled: bool):
		if arena.profile.set_impact_option(key, enabled):
			arena.apply_impact_options()
		else:
			option.set_pressed_no_signal(arena.profile.data[key])
			_settings_error()
	)


func _settings_error() -> void:
	if sheet.has_node("SaveError"):
		return
	var error := label(sheet, Rect2(24, 527, 432, 38), t("ui.village.save_error"), 15, GOLD)
	error.name = "SaveError"

func _difficulty_label(arena) -> String:
	var saved: String = arena.profile.difficulty_preference("normal")
	return t("ui.day_clock.next_difficulty", {"difficulty": t("ui.start.tiers." + saved + ".name")})


func _camera_option(arena) -> void:
	var caption := t("ui.day_clock.zoom")
	label(sheet, Rect2(24, 275, 138, 44), caption, 18, CREAM)
	var slider := HSlider.new()
	slider.name = "CameraDistance"
	slider.accessibility_name = caption
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.01
	slider.value = arena.profile.data.camera_distance
	slider.scrollable = false
	Chronicle.style_distance_slider(slider)
	sheet.add_child(slider)
	rect(slider, Rect2(165, 275, 276, 44))
	var dragging := [false]
	slider.drag_started.connect(func(): dragging[0] = true)
	slider.drag_ended.connect(func(changed: bool):
		dragging[0] = false
		if changed:
			_save_camera_option(arena, slider)
	)
	slider.value_changed.connect(func(_value: float):
		if not dragging[0]:
			_save_camera_option(arena, slider)
	)


func _save_camera_option(arena, slider: HSlider) -> void:
	if is_equal_approx(slider.value, arena.profile.data.camera_distance):
		return
	if not arena.save_camera_distance(slider.value):
		slider.set_value_no_signal(arena.profile.data.camera_distance)
		_settings_error()

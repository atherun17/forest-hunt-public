extends RefCounted

const Slice := preload("res://mb/mb_c17_loadout.gd")
const Portrait := preload("res://dialogue_portrait.gd")
const KoreanWrap := preload("res://ui/korean_wrap.gd")
const Dialogue := preload("res://village_dialogue.gd")
const DOZING_SHADER := preload("res://ui/dozing.gdshader")
const Chronicle := preload("res://ui/chronicle_skin.gd")

const PINE := Color("#203b38")
const CREAM := Color("#fff4d8")
const GOLD := Color("#efc576")
const MUTED := Color("#d3c6b2")
const ENOUGH := Color("#88c9ab")
const SHORT := Color("#e05252")
const PAPER_ENOUGH := Color("#375a3b")
const PAPER_SHORT := Color("#822f24")

var h
var page: Control
var inner_w: float
var floor_y: float
var rows: VBoxContainer
var detail: VBoxContainer
var selected_button: Button
var primary: Button
var greeting_height := 0.0

static func sections(place: String) -> Array:
	match place:
		"forge": return ["forge", "codex"]
		"hearth": return ["hearth", "pity", "facilities", "codex"]
		_: return [place]

func build(host) -> void:
	h = host
	page = h._page
	# Keep the drawer controller alive for its button callbacks.
	page.set_meta("drawer_controller", self)
	inner_w = h.size.x - 48.0
	floor_y = h.size.y - 80.0
	if h.reading_dialogue and h.dialogue.scene.has("still"):
		_scene_still(h.dialogue)
		_frame(Rect2(8, 4, h.size.x - 16, 54), Chronicle.wood())
	else:
		_frame(Rect2(Vector2.ZERO, h.size), Chronicle.wood())
	var place := str(h.visited_place)
	var guild := place == "guild"
	var close_width := 92.0 if guild else 70.0
	var title: String = h._name("places", place)
	if h.reading_dialogue:
		if h.dialogue.replay:
			title = h._t("ui.dialogue.replay_title", {"title": h.dialogue.scene.name})
		elif not h.dialogue.id.begins_with("town_"):
			title = h.dialogue.scene.name
	elif h.chronicle_open:
		title = h._t("ui.dialogue.chronicle")
	var heading_width: float = h.size.x - close_width - 68.0
	_frame(Rect2(16, 9, heading_width, 40), Chronicle.heading())
	var heading: Label = h._label(page, title, Rect2(48, 9, heading_width - 64, 40), 20, CREAM, 2, true)
	heading.name = "DrawerTitle"
	var back_key := "ui.dialogue.back" if h.reading_dialogue or h.chronicle_open or h.companion_roster_open else "ui.r4.close"
	var back: Button = h._button(page, h._t(back_key), Rect2(h.size.x - close_width - 24, 12, close_width, 38), h._back)
	back.name = "CloseDrawer"
	back.focus_mode = Control.FOCUS_ALL
	if h.reading_dialogue:
		_dialogue(back)
		return
	if h.chronicle_open:
		_chronicle(back)
		return
	if place == "hearth" and h.companion_roster_open:
		_companion_roles()
		back.grab_focus()
		return
	var talk_key := "ui.day_clock.dawn_talk" if place == "hearth" and not h.dawn_dialogue.is_empty() else "port.town.touch_talk"
	var talk_width := inner_w - (184.0 if place == "forge" else 108.0)
	var cooking: bool = place == "hearth" and h.recruit_campfire and h.profile.recruit_state("lina") == "ready"
	var talk_action: Callable = h._open_recruit_dialogue.bind("lina") if cooking else h._open_dialogue
	if cooking:
		talk_key = "ui.recruit.lina.cook"
	if place == "hearth" and h.borg_ending_offer:
		talk_key = "ui.borg_ending.campfire"
		talk_action = h._open_borg_ending
	var talk: Button = h._button(page, h._t(talk_key), Rect2(24, 53, talk_width, 38 if cooking else 34), talk_action)
	talk.name = "RecruitCampfire" if cooking else "Talk"
	if place == "hearth":
		var chronicle: Button = h._button(page, h._t("ui.dialogue.chronicle"), Rect2(32 + talk_width, 53, 100, 34), h._open_chronicle)
		chronicle.name = "Chronicle"
	var greeting := Dialogue.facility_opening_line(place, h.words)
	if not greeting.is_empty() and not h.inventory_open:
		greeting_height = 54.0
		var greeting_y := talk.position.y + talk.size.y + 4.0
		_frame(Rect2(24, greeting_y, inner_w, 44), Chronicle.paper())
		h._label(page, greeting, Rect2(44, greeting_y, inner_w - 40.0, 44), 16, Chronicle.INK, 2).name = "FacilityGreeting"
	if h.inventory_open:
		var heading_y := talk.position.y + talk.size.y + 12.0
		var rows_y := heading_y + 34.0
		h._label(page, h._v("inventory"), Rect2(24, heading_y, inner_w, 28), 18, GOLD).name = "InventoryHeading"
		rows = h._scroll(page, Rect2(24, rows_y, inner_w, h.size.y - rows_y - 52.0), 8)
		for item in h.profile.catalog.get("materials", []):
			_stock_row(rows, h._name("materials", str(item.id)), str(h._held(str(item.id))), MUTED, str(item.id))
		for key in h.profile.data.get("consumables", {}):
			_stock_row(rows, h._name("market", key), str(h.profile.stock(key)), MUTED)
		back.grab_focus()
		return
	var bag_y := 88.0 + greeting_height
	var bag: Button = h._button(page, h._t("ui.r4.pouch"), Rect2(h.size.x - close_width - 24, bag_y, close_width, 35), h._toggle_inventory)
	bag.add_theme_font_size_override("font_size", 14)
	_wallet(bag_y + 1.0, close_width)
	if guild:
		var has_notice: bool = not h._notice_key.is_empty() and Time.get_ticks_msec() < h._notice_until
		var top := 137.0 + greeting_height
		var setup: VBoxContainer = h._scroll(page, Rect2(24, top, inner_w, floor_y - top - (33.0 if has_notice else 0.0)), 6)
		var entries := setup.get_parent() as ScrollContainer
		entries.follow_focus = true
		entries.name = "Entries"
		h._build_guild_setup(setup)
		if has_notice:
			h._label(page, h._v(h._notice_key), Rect2(24, floor_y - 36, inner_w, 30), 16, GOLD)
		var chosen := setup.find_child(h.guild_focus_name, true, false) as Button
		if chosen != null and not chosen.disabled:
			chosen.grab_focus()
		else:
			back.grab_focus()
		return
	if place == "forge":
		_borg_forge_button(talk_width)
	if place == "hearth" and not h.run_companions.is_empty():
		var roster: Button = h._button(page, h._t("ui.companion_event.roster"), Rect2(24, floor_y, inner_w, 38), h._toggle_companion_roster)
		roster.name = "CompanionRoster"
	_tabs(place)
	rows = h._scroll(page, Rect2(24, 179 + greeting_height, inner_w, 202 - greeting_height), 4)
	rows.get_parent().follow_focus = true
	rows.get_parent().name = "Entries"
	_entries()
	_frame(Rect2(16, 388, h.size.x - 32.0, maxf(150, floor_y - 419)), Chronicle.paper())
	detail = h._scroll(page, Rect2(38, 407, inner_w - 28.0, maxf(113, floor_y - 453)), 5, true)
	detail.get_parent().name = "Details"
	_details()
	if not h._notice_key.is_empty() and Time.get_ticks_msec() < h._notice_until:
		var caption: String = h._t(h._notice_key) if ("." in h._notice_key) else h._v(h._notice_key)
		if h._notice_key == "port.prepared" and h.selected_kind == "meals":
			caption = h._t("ui.r4.saved_meal", {"name":h._name("meals", h.selected_id)})
		h._label(page, caption, Rect2(24, floor_y - 38, inner_w, 32), 18, GOLD)
	if selected_button != null:
		selected_button.grab_focus()
		if primary != null and not primary.disabled:
			selected_button.focus_neighbor_right = selected_button.get_path_to(primary)
			primary.focus_neighbor_left = primary.get_path_to(selected_button)
	elif primary != null and not primary.disabled:
		primary.grab_focus()
	else:
		back.grab_focus()


func _frame(rect: Rect2, style: StyleBox) -> void:
	var panel := Panel.new()
	panel.position = rect.position
	panel.size = rect.size
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", style)
	page.add_child(panel)


func _companion_roles() -> void:
	_frame(Rect2(16, 64, h.size.x - 32, floor_y - 48), Chronicle.wood())
	var entries: VBoxContainer = h._scroll(page, Rect2(24, 80, inner_w, floor_y - 90), 12)
	var data := preload("res://companion_squad.gd").DATA
	for id: String in h.run_companions:
		var row: Dictionary = data[id].data
		h._paragraph(entries, row.name_en if h.words.locale == "en" else row.name_ko, 19, CREAM)
		h._paragraph(entries, h._t("ui.companion_event.current_role", {"role": h._t("ui.companion_event." + h.run_companions[id])}), 16, GOLD)
		for stance: String in ["side", "hearth"]:
			var button: Button = h._button(entries, h._t("ui.companion_event." + stance), Rect2(0, 0, 200, 42),
				h.companion_role_requested.emit.bind(id, stance), h.run_companions[id] == stance)
			button.name = "Role_" + id + "_" + stance
			button.disabled = h.run_companions[id] == stance
	h._button(page, h._t("ui.dialogue.back"), Rect2(24, floor_y, inner_w, 38), h._toggle_companion_roster)


func _borg_forge_button(talk_width: float) -> void:
	var english: bool = h.words.locale == "en"
	var title := "Combat stock & blueprints" if english else "전투용품 · 도안"
	h._button(page, title, Rect2(32 + talk_width, 53, 176, 34), _borg_forge)


func _borg_forge() -> void:
	var english: bool = h.words.locale == "en"
	var cover: Panel = h._panel(page, Rect2(16, 115 + greeting_height, inner_w + 16, floor_y - 58 - greeting_height), PINE, GOLD, 5)
	cover.name = "BorgBlueprints"
	cover.mouse_filter = Control.MOUSE_FILTER_STOP
	var entries: VBoxContainer = h._scroll(cover, Rect2(10, 8, inner_w - 8, floor_y - 109 - greeting_height), 8)
	if not h.borg_shop.is_empty():
		h._paragraph(entries, h._t("ui.artifacts.gold", {"gold": h.borg_shop_gold}), 18, GOLD)
		for id: String in h.borg_shop:
			var price := int(h.borg_shop[id])
			var button: Button = h._button(entries, "%s   %d G" % [Slice.label(id, english), price],
				Rect2(0, 0, 200, 38), h.borg_item_requested.emit.bind(id))
			button.disabled = price > h.borg_shop_gold
	var blueprints: Array = []
	var blocked: Array = []
	for blueprint: String in Slice.DATA.data.pool.blueprints:
		var recipe: Dictionary = Slice.DATA.data.pool.blueprints[blueprint]
		var ready: bool = not h.profile.data.borg_blueprints.has(blueprint)
		for material: String in recipe.cost:
			ready = ready and h._held(material) >= int(recipe.cost[material])
		if ready:
			blueprints.append(blueprint)
		else:
			blocked.append(blueprint)
	for blueprint: String in blueprints + blocked:
		var row: Dictionary = Slice.DATA.data.pool.blueprints[blueprint]
		var names: PackedStringArray = []
		for id: String in row.unlocks:
			names.append(Slice.label(id, english))
		var costs: PackedStringArray = []
		var affordable := true
		for material: String in row.cost:
			var held: int = h._held(material)
			var needed := int(row.cost[material])
			costs.append("%s %d/%d" % [h._name("materials", material), held, needed])
			affordable = affordable and held >= needed
		h._paragraph(entries, " · ".join(names), 16, CREAM)
		var owned: bool = h.profile.data.borg_blueprints.has(blueprint)
		var button: Button = h._button(entries, ("Unlocked" if english else "해금 완료") if owned else " · ".join(costs),
			Rect2(0, 0, 200, 38), _unlock_borg_blueprint.bind(blueprint, cover))
		button.disabled = owned or not affordable
		if not owned:
			for material: String in row.cost:
				if h._held(material) < int(row.cost[material]):
					h._paragraph(entries, h.material_source(material), 14, CREAM)
	h._button(cover, "Back" if english else "돌아가기", Rect2(10, floor_y - 96 - greeting_height, 110, 32), cover.queue_free)


func _unlock_borg_blueprint(id: String, cover: Panel) -> void:
	if h.profile.unlock_borg_blueprint(id):
		cover.hide()
		cover.queue_free()
		_borg_forge()
	else:
		h.report_save_error()


func _scene_still(dialogue: Dialogue) -> void:
	var left := maxf(0.0, h.global_position.x - h.drawer_safe_left)
	var area := Vector2(left + h.size.x, h.size.y)
	var backdrop := ColorRect.new()
	backdrop.color = Color("#171310")
	backdrop.position.x = -left
	backdrop.size = area
	backdrop.clip_contents = true
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_child(backdrop)
	var still := TextureRect.new()
	still.name = "CampfireStill"
	still.texture = dialogue.scene.still
	still.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	var source := still.texture.get_size()
	still.size = source * minf(area.x / source.x, area.y / source.y)
	still.position = Vector2((area.x - still.size.x) * 0.5, 0)
	still.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(still)
	if dialogue.id == Dialogue.DOZING:
		still.size *= 1.72
		still.position = area * Vector2(0.50, 0.48) - still.size * Vector2(0.57, 0.42)
	elif dialogue.current().get("crowd_reveal", false):
		still.pivot_offset = still.size * Vector2(0.47, 0.45)
		still.scale = Vector2(1.32, 1.32)
		var reveal := still.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		reveal.tween_property(still, "scale", Vector2.ONE, 0.86).set_trans(Tween.TRANS_SINE)
	var falloff := Gradient.new()
	falloff.colors = PackedColorArray([Color("#ffd78396"), Color("#ffe9a325"), Color("#ffe9a300")])
	falloff.offsets = PackedFloat32Array([0.0, 0.42, 1.0])
	var radiance := GradientTexture2D.new()
	radiance.gradient = falloff
	radiance.fill = GradientTexture2D.FILL_RADIAL
	radiance.fill_from = Vector2(0.5, 0.5)
	radiance.fill_to = Vector2(1.0, 0.5)
	var light := TextureRect.new()
	light.name = "CampfireLight"
	light.texture = radiance
	light.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	light.size = still.size * Vector2(0.23, 0.35)
	light.position = still.size * Vector2(0.598, 0.197) - light.size * 0.5
	light.mouse_filter = Control.MOUSE_FILTER_IGNORE
	still.add_child(light)
	var steady := dialogue.wardstone_steady()
	var brightening: bool = dialogue.current().get("wardstone_steady", false)
	light.modulate.a = 1.0 if steady and not brightening else 0.06
	if brightening:
		var glow := light.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		glow.tween_property(light, "modulate:a", 1.0, 1.4).set_trans(Tween.TRANS_SINE)
	if dialogue.id == Dialogue.DOZING:
		var lids := ColorRect.new()
		lids.mouse_filter = Control.MOUSE_FILTER_IGNORE
		backdrop.add_child(lids)
		lids.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var shading := ShaderMaterial.new()
		shading.shader = DOZING_SHADER
		lids.material = shading
		var slumber := lids.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		slumber.set_trans(Tween.TRANS_SINE)
		var closed := 0.11 if dialogue.is_last() else 0.60
		slumber.tween_method(func(opening: float) -> void: shading.set_shader_parameter("opening", opening), 0.85, closed, 1.05)
		if not dialogue.is_last():
			slumber.tween_method(func(opening: float) -> void: shading.set_shader_parameter("opening", opening), closed, 0.85, 0.65)


func _dialogue(back: Button) -> void:
	var dialogue: Dialogue = h.dialogue
	var beat := dialogue.current()
	var speaker := "yejun" if dialogue.awaiting_choice() else str(beat.get("speaker", ""))
	var area := Rect2(Vector2.ZERO, Vector2(maxf(0.0, h.global_position.x - h.drawer_safe_left), h.size.y))
	area.position.x = -area.size.x
	var has_still := dialogue.scene.has("still")
	if not has_still:
		var backdrop := ColorRect.new()
		backdrop.name = "DialogueBackdrop"
		backdrop.color = Color(0.06, 0.11, 0.12, 0.56)
		backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
		backdrop.position = area.position
		backdrop.size = area.size
		page.add_child(backdrop)
	var panel_x := 16.0
	var panel_w: float = h.size.x - 32.0
	var dialogue_y := 100.0
	if has_still:
		panel_w = minf(490.0, (area.size.x + h.size.x) * 0.45)
		panel_x = area.position.x + 24.0
		dialogue_y = h.size.y - 190.0
	if speaker in Portrait.SPEAKERS and not has_still:
		var portrait := Portrait.new()
		page.add_child(portrait)
		portrait.show_speaker(speaker, str(beat.get("expression", "base")), area)
		dialogue_y = maxf(dialogue_y, portrait.position.y + portrait.size.y * 0.28 - 15.0)
	var panel_y := maxf(62.0, dialogue_y - (12.0 if has_still else 24.0))
	var panel_height := 129.0 if has_still else minf(floor_y - panel_y - 12.0, 420.0 if dialogue.awaiting_choice() else 274.0)
	var button_y := panel_y + panel_height + (5.0 if has_still else 12.0)
	_frame(Rect2(panel_x, panel_y, panel_w, panel_height), Chronicle.paper())
	var text_bottom := 8.0 if has_still else 18.0
	var lines: VBoxContainer = h._scroll(page, Rect2(panel_x + 22, dialogue_y, panel_w - 44, panel_y + panel_height - dialogue_y - text_bottom), 4 if has_still else 12)
	lines.get_parent().follow_focus = true
	var focus := back
	if dialogue.awaiting_choice():
		_dialogue_speaker(lines, Dialogue.speaker_name(speaker, h.words))
		for index in dialogue.scene.choice.size():
			var option: Dictionary = dialogue.scene.choice[index]
			var button: Button = h._button(lines, KoreanWrap.keep_words(str(option.line)), Rect2(0, 0, 0, 72), h._choose_dialogue.bind(index))
			button.name = "DialogueChoice%d" % index
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.autowrap_mode = TextServer.AUTOWRAP_WORD
			if index == 0:
				focus = button
	else:
		if dialogue.id == "after_borg" and not dialogue.replay and beat == dialogue.scene.beats[0]:
			h._paragraph(lines, h._t("ui.day_clock.first_hunt_talk", {"target": h.words.hunt_name("borg")}), 16, Chronicle.FADED_INK)
		var speaker_label := Dialogue.speaker_name(speaker, h.words) if not beat.has("speaker_name") else str(beat.speaker_name)
		if not speaker_label.is_empty():
			_dialogue_speaker(lines, speaker_label)
		h._paragraph(lines, str(beat.get("line", beat.get("caption", ""))), 20, Chronicle.INK).name = "DialogueLine"
		var next_key := "finish" if dialogue.is_last() else "next"
		focus = _action(h._t("ui.dialogue." + next_key), h._advance_dialogue, false, 1, 2)
		focus.name = "DialogueNext"
		focus.position.y = button_y
		if has_still:
			focus.position.x = panel_x + panel_w * 0.5 + 5.0
			focus.size.x = panel_w * 0.5 - 5.0
			focus.size.y = 48.0
	if not dialogue.replay:
		var skip_rect := Rect2(24, button_y, (inner_w - 6) / 2, 56)
		if has_still:
			skip_rect = Rect2(panel_x, button_y, panel_w * 0.5 - 5.0, 48.0)
		var skip: Button = h._button(page, h._t("ui.dialogue.skip"), skip_rect, h._finish_dialogue)
		skip.name = "DialogueSkip"
	if h._notice_key == "save_error" and Time.get_ticks_msec() < h._notice_until:
		h._paragraph(lines, h._v("save_error"), 16, PAPER_SHORT)
	focus.grab_focus()


func _dialogue_speaker(lines: VBoxContainer, speaker: String) -> void:
	var nameplate: Label = h._paragraph(lines, speaker, 23, Chronicle.INK)
	nameplate.add_theme_font_override("font", Chronicle.Serif)
	nameplate.name = "DialogueSpeaker"
	lines.add_child(Chronicle.divider(true))


func _chronicle(back: Button) -> void:
	var entries: VBoxContainer = h._scroll(page, Rect2(24, 76, inner_w, floor_y - 76.0), 8)
	entries.get_parent().follow_focus = true
	var focus := back
	for id: String in h.profile.data.dialogue_history:
		var scene := Dialogue.find_scene(id, h.words)
		if scene.is_empty():
			continue
		var button: Button = h._button(entries, scene.name, Rect2(0, 0, 100, 40), h._replay_dialogue.bind(id))
		button.name = "Replay_" + id
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.clip_text = true
		button.custom_minimum_size.y = 52
		if focus == back or id == h.chronicle_focus:
			focus = button
	if focus == back:
		h._paragraph(entries, h._t("ui.dialogue.empty"), 18, MUTED).name = "ChronicleEmpty"
	focus.grab_focus()


func _wallet(y: float, reserved_width: float) -> void:
	var line: HBoxContainer = HBoxContainer.new()
	line.position = Vector2(24, y)
	line.size = Vector2(inner_w - reserved_width - 6, 32)
	line.add_theme_constant_override("separation", 12)
	page.add_child(line)
	var quote: Dictionary = {}
	if h.selected_kind == "meals":
		quote = h.profile.service_quote("cook", h.selected_id)
	elif h.selected_kind in ["blueprints", "weapons", "armors", "facilities", "pity"]:
		quote = h.profile.quote(h.selected_kind, h.selected_id)
	var cells: Array = []
	if h.selected_kind not in ["meals", "pity", "blueprints"]:
		cells.append(["gold", h._v("owned_gold", {"gold":h.profile.data.gold})])
	for key in quote.get("materials", {}):
		cells.append([key, h._name("materials", key) + " " + str(h._held(key))])
	if h.selected_kind == "market":
		cells.append([h.selected_id, h._name("market", h.selected_id) + " " + str(h.profile.stock(h.selected_id))])
	for i in mini(cells.size(), 4):
		var cell: Array = cells[i]
		var item := HBoxContainer.new()
		item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		item.add_theme_constant_override("separation", 3)
		line.add_child(item)
		h._icon(item, cell[0], Rect2(0, 0, 20, 20))
		var label := Label.new()
		label.text = cell[1]
		label.tooltip_text = label.text
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.add_theme_font_size_override("font_size", 19 if cell[0] == "gold" else 16)
		if cell[0] == "gold":
			label.custom_minimum_size.x = ceilf(Chronicle.Sans.get_string_size(
				label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x) + 4
		label.add_theme_color_override("font_color", GOLD if cell[0] == "gold" else CREAM)
		item.add_child(label)

func _tabs(place: String) -> void:
	var ids := sections(place)
	var tab_titles := {"market":"ui.r4.market", "forge":"ui.r4.gear",
		"inn":"ui.r4.cook_tab", "hearth":"ui.r4.altar",
		"facilities":"ui.village.tab_facilities", "pity":"ui.village.tab_pity", "codex":"ui.village.tab_codex"}
	var width: float = (inner_w - 6.0 * (ids.size() - 1)) / ids.size()
	for i in ids.size():
		var id := str(ids[i])
		var callback: Callable = h._visit_altar if place == "hearth" and id == "facilities" else h._select_tab.bind(id)
		h._button(page, h._t(tab_titles[id]), Rect2(24 + i * (width + 6), 129 + greeting_height, width, 40), callback, id == h.active_tab)
		if id == h.active_tab:
			h._panel(page, Rect2(24 + i * (width + 6), 166 + greeting_height, width, 3), GOLD, GOLD, 0)

func _entries() -> void:
	match str(h.active_tab):
		"forge":
			for entry in h.forge_entries():
				var hint: String = h._level_text(entry.kind, entry.id)
				if entry.ready:
					hint += " · " + h._t("ui.r4.forge_ready")
				_item(entry.kind, entry.id, hint)
		"facilities":
			for id in h.profile.recipes.get("facilities", {}):
				if h.visited_place != "hearth" or id == "rune_altar":
					_item("facilities", id, h._level_text("facilities", id))
		"pity":
			for id in h._pity_ids():
				_item("pity", id, h._v("held", {"n":h._held(id)}))
		"market", "inn":
			var kind := "market" if h.active_tab == "market" else "meals"
			for id in h.profile.services.get(kind, {}):
				var offer: Dictionary = h.profile.service_quote("cook", id) if kind == "meals" else {}
				var hint: String = h._v("held", {"n":h.profile.stock(id)}) if kind == "market" else h._pt("cook")
				if kind == "meals" and offer.get("status") == "meal_queued":
					hint = h._t("ui.r4.ready_meal")
				_item(kind, id, hint)
		"codex":
			var filters := HBoxContainer.new()
			rows.add_child(filters)
			for i in 3:
				var label: String = h._v(["group_enemies", "group_minis", "group_boss"][i])
				var btn: Button = h._button(filters, label, Rect2(0, 0, (inner_w - 24)/3, 36), h._select_filter.bind(i), h.codex_filter == i)
				btn.add_theme_font_size_override("font_size", 14)
			for entry in h._codex_entries():
				_item(entry.kind, entry.id, h._v("kills", {"n":h._kill_count(entry.id)}))
		_:
			_item("places", h.active_tab, h._pt("town.npc." + h.active_tab))

func _item(kind: String, id: String, hint: String) -> void:
	var chosen: bool = h.selected_kind == kind and h.selected_id == id
	var callback: Callable = h._select_item.bind(kind, id)
	var btn: Button = h._button(rows, "", Rect2(0, 0, inner_w - 16, 56), callback, chosen)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.accessibility_name = h._name(kind,id)
	btn.tooltip_text = btn.accessibility_name
	if chosen:
		selected_button = btn
	var box := Rect2(10, 8, 40, 40)
	if kind == "meals":
		h._icon(btn, id, box, "cooking", "inn")
	else:
		h._icon(btn, str(Slice.DATA.data.pool.blueprints[id].cost.keys()[0]) if kind == "blueprints" else ("guild" if kind == "stages" else id), box)
	h._label(btn, h._name(kind,id), Rect2(62, 3, inner_w - 98, 27), 16, CREAM)
	h._label(btn, hint, Rect2(62, 29, inner_w - 110, 25), 18, GOLD if chosen else MUTED)

func _stock_row(column: VBoxContainer, title: String, value: String, color: Color, material_id := "") -> void:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = 32
	column.add_child(row)
	if not material_id.is_empty():
		h._icon(row, material_id, Rect2(0, 0, 28, 28))
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", 18)
	label.add_theme_color_override("font_color", Chronicle.INK if column == detail else CREAM)
	row.add_child(label)
	var count := Label.new()
	count.text = value
	count.add_theme_font_size_override("font_size", 20)
	count.custom_minimum_size.x = 64
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	count.add_theme_color_override("font_color", color)
	row.add_child(count)

func _costs(quote: Dictionary) -> void:
	var gold := int(quote.get("cost", 0))
	if gold > 0 and h.selected_kind != "pity":
		var base := int(quote.get("base", gold))
		var numbers: String = h._v("gold_price", {"cost":gold}) if base == gold else h._v("discount_price", {"base":base,"cost":gold})
		h._paragraph(detail, numbers, 18, PAPER_ENOUGH if h.profile.data.gold >= gold else PAPER_SHORT)
	if not quote.get("materials", {}).is_empty():
		h._paragraph(detail, h._t("ui.r4.costs"), 18, Chronicle.FADED_INK)
	for id in quote.get("materials", {}):
		var have: int = h._held(id)
		var need: int = int(quote.materials[id])
		var value: String = h.ingredient_amount(id, have, need)
		_stock_row(detail, h._name("materials", id), value, PAPER_ENOUGH if have >= need else PAPER_SHORT, id)
		if h.active_tab == "forge" and have < need:
			h._paragraph(detail, h.material_source(id), 15, Chronicle.INK)

func _action(title: String, handler: Callable, disabled: bool = false, index: int = 0, total: int = 1, tint := Color("#a0ada4")) -> Button:
	var width := (inner_w - (total - 1)*6.0) / total
	var action: Button = h._button(page, title, Rect2(24 + (width + 6)*index, floor_y, width, 56), handler, false, true)
	action.add_theme_font_size_override("font_size", 20 if total == 1 else 16)
	action.add_theme_color_override("font_disabled_color", tint)
	action.disabled = disabled
	if index == 0:
		primary = action
		action.name = "MainAction"
	return action

func _offer(quote: Dictionary, label: String, handler: Callable, index: int = 0, total: int = 1) -> void:
	var status := str(quote.get("status", "invalid"))
	var tint := MUTED
	match status:
		"ok": pass
		"insufficient_gold":
			label = h._t("ui.r4.short_gold", {"n":int(quote.get("cost", 0)) - int(h.profile.data.gold)})
			tint = SHORT
		"insufficient_materials":
			label = h._v("insufficient_materials")
			for id in quote.get("materials", {}):
				var deficit: int = int(quote.materials[id]) - h._held(id)
				if deficit > 0:
					label = h._t("ui.r4.short_item", {"n":deficit, "name":h._name("materials", id)})
					break
			tint = SHORT
		"meal_queued", "ready_done":
			label = h._t("ui.r4.ready_meal") if status == "meal_queued" else h._pt(status)
			tint = ENOUGH
		"locked_pity", "locked_facility", "max_level":
			label = h._t("ui.result.village.blueprint_owned") if h.selected_kind == "blueprints" and status == "max_level" else h._status_text(quote)
			tint = GOLD if status == "max_level" else MUTED
		_:
			label = h._service_status(quote)
	_action(label, handler, status != "ok", index, total, tint)

func _details() -> void:
	var kind := str(h.selected_kind)
	var id := str(h.selected_id)
	if id.is_empty():
		return
	h._paragraph(detail, h._name(kind, id), 22, Chronicle.INK).add_theme_font_override("font", Chronicle.Serif)
	if h.active_tab == "codex":
		h._paragraph(detail, h._t(h._locale_path(kind,id) + ".codex_desc"), 16, Chronicle.INK)
		for drop in h._drops_for(kind,id):
			_stock_row(detail, h._name("materials", drop.id), str(drop.amount), Chronicle.FADED_INK, str(drop.id))
		_action(h._v("back_btn"), h._back)
	elif kind == "places":
		h._paragraph(detail,h._pt("places." + id + ".role"), 16, Chronicle.INK)
		if id == "hearth":
			h._paragraph(detail,h._pt("respawn"), 18, Chronicle.INK)
			_action(h._pt("pity"), h._select_tab.bind("pity"))
		else:
			_action(h._pt("codex"), h._select_tab.bind("codex"))
	elif kind == "market":
		var item: Dictionary = h.profile.services.market[id]
		h._paragraph(detail, h._t(h._locale_path(kind,id) + ".desc"),16,Chronicle.INK)
		var actions := ["market_buy", "market_sell"]
		if item.kind == "consumable":
			actions.append("ready")
		for i in actions.size():
			var action := str(actions[i])
			var offer: Dictionary = h.profile.service_quote(action,id)
			var label: String = h._pt("ready") if action == "ready" else h._pt("buy" if i == 0 else "sell", {"cost":offer.cost})
			_offer(offer, label, h._service_action.bind(action,id), i, actions.size())
	elif kind == "meals":
		var offer: Dictionary = h.profile.service_quote("cook", id)
		h._paragraph(detail, h._pt("meals." + id + ".desc"),16,Chronicle.INK)
		_costs(offer)
		_offer(offer, h._pt("cook"), h._service_action.bind("cook",id))
	else:
		var offer: Dictionary = h.profile.quote(kind,id)
		# In the small in-world drawer the hunt clue must appear above the fold.
		var missing := false
		if h.active_tab == "forge":
			for material in offer.get("materials", {}):
				missing = missing or h._held(material) < int(offer.materials[material])
		if missing:
			_costs(offer)
		if kind == "blueprints":
			var names := PackedStringArray()
			for unlock: String in Slice.DATA.data.pool.blueprints[id].unlocks:
				names.append(Slice.label(unlock, h.words.locale == "en"))
			h._paragraph(detail, ", ".join(names), 16, Chronicle.INK)
		elif kind != "pity":
			var lv: int = h.profile.level_of(kind,id)
			h._paragraph(detail,h._level_text(kind,id),18,Chronicle.FADED_INK)
			if offer.get("status") != "max_level":
				h._paragraph(detail, h._v("next_effect") + "  " + h._effect_text(kind,id,lv+1),18,Chronicle.INK)
		else:
			h._paragraph(detail,h._v("pity_desc"),16,Chronicle.INK)
		if not missing:
			_costs(offer)
		var caption: String = h._v("exchange_btn", {"cost":offer.get("materials", {}).get(h.profile.exchange_currency,0)}) if kind == "pity" else (h._t("ui.result.village.blueprint_unlock") if kind == "blueprints" else h._v("craft_btn" if kind == "armors" else "upgrade_btn"))
		_offer(offer, caption, h._purchase.bind(kind,id))

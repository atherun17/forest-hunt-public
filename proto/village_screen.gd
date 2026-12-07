extends Control
## Native 1280 x 720 village hub. Transactions and persistence belong to the profile.
## All prose is resolved through the supplied locale helper; source IDs stay canonical.
signal back_to_result
signal visit_closed
signal borg_item_requested(id: String)
signal equipment_committed
signal hunt_preference_committed
signal recruitment_committed
signal companion_role_requested(id: String, stance: String)
signal borg_ending_ready

const DRAWER = preload("res://facility_drawer.gd")
const Chronicle := preload("res://ui/chronicle_skin.gd")
const KoreanWrap := preload("res://ui/korean_wrap.gd")
const Dialogue := preload("res://village_dialogue.gd")
const Profile := preload("res://village_profile.gd")
const SafeArea = preload("res://safe_area.gd")
const SANS = preload("res://art/sans.ttf")
const SERIF = preload("res://art/serif.ttf")
const STAMP = preload("res://art/village_icon.gd")
const COLLECTION_ICONS := "res://art/collection_icons"
const CREAM = Color("#f6ecd3")
const INK = Color("#293f36")
const MUTED = Color("#b5c6b5")
const GOLD = Color("#e4bc73")
const SAGE = Color("#acd2a0")
const RED = Color("#b44b42")
const TABS = Profile.FACILITIES
const MAIN_RECT = Rect2(264, 80, 660, 552)
const DETAIL_RECT = Rect2(944, 80, 312, 440)
const DEPART_RECT = Rect2(944, 536, 312, 96)

var visited_place := ""
var borg_shop: Dictionary = {}
var borg_shop_gold := 0
var dialogue: Dialogue
var reading_dialogue: bool:
	get: return dialogue != null
var drawer_safe_left := 0.0
var chronicle_open := false
var chronicle_focus := ""
var dawn_dialogue := ""
var recruit_campfire := false
var run_companions: Dictionary = {}
var companion_roster_open := false
var borg_ending_offer := false
var _playing_borg_ending := false
var npc_idle_cursor: Dictionary = {}
var recommend_easy := false
var can_return_to_result := true
var purchase_sound := AudioStreamPlayer.new()
var profile
var words
var active_tab: String = "hearth"
var active_place: String = "hearth"
var selected_difficulty: String = "normal"
var selected_kind: String = "weapons"
var selected_id: String = ""
var codex_filter: int = 0
var tutorial_step: int = -1
var inventory_open: bool = false
var _page: Control
var _modal: Control
var _tutorial_next: Button
var _inventory_rect = Rect2(284, 124, 712, 476)
var _notice_key: String = ""
var _notice_until: int = 0
var guild_focus_name := ""
var _flash: Panel
var _busy: bool = false
var _enemies: Dictionary = {}
var _encounters: Dictionary = {}
var _materials: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	theme = Chronicle.theme(16, true)
	purchase_sound.stream = preload("res://art/forge_chime.wav")
	purchase_sound.bus = &"UI"
	purchase_sound.volume_db = -15
	add_child(purchase_sound)
	_enemies = _read_json("res://data/enemies.json")
	_enemies.erase("_combat")
	_encounters = _read_json("res://data/encounters.json")
	_materials = _read_json("res://data/materials.json")
	SafeArea.follow(self, fit_safe_area)


func open_at(p, w, place: String) -> void:
	_open_drawer(p, w, place)


func _open_drawer(p, w, place: String) -> void:
	visited_place = place
	companion_roster_open = false
	dialogue = null
	_playing_borg_ending = false
	chronicle_open = false
	chronicle_focus = ""
	scale = Vector2.ONE
	set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	_resize_drawer()
	open(p, w, place)


# Full screen: inset by the safe area. Facility drawer: keep its right edge clear of a notch.
func fit_safe_area(pads := Vector4(-1, -1, -1, -1)) -> void:
	if visited_place.is_empty():
		SafeArea.apply_to(self, pads)
	else:
		_resize_drawer(pads)


func _resize_drawer(pads := Vector4(-1, -1, -1, -1)) -> void:
	if visited_place.is_empty():
		return
	if pads.x < 0.0:
		pads = SafeArea.insets_for(self)
	drawer_safe_left = pads.x
	var viewport_width := get_viewport_rect().size.x
	offset_left = -(480.0 if viewport_width >= 1100 else maxf(400, viewport_width * 0.44)) - pads.z
	offset_right = -pads.z
	offset_top = pads.y
	offset_bottom = -pads.w
	if visible and is_instance_valid(_page):
		refresh()


func open(p, w, arrival: String = "hearth") -> void:
	profile = p
	words = w
	selected_difficulty = profile.difficulty_preference("normal")
	guild_focus_name = "Difficulty_" + selected_difficulty
	inventory_open = false
	tutorial_step = -1 if not visited_place.is_empty() or profile.data.get("seen_village_tutorial", false) else 0
	_notice_key = ""
	visible = true
	_set_destination("hearth" if tutorial_step == 0 else (arrival if arrival in TABS else "hearth"))
	refresh()


func refresh() -> void:
	if profile == null or words == null:
		return
	if is_instance_valid(_page):
		remove_child(_page)
		_page.queue_free()
	if is_instance_valid(_modal):
		remove_child(_modal)
		_modal.queue_free()
	_modal = null
	_tutorial_next = null
	_page = Control.new()
	_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_page)
	if not visited_place.is_empty():
		_page.name = "FacilityDrawer"
		DRAWER.new().build(self)
		return
	_build_frame()
	_build_navigation()
	match active_tab:
		"market": _build_market()
		"forge": _build_forge()
		"guild": _build_guild()
		"inn": _build_inn()
		"hearth": _build_hearth()
		"facilities": _build_facilities()
		"pity": _build_pity()
		"codex": _build_codex()
	_build_detail()
	_build_footer()
	if tutorial_step >= 0:
		_build_tutorial()
	elif inventory_open:
		_build_inventory()


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _t(path: String, bindings: Dictionary = {}) -> String:
	return str(words.get_text(path, bindings))


func _v(key: String, bindings: Dictionary = {}) -> String:
	return _t("ui.village." + key, bindings)


func _name(kind: String, id: String) -> String:
	if kind == "blueprints":
		return Profile.Slice.label(str(Profile.Slice.DATA.data.pool.blueprints[id].unlocks[0]), words.locale == "en")
	return _t(_locale_path(kind, id) + ".name")


func _locale_path(kind: String, id: String) -> String:
	if kind == "pity":
		return "materials." + id
	if kind == "weapons":
		return "weapons." + str(words.weapon_key(id))
	if kind == "market":
		return "port.items." + id if profile.services.market.get(id, {}).get("kind", "") == "consumable" else "materials." + id
	if kind in ["stages", "meals", "places"]:
		return "port." + kind + "." + id
	if kind == "parts":
		return "boss.parts." + id
	if kind == "boss":
		return "boss." + id
	return kind + "." + id


func _box(bg: Color, border: Color, width: int = 1, radius: int = 10) -> StyleBoxFlat:
	var style = StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(radius)
	style.content_margin_left = 14
	style.content_margin_right = 14
	return style


func _panel(parent: Node, rect: Rect2, bg: Color, border: Color, radius: int = 10) -> Panel:
	var panel = Panel.new()
	panel.position = rect.position
	panel.size = rect.size
	panel.add_theme_stylebox_override("panel", _box(bg, border, 1, radius))
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(panel)
	return panel


func _label(parent: Node, text: String, rect: Rect2, font_size: int = 16, color: Color = CREAM, lines: int = 1, serif: bool = false) -> Label:
	var label = Label.new()
	label.text = KoreanWrap.keep_words(text)
	label.position = rect.position
	label.size = rect.size
	label.add_theme_font_override("font", SERIF if serif else SANS)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.autowrap_mode = TextServer.AUTOWRAP_WORD
	label.max_lines_visible = lines
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.tooltip_text = text
	parent.add_child(label)
	# Font and wrapping alter Label's minimum size. Apply the frame afterwards.
	label.size = rect.size
	return label


func _paragraph(parent: VBoxContainer, text: String, font_size: int = 15, color: Color = INK) -> Label:
	var label = Label.new()
	label.text = KoreanWrap.keep_words(text)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


func _button(parent: Node, text: String, rect: Rect2, callback: Callable, selected: bool = false, warm: bool = false) -> Button:
	var button = Button.new()
	button.text = text
	button.position = rect.position
	button.size = rect.size
	button.custom_minimum_size = rect.size
	button.add_theme_font_size_override("font_size", 16)
	if selected or warm:
		Chronicle.primary_action(button, true)
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.clip_text = true
	button.tooltip_text = text
	button.focus_mode = Control.FOCUS_NONE if tutorial_step >= 0 or (inventory_open and not reading_dialogue and not chronicle_open) else Control.FOCUS_ALL
	button.pressed.connect(func(): _sound("ui.click"))
	button.pressed.connect(callback)
	parent.add_child(button)
	button.size = rect.size
	return button


func _icon(parent: Node, id: String, rect: Rect2, category := "material", fallback := "") -> Control:
	if Profile.Slice.DATA.data.pool.blueprints.has(id):
		id = str(Profile.Slice.DATA.data.pool.blueprints[id].cost.keys()[0])
	var pixels := 64 if maxf(rect.size.x, rect.size.y) <= 64.0 else 128
	var path := "%s/%s/icon_%s_%s_%d.png" % [COLLECTION_ICONS, category, category, id, pixels]
	var stamp: Control
	if ResourceLoader.exists(path, "Texture2D"):
		var portrait := TextureRect.new()
		portrait.texture = load(path)
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		stamp = portrait
	else:
		var symbol := STAMP.new()
		symbol.icon_id = id if fallback.is_empty() else fallback
		stamp = symbol
	stamp.position = rect.position
	stamp.size = rect.size
	stamp.custom_minimum_size = rect.size
	stamp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(stamp)
	return stamp


func _scroll(parent: Node, rect: Rect2, gap: int = 12, on_paper := false) -> VBoxContainer:
	var scroll = ScrollContainer.new()
	scroll.position = rect.position
	scroll.size = rect.size
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	Chronicle.style_scroll(scroll, on_paper)
	parent.add_child(scroll)
	var column = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", gap)
	scroll.add_child(column)
	return column


func _section(parent: VBoxContainer, text: String, color: Color = GOLD) -> void:
	var label = _paragraph(parent, text, 20, color)
	label.add_theme_font_override("font", SERIF)
	label.custom_minimum_size.y = 26


func _grid(parent: VBoxContainer, columns: int) -> GridContainer:
	var grid = GridContainer.new()
	grid.columns = columns
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(grid)
	return grid


func _surface(parent: Node, rect: Rect2, style: StyleBox) -> Panel:
	var panel := Panel.new()
	panel.position = rect.position
	panel.size = rect.size
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	return panel


func _build_frame() -> void:
	_surface(_page, Rect2(0, 0, 1280, 720), Chronicle.wood())
	_surface(_page, Rect2(16, 6, 1248, 58), Chronicle.heading())
	_icon(_page, "facilities", Rect2(22, 12, 40, 40))
	_label(_page, _v("title"), Rect2(74, 12, 352, 40), 25, CREAM, 1, true)
	_icon(_page, "gold", Rect2(466, 18, 28, 28))
	_label(_page, _v("owned_gold", {"gold": profile.data.get("gold", 0)}), Rect2(502, 16, 205, 32), 20, GOLD)
	var wallet_ids: Array = [profile.exchange_currency]
	wallet_ids.append_array(profile.exchange_items)
	for i in mini(wallet_ids.size(), 5):
		var id = str(wallet_ids[i])
		var x = 730 + i * 104
		_icon(_page, id, Rect2(x, 17, 30, 30))
		var counter = _label(_page, str(_held(id)), Rect2(x + 36, 16, 62, 32), 18, CREAM)
		counter.mouse_filter = Control.MOUSE_FILTER_PASS
		counter.tooltip_text = _name("materials", id) + "\n" + _v("held", {"n": _held(id)})
	_surface(_page, MAIN_RECT, Chronicle.wood())
	_flash = _surface(_page, DETAIL_RECT, Chronicle.paper())
	_surface(_page, DEPART_RECT, Chronicle.wood())


func _build_navigation() -> void:
	for i in TABS.size():
		var tab = str(TABS[i])
		var selected = active_place == tab
		var button = _button(_page, "", Rect2(24, 80 + i * 84, 220, 64), _select_tab.bind(tab), selected)
		_icon(button, tab, Rect2(14, 11, 42, 42))
		_label(button, _name("places", tab), Rect2(68, 8, 140, 48), 17, GOLD if selected else CREAM, 2)
		button.tooltip_text = _name("places", tab)


func _summary() -> String:
	var counts: Dictionary = {}
	for kind in ["weapons", "armors", "facilities"]:
		var total = 0
		for id in profile.recipes.get(kind, {}):
			total += profile.level_of(kind, id)
		counts[kind] = total
	return _v("summary", counts)


# Keep catalog order within each group; only a real purchase quote can mark an item ready.
func forge_entries() -> Array:
	var ready: Array = []
	var remaining: Array = []
	for kind in ["blueprints"]:
		for id in profile.recipes.get(kind, {}):
			var entry := {"kind": kind, "id": str(id), "ready": profile.quote(kind, id).status == "ok"}
			if entry.ready:
				ready.append(entry)
			else:
				remaining.append(entry)
	return ready + remaining


# Resolve the source from actual drops, not the legacy material rarity or name.
func material_source(id: String) -> String:
	var meadow := _name("stages", "meadow")
	var material: Dictionary = _materials.get(id, {})
	var source := str(material.get("combat_source_id", material.get("source_enemy_id", "")))
	if _enemies.has(source):
		return meadow + " · " + _t("ui.r4.source_hunt", {"name": _name("enemies", source)})
	if id == "warden_hound_core":
		# Current form-progression reward in bosses.gd.
		return meadow + " · " + _t("ui.r4.source_hunt", {"name": _name("minibosses", "miniboss_briar_alpha")})
	for enemy in _encounters.get("minibosses", []):
		if enemy.get("guaranteed_drop", {}).get("item_id", "") == id:
			return meadow + " · " + _t("ui.r4.source_hunt", {"name": _name("minibosses", str(enemy.id))})
	var boss: Dictionary = _encounters.get("boss", {})
	var boss_short := _t("port.hunt_targets.borg.short")
	for part in boss.get("parts", []):
		if part.get("drop_item_id", "") == id:
			return meadow + " · " + _t("ui.r4.source_break", {"boss": boss_short, "part": _name("parts", str(part.id))})
	if boss.get("kill_reward", {}).get("item_id", "") == id:
		return meadow + " · " + _t("ui.r4.source_hunt", {"name": boss_short})
	for drop in boss.get("corpse_drops", []):
		if drop.get("item_id", "") == id:
			return meadow + " · " + _t("ui.r4.source_hunt", {"name": boss_short})
	if profile.services.market.has(id):
		return _name("places", "market")
	return _t("ui.r4.source_unknown")


func _build_forge() -> void:
	_button(_page, _pt("codex"), Rect2(592, 96, 300, 44), _select_tab.bind("codex"))
	var column = _scroll(_page, Rect2(280, 152, 628, 464), 10)
	_paragraph(column, _pt("places.forge.role"), 15, MUTED)
	var grid: GridContainer
	var previous := ""
	for entry in forge_entries():
		var group := "forge_ready" if entry.ready else "forge_other"
		if group != previous:
			_section(column, _t("ui.r4." + group))
			grid = _grid(column, 2)
			previous = group
		_item_card(grid, entry.kind, entry.id, Vector2(300, 92))


func _level_text(kind: String, id: String) -> String:
	if kind == "blueprints":
		return _t("ui.result.village.blueprint_owned" if profile.level_of(kind, id) > 0 else "ui.result.village.blueprint_locked")
	var levels: Array = profile.recipes.get(kind, {}).get(id, [])
	return _v("grade" if kind == "armors" else ("facility_level" if kind == "facilities" else "tier"), {"lv": profile.level_of(kind, id), "max": levels.size()})


func _item_card(parent: Node, kind: String, id: String, dimensions: Vector2, compact: bool = false) -> void:
	var chosen = selected_kind == kind and selected_id == id
	var button = _button(parent, "", Rect2(Vector2.ZERO, dimensions), _select_item.bind(kind, id), chosen)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.tooltip_text = _name(kind, id) + "\n" + _level_text(kind, id)
	var quote: Dictionary = profile.quote(kind, id)
	if compact:
		_icon(button, id, Rect2(14, 10, 36, 36))
		if profile.level_of(kind, id) == 2:
			_icon(button, "edeline_rune_core", Rect2(dimensions.x - 34, 12, 22, 22))
		_label(button, _name(kind, id), Rect2(14, 50, dimensions.x - 28, 25), 15, CREAM)
		_label(button, _level_text(kind, id), Rect2(14, 80, dimensions.x - 28, 22), 13, GOLD)
	else:
		_icon(button, id, Rect2(12, 15, 60, 60))
		_label(button, _name(kind, id), Rect2(84, 12, dimensions.x - 98, 28), 17, CREAM)
		_label(button, _level_text(kind, id), Rect2(84, 42, dimensions.x - 98, 24), 14, GOLD)
		_level_marks(button, profile.level_of(kind, id), profile.recipes[kind][id].size(), Vector2(84, 74))
	if quote.get("status", "") == "ok":
		_panel(button, Rect2(dimensions.x - 19, 10, 7, 7), SAGE, SAGE, 3)
	elif quote.get("status", "") == "locked_facility":
		_icon(button, "lock", Rect2(dimensions.x - 26, 8, 16, 16))


func _level_marks(parent: Node, current: int, maximum: int, origin: Vector2) -> void:
	for i in maximum:
		_panel(parent, Rect2(origin + Vector2(i * 22, 0), Vector2(16, 4)), GOLD if i < current else Color("#61715a"), Color(0, 0, 0, 0), 2)


func _build_facilities() -> void:
	var column = _scroll(_page, Rect2(280, 96, 628, 520))
	for id in profile.recipes.get("facilities", {}):
		var button = _button(column, "", Rect2(0, 0, 608, 160), _select_item.bind("facilities", str(id)), selected_id == id)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.tooltip_text = _name("facilities", id)
		_icon(button, id, Rect2(18, 20, 72, 72))
		_label(button, _name("facilities", id), Rect2(106, 12, 476, 32), 22, CREAM, 1, true)
		_label(button, _t("facilities." + id + ".desc"), Rect2(106, 48, 476, 42), 14, MUTED, 2)
		_level_marks(button, profile.level_of("facilities", id), profile.recipes.facilities[id].size(), Vector2(106, 99))
		_label(button, _level_text("facilities", id), Rect2(238, 87, 330, 24), 14, GOLD)
		_label(button, _effect_text("facilities", id, profile.level_of("facilities", id)), Rect2(18, 122, 564, 24), 13, SAGE)


func _pity_ids() -> Array:
	return profile.exchange_items


func _build_pity() -> void:
	if not profile.exchange_unlocked():
		_icon(_page, "rune_altar", Rect2(484, 166, 220, 220))
		_surface(_page, Rect2(300, 388, 588, 188), Chronicle.wood())
		_icon(_page, "lock", Rect2(320, 406, 40, 40))
		_label(_page, _status_text({"status":"locked_pity"}), Rect2(376, 402, 484, 48), 24, GOLD, 2, true)
		_button(_page, _v("visit_facilities", {"facility": _name("facilities", "rune_altar")}), Rect2(354, 492, 480, 52), _visit_altar, false, true)
		return
	var column = _scroll(_page, Rect2(280, 96, 628, 520), 14)
	_section(column, _v("tab_pity"))
	_paragraph(column, _v("pity_desc"), 16, MUTED)
	_paragraph(column, _name("materials", profile.exchange_currency) + " · " + _v("held", {"n": _held(profile.exchange_currency)}), 18, GOLD)
	var grid = _grid(column, 2)
	for id in _pity_ids():
		var quote: Dictionary = profile.quote("pity", id)
		var card = _button(grid, "", Rect2(0, 0, 300, 174), _select_item.bind("pity", str(id)), selected_id == id)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.tooltip_text = _name("materials", id)
		_icon(card, id, Rect2(18, 15, 58, 58))
		_label(card, _name("materials", id), Rect2(88, 12, 196, 64), 17, CREAM, 2)
		_label(card, _v("held", {"n": _held(id)}), Rect2(18, 84, 264, 24), 14, MUTED)
		var exchange = _button(card, _v("exchange_btn", {"cost": quote.get("materials", {}).get(profile.exchange_currency, quote.get("cost", 0))}), Rect2(14, 122, 272, 38), _purchase.bind("pity", str(id)), false, true)
		exchange.add_theme_font_size_override("font_size", 14)
		exchange.disabled = quote.get("status", "") != "ok"
		if exchange.disabled:
			exchange.text = _status_text(quote)
			exchange.tooltip_text = exchange.text


func _codex_entries() -> Array:
	var result: Array = []
	if codex_filter == 0:
		for id in _enemies:
			result.append({"kind": "enemies", "id": str(id)})
	elif codex_filter == 1:
		for enemy in _encounters.get("minibosses", []):
			result.append({"kind": "minibosses", "id": str(enemy.id)})
	else:
		var boss: Dictionary = _encounters.get("boss", {})
		if boss.has("id"):
			result.append({"kind": "boss", "id": str(boss.id)})
		for part in boss.get("parts", []):
			result.append({"kind": "parts", "id": str(part.id)})
	return result


func _build_codex() -> void:
	var column = _scroll(_page, Rect2(280, 96, 628, 520), 14)
	var filters = _grid(column, 3)
	for i in 3:
		var key = ["group_enemies", "group_minis", "group_boss"][i]
		var count = _enemies.size() if i == 0 else (_encounters.get("minibosses", []).size() if i == 1 else 1 + _encounters.get("boss", {}).get("parts", []).size())
		var button = _button(filters, _v(key) + "  " + str(count), Rect2(0, 0, 196, 44), _select_filter.bind(i), codex_filter == i)
		button.add_theme_font_size_override("font_size", 14)
	var grid = _grid(column, 2)
	for entry in _codex_entries():
		var button = _button(grid, "", Rect2(0, 0, 300, 102), _select_item.bind(entry.kind, entry.id), selected_kind == entry.kind and selected_id == entry.id)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.tooltip_text = _name(entry.kind, entry.id)
		_icon(button, entry.id, Rect2(12, 20, 56, 56))
		_label(button, _name(entry.kind, entry.id), Rect2(82, 10, 204, 48), 16, CREAM, 2)
		_label(button, _v("kills", {"n": _kill_count(entry.id)}), Rect2(82, 64, 204, 24), 14, MUTED)


func _kill_count(id: String) -> int:
	var kills: Dictionary = profile.data.get("codex_kills", {})
	var key: String = profile.codex_key(id)
	if kills.has(key):
		return int(kills[key])
	if id == "horn_boar":
		return int(kills.get("horned_boar", 0))
	return int(kills.get(id, 0))


func _build_detail() -> void:
	if selected_kind in ["places", "market", "stages", "meals"]:
		_build_service_detail()
		return
	if active_tab == "pity" and not profile.exchange_unlocked():
		_icon(_page, "lock", Rect2(1052, 112, 96, 96))
		_label(_page, _status_text({"status":"locked_pity"}), Rect2(964, 232, 272, 88), 22, INK, 3, true)
		_label(_page, _v("pity_desc"), Rect2(964, 336, 272, 112), 16, INK, 5)
		return
	if selected_id.is_empty():
		return
	var column = _scroll(_page, Rect2(968, 104, 264, 336), 10, true)
	var heading = HBoxContainer.new()
	heading.add_theme_constant_override("separation", 10)
	column.add_child(heading)
	var icon = _icon(heading, selected_id, Rect2(0, 0, 52, 52))
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var title = Label.new()
	title.text = _name(selected_kind, selected_id)
	title.add_theme_font_override("font", SERIF)
	title.add_theme_font_size_override("font_size", 23)
	title.add_theme_color_override("font_color", INK)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title)
	if selected_kind == "blueprints":
		var names := PackedStringArray()
		for unlock: String in Profile.Slice.DATA.data.pool.blueprints[selected_id].unlocks:
			names.append(Profile.Slice.label(unlock, words.locale == "en"))
		_paragraph(column, ", ".join(names), 14)
	var desc_key = "short_desc" if selected_kind == "weapons" else ("codex_desc" if active_tab == "codex" else "desc")
	if selected_kind != "blueprints":
		_paragraph(column, _t(_locale_path(selected_kind, selected_id) + "." + desc_key), 14)
	if active_tab == "codex":
		_paragraph(column, _v("kills", {"n": _kill_count(selected_id)}), 19)
		_section(column, _v("drops"), INK)
		var drops = _drops_for(selected_kind, selected_id)
		if drops.is_empty():
			_paragraph(column, _v("drop_none"), 14)
		for drop in drops:
			_material_row(column, str(drop.id), str(drop.amount), INK)
		return
	var quote: Dictionary = profile.quote(selected_kind, selected_id)
	var level = profile.level_of(selected_kind, selected_id) if selected_kind != "pity" else 0
	if selected_kind == "blueprints":
		_paragraph(column, _level_text(selected_kind, selected_id), 18)
	elif selected_kind != "pity":
		_paragraph(column, _level_text(selected_kind, selected_id), 18)
		_effect_section(column, _v("current_effect"), _effect_text(selected_kind, selected_id, level), INK)
		if quote.get("status", "") != "max_level":
			_effect_section(column, _v("next_effect"), _effect_text(selected_kind, selected_id, level + 1), Color("#3e6746"))
	else:
		_paragraph(column, _v("held", {"n": _held(selected_id)}), 17)
	if quote.get("status", "") != "max_level":
		_section(column, _v("needs"), INK)
		if int(quote.get("cost", 0)) > 0:
			var base = int(quote.get("base", 0))
			var cost = int(quote.get("cost", 0))
			_paragraph(column, _v("discount_price", {"base": base, "cost": cost}) if base != cost else _v("gold_price", {"cost": cost}), 17, RED if int(profile.data.get("gold", 0)) < cost else INK)
		for id in quote.get("materials", {}):
			var needed = int(quote.materials[id])
			_material_row(column, id, ingredient_amount(id, _held(id), needed), RED if _held(id) < needed else INK)
			if active_tab == "forge" and _held(id) < needed:
				_paragraph(column, material_source(id), 13, INK)
	var status = str(quote.get("status", ""))
	var text = _v("exchange_btn", {"cost": quote.get("materials", {}).get(profile.exchange_currency, quote.get("cost", 0))}) if selected_kind == "pity" else (_t("ui.result.village.blueprint_unlock") if selected_kind == "blueprints" else _v("craft_btn" if selected_kind == "armors" else "upgrade_btn"))
	if status != "ok":
		text = _t("ui.result.village.blueprint_owned") if selected_kind == "blueprints" and status == "max_level" else _status_text(quote)
	var purchase = _button(_page, "", Rect2(960, 456, 280, 48), _purchase.bind(selected_kind, selected_id), false, true)
	purchase.disabled = status != "ok"
	purchase.tooltip_text = text
	var action_label = _label(purchase, text, Rect2(12, 4, 256, 40), 16, Chronicle.DISABLED_INK if purchase.disabled else Chronicle.CREAM, 2)
	action_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _effect_text(kind: String, id: String, level: int) -> String:
	var effect: Dictionary = profile.effect(kind, id, level)
	return _v("no_effect") if effect.is_empty() else str(words.effects(effect))


func _effect_section(parent: VBoxContainer, title: String, effect: String, color: Color) -> void:
	var group = VBoxContainer.new()
	group.add_theme_constant_override("separation", 4)
	parent.add_child(group)
	_paragraph(group, title, 13, Color("#61715d"))
	_paragraph(group, effect, 15, color)


func ingredient_amount(id: String, held: int, needed: int) -> String:
	var count := _t("ui.r4.cost_held", {"held": held, "need": needed})
	var item: Dictionary = profile.services.market.get(id, {})
	if item.get("recipe_market_hint", false):
		count += "\n" + _t("ui.r4.market_unit_price", {"gold": int(item.buy)})
	return count


func _material_row(parent: VBoxContainer, id: String, amount: String, color: Color) -> void:
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	_icon(row, id, Rect2(0, 0, 26, 26))
	var label = Label.new()
	label.text = _name("materials", id)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", color)
	row.add_child(label)
	var count = Label.new()
	count.text = amount
	count.add_theme_font_size_override("font_size", 13)
	count.add_theme_color_override("font_color", color)
	count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(count)


func _status_text(quote: Dictionary) -> String:
	var status = str(quote.get("status", "insufficient_materials"))
	if status == "locked_pity":
		return _v(status, {"facility": _name("facilities", "rune_altar"), "lv": profile.altar_required_level})
	if status == "locked_facility":
		return _v(status, {"facility": _name("facilities", "blacksmith"), "lv": quote.get("required_level", 0)})
	return _v(status)


func _drops_for(kind: String, id: String) -> Array:
	var drops: Array = []
	if kind == "minibosses":
		for enemy in _encounters.get("minibosses", []):
			if enemy.id == id:
				var drop: Dictionary = enemy.get("guaranteed_drop", {})
				if drop.has("item_id"):
					drops.append({"id": drop.item_id, "amount": "× %d" % int(drop.get("count", 0))})
	elif kind == "boss":
		var drop: Dictionary = _encounters.get("boss", {}).get("kill_reward", {})
		if drop.has("item_id"):
			drops.append({"id": drop.item_id, "amount": "× %d" % int(drop.get("count", 0))})
	elif kind == "parts":
		for part in _encounters.get("boss", {}).get("parts", []):
			if part.id == id:
				drops.append({"id": part.drop_item_id, "amount": "× %d–%d" % [part.drop_count_min, part.drop_count_max]})
	else:
		for material_id in _materials:
			var material: Dictionary = _materials[material_id]
			var source = str(material.get("combat_source_id", material.get("source_enemy_id", "")))
			if source == id or (id == "corrupted_rune_knight" and source == "corrupted_rune_knight_and_miniboss"):
				drops.append({"id": str(material_id), "amount": String.num(float(material.get("drop_chance", 0.0)) * 100.0, 1).trim_suffix(".0") + "%"})
	return drops


func _build_footer() -> void:
	if not visited_place.is_empty():
		_button(_page, _pt("town.leave") if active_tab == visited_place else _v("back_btn"), Rect2(274, 652, 186, 48), _back)
		_button(_page, _v("inventory"), Rect2(474, 652, 162, 48), _toggle_inventory)
		if not _notice_key.is_empty() and Time.get_ticks_msec() < _notice_until:
			_label(_page, _t(_notice_key) if ("." in _notice_key) else _v(_notice_key), Rect2(654, 652, 584, 48), 16, GOLD, 2)
		return
	var back_button = _button(_page, _v("back_btn"), Rect2(24, 652, 112, 48), _back)
	back_button.disabled = active_tab == "hearth" and not can_return_to_result
	_button(_page, _v("inventory"), Rect2(148, 652, 164, 48), _toggle_inventory)
	if not _notice_key.is_empty() and Time.get_ticks_msec() < _notice_until:
		_label(_page, _t(_notice_key) if ("." in _notice_key) else _v(_notice_key), Rect2(336, 652, 588, 48), 16, GOLD, 2)


func _held(id: String) -> int:
	return int(profile.data.get("materials", {}).get(id, 0))


func _select_tab(tab: String) -> void:
	if _blocked():
		return
	if not visited_place.is_empty():
		var sections: Dictionary = {"forge":["codex"], "hearth":["pity","facilities","codex"]}
		if tab != visited_place and tab not in sections.get(visited_place, []):
			return
	if not tab in TABS and not tab in ["facilities", "pity", "codex"]:
		return
	_set_destination(tab)
	refresh()


func _select_item(kind: String, id: String) -> void:
	if _blocked():
		return
	selected_kind = kind
	selected_id = id
	refresh()


func _select_filter(index: int) -> void:
	if _blocked():
		return
	codex_filter = index
	var entries = _codex_entries()
	if not entries.is_empty():
		selected_kind = entries[0].kind
		selected_id = entries[0].id
	refresh()


func _visit_altar() -> void:
	if _blocked():
		return
	active_tab = "facilities"
	active_place = "hearth"
	selected_kind = "facilities"
	selected_id = "rune_altar"
	refresh()


func _sound(key: String, fallback := false) -> void:
	var layer := get_parent()
	var owner := layer.get_parent() if layer != null else null
	var audio = owner.get("audio") if owner != null else null
	if audio != null and audio.av != null:
		audio.av.route(key)
	elif fallback:
		purchase_sound.play()


func _blocked() -> bool:
	return tutorial_step >= 0 or inventory_open or _busy or not visible


func _purchase(kind: String, id: String) -> void:
	if _blocked():
		return
	var quote: Dictionary = profile.quote(kind, id)
	if quote.get("status", "") != "ok":
		_sound("ui.locked")
		refresh()
		return
	_busy = true
	var success: bool = profile.buy(kind, id)
	selected_kind = kind
	selected_id = id
	_notice_key = "crafted" if success else "save_error"
	_notice_until = Time.get_ticks_msec() + 3600
	refresh()
	if success:
		equipment_committed.emit()
		_sound("ui.forge_ok" if kind in ["blueprints", "weapons", "armors"] else "ui.facility_ok", true)
	else:
		_sound("ui.action_fail")
	if is_instance_valid(_flash):
		_flash.modulate = Color("#b8e3a2") if success else Color("#ecafa2")
		var tween = create_tween()
		tween.tween_property(_flash, "modulate", Color.WHITE, 0.55)
	_busy = false


func report_save_error() -> void:
	_notice_key = "save_error"
	_notice_until = Time.get_ticks_msec() + 3600
	refresh()


func _back() -> void:
	if companion_roster_open:
		_toggle_companion_roster()
		return
	if tutorial_step >= 0 or _busy:
		return
	if reading_dialogue:
		_close_dialogue()
	elif chronicle_open:
		chronicle_open = false
		refresh()
	elif inventory_open:
		inventory_open = false
		refresh()
	elif not visited_place.is_empty():
		if visited_place != "artifacts" and active_tab != visited_place:
			_select_tab(visited_place)
		else:
			hide()
			visit_closed.emit()
	elif active_tab != "hearth":
		_select_tab("hearth")
	elif can_return_to_result:
		visible = false
		back_to_result.emit()


func _toggle_companion_roster() -> void:
	if visited_place != "hearth" or reading_dialogue:
		return
	companion_roster_open = not companion_roster_open
	refresh()


func _toggle_inventory() -> void:
	if tutorial_step >= 0 or _busy:
		return
	inventory_open = not inventory_open
	refresh()


func _build_inventory() -> void:
	_modal = Control.new()
	_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_modal)
	_panel(_modal, Rect2(0, 0, 1280, 720), Color("#081c16bd"), Color(0, 0, 0, 0), 0)
	_surface(_modal, _inventory_rect, Chronicle.paper())
	_label(_modal, _v("inventory"), Rect2(308, 144, 548, 40), 28, INK, 1, true)
	_button(_modal, _v("back_btn"), Rect2(868, 146, 104, 36), _toggle_inventory, false, true)
	var column = _scroll(_modal, Rect2(308, 200, 664, 376), 9, true)
	for material in profile.catalog.get("materials", []):
		_material_row(column, str(material.id), _v("held", {"n": _held(str(material.id))}), INK)
	for id in profile.data.get("consumables", {}):
		_paragraph(column, _name("market", id) + " · " + _v("held", {"n": profile.stock(id)}), 15, INK)


func _build_tutorial() -> void:
	_modal = Control.new()
	_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_modal)
	var targets: Array = [Rect2(20, 76, 228, 496), Rect2(264, 80, 660, 552), Rect2(940, 532, 320, 104)]
	var hole: Rect2 = targets[clampi(tutorial_step, 0, 2)]
	var shade = Color("#061c17dc")
	_panel(_modal, Rect2(0, 0, 1280, hole.position.y), shade, Color(0, 0, 0, 0), 0)
	_panel(_modal, Rect2(0, hole.end.y, 1280, 720 - hole.end.y), shade, Color(0, 0, 0, 0), 0)
	_panel(_modal, Rect2(0, hole.position.y, hole.position.x, hole.size.y), shade, Color(0, 0, 0, 0), 0)
	_panel(_modal, Rect2(hole.end.x, hole.position.y, 1280 - hole.end.x, hole.size.y), shade, Color(0, 0, 0, 0), 0)
	var border = _panel(_modal, hole, Color(0, 0, 0, 0), GOLD)
	border.add_theme_stylebox_override("panel", _box(Color(0, 0, 0, 0), GOLD, 3))
	var rect = Rect2(374, 252, 532, 248)
	_surface(_modal, rect, Chronicle.paper())
	var title_key = "port.tutorial.step%d_title" % (tutorial_step + 1)
	var body_key = "port.tutorial.step%d_body" % (tutorial_step + 1)
	_label(_modal, _t(title_key), Rect2(400, 274, 480, 52), 26, INK, 2, true)
	_label(_modal, _t(body_key), Rect2(400, 334, 480, 84), 18, INK, 3)
	for i in 3:
		_panel(_modal, Rect2(400 + i * 22, 457, 14, 5), GOLD if i == tutorial_step else Color("#9baf94"), Color(0, 0, 0, 0), 2)
	_tutorial_next = _button(_modal, _t("ui.tutorial.done_btn" if tutorial_step == 2 else "ui.tutorial.next_btn"), Rect2(692, 434, 188, 44), _advance_tutorial, false, true)
	_tutorial_next.focus_mode = Control.FOCUS_NONE
	var owner = get_viewport().gui_get_focus_owner()
	if owner != null:
		owner.release_focus()


func _advance_tutorial() -> void:
	if tutorial_step < 0 or _busy:
		return
	if tutorial_step == 2:
		if not profile.set_tutorial_seen():
			_notice_key = "save_error"
			_notice_until = Time.get_ticks_msec() + 3600
			refresh()
			_label(_modal, _v("save_error"), Rect2(374, 512, 532, 72), 16, GOLD, 3)
			return
		tutorial_step = -1
	else:
		tutorial_step += 1
		_set_destination("forge" if tutorial_step == 1 else "guild")
	refresh()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if not visited_place.is_empty():
		if reading_dialogue or chronicle_open:
			if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
				get_viewport().set_input_as_handled()
				_back()
			elif reading_dialogue and event.is_action_pressed("interact"):
				get_viewport().set_input_as_handled()
				if not dialogue.awaiting_choice():
					_advance_dialogue()
			return
		if event.is_action_pressed("ui_cancel") or event.is_action_pressed("interact") or event.is_action_pressed("pause"):
			get_viewport().set_input_as_handled()
			if borg_ending_offer and event.is_action_pressed("interact") and not inventory_open:
				_open_borg_ending()
			elif inventory_open:
				_toggle_inventory()
			else:
				hide()
				visit_closed.emit()
		elif not inventory_open and (event.is_action_pressed("tab_prev", false, true) or event.is_action_pressed("tab_next", false, true)):
			get_viewport().set_input_as_handled()
			var tabs := DRAWER.sections(visited_place)
			var step := -1 if event.is_action_pressed("tab_prev", false, true) else 1
			_select_tab(tabs[posmod(tabs.find(active_tab) + step, tabs.size())])
		return
	# _input runs before GUI dispatch. Consume every tutorial event, including
	# keyboard shortcuts and wheel input; only its explicit pointer target advances.
	if tutorial_step >= 0:
		get_viewport().set_input_as_handled()
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			if is_instance_valid(_tutorial_next) and _tutorial_next.get_global_rect().has_point(event.position):
				_advance_tutorial()
		return
	if inventory_open:
		if event is InputEventKey:
			get_viewport().set_input_as_handled()
			if event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
				_back()
		elif event is InputEventMouseButton and event.pressed and not _inventory_rect.has_point(get_local_mouse_position()):
			get_viewport().set_input_as_handled()
			_toggle_inventory()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_back()


func _pt(key: String, bindings: Dictionary = {}) -> String:
	return _t("port." + key, bindings)


func _set_destination(tab: String) -> void:
	active_tab = tab
	if tab in TABS:
		active_place = tab
	match tab:
		"forge":
			var entries := forge_entries()
			selected_kind = str(entries[0].kind) if not entries.is_empty() else "blueprints"
			selected_id = str(entries[0].id) if not entries.is_empty() else ""
		"facilities":
			active_place = "forge"
			selected_kind = "facilities"
			selected_id = "blacksmith"
		"pity":
			active_place = "hearth"
			selected_kind = "pity"
			var ids = _pity_ids()
			selected_id = str(ids[0]) if not ids.is_empty() else ""
		"codex":
			var entries = _codex_entries()
			if not entries.is_empty():
				selected_kind = entries[0].kind
				selected_id = entries[0].id
		"market":
			selected_kind = "market"
			selected_id = "slime_gel"
		"guild":
			selected_kind = "places"
			selected_id = "guild"
		"inn":
			selected_kind = "meals"
			selected_id = "hunter_stew"
		_:
			selected_kind = "places"
			selected_id = tab


func _build_market() -> void:
	var column = _scroll(_page, Rect2(280, 96, 628, 520), 12)
	_section(column, _name("places", "market"))
	_paragraph(column, _pt("places.market.role"), 16, MUTED)
	var grid = _grid(column, 2)
	for id in profile.services.get("market", {}):
		var button = _button(grid, "", Rect2(0, 0, 300, 154), _select_item.bind("market", str(id)), selected_id == id)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.tooltip_text = _name("market", id)
		_icon(button, id, Rect2(16, 16, 48, 48))
		_label(button, _name("market", id), Rect2(78, 12, 206, 54), 17, CREAM, 2)
		_label(button, _v("held", {"n": profile.stock(id)}), Rect2(16, 76, 268, 24), 15, GOLD)
		var item: Dictionary = profile.services.market[id]
		_label(button, _pt("buy", {"cost": item.buy}) + " / " + _pt("sell", {"cost": item.sell}), Rect2(16, 108, 268, 36), 13, MUTED, 2)


func _build_guild() -> void:
	var column := _scroll(_page, Rect2(280, 96, 628, 520), 6)
	_build_guild_setup(column)


func _build_guild_setup(column: VBoxContainer) -> void:
	_section(column, _t("ui.day_clock.quest_board"))
	_paragraph(column, _t("ui.day_clock.quest_help"), 15, MUTED)
	var accepted: String = profile.data.accepted_hunt
	var available: Array = profile.available_hunts()
	_paragraph(column, _t("ui.day_clock.quest_default", {"target": words.hunt_name(profile.pick_hunt())}), 15, GOLD)
	for id: String in available:
		var text: String = words.hunt_name(id)
		if id == profile.boss_id and visited_place != "guild":
			text = _t("ui.day_clock.training_quest", {"target": text})
		if id == accepted:
			text += "  ?  " + _t("ui.day_clock.accepted")
		var quest := _button(column, text, Rect2(0, 0, 0, 42), _accept_hunt.bind(id), id == accepted)
		quest.name = "Quest_" + id
	if accepted in available:
		_button(column, _t("ui.day_clock.cancel_quest"), Rect2(0, 0, 0, 42), _accept_hunt.bind(""))
	var next_regions: Array = profile.next_story_regions()
	for region: Dictionary in next_regions:
		for id: String in region.hunt_targets:
			if id not in available:
				_locked_quest(column, id, _t("ui.regions.hunt_destination", {
					"region": _t(region.name_key), "target": words.hunt_name(id)}))
	if not next_regions.is_empty():
		_locked_quest(column, "seal_room", _t(Profile.Regions.SEALED_CHAMBER_KEY))
	_section(column, _t("ui.day_clock.difficulty"))
	var levels := HBoxContainer.new()
	levels.add_theme_constant_override("separation", 8)
	column.add_child(levels)
	for row: Dictionary in Profile.difficulties.tiers:
		var id := str(row.id)
		var prefix := "ui.start.tiers." + id
		var text := _t(prefix + ".name")
		if recommend_easy and id == "easy":
			text += " ? " + _t("ui.start.guild_recommended")
		var button := _button(levels, text, Rect2(0, 0, 0, 44), _choose_difficulty.bind(id), selected_difficulty == id)
		button.name = "Difficulty_" + id
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.tooltip_text = _t(prefix + ".desc")
	_paragraph(column, _t("ui.start.tiers." + selected_difficulty + ".desc"), 15, MUTED)
	if visited_place == "guild":
		_build_recruit_board(column)


func _build_recruit_board(column: VBoxContainer) -> void:
	_section(column, _t("ui.recruit.heading"))
	for id: String in Profile.RECRUITS:
		var state: String = profile.recruit_state(id)
		var key := "ui.recruit." + id
		var card := VBoxContainer.new()
		card.add_theme_constant_override("separation", 4)
		column.add_child(card)
		_paragraph(card, _t(key + ".title"), 19, CREAM)
		var goal := key + ".objective"
		if id == "lina" and state == "locked":
			goal = key + ".locked"
		_paragraph(card, _t(goal), 15, MUTED)
		if state == "locked":
			continue
		var action := state
		if id == "lina" and state in ["active", "ready"]:
			_paragraph(card, _t(key + ".return"), 15, GOLD)
			continue
		if state == "active":
			_paragraph(card, _t("ui.recruit.active"), 15, GOLD)
			continue
		if state == "complete":
			_paragraph(card, _t("ui.companion_event.unlocked"), 15, GOLD)
			continue
		var button := _button(card, _t("ui.recruit." + action), Rect2(0, 0, 0, 44), _recruit_action.bind(id, state), false, state == "ready")
		button.name = "Recruit_" + id


func _recruit_action(id: String, state: String) -> void:
	if _blocked() or reading_dialogue or profile.recruit_state(id) != state:
		return
	guild_focus_name = "Recruit_" + id
	match state:
		"available":
			if not profile.accept_recruit(id):
				report_save_error()
				return
		"complete":
			return
		"ready":
			if id == "valen":
				_open_recruit_dialogue(id)
			return
	recruitment_committed.emit()
	refresh()


func _open_recruit_dialogue(id: String) -> void:
	if reading_dialogue or profile.recruit_state(id) != "ready":
		return
	if id == "lina" and (visited_place != "hearth" or not recruit_campfire):
		return
	if id == "valen" and visited_place != "guild":
		return
	var scene_id := "recruit_" + id + "_done"
	var scene := Dialogue.find_scene(scene_id, words)
	if id == "lina" and profile.data.dialogue_history.has(Dialogue.CAMPFIRE):
		scene = Dialogue.lina_after_campfire(words)
	dialogue = Dialogue.new(scene_id, scene)
	refresh()


func _open_borg_ending() -> void:
	if reading_dialogue or visited_place != "hearth" or not borg_ending_offer:
		return
	if profile.recruit_state("lina") == "available" and profile.stock(Profile.CAMPFIRE_MEAT) > 0:
		if not profile.accept_recruit("lina"):
			report_save_error()
			return
	_playing_borg_ending = true
	_continue_borg_ending()


func _continue_borg_ending() -> void:
	var history: Dictionary = profile.data.dialogue_history
	if not history.has(Dialogue.CAMPFIRE) and not history.has("recruit_lina_done"):
		dialogue = Dialogue.new(Dialogue.CAMPFIRE, Dialogue.find_scene(Dialogue.CAMPFIRE, words))
	elif profile.recruit_state("lina") == "ready":
		dialogue = Dialogue.new("recruit_lina_done", Dialogue.lina_after_campfire(words))
	elif not history.has("after_borg"):
		dialogue = Dialogue.new("after_borg", Dialogue.find_scene("after_borg", words))
	elif not history.has(Dialogue.DOZING):
		dialogue = Dialogue.new(Dialogue.DOZING, Dialogue.find_scene(Dialogue.DOZING, words))
	else:
		_close_dialogue()
		borg_ending_ready.emit()
		return
	refresh()


func _locked_quest(column: VBoxContainer, id: String, destination: String) -> void:
	var label := _t("ui.regions.locked_destination", {
		"name": destination, "status": _t(Profile.Regions.NEXT_STORY_KEY)})
	var quest := _button(column, label, Rect2(0, 0, 0, 42), _accept_hunt.bind(id))
	quest.name = "Quest_" + id
	quest.disabled = true
	quest.mouse_default_cursor_shape = Control.CURSOR_ARROW
	quest.add_theme_color_override("font_disabled_color", Color("#b2bdb1"))


func _accept_hunt(id: String) -> void:
	if not id.is_empty() and id not in profile.available_hunts():
		return
	if profile.accept_hunt(id):
		hunt_preference_committed.emit()
		guild_focus_name = "Quest_" + id
		refresh()
	else:
		report_save_error()


func _choose_difficulty(id: String) -> void:
	if _blocked() or not Profile.difficulty_available(id):
		return
	if not profile.remember_difficulty(id):
		report_save_error()
		return
	selected_difficulty = id
	guild_focus_name = "Difficulty_" + id
	refresh()


func _open_dialogue() -> void:
	if reading_dialogue:
		return
	var id: String
	if visited_place == "hearth" and not dawn_dialogue.is_empty():
		id = "after_" + dawn_dialogue
	elif visited_place in TABS and words.locale == "ko":
		id = _town_npc_dialogue_id(visited_place)
	elif visited_place in TABS:
		id = "town_" + visited_place
		if profile.has_seen_facility_greeting(visited_place):
			id += "_again"
		elif not profile.mark_facility_greeting_seen(visited_place):
			report_save_error()
			return
	else:
		return
	var scene := Dialogue.find_scene(id, words)
	if not scene.is_empty():
		dialogue = Dialogue.new(id, scene)
		refresh()


func _town_npc_dialogue_id(place: String) -> String:
	if not profile.has_seen_facility_greeting(place):
		return Dialogue.town_npc_id(place, "first")
	var death := Dialogue.town_npc_id(place, "after_first_death")
	if profile.data.has_fallen and not profile.data.dialogue_history.has(death):
		return death
	var victory := Dialogue.town_npc_id(place, "after_borg")
	if int(profile.data.codex_kills.get(profile.boss_id, 0)) > 0 and not profile.data.dialogue_history.has(victory):
		return victory
	return Dialogue.town_npc_id(place, "idle", npc_idle_cursor.get(place, 0))


func _open_chronicle() -> void:
	chronicle_open = true
	chronicle_focus = ""
	refresh()


func _replay_dialogue(id: String) -> void:
	if not chronicle_open or not profile.data.dialogue_history.has(id):
		return
	var scene := Dialogue.find_scene(id, words)
	if id == "recruit_lina_done" and profile.data.dialogue_history.has(Dialogue.CAMPFIRE):
		scene = Dialogue.lina_after_campfire(words)
	if scene.is_empty():
		return
	chronicle_focus = id
	dialogue = Dialogue.new(id, scene, true, profile.data.dialogue_history[id])
	refresh()


func _choose_dialogue(index: int) -> void:
	if not reading_dialogue or not dialogue.awaiting_choice():
		return
	dialogue.choose(index)
	refresh()


func _advance_dialogue() -> void:
	if not reading_dialogue or dialogue.awaiting_choice():
		return
	if dialogue.is_last():
		_finish_dialogue()
	else:
		dialogue.advance()
		refresh()


func _finish_dialogue() -> void:
	if not reading_dialogue:
		return
	if not dialogue.replay and dialogue.id.begins_with("recruit_"):
		var id := dialogue.id.trim_prefix("recruit_").trim_suffix("_done")
		if not profile.finish_recruit(id):
			report_save_error()
			return
		recruitment_committed.emit()
		if _playing_borg_ending:
			_continue_borg_ending()
		else:
			_close_dialogue()
		return
	if not dialogue.replay:
		var hunt_id := dialogue.id.trim_prefix("after_") if dialogue.id.begins_with("after_") else ""
		var situation: String = dialogue.scene.get("npc_situation", "")
		var greeted := visited_place if situation == "first" else ""
		if not profile.record_dialogue(dialogue.id, dialogue.choice, hunt_id, greeted):
			report_save_error()
			return
		if situation == "idle":
			npc_idle_cursor[visited_place] = int(npc_idle_cursor.get(visited_place, 0)) + 1
		if not hunt_id.is_empty():
			dawn_dialogue = ""
		if _playing_borg_ending:
			_continue_borg_ending()
			return
	_close_dialogue()


func _close_dialogue() -> void:
	_playing_borg_ending = false
	dialogue = null
	refresh()


func _preparation_text() -> String:
	var meal = str(profile.data.get("queued_meal", ""))
	var tonic = str(profile.data.get("queued_consumable", ""))
	return (_pt("meal_none") if meal.is_empty() else _pt("queued", {"name": _name("meals", meal)})) + "\n" + (_pt("tonic_none") if tonic.is_empty() else _pt("queued", {"name": _name("market", tonic)}))


func _build_inn() -> void:
	var column = _scroll(_page, Rect2(280, 96, 628, 520), 14)
	_section(column, _name("places", "inn"))
	_paragraph(column, _pt("places.inn.role"), 17, MUTED)
	_paragraph(column, _preparation_text(), 17, GOLD)
	for id in profile.services.get("meals", {}):
		var button = _button(column, "", Rect2(0, 0, 608, 168), _select_item.bind("meals", str(id)), selected_id == id)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.tooltip_text = _name("meals", id)
		_icon(button, id, Rect2(20, 24, 76, 76), "cooking", "inn")
		_label(button, _name("meals", id), Rect2(116, 12, 474, 48), 22, CREAM, 2, true)
		_label(button, _pt("meals." + id + ".desc"), Rect2(116, 68, 474, 82), 16, MUTED, 3)


func _build_hearth() -> void:
	var column = _scroll(_page, Rect2(280, 96, 628, 520), 16)
	_section(column, _name("places", "hearth"))
	_paragraph(column, _pt("places.hearth.role"), 18, MUTED)
	var icon = _icon(column, "hearth", Rect2(0, 0, 176, 176))
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_paragraph(column, _pt("respawn"), 21, GOLD)
	_button(column, _pt("facilities"), Rect2(0, 0, 608, 48), _visit_altar)
	_button(column, _pt("pity"), Rect2(0, 0, 608, 48), _select_tab.bind("pity"))


func _service_status(offer: Dictionary) -> String:
	var status = str(offer.get("status", "invalid"))
	return _v(status) if status in ["insufficient_gold", "insufficient_materials", "save_error"] else _pt(status)


func _build_service_detail() -> void:
	var column = _scroll(_page, Rect2(960, 96, 280, 292), 12)
	_section(column, _name(selected_kind, selected_id), INK)
	if selected_kind == "places":
		_paragraph(column, _pt("places." + selected_id + ".role"), 18, INK)
		_paragraph(column, _pt("respawn") if selected_id == "hearth" else _pt("town.walk"), 16, INK)
		return
	if selected_kind == "market":
		var item: Dictionary = profile.services.market[selected_id]
		if item.kind == "consumable":
			_paragraph(column, _pt("items." + selected_id + ".desc"), 17, INK)
		_paragraph(column, _v("held", {"n": profile.stock(selected_id)}), 20, INK)
		for action in ["market_buy", "market_sell"]:
			var offer: Dictionary = profile.service_quote(action, selected_id)
			var label = _pt("buy" if action == "market_buy" else "sell", {"cost": offer.cost})
			var button = _button(_page, label, Rect2(960 if action == "market_buy" else 1106, 456, 134, 48), _service_action.bind(action, selected_id), false, true)
			button.add_theme_font_size_override("font_size", 13)
			button.disabled = offer.status != "ok"
			button.tooltip_text = _service_status(offer) if button.disabled else label
		if item.kind == "consumable":
			var offer: Dictionary = profile.service_quote("ready", selected_id)
			var button = _button(_page, _pt("ready") if offer.status == "ok" else _service_status(offer), Rect2(960, 400, 280, 44), _service_action.bind("ready", selected_id))
			button.disabled = offer.status != "ok"
		return
	var offer: Dictionary = profile.service_quote("cook", selected_id)
	_paragraph(column, _pt("meals." + selected_id + ".desc"), 17, INK)
	_section(column, _v("needs"), INK)
	for id in offer.materials:
		_material_row(column, id, ingredient_amount(id, _held(id), int(offer.materials[id])), INK if _held(id) >= offer.materials[id] else RED)
	var button = _button(_page, _pt("cook") if offer.status == "ok" else _service_status(offer), Rect2(960, 456, 280, 48), _service_action.bind("cook", selected_id), false, true)
	button.disabled = offer.status != "ok"


func _service_action(action: String, id: String) -> void:
	if _blocked():
		return
	var offer: Dictionary = profile.service_quote(action, id)
	if offer.status != "ok":
		_sound("ui.locked")
		refresh()
		return
	_busy = true
	var success: bool = profile.service(action, id)
	if success:
		match action:
			"cook": _notice_key = "ui.day_clock.meal_used"
			"ready": _notice_key = "ui.day_clock.tonic_used"
			_: _notice_key = "port.trade_saved"
	else:
		_notice_key = "save_error"
	_notice_until = Time.get_ticks_msec() + 3600
	refresh()
	if success:
		_sound("village.cook" if action == "cook" else "ui.facility_ok", true)
	else:
		_sound("ui.action_fail")
	_busy = false

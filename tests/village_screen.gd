extends SceneTree

const HUB = preload("res://village_screen.gd")
const PROFILE = preload("res://village_profile.gd")
const WORDS = preload("res://village_text.gd")
const Scratch = preload("town_test_paths.gd")
var scratch: String = Scratch.create("village_screen")
var failures: Array = []
var assertions: int = 0
var hub
var wallet

func _initialize() -> void:
	call_deferred("run")

func check(condition: bool, message: String) -> void:
	assertions += 1
	print(("PASS " if condition else "FAIL ") + message)
	if not condition:
		failures.append(message)

func settle() -> void:
	await process_frame
	await process_frame
	await process_frame

func find_button(node: Node, contains: String) -> Button:
	for child in node.get_children():
		if child is Button and (child.text == contains or child.tooltip_text == contains):
			return child
		var found = find_button(child, contains)
		if found != null:
			return found
	return null

func reveal(control: Control) -> void:
	var ancestor = control.get_parent()
	while ancestor != null:
		if ancestor is ScrollContainer:
			ancestor.ensure_control_visible(control)
		ancestor = ancestor.get_parent()

func visible_prose(node: Node) -> String:
	var text = ""
	for child in node.get_children():
		if child is Label:
			text += child.text.replace("\u2060", "") + "\n"
		text += visible_prose(child)
	return text

func key(code: int) -> void:
	var event = InputEventKey.new()
	event.keycode = code
	event.pressed = true
	Input.parse_input_event(event)
	await settle()
	event = InputEventKey.new()
	event.keycode = code
	event.pressed = false
	Input.parse_input_event(event)
	await settle()

func click(point: Vector2) -> void:
	var event = InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	Input.parse_input_event(event)
	await settle()
	event = InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = false
	Input.parse_input_event(event)
	await settle()

func layout_issues(node: Node) -> Array:
	var issues: Array = []
	for child in node.get_children():
		if child is ScrollContainer and child.get_child_count() > 0:
			var content = child.get_child(0)
			if content is Control and content.size.x > child.size.x + 0.5:
				issues.append("horizontal scroll overflow " + str(content.size))
		if child is Label and node is Button:
			if not Rect2(Vector2(-0.5,-0.5), node.size + Vector2(1,1)).encloses(child.get_rect()):
				issues.append("button label overflow " + child.text + " " + str(child.get_rect()) + " parent " + str(node.size))
		issues.append_array(layout_issues(child))
	return issues

func run() -> void:
	root.size = Vector2i(1280, 720)
	root.content_scale_size = Vector2i(1280, 720)
	wallet = PROFILE.new(scratch + "runtime-wallet.json")
	# Each test run starts from normalized zero data without touching the live save.
	wallet.data = wallet._normalize({})
	check(wallet.money_grant(), "test wallet saves only inside screen evidence")
	hub = HUB.new()
	root.add_child(hub)
	hub.open(wallet, WORDS.new("en"))
	await settle()
	check(hub.active_tab == "hearth" and hub.selected_id == "hearth", "default arrival selects hearth")
	check(hub.tutorial_step == 0, "first visit starts three-step tutorial")
	var before: Dictionary = wallet.data.duplicate(true)
	await click(Vector2(130, 208))
	await key(KEY_ESCAPE)
	await key(KEY_ENTER)
	await key(KEY_SPACE)
	await key(KEY_F4)
	hub._purchase("weapons", "moonlight_slash")
	check(hub.tutorial_step == 0 and hub.active_tab == "hearth" and hub.visible and wallet.data == before, "tutorial blocks background mouse, Escape, Enter, Space, F4 and direct purchase callbacks")
	for step in 3:
		check(hub.tutorial_step == step and hub.active_tab == ["hearth", "forge", "guild"][step], "tutorial highlight and current focus step %d" % (step + 1))
		await click(hub._tutorial_next.get_global_rect().get_center())
	check(hub.tutorial_step == -1 and wallet.data.seen_village_tutorial, "tutorial pointer target finishes and persists seen flag")
	hub._select_tab("forge")
	hub._select_item("blueprints", "bp_volley")
	await settle()
	var old_gold = wallet.data.gold
	var quote: Dictionary = wallet.quote("blueprints", "bp_volley")
	var gel: int = wallet.stock("slime_gel")
	await click(Vector2(1100, 480))
	check(wallet.level_of("blueprints", "bp_volley") == 1 and wallet.data.gold == old_gold and wallet.stock("slime_gel") == gel - quote.materials.slime_gel, "native blueprint unlock commits exact materials and no gold")
	check(visible_prose(hub).contains(hub.words.get_text("ui.village.crafted")), "purchase displays localized saved feedback")
	var card = find_button(hub, hub._name("blueprints", "bp_alpha") + "\n" + hub._level_text("blueprints", "bp_alpha"))
	check(card != null, "second blueprint card is present")
	if card != null:
		reveal(card)
		await settle()
		await click(card.get_global_rect().get_center())
	check(hub.selected_kind == "blueprints" and hub.selected_id == "bp_alpha", "native blueprint card selects correct detail")
	var reloaded = PROFILE.new(scratch + "runtime-wallet.json")
	check(reloaded.level_of("blueprints", "bp_volley") == 1, "screen transaction survives reload")
	hub._select_tab("hearth")
	await settle()
	var pity_button = find_button(hub, hub._pt("pity"))
	await click(pity_button.get_global_rect().get_center())
	check(hub.active_tab == "pity", "native pity tab opens")
	check(find_button(hub, hub._v("visit_facilities", {"facility":hub._name("facilities","rune_altar")})) != null, "locked pity displays altar shortcut")
	await click(Vector2(590, 518))
	check(hub.active_tab == "facilities" and hub.selected_id == "rune_altar", "locked pity shortcut selects rune altar")
	await click(Vector2(1100,480))
	await click(Vector2(1100,480))
	hub._select_tab("pity")
	await settle()
	check(wallet.level_of("facilities", "rune_altar") == 2, "altar purchased twice and pity unlocks")
	check(hub._pity_ids().size() == 4, "pity renders three parts and one core from source")
	var item: String = hub._pity_ids()[0]
	var count = wallet.data.materials[item]
	var fragments = wallet.data.materials.rare_rune_fragment
	quote = wallet.quote("pity", item)
	# Click the explicit exchange action by source-generated localized text.
	var exchange = find_button(hub, hub._v("exchange_btn", {"cost": quote.materials.rare_rune_fragment}))
	check(exchange != null and not exchange.disabled, "pity card action is enabled from current quote")
	if exchange != null:
		await click(exchange.get_global_rect().get_center())
	check(wallet.data.materials[item] == count + 1 and wallet.data.materials.rare_rune_fragment == fragments - quote.materials.rare_rune_fragment, "native pity exchange subtracts actual fragments and grants selected part")
	hub._select_tab("forge")
	hub._select_item("blueprints", "bp_volley")
	await settle()
	var denied = find_button(hub, hub.words.get_text("ui.result.village.blueprint_owned"))
	check(denied != null and denied.disabled, "owned blueprint cannot be purchased twice")
	check(not visible_prose(hub).contains(hub._v("needs")), "owned blueprint hides cost section")
	wallet.data.borg_blueprints.erase("bp_volley")
	wallet.data.gold = 0
	wallet.data.materials.slime_gel = 0
	hub.refresh()
	await settle()
	denied = find_button(hub, hub._v("insufficient_materials"))
	check(denied != null and denied.disabled, "insufficient materials is visibly disabled")
	wallet.data.materials.slime_gel = 6
	hub.refresh()
	await settle()
	check(wallet.quote("blueprints","bp_volley").status == "ok", "zero gold does not block blueprint")
	wallet.data.codex_kills = {"charging_stag": 17, "horn_boar": 6, "miniboss_briar_alpha": 2, "borg": 1, "moonlit_antlers": 3}
	hub._select_tab("codex")
	await settle()
	check(hub._codex_entries().size() == 3 and hub._kill_count("charging_stag") == 17 and hub._kill_count("horn_boar") == 6, "enemy filter uses three meadow combat IDs and real kill dictionary")
	check(hub._drops_for("enemies", "horn_boar")[0].id == "boar_tusk", "boar combat/source alias resolves tusk drop")
	check(hub._drops_for("enemies", "briar_wolf")[0].id == "briar_fang", "hound codex includes harvested fangs")
	hub._select_filter(1)
	await settle()
	check(hub._codex_entries().size() == 1 and hub._drops_for("minibosses", "miniboss_briar_alpha")[0].amount == "× 2", "meadow miniboss filter uses actual guaranteed fragment count")
	hub._select_filter(2)
	await settle()
	check(hub._codex_entries().size() == 3 and hub._kill_count("moonlit_antlers") == 3, "Borg filter has boss plus two parts and recorded breaks")
	check(hub._drops_for("parts", "moonlit_antlers")[0].amount == "× 1–2", "part codex reads true encounter drop range")
	await key(KEY_ESCAPE)
	check(hub.active_tab == "hearth" and hub.visible, "Escape from subtab returns to hearth")
	hub._toggle_inventory()
	await settle()
	check(hub.inventory_open and hub._modal != null, "inventory popover opens")
	before = wallet.data.duplicate(true)
	hub._purchase("weapons", "starlight_dagger")
	check(wallet.data == before, "inventory modal blocks background transactions")
	await key(KEY_ESCAPE)
	check(not hub.inventory_open and hub.visible, "Escape closes inventory without leaving hub")
	for locale in ["en", "ko"]:
		hub.words = WORDS.new(locale)
		for kind in ["weapons", "armors", "facilities"]:
			for id in wallet.recipes[kind]:
				wallet.data[wallet.LEVEL_FIELDS[kind]][id] = wallet.recipes[kind][id].size()
		for tab in ["forge", "facilities", "pity", "codex"]:
			hub._select_tab(tab)
			await settle()
			check(hub._flash.get_global_rect() == Rect2(944,80,312,440), locale + " " + tab + " fixed detail bounds")
			check(not visible_prose(hub).contains("ui.") and not visible_prose(hub).contains("{lv}"), locale + " " + tab + " contains resolved localized prose")
			if tab in ["forge", "facilities"]:
				for kind in (["blueprints"] if tab == "forge" else ["facilities"]):
					for id in wallet.recipes[kind]:
						hub._select_item(kind,id)
						await settle()
						check(layout_issues(hub).is_empty(), locale + " max effects layout " + kind + "." + id + " " + str(layout_issues(hub)))
	hub._select_tab("guild")
	await settle()
	var quest := hub.find_child("Quest_borg", true, false) as Button
	check(quest != null, "Training quest stays available after refresh")
	quest.pressed.emit()
	check(wallet.data.accepted_hunt == "borg" and hub.visible, "Accepting the hunt commits without leaving the drawer")
	var signal_events: Array = []
	hub.open(wallet, WORDS.new("en"))
	await settle()
	check(hub.tutorial_step == -1, "persisted tutorial is not shown again")
	hub.back_to_result.connect(func(): signal_events.append("back"))
	await key(KEY_ESCAPE)
	check(signal_events == ["back"], "Escape at hearth sends back_to_result for root-owned transition")
	print("RESULT assertions=%d failures=%d" % [assertions, failures.size()])
	Scratch.clear(scratch)
	quit(0 if failures.is_empty() else 1)

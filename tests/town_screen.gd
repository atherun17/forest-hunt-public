extends "village_screen.gd"
# New port coverage is reported separately from the retained 80-assertion baseline.

const NPCDialogue := preload("res://village_dialogue.gd")

func run() -> void:
	root.size = Vector2i(1280,720)
	root.content_scale_size = Vector2i(1280,720)
	wallet = PROFILE.new(scratch + "new-ui-wallet.json")
	wallet.data = wallet._normalize({})
	wallet.data.gold = 20000
	for id in wallet.data.materials:
		wallet.data.materials[id] = 1000
	wallet.set_tutorial_seen()
	hub = HUB.new()
	root.add_child(hub)
	hub.open(wallet, WORDS.new("en"))
	await settle()
	check(hub.TABS == ["market","forge","guild","inn","hearth"] and hub.selected_difficulty == "normal", "ordered places and default typed stage")
	for locale in ["en","ko"]:
		hub.words = WORDS.new(locale)
		for i in hub.TABS.size():
			await click(Vector2(134,112+i*84))
			var place = str(hub.TABS[i])
			write_geometry(locale,place)
			check(hub.active_tab == place and hub.active_place == place, locale + " native navigation " + place)
			check(layout_issues(hub).is_empty(), locale + " place layout " + place + " " + str(layout_issues(hub)))
			check(not visible_prose(hub).contains("port.places.") and visible_prose(hub).contains(hub._pt("places." + place + ".role")) and not visible_prose(hub).contains("{name}") and not hub._name("places",place).is_empty(), locale + " resolved place prose " + place)
	hub.words = WORDS.new("en")
	hub._select_tab("market")
	await settle()
	var old_gold = wallet.data.gold
	var count = wallet.stock("slime_gel")
	await click(Vector2(1027,480))
	check(wallet.stock("slime_gel") == count+1 and wallet.data.gold == old_gold-8, "native material buy saves exact wallet")
	await click(Vector2(1173,480))
	check(wallet.stock("slime_gel") == count and wallet.data.gold == old_gold-6, "native material sale saves exact proceeds")
	check(visible_prose(hub).contains(hub._pt("trade_saved")), "market shows localized saved feedback")
	var tonic = find_button(hub, hub._name("market","trail_tonic"))
	reveal(tonic)
	await settle()
	await click(tonic.get_global_rect().get_center())
	check(hub.selected_kind == "market" and hub.selected_id == "trail_tonic", "native tonic card opens usable item detail")
	await click(Vector2(1027,480))
	check(wallet.stock("trail_tonic") == 1, "native tonic purchase grants saved bottle")
	await click(Vector2(1100,422))
	check(wallet.data.queued_consumable == "trail_tonic" and wallet.stock("trail_tonic") == 1, "native tonic preparation saves reservation")
	var sale = find_button(hub,hub._pt("sell",{"cost":7}))
	check(sale != null and sale.disabled, "reserved final bottle cannot be sold through UI")
	hub._toggle_inventory()
	await settle()
	var before: Dictionary = wallet.data.duplicate(true)
	hub._service_action("market_buy","trail_tonic")
	check(wallet.data == before and visible_prose(hub).contains(hub._name("market","trail_tonic")), "inventory lists tonic and blocks service callback")
	await key(KEY_ESCAPE)
	await click(Vector2(134,112 + 84 * hub.TABS.find("inn")))
	var meat = wallet.stock("wardens_vine_tail")
	await click(Vector2(1100,480))
	check(wallet.data.queued_meal == "hunter_stew" and wallet.stock("wardens_vine_tail") == meat-1, "native inn cooking consumes hunter ingredient and saves next-run meal")
	check(find_button(hub,hub._pt("meal_queued")).disabled, "inn disables already prepared meal")
	check(PROFILE.new(wallet._path).data.queued_meal == "hunter_stew", "native cooked meal survives reload")
	await click(Vector2(134,112 + 84 * hub.TABS.find("forge")))
	var first: String = hub.forge_entries()[0].id
	check(hub.selected_kind == "blueprints" and hub.selected_id == first, "Kyle forge initially selects an available blueprint")
	old_gold = wallet.data.gold
	var recipe: Dictionary = wallet.quote("blueprints", first)
	var stocks: Dictionary = wallet.data.materials.duplicate(true)
	await click(Vector2(1100,480))
	check(wallet.level_of("blueprints", first) == 1 and wallet.data.gold == old_gold, "native blueprint unlock costs zero gold")
	for id in recipe.materials:
		check(wallet.stock(id) == stocks[id] - recipe.materials[id], "native unlock charges exact material " + id)
	for locale in ["en","ko"]:
		hub.words = WORDS.new(locale)
		hub._select_item("blueprints",first)
		await settle()
		var owned = find_button(hub,hub.words.get_text("ui.result.village.blueprint_owned"))
		check(layout_issues(hub).is_empty() and owned != null and owned.disabled, locale + " unlocked blueprint layout and disabled action")
	hub.words = WORDS.new("en")
	await click(Vector2(134,112 + 84 * hub.TABS.find("hearth")))
	check(visible_prose(hub).contains(hub._pt("respawn")), "hearth identifies Sera respawn facility")
	var maintain = find_button(hub,hub._pt("facilities"))
	await click(maintain.get_global_rect().get_center())
	check(hub.active_tab == "facilities" and hub.active_place == "hearth" and hub.selected_id == "rune_altar", "hearth facility shortcut focuses correct upgrade")
	hub._select_tab("forge")
	await settle()
	await click(Vector2(742,118))
	check(hub.active_tab == "codex" and hub._codex_entries().size() > 0, "compendium reachable from Kyle workshop")
	hub._select_tab("guild")
	await settle()
	var accepted_before: String = wallet.data.accepted_hunt
	var notice_before: String = hub._notice_key
	for id in ["mirage", "ark_04", "seal_room"]:
		var locked := hub.find_child("Quest_" + id, true, false) as Button
		check(locked != null and locked.disabled and not wallet.accept_hunt(id), "Next Story quest is visible and unavailable: " + id)
		if locked != null:
			await click(locked.get_global_rect().get_center())
	check(wallet.data.accepted_hunt == accepted_before and hub._notice_key == notice_before,
		"Clicking a locked row leaves the wallet and notice alone")
	var quest := hub.find_child("Quest_borg", true, false) as Button
	check(quest != null and not quest.disabled, "The meadow training quest is available")
	quest.pressed.emit()
	check(wallet.data.accepted_hunt == "borg" and hub.visible, "Accepting a quest saves it and leaves the board open")
	check(wallet.data.queued_meal == "hunter_stew" and wallet.data.queued_consumable == "trail_tonic", "The standalone drawer leaves preparation to the game")
	var run: Dictionary = wallet.consume_prepared()
	check(float(run.meal.max_hp_flat + run.tonic.max_hp_flat) == 40 and float(run.meal.armor_flat) == 1 and wallet.stock("trail_tonic") == 0,
		"The gameplay transaction consumes the prepared meal and tonic")
	hub.open(wallet,WORDS.new("en"),"hearth")
	await settle()
	check(hub.active_tab == "hearth" and hub.active_place == "hearth", "explicit respawn arrival opens hearth")
	hub.open(wallet,WORDS.new("en"),"invalid")
	await settle()
	check(hub.active_tab == "hearth", "invalid arrival falls back to hearth")
	hub.can_return_to_result = false
	var back_events: Array = []
	hub.back_to_result.connect(func(): back_events.append("back"))
	await key(KEY_ESCAPE)
	check(back_events.is_empty() and hub.visible, "hearth back respects absence of result")
	wallet.data.seen_village_tutorial = false
	hub.open(wallet,WORDS.new("en"),"hearth")
	await settle()
	for step in 3:
		check(hub.active_tab == ["hearth","forge","guild"][step] and visible_prose(hub).contains(hub._pt("tutorial.step%d_title" % (step+1))), "tutorial title and focused destination agree step " + str(step+1))
		before = wallet.data.duplicate(true)
		hub._service_action("cook","hunter_stew")
		hub._choose_difficulty("easy")
		check(wallet.data == before, "tutorial blocks new services and departure step " + str(step+1))
		await click(hub._tutorial_next.get_global_rect().get_center())
	check(hub.active_tab == "guild" and hub.tutorial_step == -1, "tutorial finishes at actual departure destination")
	check_facility_greetings()
	check_authored_npc_dialogue()
	print("RESULT new_ui_assertions=%d failures=%d" % [assertions,failures.size()])
	Scratch.clear(scratch)
	quit(0 if failures.is_empty() else 1)


func check_facility_greetings() -> void:
	var locale := "en"
	var path := scratch + "greetings-" + locale + ".json"
	var text := WORDS.new(locale)
	var fresh := PROFILE.new(path)
	check(fresh.remember_difficulty("normal", true), locale + " saves before any greetings")
	var profile := PROFILE.new(path)
	for place: String in hub.TABS:
		hub.open_at(profile, text, place)
		check(not profile.has_seen_facility_greeting(place), locale + " remains unvisited before Talk " + place)
		var key := "port.town.line." + place
		var first := text.get_text(key)
		var again := text.get_text(key + ".again")
		check(not first.is_empty() and not again.is_empty() and first != again, locale + " distinct greeting lines " + place)
		check(hear_greeting() and visible_prose(hub).contains(first), locale + " first greeting " + place)
		hub.refresh()
		check(visible_prose(hub).contains(first), locale + " first greeting survives refresh " + place)
		hub._close_dialogue()
		hub._back()
		profile = PROFILE.new(path)
		hub.open_at(profile, text, place)
		check(hear_greeting() and visible_prose(hub).contains(again), locale + " return greeting after reload " + place)
		hub._close_dialogue()
		hub._back()
	var legacy_path := scratch + "legacy-greetings.json"
	var file := FileAccess.open(legacy_path, FileAccess.WRITE)
	file.store_string('{"gold":17}')
	file.close()
	var legacy := PROFILE.new(legacy_path)
	for place: String in hub.TABS:
		hub.open_at(legacy, WORDS.new("ko"), place)
		check(hear_greeting() and hub.dialogue.scene.npc_situation == "idle", "legacy save return greeting " + place)
		hub._close_dialogue()
		hub._back()
	check(legacy.data.gold == 17, "legacy wallet remains intact")
	var dawn := PROFILE.new(scratch + "dawn-greetings.json")
	hub.dawn_dialogue = "borg"
	hub.open_at(dawn, WORDS.new("ko"), "hearth")
	var hint: String = hub._t("ui.day_clock.first_hunt_talk", {"target": hub.words.hunt_name("borg")})
	check(hear_greeting() and visible_prose(hub).contains(hint) and not dawn.has_seen_facility_greeting("hearth"), "first hunt hint precedes the regular wardstone greeting")
	(hub.find_child("DialogueSkip", true, false) as Button).pressed.emit()
	check(hear_greeting() and hub.dialogue.scene.npc_situation == "first", "regular wardstone greeting stays fresh after the hint")
	hub._close_dialogue()
	hub._back()


func check_authored_npc_dialogue() -> void:
	var original := ProjectSettings.globalize_path("res://").path_join("../docs/story/npc_lines_ko.json")
	var authored: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(original))
	var npc_by_place := {"market": "merchant", "forge": "kyle", "guild": "valen", "inn": "lina", "hearth": "sera"}
	var text := WORDS.new("ko")
	for place: String in hub.TABS:
		var source: Dictionary = authored[npc_by_place[place]]
		var packaged: Dictionary = NPCDialogue.NPC_LINES.data[npc_by_place[place]]
		check(packaged.size() == 6 and packaged.keys().all(func(key: String) -> bool: return packaged[key] == source[key]),
			"Story source and packaged lines match for " + place)
		var path := scratch + "npc-" + place + ".json"
		var profile := PROFILE.new(path)
		hub.open_at(profile, text, place)
		var greeting := hub.find_child("FacilityGreeting", true, false) as Label
		check(greeting != null and greeting.tooltip_text == source.open_facility and not profile.has_seen_facility_greeting(place),
			"Facility opens with the authored service line before Talk: " + place)
		check_npc_lines("first", source.first)
		check(profile.has_seen_facility_greeting(place), "Introduction records completion: " + place)
		check_npc_lines("idle", [source.idle[0]])
		check_npc_lines("idle", [source.idle[1]])
		check(profile.complete_run(true, "meadow") and profile.complete_run(false, "meadow"), "First fall survives a later clear")
		hub.open_at(PROFILE.new(path), text, place)
		check_npc_lines("after_first_death", source.after_first_death)
		check_npc_lines("idle", [source.idle[2]])
		check(hub.profile.store_run_rewards(0, {}, {profile.boss_id: 1}), "Boss reward saves: " + place)
		hub.open_at(PROFILE.new(path), text, place)
		check_npc_lines("after_borg", source.after_borg)
		check_npc_lines("idle", [source.idle[3 % source.idle.size()]])
		hub._back()


func check_npc_lines(situation: String, lines: Array) -> void:
	var opened := hear_greeting()
	check(opened and hub.dialogue.scene.get("npc_situation") == situation, "Talk selects " + situation)
	if not opened:
		return
	for line: String in lines:
		var current := hub.find_child("DialogueLine", true, false) as Label
		check(current != null and current.text.replace("\u2060", "") == line, "Drawn NPC line matches " + situation)
		hub._advance_dialogue()
	check(not hub.reading_dialogue, "Dialogue returns to facility after " + situation)


func hear_greeting() -> bool:
	var talk := hub.find_child("Talk", true, false) as Button
	if talk == null:
		return false
	talk.pressed.emit()
	return hub.reading_dialogue


func write_geometry(locale: String, place: String) -> void:
	var f = FileAccess.open(Scratch.artifact_dir(scratch) + "geometry-" + locale + "-" + place + ".json",FileAccess.WRITE)
	f.store_string(JSON.stringify({"viewport":[1280,720],"buttons":button_geometry(hub)},"\t"))
	f.close()


func button_geometry(node: Node) -> Array:
	var result: Array = []
	for child in node.get_children():
		if child is Button:
			var rect: Rect2 = child.get_global_rect()
			var clip := Rect2(0,0,1280,720)
			var ancestor = child.get_parent()
			while ancestor != null:
				if ancestor is ScrollContainer:
					clip = clip.intersection(ancestor.get_global_rect())
				ancestor = ancestor.get_parent()
			result.append({"text":child.text,"tooltip":child.tooltip_text,"rect":[rect.position.x,rect.position.y,rect.size.x,rect.size.y],"center":[rect.get_center().x,rect.get_center().y],"fully_visible":clip.encloses(rect),"disabled":child.disabled})
		result.append_array(button_geometry(child))
	return result

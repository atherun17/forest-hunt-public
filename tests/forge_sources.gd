extends SceneTree

const Hub = preload("res://village_screen.gd")
const Profile = preload("res://village_profile.gd")
const Words = preload("res://village_text.gd")
const Slice = preload("res://mb/mb_c17_loadout.gd")
const Scratch = preload("test_scratch.gd")
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks += 1
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		failures += 1

func has_text(node: Node, value: String) -> bool:
	for label in node.find_children("*", "Label", true, false):
		if label.text.replace("\u2060", "") == value:
			return true
	return false

func run() -> void:
	root.size = Vector2i(1280, 720)
	root.content_scale_size = root.size
	var scratch := Scratch.create("forge-sources")
	var p := Profile.new(scratch + "save.json")
	p.data.seen_village_tutorial = true
	p.data.gold = 0
	p.data.materials.slime_gel = 6
	p.data.materials.shattered_moon_antler = 2
	var hub := Hub.new()
	root.add_child(hub)
	for lang in ["ko", "en"]:
		var words := Words.new(lang)
		hub.open_at(p, words, "forge")
		await process_frame
		var rows := hub.forge_entries()
		check(rows[0].id == "bp_volley" and rows[0].ready, lang + " affordable item first, across recipe kinds")
		check(hub.selected_id == "bp_volley", lang + " initial selection is first available")
		var entries := hub.get_node("FacilityDrawer/Entries").get_child(0)
		check(entries.get_child(0).accessibility_name == hub._name("blueprints", "bp_volley"), lang + " visible drawer order follows quote")
		var blocked_seen := false
		var count := 0
		for row in rows:
			if not row.ready:
				blocked_seen = true
			check(not (blocked_seen and row.ready), "all ready precede blocked")
			count += 1
		check(count == p.recipes.blueprints.size(), "all recipes exactly once")
		hub._select_item("blueprints", "bp_tusk_blade")
		var boar := hub.material_source("boar_tusk")
		check(boar.contains(hub._name("stages", "meadow")) and boar.contains(hub._name("enemies", "horn_boar")), "boar source names actual region and enemy")
		await process_frame
		await process_frame
		var details := hub.get_node("FacilityDrawer/Details") as ScrollContainer
		check(has_text(details, boar), lang + " shortage shows source in real forge drawer")
		for label in details.find_children("*", "Label", true, false):
			if label.text.replace("\u2060", "") == boar:
				check(details.get_global_rect().encloses(label.get_global_rect()), lang + " first source visible without scrolling")
		var tusk_source := hub.material_source("shattered_moon_antler")
		var part := hub._name("parts", "moonlit_antlers")
		var short_boss := words.get_text("port.hunt_targets.borg.short")
		check(tusk_source == hub._name("stages", "meadow") + " · " + words.get_text("ui.r4.source_break", {"boss": short_boss, "part": part}), lang + " short boss name without duplicate title")
		check(tusk_source.count(part) == 1, lang + " boss part appears once")
		check(hub.material_source("mossy_rune_carapace").contains(hub._name("parts", "ancient_moss_carapace")), "carapace source uses actual break reward")
		check(hub.material_source("spore_sac") == hub._name("places", "market"), "legacy unavailable enemy points to market")
		for kind in ["blueprints"]:
			for recipe in p.recipes[kind].values():
				for level in recipe:
					for id in level.materials:
						check(hub.material_source(id) != words.get_text("ui.r4.source_unknown"), "known recipe source " + id)
		for blueprint in Slice.DATA.data.pool.blueprints.values():
			for id in blueprint.cost:
				check(hub.material_source(id) != words.get_text("ui.r4.source_unknown"), "known blueprint source " + id)
		p.data.materials.boar_tusk = 6
		hub.refresh()
		check(hub.forge_entries().any(func(row): return row.id == "bp_tusk_blade" and row.ready), "newly affordable blueprint joins ready group")
		check(not has_text(hub.get_node("FacilityDrawer/Details"), boar), "satisfied ingredient hides shortage source")
		hub._purchase("blueprints", "bp_tusk_blade")
		check(p.level_of("blueprints", "bp_tusk_blade") == 1 and p.stock("boar_tusk") == 0, "real purchase consumes stock")
		check(hub.forge_entries()[0].id == "bp_volley", "after purchase newly blocked item moves below affordable")
		check(hub.selected_id == "bp_tusk_blade", "selection stays on purchased blueprint after reorder")
		p.data.materials.slime_gel = 6
		hub.refresh()
		await process_frame
		var blueprint_button: Button
		for button in hub._page.find_children("*", "Button", true, false):
			if button.text == ("Combat stock & blueprints" if lang == "en" else "전투용품 · 도안"):
				blueprint_button = button
				break
		check(blueprint_button != null, lang + " blueprint access exists")
		if blueprint_button != null:
			check(not blueprint_button.get_global_rect().intersects(hub._page.get_node("MainAction").get_global_rect()), "blueprint access does not overlap upgrade button")
			blueprint_button.pressed.emit()
			await process_frame
			var overlay := hub._page.get_node_or_null("BorgBlueprints")
			check(overlay != null, lang + " blueprint button opens real overlay")
			var buttons := overlay.find_children("*", "Button", true, false)
			check(buttons.size() > 0 and not buttons[0].disabled and buttons[0].text.contains(hub._name("materials", "slime_gel")), lang + " affordable blueprint first")
			check(has_text(overlay, tusk_source), lang + " blueprint source without repeated material prefix")
		p.data.materials.slime_gel = 6
		p.data.borg_blueprints.erase("bp_tusk_blade")
		p.data.materials.shattered_moon_antler = 2
		p.data.gold = 0
		hub.visited_place = ""
		hub.open(p, words, "forge")
		check(hub.selected_id == "bp_volley", "full-screen forge selects first available")
		hub._select_item("blueprints", "bp_tusk_blade")
		check(has_text(hub._page, boar), "full-screen forge shows missing source too")
		hub.visited_place = "forge"
	hub.purchase_sound.stop()
	hub.purchase_sound.stream = null
	await create_timer(0.7).timeout
	hub.free()
	await process_frame
	Scratch.clear(scratch)
	print("FORGE SOURCES checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)

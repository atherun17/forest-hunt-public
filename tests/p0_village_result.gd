extends SceneTree

const Arena := preload("res://game.gd")
const Profile := preload("res://village_profile.gd")
const Words := preload("res://village_text.gd")
const Scratch := preload("test_scratch.gd")
const REGION_KEY := "port.stages.reedwood.name"

var checks := 0
var failures := 0
var scratch := ""
var output := ""

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func arena(lang: String, file: String) -> Arena:
	var game := Arena.new()
	game.form_progression = true
	game.profile = Profile.new(scratch.path_join(file), true)
	game.words = Words.new(lang)
	game.audio.playback_enabled = false
	game.profile.data.first_expedition_settled = true
	Arena.selected_difficulty = "normal"
	Arena.launch_next_run = true
	root.add_child(game)
	if game.mode == Arena.Mode.PICK_WEAPON:
		game.form_ui._pick_weapon("sword")
	game.set_physics_process(false)
	game.elapsed = 80.0
	return game

func suggestion_nodes(game: Arena) -> Array[Node]:
	return game.hud.screens.sheet.find_children("Suggestion?", "Label", true, false)

func photo(file: String) -> void:
	if output.is_empty() or DisplayServer.get_name() == "headless":
		return
	await create_timer(1.3).timeout
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(output.path_join(file)) == OK, "capture " + file)

func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output="):
			output = arg.trim_prefix("--output=")
	root.size = Vector2i(1280, 720)
	root.content_scale_size = root.size
	scratch = Scratch.create("p0-village-result")
	var Slice := Profile.Slice
	for lang: String in ["ko", "en"]:
		var game := arena(lang, lang + "-affordable.json")
		var profile := game.profile
		check(profile.quote("blueprints", "bp_volley").status == "insufficient_materials", lang + " no gold can replace missing materials")
		game.earn_gold(350)
		game.reward_material("slime_gel", 6, game.hero.position)
		game.reward_material("boar_tusk", 6, game.hero.position)
		game.reward_material("shattered_moon_antler", 2, game.hero.position)
		game.reward_material("warden_hound_core", 1, game.hero.position)
		game.record_event("boss_kill", "borg")
		game.camp.spend_health(1.0)
		check(game.result_saved and profile.data.gold == 0 and profile.stock("boar_tusk") == 6 and game.hud.gold_earned == 350, lang + " earned gold shown but only materials survive loss")
		await process_frame
		var labels := suggestion_nodes(game)
		var expected := ["bp_volley", "bp_alpha", "bp_tusk_blade"]
		check(labels.size() == 3, lang + " result caps available blueprints at three")
		for i in mini(labels.size(), expected.size()):
			var id: String = expected[i]
			var offer := profile.quote("blueprints", id)
			var label := labels[i] as Label
			var name := Slice.label(Slice.DATA.data.pool.blueprints[id].unlocks[0], lang == "en")
			check(offer.status == "ok" and offer.cost == 0 and label.text.replace("\u2060", "").contains(name), lang + " result row corresponds to affordable material-only blueprint")
			var paragraph := TextParagraph.new()
			paragraph.width = label.size.x
			paragraph.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND
			paragraph.add_string(label.text, label.get_theme_font("font"), label.get_theme_font_size("font_size"))
			check(paragraph.get_line_count() <= label.max_lines_visible and paragraph.get_size().y <= label.size.y, lang + " suggestion wraps within its row")
		check(game.first_acquisitions.get("region:reedwood") == game.words.get_text(REGION_KEY), lang + " results record the localized first region unlock")
		await photo("result-" + lang + ".png")
		game.restart()
		if game.mode == Arena.Mode.PICK_WEAPON:
			game.form_ui._pick_weapon("sword")
		game.town.start(game.words, "forge")
		game.hero.global_position = game.town.ground.get_node("forge_access").global_position
		game.open_visit("forge")
		await process_frame
		check(game.hub.visible and game.hub.selected_kind == "blueprints" and game.hub.selected_id == "bp_volley", lang + " normal forge starts with affordable blueprint")
		if game.hub.visible:
			await photo("forge-" + lang + ".png")
			var action := game.hub._page.get_node_or_null("MainAction") as Button
			check(action != null and not action.disabled, lang + " blueprint action usable with zero gold")
			if action != null:
				action.pressed.emit()
			check(profile.data.borg_blueprints.get("bp_volley") == true and profile.stock("slime_gel") == 0 and profile.data.gold == 0, lang + " real forge transaction consumes materials only")
			await photo("forge-unlocked-" + lang + ".png")
			check(Profile.new(profile._path).data.borg_blueprints.has("bp_volley"), lang + " unlocked blueprint survives reload")
			check("volley" in Slice.available(profile.data.borg_blueprints.keys()).cards, lang + " unlocked card enters next run pool")
		game.free()
		paused = false
		game = arena(lang, lang + "-closest.json")
		game.earn_gold(100)
		game.reward_material("slime_gel", 5, game.hero.position)
		game.finish(false)
		labels = suggestion_nodes(game)
		var missing := game.words.get_text("ui.result.village.material", {"name": game.words.get_text("materials.slime_gel.name"), "n": 1})
		var next := game.words.get_text("ui.result.village.next", {"item": Slice.label("volley", lang == "en"), "missing": missing})
		check(game.result_saved and game.profile.data.gold == 0 and game.profile.stock("slime_gel") == 5, lang + " failed run retains material only")
		check(labels.size() == 1 and labels[0].text.replace("\u2060", "") == next, lang + " closest goal shows exact material shortage")
		await photo("result-closest-" + lang + ".png")
		game.free()
		paused = false

	var focused := arena("en", "all-blueprints.json")
	for id: String in Slice.DATA.data.pool.blueprints:
		focused.profile.data.borg_blueprints[id] = true
	var completed := preload("res://result_village.gd").suggestions(focused.profile, focused.words)
	check(completed.size() == 1 and completed[0] == "All blueprints unlocked.", "fully unlocked blueprint pool gives accurate result line")
	focused.free()
	paused = false

	var blocked := scratch.path_join("blocked.json")
	DirAccess.make_dir_absolute(blocked)
	var game := arena("ko", "blocked.json")
	game.finish(true)
	check(not game.result_saved and game.hud.save_failed and suggestion_nodes(game).is_empty(), "save failure does not show unsettled suggestions")
	game.free()
	DirAccess.remove_absolute(blocked)
	Scratch.clear(scratch)
	print("p0_village_result checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))

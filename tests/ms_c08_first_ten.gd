extends SceneTree

const Game := preload("res://game.gd")
const Scratch := preload("test_scratch.gd")
const KoreanWrap := preload("res://ui/korean_wrap.gd")
const WorldLabels := preload("res://world_labels.gd")
const SCREENS := [Vector2i(1280, 720), Vector2i(1600, 720), Vector2i(1440, 648)]
const PHONE_INSETS := Vector4(64, 24, 32, 24)

var failures := 0
var checks := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", description)


func run() -> void:
	check_wrap()
	var scratch := Scratch.create("ms-c08")
	root.content_scale_size = SCREENS[0]
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	for i in SCREENS.size():
		root.size = SCREENS[i]
		await process_frame
		var game := preload("res://main.tscn").instantiate() as Game
		game.rng.seed = 467
		game.profile = Game.Profile.new(scratch.path_join("%d.json" % i))
		game.words = Game.VillageText.new("ko")
		game.audio.playback_enabled = false
		Game.launch_next_run = true
		root.add_child(game)
		game.set_physics_process(false)
		game.hud.focus_pause_ready = false
		var host = game.form_controls
		check(game.mode == Game.Mode.PLAYING and game.form_ui.chooser == null
			and game.blade.weapon_id == "sword" and host.runner.actions.spec(host.HERO, "0").card == "crosscut",
			"normal new run enters Brent with a sword and Crosscut")
		game.touch_controls.set_arena_touch(true)
		await process_frame
		if i == 2:
			game.hud.fit_safe_area(PHONE_INSETS)
		await settle(game)
		check(game.hud.artifacts_rect().size.y == 62, "empty artifact slots are folded")
		var brent := game.camera.unproject_position(game.hero.global_position)
		check(Rect2(Vector2.ZERO, root.get_visible_rect().size).has_point(brent), "Brent arrival is in view")
		check_layout(game, "%s Brent" % SCREENS[i])
		check_world_label_culling(game)
		game.town._interact("guild")
		if not game.hub.reading_dialogue:
			game.hub._open_dialogue()
		var line := game.hub.find_child("DialogueLine", true, false) as Label
		check(line != null and line.text.contains(KoreanWrap.JOINER)
			and line.autowrap_mode == TextServer.AUTOWRAP_WORD, "guild greeting uses word-only wrapping")
		game.close_visit()
		# Use the meadow camera and advance the real combat and wave simulation.
		game.hero.position = Game.FieldMap.world(Vector2(24, -16))
		game.camera.position = game.field_camera_target(game.hero.position)
		game.forest.stream_at(game.hero.position)
		for target: int in [10, 40, 120]:
			while game.elapsed < target:
				if game.mode == Game.Mode.CHOOSING and paused and not game.choices.is_empty():
					game.choose_upgrade(0)
				elif game.mode == Game.Mode.PLAYING and not paused:
					game.step_simulation(1.0 / 60.0)
				else:
					break
			check(game.mode == Game.Mode.PLAYING and absf(game.elapsed - target) < 0.025, "live hunt reaches %d seconds" % target)
			await settle(game)
			check_layout(game, "%s hunt %ds" % [SCREENS[i], target])
		check(game.hud.camp_hud.edge_shown, "offscreen Wardstone uses its compass")
		host.acquire("moss_charm")
		check(host.change_slice_artifact("moss_charm", 0) and host.equipped_slice_artifacts == ["moss_charm", "", "", ""],
			"first artifact appears in the equipped slot")
		await settle(game)
		check(game.hud.artifacts_rect().size.y == 103, "first pickup unfolds the artifact row")
		check_layout(game, "%s artifact pickup" % SCREENS[i])
		game.free()
	Scratch.clear(scratch)
	print("MS_C08_FIRST_TEN %d/%d checks" % [checks - failures, checks])
	quit(1 if failures else 0)


func settle(game: Game) -> void:
	game.sync_hud()
	for frame in 3:
		await process_frame


func check_layout(game: Game, sample: String) -> void:
	var hud := game.hud
	var plates := hud.field_plates()
	var plate_hits := 0
	for i in plates.size():
		for j in range(i + 1, plates.size()):
			if plates[i].intersects(plates[j]):
				plate_hits += 1
				printerr(sample, " intersecting HUD plates ", plates[i], " / ", plates[j])
	var label_hits := 0
	var labels := hud.wave_hud.world_plates.duplicate()
	var backlog := hud.camp_hud.backlog_label
	if backlog.is_visible_in_tree():
		labels.append(backlog.get_rect())
	var inverse := hud.get_global_transform_with_canvas().affine_inverse()
	var viewport_bounds := root.get_visible_rect()
	for label: Label3D in get_nodes_in_group(WorldLabels.GROUP):
		var screen_box := WorldLabels.screen_rect(label, game.camera)
		if label.is_visible_in_tree() and label.layers != 0 and viewport_bounds.intersects(screen_box):
			labels.append(inverse * screen_box)
	for bounds: Rect2 in labels:
		for plate in plates:
			if bounds.intersects(plate):
				label_hits += 1
				printerr(sample, " intersecting nameplate ", bounds, " / ", plate)
	var captions := [hud.move_caption(), hud.artifact_wallet_caption(game.artifact_gold())]
	for slot in 4:
		captions.append(game.form_ui.skill_caption(slot))
	for control: Node in hud.find_children("*", "Label", true, false):
		if control.is_visible_in_tree():
			captions.append(control.text)
	var keys := RegEx.create_from_string("WASD|F3|\\[I\\]|(?<![A-Za-z0-9])[QERF](?![A-Za-z0-9])")
	var key_hits := 0
	for caption: String in captions:
		key_hits += keys.search_all(caption).size()
	check(plate_hits == 0 and plates.size() >= 9, sample + " HUD plates")
	check(label_hits == 0, sample + " visible nameplates")
	check(key_hits == 0 and not game.form_ui.show_auto_spend(), sample + " touch key captions and debug button")
	print("%s plates=%d label_rects=%d plate_intersections=%d label_intersections=%d touch_keys=%d"
		% [sample, plates.size(), labels.size(), plate_hits, label_hits, key_hits])


func check_world_label_culling(game: Game) -> void:
	var label: Label3D = game.town.labels["guild"]
	var original := label.global_position
	var hud := game.hud
	var camera := game.camera
	var canvas := hud.get_global_transform_with_canvas()
	label.global_position = camera.project_position(canvas * hud.hp_rect().get_center(), 10.0)
	WorldLabels.place(hud, camera, hud.field_plates())
	check(label.layers == 0 and label.get_node("Backing").layers == 0, "overlapping guild sign and backing are both hidden")
	label.global_position = camera.project_position(canvas * (hud.size * Vector2(0.42, 0.56)), 10.0)
	WorldLabels.place(hud, camera, hud.field_plates())
	check(label.layers != 0 and label.get_node("Backing").layers == label.layers, "guild sign returns when clear")
	label.global_position = original


func check_wrap() -> void:
	var raw := "첫날 게시판"
	var joined := KoreanWrap.keep_words(raw)
	check(joined == ("첫%s날 게%s시%s판" % [KoreanWrap.JOINER, KoreanWrap.JOINER, KoreanWrap.JOINER]),
		"joiners protect adjacent Hangul syllables and preserve spaces")
	check(KoreanWrap.keep_words(joined) == joined and KoreanWrap.keep_words("English\n42") == "English\n42",
		"presentation transform is idempotent and keeps English and line breaks")
	var paragraph := TextParagraph.new()
	paragraph.break_flags = TextServer.BREAK_WORD_BOUND | TextServer.BREAK_MANDATORY
	paragraph.width = Game.HUD.SANS.get_string_size("첫날 게시", HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x + 1.0
	paragraph.add_string(joined, Game.HUD.SANS, 24)
	var range := paragraph.get_line_range(1) if paragraph.get_line_count() == 2 else Vector2i.ZERO
	check(joined.substr(range.x, range.y - range.x).replace(KoreanWrap.JOINER, "") == "게시판",
		"Godot shapes the entire Hangul word on the next line")

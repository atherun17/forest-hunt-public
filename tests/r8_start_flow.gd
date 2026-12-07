extends SceneTree

# r8_start_flow: start difficulty dialog (easy/normal, legacy saves, first-run hint, multipliers),
# progressive reveal (dash reveal and rage-based awakening), wave accelerate button + bonus gold,
# far-from-camp warning + minimap ping, and "이번 웨이브" wording.
const Arena := preload("res://game.gd")
const Enemies := preload("res://enemies.gd")
const FieldMap := preload("res://field_map.gd")
const Profile := preload("res://village_profile.gd")
const Text := preload("res://village_text.gd")
const Scratch := preload("test_scratch.gd")

var checks := 0
var fails := 0
var _done := false
var _age := 0.0


func check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		push_error("FAIL " + msg)
		print("FAIL ", msg)


func _initialize() -> void:
	call_deferred("run")


func _process(delta: float) -> bool:
	_age += delta
	if not _done and _age > 45.0:
		push_error("r8_start_flow timed out")
		quit(1)
		return true
	return false


func run() -> void:
	var scratch := Scratch.create("r8-start-flow")

	# 1. Start difficulty dialog on fresh launch (no save -> first run highlights easy, default normal)
	Arena.launch_next_run = false
	Arena.selected_difficulty = "hard"
	var game := Arena.new()
	var p_fresh := Profile.new(scratch + "fresh.json")
	game.profile = p_fresh
	game.audio.playback_enabled = false
	root.add_child(game)
	game.set_physics_process(false)
	await process_frame
	await process_frame

	check(game.mode == Arena.Mode.PLAYING and not paused and game.town.near_id() == "guild", "Fresh launch starts walking beside Valen")
	game.open_visit("guild")
	await process_frame
	await process_frame
	check(game.hub.visible and game.hub.selected_difficulty == "normal", "Guild setup opens with Normal selected")
	var ids: Array[String] = []
	for row: Dictionary in game.difficulty_tiers():
		ids.append(row.id)
	check(ids == ["easy", "normal"], "Only the two configured difficulties are available")
	check(game.difficulty_id == "normal" and Arena.selected_difficulty == "normal", "Stale runtime hard selection normalizes on launch")
	for lang: String in ["ko", "en"]:
		check(Text.new(lang).book.ui.start.tiers.keys() == ids, lang + " has only easy and normal text")
	for id: String in ids:
		var button := game.hub.find_child("Difficulty_" + id, true, false) as Button
		check(button != null and button.is_visible_in_tree() and not button.text.is_empty(), "The native guild picker renders the " + id + " tier")
		if button:
			var font := button.get_theme_font("font")
			var px := button.get_theme_font_size("font_size")
			check(font.get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= button.size.x and font.get_height(px) <= button.size.y, "Tier caption fits: %s, button %s, font %d" % [id, button.size, px])
			check(not button.text.contains(game.words.get_text("ui.start.guild_recommended")), "Fresh start leaves the loss recommendation off")
	game.hub.find_child("Difficulty_easy", true, false).pressed.emit()
	check(game.hub.selected_difficulty == "easy", "Tapping Easy selects it")
	check(game.difficulty_id == "normal" and paused, "The preference leaves the current run unchanged")
	game.close_visit()
	game.camp.spend_health(1.0)
	game.restart()
	check(game.mode == Arena.Mode.PLAYING and not paused and game.hub.recommend_easy, "Game over starts the next run and enables the guild suggestion")
	check(game.difficulty_id == "easy" and is_equal_approx(game.enemy_damage_mult(), 0.75) and is_equal_approx(game.enemy_growth_mult(), 0.85) and is_equal_approx(game.gold_mult(), 2.0),
		"easy applies 0.75 atk, 0.85 growth, 2.0x gold")
	check(Profile.new(scratch + "fresh.json").difficulty_preference("normal") == "easy", "choosing easy persists it on disk")

	# Compare incoming damage and foe HP beyond the 16 m sanctuary, with its mitigation out of range.
	game.hero.position = FieldMap.world(Vector2(24.0, 0.0))
	game.invulnerable = 0.0
	var hp0: float = game.hp
	game.take_damage(20.0)
	check(is_equal_approx(hp0 - game.hp, 15.0), "easy scales incoming damage by 0.75x (%.1f)" % (hp0 - game.hp))
	var easy_foe = game.enemies._spawn(game, "horn_boar")
	var base_boar_hp: float = float(game.enemies_data.horn_boar.hp)
	check(is_equal_approx(easy_foe.hp, roundf(base_boar_hp * 0.85)), "easy scales foe HP by 0.85x (%.1f vs %.1f)" % [easy_foe.hp, roundf(base_boar_hp * 0.85)])
	var camp_hp0: float = game.camp.hp
	game.camp.take_damage(20.0, Vector3(5, 0, 0))
	check(is_equal_approx(camp_hp0 - game.camp.hp, 15.0), "easy scales camp damage by 0.75x (%.1f)" % (camp_hp0 - game.camp.hp))

	game.apply_difficulty("normal")
	check(game.difficulty_id == "normal" and is_equal_approx(game.enemy_damage_mult(), 1.0) and is_equal_approx(game.enemy_growth_mult(), 1.0) and is_equal_approx(game.gold_mult(), 1.0),
		"normal applies 1.0x damage, growth and gold")
	game.invulnerable = 0.0
	hp0 = game.hp
	game.take_damage(20.0)
	check(is_equal_approx(hp0 - game.hp, 20.0), "normal uses base incoming damage (%.1f)" % (hp0 - game.hp))
	var normal_foe = game.enemies._spawn(game, "horn_boar")
	check(is_equal_approx(normal_foe.hp, base_boar_hp), "normal uses base foe HP (%.1f vs %.1f)" % [normal_foe.hp, base_boar_hp])
	camp_hp0 = game.camp.hp
	game.camp.take_damage(20.0, Vector3(5, 0, 0))
	check(is_equal_approx(camp_hp0 - game.camp.hp, 20.0), "normal uses base camp damage")

	var normal_pay: int = game.waves.salary_for(1)
	game.apply_difficulty("easy")
	check(game.waves.salary_for(1) == normal_pay * 2, "Easy doubles raid victory salary")
	game.free()

	# Restarting with the saved preference selects easy in the real menu.
	Arena.selected_difficulty = "normal"
	var g_easy := Arena.new()
	g_easy.profile = Profile.new(scratch + "fresh.json")
	g_easy.audio.playback_enabled = false
	root.add_child(g_easy)
	g_easy.open_visit("guild")
	check(g_easy.difficulty_id == "easy" and g_easy.hub.selected_difficulty == "easy", "saved easy applies on startup and appears selected")
	g_easy.free()

	# A legacy profile loads as normal, and the next selection writes the canonical field.
	Arena.launch_next_run = false
	Arena.selected_difficulty = "easy"
	var legacy_path := scratch + "legacy.json"
	var legacy := FileAccess.open(legacy_path, FileAccess.WRITE)
	legacy.store_string(JSON.stringify({"difficulty_id": "hard", "gold": 37}))
	legacy.close()
	var p_vet := Profile.new(legacy_path)
	check(p_vet.data.difficulty == "normal" and not p_vet.data.has("difficulty_id") and int(p_vet.data.gold) == 37,
		"legacy difficulty_id loads as normal and preserves the wallet")
	check(p_vet._normalize({"difficulty": "hard"}).difficulty == "normal", "legacy hard also migrates from the canonical key")
	var g_vet := Arena.new()
	g_vet.profile = p_vet
	g_vet.audio.playback_enabled = false
	root.add_child(g_vet)
	g_vet.set_physics_process(false)
	await process_frame
	g_vet.open_visit("guild")
	check(g_vet.mode == Arena.Mode.PLAYING and not g_vet.hub.recommend_easy, "Returning player has no newcomer recommendation")
	check(g_vet.difficulty_id == "normal" and g_vet.hub.selected_difficulty == "normal", "Legacy hard selection becomes Normal in the guild")
	g_vet.close_visit()
	var written: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(legacy_path))
	check(g_vet.difficulty_id == "normal" and Arena.selected_difficulty == "normal" and g_vet.gold_mult() == 1.0,
		"a legacy runtime request starts the normal tier")
	check(written.difficulty == "normal" and not written.has("difficulty_id") and int(written.gold) == 37,
		"the next save rewrites hard as normal without changing the wallet")
	await process_frame

	# 2. The dash and rage meter are available from the start of battle.
	# The start dialog suppresses carry-over input while simulation is still at t=0.
	while Time.get_ticks_msec() < g_vet.blade.suppress_until:
		await process_frame
	var touch = g_vet.touch_controls
	var dash := InputEventScreenTouch.new()
	dash.index = 3
	dash.pressed = true
	dash.position = touch.get_global_transform_with_canvas() * touch._dash()
	touch.show()
	touch._input(dash)
	dash.pressed = false
	touch._input(dash)
	var accepted: bool = g_vet.blade.dash_buffer
	g_vet.move_hero(1.0 / 60.0)
	check(accepted and g_vet.blade.dash_left > 0.0 and g_vet.cooldown_slots()[0].remaining > 0.0,
		"touch dash works at t=0 (accepted=%s, allowed=%s, suppress=%d, now=%d, paused=%s)" % [
			accepted, g_vet.blade.input_allowed(), g_vet.blade.suppress_until, Time.get_ticks_msec(), paused])
	check(not g_vet.awaken_unlocked and touch.awaken_shown() and not g_vet.awaken.ready()
		and is_zero_approx(g_vet.awaken.rage_ratio()), "empty rage gauge is visible at t=0")
	g_vet.move_hero(0.30)
	g_vet.elapsed = 45.2
	g_vet.awaken.step(0.016)
	g_vet._update_unlocks()
	check(not g_vet.awaken_unlocked and not g_vet.awaken.ready()
		and is_zero_approx(g_vet.awaken.rage_ratio()), "45s of elapsed time alone does not unlock a cast")
	g_vet.take_damage(8.0)
	check(g_vet.awaken.rage_ratio() > 0.0 and not g_vet.awaken.ready(), "taking damage fills part of the visible gauge")
	for i in 50:
		g_vet.awaken.record_dealt(20.0)
	g_vet._update_unlocks()
	check(not g_vet.awaken_unlocked and not g_vet.awaken.ready() and g_vet.awaken.rage_ratio() == 1.0,
		"full rage remains charged while Ultimate is locked")
	g_vet.level = 6
	g_vet._update_unlocks()
	check(g_vet.awaken_unlocked and touch.awaken_shown() and g_vet.awaken.ready(),
		"level six unlocks the charged Ultimate and its tutorial cue")

	# 3. The raid button opens one raid and pays on victory.
	var wave_hud = null
	var camp_hud = null
	var minimap = null
	for child in g_vet.hud.get_children():
		if child.has_method("call_shown"):
			wave_hud = child
		elif child.has_method("bar_rect"):
			camp_hud = child
		elif child.has_method("map_rect"):
			minimap = child
	check(wave_hud != null and camp_hud != null and minimap != null, "wave_hud, camp_hud, minimap attached")
	check(not wave_hud.call_rect().intersects(minimap.map_rect()), "accelerate button stays clear of minimap")
	check(not wave_hud.recall_rect().intersects(wave_hud.call_rect()), "recall button stays clear of accelerate button")
	g_vet.elapsed = 5.0
	check(g_vet.waves.wave == 0 and wave_hud.call_shown(), "First raid can be called")
	g_vet.waves.real_time = g_vet.waves.banner_at + 0.5
	g_vet.sync_hud()
	check(g_vet.hud.clock_label == g_vet.words.get_text("ui.day_clock.clock", {"day": 1, "phase": g_vet.words.get_text("ui.day_clock.day"), "time": "0:05"}) and g_vet.waves.banner_alpha() == 0.0,
		"day clock stays visible with no raid banner")
	var gold_before: int = g_vet.run_gold
	wave_hud.press()
	while g_vet.mode == Arena.Mode.CHOOSING:
		g_vet.choose_upgrade(0)
	check(g_vet.waves.wave == 1 and g_vet.run_gold == gold_before, "Call opens raid 1 without a payout")
	g_vet.waves.real_time = g_vet.waves.banner_at + 0.5
	check(g_vet.waves.banner_alpha() > 0.0, "first raid still displays its announcement")
	check(g_vet.waves.burst_left > 0 and not wave_hud.call_shown(), "button inactive while raid 1 is spawning")
	check(not g_vet.waves.call_next(), "call_next does nothing during burst")
	for _b in 400:
		g_vet.waves._step_burst(1.0 / 60.0)
	check(g_vet.waves.burst_left == 0 and not wave_hud.call_shown(), "Live raiders keep the call disabled")
	for foe in g_vet.pack.duplicate():
		if foe is Arena.Enemies.Foe and foe.raid_wave == 1:
			g_vet.enemies._remove_quietly(g_vet, foe)
	g_vet.waves.settle_clears()
	check(wave_hud.call_shown() and g_vet.waves.wins == 1 and g_vet.run_gold > gold_before,
		"Victory pays the salary and enables the next call")
	wave_hud.press()
	check(g_vet.waves.wave == 2, "The button opens the next raid")

	# 4. Nexus direction arrow when off-screen (normal teal/gold when safe, pulsing red alert when hit)
	g_vet.hero.position = FieldMap.camp_world() + Vector3(0.0, 0.0, FieldMap.NEXUS_RADIUS + 1.2)
	g_vet.camera.position = FieldMap.camera_focus(g_vet.hero.position) + g_vet.FIELD_FOCUS_HEIGHT + g_vet.FIELD_CAMERA_OFFSET
	camp_hud._process(0.016)
	check(not camp_hud.edge_shown and camp_hud.sanctuary_shown, "no edge arrow at Nexus; sanctuary badge shown inside 16 m")
	g_vet.hero.position = FieldMap.world(Vector2(34.0, 0.0))
	g_vet.camera.position = FieldMap.camera_focus(g_vet.hero.position) + g_vet.FIELD_FOCUS_HEIGHT + g_vet.FIELD_CAMERA_OFFSET
	camp_hud._process(0.016)
	check(camp_hud.edge_shown and not camp_hud.edge_alert and not camp_hud.sanctuary_shown, "off-screen Nexus shows calm direction arrow; sanctuary badge hidden outside 16 m")
	g_vet.camp.take_damage(10.0, Vector3(4, 0, 0))
	camp_hud._process(0.016)
	check(camp_hud.edge_shown and camp_hud.edge_alert and g_vet.camp.under_attack(), "off-screen Nexus hit switches arrow to red alert")
	# Edge warning anchor avoids all HUD panels (including sanctuary badge & recall button) across all 8 compass directions
	var hud_blocks: Array[Rect2] = [g_vet.hud.hp_rect(), camp_hud.bar_rect(), camp_hud.sanctuary_rect(), g_vet.hud.clock_rect(), g_vet.hud.kill_rect(), g_vet.hud.rage_rect(), minimap.map_rect(), wave_hud.call_rect(), wave_hud.recall_rect(), g_vet.hud.slots_rect()]
	for deg in [0, 45, 90, 135, 180, 225, 270, 315]:
		var d := Vector2.from_angle(deg_to_rad(float(deg)))
		var anchor: Vector2 = camp_hud.edge_anchor(d)
		var wbox := Rect2(anchor - Vector2(62, 54), Vector2(124, 92))
		for blk: Rect2 in hud_blocks:
			check(not wbox.intersects(blk), "camp warning at %d deg %s avoids HUD rect %s" % [deg, str(wbox), str(blk)])

	# 5. Clock, preview, call/recall button labels and unlock toasts fit without truncation
	var hud_font: Font = g_vet.hud.SANS
	var clock_text_max: float = g_vet.hud.clock_rect().size.x - 46.0
	var call_text_max: float = wave_hud.call_rect().size.x - 12.0
	var recall_text_max: float = wave_hud.recall_rect().size.x - 44.0
	for lang: String in ["ko", "en"]:
		var words := Text.new(lang)
		for sample in [
			words.get_text("ui.wave.prep_clock", {"time": "0:30"}),
			words.get_text("ui.wave.clock", {"wave": 1, "waves": 10, "time": "0:45"}),
			words.get_text("ui.wave.clock", {"wave": 10, "waves": 10, "time": "0:45"}),
			words.get_text("ui.wave.final")
		]:
			var w_px: float = hud_font.get_string_size(sample, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
			check(w_px <= clock_text_max, "%s wave clock text '%s' fits box (%.1f <= %.1f)" % [lang, sample, w_px, clock_text_max])
		for call_lbl in [words.get_text("ui.wave.call"), words.get_text("ui.wave.call_next_label")]:
			var cw: float = hud_font.get_string_size(call_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
			check(cw <= call_text_max, "%s call button label '%s' fits box (%.1f <= %.1f)" % [lang, call_lbl, cw, call_text_max])
		for rec_lbl in [words.get_text("ui.hud.recall"), words.get_text("ui.hud.recall_key")]:
			var rw: float = hud_font.get_string_size(rec_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
			check(rw <= recall_text_max, "%s recall label '%s' fits box (%.1f <= %.1f)" % [lang, rec_lbl, rw, recall_text_max])
		for tkey: String in ["ui.hud.unlock_dash_touch", "ui.hud.unlock_dash_keys", "ui.hud.unlock_awaken_touch", "ui.hud.unlock_awaken_keys"]:
			var t_str: String = words.get_text(tkey)
			var tw: float = hud_font.get_string_size(t_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
			var box_w: float = clampf(tw + 36.0, 260.0, g_vet.hud.size.x - 160.0)
			check(tw <= box_w - 24.0, "%s toast '%s' fits dynamic box (%.1f <= %.1f)" % [lang, t_str, tw, box_w - 24.0])
	var ko := Text.new("ko")
	var w_text: String = ko.get_text("ui.day_clock.clock", {"day": 1, "phase": "낮", "time": "0:30"})
	check(w_text == "1일째 · 낮  0:30", "day clock wording matches spec: %s" % w_text)

	# 6. Field and sanctuary, first-region camps available before raids, opening dash and settle guards.
	g_vet.free()
	Arena.launch_next_run = false
	Arena.selected_difficulty = "normal"
	var g_field := Arena.new()
	g_field.profile = Profile.new(scratch + "field.json")
	g_field.words = ko
	g_field.audio.playback_enabled = false
	root.add_child(g_field)
	g_field.set_physics_process(false)
	await process_frame
	check(FieldMap.HALF == Vector2(200, 200), "400 x 400 m forest (HALF=%s)" % str(FieldMap.HALF))
	check(is_equal_approx(FieldMap.NEXUS_RADIUS, 1.2) and is_equal_approx(FieldMap.SANCTUARY_RADIUS, 18.0), "Nexus r=1.2 m & Sanctuary r=18 m")
	check(g_field.camp.watchtowers.size() == 4 and g_field.camp.get("palisade") == null, "open Sanctuary has 4 watchtowers and zero palisade")
	g_field.settle_frames = Arena.SETTLE_RENDER_FRAMES
	check(g_field.settle_frames > 0, "begin_battle arms settle frames against load catch-up")
	var el_before: float = g_field.elapsed
	g_field._physics_process(0.1)
	check(is_zero_approx(g_field.elapsed - el_before), "battle clock stays frozen during settle frames")
	for _f in g_field.settle_frames + 1:
		g_field._process(1.0 / 60.0)
	check(g_field.settle_frames == 0, "settle frames clear after rendered frames")

	check(g_field.waves.wave_alive() == 0, "0 wave foes at t=0 (got %d)" % g_field.waves.wave_alive())
	check(g_field.enemies.creep_opened.slice(0, 6) == [true, true, true, true, true, true],
		"All six meadow camps are open at t=0 (%s)" % str(g_field.enemies.creep_opened))
	var outer: Array = g_field.enemies.creep_opened.slice(6, FieldMap.CREEP_SPOTS.size())
	check(outer.size() == 16 and not outer.has(true), "fresh save locks all sixteen outer hunts at launch")

	# No dash during first 20 s (both hero-goal and camp-goal chargers walk instead of warning/dashing)
	var charger = g_field.enemies._spawn(g_field, "charging_stag", false, FieldMap.world(Vector2(7.5, 0.0)))
	charger.goal = &"hero"
	charger.cooldown = 0.0
	var raider = g_field.enemies._spawn(g_field, "charging_stag", false, FieldMap.world(Vector2(-7.5, 0.0)))
	raider.goal = &"camp"
	raider.cooldown = 0.0
	g_field.hero.position = FieldMap.world(Vector2(5.5, 0.0))
	g_field.elapsed = 10.0
	for _s in 30:
		g_field.enemies.step(1.0 / 60.0, g_field)
	check(g_field.enemies.dash_locked, "dash_locked true before 20s")
	check((charger.mood == Enemies.Mood.CHASE or (charger.mood == Enemies.Mood.WARN and charger.melee_attack)) and raider.mood == Enemies.Mood.CHASE,
		"neither charger telegraphs nor uses a charge before 20s (%d/%d)" % [charger.mood, raider.mood])
	g_field.elapsed = 20.5
	charger.position = g_field.hero.position + Vector3(3.0, 0.0, 0.0)
	charger.mood = Enemies.Mood.CHASE
	charger.cooldown = 0.0
	g_field.enemies.step(1.0 / 60.0, g_field)
	check(not g_field.enemies.dash_locked and charger.mood == Enemies.Mood.WARN and not charger.melee_attack, "charger resumes dash telegraph after 20s (mood=%d)" % charger.mood)

	g_field.waves.wave = 3
	g_field.waves._start_next_wave()
	check(g_field.enemies.creep_opened.slice(0, 6).all(func(open): return open)
		and not g_field.enemies.creep_opened.slice(6).has(true), "Wave 4 keeps the same story-gated camp access")

	g_field.free()
	Arena.selected_difficulty = "normal"
	paused = false
	Scratch.clear(scratch)
	print("r8_start_flow checks=%d failures=%d" % [checks, fails])
	_done = true
	quit(1 if fails > 0 else 0)

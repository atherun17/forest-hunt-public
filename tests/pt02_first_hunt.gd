extends SceneTree

const Game := preload("res://game.gd")
const Scratch := preload("test_scratch.gd")
const STEP := 1.0 / 60.0

var game: Game
var checks := 0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", description)


func run() -> void:
	var scratch := Scratch.create("pt02")
	var save_path := scratch.path_join("profile.json")
	root.size = Vector2i(1280, 720)
	Game.launch_next_run = true
	game = preload("res://main.tscn").instantiate()
	game.profile = Game.Profile.new(save_path)
	game.words = Game.VillageText.new("ko")
	game.audio.playback_enabled = false
	root.add_child(game)
	game.set_physics_process(false)
	game.hud.focus_pause_ready = false
	await process_frame
	var host = game.form_controls
	check(not host.auto_spend, "New Borg hunt starts with manual skill points")
	check(game.enemies.creep_due[0] < 0.0 and game.enemies.creep_alive[0] > 0,
		"Entry camp can spawn as soon as the hunter approaches")
	game.hero.position = Game.FieldMap.world(Vector2(24, -16))
	game.camera.position = game.field_camera_target(game.hero.position)
	game.forest.stream_at(game.hero.position)
	await process_frame
	var in_view := game.hero.position + Vector3(0, 0, 2)
	var off_view := game.hero.position + Vector3(70, 0, 70)
	var before := [game.kills, game.level, game.xp, game.run_gold, game.inventory.duplicate()]
	for source in ["wardstone", "watchtower"]:
		var defense_target := game.enemies._spawn(game, "horn_boar", false, off_view)
		game.damage_from_field(defense_target, 10000, Vector3.ZERO, source, 0)
		check(defense_target.is_queued_for_deletion() and game.hud.toast_text == game.words.get_text("ui.hunt_defense." + source),
			"Defense kill is removed and attributed to " + source)
	var unseen_target := game.enemies._spawn(game, "horn_boar", false, off_view)
	game.damage_enemy(unseen_target, 10000, Vector3.ZERO)
	check([game.kills, game.level, game.xp, game.run_gold, game.inventory] == before,
		"Remote kills grant no personal count, XP, gold or materials")
	var visible_target := game.enemies._spawn(game, "horn_boar", false, in_view)
	check(game._in_hunt_view(visible_target), "Visible hunter and foe share the camera view")
	game.damage_enemy(visible_target, 10000, Vector3.ZERO)
	check(game.kills == before[0] + 1 and (game.xp > before[2] or game.level > before[1]), "Visible kill pays XP and counts")
	var raider := game.enemies._spawn(game, "horn_boar", false, in_view)
	raider.stats = raider.stats.duplicate()
	raider.stats.merge({"native": {"armor": 0.0}, "bounty": 1})
	raider.spawn_gate = Game.FieldMap.RAID_GATE_ID
	raider.xp = 235
	var before_raid := game.xp
	game.damage_enemy(raider, 10000, Vector3.ZERO)
	check(game.xp == before_raid + 2, "Visible raider grants the hunt's two XP before bonuses")
	host.queue_camp_offer(0)
	host.step(STEP)
	var camp: Array = host.pending_offers.duplicate(true)
	var points: int = host.progression.points
	host.earn_xp(game.xp_needed() - game.xp)
	game.step_simulation(STEP)
	check(paused and game.mode == Game.Mode.CHOOSING and game.choices.size() == 3, "Level up halts field and displays three cards")
	check(game.choices.all(func(card: Dictionary) -> bool: return not card.description.is_empty()), "Each card explains its effect")
	var at := game.elapsed
	game.step_simulation(1.0)
	check(game.elapsed == at and host.progression.points == points + 1, "Clock and skill allocation wait for the player")
	game.reroll()
	check(host.last_reroll_day == game.day and not game.hud.reroll_enabled, "Reroll remains available once per day")
	var picked: String = game.choices[0].id
	game.choose_upgrade(0)
	check(not paused and picked in host.slice_inventory, "Choosing a card closes the modal and adds the reward")
	host.step(STEP)
	check(host.offer_kind == "camp" and camp == host.pending_offers, "Level up keeps the original chest offers")
	game.open_artifacts()
	var view: Control = game.form_ui.loadout_view
	check(paused and view.find_child("Choice_" + str(camp[0].id), true, false) != null, "Loadout opens on the waiting camp chest")
	await process_frame
	check(is_instance_valid(game.form_ui.loadout_panel), "Paused loadout stays open across frames")
	view.find_child("Choice_" + str(camp[0].id), true, false).pressed.emit()
	check(host.offer_kind != "camp" and camp[0].id in host.slice_inventory, "The camp choice reaches the inventory")
	_check_loadout(view)
	game.form_ui._close_loadout()
	check(not paused, "Leaving loadout returns control to the field")
	game.hud.pause_game()
	game.hud.screens.settings()
	var auto := game.hud.find_child("AutoSkillPoints", true, false) as CheckButton
	check(auto != null and not auto.button_pressed, "Auto-spend setting is visible and off")
	if auto != null:
		auto.button_pressed = true
	check(host.auto_spend and Game.Profile.new(save_path).data.get("auto_skill_points", false), "Opt-in persists in the profile")
	game.hud.resume_game()
	host.earn_xp(game.xp_needed() - game.xp)
	game.step_simulation(STEP)
	check(paused and host.slice_ranks.get("crosscut", 1) > 1, "Opt-in ranks an equipped item but leaves the reward choice manual")
	game.choose_upgrade(0)
	game.free()
	Scratch.clear(scratch)
	print("PT02_FIRST_HUNT %d/%d checks" % [checks - failures, checks])
	quit(1 if failures else 0)


func _check_loadout(view: Control) -> void:
	var host = game.form_controls
	for id in ["wave", "pierce", "wind_sheath", "moss_charm", "staff", "spark"]:
		if id not in host.slice_inventory:
			host.acquire(id)
	_press(view, "basic_tag_0")
	_press(view, "Choice_pierce")
	check(view.find_child("ApplyChoice", true, false).disabled and not view.rejection_label.text.is_empty(),
		"Pierce on a sword contact previews the rejection")
	_press(view, "BackToItems")
	_press(view, "Choice_wave")
	check(view.preview_label.text.contains("사거리") and host.runner.actions.spec(host.HERO, "basic").deliveries.size() == 1,
		"Preview shows a projectile range while leaving the attack unchanged")
	_press(view, "ApplyChoice")
	check(host.runner.actions.spec(host.HERO, "basic").deliveries.size() == 2, "Confirming installs the basic tag")
	_press(view, "Choice_remove")
	_press(view, "ApplyChoice")
	check(host.runner.actions.spec(host.HERO, "basic").deliveries.size() == 1, "Removing a tag restores the base attack")
	_press(view, "card_tag_0_0")
	_press(view, "Choice_wave")
	_press(view, "ApplyChoice")
	_press(view, "artifact_0")
	_press(view, "Choice_wind_sheath")
	_press(view, "ApplyChoice")
	check(view.granted_labels.get_child_count() == 1 and host.runner.actions.spec(host.HERO, "0").evolution == "crescent_wave"
		and host.runner.actions.checkpoint(host.HERO).basic_tags == [null, null],
		"Equipped sheath grants a separate basic tag and evolves a card")
	_press(view, "Choice_remove")
	_press(view, "ApplyChoice")
	check(view.granted_labels.get_child_count() == 0 and host.runner.actions.spec(host.HERO, "0").evolution.is_empty(),
		"Removing the artifact clears the granted tag and evolution")
	_press(view, "Choice_moss_charm")
	check(view.preview_label.text.contains("+60"), "Artifact preview shows the actual HP delta")
	_press(view, "weapon_0")
	_press(view, "Choice_staff")
	check(view.preview_label.text.contains("함께 빠짐"), "Staff preview names automatically removed equipment")
	_press(view, "ApplyChoice")
	check(game.blade.weapon_id == "staff" and not host.runner.actions.has_spec(host.HERO, "0"), "Weapon commit matches the preview")
	_press(view, "card_0")
	_press(view, "Choice_spark")
	_press(view, "ApplyChoice")
	check(host.runner.actions.spec(host.HERO, "0").card == "spark", "An empty card slot can be filled")
	_press(view, "Choice_remove")
	_press(view, "ApplyChoice")
	check(not host.runner.actions.has_spec(host.HERO, "0"), "A card can be removed")
	host.change_weapon("sword")
	host.change_card(0, "crosscut")


func _press(view: Control, node_name: String) -> void:
	var button := view.find_child(node_name, true, false) as Button
	check(button != null and not button.disabled, node_name + " is available")
	if button != null and not button.disabled:
		button.pressed.emit()

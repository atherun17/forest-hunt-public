extends SceneTree

const Game := preload("res://game.gd")
const Checkpoint := preload("res://expedition_checkpoint.gd")
const Scratch := preload("test_scratch.gd")

var game: Game
var checks := 0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func run() -> void:
	var path := Scratch.create("mb-c14-live")
	Game.launch_next_run = true
	game = preload("res://main.tscn").instantiate()
	game.profile = Game.Profile.new(path.path_join("profile.json"))
	game.words = Game.VillageText.new("ko")
	game.audio.playback_enabled = false
	root.add_child(game)
	game.form_ui._pick_weapon("sword")
	game.set_physics_process(false)
	game.hud.focus_pause_ready = false
	game.profile.set_auto_blade(false)
	await process_frame
	var host = game.form_controls
	check(host.has_compiled_basic(), "fresh expedition compiles without test injection")
	for id in ["split", "wave", "pierce", "rush", "staff", "spark"]:
		host.acquire(id)
	var ui = game.form_ui
	ui.loadout_button.pressed.emit()
	ui.loadout_view.find_child("basic_tag_0", true, false).pressed.emit()
	ui.loadout_view.find_child("Choice_split", true, false).pressed.emit() # Split on a contact-only basic.
	await process_frame
	check(ui.loadout_view.rejection_label.text.contains("분열") and ui.loadout_view.rejection_label.text.contains("공격")
		and ui.loadout_view.find_child("ApplyChoice", true, false).disabled and host.action_data_error.is_empty()
		and host.runner.actions.checkpoint(host.HERO).basic_tags == [null, null], "actual UI displays prerequisite and preserves loadout")
	check(host.change_tag("basic", 0, "wave", 4), "ranked basic tag equips in the live game")
	check(host.change_card(1, "rush"), "second card compiles from the weapon catalog")
	check(host.change_tag("1", 1, "pierce", 3), "rush accepts a travel tag")
	check(game.equip_basic_weapon("staff") and not host.runner.actions.has_spec(host.HERO, "0"),
		"switching to staff removes the incompatible Crosscut")
	check(host.change_card(0, "spark"), "staff equips its targeted card")
	var stored: Dictionary = Checkpoint.capture(game, 0)
	check(game.profile.save_expedition_checkpoint(stored), "checkpoint persists in the actual profile")
	game.profile = Game.Profile.new(path.path_join("profile.json"))
	var resumed := Checkpoint.available(game.profile)
	check(not resumed.is_empty(), "checkpoint reloads from disk")
	if resumed.is_empty():
		game.free()
		Scratch.clear(path)
		quit(1)
		return
	game._start_run(resumed)
	host = game.form_controls
	var loadout: Dictionary = host.runner.actions.checkpoint(host.HERO)
	var spec: Dictionary = host.runner.actions.spec(host.HERO, "0")
	check(game.blade.weapon_id == "staff" and loadout.cards["1"].tags[1].rank == 3
		and loadout.basic_tags[0].rank == 4 and spec.card == "spark", "checkpoint restores and compiles equipped data")
	ui._close_loadout()
	_economy()
	game.finish(false)
	check(host.runner == null and host.action_visuals.is_empty(), "finishing the expedition clears runner and delivery visuals")
	game.free()
	Scratch.clear(path)
	print("MB-C14 live: %d/%d checks" % [checks - failures, checks])
	quit(1 if failures else 0)


func _economy() -> void:
	var wallet := [game.available_run_gold(), game.artifact_gold()]
	var host = game.form_controls
	var id := "moss_charm"
	host.acquire(id)
	host.acquire(id)
	game.open_artifacts()
	check(is_instance_valid(game.form_ui.loadout_panel), "Artifact shortcut uses the weapon loadout")
	check(host.change_slice_artifact(id, 0) and not host.change_slice_artifact(id, 1), "the same artifact cannot fill two slots")
	for i in 24:
		check(host.change_slice_artifact("", 0), "Unequip clears the slot")
		check(host.change_slice_artifact(id, 0), "Equip uses the owned artifact again")
	check(host.slice_inventory.count(id) == 1 and host.equipped_slice_artifacts == [id, "", "", ""],
		"Repeated field changes cannot duplicate items")
	check(wallet == [game.available_run_gold(), game.artifact_gold()], "Repeated field changes cannot mint gold")
	game.form_ui._close_loadout()

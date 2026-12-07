extends SceneTree

const Game := preload("res://game.gd")
const FieldMap := preload("res://field_map.gd")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")
const Words := preload("res://village_text.gd")
const Main := preload("res://main.tscn")

var checks := 0
var failures := 0
var save_path := ""


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func press(hub: Control, id: String) -> void:
	var button := hub.find_child(id, true, false) as Button
	check(button != null, "The native guild control exists: " + id)
	if button:
		button.pressed.emit()


func run() -> void:
	var scratch := Scratch.create("m1-guild-board")
	var game := Game.new()
	var profile := Game.Profile.new(scratch.path_join("village.json"), true)
	profile.set_regions_for_testing(2)
	game.profile = profile
	root.add_child(game)
	game.set_physics_process(false)
	var position := game.hero.position
	var scene := game.get_instance_id()
	game.open_visit("guild")
	var hub := game.hub
	check(game.mode == Game.Mode.PLAYING and hub.visible and paused, "The native guild board pauses the current run")
	check(game.expedition_target == "mirage", "Newest region is the default quarry")
	var quest := hub.find_child("Quest_borg", true, false) as Button
	check(quest != null and hub.find_child("Quest_ark_04", true, false) == null, "Only unlocked quests are listed")
	quest.pressed.emit()
	check(profile.data.accepted_hunt == "borg" and game.expedition_target == "borg", "Quest affects clues that have not started yet")
	var before := profile.data.duplicate(true)
	var path := profile._path
	profile._path = scratch.path_join("missing/village.json")
	hub._choose_difficulty("easy")
	check(profile.data == before and hub.visible and game.hero.position == position, "Write failure keeps the drawer, preference and hero")
	profile._path = path
	hub._choose_difficulty("easy")
	check(profile.difficulty_preference("normal") == "easy" and game.difficulty_id == "normal", "Saved difficulty is for the next run")
	game.close_visit()
	game.step_simulation(30.0)
	check(game.waves.wave == 0 and game.hunt_trails.opened == 0 and game.expedition_target == "borg",
		"The accepted target is selected before the first raid")
	game.waves.call_next()
	game.waves.step(10.0)
	for foe in game.pack.duplicate():
		if foe is Game.Enemies.Foe and foe.raid_wave == 1:
			game.enemies._remove_quietly(game, foe)
	game.waves.settle_clears()
	game.hunt_trails.step(game)
	check(game.waves.wins == 1 and game.hunt_trails.opened == 1, "The first defense opens the accepted quest's trail")
	game.camp.spend_health(1.0)
	game.restart()
	check(game.get_instance_id() == scene and game.difficulty_id == "easy" and game.expedition_target == "borg"
		and game.hub.recommend_easy and game.elapsed == 0.0, "Same scene adopts the preference and keeps the quest after loss")
	game.free()
	Scratch.clear(scratch)
	print("M1 guild board failures=", failures)
	quit(int(failures > 0))

extends SceneTree

const Game := preload("res://game.gd")
const FieldMap := preload("res://field_map.gd")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")
const Waves := preload("res://waves.gd")
const Words := preload("res://village_text.gd")

var scratch := ""
var checks := 0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func run() -> void:
	var scratch := Scratch.create("m1-hunt-continuity")
	var path := scratch.path_join("hunt.json")
	var game := Game.new()
	game.profile = Profile.new(path)
	game.profile.accept_hunt("borg")
	root.add_child(game)
	game.set_physics_process(false)
	game.elapsed = 600.0
	game.waves.real_time = 600.0
	game.waves.wave = 11
	game.waves.wins = 7
	game.bosses.trigger_final_boss(game)
	var prey = game.bosses.active.back()
	var fragment_before := game.profile.stock("rare_rune_fragment")
	game.bosses.hit(game, prey.parts[0], 1000000, Vector3.ZERO)
	check(Profile.new(path).stock("shattered_moon_antler") > 0, "Borg part goes to storage during combat")
	game.bosses.hit(game, prey, 1000000, Vector3.ZERO)
	check(game.mode == Game.Mode.PLAYING and game.hunt_complete and not game.has_result and not paused, "Borg defeat leaves the game running")
	var reloaded := Profile.new(path)
	check(reloaded.stock("edeline_rune_core") == 1 and reloaded.stock("wardens_vine_tail") == 2
		and reloaded.stock("rare_rune_fragment") == fragment_before + 8, "Part, core and corpse rewards are available at their full count")
	check(reloaded.data.codex_kills.borg == 1 and not reloaded.stage_available("reedwood"),
		"First victory is recorded while Reedwood stays closed in the Borg edition")
	game.earn_gold(101)
	game.reward_material("boar_tusk", 11, game.hero.position)
	game.step_simulation(60.0)
	check(game.day_phase == "dawn" and game.hunt_complete and not game.hub.visible, "The hunt remains completed through dawn")
	check(game._dawn_dialogue() == "borg", "First hunt opens a dawn conversation")
	game.step_simulation(60.0)
	check(game.day == 2 and not game.hunt_complete and game.expedition_target == "borg", "The same accepted quarry can be tracked again next morning")
	game.step_simulation(30.0)
	check(game.hunt_trails.opened == 0 and game.hunt_trails.raids_remaining(game.waves.wins) == 1,
		"Waiting on the next morning cannot open the new hunt's first trail")
	check(game.waves.call_next(), "A new raid can be accepted on day two")
	game.waves.step(12.0)
	for foe in game.pack.duplicate():
		if foe is Game.Enemies.Foe and foe.raid_wave == game.waves.wave:
			game.enemies._remove_quietly(game, foe)
	game.waves.settle_clears()
	game.hunt_trails.step(game)
	check(game.hunt_trails.opened == 1, "The next victory opens the new hunt's first trail")
	game.camp.spend_health(1.0)
	check(game.profile.stock("boar_tusk") == 11 and game.profile.data.gold == 0 and game.hud.materials.size() > 0,
		"Game over keeps materials and clears the D16 wallet")
	game.free()
	paused = false
	Scratch.clear(scratch)
	print("M1 hunt continuity failures=", failures)
	quit(int(failures > 0))

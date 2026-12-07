extends SceneTree

const Game := preload("res://game.gd")
const Scratch := preload("test_scratch.gd")

var checks := 0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", message)


func run() -> void:
	var path := Scratch.create("mb-c08")
	Game.launch_next_run = true
	var game := preload("res://main.tscn").instantiate() as Game
	game.profile = Game.Profile.new(path.path_join("profile.json"))
	game.audio.playback_enabled = false
	root.add_child(game)
	game.form_ui._pick_weapon("sword")
	game.set_physics_process(false)
	game.hud.focus_pause_ready = false
	var host = game.form_controls
	check(host.action_compiler.profile.slots.artifact == 4 and game.hud.artifacts_rect().size.y == 62,
		"an empty weapon loadout has four slots and its HUD row folds")
	host.acquire("moss_charm")
	check(game.hud.artifacts_rect().size.y == 103 and host.change_slice_artifact("moss_charm", 3),
		"owning an artifact unfolds the HUD and the fourth slot can be equipped")
	var bonus: float = host.slice_hp_bonus
	check(bonus > 0.0 and not host.change_slice_artifact("moss_charm", 4), "four-slot capacity and live equipment bonus")
	check(host.upgrade_item("moss_charm") and host.slice_ranks.moss_charm == 2 and host.slice_hp_bonus > bonus,
		"equipped artifact rank recompiles its bonus")
	var saved := Game.Checkpoint.capture(game, 0)
	saved.erase("gold_remainder")
	saved.artifacts = {"gold_remainder": 0.75, "slots": [{"id": "bark_seal", "rank": 1}],
		"bag": [{"id": "amber_needle", "rank": 2}]}
	check(game.profile.save_expedition_checkpoint(saved), "store a checkpoint with the pre-cleanup bag")
	game.profile = Game.Profile.new(path.path_join("profile.json"))
	var resumed := Game.Checkpoint.available(game.profile)
	check(not resumed.is_empty(), "old snapshot opens from disk")
	if not resumed.is_empty():
		game._start_run(resumed)
		check(host.equipped_slice_artifacts == ["", "", "", "moss_charm"] and host.slice_ranks.moss_charm == 2
			and "bark_seal" not in host.slice_inventory and "amber_needle" not in host.slice_inventory,
			"checkpoint restores the four-slot loadout and drops the retired bag")
		check(is_equal_approx(game.gold_remainder, 0.75) and not Game.Checkpoint.capture(game, 0).has("artifacts"),
			"fractional gold carries forward independently of the retired bag")
	game.free()
	Scratch.clear(path)
	print("MB-C08 weapon artifacts: %d/%d checks" % [checks - failures, checks])
	quit(1 if failures else 0)

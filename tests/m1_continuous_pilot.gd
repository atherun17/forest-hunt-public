extends SceneTree
## One isolated playthrough, using ordinary movement, recall, card and awaken inputs.

const Game := preload("res://game.gd")
const Profile := preload("res://village_profile.gd")
const Clock := preload("res://day_clock.gd")
const Pilot := preload("progression_pilot.gd")
const FixedInputGame := preload("fixed_input_game.gd")
const STEP := 1.0 / 60.0
const MAX_SECONDS := 12.0 * 720.0

var seed_value := 1
var difficulty := "normal"
var game: FixedInputGame
var visited_days: Dictionary = {}


func _initialize() -> void:
	call_deferred("_play")


func _play() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--seed="):
			seed_value = int(argument.trim_prefix("--seed="))
		elif argument.begins_with("--difficulty="):
			difficulty = argument.trim_prefix("--difficulty=")
	game = FixedInputGame.new()
	game.profile = Profile.new("user://pilot-%d.json" % seed_value)
	if game.profile.has_save() or not game.profile.remember_difficulty(difficulty):
		push_error("Each pilot requires a fresh save and durable difficulty")
		quit(2)
		return
	game.rng.seed = seed_value
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process(false)
	game.settle_frames = 0
	var ticks := 0
	while not game.has_result and game.elapsed < MAX_SECONDS:
		if game.mode == Game.Mode.CHOOSING:
			Pilot.choose_card(game)
		if ticks % 9 == 0 and not game.hero_downed():
			Pilot.combat_drive(game, true)
			if game.awaken.ready() and game.nearest(5.0) != null:
				game.awaken.request()
		game.step_simulation(STEP)
		game.advance_input_guard()
		if game.day_phase == "dawn" and not visited_days.has(game.day):
			visited_days[game.day] = snappedf(game.camp.hp, 0.01)
			print("DAWN %d wardstone %.2f level %d kills %d" % [game.day, game.camp.hp, game.level, game.kills])
		ticks += 1
		if ticks % 60 == 0:
			await process_frame
	Pilot.release_actions()
	var destroyed: bool = game.has_result and not game.result_clear and game.camp.hp <= 0.0
	print("TRIAL " + JSON.stringify({
		"seed": seed_value, "difficulty": game.difficulty_id, "status": "destroyed" if destroyed else "incomplete",
		"elapsed": snappedf(game.elapsed, 0.001), "day": game.day, "phase": game.day_phase,
		"local_seconds": snappedf(Clock.local_time(game.elapsed), 0.001),
		"wardstone_hp": game.camp.hp, "level": game.level, "kills": game.kills,
		"hunted": game.hunted, "dawn_hp": visited_days
	}))
	paused = false
	game.free()
	quit(0 if destroyed else 3)

extends SceneTree

const Arena := preload("res://game.gd")
const Main := preload("res://main.tscn")
const Profile := preload("res://village_profile.gd")
const Checkpoint := preload("res://expedition_checkpoint.gd")
const Waves := preload("res://waves.gd")
const FieldMap := preload("res://field_map.gd")
const Enemies := preload("res://enemies.gd")
const Bosses := preload("res://bosses.gd")
const Scratch := preload("test_scratch.gd")

var directory := ""
var save_path := ""
var checks := 0
var failures := 0


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--resume-fixtures="):
			directory = argument.trim_prefix("--resume-fixtures=")
	if directory.is_empty():
		write_and_restart.call_deferred()
	else:
		verify_restart.call_deferred()


func check(passed: bool, message: String) -> void:
	checks += 1
	if not passed:
		failures += 1
		push_error(message)


func use_profile(node: Node) -> void:
	if node is Arena:
		node.profile = Profile.new(save_path, true)
		node.audio.playback_enabled = false


func create_game() -> Arena:
	var game := Main.instantiate() as Arena
	use_profile(game)
	# Keep the pre-MB-C07 checkpoint fixture, including stored gems and awakening.
	game.form_progression = false
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	return game


func set_up_raid(game: Arena, raid: int) -> void:
	game.waves.wave = raid - 1
	game.elapsed = 30.0 + raid * 45.0
	game.waves.real_time = game.elapsed
	game.waves._start_next_wave()


func clear_foot_soldiers(game: Arena, raid: int) -> void:
	for foe in game.pack.duplicate():
		if foe is Enemies.Foe and foe.raid_wave == raid:
			game.enemies._remove_quietly(game, foe)


func raid_roster(game: Arena, raid: int) -> Array[Dictionary]:
	var roster: Array[Dictionary] = []
	for foe in game.pack:
		if foe is Enemies.Foe and foe.raid_wave == raid and foe.hp > 0.0:
			roster.append({"kind": foe.kind, "hp": foe.hp, "position": foe.position, "goal": foe.goal,
				"elite": foe.elite, "radius": foe.radius, "stats": foe.stats})
	return roster


func saved_raid_roster(state: Dictionary, raid: int) -> Array[Dictionary]:
	var roster: Array[Dictionary] = []
	for foe: Dictionary in state.pack.foes:
		if foe.raid_wave == raid:
			roster.append({"kind": foe.kind, "hp": foe.hp, "position": foe.position, "goal": foe.goal,
				"elite": foe.elite, "radius": foe.radius, "stats": foe.stats})
	return roster


func total_raid_hp(roster: Array[Dictionary]) -> float:
	var total := 0.0
	for foe in roster:
		total += float(foe.hp)
	return total


func write_and_restart() -> void:
	directory = Scratch.create("expedition-checkpoint")
	save_path = directory + "live.json"
	var profile := Profile.new(save_path)
	check(profile.set_regions_for_testing(3), "Prepare a save with Reedwood and Citadel unlocked")
	profile.data.queued_meal = "hunter_stew"
	profile.data.queued_consumable = "trail_tonic"
	profile.data.consumables.trail_tonic = 1
	check(profile.accept_hunt("borg") and profile.remember_difficulty("easy"), "Persist the accepted training quest and preference")
	var game := create_game()
	game.rng.seed = 9223372036854000123
	game.rng.randf()
	game.camp.hp = 712.5
	game.hero.position = FieldMap.world(Vector2(70, 10))
	game.hp = 78.5
	game.level = 6
	game.xp = 25
	game.levels = {"dagger": 2, "whetstone": 1}
	game.rebuild_modifiers()
	game.run_gold = 440
	game.spent_gold = 15
	game.inventory = {"boar_tusk": 6}
	game.awaken.rage = 42.0
	game.field.drop(game.hero.position + Vector3(3, 0, 0), 23)
	var first_raid := int(Waves.rules.timeline.first_big_raid_wave)
	set_up_raid(game, first_raid)
	game.waves.wins = 1
	game.hunt_trails.step(game)
	game.waves.forage_kills = 24
	var site := game.hunt_trails.active_site()
	var trail_member: Enemies.Foe
	for target in game.pack:
		if target is Enemies.Foe and target.trail_site == 0:
			trail_member = target
			break
	check(site != null and trail_member != null, "The first trail has a live objective")
	if trail_member == null:
		quit(1)
		return
	game.enemies._remove_quietly(game, trail_member)
	game.hunt_trails.kill_member(game, 0)
	var remaining: int = site.living
	game._save_checkpoint_if_ready()
	check(game.profile.expedition_checkpoint().is_empty(), "A checkpoint is not written at the start of a major raid")
	game.waves.burst_left = 0
	clear_foot_soldiers(game, first_raid)
	check(not game.waves.raid_cleared(first_raid), "The remaining raid boss keeps the raid open")
	game.bosses._defeat(game, game.bosses.active[0], false)
	game._save_checkpoint_if_ready()
	var first := Checkpoint.available(Profile.new(save_path, true))
	check(not first.is_empty() and first.raid == first_raid and game.waves.checkpoint_raid == 0, "A clear raid writes one readable marker")
	check(first.rng_seed == game.rng.seed and first.rng_state == game.rng.state, "RNG integers survive the wallet round trip")
	check(first.trails.sites[0].living == remaining, "Remaining trail progress is written")
	check(first.raid_progress == {"wins": 2, "forage_kills": 0, "prepaid_through": 0}, "Victory and refreshed supply persist")
	check(DirAccess.copy_absolute(save_path, directory + "trail.json") == OK and
		DirAccess.copy_absolute(save_path, directory + "fresh.json") == OK, "Save independent copies for trail and fresh-start checks")

	var last_raid := 14
	var middle_raid := first_raid + int(Waves.rules.timeline.big_raid_every_n_waves)
	set_up_raid(game, middle_raid)
	game.waves.step(4.0)
	set_up_raid(game, last_raid)
	for foe in game.pack.duplicate():
		if foe is Enemies.Foe and foe.trail_site >= 0:
			game.enemies._remove_quietly(game, foe)
	game.hunt_trails.followed = game.hunt_trails.sites.size()
	game.hunt_trails.opened = game.hunt_trails.followed
	game.hunt_trails.nest_revealed = true
	game.bosses.trigger_final_boss(game)
	var prey: Bosses.Target = game.bosses.active.back()
	prey.hp = prey.max_hp * 0.28
	prey.phase = prey.row.phases[1]
	prey.parts[0].hp = 0.0
	game.bosses._start_retreat(game, prey)
	prey.retreat = Bosses.Retreat.HEALING
	game.waves.step(61.0)
	game._save_checkpoint_if_ready()
	check(game.waves.wave == last_raid and game.waves.pending_raids == [middle_raid, last_raid],
		"Previously overlapping major raids stay pending beyond sixty seconds without a new raid")
	check(game.profile.expedition_checkpoint().raid == first_raid, "A timeout cannot replace the last cleared marker")
	clear_foot_soldiers(game, middle_raid)
	for foe in game.pack:
		if foe is Enemies.Foe and foe.raid_wave == last_raid:
			foe.hp *= 0.4
			foe.goal = &"hero"
			foe.position += Vector3(1.25, 0, 2.75)
			break
	game.profile._path = directory + "missing/blocked.json"
	game._save_checkpoint_if_ready()
	check(game.waves.checkpoint_raid == middle_raid and Profile.new(save_path).expedition_checkpoint().raid == first_raid,
		"A failed write keeps the previous checkpoint and allows retry")
	game.profile._path = save_path
	game.waves.step(2.1)
	game._save_checkpoint_if_ready()
	var latest := Checkpoint.available(Profile.new(save_path, true))
	check(not latest.is_empty() and latest.raid == middle_raid and latest.waves.pending_raids == [last_raid] and latest.waves.wave > latest.raid, "The latest wave and checkpoint raid are stored separately")
	check(latest.game.levels == game.levels and latest.game.run_gold == game.run_gold and latest.camp.hp == game.camp.hp, "The saved build, wallet-in-run and hearth values are exact")
	var live_roster := raid_roster(game, last_raid)
	check(live_roster.any(func(foe): return foe.elite) and saved_raid_roster(latest, last_raid) == live_roster,
		"The overlapping-raid checkpoint writes the live raiders, including the current collider of each elite")
	for version in [1, 2, 3]:
		var legacy_path := directory + "legacy%d.json" % version
		var legacy_profile := Profile.new(legacy_path)
		legacy_profile.data.gold = 140
		legacy_profile.data.port_growth = {"sword": 1}
		legacy_profile.data.bond_levels = {"valen": 3}
		legacy_profile.data.story_flags = {"chapter_1": true}
		check(legacy_profile.set_regions_for_testing(2), "Persist legacy meta")
		var old := latest.duplicate(true)
		old.version = version
		old.difficulty = "easy"
		old.game.inventory = {"boar_tusk": 6}
		old.game.run_kills = {"miniboss_briar_alpha": 2}
		old.game.run_gold = 40
		old.game.spent_gold = 15
		check(legacy_profile.save_expedition_checkpoint(old), "Save legacy checkpoint v%d" % version)
	var invalid_path := directory + "invalid.json"
	var invalid := Profile.new(invalid_path)
	check(invalid.remember_difficulty("easy") and Checkpoint.available(Profile.new(invalid_path)).is_empty(), "An existing wallet without a checkpoint still loads")
	var future_version := latest.duplicate(true)
	future_version.version += 1
	check(invalid.save_expedition_checkpoint(future_version) and Checkpoint.available(Profile.new(invalid_path)).is_empty(), "An unsupported checkpoint schema is ignored")
	invalid.data[Profile.CHECKPOINT_KEY].sha256 = "damaged"
	check(invalid.remember_difficulty("easy") and Checkpoint.available(Profile.new(invalid_path)).is_empty(), "A damaged checkpoint does not block the village wallet")
	var after_hunt_path := directory + "after-hunt.json"
	check(DirAccess.copy_absolute(save_path, after_hunt_path) == OK, "Set aside a post-hunt save")
	game.profile = Profile.new(after_hunt_path, true)
	game.bosses._defeat(game, prey, false)
	game.day = 2
	game.day_phase = "night"
	game.elapsed = 1379.99
	game.waves.wave = 22
	game.waves.step(0.01)
	game._update_day_clock()
	game._save_checkpoint_if_ready()
	var after_hunt := Checkpoint.available(Profile.new(after_hunt_path, true))
	check(not after_hunt.is_empty() and after_hunt.game.hunt_complete and after_hunt.game.hunted.borg == 1,
		"A dawn checkpoint keeps the completed hunt and tally")
	game.free()
	paused = false
	var script_path := ProjectSettings.globalize_path(get_script().resource_path)
	var output: Array = []
	var code := OS.execute(OS.get_executable_path(), PackedStringArray(["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--script", script_path, "--", "--resume-fixtures=" + directory]), output, true)
	for line in output:
		print(line)
	check(code == 0, "A new Godot process continued the saved expeditions")
	Scratch.clear(directory)
	finish_test("writer")


func continue_run(filename: String) -> Arena:
	save_path = directory + filename
	var title := create_game()
	var resume := title.hud.screens.sheet.find_child("ResumeExpedition", true, false) as Button
	check(title.mode == Arena.Mode.START and paused and resume != null and resume.has_focus(), "Opening the app offers a focused native Continue button")
	if resume == null:
		return title
	resume.pressed.emit()
	title.hud.new_expedition_picked.emit()
	check(not title.profile.expedition_checkpoint().is_empty(), "A stale new-expedition signal cannot replace a queued resume")
	check(current_scene == title and title.mode == Arena.Mode.PLAYING, "Continue restores directly in the loaded field")
	return title


func verify_restart() -> void:
	create_timer(30.0, true).timeout.connect(func():
		push_error("Expedition resume timed out")
		quit(1)
	)
	root.size = Vector2i(1280, 720)
	node_added.connect(use_profile)
	var trail := await continue_run("trail.json")
	check(trail.expedition_stage == "citadel" and trail.expedition_target == "borg" and trail.regions.count == 3 and trail.difficulty_id == "easy",
		"The resumed expedition has the selected stage, scope, quarry, and difficulty")
	check(float(trail.expedition_effects.max_hp_flat + trail.meal_effects.max_hp_flat) == 40.0 and trail.profile.stock("trail_tonic") == 0, "The existing expedition keeps its preparation without spending it again")
	var remaining_foes := trail.pack.filter(func(foe): return foe is Enemies.Foe)
	check(remaining_foes.size() == trail.hunt_trails.active_site().living and remaining_foes.all(func(foe): return foe.trail_site == 0),
		"Only the remaining trail objectives survive the ordinary-enemy cleanup")
	check(trail.field.gems.any(func(gem): return gem.value == 23), "Loose experience crystals survive the restart")
	trail.free()
	var game := await continue_run("live.json")
	var saved := Checkpoint.available(Profile.new(save_path, true))
	check(game.waves.wave == saved.waves.wave and game.elapsed == saved.game.elapsed and game.clock == saved.waves.real_time, "The raid schedule and both clocks resume at the marker")
	check(game.waves.checkpoint_raid == 0 and game.waves.plan.all(func(row): return row.gate == 0) and game.run_gold == saved.game.run_gold, "The completed marker is consumed by the schedule without replaying salary or rolling gates")
	var live_wave := int(saved.waves.pending_raids[0])
	var resumed_raid := raid_roster(game, live_wave)
	var saved_raid := saved_raid_roster(saved, live_wave)
	check(game.enemies.raid_active(game, live_wave) and not saved_raid.is_empty() and resumed_raid.size() == saved_raid.size(),
		"The unfinished major raid remains active with the same number of enemies after a process restart")
	check(total_raid_hp(resumed_raid) == total_raid_hp(saved_raid) and resumed_raid == saved_raid,
		"The raid keeps the same total health and each enemy's remaining health, location, goal, collider and combat stats")
	check(game.pack.filter(func(foe): return foe is Enemies.Foe).size() == saved.pack.foes.size(),
		"Living soldiers from other raids survive a checkpoint as well")
	check(game.camp.hp == 712.5 and game.hp == 78.5 and game.level == 6 and game.xp == 25 and game.levels == {"dagger": 2, "whetstone": 1} and game.inventory.boar_tusk == 6,
		"The saved hearth, hero, build and loot resume together")
	check(game.hero.position == saved.position and game.rng.seed == saved.rng_seed and game.rng.state == saved.rng_state, "The exact hero position and RNG state survive the process restart")
	var prey: Bosses.Target = game.bosses.active.back()
	check(prey.kind == "final" and prey.retreat == Bosses.Retreat.HEALING and prey.retreats == 1 and prey.parts[0].hp == 0.0 and not game.bosses.is_targetable(prey),
		"The prey keeps its phase, broken part, healing retreat and targetability")
	check(game.hunt_trails.nest_revealed and game.hunt_trails.followed == game.hunt_trails.sites.size(), "The finished trail stays completed")
	check(not paused and game.hud.panel == Arena.HUD.ViewMode.FIELD, "Continuing returns directly to the live game")
	var original_path := save_path
	game.profile._path = directory + "missing/settlement.json"
	game.finish(false)
	check(not game.result_saved and not Profile.new(original_path).expedition_checkpoint().is_empty(), "A failed settlement retains the resumable marker")
	game.profile._path = original_path
	check(game._commit_run_end() and game._commit_run_end(), "A game-over write can be retried and is idempotent")
	var settled := Profile.new(original_path)
	check(settled.settled_expeditions() == 1 and settled.expedition_checkpoint().is_empty() and settled.data.gold == 0, "Settlement and checkpoint removal share one durable save")
	game.free()
	paused = false
	for version in [1, 2, 3]:
		save_path = directory + "legacy%d.json" % version
		var legacy := create_game()
		var loaded := Profile.new(save_path)
		check(legacy.mode == Arena.Mode.PLAYING and legacy.elapsed == 0.0 and legacy.level == 1
			and legacy.difficulty_id == "easy" and legacy.regions.count == 2, "Legacy run starts fresh on its previous difficulty")
		check(loaded.expedition_checkpoint().is_empty() and loaded.data.gold == 245 and loaded.stock("boar_tusk") == 6,
			"Legacy migration preserves existing wallet and checkpoint-era recoverable rewards")
		check(not loaded.data.has("port_growth") and loaded.data.bond_levels.valen == 3 and loaded.data.story_flags.chapter_1,
			"Legacy migration refunds growth and preserves bond and story metadata")
		check(loaded.data.codex_kills.miniboss_briar_alpha == 2, "Migration preserves codex entries earned before the old checkpoint")
		check(loaded.migrate_run_save() and loaded.data.gold == 245, "Legacy rewards migrate once")
		legacy.free()
	var after_hunt := await continue_run("after-hunt.json")
	check(after_hunt.hunt_complete and after_hunt.bosses.active.all(func(boss): return boss.kind != "final"),
		"Continuing after a hunt does not resurrect the same day's quarry")
	after_hunt.elapsed = 1440.0
	after_hunt._update_day_clock()
	check(not after_hunt.hunt_complete and after_hunt.hunt_trails.start_wins == after_hunt.waves.wins,
		"The next day opens a fresh clue chain with a new victory baseline")
	after_hunt.free()
	save_path = directory + "fresh.json"
	var fresh := create_game()
	var new_run := fresh.hud.screens.sheet.find_child("NewExpedition", true, false) as Button
	check(new_run != null, "A native New expedition button is available alongside Continue")
	if new_run:
		new_run.pressed.emit()
		check(fresh.mode == Arena.Mode.PLAYING and fresh.elapsed == 0.0 and fresh.level == 1 and fresh.town.near_id() == "guild"
			and Profile.new(save_path).expedition_checkpoint().is_empty(), "New run clears the marker and starts live in Brent")
	fresh.free()
	check(not Profile.new(directory + "trail.json").expedition_checkpoint().is_empty(), "Settling or replacing one save never invalidates another save's checkpoint")
	finish_test("restart")


func finish_test(phase: String) -> void:
	print("m1_expedition_checkpoint %s pid=%d checks=%d failures=%d" % [phase, OS.get_process_id(), checks, failures])
	quit(int(failures > 0))

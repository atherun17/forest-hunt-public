extends SceneTree
## Native, fixed-60-Hz gameplay. Run with --headless --fixed-fps 60 --script
## ../tests/r3_first_runs.gd -- --evidence-dir=<absolute directory> [--runs=10] [--seed-offset=0] [--difficulty=normal|easy].
## No manual simulation ticks, stat changes, debug grants, speed key or forced deaths.

const Game := preload("res://game.gd")
const FixedInputGame := preload("fixed_input_game.gd")
const Profile := preload("res://village_profile.gd")
const Enemies := preload("res://enemies.gd")
const Pilot := preload("progression_pilot.gd")
const SEEDS := [1911, 1912, 1913, 1914, 1915, 1916, 1917, 1918, 1919, 1920]

# Game randomizes in _ready. This child seeds immediately before the unchanged
# Enemies.start call, including the opening pack. All combat methods are inherited.
class SeededEnemies extends Enemies:
	var encounter_seed: int
	func _ready() -> void:
		get_parent().rng.seed = encounter_seed

var directory := ""
var requested := SEEDS.size()
var seed_offset := 0
var difficulty := "normal"
var failures := 0
var rows: Array = []
var report: Array[String] = []
var started := Time.get_ticks_msec()

func source_hashes() -> Dictionary:
	var hashes := {}
	for path in ["game.gd", "village_profile.gd", "town_world.gd", "town_art.gd", "day_clock.gd", "actors.gd", "enemy_art.gd", "forest.gd",
		"art/toon_kit.gd", "art/asset_slots.gd", "art/encounter_figures.gd", "art/encounter_signs.gd", "data/town_map.json", "../tests/r3_first_runs.gd", "../tests/progression_pilot.gd", "../tests/fixed_input_game.gd",
		"enemies.gd", "bosses.gd", "combat.gd", "wild_magic.gd", "gems.gd",
		"data/run.json", "data/spawns.json", "data/encounters.json", "data/enemies.json", "data/weapons.json", "data/passives.json", "data/materials.json", "data/port_services.json", "data/act1-village.json"]:
		hashes[path] = FileAccess.get_sha256("res://" + path)
	return hashes

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--evidence-dir="):
			directory = arg.trim_prefix("--evidence-dir=").trim_suffix("/") + "/"
		elif arg.begins_with("--difficulty="):
			difficulty = arg.trim_prefix("--difficulty=")
			if difficulty not in ["normal", "easy"]:
				quit(2)
				return
		elif arg.begins_with("--runs="):
			requested = clampi(int(arg.trim_prefix("--runs=")), 1, SEEDS.size())
		elif arg.begins_with("--seed-offset="):
			seed_offset = clampi(int(arg.trim_prefix("--seed-offset=")), 0, SEEDS.size() - 1)
	requested = mini(requested, SEEDS.size() - seed_offset)
	if directory.is_empty():
		push_error("Pass an independent writable --evidence-dir")
		quit(2)
		return
	if not FileAccess.file_exists("res://town_world.gd"):
		push_error("Physical town integration is not ready: res://town_world.gd is missing")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(directory)
	call_deferred("run")

func note(line: String) -> void:
	report.append(line)
	print(line)

func check(ok: bool, label: String) -> bool:
	if not ok:
		failures += 1
		note("FAIL " + label)
	return ok

func new_game(p, encounter_seed: int):
	seed(encounter_seed)
	var g := FixedInputGame.new()
	g.profile = p
	var seeded := SeededEnemies.new()
	seeded.encounter_seed = encounter_seed
	g.enemies.free()
	g.enemies = seeded
	return g

func run() -> void:
	var sources := source_hashes()
	note("R3 authentic native first expeditions; Godot=" + Engine.get_version_info().string)
	note("runtime_user_data=" + OS.get_user_data_dir())
	note("physics=60Hz; fixed-fps=60; time_rate=1; real Game physics callbacks; seeded opening pack; independent scratch save per seed")
	note("combat input guard counts physics ticks; production duration and release requirement are preserved")
	note("controls=movement, held sword, raid calls, major raid recall, hearth defense, available awakening + offered upgrade cards; no F3/F4, invulnerability injection, buffs, manual damage or synthetic outcomes")
	check(Engine.physics_ticks_per_second == 60 and is_equal_approx(root.get_physics_process_delta_time(), 1.0/60.0), "native physics timestep is 1/60 second")
	note("seed outcome elapsed_seconds kills level cards blueprint_unlocked saved_blueprint_level gold_before_purchase materials_before_purchase")
	for index in requested:
		var encounter_seed: int = SEEDS[seed_offset + index]
		var save_path := directory + "run-%d-%d-%d.json" % [encounter_seed, OS.get_process_id(), Time.get_ticks_usec()]
		var p = Profile.new(save_path)
		check(not p.has_save() and p.data.gold == 0 and p.globals().is_empty(), "independent zero-upgrade empty save seed=%d" % encounter_seed)
		check(p.remember_difficulty(difficulty), "persist only the difficulty preference")
		var g = new_game(p, encounter_seed)
		root.add_child(g)
		check(g.mode == Game.Mode.PLAYING and not g.has_result and g.town.near_id() == "guild", "Fresh start runs in Brent")
		check(g.difficulty_id == difficulty and g.hp == 120 and g.revives_left == 0 and g.permanent.is_empty()
			and g.expedition_effects.is_empty(), "Unmodified fresh combat starts on configured difficulty")
		var opening: Array = []
		for foe in g.pack:
			opening.append([foe.kind, foe.position.x, foe.position.z])
		var cards: Array = []
		var moved_frames := 0
		while not g.has_result and not g.hunt_complete and g.elapsed < 900.0:
			if g.mode == Game.Mode.CHOOSING:
				Input.action_release("attack")
				cards.append(Pilot.choose_card(g))
			elif g.mode == Game.Mode.PLAYING:
				Input.action_press("attack")
				if moved_frames % 6 == 0:
					Pilot.combat_drive(g, true)
					if g.awaken_unlocked and g.awaken.ready() and g.nearest(5.0):
						g.awaken.request()
				moved_frames += 1
			await physics_frame
		Input.action_release("attack")
		Pilot.release_actions()
		var hunted: bool = g.hunt_complete and g.profile.data.codex_kills.get("borg", 0) == 1
		check(not hunted or not g.has_result, "Hunting success leaves the run active")
		check(g.time_rate == 1 and g.spent_gold == 0 and moved_frames > 0, "ordinary speed and movement, no paid rerolls")
		check(not cards.has("ward"), "no invulnerability card selected")
		var before: Dictionary = p.data.duplicate(true)
		var blueprint := ""
		for id in p.recipes.blueprints:
			if p.quote("blueprints", id).status == "ok":
				blueprint = id
				break
		var purchased: bool = not blueprint.is_empty() and p.buy("blueprints", blueprint)
		var loaded = Profile.new(save_path)
		check(purchased and loaded.level_of("blueprints", blueprint) == 1 and loaded.data.gold == before.gold, "actual material-only forge unlock persists seed=%d" % encounter_seed)
		var row := {"seed":encounter_seed,"outcome":"hunt" if hunted else "destroyed" if g.camp.is_down() else "incomplete", "elapsed":g.elapsed,
			"cause":"borg" if hunted else ("wardstone" if g.camp.is_down() else "time_limit"),
			"kills":g.kills,"level":g.level,"cards":cards,"purchased":purchased,"blueprint":blueprint,"saved_blueprint_level":loaded.level_of("blueprints",blueprint),
			"wallet_before_purchase":before,"save":save_path,"opening_pack":opening,"movement_frames":moved_frames,"build":g.levels.duplicate(true)}
		rows.append(row)
		note("%d %s %.2f %d %d %d %s %d %d %s" % [encounter_seed,row.outcome,g.elapsed,g.kills,g.level,cards.size(),str(purchased),row.saved_blueprint_level,before.gold,JSON.stringify(before.materials)])
		var file := FileAccess.open(directory + "run-%d.json" % encounter_seed, FileAccess.WRITE)
		file.store_string(JSON.stringify(row, "\t"))
		file.close()
		paused = false
		g.set_physics_process(false)
		# Let the first-night howl release its playback before freeing the arena.
		g.motive_field.reset()
		await process_frame
		g.free()
		await process_frame
	check(sources == source_hashes(), "gameplay source and economy unchanged throughout measurement")
	var manifest := FileAccess.open(directory + "sources.json", FileAccess.WRITE)
	manifest.store_string(JSON.stringify({"sha256":sources,"engine":Engine.get_version_info(),"arguments":OS.get_cmdline_args()}, "\t"))
	manifest.close()
	var seconds := 0.0
	var hunts := 0
	var purchases := 0
	for row in rows:
		seconds += float(row.elapsed)
		hunts += int(row.outcome == "hunt")
		purchases += int(row.purchased)
	if requested == SEEDS.size():
		var required := 9 if difficulty == "easy" else 6
		check(hunts >= required, "%s first hunt requires %d/%d prey defeats" % [difficulty, required, SEEDS.size()])
	note("SUMMARY completed=%d distinct_seeds=%d hunt_failures=%d hunts=%d sword_purchased=%d mean_seconds=%.2f wall_seconds=%.2f failures=%d" % [rows.size(),rows.size(),rows.size()-hunts,hunts,purchases,seconds/maxi(1,rows.size()),(Time.get_ticks_msec()-started)/1000.0,failures])
	var output := FileAccess.open(directory + "firsthunt.txt", FileAccess.WRITE)
	output.store_string("\n".join(report) + "\n")
	output.close()
	quit(0 if failures == 0 else 1)

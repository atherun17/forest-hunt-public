extends SceneTree
## Fixed 60 Hz production combat with a common movement and upgrade pilot.
## -- --seed=N --meta=M0 --auto-select --output=/scratch/result.json
## A persistent campaign omits --meta and supplies --profile=/scratch/wallet.json.

const Game := preload("res://game.gd")
const FixedInputGame := preload("fixed_input_game.gd")
const Profile := preload("res://village_profile.gd")
const Enemies := preload("res://enemies.gd")
const Pilot := preload("progression_pilot.gd")
const DELTA := 1.0 / 60.0

class SeededEnemies extends Enemies:
	var encounter_seed: int
	func _ready() -> void:
		get_parent().rng.seed = encounter_seed

class MeasuredGame extends FixedInputGame:
	var times := {}
	var breaks: Array = []
	var boss_level = null
	var body_damage := 0.0
	var received := 0.0
	var sim_tick := 0
	var has_chosen_card := false
	var swings_after_first_card := 0

	func count_cue(cue: String) -> void:
		if cue in ["sword_1", "sword_2", "sword_3"] and has_chosen_card:
			swings_after_first_card += 1

	func record_event(kind: String, id: String) -> void:
		if kind in ["mini_spawn", "mini_kill", "boss_spawn", "phase_2", "boss_kill"]:
			times[kind] = elapsed
		if kind == "boss_spawn":
			boss_level = level
		if kind == "part_break":
			breaks.append({"id": id, "time": elapsed})
		super(kind, id)

	func damage_enemy(enemy, damage: float, knock: Vector3, weapon_part_multiplier := 1.0, manual := false, earns_rage := true, blade_stage := 0, basic_hit := false, dash_hit := false) -> void:
		var core: bool = is_instance_valid(enemy) and enemy.kind == "final"
		var before: float = enemy.hp if core else 0.0
		super(enemy, damage, knock, weapon_part_multiplier, manual, earns_rage, blade_stage, basic_hit, dash_hit)
		if core:
			body_damage += maxf(0.0, before - enemy.hp)

	func take_damage(amount: float, attacker = null) -> void:
		if invulnerable <= 0 and mode == Mode.PLAYING:
			received += minf(hp, maxf(1.0, amount - float(defaults.armor_flat) - stat("armor_flat")))
		super(amount, attacker)

static func args() -> Dictionary:
	var result := {}
	var pending := ""
	for token in OS.get_cmdline_user_args():
		if token.begins_with("--"):
			var fields := token.trim_prefix("--").split("=", true, 1)
			pending = fields[0]
			result[pending] = fields[1] if fields.size() == 2 else true
		elif not pending.is_empty():
			result[pending] = token
			pending = ""
	return result

# The M3/M5 rows enter the named run; M1 means after purchasing run 1's growth.
# Unspecified slots in the design use the dagger card, orb sidearm, and head armor.
static func preset(profile, name: String) -> void:
	if name == "M0":
		return
	var state: Dictionary = profile.data
	state.first_expedition_settled = true
	state.settled_expeditions = 1 if name == "M1" else int(name.trim_prefix("M")) - 1
	state.port_growth = {"sword": 1, "bracelet": 1}
	if name == "M1":
		return
	state.facility_levels = {"blacksmith": 1, "alchemy_lab": 1}
	if name == "M3":
		return
	state.port_growth.sword = 2
	state.facility_levels.rune_altar = 1
	state.weapon_tiers = {"starlight_dagger": 2}
	state.armor_grades = {"head": 1}
	if name == "M10":
		state.weapon_tiers = {"starlight_dagger": 4, "guardian_rune_orb": 2}
		state.armor_grades.head = 2
		state.facility_levels = {"blacksmith": 3, "alchemy_lab": 3, "rune_altar": 3}

static func elapsed_between(times: Dictionary, start: String, end: String):
	if times.has(start) and times.has(end):
		return float(times[end]) - float(times[start])
	return null

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await measure(self)

static func measure(tree: SceneTree) -> void:
	var options := args()
	if not options.has("auto-select") or not options.has("output") or not options.has("seed"):
		push_error("Pass --seed=N --auto-select --output=PATH and --meta=M0|M1|M3|M5|M10 or --profile=PATH")
		tree.quit(2)
		return
	var output: String = str(options.output).replace("\\", "/")
	var profile_path: String = str(options.get("profile", output + ".profile.json")).replace("\\", "/")
	var meta_name: String = str(options.get("meta", "carry"))
	if meta_name not in ["M0", "M1", "M3", "M5", "M10", "carry"] or (meta_name == "carry" and not options.has("profile")) or (meta_name != "carry" and FileAccess.file_exists(profile_path)):
		push_error("Invalid preset or preset would overwrite an existing wallet")
		tree.quit(2)
		return
	DirAccess.make_dir_recursive_absolute(output.get_base_dir())
	DirAccess.make_dir_recursive_absolute(profile_path.get_base_dir())
	var p := Profile.new(profile_path)
	if meta_name != "carry":
		preset(p, meta_name)
	var before := p.data.duplicate(true)
	var difficulty := str(options.get("difficulty", "normal"))
	if difficulty not in ["easy", "normal"]:
		push_error("Unknown difficulty: " + difficulty)
		tree.quit(2)
		return
	if not p.remember_difficulty(difficulty):
		push_error("Difficulty preference could not be saved")
		tree.quit(2)
		return
	var encounter_seed := int(options.seed)
	seed(encounter_seed)
	var game := MeasuredGame.new()
	game.profile = p
	var seeded := SeededEnemies.new()
	seeded.encounter_seed = encounter_seed
	game.enemies.free()
	game.enemies = seeded
	Game.launch_next_run = true
	tree.root.add_child(game)
	# Manually pump the same 60 Hz step used by Game._physics_process. Yield only
	# to dispose of queued nodes, never to let Godot run a second physics step.
	game.set_physics_process(false)
	game.combat_cue.connect(game.count_cue)
	var cards: Array = []
	var wave_health := {}
	var raid_damage := {}
	game.camp.struck.connect(func(raid: int, damage: float) -> void:
		raid_damage[raid] = float(raid_damage.get(raid, 0.0)) + damage)
	var hearth_min_hp: float = game.camp.hp
	var defend_hearth := options.has("defend-hearth")
	var auto_only := options.has("auto-blade-only")
	if not auto_only:
		Input.action_press("attack")
	while not game.has_result and not game.hunt_complete and game.elapsed < 1500.0:
		if game.mode == Game.Mode.CHOOSING:
			Input.action_release("attack")
			cards.append(Pilot.choose_card(game))
			game.has_chosen_card = true
			continue
		if game.mode != Game.Mode.PLAYING:
			break
		if game.sim_tick % 6 == 0:
			Pilot.combat_drive(game, defend_hearth)
			if options.has("use-awaken") and game.awaken_unlocked and game.awaken.ready() and game.nearest(5.0):
				game.awaken.request()
		game.step_simulation(DELTA)
		if game.advance_input_guard() and not auto_only:
			Input.action_press("attack")
		hearth_min_hp = minf(hearth_min_hp, game.camp.hp)
		var wave: int = game.waves.wave
		if wave > 0:
			var sample: Dictionary = wave_health.get(wave, {"hero_min": game.hp})
			sample.hero_min = minf(sample.hero_min, maxf(0.0, game.hp))
			sample.nexus_end = 100.0 * game.camp.hp / game.camp.max_hp
			sample.kind = game.waves.current_plan().kind
			wave_health[wave] = sample
		game.sim_tick += 1
		if game.sim_tick % 60 == 0 and not game.has_result:
			await tree.process_frame
	Input.action_release("attack")
	Pilot.release_actions()
	var hunted := game.hunt_complete
	var durable := game._flush_rewards()
	var received_materials := {}
	for id in p.data.materials:
		var difference := int(p.data.materials[id]) - int(before.materials.get(id, 0))
		if difference != 0:
			received_materials[id] = difference
	var gold := int(p.data.gold) - int(before.gold)
	var duration = game.elapsed - float(game.times.boss_spawn) if game.times.has("boss_spawn") else null
	var row := {
		"seed": encounter_seed, "meta": meta_name, "difficulty": game.difficulty_id,
		"cause": "borg" if hunted else "hearth" if game.camp.is_down() else "timeout", "death_or_clear_t": game.elapsed,
		"mini_kill_dt": elapsed_between(game.times, "mini_spawn", "mini_kill"),
		"part1_t": null, "part2_t": null, "phase2_t": elapsed_between(game.times, "boss_spawn", "phase_2"),
		"boss_kill_t": elapsed_between(game.times, "boss_spawn", "boss_kill"), "kills": game.kills,
		"level_at_480": game.boss_level, "gold_banked": gold,
		"rare_banked": received_materials.get("rare_rune_fragment", 0), "damage_received": game.received,
		"outcome": "hunt" if hunted else "destroyed" if game.camp.is_down() else "incomplete",
		"boss_damage": game.body_damage, "boss_seconds": duration,
		"boss_dps": game.body_damage / duration if duration != null and duration > 0 else null,
		"artifact_gold": game.artifact_gold(),
		"auto_blade_only": auto_only, "auto_blade_enabled": p.data.auto_blade_enabled, "hearth_end_hp": game.camp.hp,
		"hearth_min_hp": hearth_min_hp, "hearth_max_hp": game.camp.max_hp,
		"waves": wave_health, "raid_hearth_damage": raid_damage, "events": game.times, "parts": game.breaks, "cards": cards,
		"wallet": p.data, "settlement": {"gold": gold, "materials": received_materials},
		"swings_after_first_card": game.swings_after_first_card, "pilot_version": 2,
		"banked": durable, "build": game.levels, "level": game.level
	}
	for i in mini(2, game.breaks.size()):
		row["part%d_t" % (i + 1)] = float(game.breaks[i].time) - float(game.times.boss_spawn)
	var handle := FileAccess.open(output, FileAccess.WRITE)
	if not handle:
		push_error("Cannot write " + output)
		tree.quit(2)
		return
	handle.store_string(JSON.stringify(row) + "\n")
	handle.close()
	print("%s seed %d: %s @ %.2fs, %d kills" % [meta_name, encounter_seed, row.outcome, game.elapsed, game.kills])
	var verified: bool = (hunted or game.camp.is_down()) and durable
	tree.paused = false
	game.free()
	tree.quit(0 if verified else 1)

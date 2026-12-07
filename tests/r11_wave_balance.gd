extends SceneTree

const Game := preload("res://game.gd")
const Map := preload("res://field_map.gd")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")
const STEP := 1.0 / 60.0
var failures := 0
var attacks := 0
var checks := 0
var scratch: String
var games := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		push_error(label)
		failures += 1

func fresh_game() -> Game:
	var game := Game.new()
	games += 1
	game.profile = Profile.new(scratch + str(games) + ".json", true)
	game.profile.set_regions_for_testing(3)
	Game.launch_next_run = true
	root.add_child(game)
	game.set_physics_process(false)
	# Isolate the prescribed manual and card loadouts from the innate blade.
	game.combat.starting_bracelet = {}
	game.apply_difficulty("normal")
	game.defaults.crit_chance = 0.0
	game.waves.wave = 1
	return game

func count_attack(cue: String) -> void:
	if cue in ["sword_1", "sword_2", "sword_3", "dagger"]:
		attacks += 1

func hits(kind: String, manual: bool) -> int:
	var game := fresh_game()
	game.levels = {} if manual else {"dagger": 1}
	game.rebuild_modifiers()
	game.combat_cue.connect(count_attack)
	var foe = game.enemies.spawn_timed_wave_foe(game, kind, 0)
	foe.position = game.hero.position + Vector3.BACK
	game.enemies.track(foe)
	attacks = 0
	for tick in 900:
		game.blade.step(STEP, game, Vector3.ZERO, manual)
		game.combat.step(STEP, game)
		if foe.hp <= 0:
			break
	check(foe.hp <= 0, kind + " defeated")
	game.free()
	return attacks

func ranged_checks(id: String) -> void:
	var game := fresh_game()
	game.levels = {id: 5}
	game.rebuild_modifiers()
	var foe = game.enemies.spawn_timed_wave_foe(game, "horn_boar", 0)
	var target_point := game.hero.position + Vector3.BACK * 2.0
	var camera_pos: Vector3 = game.camera.position
	var start_hp := 10000.0
	foe.hp = start_hp
	foe.position = target_point
	game.enemies.track(foe)
	# Turn the camera away while leaving the target in melee range.
	game.camera.position += game.camera.global_basis.x * 40.0
	for tick in 100:
		game.combat.step(STEP, game)
	check(game.combat.daggers.is_empty() and game.combat.magic.strikes.is_empty() and game.combat.magic.wisps.is_empty(), id + " cannot acquire an offscreen target")
	check(foe.hp == start_hp, id + " cannot hit an offscreen target")
	game.camera.position = camera_pos
	for tick in 240:
		game.combat.step(STEP, game)
		if not game.combat.daggers.is_empty() or not game.combat.magic.strikes.is_empty() or not game.combat.magic.wisps.is_empty():
			break
	check(not game.combat.daggers.is_empty() or not game.combat.magic.strikes.is_empty() or not game.combat.magic.wisps.is_empty(), id + " fires at visible target")
	# Keep the enemy under the impact point but move the viewport before impact.
	game.camera.position += game.camera.global_basis.x * 40.0
	for tick in 90:
		game.combat.step(STEP, game)
	check(foe.hp == start_hp, id + " cancels offscreen impact")
	game.camera.position = camera_pos
	for tick in 300:
		game.combat.step(STEP, game)
	check(foe.hp < start_hp, id + " hits after reentering view")
	# The horizontal axis makes this test independent of the orbit camera angle.
	var edge := game.hero.position + game.camera.global_basis.x * 10.15
	foe.position = edge
	game.enemies.track(foe)
	game.camera.position = camera_pos + edge - game.hero.position
	check(game.camera.is_position_in_frustum(foe.global_position + Vector3.UP * 0.5), id + " range check uses a visible target")
	var before: float = foe.hp
	for tick in 300:
		game.combat.step(STEP, game)
	check(foe.hp == before and not game.enemies.ranged_eligible(game, foe, 99.0), id + " never damages beyond ten metres")
	game.free()

func wave_checks() -> void:
	var game := fresh_game()
	var meadow := {"charging_stag": 66, "briar_wolf": 78, "horn_boar": 110}
	for kind: String in meadow:
		check(game.enemies_data[kind].hp == meadow[kind], kind + " base HP")
	var outer: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/enemies_z23.json")).enemies
	var prior := {"reed_lizard": 44, "fog_frog": 58, "leech_swarm": 26,
		"ruin_hound": 68, "wing_mutant": 50, "ore_beetle": 44}
	for kind: String in prior:
		check(outer[kind].hp == roundi(prior[kind] * 2.75), kind + " outer-zone ordinary HP")
	var expected_growth := {"easy": 0.85, "normal": 1.0}
	for difficulty: String in expected_growth:
		game.apply_difficulty(difficulty)
		var growth: float = expected_growth[difficulty]
		check(game.difficulty_id == difficulty and is_equal_approx(game.enemy_growth_mult(), growth), difficulty + " applies its configured growth")
		for wave in range(1, 22):
			game.waves.wave = wave
			var tier := floori(float(wave - 1) / 4)
			game.waves.reinforce_tier = tier
			var diff := growth * (1.0 + mini(2, wave - 1) * 0.12 * maxf(0.0, growth - 1.0))
			var base := roundf(game.enemies_data.briar_wolf.hp * diff)
			var solar := Game.DayClock.raid_slot(wave)
			var night := solar == Game.DayClock.daylight_slots()
			var day := Game.DayClock.raid_day(wave)
			var mult := (1.0 + 0.02 * mini(solar, Game.DayClock.daylight_slots() - 1)) * lerpf(1.0, minf(1.3, pow(1.1, day - 1)), 1.0 if night else 0.5)
			var pack = game.enemies.spawn_timed_wave_foe(game, "briar_wolf", 0)
			check(pack.hp == roundf(base * mult), "%s W%d regular HP" % [difficulty, wave])
			game.enemies.spawn_wave_elites(game, Map.RAID_GATE_ID, 1)
			var elite = game.pack.back()
			check(pack.spawn_gate == Map.RAID_GATE_ID and elite.spawn_gate == Map.RAID_GATE_ID and
				Map.contains(Map.RAID_ENTRY, Map.local(pack.position)) and Map.contains(Map.RAID_ENTRY, Map.local(elite.position)),
				"%s W%d regular and elite use the northeast entrance" % [difficulty, wave])
			var authored := wave - day
			if authored >= 17:
				authored = 13 + posmod(authored - 17, 4)
			check(elite.elite and elite.hp == roundf(roundf(3.6 * base * (1.0 + 0.07 * (16 if night else authored))
				* lerpf(1.0, pow(1.4, day - 1), 1.0 if night else 0.5)) * pow(1.15, tier)), "%s W%d elite HP" % [difficulty, wave])
		game.bosses.trigger_final_boss(game)
		var core = game.bosses.active.back()
		var boss_scale := 2.08 * growth * (1.0 + 0.24 * maxf(0.0, growth - 1.0)) * pow(1.25, 2)
		check(core.max_hp == roundf(9600 * boss_scale * 1.43), difficulty + " late prey body HP reaches the raid cap")
		check(core.parts.size() == 2 and core.parts.all(func(part): return part.max_hp == roundf(1600 * boss_scale)), difficulty + " prey part HP")
		game.bosses.spawned.erase(core.id)
	game.free()

func run() -> void:
	scratch = Scratch.create("r11-balance")
	var counts := {"charging_stag": [4, 4], "horn_boar": [6, 7], "briar_wolf": [4, 5]}
	for kind: String in counts:
		var hand := hits(kind, true)
		var dagger := hits(kind, false)
		check([hand, dagger] == counts[kind], kind + " manual swings and rank-one dagger card projectiles")
		print("HITS %s manual=%d dagger=%d" % [kind, hand, dagger])
	for id: String in ["dagger", "ancient_lightning", "sylph_flame"]:
		ranged_checks(id)
	wave_checks()
	Scratch.clear(scratch)
	print("r11_wave_balance checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))

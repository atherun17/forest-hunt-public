extends SceneTree

const Game := preload("res://game.gd")
const Roster := preload("res://mb/enemy_roster.gd")
const Map := preload("res://field_map.gd")
const Clock := preload("res://day_clock.gd")
const Scratch := preload("test_scratch.gd")
var checks := 0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func run() -> void:
	var scratch := Scratch.create("mb-c09-roster")
	Game.launch_next_run = true
	var game := (preload("res://main.tscn") as PackedScene).instantiate() as Game
	game.profile = Game.Profile.new(scratch.path_join("normal.json"))
	game.profile.remember_difficulty("normal")
	root.add_child(game)
	game.set_physics_process(false)
	game.form_ui._pick_weapon("sword")
	check(game.mode == Game.Mode.PLAYING and Roster.enabled(game), "main uses MB enemy roster")
	check(game.camp.max_hp == 900.0 and game.camp.hp == 900.0, "wardstone starts at GDD health")
	_check_alpha(game)
	_check_camps(game)
	_check_raids(game)
	for key in ["borg", "mirage", "ark_04"]:
		var row := game.bosses._native_hunt_row(game.bosses.prey_rows[key])
		check(row.has("native") and is_equal_approx(row.total_hp, float(row.native.hp) * Roster.STRENGTH_SCALE),
			key + " binds source HP and applies the trial scale to prey")
	var companion := Roster.companion("valen", 20)
	check(companion.hero and companion.level == 20 and companion.player_slots == 0 and not companion.share_xp and companion.credit_owner,
		"companion uses hero scaling and owner credit without a player slot")
	check(not Roster.companion("lina", 20).hero and Roster.companion("lina", 20).hp == 2000.0,
		"summon reference keeps fixed authored HP")
	game.free()
	Scratch.clear(scratch)
	print("MB-C09 checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)


func _check_alpha(game: Game) -> void:
	# PT-03b: the first field boss has a local authored damage budget, not
	# the imported small-boss basic attack budget (which is over 5x higher).
	var authored: Dictionary = game.bosses.encounters.minibosses[0]
	var tuned := game.bosses._native_hunt_row(authored)
	check(tuned.has("native") and tuned.has("native_reward")
		and is_equal_approx(float(tuned.hp), float(tuned.native.hp) * Roster.STRENGTH_SCALE),
		"alpha retains native HP, stats and rewards")
	check(tuned.patterns[0].id == "briar_lunge" and tuned.patterns[0].damage == 24.0
		and tuned.patterns[0].telegraph_sec == authored.patterns[0].telegraph_sec,
		"alpha lunge keeps authored damage and warning")
	check(tuned.patterns[1].id == "briar_howl" and tuned.patterns[1].damage == 18.0
		and tuned.patterns[1].telegraph_sec == authored.patterns[1].telegraph_sec,
		"alpha howl keeps authored damage and warning")
	var old := Roster.tune_boss(authored, tuned.native.unit)
	check(old.patterns[0].damage > 120.0 and old.patterns[1].damage > 90.0,
		"generic native boss scaling remains separate from alpha")


func _check_camps(game: Game) -> void:
	# Live HP and mean melee damage include the first Normal upgrade and trial strength.
	var samples := {
		"meadow": ["ngnb", 2025.0, 2.0, 25.0, 94.0, 2.1875],
		"reedwood": ["nmfs", 6700.0, 8.0, 370.0, 236.0, 11.5625],
		"citadel": ["nnrg", 22000.0, 17.0, 3000.0, 703.0, 78.95],
	}
	for region: String in samples:
		var expected: Array = samples[region]
		var camp: Dictionary = Roster.TABLE.regions[region].camps[0]
		var row := Roster.stats(camp.unit)
		check(row.unit == expected[0] and row.hp == expected[1] and row.armor == expected[2] and row.attack_base == expected[3],
			region + " source unit base health, armor and weapon")
		print("SOURCE ", region, " ", row.unit, " hp=", row.hp, " armor=", row.armor, " attack_base=", row.attack_base)
		var count := 0
		var sample_spot := -1
		for spot in Map.creep_sites.size():
			var site: Dictionary = Map.creep_sites[spot]
			if Game.Profile.Regions.rows[site.region].id != region:
				continue
			var index: int = int(Map.creep_rules.mb.reference_index[region][site.id.get_slice("/", 1)])
			check(index >= 0 and index < Roster.TABLE.regions[region].camps.size(), site.id + " references a regional unit")
			if index == 0 and sample_spot == -1:
				sample_spot = spot
			count += 1
		check(count > 0, "all regions have live camp slots")
		check(sample_spot >= 0, region + " has a live slot for the source sample")
		if sample_spot < 0:
			continue
		var before := game.pack.size()
		game.enemies._spawn_creeps(game, sample_spot)
		check(game.pack.size() > before, region + " spawns its sample camp")
		if game.pack.size() <= before:
			continue
		var foe: Game.Enemies.Foe = game.pack[before]
		check(foe.stats.native.unit == expected[0] and foe.stats.native.armor == expected[2],
			region + " live camp binds the source unit and armor")
		check(foe.hp == expected[4] and foe.max_hp == expected[4] and is_equal_approx(foe.stats.melee_damage, expected[5]),
			region + " live camp has trial-scaled health and melee damage")
	check(game.enemies._next_native_refill(0, 0.0) == 130.0, "first always camp appears at 130 s")
	check(game.enemies._next_native_refill(0, 130.0) == 240.0, "refill uses the shared 110 s interval")


func _check_raids(game: Game) -> void:
	var first_night := Clock.daylight_slots() + 1
	check(not game.waves._plan_for(1).night and game.waves._plan_for(first_night).night
		and not game.waves._plan_for(first_night + 1).night, "Authored daylight, night and next-cycle raid order")
	check(Roster.TABLE.waves.size() == 40 and Roster.commander_reference(5).unit == "Uvng",
		"D03 source table ends with the fifth commander")
	var first_plan := game.waves.next_plan()
	var source: Dictionary = first_plan.get("native_raider", {})
	check(source.get("unit") == "ugho" and source.get("level") == 2 and source.get("hp") == 1200
		and source.get("count") == 30 and source.get("salary") == 4000, "first raid plan binds the D03 source row")
	check(game.waves.scaled_count(first_plan) == 12 and not game.waves.recall_window_active(),
		"first Normal daylight raid sends 12 raiders without a recall window")
	var before := game.pack.size()
	game.waves.step(30.0)
	check(game.waves.wave == 0 and game.profile.data.gold == 0, "Waiting starts no daylight raid")
	check(game.waves.call_next(), "First daylight raid accepts a call")
	game.waves.step(0.0)
	check(game.waves.salaries_paid == 0 and game.profile.data.gold == 0, "The call itself pays nothing")
	check(game.pack.size() > before, "first daylight raid spawns a raider")
	if game.pack.size() > before:
		var foe: Game.Enemies.Foe = game.pack[before]
		var native: Dictionary = foe.stats.native
		check(native.unit == "ugho" and native.level == 2 and native.hp == 2744 and native.armor == 0.0
			and native.attack_base == 60 and native.dice == 5 and native.sides == 2 and native.evade_pct == 0.0,
			"first live raider retains D03 stats with Rema and Resm")
		check(foe.hp == 69.0 and foe.max_hp == 69.0 and is_equal_approx(foe.stats.melee_damage, 1.6875),
			"first live raider has trial-scaled health and mean melee damage")

	game.elapsed = 479.98
	game.waves.step(10.0)
	for foe in game.pack.duplicate():
		if foe is Game.Enemies.Foe and foe.raid_wave == 1:
			game.enemies._remove_quietly(game, foe)
	game.waves.settle_clears()
	check(game.waves.wins == 1 and game.profile.data.gold == 50, "First daylight raid pays 50 gold on clear")
	game._offer_hunt_level_up()
	check(game.mode == Game.Mode.CHOOSING, "First daylight victory offers a level reward")
	if game.mode == Game.Mode.CHOOSING:
		game.choose_upgrade(0)
	game.waves.wave = first_night - 1
	check(game.waves.recall_window_active(), "recall is available before the first night raid")
	check(game.waves.call_next(), "The night raid accepts a call")
	game.step_simulation(0.02)
	var night_plan := game.waves.current_plan()
	check(game.waves.wave == first_night and game.day_phase == "night" and night_plan.night
		and night_plan.kind == "big" and night_plan.gate == Map.RAID_GATE_ID, "The accepted night raid starts at the northeast gate")
	check(first_night in game.waves.pending_raids and game.waves.recall_window_active(),
		"first night raid keeps the recall window active")
	var commanders := game.bosses.active.filter(func(boss): return boss.raid_wave == first_night)
	check(commanders.size() == 1, "first night raid spawns one commander")
	if commanders.size() != 1:
		return
	var boss: Game.Bosses.Target = commanders[0]
	var native: Dictionary = boss.row.native
	check(native.unit == "Hmgd" and native.level == 45 and native.hp == 9800 and is_equal_approx(native.armor, 32.6)
		and native.attack_base == 926 and native.dice == 2 and native.sides == 14 and native.evade_pct == 50.0,
		"first Normal night boss retains D03 level, health, armor, weapon and evasion")
	check(is_equal_approx(boss.row.hp, 245.0) and is_equal_approx(boss.hp, 245.0) and is_equal_approx(boss.max_hp, 245.0),
		"first live night boss has trial-scaled health")
	check(boss.row.patterns[0].telegraph_sec == 0.9 and is_equal_approx(boss.row.patterns[0].damage, 35.2875),
		"first live night boss keeps the authored warning and applies trial-scaled lunge damage")

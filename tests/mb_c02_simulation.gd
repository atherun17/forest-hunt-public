extends SceneTree

const Sim := preload("res://mb/simulation.gd")
const FIXTURES := "res://mb/simulation_fixtures/"

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_test_source_stats()
	_test_a000()
	_test_creep()
	_test_resume()
	_test_rejections()
	print("MB-C02 simulation: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures else 0)


func _test_source_stats() -> void:
	var config := _fixture("dummy")
	config.level = 1
	config.a000_rank = 0
	config.items = []
	var bare := _simulate(config, 128)
	var stats: Dictionary = bare.summary.hero.stats
	_check(stats.max_hp == 1525.0 and stats.max_mana == 300.0 and _near(stats.armor, 3.7),
			"Nbrn v16988 object fields and shared attribute calculation")
	_check(stats.attack_base == 837.0 and stats.dice == 2 and stats.sides == 14,
			"Nbrn Chaos basic base and dice")
	_check(_near(stats.attack_interval, 1.0 / 3.37) and stats.hp_regen == 0.0
			and _near(stats.mana_regen, 1.81), "AIsx and day regeneration")
	var attack_ticks: Array = []
	for row: Dictionary in _events(bare.rows, "attack"):
		attack_ticks.append(row.tick)
	_check(attack_ticks == [0, 18, 36, 54, 72, 90, 107, 125],
			"60 Hz cooldown keeps the fractional phase")
	_check(_events(bare.rows, "proc").is_empty(), "unlearned A000 skips proc rolls")

	config.items = ["ram2", "brag", "ckng", "rhth", "rlif", "klmm"]
	var equipped := _simulate(config, 1)
	stats = equipped.summary.hero.stats
	_check(stats.attack_base == 1312 and stats.max_hp == 7275 and stats.max_mana == 900
			and _near(stats.armor, 11.2), "six original stat items affect derived attributes")
	_check(stats.hp_regen == 50 and _near(stats.attack_interval, 0.2),
			"Arel regeneration and stacked speed resolved through shared core")
	var start: Array = _events(equipped.rows, "state_start")
	_check(start.size() == 7 and start[1].item_id == "ram2" and start[6].slot == 6,
			"innate and each equipped item logged with original IDs and slots")
	_check(equipped.rows[0].excluded_hero_abilities == ["A03F"],
			"unresolved innate effect explicitly excluded")
	config.items = ["ram1"]
	stats = _simulate(config, 1).summary.hero.stats
	_check(stats.attack_base == 937 and stats.max_mana == 1700 and _near(stats.mana_regen, 10.21),
			"ram1 original intelligence and attack bonuses")
	config.items = ["rat3"]
	stats = _simulate(config, 1).summary.hero.stats
	_check(stats.attack_base == 937 and stats.max_hp == 2650,
			"rat3 original strength and attack bonuses")


func _test_a000() -> void:
	var config := _fixture("dummy")
	config.items = ["I03D"]
	config.commands = []
	var multipliers := [5, 8, 11, 14]
	for rank in range(1, 5):
		config.a000_rank = rank
		config.level = 1 + (rank - 1) * 30
		var result := _simulate(config, 1200)
		var successes := 0
		var failures := 0
		var correct := true
		var attack := {}
		var proc := {}
		for event: Dictionary in result.rows:
			match event.kind:
				"attack":
					attack = event
				"proc":
					proc = event
					if proc.triggered:
						successes += 1
					else:
						failures += 1
				"damage":
					var factor: float = float(multipliers[rank - 1]) if proc.triggered else 1.0
					correct = correct and (
						proc.effect_id == "A000" and proc.chance_pct == 10.0
						and proc.multiplier == multipliers[rank - 1]
						and proc.parent_id == attack.event_id and event.parent_id == attack.event_id
						and event.critical == proc.triggered and event.attack_type == "Chaos"
						and _near(event.calculated, attack.amount * factor * 1.1 / 2.0)
						and _near(event.actual, event.calculated)
					)
		_check(correct and successes > 0 and failures > 0,
				"A000 rank %d success and failure, source multiplier, typed armor and actual HP" % rank)

	config.target.hp = 3
	var capped := _simulate(config, 300)
	var hits: Array = _events(capped.rows, "damage")
	var deaths: Array = _events(capped.rows, "death")
	_check(hits.size() == 1 and hits[0].actual == 3 and hits[0].calculated > 3
			and deaths.size() == 1 and deaths[0].parent_id == hits[0].event_id
			and capped.summary.target.hp == 0 and capped.summary.tick == 300,
			"overkill reports actual loss, death fires once and duration is preserved")


func _test_creep() -> void:
	var config := _fixture("creep")
	config.a000_rank = 0
	var result := _simulate(config, 300)
	var stats: Dictionary = result.summary.target.stats
	_check(stats.max_hp == 2025 and stats.armor == 2 and stats.hp_regen == 4
			and stats.attack_base == 25 and stats.dice == 1 and stats.sides == 4
			and stats.attack_interval == 1.35, "ngnb v16988 base HP, regeneration, armor and weapon")
	var hits: Array = _events(result.rows, "damage")
	_check(hits.size() == 4 and hits[0].source_id == 1 and hits[0].armor_type == "Large"
			and hits[1].source_id == 2 and hits[1].attack_type == "Normal" and hits[1].armor_type == "Hero",
			"simultaneous ready attacks use stable source order, both actors take typed damage")
	var incoming := 0.0
	for attack: Dictionary in _events(result.rows, "attack"):
		if attack.source_id == 2:
			incoming = attack.amount
	_check(incoming >= 26 and incoming <= 29 and _near(hits[1].calculated, incoming / 1.148),
			"ngnb weapon uses original dice and shared hero armor")
	_check(_events(result.rows, "regeneration").size() > 0
			and result.summary.hero.hp == result.summary.hero.stats.max_hp
			and result.summary.target.hp == 0, "night regeneration and creep death update state")


func _test_resume() -> void:
	var config := _fixture("dummy")
	var full := _simulate(config, 840)
	var repeat := _simulate(config, 840)
	_check(full.rows == repeat.rows and full.summary == repeat.summary,
			"same input and seed reproduce every event and final state")
	config.seed += 1
	var different := _simulate(config, 840)
	_check(full.rows != different.rows and full.summary.target.hp != different.summary.target.hp,
			"different seeds change rolled combat outcomes")
	config.seed -= 1
	for split in [0, 137, 177, 840]:
		var prefix := _simulate(config, split)
		var resumed := Sim.new()
		var restored: String = resumed.restore(bytes_to_var(var_to_bytes(prefix.sim.snapshot())))
		var tail := _capture(resumed)
		resumed.advance(840 - split)
		_check(restored.is_empty() and prefix.rows + tail == full.rows
				and resumed.summary() == full.summary and resumed.snapshot() == full.sim.snapshot(),
				"binary save/resume at tick %d matches full events, hash and state" % split)
	var pause: Array = _events(full.rows, "command")
	_check(pause.size() == 2 and pause[0].tick == 134 and not pause[0].auto_attack
			and pause[1].tick == 177 and pause[1].auto_attack,
			"tick commands are logged and resumed without replay")
	var attack_during_pause := false
	for attack: Dictionary in _events(full.rows, "attack"):
		attack_during_pause = attack_during_pause or (attack.tick >= 134 and attack.tick < 177)
	_check(not attack_during_pause, "paused hero stops attacking until the enable command")
	config.commands = [{"tick": 0, "auto_attack": false}, {"tick": 0, "auto_attack": true}]
	var same_tick := _simulate(config, 1)
	_check(_events(same_tick.rows, "command").map(func(row: Dictionary) -> bool: return row.auto_attack)
			== [false, true] and _events(same_tick.rows, "attack").size() == 1,
			"same tick commands preserve input order and precede attacks")
	var creep := _fixture("creep")
	var duel := _simulate(creep, 121)
	var prefix := _simulate(creep, 3)
	var resumed := Sim.new()
	var restored: String = resumed.restore(bytes_to_var(var_to_bytes(prefix.sim.snapshot())))
	var tail := _capture(resumed)
	resumed.advance(118)
	_check(restored.is_empty() and prefix.rows + tail == duel.rows and resumed.summary() == duel.summary,
			"two-sided resume preserves fractional HP, cooldown and core sequence")


func _test_rejections() -> void:
	var sim := Sim.new()
	var config := _fixture("dummy")
	config.scope = "full_map"
	_check("scope" in sim.configure(config), "simulation requires explicit isolated scope")
	config.scope = "isolated_basic"
	config.form = "Nman"
	_check("form" in sim.configure(config), "unverified form is rejected")
	config.form = "Nbrn"
	config.level = 90
	_check("level" in sim.configure(config), "source A000 level restriction enforced")
	config.level = 91
	config.items = ["I000"]
	_check("unsupported original item" in sim.configure(config), "unverified mana shield item rejected")
	config.items = ["I03D", "ram2"]
	_check("AItl" in sim.configure(config), "unverified repeated ability stacking rejected")
	config.items = [null, null, null, null, null, null, null]
	_check("six slots" in sim.configure(config), "inventory capacity enforced")
	config.items = []
	config.target = {"type": "creep", "id": "ngnb", "armor": 0}
	_check("creep override" in sim.configure(config), "creep override is rejected")
	config.target = {"type": "dummy", "armor_type": "unknown"}
	_check("armor type" in sim.configure(config), "invalid damage matrix input is rejected")
	config.target = {"type": "dummy"}
	config.commands = [{"tick": 2, "auto_attack": true}, {"tick": 1, "auto_attack": false}]
	_check("ordered tick" in sim.configure(config), "out-of-order commands rejected")
	config.commands = []
	_check(sim.configure(config).is_empty(), "valid config accepted after invalid cases")
	var saved := sim.snapshot()
	var legacy := saved.duplicate(true)
	legacy.erase("effects_hash")
	_check(sim.restore(legacy).is_empty(), "pre-runner checkpoints still restore")
	var changed := saved.duplicate(true)
	changed.effects_hash = "obsolete"
	_check("effect definition" in sim.restore(changed), "changed effect fixture rejected")
	saved.version += 1
	_check("save version" in sim.restore(saved), "incompatible checkpoint rejected")


func _fixture(name: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(FIXTURES + name + ".json"))


func _simulate(config: Dictionary, ticks: int) -> Dictionary:
	var sim := Sim.new()
	var error: String = sim.configure(config)
	if not error.is_empty():
		push_error(error)
		assert(false, error)
	var rows := _capture(sim)
	sim.advance(ticks)
	return {"sim": sim, "rows": rows, "summary": sim.summary()}


func _capture(sim: Sim) -> Array:
	var rows: Array = []
	sim.event_logged.connect(func(row: Dictionary) -> void: rows.append(row))
	return rows


func _events(rows: Array, kind: String) -> Array:
	return rows.filter(func(row: Dictionary) -> bool: return row.kind == kind)


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)


func _near(a: float, b: float) -> bool:
	return absf(a - b) < 0.000001

extends SceneTree

const Waves := preload("res://waves.gd")
const Map := preload("res://field_map.gd")

class Encounters extends RefCounted:
	var named_down := false
	var raids := 0
	var commanders: Array[int] = []

	func raid_active(_number: int) -> bool:
		return false

	func trigger_lair_raid(_game) -> void:
		raids += 1

	func spawn_raid_commander(_game, number: int, _hp: float) -> void:
		commanders.append(number)

class Spawns extends RefCounted:
	var gates: Array[int] = []
	var elites: Array[String] = []
	var strengths: Array[int] = []
	var defending := false

	func raid_active(_game, _number: int) -> bool:
		return defending

	func _pick(weights: Dictionary, _rng) -> String:
		return weights.keys()[0]

	func spawn_timed_wave_foe(_game, _kind: String, gate: int) -> void:
		gates.append(gate)

	func spawn_wave_elites(_game, _gate: int, count: int, kind: String) -> void:
		for _i in count:
			elites.append(kind)

	func apply_reinforcement(_game, tier: int) -> void:
		strengths.append(tier)

class Expedition extends RefCounted:
	signal combat_cue(cue: String)
	var rng := RandomNumberGenerator.new()
	var enemies := Spawns.new()
	var bosses := Encounters.new()
	var elapsed := 0.0
	var clock := 0.0
	var run_gold := 0
	var xp_awards := 0

	func can_accept_raid() -> bool:
		return true

	func earn_gold(amount: float) -> void:
		run_gold += roundi(amount)

	func award_raid_victory_xp() -> void:
		xp_awards += 1

	func toast(_key: String, _sec: float, _bindings: Dictionary = {}) -> void:
		pass

var failures := 0
var checks := 0
var warnings := 0

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		push_error(label)
		failures += 1

func _initialize() -> void:
	var game := Expedition.new()
	game.rng.seed = 1911
	game.combat_cue.connect(func(cue): warnings += int(cue == "raid_warning"))
	var waves := Waves.new(game)
	var table: Array = Waves.rules.waves
	var authored := 0
	for n in range(1, 25):
		var night := Waves.DayClock.raid_slot(n) == Waves.DayClock.daylight_slots()
		if not night:
			authored += 1
		var index := authored - 1 if authored <= 17 else 13 + posmod(authored - 18, 4)
		var row: Dictionary = table[16 if night else index]
		var big: bool = night or row.kind == "big"
		waves.step(90.0)
		check(waves.wave == n - 1 and not waves.preview_active(), "waiting cannot call raid %d" % n)
		var gate: int = waves.next_plan().gate
		check(gate == Map.RAID_GATE_ID and waves.can_call_next(), "raid %d is offered at the northeast gate" % n)
		var before := game.run_gold
		var before_warnings := warnings
		game.enemies.gates.clear()
		game.enemies.elites.clear()
		game.enemies.defending = true
		check(waves.call_next() and not waves.call_next(), "one input opens only raid %d" % n)
		check(game.run_gold == before and game.xp_awards == n - 1 and warnings == before_warnings + int(big), "raid %d warns once and pays on clear" % n)
		waves.step(0.0)
		check(waves.wave == n and waves.current_plan().wave == row.wave, "raid %d uses table row %d" % [n, row.wave])
		var base := float(Waves.rules.day_clock.night_base_count if night else row.base_count)
		var share := 1.0 if night else 0.5
		var boost := lerpf(1.0, pow(1.3, Waves.DayClock.raid_day(n) - 1), share)
		var expected := roundi(base * (1.3 if big else 1.0) * boost)
		var duration := 10.0 if big else 6.0
		check(game.enemies.gates.size() == 2 and waves.burst_left == expected - 2, "raid %d opens one burst" % n)
		check(is_equal_approx(waves.burst_interval, duration / ceilf(expected / 2.0)), "raid %d burst duration" % n)
		waves.step(duration)
		waves.settle_clears()
		check(waves.pending_raids.has(n) and not waves.can_call_next(), "living raiders keep raid %d open" % n)
		game.enemies.defending = false
		waves.settle_clears()
		waves.settle_clears()
		check(waves.wins == n and game.run_gold == before + waves.salary_for(n) and game.xp_awards == n, "raid %d grants one victory and one payout" % n)
		check(game.enemies.gates.size() == expected and game.enemies.gates.all(func(g): return g == gate), "raid %d count and gate" % n)
		var packs := 3 if night else (0 if not big or row.wave == 5 else 1 if row.wave == 9 else 2 if row.wave == 13 else 3)
		var additional := floori((Waves.DayClock.raid_day(n) - 1) * share) if packs > 0 else 0
		check(game.enemies.elites.count("horn_boar") == packs and game.enemies.elites.count("briar_wolf") == packs * 2 + additional,
			"raid %d wave boss composition" % n)
	check(game.bosses.raids == 1, "the living lair boss leads only the first major raid")
	check(game.enemies.strengths == [1, 2, 3, 4, 5], "reinforcement continues past the authored table")
	check(game.bosses.commanders == [11, 22], "One commander arrives per night")
	check(waves.salaries_paid == 24 and waves.next_wave_num() == 25, "one salary per raid and expedition continues")
	print("m1_raid_timeline checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))

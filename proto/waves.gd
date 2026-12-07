extends RefCounted

# The authored daylight raid table repeats its last cycle throughout the run.
static var rules: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/run_rules.json"))
const BANNER_SEC := 2.0
const FieldMap := preload("res://field_map.gd")
const DayClock := preload("res://day_clock.gd")
const EnemyRoster := preload("res://mb/enemy_roster.gd")

const WEIGHTS := [
	{"charging_stag": 1.0},
	{"charging_stag": 0.72, "horn_boar": 0.28},
	{"charging_stag": 0.50, "horn_boar": 0.25, "briar_wolf": 0.25},
	{"horn_boar": 0.50, "briar_wolf": 0.50},
	{"horn_boar": 0.45, "briar_wolf": 0.55},
	{"charging_stag": 0.30, "horn_boar": 0.35, "briar_wolf": 0.35},
	{"horn_boar": 0.40, "briar_wolf": 0.60},
	{"charging_stag": 0.20, "horn_boar": 0.45, "briar_wolf": 0.35},
	{"charging_stag": 0.20, "horn_boar": 0.35, "briar_wolf": 0.45},
]

var game
var wave := 0	# Zero during preparation; increases through repeat cycles.
var real_time := 0.0
var plan: Array = []
var burst_left := 0
var burst_gate := 0
var burst_interval := 0.4
var burst_timer := 0.0
var burst_weights: Dictionary = {}
var reinforce_tier := 0
var wave5_elites := false
var pending_raids: Array = []
# A failed checkpoint write is retried without awarding the crystals a second time.
var checkpoint_raid := 0
var checkpoint_due := false
var salaries_paid := 0
var last_salary := 0
var wins := 0
var forage_kills := 0
var prepaid_through := 0
var banner := &"prep"	# &"prep" | &"wave"
var banner_at := 0.0
var banner_deferred := false
var _warning_deferred := false


static func wave_hp_scale(number: int, elite := false) -> float:
	var growth := float(rules.big_raid.elite_hp_per_wave if elite else rules.difficulty.time_scaling.hp_mult_per_wave)
	return 1.0 + growth * maxi(0, number - 1)


static func difficulty_hp_scale(number: int, growth: float) -> float:
	# The original difficulty curve has three stages; wave HP above continues each raid.
	return growth * (1.0 + 0.12 * clampi(number - 1, 0, 2) * maxf(0.0, growth - 1.0))


func _init(owner) -> void:
	game = owner
	wave = 0
	_build_plan()


func _build_plan() -> void:
	plan.clear()
	for spec: Dictionary in rules.waves:
		var row := spec.duplicate()
		row.gate = FieldMap.RAID_GATE_ID
		row.weights = WEIGHTS[int(row.legacy_spec_index)]
		plan.append(row)


func next_wave_num() -> int:
	return wave + 1


func _plan_for(n: int) -> Dictionary:
	if n <= 0:
		return {}
	var slot := DayClock.raid_slot(n)
	var day := DayClock.raid_day(n)
	var nighttime := slot == DayClock.daylight_slots()
	var index := (day - 1) * DayClock.daylight_slots() + slot
	if index >= plan.size():
		var cycle := int(rules.timeline.big_raid_every_n_waves)
		index = plan.size() - cycle + posmod(index - plan.size(), cycle)
	var row: Dictionary = plan[index].duplicate() if not nighttime else plan.back().duplicate()
	row.day = day
	row.night = nighttime
	if nighttime:
		row.base_count = rules.day_clock.night_base_count
		row.wave_boss = "night_commander"
	if EnemyRoster.enabled(game):
		row.native_raider = EnemyRoster.raid_reference(day, slot)
	return row


# A raider keeps its siege strength when it survives into the next wave.
func hearth_strike_mult(source_wave: int) -> float:
	if _plan_for(source_wave).get("kind", "normal") == "normal":
		return float(rules.hearth.normal_raid_strike_mult)
	return float(rules.hearth.big_raid_strike_mult)


func next_plan() -> Dictionary:
	return _plan_for(wave + 1)


func current_plan() -> Dictionary:
	return _plan_for(wave)


func scaled_count(row: Dictionary) -> int:
	var base: float = float(row.get("base_count", 12))
	var mult: float = float(game.enemy_growth_mult()) if (game != null and game.has_method("enemy_growth_mult")) else 1.0
	if row.kind == "big":
		base *= float(rules.big_raid.count_mult)
	var growth := pow(float(rules.day_clock.night_count_mult_per_day), int(row.day) - 1)
	return maxi(6, roundi(base * mult * lerpf(1.0, growth, _growth_share(row))))


func raid_hp_scale(number: int, elite: bool) -> float:
	var row := _plan_for(number)
	if row.is_empty():
		return 1.0
	if elite:
		return wave_hp_scale(int(row.wave), true) * boss_hp_scale(row)
	var scale := wave_hp_scale(mini(DayClock.raid_slot(number) + 1, DayClock.daylight_slots()))
	var boost := minf(float(rules.day_clock.ordinary_total_daily_hp_cap),
		pow(float(rules.day_clock.ordinary_hp_mult_per_day), int(row.day) - 1))
	return scale * lerpf(1.0, boost, _growth_share(row))


func _growth_share(row: Dictionary) -> float:
	return 1.0 if row.night else float(rules.day_clock.daylight_growth_share)


func extra_elites(row: Dictionary) -> int:
	return floori((int(row.day) - 1) * float(rules.day_clock.night_elites_per_day) * _growth_share(row))


func boss_hp_scale(row: Dictionary) -> float:
	var growth := pow(float(rules.day_clock.night_boss_hp_mult_per_day), int(row.day) - 1)
	return lerpf(1.0, growth, _growth_share(row))


func preview_active() -> bool:
	return not _borg_notices_held() and burst_left > 0 and current_plan().get("kind") == "big"


func recall_window_active() -> bool:
	if can_call_next() and next_plan().get("kind") == "big":
		return true
	for number: int in pending_raids:
		if _plan_for(number).get("kind") == "big":
			return true
	return false


func can_call_next() -> bool:
	return game != null and game.can_accept_raid() \
		and not _borg_notices_held() and pending_raids.is_empty() and burst_left == 0


func forage_share() -> float:
	var shares: Array = rules.hunt_rewards.forage_shares
	var kills_per_step := maxi(1, int(rules.hunt_rewards.forage_kills_per_step))
	var index := mini(forage_kills / kills_per_step, shares.size() - 1)
	return float(shares[index])


func salary_for(n: int) -> int:
	var base := 40 + 10 * n
	var mult: float = float(game.gold_mult()) if (game != null and game.has_method("gold_mult")) else 1.0
	return roundi(float(base) * mult)


func wave_alive() -> int:
	var en = game.get("enemies") if game != null else null
	return int(en.wave_alive_count(game)) if (en != null and en.has_method("wave_alive_count")) else 0


func raid_cleared(raid: int) -> bool:
	if wave == raid and burst_left > 0:
		return false
	return not game.enemies.raid_active(game, raid) and (
		not game.bosses.raid_active(raid))


func step(delta: float) -> void:
	real_time += delta
	game.elapsed += delta
	_step_burst(delta)


func settle_clears() -> void:
	for number: int in pending_raids.duplicate():
		if not raid_cleared(number):
			continue
		pending_raids.erase(number)
		wins += 1
		forage_kills = 0
		if number > prepaid_through:
			var pay := salary_for(number)
			last_salary = pay
			salaries_paid += 1
			game.earn_gold(pay)
			game.award_raid_victory_xp()
			game.toast("ui.wave.salary", 2.4, {"gold": pay})
		if _plan_for(number).kind == "big":
			checkpoint_raid = number
			checkpoint_due = true


func _start_next_wave() -> void:
	wave += 1
	var row := current_plan()
	burst_gate = FieldMap.RAID_GATE_ID
	burst_left = scaled_count(row)
	burst_weights = row.weights
	var batches := maxf(1.0, ceilf(float(burst_left) / 2.0))
	var duration := float(rules.timeline.burst_sec_big if row.kind == "big" else rules.timeline.burst_sec_normal)
	burst_interval = duration / batches
	burst_timer = 0.0

	pending_raids.append(wave)

	# Wave-triggered hunting ground openings (Wave 2 & Wave 4)
	var en = game.get("enemies")
	if en != null and en.has_method("on_wave_started"):
		en.on_wave_started(game, wave)

	# The final cycle reuses the authored reinforcement slots at ever higher tiers.
	if not row.night and row.wave in rules.difficulty.time_scaling.reinforce_wave_list:
		reinforce_tier += 1
		if en != null and en.has_method("apply_reinforcement"):
			en.apply_reinforcement(game, reinforce_tier)
		if game.has_method("toast"):
			game.toast("ui.wave.enemies_stronger", 2.8)

	if row.kind == "big":
		_start_wave_boss(row)
		_warning_deferred = _borg_notices_held()
		if not _warning_deferred and game.has_signal("combat_cue"):
			game.combat_cue.emit("raid_warning")
	_banner(&"wave")


func _start_wave_boss(row: Dictionary) -> void:
	var packs := 1
	var encounter: String = row.wave_boss
	match encounter:
		"night_commander":
			packs = int(rules.day_clock.night_elite_packs)
			if game.get("bosses") != null and game.bosses.has_method("spawn_raid_commander"):
				game.bosses.spawn_raid_commander(game, wave, boss_hp_scale(row))
		"lair_miniboss_or_elite_pack":
			var bosses = game.get("bosses")
			if bosses != null and not bosses.named_down:
				bosses.trigger_lair_raid(game)
				return
			wave5_elites = true
		"elite_horn_boar_x1_plus_elite_briar_wolf_x2":
			pass
		"elite_pack_x2":
			packs = 2
		"final_elite_pack_x3":
			packs = 3
		_:
			push_error("Unknown raid encounter: " + encounter)
			return
	var en = game.get("enemies")
	if en != null:
		en.spawn_wave_elites(game, burst_gate, packs, "horn_boar")
		en.spawn_wave_elites(game, burst_gate, packs * 2 + extra_elites(row), "briar_wolf")


func _step_burst(delta: float) -> void:
	if burst_left <= 0 or game == null:
		return
	var en = game.get("enemies")
	if en == null:
		return
	burst_timer -= delta
	while burst_timer <= 0.000001 and burst_left > 0:
		var batch := mini(2, burst_left)
		for _i in batch:
			var kind: String = en._pick(burst_weights, game.rng)
			en.spawn_timed_wave_foe(game, kind, FieldMap.RAID_GATE_ID)
			burst_left -= 1
		burst_timer += burst_interval


func call_next() -> bool:
	if not can_call_next():
		return false
	_start_next_wave()
	return true


func _banner(kind: StringName) -> void:
	banner = kind
	banner_deferred = _borg_notices_held()
	banner_at = float(game.clock) if game != null and game.get("clock") != null else real_time


func _borg_notices_held() -> bool:
	var bosses = game.get("bosses") if game != null else null
	return bosses != null and bosses.get("borg_fall") != null


func resume_borg_notices() -> void:
	if banner_deferred:
		_banner(banner)
	if _warning_deferred:
		_warning_deferred = false
		if pending_raids.has(wave) and game.has_signal("combat_cue"):
			game.combat_cue.emit("raid_warning")


func banner_alpha() -> float:
	if wave == 0 or banner_deferred or _borg_notices_held():
		return 0.0
	var now: float = float(game.clock) if game != null and game.get("clock") != null else real_time
	var age: float = now - banner_at
	if age < 0.0 or age >= BANNER_SEC:
		return 0.0
	return minf(1.0, minf(age / 0.18, (BANNER_SEC - age) / 0.45))


static func _fmt(seconds_f: float) -> String:
	var s := ceili(maxf(0.0, seconds_f))
	return "%d:%02d" % [floori(s / 60.0), s % 60]


func clock_text(words) -> String:
	return words.get_text("ui.day_clock.clock", {
		"day": DayClock.day(game.elapsed),
		"phase": words.get_text("ui.day_clock." + DayClock.phase(game.elapsed)),
		"time": _fmt(floorf(DayClock.local_time(game.elapsed) + 0.000001))
	})


func preview_text(words) -> String:
	if not preview_active():
		return ""
	return words.get_text(FieldMap.RAID_GATE_KEY)


static func common_damage_scale(level: int, manual: bool) -> float:
	var curve: Dictionary = rules.common_combat
	var build := clampf(inverse_lerp(float(curve.growth_start_level), float(curve.full_build_level), level), 0.0, 1.0)
	var start_mult := float(curve.blade_start_mult) if manual else 1.0
	var end_mult := float(curve.blade_mult_at_full_build if manual else curve.skill_mult_at_full_build)
	return lerpf(start_mult, end_mult, build)

extends RefCounted
## Bridges a sandbox loadout and encounter to the existing fixed-tick effects.

signal recorded(event: Dictionary)
signal attack_started(action: String)
signal basic_contact(row: Dictionary)
signal compiled_started(spec: Dictionary, aim: Dictionary, windup: int, recovery: int)

const Fixture := preload("res://mb/test_arena_fixture.gd")
const Runner := preload("res://mb/effect_runner.gd")
const HERO := 1
const HZ := Runner.HZ
const Timing := preload("res://mb/action_timing.gd")
const ActionSpec := preload("res://mb/action_spec.gd")
const LoadoutDraft := preload("res://mb/loadout_draft.gd")
const Slice := preload("res://mb/mb_c17_loadout.gd")
const DEFAULTS := preload("res://data/run.json").data.player_defaults
const Waves := preload("res://waves.gd")
const DT := 1.0 / HZ

var battle: Runner
var target_id := 0
var enemies: Array[int] = []
var history: Array[Dictionary] = []
var total_damage := 0.0
var hit_count := 0
var proc_count := 0
var first_tick := -1
var end_tick := -1
var chain := 0
var action_row := {}
var weapon: Dictionary
var weapon_id: String
var scenario: String
var _build := Slice.starter(HERO)
var compiled_visuals := {}
var action_catalog: Dictionary
var action_compiler: ActionSpec
var action_rejection := ""
var slice_inventory: Array = []
var slice_ranks := {}
var runner: Runner:
	get: return battle

var _enemy_ready := {}
var _basic := {}
var _ready_at := 0.0
var _chain_until := 0.0
var _basic_stats := {}
var _crit_pct := 0.0
var _speed_add := 0.0
var _max_hp_base := 0.0
var _hp_regen := 0.0
var _artifact_grants := {}
var _artifact_effects := {}


func _init() -> void:
	action_catalog = Slice.catalog(ActionSpec.trial_profile().trial_catalog)
	action_compiler = ActionSpec.new(action_catalog)
	for kind: String in Slice.SECTION:
		slice_inventory.append_array(Slice.supply(kind))


func loadout_candidate(group: String, index: int, id: String) -> Dictionary:
	return LoadoutDraft.edit(self, group, index, id)


func preview_loadout(build: Dictionary) -> Dictionary:
	return LoadoutDraft.prepare(build, action_compiler, HERO, slice_ranks)


func equip_actions(build: Dictionary) -> bool:
	var result := preview_loadout(build)
	action_rejection = str(result.get("message", result.get("data_error", "")))
	if not result.has("specs"):
		return false
	var family := Slice.family(build.weapon)
	if family != weapon_id:
		weapon_id = family
		weapon = Slice.DATA.data.staff_basic if family == "staff" else Fixture.BLADE.data.basic_weapons[family]
		var stats: Dictionary = battle.actors[HERO].stats
		_basic_stats = Timing.basic_stats(battle.core, weapon, battle.actors[HERO].level, _speed_add)
		for key: String in ["attack_base", "attack_interval", "dice", "sides"]:
			stats[key] = _basic_stats[key]
	var wanted := {}
	_artifact_effects.clear()
	var max_hp := _max_hp_base
	_hp_regen = 0.0
	for row: Variant in result.build.artifacts:
		if row == null:
			continue
		max_hp += float(row.get("stats", {}).get("max_hp_flat", 0.0))
		_hp_regen += float(row.get("stats", {}).get("hp_regen_per_sec", 0.0))
		var effects: Array = row.get("passives", [])
		if not effects.is_empty():
			for effect: Dictionary in effects:
				_artifact_effects[effect.id] = row.instance
			var definition := {"version": 1, "ability": row.instance, "levels": {"1": {}}, "effects": effects}
			if effects[0].has("period"):
				definition.period = effects[0].period
			wanted[row.instance] = definition
	for id: String in _artifact_grants.keys():
		if not wanted.has(id):
			battle.revoke(_artifact_grants[id])
			_artifact_grants.erase(id)
	for id: String in wanted:
		if not _artifact_grants.has(id):
			_artifact_grants[id] = battle.grant(HERO, wanted[id])
	var actor: Dictionary = battle.actors[HERO]
	actor.hp = clampf(actor.hp + max_hp - float(actor.stats.max_hp), 0.0, max_hp)
	actor.stats.max_hp = max_hp
	_build = result.build
	battle.actions.interrupt(HERO)
	_basic.clear()
	battle.actions.install(HERO, _build, result.specs)
	return true


func reset(level: int, encounter: String, speed_add := 0.0, allow_critical := true) -> void:
	# Keep listeners on this adapter, release callbacks on the finished runner.
	if battle != null:
		battle.core.before_hit.disconnect(_prepare_basic_hit)
		battle.core.after_damage.disconnect(_damage)
		battle.executed.disconnect(_effect)
	battle = Runner.new()
	battle.core.seed_value = Fixture.SEED
	battle.core.before_hit.connect(_prepare_basic_hit)
	battle.core.after_damage.connect(_damage)
	battle.executed.connect(_effect)
	_artifact_grants.clear()
	compiled_visuals.clear()
	weapon_id = Slice.family(_build.weapon)
	weapon = Slice.DATA.data.staff_basic if weapon_id == "staff" else Fixture.BLADE.data.basic_weapons[weapon_id]
	scenario = encounter
	enemies.clear()
	history.clear()
	_enemy_ready.clear()
	_basic.clear()
	_ready_at = 0.0
	_chain_until = 0.0
	chain = 0
	action_row = {}
	total_damage = 0.0
	hit_count = 0
	proc_count = 0
	first_tick = -1
	end_tick = -1

	var stats := Fixture.player_stats(level)
	_max_hp_base = stats.max_hp
	_speed_add = speed_add
	_crit_pct = float(DEFAULTS.crit_chance) * 100.0 if allow_critical else 0.0
	_basic_stats = Timing.basic_stats(battle.core, weapon, level, _speed_add)
	stats.merge(_basic_stats, false)
	battle.add_actor(HERO, {"team": 1, "position": Fixture.START, "hero": true, "level": level,
		"stats": stats, "hp": stats.max_hp, "mana": stats.max_mana, "armor_type": "Hero"})
	for pos: Vector2 in Fixture.SCENARIOS[scenario]:
		var id := HERO + 1 + enemies.size()
		var actor := Fixture.target(scenario)
		actor.merge({"team": 2, "position": pos, "hp": actor.stats.max_hp, "mana": 0.0,
			"hit_radius": Fixture.TARGET_RADIUS})
		battle.add_actor(id, actor)
		enemies.append(id)
		_enemy_ready[id] = 0
	target_id = enemies[0]
	battle.actions.started.connect(_compiled_animation)
	battle.spatial.action_delivery_moved.connect(_compiled_delivery)
	battle.spatial.action_delivery_ended.connect(_end_compiled_delivery)
	var equipped := equip_actions(_build)
	assert(equipped, action_rejection)


func select(id: int) -> void:
	if id in enemies and battle.actors[id].hp > 0.0:
		target_id = id


func attack(action: String, held := false) -> bool:
	if end_tick >= 0 or target_id == 0 or battle.actors[HERO].hp <= 0.0:
		return false
	var point: Vector2 = battle.actors[target_id].position
	var origin: Vector2 = battle.actors[HERO].position
	var aim := {"point": point, "target": target_id, "direction": origin.direction_to(point)}
	if action != "basic":
		var root := battle.actions.begin(HERO, action, aim)
		if root > 0 and first_tick < 0:
			first_tick = battle.core.tick
		return root > 0
	var now := battle.core.tick * DT
	if now < _ready_at - Timing.EPSILON or not _basic.is_empty():
		return false
	var next: int = chain % weapon.actions.size() if now < _chain_until else 0
	var row := Timing.basic_action(Fixture.BLADE.data, weapon, next)
	if origin.distance_to(point) > float(row.radius) + Fixture.TARGET_RADIUS:
		return false
	aim.blade_stage = next + 1
	var root := battle.actions.begin(HERO, "basic", aim, true,
		{"radius": row.radius, "angle": row.arc_deg, "knockback": row.get("knockback", 0)})
	if root == 0:
		return false
	chain = next + 1
	action_row = Timing.timed_basic(row, weapon, _basic_stats)
	_basic = {"release": now + float(action_row.windup), "root": root}
	# Continuous input carries the fractional tick into the next action.
	var start := _ready_at if held else now
	_ready_at = start + float(action_row.period_sec)
	_chain_until = now + maxf(float(Fixture.BLADE.data.combo_window_sec), float(action_row.period_sec) + 0.1)
	if first_tick < 0:
		first_tick = battle.core.tick
	attack_started.emit(action)
	return true


func advance(move := Vector2.ZERO, held := false) -> void:
	if battle.core.tick * DT >= _chain_until:
		chain = 0
	if _basic.is_empty() and ready_in("basic") == 0.0:
		if not held or not attack("basic", true):
			_ready_at = battle.core.tick * DT
	battle.core.tick += 1
	if end_tick >= 0:
		return

	if _basic.is_empty() and not battle.actions.body_busy(HERO) \
			and (not held or ready_in("basic") == 0.0) and not move.is_zero_approx():
		var here: Vector2 = battle.actors[HERO].position
		var next := (here + move.limit_length() * Fixture.WALK_SPEED * DT).clamp(-Fixture.BOUNDS, Fixture.BOUNDS)
		battle.walk_actor(HERO, next - here)
	_release_basic()
	battle.update()
	_select_survivor()
	if first_tick >= 0 and target_id != 0 and scenario == "pack":
		_tick_pack()
	var hero: Dictionary = battle.actors[HERO]
	hero.mana = minf(hero.stats.max_mana, hero.mana + hero.stats.mana_regen / HZ)
	if _hp_regen > 0.0 and hero.hp > 0.0:
		hero.hp = minf(hero.stats.max_hp, hero.hp + _hp_regen / HZ)
	if target_id == 0 or hero.hp <= 0.0:
		end_tick = battle.core.tick


func _release_basic() -> void:
	if _basic.is_empty() or battle.core.tick * DT < float(_basic.release) - Timing.EPSILON:
		return
	var root: int = _basic.root
	_basic.clear()
	battle.actions.release(HERO, root)
	basic_contact.emit(action_row)


func _prepare_basic_hit(hit: Dictionary) -> void:
	if hit.source_id != HERO or not hit.get("motion_contact", false):
		return
	hit.amount *= Waves.common_damage_scale(battle.actors[HERO].level, true)
	hit.get_or_add("crit_pct", _crit_pct)
	hit.get_or_add("crit_multiplier", float(DEFAULTS.crit_damage_multiplier))


func _tick_pack() -> void:
	var here: Vector2 = battle.actors[HERO].position
	for id: int in enemies:
		var actor: Dictionary = battle.actors[id]
		if actor.hp <= 0.0:
			continue
		actor.hp = minf(actor.stats.max_hp, actor.hp + float(actor.stats.hp_regen) / HZ)
		var offset := here - Vector2(actor.position)
		if offset.length() > Fixture.CREEP_REACH:
			battle.walk_actor(id, offset.limit_length(Fixture.CREEP_SPEED / HZ))
		elif battle.core.tick >= _enemy_ready[id]:
			_enemy_ready[id] = battle.core.tick + roundi(float(actor.stats.attack_interval) * HZ)
			battle.basic_attack(id, HERO, "creep")


func _select_survivor() -> void:
	if target_id != 0 and battle.actors[target_id].hp > 0.0:
		return
	target_id = 0
	for id: int in enemies:
		if battle.actors[id].hp > 0.0:
			target_id = id
			return


func _damage(hit: Dictionary) -> void:
	if hit.source_id == HERO:
		total_damage += hit.actual
		hit_count += 1
	_record({"kind": "damage", "id": hit.effect_id, "source": hit.source_id,
		"target": hit.target_id, "amount": hit.actual})


func _effect(kind: String, owner: int, target: int, id: String) -> void:
	if owner != HERO:
		return
	if _artifact_effects.has(id):
		proc_count += 1
		id = _artifact_effects[id]
	_record({"kind": kind, "id": id, "source": owner, "target": target})


func _record(event: Dictionary) -> void:
	event.tick = battle.core.tick
	history.push_front(event)
	if history.size() > Fixture.LOG_LIMIT:
		history.pop_back()
	recorded.emit(event)


func elapsed() -> float:
	if first_tick < 0:
		return 0.0
	return float((end_tick if end_tick >= 0 else battle.core.tick) - first_tick) / HZ


func dps() -> float:
	return total_damage / elapsed() if elapsed() > 0.0 else 0.0


func ready_in(action: String) -> float:
	if action == "basic":
		return maxf(0.0, _ready_at - battle.core.tick * DT - Timing.EPSILON)
	return float(battle.actions.cooldown_ticks(HERO, action)) / HZ


func _compiled_animation(_owner: int, spec: Dictionary, aim: Dictionary, windup: int, recovery: int) -> void:
	compiled_started.emit(spec, aim, windup, recovery)


func _compiled_delivery(id: int, kind: String, position: Vector2, radius: float) -> void:
	compiled_visuals[id] = {"kind": kind, "position": position, "radius": radius}


func _end_compiled_delivery(id: int) -> void:
	compiled_visuals.erase(id)

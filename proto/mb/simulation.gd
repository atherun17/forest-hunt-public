extends RefCounted
## Deterministic, fixed-tick basic combat for the v16988 headless subset.

signal event_logged(event: Dictionary)

const CombatCore := preload("res://mb/combat_core.gd")
const Effects := preload("res://mb/effect_runner.gd")
const CATALOG_PATH := "res://mb/simulation_fixtures/catalog.json"
const TICK_RATE := 60
const SAVE_VERSION := 1
const MAX_TICKS := 2147483647
const MAX_JSON_INT := 9007199254740991
const SCOPE := "isolated_basic"
const ARMOR_TYPES := ["Small", "Medium", "Large", "Fort", "Normal", "Hero", "Divine", "Unarmored"]

var _core := CombatCore.new()
var _catalog_text := FileAccess.get_file_as_string(CATALOG_PATH)
var _effects_hash := FileAccess.get_file_as_string(Effects.CATALOG).sha256_text()
var _catalog: Dictionary = JSON.parse_string(_catalog_text)
var _config: Dictionary
var _actors: Dictionary
var _effects: Effects
var _has_crit := false
var _command_index: int
var _hero_auto: bool
var _event_id: int
var _event_hash: String


func configure(config: Dictionary) -> String:
	var error := _validate_config(config)
	if not error.is_empty():
		return error
	_config = config.duplicate(true)
	_core.seed_value = int(config.get("seed", 0))
	_core.tick = 0
	_core.sequence = 0
	_command_index = 0
	_hero_auto = true
	_event_id = 0
	_event_hash = "".sha256_text()

	var hero: Dictionary = _catalog.forms[config.form]
	var form: Dictionary = hero.form.duplicate()
	if config.time_of_day == "day":
		form.hp_regen = 0.0
	var rank := int(config.get("a000_rank", 0))
	_has_crit = rank > 0
	_effects = Effects.new(_core)
	var bonuses := {}
	for contribution: Dictionary in hero.innate.values():
		_add_bonuses(bonuses, contribution)
	for item: Variant in config.get("items", []):
		if item != null:
			for contribution: Dictionary in _catalog.items[item].values():
				_add_bonuses(bonuses, contribution)
	var stats: Dictionary = _core.stats(form, int(config.get("level", 1)), bonuses)
	_actors = {1: _actor(config.form, hero.attack_type, hero.armor_type, stats)}
	var target: Dictionary = config.target
	if target.type == "creep":
		var creep: Dictionary = _catalog.creeps[target.id]
		_actors[2] = _actor(target.id, creep.attack_type, creep.armor_type, creep.stats)
	else:
		_actors[2] = _actor("dummy", "", target.get("armor_type", "Normal"), {
			"max_hp": float(target.get("hp", 1_000_000_000.0)),
			"max_mana": 0.0, "hp_regen": 0.0, "mana_regen": 0.0,
			"armor": float(target.get("armor", 0.0)), "attack_interval": 0.0,
		})
	_actors[1].hero = true
	_actors[1].level = int(config.get("level", 1))
	for id: int in _actors:
		_effects.add_actor(id, _actors[id])
	if _has_crit and not _effects.grant(1, Effects.catalog()["Nbrn/hero_skill/2/A000"], rank):
		return "invalid A000 effect definition"
	return ""


func advance(ticks: int) -> void:
	for _i in range(ticks):
		if _core.tick == 0:
			_log_start()
		_apply_commands()
		_regenerate(1)
		_regenerate(2)
		if _actors[1].hp > 0.0 and _actors[2].hp > 0.0:
			if _hero_auto:
				_attack_if_ready(1, 2, _has_crit)
			if _actors[2].hp > 0.0 and _actors[2].stats.attack_interval > 0.0:
				_attack_if_ready(2, 1, false)
		step_clock(_effects)


func summary() -> Dictionary:
	return {
		"kind": "summary", "version": SAVE_VERSION, "source_version": _catalog.version,
		"seed": _core.seed_value, "tick_rate": TICK_RATE, "tick": _core.tick,
		"strike_sequence": _core.sequence, "event_count": _event_id, "events_hash": _event_hash,
		"hero": _actors[1].duplicate(true), "target": _actors[2].duplicate(true),
		"hero_auto_attack": _hero_auto, "commands_consumed": _command_index,
	}


func snapshot() -> Dictionary:
	var actor_state := {}
	for id: int in _actors:
		var actor: Dictionary = _actors[id]
		actor_state[id] = {"hp": actor.hp, "mana": actor.mana, "ready_tick": actor.ready_tick}
	return {
		"version": SAVE_VERSION, "catalog_hash": _catalog_text.sha256_text(),
		"effects_hash": _effects_hash,
		"config": _config.duplicate(true), "tick": _core.tick, "strike_sequence": _core.sequence,
		"event_count": _event_id, "events_hash": _event_hash, "actor_state": actor_state,
		"hero_auto_attack": _hero_auto, "commands_consumed": _command_index,
	}


func restore(saved: Dictionary) -> String:
	if saved.get("version") != SAVE_VERSION or saved.get("catalog_hash") != _catalog_text.sha256_text():
		return "unsupported save version or changed source fixture"
	if saved.get("effects_hash", _effects_hash) != _effects_hash:
		return "changed effect definition fixture"
	if not saved.get("config") is Dictionary:
		return "invalid saved config"
	var error := configure(saved.config)
	if not error.is_empty():
		return error
	for key in ["tick", "strike_sequence", "event_count", "commands_consumed"]:
		if not saved.get(key) is int or not _whole(saved[key], 0, MAX_JSON_INT):
			return "invalid saved %s" % key
	if saved.tick > MAX_TICKS or saved.strike_sequence > saved.tick * 2:
		return "invalid saved tick or strike sequence"
	var hash_value: Variant = saved.get("events_hash")
	if not hash_value is String or hash_value.length() != 64 or not hash_value.is_valid_hex_number():
		return "invalid saved event hash"
	var commands: Array = _config.get("commands", [])
	if saved.commands_consumed > commands.size() or not saved.get("hero_auto_attack") is bool:
		return "invalid saved command cursor or auto-attack state"
	var pending: int = saved.commands_consumed
	if (pending > 0 and commands[pending - 1].tick >= saved.tick
			or pending < commands.size() and commands[pending].tick < saved.tick):
		return "saved command cursor disagrees with tick"
	var auto_expected: bool = true if pending == 0 else commands[pending - 1].auto_attack
	if saved.hero_auto_attack != auto_expected:
		return "saved auto-attack state disagrees with commands"
	var actor_state: Variant = saved.get("actor_state")
	if not actor_state is Dictionary or actor_state.size() != _actors.size():
		return "invalid saved actors"
	for id: int in _actors:
		var actor: Dictionary = _actors[id]
		var state: Variant = actor_state.get(id)
		if (not state is Dictionary
				or not _number_in(state.get("hp"), 0.0, actor.stats.max_hp)
				or not _number_in(state.get("mana"), 0.0, actor.stats.max_mana)
				or not _number_in(state.get("ready_tick"), 0.0, MAX_TICKS + TICK_RATE * 10)):
			return "invalid saved resources or cooldown for actor %d" % id
		actor.hp = float(state.hp)
		actor.mana = float(state.mana)
		actor.ready_tick = float(state.ready_tick)
	_core.tick = saved.tick
	_core.sequence = saved.strike_sequence
	_event_id = saved.event_count
	_event_hash = hash_value
	_command_index = pending
	_hero_auto = saved.hero_auto_attack
	return ""


func _validate_config(config: Dictionary) -> String:
	if not _only_keys(config, ["scope", "form", "level", "seed", "a000_rank", "items",
			"time_of_day", "target", "commands"]):
		return "unknown scenario field"
	if config.get("scope") != SCOPE:
		return "scope must be isolated_basic (see docs/combat/HEADLESS.md)"
	if not _catalog.forms.has(config.get("form")):
		return "unsupported hero form"
	if config.get("time_of_day") not in ["day", "night"]:
		return "time_of_day must be day or night"
	var level: Variant = config.get("level", 1)
	if not _whole(level, 1, int(_catalog.max_hero_level)):
		return "unsupported hero level"
	if not _whole(config.get("seed", 0), -MAX_JSON_INT, MAX_JSON_INT):
		return "seed must be an exact JSON integer"
	var skill: Dictionary = _catalog.forms[config.form].A000
	var rank: Variant = config.get("a000_rank", 0)
	if not _whole(rank, 0, skill.ranks.size()):
		return "unsupported A000 rank"
	if rank > 0 and level < skill.required_level + (rank - 1) * skill.level_skip:
		return "hero level is below the A000 rank requirement"
	var items: Variant = config.get("items", [])
	if not items is Array or items.size() > 6:
		return "items must be an array of up to six slots"
	var source_abilities := {}
	for item: Variant in items:
		if item == null:
			continue
		if not _catalog.items.has(item):
			return "unsupported original item: %s" % str(item)
		for ability: String in _catalog.items[item]:
			if source_abilities.has(ability):
				return "shared item ability %s has unverified stacking" % ability
			source_abilities[ability] = true
	var target: Variant = config.get("target")
	if not target is Dictionary:
		return "target must be a dummy or source creep object"
	match target.get("type"):
		"creep":
			if not _only_keys(target, ["type", "id"]) or not _catalog.creeps.has(target.get("id")):
				return "unsupported source creep or creep override"
		"dummy":
			if (not _only_keys(target, ["type", "hp", "armor", "armor_type"])
					or not _number_in(target.get("hp", 1.0), 0.0, INF)
					or target.get("hp", 1.0) <= 0
					or not _number_in(target.get("armor", 0.0), -INF, INF)
					or target.get("armor_type", "Normal") not in ARMOR_TYPES):
				return "invalid dummy HP, armor or armor type"
		_:
			return "target type must be dummy or creep"
	var commands: Variant = config.get("commands", [])
	if not commands is Array:
		return "commands must be an array"
	var previous := -1
	for command: Variant in commands:
		if (not command is Dictionary or not _only_keys(command, ["tick", "auto_attack"])
				or not _whole(command.get("tick"), maxi(0, previous), MAX_TICKS - 1)
				or not command.get("auto_attack") is bool):
			return "commands require an ordered tick and a boolean auto_attack"
		previous = int(command.tick)
	return ""


func _log_start() -> void:
	_emit("scope", {
		"source_version": _catalog.version, "scope": SCOPE, "time_of_day": _config.time_of_day,
		"excluded_hero_abilities": ["A03F"], "seed": _core.seed_value,
	})
	for id: int in _actors:
		_emit("spawn", {"actor_id": id, "actor": _actors[id].duplicate(true)})
	var hero: Dictionary = _catalog.forms[_config.form]
	for ability: String in hero.innate:
		_emit("state_start", {
			"actor_id": 1, "effect_id": ability, "bonuses": hero.innate[ability].duplicate(),
		})
	if _has_crit:
		_emit("state_start", {"actor_id": 1, "effect_id": "A000", "rank": int(_config.a000_rank)})
	var items: Array = _config.get("items", [])
	for slot in items.size():
		if items[slot] != null:
			_emit("state_start", {
				"actor_id": 1, "item_id": items[slot], "slot": slot + 1,
				"abilities": _catalog.items[items[slot]].duplicate(true),
			})


func _apply_commands() -> void:
	var commands: Array = _config.get("commands", [])
	while _command_index < commands.size() and int(commands[_command_index].tick) == _core.tick:
		_hero_auto = commands[_command_index].auto_attack
		_command_index += 1
		_emit("command", {"actor_id": 1, "input_sequence": _command_index, "auto_attack": _hero_auto})


func _regenerate(id: int) -> void:
	var actor: Dictionary = _actors[id]
	if actor.hp <= 0.0:
		return
	var old_hp: float = actor.hp
	var old_mana: float = actor.mana
	regenerate(actor)
	if actor.hp != old_hp or actor.mana != old_mana:
		_emit("regeneration", {
			"actor_id": id, "hp_gained": actor.hp - old_hp, "mana_gained": actor.mana - old_mana,
			"hp": actor.hp, "mana": actor.mana,
		})


func _attack_if_ready(source_id: int, target_id: int, has_crit: bool) -> void:
	var source: Dictionary = _actors[source_id]
	var target: Dictionary = _actors[target_id]
	var ready := next_attack(source.ready_tick, _core.tick, source.stats.attack_interval)
	if ready < 0.0:
		return
	source.ready_tick = ready
	var effect_id := "A000" if has_crit else "basic_attack"
	var hit := {
		"source_id": source_id, "target_id": target_id, "effect_id": effect_id,
		"amount": _core.basic_amount(source.stats, source_id, target_id, effect_id), "basic": true,
		"attack_type": source.attack_type, "armor_type": target.armor_type, "armor": target.stats.armor,
		"crit_pct": 0, "crit_multiplier": 1,
	}
	var result := _effects.strike(hit)
	var attack_id := _emit("attack", hit.duplicate())
	if has_crit:
		_emit("proc", {
			"parent_id": attack_id, "source_id": source_id, "target_id": target_id, "effect_id": effect_id,
			"triggered": result.critical, "chance_pct": hit.crit_pct, "multiplier": hit.crit_multiplier,
			"reason": "critical" if result.critical else "chance_failed",
		})
	var damage_id := _emit("damage", {
		"parent_id": attack_id, "strike_sequence": _core.sequence, "effect_id": effect_id,
		"source_id": source_id, "target_id": target_id, "attack_type": hit.attack_type,
		"armor_type": hit.armor_type, "armor": hit.armor, "absorbed": result.get("absorbed", 0.0),
		"calculated": result.damage, "actual": result.actual, "critical": result.critical,
		"reason": result.reason, "hp": target.hp,
	})
	if target.hp == 0.0:
		_emit("death", {"parent_id": damage_id, "actor_id": target_id, "killer_id": source_id})


func _emit(kind: String, fields: Dictionary) -> int:
	_event_id += 1
	var id := _event_id
	fields.merge({"kind": kind, "tick": _core.tick, "event_id": id})
	_event_hash = (_event_hash + "\n" + canonical_json(fields)).sha256_text()
	event_logged.emit(fields)
	return id


static func step_clock(runner: Effects) -> void:
	runner.core.tick += 1
	runner.update()


static func regenerate(actor: Dictionary) -> void:
	actor.hp = minf(actor.stats.max_hp, actor.hp + actor.stats.hp_regen / TICK_RATE)
	actor.mana = minf(actor.stats.max_mana, actor.mana + actor.stats.mana_regen / TICK_RATE)


static func next_attack(deadline: float, tick: int, interval: float) -> float:
	var ready := ceili(deadline - 0.000001)
	if tick < ready:
		return -1.0
	# Keep fractional cadence; an idle actor restarts its cadence at the current tick.
	return (deadline if tick == ready else float(tick)) + interval * TICK_RATE


static func canonical_json(value: Variant) -> String:
	return JSON.stringify(value, "", true, true)


static func _actor(source_id: String, attack_type: String, armor_type: String, stats: Dictionary) -> Dictionary:
	return {
		"source_id": source_id, "attack_type": attack_type, "armor_type": armor_type, "stats": stats,
		"hp": float(stats.max_hp), "mana": float(stats.max_mana), "ready_tick": 0.0,
	}


static func _add_bonuses(total: Dictionary, bonuses: Dictionary) -> void:
	for key: String in bonuses:
		total[key] = total.get(key, 0.0) + bonuses[key]


static func _only_keys(value: Dictionary, allowed: Array) -> bool:
	for key: Variant in value:
		if key not in allowed:
			return false
	return true


static func _number_in(value: Variant, lower: float, upper: float) -> bool:
	return (value is int or value is float) and is_finite(value) and value >= lower and value <= upper


static func _whole(value: Variant, lower: int, upper: int) -> bool:
	return _number_in(value, lower, upper) and value == int(value)

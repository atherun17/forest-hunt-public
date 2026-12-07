extends RefCounted
## All distances are original map units, times are seconds, and deadlines are 60 Hz ticks.
## Actors are shared dictionaries. A combat adapter can supply the sole HP writer to strike().
const Core := preload("res://mb/combat_core.gd")
const Rules := preload("res://mb/combat_constants.gd")
const Formula := preload("res://mb/effect_formula.gd")
const Spatial := preload("res://mb/spatial_effects.gd")
const Motion := preload("res://mb/control_movement.gd")
const Lifecycle := preload("res://mb/unit_lifecycle.gd")
const ActionRuntime := preload("res://mb/action_runtime.gd")
const CATALOG := "res://mb/simulation_fixtures/runner.json"
const HZ := 60
const AURA_TICKS := 15
const EFFECT_CHAIN_LIMIT := 512
const EFFECT_CHAIN_DEPTH := 64
const EVENTS := ["cast_started", "cast_success", "cast_interrupted", "attack_declared",
	"before_basic_damage", "before_basic_receive", "basic_hit", "received", "before_death", "kill", "death", "periodic",
	"aura_enter", "aura_leave", "equip", "unequip", "pickup", "use", "trade", "toggle_on", "toggle_off"]
const PARAMS := {"damage": ["amount"], "threat_add": ["amount"], "taunt": [],
	"force_taunt": ["seconds"], "mark_add": ["stacks", "max_stacks", "seconds"],
	"mark_consume": ["damage_per_stack_mv"], "cooldown": ["amount"], "heal": ["amount"], "resource": ["amount"], "hero_level": ["amount"],
	"critical": ["chance_pct", "multiplier"], "stun": ["seconds"], "status": ["seconds", "value"],
	"dispel": [], "grant_item": ["count"], "consume_item": ["count"], "slow": ["seconds", "amount"], "root": ["seconds"],
	"silence": ["seconds"], "fear": ["seconds"], "invulnerable": ["seconds"],
	"magic_immune": ["seconds"], "invisible": ["seconds"],
	"blink": ["distance"], "dash": ["speed"], "leap": ["seconds", "height"],
	"knockback": ["seconds", "distance"], "pull": ["seconds", "distance"],
	"evasion": ["chance_pct"], "summon": ["seconds", "count", "cap", "follow_distance"],
	"illusion": ["seconds", "count", "dealt", "taken"], "transform": ["seconds"],
	"resurrect": ["hp_fraction", "mana_fraction"], "reincarnate": ["seconds", "cooldown", "hp", "mana"]}
const CONTROL := ["stun", "slow", "root", "silence", "fear", "invulnerable", "magic_immune", "invisible"]
const CONTROL_VALUES := {"stun": ["hero_seconds"], "slow": ["hero_seconds", "attack_slow"],
	"root": ["hero_seconds"], "silence": ["hero_seconds"], "fear": ["hero_seconds"],
	"dash": ["stop_range", "interval"], "leap": ["rise", "hold"], "knockback": ["interval"], "pull": ["interval", "stop_range"]}
const CONTROL_FLAGS := {"root": ["block_attack"], "silence": ["block_attack"],
	"invisible": ["break_on_attack", "break_on_cast"], "blink": ["disjoint", "ignore_collision"],
	"dash": ["track_target", "ignore_collision"], "leap": ["ignore_collision"],
	"knockback": ["ignore_collision"], "pull": ["ignore_collision", "overshoot"]}

signal executed(kind: String, owner: int, target: int, effect: String)
signal revival_reward(actor_id: int, item_id: String)
signal hero_level_changed(actor_id: int, level: int)
signal cast_completed(slot: int, aim: Dictionary)
signal rooted(actor_id: int)
signal hunt_mark_added(owner: int, target: int)
signal hunt_mark_consumed(owner: int, target: int)
# Optional scene adapter selects the one HP writer for a strike.
var wound_adapter := Callable()
var cast_damage_scale := 1.0
# Scene adapters own their inventory and their live hero's HP.
var item_mutator := Callable()
var heal_adapter := Callable()
var threat_adapter := Callable()
var core: Core
var actors: Dictionary = {}
var grants: Dictionary = {}
var buffs: Dictionary = {}
var cell_size := 256.0
var _cells := {}
var _actor_cells := {}
var _slots_by_owner := {}
var _next_slot := 1
var _lineage: Array = []
var _chain_operations := 0
var _chain_warned := false
var _scheduled := {}
var _death_announced := {}
var spatial: Spatial
var actions: ActionRuntime
var motion: Motion
var lifecycle := Lifecycle.new()
# Map adapter: (actor_id, from, requested, ignore_pathing) -> accepted position.
# Even scripted motion that ignores pathing must stay inside map bounds.
var motion_filter := Callable()


func _init(battle_core: Core = null) -> void:
	core = battle_core if battle_core != null else Core.new()
	spatial = Spatial.new(actors, _nearby, _eligible, _targets, strike)
	motion = Motion.new(actors, move_actor, _accept_motion)
	actions = ActionRuntime.new(self)


static func catalog() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(CATALOG))


func add_actor(id: int, actor: Dictionary) -> void:
	if actors.has(id):
		remove_actor(id)
	actors[id] = actor
	move_actor(id, actor.get("position", Vector2.ZERO))
	_death_announced.erase(id)


func remove_actor(id: int) -> void:
	actions.actor_removed(id)
	for slot: int in grants.keys():
		if not grants.has(slot):
			continue
		if grants[slot].owner == id:
			revoke(slot)
		elif grants[slot].members.erase(id):
			_dispatch(grants[slot], "aura_leave", id, {})
	spatial.remove_actor(id)
	motion.clear(id)
	buffs.erase(id)
	_unindex(id)
	actors.erase(id)
	_death_announced.erase(id)
	lifecycle.remove(self, id)


func _unindex(id: int) -> void:
	if _actor_cells.has(id):
		var cell: Vector2i = _actor_cells[id]
		_cells[cell].erase(id)
		if _cells[cell].is_empty():
			_cells.erase(cell)
		_actor_cells.erase(id)


func move_actor(id: int, position: Vector2) -> void:
	if not actors.has(id):
		return
	actors[id].position = position
	var cell := Vector2i((position / cell_size).floor())
	if _actor_cells.get(id) != cell:
		_unindex(id)
		_cells.get_or_add(cell, {})[id] = true
		_actor_cells[id] = cell


func _nearby(origin: Vector2, radius: float) -> Array:
	if is_inf(radius):
		return actors.keys()
	var low := Vector2i(((origin - Vector2.ONE * radius) / cell_size).floor())
	var high := Vector2i(((origin + Vector2.ONE * radius) / cell_size).floor())
	var candidates := []
	if (high.x - low.x + 1) * (high.y - low.y + 1) > _cells.size():
		for cell: Vector2i in _cells:
			if cell.x >= low.x and cell.x <= high.x and cell.y >= low.y and cell.y <= high.y:
				candidates.append_array(_cells[cell].keys())
	else:
		for x in range(low.x, high.x + 1):
			for y in range(low.y, high.y + 1):
				candidates.append_array(_cells.get(Vector2i(x, y), {}).keys())
	return candidates


func _accept_motion(id: int, requested: Vector2, bypass: bool) -> Vector2:
	var from: Vector2 = actors[id].position
	if not requested.is_finite():
		return from
	if motion_filter.is_valid():
		var allowed: Variant = motion_filter.call(id, from, requested, bypass)
		return allowed if allowed is Vector2 and allowed.is_finite() else from
	return requested


## Attempts voluntary displacement in map units. Returns true only if the actor moves.
func walk_actor(id: int, displacement: Vector2) -> bool:
	if not _alive(id) or motion.active(id) or _blocks_walk(id) or has_status(id, "fear"):
		return false
	return _walk(id, displacement)


func _walk(id: int, displacement: Vector2) -> bool:
	var from: Vector2 = actors[id].position
	var factor := clampf(1.0 - _slow_reduction(id, "value"), 0.0, 10.0)
	if factor == 0.0:
		return false
	var finish := _accept_motion(id, from + displacement * factor, false)
	move_actor(id, finish)
	return not from.is_equal_approx(finish)


static func valid_selector(selector: Dictionary, levels: Dictionary) -> bool:
	if selector.get("kind", "event.target") not in ["self", "event.target", "fixed", "nearest", "radius", "cone", "line", "chain", "point"]:
		return false
	if selector.has("first") and (selector.get("kind") != "chain" or selector.first != "event.target"):
		return false
	if selector.has("layers") and not selector.layers is Array:
		return false
	if selector.has("dead_only") and not selector.dead_only is bool:
		return false
	if selector.get("kind") == "fixed" and not Formula.number(selector.get("id")):
		return false
	var shape: String = selector.get("kind", "event.target")
	if shape in ["cone", "line"] and (selector.has("distance") or selector.has("start_radius") or selector.has("end_radius")):
		if not selector.has("distance") or not selector.has("start_radius"):
			return false
		if shape == "cone" and not selector.has("end_radius"):
			return false
	for key in ["radius", "count", "angle_deg", "width", "distance", "start_radius", "end_radius", "jump_radius"]:
		if selector.has(key) and not Formula.valid(selector[key], levels):
			return false
	return selector.get("team", "any") in ["any", "enemy", "ally"]


static func valid_definition(def: Dictionary, rank: int) -> bool:
	if not def.get("levels") is Dictionary or not def.get("ability") is String or def.ability.is_empty():
		return false
	var levels: Dictionary = def.levels
	for fields: Variant in levels.values():
		if not fields is Dictionary:
			return false
	if def.get("version") != 1 or not levels.has(str(rank)) or not def.get("effects") is Array:
		return false
	var names := {}
	for rule: Variant in def.effects:
		if not rule is Dictionary or not rule.get("target", {}) is Dictionary:
			return false
		if rule.get("when") not in EVENTS or str(rule.get("id", "")).is_empty() or names.has(rule.id):
			return false
		names[rule.id] = true
		if not Formula.valid(rule.get("if", true), levels) or not valid_selector(rule.get("target", {}), levels):
			return false
		if not rule.get("do") is Array:
			return false
		for op: Variant in rule["do"]:
			if not op is Dictionary or not PARAMS.has(op.get("op")):
				return false
			for key in PARAMS[op.op]:
				if not op.has(key) or not Formula.valid(op[key], levels):
					return false
			if op.op in ["mark_add", "mark_consume"] and str(op.get("mark", "")).is_empty():
				return false
			if op.op in ["grant_item", "consume_item"] and (
				not op.get("item") is String or op.item.strip_edges().is_empty()):
				return false
			if (op.op in ["status", "dispel"] or op.op in CONTROL) and str(op.get("group", "")).is_empty():
				return false
			if op.get("stack", "refresh") not in ["refresh", "add", "max", "replace"]:
				return false
			if not _valid_control_options(op, levels):
				return false
			if not Lifecycle.valid_options(op, levels, rule.when):
				return false
			if op.op == "damage" and not _valid_damage_options(op, levels):
				return false
			if op.op == "critical" and rule.when != "before_basic_damage":
				return false
			if op.op == "evasion" and rule.when != "before_basic_receive":
				return false
	if def.has("cast"):
		if not def.cast is Dictionary or not def.cast.get("target", {}) is Dictionary:
			return false
		for key in ["cost", "cooldown", "windup", "range"]:
			if not Formula.valid(def.cast.get(key, 0), levels):
				return false
		if not valid_selector(def.cast.get("target", {}), levels):
			return false
	if def.has("aura") and (not def.aura is Dictionary or not valid_selector(def.aura, levels)):
		return false
	return not def.has("period") or Formula.valid(def.period, levels)


static func _valid_control_options(op: Dictionary, levels: Dictionary) -> bool:
	var numbers: Array = CONTROL_VALUES.get(op.op, [])
	var flags: Array = CONTROL_FLAGS.get(op.op, [])
	for key: String in numbers:
		if op.has(key) and not Formula.valid(op[key], levels):
			return false
	for key: String in flags:
		if op.has(key) and not op[key] is bool:
			return false
	return op.get("protection", "spell") in ["spell", "physical", "ignore"]


static func _valid_damage_options(op: Dictionary, levels: Dictionary) -> bool:
	if not op.get("split", false) is bool:
		return false
	var factor: Variant = op.get("falloff", 1)
	if factor is Dictionary:
		if not factor.has("level_field") or not Formula.valid(factor, levels):
			return false
		for fields: Dictionary in levels.values():
			var value: Variant = fields[factor.level_field]
			if not Formula.number(value) or value < 0:
				return false
	elif not Formula.number(factor) or factor < 0:
		return false
	if not op.has("delivery"):
		return true
	var delivery: Variant = op.delivery
	if not delivery is Dictionary or not Spatial.PARAMETERS.has(delivery.get("kind")) \
			or op.get("split", false) or op.has("falloff"):
		return false
	var targets: Variant = delivery.get("targets", {})
	if not targets is Dictionary or not valid_selector(targets, levels):
		return false
	if delivery.kind == "field":
		if not targets.has("radius") or delivery.get("anchor", "point") not in ["point", "target", "caster"]:
			return false
		for key: String in targets:
			if key not in ["radius", "count", "team", "layers", "alive"]:
				return false
	else:
		for key: String in targets:
			if key not in ["team", "layers", "alive"]:
				return false
	if delivery.has("final_radius") and (delivery.kind != "pierce" or not Formula.valid(delivery.final_radius, levels)):
		return false
	for key: String in Spatial.PARAMETERS[delivery.kind]:
		if not delivery.has(key) or not Formula.valid(delivery[key], levels):
			return false
	return true


func grant(owner: int, def: Dictionary, rank: int = 1) -> int:
	if not actors.has(owner) or not valid_definition(def, rank):
		return 0
	var slot := _next_slot
	_next_slot += 1
	var g := {"slot": slot, "owner": owner, "def": def, "rank": rank, "ready": 0,
		"auto": false, "enabled": false, "pending": {}, "members": {}, "period_ticks": 0}
	if def.has("period"):
		g.period_ticks = _ticks(def.period, _context(g, owner, {}))
		if g.period_ticks <= 0:
			return 0
		g.next = core.tick + g.period_ticks
	grants[slot] = g
	_slots_by_owner.get_or_add(owner, {})[slot] = true
	if def.has("period") or def.has("aura"):
		_scheduled[slot] = true
	return slot


func revoke(slot: int) -> void:
	if not grants.has(slot):
		return
	var g: Dictionary = grants[slot]
	for target: int in g.members.keys():
		_dispatch(g, "aura_leave", target, {})
	for target: int in buffs.keys():
		_remove_source(target, slot)
	grants.erase(slot)
	_slots_by_owner[g.owner].erase(slot)
	if _slots_by_owner[g.owner].is_empty():
		_slots_by_owner.erase(g.owner)
	_scheduled.erase(slot)


func inherit_illusion_passives(owner: int, image: int) -> void:
	for slot: int in _slots_by_owner.get(owner, {}).keys():
		var source: Dictionary = grants[slot]
		var rules := []
		for rule: Dictionary in source.def.effects:
			var inherited: String = {"before_basic_damage": "critical", "before_basic_receive": "evasion"}.get(rule.when, "")
			if inherited.is_empty():
				continue
			var ops: Array = rule["do"].filter(func(op: Dictionary) -> bool: return op.op == inherited)
			if not ops.is_empty():
				rules.append(rule.merged({"do": ops}, true))
		if not rules.is_empty():
			grant(image, {"version": source.def.version, "ability": source.def.ability,
				"levels": source.def.levels, "effects": rules}, source.rank)


func actor_view(id: int) -> Dictionary:
	if not actors.has(id):
		return {}
	var a: Dictionary = actors[id].duplicate()
	a.layer = a.get("layer", "ground")
	a.hero = a.get("hero", false)
	a.level = a.get("level", 1)
	a.alive = a.hp > 0
	a.stats = a.get("stats", {}).duplicate()
	if a.has("item_stats") or lifecycle.forms.has(id):
		lifecycle.apply_form_and_items(id, a)
	a.buffs = {}
	a.height = motion.height(id)
	a.move_factor = clampf(1.0 - _slow_reduction(id, "value"), 0.0, 10.0) if not _blocks_walk(id) else 0.0
	a.attack_speed_add = -_slow_reduction(id, "attack_slow")
	for effect: String in ["invulnerable", "magic_immune", "invisible"]:
		a[effect] = has_status(id, effect)
	var seen := {}
	for b: Dictionary in buffs.get(id, {}).values():
		a.buffs[b.group] = true
		if b.stat == "":
			continue
		var group: String = b.group
		match b.stack:
			"add": seen[group] = float(seen.get(group, 0.0)) + b.value
			"max": seen[group] = maxf(seen.get(group, -INF), b.value)
			_: seen[group] = b.value
	for b: Dictionary in buffs.get(id, {}).values():
		if seen.has(b.group):
			a.stats[b.stat] = float(a.stats.get(b.stat, 0.0)) + seen[b.group]
			seen.erase(b.group)
	return a


func _context(g: Dictionary, target: int, event: Dictionary) -> Dictionary:
	return {"caster": actor_view(g.owner), "target": actor_view(target), "event": event,
		"skill": {"level": g.rank}, "fields": g.def.levels[str(g.rank)]}


func mark_count(owner: int, id: int, kind: String) -> int:
	var row: Dictionary = actors.get(id, {}).get("marks", {}).get([owner, kind], {})
	return int(row.get("stacks", 0)) if int(row.get("end", 0)) > core.tick else 0


func _alive(id: int) -> bool:
	return actors.has(id) and actors[id].hp > 0


func _eligible(g: Dictionary, candidate: int, selector: Dictionary) -> bool:
	if not actors.has(candidate) or not actors.has(g.owner):
		return false
	var owner: Dictionary = actors[g.owner]
	var other: Dictionary = actors[candidate]
	if selector.get("dead_only", false):
		if not lifecycle.can_revive(candidate, other):
			return false
	elif selector.get("alive", true) and other.hp <= 0:
		return false
	var ally: bool = owner.get("team", g.owner) == other.get("team", candidate)
	if selector.get("team") == "enemy" and ally or selector.get("team") == "ally" and not ally:
		return false
	if selector.get("visible", false) and not visible_to(g.owner, candidate):
		return false
	if selector.has("layers") and other.get("layer", "ground") not in selector.layers:
		return false
	return true


func _distance(owner: int, target: int) -> float:
	var pos: Vector2 = actors[owner].get("position", Vector2.ZERO)
	return pos.distance_squared_to(actors[target].get("position", Vector2.ZERO))


func _targets(g: Dictionary, target: int, selector: Dictionary, event: Dictionary) -> Array:
	var kind: String = selector.get("kind", "event.target")
	var ctx := _context(g, target, event)
	var radius := INF
	if selector.has("radius"):
		var r: Variant = Formula.read(selector.radius, ctx)
		if not Formula.number(r) or r < 0:
			return []
		radius = r
	var origin: Vector2 = selector.get("origin", actors[g.owner].position)
	if kind == "point":
		if not event.get("point") is Vector2:
			return []
		origin = event.point
	var forward := kind in ["line", "cone"] and selector.has("distance")
	var distance := 0.0
	var start_radius := 0.0
	var end_radius := 0.0
	var facing: Vector2 = actors[g.owner].get("facing", Vector2.RIGHT)
	var direction: Vector2 = event.get("direction", facing).normalized()
	var angle: Variant = Formula.read(selector.get("angle_deg", 90), ctx)
	var width: Variant = Formula.read(selector.get("width", 1), ctx)
	if not Formula.number(angle) or not Formula.number(width):
		return []
	if forward:
		var destination: Vector2 = event.get("point", actors.get(target, {}).get("position", origin))
		var aim: Vector2 = event.get("direction", destination - origin)
		if aim.is_zero_approx():
			aim = actors[g.owner].get("facing", Vector2.RIGHT)
		direction = Vector2.RIGHT if aim.is_zero_approx() else aim.normalized()
		var length: Variant = Formula.read(selector.distance, ctx)
		var first: Variant = Formula.read(selector.start_radius, ctx)
		var last: Variant = Formula.read(selector.get("end_radius", selector.start_radius), ctx)
		if not Formula.number(length) or length <= 0 or not Formula.number(first) or first < 0 \
				or not Formula.number(last) or last < 0:
			return []
		distance = length
		start_radius = first
		end_radius = last
		radius = Vector2(distance, maxf(start_radius, end_radius)).length()
	var candidates: Array
	match kind:
		"self": candidates = [g.owner]
		"fixed": candidates = [int(selector.get("id", 0))]
		"event.target": candidates = [target]
		_: candidates = _nearby(origin, radius)
	var found := []
	for id: int in candidates:
		if not _eligible(g, id, selector):
			continue
		var delta: Vector2 = actors[id].position - origin
		if forward:
			var along := delta.dot(direction)
			if along < 0 or along > distance:
				continue
			var cross_section := lerpf(start_radius, end_radius, along / distance)
			if absf(direction.cross(delta)) > cross_section:
				continue
		elif delta.length_squared() > radius * radius:
			continue
		elif kind == "cone" and absf(direction.angle_to(delta)) > deg_to_rad(angle) * 0.5:
			continue
		elif kind == "line" and (delta.dot(direction) < 0 or absf(direction.cross(delta)) > width * 0.5):
			continue
		found.append(id)
	found.sort_custom(func(a: int, b: int) -> bool:
		var da := origin.distance_squared_to(actors[a].position)
		var db := origin.distance_squared_to(actors[b].position)
		return a < b if da == db else da < db)
	var limit: Variant = Formula.read(selector.get("count", 1 if kind == "nearest" else found.size()), ctx)
	if not Formula.number(limit) or limit <= 0:
		return []
	if kind == "chain" and not found.is_empty():
		var jump: Variant = Formula.read(selector.get("jump_radius", selector.get("radius")), ctx)
		if not Formula.number(jump) or jump < 0:
			return []
		if selector.get("first") == "event.target" and target not in found:
			return []
		var chain := [target if selector.get("first") == "event.target" else found[0]]
		var visited := {chain[0]: true}
		while chain.size() < int(limit):
			var previous: int = chain.back()
			var next: Variant = null
			var shortest := INF
			for id: int in _nearby(actors[previous].position, jump):
				if visited.has(id) or not _eligible(g, id, selector):
					continue
				var d := _distance(previous, id)
				if d <= jump * jump and (d < shortest or (d == shortest and id < next)):
					shortest = d
					next = id
			if next == null:
				break
			chain.append(next)
			visited[next] = true
		return chain
	return found.slice(0, int(limit))


func notify(kind: String, owner: int, target: int, event: Dictionary = {}) -> void:
	if kind not in EVENTS or not actors.has(owner):
		return
	for slot: int in _slots_by_owner.get(owner, {}).keys():
		if grants.has(slot):
			_dispatch(grants[slot], kind, target, event)


## Route an inventory action to the specific equipped or picked-up item.
func item_event(slot: int, kind: String, target: int, event: Dictionary = {}) -> bool:
	if not grants.has(slot) or kind not in ["equip", "unequip", "pickup", "use", "trade"]:
		return false
	_dispatch(grants[slot], kind, target, event)
	return true


func _dispatch(g: Dictionary, kind: String, target: int, event: Dictionary) -> void:
	if _lineage.is_empty():
		_chain_operations = 0
		_chain_warned = false
	for rule: Dictionary in g.def.effects:
		if not actors.has(g.owner):
			return
		if rule.when != kind:
			continue
		var selector: Dictionary = rule.get("target", {})
		if kind in ["kill", "death", "before_death", "basic_hit", "received", "aura_leave", "cast_interrupted"]:
			selector = selector.duplicate()
			if selector.get("kind", "event.target") in ["event.target", "self"]:
				selector.get_or_add("alive", false)
		var targets := _targets(g, target, selector, event)
		for index in targets.size():
			var id: int = targets[index]
			var key := [g.owner, g.def.ability, rule.id, id] if g.def.get("inventory_rule", false) else [g.slot, rule.id, id]
			if key in _lineage or not actors.has(g.owner) or not actors.has(id):
				continue
			if not Formula.read(rule.get("if", true), _context(g, id, event)):
				continue
			var nested := not _lineage.is_empty()
			if _lineage.size() >= EFFECT_CHAIN_DEPTH or (nested and _chain_operations >= EFFECT_CHAIN_LIMIT):
				_warn_effect_limit(g, rule)
				return
			_lineage.append(key)
			var completed := true
			for op: Dictionary in rule["do"]:
				if not actors.has(id) or not actors.has(g.owner):
					break
				if nested:
					if _chain_operations >= EFFECT_CHAIN_LIMIT:
						_warn_effect_limit(g, rule)
						completed = false
						break
					_chain_operations += 1
				var context := _context(g, id, event)
				if op.op in ["grant_item", "consume_item"]:
					completed = _item_operation(id, op, context)
					if not completed:
						break
				else:
					_apply(g, id, op, context, event, kind, index, targets.size())
			if completed:
				executed.emit(kind, g.owner, id, rule.id)
			_lineage.pop_back()


func _warn_effect_limit(g: Dictionary, rule: Dictionary) -> void:
	if not _chain_warned:
		_chain_warned = true
		push_warning("Effect chain stopped at %s/%s (tick %d, ops %d, depth %d)" % [
			g.def.ability, rule.id, core.tick, _chain_operations, _lineage.size()])


# Failed inventory prerequisites stop this rule before the next action.
func _item_operation(id: int, op: Dictionary, context: Dictionary) -> bool:
	if not item_mutator.is_valid():
		return false
	var count: Variant = Formula.read(op.count, context)
	if not Formula.number(count) or count < 1 or count > 2147483647 or float(count) != floorf(count):
		return false
	return item_mutator.call(op.op, id, op.item, int(count))


func _apply(g: Dictionary, id: int, op: Dictionary, ctx: Dictionary, event: Dictionary,
		kind: String, index: int, count: int) -> void:
	var values := {}
	for param: String in PARAMS[op.op]:
		var v: Variant = Formula.read(op[param], ctx)
		if not (v is int or v is float) or not is_finite(float(v)):
			return
		values[param] = v
	for param: String in CONTROL_VALUES.get(op.op, []):
		if op.has(param):
			var v: Variant = Formula.read(op[param], ctx)
			if not Formula.number(v) or not is_finite(float(v)):
				return
			values[param] = v
	var a: Dictionary = actors[id]
	match op.op:
		"critical":
			event.crit_pct = clampf(values.chance_pct + (float(event.get("crit_pct", 0)) if op.get("additive", false) else 0.0), 0.0, 100.0)
			event.crit_multiplier = maxf(0.0, values.multiplier)
		"evasion":
			event.evade_pct = maxf(event.get("evade_pct", 0.0), clampf(values.chance_pct, 0.0, 100.0))
		"summon", "illusion":
			lifecycle.spawn(self, id, g.def.ability, op, values, ctx)
		"transform":
			lifecycle.transform(self, id, op, values.seconds, ctx)
		"resurrect":
			lifecycle.resurrect(self, id, op, values, ctx)
		"reincarnate":
			lifecycle.reincarnate(self, g, id, op, values)
		"mark_add":
			if _alive(id):
				var marks: Dictionary = a.get_or_add("marks", {})
				marks[[g.owner, op.mark]] = {"stacks": clampi(mark_count(g.owner, id, op.mark) + int(values.stacks), 0, int(values.max_stacks)),
					"end": core.tick + _ticks(values.seconds, ctx)}
				if op.mark == "hunt":
					hunt_mark_added.emit(g.owner, id)
		"mark_consume":
			var stacks := mark_count(g.owner, id, op.mark)
			if stacks > 0 and _alive(id):
				a.marks.erase([g.owner, op.mark])
				if op.mark == "hunt":
					hunt_mark_consumed.emit(g.owner, id)
				var base := float(event.get("mark_damage_base", ctx.caster.get("basic_damage", 0.0)))
				var damage := {"source_id": g.owner, "target_id": id, "effect_id": "hunt_mark",
					"amount": base * stacks * values.damage_per_stack_mv, "attack_type": "Spells"}
				if event.has("action_context"):
					actions.effect_strike(g, id, damage, event)
				else:
					strike(damage)
		"cooldown":
			actions.adjust_cooldown(id, op.get("card_action", ""), roundi(values.amount * HZ))
		"damage":
			var falloff: float = Formula.read(op.get("falloff", 1), ctx)
			var amount: float = values.amount * pow(falloff, index) * float(event.get("cast_damage_scale", 1.0))
			if op.get("split", false):
				amount /= count
			var hit := {"source_id": g.owner, "target_id": id, "amount": amount,
				"effect_id": op.get("effect_id", g.def.ability), "attack_type": op.get("attack_type", "Spells"),
				"damage_type": op.get("damage_type", "magic")}
			if event.has("action_context"):
				actions.effect_strike(g, id, hit, event)
			elif op.has("delivery"):
				spatial.launch(g, hit, op.delivery, ctx, event, core.tick, _lineage.back(), kind == "death")
			else:
				strike(hit, Callable(), kind == "death")
		"hero_level":
			if a.get("hero", false) and values.amount > 0:
				var before := int(a.get("level", 1))
				a.level = mini(Rules.MAX_HERO_LEVEL, before + floori(values.amount))
				if a.level != before:
					hero_level_changed.emit(id, a.level)
		"resource":
			if values.amount <= 0 or not a.get("illusion", false) or Rules.ILLUSIONS_CAN_RESTORE_MANA:
				a.mana = clampf(a.mana + values.amount, 0, ctx.target.stats.get("max_mana", a.mana))
		"heal":
			if _alive(id) and (not a.get("illusion", false) or Rules.ILLUSIONS_CAN_RESTORE_LIFE):
				var amount := maxf(0.0, values.amount)
				if heal_adapter.is_valid():
					heal_adapter.call(id, amount)
				else:
					a.hp = minf(a.hp + amount, ctx.target.stats.max_hp)
		"threat_add", "taunt", "force_taunt":
			if threat_adapter.is_valid() and _alive(id):
				threat_adapter.call(op.op, int(g.owner), id, values)
		"status":
			_apply_buff(g, id, op, values)
		"stun", "slow", "root", "silence", "fear", "invulnerable", "magic_immune", "invisible":
			if _control_allowed(g.owner, id, op):
				_apply_buff(g, id, op, values)
		"blink", "dash", "leap", "knockback", "pull":
			if _control_allowed(g.owner, id, op):
				var aim := event.duplicate()
				aim.target_id = int(event.get("aim_target_id", event.get("target_id", id)))
				var moved := motion.start(g.owner, id, op, values, aim, core.tick)
				if moved and op.op == "blink" and op.get("disjoint", false):
					spatial.disjoint(id)
		"dispel":
			var entries: Dictionary = buffs.get(id, {})
			for key: String in entries.keys():
				if entries[key].group == op.group:
					entries.erase(key)


func action_condition(g: Dictionary, rule: Dictionary, id: int, event: Dictionary) -> bool:
	return bool(Formula.read(rule.get("if", true), _context(g, id, event)))


func apply_action_op(g: Dictionary, id: int, op: Dictionary, event: Dictionary) -> void:
	_apply(g, id, op, _context(g, id, event), event, "action", 0, 1)


func release_action_instance(slot: int) -> void:
	for id: int in buffs.keys():
		_remove_source(id, slot)


func _control_allowed(owner: int, id: int, op: Dictionary) -> bool:
	if not _alive(id):
		return false
	var hostile: bool = actors[owner].get("team", owner) != actors[id].get("team", id)
	var protection: String = op.get("protection", "spell")
	return not hostile or protection == "ignore" or (
		not has_status(id, "invulnerable") and (protection == "physical" or not has_status(id, "magic_immune")))


func _apply_buff(g: Dictionary, id: int, op: Dictionary, values: Dictionary) -> void:
	if not _alive(id):
		return
	var duration: float = values.seconds
	if actors[id].get("hero", false):
		duration = values.get("hero_seconds", duration)
	if duration < 0 and op.op != "status":
		return
	var entries: Dictionary = buffs.get_or_add(id, {})
	var key := "%d/%s" % [g.slot, op.group]
	var mode: String = op.get("stack", "refresh")
	var value: float = values.get("amount", values.get("value", 0.0))
	var attack_slow: float = values.get("attack_slow", 0.0)
	if not op.get("aura", false):
		if mode in ["refresh", "replace"]:
			for old: String in entries.keys():
				if entries[old].group == op.group and not entries[old].aura:
					entries.erase(old)
		elif entries.has(key):
			var previous: float = entries[key].value
			value = previous + value if mode == "add" else maxf(previous, value)
			var previous_attack_slow: float = entries[key].attack_slow
			attack_slow = previous_attack_slow + attack_slow if mode == "add" else maxf(previous_attack_slow, attack_slow)
	if op.has("max_stacks") and mode == "add":
		value = minf(value, float(values.value) * int(op.max_stacks))
	entries.erase(key)
	entries[key] = {"slot": g.slot, "group": op.group, "stack": mode, "kind": op.op,
		"stat": op.get("stat", ""), "value": value, "attack_slow": attack_slow,
		"end": core.tick + maxi(1, ceili(duration * HZ)), "aura": op.get("aura", false),
		"block_attack": op.get("block_attack", false), "source": g.owner,
		"break_on_attack": op.get("break_on_attack", false), "break_on_cast": op.get("break_on_cast", false)}
	if op.op == "root":
		rooted.emit(id)
	if op.op in ["stun", "silence", "fear"]:
		for slot: int in _slots_by_owner.get(id, []).duplicate():
			interrupt(slot)


func _remove_source(id: int, slot: int, aura_only := false) -> void:
	var entries: Dictionary = buffs.get(id, {})
	for key: String in entries.keys():
		if entries[key].slot == slot and (not aura_only or entries[key].aura):
			entries.erase(key)


func has_status(id: int, kind: String) -> bool:
	if actors.get(id, {}).get(kind, false) == true:
		return true
	for b: Dictionary in buffs.get(id, {}).values():
		if b.kind == kind:
			return true
	return false


func stunned(id: int) -> bool:
	return has_status(id, "stun")


func _blocks_walk(id: int) -> bool:
	return stunned(id) or has_status(id, "root")


func _blocks_cast(id: int) -> bool:
	return stunned(id) or has_status(id, "silence") or has_status(id, "fear")


func _blocks_attack(id: int) -> bool:
	if stunned(id) or has_status(id, "fear"):
		return true
	for b: Dictionary in buffs.get(id, {}).values():
		if b.block_attack:
			return true
	return false


func _slow_reduction(id: int, field: String) -> float:
	var groups := {}
	for b: Dictionary in buffs.get(id, {}).values():
		if b.kind == "slow":
			var previous: float = groups.get(b.group, 0.0)
			groups[b.group] = b[field] if not groups.has(b.group) else maxf(previous, b[field])
	var total := 0.0
	for reduction: float in groups.values():
		total += reduction
	return total


func visible_to(owner: int, target: int) -> bool:
	if not has_status(target, "invisible"):
		return true
	var viewer: Dictionary = actors.get(owner, {})
	return owner == target or viewer.get("detect_invisible", false) or (
		viewer.get("team", owner) == actors[target].get("team", target))


func _reveal(id: int, flag: String) -> void:
	var entries: Dictionary = buffs.get(id, {})
	for key: String in entries.keys():
		if entries[key].kind == "invisible" and entries[key][flag]:
			entries.erase(key)


func _flee(id: int) -> void:
	if not _alive(id) or _blocks_walk(id) or motion.active(id):
		return
	for b: Dictionary in buffs.get(id, {}).values():
		if b.kind == "fear" and _alive(b.source):
			var actor: Dictionary = actors[id]
			var away: Vector2 = actor.position - actors[b.source].position
			if away.is_zero_approx():
				away = Vector2.RIGHT
			var speed: float = actor_view(id).stats.get("move_speed", 0.0)
			_walk(id, away.normalized() * maxf(speed, 0.0) / HZ)
			return


func basic_attack(owner: int, target: int, effect_id := "basic") -> Dictionary:
	var attacker := actor_view(owner)
	if attacker.is_empty():
		return Core._result(0, 0, false, "unavailable")
	var attack: Dictionary = attacker.stats
	if not attack.has("attack_base"):
		return Core._result(0, 0, false, "unavailable")
	attack.get_or_add("dice", 0)
	attack.get_or_add("sides", 0)
	return strike({"source_id": owner, "target_id": target, "basic": true, "effect_id": effect_id,
		"amount": core.basic_amount(attack, owner, target, effect_id),
		"attack_type": attacker.get("attack_type", "Hero")})


func strike(hit: Dictionary, apply := Callable(), after_death := false) -> Dictionary:
	var owner: int = hit.source_id
	var target: int = hit.target_id
	var basic: bool = hit.get("basic", false)
	if not actors.has(owner) or (not after_death and not _alive(owner)) or not _alive(target) or (basic and (_blocks_attack(owner) or not visible_to(owner, target))):
		return Core._result(0, 0, false, "unavailable")
	if basic:
		_reveal(owner, "break_on_attack")
		hit.get_or_add("damage_type", "normal")
		notify("attack_declared", owner, target, hit)
		if not _alive(owner) or not _alive(target):
			return Core._result(0, 0, false, "unavailable")
		hit.get_or_add("effect_id", "basic")
		hit.hunt_marks = mark_count(owner, target, "hunt")
		notify("before_basic_damage", owner, target, hit)
		if not _alive(owner) or not _alive(target):
			return Core._result(0, 0, false, "unavailable")
		notify("before_basic_receive", target, owner, hit)
		if not _alive(owner) or not _alive(target):
			return Core._result(0, 0, false, "unavailable")
	var a: Dictionary = actors[target]
	var defender := actor_view(target)
	hit.get_or_add("armor", defender.stats.get("armor", 0))
	hit.get_or_add("armor_type", defender.get("armor_type", "Normal"))
	hit.get_or_add("evade_pct", defender.get("evade_pct", 0.0))
	hit.get_or_add("spell_reduction", defender.get("spell_reduction", 0.0))
	var resolved := hit.merged({
		"invulnerable": hit.get("invulnerable", false) or has_status(target, "invulnerable"),
		"magic_immune": hit.get("magic_immune", false) or has_status(target, "magic_immune"),
	}, true)
	if not lifecycle.temporary.is_empty():
		resolved.amount = lifecycle.damage(float(resolved.get("amount", 0.0)), owner, target, basic)
	var writer := apply
	if not writer.is_valid() and wound_adapter.is_valid():
		writer = wound_adapter.call(target, a, hit)
	var result := core.strike(resolved, writer if writer.is_valid() else _wound.bind(a))
	if result.actual > 0:
		# Scene actors may already publish kills through their payout path.
		var lethal: bool = not a.get("external_lifecycle", false) and not _alive(target) and not _death_announced.has(target)
		var reincarnating := false
		if lethal:
			notify("before_death", target, owner, hit.merged(result, true))
			reincarnating = lifecycle.rebirths.has(target)
			if reincarnating:
				result.reincarnating = true
				lethal = false
		if lethal:
			_death_announced[target] = true
			result.kill_xp = lifecycle.kill_xp(target, a)
			result.kill_credit_id = hit.get("owner_id", actors.get(owner, {}).get("owner_id", owner))
		var context := hit.merged(result, true)
		if basic:
			notify("basic_hit", owner, target, context)
		notify("received", target, owner, context)
		if lethal:
			notify("kill", owner, target, context)
		if lethal or reincarnating:
			_on_death(target)
		if lethal:
			notify("death", target, owner, context)
	return result


static func _wound(amount: float, actor: Dictionary) -> float:
	var before: float = actor.hp
	actor.hp = maxf(0.0, before - amount)
	return before - actor.hp


func _on_death(id: int) -> void:
	actions.interrupt(id)
	motion.clear(id)
	buffs.erase(id)
	lifecycle.forms.erase(id)
	for g: Dictionary in grants.values():
		if g.owner == id:
			interrupt(g.slot)
			for recipient: int in g.members.keys():
				_dispatch(g, "aura_leave", recipient, {})
			for recipient: int in buffs.keys():
				_remove_source(recipient, g.slot)
			g.members.clear()
		elif g.members.has(id):
			_dispatch(g, "aura_leave", id, {})
			g.members.erase(id)


static func _ticks(expr: Variant, ctx: Dictionary) -> int:
	var value: Variant = Formula.read(expr, ctx)
	return ceili(float(value) * HZ) if Formula.number(value) and value >= 0 else -1


func _cast_target(g: Dictionary, preferred: int, aim: Dictionary) -> int:
	var selector: Dictionary = g.def.cast.get("target", {"kind": "self"}).duplicate()
	selector.visible = true
	if selector.get("kind") == "point":
		# An area spell keeps its position even if every unit leaves during windup.
		if not aim.has("point"):
			selector.kind = "nearest" if preferred == 0 else "event.target"
			selector.team = selector.get("team", "enemy")
			selector.erase("radius")
			if g.def.cast.has("range"):
				selector.radius = g.def.cast.range
			var anchors := _targets(g, preferred, selector, aim)
			if anchors.is_empty():
				return 0
			aim.point = actors[anchors[0]].position
		if g.def.cast.has("range"):
			var reach: Variant = Formula.read(g.def.cast.range, _context(g, g.owner, aim))
			if not Formula.number(reach) or reach < 0:
				return 0
			var distance: float = actors[g.owner].position.distance_to(aim.point)
			# World coordinates round to Vector2 precision when constructing an endpoint.
			if distance > reach and not is_equal_approx(distance, float(reach)):
				return 0
		return g.owner
	if preferred != 0 and selector.get("kind") in ["nearest", "radius"]:
		selector.kind = "event.target"
	var targets := _targets(g, preferred, selector, aim)
	if preferred != 0:
		return preferred if preferred in targets else 0
	return 0 if targets.is_empty() else int(targets[0])


func cast(slot: int, preferred := 0, aim: Dictionary = {}) -> bool:
	if not grants.has(slot):
		return false
	var g: Dictionary = grants[slot]
	if not g.def.has("cast") or not g.pending.is_empty() or core.tick < g.ready or not _alive(g.owner) or _blocks_cast(g.owner):
		return false
	if aim.has("direction") and (not aim.direction is Vector2 or not aim.direction.is_finite()) \
			or aim.has("point") and (not aim.point is Vector2 or not aim.point.is_finite()):
		return false
	aim = aim.duplicate(true)
	var target := _cast_target(g, preferred, aim)
	if target == 0:
		return false
	var ctx := _context(g, target, aim)
	var spec: Dictionary = g.def.cast
	var cost: Variant = Formula.read(spec.get("cost", 0), ctx)
	var windup := _ticks(spec.get("windup", 0), ctx)
	var cooldown := _ticks(spec.get("cooldown", 0), ctx)
	if not Formula.number(cost) or windup < 0 or cooldown < 0 or cost < 0 or actors[g.owner].mana < cost:
		return false
	aim.aim_target_id = target
	aim.cast_damage_scale = cast_damage_scale
	g.pending = {"target": target, "aim": aim, "cost": cost, "due": core.tick + windup, "cooldown": cooldown}
	_scheduled[slot] = true
	_dispatch(g, "cast_started", target, aim)
	if not g.pending.is_empty() and g.pending.due <= core.tick:
		return _finish(g)
	return not g.pending.is_empty()


func interrupt(slot: int) -> void:
	if not grants.has(slot) or grants[slot].pending.is_empty():
		return
	var g: Dictionary = grants[slot]
	var target: int = g.pending.target
	var aim: Dictionary = g.pending.aim
	g.pending = {}
	_dispatch(g, "cast_interrupted", target, aim)


func _finish(g: Dictionary) -> bool:
	var target: int = g.pending.target
	var aim: Dictionary = g.pending.aim
	if not _alive(g.owner) or _blocks_cast(g.owner) or _cast_target(g, target, aim) != target or actors[g.owner].mana < g.pending.cost:
		interrupt(g.slot)
		return false
	actors[g.owner].mana -= g.pending.cost
	g.ready = core.tick + int(g.pending.cooldown)
	g.pending = {}
	_reveal(g.owner, "break_on_cast")
	_dispatch(g, "cast_success", target, aim)
	cast_completed.emit(g.slot, aim)
	return true


func set_auto(slot: int, enabled: bool) -> bool:
	if not grants.has(slot) or not grants[slot].def.has("cast"):
		return false
	if actors[grants[slot].owner].get("illusion", false) and not Rules.ILLUSIONS_GET_AUTOCAST:
		return false
	grants[slot].auto = enabled
	_scheduled[slot] = true
	return true


func set_toggle(slot: int, enabled: bool) -> void:
	if not grants.has(slot):
		return
	var g: Dictionary = grants[slot]
	if g.enabled == enabled or not _alive(g.owner):
		return
	g.enabled = enabled
	_dispatch(g, "toggle_on" if enabled else "toggle_off", g.owner, {})


func _aura(g: Dictionary) -> void:
	var members := {}
	if not actors[g.owner].get("illusion", false) or Rules.ILLUSIONS_BESTOW_AURAS:
		for id: int in _targets(g, g.owner, g.def.aura, {}):
			members[id] = true
	for id: int in g.members:
		if not members.has(id):
			_dispatch(g, "aura_leave", id, {})
			_remove_source(id, g.slot, true)
	for id: int in members:
		if not g.members.has(id):
			_dispatch(g, "aura_enter", id, {})
	g.members = members


## Call exactly once after advancing the shared clock by one tick.
func update() -> void:
	for id: int in buffs.keys():
		var entries: Dictionary = buffs[id]
		for key: String in entries.keys():
			if not entries[key].aura and entries[key].end <= core.tick:
				entries.erase(key)
		if entries.is_empty():
			buffs.erase(id)
	motion.update(core.tick)
	for id: int in buffs.keys():
		_flee(id)
	lifecycle.update(self)
	spatial.update(core.tick, _lineage)
	if actions.has_work():
		actions.update(core.tick)
	for slot: int in _scheduled.keys():
		if not grants.has(slot):
			continue
		var g: Dictionary = grants[slot]
		if not _alive(g.owner):
			continue
		if not g.pending.is_empty() and core.tick >= g.pending.due:
			_finish(g)
		if g.period_ticks > 0 and core.tick >= g.next:
			g.next += g.period_ticks
			_dispatch(g, "periodic", g.owner, {})
		if g.def.has("aura") and core.tick % AURA_TICKS == 0:
			_aura(g)
		if g.auto and g.pending.is_empty() and core.tick >= g.ready:
			cast(slot)
		if not g.auto and g.pending.is_empty() and not g.def.has("aura") and g.period_ticks == 0:
			_scheduled.erase(slot)

extends RefCounted
## The body's clock and the deliveries' lifetime are independent.

const Rng := preload("res://mb/combat_rng.gd")
const HZ := 60
const PROFILE_PATH := "res://mb/simulation_fixtures/actionspec_trial.json"
const TRAVEL := ["projectile", "wave"]
const FIELDS := ["field", "impact_field"]
const AXES := {"contact": "contact", "projectile": "projectile", "wave": "line",
	"field": "field", "impact_field": "field"}

signal started(owner: int, spec: Dictionary, aim: Dictionary, windup: int, recovery: int)
signal released(root: int, owner: int, spec: Dictionary, aim: Dictionary)
signal resolved(id: Array, context: Dictionary, result: Dictionary)
signal safety_failed(root: int, limit: String)

var limits: Dictionary = {}
var failures := 0
var deferred_frames := 0
var duplicates := 0
var socket_position := Callable()
var _runner: WeakRef
var _next_root := 1
var _roots := {}
var _builds := {}
var _specs := {}
var _pending := {}
var _buffered := {}
var _ready := {}
var _charges := {}
var _instances := {}
var _next_instance := -1
var _icd := {}
var _due := {}
var _batch: Array = []
var _ops := 0
var _draining := false
var _last_tick := -1


func _init(runner: RefCounted) -> void:
	_runner = weakref(runner)


func _load_limits() -> void:
	var profile: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PROFILE_PATH))
	limits = profile.limits.duplicate()
	limits.max_rate = profile.motion.max_rate


func equip(compiler: RefCounted, owner: int, build: Dictionary) -> Dictionary:
	var result: Dictionary = compiler.prepare(build, owner)
	if not result.has("specs"):
		return result
	install(owner, build, result.specs)
	return {"ok": true}


func install(owner: int, build: Dictionary, specs: Dictionary) -> void:
	if limits.is_empty():
		_load_limits()
	var battle: Variant = _runner.get_ref()
	var remaining := {}
	for current: Dictionary in specs.values():
		for rule: Dictionary in current.rules:
			remaining[rule.instance] = true
	for key: Array in _instances.keys():
		if key[0] == owner and key[1] not in ["aim", "delivery"] and not remaining.has(key[1]):
			battle.release_action_instance(_instances[key])
	_builds[owner] = build.duplicate(true)
	_specs[owner] = specs


func checkpoint(owner: int) -> Dictionary:
	return _builds.get(owner, {}).duplicate(true)


func has_spec(owner: int, slot: String) -> bool:
	return _specs.get(owner, {}).has(slot)


func spec(owner: int, slot: String) -> Dictionary:
	return _specs.get(owner, {}).get(slot, {}).duplicate(true)


func begin(owner: int, slot: String, aim: Dictionary = {}, external_clock := false,
		primary_geometry: Dictionary = {}) -> int:
	var battle: Variant = _runner.get_ref()
	var current: Dictionary = _specs.get(owner, {}).get(slot, {})
	if current.is_empty() or not battle._alive(owner):
		return 0
	if current.kind == "basic" and battle._blocks_attack(owner) or current.kind != "basic" and battle._blocks_cast(owner):
		return 0
	if external_clock and not primary_geometry.is_empty():
		current = current.duplicate(true)
		var delivery: Dictionary = current.deliveries[0]
		if delivery.kind == "contact" and not delivery.has("shape"):
			delivery.merge(primary_geometry, true)
		delivery.motion_contact = true
	var request := aim.duplicate(true)
	for key: String in ["direction", "point"]:
		if request.has(key) and (not request[key] is Vector2 or not request[key].is_finite()):
			return 0
	if _pending.has(owner):
		var previous: Dictionary = _pending[owner]
		var previous_spec: Dictionary = _roots[previous.root].spec
		var holding: bool = (previous_spec.kind != "basic" or previous_spec.action.has("clip")) \
			and battle.core.tick < previous.end
		if previous.released and not holding and battle.core.tick >= previous.release_tick:
			_pending.erase(owner)
		else:
			if not external_clock:
				_buffered[owner] = [slot, request]
			return 0
	var resource := [owner, slot, current.card]
	if battle.core.tick < int(_ready.get(resource, 0)) or battle.actors[owner].mana < current.cost \
			or current.charges > 0 and int(_charges.get(resource, current.charges)) <= 0:
		return 0
	var g := _grant(owner, "aim")
	if not _aim(battle, g, current, request):
		return 0
	var root := _next_root
	_next_root += 1
	var actor: Dictionary = battle.actor_view(owner)
	var attack: Dictionary = actor.stats
	attack.get_or_add("attack_base", 0.0)
	attack.get_or_add("dice", 0)
	attack.get_or_add("sides", 0)
	var rate := clampf(1.0 + float(actor.get("attack_speed_add", 0)) + float(attack.get("speed_add", 0)),
		0.01, float(limits.max_rate))
	var windup := _ticks(float(current.action.get("windup", 0)) / rate)
	var recovery := _ticks(float(current.action.get("recovery", 0)) / rate)
	_roots[root] = {"spec": current, "aim": request, "attack": attack, "hits": {}, "proc": {},
		"owner": int(actor.get("owner_id", owner)), "attack_type": actor.get("attack_type", "Hero"),
		"created": 0, "jobs": 0, "active": 0, "failed": false}
	_pending[owner] = {"root": root, "release_tick": battle.core.tick + windup,
		"end": battle.core.tick + windup + recovery, "released": false, "external": external_clock,
		"resource": resource}
	if not external_clock and current.action.has("clip"):
		started.emit(owner, current.duplicate(true), request.duplicate(true), windup, recovery)
	if windup == 0 and not external_clock and current.kind != "charge":
		release(owner, root)
	return root


func _aim(battle: Variant, g: Dictionary, current: Dictionary, aim: Dictionary) -> bool:
	var actor: Dictionary = battle.actors[g.owner]
	var origin: Vector2 = actor.position
	var target: int = int(aim.get("target", 0))
	var reach: float = float(current.action.get("range", 0.0))
	if current.kind == "target":
		var targets: Array = battle._targets(g, target,
			{"kind": "event.target" if target != 0 else "nearest", "team": "enemy", "visible": true, "radius": reach}, aim)
		if targets.is_empty() and target != 0:
			targets = battle._targets(g, 0, {"kind": "nearest", "team": "enemy", "visible": true, "radius": reach}, aim)
		if targets.is_empty():
			return false
		target = targets[0]
		aim.point = battle.actors[target].position
	var needs_point: bool = current.kind == "point" or (current.kind == "channel" and current.action.has("clip"))
	if needs_point and (not aim.has("point") or origin.distance_to(aim.point) > reach + 0.00001):
		return false
	var point: Vector2 = aim.get("point", battle.actors.get(target, {}).get("position", origin))
	var direction: Vector2 = aim.get("direction", point - origin)
	if direction.is_zero_approx():
		direction = actor.get("facing", Vector2.RIGHT)
	aim.direction = direction.normalized()
	aim.target = target
	return true


func release(owner: int, root: int) -> bool:
	var battle: Variant = _runner.get_ref()
	var body: Dictionary = _pending.get(owner, {})
	if body.get("root") != root or body.released or not battle._alive(owner):
		return false
	var state: Dictionary = _roots[root]
	var current: Dictionary = state.spec
	if battle.actors[owner].mana < current.cost or current.kind != "basic" and battle._blocks_cast(owner):
		interrupt(owner)
		return false
	body.released = true
	if body.external or current.kind == "charge":
		body.release_tick = battle.core.tick
		body.end = battle.core.tick + _ticks(current.action.get("recovery", 0.0))
	battle.actors[owner].mana -= current.cost
	_ready[body.resource] = battle.core.tick + _ticks(current.cooldown)
	if current.charges > 0:
		_charges[body.resource] = int(_charges.get(body.resource, current.charges)) - 1
	var aim: Dictionary = state.aim
	if current.action.has("dash_distance"):
		aim.dash_start = battle.actors[owner].position
		aim.displaced = battle.walk_actor(owner, aim.direction * float(current.action.dash_distance))
	aim.origin = battle.actors[owner].position
	var target: Dictionary = battle.actors.get(aim.target, {})
	if current.kind == "target" and target.get("hp", 0) > 0:
		aim.point = target.position
	if current.action.has("socket") and socket_position.is_valid():
		var socket: Vector2 = socket_position.call(owner, current.action.socket)
		aim.socket_origin = socket
	var context := {"root": root, "event_id": "release", "parent": "", "depth": 0, "ancestors": {},
		"emission": "", "ordinal": 0, "hit": {}, "position": aim.origin}
	released.emit(root, owner, current.duplicate(true), aim.duplicate(true))
	for index: int in current.deliveries.size():
		_schedule_emission(context, current.deliveries[index], str(index), 0, aim)
	_schedule_rules(context, "action_release", aim.target, {})
	_pump_if_idle(battle.core.tick)
	return true


func body_busy(owner: int) -> bool:
	return _pending.has(owner)


func body_windup(owner: int) -> bool:
	return not _pending.get(owner, {}).get("released", true)


func clear_buffer(owner: int) -> void:
	_buffered.erase(owner)


func interrupt(owner: int) -> void:
	_pending.erase(owner)
	clear_buffer(owner)


func cooldown_ticks(owner: int, slot: String) -> int:
	var current: Dictionary = _specs.get(owner, {}).get(slot, {})
	return maxi(0, int(_ready.get([owner, slot, current.get("card")], 0)) - _runner.get_ref().core.tick)


func adjust_cooldown(owner: int, kind: String, ticks: int) -> void:
	var battle: Variant = _runner.get_ref()
	for slot: String in _specs.get(owner, {}):
		var current: Dictionary = _specs[owner][slot]
		if current.kind == kind:
			var key := [owner, slot, current.card]
			if _ready.has(key):
				_ready[key] = maxi(battle.core.tick, int(_ready[key]) + ticks)


func has_work() -> bool:
	return not _roots.is_empty()


func body_slot(owner: int) -> String:
	var pending: Dictionary = _pending.get(owner, {})
	return "" if pending.is_empty() else _roots[pending.root].spec.slot


func actor_removed(owner: int) -> void:
	var battle: Variant = _runner.get_ref()
	for body: Dictionary in _pending.values():
		var aim: Dictionary = _roots[body.root].aim
		if aim.target == owner and battle.actors.has(owner):
			aim.point = battle.actors[owner].position
	interrupt(owner)
	_specs.erase(owner)
	_builds.erase(owner)
	for table: Dictionary in [_ready, _charges, _icd, _instances]:
		for key: Array in table.keys():
			if key[0] == owner:
				table.erase(key)


func update(tick: int) -> void:
	var battle: Variant = _runner.get_ref()
	for owner: int in _pending.keys():
		if not battle._alive(owner):
			interrupt(owner)
			continue
		var body: Dictionary = _pending[owner]
		if not body.released and not body.external and _roots[body.root].spec.kind != "charge" and tick >= body.release_tick:
			release(owner, body.root)
		if body.released and tick >= body.end:
			_pending.erase(owner)
		if not _pending.has(owner) and _buffered.has(owner):
			var request: Array = _buffered[owner]
			_buffered.erase(owner)
			begin(owner, request[0], request[1])
	_pump_if_idle(tick)
	for root: int in _roots.keys():
		var state: Dictionary = _roots[root]
		var body: Dictionary = _pending.get(state.spec.owner, {})
		if state.jobs == 0 and state.active == 0 and body.get("root") != root:
			_roots.erase(root)


func _pump_if_idle(tick: int) -> void:
	if _draining:
		return
	if tick != _last_tick:
		_last_tick = tick
		_ops = 0
		var ready: Array = _due.keys()
		ready.sort()
		for at: int in ready:
			if at <= tick:
				_batch.append_array(_due[at])
				_due.erase(at)
	_draining = true
	var index := 0
	while index < _batch.size() and _ops < int(limits.operations):
		var job: Array = _batch[index]
		index += 1
		_ops += 1
		_roots[job[0]].jobs -= 1
		job[1].callv(job[2])
	if index > 0:
		_batch = _batch.slice(index)
	if not _batch.is_empty() and _ops == int(limits.operations):
		_ops += 1
		deferred_frames += 1
	_draining = false


func _add(root: int, delay: int, work: Callable, args: Array) -> void:
	var job := [root, work, args]
	var state: Dictionary = _roots[root]
	state.jobs += 1
	if delay == 0:
		_batch.append(job)
	else:
		var tick: int = _runner.get_ref().core.tick + delay
		_due.get_or_add(tick, []).append(job)


func _child(context: Dictionary, event_id: String, instance := "", allowed := 0) -> Dictionary:
	var root: int = context.root
	var state: Dictionary = _roots[root]
	if state.failed:
		return {}
	var ancestors: Dictionary = context.ancestors.duplicate()
	if not instance.is_empty():
		var visits := int(ancestors.get(instance, 0))
		if visits > allowed:
			return {}
		ancestors[instance] = visits + 1
	var depth := int(context.depth) + 1
	if depth > int(limits.depth) or state.created >= int(limits.children):
		_fail(root, "depth" if depth > int(limits.depth) else "children")
		return {}
	state.created += 1
	return context.merged({"event_id": event_id, "parent": context.event_id, "depth": depth,
		"ancestors": ancestors, "effect_instance": instance}, true)


func _fail(root: int, limit: String) -> void:
	if _roots[root].failed:
		return
	_roots[root].failed = true
	failures += 1
	safety_failed.emit(root, limit)


static func _ticks(seconds: float) -> int:
	return ceili(seconds * HZ)


func _schedule_emission(context: Dictionary, delivery: Dictionary, label: String, delay: int, aim: Dictionary) -> void:
	var bursts := int(delivery.get("burst", 1))
	var channels := int(delivery.get("channel", 1))
	for cast_index: int in channels:
		for shot: int in bursts:
			var emission := label
			if channels > 1 or bursts > 1:
				emission += "/%d.%d" % [cast_index, shot]
			var next := _child(context, "emit/" + emission)
			if next.is_empty():
				return
			next.emission = emission
			var offset := cast_index * _ticks(delivery.get("channel_interval", 0.0)) + shot * _ticks(delivery.get("burst_interval", 0.0))
			_add(context.root, delay + offset, _emit, [next, delivery, aim])


func _emit(context: Dictionary, delivery: Dictionary, aim: Dictionary) -> void:
	var battle: Variant = _runner.get_ref()
	var state: Dictionary = _roots[context.root]
	var owner: int = state.spec.owner
	if not battle.actors.has(owner):
		return
	var g := _grant(owner, "delivery")
	var kind: String = delivery.kind
	if kind in TRAVEL or kind in FIELDS:
		var row := delivery.duplicate()
		var targets := [int(aim.target)]
		if kind in FIELDS:
			row.kind = "field"
			row.targets = {"radius": row.get("radius", 1.0)}
		else:
			row.action_kind = kind
			row.kind = "homing" if row.has("homing") else "straight"
			row.radius = float(row.get("radius", 1.0))
			if row.kind == "homing":
				targets = _select(battle, g, delivery, aim)
		for target: int in targets:
			if battle.spatial.counts().x >= int(limits.active):
				_fail(context.root, "active")
				return
			var flight := context
			if targets.size() > 1:
				flight = _child(context, context.event_id + "/target/" + str(target))
				if flight.is_empty():
					return
				flight.emission += "/target/" + str(target)
			var stub := {"source_id": owner, "target_id": target, "effect_id": state.spec.card}
			var event := aim.duplicate()
			event.point = aim.get("point", aim.origin)
			if kind == "projectile" and aim.has("socket_origin"):
				event.origin = aim.socket_origin
				if target != 0 and battle._alive(target):
					event.direction = (battle.actors[target].position - event.origin).normalized()
			state.active += 1
			if not battle.spatial.launch(g, stub, row, {}, event, battle.core.tick, [], true,
					{"contact": _contact.bind(flight, delivery, aim), "finished": _finished.bind(context.root)}):
				state.active -= 1
		return
	for target: int in _select(battle, g, delivery, aim):
		_contact(target, battle.actors[target].position, 0, context, delivery, aim)


func _finished(root: int) -> void:
	_roots[root].active -= 1


func _select(battle: Variant, g: Dictionary, delivery: Dictionary, aim: Dictionary) -> Array:
	var target: int = aim.target
	var kind: String = delivery.kind
	var reach: float = float(delivery.get("select_range", delivery.get("range", delivery.get("radius", 1.0))))
	var selector := {"kind": "radius", "team": "enemy", "radius": reach, "visible": true,
		"origin": aim.origin}
	if kind == "self":
		return [g.owner]
	if delivery.get("motion_contact", false) and target == 0 and not delivery.has("shape"):
		return []
	var targeted: bool = kind == "target" or delivery.has("homing")
	if targeted:
		if delivery.has("target_count") or delivery.has("selector") or target == 0 or not battle._alive(target):
			selector.kind = "point" if kind == "target" and target != 0 and not battle._alive(target) else "radius"
			if selector.kind == "point":
				selector.radius = float(delivery.get("radius", 1.0))
		else:
			selector.kind = "event.target"
	elif kind == "contact" and target != 0 and not delivery.has("shape"):
		selector.kind = "event.target"
		selector.radius = reach + float(battle.actors.get(target, {}).get("hit_radius", 0.0))
	elif kind in ["area", "impact_area"]:
		selector.kind = "point"
	else:
		selector.kind = "cone" if kind == "contact" else "radius"
	var shape: String = delivery.get("shape", "")
	if shape in ["cone", "line"] and selector.kind != "point" and not targeted:
		selector.kind = shape
	selector.angle_deg = delivery.get("angle", 90)
	selector.width = delivery.get("width", reach)
	var found: Array = battle._targets(g, target, selector, aim)
	if kind == "contact" and delivery.get("motion_contact", false) and selector.kind == "event.target" and not found.is_empty():
		var gap: Vector2 = battle.actors[target].position - aim.origin
		var body := float(battle.actors[target].get("hit_radius", 0))
		var edge := asin(clampf(body / maxf(gap.length(), 0.001), 0.0, 1.0))
		if gap.length() > body and absf(aim.direction.angle_to(gap)) > 0.5 * deg_to_rad(delivery.angle) + edge:
			return []
	if shape == "ring":
		var center: Vector2 = aim.get("point", aim.origin) if selector.kind == "point" else aim.origin
		found = found.filter(func(id: int) -> bool:
			return center.distance_to(battle.actors[id].position) >= float(delivery.get("inner_radius", reach * 0.5)))
	if targeted:
		var excluded: Array = delivery.get("bounce_used", [])
		found = found.filter(func(id: int) -> bool:
			return id not in excluded and (not delivery.has("consume_mark") or battle.mark_count(g.owner, id, "hunt") > 0))
		found.sort_custom(func(a: int, b: int) -> bool: return _preferred(battle, delivery, aim, g.owner, a, b))
		return found.slice(0, int(delivery.get("target_count", 1)))
	return found


static func _preferred(battle: Variant, delivery: Dictionary, aim: Dictionary, owner: int, a: int, b: int) -> bool:
	if delivery.get("selector") == "marked":
		var left_marked: bool = battle.mark_count(owner, a, "hunt") > 0
		var right_marked: bool = battle.mark_count(owner, b, "hunt") > 0
		if left_marked != right_marked:
			return left_marked
	if a == aim.target or b == aim.target:
		return a == aim.target
	var left: Dictionary = battle.actors[a]
	var right: Dictionary = battle.actors[b]
	if delivery.get("selector") == "lowest_hp" and left.hp != right.hp:
		return left.hp < right.hp
	var origin: Vector2 = aim.origin
	var da := origin.distance_squared_to(left.position)
	var db := origin.distance_squared_to(right.position)
	if da != db:
		return da < db
	var direction: Vector2 = aim.direction
	var aa := absf(direction.angle_to(left.position - origin))
	var ab := absf(direction.angle_to(right.position - origin))
	return aa < ab if aa != ab else a < b


func _contact(target: int, position: Vector2, pass_index: int, context: Dictionary, delivery: Dictionary, aim: Dictionary) -> void:
	var hits := int(delivery.get("multi_hit", 1))
	var ticks := int(delivery.get("tick", 1))
	for tick: int in ticks:
		for index: int in hits:
			var ordinal := (pass_index * ticks + tick) * hits + index
			var state: Dictionary = _roots[context.root]
			if not state.failed:
				state.created += 1
				if state.created > int(limits.children):
					_fail(context.root, "children")
			# A terminal hit belongs to an already-emitted delivery even after expansion stops.
			var next := context.merged({"ordinal": ordinal, "position": position,
				"parent": context.event_id, "depth": int(context.depth) + 1,
				"event_id": "%s/hit/%d/%d" % [context.emission, ordinal, target]}, true)
			_add(context.root, tick * _ticks(delivery.get("tick_interval", 0.0)), _hit, [next, target, delivery, aim])
	if pass_index == 0 and not delivery.kind in ["impact_area", "impact_field"]:
		_follow_contact(context, target, position, delivery, aim)


func _follow_contact(context: Dictionary, target: int, position: Vector2, delivery: Dictionary, aim: Dictionary) -> void:
	var battle: Variant = _runner.get_ref()
	var state: Dictionary = _roots[context.root]
	var at := aim.merged({"target": target, "point": position, "origin": position}, true)
	for index: int in state.spec.impact.size():
		_schedule_emission(context, state.spec.impact[index], "%s/impact/%d/%d" % [context.emission, target, index], 0, at)
	var split := int(delivery.get("split", 0))
	if split > 0 and not context.get("split_released", false):
		# Piercing continues on the parent and each branch. One projectile splits once.
		context.split_released = true
		for index: int in split:
			var angle := TAU * float(index + 1) / float(split + 1)
			if delivery.get("action_kind", "") == "projectile" or delivery.get("fork_spread", false):
				angle = deg_to_rad(26.0) * (index / 2 + 1) * (1 if index % 2 == 0 else -1)
			var child := delivery.duplicate()
			_inherit_single_shot(child)
			child.exclude = target
			_schedule_emission(context, child, "%s/split/%d/%d" % [context.emission, target, index], 0,
				at.merged({"direction": aim.direction.rotated(angle)}, true))
	var bounce := int(delivery.get("bounce", 0))
	if bounce > 0:
		var used: Array = delivery.get("bounce_used", []).duplicate()
		used.append(target)
		var candidates: Array = battle._targets(_grant(state.spec.owner, "delivery"), target,
			{"kind": "point", "team": "enemy", "radius": delivery.get("range", delivery.radius)}, at)
		for candidate: int in candidates:
			if candidate in used or delivery.get("bounce_selector") == "marked" and battle.mark_count(state.spec.owner, candidate, "hunt") == 0:
				continue
			var child := delivery.merged({"bounce": bounce - 1, "bounce_used": used}, true)
			if delivery.kind in TRAVEL:
				child.homing = 1.0
			_inherit_single_shot(child)
			var destination: Vector2 = battle.actors[candidate].position
			var jump := at.merged({"target": candidate, "point": destination, "socket_origin": position,
				"direction": (destination - position).normalized()}, true)
			_schedule_emission(context, child, "%s/bounce/%d" % [context.emission, candidate], 1, jump)
			break


static func _inherit_single_shot(delivery: Dictionary) -> void:
	for key: String in ["split", "burst", "channel"]:
		delivery.erase(key)


func _hit(context: Dictionary, target: int, delivery: Dictionary, aim: Dictionary) -> void:
	var battle: Variant = _runner.get_ref()
	var state: Dictionary = _roots[context.root]
	var current: Dictionary = state.spec
	var owner: int = current.owner
	if not battle.actors.has(owner) or not battle._alive(target):
		return
	var id := [context.root, context.emission, context.ordinal, target, state.owner]
	if state.hits.has(id):
		duplicates += 1
		return
	state.hits[id] = true
	var is_basic: bool = current.kind == "basic"
	var source := "summon" if state.owner != owner else ("basic" if is_basic else "skill")
	var axes := {"source": source, "delivery": AXES.get(delivery.kind, "burst"),
		"time": "lasting" if delivery.kind in FIELDS or delivery.has("tick") else "instant"}
	var target_category: String = battle.actors[target].get("category", "")
	if not target_category.is_empty():
		axes.target = target_category
	if delivery.get("lens_bonus", false):
		axes.delivery = "burst"
	var attack: float = battle.core.basic_amount(state.attack, owner, target, current.card)
	var amount: float = attack * current.mv * float(delivery.get("mv_scale", 1.0))
	var motion_contact := bool(delivery.get("motion_contact", false))
	var effect_id: String = "blade_%d" % int(aim.blade_stage) if motion_contact and delivery.kind == "contact" and aim.has("blade_stage") else current.card
	var damage_scale := float(aim.get("weapon_damage_scale", 1.0)) + float(current.get("artifact_damage_add", 0.0))
	var hit := {"source_id": owner, "target_id": target, "owner_id": state.owner,
		"hit_id": id, "amount": amount * damage_scale * _multiplier(current.bonuses, axes),
		"effect_id": effect_id, "attack_type": state.attack_type, "basic": is_basic,
		"axes": axes, "action_context": context, "aim_target_id": aim.target, "mark_damage_base": attack,
		"delivery_origin": aim.get("socket_origin", aim.origin),
		"fork_trace": delivery.has("split") or str(context.emission).contains("/split/") or str(context.emission).contains("/bounce/"),
		"hit_placement": "socket" if delivery.kind in TRAVEL else ("point" if delivery.kind in FIELDS or delivery.kind in ["area", "impact_area"] else "contact"),
		"motion_contact": motion_contact, "blade_stage": aim.get("blade_stage", 0),
		"contact_knock": float(delivery.get("knockback", 0.0)) * aim.direction}
	var result: Dictionary = battle.strike(hit, Callable(), true)
	context.hit = hit.merged(result, true)
	context.hit.erase("action_context")
	resolved.emit(id, context.duplicate(true), result.duplicate(true))
	if result.actual > 0:
		if delivery.has("consume_mark"):
			battle.apply_action_op(_grant(owner, "thunder_chain"), target,
				{"op": "mark_consume", "mark": "hunt", "damage_per_stack_mv": delivery.consume_mark}, hit)
		_schedule_rules(context, "hit", target, result)
		if result.critical:
			_schedule_rules(context, "critical", target, result)
		if result.has("kill_credit_id"):
			_schedule_rules(context, "kill", target, result)
		_schedule_rules(context, "received", owner, result, _specs.get(target, {}).get("basic", {}))


static func _multiplier(bonuses: Array, axes: Dictionary) -> float:
	var multiplier := 1.0
	for axis: String in axes:
		var sum := 0.0
		var strongest := {}
		for bonus: Dictionary in bonuses:
			if bonus.axis != axis or bonus.category != axes[axis]:
				continue
			var value: float = bonus.value
			if bonus.get("stack", "add") == "max":
				var key: String = bonus.get("group", axis)
				strongest[key] = maxf(value, strongest.get(key, -INF))
			else:
				sum += value
		for value: float in strongest.values():
			sum += value
		multiplier *= 1.0 + sum
	return maxf(0.0, multiplier)


func _schedule_rules(context: Dictionary, phase: String, target: int, result: Dictionary,
		receiver: Variant = null) -> void:
	var state: Dictionary = _roots[context.root]
	var battle: Variant = _runner.get_ref()
	var current: Dictionary = state.spec if receiver == null else receiver
	if current.is_empty():
		return
	var owner: int = current.owner
	for rule: Dictionary in current.rules:
		if rule.when != phase or rule.unit == "kill" and not result.has("kill_credit_id"):
			continue
		var instance := "%d/%s" % [owner, rule.instance]
		var proc := [instance, rule.unit]
		if rule.unit in ["target", "kill"]:
			proc.append(target)
		if rule.unit == "hit":
			proc.append(context.event_id)
		var icd_key := [owner, rule.instance]
		if state.proc.has(proc) or battle.core.tick < int(_icd.get(icd_key, 0)):
			continue
		var g := _grant(owner, rule.instance)
		var event: Dictionary = context.hit.merged({"point": context.position, "target_id": target,
			"aim_target_id": state.aim.target, "direction": state.aim.direction}, true)
		var selector: Dictionary = rule.get("target", {"kind": "self"} if target == 0 else {"kind": "event.target"}).duplicate()
		if phase == "kill" or phase == "action_release":
			selector.get_or_add("alive", false)
		var selected: Array = battle._targets(g, target, selector, event)
		selected = selected.filter(func(id: int) -> bool: return battle.action_condition(g, rule, id, event))
		if selected.is_empty():
			continue
		if not Rng.chance(float(rule.get("chance", 100)), battle.core.seed_value, 0, context.root,
				instance + context.event_id, owner, target, phase):
			continue
		var children := int(rule.get("children", 1))
		var next := _child(context, "%s/%s" % [context.event_id, instance], instance, int(rule.get("reentry", 0)))
		if next.is_empty():
			continue
		state.proc[proc] = true
		_icd[icd_key] = battle.core.tick + _ticks(rule.get("icd", 0.0))
		event.action_context = next
		for id: int in selected:
			for index: int in rule.get("do", []).size():
				var operation: Dictionary = rule["do"][index]
				var cause := _child(context, "%s/op/%d/%d" % [next.event_id, index, id],
					instance, int(rule.get("reentry", 0)))
				if cause.is_empty():
					return
				_add(context.root, 0, _run_op, [g, operation, id, event, cause])
		if rule.has("delivery"):
			for index: int in children:
				_schedule_emission(next, rule.delivery, "%s/%d" % [next.event_id, index], 0,
					state.aim.merged({"origin": context.position, "point": context.position, "target": target}, true))


func _run_op(g: Dictionary, op: Dictionary, target: int, event: Dictionary, context: Dictionary) -> void:
	var battle: Variant = _runner.get_ref()
	if battle.actors.has(g.owner) and battle.actors.has(target):
		var input := event.merged({"action_context": context}, true)
		battle.apply_action_op(g, target, op, input)


func effect_strike(g: Dictionary, id: int, hit: Dictionary, event: Dictionary) -> void:
	var context: Dictionary = event.action_context
	var state: Dictionary = _roots[context.root]
	var battle: Variant = _runner.get_ref()
	var next := _child(context, context.event_id + "/damage/" + str(id))
	if next.is_empty():
		return
	next.emission = next.event_id
	hit.action_context = next
	var identity := [next.root, next.emission, 0, id, battle.actors[g.owner].get("owner_id", g.owner)]
	hit.hit_id = identity
	if state.hits.has(identity):
		duplicates += 1
		return
	state.hits[identity] = true
	var result: Dictionary = battle.strike(hit, Callable(), true)
	next.hit = hit.merged(result, true)
	next.hit.erase("action_context")
	resolved.emit(identity, next.duplicate(true), result.duplicate(true))
	if result.actual > 0:
		_schedule_rules(next, "hit", id, result)
		if result.has("kill_credit_id"):
			_schedule_rules(next, "kill", id, result)


func _grant(owner: int, instance: String) -> Dictionary:
	var key := [owner, instance]
	if not _instances.has(key):
		_instances[key] = _next_instance
		_next_instance -= 1
	return {"owner": owner, "rank": 1, "slot": _instances[key],
		"def": {"ability": instance, "levels": {"1": {}}}}

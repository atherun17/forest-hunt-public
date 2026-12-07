extends RefCounted
## Pooled, deterministic deliveries. Actor queries and damage stay on the runner boundary.

const Formula := preload("res://mb/effect_formula.gd")
const PARAMETERS := {"straight": ["speed", "range", "radius"], "homing": ["speed", "range", "radius"],
	"pierce": ["speed", "range", "radius"], "return": ["speed", "range", "radius"],
	"field": ["duration", "interval"]}
const HZ := 60

signal launched(id: int, kind: String, position: Vector2)
signal impacted(id: int, target: int, position: Vector2, actual: float)
signal action_delivery_moved(id: int, kind: String, position: Vector2, radius: float)
signal action_delivery_ended(id: int)

var _actors: Dictionary
var _nearby: Callable
var _eligible: Callable
var _targets: Callable
var _strike: Callable
var _active := {}
var _pool: Array[Dictionary] = []
var _next_id := 1


func _init(actors: Dictionary, nearby: Callable, eligible: Callable, targets: Callable, strike: Callable) -> void:
	_actors = actors
	_nearby = nearby
	_eligible = eligible
	_targets = targets
	_strike = strike


func counts() -> Vector2i:
	return Vector2i(_active.size(), _pool.size())


# A copy of presentation metadata keeps pooled delivery state private.
func presentation(id: int) -> Dictionary:
	var entry: Dictionary = _active.get(id, {})
	if entry.is_empty():
		return {}
	var view := {"kind": entry.kind, "direction": entry.direction, "range": entry.get("range", 0.0),
		"ability": entry.hit.effect_id, "action_kind": entry.mode.get("action_kind", ""), "returning": entry.returning}
	if entry.has("final_radius"):
		view.final_radius = entry.final_radius
	return view


func first_contact(id: int, target: int) -> bool:
	var entry: Dictionary = _active.get(id, {})
	if entry.is_empty():
		return false
	var shown: Dictionary = entry.get_or_add("shown_contacts", {})
	if shown.has(target):
		return false
	shown[target] = true
	return true


func remove_actor(id: int) -> void:
	for delivery: Dictionary in _active.values():
		if delivery.hit.source_id == id:
			delivery.cancelled = true
		if delivery.target == id:
			delivery.target = 0


func disjoint(target: int) -> void:
	for delivery: Dictionary in _active.values():
		if delivery.kind == "homing" and delivery.target == target:
			delivery.cancelled = true


func launch(g: Dictionary, hit: Dictionary, spec: Dictionary, ctx: Dictionary, event: Dictionary,
		tick: int, key: Array, after_death: bool, hooks: Dictionary = {}) -> bool:
	var kind: String = spec.kind
	var values := {}
	for name: String in PARAMETERS[kind]:
		var value: Variant = Formula.read(spec[name], ctx)
		if not Formula.number(value) or value <= 0:
			return false
		values[name] = float(value)
	if spec.has("final_radius"):
		var final_radius: Variant = Formula.read(spec.final_radius, ctx)
		if not Formula.number(final_radius) or final_radius < 0:
			return false
		values.final_radius = float(final_radius)
	var owner: int = hit.source_id
	if not _actors.has(owner):
		return false
	var selector: Dictionary = spec.get("targets", {}).duplicate()
	if kind == "field":
		var radius: Variant = Formula.read(selector.radius, ctx)
		if not Formula.number(radius) or radius <= 0:
			return false
		selector.radius = radius
		selector.kind = "point"
		if selector.has("count"):
			var count: Variant = Formula.read(selector.count, ctx)
			if not Formula.number(count) or count < 1:
				return false
			selector.count = count
	selector.get_or_add("team", "enemy")
	selector.get_or_add("alive", true)
	var target: int = hit.target_id
	var origin: Vector2 = event.get("origin", _actors[owner].position)
	var target_position: Vector2 = _actors.get(target, {}).get("position", origin)
	var direction := Vector2.ZERO
	if kind == "field":
		match spec.get("anchor", "point"):
			"point":
				if not event.get("point") is Vector2 or not event.point.is_finite():
					return false
				origin = event.point
			"target": origin = target_position
	else:
		var point: Variant = event.get("point", target_position)
		var destination: Vector2 = point if point is Vector2 else target_position
		var aim: Variant = event.get("direction", destination - origin)
		direction = aim if aim is Vector2 else destination - origin
		if direction.is_zero_approx():
			direction = _actors[owner].get("facing", Vector2.RIGHT)
		if not direction.is_finite() or direction.is_zero_approx():
			return false

	var entry: Dictionary = _pool.pop_back() if not _pool.is_empty() else {}
	entry.assign(values)
	entry.merge({"id": _next_id, "g": g, "hit": hit, "key": key, "target": target, "kind": kind,
		"position": origin, "direction": direction.normalized(), "visited": {}, "returning": false,
		"cancelled": false, "after_death": after_death})
	entry.selector = selector
	entry.hooks = hooks
	entry.pass_index = 0
	entry.contacts = 0
	entry.pivot = origin
	entry.origin_direction = direction.normalized()
	entry.mode = spec if not hooks.is_empty() else {}
	if kind == "field":
		var interval := maxi(1, ceili(values.interval * HZ))
		entry.merge({"due": tick + interval, "interval_ticks": interval, "end": tick + ceili(values.duration * HZ)})
	else:
		entry.remaining = values.range
	_active[_next_id] = entry
	_next_id += 1
	launched.emit(entry.id, kind, origin)
	if not hooks.is_empty():
		action_delivery_moved.emit(entry.id, kind, origin, float(values.get("radius", selector.get("radius", 0))))
	return true


func update(tick: int, lineage: Array) -> void:
	# A hit may schedule another effect. It starts moving on the next tick.
	for id: int in _active.keys():
		var entry: Dictionary = _active[id]
		var live: bool = not entry.cancelled and _actors.has(entry.hit.source_id)
		if live:
			live = _field(entry, tick, lineage) if entry.kind == "field" else _flight(entry, lineage)
		if not live or entry.cancelled:
			_active.erase(id)
			if not entry.hooks.is_empty():
				entry.hooks.finished.call()
				action_delivery_ended.emit(id)
			entry.clear()
			_pool.append(entry)


func _field(entry: Dictionary, tick: int, lineage: Array) -> bool:
	if tick > entry.end:
		return false
	if tick >= entry.due:
		entry.due += entry.interval_ticks
		var event := {"point": entry.position}
		for target: int in _targets.call(entry.g, entry.target, entry.selector, event):
			_impact(entry, target, lineage)
			if entry.cancelled:
				return false
		entry.pass_index += 1
	return tick < entry.end


func _flight(entry: Dictionary, lineage: Array) -> bool:
	var origin: Vector2 = entry.position
	var distance := minf(entry.remaining, entry.speed / HZ)
	if entry.returning:
		var owner_delta: Vector2 = _actors[entry.hit.source_id].position - origin
		distance = minf(distance, owner_delta.length())
		entry.direction = owner_delta.normalized()
	elif entry.kind == "homing" and _eligible.call(entry.g, entry.target, entry.selector):
		var target_delta: Vector2 = _actors[entry.target].position - origin
		if not target_delta.is_zero_approx():
			entry.direction = target_delta.normalized()
	if distance <= 0:
		return false
	var finish: Vector2 = origin + entry.direction * distance
	var contacts: Array
	if entry.mode.has("orbit"):
		var orbit: float = entry.mode.orbit
		var angle: float = (entry.range - entry.remaining) / orbit
		var radial: Vector2 = entry.origin_direction.orthogonal() * orbit
		var center: Vector2 = entry.pivot + radial
		finish = center - radial.rotated(angle + distance / orbit)
		contacts = _orbit_contacts(entry, center, -radial.rotated(angle), distance / orbit)
	else:
		contacts = _contacts(entry, origin, finish, distance)
	for contact: Array in contacts:
		var target: int = contact[1]
		if not _eligible.call(entry.g, target, entry.selector):
			continue
		entry.visited[target] = true
		entry.contacts += 1
		_impact(entry, target, lineage)
		if entry.cancelled:
			return false
		if entry.hooks.is_empty():
			if entry.kind in ["straight", "homing"]:
				return false
		elif not entry.mode.has("return") and entry.contacts >= int(entry.mode.get("pierce", 1)):
			return false
	entry.position = finish
	if not entry.hooks.is_empty():
		action_delivery_moved.emit(entry.id, entry.kind, finish, entry.radius)
	entry.remaining = maxf(0, entry.remaining - distance)
	if entry.returning:
		return entry.remaining > 0.00001 and not finish.is_equal_approx(_actors[entry.hit.source_id].position)
	if entry.remaining > 0.00001:
		return true
	if entry.kind == "return" or entry.mode.has("return"):
		entry.returning = true
		entry.pass_index += 1
		entry.mode = entry.mode.duplicate()
		entry.mode.erase("orbit")
		entry.remaining = entry.range
		entry.visited.clear()
		return true
	return false


func _orbit_contacts(entry: Dictionary, center: Vector2, start: Vector2, sweep: float) -> Array:
	var orbit := start.length()
	var width: float = entry.radius
	var contacts := []
	for id: int in _nearby.call(center, orbit + width):
		if not _can_contact(entry, id):
			continue
		var offset: Vector2 = _actors[id].position - center
		var reach := offset.length()
		if absf(reach - orbit) > width:
			continue
		if reach == 0 or (offset - start).length() <= width:
			contacts.append([0.0, id])
			continue
		var tolerance := acos(clampf((orbit * orbit + reach * reach - width * width) / (2.0 * orbit * reach), -1.0, 1.0))
		var along := fposmod(start.angle_to(offset) - tolerance, TAU)
		if along <= sweep:
			contacts.append([along, id])
	contacts.sort_custom(_closer)
	return contacts


static func _closer(a: Array, b: Array) -> bool:
	return a[1] < b[1] if a[0] == b[0] else a[0] < b[0]


func _can_contact(entry: Dictionary, id: int) -> bool:
	return not entry.visited.has(id) and id != entry.mode.get("exclude", 0) \
		and (entry.kind != "homing" or id == entry.target) and _eligible.call(entry.g, id, entry.selector)


func _contacts(entry: Dictionary, origin: Vector2, finish: Vector2, distance: float) -> Array:
	var direction: Vector2 = entry.direction
	var width: float = entry.radius
	var wave := entry.has("final_radius")
	var travelled: float = entry.range - entry.remaining
	var start_radius := width
	var end_radius := width
	if wave:
		start_radius = lerpf(width, entry.final_radius, travelled / entry.range)
		end_radius = lerpf(width, entry.final_radius, (travelled + distance) / entry.range)
	var contacts := []
	for id: int in _nearby.call(origin.lerp(finish, 0.5), distance * 0.5 + maxf(start_radius, end_radius)):
		if not _can_contact(entry, id):
			continue
		var delta: Vector2 = _actors[id].position - origin
		var along := delta.dot(direction)
		var across := absf(delta.cross(direction))
		if wave:
			# The source wave uses a cross-section at each distance, with flat end caps.
			if along >= 0 and along <= distance and across <= lerpf(start_radius, end_radius, along / distance):
				contacts.append([along, id])
			continue
		if across > width:
			continue
		var half_chord := sqrt(maxf(0, width * width - across * across))
		if along + half_chord >= 0 and along - half_chord <= distance:
			contacts.append([maxf(0, along - half_chord), id])
	contacts.sort_custom(_closer)
	return contacts


func _impact(entry: Dictionary, target: int, lineage: Array) -> void:
	if not entry.hooks.is_empty():
		entry.hooks.contact.call(target, _actors[target].position, entry.pass_index)
		return
	var key := [entry.key[0], entry.key[1], target]
	if key in lineage or not _eligible.call(entry.g, target, entry.selector):
		return
	lineage.append(key)
	var hit: Dictionary = entry.hit.duplicate()
	hit.target_id = target
	var position: Vector2 = _actors[target].position
	var result: Dictionary = _strike.call(hit, Callable(), entry.after_death)
	lineage.pop_back()
	if result.actual > 0:
		impacted.emit(entry.id, target, position, result.actual)

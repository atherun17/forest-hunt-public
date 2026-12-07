extends RefCounted
## One scripted displacement per actor. All ground moves share the runner's spatial index.
const HZ := 60

var _actors: Dictionary
var _move: Callable
var _accept: Callable
var _active := {}


func _init(actors: Dictionary, move: Callable, accept: Callable) -> void:
	_actors = actors
	_move = move
	_accept = accept


func active(id: int) -> bool:
	return _active.has(id)


func height(id: int) -> float:
	return _active.get(id, {}).get("altitude", 0.0)


func clear(id: int) -> void:
	_active.erase(id)


func start(owner: int, id: int, op: Dictionary, v: Dictionary, event: Dictionary, tick: int) -> bool:
	var from: Vector2 = _actors[id].position
	var target: int = event.get("target_id", 0)
	var aim: Vector2 = event.get("point", _actors.get(target, {}).get("position", from))
	var center: Vector2 = event.get("point", _actors[owner].position)
	var facing: Vector2 = _actors[owner].get("facing", Vector2.RIGHT)
	var to := aim
	var bypass: bool = op.get("ignore_collision", false)
	match op.op:
		"blink":
			to = from.move_toward(aim, maxf(v.distance, 0.0))
			var accepted: Vector2 = _accept.call(id, to, bypass)
			if accepted.is_equal_approx(from):
				return false
			clear(id)
			_move.call(id, accepted)
			return true
		"knockback":
			var away := (from - center).normalized()
			if away.is_zero_approx():
				away = facing.normalized()
			to = from + away * maxf(v.distance, 0.0)
		"pull":
			var toward := (center - from).normalized()
			var range := maxf(v.get("stop_range", 0.0), 0.0)
			var separation := from.distance_to(center)
			if separation < range:
				return false
			var distance: float = maxf(v.distance, 0.0)
			if not op.get("overshoot", false):
				distance = minf(distance, maxf(0.0, separation - range))
			to = from + toward * distance
	var duration: float = v.get("seconds", 0.0)
	var interval := maxf(0.0, v.get("interval", 0.0))
	if not to.is_finite() or duration < 0.0:
		return false
	var tracked := 0
	if op.op == "dash":
		if op.get("track_target", false):
			if target == id or not _actors.has(target) or _actors[target].hp <= 0:
				return false
			tracked = target
		if v.speed <= 0.0 or (tracked == 0 and from.is_equal_approx(to)):
			return false
	if op.op != "dash" and duration == 0.0:
		var accepted: Vector2 = _accept.call(id, to, bypass)
		if accepted.is_equal_approx(from):
			return false
		clear(id)
		_move.call(id, accepted)
		return true
	_active[id] = {"kind": op.op, "start": tick, "from": from, "to": to, "duration": duration,
		"altitude": 0.0, "height": maxf(0.0, v.get("height", 0.0)), "rise": maxf(0.0, v.get("rise", 0.0)),
		"hold": maxf(0.0, v.get("hold", 0.0)), "bypass": bypass, "interval": interval, "step": 0,
		"speed": v.get("speed", 0.0), "stop_range": maxf(v.get("stop_range", 0.0), 0.0),
		"target": tracked}
	return true


func update(tick: int) -> void:
	for id: int in _active.keys():
		if not _actors.has(id) or _actors[id].hp <= 0:
			clear(id)
			continue
		var m: Dictionary = _active[id]
		var seconds := float(tick - m.start) / HZ
		if m.kind == "dash":
			_dash(id, m, seconds)
		else:
			_displace(id, m, seconds)


func _displace(id: int, m: Dictionary, seconds: float) -> void:
	var progress := minf(seconds / m.duration, 1.0)
	var ground_progress := progress
	if m.interval > 0.0:
		var steps := maxi(1, floori(m.duration / m.interval + 0.000001))
		ground_progress = minf(float(floori(seconds / m.interval + 0.000001)) / steps, 1.0)
	var destination: Vector2 = m.from.lerp(m.to, ground_progress)
	if m.kind == "leap":
		m.altitude = _altitude(m, seconds, progress)
	if not destination.is_equal_approx(_actors[id].position):
		_move.call(id, _accept.call(id, destination, m.bypass))
	if progress >= 1.0:
		clear(id)


func _dash(id: int, m: Dictionary, seconds: float) -> void:
	var destination: Vector2 = m.to
	if m.target != 0:
		if not _actors.has(m.target) or _actors[m.target].hp <= 0:
			clear(id)
			return
		destination = _actors[m.target].position
	var interval: float = m.interval if m.interval > 0.0 else 1.0 / HZ
	var step := floori(seconds / interval + 0.000001)
	var distance: float = m.speed * interval * (step - m.step)
	if distance <= 0.0:
		return
	m.step = step
	var from: Vector2 = _actors[id].position
	var remaining := maxf(0.0, from.distance_to(destination) - m.stop_range)
	var accepted: Vector2 = _accept.call(id, from.move_toward(destination, minf(remaining, distance)), m.bypass)
	_move.call(id, accepted)
	if remaining <= distance or accepted.is_equal_approx(from):
		clear(id)


static func _altitude(m: Dictionary, seconds: float, progress: float) -> float:
	if m.rise <= 0.0:
		return m.height * 4.0 * progress * (1.0 - progress)
	if seconds < m.rise:
		return m.height * seconds / m.rise
	var descent: float = m.rise + m.hold
	if seconds <= descent:
		return m.height
	return m.height * maxf(0.0, (m.duration - seconds) / maxf(0.000001, m.duration - descent))

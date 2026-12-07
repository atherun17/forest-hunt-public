extends RefCounted

const Bosses := preload("res://bosses.gd")
const Enemies := preload("res://enemies.gd")
const LONG_WARNING := 0.45
const GUARD_LEAD := 0.42
const EDGE_MARGIN := 0.12


static func plane(at: Vector3) -> Vector2:
	return Vector2(at.x, at.z)


static func world(at: Vector2) -> Vector3:
	return Vector3(at.x, 0.0, at.y)


static func collect(game) -> Array[Dictionary]:
	var areas: Array[Dictionary] = []
	for boss in game.bosses.active:
		if boss.cast.get("stage", "") in ["warning", "attack"]:
			_add_boss(areas, boss)
	for foe in game.pack:
		if foe is Enemies.Foe and foe.hp > 0.0 and not foe.is_queued_for_deletion():
			_add_foe(areas, foe)
	return areas


static func _add_boss(areas: Array[Dictionary], boss) -> void:
	var cast: Dictionary = boss.cast
	var row: Dictionary = cast.row
	var warning: bool = cast.stage == "warning"
	var until := maxf(0.0, float(row.telegraph_sec) - float(cast.time)) if warning else -1.0
	var area := {"source": cast.group.get_instance_id(), "until": until,
		"origin": plane(cast.origin), "axis": plane(cast.dir).normalized()}
	match row.id:
		"moonlit_charge", "briar_lunge":
			areas.append(area.merged({"shape": "lane", "length": row.charge_distance_m,
				"width": row.get("lane_half_width_m", Bosses.CHARGE_HALF_WIDTH)}))
		"briar_howl":
			areas.append(area.merged({"shape": "disc", "radius": row.radius_m}))
		"lunar_shockwave":
			for angle: float in cast.axes:
				var yaw: float = boss.rotation.y + angle
				areas.append(area.merged({"shape": "fan", "axis": Vector2(sin(yaw), cos(yaw)),
					"radius": row.range_m, "angle": cast.lobe_half}, true))
		"thorny_snare", "ancient_rune_burst":
			var burst: bool = row.id == "ancient_rune_burst"
			for i in range(int(cast.get("next_rune", 0)), cast.points.size()):
				# Each rune has its own impact time. Unstruck rune floors stay unsafe.
				var impact := until
				if burst:
					impact = float(i) * Bosses.RUNE_INTERVAL
					impact += until if warning else -float(cast.time)
				areas.append(area.merged({"shape": "disc", "origin": plane(cast.points[i]),
					"radius": row.rune_radius_m if burst else row.zone_radius_m, "until": impact}, true))


static func _add_foe(areas: Array[Dictionary], foe: Enemies.Foe) -> void:
	if foe.melee_attack or not is_instance_valid(foe.lane):
		return
	var warning := foe.mood == Enemies.Mood.WARN and foe.lane.visible
	var area := {"source": foe.get_instance_id(), "origin": plane(foe.position),
		"defender": foe.attack_target, "axis": plane(foe.line), "until": foe.windup_left if warning else -1.0}
	match foe.kind:
		"charging_stag", "briar_wolf":
			if (warning and float(foe.stats.dash_telegraph_sec) >= LONG_WARNING) or foe.mood == Enemies.Mood.DASH:
				areas.append(area.merged({"shape": "lane", "length": foe.charge_left,
					"width": foe.lane.scale.x * Enemies.LANE_HALF_WIDTH}))
		"horn_boar", "spore_puff":
			if warning or foe.mood == Enemies.Mood.ACTIVE:
				areas.append(area.merged({"shape": "disc", "radius": foe.lane.scale.x}))
		"corrupted_rune_knight":
			if warning or foe.mood == Enemies.Mood.SLASH:
				areas.append(area.merged({"shape": "fan", "radius": Enemies.SLASH_REACH,
					"angle": Enemies.SLASH_HALF_ANGLE}))


static func contains(area: Dictionary, point: Vector2, padding := 0.0) -> bool:
	return _clearance(area, point) <= padding


static func clearance(areas: Array[Dictionary], point: Vector2) -> float:
	var result := INF
	for area: Dictionary in areas:
		result = minf(result, _clearance(area, point))
	return result


static func imminent(areas: Array[Dictionary], point: Vector2) -> bool:
	for area: Dictionary in areas:
		if area.until >= -0.001 and area.until <= GUARD_LEAD and contains(area, point):
			return true
	return false


static func _clearance(area: Dictionary, point: Vector2) -> float:
	var offset: Vector2 = point - area.origin
	match area.shape:
		"lane":
			var axis: Vector2 = area.axis
			var along := offset.dot(axis)
			var cross := absf(offset.cross(axis))
			var edge := Vector2(maxf(-along, along - float(area.length)), cross - float(area.width))
			return Vector2(maxf(0.0, edge.x), maxf(0.0, edge.y)).length() + minf(0.0, maxf(edge.x, edge.y))
		"fan":
			var axis: Vector2 = area.axis
			var radius: float = area.radius
			var angle: float = area.angle
			var theta := absf(axis.angle_to(offset))
			if theta <= angle:
				return maxf(offset.length() - radius, -offset.length() * sin(angle - theta))
			var side := axis.rotated(angle if axis.cross(offset) >= 0.0 else -angle) * radius
			return offset.distance_to(Geometry2D.get_closest_point_to_segment(offset, Vector2.ZERO, side))
	return offset.length() - float(area.radius)


## Find a short exit that is still outside the warnings after map collision.
## If all exits are blocked, move only when the worst overlap improves.
static func exit_point(areas: Array[Dictionary], from: Vector2, body_radius: float,
		clamp_point: Callable) -> Vector2:
	var padding := body_radius + EDGE_MARGIN
	var best := from
	var best_clearance := clearance(areas, from)
	if best_clearance > padding:
		return from
	for distance in range(1, 21):
		var safe_distance := INF
		var safe := from
		for ray in 16:
			var direction := Vector2.RIGHT.rotated(TAU * ray / 16.0)
			var probe: Vector2 = clamp_point.call(from + direction * (0.5 * distance))
			# Reject routes that cross a separate warning or start into a wall.
			var next: Vector2 = clamp_point.call(from.move_toward(probe, 0.18))
			if next.is_equal_approx(from):
				continue
			var crosses := false
			for area: Dictionary in areas:
				if not contains(area, from, padding) and (
						contains(area, next, padding) or contains(area, from.lerp(probe, 0.5), padding)):
					crosses = true
					break
			if crosses:
				continue
			var gap := clearance(areas, probe)
			if gap > padding and from.distance_squared_to(probe) < safe_distance:
				safe_distance = from.distance_squared_to(probe)
				safe = probe
			if gap > best_clearance and clearance(areas, next) >= clearance(areas, from) - 0.01:
				best_clearance = gap
				best = probe
		if safe_distance < INF:
			return safe
	return best

extends RefCounted

# Shared screen-edge directional indicator helpers for camp_hud.gd and wave_hud.gd:
# 1. Elongated 4-point dart arrow (tip-to-tail length >= 2x perpendicular width, notched tail)
#    so diagonal directions are never visually misread as pointing backward.
# 2. Unified HUD no-go zone avoidance (top-left HP/Nexus/Sanctuary, top-center clock/preview,
#    top-right kills/pause/minimap/call/recall, bottom-center skills/level, bottom-left/right touch).


# Orthographic projection preserves the screen direction even beyond the near plane.
# Use the camera viewport center so asymmetric safe insets only affect placement.
static func offscreen_direction(control: Control, camera: Camera3D, world_pos: Vector3, inset: float) -> Vector2:
	var inv := control.get_global_transform_with_canvas().affine_inverse()
	var local := inv * camera.unproject_position(world_pos)
	var behind := camera.is_position_behind(world_pos)
	if not behind and Rect2(Vector2.ZERO, control.size).grow(-inset).has_point(local):
		return Vector2.ZERO
	var center := inv * camera.get_viewport().get_visible_rect().get_center()
	var dir := local - center
	if behind and camera.projection != Camera3D.PROJECTION_ORTHOGONAL:
		dir = -dir
	return dir.normalized() if dir.length_squared() >= 0.001 else Vector2.LEFT


# 4-point notched dart polygon pointing strictly along `dir`:
# [tip, left_wing, tail_notch, right_wing].
# Default ratio: half_width = length * 0.24 -> length / full_width = 1 / 0.48 = 2.08x (>= 2x).
static func dart_points(center: Vector2, dir: Vector2, length: float, half_width := -1.0) -> PackedVector2Array:
	var d := dir.normalized() if dir.length_squared() > 0.000001 else Vector2.RIGHT
	var hw := half_width if half_width > 0.0 else (length * 0.24)
	var perp := Vector2(-d.y, d.x)
	var tip := center + d * (length * 0.56)
	var tail_base := center - d * (length * 0.44)
	var notch := center - d * (length * 0.16)
	return PackedVector2Array([
		tip,
		tail_base + perp * hw,
		notch,
		tail_base - perp * hw,
	])


# All field HUD & touch exclusion rects in local HUD coordinates.
static func no_go_rects(viewport_size: Vector2) -> Array[Rect2]:
	var sx := viewport_size.x
	var sy := viewport_size.y
	return [
		# Top-left: hero HP (16..316, 14..70), Nexus HP (16..240, 78..116), Sanctuary (248..384, 78..116), stage plate (124..160), rage (168..192)
		Rect2(0.0, 0.0, 392.0, 196.0),
		# Top-center: wave clock (cx-170..cx+170, 14..58) + preview strip / goal line (58..92)
		Rect2(sx * 0.5 - 224.0, 0.0, 448.0, 96.0),
		# Top-right: kills (sx-227..sx-75), pause circle (sx-67..sx-21), minimap (82..198), wave call (206..268), recall (276..332)
		Rect2(sx - 234.0, 0.0, 234.0, 340.0),
		# Bottom-center: skill slots (cx-124..cx+116, sy-100..sy-44), level badge (sy-38..sy-14), XP bar (sy-8..sy)
		Rect2(sx * 0.5 - 140.0, sy - 110.0, 280.0, 110.0),
		# Bottom-left: touch stick zone (r=82 at 96, sy-96)
		Rect2(0.0, sy - 196.0, 196.0, 196.0),
		# Bottom-right: touch awaken / dash / sword circles
		Rect2(sx - 380.0, sy - 306.0, 380.0, 306.0),
	]


# Find the nearest free anchor to the ray's intersection with the safe perimeter.
# ext_min and ext_max describe the complete marker relative to its icon center.
static func safe_anchor(viewport_size: Vector2, dir: Vector2, ext_min: Vector2, ext_max: Vector2,
		margin := Vector2(8.0, 8.0), occupied: Array[Rect2] = [], edge_only := false) -> Vector2:
	var min_p := ext_min + margin
	var max_p := viewport_size - ext_max - margin
	if max_p.x < min_p.x or max_p.y < min_p.y:
		return Vector2.INF
	var center := (viewport_size * 0.5).clamp(min_p, max_p)
	var d := dir.normalized() if dir.length_squared() > 0.000001 else Vector2.LEFT
	var tx := ((max_p.x - center.x) / d.x) if d.x > 0.001 else (((min_p.x - center.x) / d.x) if d.x < -0.001 else INF)
	var ty := ((max_p.y - center.y) / d.y) if d.y > 0.001 else (((min_p.y - center.y) / d.y) if d.y < -0.001 else INF)
	var ideal := (center + d * minf(tx, ty)).clamp(min_p, max_p)
	var zones := no_go_rects(viewport_size)
	zones.append_array(occupied)
	# Expand each zone by the marker footprint and a gap, leaving a point placement problem.
	var blocked: Array[Rect2] = []
	var xs: Array[float] = [ideal.x]
	var ys: Array[float] = [ideal.y]
	if edge_only:
		xs.append_array([min_p.x, max_p.x])
		ys.append_array([min_p.y, max_p.y])
	for zone in zones:
		var padded := zone.grow(4.0)
		var exclusion := Rect2(padded.position - ext_max, padded.size + ext_min + ext_max)
		blocked.append(exclusion)
		for x in [exclusion.position.x, exclusion.end.x]:
			if x >= min_p.x and x <= max_p.x:
				xs.append(x)
		for y in [exclusion.position.y, exclusion.end.y]:
			if y >= min_p.y and y <= max_p.y:
				ys.append(y)
	if _anchor_clear(ideal, blocked):
		return ideal
	# The closest point outside the exclusions lies on a zone boundary or at
	# the intersection of two boundaries, including boundaries near corners.
	var best := Vector2.INF
	var best_dist := INF
	for x in xs:
		for y in ys:
			if edge_only and x != min_p.x and x != max_p.x and y != min_p.y and y != max_p.y:
				continue
			var candidate := Vector2(x, y)
			var dist := ideal.distance_squared_to(candidate)
			if dist < best_dist and _anchor_clear(candidate, blocked):
				best = candidate
				best_dist = dist
	return best


static func _anchor_clear(anchor: Vector2, blocked: Array[Rect2]) -> bool:
	for rect in blocked:
		if anchor.x > rect.position.x and anchor.x < rect.end.x and anchor.y > rect.position.y and anchor.y < rect.end.y:
			return false
	return true

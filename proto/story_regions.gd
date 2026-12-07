extends RefCounted
## The expedition uses a snapshot. Progress earned in the field changes the next expedition.
const Map := preload("res://field_map.gd")
const TABLE := preload("res://data/regions.json")
const BORG_EDITION_LIMIT := 1
const NEXT_STORY_KEY := "ui.regions.next_story"
const SEALED_CHAMBER_KEY := "port.stages.seal_room.name"
static var rows: Array = TABLE.data.regions
var count: int
var next_story_name_key := ""

func _init(open_count := 1, playable_limit := 0) -> void:
	var limit := rows.size() if playable_limit == 0 else playable_limit
	count = clampi(open_count, 1, limit)
	if count == limit and limit < rows.size():
		next_story_name_key = rows[count].name_key

static func index_at(uv: Vector2) -> int:
	if Map.contains(Map.MEADOW, uv):
		return 0
	return 1 if uv.length_squared() < float(rows[1].outer) ** 2 else 2


static func name_at(uv: Vector2) -> String:
	return rows[index_at(uv)].name_key

static func count_for_stage(stage_id: String) -> int:
	for index in rows.size():
		if rows[index].id == stage_id:
			return index + 1
	return 0

static func next_unlocked(open_count: int, event: String, target: String) -> bool:
	if open_count >= rows.size():
		return false
	var rule: Dictionary = rows[open_count].unlock
	return rule.event == event and rule.target == target

func radius() -> float:
	# Meadow uses its box for access and this extent only for radial callers.
	if count == 1:
		return Map.MEADOW.end.length()
	return float(rows[count - 1].outer)

func allows(uv: Vector2) -> bool:
	return Map.contains(Map.BOUNDS, uv) and (count == rows.size() or index_at(uv) < count)


func near_story_frontier(uv: Vector2, distance: float) -> bool:
	return not next_story_name_key.is_empty() and not Map.contains(Map.MEADOW.grow(-distance), uv)


func gate(_index: int) -> Vector2:
	return Map.RAID_GATE


func clamp_position(pos: Vector3, margin: float) -> Vector3:
	var point := Map.clamp_world(pos, margin)
	var uv := Map.local(point)
	if count == 1:
		var meadow := Map.MEADOW.grow(-margin)
		uv = uv.clamp(meadow.position, meadow.end)
	elif count < rows.size():
		uv = uv.limit_length(radius() - margin)
	point = Map.world(uv)
	point.y = pos.y
	return point


# One perimeter for the world curtain and radar. The legacy second perimeter
# ends where it meets the western edge of the field.
func frontier_path() -> PackedVector2Array:
	if count == 1:
		var low := Map.MEADOW.position
		var high := Map.MEADOW.end
		return PackedVector2Array([low, Vector2(high.x, low.y), high, Vector2(low.x, high.y), low])
	if count == rows.size():
		return PackedVector2Array()
	var points := PackedVector2Array()
	var boundary := radius()
	var angle := acos(Map.BOUNDS.position.x / boundary)
	for i in 193:
		points.append(Vector2.from_angle(lerpf(-angle, angle, float(i) / 192.0)) * boundary)
	return points


static func tint(index: int, category: String) -> Vector3:
	var rgb: Array = rows[index][category]
	return Vector3(rgb[0], rgb[1], rgb[2])

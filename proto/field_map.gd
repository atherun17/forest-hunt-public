extends RefCounted

# U is screen-right/east and V is screen-down/south, both measured from the hearth.
# The 400 m square is centered east of the hearth; gameplay coordinates stay hearth-relative.

const ACROSS_N := Vector3(18, 0, -12) / 21.633308
const DOWN_N := Vector3(12, 0, 18) / 21.633308
const HALF := Vector2(200.0, 200.0)
const CENTER := Vector2(135.0, 0.0)
const BOUNDS := Rect2(CENTER - HALF, HALF * 2.0)
const MEADOW := Rect2(-34.0, -48.0, 99.0, 107.0)
const HERO_MARGIN := 0.6
const CAMERA_OFFSET := Vector3(12, 15, 18)
const FOCUS_HEIGHT := 0.65
const PHONE_ASPECT := 20.0 / 9.0
const BASE_ORTHO_HEIGHT := 12.2
const CAMERA_SHAKE_MARGIN := 0.18
const GROUND_TILT := sqrt(CAMERA_OFFSET.x ** 2 + CAMERA_OFFSET.z ** 2) / CAMERA_OFFSET.y
const GROUND_STRETCH := sqrt(1.0 + GROUND_TILT ** 2)
const GROUND_AIM := FOCUS_HEIGHT * GROUND_TILT
const CAMERA_HALF := HALF - Vector2(PHONE_ASPECT * BASE_ORTHO_HEIGHT * 0.5 + CAMERA_SHAKE_MARGIN,
	(BASE_ORTHO_HEIGHT * 0.5 + CAMERA_SHAKE_MARGIN) * GROUND_STRETCH)

const CAMP := Vector2.ZERO
const NEXUS_RADIUS := 1.2	# central Nexus obstacle; hero kites 360 deg around it
const CAMP_RADIUS := NEXUS_RADIUS	# alias for melee/bolt hit radius on the Nexus
const SANCTUARY_RADIUS := 18.0
const TOWER_COLLIDER_RADIUS := 0.55

const RAID_GATE := Vector2(34.0, -23.0)
const RAID_GATE_SIZE := Vector2(20.0, 16.0)
const RAID_ENTRY := Rect2(RAID_GATE - RAID_GATE_SIZE * 0.5, RAID_GATE_SIZE)
const RAID_GATE_ID := 0
const RAID_GATE_KEY := "ui.wave.gates.northeast"
const GATES: Array[Vector2] = [RAID_GATE] # Saved gate IDs use index 0.
const RAID_ROAD_HALF := 2.2

const WATCHTOWERS: Array[Vector2] = [
	Vector2(9.3, -15.4), Vector2(13.0, -12.45),
	Vector2(16.5, -7.2), Vector2(17.8, -2.7),
]

const LAIR := Vector2(47.0, -40.0)
const LAIR_RADIUS := 5.5
const LAIR_LEASH := 15.0
const PREY_NEST := Vector2(58.0, 52.0)
const PREY_NEST_RADII := Vector2(5.6, 5.2)
const TRAIL_SITES: Array[Vector2] = [
	Vector2(-24, -7), Vector2(-13, -26), Vector2(12, -33), Vector2(54, -18),
	Vector2(30, 33), Vector2(1, 40), Vector2(-25, 24), Vector2(43, 49),
]

const CREEP_CAMPS := preload("res://data/creep_camps.json")
const REGION_TABLE := preload("res://data/regions.json")
const TOWN_TABLE := preload("res://data/town_map.json")
const CREEP_ROAD_CLEARANCE := 8.0
const CREEP_FORMATION_EDGE := 1.0
const CHIEF_DENS: Array[Vector2] = [
	Vector2(119, 135), Vector2(-53, -147), Vector2(76, 68),
]
static var creep_rules: Dictionary = CREEP_CAMPS.data
static var creep_sites: Array[Dictionary] = _load_creep_sites()
static var CREEP_SPOTS: Array[Vector2] = _creep_positions()
static var INNER_SPOT_COUNT: int = creep_sites.filter(func(site): return site.region == 0).size()


static func hunt_count(spot: int) -> int:
	return int(creep_sites[spot].band.count)


static func _load_creep_sites() -> Array[Dictionary]:
	var sites: Array[Dictionary] = []
	for region in REGION_TABLE.data.regions.size():
		var id: String = REGION_TABLE.data.regions[region].id
		for row: Array in creep_rules.regions.get(id, []):
			var uv := Vector2(row[1], row[2])
			var band_index := 0
			for index in creep_rules.bands.size():
				if uv.length_squared() >= float(creep_rules.bands[index].min_distance_m) ** 2:
					band_index = index
			var band: Dictionary = creep_rules.bands[band_index]
			sites.append({"id": id + "/" + str(row[0]), "region": region, "uv": uv,
				"tier": band_index + 1, "band": band})
	return sites


static func _creep_positions() -> Array[Vector2]:
	var positions: Array[Vector2] = []
	for site in creep_sites:
		positions.append(site.uv)
	return positions


static func creep_footprint(spot: int) -> float:
	return float(creep_sites[spot].band.home_radius_m) + CREEP_FORMATION_EDGE


static func creep_overlaps_building(uv: Vector2, footprint: float, row: Dictionary) -> bool:
	if not row.has("size"):
		return false # The central wardstone is already covered by the sanctuary radius.
	var center := Vector2(row.position[0], row.position[1])
	var size := Vector2(row.size[0], row.size[1])
	var collision := Vector2(row.collision[0], row.collision[1])
	var half := size.max(collision) * 0.5
	var at := (uv - center).rotated(deg_to_rad(float(row.yaw)))
	return at.distance_squared_to(at.clamp(-half, half)) <= footprint * footprint


static func creep_site_is_clear(uv: Vector2, footprint: float, tower_range: float) -> bool:
	if not contains(BOUNDS, uv, footprint) or uv.length() < SANCTUARY_RADIUS + footprint:
		return false
	if in_raid_lane(uv, maxf(footprint, CREEP_ROAD_CLEARANCE - RAID_ROAD_HALF)):
		return false
	for tower in WATCHTOWERS:
		if uv.distance_to(tower) <= tower_range + footprint:
			return false
	var town: Dictionary = TOWN_TABLE.data
	for row: Dictionary in town.places + town.decor.houses:
		if row.id != "hearth" and creep_overlaps_building(uv, footprint, row):
			return false
	return true


static func contains(bounds: Rect2, uv: Vector2, margin := 0.0) -> bool:
	var pad := Vector2.ONE * margin
	var low := bounds.position + pad
	var high := bounds.end - pad
	return uv.x >= low.x and uv.x <= high.x and uv.y >= low.y and uv.y <= high.y


static func in_raid_lane(uv: Vector2, pad := 0.0) -> bool:
	if RAID_ENTRY.grow(pad).has_point(uv):
		return true
	return uv.distance_to(Geometry2D.get_closest_point_to_segment(uv, CAMP, RAID_GATE)) < RAID_ROAD_HALF + pad


static func creep_tier(spot: int) -> int:
	return int(creep_sites[spot].tier)


static func world(p: Vector2) -> Vector3:
	return ACROSS_N * p.x + DOWN_N * p.y


static func local(p: Vector3) -> Vector2:
	return Vector2(p.dot(ACROSS_N), p.dot(DOWN_N))


static func inside(p: Vector3, margin := 0.0) -> bool:
	return contains(BOUNDS, local(p), margin)


static func clamp_world(p: Vector3, margin := 0.0) -> Vector3:
	var inset := BOUNDS.grow(-margin)
	var point := world(local(p).clamp(inset.position, inset.end))
	point.y = p.y
	return point


static func camera_focus(hero: Vector3, aspect := PHONE_ASPECT, ortho_height := BASE_ORTHO_HEIGHT,
		offset := CAMERA_OFFSET, aim_height := FOCUS_HEIGHT) -> Vector3:
	var tilt := Vector2(offset.x, offset.z).length() / offset.y
	var stretch := sqrt(1.0 + tilt * tilt)
	var ground_shift := aim_height * tilt
	var limits := HALF - Vector2(ortho_height * aspect * 0.5 + CAMERA_SHAKE_MARGIN,
		(ortho_height * 0.5 + CAMERA_SHAKE_MARGIN) * stretch)
	var l := local(hero)
	l.x = clampf(l.x, CENTER.x - limits.x, CENTER.x + limits.x)
	l.y = clampf(l.y, -limits.y + ground_shift, limits.y + ground_shift)
	return world(l)


static func camp_world() -> Vector3:
	return world(CAMP)


static func lair_world() -> Vector3:
	return world(LAIR)


# Use the authored building extent, including houses just outside the ward.
static func push_out_town(game, point: Vector3, radius: float) -> Vector3:
	var town = game.get("town")
	return town.push_out(point, radius) if town != null and town.has_method("push_out") else point

extends Node3D
## North-island layout fixture. Open this scene or instance it with preview_camera off.

const FieldMap := preload("res://field_map.gd")
const Waterline := preload("res://reed_demo/reed_waterline.gdshader")
const WaterSurface := preload("res://reed_demo/reed_surface.gdshader")
const Vapour := preload("res://reed_demo/reed_vapour.gdshader")
const DeadTree := preload("res://assets/third_party/quaternius_nature/dead_tree.glb")
const ASSET_ROOT := "res://assets/terrain/reed/"
const GRID := 4.0
const WATER_Y := 0.025
const CHANNEL_WIDTH := 1.2
const BRIDGE_WIDTH := 4.0
const MAP_MIN := Vector2(44, -116)
const MAP_MAX := Vector2(192, 36)
const MASK_SUBDIVISIONS := 4
const OVERVIEW := Vector2(113, -45)
const BRIDGE_VIEW := Vector2(106, -22.5)
const COMBAT_VIEW := Vector2(111.5, -36.5)
const HERO_START := Vector2(110.5, -36.0)
const POOL := Vector2(126, -62)
const POOL_RADIUS := 6.0
const BRIDGE_NORTH := Vector2(104, -31)
const BRIDGE_SOUTH := Vector2(104, -13)
const NORTH_RIVER_WIDTH := 8.0
# Source: docs/map/zones-v1.json, reedwood, north river, fog pool, aqueduct, and paths.
const ISLAND := [Vector2(73, -56), Vector2(86, -74), Vector2(106, -84), Vector2(128, -84),
	Vector2(142, -80), Vector2(150, -66), Vector2(150, 44), Vector2(148, 64),
	Vector2(136, 80), Vector2(116, 90), Vector2(94, 88), Vector2(80, 76), Vector2(73, 56),
	Vector2(73, -56)]
const NORTH_RIVER := [Vector2(70, -22), Vector2(92, -20), Vector2(112, -24),
	Vector2(132, -28), Vector2(153, -30)]
const AQUEDUCT := [Vector2(176, -96), Vector2(160, -92), Vector2(140, -88),
	Vector2(126, -88), Vector2(126, -68)]
const NORTH_PATH := [Vector2(92, 19), BRIDGE_SOUTH, BRIDGE_NORTH,
	Vector2(116, -44), Vector2(134, -58), Vector2(142, -68)]
const POOL_SPUR := [Vector2(116, -44), Vector2(113, -53),
	Vector2(115, -60), Vector2(118.7, -64)]
# Shallow rainwater sits on the walkable island. x/z centre and two radii in metres.
const PUDDLES: Array[Vector4] = [
	Vector4(100.0, -33.4, 3.4, 1.8), Vector4(115.9, -32.5, 3.7, 1.7),
	Vector4(119.5, -38.3, 2.0, 2.8), Vector4(107.0, -43.3, 3.1, 1.7),
	Vector4(96.0, -13.1, 3.4, 1.6), Vector4(111.3, -14.2, 2.8, 1.7),
	Vector4(91.5, -47.6, 5.0, 2.8), Vector4(98.0, -50.2, 2.5, 2.0),
	Vector4(120.0, -55.6, 2.4, 1.7), Vector4(135.5, -64.8, 3.0, 1.8),
	Vector4(102.0, -66.8, 4.9, 2.2), Vector4(143.5, -44.0, 3.6, 2.5),
	Vector4(138.0, -12.6, 6.2, 3.2), Vector4(87.0, -7.0, 3.1, 2.4),
]
const APPROACH_WIDTH := 2.5
const BANK_DRAIN := Rect2(Vector2(110.7, -33.5), Vector2(CHANNEL_WIDTH, 10.0))

const GROUND_MUD := [&"mud_a", &"mud_b", &"mud_c"]
const GROUND_GRASS := [&"grass_a", &"grass_b"]
const GROUND_EDGE := [&"mud_edge", &"mud_corner_in", &"mud_corner_out", &"mud_end"]
const SHORE := [&"shore_straight", &"shore_inner", &"shore_outer"]
const WATER := [&"water_a", &"water_b"]
const STONES := [&"rock_a", &"rock_b", &"rock_c"]
const LILIES := [&"lily_a", &"lily_b"]
const POSTS := [&"post_a", &"post_b"]

@export var preview_camera := true
@export var preview_size := 54.0
@export var scatter_seed := 9406

var camera: Camera3D
var missing: Array[String] = []
var counts: Dictionary = {}
var bridge_spans: Array[Rect2] = []
var channel_sections: Array[Vector3] = []
var _pieces: Dictionary = {}
var _batches: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _patch_noise := FastNoiseLite.new()
var _mask: Texture2D
var _island := PackedVector2Array(ISLAND)
var _environment: Environment


func _ready() -> void:
	_rng.seed = scatter_seed
	_patch_noise.seed = scatter_seed
	_patch_noise.frequency = 0.17
	_load_all_pieces()
	if not missing.is_empty():
		push_error("Reed layout requires imported pieces: " + ", ".join(missing))
		return
	var mask_image := _build_mask()
	_mask = ImageTexture.create_from_image(mask_image)
	_tile_terrain(mask_image)
	_lay_bridge()
	_lay_aqueduct()
	_plant_banks()
	_place_details()
	_dress_puddles()
	_flush_batches()
	_add_water_mist()
	_add_pool_spill()
	_light_scene()
	camera = Camera3D.new()
	camera.name = "ReviewCamera"
	add_child(camera)
	frame(OVERVIEW, preview_size)
	camera.current = preview_camera


static func point(at: Vector2, height := 0.0) -> Vector3:
	return Vector3(at.x, height, at.y)


func frame(at: Vector2, height := FieldMap.BASE_ORTHO_HEIGHT) -> void:
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.size = height
	camera.far = 230.0
	var focus := to_global(point(at, FieldMap.FOCUS_HEIGHT))
	var reach := maxf(1.0, height / 23.0)
	camera.global_position = focus + global_basis.orthonormalized() * FieldMap.CAMERA_OFFSET * reach
	camera.look_at(focus, global_basis.y)
	var extra_distance := FieldMap.CAMERA_OFFSET.length() * (reach - 1.0)
	_environment.fog_depth_begin = 26.0 + extra_distance
	_environment.fog_depth_end = 80.0 + extra_distance


static func _distance_to_route(at: Vector2, route: Array) -> float:
	var best := INF
	for i in range(1, route.size()):
		var nearest := Geometry2D.get_closest_point_to_segment(at, route[i - 1], route[i])
		best = minf(best, at.distance_squared_to(nearest))
	return sqrt(best)


func water_depth(at: Vector2) -> float:
	var from_edge := _distance_to_route(at, ISLAND)
	var outside := -from_edge if Geometry2D.is_point_in_polygon(at, _island) else from_edge
	# Erode long banks while leaving the surveyed bridge approaches in place.
	outside += _patch_noise.get_noise_2dv(at * 0.39) * 7.8 + _patch_noise.get_noise_2dv(at * 1.4) * 1.85
	var erosion := _patch_noise.get_noise_2dv(at * 0.83) * 2.6 + _patch_noise.get_noise_2dv(at * 2.8) * 0.67
	var river := NORTH_RIVER_WIDTH * 0.5 - _distance_to_route(at, NORTH_RIVER)
	river += erosion * smoothstep(2.0, 5.0, absf(at.x - BRIDGE_NORTH.x))
	var pool_delta := at - POOL
	var pool := POOL_RADIUS - pool_delta.length()
	var angle := pool_delta.angle()
	pool += (sin(angle * 3.0) * 0.65 + sin(angle * 7.0) * 0.48) * smoothstep(0.2, 2.0, absf(pool_delta.x))
	return maxf(outside, maxf(river, pool))


func is_walkable(at: Vector2) -> bool:
	var on_bridge := absf(at.x - BRIDGE_NORTH.x) <= BRIDGE_WIDTH * 0.5 \
		and at.y >= BRIDGE_NORTH.y and at.y <= BRIDGE_SOUTH.y
	return on_bridge or water_depth(at) <= 0.0


func _path_distance(at: Vector2) -> float:
	return minf(_distance_to_route(at, NORTH_PATH), _distance_to_route(at, POOL_SPUR))


func _puddle_depth(at: Vector2, puddle: Vector4) -> float:
	var delta := at - Vector2(puddle.x, puddle.y)
	var radii := Vector2(puddle.z, puddle.w)
	var distance := (1.0 - (delta / radii).length()) * minf(radii.x, radii.y)
	return distance + _patch_noise.get_noise_2dv(at * 2.2) * 0.77


func _nearest_puddle(at: Vector2, margin := 0.0) -> float:
	var best := -INF
	for puddle in PUDDLES:
		if absf(at.x - puddle.x) <= puddle.z + margin + 1.0 and absf(at.y - puddle.y) <= puddle.w + margin + 1.0:
			best = maxf(best, _puddle_depth(at, puddle))
	return best


func _build_mask() -> Image:
	var span := Vector2i((MAP_MAX - MAP_MIN) * MASK_SUBDIVISIONS)
	var bytes := PackedByteArray()
	bytes.resize(span.x * span.y * 3)
	var offset := 0
	for row in span.y:
		for col in span.x:
			var at := MAP_MIN + (Vector2(col, row) + Vector2(0.5, 0.5)) / MASK_SUBDIVISIONS
			var depth := water_depth(at)
			var route := 1.0 - smoothstep(APPROACH_WIDTH * 0.5, 2.6, _path_distance(at))
			bytes[offset] = roundi(clampf(0.5 + depth * 0.18, 0.0, 1.0) * 255)
			bytes[offset + 1] = roundi(route * 255)
			offset += 3
	# Stamp local pools separately so their number does not multiply the map scan.
	for puddle in PUDDLES:
		var center := Vector2(puddle.x, puddle.y) - MAP_MIN
		var extent := Vector2(puddle.z, puddle.w) + Vector2.ONE * 2.0
		var lo := Vector2i((center - extent) * MASK_SUBDIVISIONS).clamp(Vector2i.ZERO, span)
		var hi := Vector2i((center + extent) * MASK_SUBDIVISIONS).min(span)
		for row in range(lo.y, hi.y):
			for col in range(lo.x, hi.x):
				var at := MAP_MIN + (Vector2(col, row) + Vector2(0.5, 0.5)) / MASK_SUBDIVISIONS
				var value := roundi(clampf(0.5 + _puddle_depth(at, puddle) * 0.18, 0.0, 1.0) * 255)
				var index := (row * span.x + col) * 3
				if value > bytes[index]:
					bytes[index] = value
					bytes[index + 2] = 255
	return Image.create_from_data(span.x, span.y, false, Image.FORMAT_RGB8, bytes)


func _load_all_pieces() -> void:
	var names := GROUND_MUD + GROUND_GRASS + GROUND_EDGE + SHORE + WATER + STONES + LILIES + POSTS
	names.append_array([&"water_bed", &"reed_low", &"reed_mid", &"reed_tall", &"reed_patch_low",
		&"reed_patch_mid", &"channel_straight", &"channel_corner", &"channel_t", &"channel_end",
		&"bridge_narrow", &"bridge_broken", &"bridge_corner", &"boardwalk_4m", &"ferry_bridge_6m",
		&"stone_causeway_6m", &"driftwood"])
	for id: StringName in names:
		var path := ASSET_ROOT + String(id) + ".glb"
		if not ResourceLoader.exists(path, "PackedScene"):
			missing.append(path)
			continue
		var scene := load(path) as PackedScene
		var asset := scene.instantiate() as Node3D
		var meshes: Array[Dictionary] = []
		_collect_meshes(asset, Transform3D.IDENTITY, meshes)
		asset.free()
		if meshes.is_empty():
			missing.append(path + " (no mesh)")
		else:
			_pieces[id] = meshes


func _collect_meshes(node: Node3D, parent_pose: Transform3D, meshes: Array[Dictionary]) -> void:
	var pose := parent_pose * node.transform
	if node is MeshInstance3D and node.mesh != null:
		meshes.append({"mesh": node.mesh, "pose": pose})
	for child in node.get_children():
		if child is Node3D:
			_collect_meshes(child, pose, meshes)


func _put(id: StringName, at: Vector2, height := 0.0, yaw := 0.0,
		dimensions := Vector3.ONE, layer := -1) -> void:
	var pose := Transform3D(Basis(Vector3.UP, yaw).scaled_local(dimensions), point(at, height))
	var key := Vector2i(_pieces.keys().find(id), layer)
	if not _batches.has(key):
		_batches[key] = {"name": id, "layer": layer, "poses": []}
	_batches[key].poses.append(pose)
	counts[id] = int(counts.get(id, 0)) + 1


func _tile_terrain(mask: Image) -> void:
	for z in range(int(MAP_MIN.y), int(MAP_MAX.y), int(GRID)):
		for x in range(int(MAP_MIN.x), int(MAP_MAX.x), int(GRID)):
			var at := Vector2(x + GRID * 0.5, z + GRID * 0.5)
			# Include the neighbouring pixels sampled by the shader at the tile seams.
			var origin := Vector2i((Vector2(x, z) - MAP_MIN) * MASK_SUBDIVISIONS)
			var lo := (origin - Vector2i.ONE).max(Vector2i.ZERO)
			var hi := (origin + Vector2i.ONE * (int(GRID) * MASK_SUBDIVISIONS + 1)).min(mask.get_size())
			var has_land := false
			var has_water := false
			for v in range(lo.y, hi.y):
				for u in range(lo.x, hi.x):
					if mask.get_pixel(u, v).r > 0.5:
						has_water = true
					else:
						has_land = true
					if has_water and has_land:
						break
				if has_water and has_land:
					break
			var depth := water_depth(at)
			var yaw := _rng.randi_range(0, 3) * PI * 0.5
			if has_land:
				var dry: Array = GROUND_MUD
				if absf(depth) <= 2.8:
					dry = SHORE
					# Shore maps put their dry side along +X, towards the dry bank.
					var east := water_depth(at + Vector2.RIGHT)
					var west := water_depth(at + Vector2.LEFT)
					var south := water_depth(at + Vector2.DOWN)
					var north := water_depth(at + Vector2.UP)
					var dry_side := Vector2(west - east, north - south)
					yaw = roundf(-dry_side.angle() / (PI * 0.5)) * PI * 0.5
				elif _path_distance(at) > 2.6:
					var patch := _patch_noise.get_noise_2dv(at * 0.55)
					if patch > 0.06:
						dry = GROUND_GRASS
					elif patch > -0.16:
						dry = GROUND_EDGE
				_put(dry[_rng.randi_range(0, dry.size() - 1)], at, 0.0, yaw, Vector3.ONE, 0)
			if has_water:
				_put(&"water_bed", at, 0.0, 0.0, Vector3.ONE, 2)
				_put(WATER[_rng.randi_range(0, 1)], at, 0.0, _rng.randi_range(0, 3) * PI * 0.5, Vector3.ONE, 1)


func _lay_bridge() -> void:
	for z in range(int(BRIDGE_NORTH.y), int(BRIDGE_SOUTH.y), int(GRID)):
		var length := minf(GRID, BRIDGE_SOUTH.y - z)
		var at := Vector2(BRIDGE_NORTH.x, z + length * 0.5)
		bridge_spans.append(Rect2(at.x - BRIDGE_WIDTH * 0.5, z, BRIDGE_WIDTH, length))
		_put(&"boardwalk_4m", at, 0.15, 0.0, Vector3(1.0, 1.0, length / GRID))


func _lay_aqueduct() -> void:
	# Keep the old watercourse on its actual bearings. Straight modules are fitted
	# within each leg; the last piece ends at the north rim of the pool.
	var elbow: Vector2 = AQUEDUCT[3]
	_put(&"channel_corner", elbow, 0.0, -PI * 0.5)
	for i in range(1, AQUEDUCT.size()):
		var start: Vector2 = AQUEDUCT[i - 1]
		var finish: Vector2 = AQUEDUCT[i]
		var direction := start.direction_to(finish)
		if i == 3:
			finish -= direction * 2.0
		if i == 4:
			start += direction * 2.0
		var n := ceili(start.distance_to(finish) / GRID)
		var span := start.distance_to(finish) / n
		var yaw := atan2(direction.x, direction.y)
		for j in n:
			var at := start.lerp(finish, (j + 0.5) / n)
			channel_sections.append(point(at))
			_put(&"channel_straight", at, 0.0, yaw, Vector3(1, 1, span / GRID))
	# A short bank drain puts a 1.2 m trough and the 4 m deck in the same review frame.
	_put(&"channel_straight", Vector2(111.3, -29.5))
	_put(&"channel_straight", Vector2(111.3, -25.5))
	_put(&"channel_end", Vector2(111.3, -33.5))
	for i in 4:
		_put(&"post_b", POOL + Vector2(0.85 * (-1.0 if i % 2 == 0 else 1.0), -6.04 - (i / 2) * 0.72), -0.22,
			float(i), Vector3(0.7, 0.68, 0.7))


func _add_pool_spill() -> void:
	var lip := point(AQUEDUCT[-1], 0.76)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var material := ShaderMaterial.new()
	material.shader = preload("res://reed_demo/reed_spill.gdshader")
	material.render_priority = 1
	surface.set_material(material)
	# Below the lip the stream travels forward and falls. Give its edges room to fray.
	for row in 4:
		for col in 8:
			for corner: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1),
					Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]:
				var u := (col + corner.x) / 8.0
				var t := (row + corner.y) / 4.0
				var x := (u - 0.5) * (1.05 + 0.21 * t) + 0.02 * sin(u * 18.0) * t
				var y := (WATER_Y - lip.y) * t * t
				surface.set_uv(Vector2(u, t))
				surface.add_vertex(lip + Vector3(x, y, t * (0.53 + 0.05 * sin(u * 32.0))))
	surface.generate_normals()
	var spill := MeshInstance3D.new()
	spill.name = "PoolSpill"
	spill.mesh = surface.commit()
	spill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(spill)


func _keep_clear(at: Vector2) -> bool:
	return at.distance_to(Vector2(AQUEDUCT[-1]) + Vector2(0.0, 0.5)) < 2.4 or _path_distance(at) < 1.85 or BANK_DRAIN.grow(0.65).has_point(at) or (
		absf(at.x - BRIDGE_NORTH.x) < 2.9 and at.y > -34.5 and at.y < -10.0)


func _plant_banks() -> void:
	# Choose clump centres by water distance. Bare gaps between clumps reveal the shore.
	for z in range(int(MAP_MIN.y), int(MAP_MAX.y), 3):
		for x in range(int(MAP_MIN.x), int(MAP_MAX.x), 3):
			var at := Vector2(x + _rng.randf_range(0.1, 2.9), z + _rng.randf_range(0.1, 2.9))
			var depth := maxf(water_depth(at), _nearest_puddle(at, 3.0))
			if depth < -2.0 or depth > 1.0 or _keep_clear(at) or _patch_noise.get_noise_2dv(at * 0.57) < -0.11:
				continue
			var near_lane := at.distance_to(COMBAT_VIEW) < 12.0 or _path_distance(at) < 4.0
			for j in _rng.randi_range(4, 9):
				var root_at := at + Vector2(_rng.randfn(0.0, 1.0), _rng.randfn(0.0, 0.57))
				var wet := maxf(water_depth(root_at), _nearest_puddle(root_at, 3.0))
				if _keep_clear(root_at) or absf(wet + 0.4) > 1.9:
					continue
				var reed := &"reed_patch_low" if near_lane or j % 4 == 0 else &"reed_patch_mid"
				if not near_lane and j % 5 == 0:
					reed = &"reed_tall"
				var width := _rng.randf_range(0.94, 1.48)
				var height := _rng.randf_range(0.72, 1.08)
				_put(reed, root_at, -0.05, _rng.randf_range(0, TAU), Vector3(width, height, width))


func _place_details() -> void:
	for i in 1400:
		var at := Vector2(_rng.randf_range(70.0, 156.0), _rng.randf_range(-88.0, 17.0))
		var depth := water_depth(at)
		var yaw := _rng.randf_range(0.0, TAU)
		if BANK_DRAIN.grow(0.38).has_point(at) or (
			absf(at.x - BRIDGE_NORTH.x) < 2.7 and at.y > -34.0 and at.y < -10.0):
			continue
		if depth > 0.3 and depth < 2.3 and _rng.randf() < 0.47:
			_put(LILIES[i % LILIES.size()], at, WATER_Y, yaw)
		elif absf(depth) < 1.1 and _rng.randf() < 0.19:
			_put(STONES[i % STONES.size()], at, minf(0.0, -depth * 0.17), yaw)
		elif depth < -0.2 and depth > -4.8 and _path_distance(at) > 1.8 and _rng.randf() < 0.19:
			_put(STONES[i % STONES.size()], at, 0.0, yaw)
	for at: Vector2 in [Vector2(96.7, -23.1), Vector2(110.1, -23.5), Vector2(121.3, -64.4),
			Vector2(129.7, -58.5), Vector2(135.8, -78.0), Vector2(111.3, -49.6), Vector2(90, -48)]:
		_put(&"driftwood", at, WATER_Y if water_depth(at) > 0.0 else 0.0, _rng.randf_range(0, TAU))
	for at: Vector2 in [Vector2(101.3, -30.8), Vector2(106.7, -30.7), Vector2(101.3, -13.3),
			Vector2(106.7, -13.5), Vector2(111.5, -26.2), Vector2(97.5, -19.1)]:
		_put(POSTS[_rng.randi_range(0, 1)], at, -0.12, _rng.randf_range(0, TAU))


func _dress_puddles() -> void:
	for puddle in PUDDLES:
		var center := Vector2(puddle.x, puddle.y)
		for i in 15:
			var angle := _rng.randf_range(0, TAU)
			var radius := _rng.randf_range(0.27, 1.08)
			var at := center + Vector2(cos(angle) * puddle.z, sin(angle) * puddle.w) * radius
			if _keep_clear(at):
				continue
			var scale_xz := _rng.randf_range(0.23, 0.68)
			# Most crowns remain below the transparent surface, a few break it at the rim.
			var height := lerpf(0.055, 0.29, smoothstep(0.65, 1.0, radius))
			_put(STONES[i % 3], at, -0.04, angle, Vector3(scale_xz, height, scale_xz))
	# Water-worn shelves and driftwood at selected bends frame the crossing.
	for site: Vector2 in [Vector2(97.2, -25.4), Vector2(109.0, -18.9), Vector2(114.5, -28.3),
			Vector2(120.0, -65.3), Vector2(131.3, -61.0), Vector2(91.0, -16.8),
			Vector2(82.5, -73.1), Vector2(143.1, -78.3), Vector2(142.3, -32.1)]:
		for i in 6:
			var at := site + Vector2(_rng.randfn(0, 0.85), _rng.randfn(0, 0.55))
			if _keep_clear(at):
				continue
			var width := _rng.randf_range(0.6, 1.35)
			_put(STONES[i % 3], at, -0.13, _rng.randf_range(0, TAU), Vector3(width, width * 0.75, width))
		_put(&"driftwood", site + Vector2(-0.8, 0.4), 0.02, _rng.randf_range(-0.7, 0.7))
	var bark := StandardMaterial3D.new()
	bark.albedo_color = Color("#625648")
	for site: Vector2 in [Vector2(93.2, -30.0), Vector2(113.5, -11.8), Vector2(121.0, -70.0),
			Vector2(138.0, -73.0), Vector2(88.5, -56.0), Vector2(147.0, -45.0)]:
		var snag := DeadTree.instantiate() as Node3D
		for branch: MeshInstance3D in snag.find_children("*", "MeshInstance3D", true, false):
			branch.material_override = bark
		var size := _rng.randf_range(0.72, 1.12)
		snag.scale = Vector3.ONE * size
		snag.rotation.y = _rng.randf_range(0.0, TAU)
		snag.position = point(site, -0.06)
		add_child(snag)


func _add_water_mist() -> void:
	var sheet := PlaneMesh.new()
	sheet.size = Vector2.ONE
	var material := ShaderMaterial.new()
	material.shader = Vapour
	material.render_priority = 3
	sheet.material = material
	var banks: Array[Vector4] = [
		Vector4(94.8, -21.2, 9, 3.3), Vector4(110.6, -22.9, 7, 2.2), Vector4(119.0, -24.8, 9, 3.3),
		Vector4(82.5, -19.8, 13, 4), Vector4(137.7, -28.0, 16, 3.4),
		Vector4(125.9, -66.0, 5.6, 2.8), Vector4(126.5, -64.1, 8.4, 3.2), Vector4(128.0, -61.0, 6.0, 2.3),
		Vector4(100.0, -33.5, 4.3, 1.6), Vector4(116.0, -32.5, 4.6, 1.7),
		Vector4(106.6, -43.4, 3.8, 1.3), Vector4(97.0, -12.9, 3.4, 1.4),
		Vector4(88.0, -76.2, 14, 4), Vector4(109.0, -84.6, 15, 4), Vector4(149.0, -72.0, 16, 4)]
	for i in banks.size():
		var bank := banks[i]
		var plane := MeshInstance3D.new()
		plane.name = "WaterMist"
		plane.mesh = sheet
		plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		plane.position = point(Vector2(bank.x, bank.y), 0.23 + (i % 3) * 0.14)
		plane.rotation.y = 0.24 + (i % 4) * 0.12
		plane.scale = Vector3(bank.z, 1.0, bank.w)
		add_child(plane, true)
	_add_spindrift([
		Vector4(96.8, -22.6, 7.8, 0.95), Vector4(109.6, -22.9, 6.1, 0.68),
		Vector4(118.4, -23.6, 6.7, 0.8), Vector4(125.9, -66.8, 2.9, 0.80),
		Vector4(128.9, -64.3, 4.8, 0.88), Vector4(124, -60.7, 4.6, 0.58),
		Vector4(100.4, -33.4, 3.6, 0.38), Vector4(115.8, -32.4, 4.1, 0.42)])


func _add_spindrift(banks: Array[Vector4]) -> void:
	var sheet := QuadMesh.new()
	sheet.size = Vector2.ONE
	var material := StandardMaterial3D.new()
	material.albedo_texture = preload("res://assets/terrain/reed/reed_atlas_02.png")
	material.uv1_scale = Vector3(0.24, 0.24, 1.0)
	material.uv1_offset = Vector3(0.005, 0.505, 0.0)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	material.billboard_keep_scale = true
	material.render_priority = 4
	sheet.material = material
	for bank in banks:
		var wisp := MeshInstance3D.new()
		wisp.mesh = sheet
		wisp.name = "SurfaceWisp"
		wisp.position = point(Vector2(bank.x, bank.y), WATER_Y + bank.w * 0.48)
		wisp.scale = Vector3(bank.z, bank.w, 1.0)
		wisp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(wisp, true)


func _tile_mesh(source: Mesh, layer: int) -> Mesh:
	var mesh := source.duplicate() as Mesh
	for i in mesh.get_surface_count():
		var original := mesh.surface_get_material(i) as BaseMaterial3D
		var material := ShaderMaterial.new()
		material.shader = WaterSurface if layer == 1 else Waterline
		if layer == 1:
			material.render_priority = -2
		material.set_shader_parameter("map_mask", _mask)
		material.set_shader_parameter("map_origin", MAP_MIN)
		material.set_shader_parameter("map_span", MAP_MAX - MAP_MIN)
		material.set_shader_parameter("world_to_layout", global_transform.affine_inverse())
		if layer != 1:
			material.set_shader_parameter("layer", layer)
			material.set_shader_parameter("piece_color_map", original.albedo_texture)
		mesh.surface_set_material(i, material)
	return mesh


func _tint_reeds(source: Mesh, id: StringName) -> Mesh:
	if not String(id).begins_with("reed_"):
		return source
	var mesh := source.duplicate() as Mesh
	for i in mesh.get_surface_count():
		var original := mesh.surface_get_material(i) as BaseMaterial3D
		var material := original.duplicate() as BaseMaterial3D
		material.albedo_color = Color("#a5b6a7")
		mesh.surface_set_material(i, material)
	return mesh


func _flush_batches() -> void:
	for batch: Dictionary in _batches.values():
		for part: Dictionary in _pieces[batch.name]:
			var mesh := MultiMesh.new()
			mesh.transform_format = MultiMesh.TRANSFORM_3D
			if batch.layer >= 0:
				mesh.mesh = _tile_mesh(part.mesh, batch.layer)
			else:
				mesh.mesh = _tint_reeds(part.mesh, batch.name)
			mesh.instance_count = batch.poses.size()
			for i in mesh.instance_count:
				mesh.set_instance_transform(i, batch.poses[i] * part.pose)
			var instance := MultiMeshInstance3D.new()
			instance.name = batch.name
			instance.multimesh = mesh
			if batch.layer >= 0:
				instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(instance, true)
	_batches.clear()


func _light_scene() -> void:
	var world := WorldEnvironment.new()
	_environment = Environment.new()
	world.environment = _environment
	_environment.background_mode = Environment.BG_COLOR
	_environment.background_color = Color("#587d76")
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_environment.ambient_light_color = Color("#c9cecd")
	_environment.ambient_light_energy = 0.68
	_environment.fog_enabled = true
	_environment.fog_mode = Environment.FOG_MODE_DEPTH
	_environment.fog_light_color = Color("#739b94")
	_environment.fog_depth_curve = 1.15
	_environment.fog_density = 0.35
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52.0, -37.0, 0.0)
	sun.light_color = Color("#f4e7db")
	sun.light_energy = 0.56
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 108.0
	add_child(sun)

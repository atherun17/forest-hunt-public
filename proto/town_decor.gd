extends RefCounted

const Art := preload("res://town_art.gd")
const FieldMap := preload("res://field_map.gd")
const EDGE_PAINT := preload("res://assets/terrain/brent_paint/edge.webp")
const SOIL_PAINT := preload("res://assets/terrain/brent_paint/dirt.webp")
const STONE_PAINT := preload("res://assets/terrain/brent_paint/masonry.webp")
const TIMBER_PAINT := preload("res://assets/terrain/brent_paint/oak.webp")
const PLAZA_PAINT := preload("res://brent_plaza.gdshader")
const SETT_LIGHT := Vector2(-0.62, -0.78)
const PLAZA_PLANTERS := [Vector2(-5.18, -4.73), Vector2(5.08, -4.65), Vector2(-5.12, 2.99)]
const SETT_TEXTURE_PATCHES := [Vector2(0.11, 0.020), Vector2(0.385, 0.020), Vector2(0.57, 0.020),
	Vector2(0.15, 0.224), Vector2(0.43, 0.224), Vector2(0.64, 0.224)]
const PLAZA_STONE_COLORS := [Color("bec5bd"), Color("cac0ab"), Color("e4d6bc")]
const SETT_COLORS := [Color("d4d7cc"), Color("dbd4c3"), Color("e7ded0")]
const PLAZA_JOINT := Color("c2b698")
const PLAZA_MOSS := Color("a6b284")
const PLAZA_FLOOR_Y := -0.038
const SETT_SPACING := 0.43
const GARDEN_SOIL_Y := -0.020

var _rng := RandomNumberGenerator.new()
var _foliage: Dictionary = {}


func build(ground: Node3D, layout: Dictionary, forest) -> void:
	_rng.seed = 7
	var decor := _holder(ground, "Decor")
	var bridge := _holder(decor, "Footbridge")
	_bridge(bridge, layout.footbridge)
	Art.batch_pieces(bridge, Art.ToonKit.INK_PROP)

	var furniture := _holder(decor, "StreetFurniture")
	for fence: Array in layout.fences:
		_fence(furniture, _point(fence[0]), _point(fence[1]))
	for p: Array in layout.lamps:
		_lamp(furniture, _point(p))
	for crate: Dictionary in layout.crates:
		_crate(furniture, _point(crate.at), float(crate.size))
	for p: Array in layout.barrels:
		_barrel(furniture, _point(p))
	Art.batch_pieces(furniture, Art.ToonKit.INK_PROP)
	_well(decor, _point(layout.well))

	var garden := _holder(decor, "Garden")
	_garden_ground(garden, layout, forest)
	_crops(layout.field.crops)
	for bed: Dictionary in layout.flower_beds:
		for p: Array in bed.flowers:
			_plant("flowers", _point(p), 1.1)
	# The mock scales each species against the same 4.6 m reference tree.
	for tree: Dictionary in layout.trees:
		_plant(tree.id, _point(tree.at), float(tree.height) / 4.6)
	for p: Array in layout.bushes:
		_plant("bush", _point(p), 1.0)
	for flower: Dictionary in layout.flowers:
		_plant("flowers", _point(flower.at), float(flower.scale))
	for id: String in _foliage:
		var mesh: Mesh = _bush_mesh() if id == "bush" else forest.nature_mesh(id)
		_batch_plants(decor, id, mesh, _foliage[id])
	_batch_plants(decor, "bush_contact", _bush_contact(), _foliage.get("bush", []))


# The start area uses a fixed seed and one shadow-free batch per mesh.
func paint_ground(ground: Node3D, map: Dictionary, forest) -> void:
	var details := _holder(ground, "PaintedGroundDetails")
	var roads: Array[PackedVector2Array] = [Art.map_points(map.ground.square_outer_dust_light)]
	for road: Dictionary in map.ground.streets_dust_light:
		roads.append(Art.road_outline(_point(road.from), _point(road.to), float(road.half_width)))
	var raid_end := FieldMap.CAMP.move_toward(FieldMap.RAID_GATE, float(map.ground.raid_road_end))
	roads.append(Art.road_outline(raid_end, FieldMap.RAID_GATE, float(map.ground.raid_road_half_width)))

	var reserved: Array[PackedVector2Array] = [Art.map_points(map.river.banks),
		Art.map_points(map.decor.field.polygon)]
	for bed: Dictionary in map.decor.flower_beds:
		reserved.append(Art.map_points(bed.polygon))
	for row: Dictionary in map.places + map.decor.houses:
		if not row.has("collision"):
			continue
		var half := _point(row.collision) * 0.5 + Vector2.ONE * 0.3
		var center := _point(row.position)
		var yaw := -deg_to_rad(float(row.yaw))
		var footprint := PackedVector2Array()
		for corner: Vector2 in [Vector2(-half.x, -half.y), Vector2(half.x, -half.y),
				half, Vector2(-half.x, half.y)]:
			footprint.append(center + corner.rotated(yaw))
		reserved.append(footprint)

	var scatter := RandomNumberGenerator.new()
	scatter.seed = 468484
	var poses := {"meadow_tuft": [], "flowers": [], "rock_a": []}
	for z in range(-13, 16):
		for x in range(-17, 19):
			var at := Vector2(x, z) + Vector2(scatter.randf(), scatter.randf()) * 0.83
			if (at / Vector2(18, 16)).length_squared() > 1.0 or _inside(at, reserved):
				continue
			if _inside(at, roads):
				if at.length_squared() > 5.0 and scatter.randf() < 0.082:
					poses.rock_a.append(_plant_pose(at, scatter.randf_range(0.075, 0.15), scatter))
				continue
			if scatter.randf() < 0.09:
				poses.rock_a.append(_plant_pose(at, scatter.randf_range(0.19, 0.34), scatter))
			poses.meadow_tuft.append(_plant_pose(at, scatter.randf_range(0.44, 1.03), scatter))
			var bloom := 0.07 + 0.16 * pow(0.5 + 0.5 * cos(at.x * 0.68 + at.y * 0.52), 3.0)
			if scatter.randf() < bloom:
				poses.flowers.append(_plant_pose(at + Vector2(0.15, 0.08), scatter.randf_range(0.53, 0.94), scatter))
	# Small clumps at the old setts frame the wardstone and leave two clear approaches.
	for at: Vector2 in [Vector2(-1.48, -0.85), Vector2(-1.13, -1.26),
			Vector2(0.50, -1.65), Vector2(0.86, -1.51), Vector2(1.40, -0.86),
			Vector2(1.63, -0.50), Vector2(1.36, 0.95), Vector2(1.15, 1.27)]:
		poses.meadow_tuft.append(_plant_pose(at, scatter.randf_range(0.35, 0.56), scatter))
		poses.flowers.append(_plant_pose(at * 1.05, 0.37, scatter))
	for at: Vector2 in PLAZA_PLANTERS:
		for offset: Vector2 in [Vector2(-0.12, -0.12), Vector2(0.14, 0.01), Vector2(-0.04, 0.16)]:
			var flower := _plant_pose(at + offset, _rng.randf_range(0.52, 0.71), _rng)
			flower.origin.y = 0.29
			poses.flowers.append(flower)
	# Keep the fixed scatter seed and clear the open well of overhanging plants.
	var well := _point(map.decor.well)
	for id: String in poses:
		poses[id] = poses[id].filter(func(pose: Transform3D) -> bool:
			return Vector2(pose.origin.x, pose.origin.z).distance_to(well) >= 1.1)
	_batch_plants(details, "meadow_tuft", forest.nature_mesh("meadow_tuft"), poses.meadow_tuft,
		Color("d7d5a5"))
	_batch_plants(details, "flowers", forest.nature_mesh("flowers"), poses.flowers)
	_batch_plants(details, "rock_a", forest.nature_mesh("rock_a", false), poses.rock_a)
	_paint_verges(details, roads, reserved, scatter)
	_pave_plaza(details)
	_plaza_furniture(details)


func _pave_plaza(parent: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 468512
	var sites: Dictionary[Vector2i, Vector2] = {}
	# Jitter the cobbles and stagger alternate courses. A local neighborhood
	# bounds each stone, so the finer paving does not require an all-pairs search.
	for z in range(-24, 19):
		for x in range(-25, 26):
			var course := Vector2(x + (z & 1) * 0.5, z)
			var bend := Vector2(0.40 * sin(z * 0.54 + x * 0.09), 0.46 * sin(x * 0.49 + z * 0.39))
			var jitter := Vector2(rng.randf_range(-0.38, 0.38), rng.randf_range(-0.30, 0.30))
			sites[Vector2i(x, z)] = (course + bend + jitter) * SETT_SPACING

	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for site: Vector2i in sites:
		var at := sites[site]
		# Uneven wear follows the approaches into the square.
		var contour := at + Vector2(1.12 * sin(at.y * 0.93), 1.15 + 0.98 * sin(at.x * 1.03))
		var fade := smoothstep(0.66, 1.32, (contour / Vector2(7.35, 5.72)).length())
		if fade >= 1.0:
			continue
		if rng.randf() > smoothstep(0.35, 0.76, fade):
			var spread := lerpf(1.0, 0.51, smoothstep(0.17, 0.67, fade))
			_plaza_sett(surface, at, _plaza_cell(site, sites), spread, fade < 0.23, rng)
		elif rng.randf() < lerpf(0.77, 0.07, fade):
			_rounded_stone(surface, at, rng.randf_range(0.055, 0.15), PLAZA_FLOOR_Y, rng)

	var paint := ShaderMaterial.new()
	paint.shader = PLAZA_PAINT
	paint.set_shader_parameter("stone_paint", STONE_PAINT)
	paint.set_shader_parameter("soil_paint", SOIL_PAINT)
	paint.set_shader_parameter("shade_strength", 0.42)
	_add_paint_mesh(parent, "PlazaSetts", surface, paint)


func _plaza_cell(site: Vector2i, sites: Dictionary[Vector2i, Vector2]) -> PackedVector2Array:
	var at := sites[site]
	var rim := PackedVector2Array([Vector2(-0.7, -0.7), Vector2(0.7, -0.7),
		Vector2(0.7, 0.7), Vector2(-0.7, 0.7)])
	for z in range(-2, 3):
		for x in range(-2, 3):
			var neighbor := site + Vector2i(x, z)
			if neighbor == site or not sites.has(neighbor):
				continue
			var offset := sites[neighbor] - at
			var edge := offset.length_squared() * 0.5
			# Clip at the midpoint so adjacent stones meet at the mortar.
			var clipped := PackedVector2Array()
			var previous := rim[-1]
			var distance := previous.dot(offset) - edge
			for corner in rim:
				var next_distance := corner.dot(offset) - edge
				if (next_distance <= 0.0) != (distance <= 0.0):
					clipped.append(previous.lerp(corner, distance / (distance - next_distance)))
				if next_distance <= 0.0:
					clipped.append(corner)
				previous = corner
				distance = next_distance
			rim = clipped
	return rim


func _plaza_sett(surface: SurfaceTool, at: Vector2, cell: PackedVector2Array,
		spread: float, grouted: bool, rng: RandomNumberGenerator) -> void:
	# The masonry UVs stay inside a single stone. Joint cover uses vertex alpha.
	var origin: Vector2 = SETT_TEXTURE_PATCHES[rng.randi_range(0, SETT_TEXTURE_PATCHES.size() - 1)]
	var tint: Color = SETT_COLORS[rng.randi_range(0, SETT_COLORS.size() - 1)]
	tint = tint.darkened(rng.randf_range(0.0, 0.07))
	var turn := rng.randf_range(-PI, PI)
	var extent := 0.0
	for corner in cell:
		extent = maxf(extent, corner.length())
	var rim := PackedVector2Array()
	var face := PackedVector2Array()
	for point in cell:
		rim.append(point * spread)
		face.append(point.move_toward(Vector2.ZERO, minf(point.length() * 0.25,
			rng.randf_range(0.012, 0.022))) * spread)

	var uvs := PackedVector2Array()
	var shades := PackedColorArray()
	var normals := PackedVector3Array()
	var rise := minf(0.035, extent * spread * 0.13)
	for point: Vector2 in face:
		var outward := point.normalized()
		var light := outward.dot(SETT_LIGHT)
		uvs.append(origin + _plaza_uv(point, extent * spread, turn))
		shades.append(tint.lightened(0.28 * maxf(light, 0.0)).darkened(0.15 * maxf(-light, 0.0)))
		normals.append(Vector3(outward.x * 0.45, 1.0, outward.y * 0.45).normalized())

	# The painted shoulder falls into the mortar or into exposed dirt.
	for i in rim.size():
		var j := (i + 1) % rim.size()
		var outer_a := at + rim[i]
		var outer_b := at + rim[j]
		var joint_a := _plaza_joint(outer_a) if grouted else shades[i].darkened(0.48)
		var joint_b := _plaza_joint(outer_b) if grouted else shades[j].darkened(0.48)
		var base_y := PLAZA_FLOOR_Y - (0.007 if grouted else 0.013)
		_paint_vertex(surface, at, origin + Vector2(0.06, 0.07), tint, PLAZA_FLOOR_Y + rise)
		_paint_vertex(surface, at + face[i], uvs[i], shades[i], PLAZA_FLOOR_Y, normals[i])
		_paint_vertex(surface, at + face[j], uvs[j], shades[j], PLAZA_FLOOR_Y, normals[j])
		_paint_vertex(surface, at + face[i], uvs[i], shades[i], PLAZA_FLOOR_Y, normals[i])
		_paint_vertex(surface, outer_a, uvs[i], joint_a, base_y)
		_paint_vertex(surface, outer_b, uvs[j], joint_b, base_y)
		_paint_vertex(surface, at + face[i], uvs[i], shades[i], PLAZA_FLOOR_Y, normals[i])
		_paint_vertex(surface, outer_b, uvs[j], joint_b, base_y)
		_paint_vertex(surface, at + face[j], uvs[j], shades[j], PLAZA_FLOOR_Y, normals[j])


func _plaza_uv(point: Vector2, radius: float, angle: float) -> Vector2:
	return (Vector2.ONE + point.rotated(angle) / radius) * Vector2(0.06, 0.07)


func _plaza_joint(at: Vector2) -> Color:
	# Neighboring stones share the same soil and moss at a joint vertex.
	var cover := sin(at.x * 1.1 - 0.8 * cos(at.y * 1.7)) * cos(at.y * 1.4 + at.x * 0.48)
	var moss := sin(at.x * 2.1 + at.y * 1.3) * cos(at.y * 2.4 - at.x * 1.2) + 0.4 * cover
	var joint := PLAZA_JOINT.lerp(PLAZA_MOSS, smoothstep(0.14, 0.70, moss))
	joint.a = lerpf(0.73, 0.16, smoothstep(-0.20, 0.67, cover))
	return joint


func _paint_vertex(surface: SurfaceTool, at: Vector2, uv: Vector2, color: Color,
		height: float, normal := Vector3.UP) -> void:
	surface.set_normal(normal)
	surface.set_color(color)
	surface.set_uv(uv)
	surface.add_vertex(Vector3(at.x, height, at.y))


func _rounded_stone(surface: SurfaceTool, at: Vector2, radius: float,
		floor_y: float, rng: RandomNumberGenerator) -> void:
	var origin: Vector2 = SETT_TEXTURE_PATCHES[rng.randi_range(0, SETT_TEXTURE_PATCHES.size() - 1)]
	var tint: Color = PLAZA_STONE_COLORS[rng.randi_range(0, PLAZA_STONE_COLORS.size() - 1)]
	var turn := rng.randf_range(0.0, TAU)
	var rise := radius * rng.randf_range(0.42, 0.69)
	var points := PackedVector2Array()
	for i in 6:
		var direction := Vector2.from_angle(i * TAU / 6.0)
		points.append((direction * Vector2(1.0, 0.73)).rotated(turn) * rng.randf_range(0.82, 1.09))
	for i in points.size():
		var a := points[i] * radius
		var b := points[(i + 1) % points.size()] * radius
		var uv_a := origin + _plaza_uv(a, radius * 1.1, turn)
		var uv_b := origin + _plaza_uv(b, radius * 1.1, turn)
		var center_uv := origin + Vector2(0.06, 0.07)
		var light := (a + b).normalized().dot(SETT_LIGHT)
		var face := tint.lightened(0.24 * maxf(light, 0.0)).darkened(0.28 * maxf(-light, 0.0))
		var shade := face.darkened(0.50)
		var shoulder := floor_y + rise * 0.66
		_paint_vertex(surface, at, center_uv, tint, floor_y + rise)
		_paint_vertex(surface, at + a * 0.72, uv_a, face, shoulder)
		_paint_vertex(surface, at + b * 0.72, uv_b, face, shoulder)
		_paint_vertex(surface, at + a * 0.72, uv_a, face, shoulder)
		_paint_vertex(surface, at + a, uv_a, shade, floor_y)
		_paint_vertex(surface, at + b, uv_b, shade, floor_y)
		_paint_vertex(surface, at + a * 0.72, uv_a, face, shoulder)
		_paint_vertex(surface, at + b, uv_b, shade, floor_y)
		_paint_vertex(surface, at + b * 0.72, uv_b, face, shoulder)


func _paint_mesh(parent: Node3D, id: String, surface: SurfaceTool,
		texture: Texture2D, tint := Color.WHITE) -> void:
	var paint := Art.brent_paint(texture, tint).duplicate() as ShaderMaterial
	paint.next_pass = null
	paint.set_shader_parameter("use_vertex_color", true)
	_add_paint_mesh(parent, id, surface, paint)


func _add_paint_mesh(parent: Node3D, id: String, surface: SurfaceTool, paint: ShaderMaterial) -> void:
	surface.set_material(paint)
	surface.index()
	var node := MeshInstance3D.new()
	node.name = id
	node.mesh = surface.commit()
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)


func _garden_ground(parent: Node3D, layout: Dictionary, forest) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 468521
	var soil := SurfaceTool.new()
	var edging := SurfaceTool.new()
	soil.begin(Mesh.PRIMITIVE_TRIANGLES)
	edging.begin(Mesh.PRIMITIVE_TRIANGLES)
	var field_tint := Color.html(layout.field.color).lightened(0.42)
	_garden_soil(soil, Art.map_points(layout.field.polygon), field_tint)
	var leaves: Array[Transform3D] = []
	for bed: Dictionary in layout.flower_beds:
		var rim := Art.map_points(bed.polygon)
		_garden_soil(soil, rim, Color("a78a72"))
		for i in rim.size():
			var start := rim[i]
			var end := rim[(i + 1) % rim.size()]
			var tangent := start.direction_to(end)
			var inward := -tangent.orthogonal()
			var count := maxi(1, roundi(start.distance_to(end) / 0.24))
			for j in count:
				var at := start.lerp(end, (j + rng.randf_range(0.38, 0.62)) / count)
				at += inward * rng.randf_range(-0.045, 0.035)
				_rounded_stone(edging, at, rng.randf_range(0.12, 0.19), GARDEN_SOIL_Y - 0.01, rng)
				if j % 2 == 0:
					var leaf_at := at + inward * rng.randf_range(0.14, 0.35)
					leaves.append(_plant_pose(leaf_at, rng.randf_range(0.34, 0.66), rng))
	_paint_mesh(parent, "PaintedSoil", soil, SOIL_PAINT)
	_paint_mesh(parent, "StoneBorder", edging, STONE_PAINT, Color(1.12, 1.14, 1.05))
	_batch_plants(parent, "BedLeaves", forest.nature_mesh("meadow_tuft"), leaves, Color("b8c58c"))


func _garden_soil(surface: SurfaceTool, polygon: PackedVector2Array, tint: Color) -> void:
	for index in Geometry2D.triangulate_polygon(polygon):
		var at := polygon[index]
		_paint_vertex(surface, at, at / 2.1, tint, GARDEN_SOIL_Y)


func _plaza_furniture(parent: Node3D) -> void:
	var furniture := _holder(parent, "PlazaFurniture")
	var stone := Art.brent_paint(STONE_PAINT, Color("d3d5be"))
	var oak := Art.brent_paint(TIMBER_PAINT)
	for x in [-3.75, 3.70]:
		var bench := _holder(furniture, "Bench", Vector2(x, -5.22), x * 3.0)
		for leg in [-0.63, 0.63]:
			Art.box(bench, Vector3(leg, 0.17, 0), Vector3(0.24, 0.46, 0.41),
				"ffffff").material_override = stone
		for z in [-0.13, 0.0, 0.13]:
			Art.box(bench, Vector3(0, 0.43, z), Vector3(1.75, 0.10, 0.12),
				"ffffff").material_override = oak
	for at: Vector2 in PLAZA_PLANTERS:
		var base := Vector3(at.x, 0, at.y)
		Art.cylinder(furniture, base + Vector3.UP * 0.13, 0.23, 0.26, "ffffff",
			0.35).material_override = stone
		Art.cylinder(furniture, base + Vector3.UP * 0.27, 0.37, 0.09, "ffffff").material_override = stone
		Art.cylinder(furniture, base + Vector3.UP * 0.32, 0.30, 0.03, "735948")
	Art.batch_pieces(furniture, 0.30)


func _inside(at: Vector2, polygons: Array[PackedVector2Array]) -> bool:
	for polygon: PackedVector2Array in polygons:
		if Geometry2D.is_point_in_polygon(at, polygon):
			return true
	return false


func _paint_verges(parent: Node3D, roads: Array[PackedVector2Array],
		reserved: Array[PackedVector2Array], scatter: RandomNumberGenerator) -> void:
	var decal := PlaneMesh.new()
	var material := StandardMaterial3D.new()
	material.albedo_texture = EDGE_PAINT
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	material.texture_repeat = false
	material.albedo_color = Color(0.96, 0.98, 0.90, 0.72)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	decal.material = material
	var stamps: Array = []
	for outline: PackedVector2Array in roads:
		for i in outline.size():
			var start := outline[i]
			var end := outline[(i + 1) % outline.size()]
			var tangent := start.direction_to(end)
			var side := tangent.orthogonal()
			var count := maxi(1, ceili(start.distance_to(end) / 1.8))
			for j in count:
				var at := start.lerp(end, (j + 0.5) / count)
				if (at / Vector2(19, 17)).length_squared() > 1.0 or _inside(at, reserved):
					continue
				var plus := _inside(at + side * 0.48, roads)
				var minus := _inside(at - side * 0.48, roads)
				if plus == minus:
					continue
				var outward := side if minus else -side
				at += outward * scatter.randf_range(-0.06, 0.22)
				var turn := tangent if minus else -tangent
				var basis := Basis(Vector3.UP, -turn.angle()).scaled_local(Vector3(
					scatter.randf_range(0.88, 1.38), 1.0, scatter.randf_range(0.32, 0.57)))
				stamps.append(Transform3D(basis, Vector3(at.x, -0.047, at.y)))
	_batch_plants(parent, "brent_verge", decal, stamps)


# Stagger the leaves along a low, rounded crown. Give its underside its own
# paint so the lit crown still reads against the meadow at quarter size.
func _bush_mesh() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 468601
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var understory := Color("294b27")
	var leaf_green := Color("598135")
	var new_growth := Color("a7b94d")
	var leaves_per_ring := [6, 12, 17, 20, 21, 19, 16, 12]
	for ring in leaves_per_ring.size():
		var count: int = leaves_per_ring[ring]
		for leaf in count:
			var azimuth := TAU * (float(leaf) + 0.38 * ring) / float(count)
			azimuth += rng.randf_range(-0.13, 0.13)
			var slope := deg_to_rad(12.0 + 17.0 * ring + rng.randf_range(-10.0, 10.0))
			var outward := Vector3(cos(azimuth), 0.0, sin(azimuth))
			var across := Vector3.UP.cross(outward)
			var height := 0.46 + 0.55 * cos(slope)
			var reach := 0.49 * sin(slope) * rng.randf_range(0.84, 1.13)
			# The low lobes broaden at the sides and gather into the crown.
			reach *= 1.0 + 0.12 * cos(3.0 * azimuth + 0.4) * sin(slope)
			var base := outward * reach + Vector3.UP * height
			var normal := (outward * sin(slope) + Vector3.UP * cos(slope)).normalized()
			var downward := outward * cos(slope) - Vector3.UP * sin(slope)
			var direction := (downward + across * rng.randf_range(-1.0, 1.0) + normal * 0.25).normalized()
			var length := rng.randf_range(0.23, 0.35)
			var tone := clampf(height + rng.randf_range(-0.12, 0.12), 0.0, 1.0)
			var tint := understory.lerp(leaf_green, smoothstep(0.08, 0.70, tone))
			tint = tint.lerp(new_growth, smoothstep(0.49, 1.01, tone) * 0.9)
			_bush_leaf(surface, base, direction, normal, length, tint)
	var paint := ShaderMaterial.new()
	paint.shader = Art.ToonKit.TOON_TWO_SIDED
	paint.set_shader_parameter("use_vertex_color", true)
	paint.set_shader_parameter("shade_strength", 0.52)
	paint.set_shader_parameter("mid_tone", Vector3(0.79, 0.89, 0.74))
	paint.set_shader_parameter("shadow_tone", Vector3(0.49, 0.66, 0.49))
	surface.set_material(paint)
	return surface.commit()


func _bush_leaf(surface: SurfaceTool, base: Vector3, direction: Vector3, normal: Vector3,
		length: float, tint: Color) -> void:
	var side := direction.cross(normal).normalized() * length
	var lower := base + direction * (length * 0.30)
	var upper := base + direction * (length * 0.66)
	var ridge := base + direction * (length * 0.47) + normal * length * 0.10
	var tip := base + direction * length - normal * length * 0.07
	var points := [base, lower - side * 0.27, upper - side * 0.29, tip,
		upper + side * 0.25, lower + side * 0.31]
	var colors := [tint.darkened(0.30), tint.darkened(0.12), tint.darkened(0.05),
		tint.lightened(0.025), tint.darkened(0.16), tint.darkened(0.23)]
	for edge in points.size():
		var next := (edge + 1) % points.size()
		surface.set_normal(normal)
		surface.set_color(tint.lightened(0.08))
		surface.add_vertex(ridge)
		surface.set_color(colors[edge])
		surface.add_vertex(points[edge])
		surface.set_color(colors[next])
		surface.add_vertex(points[next])


func _bush_contact() -> PlaneMesh:
	var falloff := Gradient.new()
	falloff.offsets = PackedFloat32Array([0.0, 0.37, 0.71, 1.0])
	falloff.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.78),
		Color(1, 1, 1, 0.24), Color(1, 1, 1, 0)])
	var texture := GradientTexture2D.new()
	texture.width = 32
	texture.height = 32
	texture.gradient = falloff
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.albedo_texture = texture
	paint.albedo_color = Color("273b24a8")
	var plane := PlaneMesh.new()
	plane.size = Vector2(1.69, 1.56)
	plane.center_offset.y = 0.024
	plane.material = paint
	return plane


func _plant(id: String, at: Vector2, size: float) -> void:
	if not _foliage.has(id):
		_foliage[id] = []
	_foliage[id].append(_plant_pose(at, size, _rng))


func _plant_pose(at: Vector2, size: float, rng: RandomNumberGenerator) -> Transform3D:
	var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * size)
	return Transform3D(basis, Vector3(at.x, 0.0, at.y))


func _batch_plants(parent: Node3D, id: String, mesh: Mesh, poses: Array, tint := Color.WHITE) -> void:
	if poses.is_empty():
		return
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_colors = true
	multi.mesh = mesh
	multi.instance_count = poses.size()
	var bounds := AABB()
	for i in poses.size():
		var pose: Transform3D = poses[i]
		multi.set_instance_transform(i, pose)
		multi.set_instance_color(i, tint)
		var box := pose * mesh.get_aabb()
		bounds = box if i == 0 else bounds.merge(box)
	var node := MultiMeshInstance3D.new()
	node.name = "Nature_" + id
	node.multimesh = multi
	node.custom_aabb = bounds
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)


func _crops(crops: Dictionary) -> void:
	var start := _point(crops.from)
	var end := _point(crops.to)
	var step := _point(crops.row_step)
	var rows := int(crops.rows)
	var columns := int(crops.columns)
	for row in rows:
		var offset := step * (row - (rows - 1) * 0.5)
		for column in columns:
			_plant("grass", start.lerp(end, float(column) / maxi(columns - 1, 1)) + offset, float(crops.scale))


func _bridge(holder: Node3D, layout: Dictionary) -> void:
	var a := float(layout.x_from)
	var b := float(layout.x_to)
	var z := float(layout.y)
	var width := float(layout.width)
	var length := absf(b - a)
	var count := maxi(1, int(length / 0.24))
	for i in count:
		var x := lerpf(a, b, (i + 0.5) / count)
		Art.box(holder, Vector3(x, 0.14, z), Vector3(length / count - 0.03, 0.1, width),
			"b8996e" if i % 2 == 0 else "a78760")
	var middle := (a + b) * 0.5
	var rail := width * 0.5 - 0.02
	for side in [-rail, rail]:
		Art.box(holder, Vector3(middle, 0.55, z + side), Vector3(length, 0.08, 0.08), "7d5e42")
		for x in [a, middle, b]:
			Art.box(holder, Vector3(x, 0.34, z + side), Vector3(0.12, 0.6, 0.12), "665c4a")


func _fence(holder: Node3D, a: Vector2, b: Vector2) -> void:
	var length := a.distance_to(b)
	var count := maxi(1, ceili(length / 1.25))
	for i in count + 1:
		var p := a.lerp(b, float(i) / count)
		Art.box(holder, Vector3(p.x, 0.42, p.y), Vector3(0.13, 0.84, 0.13), "7d5e42")
	var middle := (a + b) * 0.5
	for y in [0.35, 0.68]:
		var rail := Art.box(holder, Vector3(middle.x, y, middle.y), Vector3(length, 0.08, 0.07), "a07c55")
		rail.rotation.y = -(b - a).angle()


func _well(parent: Node3D, p: Vector2) -> void:
	var holder := _holder(parent, "Well", p, 20.0)
	var timber := Art.brent_paint(TIMBER_PAINT, Color("b8a28d"))
	var shingles := Art.brent_paint(Art.BRENT_ROOF, Color("b2b4b4"))
	Art.cylinder(holder, Vector3(0, 0.44, 0), 0.63, 0.025, "384e49")
	for x in [-0.75, 0.75]:
		Art.box(holder, Vector3(x, 1.16, 0), Vector3(0.15, 1.65, 0.15), "ffffff").material_override = timber
		var brace := Art.box(holder, Vector3(x * 0.79, 1.72, 0),
			Vector3(0.10, 0.49, 0.11), "ffffff")
		brace.rotation.z = signf(x) * 0.55
		brace.material_override = timber
	var spindle := Art.cylinder(holder, Vector3(0, 1.40, 0), 0.094, 1.68, "ffffff")
	spindle.rotation.z = PI * 0.5
	spindle.material_override = timber
	Art.box(holder, Vector3(0.88, 1.28, 0), Vector3(0.065, 0.27, 0.08), "64574b")
	Art.box(holder, Vector3(0.93, 1.16, 0), Vector3(0.18, 0.08, 0.08), "78634a")
	Art.cylinder(holder, Vector3(0, 1.01, 0.08), 0.022, 0.77, "be9e69")
	Art.cylinder(holder, Vector3(0, 0.64, 0.08), 0.145, 0.22, "80654b", 0.18).material_override = timber
	Art.roof(holder, 1.9, 1.2, 1.95, "9a5b43", shingles)
	Art.batch_pieces(holder, 0.55, true)
	_well_stonework(holder)


func _well_stonework(holder: Node3D) -> void:
	# Section through the foot, outer wall, coping, and inner wall.
	var section := [Vector2(0.86, 0.00), Vector2(0.86, 0.11), Vector2(0.79, 0.15),
		Vector2(0.79, 0.66), Vector2(0.88, 0.70), Vector2(0.88, 0.81),
		Vector2(0.83, 0.86), Vector2(0.62, 0.86), Vector2(0.57, 0.81), Vector2(0.57, 0.40)]
	const SEGMENTS := 16
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var down := 0.0
	for band in section.size() - 1:
		var slope: Vector2 = section[band + 1] - section[band]
		var normal := Vector2(slope.y, -slope.x).normalized()
		for segment in SEGMENTS:
			for corner: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1),
					Vector2i(0, 0), Vector2i(1, 1), Vector2i(0, 1)]:
				var part: Vector2 = section[band + corner.y]
				var turn := float(segment + corner.x) / SEGMENTS
				var radial := Vector2.from_angle(turn * TAU)
				surface.set_normal(Vector3(radial.x * normal.x, normal.y, radial.y * normal.x))
				surface.set_uv(Vector2(turn * 2.0, down + corner.y * slope.length()))
				surface.add_vertex(Vector3(radial.x * part.x, part.y, radial.y * part.x))
		down += slope.length()
	var paint := Art.brent_paint(STONE_PAINT, Color("e1d5bf")).duplicate() as ShaderMaterial
	paint.next_pass = null
	surface.set_material(paint)
	surface.index()
	var stone := MeshInstance3D.new()
	stone.name = "Stonework"
	stone.mesh = surface.commit()
	stone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(stone)


func _lamp(holder: Node3D, p: Vector2) -> void:
	var base := Vector3(p.x, 0.0, p.y)
	Art.cylinder(holder, base + Vector3.UP * 0.85, 0.06, 1.7, "5a5246")
	Art.box(holder, base + Vector3.UP * 1.88, Vector3(0.42, 0.46, 0.42), "ffe08a")
	Art.box(holder, base + Vector3.UP * 2.16, Vector3(0.56, 0.1, 0.56), "5a5246")


func _crate(parent: Node3D, p: Vector2, size: float) -> void:
	var holder := _holder(parent, "Crate", p, _rng.randf_range(-20.0, 20.0))
	Art.box(holder, Vector3.UP * size * 0.5, Vector3.ONE * size, "a5825a")
	Art.box(holder, Vector3(0, size * 0.5, size * 0.51), Vector3(size * 0.9, 0.06, 0.02), "6e5238")


func _barrel(holder: Node3D, p: Vector2) -> void:
	var base := Vector3(p.x, 0.0, p.y)
	Art.cylinder(holder, base + Vector3.UP * 0.38, 0.3, 0.76, "8a6440")
	for y in [0.16, 0.60]:
		Art.cylinder(holder, base + Vector3.UP * y, 0.315, 0.06, "4d4a44")


func _holder(parent: Node3D, label: String, at := Vector2.ZERO, yaw := 0.0) -> Node3D:
	var holder := Node3D.new()
	holder.name = label
	holder.position = Vector3(at.x, 0.0, at.y)
	holder.rotation.y = deg_to_rad(yaw)
	parent.add_child(holder)
	return holder


func _point(p: Array) -> Vector2:
	return Vector2(p[0], p[1])

extends RefCounted
## The sanctuary buff remains a full 18 m circle. Its ground inlay is
## interrupted by water and built structures rather than painting across them.
const FieldMap := preload("res://field_map.gd")
const SEGMENTS := 360
const HALF_WIDTH := 0.08
const FLOOR_Y := 0.014
const CLEARANCE := 0.18
const STONE_COUNT := 8

static func apply(camp, town) -> void:
	if town.ground == null:
		return
	var rectangles := footprints(camp, town)
	var ground_gaps := ground_exclusions(town.map)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	material.albedo_color = Color("8da99a")
	material.roughness = 1.0
	material.emission_enabled = true
	material.emission = Color("587e70")
	material.emission_energy_multiplier = 0.25
	surface.set_material(material)
	for i in SEGMENTS:
		var quad := section(i)
		if blocked(quad, rectangles, ground_gaps):
			continue
		for index: int in [0, 1, 2, 0, 2, 3]:
			var p: Vector2 = quad[index]
			surface.set_normal(Vector3.UP)
			surface.add_vertex(Vector3(p.x, FLOOR_Y, p.y))
	camp.sanctuary_ring.mesh = surface.commit()
	camp.sanctuary_ring.transform = Transform3D.IDENTITY

	# Rebuild from the authored cardinal/diagonal poses, not renderer readback
	# (the headless rendering backend does not return instance transforms).
	var stones: MultiMesh = camp.sanctuary_runes.multimesh
	var stone := stones.mesh as CylinderMesh
	stone.top_radius = 0.29
	stone.bottom_radius = 0.36
	stone.radial_segments = 8
	var stone_mat := StandardMaterial3D.new()
	stone_mat.albedo_texture = preload("res://assets/terrain/brent_paint/masonry.webp")
	stone_mat.albedo_color = Color("b1ab90")
	stone_mat.roughness = 1.0
	stone.material = stone_mat
	var kept := stone_positions(stone.bottom_radius, rectangles, ground_gaps)
	stones.instance_count = kept.size()
	for i in kept.size():
		var p: Vector2 = kept[i]
		stones.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(p.x, stone.height * 0.5, p.y)))

static func stone_positions(radius: float, rectangles: Array[Rect2], ground_gaps: Array[PackedVector2Array]) -> PackedVector2Array:
	var kept := PackedVector2Array()
	for i in STONE_COUNT:
		var p := Vector2.from_angle(TAU * float(i) / STONE_COUNT) * FieldMap.SANCTUARY_RADIUS
		if not blocked(rect_polygon(Rect2(p - Vector2.ONE * radius, Vector2.ONE * radius * 2.0)), rectangles, ground_gaps):
			kept.append(p)
	return kept


static func section(index: int) -> PackedVector2Array:
	var a := Vector2.from_angle(TAU * float(index) / SEGMENTS)
	var b := Vector2.from_angle(TAU * float(index + 1) / SEGMENTS)
	var inner := FieldMap.SANCTUARY_RADIUS - HALF_WIDTH
	var outer := FieldMap.SANCTUARY_RADIUS + HALF_WIDTH
	# Clockwise from above, with the top surface facing upward.
	return PackedVector2Array([a * inner, a * outer, b * outer, b * inner])

static func footprints(camp, town) -> Array[Rect2]:
	var result: Array[Rect2] = []
	# Use the actual mounted mesh bounds (including eaves). Fortifications
	# built through _build_structure are included without hardcoded positions.
	for bounds: AABB in town._building_bounds.values():
		result.append(project(bounds).grow(CLEARANCE))
	var bridge := town.ground.get_node_or_null("Decor/Footbridge") as Node3D
	if bridge != null:
		add_mesh_bounds(result, bridge, camp)
	for tower in camp.watchtowers:
		if is_instance_valid(tower.node):
			add_mesh_bounds(result, tower.node, camp)
	return result

static func add_mesh_bounds(result: Array[Rect2], node: Node3D, frame: Node3D) -> void:
	var meshes := node.find_children("*", "MeshInstance3D", true, false)
	if node is MeshInstance3D:
		meshes.append(node)
	for piece: MeshInstance3D in meshes:
		if piece.mesh == null:
			continue
		var local := frame.global_transform.affine_inverse() * piece.global_transform
		result.append(project(local * piece.get_aabb()).grow(CLEARANCE))

static func project(bounds: AABB) -> Rect2:
	return Rect2(Vector2(bounds.position.x, bounds.position.z), Vector2(bounds.size.x, bounds.size.z))

static func ground_exclusions(map: Dictionary) -> Array[PackedVector2Array]:
	var banks := PackedVector2Array()
	for p: Array in map.river.banks:
		banks.append(Vector2(p[0], p[1]))
	var gaps := Geometry2D.offset_polygon(banks, CLEARANCE, Geometry2D.JOIN_ROUND)
	# Gate paths stay readable and cultivated plots do not receive a magic stripe.
	var field := PackedVector2Array()
	for p: Array in map.decor.field.polygon:
		field.append(Vector2(p[0], p[1]))
	gaps.append_array(Geometry2D.offset_polygon(field, CLEARANCE))
	for road: Dictionary in map.ground.streets_dust_light:
		gaps.append(road_polygon(Vector2(road.from[0], road.from[1]),
			Vector2(road.to[0], road.to[1]), float(road.half_width) + CLEARANCE))
	var raid_start := FieldMap.CAMP.move_toward(FieldMap.RAID_GATE, float(map.ground.raid_road_end))
	gaps.append(road_polygon(raid_start, FieldMap.RAID_GATE,
		maxf(float(map.ground.raid_road_half_width), FieldMap.RAID_ROAD_HALF) + CLEARANCE))
	return gaps

static func road_polygon(start: Vector2, finish: Vector2, half_width: float) -> PackedVector2Array:
	var side := (finish - start).normalized().orthogonal() * half_width
	return PackedVector2Array([start - side, finish - side, finish + side, start + side])

static func rect_polygon(rect: Rect2) -> PackedVector2Array:
	return PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])

static func blocked(polygon: PackedVector2Array, rectangles: Array[Rect2], ground_gaps: Array[PackedVector2Array]) -> bool:
	var box := Rect2(polygon[0], Vector2.ZERO)
	for p: Vector2 in polygon:
		box = box.expand(p)
	for rect: Rect2 in rectangles:
		if box.intersects(rect, true):
			return true
	for bank: PackedVector2Array in ground_gaps:
		if not Geometry2D.intersect_polygons(polygon, bank).is_empty():
			return true
	return false

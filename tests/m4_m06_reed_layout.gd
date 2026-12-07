extends SceneTree
## Headless fixture. Optionally supply a different zones-v1.json as the user argument.

const Layout := preload("res://reed_demo/reed_layout.gd")
const Demo := preload("res://reed_demo/reed_layout.tscn")
var failures := 0


func _initialize() -> void:
	verify.call_deferred()


func verify() -> void:
	var args := OS.get_cmdline_user_args()
	var path := ProjectSettings.globalize_path("res://").path_join("../docs/map/zones-v1.json").simplify_path()
	if args.size() == 1:
		path = args[0]
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		push_error("Could not read " + path)
		quit(2)
		return
	var layout := Demo.instantiate() as Layout
	root.add_child(layout)
	if not layout.missing.is_empty():
		quit(1)
		return
	verify_map(layout, data)
	# The rain pools add visible water without closing the island to actors.
	var marked_puddles := 0
	for puddle in Layout.PUDDLES:
		var at := Vector2(puddle.x, puddle.y)
		if layout.water_depth(at) < 0.0:
			test(layout.is_walkable(at) and layout._nearest_puddle(at) > 0.0, "walkable shallow puddle")
			marked_puddles += 1
	test(marked_puddles >= 10, "shallow puddles on the walkable island")
	test(layout.has_node("PoolSpill") and layout.has_node("SurfaceWisp"), "pool spill and painted mist")
	verify_meshes(layout)
	layout.frame(Layout.BRIDGE_VIEW)
	var forward := -layout.camera.global_basis.z
	test(is_equal_approx(layout.camera.size, Layout.FieldMap.BASE_ORTHO_HEIGHT)
		and forward.is_equal_approx(-Layout.FieldMap.CAMERA_OFFSET.normalized()), "game camera")
	print("REED_TEST bridge_spans=%d channel_sections=%d loaded_pieces=%d placed_kinds=%d failures=%d" %
		[layout.bridge_spans.size(), layout.channel_sections.size(), layout._pieces.size(), layout.counts.size(), failures])
	layout.free()
	quit(1 if failures else 0)


func verify_map(layout: Layout, data: Dictionary) -> void:
	var region: Dictionary = data.zones.filter(func(z): return z.id == "reedwood").front()
	var polygon := points(region.polygon)
	polygon.append(polygon[0])
	test(polygon == Layout.ISLAND, "reedwood perimeter")
	var bridge := feature(data, "북쪽 나무다리")
	test(points(bridge.polyline) == [Layout.BRIDGE_NORTH, Layout.BRIDGE_SOUTH], "north bridge endpoints")
	test(is_equal_approx(float(bridge.width), Layout.BRIDGE_WIDTH), "north bridge width")
	var river := feature(data, "북쪽 물길")
	test(points(river.polyline) == Layout.NORTH_RIVER, "north river coordinates")
	test(is_equal_approx(float(river.width), Layout.NORTH_RIVER_WIDTH), "north river width")
	var pool := feature(data, "안개 소").circle as Array
	test(Vector2(pool[0], pool[1]) == Layout.POOL and float(pool[2]) == Layout.POOL_RADIUS, "pool coordinates and radius")
	test(not layout.is_walkable(Layout.POOL) and layout.is_walkable(Layout.POOL + Vector2(6.2, 0)), "pool shoreline")
	var aqueduct := feature(data, "옛 수로(높이 떠 있음, 안 막음)")
	test(points(aqueduct.polyline) == Layout.AQUEDUCT, "aqueduct bearings")
	var north_path: Dictionary = data.paths.filter(func(path: Dictionary) -> bool:
		return path.zone == "reedwood" and path.polyline.size() > 2 and path.polyline[2] == bridge.polyline[0]).front()
	test(points(north_path.polyline) == Layout.NORTH_PATH, "north path waypoints")
	test(is_equal_approx(float(north_path.width), Layout.APPROACH_WIDTH), "north path width")

	var previous := Layout.BRIDGE_NORTH.y
	for span in layout.bridge_spans:
		test(is_equal_approx(span.position.y, previous) and is_equal_approx(span.size.x, 4.0)
			and span.size.y <= Layout.GRID, "continuous 4 m deck")
		previous = span.end.y
	test(is_equal_approx(previous, Layout.BRIDGE_SOUTH.y), "full north bridge length")
	var approaches := [Vector2(103, -10), Layout.BRIDGE_SOUTH, Layout.BRIDGE_NORTH, Vector2(106, -33)]
	var reverse := approaches.duplicate()
	reverse.reverse()
	for route in [approaches, reverse]:
		for i in range(1, route.size()):
			var start: Vector2 = route[i - 1]
			var end: Vector2 = route[i]
			for sample in range(41):
				test(layout.is_walkable(start.lerp(end, sample / 40.0)), "walkable approach in both directions")
	for i in range(1, Layout.NORTH_RIVER.size()):
		var start: Vector2 = Layout.NORTH_RIVER[i - 1]
		var end: Vector2 = Layout.NORTH_RIVER[i]
		for sample in range(21):
			var at := start.lerp(end, sample / 20.0)
			test(layout.is_walkable(at) == (absf(at.x - 104.0) <= 2.0), "no walkable bypass across the north river")
	print("REED_MAP perimeter=%d river=%d bridge=4x18 pool=(126,-62) radius=6 approaches=2" %
		[polygon.size() - 1, Layout.NORTH_RIVER.size()])


func verify_meshes(layout: Layout) -> void:
	var max_triangles := 0
	var max_piece: StringName
	for id: StringName in layout._pieces:
		var triangles := 0
		for part: Dictionary in layout._pieces[id]:
			var mesh: ArrayMesh = part.mesh
			for i in mesh.get_surface_count():
				var indexed := mesh.surface_get_array_index_len(i)
				var vertices := mesh.surface_get_array_len(i)
				triangles += (indexed if indexed > 0 else vertices) / 3
		if triangles > max_triangles:
			max_triangles = triangles
			max_piece = id
		test(triangles > 0 and triangles <= 400, "%s triangle budget (%d)" % [id, triangles])

	for id in Layout.GROUND_MUD + Layout.GROUND_GRASS + Layout.GROUND_EDGE + Layout.SHORE:
		var bounds := bounds_of(layout._pieces[id])
		test(is_four_metre_plane(bounds) and is_zero_approx(bounds.position.y),
			"%s 4 m terrain tile at y=0: %s" % [id, bounds])
	var water := bounds_of(layout._pieces[&"water_a"])
	test(is_four_metre_plane(water) and is_equal_approx(water.position.y, Layout.WATER_Y),
		"water plane height: %s" % water)
	test(bounds_of(layout._pieces[&"water_bed"]).end.y < water.position.y, "bed below water")
	var reeds := {&"reed_low": 0.80, &"reed_mid": 1.44, &"reed_tall": 2.24,
		&"reed_patch_low": 0.80, &"reed_patch_mid": 1.44}
	for id: StringName in reeds:
		var bounds := bounds_of(layout._pieces[id])
		test(is_zero_approx(bounds.position.y) and is_equal_approx(bounds.end.y, reeds[id]), "reed height " + id)
	var channel := bounds_of(layout._pieces[&"channel_straight"])
	test(is_equal_approx(channel.size.z, Layout.GRID), "channel axis and length")
	var channel_width := horizontal_width_at(layout._pieces[&"channel_straight"], 0.77)
	var deck_width := horizontal_width_at(layout._pieces[&"boardwalk_4m"], 0.0)
	test(absf(channel_width - Layout.CHANNEL_WIDTH) < 0.001, "1.2 m clear channel width (%.6f)" % channel_width)
	test(absf(deck_width - Layout.BRIDGE_WIDTH) < 0.001, "4 m walkable boardwalk width (%.6f)" % deck_width)
	print("REED_WIDTHS channel=%.4f deck=%.4f" % [channel_width, deck_width])
	print("REED_MESH_BUDGET max=%d piece=%s all=%d" % [max_triangles, max_piece, layout._pieces.size()])


func horizontal_width_at(parts: Array, height: float) -> float:
	var left := INF
	var right := -INF
	for part: Dictionary in parts:
		var mesh: ArrayMesh = part.mesh
		for i in mesh.get_surface_count():
			for vertex: Vector3 in mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
				var local: Vector3 = part.pose * vertex
				if absf(local.y - height) < 0.001:
					left = minf(left, local.x)
					right = maxf(right, local.x)
	return right - left


func is_four_metre_plane(bounds: AABB) -> bool:
	# Imported planar meshes receive a positive bounding-box thickness.
	return is_equal_approx(bounds.size.x, 4.0) and is_equal_approx(bounds.size.z, 4.0) and bounds.size.y < 0.001


func bounds_of(parts: Array) -> AABB:
	var bounds: AABB = parts[0].pose * parts[0].mesh.get_aabb()
	for i in range(1, parts.size()):
		bounds = bounds.merge(parts[i].pose * parts[i].mesh.get_aabb())
	return bounds


func points(values: Array) -> Array:
	return values.map(func(pair): return Vector2(pair[0], pair[1]))


func feature(data: Dictionary, title: String) -> Dictionary:
	return data.features.filter(func(row): return row.name == title).front()


func test(ok: bool, what: String) -> void:
	if not ok:
		push_error(what)
		failures += 1

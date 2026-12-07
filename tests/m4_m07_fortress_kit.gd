extends SceneTree

const Kit := preload("res://fortress_demo/fortress_kit.gd")
const Layout := preload("res://fortress_demo/fortress_layout.gd")
const Demo := preload("res://fortress_demo/fortress_layout.tscn")
const FLOOR := ["stone_moss", "stone_worn", "stone_damp", "earth", "earth_rocky"]

var checks := 0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var kit := Kit.new()
	var most := 0
	var sources := {}
	for id: String in Kit.STOCK.keys() + Kit.CUSTOM:
		var piece := kit.build(id)
		check(piece != null, "Missing piece: " + id)
		if piece == null:
			continue
		root.add_child(piece)
		var tris := Kit.triangles(piece)
		most = maxi(most, tris)
		check(tris > 0 and tris <= 400, "%s uses %d triangles" % [id, tris])
		if Kit.STOCK.has(id):
			var mesh := piece.get_child(0) as MeshInstance3D
			var mat := mesh.get_surface_override_material(0) as ShaderMaterial
			check(mat != null and mat.get_shader_parameter("source_atlas") != null,
				"Stock material lost its source atlas: " + id)
			sources[piece.get_meta("stock_source")] = true
			if id.begins_with("wall") or id.begins_with("column") or id.begins_with("rubble"):
				check(mat.get_shader_parameter("base") == Kit.Stone and mat.get_shader_parameter("masonry"),
					"Weathering needs a stone base and surface mask: " + id)
				check(mat.next_pass == Kit.ToonKit.ink(Kit.EnvKit.THIN_INK_PROP, true),
					"Prop lost the field's thin ink profile: " + id)
			elif id in FLOOR:
				check(mat.next_pass == null, "A floor uses a silhouette pass: " + id)
		var bounds := piece_bounds(piece)
		if id in FLOOR:
			check(absf(bounds.size.x - 4.0) < 0.025 and absf(bounds.size.z - 4.0) < 0.025,
				"Grid floor is not four metres: " + id)
			check(bounds.get_center().abs().x < 0.025 and bounds.get_center().abs().z < 0.025,
				"Grid floor pivot is not centred: " + id)
		elif id in ["wall_low", "wall_high"]:
			check(absf(bounds.size.x - 4.0) < 0.025 and bounds.size.y >= 1.2 and bounds.size.y <= 2.0,
				"Straight wall does not meet module dimensions: " + id)
		elif id in ["plate", "plate_broken"]:
			check(absf(bounds.size.x - 2.0) < 0.04 and absf(bounds.size.z - 2.0) < 0.04,
				"Metal insert is not two metres: " + id)
			if id == "plate_broken":
				var recess := piece.get_node("RecessFloor") as MeshInstance3D
				var lip := piece.get_node("TornLip") as MeshInstance3D
				check(lip.get_aabb().end.y - (recess.position.y + recess.get_aabb().end.y) > 0.20,
					"Folded metal does not sit above the visible recess")
		elif id == "column":
			check(absf(bounds.size.y - 2.4) < 0.03, "Intact column height")
		elif id == "column_broken":
			check(absf(bounds.size.y - 0.8) < 0.03, "Broken column height")
		piece.free()
	for id in ["number_floor", "number_wall"]:
		for number in range(1, 4):
			var plaque := kit.build(id, number)
			var label := plaque.find_children("*", "Label3D", true, false)[0] as Label3D
			check(label.text == "ARK-%02d" % number, "Incorrect inscription")
			plaque.free()
	var scene := Demo.instantiate() as Layout
	root.add_child(scene)
	check(scene.missing.is_empty(), "Unbuilt layout pieces: %s" % str(scene.missing))
	check(scene.camera.projection == Camera3D.PROJECTION_ORTHOGONAL, "Preview is not orthographic")
	var direction := scene.sun.global_basis.z.normalized()
	check(scene.sun.light_color == Color("#C9694A") and direction.y > 0.25 and direction.y < 0.52,
		"Dusk requires a low red-orange light")
	check(direction.dot(Layout.FieldMap.ACROSS_N) < -0.5 and direction.dot(Layout.FieldMap.DOWN_N) < -0.45,
		"Dusk light should approach from the upper left on screen")
	var ambient := scene.environment.ambient_light_color
	check(ambient.b > ambient.r, "Shadow fill must be cool rather than red")
	check(scene.counts.size() >= 24, "Layout does not demonstrate most variants")
	check(not scene.is_walkable(Vector2(-10, -6)) and not scene.is_walkable(Vector2(-4.3, -6.1)),
		"Ruined walls and intact pillars should block movement")
	var main := [Layout.WALK_ROUTE.front(), Layout.WALK_ROUTE.back()]
	check(route_clear(scene, main[0], main[1]), "North to south route is obstructed")
	check(route_clear(scene, Layout.SIDE_EXITS[0], Layout.SIDE_EXITS[1]), "Cross route is obstructed")
	check(scene.find_children("*", "StaticBody3D", true, false).size() == scene.blocked.size(),
		"Collision bodies differ from declared footprints")
	scene.free()
	print("M4-M07 %d variants, %d unique CC0 meshes, max %d triangles, %d checks, %d failures" %
		[Kit.STOCK.size() + Kit.CUSTOM.size(), sources.size(), most, checks, failures])
	quit(1 if failures else 0)


func piece_bounds(piece: Node3D) -> AABB:
	var result := AABB()
	for child in piece.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		var bounds := mesh.global_transform * mesh.get_aabb()
		result = result.merge(bounds) if result.has_volume() else bounds
	return result


func route_clear(scene: Layout, from: Vector2, to: Vector2) -> bool:
	for i in range(101):
		var at := from.lerp(to, i / 100.0)
		for side in [Vector2.ZERO, Vector2(-0.3, 0), Vector2(0.3, 0), Vector2(0, 0.3), Vector2(0, -0.3)]:
			if not scene.is_walkable(at + side):
				return false
	return true


func check(ok: bool, detail: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(detail)

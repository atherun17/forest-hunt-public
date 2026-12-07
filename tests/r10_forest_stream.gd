extends SceneTree

const Forest := preload("res://forest.gd")
const Map := preload("res://field_map.gd")
const SAMPLES := [Vector2.ZERO, Vector2(100, 0), Vector2(0, -150),
	Vector2(325, 190), Vector2(-55, 60), Vector2(-60, -195)]
var failed := 0


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, what: String) -> void:
	if not ok:
		failed += 1
		print("FAIL ", what)


func transforms(forest: Forest) -> Array:
	var snapshot := []
	for node in forest.prop_nodes:
		snapshot.append(node.get_meta("spots").duplicate())
	return snapshot


func run() -> void:
	var forest := Forest.new()
	forest.regions.count = 3
	root.add_child(forest)
	var batches := forest.find_children("*", "MultiMeshInstance3D", false, false)
	check(batches.size() >= 8 and batches.size() <= 14, "actual MultiMesh node count")
	var initial_bounds := forest.get_node("WindmillMeadow").mesh.get_aabb() as AABB
	check(initial_bounds.size.x >= 400.0 and initial_bounds.size.z >= 400.0, "ground covers the full field")
	var initial := transforms(forest)
	var price := {}
	for node: MultiMeshInstance3D in batches:
		var mesh := node.multimesh.mesh as ArrayMesh
		var triangles := 0
		for surface in mesh.get_surface_count():
			var indices := mesh.surface_get_array_index_len(surface)
			var corners := indices if indices > 0 else mesh.surface_get_array_len(surface)
			var material := mesh.surface_get_material(surface)
			while material:
				triangles += corners / 3
				material = material.next_pass
		price[node] = triangles

	for uv: Vector2 in SAMPLES:
		forest.stream_at(Map.world(uv))
		var triangles := 0
		var trees := 0
		var rocks := 0
		for node: MultiMeshInstance3D in batches:
			var spots: Array = node.get_meta("spots")
			check(node.multimesh.instance_count == spots.size(), "submitted positions match batch count")
			triangles += int(price[node]) * node.multimesh.instance_count
			for tf: Transform3D in spots:
				var offset := Vector2(tf.origin.x, tf.origin.z) - uv
				if offset.length() < 30.0:
					var id: String = node.get_meta("prop_id")
					trees += int(node.get_meta("prop_kind") == "big")
					rocks += int(id.begins_with("rock_"))
		print("field %s: nodes=%d triangles=%d trees30=%d rocks30=%d" % [uv, batches.size(), triangles, trees, rocks])
		check(triangles <= 60000 and triangles == forest.prop_tris, "whole submitted prop budget at %s" % uv)
		if uv.length() > Map.SANCTUARY_RADIUS:
			check(trees + rocks >= 12 and trees >= 5 and rocks >= 1, "populated forest within 30 m at %s" % uv)

	# Every possible camera cell is checked, including the higher-density border.
	var peak := 0
	var peak_pos := Vector2.ZERO
	for y in range(-204, 205, 12):
		for x in range(-72, 349, 12):
			var uv := Vector2(x, y)
			forest.stream_at(Map.world(uv))
			if forest.prop_tris > peak:
				peak = forest.prop_tris
				peak_pos = uv
	check(peak <= 60000, "all streaming cells fit the 60k budget")
	forest.stream_at(Map.world(Vector2.ZERO))
	check(transforms(forest) == initial, "revisiting restores the same positions, rotations and scales")
	print("r10_forest_stream peak=%d at %s failures=%d" % [peak, peak_pos, failed])
	forest.free()
	quit(1 if failed else 0)

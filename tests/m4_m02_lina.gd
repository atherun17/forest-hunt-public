extends SceneTree

const MODEL := "res://assets/models/lina.glb"
const Motion := preload("res://art/companion_motion.gd")
var checks := 0
var failures := 0

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _initialize() -> void:
	call_deferred("run")

func triangles(piece: MeshInstance3D) -> int:
	var count := 0
	for surface in piece.mesh.get_surface_count():
		var mesh := piece.mesh as ArrayMesh
		if mesh:
			var indices := mesh.surface_get_array_index_len(surface)
			count += int((indices if indices else mesh.surface_get_array_len(surface)) / 3)
	return count

func run() -> void:
	var model := load(MODEL) as PackedScene
	check(model != null, "Lina must load as a Godot scene")
	if not model:
		quit(1)
		return
	var actor := Node3D.new()
	root.add_child(actor)
	var motion := Motion.mount(actor, "lina")
	check(motion != null, "Approved Lina mounts through companion controller")
	var player := actor.find_child("AnimationPlayer", true, false) as AnimationPlayer
	for clip in Motion.LINA_FIELD + [&"talk", &"walk"]:
		check(player != null and player.has_animation(clip) and player.get_animation(clip).length > 0.2, "Missing or empty Lina clip: " + clip)
	for retired in [&"throw", &"skill_basic", &"skill_unique", &"skill_ultimate"]:
		check(player != null and not player.has_animation(retired), "Retired animation is absent: " + str(retired))
	var skeletons := actor.find_children("*", "Skeleton3D", true, false)
	check(skeletons.size() == 1, "Lina has one common skeleton")
	if skeletons.size() != 1:
		actor.free()
		quit(1)
		return
	var rig := skeletons[0] as Skeleton3D
	var hand := rig.find_bone(&"hand_r")
	check(hand >= 0 and rig.get_bone_count() == 66, "Canonical 66-bone companion rig")
	var grip := rig.get_node_or_null("DaggerGrip") as BoneAttachment3D
	check(grip != null and grip.bone_idx == hand and grip.get_child_count() == 1, "Separate dagger attached to right hand")
	var sheath := rig.get_node_or_null("HipSheath") as BoneAttachment3D
	check(sheath != null and sheath.bone_idx == rig.find_bone(&"pelvis"), "Scabbard follows pelvis")
	var sheath_count := 0
	var body_count := 0
	var prop_count := 0
	for piece: MeshInstance3D in actor.find_children("*", "MeshInstance3D", true, false):
		if not piece.mesh:
			continue
		if grip and grip.is_ancestor_of(piece):
			prop_count += triangles(piece)
			check(piece.skin == null, "Dagger is a separate rigid prop")
		elif sheath and sheath.is_ancestor_of(piece):
			sheath_count += triangles(piece)
		else:
			body_count += triangles(piece)
			check(piece.skin != null, "Body is skinned")
			for surf in piece.mesh.get_surface_count():
				var data := piece.mesh.surface_get_arrays(surf)
				var w: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS]
				var valid := not w.is_empty() and w.size() % 4 == 0
				for i in range(0, w.size(), 4):
					valid = valid and absf(w[i]+w[i+1]+w[i+2]+w[i+3]-1.0) < .002
				check(valid, "All skin vertices have normalized four weights")
	check(body_count == 2373 and prop_count == 84 and sheath_count == 36 and body_count+prop_count+sheath_count <= 2500, "Approved body and full equipment triangle budget")
	if grip and player and player.has_animation("attack"):
		player.play("attack")
		player.seek(.1, true)
		await process_frame
		var before := grip.global_position
		player.seek(player.get_animation("attack").length * .42, true)
		await process_frame
		check(grip.global_position.distance_to(before) > .02, "Dagger follows hand during thrust")
	if grip and sheath and grip.get_child_count() == 1:
		var dagger := grip.get_child(0) as Node3D
		var drawn := dagger.transform
		motion.set_dagger_state(Motion.DaggerState.IN_SHEATH)
		check(sheath.is_ancestor_of(dagger) and dagger.visible and dagger.transform.is_equal_approx(Motion.SHEATHED_GRIP), "Same dagger seats at the scabbard mouth")
		motion.set_dagger_state(Motion.DaggerState.RELEASED)
		check(not dagger.visible, "Hand and hip are empty while the host places a loose dagger")
		motion.set_dagger_state(Motion.DaggerState.IN_HAND)
		check(dagger.get_parent() == grip and dagger.visible and dagger.transform.is_equal_approx(drawn), "Picking it up restores the original hand grip")
	var town: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/town_map.json"))
	var inn_model := ""
	for place in town.places:
		if place.id == "inn" and place.npc.get("animation") == "idle":
			inn_model = place.npc.model
	check(inn_model == MODEL, "Inn uses the same idle rig as expedition")
	actor.free()
	print("M4-M02 LINA checks=%d failures=%d body=%d dagger=%d sheath=%d" % [checks, failures, body_count, prop_count, sheath_count])
	quit(1 if failures else 0)

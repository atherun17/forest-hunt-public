extends SceneTree

const MODEL := "res://assets/models/valen.glb"
const Motion := preload("res://art/companion_motion.gd")
const ToonKit := preload("res://art/toon_kit.gd")
var checks := 0
var failures := 0

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


# Principal length and broadest face come from the exported board, including its
# hand socket. Check those axes on the rig that Godot actually animates.
func check_shield_poses(piece: MeshInstance3D, mount: BoneAttachment3D, rig: Skeleton3D, player: AnimationPlayer) -> void:
	var arrays := piece.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var center := Vector3.ZERO
	for p in verts:
		center += p
	center /= verts.size()
	var long_axis := Vector3.UP
	for step in 16:
		var direction := Vector3.ZERO
		for p in verts:
			var rel := p - center
			direction += rel * rel.dot(long_axis)
		long_axis = direction.normalized()
	# The traced board lies in the bind X/Y plane. Use its width axis
	# instead of picking one triangle from the raised boss or rolled rim.
	var normal := Vector3.RIGHT.cross(long_axis).normalized()
	var hand := rig.find_bone("hand_l")
	var grip := mount.global_transform.affine_inverse() * piece.global_transform
	player.play("idle")
	player.seek(0, true)
	var at_rest := rig.get_bone_global_pose(hand) * grip * center
	for clip in ["talk", "bash"]:
		player.play(clip)
		var duration := player.get_animation(clip).length
		var upright := 1.0
		var max_drift := Vector3.ZERO
		for k in 31:
			player.seek(duration * k / 30.0, true)
			var moving := rig.get_bone_global_pose(hand) * grip
			upright = minf(upright, absf((moving.basis * long_axis).normalized().dot(Vector3.UP)))
			max_drift = max_drift.max((moving * center - at_rest).abs())
		check(upright > 0.94, "Shield stays upright over the whole " + clip + " clip")
		if clip == "talk":
			# Keep the board next to the hip. It needs extra forward clearance for the coat.
			check(max_drift.x < 0.05 and max_drift.y < 0.05 and max_drift.z < 0.14,
					"Talking shield stays beside the left hip at idle height")
		else:
			player.seek(duration * 0.42, true)
			var strike := rig.get_bone_global_pose(hand) * grip
			var position := strike * center
			check(position.z - at_rest.z > 0.35 and position.y > at_rest.y + 0.25,
					"Bash pushes the board forward and raises it to chest height")
			check(absf((strike.basis * normal).normalized().dot(Vector3.BACK)) > 0.94,
					"Bash presents the broad face to the opponent")

	player.play("skill_ultimate")
	var wall_length := player.get_animation("skill_ultimate").length
	var lowest := INF
	var highest := -INF
	var vertical := 1.0
	for phase: float in [0.50, 0.60, 0.70, 0.76]:
		player.seek(wall_length * phase, true)
		var plant := rig.get_bone_global_pose(hand) * grip
		vertical = minf(vertical, absf((plant.basis * long_axis).normalized().dot(Vector3.UP)))
		var edge := INF
		for point in verts:
			edge = minf(edge, (plant * point).y)
		lowest = minf(lowest, edge)
		highest = maxf(highest, edge)
	check(vertical > 0.98, "Knight's Wall keeps the board upright throughout its brace")
	# The approved board is shorter. Keep it above ground and beside the boots.
	check(lowest >= -0.005 and highest <= 0.09,
			"Knight's Wall holds the bottom edge near the ground (%.3f–%.3f m)" % [lowest, highest])


func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var actor := Node3D.new()
	root.add_child(actor)
	var motion := Motion.mount(actor, "valen")
	check(motion != null, "Valen and separate equipment mount through the production controller")
	if not motion:
		actor.free()
		quit(1)
		return
	motion.set_physics_process(false)
	var skeletons := actor.find_children("*", "Skeleton3D", true, false)
	check(skeletons.size() == 1, "The body and both weapons use one skeleton")
	var player := actor.find_child("AnimationPlayer", true, false) as AnimationPlayer
	for clip in ["idle", "walk", "bash", "talk", "skill_ultimate"]:
		check(player != null and player.has_animation(clip) and player.get_animation(clip).length > 0.4, "Playable clip: " + clip)
	if skeletons.size() == 1:
		var rig := skeletons[0] as Skeleton3D
		check(rig.get_bone_count() == 66, "Factory skeleton has 66 bones")
		var sword := rig.get_node_or_null("SwordGrip") as BoneAttachment3D
		var shield := rig.get_node_or_null("ShieldGrip") as BoneAttachment3D
		check(sword != null and sword.bone_idx == rig.find_bone("hand_r"), "Sword follows the right hand")
		check(shield != null and shield.bone_idx == rig.find_bone("hand_l"), "Shield follows the left hand")
		if shield != null:
			var parts := shield.find_children("*", "MeshInstance3D", true, false)
			check(parts.size() == 1, "Shield socket carries one mesh")
			if parts.size() == 1 and player:
				check_shield_poses(parts[0], shield, rig, player)
	var triangles := 0
	var atlases := {}
	var pieces := actor.find_children("*", "MeshInstance3D", true, false)
	for piece: MeshInstance3D in pieces:
		var mesh := piece.mesh as ArrayMesh
		if not mesh:
			continue
		for surface in mesh.get_surface_count():
			var indices := mesh.surface_get_array_index_len(surface)
			triangles += int(indices / 3) if indices else int(mesh.surface_get_array_len(surface) / 3)
			check(not (mesh.surface_get_format(surface) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS), "At most four bone influences")
			var material := mesh.surface_get_material(surface) as StandardMaterial3D
			var texture := material.albedo_texture if material else null
			check(texture != null and texture.get_width() == 1024 and texture.get_height() == 1024, "1024px albedo")
			if texture:
				atlases[texture] = true
			var painted := piece.get_active_material(surface) as ShaderMaterial
			check(painted != null and painted.shader == ToonKit.TOON and
				painted.get_shader_parameter("albedo_texture") == texture, "Toon material uses the approved atlas")
	check(atlases.size() == 3, "Body, sword and shield have separate atlases")
	check(triangles > 0 and triangles <= 2000, "Body, sword and shield fit the 2,000-triangle budget")
	var town: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/town_map.json"))
	var guild := {}
	for place in town.places:
		if place.id == "guild":
			guild = place.npc
	check(guild.get("model", "") == MODEL and guild.get("animation", "") == "idle", "Guild spawns this rig and its idle")
	actor.free()
	print("M4-M01 VALEN checks=%d failures=%d triangles=%d" % [checks, failures, triangles])
	quit(1 if failures else 0)

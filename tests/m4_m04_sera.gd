extends SceneTree

const Arena := preload("res://game.gd")
const FieldMap := preload("res://field_map.gd")
const Main := preload("res://main.tscn")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")
const MODEL := "res://assets/models/sera.glb"
const CLIPS := ["idle", "walk", "heal", "ward", "dodge"]
const LANDMARKS := ["DEF-hips", "DEF-head", "DEF-hand.L", "DEF-hand.R", "DEF-foot.L", "DEF-foot.R"]
const POSE_STEPS := 32
const DEF := "res://data/companions/sera.json"

var checks := 0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func run() -> void:
	root.size = Vector2i(1280, 720)
	root.content_scale_size = root.size
	var packed := load(MODEL) as PackedScene if ResourceLoader.exists(MODEL, "PackedScene") else null
	check(packed != null, "The approved Sera GLB must be imported as a PackedScene")
	if packed != null:
		var asset := packed.instantiate() as Node3D
		root.add_child(asset)
		check_asset(asset)
		asset.free()
	await check_shrine()
	print("M4-M04 SERA checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func check_asset(asset: Node3D) -> void:
	var file := FileAccess.open(MODEL, FileAccess.READ)
	check(file != null and file.get_length() <= 3000000, "The actual GLB is within 3 MB")
	var skeletons := asset.find_children("*", "Skeleton3D", true, false)
	var player := asset.find_child("AnimationPlayer", true, false) as AnimationPlayer
	check(skeletons.size() == 1 and player != null, "The export contains one rig and an AnimationPlayer")
	if skeletons.size() != 1 or player == null:
		return
	var rig := skeletons[0] as Skeleton3D
	check(rig.get_bone_count() > 0 and rig.get_bone_count() <= 60, "The imported skeleton fits the mobile bone budget")
	var atlas: Texture2D
	var triangles := 0
	var bounds := AABB()
	for piece: MeshInstance3D in asset.find_children("*", "MeshInstance3D", true, false):
		var mesh := piece.mesh as ArrayMesh
		if mesh == null:
			continue
		var piece_bounds := (asset.global_transform.affine_inverse() * piece.global_transform) * mesh.get_aabb()
		bounds = bounds.merge(piece_bounds) if triangles > 0 else piece_bounds
		check(piece.skin != null and piece.get_node_or_null(piece.skeleton) == rig,
			"Mesh uses the Sera skeleton: " + str(piece.name))
		for surface in mesh.get_surface_count():
			var index_count := mesh.surface_get_array_index_len(surface)
			var element_count := index_count if index_count > 0 else mesh.surface_get_array_len(surface)
			triangles += floori(element_count / 3.0)
			var paint := mesh.surface_get_material(surface) as StandardMaterial3D
			var texture := paint.albedo_texture if paint != null else null
			check(texture != null and texture.get_size() == Vector2(1024, 1024), "1024px color atlas")
			if atlas == null:
				atlas = texture
			check(texture == atlas, "Every skinned surface shares the same color atlas")
			var format := mesh.surface_get_format(surface)
			check((format & Mesh.ARRAY_FORMAT_WEIGHTS) != 0 and (format & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS) == 0,
				"Skinned surface uses at most four bone influences")
	check(triangles > 0 and triangles <= 8000, "Combined mesh fits the triangle budget")
	check(absf(bounds.size.y - 1.673) <= 0.015, "Exported mesh is 1.673 m tall within import tolerance")
	print("SERA GLB bytes=%d triangles=%d height_m=%.4f bones=%d sha256=%s" % [
		file.get_length() if file else 0, triangles, bounds.size.y, rig.get_bone_count(), FileAccess.get_sha256(MODEL)])
	check_clips(rig, player)


func check_clips(rig: Skeleton3D, player: AnimationPlayer) -> void:
	var bones := PackedInt32Array()
	for landmark: String in LANDMARKS:
		bones.append(rig.find_bone(landmark))
	check(not bones.has(-1), "Imported humanoid has hips, head, both hands and both feet")
	if bones.has(-1):
		return
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var traces := {}
	for clip: String in CLIPS:
		var anim := player.get_animation(clip) if player.has_animation(clip) else null
		check(anim != null and anim.length > 0.2, "Playable exported clip: " + clip)
		if anim == null or anim.length <= 0.2:
			continue
		var first := PackedVector3Array()
		var trace := PackedVector3Array()
		var excursion := 0.0
		var scale_error := 0.0
		var hip_low := INF
		var torso_low := 1.0
		var stride := Vector2(INF, -INF)
		var reference_lengths := PackedFloat32Array()
		reference_lengths.resize(rig.get_bone_count())
		var segment_drift := 0.0
		player.play(clip)
		for step in range(POSE_STEPS + 1):
			player.seek(anim.length * step / POSE_STEPS, true)
			rig.force_update_all_bone_transforms()
			var pose := PackedVector3Array()
			for bone in bones:
				pose.append(rig.to_global(rig.get_bone_global_pose(bone).origin))
			if step == 0:
				first = pose
			trace.append_array(pose)
			for i in pose.size():
				excursion = maxf(excursion, pose[i].distance_to(first[i]))
			for bone in rig.get_bone_count():
				var scale_delta := (rig.get_bone_pose_scale(bone) - rig.get_bone_rest(bone).basis.get_scale()).abs()
				scale_error = maxf(scale_error, maxf(scale_delta.x, maxf(scale_delta.y, scale_delta.z)))
				var parent := rig.get_bone_parent(bone)
				if parent >= 0:
					var length := rig.get_bone_global_pose(bone).origin.distance_to(rig.get_bone_global_pose(parent).origin)
					if step == 0:
						reference_lengths[bone] = length
					elif bone != bones[0]:
						# Pelvis translation drives the roll; limb segments retain their lengths.
						segment_drift = maxf(segment_drift, absf(length - reference_lengths[bone]))
			hip_low = minf(hip_low, pose[0].y)
			torso_low = minf(torso_low, (pose[1] - pose[0]).normalized().dot(Vector3.UP))
			var foot_offset := pose[4].z - pose[5].z
			stride = Vector2(minf(stride.x, foot_offset), maxf(stride.y, foot_offset))

		check(excursion > 0.008, "Actual skeleton moves during " + clip)
		check(scale_error < 0.01 and segment_drift < 0.012, "Rig scale and limb lengths remain stable in " + clip)
		if clip == "walk":
			check(stride.x < -0.04 and stride.y > 0.04, "Walk alternates which foot leads")
		if clip == "dodge" and traces.has("idle"):
			var idle: PackedVector3Array = traces.idle
			check(hip_low < idle[0].y - 0.18 and torso_low < 0.45,
				"Dodge drops the hips and rotates the body into a roll")
		for other_clip: String in traces:
			var other: PackedVector3Array = traces[other_clip]
			var separation := 0.0
			for i in trace.size():
				separation = maxf(separation, trace[i].distance_to(other[i]))
			check(separation > 0.04, clip + " has a distinct rig trajectory from " + other_clip)
		traces[clip] = trace
		print("SERA POSE %s seconds=%.3f samples=%d excursion_m=%.4f scale_error=%.5f limb_drift_m=%.5f hip_min_m=%.4f torso_up_min=%.3f foot_z_m=[%.3f,%.3f]" %
			[clip, anim.length, POSE_STEPS + 1, excursion, scale_error, segment_drift, hip_low, torso_low, stride.x, stride.y])


func check_shrine() -> void:
	var appearance: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DEF)).appearance
	check(appearance.model_path == MODEL and appearance.model_status == "exists",
		"Companion data points to the approved Sera model")
	var scratch := Scratch.create("m4-m04-sera")
	var profile := Profile.new(scratch.path_join("profile.json"))
	profile.data.seen_village_tutorial = true
	Arena.launch_next_run = true
	var game := Main.instantiate() as Arena
	game.profile = profile
	game.audio.playback_enabled = false
	root.add_child(game)
	if game.mode == game.Mode.PICK_WEAPON:
		game.form_ui._pick_weapon("sword")
	check(game.mode == Arena.Mode.PLAYING and is_equal_approx(game.camera.size, game.field_camera_height(Arena.Profile.DEFAULT_CAMERA_DISTANCE)),
		"Continuous play starts at the default field zoom")
	var resident: Dictionary = game.town.places.hearth.npc
	var mount := game.town.ground.get_node("hearth_access") as Node3D
	var player := mount.find_child("AnimationPlayer", true, false) as AnimationPlayer
	check(resident.model == MODEL, "Town data points to the approved Sera model")
	var body := mount.find_child("sera", true, false) as MeshInstance3D
	check(body != null and is_equal_approx(body.mesh.get_aabb().size.y * body.global_basis.get_scale().y,
		CompanionMotion.BODY_HEIGHT_M), "The mounted body uses the party height")
	check(player != null and player.current_animation == &"idle" and player.is_playing() and
		player.get_animation("idle").loop_mode == Animation.LOOP_LINEAR, "Sera loops the imported idle at the wardstone")
	game.hero.position = game.to_local(mount.global_position + game.town.ground.global_basis.z * 0.85)
	await physics_frame
	check(game.town.near_id() == "hearth", "The wardstone can be reached at Sera's access point")
	game.open_visit("hearth")
	check(game.visiting == "hearth" and game.hub.visible and paused, "Normal wardstone interaction opens the service")
	game.close_visit()
	check(game.visiting.is_empty() and not game.hub.visible and not paused, "Closing the service restores the game")
	game.free()
	Scratch.clear(scratch)

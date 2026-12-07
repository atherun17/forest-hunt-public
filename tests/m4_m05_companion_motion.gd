extends SceneTree

const Game := preload("res://game.gd")
const Main := preload("res://main.tscn")
const Motion := preload("res://art/companion_motion.gd")
const Scratch := preload("test_scratch.gd")
const FACILITIES := {"lina": "inn", "kyle": "forge", "sera": "hearth", "valen": "guild"}
const CLIPS := [&"idle", &"walk", &"attack", &"skill_basic", &"skill_unique", &"skill_ultimate", &"hit", &"down"]
const BONES := ["DEF-head", "DEF-hips", "DEF-hand.L", "DEF-hand.R", "DEF-foot.L", "DEF-foot.R"]
const FACTORY_BONES := {
	"DEF-head": "Head", "DEF-hips": "pelvis",
	"DEF-upper_arm.L": "upperarm_l", "DEF-upper_arm.R": "upperarm_r",
	"DEF-hand.L": "hand_l", "DEF-hand.R": "hand_r",
	"DEF-foot.L": "foot_l", "DEF-foot.R": "foot_r",
}
const STEP := 1.0 / 60.0

var checks := 0
var failures := 0
var clips_tested := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func run() -> void:
	var scratch := Scratch.create("m4-m05-companion-motion")
	var profile := Game.Profile.new(scratch.path_join("profile.json"))
	profile.data.seen_village_tutorial = true
	var game := Main.instantiate() as Game
	game.profile = profile
	game.audio.playback_enabled = false
	game.words = Game.VillageText.new("ko")
	root.add_child(game)
	if game.mode == game.Mode.PICK_WEAPON:
		game.form_ui._pick_weapon("sword")
	for who: String in FACILITIES:
		var town_actor := game.town.ground.get_node(FACILITIES[who] + "_access") as Node3D
		var resident := town_actor.get_node_or_null("CompanionMotion") as Motion
		check(resident != null and resident.current == &"idle", who + " uses the controller on the normal town path")
		var town_player := town_actor.find_child("AnimationPlayer", true, false) as AnimationPlayer
		await physics_frame
		var at := town_player.current_animation_position
		await physics_frame
		check(town_player.current_animation_position > at, who + " town idle advances")

		var field_actor := Node3D.new()
		game.add_child(field_actor)
		var controller := Motion.mount(field_actor, who)
		check(controller != null, who + " mounts via the field API")
		if controller:
			controller.set_physics_process(false)
			validate_clips(field_actor, who)
			validate_transitions(controller, field_actor, who)
			validate_review_poses(field_actor, who)
		field_actor.free()
		var place: String = FACILITIES[who]
		var access: Vector3 = town_actor.global_position + game.town.ground.global_basis.z * 0.9
		game.hero.position = game._hero_field_position(game.to_local(access))
		check(game.town.near_id() == place, who + " has a reachable place")
		game.open_visit(place)
		check(game.visiting == place and game.hub.visible and paused, who + " retains normal facility")
		var talk := game.hub.find_child("Talk", true, false) as Button
		if talk != null:
			talk.pressed.emit()
		check(talk != null and game.hub.reading_dialogue, who + " retains the conversation entry point")
		var before := town_player.current_animation_position
		await physics_frame
		await physics_frame
		check(is_equal_approx(town_player.current_animation_position, before), who + " animation respects facility pause")
		game.close_visit()
		check(game.visiting.is_empty() and not paused, who + " resumes the world on close")

	game.free()
	Scratch.clear(scratch)
	check(clips_tested == 32, "All 32 action clips evaluated")
	print("M4-M05 motions=%d/32 checks=%d failures=%d" % [clips_tested, checks, failures])
	quit(1 if failures else 0)


func measurement_bone(rig: Skeleton3D, legacy: String) -> int:
	var index := rig.find_bone(legacy)
	return index if index >= 0 else rig.find_bone(FACTORY_BONES[legacy])


func pose_positions(rig: Skeleton3D, indices: Array[int]) -> PackedVector3Array:
	rig.force_update_all_bone_transforms()
	var points := PackedVector3Array()
	for i in indices:
		points.append(rig.get_bone_global_pose(i).origin)
	return points


func vertex_delta(before: PackedVector3Array, after: PackedVector3Array) -> float:
	var magnitude := 0.0
	for i in mini(before.size(), after.size()):
		magnitude = maxf(magnitude, before[i].distance_to(after[i]))
	return magnitude


func skinned_vertices(rig: Skeleton3D, skin: Skin, surface: Array) -> PackedVector3Array:
	# The headless renderer has no registered GPU skin. Evaluate the imported
	# vertex/bind arrays with Godot's sampled skeleton transforms instead.
	var transforms: Array[Transform3D] = []
	for bind in skin.get_bind_count():
		var name := skin.get_bind_name(bind)
		var bone := rig.find_bone(name) if name != &"" else skin.get_bind_bone(bind)
		transforms.append(rig.get_bone_global_pose(bone) * skin.get_bind_pose(bind))
	var vertices: PackedVector3Array = surface[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = surface[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = surface[Mesh.ARRAY_WEIGHTS]
	@warning_ignore("integer_division")
	var influences := weights.size() / vertices.size()
	var result := PackedVector3Array()
	for vertex in vertices.size():
		var point := Vector3.ZERO
		for influence in influences:
			var index := vertex * influences + influence
			if weights[index] > 0.0:
				point += (transforms[bones[index]] * vertices[vertex]) * weights[index]
		result.append(point)
	return result


func validate_clips(actor: Node3D, who: String) -> void:
	var rig := actor.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var player := actor.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var mesh := actor.find_child(who, true, false) as MeshInstance3D
	if mesh == null:
		mesh = actor.find_child("Outfit", true, false) as MeshInstance3D
	var indices: Array[int] = []
	for bone in BONES:
		indices.append(measurement_bone(rig, bone))
	var root_bone := rig.find_bone("root")
	check(mesh != null and root_bone >= 0 and -1 not in indices, who + " has skinned body and measurement bones")
	if mesh == null or root_bone < 0 or -1 in indices:
		return
	var origins: Dictionary = {}
	var surface := mesh.mesh.surface_get_arrays(0)
	var field_clips: Array = Motion.LINA_FIELD if who == "lina" else CLIPS
	for clip: StringName in field_clips:
		var resource := Motion.WALK_CLIP if clip == &"walk" else clip
		var anim := player.get_animation(resource)
		var looping := clip in [&"idle", &"walk", Motion.WALK_CLIP, &"run"]
		check(anim.length >= 0.33 and anim.length <= 2.55 and
			anim.loop_mode == (Animation.LOOP_LINEAR if looping else Animation.LOOP_NONE),
			"%s %s duration and loop mode" % [who, clip])
		player.stop()
		player.play(resource)
		player.advance(0.0)
		var start := pose_positions(rig, indices)
		var root_origin := rig.get_bone_global_pose(root_bone).origin
		var first_mesh := skinned_vertices(rig, mesh.skin, surface)
		var trace := PackedVector3Array()
		var max_pose := 0.0
		var max_mesh := 0.0
		var root_drift := 0.0
		var peak_phase := 0.0
		for sample in range(1, 33):
			var phase := sample / 32.0
			player.seek(anim.length * phase, true)
			var points := pose_positions(rig, indices)
			var excursion := vertex_delta(start, points)
			if excursion > max_pose:
				max_pose = excursion
				peak_phase = phase
			trace.append_array(points)
			root_drift = maxf(root_drift, root_origin.distance_to(rig.get_bone_global_pose(root_bone).origin))
			if sample % 4 == 0:
				max_mesh = maxf(max_mesh, vertex_delta(first_mesh, skinned_vertices(rig, mesh.skin, surface)))
		var terminal := pose_positions(rig, indices)
		check(max_pose > (0.007 if clip == &"idle" else 0.045) and peak_phase > 0.0, "%s %s varies across time" % [who, clip])
		check(first_mesh.size() > 1000 and max_mesh > 0.008, "%s %s deforms Godot's skinned vertices" % [who, clip])
		check(root_drift < 0.012, "%s %s is in place" % [who, clip])
		if looping:
			check(vertex_delta(start, terminal) < 0.055, "%s %s closes its loop" % [who, clip])
		if clip == &"down":
			check(terminal[0].y < start[0].y * 0.46 and terminal[1].y < start[1].y * 0.60,
				who + " finishes near the ground")
		for other: StringName in origins:
			check(vertex_delta(trace, origins[other]) > 0.065,
				"%s %s is distinct from %s" % [who, clip, other])
		origins[clip] = trace
		print("POSE %s %s seconds=%.3f samples=33 skin_samples=9 vertices=%d bone_delta=%.4fm mesh_delta=%.4fm root_delta=%.5fm peak=%.3f head_end=%.3fm hip_end=%.3fm" %
			[who, clip, anim.length, first_mesh.size(), max_pose, max_mesh, root_drift, peak_phase, terminal[0].y, terminal[1].y])
		clips_tested += 1
	player.stop()
	player.play(&"idle")
	player.advance(0.0)


func validate_review_poses(actor: Node3D, who: String) -> void:
	if who == "sera":
		return
	var rig := actor.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var player := actor.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var hips := measurement_bone(rig, "DEF-hips")
	var left := measurement_bone(rig, "DEF-upper_arm.L")
	var right := measurement_bone(rig, "DEF-upper_arm.R")
	var hand := measurement_bone(rig, "DEF-hand.R")
	var left_foot := measurement_bone(rig, "DEF-foot.L")
	var right_foot := measurement_bone(rig, "DEF-foot.R")
	var has_bones := -1 not in [hips, left, right, hand, left_foot, right_foot]
	check(has_bones, who + " has review measurement bones")
	if not has_bones:
		return
	var recoiling := who == "lina"
	var clip_name := &"stagger" if recoiling else &"hit"
	var length := player.get_animation(clip_name).length
	player.stop()
	player.play(clip_name)
	player.advance(0.0)
	rig.force_update_all_bone_transforms()
	var left_start := rig.get_bone_global_pose(left_foot).origin.z
	var right_start := rig.get_bone_global_pose(right_foot).origin.z
	var maximum := 0.0
	var step_back := 0.0
	for sample in range(65):
		player.seek(length * sample / 64.0, true)
		rig.force_update_all_bone_transforms()
		var shoulder := (rig.get_bone_global_pose(left).origin + rig.get_bone_global_pose(right).origin) * .5
		var torso := shoulder - rig.get_bone_global_pose(hips).origin
		var tilt := -atan2(torso.z, torso.y) if recoiling else torso.angle_to(Vector3.UP)
		maximum = maxf(maximum, rad_to_deg(tilt))
		step_back = maxf(step_back, maxf(left_start - rig.get_bone_global_pose(left_foot).origin.z,
			right_start - rig.get_bone_global_pose(right_foot).origin.z))
	if recoiling:
		check(maximum > 12.0 and step_back > .12, "Lina staggers backwards, plants a foot and leans back")
	else:
		check(maximum <= 15.15, "%s imported hit stays within a 15-degree torso tilt (%.2f)" % [who, maximum])
		check(step_back >= .0295, "%s imported hit takes one backward step (%.3f m)" % [who, step_back])



func ticks(controller: Motion, count: int) -> void:
	for i in count:
		controller.step(STEP)


func validate_transitions(controller: Motion, actor: Node3D, who: String) -> void:
	var player := actor.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var rig := actor.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var head := measurement_bone(rig, "DEF-head")
	var markers: Array[StringName] = []
	var ended: Array[StringName] = []
	controller.action_marker.connect(func(clip): markers.append(clip))
	controller.action_ended.connect(func(clip): ended.append(clip))
	ticks(controller, 20)
	check(controller.current == &"idle" and player.current_animation_position > 0.28, who + " idle does not reset")
	controller.set_move_speed(1.3)
	ticks(controller, 25)
	check(controller.current == &"walk" and player.current_animation_position > 0.29, who + " walk does not reset")
	ticks(controller, 145)
	check(controller.current == &"walk" and player.is_playing() and
		player.current_animation_position < player.get_animation(Motion.WALK_CLIP).length, who + " walk wraps")
	check(controller.play_attack(), who + " starts attack from walk")
	ticks(controller, 12)
	check(controller.current == &"attack" and player.current_animation_position > 0.15 and
		not controller.play_attack(), who + " repeated requests cannot reset attack")
	ticks(controller, 42)
	check(controller.current == &"walk" and markers == [&"attack"] and ended == [&"attack"],
		who + " attack fires one marker and returns to walk")
	controller.set_move_speed(0.0)
	ticks(controller, 10)
	for slot in [&"basic", &"unique", &"ultimate"]:
		check(controller.play_skill(slot, 0.6), who + " dispatches the authored " + slot + " slot")
		ticks(controller, 22)
		check(markers.back() == controller.current, who + " retimed contact falls before recovery")
		ticks(controller, 16)
		check(controller.current == &"idle" and markers.back() == ended.back(), who + " recovers to idle")
	check(not controller.play_skill(&"unknown") and markers.size() == 4 and ended.size() == 4, who + " accepts only known skill slots")

	check(controller.play_attack() and controller.play_hit() and not controller.play_hit(), who + " hit interrupts without restart")
	ticks(controller, 45)
	check(controller.current == &"idle" and markers.size() == 4 and ended.back() == &"hit", who + " interrupted attack has no marker")
	check(controller.play_hit() and controller.play_down(), who + " down takes priority over hit")
	ticks(controller, 170)
	rig.force_update_all_bone_transforms()
	var fallen := rig.get_bone_global_pose(head).origin
	check(controller.is_down and not controller.play_attack() and not controller.play_hit() and
		not controller.play_skill(&"ultimate") and not controller.play_down() and ended.back() == &"down",
		who + " down blocks actions until revive")
	controller.set_move_speed(1.3)
	ticks(controller, 120)
	rig.force_update_all_bone_transforms()
	check(controller.is_down and ended.count(&"down") == 1 and
		fallen.distance_to(rig.get_bone_global_pose(head).origin) < 0.001, who + " holds the actual final pose")
	controller.revive()
	ticks(controller, 15)
	check(controller.current == &"walk" and not controller.is_down, who + " revive restores the current locomotion")

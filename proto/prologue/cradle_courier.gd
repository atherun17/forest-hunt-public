extends Node3D

const Body := preload("res://assets/models/cradle_courier.glb")
const Lamp := preload("res://prologue/courier_lamp.gdshader")
const RUSH_WINDUP := 11.0 / 24.0
var player: AnimationPlayer
var paint := ShaderMaterial.new()
var deck := FoldingDeck.new()
var motion: StringName = &"Idle"
var elapsed := 0.0
var amber_left := 0.0


# Runs after the locomotion pose. A single hinged dish exposes its padded
# underside when raised, so the fitting keeps following the moving chassis.
class FoldingDeck extends SkeletonModifier3D:
	var raised := false
	var angle := 0.0
	var compression := 0.0
	var hinge := -1

	func _process_modification() -> void:
		var bones := get_skeleton()
		if hinge < 0:
			hinge = bones.find_bone(&"DeckHinge")
		if hinge < 0:
			return
		var rest := bones.get_bone_global_rest(hinge).basis.get_rotation_quaternion()
		# The rim gives at its hinge while the keyed centre of the cushion caves in.
		var yield_amount := compression * smoothstep(0.0, 1.47, angle)
		var fold := Quaternion(Vector3.RIGHT, -angle + yield_amount * 0.46)
		var local := bones.get_bone_rest(hinge).basis.get_rotation_quaternion()
		var seat := Vector3(0.0, -0.027, 0.021) * smoothstep(0.0, 1.47, angle)
		seat.z += 0.024 * yield_amount
		var parent_rest := bones.get_bone_global_rest(bones.get_bone_parent(hinge)).basis
		bones.set_bone_pose_position(hinge, bones.get_bone_rest(hinge).origin + parent_rest.inverse() * seat)
		bones.set_bone_pose_rotation(hinge, local * rest.inverse() * fold * rest)
		bones.set_bone_pose_scale(hinge, Vector3(1.0 + 0.09 * yield_amount, 1.0 - 0.40 * yield_amount, 1.0))


func _ready() -> void:
	var model := Body.instantiate()
	add_child(model)
	var mesh := model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var ink := mesh.get_active_material(0) as BaseMaterial3D
	paint.shader = Lamp
	paint.set_shader_parameter(&"painted", ink.albedo_texture)
	mesh.set_surface_override_material(0, paint)
	var bones := model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	bones.add_child(deck)
	player = model.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	for clip: StringName in [&"Idle", &"Walk", &"Overload"]:
		player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	play_motion(&"Idle")


func set_training(raised: bool) -> void:
	deck.raised = raised


func signal_at_threshold() -> void:
	amber_left = 0.7


func play_motion(clip: StringName) -> void:
	var was_braced := motion == &"Overload"
	motion = clip
	elapsed = 0.0
	if clip == &"Overload" or (clip == &"Off" and was_braced):
		player.play(clip, 0.16)
		if clip == &"Off":
			# Its legs are already spread. Enter the collapse at the buckling knees.
			elapsed = 5.0 / 24.0
			player.seek(elapsed, true)
	else:
		player.stop(true)
		player.play(clip)
	deck.compression = 0.0
	_update_light()


func _process(delta: float) -> void:
	elapsed += delta
	amber_left = maxf(0.0, amber_left - delta)
	var supported := deck.raised and (motion != &"Off" or elapsed < 0.18)
	deck.angle = move_toward(deck.angle, 1.47 if supported else 0.0, 5.0 * delta)
	if motion == &"Hit":
		deck.compression = smoothstep(0.0, 0.075, elapsed) * (1.0 - smoothstep(0.22, 0.48, elapsed))
	paint.set_shader_parameter(&"pad_pressure", deck.compression if deck.raised else 0.0)
	_update_light()


func _update_light() -> void:
	var white := 0.0
	if motion == &"Rush" and elapsed < RUSH_WINDUP:
		white = smoothstep(0.0, 0.09, elapsed)
	elif motion == &"Overload":
		white = 0.82 + 0.18 * sin(elapsed * TAU * 3.0)
	var power := 1.0 - smoothstep(0.12, 0.39, elapsed) if motion == &"Off" else 1.0
	paint.set_shader_parameter(&"power", power)
	paint.set_shader_parameter(&"warning", white)
	paint.set_shader_parameter(&"amber", smoothstep(0.0, 0.28, amber_left) * absf(sin(amber_left * 12.0)))

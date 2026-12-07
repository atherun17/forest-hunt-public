class_name CompanionMotion
extends Node

## Visual controller for residents and field companions. The caller owns position,
## targeting and damage. Move speed is the ground speed in metres per second.
signal action_marker(clip: StringName)
signal action_ended(clip: StringName)

const Art := preload("res://town_art.gd")
const LINA_DAGGER := preload("res://assets/models/lina-dagger.glb")
const LINA_SHEATH := preload("res://assets/models/lina-sheath.glb")
enum DaggerState { IN_HAND, IN_SHEATH, RELEASED }
const SHEATHED_GRIP := Transform3D(Basis(Vector3.RIGHT, Vector3.DOWN, Vector3.FORWARD), Vector3(0, .269, 0))
const LINA_FIELD := [&"idle", &"walk_grounded", &"run", &"attack", &"slash", &"hit", &"stagger", &"down"]
const VALEN_SWORD := preload("res://assets/models/valen-sword.glb")
const VALEN_SHIELD := preload("res://assets/models/valen-shield.glb")
const BODY_HEIGHT_M := 1.690
# Valen's GLB has this legacy scale baked in. Match the unscaled gear to its rig
# before the mount applies the same height correction to the body and gear.
const VALEN_GEAR_BIND_SCALE := 1.126066126
const VALEN_SWORD_TIP_M := 0.5547
const WALK_CLIP := &"walk_grounded"
const CHARGE_LEGS := [&"thigh_l", &"calf_l", &"foot_l", &"ball_l",
	&"thigh_r", &"calf_r", &"foot_r", &"ball_r"]
const SKILLS := {&"basic": 1, &"unique": 2, &"ultimate": 3}
const ACTIONS := [&"attack", &"skill_basic", &"skill_unique", &"skill_ultimate"]
# Phase of contact/release, measured on the authored clip.
const MARKERS := {
	"lina": [0.43, 0.51, 0.43, 0.43],
	"kyle": [0.36, 0.38, 0.51, 0.60],
	"sera": [0.36, 0.45, 0.45, 0.54],
	"valen": [0.59, 0.42, 0.48, 0.50],
}
const STRIDE_SPEED := {"lina": 0.8, "kyle": 1.25, "sera": 1.1, "valen": 1.25}

var current: StringName:
	get:
		return _current

var is_down: bool:
	get:
		return _current == &"down"

var _dagger: Node3D
var _hand_socket: Node3D
var _sheath: Node3D
var _drawn_grip: Transform3D
var _player: AnimationPlayer
var _id: String
var _current: StringName = &"idle"
var _speed := 0.0
var _elapsed := 0.0
var _length := 0.0
var _rate := 1.0
var _marker := -1.0
var _rig: Skeleton3D
var _charge_legs: Dictionary[int, int] = {}
var _charge_phase := 0.0
var _charge_blend := 0.0
var _charge_running := false


## Add the supplied mount to the active scene first. Keep the model's authored origin for movement.
static func mount(actor: Node3D, id: String) -> CompanionMotion:
	if not MARKERS.has(id):
		return null
	var bound := actor.get_node_or_null("CompanionMotion") as CompanionMotion
	if bound:
		return bound if bound._id == id else null
	var path := "res://assets/models/%s.glb" % id
	if not Art.model(actor, path, BODY_HEIGHT_M, Art.ToonKit.INK_FIGURE, false):
		return null
	return bind(actor, id)


static func bind(actor: Node3D, id: String) -> CompanionMotion:
	if not MARKERS.has(id):
		return null
	var existing := actor.get_node_or_null("CompanionMotion") as CompanionMotion
	if existing:
		return existing if existing._id == id else null
	var player := actor.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if player == null:
		return null
	var required: Array = LINA_FIELD if id == "lina" else ACTIONS + [&"idle", WALK_CLIP, &"hit", &"down"]
	for clip in required:
		if not player.has_animation(clip):
			return null
	var dagger: Node3D
	var sheath: Node3D
	if id == "valen":
		var rig := actor.find_child("Skeleton3D", true, false) as Skeleton3D
		if rig == null or rig.find_bone(&"hand_r") < 0 or rig.find_bone(&"hand_l") < 0:
			return null
		# The sword's +Y axis runs from the pommel into the blade. Seat
		# the handle in the palm and aim it between the forearm and forward.
		var sword_axis := Vector3(-0.56, 0.51, -0.66).normalized()
		var sword_rotation := Basis(Quaternion(sword_axis, PI / 3.0) * Quaternion(Vector3.UP, sword_axis))
		var sword_grip := Vector3(-0.020, 0.074, -0.024) + sword_axis * 0.025
		_attach(rig, &"hand_r", VALEN_SWORD, sword_grip, sword_rotation, "SwordGrip", VALEN_GEAR_BIND_SCALE)
		# Preserve the guard angle of the original shield in these clips.
		var shield_basis := Basis(
			Vector3(0.949670, -0.054711, -0.308437),
			Vector3(0.216806, 0.825489, 0.521115),
			Vector3(0.226101, -0.561759, 0.795805)).orthonormalized()
		var shield_to_hand := rig.get_bone_global_rest(rig.find_bone(&"hand_l")).basis.orthonormalized().inverse()
		_attach(rig, &"hand_l", VALEN_SHIELD, shield_to_hand * Vector3(0.078, -0.159, 0.077), shield_to_hand * shield_basis, "ShieldGrip", VALEN_GEAR_BIND_SCALE)
	if id == "lina":
		var rig := actor.find_child("Skeleton3D", true, false) as Skeleton3D
		if rig == null or rig.find_bone(&"hand_r") < 0 or rig.find_bone(&"pelvis") < 0:
			return null
		# Blade axis crosses the four curled fingers from little finger to index.
		var axis := Vector3(-.70,.08,.71).normalized()
		var edge := Vector3.UP.slide(axis).normalized().rotated(axis, -PI / 4.0)
		dagger = _attach(rig, &"hand_r", LINA_DAGGER, Vector3(-.006,.052,-.023),
			Basis(edge, axis, edge.cross(axis)), "DaggerGrip", 1.0)
		var hip := rig.get_bone_global_rest(rig.find_bone(&"pelvis")).basis.orthonormalized().inverse()
		var slant := Basis(Vector3.RIGHT, .50) * Basis(Vector3.FORWARD, .045) * Basis(Vector3.UP, 1.02)
		var mouth := Vector3(.232,.080,.026)
		sheath = _attach(rig, &"pelvis", LINA_SHEATH, hip * (mouth - slant.y * .202),
			hip * slant, "HipSheath", 1.0)
	Art.ToonKit.mark_actor(actor)
	var motion := CompanionMotion.new()
	if dagger:
		motion._dagger = dagger
		motion._hand_socket = dagger.get_parent() as Node3D
		motion._drawn_grip = dagger.transform
		motion._sheath = sheath
	motion.name = "CompanionMotion"
	motion._player = player
	motion._id = id
	if id == "valen":
		motion._rig = actor.find_child("Skeleton3D", true, false) as Skeleton3D
		var walk := player.get_animation(WALK_CLIP)
		for track in walk.get_track_count():
			if walk.track_get_type(track) == Animation.TYPE_ROTATION_3D:
				var bone: StringName = walk.track_get_path(track).get_concatenated_subnames()
				if bone in CHARGE_LEGS:
					motion._charge_legs[motion._rig.find_bone(bone)] = track
	actor.add_child(motion)
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	# GLTF loop names vary between importers. Set the policy once at binding.
	for clip in [&"idle", WALK_CLIP]:
		player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	if id == "lina":
		player.get_animation(&"run").loop_mode = Animation.LOOP_LINEAR
	motion._locomote(0.0)
	player.advance(0.0)
	return motion


static func _attach(rig: Skeleton3D, bone: StringName, scene: PackedScene, grip: Vector3, orientation: Basis, mount_name: String, bind_scale: float) -> Node3D:
	var bone_index := rig.find_bone(bone)
	var attachment := BoneAttachment3D.new()
	attachment.name = mount_name
	attachment.bone_idx = bone_index
	rig.add_child(attachment)
	var piece := scene.instantiate() as Node3D
	attachment.add_child(piece)
	piece.transform = Transform3D(orientation.scaled(Vector3.ONE * bind_scale),
		grip * bind_scale)
	Art.AssetSlots.tint(piece, Art.ToonKit.INK_FIGURE)
	return piece


## For a dropped prop the scene owns the loose LINA_DAGGER instance and its ground position.
func set_dagger_state(state: DaggerState) -> void:
	if not _dagger:
		return
	_dagger.visible = state != DaggerState.RELEASED
	if not _dagger.visible:
		return
	var in_hand := state == DaggerState.IN_HAND
	var socket := _hand_socket if in_hand else _sheath
	if _dagger.get_parent() != socket:
		_dagger.reparent(socket, false)
	_dagger.transform = _drawn_grip if in_hand else SHEATHED_GRIP


func mount_sword_trail(actor: Node3D) -> SwordTrail:
	var rig := actor.find_child("Skeleton3D", true, false) as Skeleton3D
	var grip := rig.get_node("SwordGrip").get_child(0) as Node3D
	var ribbon := SwordTrail.new()
	ribbon.skel = rig
	ribbon.hand = rig.find_bone(SwordTrail.HAND_BONE)
	ribbon.tip_local = grip.transform * (Vector3.UP * VALEN_SWORD_TIP_M)
	ribbon.base_local = grip.transform * (Vector3.UP * VALEN_SWORD_TIP_M * SwordTrail.BLADE_START)
	actor.add_child(ribbon)
	return ribbon


func set_move_speed(metres_per_second: float) -> void:
	_speed = maxf(0.0, metres_per_second)


func play_attack(duration := 0.0) -> bool:
	return _ready_for_action() and _start(&"attack", duration, MARKERS[_id][0])


## Basic/unique/ultimate are the slot IDs in the role data. A caller can fit
## the clip to an authoritative action duration without moving its marker phase.
func play_skill(slot: StringName, duration := 0.0) -> bool:
	if not SKILLS.has(slot) or not _ready_for_action():
		return false
	# Legacy support slots can still call this until the combat data change (#720).
	# Show a regular cut on basic. The support cues use a neutral pose.
	if _id == "lina":
		return _start(&"slash" if slot == &"basic" else &"idle", duration, MARKERS[_id][SKILLS[slot]], ACTIONS[SKILLS[slot]])
	var index: int = SKILLS[slot]
	return _start(ACTIONS[index], duration, MARKERS[_id][index])


func play_slash(duration := 0.0) -> bool:
	return _id == "lina" and _ready_for_action() and _start(&"slash", duration, MARKERS[_id][1])


func play_stagger() -> bool:
	return _id == "lina" and not is_down and _current != &"stagger" and _start(&"stagger", 0.0, -1.0)


## Keep the upper body at the guard frame of bash while the existing gait
## drives the legs. Continue bash from that frame when the lead boot plants.
func play_shield_charge(windup: float) -> bool:
	return _ready_for_action() and _start(&"bash", windup / 0.42, -1.0)


func run_shield_charge(metres: float, delta: float) -> void:
	_charge_running = true
	_charge_phase = fposmod(_charge_phase + metres / 2.95, 1.0)
	_charge_blend = minf(1.0, _charge_blend + delta / 0.08)
	_apply_charge_legs()


func _apply_charge_legs() -> void:
	var walk := _player.get_animation(WALK_CLIP)
	for bone in _charge_legs:
		var gait := walk.rotation_track_interpolate(_charge_legs[bone], _charge_phase * walk.length)
		var guard := _rig.get_bone_pose_rotation(bone)
		_rig.set_bone_pose_rotation(bone, guard.slerp(gait, _charge_blend))


func finish_shield_charge(recovery: float) -> void:
	_charge_running = false
	_rate = (_length - _elapsed) / recovery


func play_hit() -> bool:
	return not is_down and _current != &"hit" and _start(&"hit", 0.0, -1.0)


func play_down() -> bool:
	return not is_down and _start(&"down", 0.0, -1.0)


func revive() -> void:
	if is_down:
		_locomote(0.10)


func _ready_for_action() -> bool:
	return _current == &"idle" or _current == &"walk" or _current == &"run"


func _start(clip: StringName, duration: float, marker: float, action: StringName = &"") -> bool:
	_charge_running = false
	_charge_phase = 0.0
	_charge_blend = 0.0
	_current = clip if action == &"" else action
	_elapsed = 0.0
	_length = _player.get_animation(clip).length
	_rate = _length / duration if duration > 0.0 else 1.0
	_marker = _length * marker if marker >= 0.0 else -1.0
	_player.play(clip, 0.055)
	return true


func _movement_clip() -> StringName:
	if _id == "lina" and _speed >= 2.0:
		return &"run"
	return &"walk" if _speed > 0.12 else &"idle"


func _locomote(blend: float) -> void:
	_charge_running = false
	_charge_blend = 0.0
	_current = _movement_clip()
	_player.play(WALK_CLIP if _current == &"walk" else _current, blend)


func _physics_process(delta: float) -> void:
	step(delta)


## Call from a fixed simulation loop after disabling this node's physics
## callback when the caller owns simulation time.
func step(delta: float) -> void:
	if delta <= 0.0:
		return
	if _charge_running:
		return
	if _ready_for_action():
		var desired := _movement_clip()
		if _current != desired:
			_locomote(0.10)
		var cadence := clampf(_speed / STRIDE_SPEED[_id], 0.45, 2.1) if _current == &"walk" else 1.0
		if _current == &"run":
			cadence = clampf(_speed / 2.8, .8, 1.6)
		_player.advance(delta * cadence)
		return
	if _elapsed >= _length:
		return  # down holds the final evaluated pose until revive()

	var previous := _elapsed
	_elapsed = minf(_length, _elapsed + delta * _rate)
	_player.advance(_elapsed - previous)
	if _current == &"bash" and _charge_blend > 0.0:
		_charge_blend = maxf(0.0, _charge_blend - delta / 0.09)
		_apply_charge_legs()
	var clip := _current
	if _marker >= 0.0 and previous < _marker and _elapsed >= _marker:
		action_marker.emit(clip)
		# A listener may interrupt the action synchronously.
		if _current != clip:
			return
	if _elapsed < _length:
		return
	if is_down:
		# Explicit seek handles AnimationPlayer reaching the end and stopping.
		_player.seek(_length, true)
		_player.pause()
	else:
		_locomote(0.10)
	action_ended.emit(clip)

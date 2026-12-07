extends Node3D
## The trainer skin and the collision-aligned pivots used by the trial.
const Trainer := preload("res://assets/models/cradle_trainer.glb")
const CrystalPaint := preload("res://prologue/cradle_trainer.gdshader")
const FOLDED_PITCH := -1.30
const ARM_HEIGHT := [0.72, 0.86]
const TRAINER_SCALE := Vector3(0.95, 0.64, 0.98)
const Courier := preload("res://prologue/lantern_courier.glb")
const Shield := preload("res://assets/models/valen-shield.glb")
const FinishedCourier := preload("res://prologue/cradle_courier.gd")
const COURIER_TINT := Color("b49b7a")

var carrier := Node3D.new()
var pad := Node3D.new()
var gait: AnimationPlayer
var practice_actors: Array[Node3D] = []
var practice_pads: Array[Node3D] = []
var practice_gaits: Array[AnimationPlayer] = []
var practice_visuals: Array[FinishedCourier] = []
var active_practice := 0
var trainer: Node3D
var arms: Array[Node3D] = []
var arm_meshes: Array[MeshInstance3D] = []
var folded_arms: Array[Transform3D] = []
var arm_fall := 0.0
var sleeves: Array[MeshInstance3D] = []
var loose_sleeves: Node3D
var sleeve_departures: Array[Transform3D] = []
var sleeve_landings: Array[Transform3D] = []
var pin: MeshInstance3D
var pin_cover: MeshInstance3D
var cover_rest: Basis
var pin_paint: StandardMaterial3D
var control_seam: MeshInstance3D
var core: MeshInstance3D
var core_home := Vector3(0.28, 0.28, 1.12)
var chest_paint: ShaderMaterial
var seam_paint: ShaderMaterial
var core_paint: ShaderMaterial
var courier_paint: StandardMaterial3D
var dust: Array[Sprite3D] = []
var dust_age := 1.0
var dust_at := Vector3.ZERO


func _ready() -> void:
	_mount_trainer()
	add_child(carrier)
	var model := Courier.instantiate() as Node3D
	carrier.add_child(model)
	model.scale = Vector3.ONE * 0.45
	var chassis := model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	courier_paint = chassis.get_active_material(0).duplicate()
	courier_paint.albedo_texture = preload("res://prologue/courier_shell.webp")
	courier_paint.albedo_color = COURIER_TINT
	chassis.set_surface_override_material(0,courier_paint)
	gait = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	gait.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for clip: StringName in [&"Idle", &"Walk"]:
		gait.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	gait.play(&"Idle")
	pad.name = "PracticePad"
	carrier.add_child(pad)
	var panel := Shield.instantiate() as Node3D
	_practice_pad(panel)
	pad.add_child(panel)
	# The rear shield sits outside the plated hull, its upper lip proud of the deck.
	pad.position = Vector3(0, 1.01, -0.65)
	panel.scale = Vector3.ONE * 1.5
	panel.rotation.y = PI
	pad.rotation.x = -0.60
	for i in 6:
		var mote := Sprite3D.new()
		mote.texture = preload("res://art/combat_library/particles/rush_dust.png")
		mote.pixel_size = (0.28 + 0.05 * i) / mote.texture.get_width()
		mote.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		mote.modulate = Color("d6c4a7")
		add_child(mote)
		mote.hide()
		dust.append(mote)


func _mount_trainer() -> void:
	trainer = Trainer.instantiate() as Node3D
	add_child(trainer)
	trainer.scale = TRAINER_SCALE
	loose_sleeves = trainer.get_node("sleeves")
	var body := trainer.get_node("Trainer_Body") as MeshInstance3D
	pin = trainer.get_node("arms/arm_l/pin")
	pin_cover = trainer.get_node("arms/arm_l/pin_cover")
	control_seam = trainer.get_node("control_seam")
	core = trainer.get_node("core")
	# The core's movement and sword contact use the original position in trial metres.
	core.reparent(self)
	core.position = core_home
	core.rotation.z = -0.23
	chest_paint = _crystal_paint(body)
	seam_paint = _crystal_paint(control_seam)
	core_paint = _crystal_paint(core, true)
	set_power(1.0, 1.0, 1.0)
	cover_rest = pin_cover.basis
	pin_paint = pin.get_active_material(0).duplicate()
	pin_paint.emission_enabled = true
	pin_paint.emission = Color("fffaf0")
	pin.material_override = pin_paint
	pin.hide()
	for i in 2:
		var side := "l" if i == 0 else "r"
		var mesh := trainer.get_node("arms/arm_" + side) as MeshInstance3D
		folded_arms.append(global_transform.affine_inverse() * mesh.global_transform)
		arm_meshes.append(mesh)
		sleeves.append(mesh.get_node("sleeve_" + side))
		var pivot := Node3D.new()
		# Combat transforms remain in trial metres, outside the scaled model root.
		add_child(pivot)
		pivot.position.y = ARM_HEIGHT[i]
		pivot.rotation = Vector3(FOLDED_PITCH, PI * i, 0)
		arms.append(pivot)
		mesh.reparent(pivot, false)
	pose_arms()


func trainer_meshes() -> Array[MeshInstance3D]:
	var meshes: Array[MeshInstance3D] = [core]
	for node in trainer.find_children("*", "MeshInstance3D", true, false):
		meshes.append(node)
	for mesh in arm_meshes:
		meshes.append(mesh)
		for node in mesh.find_children("*", "MeshInstance3D", true, false):
			meshes.append(node)
	return meshes


func pose_arms() -> void:
	for i in arms.size():
		var pivot := arms[i]
		var extension := smoothstep(FOLDED_PITCH, -0.06, pivot.rotation.x)
		var yaw := Basis(Vector3.UP, pivot.rotation.y)
		var fall := arm_fall if i == 0 else 0.0
		var tilt := maxf(pivot.rotation.x, -0.06) + lerpf(-0.34, -0.19, fall)
		var pitch := Basis(Vector3.RIGHT, tilt)
		# Extend the authored folded silhouette to the original sweep reach.
		var reach := (yaw * pitch).scaled_local(Vector3(0.83, 0.79, 2.05))
		# Flatten the detached shell onto its lower edge as its collision pivot drops.
		var shoulder := pivot.position + yaw * Vector3(0.18, lerpf(0.13, 0.33, fall), 0.49)
		var extended := Transform3D(reach, shoulder)
		arm_meshes[i].transform = pivot.transform.affine_inverse() * folded_arms[i].interpolate_with(extended, extension)


func shed_sleeves(age: float) -> void:
	if age < 0.30:
		return
	if sleeve_departures.is_empty():
		for i in sleeves.size():
			var sleeve := sleeves[i]
			var launch := sleeve.global_transform
			sleeve.reparent(loose_sleeves)
			sleeve_departures.append(launch)
			sleeve_landings.append(_sleeve_landing(sleeve, launch, i))
	var t := clampf((age - 0.30) / 0.38, 0.0, 1.0)
	for i in sleeves.size():
		var launch := sleeve_departures[i]
		var landing := sleeve_landings[i]
		var relative := (landing.basis * launch.basis.inverse()).get_rotation_quaternion()
		var turn := Basis(Quaternion.IDENTITY.slerp(relative, t))
		sleeves[i].global_transform = Transform3D(turn * launch.basis,
			launch.origin.lerp(landing.origin, t * t) + Vector3.UP * sin(t * PI) * 0.22)


func _sleeve_landing(sleeve: MeshInstance3D, launch: Transform3D, index: int) -> Transform3D:
	var side := 1.0 if index == 0 else -1.0
	# The normal of the authored palm in glTF coordinates.
	var palm_up := Vector3(-side * 0.201, 0.956, 0.233)
	var up := (launch.basis * palm_up).normalized()
	var landing_basis := Basis(Quaternion(up, Vector3.UP)) * launch.basis
	var away := (launch.origin - global_position).slide(Vector3.UP).normalized()
	var landing := launch.origin + away * 0.65 + global_basis.x * side * 0.28
	var lowest := INF
	for vertex in sleeve.mesh.get_faces():
		lowest = minf(lowest, (landing_basis * vertex).y)
	landing.y = global_position.y + 0.015 - lowest
	return Transform3D(landing_basis, landing)


func expose_pin(opening: float, time: float) -> void:
	pin.visible = opening > 0.25
	pin_cover.basis = cover_rest.rotated(cover_rest.x.normalized(), deg_to_rad(-112.0) * opening)
	pin_paint.emission_energy_multiplier = 0.35 + opening * (1.4 + 1.4 * pow(0.5 + 0.5 * cos(time * 42.0), 4.0))


func break_pin() -> void:
	pin.hide()


func set_power(chest: float, seam: float, foot: float) -> void:
	chest_paint.set_shader_parameter(&"charge", chest)
	seam_paint.set_shader_parameter(&"charge", seam)
	core_paint.set_shader_parameter(&"charge", foot)


func _crystal_paint(mesh: MeshInstance3D, full_crystal := false) -> ShaderMaterial:
	var original := mesh.get_active_material(0) as StandardMaterial3D
	var paint := ShaderMaterial.new()
	paint.shader = CrystalPaint
	paint.set_shader_parameter(&"atlas", original.albedo_texture)
	paint.set_shader_parameter(&"full_crystal", full_crystal)
	mesh.material_override = paint
	return paint


# Reuse the existing rig and stone cushion, not a new placeholder mesh.
# Each sparring construct is a separate actor; its pad and gait remain independent.
func prepare_practice(homes: Array[Vector3]) -> void:
	if not practice_actors.is_empty():
		return
	practice_actors.append(carrier)
	practice_pads.append(pad)
	practice_gaits.append(gait)
	for i in range(1, homes.size()):
		var dummy := carrier.duplicate() as Node3D
		add_child(dummy)
		dummy.name = "PracticeDummy%d" % i
		dummy.position = homes[i]
		dummy.rotation.y = 1.2
		# The additional rigs use the same family of padded mechanisms.
		# A lower stance and distinct existing stone/bronze palette separate them.
		var mesh := dummy.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		var paint := mesh.get_active_material(0).duplicate() as StandardMaterial3D
		paint.albedo_color = Color("ad8968") if i == 1 else Color("849f94")
		mesh.set_surface_override_material(0, paint)
		var dummy_pad := dummy.get_node("PracticePad") as Node3D
		dummy_pad.rotation.x = -.95
		var dummy_gait := dummy.find_child("AnimationPlayer", true, false) as AnimationPlayer
		dummy_gait.play(&"Idle")
		dummy_gait.advance(0.0)
		practice_actors.append(dummy)
		practice_pads.append(dummy_pad)
		practice_gaits.append(dummy_gait)


	# Reuse the finished ART-TA-09 rig, its painted atlas and authored
	# poses. Keep the original pivot for the already-tested contact rules,
	# not the old preview shell or separate shield as visible geometry.
	for i in practice_actors.size():
		var actor := practice_actors[i]
		for child in actor.get_children():
			if child is Node3D:
				child.hide()
		var finished := FinishedCourier.new()
		finished.name = "FinishedCourier"
		actor.add_child(finished)
		finished.scale = Vector3.ONE * 1.70
		finished.set_training(true)
		practice_visuals.append(finished)


func practice_motion(clip: StringName) -> void:
	if practice_visuals.is_empty():
		return
	var visual := practice_visuals[active_practice]
	if visual.motion != clip:
		visual.play_motion(clip)


func select_practice(index: int) -> void:
	if not practice_visuals.is_empty():
		practice_visuals[active_practice].set_training(false)
		practice_visuals[active_practice].play_motion(&"Off")
		practice_visuals[index].set_training(true)
		practice_visuals[index].play_motion(&"Idle")
	active_practice = index
	carrier = practice_actors[index]
	pad = practice_pads[index]
	gait = practice_gaits[index]
	pad.scale.z = 1.0
	pad.rotation.x = -.60


func finish_practice() -> void:
	select_practice(0)
	for i in range(1, practice_actors.size()):
		# Retired dummies lower their cushion and stay where they parked.
		practice_pads[i].rotation.x = -1.12
		practice_visuals[i].set_training(false)
		practice_visuals[i].play_motion(&"Off")
	practice_visuals[0].set_training(false)


# Keep the existing shield geometry and silhouette. Its contact face is now
# worn leather with a stitched border, rather than a single ceramic slab.
func _practice_pad(model: Node3D) -> void:
	var leather := ShaderMaterial.new()
	leather.shader = preload("res://prologue/practice_leather.gdshader")
	leather.set_shader_parameter("grain",preload("res://assets/terrain/cradle/living_weave.webp"))
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = leather


func pad_hit() -> void:
	practice_motion(&"Hit")
	dust_age = 0.0
	dust_at = to_local(pad.global_position)


func coast_dust(delta: float) -> void:
	if dust_age >= 0.36:
		return
	dust_age = minf(0.36,dust_age + delta)
	var t := dust_age / 0.36
	for i in dust.size():
		var dir := Vector3(cos(i*2.4), 0.5+0.13*(i%3), sin(i*2.4))
		dust[i].position = dust_at + dir * sqrt(t) * 0.53
		dust[i].modulate.a = (1.0-t)*0.85
		dust[i].visible = t < 1.0


func advance_carrier(delta: float, speed: float) -> void:
	if not practice_visuals.is_empty():
		var visual := practice_visuals[active_practice]
		# Finish the authored impact pose before switching to locomotion.
		if visual.motion == &"Hit" and visual.elapsed >= .48:
			practice_motion(&"Walk" if speed > .1 else &"Idle")
		return
	var clip := &"Walk" if speed > 0.1 else &"Idle"
	if gait.current_animation != clip:
		gait.play(clip, 0.10)
	gait.advance(delta * clampf(speed, 1.0, 3.5))

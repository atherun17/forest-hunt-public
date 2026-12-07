class_name SwordTrail
extends MeshInstance3D

# CPU ribbon behind the hero's sword: one ImmediateMesh surface, one draw call, a ring
# buffer of base/tip samples taken each physics frame while a swing plays. The blade
# end points come from the Skeleton3D hand bone plus a fixed local offset measured once
# from the sword mesh's bind-pose vertices (no per-frame mesh reads, no MeshInstance3D.skin).
# GPUTrail was evaluated and rejected: its particle-process ribbon renders wrong (and
# nearly empty under ANGLE) in gl_compatibility.
const SAMPLES := 14
const LIFE := 0.22	# seconds a sample stays visible
const MIN_GAP := 0.02	# metres the tip must travel before a new sample is worth a quad
const SHADER := preload("res://sword_trail.gdshader")
const HAND_BONE := "hand_r"
const CORE := [Color("#fff4cd"), Color("#ecf7e8"), Color("#fff1ba")]
const EDGE := [Color("#bd763a"), Color("#528e88"), Color("#db852d")]
const BREADTH := [0.96, 1.04, 1.30]
const BLADE_START := 0.22	# fraction of grip-to-tip distance where the blade starts (past the guard)

var skel: Skeleton3D
var hand := -1
var base_local := Vector3.ZERO	# blade base / tip in the hand bone's rest frame
var tip_local := Vector3.ZERO
var base_pts := PackedVector3Array()
var tip_pts := PackedVector3Array()
var ages := PackedFloat32Array()
var head := 0	# next slot to write
var count := 0
var immediate := ImmediateMesh.new()
var stage := 0
var drawn_samples := 0	# samples in the current mesh (test hook)


func _init() -> void:
	base_pts.resize(SAMPLES)
	tip_pts.resize(SAMPLES)
	ages.resize(SAMPLES)
	mesh = immediate
	top_level = true	# samples are world space; never inherit the hero's transform
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material_override = material
	extra_cull_margin = 16.0	# the ribbon is rebuilt each frame; skip AABB bookkeeping
	visible = false


# Measure the blade from its mesh and its hand's skin bind. An imported
# rig can have a posed wrist at rest while the mesh keeps its original bind.
func bind(figure: Node3D) -> void:
	skel = null
	hand = -1
	reset()
	var found := figure.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		return
	var rig := found[0] as Skeleton3D
	var bone := rig.find_bone(HAND_BONE)
	if bone < 0:
		return
	var sword: MeshInstance3D
	for child in rig.get_children():
		if child is MeshInstance3D and str(child.name).to_lower().contains("sword"):
			sword = child
	if sword == null or sword.mesh == null or sword.mesh.get_surface_count() == 0:
		return
	var verts: PackedVector3Array = sword.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	if verts.is_empty():
		return
	var inverse := rig.get_bone_global_rest(bone).affine_inverse()
	if sword.skin:
		for i in sword.skin.get_bind_count():
			var slot_name := sword.skin.get_bind_name(i)
			var slot := rig.find_bone(slot_name) if slot_name != &"" else sword.skin.get_bind_bone(i)
			if slot == bone:
				inverse = sword.skin.get_bind_pose(i)
				break
	var grip := inverse.affine_inverse().origin
	var tip := verts[0]
	var far := -1.0
	for p in verts:
		var d := p.distance_squared_to(grip)
		if d > far:
			far = d
			tip = p
	var blade_base := grip.lerp(tip, BLADE_START)
	base_local = inverse * blade_base
	tip_local = inverse * tip
	skel = rig
	hand = bone


func begin_swing(new_stage: int, gold: bool) -> void:
	reset()
	stage = new_stage
	set_gold(gold)


func set_gold(on: bool) -> void:
	var material := material_override as ShaderMaterial
	var palette := maxi(stage - 1, 0)
	material.set_shader_parameter("core_color", Color("#fffad1") if on else CORE[palette])
	material.set_shader_parameter("edge_color", Color("#ffa81f") if on else EDGE[palette])
	material.set_shader_parameter("strength", 1.16 if stage == 3 else 1.0)


func reset() -> void:
	stage = 0
	count = 0
	head = 0
	drawn_samples = 0
	immediate.clear_surfaces()
	visible = false


func ready_to_draw() -> bool:
	return skel != null and hand >= 0


# Sample the blade while its attack phase is active. Old points fade in recovery.
func step(delta: float, swinging: bool) -> void:
	for i in SAMPLES:
		ages[i] += delta
	if swinging and ready_to_draw():
		_sample()
	_rebuild()


func _sample() -> void:
	var pose := skel.global_transform * skel.get_bone_global_pose(hand)
	var b := pose * base_local
	var t := b.lerp(pose * tip_local, BREADTH[maxi(stage - 1, 0)])
	if count > 0:
		var last := (head - 1 + SAMPLES) % SAMPLES
		if ages[last] < LIFE and tip_pts[last].distance_squared_to(t) < MIN_GAP * MIN_GAP and base_pts[last].distance_squared_to(b) < MIN_GAP * MIN_GAP:
			return
	base_pts[head] = b
	tip_pts[head] = t
	ages[head] = 0.0
	head = (head + 1) % SAMPLES
	count = mini(count + 1, SAMPLES)


func _rebuild() -> void:
	# Newest to oldest, stopping at the first expired sample.
	var live := 0
	for n in count:
		if ages[(head - 1 - n + SAMPLES * 2) % SAMPLES] < LIFE:
			live += 1
		else:
			break
	if live < 2:
		if drawn_samples != 0 or visible:
			immediate.clear_surfaces()
			drawn_samples = 0
			visible = false
		return
	immediate.clear_surfaces()
	immediate.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for n in live:
		var slot := (head - 1 - n + SAMPLES * 2) % SAMPLES
		var u := ages[slot] / LIFE
		# Narrow the two end sections toward the measured sword tip.
		var taper := smoothstep(0.0, 0.32, float(n + 1) / live) * (1.0 - smoothstep(0.62, 1.0, float(n) / (live - 1)))
		immediate.surface_set_uv(Vector2(u, 0.0))
		immediate.surface_add_vertex(tip_pts[slot].lerp(base_pts[slot], taper))
		immediate.surface_set_uv(Vector2(u, 1.0))
		immediate.surface_add_vertex(tip_pts[slot])
	immediate.surface_end()
	drawn_samples = live
	visible = true

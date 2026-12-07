extends RefCounted

const Art := preload("res://town_art.gd")
const ActorOcclusion := preload("res://actor_occlusion.gd")
const SPECIES := ["tree_a", "tree_b", "pine_a", "pine_b", "dead_tree"]

class Batch:
	var node: MultiMeshInstance3D
	var tree_bounds: AABB
	var pending_poses: Array = []
	var dirty := false
	var bounds: Array[AABB] = []
	var inverse: Array[Transform3D] = []
	var indexes: Dictionary = {}

var _batches: Dictionary = {}
static var _leaf_cutaways: Dictionary = {}


# Draw each blocked tutorial tree in a soft alpha pass, including its trunk.
# Unblocked trees retain their opaque toon pass; no screen-space stipple.
static func _soft_leaf_paint(source: ShaderMaterial) -> ShaderMaterial:
	var painted: bool = source.get_shader_parameter("forest_finish") == true
	if _leaf_cutaways.has(painted):
		return _leaf_cutaways[painted]
	var code := source.shader.code.replace('#include "res://toon_surface.gdshaderinc"',
		preload("res://toon_surface.gdshaderinc").code)
	code = code.replace("void vertex() {", """varying flat float fade_instance;
void vertex() {
	fade_instance = INSTANCE_CUSTOM.a;
""")
	var leaf := "fade_instance > 0.5"
	var opaque := Shader.new()
	opaque.code = code.replace("void fragment() {", "void fragment() {\n\tif (" + leaf + ") { discard; }")
	var veil := Shader.new()
	veil.code = code.replace("cull_back;", "cull_back, depth_draw_never, blend_mix;")
	veil.code = veil.code.replace("void fragment() {", "void fragment() {\n\tif (!(" + leaf + ")) { discard; }\n\tALPHA = 0.10;")
	var leaf_cutaway := source.duplicate() as ShaderMaterial
	leaf_cutaway.shader = opaque
	var transparent := source.duplicate() as ShaderMaterial
	transparent.shader = veil
	# Rebind the variant's uniforms after assigning its generated shaders.
	# Otherwise the opaque and fading foliage can revert to flat paint.
	for look: ShaderMaterial in [leaf_cutaway, transparent]:
		look.set_shader_parameter("use_vertex_color", true)
		if painted:
			for parameter: String in ["forest_finish", "forest_leaf_tex", "forest_bark_tex", "forest_stone_tex"]:
				look.set_shader_parameter(parameter, source.get_shader_parameter(parameter))
	transparent.next_pass = null
	leaf_cutaway.next_pass = transparent
	_leaf_cutaways[painted] = leaf_cutaway
	return leaf_cutaway


# The streamed mesh opts in before allocating instances. Town batches already
# contain stable poses and colours, which are restored when custom data is added.
func add(node: MultiMeshInstance3D, poses: Array = [], soft_leaves := false) -> void:
	var multi := node.multimesh
	if not multi.use_custom_data:
		multi.instance_count = 0
		multi.use_custom_data = true
		multi.instance_count = poses.size()
		for i in poses.size():
			multi.set_instance_transform(i, poses[i])
			multi.set_instance_color(i, Color.WHITE)
	if soft_leaves:
		node.material_override = _soft_leaf_paint(multi.mesh.surface_get_material(0) as ShaderMaterial)
	else:
		Art.fade_tree_instances(node)
	var batch := Batch.new()
	batch.node = node
	batch.tree_bounds = multi.mesh.get_aabb()
	_batches[node] = batch
	refresh(node, poses)


func reset_stream() -> void:
	# The renderer reallocates/remaps the instance slots after a cell change.
	for batch: Batch in _batches.values():
		_apply(batch, {})


func refresh(node: MultiMeshInstance3D, poses: Array) -> void:
	var batch: Batch = _batches[node]
	batch.pending_poses = poses
	batch.dirty = true


func _refresh_bounds(batch: Batch) -> void:
	batch.bounds.clear()
	batch.inverse.clear()
	var node_to_world := batch.node.global_transform
	for pose: Transform3D in batch.pending_poses:
		var tree_to_world := node_to_world * pose
		batch.bounds.append(tree_to_world * batch.tree_bounds)
		batch.inverse.append(tree_to_world.affine_inverse())
	batch.dirty = false


func update(subject_rays: Dictionary, blockers: Dictionary) -> void:
	for batch: Batch in _batches.values():
		var fading := {}
		if batch.node.is_visible_in_tree() and not subject_rays.is_empty():
			if batch.dirty:
				_refresh_bounds(batch)
			for i in batch.bounds.size():
				var bounds := batch.bounds[i]
				for actor: Node3D in subject_rays:
					var sight: Array[PackedVector3Array] = subject_rays[actor]
					if ActorOcclusion.intersects(bounds, sight) and ActorOcclusion.intersects(
							batch.tree_bounds, sight, batch.inverse[i]):
						fading[i] = true
						blockers[actor].append(bounds.grow(0.05))
		_apply(batch, fading)


func _apply(batch: Batch, fading: Dictionary) -> void:
	var multi := batch.node.multimesh
	for i: int in batch.indexes:
		if not fading.has(i):
			multi.set_instance_custom_data(i, Color(0, 0, 0, 0))
	for i: int in fading:
		if not batch.indexes.has(i):
			multi.set_instance_custom_data(i, Color(0, 0, 0, 1))
	batch.indexes = fading

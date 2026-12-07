extends Node3D

# Batch rigid surfaces after the current art slot has resolved its model and materials.
# The actor keeps its collision, transform animation and attack telegraph.
# Per-figure animation state shared by all of its meshes; the owner updates it,
# refresh() copies it into the batch's custom data (r flash, g phase, b amplitude, a brace).
class Fx extends RefCounted:
	var flash := 0.0
	var phase := 0.0
	var amp := 0.0
	var brace := 0.0

class Batch:
	var animated := false
	var fx: Array = []
	var custom := PackedColorArray()	# mirror of the custom data (the headless server stores none)
	var view := MultiMeshInstance3D.new()
	var copies := MultiMesh.new()
	var sources: Array[MeshInstance3D] = []
	var capacity := 0

var batches := {}


# fx != null marks the figure as an animated enemy (own batches, custom data on).
func track(figure: Node3D, fx: Fx = null) -> void:
	_track_node(figure, fx)


func _track_node(node: Node, fx: Fx) -> void:
	if node is MeshInstance3D:
		var source := node as MeshInstance3D
		# Weighted meshes and blend shapes need the original skinning path.
		if source.mesh and source.skin == null and (not source.mesh is ArrayMesh or (source.mesh as ArrayMesh).get_blend_shape_count() == 0) and source.layers != 0:
			_register(source, fx)
	for child in node.get_children():
		_track_node(child, fx)


func _register(source: MeshInstance3D, fx: Fx) -> void:
	var mesh := source.mesh
	var materials: Array[Material] = []
	var key := [mesh.get_instance_id(), source.layers, source.cast_shadow, fx != null]
	for i in mesh.get_surface_count():
		var material := source.get_active_material(i)
		materials.append(material)
		key.append(material.get_instance_id() if material else 0)
	key.append(source.material_overlay.get_instance_id() if source.material_overlay else 0)
	var batch: Batch = batches.get(key)
	if batch == null:
		batch = Batch.new()
		batch.animated = fx != null
		batches[key] = batch
		batch.view.name = "CrowdBatch%d" % batches.size()
		# Preserve authored per-surface overrides without editing the loaded asset.
		var render_mesh := mesh
		for i in materials.size():
			if mesh.surface_get_material(i) != materials[i]:
				render_mesh = mesh.duplicate()
				for j in materials.size():
					render_mesh.surface_set_material(j, materials[j])
				break
		batch.copies.transform_format = MultiMesh.TRANSFORM_3D
		batch.copies.use_custom_data = batch.animated
		# Compatibility multiplies vertex colour by the instance-data slot that follows
		# the transform; with custom data alone that is the custom data. Give it white.
		batch.copies.use_colors = batch.animated
		batch.copies.mesh = render_mesh
		batch.view.multimesh = batch.copies
		batch.view.cast_shadow = source.cast_shadow
		batch.view.layers = source.layers
		batch.view.material_overlay = source.material_overlay
		add_child(batch.view)
	batch.sources.append(source)
	batch.fx.append(fx)
	source.tree_exiting.connect(_unregister.bind(batch, source), CONNECT_ONE_SHOT)
	# Keeping the node visible preserves animated child visibility. Its own geometry
	# now draws only through the MultiMesh and its original render layers.
	source.layers = 0


func _unregister(batch: Batch, source: MeshInstance3D) -> void:
	var at := batch.sources.find(source)
	if at >= 0:
		batch.sources.remove_at(at)
		batch.fx.remove_at(at)
	source.layers = batch.view.layers


func _process(_delta: float) -> void:
	refresh()


func refresh() -> void:
	var to_local_space := global_transform.affine_inverse()
	for batch: Batch in batches.values():
		var visible_count := 0
		if batch.sources.size() > batch.capacity:
			batch.capacity = maxi(batch.sources.size(), maxi(8, batch.capacity * 2))
			batch.copies.instance_count = batch.capacity
			batch.custom.resize(batch.capacity)
			if batch.animated:
				for i in batch.capacity:
					batch.copies.set_instance_color(i, Color.WHITE)
		for i in batch.sources.size():
			var source: MeshInstance3D = batch.sources[i]
			if source.is_visible_in_tree():
				batch.copies.set_instance_transform(visible_count, to_local_space * source.global_transform)
				if batch.animated:
					var fx: Fx = batch.fx[i]
					var data := Color(fx.flash, fx.phase, fx.amp, fx.brace)
					batch.custom[visible_count] = data
					batch.copies.set_instance_custom_data(visible_count, data)
				visible_count += 1
		batch.copies.visible_instance_count = visible_count


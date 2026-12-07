extends RefCounted

const INK := preload("res://actor_occlusion.gdshader")
const MAX_BLOCKERS := 8 # matches the shader array size

var _actors: Dictionary = {}
var _active_sources: Dictionary = {}
var holder: Node3D


static func rays(camera: Camera3D, position: Vector3, height: float, half_width: float) -> Array[PackedVector3Array]:
	var result: Array[PackedVector3Array] = []
	var center := position + Vector3.UP * height * 0.55
	if not camera.is_position_in_frustum(center):
		return result
	var shoulder := camera.global_basis.x * half_width
	for level: float in [0.16, 0.45, 0.72, 0.93]:
		var middle := position + Vector3.UP * height * level
		for target: Vector3 in [middle, middle - shoulder, middle + shoulder]:
			var origin := camera.project_ray_origin(camera.unproject_position(target))
			result.append(PackedVector3Array([origin, target]))
	return result


static func intersects(bounds: AABB, sight: Array[PackedVector3Array], frame := Transform3D.IDENTITY) -> bool:
	for ray in sight:
		if bounds.intersects_segment(frame * ray[0], frame * ray[1]) != null:
			return true
	return false


func update(subjects: Dictionary, blockers: Dictionary, hero: Node3D) -> void:
	_active_sources.clear()
	for actor in _actors.keys():
		if not is_instance_valid(actor) or not subjects.has(actor):
			_remove(actor)
	for actor: Node3D in subjects:
		var boxes: Array = blockers.get(actor, [])
		if boxes.is_empty():
			_hide(actor)
			continue
		_update_actor(actor, subjects[actor], boxes, actor == hero)
	# The source's shader pose is updated more often than the blocker candidates.
	sync_pose()


func _remove(actor) -> void:
	for pair: Array in _actors[actor].values():
		if is_instance_valid(pair[0]):
			pair[0].hide()
			pair[0].queue_free()
	_actors.erase(actor)


func _hide(actor: Node3D) -> void:
	for pair: Array in _actors.get(actor, {}).values():
		if is_instance_valid(pair[0]):
			pair[0].hide()


func _update_actor(actor: Node3D, figure: Node3D, boxes: Array, is_hero: bool) -> void:
	var mins := PackedVector3Array()
	var maxes := PackedVector3Array()
	mins.resize(MAX_BLOCKERS)
	maxes.resize(MAX_BLOCKERS)
	var count := mini(boxes.size(), MAX_BLOCKERS)
	for i in count:
		var box: AABB = boxes[i]
		mins[i] = box.position
		maxes[i] = box.end
	if not _actors.has(actor):
		_actors[actor] = {}
	var entries: Dictionary = _actors[actor]
	for source in entries.keys():
		if not is_instance_valid(source) or not figure.is_ancestor_of(source):
			entries[source][0].hide()
			entries[source][0].queue_free()
			entries.erase(source)
	for source: MeshInstance3D in figure.find_children("*", "MeshInstance3D", true, false):
		if source.mesh == null or not source.get_active_material(0) is ShaderMaterial:
			continue
		if not entries.has(source) or entries[source][0].mesh != source.mesh:
			if entries.has(source):
				entries[source][0].queue_free()
			entries[source] = _overlay(source, is_hero)
		var pair: Array = entries[source]
		pair[0].visible = source.is_visible_in_tree()
		if not pair[0].visible:
			continue
		_active_sources[source] = pair
		for material: ShaderMaterial in pair[1]:
			material.set_shader_parameter(&"blocker_count", count)
			material.set_shader_parameter(&"blocker_min", mins)
			material.set_shader_parameter(&"blocker_max", maxes)


func _overlay(source: MeshInstance3D, is_hero: bool) -> Array:
	var paint := MeshInstance3D.new()
	paint.hide()
	paint.mesh = source.mesh
	paint.layers = source.layers
	paint.skin = source.skin
	paint.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	paint.custom_aabb = source.custom_aabb
	var materials: Array[ShaderMaterial] = []
	for index in source.mesh.get_surface_count():
		var look := ShaderMaterial.new()
		look.shader = INK
		look.set_shader_parameter(&"edge_ink", Color("#fffde9") if is_hero else Color("#9dbdbd"))
		look.set_shader_parameter(&"body_ink", Color("#ffe59e") if is_hero else Color("#497c7c"))
		look.set_shader_parameter(&"wide_edge", is_hero)
		paint.set_surface_override_material(index, look)
		materials.append(look)
	holder.add_child(paint)
	paint.global_transform = source.global_transform
	var skeleton := source.get_node_or_null(source.skeleton) if source.skin else null
	paint.skeleton = paint.get_path_to(skeleton) if skeleton else NodePath()
	return [paint, materials]


func sync_pose() -> void:
	if _active_sources.is_empty() or not holder.is_visible_in_tree():
		return
	for source in _active_sources:
		var pair: Array = _active_sources[source]
		pair[0].visible = is_instance_valid(source) and source.is_visible_in_tree()
		if not pair[0].visible:
			continue
		pair[0].global_transform = source.global_transform
		for i in pair[1].size():
			var original := source.get_active_material(i) as ShaderMaterial
			var ink: ShaderMaterial = pair[1][i]
			var skinned: bool = original != null and original.get_shader_parameter(&"bone_skin") == true
			ink.set_shader_parameter(&"bone_skin", skinned)
			if skinned:
				ink.set_shader_parameter(&"bone_rows", original.get_shader_parameter(&"bone_rows"))

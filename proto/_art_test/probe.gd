extends SceneTree
func _walk(n: Node, d: int) -> void:
	if n is MeshInstance3D:
		var m := n as MeshInstance3D
		var info := []
		for i in m.mesh.get_surface_count():
			var mat = m.get_active_material(i)
			if mat is BaseMaterial3D:
				info.append("%s tex=%s vc=%s" % [mat.albedo_color.to_html(false), mat.albedo_texture != null, mat.vertex_color_use_as_albedo])
			else:
				info.append(str(mat))
		print("  ".repeat(d), n.name, " aabb=", m.get_aabb(), " ", info)
	for c in n.get_children():
		_walk(c, d + 1)
func _init() -> void:
	for id in ["hero", "borg", "borg_broken"]:
		var s: PackedScene = load("res://assets/models/%s.glb" % id)
		var n := s.instantiate()
		print(id)
		_walk(n, 1)
		n.free()
	quit()

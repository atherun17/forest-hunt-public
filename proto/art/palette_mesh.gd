extends RefCounted

# Keep flat face normals for lighting. A second, welded normal in UV2 expands
# the ink across material seams. Each rigid part keeps its own animation pivot.
static var cache := {}

static func for_piece(source: ArrayMesh) -> ArrayMesh:
	if not cache.has(source):
		cache[source] = _build(source)
	return cache[source]

static func _build(source: ArrayMesh) -> ArrayMesh:
	if source.get_blend_shape_count() != 0:
		return null
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var sums := {}
	for surface in source.get_surface_count():
		var material := source.surface_get_material(surface) as BaseMaterial3D
		if not material or material.albedo_texture or material.vertex_color_use_as_albedo or material.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			return null
		if source.surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
			return null
		var arrays := source.surface_get_arrays(surface)
		if arrays[Mesh.ARRAY_BONES] != null or arrays[Mesh.ARRAY_NORMAL] == null:
			return null
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var faces: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var start := positions.size()
		var input_indices: PackedInt32Array
		if arrays[Mesh.ARRAY_INDEX] != null:
			input_indices = arrays[Mesh.ARRAY_INDEX]
		if input_indices.is_empty():
			for i in verts.size():
				indices.append(start + i)
		else:
			for i in input_indices:
				indices.append(start + i)
		positions.append_array(verts)
		normals.append_array(faces)
		for i in verts.size():
			colors.append(material.albedo_color)
			var seam := Vector3i((verts[i] * 10000.0).round())
			sums[seam] = Vector3(sums.get(seam, Vector3.ZERO)) + faces[i]
	if positions.is_empty():
		return null
	var hull := PackedVector2Array()
	hull.resize(positions.size())
	for i in positions.size():
		var seam := Vector3i((positions[i] * 10000.0).round())
		var n: Vector3 = sums[seam]
		hull[i] = (normals[i] if n.is_zero_approx() else n.normalized()).octahedron_encode()
	var result := ArrayMesh.new()
	var packed := []
	packed.resize(Mesh.ARRAY_MAX)
	packed[Mesh.ARRAY_VERTEX] = positions
	packed[Mesh.ARRAY_NORMAL] = normals
	packed[Mesh.ARRAY_COLOR] = colors
	packed[Mesh.ARRAY_INDEX] = indices
	packed[Mesh.ARRAY_TEX_UV2] = hull
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, packed)
	return result

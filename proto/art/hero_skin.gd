extends RefCounted

# Skins an animated figure in its toon vertex shader (bone_skin.gdshaderinc)
# instead of Godot's GLES3 skinning, which some phone drivers skip: there the
# hero slid around in its bind pose. Bind indices and weights move into
# CUSTOM0/CUSTOM1, the engine Skin is dropped, and update() writes the bone
# palette into the figure's own copies of its toon and ink materials.
const ToonKit := preload("res://art/toon_kit.gd")
const MAX_BINDS := 72
const SWING_ROOM := 1.2	# metres the culling box grows for swinging limbs and the sword
const CUSTOM_FLAGS := (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)

static var _meshes := {}	# source mesh instance id -> converted ArrayMesh

class Palette:
	var skin: Skin
	var bones := PackedInt32Array()
	var binds: Array[Transform3D] = []
	var rows := PackedVector4Array()
	var materials: Array[ShaderMaterial] = []

var skeleton: Skeleton3D
var palettes: Array[Palette] = []
var flash_materials: Array[ShaderMaterial] = []


# Converts every skinned toon piece under the figure. Returns false (and leaves
# the figure on engine skinning) when a piece is outside what the shader handles.
func bind(figure: Node3D) -> bool:
	skeleton = null
	palettes.clear()
	flash_materials.clear()
	var pieces: Array[MeshInstance3D] = []
	for node in figure.find_children("*", "MeshInstance3D", true, false):
		var piece := node as MeshInstance3D
		if piece.skin and piece.mesh is ArrayMesh:
			var owner_skeleton := piece.get_node_or_null(piece.skeleton) as Skeleton3D
			if owner_skeleton == null or (skeleton and owner_skeleton != skeleton):
				return false
			skeleton = owner_skeleton
			pieces.append(piece)
	if pieces.is_empty():
		return false
	for piece in pieces:
		if not _supported(piece):
			skeleton = null
			return false
	for piece in pieces:
		var palette := _palette(piece.skin)
		if palette == null:
			skeleton = null
			palettes.clear()
			return false
		var mesh := _convert(piece.mesh as ArrayMesh)
		for i in mesh.get_surface_count():
			var look := (piece.get_active_material(i) as ShaderMaterial).duplicate() as ShaderMaterial
			look.set_shader_parameter(&"bone_skin", true)
			palette.materials.append(look)
			flash_materials.append(look)
			if look.next_pass:
				look.next_pass = look.next_pass.duplicate()
				look.next_pass.set_shader_parameter(&"bone_skin", true)
				palette.materials.append(look.next_pass)
			piece.set_surface_override_material(i, look)
		piece.skin = null
		piece.skeleton = NodePath()
		piece.mesh = mesh
	update()
	return true


func update() -> void:
	for palette in palettes:
		var row := 0
		for i in palette.bones.size():
			var pose := skeleton.get_bone_global_pose(palette.bones[i]) * palette.binds[i]
			var b := pose.basis
			palette.rows[row] = Vector4(b.x.x, b.y.x, b.z.x, pose.origin.x)
			palette.rows[row + 1] = Vector4(b.x.y, b.y.y, b.z.y, pose.origin.y)
			palette.rows[row + 2] = Vector4(b.x.z, b.y.z, b.z.z, pose.origin.z)
			row += 3
		for look in palette.materials:
			look.set_shader_parameter(&"bone_rows", palette.rows)


func set_hit_flash(amount: float) -> void:
	for material in flash_materials:
		material.set_shader_parameter(&"hero_hit_flash", amount)


func _supported(piece: MeshInstance3D) -> bool:
	var mesh := piece.mesh as ArrayMesh
	if piece.skin.get_bind_count() > MAX_BINDS or mesh.get_blend_shape_count() > 0:
		return false
	for i in mesh.get_surface_count():
		if mesh.surface_get_format(i) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS:
			return false
		var look := piece.get_active_material(i) as ShaderMaterial
		if look == null or look.shader != ToonKit.TOON:
			return false
		if look.next_pass and (look.next_pass as ShaderMaterial).shader != ToonKit.OUTLINE:
			return false
	return true


# One palette per Skin; binds resolve to bones the way Skeleton3D.register_skin does.
func _palette(skin: Skin) -> Palette:
	for palette in palettes:
		if palette.skin == skin:
			return palette
	var palette := Palette.new()
	palette.skin = skin
	for i in skin.get_bind_count():
		var bind_name := skin.get_bind_name(i)
		var bone := skeleton.find_bone(bind_name) if bind_name != &"" else skin.get_bind_bone(i)
		if bone < 0:
			return null
		palette.bones.append(bone)
		palette.binds.append(skin.get_bind_pose(i))
	palette.rows.resize(skin.get_bind_count() * 3)
	palettes.append(palette)
	return palette


static func _convert(source: ArrayMesh) -> ArrayMesh:
	var key := source.get_instance_id()
	if _meshes.has(key):
		return _meshes[key]
	var mesh := ArrayMesh.new()
	for i in source.get_surface_count():
		var arrays := source.surface_get_arrays(i)
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		arrays[Mesh.ARRAY_CUSTOM0] = PackedFloat32Array(Array(bones))
		arrays[Mesh.ARRAY_CUSTOM1] = arrays[Mesh.ARRAY_WEIGHTS]
		arrays[Mesh.ARRAY_BONES] = null
		arrays[Mesh.ARRAY_WEIGHTS] = null
		mesh.add_surface_from_arrays(source.surface_get_primitive_type(i), arrays, [], {}, CUSTOM_FLAGS)
		mesh.surface_set_name(i, source.surface_get_name(i))
		mesh.surface_set_material(i, source.surface_get_material(i))
	mesh.custom_aabb = source.get_aabb().grow(SWING_ROOM)
	_meshes[key] = mesh
	return mesh

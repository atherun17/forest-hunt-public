extends RefCounted

const Sight := preload("res://actor_occlusion.gd")
const ACTOR_HEIGHT := 1.69
const HALF_WIDTH := .38
const FADED := .38

class Piece:
	var mesh: MeshInstance3D
	var bounds: AABB
	var to_local: Transform3D
	var original: Material
	var faded: Material

class Arch:
	var pieces: Array[Piece] = []
	var opacity := 1.0

var _arches: Array[Arch] = []
var _fade_shaders: Dictionary = {}


func add_frame(frame: Node3D) -> void:
	var arch := Arch.new()
	for child in frame.get_children():
		if child is MeshInstance3D:
			var piece := Piece.new()
			piece.mesh = child
			piece.bounds = child.get_aabb().grow(.07)
			piece.to_local = child.global_transform.affine_inverse()
			piece.original = child.material_override
			arch.pieces.append(piece)
	if not arch.pieces.is_empty():
		_arches.append(arch)


func update(camera: Camera3D, hero: Node3D, lina: Node3D, delta: float) -> void:
	var sight := Sight.rays(camera, hero.global_position, ACTOR_HEIGHT, HALF_WIDTH)
	if lina.is_visible_in_tree():
		sight.append_array(Sight.rays(camera, lina.global_position, ACTOR_HEIGHT, HALF_WIDTH))

	for arch in _arches:
		# Test the individual stones, not the empty opening of the arch. A hit
		# on any stone fades the complete frame with a single shared opacity.
		var blocked := false
		for piece in arch.pieces:
			if Sight.intersects(piece.bounds, sight, piece.to_local):
				blocked = true
				break
		# Clear a moving figure quickly, then let the stone return more slowly.
		var opacity := move_toward(arch.opacity, FADED if blocked else 1.0, delta * (14.0 if blocked else 4.0))
		if opacity == arch.opacity:
			continue
		arch.opacity = opacity
		for piece in arch.pieces:
			_set_opacity(piece, opacity)


func _set_opacity(piece: Piece, opacity: float) -> void:
	if opacity == 1.0:
		piece.mesh.material_override = piece.original
		return
	if piece.faded == null:
		piece.faded = _fade_material(piece.original if piece.original != null else piece.mesh.get_active_material(0))
	var stone := piece.faded as BaseMaterial3D
	if stone:
		stone.albedo_color.a = opacity
	else:
		piece.faded.set_shader_parameter(&"cutaway_opacity", opacity)
	piece.mesh.material_override = piece.faded


func _fade_material(original: Material) -> Material:
	var material := original.duplicate() as Material
	if material is BaseMaterial3D:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		return material
	var trim := material as ShaderMaterial
	var paint := original as ShaderMaterial
	var original_shader := paint.shader
	if not _fade_shaders.has(original_shader):
		var fade := Shader.new()
		var code := original_shader.code.replace("void fragment() {", "uniform float cutaway_opacity = 1.0;\nvoid fragment() {")
		var end := code.rfind("}")
		fade.code = code.insert(end, "\n\tALPHA *= cutaway_opacity;\n")
		_fade_shaders[original_shader] = fade
	trim.shader = _fade_shaders[original_shader]
	for uniform in original_shader.get_shader_uniform_list():
		var value = paint.get_shader_parameter(uniform.name)
		if value != null:
			trim.set_shader_parameter(uniform.name, value)
	return material


# Individual moving practice pieces use the same material fade as arch stones.
func add_practice_mesh(mesh: MeshInstance3D, padding := 1.5) -> void:
	if mesh.mesh == null:
		return
	var arch := Arch.new()
	var piece := Piece.new()
	piece.mesh = mesh
	piece.bounds = mesh.get_aabb().grow(padding)
	piece.original = mesh.material_override
	arch.pieces.append(piece)
	_practice.append(arch)


var _practice: Array[Arch] = []


func update_practice(camera: Camera3D, subjects: Array[Node3D], active: bool, delta: float) -> void:
	var sight: Array[PackedVector3Array] = []
	if active:
		for subject in subjects:
			if subject.is_visible_in_tree():
				sight.append_array(Sight.rays(camera, subject.global_position, ACTOR_HEIGHT, HALF_WIDTH))
	for arch in _practice:
		var piece := arch.pieces[0]
		var blocked := active and piece.mesh.is_visible_in_tree() and Sight.intersects(piece.bounds, sight, piece.mesh.global_transform.affine_inverse())
		var opacity := move_toward(arch.opacity, .3 if blocked else 1.0, delta * (4.67 if active else 20.0))
		if opacity != arch.opacity:
			arch.opacity = opacity
			_set_opacity(piece, opacity)

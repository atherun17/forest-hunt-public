extends RefCounted
## Presentation of the defeated Borg. Targeting and rewards are settled at the blow.

const HIT_STOP := 0.08
const SLOW_END := HIT_STOP + 0.60
const HIT_FLASH := 0.052
const QUIET_AFTER_LANDING := 2.0
const FIRST_LANDING := 1.35
const REPEAT_LANDING := 0.55

var core: Node3D
var visual: Node3D
var first: bool
var age := 0.0
var landing: float
var finish: float
var notes: Array[Array] = []
var loot := ""
var reduced: bool
var impact: Vector3

var _rest: Transform3D
var _side: float
var _recoil: Vector3
var _flash_surfaces: Array[Array] = []
var _shadow: MeshInstance3D
var _shadow_rest: Vector3
var _folded_meshes: Array[MeshInstance3D] = []
var _support := PackedVector3Array()
var _folded_support := PackedVector3Array()


func _init(target, game, first_clear: bool, knock: Vector3, impact_at: Vector3) -> void:
	core = target
	first = first_clear
	landing = FIRST_LANDING if first else REPEAT_LANDING
	finish = landing + QUIET_AFTER_LANDING
	reduced = game.profile.data.reduced_hitstop
	visual = target.visual
	_rest = visual.transform
	impact = impact_at
	_recoil = core.global_basis.inverse() * knock
	for child in core.get_children():
		if child is MeshInstance3D and child != visual:
			_shadow = child
			_shadow_rest = _shadow.position
			break
	var toward_camera: float = (game.camera.position - core.position).dot(core.basis.x)
	_side = 1.0 if toward_camera < 0.0 else -1.0
	# The imported boar has a rigid body mesh. Fold the front legs and the
	# matching guards without disturbing the head, carapace or broken pieces.
	if DisplayServer.get_name() != "headless":
		_prepare_meshes()
		_start_flash()
	pose()


func _start_flash() -> void:
	var flashed := {}
	for piece: MeshInstance3D in visual.find_children("*", "MeshInstance3D", true, false):
		if not piece.is_visible_in_tree() or piece.mesh == null:
			continue
		for surface in piece.mesh.get_surface_count():
			var look := piece.get_active_material(surface) as ShaderMaterial
			if look == null:
				continue
			if not flashed.has(look):
				var bright: ShaderMaterial = look.duplicate()
				bright.set_shader_parameter(&"glow_color", Color(1.0, 0.83, 0.60, 0.92))
				bright.set_shader_parameter(&"hero_hit_flash", 0.76)
				flashed[look] = bright
			_flash_surfaces.append([piece, surface, piece.get_surface_override_material(surface)])
			piece.set_surface_override_material(surface, flashed[look])


func _prepare_meshes() -> void:
	var supports := {}
	for piece: MeshInstance3D in visual.find_children("*", "MeshInstance3D", true, false):
		var mesh := piece.mesh as ArrayMesh
		if mesh == null or not piece.visible or mesh.get_blend_shape_count() > 0:
			continue
		var to_body := visual.global_transform.affine_inverse() * piece.global_transform
		var from_body := to_body.basis.inverse()
		var fold := piece.name in [&"body", &"field_coat_and_hoof_guards", &"CoatAndHoofGuards"]
		var bent := ArrayMesh.new()
		bent.add_blend_shape(&"KneesGive")
		bent.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_RELATIVE
		var materials: Array[Material] = []
		for surface in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var delta := PackedVector3Array()
			delta.resize(vertices.size())
			for i in vertices.size():
				var point := to_body * vertices[i]
				var shift := _knee_fold(point) if fold else Vector3.ZERO
				delta[i] = from_body * shift
				# Weld duplicate positions across the material seams.
				supports[Vector3i((point * 1000.0).round())] = [point, shift]
			if fold:
				var shape := []
				shape.resize(Mesh.ARRAY_MAX)
				shape[Mesh.ARRAY_VERTEX] = delta
				if arrays[Mesh.ARRAY_NORMAL] != null:
					var normals := PackedVector3Array()
					normals.resize(vertices.size())
					shape[Mesh.ARRAY_NORMAL] = normals
				if arrays[Mesh.ARRAY_TANGENT] != null:
					var tangents := PackedFloat32Array()
					tangents.resize(vertices.size() * 4)
					shape[Mesh.ARRAY_TANGENT] = tangents
				bent.add_surface_from_arrays(mesh.surface_get_primitive_type(surface), arrays, [shape])
				materials.append(piece.get_active_material(surface))
		if fold and bent.get_surface_count() == mesh.get_surface_count():
			piece.mesh = bent
			for surface in materials.size():
				piece.set_surface_override_material(surface, materials[surface])
			_folded_meshes.append(piece)
	for sample: Array in supports.values():
		_support.append(sample[0])
		_folded_support.append(sample[1])


func _knee_fold(point: Vector3) -> Vector3:
	var low := 1.0 - smoothstep(0.12, 1.55, point.y)
	var front := smoothstep(-0.85, 0.15, point.z)
	var knee := smoothstep(0.14, 0.63, point.y) * (1.0 - smoothstep(0.63, 1.42, point.y))
	return Vector3(-signf(point.x) * (0.08 * low + 0.19 * knee),
		low * lerpf(0.38, 0.68, front), -lerpf(0.20, 0.45, front) * low + 0.24 * knee)


func hit_stop_duration() -> float:
	return HIT_STOP if first and not reduced else 0.0


func simulation_rate() -> float:
	if not first or reduced:
		return 1.0
	if age + 0.000001 < HIT_STOP:
		return 0.0
	return 0.3 if age + 0.000001 < SLOW_END else 1.0


func pose() -> void:
	if age >= HIT_FLASH and not _flash_surfaces.is_empty():
		for surface in _flash_surfaces:
			surface[0].set_surface_override_material(surface[1], surface[2])
		_flash_surfaces.clear()
	if age > landing + 0.27:
		return
	var time := age if first else age * FIRST_LANDING / REPEAT_LANDING
	var strike_time := maxf(0.0, time - hit_stop_duration())
	var recoil := 1.0 - smoothstep(0.0, 0.37, strike_time)
	var stagger := smoothstep(0.0, 0.12, strike_time) * (1.0 - smoothstep(0.19, 0.50, strike_time))
	var knees := smoothstep(0.16, 0.71, time)
	var fall := pow(clampf(inverse_lerp(0.70, FIRST_LANDING, time), 0.0, 1.0), 1.75)
	var settle := smoothstep(0.0, 0.07, age - landing) * (1.0 - smoothstep(0.07, 0.27, age - landing))
	var pitch := _recoil.z * (0.11 * recoil + 0.16 * stagger) - 0.14 * stagger
	pitch += 0.27 * knees * (1.0 - 0.65 * fall)
	var roll := -_recoil.x * (0.15 * recoil + 0.28 * stagger)
	roll += _side * (0.29 * knees + 1.17 * fall - 0.055 * settle)
	var turn := Basis.from_euler(Vector3(pitch, _side * 0.28 * stagger, roll))
	var basis := turn * _rest.basis
	var lowest := -0.42 * knees - 0.65 * fall
	if not _support.is_empty():
		lowest = INF
		for i in _support.size():
			var point := _support[i] + _folded_support[i] * knees
			var height := basis.x.y * point.x + basis.y.y * point.y + basis.z.y * point.z
			lowest = minf(lowest, height)
	for mesh in _folded_meshes:
		mesh.set_blend_shape_value(0, knees)
	var shift := _recoil * (0.48 * recoil + 0.69 * stagger) + Vector3(-_side * 0.54 * fall, 0.0, 0.0)
	var origin := _rest.origin + shift
	origin.y = -lowest + 0.025
	visual.transform = Transform3D(basis, origin)
	if _shadow != null:
		_shadow.position = _shadow_rest + shift + Vector3(-_side * 0.93 * fall, 0.0, 0.0)


func landing_span() -> PackedVector3Array:
	var flank := visual.position + Vector3(-_side * 2.65, 0.0, 0.0)
	flank.y = 0.0
	return PackedVector3Array([core.to_global(flank + Vector3.FORWARD * 2.55),
		core.to_global(flank + Vector3.BACK * 2.75)])


func zoom_scale() -> float:
	var push := smoothstep(0.0, 0.44, maxf(0.0, age - hit_stop_duration()))
	var returning := smoothstep(landing + 0.28, landing + (0.97 if first else 0.62), age)
	return 1.0 - (0.0945 if first else 0.0336) * push * (1.0 - returning)

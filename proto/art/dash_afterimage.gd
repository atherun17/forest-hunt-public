extends Node3D

const GHOST_SHADER := preload("res://art/dash_afterimage.gdshader")
const INTERVAL := 0.055
const LIFETIME := 0.18
const CAPACITY := 4

class Echo extends Node3D:
	var left := 0.0
	var pieces: Array[MeshInstance3D] = []

var sources: Array[MeshInstance3D] = []
var pool: Array[Echo] = []
var emit_in := 0.0
var next := 0


func bind_figure(figure: Node3D) -> void:
	for echo in pool:
		echo.queue_free()
	pool.clear()
	sources.clear()
	next = 0
	for node in figure.find_children("*", "MeshInstance3D", true, false):
		var piece := node as MeshInstance3D
		if piece.mesh != null:
			sources.append(piece)


func start() -> void:
	if sources.is_empty():
		return
	if pool.is_empty():
		_build_pool()
	emit_in = INTERVAL
	_capture()


func step(delta: float, moving_dash: bool) -> void:
	for echo in pool:
		if echo.left <= 0.0:
			continue
		echo.left = maxf(0.0, echo.left - delta)
		echo.visible = echo.left > 0.0
		for piece in echo.pieces:
			(piece.material_override as ShaderMaterial).set_shader_parameter("opacity", 0.38 * echo.left / LIFETIME)
	if moving_dash and not pool.is_empty():
		emit_in -= delta
		if emit_in <= 0.0:
			emit_in = maxf(0.0, emit_in + INTERVAL)
			_capture()


func _build_pool() -> void:
	for i in CAPACITY:
		var echo := Echo.new()
		add_child(echo)
		echo.visible = false
		for source in sources:
			var piece := MeshInstance3D.new()
			piece.mesh = source.mesh
			piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var material := ShaderMaterial.new()
			material.shader = GHOST_SHADER
			piece.material_override = material
			echo.add_child(piece)
			echo.pieces.append(piece)
		pool.append(echo)


func _capture() -> void:
	var echo := pool[next]
	next = (next + 1) % pool.size()
	echo.left = LIFETIME
	echo.visible = true
	for i in sources.size():
		var source := sources[i]
		var piece := echo.pieces[i]
		piece.global_transform = source.global_transform
		piece.visible = source.visible
		var material := piece.material_override as ShaderMaterial
		var source_material := source.get_active_material(0) as ShaderMaterial
		var skinned: bool = source_material != null and source_material.get_shader_parameter("bone_skin") == true
		material.set_shader_parameter("bone_skin", skinned)
		if skinned:
			material.set_shader_parameter("bone_rows", source_material.get_shader_parameter("bone_rows"))
		material.set_shader_parameter("opacity", 0.38)

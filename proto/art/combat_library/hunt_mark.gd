extends Sprite3D
## A broken brush ring around the quarry's feet. Bodies and attack tells draw over it.

const INK := preload("res://art/combat_library/hunt_mark.svg")
const FRAGMENTS := preload("res://art/combat_library/hunt_mark_fragments.svg")
const DRY_INK := preload("res://art/combat_library/hunt_mark_dry.gdshader")
const INK_SIZE_M := 1.92
const PINCH_SECONDS := 0.050
const BURST_SECONDS := 0.20
const DRY_SECONDS := 0.40

var _camera: Camera3D
var _offset: float
var _age := 0.0
var _release_age := -1.0
var _consumed := false
var _release_scale := 1.0


func pin_to_feet(camera: Camera3D, radius: float) -> void:
	name = &"HuntMark"
	_camera = camera
	_offset = clampf(radius * 0.28 + 0.10, 0.22, 0.75)
	top_level = true
	axis = Vector3.AXIS_Y
	texture = INK
	pixel_size = INK_SIZE_M / INK.get_width()
	texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	render_priority = -4
	_process(0.0)


func is_releasing() -> bool:
	return _release_age >= 0.0


func reapply() -> void:
	_age = 0.0
	_release_age = -1.0
	texture = INK
	material_override = null
	_process(0.0)


func release(consumed: bool) -> void:
	if is_releasing():
		return
	_release_age = 0.0
	_consumed = consumed
	_release_scale = scale.x
	if not consumed:
		var dry := ShaderMaterial.new()
		dry.shader = DRY_INK
		dry.set_shader_parameter("ink", INK)
		dry.render_priority = render_priority
		material_override = dry


func _process(delta: float) -> void:
	var near := _camera.global_basis.z.slide(Vector3.UP).normalized()
	var foot: Vector3 = get_parent().global_position
	global_position = Vector3(foot.x, 0.041, foot.z) + near * _offset
	rotation.y = atan2(near.x, near.z) - 0.14
	if is_releasing():
		_animate_release(delta)
		return
	_age = minf(_age + delta, 0.18)
	var wet := 1.0 - smoothstep(0.045, 0.18, _age)
	modulate = Color(0.91 + wet * 0.09, 1.0, 0.94 + wet * 0.06, 0.96 + wet * 0.04)
	scale = Vector3.ONE * lerpf(0.76, 1.0, smoothstep(0.0, 0.085, _age))


func _animate_release(delta: float) -> void:
	_release_age += delta
	var duration := BURST_SECONDS if _consumed else DRY_SECONDS
	if _release_age >= duration:
		hide()
		queue_free()
		return
	if not _consumed:
		var dry := material_override as ShaderMaterial
		dry.set_shader_parameter("dryness", _release_age / DRY_SECONDS)
	elif _release_age < PINCH_SECONDS:
		var t := smoothstep(0.0, PINCH_SECONDS, _release_age)
		scale = Vector3.ONE * lerpf(_release_scale, 0.60, t)
		modulate = Color(0.98, 1.0, 0.98, 1.0)
	else:
		var t := inverse_lerp(PINCH_SECONDS, BURST_SECONDS, _release_age)
		texture = FRAGMENTS
		scale = Vector3.ONE * lerpf(0.60, 1.35, 1.0 - pow(1.0 - t, 3.0))
		modulate = Color(1.0, 1.0, 1.0, 1.0 - smoothstep(0.12, 1.0, t))

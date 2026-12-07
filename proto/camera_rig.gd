class_name CameraRig
extends RefCounted

# Follow camera, trauma shake for the fixed quarter-view camera.
# Written instead of Phantom Camera: the orthographic framing, trauma model and zoom needed here are ~100 lines.
# Shake is applied through Camera3D.h_offset/v_offset: that shifts the frustum in the
# camera's own screen plane, so it never fights the position follow and costs no nodes.
const MAX_OFFSET := 0.18	# metres at trauma 1
const DECAY := 1.6	# trauma per second
const NOISE_SPEED := 38.0
const FOLLOW_RATE := 8.0

var camera: Camera3D
var shake_enabled := true
var trauma := 0.0
var clock := 0.0
var noise := FastNoiseLite.new()
var shake := Vector2.ZERO	# last applied offset, metres
var written := false
var kick := Vector2.ZERO
var kick_left := 0.0
var kick_duration := 0.0
func _init() -> void:
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 1.0
	noise.seed = 7


func bind(cam: Camera3D) -> void:
	camera = cam


func follow(delta: float, target: Vector3) -> void:
	camera.position = camera.position.lerp(target, 1.0 - exp(-FOLLOW_RATE * delta))


func add_trauma(amount: float) -> void:
	if shake_enabled:
		trauma = minf(1.0, trauma + amount)


func impact(direction: Vector3, strength: float, duration: float) -> void:
	if not shake_enabled or camera == null:
		return
	var horizontal := camera.global_basis.x.dot(direction.normalized())
	var sign_x := 1.0 if horizontal >= 0.0 else -1.0
	kick = Vector2(horizontal * 0.78 + sign_x * 0.22, -0.34).normalized() * minf(strength, MAX_OFFSET)
	kick_duration = duration
	kick_left = duration


func set_shake_enabled(enabled: bool) -> void:
	shake_enabled = enabled
	if not enabled:
		clear_impact()


func clear_impact() -> void:
	trauma = 0.0
	kick_left = 0.0
	_clear_shake()


func _clear_shake() -> void:
	if camera != null and written:
		camera.h_offset = 0.0
		camera.v_offset = 0.0
		shake = Vector2.ZERO
		written = false


# Real-time driver (game._process): shake keeps playing during hitstop.
func step(delta: float) -> void:
	if camera == null:
		return
	clock += delta
	trauma = maxf(0.0, trauma - DECAY * delta)
	if not shake_enabled or (trauma <= 0.0 and kick_left <= 0.0):
		_clear_shake()
		return
	shake = Vector2.ZERO
	if trauma > 0.0:
		var power := trauma * trauma * MAX_OFFSET
		shake = Vector2(noise.get_noise_2d(clock * NOISE_SPEED, 0.0), noise.get_noise_2d(clock * NOISE_SPEED, 91.0)) * power
	if kick_left > 0.0:
		var phase := 1.0 - kick_left / kick_duration
		shake += kick * cos(phase * TAU * 0.78) * pow(1.0 - phase, 1.45)
		kick_left = maxf(0.0, kick_left - delta)
	shake = shake.limit_length(MAX_OFFSET)
	camera.h_offset = shake.x
	camera.v_offset = shake.y
	written = true

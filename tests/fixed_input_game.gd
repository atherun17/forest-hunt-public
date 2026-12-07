extends "res://game.gd"
## Translate the production input guard to the fixed clock for accelerated tests.

var input_guard_ticks := 0


func block_combat_input(seconds: float) -> void:
	super(seconds)
	input_guard_ticks = ceili(seconds * Engine.physics_ticks_per_second)
	if input_guard_ticks > 0:
		# Preserve the production release requirement and buffer reset while the
		# test counts the same lock duration in physics ticks.
		blade.suppress_until = 0x7fffffffffffffff


func advance_input_guard() -> bool:
	if input_guard_ticks == 0:
		return false
	input_guard_ticks -= 1
	if input_guard_ticks > 0:
		return false
	blade.suppress_until = 0
	return true


func _physics_process(delta: float) -> void:
	super(delta)
	advance_input_guard()

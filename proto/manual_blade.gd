extends RefCounted

const ActionTiming := preload("res://mb/action_timing.gd")

signal action_release(action_id: int, target: Node3D)

# Attack cadence, shapes and damage share an external table with the rest of the kit.
var tuning: Dictionary
var chain := 0
var chain_window := 0.0
var swing_delay := 0.0
var dash_cancel_at := 0.0
var close_cut: Node3D
var sword_wave: Node3D
var stationary_press_left := 0.0
var walking_hold := false
var dash_swing := false
var dash_left := 0.0
var dash_iframes_left := 0.0
var dash_iframes_bonus := 0.0
var dash_stop_left := 0.0
var dash_strike_left := 0.0
var dash_attack_pending := false
var held_suppressed := false
var dash_cooldown := 0.0
var dash_extra := 0
var dash_extra_capacity := 0
var dash_direction := Vector3.ZERO
var attack_buffer := 0.0
var dash_buffer := false
var dash_buffer_left := 0.0
var suppress_until := 0
var wait_for_release := false
var targeted := false
var weapon_id := "sword"
var focus: Node3D
var approach: Node3D
var approach_drive := Vector3.ZERO
var action_id := 0

func block(seconds: float) -> void:
	suppress_until = Time.get_ticks_msec() + ceili(seconds * 1000.0)
	wait_for_release = Input.is_action_pressed("attack") or Input.is_action_pressed("dash")
	attack_buffer = 0.0
	stationary_press_left = 0.0
	approach = null
	dash_attack_pending = false
	dash_buffer = false
	dash_buffer_left = 0.0


func input_allowed() -> bool:
	if wait_for_release:
		wait_for_release = Input.is_action_pressed("attack") or Input.is_action_pressed("dash")
	return not wait_for_release and Time.get_ticks_msec() >= suppress_until


func request_attack() -> void:
	if not input_allowed() or dash_left > 0.0:
		return
	if dash_strike_left > 0.0 and weapon_id == "sword":
		dash_attack_pending = true
	else:
		attack_buffer = float(tuning.buffer_sec)
		stationary_press_left = float(tuning.stationary_buffer_sec)


func request_target(target: Node3D) -> void:
	if not input_allowed() or dash_left > 0.0:
		return
	focus = target
	approach = null
	attack_buffer = float(tuning.buffer_sec)
	stationary_press_left = float(tuning.stationary_buffer_sec)


func request_dash() -> void:
	if input_allowed():
		dash_buffer = true
		dash_buffer_left = float(tuning.dash_buffer_sec)


func handle(event: InputEvent) -> void:
	if event.is_action_pressed("attack"):
		request_attack()
	if event.is_action_pressed("dash"):
		request_dash()


func set_extra_dash_capacity(capacity: int) -> void:
	dash_extra = clampi(dash_extra + capacity - dash_extra_capacity, 0, capacity)
	dash_extra_capacity = capacity


func dash_remaining() -> float:
	return 0.0 if dash_extra > 0 else dash_cooldown


func can_dash_this_tick(delta: float, dash_rate: float, skill_windup := false) -> bool:
	return (not skill_windup and dash_buffer and dash_left <= 0.0 and dash_stop_left <= 0.0
		and (targeted or swing_delay <= dash_cancel_at + 0.00001)
		and dash_remaining() <= delta * dash_rate + 0.00001 and input_allowed())


func cancel_for_walk(game) -> void:
	if not dash_swing and (swing_delay > 0.0 or chain > 0):
		_cancel_swing(game)
		game.motion.cancel_strike(true)
		game.trail.reset()


func age_stationary_press(delta: float) -> void:
	if stationary_press_left > 0.0:
		stationary_press_left = maxf(0.0, stationary_press_left - delta)


func step(delta: float, game, drive: Vector3, held: bool, skill_casting := false, skill_windup := false) -> bool:
	var allowed := input_allowed()
	var dash_rate: float = game.awaken.dash_rate()
	var moving := not drive.is_zero_approx()
	var walking := moving and dash_left <= 0.0 and dash_stop_left <= 0.0
	approach_drive = Vector3.ZERO
	if not targeted and not skill_casting:
		if walking:
			cancel_for_walk(game)
			attack_buffer = 0.0
		walking_hold = held and (walking_hold or walking)
	if targeted:
		# Keep fractional overrun until the next action can begin. Rounding each
		# attack to a tick would change the sustained rate of the combo.
		if swing_delay != 0.0:
			swing_delay -= delta
	else:
		swing_delay = maxf(0.0, swing_delay - delta)
	chain_window = maxf(0.0, chain_window - delta)
	if chain_window == 0.0:
		chain = 0
	if can_dash_this_tick(delta, dash_rate, skill_windup):
		_start_dash(game, drive, dash_cooldown > delta * dash_rate + 0.00001)
		skill_casting = false
	else:
		dash_cooldown = maxf(0.0, dash_cooldown - delta * dash_rate)
		if dash_cooldown <= 0.0 and dash_extra < dash_extra_capacity:
			dash_extra += 1
			dash_cooldown = dash_duration(game)
		dash_buffer_left = maxf(0.0, dash_buffer_left - delta)
		dash_buffer = allowed and dash_buffer and dash_buffer_left > 0.0

	var moving_dash := dash_left > 0.0
	if not moving_dash:
		dash_iframes_left = maxf(0.0, dash_iframes_left - delta)
	var movement_locked := moving_dash or dash_stop_left > 0.0
	# A hold that began during the dash cannot generate a new strike at the exit.
	if movement_locked or dash_strike_left > 0.0:
		held_suppressed = held
	else:
		held_suppressed = held_suppressed and held
	var after_travel := delta
	if moving_dash:
		after_travel -= _move_dash(delta, game)
		dash_iframes_left = maxf(0.0, dash_iframes_left - after_travel)
	dash_stop_left = maxf(0.0, dash_stop_left - after_travel)
	dash_strike_left = maxf(0.0, dash_strike_left - after_travel)
	if dash_stop_left <= 0.00001:
		dash_stop_left = 0.0

	if movement_locked and dash_left == 0.0 and dash_stop_left == 0.0:
		var controls: Variant = game.get("form_controls")
		if controls != null and controls.finish_dodge_cast():
			skill_casting = true

	if skill_casting:
		# A skill can outlast the previous basic's cadence. Don't bank those ticks.
		swing_delay = maxf(0.0, swing_delay)
		attack_buffer = maxf(0.0, attack_buffer - delta)
		age_stationary_press(delta)
		return true

	if targeted:
		var attack_locked := false
		if allowed and dash_left == 0.0 and dash_stop_left == 0.0:
			attack_locked = _step_targeted(game, drive, held and not held_suppressed)
		attack_buffer = maxf(0.0, attack_buffer - delta)
		age_stationary_press(delta)
		return movement_locked or attack_locked

	if allowed and dash_left == 0.0 and dash_stop_left == 0.0 and swing_delay <= 0.00001:
		if dash_attack_pending:
			_strike(game, true)
		elif not moving:
			if stationary_press_left > 0.0 or attack_buffer > 0.0 or (held and not held_suppressed and not walking_hold):
				walking_hold = false
				_strike(game)
			elif game.profile.data.auto_blade_enabled and dash_strike_left == 0.0:
				var target: Node3D = game.nearest(float(tuning.aim_range_m), true)
				if target:
					_strike(game, false, target)
	attack_buffer = maxf(0.0, attack_buffer - delta)
	age_stationary_press(delta)
	return movement_locked


func _step_targeted(game, drive: Vector3, held: bool) -> bool:
	if is_instance_valid(close_cut) and close_cut.age < 0.0:
		return true
	var moving := not drive.is_zero_approx()
	var commanded := attack_buffer > 0.0 or stationary_press_left > 0.0 or held
	if moving and not commanded and not dash_attack_pending \
			and (is_instance_valid(close_cut) or game.motion.sword_clip != &""):
		# Walking cancels the pose without advancing the next attack's cadence.
		var remaining := swing_delay
		_cancel_swing(game)
		swing_delay = remaining
		game.motion.cancel_strike(true)
		game.trail.reset()
	if swing_delay > ActionTiming.EPSILON:
		return commanded
	var cadence_overrun := maxf(0.0, -swing_delay)
	swing_delay = 0.0
	if dash_attack_pending:
		_strike(game, true)
		return true

	var weapon: Dictionary = tuning.basic_weapons[weapon_id]
	var row := ActionTiming.basic_action(tuning, weapon, chain % weapon.actions.size())
	var acquisition := float(weapon.aim_range_m) * float(game.awaken.reach_scale())
	var target: Node3D
	if game.is_basic_target(approach):
		target = approach
	elif commanded:
		target = focus if game.is_basic_target(focus) else game.nearest(acquisition, false, false, true)
	elif not moving and game.profile.data.auto_blade_enabled and dash_strike_left == 0.0:
		target = game.nearest(acquisition, false, false, true)
	else:
		approach = null
		return false

	var reach := float(row.radius) * float(game.awaken.reach_scale())
	if target and not _in_reach(game, target, reach):
		if commanded or target == approach:
			approach = target
			attack_buffer = 0.0
			stationary_press_left = 0.0
			var offset: Vector3 = target.position - game.hero.position
			offset.y = 0.0
			approach_drive = offset.normalized()
		return false
	if not target and not commanded:
		approach = null
		return false
	approach = null
	_strike(game, false, target, drive, cadence_overrun)
	return true


func _in_reach(game, target: Node3D, reach: float) -> bool:
	var gap: Vector3 = target.position - game.hero.position
	var radius := reach + float(target.get("radius"))
	return Vector2(gap.x, gap.z).length_squared() <= radius * radius


func _cancel_swing(game, interrupt_skill := false) -> void:
	var controls: Variant = game.get("form_controls")
	if controls != null and (interrupt_skill or not controls.slice_casting()):
		controls.interrupt_action()
	# A wave released before the interruption travels independently of the sword.
	for cut in [close_cut, sword_wave if is_instance_valid(sword_wave) and sword_wave.age < 0.0 else null]:
		if is_instance_valid(cut) and not cut.is_queued_for_deletion():
			game.combat.cuts.erase(cut)
			cut.queue_free()
	close_cut = null
	sword_wave = null
	dash_swing = false
	swing_delay = 0.0
	dash_cancel_at = 0.0
	chain = 0
	chain_window = 0.0
	attack_buffer = 0.0
	dash_attack_pending = false
	dash_strike_left = 0.0


func interrupt(game) -> void:
	_cancel_swing(game, true)
	block(0.0)
	wait_for_release = false
	focus = null
	dash_left = 0.0
	dash_iframes_left = 0.0
	dash_iframes_bonus = 0.0
	dash_stop_left = 0.0
	held_suppressed = false


func remove_dash_invulnerability_bonus() -> void:
	dash_iframes_left = maxf(0.0, dash_iframes_left - dash_iframes_bonus)
	dash_iframes_bonus = 0.0


func dash_duration(game) -> float:
	return maxf(0.3, float(tuning.dash_cooldown_sec) + float(game.stat("dash_cooldown_sec_add")))


func _start_dash(game, drive: Vector3, use_extra := false) -> void:
	_cancel_swing(game, true)
	approach = null
	stationary_press_left = 0.0
	game.recall_cast = 0.0
	game.hitstop_left = 0.0
	game.awaken.pending = false
	dash_buffer = false
	dash_buffer_left = 0.0
	dash_direction = drive.normalized() if drive.length_squared() > 0.001 else Vector3(sin(game.heading), 0, cos(game.heading))
	game.heading = atan2(dash_direction.x, dash_direction.z)
	if use_extra:
		dash_extra -= 1
	else:
		dash_cooldown = dash_duration(game)
	dash_left = float(tuning.dash_duration_sec)
	var base := float(tuning.dash_iframes_sec)
	dash_iframes_bonus = base * maxf(0.0, game.stat("dash_iframes_multiplier") - 1.0)
	dash_iframes_left = base + dash_iframes_bonus
	game.combat_cue.emit("dash")


func _move_dash(delta: float, game) -> float:
	var travel := minf(delta, dash_left)
	var phased := minf(travel, dash_iframes_left)
	if phased > 0.0:
		_dash_segment(phased, game, true)
		dash_iframes_left -= phased
		if dash_iframes_left <= 0.00001:
			dash_iframes_left = 0.0
	if travel > phased:
		_dash_segment(travel - phased, game, false)
	if dash_left <= 0.00001:
		dash_left = 0.0
		dash_stop_left = float(tuning.dash_end_stop_sec)
		dash_strike_left = float(tuning.dash_chain_window_sec)
	return travel


func _dash_segment(seconds: float, game, phasing: bool) -> void:
	var power := float(tuning.get("dash_ease_power", 2))
	var before := dash_left / float(tuning.dash_duration_sec)
	dash_left = maxf(0.0, dash_left - seconds)
	var after := dash_left / float(tuning.dash_duration_sec)
	# Integrate the ease-out (power 3 = cubic burst, then a skid) so flat-ground distance
	# is independent of tick size.
	var distance := float(tuning.dash_distance_m) * (pow(before, power) - pow(after, power))
	game.displace_hero(dash_direction * distance, phasing)


# Current dash speed as a share of its opening burst: 1 at the start, 0 when travel ends.
func dash_speed_share() -> float:
	if dash_left <= 0.0:
		return 0.0
	return pow(dash_left / float(tuning.dash_duration_sec), float(tuning.get("dash_ease_power", 2)) - 1.0)


func _strike(game, dash_strike := false, target: Node3D = null,
		drive := Vector3.ZERO, cadence_overrun := 0.0) -> void:
	var weapon: Dictionary = tuning.basic_weapons[weapon_id] if targeted else {}
	var strikes: Array = weapon.actions if targeted and not dash_strike else tuning.strikes
	chain = 3 if dash_strike else chain % strikes.size() + 1
	if dash_strike:
		game.heading = atan2(dash_direction.x, dash_direction.z)
	else:
		if not target and not targeted:
			target = game.nearest(float(tuning.aim_range_m) * game.awaken.reach_scale(), true)
		if target:
			var direction: Vector3 = target.position - game.hero.position
			if direction.length_squared() > 0.00001:
				game.heading = atan2(direction.x, direction.z)
		elif targeted and not drive.is_zero_approx():
			game.heading = atan2(drive.x, drive.z)
	var row: Dictionary = tuning.dash_cut if dash_strike else strikes[chain - 1]
	var compiled := 0
	if targeted:
		action_id += 1
		if dash_strike:
			row = ActionTiming.from_motion(row, float(tuning.dash_release_source_sec), 1.0)
		else:
			row = ActionTiming.basic_action(tuning, weapon, chain - 1)
			var stats := ActionTiming.basic_stats(game.combat_core, weapon, game.level,
				float(game.stat("attack_speed_multiplier_add")))
			row = ActionTiming.timed_basic(row, weapon, stats)
			if game.form_progression and game.form_controls.has_compiled_basic():
				row.damage = 0.0 # The cut is visual. ActionSpec owns the contact wound.
				compiled = int(game.form_controls.begin_compiled_basic(target, stats, row))
				if compiled == 0:
					return
			else:
				var target_id: int = game._combat_unit_id(target) if target else 0
				row.damage = ActionTiming.basic_damage(game.combat_core, row, stats, 1, target_id)
	dash_swing = dash_strike
	sword_wave = null
	if row.get("launch_wave", false) and compiled == 0:
		var wave: Dictionary = tuning.wave
		sword_wave = game.combat.manual_cut(game, wave, 1.0, chain, float(wave.speed), float(row.windup))
	close_cut = game.combat.manual_cut(game, row, float(row.get("sweep_sign", 1.0)), chain, 0.0, float(row.windup), dash_strike)
	if targeted:
		close_cut.action_id = action_id
		close_cut.targeted = not dash_strike
		close_cut.target = target
		close_cut.compiled_root = compiled
	if sword_wave:
		# The projection extends this swing to distant foes. Each foe takes one hit.
		sword_wave.struck = close_cut.struck
	game.play_blade(row, chain, dash_strike)
	var haste := 1.0 if dash_strike else 1.0 + clampf(float(game.stat("attack_speed_multiplier_add")), 0.0, 0.5)
	swing_delay = maxf(float(row.windup) + float(row.duration), float(row.recovery) / haste)
	# Preserve the active swing when haste shortens recovery.
	dash_cancel_at = (swing_delay - float(row.windup) - float(row.duration)) * 0.5
	if targeted:
		swing_delay = float(row.period_sec) - cadence_overrun
	chain_window = float(tuning.combo_window_sec)
	if targeted:
		chain_window = maxf(chain_window, float(row.period_sec) + 0.1)
	attack_buffer = 0.0
	stationary_press_left = 0.0
	dash_attack_pending = false
	dash_strike_left = 0.0

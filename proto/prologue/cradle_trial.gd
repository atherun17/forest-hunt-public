extends Node3D
## Origin: foot of the pillar. The host owns input, camera and narrative pauses.
signal trial_finished
signal wedge_broken
signal power_cut_started
signal core_freed
signal power_cut_finished
signal partition_struck
signal contact(kind: StringName, world_direction: Vector3, stop_sec: float, kick_m: float)

enum Beat { OFF, READY, RUSH, BACK, RETURN, SET_ARM, WIND, SWEEP, PASSED, UNFOLD, SPIN, LAST_ARM, CUT, DARK }
const Machine := preload("res://prologue/cradle_machine.gd")
const Enemies := preload("res://enemies.gd")
const HOME := Vector3(-3.6, 0, 1.65)
const ARM_REACH := 2.95
const PRACTICE_HOMES: Array[Vector3] = [HOME, Vector3(-3.82, 0, -1.55), Vector3(-2.55, 0, 2.80)]
const PRACTICE_GOALS := [2, 3, 3]
const BODY_GAP := 1.40 # player .43 + scaled construct .87 + .10 clearance
const Field := preload("res://field_map.gd")
const ARM_TRIGGER := ARM_REACH + 0.22
const TURN := 1.16 # seconds from one reversal to the next
var art := Machine.new()
var hero: Node3D
var beat := Beat.OFF
var age := 0.0
var start := Vector3.ZERO
var end := Vector3.ZERO
var line := Vector3.RIGHT
var arm_aim := 0.0
var dodged := false
var last_hero := Vector3.ZERO
var armed := false
var pin_open := false
var tutorial_skill_only := false
var spin_age := 0.0
var spin_hold := 0.0
var reversal := 0
var bump_cooldown := 0.0
var fallen_angle := 0.0
var fall_start_angle := 0.0
var fallen_collision := Node3D.new()
var practice := false
var practice_index := 0
var practice_hits: Array[int] = [0, 0, 0]
var practice_evades := 0
var practice_received_hits := 0
var practice_sweeps := 0
var pending_push := Vector3.ZERO
var practice_hit := false
var practice_done := false
var charge_warning: MeshInstance3D
var constrain_actor: Callable



func _ready() -> void:
	add_child(art)
	art.carrier.position = HOME
	art.arms[0].add_child(fallen_collision)
	fallen_collision.hide()


func _enter(next: Beat) -> void:
	beat = next
	age = 0.0
	if practice:
		match next:
			Beat.READY: art.practice_motion(&"Rush")
			Beat.BACK, Beat.SET_ARM: art.practice_motion(&"Idle")
			Beat.RETURN:
				if not practice_hit:
					art.practice_motion(&"Walk")
			Beat.DARK: art.practice_motion(&"Off")


## Presentation anchors for the scene and VFX hosts; their visibility is not a hit test.
func fx_anchors() -> Dictionary:
	return {&"wedge":art.pin, &"cover":art.pin_cover, &"control_seam":art.control_seam, &"core":art.core}


func start_trial(actor: Node3D, full_practice := false) -> void:
	if beat != Beat.OFF:
		return
	hero = actor
	practice = full_practice
	if practice:
		art.carrier.position = HOME
		art.prepare_practice(PRACTICE_HOMES)
		_make_charge_warning()
	last_hero = to_local(hero.global_position)
	_prepare_rush(last_hero)


func _make_charge_warning() -> void:
	charge_warning = MeshInstance3D.new()
	charge_warning.mesh = Enemies._make_charge_decal()
	var paint := ShaderMaterial.new()
	paint.shader = Enemies.CHARGE_WARNING_SHADER
	paint.set_shader_parameter("paint", Enemies.CHARGE_WARNING_PAINT)
	paint.set_shader_parameter("sector", Vector2(0.0, Enemies.LANE_HALF_WIDTH))
	paint.set_shader_parameter("wolf_charge", true)
	paint.render_priority = 2
	charge_warning.material_override = paint
	charge_warning.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(charge_warning)
	charge_warning.hide()


func _home() -> Vector3:
	return PRACTICE_HOMES[practice_index] if practice else HOME


func _prepare_rush(p: Vector3) -> void:
	start = art.carrier.position
	line = (p - start).slide(Vector3.UP).normalized()
	if line.is_zero_approx():
		line = Vector3.RIGHT
	end = start + line * clampf(start.distance_to(p) + 1.15, 2.2, 6.9)
	art.carrier.rotation.y = atan2(line.x, line.z)
	dodged = false
	practice_hit = false
	_enter(Beat.READY)


# Sweep a horizontal circle, stopping at first contact. The body cannot be
# crossed by a dash, nor can a charging construct run through the player.
func _clip_circle(from: Vector3, to: Vector3, center: Vector3) -> Vector3:
	var offset := (from - center).slide(Vector3.UP)
	var move := (to - from).slide(Vector3.UP)
	var a := move.length_squared()
	if a < .000001:
		return to
	var b := offset.dot(move)
	var c := offset.length_squared() - BODY_GAP * BODY_GAP
	if c <= 0.0:
		if b >= 0.0:
			return to
		return from
	var disc := b * b - a * c
	if b >= 0.0 or disc < 0.0:
		return to
	var fraction := (-b - sqrt(disc)) / a
	if fraction < 0.0 or fraction >= 1.0:
		return to
	return from.lerp(to, maxf(0.0, fraction - .002 / sqrt(a)))


func clip_player(from: Vector3, to: Vector3) -> Vector3:
	if not practice or beat >= Beat.PASSED:
		return to
	var result := to
	for body in art.practice_actors:
		if body.visible:
			result = _clip_circle(from, result, body.global_position)
	return result


func _clip_carrier(from: Vector3, to: Vector3, p: Vector3) -> Vector3:
	if not practice:
		return to
	var limited := to
	limited.x = minf(limited.x, -1.72)
	var result := _clip_circle(from, limited, p)
	for body in art.practice_actors:
		if body != art.carrier and body.visible:
			result = _clip_circle(from, result, body.position)
	if constrain_actor.is_valid():
		result = to_local(constrain_actor.call(to_global(from), to_global(result), .56, false))
		result = _clip_circle(from, result, p)
		for body in art.practice_actors:
			if body != art.carrier and body.visible:
				result = _clip_circle(from, result, body.position)
	return result


# The sword-contact recoil must obey the same swept obstacle and actor
# limits as the charge. A direct position write could cross a parked rig.
func recoil_carrier(world_direction: Vector3, distance_m: float) -> void:
	var from := art.carrier.position
	var to := from + global_basis.inverse() * world_direction.slide(Vector3.UP).normalized() * distance_m
	if practice:
		art.carrier.position = _clip_carrier(from, to, to_local(hero.global_position))
	else:
		art.carrier.position = to


func _update_warning() -> void:
	if not is_instance_valid(charge_warning):
		return
	charge_warning.visible = beat == Beat.READY or beat == Beat.RUSH
	if charge_warning.visible:
		charge_warning.position = start + Vector3.UP * .065
		charge_warning.rotation.y = atan2(end.x-start.x,end.z-start.z)
		charge_warning.scale = Vector3(2.08, 1.0, start.distance_to(end))


func _near_lane(p: Vector3, reach: float) -> bool:
	return p.distance_to(Geometry3D.get_closest_point_to_segment(p, start, end)) < reach


# Forced movement obeys the same swept body clearance as walking and dashing.
# The host resolves wall footprints after the trial step.
func _push_destination(from: Vector3, displacement: Vector3) -> Vector3:
	return clip_player(from, from + displacement)


func _push(direction: Vector3, distance_m: float) -> void:
	if practice and beat in [Beat.RUSH, Beat.SWEEP]:
		practice_received_hits += 1
	var away := direction.slide(Vector3.UP).normalized()
	if practice:
		pending_push = global_basis * away * distance_m
	else:
		hero.global_position = _push_destination(hero.global_position, global_basis * away * distance_m)
	contact.emit(&"cushion", global_basis * away, 0.045, 0.037)


func step(dt: float, dash_active: bool) -> void:
	if hero == null or dt <= 0.0 or beat in [Beat.OFF, Beat.DARK]:
		return
	if not pending_push.is_zero_approx():
		hero.global_position = _push_destination(hero.global_position, pending_push)
		pending_push = Vector3.ZERO
	age += dt
	art.coast_dust(dt)
	bump_cooldown = maxf(0.0, bump_cooldown - dt)
	var p := to_local(hero.global_position).slide(Vector3.UP)
	var previous := art.carrier.position
	match beat:
		Beat.READY, Beat.RUSH:
			# A dash along the charge is not a sidestep; remember leaving its corridor.
			if dash_active and _near_lane(last_hero, 1.12) and not _near_lane(p, 1.04 if practice else 0.66):
				dodged = true
			if beat == Beat.READY:
				var load := smoothstep(0.05, 0.63, age)
				art.pad.rotation.x = lerpf(-0.60, 0.22, load)
				art.carrier.scale.y = 1.0 - 0.22 * load
				if age >= (0.82 + 0.16 * practice_index if practice else 0.82):
					_enter(Beat.RUSH)
			else:
				var rush_time := .54 + .12 * practice_index if practice else .54
				var desired := start.lerp(end, smoothstep(0.0, rush_time, age))
				art.carrier.position = _clip_carrier(previous, desired, p)
				art.carrier.scale.y = lerpf(0.78, 1.0, smoothstep(0.0, 0.15, age))
				if (practice and p.distance_to(art.carrier.position) <= BODY_GAP + .02) or (not dash_active and p.distance_to(art.carrier.position) < 0.74):
					_push(line, 0.65)
					_enter(Beat.RETURN)
				elif age >= rush_time:
					if practice and dodged:
						practice_evades += 1
					_enter(Beat.BACK if dodged else Beat.RETURN)
		Beat.BACK:
			# The chassis slews as it brakes. Present the rear quarter while
			# keeping the dodge lane and the rear-only hit test in charge.
			var rush_yaw := atan2(line.x,line.z)
			var side := 1.0 if line.cross(Field.CAMERA_OFFSET).y<0 else -1.0
			if not practice: art.carrier.rotation.y=rush_yaw+side*.78*smoothstep(0.0,.24,age)
			art.pad.rotation.x = lerpf(0.22, -0.37, smoothstep(0.0, 0.42, age))
			if age > 3.2:
				_enter(Beat.RETURN)
		Beat.RETURN:
			var home := _home()
			art.pad.scale.z = lerpf(.39,1.0,smoothstep(.0,.32,age)) if practice_hit else 1.0
			art.carrier.rotation.y = lerp_angle(art.carrier.rotation.y, atan2(home.x - previous.x, home.z - previous.z), minf(1, dt * 8))
			var advance := previous.move_toward(home, 3.6 * dt)
			art.carrier.position = _clip_carrier(previous, advance, p)
			if practice and art.carrier.position.distance_to(previous) < 3.6 * dt * .5:
				# Steer around a parked practice body instead of walking into it forever.
				var direction := (home - previous).normalized()
				var left := _clip_carrier(previous, previous + direction.rotated(Vector3.UP, 1.35) * 3.6 * dt, p)
				var right := _clip_carrier(previous, previous + direction.rotated(Vector3.UP, -1.35) * 3.6 * dt, p)
				art.carrier.position = left if left.distance_to(home) < right.distance_to(home) else right
			if art.carrier.position.distance_to(home) < .04 and age > .48:
				if practice and practice_hit and practice_hits[practice_index] >= PRACTICE_GOALS[practice_index]:
					art.pad.rotation.x = -1.12
					art.pad.scale.z = 1.0
					practice_index += 1
					if practice_index == PRACTICE_GOALS.size():
						art.finish_practice()
						practice_index = 0
						practice_done = true
						_enter(Beat.SET_ARM)
					else:
						art.select_practice(practice_index)
						_prepare_rush(p)
				else:
					_prepare_rush(p)
		Beat.SET_ARM, Beat.WIND, Beat.SWEEP:
			art.carrier.position = _clip_carrier(previous, previous.move_toward(HOME, 2.6 * dt), p)
			art.pad.scale.z = lerpf(0.39, 1.0, smoothstep(0.0, 0.32, age)) if beat == Beat.SET_ARM else 1.0
			_step_sweep(p, dash_active)
		Beat.UNFOLD:
			art.arms[0].rotation.y = lerp_angle(arm_aim, 0.0, smoothstep(0, 0.80, age))
			art.arms[1].rotation.y = art.arms[0].rotation.y + PI
			art.arms[1].rotation.x = lerpf(-1.30, 0.0, smoothstep(0.05, 0.61, age))
			art.pose_arms()
			art.shed_sleeves(age)
			art.set_power(1.0 - smoothstep(0.32, 0.74, age),
				1.0 - smoothstep(0.06, 0.27, age), 1.0 + 0.68 * smoothstep(0.27, 0.75, age))
			if age >= 0.86:
				_enter(Beat.SPIN)
		Beat.SPIN, Beat.LAST_ARM:
			_spin(dt, p, dash_active)
		Beat.CUT:
			var lift := clampf(age / 0.52, 0, 1)
			art.core.position = art.core_home + Vector3(0.56 * lift, sin(PI * lift) * 0.85 - 0.12 * lift, 0.42 * lift)
			art.core.rotation.z = -0.23 - 1.13 * lift
			art.arms[1].rotation.x = 0.23 * smoothstep(0.14, 0.42, age)
			art.courier_paint.albedo_color = Machine.COURIER_TINT.lerp(Color("575b62"),lift)
			art.set_power(0.0, 0.0, 1.68 * (1.0 - lift))
			if age >= 0.54:
				_enter(Beat.DARK)
				power_cut_finished.emit()
	art.pose_arms()
	art.advance_carrier(dt, previous.distance_to(art.carrier.position) / dt)
	_update_warning()
	last_hero = p


func _step_sweep(p: Vector3, dash_active: bool) -> void:
	var arm := art.arms[0]
	if beat == Beat.SET_ARM:
		if p.length() <= ARM_TRIGGER and age > 0.4:
			arm_aim = atan2(p.x, p.z)
			dodged = false
			_enter(Beat.WIND)
		return
	if beat == Beat.WIND:
		arm.rotation.y = arm_aim - 1.02
		arm.rotation.x = lerpf(-1.30, -0.06, smoothstep(0, 0.64, age))
		if age >= 0.34 and dash_active and last_hero.length() < ARM_REACH + 0.5 and (not practice or p.length() > ARM_REACH + .45):
			dodged = true
		if age >= 0.83:
			_enter(Beat.SWEEP)
		return
	arm.rotation.y = arm_aim + lerpf(-1.02, 1.02, smoothstep(0, 0.50, age))
	if dash_active and last_hero.length() <= ARM_REACH + 0.50 and (not practice or p.length() > ARM_REACH + .45):
		dodged = true
	if (not dash_active or practice) and _arm_touches(arm, p):
		_push(p, 0.68)
		arm.rotation.x = -1.30
		_enter(Beat.SET_ARM)
	elif age >= 0.54:
		if dodged:
			if practice:
				practice_sweeps += 1
			_enter(Beat.PASSED)
			trial_finished.emit()
		else:
			arm.rotation.x = -1.30
			_enter(Beat.SET_ARM)


func _arm_touches(arm: Node3D, p: Vector3) -> bool:
	var ray := Vector3(sin(arm.rotation.y), 0, cos(arm.rotation.y))
	return p.distance_to(Geometry3D.get_closest_point_to_segment(p, ray * 0.65, ray * (ARM_REACH - 0.22))) < 0.45


func start_overload() -> void:
	if beat == Beat.PASSED:
		art.arms[0].rotation.x = 0.0
		arm_aim = art.arms[0].rotation.y
		art.arms[1].rotation.y = arm_aim + PI
		_enter(Beat.UNFOLD)


func _spin(dt: float, p: Vector3, dash_active: bool) -> void:
	# The first skill lesson holds each exposed reversal long enough to react.
	if tutorial_skill_only and beat==Beat.SPIN and spin_hold>0.0:
		spin_hold=maxf(0.0,spin_hold-dt)
	else:
		var next_age:=spin_age+dt
		if tutorial_skill_only and beat==Beat.SPIN and floori(next_age/TURN)>floori(spin_age/TURN):
			spin_age=(floori(spin_age/TURN)+1)*TURN+0.0001
			spin_hold=0.5
		else: spin_age=next_age
	var phase := spin_age / TURN
	var angle := (1.0 - cos(phase * PI)) * PI * 0.5
	var opening := smoothstep(0.78, 0.96, absf(cos(phase * PI)))
	art.arms[1].rotation.y = angle + PI
	if beat == Beat.SPIN:
		art.arms[0].rotation.y = angle
		var exposure := opening if spin_age > TURN * 0.5 else 0.0
		art.expose_pin(exposure, spin_age)
		pin_open = exposure >= 0.85
		# The first pass belongs to the scripted flinch, never to a damage check.
		if spin_age > 1.8 and bump_cooldown == 0 and not dash_active and (_arm_touches(art.arms[0], p) or _arm_touches(art.arms[1], p)):
			_push(p, 0.40)
			bump_cooldown = 0.66
	else:
		var fall := smoothstep(0.05, 0.38, age)
		art.arm_fall = fall
		var direction := lerp_angle(fall_start_angle,fallen_angle,fall)
		var away := Vector3(sin(direction), 0, cos(direction))
		art.arms[0].position = Vector3.UP * lerpf(0.72, 0.21, fall) + away * 0.68 * fall
		art.arms[0].rotation.x = 0.085 * fall
		art.arms[0].rotation.y = direction
		art.core.rotation.z = -0.23 + sin(age * 35.0) * 0.075
	if floori(phase) != reversal:
		reversal = floori(phase)
		if beat == Beat.SPIN or reversal % 2 == 0:
			partition_struck.emit()


## Call on the author's “멈춰!” beat; dialogue timing need not match the spin clock.
func protect_flinch(seconds := 0.65) -> void:
	bump_cooldown = maxf(bump_cooldown, seconds)


func enable_core_strike() -> void:
	if beat == Beat.LAST_ARM:
		armed = true


## Sample on the button-down edge, not on release of an automatic or buffered swing.
func core_press_allowed() -> bool:
	return beat == Beat.LAST_ARM and armed and (art.core.global_position - hero.global_position).slide(Vector3.UP).length() <= 1.70


func _within_cut(target: Vector3, facing: Vector3, reach := 1.70) -> bool:
	var offset := (target - hero.global_position).slide(Vector3.UP)
	return offset.length() <= reach and (offset.length() < 0.16 or offset.normalized().dot(facing.slide(Vector3.UP).normalized()) >= 0.61)


# Prefer the closest fall direction whose resting spar is clear of the
# striker and the crystal. Turn while dropping, rather than snapping.
func _clear_fall_angle(start_angle: float, person: Vector3) -> float:
	for step in range(0,17):
		for side: float in [1.0,-1.0]:
			var angle := start_angle+side*step*PI/16.0
			var ray := Vector3(sin(angle),0,cos(angle))
			var a := ray*.70
			var b := ray*3.65
			if person.distance_to(Geometry3D.get_closest_point_to_segment(person,a,b))<.92: continue
			if art.core_home.slide(Vector3.UP).distance_to(Geometry3D.get_closest_point_to_segment(art.core_home.slide(Vector3.UP),a,b))<.65: continue
			if b.x>3.45 or b.z< -2.75 or b.z>3.35: continue
			return angle
	return start_angle+PI


## Only the contact marker of a manually requested basic sword swing calls this.
## The props are not combat roster members and have no auto/skill target IDs.
func manual_strike(facing: Vector3, pressed_at_core := false) -> bool:
	if beat == Beat.BACK:
		var from_back := (to_local(hero.global_position) - art.carrier.position).slide(Vector3.UP).normalized()
		var hit_point := art.carrier.global_position if practice else art.pad.global_position
		if from_back.dot(line) > 0.25 or not _within_cut(hit_point, facing, BODY_GAP + .45 if practice else 1.70):
			return false
		art.pad.scale.z = 0.39
		art.pad_hit()
		if practice:
			practice_hits[practice_index] += 1
			practice_hit = true
			_enter(Beat.RETURN)
		else:
			_enter(Beat.SET_ARM)
		contact.emit(&"pad", facing, 0.050, 0.055)
	elif beat == Beat.SPIN and not tutorial_skill_only and pin_open and _within_cut(art.pin.global_position, facing):
		_break_pin(facing)
	elif beat == Beat.LAST_ARM and pressed_at_core and armed and _within_cut(art.core.global_position, facing):
		_enter(Beat.CUT)
		core_freed.emit()
		power_cut_started.emit()
		contact.emit(&"core", facing, 0.10, 0.13)
	else:
		return false
	return true

## The campaign's first technique uses the real card's directional contact geometry.
func crosscut_strike(facing: Vector3, delivery: Dictionary) -> bool:
	if beat != Beat.SPIN or not pin_open: return false
	var offset := (art.pin.global_position-hero.global_position).slide(Vector3.UP)
	if offset.length()>float(delivery.radius): return false
	if offset.length()>.16 and offset.normalized().dot(facing.slide(Vector3.UP).normalized())<cos(deg_to_rad(float(delivery.angle)*.5)): return false
	_break_pin(facing)
	return true


func _break_pin(facing: Vector3) -> void:
	fall_start_angle = art.arms[0].rotation.y
	fallen_angle = _clear_fall_angle(fall_start_angle,to_local(hero.global_position).slide(Vector3.UP))
	pin_open = false
	art.break_pin()
	_enter(Beat.LAST_ARM)
	contact.emit(&"pin", facing, 0.065, 0.095)
	wedge_broken.emit()

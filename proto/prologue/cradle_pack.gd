extends Node3D
## Origin on the path, +Z towards Lina's rock. No kills, loot, XP or run enemies.
signal lina_pinned
signal pack_fled
signal contact(kind: StringName, world_direction: Vector3, stop_sec: float, kick_m: float)

const Enemies := preload("res://enemies.gd")
const Crowd := preload("res://crowd_renderer.gd")
const Motion := preload("res://art/companion_motion.gd")
const Dagger := preload("res://assets/models/valen-sword.glb")
const ROCK := Vector3(0.7, 0, 1.65)
const EDGE := Vector3(-4.3, 0, -3.6)
const FRONT := Vector3(-2.4, 0, -1.0)
const FLANK := Vector3(2.5, 0, -1.45)
enum Beat { OFF, LEAD, FLANK_HIT, CIRCLE, WARN, CHARGE, RECOVER, BLOCK, RUN, CLEAR }

var beat := Beat.OFF
var age := 0.0
var hero: Node3D
var lina: Node3D
var motion: Motion
var knife: Node3D
var hand: BoneAttachment3D
var crowd: Crowd
var dogs: Array[Node3D] = []
var fx: Array[Crowd.Fx] = []
var dog_players: Array[AnimationPlayer] = []
var decal: MeshInstance3D
var start := Vector3.ZERO
var end := Vector3.ZERO
var direction := Vector3.RIGHT
var passed := false
var in_lane := false
var blocked_at := Vector3.ZERO
var guarding := false
var hits := 0
var roll_side := 1.0
var rise_from := Vector2.ZERO # height and bank at the start of the retreat
var last_p := Vector3.ZERO
var knife_from := Vector3.ZERO
var lina_from := Vector3.ZERO


func _enter(next: Beat) -> void:
	beat = next
	age = 0.0


func start_pack(actor: Node3D, partner: Node3D) -> void:
	if beat != Beat.OFF:
		return
	hero = actor
	lina = partner
	motion = Motion.mount(lina, "lina")
	motion.set_physics_process(false)
	lina.global_position = to_global(Vector3(-0.35, 0, 0.8))
	lina_from = to_local(lina.global_position)
	var rig := lina.find_child("Skeleton3D", true, false) as Skeleton3D
	hand = BoneAttachment3D.new()
	hand.bone_name = &"hand_r"
	rig.add_child(hand)
	knife = Dagger.instantiate() as Node3D
	hand.add_child(knife)
	knife.scale = Vector3(0.80, 0.57, 0.75)
	knife.rotation.x = 1.20
	crowd = Crowd.new()
	add_child(crowd)
	for pos: Vector3 in [FRONT, FLANK]:
		var dog := Node3D.new()
		var body := Enemies.Creatures.figure("briar_wolf")
		Enemies.ToonKit.enemy_figure(body, "briar_wolf", Enemies.AssetSlots.slot("briar_wolf").gait)
		dog.add_child(body)
		add_child(dog)
		var player := body.find_child("AnimationPlayer", true, false) as AnimationPlayer
		dog_players.append(player)
		if player:
			player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
			for clip in [&"idle", &"walk", &"run"]:
				player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
			player.play(&"idle")
			player.advance(0.0)
		dog.position = pos
		dogs.append(dog)
		var gait := Crowd.Fx.new()
		fx.append(gait)
		crowd.track(body, gait)
		dog.rotation.y = _angle(lina_from - pos)
	decal = MeshInstance3D.new()
	decal.mesh = Enemies._make_charge_decal()
	var paint := ShaderMaterial.new()
	paint.shader = Enemies.CHARGE_WARNING_SHADER
	paint.set_shader_parameter("paint", Enemies.CHARGE_WARNING_PAINT)
	paint.set_shader_parameter("sector", Vector2(0.0, Enemies.LANE_HALF_WIDTH))
	paint.set_shader_parameter("wolf_charge", true)
	paint.render_priority = 2
	decal.material_override = paint
	decal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(decal)
	decal.hide()
	lina.global_rotation.y = global_rotation.y + _angle(FRONT - lina_from)
	last_p = to_local(hero.global_position)
	_enter(Beat.LEAD)


func _angle(v: Vector3) -> float:
	return atan2(v.x, v.z)


func _move_lina(pos: Vector3, dt: float) -> void:
	motion.set_move_speed(pos.distance_to(to_local(lina.global_position)) / dt)
	lina.global_position = to_global(pos)


func _warn(p: Vector3) -> void:
	start = dogs[0].position
	direction = (p - start).slide(Vector3.UP).normalized()
	if direction.is_zero_approx():
		direction = Vector3.BACK
	end = start + direction * clampf(start.distance_to(p) + 0.85, 2.3, 5.1)
	dogs[0].rotation.y = _angle(direction)
	decal.rotation.y = dogs[0].rotation.y
	decal.position = start + Vector3.UP * 0.065
	decal.scale = Vector3(1.75, 1.0, start.distance_to(end))
	decal.show()
	fx[0].brace = 1.0
	dogs[0].scale.y = 0.90
	passed = false
	in_lane = false
	_enter(Beat.WARN)


func step(dt: float, dash_active: bool) -> void:
	if beat in [Beat.OFF, Beat.CLEAR] or dt <= 0:
		return
	age += dt
	var p := to_local(hero.global_position).slide(Vector3.UP)
	var before := [dogs[0].position, dogs[1].position]
	match beat:
		Beat.LEAD:
			var lunge := smoothstep(0.18, 0.70, age)
			_move_lina(lina_from.lerp(FRONT + Vector3(0.38, 0, 0.65), lunge), dt)
			if age >= 0.41 and age - dt < 0.41:
				motion.play_attack(0.68)
			dogs[0].position = FRONT.lerp(FRONT + Vector3(-1.05, 0, -0.72), smoothstep(0.66, 1.03, age))
			var beside := to_local(lina.global_position) + Vector3.RIGHT * 0.43
			dogs[1].position = FLANK.lerp(beside, smoothstep(0.85, 1.31, age))
			if age >= 1.31:
				lina_from = to_local(lina.global_position)
				knife.reparent(self, true)
				knife_from = knife.position
				motion.play_hit()
				_enter(Beat.FLANK_HIT)
				contact.emit(&"knife", global_basis * Vector3.RIGHT, 0.060, 0.066)
		Beat.FLANK_HIT:
			var t := smoothstep(0, 0.53, age)
			_move_lina(lina_from.lerp(ROCK, t), dt)
			# The second dog stays on Lina's side of the path, clear of the duel.
			var watch := ROCK.lerp(FLANK, 0.46) + Vector3.RIGHT * 0.52
			dogs[1].position = (lina_from + Vector3.RIGHT * 0.43).lerp(watch, t)
			knife.position = knife_from.lerp(ROCK + Vector3(1.1, 0.08, 0), t) + Vector3.UP * sin(t * PI) * 0.70
			knife.rotation.z = lerpf(0, 1.61, t)
			if age >= 0.62:
				_enter(Beat.CIRCLE)
				lina_pinned.emit()
		Beat.CIRCLE:
			var approach := ROCK + (FRONT - ROCK).normalized() * 2.9
			dogs[0].position = dogs[0].position.move_toward(approach, 2.0 * dt)
			var guard_line := (dogs[0].position-ROCK).normalized()
			if age >= 0.33 and p.distance_to(dogs[0].position) <= 4.3 and p.distance_to(ROCK) <= 3.45 and (p-ROCK).dot(guard_line) > 0.62:
				_warn(p)
		Beat.WARN, Beat.CHARGE:
			if beat == Beat.WARN:
				var load := smoothstep(0, 0.53, age)
				dogs[0].rotation.x = 0.17 * load
				dogs[0].scale.y = 0.90 - 0.15 * load
			var prev_gap := last_p.distance_to(Geometry3D.get_closest_point_to_segment(last_p, start, end))
			var gap := p.distance_to(Geometry3D.get_closest_point_to_segment(p, start, end))
			if dash_active and prev_gap < 0.75:
				in_lane = true
			if dash_active and in_lane and gap > 0.75:
				passed = true
			if beat == Beat.WARN and age >= 0.82:
				decal.hide()
				fx[0].brace = 0.0
				dogs[0].scale.y = 1.0
				dogs[0].rotation.x = 0.0
				_enter(Beat.CHARGE)
			elif beat == Beat.CHARGE:
				dogs[0].position = start.move_toward(end, age * 9.6)
				if not dash_active and dogs[0].position.distance_to(p) < 0.68:
					hero.global_position += global_basis * direction * 0.62
					passed = false
					_enter(Beat.RECOVER)
					contact.emit(&"rush", global_basis * direction, 0.05, 0.05)
				elif dogs[0].position.is_equal_approx(end):
					_enter(Beat.RECOVER)
		Beat.RECOVER:
			if age >= (2.1 if passed else 0.68):
				_enter(Beat.CIRCLE)
		Beat.BLOCK:
			var t := clampf(age / 0.42, 0, 1)
			var bank := lerpf(0.30, 1.68, smoothstep(0.0, 0.68, t)) - 1.42*smoothstep(0.70, 1.25, age)
			dogs[0].position = start + direction * smoothstep(0, 1, t) * 1.04 + Vector3.UP * (sin(t*PI) * 0.24 + sin(bank)*0.19)
			dogs[0].rotation.z = -roll_side * bank
			var flank := dogs[1]
			var to_lina := ROCK - flank.position
			flank.rotation.y = _angle(to_lina)
			var along := (p - flank.position).dot(to_lina.normalized())
			var dist := p.distance_to(Geometry3D.get_closest_point_to_segment(p, flank.position, ROCK))
			# Catch the lane on Lina's side, then allow one step towards the dog.
			if dist < 0.85 and along > (-0.35 if guarding else 0.65) and along < to_lina.length() - 0.15:
				if not guarding:
					guarding = true
					blocked_at = p
				elif (p - blocked_at).dot(-to_lina.normalized()) > 0.46 and age >= 0.58:
					rise_from = Vector2(dogs[0].position.y, dogs[0].rotation.z)
					_enter(Beat.RUN)
			else:
				guarding = false
				var lunge := smoothstep(0.2, 0.95, sin(age*2.4))
				var orbit := ROCK + (FLANK - ROCK).normalized().rotated(Vector3.UP, sin(age * 1.5) * 0.50) * (2.65 - 1.50*lunge)
				flank.position = flank.position.move_toward(orbit, 1.70 * dt)
		Beat.RUN:
			for i in 2:
				var dog := dogs[i]
				if i == 0:
					var stand := smoothstep(0, 0.28, age)
					dog.rotation.z = lerpf(rise_from.y, 0.0, stand)
					dog.position.y = lerpf(rise_from.x, 0.0, stand)
				if age < 0.29 + 0.24 * i:
					continue
				var exit := EDGE + Vector3(-1.15 * i, 0, -0.43 * i)
				dog.position = dog.position.move_toward(exit, 5.8 * dt)
				if dog.position.is_equal_approx(exit):
					dog.hide()
			if not dogs[0].visible and not dogs[1].visible:
				_enter(Beat.CLEAR)
				pack_fled.emit()
	for i in 2:
		var travel: Vector3 = dogs[i].position - before[i]
		fx[i].amp = minf(1.0, travel.length() / dt / 3.0)
		fx[i].phase = fmod(fx[i].phase + travel.length() * TAU / 1.2, TAU)
		_step_dog_pose(i, travel.length() / dt, dt)
		if travel.length_squared() > 0.000001 and not (i == 0 and beat == Beat.BLOCK):
			dogs[i].rotation.y = _angle(travel)
	motion.step(dt)
	crowd.refresh()
	last_p = p


func manual_strike(facing: Vector3) -> bool:
	if beat != Beat.RECOVER or not passed:
		return false
	var offset := (dogs[0].global_position - hero.global_position).slide(Vector3.UP)
	if offset.length() > 1.70 or facing.normalized().dot(offset.normalized()) < 0.61:
		return false
	hits += 1
	start = dogs[0].position
	var side := dogs[0].basis.x.normalized()
	var push := (global_basis.inverse() * facing).slide(Vector3.UP).normalized()
	roll_side = 1.0 if push.dot(side) >= 0 else -1.0
	direction = (side*roll_side + push*0.30).normalized()
	dogs[0].rotation.z = -roll_side * 0.30
	_enter(Beat.BLOCK)
	contact.emit(&"wolf", facing, 0.083, 0.094)
	return true

# The donor's native clips drive the painted skin; the encounter owns all
# displacement, warning duration, collisions and roll timing as before.
func _step_dog_pose(index: int, speed: float, dt: float) -> void:
	var player := dog_players[index]
	if not player:
		return
	if index == 0 and beat in [Beat.WARN, Beat.CHARGE]:
		if player.current_animation != &"attack":
			player.play(&"attack")
		var length := player.get_animation(&"attack").length
		var clip_time := clampf(age / .82, 0.0, 1.0) * length * .55 if beat == Beat.WARN else length * (.55 + .45 * clampf(age / .46, 0.0, 1.0))
		player.seek(clip_time, true)
		return
	var clip := &"run" if speed > 3.3 else (&"walk" if speed > .15 else &"idle")
	if index == 0 and beat == Beat.BLOCK:
		clip = &"idle"
	if player.current_animation != clip:
		player.play(clip, .08)
	player.advance(dt * clampf(speed / 2.2, .65, 1.65) if clip == &"walk" or clip == &"run" else dt)

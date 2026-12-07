extends Node3D
## TUT-PLAY-5: the gate encounter borrows the tutorial's equipped runner.
## It never awards a card or artifact and never advances the runner's clock.
class GateTransition extends CanvasLayer:
	func reveal_after_scene_change() -> void:
		await get_tree().scene_changed
		get_tree().remove_meta(&"gate_transition")
		var cover := get_child(0) as ColorRect
		var tween := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		tween.tween_property(cover, "color:a", 0.0, 1.0)
		tween.tween_callback(queue_free)

const Raid := preload("res://prologue/gate_raid.gd")
const Runner := preload("res://mb/effect_runner.gd")
const Enemies := preload("res://enemies.gd")
const Crowd := preload("res://crowd_renderer.gd")
const Streak := preload("res://art/combat_library/cut_streak.gd")
const CENTER := Vector2(45.8, -3.9)
const WOLF_RADIUS := 0.83
const HERO_GAP := 1.29
const WOLF_GAP := 1.68
const ATTACK_RANGE := 2.0
const ATTACK_DOT := .72
const ATTACK_HALF_ANGLE := 0.7669940079 # acos(ATTACK_DOT)
var raid := Raid.new()
var host
var battle: Runner
var hero_id := 1
var active := false
var transition_age := -1.0
var transition_cover: ColorRect
const LINE_SECONDS := 2.0
const WALK_SECONDS := 2.0
const FADE_SECONDS := 1.0
var dogs := {}
var deliveries := {}
var crowd := Crowd.new()
var previous_filter := Callable()
var warning_mesh: ArrayMesh

func _ready() -> void:
	add_child(crowd)
	warning_mesh = _make_warning_sector()
	raid.spawned.connect(_spawn)
	raid.defeated.connect(_defeat)
	raid.completed.connect(_finish)
	raid.wave_started.connect(_wave_started)

## #834 provides the existing runner; #837 must equip the real reward.
## Older practice entrances without a growth object keep their original exit.
func try_start(cradle) -> bool:
	for property in cradle.get_property_list():
		if property.name == "growth":
			var growth = cradle.get("growth")
			if growth != null:
				return begin(cradle, growth.runner, growth.HERO)
	return false

func begin(cradle, shared: Runner, actor_id: int) -> bool:
	if active or shared == null or not shared.actors.has(actor_id) or float(shared.actors[actor_id].hp) <= 0.0:
		return false
	host = cradle
	battle = shared
	hero_id = actor_id
	battle.move_actor(hero_id, _plane(host.hero.position))
	if not raid.start(battle, hero_id, CENTER, _fit_spawn) and raid.phase != Raid.Phase.BLOCKED:
		battle = null
		return false
	active = true
	battle.core.after_damage.connect(_hit)
	battle.spatial.action_delivery_moved.connect(_delivery)
	battle.spatial.action_delivery_ended.connect(_end_delivery)
	host.manual_strike.connect(_strike)
	previous_filter = battle.motion_filter
	battle.motion_filter = _fit_motion
	return true

func _world(at: Vector2) -> Vector3:
	return Vector3(at.x, host.stage.ground(at.x), at.y)

static func _plane(at: Vector3) -> Vector2:
	return Vector2(at.x, at.z)

func _fit_spawn(wanted: Vector2, radius: float) -> Variant:
	for offset in [Vector2.ZERO, Vector2(-1.1, 0), Vector2(0, 1.1), Vector2(-1.1, 1.1), Vector2(0, -1.1)]:
		var p: Vector2 = wanted + offset
		var min_z := -3.30 - maxf(p.x - 33.0, 0.0) * .30
		if p.x < 42.0 or p.x > 49.0 or p.y < min_z + radius or p.y > 3.45 - radius:
			continue
		if p.distance_to(_plane(host.hero.position)) < Raid.MIN_GAP:
			continue
		if host.stage.lina.visible and p.distance_to(_plane(host.stage.lina.position)) < Raid.MIN_GAP:
			continue
		if host.stage.walls.overlaps(_world(p), radius).is_empty():
			return p
	return null

func _spawn(id: int, at: Vector2) -> void:
	var figure := Enemies.Creatures.figure("briar_wolf")
	Enemies.ToonKit.enemy_figure(figure, "briar_wolf", Enemies.AssetSlots.slot("briar_wolf").gait)
	Enemies.ToonKit.nature_figure(figure, 2)
	add_child(figure)
	figure.position = _world(at)
	var gait := Crowd.Fx.new()
	crowd.track(figure, gait)
	var decal := MeshInstance3D.new()
	decal.mesh = warning_mesh
	var paint := ShaderMaterial.new()
	paint.shader = Enemies.CHARGE_WARNING_SHADER
	paint.set_shader_parameter("paint", Enemies.CHARGE_WARNING_PAINT)
	paint.set_shader_parameter("sector", Vector2(ATTACK_HALF_ANGLE, 0.0))
	paint.set_shader_parameter("sector_radius_m", ATTACK_RANGE)
	paint.set_shader_parameter("rim_min_m", .25)
	paint.set_shader_parameter("ink", Color("842921"))
	paint.set_shader_parameter("edge", Color("ffc17e"))
	paint.set_shader_parameter("gate_contrast", true)
	paint.render_priority = 2
	decal.material_override = paint
	decal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(decal)
	decal.hide()
	dogs[id] = {"figure": figure, "gait": gait, "warning": decal, "wind": -1.0,
		"cooldown": .5, "stagger": 0.0, "aim": Vector2.ZERO}

func _defeat(id: int) -> void:
	if not dogs.has(id):
		return
	var row: Dictionary = dogs[id]
	row.warning.queue_free()
	var figure: Node3D = row.figure
	var fall := figure.create_tween()
	fall.tween_property(figure, "rotation:z", 1.34, .26)
	fall.tween_interval(.28)
	fall.tween_callback(figure.queue_free)
	dogs.erase(id)

func _hit(event: Dictionary) -> void:
	var id: int = event.target_id
	if not dogs.has(id) or float(event.get("actual", 0.0)) <= 0:
		return
	var row: Dictionary = dogs[id]
	row.gait.flash = 1.0
	row.stagger = .21
	row.wind = -1.0
	row.cooldown = .45
	row.warning.hide()
	var direction := _plane(host.facing)
	Streak.impact(host, row.figure.position, direction, not event.get("basic", false))
	host.audio.play_event("hit.briar_wolf")
	host.stop = maxf(host.stop, .065)
	host.rig.impact(host.facing, .06, .20)

func _strike(at: Vector3, direction: Vector3) -> void:
	if not active or raid.phase != Raid.Phase.FIGHT:
		return
	# The manual sword's existing contact frame drives D06 basic, including
	# its equipped artifact deliveries. A raw basic_attack would omit them.
	var blade: Dictionary = host.blade.strikes[0]
	battle.move_actor(hero_id, _plane(at))
	var root := battle.actions.begin(hero_id, "basic", {"direction": _plane(direction)}, true,
		{"radius": blade.radius, "angle": blade.arc_deg, "knockback": blade.knockback})
	if root > 0:
		battle.actions.release(hero_id, root)

func aim() -> Vector3:
	var at: Vector3 = host.hero.position
	var best := at
	var distance := INF
	for row: Dictionary in dogs.values():
		var point: Vector3 = row.figure.position
		var d := _plane(point).distance_squared_to(_plane(at))
		if d < distance:
			best = point
			distance = d
	return best

## Only the scene moves the models. The shared growth step advances the
## actual runner; this synchronizes actors and observes real deaths.
func step(delta: float, hero_before: Vector3, partner_before := Vector3.INF) -> void:
	if not active:
		return
	host.hero.position = _avoid_hero(hero_before, host.hero.position)
	if host.stage.lina.visible and partner_before.is_finite():
		host.stage.lina.position = _avoid_hero(partner_before, host.stage.lina.position)
	battle.move_actor(hero_id, _plane(host.hero.position))
	for id: int in dogs.keys():
		if not battle.actors.has(id) or float(battle.actors[id].hp) <= 0:
			continue
		_step_dog(id, delta)
	raid.step(delta)
	if transition_age >= 0.0:
		var before := transition_age
		transition_age += delta
		if before < LINE_SECONDS and transition_age >= LINE_SECONDS:
			host.presentation.set_controls(false)
		if transition_age >= LINE_SECONDS + WALK_SECONDS:
			if transition_cover == null:
				_make_transition_cover()
			transition_cover.color.a = clampf((transition_age - LINE_SECONDS - WALK_SECONDS) / FADE_SECONDS, 0.0, 1.0)
		if transition_age >= LINE_SECONDS + WALK_SECONDS + FADE_SECONDS:
			active = false
			_disconnect()
			host.cue.emit("brent")
			host.finish_encounter("brent")
			return
	if raid.phase == Raid.Phase.BLOCKED:
		raid.retry_spawn()

func _step_dog(id: int, delta: float) -> void:
	var row: Dictionary = dogs[id]
	var figure: Node3D = row.figure
	var gait: Crowd.Fx = row.gait
	var here := _plane(figure.position)
	var goal := _plane(host.hero.position)
	var distance := here.distance_to(goal)
	var direction := here.direction_to(goal)
	gait.flash = move_toward(gait.flash, 0.0, delta * 6.0)
	row.stagger = maxf(0.0, row.stagger - delta)
	row.cooldown = maxf(0.0, row.cooldown - delta)
	gait.amp = 0.0
	gait.brace = 0.0
	if row.stagger > 0.0:
		gait.brace = row.stagger / .21
	elif row.wind >= 0.0:
		row.wind -= delta
		gait.brace = 0.9
		if row.wind <= 0.0:
			row.warning.hide()
			row.cooldown = 1.1
			row.wind = -1.0
			var offset := goal - here
			# The warning can be escaped; a hit costs health, so the boss's
			# equipped regeneration remains useful throughout the fight.
			if offset.length() <= ATTACK_RANGE and offset.normalized().dot(row.aim) > ATTACK_DOT and host.dash_left <= 0:
				host.chief.player_hp = maxf(1.0, host.chief.player_hp - 8.0)
				host.hp = host.chief.player_hp
				host._contact(&"rush", Vector3(row.aim.x, 0, row.aim.y), .055, .075)
				var next: Vector3 = host.hero.position + Vector3(row.aim.x, 0, row.aim.y) * .48
				host.hero.position = host.stage.wall_move(host.hero.position, _avoid_hero(host.hero.position, next), .43)
				battle.move_actor(hero_id, _plane(host.hero.position))
	elif distance <= 1.85 and row.cooldown <= 0.0:
		row.aim = direction
		row.wind = float(Raid.WOLF.dash_telegraph_sec)
		figure.rotation.y = atan2(direction.x, direction.y)
		row.warning.transform = _warning_transform(here, direction)
		row.warning.show()
	elif distance > HERO_GAP + .08:
		figure.rotation.y = atan2(direction.x, direction.y)
		var requested := here + direction * minf(distance - HERO_GAP, float(Raid.WOLF.move_speed_mps) * delta)
		for other: int in dogs:
			if other == id:
				continue
			var occupied := _plane(dogs[other].figure.position)
			if requested.distance_to(occupied) < WOLF_GAP:
				var away := occupied.direction_to(requested)
				requested = occupied + (away if not away.is_zero_approx() else Vector2.RIGHT) * WOLF_GAP
		if host.stage.lina.visible:
			var partner := _plane(host.stage.lina.position)
			if requested.distance_to(partner) < HERO_GAP:
				requested = partner + partner.direction_to(requested) * HERO_GAP
		if requested.distance_to(goal) < HERO_GAP:
			requested = goal + goal.direction_to(requested) * HERO_GAP
		figure.position = host.stage.wall_move(figure.position, _world(requested), WOLF_RADIUS)
		gait.amp = .63
		gait.phase += delta * 13.0
	battle.move_actor(id, _plane(figure.position))

# The telegraph is the actual contact cone, projected onto the sloping
# ground. A yawed flat decal otherwise clips into the uphill side.
static func _make_warning_sector() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 32:
		var a := lerpf(-ATTACK_HALF_ANGLE, ATTACK_HALF_ANGLE, float(i) / 32.0)
		var b := lerpf(-ATTACK_HALF_ANGLE, ATTACK_HALF_ANGLE, float(i + 1) / 32.0)
		for p: Vector3 in [Vector3.ZERO, Vector3(sin(a), 0, cos(a)), Vector3(sin(b), 0, cos(b))]:
			surface.set_uv(Vector2(p.x * .5 + .5, p.z))
			surface.add_vertex(p)
	return surface.commit()


func _warning_transform(at: Vector2, direction: Vector2) -> Transform3D:
	var right := Vector2(direction.y, -direction.x) * ATTACK_RANGE
	var forward := direction * ATTACK_RANGE
	var height: float = host.stage.ground(at.x)
	var x := Vector3(right.x, host.stage.ground(at.x + right.x) - height, right.y)
	var z := Vector3(forward.x, host.stage.ground(at.x + forward.x) - height, forward.y)
	return Transform3D(Basis(x, Vector3.UP, z), _world(at) + Vector3.UP * .055)


func _avoid_hero(from: Vector3, requested: Vector3) -> Vector3:
	var origin := _plane(from)
	var finish := _plane(requested)
	finish.x = clampf(finish.x, -8.4, 50.0)
	finish.y = clampf(finish.y, -3.30 - maxf(finish.x - 33.0, 0.0) * .30, 3.45)
	var drive := finish - origin
	if drive.length_squared() < .000001:
		return requested
	var limit := 1.0
	for row: Dictionary in dogs.values():
		var center := _plane(row.figure.position)
		var t := Geometry2D.segment_intersects_circle(origin, finish, center, HERO_GAP)
		if t >= 0.0 and origin.distance_to(center) >= HERO_GAP - .01:
			limit = minf(limit, maxf(0.0, t - .002))
		elif finish.distance_to(center) < HERO_GAP and finish.distance_to(center) < origin.distance_to(center):
			limit = 0.0
	return host.stage.wall_move(from, _world(origin + drive * limit), .43)

func _fit_motion(id: int, from: Vector2, requested: Vector2, bypass: bool) -> Vector2:
	if id != hero_id:
		return previous_filter.call(id, from, requested, bypass) if previous_filter.is_valid() else requested
	var result := requested
	result.x = clampf(result.x, 40.0, 50.0)
	result.y = clampf(result.y, -3.30 - maxf(result.x - 33.0, 0.0) * .30, 3.45)
	host.hero.position = _avoid_hero(_world(from), _world(result))
	return _plane(host.hero.position)

func _delivery(id: int, _kind: String, at: Vector2, radius: float) -> void:
	if not active:
		return
	var info := battle.spatial.presentation(id)
	if info.get("action_kind") != "wave":
		return
	if not deliveries.has(id):
		var mesh := Streak.arc()
		add_child(mesh)
		deliveries[id] = mesh
	var brush: MeshInstance3D = deliveries[id]
	var direction: Vector2 = info.get("direction", Vector2.RIGHT)
	brush.position = _world(at) + Vector3.UP * .80
	brush.rotation.y = atan2(direction.x, direction.y)
	var diameter := clampf(radius * 3.0, 1.35, 2.55)
	brush.scale = Vector3(diameter, 1.0, diameter)

func _end_delivery(id: int) -> void:
	if deliveries.has(id):
		deliveries[id].queue_free()
		deliveries.erase(id)

func _wave_started(number: int) -> void:
	var speaker := "리나" if number == 1 else "어머니"
	var line := "문 앞에도 들개예요!" if number == 1 else "예준아, 옆에도 온다!"
	host.presentation.show_line(speaker, line, false)
	host.cradle_audio.dialogue(speaker, line, 2.5)

func _finish() -> void:
	host.presentation.show_line("리나", "이제 들어가요.", false)
	host.cradle_audio.dialogue("리나", "이제 들어가요.", 2.0)
	# Finish the spoken line, then walk into the gate without player input.
	host.presentation.walking = false
	host.queued.clear()
	transition_age = 0.0

func walking_to_gate() -> bool:
	return transition_age >= LINE_SECONDS and transition_age < LINE_SECONDS + WALK_SECONDS

func _make_transition_cover() -> void:
	var layer := GateTransition.new()
	layer.name = "GateTransition"
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	layer.layer = 100
	get_tree().root.add_child(layer)
	transition_cover = ColorRect.new()
	transition_cover.color = Color(0, 0, 0, 0)
	transition_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(transition_cover)
	transition_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	get_tree().set_meta(&"gate_transition", layer)
	layer.reveal_after_scene_change()

func _disconnect() -> void:
	if battle == null:
		return
	battle.motion_filter = previous_filter
	if battle.core.after_damage.is_connected(_hit):
		battle.core.after_damage.disconnect(_hit)
	if battle.spatial.action_delivery_moved.is_connected(_delivery):
		battle.spatial.action_delivery_moved.disconnect(_delivery)
	if battle.spatial.action_delivery_ended.is_connected(_end_delivery):
		battle.spatial.action_delivery_ended.disconnect(_end_delivery)
	if is_instance_valid(host) and host.manual_strike.is_connected(_strike):
		host.manual_strike.disconnect(_strike)
	for id: int in deliveries.keys():
		_end_delivery(id)
	battle = null

func _exit_tree() -> void:
	if battle != null:
		raid.cancel()
		_disconnect()

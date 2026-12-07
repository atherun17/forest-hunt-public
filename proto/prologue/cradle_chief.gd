extends Node3D
## Chapter nine's one-part boss, using the authored red-horn wolf and D06 artifact.
signal cleared
signal defeated
signal contact(kind: StringName, direction: Vector3, seconds: float, kick: float)
signal artifact_granted(artifact: Dictionary)
const Enemies := preload("res://enemies.gd")
const Slots := preload("res://art/asset_slots.gd")
const Slice := preload("res://mb/mb_c17_loadout.gd")
const ToonKit := preload("res://art/toon_kit.gd")
const MOSS_ICON := preload("res://assets/ui/moss_charm.svg")
const Wolf := preload("res://assets/models/briar_wolf.glb")
const ARTIFACT_ID := "moss_charm"
const MAX_HP := 6
const HORN_HP := 2
const RADIUS := 1.7
const HERO_RADIUS := 0.43
const HEAD_REACH := 2.25
const FALL_SIZE := Vector3(2.4, 1.0, 3.7)
const FALL_HOLD := 1.0
const FADE_TIME := .7
const STRIKE_REACH := 2.4
const LANE := 1.02
const WARN_TIME := 1.10
const RECOVER_TIME := 3.5
enum Phase { OFF, APPROACH, WARN, CHARGE, RECOVER, FALL, LOOT, REWARD, CLEAR }
var phase := Phase.OFF
var age := 0.0
var stage: Node3D
var hero: Node3D
var dog: Node3D
var model: Node3D
var horn: MeshInstance3D
var decal: MeshInstance3D
var start := Vector3.ZERO
var end := Vector3.ZERO
var direction := Vector3.FORWARD
var previous := Vector3.ZERO
var lane_entered := false
var evaded := false
var landed := false
var health := MAX_HP
var horn_health := HORN_HP
var player_max := 120.0
var player_hp := 120.0
var regen := 0.0
var artifact := {}
var reward_at := Vector3.ZERO
var reward: Sprite3D
var fragment_start := Vector3.ZERO
var fragment_age := -1.0
var fragment_basis := Basis.IDENTITY
var shards: Array[MeshInstance3D] = []
var break_flash: OmniLight3D
var dodges := 0
var blows := 0
var window_hits := 0
var reward_icon: Texture2D
var fade_materials: Array[ShaderMaterial] = []

func active() -> bool:
	return phase not in [Phase.OFF, Phase.CLEAR]

func alive() -> bool:
	return phase in [Phase.APPROACH, Phase.WARN, Phase.CHARGE, Phase.RECOVER]

func flat(v: Vector3) -> Vector3:
	return v.slide(Vector3.UP)

func _enter(next: Phase) -> void:
	phase = next
	age = 0.0

func _ground(v: Vector3) -> Vector3:
	v.y = stage.ground(v.x)
	return v

func _bound(v: Vector3) -> Vector3:
	v.x = clampf(v.x, 37.5, 45.8)
	v.z = clampf(v.z, -3.15 - maxf(v.x - 33.0, 0.0) * .30, 1.7)
	return _ground(v)

# Stop a swept planar movement at first contact, including high-speed dashes.
static func stop_at_actor(from: Vector3, to: Vector3, center: Vector3, radius: float) -> Vector3:
	var travel := (to - from).slide(Vector3.UP)
	var relative := (from - center).slide(Vector3.UP)
	var a := travel.length_squared()
	if a < 0.00000001: return to
	var b := 2.0 * relative.dot(travel)
	var c := relative.length_squared() - radius * radius
	if c <= 0.00001 and b < 0.0: return from
	var discriminant := b * b - 4.0 * a * c
	if discriminant < 0.0: return to
	var hit := (-b - sqrt(discriminant)) / (2.0 * a)
	if hit >= 0.0 and hit <= 1.0:
		return from.lerp(to, maxf(0.0, hit - .001 / sqrt(a)))
	return to

func _walk(at: Vector3) -> void:
	var from := dog.global_position
	var wall_safe: Vector3 = stage.wall_move(from, _bound(at), RADIUS)
	# Sweep the muzzle as well as the body. A large body circle alone does not
	# cover the elongated model when the charge ends facing a stone.
	var head := from + dog.global_basis.z * HEAD_REACH
	var head_safe: Vector3 = stage.wall_move(head, head + wall_safe - from, .08)
	var wanted := flat(wall_safe - from)
	if wanted.length_squared() > .000001:
		var fraction := clampf(flat(head_safe - head).dot(wanted) / wanted.length_squared(), 0.0, 1.0)
		wall_safe = from.lerp(wall_safe, fraction)
	dog.global_position = _ground(stop_at_actor(from, wall_safe, hero.global_position, RADIUS + HERO_RADIUS))

func _face(yaw: float) -> void:
	var old := dog.rotation.y
	dog.rotation.y = yaw
	if not stage.walls.overlaps(dog.global_position + dog.global_basis.z * HEAD_REACH, .08).is_empty():
		dog.rotation.y = old

func _make_model() -> void:
	model = Wolf.instantiate() as Node3D
	dog.add_child(model)
	model.scale = Vector3.ONE * 1.05
	var body := model.find_child("Wolf", true, false) as MeshInstance3D
	var original := body.mesh as ArrayMesh
	var coat := ArrayMesh.new()
	var ore := ArrayMesh.new()
	# Keep only the original red ore triangles detachable, without editing the shared GLB.
	for i in original.get_surface_count():
		var material := original.surface_get_material(i)
		var is_ore := material != null and material.resource_name.begins_with("m_ore_")
		if original.get_surface_count() == 18 and i >= 14:
			is_ore = true
		var destination := ore if is_ore else coat
		destination.add_surface_from_arrays(original.surface_get_primitive_type(i), original.surface_get_arrays(i))
		destination.surface_set_material(destination.get_surface_count() - 1, material)
	body.mesh = coat
	horn = MeshInstance3D.new()
	horn.name = "BreakableHorn"
	horn.mesh = ore
	body.add_child(horn)
	Slots.tint(model, 0.7)
	# The coat gets a soft brushed finish; keep the detachable red ore distinct.
	for surface in body.mesh.get_surface_count():
		var look := body.get_active_material(surface) as ShaderMaterial
		if look:
			body.set_surface_override_material(surface, ToonKit.forest_finish(look, false, true))
	assert(ore.get_surface_count() > 0, "The authored red horn must be separable")

# Clone both paint and ink passes so the shared wolf materials stay untouched.
func _fade_copy(source: Material) -> Material:
	if not source is ShaderMaterial:
		return source
	var original := source as ShaderMaterial
	var copy := original.duplicate() as ShaderMaterial
	var shader := Shader.new()
	var code := original.shader.code
	code = code.replace('#include "res://toon_surface.gdshaderinc"', FileAccess.get_file_as_string("res://toon_surface.gdshaderinc"))
	shader.code = code.replace("void fragment() {", "uniform float chief_opacity = 1.0;\nvoid fragment() {\n\tALPHA = chief_opacity;")
	copy.shader = shader
	for uniform in original.shader.get_shader_uniform_list():
		var value = original.get_shader_parameter(uniform.name)
		if value != null: copy.set_shader_parameter(uniform.name, value)
	if original.next_pass:
		copy.next_pass = _fade_copy(original.next_pass)
	fade_materials.append(copy)
	return copy

func _prepare_fade() -> void:
	var body := model.find_child("Wolf", true, false) as MeshInstance3D
	for surface in body.mesh.get_surface_count():
		body.set_surface_override_material(surface, _fade_copy(body.get_active_material(surface)))

func begin(actor: Node3D, world: Node3D) -> void:
	if phase != Phase.OFF:
		return
	hero = actor
	stage = world
	reward_icon = MOSS_ICON
	var defaults: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/run.json")).player_defaults
	player_max = float(defaults.max_hp)
	player_hp = player_max
	dog = Node3D.new()
	add_child(dog)
	dog.global_position = _bound(stage.mark("red_horn_chief"))
	# The authored spawn can already intersect the player before any movement.
	var away := flat(dog.global_position - hero.global_position)
	if away.length() < 3.0:
		if away.is_zero_approx(): away = Vector3.RIGHT
		var safe := _bound(hero.global_position + away.normalized() * 3.0)
		dog.global_position = stage.wall_move(dog.global_position, safe, RADIUS)
	_make_model()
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
	previous = flat(hero.global_position)
	_enter(Phase.APPROACH)

func _warn() -> void:
	start = flat(dog.global_position)
	direction = flat(hero.global_position - dog.global_position).normalized()
	if direction.is_zero_approx():
		direction = Vector3.FORWARD
	end = flat(_bound(start + direction * clampf(start.distance_to(flat(hero.global_position)) + 1.0, 2.1, 4.7)))
	direction = (end - start).normalized()
	_face(atan2(direction.x, direction.z))
	decal.global_position = _ground(start) + Vector3.UP * .09
	decal.basis = Basis(Vector3.BACK, -atan(.105)) * Basis(Vector3.UP, dog.rotation.y)
	decal.scale = Vector3(LANE / Enemies.LANE_HALF_WIDTH, 1.0, start.distance_to(end))
	decal.show()
	lane_entered = false
	evaded = false
	landed = false
	_enter(Phase.WARN)

func _lane_distance(p: Vector3) -> float:
	return p.distance_to(Geometry3D.get_closest_point_to_segment(p, start, end))

func _track_dodge(p: Vector3, dash_active: bool) -> void:
	if dash_active and _lane_distance(previous) < LANE:
		lane_entered = true
	if dash_active and lane_entered and _lane_distance(p) > LANE:
		evaded = true

func _recover() -> void:
	decal.hide()
	model.scale.y = 1.05
	model.rotation.x = 0.0
	if evaded and not landed:
		dodges += 1
	else:
		evaded = false
	window_hits = 0
	_enter(Phase.RECOVER)

func _break_horn() -> void:
	horn.reparent(self, true)
	fragment_start = horn.global_position
	fragment_basis = horn.global_basis
	fragment_age = 0.0
	break_flash = OmniLight3D.new()
	break_flash.light_color = Color("#ffae6d")
	break_flash.light_energy = 4.0
	break_flash.omni_range = 4.0
	add_child(break_flash)
	break_flash.global_position = dog.global_position + Vector3.UP * 1.8
	for i in 9:
		var shard := MeshInstance3D.new()
		var mesh := PrismMesh.new()
		mesh.size = Vector3(.19 + .04 * (i % 3), .30 + .06 * (i % 2), .16)
		shard.mesh = mesh
		var material := StandardMaterial3D.new()
		material.albedo_color = Color("#b92f22") if i % 2 == 0 else Color("#ef7950")
		material.emission_enabled = true
		material.emission = Color("#ff5f30")
		material.emission_energy_multiplier = 1.4
		shard.material_override = material
		add_child(shard)
		shard.global_position = dog.global_position + Vector3.UP * 1.7 + direction * .65
		shards.append(shard)

func strike(facing: Vector3) -> bool:
	if phase != Phase.RECOVER or not evaded or window_hits >= 2:
		return false
	var offset := flat(dog.global_position - hero.global_position)
	if offset.length() > STRIKE_REACH or facing.normalized().dot(offset.normalized()) < .61:
		return false
	blows += 1
	window_hits += 1
	if horn_health > 0:
		horn_health -= 1
		health -= 1
		if horn_health == 0:
			_break_horn()
			contact.emit(&"chief_horn", facing, .13, .11)
		else:
			contact.emit(&"chief", facing, .065, .065)
	else:
		health -= 1
		contact.emit(&"chief", facing, .075, .075)
	if health == 0:
		# Keep the fallen body solid until its fade completes.
		stage.walls.add_box(dog, Vector3(.35, .5, 0), FALL_SIZE, "fallen chief", true)
		_prepare_fade()
		defeated.emit()
		_enter(Phase.FALL)
	elif window_hits >= 2:
		age = maxf(age, RECOVER_TIME - .75)
	return true

func collect() -> bool:
	if phase != Phase.LOOT or flat(hero.global_position - reward_at).length() > 1.65:
		return false
	artifact = Slice.artifact(ARTIFACT_ID, 1)
	var stats: Dictionary = artifact.stats
	player_max += float(stats.get("max_hp_flat", 0.0))
	regen = float(stats.get("hp_regen_per_sec", 0.0))
	reward.hide()
	artifact_granted.emit(artifact)
	_enter(Phase.REWARD)
	return true

func _drop() -> void:
	reward_at = _ground(dog.global_position)
	reward = Sprite3D.new()
	reward.texture = reward_icon
	reward.pixel_size = .62 / float(reward_icon.get_width()) if reward_icon else .01
	reward.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	reward.shaded = false
	add_child(reward)
	reward.global_position = reward_at + Vector3.UP * .65
	_enter(Phase.LOOT)

func step(dt: float, dash_active: bool) -> void:
	if phase == Phase.CLEAR:
		player_hp = minf(player_max, player_hp + regen * dt)
		return
	if not active():
		return
	age += dt
	var p := flat(hero.global_position)
	if fragment_age >= 0.0:
		fragment_age += dt
		var t := fragment_age
		if is_instance_valid(break_flash): break_flash.light_energy = 4.0 * maxf(0.0, 1.0 - t / .16)
		horn.global_position = fragment_start + direction.cross(Vector3.UP) * minf(t, .72) * 1.6 + Vector3.UP * (1.5 * t - 3.2 * t * t)
		horn.global_basis = Basis(Vector3.RIGHT, minf(t, .72) * 3.0) * fragment_basis
		for i in shards.size():
			var angle := TAU * float(i) / float(shards.size())
			var scatter := Vector3(cos(angle), 0, sin(angle))
			shards[i].global_position = dog.global_position + direction * .65 + scatter * t * 2.2 + Vector3.UP * (1.7 + 2.7 * t - 4.5 * t * t)
			shards[i].rotation = Vector3(t * (5 + i), angle, t * (4 + i))
		if t >= .75:
			if is_instance_valid(break_flash): break_flash.queue_free()
			for shard in shards: shard.queue_free()
			shards.clear()
			horn.hide()
			fragment_age = -1.0
	match phase:
		Phase.APPROACH:
			var offset := p - flat(dog.global_position)
			_face(atan2(offset.x, offset.z))
			if offset.length() > 3.15:
				_walk(dog.global_position + offset.normalized() * dt * 2.2)
				model.rotation.z = sin(age * 12.0) * .045
			else:
				model.rotation.z = 0
				if age >= .65:
					_warn()
		Phase.WARN:
			_track_dodge(p, dash_active)
			model.scale.y = 1.05 * (1.0 - .20 * smoothstep(0, WARN_TIME, age))
			model.rotation.x = .14 * smoothstep(0, WARN_TIME, age)
			if age >= WARN_TIME:
				decal.hide()
				_enter(Phase.CHARGE)
		Phase.CHARGE:
			_track_dodge(p, dash_active)
			var before := flat(dog.global_position)
			var desired := before.move_toward(end, dt * 8.5)
			_walk(desired)
			var after := flat(dog.global_position)
			if not landed and not dash_active and p.distance_to(Geometry3D.get_closest_point_to_segment(p, before, after)) <= RADIUS + HERO_RADIUS + .01:
				player_hp = maxf(1.0, player_hp - 18.0)
				landed = true
				contact.emit(&"chief_rush", direction, .05, .06)
			if after.distance_to(end) < .12 or after.distance_to(before) < .001 or age > .85:
				_recover()
		Phase.RECOVER:
			if age >= RECOVER_TIME:
				_enter(Phase.APPROACH)
		Phase.FALL:
			model.rotation.z = lerpf(0, 1.45, smoothstep(0, .65, age))
			model.position.y = .35 * smoothstep(0, .65, age)
			var opacity := 1.0 - smoothstep(FALL_HOLD, FALL_HOLD + FADE_TIME, age)
			for material in fade_materials: material.set_shader_parameter("chief_opacity", opacity)
			if age >= FALL_HOLD + FADE_TIME:
				dog.hide() # Moving wall entries ignore hidden nodes.
				_drop()
		Phase.LOOT:
			reward.global_position = reward_at + Vector3.UP * (.65 + sin(age * 4) * .06)
		Phase.REWARD:
			player_hp = minf(player_max, player_hp + regen * dt)
			if age >= 3.0:
				_enter(Phase.CLEAR)
				cleared.emit()
	previous = p

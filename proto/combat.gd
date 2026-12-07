extends Node3D

const WildMagic = preload("res://wild_magic.gd")
var magic := WildMagic.new()
var companions

# All movement, hits and spell timers stop when the arena stops calling step().
class Knife extends MeshInstance3D:
	var direction: Vector3
	var remaining: float
	var stats: Dictionary
	var damage: float
	var hits_left: int
	var struck: Dictionary = {}


class Cut extends MeshInstance3D:
	var age := 0.0
	var dash_strike := false
	var targeted := false
	var target: Node3D
	var action_id := 0
	var compiled_root := 0
	var follows_blade := false
	var blade_stage: int:
		get:
			return _blade_stage
	var _blade_stage: int

	func _init(stage := 0) -> void:
		_blade_stage = stage
	var heading: float
	var radius: float
	var duration: float
	var sweep_sign := 1.0
	var travel_speed := 0.0
	var stats: Dictionary
	var damage: float
	var struck := {}
	var manual := false
	var special := false


class Rune extends MeshInstance3D:
	var recent_hits := {}


var daggers: Array[Knife] = []
var cuts: Array[Cut] = []
var runes: Array[Rune] = []
var starting_bracelet: Dictionary = {}
var bracelet_blade: Rune
var bracelet_angle := 0.0
var bracelet_prune_in := 0.0
var dagger_mesh: ArrayMesh
var rune_mesh: ArrayMesh
var crescents: Dictionary = {}
var blade_in := 0.28
var burst_in := 0.0
var shots_left := 0
var slash_in := 0.30
var followup_in := 0.0
var extra_cuts := 0
var orbit_in := 0.0
var orbit_active := 0.0
var orbit_angle := 0.0
var prune_in := 0.0
var cooldown_durations := {}


func _ready() -> void:
	add_child(magic)
	dagger_mesh = _make_dagger()
	rune_mesh = _make_rune()


## The run's recruitment/assignment caller activates its chosen member here.
## A new Combat instance starts with no assignments.
func assign_companion(game, id: String, stance := "side", bond := 1, visitor: Node3D = null) -> bool:
	if game != get_parent() or not is_node_ready():
		return false
	if companions == null:
		# The squad mounts field models only after a run supplies an assignment.
		var squad_script := load("res://companion_squad.gd") as GDScript
		if squad_script == null:
			return false
		companions = squad_script.new()
		add_child(companions)
		companions.setup(game)
	return companions.assign(id, stance, bond, visitor)


func remove_companion(id: String) -> void:
	if companions != null:
		companions.remove(id)


func step(delta: float, game) -> void:
	if delta <= 0.0:
		return
	if companions != null:
		companions.step(delta, game)
	var damage_mult := 1.0 + float(game.stat("damage_multiplier_add"))
	var haste := 1.0 / maxf(0.10, 1.0 - float(game.stat("cooldown_reduction_add")))
	var area_scale := 1.0 + float(game.stat("area_multiplier_add"))
	var duration_scale := 1.0 + float(game.stat("duration_multiplier_add"))
	var speed_scale := 1.0 + float(game.stat("projectile_speed_multiplier_add"))
	var extra_count := int(game.stat("extra_projectiles"))
	var extra_pierce := int(game.stat("extra_pierce"))
	var active := {}
	for id in game.weapons:
		var level: int = game.levels.get(id, 0)
		if level == 0:
			continue
		var item: Dictionary = game.weapons[id]
		var row: Dictionary = item.levels[level - 1]
		var forge: Dictionary = game.weapon_effects.get(id, {})
		var weapon_power := damage_mult + float(forge.get("damage_multiplier_add", 0.0))
		var range_bonus := float(game.stat("bracelet_range_m_add")) if id != "orb" else 0.0
		var reach := float(row.range_m) * (1.0 + float(game.stat("bracelet_range_m_multiplier_add")) if id != "orb" else 1.0)
		var cooldown_scale := maxf(0.10, 1.0 - float(game.stat("cooldown_reduction_add")) - float(forge.get("cooldown_reduction_add", 0.0))) * haste
		var stats := {
			"damage": float(row.damage) * weapon_power, "cooldown": float(row.cooldown_sec) * cooldown_scale,
			"count": int(row.projectile_count) + extra_count + int(forge.get("awakened_extra_projectile", 0)),
			"range": game.enemies.bracelet_reach(game, reach + range_bonus),
			"duration": float(row.duration_sec) * duration_scale,
			"radius": game.enemies.bracelet_reach(game, reach * area_scale + range_bonus),
			"aoe": float(row.get("aoe_radius_m", 0.0)) * area_scale,
			"pierce": int(row.pierce) + extra_pierce if int(row.pierce) >= 0 else -1,
			"part": float(item.part_damage_multiplier) * (1.0 + float(forge.get("part_damage_multiplier_add",0))), "arc_deg": row.get("arc_deg", 0.0),
			"speed": float(item.get("projectile_speed_mps", 0.0)) * speed_scale,
			"knockback": item.get("knockback_mps", 0.0),
			"interval": item.get("burst_interval_sec", 0.0),
			"hit_radius": float(row.get("orb_radius_m", item.get("hit_radius_m", 0.0))) * area_scale,
			"hit_interval": item.get("repeat_hit_sec", 0.0),
			"orbit_speed_rps": item.get("orbit_speed_rps", 0.0),
			"bleed_duration": float(item.get("bleed_duration_sec", 0.0)) * duration_scale,
			"bleed_dps": float(row.get("dot_damage_per_sec", 0.0)) * weapon_power,
		}
		active[id] = stats
		cooldown_durations[id] = float(stats.cooldown) / haste
	var awaken = game.get("awaken")
	if awaken:
		haste /= awaken.cooldown_scale()	# awaken: every weapon timer runs 1/0.6 as fast
	if not starting_bracelet.is_empty():
		_step_bracelet(delta, game, damage_mult, haste)
	if active.has("dagger"):
		var stats: Dictionary = active.dagger
		blade_in -= delta * haste
		burst_in -= delta * haste
		if blade_in <= 0 and shots_left == 0 and game.nearest(stats.range, false, true) != null:
			shots_left = int(stats.count)
			blade_in = stats.cooldown
			burst_in = 0.0
		if shots_left > 0 and burst_in <= 0:
			var target = game.nearest(stats.range, false, true)
			if target != null:
				_throw(game, target.position, stats)
				_cue(game, "dagger")
			shots_left -= 1
			burst_in = stats.interval
	_advance_daggers(delta, game)
	if active.has("slash"):
		var stats: Dictionary = active.slash
		slash_in -= delta * haste
		followup_in -= delta * haste
		if slash_in <= 0 and extra_cuts == 0 and game.nearest(float(stats.radius) + 0.9, false, true) != null:
			_cut(game, stats, 1.0)
			_cue(game, "slash")
			slash_in = stats.cooldown
			extra_cuts = int(stats.count) - 1
			followup_in = stats.duration
		elif extra_cuts > 0 and followup_in <= 0:
			_cut(game, stats, -1.0)
			_cue(game, "slash")
			extra_cuts -= 1
			followup_in = stats.duration
	_advance_cuts(delta, game)
	if active.has("orb"):
		_orbit(delta, game, active.orb, haste)
	magic.step(delta, game, active, haste)


func step_airborne(delta: float, game) -> void:
	if delta > 0.0 and companions != null:
		companions.step(delta, game)
	_advance_daggers(delta, game)
	_advance_cuts(delta, game)
	magic.step_effects(delta, game)


func suspend_hero_casts() -> void:
	shots_left = 0
	extra_cuts = 0
	magic.swings_left = 0
	if bracelet_blade != null:
		bracelet_blade.hide()
	for rune in runes:
		rune.hide()


func _step_bracelet(delta: float, game, damage_mult: float, haste: float) -> void:
	var radius := float(starting_bracelet.radius_m)
	var hit_radius := float(starting_bracelet.hit_radius_m)
	if bracelet_blade == null:
		bracelet_blade = Rune.new()
		bracelet_blade.mesh = _make_crescent(deg_to_rad(26.0), true)
		bracelet_blade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bracelet_blade.scale = Vector3(radius, 1.0, radius)
		add_child(bracelet_blade)
	bracelet_blade.show()
	bracelet_angle = fposmod(bracelet_angle + delta * TAU * float(starting_bracelet.orbit_speed_rps), TAU)
	var origin: Vector3 = game.hero.position
	var tip := origin + Vector3(sin(bracelet_angle), 0.0, cos(bracelet_angle)) * radius
	bracelet_blade.position = origin + Vector3.UP * 0.72
	bracelet_blade.rotation.y = bracelet_angle

	var now: float = game.clock
	bracelet_prune_in -= delta
	var recent := bracelet_blade.recent_hits
	if bracelet_prune_in <= 0.0:
		bracelet_prune_in = 1.0
		for id in recent.keys():
			if float(recent[id]) <= now:
				recent.erase(id)
	for foe in game.enemies.nearby(game, tip, hit_radius):
		var id: int = foe.get_instance_id()
		if float(recent.get(id, -1.0)) > now or not game.enemies.ranged_eligible(game, foe, radius):
			continue
		var gap := Vector2(foe.position.x - tip.x, foe.position.z - tip.z)
		if gap.length_squared() <= (hit_radius + float(foe.radius)) ** 2:
			recent[id] = now + float(starting_bracelet.repeat_hit_sec) / haste
			game.damage_enemy(foe, float(starting_bracelet.damage) * damage_mult * WildMagic.bracelet_damage_scale(game, foe), Vector3.ZERO)


func _throw(game, target: Vector3, stats: Dictionary) -> void:
	var here: Vector3 = game.hero.position
	var direction := Vector3(target.x - here.x, 0, target.z - here.z).normalized()
	if direction.is_zero_approx():
		direction = Vector3(sin(game.heading), 0, cos(game.heading))
	var knife := Knife.new()
	knife.mesh = dagger_mesh
	knife.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	knife.position = here + Vector3.UP * 0.88
	knife.rotation.y = atan2(direction.x, direction.z)
	knife.direction = direction
	knife.remaining = minf(float(stats.range), float(stats.speed) * float(stats.duration))
	knife.stats = stats
	knife.damage = float(stats.damage)
	knife.hits_left = 1 + int(stats.pierce)
	add_child(knife)
	daggers.append(knife)
	game.casting = 0.23


# Distance to each struck enemy along this tick's swept segment. Processing
# nearest first also gives the right result when one frame crosses a whole pack.
func _advance_daggers(delta: float, game) -> void:
	for i in range(daggers.size() - 1, -1, -1):
		var knife := daggers[i]
		var distance := minf(float(knife.stats.speed) * delta, knife.remaining)
		var start := Vector2(knife.position.x, knife.position.z)
		var forward := Vector2(knife.direction.x, knife.direction.z)
		var hits: Array = []
		var midpoint := knife.position + knife.direction * distance * 0.5
		for enemy in game.enemies.nearby(game, midpoint, distance * 0.5 + float(knife.stats.hit_radius)):
			var id: int = enemy.get_instance_id()
			if knife.struck.has(id) or not game.enemies.ranged_eligible(game, enemy, knife.stats.range):
				continue
			var offset := Vector2(enemy.position.x, enemy.position.z) - start
			var along := forward.dot(offset)
			var radius := float(enemy.radius) + float(knife.stats.hit_radius)
			var across_sq := maxf(0.0, offset.length_squared() - along * along)
			if across_sq > radius * radius:
				continue
			var half_chord := sqrt(radius * radius - across_sq)
			if along + half_chord >= 0.0 and along - half_chord <= distance:
				hits.append([maxf(0.0, along - half_chord), enemy])
		if hits.size() > 1:
			hits.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		for hit in hits:
			var enemy = hit[1]
			knife.struck[enemy.get_instance_id()] = true
			game.damage_enemy(enemy, knife.damage * WildMagic.bracelet_damage_scale(game, enemy), knife.direction * float(knife.stats.knockback), knife.stats.part)
			knife.hits_left -= 1
			if knife.hits_left == 0:
				break
		knife.position += knife.direction * distance
		knife.remaining -= distance
		if knife.hits_left == 0 or knife.remaining <= 0.001:
			daggers.remove_at(i)
			knife.queue_free()


func _cue(game, id: String) -> void:
	if game.has_signal("combat_cue"):
		game.combat_cue.emit(id)


func manual_cut(game, row: Dictionary, sweep_sign: float, stage := 1, speed := 0.0, windup := 0.0, dash_strike := false) -> Cut:
	var stats := row.duplicate()
	stats.part = 1.0
	stats.damage = float(row.damage) * (1.0 + float(game.stat("damage_multiplier_add")))
	var awaken = game.get("awaken")
	if awaken:
		stats.radius = float(row.radius) * awaken.reach_scale()
	if dash_strike:
		stats.radius += float(game.stat("dash_cut_radius_m_add"))
		stats.damage *= 1.0 + float(game.stat("dash_cut_damage_multiplier_add"))
	var swing := _cut(game, stats, sweep_sign, speed > 0.0, stage)
	swing.travel_speed = speed
	swing.age = -windup
	swing.manual = true
	swing.dash_strike = dash_strike
	swing.visible = windup <= 0.0 and row.get("show_cut", true)
	return swing


func special_cut(game, row: Dictionary) -> void:
	var target: Node3D = game.nearest(float(row.radius) + float(row.lunge_m) + (3.0 if row.travel_speed > 0 else 0.0), true)
	if target:
		var aim: Vector3 = target.position - game.hero.position
		if aim.length_squared() > 0.001:
			game.heading = atan2(aim.x, aim.z)
	if row.lunge_m > 0.0 and game.blade.dash_left == 0.0 and game.blade.dash_stop_left == 0.0:
		var direction := Vector3(sin(game.heading), 0.0, cos(game.heading))
		game.displace_hero(direction * float(row.lunge_m))
	var stats := row.duplicate()
	stats.damage = float(row.damage) * (1.0 + float(game.stat("damage_multiplier_add")))
	stats.radius = float(row.radius) * game.awaken.reach_scale()
	stats.duration = 0.42 if row.travel_speed > 0.0 else 0.24
	var swing := _cut(game, stats, 1.0, true)
	swing.special = true
	swing.travel_speed = float(row.travel_speed)
	game.combat_cue.emit("heavy_hit")


func _cut(game, stats: Dictionary, sweep_sign: float, sword_wave := false, stage := 0) -> Cut:
	var arc := deg_to_rad(float(stats.arc_deg))
	var radius: float = stats.radius
	var pivot: Vector3 = game.hero.position
	var swing := Cut.new(stage)
	if stage > 0 and not sword_wave:
		var blade_trail = game.get("trail")
		swing.follows_blade = is_instance_valid(blade_trail) and blade_trail.ready_to_draw()
	if not swing.follows_blade:
		var mesh_key := Vector2(arc, 1.0 if sword_wave else 0.0)
		if not crescents.has(mesh_key):
			crescents[mesh_key] = _make_crescent(arc, sword_wave)
		swing.mesh = crescents[mesh_key]
	swing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	swing.heading = game.heading
	swing.radius = radius
	swing.duration = stats.duration
	swing.sweep_sign = sweep_sign
	swing.position = pivot + Vector3.UP * 0.58
	swing.rotation.y = swing.heading
	swing.scale = Vector3(radius, 1.0, radius)
	add_child(swing)
	cuts.append(swing)
	swing.stats = stats
	swing.damage = float(stats.damage)
	game.casting = 0.23
	return swing


func _touch_cut(game, swing: Cut) -> void:
	var stats := swing.stats
	var arc := deg_to_rad(float(stats.arc_deg))
	var radius := swing.radius
	var pivot := Vector3(swing.position.x, 0.0, swing.position.z)
	var forward := Vector3(sin(swing.heading), 0, cos(swing.heading))
	var candidates: Array
	if swing.targeted:
		candidates = [swing.target] if game.is_basic_target(swing.target) else []
	else:
		candidates = game.enemies.nearby(game, pivot, radius)
	for enemy in candidates:
		var id: int = enemy.get_instance_id()
		if swing.struck.has(id):
			continue
		if not swing.manual and not swing.special and not game.enemies.ranged_eligible(game, enemy, INF):
			continue
		var offset: Vector3 = enemy.position - pivot
		var distance := offset.length()
		var body_radius: float = enemy.radius
		if distance > radius + body_radius:
			continue
		# An enemy touches the sector if its centre lies within the arc, or
		# its circle crosses one of the two radial edges.
		var tolerance := asin(clampf(body_radius / maxf(distance, 0.001), 0.0, 1.0))
		if distance <= body_radius or forward.angle_to(offset) <= 0.5 * arc + tolerance:
			swing.struck[id] = true
			var away := forward if swing.manual and offset.is_zero_approx() else offset.normalized()
			var scale: float = 1.0 if swing.manual or swing.special else WildMagic.bracelet_damage_scale(game, enemy)
			game.damage_enemy(enemy, swing.damage * scale, away * float(stats.knockback), stats.part,
				swing.manual, true, swing.blade_stage, swing.manual and not swing.dash_strike, swing.dash_strike)


func _advance_cuts(delta: float, game) -> void:
	for i in range(cuts.size() - 1, -1, -1):
		var cut := cuts[i]
		var active_delta := delta
		var released := false
		if cut.age < 0.0:
			# Keep both the local swing and its pending wave with the hero
			# until the blade enters the active phase.
			cut.position = game.hero.position + Vector3.UP * 0.58
			active_delta = delta + cut.age
			if active_delta < -0.00001:
				cut.age += delta
				continue
			cut.age = 0.0
			cut.visible = cut.stats.get("show_cut", true)
			released = true
			if cut.action_id > 0:
				var target := cut.target if is_instance_valid(cut.target) else null
				game.blade.action_release.emit(cut.action_id, target)
				if cut.compiled_root > 0:
					game.form_controls.release_compiled_basic(cut.compiled_root)
			if cut.travel_speed == 0.0 and cut.visible:
				_cue(game, "sword_%d" % cut.blade_stage)
		if cut.travel_speed > 0.0:
			var travel := minf(maxf(active_delta, 0.0), cut.duration - cut.age)
			cut.position += Vector3(sin(cut.heading), 0, cos(cut.heading)) * cut.travel_speed * travel
		if cut.compiled_root == 0 and (released or not cut.targeted):
			_touch_cut(game, cut)
		cut.age += maxf(active_delta, 0.0)
		var progress := cut.age / cut.duration
		if progress >= 1.0:
			cuts.remove_at(i)
			cut.queue_free()
			continue
		if not cut.follows_blade:
			cut.rotation.y = cut.heading + cut.sweep_sign * lerpf(-0.12, 0.09, progress)
			var extent := cut.radius * lerpf(0.92, 1.05, progress)
			cut.scale = Vector3(extent, 1.0 - 0.65 * progress, extent)


func _orbit(delta: float, game, stats: Dictionary, haste: float) -> void:
	while runes.size() < int(stats.count):
		var rune := Rune.new()
		rune.mesh = rune_mesh
		rune.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(rune)
		runes.append(rune)
	# A new cast refreshes the existing orbit. High ranks can sustain an
	# unbroken orbit when the duration reaches the recast interval.
	orbit_in -= delta * haste
	orbit_active -= delta
	if orbit_in <= 0:
		_cue(game, "orb")
		orbit_in = stats.cooldown
		orbit_active = stats.duration
	orbit_angle = fmod(orbit_angle + delta * TAU * float(stats.orbit_speed_rps), TAU)
	prune_in -= delta
	var prune := prune_in <= 0
	var now: float = game.elapsed if game.get("clock") == null else game.clock	# keeps ticking in wave breaks
	if prune:
		prune_in = 1.0
	for i in runes.size():
		var rune := runes[i]
		rune.visible = orbit_active > 0
		if not rune.visible:
			continue
		rune.scale = Vector3.ONE * (float(stats.hit_radius) / 0.40)
		var angle := orbit_angle + TAU * i / runes.size()
		var radial := Vector3(sin(angle), 0, cos(angle))
		rune.position = game.hero.position + radial * float(stats.radius) + Vector3.UP * (0.66 + sin(angle * 2) * 0.12)
		rune.rotation.y = angle * 2.0
		rune.rotation.z = sin(angle) * 0.19
		if prune:
			for id in rune.recent_hits.keys():
				if float(rune.recent_hits[id]) <= now:
					rune.recent_hits.erase(id)
		for enemy in game.enemies.nearby(game, rune.position, float(stats.hit_radius)):
			if not game.enemies.ranged_eligible(game, enemy, INF):
				continue
			var gap := Vector2(enemy.position.x - rune.position.x, enemy.position.z - rune.position.z)
			var radius := float(enemy.radius) + float(stats.hit_radius)
			if gap.length_squared() > radius * radius:
				continue
			var id: int = enemy.get_instance_id()
			if float(rune.recent_hits.get(id, -1)) > now:
				continue
			rune.recent_hits[id] = now + float(stats.hit_interval) / haste
			var outward: Vector3 = (enemy.position - game.hero.position).normalized()
			game.damage_enemy(enemy, float(stats.damage) * WildMagic.bracelet_damage_scale(game, enemy), outward * float(stats.knockback), stats.part)


# The effects use one vertex-coloured surface per mesh. Pigments are unlit to
# keep the blade, crescent and orbiting crystal readable against the forest.
func _brush() -> SurfaceTool:
	var brush := SurfaceTool.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	brush.begin(Mesh.PRIMITIVE_TRIANGLES)
	brush.set_material(material)
	return brush


func _tri(brush: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, tint: Color) -> void:
	for point: Vector3 in [a, b, c]:
		brush.set_color(tint)
		brush.add_vertex(point)


func _make_dagger() -> ArrayMesh:
	var brush := _brush()
	var p := Vector3(0, 0, 0.51)
	var n := Vector3(0, 0, -0.15)
	var l := Vector3(-0.125, 0, 0.0)
	var r := Vector3(0.125, 0, 0.0)
	var ridge := Vector3(0, 0.08, 0.0)
	_tri(brush, p, l, ridge, Color("#f7feff"))
	_tri(brush, p, ridge, r, Color("#85f0f4"))
	_tri(brush, l, n, ridge, Color("#70b3d1"))
	_tri(brush, ridge, n, r, Color("#4687b2"))
	for side: float in [-1.0, 1.0]:
		_tri(brush, Vector3(side * 0.19, 0.0, -0.055), Vector3(0, 0.04, 0.025), Vector3(0, 0.04, -0.18), Color("#ffd781"))
	_tri(brush, Vector3(-0.064, 0.01, -0.10), Vector3(0.064, 0.01, -0.10), Vector3(0, 0.01, -0.86), Color("#9be8ef"))
	_tri(brush, Vector3(-0.018, 0.025, -0.11), Vector3(0.018, 0.025, -0.11), Vector3(0, 0.025, -0.62), Color("#fff6cd"))
	return brush.commit()


func _make_crescent(arc: float, sword_wave := false) -> ArrayMesh:
	var edge := Color("#d2f3ff") if sword_wave else Color("#fff7bc")
	var crest := Color("#fc8b82") if sword_wave else Color("#e4c2ef")
	var brush := _brush()
	var segments := 32
	for i in segments:
		var t0 := float(i) / segments
		var t1 := float(i + 1) / segments
		var a0 := lerpf(-arc/2, arc/2, t0)
		var a1 := lerpf(-arc/2, arc/2, t1)
		var d0 := Vector3(sin(a0), 0.0, cos(a0))
		var d1 := Vector3(sin(a1), 0.0, cos(a1))
		var w0 := 0.20 * sin(PI * t0)
		var w1 := 0.20 * sin(PI * t1)
		var outside0 := d0 + Vector3.UP * (t0 * 0.28)
		var outside1 := d1 + Vector3.UP * (t1 * 0.28)
		var crest0 := outside0 - d0 * w0 * 0.30
		var crest1 := outside1 - d1 * w1 * 0.30
		var inner0 := outside0 - d0 * w0
		var inner1 := outside1 - d1 * w1
		_tri(brush, outside0, crest0, outside1, edge)
		_tri(brush, outside1, crest0, crest1, edge)
		_tri(brush, crest0, inner0, crest1, crest)
		_tri(brush, crest1, inner0, inner1, crest)
		if t0 > 0.12 and t1 < 0.87:
			var echo0 := outside0 - d0 * (w0 + 0.06)
			var echo1 := outside1 - d1 * (w1 + 0.06)
			_tri(brush, echo0, echo0 - d0 * 0.022, echo1, Color("#ae8ebf"))
			_tri(brush, echo1, echo0 - d0 * 0.022, echo1 - d1 * 0.022, Color("#ae8ebf"))
	return brush.commit()


func _make_rune() -> ArrayMesh:
	var brush := _brush()
	var crown := Vector3(0.0, 0.34, 0.0)
	var root := Vector3(0.0, -0.32, 0.0)
	var colors := [Color("#e5fff3"), Color("#81efe1"), Color("#50c9c1"), Color("#448a96"), Color("#7cd9c6"), Color("#b5f8da")]
	for i in 6:
		var angle := TAU * i / 6.0
		var next_angle := TAU * (i + 1) / 6.0
		var a := Vector3(cos(angle), 0, sin(angle)) * 0.19
		var b := Vector3(cos(next_angle), 0, sin(next_angle)) * 0.19
		_tri(brush, crown, a, b, colors[i])
		_tri(brush, root, b, a, colors[(i + 2) % 6])
	for i in 20:
		var a := TAU * i / 20.0
		var b := TAU * (i + 1) / 20.0
		var outer0 := Vector3(cos(a), sin(a) * 0.35, sin(a)) * 0.34
		var outer1 := Vector3(cos(b), sin(b) * 0.35, sin(b)) * 0.34
		var tint := Color("#ffe7a3") if i < 10 else Color("#c88b50")
		_tri(brush, outer0, outer0 * 0.85, outer1, tint)
		_tri(brush, outer1, outer0 * 0.85, outer1 * 0.85, tint)
	return brush.commit()

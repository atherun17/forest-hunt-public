extends Node3D

# Transient attacks use the same clock as the arena, including lingering damage.
class Field extends MeshInstance3D:
	var stats: Dictionary
	var harm: float
	var life: float
	var warmup := 0.0
	var struck := {}
	var fired := false


class Wisp extends MeshInstance3D:
	var stats: Dictionary
	var harm: float
	var life: float
	var distance_left: float
	var heading: Vector3
	var target_id: int
	var struck := {}


var strikes: Array[Field] = []
var vines: Array[Field] = []
var wisps: Array[Wisp] = []
var flashes: Array[Field] = []
var bleeds := {}
var lightning_in := 0.0
var whip_in := 0.0
var flame_in := 0.0
var whip_repeat := 0.0
var swings_left := 0
var marker_mesh: ArrayMesh
var lightning_mesh: ArrayMesh
var vine_mesh: ArrayMesh
var fire_mesh: ArrayMesh
var flash_mesh: ArrayMesh


static func bracelet_damage_scale(game, foe) -> float:
	return game.bracelet_damage_scale(foe) if game.has_method("bracelet_damage_scale") else 1.0


func _ready() -> void:
	marker_mesh = _ring(Color("#e4cb71"), Color("#fff0b0"), false)
	lightning_mesh = _lightning()
	vine_mesh = _vine()
	fire_mesh = _fire()
	flash_mesh = _ring(Color("#f17b40"), Color("#ffe09a"), true)


func step(delta: float, game, active: Dictionary, haste: float) -> void:
	if active.has("ancient_lightning"):
		lightning_in -= delta * haste
		if lightning_in <= 0.0 and _mark_storm(game, active.ancient_lightning):
			lightning_in = active.ancient_lightning.cooldown
			if game.has_signal("combat_cue"):
				game.combat_cue.emit("lightning")
	if active.has("thorn_whip"):
		var stats: Dictionary = active.thorn_whip
		whip_in -= delta * haste
		whip_repeat -= delta * haste
		if whip_in <= 0.0 and swings_left <= 0 and game.nearest(float(stats.radius) + 1.0, false, true) != null:
			swings_left = stats.count
			whip_in = stats.cooldown
			whip_repeat = 0.0
		if swings_left > 0 and whip_repeat <= 0.0:
			_swing(game, stats)
			swings_left -= 1
			whip_repeat = 0.14
	if active.has("sylph_flame"):
		flame_in -= delta * haste
		if flame_in <= 0.0:
			var stats: Dictionary = active.sylph_flame
			var target = game.nearest(stats.range, false, true)
			if target != null:
				_cast_wisps(game, target, stats)
				flame_in = stats.cooldown
	step_effects(delta, game)


func step_effects(delta: float, game) -> void:
	_tick_strikes(delta, game)
	_tick_vines(delta, game)
	_tick_bleeds(delta, game)
	_tick_wisps(delta, game)
	for i in range(flashes.size() - 1, -1, -1):
		var flash := flashes[i]
		flash.life -= delta
		if flash.life <= 0.0:
			flashes.remove_at(i)
			flash.queue_free()
		else:
			var size := float(flash.stats.radius) * (1.0 - 0.45 * flash.life / 0.18)
			flash.scale = Vector3(size, 1.0, size)


func _ground(point: Vector3) -> Vector3:
	return Vector3(point.x, 0.0, point.z)


func _mark_storm(game, stats: Dictionary) -> bool:
	var bosses: Array = []
	var others: Array = []
	var origin := _ground(game.hero.position)
	for foe in game.enemies.nearby(game, origin, float(stats.range)):
		if not game.enemies.ranged_eligible(game, foe, stats.range):
			continue
		if foe.is_in_group("boss"):
			bosses.append(foe)
		else:
			others.append(foe)
	if bosses.is_empty() and others.is_empty():
		return false
	bosses.shuffle()
	others.shuffle()
	var picks: Array = bosses + others
	for i in int(stats.count):
		var foe = picks[i % picks.size()]
		var mark := Field.new()
		mark.mesh = marker_mesh
		mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mark.position = _ground(foe.position) + Vector3.UP * 0.09
		mark.scale = Vector3(float(stats.aoe), 1.0, float(stats.aoe))
		mark.stats = stats
		mark.harm = float(stats.damage)
		mark.warmup = 0.15 + 0.045 * i
		mark.life = stats.duration
		add_child(mark)
		strikes.append(mark)
	game.casting = 0.23
	return true


func _tick_strikes(delta: float, game) -> void:
	for i in range(strikes.size() - 1, -1, -1):
		var mark := strikes[i]
		if mark.warmup > 0.0:
			mark.warmup -= delta
			if mark.warmup > 0.0:
				continue
		if not mark.fired:
			mark.fired = true
			mark.mesh = lightning_mesh
			mark.rotation.y = randf() * TAU
		_area_hit(game, mark.position, mark.stats, mark.harm, mark.struck)
		mark.life -= delta
		mark.scale.y = maxf(0.09, mark.life / float(mark.stats.duration))
		if mark.life <= 0.0:
			strikes.remove_at(i)
			mark.queue_free()


func _area_hit(game, center: Vector3, stats: Dictionary, harm: float, struck: Dictionary) -> void:
	for foe in game.enemies.nearby(game, center, float(stats.aoe)):
		var id: int = foe.get_instance_id()
		if struck.has(id) or not game.enemies.ranged_eligible(game, foe, stats.range):
			continue
		var gap := _ground(foe.position - center)
		if gap.length_squared() <= (float(stats.aoe) + float(foe.radius)) ** 2:
			struck[id] = true
			game.damage_enemy(foe, harm * bracelet_damage_scale(game, foe), Vector3.ZERO, stats.part)


func _swing(game, stats: Dictionary) -> void:
	var field := Field.new()
	field.mesh = vine_mesh
	field.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	field.position = game.hero.position + Vector3.UP * 0.42
	field.rotation.y = game.heading
	field.stats = stats
	field.harm = float(stats.damage)
	field.scale = Vector3(float(stats.radius), 1.0, float(stats.radius))
	field.life = stats.duration
	add_child(field)
	vines.append(field)
	game.casting = 0.23


func _tick_vines(delta: float, game) -> void:
	for i in range(vines.size() - 1, -1, -1):
		var vine := vines[i]
		var stats := vine.stats
		var forward := Vector3(sin(vine.rotation.y), 0.0, cos(vine.rotation.y))
		for foe in game.enemies.nearby(game, vine.position, float(stats.radius)):
			var id: int = foe.get_instance_id()
			var gap := _ground(foe.position - vine.position)
			if vine.struck.has(id) or not game.enemies.ranged_eligible(game, foe, INF):
				continue
			if gap.length_squared() > (float(stats.radius) + float(foe.radius)) ** 2:
				continue
			# The tips also reach slightly in front on the two lateral edges.
			if forward.dot(gap) > float(stats.aoe) + float(foe.radius):
				continue
			vine.struck[id] = true
			game.damage_enemy(foe, vine.harm * bracelet_damage_scale(game, foe), Vector3.ZERO, stats.part)
			if is_instance_valid(foe) and foe.hp > 0.0:
				var bleed: Dictionary = bleeds.get(id, {"pending": 0.0, "until_tick": 0.5})
				bleed.left = stats.bleed_duration
				bleed.dps = stats.bleed_dps
				bleed.part = stats.part
				bleeds[id] = bleed
		vine.life -= delta
		vine.scale.y = maxf(0.15, vine.life / float(stats.duration))
		if vine.life <= 0.0:
			vines.remove_at(i)
			vine.queue_free()


func _tick_bleeds(delta: float, game) -> void:
	for id in bleeds.keys():
		var foe = instance_from_id(id)
		if not is_instance_valid(foe) or foe.is_queued_for_deletion() or foe.hp <= 0.0:
			bleeds.erase(id)
			continue
		var bleed: Dictionary = bleeds[id]
		var span := minf(delta, bleed.left)
		bleed.pending += span * float(bleed.dps)
		bleed.left -= span
		bleed.until_tick -= span
		if bleed.until_tick <= 0.00001 or bleed.left <= 0.00001:
			if game.enemies.ranged_eligible(game, foe, INF):
				game.damage_enemy(foe, bleed.pending * bracelet_damage_scale(game, foe), Vector3.ZERO, bleed.part)
			bleed.pending = 0.0
			bleed.until_tick = 0.5
		if bleed.left <= 0.00001:
			bleeds.erase(id)


func _cast_wisps(game, target, stats: Dictionary) -> void:
	var origin: Vector3 = game.hero.position + Vector3.UP * 0.75
	var forward := _ground(target.position - origin).normalized()
	if forward.is_zero_approx():
		forward = Vector3.FORWARD
	for i in int(stats.count):
		var wisp := Wisp.new()
		wisp.mesh = fire_mesh
		wisp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var spread := (i - (int(stats.count) - 1) * 0.5) * 0.23
		wisp.heading = forward.rotated(Vector3.UP, spread)
		wisp.position = origin + wisp.heading * 0.16
		wisp.stats = stats
		wisp.harm = float(stats.damage)
		wisp.life = stats.duration
		wisp.distance_left = stats.range
		wisp.target_id = target.get_instance_id()
		add_child(wisp)
		wisps.append(wisp)
	game.casting = 0.23


func _retarget_wisp(game, wisp: Wisp):
	var best = null
	var best_sq := wisp.distance_left * wisp.distance_left
	for foe in game.enemies.nearby(game, wisp.position, wisp.distance_left):
		if wisp.struck.has(foe.get_instance_id()) or not game.enemies.ranged_eligible(game, foe, wisp.stats.range):
			continue
		var gap := _ground(foe.position - wisp.position)
		if gap.length_squared() <= best_sq:
			best_sq = gap.length_squared()
			best = foe
	return best


func _burst(game, wisp: Wisp) -> void:
	_area_hit(game, wisp.position, wisp.stats, wisp.harm, {})
	var flash := Field.new()
	flash.mesh = flash_mesh
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flash.position = _ground(wisp.position) + Vector3.UP * 0.14
	flash.stats = {"radius": wisp.stats.aoe}
	flash.life = 0.18
	add_child(flash)
	flashes.append(flash)


func _tick_wisps(delta: float, game) -> void:
	for i in range(wisps.size() - 1, -1, -1):
		var wisp := wisps[i]
		var foe = instance_from_id(wisp.target_id) if wisp.target_id != 0 else null
		if not is_instance_valid(foe) or not game.enemies.ranged_eligible(game, foe, wisp.stats.range):
			foe = _retarget_wisp(game, wisp)
			wisp.target_id = foe.get_instance_id() if foe != null else 0
		var distance := minf(float(wisp.stats.speed) * delta, wisp.distance_left)
		if foe != null:
			var gap := _ground(foe.position - wisp.position)
			if not gap.is_zero_approx():
				# Limit turn speed so a moving target visibly bends the trajectory.
				var turn := wrapf(atan2(gap.x, gap.z) - atan2(wisp.heading.x, wisp.heading.z), -PI, PI)
				wisp.heading = wisp.heading.rotated(Vector3.UP, clampf(turn, -8.0 * delta, 8.0 * delta))
		var start := wisp.position
		wisp.position += wisp.heading * distance
		wisp.rotation.y = atan2(wisp.heading.x, wisp.heading.z)
		wisp.distance_left -= distance
		wisp.life -= delta
		var spent := false
		if foe != null:
			var gap := _ground(foe.position - start)
			var along := clampf(wisp.heading.dot(gap), 0.0, distance)
			if (gap - wisp.heading * along).length_squared() <= (float(foe.radius) + 0.20) ** 2:
				wisp.struck[foe.get_instance_id()] = true
				_burst(game, wisp)
				spent = wisp.struck.size() > int(wisp.stats.pierce)
				wisp.target_id = 0
		if not spent and (wisp.distance_left <= 0.001 or wisp.life <= 0.0):
			if wisp.struck.is_empty():
				_burst(game, wisp)
			spent = true
		if spent:
			wisps.remove_at(i)
			wisp.queue_free()


# Vertex-coloured geometry keeps each effect to one unshaded draw surface.
func _surface() -> SurfaceTool:
	var surface := SurfaceTool.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(material)
	return surface


func _triangle(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	for point: Vector3 in [a, b, c]:
		surface.set_color(color)
		surface.add_vertex(point)


func _band(surface: SurfaceTool, a: Vector3, b: Vector3, edge: Vector3, color: Color) -> void:
	_triangle(surface, a - edge, a + edge, b + edge, color)
	_triangle(surface, a - edge, b + edge, b - edge, color)


func _add_ring(surface: SurfaceTool, outer: Color, inner: Color, flames: bool) -> void:
	for i in 36:
		var angle := TAU * i / 36.0
		var next := TAU * (i + 1) / 36.0
		var p := Vector3(sin(angle), 0.0, cos(angle))
		var q := Vector3(sin(next), 0.0, cos(next))
		_triangle(surface, p, p * 0.96, q, outer)
		_triangle(surface, q, p * 0.96, q * 0.96, outer)
		if i % 3 == 0:
			var center := (p + q) * 0.42
			var tip := center * 0.74 + Vector3.UP * (0.70 if flames else 0.01)
			_triangle(surface, p * 0.88, q * 0.88, tip, inner)


func _ring(outer: Color, inner: Color, flames: bool) -> ArrayMesh:
	var surface := _surface()
	_add_ring(surface, outer, inner, flames)
	return surface.commit()


func _lightning() -> ArrayMesh:
	var surface := _surface()
	var gold := Color("#edb554")
	var pearl := Color("#fff7cc")
	_add_ring(surface, gold, pearl, false)
	var spine := PackedVector3Array([Vector3(0.20, 4.6, 0.08), Vector3(-0.08, 3.2, 0),
		Vector3(0.08, 3.22, 0), Vector3(-0.12, 1.72, 0.16),
		Vector3(0.07, 1.78, 0), Vector3.ZERO])
	for i in range(spine.size() - 1):
		var a := spine[i]
		var b := spine[i + 1]
		_band(surface, a, b, Vector3.RIGHT * 0.065, gold)
		_band(surface, a + Vector3.BACK * 0.02, b + Vector3.BACK * 0.02, Vector3.RIGHT * 0.024, pearl)
	_band(surface, spine[3], Vector3(-0.35, 1.15, -0.22), Vector3.RIGHT * 0.028, gold)
	_band(surface, Vector3(-0.35, 1.15, -0.22), Vector3(-0.54, 0, -0.25), Vector3.RIGHT * 0.017, pearl)
	return surface.commit()


func _vine() -> ArrayMesh:
	var surface := _surface()
	var leaf := Color("#a9d76d")
	var stalk := Color("#547947")
	var thorn := Color("#f7bfab")
	for i in 36:
		var angle := lerpf(0.43 * PI, 1.57 * PI, i / 36.0)
		var next := lerpf(0.43 * PI, 1.57 * PI, (i + 1) / 36.0)
		var a := Vector3(sin(angle), 0.20 * sin(angle * 3.0), cos(angle))
		var b := Vector3(sin(next), 0.20 * sin(next * 3.0), cos(next))
		_band(surface, a, b, Vector3.UP * 0.075, stalk)
		_band(surface, a * 0.93, b * 0.93, Vector3.UP * 0.030, leaf)
		if i % 3 == 0:
			_triangle(surface, a, b, a * 1.06 + Vector3.UP * 0.35, thorn)
			_triangle(surface, a * 0.94, b * 0.94, b * 0.85 + Vector3.UP * 0.20, leaf)
	return surface.commit()


func _fire() -> ArrayMesh:
	var surface := _surface()
	var palette := [Color("#fff4a8"), Color("#ffc86e"), Color("#f89654"), Color("#ef7856"), Color("#ffc575")]
	for i in 5:
		var angle := TAU * i / 5.0
		var next := TAU * (i + 1) / 5.0
		var a := Vector3(sin(angle), cos(angle), 0.0) * 0.19
		var b := Vector3(sin(next), cos(next), 0.0) * 0.19
		_triangle(surface, a, b, Vector3(0, 0, 0.28), palette[i])
		_triangle(surface, b, a, Vector3(0, 0.15, -0.52), palette[(i + 1) % 5])
		if i % 2 == 0:
			_triangle(surface, a, b * 0.6, a * 1.55 + Vector3(0, 0.15, -0.40), palette[(i + 2) % 5])
	return surface.commit()

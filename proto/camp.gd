extends Node3D

signal struck(raid_wave: int, damage: float)

# Open Sanctuary Plaza (no walls/palisade):
# - Central Nexus (r = 1.2 m) with HP = 900; foes march here and strike it; 0 HP = defeat.
#   The Nexus fights back directly (firing arcane bolts at incoming foes).
# - Sanctuary ground ring (r = 18 m, floor rune boundary only): grants hero 3% max HP/s regen
#   and 25% incoming damage reduction while inside.
# - 4 Watchtowers on the northeast edge at r = 18 m (small collider r = 0.55 m <= 0.6 m, light harass range ~9.5 m).
# Together the Nexus + 4 Watchtowers solo-hold Waves 1-3 on Normal with >= 60% HP remaining.

const FieldMap := preload("res://field_map.gd")
const Waves := preload("res://waves.gd")
const ToonKit := preload("res://art/toon_kit.gd")
const Landmarks := preload("res://town_landmarks.gd")
const MODELS := "res://assets/third_party/kaykit_hexagon/"

const MAX_HP := 900.0
const RADIUS := FieldMap.NEXUS_RADIUS	# 1.2 m central Nexus obstacle
const SANCTUARY_RADIUS := FieldMap.SANCTUARY_RADIUS	# 18.0 m wall-less sanctuary buff zone
const SANCTUARY_REGEN_RATIO := 0.03	# 3% max HP per second while hero is inside sanctuary
const SANCTUARY_DAMAGE_REDUCTION := 0.25	# 25% less damage taken inside sanctuary
const TOWER_COLLIDER_RADIUS := FieldMap.TOWER_COLLIDER_RADIUS	# 0.55 m (<= 0.6 m)

const UNDER_ATTACK_SEC := 3.0
const FLASH_SEC := 0.16
const JOLT_SEC := 0.24

# Central Nexus direct attack (like Jaina defending the core)
const NEXUS_MUZZLE := Vector3(0.0, 2.75, 0.0)
const NEXUS_PERIOD := 0.55
const NEXUS_RANGE := 13.5
const NEXUS_DAMAGE := 28.0
const NEXUS_BOLT_SPEED := 30.0

# 4 outer Watchtowers (light harass at r = 18 m, range ~9.5 m)
const WATCHTOWER_PERIOD := 1.05
const WATCHTOWER_RANGE := 9.5
const WATCHTOWER_DAMAGE := 12.0
const WATCHTOWER_BOLT_SPEED := 26.0

class Watchtower:
	var local_uv: Vector2
	var world_pos: Vector3
	var muzzle_pos: Vector3
	var node: MeshInstance3D
	var bolt: MeshInstance3D
	var target: Node3D
	var reload := 0.4

var game
var hp := MAX_HP
var max_hp := MAX_HP
var waves = null
var clock := 0.0
var hit_at := -INF
var hits := 0
var flash_left := 0.0
var jolt_left := 0.0

var nexus_node := Node3D.new()
var nexus_flame: MeshInstance3D
var nexus_glow: MeshInstance3D
var nexus_crystal: MeshInstance3D
var nexus_mat: StandardMaterial3D
var nexus_ring: MeshInstance3D
var sanctuary_ring: MeshInstance3D
var sanctuary_runes: MultiMeshInstance3D

var bolt := MeshInstance3D.new()
var bolt_target: Node3D
var reload := 0.45
var shots := 0

var watchtowers: Array[Watchtower] = []
var watchtower_shots := 0


# Keep the defensive battery's shots per common raider stable as the two HP curves diverge.
func _defense_mult(target) -> float:
	if not target.has_method("is_common") or not target.is_common():
		return 1.0
	var rules: Dictionary = Waves.rules
	var wave: int = target.raid_wave
	var regular_hp := float(game.waves.raid_hp_scale(wave, false)) if wave > 0 and game != null and game.get("waves") != null else 1.0
	var elite_hp := float(game.waves.raid_hp_scale(wave, true)) * pow(float(rules.big_raid.elite_reinforce_hp_mult), target.reinforced_tier) if wave > 0 and game != null and game.get("waves") != null else 1.0
	return float(rules.common_combat.defense_base_mult) * regular_hp / elite_hp


func _ready() -> void:
	position = FieldMap.camp_world()
	basis = Basis(FieldMap.ACROSS_N, Vector3.UP, FieldMap.DOWN_N)
	_build_sanctuary_ring()
	_build_nexus()
	_build_nexus_bolt()
	_build_watchtowers()


func reset_defenses() -> void:
	hp = max_hp
	clock = 0.0
	hit_at = -INF
	hits = 0
	flash_left = 0.0
	jolt_left = 0.0
	reload = 0.45
	shots = 0
	watchtower_shots = 0
	bolt_target = null
	bolt.hide()
	bolt.transform = Transform3D.IDENTITY
	for i in watchtowers.size():
		var tower := watchtowers[i]
		tower.target = null
		tower.reload = 0.2 + float(i) * 0.18
		tower.bolt.hide()
		tower.bolt.transform = Transform3D.IDENTITY
	nexus_crystal.rotation = Vector3.ZERO
	_animate(0.0)


func _build_sanctuary_ring() -> void:
	# The ward is a field landmark in town and during expeditions.
	var torus := TorusMesh.new()
	torus.inner_radius = SANCTUARY_RADIUS - 0.18
	torus.outer_radius = SANCTUARY_RADIUS + 0.18
	torus.rings = 64
	torus.ring_segments = 6
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color("#69d7e4c8")
	torus.material = mat
	sanctuary_ring = MeshInstance3D.new()
	sanctuary_ring.name = "SanctuaryRing"
	sanctuary_ring.mesh = torus
	sanctuary_ring.scale = Vector3(1.0, 0.12, 1.0)
	sanctuary_ring.position = Vector3(0.0, 0.03, 0.0)
	sanctuary_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sanctuary_ring)

	# 8 subtle cardinal/diagonal rune stones flush with the floor along the 18 m ring
	var stone_mesh := CylinderMesh.new()
	stone_mesh.top_radius = 0.42
	stone_mesh.bottom_radius = 0.52
	stone_mesh.height = 0.06
	stone_mesh.radial_segments = 6
	var stone_mat := StandardMaterial3D.new()
	stone_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	stone_mat.albedo_color = Color("#efc576d0")
	stone_mesh.material = stone_mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = stone_mesh
	mm.instance_count = 8
	for i in 8:
		var a := TAU * float(i) / 8.0
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(cos(a) * SANCTUARY_RADIUS, 0.03, sin(a) * SANCTUARY_RADIUS)))
	sanctuary_runes = MultiMeshInstance3D.new()
	sanctuary_runes.name = "SanctuaryRunes"
	sanctuary_runes.multimesh = mm
	sanctuary_runes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sanctuary_runes)


func _build_nexus() -> void:
	nexus_node.name = "Nexus"
	add_child(nexus_node)

	Landmarks.wardstone(nexus_node)
	var crystal_mesh := Landmarks.ward_crystal()
	nexus_mat = StandardMaterial3D.new()
	nexus_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	nexus_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	nexus_mat.vertex_color_use_as_albedo = true
	nexus_mat.vertex_color_is_srgb = true
	nexus_mat.albedo_color = Color("#6be5d2")
	nexus_mat.albedo_texture = Landmarks.WARD_PAINT
	nexus_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	nexus_mat.next_pass = Landmarks.ward_glint()
	crystal_mesh.surface_set_material(0, nexus_mat)
	nexus_crystal = MeshInstance3D.new()
	nexus_crystal.name = "NexusCrystal"
	nexus_crystal.mesh = crystal_mesh
	nexus_crystal.position = Vector3(0.0, 2.25, 0.0)
	nexus_crystal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	nexus_node.add_child(nexus_crystal)
	# Visual planes are siblings so the town's wardstone ray does not pick empty halo pixels.
	nexus_flame = Landmarks.ward_flame(self)
	nexus_glow = Landmarks.ward_halo(self)
	sync_nexus_effects()

	# Ground ring outlining the 1.2 m Nexus footprint
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = RADIUS - 0.07
	ring_mesh.outer_radius = RADIUS + 0.07
	ring_mesh.rings = 24
	ring_mesh.ring_segments = 6
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.albedo_color = Color("#bd9c65")
	ring_mesh.material = rmat
	nexus_ring = MeshInstance3D.new()
	nexus_ring.mesh = ring_mesh
	nexus_ring.scale = Vector3(1.0, 0.2, 1.0)
	nexus_ring.position = Vector3(0.0, 0.04, 0.0)
	nexus_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	nexus_node.add_child(nexus_ring)


func _build_nexus_bolt() -> void:
	var shaft := BoxMesh.new()
	shaft.size = Vector3(0.14, 0.14, 0.72)
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color("#8ef5e4")
	shaft.material = glow
	bolt.mesh = shaft
	bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bolt.top_level = true
	bolt.visible = false
	bolt.name = "NexusBolt"
	add_child(bolt)


func _build_watchtowers() -> void:
	var tower_mesh := _mesh("camp_tower", true)
	var bolt_mesh := BoxMesh.new()
	bolt_mesh.size = Vector3(0.08, 0.08, 0.52)
	var bolt_mat := StandardMaterial3D.new()
	bolt_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bolt_mat.albedo_color = Color("#ffe39a")
	bolt_mesh.material = bolt_mat

	for i in FieldMap.WATCHTOWERS.size():
		var uv: Vector2 = FieldMap.WATCHTOWERS[i]
		var wt := Watchtower.new()
		wt.local_uv = uv
		wt.world_pos = FieldMap.world(uv)
		wt.muzzle_pos = wt.world_pos + Vector3(0.0, 2.2, 0.0)
		wt.reload = 0.2 + float(i) * 0.18
		if tower_mesh != null:
			var mi := MeshInstance3D.new()
			mi.name = "Watchtower_%d" % i
			mi.mesh = tower_mesh
			mi.position = Vector3(uv.x, 0.0, uv.y)
			mi.scale = Vector3.ONE * 0.62	# compact visual matching <= 0.6 m collider
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
			wt.node = mi
		var b := MeshInstance3D.new()
		b.name = "WatchtowerBolt_%d" % i
		b.mesh = bolt_mesh
		b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b.top_level = true
		b.visible = false
		add_child(b)
		wt.bolt = b
		watchtowers.append(wt)


func _mesh(id: String, inked: bool) -> ArrayMesh:
	var scene := load(MODELS + id + ".glb") as PackedScene
	if scene == null:
		return null
	var root := scene.instantiate()
	var meshes := root.find_children("*", "MeshInstance3D", true, false)
	var mesh: ArrayMesh = ToonKit.prop_mesh((meshes[0] as MeshInstance3D).mesh, inked) if not meshes.is_empty() else null
	root.free()
	return mesh


func take_damage(amount: float, _from := Vector3.INF, raid_wave := 0) -> void:
	if hp <= 0.0 or amount <= 0.0:
		return
	if game != null and game.has_method("enemy_damage_mult"):
		amount *= float(game.enemy_damage_mult())
	if game != null and game.has_method("stat"):
		amount *= maxf(0.0, 1.0 + float(game.stat("hearth_damage_taken_ratio_add")))
	if raid_wave > 0:
		amount *= game.waves.hearth_strike_mult(raid_wave)
	var was_under_attack := under_attack()
	hit_at = clock
	var lost := minf(hp, amount)
	_lose_health(amount)
	struck.emit(raid_wave, lost)
	if lost > 0.0 and not was_under_attack and not is_down() and game != null:
		var audio = game.get("audio")
		if audio != null:
			audio.av.route("warning.hearth_danger")


func spend_health(fraction: float) -> void:
	_lose_health(max_hp * fraction)


func _lose_health(amount: float) -> void:
	if hp <= 0.0 or amount <= 0.0:
		return
	hp = maxf(0.0, hp - amount)
	hits += 1
	flash_left = FLASH_SEC
	jolt_left = JOLT_SEC
	if hp <= 0.0 and game != null and game.has_method(&"camp_fell"):
		game.camp_fell()


func restore(fraction: float) -> void:
	if hp <= 0.0:
		return
	hp = minf(max_hp, hp + fraction * max_hp)


func under_attack() -> bool:
	return clock - hit_at < UNDER_ATTACK_SEC


func is_down() -> bool:
	return hp <= 0.0


func center() -> Vector3:
	return position


func in_sanctuary(world_pos: Vector3) -> bool:
	if is_down():
		return false
	return Vector2(world_pos.x - position.x, world_pos.z - position.z).length() <= SANCTUARY_RADIUS


# Smooth circular push-out only against the small central Nexus (r = 1.2 m)
# and the 4 small Watchtower pillars (r = 0.55 m). No walls anywhere.
func push_out(world_pos: Vector3, entity_radius: float) -> Vector3:
	var out := world_pos
	var c := position
	var dx := out.x - c.x
	var dz := out.z - c.z
	var min_n := RADIUS + entity_radius
	var d2 := dx * dx + dz * dz
	if d2 < min_n * min_n:
		var d := sqrt(d2)
		var dir := Vector2(dx / d, dz / d) if d > 0.0001 else Vector2(0.0, 1.0)
		out.x = c.x + dir.x * min_n
		out.z = c.z + dir.y * min_n
	var min_t := TOWER_COLLIDER_RADIUS + entity_radius
	var min_t2 := min_t * min_t
	for wt in watchtowers:
		var tx := out.x - wt.world_pos.x
		var tz := out.z - wt.world_pos.z
		var td2 := tx * tx + tz * tz
		if td2 < min_t2:
			var td := sqrt(td2)
			var tdir := Vector2(tx / td, tz / td) if td > 0.0001 else Vector2(1.0, 0.0)
			out.x = wt.world_pos.x + tdir.x * min_t
			out.z = wt.world_pos.z + tdir.y * min_t
	return out


func step(delta: float) -> void:
	clock += delta
	_animate(delta)
	_nexus_attack(delta)
	_watchtowers_attack(delta)
	_sanctuary_regen(delta)


func set_nexus_color(color: Color) -> void:
	nexus_mat.albedo_color = color
	sync_nexus_effects()


func sync_nexus_effects() -> void:
	nexus_flame.position = nexus_node.position + Vector3.UP * 1.84
	nexus_glow.position = nexus_node.position + nexus_crystal.position
	var visible_material := nexus_crystal.get_active_material(0) as StandardMaterial3D
	var glow_material := nexus_glow.material_override as ShaderMaterial
	glow_material.set_shader_parameter("ward_color", visible_material.albedo_color)
	var glint := visible_material.next_pass as ShaderMaterial
	glint.set_shader_parameter("ward_color", visible_material.albedo_color)


func _animate(delta: float) -> void:
	nexus_crystal.rotation.y += delta * 1.15
	nexus_crystal.position.y = 2.25 + sin(clock * 2.4) * 0.14
	var hp_ratio := hp / maxf(1.0, max_hp)
	var color := Color("#e26252") if hp_ratio <= 0.3 else Color("#6be5d2")
	if flash_left > 0.0 or jolt_left > 0.0:
		flash_left = maxf(0.0, flash_left - delta)
		jolt_left = maxf(0.0, jolt_left - delta)
		var k := jolt_left / JOLT_SEC
		var shake := sin((1.0 - k) * PI * 3.0) * k * 0.12
		nexus_node.position = Vector3(shake, 0.0, -shake * 0.5)
		color = color.lerp(Color.WHITE, clampf(flash_left / FLASH_SEC, 0.0, 1.0))
	else:
		nexus_node.position = Vector3.ZERO
	set_nexus_color(color)


func _nexus_attack(delta: float) -> void:
	if bolt.visible:
		_fly_nexus(delta)
	reload -= delta
	if reload > 0.0 or bolt.visible or game == null or is_down():
		return
	var target := _nearest_to(position, NEXUS_RANGE)
	if target == null:
		reload = 0.1
		return
	reload = NEXUS_PERIOD
	shots += 1
	bolt_target = target
	bolt.position = to_global(NEXUS_MUZZLE)
	bolt.visible = true


func _fly_nexus(delta: float) -> void:
	if not _live(bolt_target):
		bolt.visible = false
		bolt_target = null
		return
	var aim := bolt_target.position + Vector3.UP * 0.45
	var to := aim - bolt.position
	var travel := NEXUS_BOLT_SPEED * delta
	if to.length() <= travel:
		var push := Vector3(to.x, 0.0, to.z).normalized()
		bolt.visible = false
		var target := bolt_target
		bolt_target = null
		game.damage_from_field(target, NEXUS_DAMAGE * _defense_mult(target), push * 1.4, "wardstone", 0)
		return
	bolt.position += to * (travel / to.length())
	bolt.basis = Basis.looking_at(to, Vector3.UP)


func _watchtowers_attack(delta: float) -> void:
	if game == null or is_down():
		return
	for index in watchtowers.size():
		var wt := watchtowers[index]
		if wt.bolt.visible:
			if not _live(wt.target):
				wt.bolt.visible = false
				wt.target = null
			else:
				var aim := wt.target.position + Vector3.UP * 0.45
				var to := aim - wt.bolt.position
				var travel := WATCHTOWER_BOLT_SPEED * delta
				if to.length() <= travel:
					var push := Vector3(to.x, 0.0, to.z).normalized()
					wt.bolt.visible = false
					var t := wt.target
					wt.target = null
					game.damage_from_field(t, WATCHTOWER_DAMAGE * _defense_mult(t), push * 0.8, "watchtower", -1 - index)
				else:
					wt.bolt.position += to * (travel / to.length())
					wt.bolt.basis = Basis.looking_at(to, Vector3.UP)
		wt.reload -= delta
		if wt.reload > 0.0 or wt.bolt.visible:
			continue
		var enemy := _nearest_to(wt.world_pos, WATCHTOWER_RANGE)
		if enemy == null:
			wt.reload = 0.15
			continue
		wt.reload = WATCHTOWER_PERIOD
		watchtower_shots += 1
		wt.target = enemy
		wt.bolt.position = wt.muzzle_pos
		wt.bolt.visible = true


func _nearest_to(origin: Vector3, max_range: float) -> Node3D:
	var best: Node3D
	var best_d := max_range * max_range
	for enemy in game.pack:
		if not _live(enemy):
			continue
		if enemy.get("creep") != null and int(enemy.creep) >= 0 and enemy.get("goal") == &"idle":
			continue
		var d := Vector2(enemy.position.x - origin.x, enemy.position.z - origin.z).length_squared()
		if d <= best_d:
			best_d = d
			best = enemy
	return best


func _live(enemy) -> bool:
	return is_instance_valid(enemy) and not enemy.is_queued_for_deletion() and enemy.hp > 0.0


func _sanctuary_regen(delta: float) -> void:
	if game == null or is_down() or game.hp >= game.max_hp:
		return
	if game.has_method("hero_downed") and game.hero_downed():
		return
	if in_sanctuary(game.hero.position):
		game.hp = minf(game.max_hp, game.hp + game.max_hp * SANCTUARY_REGEN_RATIO * delta)

extends Node3D

const MAX_RANGED_REACH := 10.0
const Waves := preload("res://waves.gd")
const EnemyRoster := preload("res://mb/enemy_roster.gd")
const Creatures := preload("res://enemy_art.gd")
const ToonKit := preload("res://art/toon_kit.gd")
const AssetSlots := preload("res://art/asset_slots.gd")
const CrowdRenderer := preload("res://crowd_renderer.gd")
const FieldMap := preload("res://field_map.gd")
const Threat := preload("res://enemy_threat.gd")
const HERO_RADIUS := 0.36
const BOAR_HEAD_ROOM := 0.98
const CHALLENGE_FLASH_SEC := 0.65
const CHALLENGE_INK := preload("res://art/combat_library/challenge_ink.svg")
const DRY_INK := preload("res://art/combat_library/hunt_mark_dry.gdshader")
const GUARD_RING_SPACING := 1.46
const GUARD_FIRST_RING := 1.36
const GUARD_HEADROOM := 0.08
const BOAR_FALL_TIME := 0.49
const HIT_FLASH_TIME := 0.050
const ContactVfx := preload("res://art/combat_library/contact_vfx.gd")
const CELL_SIZE := 1.5
const GOLDEN_ANGLE := 2.39996323
const CHARGE_WARNING_REACH := 5.1
const LANE_HALF_WIDTH := .32
const CHARGE_WARNING_SHADER := preload("res://art/combat_library/charge_warning.gdshader")
const CHARGE_WARNING_PAINT := preload("res://art/combat_library/particles/charge_warning.png")
const MAX_WARNING_MASKS := 8
const SLASH_REACH := 4.0
const SLASH_HALF_ANGLE := PI / 3.0
const SLASH_TRAVEL_TIME := 0.34
const HURT_TIME := 0.12
const GAIT_EASE := 0.15
const SQUASH_TIME := 0.08
const FIELD_RADII := Vector2(8.8, 7.3)	# legacy helper constant
const RAIDER_EVERY := 5
const RAIDERS := 2
const HERO_CLEAR := 18.0
const VIEW_PAD := Vector3(0.9, 0.8, 2.2)
const RING_DEPTH := 0.8
const Camp := preload("res://camp.gd")
const LEGACY_CAMP_IDS := ["meadow/north", "meadow/northwest", "meadow/southwest", "meadow/south",
	"meadow/east", "meadow/southeast", "reedwood/nw_edge", "reedwood/nw_deep", "reedwood/north",
	"reedwood/northeast", "reedwood/southeast", "reedwood/south", "reedwood/sw_deep", "reedwood/sw_edge",
	"citadel/east", "citadel/south", "citadel/southwest", "citadel/southeast", "citadel/east_gate",
	"citadel/northwest", "citadel/north", "citadel/northeast", "den/0", "den/1", "den/2"]
const DEN_RESPAWN_SEC := 120.0
const DEN_GUARDS := 4
const DEN_GUARD_KINDS := ["briar_wolf", "horn_boar", "briar_wolf", "charging_stag", "horn_boar"]
const WILD_KINDS := ["horn_boar", "briar_wolf", "charging_stag", "horn_boar", "briar_wolf"]
var regions := preload("res://story_regions.gd").new()
const DEN_KINDS := ["briar_wolf", "horn_boar", "horn_boar"]
const DEN_NAMES := ["encounter.den_wolf", "encounter.den_boar", "encounter.den_boar"]
const WILD_LIMIT := 40
const ACTIVE_FOE_BUDGET := 96	# roaming hunters yield these slots to any incoming wave
const WILD_LEASH_M := 35.0
const WILD_RETREAT_M := 55.0
const CREEP_GEMS := 5
const CREEP_LEASH_M := 10.0	# idle creeps leash back to home; they never march on the camp
# Foe goal thresholds (see common2.txt).
const CAMP_AGGRO_M: float = Threat.RULES.raid_wake_radius_m
const IDLE_WAKE_M := 4.0	# &"idle" creep stays put until hero enters 4 m radius or damages it
const CAMP_STRIKE_SEC := 1.0
const OPENING_NO_DASH_SEC := 20.0	# no foe dashes during the first 20 s
const CHECKPOINT_FOE_FIELDS := ["position", "hp", "stats", "xp", "radius", "goal", "home", "creep",
	"member", "den", "den_chief", "wild", "wild_material_chance", "reinforced_tier", "spawn_gate",
	"raid_wave", "trail_site", "cooldown", "camp_cd"]

enum Mood { CHASE, WARN, DASH, SLASH, REST, ACTIVE }

class Foe extends Node3D:
	var hp: float
	var max_hp: float
	var health_bar_height := 1.5
	var radius: float
	var xp: int
	var body: Node3D
	var hit_pivot: Node3D
	var hit_direction := Vector3.ZERO
	var hit_weight := 0.0
	var hit_age := 0.0
	var hold_hit_until_recovery := false
	var flash_left := 0.0
	var render_pulses := false
	var fall_age := -1.0
	var fall_heading := Vector3.ZERO
	var base_scale := Vector3.ONE
	var recoil := Vector3.ZERO
	var shoved := Vector3.ZERO	# knockback distance still to travel
	var squash := 0.0
	var kind: String
	var stats: Dictionary
	var fx := CrowdRenderer.Fx.new()
	var force_mark: Sprite3D
	var mark_until := 0.0
	var hurt := 0.0:
		set(value):
			hurt = value
			if not render_pulses:
				# Headless simulation exposes the per-instance signal on sim ticks.
				fx.flash = smoothstep(0.35, 1.0, value / HURT_TIME)
			elif value >= HURT_TIME:
				flash_left = HIT_FLASH_TIME
				fx.flash = 1.0
				set_process(true)

	func _ready() -> void:
		render_pulses = DisplayServer.get_name() != "headless"
		set_process(false)

	func figure_with_flinch(figure: Node3D) -> Node3D:
		var pose := Node3D.new()
		pose.transform = figure.transform
		for key in figure.get_meta_list():
			pose.set_meta(key, figure.get_meta(key))
		figure.transform = Transform3D.IDENTITY
		pose.add_child(figure)
		hit_pivot = figure
		return pose

	func flinch(direction: Vector3, weight: float, hold: float, hold_recovery := false) -> void:
		if hit_pivot == null or (hold_hit_until_recovery and mood == Mood.REST and not hold_recovery):
			return
		hit_direction = direction.normalized()
		hit_weight = weight
		hit_age = 0.0 if hold_recovery else -hold
		hold_hit_until_recovery = hold_recovery
		_apply_flinch(1.0)
		set_process(true)

	func fall() -> void:
		lane.hide()
		fall_age = 0.0
		fall_heading = hit_direction if hit_weight > 0.0 else -body.basis.z.normalized()
		hurt = HURT_TIME
		fx.amp = 0.0
		set_process(true)

	func _process(delta: float) -> void:
		if render_pulses:
			fx.flash = smoothstep(0.0, HIT_FLASH_TIME, flash_left)
			flash_left = maxf(0.0, flash_left - delta)
		if fall_age >= 0.0:
			fall_age += delta
			var drop := smoothstep(0.025, 0.26, fall_age)
			var center := Vector3.UP * 0.56
			var roll_axis := body.basis.z.slide(Vector3.UP).normalized()
			var tilt := Basis(roll_axis, drop * 1.48)
			var pose := Transform3D(tilt, center - tilt * center + fall_heading * (0.32 * drop)
				- Vector3.UP * (0.19 * drop + 0.55 * smoothstep(0.33, BOAR_FALL_TIME, fall_age)))
			hit_pivot.transform = body.transform.affine_inverse() * pose * body.transform
			if fall_age >= BOAR_FALL_TIME:
				queue_free()
			return
		if hit_weight > 0.0 and (not hold_hit_until_recovery or mood != Mood.REST):
			hold_hit_until_recovery = false
			hit_age += delta
			# Hold the contact pose, then let it settle as the blade recovers.
			var settle := smoothstep(0.0, 0.13, hit_age)
			_apply_flinch(1.0 - settle)
			if settle >= 1.0:
				hit_weight = 0.0
		if hit_weight == 0.0 and (not render_pulses or fx.flash == 0.0):
			set_process(false)

	func _apply_flinch(amount: float) -> void:
		var push := amount * hit_weight
		if push <= 0.0:
			hit_pivot.transform = Transform3D.IDENTITY
			return
		var tilt := Basis.from_euler(Vector3(hit_direction.z, 0.0, -hit_direction.x) * (0.22 * push))
		var recoil_pose := Transform3D(tilt, hit_direction * (0.13 * push))
		# Apply the hit in the foe's space while leaving the gait on its own node.
		hit_pivot.transform = body.transform.affine_inverse() * recoil_pose * body.transform

	var art_player: AnimationPlayer
	var art_idle: StringName
	var art_walk: StringName
	var art_warning: StringName
	var art_contact := 0.0
	var stride := 0.0
	var gait: Dictionary
	var phase := 0.0
	var mood := Mood.CHASE
	var windup_left := 0.0
	var charge_left := 0.0
	var cooldown := 0.0
	var camp_cd := 0.0
	var line := Vector3.FORWARD
	var lane: MeshInstance3D
	var warning_paint: ShaderMaterial
	var attack_hit := false
	var melee_attack := false
	var active_left := 0.0
	var warning_last_draw := -1
	var stagger_left := 0.0
	var stagger_immunity := 0.0
	var elite := false
	var rush := false
	var creep := -1	# outer creep pack index; outside wave quota & segment target
	var member := -1
	var den := -1
	var den_chief := false
	var wild := false
	var wild_material_chance := 0.0
	var reinforced_tier := 0
	var spawn_gate := -1
	var raid_wave := 0
	var trail_site := -1
	var gear_target_id := -1
	var ring: MeshInstance3D
	var threat: Threat
	var attack_target := Threat.HERO
	var goal := &"hero"	# &"hero" | &"camp" | &"idle"
	var home := Vector3.ZERO

	func is_common() -> bool:
		return not elite and not den_chief

class Bolt extends MeshInstance3D:
	var velocity: Vector3
	var damage: float
	var remaining: float
	var aim_camp := false
	var raid_wave := 0
	var attacker: WeakRef
	var target := Threat.HERO

var buckets := {}
var occupied_cell := {}
var largest_radius := 0.0
var segments: Array = []
var crowd := CrowdRenderer.new()
var _guard_id := 0
var _guard_radius := GUARD_FIRST_RING
var _guard_wolves: Array[Foe] = []
var _guard_slots: Dictionary[Foe, Vector3] = {}
var spawn_in := 0.0
var seg_index := 0
var rushes: Array = []
var rush_gate: Array = []
var rush_in := 0.0
var rush_alive := 0
var elites: Array = []
var elites_done := {}
var elite_ring: TorusMesh
var elite_gold: StandardMaterial3D
var serial := 0
var segment_spawns := 0
var dash_locked := false
var creep_alive := PackedInt32Array()
var native_roster := false
var creep_due := PackedFloat32Array()
var creep_opened: Array[bool] = []
var creep_opened_at := PackedFloat32Array()
signal den_banner(title_key: String, subtitle_key: String)
# A sleeping site's surviving members retain their HP and identities off screen.
var active_outer := {}
var sleeping_members := {}
var announced_dens := {}
var wild_charge := 0.0
var wild_rng := RandomNumberGenerator.new()
var now := 0.0
var bolts: Array[Bolt] = []
var allied_positions := {}
var lane_mesh: ArrayMesh
var charge_mesh: ArrayMesh
var painted_warnings: Array[MeshInstance3D] = []
var warning_shapes: Dictionary[Mesh, Vector2] = {}
var melee_mesh: ArrayMesh
var combat: Dictionary
# Each entry reserves an attack through its warning and active phase; value marks a charge.
var attacking: Dictionary[int, bool] = {}
var blast_mesh: ArrayMesh
var fan_mesh: ArrayMesh
var wave_mesh: ArrayMesh
var bolt_mesh: SphereMesh
var health_bar_heights := {}


func _init() -> void:
	add_child(crowd)


func start(game) -> void:
	combat = game.enemies_data._combat
	attacking.clear()
	_guard_wolves.clear()
	_guard_slots.clear()
	painted_warnings.clear()
	var table: Dictionary = game.read_table("spawns")
	segments = table.segments
	rushes = table.get("rushes", [])
	rush_gate.clear()
	rush_gate.resize(rushes.size())
	rush_gate.fill(-1)
	elites = game.read_table("encounters").get("elites", [])
	elites_done.clear()
	seg_index = 0
	rush_in = 0.0
	lane_mesh = _make_lane()
	charge_mesh = _make_charge_decal()
	var melee_half_angle := deg_to_rad(float(combat.melee_half_angle_deg))
	melee_mesh = _make_sector(melee_half_angle, 0.0)
	blast_mesh = _make_sector(PI)
	fan_mesh = _make_sector(SLASH_HALF_ANGLE)
	warning_shapes = {
		charge_mesh: Vector2(0.0, LANE_HALF_WIDTH),
		melee_mesh: Vector2(melee_half_angle, 0.0),
		blast_mesh: Vector2(PI, .002),
		fan_mesh: Vector2(SLASH_HALF_ANGLE, .002),
	}
	wave_mesh = _make_sector(SLASH_HALF_ANGLE, .84, Color("#9e66ad43"), Color("#f4c3fff7"))
	bolt_mesh = SphereMesh.new()
	bolt_mesh.radius = .17
	bolt_mesh.height = .34
	bolt_mesh.radial_segments = 7
	bolt_mesh.rings = 3
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color("#69e1ed")
	bolt_mesh.material = glow
	var opening: Dictionary = segments.front()
	if game.get("waves") != null:
		dash_locked = true
	else:
		dash_locked = false
		for count in int(opening.target_concurrent_enemies):
			var foe := _spawn(game, _pick(opening.enemy_weights, game.rng), true)
			_note_wave_spawn(game, foe)
	spawn_in = opening.spawn_interval_sec
	announced_dens.clear()
	wild_charge = 0.0
	wild_rng.seed = game.rng.seed ^ 0x527156
	_reset_hunting_grounds(game)


func _reset_hunting_grounds(game) -> void:
	native_roster = EnemyRoster.enabled(game)
	active_outer.clear()
	sleeping_members.clear()
	var spot_count := 0
	if game.get("waves") != null:
		spot_count = FieldMap.CREEP_SPOTS.size() + FieldMap.CHIEF_DENS.size()
	creep_alive.resize(spot_count)
	creep_alive.fill(0)
	creep_due.resize(spot_count)
	creep_due.fill(-1.0)
	creep_opened.resize(spot_count)
	creep_opened.fill(false)
	creep_opened_at.resize(spot_count)
	creep_opened_at.fill(-INF)
	open_new_hunting_grounds(game)


func _can_spawn_wave(game) -> bool:
	var waves = game.get("waves")
	return waves == null


func _note_wave_spawn(_game, _foe: Foe) -> void:
	pass


# Enemies from the raid gate retain their origin through reinforcement and save/resume.
func spawn_timed_wave_foe(game, kind: String, _gate: int) -> Foe:
	_make_wave_room(game)
	var foe := _spawn(game, kind, false, _gate_point(game))
	foe.goal = &"camp"
	foe.spawn_gate = FieldMap.RAID_GATE_ID
	_apply_raid_roster(game, foe)
	_apply_wave_strength(game, foe)
	return foe


func spawn_wave_elites(game, _gate: int, count: int, kind := "briar_wolf") -> void:
	var row := {"kind": kind, "scale_mult": 1.45, "hp_mult": Waves.rules.big_raid.elites_hp_mult, "damage_mult": Waves.rules.big_raid.elites_damage_mult, "speed_mult": 1.05}
	for _i in count:
		_make_wave_room(game)
		var foe := _spawn_elite(game, row)
		foe.spawn_gate = FieldMap.RAID_GATE_ID
		_apply_raid_roster(game, foe)
		_apply_wave_strength(game, foe)


func _apply_raid_roster(game, foe: Foe) -> void:
	var row: Dictionary = game.waves.current_plan().get("native_raider", {})
	if row.is_empty():
		return
	var values := EnemyRoster.stats(row.unit, 0, EnemyRoster.upgrade_step(game))
	EnemyRoster.apply_foe(foe, values, int(row.xp_each), int(row.bounty_each))
	if foe.elite:
		foe.hp *= float(Waves.rules.big_raid.elites_hp_mult)
		foe.max_hp = foe.hp
		for key: String in foe.stats:
			if key.ends_with("_damage"):
				foe.stats[key] *= float(Waves.rules.big_raid.elites_damage_mult)


func _apply_wave_strength(game, foe: Foe) -> void:
	var waves = game.get("waves")
	if waves != null:
		foe.raid_wave = waves.wave
		var hp_scale: float = waves.raid_hp_scale(waves.wave, foe.elite)
		if foe.stats.has("native"):
			hp_scale *= Waves.difficulty_hp_scale(waves.wave, game.enemy_growth_mult())
		foe.hp = roundf(foe.hp * hp_scale)
		foe.max_hp = roundf(foe.max_hp * hp_scale)
		_reinforce_foe(foe, waves.reinforce_tier)


func _reinforce_foe(foe: Foe, tier: int) -> void:
	if tier <= foe.reinforced_tier:
		return
	var steps := tier - foe.reinforced_tier
	foe.reinforced_tier = tier
	var dmg_mult := pow(1.15, float(mini(4, tier) - mini(4, tier - steps)))
	if foe.elite:
		var hp_mult := pow(float(Waves.rules.big_raid.elite_reinforce_hp_mult), steps)
		foe.hp = roundf(foe.hp * hp_mult)
		foe.max_hp = roundf(foe.max_hp * hp_mult)
	foe.stats = foe.stats.duplicate()
	for key: String in foe.stats:
		if key.ends_with("_damage") or key == "contact_damage":
			foe.stats[key] = float(foe.stats[key]) * dmg_mult


func apply_reinforcement(game, tier: int) -> void:
	for foe in game.pack:
		if foe is Foe and foe.hp > 0.0 and foe.creep < 0 and foe.trail_site < 0 and not foe.wild:
			_reinforce_foe(foe, tier)


func open_new_hunting_grounds(game) -> void:
	for spot in creep_opened.size():
		var centre := _site_position(spot)
		if creep_opened[spot] or not regions.allows(centre):
			continue
		if spot < FieldMap.CREEP_SPOTS.size():
			var site: Dictionary = FieldMap.creep_sites[spot]
			if site.region != regions.index_at(centre) or not FieldMap.creep_site_is_clear(
					centre, FieldMap.creep_footprint(spot), Camp.WATCHTOWER_RANGE):
				continue
		creep_opened[spot] = true
		creep_opened_at[spot] = float(game.elapsed)
		if native_roster and spot < FieldMap.CREEP_SPOTS.size():
			creep_due[spot] = _next_native_refill(spot, float(game.elapsed))
		else:
			creep_alive[spot] = _site_capacity(spot)


func open_borg_entry_camps() -> void:
	for spot in FieldMap.INNER_SPOT_COUNT:
		if creep_opened[spot] and FieldMap.creep_tier(spot) == 1:
			creep_due[spot] = -1.0
			creep_alive[spot] = _site_capacity(spot)


func wave_alive_count(game) -> int:
	var n := 0
	for foe in game.pack:
		if foe is Foe and foe.hp > 0.0 and foe.creep < 0 and foe.trail_site < 0 and not foe.wild:
			n += 1
	return n


func raid_active(game, wave: int) -> bool:
	for foe in game.pack:
		if foe is Foe and foe.raid_wave == wave and foe.hp > 0.0:
			return true
	return false


func checkpoint_pack(game, clear_enemies: bool) -> Dictionary:
	var foes: Array = []
	for foe in game.pack:
		if not foe is Foe or foe.hp <= 0.0 or foe.has_meta("companion_trial"):
			continue
		if clear_enemies and foe.creep < 0 and foe.trail_site < 0 and foe.raid_wave <= 0:
			continue
		var row := {"kind": foe.kind, "elite": foe.elite, "max_hp": foe.max_hp, "gear_target_id": foe.gear_target_id}
		for key in CHECKPOINT_FOE_FIELDS:
			row[key] = foe.get(key)
		foes.append(row)
	var site_ids := _site_ids()
	return {"foes": foes, "dormant": sleeping_members.duplicate(true), "site_ids": site_ids}


func _site_ids() -> Array:
	var ids := FieldMap.creep_sites.map(func(site): return site.id)
	for index in FieldMap.CHIEF_DENS.size():
		ids.append("den/%d" % index)
	return ids


func restore_checkpoint_pack(game, state: Dictionary, clear_enemies: bool) -> void:
	var next_serial := serial
	# Reserve saved IDs before assigning any missing IDs in a legacy checkpoint.
	for row: Dictionary in state.foes:
		next_serial = maxi(next_serial, int(row.get("gear_target_id", -1)) + 1)
	serial = next_serial
	for foe in game.pack.duplicate():
		if foe is Foe:
			_remove_quietly(game, foe)
	var saved_due := creep_due.duplicate()
	var saved_opened_at := creep_opened_at.duplicate()
	var saved_active := active_outer.duplicate()
	_reset_hunting_grounds(game)
	var previous_ids: Array = state.get("site_ids", LEGACY_CAMP_IDS)
	var current_ids := _site_ids()
	var remap := {}
	for spot in creep_opened.size():
		if not creep_opened[spot]:
			continue
		var previous := previous_ids.find(current_ids[spot])
		if previous < 0 or previous >= saved_due.size():
			continue
		remap[previous] = spot
		if is_finite(saved_opened_at[previous]):
			creep_opened_at[spot] = saved_opened_at[previous]
		creep_due[spot] = saved_due[previous]
		if state.dormant.has(previous):
			var members: Dictionary = state.dormant[previous].duplicate()
			for member in members.keys():
				if member >= _site_capacity(spot):
					members.erase(member)
			sleeping_members[spot] = members
			creep_alive[spot] = members.size()
		elif saved_active.has(previous) and state.has("site_ids"):
			active_outer[spot] = true
			creep_alive[spot] = 0
		elif creep_due[spot] >= 0.0:
			creep_alive[spot] = 0
	for row: Dictionary in state.foes:
		var spot: int = remap.get(row.creep, -1)
		if int(row.creep) >= 0 and (spot < 0 or int(row.member) >= _site_capacity(spot)):
			continue
		if clear_enemies and spot < 0 and int(row.trail_site) < 0 and int(row.raid_wave) <= 0:
			continue
		var foe := _spawn(game, row.kind, false, row.position)
		if row.elite:
			# The saved collider already includes the elite scale.
			_elite_look(foe, float(row.radius) / foe.radius)
		for key in CHECKPOINT_FOE_FIELDS:
			foe.set(key, row[key])
		if spot >= 0:
			foe.creep = spot
			if not active_outer.has(spot):
				active_outer[spot] = true
				sleeping_members.erase(spot)
				creep_alive[spot] = 0
			creep_alive[spot] += 1
		foe.max_hp = maxf(foe.hp, float(row.get("max_hp", foe.max_hp)))
		var saved_id := int(row.get("gear_target_id", -1))
		if saved_id >= 0:
			foe.gear_target_id = saved_id
		# Pre-MB checkpoints need fresh IDs for restored foes.
		next_serial = maxi(next_serial, foe.gear_target_id + 1)
	serial = next_serial


func _spawn(game, kind: String, opening := false, at := Vector3.INF) -> Foe:
	var stats: Dictionary = game.enemies_data[kind]
	var point := Vector3.ZERO
	var camp = game.get("camp")
	var min_camp := FieldMap.CAMP_RADIUS + float(stats.collider_radius_m) + 1.2
	for attempt in (0 if at.is_finite() else 12):
		var angle: float = serial * GOLDEN_ANGLE + attempt * .84 + game.rng.randf_range(-.18, .18)
		var ring: float = game.rng.randf_range(.64, .88) if opening else game.rng.randf_range(.94, 1.04)
		point = Vector3(cos(angle) * 8.45 * ring, 0, sin(angle) * 7.0 * ring)
		if camp != null and point.distance_to(camp.center()) < min_camp:
			point = camp.center() + Vector3(cos(angle), 0.0, sin(angle)) * (min_camp + game.rng.randf_range(0.3, 1.8))
		if point.distance_squared_to(game.hero.position) >= HERO_CLEAR:
			break
	if at.is_finite():
		point = at
	var foe := Foe.new()
	foe.kind = kind
	foe.gear_target_id = serial
	foe.stats = stats
	foe.hp = float(stats.hp)
	if game.has_method("enemy_growth_mult"):
		var g_mult: float = float(game.enemy_growth_mult())
		if not is_equal_approx(g_mult, 1.0):
			var scale_hp := Waves.difficulty_hp_scale(_wave_now(game), g_mult)
			foe.hp = maxf(1.0, roundf(foe.hp * scale_hp))
	foe.max_hp = foe.hp
	foe.radius = stats.collider_radius_m
	foe.xp = roundi(stats.xp_drop)
	foe.phase = fmod(serial * GOLDEN_ANGLE, TAU)
	foe.body = foe.figure_with_flinch(Creatures.figure(kind))
	foe.base_scale = foe.body.scale
	_dress(foe)
	ToonKit.budget_ink(foe.body)
	foe.lane = MeshInstance3D.new()
	foe.lane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	foe.lane.visible = false
	foe.lane.position.y = .054
	foe.add_child(foe.lane)
	foe.add_child(foe.body)
	add_child(foe)
	foe.position = point
	game.add_shadow(foe, Vector3(foe.radius * 1.16, 1.0, foe.radius * .92))
	var facing: Vector3 = game.hero.position - point
	foe.body.rotation.y = atan2(facing.x, facing.z)
	crowd.track(foe.body, foe.fx)
	game.pack.append(foe)
	track(foe)
	serial += 1
	return foe


func _dress(foe: Foe) -> void:
	var gait: Dictionary = {}
	if foe.body.has_meta("imported_toon_model") and not AssetSlots.procedural_models:
		gait = AssetSlots.slot(foe.kind).get("gait", {})
	ToonKit.enemy_figure(foe.body, foe.kind, gait)
	ToonKit.mark_actor(foe.body)
	foe.gait = gait
	foe.stride = float(gait.stride_m) if gait.has("stride_m") else 0.0
	foe.fx.phase = foe.phase
	_bind_figure_motion(foe)
	var model_key := "%s:%s" % [foe.kind, AssetSlots.procedural_models]
	if not health_bar_heights.has(model_key):
		var height := _figure_top(foe.body, Transform3D.IDENTITY) + 0.22
		if foe.body.has_meta("imported_toon_model") and not AssetSlots.procedural_models:
			height = float(AssetSlots.slot(foe.kind).get("bar_height_m", height))
		health_bar_heights[model_key] = height
	foe.health_bar_height = health_bar_heights[model_key]


func _figure_top(node: Node3D, parent_transform: Transform3D) -> float:
	var pose := parent_transform * node.transform
	var top: float = (pose * node.get_aabb()).end.y if node is MeshInstance3D and node.mesh else 0.0
	for child in node.get_children():
		if child is Node3D:
			top = maxf(top, _figure_top(child, pose))
	return top


func refresh_models(pack: Array) -> void:
	for unit in pack:
		if not unit is Foe:
			continue
		var previous: Node3D = unit.body
		if previous.get_meta("model_source", "") == AssetSlots.model_path(unit.kind):
			continue
		var next: Node3D = unit.figure_with_flinch(Creatures.figure(unit.kind))
		var scale_ratio: Vector3 = previous.scale / unit.base_scale
		unit.base_scale = next.scale
		next.position = previous.position
		next.rotation = previous.rotation
		next.scale *= scale_ratio
		next.visible = previous.visible
		previous.free()
		unit.body = next
		_dress(unit)
		ToonKit.budget_ink(next)
		unit.add_child(next)
		crowd.track(next, unit.fx)
	crowd.refresh()


func _bind_figure_motion(foe: Foe) -> void:
	foe.art_player = null
	if not foe.body.has_meta("imported_toon_model") or AssetSlots.procedural_models:
		return
	var slot := AssetSlots.slot(foe.kind)
	var clips: Dictionary = slot.get("clips", {})
	if clips.is_empty():
		return
	var player := foe.body.find_child("AnimationPlayer", true, false) as AnimationPlayer
	foe.art_idle = StringName(clips.idle)
	foe.art_walk = StringName(clips.walk)
	foe.art_warning = StringName(clips.warning)
	for clip in [foe.art_idle, foe.art_walk]:
		player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	foe.art_contact = float(slot.get("warning_contact_sec", player.get_animation(foe.art_warning).length))
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	foe.art_player = player
	player.play(foe.art_idle)
	# During spawn or a visual switch the player may not have entered the tree yet.
	if player.is_inside_tree():
		player.advance(0.0)


func _step_figure_motion(foe: Foe, delta: float, before: Vector3, was_warning: bool) -> void:
	var player := foe.art_player
	if player == null:
		return
	if foe.mood == Mood.WARN:
		if player.current_animation == foe.art_warning and was_warning:
			player.advance(delta)
		return
	# Reach contact on the same simulation tick that removes the warning.
	if player.current_animation == foe.art_warning and player.is_playing() and foe.mood != Mood.CHASE:
		player.advance(delta)
		return
	var moving := foe.mood == Mood.CHASE and foe.stagger_left <= 0.0 and foe.position.distance_squared_to(before) > .000001
	var clip := foe.art_walk if moving else foe.art_idle
	if player.current_animation != clip:
		player.play(clip, .08)
	player.advance(delta)


func _pick(weights: Dictionary, rng: RandomNumberGenerator) -> String:
	var total := 0.0
	for weight: float in weights.values():
		total += weight
	var draw := rng.randf() * total
	for kind: String in weights:
		draw -= float(weights[kind])
		if draw <= 0.0:
			return kind
	return weights.keys().back()


func _segment_at(time: float) -> Dictionary:
	if seg_index >= segments.size() or time < float(segments[seg_index].start_sec):
		seg_index = 0
	while seg_index < segments.size() - 1 and time >= float(segments[seg_index].end_sec):
		seg_index += 1
	return segments[seg_index]


func _spawn_due(delta: float, game, count: int) -> void:
	if segments.is_empty():
		return
	var seg_time := float(game.elapsed)
	var segment := _segment_at(seg_time)
	if seg_time < segment.start_sec or seg_time >= segment.end_sec:
		return
	var room := int(segment.target_concurrent_enemies) - count
	spawn_in -= delta
	if room <= 0:
		spawn_in = maxf(0.0, spawn_in)
		return
	while spawn_in <= .000001 and room > 0:
		if not _can_spawn_wave(game):
			spawn_in = 0.0
			return
		var foe := _spawn_segment_foe(game, _pick(segment.enemy_weights, game.rng))
		_note_wave_spawn(game, foe)
		room -= 1
		spawn_in += float(segment.spawn_interval_sec)
	if room == 0:
		spawn_in = maxf(0.0, spawn_in)


# Segment spawns: 40% raiders from an open gate bound for the camp, 60% off-screen hunters.
func _spawn_segment_foe(game, kind: String) -> Foe:
	var raider := segment_spawns % RAIDER_EVERY < RAIDERS
	segment_spawns += 1
	if raider:
		var foe := _spawn(game, kind, false, _gate_point(game))
		foe.goal = &"camp"
		return foe
	return _spawn(game, kind, false, _hunter_point(game))


func _wave_now(game) -> int:
	var waves = game.get("waves")
	if waves != null:
		return clampi(int(waves.wave), 1, 3)
	return 1 + int(game.elapsed >= 120.0) + int(game.elapsed >= 240.0)


func _gate_point(game) -> Vector3:
	var entry := FieldMap.RAID_ENTRY.grow(-1.4)
	var uv := Vector2(game.rng.randf_range(entry.position.x, entry.end.x),
		game.rng.randf_range(entry.position.y, entry.end.y))
	return FieldMap.world(uv)


func view_window(game) -> Vector3:
	var half := FieldMap.BASE_ORTHO_HEIGHT * 0.5
	var camera := game.get("camera") as Camera3D
	if camera != null:
		half = camera.size * 0.5
	var aspect := 16.0 / 9.0
	if game.is_inside_tree():
		var view: Vector2 = game.get_viewport().get_visible_rect().size
		aspect = maxf(aspect, view.x / maxf(1.0, view.y))
	var depth := half * FieldMap.GROUND_STRETCH
	return Vector3(half * aspect, depth + FieldMap.GROUND_AIM, depth - FieldMap.GROUND_AIM) + VIEW_PAD


func on_screen(l: Vector2, focus: Vector2, window: Vector3) -> bool:
	return absf(l.x - focus.x) < window.x and l.y > focus.y - window.y and l.y < focus.y + window.z


func _hunter_point(game) -> Vector3:
	var focus: Vector2 = FieldMap.local(FieldMap.camera_focus(game.hero.position))
	var camera := game.get("camera") as Camera3D
	if camera != null and camera.is_inside_tree() and camera.current:
		focus = FieldMap.local(camera.global_position - FieldMap.CAMERA_OFFSET)
	var window := view_window(game)
	var low := focus - Vector2(window.x, window.y)
	var high := focus + Vector2(window.x, window.z)
	var bounds := FieldMap.BOUNDS.grow(-FieldMap.HERO_MARGIN)
	if regions.count == 1:
		bounds = FieldMap.MEADOW.grow(-FieldMap.HERO_MARGIN)
	var lo := low.max(bounds.position)
	var hi := high.min(bounds.end)
	var span := Vector4(
		hi.y - lo.y if low.x >= bounds.position.x else 0.0, hi.y - lo.y if high.x <= bounds.end.x else 0.0,
		hi.x - lo.x if low.y >= bounds.position.y else 0.0, hi.x - lo.x if high.y <= bounds.end.y else 0.0).max(Vector4.ZERO)
	var total := span.x + span.y + span.z + span.w
	if total > 0.0:
		var pick: float = game.rng.randf() * total
		var depth: float = game.rng.randf() * RING_DEPTH
		var l: Vector2
		if pick < span.x:
			l = Vector2(low.x - depth, lo.y + pick)
		elif pick < span.x + span.y:
			l = Vector2(high.x + depth, lo.y + pick - span.x)
		elif pick < span.x + span.y + span.z:
			l = Vector2(lo.x + pick - span.x - span.y, low.y - depth)
		else:
			l = Vector2(lo.x + pick - span.x - span.y - span.z, high.y + depth)
		var point := l.clamp(bounds.position, bounds.end)
		if regions.allows(point):
			return FieldMap.world(point)
	return _gate_point(game)


func creep_tier(spot: int) -> Dictionary:
	return FieldMap.creep_sites[spot].band


func creep_refill_left(spot: int, elapsed: float) -> float:
	return maxf(0.0, creep_due[spot] - elapsed)


func _site_capacity(spot: int) -> int:
	if spot >= FieldMap.CREEP_SPOTS.size():
		return DEN_GUARDS + 1
	return mini(int(FieldMap.creep_rules.mb.cap), FieldMap.hunt_count(spot)) if native_roster else FieldMap.hunt_count(spot)


func _native_camp(spot: int, region: String) -> Dictionary:
	var zone: Dictionary = EnemyRoster.TABLE.regions[region]
	var site_id: String = FieldMap.creep_sites[spot].id.get_slice("/", 1)
	var index: int = int(FieldMap.creep_rules.mb.reference_index[region][site_id])
	return zone.camps[index]


func _camp_reference(spot: int, chief: bool) -> Dictionary:
	var area: int = regions.index_at(_site_position(spot))
	var region: String = regions.rows[area].id
	if spot < FieldMap.CREEP_SPOTS.size():
		return _native_camp(spot, region)
	var zone: Dictionary = EnemyRoster.TABLE.regions[region]
	if chief:
		return zone.leaders[0] if region == "meadow" else zone.small_boss
	return zone.camps[0]


func _next_native_refill(spot: int, elapsed: float) -> float:
	var rule: Dictionary = FieldMap.creep_rules.mb
	var first := float(rule.first_sec)
	var interval := float(rule.interval_sec)
	var cycle := maxi(1, floori((elapsed - first) / interval) + 2)
	var group: String = _camp_reference(spot, false).regen_group
	while group != "always" and group != ("group_b" if cycle % 3 == 0 else "group_a"):
		cycle += 1
	return first + (cycle - 1) * interval


func den_respawn_at(index: int) -> float:
	var site := FieldMap.CREEP_SPOTS.size() + index
	return creep_due[site] if index >= 0 and site < creep_due.size() else -1.0


func _site_position(spot: int) -> Vector2:
	if spot < FieldMap.CREEP_SPOTS.size():
		return FieldMap.CREEP_SPOTS[spot]
	return FieldMap.CHIEF_DENS[spot - FieldMap.CREEP_SPOTS.size()]


func _scale_hunt(foe: Foe, health: float, damage: float, xp: float) -> void:
	foe.hp = maxf(1.0, roundf(foe.hp * health))
	foe.max_hp = maxf(1.0, roundf(foe.max_hp * health))
	foe.xp = maxi(2, roundi(float(foe.stats.xp_drop) * xp))
	foe.stats = foe.stats.duplicate()
	for key: String in foe.stats:
		if key.ends_with("_damage") or key == "contact_damage":
			foe.stats[key] = float(foe.stats[key]) * damage


func _spawn_creeps(game, spot: int) -> void:
	var den := spot - FieldMap.CREEP_SPOTS.size()
	var tier := creep_tier(spot) if den < 0 else {}
	var centre := _site_position(spot)
	var members: Dictionary = sleeping_members.get(spot, {})
	var resuming := sleeping_members.has(spot)
	var count := 0
	var capacity := _site_capacity(spot)
	var elite_rules: Dictionary = FieldMap.creep_rules.elite
	for n in capacity:
		if resuming and not members.has(n):
			continue
		var chief := den >= 0 and n == 0
		var elite := not native_roster and den < 0 and n < int(tier.elite_count)
		var home_radius := 2.7 if den >= 0 else float(tier.home_radius_m)
		var angle := TAU * n / capacity + spot
		if den < 0 and capacity >= 10:
			var inside := ceili(float(capacity) / 3.0)
			if n < inside:
				home_radius *= 0.53
				angle = TAU * n / inside + spot
			else:
				angle = TAU * (n - inside + 0.5) / (capacity - inside) + spot
		var offset := Vector2.ZERO if chief else Vector2.from_angle(angle) * home_radius
		var home := FieldMap.world(centre + offset)
		var kinds: Array = DEN_GUARD_KINDS if den >= 0 else tier.kinds
		var kind: String = DEN_KINDS[den] if chief else kinds[n % kinds.size()]
		var saved: Variant = members.get(n)
		if native_roster and saved is Dictionary:
			kind = str(saved.get("kind", kind))
		var foe := _spawn(game, kind, false, home)
		if native_roster:
			var reference := _camp_reference(spot, chief)
			var values := EnemyRoster.stats(reference.unit, 0, EnemyRoster.upgrade_step(game))
			EnemyRoster.apply_foe(foe, values, int(reference.xp), int(reference.bounty))
		elif den >= 0:
			_scale_hunt(foe, 5.1 if chief else 3.6, 3.4 if chief else 2.2, 24.0 if chief else 9.0)
		else:
			var hp := float(tier.hp_mult) * (float(elite_rules.hp_mult) if elite else 1.0)
			var damage := float(tier.damage_mult) * (float(elite_rules.damage_mult) if elite else 1.0)
			_scale_hunt(foe, hp, damage, float(tier.xp_mult))
		if chief or elite:
			_elite_look(foe, 1.6 if chief else float(elite_rules.scale_mult))
		if resuming:
			if saved is Dictionary:
				if native_roster and saved.has("stats"):
					foe.stats = saved.stats
					foe.xp = int(saved.xp)
				foe.hp = float(saved.hp)
				foe.max_hp = float(saved.max_hp)
			else:
				# Older checkpoints stored only the surviving HP.
				foe.hp = float(saved)
				foe.max_hp = maxf(foe.hp, foe.max_hp)
		foe.goal = &"idle"
		foe.home = home
		foe.creep = spot
		foe.member = n
		foe.den = den if den >= 0 else -1
		foe.den_chief = chief
		count += 1
	sleeping_members.erase(spot)
	active_outer[spot] = true
	creep_alive[spot] = count
	creep_due[spot] = -1.0


func spawn_trail_pack(game, site: int, centre: Vector2, count: int) -> void:
	var rules: Dictionary = Waves.rules.trails
	var kinds := ["charging_stag", "horn_boar", "briar_wolf"]
	for member in count:
		var angle := TAU * member / count + site
		var home := FieldMap.world(centre + Vector2.from_angle(angle) * float(rules.reach_radius_m) * 0.55)
		var foe := _spawn(game, kinds[(site + member) % kinds.size()], false, home)
		foe.hp = maxf(1.0, roundf(foe.hp * float(rules.pack_hp_mult)))
		foe.max_hp = foe.hp
		foe.goal = &"idle"
		foe.home = home
		foe.trail_site = site


func _remove_quietly(game, foe: Foe) -> void:
	game.pack.erase(foe)
	forget(foe)
	foe.hp = 0.0
	foe.hide()
	foe.queue_free()


func _sleep_site(game, spot: int) -> void:
	var members := {}
	for foe in game.pack.duplicate():
		if foe is Foe and foe.creep == spot and foe.hp > 0.0:
			members[foe.member] = {"hp": foe.hp, "max_hp": foe.max_hp, "kind": foe.kind, "stats": foe.stats, "xp": foe.xp}
			_remove_quietly(game, foe)
	sleeping_members[spot] = members
	active_outer.erase(spot)


func _reward_site(game, spot: int, share := 1.0) -> void:
	var centre := FieldMap.world(_site_position(spot))
	var tier := creep_tier(spot)
	for n in CREEP_GEMS:
		var angle := TAU * n / CREEP_GEMS
		var at := centre + Vector3(cos(angle), 0.0, sin(angle)) * 0.9
		game.field.drop(at, roundi((4 + FieldMap.creep_tier(spot) * 3) * share))
	if game.has_method("reward_material"):
		var mats := ["slime_gel", "boar_tusk", "briar_fang"]
		game.reward_material(mats[spot % mats.size()], roundi(float(tier.materials) * share), centre)
		if game.rng.randf() < float(tier.rare_material_chance) * share:
			game.reward_material("rare_rune_fragment", int(tier.rare_material_count), centre)


func _clear_creep_site(game, spot: int, reward := true) -> void:
	creep_alive[spot] = 0
	creep_due[spot] = _next_native_refill(spot, float(game.elapsed)) if native_roster else (
		float(game.elapsed) + float(FieldMap.creep_rules.respawn_sec))
	active_outer.erase(spot)
	sleeping_members.erase(spot)
	if not reward:
		return
	var waves = game.get("waves")
	var share: float = waves.forage_share() if waves != null else 1.0
	if share <= 0.0:
		return
	_reward_site(game, spot, share)
	if game.get("form_progression") == true and game.form_controls.runner != null and spot < FieldMap.CREEP_SPOTS.size():
		if share >= 1.0 or game.rng.randf() < share:
			game.form_controls.queue_camp_offer(spot)


# Combat can finish a site after the enemy tick and before an autosave in that frame.
func settle_camp_clears(game) -> void:
	for spot: int in active_outer.keys():
		if spot >= FieldMap.CREEP_SPOTS.size():
			continue
		if not game.pack.any(func(foe): return foe is Foe and foe.creep == spot and foe.hp > 0.0):
			_clear_creep_site(game, spot)


func settle_uncredited_kill(game, foe: Foe) -> void:
	if foe.den_chief:
		_finish_den_chief(game, foe, false)
	var spot := foe.creep
	if spot >= 0 and spot < FieldMap.CREEP_SPOTS.size() and active_outer.has(spot) \
			and not game.pack.any(func(member): return member is Foe and member.creep == spot and member.hp > 0.0):
		_clear_creep_site(game, spot, false)


func _creeps_due(game) -> void:
	var hero_uv := FieldMap.local(game.hero.position)
	var load_squared := float(FieldMap.creep_rules.load_m) ** 2
	var sleep_squared := float(FieldMap.creep_rules.sleep_m) ** 2
	for spot in creep_due.size():
		if not creep_opened[spot]:
			continue
		var den := spot - FieldMap.CREEP_SPOTS.size()
		var distance2 := hero_uv.distance_squared_to(_site_position(spot))
		if creep_due[spot] >= 0.0:
			if float(game.elapsed) < creep_due[spot]:
				if den >= 0 and active_outer.has(spot) and distance2 >= sleep_squared:
					_sleep_site(game, spot)
				elif den >= 0 and sleeping_members.has(spot) and distance2 <= load_squared:
					var due_at := creep_due[spot]
					_spawn_creeps(game, spot)
					creep_due[spot] = due_at
				continue
			if den >= 0:
				if active_outer.has(spot):
					_sleep_site(game, spot)
				sleeping_members.erase(spot)
			creep_due[spot] = -1.0
			announced_dens.erase(den)
			creep_alive[spot] = _site_capacity(spot)
		if not active_outer.has(spot):
			if distance2 <= load_squared:
				_spawn_creeps(game, spot)
			continue
		if creep_alive[spot] == 0:
			if den < 0:
				_clear_creep_site(game, spot)
			else:
				creep_due[spot] = float(game.elapsed) + DEN_RESPAWN_SEC
				active_outer.erase(spot)
		elif distance2 >= sleep_squared:
			_sleep_site(game, spot)


# A chief pays immediately on defeat, independent of its surviving guards.
func reward_hunter(game, foe: Foe, manual := false, borg_hunt := false, forage_share := 1.0) -> void:
	var raid := foe.spawn_gate == FieldMap.RAID_GATE_ID
	if foe.stats.has("native"):
		game.earn_gold(float(foe.stats.bounty) * forage_share)
		var xp := foe.xp
		if borg_hunt:
			if foe.den_chief:
				xp = mini(xp, 120)
			elif raid:
				xp = mini(xp, 2)
			else:
				xp = clampi(roundi(xp * 0.045), 1, 7)
		game.drop_enemy_xp(foe.position, xp, manual, forage_share)
		if foe.den_chief:
			_finish_den_chief(game, foe, true, forage_share)
		return
	var share := float(Waves.rules.hunt_rewards.raid_share) if raid else forage_share
	game.reward_enemy_purse("foe", share, raid or foe.creep >= 0)
	if foe.den_chief:
		for i in 6:
			var dir := Vector2.from_angle(TAU * i / 6.0)
			game.drop_enemy_xp(foe.position + Vector3(dir.x, 0.0, dir.y) * 0.8, ceili(float(foe.xp) / 6.0), manual, share)
		_finish_den_chief(game, foe, true, share)
	elif foe.elite:
		if share > 0.0:
			game.xp_surge(foe.position, 1, 1.0, manual, share)
	else:
		var full_xp := foe.xp
		if raid:
			# Compare the same species in the entry camp, including old saved raid enemies.
			full_xp = maxi(2, roundi(float(foe.stats.xp_drop) * float(creep_tier(0).xp_mult)))
		game.drop_enemy_xp(foe.position, full_xp, manual, share)
		if foe.wild and wild_rng.randf() < foe.wild_material_chance * share and game.common_by_enemy.has(foe.kind):
			game.reward_material(game.common_by_enemy[foe.kind], 1, foe.position)


func _finish_den_chief(game, foe: Foe, reward := true, share := 1.0) -> void:
	var delay := 720.0 if foe.stats.has("native") else DEN_RESPAWN_SEC
	creep_due[foe.creep] = float(game.elapsed) + delay
	if not reward:
		return
	game.reward_material("rare_rune_fragment", roundi(7.0 * share), foe.position)
	game.record_event("den_chief", regions.rows[regions.index_at(FieldMap.CHIEF_DENS[foe.den])].id)
	den_banner.emit(DEN_NAMES[foe.den], "encounter.den_defeated")


func _make_wave_room(game) -> void:
	if game.pack.size() < ACTIVE_FOE_BUDGET:
		return
	var farthest: Foe
	var max_distance := -1.0
	for foe in game.pack:
		if foe is Foe and foe.wild:
			var d: float = foe.position.distance_squared_to(game.hero.position)
			if d > max_distance:
				max_distance = d
				farthest = foe
	if farthest:
		_remove_quietly(game, farthest)


func _wild_clear(uv: Vector2) -> bool:
	if not regions.allows(uv) or not FieldMap.contains(FieldMap.BOUNDS, uv, 1.0) or uv.length_squared() < WILD_RETREAT_M * WILD_RETREAT_M:
		return false
	if uv.distance_squared_to(FieldMap.LAIR) < 36.0:
		return false
	for spot in creep_due.size():
		if uv.distance_squared_to(_site_position(spot)) < 25.0:
			return false
	return true


func _wild_point(game, hero_uv: Vector2) -> Vector3:
	# Measure the live orthographic footprint including zoom, camera lag, shake and phone aspect.
	var camera: Camera3D = game.camera
	var viewport := camera.get_viewport().get_visible_rect()
	var ground := Plane(Vector3.UP, 0.0)
	var ray := camera.project_ray_normal(viewport.position)
	var first := FieldMap.local(ground.intersects_ray(camera.project_ray_origin(viewport.position), ray))
	var last := FieldMap.local(ground.intersects_ray(camera.project_ray_origin(viewport.end), ray))
	var screen := Rect2(first, last - first).abs().grow(.025)
	var start_angle := wild_rng.randf_range(0.0, TAU)
	var initial_radius := wild_rng.randf_range(18.05, 22.0)
	for n in 40:
		var radius := initial_radius if n < 16 else 22.0
		var uv := hero_uv + Vector2.from_angle(start_angle + n * GOLDEN_ANGLE) * radius
		if not screen.has_point(uv) and _wild_clear(uv):
			return FieldMap.world(uv)

	# The field edge can put the entire 22 m ring on screen. Find the nearest
	# reachable point beyond a screen edge, keeping the old 35 m leash intact.
	var bounds := FieldMap.BOUNDS.grow(-1.0)
	var nearest := Vector2.INF
	var tangent := 0
	var best := WILD_LEASH_M
	for side in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		var point := hero_uv.clamp(bounds.position, bounds.end)
		var axis := 0 if side.x else 1
		point[axis] = screen.position[axis] - .025 if side[axis] < 0 else screen.end[axis] + .025
		# For nearby screen edges, advance along their normal to the minimum ring radius.
		if point.distance_to(hero_uv) < 18.05:
			point[axis] = hero_uv[axis] + side[axis] * 18.05
		var distance := point.distance_to(hero_uv)
		if distance < best and not screen.has_point(point) and _wild_clear(point):
			nearest = point
			tangent = 1 - axis
			best = distance
	if not nearest.is_finite():
		return Vector3.INF
	# Vary the entry along the edge without stacking the whole herd on one pixel.
	var point := nearest
	point[tangent] = wild_rng.randf_range(maxf(bounds.position[tangent], nearest[tangent] - 2.0), minf(bounds.end[tangent], nearest[tangent] + 2.0))
	var limit := 22.0 if best <= 22.0 else best + .12
	return FieldMap.world(point) if point.distance_to(hero_uv) <= limit and _wild_clear(point) else FieldMap.world(nearest)


func _wild_due(delta: float, game, living: int) -> void:
	var hero_uv := FieldMap.local(game.hero.position)
	var radius := hero_uv.length()
	if regions.index_at(hero_uv) == 0 or not regions.allows(hero_uv):
		wild_charge = 0.0
		return
	var depth := clampf(inverse_lerp(FieldMap.MEADOW.end.x, regions.rows[-1].outer, radius), 0.0, 1.0)
	var interval := lerpf(1.5, 0.4, depth)
	wild_charge += delta / interval
	while wild_charge >= 1.0:
		if living >= WILD_LIMIT or game.pack.size() >= ACTIVE_FOE_BUDGET:
			wild_charge = 1.0
			return
		var point := _wild_point(game, hero_uv)
		if not point.is_finite():
			wild_charge = 1.0
			return
		var kinds := WILD_KINDS
		var foe := _spawn(game, kinds[wild_rng.randi_range(0, kinds.size() - 1)], false, point)
		_scale_hunt(foe, lerpf(2.7, 3.6, depth), lerpf(1.8, 2.2, depth), lerpf(4.0, 6.0, depth))
		foe.wild = true
		foe.wild_material_chance = lerpf(.24, .50, depth)
		living += 1
		wild_charge -= 1.0


# Stampede overlay: a herd out of one open gate heading for the camp.
func _rush_due(delta: float, game) -> void:
	var time := float(game.elapsed)
	for i in rushes.size():
		var row: Dictionary = rushes[i]
		if time >= float(row.end_sec) or time < float(row.start_sec) - float(row.warn_sec):
			continue
		if rush_gate[i] < 0:
			rush_gate[i] = FieldMap.RAID_GATE_ID
			if game.has_method("toast"):
				var side: String = game.words.get_text(FieldMap.RAID_GATE_KEY)
				game.toast("ui.hud.rush_from", float(row.warn_sec) + 1.0, {"side": side})
		if time < float(row.start_sec):
			rush_in = 0.0
			return
		rush_in -= delta
		var room := int(row.extra_concurrent) - rush_alive
		if room <= 0:
			rush_in = maxf(0.0, rush_in)
			return
		while rush_in <= .000001 and room > 0:
			if not _can_spawn_wave(game):
				rush_in = 0.0
				return
			var foe := _spawn(game, _pick(row.enemy_weights, game.rng), false, _gate_point(game))
			foe.rush = true
			foe.goal = &"camp"
			_note_wave_spawn(game, foe)
			rush_alive += 1
			room -= 1
			rush_in += float(row.spawn_interval_sec)
		if room == 0:
			rush_in = maxf(0.0, rush_in)
		return


func _elites_due(game) -> void:
	for row: Dictionary in elites:
		if not elites_done.has(row.id) and game.elapsed >= float(row.spawn_sec):
			elites_done[row.id] = true
			for n in int(row.count):
				_spawn_elite(game, row)


func _spawn_elite(game, row: Dictionary) -> Foe:
	var foe := _spawn(game, row.kind, false, _gate_point(game))
	foe.goal = &"camp"
	foe.hp *= float(row.hp_mult)
	foe.max_hp *= float(row.hp_mult)
	foe.stats = foe.stats.duplicate()
	for key: String in foe.stats:
		if key.ends_with("_damage") or key == "contact_damage":
			foe.stats[key] = float(foe.stats[key]) * float(row.damage_mult)
	foe.stats.move_speed_mps = float(foe.stats.move_speed_mps) * float(row.speed_mult)
	_elite_look(foe, float(row.scale_mult))
	return foe


func _elite_look(foe: Foe, grow: float) -> void:
	foe.elite = true
	if foe.stats.has("melee_damage"):
		foe.stats = foe.stats.duplicate()
		foe.stats.contact_damage = foe.stats.melee_damage
	foe.radius *= grow
	foe.base_scale *= grow
	foe.body.scale = foe.base_scale
	largest_radius = maxf(largest_radius, foe.radius)
	foe.get_child(foe.get_child_count() - 1).scale *= grow
	if elite_ring == null:
		elite_ring = TorusMesh.new()
		elite_ring.inner_radius = .9
		elite_ring.outer_radius = 1.0
		elite_ring.rings = 28
		elite_ring.ring_segments = 4
		elite_gold = StandardMaterial3D.new()
		elite_gold.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		elite_gold.albedo_color = Color("#ffc94a")
		elite_ring.material = elite_gold
	foe.ring = MeshInstance3D.new()
	foe.ring.mesh = elite_ring
	foe.ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	foe.ring.position.y = .05
	foe.add_child(foe.ring)
	_pulse_ring(foe, 0.0)


func _pulse_ring(foe: Foe, time: float) -> void:
	var size := foe.radius * 1.45 * (1.0 + .07 * sin(time * 3.0))
	foe.ring.scale = Vector3(size, .25, size)


func _squad(game):
	if not game.has_method("field_companions"):
		return null
	return game.field_companions()


func _refresh_allies(game, hero_available: bool) -> void:
	allied_positions.clear()
	var squad = _squad(game)
	var events = game.get("companion_events")
	var protect: Vector3 = events.protect_position() if events != null else Vector3.INF
	if (squad == null or squad.members.is_empty()) and not protect.is_finite():
		return
	if hero_available:
		allied_positions[Threat.HERO] = game.hero.position
	if squad != null:
		squad.add_threat_targets(allied_positions)
	if protect.is_finite():
		allied_positions[events.PROTECT_ID] = protect


func _threat_multiplier(game, source: int) -> float:
	if source == Threat.HERO:
		return float(Threat.RULES.hero_mult)
	var squad = _squad(game)
	return squad.threat_multiplier(source) if squad != null else 0.0


func add_damage_threat(game, foe, source: int, damage: float) -> void:
	if not foe is Foe or foe.hp <= 0.0 or damage <= 0.0:
		return
	var squad = _squad(game)
	if squad == null or squad.members.is_empty():
		return
	add_threat(game, foe, source, damage * float(Threat.RULES.damage_mult))


func add_threat(game, foe, source: int, base: float) -> void:
	if not foe is Foe or foe.hp <= 0.0:
		return
	var amount := base * _threat_multiplier(game, source)
	if amount <= 0.0:
		return
	_engage_threat(foe)
	foe.threat.add(source, amount)


func add_heal_threat(game, source: int, position: Vector3, healed: float) -> void:
	var amount := healed * float(Threat.RULES.heal_mult) * _threat_multiplier(game, source)
	if amount <= 0.0:
		return
	var radius := float(Threat.RULES.heal_radius_m)
	var engaged: Array[Foe] = []
	for foe in nearby(game, position, radius):
		if foe is Foe and foe.hp > 0.0 and foe.goal == &"hero" and position.distance_squared_to(foe.position) <= radius ** 2:
			engaged.append(foe)
	for foe in engaged:
		_engage_threat(foe)
		foe.threat.add(source, amount / engaged.size())


func apply_threat_effect(game, operation: String, source: int, foe, values: Dictionary) -> void:
	if _threat_multiplier(game, source) <= 0.0:
		return
	match operation:
		"threat_add":
			add_threat(game, foe, source, float(values.amount))
		"taunt":
			provoke(foe, source)
		"force_taunt":
			if float(values.seconds) > 0.0:
				if game.bosses.owns(foe):
					game.bosses.force_taunt(game, foe.body, source, float(values.seconds))
				else:
					provoke(foe, source, float(values.seconds))


func provoke(foe, source: int, seconds := 0.0) -> void:
	if not foe is Foe or foe.hp <= 0.0 or (seconds <= 0.0 and foe.goal != &"hero"):
		return
	_engage_threat(foe)
	foe.threat.provoke(source, now + seconds if seconds > 0.0 else 0.0)
	if seconds > 0.0 and DisplayServer.get_name() != "headless":
		if foe.force_mark == null:
			foe.force_mark = force_taunt_mark(foe, foe.health_bar_height + 0.24)
		foe.mark_until = now + minf(seconds, CHALLENGE_FLASH_SEC)
		var center: Vector3 = allied_positions.get(source, Vector3.INF)
		fade_challenge(foe.force_mark, foe.mark_until - now, _challenge_clear(foe, center))


static func fade_challenge(mark: Sprite3D, remaining: float, clear := true) -> void:
	mark.visible = remaining > 0.0 and clear
	if mark.visible:
		var ink := mark.material_override as ShaderMaterial
		ink.set_shader_parameter(&"dryness", 1.0 - smoothstep(0.0, 0.37, remaining))


static func force_taunt_mark(parent: Node3D, height: float) -> Sprite3D:
	var mark := Sprite3D.new()
	mark.name = "ShieldChallenge"
	mark.texture = CHALLENGE_INK
	mark.pixel_size = 0.42 / CHALLENGE_INK.get_width()
	mark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ink := ShaderMaterial.new()
	ink.shader = DRY_INK
	ink.set_shader_parameter(&"ink", CHALLENGE_INK)
	mark.material_override = ink
	parent.add_child(mark)
	mark.position.y = height
	return mark


func _challenge_clear(foe: Foe, source: Vector3) -> bool:
	var camera := get_viewport().get_camera_3d()
	if camera == null or camera.is_position_behind(foe.force_mark.global_position):
		return false
	if not source.is_finite() or camera.is_position_behind(source):
		return true
	var feet := camera.unproject_position(source)
	var head := camera.unproject_position(source + Vector3.UP * 1.82)
	var shoulder := camera.unproject_position(source + camera.global_basis.x * 0.54)
	var half_width := feet.distance_to(shoulder)
	var guard := Rect2(head - Vector2(half_width, 8), Vector2(half_width * 2.0, feet.y - head.y + 16.0))
	var mark := camera.unproject_position(foe.force_mark.global_position)
	return not guard.grow(7.0).has_point(mark)


func _engage_threat(foe: Foe) -> void:
	if foe.threat == null:
		foe.threat = Threat.new()


func _raid_ally_near(foe: Foe, hero_pos: Vector3, hero_available: bool) -> bool:
	if hero_available and foe.position.distance_squared_to(hero_pos) <= CAMP_AGGRO_M ** 2:
		return true
	return _ally_in_range(foe.position, CAMP_AGGRO_M)


func _ally_in_range(point: Vector3, radius: float) -> bool:
	for position: Vector3 in allied_positions.values():
		if point.distance_squared_to(position) <= radius ** 2:
			return true
	return false


func _target_position(game, id: int) -> Vector3:
	if id == Threat.HERO:
		return game.hero.position
	var events = game.get("companion_events")
	if events != null and id == events.PROTECT_ID:
		return events.protect_position()
	var squad = _squad(game)
	return squad.threat_position(id) if squad != null else Vector3.INF


func _target_radius(game, id: int) -> float:
	if id == Threat.HERO:
		return HERO_RADIUS
	var events = game.get("companion_events")
	if events != null and id == events.PROTECT_ID:
		return HERO_RADIUS
	var squad = _squad(game)
	return squad.threat_radius(id) if squad != null else 0.0


func _damage_target(game, id: int, damage: float, attacker) -> void:
	if id == Threat.HERO:
		game.take_damage(damage, attacker)
	elif game.get("companion_events") != null and id == game.companion_events.PROTECT_ID:
		game.companion_events.damage_protected(game, damage)
	else:
		var squad = _squad(game)
		if squad != null:
			squad.take_threat_damage(id, damage, attacker)


func step(delta: float, game) -> void:
	_ensure_index(game)
	var waves = game.get("waves")
	var hero_available: bool = not game.has_method("hero_downed") or not game.hero_downed()
	_refresh_allies(game, hero_available)
	now = float(game.clock) if waves != null else float(game.elapsed)
	dash_locked = waves != null and float(game.elapsed) < OPENING_NO_DASH_SEC
	_update_guard_rings(game)
	var surviving := 0
	var herd := 0
	var wild_count := 0
	for spot: int in active_outer:
		creep_alive[spot] = 0
	for foe in game.pack.duplicate():
		if foe is Foe and foe.hp > 0.0:
			if foe.force_mark != null and now < foe.mark_until:
				var source: int = foe.threat.forced if foe.threat != null else 0
				if allied_positions.has(source) and foe.position.distance_squared_to(allied_positions[source]) <= float(Threat.RULES.drop_radius_m) ** 2:
					fade_challenge(foe.force_mark, foe.mark_until - now, _challenge_clear(foe, allied_positions[source]))
				else:
					foe.force_mark.hide()
			elif foe.force_mark != null:
				foe.force_mark.hide()
			if foe.wild and (foe.position.distance_squared_to(game.hero.position) > WILD_LEASH_M * WILD_LEASH_M or foe.position.distance_squared_to(FieldMap.camp_world()) < WILD_RETREAT_M * WILD_RETREAT_M):
				_remove_quietly(game, foe)
				continue
			var before: Vector3 = foe.position
			var was_warning: bool = foe.mood == Mood.WARN
			var control: Vector2 = game.form_controls.enemy_control(foe) if game.get("form_progression") == true else Vector2.ONE
			if control.x > 0.0:
				_move(foe, delta * control.x, game, buckets, hero_available)
			if foe.hp > 0.0:
				if game.get("form_progression") == true and foe.goal == &"hero" and foe.kind in ["briar_wolf", "charging_stag"]:
					_place_pack_body(foe, game, hero_available)
				_step_figure_motion(foe, delta, before, was_warning)
				if foe.position != before:
					if waves != null and not regions.allows(FieldMap.local(foe.position)):
						foe.position = regions.clamp_position(foe.position, 0.5)
					foe.position = FieldMap.push_out_town(game, foe.position, foe.radius)
				track(foe)
				if foe.elite:
					_pulse_ring(foe, now)
				if foe.rush:
					herd += 1
				elif foe.creep >= 0:
					creep_alive[foe.creep] += 1
				elif foe.wild:
					wild_count += 1
				elif not foe.elite:
					surviving += 1
	rush_alive = herd
	_mask_warning_overlaps()
	_step_bolts(delta, game, hero_available)
	_creeps_due(game)
	if waves != null:
		_wild_due(delta, game, wild_count)
		return
	_elites_due(game)
	_rush_due(delta, game)
	_spawn_due(delta, game, surviving)


func _ensure_index(game) -> void:
	if occupied_cell.size() == game.pack.size():
		return
	buckets.clear()
	occupied_cell.clear()
	largest_radius = 0.0
	for enemy in game.pack:
		track(enemy)


func track(enemy) -> void:
	if enemy.hp <= 0.0 or enemy.is_queued_for_deletion():
		return
	var cell := _cell(enemy.position)
	if occupied_cell.has(enemy):
		if occupied_cell[enemy] == cell:
			return
		forget(enemy)
	if not buckets.has(cell):
		buckets[cell] = []
	buckets[cell].append(enemy)
	occupied_cell[enemy] = cell
	largest_radius = maxf(largest_radius, float(enemy.radius))


func forget(enemy) -> void:
	if enemy is Foe and enemy.force_mark != null and enemy.hp <= 0.0:
		enemy.force_mark.hide()
	if not occupied_cell.has(enemy):
		return
	var cell: Vector2i = occupied_cell[enemy]
	occupied_cell.erase(enemy)
	var entries: Array = buckets[cell]
	entries.erase(enemy)
	if entries.is_empty():
		buckets.erase(cell)


func bracelet_reach(game, reach: float) -> float:
	var cap := MAX_RANGED_REACH
	if game.has_method("stat"):
		cap = clampf(float(game.stat("bracelet_range_cap_m")), MAX_RANGED_REACH, 16.0)
	return minf(reach, cap)


# Check again on impact: the hero, camera and target can all move after a cast.
func ranged_eligible(game, foe, reach: float) -> bool:
	if foe.is_queued_for_deletion() or foe.hp <= 0.0:
		return false
	var gap: Vector3 = foe.position - game.hero.position
	var limit := bracelet_reach(game, reach)
	if Vector2(gap.x, gap.z).length_squared() > limit * limit:
		return false
	return game.camera.is_position_in_frustum(foe.global_position + Vector3.UP * 0.5)


func nearby(game, center: Vector3, radius: float) -> Array:
	_ensure_index(game)
	var extent := Vector3(radius + largest_radius, 0, radius + largest_radius)
	var first := _cell(center - extent)
	var last := _cell(center + extent)
	var found: Array = []
	if (last.x - first.x + 1) * (last.y - first.y + 1) > buckets.size() * 2:
		for cell: Vector2i in buckets:
			if cell.x >= first.x and cell.x <= last.x and cell.y >= first.y and cell.y <= last.y:
				found.append_array(buckets[cell])
	else:
		for x in range(first.x, last.x + 1):
			for z in range(first.y, last.y + 1):
				var cell := Vector2i(x, z)
				if buckets.has(cell):
					found.append_array(buckets[cell])
	return found


func _cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / CELL_SIZE), floori(p.z / CELL_SIZE))


func _spacing(foe: Foe, groups: Dictionary) -> Vector3:
	var push := Vector3.ZERO
	var cell := _cell(foe.position)
	for x in range(-1, 2):
		for z in range(-1, 2):
			for other in groups.get(cell + Vector2i(x, z), []):
				if not other is Foe or foe == other or other.hp <= 0:
					continue
				var offset: Vector3 = foe.position - other.position
				var distance := offset.length()
				var gap: float = foe.radius + other.radius
				if distance > .001 and distance < gap:
					push += offset * ((gap - distance) / distance)
	return (push * 4.0).limit_length(1.8)


# Approaching animals yield to bodies already planted for an attack. The
# existing spatial index includes each neighbour's movement earlier this tick.
func _place_pack_body(foe: Foe, game, hero_available: bool) -> void:
	# Wolves assigned to Valen use his shield formation and contact rules.
	if foe.attack_target == _guard_id and _guard_slots.has(foe):
		return
	# Distant raiders and idle hunting grounds do not compete for melee space.
	if foe.position.distance_squared_to(game.hero.position) > 12.0 ** 2 and not _ally_in_range(foe.position, 12.0):
		return
	var radius := body_radius(foe)
	var point := foe.position
	if foe.mood in [Mood.CHASE, Mood.DASH, Mood.REST]:
		# The widest additional room is a scaled stag's antlers. nearby() adds
		# the largest base radius itself.
		for other in nearby(game, point, radius + largest_radius * 1.25):
			if other == foe or not other is Foe or other.hp <= 0.0:
				continue
			point = _outside_body(point, other.position, radius + body_radius(other), foe.phase)
	if hero_available and game.blade.dash_iframes_left <= 0.0:
		point = _outside_body(point, game.hero.position, radius + HERO_RADIUS, foe.phase)
	for id: int in allied_positions:
		if id != Threat.HERO:
			point = _outside_body(point, allied_positions[id], radius + _target_radius(game, id), foe.phase)
	foe.position = point


static func _outside_body(at: Vector3, center: Vector3, radius: float, phase: float) -> Vector3:
	var away := at - center
	away.y = 0.0
	if away.length_squared() >= radius * radius:
		return at
	var normal := away.normalized() if not away.is_zero_approx() else Vector3(cos(phase), 0.0, sin(phase))
	return at + normal * radius - away


func _update_guard_rings(game) -> void:
	var squad = _squad(game)
	_guard_id = squad.shield_guard_id() if squad != null else 0
	var wolves: Array[Foe] = []
	if _guard_id != 0:
		for foe in game.pack:
			if foe is Foe and foe.hp > 0.0 and foe.kind == "briar_wolf" and foe.threat != null:
				var forced: int = foe.threat.forced if foe.threat.forced_until > now else 0
				if forced == _guard_id or (forced == 0 and foe.attack_target == _guard_id):
					wolves.append(foe)
	if wolves == _guard_wolves:
		return
	_guard_wolves = wolves
	_guard_slots.clear()
	if wolves.is_empty():
		return
	var center: Vector3 = allied_positions[_guard_id]
	_guard_radius = maxf(GUARD_FIRST_RING, _target_radius(game, _guard_id) + body_radius(wolves[0]) + GUARD_HEADROOM)
	var ordered := wolves.duplicate()
	ordered.sort_custom(func(a: Foe, b: Foe) -> bool:
		return a.position.distance_squared_to(center) < b.position.distance_squared_to(center))
	var start := 0
	var radius := _guard_radius
	while start < ordered.size():
		var capacity := floori(PI / asin(GUARD_FIRST_RING / (2.0 * radius)) + 0.0001)
		var ring := ordered.slice(start, start + capacity)
		ring.sort_custom(func(a: Foe, b: Foe) -> bool:
			return _guard_bearing(a.position - center) < _guard_bearing(b.position - center))
		var sector := TAU / ring.size()
		var phase := 0.0
		for i in ring.size():
			phase += _guard_bearing(ring[i].position - center) - i * sector
		phase /= ring.size()
		for i in ring.size():
			var angle := phase + i * sector
			_guard_slots[ring[i]] = Vector3(cos(angle), 0.0, sin(angle)) * radius
		start += ring.size()
		radius += GUARD_RING_SPACING


func _guard_bearing(offset: Vector3) -> float:
	return atan2(offset.z, offset.x)


func _keep_guard_clear(foe: Foe, center: Vector3) -> void:
	var offset := (foe.position - center).slide(Vector3.UP)
	var room := _guard_radius - GUARD_HEADROOM
	if offset.length_squared() < room * room:
		var away := offset.normalized() if not offset.is_zero_approx() else _guard_slots[foe].normalized()
		foe.position = center + away * room


func _approach_guard_slot(foe: Foe, delta: float, center: Vector3, groups: Dictionary) -> void:
	var gap := center - foe.position
	var seat: Vector3 = _guard_slots[foe]
	var speed := float(foe.stats.move_speed_mps)
	var move := ((seat + gap) * 4.0 + _spacing(foe, groups) * 1.5).limit_length(speed)
	# Take the tangent if the assigned seat is on the far side of the guard.
	var inward := gap.normalized()
	if gap.length() < seat.length() + 0.10 and seat.dot(inward) > 0.0:
		var tangent := inward.cross(Vector3.UP)
		move = tangent * (speed if tangent.dot(seat) >= 0.0 else -speed)
	foe.position = FieldMap.clamp_world(foe.position + move * delta, 0.5)
	_walk_pose(foe, delta, (center - foe.position).normalized())


# Open Sanctuary plaza: no walls; only push foes smoothly out of the small Nexus core
# (r = 1.2 m) and the 4 small Watchtower pillars (r = 0.55 m).
func _obstacle_push(foe: Foe, camp) -> void:
	if camp == null or camp.is_down():
		return
	foe.position = camp.push_out(foe.position, foe.radius)


func _move(foe: Foe, delta: float, game, groups: Dictionary, hero_available := true) -> void:
	var hero_pos: Vector3 = game.hero.position
	var old_pos := foe.position
	if foe.den_chief and not announced_dens.has(foe.den) and old_pos.distance_squared_to(hero_pos) <= 12.0 * 12.0:
		announced_dens[foe.den] = true
		den_banner.emit(DEN_NAMES[foe.den], "")
	foe.hurt = maxf(0.0, foe.hurt - delta)
	var camp = game.get("camp")
	if not hero_available and foe.goal != &"camp" and not _ally_in_range(old_pos, float(Threat.RULES.drop_radius_m)):
		if foe.creep >= 0 or foe.trail_site >= 0 or foe.wild or camp == null:
			return
		_cancel_attack(foe)
		foe.goal = &"camp"
		foe.threat = null
		foe.attack_target = Threat.HERO
	if foe.stagger_left > 0.0:
		var spent := minf(delta, foe.stagger_left)
		foe.stagger_left = maxf(0.0, foe.stagger_left - spent)
		if foe.stagger_left <= .000001:
			foe.stagger_left = 0.0
			foe.stagger_immunity = float(combat.sword_immunity_sec)
		_apply_shove(foe, spent)
		if _guard_slots.has(foe):
			_keep_guard_clear(foe, allied_positions[_guard_id])
		_obstacle_push(foe, camp)
		_gait(foe, spent, old_pos)
		_squash(foe, spent)
		old_pos = foe.position
		delta -= spent
		if delta <= .000001:
			return
	foe.stagger_immunity = maxf(0.0, foe.stagger_immunity - delta)
	foe.cooldown = maxf(0.0, foe.cooldown - delta)
	if foe.stats.has("native"):
		foe.hp = minf(foe.max_hp, foe.hp + float(foe.stats.native.hp_regen) * EnemyRoster.STRENGTH_SCALE * delta)
	foe.camp_cd = maxf(0.0, foe.camp_cd - delta)

	# --- Goal: &"idle" (outer creep spots) ---
	if foe.goal == &"idle":
		var near := foe.position.distance_squared_to(hero_pos) <= IDLE_WAKE_M * IDLE_WAKE_M
		if foe.trail_site >= 0:
			near = game.hunt_trails.near_site(foe.trail_site, hero_pos)
		elif not near:
			near = _ally_in_range(old_pos, IDLE_WAKE_M)
		if foe.hurt > 0.0 or foe.threat != null or near:
			foe.goal = &"hero"
		else:
			_apply_shove(foe, delta)
			_gait(foe, delta, old_pos)
			_squash(foe, delta)
			if foe.stride <= 0.0 and foe.art_player == null:
				foe.body.position.y = absf(sin(now * 2.2 + foe.phase)) * 0.025
			return
	elif (foe.creep >= 0 or foe.trail_site >= 0) and foe.position.distance_squared_to(foe.home) > CREEP_LEASH_M * CREEP_LEASH_M and hero_pos.distance_squared_to(foe.home) > CREEP_LEASH_M * CREEP_LEASH_M:
		# Outer creeps leash back to their hunting spot and never wander to camp.
		if foe.mood != Mood.CHASE and foe.mood != Mood.REST:
			_cancel_attack(foe)
		_apply_shove(foe, delta)
		_squash(foe, delta)
		var back := foe.home - foe.position
		back.y = 0.0
		if back.length() <= 0.5:
			foe.position = foe.home
			foe.goal = &"idle"
			foe.threat = null
		else:
			foe.position += back.normalized() * float(foe.stats.move_speed_mps) * delta
			_gait(foe, delta, old_pos)
		return

	# --- Goal: &"camp" (raiders marching on the palisade) ---
	if foe.goal == &"camp":
		if camp == null or camp.is_down() or (not allied_positions.is_empty() and foe.threat != null) or _raid_ally_near(foe, hero_pos, hero_available):
			foe.goal = &"hero"
			if _is_common(foe) and attacking.has(foe.get_instance_id()):
				_cancel_attack(foe)
			foe.attack_target = Threat.HERO
		else:
			_move_camp(foe, delta, game, groups, camp, old_pos)
			return

	# --- Goal: &"hero" (engaged with a hunter or companion) ---
	var target := Threat.HERO
	if not allied_positions.is_empty():
		_engage_threat(foe)
		target = foe.threat.choose(allied_positions, foe.position, now, delta, foe.kind == "ruins_wisp")
	if foe.mood == Mood.CHASE:
		foe.attack_target = target
	var position: Vector3 = allied_positions.get(target, hero_pos)
	var gap := position - foe.position
	gap.y = 0.0
	var distance := gap.length()
	var direction := gap.normalized()
	var common := _is_common(foe)
	match foe.mood:
		Mood.CHASE:
			if target == _guard_id and _guard_slots.has(foe):
				var seat: Vector3 = _guard_slots[foe]
				var can_bite := seat.length() <= _guard_radius + 0.01 \
					and foe.position.distance_squared_to(position + seat) < 0.10 \
					and _warning_visible(game, foe.position + Vector3.UP * 0.5)
				if not can_bite or not _prepare_attack(foe, direction, distance, game):
					_approach_guard_slot(foe, delta, position, groups)
			elif not _warning_visible(game, foe.position + Vector3.UP * 0.5):
				# A ranged enemy keeps approaching until the player can see its tell.
				_chase(foe, delta, game, groups, direction, distance, true)
			elif not _prepare_attack(foe, direction, distance, game):
				if common and (not _has_attack_slot() or (_can_warn_charge(foe, distance) and not _has_attack_slot(true))):
					_orbit(foe, delta, position, groups, direction, distance)
				else:
					_chase(foe, delta, game, groups, direction, distance)
		Mood.WARN:
			foe.windup_left -= delta
			if foe.windup_left <= .000001:
				_strike(foe, game)
		Mood.DASH:
			_advance_charge(foe, delta, game)
		Mood.SLASH:
			_advance_slash(foe, delta, game)
		Mood.ACTIVE:
			_advance_active(foe, delta, game)
		Mood.REST:
			_advance_recovery(foe, delta)
	_finish_move(foe, delta, game, camp, old_pos)
	if foe.attack_target == _guard_id and _guard_slots.has(foe):
		_keep_guard_clear(foe, allied_positions[_guard_id])


func _move_camp(foe: Foe, delta: float, game, groups: Dictionary, camp, old_pos: Vector3) -> void:
	var centre: Vector3 = camp.center()
	var gap := centre - foe.position
	gap.y = 0.0
	var dist := gap.length()
	var direction := gap / dist if dist > 0.001 else Vector3.FORWARD
	var wall_dist := FieldMap.CAMP_RADIUS + foe.radius
	match foe.mood:
		Mood.CHASE:
			var prepared := false
			if foe.cooldown <= 0.0:
				if foe.kind == "ruins_wisp" and dist <= wall_dist + float(foe.stats.preferred_range_m) + 1.0:
					prepared = _prepare_bolt(foe, direction, game)
				elif foe.kind == "spore_puff" and dist <= wall_dist + float(foe.stats.explode_radius_m) * 0.55:
					prepared = _prepare_attack(foe, direction, .5, game, false)
				elif dist > wall_dist + .6 and dist <= wall_dist + 4.5 and _can_warn_charge(foe, 3.0):
					prepared = _prepare_attack(foe, direction, 3.0, game, false)
			if not prepared:
				if dist <= wall_dist + 0.25:
					foe.body.rotation.y = lerp_angle(foe.body.rotation.y, atan2(direction.x, direction.z), 1.0 - exp(-9.0 * delta))
					if _is_common(foe) or foe.stats.has("native"):
						_prepare_attack(foe, direction, 0.0, game)
					elif foe.camp_cd <= 0.0:
						foe.camp_cd = CAMP_STRIKE_SEC
						foe.squash = SQUASH_TIME
						camp.take_damage(_body_damage(foe), foe.position, foe.raid_wave)
				else:
					_chase(foe, delta, game, groups, direction, maxf(0.5, dist - wall_dist + 0.35))
		Mood.WARN:
			foe.windup_left -= delta
			if foe.windup_left <= .000001:
				if foe.kind == "ruins_wisp":
					_fire_bolt(foe, true)
				else:
					_strike(foe, game)
		Mood.DASH:
			_advance_charge(foe, delta, game, camp, wall_dist)
		Mood.SLASH:
			_advance_slash(foe, delta, game)
		Mood.ACTIVE:
			_advance_active(foe, delta, game, camp)
		Mood.REST:
			_advance_recovery(foe, delta)
	_finish_move(foe, delta, game, camp, old_pos)


func _finish_move(foe: Foe, delta: float, game, camp, old_pos: Vector3) -> void:
	if foe.hp <= 0.0:
		return
	_apply_shove(foe, delta)
	if foe.mood == Mood.CHASE or foe.mood == Mood.REST:
		foe.position += foe.recoil * delta
	foe.recoil = foe.recoil.move_toward(Vector3.ZERO, delta * 12.0)
	_obstacle_push(foe, camp)
	_gait(foe, delta, old_pos)
	if foe.mood == Mood.WARN:
		_warning_pose(foe)
	_squash(foe, delta)
	if not foe.stats.has("native") and not _is_common(foe):
		var contact := body_radius(foe) if game.get("form_progression") == true else foe.radius
		if _swept_hit(old_pos, foe.position, game.hero.position, contact + HERO_RADIUS):
			game.take_damage(float(foe.stats.contact_damage), foe)


func _squash(foe: Foe, delta: float) -> void:
	if foe.squash <= 0.0:
		return
	foe.squash = maxf(0.0, foe.squash - delta)
	var k := foe.squash / SQUASH_TIME
	foe.body.scale = foe.base_scale * Vector3(1.0 + .12 * k, 1.0 - .10 * k, 1.0 + .12 * k)


func _is_common(foe: Foe) -> bool:
	return foe.is_common()


func _body_damage(foe: Foe) -> float:
	return float(foe.stats.get("melee_damage", foe.stats.contact_damage)) if _is_common(foe) or foe.stats.has("native") else float(foe.stats.contact_damage)


func sword_impact(game, foe: Foe, knock: Vector3, resist: float, stage: int) -> void:
	var stages: Array = combat.sword_stages
	var impact: Dictionary = stages[clampi(stage, 1, stages.size()) - 1]
	var dir := Vector3(knock.x, 0.0, knock.z).normalized()
	var distance := float(impact.shove_m) * _shove_scale(resist)
	if foe.hp > 0.0:
		_push_at_least(foe, dir, distance)
		_react_to_sword(foe, float(impact.stagger_sec), true)
	else:
		attacking.erase(foe.get_instance_id())
	if stage != 3 or distance <= 0.0 or dir == Vector3.ZERO:
		return
	_splash_shove(game, foe, dir, distance, float(impact.stagger_sec))


func _splash_shove(game, foe: Foe, dir: Vector3, distance: float, stagger: float) -> void:
	# Sweep the primary's body before it is moved or removed, including a killing blow.
	var origin := foe.position
	var end := FieldMap.clamp_world(origin + dir * distance, .5)
	distance = clampf((end - origin).dot(dir), 0.0, distance)
	var candidates := nearby(game, origin, distance + foe.radius)
	for target in candidates:
		if not target is Foe or target == foe or target.hp <= 0.0 or target.is_queued_for_deletion():
			continue
		var offset: Vector3 = target.position - origin
		offset.y = 0.0
		var forward := offset.dot(dir)
		var side_squared := (offset - dir * forward).length_squared()
		var radii: float = foe.radius + target.radius
		if forward <= 0.0 or side_squared >= radii * radii:
			continue
		var entry := maxf(0.0, forward - sqrt(radii * radii - side_squared))
		if entry >= distance:
			continue
		var target_resist := maxf(float(target.stats.get("knockback_resistance", 0.0)), .5 if target.elite else 0.0)
		_push_at_least(target, dir, (distance - entry) * float(combat.sword_splash_scale) * _shove_scale(target_resist))
		_react_to_sword(target, stagger, false)


func shield_shove(foe: Foe, direction: Vector3, distance: float) -> void:
	if foe.hp > 0.0:
		_push_at_least(foe, direction.normalized(), distance)


func _push_at_least(foe: Foe, direction: Vector3, distance: float) -> void:
	# A packed row can be touched both by the blade and by several pushed
	# neighbours. Those contacts transfer the same swing, not separate blows.
	var impulse := direction * distance
	if impulse.length_squared() > foe.shoved.length_squared():
		foe.shoved = impulse


func _shove_scale(resist: float) -> float:
	return (1.0 - clampf(resist, 0.0, 1.0)) * (.15 if resist >= .5 else 1.0)


func _react_to_sword(foe: Foe, stagger: float, direct: bool) -> void:
	if not _is_common(foe):
		return
	var can_stagger := foe.stagger_left <= .000001 and foe.stagger_immunity <= .000001
	if (foe.mood == Mood.WARN and direct) or (can_stagger and foe.mood in [Mood.WARN, Mood.DASH, Mood.SLASH, Mood.ACTIVE]):
		_cancel_attack(foe)
	if can_stagger:
		foe.stagger_left = stagger
		foe.recoil = Vector3.ZERO


func _apply_shove(foe: Foe, delta: float) -> void:
	if foe.shoved == Vector3.ZERO:
		return
	var take := foe.shoved * (1.0 - exp(-float(combat.sword_shove_rate) * delta))
	var to := foe.position + take
	foe.position = FieldMap.clamp_world(to, 0.5)
	foe.shoved -= take
	if foe.shoved.length_squared() < 0.000001:
		foe.shoved = Vector3.ZERO


func _ellipse(p: Vector3) -> float:
	return sqrt(p.x * p.x / (FIELD_RADII.x * FIELD_RADII.x) + p.z * p.z / (FIELD_RADII.y * FIELD_RADII.y))


func _gait(foe: Foe, delta: float, old_pos: Vector3) -> void:
	if foe.stride <= 0.0 or delta <= 0.0:
		return
	var fx := foe.fx
	var step := Vector2(foe.position.x - old_pos.x, foe.position.z - old_pos.z).length()
	var running := foe.stagger_left <= .000001 and (foe.mood == Mood.CHASE or foe.mood == Mood.DASH) and step > .0005
	var target := clampf(step / delta / float(foe.stats.move_speed_mps), 0.0, 1.0) if running else 0.0
	fx.amp = move_toward(fx.amp, target, delta / GAIT_EASE)
	if running:
		fx.phase = fposmod(fx.phase + step / foe.stride * TAU, TAU)
	if foe.gait.has("step_height"):
		# The shader plants the stance hooves against the actor's level floor.
		foe.body.position.y = 0.0
		foe.body.rotation.x = 0.0
		foe.body.rotation.z = 0.0
		return
	var swing := deg_to_rad(float(foe.gait.max_deg)) * fx.amp
	var sink := float(foe.gait.hip_y) * (1.0 - cos(swing * .7)) * .9 - .03 * fx.amp * cos(fx.phase * 2.0)
	foe.body.position.y = -sink * foe.base_scale.y
	foe.body.rotation.x = .045 * fx.amp * sin(fx.phase + 1.1)
	foe.body.rotation.z = 0.0


func _has_attack_slot(charge := false) -> bool:
	var charges := 0
	for id: int in attacking.keys():
		var foe := instance_from_id(id) as Foe
		if foe == null or foe.hp <= 0.0 or foe.is_queued_for_deletion() or foe.mood in [Mood.CHASE, Mood.REST]:
			attacking.erase(id)
		elif attacking[id]:
			charges += 1
	return attacking.size() < int(combat.attack_slots) and (not charge or charges < int(combat.charge_slots))


func _can_warn_charge(foe: Foe, distance: float) -> bool:
	return not dash_locked and foe.cooldown <= 0.0 and foe.stats.has("dash_speed_mps") and distance <= CHARGE_WARNING_REACH


func _prepare_attack(foe: Foe, dir: Vector3, distance: float, game = null, allow_melee := true) -> bool:
	if foe.stats.has("native") and (foe.cooldown > 0.0 or EnemyRoster.mean_damage(foe.stats.native) <= 0.0):
		return false
	var melee_start := float(combat.melee_start_m)
	if game != null and foe.goal != &"camp":
		var clearance := _bite_clearance(foe, game)
		if clearance > 0.0:
			melee_start = maxf(melee_start, clearance + 0.025)
		elif foe.attack_target != Threat.HERO:
			var squad = _squad(game)
			if squad != null and squad.contact_padding(foe.attack_target) > 0.0:
				melee_start = maxf(melee_start, minf(_melee_reach(foe, game) - 0.02,
					body_radius(foe) + _target_radius(game, foe.attack_target) + 0.025))
	if game != null and foe.attack_target == _guard_id and _guard_slots.has(foe):
		melee_start = _guard_radius + 0.09
	if allow_melee and (_is_common(foe) or foe.stats.has("native")) and distance <= melee_start:
		var reach := _melee_reach(foe, game) if game != null else float(combat.melee_reach_m)
		return _begin_attack(foe, dir, float(combat.melee_warning_sec), melee_mesh, Vector3(reach, 1, reach), game, true)
	if foe.cooldown > 0.0:
		return false
	var stats := foe.stats
	match foe.kind:
		"charging_stag", "briar_wolf":
			if not _can_warn_charge(foe, distance):
				return false
			var length := 6.0 if foe.kind == "charging_stag" else 4.4
			var lane_width := (foe.radius + HERO_RADIUS) / LANE_HALF_WIDTH if _is_common(foe) else foe.radius * 2.08
			if not _begin_attack(foe, dir, float(stats.dash_telegraph_sec), charge_mesh, Vector3(lane_width, 1, length), game, false, true):
				return false
			foe.charge_left = length
			return true
		"horn_boar":
			var reach := float(stats.spore_radius_m)
			var warning_radius := reach + HERO_RADIUS
			return distance <= reach and _begin_attack(foe, dir, float(stats.spore_telegraph_sec), blast_mesh, Vector3(warning_radius, 1, warning_radius), game)
		"ruins_wisp":
			return distance <= float(stats.preferred_range_m) + 1.4 and _prepare_bolt(foe, dir, game)
		"spore_puff":
			var reach := float(stats.explode_radius_m)
			var warning_radius := reach + HERO_RADIUS
			return distance <= reach * .68 and _begin_attack(foe, dir, float(stats.explode_telegraph_sec), blast_mesh, Vector3(warning_radius, 1, warning_radius), game)
		"corrupted_rune_knight":
			var warning_radius := SLASH_REACH + HERO_RADIUS
			return distance <= SLASH_REACH and _begin_attack(foe, dir, .65, fan_mesh, Vector3(warning_radius, 1, warning_radius), game)
	return false


func _prepare_bolt(foe: Foe, dir: Vector3, game) -> bool:
	var marker := lane_mesh if _is_common(foe) else null
	var size := Vector3((HERO_RADIUS + .13) / LANE_HALF_WIDTH, 1, float(foe.stats.preferred_range_m) + 1.4)
	return _begin_attack(foe, dir, .35, marker, size, game)


func _begin_attack(foe: Foe, dir: Vector3, warning: float, marker: Mesh, size: Vector3, game, melee := false, charge := false) -> bool:
	if game != null and marker != null and foe.goal != &"camp" and game.get("form_progression") == true:
		var direction := dir if not dir.is_zero_approx() else Vector3.FORWARD
		var pose := Transform3D(Basis(Vector3.UP, atan2(direction.x, direction.z)).scaled_local(size), foe.position)
		var bounds := marker.get_aabb()
		for i in 8:
			if not _warning_visible(game, pose * bounds.get_endpoint(i)):
				return false
	var common := _is_common(foe)
	if common:
		if not _has_attack_slot(charge):
			return false
		attacking[foe.get_instance_id()] = charge
		warning = maxf(warning, float(combat.warning_floor_sec))
	foe.mood = Mood.WARN
	foe.melee_attack = melee
	foe.attack_hit = false
	foe.line = dir if dir.length_squared() > .001 else Vector3.FORWARD
	foe.windup_left = warning
	foe.body.rotation.y = atan2(foe.line.x, foe.line.z)
	foe.lane.mesh = marker
	foe.lane.scale = size
	foe.lane.rotation.y = foe.body.rotation.y
	foe.lane.visible = marker != null
	if marker != null and warning_shapes.has(marker):
		var wolf_charge := marker == charge_mesh and foe.kind == "briar_wolf"
		if foe.warning_paint == null:
			foe.warning_paint = ShaderMaterial.new()
			foe.warning_paint.shader = CHARGE_WARNING_SHADER
			foe.warning_paint.set_shader_parameter("paint", CHARGE_WARNING_PAINT)
		# The fork crosses the quarry mark and contact shadows; keep depth against bodies.
		foe.warning_paint.render_priority = 2 if wolf_charge else -3
		foe.warning_paint.set_shader_parameter("wolf_charge", wolf_charge)
		var shape: Vector2 = warning_shapes[marker]
		foe.warning_paint.set_shader_parameter("sector", shape)
		var ink := Color("#9f3725")
		var edge := Color("#ef8855")
		if marker == melee_mesh:
			ink = Color("#752624")
			edge = Color("#ffad78")
		elif marker == fan_mesh:
			ink = Color("#825194")
			edge = Color("#ecc2f4")
		foe.warning_paint.set_shader_parameter("ink", ink)
		foe.warning_paint.set_shader_parameter("edge", edge)
		foe.warning_paint.set_shader_parameter("sector_radius_m", size.x)
		foe.warning_paint.set_shader_parameter("rim_min_m", .23 if marker == melee_mesh else 0.0)
		foe.warning_paint.set_shader_parameter("older_count", 0)
		foe.lane.material_override = foe.warning_paint
		painted_warnings.append(foe.lane)
	if foe.art_player:
		foe.art_player.stop(true)
		foe.art_player.play(foe.art_warning, 0.0, foe.art_contact / warning)
		foe.art_player.advance(0.0)
	_warning_pose(foe)
	if game != null and game.has_signal("combat_cue"):
		var cue := StringName(foe.stats.get("warning_cue", "cry_roar") if common else "cry_roar")
		var key := "telegraph." + foe.kind
		var audio = game.get("audio")
		if audio != null and audio.av.TABLE.events.has(key):
			audio.av.route(key, foe.position, {}, cue)
		else:
			game.combat_cue.emit(cue)
	return true


func _warning_visible(game, point: Vector3) -> bool:
	if game.get("form_progression") != true:
		return true
	var camera: Camera3D = game.camera
	var safe := camera.get_viewport().get_visible_rect().grow(-12.0)
	return not camera.is_position_behind(point) and safe.has_point(camera.unproject_position(point))


func _warning_pose(foe: Foe) -> void:
	if foe.kind == "cracked_stonekin" and foe.art_player:
		return
	if foe.kind == "briar_wolf" and foe.lane.mesh == charge_mesh:
		foe.fx.amp = 0.0
		foe.fx.brace = float(foe.stride > 0.0)
		foe.body.position.x = 0.0
		foe.body.position.z = 0.0
		if foe.stride > 0.0:
			foe.body.position.y = 0.0
			foe.body.rotation.x = 0.0
			foe.body.scale = foe.base_scale * Vector3(1.0, 0.90, 1.0)
		else:
			# The fallback figure has no crowd gait to deform.
			foe.body.position.y = 0.045
			foe.body.rotation.x = 0.19
			foe.body.scale = foe.base_scale * Vector3(1.07, 0.63, 1.07)
		return
	var pulse := 1.04 + .055 * sin(now * 24.0)
	foe.body.scale = foe.base_scale * Vector3(pulse, .90, pulse)
	if _is_common(foe):
		foe.body.position.x = -.18 * foe.line.x
		foe.body.position.z = -.18 * foe.line.z
		foe.body.rotation.x = -.18


func _hide_warning(foe: Foe) -> void:
	if foe.lane.material_override != null:
		painted_warnings.erase(foe.lane)
		foe.lane.material_override = null
	foe.lane.hide()


func _clear_warning_pose(foe: Foe) -> void:
	foe.body.position.x = 0.0
	if foe.kind == "briar_wolf" and foe.lane.mesh == charge_mesh:
		foe.fx.brace = 0.0
		foe.body.position.y = 0.0
	foe.body.position.z = 0.0
	foe.body.rotation.x = 0.0
	foe.body.scale = foe.base_scale


func _cancel_attack(foe: Foe) -> void:
	attacking.erase(foe.get_instance_id())
	foe.mood = Mood.CHASE
	foe.windup_left = 0.0
	foe.charge_left = 0.0
	foe.active_left = 0.0
	_hide_warning(foe)
	_clear_warning_pose(foe)


func _orbit(foe: Foe, delta: float, target: Vector3, groups: Dictionary, dir: Vector3, distance: float) -> void:
	if dir == Vector3.ZERO:
		dir = Vector3(cos(foe.phase), 0.0, sin(foe.phase))
	var speed := float(foe.stats.move_speed_mps)
	var inner := float(combat.orbit_min_m)
	var outer := float(combat.orbit_max_m)
	var radial := clampf((distance - (inner + outer) * .5) * 2.0, -speed, speed)
	var tangent := dir.cross(Vector3.UP)
	var move := (dir * radial + tangent * speed * .8 + _spacing(foe, groups)).limit_length(speed) * delta
	var next := foe.position + move
	if distance >= inner and distance <= outer:
		var offset := next - target
		offset.y = 0.0
		var bounded := clampf(offset.length(), inner, outer)
		if not is_equal_approx(bounded, offset.length()):
			next += offset.normalized() * bounded - offset
	foe.position = FieldMap.clamp_world(next, .5)
	_walk_pose(foe, delta, move.normalized())


func _chase(foe: Foe, delta: float, game, groups: Dictionary, dir: Vector3, distance: float, enter_view := false) -> void:
	var speed: float = foe.stats.move_speed_mps
	if foe.kind == "ruins_wisp":
		if not enter_view:
			speed *= clampf((distance - float(foe.stats.preferred_range_m)) / .85, -1.0, 1.0)
	else:
		speed = minf(speed, maxf(0.0, distance - .33) * 3.0)
	var move := dir * speed + _spacing(foe, groups)
	if delta > 0.0 and foe.kind == "horn_boar" and foe.goal == &"hero" and game.get("form_progression") == true:
		var clearance: float = HERO_RADIUS + game.foe_walk_radius(foe)
		var inward := maxf(-2.7, (distance - clearance) / delta)
		move -= dir * maxf(0.0, move.dot(dir) - inward)
	foe.position += move * delta
	if foe.kind == "ruins_wisp":
		foe.position = FieldMap.clamp_world(foe.position, 0.6)
	_walk_pose(foe, delta, dir)


# The boar's painted head extends beyond the radius used by damage checks.
static func walk_radius(foe, compact := false) -> float:
	if foe is Foe and foe.kind == "horn_boar":
		return foe.radius + (0.24 if compact else BOAR_HEAD_ROOM)
	return body_radius(foe) if foe is Foe else foe.radius


# The nose and antlers extend beyond the small circle used for weapon hits.
static func body_radius(foe: Foe) -> float:
	match foe.kind:
		"briar_wolf":
			return foe.radius * (0.82 / 0.55)
		"charging_stag":
			return foe.radius * (1.08 / 0.48)
	return foe.radius


func _bite_clearance(foe: Foe, game) -> float:
	if game == null or foe.goal == &"camp" or foe.kind not in ["briar_wolf", "charging_stag"]:
		return 0.0
	if game.get("form_progression") != true:
		return 0.0
	return body_radius(foe) + _target_radius(game, foe.attack_target)


func _melee_reach(foe: Foe, game) -> float:
	var reach := float(combat.melee_reach_m)
	if foe.attack_target == _guard_id and _guard_slots.has(foe):
		return maxf(reach, _guard_radius + 0.15)
	return maxf(reach, _bite_clearance(foe, game) + 0.045)


# Entry along a locked charge. A miss must keep travelling on the original line.
static func contact_entry(offset: Vector3, direction: Vector3, radius: float) -> float:
	offset.y = 0.0
	var along := offset.dot(direction)
	if along < 0.0:
		return INF
	if offset.length_squared() <= radius * radius:
		return 0.0
	var side_sq := maxf(0.0, offset.length_squared() - along * along)
	if side_sq > radius * radius:
		return INF
	return along - sqrt(maxf(0.0, radius * radius - side_sq))


func _walk_pose(foe: Foe, delta: float, dir: Vector3) -> void:
	foe.body.rotation.y = lerp_angle(foe.body.rotation.y, atan2(dir.x, dir.z), 1.0 - exp(-9.0 * delta))
	foe.body.scale = foe.base_scale
	if foe.stride > 0.0 or foe.art_player:
		return
	var t: float = now * 6.8 + foe.phase
	foe.body.position.y = .19 + sin(t * .55) * .11 if foe.kind == "ruins_wisp" else absf(sin(t)) * .055
	foe.body.rotation.z = sin(t) * .034


func _fire_bolt(foe: Foe, aim_camp := false) -> void:
	var stats := foe.stats
	var bolt := Bolt.new()
	bolt.mesh = bolt_mesh
	bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bolt.velocity = foe.line * float(stats.projectile_speed_mps)
	bolt.damage = stats.projectile_damage
	bolt.remaining = 3.0
	bolt.aim_camp = aim_camp
	bolt.target = Threat.HERO if aim_camp else foe.attack_target
	bolt.raid_wave = foe.raid_wave
	bolt.attacker = weakref(foe)
	bolt.position = foe.position + Vector3.UP * .73 + foe.line * .32
	bolt.scale = Vector3(.8, .8, 1.5)
	bolt.rotation.y = atan2(foe.line.x, foe.line.z)
	add_child(bolt)
	bolts.append(bolt)
	foe.cooldown = float(stats.attack_cooldown_sec) - .35
	_rest(foe, .5 if _is_common(foe) else .15)


func _strike(foe: Foe, game) -> void:
	_clear_warning_pose(foe)
	if foe.kind == "horn_boar" and not foe.melee_attack and game is Node3D:
		ContactVfx.spore(game, foe.position, foe.lane.global_position, foe.lane.scale.x)
	if foe.melee_attack or (foe.kind == "horn_boar" and _is_common(foe)):
		foe.mood = Mood.ACTIVE
		foe.active_left = float(combat.melee_active_sec)
		return
	_hide_warning(foe)
	var stats := foe.stats
	match foe.kind:
		"charging_stag", "briar_wolf":
			foe.mood = Mood.DASH
			foe.cooldown = 4.8 if foe.kind == "charging_stag" else 3.2
		"horn_boar":
			if foe.position.distance_to(_target_position(game, foe.attack_target)) <= float(stats.spore_radius_m) + _target_radius(game, foe.attack_target):
				_damage_target(game, foe.attack_target, float(stats.spore_damage), foe)
				if foe.attack_target == Threat.HERO:
					game.apply_slow(.65, 1.2)
			foe.cooldown = float(stats.spore_cooldown_sec)
			_rest(foe, .9)
		"ruins_wisp":
			_fire_bolt(foe, false)
		"spore_puff":
			_explode(foe, game)
		"corrupted_rune_knight":
			foe.mood = Mood.SLASH
			foe.charge_left = 0.0
			foe.attack_hit = false
			foe.lane.mesh = wave_mesh
			foe.lane.scale = Vector3(.06, 1, .06)
			foe.lane.show()
			foe.cooldown = float(stats.slash_cooldown_sec) - .65


func _advance_active(foe: Foe, delta: float, game, camp = null) -> void:
	var gap: Vector3 = (_target_position(game, foe.attack_target) if camp == null else camp.center()) - foe.position
	gap.y = 0.0
	if foe.melee_attack:
		var reach := _melee_reach(foe, game)
		if camp != null:
			reach += FieldMap.CAMP_RADIUS
		var facing := cos(deg_to_rad(float(combat.melee_half_angle_deg)))
		if not foe.attack_hit and gap.length_squared() <= reach * reach and (gap.is_zero_approx() or gap.normalized().dot(foe.line) >= facing):
			foe.attack_hit = true
			if camp == null:
				_damage_target(game, foe.attack_target, _body_damage(foe), foe)
			else:
				camp.take_damage(_body_damage(foe), foe.position, foe.raid_wave)
	elif not foe.attack_hit and gap.length() <= float(foe.stats.spore_radius_m) + _target_radius(game, foe.attack_target):
		foe.attack_hit = true
		_damage_target(game, foe.attack_target, float(foe.stats.spore_damage), foe)
		if foe.attack_target == Threat.HERO:
			game.apply_slow(.65, 1.2)
	foe.active_left -= delta
	foe.body.scale = foe.base_scale * Vector3(.95, .97, 1.12)
	if foe.active_left <= .000001:
		foe.active_left = 0.0
		if foe.melee_attack:
			if foe.stats.has("native"):
				foe.cooldown = float(foe.stats.native.attack_interval)
			_rest(foe, float(combat.melee_recovery_sec), true)
		else:
			foe.cooldown = float(foe.stats.spore_cooldown_sec)
			_rest(foe, .9, true)


func _advance_charge(foe: Foe, delta: float, game, camp = null, wall_dist := 0.0) -> void:
	var common := _is_common(foe)
	var speed := float(foe.stats.dash_speed_mps) * (float(combat.charge_speed_scale) if common else 1.0)
	var travel := minf(foe.charge_left, speed * delta)
	var from := foe.position
	foe.position += foe.line * travel
	foe.charge_left -= travel
	foe.body.scale = foe.base_scale * Vector3(.92, .92, 1.14)
	var victim := Threat.HERO if camp != null else foe.attack_target
	var target := _target_position(game, victim)
	var clearance := _bite_clearance(foe, game) if camp == null else 0.0
	if clearance > 0.0 and target.is_finite():
		var offset := target - from
		var entry := contact_entry(offset, foe.line, clearance)
		if entry <= travel:
			foe.position = from + foe.line * entry
			foe.charge_left = 0.0
			# A shoulder can brush someone outside the painted lane. Only the
			# original lane damages the hunter; Lina keeps her padded bite contact.
			var width := foe.radius + _target_radius(game, victim) if victim == Threat.HERO else clearance
			if not foe.attack_hit and absf(offset.dot(foe.line.cross(Vector3.UP))) <= width:
				foe.attack_hit = true
				_damage_target(game, victim, _body_damage(foe), foe)
			_rest(foe, .65)
			return
	if (common or foe.stats.has("native")) and not foe.attack_hit and target.is_finite() and _swept_hit(from, foe.position, target, foe.radius + _target_radius(game, victim)):
		foe.attack_hit = true
		_damage_target(game, victim, _body_damage(foe), foe)
	if camp != null and foe.position.distance_to(camp.center()) <= wall_dist + .12:
		camp.take_damage(_body_damage(foe), foe.position, foe.raid_wave)
		_rest(foe, .85)
	elif foe.charge_left <= .000001:
		_rest(foe, .65)


func _advance_slash(foe: Foe, delta: float, game) -> void:
	var from := foe.charge_left
	foe.charge_left = minf(SLASH_REACH, from + SLASH_REACH * delta / SLASH_TRAVEL_TIME)
	foe.lane.scale = Vector3(foe.charge_left, 1, foe.charge_left)
	var to_target := _target_position(game, foe.attack_target) - foe.position
	var near := to_target.length()
	var radius := _target_radius(game, foe.attack_target)
	if not foe.attack_hit and near + radius >= from and near - radius <= foe.charge_left and (near < .001 or to_target.normalized().dot(foe.line) >= cos(SLASH_HALF_ANGLE)):
		foe.attack_hit = true
		_damage_target(game, foe.attack_target, foe.stats.slash_damage, foe)
	if foe.charge_left >= SLASH_REACH:
		foe.lane.visible = false
		_rest(foe, .5 if _is_common(foe) else .35)


func _explode(foe: Foe, game) -> void:
	var radius: float = foe.stats.explode_radius_m
	var damage: float = foe.stats.explode_damage
	for id: int in allied_positions:
		if id != Threat.HERO and foe.position.distance_to(_target_position(game, id)) <= radius + _target_radius(game, id):
			_damage_target(game, id, damage, foe)
	var offset: Vector3 = game.hero.position - foe.position
	if offset.length() <= radius + HERO_RADIUS:
		game.take_damage(damage, foe)
		game.hero.position += offset.normalized() * .85
		if game.has_method("limit_hero_position"):
			game.limit_hero_position()
	var camp = game.get("camp")
	if camp != null and not camp.is_down():
		if foe.position.distance_to(camp.center()) <= radius + FieldMap.CAMP_RADIUS:
			camp.take_damage(damage, foe.position, foe.raid_wave)
	for target in nearby(game, foe.position, radius):
		if target == foe or target.is_queued_for_deletion(): continue
		offset = target.position - foe.position
		if offset.length() <= radius + target.radius:
			game.damage_from_field(target, damage, offset.normalized() * 4.2, "detonate", foe.gear_target_id + 2)
	game.damage_from_field(foe, foe.hp, Vector3.ZERO, "detonate", foe.gear_target_id + 2)


func hold_for_combo(foe: Foe, seconds: float) -> void:
	if foe.mood != Mood.REST:
		_cancel_attack(foe)
		_rest(foe, seconds)
	else:
		foe.windup_left = maxf(foe.windup_left, seconds)


func _rest(foe: Foe, time: float, keep_last_hit_frame := false) -> void:
	attacking.erase(foe.get_instance_id())
	foe.mood = Mood.REST
	foe.windup_left = time
	if keep_last_hit_frame:
		foe.warning_last_draw = Engine.get_frames_drawn()
	else:
		_hide_warning(foe)
	_clear_warning_pose(foe)


func _advance_recovery(foe: Foe, delta: float) -> void:
	# Several physics ticks can run before one draw. Keep the final hit's marker for that draw.
	if foe.lane.visible and (Engine.get_frames_drawn() > foe.warning_last_draw or DisplayServer.get_name() == "headless"):
		_hide_warning(foe)
	foe.windup_left = maxf(0.0, foe.windup_left - delta)
	if foe.windup_left <= .000001:
		foe.mood = Mood.CHASE


func _step_bolts(delta: float, game, hero_available: bool) -> void:
	var camp = game.get("camp")
	for i in range(bolts.size() - 1, -1, -1):
		var bolt := bolts[i]
		var before := bolt.position
		bolt.position += bolt.velocity * delta
		bolt.remaining -= delta
		var target := _target_position(game, bolt.target)
		var hit := false
		if target.is_finite() and (hero_available or bolt.target != Threat.HERO):
			target.y = before.y
			hit = _swept_hit(before, bolt.position, target, _target_radius(game, bolt.target) + .13)
		if hit:
			_damage_target(game, bolt.target, bolt.damage, bolt.attacker.get_ref() if bolt.attacker else null)
		elif bolt.aim_camp and camp != null and not camp.is_down():
			var cpos: Vector3 = camp.center()
			cpos.y = before.y
			if _swept_hit(before, bolt.position, cpos, FieldMap.CAMP_RADIUS + .15):
				camp.take_damage(bolt.damage, before, bolt.raid_wave)
				hit = true
		if hit or bolt.remaining <= 0.0:
			bolts.remove_at(i)
			bolt.queue_free()


func _swept_hit(start_point: Vector3, end_point: Vector3, target: Vector3, radius: float) -> bool:
	var segment := end_point - start_point
	var closest := start_point
	var extent := segment.length_squared()
	if extent > 0.000001:
		closest += segment * clampf((target - start_point).dot(segment) / extent, 0.0, 1.0)
	return closest.distance_squared_to(target) <= radius * radius


static func _make_charge_decal() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for uv: Vector2 in [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1),
			Vector2(0, 0), Vector2(1, 1), Vector2(1, 0)]:
		surface.set_uv(uv)
		surface.add_vertex(Vector3((2.0 * uv.x - 1.0) * LANE_HALF_WIDTH, 0.0, uv.y))
	return surface.commit()


func _mask_warning_overlaps() -> void:
	if painted_warnings.is_empty():
		return
	var earlier_rows := PackedVector3Array()
	earlier_rows.resize(MAX_WARNING_MASKS * 2)
	var earlier_shapes := PackedVector4Array()
	earlier_shapes.resize(MAX_WARNING_MASKS)
	var count := 0
	# Keep the first visible warning continuous where another warning crosses it.
	for i in range(painted_warnings.size() - 1, -1, -1):
		var lane := painted_warnings[i]
		if not is_instance_valid(lane) or not lane.is_visible_in_tree() or lane.is_queued_for_deletion():
			painted_warnings.remove_at(i)
	for lane in painted_warnings:
		var paint := lane.material_override as ShaderMaterial
		paint.set_shader_parameter("older_count", count)
		if count > 0:
			paint.set_shader_parameter("older_rows", earlier_rows)
			paint.set_shader_parameter("older_shapes", earlier_shapes)
		if count == MAX_WARNING_MASKS:
			continue
		var to_local := lane.global_transform.affine_inverse()
		var rows := to_local.basis.transposed()
		var shape: Vector2 = warning_shapes[lane.mesh]
		earlier_rows[2 * count] = Vector3(rows.x.x, rows.x.z, to_local.origin.x)
		earlier_rows[2 * count + 1] = Vector3(rows.z.x, rows.z.z, to_local.origin.z)
		earlier_shapes[count] = Vector4(shape.x, shape.y, lane.scale.x, lane.scale.z)
		count += 1


func _make_lane() -> ArrayMesh:
	var strip := SurfaceTool.new()
	strip.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ink := Color("#721e26c9")
	var edge := Color("#f37f5add")
	for side: float in [-1.0, 1.0]:
		var outside := side * LANE_HALF_WIDTH
		var inside := side * (LANE_HALF_WIDTH - 0.024)
		for span: Vector2 in [Vector2(0.0, 0.23), Vector2(0.25, 0.55), Vector2(0.57, 0.81), Vector2(0.83, 1.0)]:
			_quad(strip, minf(inside, outside), maxf(inside, outside), span.x, span.y, 0.0, ink)
			_lane_crack(strip, Vector2(inside, span.x), Vector2(inside, span.y), 0.007, edge)
		for z: float in [0.23, 0.55, 0.81]:
			var fork := Vector2(side * 0.20, z + side * 0.040)
			_lane_crack(strip, Vector2(inside, z), fork, 0.012, ink)
			_lane_crack(strip, fork, Vector2(side * 0.14, fork.y - 0.028), 0.008, ink)
			_lane_crack(strip, fork, Vector2(side * 0.17, fork.y + 0.034), 0.006, edge)
		_lane_crack(strip, Vector2(side * 0.14, 0.74), Vector2(0, 0.79), 0.009, edge)
	_quad(strip, -LANE_HALF_WIDTH, LANE_HALF_WIDTH, 0.988, 1.0, 0.0, ink)
	return _finish_marker(strip)


func _lane_crack(strip: SurfaceTool, a: Vector2, b: Vector2, width: float, color: Color) -> void:
	var offset := (b - a).normalized().orthogonal() * width * 0.5
	var left := Vector3(a.x - offset.x, 0.001, a.y - offset.y)
	var right := Vector3(a.x + offset.x, 0.001, a.y + offset.y)
	var tip := Vector3(b.x, 0.001, b.y)
	_faces(strip, [left, right, tip], color)


func _make_sector(half_angle: float, inner_radius := .002, fill := Color.TRANSPARENT, edge := Color.TRANSPARENT) -> ArrayMesh:
	var strip := SurfaceTool.new()
	strip.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := maxi(12, ceili(24.0 * half_angle / PI))
	# Painted sector chords must enclose the circular hit boundary.
	var outer_radius := 1.0 / cos(half_angle / steps) if edge.a == 0.0 else 1.0
	for i in steps:
		var a := lerpf(-half_angle, half_angle, float(i) / steps)
		var b := lerpf(-half_angle, half_angle, float(i + 1) / steps)
		var l := Vector3(sin(a), 0, cos(a))
		var r := Vector3(sin(b), 0, cos(b))
		if edge.a > 0.0:
			_faces(strip, [l * inner_radius, l * .958, r * .958, l * inner_radius, r * .958, r * inner_radius], fill)
			_faces(strip, [l * .958, l, r, l * .958, r, r * .958], edge)
		else:
			_faces(strip, [l * inner_radius, l * outer_radius, r * outer_radius,
				l * inner_radius, r * outer_radius, r * inner_radius], fill)
	return _finish_marker(strip) if edge.a > 0.0 else strip.commit()


func _finish_marker(strip: SurfaceTool) -> ArrayMesh:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	strip.set_material(material)
	return strip.commit()


func _quad(strip: SurfaceTool, left: float, right: float, near_z: float, far_z: float, y: float, col: Color) -> void:
	var a := Vector3(left, y, near_z)
	var b := Vector3(left, y, far_z)
	var c := Vector3(right, y, far_z)
	var d := Vector3(right, y, near_z)
	_faces(strip, [a, b, c, a, c, d], col)


func _faces(strip: SurfaceTool, verts: Array, col: Color) -> void:
	for point: Vector3 in verts:
		strip.set_color(col)
		strip.add_vertex(point)

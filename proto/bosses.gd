extends Node3D

const WorldLabels := preload("res://world_labels.gd")
const Waves := preload("res://waves.gd")
const EnemyRoster := preload("res://mb/enemy_roster.gd")
const DayClock := preload("res://day_clock.gd")
const Figures := preload("res://art/encounter_figures.gd")
const Signs := preload("res://art/encounter_signs.gd")
const ToonKit := preload("res://art/toon_kit.gd")
const RigSkin := preload("res://art/hero_skin.gd")
const FieldMap := preload("res://field_map.gd")
const Enemies := preload("res://enemies.gd")
const Painted := preload("res://art/combat_library/painted_vfx.gd")
const BorgFall := preload("res://borg_fall.gd")
const SANS := preload("res://art/sans.ttf")
const PART_OFFSETS := {
	"front_head": Vector3(0,0,1.95),
	"top_back": Vector3(-.9,0,-.6),
	"rear_tail": Vector3(.22,0,-2.53)
}
const PART_RADII := {"front_head":.95,"top_back":1.01,"rear_tail":.78}
const PREY_HP_SCALE := 3.25	# Former final encounter: 2.08 wave growth x two 1.25 reinforcements.
const FIRST_ATTACK_DELAY := 3.5
const ENCOUNTER_MIST_DISTANCE := 24.0
const BORG_MIST_DISTANCE := 36.0
const BORG_ARRIVAL_DISTANCE := 8.5
const BORG_ARRIVAL_WALK_STOP := 4.35
const BORG_ARRIVAL_CLEAR_TIME := 0.20
const BORG_ARRIVAL_TURN_END := 0.72
const BORG_ARRIVAL_STOMP := 1.84
const BORG_ARRIVAL_SETTLED := 2.36
const BORG_ARRIVAL_LIFT := -0.26
const BORG_ARRIVAL_PIVOT := Vector3(0.0, 0.0, -1.45)
# The playable Borg's tusks and haunches extend past the encounter's damage radius.
const BORG_HEAD_OFFSET := 2.55
const BORG_HEAD_RADIUS := 1.33
const BORG_REAR_OFFSET := 1.65
const BORG_REAR_RADIUS := 1.15
# Model-space envelopes for the face (including tusks) and the two forelegs.
const BORG_FACE := AABB(Vector3(-1.12, 0.95, 1.4), Vector3(2.24, 1.95, 2.45))
const BORG_FORELEGS := AABB(Vector3(-1.22, 0.0, -0.28), Vector3(2.44, 1.45, 0.88))
# Front of the running alpha mesh at its field scale, including muzzle extension.
const ALPHA_BODY_RADIUS := 1.45
const CHARGE_HALF_WIDTH := 1.12
const RUNE_INTERVAL := .30
const CHECKPOINT_FIELDS := ["position", "rotation", "hp", "max_hp", "phase", "age", "cursor", "ready_at",
	"next_cast", "next_contact", "body_damage_add", "overrides", "last_part", "mood", "hold", "engaged",
	"at_camp", "next_strike", "retreat", "retreats", "raid_wave"]

enum Retreat { FIGHTING, RETURNING, HEALING }

# IDs -1 through -4 belong to the four watchtowers.
var next_combat_id := -5

class Target extends Node3D:
	var combat_id: int
	var id: String
	var kind: String
	var hp: float
	var max_hp: float
	var radius: float
	var row: Dictionary
	var body: Target
	var offset := Vector3.ZERO
	var visual: Node3D
	var visual_meshes: Array[Node]
	var parts: Array[Target] = []
	var phase: Dictionary = {}
	var age := 0.0
	var cursor := 0
	var ready_at := {}
	var next_cast := 1.3
	var next_contact := 0.0
	var first_borg_sighting := false
	var borg_arrival := false
	var borg_clear_time := 0.0
	var borg_walk_side := 0.0
	var cast: Dictionary = {}
	var forced_defender := 0
	var forced_until := 0.0
	var force_mark: Sprite3D
	var mark_until := 0.0
	var notice := ""
	var notice_until := 0.0
	var body_damage_add := 0.0
	var overrides := {}
	var last_part := ""
	var skin: RigSkin	# set for rigged figures: clips advance in step() and skin in the toon shader
	var player: AnimationPlayer
	# Named lair boss only: &"sleep" | &"awake" | &"home" | &"raid" (empty for the others).
	var mood := &""
	var hold := 0.0	# roar after waking: stands and snarls before it acts
	var engaged := false	# raid: turned on the hero instead of the camp
	var at_camp := false
	var next_strike := 0.0
	var cue: Label3D
	var retreat := Retreat.FIGHTING
	var retreats := 0
	var raid_wave := 0
	var retreat_mark: Label3D

var encounters: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/encounters.json"))
var active: Array[Target] = []
var waiting_borg: Target
var borg_fall: BorgFall
var settled_borg: Target
var spawned: Dictionary = {}
var words: RefCounted
var named_down := false	# the lair boss is dead (the minimap dims the lair)
var named_early := false	# ...and it died before its raid (the banner shows the bonus)
var lair_ring: MeshInstance3D
var prey_rows: Dictionary = {}


func _init() -> void:
	prey_rows[encounters.boss.id] = encounters.boss
	for row: Dictionary in encounters.get("prototype_prey", []):
		var prey: Dictionary = encounters.boss.duplicate(true)
		prey.id = row.id
		prey.kill_reward = row.kill_reward
		prey.corpse_drops = row.corpse_drops
		for index in prey.parts.size():
			var part: Dictionary = prey.parts[index]
			var item: String = row.part_drops[index]
			part.id = row.id + "_" + part.position
			part.display_key = "materials." + item + ".name"
			part.drop_item_id = item
			part.drop_count_min = 1
			part.drop_count_max = 1
			part.erase("bonus_drop")
		prey_rows[row.id] = prey


func owns(target) -> bool:
	return target is Target


func is_targetable(target) -> bool:
	return not owns(target) or (target.body != null and target.body != waiting_borg
		and target.body.hp > 0.0 and target.body.retreat == Retreat.FIGHTING)


func _target(game, row: Dictionary, kind: String, hp: float, radius: float, listed := true) -> Target:
	var t := Target.new()
	t.combat_id = next_combat_id
	next_combat_id -= 1
	t.id = row.id
	t.kind = kind
	t.hp = hp
	t.max_hp = hp
	t.radius = radius
	t.row = row
	add_child(t)
	t.add_to_group("boss")
	if listed:
		game.pack.append(t)
	return t


# Half extents of the open field in view-local metres (see field_map.gd).
func _limits(_game) -> Vector2:
	return FieldMap.HALF


func _clamp_point(game, point: Vector3) -> Vector3:
	var regions = game.get("regions")
	var p: Vector3 = regions.clamp_position(point, 0.5) if regions != null else FieldMap.clamp_world(point)
	return Vector3(p.x, 0.0, p.z)


func _spawn(game, row: Dictionary, final: bool, index: int, restoring := false, waiting := false) -> Target:
	words = game.words
	if EnemyRoster.enabled(game) and not restoring and not row.has("native"):
		row = _native_hunt_row(row)
	if not waiting:
		spawned[row.id] = true
	var lair := bool(row.get("lair", false))
	var hp_scale := 1.0
	if final and not row.has("native"):
		var growth: float = game.enemy_growth_mult() if game.has_method("enemy_growth_mult") else 1.0
		# Preserve the prey encounter's combat tuning independently of raid progression.
		hp_scale = PREY_HP_SCALE * Waves.difficulty_hp_scale(3, growth)
	var body_hp := float(row.total_hp if final else row.hp) * hp_scale
	if final and not row.has("native") and game.get("waves") != null:
		# Later hunts face a tougher body; the breakable parts keep their original HP.
		var prey: Dictionary = Waves.rules.prey
		body_hp *= minf(float(prey.body_hp_max_mult), 1.0 + game.waves.wave * float(prey.body_hp_per_raid))
	# A sleeper stays out of the pack: no auto weapon wakes it from the camp.
	var core := _target(game,row,"final" if final else "mini",roundf(body_hp),
		float(row.collider_radius_m) if final else (.80 if index == 0 else .67), not lair and not waiting)
	core.body = core
	var h: Vector3 = game.hero.position
	if final:
		# Borg is field prey. The legacy standalone encounter keeps its own entrance.
		var hunt = game.get("hunt_trails")
		core.position = FieldMap.world(hunt.nest if hunt != null else FieldMap.RAID_GATE)
	elif lair:
		core.position = FieldMap.lair_world()
		h = FieldMap.camp_world()
	else:
		# Across the screen from the hero, on the field.
		var hl := FieldMap.local(h)
		var at := hl + Vector2(-9.0 if hl.x > 0 else 9.0, -6.0 if hl.y > 0 else 6.0)
		core.position = FieldMap.clamp_world(FieldMap.world(at), .8)
	var facing := FieldMap.world(Vector2(-0.45, 1.0)) if waiting else core.position.direction_to(h)
	core.rotation.y = atan2(facing.x, facing.z)
	if not waiting:
		active.append(core)
	if final:
		core.phase = row.phases[0]
		core.visual = Figures.colossus()
	else:
		core.visual = Figures.alpha() if index == 0 else Figures.commander()
	ToonKit.boss_ink(core.visual)
	ToonKit.mark_actor(core.visual)
	core.add_child(core.visual)
	_rig(core)
	if game.has_method("add_shadow"):
		var r := core.radius
		game.add_shadow(core,Vector3(r,.95,r*.90))
	if final:
		for part: Dictionary in row.parts:
			var t := _target(game,part,"part",roundf(float(part.part_hp) * hp_scale),PART_RADII[part.position], not waiting)
			t.body = core
			t.offset = PART_OFFSETS[part.position]
			_bind_part_visual(core, t)
			core.parts.append(t)
		_position_parts(core)
	if waiting:
		return core
	if not restoring:
		game.record_event("boss_spawn" if final else "mini_spawn",core.id)
		if not final and core.id == "miniboss_briar_alpha":
			_present(game, "miniboss.briar_alpha.spawn", core.position)
	if lair:
		_den(core)
		return core
	if final and not restoring:
		_intro(game, core)
	elif restoring and core.id == "borg":
		var profile = game.get("profile")
		if profile != null:
			profile.mark_borg_intro_seen()
	return core


func reset_prey(id: String) -> void:
	spawned.erase(id)
	if id == "borg" and is_instance_valid(settled_borg):
		settled_borg.queue_free()
		settled_borg = null


func raid_active(number: int) -> bool:
	return active.any(func(core): return core.raid_wave == number and core.hp > 0.0)


func lair_raid_active() -> bool:
	return raid_active(int(Waves.rules.timeline.first_big_raid_wave))


func _native_hunt_row(row: Dictionary) -> Dictionary:
	for zone: Dictionary in EnemyRoster.TABLE.regions.values():
		if row.id == zone.prey.id or (zone.prey.id == "akra" and row.id == "ark_04"):
			var tuned := EnemyRoster.tune_boss(row, zone.prey.unit)
			tuned.native_reward = zone.prey
			return tuned
	if row.id == encounters.minibosses[0].id:
		var reference: Dictionary = EnemyRoster.TABLE.regions.meadow.small_boss
		# The opening alpha teaches pattern dodging with authored HP costs.
		# Native stats still govern HP, defenses, rewards and movement; do not
		# inflate these two warnings by the imported basic-attack ratio.
		var tuned := EnemyRoster.tune_boss(row, reference.unit, 0, false)
		tuned.native_reward = reference
		return tuned
	return row


func _raid_commander_row(game, number: int, native: bool, source_day := 0) -> Dictionary:
	var row: Dictionary = encounters.minibosses[0].duplicate(true)
	row.id = "raid_commander"
	row.lair = false
	if native:
		var day := source_day if source_day > 0 else DayClock.raid_day(number)
		var stage := EnemyRoster.commander_reference(day)
		var easy: bool = game.difficulty_id == "easy"
		var level := int(stage.level_base if easy else stage.level_normal)
		row = EnemyRoster.tune_boss(row, stage.unit, level)
		row.native_day = day
		row.native_reward = {"xp": 300 + 100 * (level - 5), "bounty_dice": stage.bounty_dice}
		# Night HP grows from a common baseline under the day clock.
		var first := EnemyRoster.commander_reference(1)
		var first_level := int(first.level_base if easy else first.level_normal)
		row.hp = float(EnemyRoster.stats(first.unit, first_level).hp) * EnemyRoster.STRENGTH_SCALE
	return row


func spawn_raid_commander(game, number: int, hp_scale: float) -> void:
	var core := _spawn(game, _raid_commander_row(game, number, EnemyRoster.enabled(game)), false, 1)
	core.phase = {"unlocked_patterns": core.row.patterns.map(func(pattern): return pattern.id)}
	core.mood = &"raid"
	core.raid_wave = number
	core.position = FieldMap.world(FieldMap.RAID_GATE)
	core.hp = core.hp * hp_scale if core.row.has("native") else roundf(core.hp * hp_scale)
	core.max_hp = core.hp
	game.enemies.track(core)
	game.record_event("raid_commander", core.id)


func checkpoint_state() -> Dictionary:
	var targets: Array = []
	for core in active:
		if core.hp <= 0.0:
			continue
		var target := {"id": core.id, "combat_id": core.combat_id, "parts": {}, "part_ids": {}, "native_enemy": core.row.has("native")}
		if core.row.has("native_day"):
			target.native_day = core.row.native_day
		for key in CHECKPOINT_FIELDS:
			target[key] = core.get(key)
		for part in core.parts:
			target.parts[part.id] = part.hp
			target.part_ids[part.id] = part.combat_id
		targets.append(target)
	return {"next_combat_id": next_combat_id, "targets": targets, "spawned": spawned, "named_down": named_down, "named_early": named_early}


func restore_checkpoint(game, state: Dictionary) -> void:
	for target: Dictionary in state.targets:
		var core: Target
		if prey_rows.has(target.id):
			var row: Dictionary = prey_rows[target.id]
			core = _spawn(game, _native_hunt_row(row) if target.get("native_enemy", false) else row, true, 0, true)
		elif target.id == "raid_commander":
			var number := int(target.raid_wave)
			# Older native saves used eight raid slots a day.
			var source_day := int(target.get("native_day", ceili(float(number) / EnemyRoster.SOURCE_RAIDS_PER_DAY)))
			core = _spawn(game, _raid_commander_row(game, number, target.get("native_enemy", false), source_day), false, 1, true)
		else:
			for index in encounters.minibosses.size():
				var row: Dictionary = encounters.minibosses[index]
				if row.id == target.id:
					core = _spawn(game, _native_hunt_row(row) if target.get("native_enemy", false) else row, false, index, true)
					break
		if core == null:
			continue
		core.combat_id = int(target.get("combat_id", core.combat_id))
		for key in CHECKPOINT_FIELDS:
			core.set(key, target[key])
		if core.cue:
			core.cue.visible = core.mood == &"sleep"
			if not core.cue.visible:
				game.pack.append(core)
		for part in core.parts:
			part.combat_id = int(target.get("part_ids", {}).get(part.id, part.combat_id))
			part.hp = float(target.parts[part.id])
			part.visual.visible = part.hp > 0.0
			if part.hp <= 0.0:
				game.pack.erase(part)
		_position_parts(core)
		if core.retreat != Retreat.FIGHTING:
			_show_retreat_marker(core)
			for body_part: Target in [core] + core.parts:
				game.pack.erase(body_part)
				game.enemies.forget(body_part)
	next_combat_id = int(state.get("next_combat_id", next_combat_id))
	spawned = state.spawned
	named_down = state.named_down
	named_early = state.named_early


# The named boss curls up in its lair: a slow "Zz" over it and a faint ring
# on the floor where it will wake.
func _den(core: Target) -> void:
	var ids := []
	for row: Dictionary in core.row.get("patterns", []):
		ids.append(row.id)
	core.phase = {"unlocked_patterns": ids}
	core.mood = &"sleep"
	core.cue = Label3D.new()
	WorldLabels.track(core.cue)
	core.cue.text = _text("encounter.asleep_mark")
	core.cue.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	core.cue.font_size = 72
	core.cue.outline_size = 14
	core.cue.pixel_size = .011
	core.cue.modulate = Color("#fff4d8")
	core.cue.outline_modulate = Color("#203b38")
	core.cue.position = Vector3(.3,2.3,0)
	core.add_child(core.cue)
	lair_ring = Signs.ring(float(core.row.get("wake_radius_m", FieldMap.LAIR_RADIUS)), .09, Signs.WARN)
	add_child(lair_ring)
	lair_ring.position = FieldMap.lair_world()+Vector3.UP*.04


# Rigged figures (the CC0 alpha wolf) are skinned in their toon shader, as the
# hero is, and their clips are advanced here: phone drivers that drop engine
# skinning would otherwise show the miniboss sliding in its bind pose.
func _rig(core: Target) -> void:
	var players := core.visual.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		return
	var skin := RigSkin.new()
	if not skin.bind(core.visual):
		return
	core.skin = skin
	core.player = players[0]
	core.player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL


func _animate(delta: float, game, core: Target) -> void:
	var close := core.position.distance_to(game.hero.position) <= core.radius + 1.1
	var clip := &"attack" if close and core.player.has_animation(&"attack") else &"run"
	var pace := 1.0
	if core.retreat == Retreat.RETURNING:
		clip = &"run"
	elif core.retreat == Retreat.HEALING and core.player.has_animation(&"idle"):
		clip = &"idle"
	elif core.mood == &"sleep":
		clip = &"idle"	# no lying clip in the pack: a slowed idle reads as breathing
		pace = .45
	elif core.mood != &"":
		if core.hold > 0.0 or core.at_camp:
			clip = &"attack"
		elif not core.cast.is_empty():
			var dash: bool = core.cast.stage == "attack" and core.cast.row.id == "briar_lunge"
			clip = &"run" if dash else (&"attack" if core.cast.stage == "attack" else &"idle")
		if not core.player.has_animation(clip):
			clip = &"run"
	if core.player.current_animation != clip:
		core.player.play(clip, 0.15)
	core.player.advance(delta*pace)
	core.skin.update()


func _bind_part_visual(core: Target, part: Target) -> void:
	var mesh_name := str(part.row.get("model_node", ""))
	part.visual = core.visual.find_child(mesh_name, true, false) as MeshInstance3D if not mesh_name.is_empty() else null
	if not part.visual:
		part.visual = Figures.attachment(part.row.position)
		ToonKit.mark_actor(part.visual)
		core.visual.add_child(part.visual)
	part.visual.visible = part.hp > 0.0


func refresh_final_model() -> void:
	var targets := active.duplicate()
	if waiting_borg != null:
		targets.append(waiting_borg)
	for core: Target in targets:
		if core.kind != "final":
			continue
		var previous := core.visual
		core.visual = Figures.colossus()
		core.visual.transform = previous.transform
		ToonKit.boss_ink(core.visual)
		ToonKit.mark_actor(core.visual)
		core.add_child(core.visual)
		for part: Target in core.parts:
			_bind_part_visual(core, part)
		previous.free()


func _position_parts(core: Target) -> void:
	for t in core.parts:
		if t.hp > 0:
			t.position = core.position + t.offset.rotated(Vector3.UP,core.rotation.y)


func borg_body() -> Target:
	for core in active:
		if core.id == "borg" and core.hp > 0.0 and not core.is_queued_for_deletion():
			return core
	return null


# Each circle stores its ground centre in xy and its radius in z.
func borg_body_circles(core: Target) -> PackedVector3Array:
	var center := Vector2(core.position.x, core.position.z)
	var forward := Vector2(sin(core.rotation.y), cos(core.rotation.y))
	var head := center + forward * BORG_HEAD_OFFSET
	var rear := center - forward * BORG_REAR_OFFSET
	return PackedVector3Array([
		Vector3(center.x, center.y, core.radius),
		Vector3(head.x, head.y, BORG_HEAD_RADIUS),
		Vector3(rear.x, rear.y, BORG_REAR_RADIUS),
	])


func borg_body_clear(core: Target, at: Vector3, padding: float) -> bool:
	var point := Vector2(at.x, at.z)
	for circle in borg_body_circles(core):
		if point.distance_squared_to(Vector2(circle.x, circle.y)) < (circle.z + padding) ** 2:
			return false
	return true


func borg_body_reach(core: Target, direction: Vector2, padding: float) -> float:
	var center := Vector2(core.position.x, core.position.z)
	var reach := 0.0
	for circle in borg_body_circles(core):
		var offset := Vector2(circle.x, circle.y) - center
		var along := offset.dot(direction)
		var across := offset.cross(direction)
		var width := (circle.z + padding) ** 2 - across * across
		if width >= 0.0:
			reach = maxf(reach, along + sqrt(width))
	return reach


func nearby_final_encounter(hero: Vector3) -> Target:
	for core: Target in active:
		if core.kind != "final" or core.hp <= 0.0 or core.mood == &"sleep":
			continue
		var reach := BORG_MIST_DISTANCE if core.id == "borg" else ENCOUNTER_MIST_DISTANCE
		if not core.cast.is_empty() or core.position.distance_squared_to(hero) <= reach * reach:
			return core
	return null


func visual_bounds_points(core: Target) -> PackedVector3Array:
	if core.visual_meshes.is_empty() or not is_instance_valid(core.visual_meshes[0]):
		core.visual_meshes = core.visual.find_children("*", "MeshInstance3D", true, false)
	var points := PackedVector3Array([core.position])
	for mesh: MeshInstance3D in core.visual_meshes:
		if not mesh.is_visible_in_tree():
			continue
		var box := mesh.get_aabb()
		for i in 8:
			points.append(mesh.to_global(box.get_endpoint(i)))
	return points


func offscreen_borg_direction(camera: Camera3D, core: Target) -> Vector2:
	if core == null or core.id != "borg":
		return Vector2.ZERO
	var view := camera.get_viewport().get_visible_rect()
	var face := _project_box(camera, core.visual.global_transform, BORG_FACE)
	if view.intersects(face) and not camera.is_position_behind(core.visual.to_global(BORG_FACE.get_center())):
		return Vector2.ZERO
	return (face.get_center() - view.get_center()).normalized()


func borg_front_regions(camera: Camera3D, core: Target) -> Array[Rect2]:
	var body := core.visual.global_transform
	return [_project_box(camera, body, BORG_FACE), _project_box(camera, body, BORG_FORELEGS)]


func _project_box(camera: Camera3D, body: Transform3D, box: AABB) -> Rect2:
	var rect := Rect2(camera.unproject_position(body * box.position), Vector2.ZERO)
	for i in range(1, 8):
		rect = rect.expand(camera.unproject_position(body * box.get_endpoint(i)))
	return rect


func warning_exits(camera: Camera3D) -> Dictionary:
	var view := camera.get_viewport().get_visible_rect()
	var exits := {}
	var overflow_by_edge := {}
	for core: Target in active:
		var cast := core.cast
		if core.kind != "final" or cast.get("stage") != "warning":
			continue
		var charge: bool = cast.row.id == "moonlit_charge"
		var lane_direction := Vector2.ZERO
		if charge:
			lane_direction = (camera.unproject_position(cast.origin + cast.dir)
					- camera.unproject_position(cast.origin)).normalized()
		for marker: MeshInstance3D in cast.nodes:
			if not marker.is_visible_in_tree():
				continue
			for vertex: Vector2 in marker.get_meta("warning_outline"):
				var point := camera.unproject_position(marker.to_global(Vector3(vertex.x, 0.0, vertex.y)))
				if view.has_point(point):
					continue
				var radial := point - view.get_center()
				var ratio := radial / (view.size * 0.5)
				var edge := Vector2(signf(ratio.x), 0) if absf(ratio.x) >= absf(ratio.y) else Vector2(0, signf(ratio.y))
				var overflow := ratio.dot(edge) - 1.0
				if overflow <= float(overflow_by_edge.get(edge, -INF)):
					continue
				overflow_by_edge[edge] = overflow
				exits[edge] = [radial.normalized(), lane_direction if charge else radial.normalized()]
	return exits


func _notice(core: Target, message: String, seconds: float) -> void:
	core.notice = message
	core.notice_until = core.age + seconds


func status() -> Dictionary:
	# A sleeping lair boss is not a threat yet: no encounter bar.
	var core: Target = null
	for i in range(active.size()-1,-1,-1):
		if active[i].mood != &"sleep":
			core = active[i]
			break
	if core == null:
		return {}
	var bars := []
	for t in core.parts:
		bars.append({"id":t.id,"name":_part_name(t),"hp":t.hp,"max_hp":t.max_hp})
	var action := ""
	if core.retreat == Retreat.RETURNING:
		action = _text("encounter.prey_returning")
	elif core.retreat == Retreat.HEALING:
		action = _text("encounter.prey_healing")
	elif core.age < core.notice_until:
		action = core.notice
	elif not core.cast.is_empty():
		action = _text("encounter.stun") if core.cast.stage == "stun" else _text("encounter.patterns."+str(core.cast.row.id))
	return {"id":core.id,"name":_name(core),"hp":core.hp,"max_hp":core.max_hp,
		"phase":int(core.phase.get("phase",1)),"parts":bars,"kind":core.kind,"notice":action,
		"retreating":core.retreat != Retreat.FIGHTING}


# The alpha exposes itself as it winds up the marked lunge or howl.
func counter_multiplier(target: Target) -> float:
	var core := target.body
	if target != core or core.cast.get("stage", "") != "warning":
		return 1.0
	return float(core.row.get("telegraph_counter_multiplier", 1.0))


func hit(game, target: Target, damage: float, knock: Vector3, weapon_part_multiplier := 1.0, manual := false) -> void:
	if target.hp <= 0 or damage <= 0 or target.body.hp <= 0 or not is_targetable(target):
		return
	var core := target.body
	if core.mood == &"sleep":
		_wake(game,core)
	if target.kind == "part":
		var factor := weapon_part_multiplier * (1.0 + float(game.stat("part_damage_multiplier_add")))
		target.hp = maxf(0.0,target.hp-damage*factor)
		if target.hp <= 0:
			_break_part(game,core,target)
		return
	var previous_hp := core.hp
	core.hp = maxf(0.0,core.hp-damage*(1.0+core.body_damage_add))
	if core.hp <= 0:
		_defeat(game, core, manual, knock)
	elif core.kind == "final" and int(core.phase.phase) == 1:
		var next: Dictionary = core.row.phases[1]
		if core.hp/core.max_hp <= float(next.hp_ratio_max):
			core.phase = next
			core.cursor = next.unlocked_patterns.size()-1
			for pid in core.ready_at:
				var remaining := maxf(0,float(core.ready_at[pid])-core.age)
				core.ready_at[pid] = core.age+remaining*float(next.pattern_cooldown_multiplier)
			_notice(core,_text("encounter.phase_2"),1.25)
			game.record_event("phase_2",core.id)
			_present(game, "boss.borg.phase2", core.position)
	if core.hp > 0.0 and core.kind == "final" and game.get("hunt_trails") != null:
		var rules: Dictionary = Waves.rules.prey
		var threshold := core.max_hp * float(rules.flee_hp_ratio)
		if core.id == rules.id and core.retreats < int(rules.flee_max_count) and previous_hp >= threshold and core.hp < threshold:
			_start_retreat(game, core)


func _start_retreat(game, core: Target) -> void:
	if core.borg_arrival:
		core.borg_arrival = false
		core.visual.rotation.x = 0.0
		core.visual.position = Vector3.ZERO
	core.retreat = Retreat.RETURNING
	core.retreats += 1
	_clear_cast(core)
	core.visual.rotation.z = 0.0
	_show_retreat_marker(core)
	for target: Target in [core] + core.parts:
		game.pack.erase(target)
		game.enemies.forget(target)
	game.record_event("prey_flee", core.id)


func _show_retreat_marker(core: Target) -> void:
	if core.retreat_mark == null:
		core.retreat_mark = Label3D.new()
		WorldLabels.track(core.retreat_mark)
		core.retreat_mark.font = SANS
		core.retreat_mark.font_size = 54
		core.retreat_mark.outline_size = 13
		core.retreat_mark.pixel_size = 0.009
		core.retreat_mark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		core.retreat_mark.no_depth_test = true
		core.retreat_mark.modulate = Color("#fff0c9")
		core.retreat_mark.outline_modulate = Color("#203a35")
		core.retreat_mark.position = Vector3.UP * 3.6
		core.add_child(core.retreat_mark)
	core.retreat_mark.text = _text("encounter.prey_untargetable")
	core.retreat_mark.show()


func _step_retreat(delta: float, game, core: Target, hero_available: bool) -> void:
	var rules: Dictionary = Waves.rules.prey
	if core.retreat == Retreat.RETURNING:
		var nest := FieldMap.world(game.hunt_trails.nest)
		_walk(delta, game, core, nest, 0.0, float(rules.flee_speed_mult))
		if core.position.distance_squared_to(nest) <= 0.01:
			core.position = nest
			core.visual.position.y = 0.0
			core.retreat = Retreat.HEALING
			game.record_event("prey_nest", core.id)
	elif core.retreat == Retreat.HEALING:
		var resume_hp := core.max_hp * float(rules.flee_resume_hp_ratio)
		core.hp = minf(resume_hp, core.hp + core.max_hp * float(rules.flee_regen_ratio_per_sec) * delta)
		if core.hp >= resume_hp or (hero_available and game.hunt_trails.near_nest(game.hero.position)):
			core.retreat = Retreat.FIGHTING
			core.retreat_mark.hide()
			core.next_cast = core.age + 0.70
			core.next_contact = core.age + 0.70
			for target: Target in [core] + core.parts:
				if target.hp > 0.0:
					game.pack.append(target)
			game.record_event("prey_resume", core.id)
	_position_parts(core)
	if core.retreat == Retreat.FIGHTING:
		game.enemies.track(core)
		for part in core.parts:
			game.enemies.track(part)


func _break_part(game, core: Target, part: Target) -> void:
	game.pack.erase(part)
	game.enemies.forget(part)
	part.remove_from_group("boss")
	_sever(core,part)
	part.visual.visible = false
	core.last_part = part.id
	var effect: Dictionary = part.row.break_effect
	if effect.has("boss_damage_taken_multiplier_add"):
		core.body_damage_add += float(effect.boss_damage_taken_multiplier_add)
	if effect.has("pattern_id"):
		core.overrides[effect.pattern_id] = effect
		# A warning already on the floor must match the newly weakened attack.
		if not core.cast.is_empty() and core.cast.stage == "warning" and core.cast.row.id == effect.pattern_id:
			_shape_cast(game,core)
	var count: int = game.rng.randi_range(int(part.row.drop_count_min),int(part.row.drop_count_max))
	var bonus: Dictionary = part.row.get("bonus_drop", {})
	if not bonus.is_empty():
		_reward_prey(game, bonus.item_id, int(bonus.count), part.position)
	var part_name := _part_name(part)
	_reward_prey(game, part.row.drop_item_id, count, part.position, part_name)
	_notice(core, _text("encounter.part_broken", {"name": part_name}), 1.45)
	game.record_event("part_break",part.id)


func _reward_prey(game, id: String, count: int, point: Vector3, broken_part := "") -> void:
	if game.has_method("reward_prey_material"):
		game.reward_prey_material(id, count, point, broken_part)
	else:
		game.reward_material(id, count, point)


# Keep the fracture at the struck limb while its parent turns or dies.
func _sever(core: Target, part: Target) -> void:
	var fragment := Node3D.new()
	add_child(fragment)
	var height := 1.7
	match str(part.row.position):
		"front_head": height = 1.5
		"rear_tail": height = 1.38
	part.set_meta(&"fracture_height", height)
	fragment.position = part.position+Vector3.UP*height
	var shell := MeshInstance3D.new()
	var original := part.visual as MeshInstance3D
	shell.mesh = original.mesh
	for surface in shell.mesh.get_surface_count():
		shell.set_surface_override_material(surface, original.get_surface_override_material(surface))
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fragment.add_child(shell)
	shell.global_transform = part.visual.global_transform
	var outward := core.position.direction_to(part.position)
	var mid := fragment.position + outward * 0.92 + Vector3.UP * 0.64
	var tween := fragment.create_tween()
	tween.tween_property(fragment, "position", mid, 0.17).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(fragment, "rotation:z", 0.49, 0.17)
	tween.tween_property(fragment, "position", Vector3(mid.x, 0.16, mid.z) + outward * 0.92, 0.31).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(fragment, "scale", Vector3.ONE * 0.42, 0.31)
	tween.parallel().tween_property(fragment, "rotation:z", 1.53, 0.31)
	tween.tween_callback(fragment.queue_free)
	if str(part.row.position) == "front_head":
		part.set_meta(&"tusk_outward", outward)
		if DisplayServer.get_name() != "headless":
			_scatter_tusk_chips(fragment.position + outward * 0.6, outward)


func _scatter_tusk_chips(origin: Vector3, outward: Vector3) -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera:
		return
	var view := camera.global_basis.orthonormalized()
	var side := outward.cross(Vector3.UP)
	for i in 9:
		var chip := Painted.sprite(Painted.DELIVERY, false, false, false)
		chip.frame_coords = Vector2i(i % 4, 3)
		add_child(chip)
		var lateral := (i - 4) * 0.82
		var drift := outward * (1.5 + 0.37 * (i % 4)) + side * lateral
		var start := origin + side * (lateral * 0.14) + Vector3.UP * (0.13 * (i % 3))
		var arc := 0.84 + 0.42 * (i % 4)
		var spin := (3.0 + 0.8 * (i % 4)) * (1.0 if i % 2 == 0 else -1.0)
		var size := 0.31 + 0.055 * (i % 4)
		var animate := func(phase: float) -> void:
			chip.position = start + drift * ease(phase, 1.26)
			chip.position.y = maxf(0.19, start.y + arc * phase - 3.22 * phase * phase)
			chip.basis = (view * Basis(Vector3.BACK, i * 0.88 + spin * phase)).scaled(Vector3.ONE * size)
			chip.modulate.a = 1.0 - smoothstep(0.79, 1.0, phase)
		animate.call(0.0)
		var flight := chip.create_tween()
		flight.tween_method(animate, 0.0, 1.0, 0.56 + 0.025 * (i % 4))
		flight.tween_callback(chip.queue_free)


func _defeat(game, core: Target, manual := false, knock := Vector3.ZERO) -> void:
	if not active.has(core):
		return
	_clear_cast(core)
	if core.force_mark != null:
		core.force_mark.hide()
	active.erase(core)
	for part in core.parts:
		game.pack.erase(part)
		game.enemies.forget(part)
		part.queue_free()
	game.pack.erase(core)
	game.enemies.forget(core)
	core.remove_from_group("boss")
	if core.id == "borg" and game.has_method("begin_borg_fall"):
		game.begin_borg_fall(core, knock)
	game.kills += 1
	if core.row.has("native_reward"):
		var ref: Dictionary = core.row.native_reward
		var bounty := int(ref.get("bounty", 0))
		if ref.has("bounty_dice"):
			bounty = int(ref.bounty_dice[2])
			for roll in int(ref.bounty_dice[0]):
				bounty += game.rng.randi_range(1, int(ref.bounty_dice[1]))
		game.earn_gold(bounty)
		var xp := int(ref.xp)
		if game.get("form_progression") == true:
			xp = mini(xp, 120 if core.kind == "mini" else 300)
		game.drop_enemy_xp(core.position, xp, manual)
	if core.kind == "mini":
		var drop: Dictionary = core.row.guaranteed_drop
		game.reward_material(drop.item_id,int(drop.count),core.position)
		# Hunting the named boss before its raid pays extra.
		var w = game.get("waves")
		var before_raid: bool = int(w.wave) < int(Waves.rules.timeline.first_big_raid_wave) if w != null \
			else game.elapsed < float(core.row.get("raid_sec", 0.0))
		var early: bool = core.mood != &"" and core.mood != &"raid" and before_raid
		var share := 1.0 + (float(core.row.get("early_kill_xp_bonus", 0.0)) if early else 0.0)
		var raid_share := float(Waves.rules.hunt_rewards.raid_share) if core.mood == &"raid" or core.raid_wave > 0 else 1.0
		if not core.row.has("native_reward"):
			game.reward_enemy_purse("mini_boss", raid_share)
			game.xp_surge(core.position, 2, share, manual, raid_share)
		game.record_event("mini_kill",core.id)
		if core.id == "miniboss_briar_alpha":
			_present(game, "miniboss.briar_alpha.die", core.position)
			if game.get("form_progression") == true:
				game.form_controls.reward_alpha()
				game.reward_material("warden_hound_core", 1, core.position)
		if core.row.get("lair", false):
			named_down = true
			named_early = early
			if lair_ring:
				lair_ring.visible = false
			var awaken = game.get("awaken")
			if awaken:
				awaken.refresh()
			game.record_event("named_down",core.id)
	else:
		var reward: Dictionary = core.row.kill_reward
		var borg_reward: bool = core.id == "borg" and game.has_method("reward_borg_material")
		if borg_reward:
			game.reward_borg_material(reward.item_id, int(reward.count), core.position, true)
		else:
			_reward_prey(game, reward.item_id, int(reward.count), core.position)
		for drop: Dictionary in core.row.get("corpse_drops",[]):
			if borg_reward:
				game.reward_borg_material(drop.item_id, int(drop.count), core.position, false)
			else:
				_reward_prey(game, drop.item_id, int(drop.count), core.position)
		if borg_fall == null or borg_fall.core != core:
			_corpse(core)
		game.record_event("boss_kill",core.id)
		_present(game, "boss.borg.die", core.position)
	if borg_fall == null or borg_fall.core != core:
		core.queue_free()
	if core.kind == "final":
		if game.has_method("prey_defeated"):
			game.prey_defeated()
		else:
			game.finish(true)


func step(delta: float, game) -> void:
	words = game.words
	var hero_available: bool = not game.has_method("hero_downed") or not game.hero_downed()
	for i in encounters.minibosses.size():
		var row: Dictionary = encounters.minibosses[i]
		# A lair boss is placed asleep as soon as the field run starts.
		if not spawned.has(row.id) and (row.get("lair", false) or game.elapsed >= float(row.spawn_sec)):
			_spawn(game,row,false,i)
	var waves = game.get("waves")
	var hunt = game.get("hunt_trails")
	var final: Dictionary = prey_rows.get(game.get("expedition_target"), encounters.boss)
	if not spawned.has(final.id):
		if waves == null and game.elapsed >= float(final.spawn_sec):
			_spawn(game,final,true,0)
		elif hunt != null and hunt.nest_revealed:
			if final.id == "borg" and game.get("form_progression") == true and hunt.nest == FieldMap.PREY_NEST:
				if waiting_borg == null:
					waiting_borg = _spawn(game, final, true, 0, false, true)
				if hero_available and waiting_borg.position.distance_squared_to(game.hero.position) <= BORG_ARRIVAL_DISTANCE ** 2:
					_step_waiting_borg(delta, game)
				else:
					waiting_borg.borg_clear_time = 0.0
					waiting_borg.borg_walk_side = 0.0
			elif hero_available and hunt.near_nest(game.hero.position):
				_spawn(game, final, true, 0)
	for core in active:
		var control: Vector2 = game.form_controls.enemy_control(core) if game.get("form_progression") == true else Vector2.ONE
		if control.y <= 0.0 and core.retreat == Retreat.FIGHTING:
			continue
		var previous_age := core.age
		core.age += delta
		if core.force_mark != null and core.force_mark.visible:
			Enemies.fade_challenge(core.force_mark, core.mark_until - core.age)
		if core.forced_defender != 0:
			_defender(game, core)
		if core.borg_arrival and core.retreat == Retreat.FIGHTING:
			_step_borg_arrival(game, core, previous_age, delta)
		if core.row.has("native"):
			core.hp = minf(core.max_hp, core.hp + float(core.row.native.hp_regen) * EnemyRoster.STRENGTH_SCALE * delta)
		if core.retreat != Retreat.FIGHTING:
			_step_retreat(delta, game, core, hero_available)
			if core.skin:
				_animate(delta, game, core)
			continue
		if core.mood != &"":
			_mood(delta,game,core,hero_available)
		if core.mood == &"sleep":
			_doze(delta,game,core)
			continue
		if not core.cast.is_empty():
			_cast_step(delta,game,core)
		elif core.mood in [&"home", &"raid"] or (hero_available and core.mood != &""):
			_prowl(delta,game,core)
		elif hero_available and not core.borg_arrival:
			_pursue(delta,game,core)
			if core.kind == "final" and core.age >= core.next_cast:
				_choose_cast(game,core)
		_position_parts(core)
		if core.skin:
			_animate(delta, game, core)
		game.enemies.track(core)
		for part in core.parts:
			game.enemies.track(part)
		if core.mood == &"home" or not hero_available:
			continue
		if core.age >= core.next_contact and core.cast.is_empty():
			var defender := _defender(game, core)
			var point: Vector3 = game.enemies._target_position(game, defender)
			var contact := core.radius + .35
			if core.id == "miniboss_briar_alpha":
				contact = ALPHA_BODY_RADIUS + game.enemies._target_radius(game, defender) + 0.015
			if core.position.distance_to(point) <= contact:
				core.next_contact = core.age + .85
				game.enemies._damage_target(game, defender, float(core.row.contact_damage), core)


func force_taunt(game, core: Target, source: int, seconds: float) -> void:
	if not is_instance_valid(core) or not is_targetable(core) or not _can_turn(core):
		return
	var duration := seconds * float(core.row.get("force_taunt_duration_mult", 0.0))
	var position: Vector3 = game.enemies._target_position(game, source)
	if duration <= 0.0 or not position.is_finite():
		return
	core.forced_defender = source
	core.forced_until = core.age + duration
	if DisplayServer.get_name() != "headless":
		if core.force_mark == null:
			core.force_mark = Enemies.force_taunt_mark(core, 2.85)
		core.mark_until = core.age + minf(duration, Enemies.CHALLENGE_FLASH_SEC)
		Enemies.fade_challenge(core.force_mark, core.mark_until - core.age)


func _can_turn(core: Target) -> bool:
	return not core.borg_arrival and core.retreat == Retreat.FIGHTING \
		and core.mood in [&"", &"awake"] and not core.phase.get("ignore_force_taunt", false)


func _defender(game, core: Target) -> int:
	if core.forced_defender != 0:
		var position: Vector3 = game.enemies._target_position(game, core.forced_defender)
		if _can_turn(core) and core.age < core.forced_until and position.is_finite() \
				and position.distance_squared_to(core.position) <= float(Enemies.Threat.RULES.drop_radius_m) ** 2:
			return core.forced_defender
		core.forced_defender = 0
		if core.force_mark != null:
			core.force_mark.hide()
	return Enemies.Threat.HERO


func _pursue(delta: float, game, core: Target) -> void:
	var defender := _defender(game, core)
	var goal: Vector3 = game.enemies._target_position(game, defender)
	var stop := core.radius * 0.68
	if core.id == "miniboss_briar_alpha":
		stop = ALPHA_BODY_RADIUS + game.enemies._target_radius(game, defender)
	elif core.id == "borg" and game.get("form_progression") == true:
		var gap := goal - core.position
		var direction := Vector2(gap.x, gap.z).normalized()
		stop = borg_body_reach(core, direction, game.enemies._target_radius(game, defender))
	_walk(delta, game, core, goal, stop)


func _walk(delta: float, game, core: Target, goal: Vector3, stop: float, speed_mult := 1.0) -> void:
	var target: Vector3 = goal-core.position
	target.y = 0
	if target.length_squared() < .004:
		return
	var desired := atan2(target.x,target.z)
	core.rotation.y = rotate_toward(core.rotation.y,desired,delta * (1.35 if core.kind == "final" else 3.7))
	var speed := float(core.row.move_speed_mps)*float(core.phase.get("move_speed_multiplier",1.0))*speed_mult
	var travel := minf(delta*speed,maxf(0,target.length()-stop))
	core.position = _clamp_point(game,core.position+target.normalized()*travel)
	if core.mood == &"awake" or core.mood == &"home":
		core.position = _leash(core.position)
	core.position = FieldMap.push_out_town(game, core.position, core.radius)
	core.visual.position.y = absf(sin(core.age*speed*1.7))*.064


# Inside the leash around the lair (and the field).
func _leash(point: Vector3) -> Vector3:
	var lair := FieldMap.lair_world()
	var off := Vector3(point.x-lair.x,0,point.z-lair.z).limit_length(FieldMap.LAIR_LEASH)
	return FieldMap.clamp_world(lair+off)


# Named boss moods: wake on approach (or a hit, see hit()), walk home and sleep
# when the hero leaves its ground, raid the camp at raid_sec.
func _mood(delta: float, game, core: Target, hero_available: bool) -> void:
	core.hold = maxf(0.0,core.hold-delta)
	var row := core.row
	var hero: Vector3 = game.hero.position
	var waves = game.get("waves")
	# Timed expeditions start this raid once via Waves._start_wave_boss().
	var raid_due: bool = waves == null and game.elapsed >= float(row.get("raid_sec", INF))
	if core.mood != &"raid" and raid_due:
		_wake(game,core)
		core.mood = &"raid"
		core.engaged = false
		_notice(core,_text("encounter.named_raid"),2.4)
		if game.has_method("toast"):
			game.toast("encounter.named_raid",2.6)
		game.record_event("named_raid",core.id)
		return
	var lair := FieldMap.lair_world()
	var from_lair := Vector2(hero.x-lair.x,hero.z-lair.z).length() if hero_available else INF
	match core.mood:
		&"sleep":
			if hero_available and core.position.distance_to(hero) <= float(row.wake_radius_m):
				_wake(game,core)
		&"awake":
			if from_lair > FieldMap.LAIR_LEASH+3.0:
				core.mood = &"home"
		&"home":
			if from_lair <= FieldMap.LAIR_LEASH+1.0:
				core.mood = &"awake"
				return
			core.hp = minf(core.max_hp,core.hp+core.max_hp*float(row.home_regen_ratio_per_sec)*delta)
			var back := Vector2(core.position.x-lair.x,core.position.z-lair.z).length()
			if back <= .1 and core.hp >= core.max_hp and core.cast.is_empty():
				_sleep(game,core)
		&"raid":
			var gap := core.position.distance_to(hero)
			if gap <= float(row.turn_radius_m):
				core.engaged = true
			elif gap > float(row.turn_radius_m)+2.0:
				core.engaged = false
			if not hero_available:
				core.engaged = false


func trigger_lair_raid(game) -> void:
	for i in encounters.minibosses.size():
		var row: Dictionary = encounters.minibosses[i]
		if not spawned.has(row.id):
			_spawn(game, row, false, i)
	for core in active:
		if core.row.get("lair", false) and core.hp > 0.0 and core.mood != &"raid":
			_wake(game, core)
			_clear_cast(core)
			core.visual.rotation.z = 0.0
			core.position = FieldMap.world(FieldMap.RAID_GATE)
			core.mood = &"raid"
			core.raid_wave = game.waves.wave
			core.engaged = false
			game.enemies.track(core)
			_notice(core, _text("encounter.named_raid"), 2.4)
			if game.has_method("toast"):
				game.toast("encounter.named_raid", 2.6)
			game.record_event("named_raid", core.id)


func trigger_final_boss(game) -> void:
	var final: Dictionary = prey_rows.get(game.get("expedition_target"), encounters.boss)
	if not spawned.has(final.id):
		if waiting_borg != null and final.id == waiting_borg.id:
			_start_waiting_borg(game)
		else:
			_spawn(game, final, true, 0)


func _step_waiting_borg(delta: float, game) -> void:
	var core := waiting_borg
	if not game.profile.data.borg_intro_seen:
		var gap: Vector3 = game.hero.position - core.position
		var facing := atan2(gap.x, gap.z) if gap.length_squared() > 0.01 else core.rotation.y
		core.rotation.y = rotate_toward(core.rotation.y, facing, delta * 5.0)
		if not is_zero_approx(angle_difference(core.rotation.y, facing)) or not borg_body_clear(
				core, game.hero.position, Enemies.HERO_RADIUS - 0.001) or not _borg_arrival_clear(game, core, core.global_transform):
			core.borg_clear_time = 0.0
			_walk_borg_into_view(delta, game, core, gap, facing)
			return
		core.visual.position.y = 0.0
		core.borg_clear_time += delta
		if core.borg_clear_time < BORG_ARRIVAL_CLEAR_TIME:
			return
	_start_waiting_borg(game)


func _walk_borg_into_view(delta: float, game, core: Target, gap: Vector3, facing: float) -> void:
	core.age += delta
	if gap.length() > BORG_ARRIVAL_WALK_STOP + 0.02:
		_walk(delta, game, core, game.hero.position, BORG_ARRIVAL_WALK_STOP, 1.2)
		_position_parts(core)
		return
	# If a plate still covers the front at striking distance, take a short
	# arc around the hunter instead of stepping through them.
	var hero_at: Vector3 = game.hero.position
	var from_hunter := -gap.normalized() * maxf(gap.length(), BORG_ARRIVAL_WALK_STOP)
	if core.borg_walk_side == 0.0:
		core.borg_walk_side = 1.0
		for step in range(1, 24):
			var side := -1.0 if step % 2 else 1.0
			var arc := deg_to_rad(15.0 * ceili(step / 2.0)) * side
			var goal := hero_at + from_hunter.rotated(Vector3.UP, arc)
			var pose := global_transform * Transform3D(Basis(Vector3.UP, facing + arc), goal)
			if goal.is_equal_approx(_clamp_point(game, goal)) and _borg_arrival_clear(game, core, pose):
				core.borg_walk_side = side
				break
	var turn := core.borg_walk_side * delta
	var next := hero_at + from_hunter.rotated(Vector3.UP, turn)
	if not next.is_equal_approx(_clamp_point(game, next)):
		core.borg_walk_side *= -1.0
		return
	core.position = next
	core.rotation.y = facing + turn
	core.visual.position.y = absf(sin(core.age * 6.0)) * 0.064
	_position_parts(core)


func _borg_arrival_clear(game, core: Target, body: Transform3D) -> bool:
	var camera: Camera3D = game.camera
	# While the field camera settles behind the hunter, reserve room for the
	# turned body at rest and at the extremes of the foreleg lift.
	var camera_shift: Vector3 = game.field_camera_target(game.hero.position) - camera.position
	var screen_shift := camera.unproject_position(core.position - camera_shift) - camera.unproject_position(core.position)
	for pitch: float in [0.0, BORG_ARRIVAL_LIFT, 0.028]:
		var pose := Transform3D(Basis(Vector3.RIGHT, pitch).scaled(core.visual.scale), _borg_arrival_offset(pitch))
		var face := _project_box(camera, body * pose, BORG_FACE)
		var legs := _project_box(camera, body * pose, BORG_FORELEGS)
		var regions: Array[Rect2] = [face, legs, Rect2(face.position + screen_shift, face.size),
			Rect2(legs.position + screen_shift, legs.size)]
		if not game.hud.borg_front_clear(regions, 8.0):
			return false
	return true


func _start_waiting_borg(game) -> void:
	var core := waiting_borg
	waiting_borg = null
	core.age = 0.0
	core.visual.position.y = 0.0
	core.borg_arrival = true
	spawned[core.id] = true
	active.append(core)
	game.pack.append(core)
	game.pack.append_array(core.parts)
	game.record_event("boss_spawn", core.id)
	_intro(game, core)


func _step_borg_arrival(game, core: Target, previous_age: float, delta: float) -> void:
	var gap: Vector3 = game.hero.position - core.position
	if previous_age < BORG_ARRIVAL_TURN_END and gap.length_squared() > 0.01:
		core.rotation.y = rotate_toward(core.rotation.y, atan2(gap.x, gap.z), delta * 5.0)
	if not core.first_borg_sighting:
		core.borg_arrival = core.age < BORG_ARRIVAL_TURN_END
		return
	# Replace this pose with the roar clip when the rigged Borg model arrives.
	var lift := smoothstep(0.62, 1.55, core.age) * (1.0 - smoothstep(1.62, BORG_ARRIVAL_STOMP, core.age))
	var settle := smoothstep(BORG_ARRIVAL_STOMP, 1.98, core.age) * (1.0 - smoothstep(1.98, BORG_ARRIVAL_SETTLED, core.age))
	var pitch := BORG_ARRIVAL_LIFT * lift + 0.028 * settle
	core.visual.rotation.x = pitch
	core.visual.position = _borg_arrival_offset(pitch)
	if previous_age < BORG_ARRIVAL_STOMP and core.age >= BORG_ARRIVAL_STOMP:
		var hoof_ground := core.position + core.basis.z * 1.23
		_present(game, "boss.borg.arrival_stomp", hoof_ground)
		game.rig.add_trauma(0.61)
	core.borg_arrival = core.age < BORG_ARRIVAL_SETTLED


func _borg_arrival_offset(pitch: float) -> Vector3:
	return BORG_ARRIVAL_PIVOT - BORG_ARRIVAL_PIVOT.rotated(Vector3.RIGHT, pitch)


func _wake(game, core: Target) -> void:
	if core.mood != &"sleep":
		return
	core.mood = &"awake"
	core.cue.visible = false
	if not game.pack.has(core):
		game.pack.append(core)
	core.hold = .8
	core.next_cast = core.age+1.6
	core.next_contact = core.age+.8
	_notice(core,_text("encounter.named_wake"),1.6)
	if "rig" in game:
		game.rig.add_trauma(.5)
	if game.has_signal("combat_cue"):
		game.combat_cue.emit("boss_spawn")
	game.record_event("named_wake",core.id)


func _sleep(game, core: Target) -> void:
	core.mood = &"sleep"
	core.hp = core.max_hp
	core.engaged = false
	core.at_camp = false
	game.pack.erase(core)
	game.enemies.forget(core)
	core.cue.visible = true
	core.visual.position.y = 0


func _doze(delta: float, game, core: Target) -> void:
	core.cue.position.y = 2.3+sin(core.age*1.3)*.16
	core.cue.modulate.a = .55+.35*sin(core.age*1.3+1.1)
	if core.skin:
		_animate(delta,game,core)


# Awake, walking home or raiding, with no cast running.
func _prowl(delta: float, game, core: Target) -> void:
	core.at_camp = false
	if core.hold > 0.0:
		return
	match core.mood:
		&"home":
			_walk(delta,game,core,FieldMap.lair_world(),0.0)
			return
		&"raid":
			if not core.engaged:
				var camp := FieldMap.camp_world()
				var reach := FieldMap.CAMP_RADIUS+core.radius
				_walk(delta,game,core,camp,reach)
				if core.position.distance_to(camp) <= reach+.25:
					_strike_camp(game,core)
				return
	_pursue(delta,game,core)
	if core.age >= core.next_cast:
		_choose_cast(game,core)


func _strike_camp(game, core: Target) -> void:
	var camp = game.get("camp")
	if camp == null or (camp.has_method("is_down") and camp.is_down()):
		return
	core.at_camp = true
	if core.age < core.next_strike:
		return
	core.next_strike = core.age+float(core.row.camp_strike_sec)
	var source_wave := core.raid_wave
	camp.take_damage(float(core.row.camp_strike_damage), core.position, source_wave)


func _choose_cast(game, core: Target) -> void:
	var defender := _defender(game, core)
	var aim: Vector3 = game.enemies._target_position(game, defender)
	var ids: Array = core.phase.unlocked_patterns
	for n in ids.size():
		var i := (core.cursor+n)%ids.size()
		var id: String = ids[i]
		if float(core.ready_at.get(id,0.0)) > core.age:
			continue
		var row: Dictionary = {}
		for pattern: Dictionary in core.row.patterns:
			if pattern.id == id:
				row = pattern
				break
		if row.is_empty():
			continue
		var gap := core.position.distance_to(aim)
		if gap < float(row.get("min_range_m", 0.0)) or gap > float(row.get("max_range_m", INF)):
			continue
		var dir := core.position.direction_to(aim)
		if dir.length_squared() < .01:
			dir = Vector3.BACK.rotated(Vector3.UP,core.rotation.y)
		core.rotation.y = atan2(dir.x,dir.z)
		core.visual.position.y = 0
		core.cursor = (i+1)%ids.size()
		core.ready_at[id] = core.age+float(row.cooldown_sec)*float(core.phase.get("pattern_cooldown_multiplier",1.0))
		core.cast = {"row":row,"stage":"warning","time":0.0,"dir":dir,"origin":core.position,
			"aim":aim,"defender":defender,"nodes":[],"points":[],"landed":{},"group":Node3D.new()}
		add_child(core.cast.group)
		if id == "moonlit_charge":
			game.record_event("boss_charge", core.id)
		elif id == "briar_lunge" and game.has_signal("combat_cue"):
			game.combat_cue.emit("boss_charge")
		_shape_cast(game,core)
		return


func _present(game, key: String, at: Vector3) -> void:
	var audio = game.get("audio")
	if audio != null:
		audio.av.route(key, at)


func _clear_markers(c: Dictionary) -> void:
	for node: Node3D in c.nodes:
		node.visible = false
		node.queue_free()
	c.nodes.clear()


func _marker(c: Dictionary, node: Node3D, pos: Vector3, yaw := 0.0) -> void:
	c.group.add_child(node)
	node.position = pos+Vector3.UP*.068
	node.rotation.y = yaw
	c.nodes.append(node)


func _shape_cast(game, core: Target) -> void:
	var c := core.cast
	var row: Dictionary = c.row
	var effect: Dictionary = core.overrides.get(row.id,{})
	_clear_markers(c)
	c.points.clear()
	match str(row.id):
		"moonlit_charge":
			_marker(c,Signs.lane(float(row.charge_distance_m),CHARGE_HALF_WIDTH),c.origin,core.rotation.y)
		"briar_lunge":
			# The fill grows down the lane as the warning runs out.
			var half := float(row.lane_half_width_m)
			_marker(c,Signs.lane(float(row.charge_distance_m),half),c.origin,core.rotation.y)
			_marker(c,Signs.fill_lane(float(row.charge_distance_m),half),c.origin,core.rotation.y)
		"briar_howl":
			# The fill grows from the boss to the rim as the warning runs out.
			_marker(c,Signs.circle(float(row.radius_m),Signs.WARN),c.origin)
			_marker(c,Signs.fill_disc(float(row.radius_m)),c.origin)
		"lunar_shockwave":
			var half_angle := deg_to_rad(float(row.arc_deg)*float(effect.get("arc_scale_multiplier",1.0))*.5)
			var count := int(row.wave_count)
			c.lobe_half = half_angle/(count*1.35-0.35)
			c.axes = []
			for i in count:
				var theta := lerpf(-half_angle+c.lobe_half,half_angle-c.lobe_half,i/float(maxi(1,count-1)))
				c.axes.append(theta)
				_marker(c,Signs.fan(row.range_m,c.lobe_half),c.origin,core.rotation.y+theta)
		"thorny_snare":
			var count := int(effect.get("zone_count_override",row.zone_count))
			for i in count:
				var point: Vector3 = c.aim
				if i > 0:
					var theta := core.rotation.y+TAU*(i-1)/float(maxi(1,count-1))
					point += Vector3(sin(theta),0,cos(theta))*float(row.zone_radius_m)*1.85
				point = _clamp_point(game,point)
				c.points.append(point)
				_marker(c,Signs.circle(row.zone_radius_m,Signs.THORN),point)
		"ancient_rune_burst":
			var count := int(row.rune_count)
			var lim := _limits(game)
			var radius := float(row.rune_radius_m)
			var loop := Vector2(minf(lim.x-.4,radius*1.65),minf(lim.y-.4,radius*1.42))
			var middle := FieldMap.local(c.origin * .49 + c.aim * .51)
			middle.x = clampf(middle.x,-lim.x+loop.x,lim.x-loop.x)
			middle.y = clampf(middle.y,-lim.y+loop.y,lim.y-loop.y)
			var center := FieldMap.world(middle)
			for i in count:
				var theta := core.rotation.y+TAU*i/float(count)
				var point := center+Vector3(sin(theta)*loop.x,0,cos(theta)*loop.y)
				c.points.append(point)
				_marker(c,Signs.circle(radius,Signs.RUNE),point)
				c.nodes[i].visible = i == 0
	if core.kind == "final":
		for marker: MeshInstance3D in c.nodes:
			var outline := PackedVector2Array()
			for vertex: Vector3 in marker.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
				outline.append(Vector2(vertex.x, vertex.z))
			marker.set_meta("warning_outline", Geometry2D.convex_hull(outline))


func _begin_attack(core: Target) -> void:
	var c := core.cast
	var row: Dictionary = c.row
	c.stage = "attack"
	c.time = 0.0
	match str(row.id):
		"moonlit_charge", "briar_lunge":
			c.travel = 0.0
		"briar_howl":
			_clear_markers(c)
			_marker(c,Signs.circle(float(row.radius_m),Signs.WARN,true),c.origin)
		"lunar_shockwave":
			_clear_markers(c)
			for angle: float in c.axes:
				_marker(c,Signs.fan(row.range_m,c.lobe_half,true),c.origin,core.rotation.y+angle)
				c.nodes.back().scale = Vector3(.01,1,.01)
		"thorny_snare":
			_clear_markers(c)
			for point: Vector3 in c.points:
				_marker(c,Signs.circle(row.zone_radius_m,Signs.THORN,true),point)
		"ancient_rune_burst":
			c.next_rune = 0
			c.flashes = []


func _clear_cast(core: Target) -> void:
	if not core.cast.is_empty():
		core.cast.group.visible = false
		core.cast.group.queue_free()
		core.cast = {}
	core.next_cast = core.age+.70


func _cast_step(dt: float, game, core: Target) -> void:
	var c := core.cast
	var row: Dictionary = c.row
	c.time += dt
	if c.stage == "stun":
		core.visual.rotation.z = sin(c.time*11)*.035
		if c.time >= float(row.wall_stun_sec):
			core.visual.rotation.z = 0
			_clear_cast(core)
		return
	if c.stage == "recover":
		if c.time >= float(row.recover_sec):
			_clear_cast(core)
		return
	if c.stage == "warning":
		if row.id == "ancient_rune_burst":
			for i in c.nodes.size():
				c.nodes[i].visible = c.time >= RUNE_INTERVAL*i
		elif row.id == "briar_lunge" or row.id == "briar_howl":
			var k := clampf(c.time/float(row.telegraph_sec),.02,1.0)
			c.nodes[1].scale = Vector3(1,1,k) if row.id == "briar_lunge" else Vector3(k,1,k)
		if c.time >= float(row.telegraph_sec):
			_begin_attack(core)
			if str(row.id) in ["lunar_shockwave", "thorny_snare", "ancient_rune_burst"]:
				_present(game, "boss.borg." + str(row.id), c.origin)
		return
	match str(row.id):
		"moonlit_charge", "briar_lunge":
			_charge(dt,game,core)
		"briar_howl":
			if c.landed.is_empty():
				c.landed[0] = true
				if game.hero.position.distance_to(c.origin) <= float(row.radius_m):
					# Dash i-frames dodge the slow as well as the bite.
					var guard = game.get("invulnerable")
					if guard == null or float(guard) <= 0.0:
						game.apply_slow(float(row.slow_multiplier),float(row.slow_sec))
					game.take_damage(float(row.damage), core)
			if c.time >= .35:
				_clear_cast(core)
		"lunar_shockwave":
			_shockwave(dt,game,core)
		"thorny_snare":
			for defender: int in _cast_defenders(c):
				var point: Vector3 = game.enemies._target_position(game, defender)
				for i in c.points.size():
					if point.distance_to(c.points[i]) <= float(row.zone_radius_m):
						if defender == Enemies.Threat.HERO:
							game.apply_slow(float(row.slow_multiplier),.18)
						var hit := Vector2i(defender, i)
						if not c.landed.has(hit):
							c.landed[hit] = true
							game.enemies._damage_target(game, defender, float(row.damage), core)
			if c.time >= float(row.zone_duration_sec):
				_clear_cast(core)
		"ancient_rune_burst":
			_burst(game,core)


func _cast_defenders(cast: Dictionary) -> Array[int]:
	var defender := int(cast.get("defender", Enemies.Threat.HERO))
	return [Enemies.Threat.HERO] if defender == Enemies.Threat.HERO else [Enemies.Threat.HERO, defender]


func _charge(dt: float, game, core: Target) -> void:
	var c := core.cast
	var row: Dictionary = c.row
	var before := core.position
	var distance := minf(float(row.charge_distance_m)-float(c.travel),dt*float(row.charge_speed_mps))
	var contact := INF
	if row.id == "briar_lunge":
		contact = Enemies.contact_entry(game.hero.position - before, c.dir, ALPHA_BODY_RADIUS + Enemies.HERO_RADIUS)
	var candidate: Vector3 = before + c.dir * minf(distance, contact)
	core.position = _clamp_point(game,candidate)
	if core.mood == &"awake" or core.mood == &"home":
		core.position = _leash(core.position)
	core.position = FieldMap.push_out_town(game, core.position, core.radius)
	c.travel += before.distance_to(core.position)
	var segment := core.position-before
	var met_hunter := contact <= distance and candidate.distance_squared_to(core.position) < .000001
	var half_width := float(row.get("lane_half_width_m",CHARGE_HALF_WIDTH))
	for defender: int in _cast_defenders(c):
		if c.landed.has(defender):
			continue
		var point: Vector3 = game.enemies._target_position(game, defender)
		if not point.is_finite():
			continue
		var t := clampf((point-before).dot(segment)/maxf(.00001,segment.length_squared()),0,1)
		var hit_lane := point.distance_to(before + segment * t) <= half_width
		if met_hunter and defender == Enemies.Threat.HERO:
			var offset: Vector3 = point - c.origin
			hit_lane = absf(offset.dot(c.dir.cross(Vector3.UP))) <= half_width and offset.dot(c.dir) <= float(row.charge_distance_m)
		if hit_lane:
			c.landed[defender] = true
			game.enemies._damage_target(game, defender, float(row.damage), core)
	var blocked := candidate.distance_squared_to(core.position) > .000001
	if blocked and row.has("wall_stun_sec"):
		c.stage = "stun"
		c.time = 0.0
		_clear_markers(c)
	elif met_hunter or blocked or c.travel >= float(row.charge_distance_m)-.0001:
		if row.has("recover_sec"):
			# A short stand after the dash: the window to punish it.
			c.stage = "recover"
			c.time = 0.0
			_clear_markers(c)
		else:
			_clear_cast(core)


func _shockwave(dt: float, game, core: Target) -> void:
	var c := core.cast
	var row: Dictionary = c.row
	var range_m := float(row.range_m)
	var speed := 12.0
	var current := minf(range_m,float(c.time)*speed)
	var last := maxf(0,(float(c.time)-dt)*speed)
	var proportion := maxf(.002,current/range_m)
	for marker: Node3D in c.nodes:
		marker.scale = Vector3(proportion,1,proportion)
	for defender: int in _cast_defenders(c):
		var gap: Vector3 = game.enemies._target_position(game, defender) - c.origin
		if c.landed.has(defender) or not gap.is_finite() or gap.length() < last-.30 or gap.length() > current+.3:
			continue
		var theta := wrapf(atan2(gap.x,gap.z)-core.rotation.y,-PI,PI)
		for axis: float in c.axes:
			if absf(theta-axis) <= float(c.lobe_half):
				c.landed[defender] = true
				game.enemies._damage_target(game, defender, float(row.damage), core)
				break
	if current >= range_m:
		_clear_cast(core)


func _burst(game, core: Target) -> void:
	var c := core.cast
	var row: Dictionary = c.row
	while c.next_rune < c.points.size() and float(c.time) >= int(c.next_rune)*RUNE_INTERVAL:
		var i := int(c.next_rune)
		c.nodes[i].visible = false
		var point: Vector3 = c.points[i]
		var flash := Signs.circle(row.rune_radius_m,Signs.RUNE,true)
		_marker(c,flash,point)
		c.flashes.append(flash)
		for defender: int in _cast_defenders(c):
			var position: Vector3 = game.enemies._target_position(game, defender)
			if position.distance_to(point) <= float(row.rune_radius_m):
				game.enemies._damage_target(game, defender, float(row.damage), core)
		c.next_rune += 1
	for i in c.flashes.size():
		c.flashes[i].visible = float(c.time)-i*RUNE_INTERVAL < .28
	if c.time >= (c.points.size()-1)*RUNE_INTERVAL+.30:
		_clear_cast(core)


func _text(path: String, bindings: Dictionary = {}) -> String:
	return words.get_text(path,bindings) if words else ""


func _name(core: Target) -> String:
	if core.kind == "final":
		return words.hunt_name(core.id) if core.id != encounters.boss.id else _text("boss." + core.id + ".name")
	return _text("ui.day_clock.raid_commander" if core.id == "raid_commander" else "minibosses." + core.id + ".name")


func _part_name(part: Target) -> String:
	return _text(part.row.get("display_key", "boss.parts." + part.id + ".name"))


func _intro(game, core: Target) -> void:
	core.next_cast = FIRST_ATTACK_DELAY
	if core.id != "borg":
		return
	var profile = game.get("profile")
	core.first_borg_sighting = profile == null or not profile.data.borg_intro_seen
	if profile != null:
		profile.mark_borg_intro_seen()


func _corpse(core: Target) -> void:
	var remains := core.visual
	remains.reparent(self,true)
	remains.name = "BossRemains"
	var tween := remains.create_tween()
	tween.tween_property(remains,"rotation:z",.9,.5)
	tween.parallel().tween_property(remains,"position:y",.25,.5)
	tween.tween_interval(2.5)
	tween.tween_property(remains,"scale",Vector3.ONE*.02,.5)
	tween.tween_callback(remains.queue_free)

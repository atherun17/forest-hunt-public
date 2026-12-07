extends Node3D

const Runner := preload("res://mb/effect_runner.gd")
const Lifecycle := preload("res://mb/unit_lifecycle.gd")
const Roster := preload("res://mb/enemy_roster.gd")
const Motion := preload("res://art/companion_motion.gd")
const FieldMap := preload("res://field_map.gd")
const Enemies := preload("res://enemies.gd")
const Bosses := preload("res://bosses.gd")
const Contact := preload("res://art/combat_library/contact_vfx.gd")
const Warnings := preload("res://companion_warnings.gd")
const DATA := {
	"valen": preload("res://data/companions/valen.json"),
	"lina": preload("res://data/companions/lina.json"),
	"kyle": preload("res://data/companions/kyle.json"),
	"sera": preload("res://data/companions/sera.json"),
}
const HERO := 1
const FIRST_MEMBER_ID := -1000000
const SUPPORT_CLIP_SECONDS := 0.42
const MIN_ATTACK_CLIP_SECONDS := 0.25

class Member:
	var id: int
	var stance: String
	var bond: int
	var data: Dictionary
	var body: Node3D
	var motion: Motion
	var sword_trail: SwordTrail
	var charge: Dictionary = {}
	var anchor: Vector2
	var action := {}
	var cooldowns := {}
	var retreating := {}
	var reaction_left := 0.0
	var exit := Vector2.INF
	var guard_left := 0.0
	var guard_mult := 1.0
	var shield := 0.0
	var down_count := 0
	var down_time := 0.0
	var revive_hold := 0.0
	var revive_protection := 0.0
	var recoil_direction := Vector2.ZERO
	var recoil_left := 0.0
	var recoil_speed := 0.0

var members := {}
var battle: Runner
var _game: WeakRef
var _targets := {}
var _areas: Array[Dictionary] = []


func setup(game) -> void:
	_game = weakref(game)
	battle = Runner.new(game.combat_core)
	battle.cell_size = 4.0
	battle.motion_filter = _motion_filter
	battle.wound_adapter = _wound_adapter
	battle.threat_adapter = _apply_threat_effect
	battle.core.before_hit.connect(_scale_attack)
	battle.core.before_receive.connect(_protect_hero)
	battle.add_actor(HERO, {"team": 1, "position": Warnings.plane(game.hero.position),
		"hp": game.hp, "mana": 0.0, "stats": {}})


func assign(id: String, stance: String, bond: int, visitor: Node3D = null) -> bool:
	if not DATA.has(id) or stance not in ["side", "hearth"] or bond < 1 or bond > 5:
		return false
	for key: String in members:
		if key != id and members[key].stance == stance:
			return false
	var game = _game.get_ref()
	if stance == "hearth" and (game.camp == null or game.camp.is_down()):
		return false
	var member: Member = members.get(id)
	if member == null:
		member = Member.new()
		member.id = FIRST_MEMBER_ID - DATA.keys().find(id)
		member.data = DATA[id].data
		# A recruited visitor keeps the same rig, animation and world transform.
		# Existing callers (restore, quests) still create a fresh field actor.
		if is_instance_valid(visitor):
			member.motion = Motion.bind(visitor, id)
			if member.motion == null:
				return false
			member.body = visitor
			visitor.reparent(self, true)
		else:
			member.body = Node3D.new()
			add_child(member.body)
			member.motion = Motion.mount(member.body, id)
			if member.motion == null:
				member.body.queue_free()
				return false
		member.body.name = id.capitalize()
		member.motion.set_physics_process(false)
		member.motion.action_marker.connect(_commit_action.bind(id))
		if id == "valen" and DisplayServer.get_name() != "headless":
			member.sword_trail = member.motion.mount_sword_trail(member.body)
		members[id] = member
	member.bond = bond
	if id == "valen":
		member.charge = member.data.skills[2]
	if member.stance != stance:
		var old: Dictionary = battle.actors.get(member.id, {})
		member.stance = stance
		member.anchor = Warnings.plane(member.body.position) if is_instance_valid(visitor) and stance == "side" else _spawn_point(game, member)
		member.body.position = Warnings.world(member.anchor)
		member.retreating.clear()
		member.recoil_left = 0.0
		member.exit = Vector2.INF
		_cancel(member)
		battle.add_actor(member.id, _actor_row(game, member))
		if not old.is_empty():
			var actor: Dictionary = battle.actors[member.id]
			actor.hp *= float(old.hp) / float(old.stats.max_hp)
	return true


## Exchange the two occupied slots without removing either actor.
func swap_stances(first: String, second: String) -> bool:
	if first == second or not members.has(first) or not members.has(second):
		return false
	var a: Member = members[first]
	var b: Member = members[second]
	var game = _game.get_ref()
	if game.camp == null or game.camp.is_down() or a.stance == b.stance:
		return false
	var old_a := a.stance
	var old_b := b.stance
	a.stance = ""
	if not assign(second, old_a, b.bond):
		a.stance = old_a
		return false
	return assign(first, old_b, a.bond)


func remove(id: String) -> void:
	var member: Member = members.get(id)
	if member == null:
		return
	battle.remove_actor(member.id)
	member.body.hide()
	member.body.queue_free()
	members.erase(id)


func _exit_tree() -> void:
	if battle != null:
		battle.core.before_hit.disconnect(_scale_attack)
		battle.core.before_receive.disconnect(_protect_hero)


func _spawn_point(game, member: Member) -> Vector2:
	var at: Vector3 = game.hero.position
	if member.stance == "side":
		var spacing: float = member.data.modes.side.behavior.follow.hero_distance_m
		at -= Vector3(sin(game.heading), 0.0, cos(game.heading)) * spacing
	else:
		var center: Vector3 = game.camp.center()
		# All current raids enter through the single northeast gate.
		var axis := center.direction_to(FieldMap.world(FieldMap.RAID_GATE))
		var gate: bool = member.data.modes.hearth.stands_at == "front_gate_strongest"
		at = center + (axis * 5.0 if gate else axis.cross(Vector3.UP) * 2.2)
	return _clamp(Warnings.plane(at), member)


func _actor_row(game, member: Member) -> Dictionary:
	var native := Roster.companion(member.data.id, game.level)
	var sword: Dictionary = member.data.skills[0]
	var authored: bool = sword.slot == "attack"
	var base: Dictionary = member.data.base_stats
	var hp := float(base.hp)
	if member.stance == "hearth":
		hp = float(member.data.modes.hearth.numbers.keeper_hp)
	return {"team": 1, "owner_id": HERO, "position": member.anchor, "hp": hp, "mana": 0.0,
		"hero": native.hero, "level": native.level, "armor_type": native.armor_type,
		"attack_type": native.attack_type, "stats": {"max_hp": hp, "armor": base.armor_flat,
			"move_speed": base.move_speed_mps, "attack_base": sword.numbers.damage if authored else native.attack_base,
			"dice": 0 if authored else native.dice, "sides": native.sides,
			"attack_interval": sword.cooldown_sec if authored else native.attack_interval}}


func _passive_station(member: Member) -> bool:
	return member.stance == "hearth" and bool(member.data.modes.hearth.get("passive", false))


func add_threat_targets(positions: Dictionary) -> void:
	for member: Member in members.values():
		var actor: Dictionary = battle.actors[member.id]
		if actor.hp > 0.0 and not _passive_station(member):
			positions[member.id] = Warnings.world(actor.position)


func _member_by_actor(id: int) -> Member:
	for member: Member in members.values():
		if member.id == id:
			return member
	return null


func threat_multiplier(id: int) -> float:
	var member := _member_by_actor(id)
	return float(member.data.get("threat_mult", 1.0)) if member != null and not _passive_station(member) else 0.0


func threat_position(id: int) -> Vector3:
	var member := _member_by_actor(id)
	if member == null or _passive_station(member) or battle.actors[id].hp <= 0.0:
		return Vector3.INF
	return Warnings.world(battle.actors[id].position)


func contact_padding(id: int) -> float:
	var member := _member_by_actor(id)
	if member == null or member.stance != "side":
		return 0.0
	return float(member.data.modes.side.numbers.get("body_spacing_m", 0.0))


func threat_radius(id: int) -> float:
	var member := _member_by_actor(id)
	return float(member.data.base_stats.collider_radius_m) + contact_padding(id) if member != null else 0.0


func shield_guard_id() -> int:
	var guard: Member = members.get("valen")
	return guard.id if guard != null and threat_position(guard.id).is_finite() else 0


func take_threat_damage(id: int, amount: float, attacker) -> void:
	var member := _member_by_actor(id)
	if member == null or _passive_station(member) or member.revive_protection > 0.0:
		return
	var actor: Dictionary = battle.actors[id]
	if actor.hp <= 0.0 or amount <= 0.0:
		return
	var game = _game.get_ref()
	var native := Roster.defenses(attacker)
	var scaled: float = amount * game.enemy_damage_mult()
	var result := battle.core.strike({"source_id": game._combat_unit_id(attacker), "target_id": id,
		"effect_id": "enemy_attack", "amount": scaled, "basic": true, "armor_type": actor.armor_type,
		"attack_type": native.get("attack_type", "Hero"), "armor": actor.stats.armor}, _wound_member.bind(actor))
	if result.actual > 0.0 and member.stance == "side":
		_start_recoil(member, actor, attacker)
	if actor.hp <= 0.0:
		member.down_count += 1
		member.down_time = 0.0
		member.revive_hold = 0.0
		member.guard_left = 0.0
		member.shield = 0.0
		_cancel(member)
		member.motion.play_down()
	elif result.actual > 0.0 and member.action.is_empty():
		if member.stance == "side" and float(member.data.modes.side.numbers.get("hit_recoil_m", 0.0)) > 0.0 and member.motion.play_stagger():
			return
		member.motion.play_hit()


func _start_recoil(member: Member, actor: Dictionary, attacker) -> void:
	var numbers: Dictionary = member.data.modes.side.numbers
	var distance := float(numbers.get("hit_recoil_m", 0.0))
	var seconds := float(numbers.get("hit_recoil_sec", 0.0))
	if distance <= 0.0 or seconds <= 0.0:
		return
	var at: Vector2 = actor.position
	var source: Vector2 = Warnings.plane(attacker.position) if attacker is Node3D else at + Warnings.plane(member.body.basis.z)
	var direction := (at - source).normalized()
	if direction.is_zero_approx():
		direction = -Warnings.plane(member.body.basis.z).normalized()
	_cancel(member)
	_face(member, -direction)
	member.recoil_direction = direction
	member.recoil_left = seconds
	member.recoil_speed = distance / seconds


func _step_recoil(member: Member, actor: Dictionary, delta: float) -> void:
	var spent := minf(delta, member.recoil_left)
	var point: Vector2 = actor.position + member.recoil_direction * member.recoil_speed * spent
	battle.move_actor(member.id, _clamp(point, member))
	member.recoil_left = maxf(0.0, member.recoil_left - spent)


func _wound_member(amount: float, actor: Dictionary) -> float:
	var before := float(actor.hp)
	actor.hp = maxf(0.0, before - amount)
	return before - float(actor.hp)


func _recover_member(member: Member, actor: Dictionary, game, delta: float) -> void:
	var rule: Dictionary = member.data.base_stats.downed
	if int(rule.max_downs_per_run) > 0 and member.down_count >= int(rule.max_downs_per_run):
		return
	member.down_time += delta
	var near: bool = not game.hero_downed() and member.body.position.distance_to(game.hero.position) <= float(rule.revive_range_m)
	member.revive_hold = member.revive_hold + delta if near and Input.is_action_pressed("interact") else 0.0
	if member.down_time < float(rule.auto_return_sec) and member.revive_hold < float(rule.revive_by_hero_hold_sec):
		return
	actor.hp = float(actor.stats.max_hp) * float(rule.revive_hp_ratio)
	member.revive_protection = float(rule.invulnerable_sec)
	member.motion.revive()
	if not near:
		battle.move_actor(member.id, _spawn_point(game, member))


func step(delta: float, game) -> void:
	if members.is_empty():
		return
	battle.core.seed_value = game.rng.seed
	var hero: Dictionary = battle.actors[HERO]
	hero.hp = game.hp
	battle.move_actor(HERO, Warnings.plane(game.hero.position))
	_areas = Warnings.collect(game)
	for id: String in members.keys():
		_step_member(id, members[id], game, delta)


func _step_member(id: String, member: Member, game, delta: float) -> void:
	var actor: Dictionary = battle.actors[member.id]
	if member.stance == "side" and actor.hero and actor.level != game.level:
		if member.data.skills[0].slot != "attack":
			var native := Roster.companion(id, game.level)
			actor.stats.attack_base = native.attack_base
			actor.stats.attack_interval = native.attack_interval
		actor.level = game.level
	for skill: String in member.cooldowns:
		member.cooldowns[skill] = maxf(0.0, float(member.cooldowns[skill]) - delta)
	member.guard_left = maxf(0.0, member.guard_left - delta)
	member.revive_protection = maxf(0.0, member.revive_protection - delta)
	# Enemies and the hunter move before the squad. Yield space on contact
	# rather than impeding the hunter's input or allowing bodies to interpenetrate.
	if contact_padding(member.id) > 0.0:
		battle.move_actor(member.id, _separate_body(member, actor.position, game))
		member.body.position = Warnings.world(actor.position)
	var before: Vector2 = actor.position
	var motion_delta := delta
	var recoiling := member.recoil_left > 0.0
	if recoiling:
		_step_recoil(member, actor, delta)
	elif actor.hp <= 0.0:
		_recover_member(member, actor, game, delta)
	elif _passive_station(member):
		pass
	elif member.stance == "side" and _retreat(member, delta):
		pass
	elif member.action.get("kind") == "shield_charge":
		motion_delta = _step_shield_charge(member, game, delta)
	elif member.action.get("kind") == "combo":
		_step_combo(member, game)
	elif member.action.is_empty():
		if not _choose_support(member, game):
			_follow_or_attack(member, game, delta)
	if contact_padding(member.id) > 0.0:
		battle.move_actor(member.id, _separate_body(member, actor.position, game))
	var moved: Vector2 = actor.position - before
	member.body.position = Warnings.world(actor.position)
	if not recoiling and moved.length_squared() > 0.000001 and (contact_padding(member.id) <= 0.0 or member.action.is_empty()):
		_face(member, moved)
	elif contact_padding(member.id) > 0.0 and member.action.get("kind") == "attack":
		var target = member.action.target.get_ref()
		if game.is_basic_target(target):
			_face(member, Warnings.plane(target.position) - Vector2(actor.position))
	member.motion.set_move_speed(0.0 if recoiling else moved.length() / delta)
	member.motion.step(motion_delta)
	if member.sword_trail != null:
		var phase := member.motion._elapsed / maxf(0.001, member.motion._length)
		var cutting := member.motion.current == &"attack" and phase >= 0.24 and phase <= 0.72
		if cutting or member.sword_trail.visible:
			member.sword_trail.step(delta, cutting)


func _retreat(member: Member, delta: float) -> bool:
	if not member.data.modes.side.behavior.evade.on_telegraph:
		return false
	if _areas.is_empty():
		member.retreating.clear()
		member.exit = Vector2.INF
		return false
	var active := {}
	var point: Vector2 = battle.actors[member.id].position
	var padding := float(member.data.base_stats.collider_radius_m) + Warnings.EDGE_MARGIN
	var deadline := INF
	var inside := false
	var actor: Dictionary = battle.actors[member.id]
	var holds := _holds_ground(member, actor)
	var threats: Array[Dictionary] = []
	for area: Dictionary in _areas:
		if holds and area.get("defender", 0) == member.id:
			continue
		threats.append(area)
		var key: int = area.source
		if member.retreating.has(key):
			active[key] = true
		if Warnings.contains(area, point, padding):
			active[key] = true
			inside = true
			deadline = minf(deadline, float(area.until))
	if active.is_empty():
		member.retreating.clear()
		member.exit = Vector2.INF
		return false
	if member.retreating.is_empty():
		member.reaction_left = float(member.data.modes.side.behavior.evade.reaction_sec)
	member.retreating = active
	_cancel(member)
	if not inside:
		return true
	member.reaction_left = maxf(0.0, minf(member.reaction_left - delta, deadline - 0.30))
	if member.reaction_left > 0.0:
		return true
	if not member.exit.is_finite() or Warnings.clearance(threats, member.exit) <= padding:
		member.exit = Warnings.exit_point(threats, point, member.data.base_stats.collider_radius_m,
			_clamp.bind(member))
	var speed := float(member.data.modes.side.numbers.evade_dist_m) / 0.18
	if not battle.walk_actor(member.id, (member.exit - point).limit_length(speed * delta)):
		member.exit = Vector2.INF
	return true


func _follow_or_attack(member: Member, game, delta: float) -> void:
	var side: Dictionary = member.data.modes.side
	var follow: Dictionary = side.behavior.follow
	var hero: Vector2 = battle.actors[HERO].position
	var at: Vector2 = battle.actors[member.id].position
	var stationed := member.stance == "hearth"
	var tether := float(follow.leash_m)
	if not stationed and (game.hero_downed() or at.distance_to(hero) > tether):
		if not game.hero_downed():
			Lifecycle.follow_position(battle, member.id, hero, follow.hero_distance_m, delta,
				follow.catchup_speed_mult)
		return
	var skill: Dictionary = member.data.skills[0]
	var target := _attack_target(member, game, hero, at, tether)
	if target != null:
		var reach := float(skill.range_m) + float(target.radius)
		var target_at := Warnings.plane(target.position)
		# Approach the outer edge of the actual hit range, not the target origin.
		# When squeezed during a swing, restore that distance by yielding backward.
		if contact_padding(member.id) > 0.0 and not stationed and member.cooldowns.get(skill.id, 0.0) <= 0.0 and at.distance_to(target_at) < reach - 0.08:
			var away := (at - target_at).normalized()
			if not away.is_zero_approx():
				battle.walk_actor(member.id, (target_at + away * (reach - 0.025) - at).limit_length(float(member.data.base_stats.move_speed_mps) * delta))
				at = battle.actors[member.id].position
		if at.distance_to(target_at) <= reach:
			if member.cooldowns.get(skill.id, 0.0) > 0.0:
				_try_combo(member, target, game)
			else:
				var interval: float = battle.actors[member.id].stats.attack_interval
				_face(member, target_at - at)
				var duration := float(skill.numbers.get("swing_sec", maxf(MIN_ATTACK_CLIP_SECONDS, interval * 0.72)))
				if member.motion.play_attack(duration):
					if member.sword_trail != null:
						member.sword_trail.begin_swing(1, false)
					member.action = {"kind": "attack", "skill": skill, "target": weakref(target)}
					member.cooldowns[skill.id] = interval
			return
		if not stationed:
			if not _try_shield_charge(member, target, at, hero):
				Lifecycle.follow_position(battle, member.id, target_at, reach - (0.025 if contact_padding(member.id) > 0.0 else 0.05), delta)
			return
	if not stationed:
		Lifecycle.follow_position(battle, member.id, hero, follow.hero_distance_m, delta)


func _holds_ground(member: Member, actor: Dictionary) -> bool:
	return not member.charge.is_empty() and member.bond >= int(member.charge.unlock.bond_level) \
		and actor.hp >= actor.stats.max_hp * float(member.charge.numbers.hold_hp_ratio)


func _try_shield_charge(member: Member, target: Node3D, at: Vector2, hero: Vector2) -> bool:
	var skill := member.charge
	if not _holds_ground(member, battle.actors[member.id]) or member.cooldowns.get(skill.id, 0.0) > 0.0:
		return false
	if battle.stunned(member.id) or battle.has_status(member.id, "root"):
		return false
	var gap := Warnings.plane(target.position) - at
	var reach := float(skill.range_m)
	var distance := gap.length() - float(target.radius) - float(member.data.base_stats.collider_radius_m)
	var leash := float(member.data.modes.side.behavior.follow.leash_m)
	if distance < float(skill.numbers.min_run_m) or distance > reach or (at + gap).distance_to(hero) > leash:
		return false
	if not member.motion.play_shield_charge(float(skill.numbers.windup_sec)):
		return false
	_face(member, gap)
	member.action = {"kind": "shield_charge", "skill": skill, "axis": gap.normalized(),
		"windup": float(skill.numbers.windup_sec), "travel": 0.0, "next_footfall": 0.30}
	member.cooldowns[skill.id] = float(skill.cooldown_sec)
	return true


func _step_shield_charge(member: Member, game, delta: float) -> float:
	var action := member.action
	if game.hero_downed() or battle.stunned(member.id) or battle.has_status(member.id, "root"):
		_cancel(member)
		return delta
	if action.windup > 0.0:
		var spent := minf(action.windup, delta)
		action.windup -= spent
		return spent
	var skill: Dictionary = action.skill
	var reach := float(skill.range_m)
	var at: Vector2 = battle.actors[member.id].position
	var axis: Vector2 = action.axis
	var stride := minf(reach - float(action.travel), delta * reach / float(skill.numbers.run_sec))
	var target: Node3D
	var stop := stride
	var body_radius := float(member.data.base_stats.collider_radius_m)
	for foe in game.enemies.nearby(game, Warnings.world(at), stride + body_radius + Enemies.BOAR_HEAD_ROOM):
		if not game.is_basic_target(foe) or foe is Bosses.Target and foe.body != foe:
			continue
		if foe is Bosses.Target and foe.id == "borg":
			for circle: Vector3 in game.bosses.borg_body_circles(foe):
				var lead := Vector2(circle.x, circle.y) - at
				var entry := _charge_entry(lead, axis, circle.z + body_radius)
				if entry <= stop:
					stop = entry
					target = foe
		else:
			var lead := Warnings.plane(foe.position) - at
			var entry := _charge_entry(lead, axis, float(foe.radius) + body_radius)
			if entry <= stop:
				stop = entry
				target = foe
	if stop > 0.0:
		battle.walk_actor(member.id, axis * stop)
	var moved: Vector2 = battle.actors[member.id].position - at
	var forward := moved.dot(axis)
	action.travel += maxf(0.0, forward)
	if forward > 0.0:
		member.motion.run_shield_charge(forward, delta)
	if action.travel >= action.next_footfall and DisplayServer.get_name() != "headless":
		Contact.boot_scuff(game, Warnings.world(at - axis * 0.24), Warnings.world(axis))
		action.next_footfall += 1.47
	var blocked := moved.distance_squared_to(axis * stop) > 0.000001
	if target != null and not blocked:
		_shield_impact(member, game, target, skill, float(action.travel), axis)
	if target != null or blocked or action.travel >= reach - 0.001:
		member.action = {}
		member.motion.finish_shield_charge(float(skill.numbers.recovery_sec))
		return delta
	return delta


func _charge_entry(gap: Vector2, axis: Vector2, radius: float) -> float:
	var along := gap.dot(axis)
	var cross := gap.cross(axis)
	if along < 0.0 or absf(cross) > radius:
		return INF
	return maxf(0.0, along - sqrt(radius * radius - cross * cross))


func _shield_impact(member: Member, game, target: Node3D, skill: Dictionary, travel: float, axis: Vector2) -> void:
	var point := Warnings.world(battle.actors[member.id].position)
	var numbers: Dictionary = skill.numbers
	var radius := float(numbers.stomp_rank_radius_m if member.bond >= int(numbers.stomp_rank_bond) else numbers.stomp_radius_m)
	var seconds := float(numbers.force_sec)
	var force := smoothstep(float(numbers.min_run_m), float(skill.range_m), travel)
	for foe in game.enemies.nearby(game, point, radius):
		if not game.is_basic_target(foe) or foe.position.distance_squared_to(point) > radius * radius:
			continue
		if foe is Enemies.Foe:
			game.enemies.hold_for_combo(foe, float(numbers.stun_sec))
			game.enemies.provoke(foe, member.id, seconds)
		elif foe.body == foe:
			game.bosses.force_taunt(game, foe, member.id, seconds)
	if target is Bosses.Target:
		# The tusks can meet the shield beyond the radius of the boss's centre.
		if target.position.distance_squared_to(point) > radius * radius:
			game.bosses.force_taunt(game, target, member.id, seconds)
	_attack(member, target, game, skill, false, travel * float(numbers.damage_per_m), force)
	if DisplayServer.get_name() != "headless":
		Contact.stomp(game, point + Warnings.world(axis) * 0.27, radius, force)


func _try_combo(member: Member, target: Node3D, game) -> void:
	if member.stance != "side" or not target is Enemies.Foe or not member.motion._ready_for_action():
		return
	for skill: Dictionary in member.data.skills:
		if skill.kind == "combo" and member.bond >= int(skill.unlock.bond_level) and member.cooldowns.get(skill.id, 0.0) <= 0.0:
			member.action = {"kind": "combo", "skill": skill, "target": weakref(target), "hits_left": int(skill.numbers.swings)}
			_step_combo(member, game)
			return


func _step_combo(member: Member, game) -> void:
	var action := member.action
	var target = action.target.get_ref()
	var skill: Dictionary = action.skill
	if not _in_attack_range(member, target, game, skill):
		_cancel(member)
		return
	if not member.motion._ready_for_action():
		return
	var at: Vector2 = battle.actors[member.id].position
	_face(member, Warnings.plane(target.position) - at)
	member.motion.play_attack(float(skill.numbers.swing_sec))
	if member.sword_trail != null:
		member.sword_trail.begin_swing(3 if action.hits_left == 1 else 1, false)
	if action.hits_left == int(skill.numbers.swings):
		member.cooldowns[skill.id] = float(skill.cooldown_sec)
		game.enemies.hold_for_combo(target, float(skill.numbers.swing_sec))


func _attack_target(member: Member, game, hero: Vector2, at: Vector2, tether: float) -> Node3D:
	var attack: Dictionary = member.data.skills[0]
	var reach := float(attack.range_m)
	if member.stance == "hearth" and float(member.data.modes.hearth.numbers.own_dps) <= 0.0:
		return null
	if member.stance == "side" and attack.target_rule == "hero_target":
		var focus = game.blade.focus
		if is_instance_valid(focus) and game.is_basic_target(focus) and hero.distance_to(Warnings.plane(focus.position)) <= tether:
			return focus
	var center := at if member.stance == "hearth" else hero
	var radius := reach if member.stance == "hearth" else float(member.data.modes.side.numbers.aggro_range_m)
	var closest := INF
	var best: Node3D
	for target in game.enemies.nearby(game, Warnings.world(center), radius):
		if not game.is_basic_target(target):
			continue
		var point := Warnings.plane(target.position)
		if center.distance_to(point) > radius + float(target.radius):
			continue
		if member.stance == "side" and center.distance_to(point) > tether:
			continue
		var distance := at.distance_squared_to(point)
		if distance < closest:
			closest = distance
			best = target
	return best


func _choose_support(member: Member, game) -> bool:
	if game.hero_downed():
		return false
	# Protection takes priority if the impact window is about to close.
	for kind: String in ["barrier", "heal", "taunt"]:
		for skill: Dictionary in member.data.skills:
			if skill.kind != kind or int(skill.unlock.bond_level) > member.bond:
				continue
			if member.stance == "hearth" and not skill.usable_in_hearth:
				continue
			if member.cooldowns.get(skill.id, 0.0) > 0.0:
				continue
			if kind == "taunt":
				var enemies := _provoke_targets(member, game, skill)
				if not enemies.is_empty() and member.motion.play_skill(skill.slot, SUPPORT_CLIP_SECONDS):
					_face(member, Warnings.plane(enemies[0].position) - battle.actors[member.id].position)
					member.action = {"kind": kind, "skill": skill}
					return true
				continue
			var target := _support_target(member, game, skill)
			if target != 0 and member.motion.play_skill(skill.slot, SUPPORT_CLIP_SECONDS):
				_face(member, battle.actors[target].position - battle.actors[member.id].position)
				member.action = {"kind": kind, "skill": skill}
				return true
	return false


func _provoke_targets(member: Member, game, skill: Dictionary) -> Array:
	var point := Warnings.world(battle.actors[member.id].position)
	var radius := float(skill.numbers.aoe_radius_m)
	var targets := []
	for foe in game.enemies.nearby(game, point, radius):
		if foe is Enemies.Foe and foe.hp > 0.0 and foe.goal == &"hero" and foe.position.distance_squared_to(point) <= radius ** 2:
			if foe.threat == null or (foe.threat.target != member.id and foe.threat.forced == 0):
				targets.append(foe)
	targets.sort_custom(func(a, b): return a.position.distance_squared_to(point) < b.position.distance_squared_to(point))
	return targets.slice(0, int(skill.numbers.taunt_max_targets))


func _support_target(member: Member, game, skill: Dictionary) -> int:
	if game.hero_downed():
		return 0
	var point: Vector2 = battle.actors[member.id].position
	var hero: Vector2 = battle.actors[HERO].position
	var reach := float(skill.range_m)
	if skill.kind == "barrier":
		var held: bool = game.slow_remaining > 0.0
		if game.form_controls != null and game.form_controls.runner != null:
			var runner: Runner = game.form_controls.runner
			held = held or runner.has_status(HERO, "stun") or runner.has_status(HERO, "root")
		if point.distance_to(hero) <= reach and (held or Warnings.imminent(_areas, hero)):
			return HERO
		return 0
	var best := HERO if game.hp < game.max_hp and point.distance_to(hero) <= reach else 0
	var fraction := float(game.hp) / float(game.max_hp) if best == HERO else 1.0
	for ally: Member in members.values():
		var actor: Dictionary = battle.actors[ally.id]
		var health := float(actor.hp) / float(actor.stats.max_hp)
		if health > 0.0 and health < fraction and point.distance_to(actor.position) <= reach:
			fraction = health
			best = ally.id
	return best


func _commit_action(_clip: StringName, id: String) -> void:
	var member: Member = members[id]
	var action := member.action
	if action.get("kind") == "combo":
		var target = action.target.get_ref()
		var game = _game.get_ref()
		var skill: Dictionary = action.skill
		if not _in_attack_range(member, target, game, skill):
			_cancel(member)
			return
		action.hits_left -= 1
		var finisher: bool = action.hits_left == 0
		_attack(member, target, game, skill, finisher)
		if game.is_basic_target(target):
			var hold := float(skill.numbers.stun_sec) if finisher else float(skill.numbers.swing_sec) + 0.04
			game.enemies.hold_for_combo(target, hold)
		if finisher:
			member.action = {}
		return
	member.action = {}
	if action.is_empty():
		return
	var game = _game.get_ref()
	var skill: Dictionary = action.skill
	if action.kind == "attack":
		_attack(member, action.target.get_ref(), game, skill)
		return
	if action.kind == "taunt":
		var foes := _provoke_targets(member, game, skill)
		for foe in foes:
			game.enemies.provoke(foe, member.id)
		if not foes.is_empty():
			member.cooldowns[skill.id] = float(skill.cooldown_sec)
		return
	var target := _support_target(member, game, skill)
	if target == 0:
		return
	member.cooldowns[skill.id] = float(skill.cooldown_sec)
	if action.kind == "barrier":
		member.guard_left = float(skill.duration_sec)
		member.guard_mult = float(skill.numbers.damage_taken_mult)
		member.shield = float(skill.numbers.shield_hp)
	else:
		var amount := float(skill.numbers.heal_hero_hp)
		var healed: float
		if target == HERO:
			var before: float = game.hp
			game.heal_run_hero(amount)
			healed = game.hp - before
		else:
			var ally: Dictionary = battle.actors[target]
			var before: float = ally.hp
			ally.hp = minf(ally.stats.max_hp, before + amount)
			healed = ally.hp - before
		game.enemies.add_heal_threat(game, member.id, member.body.position, healed)


func _in_attack_range(member: Member, target, game, skill: Dictionary) -> bool:
	if not game.is_basic_target(target):
		return false
	var at: Vector2 = battle.actors[member.id].position
	return at.distance_to(Warnings.plane(target.position)) <= float(skill.range_m) + float(target.radius)


func _attack(member: Member, target, game, skill: Dictionary, finisher := false, charged_damage := -1.0, charge_force := 0.0) -> void:
	if charged_damage < 0.0 and not _in_attack_range(member, target, game, skill):
		return
	var point := Warnings.plane(target.position)
	var key: int = game._combat_unit_id(target)
	var native := Roster.defenses(target)
	battle.add_actor(key, {"team": 2, "position": point, "hp": target.hp, "mana": 0.0,
		"armor_type": native.get("armor_type", "Normal"), "evade_pct": native.get("evade_pct", 0.0),
		"stats": {"armor": native.get("armor", 0.0)}})
	_targets[key] = target
	var result: Dictionary
	if charged_damage >= 0.0 or skill.kind == "combo":
		var damage := charged_damage
		if damage < 0.0:
			damage = float(skill.numbers.damage) + (member.bond - 1) * float(skill.numbers.damage_per_bond)
		result = battle.strike({"source_id": member.id, "target_id": key, "effect_id": skill.id,
			"amount": damage, "attack_type": battle.actors[member.id].attack_type})
	else:
		result = battle.basic_attack(member.id, key, skill.id)
	_targets.erase(key)
	battle.remove_actor(key)
	if result.actual <= 0.0:
		return
	var direction := Warnings.world(point - Vector2(battle.actors[member.id].position))
	if direction.is_zero_approx():
		direction = member.body.basis.z
	if charged_damage >= 0.0:
		if target is Enemies.Foe:
			game.enemies.shield_shove(target, direction, lerpf(0.12, 1.0, charge_force))
		game.present_weapon_weight(target, direction, 1 + roundi(charge_force * 2.0))
	elif target is Enemies.Foe:
		if member.data.id == "valen":
			game.present_weapon_weight(target, direction, 3 if finisher else 1, finisher)
		elif member.data.id == "lina" and target.hp > 0.0:
			# Light contact pose only: no shove, stagger, interruption or camera stop.
			target.flinch(direction, 0.60, 2.0 / 60.0)


func _scale_attack(event: Dictionary) -> void:
	if event.get("basic", false) and battle.actors.get(event.source_id, {}).get("owner_id", 0) == HERO:
		var member := _member_by_actor(event.source_id)
		if member != null and member.data.skills[0].slot != "attack":
			event.amount = float(event.amount) * Roster.STRENGTH_SCALE


func _protect_hero(event: Dictionary) -> void:
	if event.target_id != HERO:
		return
	var multiplier := 1.0
	var active: Member
	for member: Member in members.values():
		if member.guard_left > 0.0 and member.guard_mult < multiplier:
			multiplier = member.guard_mult
			active = member
	event.damage = float(event.damage) * multiplier
	if active != null and active.shield > 0.0:
		var absorbed := minf(active.shield, maxf(0.0, float(event.damage) - float(event.absorb)))
		event.absorb += absorbed
		active.shield -= absorbed


func _apply_threat_effect(operation: String, source: int, target: int, values: Dictionary) -> void:
	var game = _game.get_ref()
	var enemy = _targets.get(target)
	if is_instance_valid(enemy):
		game.enemies.apply_threat_effect(game, operation, source, enemy, values)


func _wound_adapter(target: int, actor: Dictionary, hit: Dictionary) -> Callable:
	return _write_hit.bind(_targets[target], actor, int(hit.source_id)) if _targets.has(target) else Callable()


func _write_hit(amount: float, target, actor: Dictionary, source: int) -> float:
	var game = _game.get_ref()
	var before: float = target.hp
	var actual: float = game._apply_enemy_wound(amount, target, Vector3.ZERO, 1.0, false)
	actor.hp = target.hp
	if actual > 0.0:
		var companion: Node3D
		for member: Member in members.values():
			if member.id == source:
				companion = member.body
				break
		game._after_enemy_hit(target, before, false, false, Vector3.ZERO, false, false, 0.0,
			false, 0, companion != null, "", companion, source)
	return actual


func _motion_filter(id: int, from: Vector2, requested: Vector2, _bypass: bool) -> Vector2:
	for member: Member in members.values():
		if member.id != id:
			continue
		var point := _clamp(requested, member)
		if contact_padding(id) > 0.0:
			point = _separate_body(member, point, _game.get_ref())
		if not member.data.modes.side.behavior.evade.on_telegraph:
			return point
		var padding := float(member.data.base_stats.collider_radius_m) + Warnings.EDGE_MARGIN
		var holds := _holds_ground(member, battle.actors[member.id])
		for area: Dictionary in _areas:
			if holds and area.get("defender", 0) == member.id:
				continue
			if not Warnings.contains(area, from, padding) and Warnings.contains(area, point, padding):
				return from
		return point
	return from


func _separate_body(member: Member, requested: Vector2, game) -> Vector2:
	var padding := contact_padding(member.id)
	if padding <= 0.0:
		return requested
	var radius := float(member.data.base_stats.collider_radius_m) + padding
	var circles: Array[Vector3] = []
	var hero := Warnings.plane(game.hero.position)
	if not game.hero_downed():
		circles.append(Vector3(hero.x, hero.y, radius + Enemies.HERO_RADIUS))
	for other: Member in members.values():
		if other != member and not _passive_station(other):
			var center: Vector2 = battle.actors[other.id].position
			circles.append(Vector3(center.x, center.y, radius + float(other.data.base_stats.collider_radius_m)))
	for foe in game.enemies.nearby(game, Warnings.world(requested), 3.0):
		if not game.is_basic_target(foe):
			continue
		var center := Warnings.plane(foe.position)
		var foe_radius: float = game.foe_walk_radius(foe)
		circles.append(Vector3(center.x, center.y, radius + foe_radius))
	var point := requested
	for iteration in 8:
		var clear := true
		for circle in circles:
			var center := Vector2(circle.x, circle.y)
			var offset := point - center
			if offset.length_squared() >= circle.z * circle.z - 0.000001:
				continue
			var axis := offset.normalized()
			if axis.is_zero_approx():
				axis = -Warnings.plane(member.body.basis.z).normalized()
			point = _clamp(center + axis * (circle.z + 0.002), member)
			clear = false
		if clear:
			return point
	# Tight groups or a wall can make sequential projection oscillate.
	# In that case choose the nearest free point along the contact circles.
	if _body_clear(point, circles):
		return point
	var best := point
	var best_distance := INF
	for circle in circles:
		var center := Vector2(circle.x, circle.y)
		for i in 24:
			var candidate := _clamp(center + Vector2.from_angle(TAU * i / 24.0) * (circle.z + 0.01), member)
			var distance := requested.distance_squared_to(candidate)
			if distance < best_distance and _body_clear(candidate, circles):
				best = candidate
				best_distance = distance
	return best


func _body_clear(point: Vector2, circles: Array[Vector3]) -> bool:
	for circle in circles:
		if point.distance_squared_to(Vector2(circle.x, circle.y)) < circle.z * circle.z - 0.000001:
			return false
	return true


func _clamp(requested: Vector2, member: Member) -> Vector2:
	var game = _game.get_ref()
	var radius := float(member.data.base_stats.collider_radius_m)
	var at: Vector3 = game.regions.clamp_position(Warnings.world(requested), radius)
	if game.camp != null:
		at = game.camp.push_out(at, radius)
	at = FieldMap.push_out_town(game, at, radius)
	return Warnings.plane(at)


func _face(member: Member, direction: Vector2) -> void:
	if not direction.is_zero_approx():
		member.body.rotation.y = atan2(direction.x, direction.y)


func _cancel(member: Member) -> void:
	if not member.action.is_empty():
		if member.action.kind == "attack":
			member.cooldowns.erase(member.action.skill.id)
		member.action.clear()
		# Return to the mounted motion controller's regular locomotion.
		member.motion._locomote(0.05)

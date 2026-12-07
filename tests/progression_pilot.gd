extends RefCounted

const Game := preload("res://game.gd")
const Bosses := preload("res://bosses.gd")
const Enemies := preload("res://enemies.gd")
const FieldMap := preload("res://field_map.gd")

static func release_actions() -> void:
	for action in ["west", "east", "north", "south"]:
		Input.action_release(action)

static func drive(g, defend_hearth := false, accept_raids := true) -> void:
	# A modest novice pilot: collect nearby XP, approach a target and circle it.
	# World direction is projected onto the same camera-relative axes as move_hero.
	# Call through the same HUD command as the player, between active trail packs.
	var hunt = g.hunt_trails
	var needs_raid: bool = accept_raids and hunt != null and not g.hunt_complete and not hunt.nest_revealed \
		and hunt.active_site() == null and hunt.raids_remaining(g.waves.wins) > 0
	if needs_raid and g.waves.can_call_next() and g.elapsed >= 30.0 and g.hero_defends_hearth():
		g.hud.wave_hud.press()
	if g.waves.pending_raids.has(g.waves.wave) and g.waves.recall_window_active() \
			and g.get_meta("pilot_answered_raid", 0) != g.waves.wave:
		if g.hero_defends_hearth():
			g.set_meta("pilot_answered_raid", g.waves.wave)
		else:
			g.request_recall()
			release_actions()
			return
	var goal: Vector3 = Vector3.ZERO
	var gem_distance := 25.0
	var found_gem := false
	for gem in g.field.gems:
		var distance: float = g.hero.position.distance_squared_to(gem.point)
		if distance < gem_distance:
			gem_distance = distance
			goal = gem.point
			found_gem = true
	var hearth_raider = _hearth_target(g) if defend_hearth and not g.waves.pending_raids.is_empty() else null
	var hunt_goal := _hunt_goal(g)
	var raid_gate := -1
	if defend_hearth and not hearth_raider:
		var preview: bool = g.waves.preview_active()
		var raid: Dictionary = g.waves.current_plan()
		if not g.waves.pending_raids.is_empty() and (preview or g.waves.burst_left > 0):
			raid_gate = int(raid.gate)
	if needs_raid and g.waves.can_call_next() and g.elapsed >= 30.0:
		goal = g.camp.center()
	elif raid_gate >= 0:
		var gate := FieldMap.world(g.regions.gate(raid_gate))
		# Defend the mouth of the physical road, just inside the sanctuary.
		# The fixed northeast gate has a different distance from the old frontier.
		goal = g.camp.position.move_toward(gate, FieldMap.SANCTUARY_RADIUS - 0.6)
	elif not hearth_raider and hunt_goal.is_finite():
		goal = hunt_goal
	elif hearth_raider or not found_gem:
		var target = hearth_raider if hearth_raider else g.nearest(100)
		if target:
			var away: Vector3 = (g.hero.position - target.position).normalized()
			goal = target.position + away * 2.4 + Vector3(-away.z, 0, away.x) * 1.1
	var direction: Vector3 = goal - g.hero.position
	for enemy in g.pack:
		if enemy.hp <= 0 or enemy.is_queued_for_deletion():
			continue
		var away: Vector3 = g.hero.position - enemy.position
		var near := away.length()
		if near > 0.01 and near < 1.6:
			direction += away / near * (1.6 - near) * 2.0
	direction = _around_brent_obstacles(g, direction.normalized())
	var input := Vector2(direction.dot(Game.ACROSS.normalized()), direction.dot(Game.DOWN.normalized()))
	release_actions()
	if absf(input.x) > 0.001:
		Input.action_press("east" if input.x > 0 else "west", absf(input.x))
	if absf(input.y) > 0.001:
		Input.action_press("south" if input.y > 0 else "north", absf(input.y))

static func _around_brent_obstacles(g, direction: Vector3) -> Vector3:
	# Use the town collision response to steer real movement input around facades.
	var at: Vector3 = g.hero.position
	var ahead := at + direction * 1.4
	if g.town.push_out(ahead, Enemies.HERO_RADIUS).is_equal_approx(ahead):
		return direction
	var side: int = g.get_meta("pilot_detour_side", 1)
	for angle: float in [PI / 4.0, PI / 2.0]:
		for sign: int in [side, -side]:
			var steer := direction.rotated(Vector3.UP, angle * sign)
			var probe := at + steer * 1.4
			if g.town.push_out(probe, Enemies.HERO_RADIUS).is_equal_approx(probe):
				g.set_meta("pilot_detour_side", sign)
				return steer
	return direction


static func combat_drive(g, defend_hearth := false) -> void:
	var target: Node3D = g.nearest(2.65, true)
	drive(g, defend_hearth)
	if g.recall_cast > 0.0 or (target != null and int(g.elapsed * 60.0 + 0.001) % 36 >= 9):
		release_actions()
	var specials = g.get("specials")
	if specials == null:
		return
	for index in specials.equipped.size():
		if specials.remaining[index] > 0.0:
			continue
		var row: Dictionary = specials.slot(index)
		var radius := float(row.radius) + float(row.lunge_m)
		var count := 0
		for foe in g.enemies.nearby(g, g.hero.position, radius):
			if foe.hp <= 0.0 or foe.is_queued_for_deletion() or not g.bosses.is_targetable(foe):
				continue
			if g.hero.position.distance_to(foe.position) > radius:
				continue
			count += 1
			if count >= 5 or g.bosses.owns(foe) or (foe.elite and foe.raid_wave > 0):
				g.request_special(index)
				break


static func _hunt_goal(g) -> Vector3:
	for core in g.bosses.active:
		if core.retreat != Bosses.Retreat.FIGHTING:
			return FieldMap.world(g.hunt_trails.nest)
	var hunt = g.hunt_trails
	if hunt == null or g.hunt_complete or g.bosses.spawned.has(g.expedition_target):
		return Vector3.INF
	if hunt.nest_revealed:
		return FieldMap.world(hunt.nest)
	var site = hunt.active_site()
	if site == null:
		return Vector3.INF
	var nearest = null
	var distance := 100.0
	for foe in g.pack:
		if not foe is Enemies.Foe or foe.trail_site != hunt.followed or foe.goal == &"idle":
			continue
		var gap: float = g.hero.position.distance_squared_to(foe.position)
		if gap < distance:
			distance = gap
			nearest = foe
	if nearest:
		var away: Vector3 = (g.hero.position - nearest.position).normalized()
		return nearest.position + away * 2.0 + Vector3(-away.z, 0, away.x) * 0.7
	return FieldMap.world(site.uv)

static func _hearth_target(g):
	for core in g.bosses.active:
		if core.hp > 0.0 and core.at_camp:
			return core
	var best = null
	var distance := INF
	for foe in g.pack:
		if foe is Enemies.Foe and foe.hp > 0.0 and foe.goal == &"camp" and g.camp.in_sanctuary(foe.position):
			var proximity: float = g.camp.position.distance_squared_to(foe.position)
			if proximity < distance:
				best = foe
				distance = proximity
	return best


static func choose_card(g) -> String:
	# Select only offered cards; no rerolls and no manually assigned build levels.
	var priority := ["dagger", "orb", "ancient_lightning", "slash", "thorn_whip", "sylph_flame"]
	var best := 0
	var score := -INF
	for index in g.choices.size():
		var card: Dictionary = g.choices[index]
		var rank := priority.find(card.id)
		var value := 100.0 - rank * 8.0 if rank >= 0 else 20.0
		if card.get("special", false):
			value = 110.0
		if card.id == "recover":
			value = 90.0 if g.hp < g.max_hp * 0.4 else -10.0
		if card.id == "ward":
			value = -20.0
		if value > score:
			score = value
			best = index
	var id: String = g.choices[best].id
	g.choose_upgrade(best)
	return id


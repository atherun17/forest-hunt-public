extends RefCounted

const RULES: Dictionary = preload("res://data/threat.json").data
const HERO := 1

var scores := {}
var target := HERO
var forced := 0
var forced_until := 0.0
var discovered := false


func add(actor: int, amount: float) -> void:
	if amount > 0.0:
		scores[actor] = float(scores.get(actor, 0.0)) + amount


func provoke(actor: int, expires := 0.0) -> void:
	if expires > 0.0:
		scores.clear()
		discovered = true
		forced = actor
		forced_until = expires
	var highest := 0.0
	for value: float in scores.values():
		highest = maxf(highest, value)
	scores[actor] = highest * float(RULES.taunt_mult) + float(RULES.taunt_bonus)
	if forced == 0 or forced == actor:
		target = actor


func choose(allies: Dictionary, point: Vector3, elapsed: float, delta: float, ranged: bool) -> int:
	for id: int in scores.keys():
		if not allies.has(id) or point.distance_squared_to(allies[id]) > float(RULES.drop_radius_m) ** 2:
			scores.erase(id)
	if forced != 0 and scores.has(forced):
		if elapsed < forced_until:
			target = forced
		else:
			# The forced target starts open competition in first place.
			provoke(forced)
			forced = 0
	else:
		forced = 0
	var nearest := 0
	var nearest_distance := float(RULES.drop_radius_m) ** 2
	for id: int in allies:
		var distance := point.distance_squared_to(allies[id])
		if distance <= nearest_distance and (nearest == 0 or distance < nearest_distance):
			nearest = id
			nearest_distance = distance
	if (not discovered or scores.is_empty()) and nearest != 0:
		discovered = true
		add(nearest, float(RULES.discovery))
		if not scores.has(target):
			target = nearest
	for id: int in allies:
		if point.distance_squared_to(allies[id]) <= float(RULES.near_radius_m) ** 2:
			add(id, float(RULES.near_per_sec) * delta)
	if forced != 0:
		return forced
	var incumbent := target if scores.has(target) else 0
	var best := incumbent
	var best_score := float(scores.get(incumbent, 0.0))
	for id: int in scores:
		var score := float(scores[id])
		if score > best_score:
			best = id
			best_score = score
	var switch_mult := float(RULES.ranged_switch_mult if ranged else RULES.melee_switch_mult)
	if incumbent == 0 or best_score > float(scores[incumbent]) * switch_mult:
		target = best
	return target if scores.has(target) else HERO

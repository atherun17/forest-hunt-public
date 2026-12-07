extends SceneTree

const Runner := preload("res://mb/effect_runner.gd")
const HP := 100000.0
var checks := 0
var failures := 0


func _initialize() -> void:
	_straight()
	_homing()
	_pierce()
	_returning()
	_areas()
	_field()
	_chain()
	_split()
	_validation()
	print("MB-C04 spatial effects: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func world(positions: Array, armor_type := "Normal") -> Runner:
	var battle := Runner.new()
	for i: int in positions.size():
		battle.add_actor(i + 1, {"team": 1 if i == 0 else 2, "position": positions[i],
			"hp": HP, "mana": 1000.0, "armor_type": armor_type,
			"stats": {"armor": 25, "max_hp": HP, "max_mana": 1000}})
	return battle


func advance(battle: Runner, ticks: int) -> void:
	for i: int in ticks:
		battle.core.tick += 1
		battle.update()


func damaged(battle: Runner, id: int) -> float:
	return HP - battle.actors[id].hp


func definition(reference: String, operation: Dictionary, selector: Dictionary, target: Dictionary) -> Dictionary:
	return {"version": 1, "ability": reference, "levels": {"1": {}}, "cast": {"target": target},
		"effects": [{"when": "cast_success", "id": "apply", "target": selector, "do": [operation]}]}


func projectile(kind: String, amount: int, reach: int, radius: int, damage_type := "magic") -> Dictionary:
	# Flight speed is a deterministic fixture. The reviewed evidence records shape and damage.
	return {"op": "damage", "amount": amount, "attack_type": "Hero", "damage_type": damage_type,
		"delivery": {"kind": kind, "speed": 6000, "range": reach, "radius": radius}}


func aimed(radius: int) -> Dictionary:
	return {"kind": "event.target", "team": "enemy", "radius": radius}


func point_cast(def: Dictionary, reach: int, cost: int, cooldown: int) -> Dictionary:
	def.cast.merge({"range": reach, "cost": cost, "cooldown": cooldown})
	return def


func _straight() -> void:
	# AOsh's straight trajectory, 900 length, 150 radius and 4000 damage.
	# First-contact stop and physical damage are isolated engine controls. AOsh itself pierces.
	var battle := world([Vector2.ZERO, Vector2(600, 0), Vector2(680, 0), Vector2(260, 151)])
	var def := definition("test/AOsh_forward_only", projectile("straight", 4000, 900, 150, "normal"), {}, aimed(700))
	var slot := battle.grant(1, def)
	var hits := []
	var core := battle.core
	battle.spatial.impacted.connect(func(_id: int, target: int, _pos: Vector2, actual: float) -> void:
		hits.append([core.tick, target, actual]))
	check(battle.cast(slot, 3), "straight shot accepted")
	advance(battle, 4)
	check(hits.is_empty() and battle.spatial.counts() == Vector2i(1, 0), "nothing hit before travel")
	advance(battle, 1)
	check(hits == [[5, 2, 2000.0]], "swept impact stops at first enemy and respects physical armor")
	check(damaged(battle, 3) == 0 and damaged(battle, 4) == 0, "far and off-axis targets are untouched")
	check(battle.spatial.counts() == Vector2i(0, 1), "impact returns slot to free pool")
	check(battle.cast(slot, 3) and battle.spatial.counts() == Vector2i(1, 0), "next cast reuses pooled slot")
	battle.remove_actor(1)
	advance(battle, 1)
	check(battle.spatial.counts() == Vector2i(0, 1), "removing the caster retires outstanding deliveries")


func _homing() -> void:
	# A0EW (AHtb) level 1 bolt: damage 2000, cast range 800, cost 50, cooldown 8.
	var battle := world([Vector2.ZERO, Vector2(270, 0), Vector2(270, 0), Vector2(801, 0)])
	var def := definition("H00C/hero_skill/1/A0EW", projectile("homing", 2000, 800, 6), {}, aimed(800))
	def.cast.merge({"cost": 50, "cooldown": 8})
	var slot := battle.grant(1, def)
	check(not battle.cast(slot, 4), "A0EW rejects a target beyond 800")
	check(battle.cast(slot, 2) and battle.actors[1].mana == 950, "A0EW selects target and spends 50 mana")
	advance(battle, 1)
	battle.move_actor(2, Vector2(270, 120))
	advance(battle, 3)
	check(damaged(battle, 2) == 2000 and damaged(battle, 3) == 0, "A0EW follows the moving target only")
	check(battle.spatial.counts() == Vector2i(0, 1) and not battle.cast(slot, 2), "A0EW slot released and cooldown active")

	# Apxf level 1 passive: periodic homing 400 to an enemy in range 600, cooldown 1 s.
	battle = world([Vector2.ZERO, Vector2(590, 0), Vector2(601, 0)])
	def = definition("Eilm/passive/3/Apxf", projectile("homing", 400, 600, 6),
		{"kind": "nearest", "team": "enemy", "radius": 600}, {})
	def.erase("cast")
	def.period = 1
	def.effects[0].when = "periodic"
	check(battle.grant(1, def) != 0, "Apxf schedules its periodic homing shot")
	advance(battle, 59)
	check(battle.spatial.counts().x == 0, "Apxf waits one second")
	advance(battle, 7)
	check(damaged(battle, 2) == 400 and damaged(battle, 3) == 0, "Apxf hits for 400 within 600")


func _pierce() -> void:
	var battle := world([Vector2.ZERO, Vector2(90, 0), Vector2(105, 149), Vector2(900, 149),
		Vector2(901, 0), Vector2(500, 151), Vector2(-1, 0)])
	var wave := projectile("pierce", 4000, 900, 150)
	wave.delivery.final_radius = 150
	var def := point_cast(definition("Nman/hero_skill/1/AOsh", wave, {"kind": "self"}, {"kind": "point"}), 700, 5, 5)
	var slot := battle.grant(1, def)
	check(battle.cast(slot, 0, {"point": Vector2(650, 0)}), "AOsh wave starts toward the aim point")
	advance(battle, 9)
	check(damaged(battle, 2) == 4000 and damaged(battle, 3) == 4000 and damaged(battle, 4) == 4000,
		"AOsh 150 radius hits once across cells including at its 900 end")
	check(damaged(battle, 5) == 0 and damaged(battle, 6) == 0 and damaged(battle, 7) == 0
		and battle.spatial.counts() == Vector2i(0, 1), "AOsh flat ends and sides exclude exterior targets")

	battle = world([Vector2.ZERO, Vector2(20, 104), Vector2(20, 200), Vector2(780, 285),
		Vector2(780, 299), Vector2(801, 0)])
	wave = projectile("pierce", 5000, 800, 100)
	wave.delivery.final_radius = 300
	def = point_cast(definition("AUcs", wave, {"kind": "self"}, {"kind": "point"}), 700, 70, 5)
	check(battle.cast(battle.grant(1, def), 0, {"point": Vector2(700, 0)}), "AUcs expanding wave starts")
	advance(battle, 8)
	check(damaged(battle, 2) == 5000 and damaged(battle, 4) == 5000, "AUcs expands 100 to 300 by 800")
	check(damaged(battle, 3) == 0 and damaged(battle, 5) == 0 and damaged(battle, 6) == 0,
		"AUcs does not apply final width early or clip past the end")


func _returning() -> void:
	# Engine extension: the two passes each hit once.
	var battle := world([Vector2.ZERO, Vector2(120, 0), Vector2(175, 80)])
	var slot := battle.grant(1, definition("test/return", projectile("return", 100, 360, 6), {}, aimed(600)))
	check(battle.cast(slot, 2), "returning flight starts")
	advance(battle, 4)
	check(damaged(battle, 2) == 100 and battle.spatial.counts().x == 1, "turnaround keeps projectile alive")
	advance(battle, 4)
	check(damaged(battle, 2) == 200 and battle.spatial.counts().x == 0, "return pass hits once and reaches its caster")
	check(battle.cast(slot, 2), "second return cast starts")
	advance(battle, 4)
	battle.move_actor(1, Vector2(0, 150))
	advance(battle, 5)
	check(damaged(battle, 3) == 100 and battle.spatial.counts().x == 0, "return leg tracks caster's updated location")


func _areas() -> void:
	var battle := world([Vector2.ZERO, Vector2(400, 0), Vector2(-400, 0), Vector2(0, 401)])
	var damage := {"op": "damage", "amount": 3000, "attack_type": "Hero"}
	var circle := {"kind": "radius", "radius": 400, "team": "enemy"}
	check(battle.cast(battle.grant(1, definition("AHtc", damage, circle, {"kind": "self"}))), "AHtc circle dispatched")
	check(damaged(battle, 2) == 3000 and damaged(battle, 3) == 3000 and damaged(battle, 4) == 0,
		"AHtc does 3000 to foes at radius 400 including behind the caster")

	battle = world([Vector2.ZERO, Vector2(124, 2), Vector2(130, 2), Vector2(299, 450),
		Vector2(301, 450), Vector2(0, 451), Vector2(0, -1)])
	damage.amount = 1100
	var cone := {"kind": "cone", "distance": 450, "start_radius": 125, "end_radius": 300, "team": "enemy"}
	var def := point_cast(definition("Nklj/hero_skill/2/ANbf", damage, cone, {"kind": "point"}), 375, 80, 6)
	check(battle.cast(battle.grant(1, def), 0, {"point": Vector2(0, 375)}), "ANbf takes direction from the aim point")
	check(damaged(battle, 2) == 1100 and damaged(battle, 4) == 1100, "ANbf hits at the start radius and far corner")
	check(damaged(battle, 3) == 0 and damaged(battle, 5) == 0 and damaged(battle, 6) == 0 and damaged(battle, 7) == 0,
		"ANbf width grows from 125 to 300 over 450 and excludes targets behind")

	battle = world([Vector2.ZERO, Vector2(900, 150), Vector2(450, 151), Vector2(-1, 0), Vector2(901, 0)])
	damage.amount = 4000
	var line := {"kind": "line", "distance": 900, "start_radius": 150, "end_radius": 150, "team": "enemy"}
	def = point_cast(definition("Nman/hero_skill/1/AOsh", damage, line, {"kind": "point"}), 700, 5, 5)
	check(battle.cast(battle.grant(1, def), 0, {"point": Vector2(700, 0)}), "AOsh line selector cast")
	check(damaged(battle, 2) == 4000 and damaged(battle, 3) == 0 and damaged(battle, 4) == 0 and damaged(battle, 5) == 0,
		"AOsh line includes the 900-by-150 far corner and excludes side, rear and beyond")


func _field() -> void:
	# AHfs level 1, testing both pulse phases separately. Shared cap 960 belongs to the ability recipe.
	var battle := world([Vector2.ZERO, Vector2(700, 0), Vector2(1101, 0)])
	var damage := {"op": "damage", "amount": 500, "attack_type": "Hero", "delivery": {
		"kind": "field", "duration": 0.75, "interval": 0.33, "targets": {"radius": 300}}}
	var def := point_cast(definition("Hkal/hero_skill/2/AHfs", damage, {"kind": "self"}, {"kind": "point"}), 800, 90, 7)
	def.cast.windup = 0.66
	var slot := battle.grant(1, def)
	check(battle.cast(slot, 0, {"point": Vector2(800, 0)}), "AHfs windup starts for the 800-range aim point")
	advance(battle, 59)
	check(damaged(battle, 2) == 0, "AHfs waits for 0.66 s windup and first 0.33 s pulse")
	advance(battle, 1)
	check(damaged(battle, 2) == 500 and damaged(battle, 3) == 0, "AHfs deals 500 within 300 on the first pulse")
	battle.move_actor(2, Vector2(1101, 0))
	battle.move_actor(3, Vector2(1100, 0))
	advance(battle, 20)
	check(damaged(battle, 2) == 500 and damaged(battle, 3) == 500, "AHfs reevaluates occupants before its second pulse")
	advance(battle, 20)
	check(damaged(battle, 3) == 500 and battle.spatial.counts() == Vector2i(0, 1), "AHfs initial field expires at 0.75 s")

	battle = world([Vector2.ZERO, Vector2(700, 0), Vector2(1101, 0)])
	damage.amount = 250
	damage.delivery.duration = 6
	damage.delivery.interval = 1
	def.cast.windup = 0
	slot = battle.grant(1, def)
	check(battle.cast(slot, 0, {"point": Vector2(800, 0)}), "AHfs lingering phase starts in isolation")
	advance(battle, 60)
	check(damaged(battle, 2) == 250, "AHfs lingering pulse deals 250 at one second")
	advance(battle, 300)
	check(damaged(battle, 2) == 1500 and damaged(battle, 3) == 0 and battle.spatial.counts() == Vector2i(0, 1),
		"AHfs lingering primitive emits six pulses over six seconds before a recipe cap")


func _chain() -> void:
	var positions := [Vector2.ZERO]
	for i: int in 17:
		positions.append(Vector2(100 + i * 500, 0))
	positions.append(Vector2(600, 501))
	var battle := world(positions, "Hero")
	var selector := {"kind": "chain", "first": "event.target", "team": "enemy",
		"radius": 700, "jump_radius": 500, "count": 16}
	var damage := {"op": "damage", "amount": 2000, "attack_type": "Spells", "damage_type": "lightning", "falloff": 1.04}
	var def := definition("Nkjx/hero_skill/1/A03P", damage, selector, aimed(700))
	def.cast.merge({"cost": 100, "cooldown": 7})
	var slot := battle.grant(1, def)
	var order := []
	battle.core.after_damage.connect(func(event: Dictionary) -> void: order.append(event.target_id))
	check(not battle.cast(slot, 4), "A03P initial target beyond 700 rejected")
	check(battle.cast(slot, 2) and battle.actors[1].mana == 900, "A03P spends 100 mana on cast")
	check(order == range(2, 18), "A03P reaches up to 16 distinct targets at jumps of 500")
	check(damaged(battle, 2) == 1500 and damaged(battle, 3) == 1560
		and is_equal_approx(damaged(battle, 4), 1622.4) and is_equal_approx(damaged(battle, 17), 2701.4152582603747),
		"A03P grows by 4% per jump; Hero armor type applies 0.75 and armor value 25 is ignored")
	check(damaged(battle, 18) == 0 and damaged(battle, 19) == 0, "A03P stops at target cap and excludes distant decoy")

	battle = world([Vector2.ZERO, Vector2(10, 0), Vector2(270, 0), Vector2(300, 0), Vector2(240, 0), Vector2(330, 0)])
	selector.merge({"radius": 280, "jump_radius": 30, "count": 3}, true)
	damage.falloff = 0.5
	slot = battle.grant(1, definition("test/chain_ties", damage, selector, aimed(280)))
	order.clear()
	battle.core.after_damage.connect(func(event: Dictionary) -> void: order.append(event.target_id))
	check(battle.cast(slot, 3) and order == [3, 4, 6], "chain starts at selected target and resolves equal jumps by id")


func _split() -> void:
	# Equal-budget split is an engine extension.
	var battle := world([Vector2.ZERO, Vector2(10, 0), Vector2(20, 0), Vector2(30, 0)])
	var damage := {"op": "damage", "amount": 120, "attack_type": "Hero", "split": true}
	var slot := battle.grant(1, definition("test/equal_split", damage,
		{"kind": "radius", "team": "enemy", "radius": 21}, {"kind": "self"}))
	check(battle.cast(slot), "split damage cast")
	check(damaged(battle, 2) == 60 and damaged(battle, 3) == 60 and damaged(battle, 4) == 0,
		"only eligible targets share the fixed 120 damage budget")


func _validation() -> void:
	var battle := world([Vector2.ZERO, Vector2(10, 0)])
	var op := projectile("spline", 100, 360, 6)
	var invalid := definition("test/invalid", op, {}, aimed(600))
	check(battle.grant(1, invalid) == 0, "reject unknown travel kind")
	op.delivery = {"kind": "field", "duration": 1, "interval": 0.25}
	check(battle.grant(1, invalid) == 0, "field requires a bounded radius")
	op.delivery = {"kind": "straight", "speed": 60, "range": 360, "radius": 6}
	var slot := battle.grant(1, invalid)
	check(not battle.cast(slot, 2, {"direction": Vector2(NAN, 0)}), "reject nonfinite aiming vectors")
	op.erase("delivery")
	for factor: Variant in [-0.1, INF, NAN, "1.04", true]:
		op.falloff = factor
		check(battle.grant(1, invalid) == 0, "reject invalid chain multiplier before cast")
	op.falloff = 0
	check(battle.grant(1, invalid) != 0, "zero factor is valid")
	op.falloff = {"level_field": "chain_factor"}
	invalid.levels = {"1": {"chain_factor": 1.04}, "2": {"chain_factor": 1.5}}
	check(battle.grant(1, invalid) != 0, "source-based multiplier accepts amplifying ranks")
	invalid.levels["2"].chain_factor = -0.01
	check(battle.grant(1, invalid) == 0, "source-based multiplier validates every rank")

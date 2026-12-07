extends SceneTree

const Runner := preload("res://mb/effect_runner.gd")
const Formula := preload("res://mb/effect_formula.gd")
var checks := 0
var failures := 0
var trace := []


func _initialize() -> void:
	_event_paths()
	_inventory_and_point_casts()
	_ledger_casts()
	_statuses()
	_targets_and_formulas()
	print("MB-C03 runner: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(description)


func world() -> Runner:
	var r := Runner.new()
	for id in [1, 2, 3]:
		r.add_actor(id, {"hp": 10000.0, "mana": 100.0, "level": 7, "team": 1 if id == 1 else 2,
			"position": Vector2(10 * (id - 1), 0), "stats": {"agi": 12, "armor": 0,
			"max_mana": 100, "max_hp": 10000}})
	r.executed.connect(func(kind: String, owner: int, target: int, effect: String) -> void:
		trace.append([kind, owner, target, effect]))
	trace.clear()
	return r


func rule(kind: String, ops: Array = [], selector: Dictionary = {}) -> Dictionary:
	return {"id": kind, "when": kind, "do": ops, "target": selector}


func definition(effects: Array) -> Dictionary:
	return {"version": 1, "ability": "probe", "levels": {"1": {}, "2": {}}, "effects": effects}


func advance(r: Runner, ticks: int) -> void:
	for i in ticks:
		r.core.tick += 1
		r.update()


func seen(kind: String, owner: int, target: int) -> bool:
	return [kind, owner, target, kind] in trace


func _event_paths() -> void:
	var r := world()
	var effects := []
	for kind: String in Runner.EVENTS:
		# MB-C06 tests the restricted pre-death handler with AIrc.
		if kind == "before_death":
			continue
		effects.append(rule(kind, [{"op": "resource", "amount": 0}]))
	var d := definition(effects)
	d.cast = {"windup": 0.1, "cost": 7, "cooldown": 1, "target": {"kind": "nearest", "team": "enemy"}}
	d.period = 0.25
	d.aura = {"kind": "radius", "team": "enemy", "radius": 12}
	var slot := r.grant(1, d)
	r.grant(2, definition([rule("received"), rule("death")]))
	check(slot > 0 and r.cast(slot), "windup starts")
	check(seen("cast_started", 1, 2), "cast_started selects enemy")
	r.interrupt(slot)
	check(seen("cast_interrupted", 1, 2) and r.actors[1].mana == 100, "interrupt keeps mana/cooldown")
	check(r.cast(slot), "retry after interrupt")
	advance(r, 6)
	check(seen("cast_success", 1, 2) and r.actors[1].mana == 93, "cast success at deadline")
	check(not r.cast(slot), "cooldown rejects manual repeat")
	advance(r, 8)
	check(not seen("aura_enter", 1, 2), "no aura work before tick 15")
	advance(r, 1)
	check(seen("periodic", 1, 1), "periodic at tick 15")
	check(seen("aura_enter", 1, 2), "aura_enter at quarter second")
	r.move_actor(2, Vector2(40, 0))
	advance(r, 15)
	check(seen("aura_leave", 1, 2), "aura_leave after crossing boundary")
	for kind in ["equip", "pickup", "use", "trade", "unequip"]:
		r.item_event(slot, kind, 1)
		check(seen(kind, 1, 1), "%s dispatch" % kind)
	r.set_toggle(slot, true)
	r.set_toggle(slot, true)
	r.set_toggle(slot, false)
	check(trace.count(["toggle_on", 1, 1, "toggle_on"]) == 1 and seen("toggle_off", 1, 1), "toggle edges only")
	var hit := {"source_id": 1, "target_id": 2, "basic": true, "amount": 20000}
	r.strike(hit)
	for kind in ["attack_declared", "before_basic_damage", "basic_hit", "kill"]:
		check(seen(kind, 1, 2), "%s at combat boundary" % kind)
	for kind in ["received", "death"]:
		check(seen(kind, 2, 1), "%s on defender" % kind)
	r.strike(hit)
	check(trace.count(["kill", 1, 2, "kill"]) == 1, "kill announced once")


func _inventory_and_point_casts() -> void:
	var r := world()
	r.actors[1].mana = 0
	var potion := definition([rule("use", [{"op": "resource", "amount": 10}])])
	var first := r.grant(1, potion)
	r.grant(1, potion)
	check(r.item_event(first, "use", 1) and r.actors[1].mana == 10, "only the selected potion fires")
	check(not r.item_event(first, "cast_success", 1), "inventory actions cannot bypass casting checks")
	var area := {"kind": "point", "team": "enemy", "radius": 4}
	var spell := definition([rule("cast_success", [{"op": "damage", "amount": 100}], area)])
	spell.cast = {"target": area, "windup": 0.1, "range": 25, "cost": 1}
	var slot := r.grant(1, spell)
	var aim := {"point": Vector2(20, 0)}
	check(r.cast(slot, 3, aim), "point cast accepts a ground position")
	aim.point = Vector2.ZERO
	advance(r, 6)
	check(r.actors[3].hp < 10000 and r.actors[2].hp == 10000, "cast uses committed position after windup")
	check(not r.cast(slot, 0, {"point": Vector2(26, 0)}), "ground aim beyond cast range rejected")
	check(r.cast(slot, 0, {"point": Vector2(0, 20)}), "manual cast can commit to empty ground")
	advance(r, 6)
	check(r.actors[1].mana == 8, "empty-ground casts pay on success")
	var before: float = r.actors[3].hp
	r.set_auto(slot, true)
	advance(r, 1)
	check(r.grants[slot].pending.aim.point == Vector2(10, 0), "auto aims ground spell at nearest enemy")
	r.set_auto(slot, false)
	r.move_actor(2, Vector2(40, 0))
	r.move_actor(3, Vector2(10, 0))
	advance(r, 6)
	check(r.actors[2].hp == 10000 and r.actors[3].hp < before, "area hits new occupant at cast position")


func _ledger_casts() -> void:
	var r := world()
	var d: Dictionary = Runner.catalog()["H00C/hero_skill/1/A0EW"]
	var slot := r.grant(1, d, 2)
	r.actors[2].hero = true
	r.actors[2].armor_type = "Hero"
	r.actors[2].stats.armor = 5
	var hits := []
	r.core.after_damage.connect(func(ev: Dictionary) -> void:
		hits.append([ev.damage_type, ev.attack_type, ev.actual]))
	check(slot > 0 and r.cast(slot), "reviewed base and trigger accepted")
	var expected := 3500 * 0.75 + 120 * 0.75
	check(hits == [["magic", "Spells", 2625.0], ["lightning", "Spells", 90.0]], "A0EW components vs Hero armor 5")
	check(is_equal_approx(r.actors[2].hp, 10000 - expected) and r.stunned(2), "base damage, stun and Ba agility damage")
	check(trace == [["cast_success", 1, 2, "storm_bolt"], ["cast_success", 1, 2, "Ba_lightning"]], "base/trigger order and multiplicity")
	check(r.actors[1].mana == 30 and r.grants[slot].ready == 480, "rank two mana and cooldown fields")
	advance(r, 59)
	check(r.stunned(2), "hero stun remains through tick 59")
	advance(r, 1)
	check(not r.stunned(2), "hero stun expires at tick 60")
	check(r.set_auto(slot, true), "auto accepted")
	advance(r, 420)
	check(r.actors[2].hp == 10000 - expected, "auto requires mana")
	var basic := r.strike({"source_id": 1, "target_id": 2, "basic": true, "attack_type": "Normal",
		"effect_id": "basic", "amount": 120})
	check(is_equal_approx(basic.actual, 100.0) and hits.back() == ["normal", "Normal", 100.0], "same target reduces a 120-point basic hit to 100")
	r.actors[1].mana = 70
	r.move_actor(2, Vector2(1000, 0))
	advance(r, 1)
	check(r.actors[1].mana == 0 and r.stunned(3), "auto uses in-range enemy, charges mana")
	check(r.set_auto(slot, false), "disable auto")
	r.actors[1].illusion = true
	check(not r.set_auto(slot, true), "illusion cannot auto cast")
	check(r.grant(1, d, 0) == 0, "reject missing rank")


func _statuses() -> void:
	var r := world()
	var effect := {"op": "status", "group": "haste", "stat": "agi", "value": 5, "seconds": 1}
	r.grant(1, definition([rule("use", [effect])]))
	var shorter := effect.duplicate()
	shorter.seconds = 0.25
	r.grant(3, definition([rule("use", [shorter])]))
	r.notify("use", 1, 2)
	advance(r, 30)
	r.notify("use", 1, 2)
	advance(r, 35)
	check(r.actor_view(2).stats.agi == 17, "same buff refreshes duration without doubling")
	r.notify("use", 3, 2)
	advance(r, 15)
	check(r.actor_view(2).stats.agi == 12, "old timed source does not resurface")
	var aura_op := effect.duplicate()
	aura_op.aura = true
	var d := definition([rule("aura_enter", [aura_op])])
	d.aura = {"kind": "radius", "radius": 25, "team": "any"}
	var a := r.grant(1, d)
	var b := r.grant(3, d)
	advance(r, 15)
	check(r.actor_view(2).stats.agi == 17, "overlapping same-group auras apply once")
	r.revoke(a)
	check(r.actor_view(2).stats.agi == 17, "second aura keeps its contribution")
	r.revoke(b)
	check(r.actor_view(2).stats.agi == 12, "last aura removal restores base")
	var additive := effect.duplicate()
	additive.stack = "add"
	r.grant(2, definition([rule("use", [additive])]))
	r.notify("use", 2, 1)
	r.notify("use", 2, 1)
	check(r.actor_view(1).stats.agi == 22, "explicit additive stack")
	var invalid := definition([])
	invalid.period = 0
	check(r.grant(1, invalid) == 0, "reject zero period")


func _targets_and_formulas() -> void:
	var r := world()
	r.move_actor(3, Vector2(-10, 0))
	var selectors := {
		"nearest": {"kind": "nearest"}, "radius": {"kind": "radius", "radius": 11},
		"cone": {"kind": "cone", "angle_deg": 60}, "line": {"kind": "line", "width": 2},
		"point": {"kind": "point", "radius": 1}, "fixed": {"kind": "fixed", "id": 3},
		"chain": {"kind": "chain", "radius": 11, "jump_radius": 21, "count": 2}}
	var expected := {"nearest": [2], "radius": [2, 3], "cone": [2], "line": [2],
		"point": [3], "fixed": [3], "chain": [2, 3]}
	for kind: String in selectors:
		var selector: Dictionary = selectors[kind]
		selector.team = "enemy"
		var d := definition([rule("use", [], selector)])
		var slot := r.grant(1, d)
		trace.clear()
		r.notify("use", 1, 2, {"point": Vector2(-10, 0), "direction": Vector2.RIGHT})
		check(trace.map(func(row: Array) -> int: return row[2]) == expected[kind], "target selection " + kind)
		r.revoke(slot)
	var amount := {"mul": [{"get": "skill.level"}, {"add": [{"get": "caster.level"}, {"get": "caster.stats.agi"}]}]}
	var d := definition([rule("use", [{"op": "heal", "amount": amount}])])
	r.actors[2].hp = 80
	r.grant(1, d, 2)
	r.notify("use", 1, 2)
	check(r.actors[2].hp == 118, "skill rank, hero level, attribute expression")
	check(Formula.read({"div": [5, 0]}, {}) == null and not Formula.valid({"unknown": []}, {}), "reject unsafe expressions")

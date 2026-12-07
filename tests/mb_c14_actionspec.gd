extends SceneTree

const Compiler := preload("res://mb/action_spec.gd")
const Runner := preload("res://mb/effect_runner.gd")
const HP := 10000.0

var checks := 0
var failures := 0


func _initialize() -> void:
	_compile()
	_load_validation_and_contracts()
	_snapshot_and_cancel()
	_repeat_and_ids()
	_travel()
	_field_and_ownership()
	_state_and_unit_credit()
	_proc_units()
	_lineage()
	_limits()
	_max_normal_loadout()
	print("MB-C14 ActionSpec: %d/%d checks" % [checks - failures, checks])
	quit(1 if failures else 0)


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(what)


func world(points: Array) -> Runner:
	var battle := Runner.new()
	for i: int in points.size():
		battle.add_actor(i + 1, {"position": points[i], "team": 1 if i == 0 else 2, "hp": HP,
			"mana": 100.0, "stats": {"attack_base": 10, "max_hp": HP, "max_mana": 100}})
	return battle


func advance(battle: Runner, ticks: int) -> void:
	for i: int in ticks:
		battle.core.tick += 1
		battle.update()


func basic(delivery: Dictionary, action := "basic") -> Dictionary:
	return {"action": action, "delivery": delivery, "mv": 1, "slots": 2}


func catalog() -> Dictionary:
	var arms := {"capabilities": ["contact", "direction", "socket"], "range": 100,
		"windup": 0.0, "recovery": 0.0}
	var contact := {"kind": "contact", "radius": 12, "angle": 90}
	var projectile := {"kind": "projectile", "range": 40, "speed": 600, "radius": 0.25}
	var card := basic(contact, "direction").merged({"cost": 5, "cooldown": 0.5})
	var aim := basic({"kind": "target", "radius": 25}, "target").merged({"cooldown": 1})
	var magic := basic({"kind": "self"}, "self").merged({"cooldown": 1})
	var area := basic({"kind": "field", "radius": 2, "duration": 0.3, "interval": 0.1},
		"point").merged({"cooldown": 1})
	return {"weapons": {
		"sword": {"actions": {"basic": arms, "direction": arms.merged({"windup": 0.1}, true)},
			"basic": basic(contact)},
		"bow": {"actions": {"basic": arms}, "basic": basic(projectile)}},
		"fallback": {"direction": arms, "target": arms, "self": arms, "point": arms},
		"cards": {"cut": card, "target": aim, "self": magic, "field": area},
		"tags": {
			"wave": {"kind": "extra", "parameter": "range", "delivery":
				{"kind": "wave", "range": 30, "speed": 600, "radius": 0.5}},
			"multi": {"kind": "multi_hit", "value": 2},
			"burst": {"kind": "burst", "value": 1, "interval": 0.1},
			"pierce": {"kind": "pierce", "value": 1},
			"split": {"kind": "split", "value": 1},
			"orbit": {"kind": "orbit", "value": 8},
			"home": {"kind": "homing", "value": 1},
			"return": {"kind": "return", "value": 1},
			"bounce": {"kind": "bounce", "value": 1},
			"ring": {"kind": "shape", "shape": "ring", "value": 9},
			"cone": {"kind": "shape", "shape": "cone", "value": 4},
			"targets": {"kind": "target_count", "value": 1},
			"channel": {"kind": "channel", "value": 2, "interval": 0.1}},
		"evolutions": {"air": {"card": "cut", "result":
			{"action": "direction", "delivery": {"kind": "wave", "range": 8, "speed": 600}, "mv": 2}}}}


func tag(id: String, rank := 1) -> Dictionary:
	return {"id": id, "rank": rank}


func build(tags: Array, weapon := "sword") -> Dictionary:
	return {"owner": 1, "weapon": weapon, "basic_tags": tags, "cards": {}}


func _compile() -> void:
	var compiler := Compiler.new(catalog())
	check(compiler.error == "", "valid catalog: " + compiler.error)
	var loadout := build([tag("pierce"), tag("wave", 3)])
	var data := compiler.compile(loadout, 1, "basic")
	check(data.has("spec"), "stage order accepts pierce before wave in equipment")
	if data.has("spec"):
		check(data.spec.deliveries.size() == 2 and data.spec.deliveries[0].kind == "contact"
			and not data.spec.deliveries[0].has("pierce") and data.spec.deliveries[1].pierce == 1
			and is_equal_approx(data.spec.deliveries[1].range, 42), "preserve basic and apply rank and pierce to wave")
	check(compiler.compile(build([tag("split"), null]), 1, "basic").get("rejection") == "선행", "split requires travel")
	check(compiler.compile(build([tag("ring"), tag("cone")]), 1, "basic").get("rejection") == "기술적 배타",
		"two shapes are exclusive")
	check(compiler.compile(build([tag("channel"), null]), 1, "basic").get("rejection") == "기술적 배타",
		"channel needs a channel action")
	check(compiler.compile(build([tag("missing"), null]), 1, "basic").has("data_error"), "missing tag is a data error")
	check(compiler.compile(build([null]), 1, "basic").has("data_error"), "slot mismatch is a data error")
	check(compiler.compile(build([null, null]), 2, "basic").has("data_error"), "owner mismatch is a data error")
	var invalid := catalog()
	invalid.evolutions.air.next = "air"
	check(not Compiler.new(invalid).error.is_empty(), "self evolution fails at load")
	invalid = catalog().merged({"event_graph": {"first": {"next": "second"}, "second": {"next": "first"}}})
	check(not Compiler.new(invalid).error.is_empty(), "data graph cycle fails at load")
	invalid = catalog()
	invalid.cards.field.delivery.interval = 0
	check(not Compiler.new(invalid).error.is_empty(), "zero period fails load")
	invalid = catalog()
	invalid.cards.cut.delivery.kind = "unimplemented"
	check(not Compiler.new(invalid).error.is_empty(), "missing primitive fails load")
	invalid = catalog()
	invalid.cards.cut.mv = NAN
	check(not Compiler.new(invalid).error.is_empty(), "NaN fails load")
	loadout.artifacts = [{"owner": 1, "instance": "a", "tags": [tag("wave", 5).merged({"action": "basic"})]}]
	data = compiler.compile(loadout, 1, "basic")
	check(data.has("spec") and is_equal_approx(data.spec.deliveries[1].range, 54), "higher artifact rank uses no slot")


func _snapshot_and_cancel() -> void:
	var battle := world([Vector2.ZERO, Vector2(9, 0), Vector2(20, 0)])
	var compiler := Compiler.new(catalog())
	var loadout := build([null, null])
	loadout.cards["0"] = {"card": "cut", "tags": [tag("wave"), null]}
	var aim := {"direction": Vector2.RIGHT}
	check(battle.actions.equip(compiler, 1, loadout).has("ok"), "initial equipment")
	var root := battle.actions.begin(1, "0", aim)
	check(root > 0, "action starts")
	battle.actions.interrupt(1)
	advance(battle, 7)
	check(battle.actors[1].mana == 100 and battle.actors[2].hp == HP, "cancel before commit costs zero")
	root = battle.actions.begin(1, "0", aim)
	loadout.weapon = "bow"
	loadout.cards["0"] = {"card": "cut", "evolution": "air", "tags": [tag("multi", 2), null]}
	check(battle.actions.equip(compiler, 1, loadout).has("ok"), "weapon, card and tag change in windup recompiles")
	check(battle.actions.spec(1, "basic").deliveries[0].kind == "projectile", "the next basic uses the new weapon")
	advance(battle, 6)
	check(battle.actors[1].mana == 95 and battle.actors[2].hp == HP - 10, "old action uses contact at the release tick")
	check(not battle.actions.release(1, root), "repeated release cannot re-emit")
	battle.actions.interrupt(1)
	advance(battle, 4)
	check(battle.actors[2].hp == HP - 20 and battle.actors[1].mana == 95, "released wave survives interruption")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(battle.actions.checkpoint(1)))
	var restored := world([Vector2.ZERO, Vector2(5, 0)])
	check(restored.actions.equip(compiler, 1, saved).has("ok"), "serialized build restores")
	var spec: Dictionary = restored.actions.spec(1, "0")
	check(spec.get("evolution") == "air" and spec.deliveries[0].kind == "wave" and spec.deliveries[0].multi_hit == 3,
		"restore includes evolution and rank")


func _run_repeats(rank: int, seed_value: int) -> Array:
	var battle := world([Vector2.ZERO, Vector2(9, 0), Vector2(20, 0), Vector2(32, 0)])
	battle.core.seed_value = seed_value
	battle.actors[1].stats.merge({"dice": 1, "sides": 4})
	var compiler := Compiler.new(catalog())
	var result := []
	battle.actions.resolved.connect(func(id: Array, _context: Dictionary, hit: Dictionary) -> void: result.append([id, hit.actual]))
	check(battle.actions.equip(compiler, 1, build([tag("multi", rank), tag("burst", rank)], "bow")).has("ok"), "repeat setup")
	battle.actions.begin(1, "basic", {"direction": Vector2.RIGHT})
	advance(battle, 30)
	check(battle.actions.duplicates == 0 and battle.actions.failures == 0, "no duplicate or safety failure")
	return result


func _repeat_and_ids() -> void:
	var first := _run_repeats(1, 971)
	var high := _run_repeats(3, 971)
	check(first.size() == 2 and high.size() == 12, "2 × 1 and 4 × 3 hits")
	check(high == _run_repeats(3, 971), "same seed and inputs repeat every hit and amount")
	var seen := {}
	for row: Array in high:
		seen[row[0]] = true
		check(row[1] >= 11 and row[1] <= 14, "multihit does not divide damage")
	check(seen.size() == 12, "all expected composite hit IDs appear once")


func _travel() -> void:
	var compiler := Compiler.new(catalog())
	var direction := {"direction": Vector2.RIGHT}
	var battle := world([Vector2.ZERO, Vector2(9, 0), Vector2(19, 0), Vector2(29, 0)])
	check(battle.actions.equip(compiler, 1, build([tag("pierce", 3), null], "bow")).has("ok"), "pierce setup")
	battle.actions.begin(1, "basic", direction)
	advance(battle, 8)
	check(battle.actors[2].hp + battle.actors[3].hp + battle.actors[4].hp == 3 * (HP - 10), "pierce gives three full hits")
	battle = world([Vector2.ZERO, Vector2(9, 0), Vector2(-1, 17.32), Vector2(-1, -17.32)])
	check(battle.actions.equip(compiler, 1, build([tag("split", 2), null], "bow")).has("ok"), "split setup")
	var emissions := []
	battle.actions.resolved.connect(func(id: Array, _context: Dictionary, _hit: Dictionary) -> void: emissions.append(id[1]))
	battle.actions.begin(1, "basic", direction)
	advance(battle, 10)
	check(emissions == ["0", "0/split/2/0", "0/split/2/1"], "split travels along two ±120° branches")
	battle = world([Vector2.ZERO, Vector2(8, -8), Vector2(9, 0)])
	check(battle.actions.equip(compiler, 1, build([tag("orbit"), null], "bow")).has("ok"), "orbit setup")
	battle.actions.begin(1, "basic", direction)
	advance(battle, 10)
	check(battle.actors[2].hp == HP - 10 and battle.actors[3].hp == HP, "orbit follows circle of radius eight")
	battle = world([Vector2.ZERO, Vector2(9, 0)])
	check(battle.actions.equip(compiler, 1, build([tag("return"), null], "bow")).has("ok"), "return setup")
	battle.actions.begin(1, "basic", direction)
	advance(battle, 10)
	check(battle.actors[2].hp == HP - 20, "return visits the target on each pass")
	battle = world([Vector2.ZERO, Vector2(9, 0), Vector2(9, 12)])
	check(battle.actions.equip(compiler, 1, build([tag("bounce"), null], "bow")).has("ok"), "bounce setup")
	battle.actions.begin(1, "basic", direction)
	advance(battle, 10)
	check(battle.actors[2].hp == HP - 10 and battle.actors[3].hp == HP - 10, "bounce hits the next distinct target")


func _field_and_ownership() -> void:
	var battle := world([Vector2.ZERO, Vector2(8, 0), Vector2(16, 0)])
	var data := catalog()
	var loadout := build([null, null])
	loadout.cards["0"] = {"card": "field", "tags": [null, null]}
	loadout.artifacts = [{"owner": 1, "instance": "field-power", "bonuses":
		[{"axis": "delivery", "category": "field", "value": 1.0}]}]
	var compiler := Compiler.new(data)
	check(battle.actions.equip(compiler, 1, loadout).has("ok"), "equip a field bonus")
	battle.actors[1].owner_id = 410
	battle.actors[2].hp = 42
	var kills := []
	var identities := []
	battle.actions.resolved.connect(func(id: Array, _event: Dictionary, result: Dictionary) -> void:
		identities.append(id)
		if result.has("kill_credit_id"):
			kills.append(result.kill_credit_id))
	battle.actions.begin(1, "0", {"point": Vector2(8, 0)})
	loadout.artifacts = []
	check(battle.actions.equip(compiler, 1, loadout).has("ok"), "remove field bonus during flight")
	battle.actors[1].owner_id = 420
	advance(battle, 18)
	check(kills == [410] and identities == [[1, "0", 0, 2, 410], [1, "0", 1, 2, 410], [1, "0", 2, 2, 410]],
		"old field retains its amount and kill owner across ticks")
	check(battle.spatial.counts().x == 0 and not battle.actions.has_work(), "field and cast leave the world on expiry")
	advance(battle, 42)
	battle.actions.begin(1, "0", {"point": Vector2(16, 0)})
	advance(battle, 18)
	check(battle.actors[3].hp == HP - 30 and identities.back()[4] == 420,
		"next field uses the new modifiers and owner")
	battle.actions.begin(1, "basic", {"direction": Vector2.RIGHT})
	battle.remove_actor(1)
	advance(battle, 1)
	check(not battle.actions.has_work() and battle.actions.checkpoint(1).is_empty(), "removal cleans equipped state")


func _proc_units() -> void:
	var battle := world([Vector2.ZERO, Vector2(9, 0)])
	var data := catalog()
	data.weapons.sword.rules = [
		{"id": "cast", "when": "hit", "unit": "cast", "target": {"kind": "self"},
			"do": [{"op": "resource", "amount": -7}]},
		{"id": "icd", "when": "hit", "unit": "hit", "icd": 1.0, "target": {"kind": "self"},
			"do": [{"op": "resource", "amount": -3}]},
	]
	var compiler := Compiler.new(data)
	check(battle.actions.equip(compiler, 1, build([tag("multi", 3), null])).has("ok"), "proc unit setup")
	for i in 2:
		battle.actions.begin(1, "basic", {"direction": Vector2.RIGHT})
		advance(battle, 1)
	check(battle.actors[1].mana == 83.0 and battle.actors[2].hp == HP - 80,
		"one cast proc per cast; one hit proc across two casts while ICD is active")
	advance(battle, 60)
	battle.actions.begin(1, "basic", {"direction": Vector2.RIGHT})
	check(battle.actors[1].mana == 73.0, "rule is eligible again after its own ICD")


func _lineage() -> void:
	var battle := world([Vector2.ZERO, Vector2(9, 0)])
	var data := catalog()
	var hit := {"op": "damage", "amount": 5, "attack_type": "Hero"}
	var first := {"id": "a", "when": "hit", "unit": "hit", "do": [hit]}
	var second := {"id": "b", "when": "hit", "unit": "hit", "do": [hit]}
	data.weapons.sword.rules = [first, second]
	check(battle.actions.equip(Compiler.new(data), 1, build([tag("multi"), null])).has("ok"), "runtime cycle setup")
	battle.actions.begin(1, "basic", {"direction": Vector2.RIGHT})
	advance(battle, 30)
	check(battle.actors[2].hp == HP - 60 and battle.actions.failures == 0 and not battle.actions.has_work(),
		"both branches allow A→B and B→A; ancestry blocks repetition")


func _limits() -> void:
	var battle := world([Vector2.ZERO, Vector2(9, 0), Vector2(19, 0), Vector2(29, 0)])
	var data := catalog()
	var loadout := build([tag("burst", 5), tag("pierce", 5)], "bow")
	loadout.artifacts = [{"owner": 1, "instance": "trial-extra", "tags": [tag("multi", 5).merged({"action": "basic"})]}]
	check(battle.actions.equip(Compiler.new(data), 1, loadout).has("ok"), "large trial build")
	battle.actions.begin(1, "basic", {"direction": Vector2.RIGHT})
	advance(battle, 40)
	check(battle.actions.failures == 0 and battle.actions.deferred_frames == 0
		and battle.actors[2].hp == HP - 300 and battle.actors[4].hp == HP - 300, "5 × 6 × 3 fits normal limits")
	battle = world([Vector2.ZERO, Vector2(9, 0)])
	check(battle.actions.equip(Compiler.new(data), 1, build([tag("multi", 5), null])).has("ok"), "defer setup")
	battle.actions.limits.operations = 2
	battle.actions.begin(1, "basic", {"direction": Vector2.RIGHT})
	check(battle.actors[2].hp > HP - 60, "work budget defers pending hits")
	advance(battle, 10)
	check(battle.actions.deferred_frames > 0 and battle.actors[2].hp == HP - 60 and battle.actions.failures == 0,
		"deferred hits are retained")
	battle = world([Vector2.ZERO, Vector2(9, 0)])
	check(battle.actions.equip(Compiler.new(data), 1, build([tag("burst", 5), null], "bow")).has("ok"), "overflow setup")
	battle.actions.limits.children = 1
	battle.actions.begin(1, "basic", {"direction": Vector2.RIGHT})
	advance(battle, 20)
	check(battle.actions.failures == 1 and battle.actors[2].hp == HP - 10, "safety stops new emissions, existing finishes")


func _load_validation_and_contracts() -> void:
	var data := catalog()
	data.cards.cut.resources = {"mana": 5, "charges": 2, "recharge": 12}
	data.cards.cut.marks = {"blade_mark": {"max_stacks": 3, "duration": 4, "refresh": "refresh"}}
	data.cards.cut.rules = [{"id": "transformation", "when": "action_release", "unit": "cast",
		"target": {"kind": "self"}, "do": [{"op": "transform", "seconds": 1}]}]
	data.cards.cut.special = [{"kind": "transform", "rule": "transformation"}]
	data.cards.channel_test = basic({"kind": "field", "radius": 2, "duration": 1, "interval": 0.2},
		"channel").merged({"cooldown": 2, "channel": {"interval": 0.2, "ticks": 5}, "resources": {"tick_mana": 1}})
	data.fallback.channel = {"capabilities": []}
	var loadout := build([null, null])
	loadout.cards["0"] = {"card": "cut", "tags": [null, null]}
	loadout.cards["1"] = {"card": "channel_test", "tags": [null, null]}
	var compiler := Compiler.new(data)
	var result := compiler.prepare(loadout, 1)
	check(result.has("specs"), "contract definitions pass load checks: " + str(result.get("data_error")))
	if result.has("specs"):
		var spec: Dictionary = result.specs["0"]
		check(spec.cost == 5 and spec.charges == 2 and spec.resources.recharge == 12
			and spec.marks.blade_mark.max_stacks == 3 and spec.marks.blade_mark.owner_id == 1
			and spec.special[0].rule == "transformation",
			"resource, mark and special contract keys reach the detached spec")
		check(result.specs["1"].channel.ticks == 5 and result.specs["1"].resources.tick_mana == 1,
			"channel cadence and tick cost survive compilation")
	var invalid_catalogs: Array[Dictionary] = []
	var bad := data.duplicate(true)
	bad.cards.cut.mv_ref = "unknown"
	invalid_catalogs.append(bad)
	bad = data.duplicate(true)
	bad.cards.channel_test.delivery.duration = -1
	invalid_catalogs.append(bad)
	bad = data.duplicate(true)
	bad.event_graph = {"root": {"next": "unknown"}}
	invalid_catalogs.append(bad)
	bad = data.duplicate(true)
	bad.cards.cut.special[0].rule = "unknown"
	invalid_catalogs.append(bad)
	bad = data.duplicate(true)
	bad.cards.cut.rules[0]["do"][0].op = "unknown"
	invalid_catalogs.append(bad)
	bad = data.duplicate(true)
	bad.cards.channel_test.channel.interval = 0
	invalid_catalogs.append(bad)
	bad = data.duplicate(true)
	bad.cards.cut.resources.charges = 1.5
	invalid_catalogs.append(bad)
	bad = data.duplicate(true)
	bad.cards.cut.marks.blade_mark.max_stacks = 0
	invalid_catalogs.append(bad)
	for i in invalid_catalogs.size():
		var invalid := Compiler.new(invalid_catalogs[i])
		result = invalid.prepare(loadout, 1)
		check(not invalid.error.is_empty() and result.has("data_error") and not result.has("rejection"),
			"bad definition %d fails during data load" % i)
	loadout.basic_tags = [tag("split"), null]
	result = compiler.prepare(loadout, 1)
	check(result.has("rejection") and not result.has("data_error"), "valid but incompatible build is a player rejection")
	loadout.cards["1"].tags = [tag("missing"), null]
	result = compiler.prepare(loadout, 1)
	check(result.has("data_error") and not result.has("rejection"), "later bad reference takes precedence over basic rejection")
	loadout.cards.erase("1")
	loadout.artifacts = [{"owner": 99, "instance": "invalid"}]
	result = compiler.prepare(loadout, 1)
	check(result.get("data_error", "").contains("아티팩트") and not result.has("message"), "foreign artifact is only a data error")


func _state_and_unit_credit() -> void:
	var battle := world([Vector2.ZERO, Vector2(6, 0), Vector2(7, 0), Vector2(8, 0)])
	var data := catalog()
	var loadout := build([null, null])
	loadout.cards["0"] = {"card": "field", "tags": [null, null]}
	var status := {"op": "status", "group": "trial_mark", "stat": "attack_base", "value": 2, "seconds": 0.2}
	var summon := {"op": "summon", "unit_id": "trial_pet", "seconds": 0.2, "count": 1,
		"cap": 1, "follow_distance": 0, "unit": {"max_hp": 100, "attack_base": 10}}
	var image := {"op": "illusion", "seconds": 0.2, "count": 1, "dealt": 0.5, "taken": 1}
	var form := {"op": "transform", "seconds": 0.2, "form_id": "trial_form"}
	data.cards.field.rules = [{"id": "trial_units", "when": "action_release", "unit": "cast",
		"target": {"kind": "self"}, "do": [summon, form, status]},
		{"id": "trial_clone", "when": "action_release", "unit": "cast",
			"target": {"kind": "self"}, "do": [image]}]
	loadout.artifacts = [{"owner": 1, "instance": "trial_status", "rules": [
		{"id": "buff", "when": "action_release", "unit": "cast", "target": {"kind": "self"},
			"do": [status.merged({"group": "trial_artifact", "seconds": 10}, true)]}]}]
	var compiler := Compiler.new(data)
	check(battle.actions.equip(compiler, 1, loadout).has("ok"), "state cleanup fixture compiles")
	battle.actions.begin(1, "0", {"point": Vector2(80, 0)})
	check(battle.actor_view(1).get("form_id") == "trial_form" and battle.lifecycle.temporary.size() == 2
		and battle.actor_view(1).buffs.has("trial_mark") and battle.actor_view(1).buffs.has("trial_artifact"),
		"form, mark, summon, clone and artifact effect exist at release")
	loadout.artifacts = []
	check(battle.actions.equip(compiler, 1, loadout).has("ok") and not battle.actor_view(1).buffs.has("trial_artifact"),
		"unequipping removes the old instance's buff immediately")
	battle.add_actor(71, {"team": 1, "owner_id": 1, "position": Vector2.ZERO, "hp": 100, "stats": {}})
	var sources := [71] + battle.lifecycle.temporary.keys()
	check(sources.size() == 3, "companion, summon and clone participate in the credit test")
	for i in sources.size():
		var target := i + 2
		battle.actors[target].hp = 1.0
		var hit := battle.strike({"source_id": sources[i], "target_id": target, "amount": 1000, "attack_type": "Hero"})
		check(hit.actual == 1 and hit.get("kill_credit_id") == 1, "source %s damage and kill credit the owner" % sources[i])
	advance(battle, 24)
	check(battle.lifecycle.temporary.is_empty() and battle.lifecycle.forms.is_empty() and battle.buffs.is_empty()
		and battle.spatial.counts().x == 0 and not battle.actions.has_work(), "form, units, buffs, mark and field expire cleanly")
	battle.remove_actor(1)
	check(battle.actions.checkpoint(1).is_empty(), "old build cannot survive run owner removal")


func _max_normal_loadout() -> void:
	var profile := Compiler.trial_profile()
	var rank := int(profile.rank.max)
	var compiler := Compiler.new(profile.trial_catalog)
	var points := [Vector2.ZERO]
	for pos in [0.8, 1.4, 2.1, 2.8, 3.5, 4.2, 4.9, 5.6, 6.3, 7.0]:
		points.append(Vector2(pos, 0))
		points.append(Vector2(pos, 0.26))
		points.append(Vector2(pos, -0.26))
	var battle := world(points)
	battle.actors[1].stats.speed_add = float(profile.motion.max_rate) - 1
	var loadout := build([tag("wave", rank), tag("burst", rank)])
	for i in int(profile.slots.skill):
		var card: String = ["moon_arc", "blade_storm", "whirlwind", "cleaving_fang"][i]
		loadout.cards[str(i)] = {"card": card, "tags": [tag("multihit", rank), tag("burst", rank)]}
	loadout.artifacts = []
	for i in int(profile.slots.artifact):
		var base: String = ["multihit", "pierce", "split", "pierce", "split", "wave"][i]
		var action: String = ["basic", "basic", "basic", "direction", "direction", "direction"][i]
		loadout.artifacts.append({"owner": 1, "instance": "trial-%d" % i,
			"tags": [tag(base, rank).merged({"action": action})]})
	check(battle.actions.equip(compiler, 1, loadout).has("ok"), "all normal slots occupied at the maximum profile rank")
	var limits_hit := []
	var ids := {}
	var resolved_count := [0]
	battle.actions.safety_failed.connect(func(root_id: int, limit: String) -> void:
		limits_hit.append([root_id, limit]))
	battle.actions.resolved.connect(func(id: Array, _cause: Dictionary, _hit: Dictionary) -> void:
		ids[id] = true
		resolved_count[0] += 1)
	var peak := 0
	# Ceiling-speed sword cadence plus every skill during overlapping projectile lifetimes.
	for tick in 150:
		if tick in [1, 17, 33, 49]:
			check(battle.actions.begin(1, str((tick - 1) / 16), {"direction": Vector2.RIGHT, "target": 2}) > 0,
				"max loadout skill releases from slot %s" % ((tick - 1) / 16))
		elif tick % 7 == 0:
			battle.actions.begin(1, "basic", {"direction": Vector2.RIGHT, "target": 2})
		advance(battle, 1)
		peak = maxi(peak, battle.spatial.counts().x)
	advance(battle, 240)
	check(resolved_count[0] >= 300 and ids.size() == resolved_count[0] and battle.actions.duplicates == 0,
		"max loadout actually fires and each hit has a unique ID")
	check(limits_hit.is_empty() and battle.actions.failures == 0 and battle.actions.deferred_frames == 0
		and peak > 1 and peak < int(profile.limits.active) and not battle.actions.has_work(),
		"max normal loadout drains without any safety stop or deferred frame")
	print("MB-C14 MAX profile=%s rank=%d artifact_slots=%d targets=%d hits=%d unique=%d peak_active=%d failures=%d deferred=%d" %
		[profile.version, rank, profile.slots.artifact, points.size() - 1, resolved_count[0], ids.size(), peak,
			battle.actions.failures, battle.actions.deferred_frames])

extends SceneTree

const Runner := preload("res://mb/effect_runner.gd")
const HP := 10000.0
var checks := 0
var failures := 0


func _initialize() -> void:
	_disable()
	_slow_and_fear()
	_protections()
	_invisibility()
	_displacements()
	_blink_and_dash()
	_leap()
	print("MB-C05 control and movement: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func world(positions: Array) -> Runner:
	var battle := Runner.new()
	for i: int in positions.size():
		battle.add_actor(i + 1, {"team": 1 if i == 0 else 2, "position": positions[i],
			"hp": HP, "mana": 1000.0, "stats": {"max_hp": HP, "max_mana": 1000, "move_speed": 300}})
	return battle


func advance(battle: Runner, ticks: int) -> void:
	for i: int in ticks:
		battle.core.tick += 1
		battle.update()


func grant(battle: Runner, owner: int, ability: String, op: Dictionary, cast: Dictionary = {},
		target: Dictionary = {}, when := "cast_success") -> int:
	return battle.grant(owner, {"version": 1, "ability": ability, "levels": {"1": {}}, "cast": cast,
		"effects": [{"when": when, "id": "apply", "target": target, "do": [op]}]})


func target(radius: int) -> Dictionary:
	return {"target": {"kind": "event.target", "team": "enemy", "radius": radius}}


func hit(battle: Runner, source: int, enemy: int, basic := false) -> float:
	return battle.strike({"source_id": source, "target_id": enemy, "amount": 100.0, "basic": basic,
		"attack_type": "Normal" if basic else "Spells", "damage_type": "normal" if basic else "magic"}).actual


func _disable() -> void:
	var battle := world([Vector2.ZERO, Vector2(200, 0), Vector2(300, 0), Vector2(400, 0)])
	battle.actors[2].hero = true
	battle.actors[3].boss = true
	# A0EW/AHtb: 2 s on units, 1 s on heroes. A boss uses its actual unit flags.
	var storm := {"op": "stun", "group": "AHtb", "seconds": 2, "hero_seconds": 1}
	var start := target(800)
	start.merge({"cost": 50, "cooldown": 8})
	check(battle.cast(grant(battle, 1, "A0EW", storm, start), 2), "A0EW stuns a hero")
	check(battle.cast(grant(battle, 1, "A0EW", storm, start), 3), "A0EW stuns a susceptible boss")
	var action := {"op": "resource", "amount": 1}
	var self_target := {"kind": "self"}
	var channel := grant(battle, 4, "test/channel", action, {"windup": 2}, self_target)
	check(battle.cast(channel), "windup starts before a stun")
	check(battle.cast(grant(battle, 1, "A0EW", storm, start), 4) and battle.grants[channel].pending.is_empty(),
		"stun interrupts windup")
	advance(battle, 59)
	check(not battle.walk_actor(2, Vector2.RIGHT) and hit(battle, 2, 1, true) == 0,
		"stun stops movement and basic attacks")
	advance(battle, 1)
	check(not battle.stunned(2) and battle.stunned(3), "hero recovers at 1 s, susceptible boss waits")
	advance(battle, 60)
	check(not battle.stunned(3) and battle.walk_actor(3, Vector2.RIGHT), "unit recovers at 2 s")

	# A0V1/AEer: 3 s on units and 1.7 s on heroes, root also prevents attacking.
	var root := grant(battle, 1, "A0V1", {"op": "root", "group": "AEer", "seconds": 3,
		"hero_seconds": 1.7, "block_attack": true}, target(800))
	var spell := grant(battle, 2, "test/action", action, {}, self_target)
	check(battle.cast(root, 2) and not battle.walk_actor(2, Vector2.RIGHT)
		and hit(battle, 2, 1, true) == 0 and battle.cast(spell), "A0V1 roots without silencing")
	advance(battle, 101)
	check(battle.has_status(2, "root"), "hero root is still active just before 1.7 s")
	advance(battle, 1)
	check(not battle.has_status(2, "root"), "hero root expires at 1.7 s")

	# ACsi/ANsi: 3.5 s, area 400. Verify spell suppression and that walking remains available.
	var silence := grant(battle, 1, "ACsi", {"op": "silence", "group": "ANsi", "seconds": 3.5},
		{"target": {"kind": "point"}, "range": 700, "cost": 400, "cooldown": 25},
		{"kind": "point", "team": "enemy", "radius": 400})
	check(battle.cast(silence, 0, {"point": Vector2(200, 0)}) and not battle.cast(spell)
		and battle.walk_actor(2, Vector2.RIGHT), "ACsi silences the area")
	advance(battle, 210)
	check(battle.cast(spell), "silenced actor can cast again after 3.5 s")


func _slow_and_fear() -> void:
	var battle := world([Vector2.ZERO, Vector2(200, 0), Vector2(500, 0)])
	# Aslo SLK: DataA is movement reduction, DataB is attack speed reduction.
	var slow := {"op": "slow", "group": "Aslo", "seconds": 5, "amount": 1.0, "attack_slow": 0.6}
	var slot := grant(battle, 1, "A0LL", slow, target(1500))
	check(battle.cast(slot, 2) and battle.actor_view(2).move_factor == 0.0, "A0LL fully reduces walking speed")
	check(not battle.walk_actor(2, Vector2(100, 0))
		and battle.actors[2].position.is_equal_approx(Vector2(200, 0)), "zero movement factor rejects walking")
	check(is_equal_approx(battle.actor_view(2).attack_speed_add, -0.6), "A0LL reduces attack speed by 0.6")
	advance(battle, 180)
	check(battle.cast(slot, 2), "reapplying Aslo refreshes")
	advance(battle, 120)
	check(battle.has_status(2, "slow") and battle.actor_view(2).move_factor == 0.0
		and is_equal_approx(battle.actor_view(2).attack_speed_add, -0.6), "reapplication refreshes without stacking")
	advance(battle, 180)
	check(not battle.has_status(2, "slow") and battle.actor_view(2).move_factor == 1.0, "refreshed slow expires")

	# A03S (named Extreme Fear) is an Aasl slow aura, without a forced movement order.
	var dread := grant(battle, 1, "A03S", {"op": "slow", "group": "Aasl", "seconds": 0.3,
		"amount": 10, "attack_slow": 2, "aura": true}, {}, {"kind": "radius", "team": "enemy", "radius": 400}, "periodic")
	battle.notify("periodic", 1, 1)
	check(dread != 0 and battle.has_status(2, "slow") and not battle.has_status(2, "fear")
		and not battle.has_status(3, "slow"), "A03S is a slow aura within 400")
	battle.revoke(dread)
	# Separate runner primitive for true fear, without claiming an original forced-flee ability.
	var fear := grant(battle, 1, "test/forced_fear", {"op": "fear", "group": "fear", "seconds": 0.5}, target(300))
	check(battle.cast(fear, 2) and not battle.walk_actor(2, Vector2.LEFT) and hit(battle, 2, 1, true) == 0,
		"fear rejects voluntary movement and basic attacks")
	var fear_origin: Vector2 = battle.actors[2].position
	advance(battle, 6)
	check(battle.actors[2].position.is_equal_approx(fear_origin + Vector2(30, 0)), "fear walks away from the source")
	advance(battle, 24)
	check(not battle.has_status(2, "fear") and battle.walk_actor(2, Vector2.LEFT), "fear expires on time")


func _protections() -> void:
	var battle := world([Vector2.ZERO, Vector2(200, 0), Vector2(300, 0)])
	var guard := grant(battle, 2, "A04M", {"op": "invulnerable", "group": "AIvu", "seconds": 12},
		{"cooldown": 70}, {"kind": "self"})
	check(battle.cast(guard) and hit(battle, 1, 2) == 0 and hit(battle, 1, 2, true) == 0, "A04M rejects both damage classes")
	advance(battle, 719)
	check(battle.has_status(2, "invulnerable"), "A04M stays active for 12 s")
	advance(battle, 1)
	check(hit(battle, 1, 2) == 100 and not battle.cast(guard), "A04M expires and remains on cooldown")

	# n04X carries Amim natively. Explicit actor data provides this passive, including for bosses.
	battle.actors[3].boss = true
	battle.actors[3].magic_immune = true
	var stun := {"op": "stun", "group": "AHtb", "seconds": 2}
	check(battle.cast(grant(battle, 1, "A0EW", stun, target(800)), 3) and not battle.stunned(3)
		and hit(battle, 1, 3) == 0 and hit(battle, 1, 3, true) == 100, "Amim blocks hostile magic only")
	var shield := grant(battle, 2, "test/temporary_magic_immunity", {"op": "magic_immune", "group": "Amim", "seconds": 2}, {}, {"kind": "self"})
	check(battle.cast(shield) and hit(battle, 1, 2) == 0, "magic immunity can also be represented as a buff")
	stun.protection = "physical"
	check(battle.cast(grant(battle, 1, "test/physical_stun", stun, target(800)), 3) and battle.stunned(3),
		"ability-specific physical control bypasses magic immunity")
	advance(battle, 120)
	check(hit(battle, 1, 2) == 100, "the temporary magic immunity expires independently")


func _invisibility() -> void:
	var battle := world([Vector2.ZERO, Vector2(200, 0)])
	var hide := grant(battle, 2, "Aivs", {"op": "invisible", "group": "Aivs", "seconds": 30,
		"break_on_attack": true, "break_on_cast": true}, {"cost": 50, "cooldown": 10}, {"kind": "self"})
	var spell := grant(battle, 1, "test/aimed", {"op": "damage", "amount": 100}, target(500))
	check(battle.cast(hide) and battle.walk_actor(2, Vector2.RIGHT) and not battle.visible_to(1, 2),
		"Aivs grants invisibility while walking")
	check(hit(battle, 1, 2, true) == 0 and not battle.cast(spell, 2) and hit(battle, 1, 2) == 100,
		"invisibility blocks normal targeting but leaves area damage possible")
	battle.actors[1].detect_invisible = true
	check(battle.visible_to(1, 2) and battle.cast(spell, 2), "detection permits targeting")
	check(hit(battle, 2, 1, true) == 100 and not battle.has_status(2, "invisible"), "attacking breaks Aivs")
	advance(battle, 600)
	check(battle.cast(hide), "Aivs can be applied again after cooldown")
	var action := grant(battle, 2, "test/action", {"op": "resource", "amount": 1}, {}, {"kind": "self"})
	check(battle.cast(action) and not battle.has_status(2, "invisible"), "casting breaks Aivs")
	advance(battle, 600)
	check(battle.cast(hide), "Aivs can run for its full duration")
	advance(battle, 1799)
	check(battle.has_status(2, "invisible"), "Aivs stays active just before 30 seconds")
	advance(battle, 1)
	check(not battle.has_status(2, "invisible"), "Aivs expires after 30 seconds")


func _displacements() -> void:
	var battle := world([Vector2.ZERO, Vector2(200, 0)])
	battle.actors[2].magic_immune = true
	# A0TG scripted displacement: 20 units each 0.03 s, ~660 in one second.
	var push := grant(battle, 1, "A0TG", {"op": "knockback", "seconds": 1, "distance": 660,
		"interval": 0.03, "protection": "ignore"}, {}, {"kind": "radius", "team": "enemy", "radius": 1000})
	check(battle.cast(push) and not battle.walk_actor(2, Vector2.LEFT), "A0TG starts scripted motion despite Amim")
	advance(battle, 1)
	check(battle.actors[2].position == Vector2(200, 0), "A0TG waits for the first timer step")
	advance(battle, 1)
	check(battle.actors[2].position == Vector2(220, 0), "A0TG pushes 20 in the first step")
	advance(battle, 58)
	check(battle.actors[2].position == Vector2(860, 0) and battle.walk_actor(2, Vector2.LEFT), "A0TG ends after 1 s")

	# A0XT pulls 200 on each 0.05 s pulse even if this crosses the center, until within 50.
	battle.move_actor(2, Vector2(220, 0))
	var pull := grant(battle, 1, "A0XT", {"op": "pull", "seconds": 0, "distance": 200, "stop_range": 50,
		"overshoot": true, "protection": "ignore"}, {}, {"kind": "point", "team": "enemy", "radius": 512}, "periodic")
	check(pull != 0, "A0XT periodic displacement is accepted")
	battle.notify("periodic", 1, 1, {"point": Vector2(100, 0)})
	check(battle.actors[2].position == Vector2(20, 0), "A0XT can cross the center by moving exactly 200")
	advance(battle, 3)
	battle.notify("periodic", 1, 1, {"point": Vector2(40, 0)})
	check(battle.actors[2].position == Vector2(20, 0), "A0XT does not move targets within 50")


func _blink_and_dash() -> void:
	var battle := world([Vector2.ZERO, Vector2(300, 0)])
	# A0JM/AEbl: movement capped at 1200 and aimed homing shots are disjointed.
	var bolt := {"op": "damage", "amount": 100, "delivery": {"kind": "homing",
		"speed": 100, "range": 800, "radius": 6}}
	check(battle.cast(grant(battle, 2, "A0EW", bolt, target(800)), 1)
		and battle.spatial.counts().x == 1, "incoming homing projectile exists before Blink")
	var blink := grant(battle, 1, "A0JM", {"op": "blink", "distance": 1200, "disjoint": true},
		{"target": {"kind": "point"}, "range": 99999, "cost": 50, "cooldown": 4}, {"kind": "self"})
	check(battle.cast(blink, 0, {"point": Vector2(1700, 0)}) and battle.actors[1].position == Vector2(1200, 0), "A0JM caps distance")
	advance(battle, 1)
	check(battle.spatial.counts().x == 0 and battle.actors[1].hp == HP, "A0JM disjoints the incoming projectile")

	# A0LK: 50 units per 0.05 s, tracks a moving unit, stops at contact distance.
	battle.move_actor(1, Vector2.ZERO)
	var block := func(_id: int, from: Vector2, to: Vector2, ignore_pathing: bool) -> Vector2:
		return to if ignore_pathing and to.x <= 300.0 else from
	battle.motion_filter = block
	check(not battle.walk_actor(1, Vector2(50, 0)), "walking respects the map pathing filter")
	var dash := grant(battle, 1, "A0LK", {"op": "dash", "speed": 1000, "interval": 0.05, "stop_range": 100,
		"track_target": true, "ignore_collision": true}, target(1500), {"kind": "self"})
	check(battle.cast(dash, 2), "A0LK accepts a moving unit as an aim for a self effect")
	advance(battle, 2)
	check(battle.actors[1].position == Vector2.ZERO, "A0LK waits for its first step")
	advance(battle, 1)
	check(battle.actors[1].position == Vector2(50, 0), "A0LK advances 50 despite normal pathing")
	battle.move_actor(2, Vector2(400, 0))
	advance(battle, 15)
	check(battle.actors[1].position == Vector2(300, 0) and not battle.motion.active(1),
		"A0LK pursues the live position and stops 100 away")
	battle.move_actor(2, Vector2(500, 0))
	check(battle.cast(dash, 2), "A0LK can start a new dash at the map edge")
	advance(battle, 3)
	check(battle.actors[1].position == Vector2(300, 0) and not battle.motion.active(1),
		"A0LK cannot bypass the world boundary")


func _leap() -> void:
	var battle := world([Vector2.ZERO, Vector2(200, 0)])
	# A0SB scripted flight: rise at 100/s to 450, descend at 500/s after 20 seconds.
	var leap := grant(battle, 1, "A0SB", {"op": "leap", "seconds": 20.9, "height": 450, "rise": 4.5, "hold": 15.5},
		{}, {"kind": "self"})
	check(battle.cast(leap), "A0SB begins a stationary leap")
	advance(battle, 120)
	check(is_equal_approx(battle.actor_view(1).height, 200) and battle.actors[1].position == Vector2.ZERO,
		"A0SB rises at 100 per second with no ground displacement")
	advance(battle, 1080)
	check(is_equal_approx(battle.actor_view(1).height, 450), "A0SB holds at height 450 to 20 s")
	advance(battle, 27)
	check(is_equal_approx(battle.actor_view(1).height, 225), "A0SB descends at 500 per second")
	advance(battle, 27)
	check(battle.actor_view(1).height == 0 and battle.walk_actor(1, Vector2.RIGHT), "A0SB lands and releases movement")

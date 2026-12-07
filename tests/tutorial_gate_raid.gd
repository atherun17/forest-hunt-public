extends SceneTree

const Raid := preload("res://prologue/gate_raid.gd")
const Runner := preload("res://mb/effect_runner.gd")
const Compiler := preload("res://mb/action_spec.gd")
const Slice := preload("res://mb/mb_c17_loadout.gd")

var checks := 0
var failures := 0
var signals := {"spawn": 0, "defeat": 0, "complete": 0, "wave": []}


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func _initialize() -> void:
	var battle := Runner.new()
	battle.add_actor(1, {"team": 1, "hero": true, "position": Vector2.ZERO,
		"hp": 100.0, "mana": 100.0, "stats": {"max_hp": 100.0, "max_mana": 100.0,
		"attack_base": 10.0, "dice": 0, "sides": 0}})
	var compiler := Compiler.new(Slice.catalog(Compiler.trial_profile().trial_catalog))
	var build := Slice.build({"weapon": "sword", "basic_tags": [null, null],
		"cards": [["crosscut", "wide", null]], "artifacts": []}, 1)
	var raid := Raid.new()
	var fit := func(at: Vector2, _radius: float) -> Vector2: return at
	check(battle.actions.equip(compiler, 1, build).get("ok", false), "existing card equips")
	check(not raid.start(battle, 1, Vector2(0, 3), fit), "no boss artifact: do not start")
	# Existing data fixture, not a decision about which reward the boss grants.
	build.artifacts.append(Slice.artifact("wind_sheath", 1))
	check(battle.actions.equip(compiler, 1, build).get("ok", false), "existing artifact equips")
	raid.spawned.connect(func(_id: int, _at: Vector2): signals.spawn += 1)
	raid.defeated.connect(func(_id: int): signals.defeat += 1)
	raid.wave_started.connect(func(n: int): signals.wave.append(n))
	raid.completed.connect(func(): signals.complete += 1)
	check(raid.start(battle, 1, Vector2(0, 3), fit), "starts with shared equipped loadout")
	check(not raid.start(battle, 1, Vector2.ZERO, fit), "duplicate start rejected")
	check(raid.alive.size() == 2 and signals.wave == [1], "first wave only")
	raid.step(60.0)
	check(raid.phase == Raid.Phase.FIGHT and signals.complete == 0, "time alone cannot clear")
	if raid.alive.size() != 2:
		quit(1)
		return
	var target := raid.alive[0]
	var at: Vector2 = battle.actors[target].position
	battle.move_actor(1, at - Vector2(1.2, 0))
	var hp: float = battle.actors[target].hp
	check(battle.actions.begin(1, "0", {"direction": Vector2.RIGHT, "point": at}) > 0, "real selected card starts")
	advance(battle, raid, 60)
	check(not battle.actors.has(target) or battle.actors[target].hp < hp, "real card damages raid actor")
	kill_remaining(battle, raid)
	check(raid.phase == Raid.Phase.REST and signals.complete == 0, "first wave not final")
	battle.move_actor(1, Vector2.ZERO)
	raid.step(Raid.REST_SECONDS + 0.1)
	check(raid.phase == Raid.Phase.FIGHT and signals.wave == [1, 2] and raid.alive.size() == 2, "second wave only after kills")
	if raid.alive.is_empty():
		quit(1)
		return
	var next := raid.alive[0]
	at = battle.actors[next].position
	# wind_sheath adds a wave to the basic attack; outside contact reach.
	battle.move_actor(1, at - Vector2(3.0, 0))
	hp = battle.actors[next].hp
	check(battle.actions.begin(1, "basic", {"direction": Vector2.RIGHT}) > 0, "real artifact-tagged basic starts")
	advance(battle, raid, 90)
	check(not battle.actors.has(next) or battle.actors[next].hp < hp, "artifact wave reaches beyond basic contact")
	kill_remaining(battle, raid)
	check(raid.phase == Raid.Phase.CLEAR and signals.complete == 1 and signals.spawn == 4 and signals.defeat == 4, "all four real deaths clear once")
	raid.step(60.0)
	check(signals.complete == 1, "clear idempotent")
	check(battle.actions.checkpoint(1) == build, "same card and artifact kept")
	raid.cancel()
	battle.move_actor(1, Vector2.ZERO)
	check(raid.start(battle, 1, Vector2(0, 3), fit), "retry starts")
	battle.remove_actor(raid.alive[0])
	raid.step(0.1)
	check(raid.phase == Raid.Phase.BLOCKED and signals.complete == 1, "external deletion is not a kill")
	check(not raid.retry_spawn(), "external deletion must not respawn")
	raid.cancel()
	check(battle.actors.keys() == [1], "cleanup leaves shared hero intact")
	check(not raid.start(battle, 1, Vector2.ZERO, func(_p: Vector2, _r: float) -> Vector2: return Vector2.ZERO),
		"invalid spawn rejected")
	check(battle.actors.keys() == [1], "unsafe spawn leaves no partial wave")
	raid.cancel()
	# A living companion occupying a proposed spawn must not be overlapped.
	battle.add_actor(2, {"team": 1, "position": Vector2(1.8, 1.85), "hp": 50.0})
	check(not raid.start(battle, 1, Vector2(0, 3), fit), "occupied companion position rejected")
	check(raid.alive.is_empty() and battle.actors.size() == 2, "no partial wave on occupied spawn")
	battle.move_actor(2, Vector2(10, 10))
	check(raid.retry_spawn() and raid.wave == 0 and raid.alive.size() == 2, "same first wave retries after companion moves")
	check(not raid.retry_spawn(), "retry cannot duplicate live wave")
	kill_remaining(battle, raid)
	battle.move_actor(2, Vector2(1.8, 4.15))
	raid.step(Raid.REST_SECONDS + 0.1)
	check(raid.phase == Raid.Phase.BLOCKED and raid.wave == 1 and raid.alive.is_empty(), "second wave placement blocked without partial spawn")
	battle.move_actor(2, Vector2(10, 10))
	check(raid.retry_spawn() and raid.wave == 1 and raid.alive.size() == 2, "retry remains second wave")
	kill_remaining(battle, raid)
	check(raid.phase == Raid.Phase.CLEAR and signals.complete == 2, "retried wave clears only after kills")
	raid.cancel()
	check(battle.actors.size() == 2 and battle.actors.has(2), "cancel preserves companion")
	print("TUT-PLAY-5 gate raid: %d/%d checks" % [checks - failures, checks])
	quit(1 if failures else 0)


func advance(battle: Runner, raid: Raid, ticks: int) -> void:
	for i: int in ticks:
		battle.core.tick += 1
		battle.update()
		# Keep inter-wave delay under explicit control in this test.
		raid.step(0.0)


func kill_remaining(battle: Runner, raid: Raid) -> void:
	for id: int in raid.alive.duplicate():
		for hit: int in 20:
			if not battle.actors.has(id) or battle.actors[id].hp <= 0:
				break
			battle.basic_attack(1, id)
		raid.step(0.0)
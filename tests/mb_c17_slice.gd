extends SceneTree

const Game := preload("res://game.gd")
const Slice := preload("res://mb/mb_c17_loadout.gd")
const Title := preload("res://title_build.gd")
const Checkpoint := preload("res://expedition_checkpoint.gd")
const Scratch := preload("test_scratch.gd")
const Measurement := preload("../qa/MB-C17/measurement_adapter.gd")
const Hunt := preload("../tools/combat/diversity/hunt.gd")
const TICK := 1.0 / 60.0
const START := Vector3(22, 0, 9)
const FORWARD := {"direction": Vector2.DOWN}
const HP := 50_000.0

var failures := 0
var game: Game
var hits: Array[Dictionary] = []
var releases: Array[Dictionary] = []
var stops: Array[String] = []


func _initialize() -> void:
	run.call_deferred()


func check(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL ", description)


func run() -> void:
	var scratch := Scratch.create("sl04-borg-set")
	Game.launch_next_run = true
	game = preload("res://main.tscn").instantiate()
	game.profile = Game.Profile.new(scratch.path_join("profile.json"))
	game.audio.playback_enabled = false
	root.add_child(game)
	game.form_ui._pick_weapon("sword")
	game.set_physics_process(false)
	game.hud.focus_pause_ready = false
	game.profile.set_auto_blade(false)
	await process_frame
	var host = game.form_controls
	check(host.runner.actions.has_spec(host.HERO, "0"), "fresh run equips the SL-04 card")
	check(not host.load_slice_preset("A_wave_storm") and not host.debug_acquire("weapon", "staff"),
		"preset and supply shortcuts stay behind the arena setting")
	check(host.slice_inventory == ["sword", "crosscut"], "first run starts with the sword and crosscut")
	host.earn_xp(host.progression.needed(1))
	check(host.pending_offers.size() == 3 and host.pending_offers[0].fit, "level-up has three choices with a fitted tag")
	var first: String = host.pending_offers[0].id
	host.take_offer(first)
	check(first in host.slice_inventory, "selected reward enters the usable inventory")
	host.queue_camp_offer(0)
	host.queue_camp_offer(0)
	host.step(TICK)
	check(host.offer_kind == "camp" and host.pending_offers.size() == 3 and host.camp_offers.is_empty(),
		"one camp chest per site")
	for i in range(1, host.pending_offers.size()):
		check(host.pending_offers[i].id in Slice.supply("artifact"), "camp offers only artifacts")

	ProjectSettings.set_setting(Title.ARENA_SETTING, true)
	for preset: String in Slice.DATA.data.presets:
		check(host.load_slice_preset(preset), "compile preset " + preset)
	check(host.action_compiler.profile.slots.artifact == 4, "artifact capacity is four")
	check(host.runner.actions.spec(host.HERO, "0").evolution == "storm_circle", "storm field evolves")
	check(host.change_slice_artifact("", 0), "remove the field evolution artifact")
	check(host.runner.actions.spec(host.HERO, "0").evolution.is_empty(), "the next field cast reverts")
	check(host.load_slice_preset("A_wave_storm"), "load crosscut")
	var wave: Dictionary = host.runner.actions.spec(host.HERO, "0").deliveries[1]
	check(wave.return == 1.0 and is_equal_approx(wave.radius, 0.76), "crescent uses doubled width and returns")
	check(host.load_slice_preset("C_counter_guard"), "load counter")
	check(host.runner.actions.spec(host.HERO, "0").counter_flash, "blocking card evolves without a tag")
	game.hero.position = game.camp.center() + Vector3(11.9, 0.0, 0.0)
	check(host.near_stone(), "stone bonus activates within 12 m")
	game.hero.position = game.camp.center() + Vector3(12.1, 0.0, 0.0)
	check(not host.near_stone(), "stone bonus shuts off beyond 12 m")

	var runner = host.runner
	runner.add_actor(9001, {"team": 2, "position": Vector2.ZERO, "hp": 100.0, "stats": {"max_hp": 100.0}})
	var grant := {"owner": host.HERO, "rank": 1, "slot": -10000, "def": {"ability": "test", "levels": {"1": {}}}}
	var add := {"op": "mark_add", "mark": "hunt", "stacks": 3, "max_stacks": 5, "seconds": 6}
	runner.apply_action_op(grant, 9001, add, {})
	runner.apply_action_op(grant, 9001, add, {})
	check(runner.mark_count(host.HERO, 9001, "hunt") == 5, "mark cap")
	runner.apply_action_op(grant, 9001, {"op": "mark_consume", "mark": "hunt", "damage_per_stack_mv": 1.5},
		{"mark_damage_base": 2.0})
	check(runner.mark_count(host.HERO, 9001, "hunt") == 0 and is_equal_approx(runner.actors[9001].hp, 85.0),
		"consume deals damage for all stored stacks")
	runner.apply_action_op(grant, 9001, add, {})
	runner.core.tick += 360
	check(runner.mark_count(host.HERO, 9001, "hunt") == 0, "marks expire after six seconds")

	var price: Dictionary = Slice.DATA.data.pool.blueprints.bp_volley.cost
	var wallet: Dictionary = game.profile.data.materials
	for material: String in price:
		wallet[material] = price[material]
	check(game.profile.unlock_borg_blueprint("bp_volley"), "forge spends materials on a blueprint")
	check(not game.profile.unlock_borg_blueprint("bp_volley"), "blueprint cannot be purchased twice")
	check(Slice.available(game.profile.data.borg_blueprints.keys()).cards.has("volley"), "blueprint enters next-run stock")
	host.start({}, 1, 0, "sword")
	game.profile.data.gold = 40
	check(host.shop_stock().has("volley"), "next-run forge stocks the blueprint item")
	check(host.buy_stock("staff") and int(game.profile.data.gold) == 28, "forge purchase persists its actual cost")
	check(host.change_weapon("staff") and host.runner.actions.checkpoint(host.HERO).cards.is_empty(),
		"weapon change puts the incompatible sword card back in the bag")
	check("crosscut" in host.slice_inventory, "unequipping preserves ownership")
	_motion_markers()
	_dodge_skill_buffer()
	_defense()
	_evolution(scratch)
	_maximum()
	_measure_weapon_actions()
	check(stops.is_empty(), "every SL-04 fixture has zero safety stops")
	game.finish(false)
	check(game.form_controls.runner == null and game.form_controls.action_visuals.is_empty(),
		"ending a hunt clears the runner and visuals")
	print("SL-04 cleanup: runner and active visuals cleared")
	game.free()
	Scratch.clear(scratch)
	print("SL-04 combat suite failures=", failures)
	quit(0 if failures == 0 else 1)


func _observe() -> void:
	var host = game.form_controls
	host.runner.actions.resolved.connect(func(id: Array, cause: Dictionary, hit: Dictionary) -> void:
		hits.append({"id": id, "emission": cause.emission, "target": id[3], "amount": hit.actual}))
	host.runner.actions.released.connect(func(id: int, _owner: int, spec: Dictionary, aim: Dictionary) -> void:
		releases.append({"id": id, "card": spec.card, "kind": spec.deliveries[0].kind,
			"tick": game.form_controls.runner.core.tick, "source": game.motion.player.current_animation_position,
			"origin": aim.origin, "socket": aim.get("socket_origin", aim.origin)}))
	host.runner.actions.safety_failed.connect(func(id: int, limit: String) -> void:
		stops.append("%d:%s" % [id, limit]))


func _reset(preset: String) -> void:
	game.blade.interrupt(game)
	for cut in game.combat.cuts:
		cut.free()
	game.combat.cuts.clear()
	var targets := game.pack.duplicate()
	for borg in game.bosses.active:
		for target in [borg] + borg.parts:
			if target not in targets:
				targets.append(target)
	game.bosses.active.clear()
	game.bosses.spawned.clear()
	for enemy in targets:
		game.enemies.forget(enemy)
		game.pack.erase(enemy)
		enemy.free()
	game.motion.cancel_strike(false)
	game.hero.position = START
	game.heading = 0
	game.hp = game.max_hp
	game.invulnerable = 0
	game.blade.dash_cooldown = 0
	game.blade.focus = null
	game.rng.seed = 368
	game.camera.position = game.field_camera_target(START)
	var host = game.form_controls
	host.start({}, 1, 0, "sword")
	check(host.load_slice_preset(preset), "preset loads: " + preset)
	hits.clear()
	releases.clear()
	_observe()


func _advance(ticks: int) -> void:
	for i in ticks:
		game.move_hero(TICK)
		game.form_controls.step(TICK)
		game.combat.step_airborne(TICK, game)


func _spawn(offset: Vector3, hp := HP) -> Game.Enemies.Foe:
	var foe := game.enemies._spawn(game, "horn_boar", false, START + offset)
	foe.hp = hp
	foe.max_hp = hp
	foe.radius = 0.35
	return foe


func _count(id: int, emission := "") -> int:
	return hits.filter(func(row: Dictionary) -> bool:
		return row.amount > 0 and row.target == id and (emission.is_empty() or row.emission == emission)).size()

func _motion_markers() -> void:
	_reset("A_wave_storm")
	var near := _spawn(Vector3(0, 0, 1.45))
	var far := _spawn(Vector3(0, 0, 3.3))
	var host = game.form_controls
	check(host.cast(0, FORWARD), "evolved crosscut starts")
	_advance(13)
	check(hits.is_empty(), "crosscut does not hit before its motion marker")
	_advance(66)
	check(_count(game._combat_unit_id(near), "0") > 0 and _count(game._combat_unit_id(far), "1") > 0
		and _count(game._combat_unit_id(far), "0") == 0, "crosscut releases contact and ranged crescent separately")
	check(releases.size() == 1 and absf(releases[0].source - 0.664) < 0.05,
		"crosscut release is aligned with S2")
	print("SL-04 sword marker: ", releases)

	_reset("D_fork_barrage")
	near = _spawn(Vector3(0, 0, 3.8))
	game.blade.request_target(near)
	_advance(11)
	check(hits.is_empty() and releases.is_empty(), "staff neither fires nor hits early")
	_advance(45)
	check(_count(game._combat_unit_id(near)) > 0, "forked staff basic hits")
	check(releases.size() == 1 and releases[0].kind == "projectile"
		and releases[0].socket.distance_to(releases[0].origin) > 0.05
		and absf(releases[0].source - 0.533333) < 0.035, "staff fires from the left-hand socket at M1")
	print("SL-04 staff marker: ", releases)


func _dodge_skill_buffer() -> void:
	for press_tick in [6, 18]:
		_reset("A_wave_storm")
		var host = game.form_controls
		game.blade.request_dash()
		_advance(press_tick)
		check(game.blade.dash_left > 0.0 if press_tick == 6 else game.blade.dash_stop_left > 0.0,
			"skill input test entered the intended dodge phase")
		check(host.cast(0, FORWARD), "Crosscut input is accepted during the dodge")
		for i in 25:
			if game.blade.dash_left <= 0.0 and game.blade.dash_stop_left <= 0.0:
				break
			check(not host.slice_casting() and releases.is_empty(), "Crosscut waits through the entire dodge")
			_advance(1)
		check(host.runner.actions.body_windup(host.HERO), "Crosscut starts as soon as the landing stop expires")
		var landed := Vector2(game.hero.position.x, game.hero.position.z)
		_advance(45)
		check(releases.size() == 1 and releases[0].card == "crosscut" and releases[0].origin.is_equal_approx(landed),
			"buffer releases one Crosscut from the landing position")


func _defense() -> void:
	_reset("C_counter_guard")
	var host = game.form_controls
	game.take_damage(10)
	check(game.hp < game.max_hp, "enemy damage reaches the live hero")
	game.invulnerable = 0
	var before := game.hp
	_advance(2)
	check(is_equal_approx(game.hp, before + 2.0 * TICK),
		"only Moss Charm regeneration changes health after field damage")
	game.bosses.trigger_final_boss(game)
	var borg = game.bosses.active.back()
	borg.position = START + Vector3(0, 0, 1.5)
	borg.rotation.y = PI * 0.5
	game.bosses._position_parts(borg)
	var center: Vector3 = borg.position
	game.hero.position = center + Vector3.RIGHT * 5.0
	game.displace_hero(Vector3.LEFT * 3.0)
	check(game.hero.position.x - center.x > 4.1
		and game.bosses.borg_body_clear(borg, game.hero.position, game.Enemies.HERO_RADIUS - 0.001),
		"Walking into the turned head stops in front of Borg's tusks")
	game.hero.position = center + Vector3.LEFT * 4.0
	game.displace_hero(Vector3.RIGHT * 3.0)
	check(center.x - game.hero.position.x > 3.1
		and game.bosses.borg_body_clear(borg, game.hero.position, game.Enemies.HERO_RADIUS - 0.001),
		"Walking into the rear stops outside the haunches")
	game.hero.position = START
	game.bosses._position_parts(borg)
	var mana: float = host.runner.actors[host.HERO].mana
	check(host.cast(0), "guard starts")
	host.interrupt_action()
	_advance(24)
	check(host.runner.actors[host.HERO].mana == mana and not host.slice_guarding(), "interruption before release costs no mana")
	check(host.cast(0), "guard restarts")
	_advance(14)
	before = game.hp
	var boss_hp: float = borg.hp
	game.take_damage(10, borg)
	check(game.hp == before and host.slice_guarding(), "§16.4: ward blocks incoming damage")
	var clearance: float = game.hero.position.distance_to(borg.position)
	var required: float = borg.radius + game.Enemies.HERO_RADIUS
	check(host.next_counter > 0 and game.bosses.borg_body_clear(borg, game.hero.position, game.Enemies.HERO_RADIUS),
		"counterflash lands outside Borg's head, torso and haunches")
	check(borg.hp < boss_hp and host.runner.stunned(game._combat_unit_id(borg)),
		"counterflash strikes and interrupts the attacker from outside its body")
	print("SL-04 counter clearance: %.3f m > %.3f m" % [clearance, required])
	_advance(40)
	var origin := game.hero.position
	game.blade.request_dash()
	_advance(2)
	var dash_hp := game.hp
	game.take_damage(10)
	check(game.hp == dash_hp and game.hero.position.distance_to(origin) > 0 and game.blade.dash_iframes_left > 0
		and not host.slice_guarding(), "dash avoids damage after the ward expires")
	print("SL-04 dash: before=%.3f after=%.3f distance=%.3f iframes=%.3f" %
		[dash_hp, game.hp, game.hero.position.distance_to(origin), game.blade.dash_iframes_left])


func _evolution(scratch: String) -> void:
	_reset("F_field_warden")
	var host = game.form_controls
	var rival := _spawn(Vector3(0, 0, 3))
	var point := Vector2(rival.position.x, rival.position.z)
	check(host.slice_discoveries == ["storm_circle"], "§16.5: first evolution discovery recorded")
	check(host.change_tag("0", 0, "wide", 3), "rank three installs")
	check(host.cast(0, {"point": point}), "evolved field starts")
	_advance(18)
	check(host.change_slice_artifact("", 0), "remove evolution component after release")
	check(host.runner.actions.spec(host.HERO, "0").evolution.is_empty(), "§16.5: next cast reverts to unevolved delivery")
	_advance(120)
	check(_count(game._combat_unit_id(rival)) == 6 and releases.size() == 1 and releases[0].kind == "field",
		"§16.5: released field retains its three two-hit ticks when the kit changes")
	check(host.change_slice_artifact("lens", 0), "re-equip evolution component")
	check(host.change_tag("0", 0, "") and host.change_tag("0", 0, "wide")
		and host.runner.actions.checkpoint(host.HERO).cards["0"].tags[0].rank == 3,
		"returning a tag to inventory preserves its rank")
	var data := Checkpoint.capture(game, 0)
	check(game.profile.save_expedition_checkpoint(data), "slice checkpoint written to profile")
	game.profile = Game.Profile.new(scratch.path_join("profile.json"))
	var resumed := Checkpoint.available(game.profile)
	check(not resumed.is_empty(), "slice checkpoint read from disk")
	if not resumed.is_empty():
		game._start_run(resumed)
		var loadout: Dictionary = host.runner.actions.checkpoint(host.HERO)
		check(loadout.cards["0"].tags[0].rank == 3 and host.runner.actions.spec(host.HERO, "0").evolution == "storm_circle"
			and host.slice_discoveries == ["storm_circle"] and game.blade.weapon_id == "staff",
			"§12: resume restores weapon, artifact-triggered evolution, rank, and discovery")
	print("§16.5 field_hits=%d release=%s discovery=%s" % [hits.size(), str(releases), str(host.slice_discoveries)])


func _maximum() -> void:
	_reset("F_field_warden")
	var host = game.form_controls
	check(host.change_tag("0", 0, "wide", 5) and host.change_tag("0", 1, "multihit", 5),
		"maximum ranks compile on the evolved field")
	var targets := {}
	for i in 30:
		var foe := _spawn(Vector3(sin(TAU * i / 30.0), 0, cos(TAU * i / 30.0)) * 1.9)
		targets[game._combat_unit_id(foe)] = 0
	check(host.cast(0, {"point": Vector2(START.x, START.z)}), "maximum field cast starts")
	_advance(155)
	var unique := {}
	for hit in hits:
		unique[hit.id] = true
		targets[hit.target] += 1
	const PER_TARGET := 18 # Three field pulses with six hits each at rank five.
	const EXPECTED := 30 * PER_TARGET
	check(hits.size() == EXPECTED and unique.size() == EXPECTED and host.runner.actions.duplicates == 0
		and targets.values().all(func(count: int) -> bool: return count == PER_TARGET),
		"30 targets each receive every field tick with zero missing or duplicate hits")
	check(host.runner.actions.failures == 0 and host.runner.actions.deferred_frames == 0,
		"maximum field hits no safety stop or deferred frame")
	print("SL-04 maximum: targets=%d hits=%d expected=%d unique=%d duplicates=%d safety=%d deferred=%d" %
		[targets.size(), hits.size(), EXPECTED, unique.size(), host.runner.actions.duplicates,
		host.runner.actions.failures, host.runner.actions.deferred_frames])


func _measure_weapon_actions() -> void:
	var adapter := Measurement.new()
	var build: Dictionary = Slice.DATA.data.presets.A_wave_storm
	var config := adapter.compile(build)
	if not config.has("action_specs"):
		check(false, "MB-C16 adapter compiles the sword preset")
		return
	var scenario := {"id": "weapon-actions", "ticks": 120, "positions": [[160, 0]], "hp_scale": 20.0,
		"attack_scale": 0.0, "speed": 0.0, "reach": 0.0}
	var bot := {"distance": 160, "move": "hold", "tempo": 30, "skill": "ready"}
	var outcome := Hunt.new().play(config, adapter.enemy_stats(), scenario, bot, 368)
	var hits_observed: Array = outcome.events.filter(func(event: Dictionary) -> bool:
		return event.kind == "damage" and event.get("effect") == "crosscut" and event.role == "skill" and event.amount > 0.0)
	var spent: Array = outcome.events.filter(func(event: Dictionary) -> bool:
		return event.kind == "resource_spent" and event.cause == "cast")
	var reduced := adapter.without(build, "wind_sheath")
	check(reduced.basic_tags == [null, null] and reduced.cards[0][1] == "wave"
		and adapter.compile(reduced).has("action_specs"), "removing an artifact clears only the tags it invalidates")
	check(not hits_observed.is_empty() and not spent.is_empty() and not outcome.safety_stop,
		"MB-C16 observes real Crosscut hits, mana spend and no safety stop")
	print("MB-C16 ActionRuntime: hits=%d casts_spending_mana=%d safety_stop=%s" %
		[hits_observed.size(), spent.size(), outcome.safety_stop])

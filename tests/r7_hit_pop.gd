extends SceneTree

const Arena := preload("res://game.gd")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")
var checks := 0
var fails := 0

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		push_error(message)

func _initialize() -> void:
	call_deferred("run")

func first_live(pop) -> int:
	for i in pop.CAP:
		if pop.active[i]:
			return i
	return -1

func run() -> void:
	var scratch := Scratch.create("r7-hit-pop")
	Arena.launch_next_run = true
	var game := Arena.new()
	game.profile = Profile.new(scratch + "save.json")
	root.add_child(game)
	game.set_physics_process(false)
	var pop = game.hit_pop
	check(pop.get_parent() == game.hud.get_parent() and pop.get_index() < game.hud.get_index(), "pop sits under hud")
	check(pop.mouse_filter == Control.MOUSE_FILTER_IGNORE, "pop ignores mouse")
	# Parked elite, no crit. Ordinary noncritical hits only add sparks.
	game.defaults["crit_chance"] = 0.0
	var foe = game.enemies._spawn(game, "charging_stag")
	foe.elite = true
	foe.max_hp = 1000.0
	foe.hp = foe.max_hp
	game.damage_enemy(foe, 12.6, Vector3.ZERO)
	check(pop.live_count() == 1, "exactly one number, got %d" % pop.live_count())
	var i := first_live(pop)
	check(pop.texts[i] == "13", "rounded text %s" % pop.texts[i])
	check(pop.crit[i] == 0 and pop.size_px[i] == 22, "normal style")
	check(pop.spark_count() == 1, "one spark")
	# Same foe again inside 0.15 s: lifted 16 px.
	game.damage_enemy(foe, 5.0, Vector3.ZERO)
	check(pop.live_count() == 2, "second number")
	var lifts := [pop.lift[0], pop.lift[1]]
	check(lifts.has(0.0) and lifts.has(16.0), "stacked lift %s" % [lifts])
	# Expiry.
	pop._process(0.3)
	check(pop.live_count() == 2 and pop.spark_count() == 0, "sparks expire before damage numbers")
	pop._process(0.36)
	check(pop.live_count() == 0 and pop.spark_count() == 0, "numbers expire by 0.65 s")
	# Crit.
	game.defaults["crit_chance"] = 1.0
	foe.hp = 1000.0
	game.damage_enemy(foe, 10.0, Vector3.ZERO)
	i = first_live(pop)
	check(i >= 0 and pop.crit[i] == 1 and pop.size_px[i] == 34, "big critical style")
	check(pop.texts[i] == str(roundi(10.0 * (float(game.defaults.crit_damage_multiplier) + game.stat("crit_damage_multiplier_add")))), "crit text %s" % pop.texts[i])
	pop.clear()
	check(pop.live_count() == 0, "clear")
	# Rapid hits: cap and no node allocation.
	var nodes := game.get_tree().get_node_count()
	var orphans := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	for n in 200:
		foe.hp = 1000.0
		game.damage_enemy(foe, float(n), Vector3.ZERO)
		check(pop.live_count() <= pop.CAP, "cap")
	check(pop.live_count() == pop.CAP, "pool full at %d" % pop.live_count())
	check(game.get_tree().get_node_count() == nodes, "no nodes allocated")
	check(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT) == orphans, "no orphans")
	# Paused: nothing advances.
	pop.clear()
	foe.hp = 1000.0
	game.damage_enemy(foe, 7.0, Vector3.ZERO)
	i = first_live(pop)
	paused = true
	var before: float = pop.age[i]
	OS.delay_msec(60)
	for f in 4:
		await process_frame
	check(pop.age[i] == before, "frozen while paused (%f vs %f)" % [pop.age[i], before])
	paused = false
	OS.delay_msec(30)
	await process_frame
	await process_frame
	check(pop.age[i] > before, "advances when unpaused")
	# Boss.
	pop.clear()

	for mini in game.bosses.encounters.minibosses:
		game.bosses.spawned[mini.id] = true
	game.bosses.trigger_final_boss(game)
	game.bosses.step(0, game)
	var boss = game.bosses.active.back()
	var core = boss.body
	game.defaults["crit_chance"] = 0.0
	game.damage_enemy(core, 21.0, Vector3.ZERO)
	check(pop.live_count() == 1 and pop.texts[first_live(pop)] == "21", "boss hit shows number")
	check(absf(pop.world[first_live(pop)].y - (core.position.y + 2.8)) < 0.01, "boss height")
	# A facility drawer hides and clears.
	game.town.start(game.words, "guild")
	game.open_visit("guild")
	pop._process(0.01)
	check(not pop.visible and pop.live_count() == 0, "hidden in town")
	print("r7_hit_pop checks=%d failures=%d" % [checks, fails])
	quit(1 if fails else 0)

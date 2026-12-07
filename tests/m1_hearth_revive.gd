extends SceneTree

const Arena := preload("res://game.gd")
const Enemies := preload("res://enemies.gd")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")
const Waves := preload("res://waves.gd")
const TICK := 1.0 / 60.0

var checks := 0
var failures := 0
var scratch := ""


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func fresh(tag: String) -> Arena:
	paused = false
	Arena.launch_next_run = true
	Arena.selected_difficulty = "easy"
	var g := Arena.new()
	g.profile = Profile.new(scratch + tag + ".json")
	g.audio.playback_enabled = false
	root.add_child(g)
	g.set_physics_process(false)
	g.settle_frames = 0
	g.rng.seed = 1911
	g.waves._build_plan()
	g.hero.position = g.camp.center() + Vector3(-30.0, 0.0, 0.0)
	return g


func advance(g: Arena, ticks: int) -> void:
	for _tick in ticks:
		if g.mode != Arena.Mode.PLAYING:
			return
		g.step_simulation(TICK)


func down(g: Arena) -> void:
	g.invulnerable = 0.0
	g.take_damage(g.max_hp * 5.0)


func normal_revive() -> void:
	var g := fresh("normal")
	g.elapsed = 28.0
	g.camp.hp = 700.0
	g.field.drop(g.hero.position, 2)
	var raider: Enemies.Foe = g.enemies.spawn_timed_wave_foe(g, "charging_stag", 0)
	raider.goal = &"hero"
	g.recall_cast = 0.5
	g.blade.chain = 2
	g.awaken.pending = true
	down(g)
	check(g.hero_downed() and g.hp == 0.0 and not g.has_result and not g.hero.visible, "lethal damage starts a field countdown without settling")
	check(Profile.new(scratch + "normal.json").data.has_fallen, "First fall is saved while the expedition is still active")
	check(g.camp.hp == 700.0 and g.respawn_time_left() == 5.0, "hearth is charged at the end of the five seconds")
	check(g.blade.chain == 0 and g.recall_cast == 0.0 and not g.awaken.pending, "knockout clears attacks, awakening and recall")
	check(not g.request_recall() and not g.waves.call_next(), "downed hero cannot call a raid or recall")
	var position := g.hero.position
	Input.action_press("east")
	advance(g, 299)
	Input.action_release("east")
	check(g.hero_downed() and g.hero.position.is_equal_approx(position) and g.hp == 0.0, "movement and regeneration stay disabled until the deadline")
	check(g.xp == 0 and g.field.gems.size() > 0, "a downed hero does not collect XP or open upgrade cards")
	check(g.waves.wave == 0 and raider.goal == &"camp", "Existing raiders retarget the hearth without a new call")
	g.take_damage(1000.0)
	check(g.camp.hp == 700.0 and g.respawn_time_left() < TICK * 1.01, "repeated hits neither restart the wait nor prepay the cost")
	advance(g, 1)
	check(not g.hero_downed() and g.hero_in_camp() and g.hero.visible and g.hp == g.max_hp, "the hero revives at the hearth on tick 300 with full HP")
	check(g.camp.hp == 610.0 and g.invulnerable == 2.0 and g.profile.settled_expeditions() == 0, "revival spends exactly 90 HP and preserves the expedition")
	var full := g.hp
	g.take_damage(1000.0)
	check(g.hp == full and not g.hero_downed(), "the revived hero rejects immediate damage")
	advance(g, 119)
	g.take_damage(1000.0)
	check(g.hp == full and g.invulnerable > 0.0, "the second second of protection has not ended on tick 119")
	advance(g, 1)
	g.take_damage(1000.0)
	check(g.hero_downed(), "normal damage resumes after two seconds")
	advance(g, 300)
	check(g.camp.hp == 520.0 and not g.hero_downed() and not g.has_result, "a later knockout incurs exactly one more charge")
	g.free()


func hearth_fails() -> void:
	var g := fresh("cost-exhausts")
	g.camp.hp = 90.0
	down(g)
	advance(g, 299)
	check(g.camp.hp == 90.0 and not g.has_result, "insufficient hearth health does not end the countdown prematurely")
	advance(g, 1)
	check(g.camp.is_down() and g.mode == Arena.Mode.FINISHED and g.result_saved and not g.result_clear, "a cost that exhausts the hearth settles a defeat")
	check(not g.hero.visible and g.profile.settled_expeditions() == 1, "a lethal fee does not revive or settle twice")
	g.free()

	g = fresh("destroyed-while-down")
	down(g)
	advance(g, 30)
	g.camp.take_damage(1.0e6)
	check(g.mode == Arena.Mode.FINISHED and g.elapsed < 5.0 and not g.hero.visible and g.result_saved, "hearth destruction during the wait ends the expedition immediately")
	g.free()


func missed_during_wait() -> void:
	var g := fresh("missed")
	g.waves.wave = 4
	g.elapsed = 209.75
	g.waves.call_next()
	advance(g, 555)
	g.hero.position = g.camp.center() + Vector3.BACK * 3.0
	var before: float = g.camp.hp
	var losses := [0.0]
	g.camp.struck.connect(func(_wave: int, amount: float): losses[0] += amount)
	down(g)
	check(not g.hero_defends_hearth(), "a fallen hero at the hearth cannot answer a major raid")
	advance(g, 60)
	check(g.hero_downed() and g.waves.pending_raids.has(5) and is_equal_approx(g.camp.hp, before - losses[0]), "the active raid only damages the Wardstone through strikes during the countdown")
	check(g.hp == 0.0 and not g.in_sanctuary(), "the hearth sanctuary confers no benefits on the downed hero")
	advance(g, 240)
	check(not g.hero_downed() and is_equal_approx(g.camp.hp, before - losses[0] - 90.0), "the later revival spends exactly one fee in addition to actual raid hits")
	g.free()


func airborne_magic() -> void:
	var g := fresh("airborne")
	g.levels.sylph_flame = 1
	g.camera.position = g.field_camera_target(g.hero.position)
	var target: Enemies.Foe = g.enemies.spawn_timed_wave_foe(g, "charging_stag", 0)
	target.position = g.hero.position + Vector3(0.0, 0.0, 5.0)
	g.enemies.track(target)
	g.combat.step(TICK, g)
	var magic := g.combat.magic
	check(not magic.wisps.is_empty(), "a real flame cast puts a wisp in flight")
	if not magic.wisps.is_empty():
		var wisp = magic.wisps[0]
		var old_pos: Vector3 = wisp.position
		var life: float = wisp.life
		var cooldown: float = magic.flame_in
		down(g)
		advance(g, 1)
		check(wisp.life < life and not wisp.position.is_equal_approx(old_pos) and magic.flame_in == cooldown,
			"already released magic advances during the countdown without starting new casts")
	g.free()


func run() -> void:
	scratch = Scratch.create("m1-hearth-revive")
	normal_revive()
	hearth_fails()
	missed_during_wait()
	airborne_magic()
	Input.action_release("east")
	paused = false
	Scratch.clear(scratch)
	print("m1_hearth_revive checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))

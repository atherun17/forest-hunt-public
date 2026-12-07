extends SceneTree

const Arena := preload("res://game.gd")
const Enemies := preload("res://enemies.gd")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")
const Waves := preload("res://waves.gd")
const DT := 1.0 / 30.0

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


func fresh(tag: String, raid: int) -> Arena:
	paused = false
	Arena.launch_next_run = true
	Arena.selected_difficulty = "easy"
	var g := Arena.new()
	g.profile = Profile.new(scratch + tag + ".json")
	g.audio.playback_enabled = false
	root.add_child(g)
	g.set_physics_process(false)
	g.rng.seed = 1911
	g.waves._build_plan()
	g.waves.wave = raid - 1
	g.waves.call_next()
	place(g, 30.0)
	return g


func place(g: Arena, distance: float) -> void:
	g.hero.position = g.camp.center() + Vector3(distance, 0.0, 0.0)


func advance(g: Arena, until: float) -> void:
	while g.elapsed < until - 0.000001 and g.mode == Arena.Mode.PLAYING:
		g.step_simulation(minf(DT, until - g.elapsed))


func raiders(g: Arena, wave: int) -> int:
	var count := 0
	for foe in g.pack:
		if foe is Enemies.Foe and foe.raid_wave == wave:
			count += 1
	return count


func missed_raid() -> void:
	var g := fresh("missed", 5)
	advance(g, 10.0)
	check(g.camp.hp == g.camp.max_hp and raiders(g, 5) > 0, "Missing the old deadline does not charge HP or erase the wave")
	var chief = g.bosses.active[0]
	check(chief.mood == &"raid" and g.waves.pending_raids == [5], "The named boss remains part of the pending raid")
	var survivor = g.pack.filter(func(f): return f is Enemies.Foe and f.raid_wave == 5)[0]
	survivor.hp = 10000.0
	g.waves.step(60.0)
	check(g.pack.has(survivor) and chief.mood == &"raid" and raiders(g, 6) == 0 and not g.waves.call_next(),
		"Neither waiting nor pressing piles a new raid on the survivors")
	survivor.position = g.camp.center()
	chief.position = g.camp.center() + Vector3.RIGHT * 25.0
	var count := g.hearth_backlog_count()
	chief.position = g.camp.center()
	check(count >= 1 and g.hearth_backlog_count() == count + 1, "The Wardstone counts both foot soldiers and the named boss inside its sanctuary")
	check(not g.waves.raid_cleared(5), "A surviving enemy keeps the checkpoint pending")
	g.free()


func answered_raid() -> void:
	var g := fresh("interrupted", 5)
	advance(g, 11.0)
	check(g.request_recall(), "Recall remains available after the old grace period")
	g.invulnerable = 0.1
	g.take_damage(10.0)
	check(g.recall_cast > 0.0, "A rejected hit leaves recall active")
	g.invulnerable = 0.0
	g.take_damage(10.0)
	check(g.recall_cast == 0.0 and not g.hero_defends_hearth(), "A real hit interrupts recall without teleporting")
	g.invulnerable = 2.0
	check(g.request_recall(), "A cancelled recall can be retried without cooldown")
	advance(g, g.elapsed + float(Waves.rules.recall.cast_sec) + DT)
	check(g.hero_in_camp() and raiders(g, 5) > 0 and g.recall_cast == 0.0, "A late return lets the hero fight the surviving raid")
	g.free()


func other_raids() -> void:
	var g := fresh("normal", 4)
	advance(g, 10.0)
	check(g.camp.hp == g.camp.max_hp and raiders(g, 4) > 0, "Normal raiders also march without an absence tariff")
	check(not g.recall_available(), "A normal raid alone does not open recall")
	g.free()

	g = fresh("elites", 9)
	g.camp.hp = 350.0
	advance(g, 10.0)
	check(not g.camp.is_down() and g.waves.pending_raids == [9], "The previous flat penalty cannot end a low-health run")
	check(g.pack.any(func(f): return f is Enemies.Foe and f.raid_wave == 9 and f.elite), "Later wave elites stay with their own raid")
	g.free()


func equipment_reduces_strikes() -> void:
	var g := fresh("ward", 5)
	var reduction := 0.25
	for raid in [0, 4, 5]:
		var before: float = g.camp.hp
		g.camp.take_damage(10.0, Vector3.ZERO, raid)
		var baseline: float = before - g.camp.hp
		g.modifiers["hearth_damage_taken_ratio_add"] = -reduction
		before = g.camp.hp
		g.camp.take_damage(10.0, Vector3.ZERO, raid)
		check(baseline > 0 and is_equal_approx(before - g.camp.hp, baseline * (1.0 - reduction)), "Ward equipment reduces real hits from source %d" % raid)
		g.modifiers.erase("hearth_damage_taken_ratio_add")
	g.modifiers["hearth_damage_taken_ratio_add"] = -reduction
	var before: float = g.camp.hp
	g.camp.spend_health(0.10)
	check(is_equal_approx(before - g.camp.hp, g.camp.max_hp * 0.10), "Revival cost is independent of defensive gear")
	g.free()


func run() -> void:
	scratch = Scratch.create("m1-major-raid-recall")
	missed_raid()
	answered_raid()
	other_raids()
	equipment_reduces_strikes()
	Scratch.clear(scratch)
	print("m1_major_raid_recall checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))

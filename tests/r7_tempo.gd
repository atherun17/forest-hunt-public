extends SceneTree

# Run from proto with --headless --script ../tests/r7_tempo.gd
# Combat tempo: waves 1..3 kill quotas (45/65/80), rush 160-180, lair mini raid_sec 240, elites 240/300, Borg 360.
const Arena := preload("res://game.gd")
const Enemies := preload("res://enemies.gd")
const FieldMap := preload("res://field_map.gd")
const Gems := preload("res://gems.gd")
const Profile := preload("res://village_profile.gd")
const Text := preload("res://village_text.gd")
const Waves := preload("res://waves.gd")
const Scratch := preload("test_scratch.gd")
var checks := 0
var fails := 0
var _started := false
var _done := false
var _deadline_msec := 0

# The first three minutes must never change: [start, end, target, interval, weights]
const OPENING := [
	[0, 30, 12, 1.2, {"charging_stag": 1.0}],
	[30, 60, 15, 1.145, {"charging_stag": 1.0, "horn_boar": 0.35}],
	[60, 90, 18, 1.0899999999999999, {"charging_stag": 1.0, "horn_boar": 0.35}],
	[90, 120, 21, 1.035, {"charging_stag": 1.0, "horn_boar": 0.35, "briar_wolf": 0.4}],
	[120, 150, 24, 0.98, {"charging_stag": 1.0, "horn_boar": 0.65, "briar_wolf": 0.4}],
	[150, 180, 27, 0.9249999999999999, {"charging_stag": 1.0, "horn_boar": 0.65, "briar_wolf": 0.4}],
]

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		push_error(message)

func _initialize() -> void:
	_deadline_msec = Time.get_ticks_msec() + 45000
	call_deferred("_entry")

func _entry() -> void:
	_started = true
	run()
	_done = true
	print("r7_tempo checks=%d failures=%d" % [checks, fails])
	quit(1 if fails > 0 else 0)

func _process(_delta: float) -> bool:
	if _started and not _done:
		push_error("r7_tempo aborted before reaching quit()")
		quit(1)
		return true
	if not _done and _deadline_msec > 0 and Time.get_ticks_msec() > _deadline_msec:
		push_error("r7_tempo watchdog timeout")
		quit(124)
		return true
	return false

func table(id: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/" + id + ".json"))
	return parsed if parsed is Dictionary else {}

func fresh(tag: String):
	var scratch := Scratch.create(tag)
	Arena.launch_next_run = true
	var game := Arena.new()
	game.profile = Profile.new(scratch + "save.json")
	game.words = Text.new("ko")
	root.add_child(game)
	game.set_physics_process(false)
	game.rng.seed = 1911
	game.hp = 1.0e9
	game.max_hp = 1.0e9
	game.hero.position = Vector3.ZERO
	return game

func local_angle_of(p: Vector3) -> float:
	var lp := FieldMap.local(p)
	return atan2(lp.y / FieldMap.HALF.y, lp.x / FieldMap.HALF.x)

func run() -> void:
	var spawns := table("spawns")
	var enc := table("encounters")
	var rules := table("run")
	var segs: Array = spawns.get("segments", [])
	# ---- data
	for i in mini(OPENING.size(), segs.size()):
		var want: Array = OPENING[i]
		var row: Dictionary = segs[i]
		check(row.get("start_sec") == want[0] and row.get("end_sec") == want[1] and row.get("target_concurrent_enemies") == want[2] \
			and is_equal_approx(float(row.get("spawn_interval_sec", 0.0)), want[3]) and row.get("enemy_weights") == want[4], "0-180 row %d unchanged" % i)
	check(segs.size() == 24, "24 segments")
	for i in segs.size():
		check(segs[i].get("start_sec") == i * 30 and segs[i].get("end_sec") == (i + 1) * 30, "segment %d is 30 s wide" % i)
	for i in range(6, 11):
		var keep: Array = [[30, 0.8699999999999999], [33, 0.815], [36, 0.76], [39, 0.705], [42, 0.6499999999999999]][i - 6]
		check(segs[i].get("target_concurrent_enemies") == keep[0] and is_equal_approx(float(segs[i].get("spawn_interval_sec", 0.0)), keep[1]), "row %d kept" % i)
	check(segs[11].get("target_concurrent_enemies") == 48 and is_equal_approx(float(segs[11].get("spawn_interval_sec", 0.0)), 0.55), "pre-boss surge 330-360: 48 @ 0.55")
	for i in range(12, 24):
		check(segs[i].get("target_concurrent_enemies") == 12 and is_equal_approx(float(segs[i].get("spawn_interval_sec", 0.0)), 2.5) \
			and segs[i].get("enemy_weights") == {"charging_stag": 1.0, "horn_boar": 0.65, "briar_wolf": 0.7}, "overtime row %d is the old boss-time row" % i)
	check(rules.get("duration") == 480, "run duration 480")
	var rushes: Array = spawns.get("rushes", [])
	check(rushes.size() == 1, "one rush entry")
	var rush: Dictionary = rushes[0] if rushes.size() > 0 else {}
	check(rush.get("start_sec") == 160 and rush.get("end_sec") == 180 and rush.get("warn_sec") == 3, "one rush 160-180 with a 3 s warning")
	var minis: Array = enc.get("minibosses", [])
	check(minis.size() == 1, "one miniboss row")
	var mini_row: Dictionary = minis[0] if minis.size() > 0 else {}
	var mini_sec: int = int(mini_row.get("raid_sec", mini_row.get("spawn_sec", -1)))
	check(bool(mini_row.get("lair", false)) and mini_sec == 240, "lair mini raids at 240")
	var boss_row: Dictionary = enc.get("boss", {})
	check(int(boss_row.get("spawn_sec", -1)) == 360, "Borg at 360")
	var elites: Array = enc.get("elites", [])
	check(elites.size() == 2 and int(elites[0].get("spawn_sec", -1)) == 240 and elites[0].get("kind") == "horn_boar" and int(elites[0].get("count", 0)) == 1 \
		and int(elites[1].get("spawn_sec", -1)) == 300 and elites[1].get("kind") == "briar_wolf" and int(elites[1].get("count", 0)) == 2, "elite rows")
	var stamps: Array = [int(rush.get("start_sec", 0)), mini_sec]
	for row: Dictionary in elites:
		stamps.append(int(row.get("spawn_sec", 0)))
	stamps.append(int(boss_row.get("spawn_sec", 0)))
	stamps.sort()
	var gap := 0.0
	for i in range(1, stamps.size()):
		gap = maxf(gap, float(stamps[i] - stamps[i - 1]))
	check(gap <= 90.0 and stamps == [160, 240, 240, 300, 360], "largest gap between scheduled events %.0f s <= 90 (%s)" % [gap, str(stamps)])
	check(Waves.rules.waves.size() == 17 and Waves.DayClock.daylight_slots() == 10, "17 authored raid formations; ten daylight slots per cycle")
	var ko := Text.new("ko")
	var en := Text.new("en")
	check(ko.get_text("ui.hud.rush_warn") == "몰이 습격!" and en.get_text("ui.hud.rush_warn") == "Stampede!", "rush toast text ko/en")
	check(ko.get_text("ui.hud.rush_from", {"side": "서쪽"}) == "서쪽에서 몰이 습격!" and en.get_text("ui.hud.rush_from", {"side": "west"}) == "Stampede from the west!", "rush_from toast text ko/en")
	check(ko.get_text("ui.hud.xp_surge") == "대량 경험치!" and en.get_text("ui.hud.xp_surge") == "XP surge!", "xp surge toast text ko/en")

	# ---- Raid arrivals and opening level-up grace.
	var game = fresh("r7-tempo-quota")
	check(game.waves != null and game.waves.wave == 0 and game.waves.wave_alive() == 0, "Starts with no raiders")
	for step_i in 300:
		game.step_simulation(1.0 / 60.0)
	check(game.waves.wave == 0 and game.waves.wave_alive() == 0, "Waiting 5 s spawns no raiders")
	game.xp = game.xp_needed()
	game.step_simulation(1.0 / 60.0)
	check(game.mode == Arena.Mode.PLAYING and game.level == 1, "Early level-up card is deferred")
	game.elapsed = 29.95
	game.step_simulation(0.1)
	check(game.waves.wave == 0, "Crossing the old deadline cannot start a raid")
	check(game.mode == Arena.Mode.CHOOSING and game.level == 2, "The deferred level-up card opens at 30 s")
	if game.mode == Arena.Mode.CHOOSING:
		game.choose_upgrade(0)
	check(game.waves.call_next(), "A call opens the first raid")
	for step_i in 360:
		game.step_simulation(1.0 / 60.0)
	check(game.waves.wave_alive() > 0, "The first raid spawned raiders")
	game.waves.step(70.0)
	check(game.waves.wave == 1 and not game.waves.call_next(), "Only a clear can unblock the second call")
	game.free()

	# ---- rush (legacy spawns.json rush subsystem verified with waves=null)
	game = fresh("r7-tempo-rush")
	game.waves = null
	check(game.rules.duration == 480, "runtime duration 480")
	var en_sys = game.enemies
	var dt := 1.0 / 30.0
	var peak_before := 0
	var peak_rush := 0
	var side := {}
	var seen := {}
	var t := 120.0
	game.elapsed = t
	game.clock = t
	var toasted := false
	while t < 179.9:
		t += dt
		game.elapsed = t
		game.clock = t
		game.hero.position = Vector3.ZERO
		en_sys.step(dt, game)
		if t > 157.0 and game.hud.toast_until > game.clock and game.hud.toast_text.contains("몰이 습격"):
			toasted = true
		var live := 0
		for foe in game.pack:
			if foe is Enemies.Foe and foe.hp > 0.0 and foe.creep < 0:
				live += 1
				if foe.rush and not seen.has(foe):
					seen[foe] = true
					side[foe] = local_angle_of(foe.position)
		if t < 160.0:
			peak_before = maxi(peak_before, live)
		else:
			peak_rush = maxi(peak_rush, live)

	check(toasted, "rush warning toast shown before 160")
	check(peak_before <= 27, "before the rush the live wave count stays within the segment target (%d)" % peak_before)
	check(peak_rush > 27 and peak_rush <= 27 + 18, "rush lifts the live wave count above the segment target %d (cap 45)" % peak_rush)
	check(seen.size() >= 18, "rush spawned a herd (%d)" % seen.size())
	var mean := Vector2.ZERO
	for foe in side:
		mean += Vector2(cos(side[foe]), sin(side[foe]))
	var centre := mean.angle()
	var spread := 0.0
	for foe in side:
		spread = maxf(spread, absf(angle_difference(centre, side[foe])))
	check(spread <= deg_to_rad(40.0), "herd arrives from one gate (max %.0f deg off its centre)" % rad_to_deg(spread))
	t = 180.0
	game.elapsed = t
	game.clock = t
	for n in 90:
		t += dt
		game.elapsed = t
		game.clock = t
		en_sys.step(dt, game)
	var late := 0
	for foe in game.pack:
		if foe is Enemies.Foe and foe.rush and not seen.has(foe):
			late += 1
	check(late == 0, "no stampede foes spawn after 180")
	game.free()

	# ---- lair mini asleep at start, raids at Wave 5 (210 s), Borg requires tracking
	game = fresh("r7-tempo-events")
	game.elapsed = 0.0
	game.bosses.step(0.0, game)
	check(game.bosses.active.size() == 1 and game.bosses.active[0].kind == "mini" and game.bosses.active[0].mood == &"sleep", "lair mini placed asleep at start")
	check(game.bosses.status().is_empty(), "sleeping lair mini has no boss bar")
	game.waves.wave = 4
	game.elapsed = 209.99
	game.bosses.step(0.0, game)
	check(game.bosses.active[0].mood == &"sleep", "no lair raid before Wave 5")
	game.waves.call_next()
	game.bosses.step(0.0, game)
	game.bosses.step(0.0, game)
	check(game.bosses.active.size() == 1 and game.bosses.active[0].mood == &"raid", "the fifth accepted raid brings the lair mini")
	game.waves.wave = 9
	game.elapsed = 434.99
	game.bosses.step(0.0, game)
	check(game.bosses.active.size() == 1, "Borg absent before Wave 10")
	game.waves.wave = 10
	game.elapsed = 435.0
	game.bosses.step(0.0, game)
	check(game.bosses.active.size() == 1, "Wave 10 is a normal raid without Borg")
	game.elapsed = float(Waves.rules.run.target_min_sec)
	game.bosses.step(0.0, game)
	var kinds := []
	for core in game.bosses.active:
		kinds.append(core.kind)
	check(not kinds.has("final"), "the target run length alone does not reveal Borg")
	game.free()

	# ---- elites 240/300 (legacy encounters.json subsystem verified with waves=null)
	game = fresh("r7-tempo-elites")
	game.waves = null
	var base_boar: Dictionary = game.enemies_data.horn_boar
	game.elapsed = 239.99
	game.enemies.step(0.01, game)
	check(elites_of(game).is_empty(), "no elite before 240")
	game.elapsed = 240.0
	game.enemies.step(0.01, game)
	game.enemies.step(0.01, game)
	var list := elites_of(game)
	check(list.size() == 1 and list[0].kind == "horn_boar", "elite horn_boar at 240 (once)")
	if list.size() > 0:
		var boar = list[0]
		check(is_equal_approx(boar.hp, float(base_boar.hp) * 3.6), "elite HP stays near the previous 400 on the 110-HP boar")
		check(is_equal_approx(boar.radius, float(base_boar.collider_radius_m) * 1.6), "elite radius x1.6")
		check(boar.body.scale.is_equal_approx(boar.base_scale) and boar.base_scale.x > 1.0, "elite body scaled")
		check(is_equal_approx(float(boar.stats.contact_damage), float(base_boar.melee_damage) * 1.5) and float(game.enemies_data.horn_boar.contact_damage) == 0.0, "elite damage x1.5 without touching the shared table")
		check(boar.ring != null and boar.ring.get_parent() == boar and boar.ring.mesh is TorusMesh, "elite gold ground ring")
		check(boar.ring.mesh.material is StandardMaterial3D and boar.ring.mesh.material.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED, "ring is unshaded")
		check(boar.body.get_parent() == boar and boar.fx != null, "elite body stays a plain foe body (crowd-batched)")
	var plain := 0
	for foe in game.pack:
		if foe is Enemies.Foe and not foe.elite and not foe.rush and foe.creep < 0:
			plain += 1
	check(plain <= int(game.enemies.segments[8].target_concurrent_enemies), "elite does not count toward the segment target")
	game.elapsed = 299.99
	game.enemies.step(0.01, game)
	check(elites_of(game).size() == 1, "no second elite before 300")
	game.elapsed = 300.0
	game.enemies.step(0.01, game)
	game.enemies.step(0.01, game)
	list = elites_of(game)
	var wolves := 0
	for foe in list:
		if foe.kind == "briar_wolf":
			wolves += 1
	check(list.size() == 3 and wolves == 2, "two elite briar_wolf at 300")
	game.free()

	# ---- elite kill: big gem worth the current need, vacuum, level up
	game = fresh("r7-tempo-elite-kill")
	game.waves = null
	game.elapsed = 240.0
	game.clock = 240.0
	game.enemies.step(0.01, game)
	var elites_now := elites_of(game)
	check(elites_now.size() > 0, "elite spawned for kill check")
	if elites_now.size() > 0:
		var elite = elites_now[0]
		elite.position = Vector3(4, 0, 0)
		for k in 12:
			game.field.drop(Vector3(-12 + k, 0, 8 if k % 2 == 0 else -8), 3)
		var level_before: int = game.level
		var need: int = game.xp_needed()
		game.damage_enemy(elite, elite.hp + 1.0, Vector3.ZERO)
		var big := 0
		var all_pulled: bool = game.field.gems.size() > 0
		for gem in game.field.gems:
			big = maxi(big, gem.value)
			all_pulled = all_pulled and gem.following and gem.fast
		check(big == need, "elite gem worth exactly xp_needed (%d vs %d)" % [big, need])
		check(all_pulled, "vacuum: every gem follows at 2x")
		check(game.hud.toast_text == game.words.get_text("ui.hud.xp_surge") and game.hud.toast_until > game.clock, "XP surge toast")
		check(Gems.size_for(big) > Gems.size_for(3) and Gems.size_for(3) == 1.0, "big gem is drawn larger")
		var vacuumed: Array = game.field.gems.duplicate()
		pump(game, 600)
		var left := 0
		for gem in vacuumed:
			if game.field.gems.has(gem):
				left += 1
		check(left == 0, "vacuum collected every gem that was on the field (%d left)" % left)
		check(game.level >= level_before + 1, "elite kill raises the level by >=1 (%d -> %d)" % [level_before, game.level])
	game.free()

	# ---- lair mini kill before raid_sec (180s): early kill bonus +50% on two levels' worth
	game = fresh("r7-tempo-mini-early-kill")
	game.elapsed = 180.0
	game.clock = 180.0
	game.bosses.step(0.0, game)
	check(game.bosses.active.size() > 0, "lair mini active for early kill")
	if game.bosses.active.size() > 0:
		var mini = game.bosses.active[0]
		var level_before: int = game.level
		var first: int = game.xp_needed()
		var second: int = int(game.rules.xp_curve[game.level].xp_to_next)
		game.field.drop(Vector3(-14, 0, 9), 2)
		game.bosses.hit(game, mini, mini.hp + 1.0, Vector3.ZERO)
		var big := 0
		for gem in game.field.gems:
			big = maxi(big, gem.value)
			check(gem.following and gem.fast, "mini vacuum: gem following")
		var want_early: int = roundi(float(first + second) * (1.0 + float(mini_row.get("early_kill_xp_bonus", 0.5))))
		check(big == want_early and game.bosses.named_early, "early mini kill pays +50%% bonus (%d vs %d)" % [big, want_early])
		pump(game, 600)
		check(game.level >= level_before + 2, "early mini kill raises the level by >=2 (%d -> %d)" % [level_before, game.level])
	game.free()

	# A lair mini that joins the raid pays the raid share of its two-level bounty.
	game = fresh("r7-tempo-mini-raid-kill")
	game.waves.wave = 4
	game.elapsed = 209.99
	game.clock = 210.0
	game.waves.call_next()
	check(game.bosses.active.size() > 0, "lair mini active for raid kill")
	if game.bosses.active.size() > 0:
		var mini = game.bosses.active[0]
		var first: int = game.xp_needed()
		var second: int = int(game.rules.xp_curve[game.level].xp_to_next)
		game.bosses.hit(game, mini, mini.hp + 1.0, Vector3.ZERO)
		var big := 0
		for gem in game.field.gems:
			big = maxi(big, gem.value)
		var raid_xp := roundi((first + second) * float(Waves.rules.hunt_rewards.raid_share))
		check(big == raid_xp and not game.bosses.named_early, "raid mini pays its share of the two-level bounty (%d vs %d)" % [big, raid_xp])
	game.free()

func elites_of(game) -> Array:
	var list := []
	for foe in game.pack:
		if foe is Enemies.Foe and foe.elite:
			list.append(foe)
	return list

# Fixed-step the real simulation, always taking the first card.
func pump(game, ticks: int) -> void:
	for n in ticks:
		if game.mode == Arena.Mode.CHOOSING:
			game.choose_upgrade(0)
		elif game.mode == Arena.Mode.PLAYING:
			game.hero.position = Vector3.ZERO
			game.step_simulation(1.0 / 60.0)

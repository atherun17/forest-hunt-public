extends SceneTree

const Arena := preload("res://game.gd")
const Enemies := preload("res://enemies.gd")
const FieldMap := preload("res://field_map.gd")
const Minimap := preload("res://minimap.gd")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")
const Waves := preload("res://waves.gd")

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


func fresh(tag: String, seed_value: int) -> Arena:
	paused = false
	Arena.launch_next_run = true
	Arena.selected_difficulty = "normal"
	var g := Arena.new()
	g.profile = Profile.new(scratch + tag + ".json")
	g.audio.playback_enabled = false
	root.add_child(g)
	g.set_physics_process(false)
	g.rng.seed = seed_value
	g.waves._build_plan()
	return g


func trail_members(g: Arena, index: int) -> Array:
	return g.pack.filter(func(foe): return foe is Enemies.Foe and foe.trail_site == index)


func finish_trace(g: Arena, index: int) -> void:
	for foe in trail_members(g, index):
		g.damage_enemy(foe, foe.hp + 1.0, Vector3.ZERO)


func win_raid(g: Arena) -> void:
	check(g.waves.call_next(), "The next raid can be accepted")
	g.waves.step(12.0)
	for foe in g.pack.duplicate():
		if foe.get("raid_wave") == g.waves.wave:
			g.damage_enemy(foe, foe.hp * 10.0, Vector3.ZERO)
	g._save_checkpoint_if_ready()
	g.hunt_trails.step(g)


func discover() -> Array:
	var g := fresh("tracking", 1911)
	var hunt := g.hunt_trails
	var radar := Rect2(0, 0, 174, 100)
	for location in FieldMap.TRAIL_SITES:
		check(FieldMap.contains(FieldMap.MEADOW, location, 4.0) and not FieldMap.in_raid_lane(location, 4.0),
			"Trail and pack clearance fit in the meadow, away from the raid route")
		check(not g.forest._can_plant(location + Vector2(0.0, 3.9)), "props leave the full trail reach clear at %s" % location)
	check(not g.forest._can_plant(FieldMap.PREY_NEST + Vector2(0.0, 5.4)), "props leave the prey's nest clear")
	check(not Minimap.prey_nest_marker(hunt, Vector2.ZERO, radar).is_finite(), "nest starts hidden on the minimap")
	g.hero.position = FieldMap.world(FieldMap.PREY_NEST)
	g.elapsed = float(Waves.rules.run.target_min_sec)
	g.bosses.step(0.0, g)
	check(not g.bosses.spawned.has("borg"), "reaching the hidden nest or waiting out the old timer does not start the hunt")

	g.hero.position = FieldMap.camp_world() + Vector3.BACK * 3.0
	g.step_simulation(0.1)
	check(hunt.sites.is_empty() and g.waves.wave == 0 and g.waves.wave_alive() == 0, "Waiting cannot reveal traces or start raids")
	check(hunt.raids_remaining(g.waves.wins) == 1, "One raid win is needed for the first trace")
	win_raid(g)
	check(hunt.sites.size() == 4 and hunt.opened == 1 and g.waves.wave_alive() == 0, "The first of four traces appears after the first raid clear")
	var positions := []
	var kinds := {}
	for index in hunt.sites.size():
		var site := hunt.sites[index]
		var members := trail_members(g, index)
		positions.append(site.uv)
		kinds[site.kind] = true
		check(g.regions.allows(site.uv), "trace %d is in the walkable meadow" % index)
		if index == 0:
			check(site.marker.visible and members.size() == site.living and members.size() in [4, 5, 6], "the first location shows its marker and its own pack of 4–6")
		else:
			check(site.marker == null and members.is_empty(), "trace %d stays hidden until its turn" % index)
	check(kinds.size() == 3, "footprints, broken trees and bloodstains all appear")

	var first := hunt.sites[0]
	g.hero.position = FieldMap.world(first.uv + Vector2(4.5, 0.0))
	g.enemies.step(0.0, g)
	check(trail_members(g, 0).all(func(foe): return foe.goal == &"idle"), "guards stay idle outside the clue's reach")
	g.hero.position = FieldMap.world(first.uv)
	g.enemies.step(0.0, g)
	check(trail_members(g, 0).all(func(foe): return foe.goal == &"hero"), "approaching the clue wakes its pack")
	var bystander: Enemies.Foe = g.enemies.spawn_timed_wave_foe(g, "charging_stag", 0)
	g.damage_enemy(bystander, bystander.hp + 1.0, Vector3.ZERO)
	check(hunt.followed == 0, "other kills do not complete traces")
	finish_trace(g, 0)
	check(hunt.followed == 1 and not first.marker.visible, "a whole pack defeat counts once and clears its marker")
	win_raid(g)
	check(hunt.opened == 1 and hunt.active_site() == null and hunt.raids_remaining(g.waves.wins) == 1, "One further win is not enough for the second trace")
	win_raid(g)
	check(hunt.opened == 2 and hunt.active_site() == hunt.sites[1] and trail_members(g, 1).size() in [4, 5, 6], "The second pack is revealed by the second further win")
	win_raid(g)
	win_raid(g)
	check(hunt.opened == 2 and hunt.sites[2].marker == null, "Raid wins cannot open a clue while its predecessor is alive")
	finish_trace(g, 1)
	hunt.step(g)
	check(hunt.opened == 3 and trail_members(g, 2).size() in [4, 5, 6], "Clearing the predecessor uses the wins already earned")
	finish_trace(g, 2)
	win_raid(g)
	win_raid(g)
	check(hunt.opened == 4 and hunt.followed == 3 and trail_members(g, 3).size() in [4, 5, 6], "Four packs require seven wins in total")
	check(not Minimap.prey_nest_marker(hunt, Vector2.ZERO, radar).is_finite(), "the nest stays hidden with one active pack left")
	g.hero.position = FieldMap.camp_world() + Vector3.BACK * 3.0
	finish_trace(g, hunt.sites.size() - 1)
	check(hunt.followed == 4 and hunt.nest_revealed, "the last pack reveals the nest")
	check(Minimap.prey_nest_marker(hunt, Vector2(-180, -170), radar).is_finite(), "the revealed nest has a radar pin even from outside the view")
	check(radar.grow(-5.0).has_point(Minimap.prey_nest_marker(hunt, Vector2(-180, -170), radar)), "the nest pin stays inside the visible radar")
	g.bosses.step(0.0, g)
	check(not g.bosses.spawned.has("borg"), "revealing the nest does not pull the prey across the map")
	g.hero.position = FieldMap.world(FieldMap.PREY_NEST)
	g.bosses.step(0.0, g)
	check(g.bosses.spawned.has("borg") and g.bosses.active.back().position.is_equal_approx(FieldMap.world(FieldMap.PREY_NEST)),
		"approaching the revealed nest launches the real boss encounter")
	var active_count := g.bosses.active.size()
	g.bosses.step(0.0, g)
	hunt.step(g)
	check(active_count == g.bosses.active.size() and hunt.sites.size() == 4 and hunt.followed == 4, "the reveal and encounter happen once")
	g.free()
	return positions


func layout(count: int, seed_value: int) -> Array:
	Waves.rules.trails.count_default = count
	var g := fresh("layout-%d-%d" % [count, seed_value], seed_value)
	g.waves.wins = 1
	g.hunt_trails.step(g)
	var positions := []
	var unique := {}
	for site in g.hunt_trails.sites:
		positions.append(site.uv)
		unique[site.uv] = true
	check(positions.size() == count and unique.size() == count, "configured %d traces have distinct locations" % count)
	g.free()
	return positions


func run() -> void:
	scratch = Scratch.create("m1-hunt-trails")
	var default_count: int = int(Waves.rules.trails.count_default)
	var positions := discover()
	check(layout(default_count, 1911) == positions, "the same seed reproduces the same route")
	check(layout(default_count, 1912) != positions, "a different seed changes the route")
	layout(3, 1911)
	layout(5, 1920)
	Waves.rules.trails.count_default = default_count
	Scratch.clear(scratch)
	print("m1_hunt_trails checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))

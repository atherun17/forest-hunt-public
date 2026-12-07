extends SceneTree

const Game := preload("res://game.gd")
const Profile := preload("res://village_profile.gd")
const Checkpoint := preload("res://expedition_checkpoint.gd")
const Map := preload("res://field_map.gd")
const Regions := preload("res://story_regions.gd")
const Camp := preload("res://camp.gd")
const Forest := preload("res://forest.gd")
const Scratch := preload("test_scratch.gd")
const NEAR := 0
const MID := 2
const FAR := 5

var checks := 0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func field(path: String) -> Game:
	var game := Game.new()
	game.profile = Profile.new(path)
	game.audio.playback_enabled = false
	root.add_child(game)
	game.set_physics_process(false)
	game.rng.seed = 237
	return game


func members(game: Game, spot: int) -> Array:
	return game.pack.filter(func(foe): return foe is Game.Enemies.Foe and foe.creep == spot and foe.hp > 0.0)


func visit(game: Game, spot: int) -> Array:
	game.hero.position = Map.world(Map.CREEP_SPOTS[spot])
	game.enemies.step(0.0, game)
	return members(game, spot)


func layout_and_grade(game: Game) -> void:
	var ids := {}
	var by_region := [0, 0, 0]
	var town: Dictionary = Map.TOWN_TABLE.data
	for index in Map.creep_sites.size():
		var site := Map.creep_sites[index]
		var uv: Vector2 = site.uv
		var radius := Map.creep_footprint(index)
		check(not ids.has(site.id), "A stable ID identifies each authored site: %s" % site.id)
		ids[site.id] = true
		by_region[site.region] += 1
		check(Regions.index_at(uv) == site.region and Map.contains(Map.BOUNDS, uv, radius),
			"%s belongs to its declared region and fits inside the world" % site.id)
		if site.region == 0:
			check(Map.contains(Map.MEADOW, uv, radius), "The full camp formation fits the meadow")
		var road := Geometry2D.get_closest_point_to_segment(uv, Map.CAMP, Map.RAID_GATE)
		check(uv.distance_to(road) >= maxf(8.0, Map.RAID_ROAD_HALF + radius)
			and not Map.RAID_ENTRY.grow(radius).has_point(uv), "Camp footprint clears the actual raid road and spawn rectangle")
		for tower in Map.WATCHTOWERS:
			check(uv.distance_to(tower) >= Camp.WATCHTOWER_RANGE + radius, "A watchtower cannot reach the camp formation")
		for building: Dictionary in town.places + town.decor.houses:
			if building.id != "hearth":
				check(not Map.creep_overlaps_building(uv, radius, building), "Camp footprint clears %s" % building.id)
		for mill: Vector2 in Forest.WINDMILLS:
			check(uv.distance_to(mill) >= 3.4 + radius, "Camp footprint clears the scenic windmill")
		check(not Map.in_raid_lane(uv, radius) and uv.distance_to(Map.PREY_NEST) > radius + Map.LAIR_RADIUS,
			"Camp clearance preserves the first prey nest")
		for trail in Map.TRAIL_SITES:
			check(uv.distance_to(trail) > radius + 4.0, "Camp formation leaves first-prey trail space")
	check(by_region == [6, 8, 8], "All three regions have the authored camp lists")
	check(not Map.creep_site_is_clear(Map.RAID_GATE + Vector2(8, 4), 2.0, Camp.WATCHTOWER_RANGE),
		"A position inside the raid rectangle is rejected away from the centre line")
	var near_road := Map.RAID_GATE * 0.48 + Map.RAID_GATE.normalized().orthogonal() * 6.0
	check(not Map.creep_site_is_clear(near_road, 2.0, Camp.WATCHTOWER_RANGE),
		"The 8 m centreline exclusion also covers the road outside the gate rectangle")
	var near_tower: Vector2 = Map.WATCHTOWERS.back() + Vector2(8, 4)
	check(Map.creep_site_is_clear(near_tower, 2.0, 0.0)
		and not Map.creep_site_is_clear(near_tower, 2.0, Camp.WATCHTOWER_RANGE),
		"A camp outside the ward is rejected if the nearest tower can cover its footprint")
	var house: Dictionary = town.decor.houses.back()
	var house_edge := Vector2(house.position[0], house.position[1]) + Vector2(1.9, 0).rotated(-deg_to_rad(float(house.yaw)))
	check(Map.creep_overlaps_building(house_edge, 0.65, house),
		"Rotated building clearance rejects a circle whose centre is outside the wall")
	var band_keys := ["count", "hp_mult", "elite_count", "materials", "rare_material_chance"]
	for index in range(1, Map.creep_rules.bands.size()):
		var previous: Dictionary = Map.creep_rules.bands[index - 1]
		var next: Dictionary = Map.creep_rules.bands[index]
		for key in band_keys:
			check(float(next[key]) > float(previous[key]), "Every farther band increases %s" % key)
	check(game.enemies.creep_opened.slice(0, 6).all(func(open): return open), "All meadow camps available before the first raid")
	check(not game.enemies.creep_opened.slice(6).has(true), "Fresh first prey progression gates distant camps")
	check(members(game, NEAR).is_empty() and game.enemies.creep_alive[NEAR] == 5,
		"An unvisited camp is occupied without spawning faraway actors")

	var near := visit(game, NEAR)
	var far := visit(game, FAR)
	check(near.size() == 5 and far.size() == 17, "The near and far meadow camps spawn their configured counts")
	check(near.all(func(foe): return not foe.elite) and far.filter(func(foe): return foe.elite).size() == 2,
		"The far camp adds exactly two elites")
	var close_boars := near.filter(func(foe): return foe.kind == "horn_boar" and not foe.elite)
	var far_boars := far.filter(func(foe): return foe.kind == "horn_boar" and not foe.elite)
	check(not close_boars.is_empty() and not far_boars.is_empty() and far_boars[0].max_hp > close_boars[0].max_hp,
		"The same ordinary species has more HP in the farther camp")
	for foe in far:
		check(Map.local(foe.home).distance_to(Map.CREEP_SPOTS[FAR]) + foe.radius <= Map.creep_footprint(FAR),
			"Each actual foe collider fits in its camp footprint")


func roll_between(low: float, high: float) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = 237
	for attempt in 100:
		var before := rng.state
		var value := rng.randf()
		if value >= low and value < high:
			return before
	push_error("Could not find the requested deterministic roll")
	return rng.state


func graded_rewards(game: Game) -> void:
	var near: Dictionary = Map.creep_sites[NEAR].band
	var far: Dictionary = Map.creep_sites[FAR].band
	var material_roll := roll_between(near.rare_material_chance, far.rare_material_chance)
	game.rng.state = material_roll
	game.enemies._reward_site(game, NEAR)
	check(game.profile.stock("slime_gel") == 1, "The nearest camp deposits its starting materials")
	check(game.profile.stock("rare_rune_fragment") == 0,
		"The roll misses the closest camp's rare material")
	game.rng.state = material_roll
	game.enemies._reward_site(game, FAR)
	check(game.profile.stock("briar_fang") == 3 and game.profile.stock("rare_rune_fragment") == 1,
		"The same material roll awards more common and a rare material farther out")


func save_fixture(game: Game) -> Dictionary:
	game.elapsed = 120.0
	var far := visit(game, FAR)
	for foe in far.slice(0, far.size() - 1):
		game.damage_enemy(foe, 100000.0, Vector3.ZERO)
	game.enemies.step(0.0, game)
	check(game.enemies.creep_alive[FAR] == 1 and game.enemies.creep_due[FAR] < 0.0,
		"The refill does not start even when only one camper is alive")
	var ingredient := game.profile.stock("briar_fang")
	game.damage_enemy(far.back(), 100000.0, Vector3.ZERO)
	Checkpoint.capture(game, 0)
	check(game.enemies.creep_alive[FAR] == 0 and is_equal_approx(game.enemies.creep_due[FAR], 360.0),
		"An autosave in the last kill's frame captures the correct refill deadline")
	var clear_materials := roundi(float(Map.creep_sites[FAR].band.materials) * game.waves.forage_share())
	check(clear_materials > 0 and game.profile.stock("briar_fang") == ingredient + clear_materials,
		"The last member grants the scaled camp materials once")
	var mid := visit(game, MID)
	game.damage_enemy(mid[0], 100000.0, Vector3.ZERO)
	mid[1].hp = 3.0
	var north := visit(game, NEAR)
	game.damage_enemy(north[0], 100000.0, Vector3.ZERO)
	north[1].hp = 7.0
	north[1].position += Vector3(0.5, 0.0, 0.75)
	check(members(game, MID).is_empty() and game.enemies.sleeping_members[MID].size() == 10,
		"Leaving the camp preserves the injured and removes only its live actors")
	game.elapsed = 170.0
	var state := Checkpoint.capture(game, 0)
	check(game.profile.save_expedition_checkpoint(state), "Write the real profile checkpoint")
	check(game.profile.stock("briar_fang") == ingredient + clear_materials, "Later ticks and saves cannot duplicate camp-clear loot")
	return state


func continue_and_refill(path: String) -> void:
	var game := field(path)
	var saved := Checkpoint.available(game.profile)
	check(game.mode == Game.Mode.START and not saved.is_empty(), "The serialized save exposes Continue")
	game.resume_expedition()
	check(game.mode == Game.Mode.PLAYING and game.elapsed == 170.0, "Continue restores the battle clock")
	var north := members(game, NEAR)
	var expected_position: Vector3 = saved.pack.foes.filter(func(row): return row.creep == NEAR and row.member == 1).front().position
	check(north.size() == 4 and north.any(func(foe): return foe.member == 1 and foe.hp == 7.0 and foe.position == expected_position),
		"The active camp keeps both casualties and the wounded member's exact position and HP")
	check(game.enemies.creep_due[FAR] == 360.0 and game.enemies.creep_refill_left(FAR, game.elapsed) == 190.0,
		"Continue keeps the remaining refill time and leaves the cleared camp empty")
	var mid := visit(game, MID)
	check(mid.size() == 10 and mid.any(func(foe): return foe.member == 1 and foe.hp == 3.0),
		"Visiting a dormant camp after Continue keeps its casualties and wounds")
	var ingredients := game.profile.stock("briar_fang")
	game.hero.position = Map.camp_world()
	game.elapsed = 359.99
	game.enemies.step(0.0, game)
	check(game.enemies.creep_alive[FAR] == 0 and members(game, FAR).is_empty(), "Far camp stays empty just before the deadline")
	game.elapsed = 360.0
	game.enemies.step(0.0, game)
	check(game.enemies.creep_due[FAR] < 0.0 and game.enemies.creep_alive[FAR] == 17 and members(game, FAR).is_empty(),
		"At 240 game seconds a remote camp becomes occupied before its foes stream in")
	var far := visit(game, FAR)
	check(far.size() == 17 and far.all(func(foe): return foe.hp == foe.max_hp), "A refilled camp streams a fresh full-strength roster")
	check(game.profile.stock("briar_fang") == ingredients, "Refilling and returning grant no extra loot")
	game.free()


func legacy_checkpoint(path: String, state: Dictionary) -> void:
	var old := state.duplicate(true)
	old.pack.erase("site_ids")
	# Before camps, the checkpoint could omit active foothill enemies and used numeric dormant HP.
	old.pack.foes = old.pack.foes.filter(func(row): return row.creep != NEAR)
	old.pack.dormant[MID] = {1: 3.0}
	var profile := Profile.new(path)
	check(profile.save_expedition_checkpoint(old), "Write a legacy checkpoint without named camp IDs")
	var game := field(path)
	game.resume_expedition()
	check(game.mode == Game.Mode.PLAYING and game.enemies.creep_due[FAR] == 360.0,
		"Legacy positional checkpoint data keeps a saved cooldown")
	var mid := visit(game, MID)
	check(mid.size() == 1 and mid[0].member == 1 and mid[0].hp == 3.0, "Legacy numeric dormant HP restores at the same site")
	game.free()


func run() -> void:
	var scratch := Scratch.create("c21-camps")
	var path := scratch + "village.json"
	var game := field(path)
	layout_and_grade(game)
	graded_rewards(game)
	var state := save_fixture(game)
	game.free()
	paused = false
	continue_and_refill(path)
	legacy_checkpoint(scratch + "legacy.json", state)
	Scratch.clear(scratch)
	print("M1-C21 camps checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

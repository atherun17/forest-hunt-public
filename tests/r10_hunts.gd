extends SceneTree

const Game := preload("res://game.gd")
const Enemies := preload("res://enemies.gd")
const FieldMap := preload("res://field_map.gd")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")

var fails := 0
var checks := 0


func _initialize() -> void:
	call_deferred("run")


func check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		fails += 1
		push_error(label)


func fresh(scratch: String, tag: String) -> Game:
	Game.launch_next_run = true
	Game.selected_difficulty = "normal"
	var g := Game.new()
	g.profile = Profile.new(scratch + tag + ".json", true)
	g.profile.set_regions_for_testing(3)
	g.audio.playback_enabled = false
	root.add_child(g)
	g.set_physics_process(false)
	g.invulnerable = 9999.0
	g.rng.seed = 1921
	g.enemies.wild_rng.seed = 1921
	g.waves._build_plan()
	return g


func wilds(g: Game) -> Array:
	return g.pack.filter(func(f): return f is Enemies.Foe and f.wild)


# See each newly created hunter at the exact end of its spawn tick, before it can move.
func sample(g: Game, uv: Vector2, seconds: float) -> Dictionary:
	g.hero.position = FieldMap.world(uv)
	g.camera.position = g.field_camera_target(g.hero.position)
	g.camera.force_update_transform()
	var seen := {}
	for f in wilds(g):
		seen[f.get_instance_id()] = true
	var initial := seen.size()
	var total_hp := 0.0
	var total_damage := 0.0
	var total_xp := 0.0
	var total_material := 0.0
	var valid := true
	for _tick in roundi(seconds / .1):
		g.enemies.step(.1, g)
		for f in wilds(g):
			var id: int = f.get_instance_id()
			if seen.has(id):
				continue
			seen[id] = true
			var at: Vector2 = FieldMap.local(f.position)
			var gap := at.distance_to(uv)
			valid = valid and gap >= 18.0 and gap <= 22.01 and FieldMap.inside(f.position, .99)
			valid = valid and f.goal == &"hero" and f.spawn_gate == -1
			for site in FieldMap.CREEP_SPOTS + FieldMap.CHIEF_DENS + [FieldMap.LAIR]:
				valid = valid and at.distance_to(site) >= 5.0
			var base: Dictionary = g.enemies_data[f.kind]
			total_hp += f.hp / float(base.hp)
			total_damage += float(f.stats.melee_damage) / float(base.melee_damage)
			total_xp += float(f.xp) / float(base.xp_drop)
			total_material += f.wild_material_chance
	check(valid, "New wild hunters spawn 18..22 m from the hero inside the field and outside site centres")
	var spawned := seen.size() - initial
	var n := maxi(1, spawned)
	return {"count": spawned, "hp": total_hp / n, "damage": total_damage / n, "xp": total_xp / n, "material": total_material / n}


func counts_by_tick(g: Game) -> Array:
	g.elapsed = 29.9
	g.waves.call_next()
	var result := []
	for tick in 65:
		g.waves.step(0.1)
		if tick % 5 == 0 or tick == 64:
			result.append(g.waves.wave_alive())
	return result


func test_wilds(scratch: String) -> void:
	var g := fresh(scratch, "baseline")
	var baseline := counts_by_tick(g)
	g.free()
	g = fresh(scratch, "wild")
	var near := sample(g, Vector2(40, 0), 8.0)
	var mid := sample(g, Vector2(100, 0), 8.0)
	g.hero.position = FieldMap.world(Vector2.ZERO)
	g.enemies.step(.1, g)
	var far := sample(g, Vector2(190, 0), 8.0)
	check(near.count == 0 and mid.count > 0 and far.count > mid.count, "8 s rates grow with radius: %s %s %s" % [near.count, mid.count, far.count])
	check(far.hp > mid.hp and far.damage > mid.damage and far.material > mid.material, "Health, damage and material yield grow with radius")
	check(mid.xp > .5 and mid.xp < 6.5 and far.xp > mid.xp and far.xp < 9.0, "Field hunter XP is above wave XP but below the local camps")
	sample(g, Vector2(190, 0), 32.0)
	check(wilds(g).size() == 40 and g.enemies.wave_alive_count(g) == 0, "40 living wilds occupy zero wave slots")
	var f = wilds(g)[0]
	var before: float = f.hp
	g.enemies.apply_reinforcement(g, 1)
	check(f.hp == before, "Wave reinforcement excludes wilds")
	# Fill the shared budget with legitimate site actors, then make the director emit Wave 1.
	while g.pack.size() < Enemies.ACTIVE_FOE_BUDGET:
		var filler = g.enemies._spawn(g, "horn_boar", false, FieldMap.lair_world())
		filler.creep = 0
	var loaded := counts_by_tick(g)
	check(loaded == baseline and int(loaded.back()) == 12, "A full roster with 40 wilds leaves wave count and burst timing unchanged")
	check(g.pack.size() == Enemies.ACTIVE_FOE_BUDGET and wilds(g).size() == 28, "Incoming wave reclaims wild slots at the shared budget")
	var kills := g.kills
	var gems := g.field.gems.size()
	var inventory := g.inventory.duplicate()
	g.hero.position = FieldMap.world(Vector2.ZERO)
	g.enemies.step(.1, g)
	check(wilds(g).is_empty() and g.kills == kills and g.field.gems.size() == gems and g.inventory == inventory, "Recall quietly removes distant hunters without rewards")
	print("HUNTERS 8 s at 40/100/190 m: %d/%d/%d; HP %.2f/%.2f, damage %.2f/%.2f, XP %.2f/%.2f; full-roster wave: %s" % [near.count, mid.count, far.count, mid.hp, far.hp, mid.damage, far.damage, mid.xp, far.xp, loaded])
	g.free()
	g = fresh(scratch, "corner")
	# At a corner the camera no longer follows one-to-one; there must still be valid off-screen spawns.
	var corner := sample(g, Vector2(197, 197), 4.0)
	check(corner.count > 0, "Corner still has off-screen spawns")
	g.hero.position = FieldMap.world(Vector2(53, 0))
	f = wilds(g)[0] if not wilds(g).is_empty() else null
	if f != null:
		f.position = FieldMap.world(Vector2(54, 0))
		g.enemies.step(.1, g)
		check(not g.pack.has(f), "Wild entering the 55 m refuge despawns even when beside the hero")
	g.free()


func test_phone_corners(scratch: String) -> void:
	var old_size := root.size
	var old_scale := root.content_scale_size
	root.size = Vector2i(1600, 720)
	root.content_scale_size = root.size
	await process_frame
	var g := fresh(scratch, "phone_corners")
	var viewport := g.get_viewport().get_visible_rect()
	check(is_equal_approx(viewport.size.aspect(), 20.0 / 9.0), "20:9 test viewport is active")
	var bounds := FieldMap.BOUNDS.grow(-1.0)
	for zoom in [Game.Waves.rules.day_clock.camera_height, Game.Waves.rules.day_clock.camera_wide_height]:
		for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
			g.hero.position = FieldMap.camp_world()
			g.enemies.step(.1, g)
			var uv: Vector2 = FieldMap.CENTER + corner * (FieldMap.HALF - Vector2.ONE * FieldMap.HERO_MARGIN)
			g.hero.position = FieldMap.world(uv)
			g.camera.size = zoom
			g.camera.position = g.field_camera_target(g.hero.position)
			g.camera.force_update_transform()
			# Independent projection of ground points onto actual viewport pixels.
			# Measure the nearest reachable screen edge to within one decimetre.
			var shortest := INF
			for normal in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
				for tenth in range(180, 351):
					var probe: Vector2 = (uv + normal * (tenth * .1)).clamp(bounds.position, bounds.end)
					if not viewport.has_point(g.camera.unproject_position(FieldMap.world(probe))):
						shortest = minf(shortest, probe.distance_to(uv))
						break
			var seen := {}
			var shortest_spawn := INF
			var longest_spawn := 0.0
			var all_outside := true
			for _tick in 41:
				g.enemies.step(.1, g)
				for f in wilds(g):
					if seen.has(f):
						continue
					seen[f] = true
					var gap: float = f.position.distance_to(g.hero.position)
					shortest_spawn = minf(shortest_spawn, gap)
					longest_spawn = maxf(longest_spawn, gap)
					all_outside = all_outside and FieldMap.inside(f.position, .99) and not viewport.has_point(g.camera.unproject_position(f.position))
			check(seen.size() == 10 and all_outside, "10 hunters in 4.1 s outside the live %s m camera at %s" % [zoom, uv])
			check(shortest < Enemies.WILD_LEASH_M and shortest_spawn >= 18 and longest_spawn <= maxf(22.01, shortest + .20), "Only exceed 22 m when necessary; nearest=%.2f, spawned=%.2f..%.2f" % [shortest, shortest_spawn, longest_spawn])
			print("PHONE CORNER %s zoom %.1f: %d hunters, nearest offscreen %.2f m, spawned %.2f..%.2f m" % [uv, zoom, seen.size(), shortest, shortest_spawn, longest_spawn])
	g.free()
	root.size = old_size
	root.content_scale_size = old_scale
	await process_frame


func test_sites(scratch: String) -> void:
	var g := fresh(scratch, "sites")
	for spot in range(FieldMap.INNER_SPOT_COUNT, FieldMap.CREEP_SPOTS.size()):
		check(g.enemies.creep_opened[spot], "Outer hunting grounds are open during preparation")
	var outer := FieldMap.INNER_SPOT_COUNT
	var capacity := FieldMap.hunt_count(outer)
	g.hero.position = FieldMap.world(FieldMap.CREEP_SPOTS[outer])
	g.enemies.step(.01, g)
	var pack := g.pack.filter(func(f): return f.creep == outer)
	check(pack.size() == capacity, "Approaching materializes the whole hunting pack")
	g.damage_enemy(pack[0], 10000, Vector3.ZERO)
	pack[1].hp = 3.0
	g.hero.position = FieldMap.world(Vector2.ZERO)
	g.enemies.step(.01, g)
	check(g.pack.all(func(f): return f.creep != outer), "Remote hunting grounds cost zero actors")
	g.hero.position = FieldMap.world(FieldMap.CREEP_SPOTS[outer])
	g.enemies.step(.01, g)
	pack = g.pack.filter(func(f): return f.creep == outer)
	check(pack.size() == capacity - 1 and pack.any(func(f): return f.hp == 3.0), "Returning preserves losses and wounded members")
	for f in pack:
		g.damage_enemy(f, 10000, Vector3.ZERO)
	g.enemies.step(.01, g)
	check(is_equal_approx(g.enemies.creep_due[outer], g.elapsed + 240.0), "Cleared outer ground returns after 240 s")
	g.elapsed += 240.0
	g.enemies.step(.01, g)
	check(g.enemies.creep_alive[outer] == capacity, "Outer ground refills on time")
	for i in FieldMap.CHIEF_DENS.size():
		var banners := []
		var capture := func(key: String, sub: String): banners.append([key, sub])
		g.enemies.den_banner.connect(capture)
		g.hero.position = FieldMap.world(FieldMap.CHIEF_DENS[i])
		g.enemies.step(.01, g)
		g.enemies.step(.01, g)
		var den := g.pack.filter(func(f): return f.den == i)
		var chiefs := den.filter(func(f): return f.den_chief)
		check(den.size() == 5 and chiefs.size() == 1, "Den %d contains one chief and four guards" % i)
		if chiefs.size() != 1:
			continue
		var chief = chiefs[0]
		var base: Dictionary = g.enemies_data[chief.kind]
		check(chief.kind == Enemies.DEN_KINDS[i] and chief.elite and chief.ring != null and is_equal_approx(chief.radius, base.collider_radius_m * 1.6), "Named den has the correct model, 1.6 scale and gold ring")
		check(chief.hp > base.hp * 3.6 and chief.stats.contact_damage > base.melee_damage * 2.2, "Chief exceeds a tier-5 beast's HP and damage")
		g.waves.forage_kills = 0
		var gems := g.field.gems.size()
		var frags := int(g.inventory.get("rare_rune_fragment", 0))
		g.damage_enemy(chief, 10000, Vector3.ZERO)
		check(g.field.gems.size() >= gems + 6 and int(g.inventory.get("rare_rune_fragment", 0)) >= frags + 7, "Chief immediately rewards gems and 7 fragments")
		check(banners == [[Enemies.DEN_NAMES[i], ""], [Enemies.DEN_NAMES[i], "encounter.den_defeated"]], "Existing named banner announces arrival and defeat")
		g.hero.position = FieldMap.world(Vector2.ZERO)
		g.enemies.step(.01, g)
		g.elapsed += 119
		g.hero.position = FieldMap.world(FieldMap.CHIEF_DENS[i])
		g.enemies.step(.01, g)
		check(g.pack.filter(func(f): return f.den == i).size() == 4 and g.enemies.den_respawn_at(i) > g.elapsed, "Surviving guards persist but chief waits the full cooldown")
		g.elapsed += 1.01
		g.enemies.step(.01, g)
		check(g.pack.filter(func(f): return f.den == i and f.den_chief).size() == 1 and g.enemies.den_respawn_at(i) < 0, "Den chief returns after 120 s without requiring guard kills")
		g.enemies.den_banner.disconnect(capture)
	g.free()


func run() -> void:
	var scratch := Scratch.create("r10-hunts")
	test_wilds(scratch)
	await test_phone_corners(scratch)
	test_sites(scratch)
	Scratch.clear(scratch)
	print("R10_HUNTS checks=%d fails=%d" % [checks, fails])
	quit(1 if fails else 0)

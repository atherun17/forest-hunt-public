extends SceneTree

const Game := preload("res://game.gd")
const Scratch := preload("test_scratch.gd")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		failures += 1


func run() -> void:
	var scratch := Scratch.create("brent-lifecycle")
	var save := scratch.path_join("village.json")
	var arena := Game.new()
	arena.profile = Game.Profile.new(save)
	arena.audio.playback_enabled = false
	root.add_child(arena)
	arena.set_physics_process(false)
	var world: Array = [arena.forest, arena.field, arena.hero, arena.figure, arena.camera, arena.camp, arena.town]
	check(arena.mode == Game.Mode.PLAYING and arena.town.near_id() == "guild" and not arena.night, "A new hero arrives at the daylight guild")
	check(root.get_camera_3d() == arena.camera and arena.town.hero == arena.hero, "The town uses the field hero and camera")
	check(absf(arena.forest.gate_leaves[0].rotation.y) > 1.5, "The northeast gate opens with the field")
	var gate := Game.FieldMap.world(Game.FieldMap.RAID_GATE)
	check(arena._hero_field_position(gate).is_equal_approx(gate), "The entrance is traversable throughout the run")
	# A late normal raider still chips the hearth after a major raid has started.
	arena.waves.wave = 5
	var start_hp: float = arena.camp.hp
	var damage: float = 100.0 * arena.enemy_damage_mult()
	arena.camp.take_damage(100.0, Vector3.ZERO, 4)
	check(is_equal_approx(start_hp - arena.camp.hp, damage * float(Game.Waves.rules.hearth.normal_raid_strike_mult)), "A surviving normal raider deals chip damage")
	start_hp = arena.camp.hp
	arena.camp.take_damage(100.0, Vector3.ZERO, 5)
	check(is_equal_approx(start_hp - arena.camp.hp, damage * float(Game.Waves.rules.hearth.big_raid_strike_mult)), "Major raiders retain their own siege scale")
	arena.waves.wave = 0
	arena.camp.reset_defenses()
	check(arena._hero_field_position(gate).is_equal_approx(gate), "The opened entrance frees the raid road")
	check(absf(arena.forest.gate_leaves[0].rotation.y) > 1.5, "Departure opens the physical northeast gate")
	for site in arena.town.places:
		if site == "hearth":
			continue
		var point: Array = arena.town.places[site].npc.position
		arena.hero.position = Game.FieldMap.world(Vector2(point[0], point[1]))
		arena.open_visit(site)
		check(arena.hub.visible and paused, "Facilities pause ongoing combat: " + site)
		arena.close_visit()
	var hearth: Array = arena.town.map.arrivals.hearth
	arena.hero.position = Game.FieldMap.world(Vector2(hearth[0], hearth[1]))
	arena.open_visit("hearth")
	check(arena.hub.visible and arena.hub.visited_place == "hearth" and paused, "The physical hearth opens during an expedition")
	arena.hub._back()
	check(not arena.hub.visible and not paused and arena.mode == Game.Mode.PLAYING, "Closing the hearth resumes the same expedition")
	arena.level = 4
	arena.xp = 17
	arena.kills = 3
	arena.levels = {"dagger": 2}
	arena.inventory = {"slime_gel": 3}
	arena.field.drop(arena.hero.position, 15)
	var foe = arena.enemies._spawn(arena, "horn_boar")
	arena.camp.bolt_target = foe
	arena.camp.bolt.show()
	arena.awaken.refresh()
	arena.rig.add_trauma(0.8)
	arena.toast("ui.hud.recall_done")
	arena.camp.take_damage(5)
	arena.camp.spend_health(1.0)
	check(arena.has_result and paused, "Wardstone destruction ends the run")
	arena.restart()
	check(not arena.night and arena.day == 1 and arena.town.near_id() == "guild", "Closing results starts day one by the guild")
	check(arena.field.gems.is_empty() and not arena.pack.has(foe) and arena.camp.bolt_target == null and not arena.camp.bolt.visible, "Old foes, gems and defense projectiles leave the walking town")
	check(arena.hit_pop.live_count() == 0 and arena.rig.trauma == 0.0, "Combat effects leave the walking town")
	var count := arena.profile.settled_expeditions()
	arena.restart()
	check(count == arena.profile.settled_expeditions(), "A repeat restart click does not count a second result")
	check(world == [arena.forest, arena.field, arena.hero, arena.figure, arena.camera, arena.camp, arena.town], "Two runs and a night in town retain the original scene objects")
	check(arena.mode == Game.Mode.PLAYING and arena.level == 1 and arena.xp == 0 and arena.kills == 0 and arena.levels.is_empty() and arena.inventory.is_empty(), "A consecutive departure begins with a clean build and inventory")
	check(arena.waves.wave == 0 and arena.clock == 0.0 and arena.camp.hp == arena.camp.max_hp and arena.awaken.rage == 0.0, "The new raid, defenses and rage start fresh")
	check(not arena.has_result and arena.hud.materials.is_empty() and arena.hud.toast_text.is_empty() and arena.checkpoint_offer.is_empty(), "Result UI, toast and checkpoint state do not cross runs")
	arena.free()
	Scratch.clear(scratch)
	print("m2_brent_expeditions failures=", failures)
	quit(int(failures > 0))

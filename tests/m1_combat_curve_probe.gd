extends RefCounted
## Single-weapon combat in a separate fresh meadow, using the natural run's build.

const Combat := preload("res://combat.gd")
const ManualBlade := preload("res://manual_blade.gd")
const Trace := preload("m1_combat_curve_trace.gd")
const DELTA := 1.0 / 60.0
const CHECKPOINTS := [60, 360, 610]
const KINDS := ["charging_stag", "briar_wolf", "horn_boar"]
const WEAPONS := ["blade", "ancient_lightning"]


static func capture(game, checkpoints: Dictionary) -> void:
	for second: int in CHECKPOINTS:
		if game.clock >= second - 0.000001 and not checkpoints.has(second):
			checkpoints[second] = {"time": game.combat_curve.times(), "level": game.level,
				"build": game.levels.duplicate(), "wave": game.waves.wave,
				"reinforced_tier": game.waves.reinforce_tier}


static func run(game, checkpoints: Dictionary, encounter_seed: int) -> Array:
	var results: Array = []
	var blade_tuning: Dictionary = game.blade.tuning
	game.set_physics_process(false)
	for resident in game.pack.duplicate():
		game.pack.erase(resident)
		game.enemies.forget(resident)
		resident.queue_free()
	for second: int in CHECKPOINTS:
		if not checkpoints.has(second):
			results.append({"fixture_s": second, "result": "fixture_not_reached"})
			continue
		var fixture: Dictionary = checkpoints[second]
		for weapon: String in WEAPONS:
			if weapon == "ancient_lightning" and not fixture.build.has(weapon):
				results.append({"fixture_s": second, "weapon": weapon, "result": "weapon_not_equipped"})
				continue
			for index in KINDS.size():
				# Preserve the pilot's passives and only allow the selected weapon to fire.
				game.level = fixture.level
				game.levels = fixture.build.duplicate()
				for id in game.weapons:
					if id != weapon:
						game.levels.erase(id)
				game.rebuild_modifiers()
				game.waves.wave = fixture.wave
				game.waves.reinforce_tier = fixture.reinforced_tier
				game.waves.real_time = 0.0
				game.elapsed = fixture.time[1]
				game.sim_tick = 0
				game.combat.free()
				game.combat = Combat.new()
				game.add_child(game.combat)
				game.blade = ManualBlade.new()
				game.blade.tuning = blade_tuning
				game.combat_curve = Trace.new(game)
				var sample_seed := encounter_seed * 1000 + second + index
				game.rng.seed = sample_seed
				seed(sample_seed)
				var foe = game.enemies._spawn(game, KINDS[index], false, game.hero.position + Vector3.FORWARD * 1.2)
				game.enemies._apply_wave_strength(game, foe)
				for tick in 1800:
					if foe.hp <= 0.0:
						break
					game.sim_tick = tick
					game.waves.real_time = (tick + 1) * DELTA
					if weapon == "blade":
						game.blade.step(DELTA, game, Vector3.ZERO, true)
					game.combat.step(DELTA, game)
				var actor: Dictionary = game.combat_curve.actors[0]
				for hit: Array in actor.hits:
					assert(hit[3] == weapon)
				results.append({"fixture_s": second, "weapon": weapon, "kind": KINDS[index],
					"seed": sample_seed, "fixture": fixture, "enemy": actor,
					"result": "defeat" if actor.has("defeat") else "unfinished"})
				if not foe.is_queued_for_deletion():
					game.pack.erase(foe)
					game.enemies.forget(foe)
					foe.queue_free()
	return results

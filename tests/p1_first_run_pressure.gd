extends SceneTree

const Arena := preload("res://game.gd")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var game := Arena.new()
	var scratch := Scratch.create("p1-first-pressure")
	game.profile = Profile.new(scratch + "launch.json")
	Arena.launch_next_run = true
	root.add_child(game)
	game.set_physics_process(false)
	var failures := 0
	for tier in game.difficulty_tiers():
		game.profile = Profile.new(scratch + tier.id + ".json")
		game.profile.remember_difficulty(tier.id)
		var base := float(tier.enemy_damage_mult)
		var late := float(tier.first_expedition_late_damage_mult)
		if late <= 0.0 or late >= 1.0:
			failures += 1
		var strength := [1.0, 0.60, 0.30, 0.0, 0.0]
		for index in strength.size():
			game.apply_difficulty(tier.id)
			for wave in range(1, 11):
				game.waves.wave = wave
				var ramp := clampf((wave - 3.0) / 3.0, 0.0, 1.0)
				var expected := base * lerpf(1.0, late, ramp * strength[index])
				if not is_equal_approx(game.enemy_damage_mult(), expected):
					push_error("%s expedition %d wave %d: %.4f != %.4f" % [tier.id, index + 1, wave, game.enemy_damage_mult(), expected])
					failures += 1
			var saved: bool = game.profile.complete_run(true, "meadow")
			if not saved or game.profile.settled_expeditions() != index + 1:
				push_error("Expedition settlement did not advance the pressure fixture")
				failures += 1
	game.free()
	Scratch.clear(scratch)
	print("p1_first_run_pressure failures=%d" % failures)
	quit(0 if failures == 0 else 1)

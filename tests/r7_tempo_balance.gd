extends SceneTree

# Seeded auto-play with the shared novice pilot (progression_pilot.gd): the hero is immortal so the
# fight length is measured on the real 3:00 / 6:00 build, not on how long the pilot survives.
# Run from proto with --headless --fixed-fps 60 --script ../tests/r7_tempo_balance.gd
const Game := preload("res://game.gd")
const Bosses := preload("res://bosses.gd")
const Profile := preload("res://village_profile.gd")
const Enemies := preload("res://enemies.gd")
const Pilot := preload("progression_pilot.gd")
const Scratch := preload("test_scratch.gd")
const DELTA := 1.0 / 60.0
var checks := 0
var fails := 0

class SeededEnemies extends Enemies:
	func _ready() -> void:
		get_parent().rng.seed = 1911

class Measured extends Game:
	var marks := {}

	func record_event(kind: String, id: String) -> void:
		if kind in ["mini_spawn", "mini_kill", "boss_spawn", "boss_kill"]:
			marks[kind] = {"t": elapsed, "level": level, "build": levels.duplicate()}
		super(kind, id)

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		push_error(message)

func _initialize() -> void:
	call_deferred("run")

func duel(kind: String, spec: Dictionary, bracelet_scale: float) -> Dictionary:
	var scratch := Scratch.create("r7-tempo-duel-" + kind)
	var game := Measured.new()
	game.profile = Profile.new(scratch + "save.json")
	Game.launch_next_run = true
	root.add_child(game)
	game.set_physics_process(false)
	game.rng.seed = 1911
	for foe in game.pack.duplicate():
		foe.queue_free()
	game.pack.clear()
	game.levels = spec.levels.duplicate()
	game.combat_rules.boss_bracelet_damage_multiplier = bracelet_scale
	game.rebuild_modifiers()
	game.elapsed = float(spec.t)
	if kind == "boss":
		game.bosses.spawned[game.bosses.encounters.minibosses[0].id] = true
		game.bosses.trigger_final_boss(game)
	game.bosses.step(0.0, game)
	var core = game.bosses.active[0]
	var seconds := 0.0
	var combat_seconds := 0.0
	while game.bosses.active.has(core) and seconds < 400.0:
		if core.retreat == Bosses.Retreat.FIGHTING:
			combat_seconds += DELTA
		var target = core
		for part in core.parts:
			if part.hp > 0:
				target = part
				break
		game.hero.position = target.position + Vector3(0, 0, 2.4)
		game.camera.position = game.field_camera_target(game.hero.position)
		var aim: Vector3 = target.position - game.hero.position
		game.heading = atan2(aim.x, aim.z)
		game.elapsed += DELTA
		game.bosses.step(DELTA, game)
		game.combat.step(DELTA, game)
		seconds += DELTA
		if fmod(seconds, 10.0) < DELTA:
			await process_frame
	var defeated: bool = not game.bosses.active.has(core)
	game.free()
	return {"total": seconds, "combat": combat_seconds, "defeated": defeated}


func run() -> void:
	seed(1911)
	var scratch := Scratch.create("r7-tempo-balance")
	var game := Measured.new()
	game.profile = Profile.new(scratch + "save.json")
	var seeded := SeededEnemies.new()
	game.enemies.free()
	game.enemies = seeded
	Game.launch_next_run = true
	root.add_child(game)
	game.set_physics_process(false)
	game.combat_cue.connect(func(_cue): pass)
	var manual := not ("--auto-only" in OS.get_cmdline_user_args())
	if manual:
		Input.action_press("attack")
	var ticks := 0
	while not game.has_result and game.elapsed < 900.0 and not game.marks.has("boss_kill"):
		game.hp = game.max_hp
		if game.mode == Game.Mode.CHOOSING:
			Input.action_release("attack")
			Pilot.choose_card(game)
			game.blade.suppress_until = Time.get_ticks_msec()
			if manual:
				Input.action_press("attack")
			continue
		if game.mode != Game.Mode.PLAYING:
			break
		if ticks % 6 == 0:
			# Answer raids between tracks so the expedition exercises the final encounter.
			Pilot.combat_drive(game, true)
		game.step_simulation(DELTA)
		ticks += 1
		if ticks % 60 == 0:
			await process_frame
	Input.action_release("attack")
	Pilot.release_actions()
	var m: Dictionary = game.marks
	var cleared: bool = game.hunt_complete and not game.has_result and m.has("boss_kill") and game.elapsed >= 600.0 and game.elapsed <= 900.0
	check(cleared, "pilot defeats the prey in the original hunt window and the run continues")
	print("BALANCE end t=%.1f level=%d result=%s clear=%s marks=%s" % [game.elapsed, game.level, game.has_result, cleared, m.keys()])
	for kind in ["mini", "boss"]:
		var spawn: Dictionary = m.get(kind + "_spawn", {})
		var kill: Dictionary = m.get(kind + "_kill", {})
		if spawn.is_empty() or kill.is_empty():
			check(false, kind + " spawned and died")
			continue
		print("BALANCE %s spawn=%.1fs hero_level=%d build=%s kill_seconds=%.2f" % [kind, spawn.t, spawn.level, spawn.build, kill.t - spawn.t])
	game.free()
	# Fixed builds (what the pilot reaches by 3:00 / 6:00), auto weapons only, hero parked 2.4 m
	# from the target and immortal; deterministic, so the numbers are pinned.
	var builds := {
		"mini": {"t": 180.0, "levels": {"dagger": 2, "sylph_flame": 2, "orb": 1, "ancient_plate": 1, "feather": 1, "weakspot_insight": 1}, "lo": 25.0, "hi": 45.0},
		"boss": {"t": 360.0, "levels": {"dagger": 3, "sylph_flame": 4, "orb": 2, "ancient_lightning": 3, "ancient_plate": 1, "feather": 1, "weakspot_insight": 1, "hunters_pouch": 1}, "lo": 40.0, "hi": 150.0},
	}
	for kind: String in builds:
		var spec: Dictionary = builds[kind]
		# Keep the original bounds on the original bracelet rule and measure C19 separately.
		var legacy := await duel(kind, spec, 1.0)
		check(legacy.defeated and legacy.combat >= spec.lo and legacy.combat <= spec.hi,
			"%s dies in %.0f-%.0f combat seconds under the 1.0 bracelet rule (%.1f)" % [kind, spec.lo, spec.hi, legacy.combat])
		var scale := float(Game.Waves.rules.combat.boss_bracelet_damage_multiplier)
		var current := await duel(kind, spec, scale)
		print("BALANCE fixed %s build=%s legacy_combat=%.2f scale=%.2f current_combat=%.2f current_total=%.2f" %
			[kind, spec.levels, legacy.combat, scale, current.combat, current.total])
		check(current.defeated and current.combat > legacy.combat,
			"%s bracelet-only fight takes longer with the C19 boss resistance" % kind)
		if kind == "boss":
			check(current.total > current.combat, "the fixed Borg duel includes a completed pursuit")
	print("r7_tempo_balance checks=%d failures=%d" % [checks, fails])
	quit(1 if fails > 0 else 0)

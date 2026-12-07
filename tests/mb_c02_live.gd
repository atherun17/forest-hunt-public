extends SceneTree

const Game := preload("res://game.gd")
const Checkpoint := preload("res://expedition_checkpoint.gd")
const Scratch := preload("test_scratch.gd")

var events: Array[Dictionary] = []
var failures := 0
var checks := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func record(event: Dictionary, phase: String) -> void:
	var snapshot := event.duplicate()
	snapshot.phase = phase
	events.append(snapshot)


func single_hit(source: int, target: int, effect: String, hp_lost: float) -> void:
	check(events.size() == 3, "%s event count %d" % [effect, events.size()])
	if events.size() != 3:
		return
	check(events[0].phase == "before_hit" and events[1].phase == "before_receive" and events[2].phase == "after_damage", effect + " event order")
	for ev in events:
		check(ev.source_id == source and ev.target_id == target and ev.effect_id == effect, effect + " combat identity")
		check(ev.sequence == events[0].sequence, effect + " single sequence number")
	check(is_equal_approx(events[2].actual, hp_lost) and hp_lost > 0, effect + " HP difference matches applied result")


func run() -> void:
	var scratch := Scratch.create("mb-c02-live")
	Game.launch_next_run = true
	var game: Game = preload("res://main.tscn").instantiate()
	game.profile = Game.Profile.new(scratch.path_join("save.json"))
	game.words = Game.VillageText.new("en")
	game.audio.playback_enabled = false
	root.add_child(game)
	if game.mode == game.Mode.PICK_WEAPON:
		game.form_ui._pick_weapon("sword")
	game.hud.focus_pause_ready = false
	game.set_physics_process(false)
	game.set_process(false)
	game.settle_frames = 0
	game.profile.set_auto_blade(false)
	game.defaults.crit_chance = 0.0
	game.rng.seed = 279
	game.hero.position = Game.FieldMap.world(Vector2(23, -12))
	for existing in game.pack.duplicate():
		if existing is Game.Enemies.Foe:
			game.enemies._remove_quietly(game, existing)
	var foe := game.enemies._spawn(game, "charging_stag", false, game.hero.position + Vector3.BACK)
	foe.hp = 300.0
	foe.max_hp = 300.0
	var foe_id := game._combat_unit_id(foe)
	check(foe_id >= 2, "spawned enemy has its own ID")
	game.combat_core.before_hit.connect(record.bind("before_hit"))
	game.combat_core.before_receive.connect(record.bind("before_receive"))
	game.combat_core.after_damage.connect(record.bind("after_damage"))

	game.damage_enemy(foe, 10.0, Vector3.ZERO, 1.0, false, false)
	check(is_equal_approx(foe.hp, 290.0), "ordinary attack changes HP once")
	single_hit(1, foe_id, "bracelet", 300.0 - foe.hp)

	events.clear()
	var previous := foe.hp
	game.blade._strike(game, false, foe)
	game.combat._advance_cuts(0.16, game)
	game.blade.interrupt(game)
	single_hit(1, foe_id, "blade_1", previous - foe.hp)

	events.clear()
	previous = foe.hp
	game.defaults.crit_chance = 1.0
	game.damage_enemy(foe, 10.0, Vector3.ZERO, 1.0, false, false)
	single_hit(1, foe_id, "bracelet", previous - foe.hp)
	check(events.back().get("critical", false), "existing skill crits survive the adapter")
	game.defaults.crit_chance = 0.0

	events.clear()
	previous = foe.hp
	game.damage_from_field(foe, 5.0, Vector3.ZERO, "wardstone", 0)
	single_hit(0, foe_id, "wardstone", previous - foe.hp)

	events.clear()
	previous = game.hp
	game.invulnerable = 0
	game.take_damage(10.0, foe)
	single_hit(foe_id, 1, "enemy_attack", previous - game.hp)
	events.clear()
	previous = game.hp
	game.take_damage(10.0, foe)
	check(game.hp == previous and events.size() == 1 and events[0].phase == "before_hit", "invulnerability declares an attempt without a wound")

	foe.raid_wave = 1
	var saved := Checkpoint.capture(game, 1)
	var sequence := game.combat_core.sequence
	game.combat_core.sequence += 100
	game.combat_core.tick += 100
	Checkpoint.restore(game, saved)
	check(game.combat_core.tick == int(saved.mb_combat.tick) and game.combat_core.sequence == sequence, "checkpoint restores combat cursor")
	check(game.combat_core.seed_value == game.rng.seed, "checkpoint restores combat seed")
	var has_id := false
	for restored in game.pack:
		if game._combat_unit_id(restored) == foe_id:
			has_id = true
	check(has_id, "checkpoint preserves live target ID")

	var legacy := saved.duplicate(true)
	legacy.erase("mb_combat")
	for row: Dictionary in legacy.pack.foes:
		row.erase("gear_target_id")
	var legacy_foe: Dictionary = legacy.pack.foes.front().duplicate(true)
	legacy_foe.gear_target_id = -1
	legacy.pack.foes.append(legacy_foe)
	Checkpoint.restore(game, legacy)
	check(game.combat_core.sequence == 0, "legacy checkpoint starts a new event sequence")
	var next_id: int = game.enemies.serial + 2
	var identities := {}
	for restored in game.pack:
		var restored_id := game._combat_unit_id(restored)
		check(restored_id >= 2 and not identities.has(restored_id), "legacy foe has a distinct non-player ID")
		identities[restored_id] = true
		check(restored_id != next_id, "migrated IDs stay reserved for the next spawn")

	paused = false
	game.free()
	Scratch.clear(scratch)
	print("mb_c02_live checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))

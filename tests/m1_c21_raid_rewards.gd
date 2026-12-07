extends SceneTree

const Game := preload("res://game.gd")
const FieldMap := preload("res://field_map.gd")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")
var failures := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func _initialize() -> void:
	run.call_deferred()


func payout(game, target, count: int, manual: bool) -> Array:
	game.field.gems.clear()
	game.blade_xp_remainder = 0.0
	var start_gold: int = game.run_gold
	for i in count:
		game.enemies.reward_hunter(game, target, manual)
	var xp := 0
	for crystal in game.field.gems:
		xp += crystal.value
	return [xp, game.run_gold - start_gold]


func compare_half(creep: Array, raid: Array, label: String) -> void:
	for i in creep.size():
		check(creep[i] > 0 and raid[i] * 2 == creep[i], "%s: camp %s vs raid %s" % [label, creep, raid])


func run() -> void:
	var scratch := Scratch.create("m1-c21-rewards")
	Game.launch_next_run = true
	var game := Game.new()
	game.profile = Profile.new(scratch + "wallet.json")
	root.add_child(game)
	game.set_physics_process(false)
	game.hero.position = FieldMap.world(FieldMap.CREEP_SPOTS[0])
	game.enemies.step(0.01, game)
	var control = game.pack.filter(func(target): return target.get("creep") == 0 and target.get("kind") == "charging_stag").front()
	var count := 20
	var full := payout(game, control, count, false)
	for wave in [1, int(game.waves.rules.timeline.first_big_raid_wave), 11]:
		game.waves.wave = wave
		var target = game.enemies.spawn_timed_wave_foe(game, "charging_stag", FieldMap.RAID_GATE_ID)
		compare_half(full, payout(game, target, count, false), "wave %d" % wave)
		compare_half(payout(game, control, count, true), payout(game, target, count, true), "blade wave %d" % wave)
	game.enemies.spawn_wave_elites(game, FieldMap.RAID_GATE_ID, 1)
	var elite = game.pack.back()
	check(elite.elite and elite.spawn_gate == FieldMap.RAID_GATE_ID, "reinforced raiders keep the gate origin")
	var raid_elite := payout(game, elite, count, false)
	elite.spawn_gate = -1
	elite.creep = 0
	compare_half(payout(game, elite, count, false), raid_elite, "elite gem surge")

	game.field.gems.clear()
	game.drop_enemy_xp(Vector3.ZERO, 3, false, 0.5)
	var checkpoint: Dictionary = game.field.checkpoint_state()
	check(game.blade_xp_remainder == 0.5, "odd XP carries a half")
	game.field.gems.clear()
	game.field.restore_checkpoint(checkpoint)
	game.drop_enemy_xp(Vector3.ZERO, 3, false, 0.5)
	check(game.field.gems[0].value + game.field.gems[1].value == 3, "continued fractions conserve XP")
	game.field.gems.clear()
	var inventory := game.inventory.duplicate()
	var forage: Dictionary = game.waves.rules.hunt_rewards
	game.waves.forage_kills = int(forage.forage_kills_per_step) * (forage.forage_shares.size() - 1)
	game.enemies._clear_creep_site(game, 0)
	check(game.field.gems.is_empty() and game.inventory == inventory and game.enemies.creep_due[0] > game.elapsed,
		"A depleted camp still starts refilling but awards no clear XP or material")
	game.waves.forage_kills = 0
	game.enemies._clear_creep_site(game, 0)
	check(not game.field.gems.is_empty() and game.inventory != inventory,
		"The same camp pays XP and material with a fresh forage budget")
	game.free()
	Scratch.clear(scratch)
	print("m1_c21_raid_rewards failures=", failures)
	quit(1 if failures else 0)

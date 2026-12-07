extends SceneTree

const Game := preload("res://game.gd")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _initialize() -> void:
	call_deferred("run")

func gem_total(game) -> int:
	var amount := 0
	for gem in game.field.gems:
		amount += int(gem.value)
	return amount

func run() -> void:
	var scratch := Scratch.create("combat-rewards")
	Game.launch_next_run = true
	var game := Game.new()
	game.profile = Profile.new(scratch + "wallet.json")
	root.add_child(game)
	game.set_physics_process(false)
	game.defaults.crit_chance = 0.0
	var foe = game.enemies._spawn(game, "charging_stag")
	foe.hp = 1000
	game.awaken.rage = 0.0
	game.damage_enemy(foe, 10, Vector3.ZERO)
	var auto_rage: float = game.awaken.rage
	var before_sword: float = foe.hp
	var raw_sword := 10.0 / float(game.waves.rules.common_combat.blade_start_mult)
	game.damage_enemy(foe, raw_sword, Vector3.ZERO, 1.0, true, true, 1)
	check(is_equal_approx(before_sword - foe.hp, 10.0), "Rage comparison uses equal HP loss")
	check(is_equal_approx(game.awaken.rage - auto_rage, auto_rage * 1.5), "same HP damage gives sword 1.5x rage")
	check(game.hitstop_left == 0.0 and game.rig.trauma == 0.0, "ordinary opening has no big impact")
	game.damage_enemy(foe, 1, Vector3.ZERO, 1.0, true, true, 3)
	check(game.hitstop_left == 0.0 and game.rig.trauma == 0.0, "ordinary finisher has no big impact")
	game.field.gems.clear()
	for stage in [0, 1, 3]:
		var target = game.enemies._spawn(game, "horn_boar")
		target.xp = 3
		game.hitstop_left = 0
		game.hitstop_gap = 0
		game.damage_enemy(target, 10000, Vector3.RIGHT, 1.0, stage > 0, true, stage)
		check(game.hitstop_left == 0.0 and game.hitstop_gap == 0.0, "ordinary kill has no big impact at stage %d" % stage)
		check(gem_total(game) == {0:3, 1:7, 3:12}[stage], "manual kill conserves half XP for odd drops")
	# A dash can end with the hero and a target at the very same position.
	var overlapping = game.enemies._spawn(game, "horn_boar", false, game.hero.position)
	game.heading = PI / 2.0
	var cut = game.combat.manual_cut(game, game.blade.tuning.strikes[2], 1.0, 3)
	game.combat._touch_cut(game, cut)
	check(overlapping.shoved.is_equal_approx(Vector3.RIGHT * 2.5), "a coincident target is pushed in the swing direction")
	game.free()
	Scratch.clear(scratch)
	print("combat_rewards failures=", failures)
	quit(1 if failures else 0)

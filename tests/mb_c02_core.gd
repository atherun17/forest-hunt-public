extends SceneTree

const Core := preload("res://mb/combat_core.gd")
const Rng := preload("res://mb/combat_rng.gd")

# Raw v16988 Nbrn UnitBalance/UnitWeapons fields, excluding innate effects.
const FORM := {
	"str": 21, "agi": 37, "int": 15, "str_plus": 1.5, "agi_plus": 5, "int_plus": 2,
	"primary": "agi", "hp": 1000, "mana": 0, "armor": 0, "hp_regen": 500,
	"mana_regen": 0.01, "cooldown": 1.0, "dmg_base": 800, "dice": 2, "sides": 14,
}
const ARMORS := ["Small", "Medium", "Large", "Fort", "Normal", "Hero", "Divine", "Unarmored"]
# Damage of a 100-point hit, transcribed from v16988 war3mapMisc.txt.
const MATRIX := {
	"Chaos": [110, 110, 110, 110, 110, 110, 10, 110],
	"Hero": [100, 100, 100, 50, 100, 100, 5, 100],
	"Magic": [125, 75, 200, 35, 100, 50, 5, 100],
	"Normal": [100, 150, 100, 70, 100, 100, 5, 100],
	"Spells": [100, 100, 100, 100, 100, 75, 5, 100],
	"Pierce": [200, 75, 100, 35, 100, 50, 5, 150],
	"Siege": [100, 50, 100, 150, 100, 50, 5, 150],
}

var failures := 0
var checks := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	_test_rng()
	_test_stats()
	_test_matrix_and_armor()
	_test_a000()
	_test_hooks()
	print("mb_c02_core checks=", checks, " matrix_pairs=56 A000_boundaries=8 failures=", failures)
	quit(1 if failures else 0)


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func _close(actual: float, expected: float, label: String) -> void:
	_check(is_equal_approx(actual, expected), "%s: got %s, expected %s" % [label, actual, expected])


func _new_hit() -> Dictionary:
	return {
		"source_id": 18, "target_id": 29, "effect_id": "basic", "basic": true,
		"amount": 100.0, "attack_type": "Hero", "armor_type": "Normal", "armor": 0.0,
	}


func _pass_damage(amount: float) -> float:
	return amount


func _test_rng() -> void:
	# Golden vectors calculated independently by Python struct + hashlib.
	const SEED := -918273645546372819
	const EFFECT := "A000:뿔레⚔"
	const SOURCE := 9876543210
	_check(Rng.u32(SEED, 123, 456, EFFECT, SOURCE, -4321, "crit", 7) == 1272713156, "UTF-8 and signed values")
	_check(Rng.u32(SEED, 123, 456, EFFECT, SOURCE, -4321, "dice", 7) == 986973868, "purpose domain")
	_check(Rng.u32(SEED, 123, 456, EFFECT, SOURCE, -4321, "crit", 8) == 3487387262, "unsigned word and draw index")
	_check(Rng.u32(SEED, 123, 456, EFFECT, SOURCE, -4321, "crit", 1) == 3177245913, "rejected first word")
	_check(Rng.u32(SEED, 123, 456, EFFECT, SOURCE, -4321, "crit", 1, 1) == 497197034, "retry key")
	_check(Rng.below(2147483649, SEED, 123, 456, EFFECT, SOURCE, -4321, "crit", 1) == 497197034, "rejection sampling")
	_check(Rng.chance(25.5, 1376, 77, 1, "A000", 18, 29, "crit"), "fractional percent just below threshold")
	_check(not Rng.chance(25.5, 450, 77, 1, "A000", 18, 29, "crit"), "fractional percent at threshold")
	var core := Core.new()
	core.seed_value = 1234
	core.tick = 81
	core.sequence = 17
	var stat := {"attack_base": 837.0, "dice": 2, "sides": 14}
	_close(core.basic_amount(stat, 18, 29, "basic"), 848.0, "next-strike 2d14 draws 4 and 7")
	_close(core.basic_amount(stat, 18, 29, "basic"), 848.0, "uncommitted roll is repeatable")
	_check(core.sequence == 17, "pre-roll leaves sequence intact")
	_close(core.basic_amount({"attack_base": 5, "dice": 2, "sides": 1}, 18, 29, "basic"),
			7.0, "fixed-outcome dice")
	var hit := _new_hit()
	hit.amount = core.basic_amount(stat, 18, 29, hit.effect_id)
	_close(core.strike(hit, _pass_damage).damage, 848.0, "pre-rolled damage applied")
	_check(core.sequence == 18, "strike consumes one sequence")


func _test_stats() -> void:
	var core := Core.new()
	var first := core.stats(FORM, 1)
	_close(first.max_hp, 1525.0, "Nbrn HP adds Strength to flat HP")
	_close(first.max_mana, 300.0, "Nbrn mana uses manaN, not realM")
	_close(first.hp_regen, 500.0, "Strength adds zero HP regeneration")
	_close(first.mana_regen, 1.81, "Intelligence applies mana regeneration")
	_close(first.armor, 3.7, "Nbrn armor uses def, not realdef")
	_close(first.attack_interval, 1.0 / 1.37, "Agility applies attack speed")
	_close(first.attack_base, 837.0, "attack base includes primary agility")
	_check(first.dice == 2 and first.sides == 14, "dice and sides retained")
	var equipped := core.stats(FORM, 8, {
		"str": 5, "agi": 3, "int": 2, "hp": 40, "mana": 50, "hp_regen": 15,
		"mana_regen": 0.25, "armor": 1.5, "attack_speed": 0.15, "dmg_base": 7,
	})
	_close(equipped.max_hp, 1940.0, "fractional growth truncated after accumulating levels")
	_close(equipped.max_mana, 670.0, "mana growth and flat bonus")
	_close(equipped.hp_regen, 515.0, "flat HP regen stacks")
	_close(equipped.mana_regen, 3.98, "mana regen stacks")
	_close(equipped.armor, 9.0, "agility plus flat defense")
	_close(equipped.attack_interval, 1.0 / 1.9, "attack speed adds before dividing")
	_close(equipped.attack_base, 882.0, "primary growth and additional attack")
	_close(core.stats(FORM, 999, {"attack_speed": 10.0}).attack_interval, 0.2, "maximum attack rate")
	_close(core.stats(FORM, 1, {"attack_speed": -10.0}).attack_interval, 5.0, "minimum attack rate")
	var form: Dictionary = FORM.duplicate()
	form.primary = "str"
	_close(core.stats(form, 1).attack_base, 821.0, "Strength primary")
	form.primary = "int"
	_close(core.stats(form, 1).attack_base, 815.0, "Intelligence primary")


func _test_matrix_and_armor() -> void:
	var core := Core.new()
	var hit := _new_hit()
	for attack: String in MATRIX:
		hit.attack_type = attack
		for column in ARMORS.size():
			hit.armor_type = ARMORS[column]
			var result := core.strike(hit, _pass_damage)
			_close(result.damage, MATRIX[attack][column], "%s vs %s" % [attack, hit.armor_type])
	hit = _new_hit()
	for armor: float in [25.0, 0.0, -1.0, -10.0, -20.0, -25.0]:
		hit.armor = armor
		var expected: float = {25.0: 50.0, 0.0: 100.0, -1.0: 106.0, -10.0: 146.13848859051006,
			-20.0: 170.98937588685385, -25.0: 170.98937588685385}[armor]
		_close(core.strike(hit, _pass_damage).damage, expected, "Hero vs signed armor %s" % armor)
	hit.armor = 25.0
	hit.damage_type = "enhanced"
	_close(core.strike(hit, _pass_damage).damage, 50.0, "enhanced physical damage observes armor")
	for school in ["fire", "cold", "magic", "lightning"]:
		hit.damage_type = school
		for armor: float in [25.0, -10.0]:
			hit.armor = armor
			_close(core.strike(hit, _pass_damage).damage, 100.0, "%s ignores armor %s" % [school, armor])
	hit.armor = 0.0
	hit.attack_type = "spells"
	hit.armor_type = "hero"
	_close(core.strike(hit, _pass_damage).damage, 75.0, "source labels are case insensitive")
	hit.magic_immune = true
	_check(core.strike(hit, _pass_damage).reason == "magic_immune", "spell immunity before mitigation")
	hit.attack_type = "pierce"
	hit.armor_type = "none"
	_close(core.strike(hit, _pass_damage).damage, 150.0, "source none maps to Unarmored")


func _test_a000() -> void:
	var hit := _new_hit()
	hit.effect_id = "A000"
	# v16988 abilitydata.slk A000, DataA1–4 and DataB1–4.
	hit.crit_pct = 10
	const MULTIPLIERS := [5.0, 8.0, 11.0, 14.0]
	const EXPECTED := [500.0, 800.0, 1100.0, 1400.0]
	for index in EXPECTED.size():
		hit.crit_multiplier = MULTIPLIERS[index]
		for seed: int in [242, 78]:
			# Python vectors give rolls 9 and 10 with the real 10% chance.
			var core := Core.new()
			core.seed_value = seed
			core.tick = 77
			var result := core.strike(hit, _pass_damage)
			var proc := seed == 242
			_check(result.critical == proc, "A000 level %s forced proc=%s" % [index + 1, proc])
			_close(result.actual, EXPECTED[index] if proc else 100.0, "A000 level %s damage" % (index + 1))

	var first := Core.new()
	var second := Core.new()
	var natural: Array[bool] = []
	first.seed_value = -32194
	second.seed_value = first.seed_value
	for seq in range(100):
		first.tick = seq
		second.tick = seq
		var result := first.strike(hit, _pass_damage)
		_check(result == second.strike(hit, _pass_damage), "A000 replay differs at index %s" % seq)
		natural.append(result.critical)
		if seq == 49:
			var resumed := Core.new()
			resumed.seed_value = second.seed_value
			resumed.tick = second.tick
			resumed.sequence = second.sequence
			second = resumed
	_check(true in natural and false in natural, "natural A000 replay exercises both branches")
	hit.basic = false
	hit.crit_pct = 100
	_check(not first.strike(hit, _pass_damage).critical, "A000 does not affect non-basic damage")
	hit.effect_id = "legacy_skill"
	hit.legacy_crit = true
	_check(first.strike(hit, _pass_damage).critical, "legacy caller can opt into its own non-basic crit")


func _test_hooks() -> void:
	var core := Core.new()
	var stages: Array[String] = []
	var source := _new_hit()
	source.armor = 25.0
	source.crit_pct = 100.0
	source.crit_multiplier = 2.0
	core.before_hit.connect(func(event: Dictionary) -> void:
		stages.append("before_hit")
		_check(event.source_id == 18 and event.sequence == core.sequence, "hook identity and sequence")
		event.amount = 150.0
	)
	core.before_receive.connect(func(event: Dictionary) -> void:
		stages.append("before_receive")
		_close(event.damage, 150.0, "before_receive sees crit and armor applied")
		_check(event.critical, "before_receive sees crit")
		event.absorb = 20.0
	)
	var apply := func(amount: float) -> float:
		stages.append("apply")
		_close(amount, 130.0, "absorb before HP change")
		return 12.0
	core.after_damage.connect(func(event: Dictionary) -> void:
		stages.append("after_damage")
		_close(event.actual, 12.0, "after_damage sees actual HP loss")
		_close(event.damage, 130.0, "after_damage keeps calculated damage")
		event.actual = 1000.0
	)
	var result := core.strike(source, apply)
	_check(stages == ["before_hit", "before_receive", "apply", "after_damage"], "hit order and single HP application")
	_close(result.actual, 12.0, "listener cannot overwrite result")
	_close(result.absorbed, 20.0, "absorption logged separately")
	_close(source.amount, 100.0, "mutable events leave caller's hit unchanged")

	stages.clear()
	source.evade_pct = 100.0
	result = core.strike(source, apply)
	_check(result.reason == "evaded" and not result.critical, "evade is tested before crit")
	_check(stages == ["before_hit"], "evade still emits declaration, no HP application")

	stages.clear()
	source.invulnerable = true
	result = core.strike(source, apply)
	_check(result.reason == "invulnerable" and stages == ["before_hit"], "invulnerable hit attempt")

	var neutral := Core.new()
	source = _new_hit()
	source.absorb = 200.0
	result = neutral.strike(source, apply)
	_check(result.reason == "absorbed" and result.absorbed == 100.0 and stages == ["before_hit"],
			"full absorption skips the HP callback")
	source.amount = 0.0
	_check(neutral.strike(source, apply).reason == "no_damage" and stages == ["before_hit"], "zero damage skips callback")

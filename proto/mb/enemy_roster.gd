extends RefCounted
## MB-D03 unit values. The caller supplies Forest Hunt's model and attack geometry.

const TABLE = preload("res://data/enemy_data.json").data
const TRIAL_PROFILE = preload("res://data/enemy_trial_profile.json").data
const STRENGTH_SCALE := float(TRIAL_PROFILE.enemy_strength_mult)
const Core := preload("res://mb/combat_core.gd")
const Rules := preload("res://mb/combat_constants.gd")
const SPEED_UNITS_PER_METRE := 100.0
const SOURCE_RAIDS_PER_DAY := 8

static func enabled(game) -> bool:
	return game != null and game.get("form_progression") == true


static func raid_reference(day: int, slot: int) -> Dictionary:
	# The source has seven regular units followed by a commander each day.
	var start := (mini(day, TABLE.waves.size() / SOURCE_RAIDS_PER_DAY) - 1) * SOURCE_RAIDS_PER_DAY
	return TABLE.waves[start + mini(slot, SOURCE_RAIDS_PER_DAY - 2)]


static func commander_reference(day: int) -> Dictionary:
	var start := (mini(day, TABLE.waves.size() / SOURCE_RAIDS_PER_DAY) - 1) * SOURCE_RAIDS_PER_DAY
	return TABLE.waves[start + SOURCE_RAIDS_PER_DAY - 1]


static func stats(id: String, level := 0, upgrade := 0) -> Dictionary:
	var source: Dictionary = TABLE.units[id]
	var weapon: Dictionary = source.weapon
	var passive: Dictionary = source.get("passives", {})
	var attack_rate := float(passive.get("attack_rate_bonus", 0.0))
	if "Resm" in source.upgrades:
		attack_rate += 0.16 * upgrade
	var result := {
		"unit": id, "hp": source.hp, "level": source.level, "hp_regen": source.hp_regen,
		"armor": source.armor, "armor_type": source.armor_type, "attack_type": weapon.type,
		"attack_base": weapon.base, "dice": weapon.dice, "sides": weapon.sides,
		"attack_interval": weapon.cooldown / clampf(1.0 + attack_rate, Rules.MIN_ATTACK_RATE, Rules.MAX_ATTACK_RATE),
		"evade_pct": float(passive.get("evade", 0.0)) * 100.0,
		"spell_reduction": float(passive.get("spell_reduction", 0.0)),
		"move_speed_mps": float(source.move_speed) / SPEED_UNITS_PER_METRE,
	}
	if source.has("hero_stats"):
		result.level = level if level > 0 else source.level
		var form: Dictionary = source.hero_stats.merged({
			"hp": source.hp, "armor": source.armor, "dmg_base": weapon.base, "cooldown": weapon.cooldown,
		})
		var hero := Core.new().stats(form, int(result.level), {"attack_speed": attack_rate})
		result.hp = hero.max_hp
		result.armor = hero.armor
		result.attack_base = hero.attack_base
		result.attack_interval = hero.attack_interval
	# Rema and Resm: 02_progression_economy.md, enemy upgrades.
	if "Rema" in source.upgrades:
		result.hp = roundf(float(result.hp) * (1.0 + 0.22 * upgrade) + 1280.0 * upgrade)
	if "Resm" in source.upgrades:
		result.attack_base = float(result.attack_base) + 50.0 * upgrade
		result.dice = int(result.dice) + 4 * upgrade
	return result


static func upgrade_step(game) -> int:
	var wave: int = game.waves.wave if game.get("waves") != null else 0
	var offset := -1 if game.difficulty_id == "easy" else 0
	return clampi(1 + floori(80.0 * wave / 485.0) + offset, 0, 15)


static func mean_damage(row: Dictionary) -> float:
	return float(row.attack_base) + int(row.dice) * (int(row.sides) + 1) / 2.0


static func apply_foe(foe, row: Dictionary, xp: int, bounty: int) -> void:
	foe.stats = foe.stats.duplicate()
	foe.stats.native = row
	foe.stats.bounty = bounty
	foe.hp = maxf(1.0, roundf(float(row.hp) * STRENGTH_SCALE))
	foe.max_hp = foe.hp
	foe.xp = xp
	foe.stats.xp_drop = xp
	foe.stats.move_speed_mps = row.move_speed_mps
	var attack := mean_damage(row) * STRENGTH_SCALE
	var base := float(foe.stats.get("melee_damage", foe.stats.contact_damage))
	# Keep the damage relationship between the basic hit and any special pattern.
	for key: String in foe.stats.keys():
		if key.ends_with("_damage") and float(foe.stats[key]) > 0.0:
			foe.stats[key] = attack * float(foe.stats[key]) / maxf(1.0, base)


static func tune_boss(row: Dictionary, id: String, level := 0, scale_pattern_damage := true) -> Dictionary:
	var tuned := row.duplicate(true)
	var native := stats(id, level)
	tuned.native = native
	tuned.move_speed_mps = native.move_speed_mps
	var attack := mean_damage(native) * STRENGTH_SCALE
	var base := float(tuned.contact_damage)
	if tuned.has("total_hp"):
		var hp := float(native.hp) * STRENGTH_SCALE
		var scale := hp / float(tuned.total_hp)
		tuned.total_hp = hp
		for part: Dictionary in tuned.parts:
			part.part_hp = float(part.part_hp) * scale
	else:
		tuned.hp = float(native.hp) * STRENGTH_SCALE
	if tuned.has("camp_strike_damage"):
		# Siege is a separate Forest Hunt pattern, governed by the wardstone tuning.
		tuned.camp_strike_sec = maxf(0.45, float(native.attack_interval))
	if scale_pattern_damage:
		for pattern: Dictionary in tuned.patterns:
			if pattern.has("damage"):
				pattern.damage = attack * float(pattern.damage) / maxf(1.0, base)
	tuned.contact_damage = 0.0
	return tuned


static func defenses(target) -> Dictionary:
	if target == null or not is_instance_valid(target):
		return {}
	# Boss parts share the body's defenses.
	var body = target.get("body")
	if body is Node and body.get("row") is Dictionary:
		return body.row.get("native", {})
	var foe_stats = target.get("stats")
	return foe_stats.get("native", {}) if foe_stats is Dictionary else {}


static func companion(id: String, level: int) -> Dictionary:
	var mapping: Dictionary = TABLE.companions[id]
	var hero: bool = mapping.rule == "hero"
	var row := stats(mapping.unit, level if hero else 0)
	row.merge({"player_slots": 0, "share_xp": false, "credit_owner": true,
		"follow_owner": true, "hero": hero})
	return row

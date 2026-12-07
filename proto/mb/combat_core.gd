extends RefCounted

const Rules := preload("res://mb/combat_constants.gd")
const Rng := preload("res://mb/combat_rng.gd")

# before_hit may edit hit fields; before_receive may edit damage and absorb.
# after_damage observes actual HP loss. Each event has its own strike identity.
signal before_hit(event: Dictionary)
signal before_receive(event: Dictionary)
signal after_damage(event: Dictionary)

var seed_value: int = 0
var tick: int = 0
var sequence: int = 0


func stats(form: Dictionary, level: int, bonuses: Dictionary = {}) -> Dictionary:
	# Form HP, mana and armor are flat object fields (HP, manaN and def).
	# SLK realHP/realM/realdef can already include editor-calculated attributes.
	var levels_gained := clampi(level, 1, Rules.MAX_HERO_LEVEL) - 1
	var strength := _attribute(form, bonuses, "str", levels_gained)
	var agility := _attribute(form, bonuses, "agi", levels_gained)
	var intelligence := _attribute(form, bonuses, "int", levels_gained)
	var attributes := {"str": strength, "agi": agility, "int": intelligence}
	var primary: float = attributes.get(form.get("primary", "str"), 0.0)
	var rate := 1.0 + agility * Rules.AGILITY_ATTACK_SPEED + float(bonuses.get("attack_speed", 0.0))
	return {
		"str": strength, "agi": agility, "int": intelligence,
		"max_hp": float(form.get("hp", 0.0)) + strength * Rules.STRENGTH_HP + float(bonuses.get("hp", 0.0)),
		"max_mana": float(form.get("mana", 0.0)) + intelligence * Rules.INTELLIGENCE_MANA + float(bonuses.get("mana", 0.0)),
		"hp_regen": float(form.get("hp_regen", 0.0)) + float(bonuses.get("hp_regen", 0.0)),
		"mana_regen": float(form.get("mana_regen", 0.0)) + intelligence * Rules.INTELLIGENCE_MANA_REGEN + float(bonuses.get("mana_regen", 0.0)),
		"armor": float(form.get("armor", 0.0)) + agility * Rules.AGILITY_ARMOR + float(bonuses.get("armor", 0.0)),
		"attack_interval": float(form.get("cooldown", 1.0)) / clampf(rate, Rules.MIN_ATTACK_RATE, Rules.MAX_ATTACK_RATE),
		"attack_base": float(form.get("dmg_base", 0.0)) + primary * Rules.PRIMARY_ATTACK + float(bonuses.get("dmg_base", 0.0)),
		"dice": int(form.get("dice", 0)),
		"sides": int(form.get("sides", 0)),
	}


static func _attribute(form: Dictionary, bonuses: Dictionary, key: String, levels_gained: int) -> float:
	var growth := int(float(form.get(key + "_plus", 0.0)) * levels_gained)
	return float(form.get(key, 0.0)) + growth + float(bonuses.get(key, 0.0))


# sequence counts attempts; the next strike reserves sequence + 1.
func basic_amount(attack_stats: Dictionary, source_id: int, target_id: int, effect_id: String) -> float:
	var amount := float(attack_stats.attack_base)
	var sides := int(attack_stats.sides)
	var dice := int(attack_stats.dice)
	if sides <= 1:
		return amount + dice if sides == 1 else amount
	for draw in range(dice):
		amount += 1 + Rng.below(sides, seed_value, tick, sequence + 1, effect_id,
				source_id, target_id, "dice", draw)
	return amount


func strike(hit: Dictionary, apply: Callable) -> Dictionary:
	sequence += 1
	var hit_sequence := sequence
	var hit_tick := tick
	var hit_seed := seed_value
	# Keep the normal pre-rolled hit on one path, with no event copy or hash
	# unless a listener or a probabilistic effect requires one.
	var event := hit
	var has_before_hit := before_hit.has_connections()
	var has_before_receive := before_receive.has_connections()
	var has_after_damage := after_damage.has_connections()
	if has_before_hit or has_before_receive or has_after_damage:
		event = hit.duplicate()
		event.get_or_add("damage_type", "normal")
		event["sequence"] = hit_sequence
		event["tick"] = hit_tick
	if has_before_hit:
		before_hit.emit(event)

	var attack_type: String = event.get("attack_type", "Hero")
	var armor_type: String = event.get("armor_type", "Normal")
	var is_basic: bool = event.get("basic", false)
	if event.get("invulnerable", false):
		return _result(0.0, 0.0, false, "invulnerable")
	if event.get("magic_immune", false) and attack_type.to_lower() == "spells":
		return _result(0.0, 0.0, false, "magic_immune")
	var amount := float(event.get("amount", 0.0))
	if not (amount > 0.0):
		return _result(0.0, 0.0, false, "no_damage")
	if is_basic and float(event.get("evade_pct", 0.0)) > 0.0 and _chance(
			event, "evade_pct", "evade", hit_seed, hit_tick, hit_sequence):
		return _result(0.0, 0.0, false, "evaded")

	var critical := false
	# The existing live game can opt into its own non-basic critical hits.
	if float(event.get("crit_pct", 0.0)) > 0.0 and (is_basic or event.get("legacy_crit", false)):
		critical = _chance(event, "crit_pct", "crit", hit_seed, hit_tick, hit_sequence)
		if critical:
			amount *= maxf(0.0, float(event.get("crit_multiplier", 1.0)))
	var multiplier := type_multiplier(attack_type, armor_type)
	if multiplier == 0.0:
		return _result(0.0, 0.0, false, "invalid_type")
	var damage := amount * multiplier
	if attack_type.to_lower() == "spells":
		damage *= 1.0 - clampf(float(event.get("spell_reduction", 0.0)), 0.0, 1.0)
	var armor := float(event.get("armor", 0.0))
	if armor != 0.0:
		# Attack type selects the table column/row; only physical damage uses numeric armor.
		var damage_type: String = event.get("damage_type", "normal")
		if damage_type.to_lower() in ["normal", "enhanced"]:
			damage *= armor_multiplier(armor)
	var absorb := maxf(0.0, float(event.get("absorb", 0.0)))
	if has_before_receive:
		event["damage"] = damage
		event["critical"] = critical
		event["absorb"] = absorb
		before_receive.emit(event)
		damage = maxf(0.0, float(event.damage))
		absorb = maxf(0.0, float(event.absorb))
	var absorbed := minf(damage, absorb)
	damage -= absorbed
	if not (damage > 0.0):
		var reason := "absorbed" if absorbed > 0.0 else "no_damage"
		return _result(0.0, 0.0, critical, reason, absorbed)
	var actual := float(apply.call(damage))
	var result := _result(actual, damage, critical, "hit", absorbed)
	if has_after_damage and actual > 0.0:
		event.merge(result, true)
		after_damage.emit(event)
	return result


static func type_multiplier(attack_type: String, armor_type: String) -> float:
	if attack_type == "Hero" and armor_type == "Normal":
		return 1.0
	var column: int = Rules.ARMOR_COLUMNS.get(armor_type.to_lower(), -1)
	var row: Variant = Rules.DAMAGE_BY_TYPE.get(attack_type.to_lower())
	if column < 0 or row == null:
		return 0.0
	return row[column]


static func armor_multiplier(armor: float) -> float:
	if armor >= 0.0:
		return 1.0 / (1.0 + Rules.ARMOR_FACTOR * armor)
	return 2.0 - pow(Rules.NEGATIVE_ARMOR_BASE, minf(-armor, Rules.NEGATIVE_ARMOR_LIMIT))


static func _chance(event: Dictionary, field: String, purpose: String,
		seed: int, at_tick: int, at_sequence: int) -> bool:
	return Rng.chance(float(event[field]), seed, at_tick, at_sequence, event.effect_id,
			event.source_id, event.target_id, purpose)


static func _result(actual: float, damage: float, critical: bool, reason: String, absorbed: float = 0.0) -> Dictionary:
	return {"actual": actual, "damage": damage, "critical": critical, "reason": reason, "absorbed": absorbed}

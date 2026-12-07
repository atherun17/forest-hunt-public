extends RefCounted

const Rules := preload("res://mb/combat_constants.gd")
# Beyond this speed the next action cuts the recovery pose short.
const MAX_MOTION_RATE := 2.5
const EPSILON := 0.00001


# The authored contact sample replaces the old source marker inside the
# existing piecewise time remap. Explicit commit markers can precede release.
static func from_motion(row: Dictionary, contact: float, rate: float) -> Dictionary:
	var result := row.duplicate()
	var samples: Array = row.clip_times.duplicate()
	var release := float(row.windup)
	if contact > float(samples[1]):
		release += float(row.duration) * inverse_lerp(float(samples[1]), float(samples[2]), contact)
	else:
		release *= inverse_lerp(float(samples[0]), float(samples[1]), contact)
	var active_end := float(row.windup) + float(row.duration)
	var motion_rate := minf(rate, MAX_MOTION_RATE)
	samples[1] = contact
	result.clip_times = samples
	result.windup = release / motion_rate
	result.commit_sec = float(row.get("commit_sec", release)) / motion_rate
	result.duration = (active_end - release) / motion_rate
	result.recovery = float(row.recovery) / motion_rate
	result.period_sec = maxf(result.windup, float(row.recovery) / rate)
	return result


# Both field combat and the arena use the same resolved weapon action.
static func basic_action(tuning: Dictionary, weapon: Dictionary, index: int) -> Dictionary:
	var action: Dictionary = weapon.actions[index]
	if not action.has("strike"):
		return action
	var row: Dictionary = tuning.strikes[int(action.strike)].duplicate()
	row.merge(action, true)
	return row


static func basic_stats(core, weapon: Dictionary, level: int, speed_add: float, damage_add := 0.0) -> Dictionary:
	return core.stats(weapon, level, {"attack_speed": float(weapon.attack_speed) - 1.0 + speed_add,
		"dmg_base": damage_add})


static func timed_basic(row: Dictionary, weapon: Dictionary, stats: Dictionary) -> Dictionary:
	return from_motion(row, float(row.release_source_sec), float(weapon.cooldown) / float(stats.attack_interval))


static func basic_damage(core, row: Dictionary, stats: Dictionary, owner: int, target: int) -> float:
	return core.basic_amount(stats, owner, target, "basic") * float(row.period_sec) / float(stats.attack_interval)

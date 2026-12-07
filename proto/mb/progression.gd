extends RefCounted

const Rules := preload("res://mb/combat_constants.gd")

var level := 1
var xp := 0
var points := 1
var artifact_points_spent := 0


static func needed(at_level: int) -> int:
	if at_level < 1 or at_level >= Rules.MAX_HERO_LEVEL:
		return 0
	# Subtract successive entries of the original cumulative XP table.
	return Rules.NEED_HERO_XP * (1 if at_level == 1 else at_level + 1)


static func cumulative(at_level: int) -> int:
	var bounded := clampi(at_level, 1, Rules.MAX_HERO_LEVEL)
	if bounded == 1:
		return 0
	return (Rules.NEED_HERO_XP >> 1) * (bounded * (bounded + 1) - 4)


func add_xp(amount: int) -> void:
	if amount <= 0 or level == Rules.MAX_HERO_LEVEL:
		return
	xp += amount
	while level < Rules.MAX_HERO_LEVEL and xp >= needed(level):
		xp -= needed(level)
		raise_to(level + 1)
	if level == Rules.MAX_HERO_LEVEL:
		xp = 0


func raise_to(value: int) -> void:
	var next := clampi(value, level, Rules.MAX_HERO_LEVEL)
	points += next - level
	level = next
	xp = 0 if level == Rules.MAX_HERO_LEVEL else xp


func spend_artifact(cost: int) -> bool:
	if cost <= 0 or cost > points:
		return false
	points -= cost
	artifact_points_spent += cost
	return true


func restore(saved: Dictionary) -> void:
	raise_to(int(saved.get("level", 1)))
	add_xp(clampi(int(saved.get("xp", 0)), 0, maxi(0, needed(level) - 1)))
	spend_artifact(clampi(int(saved.get("artifact_points_spent", 0)), 0, points))


func save() -> Dictionary:
	return {"level": level, "xp": xp, "artifact_points_spent": artifact_points_spent}

extends RefCounted

# v16988 war3mapMisc.txt (see effects/evidence/constants.md).
const ARMOR_FACTOR := 0.04
const ARMOR_COLUMNS := {
	"small": 0, "medium": 1, "large": 2, "fort": 3,
	"normal": 4, "hero": 5, "divine": 6, "unarmored": 7, "none": 7,
}
const DAMAGE_BY_TYPE := {
	"chaos": [1.10, 1.10, 1.10, 1.10, 1.10, 1.10, 0.10, 1.10],
	"hero": [1.00, 1.00, 1.00, 0.50, 1.00, 1.00, 0.05, 1.00],
	"magic": [1.25, 0.75, 2.00, 0.35, 1.00, 0.50, 0.05, 1.00],
	"normal": [1.00, 1.50, 1.00, 0.70, 1.00, 1.00, 0.05, 1.00],
	"pierce": [2.00, 0.75, 1.00, 0.35, 1.00, 0.50, 0.05, 1.50],
	"siege": [1.00, 0.50, 1.00, 1.50, 1.00, 0.50, 0.05, 1.50],
	"spells": [1.00, 1.00, 1.00, 1.00, 1.00, 0.75, 0.05, 1.00],
}
const MAX_HERO_LEVEL := 999
const NEED_HERO_XP := 36
const HERO_ABILITY_LEVEL_SKIP := 5
const STRENGTH_HP := 25.0
const INTELLIGENCE_MANA := 20.0
const INTELLIGENCE_MANA_REGEN := 0.12
const AGILITY_ATTACK_SPEED := 0.01
const AGILITY_ARMOR := 0.1
const PRIMARY_ATTACK := 1.0
const SUMMONED_KILL_FACTOR := 0.5
const ILLUSIONS_BESTOW_AURAS := false
const ILLUSIONS_CAN_RESTORE_LIFE := true
const ILLUSIONS_CAN_RESTORE_MANA := true
const ILLUSIONS_GET_ATTACK_BONUS := true
const ILLUSIONS_GET_ATTACK_SPEED_BONUS := true
const ILLUSIONS_GET_AUTOCAST := false
const ILLUSIONS_GET_DEFENSE_BONUS := true
const ILLUSIONS_GET_MOVE_SPEED_BONUS := true

# Blizzard's negative curve uses 0.94. Legacy measurements put its limit at −20.
const NEGATIVE_ARMOR_BASE := 0.94
const NEGATIVE_ARMOR_LIMIT := 20.0
const MIN_ATTACK_RATE := 0.20
const MAX_ATTACK_RATE := 5.0

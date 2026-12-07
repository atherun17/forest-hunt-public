extends RefCounted
## MB-C10 test profile, revision 2 (2026-11-27).
## Source: D06_SKILLS_WEAPONS.md §C, reviewer 23; arena-only scenarios and tag examples.
## Basic weapons and authored contacts come from the live game table below.

const Rules := preload("res://mb/combat_constants.gd")
const MAX_LEVEL := Rules.MAX_HERO_LEVEL
const BLADE := preload("res://data/manual_blade.json")
const SEED := 286
const DEFAULT_LEVEL := 12
const WALK_SPEED := 5.7
const CREEP_SPEED := 2.35
const CREEP_REACH := 1.5
const TARGET_RADIUS := 0.35
const LOG_LIMIT := 9

const SCENARIOS := {
	"dummy": [Vector2.ZERO],
	"pack": [Vector2.ZERO, Vector2(2.1, -1.55), Vector2(2.2, 1.55)],
}
const START := Vector2(-1.52, 0)
const BOUNDS := Vector2(9.0, 4.7)
const NATIVE_CREEP := "ngnb"
# The shared catalog includes the sourced v16988 HP, armor and attack row.
# See docs/combat/HEADLESS.md § source slices and tools/combat/generate_sim_catalog.py.
const CATALOG := preload("res://mb/simulation_fixtures/catalog.json")


static func player_stats(level: int) -> Dictionary:
	return {"max_hp": 720.0 + 45.0 * (level - 1), "max_mana": 95.0 + 3.0 * (level - 1),
		"armor": 0.0, "mana_regen": 12.0}


static func target(scenario: String) -> Dictionary:
	if scenario == "pack":
		return CATALOG.data.creeps[NATIVE_CREEP].duplicate(true)
	return {"armor_type": "Normal", "stats": {"max_hp": 1000000.0, "max_mana": 0.0, "armor": 0.0}}

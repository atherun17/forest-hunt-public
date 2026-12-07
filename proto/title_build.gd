extends RefCounted

const ARENA_SETTING := "forest_hunt/testing/enable_combat_arena"


static func combat_arena_enabled() -> bool:
	return OS.has_feature("forest_hunt_test") \
		or ProjectSettings.get_setting(ARENA_SETTING, false) == true \
		or "--test-arena" in OS.get_cmdline_user_args()

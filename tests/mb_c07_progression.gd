extends SceneTree

const Scratch := preload("test_scratch.gd")

const Progress := preload("res://mb/progression.gd")
const Runner := preload("res://mb/effect_runner.gd")
const Game := preload("res://game.gd")

var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL: ", message)


func _run() -> void:
	_curve()
	_level_effect()
	await _production()
	print("MB-C07: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func _curve() -> void:
	check(Progress.needed(1) == 36 and Progress.needed(2) == 108
		and Progress.needed(3) == 144 and Progress.needed(998) == 35964
		and Progress.needed(999) == 0, "original XP between consecutive levels and cap")
	var expected := {2: 36, 3: 144, 4: 288, 10: 1908, 999: 17981928}
	for level: int in expected:
		var hero := Progress.new()
		var xp: int = expected[level]
		check(Progress.cumulative(level) == xp, "cumulative XP to level %d = %d" % [level, xp])
		hero.add_xp(xp - 1)
		check(hero.level == level - 1, "one XP short of level %d" % level)
		hero.add_xp(1)
		check(hero.level == level and hero.xp == 0 and hero.points == level,
			"exact XP crosses level %d and gives that many points" % level)
	var progress := Progress.new()
	check(progress.level == 1 and progress.points == 1, "new game starts with one point")
	progress.add_xp(36 + 108 + 5)
	check(progress.level == 3 and progress.xp == 5 and progress.points == 3,
		"carry XP and grant one point per level")
	progress.raise_to(1000)
	progress.add_xp(100000)
	check(progress.level == 999 and progress.points == 999 and progress.xp == 0,
		"999 maximum for level, with one point per gained level")


func _level_effect() -> void:
	var runner := Runner.new()
	runner.add_actor(1, {"team": 1, "hero": true, "level": 998, "position": Vector2.ZERO,
		"hp": 100, "mana": 100, "stats": {}})
	var changes: Array[int] = []
	runner.hero_level_changed.connect(func(_id, level): changes.append(level))
	var slot := runner.grant(1, {"version": 1, "ability": "level_book", "levels": {"1": {}},
		"cast": {}, "effects": [{"when": "cast_success", "id": "level", "target": {"kind": "self"},
		"do": [{"op": "hero_level", "amount": 3}]}]})
	check(runner.cast(slot) and changes == [999] and runner.actors[1].level == 999,
		"level effect grants capped levels")
	check(runner.cast(slot) and changes.size() == 1, "capped leveling does not emit another gain")


func _production() -> void:
	var setting := "forest_hunt/testing/enable_combat_arena"
	var original: Variant = ProjectSettings.get_setting(setting, false)
	ProjectSettings.set_setting(setting, true)
	var directory := Scratch.create("mb-c07")
	Game.launch_next_run = true
	var game := preload("res://main.tscn").instantiate() as Game
	game.profile = Game.Profile.new(directory.path_join("profile.json"))
	root.add_child(game)
	await process_frame
	check(game.mode == Game.Mode.PICK_WEAPON and paused, "test build offers starting weapons")
	game.form_ui._pick_weapon("sword")
	game.set_physics_process(false)
	ProjectSettings.set_setting(setting, original)
	var host = game.form_controls
	check(game.mode == Game.Mode.PLAYING and not paused and host.runner.actions.spec(host.HERO, "0").card == "crosscut",
		"starting weapon enters with its compiled skill")
	check(host.progression.points == 1, "production start receives the first point")
	var before: int = game.field.gems.size()
	game.drop_enemy_xp(game.hero.position + Vector3(2, 0, 0), 36, false, 1.0)
	check(game.level == 2 and host.progression.points == 2 and game.field.gems.size() == before,
		"enemy XP arrives directly without gem collection")
	check(host.offer_kind == "level" and host.level_cards().size() == 3, "level-up offers weapon build items")
	check(host.upgrade_item("crosscut") and host.progression.points == 1,
		"the same points upgrade an owned card")
	host.start({"form": "scout", "level": 7, "xp": 12, "ranks": [1, 1, 1, 0], "auto": [true]}, 1, 0, "sword")
	check(game.blade.weapon_id == "sword" and host.progression.level == 7 and host.progression.xp == 12
		and host.progression.points == 7 and host.runner.grants.is_empty() and not host.checkpoint().has("form"),
		"legacy level and XP migrate without recreating skills or grants")
	game.free()
	Scratch.clear(directory)
	await process_frame

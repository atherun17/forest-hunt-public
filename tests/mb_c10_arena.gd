extends SceneTree

const Arena := preload("res://mb/test_arena_adapter.gd")
const FieldMap := preload("res://field_map.gd")
const Fixture := preload("res://mb/test_arena_fixture.gd")
const Slice := preload("res://mb/mb_c17_loadout.gd")
const Timing := preload("res://mb/action_timing.gd")
const Main := preload("res://main.tscn")

var failures := 0
var checks := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	print(("%s " % ("PASS" if ok else "FAIL")) + message)
	if not ok:
		failures += 1


func tick(arena: Arena, steps: int, movement := Vector2.ZERO) -> void:
	for _step in steps:
		arena.advance(movement)


func equip(arena: Arena, group: String, index: int, id: String) -> void:
	check(arena.equip_actions(arena.loadout_candidate(group, index, id)), "%s equips in %s" % [id, group])


func check_weapons(arena: Arena) -> void:
	for weapon in ["sword", "staff"]:
		arena.reset(1, "dummy", 0.0, false)
		equip(arena, "weapon", 0, weapon)
		check(arena.attack("basic"), "%s starts an in-range basic attack" % weapon)
		var contact := ceili((float(arena.action_row.windup) - Timing.EPSILON) * Arena.HZ)
		tick(arena, contact - 1)
		check(arena.total_damage == 0.0, "%s does not hit before the release marker" % weapon)
		tick(arena, 1 if weapon == "sword" else 10)
		var amount := float(arena.weapon.dmg_base) * Arena.Waves.common_damage_scale(1, true)
		check(is_equal_approx(arena.total_damage, amount), "%s actual damage uses the live basic curve" % weapon)
		check(not arena.attack("basic"), "%s cannot repeat before its next action" % weapon)
		tick(arena, 95, Vector2.LEFT)
		check(not arena.attack("basic"), "%s cannot start outside its attack range" % weapon)

	equip(arena, "weapon", 0, "sword")
	equip(arena, "card", 0, "crosscut")
	arena.reset(Fixture.MAX_LEVEL, "dummy", 0.0, false)
	check(arena.battle.actors[Arena.HERO].level == Fixture.MAX_LEVEL
		and arena.battle.actors[Arena.HERO].stats.max_hp > 720.0, "profile supports the highest hero level")
	arena.attack("basic")
	tick(arena, 20)
	check(is_equal_approx(arena.total_damage, float(arena.weapon.dmg_base)
		* Arena.Waves.common_damage_scale(Fixture.MAX_LEVEL, true)), "level changes actual basic damage through the live curve")


func check_skills_and_artifacts(arena: Arena) -> void:
	arena.reset(1, "dummy", 0.0, false)
	check(not arena.attack("1"), "an empty card slot cannot cast")
	equip(arena, "card_tag_0", 0, "multihit")
	equip(arena, "artifact", 0, "lantern")
	check(arena.attack("0"), "the equipped Crosscut starts")
	tick(arena, 10)
	check(arena.hit_count == 0, "Crosscut waits for its release")
	tick(arena, 36)
	var spec: Dictionary = arena.battle.actions.spec(Arena.HERO, "0")
	var damage := float(arena.weapon.dmg_base) * float(spec.mv)
	check(arena.hit_count == 2 and is_equal_approx(arena.total_damage, 2.0 * damage),
		"Crosscut with Multi-hit delivers two full hits")
	check(arena.ready_in("0") > 0.0 and not arena.attack("0"), "equipped technique respects its cooldown")
	check(arena.proc_count == 0, "Firefly Lantern waits for its own period")
	tick(arena, 175)
	check(arena.proc_count == 1 and arena.history.any(func(event: Dictionary) -> bool:
		return event.kind == "periodic" and event.id == "lantern"), "Firefly Lantern records its periodic proc under its item name")
	check(is_equal_approx(arena.dps(), arena.total_damage / (221.0 / Arena.HZ)), "DPS divides actual damage by elapsed trial time")
	arena.reset(1, "dummy")
	check(arena.history.is_empty() and arena.dps() == 0.0 and arena.proc_count == 0
		and arena.battle.actions.has_spec(Arena.HERO, "0"), "reset clears measurements and keeps equipped gear")


func check_pack(arena: Arena) -> void:
	arena.reset(1, "pack")
	equip(arena, "card", 0, "circle")
	equip(arena, "card_tag_0", 0, "wide")
	check(arena.enemies.size() == 3 and arena.battle.actors[4].stats.max_hp == 2025,
		"pack spawns three actors with source creep HP")
	arena.select(3)
	check(arena.target_id == 3, "arena selects another living target")
	arena.select(2)
	check(arena.attack("0"), "Burst accepts the selected target")
	tick(arena, 35)
	check(arena.hit_count == 3, "Burst with Wide hits all three targets")
	tick(arena, 160)
	check(arena.battle.actors[Arena.HERO].hp < 720, "creeps close distance and attack back")

	arena.reset(Fixture.MAX_LEVEL, "pack")
	equip(arena, "artifact", 1, "moss_charm")
	var hero: Dictionary = arena.battle.actors[Arena.HERO]
	check(is_equal_approx(hero.stats.max_hp, 720 + 45 * (Fixture.MAX_LEVEL - 1) + 60), "Moss Charm adds 60 maximum HP")
	hero.hp -= 100
	var before: float = hero.hp
	tick(arena, Arena.HZ)
	check(is_equal_approx(hero.hp, before + 1.0), "Moss Charm recovers one HP per second")
	# Keep the live creep profiles and weaken each target for a single finishing cast.
	for id in arena.enemies:
		arena.battle.actors[id].hp = 10.0
	arena.attack("0")
	tick(arena, 35)
	check(arena.target_id == 0 and arena.end_tick > 0, "clearing the pack ends the measurement")
	var finished_dps := arena.dps()
	tick(arena, 60)
	check(is_equal_approx(finished_dps, arena.dps()), "DPS stays fixed after the attempt ends")


func finger(index: int, pos: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = pos
	event.pressed = pressed
	root.push_input(event, true)


func check_touch(trial) -> void:
	trial.set_touch_mode(true)
	await process_frame
	await process_frame
	check(trial.arena.battle.actions.checkpoint(Arena.HERO).weapon == "sword"
		and trial.skill_caption("0") == Slice.label("crosscut", trial.language == "en")
		and trial.arena.battle.actions.has_spec(Arena.HERO, "0"),
		"first arena frame starts with the sword and an active Crosscut")
	check(trial.touch.visible and not trial.action_row.visible, "touch mode uses the field HUD controls")
	check(is_equal_approx(trial.stage.camera.size, FieldMap.BASE_ORTHO_HEIGHT), "arena starts at normal game zoom")
	trial.zoom.button_pressed = true
	check(is_equal_approx(trial.stage.camera.size, 14.6), "wide toggle uses the second game zoom")
	trial.zoom.button_pressed = false
	check(is_equal_approx(trial.stage.camera.size, FieldMap.BASE_ORTHO_HEIGHT), "returning restores the normal game zoom")
	var to_view: Transform2D = trial.touch.get_global_transform_with_canvas()
	var attack: Vector2 = to_view * trial.touch._sword()
	finger(2, attack, true)
	for i in 48:
		await physics_frame
	finger(2, attack, false)
	check(trial.arena.hit_count >= 2, "holding the field attack touch button repeats basic actions")
	var skill: Vector2 = to_view * trial.touch.skill_center(0)
	finger(3, skill, true)
	finger(3, skill, false)
	for i in 20:
		await physics_frame
	check(trial.arena.history.any(func(event: Dictionary): return event.kind == "damage" and event.id == "crosscut"),
		"touch technique button applies its damage")
	var player: Dictionary = trial.arena.battle.actors[Arena.HERO]
	var before: Vector2 = player.position
	var stick: Vector2 = to_view * trial.touch._stick()
	finger(1, stick, true)
	var drag := InputEventScreenDrag.new()
	drag.index = 1
	drag.position = stick + Vector2(43, 0)
	root.push_input(drag, true)
	for i in 12:
		await physics_frame
	finger(1, stick, false)
	check(player.position.distance_to(before) > 0.1 and trial.touch.axis == Vector2.ZERO,
		"dragging the floating stick moves the hero and release clears movement")
	trial.encounter.select(1)
	trial.encounter.item_selected.emit(1)
	trial.apply.pressed.emit()
	await process_frame
	var pos: Vector2 = trial.arena.battle.actors[3].position
	var local: Vector2 = trial.stage.camera.unproject_position(Vector3(pos.x, 0.85, pos.y))
	var point: Vector2 = trial.stage.get_global_transform_with_canvas() * local
	finger(4, point, true)
	finger(4, point, false)
	check(trial.arena.target_id == 3, "native touch selects the second creep by its screen position")



func check_entry() -> void:
	ProjectSettings.set_setting("forest_hunt/testing/enable_combat_arena", true)
	root.size = Vector2i(1280, 720)
	var game := Main.instantiate()
	root.add_child(game)
	await process_frame
	var modal: Control = game.hud.screens
	var chooser: Control = game.form_ui.chooser
	var direct := chooser.find_child("OpenTestArena", true, false) as Button
	check(direct != null and game.mode == game.Mode.PICK_WEAPON, "fresh test build offers the arena before choosing a weapon")
	if direct != null:
		direct.pressed.emit()
		var trial := modal.get_node("TestArena")
		check(not chooser.visible and trial.arena.scenario == "dummy", "fresh entry configures only the arena")
		await check_touch(trial)
		await check_compiled_loadout(trial)
		trial.exit.pressed.emit()
		check(chooser.visible and game.mode == game.Mode.PICK_WEAPON, "return restores the fresh build menu")
	var staff := chooser.find_child("StartWeapon_staff", true, false) as Button
	var sword := chooser.find_child("StartWeapon_sword", true, false) as Button
	check(staff != null and sword != null, "test build offers sword and staff")
	staff.pressed.emit()
	var host = game.form_controls
	check(game.blade.weapon_id == "staff" and host.runner.actions.spec(host.HERO, "0").card == "spark", "staff enters the run with its ranged card")
	game.hud.pause_game()
	var open := modal.find_child("OpenTestArena", true, false) as Button
	check(open != null and paused, "normal paused trial build offers the arena entry")
	if open != null:
		var run_time: float = game.elapsed
		open.pressed.emit()
		var trial := modal.get_node("TestArena")
		check(modal.mode == "test_arena" and trial.arena.scenario == "dummy", "opens actual arena scene")
		trial.encounter.select(1)
		trial.encounter.item_selected.emit(1)
		trial.level.get_line_edit().text = "25"
		check(trial.actions.basic.disabled, "pending trial settings block attacks")
		trial.apply.pressed.emit()
		check(trial.arena.enemies.size() == 3 and trial.arena.battle.actors[Arena.HERO].level == 25,
			"visible selectors apply level and encounter")
		trial.find_child("ArenaLoadout", true, false).pressed.emit()
		var panel: Control = trial.loadout_panel
		var view: Control = panel.loadout_view
		view.find_child("weapon_0", true, false).pressed.emit()
		view.find_child("Choice_staff", true, false).pressed.emit()
		view.find_child("ApplyChoice", true, false).pressed.emit()
		view.find_child("artifact_0", true, false).pressed.emit()
		view.find_child("Choice_moss_charm", true, false).pressed.emit()
		view.find_child("ApplyChoice", true, false).pressed.emit()
		panel.find_child("CloseLoadout", true, false).pressed.emit()
		check(trial.arena.weapon_id == "staff" and trial.actions["0"].disabled
			and trial.arena.battle.actors[Arena.HERO].stats.max_hp == 1860,
			"shared gear panel equips the staff and Moss Charm and removes incompatible Crosscut")
		trial.actions.basic.pressed.emit()
		for _step in 45:
			await physics_frame
		check(trial.arena.hit_count > 0, "button drives the staff projectile in the configured arena")
		trial.exit.pressed.emit()
		check(paused and modal.mode == "pause" and game.elapsed == run_time,
			"exit restores the pause menu with the expedition still frozen")
		game.hud.resume_game()
		check(not paused, "normal play resumes through the existing menu")
	game.hud.show_checkpoint(120.0)
	paused = true
	var from_checkpoint := modal.find_child("OpenTestArena", true, false) as Button
	check(from_checkpoint != null, "checkpoint menu offers the same direct arena entry")
	if from_checkpoint != null:
		from_checkpoint.pressed.emit()
		var trial := modal.get_node("TestArena")
		var escape := InputEventKey.new()
		escape.physical_keycode = KEY_ESCAPE
		escape.pressed = true
		trial._unhandled_key_input(escape)
		check(paused and modal.mode == "checkpoint" and from_checkpoint.is_visible_in_tree(),
			"escape returns to the checkpoint menu without starting a run")
	paused = false
	game.queue_free()
	await process_frame


func check_compiled_loadout(trial: Control) -> void:
	trial.encounter.select(0)
	trial.apply.pressed.emit()
	trial.find_child("ArenaLoadout", true, false).pressed.emit()
	var panel: Control = trial.loadout_panel
	var view: Control = panel.loadout_view
	var fighter = trial.arena
	var stopped: int = fighter.battle.core.tick
	await physics_frame
	check(fighter.battle.core.tick == stopped and not trial.arena_frame.is_visible_in_tree()
		and not trial.health.is_visible_in_tree() and not trial.apply.is_visible_in_tree(),
		"shared gear panel freezes the fight and covers the arena HUD")
	view.find_child("card_tag_0_0", true, false).pressed.emit()
	view.find_child("Choice_wave", true, false).pressed.emit()
	view.find_child("ApplyChoice", true, false).pressed.emit()
	view.find_child("artifact_0", true, false).pressed.emit()
	view.find_child("Choice_wind_sheath", true, false).pressed.emit()
	view.find_child("ApplyChoice", true, false).pressed.emit()
	check(fighter.battle.actions.spec(Arena.HERO, "0").evolution == "crescent_wave"
		and view.granted_labels.get_child_count() == 1, "Arena compiles the same card tag and sheath evolution")
	panel.find_child("CloseLoadout", true, false).pressed.emit()
	trial.set_touch_mode(true)
	await process_frame
	var at: Vector2 = trial.touch.get_global_transform_with_canvas() * trial.touch.skill_center(0)
	finger(4, at, true)
	finger(4, at, false)
	for _step in 54:
		await physics_frame
	check(fighter.total_damage > 0.0 and fighter.hit_count > 0 and fighter.battle.core.tick > stopped,
		"Touch casts the newly configured card and records damage in the arena")
	trial.apply.pressed.emit()
	check(fighter.battle.actions.spec(Arena.HERO, "0").evolution == "crescent_wave",
		"Reset restarts measurements with the edited gear")


func run() -> void:
	var arena := Arena.new()
	check_weapons(arena)
	check_skills_and_artifacts(arena)
	check_pack(arena)
	await check_entry()
	print("MB-C10: %d/%d checks" % [checks - failures, checks])
	quit(int(failures > 0))

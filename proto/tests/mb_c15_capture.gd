extends SceneTree

const Game := preload("res://game.gd")
const SIZE := Vector2i(1280, 720)
const STEP := 1.0 / 60.0

var game: Game
var folder: String


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	folder = OS.get_environment("FH_MB_C15_CAPTURE")
	if not DirAccess.dir_exists_absolute(folder):
		_fail("Set FH_MB_C15_CAPTURE to an existing directory")
		return
	root.size = SIZE
	root.content_scale_size = SIZE
	Game.launch_next_run = true
	game = preload("res://main.tscn").instantiate()
	game.profile = Game.Profile.new(folder.path_join("capture_profile.json"))
	game.words = Game.VillageText.new("ko")
	game.rng.seed = 367
	root.add_child(game)
	game.set_physics_process(false)
	game.hud.focus_pause_ready = false
	game.touch_controls.set_arena_touch(true)
	game.hud.fit_safe_area(Vector4.ZERO)
	var host = game.form_controls
	for id: String in ["wave", "pierce", "wind_sheath"]:
		host.acquire(id)
	game.hero.position = Game.FieldMap.world(Vector2(25, -15))
	game.camera.position = game.field_camera_target(game.hero.position)
	game.forest.stream_at(game.hero.position)
	var facing := Vector3(-0.8, 0, -0.6)
	game.heading = atan2(facing.x, facing.z)
	game.figure.rotation.y = game.heading
	var target := game.enemies._spawn(game, "horn_boar", false, game.hero.position + facing * 2.75)
	target.stats = target.stats.duplicate()
	target.stats.merge({"hp": 1000.0, "aggro": 0.0}, true)
	target.hp = 1000.0
	await create_timer(0.6).timeout

	await tap(game.form_ui.loadout_button)
	if not paused or not is_instance_valid(game.form_ui.loadout_panel):
		_fail("Field loadout did not open on touch")
		return
	var view: Control = game.form_ui.loadout_view
	await pick(view, "basic_tag_0")
	await pick(view, "Choice_pierce")
	if not view.find_child("ApplyChoice", true, false).disabled \
			or view.rejection_label.text != "관통 태그는 검기처럼 날아가는 공격에만 붙습니다.":
		_fail("Incompatible contact tag can be applied")
		return
	if not await save_frame("01-pierce-refused.jpg"):
		return
	await create_timer(0.8).timeout
	await pick(view, "BackToItems")
	await pick(view, "Choice_wave")
	if host.runner.actions.spec(host.HERO, "basic").deliveries.size() != 1 or not view.preview_label.text.contains("사거리"):
		_fail("Wave preview changed the live action or omitted reach")
		return
	await pick(view, "ApplyChoice")
	await pick(view, "card_tag_0_0")
	await pick(view, "Choice_wave")
	await pick(view, "ApplyChoice")
	await pick(view, "artifact_0")
	await pick(view, "Choice_wind_sheath")
	await pick(view, "ApplyChoice")
	await pick(view, "card_0")
	if view.detail_label.text.contains("위력") or not view.detail_label.text.contains("마나 15 · 재사용 6초"):
		_fail("Card description does not show player-facing mana and cooldown")
		return
	if not await save_frame("02-equipped.jpg"):
		return
	await create_timer(0.8).timeout
	await pick(game.form_ui.loadout_panel, "CloseLoadout")
	if paused or host.runner.actions.spec(host.HERO, "0").evolution != "crescent_wave":
		_fail("Confirmed gear did not reach the resumed field")
		return
	var release := []
	host.runner.actions.released.connect(func(_id: int, _owner: int, spec: Dictionary, _aim: Dictionary):
		if spec.evolution == "crescent_wave":
			release.append(spec.evolution))
	var hp_before: float = target.hp
	for _i in 34:
		game.step_simulation(STEP)
		await process_frame
	game.blade.focus = target
	var event := InputEventKey.new()
	event.keycode = KEY_Q
	event.pressed = true
	root.push_input(event, true)
	for _i in 38:
		game.step_simulation(STEP)
		await process_frame
	if release.size() != 1 or target.hp >= hp_before:
		_fail("Evolved field cast did not damage the boar")
		return
	print("MB-C15 field touch: rejected pierce, previewed wave, equipped tags and artifact, evolved strike HP %s -> %s"
		% [hp_before, target.hp])
	if not await capture_arena():
		return
	game.free()
	quit()


func capture_arena() -> bool:
	ProjectSettings.set_setting("forest_hunt/testing/enable_combat_arena", true)
	game.hud.pause_game()
	var modal: Control = game.hud.screens
	await pick(modal, "OpenTestArena")
	var trial := modal.get_node("TestArena")
	trial.set_touch_mode(true)
	if trial.arena.runner.actions.checkpoint(1).weapon != "sword" or trial.skill_caption("0") != "횡베기":
		_fail("Arena did not start with the sword and Crosscut")
		return false
	if not await save_frame("07-arena-default.jpg"):
		return false
	await create_timer(1.0).timeout
	var before_open: int = trial.arena.battle.core.tick
	await pick(trial, "ArenaLoadout")
	var panel: Control = trial.loadout_panel
	if panel == null:
		_fail("Arena loadout did not open")
		return false
	var stopped: int = trial.arena.battle.core.tick
	await physics_frame
	if trial.arena_frame.is_visible_in_tree() or trial.health.is_visible_in_tree() or trial.apply.is_visible_in_tree() \
			or stopped < before_open or trial.arena.battle.core.tick != stopped:
		_fail("Arena HUD remained visible or battle advanced while equipping")
		return false
	var view: Control = panel.loadout_view
	await pick(view, "artifact_0")
	await pick(view, "Choice_moss_charm")
	if not view.preview_label.text.contains("최대 체력 +60") or not view.preview_label.text.contains("초당 체력 회복 +1") \
			or view.preview_label.text.contains(".0") or not await save_frame("03-arena-preview.jpg"):
		_fail("Arena preview omitted the health delta")
		return false
	await pick(view, "ApplyChoice")
	await pick(panel, "CloseLoadout")
	var skill: Vector2 = trial.touch.get_global_transform_with_canvas() * trial.touch.skill_center(0)
	await touch_at(skill)
	await create_timer(1.1).timeout
	if trial.arena.total_damage <= 0.0:
		_fail("Arena did not record the configured card's hit")
		return false
	print("MB-C15 arena touch: equipped moss charm, damage %s, maximum HP %s" %
		[trial.arena.total_damage, trial.arena.battle.actors[1].stats.max_hp])
	return await save_frame("04-arena-fight.jpg")


func pick(parent: Control, node_name: String) -> void:
	await tap(parent.find_child(node_name, true, false) as Button)


func tap(button: Button) -> void:
	if button == null or not button.is_visible_in_tree() or button.disabled:
		_fail("Touch target unavailable: %s" % button)
		return
	await process_frame
	await process_frame
	var scroll := button.get_parent()
	while scroll != null and not scroll is ScrollContainer:
		scroll = scroll.get_parent()
	if scroll != null:
		scroll.ensure_control_visible(button)
		await process_frame
	var point := button.get_global_transform_with_canvas() * (button.size * 0.5)
	await touch_at(point)
	await create_timer(0.24).timeout


func touch_at(point: Vector2) -> void:
	for pressed in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.position = point
		touch.index = 0
		touch.pressed = pressed
		Input.parse_input_event(touch)
		await process_frame


func save_frame(name: String) -> bool:
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	if frame.get_size() == SIZE and frame.save_jpg(folder.path_join(name), 0.88) == OK:
		return true
	_fail("Capture failed: " + name)
	return false


func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)

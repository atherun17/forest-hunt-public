extends SceneTree

const Game := preload("res://game.gd")
const Scratch := preload("test_scratch.gd")
const FPS := 20
const SIM_STEP := 1.0 / 60.0
const DURATION_SECONDS := 10.2

var game: Game
var output: String
var phone: bool


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var args := OS.get_cmdline_user_args()
	output = args[0] if not args.is_empty() else ""
	phone = "--phone" in args
	var measure_only := output.is_empty() or "--measure-only" in args
	root.content_scale_size = Vector2i(1280, 720)
	root.size = Vector2i(1600, 720) if phone else Vector2i(1280, 720)
	if not output.is_empty():
		DirAccess.make_dir_recursive_absolute(output)
	var scratch := Scratch.create("sl07-borg-camera")
	game = preload("res://main.tscn").instantiate()
	game.profile = Game.Profile.new(scratch.path_join("save.json"))
	game.words = Game.VillageText.new("ko")
	game.audio.playback_enabled = false
	Game.launch_next_run = true
	root.add_child(game)
	game.set_physics_process(false)
	game.hud.focus_pause_ready = false
	game.rng.seed = 509
	game.form_ui._pick_weapon("sword")
	game.profile.set_auto_blade(false)
	game.touch_controls.set_arena_touch(phone)
	game.hunt_trails.nest_revealed = true
	var nest := game.hunt_trails.nest
	game.hero.position = Game.FieldMap.world(nest + Vector2(-5.65, 2.0))
	game.camera.position = game.field_camera_target(game.hero.position)
	game.forest.stream_at(game.hero.position)
	game.sync_hud()
	for i in 4:
		await process_frame
	# Start the fight replay when the approach has cleared the HUD.
	for tick in 240:
		if game.bosses.borg_body() != null:
			break
		game.step_simulation(SIM_STEP)
	var samples: Array[Dictionary] = []
	var failures: Array[String] = []
	var field_size := game.camera.size
	var field_basis := game.camera.basis
	var saw_title := false
	var dodge_action := &"east"
	var charge_exit := -1
	var next_warning := -1
	var next_attack := -1
	var dodge_hp := -1.0
	var followup_dodge: StringName
	var followup_hp := -1.0
	var saw_charge_warning := false
	var checked_boss_arrow := false
	for frame in roundi(DURATION_SECONDS * FPS):
		if frame == 67 or frame == 78:
			move(&"south", frame == 67)
		if frame == 88:
			dodge_hp = game.hp
			var core := game.bosses.borg_body()
			if core != null and core.cast.get("stage") == "warning":
				var direction: Vector3 = core.cast.dir
				if absf(direction.dot(Game.FieldMap.ACROSS_N)) > absf(direction.dot(Game.FieldMap.DOWN_N)):
					dodge_action = &"south"
			move(dodge_action, true)
			game.blade.request_dash()
		elif frame == 94:
			move(dodge_action, false)
		if frame == 101 or frame == 151:
			move(&"east", frame == 101)
		if (frame == 166 and followup_dodge.is_empty()) or frame == 195:
			move(&"west", frame == 166)
		if next_warning >= 0 and frame == next_warning + 1:
			var core := game.bosses.borg_body()
			if core != null and core.cast.get("row", {}).get("id") == "lunar_shockwave":
				# Sidestep the actual warning. Near the field corner one side may be blocked.
				followup_hp = game.hp
				followup_dodge = shockwave_dodge(core.cast)
				move(&"west", false)
				move(followup_dodge, true)
				game.blade.request_dash()
		if not followup_dodge.is_empty() and frame == next_warning + FPS:
			move(followup_dodge, false)
		for tick in 3:
			var before := game.camera.position
			game.step_simulation(SIM_STEP)
			var target := game.field_camera_target(game.hero.position)
			var expected := before.lerp(target, 1.0 - exp(-Game.CameraRig.FOLLOW_RATE * SIM_STEP))
			if not game.camera.position.is_equal_approx(expected) or not game.camera.basis.is_equal_approx(field_basis) \
					or not is_equal_approx(game.camera.size, field_size):
				failures.append("Frame %d: expected field camera at %s, got %s" % [frame, expected, game.camera.position])
		game.sync_hud()
		if not measure_only:
			await process_frame
			await RenderingServer.frame_post_draw
			var image := root.get_texture().get_image()
			if (image.get_size() != root.size or image.save_jpg(output.path_join("%03d.jpg" % frame), 0.92) != OK):
				failures.append("Failed to save viewport at frame %d" % frame)
				break
		var sample := {"frame": frame, "height_m": game.camera.size, "camera": _point(game.camera.position)}
		var core := game.bosses.borg_body()
		if core != null and core.id == "borg":
			if not checked_boss_arrow:
				checked_boss_arrow = true
				if not boss_arrow_at_edge(core):
					failures.append("Borg's arrow must mark the edge only while his head is outside the viewport")
			sample["age"] = core.age
			sample["cast"] = core.cast.get("stage", "")
			sample["pattern"] = core.cast.get("row", {}).get("id", "")
			sample["hero_clip"] = String(game.motion.player.current_animation) if game.motion.player else ""
			sample["hero_ground"] = _point(game.hero.position)
			sample["boss_ground"] = _point(core.position)
			sample["hp"] = game.hp
			sample["warning_arrows"] = game.bosses.warning_exits(game.camera).size()
			sample["title_alpha"] = game.hud.borg_title_alpha
			var boss_arrow := game.bosses.offscreen_borg_direction(game.camera, core)
			sample["boss_arrow"] = not boss_arrow.is_zero_approx()
			saw_title = saw_title or game.hud.borg_title_alpha > 0.0
			if sample.pattern == "moonlit_charge" and sample.cast == "warning" and charge_exit == -1:
				saw_charge_warning = saw_charge_warning or charge_warning_readable(core, sample.warning_arrows)
			if charge_exit == -1 and sample.pattern == "moonlit_charge" and sample.cast in ["stun", "recover"]:
				if ((Game.FieldMap.local(core.position) - nest) / Game.FieldMap.PREY_NEST_RADII).length_squared() > 1.0:
					charge_exit = frame
					if game.hp != dodge_hp:
						failures.append("Yejun took damage while dodging the first charge")
			if charge_exit != -1 and next_warning == -1 and sample.cast == "warning":
				next_warning = frame
			if next_warning != -1 and next_attack == -1 and sample.cast == "attack":
				next_attack = frame
		samples.append(sample)
	if charge_exit == -1 or samples.size() - 1 - charge_exit < 2 * FPS:
		failures.append("Expected two seconds of footage after Borg finishes charging outside the nest")
	if next_attack == -1:
		failures.append("Expected to see the next attack after the charge")
	if followup_hp >= 0.0 and game.hp < followup_hp:
		failures.append("Yejun took damage while sidestepping the shockwave")
	if not saw_charge_warning:
		failures.append("Expected the first charge warning and Yejun to be readable with the field camera")
	if not saw_title or game.hud.borg_title_alpha > 0.0:
		failures.append("Expected the first-sighting title to appear and fade before combat")
	if not checked_boss_arrow:
		failures.append("Expected to check the edge arrow in the Borg encounter")
	for problem in failures.slice(0, 20):
		printerr(problem)
	game.free()
	Scratch.clear(scratch)
	if not output.is_empty():
		var result := FileAccess.open(output.path_join("measurements.json"), FileAccess.WRITE)
		result.store_string(JSON.stringify({"viewport": [root.size.x, root.size.y], "fps": FPS,
				"charge_end_frame": charge_exit, "next_warning_frame": next_warning, "next_attack_frame": next_attack,
				"frames": samples, "failures": failures}, "\t") + "\n")
		result.close()
	print("SL-07: %d frames, charge end %d, next warning %d, %d failures" % [
		samples.size(), charge_exit, next_warning, failures.size()])
	quit(0 if failures.is_empty() else 1)


func boss_arrow_at_edge(core: Game.Bosses.Target) -> bool:
	var camera := game.camera
	var anchor := camera.position
	var right := camera.basis.x
	var face := core.visual.to_global(Game.Bosses.BORG_FACE.get_center())
	camera.position += right * right.dot(face - anchor)
	var hidden_when_visible := game.bosses.offscreen_borg_direction(camera, core).is_zero_approx()
	camera.position -= right * camera.size * 2.0
	var direction := game.bosses.offscreen_borg_direction(camera, core)
	camera.position = anchor
	var extent := Vector2(22, 22)
	var edge := extent + Vector2(3, 3)
	var corner := game.hud.size - edge
	var at := Game.HUD.HudEdge.safe_anchor(game.hud.size, direction, extent, extent,
		Vector2(3, 3), game.hud.field_plates(), true)
	return hidden_when_visible and direction.x > 0.0 and at.is_finite() and (at.x == edge.x
		or at.x == corner.x or at.y == edge.y or at.y == corner.y)


func charge_warning_readable(core: Game.Bosses.Target, exit_count: int) -> bool:
	var view := root.get_visible_rect()
	if not view.has_point(game.camera.unproject_position(game.hero.position)):
		return false
	if exit_count > 0:
		return true
	if core.cast.nodes.is_empty():
		return false
	for marker: MeshInstance3D in core.cast.nodes:
		for vertex: Vector2 in marker.get_meta("warning_outline"):
			var at := marker.to_global(Vector3(vertex.x, 0.0, vertex.y))
			if not view.has_point(game.camera.unproject_position(at)):
				return false
	return true


func shockwave_dodge(cast: Dictionary) -> StringName:
	var aim: Vector3 = cast.dir
	var across := absf(aim.dot(Game.FieldMap.ACROSS_N)) >= absf(aim.dot(Game.FieldMap.DOWN_N))
	var side := Game.FieldMap.DOWN_N if across else Game.FieldMap.ACROSS_N
	var hero := game.hero.position
	var forward: Vector3 = game.regions.clamp_position(hero + side * 4.0, Game.FieldMap.HERO_MARGIN)
	var back: Vector3 = game.regions.clamp_position(hero - side * 4.0, Game.FieldMap.HERO_MARGIN)
	if forward.distance_squared_to(cast.origin) >= back.distance_squared_to(cast.origin):
		return &"south" if across else &"east"
	return &"north" if across else &"west"


func move(action: StringName, pressed: bool) -> void:
	if not phone:
		if pressed:
			Input.action_press(action)
		else:
			Input.action_release(action)
		return
	var stick := Vector2(155, 478)
	var directions := {&"east": Vector2.RIGHT, &"west": Vector2.LEFT, &"south": Vector2.DOWN, &"north": Vector2.UP}
	var to: Vector2 = stick + directions[action] * 86.0
	var touch := InputEventScreenTouch.new()
	touch.position = stick if pressed else to
	touch.pressed = pressed
	root.push_input(touch, true)
	if pressed:
		var drag := InputEventScreenDrag.new()
		drag.position = to
		root.push_input(drag, true)


func _point(world: Vector3) -> Array[float]:
	return [world.x, world.y, world.z]

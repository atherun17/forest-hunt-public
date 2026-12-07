extends SceneTree

const Game := preload("res://game.gd")
const Companion := preload("res://art/companion_motion.gd")
const Scratch := preload("test_scratch.gd")
const RESOLUTION := Vector2i(1280, 720)

var game: Game
var ally: Node3D
var scratch: String
var folder := ""
var failed := false
var checks := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		folder = args[0]
		if DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(folder) != OK:
			printerr("Pass a writable directory to a rendered run")
			quit(1)
			return
	root.size = RESOLUTION
	root.content_scale_size = RESOLUTION
	scratch = Scratch.create("ms-c05-occlusion")
	Game.launch_next_run = true
	game = preload("res://main.tscn").instantiate() as Game
	game.profile = Game.Profile.new(scratch.path_join("profile.json"))
	game.audio.playback_enabled = false
	game.rng.seed = 435
	seed(435)
	root.add_child(game)
	check((game.town._actor_ink.holder == null) == (DisplayServer.get_name() == "headless"),
		"headless gameplay skips render-only actor work")
	game.town._bind_actor_ink()
	game.set_physics_process(false)
	game.set_process(false)
	game.form_ui._pick_weapon("sword")
	game.hud.focus_pause_ready = false
	game.camp.set_process(false)
	game.town.set_physics_process(false)
	game.touch_controls.live = false
	game.touch_controls.hide()
	for tween in get_processed_tweens():
		tween.pause()
	for foe in game.pack.duplicate():
		game.enemies.forget(foe)
		game.pack.erase(foe)
		foe.free()
	game.enemies.crowd.refresh()
	ally = Node3D.new()
	game.add_child(ally)
	check(Companion.mount(ally, "lina") != null, "live field companion mounts")
	paused = true

	await boss_case()
	await tree_case()
	await building_case()
	await process_frame
	game.queue_free()
	await process_frame
	await process_frame
	Scratch.clear(scratch)
	print("MS-C05 %s (%d checks)" % ["FAIL" if failed else "PASS", checks])
	quit(1 if failed else 0)


func boss_case() -> void:
	var borg := game.bosses._spawn(game, game.bosses.encounters.boss, true, 0)
	var at := Game.FieldMap.world(Game.FieldMap.PREY_NEST)
	borg.position = at
	borg.rotation.y = -0.45
	game.bosses._position_parts(borg)
	place(at, 2.35, 0.70, true)
	var boss_mesh := borg.visual.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var boss_paint := boss_mesh.get_active_material(0)
	await pair("01-borg-night", true)
	check(boss_mesh.get_active_material(0) == boss_paint, "Borg paint stays opaque")
	if not folder.is_empty():
		await benchmark()
	borg.position -= ground_toward_camera() * 7.0
	game.bosses._position_parts(borg)
	await pair("01-borg-revealed", false)
	game.bosses.active.erase(borg)
	borg.hide()
	for part in borg.parts:
		part.hide()


func tree_case() -> void:
	var forest := game.forest
	var field := Game.FieldMap.world(Vector2(34.0, 20.0))
	forest.stream_at(field)
	var batch: MultiMeshInstance3D
	var index := -1
	for id in ["tree_a", "tree_b", "pine_a", "pine_b"]:
		batch = forest.get_node("Prop_" + id) as MultiMeshInstance3D
		if batch.multimesh.instance_count > 1:
			index = nearest_tree(batch, field)
			break
	check(index >= 0, "seeded large field tree exists")
	if index < 0:
		return
	var poses: Array = batch.get_meta("spots")
	var pose: Transform3D = poses[index]
	var at := batch.to_global(pose.origin)
	place(at, 5.1, 0.49, true)
	index = nearest_tree(batch, at)
	check(index >= 0, "tree remains in the active scenery stream")
	if index < 0:
		return
	await pair("02-tree-night", true)
	var fade: Dictionary = forest.tree_occlusion._batches[batch].indexes
	check(fade.has(index), "occluding tree fades")
	check(fade.size() < batch.multimesh.instance_count, "another tree in the same batch stays opaque")
	if not folder.is_empty():
		check(batch.multimesh.get_instance_custom_data(index).a > 0.5, "fade bit reaches the renderer")
	var step_out := ground_toward_camera() * 7.8
	game.hero.position += step_out
	ally.position += step_out
	await pair("02-tree-revealed", false)
	check(not forest.tree_occlusion._batches[batch].indexes.has(index), "revealed tree restores")


func building_case() -> void:
	var at: Vector3 = game.town.ground.get_node("inn").global_position
	place(at, 2.65, 0.70, true)
	await pair("03-inn-night", true)
	var swap: Array = game.town._buildings["inn"][0]
	var mesh: MeshInstance3D = swap[0]
	check(mesh.get_active_material(maxi(0, swap[1])) == swap[3], "inn uses existing ordered fade")
	var right := game.camera.global_basis.x
	var forward := ground_toward_camera()
	game.hero.position = at + right * 4.7 + forward * 1.35
	ally.position = at + right * 5.9 + forward * 1.35
	await pair("03-inn-revealed", false)
	check(mesh.get_active_material(maxi(0, swap[1])) != swap[3], "revealed inn restores")


func nearest_tree(batch: MultiMeshInstance3D, at: Vector3) -> int:
	var best := INF
	var result := -1
	var poses: Array = batch.get_meta("spots", [])
	for i in poses.size():
		var pose: Transform3D = poses[i]
		var distance := batch.to_global(pose.origin).distance_squared_to(at)
		if distance < best:
			best = distance
			result = i
	return result


func place(at: Vector3, rear: float, gap: float, night: bool) -> void:
	var forward := ground_toward_camera()
	var right := game.camera.global_basis.x
	game.hero.position = at - forward * rear - right * gap
	ally.position = at - forward * rear + right * gap
	game.figure.rotation.y = 1.05
	ally.rotation.y = -0.8
	game.camera.size = 10.0
	game.camera.position = game.field_camera_target(at - forward * 0.8)
	game.forest.stream_at(game.hero.position)
	game.night = night
	game.elapsed = float(Game.DayClock.RULES.day_clock.night_at_sec) + 13.0 if night else 0.0
	game.night_blend = float(night)
	game._apply_night_blend()
	game._update_firelight()
	game.town.set_night(night)
	game.motion.step(1.0 / 60.0, false, 1.0)
	game.sync_hud()
	game.hud.queue_redraw()


func ground_toward_camera() -> Vector3:
	var toward := Game.FIELD_CAMERA_OFFSET
	toward.y = 0.0
	return toward.normalized()


func pair(label: String, covered: bool) -> void:
	game.town.occlusion_enabled = false
	game.town._sample_occlusion(game)
	check(not ink_visible(game.hero) and not ink_visible(ally), label + " off")
	var previous: Image
	if not folder.is_empty():
		previous = await shot()
	game.town.occlusion_enabled = true
	game.town._sample_occlusion(game)
	check(ink_visible(game.hero) == covered, label + " hero candidate")
	check(ink_visible(ally) == covered, label + " companion candidate")
	if folder.is_empty():
		return
	var current := await shot()
	var fade_only := previous
	if covered:
		game.town._actor_ink.holder.hide()
		fade_only = await shot()
		game.town._actor_ink.holder.show()
	for actor: Node3D in [game.hero, ally]:
		var pixel := game.camera.unproject_position(actor.global_position + Vector3.UP)
		var count := changed(fade_only, current, Rect2i(Vector2i(pixel) - Vector2i(46, 69), Vector2i(92, 138)))
		print("%s %s ink_pixels=%d" % [label, "hero" if actor == game.hero else "ally", count])
		check(count > 60 if covered else count == 0, label + " rendered actor change")
	check(current.save_png(folder.path_join(label + "-on.png")) == OK, label + " write enabled")
	check(previous.save_png(folder.path_join(label + "-off.png")) == OK, label + " write disabled")


func ink_visible(actor: Node3D) -> bool:
	for entry: Array in game.town._actor_ink._actors.get(actor, {}).values():
		if entry[0].is_visible_in_tree():
			return true
	return false


func shot() -> Image:
	for i in 3:
		await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func changed(a: Image, b: Image, rect: Rect2i) -> int:
	var total := 0
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var first := a.get_pixel(x, y)
			var second := b.get_pixel(x, y)
			if absf(first.r - second.r) + absf(first.g - second.g) + absf(first.b - second.b) > 0.10:
				total += 1
	return total


func benchmark() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	for enabled in [false, true, true, false]:
		game.town.occlusion_enabled = enabled
		game.town._next_occlusion = 0
		var values := PackedFloat64Array()
		for i in 150:
			var start := Time.get_ticks_usec()
			game.town.update_occlusion(game)
			await RenderingServer.frame_post_draw
			if i >= 30:
				values.append((Time.get_ticks_usec() - start) / 1000.0)
		values.sort()
		print("desktop occlusion=%s n=%d median_ms=%.3f p95_ms=%.3f" % [enabled, values.size(), values[60], values[113]])


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failed = true
		printerr("FAIL " + label)

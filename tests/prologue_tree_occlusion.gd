extends SceneTree

const Cradle := preload("res://prologue/escape.gd")
const Pilot := preload("prologue/input_pilot.gd")
const Sight := preload("res://actor_occlusion.gd")
const DT := 1.0 / 60.0
var failures := 0
var checks := 0
var capture_dir := ""
var movie := false
var recorded_frames := 0
var attacks := 0
var dodges := 0
var hurt := 0

func record() -> void:
	if movie:
		await process_frame
		recorded_frames += 1

func advance(c: Cradle) -> void:
	c.vfx._process(DT)
	c._process(DT)
	c._physics_process(DT)

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="):
			capture_dir = arg.trim_prefix("--capture-dir=")
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	print("PASS " if ok else "FAIL ", label)
	if not ok: failures += 1

func step(c: Cradle, pilot: Pilot, goal: Vector3) -> void:
	var d := (goal - c.hero.position).slide(Vector3.UP)
	var drive := d.normalized() if d.length() > .10 else Vector3.ZERO
	pilot.drive(Vector2(drive.dot(Cradle.Field.ACROSS_N), drive.dot(Cradle.Field.DOWN_N)))
	advance(c)

func blockers(c: Cradle, at: Vector3) -> Dictionary:
	var rays := Sight.rays(c.camera, at, c.stage.OCCLUSION_HEIGHT, c.stage.OCCLUSION_HALF_WIDTH)
	var found := {}
	for batch in c.stage.tree_occlusion._batches.values():
		if batch.dirty: c.stage.tree_occlusion._refresh_bounds(batch)
		for i in batch.bounds.size():
			var count := 0
			for ray in rays:
				if batch.tree_bounds.intersects_segment(batch.inverse[i] * ray[0], batch.inverse[i] * ray[1]) != null:
					count += 1
			if count: found[[batch.node, i]] = count
	return found

func total(hits: Dictionary) -> int:
	var count := 0
	for n in hits.values(): count += n
	return count

func shot(path: String = "") -> Image:
	await process_frame
	await RenderingServer.frame_post_draw
	await process_frame
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	check(frame.get_size() == Vector2i(1280, 720), "1280x720 frame")
	if not path.is_empty():
		check(frame.save_jpg(path, .87) == OK, "saved " + path.get_file())
	return frame

func run() -> void:
	root.size = Vector2i(1280, 720)
	root.content_scale_size = root.size
	movie = not Engine.get_write_movie_path().is_empty()
	var pilot := Pilot.new(root)
	var c := Cradle.new()
	c.start_chapter = 8
	root.add_child(c)
	c.set_physics_process(false)
	c.set_process(false)
	c.vfx.set_process(false)
	for tick in 3600:
		pilot.step(c)
		c.vfx._process(DT)
		c._process(DT)
		c._physics_process(DT)
		if c.pack.beat == c.Pack.Beat.CIRCLE: break
		if tick % 120 == 0: await process_frame
	check(c.pack.beat == c.Pack.Beat.CIRCLE, "real chapter 8 inputs reach the live dog fight")
	check(c.stage.tree_occlusion._batches.size() >= 4, "slope trees registered")
	var start := c.hero.position
	# Reach the upper combat verge where a trunk crosses the actor.
	var best := Vector3(34.0, c.stage.ground(34.0), -5.2)
	var highest := 0
	var movie_start := Engine.get_process_frames()
	c.manual_strike.connect(func(_at, _facing): attacks += 1)
	c.dodged.connect(func(_direction): dodges += 1)
	c.pack.contact.connect(func(kind, _direction, _stop, _kick):
		if kind == &"rush": hurt += 1)
	var render := DisplayServer.get_name() != "headless"
	if render and not capture_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(capture_dir)
	for tick in 240:
		step(c, pilot, best)
		var count := total(blockers(c, c.hero.position))
		highest = maxi(highest, count)
		if movie and tick % 2 == 0: await record()
		if count >= 5 and c.hero.position.distance_to(best) < .10: break
		if tick % 120 == 0: await process_frame
	pilot.drive(Vector2.ZERO)
	var covered := blockers(c, c.hero.position)
	print("combat hero=", c.hero.position, " blocked rays=", total(covered), " peak=", highest)
	check(not covered.is_empty(), "a playable combat position is occluded")
	check(c.chapter == 7 and c.pack.beat != c.Pack.Beat.CLEAR, "still in the hound encounter")
	for key in covered:
		var batch = c.stage.tree_occlusion._batches[key[0]]
		check(batch.indexes.has(key[1]), "blocking tree is selected")
		var paint := batch.node.material_override as ShaderMaterial
		check(paint != null and paint.shader.code.contains("fade_instance = INSTANCE_CUSTOM.a")
			and not paint.shader.code.contains("COLOR.g > COLOR.r") and not paint.shader.code.contains("FRAGCOORD"), "whole selected tree is removed from the opaque pass")
		var veil := paint.next_pass as ShaderMaterial
		check(veil != null and veil.shader.code.contains("ALPHA = 0.10") and veil.shader.code.contains("depth_draw_never"), "soft alpha whole tree, no stipple")
		if render: check(batch.node.multimesh.get_instance_custom_data(key[1]).a > .5, "render fade flag is set")
	# A hound alone at the covered position must also select a blocking tree.
	var dog: Node3D = c.pack.dogs[0]
	var dog_position := dog.global_position
	dog.global_position = c.hero.global_position
	c.stage.update_occlusion(c.camera, null, null, null, [dog])
	var dog_selected := false
	for key in covered:
		if c.stage.tree_occlusion._batches[key[0]].indexes.has(key[1]): dog_selected = true
	check(dog_selected, "hound alone selects its blocking tree")
	dog.global_position = dog_position
	c.stage.update_occlusion(c.camera, c.hero, c.figure, c.stage.lina)
	if render and not capture_dir.is_empty():
		# Same pose/camera, only the effect changes. Keep all gameplay actors and HUD.
		c.stage.tree_occlusion.update({}, {})
		for batch in c.stage.tree_occlusion._batches.values(): batch.node.hide()
		var hidden := await shot()
		hidden.save_png(capture_dir.path_join("c3-hidden.png"))
		for batch in c.stage.tree_occlusion._batches.values(): batch.node.show()
		var visible := await shot(capture_dir.path_join("00-before.jpg"))
		visible.save_png(capture_dir.path_join("c3-visible.png"))
		c.stage.update_occlusion(c.camera, c.hero, c.figure, c.stage.lina)
		var faded := await shot(capture_dir.path_join("01-after.jpg"))
		faded.save_png(capture_dir.path_join("c3-faded.png"))
		var before := Image.load_from_file(capture_dir.path_join("00-before.jpg"))
		var after := Image.load_from_file(capture_dir.path_join("01-after.jpg"))
		# Exclude both actors: changed pixels should come from foliage.
		var hero_px := c.camera.unproject_position(c.hero.global_position + Vector3.UP * .85)
		var lina_px := c.camera.unproject_position(c.stage.lina.global_position + Vector3.UP * .85)
		print("actor pixels: ", hero_px, " ", lina_px)
		var hero_changed := 0
		var feet := c.camera.unproject_position(c.hero.global_position)
		var head := c.camera.unproject_position(c.hero.global_position + Vector3.UP * 1.85)
		var rect := Rect2i(int(minf(feet.x, head.x) - 90), int(minf(feet.y, head.y) - 30), 180, int(absf(feet.y - head.y) + 60)).intersection(Rect2i(0, 0, 1280, 720))
		for y in range(rect.position.y, rect.end.y):
			for x in range(rect.position.x, rect.end.x):
				var v := visible.get_pixel(x, y)
				var f := faded.get_pixel(x, y)
				if maxf(absf(v.r-f.r), maxf(absf(v.g-f.g), absf(v.b-f.b))) > .04: hero_changed += 1
		check(hero_changed > 0, "tree fading changes pixels in hero screen box: %d" % hero_changed)
		var changed := 0
		for y in range(0, 720, 4):
			for x in range(0, 1280, 4):
				var pixel := Vector2(x, y)
				if pixel.distance_to(hero_px) < 150.0 or pixel.distance_to(lina_px) < 150.0: continue
				var a := before.get_pixel(x, y)
				var b := after.get_pixel(x, y)
				if maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b))) > .10:
					changed += 1
		check(changed > 100, "rendered foliage transparency changes pixels away from actors: %d" % changed)
	# Walk back via the usual input/physics path. Check restoration when the
	# actual line of sight clears, not by writing the renderer's custom data.
	var restored := false
	for tick in 240:
		step(c, pilot, start)
		var still := blockers(c, c.hero.position)
		restored = true
		for key in covered:
			if still.has(key) or c.stage.tree_occlusion._batches[key[0]].indexes.has(key[1]):
				restored = false
				break
		if movie and tick % 2 == 0: await record()
		if restored:
			for key in covered:
				if render: check(key[0].multimesh.get_instance_custom_data(key[1]).a < .5, "cleared tree's GPU flag is reset")
			break
		if tick % 120 == 0: await process_frame
	check(restored, "trees restore after walking out")
	if render and not capture_dir.is_empty(): await shot(capture_dir.path_join("02-restored.jpg"))
	# Continue with real combat inputs at normal speed. The encounter driver
	# follows the warning, dashes across the lane and swings on recovery.
	if movie:
		for tick in 660:
			if c.pack.beat in [c.Pack.Beat.OFF, c.Pack.Beat.CLEAR]: break
			pilot.step(c)
			advance(c)
			if tick % 2 == 0: await record()
		print("movie frames=", recorded_frames, " start_frame=", movie_start, " total_frames=", Engine.get_process_frames(),
			" attacks=", attacks, " dodges=", dodges, " rush_contacts=", hurt)
		check(recorded_frames >= 300, "at least ten seconds of normal speed movement/combat")
		check(attacks > 0 and dodges > 0, "actual attack and dodge inputs occurred")
	pilot.drive(Vector2.ZERO)
	c.free()
	print("prologue_tree_occlusion: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)

extends SceneTree

# Touch walking plays the hero's clips, in the field and in town. The hero is
# skinned by its own toon shader (art/hero_skin.gd), so no engine Skin may be
# left on the figure: that pass is what phone drivers dropped, leaving a
# bind-pose hero sliding across the ground.
const Arena := preload("res://game.gd")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")
var checks := 0
var fails := 0

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		push_error(message)

func _initialize() -> void:
	call_deferred("run")

func tap(index: int, at: Vector2, pressed := true) -> InputEventScreenTouch:
	var finger := InputEventScreenTouch.new()
	finger.index = index
	finger.position = at
	finger.pressed = pressed
	return finger

func settle() -> void:
	await process_frame
	await process_frame

func flat(at: Vector3) -> Vector2:
	return Vector2(at.x, at.z)

# Shader skinning only: every skinned piece converted, its looks flagged.
func check_shader_skin(figure: Node3D, motion, where: String) -> void:
	var meshes := figure.find_children("*", "MeshInstance3D", true, false)
	var engine_skinned := 0
	for piece in meshes:
		if (piece as MeshInstance3D).skin != null:
			engine_skinned += 1
	check(engine_skinned == 0, "%s: no MeshInstance3D keeps an engine Skin (%d left)" % [where, engine_skinned])
	check(not motion.skin.palettes.is_empty() and motion.skin.skeleton != null, "%s: hero figure bound to shader skinning" % where)
	var looks := 0
	var flagged := 0
	for palette in motion.skin.palettes:
		check(palette.rows.size() == palette.bones.size() * 3 and palette.bones.size() <= motion.skin.MAX_BINDS, "%s: palette sized to its binds" % where)
		for look in palette.materials:
			looks += 1
			if look.get_shader_parameter(&"bone_skin") == true:
				flagged += 1
	check(looks > 0 and flagged == looks, "%s: every skinned look has bone_skin on (%d/%d)" % [where, flagged, looks])
	for piece in meshes:
		var mesh := (piece as MeshInstance3D).mesh
		if mesh is ArrayMesh and (mesh as ArrayMesh).get_surface_count() > 0 and (mesh as ArrayMesh).surface_get_format(0) & Mesh.ARRAY_FORMAT_CUSTOM0:
			check(not ((mesh as ArrayMesh).surface_get_format(0) & Mesh.ARRAY_FORMAT_BONES), "%s: converted mesh %s drops engine bone arrays" % [where, piece.name])

func rows_of(motion) -> PackedVector4Array:
	var all := PackedVector4Array()
	for palette in motion.skin.palettes:
		all.append_array(palette.rows)
	return all

func rows_moved(a: PackedVector4Array, b: PackedVector4Array) -> float:
	var most := 0.0
	for i in mini(a.size(), b.size()):
		most = maxf(most, (a[i] - b[i]).length())
	return most

func shader_rows(motion) -> PackedVector4Array:
	var all := PackedVector4Array()
	for palette in motion.skin.palettes:
		all.append_array(palette.materials[0].get_shader_parameter(&"bone_rows"))
	return all

func run() -> void:
	var scratch := Scratch.create("r7-touch-anim")
	Arena.launch_next_run = true
	var game := Arena.new()
	game.profile = Profile.new(scratch + "save.json")
	game.audio.playback_enabled = false
	root.add_child(game)
	game.set_physics_process(false)
	await settle()
	await settle()
	check(game.mode == game.Mode.PLAYING, "run launched")

	# a. field: shader skinning in place, idle at rest
	var motion = game.motion
	check(motion.player != null, "field hero has an AnimationPlayer with idle/run/attack")
	check_shader_skin(game.figure, motion, "field")
	for i in 10:
		game.step_simulation(1.0 / 60.0)
	check(motion.player.current_animation == &"idle", "field hero idles at rest: %s" % motion.player.current_animation)
	var idle_rows := rows_of(motion)

	# b. field: stick push -> run clip, moving bones, moving hero
	var touch = game.touch_controls
	touch.live = true
	touch.visible = true
	touch.set_process(true)
	touch.set_process_input(true)
	await settle()
	check(touch.visible, "combat touch layer shows while playing")
	for foe in game.pack:
		foe.position = Vector3(40, 0, 40)
	game.invulnerable = 99.0
	var stick: Vector2 = touch.get_global_transform_with_canvas() * touch._stick()
	touch._input(tap(1, stick + Vector2(37, 0)))
	check(touch.stick_finger == 1 and touch.axis.x > 0.5, "stick push sets the combat axis: %s" % touch.axis)
	var start := flat(game.hero.position)
	for i in 30:
		game.step_simulation(1.0 / 60.0)
	check(flat(game.hero.position).distance_to(start) > 0.3, "touch moves the field hero: %s" % flat(game.hero.position).distance_to(start))
	check(motion.player.current_animation == &"run", "touch walking plays the run clip: %s" % motion.player.current_animation)
	var run_a := rows_of(motion)
	check(rows_moved(idle_rows, run_a) > 0.01, "run pose differs from idle in the bone palette: %s" % rows_moved(idle_rows, run_a))
	for i in 8:
		game.step_simulation(1.0 / 60.0)
	var run_b := rows_of(motion)
	check(rows_moved(run_a, run_b) > 0.01, "bone palette keeps changing while running: %s" % rows_moved(run_a, run_b))
	check(rows_moved(run_b, shader_rows(motion)) < 0.000001, "shader receives the current palette")

	# c. field: release -> idle
	touch._input(tap(1, stick, false))
	check(touch.axis == Vector2.ZERO, "release zeroes the combat axis")
	for i in 20:
		game.step_simulation(1.0 / 60.0)
	check(motion.player.current_animation == &"idle", "release returns to idle: %s" % motion.player.current_animation)

	# d. Tap the real sword button three times and measure the posed rig at each hit.
	var sword: Vector2 = touch.get_global_transform_with_canvas() * touch._sword()
	var clips := [&"UAL2/Sword_Regular_A", &"UAL2/Sword_Regular_B", &"UAL2/Sword_Regular_C"]
	var poses: Array[PackedVector4Array] = []
	var cues: Array[String] = []
	game.combat_cue.connect(func(cue: String):
		if cue.begins_with("sword_"):
			cues.append(cue))
	var dt := 1.0 / 60.0
	for i in clips.size():
		var row: Dictionary = game.blade.tuning.strikes[i]
		touch._input(tap(2, sword))
		game.step_simulation(dt)
		touch._input(tap(2, sword, false))
		check(game.blade.chain == i + 1 and touch.combo_stage() == i + 1
			and motion.player.current_animation == clips[i], "press %d starts its exact clip and updates the ring" % (i + 1))
		check(cues.size() == i, "the audio waits for the active phase")
		var active_ticks := ceili((float(row.windup) + float(row.duration) * 0.5) / dt)
		for tick in active_ticks - 1:
			game.step_simulation(dt)
		var source_age: float = motion.player.current_animation_position
		check(source_age > float(row.clip_times[1]) and source_age < float(row.clip_times[2]),
			"stage %d evaluates an actual source pose in the active interval (%.3f s)" % [i + 1, source_age])
		check(cues.size() == i + 1 and cues[i] == "sword_%d" % (i + 1), "the active stage emits exactly its own cue")
		var pose := rows_of(motion)
		check(rows_moved(pose, idle_rows) > 0.02 and rows_moved(pose, shader_rows(motion)) < 0.000001,
			"the source pose changes the actual rendered skin palette")
		check(game.trail.stage == i + 1 and game.trail.drawn_samples >= 2, "the physical blade produces a stage-specific ribbon")
		for previous in poses:
			check(rows_moved(pose, previous) > 0.035, "the active pose differs from each earlier stage")
		poses.append(pose)
		for tick in ceili(float(row.recovery) / dt) - active_ticks + 1:
			game.step_simulation(dt)
	for tick in ceili(float(game.blade.tuning.combo_window_sec) / dt):
		game.step_simulation(dt)
	check(touch.combo_stage() == 0, "the touch ring clears when the combo expires")

	# e. the same touch stick animates the same rig in the village.
	var original := game.figure
	game.town.start(game.words, "hearth")
	await settle()
	check_shader_skin(game.figure, game.motion, "town")
	for i in 10:
		game.move_hero(1.0 / 60.0)
	check(game.figure == original and game.motion.player.current_animation == &"idle", "Town uses the same idle hero")
	idle_rows = rows_of(game.motion)
	stick = touch.get_global_transform_with_canvas() * touch._stick()
	touch._input(tap(3, stick + Vector2(-37, 0)))
	check(touch.axis.x < -0.5, "Shared town stick sets the same combat touch axis")
	start = flat(game.hero.position)
	for i in 30:
		game.move_hero(1.0 / 60.0)
	check(flat(game.hero.position).distance_to(start) > 0.3, "The shared stick moves the hero in Brent")
	check(game.motion.player.current_animation == &"run", "Town walking plays the same run clip")
	check(rows_moved(idle_rows, rows_of(game.motion)) > 0.01, "Town run pose reaches the bone palette")
	touch._input(tap(3, stick, false))
	for i in 20:
		game.move_hero(1.0 / 60.0)
	check(game.motion.player.current_animation == &"idle", "Town release returns to idle")

	print("r7_touch_anim checks=%d failures=%d" % [checks, fails])
	game.queue_free()
	await settle()
	Scratch.clear(scratch)
	quit(1 if fails > 0 else 0)

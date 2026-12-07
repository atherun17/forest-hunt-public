extends SceneTree

# Capture the real arena, camera and HUD. A fixed encounter layout makes art revisions comparable.
const Arena := preload("res://game.gd")
const Profile := preload("res://village_profile.gd")
const Words := preload("res://village_text.gd")
var arena
var output := ""
var evidence := ""
var save_path := ""
var errors := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, msg: String) -> void:
	if not ok:
		push_error(msg)
		errors += 1

func snapshot(path: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	check(frame.get_size() == Vector2i(1920,1080), "Unexpected render size %s" % frame.get_size())
	check(frame.save_png(path) == OK, "Could not save %s" % path)

func capture(tag: String, subject: Node3D) -> void:
	await snapshot(output.path_join(tag + ".png"))
	subject.hide()
	await snapshot(evidence.path_join(tag + "-background.png"))
	subject.show()

func place_on_field() -> void:
	var across := Arena.ACROSS.normalized()
	var down := Arena.DOWN.normalized()
	var points := [Vector2(-5.9,4.6),Vector2(2.0,2.65),Vector2(6.6,4.0),
		Vector2(1.1,-5.9),Vector2(.65,6.6),Vector2(-2.8,-6.2),Vector2(7.1,-4.5)]
	var foes: Array = arena.pack.duplicate()
	while foes.size() < points.size():
		foes.append(arena.enemies._spawn(arena, "charging_stag", true))
	for i in foes.size():
		var foe = foes[i]
		if i >= points.size():
			arena.damage_enemy(foe,foe.hp+1.0,Vector3.ZERO)
			continue
		var point: Vector2 = points[i]
		foe.position = arena.hero.position + across * point.x + down * point.y
		var dir: Vector3 = foe.position.direction_to(arena.hero.position)
		foe.body.rotation.y = atan2(dir.x, dir.z)
		foe.cooldown = 0.0 if i == 1 else 1.0 + .28 * i
		arena.enemies.track(foe)
	arena.enemies.crowd.refresh()

func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output="):
			output = arg.trim_prefix("--output=")
		elif arg.begins_with("--evidence="):
			evidence = arg.trim_prefix("--evidence=")
	if output.is_empty() or evidence.is_empty() or DisplayServer.get_name() == "headless":
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(output)
	DirAccess.make_dir_recursive_absolute(evidence)
	save_path = "user://r5-field-%d.json" % OS.get_process_id()
	root.size = Vector2i(1920,1080)
	arena = Arena.new()
	arena.profile = Profile.new(save_path)
	arena.audio.playback_enabled = false
	arena.words = Words.new("ko")
	Arena.launch_next_run = true
	root.add_child(arena)
	arena.set_physics_process(false)
	arena.rng.seed = 1905
	place_on_field()
	arena.heading = deg_to_rad(73)
	arena.figure.rotation.y = arena.heading
	arena.elapsed = 46.0
	arena.levels["dagger"] = 1
	for i in 22:
		arena.step_simulation(1.0/60.0)
	arena.enemies.crowd.refresh()
	arena.sync_hud()
	check(arena.figure.get_meta("model_source", "") == Arena.AssetSlots.model_path("hero"), "Wrong hero model")
	check(arena.pack.front().body.get_meta("model_source", "") == Arena.AssetSlots.model_path("charging_stag"), "Wrong stag model")
	print("Field pose=",rad_to_deg(arena.figure.rotation.y)," camera=",arena.camera.size)
	await capture("field", arena.figure)
	# The normal encounter spawner is advanced to the boss timestamp.
	var final_row: Dictionary = arena.bosses.encounters.boss
	for mini in arena.bosses.encounters.minibosses:
		arena.bosses.spawned[mini.id] = true
	arena.elapsed = float(final_row.spawn_sec) + 2.0
	arena.bosses.step(0,arena)
	var boss = arena.bosses.active.back()
	boss.position = arena.hero.position - Arena.ACROSS.normalized()*5.0 - Arena.DOWN.normalized()*.96
	var aim: Vector3 = boss.position.direction_to(arena.hero.position)
	boss.rotation.y = atan2(aim.x,aim.z)
	arena.bosses._position_parts(boss)
	# The layout is frozen for comparison, but a half-finished swing should
	# still settle naturally while the boss introduction plays.
	var intro := create_timer(3.6)
	while intro.time_left > 0.0:
		var remaining := intro.time_left
		await process_frame
		arena.motion.step(remaining - maxf(intro.time_left, 0.0), false)
	arena.bosses._choose_cast(arena,boss)
	arena.sync_hud()
	var tusks: Node3D = boss.visual.find_child("tusks",true,false)
	var stump: Node3D = boss.visual.find_child("tusk_stumps",true,false)
	var shell: Node3D = boss.visual.find_child("carapace",true,false)
	var wound: Node3D = boss.visual.find_child("wound",true,false)
	check(tusks and stump and shell and wound, "Boss fracture meshes missing")
	if errors:
		quit(1)
		return
	check(tusks.visible and shell.visible and not stump.visible and not wound.visible, "Unexpected intact state")
	await capture("field_borg", boss.visual)
	for part in boss.parts:
		arena.bosses.hit(arena,part,part.hp*3.0,Vector3.ZERO)
		if part.row.model_node == "tusks":
			check(not tusks.visible and stump.visible and (shell.visible != wound.visible), "Tusk-only fracture mismatch")
	arena.sync_hud()
	check(not tusks.visible and stump.visible and not shell.visible and wound.visible, "Broken GLB parts not shown")
	# Allow detached pieces to settle before photographing the exposed sockets.
	await create_timer(.65).timeout
	await snapshot(output.path_join("field_borg_broken.png"))
	print("R5 field camera size=", arena.camera.size, " viewport=", root.size, " errors=", errors)
	arena.free()
	for suffix in ["", ".bak", ".tmp"]:
		var path := ProjectSettings.globalize_path(save_path + suffix)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	quit(1 if errors else 0)

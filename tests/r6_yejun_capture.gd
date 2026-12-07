extends SceneTree

# Yejun (rigged hero) in the real field and town: idle / run / attack / dash, normal camera + close-up.
# Outside the exported project. Needs a real display.
const Arena := preload("res://game.gd")
const Profile := preload("res://village_profile.gd")
const Words := preload("res://village_text.gd")
var arena
var output := ""
var save_path := ""
var errors := 0
var huds: Array = []

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, msg: String) -> void:
	if not ok:
		push_error(msg)
		errors += 1

func snapshot(tag: String) -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var path := output.path_join(tag + ".png")
	check(root.get_texture().get_image().save_png(path) == OK, "Could not save %s" % path)
	print("shot ", tag)

func set_hud(show: bool) -> void:
	for layer in huds:
		layer.visible = show

# Turn the figure toward the camera, rotated by `extra` for a three-quarter view.
func face_camera(figure: Node3D, camera: Camera3D, extra_deg: float) -> void:
	var to_cam := camera.global_position - figure.global_position
	var local: Vector3 = figure.get_parent().global_basis.inverse() * to_cam
	figure.rotation.y = atan2(local.x, local.z) + deg_to_rad(extra_deg)

# Ortho close-up: slide the camera along its own plane so the hero's chest is centred.
func close_up(camera: Camera3D, focus: Vector3, size: float) -> void:
	var forward := -camera.global_basis.z
	var eye := camera.global_position
	var along := (focus - eye).dot(forward)
	camera.global_position = focus - forward * along
	camera.size = size

func advance(motion, seconds: float, moving: bool) -> void:
	var t := 0.0
	while t < seconds - 0.0001:
		motion.step(1.0 / 60.0, moving)
		t += 1.0 / 60.0

func poses(prefix: String, motion, figure: Node3D, camera: Camera3D, focus: Vector3) -> void:
	var size0 := camera.size
	var pos0 := camera.global_position
	for view in ["wide", "close"]:
		if view == "close":
			set_hud(false)
			close_up(camera, focus, 3.6)
		figure.visible = true
		# idle
		motion.player.play(&"idle")
		motion.player.seek(0.0, true)
		advance(motion, 0.6, false)
		await snapshot("%s_%s_1idle" % [prefix, view])
		# run (mid stride)
		advance(motion, 0.40, true)
		await snapshot("%s_%s_2run" % [prefix, view])
		advance(motion, 0.45, true)
		await snapshot("%s_%s_2run_b" % [prefix, view])
		# attack: wind-up and follow-through
		motion.strike(1, Arena.read_table("manual_blade").strikes[0])
		advance(motion, 0.02, false)
		await snapshot("%s_%s_3attack_a" % [prefix, view])
		advance(motion, 0.13, false)
		await snapshot("%s_%s_3attack_b" % [prefix, view])
		advance(motion, 1.2, false)
	camera.size = size0
	camera.global_position = pos0
	set_hud(true)

func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output="):
			output = arg.trim_prefix("--output=")
		elif arg.begins_with("--hero-path="):
			# comparison runs only: swap the hero slot in memory
			Arena.AssetSlots.slot("hero")["cc0_path"] = arg.trim_prefix("--hero-path=")
	if output.is_empty() or DisplayServer.get_name() == "headless":
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(output)
	save_path = "user://r6-yejun-%d.json" % OS.get_process_id()
	root.size = Vector2i(1920, 1080)
	# ---------------- field
	arena = Arena.new()
	arena.profile = Profile.new(save_path)
	arena.audio.playback_enabled = false
	arena.words = Words.new("ko")
	Arena.launch_next_run = true
	root.add_child(arena)
	arena.set_physics_process(false)
	arena.rng.seed = 1905
	arena.elapsed = 20.0
	for i in 12:
		arena.step_simulation(1.0 / 60.0)
	# keep the foes at a distance so the close-ups show the hero alone
	var across := Arena.ACROSS.normalized()
	var down := Arena.DOWN.normalized()
	var ring := [Vector2(-5.9, 4.6), Vector2(5.5, 3.6), Vector2(6.6, -2.0), Vector2(-5.0, -5.9), Vector2(1.5, 6.4)]
	var k := 0
	for foe in arena.pack.duplicate():
		if k < ring.size():
			foe.position = arena.hero.position + across * ring[k].x + down * ring[k].y
			foe.cooldown = 9.0
		else:
			arena.damage_enemy(foe, foe.hp + 1.0, Vector3.ZERO)
		k += 1
	arena.enemies.crowd.refresh()
	arena.sync_hud()
	arena.camera.position = arena.hero.position + Arena.FIELD_FOCUS_HEIGHT + Arena.FIELD_CAMERA_OFFSET
	var want: String = Arena.AssetSlots.model_path("hero")
	check(want.ends_with("yejun.glb") or "--hero-path=" in " ".join(OS.get_cmdline_user_args()), "Hero slot is not Yejun: " + want)
	check(arena.figure.get_meta("model_source", "") == want, "Field hero mismatch: %s" % arena.figure.get_meta("model_source", ""))
	check(arena.motion.player != null, "Field hero has no rig player")
	huds = arena.find_children("*", "CanvasLayer", true, false)
	if arena.hud is CanvasLayer and not arena.hud in huds:
		huds.append(arena.hud)
	if errors:
		quit(1)
		return
	face_camera(arena.figure, arena.camera, 38.0)
	arena.heading = arena.figure.rotation.y
	print("field heading=", rad_to_deg(arena.heading), " cam=", arena.camera.size)
	await poses("field", arena.motion, arena.figure, arena.camera, arena.hero.global_position + Vector3.UP * 0.95)
	# dash: the real blade dash (run clip while dashing)
	face_camera(arena.figure, arena.camera, 70.0)
	arena.heading = arena.figure.rotation.y
	arena.blade.dash_buffer = true
	for i in 6:
		arena.move_hero(1.0 / 60.0)
	arena.figure.visible = true
	set_hud(false)
	close_up(arena.camera, arena.hero.global_position + Vector3.UP * 0.95, 3.6)
	await snapshot("field_close_4dash")
	arena.free()
	arena = null
	huds = []
	# ---------------- town
	arena = Arena.new()
	arena.profile = Profile.new(save_path)
	arena.audio.playback_enabled = false
	arena.words = Words.new("ko")
	Arena.launch_next_run = false
	root.add_child(arena)
	arena.rng.seed = 1904
	arena.town.start(arena.words, "guild")
	for i in 5:
		await process_frame
	arena.set_physics_process(false)
	arena.town.set_physics_process(false)
	var town = arena.town
	var art: Node3D = arena.figure
	var model := art
	check(model != null and model.get_meta("model_source", "") == want, "Town hero is not " + want)
	check(arena.motion.player != null, "Town hero has no rig player")
	huds = arena.find_children("*", "CanvasLayer", true, false)
	if errors:
		quit(1)
		return
	face_camera(art, town.camera, 38.0)
	await poses("town", arena.motion, art, town.camera, town.hero.global_position + Vector3.UP * 0.95)
	print("R6 errors=", errors)
	arena.free()
	for suffix in ["", ".bak", ".tmp"]:
		var path := ProjectSettings.globalize_path(save_path + suffix)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	quit(1 if errors else 0)

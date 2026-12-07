extends SceneTree

# Dev capture for before/after comparisons: one fixed mid-run field with all
# three act-1 crowd kinds around the hero, the touch layer on, phone aspect.
# Uses only calls that exist on both sides of a change.
#   --output=<png>  [--touch]
const Arena := preload("res://game.gd")
const Profile := preload("res://village_profile.gd")
const Words := preload("res://village_text.gd")
const KINDS := ["charging_stag", "horn_boar", "briar_wolf"]

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var output := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output="):
			output = arg.trim_prefix("--output=")
	if output.is_empty() or DisplayServer.get_name() == "headless":
		quit(2)
		return
	var save_path := "user://r7-compare-%d.json" % OS.get_process_id()
	var arena = Arena.new()
	arena.profile = Profile.new(save_path)
	arena.audio.playback_enabled = false
	arena.words = Words.new("ko")
	Arena.launch_next_run = true
	root.add_child(arena)
	arena.set_physics_process(false)
	if "--touch" in OS.get_cmdline_user_args():
		arena.touch_controls.live = true
		arena.touch_controls.visible = true
		arena.touch_controls.set_process(true)
		arena.touch_controls.queue_redraw()
	arena.rng.seed = 2207
	var across: Vector3 = Arena.ACROSS.normalized()
	var down: Vector3 = Arena.DOWN.normalized()
	var foes: Array = arena.pack.duplicate()
	var dice := RandomNumberGenerator.new()
	dice.seed = 77
	while foes.size() < 36:
		foes.append(arena.enemies._spawn(arena, KINDS[foes.size() % 3], true))
	for i in foes.size():
		var foe = foes[i]
		# A loose ring 2.6-7.5 m out, thinner on the hero's side of the screen.
		var angle := TAU * float(i) / float(foes.size()) + dice.randf_range(-0.12, 0.12)
		var reach := dice.randf_range(2.6, 7.5)
		var point := Vector2(cos(angle) * reach * 1.25, sin(angle) * reach * 0.8)
		foe.position = arena.hero.position + across * point.x + down * point.y
		var dir: Vector3 = foe.position.direction_to(arena.hero.position)
		foe.body.rotation.y = atan2(dir.x, dir.z)
		foe.cooldown = 2.0
		arena.enemies.track(foe)
	arena.enemies.crowd.refresh()
	arena.invulnerable = 99.0
	arena.heading = deg_to_rad(73)
	arena.figure.rotation.y = arena.heading
	arena.elapsed = 95.0
	for i in 12:
		arena.step_simulation(1.0 / 60.0)
	arena.enemies.crowd.refresh()
	arena.sync_hud()
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	print("compare size=", frame.get_size(), " foes=", arena.pack.size(), " draws=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), " prims=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	frame.save_png(output)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	quit(0)

extends SceneTree

# Dev capture: hit numbers and sparks mid-fight.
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
	if output.is_empty() or DisplayServer.get_name() == "headless":
		quit(2)
		return
	save_path = "user://r7-pop-%d.json" % OS.get_process_id()
	arena = Arena.new()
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
	arena.rng.seed = 1905
	place_on_field()
	arena.heading = deg_to_rad(73)
	arena.figure.rotation.y = arena.heading
	arena.elapsed = 46.0
	for i in 22:
		arena.step_simulation(1.0/60.0)
	arena.enemies.crowd.refresh()
	arena.sync_hud()
	arena.defaults["crit_chance"] = 0.0
	var foes: Array = arena.pack.duplicate()
	for foe in foes:
		foe.hp = 9999.0
	var dmg := [38.0, 24.0, 57.0, 31.0, 19.0]
	for i in mini(3, foes.size()):
		arena.damage_enemy(foes[i], dmg[i], Vector3.ZERO)
	arena.damage_enemy(foes[0], 41.0, Vector3.ZERO)
	var t := create_timer(0.2)
	while t.time_left > 0.0:
		await process_frame
	arena.damage_enemy(foes[2], 27.0, Vector3.ZERO)
	arena.defaults["crit_chance"] = 1.0
	arena.damage_enemy(foes[1], 38.0, Vector3.ZERO)
	arena.defaults["crit_chance"] = 0.0
	arena.damage_enemy(foes[3], 33.0, Vector3.ZERO)
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	print("size=", frame.get_size(), " live=", arena.hit_pop.live_count())
	frame.save_png(output)
	quit(0)

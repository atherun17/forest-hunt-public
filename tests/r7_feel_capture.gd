extends SceneTree

# Screenshots for the combat-feel work: a mid-swing frame (trail + hit flash) and the level-up
# cards mid-transition and settled. Run windowed: --windowed --resolution 1600x720 -- --output=<dir>
const Arena := preload("res://game.gd")
const Profile := preload("res://village_profile.gd")
var output := ""

func _initialize() -> void:
	call_deferred("run")

func snap(name: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(output.path_join(name + ".png"))

func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output="):
			output = arg.trim_prefix("--output=")
	if output.is_empty() or DisplayServer.get_name() == "headless":
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(output)
	Arena.launch_next_run = true
	var game := Arena.new()
	game.profile = Profile.new("user://r7-feel-capture-%d.json" % OS.get_process_id())
	game.audio.playback_enabled = false
	root.add_child(game)
	game.invulnerable = 600.0
	game.defaults["crit_chance"] = 0.0
	for i in 20:
		await process_frame
	var across: Vector3 = Arena.ACROSS.normalized()
	var down: Vector3 = Arena.DOWN.normalized()
	var spots := [Vector2(1.3, 0.2), Vector2(1.0, -1.0), Vector2(1.6, 1.0), Vector2(-1.4, 0.4), Vector2(0.2, 1.6)]
	var foes: Array = game.pack.duplicate()
	while foes.size() < spots.size():
		foes.append(game.enemies._spawn(game, "charging_stag", true))
	for i in spots.size():
		foes[i].hp = 100000.0
		foes[i].position = game.hero.position + across * spots[i].x + down * spots[i].y
		foes[i].mood = game.enemies.Mood.REST
		foes[i].windup_left = 1000.0
		game.enemies.track(foes[i])
	game.enemies.crowd.refresh()
	game.trail.reset()
	game.hero.position += Vector3.ZERO
	game.blade.request_attack()
	# Sample the swing a few frames in; keep the frame with the longest ribbon.
	for f in 14:
		await process_frame
		print("f", f, " samples ", game.trail.drawn_samples, " playing ", game.motion.player.current_animation, " ", game.motion.player.current_animation_position)
		if f == 7:
			game.damage_enemy(foes[2], 10.0, across * 2.0, 1.0, true)
			game.damage_enemy(foes[1], 10.0, across * 2.0, 1.0, true)
			await snap("swing_trail_flash")
	for i in 40:
		await process_frame
	# Cards: shade/card pop mid-transition, then settled.
	var card := {"id": "slash", "name": "Slash", "category": "Weapon", "description": "Cuts in an arc", "detail": "Damage 12", "level": 1}
	game.hud.show_choices([card, card, card], 2)
	await create_timer(0.14).timeout
	await snap("cards_mid")
	await create_timer(0.6).timeout
	await snap("cards_settled")
	quit(0)

extends SceneTree

# Dev capture (not a check suite): combat HUD on desktop, touch-live phone shape, and a boss fight.
const Arena := preload("res://game.gd")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")

func _initialize() -> void:
	call_deferred("run")

func shot(path: String) -> void:
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)

func run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	var tag: String = OS.get_cmdline_user_args()[1]
	var touch_on: bool = OS.get_cmdline_user_args()[2] == "touch"
	var boss: bool = OS.get_cmdline_user_args()[3] == "boss"
	var scratch := Scratch.create("r7-cap")
	Arena.launch_next_run = true
	var game := Arena.new()
	game.profile = Profile.new(scratch + "save.json")
	game.audio.playback_enabled = false
	root.add_child(game)
	for i in 4:
		await process_frame
	if touch_on:
		game.touch_controls.live = true
		game.touch_controls.visible = true
		game.touch_controls.set_process(true)
		game.touch_controls.queue_redraw()
	game.elapsed = 46.0
	for i in 60:
		game.step_simulation(1.0 / 60.0)
	if boss:
		for mini in game.bosses.encounters.minibosses:
			game.bosses.spawned[mini.id] = true
		game.bosses.trigger_final_boss(game)
		game.bosses.step(0, game)
		for i in 30:
			game.step_simulation(1.0 / 60.0)
	game.sync_hud()
	game.hud.update_run(180.0, 94.0, 120.0, 6, 10, 6, 142)
	await shot(out + "/" + tag + ".png")
	game.free()
	Scratch.clear(scratch)
	quit(0)

extends SceneTree

# A deterministic visual fixture. Only the encounter setup is accelerated.
# This tool is outside the exported Godot project.
const Arena := preload("res://game.gd")
const Profile := preload("res://village_profile.gd")
const Words := preload("res://village_text.gd")
var output := ""
var save_path := ""
var arena
var errors := 0

func _initialize() -> void:
	call_deferred("run")

func make_game(field: bool) -> Node:
	var instance := Arena.new()
	instance.profile = Profile.new(save_path)
	instance.words = Words.new("ko")
	Arena.launch_next_run = field
	root.add_child(instance)
	instance.rng.seed = 1904
	return instance

func frames(count: int) -> void:
	for i in count:
		await process_frame

func photo(tag: String) -> void:
	await frames(3)
	await RenderingServer.frame_post_draw
	var path := output.path_join("shot-r4-" + tag + ".png")
	var error := root.get_texture().get_image().save_png(path)
	if error != OK:
		errors += 1
	print("capture ", tag, ": ", error)

func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output="):
			output = arg.trim_prefix("--output=")
	if output.is_empty() or DisplayServer.get_name() == "headless":
		quit(2)
		return
	save_path = "user://r4-screens-%d.json" % OS.get_process_id()
	root.size = Vector2i(1280, 720)
	root.content_scale_size = root.size
	arena = make_game(false)
	arena.town.start(arena.words, "guild")
	await frames(5)
	await photo("town")
	arena.open_visit("guild")
	await photo("guild")
	arena.free()
	arena = make_game(true)
	arena.levels["orb"] = 2
	arena.levels["slash"] = 2
	arena.levels["dagger"] = 2
	for i in 20:
		arena.enemies._spawn(arena, ["charging_stag", "horn_boar", "briar_wolf"][i % 3], true)
	await frames(12)
	arena.bosses.trigger_final_boss(arena)
	arena.bosses.step(0, arena)
	var boss = arena.bosses.active.back()
	for core in arena.bosses.active.duplicate():
		if core != boss:
			arena.bosses.hit(arena, core, core.hp * 3.0, Vector3.ZERO)
	boss.position = Vector3(1.8, 0, -1.4)
	arena.bosses.step(0, arena)
	var part = boss.parts[0]
	arena.bosses.hit(arena, part, part.hp * 3, Vector3.ZERO)
	arena.sync_hud()
	await photo("boss")
	arena.xp = arena.xp_needed()
	arena.check_level()
	await photo("level")
	arena.choose_upgrade(0)
	var press := InputEventAction.new()
	press.action = "pause"
	press.pressed = true
	Input.parse_input_event(press)
	await photo("pause")
	press = InputEventAction.new()
	press.action = "pause"
	Input.parse_input_event(press)
	await frames(2)
	press = InputEventAction.new()
	press.action = "pause"
	press.pressed = true
	Input.parse_input_event(press)
	await frames(3)
	arena.bosses.hit(arena, boss, boss.hp * 4, Vector3.ZERO)
	arena.camp.spend_health(1.0)
	await photo("result")
	arena.free()
	paused = false
	for suffix in ["", ".bak", ".tmp"]:
		var path := ProjectSettings.globalize_path(save_path + suffix)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	quit(1 if errors else 0)

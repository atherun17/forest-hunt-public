extends SceneTree

const Arena := preload("res://game.gd")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")

var checks := 0
var failures := 0
var _done := false
var _age := 0.0


func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(description)


func _initialize() -> void:
	call_deferred("run")


func _process(delta: float) -> bool:
	_age += delta
	if not _done and _age > 45.0:
		push_error("r3_return timed out")
		quit(1)
		return true
	return false


func verify_model_mount(scratch: String) -> void:
	var art = load("res://town_art.gd")
	var fixture := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(2, 4, 2)
	fixture.mesh = box
	fixture.position = Vector3(-3, 7, 0.5)
	var scene := PackedScene.new()
	scene.pack(fixture)
	fixture.free()
	var file := ProjectSettings.localize_path(scratch + "stand-in.tscn")
	check(ResourceSaver.save(scene, file) == OK, "3D fixture exported")
	var mount := Node3D.new()
	root.add_child(mount)
	mount.position = Vector3(150, 0, -5)
	check(art.model(mount, file, 2.0), "replacement 3D scene loaded at the map mount")
	var mesh: MeshInstance3D = mount.get_child(0).get_child(0)
	var bounds: AABB = mount.global_transform.affine_inverse() * mesh.global_transform * mesh.get_aabb()
	check(is_equal_approx(bounds.size.y, 2.0) and is_zero_approx(bounds.position.y), "scene scaled to requested height and feet at ground")
	check(not art.model(mount, scratch + "absent.glb", 2.0) and mount.get_child_count() == 1, "missing model uses procedural fallback")
	mount.free()


func run() -> void:
	var scratch := Scratch.create("r3-return")
	verify_model_mount(scratch)
	var game := Arena.new()
	var path := scratch + "wallet.json"
	game.profile = Profile.new(path)
	root.add_child(game)
	game.set_physics_process(false)
	game.earn_gold(80)
	game.reward_material("slime_gel", 6, game.hero.position)
	var hero := game.hero
	game.camp.spend_health(1.0)
	check(game.result_saved and Profile.new(path).quote("blueprints", "bp_volley").status == "ok", "Collected goods fund genuine workshop purchases")
	game.restart()
	check(game.mode == Arena.Mode.PLAYING and game.hero == hero and game.town.near_id() == "guild", "Restart reuses the player and camera scene")
	game.town.start(game.words, "hearth")
	game.open_visit("guild")
	check(not game.hub.visible, "Cannot use the guild from the wardstone")
	game.open_visit("hearth")
	check(game.hub.visible and game.visiting == "hearth", "Wardstone opens on location")
	game.hub._select_tab("guild")
	check(game.hub.active_tab == "hearth", "Wardstone cannot switch to the guild")
	game.hub._select_tab("pity")
	check(game.hub.active_tab == "pity", "Existing rune exchange stays accessible")
	game.hub._back()
	check(game.hub.active_tab == "hearth", "Subsection returns to its facility")
	game.hub._back()
	check(not game.hub.visible and not paused, "Leaving facilities resumes movement")
	check(game.profile.data.gold == 0 and game.profile.settled_expeditions() == 1, "Restart and drawers never duplicate credit")
	game.revives_left = 1
	game.elapsed = 42.0
	game.take_damage(game.max_hp * 5.0)
	check(game.mode == Arena.Mode.PLAYING and game.hero_in_camp() and not game.has_result and game.revives_left == 0,
		"Rune rescue keeps the run active at the wardstone")
	check(game.elapsed == 42.0, "Rune rescue does not advance or reset the clock")
	game.invulnerable = 0.0
	game.camp.hp = 90.0
	game.take_damage(game.max_hp * 5.0)
	check(game.hero_downed() and not game.has_result, "A later fatal hit uses the wardstone countdown")
	game.waves.wave = 1
	for _tick in 301:
		game.step_simulation(1.0 / 60.0)
	check(game.has_result and game.result_saved and game.mode == Arena.Mode.FINISHED, "An exhausted wardstone ends the run")
	game.restart()
	check(game.mode == Arena.Mode.PLAYING and game.town.near_id() == "guild", "Closing results runs day one again")
	game.free()
	paused = false
	Scratch.clear(scratch)
	print("R3 RETURN checks=%d failures=%d" % [checks, failures])
	_done = true
	quit(1 if failures else 0)

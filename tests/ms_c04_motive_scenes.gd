extends SceneTree

const Game := preload("res://game.gd")
const Slots := preload("res://save_slots.gd")
const Scratch := preload("test_scratch.gd")
const Dialogue := preload("res://village_dialogue.gd")
const Map := preload("res://field_map.gd")
const Waves := preload("res://waves.gd")
const Checkpoint := preload("res://expedition_checkpoint.gd")

var passed := 0
var failed := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var path := Scratch.create("ms-c04")
	var save := path.path_join("village.json")
	set_meta(Slots.ACTIVE_PATH, save)
	var game := preload("res://main.tscn").instantiate() as Game
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	var field := game.motive_field
	field.set_process(false)

	var hunt := game.hunt_trails
	hunt.prepare_sites(42)
	for index in hunt.sites.size():
		game.waves.wins = hunt.required_wins(index)
		hunt.step(game)
		game.hero.position = Map.world(hunt.sites[index].uv)
		hunt.step(game)
		var id := Dialogue.MOTIVE_TRAIL + str(index + 1)
		check(field.pending() == [id], "discovery queues " + id)
		hunt.step(game)
		check(field.pending() == [id], "standing on the same clue queues it once")
		drain(field)
		while hunt.sites[index].living > 0:
			hunt.kill_member(game, index)
	check(hunt.followed == 4 and hunt.nest_revealed, "all four field packs completed")
	game.elapsed = 479.99
	game._update_day_clock()
	check(field.pending().is_empty(), "day one has no S5 before 8:00")
	game.elapsed = 480.0
	game._update_day_clock()
	check(field.pending() == [Dialogue.MOTIVE_NIGHT] and game.night and field._howl.playing,
		"8:00 sets night and starts the northeast howl")
	check(field._howl.position.is_equal_approx(Map.world(Map.RAID_GATE)), "howl uses the northeast gate position")
	var pending: Array = Checkpoint.capture(game, 0).motive_pending
	field.reset()
	field.restore_pending(pending)
	check(field.pending() == [Dialogue.MOTIVE_NIGHT], "checkpoint retains the unfinished cue")
	game.waves.wave = 1
	game.waves._banner(&"wave")
	field._process(0.01)
	check(field._scene.is_empty() and field.pending() == [Dialogue.MOTIVE_NIGHT],
		"S5 waits even on the first frame when the raid banner alpha is zero")
	game.waves.banner_at -= Waves.BANNER_SEC
	field._process(0.01)
	check(field._scene == Dialogue.MOTIVE_NIGHT and not paused, "S5 uses the live game")
	field._process(5.0)
	var bright: Color = game.camp.nexus_mat.albedo_color
	field._process(0.40)
	var dim_one: Color = game.camp.nexus_crystal.material_override.albedo_color
	var halo := game.camp.nexus_glow.material_override as ShaderMaterial
	var halo_dim: Color = halo.get_shader_parameter("ward_color")
	var glint := game.camp.nexus_crystal.material_override.next_pass as ShaderMaterial
	var glint_dim: Color = glint.get_shader_parameter("ward_color")
	check(halo_dim.is_equal_approx(dim_one) and glint_dim.is_equal_approx(dim_one),
		"the halo and vein highlights dim with the wardstone")
	field._process(0.40)
	var between: Color = game.camp.nexus_crystal.material_override.albedo_color
	field._process(0.43)
	var dim_two: Color = game.camp.nexus_crystal.material_override.albedo_color
	field._process(0.70)
	check(dim_one.get_luminance() < bright.get_luminance() * 0.6
		and between.get_luminance() > dim_one.get_luminance()
		and dim_two.get_luminance() < bright.get_luminance() * 0.6
		and game.camp.nexus_crystal.material_override == null, "wardstone dims, recovers, dims, then restores")
	var halo_restored: Color = halo.get_shader_parameter("ward_color")
	check(halo_restored.is_equal_approx(bright), "the halo restores with the wardstone")
	drain(field)

	game.hero.position = Map.world(hunt.nest) + Map.ACROSS_N * 4.0
	game.bosses.step(0.01, game)
	# The retreat and dialogue checks start with an active hunt.
	game.bosses.trigger_final_boss(game)
	var borg := game.bosses.borg_body()
	game.bosses.hit(game, borg, borg.max_hp * 0.72, Vector3.ZERO)
	check(borg.retreat == game.bosses.Retreat.RETURNING and field.pending().is_empty(),
		"crossing the prey threshold starts the retreat before S6")
	borg.position = Map.world(hunt.nest)
	game.bosses.step(0.01, game)
	check(field.pending() == [Dialogue.MOTIVE_FLEE], "reaching the nest queues S6 when Valen is away")
	drain(field)
	game.bosses.step(0.01, game)
	game.camera.position = game.field_camera_target(borg.position)
	game.bosses.hit(game, borg, borg.max_hp, Vector3.ZERO)
	check(game.hunt_complete and field.pending() == [Dialogue.MOTIVE_VICTORY], "defeating the live prey queues S8")
	var fall := game.bosses.borg_fall
	check(fall != null and fall.first, "first live kill begins a fall")
	if fall != null:
		field._process(0.5)
		check(field._scene.is_empty(), "S8 waits for the body to hit the ground")
		game._step_borg_fall(fall.landing)
		check(game.hud.loot_is_hunt and not game.hud.loot_text.is_empty(), "landing shows the hunt reward")
	drain(field)
	check(game.mode == Game.Mode.PLAYING and not paused, "no field cue stops the expedition")

	var saved := Slots.Profile.new(save)
	game.hub.open_at(saved, game.words, "hearth")
	game.hub._open_chronicle()
	var ids: Array[String] = [Dialogue.MOTIVE_TRAIL + "1", Dialogue.MOTIVE_TRAIL + "2",
		Dialogue.MOTIVE_TRAIL + "3", Dialogue.MOTIVE_TRAIL + "4",
		Dialogue.MOTIVE_NIGHT, Dialogue.MOTIVE_FLEE, Dialogue.MOTIVE_VICTORY]
	for id in ids:
		game.hub._replay_dialogue(id)
		check(saved.data.dialogue_history.has(id) and game.hub.dialogue != null
			and game.hub.dialogue.replay and game.hub.dialogue.id == id, "reloaded Chronicle replays " + id)
	game.hub.hide()
	game.profile = saved
	field.restore_pending(ids)
	field.first_night()
	field.boss_event("prey_nest", "borg")
	field.boss_event("boss_kill", "borg")
	check(field.pending().is_empty(), "receipts suppress repeated field scenes after reload")
	var variant := Dialogue.motive_history_scene(Dialogue.MOTIVE_FLEE_WITH_VALEN)
	check(variant.beats.size() == 2 and variant.beats.back().speaker == "valen", "the companion variant retains Valen's line")

	current_scene = null
	game.free()
	Scratch.clear(path)
	print("%d/%d motive scene checks passed" % [passed, passed + failed])
	quit(0 if failed == 0 else 1)


func drain(field) -> void:
	for frame in 16:
		field._process(0.5 if frame < 2 else 5.0)


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS ", label)
		passed += 1
	else:
		push_error(label)
		failed += 1

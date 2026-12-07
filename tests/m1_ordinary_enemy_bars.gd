extends SceneTree

const Game := preload("res://game.gd")
const Scratch := preload("test_scratch.gd")
const BAR_CAP := 40
const SAMPLE_FRAMES := 120

var arena: Game
var checks := 0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var scratch := Scratch.create("ordinary-bars")
	root.size = Vector2i(1280, 720)
	root.content_scale_size = root.size
	Game.launch_next_run = true
	Game.selected_difficulty = "normal"
	arena = preload("res://main.tscn").instantiate()
	arena.profile = Game.Profile.new(scratch.path_join("save.json"))
	arena.audio.playback_enabled = false
	root.add_child(arena)
	if arena.mode == arena.Mode.PICK_WEAPON:
		arena.form_ui._pick_weapon("sword")
	arena.set_physics_process(false)
	arena.set_process(false)
	arena.hud.focus_pause_ready = false
	arena.rng.seed = 225
	arena.hero.position = Game.FieldMap.world(Vector2(16, -8))
	arena.camera.position = arena.field_camera_target(arena.hero.position)
	arena.forest.stream_at(arena.hero.position)
	arena.waves.wave = 3
	arena.waves.real_time = 60.0
	arena.elapsed = 60.0
	arena.sync_hud()
	if "--benchmark" in OS.get_cmdline_user_args():
		await benchmark()
	else:
		test_lifetime()
		test_cap()
		test_health_scaling_and_restore()
		test_sleeping_foe()
	print("ordinary enemy bars: %d checks, %d failures" % [checks, failures])
	arena.free()
	Scratch.clear(scratch)
	quit(int(failures > 0))


func spawn(kind: String, offset: Vector2) -> Game.Enemies.Foe:
	return arena.enemies._spawn(arena, kind, false, arena.hero.position + Game.FieldMap.world(offset))


func bar_count() -> int:
	return arena.hud._update_ordinary_bars(arena.camera, arena.clock)


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func test_lifetime() -> void:
	var foe := spawn("horn_boar", Vector2(2, 0))
	var start := foe.position
	check(foe.hp == foe.max_hp and bar_count() == 0, "A fresh enemy starts full and has no bar")
	arena.damage_enemy(foe, 4.0, Vector3.ZERO)
	check(foe.hp < foe.max_hp and bar_count() == 1, "Actual nonlethal damage shows one bar")
	var fill := arena.hud._ordinary_bar_buffer[Game.HUD.ORDINARY_BAR_STRIDE]
	check(is_equal_approx(fill, (Game.HUD.ORDINARY_BAR_SIZE.x - 2.0) * foe.hp / foe.max_hp),
		"Fill geometry represents actual remaining HP")
	foe.position = start + Game.FieldMap.world(Vector2(100, 0))
	check(bar_count() == 0, "An offscreen foe has no visible bar")
	foe.position = arena.camera.global_position + arena.camera.global_basis.z * 2.0
	check(bar_count() == 0, "A foe behind the camera has no visible bar")
	foe.position = start
	arena.waves.real_time = 61.75
	check(bar_count() == 1, "A foe that returns before expiry still shows its bar")
	arena.damage_enemy(foe, 0.0, Vector3.ZERO)
	arena.waves.real_time = 62.0
	check(bar_count() == 0, "A zero-damage hit does not extend the exact two-second expiry")
	arena.damage_enemy(foe, 1.0, Vector3.ZERO)
	arena.waves.real_time = 63.5
	arena.damage_enemy(foe, 1.0, Vector3.ZERO)
	arena.waves.real_time = 65.49
	check(bar_count() == 1, "A second HP loss refreshes the bar")
	arena.waves.real_time = 65.5
	check(bar_count() == 0, "The refreshed bar expires two seconds after the second HP loss")
	arena.damage_enemy(foe, 1.0, Vector3.ZERO)
	foe.hp = foe.max_hp
	check(bar_count() == 0, "The bar hides upon fully recovering")
	arena.damage_enemy(foe, 1.0, Vector3.ZERO)
	arena.damage_enemy(foe, 100000.0, Vector3.ZERO)
	check(bar_count() == 0 and foe.is_queued_for_deletion(), "A lethal hit clears the bar immediately")


func test_cap() -> void:
	var offscreen := spawn("charging_stag", Vector2(100, 0))
	arena.damage_enemy(offscreen, 1.0, Vector3.ZERO)
	var ordinary := spawn_grid(BAR_CAP + 7)
	var elite := spawn("briar_wolf", Vector2(4, -2))
	elite.elite = true
	var chief := spawn("horn_boar", Vector2(4, -1))
	chief.den_chief = true
	var boss := arena.bosses._spawn(arena, arena.bosses.encounters.boss, true, 0)
	arena.damage_enemy(elite, 1.0, Vector3.ZERO)
	arena.damage_enemy(chief, 1.0, Vector3.ZERO)
	arena.damage_enemy(boss, 1.0, Vector3.ZERO)
	arena.damage_enemy(boss.parts[0], 1.0, Vector3.ZERO)
	arena.sync_hud()
	check(bar_count() == BAR_CAP and arena.hud._ordinary_bars.visible_instance_count == 2 * BAR_CAP,
		"47 wounded ordinary foes produce exactly 40 bars in the one batch")
	for foe in ordinary.slice(0, 8):
		foe.hp = foe.max_hp
	check(bar_count() == 39, "Offscreen, elite, den chief, boss and part consume no ordinary slots")
	check(arena.hud.encounter.hp == boss.hp and arena.hud.encounter.parts.size() == boss.parts.size(),
		"Boss and part health remain in the encounter HUD")


func spawn_grid(count: int) -> Array[Game.Enemies.Foe]:
	var foes: Array[Game.Enemies.Foe] = []
	for i in count:
		var offset := Vector2((i % 8) * 1.6 - 5.6, floorf(i / 8.0) * 1.7 - 4.0)
		var foe := spawn("charging_stag", offset)
		arena.damage_enemy(foe, foe.hp * 0.25, Vector3.ZERO)
		foes.append(foe)
	return foes


func test_health_scaling_and_restore() -> void:
	var foe := spawn("briar_wolf", Vector2(2, -1))
	var spawn_hp := foe.hp
	arena.enemies._apply_wave_strength(arena, foe)
	var wave_hp := foe.hp
	check(wave_hp == roundf(spawn_hp * arena.waves.raid_hp_scale(arena.waves.wave, false)) and foe.max_hp == wave_hp,
		"Wave HP scales the denominator")
	arena.damage_enemy(foe, 5.0, Vector3.ZERO)
	var wounded_hp := foe.hp
	arena.enemies._reinforce_foe(foe, 1)
	check(foe.hp == wounded_hp and foe.max_hp == wave_hp, "Reinforcement preserves common-enemy health; day scaling sets new raider HP")
	var saved_hp := foe.hp
	var saved_max := foe.max_hp
	var point := foe.position
	var state := arena.enemies.checkpoint_pack(arena, false)
	arena.enemies.restore_checkpoint_pack(arena, state, false)
	var restored: Game.Enemies.Foe
	for candidate in arena.pack:
		if candidate is Game.Enemies.Foe and candidate.position == point and candidate.kind == "briar_wolf":
			restored = candidate
			break
	check(restored != null and restored.hp == saved_hp and restored.max_hp == saved_max,
		"Checkpoint restores the scaled maximum of a wounded foe")
	check(bar_count() == 0, "Loaded wounded foes have no bar until they take another hit")


func test_sleeping_foe() -> void:
	var spot := Game.FieldMap.INNER_SPOT_COUNT
	arena.enemies._spawn_creeps(arena, spot)
	var original: Game.Enemies.Foe
	for foe in arena.pack:
		if foe is Game.Enemies.Foe and foe.creep == spot and foe.member == 0:
			original = foe
			break
	arena.damage_enemy(original, 5.0, Vector3.ZERO)
	var hp := original.hp
	var max_hp := original.max_hp
	arena.enemies._sleep_site(arena, spot)
	# Legacy dormant members only had a numeric HP, including through save serialization.
	var legacy: Dictionary = arena.enemies.sleeping_members[spot]
	legacy[1] = legacy[1].hp
	arena.enemies._spawn_creeps(arena, spot)
	for foe in arena.pack:
		if foe is Game.Enemies.Foe and foe.creep == spot:
			if foe.member == 0:
				check(foe.hp == hp and foe.max_hp == max_hp, "Sleeping preserves a wounded foe's exact HP and maximum")
			elif foe.member == 1:
				check(foe.hp == legacy[1] and foe.max_hp >= foe.hp, "Legacy numeric dormant HP still loads")
	check(bar_count() == 0, "Sleeping and returning do not register a fresh hit")


func benchmark() -> void:
	# Static arena, same 47 live models and HP on both runs. Only the bar batch changes.
	spawn_grid(BAR_CAP + 7)
	check(bar_count() == BAR_CAP, "The benchmark's on state reaches the cap")
	var hits := arena.hud._ordinary_hits.duplicate()
	arena.hit_pop.clear()
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	await sample_frames("off A", {})
	await sample_frames("40 A", hits)
	await sample_frames("40 B", hits)
	await sample_frames("off B", {})


func sample_frames(label: String, hits: Dictionary[int, float]) -> void:
	arena.hud._ordinary_hits.assign(hits)
	for i in 30:
		await RenderingServer.frame_post_draw
	var intervals := PackedFloat64Array()
	var setup := PackedFloat64Array()
	var render_cpu := PackedFloat64Array()
	var render_gpu := PackedFloat64Array()
	var canvas_draws := PackedInt32Array()
	var viewport := root.get_viewport_rid()
	var previous := Time.get_ticks_usec()
	for i in SAMPLE_FRAMES:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		intervals.append((now - previous) / 1000.0)
		previous = now
		setup.append(RenderingServer.get_frame_setup_time_cpu())
		render_cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(viewport))
		render_gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport))
		canvas_draws.append(RenderingServer.viewport_get_render_info(viewport, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_CANVAS,
			RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME))
	canvas_draws.sort()
	print("bars %s | %d frames | p50/p95 in ms | frame %s | render setup CPU %s | viewport CPU %s | viewport GPU %s | median canvas draws %d" %
		[label, SAMPLE_FRAMES, percentiles(intervals), percentiles(setup), percentiles(render_cpu),
			percentiles(render_gpu), canvas_draws[SAMPLE_FRAMES / 2]])


func percentiles(samples: PackedFloat64Array) -> String:
	samples.sort()
	return "%.3f/%.3f" % [samples[SAMPLE_FRAMES / 2], samples[ceili(SAMPLE_FRAMES * 0.95) - 1]]

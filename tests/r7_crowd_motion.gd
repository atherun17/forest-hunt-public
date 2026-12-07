extends SceneTree

# Per-instance enemy animation in the crowd batcher: hit flash and gait data.
const Game := preload("res://game.gd")
const Profile := preload("res://village_profile.gd")
const CrowdRenderer := preload("res://crowd_renderer.gd")
var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("run")


func expect(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		push_error("FAIL " + label)
		failures += 1


# Custom data the batcher wrote for this figure's first mesh.
func custom_of(crowd, body: Node3D) -> Color:
	var piece: MeshInstance3D = body.find_children("*", "MeshInstance3D", true, false)[0]
	for batch in crowd.batches.values():
		var slot := 0
		for source: MeshInstance3D in batch.sources:
			if source == piece:
				return batch.custom[slot]
			if source.is_visible_in_tree():
				slot += 1
	return Color(-1, -1, -1, -1)


func run() -> void:
	var stem := "user://test-r7-motion-%d-" % Time.get_ticks_usec()
	Game.launch_next_run = true
	var game := Game.new()
	game.profile = Profile.new(stem + "village.json")
	game.audio.playback_enabled = false
	game.audio.settings_path = stem + "settings.cfg"
	root.add_child(game)
	game.set_physics_process(false)
	var stag := game.enemies._spawn(game, "charging_stag")
	var crowd = game.enemies.crowd
	var batch_count: int = crowd.batches.size()
	for batch in crowd.batches.values():
		expect(batch.copies.use_custom_data == batch.animated, "custom data only on enemy batches")
		expect(batch.animated, "all game batches are enemy batches")
	# A plain mesh in its own batcher stays a non-animated batch.
	var plain := CrowdRenderer.new()
	root.add_child(plain)
	var cube := MeshInstance3D.new()
	cube.mesh = BoxMesh.new()
	root.add_child(cube)
	plain.track(cube)
	plain.refresh()
	for batch in plain.batches.values():
		expect(not batch.copies.use_custom_data and not batch.animated, "non-enemy batch has no custom data")
	expect(plain.batches.size() == 1, "plain batcher has one batch")

	# Keep one rigid crowd enemy to exercise the existing distance-based gait.
	for other in game.pack.duplicate():
		if other != stag:
			game.pack.erase(other)
			other.free()
	game.enemies.spawn_in = 1e9
	# Isolate this stag's draw batch while the camera moves through a camp's loading radius.
	game.enemies.creep_opened.fill(false)
	expect(stag.kind == "charging_stag" and stag.stride > 0.0, "front foe is the gaiting stag")
	game.hero.position = Game.FieldMap.world(Vector2(14.0, 23.0))
	stag.position = game.hero.position + Vector3(8.5, 0, 0)
	stag.cooldown = 99.0
	stag.goal = &"hero"
	stag.creep = -1
	stag.mood = game.enemies.Mood.CHASE
	game.invulnerable = 1e9
	game.enemies._ensure_index(game)
	crowd.refresh()
	var data := custom_of(crowd, stag.body)
	expect(data.r == 0.0 and data.b == 0.0, "idle stag starts with no flash and no amplitude")

	var delta := 1.0 / 60.0
	for i in 12:
		game.enemies.step(delta, game)
	crowd.refresh()
	data = custom_of(crowd, stag.body)
	expect(data.b > 0.8, "stag at full speed has amplitude > 0.8 (%.2f)" % data.b)
	var p0: float = stag.fx.phase
	var p_start: Vector3 = stag.position
	for i in 30:
		game.enemies.step(delta, game)
	var moved: float = stag.position.distance_to(p_start)
	var advanced := fposmod(stag.fx.phase - p0, TAU)
	var expected := fposmod(moved / stag.stride * TAU, TAU)
	expect(moved > 0.5 and absf(advanced - expected) < 0.05, "phase advances with distance (%.3f vs %.3f)" % [advanced, expected])
	crowd.refresh()
	data = custom_of(crowd, stag.body)
	expect(absf(data.g - stag.fx.phase) < 0.001 and data.g >= 0.0 and data.g < TAU, "phase reaches instance data wrapped")
	var p1: float = stag.fx.phase
	var p_later: Vector3 = stag.position
	# Sample less than one stride so wrapped phase has a unique displacement.
	for i in 12:
		game.enemies.step(delta, game)
	var ratio := fposmod(stag.fx.phase - p1, TAU) / maxf(stag.position.distance_to(p_later), 0.0001)
	expect(absf(ratio - TAU / stag.stride) < 0.1, "phase per metre is TAU/stride (%.3f)" % ratio)

	# A hit flashes this instance only, then fades within 0.2 s.
	game.damage_enemy(stag, 1.0, Vector3.ZERO)
	crowd.refresh()
	data = custom_of(crowd, stag.body)
	expect(data.r > 0.5, "hit sets flash > 0.5 (%.2f)" % data.r)
	for i in 12:
		game.enemies.step(delta, game)
	crowd.refresh()
	data = custom_of(crowd, stag.body)
	expect(data.r == 0.0, "flash is back to 0 within 0.2 s (%.2f)" % data.r)

	# Stopping (attack wind-up) eases the legs to rest.
	stag.mood = game.enemies.Mood.WARN
	stag.windup_left = 5.0
	for i in 15:
		game.enemies.step(delta, game)
	crowd.refresh()
	data = custom_of(crowd, stag.body)
	expect(data.b < 0.01, "standing foe amplitude reaches ~0 (%.3f)" % data.b)

	expect(crowd.batches.size() == batch_count, "no extra batches appeared")
	print("r7_crowd_motion batches=", batch_count, " checks=", checks, " failures=", failures)
	game.free()
	plain.free()
	cube.free()
	quit(1 if failures else 0)

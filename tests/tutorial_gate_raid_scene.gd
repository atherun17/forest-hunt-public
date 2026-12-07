extends SceneTree

const Cradle := preload("res://prologue/escape.gd")
const Runner := preload("res://mb/effect_runner.gd")
const Compiler := preload("res://mb/action_spec.gd")
const Slice := preload("res://mb/mb_c17_loadout.gd")

var failures := 0
var checks := 0
var done := [0]
var scene: Cradle
var runner: Runner

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	print("PASS " if ok else "FAIL ", message)
	if not ok:
		failures += 1

func run() -> void:
	scene = Cradle.new()
	scene.start_chapter = 9
	root.add_child(scene)
	scene.set_physics_process(false)
	scene.hero.position = scene.stage.mark("brent")
	scene.stage.lina.position = scene.stage.mark("descent")
	scene.stage.lina.position.z += 2.0
	scene.chapter = scene.story.size() - 1
	scene.beat = scene.story[scene.chapter].size() - 1
	scene.mode = "encounter"
	scene.target = "brent"
	scene.presentation.set_controls(true, "encounter")
	scene.completed.connect(func(): done[0] += 1)
	runner = Runner.new()
	runner.add_actor(1, {"team": 1, "hero": true, "position": plane(scene.hero.position),
		"hp": 100.0, "mana": 100.0, "stats": {"max_hp": 100.0, "max_mana": 100.0,
			"attack_base": 10.0, "dice": 0, "sides": 0}})
	var compiler := Compiler.new(Slice.catalog(Compiler.trial_profile().trial_catalog))
	var build := Slice.build({"weapon": "sword", "basic_tags": [null, null],
		"cards": [["crosscut", "wide", null]], "artifacts": []}, 1)
	check(runner.actions.equip(compiler, 1, build).get("ok", false), "fixture card compiled")
	check(not scene.gate_raid.begin(scene, runner, 1), "scene does not grant missing artifact")
	build.artifacts.append(Slice.artifact("wind_sheath", 1))
	check(runner.actions.equip(compiler, 1, build).get("ok", false), "fixture artifact compiled")
	check(scene.gate_raid.begin(scene, runner, 1), "scene accepts shared equipped runner")
	var gate := scene.gate_raid
	check(gate.dogs.size() == 2 and gate.raid.alive.size() == 2, "two existing wolf models spawned")
	if gate.dogs.size() != 2:
		scene.queue_free()
		quit(1)
		return
	for id: int in gate.dogs:
		var figure: Node3D = gate.dogs[id].figure
		check(figure.is_inside_tree() and scene.stage.walls.overlaps(figure.position, .83).is_empty(), "wolf on real slope outside obstacles")
		check(plane(figure.position).distance_to(plane(scene.hero.position)) >= gate.Raid.MIN_GAP, "wolf outside hero footprint")
	var target: int = gate.raid.alive[0]
	var at: Vector2 = runner.actors[target].position
	var hp: float = runner.actors[target].hp
	# The scene must stop a swept move before a wolf's footprint.
	var from := gate._world(at - Vector2(2.5, 0))
	var to := gate._world(at + Vector2(2.5, 0))
	check(plane(gate._avoid_hero(from, to)).distance_to(at) >= gate.HERO_GAP - .03, "swept body clearance")
	# Hold the wolf positions during this isolated input/delivery check.
	scene.hero.position = gate._world(at - Vector2(3.0, 0))
	scene.facing = Vector3.RIGHT
	runner.move_actor(1, plane(scene.hero.position))
	scene.manual_strike.emit(scene.hero.position, scene.facing)
	var saw_wave := false
	for i in 60:
		runner.core.tick += 1
		runner.update()
		saw_wave = saw_wave or not gate.deliveries.is_empty()
	check(saw_wave, "existing basic artifact creates a visible spatial delivery")
	check(float(runner.actors[target].hp) < hp, "artifact wave hits beyond contact")
	gate.step(0.0, scene.hero.position)
	var card_target: int = gate.raid.alive[-1]
	at = runner.actors[card_target].position
	hp = runner.actors[card_target].hp
	scene.hero.position = gate._world(at - Vector2(1.2, 0))
	runner.move_actor(1, plane(scene.hero.position))
	check(runner.actions.begin(1, "0", {"direction": Vector2.RIGHT, "point": at}) > 0, "existing chosen card starts")
	for i in 70:
		runner.core.tick += 1
		runner.update()
	check(float(runner.actors[card_target].hp) < hp, "card damage reaches the model")
	gate.step(0.0, scene.hero.position)
	# Finish with real damage, never deleting enemies or setting HP directly.
	finish_wave()
	check(gate.raid.phase == gate.Raid.Phase.REST and done[0] == 0, "first clear does not leave prologue")
	scene.hero.position = scene.stage.mark("brent")
	gate.step(gate.Raid.REST_SECONDS + .01, scene.hero.position)
	check(gate.raid.phase == gate.Raid.Phase.FIGHT and gate.dogs.size() == 2, "second wave spawns real models")
	finish_wave()
	check(done[0] == 0 and gate.raid.phase == gate.Raid.Phase.CLEAR, "last defeat has time to animate")
	gate.step(2.01, scene.hero.position)
	check(done[0] == 0 and gate.walking_to_gate() and not scene.presentation.walking, "clear locks input before the gate walk")
	gate.step(2.0, scene.hero.position)
	check(done[0] == 0 and gate.transition_cover != null and gate.transition_cover.color.a < .1, "fade follows the walk")
	gate.step(1.01, scene.hero.position)
	check(done[0] == 1 and scene.mode == "done", "final clear uses original prologue completion")
	check(runner.actors.keys() == [1] and runner.actions.checkpoint(1) == build, "same loadout preserved and raid actors removed")
	check(not runner.core.after_damage.is_connected(gate._hit), "scene detaches shared combat callbacks")
	print("TUT-PLAY-5 gate scene: %d/%d checks" % [checks - failures, checks])
	if has_meta(&"gate_transition"):
		var layer: CanvasLayer = get_meta(&"gate_transition")
		remove_meta(&"gate_transition")
		layer.queue_free()
	scene.queue_free()
	await process_frame
	quit(1 if failures else 0)

func finish_wave() -> void:
	var gate := scene.gate_raid
	for id: int in gate.raid.alive.duplicate():
		for hit: int in 15:
			if not runner.actors.has(id) or runner.actors[id].hp <= 0:
				break
			runner.basic_attack(1, id)
	gate.step(0.0, scene.hero.position)

static func plane(at: Vector3) -> Vector2:
	return Vector2(at.x, at.z)

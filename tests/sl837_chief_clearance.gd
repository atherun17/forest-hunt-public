extends SceneTree

const Cradle := preload("res://prologue/escape.gd")
const STEP := 1.0 / 60.0
var game: Cradle
var failures := 0
var min_distance := INF
var samples := 0

func _initialize() -> void:
	run.call_deferred()

func key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func sample(label: String) -> void:
	var distance := game.chief.flat(game.chief.dog.global_position - game.hero.global_position).length()
	min_distance = minf(min_distance, distance)
	samples += 1
	if distance < game.Chief.RADIUS + game.HUMAN_RADIUS:
		failures += 1
		print("FAIL gap ", label, " ", distance)
	for name in game.stage.walls.overlaps(game.chief.dog.global_position, 0.003):
		if name.begins_with("spoor stone"):
			failures += 1
			print("FAIL rock ", label, " ", name)

func run() -> void:
	game = Cradle.new()
	game.start_chapter = 8
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process(false)
	game.vfx.set_process(false)
	game.mode = "encounter"
	game.target = "red_horn_chief"
	game.presentation.walking = true
	game.hero.global_position = Vector3(42, game.stage.ground(42), 1)
	game.chief.begin(game.hero, game.stage)
	game.chief.dog.global_position = Vector3(45, game.stage.ground(45), 1)
	var seen := {}
	var stationary_hero := game.hero.global_position
	for frame in 240:
		var phase := game.chief.phase
		seen[phase] = true
		game._physics_process(STEP)
		sample("stationary %d" % frame)
		if phase == game.Chief.Phase.CHARGE and game.chief.phase == game.Chief.Phase.RECOVER: break
	if not game.chief.landed or game.chief.phase != game.Chief.Phase.RECOVER or game.hero.global_position.distance_to(stationary_hero) > .001:
		failures += 1
		print("FAIL stationary charge contact or hero displacement")
	# A real attack input must land while the collision gap is maintained, even
	# when the hero was facing away before the attack.
	game.hero.global_position = Vector3(42, game.stage.ground(42), 1)
	game.chief.dog.global_position = Vector3(42 + game.Chief.RADIUS + game.HUMAN_RADIUS + .01, game.stage.ground(42), 1)
	game.chief._enter(game.Chief.Phase.RECOVER)
	game.chief.evaded = true
	game.chief.window_hits = 0
	game.facing = Vector3.LEFT
	var hp_before := game.chief.health
	key(KEY_J, true)
	game._physics_process(STEP)
	key(KEY_J, false)
	for frame in 90:
		game._physics_process(STEP)
		if game.chief.health < hp_before: break
	if game.chief.health != hp_before - 1:
		failures += 1
		print("FAIL basic attack at maintained chief clearance hp=", game.chief.health)
	else:
		print("PASS basic attack at maintained chief clearance")
	game.hero.global_position = stationary_hero
	game.chief.dog.global_position = Vector3(45, game.stage.ground(45), 1)
	game.chief._enter(game.Chief.Phase.APPROACH)
	seen.clear()
	var hero_start := game.hero.global_position
	key(KEY_D, true)
	for frame in 240:
		var phase := game.chief.phase
		seen[phase] = true
		game._physics_process(STEP)
		sample("fight %d" % frame)
		if frame == 60: key(KEY_D, false)
		if phase == game.Chief.Phase.CHARGE and game.chief.phase == game.Chief.Phase.RECOVER: break
	key(KEY_D, false)
	var moved := game.chief.flat(game.hero.global_position - hero_start).length()
	if moved < .1 or not seen.has(game.Chief.Phase.APPROACH) or not seen.has(game.Chief.Phase.WARN) or not seen.has(game.Chief.Phase.CHARGE) or game.chief.phase != game.Chief.Phase.RECOVER:
		failures += 1
		print("FAIL phases or movement ", seen, " moved=", moved, " end=", game.chief.phase)
	var rocks := []
	for box in game.stage.walls.boxes():
		if box.label.begins_with("spoor stone"): rocks.append(box)
	if rocks.size() != 5:
		failures += 1
		print("FAIL rock count ", rocks.size())
	# Sweep directly toward each rock from outside; inspect every step.
	game.hero.global_position = Vector3(45, game.stage.ground(45), 2)
	for box in rocks:
		var center: Vector2 = box.center
		var axis: Vector2 = box.z
		var start: Vector2 = center + axis * (float(box.half.y) + game.Chief.RADIUS + .5)
		start = center + axis * (float(box.half.y) + game.Chief.HEAD_REACH + .5)
		game.chief.dog.global_position = Vector3(start.x, game.stage.ground(start.x), start.y)
		game.chief.dog.rotation.y = atan2(-axis.x, -axis.y)
		for frame in 30:
			var pos := game.chief.dog.global_position
			game.chief._walk(pos - Vector3(axis.x, 0, axis.y) * .08)
			var overlaps := game.stage.walls.overlaps(game.chief.dog.global_position, .003)
			if overlaps.has(box.label):
				failures += 1
				print("FAIL rock sweep ", box.label, " frame=", frame)
			var head: Vector3 = game.chief.dog.global_position + game.chief.dog.global_basis.z * game.Chief.HEAD_REACH
			if game.stage.walls.overlaps(head, .08).has(box.label):
				failures += 1
				print("FAIL muzzle rock ", box.label, " frame=", frame)
	# Kill in a clear area with both actors beside the body, then advance through
	# the reward scene and test the actual oriented fallen collision box.
	game.chief.dog.global_position = Vector3(41, game.stage.ground(41), 1)
	game.chief.dog.rotation.y = 0
	game.hero.global_position = Vector3(41, game.stage.ground(41), -1.2)
	game.stage.lina.global_position = Vector3(42, game.stage.ground(42), 1)
	game.chief.health = 1
	game.chief.horn_health = 0
	game.chief._enter(game.Chief.Phase.RECOVER)
	game.chief.evaded = true
	game.chief.window_hits = 0
	if not game.chief.strike(Vector3.BACK):
		failures += 1
		print("FAIL could not start fall")
	for frame in 240:
		game._physics_process(STEP)
		var fallen_present := false
		for box in game.stage.walls.boxes():
			if box.label == "fallen chief": fallen_present = true
		if game.chief.phase == game.Chief.Phase.FALL:
			if not game.chief.dog.visible or not fallen_present:
				failures += 1
				print("FAIL body or collision missing during fall frame=", frame)
			if game.chief.age > game.Chief.FALL_HOLD + .2 and game.chief.age < game.Chief.FALL_HOLD + game.Chief.FADE_TIME - .2:
				var opacity: float = game.chief.fade_materials[0].get_shader_parameter("chief_opacity")
				if opacity <= 0.0 or opacity >= 1.0:
					failures += 1
					print("FAIL fade opacity ", opacity)
		else:
			if game.chief.dog.visible or fallen_present or game.chief.phase != game.Chief.Phase.LOOT:
				failures += 1
				print("FAIL body or collision remains after fade frame=", frame)
			if game.chief.reward_at.distance_to(game.chief.dog.global_position) > .01:
				failures += 1
				print("FAIL reward not at body")
		for actor in [game.hero, game.stage.lina]:
			if game.stage.walls.overlaps(actor.global_position, game.HUMAN_RADIUS).has("fallen chief"):
				failures += 1
				print("FAIL fallen chief overlap ", actor.name, " frame=", frame)
	print("chief_clearance samples=", samples, " min_distance=", min_distance, " required=", game.Chief.RADIUS + game.HUMAN_RADIUS, " moved=", moved, " rocks=", rocks.size(), " failures=", failures)
	quit(1 if failures else 0)

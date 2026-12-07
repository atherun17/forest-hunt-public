extends SceneTree

const Cradle := preload("res://prologue/escape.gd")
const Pilot := preload("prologue/input_pilot.gd")
const STEP := 1.0 / 60.0
var game: Cradle
var failures := 0
var output := ""
var captured := {}
var released := ""
var selected := 0
var skill_hits := 0
var movement_held_ticks := 0
var windup_locked := true
var camp_sizes := {}
var camp_xp := {}
var min_gap := INF
var wolf_wall_failures := 0
var max_side_z := -INF
var return_frames := 0
var return_jump := 0.0
var movie := false
var film_frame := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--movie": movie = true
		if arg.begins_with("--capture-dir="):
			output = arg.trim_prefix("--capture-dir=")
		elif arg.begins_with("--card="):
			selected = int(arg.trim_prefix("--card="))
	if not output.is_empty():
		root.size = Vector2i(1280, 720)
		root.content_scale_size = root.size
		DirAccess.make_dir_recursive_absolute(output)
		if movie: DirAccess.make_dir_recursive_absolute(output.path_join("frames"))
	game = Cradle.new()
	game.start_chapter = 8
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process(false)
	game.vfx.set_process(false)
	var pilot := Pilot.new(root)
	game.growth.runner.actions.released.connect(_released)
	game.growth.runner.actions.resolved.connect(func(_id: Array, context: Dictionary, result: Dictionary):
		if int(context.hit.target_id) >= game.growth.DOG and int(context.hit.target_id) < game.growth.next_id and result.actual > 0:
			skill_hits += 1)
	for frame in 60*120:
		var growth := game.growth
		if not growth.wolves.is_empty():
			camp_sizes.get_or_add(growth.camp, growth.wolves.size())
			if growth.camp == 1: max_side_z = maxf(max_side_z, game.hero.position.z)
			for dog: Node3D in growth.wolves.values():
				min_gap = minf(min_gap, game._planar_delta(dog.position,game.hero.position).length() - game.DOG_RADIUS - game.HUMAN_RADIUS)
				if not game.stage.walls.overlaps(dog.position,game.DOG_RADIUS).is_empty(): wolf_wall_failures += 1
			if game.age > .45 and not captured.has("camp-%d" % growth.camp):
				await _image("camp-%d" % growth.camp)
		if growth.camp_wait and growth.camp == 0:
			camp_xp[0] = [growth.progress.level, growth.progress.xp]
		if game._active_pack():
			for dog in game.pack.dogs:
				if dog.visible:
					min_gap=minf(min_gap,game._planar_delta(dog.global_position,game.hero.position).length()-game.DOG_RADIUS-game.HUMAN_RADIUS)
			if game.pack.beat==game.Pack.Beat.CIRCLE:
				await _image("03-lina")
		if growth.progress.xp > 0 and growth.bar.value >= growth.progress.xp * .9:
			await _image("01-first-kill")
		if growth.progress.level == 2 and growth.reveal >= .34 and growth.reveal < .50:
			await _image("02-level-up")
		if growth.choices.visible:
			await _image("04-choices")
			if growth.card_index < 0:
				for i in selected:
					_key(KEY_RIGHT)
					await process_frame
				_key(KEY_ENTER)
		elif growth.casting():
			_drive(-game.facing)
		else:
			pilot.step(game)
		if not released.is_empty() and skill_hits > 0:
			await _image("05-first-cast")
		var before := game.hero.position
		var after_hunt := growth.camp_clears==2 and game.chapter==7 and not game._active_pack() and before.x>35.0
		var was_winding := growth.casting() and growth.runner.actions.body_windup(growth.HERO)
		game.vfx._process(STEP)
		game._process(STEP)
		game._physics_process(STEP)
		if after_hunt:
			if before.x < 36.0:
				await _image("06-return")
			return_frames += 1
			return_jump = maxf(return_jump, before.x-game.hero.position.x)
		if was_winding and growth.runner.actions.body_windup(growth.HERO):
			movement_held_ticks += 1
			windup_locked = windup_locked and game.hero.position.is_equal_approx(before)
		if movie and frame % 4 == 0:
			await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_jpg(output.path_join("frames/%05d.jpg" % film_frame), .80)
			film_frame += 1
		elif frame % 60 == 0:
			await process_frame
		if game.chapter == 8:
			await _image("07-chapter9")
			break
	_drive(Vector3.ZERO)
	check(camp_sizes.get(0)==2 and camp_sizes.get(1)==3 and game.growth.camp_clears==2, "two hunting packs of two and three")
	check(camp_xp.get(0)==[2, 0] and game.growth.progress.level==2, "first pack grants the master growth level")
	check(max_side_z > .65, "side trail entered: z %.2f" % max_side_z)
	check(return_frames > 0 and return_jump < .25, "walk back to Lina without a backward snap: %.3fm" % return_jump)
	check(min_gap >= -.003, "hero-wolf minimum clearance %.4fm" % min_gap)
	check(wolf_wall_failures==0, "no hunting wolf intersects wall footprint")
	check(game.happened.has("hounds") and game.pack.beat==game.Pack.Beat.CLEAR and game.dagger_state==4, "last pack is Lina encounter and dagger recovery")
	check(game.chapter == 8, "growth encounter leads into chapter 9")
	check(movement_held_ticks > 0 and windup_locked, "held movement does not move the hero during windup")
	check(skill_hits > 0, "the released card hits a live wolf")
	check(game.growth.kills.size() == 5 and game.growth.progress.level == 2 and game.growth.progress.xp == 0,
		"five real defeats, one level")
	var row: Array = game.growth.CARDS[selected]
	var spec := game.growth.runner.actions.spec(game.growth.HERO, "0")
	check(game.growth.card_index == selected and spec.get("card") == row[0] and released == row[0],
		"selected card releases through the D06 runtime on Q")
	check(game.growth.loadout.cards["0"].tags[0].id == row[1],
		"the selected D06 tag remains equipped")
	check(game.growth.equipped.text.is_empty() and game.growth.equipped.size == Vector2(60, 60),
		"equipped skill uses the fixed icon button")
	var copy_ok := true
	for i in game.growth.CARDS.size():
		var column: VBoxContainer = game.growth.choices.get_child(i).get_child(1)
		var card: String = game.growth.CARDS[i][0]
		copy_ok = copy_ok and column.get_child_count() == 3
		copy_ok = copy_ok and column.get_child(2).text.replace("\n", " ") == game.growth.CARD_COPY[card]
		copy_ok = copy_ok and not "끼운 공격" in column.get_child(2).text
	check(copy_ok, "three cards display the writer's combined effects without tag jargon")
	game.growth.enemy_defeated("slope/2", 100)
	check(game.growth.progress.level == 2 and game.growth.kills.size() == 5, "repeated kill cannot award XP")
	game.chief.begin(game.hero, game.stage)
	game.hero.global_position = game.chief.dog.global_position + Vector3.LEFT * 1.5
	game.chief.phase = game.chief.Phase.RECOVER
	game.chief.evaded = true
	game.chief.horn_health = 0
	game.chief.health = 1
	var before_xp: int = game.growth.progress.xp
	check(game.chief.strike(Vector3.RIGHT) and game.growth.progress.xp > before_xp, "boss defeat grants growth XP")
	var boss_xp: int = game.growth.progress.xp
	game.growth.boss_defeated()
	check(game.growth.progress.xp == boss_xp and game.growth.progress.level == 2, "boss XP granted once without another level")
	game.chief._drop()
	game.hero.global_position = game.chief.reward_at
	check(game.chief.collect() and game.growth.loadout.artifacts.size() == 1 and game.growth.loadout.artifacts[0].instance == "moss_charm", "boss pickup equips moss charm in growth loadout")
	check(not game.chief.collect() and game.chief.player_max > 120 and game.chief.regen > 0, "one pickup applies health and regeneration")
	game.chief_hud.queue_redraw()
	await _image("08-boss-reward-integration")
	if failures:
		print("Final state: ", game.mode, " / ", game.target, " / chapter ", game.chapter, " / pack ", game.pack.beat, " / hero ", game.hero.position, " / camp wait ", game.growth.camp_wait)
		if game._active_pack():
			print("guarding ", game.pack.guarding, " / rock ", game.pack.to_global(game.pack.ROCK), " / dogs ", game.pack.dogs[0].global_position, " / ", game.pack.dogs[1].global_position, " / Lina ", game.stage.lina.global_position)
	game.free()
	quit(1 if failures else 0)


func _released(_root: int, _owner: int, spec: Dictionary, _aim: Dictionary) -> void:
	released = spec.card


func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	root.push_input(event, true)
	event.pressed = false
	root.push_input(event, true)


func _drive(direction: Vector3) -> void:
	var east := direction.dot(Cradle.Field.ACROSS_N)
	var south := direction.dot(Cradle.Field.DOWN_N)
	for action in ["east", "west", "north", "south"]:
		Input.action_release(action)
	for item in [["east", east], ["west", -east], ["south", south], ["north", -south]]:
		if item[1] > 0.0:
			Input.action_press(item[0], item[1])


func _image(id: String) -> void:
	if output.is_empty() or captured.has(id):
		return
	captured[id] = true
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_jpg(output.path_join(id + ".jpg"), .88)


func check(ok: bool, description: String) -> void:
	if not ok:
		failures += 1
	print("PASS " if ok else "FAIL ", description)

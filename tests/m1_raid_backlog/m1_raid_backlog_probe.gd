extends SceneTree
## Run with tests/m1_raid_backlog.py, which isolates the OS user-data paths.
## The only gameplay interventions are the probe's hero placement and return hits.

const Game := preload("res://game.gd")
const Enemies := preload("res://enemies.gd")
const FieldMap := preload("res://field_map.gd")
const Profile := preload("res://village_profile.gd")
const Waves := preload("res://waves.gd")
const FixedInputGame := preload("../fixed_input_game.gd")
const FirstRun := preload("../progression_run.gd")
const Pilot := preload("../progression_pilot.gd")
const HZ := 60
const END_TICK := 720 * HZ
const PARKS := [Vector2(-32, 8), Vector2(-31, 39), Vector2(-9, -34), Vector2(7, 29)]
const PARK_GAP := 13.0

var game: FixedInputGame
var tick := 0
var away := false
var min_gap := INF
var camp_hits: Array = []
var raid_damage := {}
var trajectory: Array = []


func _initialize() -> void:
	run.call_deferred()


func fail(message: String) -> void:
	push_error(message)
	quit(2)


func source_raid(target) -> int:
	if target is Enemies.Foe:
		return target.raid_wave
	if target in game.bosses.active and target.mood == &"raid":
		return int(Waves.rules.timeline.first_big_raid_wave)
	return 0


func live_raiders() -> Dictionary:
	var counts := {}
	for target in game.pack:
		if target.hp <= 0.0 or target.is_queued_for_deletion():
			continue
		var raid := source_raid(target)
		if raid > 0:
			counts[raid] = int(counts.get(raid, 0)) + 1
	return counts


func nearest_threat_at(point: Vector3) -> float:
	var gap := INF
	for target in game.pack:
		if target.hp > 0.0 and not target.is_queued_for_deletion():
			gap = minf(gap, point.distance_squared_to(target.position))
	return sqrt(gap)


func park_hero() -> void:
	var gap := nearest_threat_at(game.hero.position)
	if game.hero_defends_hearth() or not is_equal_approx(game.hero.position.y, 0.0) or gap < PARK_GAP:
		var best_gap := -1.0
		var park := Vector3.ZERO
		for point: Vector2 in PARKS:
			var position := FieldMap.world(point)
			var candidate_gap := nearest_threat_at(position)
			if candidate_gap > best_gap:
				park = position
				best_gap = candidate_gap
		game.hero.position = park
		gap = best_gap
	min_gap = minf(min_gap, gap)


func start_away() -> void:
	away = true
	Input.action_release("attack")
	Pilot.release_actions()
	# Use the same first parking site before checking for nearby threats.
	game.hero.position = FieldMap.world(PARKS[0])
	park_hero()


func end_away() -> void:
	away = false
	Input.action_press("attack")


func on_struck(raid: int, damage: float) -> void:
	raid_damage[raid] = float(raid_damage.get(raid, 0.0)) + damage
	camp_hits.append([tick / float(HZ), raid, damage])


func snapshot() -> Dictionary:
	return {
		"t": tick / float(HZ), "elapsed": game.elapsed,
		"hp": game.camp.hp, "hero_hp": game.hp, "wave": game.waves.wave,
		"alive_by_raid": live_raiders(), "at_hearth": game.hearth_backlog_count(),
		"watchtower_shots": game.camp.watchtower_shots, "settled": game.has_result,
	}


func clear_return() -> int:
	# Use the normal arrival location and a lethal hit through production combat.
	# This exercises boss/foe death, index removal, rewards, and checkpoint logic.
	# In-flight bolts are intentionally left to expire through Enemies.step().
	game._arrive_at_hearth()
	var killed := 0
	for target in game.pack.duplicate():
		if target.hp <= 0.0 or target.is_queued_for_deletion() or source_raid(target) <= 0:
			continue
		game.damage_enemy(target, target.hp * 10.0, Vector3.ZERO, 1.0, false, false)
		if target.hp <= 0.0:
			killed += 1
	start_away()
	return killed


func run() -> void:
	var options := FirstRun.args()
	if not options.has("seed") or not options.has("output") or not options.has("profile"):
		fail("Required arguments: --seed=N --output=PATH --profile=FRESH_PATH [--missed-wave=N] [--strike-mult=N]")
		return
	if not Waves.rules.hearth.has("big_raid_strike_mult"):
		fail("Live game rules do not have hearth.big_raid_strike_mult yet")
		return
	if options.has("strike-mult"):
		Waves.rules.hearth.big_raid_strike_mult = float(options["strike-mult"])

	var encounter_seed := int(options.seed)
	var missed := int(options.get("missed-wave", 0))
	var profile_path: String = options.profile
	if FileAccess.file_exists(profile_path):
		fail("Profile must be fresh: " + profile_path)
		return
	var profile := Profile.new(profile_path)

	seed(encounter_seed)
	game = FixedInputGame.new()
	game.profile = profile
	game.audio.playback_enabled = false
	var enemies := FirstRun.SeededEnemies.new()
	enemies.encounter_seed = encounter_seed
	game.enemies.free()
	game.enemies = enemies
	Game.selected_difficulty = "normal"
	Game.launch_next_run = true
	root.add_child(game)
	game.set_physics_process(false)
	game.camp.struck.connect(on_struck)
	if game.difficulty_id != "normal" or profile.settled_expeditions() != 0 or game.regions.count != 1:
		fail("Expected normal difficulty, no previous expeditions, and a Meadow-only profile")
		return

	var starts := {}
	var ends := {}
	var raid_start_tick := {}
	var raid_end_tick := {}
	var depart_tick := -1
	var return_tick := -1
	var post_end_tick := -1
	if missed > 0:
		if game.waves._plan_for(missed).kind != "big":
			fail("The fixture must call a major raid")
			return
		# Keep the old measurement window while calling only the selected formation.
		var start := 30 + (missed - 1) * 45
		var start_tick := start * HZ
		raid_start_tick[start_tick] = missed
		depart_tick = start_tick - 10 * HZ
		return_tick = start_tick + 60 * HZ
		raid_end_tick[return_tick] = missed
		post_end_tick = mini(END_TICK, return_tick + 30 * HZ)

	var before_clear := {}
	var after_clear := {}
	var before_next_raid := {}
	var killed := 0
	var terminal = null
	var pre_clear_hit_count := 0
	var post_clear_hits: Array = []
	var min_away_hero_hp := INF
	if missed == 0:
		start_away()
	else:
		end_away()

	for frame in range(END_TICK + 1):
		tick = frame
		if frame > 0 and terminal == null:
			if away and frame % 6 == 0:
				park_hero()
			elif not away and (frame - 1) % 6 == 0:
				Pilot.drive(game, true, false)
				if game.awaken_unlocked and game.awaken.ready() and game.nearest(5.0):
					game.awaken.request()
			game.step_simulation(1.0 / HZ)
			if away:
				min_away_hero_hp = minf(min_away_hero_hp, game.hp)
			if game.advance_input_guard() and not away:
				Input.action_press("attack")
			while game.mode == Game.Mode.CHOOSING:
				Input.action_release("attack")
				Pilot.choose_card(game)
			if game.has_result or game.mode != Game.Mode.PLAYING:
				terminal = {"t": game.elapsed, "cause": ("hearth" if game.camp.is_down() else "hero") if game.has_result else "interrupted",
					"banked": game.result_saved}
			if frame % HZ == 0 and terminal == null:
				await process_frame

		if frame == depart_tick and terminal == null:
			start_away()
		if raid_start_tick.has(frame) and (missed == 0 or raid_start_tick[frame] == missed):
			if terminal == null:
				starts[raid_start_tick[frame]] = snapshot()
				game.waves.wave = missed - 1
				if not game.waves.call_next():
					fail("The selected raid did not accept the call")
					return
		if raid_end_tick.has(frame) and (missed == 0 or raid_end_tick[frame] == missed):
			if starts.has(raid_end_tick[frame]):
				ends[raid_end_tick[frame]] = snapshot()
		if frame == return_tick and terminal == null:
			if game.waves.call_next():
				fail("A second call passed while the first raid was still alive")
				return
			before_clear = snapshot()
			pre_clear_hit_count = camp_hits.size()
			killed = clear_return()
			after_clear = snapshot()
		if frame == post_end_tick and not after_clear.is_empty():
			before_next_raid = snapshot()
			post_clear_hits = camp_hits.slice(pre_clear_hit_count)
			if terminal == null:
				end_away()
		if frame % (15 * HZ) == 0:
			trajectory.append(snapshot())

	Input.action_release("attack")
	Pilot.release_actions()
	var file := FileAccess.open(str(options.output), FileAccess.WRITE)
	if not file:
		fail("Cannot write evidence: " + str(options.output))
		return
	file.store_string(JSON.stringify({
		"seed": encounter_seed, "missed_wave": missed, "difficulty": game.difficulty_id,
		"strike_mult": Waves.rules.hearth.big_raid_strike_mult, "max_hp": game.camp.max_hp,
		"terminal": terminal, "simulated_until": game.elapsed, "trajectory": trajectory,
		"t0": starts, "t60": ends, "hp_at_return": before_clear, "hp_after_clear": after_clear,
		"hp_before_next_raid": before_next_raid, "post_clear_hits": post_clear_hits,
		"return_kills": killed, "camp_hits": camp_hits, "damage_by_raid": raid_damage,
		"min_park_gap": min_gap if is_finite(min_gap) else null,
		"min_hero_hp_away": min_away_hero_hp if is_finite(min_away_hero_hp) else null,
	}) + "\n")
	file.close()
	paused = false
	game.queue_free()
	await process_frame
	quit()

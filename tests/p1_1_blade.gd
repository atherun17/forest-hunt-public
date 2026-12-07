extends SceneTree

const Arena := preload("res://game.gd")
const Blade := preload("res://manual_blade.gd")
const FieldMap := preload("res://field_map.gd")
const HudEdge := preload("res://hud_edge.gd")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")
const DT := 1.0 / 60.0
const START := Vector3(22.0, 0.0, 9.0)
const HP := 1000.0
class StagedArena extends Arena:
	var hits := {}

	func damage_enemy(enemy, damage: float, knock: Vector3, weapon_part_multiplier := 1.0, manual := false, earns_rage := true, blade_stage := 0, basic_hit := false, dash_hit := false) -> void:
		if manual:
			var stages: Array = hits.get_or_add(enemy.get_instance_id(), [])
			stages.append(blade_stage)
		super.damage_enemy(enemy, damage, knock, weapon_part_multiplier, manual, earns_rage, blade_stage, basic_hit, dash_hit)


var game
var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func press(key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	game._unhandled_input(event)


func advance(frames: int) -> void:
	for tick in frames:
		game.move_hero(DT)
		game.combat.step(DT, game)


func reset_blade() -> void:
	for cut in game.combat.cuts:
		cut.queue_free()
	game.combat.cuts.clear()
	var tuning: Dictionary = game.blade.tuning
	game.blade = Blade.new()
	game.blade.tuning = tuning
	game.hero.position = START
	game.heading = PI * 0.5
	game.hitstop_left = 0.0
	game.hitstop_gap = 0.0
	game.invulnerable = 0.0


func place(target, offset: Vector3) -> void:
	target.position = START + offset
	game.enemies.track(target)


func spawn(offset: Vector3):
	var foe = game.enemies._spawn(game, "horn_boar")
	foe.hp = HP
	foe.radius = 0.35
	foe.mood = game.enemies.Mood.REST
	foe.windup_left = 1000.0
	place(foe, offset)
	return foe


func opening_sword_damage(base: float) -> float:
	return base * float(Arena.Waves.rules.common_combat.blade_start_mult)


func toggle_and_fight() -> void:
	var target = spawn(Vector3(1.1, 0.0, 0.0))
	advance(80)
	check(target.hp == HP and game.blade.chain == 0, "off leaves the dummy untouched without sword input")
	place(target, Vector3(2.71, 0.0, 0.0))
	press(KEY_T)
	check(game.profile.data.auto_blade_enabled, "T enables the sword")
	advance(5)
	check(game.blade.chain == 0, "auto does not start a swing beyond 2.7 m")
	place(target, Vector3(2.69, 0.0, 0.0))
	advance(1)
	check(game.blade.chain == 1, "auto starts a swing just inside 2.7 m")
	place(target, Vector3(55.0, 0.0, 0.0))

	var records: Array = []
	for automatic in [true, false]:
		reset_blade()
		game.profile.set_auto_blade(automatic)
		game.blade_xp_remainder = 0.0
		game.awaken.rage = 0.0
		var dummy = spawn(Vector3(1.1, 0.0, 0.0))
		dummy.hp = opening_sword_damage(32.0)
		var first_kills: int = game.kills
		var gem_before: int = total_gem_xp()
		var trace: Array = []
		if not automatic:
			Input.action_press("attack")
		for frame in 100:
			var hp_before: float = dummy.hp
			advance(1)
			if dummy.hp < hp_before:
				trace.append([frame, hp_before - dummy.hp])
			if dummy.hp <= 0.0:
				break
		Input.action_release("attack")
		check(game.kills == first_kills + 1 and game.hits.get(dummy.get_instance_id(), []) == [1, 2, 3], "three real sword hits kill the dummy (auto=%s)" % automatic)
		records.append([trace, total_gem_xp() - gem_before, game.blade_xp_remainder, game.awaken.rage])
	check(records[0] == records[1] and records[0][1] > 0, "auto and held sword have identical hit frames, damage, XP bonus and rage")

	reset_blade()
	game.profile.set_auto_blade(true)
	game.add_hitstop(0.075, true)
	game._physics_process(DT)
	check(game.hitstop_left > 0.0, "the stationary sword big hit pauses")
	var before: Vector3 = game.hero.position
	game.touch_controls.axis = Vector2.RIGHT
	game._physics_process(DT)
	check(game.hitstop_left <= 0.0 and game.hero.position.distance_to(before) > 0.01, "stick movement releases the automatic sword big-hit pause this tick")
	for automatic in [true, false]:
		reset_blade()
		game.profile.set_auto_blade(automatic)
		game.add_hitstop(0.075, true)
		game._physics_process(DT)
		check(game.hitstop_left <= 0.0, "movement releases automatic and manual sword hitstop")
	game.touch_controls.axis = Vector2.ZERO
	game.awaken.rage = 0.0
	reset_blade()


func total_gem_xp() -> int:
	var total := 0
	for gem in game.field.gems:
		total += gem.value
	return total


func combo() -> void:
	var near = spawn(Vector3(1.1, 0.0, 0.0))
	var far = spawn(Vector3(3.0, 0.0, 0.0))
	var strike: Array = game.blade.tuning.strikes
	var first_hit_ticks := ceili(float(strike[0].windup) / DT)
	var second_hit_ticks := ceili(float(strike[1].windup) / DT)
	press(KEY_J)
	advance(1)
	check(game.blade.chain == 1 and is_equal_approx(near.hp, HP), "the first press immediately starts the pose without dealing startup damage")
	press(KEY_J)
	advance(first_hit_ticks - 2)
	check(is_equal_approx(near.hp, HP), "no hit before the first active frame")
	advance(1)
	var first_hp := HP - opening_sword_damage(strike[0].damage)
	check(is_equal_approx(near.hp, first_hp), "first strike hits at the active frame")
	check(game.awaken.rage_ratio() > 0.0, "a normal manual sword hit fills the visible resource")
	var second_in := ceili(float(strike[0].recovery) / DT)
	advance(second_in - first_hit_ticks)
	check(game.blade.chain == 1 and is_equal_approx(near.hp, first_hp), "early second tap cannot skip recovery")
	advance(1)
	check(game.blade.chain == 2 and is_equal_approx(near.hp, first_hp), "early second tap is retained until recovery opens, then winds up")
	press(KEY_J)
	advance(second_hit_ticks - 1)
	var second_hp := first_hp - opening_sword_damage(strike[1].damage)
	check(is_equal_approx(near.hp, second_hp), "the second swing deals its own damage on entry to the active phase")
	advance(ceili(float(strike[1].recovery) / DT) - second_hit_ticks + 1)
	var travelling: Array = game.combat.cuts.filter(func(cut): return cut.travel_speed > 0.0)
	check(game.blade.chain == 3 and travelling.size() == 1 and travelling[0].age < 0.0,
		"third input creates one sword wave waiting for the third pose's active phase")
	check(is_equal_approx(near.hp, second_hp) and is_equal_approx(far.hp, HP), "third startup damages neither near nor far foes")
	advance(ceili(float(strike[2].windup) / DT))
	check(is_equal_approx(near.hp, second_hp - opening_sword_damage(strike[2].damage)), "the third cut hits once when its windup ends")
	advance(ceili(float(game.blade.tuning.wave.duration) / DT))
	check(is_equal_approx(near.hp, second_hp - opening_sword_damage(strike[2].damage)),
		"the third strike and its wave cannot both damage the same foe")
	check(is_equal_approx(far.hp, HP - opening_sword_damage(game.blade.tuning.wave.damage)), "wave reaches beyond the melee sector exactly once")
	check(game.hits.get(near.get_instance_id(), []) == [1, 2, 3]
		and game.hits.get(far.get_instance_id(), []) == [3], "the actual damage path receives each stage, including the delayed wave")
	advance(ceili(float(game.blade.tuning.combo_window_sec) / DT))
	press(KEY_J)
	advance(1)
	check(game.blade.chain == 1, "expired combo restarts at the first strike")
	place(near, Vector3(50.0, 0.0, 0.0))
	place(far, Vector3(51.0, 0.0, 0.0))


func dash_cancel() -> void:
	reset_blade()
	var prior_wave: int = game.waves.wave
	var prior_elapsed: float = game.elapsed
	game.waves.wave = 4
	var first = spawn(Vector3(1.2, 0.0, 0.0))
	var endpoint = spawn(Vector3(float(game.blade.tuning.dash_distance_m) + 1.1, 0.0, 0.0))
	var row: Dictionary = game.blade.tuning.strikes[0]
	game.defaults["crit_chance"] = 1.0
	press(KEY_J)
	advance(ceili(float(row.windup) / DT))
	game.defaults["crit_chance"] = 0.0
	check(game.hitstop_left > 0.0, "a critical first sword hit triggers real hitstop")
	check(game.request_recall(), "fixture starts a real recall cast before dash input")
	press(KEY_K)
	game._physics_process(DT)
	check(game.blade.dash_left == 0.0 and game.hitstop_left > 0.0 and game.recall_cast > 0.0,
		"dash cannot skip hitstop or cancel recall during an active swing")
	advance(ceili(float(row.duration) / DT))
	check(game.blade.dash_left == 0.0, "the early dash tap still cannot cancel the first half of recovery")
	while game.blade.swing_delay > game.blade.dash_cancel_at:
		advance(1)
	if game.blade.dash_left == 0.0:
		game.hitstop_left = 2.0 * DT
		press(KEY_K)
		game._physics_process(DT)
	check(game.blade.dash_left > 0.0 and is_zero_approx(game.hitstop_left), "a late dash cancels recovery and clears hitstop")
	check(game.blade.swing_delay == 0.0 and game.blade.close_cut == null, "the dash clears the local swing and its recovery")
	check(game.motion.player != null and game.motion.player.current_animation == &"run", "dash cancels the sword pose")
	check(is_zero_approx(game.recall_cast) and is_zero_approx(game.recall_cooldown), "dash cancels recall without consuming it")
	game.waves.wave = prior_wave
	game.elapsed = prior_elapsed
	var before: float = game.hp
	game.take_damage(20.0)
	check(is_equal_approx(game.hp, before), "dash invulnerability rejects incoming damage")
	var remaining := ceili(game.blade.dash_left / DT)
	press(KEY_J)
	advance(remaining)
	check(game.blade.chain == 0 and is_zero_approx(game.blade.dash_left) and is_equal_approx(endpoint.hp, HP),
		"an attack pressed during travel produces neither a dash strike nor an ordinary swing")
	press(KEY_J)
	var dash_row: Dictionary = game.blade.tuning.dash_cut
	advance(ceili((float(game.blade.tuning.dash_end_stop_sec) + float(dash_row.windup)) / DT))
	check(game.blade.chain == 3 and is_equal_approx(endpoint.hp, HP - opening_sword_damage(dash_row.damage))
		and game.hits.get(endpoint.get_instance_id(), []) == [3], "one explicit press in the end window yields one stage-three dash hit")
	place(first, Vector3(52.0, 0.0, 0.0))
	place(endpoint, Vector3(53.0, 0.0, 0.0))

	reset_blade()
	game.blade.dash_cooldown = 0.06
	press(KEY_K)
	advance(3)
	check(game.blade.dash_left == 0.0 and game.blade.dash_buffer, "dash tap is queued inside the final cooldown window")
	advance(1)
	check(game.blade.dash_left > 0.0 and not game.blade.dash_buffer, "queued dash executes once on the first available tick")
	reset_blade()
	game.blade.dash_cooldown = 0.4
	press(KEY_K)
	advance(26)
	check(game.blade.dash_left == 0.0 and not game.blade.dash_buffer, "stale dash tap expires without executing later")

	reset_blade()
	Input.action_press("attack")
	press(KEY_K)
	advance(ceili(float(game.blade.tuning.dash_duration_sec) / DT))
	var window: float = game.blade.tuning.dash_chain_window_sec
	check(game.blade.dash_strike_left <= window and game.blade.dash_strike_left > window - DT,
		"the dash endpoint opens the 0.2-second follow-up window")
	advance(ceili(window / DT) + 1)
	check(game.blade.chain == 0 and game.combat.cuts.is_empty(), "holding attack through a dash cannot create a slash or a normal swing")
	Input.action_release("attack")
	advance(1)
	press(KEY_J)
	advance(1)
	check(game.blade.chain == 1 and not game.blade.close_cut.dash_strike, "a late sword press after a dash starts a fresh combo")

	reset_blade()
	var late_wave_target = spawn(Vector3(4.8, 0.0, 0.0))
	press(KEY_J)
	advance(1)
	press(KEY_J)
	advance(ceili(float(game.blade.tuning.strikes[0].recovery) / DT))
	press(KEY_J)
	advance(ceili(float(game.blade.tuning.strikes[1].recovery) / DT))
	var waves: Array = game.combat.cuts.filter(func(cut): return cut.travel_speed > 0.0)
	advance(ceili(float(game.blade.tuning.strikes[2].windup) / DT))
	check(waves.size() == 1 and waves[0].age >= 0.0, "the third wave is released before its recovery")
	while game.blade.swing_delay > game.blade.dash_cancel_at:
		advance(1)
	press(KEY_K)
	advance(1)
	check(waves.size() == 1 and game.combat.cuts.has(waves[0]) and game.blade.dash_left > 0.0,
		"cancelling late in the third swing leaves its already released wave in flight")
	advance(12)
	check(game.blade.chain == 0 and game.hits.get(late_wave_target.get_instance_id(), []) == [3]
		and is_equal_approx(late_wave_target.hp, HP - opening_sword_damage(game.blade.tuning.wave.damage)),
		"the released wave keeps stage three and its damage after dash resets the live combo")
	place(late_wave_target, Vector3(54.0, 0.0, 0.0))


func boss_parts() -> void:
	reset_blade()
	game.bosses.trigger_final_boss(game)
	var core = game.bosses.active.back()
	var part = core.parts[0]
	place(core, Vector3(57.0, 0.0, 0.0))
	for other in core.parts:
		place(other, Vector3(58.0, 0.0, 0.0))
	place(part, Vector3(0.0, 0.0, 1.55))
	var closer = spawn(Vector3(0.0, 0.0, -0.95))
	var part_hp: float = part.hp
	var body_hp: float = core.hp
	var rage_before: float = game.awaken.rage
	press(KEY_J)
	advance(ceili(float(game.blade.tuning.strikes[0].windup) / DT))
	check(part.hp < part_hp and is_equal_approx(core.hp, body_hp) and is_equal_approx(closer.hp, HP),
		"manual aim chooses a valid boss part ahead of a closer normal foe")
	check(is_equal_approx(game.awaken.rage - rage_before, (game.awaken.RAGE_PER_HIT + (part_hp - part.hp) * game.awaken.RAGE_PER_DAMAGE_DEALT) * game.blade.tuning.rage_gain_multiplier),
		"boss part rage tracks the HP actually removed from that part")
	place(part, Vector3(58.0, 0.0, 0.0))
	place(closer, Vector3(59.0, 0.0, 0.0))


func rage() -> void:
	reset_blade()
	game.level = 6
	var awaken = game.awaken
	awaken.rage = 0.0
	var target = spawn(Vector3(1.1, 0.0, 0.0))
	awaken.step(140.0)
	press(KEY_F)
	check(awaken.rage_ratio() == 0.0 and not awaken.pending, "elapsed time and an early cast cannot fill rage")
	game.damage_enemy(target, 0.0, Vector3.ZERO)
	game.damage_enemy(target, 9.0, Vector3.ZERO, 1.0, false, false)
	check(awaken.rage_ratio() == 0.0, "zero damage and non-player damage earn no rage")
	game.damage_enemy(target, 15.0, Vector3.ZERO)
	var dealt: float = awaken.RAGE_PER_HIT + 15.0 * awaken.RAGE_PER_DAMAGE_DEALT
	check(is_equal_approx(awaken.rage, dealt), "a hit grants the hit reward and HP-damage reward")
	var fragile = spawn(Vector3(61.0, 0.0, 0.0))
	fragile.hp = 2.0
	game.damage_enemy(fragile, 3000.0, Vector3.ZERO)
	dealt += awaken.RAGE_PER_HIT + 2.0 * awaken.RAGE_PER_DAMAGE_DEALT
	check(is_equal_approx(awaken.rage, dealt), "overkill grants rage only for remaining target HP")
	game.invulnerable = 0.0
	var before: float = game.hp
	game.take_damage(16.0)
	var expected: float = dealt + (before - game.hp) * awaken.RAGE_PER_DAMAGE_TAKEN
	check(game.hp < before and is_equal_approx(awaken.rage, expected), "rage uses mitigated HP loss for received damage")
	game.take_damage(16.0)
	check(is_equal_approx(awaken.rage, expected), "an invulnerable hit does not add rage")
	game.sync_hud()
	check(is_equal_approx(game.hud.rage_progress, awaken.rage_ratio()), "desktop HUD reflects the live rage fraction")
	for hit in 30:
		if awaken.ready():
			break
		game.damage_enemy(target, 45.0, Vector3.ZERO)
	check(is_equal_approx(awaken.rage_ratio(), 1.0), "charge clamps at full")
	var hp_at_cast: float = target.hp
	press(KEY_F)
	awaken.step(DT)
	check(awaken.active() and awaken.casts == 1 and awaken.rage_ratio() == 0.0, "keyboard casts once and consumes full rage")
	check(awaken.last_hits == 1 and is_equal_approx(hp_at_cast - target.hp, awaken.BASE_DAMAGE + awaken.LEVEL_DAMAGE * game.level),
		"awakening applies its shockwave before the damage buff")
	check(awaken.aura.visible and awaken.damage_scale() > 1.0 and awaken.dash_rate() > 1.0, "awakening applies its visual and combat buffs")
	game.damage_enemy(target, 1.0, Vector3.ZERO)
	check(awaken.rage_ratio() == 0.0 and not awaken.ready(), "active awakening does not charge itself")
	awaken.step(awaken.DURATION)
	check(not awaken.active() and not awaken.aura.visible and is_equal_approx(awaken.damage_scale(), 1.0), "the transformation and buffs end together")
	game.damage_enemy(target, 1.0, Vector3.ZERO)
	check(awaken.rage_ratio() > 0.0 and not awaken.ready(), "the next eligible hit can recharge after the transformation")


func finger(index: int, button: Control, point: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = button.get_global_transform_with_canvas() * point
	event.pressed = pressed
	root.push_input(event, true)


func mobile() -> void:
	var touch = game.touch_controls
	touch.live = true
	touch.show()
	touch.set_process_input(true)
	var wave_hud: Control
	var camp_hud: Control
	var radar: Control
	for child in game.hud.get_children():
		if child.has_method("call_rect"):
			wave_hud = child
		elif child.has_method("sanctuary_rect"):
			camp_hud = child
		elif child.has_method("map_rect"):
			radar = child
	check(wave_hud != null and camp_hud != null and radar != null, "mobile utilities, camp status and minimap exist")
	if wave_hud == null or camp_hud == null or radar == null:
		return
	root.content_scale_size = Vector2i(1280, 720)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	game.hero.position = FieldMap.world(Vector2(29.0, 39.0))
	game.camera.position = game.field_camera_target(game.hero.position)
	game.elapsed = 24.0
	game.clock = 24.0
	var saved_wave: int = game.waves.wave
	var saved_burst: int = game.waves.burst_left
	game.waves.wave = 5
	game.waves.burst_left = 1
	for pixels in [Vector2i(2400, 1080), Vector2i(1600, 720), Vector2i(1280, 720)]:
		root.size = pixels
		await process_frame
		await process_frame
		var insets := Vector4(60.0, 28.0, 38.0, 24.0)
		game.hud.fit_safe_area(insets)
		var viewport: Vector2 = root.get_visible_rect().size
		var safe := Rect2(insets.x, insets.y, viewport.x - insets.x - insets.z, viewport.y - insets.y - insets.w)
		check(root.size == pixels and touch.get_global_rect().is_equal_approx(safe), "%s scaled touch controls are inset from the viewport" % pixels)
		check(is_equal_approx(viewport.aspect(), float(pixels.x) / pixels.y), "%s exercises the intended viewport aspect" % pixels)
		check(game.hud.screens.get_global_rect().is_equal_approx(Rect2(Vector2.ZERO, viewport)), "modal overlay still covers the viewport")
		var gameplay: Array[Rect2] = [game.hud.hp_rect(), game.hud.clock_rect(), game.hud.kill_rect(),
			game.hud.slots_rect(), game.hud.level_rect(), radar.map_rect(), camp_hud.bar_rect(), camp_hud.sanctuary_rect()]
		var controls: Array[Rect2] = [wave_hud.call_rect(), wave_hud.recall_rect()]
		var rings := [[touch._stick(), 82.0], [touch._sword(), 55.0], [touch._auto_blade(), touch.AUTO_RADIUS], [touch._dash(), 44.0], [touch._awaken(), 69.0], [touch._pause(), 31.0]]
		for i in rings.size():
			var center: Vector2 = rings[i][0]
			var radius: float = rings[i][1]
			controls.append(Rect2(center - Vector2.ONE * radius, Vector2.ONE * radius * 2.0))
			for j in range(i):
				check(center.distance_to(rings[j][0]) >= radius + float(rings[j][1]), "touch hit regions do not overlap at %s" % pixels)
		for control in controls:
			check(Rect2(Vector2.ZERO, safe.size).encloses(control), "touch target %s inside safe area at %s" % [control, pixels])
			for panel in gameplay:
				check(not control.intersects(panel), "touch target %s avoids HUD panel %s at %s" % [control, panel, pixels])
		check(not controls[0].intersects(controls[1]), "the two utilities do not overlap")
		camp_hud._process(DT)
		var edges: Dictionary = wave_hud._edge_indicators(game, game.waves, game.words)
		check(camp_hud.edge_shown and not edges.gate.is_empty(), "real camp and gate arrow shown at %s" % pixels)
		if camp_hud.edge_shown and not edges.gate.is_empty():
			for control in controls:
				check(not camp_hud.edge_rect().intersects(control) and not (edges.gate.bounds as Rect2).intersects(control),
					"both live arrows avoid touch target %s at %s" % [control, pixels])
		var ext := Vector2(42.0, 30.0)
		for angle in range(0, 360, 10):
			var anchor := HudEdge.safe_anchor(safe.size, Vector2.from_angle(deg_to_rad(angle)), ext, ext)
			check(anchor.is_finite(), "%s has space for a marker at %d degrees" % [pixels, angle])
			for control in controls:
				check(not Rect2(anchor - ext, ext * 2.0).intersects(control), "edge marker clears touch target at %d degrees" % angle)
		finger(0, touch, touch._stick() + Vector2(38.0, 0.0), true)
		check(touch.stick_finger == 0 and touch.axis.x > 0.5, "real viewport coordinates reach the inset joystick at %s" % pixels)
		finger(0, touch, touch._stick(), false)
		print("mobile pixels=%s logical=%s safe=%s controls=%d arrows=2" % [pixels, viewport, safe, controls.size()])

	game.waves.wave = saved_wave
	game.waves.burst_left = saved_burst
	finger(7, touch, touch._auto_blade(), true)
	finger(7, touch, touch._auto_blade(), false)
	check(game.profile.data.auto_blade_enabled and touch.sword_finger == -1, "the small touch toggle enables auto without pressing sword")
	finger(7, touch, touch._auto_blade(), true)
	finger(7, touch, touch._auto_blade(), false)
	check(not game.profile.data.auto_blade_enabled, "the same touch toggle switches auto off")
	var start: Vector3 = game.hero.position
	finger(1, touch, touch._stick() + Vector2(38.0, 0.0), true)
	finger(2, touch, touch._sword(), true)
	advance(1)
	check(touch.stick_finger == 1 and touch.sword_finger == 2 and game.hero.position.distance_to(start) > 0.02 and game.blade.chain == 0,
		"real inset screen events keep independent move and buffered sword contacts")
	finger(1, touch, touch._stick(), false)
	finger(2, touch, touch._sword(), false)
	advance(1)
	check(game.blade.chain == 1, "short touchscreen press executes once stationary")
	check(touch.contacts.is_empty() and touch.axis == Vector2.ZERO, "multitouch releases leave the stick and sword idle")
	while game.blade.swing_delay > game.blade.dash_cancel_at:
		advance(1)
	finger(3, touch, touch._dash(), true)
	finger(3, touch, touch._dash(), false)
	advance(1)
	check(game.blade.dash_left > 0.0, "touch dash uses the same live cancel path")
	advance(ceili(float(game.blade.tuning.dash_duration_sec) / DT))
	for hit in 50:
		if game.awaken.ready():
			break
		game.awaken.record_dealt(20.0)
	finger(4, touch, touch._awaken(), true)
	finger(4, touch, touch._awaken(), false)
	game.awaken.step(DT)
	check(game.awaken.active() and game.awaken.casts == 2, "mobile awakening uses the full rage charge")
	var wave: int = game.waves.wave
	var elapsed: float = game.elapsed
	game.waves.wave = 4
	finger(5, wave_hud, wave_hud.recall_rect().get_center(), true)
	finger(5, wave_hud, wave_hud.recall_rect().get_center(), false)
	check(game.recall_cast > 0.0, "recall button invokes recall when a major raid is ready")
	game.waves.wave = wave
	game.elapsed = elapsed
	game.recall_cast = 0.0
	finger(6, wave_hud, wave_hud.call_rect().get_center(), true)
	finger(6, wave_hud, wave_hud.call_rect().get_center(), false)
	check(game.waves.wave == wave + 1, "second utility calls the next raid")


func start_arena(profile: Profile) -> void:
	Arena.launch_next_run = true
	game = StagedArena.new()
	game.profile = profile
	game.profile.set_auto_blade(false)
	game.profile.set_regions_for_testing(3)
	game.audio.playback_enabled = false
	root.add_child(game)
	game.set_physics_process(false)
	game.settle_frames = 0
	game.rng.seed = 248
	game.defaults.crit_chance = 0.0
	game.levels.clear()
	game.clock = 14.0
	game.elapsed = 14.0
	for foe in game.pack.duplicate():
		game.enemies.forget(foe)
		game.pack.erase(foe)
		foe.free()
	reset_blade()


func run() -> void:
	var scratch := Scratch.create("p1-1-blade")
	var save_path := scratch + "save.json"
	check(Profile.new(save_path).data.auto_blade_enabled, "a new profile starts with auto on")
	var old := FileAccess.open(save_path, FileAccess.WRITE)
	old.store_string('{"gold":17}')
	old.close()
	var profile := Profile.new(save_path, true)
	check(profile.data.gold == 17 and profile.data.auto_blade_enabled, "an existing save without the setting starts with auto on")
	for enabled in [false, true]:
		check(profile.set_auto_blade(enabled), "preference saves immediately")
		var reopened := Profile.new(save_path)
		check(reopened.data.auto_blade_enabled == enabled and reopened.data.gold == 17, "reload preserves the choice and wallet")
	start_arena(profile)
	combo()
	dash_cancel()
	boss_parts()
	rage()
	await mobile()
	game.free()
	start_arena(profile)
	toggle_and_fight()
	game.free()
	Scratch.clear(scratch)
	print("p1_1_blade checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

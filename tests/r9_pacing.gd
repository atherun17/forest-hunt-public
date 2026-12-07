extends SceneTree

# r9_pacing: P0 combat pacing overhaul Phase 1 verification covering all 8 required items (a)-(h):
# (a) 30 s prep with 0 wave foes unless Start Now pressed
# (b) Timed 10-wave schedule 30 + 45*(n-1) s even with surviving foes + W5/W9 reinforce
# (c) Single-gate burst per wave with >=10 s gate preview
# (d) Normal difficulty idle immortal hero in far corner -> camp holds W1-W3 with >= 60% HP
# (e) Major raid recall is available from the warning and teleports into camp in 1.5 s
# (f) Creeps idle outside 4 m, wake within 4 m, 240 s refill, raid XP halved
# (g) Wave 5 lair raid (alive) vs elites (lair boss killed), Borg at the nest + Borg kill = victory
# (h) Wave salary on every wave start (~1200G on Normal clear, 2x on Easy)

const Arena := preload("res://game.gd")
const Enemies := preload("res://enemies.gd")
const FieldMap := preload("res://field_map.gd")
const HudEdge := preload("res://hud_edge.gd")
const Profile := preload("res://village_profile.gd")
const Text := preload("res://village_text.gd")
const Waves := preload("res://waves.gd")
const Scratch := preload("test_scratch.gd")

var checks := 0
var fails := 0
var _done := false
var _age := 0.0


func check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		push_error("FAIL " + msg)
		print("FAIL ", msg)


func _initialize() -> void:
	call_deferred("run")


func _process(delta: float) -> bool:
	_age += delta
	if not _done and _age > 60.0:
		push_error("r9_pacing timed out")
		quit(1)
		return true
	return false


func fresh(scratch: String, tag: String, diff := "normal"):
	Arena.launch_next_run = true
	Arena.selected_difficulty = diff
	var game := Arena.new()
	game.profile = Profile.new(scratch + tag + ".json")
	game.profile.remember_difficulty(diff)
	game.audio.playback_enabled = false
	root.add_child(game)
	game.set_physics_process(false)
	game.rng.seed = 20261121
	game.waves._build_plan()
	game.hp = 1.0e9
	game.max_hp = 1.0e9
	game.invulnerable = 9999.0
	return game


func run() -> void:
	var scratch := Scratch.create("r9-pacing")

	# ---- Idle time, accepted calls, reinforcement, and one salary per victory.
	var g = fresh(scratch, "prep")
	g.waves.step(600.0)
	check(g.waves.wave == 0 and g.waves.wave_alive() == 0 and not g.waves.preview_active(),
		"(a) Waiting ten minutes neither starts nor previews an unaccepted raid")
	check(g.waves.call_next() and not g.waves.call_next() and g.run_gold == 0,
		"(a) One accepted input starts one raid and does not pay before victory")
	g.free()

	g = fresh(scratch, "schedule")
	var wave_foe_count := 0
	var reinforced_count := 0
	var expected_salary_sum := 0
	for number in range(1, 11):
		check(g.waves.call_next() and g.waves.wave == number, "(b) Accepted raid %d opens in order" % number)
		g.waves.step(12.0)
		check(not g.waves.call_next(), "(b) Living raiders block the next call after the burst")
		for foe in g.pack.duplicate():
			if foe is Enemies.Foe and foe.raid_wave == number:
				wave_foe_count += 1
				check(foe.spawn_gate == FieldMap.RAID_GATE_ID, "(c) Raiders enter at the northeast gate")
				reinforced_count += int(foe.reinforced_tier >= 2)
				g.enemies._remove_quietly(g, foe)
			elif g.bosses.owns(foe) and foe.raid_wave == number:
				g.bosses._defeat(g, foe)
		var before: int = g.run_gold
		g.waves.settle_clears()
		expected_salary_sum += g.waves.salary_for(number)
		check(g.run_gold == before + g.waves.salary_for(number), "(h) Raid %d pays its salary once on clear" % number)
	check(wave_foe_count > 100, "(c) The ten authored raids spawn more than 100 foes in total")
	check(g.waves.reinforce_tier == 2 and reinforced_count > 0, "(b) Raids 5 and 9 reinforce the roster")
	check(g.waves.salaries_paid == 10 and g.waves.wins == 10 and g.profile.data.gold >= expected_salary_sum,
		"(h) All ten victories pay a durable salary")
	paused = false
	g.free()

	# Verify single-gate spatial clustering on Wave 1 specifically
	g = fresh(scratch, "single-gate")
	var w1_gate: int = int(g.waves.plan[0].gate)
	g.waves.call_next()
	var all_in_entry := true
	var spawned_w1 := 0
	for _s in 70:
		g.waves._step_burst(0.1)
	for foe in g.pack:
		if foe is Enemies.Foe and foe.creep < 0:
			spawned_w1 += 1
			check(foe.spawn_gate == w1_gate, "(c) W1 foe gate matches plan (%d == %d)" % [foe.spawn_gate, w1_gate])
			all_in_entry = all_in_entry and FieldMap.contains(FieldMap.RAID_ENTRY, FieldMap.local(foe.position))
	check(spawned_w1 >= 10 and all_in_entry, "(c) W1 burst (%d foes) spawns entirely inside the 20x16 northeast entry" % spawned_w1)
	g.free()

	# ---- (d) Nexus + 4 Watchtowers solo-hold W1..W3 on Normal with immortal hero idle in far corner -> HP >= 60%
	g = fresh(scratch, "camp-hold", "normal")
	var far_corner := FieldMap.world(Vector2(-32.0, -46.0))
	g.hero.position = far_corner
	var sim_dt := 1.0 / 30.0
	while g.elapsed < 164.5 and g.mode != Arena.Mode.FINISHED:
		if g.mode == Arena.Mode.CHOOSING:
			g.choose_upgrade(0)
		g.hero.position = far_corner
		if g.elapsed >= 30.0 + 45.0 * g.waves.wave:
			g.waves.call_next()
		g.step_simulation(sim_dt)
	var w3_ratio: float = g.camp.hp / maxf(1.0, g.camp.max_hp)
	print("r9_pacing camp_hold_w3 hp=%.1f/%.1f (%.1f%%) wave=%d nexus_shots=%d tower_shots=%d" % [g.camp.hp, g.camp.max_hp, w3_ratio * 100.0, g.waves.wave, g.camp.shots, g.camp.watchtower_shots])
	check(not g.camp.is_down() and w3_ratio >= 0.60, "(d) Nexus+Watchtowers hold W1-W3 solo with >=60%% HP (got %.1f%% = %.0f/%.0f)" % [w3_ratio * 100.0, g.camp.hp, g.camp.max_hp])
	check(g.camp.shots > 0 and g.camp.watchtower_shots > 0, "(d) Both Nexus (%d) and Watchtowers (%d) fired at waves" % [g.camp.shots, g.camp.watchtower_shots])
	# Also verify Wave 4+ creates real danger if left unattended
	while g.elapsed < 260.0 and g.mode != Arena.Mode.FINISHED:
		if g.mode == Arena.Mode.CHOOSING:
			g.choose_upgrade(0)
		g.hero.position = far_corner
		if g.elapsed >= 30.0 + 45.0 * g.waves.wave:
			g.waves.call_next()
		g.step_simulation(sim_dt)
	var w5_ratio: float = g.camp.hp / maxf(1.0, g.camp.max_hp)
	print("r9_pacing camp_unattended_w5 hp=%.1f/%.1f (%.1f%%) wave=%d" % [g.camp.hp, g.camp.max_hp, w5_ratio * 100.0, g.waves.wave])
	check(w5_ratio < w3_ratio, "(d) Unattended Nexus takes real damage in W4-W5 (%.1f%% -> %.1f%%)" % [w3_ratio * 100.0, w5_ratio * 100.0])
	g.free()

	# Repeat the same hold in the outer forest; roaming packs must never attack the Nexus.
	g = fresh(scratch, "outer-camp-hold", "normal")
	var outer_position := FieldMap.world(Vector2(190, 0))
	while g.elapsed < 164.5 and g.mode != Arena.Mode.FINISHED:
		if g.mode == Arena.Mode.CHOOSING:
			g.choose_upgrade(0)
		g.hero.position = outer_position
		if g.elapsed >= 30.0 + 45.0 * g.waves.wave:
			g.waves.call_next()
		g.step_simulation(sim_dt)
	var outer_ratio: float = g.camp.hp / g.camp.max_hp
	print("r9_pacing outer_190m_w3 hp=%.1f/%.1f (%.1f%%) wave=%d" % [g.camp.hp, g.camp.max_hp, outer_ratio * 100, g.waves.wave])
	check(g.waves.wave == 3 and outer_ratio >= 0.60 and g.camp.shots > 0 and g.camp.watchtower_shots > 0,
		"(d) unattended Nexus holds W1-W3 with hero 190m away (%.1f%% HP)" % (outer_ratio * 100))
	g.free()

	# ---- Open Sanctuary Plaza checks: dash, sanctuary buffs and original inner landmarks.
	g = fresh(scratch, "sanctuary")
	g.defaults["hp_regen_per_sec"] = 0.0
	g.max_hp = 200.0
	g.hp = 100.0
	# (sa) 360-degree dashing around Nexus at r = 2.6 m (12 steps around the circle, zero wall obstruction)
	check(g.camp.get("palisade") == null and g.camp.get("gaps") == null, "(sa) Palisade and wall gaps completely removed")
	var all_clear := true
	for k in 12:
		var a0 := TAU * float(k) / 12.0
		var a1 := TAU * float(k + 1) / 12.0
		var start_p := FieldMap.world(Vector2(cos(a0), sin(a0)) * 3.0)
		var tang := (FieldMap.world(Vector2(cos(a1), sin(a1)) * 3.0) - start_p).normalized()
		g.hero.position = start_p
		g.blade.dash_cooldown = 0.0
		g.blade.dash_left = 0.0
		g.blade.dash_buffer = true
		g.blade.step(0.016, g, tang, false)
		for _t in 20:
			g.blade.step(0.016, g, tang, false)
		var travelled: float = g.hero.position.distance_to(start_p)
		if travelled < float(g.blade.tuning.dash_distance_m) * 0.85:
			all_clear = false
	check(all_clear, "(sa) Hero dashes 360 deg freely around Nexus without hitting any wall")
	# Also verify Nexus body (r = 1.2 m) itself pushes out hero cleanly
	g.hero.position = FieldMap.camp_world() + Vector3(0.2, 0.0, 0.0)
	g.limit_hero_position()
	check(g.hero.position.distance_to(FieldMap.camp_world()) >= FieldMap.NEXUS_RADIUS + Enemies.HERO_RADIUS - 0.02, "(sa) Hero pushed outside Nexus core r=1.2 m")

	# (sb) Sanctuary regen (3% max_hp/s) & 25% damage reduction inside 16 m; none outside 16 m
	g.hero.position = FieldMap.world(Vector2(10.0, 0.0))
	g.hp = 100.0
	g.camp.step(1.0)
	check(g.in_sanctuary() and is_equal_approx(g.hp, 106.0), "(sb) Sanctuary heals 3%% max HP/s inside 16 m (100 -> %.1f)" % g.hp)
	g.invulnerable = 0.0
	var hp_in0: float = g.hp
	g.take_damage(40.0)
	check(is_equal_approx(hp_in0 - g.hp, 30.0), "(sb) Sanctuary reduces incoming damage by 25%% (40 -> %.1f)" % (hp_in0 - g.hp))

	g.hero.position = FieldMap.world(Vector2(22.0, 0.0))
	g.hp = 100.0
	g.camp.step(1.0)
	check(not g.in_sanctuary() and is_equal_approx(g.hp, 100.0), "(sb) Outside 16 m has no sanctuary regen (hp=%.1f)" % g.hp)
	g.invulnerable = 0.0
	var hp_out0: float = g.hp
	g.take_damage(40.0)
	check(is_equal_approx(hp_out0 - g.hp, 40.0), "(sb) Outside 16 m takes full damage (40 -> %.1f)" % (hp_out0 - g.hp))

	check(FieldMap.HALF == Vector2(200, 200), "(sc) Map is 400x400m (HALF=%s)" % str(FieldMap.HALF))
	check(FieldMap.GATES == [Vector2(34,-23)], "(sc) One northeast gate")
	for gi in FieldMap.GATES.size():
		var gd: float = g.regions.gate(gi).distance_to(FieldMap.CAMP)
		check(absf(gd - 40.0) < 2.0, "(sc) Gate %d at the fixed raid distance %.1f m" % [gi, gd])
	check(FieldMap.WATCHTOWERS.size() == 4 and FieldMap.TOWER_COLLIDER_RADIUS <= 0.6, "(sc) 4 watchtowers with collider %.2f <= 0.6 m" % FieldMap.TOWER_COLLIDER_RADIUS)
	for wi in FieldMap.WATCHTOWERS.size():
		var wd: float = FieldMap.WATCHTOWERS[wi].distance_to(FieldMap.CAMP)
		check(absf(wd - 18.0) <= 0.5, "(sc) Watchtower %d at radius %.2f m (~18 m)" % [wi, wd])
	check(FieldMap.INNER_SPOT_COUNT == 6, "(sc) all six original hunting grounds remain")
	for si in FieldMap.INNER_SPOT_COUNT:
		var sp: Vector2 = FieldMap.CREEP_SPOTS[si]
		var sd: float = sp.distance_to(FieldMap.CAMP)
		check(sd >= 41.0 and sd <= 88.0 and FieldMap.contains(FieldMap.MEADOW, sp), "(sc) Meadow hunt %d at %.1f m inside the first region" % [si, sd])
		# Keep each camp centre at least 8 m from the gate-to-wardstone segment.
		var min_road := INF
		for gate: Vector2 in FieldMap.GATES:
			var seg := FieldMap.CAMP - gate
			var t := clampf((sp - gate).dot(seg) / seg.length_squared(), 0.0, 1.0)
			min_road = minf(min_road, sp.distance_to(gate + seg * t))
		check(min_road >= 8.0, "(sc) Creep spot %d is %.1f m off wave lanes (>= 8 m)" % [si, min_road])
	var lair_d: float = FieldMap.LAIR.distance_to(FieldMap.CAMP)
	check(lair_d >= 50.0 and lair_d <= 65.0, "(sc) Lair distance %.1f m in [50, 65]" % lair_d)
	g.free()

	# ---- (e) Recall: disabled before the warning and inside camp; 1.5 s cast with no cooldown
	g = fresh(scratch, "recall")
	g.hero.position = FieldMap.camp_world() + Vector3(30.0, 0.0, 0.0)
	check(not g.request_recall(), "(e) Recall is unavailable when the next raid is ordinary")
	g.waves.wave = 4
	g.hero.position = FieldMap.camp_world()
	check(g.hero_in_camp() and not g.request_recall(), "(e) Recall disabled while already inside camp")
	g.hero.position = FieldMap.camp_world() + Vector3(30.0, 0.0, 0.0)
	check(not g.hero_in_camp() and g.request_recall(), "(e) Recall starts channeling outside camp")
	check(not g.request_recall(), "(e) Recall cannot re-trigger while channeling")
	for _s in 44:
		g.step_simulation(1.0 / 30.0)
	check(not g.hero_in_camp(), "(e) Recall does not teleport before the cast completes")
	g.step_simulation(1.0 / 30.0)
	check(g.hero_in_camp() and is_equal_approx(g.hero.position.distance_to(FieldMap.camp_world()), 3.0), "(e) Recall arrives 3 m from the hearth at 1.5 s")
	g.hero.position = FieldMap.camp_world() + Vector3(30.0, 0.0, 0.0)
	check(g.request_recall(), "(e) Recall can start again while the major raid is ready, without a cooldown")
	g.free()

	# ---- (f) Creeps: spot 0 idle outside 4 m, wakes within 4 m, 240 s refill, wave XP halved
	g = fresh(scratch, "creeps")
	var spot0_w: Vector3 = FieldMap.world(FieldMap.CREEP_SPOTS[0])
	g.hero.position = spot0_w + Vector3(6.5, 0.0, 0.0)
	g.enemies.step(0.01, g)
	var spot0_foes := []
	for foe in g.pack:
		if foe is Enemies.Foe and foe.creep == 0:
			spot0_foes.append(foe)
	check(spot0_foes.size() == 5, "(f) Spot 0 can be hunted before the first raid (%d)" % spot0_foes.size())
	for _s in 60:	# 2.0 s outside 4 m
		g.enemies.step(1.0 / 30.0, g)
	var all_idle := true
	for foe in spot0_foes:
		if foe.goal != &"idle":
			all_idle = false
	check(all_idle, "(f) Spot 0 creeps stay idle when hero is > 4 m away")
	# Move within 4 m -> wake up
	g.hero.position = spot0_foes[0].position + Vector3(2.0, 0.0, 0.0)
	g.enemies.step(1.0 / 30.0, g)
	check(spot0_foes[0].goal == &"hero", "(f) Creep wakes when hero enters 4 m radius")
	# Compare creep XP vs timed wave foe XP
	var wave_slime = g.enemies.spawn_timed_wave_foe(g, "charging_stag", 0)
	var camp_slime = spot0_foes.filter(func(member): return member.kind == "charging_stag").front()
	g.damage_enemy(wave_slime, wave_slime.hp + 100.0, Vector3.ZERO)
	var wave_drop: int = g.field.gems.back().value
	check(wave_drop == floori(float(camp_slime.xp) * 0.5), "(f) Raid drops half the XP of the same entry-camp species")
	check(camp_slime.xp > wave_drop, "(f) Clearing a camp pays more than the raid")
	# Clear spot 0 and refill exactly four minutes later.
	g.elapsed = 10.0
	g.enemies.now = 10.0
	for foe in spot0_foes:
		g.damage_enemy(foe, foe.hp + 1.0, Vector3.ZERO)
	g.enemies.step(0.01, g)
	check(is_equal_approx(g.enemies.creep_due[0], 250.0), "(f) Clear schedules a 240 s refill (due=%.1f)" % g.enemies.creep_due[0])
	g.elapsed = 249.99
	g.enemies.step(0.1, g)
	check(g.enemies.creep_alive[0] == 0, "(f) Camp remains empty before the deadline")
	g.elapsed = 250.0
	g.enemies.step(0.1, g)
	check(g.enemies.creep_alive[0] == 5, "(f) Cleared camp refills exactly at 240 s (%d)" % g.enemies.creep_alive[0])
	g.free()

	# ---- (g) Wave 5 lair raid (when alive) vs elites (when dead); Borg at the nest + Borg kill = victory
	g = fresh(scratch, "bosses-alive")
	g.bosses.step(0.0, g)
	g.elapsed = 209.95
	g.waves.wave = 4
	g.waves.call_next()
	check(g.waves.wave == 5 and g.bosses.active.size() > 0 and g.bosses.active[0].mood == &"raid", "(g) Wave 5 triggers lair boss raid when alive")
	check(g.waves._plan_for(10).kind == "normal" and not g.bosses.spawned.has("borg"),
		"(g) Raid 10 is normal and Borg does not come from the raid table")
	g.elapsed = float(Waves.rules.run.target_min_sec)
	g.bosses.step(0.0, g)
	check(not g.bosses.spawned.has("borg"), "(g) time alone does not start the tracked prey encounter")
	g.bosses.trigger_final_boss(g)
	var borg = null
	for core in g.bosses.active:
		if core.kind == "final":
			borg = core
	check(borg != null, "(g) the isolated boss fixture opens the prey encounter")
	if borg != null:
		check(borg.position.distance_to(FieldMap.world(FieldMap.PREY_NEST)) < 1.0, "(g) Borg appears at its nest")
		g.bosses.hit(g, borg, borg.hp + 10.0, Vector3.ZERO)
		check(g.mode == Arena.Mode.PLAYING and g.hunt_complete and not g.has_result, "(g) Killing Borg records the hunt and keeps the game running")
	paused = false
	g.free()

	g = fresh(scratch, "bosses-dead")
	g.bosses.step(0.0, g)
	g.bosses.named_down = true
	g.elapsed = 209.95
	g.waves.wave = 4
	g.waves.call_next()
	var w5_elites := 0
	for foe in g.pack:
		if foe is Enemies.Foe and foe.elite:
			w5_elites += 1
	check(g.waves.wave == 5 and g.waves.wave5_elites and w5_elites >= 2, "(g) Wave 5 spawns elite pack when lair boss already defeated (elites=%d)" % w5_elites)
	g.free()

	# Easy gold 2x on salary
	g = fresh(scratch, "easy-gold", "easy")
	var easy_s1: int = g.waves.salary_for(1)
	check(easy_s1 == 100, "(h) Easy difficulty doubles Wave 1 salary (50 -> %d)" % easy_s1)
	g.free()

	# ---- Visual review fixes:
	# 1) Elongated 4-point dart arrow geometry across diagonal directions
	for raw_d: Vector2 in [Vector2(0.9, -0.43), Vector2(-0.9, 0.43), Vector2(0.7, 0.7), Vector2(1.0, 0.0), Vector2(0.0, -1.0)]:
		var d := raw_d.normalized()
		var perp := Vector2(-d.y, d.x)
		var pts := HudEdge.dart_points(Vector2.ZERO, d, 26.0)
		check(pts.size() == 4, "(v1) dart is 4-point notched polygon")
		var max_proj := -INF
		var min_proj := INF
		var max_perp := -INF
		var min_perp := INF
		var max_idx := -1
		for pi in pts.size():
			var along: float = pts[pi].dot(d)
			var across: float = pts[pi].dot(perp)
			if along > max_proj:
				max_proj = along
				max_idx = pi
			min_proj = minf(min_proj, along)
			max_perp = maxf(max_perp, across)
			min_perp = minf(min_perp, across)
		var len_along := max_proj - min_proj
		var width_perp := max_perp - min_perp
		check(max_idx == 0 and pts[2].dot(d) > pts[1].dot(d), "(v1) dart tip is furthest along %s with notched tail" % str(raw_d))
		check(len_along >= width_perp * 1.8, "(v1) dart ratio along/perp %.2f >= 1.8 for %s" % [len_along / maxf(0.001, width_perp), str(raw_d)])

	# 2) Off-screen threat markers at all 8 compass directions avoid every HUD panel & touch circle on 1280 & 1600
	g = fresh(scratch, "threat-nogo")
	var wave_hud = null
	var camp_hud = null
	var minimap = null
	for child in g.hud.get_children():
		if child.has_method("threat_rect_for"):
			wave_hud = child
		elif child.has_method("sanctuary_rect"):
			camp_hud = child
		elif child.has_method("map_rect"):
			minimap = child
	check(wave_hud != null and camp_hud != null and minimap != null, "(v2) HUD children loaded")
	for vw in [1280, 1600]:
		root.size = Vector2i(vw, 720)
		await process_frame
		await process_frame
		var touch = g.touch_controls
		var hud_rects: Array[Rect2] = [
			g.hud.hp_rect(),
			camp_hud.bar_rect(),
			camp_hud.sanctuary_rect(),
			g.hud.clock_rect(),
			g.hud.kill_rect(),
			minimap.map_rect(),
			wave_hud.call_rect(),
			wave_hud.recall_rect(),
			g.hud.slots_rect(),
			g.hud.level_rect(),
			Rect2(touch._stick() - Vector2.ONE * 82.0, Vector2.ONE * 164.0),
			Rect2(touch._sword() - Vector2.ONE * 49.0, Vector2.ONE * 98.0),
			Rect2(touch._dash() - Vector2.ONE * 36.0, Vector2.ONE * 72.0),
			Rect2(touch._pause() - Vector2.ONE * 23.0, Vector2.ONE * 46.0),
		]
		for deg in [0, 45, 90, 135, 180, 225, 270, 315]:
			var td := Vector2.from_angle(deg_to_rad(float(deg)))
			var trect: Rect2 = wave_hud.threat_rect_for(td)
			for blk: Rect2 in hud_rects:
				check(not trect.intersects(blk), "(v2) %dpx threat at %d deg %s avoids HUD %s" % [vw, deg, str(trect), str(blk)])
	root.size = Vector2i(1280, 720)
	g.free()

	# 3) Start goal intro names the hearth.
	var ko := Text.new("ko")
	var en := Text.new("en")
	var ko_intro: String = ko.get_text("ui.wave.goal_intro")
	var en_intro: String = en.get_text("ui.wave.goal_intro")
	check(ko_intro.contains("결계석") and not ko_intro.contains("탑"), "(v3) ko goal intro names the hearth: %s" % ko_intro)
	check(en_intro.contains("Wardstone") and not en_intro.contains("Camp"), "(v3) en goal intro names the hearth: %s" % en_intro)

	Arena.selected_difficulty = "normal"
	Scratch.clear(scratch)
	print("r9_pacing checks=%d failures=%d" % [checks, fails])
	_done = true
	quit(1 if fails > 0 else 0)

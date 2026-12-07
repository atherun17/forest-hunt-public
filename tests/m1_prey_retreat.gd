extends SceneTree

const Game := preload("res://game.gd")
const Bosses := preload("res://bosses.gd")
const FieldMap := preload("res://field_map.gd")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")
const Waves := preload("res://waves.gd")
const Words := preload("res://village_text.gd")

var checks := 0
var fails := 0


class Measured extends Game:
	var encounter_events: Array[String] = []

	func record_event(kind: String, id: String) -> void:
		if id == "borg":
			encounter_events.append(kind)
		super(kind, id)


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		push_error(message)


func reach_nest(g: Measured, core: Bosses.Target) -> void:
	for step in 100:
		if core.retreat != Bosses.Retreat.RETURNING:
			return
		g.bosses.step(0.10, g)


func hit_body_to(g: Measured, core: Bosses.Target, hp: float) -> void:
	g.bosses.hit(g, core, (core.hp - hp) / (1.0 + core.body_damage_add), Vector3.ZERO)


func run() -> void:
	var g := Measured.new()
	var profile_path := Scratch.create("m1-prey-retreat") + "save.json"
	g.profile = Profile.new(profile_path)
	g.words = Words.new("ko")
	g.audio.playback_enabled = false
	Game.launch_next_run = true
	root.add_child(g)
	g.set_physics_process(false)
	g.rng.seed = 34
	var rules: Dictionary = Waves.rules.prey
	var nest := FieldMap.world(FieldMap.PREY_NEST)
	g.hunt_trails.nest_revealed = true
	g.hero.position = nest
	g.camera.position = g.field_camera_target(g.hero.position)
	g.bosses.trigger_final_boss(g)
	var core := g.bosses.active.back() as Bosses.Target
	var broken := core.parts[0]
	var living := core.parts[1]
	var threshold := core.max_hp * float(rules.flee_hp_ratio)
	var heal_per_second := core.max_hp * float(rules.flee_regen_ratio_per_sec)
	var resume_hp := core.max_hp * float(rules.flee_resume_hp_ratio)
	check(core.kind == "final" and core.position.is_equal_approx(nest), "The tracked prey spawns at Borg's own nest")
	check(core.first_borg_sighting and is_equal_approx(core.next_cast, 3.5),
		"First Borg sighting preserves the 3.5-second first attack delay")
	var returning_profile := Profile.new(profile_path)
	check(returning_profile.data.borg_intro_seen, "Borg sighting persists before any part break or kill")
	var repeat := Bosses.Target.new()
	repeat.id = "borg"
	g.profile = returning_profile
	g.bosses._intro(g, repeat)
	check(not repeat.first_borg_sighting and is_equal_approx(repeat.next_cast, core.next_cast),
		"A later expedition skips the first sighting and keeps the attack delay")
	repeat.free()
	g.bosses.hit(g, broken, broken.hp * 3.0, Vector3.ZERO)
	check(g.hud.loot_part == g.words.get_text("boss.parts." + broken.id + ".name")
		and g.hud.loot_text.begins_with(g.words.get_text("materials." + str(broken.row.drop_item_id) + ".name")),
		"The break banner presents the part separately from its reward")
	var drops: Dictionary = g.inventory.duplicate(true)
	core.position += FieldMap.world(Vector2(-12, 0))
	g.hero.position = core.position + Vector3(0, 0, 3)
	g.bosses._position_parts(core)
	g.bosses._choose_cast(g, core)
	check(not core.cast.is_empty(), "Borg has an active warning before withdrawing")
	var warning := core.cast.group as Node3D
	hit_body_to(g, core, threshold)
	check(is_equal_approx(core.hp, threshold) and core.retreat == Bosses.Retreat.FIGHTING, "Exactly 30 percent stays in combat")
	hit_body_to(g, core, threshold - 10.0)
	check(core.retreat == Bosses.Retreat.RETURNING and core.retreats == 1, "A live hit below 30 percent starts the first retreat")
	check(core.cast.is_empty() and not warning.visible and warning.is_queued_for_deletion(), "Retreat removes an active attack and its warning")
	check(g.bosses.status().notice == g.words.get_text("encounter.prey_returning"), "Korean encounter bar points out the retreat")
	check(core.retreat_mark.visible and core.retreat_mark.text == "공격 불가", "The body shows that it is untargetable during retreat")
	check(not g.pack.has(core) and not g.pack.has(living) and not g.enemies.nearby(g, core.position, 4.0).has(core), "Body and limb are removed from automatic targeting")
	var initial_hp := core.hp
	var part_hp := living.hp
	g.damage_enemy(core, 100.0, Vector3.ZERO)
	g.damage_enemy(living, 100.0, Vector3.ZERO)
	check(core.hp == initial_hp and living.hp == part_hp and g.inventory == drops, "Already aimed hits cannot deal damage or drop parts during retreat")
	var gap := core.position.distance_to(nest)
	var hero_hp := g.hp
	g.hero.position = core.position
	g.bosses.step(0.25, g)
	var speed := float(core.row.move_speed_mps) * float(core.phase.move_speed_multiplier) * float(rules.flee_speed_mult)
	check(is_equal_approx(gap - core.position.distance_to(nest), speed * 0.25), "Borg moves toward its nest at the configured speed multiplier")
	check(core.hp == initial_hp and g.hp == hero_hp, "Borg neither heals in transit nor deals contact damage")
	check(living.position.distance_to(core.position) > 0.0, "Living part follows the returning body")
	reach_nest(g, core)
	check(core.retreat == Bosses.Retreat.HEALING and core.position.is_equal_approx(nest), "Retreat arrives at the nest instead of the raid chief's den")
	g.words = Words.new("en")
	g.bosses.step(0.0, g)
	check(g.bosses.status().notice == "Recovering at its nest · Give chase", "English encounter bar describes recovery and pursuit")
	check(core.retreat_mark.visible, "The body remains marked while recovering")
	g.bosses.step(0.10, g)
	check(is_equal_approx(core.hp, initial_hp + heal_per_second * 0.10) and core.retreat == Bosses.Retreat.HEALING, "Out of reach, recovery is one percent of maximum HP per second")
	g.hero.position = nest
	g.bosses.step(0.10, g)
	check(core.retreat == Bosses.Retreat.FIGHTING and core.hp < resume_hp, "Pursuit resumes combat before recovery to 60 percent")
	check(not core.retreat_mark.visible, "The body marker disappears when combat resumes")
	check(core.phase.phase == 2 and broken.hp == 0.0 and not g.pack.has(broken) and g.inventory == drops, "Pursuit preserves phase two, broken parts and prior rewards")
	check(g.pack.count(core) == 1 and g.pack.count(living) == 1 and g.enemies.nearby(g, nest, 4.0).has(living), "Only surviving hitboxes return once")
	hit_body_to(g, core, threshold - 20.0)
	check(core.retreat == Bosses.Retreat.RETURNING and core.retreats == 2, "Recrossing the threshold may start the second retreat")
	check(core.retreat_mark.visible and core.retreat_mark.text == "Untargetable", "The second retreat reuses the marker in English")
	g.hero.position = FieldMap.camp_world()
	g.bosses.step(0.0, g)
	for step in 40:
		if core.retreat == Bosses.Retreat.FIGHTING:
			break
		g.bosses.step(1.0, g)
	check(is_equal_approx(core.hp, resume_hp) and core.retreat == Bosses.Retreat.FIGHTING, "Without pursuit, recovery tops out and combat restarts at 60 percent")
	hit_body_to(g, core, threshold - 50.0)
	check(core.retreats == int(rules.flee_max_count) and core.retreat == Bosses.Retreat.FIGHTING, "The two-retreat limit prevents repeated evasion")
	check(not g.has_result and g.encounter_events.count("prey_flee") == 2 and g.encounter_events.count("prey_nest") == 2 and g.encounter_events.count("prey_resume") == 2, "Both retreats complete with no premature settlement")
	hit_body_to(g, core, 0.0)
	check(g.hunt_complete and not g.has_result and g.profile.stock("edeline_rune_core") == 1
		and g.encounter_events.count("boss_kill") == 1, "Defeating prey after two retreats records one trophy and continues the run")
	g.free()
	print("m1_prey_retreat checks=%d failures=%d" % [checks, fails])
	quit(1 if fails else 0)

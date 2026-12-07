extends SceneTree

# Run from proto with --headless --script ../tests/encounter_r2.gd.
const Bosses := preload("res://bosses.gd")
const Enemies := preload("res://enemies.gd")
const Combat := preload("res://combat.gd")
const Forest := preload("res://forest.gd")
const Text := preload("res://village_text.gd")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")

class Field extends Node3D:
	var xp := 0
	func drop(_point: Vector3, count: int) -> void:
		xp += count
	func vacuum() -> void:
		pass

class Harness extends Node3D:
	var words: RefCounted
	var camera := Camera3D.new()
	var rules: Dictionary = read_table("run")
	var enemies_data: Dictionary = read_table("enemies")
	var materials: Dictionary = read_table("materials")
	var weapons: Dictionary = read_table("weapons")
	var levels: Dictionary = {"dagger":5,"slash":5,"orb":4,"ancient_lightning":3}
	var weapon_effects := {}
	var hero := Node3D.new()
	var field := Field.new()
	var rng := RandomNumberGenerator.new()
	var bosses := Bosses.new()
	var enemies := Enemies.new()
	var combat := Combat.new()
	var pack: Array = []
	var elapsed := 0.0
	var kills := 0
	var inventory := {}
	var reward_names: Array = []
	var events: Array = []
	var finish_count := 0
	var damage_received := 0.0
	var slow_count := 0
	var heading := 0.0
	var casting := 0.0
	var modifiers := {}
	var body_damage := 0.0
	var level := 1

	func reward_enemy_purse(_source: String, _share: float, _pays_gold := true) -> void:
		pass
	func xp_surge(at: Vector3, count: int, share := 1.0, _manual := false, source_share := 1.0) -> void:
		var total := 0
		for n in count:
			total += int(rules.xp_curve[level - 1 + n].xp_to_next)
		field.drop(at, roundi(total * share * source_share))
	static func read_table(id: String) -> Dictionary:
		return JSON.parse_string(FileAccess.get_file_as_string("res://data/"+id+".json"))
	func _ready() -> void:
		rng.seed = 1911
		add_child(hero)
		add_child(camera)
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera.size = 14.0
		camera.position = Vector3(12, 15, 18)
		camera.look_at(Vector3.ZERO)
		add_child(field)
		add_child(bosses)
		add_child(enemies)
		add_child(combat)
	func add_shadow(_node, _size: Vector3) -> void:
		pass
	func stat(id: String) -> float:
		return float(modifiers.get(id,0))
	func record_event(kind: String, id: String) -> void:
		events.append({"kind":kind,"id":id,"time":elapsed})
	func reward_material(id: String, count: int, _at: Vector3) -> void:
		inventory[id] = int(inventory.get(id,0))+count
		reward_names.append(words.get_text("materials." + id + ".name"))
	func take_damage(amount: float, _attacker = null) -> void:
		damage_received += amount
	func apply_slow(_multiplier: float, _seconds: float) -> void:
		slow_count += 1
	func finish(_won: bool) -> void:
		finish_count += 1
	func nearest(radius: float, _prefer_part := false, ranged := false) -> Node3D:
		var best: Node3D
		var near := radius*radius
		for target in pack:
			if target.hp <= 0 or target.is_queued_for_deletion(): continue
			if ranged and not enemies.ranged_eligible(self, target, radius): continue
			var distance := hero.position.distance_squared_to(target.position)
			if distance <= near:
				near = distance
				best = target
		return best
	func damage_enemy(target, damage: float, knock: Vector3, part_multiplier := 1.0, _manual := false, _earns_rage := true, _blade_stage := 0, _basic_hit := false, _dash_hit := false) -> void:
		if target.hp <= 0: return
		if bosses.owns(target):
			if target.kind == "final": body_damage += damage
			bosses.hit(self,target,damage,knock,part_multiplier)
		else:
			target.hp -= damage
			if target.hp <= 0:
				pack.erase(target)
				target.queue_free()

var failures := 0
var checks := 0
var _done := false
var _age := 0.0

func _initialize() -> void:
	if "--auto-select" in OS.get_cmdline_user_args():
		call_deferred("_measure_progression")
	else:
		call_deferred("_run")

func _process(delta: float) -> bool:
	_age += delta
	if not _done and _age > 80.0:
		print("FAIL encounter_r2 timed out")
		quit(1)
		return true
	return false

func _measure_progression() -> void:
	await preload("progression_run.gd").measure(self)

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok: failures += 1
	print(("PASS " if ok else "FAIL ")+message)

func harness(language := "en") -> Harness:
	var g := Harness.new()
	g.words = Text.new(language)
	root.add_child(g)
	return g

# The published GLB splits the body/legs, tusks and dorsal armour into three meshes.
# Count ground contacts on the body itself, relative to its own centre.
func check_borg_shape(visual: Node3D) -> void:
	var fallback: MeshInstance3D
	if visual is MeshInstance3D:
		fallback = visual
	else:
		var slots = Bosses.Figures.AssetSlots
		var model_key: String = slots.model_path("borg")
		var cached: PackedScene = slots._scenes[model_key]
		slots._scenes[model_key] = null
		fallback = Bosses.Figures.colossus() as MeshInstance3D
		slots._scenes[model_key] = cached
	var fallback_size := fallback.get_aabb().size
	check(fallback_size.y < 3 and fallback_size.z > 3.5,
		"fallback Borg is broad low boar, no tall antlers: %s" % fallback_size)
	if fallback == visual:
		return
	fallback.free()
	var body := visual.find_child("body", true, false) as MeshInstance3D
	check(body != null and body.mesh != null, "commissioned GLB includes independent body mesh")
	if body == null or body.mesh == null:
		return
	var to_model := visual.global_transform.affine_inverse() * body.global_transform
	var bounds: AABB = to_model * body.get_aabb()
	var size := bounds.size
	check(size.z > 1.5 * maxf(size.x, size.y),
		"GLB body (without tusks/carapace) length >= 1.5 times both height and width: %s" % size)
	# A long snout or tail moves the body's centre away from the hoof rectangle.
	# Split the ground contacts by their own centre and require anatomical separation.
	var contacts := PackedVector3Array()
	for surface in body.mesh.get_surface_count():
		var vertices: PackedVector3Array = body.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
		for vertex in vertices:
			var point := to_model * vertex
			if point.y <= bounds.position.y + .045:
				contacts.append(point)
	var feet := {}
	if not contacts.is_empty():
		var footprint := AABB(contacts[0], Vector3.ZERO)
		for point in contacts:
			footprint = footprint.expand(point)
		var centre := footprint.get_center()
		for point in contacts:
			if absf(point.x - centre.x) < .15 * size.x or absf(point.z - centre.z) < .10 * size.z:
				continue
			var side := 1 if point.x > centre.x else -1
			var end := 1 if point.z > centre.z else -1
			feet[Vector2i(side, end)] = true
	check(feet.size() == 4, "body has four distinct ground-contact quadrants")


func _run() -> void:
	seed(1911)
	var g := harness()
	var data := g.bosses.encounters
	check(g.rules.duration == 480,"runtime duration target = 480")
	check(data.minibosses.size() == 1 and bool(data.minibosses[0].get("lair", false)) and int(data.minibosses[0].get("raid_sec", -1)) == 240,"one lair mini with raid scheduled at 240")
	check(data.boss.spawn_sec == 360 and data.boss.parts.size() == 2,"Borg at 360, exactly two parts")
	var species := {}
	var segments: Array = g.read_table("spawns").segments
	for row: Dictionary in segments:
		for id: String in row.enemy_weights: species[id] = true
	check(species.size() == 3 and species.has_all(["charging_stag","horn_boar","briar_wolf"]),"three legacy IDs map to stag, boar, hound")
	check(segments.back().end_sec >= 720,"waves cover full 12-minute target window")
	g.elapsed = 239.99
	g.bosses.step(0,g)
	check(g.bosses.active.size() == 1 and g.bosses.active[0].mood == &"sleep","lair mini sleeps before 240 raid")
	g.elapsed = 240
	g.bosses.step(0,g)
	g.bosses.step(0,g)
	check(g.bosses.active.size() == 1 and g.bosses.active[0].mood == &"raid","lair mini wakes once to raid at 240")
	check(g.bosses.active[0].max_hp == 4200, "mini has 4200 HP")
	var mini = g.bosses.active[0]
	g.bosses.hit(g,mini,mini.hp,Vector3.ZERO)
	check(g.inventory.get("rare_rune_fragment",0) == 2 and g.field.xp == 25,"raiding mini guarantees fragments and awards half of two levels of XP (15+35)")
	check(g.finish_count == 0,"mini defeat never clears run")
	var after_mini := g.inventory.duplicate(true)
	g.elapsed = 359.99
	g.bosses.step(0,g)
	check(g.bosses.active.is_empty(),"Borg absent before 360")
	g.elapsed = 360
	g.bosses.step(0,g)
	var core = g.bosses.active[0]
	check(core.kind == "final" and core.parts.size() == 2 and g.pack.size() == 3,"body and exactly two targetable parts")
	check(core.max_hp == 31200 and core.parts[0].max_hp == 5200 and core.parts[1].max_hp == 5200, "Borg has 31200 HP and two 5200-HP parts")
	check_borg_shape(core.visual)
	check(g.bosses.status().name == g.words.get_text("boss.borg.name"),"localized boss title through existing key")
	g.bosses.words = Text.new("ko")
	check(g.bosses.status().parts[0].name == g.bosses.words.get_text("boss.parts.moonlit_antlers.name"),"Korean part title through existing key")
	g.bosses.words = g.words
	for time in [480,720]:
		g.elapsed = time
		g.bosses.step(0,g)
	check(g.finish_count == 0 and g.inventory == after_mini and g.bosses.active.size() == 1,"480/720 deadline never grants final reward or second mini")
	g.bosses._clear_cast(core)
	core.notice_until = 0
	core.cursor = 1
	g.bosses._choose_cast(g,core)
	var arc_before: float = core.cast.lobe_half
	var tusk = core.parts[0]
	var other_figure := Bosses.Figures.colossus()
	var tusk_mesh: Node3D = core.visual.find_child("tusks", true, false)
	var shell_mesh: Node3D = core.visual.find_child("carapace", true, false)
	if tusk_mesh:
		check(tusk.visual == tusk_mesh and core.parts[1].visual == shell_mesh,
			"damage targets use original GLB tusk and carapace meshes")
	var source_material: Dictionary = g.materials.shattered_moon_antler.duplicate(true)
	g.bosses.hit(g,tusk,tusk.hp,Vector3.ZERO)
	check(tusk.hp == 0 and not tusk.visual.visible and not g.pack.has(tusk),"tusk fracture removes target and visible paired tusks")
	if tusk_mesh:
		check(not tusk_mesh.visible and shell_mesh.visible and other_figure.find_child("tusks", true, false).visible,
			"tusk fracture hides only the struck mesh on this individual")
	other_figure.free()
	check(core.cast.lobe_half < arc_before,"tusk fracture narrows warning already on floor")
	var rewarded: int = g.inventory.get("shattered_moon_antler",0)
	check(rewarded >= 1 and rewarded <= 2,"tusk yields legacy iron-tusk material")
	check(g.reward_names.back() == g.words.get_text("materials.shattered_moon_antler.name"),"part loot popup receives localized material name")
	check(g.materials.shattered_moon_antler == source_material and not source_material.has("name"),"collecting a localized drop leaves source data intact")
	g.bosses.hit(g,tusk,99999,Vector3.ZERO)
	check(g.inventory.shattered_moon_antler == rewarded and g.inventory.rare_rune_fragment == 4, "first part adds two fragments once")
	var shell = core.parts[1]
	g.bosses.hit(g,shell,shell.hp,Vector3.ZERO)
	if shell_mesh:
		check(not shell_mesh.visible and core.visual.find_child("body", true, false).visible,
			"shell fracture hides GLB shell while the torso remains visible")
	check(not shell.visual.visible and g.inventory.get("mossy_rune_carapace",0) >= 1 and is_equal_approx(core.body_damage_add,.20),"carapace fracture yields hide and raises body damage")
	check(core.hp == core.max_hp and g.finish_count == 0 and not g.inventory.has("wardens_vine_tail"),"part damage neither kills body nor grants corpse meat")
	var death_inventory := g.inventory.duplicate(true)
	check(death_inventory.rare_rune_fragment == 6, "mini and two parts award six fragments before settlement")
	g.bosses.hit(g,core,core.max_hp*.51,Vector3.ZERO)
	check(core.phase.phase == 2,"half health unlocks phase two")
	for id: String in core.phase.unlocked_patterns:
		g.bosses._clear_cast(core)
		core.ready_at.clear()
		core.cursor = core.phase.unlocked_patterns.find(id)
		g.bosses._choose_cast(g,core)
		core.notice_until = 0
		check(g.bosses.status().notice == g.words.get_text("encounter.patterns."+id),"localized pattern "+id)
		g.bosses._cast_step(float(core.cast.row.telegraph_sec),g,core)
		check(core.cast.stage == "attack","warning precedes attack "+id)
		for i in 480:
			if core.cast.is_empty(): break
			g.bosses._cast_step(1.0/60,g,core)
		check(core.cast.is_empty(),"pattern resolves "+id)
	g.bosses.hit(g,core,999999,Vector3.ZERO)
	check(g.finish_count == 1 and g.inventory.get("edeline_rune_core",0) == 1 and g.inventory.get("wardens_vine_tail",0) == 2,"corpse grants core and legacy neck meat exactly on kill")
	check(is_instance_valid(core.visual) and core.visual.get_parent() == g.bosses and not core.visual.is_queued_for_deletion(),"defeat leaves boar corpse visual")
	check(g.reward_names.back() == g.words.get_text("materials.wardens_vine_tail.name"),"corpse reward receives localized neck-meat name")
	g.bosses._defeat(g,core)
	check(g.finish_count == 1 and g.inventory.wardens_vine_tail == 2 and g.inventory.rare_rune_fragment == 12,
		"boss grants six extra fragments once; full clear totals twelve")
	var scratch := Scratch.create("progression-fragments")
	var lost := Profile.new(scratch + "death.json")
	var won := Profile.new(scratch + "win.json")
	check(lost.store_run_rewards(0, death_inventory, {}) and lost.complete_run(true, "meadow"), "parts are stored before wardstone loss")
	check(won.store_run_rewards(0, g.inventory, {}) and won.complete_run(false, "meadow"), "full hunt loot persists")
	check(lost.data.materials.rare_rune_fragment == 6 and won.data.materials.rare_rune_fragment == 12, "game end retains all six or twelve collected fragments")
	Scratch.clear(scratch)
	for id in ["shattered_moon_antler","mossy_rune_carapace","wardens_vine_tail","edeline_rune_core"]:
		check(g.materials.has(id),"legacy material kept "+id)
	_overlap_checks()
	_pressure_checks()
	_enemy_checks()
	var meadow := Forest.new()
	root.add_child(meadow)
	check(meadow.has_node("WindmillMeadow") and meadow.get_node("WindmillMeadow").mesh.get_surface_count() > 5,"meadow mesh builds with windmills and stone walls")
	await process_frame
	await _balance_checks()
	print("RESULT checks=%d failures=%d" % [checks,failures])
	_done = true
	quit(0 if failures == 0 else 1)

func _overlap_checks() -> void:
	var g := harness()
	g.bosses._spawn(g, g.bosses.encounters.boss, true, 0)
	var body = g.bosses.active[0]
	var tusks = body.parts[0]
	g.hero.position = tusks.position
	var facing: Vector3 = tusks.position.direction_to(body.position)
	g.heading = atan2(facing.x, facing.z)
	g.combat.manual_cut(g, {"damage": 10, "radius": 2.5, "arc_deg": 90, "knockback": 0, "duration": 0.1}, 1)
	g.combat._advance_cuts(1.0 / 60, g)
	g.combat._advance_cuts(1.0 / 60, g)
	check(tusks.hp == tusks.max_hp - 10 and body.hp == body.max_hp - 10,
		"a single area swing overlapping both hitboxes hits each pool once")
	g.free()

func plain_count(g) -> int:
	# Elites (240/300) ride on top of the segment target, so the pressure checks count the rest.
	var n := 0
	for foe in g.pack:
		if not foe.elite:
			n += 1
	return n

func _pressure_checks() -> void:
	var g := harness()
	g.enemies.start(g)
	for row in [[330, 48, 0.55], [360, 12, 2.5], [390, 12, 2.5], [420, 12, 2.5], [450, 12, 2.5], [480, 12, 2.5]]:
		var segment: Dictionary = g.enemies.segments[int(row[0]) / 30]
		check(segment.target_concurrent_enemies == row[1] and is_equal_approx(segment.spawn_interval_sec, row[2]),
			"wave at %d seconds: target %d, interval %.2f" % row)
	g.elapsed = 330
	g.enemies._spawn_due(30, g, g.pack.size())
	check(g.pack.size() == 48, "pre-boss surge fills to 48")
	for frame in 300:
		g.elapsed = 330.0 + frame / 60.0
		g.enemies.step(1.0 / 60, g)
	check(plain_count(g) == 48, "330s pressure holds 48 live moving enemies (elites ride on top)")
	g.elapsed = 360
	g.enemies._spawn_due(1, g, plain_count(g))
	check(plain_count(g) == 48, "relief stops replacements while existing enemies remain")
	while plain_count(g) > 11:
		var enemy = g.pack.back()
		g.damage_enemy(enemy, enemy.hp, Vector3.ZERO)
	g.enemies._spawn_due(1, g, plain_count(g))
	check(plain_count(g) == 12, "relief supplies replacements only up to 12")
	g.elapsed = 330
	g.enemies._spawn_due(24.0, g, plain_count(g))
	check(plain_count(g) == 48, "330s pressure restores the 48-enemy wave")
	g.free()

func _enemy_checks() -> void:
	var g := harness()
	g.enemies.start(g)
	for target in g.pack.duplicate():
		g.pack.erase(target)
		target.free()
	for id in ["charging_stag","briar_wolf"]:
		var foe = g.enemies._spawn(g,id)
		foe.position = Vector3(0,0,-3)
		check(g.enemies._prepare_attack(foe,Vector3.BACK,3),"charge telegraph begins "+id)
		check(foe.lane.visible and foe.mood == Enemies.Mood.WARN,"visible fixed-lane warning "+id)
		var z: float = foe.position.z
		g.enemies._move(foe,.1,g,{})
		check(is_equal_approx(foe.position.z,z),"no travel during warning "+id)
		g.enemies._move(foe,2,g,{})
		check(foe.mood == Enemies.Mood.DASH and not foe.lane.visible,"warning transitions to dash "+id)
		var before: float = g.damage_received
		g.enemies._move(foe,1,g,{})
		check(g.damage_received - before == float(foe.stats.melee_damage) and foe.mood == Enemies.Mood.REST,"one swept dash hit and recovery "+id)
	var boar = g.enemies._spawn(g,"horn_boar")
	boar.position = Vector3(0,0,1.7)
	check(g.enemies._prepare_attack(boar,Vector3.FORWARD,1.7),"boar circular spore warning outside melee reach")
	var hp: float = boar.hp
	var damage_before: float = g.damage_received
	g.enemies._move(boar,1.3,g,{})
	check(boar.mood == Enemies.Mood.ACTIVE and g.damage_received == damage_before,"spore warning opens a separate active window")
	g.enemies._move(boar,.2,g,{})
	check(boar.hp == hp and g.damage_received - damage_before == 12.0 and g.slow_count == 1 and boar.mood == Enemies.Mood.REST,"boar releases slowing spores once without suicide")
	check(g.enemies._swept_hit(Vector3(0,0,-10),Vector3(0,0,10),Vector3.ZERO,.5),"fast swept segment cannot tunnel")
	check(not g.enemies._swept_hit(Vector3(2,0,-10),Vector3(2,0,10),Vector3.ZERO,.5),"outside charge lane stays safe")
	boar.cooldown = 0
	boar.mood = Enemies.Mood.CHASE
	boar.position = Vector3(0,0,1.7)
	g.enemies._prepare_attack(boar,Vector3.FORWARD,1.7)
	g.hero.position = Vector3(7,0,6)
	var before := g.damage_received
	g.enemies._move(boar,1.3,g,{})
	g.enemies._move(boar,.2,g,{})
	check(g.damage_received == before and g.slow_count == 1 and boar.mood == Enemies.Mood.REST,"walking out of spore warning avoids hit and slow through the full active window")
	g.free()

func _balance_checks() -> void:
	seed(1911)
	# Deterministic actual automatic combat, immortal pilot, no manual sword.
	# Pilot follows target at 2.4m; late-run four-slot mid-level build, no upgrades.
	var g := harness()
	g.elapsed = 360
	g.bosses._spawn(g,g.bosses.encounters.boss,true,0)
	var core = g.bosses.active[0]
	var seconds := 0.0
	while g.finish_count == 0 and seconds < 300:
		if not is_instance_valid(core):
			check(false,"boss remains valid until victory; finish=%d active=%d seconds=%.2f" % [g.finish_count,g.bosses.active.size(),seconds])
			break
		var target = core
		for part in core.parts:
			if part.hp > 0:
				target = part
				break
		g.hero.position = target.position+Vector3(0,0,2.4)
		g.camera.position = g.hero.position + Vector3(12, 15, 18)
		var aim: Vector3 = target.position-g.hero.position
		g.heading = atan2(aim.x,aim.z)
		g.elapsed += 1.0/60
		g.bosses.step(1.0/60,g)
		g.combat.step(1.0/60,g)
		seconds += 1.0/60
		if fmod(seconds,10.0) < .017:
			await process_frame
	print("BALANCE auto_only build=dagger5,slash5,orb4,ancient_lightning3 seed=1911 boss_seconds=%.2f clear_seconds=%.2f finished=%s" % [seconds,360+seconds,g.finish_count == 1])
	var previous := 360.0
	for event: Dictionary in g.events:
		if event.kind == "part_break":
			print("BALANCE break=%s after_spawn=%.2fs since_last_break=%.2fs" % [event.id, event.time - 360.0, event.time - previous])
			previous = event.time
	check(g.finish_count == 1 and seconds >= 40 and seconds <= 60, "fixed automatic build clears the revised 31200-HP Borg in 40-60 seconds")
	g.free()

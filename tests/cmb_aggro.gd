extends SceneTree

const Game := preload("res://game.gd")
const Squad := preload("res://companion_squad.gd")
const Threat := preload("res://enemy_threat.gd")
const Scratch := preload("test_scratch.gd")
const DT := 1.0 / 60.0

var game: Game
var checks := 0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(condition: bool, description: String) -> void:
	checks += 1
	print(("PASS " if condition else "FAIL ") + description)
	if not condition:
		failures += 1


func run() -> void:
	var scratch := Scratch.create("cmb-aggro")
	Game.launch_next_run = true
	game = preload("res://main.tscn").instantiate() as Game
	game.profile = Game.Profile.new(scratch.path_join("profile.json"))
	game.words = Game.VillageText.new("ko")
	game.rng.seed = 583
	root.add_child(game)
	await process_frame
	game.set_physics_process(false)
	game.hud.focus_pause_ready = false
	if game.mode != Game.Mode.PLAYING:
		game.form_ui._pick_weapon("sword")
	await process_frame
	clear_field()
	game.hero.position = Game.FieldMap.world(Vector2(20, -12))
	game.camera.position = game.field_camera_target(game.hero.position)
	rules()
	field()
	clear_field()
	charge_and_borg(Game.FieldMap.world(Vector2(20, -12)))
	game.free()
	Scratch.clear(scratch)
	print("CMB-AGGRO checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)


func rules() -> void:
	var point := Vector3.ZERO
	var allies := {1: Vector3(0, 0, 4), -1: Vector3(0, 0, 3)}
	var threat := Threat.new()
	check(threat.choose(allies, point, 0.0, 0.0, false) == -1, "discovery favors the closest living ally")
	for ranged in [false, true]:
		threat = Threat.new()
		threat.discovered = true
		threat.add(1, 100)
		threat.add(-1, 120)
		check(threat.choose(allies, point, 0.0, 0.0, ranged) == (1 if ranged else -1),
			"target hysteresis follows the attack range class")
	threat = Threat.new()
	threat.add(1, 30)
	threat.provoke(-1)
	check(threat.choose(allies, point, 0.0, 0.0, false) == -1, "ordinary taunt pulls the foe")
	threat.add(1, 100)
	check(threat.choose(allies, point, 1.0, 0.0, false) == 1, "damage can take ordinary taunt back")
	threat.provoke(-1, 4.0)
	check(not threat.scores.has(1), "forced taunt clears old threat")
	threat.add(1, 1000)
	check(threat.choose(allies, point, 3.99, 0.0, false) == -1, "damage cannot break the forced window")
	check(threat.choose(allies, point, 4.0, 0.0, false) == -1 and threat.scores[-1] > threat.scores[1],
		"forced target leads when the lock expires")
	allies[-1] = Vector3(16, 0, 0)
	check(threat.choose(allies, point, 4.1, 0.0, false) == 1 and not threat.scores.has(-1),
		"out-of-range ally drops out of the threat table")


func field() -> void:
	var origin := game.hero.position
	var foe := game.enemies._spawn(game, "briar_wolf", false, origin + Vector3(3, 0, 0))
	move(foe, 0.10)
	check(foe.position.x < origin.x + 3 and foe.attack_target == 1 and foe.threat == null,
		"solo hunter retains the original chase")
	check(game.combat.assign_companion(game, "valen"), "Valen joins the live field")
	var squad: Squad = game.combat.companions
	var valen: Squad.Member = squad.members.valen
	var va: Dictionary = squad.battle.actors[valen.id]
	place(squad, valen, foe.position + Vector3(0, 0, 1.1))
	game.enemies._refresh_allies(game, true)
	foe.hp = 10000
	foe.max_hp = foe.hp
	game.damage_enemy(foe, 6, Vector3.ZERO)
	move(foe, DT)
	check(foe.threat != null and foe.threat.scores.has(1), "actual hero wound adds hero threat")
	# Cross the switch margin through the companion's real attack writer.
	for _index in 4:
		squad._attack(valen, foe, game, valen.data.skills[0])
		game.combat_core.tick += 1
	game.enemies._cancel_attack(foe)
	foe.cooldown = 3.0
	move(foe, DT)
	check(foe.attack_target == valen.id, "Valen's live strikes take aggro")
	foe.mood = Game.Enemies.Mood.WARN
	foe.windup_left = 0.5
	game.damage_enemy(foe, 100, Vector3.ZERO)
	move(foe, DT)
	check(foe.threat.target == 1 and foe.attack_target == valen.id, "a new leader cannot bend a started warning")
	var old_hp: float = va.hp
	var hero_hp := game.hp
	foe.melee_attack = true
	foe.line = (valen.body.position - foe.position).normalized()
	foe.attack_hit = false
	foe.active_left = DT * 2
	game.enemies._advance_active(foe, DT, game)
	check(va.hp < old_hp and game.hp == hero_hp, "melee contact wounds Valen and leaves the hunter alone")
	var effect := {"version": 1, "ability": "threat_probe", "levels": {"1": {}}, "effects": [{
		"id": "probe", "when": "basic_hit", "target": {"kind": "event.target"},
		"do": [{"op": "threat_add", "amount": 1.0}, {"op": "taunt"}, {"op": "force_taunt", "seconds": 3.0}]
	}]}
	var effect_slot := squad.battle.grant(valen.id, effect)
	check(effect_slot != 0, "effect engine accepts all three threat operations")
	squad._attack(valen, foe, game, valen.data.skills[0])
	squad.battle.revoke(effect_slot)
	game.damage_enemy(foe, 100, Vector3.ZERO)
	move(foe, DT)
	check(foe.threat.forced == valen.id, "scene force taunt survives a larger live hero hit")
	squad.take_threat_damage(valen.id, 10000.0, foe)
	game.enemies._refresh_allies(game, true)
	foe.threat.choose(game.enemies.allied_positions, foe.position, game.enemies.now, DT, false)
	check(va.hp == 0.0 and not foe.threat.scores.has(valen.id), "fallen ally leaves the list even during forced taunt")
	game.hero.position = valen.body.position
	Input.action_press("interact")
	for _index in 130:
		squad.step(DT, game)
	Input.action_release("interact")
	check(va.hp > 0.0 and not valen.motion.is_down, "holding interact in reach revives the fallen companion")
	game.hero.position = origin
	game.combat.remove_companion("valen")
	check(game.combat.assign_companion(game, "lina", "side", 2), "Lina joins with her basic dagger")
	var lina: Squad.Member = squad.members.lina
	place(squad, lina, origin + Vector3(0, 0, 2.0))
	foe.threat = Threat.new()
	foe.threat.discovered = true
	foe.threat.add(1, 2.0)
	var other := game.enemies._spawn(game, "briar_wolf", false, origin + Vector3(3, 0, 1))
	var raider := game.enemies._spawn(game, "briar_wolf", false, origin + Vector3(14, 0, 0))
	raider.goal = &"camp"
	game.hp -= 45.0
	var wounded := game.hp
	place(squad, lina, foe.position + Vector3(0, 0, 1.40))
	game.enemies._refresh_allies(game, true)
	var old_foe_hp := foe.hp
	var old_foe_pos := foe.position
	var old_shove := foe.shoved
	squad._attack(lina, foe, game, lina.data.skills[0])
	check(foe.hp < old_foe_hp and foe.hp >= old_foe_hp - 8.0 and game.hp == wounded,
		"weak dagger attack wounds only the foe and never heals the hunter")
	check(foe.hit_weight > 0.0 and foe.hit_weight <= 0.60 and foe.position == old_foe_pos and foe.shoved == old_shove,
		"dagger hit gives a light contact pose without physical knockback")
	check(foe.threat.scores.get(lina.id, 0.0) > 2.0 and foe.threat.choose(game.enemies.allied_positions, foe.position, game.enemies.now, DT, false) == lina.id,
		"ordinary weak attack with threat multiplier can draw the foe off the hunter")
	check(other.threat == null or not other.threat.scores.has(lina.id), "dagger threat is local to the attacked foe")
	# A high-delta bite may cross the whole collider in one step. It must
	# stop at the first muzzle contact, cause one wound and enter recovery.
	place(squad, lina, origin + Vector3(0, 0, 3.0))
	foe.position = origin
	foe.goal = &"hero"
	foe.attack_target = lina.id
	foe.line = Vector3(0, 0, 1)
	foe.mood = Game.Enemies.Mood.DASH
	foe.charge_left = 4.4
	foe.attack_hit = false
	var lina_hp: float = squad.battle.actors[lina.id].hp
	game.enemies._advance_charge(foe, 0.6, game)
	var boundary: float = Game.Enemies.body_radius(foe) + squad.threat_radius(lina.id)
	check(foe.mood == Game.Enemies.Mood.REST and is_zero_approx(foe.charge_left) and absf(foe.position.distance_to(lina.body.position) - boundary) < 0.001,
		"wolf bite on Lina stops at first muzzle contact even for a large step")
	check(is_equal_approx(float(squad.battle.actors[lina.id].hp), lina_hp - float(foe.stats.melee_damage)),
		"stopped bite still applies the ordinary wound exactly once")
	var stopped := foe.position
	game.enemies._advance_recovery(foe, DT)
	check(foe.position == stopped and foe.mood == Game.Enemies.Mood.REST, "bite recovery does not continue the dash")
	# An offset victim outside the swept contact circle must not be hit.
	place(squad, lina, origin + Vector3(2.0, 0, 3.0))
	foe.position = origin
	foe.mood = Game.Enemies.Mood.DASH
	foe.charge_left = 4.4
	foe.attack_hit = false
	game.enemies._advance_charge(foe, 0.3, game)
	check(not foe.attack_hit and foe.mood == Game.Enemies.Mood.DASH and foe.position.z > origin.z,
		"missed wolf bite continues along its original line without tracking Lina")
	# The same muzzle stops outside the hunter, who has a smaller body than Lina.
	game.hero.position = origin + Vector3(0, 0, 2.0)
	foe.position = origin
	foe.attack_target = Threat.HERO
	foe.mood = Game.Enemies.Mood.DASH
	foe.charge_left = 4.4
	foe.attack_hit = false
	game.enemies._advance_charge(foe, 0.6, game)
	check(foe.mood == Game.Enemies.Mood.REST and foe.attack_hit and
		is_equal_approx(foe.position.distance_to(game.hero.position), Game.Enemies.body_radius(foe) + Game.Enemies.HERO_RADIUS),
		"wolf bite stops at the hunter and lands once even for a large step")
	game.hero.position = origin

	move(raider, DT)
	check(raider.goal == &"camp" and raider.threat == null, "unprovoked raider keeps marching on the Wardstone")
	game.damage_enemy(raider, 1, Vector3.ZERO)
	move(raider, DT)
	check(raider.goal == &"hero" and raider.threat != null, "a wounded raider joins the fight")
	var row: Dictionary = game.bosses.encounters.minibosses[0].duplicate(true)
	row.lair = false
	var boss := game.bosses._spawn(game, row, false, 0, true)
	game.enemies.provoke(boss, lina.id, 3.0)
	check(game.bosses.owns(boss), "boss remains on its phase-controlled targeting path")
	# Landing in an already-planted alpha must release the hunter without dragging the tell.
	boss.position = origin
	game.hero.position = origin
	game._clear_boss_overlap()
	check(boss.position == origin and game.hero.position.distance_to(origin) >= Game.Bosses.ALPHA_BODY_RADIUS + Game.Enemies.HERO_RADIUS,
		"alpha stays planted and the hunter lands outside its body at coincident centers")
	game.bosses.active.erase(boss)
	game.combat.remove_companion("lina")


func clear_field() -> void:
	for foe in game.pack.duplicate():
		game.enemies.forget(foe)
		game.pack.erase(foe)
		foe.free()


func charge_and_borg(origin: Vector3) -> void:
	var direction := Game.ACROSS.normalized()
	game.hero.position = origin + direction * 3.0 + Game.DOWN.normalized() * 2.0
	game.camera.position = game.field_camera_target(game.hero.position)
	var squad: Squad = game.combat.companions
	check(game.combat.assign_companion(game, "valen", "side", 2), "charge is available at bond two")
	var valen: Squad.Member = squad.members.valen
	var guard: Dictionary = squad.battle.actors[valen.id]
	var short_hit := run_charge(squad, valen, origin, direction, 3.0)
	var long_hit := run_charge(squad, valen, origin, direction, 5.0)
	var per_m := float(valen.charge.numbers.damage_per_m)
	check(short_hit > 0.0 and is_equal_approx(long_hit - short_hit, 2.0 * per_m),
		"two more metres to first contact add two metres of charge damage")
	cover_the_hunter(squad, valen, origin)

	var row: Dictionary = game.bosses.encounters.boss.duplicate(true)
	row.lair = false
	game.profile.data.borg_intro_seen = true
	var borg := game.bosses._spawn(game, row, true, 0, true)
	borg.position = origin
	borg.phase = {"unlocked_patterns": ["moonlit_charge"]}
	game.hero.position = origin + Vector3(6, 0, 0)
	place(squad, valen, origin + Vector3(0, 0, 4))
	game.bosses._choose_cast(game, borg)
	check(borg.cast.defender == 1, "Borg normally warns toward the hunter")
	var old_direction: Vector3 = borg.cast.dir
	game.bosses.force_taunt(game, borg, valen.id, 3.0)
	check(borg.cast.defender == 1 and borg.cast.dir == old_direction, "taunt preserves a started boss warning")
	check(is_equal_approx(borg.forced_until - borg.age, 1.5), "Borg receives half the ordinary forced window")
	game.bosses._clear_cast(borg)
	borg.ready_at.clear()
	game.bosses._choose_cast(game, borg)
	check(borg.cast.defender == valen.id and borg.cast.dir.dot(Vector3.BACK) > .99,
		"the next live Borg warning points at Valen")
	var valen_hp: float = guard.hp
	var hero_hp := game.hp
	game.bosses._begin_attack(borg)
	for _tick in 35:
		if borg.cast.get("stage") != "attack":
			break
		game.bosses._cast_step(DT, game, borg)
	check(guard.hp < valen_hp and game.hp == hero_hp, "Borg's aimed charge hits Valen")
	game.bosses._clear_cast(borg)
	borg.position = origin
	borg.age = borg.forced_until
	borg.ready_at.clear()
	game.bosses._choose_cast(game, borg)
	check(borg.cast.defender == 1, "the first cast after expiry aims at the hunter again")
	game.bosses._clear_cast(borg)
	borg.phase.ignore_force_taunt = true
	game.bosses.force_taunt(game, borg, valen.id, 3.0)
	borg.ready_at.clear()
	game.bosses._choose_cast(game, borg)
	check(borg.cast.defender == 1, "a phase that forbids the turn retains its own target")


func cover_the_hunter(squad: Squad, valen: Squad.Member, origin: Vector3) -> void:
	var boar := game.enemies._spawn(game, "horn_boar", false, origin + Vector3.BACK)
	boar.mood = Game.Enemies.Mood.WARN
	boar.windup_left = 0.4
	boar.lane.scale.x = 2.0
	boar.lane.show()
	boar.attack_target = valen.id
	place(squad, valen, origin)
	squad.step(DT, game)
	check(valen.retreating.is_empty(), "healthy Valen holds a boar warning aimed at him")
	var guard: Dictionary = squad.battle.actors[valen.id]
	guard.hp *= 0.20
	squad.step(DT, game)
	check(valen.retreating.has(boar.get_instance_id()), "wounded Valen leaves the same warning")
	guard.hp = guard.stats.max_hp
	boar.attack_target = 1
	squad.step(DT, game)
	check(valen.retreating.has(boar.get_instance_id()), "Valen also avoids a warning aimed past him")
	clear_field()


func run_charge(squad: Squad, valen: Squad.Member, origin: Vector3, direction: Vector3, distance: float) -> float:
	var point := origin + direction * distance
	var across := Vector3(-direction.z, 0.0, direction.x)
	var lead := game.enemies._spawn(game, "briar_wolf", false, point)
	lead.hp = 1000.0
	lead.max_hp = lead.hp
	var outsider := game.enemies._spawn(game, "briar_wolf", false, point + across * 5.0)
	var foes := [lead]
	for i in [-1, 1]:
		var flank := game.enemies._spawn(game, "briar_wolf", false, point + across * float(i) * 1.1)
		flank.goal = &"camp"
		foes.append(flank)
	squad._cancel(valen)
	valen.motion._locomote(0.0)
	valen.cooldowns.clear()
	place(squad, valen, origin)
	game.blade.focus = lead
	for _tick in 100:
		squad.step(DT, game)
		if lead.hp < 1000.0:
			break
	var damage := 1000.0 - lead.hp
	check(outsider.threat == null or outsider.threat.forced == 0, "the stomp leaves a wolf outside its radius alone")
	game.enemies.forget(outsider)
	game.pack.erase(outsider)
	outsider.free()
	game.enemies._refresh_allies(game, true)
	for foe in foes:
		check(foe.threat != null and foe.threat.forced == valen.id and foe.mood == Game.Enemies.Mood.REST,
			"stomp stops a wolf and forces its target, including marching raiders")
		if foe.threat != null:
			foe.threat.add(1, 10000.0)
			move(foe, 1.02)
			foe.cooldown = 1.0
			move(foe, DT)
			check(foe.attack_target == valen.id, "a wolf chases Valen after the stagger")
		game.enemies.forget(foe)
		game.pack.erase(foe)
		foe.free()
	game.blade.focus = null
	return damage


func place(squad: Squad, member: Squad.Member, point: Vector3) -> void:
	squad.battle.move_actor(member.id, Vector2(point.x, point.z))
	member.body.position = point


func move(foe: Game.Enemies.Foe, step: float) -> void:
	game.enemies._move(foe, step, game, game.enemies.buckets)

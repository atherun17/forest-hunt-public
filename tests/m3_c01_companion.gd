extends SceneTree

const Game := preload("res://game.gd")
const Squad := preload("res://companion_squad.gd")
const Warnings := preload("res://companion_warnings.gd")
const Scratch := preload("test_scratch.gd")
const DT := 1.0 / 60.0
const SIZE := Vector2i(1280, 720)
const FIELD := Vector2(20, -12)

var game: Game
var checks := 0
var failures := 0
var folder := ""


func _initialize() -> void:
	run.call_deferred()


func check(condition: bool, message: String) -> void:
	checks += 1
	print(("PASS " if condition else "FAIL ") + message)
	if not condition:
		failures += 1


func tick(count := 1) -> void:
	for i in count:
		game.combat_core.tick += 1
		game.combat.step_airborne(DT, game)


func run() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		folder = args[0]
		root.size = SIZE
		root.content_scale_size = SIZE
	var scratch := Scratch.create("m3-c01-companion")
	Game.launch_next_run = true
	game = preload("res://main.tscn").instantiate() as Game
	game.profile = Game.Profile.new(scratch.path_join("profile.json"))
	game.words = Game.VillageText.new("ko")
	game.rng.seed = 661
	root.add_child(game)
	await process_frame
	game.form_ui._pick_weapon("sword")
	game.set_physics_process(false)
	game.hud.focus_pause_ready = false
	await process_frame
	for foe in game.pack.duplicate():
		game.enemies.forget(foe)
		game.pack.erase(foe)
		foe.free()
	game.hero.position = Game.FieldMap.world(FIELD)
	game.heading = 0.0
	check(game.combat.companions == null, "fresh live combat starts without a recruited companion")
	check(not game.combat.assign_companion(game, "missing"), "unknown companion is rejected")
	check(game.combat.assign_companion(game, "valen"), "Valen joins the run with the authored model")
	check(game.combat.assign_companion(game, "lina", "hearth", 2), "Lina takes the Wardstone station")
	check(not game.combat.assign_companion(game, "kyle"), "only one companion per stance is allowed")
	var squad: Squad = game.combat.companions
	var valen: Squad.Member = squad.members.valen
	var lina: Squad.Member = squad.members.lina
	var station := lina.anchor
	check(squad.battle.actors[valen.id].owner_id == Squad.HERO and squad.battle.actors[valen.id].hero,
		"MB-C09 hero companion credits the owner")
	check(not squad.battle.actors[lina.id].hero, "MB-C09 summon reference retains the non-hero rule")
	check(valen.motion != null and lina.motion != null, "live mounts bind the existing authored animation controllers")
	game.hero.position += Vector3(5.0, 0.0, 0.0)
	tick(120)
	check(is_equal_approx(valen.body.position.distance_to(game.hero.position), 2.5),
		"side member follows and stops at the authored distance")
	check(lina.body.position.is_equal_approx(Warnings.world(station)),
		"station member stays by the Wardstone while the hero leaves")
	var targets := {}
	squad.add_threat_targets(targets)
	check(not targets.has(lina.id), "passive station does not attract enemies")
	await fight(squad, valen)
	await support(squad, lina)
	game._clear_combat()
	check(game.combat.companions == null and not game.combat_core.before_receive.has_connections(),
		"replacing the run's combat clears assignments and protection")
	game.free()
	Scratch.clear(scratch)
	print("M3-C01 checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)


func fight(squad: Squad, valen: Squad.Member) -> void:
	var row: Dictionary = game.bosses.encounters.minibosses[0].duplicate(true)
	row.lair = false
	var boss := game.bosses._spawn(game, row, false, 0, true)
	boss.position = valen.body.position + Vector3(0.0, 0.0, 1.6)
	boss.phase = {"unlocked_patterns": ["briar_howl"]}
	game.enemies.track(boss)
	game.blade.focus = boss
	var hp := boss.hp
	tick()
	check(valen.action.get("kind", "") == "attack", "companion begins its swing against the hero's focus")
	game.bosses._choose_cast(game, boss)
	var areas := Warnings.collect(game)
	var position := Warnings.plane(valen.body.position)
	check(not areas.is_empty() and Warnings.clearance(areas, position) < 0.0,
		"the real boss warning covers the companion before the swing lands")
	tick(30)
	check(boss.hp == hp and valen.action.is_empty(), "the telegraph cancels the swing before damage")
	tick(30)
	position = Warnings.plane(valen.body.position)
	check(Warnings.clearance(areas, position) > float(valen.data.base_stats.collider_radius_m),
		"companion exits the floor with its body clear of the edge")
	await capture("01-retreat.webp", boss.position.lerp(valen.body.position, 0.55))
	game.bosses._begin_attack(boss)
	tick(20)
	check(valen.body.position.is_equal_approx(Warnings.world(position)) and boss.hp == hp,
		"companion stays outside through the active attack")
	game.bosses._clear_cast(boss)
	tick(65)
	check(boss.hp < hp and valen.retreating.is_empty(), "companion re-engages and wounds the live boss after the floor clears")
	await capture("02-reengage.webp", boss.position.lerp(valen.body.position, 0.55))
	game.blade.focus = null
	game.bosses.active.erase(boss)
	game.pack.erase(boss)
	game.enemies.forget(boss)
	boss.free()
	game.combat.remove_companion("valen")


func support(squad: Squad, lina: Squad.Member) -> void:
	var station := lina.anchor
	game.hero.position = lina.body.position + Vector3(0.0, 0.0, 5.0)
	var raider := game.enemies._spawn(game, "briar_wolf", false, lina.body.position + Vector3(0.0, 0.0, -2.0))
	raider.raid_wave = 1
	game.enemies._prepare_attack(raider, Vector3.BACK, 3.0, game, false)
	game.step_simulation(DT)
	check(lina.body.position.is_equal_approx(Warnings.world(station)), "station holds on the live raid step")
	await capture("03-wardstone.webp", game.hero.position.lerp(lina.body.position, 0.4))
	game.enemies.forget(raider)
	game.pack.erase(raider)
	raider.free()
	check(game.combat.assign_companion(game, "lina", "side", 2), "stance can change without duplicating Lina")
	game.hp = game.max_hp - 35.0
	var hurt := game.hp
	tick(35)
	check(game.hp == hurt and lina.data.skills.size() == 1 and lina.cooldowns.is_empty(),
		"Lina has only a weak ordinary attack and no conditional heal")
	var la: Dictionary = squad.battle.actors[lina.id]
	check(la.stats.attack_base == 4.0 and la.stats.attack_interval == 1.6, "authored dagger damage and interval reach the live actor")
	var start := lina.body.position
	var foe := game.enemies._spawn(game, "briar_wolf", false, start + Vector3(0, 0, 5.0))
	var foe_hp := foe.hp
	tick(110)
	check(foe.hp < foe_hp and foe.hp >= foe_hp - 12.0, "Lina pursues and deals weak damage without hero focus")
	var min_gap := float(lina.data.base_stats.collider_radius_m) + float(foe.radius) + squad.contact_padding(lina.id)
	check(lina.body.position.distance_to(foe.position) >= min_gap - 0.01, "melee contact maintains body clearance")
	# Hunter deliberately walks into the companion. She yields, not the player.
	game.hero.position = lina.body.position
	var hero_at := game.hero.position
	tick()
	check(game.hero.position == hero_at and lina.body.position.distance_to(hero_at) >= 0.38 + 0.36 + 0.16 - 0.01,
		"Lina yields to the hunter instead of blocking or overlapping")
	# Deliberately introduce an overlapping foe; the next step separates it.
	foe.position = lina.body.position
	game.enemies.track(foe)
	tick()
	check(lina.body.position.distance_to(foe.position) >= min_gap - 0.01,
		"companion corrects enemy overlap even during its attack")
	start = lina.body.position
	var before_hp: float = la.hp
	squad.take_threat_damage(lina.id, 10.0, foe)
	tick(12)
	check(la.hp < before_hp and lina.body.position.distance_to(start) > 0.5, "actual hit makes Lina recoil")
	squad.take_threat_damage(lina.id, 1000.0, foe)
	tick(20)
	check(la.hp == 0.0 and lina.motion.is_down, "Lina falls without damaging the hero")
	game.hero.position = lina.body.position
	Input.action_press("interact")
	tick(125)
	Input.action_release("interact")
	check(la.hp > 0.0 and not lina.motion.is_down and game.hp == hurt, "two-second revive brings her back without penalty")
	game.enemies.forget(foe)
	game.pack.erase(foe)
	foe.free()
	game.combat.remove_companion("lina")
	check(game.combat.assign_companion(game, "valen", "side", 3), "bond-three guard is available")
	var valen: Squad.Member = squad.members.valen
	game.hp = game.max_hp
	tick(35)
	check(valen.guard_left == 0.0, "protection stays ready without a control effect or imminent strike")
	var boss_row: Dictionary = game.bosses.encounters.minibosses[0].duplicate(true)
	boss_row.lair = false
	var boss := game.bosses._spawn(game, boss_row, false, 0, true)
	boss.position = game.hero.position + Vector3(4.0, 0.0, 0.0)
	boss.phase = {"unlocked_patterns": ["briar_lunge"]}
	game.bosses._choose_cast(game, boss)
	if boss.cast.is_empty():
		check(false, "the live boss enters its charge warning")
		return
	boss.cast.time = float(boss.cast.row.telegraph_sec) - 0.37
	tick(20)
	check(valen.guard_left > 0.0, "the guard starts when the hero is in an imminent charge lane")
	game.invulnerable = 0.0
	var before := game.hp
	game.take_damage(10.0)
	var guarded := before - game.hp
	valen.guard_left = 0.0
	game.hp = before
	game.invulnerable = 0.0
	game.take_damage(10.0)
	check(guarded > 0.0 and guarded < before - game.hp, "live incoming damage is reduced during the guard")
	game.bosses._clear_cast(boss)
	valen.cooldowns.clear()
	game.apply_slow(0.60, 2.0)
	tick(30)
	check(valen.guard_left > 0.0, "the guard also activates when an existing control effect slows the hero")


func capture(name: String, focus: Vector3) -> void:
	if folder.is_empty():
		return
	game.camera.position = game.field_camera_target(focus)
	game.forest.stream_at(game.hero.position)
	game.sync_hud()
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := folder.path_join(name)
	var saved := image.get_size() == SIZE and image.save_webp(path, true, 0.82) == OK
	check(saved and FileAccess.get_size(path) <= 400 * 1024, "1280x720 capture saved under 400 KiB: " + name)

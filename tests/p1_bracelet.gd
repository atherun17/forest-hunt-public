extends SceneTree

const Game := preload("res://game.gd")
const Scratch := preload("test_scratch.gd")
const STEP := 1.0 / 60.0
const FOE_HP := 1000.0
var scratch: String
var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func fresh_game() -> Game:
	var game := Game.new()
	game.profile = Game.Profile.new(scratch + "save.json")
	game.audio.playback_enabled = false
	Game.launch_next_run = true
	root.add_child(game)
	game.set_physics_process(false)
	game.rng.seed = 42
	game.defaults.crit_chance = 0.0
	for foe in game.pack.duplicate():
		game.enemies.forget(foe)
		foe.queue_free()
	game.pack.clear()
	return game


func spawn(game: Game, at: Vector3) -> Node3D:
	var foe := game.enemies.spawn_timed_wave_foe(game, "horn_boar", 0)
	move_foe(game, foe, at)
	foe.hp = FOE_HP
	return foe


func move_foe(game: Game, foe: Node3D, at: Vector3) -> void:
	foe.position = at
	game.enemies.track(foe)


func view(game: Game, center: Vector3, width := 12.2) -> void:
	game.camera.keep_aspect = Camera3D.KEEP_WIDTH
	game.camera.size = width
	game.camera.position = center + Game.FIELD_FOCUS_HEIGHT + Game.FIELD_CAMERA_OFFSET
	game.camera.look_at(center + Game.FIELD_FOCUS_HEIGHT)


func tick(game: Game, count := 1) -> void:
	for i in count:
		game.waves.real_time += STEP
		game.combat.step(STEP, game)


func starter() -> void:
	var game := fresh_game()
	var origin := game.hero.position
	view(game, origin)
	var data := game.combat.starting_bracelet
	var advance := STEP * TAU * float(data.orbit_speed_rps)
	game.combat.bracelet_angle = -advance
	game.modifiers.area_multiplier_add = 2.0
	game.modifiers.extra_projectiles = 4
	var near := spawn(game, origin + Vector3.BACK * 2.49)
	var far := spawn(game, origin + Vector3.BACK * 2.51)
	var hidden := spawn(game, origin + Vector3.FORWARD * 2.49)
	view(game, near.position, 1.5)
	check(game.enemies.ranged_eligible(game, near, 2.5) and not game.enemies.ranged_eligible(game, hidden, 2.5), "visible and offscreen starter targets are both inside the starting radius")
	check(game.levels.is_empty() and not Input.is_action_pressed("attack"), "fresh run owns no weapon card and needs no attack input")
	tick(game)
	var blade := game.combat.bracelet_blade
	check(data.radius_m == 2.5 and is_equal_approx(blade.scale.x, 2.5) and is_equal_approx(blade.scale.z, 2.5), "blade's 2.5 m orbit comes from data and ignores area buffs")
	check(not game.combat.bracelet_blade.recent_hits.is_empty() and near.hp < FOE_HP and far.hp == FOE_HP, "automatic blade damages inside 2.5 m but never beyond it")
	var first_hp: float = near.hp
	tick(game)
	check(near.hp == first_hp, "starter does not hit twice on consecutive frames")
	game.combat.bracelet_angle = PI - advance
	tick(game)
	check(hidden.hp == FOE_HP, "starter misses an overlapping offscreen target")
	view(game, origin)
	game.combat.bracelet_angle = PI - advance
	tick(game)
	check(hidden.hp < FOE_HP, "same orbit contact hits after the target is visible")
	check(game.combat.bracelet_blade == blade and game.combat.runes.is_empty() and game.combat.daggers.is_empty() and game.combat.cuts.is_empty(), "one innate orbiting blade survives extra-projectile buffs and no card weapons fire")
	game.free()


func offered_ids(options: Array) -> Array:
	return options.map(func(card: Dictionary) -> String: return card.id)


func card_rules() -> void:
	var game := fresh_game()
	var seen := {}
	var valid_draws := true
	for i in 256:
		var options := game.make_choices()
		var ids := offered_ids(options)
		valid_draws = valid_draws and ids.size() == 3 and ids[0] != ids[1] and ids[0] != ids[2] and ids[1] != ids[2]
		for card in options:
			valid_draws = valid_draws and card.level == 1
			seen[card.id] = true
	check(valid_draws and seen.size() == game.weapons.size() + game.passives.size(), "default unlock hook offers all weapons and passives as distinct rank-one draws")
	var passive: String = game.passives.keys()[0]
	game.card_unlocked = func(id: String) -> bool: return id in ["dagger", passive]
	game.xp = game.xp_needed()
	game.check_level()
	check(game.mode == Game.Mode.CHOOSING and paused and game.hud.screens.options.size() == 3, "XP presents and pauses on the real three-card UI")
	check(offered_ids(game.choices).slice(0, 2).all(func(id): return id in ["dagger", passive])
		and game.choices[2].get("special", false), "one injected filter covers the ordinary cards and leaves the special slot")
	var free_before := game.free_rerolls
	game.reroll()
	check(game.free_rerolls == free_before - 1 and game.spent_gold == 0 and not game.levels.has("dagger"), "free reroll consumes a draw without acquiring a skill")
	game.free_rerolls = 0
	game.earn_gold(1000)
	var cost := game.reroll_cost()
	game.reroll()
	check(game.profile.data.gold == 1000 - cost and game.spent_gold == cost and game.paid_rerolls == 1 and offered_ids(game.choices).has("dagger"), "paid reroll charges the existing price and keeps the same unlock filter")
	var dagger_index := offered_ids(game.choices).find("dagger")
	if dagger_index >= 0:
		game.choose_upgrade(dagger_index)
	check(game.levels.get("dagger", 0) == 1 and game.mode == Game.Mode.PLAYING and not paused, "choosing the offered new weapon grants rank one and resumes the run")
	var target := spawn(game, game.hero.position + Vector3.BACK * 5.0)
	view(game, game.hero.position)
	tick(game, 90)
	check(target.hp < FOE_HP, "dagger actually fires after obtaining its card")

	game.card_unlocked = Callable()
	game.specials.acquire("rush_cut")
	game.specials.acquire("whirlwind")
	game.levels = {"dagger": 4, "slash": 5, "orb": 5, "thorn_whip": 5}
	for id in game.passives.keys().slice(0, int(game.defaults.max_passive_slots)):
		game.levels[id] = game.passives[id].levels.size()
	var options := game.make_choices()
	check(options.size() == 3 and options[0].id == "dagger" and options[0].level == 5
		and game.rules.supplies.has(options[1].id) and game.rules.supplies.has(options[2].id)
		and options[1].id != options[2].id, "full slots keep only the owned upgrade below max and fill with distinct supplies")
	game.levels.dagger = 5
	check(offered_ids(game.make_choices()).all(func(id): return game.rules.supplies.has(id)), "max-ranked dagger leaves the pool")
	game.card_unlocked = func(_id: String) -> bool: return false
	game.levels.clear()
	check(offered_ids(game.make_choices()).all(func(id): return game.rules.supplies.has(id)), "locking all skills and passives preserves supply fallback")
	game.xp = game.xp_needed()
	game.check_level()
	var pulse_index := offered_ids(game.choices).find("pulse")
	var origin := game.hero.position
	var pulse_target := spawn(game, origin + Vector3.BACK * 3.0)
	var pulse_hidden := spawn(game, origin + Vector3.FORWARD * 3.0)
	view(game, pulse_target.position, 2.0)
	check(pulse_index >= 0 and game.enemies.ranged_eligible(game, pulse_target, 5.0)
		and not game.enemies.ranged_eligible(game, pulse_hidden, 5.0), "fallback pulse is offered with one nearby foe on screen and another offscreen")
	game.choose_upgrade(pulse_index)
	check(pulse_target.hp < FOE_HP and pulse_hidden.hp == FOE_HP and game.levels.is_empty(), "instant fallback pulse hits only visible enemies and occupies no slot")
	game.level = game.rules.xp_curve.size()
	game.xp = 10000
	game.check_level()
	check(game.xp == 0 and game.mode == Game.Mode.PLAYING and game.level == game.rules.xp_curve.size(), "max player level never opens another card menu")
	paused = false
	game.free()


func melee_cards() -> void:
	for id in ["slash", "orb", "thorn_whip"]:
		var game := fresh_game()
		game.levels[id] = 5
		game.modifiers.area_multiplier_add = 4.0
		var origin := game.hero.position
		game.heading = 0.0
		view(game, origin)
		var axis := Vector3.BACK if id == "slash" else Vector3.FORWARD
		var inside := spawn(game, origin + axis * 9.9)
		var outside := spawn(game, origin + axis * 10.1)
		view(game, origin + game.camera.global_basis.x * 35.0)
		tick(game, 60)
		check(inside.hp == FOE_HP, id + " cannot hit an offscreen enemy with amplified area")
		view(game, inside.position)
		check(game.enemies.ranged_eligible(game, inside, INF) and game.camera.is_position_in_frustum(outside.global_position + Vector3.UP * 0.5), id + " cap is measured with both targets on screen")
		tick(game, 300)
		check(inside.hp < FOE_HP and outside.hp == FOE_HP, id + " amplified area hits inside but never beyond 10 m")
		game.free()


func lightning_splash() -> void:
	var game := fresh_game()
	game.levels.ancient_lightning = 1
	game.modifiers.area_multiplier_add = 3.0
	var origin := game.hero.position
	view(game, origin)
	var right := game.camera.global_basis.x
	var primary := spawn(game, origin + right * 7.0)
	var hidden := spawn(game, origin + right * 5.0)
	var far := spawn(game, origin + right * 10.2)
	view(game, primary.position, 1.0)
	tick(game)
	check(game.combat.magic.strikes.size() == 1, "lightning arms with a visible primary")
	view(game, primary.position + right * 0.9, 5.4)
	check(not game.camera.is_position_in_frustum(hidden.global_position + Vector3.UP * 0.5)
		and game.camera.is_position_in_frustum(far.global_position + Vector3.UP * 0.5), "amplified splash includes an offscreen enemy and a visible enemy beyond 10 m")
	tick(game, 30)
	check(primary.hp < FOE_HP and hidden.hp == FOE_HP and far.hp == FOE_HP, "lightning applies both checks to every delayed splash victim")
	game.free()


func flame_chain() -> void:
	var game := fresh_game()
	game.levels.sylph_flame = 1
	var origin := game.hero.position
	view(game, origin, 7.0)
	var right := game.camera.global_basis.x
	var first := spawn(game, origin + right * 2.0)
	tick(game)
	check(game.combat.magic.wisps.size() == 1, "flame casts toward a visible enemy")
	for i in 20:
		if first.hp < FOE_HP:
			break
		tick(game)
	check(first.hp < FOE_HP and game.combat.magic.wisps.size() == 1, "rank-one flame survives its first impact")
	if not game.combat.magic.wisps.is_empty():
		var next := spawn(game, origin + right * 3.1)
		var hidden := spawn(game, origin + right * 3.7)
		check(game.enemies.ranged_eligible(game, next, 8.5) and not game.enemies.ranged_eligible(game, hidden, 8.5), "next target is visible while the enemy beside it is offscreen")
		tick(game)
		check(not game.combat.magic.wisps.is_empty() and game.combat.magic.wisps[0].target_id == next.get_instance_id(), "piercing flame retargets to the visible enemy")
		tick(game, 35)
		check(next.hp < FOE_HP and hidden.hp == FOE_HP, "piercing flame's second explosion leaves offscreen splash targets unharmed")
	game.free()


func delayed_bleed() -> void:
	var game := fresh_game()
	game.levels.thorn_whip = 1
	game.heading = 0.0
	var origin := game.hero.position
	view(game, origin)
	var foe := spawn(game, origin + Vector3.FORWARD * 3.0)
	tick(game)
	check(foe.hp < FOE_HP and game.combat.magic.bleeds.has(foe.get_instance_id()), "visible whip contact applies a bleed")
	var before: float = foe.hp
	view(game, origin + game.camera.global_basis.x * 40.0)
	tick(game, 35)
	check(foe.hp == before, "bleed damage is skipped while the host is offscreen")
	view(game, origin)
	tick(game, 30)
	check(foe.hp < before and is_equal_approx(before - foe.hp, 2.0), "one ordinary bleed tick resumes on reentry without banking offscreen damage")
	before = foe.hp
	move_foe(game, foe, origin + Vector3.FORWARD * 10.1)
	view(game, foe.position)
	tick(game, 30)
	check(foe.hp == before, "a visible bleed host beyond 10 m does not take a tick")
	game.free()


func run() -> void:
	scratch = Scratch.create("p1-bracelet")
	starter()
	card_rules()
	melee_cards()
	lightning_splash()
	flame_chain()
	delayed_bleed()
	Scratch.clear(scratch)
	print("p1_bracelet checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))

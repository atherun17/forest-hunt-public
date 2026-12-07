extends SceneTree

const Runner := preload("res://mb/effect_runner.gd")
const SELF := {"kind": "self"}
var checks := 0
var failures := 0


func _initialize() -> void:
	_summon()
	_illusion()
	_transform()
	_reincarnation()
	_hero_revive()
	print("MB-C06 lifecycle: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func world() -> Runner:
	var battle := Runner.new()
	battle.add_actor(1, {"team": 1, "hero": true, "attack_type": "Normal", "position": Vector2.ZERO,
		"hp": 10000.0, "mana": 1000.0, "stats": {"max_hp": 10000, "max_mana": 1000, "attack_base": 100,
			"attack_interval": 1.5, "move_speed": 280}})
	battle.add_actor(2, {"team": 2, "armor_type": "Large", "position": Vector2(300, 0),
		"hp": 500000.0, "mana": 0.0, "xp": 80, "stats": {"max_hp": 500000, "attack_base": 1}})
	return battle


func advance(battle: Runner, ticks: int) -> void:
	for _i in ticks:
		battle.core.tick += 1
		battle.update()


func grant(battle: Runner, owner: int, ability: String, op: Dictionary, cast: Dictionary = {},
		target: Dictionary = SELF, when := "cast_success", levels := {"1": {}}, rank := 1) -> int:
	var definition := {"version": 1, "ability": ability, "levels": levels,
		"effects": [{"when": when, "id": "apply", "target": target, "do": [op]}]}
	if when == "cast_success":
		definition.cast = cast
	return battle.grant(owner, definition, rank)


func spell(battle: Runner, source: int, target: int, amount: float) -> Dictionary:
	return battle.strike({"source_id": source, "target_id": target, "amount": amount,
		"damage_type": "magic", "attack_type": "Spells"})


func _summon() -> void:
	var battle := world()
	# A0AL/AOsf rank 1: one n00C for 30 s. Follow distance, cap and base XP are fixture inputs.
	var op := {"op": "summon", "unit_id": "n00C", "seconds": 30, "count": 1, "cap": 1,
		"follow_distance": 64, "armor_type": "Large",
		"unit": {"max_hp": 3000, "max_mana": 5000, "armor": 5, "move_speed": 300, "xp": 100}}
	var cast := {"cost": 500, "cooldown": 90}
	var origin := Vector2(150, 0)
	battle.move_actor(1, origin)
	var summon := grant(battle, 1, "A0AL", op, cast)
	check(battle.cast(summon) and battle.lifecycle.temporary.size() == 1, "A0AL creates one summon without a point target")
	if battle.lifecycle.temporary.is_empty():
		return
	var pet: int = battle.lifecycle.temporary.keys()[0]
	check(battle.actors[pet].unit_id == "n00C" and battle.actors[pet].hp == 3000
		and battle.actors[pet].position == origin, "A0AL creates n00C at the caster's position")
	var duplicate := grant(battle, 1, "A0AL", op, cast)
	check(battle.cast(duplicate) and battle.lifecycle.temporary.size() == 1, "cap spans repeated grants")
	check(not battle.cast(summon) and battle.actors[1].mana == 0, "summon uses original mana and cooldown")
	battle.move_actor(1, Vector2(500, 0))
	advance(battle, 120)
	check(battle.actors[pet].position.is_equal_approx(Vector2(436, 0)), "summon follows and stops within its set distance")
	var credited := spell(battle, pet, 2, 1000000)
	check(credited.get("kill_credit_id") == 1 and credited.get("kill_xp") == 80.0, "summon kills credit its owner")
	advance(battle, 1679)
	check(battle.actors.has(pet), "summon is present one tick before expiration")
	advance(battle, 1)
	check(not battle.actors.has(pet) and not battle.lifecycle.temporary.has(pet), "summon expires at 30 seconds")
	battle.actors[1].mana = 1000
	battle.core.tick = 5400
	check(battle.cast(summon), "summon is available at the end of cooldown")
	if battle.lifecycle.temporary.is_empty():
		return
	pet = battle.lifecycle.temporary.keys()[0]
	battle.add_actor(3, {"team": 2, "hp": 1000.0, "mana": 0.0, "position": Vector2.RIGHT})
	var reward := spell(battle, 3, pet, 100000)
	check(reward.get("kill_xp") == 50.0, "SummonedKillFactor is 0.5")
	check(not spell(battle, 3, pet, 100000).has("kill_xp"), "a corpse pays XP once")
	advance(battle, 1)
	check(not battle.actors.has(pet), "dead summon leaves the grid on update")


func _illusion() -> void:
	var battle := world()
	battle.actors[1].item_stats = {"attack_base": 20, "armor": 5, "move_speed": 30, "attack_interval": -0.25,
		"max_hp": 500, "max_mana": 100}
	# A000/AOcr rank 4 and ACes/AEev rank 1.
	grant(battle, 1, "A000", {"op": "critical", "chance_pct": 10, "multiplier": 14},
		{}, {"kind": "event.target"}, "before_basic_damage", {"4": {}}, 4)
	grant(battle, 1, "ACes", {"op": "evasion", "chance_pct": 30},
		{}, SELF, "before_basic_receive")
	grant(battle, 1, "test/no_inherit", {"op": "damage", "amount": 1000}, {}, {"kind": "event.target"}, "basic_hit")
	# A075/AOmi rank 1: three images, 7 s, deal 0.5x, receive 1.5x.
	var slot := grant(battle, 1, "A075", {"op": "illusion", "seconds": 7, "count": 3, "dealt": 0.5, "taken": 1.5},
		{"cost": 50, "cooldown": 20, "windup": 0.5})
	check(battle.cast(slot) and battle.lifecycle.temporary.is_empty(), "A075 begins its 0.5 s windup")
	advance(battle, 30)
	check(battle.lifecycle.temporary.size() == 3, "A075 creates three images")
	if battle.lifecycle.temporary.is_empty():
		return
	var image: int = battle.lifecycle.temporary.keys()[0]
	var stats: Dictionary = battle.actor_view(image).stats
	check(stats.attack_base == 120.0 and stats.armor == 5.0 and stats.move_speed == 310.0
		and stats.attack_interval == 1.25, "image inherits original equipment attack, speed and defense bonuses")
	check(stats.max_hp == 10000 and stats.max_mana == 1000, "images provisionally use base max resources")
	check(is_equal_approx(spell(battle, 2, image, 100).actual, 150), "A075 takes 1.5x spell damage")
	var hp: float = battle.actors[image].hp
	var mana: float = battle.actors[image].mana
	var selector := {"kind": "event.target", "team": "ally"}
	var aim := {"target": selector}
	battle.cast(grant(battle, 1, "test/image_heal", {"op": "heal", "amount": 100}, aim, selector), image)
	battle.cast(grant(battle, 1, "test/image_mana", {"op": "resource", "amount": 100}, aim, selector), image)
	check(battle.actors[image].hp == hp + 100 and battle.actors[image].mana == minf(1000, mana + 100),
		"original constants allow images to restore life and mana")
	var crits := 0
	var evades := 0
	var damage_ok := true
	for _i in 96:
		var before: float = battle.actors[2].hp
		var attack := battle.basic_attack(image, 2)
		crits += int(attack.critical)
		var expected := 840.0 if attack.critical else 60.0
		damage_ok = damage_ok and is_equal_approx(before - battle.actors[2].hp, expected)
		var defense := battle.basic_attack(2, image)
		evades += int(defense.reason == "evaded")
	check(damage_ok and crits > 0 and crits < 96, "image inherits A000 and deals half damage without copying on-hit damage")
	check(evades > 0 and evades < 96, "image inherits ACes evasion")
	check(spell(battle, 2, image, 100000).get("kill_xp") == 0, "images do not award XP")
	advance(battle, 419)
	check(battle.lifecycle.temporary.size() == 2, "other images persist until seven seconds")
	advance(battle, 1)
	check(battle.lifecycle.temporary.is_empty(), "A075 images expire seven seconds after creation")


func _transform() -> void:
	var battle := world()
	battle.actors[1].hp = 9500
	battle.actors[1].item_stats = {"attack_base": 25, "armor": 3, "max_hp": 500}
	# A0JS/AHav rank 1: 20 s, +30 armor, +30000 max HP, +2000 attack.
	var avatar := {"op": "transform", "seconds": 20, "form_id": "AHav",
		"stats_add": {"armor": 30, "max_hp": 30000, "attack_base": 2000}}
	var slot := battle.grant(1, {"version": 1, "ability": "A0JS", "levels": {"1": {}},
		"cast": {"cost": 150, "cooldown": 90}, "effects": [{"id": "avatar", "when": "cast_success",
			"target": SELF, "do": [avatar, {"op": "magic_immune", "group": "AHav", "seconds": 20}]}]}, 1)
	check(battle.cast(slot), "A0JS starts Avatar")
	var actor := battle.actor_view(1)
	check(actor.form_id == "AHav" and actor.stats.armor == 33.0 and actor.stats.max_hp == 40500.0
		and actor.hp == 39500.0, "Avatar applies form stats and keeps equipment bonuses and HP deficit")
	check(is_equal_approx(battle.basic_attack(1, 2).actual, 2125.0), "basic attack reads transformed attack damage")
	check(spell(battle, 2, 1, 100).actual == 0.0, "AHav grants magic immunity while transformed")
	advance(battle, 1200)
	actor = battle.actor_view(1)
	check(not actor.has("form_id") and actor.stats.armor == 3.0 and actor.hp == 9500.0,
		"Avatar expires after 20 seconds and restores base stats")
	check(not battle.has_status(1, "magic_immune"), "Avatar's magic immunity expires with the form")
	var swap := {"op": "transform", "seconds": 1, "attack_type": "Chaos", "stats_set": {"attack_base": 200}}
	battle.actors[2].armor_type = "Fort"
	check(battle.cast(grant(battle, 1, "test/attack_swap", swap))
		and battle.actor_view(1).attack_type == "Chaos"
		and is_equal_approx(battle.basic_attack(1, 2).actual, 247.5), "a replacement form swaps attack type and retains gear")
	advance(battle, 60)
	check(battle.actor_view(1).attack_type == "Normal" and is_equal_approx(battle.basic_attack(1, 2).actual, 87.5),
		"expiry restores the native attack type")


func _grant_hero_revive(battle: Runner, hero: int, seconds := 30) -> void:
	grant(battle, hero, "HeroRevive", {"op": "resurrect", "seconds": seconds, "hp_fraction": 1, "mana_fraction": 1,
		"position": [-7872, 192], "reward_item": "I062"}, {}, SELF, "death")


func _grant_instant_revive(battle: Runner) -> int:
	var corpse := {"kind": "event.target", "team": "ally", "dead_only": true}
	battle.add_actor(3, {"team": 1, "position": Vector2.ZERO, "hp": 100.0, "mana": 0.0})
	return grant(battle, 3, "test/cast_revive", {"op": "resurrect", "hp_fraction": 1, "mana_fraction": 1},
		{"target": corpse}, corpse)


func _reincarnation() -> void:
	var battle := world()
	var death_point := Vector2(-80, 10)
	battle.move_actor(1, death_point)
	battle.actors[1].xp = 80
	_grant_hero_revive(battle, 1)
	grant(battle, 2, "test/kill_notice", {"op": "resource", "amount": 0}, {}, SELF, "kill")
	var notices: Array[String] = []
	battle.executed.connect(func(kind: String, _owner: int, _target: int, _effect: String) -> void:
		if kind in ["kill", "death"]:
			notices.append(kind))
	# I00Q/AIrc: 2 s delay, 99999 HP/mana restore, 60 s cooldown, one use.
	var slot := grant(battle, 1, "I00Q", {"op": "reincarnate", "seconds": 2, "hp": 99999,
		"mana": 99999, "cooldown": 60, "consume": true}, {}, SELF, "before_death")
	var revive := _grant_instant_revive(battle)
	check(not battle.cast(revive, 1), "resurrection will not target a living unit")
	battle.actors[1].mana = 0
	var lethal := spell(battle, 2, 1, 100000)
	check(lethal.get("reincarnating", false) and battle.actors[1].hp == 0 and not battle.grants.has(slot),
		"AIrc consumes one charge on lethal damage")
	check(not lethal.has("kill_xp") and not lethal.has("kill_credit_id") and notices.is_empty(),
		"reincarnation emits neither kill nor death and pays no XP or kill credit")
	check(not battle.lifecycle.resurrections.has(1), "HeroRevive does not run on reincarnation")
	check(not battle.cast(revive, 1), "resurrection does not duplicate scheduled reincarnation")
	advance(battle, 119)
	check(battle.actors[1].hp == 0, "reincarnation leaves the actor dead just before two seconds")
	advance(battle, 1)
	check(battle.actors[1].hp == 10000 and battle.actors[1].mana == 1000
		and battle.actors[1].position == death_point, "AIrc restores capped HP and mana at the death location")
	battle.actors[1].mana = 0
	lethal = spell(battle, 2, 1, 100000)
	check(lethal.get("kill_xp") == 80 and lethal.get("kill_credit_id") == 2 and notices == ["kill", "death"]
		and not battle.lifecycle.rebirths.has(1) and battle.lifecycle.resurrections.has(1),
		"death after consuming AIrc emits kill and death and schedules HeroRevive normally")


func _hero_revive() -> void:
	var battle := world()
	var death_point := Vector2(-80, 10)
	battle.move_actor(1, death_point)
	_grant_hero_revive(battle, 1)
	var revive := _grant_instant_revive(battle)
	var rewards: Array[Array] = []
	battle.revival_reward.connect(func(actor: int, item: String) -> void: rewards.append([actor, item]))
	battle.actors[1].mana = 0
	spell(battle, 2, 1, 100000)
	advance(battle, 1799)
	check(battle.actors[1].hp == 0 and battle.actors[1].position == death_point and rewards.is_empty(),
		"HeroRevive waits for all 30 seconds before moving the hero or granting I062")
	advance(battle, 1)
	check(battle.actors[1].hp == 10000 and battle.actors[1].mana == 1000
		and battle.actors[1].position == Vector2(-7872, 192) and rewards == [[1, "I062"]],
		"HeroRevive restores full resources at the original location and grants one I062")
	battle.move_actor(1, death_point)
	spell(battle, 2, 1, 100000)
	advance(battle, 60)
	check(battle.cast(revive, 1) and battle.actors[1].hp == 10000 and not battle.lifecycle.resurrections.has(1),
		"an early allied resurrection cancels the regular revival")
	advance(battle, 1800)
	check(battle.actors[1].position == death_point and rewards == [[1, "I062"]],
		"a canceled timer does not teleport or grant I062")
	spell(battle, 2, 3, 100000)
	check(not battle.lifecycle.resurrections.has(3), "actors without the HeroRevive rule do not schedule a timer")

	for seconds: int in [150, 120, 90, 60]:
		var progression := world()
		_grant_hero_revive(progression, 1, seconds)
		spell(progression, 2, 1, 100000)
		advance(progression, seconds * Runner.HZ - 1)
		check(progression.actors[1].hp == 0, "HeroRevive waits %d progression seconds" % seconds)
		advance(progression, 1)
		check(progression.actors[1].position == Vector2(-7872, 192) and progression.actors[1].hp == 10000,
			"HeroRevive fires at the %d-second deadline" % seconds)

extends RefCounted

const Progress := preload("res://mb/progression.gd")
const Runner := preload("res://mb/effect_runner.gd")
const ActionSpec := preload("res://mb/action_spec.gd")
const LoadoutDraft := preload("res://mb/loadout_draft.gd")
const Slice := preload("res://mb/mb_c17_loadout.gd")
const TitleBuild := preload("res://title_build.gd")
const EnemyRoster := preload("res://mb/enemy_roster.gd")
const ECONOMY := preload("res://data/economy.json")
const CutStreak := preload("res://art/combat_library/cut_streak.gd")
const Painted := preload("res://art/combat_library/painted_vfx.gd")
const HuntMark := preload("res://art/combat_library/hunt_mark.gd")
const HERO := 1
const COUNTER_BLINK_RANGE := 6.0
const COUNTER_CLEARANCE := 0.16
const MAX_MANA := 100.0
const MANA_PER_SECOND := 4.0

var game
var progression := Progress.new()
var runner: Runner
var live_targets: Dictionary = {}
var auto_spend := false
var tick_remainder := 0.0
var action_compiler: ActionSpec
var action_catalog: Dictionary
var action_rejection := ""
var action_data_error := ""
var action_visuals: Dictionary = {}
var hunt_mark_visuals: Dictionary[int, HuntMark] = {}
var dodge_cast := {}
var equipped_slice_artifacts: Array[String] = []
var slice_inventory: Array = []
var slice_discoveries: Array = []
var slice_ranks: Dictionary = {}
var slice_grants: Dictionary = {}
var ward_shard: Dictionary = {}
var next_counter := 0
var slice_hp_bonus := 0.0
var slice_hp_regen := 0.0
var pending_offers: Array = []
var selected_camps: Array = []
var queued_picks := 0
var camp_offers: Array = []
var last_reroll_day := 0
var offer_kind := ""
var shop_day := 0
var shop: Dictionary = {}
var blueprint_stock: Array = []


func _init(owner) -> void:
	game = owner


func start(saved: Dictionary, legacy_level: int, legacy_xp: int, starter_weapon: String) -> void:
	auto_spend = game.profile.data.get("auto_skill_points", false) == true
	progression = Progress.new()
	progression.restore(saved if not saved.is_empty() else {"level": legacy_level, "xp": legacy_xp})
	for stamp in hunt_mark_visuals.values():
		if is_instance_valid(stamp):
			stamp.queue_free()
	hunt_mark_visuals.clear()
	live_targets.clear()
	tick_remainder = 0.0
	dodge_cast.clear()
	runner = Runner.new()
	game.audio.av.bind_blade()
	runner.spatial.launched.connect(_spatial_launch)
	runner.spatial.impacted.connect(_spatial_impact)
	runner.core.seed_value = game.rng.seed
	runner.cell_size = 4.0
	runner.wound_adapter = _wound
	runner.threat_adapter = _apply_threat_effect
	runner.core.before_hit.connect(_prepare_action_hit)
	runner.core.before_hit.connect(_forward_before_hit)
	runner.core.before_receive.connect(_forward_before_receive)
	runner.core.after_damage.connect(_present_action_hit)
	runner.actions.started.connect(_animate_compiled)
	runner.actions.released.connect(_present_compiled_release)
	runner.actions.socket_position = _socket_position
	runner.motion_filter = _fit_action_movement
	runner.actions.safety_failed.connect(func(root: int, limit: String) -> void:
		push_warning("ActionSpec safety limit: root=%d limit=%s" % [root, limit]))
	runner.hero_level_changed.connect(_raise_level)
	runner.rooted.connect(_present_root)
	if DisplayServer.get_name() != "headless":
		runner.hunt_mark_added.connect(_present_hunt_mark)
		runner.hunt_mark_consumed.connect(_consume_hunt_mark)
	runner.add_actor(HERO, {"team": 1, "hero": true, "level": progression.level,
		"base_level": progression.level, "position": plane(game.hero.position),
		"hp": game.hp, "mana": clampf(float(saved.get("mana", MAX_MANA)), 0.0, MAX_MANA),
		"stats": {"max_hp": game.max_hp, "max_mana": MAX_MANA}})
	_clear_action_visuals()
	runner.spatial.action_delivery_moved.connect(_move_action_visual)
	runner.spatial.action_delivery_ended.connect(_end_action_visual)
	action_rejection = ""
	action_data_error = ""
	action_catalog = Slice.catalog(ActionSpec.trial_profile().trial_catalog)
	action_compiler = ActionSpec.new(action_catalog)
	slice_grants.clear()
	ward_shard = {}
	next_counter = 0
	slice_hp_bonus = 0.0
	slice_hp_regen = 0.0
	game.rebuild_modifiers(false)
	slice_inventory = saved.get("slice_inventory", []) if saved.get("slice_inventory", []) is Array else []
	slice_discoveries = saved.get("slice_discoveries", []) if saved.get("slice_discoveries", []) is Array else []
	slice_ranks = saved.get("slice_ranks", {}) if saved.get("slice_ranks", {}) is Dictionary else {}
	pending_offers = saved.get("borg_offers", [])
	selected_camps = saved.get("borg_camps", [])
	queued_picks = int(saved.get("borg_queued_picks", 0))
	camp_offers = saved.get("borg_camp_offers", [])
	last_reroll_day = int(saved.get("borg_reroll_day", 0))
	offer_kind = str(saved.get("borg_offer_kind", ""))
	shop_day = int(saved.get("borg_shop_day", 0))
	shop = saved.get("borg_shop", {})
	blueprint_stock = saved.get("borg_blueprint_stock", game.profile.data.borg_blueprints.keys())
	var loadout := Slice.starter(HERO, starter_weapon)
	if saved.get("action_loadout") is Dictionary:
		loadout = Slice.restore(saved.action_loadout, HERO)
	if not equip_actions(loadout):
		equip_actions(Slice.starter(HERO))
	_publish_progress()
	_prepare_level_offer()


static func plane(pos: Vector3) -> Vector2:
	return Vector2(pos.x, pos.z)


func _publish_progress() -> void:
	game.level = progression.level
	game.xp = progression.xp
	runner.actors[HERO].level = progression.level


func earn_xp(amount: int) -> void:
	var before := progression.level
	progression.add_xp(amount)
	_publish_progress()
	if progression.level > before:
		game.combat_cue.emit("level_up")
	if progression.level > before:
		queued_picks += progression.level - before
		_prepare_level_offer()


func _prepare_level_offer() -> void:
	if queued_picks <= 0 or offer_kind == "level":
		return
	if offer_kind == "camp" and not pending_offers.is_empty():
		camp_offers.push_front(pending_offers)
	var pool := Slice.available(blueprint_stock)
	var fit: Array = []
	var missing := _evolution_hint(pool)
	var build := runner.actions.checkpoint(HERO)
	for slot: String in build.cards:
		for tag: String in pool.tags:
			var candidate := build.duplicate(true)
			var tags: Array = candidate.cards[slot].tags
			if tags.any(func(entry: Variant) -> bool: return entry != null and entry.id == tag):
				continue
			tags[0] = {"id": tag, "rank": 1}
			if action_compiler.compile(candidate, HERO, slot).has("spec"):
				if tag not in fit:
					fit.append(tag)
	var all: Array = pool.cards + pool.tags + pool.artifacts
	var chosen := missing
	if chosen.is_empty():
		var choices := fit if not fit.is_empty() else all
		chosen = choices[game.rng.randi_range(0, choices.size() - 1)]
	all.erase(chosen)
	offer_kind = "level"
	pending_offers = [{"id": chosen, "fit": not fit.is_empty() or not missing.is_empty()}]
	for i in 2:
		var pick: int = game.rng.randi_range(0, all.size() - 1)
		pending_offers.append({"id": all.pop_at(pick), "fit": false})
	queued_picks -= 1


func level_cards() -> Array:
	var cards: Array = []
	var english: bool = game.words.locale == "en"
	for offer: Dictionary in pending_offers:
		var id: String = offer.id
		var kind := Slice.item_kind(id)
		var status: String = game.words.get_text("ui.level_up.hunt_fit" if offer.fit else "ui.level_up.hunt_inventory")
		if id in slice_inventory:
			var rank := int(slice_ranks.get(id, 1))
			status = game.words.get_text("ui.level_up.hunt_rank", {"rank": rank + 1}) if rank < 5 \
				else game.words.get_text("ui.level_up.hunt_gold")
		cards.append({"id": id, "name": Slice.label(id, english), "level": 1,
			"category": game.words.get_text("ui.level_up.hunt_" + kind),
			"badge": status, "description": Slice.offer_description(id, english), "detail": "",
			"icon": {"card": "moonlight_slash", "tag": "codex", "artifact": "accessory"}.get(kind, "codex"),
			"palette": {"card": "slash", "tag": "orb", "artifact": "whetstone"}.get(kind, "ward")})
	return cards


func spend_level_points_automatically() -> void:
	if not auto_spend:
		return
	var equipped := Slice.owned(runner.actions.checkpoint(HERO))
	for id: String in equipped:
		while upgrade_item(id):
			pass


func _evolution_hint(pool: Dictionary) -> String:
	var available: Array = pool.cards + pool.tags + pool.artifacts
	for row: Dictionary in Slice.DATA.data.evolutions.values():
		var pieces := [row.card, row.artifact]
		if row.has("tag"):
			pieces.append(row.tag)
		var missing := pieces.filter(func(id: String) -> bool: return id not in slice_inventory)
		if missing.size() == 1 and missing[0] in available:
			return missing[0]
	return ""


func reroll_offer() -> void:
	if offer_kind != "level" or last_reroll_day == game.day or pending_offers.is_empty():
		return
	last_reroll_day = game.day
	pending_offers.clear()
	offer_kind = ""
	queued_picks += 1
	_prepare_level_offer()


func shop_stock() -> Dictionary:
	if shop_day != game.day:
		shop_day = game.day
		var pool := Slice.available(blueprint_stock)
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([game.rng.seed, game.day, "borg_forge"])
		shop = {"staff": 12}
		for kind: String in ["cards", "artifacts"]:
			var copies: Array = pool[kind].duplicate()
			for i in 2:
				shop[copies.pop_at(rng.randi_range(0, copies.size() - 1))] = 22 if kind == "cards" else 30
		for bp: String in blueprint_stock:
			for id: String in Slice.DATA.data.pool.blueprints[bp].unlocks:
				shop[id] = 42 if id in Slice.supply("weapon") else 24
	return shop


func buy_stock(id: String) -> bool:
	var stock := shop_stock()
	if not stock.has(id) or id in Slice.supply("weapon") and id in slice_inventory:
		return false
	var cost := int(stock[id])
	if game.available_run_gold() < cost or not game._flush_rewards():
		return false
	var before: Dictionary = checkpoint()
	var loadout: Dictionary = before.action_loadout
	var old_gold: int = game.run_gold
	var old_pending: int = game.pending_gold
	acquire(id)
	stock.erase(id)
	game.spent_gold += cost
	var proceeds: int = game.pending_gold - old_pending
	game.pending_gold = old_pending
	if game.profile.store_artifact_trade(proceeds - cost, game.Checkpoint.capture(game, 0)):
		return true
	game.spent_gold -= cost
	game.run_gold = old_gold
	stock[id] = cost
	slice_inventory = before.slice_inventory
	slice_ranks = before.slice_ranks
	equip_actions(loadout)
	return false


func award_combat_drop(kind: String, share := 1.0) -> void:
	var rates: Dictionary = ECONOMY.data.drop_rates.mob.get(kind, {})
	if rates.is_empty() or game.rng.randf() >= float(rates.values()[0]) * share:
		return
	var pool := Slice.available(blueprint_stock)
	var drops: Array = pool.tags + pool.artifacts.filter(func(id: String) -> bool:
		return id not in ["wind_sheath", "lantern", "moss_charm", "hound_collar", "ward_shard", "brass_buckler", "hound_fang"])
	acquire(drops[game.rng.randi_range(0, drops.size() - 1)])


func reward_alpha() -> void:
	acquire("hound_fang")
	acquire("brass_buckler" if game.rng.randf() < 0.5 else "ward_shard")


func queue_camp_offer(spot: int) -> void:
	if spot in selected_camps:
		return
	selected_camps.append(spot)
	var pool: Array = Slice.available(blueprint_stock).artifacts
	var offers: Array = []
	for i in 3:
		offers.append({"id": pool.pop_at(game.rng.randi_range(0, pool.size() - 1)), "fit": false})
	camp_offers.append(offers)


func take_offer(id: String) -> void:
	if not pending_offers.any(func(row: Dictionary) -> bool: return row.id == id):
		return
	acquire(id)
	pending_offers.clear()
	offer_kind = ""
	_prepare_level_offer()


func acquire(id: String) -> void:
	if id not in slice_inventory:
		slice_inventory.append(id)
	elif id not in Slice.supply("weapon") and not _rank_item(id):
		game._accrue_gold(10)


func upgrade_item(id: String) -> bool:
	return progression.points > 0 and _rank_item(id) and progression.spend_artifact(1)


func _rank_item(id: String) -> bool:
	var rank := int(slice_ranks.get(id, 1))
	if rank >= 5 or id not in slice_inventory or id in Slice.supply("weapon"):
		return false
	var build := runner.actions.checkpoint(HERO)
	slice_ranks[id] = rank + 1
	var groups := [build.basic_tags]
	for row: Dictionary in build.cards.values():
		groups.append(row.tags)
	for tags: Array in groups:
		for tag: Variant in tags:
			if tag != null and tag.id == id:
				tag.rank = rank + 1
	if not equip_actions(build):
		slice_ranks[id] = rank
		return false
	return true


func _raise_level(actor: int, level: int) -> void:
	if actor == HERO:
		var before := progression.level
		progression.raise_to(level)
		_publish_progress()
		if progression.level > before:
			game.combat_cue.emit("level_up")


func set_auto_spend(value: bool) -> bool:
	if not game.profile.set_auto_skill_points(value):
		return false
	auto_spend = value
	if runner != null:
		_publish_progress()
	return true


func change_card(index: int, card: String) -> bool:
	return _commit_loadout_candidate(LoadoutDraft.card(self, index, card))


func change_tag(slot: String, index: int, tag: String, rank := 0) -> bool:
	return _commit_loadout_candidate(LoadoutDraft.tag(self, slot, index, tag, rank))


func change_weapon(weapon: String) -> bool:
	return _commit_loadout_candidate(LoadoutDraft.weapon(self, weapon))


func _commit_loadout_candidate(loadout: Dictionary) -> bool:
	return not loadout.is_empty() and equip_actions(loadout)


func loadout_candidate(group: String, index: int, item: String) -> Dictionary:
	return LoadoutDraft.edit(self, group, index, item)


func preview_loadout(loadout: Dictionary) -> Dictionary:
	return LoadoutDraft.prepare(loadout, action_compiler, HERO, slice_ranks)


func equip_actions(loadout: Dictionary) -> bool:
	if not loadout.get("slice", false):
		return false
	var result := preview_loadout(loadout)
	loadout = result.build
	action_rejection = result.get("message_en" if game.words.locale == "en" else "message", "")
	action_data_error = ""
	if result.has("data_error"):
		_record_action_data_error(result.data_error)
	if not result.has("specs"):
		return false
	if Slice.family(loadout.weapon) != game.blade.weapon_id and not game._apply_basic_weapon(Slice.family(loadout.weapon)):
		_record_action_data_error("무기 모션 참조 오류: " + loadout.weapon)
		return false
	dodge_cast.clear()
	runner.actions.install(HERO, loadout, result.specs)
	_sync_slice_grants(loadout.artifacts)
	equipped_slice_artifacts.clear()
	for artifact: Variant in loadout.artifacts:
		equipped_slice_artifacts.append(artifact.instance if artifact != null else "")
	Slice.tag_ranks(loadout, slice_ranks)
	for item: String in Slice.owned(loadout):
		if item not in slice_inventory:
			slice_inventory.append(item)
	for found: String in result.discoveries:
		if found not in slice_discoveries:
			slice_discoveries.append(found)
	return true


func _sync_slice_grants(artifacts: Array) -> void:
	var wanted := {}
	ward_shard = {}
	var hp_bonus := 0.0
	slice_hp_regen = 0.0
	for artifact: Variant in artifacts:
		if artifact == null:
			continue
		if artifact.has("near_stone"):
			ward_shard = artifact.near_stone
		var stats: Dictionary = artifact.get("stats", {})
		hp_bonus += float(stats.get("max_hp_flat", 0.0))
		slice_hp_regen += float(stats.get("hp_regen_per_sec", 0.0))
		var effects: Array = artifact.get("passives", [])
		if not effects.is_empty():
			var definition := {"version": 1, "ability": artifact.instance, "levels": {"1": {}}, "effects": effects}
			if effects[0].has("period"):
				definition.period = effects[0].period
			wanted[artifact.instance] = definition
	for id: String in slice_grants.keys():
		if not wanted.has(id):
			runner.revoke(slice_grants[id])
			slice_grants.erase(id)
	for id: String in wanted:
		if not slice_grants.has(id):
			slice_grants[id] = runner.grant(HERO, wanted[id])
	slice_hp_bonus = hp_bonus
	game.rebuild_modifiers(false)


func near_stone() -> bool:
	return not ward_shard.is_empty() and game.camp != null and not game.camp.is_down() \
		and plane(game.hero.position).distance_to(plane(game.camp.center())) <= float(ward_shard.distance)


func guard_block(attacker) -> void:
	if not is_instance_valid(attacker) or not slice_guarding() or runner.core.tick < next_counter:
		return
	var loadout := runner.actions.checkpoint(HERO)
	var has_buckler: bool = loadout.artifacts.any(func(row: Variant) -> bool:
		return row != null and row.instance == "brass_buckler")
	if not has_buckler:
		return
	_sync_actors()
	var target: int = game._combat_unit_id(attacker)
	if not live_targets.has(target):
		return
	var row: Dictionary = Slice.DATA.data.artifacts.brass_buckler.guard_rule
	next_counter = runner.core.tick + roundi(float(row.icd) * 60.0)
	var actor: Dictionary = runner.actors[HERO]
	var g := {"owner": HERO, "rank": 1, "slot": -10000, "def": {"ability": "ward", "levels": {"1": {}}}}
	var origin: Vector2 = actor.position
	var center := origin
	var counter_flash: bool = loadout.cards.values().any(func(card: Dictionary) -> bool: return card.get("evolution") == "counter_flash")
	if counter_flash:
		var body = attacker.body if game.bosses.owns(attacker) else attacker
		var destination := plane(body.position)
		var landing := _counter_landing(body, origin)
		if not landing.is_equal_approx(origin):
			runner.apply_action_op(g, HERO, {"op": "blink", "distance": COUNTER_BLINK_RANGE, "ignore_collision": true}, {"point": landing})
			center = actor.position
			game.hero.reset_physics_interpolation()
			game.audio.av.route("movement.blink")
		var action: Dictionary = action_catalog.weapons.sword.actions.direction
		var facing := center.direction_to(destination)
		_animate_compiled(HERO, {"action": action}, {"direction": facing}, 0, 16)
		CutStreak.swipe(game.combat, center, facing)
	var event := {"point": center, "target_id": target}
	var recipients := runner._targets(g, target, row.target, event)
	if counter_flash and target not in recipients and center.distance_to(plane(attacker.position)) <= float(row.target.radius) + attacker.radius:
		recipients.append(target)
	for id: int in recipients:
		for op: Dictionary in row["do"]:
			runner.apply_action_op(g, id, op, event)
	game.audio.av.route("buff.reflect")


func _counter_landing(body, origin: Vector2) -> Vector2:
	var center := plane(body.position)
	var away := center.direction_to(origin)
	if away.is_zero_approx():
		away = -Vector2(sin(game.heading), cos(game.heading))
	var hero_radius: float = game.Enemies.HERO_RADIUS
	var padding := hero_radius + COUNTER_CLEARANCE
	var body_reach: float = hero_radius + maxf(game.foe_walk_radius(body), body.radius + COUNTER_CLEARANCE)
	var borg = game.bosses.borg_body()
	var angles := [0.0, 32.0, -32.0, 66.0, -66.0, 105.0, -105.0, 180.0]
	if game.bosses.owns(body) and body.cast.get("row", {}).get("id") == "moonlit_charge":
		# Land beside the charge lane so its remaining movement passes the hero.
		angles = [53.0, -53.0, 81.0, -81.0, 0.0, 105.0, -105.0, 180.0]
	for degrees: float in angles:
		var direction := away.rotated(deg_to_rad(degrees))
		var reach := body_reach
		if body == borg:
			reach = game.bosses.borg_body_reach(borg, direction, padding)
		var point := origin.move_toward(center + direction * reach, COUNTER_BLINK_RANGE)
		var at: Vector3 = game._hero_field_position(Vector3(point.x, game.hero.position.y, point.y))
		point = plane(at)
		if point.distance_to(origin) > COUNTER_BLINK_RANGE + 0.001:
			continue
		if body != borg and point.distance_to(center) < reach - 0.01:
			continue
		if borg != null and not game.bosses.borg_body_clear(borg, at, (padding - 0.01) if body == borg else hero_radius):
			continue
		var blocked := false
		for foe in game.enemies.nearby(game, at, hero_radius):
			if foe != borg and foe.hp > 0.0 and not foe.is_queued_for_deletion() and foe.get("kind") != "part" \
					and point.distance_to(plane(foe.position)) < hero_radius + game.foe_walk_radius(foe):
				blocked = true
				break
		if not blocked:
			return point
	return origin


func load_slice_preset(id: String) -> bool:
	if runner == null or not TitleBuild.combat_arena_enabled() or not Slice.DATA.data.presets.has(id):
		return false
	return equip_actions(Slice.from_preset(id, HERO))


func debug_acquire(kind: String, id: String) -> bool:
	if not TitleBuild.combat_arena_enabled() or id not in Slice.supply(kind) or id in slice_inventory:
		return false
	slice_inventory.append(id)
	return true


func change_slice_artifact(id: String, index: int) -> bool:
	return _commit_loadout_candidate(LoadoutDraft.artifact(self, id, index))


func slice_guarding() -> bool:
	return runner != null and runner.has_status(HERO, "invulnerable")


func slice_casting() -> bool:
	return runner != null and runner.actions.body_slot(HERO) not in ["", "basic"]


func skill_windup() -> bool:
	return slice_casting() and runner.actions.body_windup(HERO)


func _record_action_data_error(message: String) -> void:
	action_data_error = message
	push_error("ActionSpec: " + message)


func has_compiled_basic() -> bool:
	return runner != null and runner.actions.has_spec(HERO, "basic")


func begin_compiled_basic(target, stats: Dictionary, geometry: Dictionary) -> int:
	_sync_actors()
	runner.actors[HERO].stats = stats.duplicate()
	runner.actors[HERO].stats.merge({"max_hp": game.max_hp, "max_mana": MAX_MANA}, true)
	var aim := {"direction": Vector2(sin(game.heading), cos(game.heading)), "blade_stage": game.blade.chain,
		"weapon_damage_scale": 1.0 + game.stat("damage_multiplier_add"),
		"target": game._combat_unit_id(target) if is_instance_valid(target) else 0}
	return runner.actions.begin(HERO, "basic", aim, true,
		{"radius": geometry.radius, "angle": geometry.arc_deg, "knockback": geometry.knockback})


func release_compiled_basic(root: int) -> void:
	_sync_actors()
	var health: float = runner.actors[HERO].hp
	runner.actions.release(HERO, root)
	_apply_action_healing(health)


func _apply_action_healing(previous: float) -> void:
	var recovered: float = runner.actors[HERO].hp - previous
	if recovered > 0:
		game.heal_run_hero(recovered)


func interrupt_action() -> void:
	dodge_cast.clear()
	if runner != null:
		runner.actions.interrupt(HERO)


func _cast_compiled(index: int, input: Dictionary) -> bool:
	_sync_actors()
	var weapon: Dictionary = game.blade.tuning.basic_weapons[game.blade.weapon_id]
	runner.actors[HERO].stats = game.combat_core.stats(weapon, game.level)
	runner.actors[HERO].stats.merge({"max_hp": game.max_hp, "max_mana": MAX_MANA}, true)
	var aim := input.duplicate(true)
	var spec := runner.actions.spec(HERO, str(index))
	if spec.kind == "target":
		aim.erase("direction")
		aim.target = int(aim.get("target", game._combat_unit_id(game.blade.focus) if is_instance_valid(game.blade.focus) else 0))
	elif not aim.has("direction") and not aim.has("point"):
		aim.direction = cast_direction()
	return runner.actions.begin(HERO, str(index), aim) > 0


func cast_direction() -> Vector2:
	var movement: Vector2 = game.movement_input()
	var projected: Vector3 = game.ACROSS.normalized() * movement.x + game.DOWN.normalized() * movement.y
	var stick := plane(projected)
	return stick if not stick.is_zero_approx() else Vector2(sin(game.heading), cos(game.heading))


func cast(index: int, aim: Dictionary = {}) -> bool:
	if runner == null or not runner.actions.has_spec(HERO, str(index)) or game.hero_downed():
		return false
	if game.blade.dash_left > 0.0 or game.blade.dash_stop_left > 0.0:
		dodge_cast = {"slot": index, "aim": aim.duplicate(true)}
		return true
	if aim.is_empty() and runner.actions.spec(HERO, str(index)).kind in ["point", "channel"]:
		aim = tap_aim(index)
	return _cast_compiled(index, aim)


func finish_dodge_cast() -> bool:
	if dodge_cast.is_empty():
		return false
	var request := dodge_cast
	dodge_cast = {}
	return cast(request.slot, request.aim)


func reach(index: int) -> float:
	return float(runner.actions.spec(HERO, str(index)).get("action", {}).get("range", 0))


func _animate_compiled(_owner: int, spec: Dictionary, aim: Dictionary, windup: int, recovery: int) -> void:
	var clip := StringName(spec.action.clip)
	var player: AnimationPlayer = game.motion.player
	if player == null or not player.has_animation(clip):
		return
	var end := float(spec.action.get("clip_end", player.get_animation(clip).length))
	var mark := float(spec.action.marker)
	var direction: Vector2 = aim.direction
	game.heading = atan2(direction.x, direction.y)
	game.figure.rotation.y = game.heading
	game.motion.strike(1, {"clip": clip, "windup": windup / 60.0, "duration": 0.0,
		"recovery": (windup + recovery) / 60.0, "clip_times": [0.0, mark, mark, end], "commit_sec": 0})
	if spec.get("card") == "rush":
		var start := plane(game.hero.position)
		game.audio.av.borg_effect("rush_start", start, start + direction)


func _present_compiled_release(_root: int, _owner: int, spec: Dictionary, aim: Dictionary) -> void:
	var center: Vector2 = aim.get("point", aim.origin)
	var av = game.audio.av
	match spec.card:
		"crosscut":
			CutStreak.swipe(game.combat, aim.origin, aim.direction)
			av.route("basic.sword_swing")
		"rush":
			if aim.get("displaced", false):
				av.borg_effect("rush_wake", aim.dash_start, aim.origin)
			av.borg_effect("rush_ground", aim.origin, aim.origin)
			av.route("area.shockwave")
		"ward":
			av.route("buff.shield")
			if DisplayServer.get_name() != "headless":
				CutStreak.guard(game.combat, aim.origin, aim.direction)
		"circle":
			if spec.evolution == "storm_circle":
				av.route("area.fire_nova")
			else:
				av.route("area.fire_nova", av.field_position(center))
		"rain":
			av.route("area.frost_field")
		"snare":
			av.route("area.poison_pool")
		"volley":
			av.route("projectile.volley_launch")
		"hunt_mark":
			av.route("projectile.arcane_launch")

func _present_hunt_mark(owner: int, id: int) -> void:
	if owner != HERO:
		return
	var stamp = hunt_mark_visuals.get(id)
	if is_instance_valid(stamp):
		if stamp.is_releasing():
			stamp.reapply()
		return
	var target: Node3D = live_targets.get(id)
	if not is_instance_valid(target):
		return
	stamp = HuntMark.new()
	target.add_child(stamp)
	stamp.pin_to_feet(game.camera, float(target.get("radius")))
	hunt_mark_visuals[id] = stamp


func _consume_hunt_mark(owner: int, id: int) -> void:
	if owner != HERO:
		return
	var stamp = hunt_mark_visuals.get(id)
	if is_instance_valid(stamp):
		stamp.release(true)


func _socket_position(_owner: int, bone_name: String) -> Vector2:
	var skeleton := game.motion.weapon.mount.get_parent() as Skeleton3D if is_instance_valid(game.motion.weapon.mount) else null
	if skeleton == null:
		return plane(game.hero.global_position)
	var bone := skeleton.find_bone(bone_name)
	return plane(skeleton.to_global(skeleton.get_bone_global_pose(bone).origin)) if bone >= 0 else plane(game.hero.global_position)


func _fit_action_movement(id: int, from: Vector2, requested: Vector2, bypass: bool) -> Vector2:
	if id != HERO:
		return requested
	var offset := requested - from
	game.displace_hero(Vector3(offset.x, 0, offset.y), bypass, false)
	return plane(game.hero.position)


func _move_action_visual(delivery: int, kind: String, pos: Vector2, radius: float) -> void:
	var mesh: GeometryInstance3D = action_visuals.get(delivery)
	var info := runner.spatial.presentation(delivery)
	var wave: bool = info.get("action_kind") == "wave"
	var painted_rush: bool = wave and info.ability == "rush"
	var crescent: bool = wave and not painted_rush
	var planted_snare: bool = kind == "field" and info.ability == "snare"
	var painted_seal: bool = kind == "field" and info.ability in ["circle", "rain", "snare"]
	var dart := kind != "field" and not wave
	if mesh == null and painted_seal:
		mesh = Painted.sprite(Painted.ZONES if planted_snare else Painted.GROUND, true)
		mesh.set_meta(&"seal_start", runner.core.tick)
		mesh.set_meta(&"storm_pulse", runner.core.tick)
		game.combat.add_child(mesh)
		action_visuals[delivery] = mesh
	elif mesh == null and crescent:
		mesh = CutStreak.arc()
		mesh.set_meta(&"flight_start", runner.core.tick)
		game.combat.add_child(mesh)
		action_visuals[delivery] = mesh
	elif mesh == null and (dart or painted_rush):
		mesh = Painted.sprite(Painted.ACTION, false, false)
		mesh.set_meta(&"flight_start", runner.core.tick)
		game.combat.add_child(mesh)
		action_visuals[delivery] = mesh
	elif mesh == null:
		var geometry := MeshInstance3D.new()
		mesh = geometry
		var color := Color("#a9e9f4")
		geometry.mesh = PlaneMesh.new()
		var ring := ShaderMaterial.new()
		ring.shader = preload("res://gem_vfx/vfx_ground_ring.gdshader")
		ring.set_shader_parameter("accent_color", color)
		ring.set_shader_parameter("fill_color", color.lightened(0.20))
		ring.set_shader_parameter("ink_color", color.darkened(0.15))
		ring.set_shader_parameter("inner_radius", 0.79)
		ring.set_shader_parameter("outer_radius", 0.87)
		ring.set_shader_parameter("ink_width", 0.006)
		ring.set_shader_parameter("dash_count", 14)
		ring.set_shader_parameter("alpha_mult", 0.52)
		geometry.material_override = ring
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		game.combat.add_child(mesh)
		action_visuals[delivery] = mesh
	var diameter := radius * (1.0 if kind == "field" else 2.0)
	if painted_seal:
		diameter = radius * 2.36
		var age := int(runner.core.tick) - int(mesh.get_meta(&"seal_start"))
		var phase: float = [0.28, 0.53, 0.78, 0.53][floori(age / 6.0) % 4]
		var row := 2 if info.ability == "rain" else 1
		Painted.sample(mesh as Sprite3D, row, phase, 0.78 if planted_snare else 0.88)
	elif crescent:
		diameter = clampf(radius * 3.0, 1.35, 2.55)
		var age := int(runner.core.tick) - int(mesh.get_meta(&"flight_start"))
		(mesh.material_override as StandardMaterial3D).albedo_color.a = lerpf(0.95, 0.60, clampf(age / 25.0, 0.0, 1.0))
	elif dart or painted_rush:
		diameter = 2.1 if painted_rush else clampf(diameter * 3.4, 1.05, 1.92)
		var bolt := mesh as Sprite3D
		var direction: Vector2 = info.direction
		var flight := Vector3(direction.x, 0.0, direction.y)
		var view: Basis = game.camera.global_basis.orthonormalized()
		var direction_on_screen := Painted.camera_vector(view, flight)
		bolt.flip_h = direction_on_screen.x < 0.0
		var age := int(runner.core.tick) - int(mesh.get_meta(&"flight_start"))
		var angle := direction_on_screen.angle() - (PI if bolt.flip_h else 0.0)
		bolt.global_basis = view * Basis(Vector3.BACK, angle)
		bolt.offset.x = 61.0 if bolt.flip_h else -61.0
		var phase := age / 18.0 if painted_rush else fposmod(age / 12.0, 1.0)
		Painted.sample(bolt, 0 if painted_rush else 3, phase, 0.57 if painted_rush else 0.96)
	mesh.scale = Vector3.ONE * diameter
	mesh.global_position = Vector3(pos.x, game.hero.position.y + (0.07 if kind == "field" else 0.72), pos.y)
	if crescent:
		var direction: Vector2 = info.direction
		mesh.rotation.y = atan2(direction.x, direction.y)

func _end_action_visual(delivery: int) -> void:
	if action_visuals.has(delivery):
		action_visuals[delivery].queue_free()
		action_visuals.erase(delivery)


func effect_radius(index: int) -> float:
	var compiled := runner.actions.spec(HERO, str(index))
	if not compiled.is_empty():
		var delivery: Dictionary = compiled.deliveries[0]
		return float(delivery.get("radius", 0)) if delivery.kind in ["area", "field"] else 0.0
	return 0.0


func tap_aim(index: int) -> Dictionary:
	var origin: Vector2 = plane(game.hero.position)
	var targets: Array = game.pack.duplicate()
	for boss in game.bosses.active:
		targets.append(boss)
		targets.append_array(boss.parts)
	var limit := reach(index)
	var offset := Vector2(sin(game.heading), cos(game.heading)) * limit
	var nearest_distance := INF
	for enemy in targets:
		if not _targetable(enemy):
			continue
		var delta := plane(enemy.position) - origin
		var distance := delta.length_squared()
		if distance < nearest_distance:
			nearest_distance = distance
			offset = delta.limit_length(limit)
	return {"point": origin + offset, "direction": offset.normalized()}


func _spatial_launch(delivery: int, kind: String, at: Vector2) -> void:
	var info := runner.spatial.presentation(delivery)
	var selected: Dictionary = game.audio.av.TABLE.verified_delivery.get(info.ability, {})
	var key := "area.shockwave" if kind == "field" or info.has("final_radius") else ""
	if selected.has("launch"):
		key = selected.launch
	elif info.action_kind == "projectile" and info.ability == "basic":
		key = "projectile.arcane_launch"
	var end := at
	if kind != "field":
		end += Vector2(info.direction) * float(info.range)
	if not key.is_empty():
		var storm: bool = kind == "field" and info.ability == "circle"
		if storm:
			game.audio.av.borg_effect("storm_circle", at, at)
		var has_own_visual: bool = kind == "field" or info.action_kind in ["projectile", "wave"]
		var position: Vector3 = Vector3.INF if has_own_visual else game.audio.av.field_position(end)
		game.audio.av.route(key, position,
			{"origin": game.audio.av.field_position(at), "weapon": selected.get("weapon", "unknown")})


func _spatial_impact(delivery: int, target: int, at: Vector2, actual: float) -> void:
	if actual <= 0.0:
		return
	var info := runner.spatial.presentation(delivery)
	if info.kind == "field":
		var visual: GeometryInstance3D = action_visuals.get(delivery)
		if info.ability == "circle" and is_instance_valid(visual):
			var tick := int(runner.core.tick)
			if tick - int(visual.get_meta(&"storm_pulse", tick)) >= 24:
				visual.set_meta(&"storm_pulse", tick)
				var center := plane(visual.global_position)
				game.audio.av.borg_effect("storm_circle", center, center)
				game.audio.av.route("area.shockwave")
		return
	if info.has("final_radius") or not runner.spatial.first_contact(delivery, target):
		return
	var actor: Dictionary = runner.actors.get(target, {})
	var selected: Dictionary = game.audio.av.TABLE.verified_delivery.get(info.ability, {})
	game.audio.av.route("projectile.impact", game.audio.av.field_position(at),
		{"verified_element": selected.get("element", ""), "material": actor.get("material", "")})


func _sync_actors() -> void:
	var actor: Dictionary = runner.actors[HERO]
	actor.hp = game.hp
	actor.basic_damage = game.combat_core.stats(game.blade.tuning.basic_weapons[game.blade.weapon_id], game.level).attack_base
	actor.stats.max_hp = game.max_hp
	runner.move_actor(HERO, plane(game.hero.position))
	var previous := live_targets
	live_targets = {}
	for enemy in game.pack:
		_sync_target(enemy)
	for boss in game.bosses.active:
		_sync_target(boss)
		for part in boss.parts:
			_sync_target(part)
	for key: int in previous:
		if not live_targets.has(key):
			runner.remove_actor(key)


func enemy_control(enemy) -> Vector2:
	if runner == null:
		return Vector2.ONE
	var id: int = game._combat_unit_id(enemy)
	if not runner.buffs.has(id):
		return Vector2.ONE
	if runner.stunned(id):
		return Vector2.ZERO
	return Vector2(0.0 if runner.has_status(id, "root") else 1.0 - runner._slow_reduction(id, "value"), 1.0)


func _targetable(enemy) -> bool:
	return is_instance_valid(enemy) and not enemy.is_queued_for_deletion() and enemy.hp > 0.0 \
		and (not game.bosses.owns(enemy) or game.bosses.is_targetable(enemy))


func _sync_target(enemy) -> void:
	if not _targetable(enemy):
		return
	var key: int = game._combat_unit_id(enemy)
	if key == 0:
		return
	live_targets[key] = enemy
	var position: Vector2 = plane(enemy.position)
	if runner.actors.has(key):
		runner.actors[key].hp = enemy.hp
		runner.move_actor(key, position)
	else:
		var native := EnemyRoster.defenses(enemy)
		var category := ""
		if game.bosses.owns(enemy):
			category = "boss_part" if enemy.kind == "part" else "boss"
		runner.add_actor(key, {"team": 2, "hero": false, "position": position,
			"hp": enemy.hp, "mana": 0.0, "stats": {"armor": native.get("armor", 0.0)},
			"category": category, "armor_type": native.get("armor_type", "Normal"), "evade_pct": native.get("evade_pct", 0.0),
			"spell_reduction": native.get("spell_reduction", 0.0), "hit_radius": float(enemy.radius)})


func _forward_before_hit(hit: Dictionary) -> void:
	if hit.has("action_context"):
		game.combat_core.before_hit.emit(hit)


func _forward_before_receive(hit: Dictionary) -> void:
	if hit.has("action_context"):
		game.combat_core.before_receive.emit(hit)


func _prepare_action_hit(hit: Dictionary) -> void:
	if not hit.get("motion_contact", false):
		return
	var enemy: Variant = live_targets.get(hit.target_id)
	if not is_instance_valid(enemy):
		return
	var ordinary: bool = not game.bosses.owns(enemy) and enemy.is_common()
	if ordinary:
		hit.amount *= game.Waves.common_damage_scale(game.level, true)
	else:
		hit.amount *= 1.0 + game.stat("elite_damage_multiplier_add")
		if game.bosses.owns(enemy):
			hit.amount *= game.bosses.counter_multiplier(enemy)
	var crit: float = game.defaults.crit_chance + game.stat("crit_chance_add") + game.stat("basic_crit_chance_add")
	hit.get_or_add("crit_pct", clampf(crit, 0.0, 1.0) * 100.0)
	hit.get_or_add("crit_multiplier", game.defaults.crit_damage_multiplier + game.stat("crit_damage_multiplier_add") + game.stat("basic_crit_damage_add"))


func _clear_action_visuals() -> void:
	for visual: GeometryInstance3D in action_visuals.values():
		visual.queue_free()
	action_visuals.clear()


func end_run() -> void:
	dodge_cast.clear()
	runner = null
	live_targets.clear()
	_clear_action_visuals()


func _wound(target: int, actor: Dictionary, hit: Dictionary) -> Callable:
	if not live_targets.has(target):
		return Callable()
	return _write_hit.bind(live_targets[target], actor, hit)


func _write_hit(amount: float, enemy, actor: Dictionary, hit: Dictionary) -> float:
	if not is_instance_valid(enemy) or enemy.is_queued_for_deletion():
		return 0.0
	var manual := bool(hit.get("motion_contact", false))
	var contact: Vector2 = hit.get("contact_knock", Vector2.ZERO)
	var knock := Vector3(contact.x, 0.0, contact.y)
	var actual: float = game._apply_enemy_wound(amount, enemy, knock, 1.0, manual)
	actor.hp = maxf(0.0, enemy.hp)
	return actual


func _apply_threat_effect(operation: String, source: int, target: int, values: Dictionary) -> void:
	var enemy = live_targets.get(target)
	if is_instance_valid(enemy):
		game.enemies.apply_threat_effect(game, operation, source, enemy, values)


func _present_action_hit(event: Dictionary) -> void:
	var enemy: Variant = live_targets.get(event.target_id)
	if not is_instance_valid(enemy):
		return
	var contact: Vector2 = event.get("contact_knock", Vector2.ZERO)
	var knock := Vector3(contact.x, 0.0, contact.y)
	var previous: float = maxf(0.0, enemy.hp) + float(event.actual)
	var compiled := event.has("action_context")
	var was_writing: bool = game.audio.av.runner_writing
	game.audio.av.runner_writing = was_writing or not compiled
	if compiled:
		game.combat_core.after_damage.emit(event)
	_present_borg_hit(event, enemy)
	var blade_stage := int(event.get("blade_stage", 0))
	var hero_credit := int(event.get("owner_id", event.source_id)) == HERO
	var manual := bool(event.get("motion_contact", false))
	game._after_enemy_hit(enemy, previous, bool(event.critical), manual, knock,
		false, false, 0.0, manual and blade_stage == 3, blade_stage, hero_credit, "", null, int(event.source_id))
	game.audio.av.runner_writing = was_writing


func _present_borg_hit(event: Dictionary, enemy) -> void:
	var ability: String = event.get("effect_id", "")
	var at := plane(enemy.position)
	var origin: Vector2 = event.get("delivery_origin", plane(game.hero.position))
	var av = game.audio.av
	if ability == "basic" and event.get("fork_trace", false):
		av.borg_effect("fork_trace", origin, at)
	elif ability == "spark":
		av.route("area.chain_lightning", enemy.position, {"origin": av.field_position(origin)})
	elif ability == "hunt_mark":
		av.route("projectile.impact", Vector3.INF, {"verified_element": "lightning"})
	elif ability == "rain":
		av.borg_effect("frost_lance", at, at)
	var stage := int(event.get("blade_stage", 0))
	var ticks := 2
	if bool(event.get("motion_contact", false)):
		ticks = clampi(stage, 1, 3)
	if ability in ["crosscut", "rush", "circle", "ward"] or bool(event.critical):
		ticks = 3
	var direction := at - origin
	if direction.is_zero_approx():
		direction = at - plane(game.hero.position)
	var primary: bool = game.hitstop_gap <= 0.0
	game.present_weapon_weight(enemy, Vector3(direction.x, 0.0, direction.y), ticks)
	if primary and DisplayServer.get_name() != "headless":
		if ability == "crosscut" or (stage == 3 and bool(event.get("motion_contact", false))):
			CutStreak.impact(game.combat, enemy.position, direction, ability == "crosscut")
		elif ability == "ward":
			CutStreak.impact(game.combat, enemy.position, direction, false)


func _present_root(id: int) -> void:
	var target: Node3D = live_targets.get(id)
	if not _targetable(target) or (game.bosses.owns(target) and target.kind == "part"):
		return
	var at := plane(target.position)
	game.audio.av.borg_effect("root", at, at, target)


func step(delta: float) -> void:
	var actor: Dictionary = runner.actors[HERO]
	actor.mana = minf(MAX_MANA, actor.mana + MANA_PER_SECOND * delta * (1.0 + (float(ward_shard.mana_regen) if near_stone() else 0.0)))
	if runner.actions.has_work() or slice_grants.has("lantern"):
		_sync_actors()
	if slice_hp_regen > 0.0:
		game.heal_run_hero(slice_hp_regen * delta)
	if pending_offers.is_empty() and not camp_offers.is_empty():
		pending_offers = camp_offers.pop_front()
		offer_kind = "camp"
	var health: float = actor.hp
	tick_remainder += delta * 60.0
	while tick_remainder >= 0.999999:
		tick_remainder -= 1.0
		runner.core.tick += 1
		runner.update()
	if not hunt_mark_visuals.is_empty():
		for id: int in hunt_mark_visuals.keys():
			var stamp = hunt_mark_visuals[id]
			if not is_instance_valid(stamp):
				hunt_mark_visuals.erase(id)
			elif not stamp.is_releasing():
				if not _targetable(stamp.get_parent()):
					stamp.hide()
					stamp.queue_free()
					hunt_mark_visuals.erase(id)
				elif runner.mark_count(HERO, id, "hunt") == 0:
					stamp.release(false)
	_apply_action_healing(health)


func checkpoint() -> Dictionary:
	var values := progression.save()
	values.mana = runner.actors[HERO].mana
	var equipped := runner.actions.checkpoint(HERO)
	if not equipped.is_empty():
		values.action_loadout = equipped
	values.slice_inventory = slice_inventory.duplicate()
	values.slice_discoveries = slice_discoveries.duplicate()
	values.slice_ranks = slice_ranks.duplicate()
	values.borg_offers = pending_offers.duplicate(true)
	values.borg_camps = selected_camps.duplicate()
	values.borg_camp_offers = camp_offers.duplicate(true)
	values.borg_queued_picks = queued_picks
	values.borg_reroll_day = last_reroll_day
	values.borg_offer_kind = offer_kind
	values.borg_shop_day = shop_day
	values.borg_shop = shop.duplicate()
	values.borg_blueprint_stock = blueprint_stock.duplicate()
	return values

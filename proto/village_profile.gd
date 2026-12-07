extends RefCounted
## Persistent village wallet. Recipe effects already contain cumulative tier totals.

const Slice := preload("res://mb/mb_c17_loadout.gd")
const Regions := preload("res://story_regions.gd")
const Waves := preload("res://waves.gd")
static var difficulties: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/difficulties.json"))
const DEFAULT_CAMERA_DISTANCE := 0.5
const IMPACT_OPTIONS := {
	"damage_numbers_enabled": true,
	"screen_shake_enabled": true,
	"reduced_hitstop": false,
}
const LEVEL_FIELDS := {
	"weapons": "weapon_tiers", "armors": "armor_grades", "facilities": "facility_levels",
	"blueprints": "borg_blueprints"
}
const OLD_GROWTH_PRICES := {"sword": [80, 160, 280], "bracelet": [80, 160, 280]}
const CATALOG_PATH := "res://data/act1-village.json"
const SERVICES_PATH := "res://data/port_services.json"
const FACILITIES := ["market", "forge", "guild", "inn", "hearth"]
const CHECKPOINT_KEY := "expedition_checkpoint"
const RUN_SAVE_VERSION := 4
const RECRUITS := ["valen", "lina"]
const TRAINING_TARGET := "miniboss_briar_alpha"
const CAMPFIRE_MEAT := "wardens_vine_tail"

var boss_id: String
var boss_part_ids: Array[String] = []
var data: Dictionary = {}
var catalog: Dictionary = {}
var services: Dictionary = {}
var recipes: Dictionary = {"weapons": {}, "armors": {}, "facilities": {}}
var exchange_items: Array = []
var exchange_currency: String
var exchange_costs: Dictionary = {}
var altar_required_level: int
var _path: String
var _growth_refund_pending := false
var _loaded := false
var _load_blocked := false
var _saving := false
var _read_ok := false
var _region_limit: int


func _init(path: String = "user://village.json", full_story_for_testing := false) -> void:
	_path = path
	_region_limit = Regions.rows.size() if full_story_for_testing else Regions.BORG_EDITION_LIMIT
	var boss: Dictionary = _read_dictionary("res://data/encounters.json").get("boss", {})
	boss_id = str(boss.get("id", ""))
	for part: Dictionary in boss.get("parts", []):
		boss_part_ids.append(str(part.id))
	catalog = _read_dictionary(CATALOG_PATH)
	services = _read_dictionary(SERVICES_PATH)
	services.stages = Regions.rows
	recipes["blueprints"] = {}
	for id: String in Slice.DATA.data.pool.blueprints:
		recipes.blueprints[id] = [{"materials": Slice.DATA.data.pool.blueprints[id].cost}]
	for row: Dictionary in catalog.get("weapon_upgrades", []):
		recipes.weapons[str(row.weapon_id)] = row.tiers.duplicate(true)
	for row: Dictionary in catalog.get("armor_crafting", []):
		recipes.armors[str(row.slot)] = row.grades.duplicate(true)
	for row: Dictionary in catalog.get("village_facilities", []):
		recipes.facilities[str(row.id)] = row.levels.duplicate(true)
	var exchange: Dictionary = catalog.get("economy", {}).get("pity_exchange", {})
	exchange_currency = str(exchange.get("currency_item_id", ""))
	for id in exchange.get("exchangeable_part_ids", []):
		exchange_costs[id] = _count(exchange.boss_part_cost)
	for item in catalog.get("materials", []):
		if item.rarity == "boss_core" and item.source_enemy_id == boss_id:
			exchange_costs[item.id] = _count(exchange.boss_core_cost)
	exchange_items = exchange_costs.keys()
	altar_required_level = _unlock_level("rune_altar", "unlock_pity_exchange")
	data = _normalize({})
	if FileAccess.file_exists(_path):
		var saved := _read_dictionary(_path)
		# Never overwrite a corrupt/unreadable save with an empty wallet.
		if not _read_ok:
			_load_blocked = true
		else:
			_growth_refund_pending = saved.has("port_growth")
			data = _normalize(saved, true)
			_loaded = true
	elif DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(_path)):
		_load_blocked = true


func has_save() -> bool:
	return _loaded


static func normalize_player_name(value: Variant) -> String:
	var chosen := String(value).strip_edges().left(12) if value is String else ""
	return "예준" if chosen.is_empty() else chosen


func mark_prologue_complete() -> bool:
	if data.get("prologue_complete") == true:
		return true
	var pending := data.duplicate(true)
	pending.prologue_complete = true
	return _commit(pending)


func has_seen_facility_greeting(place: String) -> bool:
	return data.facility_greetings_seen.has(place)


func mark_facility_greeting_seen(place: String) -> bool:
	if place not in FACILITIES:
		return false
	if has_seen_facility_greeting(place):
		return true
	var pending := data.duplicate(true)
	pending.facility_greetings_seen[place] = true
	return _commit(pending)


func mark_borg_intro_seen() -> bool:
	if data.borg_intro_seen:
		return true
	var pending := data.duplicate(false)
	pending.borg_intro_seen = true
	return _commit(pending)


func mark_first_fall() -> bool:
	if data.has_fallen:
		return true
	var pending := data.duplicate(true)
	pending.has_fallen = true
	return _commit(pending)


static func normalize_difficulty(value: Variant) -> String:
	return "easy" if value is String and value == "easy" else "normal"


func difficulty_preference(fallback: String) -> String:
	return normalize_difficulty(data.get("difficulty", fallback))


static func difficulty_available(id: String) -> bool:
	return difficulties.tiers.any(func(tier): return tier.id == id)


func remember_difficulty(id: String, start_new_run := false) -> bool:
	var pending := data.duplicate(false)
	pending.difficulty = normalize_difficulty(id)
	if start_new_run:
		pending.erase(CHECKPOINT_KEY)
	return _commit(pending)


func set_auto_skill_points(enabled: bool) -> bool:
	var pending := data.duplicate(true)
	pending.auto_skill_points = enabled
	return _commit(pending)


func set_auto_blade(enabled: bool) -> bool:
	var pending := data.duplicate(true)
	pending.auto_blade_enabled = enabled
	return _commit(pending)


static func normalize_camera_distance(value: Variant) -> float:
	if (value is float or value is int) and is_finite(float(value)):
		return clampf(float(value), 0.0, 1.0)
	return DEFAULT_CAMERA_DISTANCE


func set_camera_distance(value: float) -> bool:
	var pending := data.duplicate(false)
	pending.camera_distance = normalize_camera_distance(value)
	return _commit(pending)


func set_impact_option(key: String, enabled: bool) -> bool:
	if not IMPACT_OPTIONS.has(key):
		return false
	var pending := data.duplicate(false)
	pending[key] = enabled
	return _commit(pending)


func expedition_checkpoint() -> Dictionary:
	var record: Variant = data.get(CHECKPOINT_KEY)
	if not record is Dictionary:
		return {}
	var payload: Variant = record.get("payload")
	if not payload is String or payload.is_empty() or payload.length() > 4 * 1024 * 1024 or payload.sha256_text() != record.get("sha256"):
		return {}
	var snapshot: Variant = Marshalls.base64_to_variant(payload, false)
	return snapshot if snapshot is Dictionary else {}


func save_expedition_checkpoint(snapshot: Dictionary) -> bool:
	var pending := data.duplicate(true)
	return _put_expedition_checkpoint(pending, snapshot) and _commit(pending)


func save_borg_ending(snapshot: Dictionary) -> bool:
	var pending := data.duplicate(false)
	pending.borg_ending = "complete"
	return _put_expedition_checkpoint(pending, snapshot) and _commit(pending)


func store_artifact_trade(gold: int, snapshot: Dictionary) -> bool:
	var pending := data.duplicate(false)
	pending.gold = _count(data.gold) + gold
	return pending.gold >= 0 and _put_expedition_checkpoint(pending, snapshot) and _commit(pending)


func _put_expedition_checkpoint(pending: Dictionary, snapshot: Dictionary) -> bool:
	# The typed payload preserves coordinates, timers and the full 64-bit RNG state.
	var payload := Marshalls.variant_to_base64(snapshot, false)
	if payload.is_empty():
		return false
	pending[CHECKPOINT_KEY] = {"payload": payload, "sha256": payload.sha256_text()}
	if snapshot.get("version") == RUN_SAVE_VERSION:
		pending.run_save_version = RUN_SAVE_VERSION
	return true


func level_of(kind: String, id: String) -> int:
	if kind == "blueprints":
		return int(data.borg_blueprints.get(id) == true)
	if not LEVEL_FIELDS.has(kind) or not recipes[kind].has(id):
		return 0
	return clampi(_count(data[LEVEL_FIELDS[kind]].get(id, 0)), 0, recipes[kind][id].size())


func effect(kind: String, id: String, level: int) -> Dictionary:
	if not recipes.has(kind) or not recipes[kind].has(id) or level <= 0:
		return {}
	var levels: Array = recipes[kind][id]
	var current := mini(level, levels.size())
	if current == 0:
		return {}
	var result: Dictionary = levels[current - 1].get("effect", {}).duplicate(true)
	# Stats replace previous totals; only permanent unlock flags carry forward.
	for index in current:
		for key: String in levels[index].get("effect", {}):
			if key.begins_with("unlock_"):
				result[key] = maxi(_count(result.get(key, 0)), _count(levels[index].effect[key]))
	return result


func globals() -> Dictionary:
	var result: Dictionary = {}
	for kind: String in ["facilities", "armors"]:
		for id: String in recipes[kind]:
			var bonuses := effect(kind, id, level_of(kind, id))
			for key: String in bonuses:
				var target := "damage_multiplier_add" if key == "global_damage_multiplier_add" else key
				result[target] = result.get(target, 0) + bonuses[key]
	return result


func _unlock_level(facility: String, flag: String) -> int:
	for row in recipes.facilities.get(facility, []):
		if bool(row.effect.get(flag, false)):
			return int(row.level)
	return 0


func exchange_unlocked() -> bool:
	return altar_required_level > 0 and level_of("facilities", "rune_altar") >= altar_required_level


func unlock_borg_blueprint(id: String) -> bool:
	return buy("blueprints", id)


func quote(kind: String, id: String) -> Dictionary:
	var offer := {"status": "max_level", "cost": 0, "base": 0, "materials": {}, "required_level": 0}
	if kind == "pity":
		if not exchange_costs.has(id):
			return offer
		offer.materials = {exchange_currency: exchange_costs[id]}
		offer.required_level = altar_required_level
		offer.status = "ok" if exchange_unlocked() else "locked_pity"
	else:
		if not recipes.has(kind) or not recipes[kind].has(id):
			return offer
		var current := level_of(kind, id)
		var levels: Array = recipes[kind][id]
		if current >= levels.size():
			return offer
		var next: Dictionary = levels[current]
		offer.base = _count(next.get("gold_cost", 0))
		offer.cost = offer.base
		offer.materials = next.get("materials", {}).duplicate(true)
		offer.status = "ok"
		if kind in ["weapons", "armors"]:
			var discount := clampf(float(globals().get("craft_gold_discount", 0.0)), 0.0, 1.0)
			# Round up so a fractional gold discount never grants an extra coin.
			offer.cost = int(ceil(float(offer.base) * (1.0 - discount) - 0.000001))
		if kind == "weapons":
			offer.required_level = _unlock_level("blacksmith", "unlock_weapon_tier_%d" % (current + 1))
			if level_of("facilities", "blacksmith") < offer.required_level:
				offer.status = "locked_facility"
	if offer.status != "ok":
		return offer
	if _count(data.gold) < offer.cost:
		offer.status = "insufficient_gold"
		return offer
	for material: String in offer.materials:
		if _count(data.materials.get(material, 0)) < _count(offer.materials[material]):
			offer.status = "insufficient_materials"
			break
	return offer


func buy(kind: String, id: String) -> bool:
	# Recompute from the current wallet, never trust a displayed/cached quote.
	var offer := quote(kind, id)
	if offer.status != "ok":
		return false
	var pending := data.duplicate(true)
	pending.gold = _count(pending.gold) - int(offer.cost)
	for material: String in offer.materials:
		pending.materials[material] = _count(pending.materials.get(material, 0)) - _count(offer.materials[material])
	if kind == "blueprints":
		pending.borg_blueprints[id] = true
	elif kind == "pity":
		pending.materials[id] = _count(pending.materials.get(id, 0)) + 1
	else:
		pending[LEVEL_FIELDS[kind]][id] = level_of(kind, id) + 1
	return _commit(pending)


# Keep recorded progress for the full story while limiting access in this edition.
func playable_region_count() -> int:
	return mini(int(data.open_region_count), _region_limit)


func active_regions() -> Regions:
	return Regions.new(playable_region_count(), _region_limit)


func next_story_regions() -> Array:
	return Regions.rows.slice(_region_limit)


func stage_available(stage_id: String) -> bool:
	var count := Regions.count_for_stage(stage_id)
	return count > 0 and count <= playable_region_count()


func hunt_targets(stage_id: String) -> Array:
	for stage: Dictionary in Regions.rows:
		if stage.id == stage_id:
			return stage.get("hunt_targets", [])
	return []


func target_available(stage_id: String, target_id: String) -> bool:
	return stage_available(stage_id) and target_id in hunt_targets(stage_id)


func set_regions_for_testing(count: int) -> bool:
	var pending := data.duplicate(true)
	pending.open_region_count = clampi(count, 1, Regions.rows.size())
	return _commit(pending)


func _advance_region(pending: Dictionary, event: String, target: String) -> String:
	var count := int(pending.open_region_count)
	if not Regions.next_unlocked(count, event, target):
		return ""
	pending.open_region_count = count + 1
	return Regions.rows[count].name_key


func _stock_in(state: Dictionary, id: String) -> int:
	var item: Dictionary = services.get("market", {}).get(id, {})
	var field := "consumables" if item.get("kind", "") == "consumable" else "materials"
	return _count(state.get(field, {}).get(id, 0))


func stock(id: String) -> int:
	return _stock_in(data, id)


func service_quote(action: String, id: String) -> Dictionary:
	var offer := {"status": "invalid", "cost": 0, "materials": {}, "effects": {}}
	if action in ["market_buy", "market_sell", "ready"]:
		var item: Dictionary = services.get("market", {}).get(id, {})
		if item.is_empty():
			return offer
		offer.status = "ok"
		if action == "market_buy":
			offer.cost = _count(item.get("buy", 0))
			if offer.cost <= 0:
				offer.status = "invalid"
			elif _count(data.gold) < offer.cost:
				offer.status = "insufficient_gold"
		else:
			offer.cost = _count(item.get("sell", 0)) if action == "market_sell" else 0
			if action == "ready" and item.get("kind", "") != "consumable":
				offer.status = "invalid"
			elif stock(id) <= 0 or (action == "market_sell" and data.queued_consumable == id and stock(id) <= 1):
				offer.status = "not_owned"
			elif action == "ready" and not str(data.queued_consumable).is_empty():
				offer.status = "ready_done"
		offer.effects = item.get("effects", {}).duplicate(true)
	elif action == "cook":
		var meal: Dictionary = services.get("meals", {}).get(id, {})
		if meal.is_empty():
			return offer
		offer.cost = _count(meal.get("gold_cost", 0))
		offer.materials = meal.get("materials", {}).duplicate(true)
		offer.effects = meal.get("effects", {}).duplicate(true)
		offer.status = "ok"
		if not str(data.queued_meal).is_empty():
			offer.status = "meal_queued"
		elif _count(data.gold) < offer.cost:
			offer.status = "insufficient_gold"
		else:
			for material: String in offer.materials:
				if _count(data.materials.get(material, 0)) < _count(offer.materials[material]):
					offer.status = "insufficient_materials"
					break
	return offer


func service(action: String, id: String) -> bool:
	var offer := service_quote(action, id)
	if offer.status != "ok":
		return false
	var pending := data.duplicate(true)
	if action in ["market_buy", "market_sell"]:
		var field := "consumables" if services.market[id].kind == "consumable" else "materials"
		var direction := 1 if action == "market_buy" else -1
		pending.gold = _count(pending.gold) - direction * int(offer.cost)
		pending[field][id] = _stock_in(pending, id) + direction
	elif action == "ready":
		pending.queued_consumable = id
	elif action == "cook":
		pending.gold = _count(pending.gold) - int(offer.cost)
		for material: String in offer.materials:
			pending.materials[material] = _count(pending.materials.get(material, 0)) - _count(offer.materials[material])
		pending.queued_meal = id
	return _commit(pending)


func consume_prepared(slot := -1) -> Dictionary:
	var meal := str(data.queued_meal) if slot in [-1, 0] else ""
	var tonic := str(data.queued_consumable) if slot in [-1, 1] else ""
	if meal.is_empty() and tonic.is_empty():
		return {}
	var pending := data.duplicate(true)
	var effects := {"meal": {}, "tonic": {}}
	if not meal.is_empty():
		effects.meal = services.meals[meal].effects
		pending.queued_meal = ""
	if not tonic.is_empty():
		effects.tonic = services.market[tonic].get("effects", {})
		pending.consumables[tonic] = _stock_in(pending, tonic) - 1
		pending.queued_consumable = ""
	return effects if _commit(pending) else {}


func accept_hunt(target: String) -> bool:
	if not target.is_empty() and target not in available_hunts():
		return false
	var pending := data.duplicate(false)
	pending.accepted_hunt = target
	return _commit(pending)


func recruit_state(id: String) -> String:
	if id not in RECRUITS:
		return "locked"
	var state: String = data.recruit_quests.get(id, "")
	if id == "lina":
		if state == "active" and stock(CAMPFIRE_MEAT) > 0:
			return "ready"
		if state.is_empty() and _count(data.codex_kills.get(boss_id)) == 0:
			return "locked"
	return "available" if state.is_empty() else state


func accept_recruit(id: String) -> bool:
	if recruit_state(id) != "available":
		return false
	var pending := data.duplicate(true)
	pending.recruit_quests[id] = "active"
	return _commit(pending)


func finish_recruit(id: String) -> bool:
	if recruit_state(id) != "ready":
		return false
	var pending := data.duplicate(true)
	if id == "lina":
		pending.materials[CAMPFIRE_MEAT] = stock(CAMPFIRE_MEAT) - 1
	pending.recruit_quests[id] = "complete"
	pending.dialogue_history["recruit_" + id + "_done"] = -1
	return _commit(pending)


func record_dialogue(id: String, choice: int, hunt_id: String, facility_greeting := "") -> bool:
	if data.dialogue_history.has(id):
		return true
	var pending := data.duplicate(true)
	pending.dialogue_history[id] = choice
	if not hunt_id.is_empty() and hunt_id not in pending.heard_hunts:
		pending.heard_hunts.append(hunt_id)
	if facility_greeting in FACILITIES:
		pending.facility_greetings_seen[facility_greeting] = true
	return _commit(pending)


func available_hunts() -> Array:
	var hunts := []
	for index in playable_region_count():
		for target in Regions.rows[index].hunt_targets:
			if target not in hunts:
				hunts.append(target)
	return hunts


func pick_hunt() -> String:
	var accepted := str(data.accepted_hunt)
	return accepted if accepted in available_hunts() else str(Regions.rows[playable_region_count() - 1].hunt_targets.back())


func migrate_run_save() -> bool:
	if data.get("run_save_version") == RUN_SAVE_VERSION:
		return not _growth_refund_pending or _commit(data)
	if not has_save():
		return true
	var old := expedition_checkpoint()
	var pending := data.duplicate(true)
	if old.get("version") in [1, 2, 3]:
		if not pending.has("difficulty"):
			pending.difficulty = normalize_difficulty(old.get("difficulty", "normal"))
		var world = old.get("game")
		# A current legacy checkpoint holds loot and codex entries that were
		# still waiting for settlement. Stale snapshots have already been paid.
		if old.get("settled") == settled_expeditions() and world is Dictionary:
			var held = world.get("inventory")
			if held is Dictionary:
				for id in held:
					var amount := _count(held[id])
					if id is String and amount > 0:
						pending.materials[id] = _count(pending.materials.get(id)) + amount
						pending.discovered_materials[id] = true
			var records = world.get("run_kills")
			if records is Dictionary:
				for id in records:
					var amount := _count(records[id])
					if id is String and amount > 0:
						var key := codex_key(id)
						pending.codex_kills[key] = _count(pending.codex_kills.get(key)) + amount
						_advance_region(pending, "boss_kill", key)
			pending.gold += maxi(0, _count(world.get("run_gold")) - _count(world.get("spent_gold")))
	pending.erase(CHECKPOINT_KEY)
	pending.erase("town_night")
	pending.run_save_version = RUN_SAVE_VERSION
	return _commit(pending)


func store_run_rewards(gold: int, collected: Dictionary, defeated: Dictionary, training_done := false) -> bool:
	if gold == 0 and collected.is_empty() and defeated.is_empty():
		return true
	var pending := data.duplicate(false)
	pending.gold = _count(data.gold) + gold
	if pending.gold < 0:
		return false
	pending.materials = data.materials.duplicate()
	pending.discovered_materials = data.discovered_materials.duplicate()
	for id in collected:
		pending.materials[id] = _count(data.materials.get(id)) + _count(collected[id])
		pending.discovered_materials[id] = true
	pending.codex_kills = data.codex_kills.duplicate()
	for id in defeated:
		var key := codex_key(id)
		pending.codex_kills[key] = _count(pending.codex_kills.get(key)) + _count(defeated[id])
		_advance_region(pending, "boss_kill", id)
		if key == boss_id and pending.codex_kills[key] > 0 and data.borg_ending.is_empty():
			pending.borg_ending = "dawn"
	if training_done and _count(defeated.get(TRAINING_TARGET)) > 0 and recruit_state("valen") == "active":
		pending.recruit_quests = data.recruit_quests.duplicate()
		pending.recruit_quests.valen = "ready"
	pending.run_save_version = RUN_SAVE_VERSION
	return _commit(pending)


func complete_run(lost: bool, stage: String) -> bool:
	var pending := data.duplicate(true)
	pending.settled_expeditions = mini(settled_expeditions(), 2147483646) + 1
	pending.first_expedition_settled = true
	pending.lost_previous_run = lost
	pending.has_fallen = data.has_fallen or lost
	pending.run_save_version = RUN_SAVE_VERSION
	pending.erase(CHECKPOINT_KEY)
	# D16: the wallet belongs to this run. Reset in the same durable
	# transaction as the receipt and checkpoint removal, never before it.
	if lost:
		pending.gold = 0
	else:
		_advance_region(pending, "expedition_clear", stage)
	return _commit(pending)


func set_tutorial_seen() -> bool:
	var pending := data.duplicate(true)
	pending.seen_village_tutorial = true
	return _commit(pending)


func money_grant() -> bool:
	# Explicit QA button; never invoked by load or by a purchase.
	var pending := data.duplicate(true)
	pending.gold = _count(pending.gold) + 5000
	for material: String in pending.materials:
		pending.materials[material] = _count(pending.materials[material]) + 50
	return _commit(pending)


func gross_gold(elapsed: float) -> int:
	if not is_finite(elapsed) or elapsed <= 0.0:
		return 0
	var curve: Dictionary = catalog.get("economy", {}).get("gold_per_run", {})
	# A live boss can extend the hunt past 600s. Preserve the existing overtime payout.
	var points := [Vector2(0, 0), Vector2(300, _count(curve.get("death_300s_gross", 0))),
		Vector2(600, _count(curve.get("death_600s_gross", 0))),
		Vector2(900, _count(curve.get("clear_600s_total", 0)))]
	for index in range(1, points.size()):
		if elapsed <= points[index].x:
			var a: Vector2 = points[index - 1]
			var b: Vector2 = points[index]
			return int(floor(lerpf(a.y, b.y, (elapsed - a.x) / (b.x - a.x))))
	return int(points[-1].y)


# Older saves used the previous boss prefix or stored part IDs without a boss.
func codex_key(id: String) -> String:
	if id == "sylvanor":
		return boss_id
	if id.begins_with("sylvanor_"):
		return boss_id + "_" + id.trim_prefix("sylvanor_")
	if id in boss_part_ids or id == "briar_vine_tail":
		return boss_id + "_" + id
	return id


func settled_expeditions() -> int:
	return maxi(int(data.settled_expeditions), int(data.first_expedition_settled))


func _normalize(saved: Dictionary, loading_save := false) -> Dictionary:
	var result := saved.duplicate(true)
	result.player_name = normalize_player_name(saved.get("player_name"))
	var legacy_greetings := loading_save and not saved.has("facility_greetings_seen")
	var greetings: Variant = saved.get("facility_greetings_seen")
	result.facility_greetings_seen = {}
	for place: String in FACILITIES:
		if legacy_greetings or (greetings is Dictionary and greetings.get(place) == true):
			result.facility_greetings_seen[place] = true
	var auto_blade = saved.get("auto_blade_enabled", true)
	result.auto_blade_enabled = auto_blade if auto_blade is bool else true
	result.camera_distance = normalize_camera_distance(saved.get("camera_distance"))
	for key: String in IMPACT_OPTIONS:
		var enabled: Variant = saved.get(key)
		result[key] = enabled if enabled is bool else IMPACT_OPTIONS[key]
	result.gold = _count(saved.get("gold", 0))
	var legacy: Variant = result.get("port_growth")
	result.erase("port_growth")
	if legacy is Dictionary:
		for id: String in OLD_GROWTH_PRICES:
			var prices: Array = OLD_GROWTH_PRICES[id]
			for i in mini(_count(legacy.get(id)), prices.size()):
				result.gold += prices[i]
	if saved.has("run_save_version"):
		result.run_save_version = _count(saved.run_save_version)
	result.materials = {}
	result.borg_blueprints = {}
	var blueprints: Variant = saved.get("borg_blueprints", {})
	if blueprints is Dictionary:
		for id: String in Slice.DATA.data.pool.blueprints:
			if blueprints.get(id) == true:
				result.borg_blueprints[id] = true
	var discoveries = saved.get("discovered_materials", {})
	result.discovered_materials = discoveries.duplicate() if discoveries is Dictionary else {}
	var inventory: Dictionary = saved.get("materials", {}) if saved.get("materials") is Dictionary else {}
	for row: Dictionary in catalog.get("materials", []):
		result.materials[str(row.id)] = _count(inventory.get(str(row.id), 0))
		if not saved.has("discovered_materials") and result.materials[str(row.id)] > 0:
			result.discovered_materials[str(row.id)] = true
	for id in inventory:
		if id is String and not result.materials.has(id) and _count(inventory[id]) > 0:
			result.materials[id] = _count(inventory[id])
	for kind: String in LEVEL_FIELDS:
		if kind == "blueprints":
			continue
		var field: String = LEVEL_FIELDS[kind]
		var previous: Dictionary = saved.get(field, {}) if saved.get(field) is Dictionary else {}
		result[field] = {}
		for id: String in recipes[kind]:
			result[field][id] = clampi(_count(previous.get(id, 0)), 0, recipes[kind][id].size())
	result.consumables = {}
	var supplies: Dictionary = saved.get("consumables", {}) if saved.get("consumables") is Dictionary else {}
	for id: String in services.get("market", {}):
		if services.market[id].kind == "consumable":
			result.consumables[id] = _count(supplies.get(id, 0))
	var meal = saved.get("queued_meal", "")
	result.queued_meal = meal if meal is String and services.get("meals", {}).has(meal) else ""
	var tonic = saved.get("queued_consumable", "")
	result.queued_consumable = tonic if tonic is String and _stock_in(result, tonic) > 0 and result.consumables.has(tonic) else ""
	result.codex_kills = {}
	if saved.get("codex_kills") is Dictionary:
		for id in saved.codex_kills:
			if id is String:
				var key := codex_key(id)
				result.codex_kills[key] = _count(result.codex_kills.get(key, 0)) + _count(saved.codex_kills[id])
	var migrated := 1
	if not saved.has("open_region_count") and _count(result.codex_kills.get(boss_id)) > 0 and Regions.next_unlocked(1, "boss_kill", boss_id):
		migrated = 2
	result.open_region_count = clampi(_count(saved.get("open_region_count", migrated)), 1, Regions.rows.size())
	result.dialogue_history = {}
	if saved.get("dialogue_history") is Dictionary:
		for id in saved.dialogue_history:
			var choice: Variant = saved.dialogue_history[id]
			if id is String and (choice is int or choice is float) and choice >= -1 \
					and choice <= 2147483647 and choice == floor(choice):
				result.dialogue_history[id] = int(choice)
	result.heard_hunts = []
	if saved.get("heard_hunts") is Array:
		for hunt_id in saved.heard_hunts:
			if hunt_id is String and not hunt_id.is_empty():
				var canonical_id := codex_key(hunt_id)
				if canonical_id not in result.heard_hunts:
					result.heard_hunts.append(canonical_id)
				if not result.dialogue_history.has("after_" + canonical_id):
					result.dialogue_history["after_" + canonical_id] = -1
	result.recruit_quests = {}
	var recruit_quests: Variant = saved.get("recruit_quests")
	if recruit_quests is Dictionary:
		for id: String in RECRUITS:
			var state: Variant = recruit_quests.get(id)
			if state in ["active", "complete"] or (id == "valen" and state == "ready"):
				result.recruit_quests[id] = state
	result.borg_intro_seen = saved.get("borg_intro_seen") == true or _count(result.codex_kills.get(boss_id)) > 0
	for part_id in boss_part_ids:
		if _count(result.codex_kills.get(codex_key(part_id))) > 0:
			result.borg_intro_seen = true
			break
	var ending: Variant = saved.get("borg_ending", "")
	result.borg_ending = ending if ending in ["dawn", "complete"] else ""
	if not saved.has("borg_ending") and loading_save and _count(result.codex_kills.get(boss_id)) > 0 \
			and (result.discovered_materials.has(CAMPFIRE_MEAT) or result.dialogue_history.has("recruit_lina_done")):
		result.borg_ending = "dawn"
	result.accepted_hunt = str(saved.get("accepted_hunt", ""))
	result.lost_previous_run = saved.get("lost_previous_run", false) == true
	result.has_fallen = saved.get("has_fallen", result.lost_previous_run) == true
	result.seen_village_tutorial = saved.get("seen_village_tutorial", false) == true
	var receipt = saved.get("first_expedition_settled", false)
	# Old saves only report whether at least one expedition was settled.
	result.settled_expeditions = maxi(_count(saved.get("settled_expeditions", 0)), int(receipt is bool and receipt))
	result.first_expedition_settled = result.settled_expeditions > 0
	if saved.has("difficulty") or saved.has("difficulty_id"):
		result.difficulty = normalize_difficulty(saved.get("difficulty", saved.get("difficulty_id")))
		result.erase("difficulty_id")
	return result


func _count(value: Variant) -> int:
	if value is int:
		return maxi(0, value)
	if value is float and is_finite(value):
		return int(clampf(floor(value), 0.0, 2147483647.0))
	return 0


func _read_dictionary(path: String) -> Dictionary:
	_read_ok = false
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var json := JSON.new()
	var error := json.parse(file.get_as_text())
	file.close()
	if error != OK or not json.data is Dictionary:
		return {}
	_read_ok = true
	return json.data


func _commit(pending: Dictionary) -> bool:
	if _saving or _load_blocked or catalog.is_empty() or not OS.is_userfs_persistent():
		return false
	_saving = true
	var temp_path := _path + ".tmp"
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		_saving = false
		return false
	var serialized := JSON.stringify(pending, "\t")
	file.store_string(serialized)
	file.flush()
	var write_error := file.get_error()
	file.close()
	# Validate the complete write before atomically replacing the previous save.
	_read_dictionary(temp_path)
	# Parsed JSON numbers are floats, so nested Dictionary equality rejects ints.
	if write_error != OK or not _read_ok or FileAccess.get_file_as_string(temp_path) != serialized:
		_saving = false
		return false
	var renamed := DirAccess.rename_absolute(ProjectSettings.globalize_path(temp_path), ProjectSettings.globalize_path(_path))
	if renamed != OK:
		_saving = false
		return false
	data = pending
	_growth_refund_pending = false
	_loaded = true
	_saving = false
	_sync_web()
	return true


func _sync_web() -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.force_fs_sync()

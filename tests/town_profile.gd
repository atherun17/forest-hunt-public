extends SceneTree
const PROFILE = preload("res://village_profile.gd")
const Scratch = preload("town_test_paths.gd")
var scratch: String = Scratch.create("town_profile")
var assertions := 0
var failures: Array = []

func check(ok: bool, message: String) -> void:
	assertions += 1
	print(("PASS " if ok else "FAIL ") + message)
	if not ok:
		failures.append(message)

func fresh(id: String):
	var path = scratch + "profile-" + id + ".json"
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	return PROFILE.new(path)

func recipe_matches(offer: Dictionary, expected: Dictionary) -> bool:
	if offer.materials.size() != expected.size():
		return false
	for id: String in expected:
		if offer.materials.get(id, -1) != expected[id]:
			return false
	return true

func write(path: String, value: String) -> void:
	var f = FileAccess.open(path, FileAccess.WRITE)
	f.store_string(value)
	f.close()

func rich(p) -> void:
	p.data.gold = 10000
	for id in p.data.materials:
		p.data.materials[id] = 100

func _initialize() -> void:
	var p = fresh("new")
	var ids: Array = []
	for place in p.services.places:
		ids.append(place.id)
	check(ids == ["market","forge","guild","inn","hearth"], "five ordered service places")
	check(p.services.stages.size() == 3 and p.services.stages[1].unlock == {"event": "boss_kill", "target": "borg"}
		and p.services.stages[2].unlock == {"event": "boss_kill", "target": "mirage"}, "data specifies both region unlocks")
	check(p.stage_available("meadow"), "meadow stage playable")
	check(not p.stage_available("reedwood") and not p.stage_available("citadel") and not p.stage_available("unknown"), "service denies locked and unknown stages")
	check(not p.accept_hunt("mirage") and not p.stage_available("reedwood"), "cannot skip the meadow boss")
	check(not p.data.has("port_growth") and p.data.borg_blueprints.is_empty() and p.data.queued_meal == "" and p.data.queued_consumable == "" and p.stock("trail_tonic") == 0, "new profile initializes blueprints, supplies and queues")
	var before: Dictionary = p.data.duplicate(true)
	check(not p.service("market_buy", "slime_gel") and p.data == before, "market denies unfunded buy without mutation")
	check(not p.service("market_sell", "slime_gel") and p.data == before, "market denies unowned sale without mutation")
	check(not p.service("market_buy", "unknown") and not p.service("unknown", "slime_gel") and p.data == before, "unknown item and operation rejected")
	check(not p.service("ready", "slime_gel") and not p.service("ready", "trail_tonic"), "only owned usable consumable can be readied")
	check(not p.accept_hunt("ark_04") and p.data == before, "invalid departure is atomic")
	check(p.accept_hunt("borg"), "valid training quest can be accepted")
	check(p.consume_prepared().is_empty(), "empty expedition adds no invented stats")
	rich(p)
	for id in p.services.market:
		var item: Dictionary = p.services.market[id]
		check(item.buy > item.sell and item.sell > 0, "buy-sell prices resist arbitrage " + id)
	var gold = p.data.gold
	var gel = p.stock("slime_gel")
	check(p.service("market_buy", "slime_gel") and p.data.gold == gold - 8 and p.stock("slime_gel") == gel + 1, "material buy saves exact gold and inventory")
	check(p.service("market_sell", "slime_gel") and p.data.gold == gold - 6 and p.stock("slime_gel") == gel, "material sell saves exact proceeds and inventory")
	var loaded = PROFILE.new(p._path)
	check(loaded.data == p.data, "market trade survives reopening")
	gold = p.data.gold
	check(p.service("market_buy", "trail_tonic") and p.stock("trail_tonic") == 1 and p.data.gold == gold - 30, "buy usable tonic into separate saved inventory")
	check(p.service("ready", "trail_tonic") and p.data.queued_consumable == "trail_tonic" and p.stock("trail_tonic") == 1, "ready tonic reserves but does not consume before departure")
	before = p.data.duplicate(true)
	check(not p.service("ready", "trail_tonic") and p.data == before, "cannot ready a second tonic over existing one")
	check(not p.service("market_sell", "trail_tonic") and p.data == before, "cannot sell last reserved tonic")
	check(p.service("market_buy", "trail_tonic") and p.service("market_sell", "trail_tonic") and p.stock("trail_tonic") == 1, "can sell spare tonic without selling reservation")
	check(not p.service("cook", "unknown"), "unknown recipe rejected")
	p.data.materials.wardens_vine_tail = 0
	before = p.data.duplicate(true)
	check(not p.service("cook", "hunter_stew") and p.data == before, "missing hunting materials do not partially charge meal")
	p.data.materials.wardens_vine_tail = 100
	var meat = p.stock("wardens_vine_tail")
	check(p.service("cook", "hunter_stew") and p.data.queued_meal == "hunter_stew" and p.stock("wardens_vine_tail") == meat - 1, "cooking consumes exact hunting ingredients and saves queued meal")
	before = p.data.duplicate(true)
	check(not p.service("cook", "hunter_stew") and p.data == before, "one queued meal cannot be overwritten or charged twice")
	loaded = PROFILE.new(p._path)
	check(loaded.data.queued_meal == "hunter_stew" and loaded.data.queued_consumable == "trail_tonic", "meal and tonic preparation survive reload")
	before = loaded.data.duplicate(true)
	check(not loaded.accept_hunt("mirage") and loaded.data == before, "locked departure preserves prepared supplies")
	var run: Dictionary = loaded.consume_prepared()
	check(is_equal_approx(float(run.meal.max_hp_flat + run.tonic.max_hp_flat),40.0) and is_equal_approx(float(run.meal.armor_flat),1.0), "valid departure returns combined meal and tonic stat modifiers")
	check(loaded.data.queued_meal == "" and loaded.data.queued_consumable == "" and loaded.stock("trail_tonic") == 0, "departure atomically clears both queues and consumes one tonic")
	check(PROFILE.new(p._path).data == loaded.data, "consumed preparation saved to disk")
	check(loaded.consume_prepared().is_empty(), "preparation applies to exactly one next expedition")
	p = fresh("blueprints")
	p.data.materials.slime_gel = 5
	before = p.data.duplicate(true)
	check(not p.buy("blueprints", "bp_volley") and p.data == before, "insufficient blueprint materials leave wallet unchanged")
	p.data.materials.slime_gel = 6
	var offer: Dictionary = p.quote("blueprints", "bp_volley")
	check(offer.status == "ok" and offer.cost == 0 and recipe_matches(offer, {"slime_gel":6}), "zero-gold blueprint quote has exact material cost")
	check(p.buy("blueprints", "bp_volley") and p.data.gold == 0 and p.stock("slime_gel") == 0, "zero-gold blueprint purchase spends only materials")
	check(p.level_of("blueprints", "bp_volley") == 1 and PROFILE.new(p._path).data.borg_blueprints.get("bp_volley") == true, "blueprint survives reload")
	before = p.data.duplicate(true)
	check(not p.buy("blueprints", "bp_volley") and p.data == before, "duplicate blueprint purchase is rejected atomically")
	check(not p.buy("growth", "sword") and not p.services.has("growth"), "retired growth cannot be purchased")
	check(p.globals().get("damage_multiplier_add", 0) == 0 and p.globals().get("cooldown_reduction_add", 0) == 0, "blueprints grant no permanent numeric bonuses")
	p = fresh("legacy")
	var legacy = {"gold":700,"port_growth":{"sword":1,"bracelet":2},"materials":{"boar_tusk":9,"slime_gel":22},"weapon_tiers":{"moonlight_slash":2},"armor_grades":{"body":1},"facility_levels":{"blacksmith":2},"codex_kills":{"charging_stag":17},"seen_village_tutorial":true,"custom_legacy_flag":"keep"}
	write(p._path, JSON.stringify(legacy))
	p = PROFILE.new(p._path)
	check(p.data.gold == 1020 and p.stock("boar_tusk") == 9 and p.stock("slime_gel") == 22, "legacy growth refunded as gold without losing materials")
	check(p.level_of("weapons","moonlight_slash") == 2 and p.level_of("armors","body") == 1 and p.level_of("facilities","blacksmith") == 2, "legacy gear and facility levels preserved")
	check(p.data.codex_kills.charging_stag == 17 and p.data.seen_village_tutorial and p.data.custom_legacy_flag == "keep", "legacy kill tutorial and unknown metadata preserved")
	check(not p.data.has("port_growth") and p.data.queued_meal == "" and p.stock("trail_tonic") == 0, "legacy saves remove retired growth and initialize supplies")
	check(p.migrate_run_save() and PROFILE.new(p._path).data.gold == 1020 and not PROFILE.new(p._path).data.has("port_growth"), "refund commits once across reload")
	var normalized: Dictionary = p._normalize({"port_growth":{"sword":99,"bracelet":-7},"consumables":{"trail_tonic":-3},"queued_meal":42,"queued_consumable":"trail_tonic"})
	check(not normalized.has("port_growth") and normalized.gold == 520 and normalized.consumables.trail_tonic == 0, "malformed growth clamped to historical refundable tiers")
	check(normalized.queued_meal == "" and normalized.queued_consumable == "", "invalid recipe and unowned consumable queues cleared on load")
	p = fresh("settlement")
	check(p.store_run_rewards(560, {"boar_tusk": 4}, {}) and p.complete_run(true, "meadow")
		and p.data.gold == 0 and p.stock("boar_tusk") == 4, "Game over clears gold and keeps collected materials")
	check(recipe_matches(p.quote("facilities", "alchemy_lab"), {"slime_gel": 15, "briar_fang": 12}), "alchemy lab first recipe uses field drops")
	check(recipe_matches(p.quote("facilities", "rune_altar"), {"slime_gel": 15, "briar_fang": 10}), "altar first recipe uses field drops")
	check(recipe_matches(p.quote("blueprints", "bp_volley"), {"slime_gel": 6}), "volley blueprint uses field drops")
	var targets: Dictionary = p.catalog.economy.progression_targets
	check(targets.expected_first_boss_clear_run_min == 3 and targets.expected_first_boss_clear_run_max == 5, "first clear target is runs three through five")
	check(p.store_run_rewards(560, {}, {}) and p.store_run_rewards(-14, {}, {}) and p.data.gold == 546, "Rerolls spend listed gold immediately in the new run")
	p = fresh("failure")
	rich(p)
	p.service("market_buy","trail_tonic")
	p.service("ready","trail_tonic")
	p.service("cook","hunter_stew")
	before = p.data.duplicate(true)
	var path: String = p._path
	var disk := FileAccess.get_file_as_string(path)
	write(scratch + "file-not-directory", "blocked")
	p._path = scratch + "file-not-directory/fail.json"
	check(p.consume_prepared().is_empty() and p.data == before, "save failure does not consume meal or tonic")
	check(not p.service("market_buy", "boar_tusk") and p.data == before, "save failure rolls back material buy")
	check(not p.service("market_sell", "slime_gel") and p.data == before, "save failure rolls back sale and proceeds")
	check(not p.buy("blueprints", "bp_volley") and p.data == before, "save failure rolls back blueprint purchase")
	check(FileAccess.get_file_as_string(path) == disk, "failed transaction leaves prior on-disk save unchanged")
	p._path = path
	check(not p.consume_prepared().is_empty(), "same prepared run can depart after storage restored")
	write(scratch + "profile-corrupt.json", "{broken")
	p = PROFILE.new(scratch + "profile-corrupt.json")
	before = p.data.duplicate(true)
	check(p.consume_prepared().is_empty() and p.data == before, "corrupt legacy save blocks departure commit")
	check(FileAccess.get_file_as_string(p._path) == "{broken", "corrupt save never overwritten")
	print("RESULT new_profile_assertions=%d failures=%d" % [assertions, failures.size()])
	Scratch.clear(scratch)
	quit(0 if failures.is_empty() else 1)

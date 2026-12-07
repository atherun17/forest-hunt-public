extends RefCounted

const SLOT_COUNT := 2
var catalog: Dictionary
var unlock_levels: Array
var equipped: Array[String] = []
var remaining := [0.0, 0.0]
var casts := 0
var pending := [false, false]


func offer(level: int, rng: RandomNumberGenerator) -> String:
	if equipped.size() >= SLOT_COUNT or level < int(unlock_levels[equipped.size()]):
		return ""
	var candidates := catalog.keys()
	for id in equipped:
		candidates.erase(id)
	return candidates[rng.randi_range(0, candidates.size() - 1)]


func acquire(id: String) -> void:
	if catalog.has(id) and id not in equipped and equipped.size() < SLOT_COUNT:
		equipped.append(id)


func slot(index: int) -> Dictionary:
	return {} if index < 0 or index >= equipped.size() else catalog[equipped[index]]


func request(index: int) -> void:
	if index >= 0 and index < equipped.size() and remaining[index] <= 0.0:
		pending[index] = true


func clear_input() -> void:
	pending.fill(false)


func step(game, delta: float) -> void:
	for index in equipped.size():
		remaining[index] = maxf(0.0, float(remaining[index]) - delta)
		if not pending[index]:
			continue
		pending[index] = false
		if game.hero_downed():
			continue
		var row := slot(index)
		remaining[index] = float(row.cooldown_sec)
		casts += 1
		game.combat.special_cut(game, row)
		game.record_event("special_cast", equipped[index])


func checkpoint_state() -> Dictionary:
	var cooldowns := {}
	for index in equipped.size():
		cooldowns[equipped[index]] = remaining[index]
	return {"equipped": equipped.duplicate(), "cooldowns": cooldowns, "casts": casts}


func restore(state: Dictionary) -> void:
	equipped.clear()
	remaining.fill(0.0)
	clear_input()
	var saved_casts: Variant = state.get("casts", 0)
	casts = maxi(0, int(saved_casts)) if saved_casts is int else 0
	var saved: Variant = state.get("equipped", [])
	var cooldowns: Variant = state.get("cooldowns", {})
	if not saved is Array or not cooldowns is Dictionary:
		return
	for id in saved:
		if id is String:
			acquire(id)
	for index in equipped.size():
		var value: Variant = cooldowns.get(equipped[index], 0.0)
		if (value is float or value is int) and is_finite(value):
			remaining[index] = clampf(float(value), 0.0, float(slot(index).cooldown_sec))

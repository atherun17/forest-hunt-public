extends RefCounted
## Loaded by the progression runner only in the isolated measurement snapshot.

var game: WeakRef
var actors: Array = []
var levels: Array = []
var events: Array = []
var suspended: Dictionary = {}


func _init(host) -> void:
	game = weakref(host)


func times() -> Array:
	var host = game.get_ref()
	return [roundf(host.clock * 1000000.0) / 1000000.0,
		roundf(host.elapsed * 1000000.0) / 1000000.0, host.sim_tick]


func spawn(enemy, category: String, id: String) -> void:
	var row := {"id": actors.size() + 1, "kind": id, "category": category,
		"spawn": times(), "wave": 0, "hits": []}
	actors.append(row)
	enemy.set_meta(&"curve_actor", row)


func suspend_site(enemy) -> void:
	suspended[Vector2i(enemy.creep, enemy.member)] = enemy.get_meta(&"curve_actor")


func resume_site(enemy) -> void:
	var key := Vector2i(enemy.creep, enemy.member)
	if not suspended.has(key):
		# A restored checkpoint can contain actors from a prior process.
		enemy.get_meta(&"curve_actor").history_partial = true
		return
	var row: Dictionary = suspended[key]
	suspended.erase(key)
	assert(actors[-1] == enemy.get_meta(&"curve_actor"))
	actors.pop_back()
	if not row.has("resumed"):
		row.resumed = []
	row.resumed.append(times())
	enemy.set_meta(&"curve_actor", row)


func hit(enemy, source: String, before: float, after: float) -> void:
	# Breaking a part removes its "boss" group before this observer runs.
	var target = enemy.body if enemy.kind == "part" else enemy
	var row: Dictionary = target.get_meta(&"curve_actor")
	var core_hit: bool = target == enemy
	if row.category in ["ordinary", "elite"]:
		row.wave = enemy.raid_wave
		row.reinforced_tier = enemy.reinforced_tier
	if not row.has("first_hp") and core_hit:
		row.first_hp = before
	var stamp := times()
	row.hits.append(stamp + [source, before, after, "" if core_hit else enemy.id])
	if core_hit and after <= 0.0:
		row.defeat = stamp


func level_up() -> void:
	var host = game.get_ref()
	levels.append({"level": host.level, "time": times()})


func event(kind: String, id: String) -> void:
	if kind in ["mini_spawn", "named_wake", "named_raid", "mini_kill", "boss_spawn",
			"prey_flee", "prey_resume", "phase_2", "part_break", "boss_kill", "hero_revived"]:
		events.append({"kind": kind, "id": id, "time": times()})


func result() -> Dictionary:
	return {"actors": actors, "level_ups": levels, "events": events, "end": times(),
		"timestamp_fields": ["expedition_s", "battle_s", "pilot_tick"],
		"hit_fields": ["expedition_s", "battle_s", "pilot_tick", "source", "hp_before", "hp_after", "boss_part"]}

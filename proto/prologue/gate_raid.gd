extends RefCounted
## TUT-PLAY-5: two short waves on the existing tutorial battle runner.
## The scene owns movement, rendering and input; this owns enemy IDs and clear
## conditions. No separate player, XP, card or artifact state is created.

signal spawned(id: int, position: Vector2)
signal defeated(id: int)
signal wave_started(number: int)
signal completed

const Runner := preload("res://mb/effect_runner.gd")
const WOLF := preload("res://data/enemies.json").data.briar_wolf
const WAVE_OFFSETS := [
	[Vector2(1.8, -1.15), Vector2(-1.8, 1.15)],
	[Vector2(1.8, 1.15), Vector2(-1.8, -1.15)],
]
const REST_SECONDS := 0.8
const MIN_GAP := 1.7
const HP_SCALE := 1.0 / 3.0

enum Phase { IDLE, FIGHT, REST, CLEAR, BLOCKED }

var phase := Phase.IDLE
var wave := 0
var alive: Array[int] = []
var failure := ""
var _runner: Runner
var _owner := 0
var _center := Vector2.ZERO
var _fit := Callable()
var _next_id := 200
var _rest := 0.0
var _retryable := false


## fit_spawn(requested, radius) must return a collision-checked world XZ
## position, or null when the scene cannot place the enemy safely.
## The boss's actual reward must already be equipped on this same runner.
func start(battle: Runner, owner: int, center: Vector2, fit_spawn: Callable) -> bool:
	if phase != Phase.IDLE:
		return false
	if battle == null or not battle.actors.has(owner) or not center.is_finite() or not fit_spawn.is_valid():
		return false
	var build: Dictionary = battle.actions.checkpoint(owner)
	if not battle.actions.has_spec(owner, "0") or build.get("cards", {}).is_empty():
		return false
	var items: Array = build.get("artifacts", [])
	if not items.any(func(item: Variant) -> bool: return item is Dictionary and not item.get("instance", "").is_empty()):
		return false
	_runner = battle
	_owner = owner
	_center = center
	_fit = fit_spawn
	return _spawn_wave()


func _spawn_wave() -> bool:
	# Check every placement before creating any actor.
	var positions: Array[Vector2] = []
	var hero: Vector2 = _runner.actors[_owner].position
	for offset: Vector2 in WAVE_OFFSETS[wave]:
		var candidate: Variant = _fit.call(_center + offset, MIN_GAP * 0.5)
		if not candidate is Vector2 or not candidate.is_finite():
			return _block("no safe wave spawn", true)
		if candidate.distance_to(hero) < MIN_GAP:
			return _block("spawn intersects hero", true)
		for existing: Vector2 in positions:
			if candidate.distance_to(existing) < MIN_GAP:
				return _block("spawn intersects another wolf", true)
		for id: int in _runner.actors:
			if id == _owner or float(_runner.actors[id].hp) <= 0.0:
				continue
			var occupied: Vector2 = _runner.actors[id].position
			if candidate.distance_to(occupied) < MIN_GAP:
				return _block("spawn intersects another living actor", true)
		positions.append(candidate)
	failure = ""
	_retryable = false
	phase = Phase.FIGHT
	var hp := ceilf(float(WOLF.hp) * HP_SCALE)
	for at: Vector2 in positions:
		while _runner.actors.has(_next_id):
			_next_id += 1
		var id := _next_id
		_next_id += 1
		_runner.add_actor(id, {"team": 2, "position": at, "hp": hp, "xp": 0,
			"stats": {"max_hp": hp, "move_speed": float(WOLF.move_speed_mps)}})
		alive.append(id)
		spawned.emit(id, at)
	wave_started.emit(wave + 1)
	return true


## Call after the shared runner's update, never inside a damage callback.
## Removing or hiding a live enemy must not count as a victory.
func step(delta: float) -> void:
	if phase not in [Phase.FIGHT, Phase.REST]:
		return
	if not _runner.actors.has(_owner) or float(_runner.actors[_owner].hp) <= 0.0:
		_block("hero unavailable")
		return
	if phase == Phase.REST:
		_rest -= maxf(0.0, delta)
		if _rest <= 0.0:
			wave += 1
			_spawn_wave()
		return
	for id: int in alive.duplicate():
		if not _runner.actors.has(id):
			_block("live raid actor removed")
			return
		if float(_runner.actors[id].hp) > 0.0:
			continue
		alive.erase(id)
		defeated.emit(id)
		_runner.remove_actor(id)
	if not alive.is_empty():
		return
	if wave + 1 == WAVE_OFFSETS.size():
		phase = Phase.CLEAR
		completed.emit()
	else:
		phase = Phase.REST
		_rest = REST_SECONDS


## A scene may retry a placement failure after the player or companion moves.
## Never recover a deleted actor or a lost hero by silently respawning a wave.
func retry_spawn() -> bool:
	if phase != Phase.BLOCKED or not _retryable or not alive.is_empty():
		return false
	if not _runner.actors.has(_owner) or float(_runner.actors[_owner].hp) <= 0.0:
		return _block("hero unavailable")
	return _spawn_wave()


func _block(reason: String, can_retry := false) -> bool:
	_retryable = can_retry
	failure = reason
	phase = Phase.BLOCKED
	return false


## Scene teardown/retry must discard only this encounter's actors.
func cancel() -> void:
	if _runner != null:
		for id: int in alive:
			if _runner.actors.has(id):
				_runner.remove_actor(id)
	alive.clear()
	phase = Phase.IDLE
	wave = 0
	failure = ""
	_runner = null
	_fit = Callable()
	_rest = 0.0
	_retryable = false
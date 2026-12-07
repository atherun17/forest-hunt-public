extends RefCounted
## Versioned, node-free state for a single active expedition in a village save.

const Waves := preload("res://waves.gd")
const FieldMap := preload("res://field_map.gd")
const VERSION := 4
const GAME_FIELDS := ["elapsed", "hp", "hearth_respawn_at", "heading", "_hurt_invulnerability",
	"slow_remaining", "slow_multiplier", "level", "xp", "kills", "levels", "xp_remainder", "blade_xp_remainder",
	"fragment_remainder", "inventory", "run_kills", "run_gold", "bonus_gold", "free_rerolls", "paid_rerolls",
	"spent_gold", "revives_left", "awaken_unlocked", "recall_cast", "recall_cooldown",
	"hunt_day", "hunt_complete", "hunted", "first_acquisitions", "meal_effects", "meal_expires_at"]
const WAVE_FIELDS := ["wave", "real_time", "burst_left", "burst_gate",
	"burst_interval", "burst_timer", "burst_weights", "reinforce_tier", "wave5_elites",
	"pending_raids", "salaries_paid", "last_salary"]
const ENEMY_FIELDS := ["spawn_in", "seg_index", "rush_gate", "rush_in", "elites_done", "serial", "segment_spawns",
	"dash_locked", "creep_alive", "creep_due", "creep_opened", "creep_opened_at", "active_outer", "sleeping_members",
	"announced_dens", "wild_charge", "now"]
const CAMP_FIELDS := ["hp", "clock", "hit_at", "hits"]
const AWAKEN_FIELDS := ["rage", "active_left", "casts"]
const COMBAT_FIELDS := ["blade_in", "slash_in", "orbit_in", "cooldown_durations"]
const MAGIC_FIELDS := ["lightning_in", "whip_in", "flame_in"]


static func _read(object, fields: Array) -> Dictionary:
	var state := {}
	for key in fields:
		state[key] = object.get(key)
	return state


static func _write(object, state: Dictionary, fields: Array) -> void:
	for key in fields:
		object.set(key, state[key])


static func capture(game, raid: int) -> Dictionary:
	game.enemies.settle_camp_clears(game)
	return {
		"version": VERSION, "raid": raid, "settled": game.profile.settled_expeditions(),
		"stage": game.expedition_stage, "target": game.expedition_target,
		"difficulty": game.difficulty_id,
		"effects": game.expedition_effects, "position": game.hero.position,
		"game": _read(game, GAME_FIELDS), "waves": _read(game.waves, WAVE_FIELDS),
		"raid_progress": {"wins": game.waves.wins, "forage_kills": game.waves.forage_kills,
			"prepaid_through": game.waves.prepaid_through},
		"camp": _read(game.camp, CAMP_FIELDS), "enemies": _read(game.enemies, ENEMY_FIELDS),
		"pack": game.enemies.checkpoint_pack(game, bool(Waves.rules.checkpoint.on_resume_clear_enemies)),
		"trails": game.hunt_trails.checkpoint_state(),
		"motive_pending": game.motive_field.pending(),
		"companion_events": game.companion_events.snapshot(),
		"bosses": game.bosses.checkpoint_state(), "gems": game.field.checkpoint_state(),
		"gold_remainder": game.gold_remainder,
		"dash_extra": game.blade.dash_extra,
		"awaken": _read(game.awaken, AWAKEN_FIELDS).merged({"active_duration": game.awaken.active_duration}),
		"specials": game.specials.checkpoint_state(), "dash": game.blade.dash_cooldown,
		"combat": _read(game.combat, COMBAT_FIELDS), "magic": _read(game.combat.magic, MAGIC_FIELDS),
		"mb_progression": game.form_controls.checkpoint() if game.form_progression else {},
		"mb_combat": {"tick": game.combat_core.tick, "sequence": game.combat_core.sequence},
		"rng_seed": game.rng.seed, "rng_state": game.rng.state, "wild_state": game.enemies.wild_rng.state,
	}


static func available(profile) -> Dictionary:
	var state: Dictionary = profile.expedition_checkpoint()
	if state.get("version") != VERSION or state.get("settled") != profile.settled_expeditions():
		return {}
	if not state.has_all(["raid", "stage", "target", "difficulty", "effects", "position", "dash",
			"rng_seed", "rng_state", "wild_state"]):
		return {}
	if not state.position is Vector3 or not state.position.is_finite() or not state.effects is Dictionary:
		return {}
	if not state.stage is String or not state.target is String or not state.difficulty is String:
		return {}
	if not state.rng_seed is int or not state.rng_state is int or not state.wild_state is int:
		return {}
	if state.has("mb_combat"):
		var cursor = state.mb_combat
		if not cursor is Dictionary or not cursor.get("tick") is int or not cursor.get("sequence") is int:
			return {}
		if cursor.tick < 0 or cursor.sequence < 0:
			return {}
	if state.target not in profile.available_hunts() or not profile.difficulty_available(state.difficulty):
		return {}
	if not profile.stage_available(state.stage) or not profile.active_regions().allows(FieldMap.local(state.position)):
		return {}
	var groups := {"game": GAME_FIELDS, "waves": WAVE_FIELDS, "camp": CAMP_FIELDS, "enemies": ENEMY_FIELDS,
			"pack": ["foes", "dormant"], "trails": ["sites", "followed", "opened", "nest_revealed"],
			"bosses": ["targets", "spawned", "named_down", "named_early"], "gems": ["clock", "serial", "gems"],
			"awaken": AWAKEN_FIELDS, "combat": COMBAT_FIELDS, "magic": MAGIC_FIELDS}
	for group in groups:
		if not state.get(group) is Dictionary or not state[group].has_all(groups[group]):
			return {}
	var world: Dictionary = state.game
	var raids: Dictionary = state.waves
	var camp: Dictionary = state.camp
	if not world.elapsed is float or not is_finite(world.elapsed) or world.elapsed < 0.0:
		return {}
	if not camp.hp is float or not is_finite(camp.hp) or camp.hp <= 0.0:
		return {}
	if not state.raid is int or not raids.wave is int or state.raid < 0 or raids.wave < state.raid:
		return {}
	if not state.pack.foes is Array or not state.bosses.targets is Array:
		return {}
	if not raids.pending_raids is Array:
		return {}
	for number in raids.pending_raids:
		if not number is int or number <= 0 or number > raids.wave or raids.pending_raids.count(number) != 1:
			return {}
	var trails: Dictionary = state.trails
	if not trails.sites is Array or not trails.followed is int or not trails.opened is int:
		return {}
	if trails.followed < 0 or trails.opened < trails.followed or trails.opened > trails.sites.size():
		return {}
	var progress: Variant = state.get("raid_progress")
	if state.has("raid_progress"):
		if not progress is Dictionary or not progress.get("wins") is int or not progress.get("forage_kills") is int:
			return {}
		var prepaid: Variant = progress.get("prepaid_through", 0)
		if progress.wins < 0 or progress.wins + raids.pending_raids.size() > raids.wave or progress.forage_kills < 0 \
				or not prepaid is int or prepaid < 0 or prepaid > raids.wave:
			return {}
		if not trails.get("start_wins") is int or trails.start_wins < 0 or trails.start_wins > progress.wins:
			return {}
	return state


static func restore(game, state: Dictionary) -> void:
	_write(game, state.game, GAME_FIELDS)
	game.hero.position = state.position
	game.figure.rotation.y = game.heading
	game.hero.visible = not game.hero_downed()
	game.forest.stream_at(game.hero.position)
	game.camera.position = game.field_camera_target(game.hero.position)
	_write(game.waves, state.waves, WAVE_FIELDS)
	if state.has("raid_progress"):
		game.waves.wins = state.raid_progress.wins
		game.waves.forage_kills = state.raid_progress.forage_kills
		game.waves.prepaid_through = state.raid_progress.get("prepaid_through", 0)
	else:
		_restore_legacy_raids(game, state)
	_write(game.camp, state.camp, CAMP_FIELDS)
	_write(game.enemies, state.enemies, ENEMY_FIELDS)
	_write(game.awaken, state.awaken, AWAKEN_FIELDS)
	# The optional fields let pre-C19 checkpoints resume with the same day and build.
	game.awaken.active_duration = maxf(0.1, float(state.awaken.get("active_duration", game.awaken.DURATION)))
	if not game.awaken.unlocked():
		game.awaken.active_left = 0.0
	game.awaken.restore_visuals()
	var special_state: Variant = state.get("specials", {})
	game.specials.restore(special_state if special_state is Dictionary else {})
	_write(game.combat, state.combat, COMBAT_FIELDS)
	_write(game.combat.magic, state.magic, MAGIC_FIELDS)
	game.blade.dash_cooldown = state.dash
	game.enemies.restore_checkpoint_pack(game, state.pack, bool(Waves.rules.checkpoint.on_resume_clear_enemies))
	game.hunt_trails.restore_checkpoint(state.trails, game.words)
	game.bosses.restore_checkpoint(game, state.bosses)
	game.motive_field.restore_pending(state.get("motive_pending", []))
	game.field.gems.clear()
	game.field.restore_checkpoint(state.gems)
	var cursor: Dictionary = state.get("mb_combat", {})
	game.combat_core.tick = int(cursor.get("tick", roundi(game.elapsed * 60.0)))
	game.combat_core.sequence = int(cursor.get("sequence", 0))
	game.rng.seed = state.rng_seed
	game.combat_core.seed_value = game.rng.seed
	game.rng.state = state.rng_state
	game.enemies.wild_rng.seed = game.rng.seed ^ 0x527156
	game.enemies.wild_rng.state = state.wild_state
	var old_artifacts: Variant = state.get("artifacts", {})
	var old_remainder: Variant = old_artifacts.get("gold_remainder", 0.0) if old_artifacts is Dictionary else 0.0
	var remainder: Variant = state.get("gold_remainder", old_remainder)
	game.gold_remainder = clampf(float(remainder), 0.0, 1.0) if (remainder is float or remainder is int) and is_finite(remainder) else 0.0
	game.rebuild_modifiers(false)
	game.hp = clampf(state.game.hp, 0.0, game.max_hp)
	game.camp.hp = minf(state.camp.hp, game.camp.max_hp)
	game.blade.dash_extra = clampi(int(state.get("dash_extra", 0)), 0, game.blade.dash_extra_capacity)


static func _restore_legacy_raids(game, state: Dictionary) -> void:
	# The old build paid on start and only tracked unfinished major raids.
	var active: Array = game.waves.pending_raids
	var wave: int = game.waves.wave
	for foe: Dictionary in state.pack.foes:
		var number: int = foe.get("raid_wave", 0)
		if number > 0 and number <= wave and number not in active:
			active.append(number)
	if game.waves.burst_left > 0 and wave > 0 and wave not in active:
		active.append(wave)
	active.sort()
	var opened: int = state.trails.opened
	var credit: int = game.hunt_trails.required_wins(opened - 1) if opened > 0 else 0
	game.waves.wins = mini(wave - active.size(), maxi(int(state.raid > 0), credit))
	game.waves.prepaid_through = wave

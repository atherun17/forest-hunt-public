extends RefCounted

const Rules := preload("res://mb/combat_constants.gd")
const Formula := preload("res://mb/effect_formula.gd")

const ITEM_BONUS_RULES := {
	"attack_base": Rules.ILLUSIONS_GET_ATTACK_BONUS,
	"attack_interval": Rules.ILLUSIONS_GET_ATTACK_SPEED_BONUS,
	"attack_speed": Rules.ILLUSIONS_GET_ATTACK_SPEED_BONUS,
	"armor": Rules.ILLUSIONS_GET_DEFENSE_BONUS,
	"move_speed": Rules.ILLUSIONS_GET_MOVE_SPEED_BONUS,
}

var temporary := {}
var forms := {}
var rebirths := {}
var resurrections := {}
var _next_id := -1


static func valid_options(op: Dictionary, levels: Dictionary, when: String) -> bool:
	if when == "before_death" and op.op != "reincarnate":
		return false
	match op.op:
		"summon":
			if not op.get("unit") is Dictionary or not op.unit.has("max_hp"):
				return false
			if not _valid_stats(op.unit, levels):
				return false
		"transform":
			if not _valid_stats(op.get("stats_set", {}), levels) or not _valid_stats(op.get("stats_add", {}), levels):
				return false
		"resurrect":
			if not Formula.valid(op.get("seconds", 0), levels) or not op.get("reward_item", "") is String:
				return false
			if op.has("position"):
				var coordinates: Variant = op.position
				if not coordinates is Array or coordinates.size() != 2:
					return false
				for expression: Variant in coordinates:
					if not Formula.valid(expression, levels):
						return false
		"reincarnate":
			if when != "before_death" or not op.get("consume", false) is bool:
				return false
		_:
			return true
	for key in ["attack_type", "armor_type", "unit_id", "form_id"]:
		if op.has(key) and not op[key] is String:
			return false
	return true


static func _valid_stats(exprs: Variant, levels: Dictionary) -> bool:
	if not exprs is Dictionary:
		return false
	for expr: Variant in exprs.values():
		if not Formula.valid(expr, levels):
			return false
	return true


static func _read_stats(exprs: Dictionary, ctx: Dictionary) -> Variant:
	var values := {}
	for key: String in exprs:
		var value: Variant = Formula.read(exprs[key], ctx)
		if not Formula.number(value):
			return null
		values[key] = value
	return values


static func _add_stats(stats: Dictionary, additions: Dictionary) -> void:
	for key: String in additions:
		stats[key] = float(stats.get(key, 0)) + float(additions[key])


func apply_form_and_items(id: int, actor: Dictionary, include_items := true) -> void:
	var form: Dictionary = forms.get(id, {})
	for key in ["attack_type", "armor_type", "form_id"]:
		if form.has(key):
			actor[key] = form[key]
	actor.stats.merge(form.get("stats_set", {}), true)
	_add_stats(actor.stats, form.get("stats_add", {}))
	if include_items:
		_add_stats(actor.stats, actor.get("item_stats", {}))


func _allocate_id(actors: Dictionary) -> int:
	while actors.has(_next_id):
		_next_id -= 1
	var id := _next_id
	_next_id -= 1
	return id


func spawn(runner, owner: int, ability: String, op: Dictionary, values: Dictionary, ctx: Dictionary) -> void:
	if not runner._alive(owner) or temporary.has(owner):
		return
	if values.seconds <= 0 or values.count < 1:
		return
	var image: bool = op.op == "illusion"
	var cap: int = int(values.count if image else values.cap)
	var count: int = int(values.count)
	for member_id: int in temporary:
		var unit: Dictionary = temporary[member_id]
		if runner._alive(member_id) and unit.owner == owner and unit.ability == ability:
			cap -= 1
	count = mini(count, cap)
	if count <= 0:
		return
	var source: Dictionary = runner.actors[owner]
	var unit := {"team": source.get("team", owner), "position": source.position}
	if image:
		unit.merge(_image(source, owner))
	else:
		var stats: Variant = _read_stats(op.unit, ctx)
		if stats == null or stats.max_hp <= 0:
			return
		unit.position = ctx.event.get("point", source.position)
		unit.merge({"hp": stats.max_hp, "mana": maxf(0, stats.get("max_mana", 0)), "stats": stats,
			"attack_type": op.get("attack_type", "Normal"), "armor_type": op.get("armor_type", "Normal"),
			"unit_id": op.get("unit_id", ""), "xp": maxf(0, stats.get("xp", 0))})
	for _index in count:
		var id := _allocate_id(runner.actors)
		temporary[id] = {"owner": owner, "ability": ability, "expires": runner.core.tick + ceili(values.seconds * runner.HZ),
			"image": image, "follow": maxf(0, values.get("follow_distance", 0)),
			"dealt": maxf(0, values.get("dealt", 1)), "taken": maxf(0, values.get("taken", 1))}
		var instance := unit.duplicate(true)
		instance.owner_id = owner
		runner.add_actor(id, instance)
		if image:
			runner.inherit_illusion_passives(owner, id)


func _image(source: Dictionary, owner: int) -> Dictionary:
	var image := {"stats": source.get("stats", {}).duplicate(), "item_stats": {},
		"attack_type": source.get("attack_type", "Hero"), "armor_type": source.get("armor_type", "Normal"),
		"layer": source.get("layer", "ground"), "hero": source.get("hero", false),
		"level": source.get("level", 1), "illusion": true, "xp": 0}
	apply_form_and_items(owner, image, false)
	for key: String in source.get("item_stats", {}):
		if ITEM_BONUS_RULES.get(key, false):
			image.item_stats[key] = source.item_stats[key]
	image.hp = minf(source.hp, image.stats.get("max_hp", source.hp))
	image.mana = minf(source.mana, image.stats.get("max_mana", source.mana))
	return image


func damage(amount: float, owner: int, target: int, basic: bool) -> float:
	if basic and temporary.has(owner):
		amount *= temporary[owner].dealt
	if temporary.has(target):
		amount *= temporary[target].taken
	return amount


func kill_xp(id: int, actor: Dictionary) -> float:
	var base := maxf(0, actor.get("xp", 0))
	if not temporary.has(id):
		return base
	return 0.0 if temporary[id].image else base * Rules.SUMMONED_KILL_FACTOR


func transform(runner, id: int, op: Dictionary, seconds: float, ctx: Dictionary) -> void:
	if not runner._alive(id) or seconds <= 0:
		return
	var additions: Variant = _read_stats(op.get("stats_add", {}), ctx)
	var replacements: Variant = _read_stats(op.get("stats_set", {}), ctx)
	if additions == null or replacements == null:
		return
	var form := {"stats_add": additions, "stats_set": replacements,
		"expires": runner.core.tick + ceili(seconds * runner.HZ)}
	for key in ["attack_type", "armor_type", "form_id"]:
		if op.has(key):
			form[key] = op[key]
	var before: Dictionary = runner.actor_view(id).stats
	forms[id] = form
	_adjust_resources(runner, id, before)


func _adjust_resources(runner, id: int, before: Dictionary) -> void:
	if not runner._alive(id):
		return
	var actor: Dictionary = runner.actors[id]
	var after: Dictionary = runner.actor_view(id).stats
	var hp := maxf(1.0, after.get("max_hp", actor.hp))
	var mana := maxf(0.0, after.get("max_mana", actor.mana))
	# Preserve the deficit instead of granting a refill by toggling forms.
	actor.hp = clampf(actor.hp + hp - float(before.get("max_hp", actor.hp)), 1.0, hp)
	actor.mana = clampf(actor.mana + mana - float(before.get("max_mana", actor.mana)), 0.0, mana)


func can_revive(id: int, actor: Dictionary) -> bool:
	return actor.hp <= 0 and not temporary.has(id) and not rebirths.has(id)


func _revive(runner, id: int, hp: float, mana: float, fraction: bool) -> bool:
	var actor: Dictionary = runner.actors[id]
	if not can_revive(id, actor):
		return false
	var stats: Dictionary = runner.actor_view(id).stats
	var max_hp := maxf(1, stats.get("max_hp", 1))
	var max_mana := maxf(0, stats.get("max_mana", 0))
	actor.hp = clampf(hp * max_hp if fraction else hp, 1, max_hp)
	actor.mana = clampf(mana * max_mana if fraction else mana, 0, max_mana)
	runner._death_announced.erase(id)
	resurrections.erase(id)
	return true


func resurrect(runner, id: int, op: Dictionary, values: Dictionary, ctx: Dictionary) -> void:
	if not can_revive(id, runner.actors[id]):
		return
	var delay: Variant = Formula.read(op.get("seconds", 0), ctx)
	if not Formula.number(delay) or not is_finite(float(delay)) or delay < 0:
		return
	var request := {"hp": values.hp_fraction, "mana": values.mana_fraction,
		"reward_item": op.get("reward_item", "")}
	if op.has("position"):
		var x: Variant = Formula.read(op.position[0], ctx)
		var y: Variant = Formula.read(op.position[1], ctx)
		if not Formula.number(x) or not Formula.number(y) or not is_finite(float(x)) or not is_finite(float(y)):
			return
		request.position = Vector2(x, y)
	if delay == 0:
		_finish_resurrection(runner, id, request)
	elif not resurrections.has(id):
		request.due = runner.core.tick + ceili(delay * runner.HZ)
		resurrections[id] = request


func _finish_resurrection(runner, id: int, request: Dictionary) -> void:
	if not _revive(runner, id, request.hp, request.mana, true):
		return
	if request.has("position"):
		runner.move_actor(id, request.position)
	if request.reward_item != "":
		runner.revival_reward.emit(id, request.reward_item)


func reincarnate(runner, g: Dictionary, id: int, op: Dictionary, values: Dictionary) -> void:
	if id != g.owner or not can_revive(id, runner.actors[id]) or runner.core.tick < g.ready:
		return
	g.ready = runner.core.tick + ceili(maxf(0, values.cooldown) * runner.HZ)
	rebirths[id] = {"due": runner.core.tick + maxi(1, ceili(values.seconds * runner.HZ)),
		"hp": values.hp, "mana": values.mana}
	if op.get("consume", false):
		runner.revoke(g.slot)


func remove(runner, id: int) -> void:
	temporary.erase(id)
	forms.erase(id)
	rebirths.erase(id)
	resurrections.erase(id)
	for child: int in temporary.keys():
		if temporary.has(child) and temporary[child].owner == id:
			runner.remove_actor(child)


func update(runner) -> void:
	var tick: int = runner.core.tick
	for id: int in forms.keys():
		if forms[id].expires <= tick:
			var before: Dictionary = runner.actor_view(id).stats
			forms.erase(id)
			_adjust_resources(runner, id, before)
	for id: int in rebirths.keys():
		var rebirth: Dictionary = rebirths[id]
		if rebirth.due <= tick:
			rebirths.erase(id)
			_revive(runner, id, rebirth.hp, rebirth.mana, false)
	for id: int in resurrections.keys():
		if not resurrections.has(id):
			continue
		var request: Dictionary = resurrections[id]
		if request.due <= tick:
			resurrections.erase(id)
			_finish_resurrection(runner, id, request)
	for id: int in temporary.keys():
		if not temporary.has(id):
			continue
		var unit: Dictionary = temporary[id]
		if unit.expires <= tick or not runner._alive(id):
			runner.remove_actor(id)
		elif not unit.image and runner._alive(unit.owner):
			follow_position(runner, id, runner.actors[unit.owner].position, unit.follow, 1.0 / runner.HZ)


static func follow_position(runner, id: int, anchor: Vector2, spacing: float, seconds: float,
		speed_multiplier := 1.0) -> bool:
	var offset: Vector2 = anchor - runner.actors[id].position
	var distance := offset.length() - spacing
	if distance <= 0.0:
		return false
	var actor: Dictionary = runner.actor_view(id)
	var speed := maxf(0.0, actor.stats.get("move_speed", 0.0)) * speed_multiplier
	var factor: float = actor.move_factor
	return speed > 0.0 and factor > 0.0 and runner.walk_actor(
		id, offset.normalized() * minf(distance / factor, speed * seconds))

extends Node3D
## Daily, run-local recruitment. Unlocks belong to VillageProfile; assignments do not.
const Squad := preload("res://companion_squad.gd")
const Motion := preload("res://art/companion_motion.gd")
const FieldMap := preload("res://field_map.gd")
const DayClock := preload("res://day_clock.gd")
const WorldLabels := preload("res://world_labels.gd")
const Chronicle := preload("res://ui/chronicle_skin.gd")
const Threat := preload("res://enemy_threat.gd")
const SANS := preload("res://art/sans.ttf")
const PROTECT_ID := -1000100
const LEASH := 14.0
const LEASH_WARNING := 11.0
const VISITOR_CLEARANCE := 1.9
const CLUE_BRANCH := preload("res://assets/terrain/reed/driftwood.glb")
const CLUE_GRASS := preload("res://assets/third_party/quaternius_nature/grass.glb")
const CLUE_OFFSETS := [Vector2(-5, 3), Vector2(5, 4), Vector2(0, -5)]

var joined := {}
var attempts := {}
var last_day := 0
var phase := ""
var candidate := ""
var site := Vector2.ZERO
var scheduled_at := 0.0
var spent := 0.0
var count := 0
var clue_mask := 0
var protected_hp := 0.0
var foes: Array[Node3D] = []
var marker: Label3D
var visitor: Node3D
var clue_markers: Array[Node3D] = []
var leash_warned := false
var choice_panel: PanelContainer


func event_rule() -> Dictionary:
	return Squad.DATA[candidate].data.join_event if Squad.DATA.has(candidate) else {}


func companion_name(game, id: String) -> String:
	var row: Dictionary = Squad.DATA[id].data
	return row.name_en if game.words.locale == "en" else row.name_ko


func _text(game, key: String, bindings := {}) -> String:
	return game.words.get_text("ui.companion_event." + key, bindings)


func _eligible(game, id: String) -> bool:
	return game.profile.data.recruit_quests.get(id) == "complete" and not joined.has(id) \
		and int(attempts.get(id, 0)) < (2 if Squad.DATA[id].data.join_event.fail_rule == "retry_once_per_run" else 1)


func _occupant(game, stance: String, except := "") -> String:
	var squad = game.field_companions()
	if squad != null:
		for id: String in squad.members:
			if id != except and squad.members[id].stance == stance:
				return id
	return ""


func _plan(game) -> void:
	if last_day == game.day or joined.size() >= 2 or game.day_phase != "day" \
			or (not _occupant(game, "side").is_empty() and not _occupant(game, "hearth").is_empty()):
		return
	var now := DayClock.local_time(game.elapsed)
	var eligible: Array[String] = []
	var total := 0.0
	for id: String in Squad.DATA:
		var row: Dictionary = Squad.DATA[id].data.join_event
		if _eligible(game, id) and now <= float(row.signal_window_sec.latest):
			eligible.append(id)
			total += float(row.weight)
	if eligible.is_empty() or total <= 0.0:
		return
	# A separate stream keeps the encounter and loot RNG unchanged.
	var rng := RandomNumberGenerator.new()
	rng.seed = game.rng.seed ^ (game.day * 0x53be7)
	var roll := rng.randf() * total
	candidate = eligible.back()
	for id: String in eligible:
		roll -= float(Squad.DATA[id].data.join_event.weight)
		if roll <= 0.0:
			candidate = id
			break
	var rule := event_rule()
	scheduled_at = maxf(now, rng.randf_range(rule.signal_window_sec.earliest, rule.signal_window_sec.latest))
	# Authored field trail positions are reachable in the first region. Avoid an active hunt marker.
	var sites := FieldMap.TRAIL_SITES.duplicate()
	if rule.trial_kind == "gather_clues":
		# Keep the entire search circle off the town river/buildings and frontier.
		sites = sites.filter(func(at: Vector2) -> bool:
			return at.length() > 30.0 and FieldMap.contains(FieldMap.MEADOW, at, LEASH))
	if game.hunt_trails != null and game.hunt_trails.active_site() != null:
		sites.erase(game.hunt_trails.active_site().uv)
	site = sites[rng.randi_range(0, sites.size() - 1)]
	phase = "scheduled"


func step(game, delta: float) -> void:
	if is_instance_valid(visitor):
		_yield_visitor(game, delta)
	if phase.is_empty():
		_plan(game)
	if phase == "scheduled":
		if game.day_phase != "day":
			_clear_event(game)
			return
		if DayClock.local_time(game.elapsed) >= scheduled_at:
			last_day = game.day
			phase = "signal"
			_show_visitor(game)
			game.toast("ui.companion_event.signal", 5.0, {"name": companion_name(game, candidate)})
			return
	if phase == "signal":
		if game.day != last_day or game.day_phase != "day":
			_clear_event(game)
		elif not game.hero_downed() and game.hero.position.distance_to(FieldMap.world(site)) <= float(event_rule().signal_radius_m):
			_start_trial(game)
	if phase == "choice" and is_instance_valid(choice_panel):
		for stance: String in ["side", "hearth"]:
			var button := choice_panel.find_child("Choose_" + stance, true, false) as Button
			button.disabled = not _occupant(game, stance).is_empty()
	if phase != "trial":
		return
	if game.hero_downed() or game.hero.position.distance_to(FieldMap.world(site)) > LEASH or (event_rule().trial_kind == "protect_target" and protected_hp <= 0.0):
		_fail(game)
		return
	var distance: float = game.hero.position.distance_to(FieldMap.world(site))
	if distance >= LEASH_WARNING and not leash_warned:
		leash_warned = true
		game.toast("ui.companion_event.leash_warning", 2.5)
	elif distance < LEASH_WARNING - 1.0:
		leash_warned = false
	spent += delta
	var rule := event_rule()
	match String(rule.trial_kind):
		"gather_clues":
			for i in clue_markers.size():
				if not (clue_mask & (1 << i)) and game.hero.position.distance_to(clue_markers[i].position) < 1.4:
					clue_mask |= 1 << i
					_collect_clue(clue_markers[i])
					count += 1
		"hold_out", "protect_target":
			if spent >= float(rule.duration_sec):
				_complete(game)
				return
	if String(rule.trial_kind) in ["kill_pack", "gather_clues"] and count >= int(rule.target_count):
		_complete(game)
		return
	if float(rule.time_limit_sec) > 0.0 and spent >= float(rule.time_limit_sec):
		_fail(game)
		return
	_fill_pack(game)
	_update_marker(game)


func _make_label(text: String, at: Vector3) -> Label3D:
	var label := Label3D.new()
	WorldLabels.track(label)
	label.font = SANS
	label.font_size = 36
	label.outline_size = 9
	label.pixel_size = 0.006
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.modulate = Color("#ffe29d")
	label.outline_modulate = Color("#203a35")
	label.text = text
	add_child(label)
	label.position = at
	return label


func _show_visitor(game, show_marker := true) -> void:
	visitor = Node3D.new()
	visitor.name = "Trial_" + candidate
	add_child(visitor)
	visitor.position = game.regions.clamp_position(FieldMap.world(site + Vector2(2.2, 0)), 0.5)
	if game.camp != null:
		visitor.position = game.camp.push_out(visitor.position, 0.5)
	visitor.position = FieldMap.push_out_town(game, visitor.position, 0.5)
	Motion.mount(visitor, candidate)
	_yield_visitor(game, 0.0)
	if show_marker:
		marker = _make_label(_text(game, "signal", {"name": companion_name(game, candidate)}), visitor.position + Vector3.UP * 2.0)
	sync_residents(game)


## The visitor is not a squad actor yet. Yield on contact, including during
## the role choice, rather than letting the hero walk through the same body.
func _yield_visitor(game, delta: float) -> void:
	var before := visitor.position
	var hero_at: Vector3 = game.hero.position
	if before.distance_to(hero_at) < VISITOR_CLEARANCE:
		var best := before
		var best_distance := INF
		var away := before - hero_at
		away.y = 0.0
		if away.is_zero_approx():
			away = FieldMap.ACROSS_N
		for i in 16:
			var direction := away.normalized().rotated(Vector3.UP, TAU * i / 16.0)
			var at: Vector3 = game.regions.clamp_position(hero_at + direction * (VISITOR_CLEARANCE + 0.05), 0.5)
			if game.camp != null:
				at = game.camp.push_out(at, 0.5)
			at = FieldMap.push_out_town(game, at, 0.5)
			if at.distance_to(hero_at) < VISITOR_CLEARANCE:
				continue
			var distance := at.distance_squared_to(before)
			if distance < best_distance:
				best = at
				best_distance = distance
		visitor.position = best
	var motion := visitor.get_node_or_null("CompanionMotion") as Motion
	if motion != null:
		motion.set_move_speed(minf(4.6, visitor.position.distance_to(before) / maxf(delta, 0.016)))
	var toward := hero_at - visitor.position
	if not toward.is_zero_approx():
		visitor.rotation.y = atan2(toward.x, toward.z)
	if is_instance_valid(marker):
		marker.position = visitor.position + Vector3.UP * 2.0


func _start_trial(game) -> void:
	phase = "trial"
	spent = 0.0
	count = 0
	clue_mask = 0
	leash_warned = false
	protected_hp = float(Squad.DATA[candidate].data.base_stats.hp)
	attempts[candidate] = int(attempts.get(candidate, 0)) + 1
	_make_clues(game)
	_fill_pack(game)
	_update_marker(game)


func _make_clues(game) -> void:
	if event_rule().trial_kind != "gather_clues":
		return
	for i in CLUE_OFFSETS.size():
		# Existing wood and blade-shaped grass meshes: no terrain cards.
		# Lay the wood on its side and bend the grass along the ground.
		var clue := Node3D.new()
		clue.name = "TrailClue%d" % i
		add_child(clue)
		clue.position = FieldMap.world(site + CLUE_OFFSETS[i])
		clue.rotation.y = i * 2.1
		var branch := CLUE_BRANCH.instantiate() as Node3D
		clue.add_child(branch)
		branch.scale = Vector3.ONE * 0.65
		branch.rotation.x = PI * 0.5
		# The rotated imported mesh extends 0.435m below its origin at unit scale.
		branch.position.y = 0.30
		var grass := CLUE_GRASS.instantiate() as Node3D
		clue.add_child(grass)
		grass.position = Vector3(0.42, 0.05, 0.28)
		grass.scale = Vector3.ONE * 0.85
		grass.rotation.z = 1.05
		clue.visible = not bool(clue_mask & (1 << i))
		clue_markers.append(clue)


func _collect_clue(clue: Node3D) -> void:
	var pickup := clue.create_tween()
	pickup.tween_property(clue, "position:y", 0.35, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	pickup.parallel().tween_property(clue, "scale", Vector3.ONE * 0.05, 0.22)
	pickup.tween_callback(clue.hide)
	clue.set_meta("collected", true)


func _update_marker(game) -> void:
	if not is_instance_valid(marker):
		return
	var rule := event_rule()
	var left := ceili(maxf(0.0, maxf(rule.duration_sec, rule.time_limit_sec) - spent))
	marker.text = _text(game, String(rule.trial_kind), {"name": companion_name(game, candidate),
		"n": count, "total": int(rule.target_count), "time": left, "hp": ceili(protected_hp)})


func _fill_pack(game) -> void:
	for foe in foes.duplicate():
		if not is_instance_valid(foe) or not game.pack.has(foe):
			foes.erase(foe)
	var rule := event_rule()
	var cap := int(rule.concurrent_enemy_max)
	if rule.trial_kind == "kill_pack":
		cap = mini(cap, int(rule.target_count) - count)
	while foes.size() < cap:
		var index := foes.size() + count
		var angle := index * 2.399963 + spent * 0.13
		var uv := site + Vector2(cos(angle), sin(angle)) * 6.0
		var at: Vector3 = game.regions.clamp_position(FieldMap.world(uv), 0.5)
		at = FieldMap.push_out_town(game, at, 0.5)
		var pool: Array = rule.enemy_pool
		var foe: Node3D = game.enemies._spawn(game, pool[posmod(index, pool.size())], false, at)
		foe.set_meta("companion_trial", true)
		foe.goal = &"hero"
		if rule.trial_kind == "protect_target":
			foe.threat = Threat.new()
			foe.threat.add(PROTECT_ID, float(Threat.RULES.discovery) * 2.0)
		foes.append(foe)


func defeated(foe: Node3D) -> void:
	if phase == "trial" and foes.has(foe):
		foes.erase(foe)
		if event_rule().trial_kind == "kill_pack":
			count += 1


func protect_position() -> Vector3:
	if phase == "trial" and event_rule().trial_kind == "protect_target" and protected_hp > 0.0:
		return visitor.position if is_instance_valid(visitor) else FieldMap.world(site)
	return Vector3.INF


func damage_protected(game, amount: float) -> void:
	if protect_position().is_finite():
		protected_hp = maxf(0.0, protected_hp - amount * game.enemy_damage_mult())


func _clear_field(game, keep_visitor := false) -> void:
	for foe in foes:
		if is_instance_valid(foe) and game.pack.has(foe):
			game.pack.erase(foe)
			game.enemies.forget(foe)
			foe.hide()
			foe.queue_free()
	foes.clear()
	for node in [marker] + clue_markers:
		if is_instance_valid(node):
			if keep_visitor and node.has_meta("collected") and node.visible:
				var finish: Tween = node.create_tween()
				finish.tween_interval(0.24)
				finish.tween_callback(node.queue_free)
			else:
				node.hide()
				node.queue_free()
	marker = null
	if not keep_visitor:
		if is_instance_valid(visitor):
			visitor.hide()
			visitor.queue_free()
		visitor = null
	clue_markers.clear()
	leash_warned = false


func _clear_event(game) -> void:
	_clear_field(game)
	if is_instance_valid(choice_panel):
		choice_panel.hide()
		choice_panel.queue_free()
	choice_panel = null
	phase = ""
	candidate = ""
	sync_residents(game)


func _fail(game) -> void:
	game.toast("ui.companion_event.failed", 4.0, {"name": companion_name(game, candidate)})
	_clear_event(game)


func _complete(game) -> void:
	_clear_field(game, true)
	phase = "choice"
	_show_choice(game)
	sync_residents(game)


func _show_choice(game) -> void:
	choice_panel = PanelContainer.new()
	choice_panel.name = "CompanionChoice"
	choice_panel.add_theme_stylebox_override("panel", Chronicle.wood())
	game.hud.add_child(choice_panel)
	choice_panel.anchor_left = 0.5
	choice_panel.anchor_right = 0.5
	choice_panel.offset_left = -190
	choice_panel.offset_right = 190
	choice_panel.offset_top = 104
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	choice_panel.add_child(column)
	var title := Label.new()
	title.text = _text(game, "joined", {"name": companion_name(game, candidate)})
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", SANS)
	title.add_theme_font_size_override("font_size", 18)
	column.add_child(title)
	var row := HBoxContainer.new()
	column.add_child(row)
	for stance: String in ["side", "hearth"]:
		var button := Button.new()
		button.name = "Choose_" + stance
		button.text = _text(game, stance)
		button.add_theme_font_override("font", SANS)
		button.add_theme_font_size_override("font_size", 16)
		button.custom_minimum_size = Vector2(165, 42)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		Chronicle.primary_action(button, true)
		button.disabled = not _occupant(game, stance).is_empty()
		button.pressed.connect(choose_role.bind(game, candidate, stance, false))
		row.add_child(button)


func choose_role(game, id: String, stance: String, at_hearth: bool) -> bool:
	if stance not in ["side", "hearth"] or game.camp == null or game.camp.is_down():
		return false
	if not at_hearth and (phase != "choice" or candidate != id or game.mode != game.Mode.PLAYING or game.hero_downed() or not game.visiting.is_empty()):
		return false
	if at_hearth and (game.visiting != "hearth" or game.town.near_id() != "hearth" or not joined.has(id)):
		return false
	var other := _occupant(game, stance, id)
	if not other.is_empty():
		if not at_hearth or not joined.has(other):
			return false
		var squad = game.field_companions()
		var previous: String = joined[id]
		if not squad.swap_stances(id, other):
			return false
		joined[other] = previous
	else:
		var handoff := visitor if phase == "choice" and candidate == id else null
		if not game.combat.assign_companion(game, id, stance, game.field_companions().members[id].bond if joined.has(id) else 1, handoff):
			return false
		if is_instance_valid(handoff):
			visitor = null # squad now owns the original body; cleanup must not remove it
	joined[id] = stance
	if phase == "choice" and candidate == id:
		game.toast("ui.companion_event.joined", 3.0, {"name": companion_name(game, id)})
		_clear_event(game)
	sync_residents(game)
	return true


func sync_residents(game) -> void:
	if game.town == null:
		return
	var ids := joined.keys()
	if not game.quest_companion.is_empty():
		ids.append(game.quest_companion)
	if phase in ["signal", "trial", "choice"]:
		ids.append(candidate)
	game.town.set_active_companions(ids)


func reset(game) -> void:
	_clear_event(game)
	joined.clear()
	attempts.clear()
	last_day = 0
	sync_residents(game)


func snapshot() -> Dictionary:
	return {"joined": joined.duplicate(), "attempts": attempts.duplicate(), "last_day": last_day,
		"phase": phase, "candidate": candidate, "site": site, "scheduled_at": scheduled_at,
		"spent": spent, "count": count, "clue_mask": clue_mask, "protected_hp": protected_hp,
		"visitor_at": visitor.position if is_instance_valid(visitor) else FieldMap.world(site)}


func restore(game, state: Dictionary) -> void:
	for id: String in state.get("joined", {}):
		var stance: String = state.joined[id]
		if Squad.DATA.has(id) and game.profile.data.recruit_quests.get(id) == "complete" and game.combat.assign_companion(game, id, stance):
			joined[id] = stance
	attempts = state.get("attempts", {}).duplicate()
	last_day = int(state.get("last_day", 0))
	candidate = state.get("candidate", "")
	if Squad.DATA.has(candidate) and not joined.has(candidate) and game.profile.data.recruit_quests.get(candidate) == "complete":
		phase = state.get("phase", "")
		site = state.get("site", Vector2.ZERO)
		scheduled_at = float(state.get("scheduled_at", 0.0))
		spent = float(state.get("spent", 0.0))
		count = int(state.get("count", 0))
		clue_mask = int(state.get("clue_mask", 0))
		protected_hp = float(state.get("protected_hp", 0.0))
		if phase in ["signal", "trial", "choice"]:
			_show_visitor(game, phase != "choice")
			var at: Vector3 = state.get("visitor_at", Vector3.INF)
			if at.is_finite():
				visitor.position = at
				_yield_visitor(game, 0.0)
			if phase == "trial":
				_make_clues(game)
				_update_marker(game)
			elif phase == "choice":
				_show_choice(game)
		elif phase != "scheduled":
			phase = ""
	else:
		candidate = ""
	sync_residents(game)

extends Control

const Chronicle := preload("res://ui/chronicle_skin.gd")

# Raid and recall controls, off-screen gate indicator and hunting objectives.
# Child of hud.gd, so it sits inside the safe area. Draws nothing outside field runs.

const FieldMap := preload("res://field_map.gd")
const WorldLabels := preload("res://world_labels.gd")
const HudEdge := preload("res://hud_edge.gd")
const Waves := preload("res://waves.gd")
const SANS := preload("res://art/sans.ttf")
const GOAL_LINE_FONT_SIZE := 22
const GOAL_COUNT_FONT_SIZE := 20
const GOAL_COUNT_WIDTH := 160.0
const GOAL_HEIGHT := 38.0
const NOTICE_GAP := 8.0
const SERIF := preload("res://art/serif.ttf")
const BRASS := Color("#b8955a")
const BRASS_DIM := Color("#7d6840")
const FACE := Color("#1f3a37eb")
const DEEP := Color("#203a35")
const CREAM := Color("#f3e7c9")
const GOLD := Color("#efc576")
const SAGE := Color("#bfcec0")
const TEAL := Color("#63c2b0")
const THREAT_COLOR := Color("#e5624f")
const PURPLE := Color("#b87ce6")
# Shared by the world badge and the radar marker.
const TIER_COLORS: Array[Color] = [TEAL, GOLD, Color("#ef4840"), PURPLE, Color("#ff9d52")]

static func tier_color(tier: int) -> Color:
	return TIER_COLORS[clampi(tier - 1, 0, TIER_COLORS.size() - 1)]

# Right-edge column below the minimap bottom (y 208).
# Call button: y 216..278 (166x62), Recall button: y 286..342 (166x56).
const CALL_SIZE := Vector2(166, 62)
const CALL_TOP := 216.0
const CALL_RIGHT := 16.0
const RECALL_SIZE := Vector2(166, 56)
const RECALL_TOP := 286.0
const BANNER_SIZE := Vector2(368, 54)
const PREVIEW_HEIGHT := 26.0
const THREAT_EXTENT := Vector2(13.0, 13.0)
const GATE_RADIUS := 22.0
const SUPPLY_CHANGE_SEC := 0.95
const SUPPLY_SEGMENTS := 4

var finger := -1	# touch index holding the call button
var recall_finger := -1	# touch index holding the recall button
var drawn := false
var edge_markers := {}
var edge_plates: Array[Rect2] = []
var world_plates: Array[Rect2] = []
var supply_stage: Waves
var supply_share := 1.0
var supply_previous := 1.0
var supply_change_left := 0.0
var _notice_plate: StyleBoxTexture


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS


func hud() -> Control:
	return get_parent() as Control


func arena_node() -> Node:
	var parent := hud()
	return parent.game() if parent != null and parent.has_method("game") else null


func waves():
	var arena := arena_node()
	return arena.get("waves") if arena != null else null


func call_rect() -> Rect2:
	return Rect2(size.x - CALL_RIGHT - CALL_SIZE.x, CALL_TOP, CALL_SIZE.x, CALL_SIZE.y)


func recall_rect() -> Rect2:
	return Rect2(size.x - CALL_RIGHT - RECALL_SIZE.x, RECALL_TOP, RECALL_SIZE.x, RECALL_SIZE.y)


func banner_rect() -> Rect2:
	var top := goal_rect().end.y + NOTICE_GAP + 6.0
	if waves().preview_active():
		top += PREVIEW_HEIGHT + NOTICE_GAP
	return Rect2((size.x - BANNER_SIZE.x) * 0.5, top, BANNER_SIZE.x, BANNER_SIZE.y)


func live() -> bool:
	var parent := hud()
	if parent == null or not parent.is_visible_in_tree() or parent.panel != 0 or get_tree().paused:
		return false
	var arena := arena_node()
	return arena != null and arena.get("waves") != null and arena.mode == arena.Mode.PLAYING


func call_shown() -> bool:
	var stage = waves()
	return stage != null and stage.can_call_next() and live()


func recall_shown() -> bool:
	var arena := arena_node()
	return live() and arena.recall_available()


func _process(delta: float) -> void:
	var active := live()
	var stage: Waves = waves()
	if stage != null:
		_track_supply(stage, delta if active else 0.0)
	edge_markers = _edge_indicators(arena_node(), stage, hud().words) if active else {}
	edge_plates.clear()
	if not edge_markers.is_empty():
		for key in ["gate", "trail"]:
			if not edge_markers[key].is_empty():
				edge_plates.append(edge_markers[key].bounds)
		for threat: Dictionary in edge_markers.threats:
			edge_plates.append(threat.bounds)
	if active or drawn:
		queue_redraw()
	if not call_shown():
		finger = -1
	if not recall_shown():
		recall_finger = -1


func _local(event: InputEvent) -> Vector2:
	return get_global_transform_with_canvas().affine_inverse() * event.position


func _input(event: InputEvent) -> void:
	var arena := arena_node()
	var form_ui = arena.get("form_ui") if arena != null else null
	if form_ui != null and is_instance_valid(form_ui.loadout_panel):
		return
	var can_call := call_shown()
	var can_recall := recall_shown()
	if not can_call and not can_recall:
		return
	if event is InputEventKey:
		if can_call:
			var enter: bool = event.keycode in [KEY_ENTER, KEY_KP_ENTER] or event.physical_keycode in [KEY_ENTER, KEY_KP_ENTER]
			if enter and event.pressed and not event.echo:
				get_viewport().set_input_as_handled()
				press()
		return
	if event is InputEventScreenTouch:
		var pt := _local(event)
		if event.pressed:
			if can_call and finger < 0 and call_rect().has_point(pt):
				finger = event.index
				get_viewport().set_input_as_handled()
				press()
				return
			if can_recall and recall_finger < 0 and recall_rect().has_point(pt):
				recall_finger = event.index
				get_viewport().set_input_as_handled()
				press_recall()
				return
		else:
			if event.index == finger:
				finger = -1
				get_viewport().set_input_as_handled()
				return
			if event.index == recall_finger:
				recall_finger = -1
				get_viewport().set_input_as_handled()
				return
	elif event is InputEventScreenDrag:
		if event.index == finger or event.index == recall_finger:
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION:
		if event.button_index == MOUSE_BUTTON_LEFT:
			var pt := _local(event)
			if can_call and call_rect().has_point(pt):
				get_viewport().set_input_as_handled()
				if event.pressed:
					press()
				return
			if can_recall and recall_rect().has_point(pt):
				get_viewport().set_input_as_handled()
				if event.pressed:
					press_recall()
				return


func press() -> void:
	var stage = waves()
	if stage != null and stage.can_call_next():
		stage.call_next()
		queue_redraw()


func press_recall() -> void:
	var arena := arena_node()
	if arena != null and arena.has_method("request_recall"):
		if arena.request_recall():
			queue_redraw()


func _draw() -> void:
	drawn = false
	world_plates.clear()
	var stage = waves()
	if stage == null or not live():
		return
	var parent := hud()
	var words = parent.words
	var arena := arena_node()
	drawn = true
	_draw_goal(words)
	if stage.preview_active():
		_draw_preview_strip(stage, words)
	_draw_creep_badges(arena)
	var fade: float = stage.banner_alpha()
	if fade > 0.0:
		_draw_banner(stage, words, fade)
	if not edge_markers.is_empty():
		_draw_edge_indicators(edge_markers)
	_draw_recall_hero_ring(arena)
	if not arena.hero_downed():
		_draw_call(stage, words)
	if recall_shown():
		_draw_recall(arena, words)


# [title, subtitle] of the current banner (also read by tests).
func banner_lines(stage, words) -> PackedStringArray:
	var cur: Dictionary = stage.current_plan()
	if not cur.is_empty() and cur.night:
		return [words.get_text("ui.day_clock.night_banner"), words.get_text("ui.wave.sub_wave", {
			"gate": words.get_text(FieldMap.RAID_GATE_KEY), "foe": words.get_text("ui.day_clock.raid_commander"), "count": stage.scaled_count(cur)})]
	if not cur.is_empty() and cur.kind == "big":
		var lair_raiding: bool = cur.wave_boss == "lair_miniboss_or_elite_pack" and not stage.wave5_elites
		var line_key := "ui.wave.sub_5_raid" if lair_raiding else "ui.wave.sub_5_elite"
		return [words.get_text("ui.wave.big_start", {"wave": stage.wave}), words.get_text(line_key)]
	if not cur.is_empty():
		var gate_str: String = words.get_text(FieldMap.RAID_GATE_KEY)
		var foe_str: String = words.get_text("ui.wave.foe_short." + str(cur.lead_kind))
		var sub: String = words.get_text("ui.wave.sub_wave", {"gate": gate_str, "foe": foe_str, "count": stage.scaled_count(cur)})
		return [words.get_text("ui.wave.start", {"wave": stage.wave}), sub]
	return [words.get_text("ui.wave.start", {"wave": stage.wave}), words.get_text("ui.wave.sub_1")]


func goal_caption(words) -> String:
	var arena := arena_node()
	var prep: String = hud().prep_goal_caption()
	if not prep.is_empty():
		return prep
	if arena.hunt_complete:
		return words.get_text("ui.day_clock.hunt_again")
	var hunt = arena.hunt_trails
	if hunt != null and not arena.bosses.spawned.has(arena.expedition_target):
		if hunt.nest_revealed:
			return words.get_text("ui.trails.nest_objective")
		if hunt.active_site() != null:
			return words.get_text("ui.trails.clear_pack")
		var stage: Waves = waves()
		if stage.wave == 1 and stage.pending_raids.has(1):
			return words.get_text("ui.wave.goal_intro", {"target": words.hunt_name(hud().hunt_target)})
		return words.get_text("ui.trails.raid_gate", {"count": hunt.raids_remaining(stage.wins)})
	return words.get_text("ui.wave.goal_short", {"target": words.hunt_name(hud().hunt_target)})


func goal_count(words) -> String:
	var arena := arena_node()
	var hunt = arena.hunt_trails
	if hunt == null or arena.hunt_complete or arena.bosses.spawned.has(arena.expedition_target):
		return ""
	return words.get_text("ui.trails.count", {"found": hunt.followed, "total": hunt.site_count()})


func goal_rect() -> Rect2:
	var parent := hud()
	var top: float = parent.clock_rect().end.y if parent.encounter.is_empty() else parent.ENCOUNTER_BOTTOM
	var width := minf(612.0, size.x - 32.0)
	return Rect2((size.x - width) * 0.5, top + 4.0, width, GOAL_HEIGHT)


func _draw_preview_strip(stage, words) -> void:
	var text: String = stage.preview_text(words)
	if text.is_empty():
		return
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * TAU / 650.0)
	var box := preview_rect(text)
	draw_rect(box, Color("#3a1f1fee"))
	draw_rect(box.grow(-1), THREAT_COLOR.lerp(GOLD, 0.35 * pulse), false, 1.8)
	_text(SANS, Vector2(box.position.x + 8.0, box.position.y + 18.0), box.size.x - 16.0, text, 14, GOLD.lerp(CREAM, 0.4 * pulse), 1.0)


func _edge_indicators(arena: Node, stage, words) -> Dictionary:
	# Leave room for the Wardstone, the raid gate and the active trail before the threat arrows.
	var occupied: Array[Rect2] = hud().field_plates(false)
	var camp_edge: Rect2 = hud().camp_hud.edge_rect()
	if camp_edge.has_area():
		occupied.append(camp_edge)
	var backlog: Label = hud().camp_hud.backlog_label
	if backlog.visible:
		occupied.append(backlog.get_rect())
	var gate: Dictionary = _preview_gate_edge(arena, stage, words, occupied) if stage.preview_active() else {}
	if not gate.is_empty():
		occupied.append(gate.bounds)
	var trail := {}
	var hunt = arena.get("hunt_trails")
	var site = hunt.active_site() if hunt != null else null
	if site != null:
		trail = _labeled_edge(arena, FieldMap.world(site.uv), words.get_text("ui.trails.kinds." + site.kind), occupied)
		if not trail.is_empty():
			occupied.append(trail.bounds)
	return {"gate": gate, "trail": trail, "threats": _threat_edges(arena, occupied)}


func _preview_gate_edge(arena: Node, _stage, words, occupied: Array[Rect2]) -> Dictionary:
	return _labeled_edge(arena, FieldMap.world(FieldMap.RAID_GATE), words.get_text(FieldMap.RAID_GATE_KEY), occupied)


func _labeled_edge(arena: Node, at_world: Vector3, label: String, occupied: Array[Rect2]) -> Dictionary:
	var cam = arena.get("camera")
	if not (cam is Camera3D):
		return {}
	var dir := HudEdge.offscreen_direction(self, cam, at_world + Vector3.UP * 0.6, 36.0)
	if dir == Vector2.ZERO:
		return {}
	var width: float = SANS.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 14.0
	var half_width := maxf(width * 0.5 + 2.0, GATE_RADIUS)
	var ext_min := Vector2(half_width, GATE_RADIUS)
	var ext_max := Vector2(half_width, 45.0)
	var at := HudEdge.safe_anchor(size, dir, ext_min, ext_max, Vector2(8.0, 8.0), occupied)
	if not at.is_finite():
		return {}
	return {"at": at, "dir": dir, "bounds": Rect2(at - ext_min, ext_min + ext_max),
		"label": label, "label_rect": Rect2(at + Vector2(-width * 0.5, 23.0), Vector2(width, 20.0))}


func _draw_edge_indicators(edges: Dictionary) -> void:
	if not edges.gate.is_empty():
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * TAU / 550.0)
		_draw_labeled_edge(edges.gate, THREAT_COLOR.lerp(GOLD, 0.3 * pulse), 18.0 + 2.0 * pulse)
	if not edges.trail.is_empty():
		_draw_labeled_edge(edges.trail, GOLD, 18.0)
	var col := Color(THREAT_COLOR, 0.85)
	for threat in edges.threats:
		var dart := HudEdge.dart_points(threat.at, threat.dir, 20.0)
		draw_colored_polygon(dart, col)
		draw_polyline(PackedVector2Array([dart[0], dart[1], dart[2], dart[3], dart[0]]), Color(CREAM, 0.72), 1.3, true)


func _draw_labeled_edge(marker: Dictionary, col: Color, radius: float) -> void:
	var at: Vector2 = marker.at
	draw_circle(at, radius, Color(FACE, 0.92))
	draw_arc(at, radius, 0, TAU, 24, col, 2.0, true)
	var dart := HudEdge.dart_points(at, marker.dir, 24.0)
	draw_colored_polygon(dart, col)
	draw_polyline(PackedVector2Array([dart[0], dart[1], dart[2], dart[3], dart[0]]), Color(CREAM, 0.8), 1.2, true)
	var pill: Rect2 = marker.label_rect
	draw_rect(pill, Color(FACE, 0.92))
	draw_rect(pill, col, false, 1.2)
	_text(SANS, Vector2(pill.position.x, pill.position.y + 14.0), pill.size.x, marker.label, 12, CREAM, 1.0)


func _draw_creep_badges(arena: Node) -> void:
	if arena == null:
		return
	var cam = arena.get("camera")
	var en = arena.get("enemies")
	if not (cam is Camera3D) or en == null:
		return
	var opened: Array = en.creep_opened if en.get("creep_opened") != null else []
	var due_arr: PackedFloat32Array = en.creep_due if en.get("creep_due") != null else PackedFloat32Array()
	var respawn_span := float(FieldMap.creep_rules.respawn_sec)
	var now_el: float = float(arena.elapsed)
	var inv := get_global_transform_with_canvas().affine_inverse()
	var bounds := Rect2(Vector2.ZERO, size).grow(-18.0)
	var plates: Array[Rect2] = hud().field_plates()
	for spot_i in FieldMap.CREEP_SPOTS.size():
		if spot_i >= opened.size() or not opened[spot_i]:
			continue
		# Lifted well above creep heads so badges stay legible without covering monsters.
		var world_pos: Vector3 = FieldMap.world(FieldMap.CREEP_SPOTS[spot_i]) + Vector3.UP * 3.35
		if cam.is_position_behind(world_pos):
			continue
		var pt: Vector2 = inv * cam.unproject_position(world_pos)
		if not bounds.has_point(pt):
			continue
		if due_arr[spot_i] >= 0.0:
			var left: float = en.creep_refill_left(spot_i, now_el)
			var rem := ceili(left)
			var prog := clampf(1.0 - left / respawn_span, 0.0, 1.0)
			var pill := Rect2(pt - Vector2(38, 16), Vector2(76, 32))
			if not WorldLabels.clear(pill, plates):
				continue
			world_plates.append(pill)
			draw_rect(pill, Color(FACE, 0.88))
			draw_rect(pill, BRASS_DIM, false, 1.5)
			var rc := pill.position + Vector2(18, 16)
			draw_arc(rc, 10.0, 0, TAU, 18, Color(DEEP, 0.85), 2.2, true)
			if prog > 0.001:
				draw_arc(rc, 10.0, -PI * 0.5, -PI * 0.5 + prog * TAU, 20, TEAL, 2.5, true)
			_text(SANS, Vector2(pill.position.x + 31, pill.position.y + 21), 40.0, "%d:%02d" % [floori(rem / 60.0), rem % 60], 13, SAGE, 0.95)
		else:
			var tier := FieldMap.creep_tier(spot_i)
			var skull_step := 22.0
			var skull_r := 7.8
			var skull_w := float(tier) * skull_step
			var reward_w := 38.0 if tier < 3 else 54.0
			var w := 16.0 + skull_w + 10.0 + reward_w
			var h := 36.0
			var pill := Rect2(pt - Vector2(w * 0.5, h * 0.5), Vector2(w, h))
			if not WorldLabels.clear(pill, plates):
				continue
			world_plates.append(pill)
			var bg_col := Color(DEEP.lerp(tier_color(tier).darkened(0.72), 0.7), 0.94) if tier >= 3 else Color(FACE, 0.92)
			var border_col := tier_color(tier)
			var skull_col := border_col.lerp(CREAM, 0.76)
			draw_rect(pill, bg_col)
			draw_rect(pill, border_col, false, 2.6 if tier >= 3 else 1.8)
			var sx := pill.position.x + 17.0
			var sy := pill.position.y + h * 0.5
			for si in tier:
				_draw_skull(Vector2(sx + float(si) * skull_step, sy), skull_r, skull_col)
			var div_x := pill.position.x + 10.0 + skull_w
			draw_line(Vector2(div_x, pill.position.y + 6.0), Vector2(div_x, pill.end.y - 6.0), Color(border_col, 0.6), 1.3)
			# Reward icons (scaled ~1.6x): teal XP diamond + gold material square (+ purple fragment diamond for tier 3)
			var rx := div_x + 13.0
			var ry := sy
			draw_colored_polygon(PackedVector2Array([Vector2(rx, ry - 6.5), Vector2(rx + 5.2, ry), Vector2(rx, ry + 6.5), Vector2(rx - 5.2, ry)]), TEAL)
			draw_rect(Rect2(Vector2(rx + 10.5, ry - 5.5), Vector2(11.0, 11.0)), GOLD)
			if tier >= 3:
				var fx := rx + 30.0
				draw_colored_polygon(PackedVector2Array([Vector2(fx, ry - 6.2), Vector2(fx + 5.0, ry), Vector2(fx, ry + 6.2), Vector2(fx - 5.0, ry)]), PURPLE)


# Clear vector skull (cranium, jaw, two eye sockets, nose notch, teeth bars) legible at mobile zoom.
func _draw_skull(c: Vector2, r: float, col: Color) -> void:
	# Dark outer silhouette for contrast
	draw_circle(c + Vector2(0.0, -r * 0.16), r * 0.98, DEEP)
	draw_rect(Rect2(c + Vector2(-r * 0.58, r * 0.24), Vector2(r * 1.16, r * 0.72)), DEEP)
	# Cranium + jaw
	draw_circle(c + Vector2(0.0, -r * 0.16), r * 0.86, col)
	draw_rect(Rect2(c + Vector2(-r * 0.48, r * 0.28), Vector2(r * 0.96, r * 0.56)), col)
	# Two eye sockets
	draw_circle(c + Vector2(-r * 0.33, -r * 0.16), r * 0.26, DEEP)
	draw_circle(c + Vector2(r * 0.33, -r * 0.16), r * 0.26, DEEP)
	# Small nose triangle
	draw_colored_polygon(PackedVector2Array([
		c + Vector2(0.0, r * 0.06),
		c + Vector2(-r * 0.14, r * 0.26),
		c + Vector2(r * 0.14, r * 0.26),
	]), DEEP)
	# Teeth separators (3 distinct vertical slits)
	for tx in [-0.22, 0.0, 0.22]:
		draw_line(c + Vector2(r * tx, r * 0.44), c + Vector2(r * tx, r * 0.84), DEEP, maxf(1.2, r * 0.14))


func preview_rect(text: String) -> Rect2:
	var tw := SANS.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	var w := clampf(tw + 28.0, 220.0, size.x - 200.0)
	return Rect2((size.x - w) * 0.5, goal_rect().end.y + NOTICE_GAP, w, PREVIEW_HEIGHT)


func _banner_bounds(fade: float) -> Rect2:
	var box := banner_rect()
	box.position.y -= (1.0 - fade) * 6.0
	return box


func hud_plates() -> Array[Rect2]:
	var plates: Array[Rect2] = []
	if not live():
		return plates
	var arena := arena_node()
	var stage = waves()
	var words = hud().words
	if not arena.hero_downed():
		plates.append(call_rect())
	if recall_shown():
		plates.append(recall_rect())
	if stage.preview_active():
		var text: String = stage.preview_text(words)
		if not text.is_empty():
			plates.append(preview_rect(text))
	var fade: float = stage.banner_alpha()
	if fade > 0.0:
		plates.append(_banner_bounds(fade))
	plates.append(goal_rect())
	return plates


func goal_text_rect(count: String) -> Rect2:
	var box := goal_rect()
	box.position.x += 12.0
	box.size.x -= 24.0
	if not count.is_empty():
		box.size.x -= GOAL_COUNT_WIDTH
	return box


func goal_font_size(text: String, width: float) -> int:
	var emphasis: float = hud()._opening_goal_emphasis() if not hud().prep_goal_caption().is_empty() else 0.0
	var preferred := GOAL_LINE_FONT_SIZE + roundi(2.0 * emphasis)
	var text_width := SANS.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, preferred).x
	return preferred if text_width <= width else floori(preferred * width / text_width)


func goal_count_rect() -> Rect2:
	var box := goal_rect()
	return Rect2(box.end.x - GOAL_COUNT_WIDTH - 8.0, box.position.y + 6.0, GOAL_COUNT_WIDTH, 26.0)


func _draw_goal(words) -> void:
	var box := goal_rect()
	var caption := goal_caption(words)
	var count := goal_count(words)
	var text := goal_text_rect(count)
	draw_style_box(Chronicle.hud_plate(), box)
	var font_size := goal_font_size(caption, text.size.x)
	_text(SANS, Vector2(text.position.x, box.get_center().y + 7.0), text.size.x,
		caption, font_size, CREAM, 1.0)
	if count.is_empty():
		return
	var inset := goal_count_rect()
	draw_rect(inset, Color("#221c15"))
	draw_rect(inset, BRASS_DIM, false)
	_text(SANS, Vector2(inset.position.x + 6.0, inset.position.y + 19.0), inset.size.x - 12.0,
		count, GOAL_COUNT_FONT_SIZE, GOLD, 1.0)


func _draw_banner(stage, words, fade: float) -> void:
	var lines := banner_lines(stage, words)
	var title := lines[0]
	var line := lines[1]
	var box := _banner_bounds(fade)
	_draw_notice_plate(box, fade)
	for x in [box.position.x + 24.0, box.end.x - 24.0]:
		_draw_raid_clasp(Vector2(x, box.get_center().y), fade)
	_text(SERIF, Vector2(box.position.x + 44.0, box.position.y + 25.0), box.size.x - 88.0,
		title, 21, Color(GOLD, fade), fade)
	_text(SANS, Vector2(box.position.x + 44.0, box.position.y + 44.0), box.size.x - 88.0,
		line, 13, Color(CREAM, fade), fade)


func _draw_raid_clasp(center: Vector2, fade: float) -> void:
	var shield := PackedVector2Array([
		center + Vector2(-8, -10), center + Vector2(8, -10),
		center + Vector2(8, 2), center + Vector2(5, 8),
		center + Vector2(0, 12), center + Vector2(-5, 8), center + Vector2(-8, 2),
	])
	draw_colored_polygon(shield, Color("#35251b", fade))
	shield.append(shield[0])
	draw_polyline(shield, Color(BRASS, fade), 1.5, true)
	draw_line(center + Vector2(-5, -7), center + Vector2(5, -7), Color(GOLD, fade), 1.0, true)
	draw_line(center + Vector2(0, -4), center + Vector2(0, 7), Color(BRASS_DIM, fade), 1.0, true)


func _draw_notice_plate(box: Rect2, fade: float) -> void:
	if _notice_plate == null:
		_notice_plate = Chronicle.hud_plate().duplicate()
	_notice_plate.modulate_color = Color(Chronicle.hud_plate().modulate_color, fade)
	draw_style_box(_notice_plate, box)


func threat_anchor(dir: Vector2, occupied: Array[Rect2] = []) -> Vector2:
	return HudEdge.safe_anchor(size, dir, THREAT_EXTENT, THREAT_EXTENT, Vector2(10.0, 10.0), occupied)


func threat_rect_for(dir: Vector2) -> Rect2:
	return Rect2(threat_anchor(dir) - THREAT_EXTENT, THREAT_EXTENT * 2.0)


func _threat_edges(arena: Node, occupied: Array[Rect2]) -> Array[Dictionary]:
	var cam = arena.get("camera")
	var edges: Array[Dictionary] = []
	if not (cam is Camera3D):
		return edges
	var hero_pos: Vector3 = arena.hero.position
	var sectors := {}
	for unit in arena.pack:
		if not is_instance_valid(unit) or unit.hp <= 0.0:
			continue
		var u_goal: Variant = unit.get("goal")
		if u_goal is StringName and u_goal == &"idle":
			continue
		var u_mood: Variant = unit.get("mood")
		if u_mood is StringName and u_mood == &"sleep":
			continue
		var dir := HudEdge.offscreen_direction(self, cam, unit.position + Vector3.UP * 0.5, 16.0)
		if dir == Vector2.ZERO:
			continue
		var idx := posmod(roundi(atan2(dir.y, dir.x) / (TAU / 8.0)), 8)
		var d2: float = hero_pos.distance_squared_to(unit.position)
		if not sectors.has(idx) or d2 < float(sectors[idx].d2):
			sectors[idx] = {"dir": dir, "d2": d2}
	var list: Array = sectors.values()
	list.sort_custom(func(a, b): return a.d2 < b.d2)
	for threat in list:
		var dir: Vector2 = threat.dir
		var at := threat_anchor(dir, occupied)
		if not at.is_finite():
			continue
		var box := Rect2(at - THREAT_EXTENT, THREAT_EXTENT * 2.0)
		edges.append({"at": at, "dir": dir, "bounds": box})
		occupied.append(box)
		if edges.size() == 4:
			break
	return edges


func _draw_recall_hero_ring(arena: Node) -> void:
	if arena == null or float(arena.recall_cast) <= 0.0:
		return
	var cam = arena.get("camera")
	if not (cam is Camera3D):
		return
	var world_pos: Vector3 = arena.hero.position + Vector3.UP * 0.5
	if cam.is_position_behind(world_pos):
		return
	var pt: Vector2 = get_global_transform_with_canvas().affine_inverse() * cam.unproject_position(world_pos)
	var prog := clampf(1.0 - float(arena.recall_cast) / float(arena.recall_cast_duration()), 0.0, 1.0)
	draw_arc(pt, 30.0, 0, TAU, 32, Color(DEEP, 0.75), 4.0, true)
	draw_arc(pt, 30.0, -PI * 0.5, -PI * 0.5 + prog * TAU, 36, TEAL.lerp(GOLD, prog), 4.0, true)
	draw_arc(pt, 36.0 - 6.0 * prog, 0, TAU, 24, Color(TEAL, 0.45), 1.5, true)


func _draw_call(stage, words) -> void:
	var box := call_rect()
	var ready_now: bool = stage.can_call_next()
	var label_key := "ui.wave.call" if stage.wave == 0 else "ui.wave.call_next_label"
	var label_text: String = words.get_text(label_key)
	var next: Dictionary = stage.next_plan()
	if ready_now and next.night:
		label_text = words.get_text("ui.day_clock.night_banner")
	elif ready_now and next.kind == "big":
		label_text = words.get_text("ui.wave.big_start", {"wave": stage.next_wave_num()})
	if not ready_now:
		label_text = words.get_text("ui.wave.call_locked")
	var held := finger >= 0
	var style := &"disabled" if not ready_now else (&"pressed" if held else &"normal")
	draw_style_box(Chronicle.button_style(style, ready_now, true), box)
	_text(SANS, Vector2(box.position.x + 6.0, box.position.y + 22.0), box.size.x - 12.0,
		label_text, 14, GOLD if ready_now else SAGE, 1.0)
	var supply_label: String = words.get_text("ui.wave.forage")
	if supply_label.is_empty():
		supply_label = words.get_text("ui.hud.supplies")
	_text(SANS, Vector2(box.position.x + 6.0, box.position.y + 40.0), box.size.x - 12.0,
		supply_label, 13, CREAM, 1.0)
	_draw_supply(Rect2(box.position + Vector2(15, 45), Vector2(box.size.x - 30, 12)))


func _track_supply(stage: Waves, delta: float) -> void:
	var share := stage.forage_share()
	if supply_stage != stage:
		supply_stage = stage
		supply_share = share
		supply_previous = share
		supply_change_left = 0.0
	elif not is_equal_approx(share, supply_share):
		supply_previous = supply_share
		supply_share = share
		supply_change_left = SUPPLY_CHANGE_SEC
	else:
		supply_change_left = maxf(0.0, supply_change_left - delta)


func _draw_supply(bar: Rect2) -> void:
	draw_rect(bar, Color("#172925"))
	draw_rect(bar, BRASS_DIM, false)
	var inset := bar.grow(-2)
	var width := (inset.size.x - (SUPPLY_SEGMENTS - 1) * 2.0) / SUPPLY_SEGMENTS
	var transition := supply_change_left / SUPPLY_CHANGE_SEC
	var color := Color("#94c7a7").lerp(TEAL, supply_share)
	for i in SUPPLY_SEGMENTS:
		var segment := Rect2(inset.position + Vector2(i * (width + 2.0), 0.0), Vector2(width, inset.size.y))
		var filled := clampf(supply_share * SUPPLY_SEGMENTS - i, 0.0, 1.0)
		var previous := clampf(supply_previous * SUPPLY_SEGMENTS - i, 0.0, 1.0)
		draw_rect(segment, Color("#504940"))
		if transition > 0.0 and filled < previous:
			var lost := Rect2(segment.position + Vector2(width * filled, 0.0),
				Vector2(width * (previous - filled), segment.size.y))
			draw_rect(lost.grow(-1.0), Color("#ffc08e", transition), false, 1.0)
		if filled > 0.0:
			segment.size.x *= filled
			var shine := transition if filled > previous else 0.0
			var tint := color.lerp(GOLD, shine)
			draw_rect(segment, tint)
			draw_line(segment.position, segment.position + Vector2(segment.size.x, 0.0), tint.lightened(0.2))


func _draw_recall(arena: Node, words) -> void:
	var box := recall_rect()
	var cast_left: float = float(arena.recall_cast)
	var cd_left: float = float(arena.recall_cooldown)
	var in_camp: bool = arena.hero_in_camp()
	var is_touch: bool = hud().touch_live()
	var ready_text: String = words.get_text("ui.hud.recall" if is_touch else "ui.hud.recall_key")
	if cast_left > 0.0:
		var prog := clampf(1.0 - cast_left / float(arena.recall_cast_duration()), 0.0, 1.0)
		draw_rect(box, Color(DEEP.lightened(0.14), 0.96))
		draw_rect(box.grow(-1), TEAL.lerp(GOLD, prog), false, 2.0)
		var cast_key := "ui.hud.recall_casting"
		var c_str: String = words.get_text(cast_key, {"sec": "%.1f" % cast_left})
		_text(SANS, Vector2(box.position.x + 6.0, box.position.y + 27.0), box.size.x - 12.0, c_str, 15, GOLD, 1.0)
		var bar := Rect2(box.position + Vector2(10, 41), Vector2(box.size.x - 20, 6))
		draw_rect(bar, Color("#526558"))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * prog, bar.size.y)), TEAL)
		return
	if cd_left > 0.0:
		var cd_ratio := clampf(1.0 - cd_left / float(Waves.rules.recall.cooldown_sec), 0.0, 1.0)
		draw_rect(box, Color(FACE, 0.56))
		draw_rect(box.grow(-1), Color(BRASS_DIM, 0.7), false, 1.5)
		_text(SANS, Vector2(box.position.x + 6.0, box.position.y + 24.0), box.size.x - 12.0, words.get_text("ui.hud.recall"), 14, Color(SAGE, 0.8), 0.8)
		_text(SANS, Vector2(box.position.x + 6.0, box.position.y + 40.0), box.size.x - 12.0, "%ds" % ceili(cd_left), 12, Color(SAGE, 0.75), 0.75)
		var bar := Rect2(box.position + Vector2(10, 46), Vector2(box.size.x - 20, 4))
		draw_rect(bar, Color("#405248"))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * cd_ratio, bar.size.y)), BRASS)
		return
	if in_camp:
		draw_rect(box, Color(FACE, 0.48))
		draw_rect(box.grow(-1), Color(BRASS_DIM, 0.58), false, 1.4)
		_text(SANS, Vector2(box.position.x + 6.0, box.position.y + 24.0), box.size.x - 12.0, words.get_text("ui.hud.recall"), 14, Color(SAGE, 0.65), 0.65)
		_text(SANS, Vector2(box.position.x + 6.0, box.position.y + 42.0), box.size.x - 12.0, words.get_text("ui.hud.recall_in_camp"), 12, Color(SAGE, 0.6), 0.6)
		return
	var held := recall_finger >= 0
	draw_rect(box, Color(DEEP.lightened(0.12) if held else FACE, 0.94))
	draw_rect(box.grow(-1), TEAL, false, 2.0)
	draw_rect(box.grow(-4), Color(0, 0, 0, 0.32), false, 1.0)
	# Small home-portal icon on the left
	var ic := box.position + Vector2(24, 28)
	draw_arc(ic, 9.0, 0, TAU, 20, TEAL, 1.8, true)
	draw_colored_polygon(PackedVector2Array([ic + Vector2(0, -5), ic + Vector2(5, 1), ic + Vector2(-5, 1)]), GOLD)
	draw_rect(Rect2(ic + Vector2(-3.5, 1), Vector2(7, 4.5)), CREAM)
	_text(SANS, Vector2(box.position.x + 36.0, box.position.y + 33.0), box.size.x - 44.0, ready_text, 15, CREAM, 1.0)


func _text(font: Font, at: Vector2, width: float, value: String, pixels: int, color: Color, fade: float) -> void:
	draw_string_outline(font, at, value, HORIZONTAL_ALIGNMENT_CENTER, width, pixels, 5, Color(DEEP, 0.9 * fade))
	draw_string(font, at, value, HORIZONTAL_ALIGNMENT_CENTER, width, pixels, color)

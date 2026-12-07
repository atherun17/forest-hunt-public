extends Control

const Chronicle := preload("res://ui/chronicle_skin.gd")

# Nexus & Sanctuary HUD (camp.gd):
# - Compact Nexus HP bar under the hero HP panel
# - Small "성소" (Sanctuary) buff badge while hero is inside the 18 m sanctuary ring (hidden outside)
# - World-anchored count of raiders engaged at the Wardstone.
# - Always-on screen-edge directional arrow whenever the Nexus is off-screen;
#   turns pulsing red with HP bar, "넥서스 피격!" badge and throttled toast while under attack.

const FieldMap := preload("res://field_map.gd")
const WorldLabels := preload("res://world_labels.gd")
const HudEdge := preload("res://hud_edge.gd")
const SANS := preload("res://art/sans.ttf")
const BRASS := Color("#b8955a")
const FACE := Color("#1f3a37eb")
const DEEP := Color("#203a35")
const CREAM := Color("#f3e7c9")
const GOLD := Color("#efc576")
const SAGE := Color("#bfcec0")
const TEAL := Color("#63c2b0")
const DANGER := Color("#d9534a")
const FLASH_SEC := 0.18
const TOAST_COOLDOWN := 12.0
const EDGE_EXT_MIN := Vector2(62.0, 56.0)
const EDGE_EXT_MAX := Vector2(62.0, 44.0)

var last_hits := 0
var flash_left := 0.0
var last_toast := -INF
var drawn := false
var edge_shown := false
var edge_alert := false
var edge_pos := Vector2.ZERO
var edge_dir := Vector2.ZERO
var edge_label := ""
var edge_label_width := 0.0
var edge_bounds := Rect2()
var sanctuary_shown := false
var backlog_label := Label.new()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	backlog_label.name = "WardstoneBacklog"
	backlog_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backlog_label.add_theme_font_override("font", SANS)
	backlog_label.add_theme_font_size_override("font_size", 22)
	backlog_label.add_theme_color_override("font_color", CREAM)
	var badge := Chronicle.hud_plate()
	backlog_label.add_theme_stylebox_override("normal", badge)
	backlog_label.hide()
	add_child(backlog_label)


func hud() -> Control:
	return get_parent() as Control


func arena() -> Node:
	var p := hud()
	return p.game() if p != null and p.has_method("game") else null


func bar_rect() -> Rect2:
	return Rect2(16, 78, 224, 38)


func sanctuary_rect() -> Rect2:
	var wardstone := bar_rect()
	return Rect2(wardstone.position.x, wardstone.end.y + 8.0, 136, 38)


func live() -> bool:
	var p := hud()
	if p == null or not p.is_visible_in_tree() or p.panel != 0 or get_tree().paused:
		return false
	var g := arena()
	return g != null and g.get("camp") != null and g.mode == g.Mode.PLAYING


func _now(g: Node) -> float:
	return float(g.clock) if g.get("clock") != null else float(g.elapsed)


func _camp_offscreen(g: Node, camp) -> Dictionary:
	var cam = g.get("camera")
	var dist: float = Vector2(g.hero.position.x - camp.center().x, g.hero.position.z - camp.center().z).length()
	var far: bool = dist >= FieldMap.SANCTUARY_RADIUS
	if not (cam is Camera3D):
		return {"off": far, "dir": Vector2.LEFT}
	var dir := HudEdge.offscreen_direction(self, cam, camp.center() + Vector3.UP * 1.1, 24.0)
	return {"off": dir != Vector2.ZERO, "dir": dir}


func _process(delta: float) -> void:
	if not live():
		if drawn:
			drawn = false
			queue_redraw()
		edge_bounds = Rect2()
		edge_shown = false
		edge_alert = false
		sanctuary_shown = false
		backlog_label.hide()
		return
	drawn = true
	var g := arena()
	var camp = g.camp
	sanctuary_shown = g.in_sanctuary()
	if camp.hits != last_hits:
		last_hits = camp.hits
		flash_left = FLASH_SEC
	else:
		flash_left = maxf(0.0, flash_left - delta)
	var check := _camp_offscreen(g, camp)
	edge_dir = check.dir
	edge_shown = check.off and not camp.is_down()
	edge_alert = edge_shown and camp.under_attack()
	edge_bounds = Rect2()
	if edge_shown:
		var key := "ui.camp.warn_short" if edge_alert else "ui.camp.nexus_short"
		var pixels := 17 if edge_alert else 13
		edge_label = hud().words.get_text(key)
		var text_width := SANS.get_string_size(edge_label, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
		edge_label_width = maxf(104.0, text_width + 18.0) if edge_alert else maxf(64.0, text_width + 14.0)
		var ext_min := EDGE_EXT_MIN
		var ext_max := EDGE_EXT_MAX
		ext_min.x = maxf(ext_min.x, edge_label_width * 0.5 + 2.0)
		ext_max.x = ext_min.x
		edge_pos = edge_anchor(edge_dir, ext_min, ext_max)
		edge_shown = edge_pos.is_finite()
		if edge_shown:
			edge_bounds = Rect2(edge_pos - ext_min, ext_min + ext_max)
		if edge_alert:
			var now := _now(g)
			if now - last_toast >= TOAST_COOLDOWN and hud().toast_until <= now and g.has_method("toast"):
				last_toast = now
				g.toast("ui.camp.under_attack", 2.4)
		edge_alert = edge_alert and edge_shown
	_update_backlog(g, check.off or camp.is_down())
	queue_redraw()


func _update_backlog(g: Node, wardstone_hidden: bool) -> void:
	if wardstone_hidden:
		backlog_label.hide()
		return
	var count: int = g.hearth_backlog_count()
	var cam := g.camera as Camera3D
	if count <= 0 or cam == null:
		backlog_label.hide()
		return
	var anchor: Vector3 = g.camp.center() + Vector3.UP * 3.6
	var local := get_global_transform_with_canvas().affine_inverse() * cam.unproject_position(anchor)
	var caption: String = hud().words.get_text("ui.camp.backlog", {"count": count})
	if backlog_label.text != caption:
		backlog_label.text = caption
		backlog_label.reset_size()
	var badge_size := backlog_label.size
	backlog_label.position = (local - badge_size * Vector2(0.5, 1.0)).clamp(
		Vector2(8, 8), (size - badge_size - Vector2(8, 8)).max(Vector2(8, 8))).round()
	var plates: Array[Rect2] = hud().field_plates(false)
	plates.append(edge_rect())
	backlog_label.visible = WorldLabels.clear(backlog_label.get_rect(), plates)


func _draw() -> void:
	if not live():
		return
	var g := arena()
	var camp = g.camp
	var box := bar_rect()
	var ratio := clampf(float(camp.hp) / maxf(1.0, float(camp.max_hp)), 0.0, 1.0)
	var danger := ratio <= 0.30
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * TAU / 650.0)
	var flash := clampf(flash_left / FLASH_SEC, 0.0, 1.0)
	var accent := (DANGER.lightened(0.2 * pulse) if danger else TEAL).lerp(Color.WHITE, flash * 0.75)
	var border := (DANGER if danger or camp.under_attack() else BRASS).lerp(Color.WHITE, flash)
	_panel(box, border)
	_nexus_icon(box.position + Vector2(18, 19), accent)
	var words = hud().words
	draw_string(SANS, box.position + Vector2(36, 17), words.get_text("ui.camp.label"), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, SAGE)
	draw_string(SANS, box.position + Vector2(72, 18), "%d / %d" % [ceili(camp.hp), ceili(camp.max_hp)], HORIZONTAL_ALIGNMENT_RIGHT, box.size.x - 84, 15, DANGER.lightened(0.25) if danger else CREAM)
	var bar := Rect2(box.position + Vector2(36, 23), Vector2(box.size.x - 48, 8))
	draw_rect(bar, Color("#526558"))
	if ratio > 0.0:
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), accent)
		draw_line(bar.position, bar.position + Vector2(bar.size.x * ratio, 0), accent.lightened(0.3), 1.0)

	# Small "성소" (Sanctuary) buff badge while hero is inside the 18 m sanctuary ring.
	sanctuary_shown = g.in_sanctuary()
	if sanctuary_shown:
		_draw_sanctuary_badge(words)

	if edge_shown:
		_draw_edge_arrow(ratio, pulse, edge_alert)


func _draw_sanctuary_badge(words) -> void:
	var box := sanctuary_rect()
	_panel(box, TEAL)
	var c := box.position + Vector2(16, 19)
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -7), c + Vector2(6, 0), c + Vector2(0, 7), c + Vector2(-6, 0)]), TEAL)
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -3.5), c + Vector2(3, 0), c + Vector2(0, 3.5), c + Vector2(-3, 0)]), CREAM)
	var title: String = words.get_text("ui.camp.sanctuary")
	var desc: String = words.get_text("ui.camp.sanctuary_desc")
	draw_string(SANS, box.position + Vector2(28, 17), title, HORIZONTAL_ALIGNMENT_LEFT, box.size.x - 34, 13, GOLD)
	draw_string(SANS, box.position + Vector2(28, 32), desc, HORIZONTAL_ALIGNMENT_LEFT, box.size.x - 34, 11, CREAM)


# Edge anchor using shared HUD no-go zone avoidance (HudEdge.safe_anchor).
func edge_anchor(dir: Vector2, ext_min := EDGE_EXT_MIN, ext_max := EDGE_EXT_MAX) -> Vector2:
	var plates: Array[Rect2] = hud().field_plates(false) if hud() != null else []
	return HudEdge.safe_anchor(size, dir, ext_min, ext_max, Vector2(8, 8), plates)


func edge_rect() -> Rect2:
	return edge_bounds if edge_shown else Rect2()


func _draw_edge_arrow(ratio: float, pulse: float, alert: bool) -> void:
	var at := edge_pos
	var col := DANGER.lightened(0.25 * pulse) if alert else TEAL.lerp(GOLD, 0.25)
	var radius := (23.0 + 3.0 * pulse) if alert else 19.0
	draw_circle(at, radius, Color(FACE, 0.94 if alert else 0.86), true, -1, true)
	draw_arc(at, radius, 0, TAU, 32, col, 2.5 if alert else 1.8, true)
	var dart_len := 30.0 if alert else 26.0
	var dart := HudEdge.dart_points(at, edge_dir, dart_len)
	draw_colored_polygon(dart, col)
	var ring := PackedVector2Array([dart[0], dart[1], dart[2], dart[3], dart[0]])
	draw_polyline(ring, Color(CREAM, 0.85 if alert else 0.72), 1.3, true)
	if alert:
		var mini := Rect2(at + Vector2(-22, 26), Vector2(44, 6))
		draw_rect(mini, DEEP)
		draw_rect(Rect2(mini.position + Vector2(1, 1), Vector2((mini.size.x - 2) * ratio, mini.size.y - 2)), col)
		var pill := Rect2(Vector2(at.x - edge_label_width * 0.5, at.y - 54.0), Vector2(edge_label_width, 26.0))
		_panel(pill, col)
		draw_string_outline(SANS, Vector2(pill.position.x, pill.position.y + 19.0), edge_label, HORIZONTAL_ALIGNMENT_CENTER, pill.size.x, 17, 4, DEEP)
		draw_string(SANS, Vector2(pill.position.x, pill.position.y + 19.0), edge_label, HORIZONTAL_ALIGNMENT_CENTER, pill.size.x, 17, CREAM)
	else:
		var pill := Rect2(Vector2(at.x - edge_label_width * 0.5, at.y + 22.0), Vector2(edge_label_width, 20.0))
		_panel(pill, col)
		draw_string(SANS, Vector2(pill.position.x, pill.position.y + 14.0), edge_label, HORIZONTAL_ALIGNMENT_CENTER, pill.size.x, 13, CREAM)


func _panel(rect: Rect2, edge: Color) -> void:
	draw_style_box(Chronicle.hud_plate(), rect)
	if edge != BRASS:
		draw_rect(rect.grow(-5), edge, false, 1.0)

func _nexus_icon(c: Vector2, accent: Color) -> void:
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -8), c + Vector2(6.5, 0), c + Vector2(0, 8), c + Vector2(-6.5, 0)]), accent)
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -4), c + Vector2(3, 0), c + Vector2(0, 4), c + Vector2(-3, 0)]), CREAM)

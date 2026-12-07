extends RefCounted
## Shared slot face and cooldown ring for the field HUD and native touch controls.

const FONT := preload("res://art/sans.ttf")
const GOLD := Color("#ffd27a")
const SAGE := Color("#afc3b7")
const CREAM := Color("#fff4d8")
const INK := Color("#152d2a")
const Chronicle := preload("res://ui/chronicle_skin.gd")


static func draw(slot_canvas: CanvasItem, center: Vector2, radius: float, name: String, key: String,
		remaining: float, duration: float, locked: String) -> void:
	var ready := not name.is_empty() and remaining <= 0.0
	var edge := GOLD if ready else SAGE
	var dash_ink := Color("#293e3a")
	Chronicle.round_button(slot_canvas, center, radius, false, name.is_empty())
	if remaining > 0.0:
		var angle := TAU * clampf(remaining / duration, 0.0, 1.0)
		slot_canvas.draw_arc(center, radius - 3.0, -PI * 0.5, -PI * 0.5 + angle, 48, GOLD, 3.0, true)
		caption(slot_canvas, center + Vector2(0, 5), "%d" % ceili(remaining), 18, CREAM)
	elif ready:
		slot_canvas.draw_line(center + Vector2(-8, 8), center + Vector2(10, -10), edge, 3.0, true)
		slot_canvas.draw_line(center + Vector2(-9, 1), center + Vector2(-1, 9), edge, 2.0, true)
	else:
		slot_canvas.draw_arc(center + Vector2(0, -2), 4.0, PI, TAU, 12, edge, 1.8, true)
		slot_canvas.draw_rect(Rect2(center + Vector2(-6, -2), Vector2(12, 9)), edge)
		slot_canvas.draw_circle(center + Vector2(0, 2), 1.5, dash_ink, true, -1.0, true)
	if not key.is_empty():
		caption(slot_canvas, center + Vector2(0, -radius - 5), key, 13, edge)
	caption(slot_canvas, center + Vector2(0, radius + 17), name if not name.is_empty() else locked, 14, edge)


static func caption(slot_canvas: CanvasItem, center: Vector2, text: String, px: int, tint: Color) -> void:
	var width := FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var baseline := center - Vector2(width * 0.5, 0)
	slot_canvas.draw_string_outline(FONT, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 5, INK)
	slot_canvas.draw_string(FONT, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, tint)

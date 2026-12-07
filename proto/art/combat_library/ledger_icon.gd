extends Control
## Bind once by ledger key. Supply learned tier 0..4 to override the item's source tier.
const INDEX := preload("res://art/combat_library/index.json")
const RIMS := [Color("#9ba99e"), Color("#6cc79b"), Color("#75b9e7"), Color("#c89ae3"), Color("#f0c470")]
const BASE := {"item":Color("#352c26"), "hero_skill":Color("#16313d"), "passive":Color("#302b40")}
var glyph: Texture2D
var kind: String
var tier := 0

func bind(key: String, learned_tier := -1) -> bool:
	var entry: Array = INDEX.data.rows.get(key, [])
	glyph = null
	if not entry.is_empty():
		kind = entry[1]
		tier = clampi(int(entry[2]) if learned_tier < 0 else learned_tier, 0, RIMS.size() - 1)
		glyph = load("res://art/combat_library/icons/%s.svg" % entry[0])
	queue_redraw()
	return glyph != null

func _draw() -> void:
	if not glyph:
		return
	var side := minf(size.x, size.y)
	var origin := (size - Vector2.ONE * side) * 0.5
	draw_set_transform(origin, 0, Vector2.ONE * (side / 64.0))
	var contour := PackedVector2Array()
	var cut := 3.0 if kind == "item" else 12.0
	var upper := 12.0 if kind == "passive" else 3.0
	for point in [Vector2(upper,2),Vector2(64-upper,2),Vector2(62,upper),
		Vector2(62,64-cut),Vector2(64-cut,62),Vector2(cut,62),Vector2(2,64-cut),Vector2(2,upper)]:
		contour.append(point)
	draw_colored_polygon(contour, BASE[kind])
	contour.append(contour[0])
	draw_polyline(contour, RIMS[tier], 2.3, true)
	draw_texture_rect(glyph, Rect2(11,7,42,42), false, Color("#fff1d4"))
	for i in tier + 1:
		var x := 32.0 + (i - tier * 0.5) * 6.0
		draw_colored_polygon(PackedVector2Array([Vector2(x,50),Vector2(x+2,53),Vector2(x,56),Vector2(x-2,53)]), RIMS[tier])

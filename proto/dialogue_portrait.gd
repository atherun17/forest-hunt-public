extends TextureRect

const SPEAKERS := ["yejun", "valen", "lina", "kyle", "sera"]
const EXPRESSIONS := ["base", "smile", "serious", "surprise"]


func show_speaker(speaker: String, expression: String, area: Rect2) -> void:
	assert(speaker in SPEAKERS)
	name = "DialoguePortrait"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var path := "res://assets/portraits/stand_%s_%s.png" % [speaker, expression]
	if expression not in EXPRESSIONS or not ResourceLoader.exists(path):
		path = "res://assets/portraits/stand_%s_base.png" % speaker
	texture = load(path)
	var height := maxf(0.0, minf(640.0, minf(area.size.y - 28.0, area.size.x * 1.25)))
	size = Vector2(height * 0.8, height)
	var gutter := clampf(area.size.x - size.x, 0.0, 24.0)
	position = area.end - size - Vector2(gutter, 0.0)

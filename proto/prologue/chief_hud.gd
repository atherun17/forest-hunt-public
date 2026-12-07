extends Control
## Compact chapter-nine boss plate and the tutorial-only reward. No new item data.
const Chronicle := preload("res://ui/chronicle_skin.gd")
const Chief := preload("res://prologue/cradle_chief.gd")
const Slice := preload("res://mb/mb_c17_loadout.gd")
const FONT := preload("res://art/serif.ttf")
const SANS := preload("res://art/sans.ttf")
const HEALTH_TRACK := preload("res://assets/ui/hud_kit/health_track.png")
const HEALTH_FILL := preload("res://assets/ui/hud_kit/health_fill_red.png")
const DIALOGUE_FRAME := preload("res://assets/ui/hud_kit/dialogue_frame.png")
const NAME := "붉은 뿔 들개 우두머리"
var chief: Chief
var reward_frame := StyleBoxTexture.new()

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	reward_frame.texture = DIALOGUE_FRAME
	reward_frame.texture_margin_left = 390
	reward_frame.texture_margin_top = 32
	reward_frame.texture_margin_right = 390
	reward_frame.texture_margin_bottom = 32

func _bar(rect: Rect2, fraction: float, ink: Color) -> void:
	draw_texture_rect(HEALTH_TRACK, rect, false)
	var ratio := clampf(fraction, 0.0, 1.0)
	if ratio > 0.0:
		var fill := Rect2(rect.position + Vector2(6, 2), Vector2(maxf(0, rect.size.x - 12) * ratio, maxf(0, rect.size.y - 4)))
		draw_texture_rect_region(HEALTH_FILL, fill, Rect2(0, 0, HEALTH_FILL.get_width() * ratio, HEALTH_FILL.get_height()), ink)

func _draw() -> void:
	if not is_instance_valid(chief) or (not chief.active() and chief.artifact.is_empty()):
		return
	if chief.alive():
		var width := minf(270.0, size.x * .44)
		var x := (size.x - width) * .5
		draw_string_outline(FONT, Vector2(x, 36), NAME, HORIZONTAL_ALIGNMENT_CENTER, width, 20, 5, Chronicle.INK)
		draw_string(FONT, Vector2(x, 36), NAME, HORIZONTAL_ALIGNMENT_CENTER, width, 20, Chronicle.CREAM)
		_bar(Rect2(x, 45, width, 10), float(chief.health) / Chief.MAX_HP, Color.WHITE)
		if chief.horn_health > 0:
			_bar(Rect2(x + width*.29, 60, width*.42, 5), float(chief.horn_health) / Chief.HORN_HP, Color(1.0, 0.75, 0.55))
	if chief.phase in [Chief.Phase.LOOT, Chief.Phase.REWARD]:
		var reward_label: String = Slice.DATA.data.labels[Chief.ARTIFACT_ID][0]
		var width := 228.0
		var panel := Rect2((size.x-width)*.5, 80, width, 55)
		# Keep the original corner details at the smaller reward-panel scale.
		draw_set_transform(panel.position, 0.0, Vector2(0.28, 0.28))
		draw_style_box(reward_frame, Rect2(Vector2.ZERO, panel.size / 0.28))
		draw_set_transform(Vector2.ZERO)
		if chief.reward_icon:
			draw_texture_rect(chief.reward_icon, Rect2(panel.position+Vector2(9,8),Vector2(39,39)), false)
		draw_string(FONT, panel.position+Vector2(57,33), reward_label, HORIZONTAL_ALIGNMENT_LEFT, width-64, 21, Chronicle.GOLD)

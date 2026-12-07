extends Control

# "Named beast down!" banner: a big plate under the encounter bar for a few seconds after the
# lair boss dies, with the before-the-raid bonus line when it applies. Polls game.bosses.
const SANS := preload("res://art/sans.ttf")
const SERIF := preload("res://art/serif.ttf")
const SHOW_SEC := 3.4
const BRASS := Color("#b8955a")
const FACE := Color("#1f3a37eb")
const CREAM := Color("#fff4d8")
const GOLD := Color("#efc576")

var game
var seen := false
var shown_at := -1.0
var title := ""
var bonus := ""


func _init(host = null) -> void:
	game = host


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if game != null and game.get("enemies") != null:
		bind_enemies(game.enemies)


func bind_enemies(source) -> void:
	source.den_banner.connect(_den_banner)
	seen = false
	shown_at = -1.0
	queue_redraw()


func _den_banner(title_key: String, subtitle_key: String) -> void:
	title = game.words.get_text(title_key)
	bonus = game.words.get_text(subtitle_key) if not subtitle_key.is_empty() else ""
	shown_at = _now()
	queue_redraw()


func _now() -> float:
	return float(game.clock) if game != null and game.get("clock") != null else (float(game.elapsed) if game != null else 0.0)


func _process(_delta: float) -> void:
	if game == null or game.get("bosses") == null:
		return
	var down: bool = game.bosses.get("named_down") == true
	if down and not seen:
		seen = true
		shown_at = _now()
		title = game.words.get_text("encounter.named_down")
		bonus = game.words.get_text("encounter.named_bonus") if game.bosses.get("named_early") == true else ""
	# Level-up cards often follow the kill's XP: stay under them, resume after.
	visible = game.hud.panel == game.hud.ViewMode.FIELD and not get_tree().paused
	if shown_at >= 0.0:
		if _now() - shown_at > SHOW_SEC:
			shown_at = -1.0
		queue_redraw()


func showing() -> bool:
	return shown_at >= 0.0


func _draw() -> void:
	if shown_at < 0.0:
		return
	var age: float = _now() - shown_at
	var fade := clampf(minf(age / 0.18, (SHOW_SEC - age) / 0.4), 0.0, 1.0)
	var pop := 1.0 + 0.12 * maxf(0.0, 1.0 - age / 0.25)
	var width := 480.0 * pop
	var height := (64.0 if bonus.is_empty() else 92.0) * pop
	var at := Vector2((size.x - width) * 0.5, size.y * 0.26)
	modulate.a = fade
	var box := Rect2(at, Vector2(width, height))
	draw_rect(box, FACE)
	draw_rect(box.grow(-2), BRASS, false, 3.0)
	draw_rect(box.grow(-6), Color(0.94, 0.77, 0.46, 0.5), false, 1.0)
	var size_title := int(34 * pop)
	draw_string_outline(SERIF, at + Vector2(0, 44 * pop), title, HORIZONTAL_ALIGNMENT_CENTER, width, size_title, 6, Color("#203a35"))
	draw_string(SERIF, at + Vector2(0, 44 * pop), title, HORIZONTAL_ALIGNMENT_CENTER, width, size_title, GOLD)
	if not bonus.is_empty():
		draw_string(SANS, at + Vector2(0, 76 * pop), bonus, HORIZONTAL_ALIGNMENT_CENTER, width, int(19 * pop), CREAM)

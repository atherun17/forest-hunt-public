extends Node
## First-seen story beats share the Chronicle receipt across expeditions.

const Dialogue := preload("res://village_dialogue.gd")
const FieldMap := preload("res://field_map.gd")
const Waves := preload("res://waves.gd")
const WorldLabels := preload("res://world_labels.gd")
const KoreanWrap := preload("res://ui/korean_wrap.gd")
const FontFace := preload("res://art/sans.ttf")
const Howl := preload("res://assets/sfx/combat_cry_wolf.ogg")

var game
var _queue: Array[String] = []
var _scene := ""
var _beats: Array = []
var _index := 0
var _remaining := 0.0
var _lead_in := 0.0
var _save_retry := 0.0
var _panel := PanelContainer.new()
var _text := Label.new()
var _tail := Polygon2D.new()
var _tail_fill := Polygon2D.new()
var _howl := AudioStreamPlayer3D.new()
var _howl_pending := false
var _stone_override: Material
var _dim_material: StandardMaterial3D
var _pulse_age := 0.0
var _sera: Node3D


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var layer := CanvasLayer.new()
	layer.layer = 2
	add_child(layer)
	layer.add_child(_panel)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var skin := StyleBoxFlat.new()
	skin.bg_color = Color("#152725ef")
	skin.border_color = Color("#b7a273")
	skin.set_border_width_all(1)
	skin.set_corner_radius_all(8)
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
		skin.set_content_margin(side, 9 if side in [SIDE_TOP, SIDE_BOTTOM] else 14)
	_panel.add_theme_stylebox_override("panel", skin)
	_panel.add_child(_text)
	_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_text.add_theme_font_override("font", FontFace)
	_text.add_theme_font_size_override("font_size", 21)
	_text.add_theme_color_override("font_color", Color("#fff1cf"))
	_panel.hide()
	_panel.add_child(_tail)
	_tail.polygon = PackedVector2Array([Vector2(-7, 0), Vector2(7, 0), Vector2(0, 9)])
	_tail.color = skin.border_color
	_tail.add_child(_tail_fill)
	_tail_fill.polygon = PackedVector2Array([Vector2(-5, -1), Vector2(5, -1), Vector2(0, 7)])
	_tail_fill.color = skin.bg_color
	_tail.hide()

	add_child(_howl)
	_howl.position = FieldMap.world(FieldMap.RAID_GATE)
	_howl.process_mode = Node.PROCESS_MODE_PAUSABLE
	_howl.stream = Howl
	_howl.bus = &"SFX"
	_howl.pitch_scale = 0.77
	_howl.unit_size = 26.0
	_howl.max_distance = 180.0
	_howl.volume_db = -7.0


func first_trail(index: int, count: int) -> void:
	var ordinal := 4 if count == 3 and index == 2 else index + 1
	if ordinal >= 1 and ordinal <= 4:
		_enqueue(Dialogue.MOTIVE_TRAIL + str(ordinal))


func first_night() -> void:
	if _enqueue(Dialogue.MOTIVE_NIGHT):
		if game.bosses.borg_fall == null:
			_howl.play()
		else:
			_howl_pending = true


func boss_event(kind: String, id: String) -> void:
	if id != "borg":
		return
	if kind == "prey_nest" and not _known(Dialogue.MOTIVE_FLEE) and not _known(Dialogue.MOTIVE_FLEE_WITH_VALEN):
		var valen := _valen()
		_enqueue(Dialogue.MOTIVE_FLEE_WITH_VALEN if valen != null else Dialogue.MOTIVE_FLEE)
	elif kind == "boss_kill" and game.first_hunt_kill(id):
		_enqueue(Dialogue.MOTIVE_VICTORY)


func pending() -> Array[String]:
	var ids := _queue.duplicate()
	if not _scene.is_empty():
		ids.push_front(_scene)
	return ids


func restore_pending(saved: Variant) -> void:
	if saved is Array:
		for id in saved:
			if id is String and id not in [Dialogue.MOTIVE_MORNING, Dialogue.MOTIVE_GUILD]:
				_enqueue(id)


func reset() -> void:
	_queue.clear()
	_finish_visuals()
	_scene = ""
	_beats = []
	_howl.stop()
	_howl_pending = false


func _known(id: String) -> bool:
	return id == _scene or id in _queue or game.profile.data.dialogue_history.has(id)


func _enqueue(id: String) -> bool:
	if _known(id) or Dialogue.motive_history_scene(id).is_empty():
		return false
	_queue.append(id)
	return true


func _process(delta: float) -> void:
	if game.mode != game.Mode.PLAYING or get_tree().paused:
		_panel.hide()
		return
	var day_waves := game.waves as Waves
	var fall = game.bosses.borg_fall
	if fall == null and _howl_pending:
		_howl_pending = false
		_howl.play()
	if fall != null and fall.age < fall.landing:
		_panel.hide()
		return
	var warning: bool = day_waves != null and day_waves.wave > 0 and fall == null \
			and game.clock < day_waves.banner_at + Waves.BANNER_SEC
	if _scene.is_empty():
		if _queue.is_empty() or warning:
			return
		if fall == null:
			_scene = _queue.pop_front()
		elif Dialogue.MOTIVE_VICTORY in _queue:
			_scene = Dialogue.MOTIVE_VICTORY
			_queue.erase(_scene)
		else:
			return
		_beats = Dialogue.motive_history_scene(_scene).beats
		_index = 0
		_lead_in = 0.0
		if _scene in [Dialogue.MOTIVE_FLEE, Dialogue.MOTIVE_FLEE_WITH_VALEN] \
				or (_scene == Dialogue.MOTIVE_VICTORY and fall == null):
			_lead_in = 0.62
		_start_beat()
	if _index == _beats.size():
		_save_retry -= delta
		if _save_retry <= 0.0:
			if game.profile.record_dialogue(_scene, -1, ""):
				_scene = ""
			_save_retry = 1.0
		return
	if warning or game.hero_downed():
		_panel.hide()
		return
	if _lead_in > 0.0:
		_lead_in -= delta
		return
	_step_wardstone(delta)
	_present(_beats[_index])
	_remaining -= delta
	if _remaining <= 0.0:
		_index += 1
		if _index < _beats.size():
			_start_beat()
		else:
			_finish_visuals()
			_save_retry = 0.0


func _start_beat() -> void:
	var beat: Dictionary = _beats[_index]
	var line := str(beat.get("caption", beat.get("line", "")))
	_remaining = clampf(1.2 + line.length() * 0.082, 2.7, 4.8)
	if _scene == Dialogue.MOTIVE_NIGHT:
		if _index == 1:
			var crystal: MeshInstance3D = game.camp.nexus_crystal
			_stone_override = crystal.material_override
			_dim_material = game.camp.nexus_mat.duplicate()
			crystal.material_override = _dim_material
			_pulse_age = 0.0
		elif beat.get("speaker", "") == "sera":
			_sera = game.town.show_motive_keeper(true)
		else:
			_restore_keeper()


func _step_wardstone(delta: float) -> void:
	if _dim_material == null:
		return
	_pulse_age += delta
	if _pulse_age >= 1.9:
		_restore_wardstone()
		return
	var first := maxf(0.0, 1.0 - absf(_pulse_age - 0.40) / 0.38)
	var second := maxf(0.0, 1.0 - absf(_pulse_age - 1.23) / 0.44)
	_dim_material.albedo_color = game.camp.nexus_mat.albedo_color.darkened(0.72 * maxf(first, second))
	game.camp.sync_nexus_effects()


func _restore_wardstone() -> void:
	if _dim_material != null:
		game.camp.nexus_crystal.material_override = _stone_override
		game.camp.sync_nexus_effects()
		_dim_material = null
		_stone_override = null


func _finish_visuals() -> void:
	_panel.hide()
	_restore_wardstone()
	_restore_keeper()


func _restore_keeper() -> void:
	if is_instance_valid(_sera):
		game.town.show_motive_keeper(false)
	_sera = null


func _valen() -> Node3D:
	if game.combat.companions == null:
		return null
	var valen = game.combat.companions.members.get("valen")
	if valen != null and valen.stance == "side" and valen.body.visible and game.hero.position.distance_squared_to(valen.body.position) <= 100.0:
		return valen.body
	return null


func _anchor(speaker: String) -> Node3D:
	match speaker:
		"yejun": return game.hero
		"sera": return _sera
		"valen": return _valen()
	return null


func _present(beat: Dictionary) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var extent := get_viewport().get_visible_rect().size
	var speaker := str(beat.get("speaker", ""))
	var anchor := _anchor(speaker)
	var line := str(beat.get("caption", beat.get("line", "")))
	_text.text = KoreanWrap.keep_words(line)
	_panel.reset_size()
	var centered := Vector2((extent.x - _panel.size.x) * 0.5, extent.y - _panel.size.y - 116.0)
	_tail.hide()
	if is_instance_valid(anchor):
		var point := anchor.global_position + Vector3.UP * 1.95
		if game.camera.is_position_in_frustum(point):
			var projected: Vector2 = game.camera.unproject_position(point)
			var at := Vector2(clampf(projected.x - _panel.size.x * 0.5, 12.0,
				extent.x - _panel.size.x - 12.0), projected.y - _panel.size.y - 13.0)
			var bounds := Rect2(at, _panel.size)
			if at.y >= 12.0 and WorldLabels.clear(bounds, game.hud.field_plates()):
				_panel.position = at
				_tail.position = Vector2(clampf(projected.x - at.x, 12.0, _panel.size.x - 12.0), _panel.size.y - 1.0)
				_tail.show()
				_panel.show()
				return
	if not speaker.is_empty():
		_text.text = KoreanWrap.keep_words("%s  %s" % [Dialogue.speaker_name(speaker, game.words), line])
		_panel.reset_size()
		centered.x = (extent.x - _panel.size.x) * 0.5
	_panel.position = centered
	_panel.show()

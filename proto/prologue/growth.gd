extends Node
## Chapter 8 growth stays with this outing. Encounters report kills and decide when to offer the pick.

const Progress := preload("res://mb/progression.gd")
const Creature := preload("res://enemy_art.gd")
const Toon := preload("res://art/toon_kit.gd")
const Slots := preload("res://art/asset_slots.gd")
const Runner := preload("res://mb/effect_runner.gd")
const Compiler := preload("res://mb/action_spec.gd")
const Slice := preload("res://mb/mb_c17_loadout.gd")
const Crowd := preload("res://crowd_renderer.gd")
const Streak := preload("res://art/combat_library/cut_streak.gd")
const Vfx := preload("res://gem_vfx/vfx_kit.gd")
const Chronicle := preload("res://ui/chronicle_skin.gd")
const HUDStyle := preload("res://gem_ui/hud_style.gd")
const HERO := 1
const DOG := 2
const CARDS := [["crosscut", "wide"], ["rush", "blast"], ["circle", "chill"]]
const CARD_ICONS := [preload("res://assets/ui/hud_icons/crosscut.png"), preload("res://assets/ui/hud_icons/rush.png"), preload("res://assets/ui/hud_icons/circle.png")]
# Writer #839 / PR #848, tutorial-play-lines.md (e44a400a): combined card effects.
# Internal D06 tag identifiers remain in CARDS; only the combined result is shown.
const CARD_COPY := {
	"crosscut": "앞쪽의 적들을 넓게 벱니다.",
	"rush": "앞으로 돌진하며 검기를 보내고 맞은 자리를 터뜨립니다.",
	"circle": "앞쪽의 적들을 한꺼번에 때려 잠시 느리게 합니다."
}
const WOLF := preload("res://data/enemies.json").data.briar_wolf
const HUNT_KILLS := 2
const CAMPS := [[Vector2(32.6, -1.6), Vector2(34.0, .5)], [Vector2(38.8, 1.5), Vector2(40.1, 2.4), Vector2(39.9, -.2)]]
const CAMP_APPROACH := [Vector2(31.2, .65), Vector2(38.3, 1.1)]

var cradle
var progress := Progress.new()
var runner := Runner.new()
var compiler := Compiler.new(Slice.catalog(Compiler.trial_profile().trial_catalog))
var loadout := Slice.starter(HERO)
var card_index := -1
var kills := {}
var active := false
var clock := 0.0
var wolf: Node3D
var wolves := {}
var gaits := {}
var bites := {}
var staggers := {}
var camp := -1
var camp_clears := 0
var pending: Array[int] = []
var next_id := DOG
var camp_wait := false
var crowd := Crowd.new()
var reveal := -1.0
var frame := Panel.new()
var bar := TextureProgressBar.new()
var choices := HBoxContainer.new()
var equipped := Button.new()
var controls := Label.new()
var ui := Control.new()


func bind(host, layer: CanvasLayer) -> void:
	cradle = host
	cradle.add_child(self)
	add_child(crowd)
	layer.add_child(ui)
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()
	cradle.encounter_started.connect(_start)
	cradle.manual_strike.connect(_strike)
	runner.actions.started.connect(_animate)
	runner.actions.released.connect(_release)
	runner.actions.resolved.connect(_skill_hit)
	runner.motion_filter = _fit_motion


func _start(id: String) -> void:
	if id != "growth":
		return
	begin_hunt()
	_spawn_camp(0)

func begin_hunt() -> void:
	if active:
		return
	active = true
	frame.show()
	var blade: Dictionary = cradle.blade.strikes[0]
	runner.add_actor(HERO, {"team": 1, "hero": true, "position": _plane(cradle.hero.position),
		"hp": 100.0, "mana": 100.0, "stats": {"max_hp": 100.0, "max_mana": 100.0,
			"attack_base": blade.damage, "dice": 0, "sides": 0}})
	Slice.bind_motion(cradle.motion.player)


# Chapter-select practice starts after the one level and card from chapter eight.
func restore_practice_loadout() -> void:
	begin_hunt()
	progress.add_xp(Progress.needed(1))
	runner.actors[HERO].level = progress.level
	choices.show()
	choose(0)


func _spawn_camp(index: int) -> void:
	camp = index
	camp_wait = false
	for spot: Vector2 in CAMPS[index]:
		var dog := Creature.figure("briar_wolf")
		Toon.enemy_figure(dog, "briar_wolf", Slots.slot("briar_wolf").gait)
		add_child(dog)
		var at := Vector3(spot.x, cradle.stage.ground(spot.x), spot.y)
		dog.position = cradle.stage.wall_move(at, at, .83)
		var id := next_id
		next_id += 1
		wolves[id] = dog
		var pose := Crowd.Fx.new()
		gaits[id] = pose
		crowd.track(dog, pose)
		bites[id] = .5 + float(id % 3) * .3
		staggers[id] = .0
		var hp := ceilf(float(WOLF.hp) / 3.0)
		var reward := int(Progress.needed(1) / HUNT_KILLS)
		runner.add_actor(id, {"team": 2, "position": _plane(dog.position), "hp": hp, "xp": reward,
			"stats": {"max_hp": hp}})
	_refresh_target()


func _refresh_target() -> void:
	wolf = null
	var nearest := INF
	for id: int in wolves:
		var dog: Node3D = wolves[id]
		var gap := _plane(dog.position).distance_squared_to(_plane(cradle.hero.position))
		if gap < nearest:
			nearest = gap
			wolf = dog


func approach() -> Vector3:
	# Return to the main path and Lina before the final encounter.
	if camp == 1: return Vector3(34.75, cradle.stage.ground(34.75), .95)
	var spot: Vector2 = CAMP_APPROACH[mini(camp+1, CAMPS.size()-1)]
	return Vector3(spot.x, cradle.stage.ground(spot.x), spot.y)

# A unique encounter actor key is required. Retrying a notification cannot award XP twice.
func enemy_defeated(actor_key: String, amount: int) -> void:
	if not active or amount <= 0 or kills.has(actor_key):
		return
	kills[actor_key] = true
	if progress.level > 1:
		return
	progress.add_xp(mini(amount, Progress.needed(1) - progress.xp))
	var fill := float(progress.xp) if progress.level == 1 else bar.max_value
	create_tween().tween_property(bar, "value", fill, .30).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	runner.actors[HERO].level = progress.level
	if progress.level > 1 and cradle.target == "growth":
		_present_level()


# The chief awards progress once without adding a second tutorial level.
func boss_defeated() -> void:
	if not active or kills.has("red_horn_chief"):
		return
	kills["red_horn_chief"] = true
	var amount := maxi(1, Progress.needed(2) / 4)
	progress.add_xp(mini(amount, maxi(0, Progress.needed(progress.level) - progress.xp - 1)))
	runner.actors[HERO].level = progress.level


func _present_level() -> void:
	cradle.presentation.set_controls(false)
	cradle.queued.clear()
	Vfx.level_up(cradle, cradle.hero)
	cradle.audio.play_event("level.up")
	reveal = 0.95


func _strike(at: Vector3, direction: Vector3) -> void:
	for id: int in wolves.keys():
		var dog: Node3D = wolves[id]
		var delta := (dog.position - at).slide(Vector3.UP)
		if delta.length() > float(cradle.blade.strikes[0].radius) or delta.normalized().dot(direction) < .61:
			continue
		var result := runner.basic_attack(HERO, id)
		if result.actual > 0:
			_wolf_hit(id, direction, result, false)
			if reveal >= 0.0:
				break


func _skill_hit(_hit_id: Array, context: Dictionary, result: Dictionary) -> void:
	var id: int = context.hit.target_id
	if wolves.has(id) and result.actual > 0:
		_wolf_hit(id, cradle.facing, result, true)


func _wolf_hit(id: int, direction: Vector3, result: Dictionary, skill: bool) -> void:
	var dog: Node3D = wolves[id]
	gaits[id].flash = 1.0
	staggers[id] = .21
	bites[id] = .38
	Streak.impact(cradle, dog.position, _plane(direction), skill)
	cradle.audio.play_event("hit.briar_wolf")
	cradle.stop = maxf(cradle.stop, .05 if skill else .065)
	cradle.rig.impact(direction, .082 if skill else .058, .20)
	if runner.actors[id].hp > 0:
		var at := dog.position
		dog.position = cradle.stage.wall_move(at, at + direction * .29, .83)
		runner.move_actor(id, _plane(dog.position))
		return
	# Fallen dogs remain outside the hero footprint, then disappear.
	var fallen := dog.create_tween()
	fallen.tween_property(dog, "rotation:z", 1.34, .26).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	fallen.tween_interval(.28)
	fallen.tween_callback(dog.queue_free)
	wolves.erase(id)
	gaits.erase(id)
	bites.erase(id)
	staggers.erase(id)
	pending.append(id)
	enemy_defeated("slope/%d" % id, roundi(result.get("kill_xp", 0)))
	_refresh_target()
	if wolves.is_empty():
		camp_clears += 1
		camp_wait = true

func step(delta: float) -> void:
	if not active:
		return
	runner.move_actor(HERO, _plane(cradle.hero.position))
	clock += delta * 60.0
	while clock >= 1.0:
		runner.core.tick += 1
		runner.update()
		clock -= 1.0
	for id: int in pending:
		runner.remove_actor(id)
	pending.clear()
	for id: int in wolves.keys():
		_step_wolf(id, delta)
	_refresh_target()
	if reveal >= 0:
		reveal -= delta
		if reveal < 0:
			cradle.presentation.set_controls(false)
			cradle.queued.clear()
			_sync_controls()
			choices.show()
			cradle.presentation.status_obscured = true
			cradle.presentation.queue_redraw()
			choices.get_child(0).grab_focus()
	if card_index >= 0:
		equipped.visible = cradle.presentation.walking
		equipped.queue_redraw()
	if cradle.target == "growth" and camp_wait and not choices.visible and reveal < 0:
		if camp == 0 and _plane(cradle.hero.position).distance_to(CAMP_APPROACH[1]) < 1.8:
			_spawn_camp(1)
		elif camp == 1 and card_index >= 0 and not casting() and _plane(cradle.hero.position).distance_to(_plane(approach())) < .22:
			cradle.finish_encounter("growth")


func _step_wolf(id: int, delta: float) -> void:
	var dog: Node3D = wolves[id]
	var pose: Crowd.Fx = gaits[id]
	# Move towards the hero but stop outside the full muzzle/body radius.
	var offset: Vector3 = (cradle.hero.position - dog.position).slide(Vector3.UP)
	var direction := offset.normalized()
	dog.rotation.y = atan2(direction.x, direction.z)
	pose.flash = move_toward(pose.flash, 0.0, delta * 6.0)
	bites[id] = maxf(0.0, float(bites[id]) - delta)
	staggers[id] = maxf(0.0, float(staggers[id]) - delta)
	pose.amp = 0.0
	pose.brace = 0.0
	var next := dog.position
	if staggers[id] > 0.0:
		pose.brace = staggers[id] / .21
	elif offset.length() > 1.39:
		next += direction * minf(offset.length() - 1.39, float(WOLF.move_speed_mps) * delta)
		pose.amp = .63
		pose.phase += delta * 13.0
	elif bites[id] <= 0.0 and cradle.dash_left <= 0:
		cradle._contact(&"rush", direction, .055, .075)
		bites[id] = 1.25
	else:
		pose.brace = .40
	for iteration in 5:
		next = cradle.stage.avoid_pin_rock(next, .83)
		next = cradle._outside(next, cradle.hero.position, 1.34, Vector3.RIGHT)
		next = cradle._outside(next, cradle.stage.lina.position, 1.34, Vector3.LEFT)
		for other_id: int in wolves:
			if other_id != id:
				next = cradle._outside(next, wolves[other_id].position, 1.67, Vector3.BACK)
		next = cradle.stage.wall_move(dog.position, next, .83)
	dog.position = next
	runner.move_actor(id, _plane(dog.position))


func separate_hero(at: Vector3) -> Vector3:
	var result := at
	for iteration in 5:
		for id: int in wolves:
			result = cradle._outside(result, wolves[id].position, 1.34, Vector3.LEFT)
	return result

func choose(index: int) -> void:
	if not choices.visible or index < 0 or index >= CARDS.size():
		return
	var candidate := Slice.build({"weapon": "sword", "basic_tags": [null, null],
		"cards": [[CARDS[index][0], CARDS[index][1], null]], "artifacts": []}, HERO)
	if not runner.actions.equip(compiler, HERO, candidate).get("ok", false):
		push_error("Tutorial card failed to compile: %s" % CARDS[index][0])
		return
	loadout = candidate
	card_index = index
	choices.hide()
	cradle.presentation.status_obscured = false
	cradle.presentation.queue_redraw()
	controls.hide()
	frame.hide()
	equipped.tooltip_text = CARD_COPY[CARDS[index][0]]
	equipped.show()
	cradle.presentation.set_controls(true, "")
	cradle.queued.clear()


## The chapter 9 boss can call this once when the existing D06 artifact is awarded.
func grant_boss_artifact(id: String) -> bool:
	if card_index < 0 or not loadout.artifacts.is_empty() or id not in Slice.supply("artifact"):
		return false
	var candidate := loadout.duplicate(true)
	candidate.artifacts.append(Slice.artifact(id, HERO))
	if not runner.actions.equip(compiler, HERO, candidate).get("ok", false):
		return false
	loadout = candidate
	return true


func casting() -> bool:
	return card_index >= 0 and runner.actions.body_busy(HERO)


func cast() -> void:
	if card_index < 0 or casting() or cradle.dash_left > 0 or cradle.strike_left > 0 or not cradle.presentation.walking:
		return
	var direction := _plane(cradle.facing)
	var origin := _plane(cradle.hero.position)
	var point := origin + direction * 1.7
	if is_instance_valid(wolf):
		var offset := _plane(wolf.position) - origin
		if offset.length_squared() <= 3.2 * 3.2:
			direction = offset.normalized()
			point = origin + offset
	runner.move_actor(HERO, origin)
	runner.actions.begin(HERO, "0", {"direction": direction, "point": point})




func _animate(_owner: int, spec: Dictionary, aim: Dictionary, windup: int, recovery: int) -> void:
	var clip := StringName(spec.action.clip)
	var player: AnimationPlayer = cradle.motion.player
	if player == null or not player.has_animation(clip):
		return
	var mark := float(spec.action.marker)
	var end := float(spec.action.get("clip_end", player.get_animation(clip).length))
	cradle.facing = Vector3(aim.direction.x, 0, aim.direction.y)
	cradle.figure.rotation.y = atan2(aim.direction.x, aim.direction.y)
	cradle.motion.strike(1, {"clip": clip, "windup": windup / 60.0, "duration": 0.0,
		"recovery": (windup + recovery) / 60.0, "clip_times": [0.0, mark, mark, end]})


func _release(_root: int, _owner: int, spec: Dictionary, aim: Dictionary) -> void:
	var brush := Streak.arc()
	cradle.add_child(brush)
	var center: Vector2 = aim.point if spec.card == "circle" else aim.origin
	var heading := Vector3(aim.direction.x, 0, aim.direction.y)
	brush.position = Vector3(center.x, cradle.stage.ground(center.x) + .86, center.y)
	brush.position += heading * (.0 if spec.card == "circle" else .75)
	var yaw := atan2(heading.x, heading.z)
	brush.rotation.y = yaw - (.8 if spec.card == "circle" else .25)
	brush.scale = Vector3(2.6, 1.0, 2.4)
	var sweep := brush.create_tween().set_parallel()
	sweep.tween_property(brush, "rotation:y", yaw + (TAU if spec.card == "circle" else .60), .28)
	sweep.tween_property(brush.material_override, "albedo_color:a", 0.0, .28)
	sweep.chain().tween_callback(brush.queue_free)
	cradle.audio.play_event("basic.sword_swing")


func _fit_motion(id: int, from: Vector2, requested: Vector2, _bypass: bool) -> Vector2:
	if id != HERO:
		return from
	var at: Vector3 = cradle.hero.position
	var next := Vector3(clampf(requested.x, 28.0, 47.0), 0, clampf(requested.y, -6.0, 3.45))
	if is_instance_valid(wolf):
		var drive := _plane(next) - from
		var along := (_plane(wolf.position) - from).dot(drive.normalized())
		var lateral := (_plane(wolf.position) - from).cross(drive.normalized())
		if along > 0.0 and along < drive.length() + .85 and absf(lateral) < .85:
			next = at + Vector3(drive.x, 0, drive.y).normalized() * maxf(0.0, along - .65)
	next.y = cradle.stage.ground(next.x)
	cradle.hero.position = cradle.stage.wall_move(at, separate_hero(next), .43)
	return _plane(cradle.hero.position)


func _build_ui() -> void:
	ui.theme = Chronicle.theme(22)
	ui.add_child(frame)
	frame.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	frame.offset_top = -8
	frame.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(bar)
	bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bar.max_value = Progress.needed(1)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.texture_progress = preload("res://assets/ui/hud_kit/experience_line.png")
	bar.nine_patch_stretch = true
	frame.hide()
	ui.add_child(choices)
	choices.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	choices.offset_left = -452
	choices.offset_right = 452
	choices.offset_top = -290
	choices.offset_bottom = -80
	choices.add_theme_constant_override("separation", 12)
	bar.set_meta("announcement_key", "tutorial.growth.level_up")
	choices.set_meta("prompt_key", "tutorial.growth.choose_card")
	for i in CARDS.size():
		var button := Button.new()
		button.custom_minimum_size.y = 210.0
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for state in ["normal", "hover", "pressed"]:
			button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		button.add_theme_stylebox_override("focus", HUDStyle.make_box(Color.TRANSPARENT, HUDStyle.GOLD, 2, 3))
		button.pressed.connect(choose.bind(i))
		choices.add_child(button)
		var art := NinePatchRect.new()
		art.texture = preload("res://assets/ui/hud_kit/skill_card_frame.png")
		art.patch_margin_left = 96
		art.patch_margin_top = 136
		art.patch_margin_right = 96
		art.patch_margin_bottom = 136
		art.scale = Vector2(0.5, 0.5)
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(art)
		button.resized.connect(func(): art.size = button.size * 2.0)
		button.mouse_entered.connect(func(): art.modulate = Color(1.15, 1.15, 1.15))
		button.mouse_exited.connect(func(): art.modulate = Color.WHITE)
		var column := VBoxContainer.new()
		button.add_child(column)
		column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		column.offset_left = 15.0
		column.offset_right = -15.0
		column.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.alignment = BoxContainer.ALIGNMENT_CENTER
		column.add_theme_constant_override("separation", 5)
		var icon := TextureRect.new()
		icon.texture = CARD_ICONS[i]
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.custom_minimum_size = Vector2(56, 56)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(icon)
		_card_line(column, Slice.label(CARDS[i][0], false), 24, HUDStyle.CREAM)
		_card_line(column, CARD_COPY[CARDS[i][0]], 16, HUDStyle.CREAM)
		button.tooltip_text = CARD_COPY[CARDS[i][0]]
	for i in CARDS.size():
		var button: Button = choices.get_child(i)
		button.focus_neighbor_left = button.get_path_to(choices.get_child(maxi(i - 1, 0)))
		button.focus_neighbor_right = button.get_path_to(choices.get_child(mini(i + 1, CARDS.size() - 1)))
	choices.hide()
	ui.add_child(controls)
	controls.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	controls.offset_left = -200
	controls.offset_right = 200
	controls.offset_top = -71
	controls.offset_bottom = -33
	controls.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	controls.add_theme_font_size_override("font_size", 17)
	controls.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	controls.hide()
	ui.add_child(equipped)
	equipped.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	equipped.offset_left = -260
	equipped.offset_right = -200
	equipped.offset_top = -196
	equipped.offset_bottom = -136
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		equipped.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	equipped.draw.connect(_draw_equipped)
	equipped.set_meta("prompt_key", "tutorial.growth.cast_card")
	equipped.pressed.connect(cast)
	equipped.hide()


func _draw_equipped() -> void:
	if card_index < 0: return
	var ring: Texture2D = preload("res://assets/ui/hud_kit/small_ring_60.png")
	var icons := [preload("res://assets/ui/hud_icons/crosscut.png"), preload("res://assets/ui/hud_icons/rush.png"), preload("res://assets/ui/hud_icons/circle.png")]
	var tint := Color(0.7, 0.85, 1.0) if equipped.button_pressed else Color.WHITE
	equipped.draw_texture_rect(ring, Rect2(Vector2.ZERO, Vector2(60,60)), false, tint)
	equipped.draw_texture_rect(icons[card_index], Rect2(Vector2(12,12), Vector2(36,36)), false, tint)


func _card_line(column: VBoxContainer, value: String, size: int, color: Color) -> void:
	var label := Label.new()
	label.text = value
	if size <= 18:
		label.custom_minimum_size.y = 48.0
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		var font: Font = Chronicle.Sans
		if font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > 246.0:
			var words := value.split(" ")
			var first := PackedStringArray()
			var second := words.duplicate()
			while second.size() > 1 and " ".join(first).length() < value.length() * .46:
				first.append(second[0])
				second.remove_at(0)
			label.text = " ".join(first) + "\n" + " ".join(second)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(label)


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.pressed and equipped.is_visible_in_tree() and cradle.presentation.walking:
		var local: Vector2 = equipped.get_global_transform_with_canvas().affine_inverse() * event.position
		if local.distance_to(equipped.size * .5) <= 30.0:
			cast()
			get_viewport().set_input_as_handled()
			return
	if not choices.visible:
		return
	if event is InputEventJoypadButton or event is InputEventJoypadMotion and event.is_pressed():
		cradle.pad_input = true
	elif event is InputEventKey or event is InputEventMouseButton:
		cradle.pad_input = false
	_sync_controls()


func _sync_controls() -> void:
	controls.visible = not cradle.presentation.touch
	controls.text = "◀ ▶     A" if cradle.pad_input else "←→ 고르기 · Enter 결정"


func _card_text(index: int) -> String:
	return Slice.label(CARDS[index][0], false)


static func _plane(at: Vector3) -> Vector2:
	return Vector2(at.x, at.z)

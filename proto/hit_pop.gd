class_name HitPop
extends Control

# Numbers are drawn under the HUD. The world-space impact sprites reuse fixed slots.
const Painted := preload("res://art/combat_library/painted_vfx.gd")
const SANS := preload("res://art/sans.ttf")
const CAP := 48
const LIFE := 0.6
const SPARK_LIFE := 0.16
const DEFEAT_LIFE := 0.32
const BREAK_LIFE := 0.46
const PART_BREAK := 3
const TUSK_BREAK := 4
const BORG_LAST_HIT := 5
const SPARK_LIFETIMES := [SPARK_LIFE, SPARK_LIFE, DEFEAT_LIFE, BREAK_LIFE, 0.22, 0.20]
const POP_TIME := 0.08
const FADE_TIME := 0.2
const RISE := 34.0
const SPARK_SIZE := [1.34, 1.90, 2.43, 6.25, 2.65, 3.85]
const SPARK_OPACITY := [0.82, 0.95, 0.94, 1.0, 0.65, 1.0]
const STACK_WINDOW := 0.15
const STACK_LIFT := 16.0
const NORMAL := Color("#fff4d8")
const CRIT := Color("#ffc94a")
const OUTLINE := Color("#1e2b29")
const NUMBER_UP := 1.3
const SPARK_UP := 0.7

var game
var camera: Camera3D
var next := 0		# ring cursor: when full the oldest slot is recycled
var spark_next := 0
var active := PackedByteArray()
var age := PackedFloat32Array()
var world := PackedVector3Array()
var jitter := PackedFloat32Array()
var lift := PackedFloat32Array()
var size_px := PackedInt32Array()
var crit := PackedByteArray()
var width := PackedFloat32Array()
var owner_id := PackedInt64Array()
var texts: Array[String] = []
var spark_age := PackedFloat32Array()
var spark_hold := PackedFloat32Array()
var spark_world := PackedVector3Array()
var spark_kind := PackedByteArray()
var sparks: Array[Sprite3D] = []
var text_cache := {}
var rng := RandomNumberGenerator.new()


func _init() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	active.resize(CAP)
	age.resize(CAP)
	world.resize(CAP)
	jitter.resize(CAP)
	lift.resize(CAP)
	size_px.resize(CAP)
	crit.resize(CAP)
	width.resize(CAP)
	owner_id.resize(CAP)
	texts.resize(CAP)
	spark_age.resize(CAP)
	spark_hold.resize(CAP)
	spark_world.resize(CAP)
	spark_kind.resize(CAP)
	spark_age.fill(-1.0)
	rng.randomize()


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	for i in CAP:
		var mark := Painted.sprite(Painted.BLADE)
		mark.hide()
		add_child(mark)
		sparks.append(mark)


func clear() -> void:
	active.fill(0)
	spark_age.fill(-1.0)
	for mark in sparks:
		mark.hide()
	queue_redraw()


func clear_numbers() -> void:
	active.fill(0)
	queue_redraw()


func live_count() -> int:
	var n := 0
	for i in CAP:
		if active[i]:
			n += 1
	return n


func spark_count() -> int:
	var n := 0
	for i in CAP:
		if spark_age[i] >= 0.0:
			n += 1
	return n


func show_hit(world_pos: Vector3, damage: float, is_crit: bool, height := NUMBER_UP,
		source = null, show_number := true, heavy := false, defeated := false, part_broken := false,
		last_impact := Vector3.INF, hold := 0.0) -> void:
	if game != null and is_instance_valid(source) and damage > 0.0:
		game.audio.av.show_hit(source, world_pos)
	var spark_slot := spark_next
	spark_next = (spark_next + 1) % CAP
	spark_age[spark_slot] = 0.0
	spark_hold[spark_slot] = hold
	var final_blow := last_impact.is_finite()
	var spark_height := 1.4 if height > 2.0 else SPARK_UP
	var tusk_broken := false
	if part_broken and is_instance_valid(source):
		spark_height = float(source.get_meta(&"fracture_height", spark_height))
		tusk_broken = source.has_meta(&"tusk_outward")
	spark_world[spark_slot] = world_pos + Vector3.UP * spark_height
	if tusk_broken:
		spark_world[spark_slot] += source.get_meta(&"tusk_outward") * 0.9
	if part_broken and is_instance_valid(camera):
		# Keep an orthographic fracture centered on the limb and in front of the body.
		spark_world[spark_slot] += camera.global_basis.z.normalized() * 3.25
	if final_blow:
		spark_world[spark_slot] = last_impact
		if is_instance_valid(camera):
			# Bring the brush to the front surface without moving it in the orthographic view.
			spark_world[spark_slot] += camera.global_basis.z.normalized() * 3.6
		spark_kind[spark_slot] = BORG_LAST_HIT
	elif part_broken:
		spark_kind[spark_slot] = TUSK_BREAK if tusk_broken else PART_BREAK
	else:
		spark_kind[spark_slot] = 2 if defeated else (1 if is_crit and heavy else 0)
	if not sparks.is_empty():
		var mark := sparks[spark_slot]
		mark.texture = Painted.DELIVERY if part_broken else (Painted.SPELLS if defeated else Painted.BLADE)
		mark.pixel_size = float(Painted.CELL_COUNT) / mark.texture.get_width()
		# The visible material samples the same sheet as the frame rectangle.
		mark.material_override = Painted.material_for(mark.texture)
		mark.position = spark_world[spark_slot] + Vector3.DOWN * (0.06 if defeated else 0.0)
		mark.show()
		_update_spark(spark_slot)
	queue_redraw()
	if not show_number:
		return
	var id: int = 0 if source == null else source.get_instance_id()
	var stack := 0.0
	if id != 0:
		for i in CAP:
			if active[i] and owner_id[i] == id and age[i] < STACK_WINDOW:
				stack = maxf(stack, lift[i] + STACK_LIFT)
	var slot := next
	next = (next + 1) % CAP
	var value := roundi(damage)
	if not text_cache.has(value):
		text_cache[value] = str(value)
	var s: String = text_cache[value]
	var px := 44 if final_blow else (34 if heavy else 22)
	active[slot] = 1
	age[slot] = -hold
	world[slot] = world_pos + Vector3.UP * height
	jitter[slot] = rng.randf_range(-10.0, 10.0)
	lift[slot] = stack
	size_px[slot] = px
	crit[slot] = 1 if is_crit or final_blow else 0
	owner_id[slot] = id
	texts[slot] = s
	width[slot] = SANS.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x


func _process(delta: float) -> void:
	var town: bool = game != null and not game.visiting.is_empty()
	if town:
		if visible:
			clear()
		visible = false
		return
	visible = true
	var any := false
	for i in CAP:
		if active[i]:
			any = true
			age[i] += delta
			if age[i] >= LIFE:
				active[i] = 0
		if spark_age[i] >= 0.0:
			any = true
			spark_age[i] += delta
			if spark_age[i] >= SPARK_LIFETIMES[spark_kind[i]] + spark_hold[i]:
				spark_age[i] = -1.0
				if not sparks.is_empty():
					sparks[i].hide()
			elif not sparks.is_empty():
				_update_spark(i)
	if any:
		queue_redraw()


func _draw() -> void:
	var cam := camera
	if cam == null or not cam.current:
		return
	for i in CAP:
		if active[i]:
			_number(cam, i)


func _update_spark(i: int) -> void:
	var kind := spark_kind[i]
	var row := 1 if kind in [PART_BREAK, TUSK_BREAK] else (0 if kind == 2 else 3)
	var phase := maxf(0.0, spark_age[i] - spark_hold[i]) / float(SPARK_LIFETIMES[kind])
	var mark := sparks[i]
	var extent: float = SPARK_SIZE[kind]
	mark.scale = Vector3.ONE * extent
	var opacity: float = SPARK_OPACITY[kind]
	var fade_start := 0.18 if kind == TUSK_BREAK else 0.70
	Painted.sample(mark, row, phase, opacity * (1.0 - smoothstep(fade_start, 1.0, phase)))


func _number(cam: Camera3D, i: int) -> void:
	if cam.is_position_behind(world[i]):
		return
	var t := maxf(0.0, age[i])
	var k := t / LIFE
	var rise := RISE * (1.0 - (1.0 - k) * (1.0 - k))
	var at := cam.unproject_position(world[i]) + Vector2(jitter[i], -rise - lift[i])
	var pop := lerpf(0.90, 0.79, minf(t / POP_TIME, 1.0))
	var alpha := clampf((LIFE - t) / FADE_TIME, 0.0, 1.0)
	var px := size_px[i]
	var fill := CRIT if crit[i] else NORMAL
	fill.a = alpha
	var edge := OUTLINE
	edge.a = alpha
	draw_set_transform(at, 0.0, Vector2(pop, pop))
	var base := Vector2(-width[i] * 0.5, px * 0.35)
	draw_string_outline(SANS, base, texts[i], HORIZONTAL_ALIGNMENT_LEFT, -1, px, 3, edge)
	draw_string(SANS, base, texts[i], HORIZONTAL_ALIGNMENT_LEFT, -1, px, fill)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

extends Node3D
## Transient visual only. Start, end and intermediate chain hits are in field space.
const Painted := preload("res://art/combat_library/painted_vfx.gd")
const CATALOG := preload("res://art/combat_library/effects.json")
const RUSH_DUST := preload("res://art/combat_library/particles/rush_dust.png")
const RUSH_BRUSHES := ["rush_start", "rush_wake", "rush_ground", "borg_stomp", "borg_fall_dust"]
# Each row has four frames. Local marks retain the original effect lifetimes.
const LOCAL_BRUSHES := {
	"frost_field": [Painted.ZONES, 0, true],
	"poison_pool": [Painted.ZONES, 1, true],
	"root": [Painted.CONDITIONS, 0, false],
	"stun": [Painted.CONDITIONS, 1, false],
	"silence": [Painted.CONDITIONS, 2, false],
	"slow": [Painted.ZONES, 2, true],
	"lift": [Painted.CONDITIONS, 3, false],
	"summon": [Painted.MANIFEST, 0, false],
	"ward": [Painted.MANIFEST, 1, false],
	"mirror": [Painted.MANIFEST, 2, false],
	"metamorphosis": [Painted.MANIFEST, 3, false],
	"resurrection": [Painted.SUPPORT, 0, false],
	"mend": [Painted.SUPPORT, 1, false],
	"reflect": [Painted.SUPPORT, 2, false],
	"haste": [Painted.SUPPORT, 3, false],
}
const LINK_ROWS := {"chain_lightning": 0, "chain_heal": 1, "life_leech": 2, "fork_trace": 3}
const SHOT_ROWS := {"arrow": 0, "ember": 1, "frost_lance": 2, "arcane_missile": 3, "volley": 0}
const MAX_BURSTS := 32
static var particle_materials := {}
var effect_id: String
var spec: Dictionary
var motion: String
var tint: Color
var points := PackedVector3Array()
var motes: Array[Sprite3D] = []
var painting: Sprite3D
var marks: Array[Sprite3D] = []
var dust: Array[Sprite3D] = []
var tracked_target: WeakRef
var target_radius := 1.0
var head_height: float
var age := 0.0

static func emit(field: Node3D, id: String, start: Vector3, end: Vector3, via := PackedVector3Array(), target: Node3D = null, target_height := 1.4) -> Node3D:
	if not CATALOG.data.has(id) or via.size() > 10:
		return null
	var count := int(field.get_meta(&"combat_art_count", 0))
	if count >= MAX_BURSTS:
		return null
	var burst := new()
	burst.effect_id = id
	burst.spec = CATALOG.data[id]
	burst.motion = burst.spec.motion
	burst.tint = Color(burst.spec.color)
	burst.head_height = maxf(0.0, target_height)
	if is_instance_valid(target):
		burst.tracked_target = weakref(target)
		if id == "root" and "radius" in target:
			burst.target_radius = maxf(1.0, float(target.get("radius")))
	burst.points.append(start)
	burst.points.append_array(via)
	burst.points.append(end)
	field.add_child(burst)
	field.set_meta(&"combat_art_count", count + 1)
	burst.tree_exiting.connect(func(): field.set_meta(&"combat_art_count", int(field.get_meta(&"combat_art_count", 1)) - 1), CONNECT_ONE_SHOT)
	burst._build()
	burst.sample(0.0)
	return burst

func _build() -> void:
	if effect_id in RUSH_BRUSHES:
		_build_rush()
		return
	if motion == "painted":
		var sheet := Painted.BLADE
		var ground := effect_id in ["shockwave", "fire_nova"]
		match effect_id:
			"shockwave", "fire_nova":
				sheet = Painted.GROUND
			"blink", "shield":
				sheet = Painted.ACTION
			"level_gain":
				sheet = Painted.MAGIC
		painting = Painted.sprite(sheet, ground)
		add_child(painting)
		if effect_id == "shockwave":
			for i in 8:
				_add_mote(_particles("tremor_grit_%d" % (1 + i % 3)))
			for i in 7:
				var puff := _add_mark(Painted.DELIVERY, false, true, false)
				puff.flip_h = i % 2 == 1
				dust.append(puff)
		elif effect_id == "fire_nova":
			for i in 6:
				_add_mote(_particles("fire_01"))
		return
	if LINK_ROWS.has(effect_id):
		for i in range(1, points.size()):
			marks.append(_add_mark(Painted.LINKS, false, false))
	elif SHOT_ROWS.has(effect_id):
		for i in (3 if effect_id == "volley" else 1):
			marks.append(_add_mark(Painted.PROJECTILES, false, false))
	elif LOCAL_BRUSHES.has(effect_id):
		var brush: Array = LOCAL_BRUSHES[effect_id]
		painting = _add_mark(brush[0], brush[2], true, effect_id != "root")
		if effect_id in ["summon", "ward", "resurrection"]:
			marks.append(_add_mark(Painted.ZONES, true))
	if int(spec.count) == 0:
		return
	var material := _particles(str(spec.art))
	for i in int(spec.count):
		var brush := material
		if motion == "storm":
			if i % 6 == 0:
				brush = _particles("smoke_04")
			elif i % 5 == 0:
				brush = _particles("star_04")
		_add_mote(brush)



func _add_mark(sheet: Texture2D, ground := false, billboard := true, additive := true) -> Sprite3D:
	var mark := Painted.sprite(sheet, ground, billboard, additive)
	add_child(mark)
	return mark


func _build_rush() -> void:
	if effect_id == "rush_wake":
		painting = _add_mark(Painted.ACTION, false, false)
	elif motion != "dust":
		painting = _add_mark(Painted.SPELLS, true)
	if effect_id == "rush_ground" or motion == "dust":
		for i in 6:
			_add_mote(_particles("tremor_grit_%d" % (1 + i % 3)))
	var count := 11 if effect_id == "borg_fall_dust" else (4 if effect_id == "rush_start" else 7)
	for i in count:
		var puff := Sprite3D.new()
		puff.texture = RUSH_DUST
		puff.pixel_size = 1.0 / RUSH_DUST.get_width()
		puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		puff.material_override = Painted.material_for(RUSH_DUST, false, true, false)
		puff.flip_h = i % 2 != 0
		add_child(puff)
		dust.append(puff)


func _sample_borg_fall_dust(start: Vector3, end: Vector3, t: float) -> void:
	var fade := 1.0 - smoothstep(0.19, 1.0, t)
	var spread := ease(t, 0.48)
	var view := _camera_basis()
	var flank := (end - start).normalized().cross(Vector3.UP)
	if flank.dot(view.z) < 0.0:
		flank = -flank
	for i in dust.size():
		var puff := dust[i]
		var fraction := float(i) / (dust.size() - 1)
		var near := float(i % 3) / 2.0
		var at := start.lerp(end, fraction) + flank * (0.35 + 0.54 * near + spread * (0.68 + 1.22 * near))
		at.y += 0.25 + near * 0.22 + spread * 0.46
		# Keep the low painted layer in front of the flank in the orthographic view.
		puff.position = at + view.z * 1.4
		puff.scale = Vector3(2.08 + spread * 1.38, 1.08 + spread * 0.46, 1.0) * (0.83 + 0.20 * near)
		var earth := Color("#c39564").lerp(Color("#f3dcb2"), near)
		puff.modulate = Color(earth, fade * (0.93 + 0.07 * near))
	for i in motes.size():
		var chip := motes[i]
		chip.position = start.lerp(end, (i + 0.5) / motes.size()) + flank * (0.56 + spread * 1.45)
		chip.position.y += 0.13 + sin(PI * t) * (0.40 + i % 3 * 0.12)
		chip.rotation = Vector3(0.64, i * 2.4, i + t * 4.0)
		chip.scale = Vector3.ONE * (0.19 + i % 3 * 0.04)
		chip.modulate.a = fade * smoothstep(0.0, 0.12, t)


func _sample_rush(start: Vector3, end: Vector3, t: float, size: float) -> void:
	var trail := effect_id == "rush_wake"
	var launch := effect_id == "rush_start"
	var fade := 1.0 - smoothstep(0.22, 1.0, t)
	var direction := start.direction_to(end)
	var camera := get_viewport().get_camera_3d()
	var behind := -direction
	if trail:
		var tail := start.lerp(end, t * 0.70)
		painting.global_position = (tail + end) * 0.5 + Vector3.UP * 0.70
		if camera:
			var view := camera.global_basis.orthonormalized()
			var on_screen := Painted.camera_vector(view, end - tail)
			painting.global_basis = (view * Basis(Vector3.BACK, on_screen.angle())).scaled_local(
				Vector3((on_screen.length() + 0.18) * 1.28, 0.51 + 0.20 * t, 1.0))
		painting.modulate = Color("#e4bd89")
		Painted.sample(painting, 0, t, 0.62 * fade)
	elif painting != null:
		painting.position = start + behind * 0.28 + Vector3.UP * 0.035 if launch else end + Vector3.UP * 0.15
		var radius := size * lerpf(0.82, 1.20, t)
		painting.scale = Vector3.ONE * radius
		Painted.sample(painting, 1, 0.28 + t * 0.72, fade * (0.45 if launch else 0.95))
	for i in motes.size():
		var chip := motes[i]
		var angle := i * TAU / motes.size() + 0.36
		var radial := Vector3(cos(angle), 0, sin(angle))
		chip.position = end + radial * (0.44 + t * (1.55 + i % 3 * 0.24))
		chip.position.y += 0.15 + sin(PI * t) * (0.50 + i % 3 * 0.13)
		chip.rotation = Vector3(0.64, angle, i + t * 4.0)
		chip.scale = Vector3.ONE * (0.22 + i % 3 * 0.04)
		chip.modulate.a = fade * smoothstep(0.0, 0.20, t)
	for i in dust.size():
		var puff := dust[i]
		var fraction := (i + 0.5) / dust.size()
		var side := -1.0 if i % 2 == 0 else 1.0
		puff.scale = Vector3.ONE * (0.91 + fraction * 0.30 + t * 0.95)
		if launch:
			var spread := behind.cross(Vector3.UP) * side * (0.20 + fraction * 0.43 + t * 0.49)
			puff.position = start + behind * (0.50 + fraction * 0.36 + t * 0.44) + spread
			puff.position.y += 0.13 + 0.06 * fraction + t * 0.21
			puff.scale *= 0.83
			var earth := Color("#754625") if i % 2 == 0 else Color("#ba8951")
			puff.modulate = Color(earth, fade * 0.85)
			continue
		var scatter := Vector3(cos(i * 2.4), 0, sin(i * 2.4))
		var origin := end
		if trail:
			origin = start.lerp(end, fraction)
			scatter = direction.cross(Vector3.UP) * side - direction * 0.35
		puff.position = origin + scatter * ((0.48 if trail else 0.80) + t * (0.69 + fraction * 0.77))
		puff.position.y += 0.29 + t * 0.64
		puff.modulate = Color(0.63, 0.43, 0.30, 0.94 * fade)


func _add_mote(brush: StandardMaterial3D) -> void:
	var sprite := Sprite3D.new()
	sprite.texture = brush.albedo_texture
	sprite.pixel_size = 1.0 / sprite.texture.get_width()
	sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sprite.material_override = brush
	add_child(sprite)
	motes.append(sprite)


static func _particles(file: String) -> StandardMaterial3D:
	if particle_materials.has(file):
		return particle_materials[file]
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load("res://art/combat_library/particles/%s.png" % file)
	mat.vertex_color_use_as_albedo = true
	var chip := file.begins_with("tremor_grit_")
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED if chip else BaseMaterial3D.BILLBOARD_ENABLED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX if chip else BaseMaterial3D.BLEND_MODE_ADD
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.billboard_keep_scale = true
	mat.render_priority = 1
	particle_materials[file] = mat
	return mat


func _process(delta: float) -> void:
	age += delta
	if age >= float(spec.seconds):
		queue_free()
	else:
		sample(age / float(spec.seconds))

## Both the playback loop and the review camera use this normalized animation phase.
func sample(phase: float) -> void:
	if tracked_target:
		var target := tracked_target.get_ref() as Node3D
		if not is_instance_valid(target) or target.is_queued_for_deletion():
			hide()
			queue_free()
			return
		points[-1] = (get_parent() as Node3D).to_local(target.global_position)
	var t := clampf(phase, 0, 1)
	var start := points[0]
	var end := points[-1]
	var rad := float(spec.radius)
	if effect_id == "borg_fall_dust":
		_sample_borg_fall_dust(start, end, t)
		return
	if effect_id in RUSH_BRUSHES:
		_sample_rush(start, end, t, rad)
		return
	if motion == "painted":
		var size := rad
		var row := 3
		painting.position = end + Vector3.UP * 0.78
		match effect_id:
			"cleave":
				row = 1
				painting.flip_h = (end - start).dot(get_viewport().get_camera_3d().global_basis.x) < 0.0 if get_viewport().get_camera_3d() else false
			"shockwave", "fire_nova":
				row = 0 if effect_id == "shockwave" else 3
				painting.position.y = end.y + 0.10
			"blink":
				row = 0
				var camera := get_viewport().get_camera_3d()
				if camera:
					painting.flip_h = (end - start).dot(camera.global_basis.x) < 0.0
				painting.position = start.lerp(end, 0.67) + Vector3.UP * 0.89
				size = maxf(rad, start.distance_to(end) + 0.7)
			"shield":
				row = 1
				painting.position.y = end.y + 1.14
			"level_gain":
				row = 0
		painting.scale = Vector3.ONE * size
		Painted.sample(painting, row, t, 0.94 * (1.0 - smoothstep(0.77, 1.0, t)))
		if effect_id == "shockwave":
			_sample_tremor_motes(end, t, rad)
		elif effect_id == "fire_nova":
			_sample_fire_motes(end, t, rad)
		return
	var alpha := smoothstep(0.0, 0.09, t + 0.035) * (1.0 - smoothstep(0.65, 1.0, t))
	var flight := end - start
	if LINK_ROWS.has(effect_id):
		_sample_links(t, alpha)
	elif SHOT_ROWS.has(effect_id):
		_sample_shots(t, alpha, start, end, rad)
	elif painting:
		_sample_local(t, alpha, end, rad)
	for i in motes.size():
		var frac := i / float(motes.size())
		var ang := TAU * frac
		var radial := Vector3(cos(ang), 0, sin(ang))
		var pos := end
		var size := rad
		var opacity := alpha
		match motion:
			"bolt", "fan":
				var f := t if motion == "fan" else maxf(0.0, t - i * 0.047)
				pos = start.lerp(end, f) + Vector3.UP * (0.9 + 0.18 * sin(f * PI))
				if motion == "fan":
					pos += flight.normalized().cross(Vector3.UP) * (i - (motes.size() - 1) * 0.5) * 0.65
				size *= 1.0 - frac * 0.70
			"arc", "link":
				var clock := 1.0 - t if effect_id == "life_leech" else t
				var f := fposmod(clock + frac, 1.0) * (points.size() - 1)
				var k := mini(int(f), points.size() - 2)
				pos = points[k].lerp(points[k + 1], f - k) + Vector3.UP * 0.9
			"storm":
				var r := rad * (0.23 + 0.53 * fposmod(i * 0.381966 + t * 0.8, 1.0))
				ang += t * TAU * (0.42 + 0.14 * (i % 4))
				pos += Vector3(cos(ang) * r, 0.16 + (0.13 + frac) * t * 1.6, sin(ang) * r)
				size = 0.24 + 0.33 * fposmod(i * 0.618034, 1.0)
				opacity *= (1.0 - t * 0.38) * (0.52 + 0.48 * sin(PI * fposmod(t + frac, 1.0)))
				if i % 6 == 0:
					size *= 2.8
					opacity *= 0.47
				elif i % 5 == 0:
					size *= 1.5
					pos.y += 0.26 * t
			"field", "ring":
				pos += radial * rad * (0.4 + t * 0.7) + Vector3.UP * (0.23 + 0.18 * sin(t * PI + ang))
				size *= 0.85
			"crown":
				ang -= t * TAU
				pos += Vector3(cos(ang) * 0.72, head_height + 0.29, sin(ang) * 0.72)
				size *= 0.62
			"echo":
				pos += Vector3(-frac * 0.8, 0.45 + frac * 0.6, frac * 0.5)
				opacity *= 1.0 - frac * 0.6
			"rise":
				pos += radial * (0.24 + frac * 0.26) + Vector3.UP * (0.24 + fposmod(t + frac, 1.0) * 1.9)
			"portal", "seal", "guard", "morph":
				pos += radial * (0.4 + t * 0.55) * rad + Vector3.UP * (0.26 + fposmod(t + frac, 1.0) * 1.0)
				size *= 0.6
		motes[i].position = pos
		motes[i].scale = Vector3.ONE * size
		motes[i].modulate = Color(tint, opacity)


func _camera_basis() -> Basis:
	var camera := get_viewport().get_camera_3d()
	return camera.global_basis.orthonormalized() if camera else Basis.IDENTITY


func _sample_links(t: float, alpha: float) -> void:
	var view := _camera_basis()
	var row: int = LINK_ROWS[effect_id]
	for i in marks.size():
		var a := points[i] + Vector3.UP * 0.88
		var b := points[i + 1] + Vector3.UP * 0.88
		var projected := Painted.camera_vector(view, b - a)
		var mark := marks[i]
		mark.visible = projected.length_squared() > 0.003
		if not mark.visible:
			continue
		mark.position = a.lerp(b, 0.5)
		mark.global_basis = view * Basis(Vector3.BACK, projected.angle())
		mark.scale = Vector3(projected.length() * 1.04, 1.46 if row == 0 else 0.85, 1)
		Painted.sample(mark, row, t, alpha)


func _sample_shots(t: float, alpha: float, start: Vector3, end: Vector3, radius: float) -> void:
	var view := _camera_basis()
	var flight := end - start
	var screen := Painted.camera_vector(view, flight)
	if flight.is_zero_approx() and effect_id == "frost_lance":
		screen = Vector2.UP
	var lane := flight.normalized().cross(Vector3.UP)
	for i in marks.size():
		var mark := marks[i]
		mark.position = start.lerp(end, t) + Vector3.UP * (0.9 + 0.18 * sin(t * PI))
		mark.position += lane * (i - (marks.size() - 1) * 0.5) * 0.66
		mark.global_basis = view * Basis(Vector3.BACK, screen.angle())
		mark.scale = Vector3(radius * 1.92, radius * 0.90, 1)
		Painted.sample(mark, SHOT_ROWS[effect_id], t, alpha)


func _sample_local(t: float, alpha: float, end: Vector3, radius: float) -> void:
	var brush: Array = LOCAL_BRUSHES[effect_id]
	if effect_id == "root":
		# Keep the front strands on the feet even when the mesh overlaps their anchor.
		painting.position = end + Vector3.UP * 0.53
		if tracked_target:
			painting.position += _camera_basis().z * (target_radius + 0.42)
		painting.scale = Vector3(1.52 + target_radius * 1.58, 1.62 + target_radius * 0.43, 1.0)
		Painted.sample(painting, brush[1], t, smoothstep(0.0, 0.15, t + 0.055) * (1.0 - smoothstep(0.77, 1.0, t)))
		return
	var offset := 0.87
	var size := radius * 2.24
	var grow := lerpf(0.83, 1.06, t)
	if brush[2]:
		offset = 0.09
	elif effect_id == "stun":
		offset = head_height + 0.27
		size *= 0.78
		grow = 1.0
	elif motion == "rise":
		offset += 0.45 * t
	painting.position = end + Vector3.UP * offset
	painting.scale = Vector3.ONE * size * grow
	Painted.sample(painting, brush[1], t, alpha)
	if not marks.is_empty():
		var seal := marks[0]
		seal.position = end + Vector3.UP * 0.09
		seal.scale = Vector3.ONE * radius * 2.8 * grow
		Painted.sample(seal, 3, t, alpha * 0.73)


func _sample_tremor_motes(center: Vector3, t: float, diameter: float) -> void:
	var view := _camera_basis()
	for i in dust.size():
		var puff := dust[i]
		var phase := clampf((t - (i % 3) * 0.06) / 0.88, 0.0, 1.0)
		var angle := TAU * i / dust.size() + 0.29
		var distance := diameter * lerpf(0.28, 0.62, ease(phase, 0.65))
		var height := 0.36 + (0.64 + 0.14 * (i % 3)) * phase
		puff.position = center + Vector3(cos(angle) * distance, height, sin(angle) * distance)
		puff.scale = Vector3(1.0, 0.82, 1.0) * lerpf(1.55, 2.75, phase) * (0.89 + 0.11 * (i % 4))
		Painted.sample(puff, 2, phase, smoothstep(0.0, 0.25, phase) * (1.0 - smoothstep(0.62, 1.0, phase)))
	for i in motes.size():
		var mote := motes[i]
		var angle := TAU * i / motes.size() + 0.19
		var distance := diameter * lerpf(0.13, 0.46, t) * (0.83 + (i % 4) * 0.055)
		var height := 0.13 + (0.69 + 0.20 * (i % 3)) * sin(t * PI)
		mote.position = center + Vector3(cos(angle) * distance, height, sin(angle) * distance)
		mote.global_basis = view * Basis(Vector3.BACK, angle + t * 5.0)
		mote.scale = Vector3.ONE * (0.38 + (i % 4) * 0.085)
		mote.modulate = Color(Color.WHITE, 0.91 * (1.0 - smoothstep(0.65, 1.0, t)))


func _sample_fire_motes(center: Vector3, t: float, diameter: float) -> void:
	for i in motes.size():
		var angle := TAU * i / motes.size() + 0.4
		var lift := sin(clampf(t + i % 3 * 0.08, 0.0, 1.0) * PI)
		var reach := diameter * lerpf(0.13, 0.36, t)
		var flame := motes[i]
		flame.position = center + Vector3(cos(angle) * reach, 0.19 + 0.59 * lift, sin(angle) * reach)
		flame.scale = Vector3(0.83, 1.13 + lift * 0.24, 1.0) * (0.76 + (i % 3) * 0.13)
		flame.modulate = Color(1.0, 0.17 + lift * 0.10, 0.045, 0.85 * lift * (1.0 - smoothstep(0.66, 1.0, t)))

class_name CombatContactFragments
extends MultiMeshInstance3D
## Small torn flakes at the point of a blade or in the expanding cloud of a spore burst.

const LIMIT := 12
const Painted := preload("res://art/combat_library/painted_vfx.gd")
const SPORE_HAZE := preload("res://art/combat_library/spore_haze.gdshader")
const SPORE_BRUSH := preload("res://art/combat_library/particles/rush_dust.png")
const CLOUD_BRUSH := preload("res://art/combat_library/particles/smoke_04.png")
const SOIL_BRUSHES := [
	preload("res://art/combat_library/particles/tremor_grit_1.png"),
	preload("res://art/combat_library/particles/tremor_grit_2.png"),
	preload("res://art/combat_library/particles/tremor_grit_3.png"),
]
const SPORE_COLORS := [Color("#f1c4ee"), Color("#bf76cf"), Color("#e4a4da")]
const HAZE_COLORS := [Color("#e2a898"), Color("#e2c3ae"), Color("#cc939d"), Color("#e5b5a4")]
const SOIL_COUNT := 10
const GOLD_COLORS := [Color("#fff4cf"), Color("#f9d481"), Color("#e7a853"), Color("#fff0a6")]
static var shard: ArrayMesh
var flight := PackedVector3Array()
var origins := PackedVector3Array()
var sizes := PackedVector2Array()
var spins := PackedFloat32Array()
var colors := PackedColorArray()
var view: Basis
var age := 0.0
var duration: float
var gravity: float
var spore_cloud: bool
var haze: Array[Sprite3D] = []
var dirt: Array[Sprite3D] = []
var haze_radius: float
var warning_height: float


static func spore(parent: Node3D, origin: Vector3, warning_center: Vector3, radius: float) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var burst := _make(parent, origin, 32, 0.53, 7.8, true)
	if burst == null:
		return
	burst.warning_height = warning_center.y - origin.y
	burst.haze_radius = radius
	for i in burst.flight.size():
		var angle := i * 2.39996
		var radial := Vector3(cos(angle), 0.0, sin(angle))
		var soil := i < SOIL_COUNT
		var jitter := absf(sin(i * 2.29))
		var pace := lerpf(0.80, 1.30, jitter) if soil else lerpf(0.78, 1.35, jitter)
		var lift := lerpf(1.18, 1.72, jitter) if soil else lerpf(1.72, 2.84, jitter)
		burst.origins[i] = radial * radius * lerpf(0.12, 0.36, jitter)
		burst.origins[i].y = 0.09 if soil else 0.29
		burst.flight[i] = radial * radius * pace + Vector3.UP * lift
		var size := lerpf(0.13, 0.23, jitter) if soil else lerpf(0.08, 0.145, jitter)
		burst.sizes[i] = Vector2(size, size * (0.82 if soil else 0.61))
		burst.spins[i] = sin(i * 3.63) * 12.0
		burst.colors[i] = SPORE_COLORS[i % SPORE_COLORS.size()]
		if soil:
			burst.dirt.append(burst._brush(SOIL_BRUSHES[i % SOIL_BRUSHES.size()]))
	var cloud := _haze_material(CLOUD_BRUSH, warning_center, radius)
	var dust := _haze_material(SPORE_BRUSH, warning_center, radius)
	for i in 8:
		var puff := burst._brush(CLOUD_BRUSH if i % 2 == 0 else SPORE_BRUSH)
		puff.material_override = cloud if i % 2 == 0 else dust
		puff.basis = burst.view
		puff.modulate = HAZE_COLORS[i % HAZE_COLORS.size()]
		puff.flip_h = i % 3 == 0
		burst.haze.append(puff)
	burst._sample()


static func _haze_material(texture: Texture2D, warning_center: Vector3, radius: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SPORE_HAZE
	material.set_shader_parameter(&"brush", texture)
	material.set_shader_parameter(&"warning_center", warning_center)
	material.set_shader_parameter(&"warning_radius", radius)
	return material


func _brush(texture: Texture2D) -> Sprite3D:
	var sprite := Sprite3D.new()
	sprite.texture = texture
	sprite.pixel_size = 1.0 / texture.get_width()
	sprite.material_override = Painted.material_for(texture, false, false, false)
	sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sprite)
	return sprite


static func boot_scuff(parent: Node3D, origin: Vector3, forward: Vector3) -> void:
	var burst := _make(parent, origin, 4, 0.25, 4.0, false)
	if burst == null:
		return
	for i in burst.flight.size():
		var side := forward.cross(Vector3.UP) * (i - 1.5)
		burst.origins[i] = side * 0.10 + Vector3.UP * 0.06
		burst.flight[i] = -forward * (1.0 + i * 0.21) + side * 0.34 + Vector3.UP * (0.36 + 0.09 * i)
		burst.sizes[i] = Vector2(0.13, 0.055) * (1.0 - 0.11 * i)
		burst.spins[i] = cos(i * 2.11) * 3.0
		burst.colors[i] = Color("#9b7b59")
	burst._sample()


static func stomp(parent: Node3D, origin: Vector3, radius: float, weight: float) -> void:
	var soil_count := SOIL_COUNT + roundi(8.0 * weight)
	var burst := _make(parent, origin, soil_count + 4, lerpf(0.31, 0.52, weight), 7.4, false)
	if burst == null:
		return
	# Low clods spread off the planted boot. The flash stays close to contact.
	for i in burst.flight.size():
		var angle := i * 2.399963
		var radial := Vector3(cos(angle), 0.0, sin(angle))
		var soil := i < soil_count
		burst.origins[i] = radial * lerpf(0.10, 0.32, absf(sin(float(i))))
		burst.flight[i] = radial * radius * lerpf(0.55, 1.25, absf(sin(i * 2.34))) * lerpf(0.64, 1.44, weight) \
			+ Vector3.UP * (1.03 if soil else 1.56) * lerpf(0.88, 1.63, weight)
		burst.sizes[i] = (Vector2(0.23, 0.12) if soil else Vector2(0.16, 0.035)) * lerpf(0.86, 1.32, weight)
		burst.spins[i] = cos(i * 2.84) * 6.0
		burst.colors[i] = Color("#a6835b") if soil else GOLD_COLORS[i % GOLD_COLORS.size()]
	burst._sample()


static func sparks(parent: Node3D, origin: Vector3, camera_basis: Basis, angle: float, wide: bool) -> void:
	var burst := _make(parent, origin, 11 if wide else 6, 0.29, 3.5, false)
	if burst == null:
		return
	for i in burst.flight.size():
		var spread := angle + (PI if i % 2 else 0.0) + sin(i * 3.23 + 0.76) * 0.82
		var speed := 2.4 + 3.0 * absf(sin(i * 9.49))
		burst.flight[i] = (camera_basis.x * cos(spread) + camera_basis.y * sin(spread)) * speed
		burst.sizes[i] = Vector2(0.16 + 0.20 * absf(sin(i * 3.87)), 0.028 + 0.035 * absf(cos(i * 1.81)))
		burst.spins[i] = sin(i * 4.83) * 5.0
		burst.colors[i] = GOLD_COLORS[i % GOLD_COLORS.size()]
	burst._sample()


static func _make(parent: Node3D, at: Vector3, count: int, life: float, gravity_down: float, spores: bool) -> CombatContactFragments:
	var camera := parent.get_viewport().get_camera_3d()
	var active := int(parent.get_meta(&"contact_bursts", 0))
	if camera == null or active >= LIMIT or not camera.is_position_in_frustum(at):
		return null
	var burst := new()
	burst.view = camera.global_basis.orthonormalized()
	burst.duration = life
	burst.gravity = gravity_down
	burst.spore_cloud = spores
	burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	burst.multimesh = MultiMesh.new()
	burst.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	burst.multimesh.use_colors = true
	burst.multimesh.mesh = _shard_mesh()
	burst.multimesh.instance_count = count - SOIL_COUNT if spores else count
	burst.flight.resize(count)
	burst.origins.resize(count)
	burst.sizes.resize(count)
	burst.spins.resize(count)
	burst.colors.resize(count)
	parent.add_child(burst)
	burst.global_position = at
	parent.set_meta(&"contact_bursts", active + 1)
	burst.tree_exiting.connect(func():
		parent.set_meta(&"contact_bursts", int(parent.get_meta(&"contact_bursts", 1)) - 1), CONNECT_ONE_SHOT)
	return burst


func _process(delta: float) -> void:
	age += delta
	if age >= duration:
		queue_free()
		return
	_sample()


func _sample() -> void:
	var fade := 1.0 - smoothstep(0.24, 1.0, age / duration)
	for i in flight.size():
		var offset := origins[i] + flight[i] * age - Vector3.UP * 0.5 * gravity * age * age
		var direction := atan2(flight[i].dot(view.y), flight[i].dot(view.x))
		var turn := direction + age * spins[i]
		var stretch := 1.0 - 0.45 * age / duration
		var opacity := fade
		if spore_cloud:
			stretch = 0.65 + 0.35 * fade
			# The camera rays land on the same plane as the visible warning rim.
			var ground := offset - view.z * ((offset.y - warning_height) / view.z.y)
			var room := haze_radius - Vector2(ground.x, ground.z).length()
			var edge := sizes[i].x / view.z.y
			opacity *= smoothstep(edge, edge + 0.22, room)
		var size := Vector3(sizes[i].x * stretch, sizes[i].y, 1.0)
		var basis := (view * Basis(Vector3.BACK, turn)).scaled_local(size)
		var pose := Transform3D(basis, offset)
		if i < dirt.size():
			dirt[i].transform = pose
			dirt[i].modulate.a = opacity * (1.0 - smoothstep(0.18, 0.29, age))
			continue
		multimesh.set_instance_transform(i - dirt.size(), pose)
		var pigment := colors[i]
		pigment.a = opacity
		multimesh.set_instance_color(i - dirt.size(), pigment)
	for i in haze.size():
		var angle := TAU * i / haze.size() + sin(i * 2.17) * 0.23
		var drift := Vector3(cos(angle), 0.0, sin(angle))
		var puff := haze[i]
		var spread := 1.0 - pow(1.0 - age / duration, 3.0)
		var irregularity := 0.91 + 0.11 * sin(i * 5.37)
		puff.position = drift * haze_radius * (0.15 + 0.36 * spread) * irregularity
		puff.position.y = 0.29 + (0.30 + 0.35 * irregularity) * spread
		puff.scale = Vector3(1.6 + 0.76 * spread, 0.89 + 0.62 * spread, 1.0) * irregularity
		puff.modulate.a = 0.73 * (1.0 - smoothstep(0.085, 0.33, age)) * lerpf(0.68, 1.0, smoothstep(0.0, 0.046, age))


static func _shard_mesh() -> ArrayMesh:
	if shard != null:
		return shard
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	paint.vertex_color_use_as_albedo = true
	var brush := SurfaceTool.new()
	brush.begin(Mesh.PRIMITIVE_TRIANGLES)
	brush.set_material(paint)
	var points := [Vector2(-0.83, -0.08), Vector2(-0.18, 0.56), Vector2(0.42, 0.32),
		Vector2(0.86, 0.04), Vector2(-0.03, -0.52), Vector2(-0.45, -0.24)]
	for i in points.size():
		brush.set_color(Color(1.0, 0.99, 0.94, 1.0))
		brush.add_vertex(Vector3(0.0, 0.06, 0.0))
		for j: int in [i, (i + 1) % points.size()]:
			brush.set_color(Color(0.80, 0.71, 0.60, 0.37 if j == 0 or j == 3 else 0.76))
			brush.add_vertex(Vector3(points[j].x, points[j].y, 0.0))
	shard = brush.commit()
	return shard

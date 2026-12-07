extends RefCounted

const Art := preload("res://town_art.gd")
const MASONRY := preload("res://assets/terrain/brent_paint/masonry.webp")
const OAK := preload("res://assets/terrain/brent_paint/oak.webp")
const WARD_FLAME := preload("res://wardstone_flame.gdshader")
const WARD_HALO := preload("res://wardstone_halo.gdshader")
const WARD_PAINT := preload("res://assets/terrain/brent_paint/ward_crystal.webp")


static func building(parent: Node3D, row: Dictionary) -> void:
	var inn: bool = row.id == "inn"
	var width: float = row.size[0]
	var depth: float = row.size[1]
	var height := 2.50 if inn else 2.70
	var stone := Art.brent_paint(MASONRY)
	var wall := Art.brent_paint(Art.BRENT_WALL) if inn else stone
	var timber := Art.brent_paint(OAK)
	var roof := Art.brent_paint(Art.BRENT_ROOF, Color("ddc2a8") if inn else Color("9fb8bb"))

	_painted_box(parent, Vector3(0, 0.31, 0), Vector3(width + 0.18, 0.62, depth + 0.15), stone)
	_painted_box(parent, Vector3(0, 0.62 + height * 0.5, 0), Vector3(width, height, depth), wall)
	var roof_base := 0.62 + height
	Art.roof(parent, width, depth, roof_base, "755640", roof)
	for face in [-1.0, 1.0]:
		_gable(parent, width, depth * 0.5 * face, roof_base, wall)
		_painted_box(parent, Vector3(0, roof_base - 0.10, face * (depth * 0.5 + 0.04)),
			Vector3(width + 0.15, 0.19, 0.16), timber)
		for x in [-width * 0.47, width * 0.47]:
			_painted_box(parent, Vector3(x, 0.62 + height * 0.5, face * (depth * 0.5 + 0.03)),
				Vector3(0.18, height, 0.18), timber)

	var front := depth * 0.5
	_door(parent, front, timber, stone)
	for side in [-1.0, 1.0]:
		_window(parent, Vector3(side * width * 0.32, 1.68, front), timber, inn)
		_window(parent, Vector3(0, 1.79, depth * 0.29), timber, inn, side, width * 0.5)
	if inn:
		_painted_box(parent, Vector3(-width * 0.30, roof_base + 0.73, -0.38),
			Vector3(0.54, 1.80, 0.61), stone)
		_painted_box(parent, Vector3(-width * 0.30, roof_base + 1.58, -0.38),
			Vector3(0.68, 0.18, 0.75), stone)
		_inn_wheel(parent, -width * 0.5, front, timber)
		_inn_sign(parent, width * 0.32, front)
	else:
		_guild_banners(parent, width, front)


# KayKit uses one colour atlas for the whole forge. Keep its mesh and UVs;
# the finish uses the atlas to distinguish roof, timber and masonry.
static func paint_forge(parent: Node3D) -> void:
	for piece: MeshInstance3D in parent.find_children("*", "MeshInstance3D", true, false):
		for index in piece.mesh.get_surface_count():
			var original := piece.get_active_material(index) as ShaderMaterial
			if original == null or original.get_shader_parameter("use_albedo_texture") != true:
				continue
			var finish := original.duplicate() as ShaderMaterial
			finish.set_shader_parameter("forge_finish", true)
			finish.set_shader_parameter("forge_stone", MASONRY)
			finish.set_shader_parameter("forge_roof", Art.BRENT_ROOF)
			finish.set_shader_parameter("forge_wood", OAK)
			finish.next_pass = Art.ToonKit.ink(0.45)
			piece.set_surface_override_material(index, finish)


static func _painted_box(parent: Node3D, at: Vector3, size: Vector3, paint: ShaderMaterial) -> MeshInstance3D:
	var part := Art.box(parent, at, size, "ffffff")
	part.material_override = paint
	return part


static func _gable(parent: Node3D, width: float, face: float, height: float, paint: ShaderMaterial) -> void:
	var surf := SurfaceTool.new()
	surf.begin(Mesh.PRIMITIVE_TRIANGLES)
	var normal := Vector3.FORWARD if face < 0.0 else Vector3.BACK
	var tip := Vector3(0, width * 0.355, 0)
	var a := Vector3(-width * 0.5, -0.04, 0)
	var b := Vector3(width * 0.5, -0.04, 0)
	for vertex: Vector3 in ([a, tip, b] if face > 0.0 else [b, tip, a]):
		surf.set_normal(normal)
		surf.add_vertex(vertex)
	surf.index()
	var mesh := Art.mesh(parent, surf.commit(), Vector3(0, height, face), "ffffff")
	mesh.material_override = paint


static func _door(parent: Node3D, front: float, timber: ShaderMaterial, stone: ShaderMaterial) -> void:
	for step in 2:
		_painted_box(parent, Vector3(0, 0.09 + 0.14 * step, front + 0.30 - 0.10 * step),
			Vector3(1.42 - 0.12 * step, 0.18 + 0.14 * step, 0.56 - 0.13 * step), stone)
	Art.box(parent, Vector3(0, 1.13, front + 0.05), Vector3(1.14, 1.75, 0.17), "463d32")
	_painted_box(parent, Vector3(0, 1.11, front + 0.16), Vector3(0.91, 1.63, 0.10), timber)
	for x in [-0.56, 0.56]:
		_painted_box(parent, Vector3(x, 1.16, front + 0.15), Vector3(0.17, 1.78, 0.22), stone)
	_painted_box(parent, Vector3(0, 2.05, front + 0.15), Vector3(1.31, 0.21, 0.24), stone)
	Art.box(parent, Vector3(0.30, 1.06, front + 0.24), Vector3(0.08, 0.10, 0.06), "c79b58")


static func _window(parent: Node3D, at: Vector3, timber: ShaderMaterial, inn: bool,
		side := 0.0, half_width := 0.0) -> void:
	var mount := Node3D.new()
	parent.add_child(mount)
	mount.position = at if side == 0.0 else Vector3(side * half_width, at.y, at.z)
	mount.rotation.y = side * PI * 0.5
	_painted_box(mount, Vector3(0, 0, 0.07), Vector3(0.81, 0.92, 0.15), timber)
	Art.box(mount, Vector3(0, 0, 0.16), Vector3(0.59, 0.66, 0.05), "dea962" if inn else "a58c5c")
	Art.box(mount, Vector3(0, 0, 0.20), Vector3(0.06, 0.69, 0.06), "5a4434")
	Art.box(mount, Vector3(0, -0.04, 0.20), Vector3(0.63, 0.06, 0.06), "5a4434")
	_painted_box(mount, Vector3(0, -0.43, 0.16), Vector3(0.94, 0.11, 0.32), timber)
	if inn and side == 0.0:
		_painted_box(mount, Vector3(0, -0.56, 0.27), Vector3(0.78, 0.20, 0.30), timber)
		for i in 5:
			var x := (float(i) - 2.0) * 0.13
			Art.cylinder(mount, Vector3(x, -0.42 + float(i % 2) * 0.065, 0.30), 0.075, 0.20,
				"6d7748", 0.032)
			Art.cylinder(mount, Vector3(x, -0.31 + float(i % 2) * 0.065, 0.30), 0.056, 0.065,
				"cda467" if i % 2 == 0 else "ad6f60", 0.066)


static func _inn_wheel(parent: Node3D, side: float, front: float, timber: ShaderMaterial) -> void:
	var mount := Node3D.new()
	parent.add_child(mount)
	mount.position = Vector3(side - 0.17, 1.11, front - 0.12)
	mount.rotation.y = -0.38
	var rim := TorusMesh.new()
	rim.inner_radius = 0.72
	rim.outer_radius = 0.91
	rim.rings = 14
	rim.ring_segments = 8
	var wheel := Art.mesh(mount, rim, Vector3.ZERO, "ffffff")
	wheel.rotation.x = PI * 0.5
	wheel.material_override = timber
	for i in 8:
		var theta := TAU * float(i) / 8.0
		var radial := Vector3(sin(theta), cos(theta), 0)
		var spoke := _painted_box(mount, radial * 0.41, Vector3(0.11, 0.78, 0.11), timber)
		spoke.rotation.z = -theta
		var paddle := _painted_box(mount, radial * 0.87, Vector3(0.11, 0.24, 0.28), timber)
		paddle.rotation.z = -theta
	var axle := Art.cylinder(mount, Vector3(0, 0, -0.02), 0.15, 0.41, "655340")
	axle.rotation.x = PI * 0.5


static func _inn_sign(parent: Node3D, x: float, front: float) -> void:
	Art.box(parent, Vector3(x, 2.65, front + 0.23), Vector3(0.13, 0.12, 0.57), "624935")
	Art.box(parent, Vector3(x, 2.40, front + 0.45), Vector3(0.64, 0.39, 0.095), "755138")
	Art.box(parent, Vector3(x, 2.39, front + 0.51), Vector3(0.42, 0.075, 0.035), "e8bc78")
	var bowl := Art.cylinder(parent, Vector3(x, 2.34, front + 0.52), 0.13, 0.12, "c58d53", 0.20)
	bowl.scale.z = 0.13


static func _guild_banners(parent: Node3D, width: float, front: float) -> void:
	for x in [-width * 0.32, width * 0.32]:
		Art.box(parent, Vector3(x, 3.03, front + 0.14), Vector3(0.99, 0.09, 0.21), "8d6a44")
		Art.box(parent, Vector3(x, 2.58, front + 0.14), Vector3(0.83, 0.86, 0.08), "344d4d")
		for edge in [-0.36, 0.36]:
			Art.box(parent, Vector3(x + edge, 2.59, front + 0.19), Vector3(0.035, 0.77, 0.035), "ac8554")
		Art.box(parent, Vector3(x, 2.19, front + 0.19), Vector3(0.78, 0.055, 0.04), "c3a06a")
		_banner_sword(parent, Vector3(x, 2.60, front + 0.213), -0.61, "dcbb83")
		_banner_sword(parent, Vector3(x, 2.60, front + 0.240), 0.61, "fff0c7")
	# A posted parchment beside the entrance gives the hall an identifiable purpose.
	Art.box(parent, Vector3(0.88, 1.25, front + 0.11), Vector3(0.46, 0.53, 0.14), "694e39")
	Art.box(parent, Vector3(0.88, 1.25, front + 0.20), Vector3(0.31, 0.37, 0.045), "d9b97b")
	for y in [1.16, 1.23, 1.30, 1.37]:
		Art.box(parent, Vector3(0.88, y, front + 0.226), Vector3(0.21, 0.022, 0.021), "947650")


static func _banner_sword(parent: Node3D, at: Vector3, angle: float, blade_color: String) -> void:
	var emblem := Node3D.new()
	parent.add_child(emblem)
	emblem.position = at
	emblem.rotation.z = angle
	Art.box(emblem, Vector3(0, 0.105, 0), Vector3(0.095, 0.36, 0.022), blade_color)
	var tip := Art.box(emblem, Vector3(0, 0.283, 0), Vector3(0.068, 0.068, 0.022), blade_color)
	tip.rotation.z = PI * 0.25
	Art.box(emblem, Vector3(0, -0.095, 0), Vector3(0.29, 0.072, 0.032), "efc17b")
	Art.box(emblem, Vector3(0, -0.188, 0), Vector3(0.080, 0.135, 0.032), "c49a72")
	Art.box(emblem, Vector3(0, -0.267, 0), Vector3(0.122, 0.065, 0.032), "ecd1a0")


static func wardstone(parent: Node3D) -> void:
	var body := Node3D.new()
	body.name = "NexusPlinth"
	parent.add_child(body)
	var stone := Art.brent_paint(MASONRY)
	var dark_stone := Art.brent_paint(MASONRY, Color("bac0a0"))
	for row in [[0.08, 1.17, 0.16, 1.13], [0.29, 1.02, 0.32, 0.95],
			[0.50, 1.01, 0.12, 1.01], [0.75, 0.80, 0.39, 0.64],
			[1.00, 0.70, 0.14, 0.66], [1.12, 0.59, 0.11, 0.53]]:
		var tier := Art.cylinder(body, Vector3(0, row[0], 0), row[1], row[2], "ffffff", row[3])
		tier.material_override = stone if row[0] < 0.60 else dark_stone

	for i in 8:
		var angle := TAU * float(i) / 8.0 + PI * 0.0625
		var radial := Vector3(sin(angle), 0, cos(angle))
		_ward_relief(body, radial, angle)
	for i in 12:
		var angle := TAU * float(i) / 12.0
		var spoke := Vector3(sin(angle), 0, cos(angle))
		var sett := _painted_box(body, spoke * 1.35 + Vector3.UP * 0.018,
			Vector3(0.49, 0.032, 0.26), stone)
		sett.rotation.y = angle
	Art.batch_pieces(body, 0.45)

	var brazier := Node3D.new()
	brazier.name = "WardBrazier"
	parent.add_child(brazier)
	Art.cylinder(brazier, Vector3(0, 1.22, 0), 0.32, 0.16, "52423e", 0.48)
	Art.cylinder(brazier, Vector3(0, 1.31, 0), 0.50, 0.07, "a88051", 0.51)
	Art.cylinder(brazier, Vector3(0, 1.35, 0), 0.43, 0.024, "4d332c", 0.46)
	for i in 8:
		var theta := TAU * i / 8.0
		var coal := Vector3(sin(theta), 0.0, cos(theta)) * (0.18 + 0.04 * (i % 3))
		Art.cylinder(brazier, coal + Vector3.UP * 1.36, 0.10, 0.036,
			"b9663c" if i % 3 == 0 else "734539", 0.065)
	Art.batch_pieces(brazier, 0.38)


static func ward_flame(parent: Node3D) -> MeshInstance3D:
	return _ward_billboard(parent, "WardFlame", Vector3(0, 1.84, 0), Vector2(1.34, 1.34), WARD_FLAME)


static func ward_halo(parent: Node3D) -> MeshInstance3D:
	return _ward_billboard(parent, "WardHalo", Vector3.ZERO, Vector2(2.35, 2.55), WARD_HALO)


static func ward_glint() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = WARD_HALO
	material.set_shader_parameter("painted_surface", true)
	material.set_shader_parameter("ward_paint", WARD_PAINT)
	return material


static func _ward_billboard(parent: Node3D, label: String, at: Vector3, size: Vector2,
		shader: Shader) -> MeshInstance3D:
	var plane := QuadMesh.new()
	plane.size = size
	var material := ShaderMaterial.new()
	material.shader = shader
	var billboard := MeshInstance3D.new()
	billboard.name = label
	billboard.mesh = plane
	billboard.material_override = material
	billboard.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(billboard)
	billboard.position = at
	return billboard


static func _ward_relief(parent: Node3D, radial: Vector3, angle: float) -> void:
	var panel := Node3D.new()
	parent.add_child(panel)
	panel.position = radial * 0.75 + Vector3.UP * 0.73
	panel.rotation.y = angle
	Art.box(panel, Vector3(0, 0, 0), Vector3(0.31, 0.31, 0.12), "484c40")
	Art.box(panel, Vector3(0, 0, 0.070), Vector3(0.25, 0.25, 0.04), "8f774e")
	Art.box(panel, Vector3(0, 0, 0.098), Vector3(0.16, 0.022, 0.020), "ded39b")
	var shard := Art.box(panel, Vector3(0, 0, 0.103), Vector3(0.09, 0.09, 0.025), "a2ddbe")
	shard.rotation.z = PI * 0.25


static func ward_crystal() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var colors := [Color("a4bab0"), Color("f1fff5"), Color("c1e2dc"), Color("d3f8e9"),
		Color("8aa7a3"), Color("aec8c8")]
	var top := Vector3(-0.14, 0.68, 0.04)
	var foot := Vector3(0.09, -0.60, 0.01)
	var belt := _crystal_ring(0.36, 0.13)
	var root := _crystal_ring(0.24, -0.34)
	for i in belt.size():
		var next := (i + 1) % belt.size()
		var color: Color = colors[i]
		var u := float(i) / belt.size()
		var end_u := float(i + 1) / belt.size()
		var mid := (u + end_u) * 0.5
		_facet(surface, [top, belt[next], belt[i]], Vector3(mid, end_u, u), color.lightened(0.12))
		_facet(surface, [belt[i], belt[next], root[i]], Vector3(u, end_u, u), color)
		_facet(surface, [root[i], belt[next], root[next]], Vector3(u, end_u, end_u), color.darkened(0.15))
		_facet(surface, [root[i], root[next], foot], Vector3(u, end_u, mid), color.darkened(0.26))
	return surface.commit()


static func _crystal_ring(radius: float, height: float) -> PackedVector3Array:
	var points := PackedVector3Array()
	for i in 6:
		var theta := (float(i) + 0.25) * TAU / 6.0
		points.append(Vector3(sin(theta) * radius, height + (i % 3 - 1) * 0.06,
			cos(theta) * radius * (1.0 + (i % 2) * 0.23)))
	return points


static func _facet(surface: SurfaceTool, points: Array[Vector3], u: Vector3, color: Color) -> void:
	surface.set_color(color)
	for i in points.size():
		surface.set_uv(Vector2(u[i], (0.68 - points[i].y) / 1.28))
		surface.add_vertex(points[i])

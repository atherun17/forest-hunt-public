extends RefCounted

# All dimensions are in metres. The front of each figure is +Z.
const ToonKit := preload("res://art/toon_kit.gd")
const AssetSlots := preload("res://art/asset_slots.gd")

const INK := "28313a"
const BOOT := "304448"
const CLOTH := "23656c"
const HEM := "4ca69b"
const RED := "d95637"
const SCARLET := "fa7545"
const SAFFRON := "ffc765"
const BONE := "ffe9b3"
const OAK := "794a3d"
const JADE := "9cf0d4"
const FUR := "714457"
const MANE := "a95463"
const ROSE := "dc8180"

static var hero_mesh: ArrayMesh
static var beast_mesh: ArrayMesh


class Sculpt:
	var surfaces := {}

	func triangle(paint: String, a: Vector3, b: Vector3, c: Vector3, outside: Vector3) -> void:
		var normal := (b - a).cross(c - a)
		if normal.length_squared() < 0.0000000001:
			return
		var surface: SurfaceTool
		if not surfaces.has(paint):
			surface = SurfaceTool.new()
			surface.begin(Mesh.PRIMITIVE_TRIANGLES)
			surfaces[paint] = surface
		else:
			surface = surfaces[paint]
		normal = normal.normalized()
		# Godot renders clockwise faces. The lighting normal points outwards.
		var outward := normal.dot(outside) >= 0.0
		if not outward:
			normal = -normal
		surface.set_normal(normal)
		surface.add_vertex(a)
		surface.set_normal(normal)
		surface.add_vertex(c if outward else b)
		surface.set_normal(normal)
		surface.add_vertex(b if outward else c)

	# Ring planes follow the centreline, so the same brush can sculpt a bent
	# tusk, a sleeve or a fold of cloth. Cross-sections are width and depth.
	func stroke(paint: String, points: Array, radii: Array, sides: int = 8) -> void:
		var rings: Array = []
		var side_axis := Vector3.RIGHT
		var first_tangent: Vector3 = (points[1] - points[0]).normalized()
		if absf(first_tangent.dot(side_axis)) > 0.85:
			side_axis = Vector3.FORWARD
		for i in range(points.size()):
			var previous: Vector3 = points[maxi(i - 1, 0)]
			var following: Vector3 = points[mini(i + 1, points.size() - 1)]
			var direction := (following - previous).normalized()
			# Parallel transport keeps ring corners aligned on a turning stroke.
			side_axis = (side_axis - direction * side_axis.dot(direction)).normalized()
			var depth_axis := side_axis.cross(direction)
			var center: Vector3 = points[i]
			var radius: Vector2 = radii[i]
			var ring := PackedVector3Array()
			for s in range(sides):
				var angle := TAU * s / sides
				ring.append(center + side_axis * (cos(angle) * radius.x) + depth_axis * (sin(angle) * radius.y))
			rings.append(ring)
		for i in range(rings.size() - 1):
			var middle: Vector3 = (points[i] + points[i + 1]) * 0.5
			var lower: PackedVector3Array = rings[i]
			var upper: PackedVector3Array = rings[i + 1]
			for s in range(sides):
				var t := (s + 1) % sides
				var outside := (lower[s] + upper[t] + upper[s] + lower[t]) * 0.25 - middle
				triangle(paint, lower[s], upper[s], upper[t], outside)
				triangle(paint, lower[s], upper[t], lower[t], outside)
		var last := rings.size() - 1
		for s in range(sides):
			var t := (s + 1) % sides
			triangle(paint, points[0], rings[0][s], rings[0][t], points[0] - points[1])
			triangle(paint, points[last], rings[last][s], rings[last][t], points[last] - points[last - 1])

	func blob(paint: String, at: Vector3, half_size: Vector3, sides: int = 8) -> void:
		var points := []
		var radii := []
		for latitude in [-88.0, -46.0, -5.0, 39.0, 88.0]:
			var angle := deg_to_rad(latitude)
			points.append(at + Vector3.UP * sin(angle) * half_size.y)
			radii.append(Vector2(half_size.x, half_size.z) * cos(angle))
		stroke(paint, points, radii, sides)

	func rod(paint: String, a: Vector3, b: Vector3, radius_a: float, radius_b: float, sides: int = 7) -> void:
		stroke(paint, [a, b], [Vector2.ONE * radius_a, Vector2.ONE * radius_b], sides)


static func _finish(model: Sculpt) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for paint in model.surfaces:
		var surface: SurfaceTool = model.surfaces[paint]
		surface.set_material(ToonKit.paint(Color.html(paint), 0.58, ToonKit.INK_FIGURE))
		surface.index()
		surface.commit(mesh)
	return mesh


static func _figure(title: String, mesh: ArrayMesh) -> Node3D:
	var node := MeshInstance3D.new()
	node.name = title
	node.mesh = mesh
	return node


static func hero() -> Node3D:
	var slotted := AssetSlots.model("hero")
	if slotted:
		return slotted
	if hero_mesh:
		return _figure("CinderScout", hero_mesh)
	var model := Sculpt.new()
	# Broad boots and a flared, split-colour travelling coat.
	for side in [-1.0, 1.0]:
		var x: float = side * 0.163
		var stride: float = 0.045 * side
		model.blob(BOOT, Vector3(x, 0.14, stride + 0.04), Vector3(0.14, 0.14, 0.22))
		model.rod(BOOT, Vector3(x, 0.2, stride), Vector3(x * 0.85, 0.6, stride), 0.115, 0.12)
		model.rod(OAK, Vector3(x, 0.24, stride), Vector3(x, 0.31, stride), 0.123, 0.126)
	model.stroke(CLOTH,
		[Vector3(0, 0.45, -0.045), Vector3(0, 0.70, -0.04), Vector3(0, 0.91, 0), Vector3(0, 1.23, 0), Vector3(0, 1.40, 0)],
		[Vector2(0.36, 0.32), Vector2(0.39, 0.32), Vector2(0.245, 0.21), Vector2(0.34, 0.245), Vector2(0.23, 0.19)])
	model.stroke(HEM, [Vector3(0, 0.45, -0.045), Vector3(0, 0.54, -0.043)],
		[Vector2(0.366, 0.327), Vector2(0.385, 0.333)])
	model.stroke(OAK, [Vector3(0, 0.86, 0), Vector3(0, 0.96, 0)],
		[Vector2(0.277, 0.239), Vector2(0.267, 0.228)])
	model.blob(SAFFRON, Vector3(-0.025, 0.91, 0.234), Vector3(0.07, 0.066, 0.026), 4)
	model.blob(OAK, Vector3(-0.285, 0.82, 0.095), Vector3(0.12, 0.15, 0.11))
	model.rod(HEM, Vector3(-0.30, 1.23, 0), Vector3(-0.38, 0.91, 0.045), 0.138, 0.093)
	model.blob(BOOT, Vector3(-0.38, 0.89, 0.085), Vector3(0.099, 0.104, 0.102))
	model.stroke(CLOTH, [Vector3(0.26, 1.25, 0), Vector3(0.40, 1.04, 0.01), Vector3(0.49, 1.09, 0.14)],
		[Vector2(0.143, 0.14), Vector2(0.115, 0.112), Vector2(0.09, 0.09)])
	model.blob(BONE, Vector3(0.49, 1.10, 0.15), Vector3(0.094, 0.096, 0.10))

	# The shoulder cape and the tilted pointed hood share a warm silhouette.
	model.stroke(RED, [Vector3(0, 1.14, -0.025), Vector3(0, 1.26, -0.015), Vector3(0, 1.46, -0.01)],
		[Vector2(0.431, 0.337), Vector2(0.433, 0.32), Vector2(0.23, 0.215)], 10)
	model.stroke(SAFFRON, [Vector3(0, 1.145, -0.025), Vector3(0, 1.19, -0.02)],
		[Vector2(0.436, 0.343), Vector2(0.442, 0.34)], 10)
	model.stroke(RED,
		[Vector3(0, 1.40, -0.01), Vector3(0, 1.61, 0), Vector3(0, 1.84, -0.02), Vector3(-0.03, 2.02, -0.05), Vector3(-0.12, 2.13, -0.13), Vector3(-0.24, 2.19, -0.26)],
		[Vector2(0.30, 0.265), Vector2(0.47, 0.405), Vector2(0.478, 0.42), Vector2(0.388, 0.33), Vector2(0.226, 0.185), Vector2(0.014, 0.014)], 10)
	model.blob(INK, Vector3(0, 1.72, 0.357), Vector3(0.403, 0.319, 0.145), 10)
	model.blob(BONE, Vector3(0, 1.735, 0.425), Vector3(0.308, 0.245, 0.110), 10)
	for side in [-1.0, 1.0]:
		model.blob(INK, Vector3(side * 0.113, 1.751, 0.525), Vector3(0.031, 0.066, 0.018), 6)
	model.blob(SAFFRON, Vector3(0, 1.863, 0.509), Vector3(0.054, 0.047, 0.018), 4)
	# A broad streaming scarf is visible from the back as well as the front.
	model.stroke(SCARLET, [Vector3(-0.12, 1.40, -0.22), Vector3(-0.30, 1.37, -0.34), Vector3(-0.52, 1.29, -0.40), Vector3(-0.72, 1.37, -0.43), Vector3(-0.91, 1.34, -0.50)],
		[Vector2(0.060, 0.07), Vector2(0.068, 0.10), Vector2(0.067, 0.115), Vector2(0.047, 0.11), Vector2(0.01, 0.016)], 4)
	model.rod(SAFFRON, Vector3(-0.27, 1.35, -0.36), Vector3(-0.63, 1.20, -0.51), 0.061, 0.018, 4)
	# The stone rests between two bent wooden tines like a cat's cradle.
	model.stroke(OAK, [Vector3(0.42, 0.20, 0.13), Vector3(0.49, 1.10, 0.15), Vector3(0.56, 1.60, 0.15)],
		[Vector2(0.045, 0.05), Vector2(0.054, 0.055), Vector2(0.068, 0.066)], 7)
	for side in [-1.0, 1.0]:
		model.stroke(OAK, [Vector3(0.56, 1.53, 0.15), Vector3(0.56 + side * 0.136, 1.74, 0.15), Vector3(0.56 + side * 0.094, 1.92, 0.15)],
			[Vector2(0.057, 0.052), Vector2(0.048, 0.044), Vector2(0.015, 0.014)], 6)
	model.rod(SAFFRON, Vector3(0.553, 1.50, 0.15), Vector3(0.563, 1.57, 0.15), 0.077, 0.074)
	model.stroke(JADE, [Vector3(0.56, 1.64, 0.16), Vector3(0.56, 1.80, 0.16), Vector3(0.56, 1.98, 0.16)],
		[Vector2(0.009, 0.009), Vector2(0.09, 0.082), Vector2(0.008, 0.008)], 5)
	hero_mesh = _finish(model)
	return _figure("CinderScout", hero_mesh)


static func enemy() -> Node3D:
	if beast_mesh:
		return _figure("BriarBoar", beast_mesh)
	var model := Sculpt.new()
	for side in [-1.0, 1.0]:
		for z in [-0.33, 0.30]:
			var hoof := Vector3(side * 0.285, 0.025, z)
			model.rod(BOOT, hoof, hoof + Vector3(0, 0.245, -0.025), 0.097, 0.111, 6)
			model.blob(FUR, hoof + Vector3(side * 0.014, 0.31, -0.025), Vector3(0.147, 0.19, 0.155))
	model.blob(FUR, Vector3(0, 0.53, -0.09), Vector3(0.50, 0.425, 0.665), 10)
	model.blob(MANE, Vector3(0, 0.61, 0.29), Vector3(0.479, 0.435, 0.406), 10)
	model.blob(FUR, Vector3(0, 0.52, 0.53), Vector3(0.361, 0.294, 0.29))
	model.blob(ROSE, Vector3(0, 0.44, 0.76), Vector3(0.21, 0.129, 0.105))
	for side in [-1.0, 1.0]:
		model.blob(INK, Vector3(side * 0.079, 0.455, 0.850), Vector3(0.031, 0.039, 0.017), 6)
		model.blob(SAFFRON, Vector3(side * 0.281, 0.636, 0.662), Vector3(0.066, 0.056, 0.052), 6)
		model.blob(INK, Vector3(side * 0.295, 0.637, 0.698), Vector3(0.024, 0.038, 0.020), 6)
		# The darker outer antler and its paler tip form one hooked silhouette.
		model.stroke(OAK, [Vector3(side * 0.27, 0.77, 0.33), Vector3(side * 0.41, 0.88, 0.32), Vector3(side * 0.53, 0.99, 0.25)],
			[Vector2(0.143, 0.129), Vector2(0.128, 0.114), Vector2(0.099, 0.09)], 7)
		model.stroke(BONE, [Vector3(side * 0.51, 0.969, 0.26), Vector3(side * 0.58, 1.092, 0.16), Vector3(side * 0.55, 1.18, 0.028)],
			[Vector2(0.103, 0.094), Vector2(0.064, 0.060), Vector2(0.006, 0.006)], 7)
		model.stroke(BONE, [Vector3(side * 0.19, 0.37, 0.66), Vector3(side * 0.282, 0.410, 0.72), Vector3(side * 0.287, 0.523, 0.748)],
			[Vector2(0.067, 0.068), Vector2(0.044, 0.04), Vector2(0.006, 0.006)], 6)
		model.stroke(MANE, [Vector3(side * 0.30, 0.72, 0.08), Vector3(side * 0.47, 0.845, 0.05), Vector3(side * 0.54, 0.866, -0.09)],
			[Vector2(0.095, 0.11), Vector2(0.101, 0.065), Vector2(0.008, 0.011)], 5)
	# Overlapping triangular quills lead the eye from the rump to the horns.
	for i in range(3):
		var z := -0.49 + 0.22 * i
		var y := 0.80 + 0.055 * i
		model.stroke(MANE, [Vector3(0, y, z), Vector3(0, y + 0.084, z), Vector3(0, y + 0.164, z - 0.078)],
			[Vector2(0.116, 0.131), Vector2(0.084, 0.090), Vector2(0.007, 0.007)], 5)
	model.stroke(FUR, [Vector3(0, 0.58, -0.66), Vector3(0.08, 0.68, -0.78), Vector3(0.10, 0.79, -0.76)],
		[Vector2(0.063, 0.062), Vector2(0.050, 0.048), Vector2(0.025, 0.025)], 6)
	beast_mesh = _finish(model)
	return _figure("BriarBoar", beast_mesh)

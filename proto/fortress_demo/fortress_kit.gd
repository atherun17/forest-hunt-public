extends RefCounted
## Four-metre terrain, two-metre metal inserts and modular ruin landmarks.
## Source geometry stays in the CC0 pack's GLBs. Fit and surface overrides are local to this kit.

const AssetRoot := "res://assets/terrain/fortress/"
const Surface := preload("res://fortress_demo/fortress_surface.gdshader")
const ToonKit := preload("res://art/toon_kit.gd")
const EnvKit := preload("res://gem_env/env_kit.gd")
const Stone := Color("#6B655E")
const Moss := Color("#4E5839")
const Soil := Color("#6E5A47")
const Rust := Color("#744C3A")
const Brass := Color("#B59362")
const Module := 4.0
# Each stock piece defines source, scale, centre offset, base tone and moss coverage.
const STOCK := {
	"stone_moss": ["floor_tile_large", Vector3.ONE, Vector3.ZERO, Stone, 0.84],
	"stone_worn": ["floor_tile_large", Vector3.ONE, Vector3.ZERO, Color("#686756"), 0.40],
	"stone_damp": ["floor_tile_large", Vector3.ONE, Vector3.ZERO, Color("#5A665F"), 0.72],
	"earth": ["floor_dirt_large", Vector3.ONE, Vector3.ZERO, Soil, 0.25],
	"earth_rocky": ["floor_dirt_large_rocky", Vector3(1, 0.45, 1), Vector3.ZERO, Soil, 0.38],
	"wall_low": ["wall_half", Vector3(2, 0.31, 1), Vector3(-2, 0, 0), Stone, 0.77],
	"wall_high": ["wall_half", Vector3(2, 0.49, 1), Vector3(-2, 0, 0), Stone, 0.57],
	"wall_corner": ["wall_corner_small", Vector3(1.25, 0.49, 1.25), Vector3(0.625, 0, -0.625), Stone, 0.56],
	"wall_collapsed": ["wall_sloped", Vector3(1, 0.44, 1), Vector3.ZERO, Stone, 0.84],
	"wall_broken_end": ["wall_half_endcap_sloped", Vector3(2, 0.39, 1), Vector3(2, 0, 0), Stone, 0.72],
	"column": ["pillar", Vector3(0.75, 0.60, 0.75), Vector3.ZERO, Stone, 0.57],
	"column_moss": ["pillar", Vector3(0.88, 0.60, 0.88), Vector3.ZERO, Stone, 0.74],
	"column_broken": ["column", Vector3(1.20, 0.57, 1.20), Vector3.ZERO, Stone, 0.85],
	"column_stump": ["column", Vector3(1.30, 0.46, 1.20), Vector3.ZERO, Stone, 0.71],
	"rubble": ["rubble_half", Vector3(0.66, 0.29, 0.82), Vector3(-1.32, 0, 0), Stone, 0.74],
	"rubble_scatter": ["rubble_half", Vector3(0.53, 0.21, 0.65), Vector3(-1.06, 0, 0), Stone, 0.67],
	"road_crack_a": ["floor_tile_small_broken_A", Vector3.ONE, Vector3.ZERO, Stone, 0.81],
	"road_crack_b": ["floor_tile_small_broken_B", Vector3.ONE, Vector3.ZERO, Stone, 0.75],
	"road_steps": ["stairs_narrow", Vector3(1, 0.095, 1), Vector3(0, -0.12, -2), Stone, 0.62],
	"grate": ["floor_tile_big_grate", Vector3(0.5, 0.38, 0.5), Vector3.ZERO, Rust, 0.35],
}
const CUSTOM := ["plate", "plate_broken", "number_floor", "number_wall", "conduit"]

var _sources := {}
var _paints := {}


func build(id: String, number := 1) -> Node3D:
	if STOCK.has(id):
		return _stock(id)
	match id:
		"plate", "plate_broken":
			return _plate(id == "plate_broken")
		"number_floor", "number_wall":
			return _number(number, id == "number_floor")
		"conduit":
			return _conduit()
	return null


func finish(color: Color, moss: float, metal := 0.0, atlas: Texture2D = null,
		masonry := false, inked := false, earthen := false) -> ShaderMaterial:
	var key := [color, moss, metal, atlas, masonry, inked, earthen]
	if not _paints.has(key):
		var paint := ShaderMaterial.new()
		paint.shader = Surface
		paint.set_shader_parameter("base", color)
		paint.set_shader_parameter("moss", Moss)
		paint.set_shader_parameter("moss_amount", moss)
		paint.set_shader_parameter("metal_amount", metal)
		paint.set_shader_parameter("masonry", masonry)
		paint.set_shader_parameter("earthen", earthen)
		if atlas != null:
			paint.set_shader_parameter("source_atlas", atlas)
			paint.set_shader_parameter("atlas_weight", 0.88)
		if inked:
			paint.next_pass = ToonKit.ink(EnvKit.THIN_INK_PROP, true)
		_paints[key] = paint
	return _paints[key]


func _stock(id: String) -> Node3D:
	var spec: Array = STOCK[id]
	var source: String = spec[0]
	if not _sources.has(source):
		var scene := load(AssetRoot + source + ".glb") as PackedScene
		if scene == null:
			return null
		var imported := scene.instantiate()
		var original := imported.find_children("*", "MeshInstance3D", true, false)
		if original.size() != 1:
			imported.free()
			return null
		var mesh := original[0] as MeshInstance3D
		_sources[source] = mesh.mesh
		imported.free()
	var piece := Node3D.new()
	piece.set_meta("stock_source", source)
	var instance := MeshInstance3D.new()
	instance.mesh = _sources[source]
	instance.scale = spec[1]
	instance.position = spec[2]
	var masonry := id.begins_with("wall") or id.begins_with("column") or id.begins_with("rubble")
	for i in instance.mesh.get_surface_count():
		var imported := instance.mesh.surface_get_material(i) as BaseMaterial3D
		var atlas: Texture2D = imported.albedo_texture if imported else null
		instance.set_surface_override_material(i, finish(spec[3], spec[4],
			0.68 if id == "grate" else 0.0, atlas, masonry, masonry, id.begins_with("earth")))
	piece.add_child(instance)
	return piece


func box(parent: Node3D, size: Vector3, at: Vector3, paint: Material) -> MeshInstance3D:
	var shape := BoxMesh.new()
	shape.size = size
	return _mesh(parent, shape, at, paint)


func _rivets(parent: Node3D, locations: Array[Vector3], paint: Material, radius: float) -> void:
	var shape := CylinderMesh.new()
	shape.top_radius = radius * 0.72
	shape.bottom_radius = radius
	shape.height = 0.035
	shape.radial_segments = 6
	shape.rings = 0
	for at in locations:
		_mesh(parent, shape, at, paint)


func _mesh(parent: Node3D, shape: Mesh, at: Vector3, paint: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = shape
	instance.material_override = paint
	instance.position = at
	parent.add_child(instance)
	return instance


func _plate(broken: bool) -> Node3D:
	var piece := Node3D.new()
	var iron := finish(Rust, 0.10, 0.72)
	var trim := finish(Color("#524037"), 0.10, 0.66)
	var pin := finish(Color("#8E624B"), 0.08, 0.68)
	if broken:
		_recess(piece, iron, trim, pin)
		return piece
	box(piece, Vector3(1.98, 0.09, 1.98), Vector3(0, -0.025, 0), trim)
	for i in 3:
		box(piece, Vector3(0.58, 0.065, 1.84), Vector3((i - 1) * 0.62, 0.044, 0), iron)
	var locations: Array[Vector3] = []
	for x in [-0.87, 0.87]:
		for z in [-0.80, 0.0, 0.80]:
			locations.append(Vector3(x, 0.094, z))
	_rivets(piece, locations, pin, 0.061)
	return piece


func _recess(piece: Node3D, iron: ShaderMaterial, trim: ShaderMaterial, pin: ShaderMaterial) -> void:
	var lining := StandardMaterial3D.new()
	lining.albedo_color = Color("#181D29")
	lining.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var cavity := box(piece, Vector3(1.77, 0.035, 1.70), Vector3(0.08, 0.015, 0), lining)
	cavity.name = "RecessFloor"
	var inner_edge := finish(Color("#2B2C36"), 0.0, 0.50)
	var shoulder := box(piece, Vector3(0.12, 0.065, 1.72), Vector3(0.79, 0.045, 0), inner_edge)
	shoulder.rotation.z = 0.37
	var end_wall := box(piece, Vector3(1.54, 0.06, 0.12), Vector3(0.08, 0.04, -0.79), inner_edge)
	end_wall.rotation.x = -0.37
	box(piece, Vector3(0.42, 0.09, 1.98), Vector3(-0.78, -0.01, 0), trim)
	box(piece, Vector3(0.14, 0.11, 1.89), Vector3(0.92, 0.035, 0), trim)
	box(piece, Vector3(1.57, 0.11, 0.17), Vector3(0.195, 0.035, -0.905), trim)
	box(piece, Vector3(1.57, 0.08, 0.14), Vector3(0.195, 0.020, 0.92), trim)
	box(piece, Vector3(0.47, 0.065, 1.86), Vector3(-0.735, 0.06, 0), iron)
	# Each lip folds up at the torn edge. Separate remnants only cover part of the recess.
	_torn_strip(piece, [Vector3(-0.50, 0.10, -0.91), Vector3(-0.50, 0.09, 0.71),
		Vector3(-0.14, 0.18, -0.65), Vector3(-0.31, 0.28, 0.17), Vector3(-0.38, 0.17, 0.56)], iron)
	_torn_strip(piece, [Vector3(0.32, 0.09, -0.93), Vector3(-0.22, 0.09, -0.93),
		Vector3(0.33, 0.18, -0.55), Vector3(0.09, 0.25, -0.40), Vector3(-0.10, 0.12, -0.75)], iron)
	_torn_strip(piece, [Vector3(0.96, 0.09, 0.60), Vector3(0.96, 0.08, 0.91),
		Vector3(0.73, 0.15, 0.35), Vector3(0.41, 0.22, 0.56), Vector3(0.59, 0.06, 0.89)], iron)
	var scrap := box(piece, Vector3(0.17, 0.055, 0.39), Vector3(0.45, 0.073, -0.24), trim)
	scrap.rotation.y = 0.70
	_rivets(piece, [Vector3(-0.87, 0.11, -0.80), Vector3(-0.87, 0.11, 0.0),
		Vector3(-0.87, 0.11, 0.80), Vector3(0.90, 0.10, 0.83)], pin, 0.061)


func _torn_strip(piece: Node3D, points: Array[Vector3], paint: Material) -> void:
	var strip := SurfaceTool.new()
	strip.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := [Vector3i(0, 2, 3), Vector3i(0, 3, 1), Vector3i(1, 3, 4)]
	for face in faces:
		var a := points[face.x]
		var b := points[face.y]
		var c := points[face.z]
		if (b - a).cross(c - a).y > 0.0:
			strip.add_vertex(a)
			strip.add_vertex(c)
			strip.add_vertex(b)
		else:
			strip.add_vertex(a)
			strip.add_vertex(b)
			strip.add_vertex(c)
	strip.generate_normals()
	var fragment := _mesh(piece, strip.commit(), Vector3.ZERO, paint)
	fragment.name = "TornLip"


func _number(number: int, floor_plate: bool) -> Node3D:
	var piece := Node3D.new()
	box(piece, Vector3(0.52, 0.035, 0.30), Vector3.ZERO, finish(Brass, 0.10, 0.45))
	_rivets(piece, [Vector3(-0.21, 0.014, 0.095), Vector3(0.21, 0.014, -0.095)],
		finish(Color("#674B33"), 0.0, 0.4), 0.025)
	var label := Label3D.new()
	label.text = "ARK-%02d" % clampi(number, 1, 3)
	label.font_size = 48
	label.pixel_size = 0.00245
	label.outline_size = 0
	label.modulate = Color("#211C19")
	label.rotation.x = -PI / 2.0
	label.position = Vector3(0, 0.022, 0)
	piece.add_child(label)
	if not floor_plate:
		piece.rotation.x = PI / 2.0
	return piece


func _conduit() -> Node3D:
	var piece := Node3D.new()
	for i in 3:
		var pipe := CylinderMesh.new()
		pipe.top_radius = 0.115 if i == 1 else 0.167
		pipe.bottom_radius = pipe.top_radius
		pipe.height = 1.14 if i == 1 else 0.17
		pipe.rings = 0
		pipe.radial_segments = 8
		var section := _mesh(piece, pipe, Vector3((i - 1) * 0.60, 0.12, 0),
			finish(Rust if i == 1 else Color("#654635"), 0.16, 0.7, null, false, true))
		section.rotation.z = PI / 2.0
	return piece


static func triangles(piece: Node3D) -> int:
	var count := 0
	for child in piece.find_children("*", "MeshInstance3D", true, false):
		var mesh := (child as MeshInstance3D).mesh
		for index in mesh.get_surface_count():
			var data := mesh.surface_get_arrays(index)
			var indices: Variant = data[Mesh.ARRAY_INDEX]
			count += int((indices.size() if indices != null and not indices.is_empty() else data[Mesh.ARRAY_VERTEX].size()) / 3.0)
	return count + 2 * piece.find_children("*", "Label3D", true, false).size()

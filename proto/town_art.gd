extends RefCounted

# Building and resident mounts use town_map.json and share the field toon materials.
const ToonKit := preload("res://art/toon_kit.gd")
const AssetSlots := preload("res://art/asset_slots.gd")
const SHADE := 0.45
const MAP_PATH := "res://data/town_map.json"

const BRENT_WALL := preload("res://assets/terrain/brent_paint/wall.webp")
const BRENT_ROOF := preload("res://assets/terrain/brent_paint/roof.webp")

static func read_map() -> Dictionary:
	var data = JSON.parse_string(FileAccess.get_file_as_string(MAP_PATH))
	if data is Dictionary and data.has("places"):
		return data
	push_error("Invalid town map: " + MAP_PATH)
	return {}


static func map_points(rows: Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	for p: Array in rows:
		result.append(Vector2(p[0], p[1]))
	return result


static func road_outline(start: Vector2, end: Vector2, half_width: float) -> PackedVector2Array:
	var side := (end - start).normalized().orthogonal() * half_width
	return PackedVector2Array([start - side, end - side, end + side, start + side])


static func ink_fallback(parent: Node3D, width: float) -> void:
	for piece: MeshInstance3D in parent.find_children("*", "MeshInstance3D", true, false):
		var paint := piece.material_override as ShaderMaterial
		piece.material_override = ToonKit.paint(paint.get_shader_parameter("ink_color"), SHADE, width)

static func mesh(parent: Node3D, shape: Mesh, at: Vector3, color: String) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = shape
	node.material_override = ToonKit.paint(Color.html(color), SHADE)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.position = at
	parent.add_child(node)
	return node

static func box(parent: Node3D, at: Vector3, size: Vector3, color: String) -> MeshInstance3D:
	var shape := BoxMesh.new()
	shape.size = size
	return mesh(parent, shape, at, color)

static func cylinder(parent: Node3D, at: Vector3, radius: float, height: float, color: String, top := -1.0) -> MeshInstance3D:
	var shape := CylinderMesh.new()
	shape.top_radius = radius if top < 0 else top
	shape.bottom_radius = radius
	shape.height = height
	shape.radial_segments = 12
	shape.rings = 0
	return mesh(parent, shape, at, color)

static func polygon(parent: Node3D, points: Array, height: float, color: String) -> void:
	var flat := map_points(points)
	var indices := Geometry2D.triangulate_polygon(flat)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(0, indices.size(), 3):
		for k in [0,1,2]:
			var p := flat[indices[i+k]]
			surface.set_normal(Vector3.UP)
			surface.add_vertex(Vector3(p.x,height,p.y))
	var material := StandardMaterial3D.new()
	material.albedo_color = Color.html(color)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var node := mesh(parent,surface.commit(),Vector3.ZERO,color)
	node.material_override = material


# Bake procedural pieces in their holder's space, preserving each face's
# paint and normal while sharing a single colour pass and optional ink pass.
static var _batch_paints: Dictionary[float, ShaderMaterial] = {}

static func batch_pieces(holder: Node3D, width := 0.0, weathered := false) -> void:
	var pieces := holder.find_children("*", "MeshInstance3D", true, false)
	if pieces.is_empty():
		return
	var brushes := {}
	var to_holder := holder.global_transform.affine_inverse()
	for piece: MeshInstance3D in pieces:
		var paint := piece.material_override as ShaderMaterial
		var textured: bool = paint.get_shader_parameter("use_albedo_texture") == true
		var key: ShaderMaterial = paint if textured else null
		if not brushes.has(key):
			var surface := SurfaceTool.new()
			surface.begin(Mesh.PRIMITIVE_TRIANGLES)
			brushes[key] = surface
		var brush: SurfaceTool = brushes[key]
		var color: Color = paint.get_shader_parameter("ink_color")
		var local := to_holder * piece.global_transform
		var normal_basis := local.basis.inverse().transposed()
		var arrays := piece.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		brush.set_color(color)
		for index in indices:
			brush.set_normal((normal_basis * normals[index]).normalized())
			if textured:
				brush.set_uv(_building_uv(vertices[index], normals[index], piece.get_meta("roof_uv_sign", 0)))
			brush.add_vertex(local * vertices[index])
	if not _batch_paints.has(width):
		var material := ShaderMaterial.new()
		material.shader = ToonKit.TOON
		material.set_shader_parameter("use_vertex_color", true)
		material.set_shader_parameter("shade_strength", SHADE)
		if width > 0.0:
			material.next_pass = ToonKit.ink(width)
		_batch_paints[width] = material
	var flat: Material = _batch_paints[width]
	if weathered:
		flat = ToonKit.weather_material(flat)
	var combined := ArrayMesh.new()
	for key in brushes:
		var brush: SurfaceTool = brushes[key]
		brush.set_material(key if key != null else flat)
		brush.index()
		brush.commit(combined)
	for child in holder.get_children():
		child.free()
	var node := MeshInstance3D.new()
	node.name = "Mesh"
	node.mesh = combined
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(node)


# Use local face coordinates so each surface has UVs in metres, independent of yaw.
static func _building_uv(point: Vector3, normal: Vector3, roof_side: int) -> Vector2:
	if roof_side != 0:
		return Vector2(point.z / 2.3, point.x * roof_side / 1.55)
	var across := point.z if absf(normal.x) > 0.5 else point.x
	var down := point.z if absf(normal.y) > 0.5 else -point.y
	return Vector2(across, down) / 2.1


static var _brent_paints: Dictionary = {}


static func brent_paint(texture: Texture2D, tint := Color.WHITE) -> ShaderMaterial:
	var key := [texture, tint]
	if _brent_paints.has(key):
		return _brent_paints[key]
	var material := ShaderMaterial.new()
	material.shader = ToonKit.TOON
	material.set_shader_parameter("ink_color", tint)
	material.set_shader_parameter("shade_strength", 0.42)
	material.set_shader_parameter("use_albedo_texture", true)
	material.set_shader_parameter("albedo_texture", texture)
	material.next_pass = ToonKit.ink(0.40)
	_brent_paints[key] = material
	return material


static func roof(parent: Node3D, width: float, depth: float, base: float, color: String,
		paint: ShaderMaterial = null) -> void:
	var pitch := 0.66
	for side in [-1,1]:
		var node := box(parent, Vector3(side*width*0.25,base+width*0.18,0),Vector3(width*0.64,0.18,depth+0.6),color)
		node.rotation.z = -side*pitch
		if paint:
			node.material_override = paint
			node.set_meta("roof_uv_sign", side)
			continue
		for stripe in [-0.32,0.0,0.32]:
			var rib := box(parent,Vector3(side*width*0.25,base+width*0.18+0.1,stripe*depth),Vector3(width*0.64,0.055,0.065),"ead4a0")
			rib.rotation.z = -side*pitch
	box(parent,Vector3(0,base+width*0.38,0),Vector3(0.16,0.16,depth+0.8),"e1c48b")

static func building(parent: Node3D, row: Dictionary, painted := false) -> void:
	var kind: String = row.kind
	var w: float = row.size[0]
	var d: float = row.size[1]
	var h := 2.4 if kind == "market" else 3.0
	box(parent,Vector3(0,0.17,0),Vector3(w+0.3,0.3,d+0.3),"82928a")
	var wall := box(parent,Vector3(0,h*0.5,0),Vector3(w,h,d),row.color)
	if painted:
		wall.material_override = brent_paint(BRENT_WALL)
	for u in [-w*0.46,0,w*0.46]:
		box(parent,Vector3(u,h*0.5,d*0.5+0.025),Vector3(0.11,h,0.12),"715c49")
	for y in [0.4,h-0.15]:
		box(parent,Vector3(0,y,d*0.5+0.06),Vector3(w+0.1,0.13,0.12),"715c49")
	box(parent,Vector3(0,0.91,d*0.5+0.08),Vector3(0.95,1.8,0.13),"3c5556")
	box(parent,Vector3(0,1.7,d*0.5+0.16),Vector3(1.12,0.13,0.2),"e9d3a0")
	for u in [-w*0.3,w*0.3]:
		box(parent,Vector3(u,1.48,d*0.5+0.09),Vector3(0.63,0.82,0.14),"efbd74")
		box(parent,Vector3(u,1.48,d*0.5+0.18),Vector3(0.06,0.84,0.06),"716452")
	roof(parent, w, d, h, row.roof, brent_paint(BRENT_ROOF) if painted else null)
	if kind == "market":
		for i in 7:
			box(parent,Vector3(-w*0.5+(i+0.5)*w/7,2.2,d*0.5+0.45),Vector3(w/7,0.12,1.2),"f0dca7" if i%2 else row.roof)
		box(parent,Vector3(0,0.65,d*0.5+0.35),Vector3(w-0.4,0.55,0.8),"927357")
		for i in 7:
			cylinder(parent,Vector3(-1.5+i*0.5,1.0,d*0.5+0.35),0.18,0.2,"d3ab61" if i%2 else "82a587")
	elif kind == "forge":
		box(parent,Vector3(-w*0.32,h+0.4,-0.5),Vector3(0.8,2.3,0.85),"78857f")
		box(parent,Vector3(-w*0.32,h+1.6,-0.5),Vector3(1,0.16,1),"4c6265")
		box(parent,Vector3(1.15,0.9,d*0.5+0.18),Vector3(1.1,0.9,0.4),"3c5556")
		box(parent,Vector3(1.15,0.86,d*0.5+0.4),Vector3(0.65,0.44,0.06),"ffa95a")
	elif kind == "guild":
		for u in [-w*0.37,w*0.37]:
			box(parent,Vector3(u,2.4,d*0.5+0.2),Vector3(0.55,1.3,0.09),"4b7f87")
		box(parent,Vector3(0,3.55,0),Vector3(1.2,1.05,d*0.8),row.color)
		roof(parent,1.55,d*0.8,4.0,row.roof)
	elif kind == "inn":
		box(parent,Vector3(-w*0.4,h+0.2,-0.4),Vector3(0.65,1.7,0.7),"8f8b77")
		box(parent,Vector3(-w*0.5-0.5,2.3,0),Vector3(1.0,0.1,0.1),"75634c")
		box(parent,Vector3(-w*0.5-0.85,1.9,0),Vector3(0.5,0.65,0.16),"e1b76b")

static func person(parent: Node3D, color: String, height: float) -> Node3D:
	var node := Node3D.new()
	parent.add_child(node)
	cylinder(node,Vector3(0,0.035,0),0.33,0.035,"819082")
	for u in [-0.12,0.12]:
		box(node,Vector3(u,0.24,0),Vector3(0.17,0.47,0.2),"40555a")
	cylinder(node,Vector3(0,0.84,0),0.3,0.8,color,0.22)
	cylinder(node,Vector3(0,1.37,0),0.19,0.35,"ebcda4")
	cylinder(node,Vector3(0,1.57,0),0.24,0.15,"536d6b",0.17)
	node.scale = Vector3.ONE*height/1.65
	return node

# Imported GLB and authored TSCN scenes use a Y-up, ground-centred mount.
# Normalise visible mesh bounds while preserving the authored orientation.
static func model(parent: Node3D, path: String, height: float, width := ToonKit.INK_FIGURE,
		center_on_ground := true) -> bool:
	if not ResourceLoader.exists(path, "PackedScene"):
		return false
	var resource := load(path) as PackedScene
	if resource == null:
		return false
	var instance := resource.instantiate()
	if not instance is Node3D:
		instance.free()
		return false
	var pivot := Node3D.new()
	parent.add_child(pivot)
	pivot.add_child(instance)
	var bounds := AABB()
	var has_mesh := false
	var meshes := instance.find_children("*", "MeshInstance3D", true, false)
	if instance is MeshInstance3D:
		meshes.append(instance)
	for mesh: MeshInstance3D in meshes:
		if mesh.mesh == null:
			continue
		# Godot renders a mesh-wide override ahead of per-surface materials.
		# Move that override onto the surfaces before tinting replacement scenes.
		if mesh.material_override:
			for surface in mesh.mesh.get_surface_count():
				mesh.set_surface_override_material(surface, mesh.material_override)
			mesh.material_override = null
		var relative := pivot.global_transform.affine_inverse() * mesh.global_transform
		var local_bounds := relative * mesh.get_aabb()
		bounds = bounds.merge(local_bounds) if has_mesh else local_bounds
		has_mesh = true
	if not has_mesh or bounds.size.y <= 0.001:
		pivot.free()
		return false
	var factor := height / bounds.size.y
	pivot.scale = Vector3.ONE * factor
	if center_on_ground:
		var center := bounds.get_center()
		pivot.position = -Vector3(center.x, bounds.position.y, center.z) * factor
	AssetSlots.tint(instance, width)
	return true


static func river(parent: Node3D, layout: Dictionary) -> void:
	var water := Node3D.new()
	water.name = "River"
	parent.add_child(water)
	polygon(water, layout.banks, -0.035, "677f75")
	polygon(water, layout.channel, -0.028, "548c8d")
	var details := Node3D.new()
	details.name = "RiverDetails"
	water.add_child(details)
	for p in layout.ripples:
		box(details, Vector3(p[0], -0.020, p[1]), Vector3(p[2], 0.006, 0.05), "a3c6ad")
	for p in layout.stones:
		var stone := cylinder(details, Vector3(p[0], 0.025, p[1]), p[2], 0.15, "938d72", p[2] * 0.68)
		stone.scale.z = 0.72
	batch_pieces(details)


# Use an ordered pixel mask on a copy of the normal toon shader. The building
# keeps its palette and depth where it draws, and the cutouts expose the actor
# in Compatibility without alpha sorting or an opaque ink pass.
static var _fade_shaders: Dictionary = {}
static var _fade_materials: Dictionary = {}

static func _fade_of(material: ShaderMaterial, instanced := false) -> ShaderMaterial:
	var material_key := [material, instanced]
	if _fade_materials.has(material_key):
		return _fade_materials[material_key]
	var source := material.shader
	var shader_key := [source, instanced]
	if not _fade_shaders.has(shader_key):
		var shader := Shader.new()
		var code := source.code
		var condition := ""
		if instanced:
			code = code.replace("void vertex() {", """varying flat float fade_instance;
void vertex() {
	fade_instance = INSTANCE_CUSTOM.a;
""")
			condition = "fade_instance > 0.5 && "
		shader.code = code.replace("void fragment() {", """void fragment() {
	vec2 grid = mod(floor(FRAGCOORD.xy), 4.0);
	vec2 low = mod(grid, 2.0);
	vec2 high = floor(grid * 0.5);
	float fine = 2.0 * low.x + 3.0 * low.y - 4.0 * low.x * low.y;
	float coarse = 2.0 * high.x + 3.0 * high.y - 4.0 * high.x * high.y;
	if (%s4.0 * fine + coarse >= 7.0) { discard; }
""" % condition)
		_fade_shaders[shader_key] = shader
	var faded := material.duplicate() as ShaderMaterial
	faded.shader = _fade_shaders[shader_key]
	var ink := material.next_pass as ShaderMaterial
	faded.next_pass = _fade_of(ink, true) if instanced and ink else null
	for uniform in source.get_shader_uniform_list():
		var key: StringName = uniform.name
		var value = material.get_shader_parameter(key)
		if value != null:
			faded.set_shader_parameter(key, value)
	_fade_materials[material_key] = faded
	return faded


static func fade_tree_instances(node: MultiMeshInstance3D) -> void:
	node.material_override = _fade_of(node.multimesh.mesh.surface_get_material(0), true)


static func fade_surfaces(building: Node3D) -> Array:
	var swaps: Array = []
	for piece: MeshInstance3D in building.find_children("*", "MeshInstance3D", true, false):
		if piece.mesh == null:
			continue
		var override := piece.material_override as ShaderMaterial
		if override and override.shader in [ToonKit.TOON, ToonKit.GLASS]:
			swaps.append([piece, -1, override, _fade_of(override)])
			continue
		for index in piece.mesh.get_surface_count():
			var original := piece.get_active_material(index) as ShaderMaterial
			if original and original.shader in [ToonKit.TOON, ToonKit.GLASS]:
				swaps.append([piece, index, piece.get_surface_override_material(index), _fade_of(original)])
	return swaps


static func set_faded(swaps: Array, faded: bool) -> void:
	for swap: Array in swaps:
		var piece: MeshInstance3D = swap[0]
		var index: int = swap[1]
		var material: Material = swap[3] if faded else swap[2]
		if index < 0:
			if piece.material_override != material:
				piece.material_override = material
		elif piece.get_surface_override_material(index) != material:
			piece.set_surface_override_material(index, material)


static func mesh_bounds(node: Node3D, frame: Node3D) -> Array:
	var shapes: Array = []
	var frame_to_world := frame.global_transform
	for piece: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		if piece.mesh == null or not piece.is_visible_in_tree():
			continue
		var inverse := piece.global_transform.affine_inverse() * frame_to_world
		shapes.append([inverse, piece.get_aabb()])
	return shapes

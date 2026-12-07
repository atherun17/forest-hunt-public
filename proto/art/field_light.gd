extends Node3D

const FieldMap := preload("res://field_map.gd")
const Shade := preload("res://art/sun_shade.gdshader")
const SHADOW_DIR := Vector3(0.967, 0.0, -0.254)
const TREE_IDS := ["tree_a", "tree_b", "pine_a", "pine_b"]
static var falloff: GradientTexture2D
var canopy := MultiMesh.new()
var stream_cell := Vector2i.MAX


func _ready() -> void:
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	soft_glow(world.environment)
	add_child(world)
	var sunlight := DirectionalLight3D.new()
	sunlight.rotation_degrees = Vector3(-48, -44, 0)
	sunlight.light_color = Color("#ffe5bd")
	sunlight.light_energy = 0.68
	add_child(sunlight)

	pool(self, FieldMap.camp_world() + Vector3.UP * .027, Vector2(10.0, 9.0), Color("#7cdadc29"))
	for point: Vector2 in [Vector2(-5.7, 3.6), Vector2(9.0, 5.4), Vector2(-6.5, -8.0),
			Vector2(21.1, -17.5), Vector2(26.0, -14.1), Vector2(36, -17), Vector2(17, 9), Vector2(-19, -12)]:
		pool(self, FieldMap.world(point) + Vector3.UP * .045, Vector2(8.5, 5.4), Color("#ffe1a45c"))
		pool(self, FieldMap.world(point + Vector2(4.0, -3.0)) + Vector3.UP * .044,
			Vector2(3.7, 2.4), Color("#ffedbd42"))
	pool(self, FieldMap.lair_world() + Vector3.UP * .019, Vector2(13.2, 11.0), Color("#7bdcca33"))
	pool(self, FieldMap.world(FieldMap.LAIR + Vector2(4.1, 3.4)) + Vector3.UP * .020,
		Vector2(8.5, 8.0), Color("#f8cc924a"))
	var town: Dictionary = FieldMap.TOWN_TABLE.data
	var building_shade := _shade_mesh(false)
	for row: Dictionary in town.places + town.decor.houses:
		if not row.has("size"):
			continue
		var footprint := Vector2(float(row.size[0]), float(row.size[1]))
		var center := FieldMap.world(Vector2(float(row.position[0]), float(row.position[1])))
		var building := MeshInstance3D.new()
		building.mesh = building_shade
		building.transform = _shade_transform(center, footprint * Vector2(1.18, 1.65), 1.25)
		building.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(building)
	canopy.transform_format = MultiMesh.TRANSFORM_3D
	canopy.mesh = _shade_mesh(true)
	var trees := MultiMeshInstance3D.new()
	trees.multimesh = canopy
	trees.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(trees)


func _process(_delta: float) -> void:
	var forest = get_parent().get("forest")
	if forest == null or forest._focus_cell == stream_cell:
		return
	stream_cell = forest._focus_cell
	var shadows: Array[Transform3D] = []
	for row: Dictionary in FieldMap.TOWN_TABLE.data.decor.trees:
		var at := FieldMap.world(Vector2(float(row.at[0]), float(row.at[1])))
		var height := float(row.height)
		shadows.append(_shade_transform(at, Vector2(0.69, 1.04) * height, height * 0.37))
	for node: MultiMeshInstance3D in forest.prop_nodes:
		if node.get_meta("prop_id") not in TREE_IDS:
			continue
		var multi := node.multimesh
		var mesh_height := multi.mesh.get_aabb().size.y
		for i in multi.instance_count:
			var pose := multi.get_instance_transform(i)
			var height := mesh_height * pose.basis.y.length()
			shadows.append(_shade_transform(node.to_global(pose.origin), Vector2(0.69, 1.04) * height, height * 0.37))
	canopy.instance_count = shadows.size()
	for i in shadows.size():
		canopy.set_instance_transform(i, shadows[i])


func _shade_mesh(dappled: bool) -> PlaneMesh:
	var mesh := PlaneMesh.new()
	mesh.size = Vector2.ONE
	var material := ShaderMaterial.new()
	material.shader = Shade
	material.set_shader_parameter("dappled", dappled)
	mesh.material = material
	return mesh


func _shade_transform(at: Vector3, size: Vector2, depth: float) -> Transform3D:
	var basis := Basis.looking_at(-SHADOW_DIR).scaled_local(Vector3(size.x, 1.0, size.y))
	return Transform3D(basis, at + SHADOW_DIR * depth + Vector3.UP * .050)


static func soft_glow(environment: Environment) -> void:
	environment.glow_enabled = true
	environment.glow_intensity = .2
	environment.glow_bloom = .055
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN


# Project diffuse, depth-tested light onto the floor of the hand-lit toon world.
# The small planes sit below combat markers raised on the same ground.
static func pool(parent: Node3D, at: Vector3, size: Vector2, tint: Color) -> void:
	if falloff == null:
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0.0, .22, .61, 1.0])
		gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, .8),
			Color(1, 1, 1, .23), Color(1, 1, 1, 0)])
		falloff = GradientTexture2D.new()
		falloff.width = 96
		falloff.height = 96
		falloff.gradient = gradient
		falloff.fill = GradientTexture2D.FILL_RADIAL
		falloff.fill_from = Vector2(.5, .5)
		falloff.fill_to = Vector2(1.0, .5)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.albedo_texture = falloff
	material.albedo_color = tint
	var plane := PlaneMesh.new()
	plane.size = size
	var spill := MeshInstance3D.new()
	spill.mesh = plane
	spill.material_override = material
	spill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spill.position = at
	parent.add_child(spill)

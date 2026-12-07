extends Node3D
## World-space contact point. For vertical surfaces dir is the outward normal.
## floor_y is the floor at the contact point in world metres.
const Painted := preload("res://art/combat_library/painted_vfx.gd")
const Dust := preload("res://art/combat_library/particles/rush_dust.png")
@export var floor_y := 0.04
var age := 0.0
var lifetime := 1.0
var ground := 0.0
var contact_normal := Vector3.BACK

func _ready() -> void:
	top_level = true
	build()
	hide()
	set_process(false)

func play(at: Vector3, dir := Vector3.ZERO) -> void:
	contact_normal = dir.normalized() if not dir.is_zero_approx() else Vector3.BACK
	var forward := dir.slide(Vector3.UP).normalized()
	if forward.is_zero_approx(): forward = Vector3.BACK
	global_transform = Transform3D(Basis(Vector3.UP,atan2(forward.x,forward.z)), at)
	ground = floor_y - at.y
	age = 0.0
	start()
	show()
	pose(0.0)
	set_process(true)

func _process(delta: float) -> void:
	age = minf(lifetime, age + delta)
	pose(age)
	if age >= lifetime:
		hide()
		set_process(false)

func build() -> void: pass
func start() -> void: pass
func pose(_seconds: float) -> void: pass

func stamp(texture: Texture2D, size_m: Vector2, face_camera := false, additive := false) -> MeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = size_m
	var node := MeshInstance3D.new()
	node.mesh = quad
	node.material_override = Painted.material_for(texture, false, face_camera, additive).duplicate()
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node

func tint(node: MeshInstance3D, color: Color, opacity: float) -> void:
	node.visible = opacity > 0.006
	(node.material_override as BaseMaterial3D).albedo_color = Color(color,clampf(opacity,0,1))

# A single draw for a group sharing a texture/mesh. Poses update in place.
func batch(mesh: Mesh, material: Material, count: int) -> MultiMeshInstance3D:
	var data := MultiMesh.new()
	data.transform_format = MultiMesh.TRANSFORM_3D
	data.use_colors = true
	data.mesh = mesh
	data.instance_count = count
	var node := MultiMeshInstance3D.new()
	node.multimesh = data
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node

func flecks(texture: Texture2D, count: int, billboard := true, additive := false) -> MultiMeshInstance3D:
	return batch(QuadMesh.new(), Painted.material_for(texture,false,billboard,additive), count)

func place(group: MultiMeshInstance3D, i: int, at: Vector3, axes: Basis, size_m: Vector3, color: Color, opacity: float) -> void:
	group.multimesh.set_instance_transform(i, Transform3D(axes.scaled_local(size_m),at))
	group.multimesh.set_instance_color(i,Color(color,clampf(opacity,0,1)))

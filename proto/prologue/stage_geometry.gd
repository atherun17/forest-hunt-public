extends Node3D

const Kit := preload("res://fortress_demo/fortress_kit.gd")
const Light := preload("res://art/field_light.gd")
const Companion := preload("res://art/companion_motion.gd")
const Enemy := preload("res://enemy_art.gd")
const ToonKit := preload("res://art/toon_kit.gd")
const ArchVisibility := preload("res://prologue/arch_visibility.gd")
const ActorOcclusion := preload("res://actor_occlusion.gd")
const TreeOcclusion := preload("res://tree_occlusion.gd")
const OCCLUSION_HEIGHT := 1.69
const OCCLUSION_HALF_WIDTH := .38
const MARKS := {
	"seat": Vector2(-7.37,0.32), "threshold": Vector2(3.7,-2.9), "rack": Vector2(6.4,-2.8),
	"pad_near": Vector2(6.2,0.4), "pad_far": Vector2(9.4,-0.4), "sunlight": Vector2(10.2,-2.4),
	"handle": Vector2(11,-3.0), "dropped_sword": Vector2(11,-1.7), "arch": Vector2(14.3,0.4),
	"column": Vector2(18.2,0.5), "partition": Vector2(20.6,0.4), "trial": Vector2(20.4,1.2),
	"wedge": Vector2(19.7,-0.1), "core": Vector2(19.1,0.85), "wrist": Vector2(22.0,0.55),
	"outer_door": Vector2(25.1,-1.8), "fork": Vector2(31.2,0.65), "hounds": Vector2(33.5,-0.85),
	"bend": Vector2(38.6,4.10), "print": Vector2(43.1,-3.1), "red_horn_chief": Vector2(44.0,-3.4), "descent": Vector2(46.0,-4.6), "brent": Vector2(48.8,-5.7)
}

const PACK_AT := Vector3(36.0,0,-0.3)
const ROOM_AT := Vector3(-6.5,0,-0.73)
const Room := preload("res://prologue/cradle/living_room.tscn")

var kit := Kit.new()
var powered := Node3D.new()
var lamp := DirectionalLight3D.new()
var env := Environment.new()
var lina := Node3D.new()
var lina_motion: Companion
var pad := Node3D.new()
var room: Node3D
var steel := Node3D.new()
var grip_frame := Transform3D.IDENTITY
var drop_start := Transform3D.IDENTITY
var drop_end := Transform3D.IDENTITY
var drop_age := -1.0
const DROP_TIME := .18
var barrier: MeshInstance3D
var rear_door: Node3D
var gate: Node3D
var exterior: Node3D
var hall := Node3D.new()
var dogs: Array[Node3D] = []
var borg_spoor: Node3D
var spoor_ground: ShaderMaterial
var borg_hoof_at := Vector3.ZERO
var borg_tree_at := Vector3.ZERO
var stone := _pearl()
var lip := kit.finish(Color("93aaa6"),0.0)
var bronze := kit.finish(Color("947957"),0.04,0.42)
var seam := StandardMaterial3D.new()
var partitions_up := false
var pin_rock_center := Vector3.ZERO
var pin_rock_half := Vector2.ZERO
var arch_visibility := ArchVisibility.new()
var tree_occlusion := TreeOcclusion.new()
var walls := preload("res://prologue/wall_collision.gd").new()


# The living room's own pearl-shell grain, laid on the hall walls so the two read as one stonework.
func _pearl() -> StandardMaterial3D:
	var wall := StandardMaterial3D.new()
	wall.albedo_texture = preload("res://assets/terrain/cradle/nacre.webp")
	wall.albedo_color = Color("e2ebe6")
	wall.roughness = 0.62
	wall.uv1_triplanar = true
	wall.uv1_world_triplanar = true
	wall.uv1_scale = Vector3(.11,.28,.11)
	return wall


func mark(id: String) -> Vector3:
	if id=="dropped_sword" and drop_age>=DROP_TIME:
		return steel.position
	var p: Vector2 = MARKS[id]
	return Vector3(p.x, ground(p.x), p.y)


func ground(x: float) -> float:
	return -maxf(x - 28.0, 0.0) * 0.105


func _mount(at: Vector3, parent: Node3D = self) -> Node3D:
	var node := Node3D.new()
	parent.add_child(node)
	node.position = at
	return node


func _turn(parent: Node3D, at: Vector3, bottom: float, top: float, height: float, paint: Material) -> MeshInstance3D:
	var shape := CylinderMesh.new()
	shape.radial_segments = 32
	shape.rings = 0
	shape.bottom_radius = bottom
	shape.top_radius = top
	shape.height = height
	var node := MeshInstance3D.new()
	node.mesh = shape
	node.material_override = paint
	parent.add_child(node)
	node.position = at
	return node


func _arch(at: Vector3, radius: float, shoulder: float, yaw := 0.0) -> Node3D:
	var root := _mount(at)
	root.rotation.y = yaw
	for side: float in [-1,1]:
		var p := Vector3(side*radius,shoulder*0.5,0)
		kit.box(root,Vector3(0.48,shoulder,0.68),p,stone)
		var foot := kit.box(root,Vector3(0.67,0.19,0.82),Vector3(p.x,0.12,0),lip)
		walls.add_mesh(foot,"arch jamb")
		kit.box(root,Vector3(0.62,0.16,0.76),Vector3(p.x,shoulder,0),bronze)
	for i in 15:
		var a := PI*(i+0.5)/15.0
		var block := kit.box(root,Vector3(0.43,2.0*(radius+0.20)*sin(PI/30.0),0.69),
			Vector3(cos(a)*radius,shoulder+sin(a)*radius,0),lip if i%4==0 else stone)
		block.rotation.z = a
	return root


func _column(x: float, height: float) -> Node3D:
	var node := _mount(Vector3(x,0,-.55))
	walls.add_box(node,Vector3(0,.4,0),Vector3(1.88,.8,1.88),"training pillar")
	for p in [[.13,.94,.88,.25],[.36,.80,.66,.22],[height*.5+.24,.55,.51,height-.44],
		[height-.14,.60,.72,.23],[height+.04,.76,.70,.14]]:
		_turn(node,Vector3.UP*float(p[0]),p[1],p[2],p[3],stone if p[0]!=.36 else bronze)
	for y: float in [.72,1.03,1.15]:
		_turn(node,Vector3.UP*y,.568,.568,.040,lip)
	return node


func _door(at: Vector3, yaw: float, cutaway := false) -> Node3D:
	var frame := _arch(at,1.22,1.52,yaw)
	if cutaway:
		arch_visibility.add_frame(frame)
	var slab := _mount(Vector3(-1.12,0,-.09),frame)
	walls.add_mesh(kit.box(slab,Vector3(2.22,2.88,.30),Vector3(1.11,1.39,0),lip),"moving door leaf",true)
	for h: float in [.33,1.12,2.34]:
		kit.box(slab,Vector3(2.09,.11,.12),Vector3(1.11,h,.18),bronze)
	kit.box(slab,Vector3(.09,.42,.16),Vector3(1.94,1.03,.28),bronze)
	return slab


func _scatter_reed(parent: Node3D,id: String,poses: Array,tint := Color.WHITE) -> void:
	var scene := load("res://assets/terrain/reed/%s.glb"%id) as PackedScene
	var root := scene.instantiate()
	var source := root.find_children("*","MeshInstance3D",true,false)[0] as MeshInstance3D
	var multi := MultiMesh.new()
	multi.transform_format=MultiMesh.TRANSFORM_3D
	multi.mesh=source.mesh
	multi.instance_count=poses.size()
	var bounds := AABB()
	for i in poses.size():
		var pose: Transform3D = poses[i]
		multi.set_instance_transform(i,pose)
		var box := pose*source.mesh.get_aabb()
		bounds=box if i==0 else bounds.merge(box)
	var node := MultiMeshInstance3D.new()
	node.multimesh=multi
	node.custom_aabb=bounds
	node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if tint != Color.WHITE:
		var paint := source.get_active_material(0).duplicate() as StandardMaterial3D
		paint.albedo_color *= tint
		node.material_override = paint
	parent.add_child(node)
	root.free()


func _pose(into: Dictionary, id: String, at: Vector3, size: float, seed_value: int) -> void:
	if not into.has(id): into[id] = []
	into[id].append(Transform3D(Basis(Vector3.UP,seed_value*2.399)*Basis.from_scale(Vector3.ONE*size),at))


func _scatter(parent: Node3D, id: String, poses: Array, painted := false) -> MultiMeshInstance3D:
	var scene := load("res://assets/third_party/quaternius_nature/%s.glb" % id) as PackedScene
	var root := scene.instantiate()
	var source := root.find_children("*","MeshInstance3D",true,false)[0] as MeshInstance3D
	var mesh := ToonKit.prop_mesh(source.mesh,not painted and id not in ["pine_a","pine_b","tree_a","tree_b","bush","grass","flowers","dead_tree"],not painted and id=="rock_a")
	if painted:
		var look := ShaderMaterial.new()
		if id.begins_with("rock"):
			look.shader=preload("res://prologue/spoor_stone.gdshader")
			look.set_shader_parameter("grain",preload("res://assets/terrain/brent_paint/dirt.webp"))
			mesh=_rounded_rock(mesh)
		else:
			look.shader=preload("res://prologue/spoor_leaf.gdshader")
			look.set_shader_parameter("grain",preload("res://assets/terrain/brent_paint/grass.webp"))
			look.set_shader_parameter("bark_grain",preload("res://assets/terrain/brent_paint/oak.webp"))
		mesh.surface_set_material(0,look)
	root.free()
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_colors = true
	multi.mesh = mesh
	# Enable custom data before allocating tree instances so their authored tint
	# survives the fade shader setup in TreeOcclusion.add().
	multi.use_custom_data = id in TreeOcclusion.SPECIES
	multi.instance_count = poses.size()
	var bounds := AABB()
	for i in poses.size():
		var pose: Transform3D = poses[i]
		multi.set_instance_transform(i,pose)
		var shade := 0.86+0.14*(0.5+0.5*sin(i*2.399))
		multi.set_instance_color(i,Color(shade,shade,shade))
		if multi.use_custom_data:
			multi.set_instance_custom_data(i, Color(0, 0, 0, 0))
		var box := pose*mesh.get_aabb()
		bounds = box if i==0 else bounds.merge(box)
	var node := MultiMeshInstance3D.new()
	node.name = "Prop_" + id
	node.multimesh = multi
	node.custom_aabb = bounds
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	if id in TreeOcclusion.SPECIES:
		tree_occlusion.add(node, poses, true)
	return node


func update_occlusion(camera: Camera3D, hero: Node3D, figure: Node3D, companion: Node3D, hounds: Array = []) -> void:
	if not camera.current or not is_visible_in_tree():
		tree_occlusion.update({}, {})
		return
	# The slope has only a few static tree batches. Sample each camera tick so
	# a dash, hit stop or fixed-FPS recording cannot outrun the visibility update.
	var actors := {}
	if is_instance_valid(hero) and hero.is_visible_in_tree() and is_instance_valid(figure):
		actors[hero] = figure
	if is_instance_valid(companion) and companion.is_visible_in_tree():
		actors[companion] = companion
	for dog: Node3D in hounds:
		if is_instance_valid(dog) and dog.is_visible_in_tree():
			actors[dog] = dog
	var sight := {}
	var blockers := {}
	for actor: Node3D in actors:
		var model: Node3D = actors[actor]
		if not model.is_visible_in_tree():
			continue
		var rays := ActorOcclusion.rays(camera, actor.global_position, OCCLUSION_HEIGHT, OCCLUSION_HALF_WIDTH)
		if rays.is_empty():
			continue
		sight[actor] = rays
		blockers[actor] = []
	tree_occlusion.update(sight, blockers)


func _shell_back(x: float) -> float:
	return -3.6+.052*pow(x+.25,2)+.078*sin(x*1.5)


func wall_move(from: Vector3,to: Vector3,radius: float, floor_bound := true) -> Vector3:
	var result := walls.resolve(from,to,radius)
	if floor_bound: result.y=ground(result.x)
	return result

# Preserve the full source silhouette, with softly welded stone normals.
func _rounded_rock(source: Mesh) -> ArrayMesh:
	var arrays := source.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var sums := {}
	for i in verts.size():
		var key := Vector3i((verts[i]*10000.0).round())
		sums[key]=Vector3(sums.get(key,Vector3.ZERO))+normals[i]
	for i in verts.size():
		var key := Vector3i((verts[i]*10000.0).round())
		normals[i]=normals[i].lerp(Vector3(sums[key]).normalized(),.90).normalized()
	arrays[Mesh.ARRAY_NORMAL]=normals
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return result

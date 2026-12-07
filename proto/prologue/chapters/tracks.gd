extends RefCounted

const Geometry := preload("res://prologue/stage_geometry.gd")
const STANCE_OFFSET := Vector3(.23,0,-1.32)

const BEATS := [
	{"walk":"bend"}, {"walk":"print"}, {"hold":"inspect_spoor"}, ["리나","보르그예요. 여기까지 내려왔네."], ["리나","내일은 이 길 쓰지 말라고 해야겠어요."], {"hold":"leave_spoor"}, {"encounter":"red_horn_chief"},
	["리나","오늘 어디서 자려고요? 우리 브렌트에 같이 갈래요?"], ["예준","저도요?"],
	["리나","따뜻한 수프랑 빵도 줄게요. 잘 데도 있고요."], ["리나","대신 내 짐 좀…… 아니, 보르그 잡을 때 옆에서 좀 거들어요."],
	["어머니","짐 들어 달란 소리가 어쩌다 보르그까지 가요?"], ["예준","좋아요! 보르그는 내가 해결해 줄게요."],
	["리나","해결은 내가 할 거고. 옆에만 있어 달라니까요."], {"walk":"descent"},
	["어머니","아가씨, 좀 천천히요! 얘는 이 길 처음이에요!"], {"walk":"brent"}
]

const LAST_SHOUT := -1


# Apply the changes since the previous entrance without replaying its dialogue or combat.
static func restore_entrance(c) -> void:
	c.stage.enter_cue("fork")
	c.stage.spoor_ground.set_shader_parameter("dog_tracks",true)
	for dog in c.stage.dogs:
		dog.hide()
	c.pack.beat = c.Pack.Beat.CLEAR
	c.stage.lina_motion.set_physics_process(false)
	c.dagger_state = 4
	c.lina_dagger.show()
	c.happened["hounds"] = true
	c.place_hero("hounds", Vector2(3.41, -.61), Vector2(.845, .535))
	c.place_lina("hounds", Vector2(1.22, .59), 2.07)
	c._step_lina_dagger(0)

# The path turns around a stone shoulder; the tree exists before the discovery.
# The ground itself is displaced for the hoof bowls; no floating decals.
static func build_spoor(stage: Geometry) -> void:
	var at := stage.mark("print")
	stage.borg_spoor = stage._mount(Vector3.ZERO)
	stage.borg_spoor.name = "BorgSpoorBeyondBend"
	stage.borg_spoor.hide()
	stage.borg_hoof_at = Vector3(44.0,stage.ground(44.0),-3.45)
	var tree_at := at + Vector3(.48,0,-3.15)
	tree_at.y = stage.ground(tree_at.x)-.10
	stage.borg_tree_at = tree_at
	var tree := stage._mount(tree_at)
	tree.name = "GougedOak"
	stage.walls.add_box(tree,Vector3(0,.7,0),Vector3(1.1,1.4,1.1),"gouged oak trunk")
	var bark := ShaderMaterial.new()
	bark.shader = preload("res://prologue/spoor_bark.gdshader")
	bark.set_shader_parameter("grain",preload("res://assets/terrain/brent_paint/oak.webp"))
	var plain := bark.duplicate() as ShaderMaterial
	plain.set_shader_parameter("scarred",false)
	_wood(tree,[Vector3.ZERO,Vector3(.02,.38,-.02),Vector3(.06,.73,-.03),Vector3(.08,.92,-.04),Vector3(.10,1.12,-.06),Vector3(.12,1.34,-.08),Vector3(.09,1.72,-.14),Vector3(-.10,2.30,-.22),Vector3(-.27,2.92,-.30),Vector3(-.48,3.46,-.34)],[.83,.58,.49,.47,.45,.45,.43,.36,.27,.14],bark,true)
	_wood(tree,[Vector3(-.08,2.0,-.14),Vector3(-.60,2.5,-.05),Vector3(-1.03,3.05,.06),Vector3(-1.10,3.55,.09)],[.29,.24,.16,.045],plain)
	_wood(tree,[Vector3(.03,1.94,-.17),Vector3(.55,2.41,-.45),Vector3(.94,2.80,-.76),Vector3(1.05,3.16,-.86)],[.27,.22,.14,.04],plain)
	_wood(tree,[Vector3(-.30,2.81,-.28),Vector3(-.15,3.20,-.90),Vector3(-.08,3.68,-1.15)],[.21,.14,.035],plain)
	for i in 5:
		var a := i*TAU/5.0+.28
		var d := Vector3(cos(a),0,sin(a))
		_wood(tree,[Vector3.UP*.35,d*.49+Vector3.UP*.14,d*(.92+.16*sin(i*4.0))-Vector3.UP*.04],[.26,.19,.055],plain)
	# The exposed ledge descends from the rooted bank to the inside of the
	# bend. Only its low toe sits beside the camera-facing tread.
	var rocks := [[Vector3(39.05,0,-1.0),Vector3(1.72,.75,1.48),.34],
		[Vector3(39.44,0,-2.35),Vector3(1.64,1.26,1.66),-.66],
		[Vector3(38.57,0,-3.34),Vector3(1.53,1.52,1.57),1.31],
		[Vector3(37.94,0,-4.49),Vector3(1.28,1.30,1.30),.72],
		[Vector3(44.98,0,-6.86),Vector3(.89,.43,.80),.94]]
	for i in rocks.size():
		var row: Array = rocks[i]
		var p: Vector3 = row[0]
		p.y = stage.ground(p.x)-.15
		var size: Vector3 = row[1]
		var node := stage._scatter(stage,"rock_a" if i%2==0 else "rock_b",[Transform3D(Basis(Vector3.UP,row[2])*Basis.from_scale(size),Vector3.ZERO)],true)
		node.position=p
		var bounds := node.custom_aabb
		stage.walls.add_box(node, bounds.get_center(), bounds.size * Vector3(.92, 1, .92), "spoor stone %d" % i)


# Build an irregular tapered stem along its axis. The oak has actual missing
# wood at waist height: rings on the camera-facing side move inward and the
# torn lip remains proud. Bark shading follows the same angular coordinates.
static func _wood(parent: Node3D, centers: Array, radii: Array, mat: Material, gouged := false) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: Array[PackedVector3Array] = []
	const SIDES := 48
	for i in centers.size():
		var axis: Vector3 = (centers[mini(i+1,centers.size()-1)]-centers[maxi(0,i-1)]).normalized()
		var right := axis.cross(Vector3.BACK).normalized()
		if right.length_squared()<.01: right=Vector3.RIGHT
		var across := right.cross(axis).normalized()
		var points := PackedVector3Array()
		for j in SIDES:
			var a := TAU*j/SIDES
			var r: float = radii[i]*(1.0+.09*sin(a*7.0+i*.47)+.052*sin(a*11.0-i*.73))
			if gouged:
				var da := absf(wrapf(a-.59,-PI,PI))
				var h: float = centers[i].y
				var bite := (1.0-smoothstep(.45,1.12,da))*(1.0-smoothstep(.12,.42,absf(h-.99-.10*sin(a*3.0))))
				r -= .32*bite
			points.append(centers[i]+(right*cos(a)+across*sin(a))*r)
		rings.append(points)
	for i in rings.size()-1:
		for j in SIDES:
			var k := (j+1)%SIDES
			for v: Vector3 in [rings[i][j],rings[i][k],rings[i+1][j],rings[i][k],rings[i+1][k],rings[i+1][j]]:
				surface.add_vertex(v)
	# Irregular broken tip, not an open tube.
	for j in SIDES:
		for v: Vector3 in [rings[-1][j],rings[-1][(j+1)%SIDES],centers[-1]+Vector3.UP*.025]:
			surface.add_vertex(v)
	surface.index()
	surface.generate_normals()
	var node := MeshInstance3D.new()
	node.mesh=surface.commit()
	node.material_override=mat
	parent.add_child(node)

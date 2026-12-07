extends RefCounted

const Geometry := preload("res://prologue/stage_geometry.gd")

const BEATS := [
	{"walk":"column"}, ["리나","여기까지 왔네. 열어만 주세요. 내가 쫓을 테니까."],
	["예준","잠깐, 문 바로 앞이잖아요. 제가 먼저 갈게요."], {"walk":"partition"},
	["어머니","아가씨도 거기 있어요. 저것들이 물러가야 열죠!"], ["예준","그러니까 절 보내 달라고요. 저도 밖에 나갈래요."],
	["어머니","나가면 밥은 누가 챙겨 주고? 잠은 어디서 자려고?"], ["예준","저 혼자서도 잘 살아요. 두고 보세요."],
	["어머니","……그래, 어디 보자. 독립 시험이야."], ["리나","아줌마, 쟤 아까 내 발자국 닦던 애잖아요?"],
	["어머니","얼마나 빠른데요, 쟤가."], {"encounter":"trial"}, ["예준","보셨죠?"],
	["리나","잘 피하네요. 아줌마, 해 넘어가요. 이제 좀 열어 줘요."]
]

const LAST_SHOUT := -1


# Apply the changes since the previous entrance without replaying its dialogue or combat.
static func restore_entrance(c) -> void:
	c._arm(true)
	c.stage.steel.hide()
	c.place_hero("arch", Vector2(-.64, -.40), Vector2(.846, .534))
	c.place_lina("arch", Vector2(-2.04, -1.40), 1.08)


# Relief on the existing rear wall, kept behind the combat and walking lanes.
static func _hall_relief(stage: Geometry) -> void:
	var warm := stage.kit.finish(Color("b49a7b"), .14, .2)
	for x: float in [17.1, 21.1]:
		# A segmented masonry arch and a fan of ribs around the lamp.
		for i in 13:
			var a := PI * (i + .5) / 13.0
			var block := stage.kit.box(stage, Vector3(.16, .53, .13), Vector3(x + cos(a)*1.68, 2.32 + sin(a)*1.32, -3.91), stage.lip)
			block.rotation.z = a
		for side: float in [-1.0, 1.0]:
			stage.kit.box(stage, Vector3(.16, 2.25, .14), Vector3(x + side*1.68, 1.18, -3.91), stage.lip)
		for i in 7:
			var angle := lerpf(-.95, .95, float(i)/6.0)
			var rib := stage.kit.box(stage.powered, Vector3(.06, .82, .09), Vector3(x + sin(angle)*.36, 2.53 + cos(angle)*.36, -3.80), warm)
			rib.rotation.z = -angle
		var light := OmniLight3D.new()
		stage.powered.add_child(light)
		light.position = Vector3(x, 2.6, -3.3)
		light.light_color = Color("ffd4a0")
		light.light_energy = 1.1
		light.omni_range = 4.5
	# Blue inlaid channels sit just above the stone, and go dark with the room.
	for row in [[19.4, 2.4, 5.0, .045], [22.0, 3.4, .045, 2.0], [23.3, 4.4, 2.6, .045]]:
		stage.kit.box(stage.powered, Vector3(row[2], .025, row[3]), Vector3(row[0], .012, row[1]), stage.seam)


static func build_hall(stage: Geometry) -> void:
	_hall_relief(stage)
	stage.gate = stage._door(Vector3(25.85,0,-2.94),-.76,true)
	_build_partition(stage)
	# Low parapets retain the view from the fixed camera while defining the room.
	for spec in [[Vector3(19.5,.36,5.3), Vector3(10.0,.72,.42)],
			[Vector3(25.8,.36,5.3), Vector3(2.7,.72,.42)],
			[Vector3(27.15,.36,3.2), Vector3(.42,.72,4.2)]]:
		var wall := stage.kit.box(stage, spec[1], spec[0], stage.stone)
		stage.walls.add_mesh(wall, "hall parapet")
		stage.kit.box(stage, Vector3(spec[1].x+.08,.12,spec[1].z+.08),
			spec[0]+Vector3(0,.38,0), stage.lip)
	# Rounded stone end caps join the straight sections at the front corners.
	for at: Vector3 in [Vector3(14.5,.36,5.3), Vector3(27.15,.36,5.3)]:
		var cap := MeshInstance3D.new()
		var shape := CylinderMesh.new()
		shape.top_radius = .25
		shape.bottom_radius = .25
		shape.height = .72
		shape.radial_segments = 12
		cap.mesh = shape
		cap.material_override = stage.stone
		stage.add_child(cap)
		cap.position = at


static func _build_partition(stage: Geometry) -> void:
	const JOINT := Vector2(22.05, -.55)
	const HEIGHT := 2.53
	stage.barrier = MeshInstance3D.new()
	stage.barrier.name = "PowerPartition"
	stage.add_child(stage.barrier)
	stage.barrier.position = Vector3(JOINT.x, 1.26, JOINT.y)
	_partition_pier(stage, Vector3.ZERO)
	for endpoint: Vector2 in [Vector2(24.15, -4.0), Vector2(24.15, 5.1)]:
		var delta := endpoint - JOINT
		var span := delta.length()
		var frame := stage._mount(Vector3(delta.x*.5, 0, delta.y*.5), stage.barrier)
		frame.rotation.y = atan2(delta.x, delta.y)
		stage.walls.add_box(frame, Vector3.ZERO, Vector3(.10, HEIGHT, span), "power partition", true)
		_partition_pier(stage, Vector3(delta.x, 0, delta.y))

		stage.kit.box(frame, Vector3(.22, .16, span), Vector3(0, -1.18, 0), stage.stone)
		stage.kit.box(frame, Vector3(.26, .055, span), Vector3(0, -1.07, 0), stage.lip)
		stage.kit.box(frame, Vector3(.085, .023, span), Vector3(0, -1.03, 0), stage.seam)

		var membrane := MeshInstance3D.new()
		var face := QuadMesh.new()
		face.size = Vector2(span, HEIGHT)
		membrane.mesh = face
		membrane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		frame.add_child(membrane)
		membrane.rotation.y = PI*.5
		var crystal := ShaderMaterial.new()
		crystal.shader = preload("res://prologue/barrier.gdshader")
		crystal.set_shader_parameter("grain", preload("res://assets/terrain/cradle/nacre.webp"))
		crystal.set_shader_parameter("bays", roundf(span / .96))
		membrane.material_override = crystal
	stage.barrier.hide()


static func _partition_pier(stage: Geometry, at: Vector3) -> void:
	# Slim octagonal jambs rise with the seal and withdraw into the sill.
	for course in [
			[-1.10, .30, .24, .29, stage.stone],
			[-.91, .24, .17, .12, stage.lip],
			[.02, .166, .121, 1.76, stage.stone],
			[.93, .137, .19, .14, stage.lip],
			[1.09, .124, .012, .26, stage.seam],
	]:
		var stone := MeshInstance3D.new()
		var shape := CylinderMesh.new()
		shape.bottom_radius = course[1]
		shape.top_radius = course[2]
		shape.height = course[3]
		shape.radial_segments = 8
		shape.rings = 0
		stone.mesh = shape
		stone.material_override = course[4]
		stage.barrier.add_child(stone)
		stone.position = at + Vector3.UP * float(course[0])
		stone.rotation.y = PI / 8.0


static func enter_cue(stage: Geometry, id: String) -> void:
	match id:
		"partition":
			stage.partitions_up = true
			stage.barrier.show()
			stage.barrier.scale.y = .04
			stage.create_tween().tween_property(stage.barrier,"scale:y",1.0,.38)

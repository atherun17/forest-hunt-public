extends RefCounted

const Geometry := preload("res://prologue/stage_geometry.gd")

const BEATS := [
	{"use":"seat"},
	["예준","어제도 이거 먹었는데요."],
	["어머니","먹어 보고 그래. 오늘 건 열매 가루 더 넣었어."],
	["어머니","등은 펴고."],
	{"walk":"threshold"},
	["보조기","들어가시면 안 됩니다."],
	["예준","내 집인데 내가 왜? 어머니, 얘 좀 비키라고 해요."],
	["어머니","거긴 불이 안 들어와. 체력실 다녀오면 열매즙 줄까?"],
	{"use":"rack"}, {"strike":"pad_near"}, {"strike":"pad_far"}, {"walk":"sunlight"},
	["예준","어머니, 여기만 따뜻해요."],
	["어머니","바깥바람 드는 데야. 먼지 들어가니까 눈 비비지 마."]
]

const LAST_SHOUT := -1



static func build_rooms(stage: Geometry) -> void:
	stage.room = stage.Room.instantiate()
	stage.add_child(stage.room)
	stage.room.position = stage.ROOM_AT
	# The room shell is one material-batched mesh. Follow the same curve
	# as tools/models/cradle/build_living_room.py, not its entire AABB.
	for i in 36:
		var x0 := -9.0+float(i)*.5
		var x1 := x0+.5
		var a := Vector2(x0,stage._shell_back(x0))
		var b := Vector2(x1,stage._shell_back(x1))
		var c := (a+b)*.5+Vector2(0,.08)
		stage.walls.add_box(stage.room,Vector3(c.x,1.0,c.y),Vector3(a.distance_to(b)+.06,2.0,.44),"curved room wall",false,atan2(a.y-b.y,b.x-a.x))
		# The strip between the curved shell and the rear stone apron is
		# scenery, not a second passage. Fill it behind the visible shell
		# so actors cannot walk around the end into the occluded pocket.
		# Keep the real exit open beyond the shell's rightmost end.
		var rear := -4.55-stage.ROOM_AT.z
		var edge := minf(a.y,b.y)-.10
		if edge>rear:
			stage.walls.add_box(stage.room,Vector3(c.x,1.0,(rear+edge)*.5),Vector3(x1-x0,2.0,edge-rear),"room rear no-walk")
	for x: float in [-8.1,-5.9,-1.38,4.13,6.9,8.5]:
		stage.walls.add_box(stage.room,Vector3(x,.3,stage._shell_back(x)+.08),Vector3(.96,.6,.68),"room pilaster")
	# #688 replaced the household meshes. Match the authored coordinates in
	# build_living_room.py, not a combined Furnishings mesh AABB.
	stage.walls.add_box(stage.room,Vector3(4.80,.48,-1.20),Vector3(2.10,.96,.75),"reading shelf")
	stage.walls.add_box(stage.room,Vector3(-4.07,.48,2.93),Vector3(1.98,.96,.84),"repair bench",false,.54)
	stage.walls.add_box(stage.room,Vector3(-2.74,.35,3.45),Vector3(.86,.70,.72),"sewing basket")
	stage.walls.add_box(stage.room,Vector3(-5.62,.28,-1.07),Vector3(.40,.56,.40),"water vessel")
	# Approximate the oval table with strips; the intentionally occupied
	# stool lies outside the expanded strips, including its seated pose.
	for row in [[0.0,2.25,.64],[-.46,1.40,.30],[.46,1.40,.30],[-.64,.90,.22],[.64,.90,.22]]:
		var center := Vector3(.12,.48,.06)+Basis(Vector3.UP,.18)*Vector3(0,0,row[0])
		stage.walls.add_box(stage.room,center,Vector3(row[1],.96,row[2]),"meal table",false,.18)
	var flags: Array[Material] = []
	for tone in ["68767b","707b7c","737d7b","657377","707c80"]:
		flags.append(stage.kit.finish(Color(tone),.23,0.0,null,true))
	stage.walls.add_mesh(stage.kit.box(stage,Vector3(47,1.30,8),Vector3(3,.14,-8.1),stage.lip),"rear stone apron")
	var trial_paving := ShaderMaterial.new()
	trial_paving.shader = preload("res://prologue/trial_paving.gdshader")
	trial_paving.set_shader_parameter("paving",preload("res://assets/terrain/cradle/living_paving.webp"))
	for i in range(-6,15):
		for j in range(-3,4):
			var at := Vector3(i*2.0+(j%2)*0.50,-0.065,j*2.0)
			if at.x<2.6: continue
			var paint := flags[posmod(i*3+j*2,5)]
			if at.x<24.0:
				stage.kit.box(stage,Vector3(1.975,.12,1.977),at,trial_paving if at.x>=14.0 else paint)
				continue
			var step := stage.kit.build("road_crack_a" if posmod(i+j,3) else "road_crack_b")
			stage.add_child(step)
			step.position=at+Vector3.UP*.025
			step.rotation.y=PI*.5*posmod(i*3+j,4)
			(step.get_child(0) as MeshInstance3D).material_override=paint
	for row in [[7.2,3.9],[14.6,3.7],[20.1,6.7],[25.5,3.7]]:
		var x := float(row[0]); var span := float(row[1]); var z := -4.35
		stage.kit.box(stage,Vector3(span,4.8,0.75),Vector3(x,1.9,z),stage.stone)
		stage.walls.add_mesh(stage.kit.box(stage,Vector3(span+0.18,0.45,1.05),Vector3(x,0.27,z),stage.lip),"hall wall")
		stage.kit.box(stage,Vector3(span+0.1,0.17,0.98),Vector3(x,3.72,z),stage.lip)
		for h: float in [0.84,2.85]:
			stage.kit.box(stage.powered,Vector3(span,0.027,0.04),Vector3(x,h,z+0.39),stage.seam)
		for s: float in [-1,1]:
			var rib := stage.kit.box(stage,Vector3(0.19,3.6,0.41),Vector3(x+s*(span*.5-.26),1.95,z+.39),stage.lip)
			rib.rotation.z = s*0.065
	# The unlit compartment door stands where the living room's stone ends.
	stage._arch(Vector3(3.6,0,-3.86),1.09,1.32)
	stage.walls.add_mesh(stage.kit.box(stage,Vector3(3.05,3.85,0.3),Vector3(3.6,1.75,-4.40),stage.kit.finish(Color("2a393d"),0.0)),"sealed compartment door")
	# Real lights preserve the flagstone detail. Do not lay additive light
	# planes over the hall floor: GL Compatibility intermittently renders
	# the overlapping floor tiles as solid white (#742).
	for x: float in [4,11,20]:
		var wick := OmniLight3D.new()
		stage.powered.add_child(wick)
		wick.position = Vector3(x,2.8,-2.7)
		wick.light_color = Color("98d6db")
		wick.light_energy = .48
		wick.omni_range = 6.1



static func build_training(stage: Geometry) -> void:
	stage._column(8.0,2.36).name = "TrainingPillar"
	stage.rear_door = stage._door(Vector3(10.9,0,-4.08),0)
	# Keep the warm daylight cue without a second additive floor plane.
	var sunlight := OmniLight3D.new()
	stage.add_child(sunlight)
	sunlight.position = Vector3(10.6,1.2,-2.3)
	sunlight.light_color = Color("ffd397")
	sunlight.light_energy = 1.55
	sunlight.omni_range = 3.4
	sunlight.omni_attenuation = 1.6
	stage.add_child(stage.steel)
	stage.steel.position = stage.mark("rack") + Vector3(0,.04,-.30)
	stage.steel.position.y=.23
	stage.steel.rotation.z = -.23
	stage.add_child(stage.pad)
	stage.pad.position = stage.mark("pad_near")
	# A sewn leather practice cushion on its stand until the courier model lands.
	stage._turn(stage.pad,Vector3.UP*.09,.42,.31,.18,stage.lip)
	stage._turn(stage.pad,Vector3.UP*.36,.11,.09,.50,stage.bronze)
	for i in 3:
		var cushion := stage._turn(stage.pad,Vector3(0,.69,.05*i),.45-absf(i-1)*.045,.45-absf(i-1)*.045,.07,
			stage.kit.finish(Color("91684e") if i!=1 else Color("c4a57a"),.03))
		cushion.rotation.x = 1.18


static func enter_cue(stage: Geometry, id: String) -> void:
	match id:
		"rack", "dropped_sword": stage.steel.hide()
		"pad_near":
			stage.create_tween().tween_property(stage.pad,"position",stage.mark("pad_far"),.48)

extends RefCounted
const Creature := preload("res://enemy_art.gd")

const Geometry := preload("res://prologue/stage_geometry.gd")

const BEATS := [
	{"walk":"fork"}, ["어머니","발밑! 돌 튀어나왔어."], ["어머니","또 저놈들이잖아. 문 닫고 들어가자."],
	["리나","저는 저 위로 가야 돼요. 여기서 기다려요, 제가 쫓아갈게요!"], {"encounter":"hounds"},
	["예준","제가 나오길 잘했죠?"], ["리나","이끼에 발이 밀려서 그래요. ……그래도 고마워요."],
	["예준","어, 여기에도 있어요. 이쪽은 밟지 마세요."], {"hold":"retrieve_dagger"}, ["리나","아까…… 쫓겨 온 거 맞아요. 저 모퉁이도 못 돌았어요."],
	["리나","저기까지만 내 옆에 있어 줄래요?"], ["예준","갈게요."]
]

const LAST_SHOUT := 3

# A waiting place to the side of the gate, shared by continuous play and the practice entrance.
const DOOR_LINA_OFFSET := Vector2(-1.60, 2.60)


# Apply the changes since the previous entrance without replaying its dialogue or combat.
static func restore_entrance(c) -> void:
	c.vfx.play_cue(&"bracelet")
	c.vfx._process(c.vfx.transfer_seconds + .01)
	c.stage.enter_cue("outer_door")
	c.cradle_audio.cue("wrist_voice")
	c.cradle_audio.cue("outer_door", true)
	c.place_hero("outer_door", Vector2(-.78, .59), Vector2(.797, -.604))
	c.place_lina("outer_door", DOOR_LINA_OFFSET, -.52)


static func build_slope(stage: Geometry) -> void:
	# Exterior is a removable roof: the same hall remains playable indoors.
	stage.exterior = Node3D.new()
	stage.exterior.name = "CradleExterior"
	stage.add_child(stage.exterior)
	stage.exterior.hide()
	var cliff := preload("res://assets/models/cradle_cliff_set.glb").instantiate() as Node3D
	stage.exterior.add_child(cliff)
	cliff.position = Vector3(23.62, 0, -2.40)
	cliff.rotation.y = atan2(.928, .373)
	# Visible only outdoors; leave the doorway clear between the two walls.
	for side in [-1.0, 1.0]:
		stage.walls.add_box(cliff, Vector3(side * 7.08, 1.5, -.15), Vector3(11.84, 3, .30), "cliff face", true)
	var ridge := {}
	stage._pose(ridge, "tree_a", Vector3(-5.8, 4.7, -2.0), .8, 945)
	for i in 12:
		var x := -7.1 + i * 1.28
		if i in [1, 5, 10]:
			stage._pose(ridge, "tree_b", Vector3(x, 4.8, -1.9), .64, 980 + i)
		if absf(x) > 1.7:
			stage._pose(ridge, "rock_b", Vector3(x, -.1, .25), .32 + .06 * (i % 3), 1000 + i)
			stage._pose(ridge, "reed_low", Vector3(x + .35, -.1, .45), .58, 1020 + i)
	for id: String in ridge:
		if id == "reed_low": stage._scatter_reed(cliff, id, ridge[id], Color("879371"))
		else: stage._scatter(cliff, id, ridge[id], true)
	var slope := stage._mount(Vector3(28,0,0))
	slope.rotation.z = -atan(.105)
	var land := PlaneMesh.new()
	land.size = Vector2(68,68)
	var grass := ShaderMaterial.new()
	grass.shader = preload("res://prologue/slope.gdshader")
	grass.set_shader_parameter("grass",preload("res://assets/terrain/brent_paint/grass.webp"))
	grass.set_shader_parameter("earth",preload("res://assets/terrain/brent_paint/dirt.webp"))
	grass.set_shader_parameter("dog_tracks",false)
	stage.spoor_ground = grass
	var xs := [0.0,14.0,24.0,68.0]
	var zs := [-34.0,-8.0,0.0,34.0]
	for ix in 3:
		for iz in 3:
			var tile := PlaneMesh.new()
			tile.size=Vector2(xs[ix+1]-xs[ix],zs[iz+1]-zs[iz])
			if ix==1 and iz==1:
				tile.subdivide_width=159
				tile.subdivide_depth=127
			var piece := MeshInstance3D.new()
			piece.mesh=tile
			piece.material_override=grass
			piece.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			slope.add_child(piece)
			piece.position=Vector3((xs[ix]+xs[ix+1])*.5,-.12,(zs[iz]+zs[iz+1])*.5)
	# Meet the sloping trail exactly at its crest. A continuous bed of earth
	# shows through the apron joints and below the rocks on the hall side.
	var level_ground := MeshInstance3D.new()
	level_ground.mesh=land
	level_ground.material_override=grass
	level_ground.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	stage.add_child(level_ground)
	level_ground.position=Vector3(-6,-.12,0)
	# Reuse Quaternius geometry with the slope-specific painted material.
	var poses := {}
	var near_trees := ["tree_a", "tree_b", "pine_b", "tree_a", "tree_b"]
	var far_trees := ["pine_a", "tree_b", "pine_b", "tree_a"]
	for i in 29:
		var x := 1.0+i%15*1.87
		if x>13.5 and x<22.8: continue # Sight line to the lit roofs below the bend.
		var z := -maxf(x-5,0)*.33-(3.5+i%3*1.10 if i<15 else 8.6+i%4)
		var trees := near_trees if i < 15 else far_trees
		var species: String = trees[i % trees.size()]
		var crown_size := .91 + .10 * (i % 5)
		stage._pose(poses, species, Vector3(x, 0, z), crown_size, i)
		if species.begins_with("pine"):
			var index: int = poses[species].size() - 1
			var tree: Transform3D = poses[species][index]
			tree.basis = tree.basis.scaled(Vector3(.77, 1.02, .77))
			poses[species][index] = tree
	# The roots and stone shelves set the patch centers. Leave both hunting
	# camps, Lina's approach and the tread around the bend clear.
	var rng := RandomNumberGenerator.new()
	rng.seed = 67833
	for patch: Vector4 in [
			Vector4(1.2, -4.1, .8, .86), Vector4(3.6, -4.8, 1.0, 1.05),
			Vector4(6.0, -4.1, .85, .80), Vector4(7.8, -5.3, 1.2, 1.00),
			Vector4(9.7, -5.6, .95, 1.05), Vector4(11.3, -4.5, 1.10, .76),
			Vector4(11.4, -2.2, .75, .38), Vector4(13.7, -5.1, .96, .52),
			Vector4(17.7, -7.8, 1.05, .74), Vector4(20.0, -8.7, 1.1, .81),
			Vector4(24.6, -9.9, 1.24, .98), Vector4(27.6, -11.5, 1.0, .91),
			Vector4(1.3, 4.5, .95, .75), Vector4(2.5, 5.25, 1.06, .88),
			Vector4(4.3, 5.7, 1.2, .72), Vector4(4.8, 6.9, .87, .83),
			Vector4(7.0, 4.6, .85, .43), Vector4(9.0, 6.0, 1.05, .65),
			Vector4(11.7, 6.3, 1.15, .55), Vector4(14.5, 4.0, 1.1, .61),
			Vector4(17.2, 1.7, 1.05, .47), Vector4(20.1, -.9, .9, .61),
			Vector4(23.3, -3.2, 1.22, .71), Vector4(25.5, -4.1, .89, .70),
	]:
		_grow_verge(stage, poses, rng, patch)
	for id: String in poses:
		if id == "reed_low": stage._scatter_reed(slope, id, poses[id], Color("879371"))
		else: stage._scatter(slope, id, poses[id], true)

	for i in 7:
		var home := stage._mount(Vector3(11+i%4*3.1,-.20,-10.6-floori(i/4.0)*3.1),slope)
		home.scale=Vector3.ONE*.68
		preload("res://town_landmarks.gd").building(home,{"id":"inn" if i%3 else "guild","size":[3.2,3.5]})
		stage.walls.add_box(home,Vector3(0,1.4,0),Vector3(3.38,2.8,3.65),"slope building")
	for i in 2:
		var dog := Creature.figure("briar_wolf")
		stage.add_child(dog)
		# The same two places the pack starts from, so the fight opens without a pop.
		var spot := [Vector3(-1.0,0,2.4),Vector3(-1.45,0,-2.5)][i] as Vector3
		dog.position = stage.PACK_AT+spot+Vector3.UP*stage.ground(stage.PACK_AT.x+spot.x)
		dog.rotation.y = atan2(-spot.x+.8,-spot.z+.35)
		dog.hide()
		stage.dogs.append(dog)


static func _grow_verge(stage: Geometry, poses: Dictionary, rng: RandomNumberGenerator, patch: Vector4) -> void:
	var center := Vector3(patch.x, -.10, patch.y)
	stage._pose(poses, "rock_b", center, patch.w*.41, rng.randi_range(0, 500))
	var bush := center + Vector3(patch.z*.32, 0, -.13)
	stage._pose(poses, "bush", bush, patch.w*.76, rng.randi_range(0, 500))
	var shrubs: Array = poses["bush"]
	var shape: Transform3D = shrubs.back()
	shape.basis = shape.basis.scaled(Vector3(1.28, .66, 1.1))
	shrubs[shrubs.size()-1] = shape
	for i in 12:
		var angle := rng.randf_range(0.0, TAU)
		var reach := rng.randf_range(.28, patch.z)
		var at := center + Vector3(cos(angle)*reach, 0, sin(angle)*reach*.62)
		var id := "reed_low" if i%4 == 0 else "grass"
		stage._pose(poses, id, at, patch.w*rng.randf_range(.47, .98), rng.randi_range(0, 500))



static func enter_cue(stage: Geometry, id: String) -> void:
	match id:
		"fork":
			stage.lamp.light_energy = .81; stage.env.ambient_light_energy = .80
		"hounds_gone":
			stage.spoor_ground.set_shader_parameter("dog_tracks",true)
			for dog in stage.dogs:
				dog.rotation.y = 2.6
				var flee := stage.create_tween()
				var finish := dog.position+Vector3(3,0,-5)
				flee.tween_method(func(at: Vector3): dog.position=stage.wall_move(dog.position,at,.83),dog.position,finish,.90)
				flee.tween_callback(dog.hide)

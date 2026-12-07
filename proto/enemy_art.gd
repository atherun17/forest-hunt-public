extends RefCounted

const Figures := preload("res://actors.gd")
const ToonKit := preload("res://art/toon_kit.gd")
const AssetSlots := preload("res://art/asset_slots.gd")

static var slime_core: ArrayMesh
static var slime_glass: ArrayMesh
static var wolf_mesh: ArrayMesh


# One vertex-coloured surface per figure keeps a large group inexpensive on WebGL.
static func _bake(sculpt: Figures.Sculpt, jelly := false) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for paint in sculpt.surfaces:
		var faces: SurfaceTool = sculpt.surfaces[paint]
		var arrays := faces.commit_to_arrays()
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		for i in vertices.size():
			surface.set_color(Color.html(paint))
			surface.set_normal(normals[i])
			surface.add_vertex(vertices[i])
	var material := ToonKit.vertex_paint(jelly)
	surface.set_material(material)
	surface.index()
	return surface.commit()


static func _piece(mesh: Mesh) -> MeshInstance3D:
	var model := MeshInstance3D.new()
	model.mesh = mesh
	model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return model


static func slime() -> Node3D:
	if not slime_core:
		var moss := Figures.Sculpt.new()
		moss.blob("408d77", Vector3(0,.30,0), Vector3(.415,.28,.38), 9)
		moss.blob("7dd288", Vector3(-.12,.38,-.13), Vector3(.18,.14,.15), 6)
		var shell := Figures.Sculpt.new()
		shell.stroke("66ce9e", [Vector3(0,.045,0), Vector3(0,.13,0), Vector3(0,.30,0), Vector3(0,.48,-.02), Vector3(0,.61,-.045), Vector3(0,.65,-.045)],
				[Vector2(.355,.36),Vector2(.51,.47),Vector2(.51,.465),Vector2(.411,.385),Vector2(.238,.22),Vector2(.044,.04)], 10)
		for s: float in [-1,1]:
			moss.blob("263f43", Vector3(s*.167,.34,.416), Vector3(.043,.077,.021), 6)
			moss.blob("fff3c7", Vector3(s*.167-.013,.373,.436), Vector3(.013,.018,.009), 5)
		# Asymmetric leaf pair and the dew spot read from above as well as head-on.
		moss.rod("577a42", Vector3(-.016,.59,-.04), Vector3(-.065,.77,-.06), .035,.018, 5)
		moss.stroke("99c75d",[Vector3(-.045,.69,-.06),Vector3(-.21,.77,-.06),Vector3(-.33,.88,-.09)],
				[Vector2(.023,.022),Vector2(.104,.046),Vector2(.004,.01)], 5)
		moss.stroke("cde780",[Vector3(-.05,.70,-.06),Vector3(.07,.83,-.09),Vector3(.16,.91,-.15)],
				[Vector2(.02,.02),Vector2(.081,.047),Vector2(.006,.008)], 5)
		moss.blob("d9f6c2", Vector3(-.29,.48,.256), Vector3(.077,.036,.034), 6)
		slime_core = _bake(moss)
		slime_glass = _bake(shell, true)
	var model := _piece(slime_core)
	model.add_child(_piece(slime_glass))
	return model


static func wolf() -> Node3D:
	if wolf_mesh:
		return _piece(wolf_mesh)
	var coat := Figures.Sculpt.new()
	var slate := "536777"
	var dusk := "354450"
	var ruff := "817a68"
	var cream := "eacda2"
	for s: float in [-1,1]:
		for z: float in [-.39,.37]:
			var hip := Vector3(s*.20,.59,z)
			var knee := Vector3(s*.23,.31,z + (.08 if z > 0 else -.16))
			var paw := Vector3(s*.235,.076,z + s*.065)
			coat.rod(slate,hip,knee,.113,.073,6)
			coat.rod(dusk,knee,paw,.074,.048,6)
			coat.blob(dusk,paw+Vector3(0,-.024,.035),Vector3(.079,.052,.123),6)
	coat.blob(slate,Vector3(0,.61,-.04),Vector3(.28,.264,.61),8)
	coat.blob(ruff,Vector3(0,.72,.31),Vector3(.308,.32,.31),8)
	coat.blob(slate,Vector3(0,.91,.53),Vector3(.254,.25,.274),8)
	coat.stroke(cream,[Vector3(0,.88,.63),Vector3(0,.84,.81),Vector3(0,.845,.96)],
			[Vector2(.20,.15),Vector2(.136,.105),Vector2(.074,.06)],7)
	coat.blob(dusk,Vector3(0,.87,.96),Vector3(.094,.063,.070),6)
	for s: float in [-1,1]:
		coat.rod("a53d38",Vector3(s*.14,1.04,.62),Vector3(s*.29,1.48,.64),.085,.005,6)
		coat.stroke(slate,[Vector3(s*.163,1.02,.47),Vector3(s*.194,1.15,.455),Vector3(s*.212,1.39,.43)],
				[Vector2(.112,.083),Vector2(.081,.061),Vector2(.007,.006)],5)
		coat.stroke("ca957d",[Vector3(s*.170,1.087,.518),Vector3(s*.190,1.18,.502),Vector3(s*.208,1.31,.47)],
				[Vector2(.051,.021),Vector2(.038,.017),Vector2(.005,.004)],5)
		coat.blob("fac36f",Vector3(s*.166,.99,.722),Vector3(.059,.043,.034),5)
		coat.blob(dusk,Vector3(s*.172,.986,.748),Vector3(.019,.029,.014),5)
		coat.stroke(cream,[Vector3(s*.149,.865,.62),Vector3(s*.247,.83,.58),Vector3(s*.35,.79,.48)],
				[Vector2(.108,.10),Vector2(.091,.065),Vector2(.007,.008)],5)
		for i in 3:
			var base := Vector3(s*(.15+i*.025),.92-i*.063,.25-i*.17)
			var spike := base+Vector3(s*.116,.175,-.23)
			coat.rod("ab7954",base,spike,.090,.004,5)
	coat.stroke(slate,[Vector3(0,.64,-.49),Vector3(.025,.70,-.73),Vector3(.065,.78,-.96),Vector3(.097,.89,-1.10)],
			[Vector2(.12,.12),Vector2(.146,.132),Vector2(.125,.146),Vector2(.063,.074)],7)
	coat.rod(cream,Vector3(.064,.78,-.958),Vector3(.118,.99,-1.21),.125,.008,6)
	wolf_mesh = _bake(coat)
	return _piece(wolf_mesh)


static var models: Dictionary = {}
static var wisp_light: ShaderMaterial
static var wisp_glow: QuadMesh


static func figure(kind: String) -> Node3D:
	var slotted := AssetSlots.model(kind)
	if slotted:
		if not AssetSlots.procedural_models:
			match kind:
				"ruins_wisp": _light_ruins_wisp(slotted)
				"corrupted_rune_knight": _equip_rune_knight(slotted)
		return slotted
	match kind:
		"charging_stag": return stag()
		"briar_wolf": return wolf()
		"horn_boar": return boar()
	if not models.has(kind):
		var sculpture := Figures.Sculpt.new()
		match kind:
			"ruins_wisp": _wisp(sculpture)
			"cracked_stonekin": _stonekin(sculpture)
			"spore_puff": _mushroom(sculpture)
			"corrupted_rune_knight": _knight(sculpture)
		models[kind] = _bake(sculpture)
	return _piece(models[kind])


static func _light_ruins_wisp(figure_root: Node3D) -> void:
	var flame := figure_root.find_child("Fireball_flame_only", true, false) as MeshInstance3D
	# Keep the flame wisps and the glow centered over the same ground shadow.
	var center := Vector3.UP * 0.73
	flame.scale *= Vector3(0.92, 0.53, 2.10)
	flame.position += center - flame.transform * flame.get_aabb().get_center()
	if not wisp_light:
		wisp_light = ShaderMaterial.new()
		wisp_light.shader = preload("res://art/wisp_light.gdshader")
		wisp_glow = _make_wisp_glow()
	flame.set_surface_override_material(0, wisp_light)
	var glow := _piece(wisp_glow)
	glow.name = "WispGlow"
	glow.position = center
	figure_root.add_child(glow)


static func _make_wisp_glow() -> QuadMesh:
	var falloff := Gradient.new()
	falloff.offsets = PackedFloat32Array([0.0, 0.29, 0.47, 0.60, 1.0])
	falloff.colors = PackedColorArray([Color("f3fff4ff"), Color("c4fdfaff"),
		Color("5ce8f2ef"), Color("4bbbe170"), Color("3da9dc00")])
	var radial := GradientTexture2D.new()
	radial.gradient = falloff
	radial.fill = GradientTexture2D.FILL_RADIAL
	radial.fill_from = Vector2(0.5, 0.5)
	radial.fill_to = Vector2(1.0, 0.5)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.albedo_texture = radial
	var quad := QuadMesh.new()
	quad.size = Vector2(1.90, 1.90)
	quad.material = material
	return quad


static func _equip_rune_knight(figure_root: Node3D) -> void:
	var rig := figure_root.find_child("Skeleton3D", true, false) as Skeleton3D
	var grip := BoneAttachment3D.new()
	grip.name = "SwordGrip"
	grip.bone_name = "Palm.R"
	rig.add_child(grip)
	var sword := preload("res://assets/third_party/quaternius_knight/sword.glb").instantiate() as Node3D
	sword.name = "Sword"
	# The sword's origin is at its grip and its blade points along local Y.
	sword.rotation.z = PI / 2.0
	grip.add_child(sword)
	AssetSlots.tint(sword)


static func stag() -> Node3D:
	if models.has("meadow_stag"):
		return _piece(models.meadow_stag)
	var s := Figures.Sculpt.new()
	for side: float in [-1,1]:
		for z: float in [-.33,.33]:
			s.rod("75513d",Vector3(side*.18,.79,z),Vector3(side*.21,.12,z),.064,.035,6)
			s.blob("3c3935",Vector3(side*.21,.07,z+.02),Vector3(.06,.06,.10),5)
		s.rod("815c3e",Vector3(side*.12,1.53,.49),Vector3(side*.31,1.99,.36),.066,.035,6)
		s.rod("ddc79a",Vector3(side*.31,1.99,.36),Vector3(side*.48,2.20,.20),.036,.003,5)
		s.rod("ddc79a",Vector3(side*.26,1.87,.39),Vector3(side*.15,2.13,.52),.035,.003,5)
		s.rod("ddc79a",Vector3(side*.37,2.06,.30),Vector3(side*.55,2.09,.48),.028,.003,5)
		s.blob("bb9461",Vector3(side*.25,1.46,.32),Vector3(.18,.07,.10),6)
		s.blob("272e30",Vector3(side*.14,1.46,.65),Vector3(.032,.039,.022),5)
	s.blob("a97e51",Vector3(0,.86,-.02),Vector3(.27,.29,.55),8)
	s.rod("b58c58",Vector3(0,.91,.31),Vector3(0,1.39,.47),.19,.14,7)
	s.blob("c8a16c",Vector3(0,1.43,.52),Vector3(.20,.18,.27),7)
	s.blob("3f3a32",Vector3(0,1.38,.77),Vector3(.12,.08,.07),6)
	s.blob("f0dbad",Vector3(0,.96,-.52),Vector3(.13,.12,.10),6)
	models.meadow_stag = _bake(s)
	return _piece(models.meadow_stag)


static func boar() -> Node3D:
	if models.has("spore_boar"):
		return _piece(models.spore_boar)
	var s := Figures.Sculpt.new()
	for side: float in [-1,1]:
		for z: float in [-.31,.33]:
			s.rod("574a40",Vector3(side*.26,.49,z),Vector3(side*.27,.06,z),.10,.065,6)
		s.blob("544c3f",Vector3(side*.25,.75,.34),Vector3(.14,.19,.09),6)
		s.rod("f1dfaa",Vector3(side*.22,.35,.69),Vector3(side*.34,.66,.76),.07,.004,6)
	s.blob("7c7560",Vector3(0,.57,-.08),Vector3(.40,.36,.63),8)
	s.blob("6b5949",Vector3(0,.49,.45),Vector3(.32,.29,.37),8)
	s.blob("b38a6f",Vector3(0,.42,.76),Vector3(.24,.14,.09),7)
	for side: float in [-1,1]:
		s.blob("302f2c",Vector3(side*.10,.43,.84),Vector3(.034,.032,.018),5)
		s.blob("f0c975",Vector3(side*.26,.65,.60),Vector3(.036,.04,.025),5)
	for i in 5:
		var a := Vector3(sin(i*2.4)*.24,.83,-.49+i*.17)
		s.rod("9ca85c",a,a+Vector3.UP*.18,.04,.04,5)
		s.blob("bdd07a",a+Vector3.UP*.20,Vector3(.16,.09,.14),7)
		s.blob("eee2a2",a+Vector3.UP*.27,Vector3(.05,.025,.05),5)
	models.spore_boar = _bake(s)
	return _piece(models.spore_boar)


static func _wisp(s: Figures.Sculpt) -> void:
	s.stroke("419cc2",[Vector3(0,.23,0),Vector3(0,.42,0),Vector3(0,.64,0),Vector3(.05,.84,-.04),Vector3(.19,1.17,-.12)],
		[Vector2(.03,.03),Vector2(.28,.25),Vector2(.32,.27),Vector2(.17,.16),Vector2(.004,.004)],8)
	s.stroke("a0eddf",[Vector3(0,.34,.12),Vector3(0,.54,.18),Vector3(-.03,.70,.15),Vector3(-.11,.84,.12)],
		[Vector2(.055,.04),Vector2(.19,.11),Vector2(.11,.06),Vector2(.01,.01)],7)
	for side: float in [-1,1]:
		s.rod("76d9cc",Vector3(side*.19,.48,-.06),Vector3(side*.37,.89,-.10),.103,.004,6)
		s.blob("263b63",Vector3(side*.106,.598,.263),Vector3(.033,.047,.016),5)
	s.blob("e4f6c8",Vector3(.20,.94,-.10),Vector3(.054,.069,.047),5)


static func _stonekin(s: Figures.Sculpt) -> void:
	for side: float in [-1,1]:
		s.blob("626e76",Vector3(side*.235,.21,0),Vector3(.23,.225,.27),6)
		s.blob("88918b",Vector3(side*.55,.83,0),Vector3(.31,.28,.29),6)
		s.blob("748079",Vector3(side*.64,.47,.08),Vector3(.24,.24,.26),6)
		s.blob("a0b277",Vector3(side*.58,1.00,-.03),Vector3(.22,.095,.19),6)
	s.blob("85918c",Vector3(0,.70,0),Vector3(.48,.48,.31),6)
	s.blob("a3a99a",Vector3(0,1.16,.015),Vector3(.30,.25,.26),6)
	s.blob("a7bb80",Vector3(-.045,1.34,-.02),Vector3(.26,.09,.21),6)
	s.rod("83e1c5",Vector3(-.17,1.18,.225),Vector3(.17,1.18,.225),.036,.036,5)
	s.rod("475e61",Vector3(.10,1.02,.225),Vector3(-.12,.80,.291),.039,.039,4)
	s.rod("9ee7bb",Vector3(-.12,.81,.306),Vector3(.013,.67,.307),.027,.017,4)


static func _mushroom(s: Figures.Sculpt) -> void:
	for side: float in [-1,1]:
		s.blob("65424a",Vector3(side*.18,.095,.018),Vector3(.13,.088,.18),6)
	s.blob("edbd86",Vector3(0,.35,0),Vector3(.27,.29,.23),7)
	s.stroke("e99365",[Vector3(0,.49,0),Vector3(0,.57,0)], [Vector2(.38,.32),Vector2(.42,.36)],9)
	s.stroke("c54d54",[Vector3(0,.56,0),Vector3(0,.62,0),Vector3(0,.79,-.01),Vector3(-.035,.91,0)],
		[Vector2(.47,.40),Vector2(.49,.42),Vector2(.34,.30),Vector2(.095,.085)],9)
	for i in 5:
		var angle := (i+.25)*TAU/5.0
		s.blob("ffe1a0",Vector3(cos(angle)*.29,.776,sin(angle)*.24),Vector3(.069,.043,.063),6)
	s.blob("ffe2a5",Vector3(-.04,.91,.012),Vector3(.103,.038,.077),6)
	for side: float in [-1,1]:
		s.blob("613e41",Vector3(side*.104,.396,.202),Vector3(.028,.047,.02),5)


static func _knight(s: Figures.Sculpt) -> void:
	for side: float in [-1,1]:
		s.rod("3f3a53",Vector3(side*.18,.70,-.01),Vector3(side*.20,.16,.015),.14,.09,6)
		s.blob("554660",Vector3(side*.20,.10,.065),Vector3(.14,.10,.20),6)
		s.blob("635478",Vector3(side*.35,1.10,0),Vector3(.22,.17,.225),6)
		s.rod("483d55",Vector3(side*.37,1.02,0),Vector3(side*.41,.70,.12),.107,.079,6)
		s.rod("a68acb",Vector3(side*.23,1.48,-.04),Vector3(side*.37,1.74,-.15),.077,.005,5)
	s.stroke("5b4b68",[Vector3(0,.48,0),Vector3(0,.74,0),Vector3(0,1.07,.015),Vector3(0,1.20,0)],
		[Vector2(.36,.23),Vector2(.25,.23),Vector2(.37,.235),Vector2(.20,.18)],7)
	s.blob("645570",Vector3(0,1.38,0),Vector3(.27,.25,.249),7)
	s.rod("e2a3ff",Vector3(-.17,1.401,.194),Vector3(.166,1.39,.207),.029,.034,5)
	s.rod("d791f4",Vector3(.13,1.077,.193),Vector3(-.062,.91,.215),.031,.027,4)
	s.rod("b981d7",Vector3(-.062,.91,.214),Vector3(.054,.804,.204),.026,.014,4)
	s.rod("bc8e77",Vector3(.43,.68,.13),Vector3(.53,.90,.28),.051,.046,5)
	s.rod("be9fbd",Vector3(.40,.86,.26),Vector3(.66,.83,.26),.034,.035,5)
	s.stroke("c8a9d3",[Vector3(.53,.86,.26),Vector3(.57,1.03,.30),Vector3(.73,1.64,.41)],
		[Vector2(.087,.036),Vector2(.095,.032),Vector2(.004,.004)],4)

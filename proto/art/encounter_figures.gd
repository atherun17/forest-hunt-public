extends RefCounted

const Figures := preload("res://actors.gd")
const Creatures := preload("res://enemy_art.gd")
const AssetSlots := preload("res://art/asset_slots.gd")

static func _piece(body: Figures.Sculpt) -> Node3D:
	return Creatures._piece(Creatures._bake(body))


static func alpha() -> Node3D:
	var slotted := AssetSlots.model("boss_alpha")
	if slotted:
		# Rigged CC0 wolf: the run clip loops on its own so the miniboss animates without extra driving.
		for player: AnimationPlayer in slotted.find_children("*", "AnimationPlayer", true, false):
			for clip in [&"run", &"idle"]:
				if player.has_animation(clip):
					player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
			if player.has_animation(&"run"):
				player.play(&"run")
		return slotted
	var wolf := Creatures.wolf()
	wolf.scale = Vector3.ONE * 1.82
	var crown := Figures.Sculpt.new()
	for side: float in [-1.0, 1.0]:
		for i in 4:
			var a := Vector3(side * (.12 + .017 * i), 1.00 - .09 * i, .44 - .22 * i)
			var b := a + Vector3(side * (.19 + .025 * i), .35, -.16)
			crown.rod("6c4248", a, b, .092, .036)
			crown.rod("ffc075", b, b + Vector3(side * .05, .14, -.06), .038, .003)
			crown.blob("ba5459", a + Vector3(side * .06, .04, -.12), Vector3(.1, .09, .08), 6)
		crown.rod("f8db9b", Vector3(side*.12,.77,.79), Vector3(side*.15,.57,.80), .056,.003,6)
	wolf.add_child(_piece(crown))
	return wolf


static func commander() -> Node3D:
	var slotted := AssetSlots.model("boss_commander")
	if slotted:
		return slotted
	var m := Figures.Sculpt.new()
	var iron := "455560"
	var gilt := "c69c65"
	for side: float in [-1.0, 1.0]:
		var shoe := Vector3(side*.29,.15,.16)
		m.blob("343940", shoe, Vector3(.23,.17,.36))
		m.rod(iron, shoe, Vector3(side*.27,1.00,0), .19,.23)
		m.blob(gilt, Vector3(side*.28,.60,.16), Vector3(.17,.20,.12))
		m.blob(iron,Vector3(side*.51,1.61,0),Vector3(.38,.31,.34))
		m.rod("657782",Vector3(side*.54,1.52,.01),Vector3(side*.69,.98,.27),.18,.14)
		m.blob(gilt,Vector3(side*.69,1.01,.24),Vector3(.18,.16,.18))
	m.blob("4e384a",Vector3(0,1.04,-.21),Vector3(.55,.83,.33),7)
	m.blob(iron,Vector3(0,1.37,.01),Vector3(.52,.62,.36))
	m.blob(gilt,Vector3(0,1.51,.32),Vector3(.24,.23,.07),5)
	m.blob("ac93ee",Vector3(0,1.51,.38),Vector3(.10,.18,.049),5)
	m.blob("6f7d85",Vector3(0,1.98,0),Vector3(.35,.40,.30))
	m.rod("282f3a",Vector3(-.24,2.04,.26),Vector3(.24,2.04,.26),.066,.066,6)
	m.rod("ecb9ff",Vector3(-.18,2.05,.312),Vector3(.18,2.05,.312),.025,.025,6)
	for side: float in [-1.0,1.0]:
		var a := Vector3(side*.23,2.19,-.05)
		var b := Vector3(side*.42,2.43,-.16)
		m.rod(gilt,a,b,.082,.052)
		m.rod("f3d391",b,b+Vector3(-side*.03,.24,-.05),.056,.003)
	m.blob("543d60",Vector3(-.72,1.04,.41),Vector3(.39,.55,.10),6)
	m.blob(gilt,Vector3(-.72,1.04,.49),Vector3(.31,.45,.055),6)
	m.blob("827994",Vector3(-.72,1.04,.525),Vector3(.24,.35,.04),6)
	m.rod(gilt,Vector3(.46,1.13,.46),Vector3(.99,1.13,.46),.065,.065)
	m.stroke("b1c8c6",[Vector3(.74,1.07,.43),Vector3(.79,1.67,.55),Vector3(.91,2.20,.69)],
		[Vector2(.13,.055),Vector2(.15,.06),Vector2(.005,.005)],5)
	return _piece(m)


# Act-1 final boss slot is "borg"; the sculpt below is only a fallback.
static func borg_broken() -> Node3D:
	return AssetSlots.model("borg_broken")


static func _sync_fracture(intact: Node3D, fracture: Node3D) -> void:
	fracture.visible = not intact.visible


static func _fit_fractures(model: Node3D) -> void:
	var slot := AssetSlots.slot("borg")
	var broken := AssetSlots.model(str(slot.get("broken_model", "")))
	if not broken:
		return
	var pairs: Dictionary = slot.get("damage_meshes", {})
	for original: String in pairs:
		var intact := model.find_child(original, true, false) as MeshInstance3D
		var fracture := broken.find_child(str(pairs[original]), true, false) as MeshInstance3D
		if intact and fracture:
			# Both GLBs use matching sockets and a shared body. Swap only the struck limb.
			fracture.owner = null
			fracture.reparent(intact.get_parent(), false)
			fracture.hide()
			intact.visibility_changed.connect(_sync_fracture.bind(intact, fracture))
	broken.free()


static func colossus() -> Node3D:
	var slotted := AssetSlots.model("borg")
	if slotted:
		_fit_fractures(slotted)
		return slotted
	var m := Figures.Sculpt.new()
	# Low, barrel-shaped torso, short hooved legs and a broad disk snout.
	for side: float in [-1.0,1.0]:
		for fore: float in [-1.0,1.0]:
			var hip := Vector3(side*.72,1.14,fore*.89)
			var hoof := Vector3(side*.86,.17,fore*1.02)
			m.rod("59453e",hip,hoof,.34,.19,7)
			m.blob("30343a",hoof,Vector3(.27,.18,.34),7)
			m.rod("a05248",hip,hip+Vector3(side*.20,.24,-.15),.16,.004,5)
	m.blob("68514b",Vector3(0,1.22,-.27),Vector3(1.04,.83,1.52),10)
	m.blob("473c3d",Vector3(0,1.37,.76),Vector3(.88,.78,.91),9)
	m.blob("816053",Vector3(0,1.18,1.42),Vector3(.70,.53,.76),9)
	m.blob("b07b67",Vector3(0,1.06,2.05),Vector3(.56,.33,.15),8)
	for side: float in [-1.0,1.0]:
		m.blob("352e30",Vector3(side*.22,1.10,2.18),Vector3(.11,.09,.036),6)
		m.blob("edb86a",Vector3(side*.57,1.57,1.63),Vector3(.105,.08,.06),6)
		m.blob("402b2e",Vector3(side*.59,1.57,1.68),Vector3(.035,.055,.02),5)
		m.stroke("69504a",[Vector3(side*.48,1.82,.78),Vector3(side*.75,2.14,.62),Vector3(side*.91,2.24,.58)],
			[Vector2(.22,.18),Vector2(.15,.13),Vector2(.008,.008)],6)
		m.blob("ba6659",Vector3(side*.73,2.09,.70),Vector3(.12,.13,.04),5)
	# A curled tail is cosmetic and never registered as a target or reward.
	m.stroke("6b4b47",[Vector3(0,1.23,-1.55),Vector3(.13,1.33,-1.89),Vector3(.37,1.48,-1.93),Vector3(.44,1.62,-1.72)],
		[Vector2(.09,.09),Vector2(.08,.08),Vector2(.05,.05),Vector2(.012,.012)],6)
	return _piece(m)


static func attachment(location: String) -> Node3D:
	var m := Figures.Sculpt.new()
	match location:
		"front_head":
			# Both tusks form one destructible target and disappear together.
			for side: float in [-1.0,1.0]:
				m.stroke("ead5a4",[Vector3(side*.47,.86,1.73),Vector3(side*.83,1.01,2.05),Vector3(side*.99,1.43,2.17),Vector3(side*.84,1.87,2.13)],
					[Vector2(.24,.21),Vector2(.20,.18),Vector2(.12,.11),Vector2(.008,.008)],8)
				m.blob("9f3c43",Vector3(side*.84,1.12,2.13),Vector3(.18,.24,.15),6)
				m.rod("ee7760",Vector3(side*.85,1.17,2.19),Vector3(side*.98,1.45,2.23),.10,.004,5)
		"top_back":
			for z: float in [-1.2,-.64,-.08,.48]:
				for side: float in [-1.0,1.0]:
					var a := Vector3(side*.48,1.91-absf(z)*.13,z)
					m.blob("404951",a,Vector3(.51,.27,.43),7)
					m.blob("863f46",a+Vector3(side*.02,.18,0),Vector3(.28,.23,.29),6)
					m.rod("d95a50",a+Vector3(0,.17,0),a+Vector3(side*.14,.67,-.12),.20,.008,5)
					m.blob("f09a69",a+Vector3(-side*.07,.38,.10),Vector3(.07,.10,.06),5)
	return _piece(m)

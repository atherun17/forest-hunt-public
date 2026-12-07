extends SceneTree

const Burst := preload("res://art/combat_library/burst.gd")
const Icon := preload("res://art/combat_library/ledger_icon.gd")
const Motion := preload("res://art/hero_motion.gd")
const Slots := preload("res://art/asset_slots.gd")
var checks := 0
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, context: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(context)

func run() -> void:
	var field := Node3D.new()
	root.add_child(field)
	for id in Burst.CATALOG.data:
		var via := PackedVector3Array([Vector3(1.0, 0.0, -1.0)])
		var fx := Burst.emit(field, id, Vector3.ZERO, Vector3.RIGHT * 2.5, via)
		check(fx != null, "missing " + id)
		if not fx:
			continue
		fx.sample(0.43)
		fx.set_process(false)
		if fx.motion == "dust":
			check(fx.painting == null and fx.marks.is_empty(), "dust has no attack mark " + id)
			check(not fx.dust.is_empty() and not fx.motes.is_empty(), "dust and grit are present " + id)
			if not fx.dust.is_empty():
				var puff: Sprite3D = fx.dust[0]
				var position := puff.position
				var opacity := puff.modulate.a
				check(opacity > 0.0 and puff.material_override.blend_mode == BaseMaterial3D.BLEND_MODE_MIX,
					"alpha-blended dust brush " + id)
				fx.sample(0.80)
				check(puff.position.distance_to(position) > 0.1 and puff.modulate.a < opacity,
					"dust spreads and fades " + id)
			fx.free()
			continue
		if fx.motion == "painted":
			var rush_ring: bool = id in ["rush_start", "rush_ground"]
			var expected_frame := 2 if rush_ring else 1
			check(is_instance_valid(fx.painting) and fx.painting.frame_coords.x == expected_frame
				and fx.painting.modulate.a > 0.0, "painted frames advance " + id)
			check(fx.painting.material_override.blend_mode == BaseMaterial3D.BLEND_MODE_ADD, "additive painting " + id)
			if id in Burst.RUSH_BRUSHES:
				check(not fx.dust.is_empty() and fx.dust[0].modulate.a > 0.0
					and fx.dust[0].material_override.blend_mode == BaseMaterial3D.BLEND_MODE_MIX, "alpha-blended dust brush " + id)
			fx.free()
			continue
		check(fx.motes.size() == Burst.CATALOG.data[id].count, "particle count " + id)
		if not fx.motes.is_empty():
			var mote: Sprite3D = fx.motes[0]
			check(mote.texture.resource_path.begins_with("res://art/combat_library/particles/") and mote.modulate.a > 0, "field particles " + id)
			check(mote.material_override.blend_mode == BaseMaterial3D.BLEND_MODE_ADD, "additive particles " + id)
		if id != "storm_circle":
			var marks: Array[Sprite3D] = fx.marks.duplicate()
			if is_instance_valid(fx.painting):
				marks.append(fx.painting)
			check(not marks.is_empty(), "world art " + id)
			for mark in marks:
				check(mark.visible and mark.frame_coords.x == 1 and mark.modulate.a > 0.0
					and mark.get_aabb().size.length() > 0.25, "visible animated art " + id)
				var blend := BaseMaterial3D.BLEND_MODE_MIX if id == "root" else BaseMaterial3D.BLEND_MODE_ADD
				check(mark.material_override.blend_mode == blend, "blend for animated art " + id)
		if Burst.LINK_ROWS.has(id):
			check(fx.marks.size() == fx.points.size() - 1, "one mark for every link " + id)
			for i in fx.marks.size():
				var midpoint: Vector3 = fx.points[i].lerp(fx.points[i + 1], 0.5) + Vector3.UP * 0.88
				check(fx.marks[i].position.is_equal_approx(midpoint), "link centered between hits " + id)
		fx.free()
	check(field.get_child_count() == 0, "each catalog sample is released before the next")
	for i in Burst.MAX_BURSTS:
		Burst.emit(field, "ember", Vector3.ZERO, Vector3.ONE)
	check(field.get_child_count() == Burst.MAX_BURSTS, "the field can fill the visual slots")
	check(Burst.emit(field, "ember", Vector3.ZERO, Vector3.ONE) == null, "emission cap")
	field.get_child(0).free()
	check(Burst.emit(field, "ember", Vector3.ZERO, Vector3.ONE) != null, "capacity restored")
	var moved := Node3D.new()
	root.add_child(moved)
	var subject := Node3D.new()
	moved.add_child(subject)
	var stun := Burst.emit(moved, "stun", Vector3.ZERO, Vector3.ZERO, PackedVector3Array(), subject, 2.4)
	var root_fx := Burst.emit(moved, "root", Vector3.ZERO, Vector3.ZERO, PackedVector3Array(), subject)
	subject.position = Vector3(6, 2, -1)
	stun.sample(0.4)
	root_fx.sample(0.4)
	check(root_fx.points[-1].is_equal_approx(subject.position), "root follows moving subject")
	var crown: Sprite3D = stun.painting
	check(crown.position.distance_to(subject.position + Vector3.UP * 2.67) < 0.01, "stun above moving subject")
	var frame := crown.frame_coords.x
	stun.sample(0.5)
	check(crown.frame_coords.x > frame, "stun orbit advances")
	subject.free()
	stun.sample(0.6)
	root_fx.sample(0.6)
	check(stun.is_queued_for_deletion() and not stun.visible, "released subject clears stun")
	check(root_fx.is_queued_for_deletion() and not root_fx.visible, "released subject clears root")
	moved.free()
	field.free()
	var icon := Icon.new()
	root.add_child(icon)
	for key in Icon.INDEX.data.rows:
		check(icon.bind(key) and icon.tier in range(5), key)
	check(Icon.INDEX.data.rows.size() == 1027, "ledger coverage")
	check(not icon.bind("unlisted") and not icon.glyph, "invalid key clears old image")
	icon.free()
	var hero := Slots.model("hero")
	root.add_child(hero)
	var motion := Motion.new()
	motion.bind_figure(hero)
	for family in ["staff", "bow", "fist", "sword"]:
		check(motion.equip_weapon(family) and motion.weapon.family == family, family)
		var prop := hero.find_child("Warrior_Sword", true, false) as MeshInstance3D
		check(prop != null and prop.visible == (family == "sword"), "stock sword visibility " + family)
		check(is_instance_valid(motion.weapon.mount) == (family in ["staff","bow"]), "mounted shape " + family)
		var strike: Dictionary = preload("res://data/manual_blade.json").data.strikes[0]
		motion.strike(1, strike)
		var expected := "UAL2/Sword_Regular_A" if family == "sword" else "FormAttack/" + str(family)
		check(motion.player.current_animation == expected, "clip " + family)
		motion.step(0.08, false)
		check(motion.player.current_animation == expected and motion.player.current_animation_position > 0, "advance " + family)
		motion.cancel_strike(false)
	check(not motion.equip_weapon("invalid") and motion.weapon.family == "sword", "invalid weapon")
	hero.free()
	print("MB-A01 checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

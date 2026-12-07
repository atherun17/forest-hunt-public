extends RefCounted

const ATTACKS := preload("res://art/combat_library/weapons/attacks.res")
const SHAPES := {
	"bow": preload("res://art/combat_library/weapons/crossbow_1handed.glb"),
	"staff": preload("res://art/combat_library/weapons/staff.glb"),
}
const Slots := preload("res://art/asset_slots.gd")
var family := "sword"
var figure: Node3D
var mount: BoneAttachment3D

func equip_family(next: String, player: AnimationPlayer) -> bool:
	if not is_instance_valid(figure) or not player or (next not in ["sword", "fist"] and not SHAPES.has(next)):
		return false
	if next == family:
		return true
	var sword := figure.find_child("Warrior_Sword", true, false) as MeshInstance3D
	if sword == null:
		sword = figure.find_child("RuneSword", true, false) as MeshInstance3D
	var rigs := figure.find_children("*", "Skeleton3D", true, false)
	if not sword or rigs.is_empty():
		return false
	var rig := rigs[0] as Skeleton3D
	if rig.find_bone("hand_r") < 0:
		return false
	if is_instance_valid(mount):
		mount.free()
	if SHAPES.has(next):
		mount = BoneAttachment3D.new()
		rig.add_child(mount)
		mount.bone_name = &"hand_r"
		var shape := (SHAPES[next] as PackedScene).instantiate() as Node3D
		mount.add_child(shape)
		# Authoring grip axes differ between the one-handed crossbow and the staff.
		if next == "staff":
			# The staff shaft runs along local Y; align it to the standing grip.
			shape.quaternion = Quaternion(Vector3.UP, Vector3(0.49, -0.85, 0.36).normalized())
			shape.scale = Vector3.ONE * 0.78
		else:
			shape.rotation.y = PI * 0.5
			shape.scale = Vector3.ONE * 0.76
		Slots.tint(shape)
	sword.visible = next == "sword"
	if not player.has_animation_library(&"FormAttack"):
		player.add_animation_library(&"FormAttack", ATTACKS)
	family = next
	return true

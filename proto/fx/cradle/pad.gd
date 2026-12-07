extends "res://fx/cradle/contact.gd"
const Pleat := preload("res://fx/cradle/paint/pleat.png")
@export var pad_skin: Node3D  # Optional visual child; local +Z is its thickness.
var rest := Vector3.ONE
var crease: MeshInstance3D
var lint: MultiMeshInstance3D
var local_hit := Vector3.ZERO

func _exit_tree() -> void:
	if visible and is_instance_valid(pad_skin): pad_skin.scale = rest

func build() -> void:
	lifetime = 0.54
	crease = stamp(Pleat,Vector2(0.78,0.64))
	crease.position.z = 0.016
	lint = flecks(Dust,7)

func start() -> void:
	if is_instance_valid(pad_skin):
		if not visible: rest = pad_skin.scale
		local_hit = pad_skin.to_local(global_position)
	var up := Vector3.UP if absf(contact_normal.y)<.98 else Vector3.BACK
	crease.global_basis = Basis.looking_at(contact_normal,up,true)

func pose(t: float) -> void:
	var pressed := (0.50 + 0.50*smoothstep(0,0.04,t)) * (1.0-smoothstep(0.05,0.27,t))
	crease.scale = Vector3(0.86+0.14*pressed,0.86+0.14*pressed,1)
	tint(crease,Color.WHITE,pressed)
	if is_instance_valid(pad_skin):
		var depth := smoothstep(0,.048,t)*pressed
		pad_skin.scale = rest * Vector3(1+0.035*depth,1+0.035*depth,1-0.36*depth)
		crease.global_position = pad_skin.to_global(local_hit)+contact_normal*.016
	else:
		crease.global_position = global_position+contact_normal*.016
	for i in 7:
		var a := 0.42 + 2.4*i
		var spread := .035 + (.18+.04*(i%4))*(1.0-exp(-8*t))
		var lift := (.38+.10*(i%3))*(1-exp(-3.5*t))
		var p := Vector3(cos(a)*spread,sin(a)*spread*.52+lift,.035+t*(.48+.14*(i%3)))
		var s := .12+.029*(i%3)+t*.34
		place(lint,i,p,Basis.IDENTITY,Vector3(s*1.12,s*.86,1),Color("eddbbf"),.80*(1-smoothstep(.065,.46,t)))

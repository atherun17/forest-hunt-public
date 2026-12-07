extends "res://fx/cradle/contact.gd"
const Ember := preload("res://fx/cradle/paint/splint.png")
var sparks: MultiMeshInstance3D
var silt: MultiMeshInstance3D

func build() -> void:
	lifetime = .56
	sparks = flecks(Ember,7,false,false)
	silt = flecks(Dust,5)

func pose(t: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var view := global_basis.inverse()*cam.global_basis if cam else Basis.IDENTITY
	for i in 7:
		var speed := Vector3(-.30+sin(i*2.4)*1.4,.72+(i%3)*1.35,1.8+i*.38)
		var p := speed*t+Vector3.DOWN*(5.4*t*t)
		var d := speed+Vector3.DOWN*10.8*t
		var roll := atan2(d.dot(view.y),d.dot(view.x))
		var axes := view*Basis(Vector3.BACK,roll)
		var len_m := (.52+.13*(i%4))*(1-.55*smoothstep(.09,.27,t))
		place(sparks,i,p,axes,Vector3(len_m,.18,1),Color.WHITE,1-smoothstep(.06,.22+i*.008,t))
	for i in 5:
		var p := Vector3(sin(i*2.4)*t*.69,maxf(ground+.04,.05-t*t*2.7),t*(.30+i*.16))
		var s := .16+.028*i+t*.34
		place(silt,i,p,Basis.IDENTITY,Vector3(s*1.23,s*.68,1),Color("d0c2a8"),.84*(1-smoothstep(.08,.48,t)))

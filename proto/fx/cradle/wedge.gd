extends "res://fx/cradle/contact.gd"
const Stroke := preload("res://prologue/cradle_strokes.gd")
const Mineral := preload("res://assets/terrain/brent_paint/ward_crystal.webp")
const Cleave := preload("res://fx/cradle/paint/cleave.png")
const COUNT := 8
var pieces: MultiMeshInstance3D
var flash: MeshInstance3D

func build() -> void:
	lifetime = 1.53
	var paint := StandardMaterial3D.new()
	paint.albedo_texture = Mineral
	paint.albedo_color = Color("e8edda")
	paint.vertex_color_use_as_albedo = true
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	paint.roughness = .39
	paint.emission_enabled = true
	paint.emission = Color("bbcbc5")
	paint.emission_energy_multiplier = .48
	pieces = batch(Stroke.splinter(1),paint,COUNT)
	flash = stamp(Cleave,Vector2(2.34,1.68),true)
	flash.position.z = .09

func pose(t: float) -> void:
	tint(flash,Color.WHITE,1-smoothstep(.033,.117,t))
	for i in COUNT:
		var a := i*2.4+.38
		var fall := maxf(0.0,-ground-.07)
		var rise := 1.2+.43*(i%4)
		var land := (rise+sqrt(rise*rise+2*11.8*fall))/11.8
		var fly := minf(land,t)
		var side := Vector3(cos(a),0,sin(a)*.83+.35)*(1.45+.37*(i%3))
		var p := side*(fly+minf(.14,maxf(0,t-land))*.28)
		p.y = rise*fly-5.9*fly*fly
		var settle := smoothstep(land,land+.115,t)
		var spin := Basis(Vector3.UP,a+fly*4.0)*Basis(Vector3.RIGHT,lerpf(.35+fly*(5+i%3),1.49,settle))
		var s := (.50+.145*(i%4))*(1-smoothstep(1.15+i*.021,1.50,t))
		place(pieces,i,p,spin,Vector3(s*.90,s*1.65,s*.86),Color.WHITE,1)

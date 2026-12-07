extends "res://fx/cradle/contact.gd"
const Wind := preload("res://fx/cradle/paint/wind.png")
var ribbon: MeshInstance3D
var grit: MultiMeshInstance3D
const RADIUS := 2.45

func build() -> void:
	lifetime = .57
	# The end of the sleeve starts at the origin and travels along local +Z.
	var strip := SurfaceTool.new()
	strip.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in 37:
		var u := i/36.0
		var a := lerpf(-.71,.65,u)
		for edge: float in [0.0,1.0]:
			var r := RADIUS + (edge-.5)*.51
			strip.set_uv(Vector2(u,edge))
			strip.add_vertex(Vector3((cos(a)*r-RADIUS), (edge-.5)*.32+sin(u*PI)*.11, sin(a)*r))
	ribbon = MeshInstance3D.new()
	ribbon.mesh = strip.commit()
	ribbon.material_override = Painted.material_for(Wind,false,false,false).duplicate()
	ribbon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ribbon)
	grit = flecks(Dust,9)

func pose(t: float) -> void:
	var advance := lerpf(-.42,.55,smoothstep(0,.34,t))
	ribbon.rotation.y = -advance
	ribbon.position = Vector3(RADIUS*(cos(advance)-1),0,RADIUS*sin(advance))
	tint(ribbon, Color("e7ede5"),(0.48+.52*smoothstep(0,.075,t))*(1-smoothstep(.17,.42,t)))
	for i in 9:
		var delay := i*.018
		var v := maxf(0,t-delay)
		var a := -.73 + i*.15 + v*.43
		var r := RADIUS + sin(i*2.4)*.13 + v*.33
		var p := Vector3(cos(a)*r-RADIUS,ground+.08+sin(minf(1,v/.48)*PI)*.14,sin(a)*r)
		var s := .18+.045*(i%4)+v*.42
		place(grit,i,p,Basis.IDENTITY,Vector3(s*1.35,s*.69,1),Color("cdc3a6"),float(t>=delay)*.8*(1-smoothstep(.12,.39,v)))

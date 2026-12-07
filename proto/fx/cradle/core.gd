extends "res://fx/cradle/contact.gd"
const Stroke := preload("res://prologue/cradle_strokes.gd")
const HOLD := 0.083
var channels: Array[MeshInstance3D] = []

func build() -> void:
	lifetime = .58
	# Three veins wrap the socket lip, then run out into its separate floor joints.
	for i in 3:
		var pts := PackedVector3Array()
		var a := -.9 + i*.86
		for j in 7:
			var u := j/6.0
			var r := .08+.45*u
			var angle := a+.40*sin(u*PI)-.30*u
			pts.append(Vector3(cos(angle)*r,-.30*u,sin(angle)*r))
		var lip := pts[-1]
		pts.append(lip+Vector3(.09,-.10,.09))
		pts.append(lip+Vector3(.25,-.15,.13))
		pts.append(lip+Vector3(.33,-.16,.24))
		var line := Stroke.vein(self,pts,.135 if i==1 else .095,Color("288480"),Color("dbffed"))
		channels.append(line)

func start() -> void:
	# The last joint lies on the host floor whatever the socket height.
	for line in channels:
		line.scale.y = maxf(.01,-ground-.016)/.46

func pose(t: float) -> void:
	var drain := smoothstep(HOLD,.54,t)
	for i in channels.size():
		var mat := channels[i].material_override as ShaderMaterial
		mat.set_shader_parameter(&"gain",1.45)
		mat.set_shader_parameter(&"current",1.0-drain)
		mat.set_shader_parameter(&"tip",1.12-drain*1.30)
		mat.set_shader_parameter(&"width",(.20 if i==1 else .145)*(1-.55*drain))

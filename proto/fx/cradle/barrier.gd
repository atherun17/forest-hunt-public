extends "res://fx/cradle/contact.gd"
const Fault := preload("res://fx/cradle/paint/fault.png")
const SplitPaint := preload("res://fx/cradle/fault.gdshader")
## Set this to the moving face to keep the decal on it. Call lower() when the
## host starts to lower the wall. An unbound scene plays both beats on its own.
@export var wall_face: Node3D
var attached_at := Vector3.ZERO
var descent := .54
var travel := .55
var split: MeshInstance3D
var powder: MultiMeshInstance3D

func build() -> void:
	split = stamp(Fault,Vector2(2.95,1.96))
	var paint := ShaderMaterial.new()
	paint.shader = SplitPaint
	paint.set_shader_parameter(&"painted",Fault)
	split.material_override = paint
	powder = flecks(Dust,14)

func start() -> void:
	descent = INF if is_instance_valid(wall_face) else .54
	if is_instance_valid(wall_face): attached_at = wall_face.to_local(global_position)
	travel = .55
	lifetime = descent+travel+.64

func lower(seconds := .55) -> void:
	descent = age
	travel = maxf(.01,seconds)
	lifetime = descent+travel+.64

func pose(t: float) -> void:
	var spread := .12 + .16*smoothstep(0,.07,t) + .18*smoothstep(.09,.17,t) + .32*smoothstep(.20,.31,t)
	(split.material_override as ShaderMaterial).set_shader_parameter(&"reach",spread)
	var down := clampf((t-descent)/travel,0,1)
	var at := to_local(wall_face.to_global(attached_at)) if is_instance_valid(wall_face) else Vector3.DOWN*absf(ground-1.1)*down
	split.position = at+Vector3(.12,-.09,.021)
	split.visible = down < 1
	var since := t-(descent+travel-.11)
	powder.visible = since >= 0
	if not powder.visible: return
	for i in 14:
		var a := i*TAU/14.0
		var v := maxf(0,since-.014*(i%4))
		var r := .22+sqrt(v)*.94
		var p := Vector3(cos(a)*r*1.94,ground+.095+.17*sin(PI*minf(1,v/.60)),sin(a)*r*.80)
		var s := .27+.07*(i%3)+sqrt(v)*.45
		place(powder,i,p,Basis.IDENTITY,Vector3(s*1.37,s*.67,1),Color("ddd1b2"),.86*(1-smoothstep(.18,.66,v)))

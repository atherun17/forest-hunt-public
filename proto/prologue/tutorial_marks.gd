extends MeshInstance3D
## The lesson boundary is drawn in the same local space as the machine's hit tests.
## No collision or combat state is changed by this mesh.
var surface := ImmediateMesh.new()
var paint := StandardMaterial3D.new()
var phase := 0.0


func _ready() -> void:
	mesh = surface
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.vertex_color_use_as_albedo = true
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hide()


func _vertex(at: Vector3, color: Color) -> void:
	surface.surface_set_color(color)
	surface.surface_add_vertex(Vector3(at.x,.045,at.z))


func _quad(a: Vector3,b: Vector3,c: Vector3,d: Vector3,color: Color) -> void:
	for v: Vector3 in [a,b,c,a,c,d]:
		_vertex(v,color)


func _band(radius: float, width: float, color: Color) -> void:
	for i in 64:
		var a := Vector3(sin(TAU*i/64.0),0,cos(TAU*i/64.0))
		var b := Vector3(sin(TAU*(i+1)/64.0),0,cos(TAU*(i+1)/64.0))
		_quad(a*(radius-width),a*radius,b*radius,b*(radius-width),color)


func _lane(a: Vector3,b: Vector3,reach: float,color: Color,edge: Color) -> void:
	var side := (b-a).cross(Vector3.UP).normalized()
	_quad(a-side*reach,b-side*reach,b+side*reach,a+side*reach,color)
	for sign: float in [-1.0,1.0]:
		_quad(a+side*reach*sign,b+side*reach*sign,b+side*(reach-.075)*sign,a+side*(reach-.075)*sign,edge)
	for end: Vector3 in [a,b]:
		var dir := (a-b).normalized() if end==a else (b-a).normalized()
		_quad(end-side*reach,end+side*reach,end+side*reach+dir*.075,end-side*reach+dir*.075,edge)


func update_trial(trial: Node3D, active: bool, delta: float) -> void:
	phase += delta
	surface.clear_surfaces()
	hide()
	if not active: return
	var beat: int = trial.beat
	var states = trial.Beat
	if beat not in [states.READY,states.RUSH,states.SET_ARM,states.WIND,states.SWEEP]: return
	var pulse := .76+.18*sin(phase*TAU*1.2)
	var danger: bool = beat!=states.SET_ARM
	var edge := Color(1.0,.26,.15,pulse) if danger else Color(1.0,.82,.45,pulse)
	var fill := Color(.75,.10,.05,.22) if danger else Color(.62,.44,.14,.13)
	surface.surface_begin(Mesh.PRIMITIVE_TRIANGLES,paint)
	if beat in [states.READY,states.RUSH]:
		_lane(trial.start,trial.end,.74,fill,edge)
	else:
		var radius: float = trial.ARM_TRIGGER
		_band(radius,radius,fill)
		_band(radius,.09,edge)
	surface.surface_end()
	show()

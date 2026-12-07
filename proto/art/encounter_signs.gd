extends RefCounted

# Ground warnings use the same local +Z axis and dimensions as their hit tests.
const Figures := preload("res://actors.gd")
const Creatures := preload("res://enemy_art.gd")
const WARN := Color("#ff997c")
const THORN := Color("#eaa06f")
const MOON := Color("#f4cf96")
const RUNE := Color("#f18470")


class Diagram:
	static var paint: StandardMaterial3D
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()

	func tri(a: Vector2, b: Vector2, c: Vector2, color: Color) -> void:
		for p: Vector2 in [a,b,c]:
			vertices.append(Vector3(p.x,0,p.y))
			colors.append(color)

	func line(a: Vector2, b: Vector2, width: float, color: Color) -> void:
		var n := (b-a).orthogonal().normalized()*width*.5
		tri(a+n,b+n,b-n,color)
		tri(a+n,b-n,a-n,color)

	func mesh_node() -> MeshInstance3D:
		var mesh_arrays := []
		mesh_arrays.resize(Mesh.ARRAY_MAX)
		mesh_arrays[Mesh.ARRAY_VERTEX] = vertices
		mesh_arrays[Mesh.ARRAY_COLOR] = colors
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,mesh_arrays)
		if not paint:
			paint = StandardMaterial3D.new()
			paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			paint.cull_mode = BaseMaterial3D.CULL_DISABLED
			paint.vertex_color_use_as_albedo = true
			paint.render_priority = 2
		mesh.surface_set_material(0,paint)
		var node := MeshInstance3D.new()
		node.mesh = mesh
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		return node


static func circle(radius: float, color: Color, live := false) -> MeshInstance3D:
	var d := Diagram.new()
	for i in 40:
		var u := Vector2.from_angle(TAU * i/40.0)
		var v := Vector2.from_angle(TAU * (i+1)/40.0)
		d.tri(Vector2.ZERO,u*radius,v*radius,Color(color,.28 if live else .105))
		d.line(u*radius,v*radius,.10 if live else .07,Color(color,.94))
		if i%5 < 3:
			d.line(u*radius*.85,v*radius*.85,.038,Color(color,.77))
		if i%10 == 0:
			d.line(u*.68*radius,u*.92*radius,.05,Color(color,.92))
	for i in 4:
		var u := Vector2.from_angle(PI*.5*i)
		var v := Vector2.from_angle(PI*.5*(i+1))
		d.line(u*radius*.23,v*radius*.23,.075,Color(color,.90))
	if live and color == THORN:
		var bramble := Figures.Sculpt.new()
		for i in 9:
			var u := Vector2.from_angle(TAU*i/9.0)
			var root := Vector3(u.x*radius*.79,.015,u.y*radius*.79)
			var elbow := root+Vector3(-u.x*.19,.29+(i%3)*.092,-u.y*.19)
			var tip := elbow+Vector3(-u.y*.12,.22,u.x*.12)
			bramble.rod("65434b",root,elbow,.18,.11,5)
			bramble.rod("e16c52",elbow,tip,.12,.006,5)
		var ground := d.mesh_node()
		ground.add_child(Creatures._piece(Creatures._bake(bramble)))
		return ground
	return d.mesh_node()


static func lane(length: float, half_width: float) -> MeshInstance3D:
	var d := Diagram.new()
	var a := Vector2(-half_width,0)
	var b := Vector2(half_width,0)
	var c := Vector2(half_width,length)
	var e := Vector2(-half_width,length)
	d.tri(a,b,c,Color(WARN,.17))
	d.tri(a,c,e,Color(WARN,.17))
	d.line(a,e,.075,WARN)
	d.line(b,c,.075,WARN)
	for i in range(1,ceili(length/1.7)):
		var tip := Vector2(0,i*1.7)
		for side: float in [-1.0,1.0]:
			d.line(tip + Vector2(side*half_width*.56,-.50),tip,.075,Color(WARN,.84))
	return d.mesh_node()


static func fan(radius: float, half_angle: float, crest := false) -> MeshInstance3D:
	var d := Diagram.new()
	var segments := 24
	var first := Vector2(sin(-half_angle),cos(-half_angle))
	var last := Vector2(sin(half_angle),cos(half_angle))
	for i in segments:
		var a := lerpf(-half_angle,half_angle,float(i)/segments)
		var b := lerpf(-half_angle,half_angle,float(i+1)/segments)
		var u := Vector2(sin(a),cos(a))
		var v := Vector2(sin(b),cos(b))
		if crest:
			var inner := maxf(.05,radius-.32)
			d.tri(u*inner,u*radius,v*radius,Color(MOON,.79))
			d.tri(u*inner,v*radius,v*inner,Color(MOON,.79))
		else:
			d.tri(Vector2.ZERO,u*radius,v*radius,Color(MOON,.11))
			d.line(u*radius*.54,v*radius*.54,.050,Color(MOON,.56))
		d.line(u*radius,v*radius,.075,MOON)
	if not crest:
		d.line(Vector2.ZERO,first*radius,.08,MOON)
		d.line(Vector2.ZERO,last*radius,.08,MOON)
	return d.mesh_node()


# A thin faint ring: the named boss's ground, where it wakes.
static func ring(radius: float, width: float, color: Color) -> MeshInstance3D:
	var d := Diagram.new()
	for i in 56:
		var u := Vector2.from_angle(TAU * i/56.0)
		var v := Vector2.from_angle(TAU * (i+1)/56.0)
		d.tri(u*(radius-width),u*radius,v*radius,Color(color,.30))
		d.tri(u*(radius-width),v*radius,v*(radius-width),Color(color,.30))
		if i%4 == 0:
			d.line(u*(radius-width*2.2),u*(radius-width*4.4),.06,Color(color,.22))
	return d.mesh_node()


# Timing fills: scaled from 0 to 1 over the warning (lane along +Z, disc in XZ),
# so the floor shows when the hit lands, not only where.
static func fill_lane(length: float, half_width: float) -> MeshInstance3D:
	var d := Diagram.new()
	var inner := half_width-.06
	d.tri(Vector2(-inner,0),Vector2(inner,0),Vector2(inner,length),Color(WARN,.30))
	d.tri(Vector2(-inner,0),Vector2(inner,length),Vector2(-inner,length),Color(WARN,.30))
	d.line(Vector2(-inner,length),Vector2(inner,length),.12,Color(WARN,.95))
	return d.mesh_node()


static func fill_disc(radius: float) -> MeshInstance3D:
	var d := Diagram.new()
	for i in 40:
		var u := Vector2.from_angle(TAU * i/40.0)
		var v := Vector2.from_angle(TAU * (i+1)/40.0)
		d.tri(Vector2.ZERO,u*radius,v*radius,Color(WARN,.24))
		d.line(u*radius,v*radius,.12,Color(WARN,.95))
	return d.mesh_node()

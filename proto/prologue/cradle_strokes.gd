extends RefCounted

const FILAMENT := preload("res://prologue/cradle_filament.gdshader")
const Painted := preload("res://art/combat_library/painted_vfx.gd")
const LIGHT := preload("res://art/combat_library/particles/light_01.png")
const SPARK := preload("res://art/combat_library/particles/spark_03.png")
const EMBER := preload("res://art/combat_library/particles/spark_04.png")
const STAR := preload("res://art/combat_library/particles/star_04.png")
const RIM := preload("res://art/combat_library/particles/magic_03.png")

static func brush(parent: Node3D, texture: Texture2D, color: Color) -> Sprite3D:
	var sprite := Sprite3D.new()
	sprite.texture = texture
	sprite.pixel_size = 1.0 / texture.get_width()
	sprite.material_override = Painted.material_for(texture, false, false, true)
	sprite.modulate = color
	sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(sprite)
	return sprite

static func course(points: PackedVector3Array) -> Curve3D:
	var curve := Curve3D.new()
	curve.bake_interval = 0.07
	for i in points.size():
		var a := points[maxi(i-1,0)]
		var b := points[mini(i+1,points.size()-1)]
		var tangent := a.direction_to(b)
		curve.add_point(points[i], -tangent * points[i].distance_to(a) * 0.22, tangent * points[i].distance_to(b) * 0.22)
	return curve

# Points are in the parent's space. UV distance, rather than vertex index,
# keeps the withdrawing tail moving at one speed across short floor joints.
static func vein(parent: Node3D, points: PackedVector3Array, width: float, ink: Color, pearl: Color, shader: Shader = FILAMENT) -> MeshInstance3D:
	var length_m := 0.0
	for i in range(1, points.size()):
		length_m += points[i].distance_to(points[i - 1])
	var strip := SurfaceTool.new()
	strip.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var distance_m := 0.0
	for i in points.size():
		if i > 0:
			distance_m += points[i].distance_to(points[i - 1])
		var tangent := (points[mini(i + 1, points.size() - 1)] - points[maxi(i - 1, 0)]).normalized()
		for v in [0.0, 1.0]:
			strip.set_normal(tangent)
			strip.set_uv(Vector2(distance_m / maxf(0.001, length_m), v))
			strip.add_vertex(points[i])
	var line := MeshInstance3D.new()
	line.mesh = strip.commit()
	var paint := ShaderMaterial.new()
	paint.shader = shader
	paint.set_shader_parameter(&"length_m", length_m)
	paint.set_shader_parameter(&"grain", SPARK)
	paint.set_shader_parameter(&"bloom", LIGHT)
	paint.set_shader_parameter(&"width", width)
	paint.set_shader_parameter(&"ink", ink)
	paint.set_shader_parameter(&"pearl", pearl)
	line.material_override = paint
	line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	line.extra_cull_margin = width + 0.1
	parent.add_child(line)
	return line


# Two matching faces on an oblique cleavage plane; each half keeps its own
# milky outside and a brighter, freshly exposed face when they part.
static func splinter(half: int) -> ArrayMesh:
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rim := PackedVector3Array()
	for i in 6:
		var a := TAU * i / 6.0
		var x := cos(a) * 0.145
		rim.append(Vector3(x, x * 0.68 + sin(a) * 0.024, sin(a) * 0.12))
	var shoulder := Vector3(-0.035, half * 0.15, 0.012)
	var point := Vector3(-0.046 * half, half * 0.31, 0.019)
	for i in 6:
		var j := (i + 1) % 6
		var a := rim[i]
		var b := rim[j]
		var c := b * 0.82 + shoulder
		var d := a * 0.82 + shoulder
		var shade := Color("afc8c8").lerp(Color("f6efd8"), (i % 4) / 3.0)
		for face: Array in [[a,b,c], [a,c,d], [d,c,point], [Vector3.ZERO,b,a]]:
			s.set_color((Color("eafff9") if face[0] == Vector3.ZERO else shade).srgb_to_linear())
			for vertex: Vector3 in face:
				s.set_uv(Vector2(0.51 + vertex.x*2.7 + vertex.z*0.41, 0.5 - vertex.y*1.45))
				s.add_vertex(vertex)
	s.generate_normals()
	return s.commit()

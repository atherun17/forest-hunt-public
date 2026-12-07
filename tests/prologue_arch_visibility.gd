extends SceneTree

const Visibility := preload("res://prologue/arch_visibility.gd")

var failed := false


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	failed = failed or not ok


func block(parent: Node3D, at: Vector3, paint: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = Vector3(.6, .6, .6)
	part.mesh = shape
	part.position = at
	part.material_override = paint
	parent.add_child(part)
	return part


func run() -> void:
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 12
	camera.position = Vector3(0, 1, 10)
	camera.look_at(Vector3(0, 1, 0))
	var hero := Node3D.new()
	root.add_child(hero)
	var lina := Node3D.new()
	root.add_child(lina)
	lina.hide()
	var stone := StandardMaterial3D.new()
	var shader := Shader.new()
	shader.code = "shader_type spatial;\nvoid fragment() { ALBEDO = vec3(1.0); }"
	var trim := ShaderMaterial.new()
	trim.shader = shader
	var arch := Node3D.new()
	root.add_child(arch)
	var blocking := block(arch, Vector3(0, 1, 4), stone)
	var foot := block(arch, Vector3(3, .3, 4), stone)
	var band := block(arch, Vector3(3, 2, 4), trim)
	var other := Node3D.new()
	root.add_child(other)
	var distant := block(other, Vector3(-4, 1, 4), stone)
	var visibility := Visibility.new()
	visibility.add_frame(arch)
	visibility.add_frame(other)
	visibility.update(camera, hero, lina, .1)
	check(is_equal_approx((blocking.material_override as BaseMaterial3D).albedo_color.a, Visibility.FADED), "blocked stone fades")
	check(is_equal_approx((foot.material_override as BaseMaterial3D).albedo_color.a, Visibility.FADED), "unblocked foot fades with its arch")
	check(is_equal_approx((band.material_override as ShaderMaterial).get_shader_parameter("cutaway_opacity"), Visibility.FADED), "bronze shader fades with its arch")
	check(distant.material_override == stone and stone.albedo_color.a == 1.0, "independent arch and original material unchanged")
	hero.position.x = -2.0
	visibility.update(camera, hero, lina, .05)
	check(is_equal_approx((blocking.material_override as BaseMaterial3D).albedo_color.a, (foot.material_override as BaseMaterial3D).albedo_color.a), "stones recover together")
	visibility.update(camera, hero, lina, 1.0)
	check(blocking.material_override == stone and foot.material_override == stone and band.material_override == trim, "all original materials restored")
	# A ray through the empty opening does not fade the group.
	hero.position.x = 1.5
	visibility.update(camera, hero, lina, .1)
	check(blocking.material_override == stone, "empty opening remains opaque")
	lina.position.x = -4.0
	lina.show()
	visibility.update(camera, hero, lina, .1)
	check(is_equal_approx((distant.material_override as BaseMaterial3D).albedo_color.a, Visibility.FADED) and blocking.material_override == stone, "visible companion independently fades its blocker")
	arch.free()
	other.free()
	hero.free()
	lina.free()
	camera.free()
	quit(1 if failed else 0)

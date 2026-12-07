extends RefCounted
## Depth-tested sword strokes. The bright edge narrows to a point at both ends.

const ContactVfx := preload("res://art/combat_library/contact_vfx.gd")
static var arc_mesh: ArrayMesh
const RIBS := [0.0, 0.19, 0.36, 0.66, 1.0]
const PIGMENTS := [Color("#eac17c00"), Color("#f4ca76c7"), Color("#fff7d1ff"),
	Color("#d89642a8"), Color("#99552200")]


static func arc() -> MeshInstance3D:
	if arc_mesh == null:
		arc_mesh = _build_arc()
	var streak := MeshInstance3D.new()
	streak.mesh = arc_mesh
	streak.material_override = arc_mesh.surface_get_material(0).duplicate()
	streak.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return streak


static func swipe(parent: Node3D, origin: Vector2, direction: Vector2) -> void:
	var streak := arc()
	parent.add_child(streak)
	var forward := Vector3(direction.x, 0.0, direction.y)
	streak.global_position = Vector3(origin.x, 0.87, origin.y) + forward * 0.74
	var yaw := atan2(direction.x, direction.y)
	streak.rotation = Vector3(0.15, yaw - 0.28, -0.09)
	streak.scale = Vector3(2.25, 1.0, 1.88)
	var sweep := streak.create_tween().set_parallel()
	sweep.tween_property(streak, "rotation:y", yaw + 0.24, 0.135).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	sweep.tween_property(streak.material_override, "albedo_color:a", 0.0, 0.135).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	sweep.chain().tween_callback(streak.queue_free)


static func impact(parent: Node3D, target: Vector3, direction: Vector2, wide: bool) -> void:
	var camera := parent.get_viewport().get_camera_3d()
	if camera == null:
		return
	var view := camera.global_basis.orthonormalized()
	var angle := -0.34 if view.x.dot(Vector3(direction.x, 0, direction.y)) >= 0.0 else 0.34
	var contact := target + Vector3.UP * 0.78 + view.z * 0.69
	var streak := arc()
	parent.add_child(streak)
	streak.global_position = contact
	if wide:
		var paint := streak.material_override as StandardMaterial3D
		paint.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		paint.albedo_color = Color(1.0, 0.78, 0.49, 0.94)
	streak.global_basis = view * Basis(Vector3.BACK, angle) * Basis(Vector3.RIGHT, -0.91)
	streak.scale = Vector3(1.91, 1.18, 1.54) if wide else Vector3(1.07, 0.76, 0.72)
	var sweep := streak.create_tween().set_parallel()
	sweep.tween_property(streak, "scale:x", streak.scale.x * 1.12, 0.13)
	sweep.tween_property(streak.material_override, "albedo_color:a", 0.0, 0.13).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	sweep.chain().tween_callback(streak.queue_free)
	ContactVfx.sparks(parent, contact, view, angle, wide)


static func guard(parent: Node3D, origin: Vector2, direction: Vector2) -> void:
	var streak := arc()
	parent.add_child(streak)
	streak.global_position = Vector3(origin.x, 0.11, origin.y) + Vector3(direction.x, 0.0, direction.y) * 0.25
	streak.rotation.y = atan2(direction.x, direction.y)
	streak.scale = Vector3(1.75, 0.55, 1.20)
	streak.material_override.albedo_color = Color("#c4b582a3")
	var sweep := streak.create_tween()
	sweep.tween_property(streak.material_override, "albedo_color:a", 0.0, 0.22).set_trans(Tween.TRANS_QUAD)
	sweep.tween_callback(streak.queue_free)


static func _build_arc() -> ArrayMesh:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var brush := SurfaceTool.new()
	brush.begin(Mesh.PRIMITIVE_TRIANGLES)
	brush.set_material(material)
	const SEGMENTS := 32
	for segment in SEGMENTS:
		var left := float(segment) / SEGMENTS
		var right := float(segment + 1) / SEGMENTS
		for rib in RIBS.size() - 1:
			_vertex(brush, left, rib)
			_vertex(brush, right, rib)
			_vertex(brush, left, rib + 1)
			_vertex(brush, left, rib + 1)
			_vertex(brush, right, rib)
			_vertex(brush, right, rib + 1)
	return brush.commit()


static func _vertex(brush: SurfaceTool, u: float, rib: int) -> void:
	var t := lerpf(-1.0, 1.0, u)
	var taper := maxf(0.0, 1.0 - t * t)
	var grain := 1.0 + 0.10 * sin(u * 97.0 + rib * 2.0)
	var pigment: Color = PIGMENTS[rib]
	pigment.a *= smoothstep(0.0, 0.22, taper) * grain
	brush.set_color(pigment)
	brush.add_vertex(Vector3(t * 0.56, t * 0.09,
		0.04 + 0.43 * taper - float(RIBS[rib]) * 0.38 * taper * grain))

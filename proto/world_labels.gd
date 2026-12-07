extends RefCounted

const GROUP := &"field_world_labels"
const ORIGINAL_LAYERS := &"field_world_label_layers"


static func track(label: Label3D) -> void:
	label.add_to_group(GROUP)
	label.set_meta(ORIGINAL_LAYERS, label.layers)


# All registered labels and their optional backing face the field camera.
static func screen_rect(label: Label3D, camera: Camera3D) -> Rect2:
	if camera.is_position_behind(label.global_position):
		return Rect2()
	var font := label.font if label.font != null else ThemeDB.fallback_font
	var extent := font.get_multiline_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.font_size)
	extent = (extent + Vector2.ONE * (2.0 * label.outline_size)) * label.pixel_size
	var backing := label.get_node_or_null("Backing") as Sprite3D
	if backing != null:
		extent = extent.max(Vector2(backing.scale.x, backing.scale.y))
	var basis := camera.global_transform.basis
	var center := camera.unproject_position(label.global_position)
	var corner := camera.unproject_position(label.global_position + (basis.x * extent.x + basis.y * extent.y) * 0.5)
	var half := (corner - center).abs()
	return Rect2(center - half, half * 2.0)


static func clear(rect: Rect2, plates: Array[Rect2]) -> bool:
	for plate in plates:
		if rect.intersects(plate.grow(2.0)):
			return false
	return true


static func place(hud: Control, camera: Camera3D, plates: Array[Rect2]) -> void:
	var canvas := hud.get_global_transform_with_canvas()
	var inverse := canvas.affine_inverse()
	for label: Label3D in hud.get_tree().get_nodes_in_group(GROUP):
		if not label.is_visible_in_tree():
			continue
		var bounds := inverse * screen_rect(label, camera)
		var layers: int = label.get_meta(ORIGINAL_LAYERS)
		if not clear(bounds, plates):
			layers = 0
		if label.layers != layers:
			label.layers = layers
			var backing := label.get_node_or_null("Backing") as Sprite3D
			if backing != null:
				backing.layers = layers

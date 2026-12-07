extends RefCounted
## Four-frame rows of original painted art, with transparent gutters between frames.

const BLADE := preload("res://art/combat_library/painted_blade.png")
const SPELLS := preload("res://art/combat_library/painted_spells.png")
const MAGIC := preload("res://art/combat_library/painted_magic.png")
const GROUND := preload("res://art/combat_library/painted_ground.png")
const ACTION := preload("res://art/combat_library/painted_action.png")
const DELIVERY := preload("res://art/combat_library/painted_delivery.png")
const LINKS := preload("res://art/combat_library/painted_links.png")
const PROJECTILES := preload("res://art/combat_library/painted_projectiles.png")
const CONDITIONS := preload("res://art/combat_library/painted_conditions.png")
const ZONES := preload("res://art/combat_library/painted_zones.png")
const MANIFEST := preload("res://art/combat_library/painted_manifest.png")
const SUPPORT := preload("res://art/combat_library/painted_support.png")
const CELL_COUNT := 4
static var materials: Dictionary = {}


static func sprite(sheet: Texture2D, ground := false, billboard := true, additive := true) -> Sprite3D:
	var mark := Sprite3D.new()
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mark.hframes = CELL_COUNT
	mark.vframes = CELL_COUNT
	mark.texture = sheet
	mark.pixel_size = float(CELL_COUNT) / sheet.get_width()
	if ground:
		mark.axis = Vector3.AXIS_Y
	mark.material_override = material_for(sheet, ground, billboard, additive)
	return mark


static func material_for(sheet: Texture2D, ground := false, billboard := true, additive := true) -> StandardMaterial3D:
	var key := [sheet, ground, billboard, additive]
	if not materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_texture = sheet
		material.vertex_color_use_as_albedo = true
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
		material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED if billboard and not ground else BaseMaterial3D.BILLBOARD_DISABLED
		material.billboard_keep_scale = true
		material.render_priority = -3 if ground else 0
		materials[key] = material
	return materials[key]


static func sample(mark: Sprite3D, row: int, phase: float, opacity: float) -> void:
	mark.frame_coords = Vector2i(clampi(int(phase * CELL_COUNT), 0, CELL_COUNT - 1), row)
	mark.modulate.a = clampf(opacity, 0.0, 1.0)


static func camera_vector(view: Basis, direction: Vector3) -> Vector2:
	return Vector2(direction.dot(view.x), direction.dot(view.y))

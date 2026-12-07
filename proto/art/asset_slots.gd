extends RefCounted

# Model slots for combat figures (data/asset_slots.json).
# model(id) returns an instanced .glb/.tscn with the toon look applied, or null
# when the slot file is missing, so callers keep their procedural figure.

const ToonKit := preload("res://art/toon_kit.gd")
const PaletteMesh := preload("res://art/palette_mesh.gd")
const TABLE_PATH := "res://data/asset_slots.json"

static var _table: Dictionary
static var _scenes := {}
static var procedural_models := "--procedural-models" in OS.get_cmdline_user_args()


static func slot(id: String) -> Dictionary:
	if _table == null or _table.is_empty():
		var data = JSON.parse_string(FileAccess.get_file_as_string(TABLE_PATH))
		_table = data if data is Dictionary else {"_doc": ""}
	var row = _table.get(id, {})
	return row if row is Dictionary else {}


static func collision_radius(id: String, fallback: float) -> float:
	return float(slot(id).get("collision_radius_m", fallback))


static func model_path(id: String) -> String:
	var row := slot(id)
	if row.get("original_procedural" if procedural_models else "procedural", false):
		return ""
	var original := str(row.get("path", ""))
	return original if procedural_models else str(row.get("cc0_path", original))


static func model(id: String) -> Node3D:
	var path := model_path(id)
	if not _scenes.has(path):
		var scene: PackedScene = null
		if not path.is_empty() and ResourceLoader.exists(path, "PackedScene"):
			scene = load(path) as PackedScene
		_scenes[path] = scene
	var packed: PackedScene = _scenes[path]
	if packed == null:
		return null
	var instance := packed.instantiate()
	if not instance is Node3D:
		instance.free()
		push_warning("Asset slot %s is not a 3D scene" % id)
		return null
	var row := slot(id)
	var root := instance as Node3D
	if not procedural_models and (row.has("offset") or row.has("yaw_deg")):
		root = Node3D.new()
		root.add_child(instance)
		var offset: Array = row.get("offset", [0, 0, 0])
		instance.position += Vector3(offset[0], offset[1], offset[2])
		instance.rotation.y += deg_to_rad(float(row.get("yaw_deg", 0.0)))
	root.name = id
	var scale: float = row.get("scale", 1.0)
	root.scale = Vector3.ONE * (float(row.get("original_scale", scale)) if procedural_models else scale)
	root.set_meta("imported_toon_model", true)
	root.set_meta("model_source", path)
	var width := ToonKit.INK_BOSS if id.begins_with("boss_") or id in ["borg", "borg_broken"] else ToonKit.INK_FIGURE
	tint(root, width if procedural_models else float(row.get("outline_px", width)),
		not procedural_models and row.get("double_sided_palette", false))
	return root


# Keep mesh nodes independently movable for animation and breakable armour.
static func tint(node: Node, width := ToonKit.INK_FIGURE, double_sided_palette := false) -> void:
	if node is MeshInstance3D:
		var piece := node as MeshInstance3D
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if piece.mesh:
			_tint_piece(piece, width, double_sided_palette)
	for child in node.get_children():
		tint(child, width, double_sided_palette)


static func _tint_piece(piece: MeshInstance3D, width: float, double_sided_palette: bool) -> void:
	if not piece.skin and piece.mesh is ArrayMesh and piece.material_override == null:
		var plain := true
		for i in piece.get_surface_override_material_count():
			if piece.get_surface_override_material(i) != null:
				plain = false
				break
		if plain:
			var packed := PaletteMesh.for_piece(piece.mesh as ArrayMesh)
			if packed:
				piece.mesh = packed
				piece.set_surface_override_material(0, ToonKit.model_paint(width, double_sided_palette))
				return
	for i in piece.mesh.get_surface_count():
		var source := piece.get_active_material(i)
		if source is ShaderMaterial and (source as ShaderMaterial).shader in [ToonKit.TOON, ToonKit.TOON_TWO_SIDED, ToonKit.GLASS]:
			continue
		var color := Color.WHITE
		var vertex := false
		var texture: Texture2D = null
		if source is BaseMaterial3D:
			color = (source as BaseMaterial3D).albedo_color
			vertex = (source as BaseMaterial3D).vertex_color_use_as_albedo
			texture = (source as BaseMaterial3D).albedo_texture
		var look: ShaderMaterial
		if vertex:
			look = ToonKit.vertex_paint()
		elif texture:
			var extras: Dictionary = source.get_meta(&"extras", {})
			look = ToonKit.texture_paint(texture, color, 0.58, width,
				float(extras.get("albedo_mip_bias", 0.0)), bool(extras.get("soft_face_tone", false)))
		else:
			look = ToonKit.paint(color, 0.58, width)
		piece.set_surface_override_material(i, look)

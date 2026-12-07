extends RefCounted

# Toon material kit: the one place that builds look materials for 3D figures.
#
# Look: unshaded 3-band cel light (warm key from the top-left of the fixed
# quarter-view camera, cool shadow) plus an inverted-hull ink outline.
# Shaders: res://toon.gdshader, res://toon_glass.gdshader, res://outline.gdshader.
#
# Imported palette meshes batch by part, with a shared material and ink even
# in large crowds. The procedural fallbacks retain their outline budget.

const TOON := preload("res://toon.gdshader")
const TOON_TWO_SIDED := preload("res://toon_two_sided.gdshader")
const GLASS := preload("res://toon_glass.gdshader")
const OUTLINE := preload("res://outline.gdshader")

const OUTLINE_BUDGET := 48
const OUTLINE_INK := Color("181a20")
# Screen-space ink widths in pixels (content/art-prompts-v3.md).
const INK_FIGURE := 2.0
const INK_BOSS := 2.75
const INK_PROP := 2.5

# art-bible-v1 palette, used for props and defaults.
const PALETTE := {
	"ink": Color("28313a"),
	"cloth": Color("23656c"),
	"hem": Color("4ca69b"),
	"red": Color("d95637"),
	"scarlet": Color("fa7545"),
	"saffron": Color("ffc765"),
	"bone": Color("ffe9b3"),
	"oak": Color("794a3d"),
	"jade": Color("9cf0d4"),
}

static var outlines_live := 0
static var _paints := {}
static var _inks := {}
static var _model_paints := {}
static var _vertex_inked: ShaderMaterial
static var _vertex_boss: ShaderMaterial
static var _vertex_lite: ShaderMaterial
static var _glass: ShaderMaterial
static var _enemy_looks := {}
static var _actor_fills := {}


static func mark_actor(node: Node) -> void:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh:
		var piece := node as MeshInstance3D
		if piece.material_override:
			piece.material_override = _actor_fill(piece.material_override)
		else:
			for i in piece.mesh.get_surface_count():
				var look := piece.get_active_material(i)
				var filled := _actor_fill(look)
				if filled != look:
					piece.set_surface_override_material(i, filled)
	for child in node.get_children():
		mark_actor(child)


# Isolated material variants: do not mutate the field-wide cached looks.
static var _nature_looks: Dictionary = {}

static func nature_material(look: ShaderMaterial, style: int) -> ShaderMaterial:
	var key := [look, style]
	if not _nature_looks.has(key):
		var copy := look.duplicate() as ShaderMaterial
		copy.set_shader_parameter("nature_finish", style)
		if look.next_pass is ShaderMaterial:
			var next := look.next_pass as ShaderMaterial
			if style == 2:
				var line := next.duplicate() as ShaderMaterial
				line.set_shader_parameter("outline_px", .65)
				line.set_shader_parameter("outline_color", Color("42382f"))
				copy.next_pass = line
			else:
				# Both normal and occluded foliage passes need the same finish.
				copy.next_pass = nature_material(next, style)
		_nature_looks[key] = copy
	return _nature_looks[key]


static func nature_figure(node: Node, style: int) -> void:
	if node is MeshInstance3D and node.mesh:
		for i in node.mesh.get_surface_count():
			var look := node.get_active_material(i) as ShaderMaterial
			if look and look.shader in [TOON, TOON_TWO_SIDED]:
				node.set_surface_override_material(i, nature_material(look, style))
	for child in node.get_children():
		nature_figure(child, style)


static var _weathered_materials: Dictionary = {}


static func weather_material(look: Material) -> Material:
	if not look is ShaderMaterial or look.shader != TOON:
		return look
	if not _weathered_materials.has(look):
		var weathered := look.duplicate() as ShaderMaterial
		weathered.set_shader_parameter("weathered_structure", true)
		_weathered_materials[look] = weathered
	return _weathered_materials[look]


static func weather_structure(node: Node) -> void:
	if node is MeshInstance3D and node.mesh != null:
		if node.material_override != null:
			node.material_override = weather_material(node.material_override)
		else:
			for surface in node.mesh.get_surface_count():
				var look: Material = node.get_active_material(surface)
				if look != null:
					node.set_surface_override_material(surface, weather_material(look))
	for child in node.get_children():
		weather_structure(child)


static func _actor_fill(look: Material) -> Material:
	if not look is ShaderMaterial or look.shader not in [TOON, TOON_TWO_SIDED, GLASS]:
		return look
	if look.get_shader_parameter("actor_night_fill") == true:
		return look
	if not _actor_fills.has(look):
		var copy := look.duplicate() as ShaderMaterial
		copy.set_shader_parameter("actor_night_fill", true)
		_actor_fills[look] = copy
	return _actor_fills[look]


# Ink pass, width in screen pixels.
static func ink(px: float, welded_hull := false) -> ShaderMaterial:
	var width := snappedf(px, 0.05)
	var key := Vector2i(roundi(width * 100.0), int(welded_hull))
	if _inks.has(key):
		return _inks[key]
	var material := ShaderMaterial.new()
	material.shader = OUTLINE
	material.set_shader_parameter("outline_px", width)
	material.set_shader_parameter("welded_hull", welded_hull)
	material.set_shader_parameter("outline_color", OUTLINE_INK)
	_inks[key] = material
	return material


# Flat-colour toon material, cached per colour, strength and outline width.
# outline_px <= 0 means no ink pass.
static func paint(color: Color, strength := 0.58, outline_px := 0.0) -> ShaderMaterial:
	var key := "%s/%.2f/%.2f" % [color.to_html(false), strength, outline_px]
	if _paints.has(key):
		return _paints[key]
	var material := ShaderMaterial.new()
	material.shader = TOON
	material.set_shader_parameter("ink_color", color)
	material.set_shader_parameter("shade_strength", strength)
	if outline_px > 0.0:
		material.next_pass = ink(outline_px)
	_paints[key] = material
	return material


# Imported flat paints have been folded into a single vertex-colour surface.
static func model_paint(width: float, double_sided := false) -> ShaderMaterial:
	var key := Vector2(width, float(double_sided))
	if not _model_paints.has(key):
		var material := ShaderMaterial.new()
		material.shader = TOON_TWO_SIDED if double_sided else TOON
		material.set_shader_parameter("use_vertex_color", true)
		material.set_shader_parameter("model_palette", true)
		if width > 0.0:
			material.next_pass = ink(width, true)
		_model_paints[key] = material
	return _model_paints[key]


# Textured imported figures (the hero GLB): colour from the painted albedo texture,
# with a softer model palette so skin and painted details stay visible.
static func texture_paint(texture: Texture2D, color: Color, strength := 0.58, outline_px := 0.0, mip_bias := 0.0, soft_face := false) -> ShaderMaterial:
	var key := "%d/%s/%.2f/%.2f/%.2f/%s" % [texture.get_instance_id(), color.to_html(false), strength, outline_px, mip_bias, soft_face]
	if _paints.has(key):
		return _paints[key]
	var material := ShaderMaterial.new()
	material.shader = TOON
	material.set_shader_parameter("ink_color", color)
	material.set_shader_parameter("shade_strength", strength)
	material.set_shader_parameter("use_albedo_texture", true)
	material.set_shader_parameter("albedo_texture", texture)
	material.set_shader_parameter("albedo_mip_bias", mip_bias)
	material.set_shader_parameter("soft_face_tone", soft_face)
	material.set_shader_parameter("model_palette", true)
	if outline_px > 0.0:
		material.next_pass = ink(outline_px)
	_paints[key] = material
	return material


# Meadow props (MultiMesh): vertex-coloured toon, optional welded ink for trees and big rocks.
static var _prop_looks := {}

static func prop_paint(inked: bool) -> ShaderMaterial:
	if not _prop_looks.has(inked):
		var material := ShaderMaterial.new()
		material.shader = TOON
		material.set_shader_parameter("use_vertex_color", true)
		if inked:
			material.next_pass = ink(INK_PROP, true)
		_prop_looks[inked] = material
	return _prop_looks[inked]


static func forest_finish(source: ShaderMaterial, stone := false, fur := false) -> ShaderMaterial:
	var look := source.duplicate() as ShaderMaterial
	look.set_shader_parameter("forest_finish", true)
	look.set_shader_parameter("forest_stone", stone)
	look.set_shader_parameter("forest_fur", fur)
	look.set_shader_parameter("forest_leaf_tex", preload("res://assets/terrain/brent_paint/grass.webp"))
	look.set_shader_parameter("forest_bark_tex", preload("res://assets/terrain/brent_paint/oak.webp"))
	look.set_shader_parameter("forest_stone_tex", preload("res://assets/terrain/brent_paint/masonry.webp"))
	return look


# Flat-shaded, vertex-coloured mesh with the welded hull normal in UV2 so the ink
# does not tear along flat faces. Returns null when the source has no colour.
static func prop_mesh(source: Mesh, inked: bool, field_lod := false) -> ArrayMesh:
	var arrays := source.surface_get_arrays(0)
	if arrays[Mesh.ARRAY_COLOR] == null or arrays[Mesh.ARRAY_NORMAL] == null:
		return null
	# At the field camera scale the first authored/imported LOD retains the silhouette.
	# Preserve its index buffer when rebuilding the toon mesh for instancing.
	if field_lod:
		var imported := ImporterMesh.from_mesh(source)
		if imported.get_surface_lod_count(0) > 0:
			arrays[Mesh.ARRAY_INDEX] = imported.get_surface_lod_indices(0, 0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	if inked:
		var sums := {}
		for i in verts.size():
			var seam := Vector3i((verts[i] * 10000.0).round())
			sums[seam] = Vector3(sums.get(seam, Vector3.ZERO)) + normals[i]
		var hull := PackedVector2Array()
		hull.resize(verts.size())
		for i in verts.size():
			var n: Vector3 = sums[Vector3i((verts[i] * 10000.0).round())]
			hull[i] = (normals[i] if n.is_zero_approx() else n.normalized()).octahedron_encode()
		arrays[Mesh.ARRAY_TEX_UV2] = hull
	arrays[Mesh.ARRAY_TEX_UV] = null
	arrays[Mesh.ARRAY_TANGENT] = null
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, prop_paint(inked))
	return mesh


# Material for baked vertex-coloured figures (enemies, bosses).
static func vertex_paint(jelly := false) -> ShaderMaterial:
	if jelly:
		if not _glass:
			_glass = ShaderMaterial.new()
			_glass.shader = GLASS
		return _glass
	if not _vertex_inked:
		_vertex_inked = ShaderMaterial.new()
		_vertex_inked.shader = TOON
		_vertex_inked.set_shader_parameter("use_vertex_color", true)
		_vertex_inked.next_pass = ink(INK_FIGURE)
	return _vertex_inked


# Bosses: same look, bolder line, never budgeted.
static func vertex_paint_boss() -> ShaderMaterial:
	if not _vertex_boss:
		_vertex_boss = ShaderMaterial.new()
		_vertex_boss.shader = TOON
		_vertex_boss.set_shader_parameter("use_vertex_color", true)
		_vertex_boss.next_pass = ink(INK_BOSS)
	return _vertex_boss


# Give every toon surface under node an ink pass (props, buildings, imported
# models). Surfaces that already have a next_pass keep it.
static func ink_tree(node: Node, px: float) -> void:
	if node is MeshInstance3D:
		var piece := node as MeshInstance3D
		if piece.mesh:
			for i in piece.mesh.get_surface_count():
				var look := piece.get_active_material(i) as ShaderMaterial
				if look == null or look.shader != TOON or look.next_pass != null:
					continue
				if look.resource_local_to_scene or not look.resource_path.is_empty():
					look = look.duplicate()
				look.next_pass = ink(px)
				piece.set_surface_override_material(i, look)
	for child in node.get_children():
		ink_tree(child, px)


static func vertex_paint_lite() -> ShaderMaterial:
	if not _vertex_lite:
		_vertex_lite = ShaderMaterial.new()
		_vertex_lite.shader = TOON
		_vertex_lite.set_shader_parameter("use_vertex_color", true)
	return _vertex_lite


# Outline budget for swarm figures. Call once on a freshly built figure before
# it enters the tree. Translucent children (slime glass) are left alone.
static func budget_ink(figure: Node3D) -> void:
	if figure.has_meta("imported_toon_model"):
		return
	figure.tree_entered.connect(_on_enter.bind(figure))
	figure.tree_exiting.connect(_on_exit.bind(figure))


static func _on_enter(figure: Node3D) -> void:
	var inked := outlines_live < OUTLINE_BUDGET
	if inked:
		outlines_live += 1
	figure.set_meta("toon_inked", inked)
	_set_lite(figure, not inked)


static func _on_exit(figure: Node3D) -> void:
	if figure.get_meta("toon_inked", false):
		outlines_live = maxi(outlines_live - 1, 0)
	figure.set_meta("toon_inked", false)


static func _set_lite(node: Node, lite: bool) -> void:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh:
		var piece := node as MeshInstance3D
		if not piece.has_meta("toon_full"):
			var full: Array = []
			for i in piece.mesh.get_surface_count():
				full.append(piece.get_active_material(i))
			piece.set_meta("toon_full", full)
		var originals: Array = piece.get_meta("toon_full")
		for i in originals.size():
			var look = originals[i]
			if look is ShaderMaterial and (look as ShaderMaterial).next_pass:
				piece.set_surface_override_material(i, _lite_of(look) if lite else look)
	for child in node.get_children():
		_set_lite(child, lite)


static var _lites := {}


static func _lite_of(look: ShaderMaterial) -> ShaderMaterial:
	if look == _vertex_inked:
		return vertex_paint_lite()
	if not _lites.has(look):
		var copy := look.duplicate() as ShaderMaterial
		copy.next_pass = null
		_lites[look] = copy
	return _lites[look]


static var _bolds := {}


# Bosses: swap every inked surface for the same look with the bold line.
static func boss_ink(node: Node) -> void:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh:
		var piece := node as MeshInstance3D
		for i in piece.mesh.get_surface_count():
			var look := piece.get_active_material(i) as ShaderMaterial
			if look == null or look.next_pass == null:
				continue
			if look.get_shader_parameter("model_palette") == true:
				piece.set_surface_override_material(i, model_paint(INK_BOSS))
				continue
			if look.next_pass == ink(INK_BOSS):
				continue
			if not _bolds.has(look):
				var copy: ShaderMaterial = vertex_paint_boss() if look == _vertex_inked else look.duplicate()
				copy.next_pass = ink(INK_BOSS)
				_bolds[look] = copy
			piece.set_surface_override_material(i, _bolds[look])
	for child in node.get_children():
		boss_ink(child)


# Enemy figures: swap the shared vertex-colour toon for a per-kind copy with
# hit flash and optional gait. Ink, when present, follows the same gait.
# Reads MultiMesh custom data, so only crowd_renderer batches may use it.
static func enemy_figure(node: Node, kind: String, gait: Dictionary) -> void:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh:
		var piece := node as MeshInstance3D
		for i in piece.mesh.get_surface_count():
			var look := piece.get_active_material(i) as ShaderMaterial
			if look and look.shader in [TOON, TOON_TWO_SIDED] and look.get_shader_parameter("use_vertex_color") == true \
					and (look.next_pass is ShaderMaterial or look.shader == TOON_TWO_SIDED):
				piece.set_surface_override_material(i, _enemy_look(kind, gait, look))
	for child in node.get_children():
		enemy_figure(child, kind, gait)


static func _enemy_look(kind: String, gait: Dictionary, base: ShaderMaterial) -> ShaderMaterial:
	var key := [kind, base]
	if _enemy_looks.has(key):
		return _enemy_looks[key]
	var base_ink := base.next_pass as ShaderMaterial
	var look := ShaderMaterial.new()
	look.shader = base.shader
	look.set_shader_parameter("use_vertex_color", true)
	look.set_shader_parameter("crowd_anim", true)
	look.set_shader_parameter("model_palette", base.get_shader_parameter("model_palette") == true)
	var materials: Array[ShaderMaterial] = [look]
	if base_ink:
		var ink_pass := base_ink.duplicate() as ShaderMaterial
		look.next_pass = ink_pass
		materials.append(ink_pass)
	if gait.has("hip_y"):
		for material in materials:
			material.set_shader_parameter("gait_hip", float(gait.hip_y))
			material.set_shader_parameter("gait_blend", float(gait.blend))
			material.set_shader_parameter("gait_split", float(gait.split_z))
			material.set_shader_parameter("gait_leg_x", float(gait.leg_x))
			if gait.has("step_height"):
				material.set_shader_parameter("gait_step_height", float(gait.step_height))
				material.set_shader_parameter("gait_step_stride_m", float(gait.stride_m))
			else:
				material.set_shader_parameter("gait_pivot_z", Vector2(float(gait.front_z), float(gait.hind_z)))
				material.set_shader_parameter("gait_angle", deg_to_rad(float(gait.max_deg)))
	_enemy_looks[key] = look
	return look

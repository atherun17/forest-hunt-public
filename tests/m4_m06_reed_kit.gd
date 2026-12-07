extends SceneTree

const DIR := "res://assets/terrain/reed/"
const TILES := ["mud_a", "mud_b", "mud_c", "grass_a", "grass_b", "mud_edge",
	"mud_corner_in", "mud_corner_out", "mud_end", "water_a", "water_b", "water_bed",
	"shore_straight", "shore_outer", "shore_inner"]
const PLANTS := {"reed_low": 0.8, "reed_mid": 1.44, "reed_tall": 2.24,
	"reed_patch_low": 0.8, "reed_patch_mid": 1.44}
const CHANNELS := ["channel_straight", "channel_corner", "channel_t", "channel_end"]
const FOOTBRIDGES := ["bridge_narrow", "bridge_corner", "bridge_broken"]
const WIDE := {"boardwalk_4m": 4.0, "ferry_bridge_6m": 6.0, "stone_causeway_6m": 6.0}
const PROPS := ["lily_a", "lily_b", "post_a", "post_b", "driftwood", "rock_a", "rock_b", "rock_c"]

var failures := 0
var checks := 0
var maximum := 0
var used_atlases := {}


func verify(ok: bool, detail: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(detail)


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	var names := TILES + PLANTS.keys() + CHANNELS + FOOTBRIDGES + WIDE.keys() + PROPS
	for piece: String in names:
		inspect_piece(piece)
	verify(used_atlases.size() == 2, "Kit textures must share just two atlases")
	print("M4-M06 %d pieces, %d shared atlases, max %d triangles, %d checks, %d failures" %
		[names.size(), used_atlases.size(), maximum, checks, failures])
	quit(1 if failures else 0)


func inspect_piece(piece: String) -> void:
	var asset := load(DIR + piece + ".glb") as PackedScene
	verify(asset != null, "Cannot load " + piece)
	if not asset:
		return
	var actor := asset.instantiate()
	root.add_child(actor)
	var meshes := actor.find_children("*", "MeshInstance3D", true, false)
	if actor is MeshInstance3D:
		meshes.append(actor)
	var bounds := AABB()
	var has_bounds := false
	var triangles := 0
	for node: MeshInstance3D in meshes:
		var mesh := node.mesh as ArrayMesh
		verify(mesh != null, "Missing mesh in " + piece)
		if not mesh:
			continue
		var box := node.global_transform * mesh.get_aabb()
		bounds = bounds.merge(box) if has_bounds else box
		has_bounds = true
		for surface in mesh.get_surface_count():
			var index_count := mesh.surface_get_array_index_len(surface)
			var count := index_count if index_count else mesh.surface_get_array_len(surface)
			triangles += int(count / 3)
			var material := mesh.surface_get_material(surface) as BaseMaterial3D
			inspect_material(piece, material)
			if WIDE.has(piece):
				verify(material != null and material.roughness > 0.8, "Bridge surface finish: " + piece)
				if material:
					var color := material.albedo_color
					var distinct := color.g > color.r if piece == "stone_causeway_6m" else color.r > color.b
					verify(distinct, "Bridge palette lost on export: " + piece)
	maximum = maxi(maximum, triangles)
	verify(triangles > 0 and triangles <= 400, "%s has %d triangles" % [piece, triangles])
	if piece in TILES:
		verify(is_equal_approx(bounds.size.x, 4.0) and is_equal_approx(bounds.size.z, 4.0),
			"Tile does not span one 4m square: " + piece)
		verify(is_equal_approx(bounds.position.x, -2.0) and is_equal_approx(bounds.position.z, -2.0),
			"Tile does not snap symmetrically to its neighbours: " + piece)
	if PLANTS.has(piece):
		verify(absf(bounds.size.y - float(PLANTS[piece])) < 0.01 and absf(bounds.position.y) < 0.01,
			"Reed height or root is incorrect: " + piece)
	if piece in ["reed_patch_low", "reed_patch_mid"]:
		var clumps := 5 if piece == "reed_patch_low" else 7
		verify(triangles == clumps * 4, "Expected crossed cards for every clump in " + piece)
	if WIDE.has(piece):
		var width := float(WIDE[piece])
		verify(bounds.size.x >= width - 0.01 and bounds.size.z >= 3.99,
			"Bridge deck span below its declared dimensions: " + piece)
	actor.free()


func inspect_material(piece: String, mat: BaseMaterial3D) -> void:
	verify(mat != null and mat.albedo_texture != null, "Paint missing after Godot import: " + piece)
	if not mat or not mat.albedo_texture:
		return
	var atlas := mat.albedo_texture
	used_atlases[atlas.resource_path] = true
	verify(atlas.get_size() == Vector2(1024, 1024), "Wrong atlas size in " + piece)
	if PLANTS.has(piece) or piece.begins_with("lily_"):
		verify(mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR,
			"Plant silhouette lost its cutout: " + piece)
	if piece in ["water_a", "water_b"]:
		verify(mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED, "Water surface is opaque")
	if piece == "water_bed":
		verify(mat.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED, "Water bed must be opaque")

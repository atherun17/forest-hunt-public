extends Node3D

# Local X/Z are view-local field metres. The ground and authored landmarks are
# fixed; nearby foliage is streamed into one reusable MultiMesh per prop type.

const FieldMap := preload("res://field_map.gd")
const Waves := preload("res://waves.gd")
const ToonKit := preload("res://art/toon_kit.gd")
const TownArt := preload("res://town_art.gd")
const GROUND := preload("res://meadow_ground.gdshader")
const GRASS := preload("res://assets/terrain/grass_strokes.webp")
const DIRT := preload("res://assets/terrain/dirt_strokes.webp")
const BRENT_GRASS := preload("res://assets/terrain/brent_paint/grass.webp")
const BRENT_DIRT := preload("res://assets/terrain/brent_paint/dirt.webp")
const BRENT_PIGMENTS := {
	"meadow": Vector3.ONE,
	"fern_shadow": Vector3(0.67, 0.72, 0.60),
	"dust": Vector3.ONE,
	"dust_light": Vector3(1.025, 1.02, 1.015),
	"brent_print": Vector3(0.86, 0.83, 0.77),
}
const GRASS_PIGMENTS := ["meadow", "fern", "moss", "sunleaf", "fern_shadow"]
const PROP_PIGMENTS := ["slate", "stone", "chalk", "lichen", "bark", "bark_dark", "plaster", "roof", "roof_lit", "roof_shadow"]
const PALETTE := {
	"meadow": "#7d985a", "fern": "#708c54", "moss": "#86985f",
	"sunleaf": "#939d62", "dust": "#c49a6c", "dust_light": "#d1a773",
	"print": "#9e835e", "brent_print": "#9e835e", "lair_earth": "#5c5346", "lair_dark": "#474139",
	"fern_shadow": "#617c50", "shadow": "#617251",
	"twig": "#77533d", "bark": "#976948", "bark_dark": "#554237",
	"plaster": "#c3a577", "roof": "#a86b40", "roof_lit": "#c18a53", "roof_shadow": "#87583e",
	"pine_dark": "#2b5552", "pine": "#397066", "pine_light": "#538977",
	"fir_dark": "#36696a", "fir": "#49817b", "fir_light": "#65968a",
	"far_dark": "#648780", "far": "#79a297", "far_light": "#91b5a4",
	"hill": "#9bbba6", "hill_light": "#b6c8a8",
	"ochre": "#a89853", "gold": "#bba45c", "amber": "#db9c51",
	"straw": "#dbc494", "leaf": "#597541", "reed": "#91a05d",
	"slate": "#706b60", "stone": "#918474", "chalk": "#b7a385",
	"basalt": "#616259", "lichen": "#999760", "rune": "#edb968",
	"bone": "#e8ddc1", "bank": "#8f9d78", "water": "#75a99a", "ripple": "#b0c9ac",
	"petal": "#fae6b5", "blossom": "#e9ae71"
}

const WINDMILLS := [Vector2(-24.0, 10.0), Vector2(44.0, 8.0)]
const CAMP_CLEAR := FieldMap.SANCTUARY_RADIUS + 1.5	# clear around the sanctuary floor
const TOWER_SCENERY_CLEAR := 1.2
const LAIR_CLEAR := FieldMap.LAIR_RADIUS		# 5.5 m clear lair floor

var rng := RandomNumberGenerator.new()
var surfaces: Dictionary = {}
var outline_positions := PackedVector3Array()
var outline_normals: Dictionary[Vector3, Vector3] = {}


var regions := preload("res://story_regions.gd").new()

var ground_materials: Array[ShaderMaterial] = []
var _last_focus := Vector3.ZERO
var frontier_visibility := 1.0
var _frontier_mist_material: ShaderMaterial


func set_regions(next) -> void:
	regions = next
	if not is_node_ready():
		return
	for material in ground_materials:
		_update_ground_material(material)
	_frontier()
	_cells.clear()
	_focus_cell = Vector2i.MAX
	stream_at(_last_focus)


func _frontier_node(id: String) -> MeshInstance3D:
	var node := get_node_or_null(NodePath(id)) as MeshInstance3D
	if node == null:
		node = MeshInstance3D.new()
		node.name = id
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
	return node


func step_frontier_visibility(show_frontier: bool, delta: float) -> void:
	var next := move_toward(frontier_visibility, 1.0 if show_frontier else 0.0, delta / 0.85)
	if next == frontier_visibility:
		return
	frontier_visibility = next
	_apply_frontier_visibility()


func _apply_frontier_visibility() -> void:
	var mist := get_node("FrontierMist") as MeshInstance3D
	var vines := get_node("FrontierVines") as MeshInstance3D
	var opacity := smoothstep(0.0, 1.0, frontier_visibility)
	mist.visible = opacity > 0.0 and mist.mesh != null
	vines.visible = opacity > 0.0 and vines.mesh != null
	vines.position.y = -1.16 * (1.0 - opacity)
	if _frontier_mist_material != null:
		_frontier_mist_material.set_shader_parameter("opacity", opacity)


# The damp fog and vines sit on the same path used by movement and radar.
func _frontier() -> void:
	var path: PackedVector2Array = regions.frontier_path()
	var mist := _frontier_node("FrontierMist")
	var vines := _frontier_node("FrontierVines")
	if path.is_empty():
		mist.mesh = null
		vines.mesh = null
		_frontier_mist_material = null
		_apply_frontier_visibility()
		return
	var fog := SurfaceTool.new()
	fog.begin(Mesh.PRIMITIVE_TRIANGLES)
	_frontier_mist_material = ShaderMaterial.new()
	_frontier_mist_material.shader = preload("res://frontier_mist.gdshader")
	fog.set_material(_frontier_mist_material)
	var stems := SurfaceTool.new()
	stems.begin(Mesh.PRIMITIVE_TRIANGLES)
	stems.set_material(ToonKit.paint(Color("#4a5937"), 0.65))
	var distance := 0.0
	for index in path.size() - 1:
		var start := path[index]
		var end := path[index + 1]
		var length := start.distance_to(end)
		var a := Vector3(start.x, -0.25, start.y)
		var b := Vector3(end.x, -0.25, end.y)
		_quad(fog, a, b, _mist_top(start), _mist_top(end))
		var steps := ceili(length / 0.65)
		var outward := (end - start).normalized()
		outward = Vector2(outward.y, -outward.x)
		for i in steps:
			for strand in 3:
				var first := _vine_point(start, end, float(i) / steps, distance, length, strand, outward)
				var last := _vine_point(start, end, float(i + 1) / steps, distance, length, strand, outward)
				var lift := Vector3.UP * 0.15
				_quad(stems, first, last, first + lift, last + lift)
				_quad(stems, last, first, last + lift, first + lift)
		distance += length
	stems.generate_normals()
	stems.index()
	mist.mesh = fog.commit()
	vines.mesh = stems.commit()
	_apply_frontier_visibility()


func _quad(surface: SurfaceTool, a: Vector3, b: Vector3, top_a: Vector3, top_b: Vector3) -> void:
	for point: Vector3 in [a, b, top_a, top_a, b, top_b]:
		surface.add_vertex(point)


func _mist_top(uv: Vector2) -> Vector3:
	# Lean into locked ground so the east/west walls have depth from the fixed camera.
	var outward := (uv - FieldMap.MEADOW.get_center()).sign() if regions.count == 1 else uv.normalized()
	var top := uv + outward * 2.4
	return Vector3(top.x, 4.75, top.y)


func _vine_point(start: Vector2, end: Vector2, t: float, distance: float, length: float, strand: int, outward: Vector2) -> Vector3:
	var along := distance + length * t
	var phase := along * 0.87 + TAU * strand / 3.0
	var uv := start.lerp(end, t) + outward * (0.21 * cos(phase) * sin(PI * t))
	return Vector3(uv.x, 0.55 + 0.48 * sin(phase) + 0.16 * sin(along * 0.24), uv.y)


func _ready() -> void:
	rng.seed = 14019
	rotation.y = atan2(12.0, 18.0)
	_ground()
	_frontier()
	_build_raid_gate()
	_windmill(Vector3(WINDMILLS[0].x, 0.0, WINDMILLS[0].y), 0.78)
	_windmill(Vector3(WINDMILLS[1].x, 0.0, WINDMILLS[1].y), 0.66)
	_lair_bones()
	var scenery := ArrayMesh.new()
	for pigment in surfaces:
		var brush: SurfaceTool = surfaces[pigment]
		brush.commit(scenery)
	var hull := SurfaceTool.new()
	hull.begin(Mesh.PRIMITIVE_TRIANGLES)
	hull.set_material(ToonKit.ink(ToonKit.INK_PROP))
	for point in outline_positions:
		var key := point.snapped(Vector3.ONE * 0.0001)
		hull.set_normal(outline_normals[key].normalized())
		hull.add_vertex(point)
	hull.index()
	hull.commit(scenery)
	outline_positions.clear()
	outline_normals.clear()
	var model := MeshInstance3D.new()
	model.name = "WindmillMeadow"
	model.mesh = scenery
	model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(model)
	surfaces.clear()
	_props()


func _brush(pigment: String) -> SurfaceTool:
	if not surfaces.has(pigment):
		var material: ShaderMaterial
		var dirt := pigment in ["dust", "dust_light", "brent_print", "lair_earth", "lair_dark"]
		if pigment in GRASS_PIGMENTS or dirt:
			material = ShaderMaterial.new()
			material.shader = GROUND
			material.set_shader_parameter("base_color", Color(PALETTE[pigment]))
			ground_materials.append(material)
			_update_ground_material(material)
			material.set_shader_parameter("brushwork", DIRT if dirt else GRASS)
			if BRENT_PIGMENTS.has(pigment):
				material.set_shader_parameter("brent_paint", true)
				material.set_shader_parameter("brent_albedo", BRENT_DIRT if dirt else BRENT_GRASS)
				material.set_shader_parameter("brent_tile_size", 6.2 if dirt else 5.4)
				material.set_shader_parameter("brent_pigment", BRENT_PIGMENTS[pigment])
		else:
			material = ToonKit.paint(Color(PALETTE[pigment]), 0.55)
		var brush := SurfaceTool.new()
		brush.begin(Mesh.PRIMITIVE_TRIANGLES)
		brush.set_material(material)
		surfaces[pigment] = brush
	return surfaces[pigment]


func _update_ground_material(material: ShaderMaterial) -> void:
	material.set_shader_parameter("near_tint", regions.tint(0, "ground"))
	material.set_shader_parameter("mid_tint", regions.tint(1, "ground"))
	material.set_shader_parameter("deep_tint", regions.tint(2, "ground"))
	material.set_shader_parameter("meadow_min", FieldMap.MEADOW.position)
	material.set_shader_parameter("meadow_max", FieldMap.MEADOW.end)
	material.set_shader_parameter("deep_radius", regions.rows[1].outer)
	material.set_shader_parameter("open_regions", regions.count)


func _tri(a: Vector3, b: Vector3, c: Vector3, pigment: String, outward: Vector3) -> void:
	var normal := (b - a).cross(c - a).normalized()
	if normal == Vector3.ZERO:
		return
	if normal.dot(outward) > 0:
		var swap := c
		c = b
		b = swap
	else:
		normal = -normal
	var brush := _brush(pigment)
	for point: Vector3 in [a, b, c]:
		brush.set_normal(normal)
		brush.add_vertex(point)
		if pigment in PROP_PIGMENTS:
			outline_positions.append(point)
			var key := point.snapped(Vector3.ONE * 0.0001)
			outline_normals[key] = outline_normals.get(key, Vector3.ZERO) + normal


func _patch(points: PackedVector2Array, height: float, pigment: String) -> void:
	var indices := Geometry2D.triangulate_polygon(points)
	for i in range(0, indices.size(), 3):
		var a := points[indices[i]]
		var b := points[indices[i + 1]]
		var c := points[indices[i + 2]]
		_tri(Vector3(a.x, height, a.y), Vector3(b.x, height, b.y),
			Vector3(c.x, height, c.y), pigment, Vector3.UP)


func _spot(center: Vector3, rx: float, rz: float, pigment: String, count := 8) -> void:
	var pts := PackedVector2Array()
	var phase := rng.randf_range(0.0, TAU)
	for i in count:
		var angle := phase + TAU * i / count
		var noise := rng.randf_range(0.87, 1.06)
		pts.append(Vector2(center.x + cos(angle) * rx * noise, center.z + sin(angle) * rz * noise))
	_patch(pts, center.y, pigment)


func _road_strip(from_uv: Vector2, to_uv: Vector2, half_w: float, height: float, pigment: String) -> void:
	var dir := (to_uv - from_uv).normalized()
	var perp := Vector2(-dir.y, dir.x)
	var steps := maxi(6, ceili(from_uv.distance_to(to_uv) / 2.2))
	var left_pts := PackedVector2Array()
	var right_pts := PackedVector2Array()
	for i in steps + 1:
		var t := float(i) / steps
		var mid := from_uv.lerp(to_uv, t)
		var sway := sin(t * PI * 2.0 + from_uv.x * 0.13) * 0.42 * sin(t * PI)
		var w := half_w * rng.randf_range(0.88, 1.12)
		var c := mid + perp * sway
		left_pts.append(c - perp * w)
		right_pts.append(c + perp * w)
	var poly := PackedVector2Array()
	for p in left_pts:
		poly.append(p)
	for i in range(right_pts.size() - 1, -1, -1):
		poly.append(right_pts[i])
	_patch(poly, height, pigment)


func _ground() -> void:
	var bounds := FieldMap.BOUNDS.grow(12.0)
	_ground_rect(bounds, -0.13, "meadow")

	var town: Dictionary = TownArt.read_map().get("ground", {})
	if not town.is_empty():
		var gate := FieldMap.RAID_GATE
		var into := FieldMap.CAMP.move_toward(gate, float(town.raid_road_end))
		_road_strip(gate, into, float(town.raid_road_half_width), -0.075, "dust")
		_patch(TownArt.map_points(town.square_outer_dust_light), -0.071, "dust_light")
		for road: Dictionary in town.streets_dust_light:
			var from := Vector2(road.from[0], road.from[1])
			var to := Vector2(road.to[0], road.to[1])
			_patch(TownArt.road_outline(from, to, float(road.half_width)), -0.069, "dust_light")
		_patch(TownArt.map_points(town.square_inner_dust), -0.066, "dust")
	_ground_rect(FieldMap.RAID_ENTRY, -0.073, "dust")
	_spot(Vector3(FieldMap.CAMP.x, -0.060, FieldMap.CAMP.y), 2.8, 2.7, "brent_print", 16)

	# Trampled ground for the lair and the prey nest.
	_spot(Vector3(FieldMap.LAIR.x, -0.068, FieldMap.LAIR.y), 5.8, 5.6, "lair_earth", 12)
	_spot(Vector3(FieldMap.LAIR.x, -0.062, FieldMap.LAIR.y), 4.1, 3.9, "lair_dark", 10)

	var nest := FieldMap.PREY_NEST
	_spot(Vector3(nest.x, -0.070, nest.y), FieldMap.PREY_NEST_RADII.x, FieldMap.PREY_NEST_RADII.y, "lair_earth", 12)

	for index in FieldMap.CREEP_SPOTS.size():
		var spot := FieldMap.CREEP_SPOTS[index]
		var spread := _hunt_clearance(index)
		_spot(Vector3(spot.x, -0.070, spot.y), spread + 0.5, spread + 0.3, "print", 10)
		_spot(Vector3(spot.x, -0.066, spot.y), spread - 0.6, spread - 0.75, "dust", 8)

	for den: Vector2 in FieldMap.CHIEF_DENS:
		_spot(Vector3(den.x, -0.068, den.y), 5.3, 4.9, "lair_earth", 12)
		_spot(Vector3(den.x, -0.062, den.y), 3.6, 3.4, "lair_dark", 10)


func _ground_rect(bounds: Rect2, elevation: float, pigment: String) -> void:
	var low := bounds.position
	var high := bounds.end
	_patch(PackedVector2Array([low, Vector2(high.x, low.y), high, Vector2(low.x, high.y)]), elevation, pigment)


var gate_leaves: Array[Node3D] = []


func set_gate_open(open: bool) -> void:
	for leaf in gate_leaves:
		leaf.rotation.y = signf(leaf.position.x) * PI * 0.5 if open else 0.0


func push_out_closed_gate(at: Vector3, radius: float) -> Vector3:
	var uv := FieldMap.local(at)
	var outward := FieldMap.RAID_GATE.normalized()
	var side := outward.orthogonal() * 4.5
	var relative := uv - FieldMap.RAID_GATE
	var closest := Geometry2D.get_closest_point_to_segment(relative, -side, side)
	var gap := relative - closest
	var clearance := 0.16 + radius
	if gap.length_squared() >= clearance * clearance:
		return at
	var normal := gap.normalized() if not gap.is_zero_approx() else -outward
	var shifted := FieldMap.world(FieldMap.RAID_GATE + closest + normal * clearance)
	return Vector3(shifted.x, at.y, shifted.z)


func _build_raid_gate() -> void:
	var gate := Node3D.new()
	gate.name = "NortheastRaidGate"
	var uv := FieldMap.RAID_GATE
	gate.position = Vector3(uv.x, 0.0, uv.y)
	gate.rotation.y = atan2(uv.x, uv.y)
	add_child(gate)
	var stone := ToonKit.paint(Color(PALETTE.stone), 0.55)
	var dark := ToonKit.paint(Color(PALETTE.slate), 0.55)
	var wood := ToonKit.paint(Color(PALETTE.bark_dark), 0.55)
	for side in [-1.0, 1.0]:
		var x: float = side * 4.5
		_gate_piece(gate, Vector3(x, 0.25, 0.0), Vector3(1.50, 0.50, 1.75), dark)
		_gate_piece(gate, Vector3(x, 1.85, 0.0), Vector3(0.88, 3.2, 1.05), stone)
		_gate_piece(gate, Vector3(x, 3.55, 0.0), Vector3(1.18, 0.25, 1.3), dark)
		var hinge := Node3D.new()
		hinge.position.x = x
		gate.add_child(hinge)
		gate_leaves.append(hinge)
		for i in 6:
			_gate_piece(hinge, Vector3(-signf(x) * (0.48 + i * 0.66), 1.45, 0.0), Vector3(0.48, 2.75, 0.16), wood)
		for y in [0.62, 1.88]:
			_gate_piece(hinge, Vector3(-signf(x) * 2.15, y, -0.12), Vector3(4.1, 0.2, 0.16), dark)
	_gate_piece(gate, Vector3(0.0, 3.78, 0.0), Vector3(10.2, 0.34, 0.78), wood)
	set_gate_open(true)


func _gate_piece(gate: Node3D, origin: Vector3, dimensions: Vector3, material: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = dimensions
	mesh.material = material
	var piece := MeshInstance3D.new()
	piece.mesh = mesh
	piece.position = origin
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gate.add_child(piece)


# Scattered bleached bones and antlers around the rim of the lair den (flat/low so floor stays clear).
func _lair_bones() -> void:
	for i in 7:
		var a := -0.75 + i * 0.42
		var at := FieldMap.LAIR + Vector2(cos(a), sin(a)) * rng.randf_range(3.3, 4.1)
		var yaw := rng.randf_range(0.0, TAU)
		var dir := Vector3(cos(yaw), 0.0, sin(yaw))
		var side := Vector3(-dir.z, 0.0, dir.x)
		var base := Vector3(at.x, -0.04, at.y)
		var len_b := rng.randf_range(0.45, 0.85)
		var w := 0.07
		_tri(base - side * w, base + dir * len_b, base + side * w, "bone", Vector3.UP)
		_tri(base - dir * 0.14 - side * (w * 1.4), base + side * (w * 1.4), base - side * (w * 1.4), "bone", Vector3.UP)


func _taper(base: Vector3, top: Vector3, lower: Vector2, upper: Vector2, sides: int, angle: float, pigment: String) -> void:
	for i in sides:
		var a := angle + TAU * i / sides
		var b := angle + TAU * (i + 1) / sides
		var d1 := Vector2(cos(a), sin(a))
		var d2 := Vector2(cos(b), sin(b))
		var v0 := base + Vector3(d1.x * lower.x, 0, d1.y * lower.y)
		var v1 := base + Vector3(d2.x * lower.x, 0, d2.y * lower.y)
		var v2 := top + Vector3(d2.x * upper.x, 0, d2.y * upper.y)
		var v3 := top + Vector3(d1.x * upper.x, 0, d1.y * upper.y)
		var outward := Vector3(d1.x + d2.x, 0, d1.y + d2.y)
		_tri(v0, v1, v2, pigment, outward)
		_tri(v0, v2, v3, pigment, outward)
		_tri(top, v2, v3, pigment, Vector3.UP)


func _block(p: Vector3, width: float, height: float, depth: float, pigment: String) -> void:
	var lower := Vector2(width, depth) * 0.707107
	_taper(p, p + Vector3.UP * height, lower, lower, 4, PI * 0.25, pigment)


func _front_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, pigment: String) -> void:
	_tri(a, b, c, pigment, Vector3.BACK)
	_tri(a, c, d, pigment, Vector3.BACK)


func _windmill(p: Vector3, size := 1.0) -> void:
	_spot(p + Vector3(0.14, -0.053, 0.28), 1.38 * size, 0.75 * size, "fern_shadow", 10)
	_taper(p, p + Vector3.UP * 1.34 * size, Vector2.ONE * 1.14 * size, Vector2.ONE * 0.97 * size, 8, PI / 8, "stone")
	_taper(p + Vector3.UP * 1.30 * size, p + Vector3.UP * 4.20 * size, Vector2.ONE * 0.94 * size, Vector2.ONE * 0.73 * size, 8, PI / 8, "plaster")
	for height in [1.3, 2.42, 3.72, 4.15]:
		var w := lerpf(1.01, 0.81, (height - 1.3) / 2.85) * size
		_taper(p + Vector3.UP * height * size, p + Vector3.UP * (height + 0.12) * size, Vector2.ONE * w, Vector2.ONE * w, 8, PI / 8, "bark_dark")
	for i in 8:
		var angle := PI / 8 + TAU * i / 8
		var radial := Vector3(cos(angle), 0, sin(angle))
		var foot := p + (radial * 0.94 + Vector3.UP * 1.33) * size
		var top := p + (radial * 0.74 + Vector3.UP * 4.19) * size
		_taper(foot, top, Vector2.ONE * 0.075 * size, Vector2.ONE * 0.068 * size, 5, angle, "bark")
	var roof_colors := ["roof_shadow", "roof", "roof_lit", "roof", "roof_lit", "roof"]
	for i in 6:
		var bottom := p + Vector3.UP * (4.19 + 0.25 * i) * size
		var w := (1.17 - 0.182 * i) * size
		_taper(bottom, bottom + Vector3.UP * 0.32 * size, Vector2.ONE * w, Vector2.ONE * (w - 0.20 * size), 8, PI / 8, roof_colors[i])
	var door := p + Vector3(0, 0.0, 1.04) * size
	_block(door, 0.65 * size, 1.04 * size, 0.13 * size, "bark_dark")
	_block(door + Vector3(0, 0.02, 0.072) * size, 0.46 * size, 0.87 * size, 0.045 * size, "bark")
	for i in 3:
		_block(door + Vector3(0, 0, 0.10 + 0.18 * i) * size, 0.83 * size, (0.29 - 0.08 * i) * size, 0.32 * size, "stone")
	var hub := p + Vector3(0, 3.78, 1.00) * size
	for i in 4:
		var angle := 0.59 + PI * 0.5 * i
		var dir := Vector3(sin(angle), cos(angle), 0)
		var side := Vector3(-dir.y, dir.x, 0)
		var front := Vector3.BACK * 0.024 * size
		var spar := 0.065 * size * side
		var tip := hub + dir * 2.77 * size
		_front_quad(hub - spar, tip - spar, tip + spar, hub + spar, "bark_dark")
		var near_side := hub + dir * 0.74 * size
		_front_quad(near_side, tip, tip + side * 0.58 * size, near_side + side * 0.34 * size, "straw")
		for j in 6:
			var t := j / 5.0
			var at := near_side.lerp(tip, t) + front
			var width := lerpf(0.34, 0.58, t) * size
			_front_quad(at, at + side * width, at + side * width - dir * 0.042 * size,
				at - dir * 0.042 * size, "twig")
	_block(hub + Vector3.BACK * 0.06 * size - Vector3.UP * 0.15 * size, 0.33 * size, 0.30 * size, 0.18 * size, "bark_dark")


# CC0 scenery. Rebuild only on crossing a cell; the extra margins keep changes
# outside the orthographic camera even when the focus is clamped at a corner.
const CELL_SIZE := 12.0
const STREAM_HALF := Vector2(23.0, 20.0)
const PROPS := {
	"tree_a": ["big", 0.90, 1.24], "tree_b": ["big", 0.90, 1.24],
	"pine_a": ["big", 0.85, 1.28], "pine_b": ["big", 0.85, 1.28],
	"dead_tree": ["big", 0.85, 1.10], "rock_a": ["low", 0.85, 1.35],
	"rock_b": ["low", 0.85, 1.40], "bush": ["low", 0.85, 1.35],
	"grass": ["clump", 0.78, 1.20], "flowers": ["clump", 1.0, 1.35],
	"meadow_tuft": ["clump", 0.68, 1.25],
}

const TreeOcclusion := preload("res://tree_occlusion.gd")
var tree_occlusion := TreeOcclusion.new()

var prop_tris := 0
var prop_nodes: Array[MultiMeshInstance3D] = []
var _cost: Dictionary[String, int] = {}
var _prop_radii: Dictionary[String, float] = {}
var _landmarks: Dictionary[Vector2i, Dictionary] = {}
var _cells: Dictionary[Vector2i, Dictionary] = {}
var _focus_cell := Vector2i.MAX


func _in_creep_center(uv: Vector2, pad := 0.0) -> bool:
	if uv.distance_to(FieldMap.PREY_NEST) < LAIR_CLEAR + pad:
		return true
	var trail_clear := float(Waves.rules.trails.reach_radius_m) + pad
	for site in FieldMap.TRAIL_SITES:
		if uv.distance_squared_to(site) < trail_clear * trail_clear:
			return true
	for den: Vector2 in FieldMap.CHIEF_DENS:
		if uv.distance_to(den) < LAIR_CLEAR + pad:
			return true
	for index in FieldMap.CREEP_SPOTS.size():
		if uv.distance_to(FieldMap.CREEP_SPOTS[index]) < _hunt_clearance(index) + pad:
			return true
	return false


func _hunt_clearance(index: int) -> float:
	return maxf(2.8, FieldMap.creep_footprint(index))


func _on_gate_lane(uv: Vector2, pad := 0.0) -> bool:
	return FieldMap.in_raid_lane(uv, pad)


func _near_windmill(uv: Vector2) -> bool:
	for mill: Vector2 in WINDMILLS:
		if uv.distance_to(mill) < 3.4:
			return true
	return false


# Lair arc of boulders and dead trees behind FieldMap.LAIR (open toward the camp).
func _lair_arc_spots() -> Dictionary:
	var rocks_a: Array[Transform3D] = []
	var rocks_b: Array[Transform3D] = []
	var dead: Array[Transform3D] = []
	var to_camp := (FieldMap.CAMP - FieldMap.LAIR).normalized()
	var back_angle := atan2(-to_camp.y, -to_camp.x)
	for i in 7:
		var a := back_angle + lerpf(-1.55, 1.55, float(i) / 6.0)
		var r := LAIR_CLEAR + rng.randf_range(0.55, 1.45)
		var uv := FieldMap.LAIR + Vector2(cos(a), sin(a)) * r
		var p := Vector3(uv.x, 0.0, uv.y)

		var sc := rng.randf_range(1.15, 1.55)
		var tf := Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * sc), p)
		if i % 2 == 0:
			rocks_a.append(tf)
		else:
			rocks_b.append(tf)
	for i in 3:
		var a := back_angle + lerpf(-1.25, 1.25, float(i) / 2.0)
		var r := LAIR_CLEAR + rng.randf_range(1.5, 2.3)
		var uv := FieldMap.LAIR + Vector2(cos(a), sin(a)) * r
		var p := Vector3(uv.x, 0.0, uv.y)

		var sc := rng.randf_range(0.95, 1.25)
		dead.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * sc), p))
	return {"rock_a": rocks_a, "rock_b": rocks_b, "dead_tree": dead}


# Ring of low rocks/bushes outside each creep clearing (2 per spot to stay within mobile prop budget).
func _creep_ring_spots() -> Dictionary:
	var rocks_b: Array[Transform3D] = []
	var bushes: Array[Transform3D] = []
	for index in FieldMap.CREEP_SPOTS.size():
		var spot := FieldMap.CREEP_SPOTS[index]
		var clear := _hunt_clearance(index)
		var away := (spot - FieldMap.CAMP).normalized()
		var base_a := atan2(away.y, away.x)
		for i in 2:
			var a := base_a + (-0.85 if i == 0 else 0.85)
			var uv := spot + Vector2(cos(a), sin(a)) * rng.randf_range(clear + 0.2, clear + 0.7)
			if _on_gate_lane(uv, 0.4) or uv.distance_to(FieldMap.CAMP) < CAMP_CLEAR:
				continue
			var p := Vector3(uv.x, 0.0, uv.y)

			var sc := rng.randf_range(0.75, 1.05)
			var tf := Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * sc), p)
			if i == 0:
				rocks_b.append(tf)
			else:
				bushes.append(tf)
	return {"rock_b": rocks_b, "bush": bushes}


func _cell_of(uv: Vector2) -> Vector2i:
	return Vector2i((uv / CELL_SIZE).round())


func _add_spot(group: Dictionary, id: String, tf: Transform3D) -> void:
	if not group.has(id):
		group[id] = []
	group[id].append(tf)


func _mark(id: String, tf: Transform3D) -> void:
	var cell := _cell_of(Vector2(tf.origin.x, tf.origin.z))
	if not _landmarks.has(cell):
		_landmarks[cell] = {}
	_add_spot(_landmarks[cell], id, tf)


func _transform_at(id: String, uv: Vector2, size := 1.0) -> Transform3D:
	var spec: Array = PROPS[id]
	var scale_factor := rng.randf_range(spec[1], spec[2]) * size
	var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * scale_factor)
	return Transform3D(basis, Vector3(uv.x, 0.0, uv.y))


func _place_border() -> void:
	# Two staggered rows meet at the four corners. Only nearby sections enter the MultiMeshes.
	for axis in 2:
		var along := FieldMap.HALF[1 - axis]
		for side: float in [-1.0, 1.0]:
			for row in 2:
				var spacing := 3.65 if row == 0 else 6.3
				var count := ceili(2.0 * along / spacing)
				for i in count:
					var uv := Vector2.ZERO
					uv[axis] = side * (FieldMap.HALF[axis] + (-1.5 if row == 0 else 1.5) + rng.randf_range(-0.55, 0.55))
					uv[1 - axis] = -along + (i + 0.45 + row * 0.32) * (2.0 * along / count)
					uv += FieldMap.CENTER
					var id := "pine_a" if i % 3 == 0 else "tree_b"
					_mark(id, _transform_at(id, uv, 1.10 if row == 0 else 1.25))


func _meadow_tuft() -> ArrayMesh:
	# A handful of wide painted blades remains readable at the gameplay zoom.
	var brush := SurfaceTool.new()
	brush.begin(Mesh.PRIMITIVE_TRIANGLES)
	brush.set_material(ToonKit.prop_paint(false))
	for i in 8:
		var outward := Vector3(cos(2.40 * i), 0.0, sin(2.40 * i))
		var side := outward.cross(Vector3.UP) * 0.057
		var foot := outward * (0.07 + 0.13 * (i % 3))
		var tip := foot + outward * 0.13 + Vector3.UP * (0.18 + 0.035 * (i % 4))
		brush.set_color(Color("78965a") if i % 3 else Color("c2b874"))
		for vertex: Vector3 in [foot - side, tip, foot + side, foot + side, tip, foot - side]:
			brush.set_normal(Vector3.UP)
			brush.add_vertex(vertex)
	return brush.commit()


func _prop_mesh(id: String, inked: bool, field_lod: bool) -> ArrayMesh:
	if id == "meadow_tuft":
		return _meadow_tuft()
	var scene := load("res://assets/third_party/quaternius_nature/%s.glb" % id) as PackedScene
	var root := scene.instantiate()
	var source := root.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var mesh := ToonKit.prop_mesh(source.mesh, inked, field_lod)
	root.free()
	return mesh


func nature_mesh(id: String, inked := true) -> Mesh:
	# Keep the pale petals of the plaza flower beds at the close town camera.
	if id == "flowers":
		return _prop_mesh(id, false, false)
	if not inked and id == "rock_a":
		return _prop_mesh(id, false, true)
	var node := get_node("Prop_" + id) as MultiMeshInstance3D
	return node.multimesh.mesh


func _props() -> void:
	for groups: Dictionary in [_lair_arc_spots(), _creep_ring_spots()]:
		for id: String in groups:
			for tf: Transform3D in groups[id]:
				_mark(id, tf)
	_place_border()

	for id: String in PROPS:
		# The original leaf cards form the canopy silhouette. A hull around each
		# card makes the canopy sparkle black when the camera moves.
		var leafy_tree := id in ["tree_a", "tree_b", "pine_a", "pine_b"]
		var inked := not leafy_tree and id not in ["bush", "grass", "flowers", "meadow_tuft"]
		var mesh := _prop_mesh(id, inked, not leafy_tree)
		var bounds := mesh.get_aabb()
		_prop_radii[id] = Vector2(maxf(absf(bounds.position.x), absf(bounds.end.x)),
			maxf(absf(bounds.position.z), absf(bounds.end.z))).length()
		var indices := mesh.surface_get_array_index_len(0)
		var corners := indices if indices > 0 else mesh.surface_get_array_len(0)
		# Both the colour and the ink pass submit the mesh.
		_cost[id] = (corners / 3) * (2 if inked else 1)
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.use_colors = true
		multi.mesh = mesh
		var node := MultiMeshInstance3D.new()
		node.name = "Prop_" + id
		node.multimesh = multi
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.set_meta("prop_id", id)
		node.set_meta("prop_kind", PROPS[id][0])
		add_child(node)
		prop_nodes.append(node)
		if id in TreeOcclusion.SPECIES:
			tree_occlusion.add(node)
	stream_at(Vector3.ZERO)


func _can_plant(uv: Vector2) -> bool:
	return (FieldMap.contains(FieldMap.BOUNDS, uv, 3.5)
		and uv.distance_to(FieldMap.CAMP) >= CAMP_CLEAR
		and uv.distance_to(FieldMap.LAIR) > LAIR_CLEAR + 0.6
		and not _in_creep_center(uv, 0.5) and not _near_windmill(uv)
		and not _on_gate_lane(uv, 0.5))


func _add_plant(group: Dictionary, id: String, uv: Vector2) -> void:
	var pose := _transform_at(id, uv)
	# Trunks and centres can be clear while their canopy or mesh overhangs the approach.
	var radius := _prop_radii[id] * pose.basis.x.length()
	if _on_gate_lane(uv, radius):
		return
	for tower in FieldMap.WATCHTOWERS:
		if uv.distance_to(tower) < TOWER_SCENERY_CLEAR + radius:
			return
	_add_spot(group, id, pose)


func _populate(cell: Vector2i) -> Dictionary:
	# A separate seed per cell makes its contents independent of the route taken.
	rng.seed = hash(Vector3i(cell.x, cell.y, 14019))
	var group: Dictionary = _landmarks.get(cell, {}).duplicate(true)
	var corner := (Vector2(cell) - Vector2(0.5, 0.5)) * CELL_SIZE
	for z in 2:
		for x in 2:
			# Jitter within a 6 m patch keeps large trunks apart and paths open.
			var offset := Vector2(x, z) * 6.0 + Vector2(rng.randf_range(1.4, 4.6), rng.randf_range(1.4, 4.6))
			var uv := corner + offset
			var depth := 0.0 if FieldMap.contains(FieldMap.MEADOW, uv) else smoothstep(30.0, regions.rows[-1].outer, uv.length())
			if rng.randf() > lerpf(0.23, 0.54, depth) or not _can_plant(uv):
				continue
			var id: String
			if rng.randf() < lerpf(0.52, 0.78, depth):
				var trees: Dictionary = regions.rows[regions.index_at(uv)].trees
				var species: Array = trees.evergreen if rng.randf() < depth else trees.broadleaf
				id = species[rng.randi_range(0, species.size() - 1)]
			else:
				id = "rock_a" if rng.randf() < 0.34 else "rock_b"
			_add_plant(group, id, uv)
	for i in 3:
		var uv := corner + Vector2(rng.randf(), rng.randf()) * CELL_SIZE
		if _can_plant(uv):
			var id := ["grass", "bush", "flowers" if rng.randf() < 0.55 else "grass"][i] as String
			_add_plant(group, id, uv)
	for i in 5:
		var uv := corner + Vector2(rng.randf(), rng.randf()) * CELL_SIZE
		if _can_plant(uv):
			_add_plant(group, "meadow_tuft", uv)
	return group


func stream_at(hero_world: Vector3) -> void:
	_last_focus = hero_world
	var cell := _cell_of(FieldMap.local(FieldMap.camera_focus(hero_world)))
	if cell == _focus_cell:
		return
	_focus_cell = cell
	tree_occlusion.reset_stream()
	# Trees in front of the camera project upward into its view.
	var center := Vector2(cell) * CELL_SIZE + Vector2(0.0, 2.0)
	var next_cells: Dictionary[Vector2i, Dictionary] = {}
	var visible_spots := {}
	for y in range(-2, 3):
		for x in range(-2, 3):
			var key := cell + Vector2i(x, y)
			var samples: Dictionary = _cells[key] if _cells.has(key) else _populate(key)
			next_cells[key] = samples
			for id: String in samples:
				for tf: Transform3D in samples[id]:
					if absf(tf.origin.x - center.x) <= STREAM_HALF.x and absf(tf.origin.z - center.y) <= STREAM_HALF.y:
						_add_spot(visible_spots, id, tf)
	_cells = next_cells
	prop_tris = 0
	for node in prop_nodes:
		var id: String = node.get_meta("prop_id")
		var spots: Array = visible_spots.get(id, [])
		var multi := node.multimesh
		multi.instance_count = spots.size()
		var bounds := AABB()
		for i in spots.size():
			var tf: Transform3D = spots[i]
			multi.set_instance_transform(i, tf)
			var uv := Vector2(tf.origin.x, tf.origin.z)
			var tint := regions.tint(regions.index_at(uv), "props")
			if not regions.allows(uv) and FieldMap.contains(FieldMap.BOUNDS, uv):
				tint *= Vector3(0.75, 0.82, 0.78)
			multi.set_instance_color(i, Color(tint.x, tint.y, tint.z))
			var box := tf * multi.mesh.get_aabb()
			bounds = box if i == 0 else bounds.merge(box)
		node.custom_aabb = bounds.grow(0.35)
		node.visible = not spots.is_empty()
		node.set_meta("spots", spots)
		if id in TreeOcclusion.SPECIES:
			tree_occlusion.refresh(node, spots)
		prop_tris += _cost[id] * spots.size()

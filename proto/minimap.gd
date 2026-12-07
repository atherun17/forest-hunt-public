extends Control

const Chronicle := preload("res://ui/chronicle_skin.gd")

# Hero-centred radar. Coordinates are view-local metres (across, down), like the field.
const FieldMap := preload("res://field_map.gd")
const Regions := preload("res://story_regions.gd")
const TownArt := preload("res://town_art.gd")
const WaveHud := preload("res://wave_hud.gd")
const CAPTION := Color("#37291ef0")
const DEEP := Color("#162b28")
const FIELD_BG := Color("#35523b")
const FIELD_EDGE := Color("#5b7b59")
const STREET := Color("#9d8558")
const CREAM := Color("#fff4d8")
const GOLD := Color("#efc576")
const TEAL := Color("#63c2b0")
const RED := Color("#e2554c")
const PURPLE := Color("#b87ce6")
const WILD := Color("#bbba9d99")
const MAP_SIZE := Vector2(190, 116)
const MAP_TOP := 92.0
const MAP_RIGHT := 16.0
const PAD := 8.0
const RADAR_SPAN := 120.0
const TOWN_SPAN := 46.0
const NEXUS_INSET := 6.0
const MAX_FOE_DOTS := 96
const REDRAW_PERIOD := 0.1

var accum := 0.0
var aperture := Control.new()
var ink := Node2D.new()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	aperture.clip_contents = true
	aperture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(aperture)
	aperture.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	aperture.offset_left = -MAP_RIGHT - MAP_SIZE.x + PAD
	aperture.offset_right = -MAP_RIGHT - PAD
	aperture.offset_top = MAP_TOP + PAD
	aperture.offset_bottom = MAP_TOP + MAP_SIZE.y - PAD
	aperture.add_child(ink)
	ink.draw.connect(_draw_radar)


func hud() -> Control:
	return get_parent() as Control


func arena() -> Node:
	var p := hud()
	return p.game() if p != null and p.has_method("game") else null


func map_rect() -> Rect2:
	return Rect2(size.x - MAP_RIGHT - MAP_SIZE.x, MAP_TOP, MAP_SIZE.x, MAP_SIZE.y)


func live() -> bool:
	var p := hud()
	if p == null or not p.is_visible_in_tree() or p.panel != 0 or get_tree().paused:
		return false
	var g := arena()
	if g == null or g.get("hero") == null:
		return false
	return g.mode == g.Mode.PLAYING


func _process(delta: float) -> void:
	var active := live()
	if visible != active:
		visible = active
		if active:
			ink.queue_redraw()
	if not active:
		return
	accum += delta
	if accum >= REDRAW_PERIOD:
		accum = fmod(accum, REDRAW_PERIOD)
		ink.queue_redraw()


static func project_point(uv: Vector2, hero_uv: Vector2, inner: Rect2, span := RADAR_SPAN) -> Vector2:
	return inner.get_center() + (uv - hero_uv) * inner.size / span


# Intersect the ray toward home with the inset frame, retaining direction on diagonals.
static func nexus_marker(hero_uv: Vector2, inner: Rect2, span := RADAR_SPAN) -> Vector2:
	return _clamp_pin(project_point(FieldMap.CAMP, hero_uv, inner, span), inner)


static func _clamp_pin(point: Vector2, inner: Rect2) -> Vector2:
	var centre := inner.get_center()
	var offset := point - centre
	var half_size := inner.size * 0.5 - Vector2.ONE * NEXUS_INSET
	var scale_factor := maxf(1.0, maxf(absf(offset.x) / half_size.x, absf(offset.y) / half_size.y))
	return centre + offset / scale_factor


func _draw() -> void:
	var box := map_rect()
	draw_style_box(Chronicle.hud_plate(), box)
	draw_rect(box.grow(-PAD + 0.5), FIELD_EDGE, false, 1.0)


func _draw_radar() -> void:
	if not live():
		return
	var g := arena()
	var inner := Rect2(Vector2.ZERO, aperture.size)
	var hero_uv := FieldMap.local(g.hero.position)
	var span := RADAR_SPAN
	ink.draw_rect(inner, DEEP)
	var field := _project_rect(FieldMap.BOUNDS, hero_uv, inner, span)
	var meadow := _project_rect(FieldMap.MEADOW, hero_uv, inner, span)
	var next_story: bool = not g.regions.next_story_name_key.is_empty()
	ink.draw_rect(inner.intersection(meadow if next_story else field), FIELD_BG)
	if g.regions.count > 1:
		ink.draw_rect(meadow, Color(FIELD_EDGE, 0.75), false, 1.15)
	var boundary: PackedVector2Array = g.regions.frontier_path()
	if not boundary.is_empty():
		_draw_boundary(boundary, hero_uv, inner, span)
	_draw_town(g.town, hero_uv, inner, span)
	_draw_region_ring(FieldMap.SANCTUARY_RADIUS, hero_uv, inner, Color(TEAL, 0.58), span)
	for wt in FieldMap.WATCHTOWERS:
		var marker := project_point(wt, hero_uv, inner, span)
		if inner.has_point(marker):
			ink.draw_rect(Rect2(marker - Vector2(1.5, 1.5), Vector2(3, 3)), TEAL)
	_draw_camera_view(g.camera, hero_uv, inner, span)

	if g.mode == g.Mode.PLAYING:
		_draw_raid(g.waves, hero_uv, inner)
		_draw_foes(g, hero_uv, inner)
		_draw_hunting_grounds(g, hero_uv, inner, span)
		if g.companion_events.phase in ["signal", "trial"]:
			var signal_point := _clamp_pin(project_point(g.companion_events.site, hero_uv, inner), Rect2(inner.position, inner.size - Vector2(0, 18)))
			_diamond(signal_point, 5.0, DEEP)
			_diamond(signal_point, 3.5, TEAL)
		if g.hunt_trails != null and not g.hunt_complete:
			_draw_trails(g.hunt_trails, hero_uv, inner)
	_draw_nexus(g.camp, hero_uv, inner, span)
	var heading_world := Vector3(sin(float(g.heading)), 0.0, cos(float(g.heading)))
	var face := (FieldMap.local(heading_world) * inner.size).normalized()
	var centre := inner.get_center()
	ink.draw_line(centre, centre + face * 7.0, GOLD, 2.0, true)
	ink.draw_circle(centre, 3.2, CREAM)
	ink.draw_arc(centre, 3.5, 0, TAU, 14, DEEP, 1.0, true)
	var title: String = g.words.get_text("proper_nouns.village_brent" if hero_uv.length() <= FieldMap.SANCTUARY_RADIUS else g.regions.name_at(hero_uv))
	var font: Font = WaveHud.SANS
	if g.regions.near_story_frontier(hero_uv, 24.0):
		ink.draw_rect(Rect2(0, 0, inner.size.x, 18), CAPTION)
		ink.draw_string(font, Vector2(0, 13), g.words.get_text(Regions.NEXT_STORY_KEY),
			HORIZONTAL_ALIGNMENT_CENTER, inner.size.x, 13, GOLD)
	ink.draw_rect(Rect2(0, inner.end.y - 18, inner.size.x, 18), CAPTION)
	ink.draw_string(font, Vector2(0, inner.end.y - 4), title, HORIZONTAL_ALIGNMENT_CENTER, inner.size.x, 13, CREAM)


static func _project_rect(bounds: Rect2, hero_uv: Vector2, inner: Rect2, span := RADAR_SPAN) -> Rect2:
	return Rect2(project_point(bounds.position, hero_uv, inner, span), bounds.size * inner.size / span)


func _draw_town(town, hero_uv: Vector2, inner: Rect2, span: float) -> void:
	if town == null or town.map.is_empty() or hero_uv.length() > span + FieldMap.SANCTUARY_RADIUS:
		return
	var layout: Dictionary = town.map.ground
	var decor: Dictionary = town.map.decor
	var gate := FieldMap.RAID_GATE
	var into := FieldMap.CAMP.move_toward(gate, float(layout.raid_road_end))
	_draw_town_polygon(TownArt.road_outline(into, gate, float(layout.raid_road_half_width)), hero_uv, inner, span, STREET)
	_draw_town_polygon(TownArt.map_points(layout.square_outer_dust_light), hero_uv, inner, span, STREET)
	for road: Dictionary in layout.streets_dust_light:
		var a := Vector2(road.from[0], road.from[1])
		var b := Vector2(road.to[0], road.to[1])
		_draw_town_polygon(TownArt.road_outline(a, b, float(road.half_width)), hero_uv, inner, span, STREET)
	_draw_town_polygon(TownArt.map_points(layout.square_inner_dust), hero_uv, inner, span, STREET.darkened(0.18))
	_draw_town_polygon(TownArt.map_points(decor.field.polygon), hero_uv, inner, span, Color(decor.field.color))
	_draw_town_polygon(TownArt.map_points(town.map.river.channel), hero_uv, inner, span, Color("#53858a"))
	var bridge: Dictionary = decor.footbridge
	var bridge_shape := TownArt.road_outline(Vector2(bridge.x_from, bridge.y), Vector2(bridge.x_to, bridge.y), float(bridge.width) * 0.5)
	_draw_town_polygon(bridge_shape, hero_uv, inner, span, Color("#c4a875"))
	for site: Dictionary in town.map.places + decor.houses:
		if site.id == "hearth":
			continue
		var center := Vector2(site.position[0], site.position[1])
		var half_size := Vector2(site.size[0], site.size[1]) * 0.5
		var points := PackedVector2Array()
		for corner: Vector2 in [Vector2(-1,-1), Vector2(1,-1), Vector2(1,1), Vector2(-1,1)]:
			var uv := center + (corner * half_size).rotated(-deg_to_rad(float(site.yaw)))
			points.append(project_point(uv, hero_uv, inner, span))
		ink.draw_colored_polygon(points, Color(site.roof))
		points.append(points[0])
		ink.draw_polyline(points, GOLD if site.id == "guild" else Color("#d4ccb3"), 1.0, true)


func _draw_town_polygon(outline: PackedVector2Array, hero_uv: Vector2, inner: Rect2, span: float, color: Color) -> void:
	var points := PackedVector2Array()
	for uv in outline:
		points.append(project_point(uv, hero_uv, inner, span))
	ink.draw_colored_polygon(points, color)


func _draw_boundary(path: PackedVector2Array, hero_uv: Vector2, inner: Rect2, span: float) -> void:
	var points := PackedVector2Array()
	for uv in path:
		points.append(project_point(uv, hero_uv, inner, span))
	ink.draw_polyline(points, Color("#d6bc92"), 1.25, true)


func _draw_raid(waves, hero_uv: Vector2, inner: Rect2) -> void:
	var entry := _project_rect(FieldMap.RAID_ENTRY, hero_uv, inner)
	if inner.intersects(entry):
		ink.draw_rect(entry, Color(GOLD, 0.65), false, 1.2)
	var point := entry.get_center()
	if waves != null and waves.preview_active() and inner.has_point(point):
		var col := RED.lightened(0.15) if (Time.get_ticks_msec() / 240) % 2 == 0 else GOLD
		var inward := ((FieldMap.CAMP - FieldMap.RAID_GATE) * inner.size).normalized()
		var perp := inward.orthogonal()
		var tip := point + inward * 14.0
		ink.draw_circle(point, 4.6, col)
		ink.draw_line(point, tip, col, 1.8, true)
		ink.draw_colored_polygon(PackedVector2Array([tip, tip - inward * 7.0 + perp * 3.5, tip - inward * 7.0 - perp * 3.5]), col)


# Project the actual viewport onto the ground so phone aspect, boss zoom and the camera
# stopping short of the map edge are reflected in the rectangle.
func _draw_camera_view(camera: Camera3D, hero_uv: Vector2, inner: Rect2, span: float) -> void:
	var viewport_size := camera.get_viewport().get_visible_rect().size
	var corners := PackedVector2Array()
	for corner: Vector2 in [Vector2.ZERO, Vector2(viewport_size.x, 0), viewport_size, Vector2(0, viewport_size.y)]:
		var ground: Variant = Plane.PLANE_XZ.intersects_ray(camera.project_ray_origin(corner), camera.project_ray_normal(corner))
		if ground == null:
			return
		corners.append(project_point(FieldMap.local(ground), hero_uv, inner, span))
	corners.append(corners[0])
	ink.draw_polyline(corners, Color(CREAM, 0.26), 1.0, true)


func _draw_region_ring(radius: float, hero_uv: Vector2, inner: Rect2, color: Color, span: float) -> void:
	var centre_distance := hero_uv.distance_to(FieldMap.CAMP)
	if absf(centre_distance - radius) > span * 0.707107:
		return
	var points := PackedVector2Array()
	for step in 97:
		var uv := FieldMap.CAMP + Vector2.from_angle(TAU * step / 96.0) * radius
		points.append(project_point(uv, hero_uv, inner, span))
	ink.draw_polyline(points, color, 1.15, true)


func _draw_hunting_grounds(g: Node, hero_uv: Vector2, inner: Rect2, span: float) -> void:
	var en = g.enemies
	var usable := Rect2(inner.position, inner.size - Vector2(0, 18)).grow(-7.0)
	for index in FieldMap.CREEP_SPOTS.size():
		if index >= en.creep_opened.size() or not en.creep_opened[index]:
			continue
		var point := project_point(FieldMap.CREEP_SPOTS[index], hero_uv, inner, span)
		if not usable.has_point(point):
			continue
		var tier: int = FieldMap.creep_tier(index)
		var color := WaveHud.tier_color(tier)
		var remaining: float = en.creep_refill_left(index, g.elapsed)
		ink.draw_circle(point, 6.0, DEEP)
		if en.creep_due[index] >= 0.0:
			var progress := clampf(1.0 - remaining / float(FieldMap.creep_rules.respawn_sec), 0.0, 1.0)
			ink.draw_arc(point, 4.3, 0, TAU, 18, Color(CREAM, 0.52), 1.3, true)
			if progress > 0.001:
				ink.draw_arc(point, 4.3, -PI * 0.5, -PI * 0.5 + progress * TAU, 20, TEAL, 1.7, true)
		else:
			ink.draw_arc(point, 4.3, 0, TAU, 18, CREAM, 1.0, true)
			ink.draw_circle(point, 3.5, color)
		var age: float = g.elapsed - en.creep_opened_at[index]
		if en.creep_due[index] < 0.0 and age >= 0.0 and age < 4.5:
			var phase := fmod(age * 1.1, 1.0)
			ink.draw_arc(point, lerpf(4.0, 13.0, phase), 0, TAU, 16, Color(GOLD, (1.0 - phase) * 0.90), 1.6, true)
	var lair := project_point(FieldMap.LAIR, hero_uv, inner)
	if inner.has_point(lair):
		_diamond(lair, 5.4, Color(PURPLE, 0.32) if g.bosses.named_down else PURPLE)
	for index in FieldMap.CHIEF_DENS.size():
		if not g.regions.allows(FieldMap.CHIEF_DENS[index]):
			continue
		var point := project_point(FieldMap.CHIEF_DENS[index], hero_uv, inner)
		if inner.has_point(point):
			var available: bool = en.den_respawn_at(index) <= g.elapsed
			var color := GOLD if available else Color(GOLD, 0.42)
			_diamond(point, 6.2, color)
			_diamond(point, 3.1, DEEP)
			ink.draw_circle(point, 1.4, color)


func _diamond(point: Vector2, radius: float, color: Color) -> void:
	ink.draw_colored_polygon(PackedVector2Array([point + Vector2.UP * radius, point + Vector2.RIGHT * radius * 0.88,
		point + Vector2.DOWN * radius, point + Vector2.LEFT * radius * 0.88]), color)


static func prey_nest_marker(hunt, hero_uv: Vector2, inner: Rect2) -> Vector2:
	if not hunt.nest_revealed:
		return Vector2.INF
	var map_area := Rect2(inner.position, inner.size - Vector2(0, 18))
	return _clamp_pin(project_point(hunt.nest, hero_uv, inner), map_area)


func _draw_trails(hunt, hero_uv: Vector2, inner: Rect2) -> void:
	var map_area := Rect2(inner.position, inner.size - Vector2(0, 18))
	var site = hunt.active_site()
	if site != null:
		var point := _clamp_pin(project_point(site.uv, hero_uv, inner), map_area)
		ink.draw_circle(point, 3.9, DEEP)
		ink.draw_arc(point, 4.5, 0, TAU, 16, CREAM, 1.0, true)
		ink.draw_circle(point, 1.7, GOLD)
	var nest := prey_nest_marker(hunt, hero_uv, inner)
	if nest.is_finite():
		ink.draw_circle(nest, 7.0, DEEP)
		_diamond(nest, 6.7, GOLD)
		_diamond(nest, 3.6, RED)


func _draw_nexus(camp, hero_uv: Vector2, inner: Rect2, span: float) -> void:
	var actual := project_point(FieldMap.CAMP, hero_uv, inner, span)
	var mark := nexus_marker(hero_uv, inner, span)
	var under: bool = camp != null and camp.under_attack()
	var danger := RED if under else TEAL
	if under and (Time.get_ticks_msec() / 220) % 2 == 0:
		danger = danger.lightened(0.32)
	if camp != null and camp.is_down():
		danger = Color(RED, 0.5)
	if not inner.has_point(actual):
		# The outer tip touches the frame; the diamond identifies the Nexus.
		var direction := (actual - inner.get_center()).normalized()
		var side := direction.orthogonal() * 4.3
		ink.draw_colored_polygon(PackedVector2Array([mark + direction * 5.5, mark - direction * 2.0 + side, mark - direction * 2.0 - side]), danger)
		mark -= direction * 4.5
	_diamond(mark, 5.0, danger)
	_diamond(mark, 2.6, DEEP)
	if under and not camp.is_down():
		for index in 2:
			var phase := fmod(Time.get_ticks_msec() / 850.0 + index * 0.5, 1.0)
			ink.draw_arc(mark, lerpf(6.0, 20.0, phase), 0, TAU, 24, Color(RED, (1.0 - phase) * 0.9), 1.7, true)


func _draw_foes(g: Node, hero_uv: Vector2, inner: Rect2) -> void:
	var dots := 0
	for foe in g.pack:
		if not is_instance_valid(foe) or foe.hp <= 0.0 or g.bosses.owns(foe):
			continue
		var point := project_point(FieldMap.local(foe.position), hero_uv, inner)
		if not inner.has_point(point):
			continue
		if foe.den_chief:
			_diamond(point, 3.2, GOLD)
		elif foe.spawn_gate >= 0:
			ink.draw_circle(point, 1.65, RED)
		elif foe.wild:
			ink.draw_circle(point, 1.2, WILD)
		else:
			ink.draw_circle(point, 1.2, Color("#bf886e"))
		dots += 1
		if dots >= MAX_FOE_DOTS:
			break
	for boss in g.bosses.active:
		if not is_instance_valid(boss) or boss.hp <= 0:
			continue
		var point := project_point(FieldMap.local(boss.position), hero_uv, inner)
		if inner.has_point(point):
			var asleep: bool = boss.mood == &"sleep"
			ink.draw_circle(point, 3.2 if asleep else 4.5, Color(RED, 0.5) if asleep else RED)
			if not asleep:
				ink.draw_arc(point, 5.5, 0, TAU, 16, GOLD, 1.2, true)

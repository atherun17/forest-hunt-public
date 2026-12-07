extends SceneTree

const FieldMap := preload("res://field_map.gd")
const Clock := preload("res://day_clock.gd")
var checks := 0
var failures := 0


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	check(FieldMap.BOUNDS.size == Vector2(400, 400), "400 m square")
	check(FieldMap.BOUNDS.get_center().x > 0.0 and FieldMap.camp_world() == Vector3.ZERO, "hearth is west on the map and world origin")
	check(FieldMap.MEADOW == Rect2(-34, -48, 99, 107), "first region matches the free-access rectangle")
	var sites: Array[Vector2] = FieldMap.CREEP_SPOTS.slice(0, FieldMap.INNER_SPOT_COUNT)
	sites.append(FieldMap.LAIR)
	var outer: Array[Vector2] = FieldMap.CREEP_SPOTS.slice(FieldMap.INNER_SPOT_COUNT)
	outer.append_array(FieldMap.CHIEF_DENS)
	var counts := [0, 0, 0, 0, 0, 0]
	var prior_range := 0.0
	for i in FieldMap.CREEP_SPOTS.size():
		var spot := FieldMap.CREEP_SPOTS[i]
		var tier := FieldMap.creep_tier(i)
		counts[tier] += 1
		var r := spot.length()
		if i < FieldMap.INNER_SPOT_COUNT:
			check(FieldMap.contains(FieldMap.MEADOW, spot, 4.0) and not FieldMap.in_raid_lane(spot, 4.0), "meadow hunt fits away from the raid road")
			check(r >= prior_range and r >= 41.0 and r <= 88.0, "meadow distance increases with tier")
			prior_range = r
		elif tier == 4:
			check(r > 65 and r < 120, "tier 4 radius at spot %d" % i)
		else:
			check(r >= 120 and r <= 195, "tier 5 radius at spot %d" % i)
		check(FieldMap.contains(FieldMap.BOUNDS, spot, 4.0), "spawn offsets fit inside the shifted outer map")
	check(counts == [0, 2, 2, 2, 8, 8], "camp counts per tier")
	var deep := FieldMap.CHIEF_DENS.filter(func(den: Vector2): return den.length() >= 120 and den.length() <= 195)
	var middle := FieldMap.CHIEF_DENS.filter(func(den: Vector2): return den.length() > 65 and den.length() < 120)
	check(deep.size() == 2 and middle.size() == 1 and FieldMap.CHIEF_DENS.size() == 3, "two deep dens plus one reachable story chief")
	for spot in outer:
		check(not FieldMap.in_raid_lane(spot, 8.0), "outer hunt clear of raid lane at %s" % spot)
		for other in sites:
			check(spot.distance_to(other) >= 25.0, "outer hunts spaced apart: %s, %s" % [spot, other])
		sites.append(spot)
	var farthest := 0.0
	for angle in 360:
		for radius in range(65, 196, 5):
			var uv := Vector2.from_angle(deg_to_rad(angle)) * radius
			if not FieldMap.contains(FieldMap.BOUNDS, uv):
				continue
			var nearest := INF
			for hunt: Vector2 in sites:
				nearest = minf(nearest, uv.distance_to(hunt))
			farthest = maxf(farthest, nearest)
	print("r10_field hunting belt maximum sampled distance to a camp/den: %.1fm" % farthest)
	check(farthest <= 61, "no empty travel sector in the hunt belt")
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	root.add_child(camera)
	camera.current = true
	for screen: Vector2i in [Vector2i(1280, 720), Vector2i(2400, 1080)]:
		root.size = screen
		await process_frame
		var view := root.get_visible_rect().size
		for zoom: float in [Clock.RULES.day_clock.camera_height, Clock.RULES.day_clock.camera_wide_height]:
			camera.size = zoom
			for side: Vector2 in [Vector2(-1,-1), Vector2(-1,1), Vector2(1,-1), Vector2(1,1)]:
				var hero := FieldMap.clamp_world(FieldMap.world(FieldMap.CENTER + side * 240), FieldMap.HERO_MARGIN)
				check(FieldMap.local(hero).distance_to(FieldMap.CENTER + side * (200.0 - 0.6)) < 0.002, "hero stops at square boundary")
				var target := FieldMap.camera_focus(hero, view.aspect(), zoom) + Vector3.UP * FieldMap.FOCUS_HEIGHT
				camera.position = target + FieldMap.CAMERA_OFFSET
				camera.look_at(target)
				for corner: Vector2 in [Vector2.ZERO, Vector2(view.x,0), view, Vector2(0,view.y)]:
					var ground = Plane(Vector3.UP, 0).intersects_ray(camera.project_ray_origin(corner), camera.project_ray_normal(corner))
					check(ground != null and FieldMap.inside(ground), "visible ground outside forest at %s, %s, zoom %.1f" % [side, corner, zoom])
	camera.free()
	print("r10_field checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

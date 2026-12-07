extends SceneTree

# Combat HUD layout: panels stay clear of the touch circles at phone widths, and follow the safe-area inset.
const Arena := preload("res://game.gd")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")
var checks := 0
var fails := 0

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		push_error(message)

func _initialize() -> void:
	call_deferred("run")

func circle_box(center: Vector2, radius: float) -> Rect2:
	return Rect2(center - Vector2.ONE * radius, Vector2.ONE * radius * 2.0)

func run() -> void:
	var scratch := Scratch.create("r7-hud")
	Arena.launch_next_run = true
	var game := Arena.new()
	game.profile = Profile.new(scratch + "save.json")
	game.audio.playback_enabled = false
	root.add_child(game)
	game.set_physics_process(false)
	await process_frame
	await process_frame
	var hud: Control = game.hud
	var touch = game.touch_controls
	touch.live = true
	for width in [1280, 1480, 1600]:
		root.size = Vector2i(width, 720)
		await process_frame
		await process_frame
		check(is_equal_approx(hud.size.x, 720.0 * width / 720.0) and hud.size.y == 720.0, "HUD follows the %d viewport: %s" % [width, hud.size])
		var circles := [circle_box(touch._stick(), 62), circle_box(touch._sword(), 49), circle_box(touch._dash(), 36), circle_box(touch._pause(), 23)]
		var panels := {"hp": hud.hp_rect(), "clock": hud.clock_rect(), "kills": hud.kill_rect(), "skills": hud.slots_rect(), "level": hud.level_rect()}
		for child in hud.get_children():
			if child.has_method("call_rect"):
				panels["wave_call"] = child.call_rect()
			if child.has_method("recall_rect"):
				panels["recall"] = child.recall_rect()
			if child.has_method("map_rect"):
				panels["minimap"] = child.map_rect()
			if child.has_method("bar_rect"):
				panels["camp_bar"] = child.bar_rect()
			if child.has_method("sanctuary_rect"):
				panels["sanctuary"] = child.sanctuary_rect()
		# the stick's touch zone (r82) must be clear too
		circles.append(circle_box(touch._stick(), 82))
		for name in panels:
			var rect: Rect2 = panels[name]
			check(Rect2(Vector2.ZERO, hud.size).encloses(rect), "%s panel inside the screen at %d" % [name, width])
			for circle in circles:
				check(not rect.intersects(circle), "%s panel %s overlaps touch circle %s at %d" % [name, rect, circle, width])
		var names := panels.keys()
		for i in names.size():
			for j in range(i + 1, names.size()):
				check(not (panels[names[i]] as Rect2).intersects(panels[names[j]]), "%s and %s panels overlap at %d" % [names[i], names[j], width])
	root.size = Vector2i(1280, 720)
	await process_frame
	var before: float = hud.get_global_rect().position.x + hud.hp_rect().position.x
	hud.fit_safe_area(Vector4(60, 0, 40, 0))
	var after: float = hud.get_global_rect().position.x + hud.hp_rect().position.x
	check(is_equal_approx(after - before, 60.0), "HP panel moves right by the 60px inset: %f" % (after - before))
	var right: float = hud.get_global_rect().position.x + hud.kill_rect().end.x
	check(right <= 1280 - 40 - 23 * 2 - 6, "kill panel leaves the pause circle free with a right inset")
	hud.fit_safe_area(Vector4.ZERO)
	print("checks=%d failures=%d" % [checks, fails])
	game.free()
	Scratch.clear(scratch)
	quit(1 if fails else 0)

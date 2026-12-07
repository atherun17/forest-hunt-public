extends SceneTree

# Android safe area (notch): the inset maths, and that the HUD, touch buttons,
# town prompt and facility drawer still line up when the UI is inset.
const Arena := preload("res://game.gd")
const Profile := preload("res://village_profile.gd")
const SafeArea := preload("res://safe_area.gd")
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

func touch(index: int, at: Vector2, pressed := true) -> InputEventScreenTouch:
	var finger := InputEventScreenTouch.new()
	finger.index = index
	finger.position = at
	finger.pressed = pressed
	return finger

func run() -> void:
	# ---- maths: a 20:9 phone (2400x1080) on the expanded 1600x720 viewport, notch on the left
	var rect := SafeArea.viewport_safe_rect(Vector2(1600, 720), Vector2(2400, 1080), Rect2(90, 0, 2310, 1080))
	check(rect.position.is_equal_approx(Vector2(60, 0)) and rect.size.is_equal_approx(Vector2(1540, 720)), "safe rect scales from screen to viewport: %s" % rect)
	var pads := SafeArea.insets_from(Vector2(1600, 720), Vector2(2400, 1080), Rect2(90, 0, 2250, 1080))
	check(pads.is_equal_approx(Vector4(60, 0, 40, 0)), "insets left/right from a two-sided cutout: %s" % pads)
	check(SafeArea.viewport_safe_rect(Vector2(1280, 720), Vector2(1920, 1080), Rect2()) == Rect2(0, 0, 1280, 720), "empty safe area means the whole viewport")
	check(SafeArea.viewport_safe_rect(Vector2(1280, 720), Vector2.ZERO, Rect2(10, 10, 5, 5)) == Rect2(0, 0, 1280, 720), "unknown screen size means the whole viewport")
	rect = SafeArea.viewport_safe_rect(Vector2(1280, 720), Vector2(1920, 1080), Rect2(-50, -20, 4000, 4000))
	check(rect == Rect2(0, 0, 1280, 720), "a bogus safe area is clamped onto the screen: %s" % rect)

	# ---- game UI
	var scratch := Scratch.create("r6-safe")
	Arena.launch_next_run = true
	var game := Arena.new()
	game.profile = Profile.new(scratch + "save.json")
	game.audio.playback_enabled = false
	root.add_child(game)
	game.set_physics_process(false)
	await process_frame
	await process_frame
	var view: Vector2 = game.hud.get_viewport_rect().size
	var hud: Control = game.hud
	check(not SafeArea.is_mobile() and SafeArea.insets_for(hud) == Vector4.ZERO, "desktop has no insets")
	check(hud.get_global_rect() == Rect2(Vector2.ZERO, view), "desktop HUD still fills the screen")

	# simulated notch: 60 px left, 40 px right
	var notch := Vector4(60, 0, 40, 0)
	hud.fit_safe_area(notch)
	check(hud.get_global_rect() == Rect2(60, 0, view.x - 100, view.y), "HUD sits inside the safe area: %s" % hud.get_global_rect())
	check(hud.screens.get_global_rect() == Rect2(Vector2.ZERO, view), "modal shade still covers the whole screen")
	var mobile = game.touch_controls
	mobile.show()
	check(mobile.get_global_rect() == hud.get_global_rect(), "touch buttons move with the HUD")
	var sword: Vector2 = mobile.get_global_transform_with_canvas() * mobile._sword()
	var stick: Vector2 = mobile.get_global_transform_with_canvas() * mobile._stick()
	check(sword.x <= view.x - 40 - 49 and stick.x >= 60 + 62, "stick and sword buttons are drawn clear of the notch")
	mobile._input(touch(1, stick + Vector2(37, 0)))
	mobile._input(touch(2, sword))
	check(mobile.stick_finger == 1 and mobile.axis.x > 0.5 and absf(mobile.axis.y) < 0.01, "inset stick reads the push from where it is drawn")
	check(mobile.sword_finger == 2, "inset sword button takes the touch where it is drawn")
	mobile._input(touch(2, sword, false))
	mobile._input(touch(1, stick, false))
	check(mobile.contacts.is_empty() and mobile.axis == Vector2.ZERO, "inset touches release cleanly")
	game.blade.dash_buffer = false
	game.blade.dash_cooldown = 0.0
	var dash: Vector2 = mobile.get_global_transform_with_canvas() * mobile._dash()
	mobile._input(touch(3, dash))
	check(game.blade.dash_buffer, "inset dash button takes the touch where it is drawn")
	game.blade.dash_buffer = false
	mobile._input(touch(3, dash, false))
	# the old, un-inset spot of the dash button (right edge moved by 40) must not dash any more
	mobile._input(touch(4, view - Vector2(183, 166) + Vector2(40, 0)))
	check(not game.blade.dash_buffer, "the screen spot under the notch no longer fires dash")
	mobile._input(touch(4, Vector2.ZERO, false))
	mobile._reset()
	mobile.hide()
	hud.fit_safe_area(Vector4.ZERO)
	check(hud.get_global_rect() == Rect2(Vector2.ZERO, view) and hud.screens.get_global_rect() == Rect2(Vector2.ZERO, view), "insets reset to full screen")

	# Town signs stay world-anchored when the shared UI is inset.
	game.town.start(game.words, "guild")
	var before: Rect2 = game.town.sign_screen_rect("guild")
	hud.fit_safe_area(notch)
	check(game.town.sign_screen_rect("guild") == before, "The guild sign stays above its real building")
	hud.fit_safe_area(Vector4.ZERO)
	# ---- facility drawer keeps its width and moves off the right-hand notch
	game.hub.open_at(game.profile, game.words, "guild")
	await process_frame
	var width := 480.0 if view.x >= 1100 else maxf(400, view.x * 0.44)
	game.hub.fit_safe_area(Vector4(0, 0, 50, 0))
	var drawer: Rect2 = game.hub.get_global_rect()
	check(is_equal_approx(drawer.end.x, view.x - 50) and is_equal_approx(drawer.size.x, width) and is_equal_approx(drawer.size.y, view.y), "facility drawer clears the notch: %s" % drawer)
	game.hub.fit_safe_area(Vector4.ZERO)
	drawer = game.hub.get_global_rect()
	check(is_equal_approx(drawer.end.x, view.x) and is_equal_approx(drawer.size.x, width), "facility drawer back at the edge without a notch")
	game.hub.hide()

	game.free()
	Scratch.clear(scratch)
	print("R6 SAFE AREA checks=%d failures=%d" % [checks, fails])
	quit(1 if fails else 0)

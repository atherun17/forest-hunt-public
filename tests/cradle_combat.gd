extends SceneTree
## --script ../tests/cradle_combat.gd [-- <empty capture directory>]
const Demo := preload("res://prologue/cradle_rehearsal.gd")
const Trial := Demo.Trial
const Pack := Demo.Pack
const STEP := 1.0/60.0
var game: Demo
var contacts := {}
var order: Array[String] = []
var counts := {"trial":0,"spin":0,"core":0,"dogs":0}
var folder := ""
var failed := false
var missed_sweep := false
var tried_hidden := false
var miss_requested := false
var core_lines: Array[String] = []
var waited := false
var cut_wait := 0.0
var dog_wait := 0.0
var guard_wait := 0.0
var passed_at := -1


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	root.size = Vector2i(1280,720)
	root.content_scale_size = root.size
	if DisplayServer.get_name() != "headless" and not OS.get_cmdline_user_args().is_empty():
		folder = OS.get_cmdline_user_args()[0]
		if DirAccess.make_dir_recursive_absolute(folder) != OK:
			quit(2)
			return
	game = Demo.new()
	root.add_child(game)
	game.audio.playback_enabled = false
	game.pilot = true
	game.set_physics_process(false)
	game.trial.contact.connect(event)
	game.pack.contact.connect(event)
	game.trial.trial_finished.connect(func(): order.append("trial"))
	game.trial.wedge_broken.connect(func(): order.append("pin"))
	game.trial.power_cut_started.connect(func(): order.append("start"))
	game.trial.power_cut_finished.connect(func(): order.append("end"))
	game.pack.lina_pinned.connect(func(): order.append("pinned"))
	game.pack.pack_fled.connect(func(): order.append("fled"))
	var previous := ""
	for tick in 2900:
		var tr := game.trial
		var dogs := game.pack
		var state: String = Pack.Beat.keys()[dogs.beat] if game.outdoors else Trial.Beat.keys()[tr.beat]
		if state != previous:
			print(tick," ",state," hero=",game.hero.position)
			previous = state
		game.drive = Vector3.ZERO
		if not game.outdoors:
			trial_input()
		else:
			pack_input()
		game._physics_process(STEP)
		if tr.beat == Trial.Beat.LAST_ARM and game.since_signal > 0.98 and not game.subtitle.text.is_empty() and not game.subtitle.text in core_lines:
			core_lines.append(game.subtitle.text)
		var segment := "trial"
		if game.outdoors:
			segment = "dogs"
		elif tr.beat > Trial.Beat.LAST_ARM or (tr.beat == Trial.Beat.LAST_ARM and game.since_signal >= 1.0):
			segment = "core"
		elif tr.beat >= Trial.Beat.UNFOLD:
			segment = "spin"
		if tick % 2 == 0 and not folder.is_empty():
			await process_frame
			await RenderingServer.frame_post_draw
			var shot := root.get_texture().get_image()
			if shot.get_size() != Vector2i(1280,720) or shot.save_jpg(folder.path_join("%s-%04d.jpg" % [segment,counts[segment]]),0.88) != OK:
				failed = true
				break
			counts[segment] += 1
		if dogs.beat == Pack.Beat.CLEAR:
			if passed_at < 0:
				passed_at = tick
			if tick > passed_at + 24:
				break
	if order != ["trial","pin","start","end","pinned","fled"] or not missed_sweep or not tried_hidden or not waited or game.pack.hits != 1:
		failed = true
	if core_lines != ["어머니, 밑에 저거 빼면 팔도 멎죠?", "손대지 마! 그거 빠지면 집 불이 다 나가!"]:
		failed = true
	print("SL-679 ", "FAIL" if failed else "PASS", " order=", order," contact=", contacts," retries=",missed_sweep," closed_pin=",tried_hidden," waited=",waited," frames=",counts)
	game.free()
	quit(1 if failed else 0)


func event(kind: StringName, _dir: Vector3, _hold: float, _kick: float) -> void:
	contacts[kind] = contacts.get(kind,0) + 1


func walk(to: Vector3, tolerance := 0.12) -> bool:
	var delta := (to-game.hero.position).slide(Vector3.UP)
	game.drive = delta.normalized() if delta.length() > tolerance else Vector3.ZERO
	return delta.length() <= tolerance


func attack(target: Vector3) -> void:
	game.drive = (target - game.hero.position).slide(Vector3.UP).normalized()
	game.request_attack()


func trial_input() -> void:
	var tr := game.trial
	match tr.beat:
		Trial.Beat.READY:
			if contacts.get(&"cushion",0) > 0 and tr.age >= 0.71 and game.dash_cd == 0:
				game.drive = Vector3.BACK
				game.queued_dash = true
		Trial.Beat.BACK:
			var aim := tr.art.pad.global_position
			if walk(aim - tr.line * 0.51 + Vector3.BACK * 0.68,0.45):
				attack(aim)
		Trial.Beat.SET_ARM:
			walk(Vector3(1.5,0,1.65))
		Trial.Beat.WIND:
			if contacts.get(&"cushion",0) >= 2 and tr.age >= 0.68 and game.dash_cd == 0:
				missed_sweep = true
				game.drive = game.hero.position.normalized()
				game.queued_dash = true
		Trial.Beat.PASSED:
			walk(Vector3(1.48,0,-1.42))
		Trial.Beat.UNFOLD, Trial.Beat.SPIN:
			if game.hero.position.z < 0.8:
				walk(Vector3(1.50,0,1.16))
			else:
				walk(Vector3(-0.61,0,1.48))
			# Swing as the near-side cover closes. The blade's real contact marker
			# arrives too late; the next near-side reversal has to expose it again.
			if not miss_requested and tr.spin_age >= Trial.TURN*2.0+0.16:
				attack(tr.art.pin.global_position)
				miss_requested = true
			elif miss_requested and not tried_hidden and game.strike_left > 0.0 and game.strike_left < 0.23 and not tr.pin_open:
				tried_hidden = true
			elif tried_hidden and tr.spin_age > Trial.TURN*3.6 and tr.art.pin.visible and cos(tr.spin_age/Trial.TURN*PI) > 0.88:
				attack(tr.art.pin.global_position)
		Trial.Beat.LAST_ARM:
			var core := tr.art.core.global_position
			if walk(Vector3(-0.65,0,1.76),0.19):
				if not tr.armed and tr.manual_strike((core-game.hero.position).normalized()):
					failed = true
				if tr.armed:
					if not waited and tr.manual_strike((core-game.hero.position).normalized(),false):
						failed = true # A swing pressed before the warning cannot commit on a later frame.
					cut_wait += STEP
					if cut_wait > 1.35:
						waited = true
						attack(core)


func pack_input() -> void:
	var pack := game.pack
	match pack.beat:
		Pack.Beat.CIRCLE:
			walk(pack.to_global(Vector3(-1.25,0,-0.15)))
		Pack.Beat.WARN:
			if pack.age > 0.72 and game.dash_cd == 0:
				game.drive = pack.global_basis * Vector3.UP.cross(pack.direction).normalized()
				game.queued_dash = true
		Pack.Beat.RECOVER:
			if walk(pack.dogs[0].global_position,1.15):
				attack(pack.dogs[0].global_position)
		Pack.Beat.BLOCK:
			dog_wait += STEP
			if dog_wait > 0.75:
				var flank := pack.dogs[1].position
				var point := flank.lerp(Pack.ROCK,0.44)
				if not pack.guarding:
					walk(pack.to_global(point),0.02)
				else:
					guard_wait += STEP
					if guard_wait > 0.40:
						walk(pack.to_global(flank),0.02)

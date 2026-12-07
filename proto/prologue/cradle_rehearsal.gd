extends Node3D
## Keyboard/controller rehearsal of the combat beats, independent of campaign saves.
const Trial := preload("res://prologue/cradle_trial.gd")
const Pack := preload("res://prologue/cradle_pack.gd")
const Field := preload("res://field_map.gd")
const Profile := preload("res://village_profile.gd")
const Trail := preload("res://sword_trail.gd")
const Timing := preload("res://mb/action_timing.gd")
const CUES := {&"pad": "hit.generic", &"pin": "hit.cracked_stonekin", &"core": "hit.cracked_stonekin", &"wolf": "hit.briar_wolf", &"cushion": "hit.generic", &"knife": "hit.generic", &"rush": "hit.generic"}
var backdrop := preload("res://prologue/cradle_rehearsal_set.gd").new()
var trial := Trial.new()
var pack := Pack.new()
var hero := Node3D.new()
var figure := preload("res://actors.gd").hero()
var motion := preload("res://art/hero_motion.gd").new()
var trail := Trail.new()
var rig := CameraRig.new()
var camera := Camera3D.new()
var lina := Node3D.new()
var audio := preload("res://act_audio.gd").new()
var subtitle := Label.new()
var line_left := 0.0
var blade: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/manual_blade.json"))
var swing: Dictionary
var facing := Vector3.LEFT
var dash_dir := Vector3.ZERO
var dash_time := 0.0
var dash_cd := 0.0
var strike_left := 0.0
var stop := 0.0
var elapsed := 0.0
var since_signal := 0.0
var dark := 0.0
var queued_attack := false
var queued_core_press := false
var core_swing := false
var queued_dash := false
var zoom := Profile.DEFAULT_CAMERA_DISTANCE
var pilot := false
var drive := Vector3.ZERO
var outdoors := false
var flinched := false
var warning_spoken := false


func _ready() -> void:
	add_child(backdrop)
	add_child(trial)
	add_child(pack)
	add_child(hero)
	hero.add_child(figure)
	hero.position = Vector3(0.24,0,1.65)
	figure.rotation.y = -PI/2
	motion.bind_figure(figure)
	motion.equip_weapon("sword")
	add_child(trail)
	trail.bind(figure)
	add_child(lina)
	Pack.Motion.mount(lina,"lina")
	lina.position = Vector3(0.6,0,-3.46)
	add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.make_current()
	rig.bind(camera)
	_frame(1.0)
	add_child(audio)
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(subtitle)
	subtitle.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	subtitle.offset_top = -84
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_override("font",preload("res://art/serif.ttf"))
	subtitle.add_theme_font_size_override("font_size",26)
	subtitle.add_theme_color_override("font_color",Color("fff1ce"))
	subtitle.add_theme_color_override("font_outline_color",Color("2c302f"))
	subtitle.add_theme_constant_override("outline_size",5)
	trial.contact.connect(_contact)
	pack.contact.connect(_contact)
	trial.trial_finished.connect(func(): _say("보셨죠?", 1.25); since_signal = 0)
	trial.partition_struck.connect(func(): backdrop.rattle = 0.22)
	trial.wedge_broken.connect(func(): since_signal = 0)
	trial.power_cut_finished.connect(func(): _say("너 아까 손 짚었지? 손 좀 보…….", 1.5); since_signal = 0)
	pack.pack_fled.connect(func(): _say("제가 나오길 잘했죠?", 2.3))
	trial.start_trial(hero)
	_say("……그래, 어디 보자. 독립 시험이야.", 1.95)


func _say(words: String, seconds: float) -> void:
	subtitle.text = words
	line_left = seconds


func _contact(kind: StringName, dir: Vector3, duration: float, kick: float) -> void:
	stop = duration
	rig.impact(dir,kick,0.16)
	audio.play_event(CUES[kind])


func _frame(dt: float) -> void:
	var framing: Dictionary = Profile.Waves.rules.day_clock
	camera.size = lerpf(framing.camera_close_height,framing.camera_hunt_far_height,zoom)
	var target := hero.position * 0.70 + Field.CAMERA_OFFSET + Vector3.UP * Field.FOCUS_HEIGHT
	rig.follow(dt,target)
	camera.look_at(camera.position - Field.CAMERA_OFFSET)
	rig.step(dt)


func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("attack"):
		request_attack()
	if e.is_action_pressed("dash"):
		queued_dash = true
	if e.is_action_pressed("zoom_view"):
		zoom = 1.0 - zoom if zoom != 0.5 else 0.0


func request_attack() -> void:
	queued_core_press = not outdoors and trial.core_press_allowed()
	queued_attack = true


func _physics_process(dt: float) -> void:
	_frame(dt)
	if stop > 0:
		stop = maxf(0,stop-dt)
		return
	elapsed += dt
	since_signal += dt
	line_left -= dt
	if line_left <= 0:
		subtitle.text = ""
	if not pilot:
		drive = Field.world(Input.get_vector("west","east","north","south"))
	var before := hero.position
	dash_cd = maxf(0,dash_cd-dt)
	if dash_time <= 0 and strike_left <= 0:
		if drive.length_squared() > 0.002:
			facing = drive.normalized()
		figure.rotation.y = atan2(facing.x,facing.z)
		if queued_dash and dash_cd <= 0:
			dash_dir = facing
			dash_time = blade.dash_duration_sec
			dash_cd = blade.dash_cooldown_sec
			motion.dash()
			audio.play_event("movement.dash")
		elif queued_attack:
			core_swing = queued_core_press
			var cut := 2 if core_swing else 0
			var action := Timing.basic_action(blade, blade.basic_weapons.sword, cut)
			# The rising blade meets the exposed key above the normal waist-high cut.
			var sample := 0.252 if trial.beat == Trial.Beat.SPIN else float(action.release_source_sec)
			swing = Timing.from_motion(action, sample, 1.0)
			strike_left = swing.recovery
			motion.strike(cut + 1,swing)
			audio.play_event("basic.sword_swing", {"stage":cut+1})
	queued_dash = false
	queued_attack = false
	var dashing := dash_time > 0.0
	var at_marker := false
	var pose_dt := dt
	if dashing:
		var prev := dash_time / float(blade.dash_duration_sec)
		dash_time = maxf(0.0,dash_time-dt)
		var next := dash_time / float(blade.dash_duration_sec)
		hero.position += dash_dir * float(blade.dash_distance_m) * (pow(prev,blade.dash_ease_power) - pow(next,blade.dash_ease_power))
	elif strike_left > 0:
		var marker := float(swing.recovery) - float(swing.windup)
		var prev := strike_left
		strike_left = maxf(0,strike_left-dt)
		if prev > marker and strike_left <= marker:
			at_marker = true
			pose_dt = maxf(0, float(swing.windup) - motion.sword_age)
	else:
		hero.position += drive.limit_length() * 4.6 * dt
	hero.position = hero.position.clamp(Vector3(-6.4,0,-4.4 if outdoors else -2.36), Vector3(6.4,0,5.4))
	if not outdoors and hero.position.length() < 0.70:
		hero.position = (before if hero.position.is_zero_approx() else hero.position).normalized() * 0.70
	motion.step(pose_dt, not before.is_equal_approx(hero.position), 1.60 if dashing else 1.0)
	if at_marker:
		if outdoors:
			pack.manual_strike(facing)
		else:
			trial.manual_strike(facing,core_swing)
		if stop <= 0 and pose_dt < dt:
			motion.step(dt-pose_dt, false)
	trail.step(dt,motion.trail_active())
	if stop > 0:
		return # Hold the contact pose and the newly opened fracture together.
	if outdoors:
		pack.step(dt,dashing)
		return
	trial.step(dt,dashing)
	if trial.beat == Trial.Beat.PASSED and since_signal > 1.5 and hero.position.distance_to(lina.position) < 3.8:
		_say("두 팔 다 펴! 이번엔 쉬지 말고 돌려!",1.45)
		trial.start_overload()
	elif trial.beat == Trial.Beat.SPIN:
		if not flinched and trial.spin_age > 0.85:
			flinched = true
			_say("멈춰!", 0.78)
			motion.play_reaction(&"hit")
			trial.protect_flinch()
		elif flinched and trial.spin_age > 1.82 and trial.spin_age-dt <= 1.82:
			_say("팔 접히는 데요! 하얀 쐐기 튀어나오면 그걸 쳐요!",2.4)
	elif trial.beat == Trial.Beat.LAST_ARM:
		if since_signal >= 1.0 and since_signal-dt < 1.0:
			_say("어머니, 밑에 저거 빼면 팔도 멎죠?", 1.85)
		elif since_signal >= 2.85 and not warning_spoken:
			warning_spoken = true
			_say("손대지 마! 그거 빠지면 집 불이 다 나가!", 2.1)
		elif warning_spoken and line_left <= 0.0:
			trial.enable_core_strike()
	elif trial.beat == Trial.Beat.DARK:
		dark = minf(1,dark+dt*2.4)
		if since_signal > 2.2:
			start_outside()
	backdrop.step(dt,dark)


func start_outside() -> void:
	outdoors = true
	trial.hide()
	backdrop.outside()
	pack.rotation.y = backdrop.PATH_YAW
	hero.position = pack.to_global(Vector3(1.2,0,-2.84))
	pack.start_pack(hero,lina)
	_say("저는 저 위로 가야 돼요. 여기서 기다려요, 제가 쫓아갈게요!",2.0)

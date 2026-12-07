extends Node3D

signal completed
signal encounter_started(id: String)
signal encounter_finished(id: String)
signal manual_strike(at: Vector3, facing: Vector3)
signal dodged(direction: Vector3)
signal cue(id: String)
signal visual_beat(id: String)

const Stage := preload("res://prologue/stage.gd")
const Presentation := preload("res://prologue/presentation.gd")
const Figures := preload("res://actors.gd")
const Field := preload("res://field_map.gd")
const Waves := preload("res://waves.gd")
const Profile := preload("res://village_profile.gd")
const Trial := preload("res://prologue/cradle_trial.gd")
const Pack := preload("res://prologue/cradle_pack.gd")
const Chief := preload("res://prologue/cradle_chief.gd")
const ChiefHud := preload("res://prologue/chief_hud.gd")
const Vfx := preload("res://prologue/cradle_vfx.gd")
const Ward := preload("res://town_landmarks.gd")
const CHAPTERS := [
	preload("chapters/meal.gd"),
	preload("chapters/meeting.gd"),
	preload("chapters/names.gd"),
	preload("chapters/trial.gd"),
	preload("chapters/overload.gd"),
	preload("chapters/core.gd"),
	preload("chapters/wrist.gd"),
	preload("chapters/hounds.gd"),
	preload("chapters/tracks.gd"),
]
const HIT_SOUND := {&"pad": "hit.generic", &"pin": "hit.cracked_stonekin", &"core": "hit.cracked_stonekin", &"wolf": "hit.briar_wolf", &"chief": "hit.briar_wolf", &"chief_horn": "hit.cracked_stonekin", &"cushion": "hit.generic", &"knife": "hit.generic", &"rush": "hit.generic"}
const PACK_AT := Stage.PACK_AT
const STILL := "res://assets/story/cradle_first_meeting.webp"
var story: Array = CHAPTERS.map(func(script): return script.BEATS)
var start_chapter := 1
var blade: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/manual_blade.json"))
var crosscut: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/mb_c17_weapons.json")).cards.crosscut
var crosscut_granted := false
var crosscut_cd := 0.0
var crosscut_swing := false
var crosscut_press_open := false
var crosscut_action: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/mb_c17_weapons.json")).weapons.sword.actions.direction
var strike_timing: Dictionary
var max_hp: float = JSON.parse_string(FileAccess.get_file_as_string("res://data/run.json")).player_defaults.max_hp
var hp := max_hp
var speed: float = JSON.parse_string(FileAccess.get_file_as_string("res://data/run.json")).player_defaults.move_speed_mps
var stage := Stage.new()
var camera := Camera3D.new()
var hero := Node3D.new()
var figure := Figures.hero()
var motion := preload("res://art/hero_motion.gd").new()
var audio := preload("res://act_audio.gd").new()
var cradle_audio := preload("res://prologue/cradle_audio.gd").new()
var trail := preload("res://sword_trail.gd").new()
var presentation := Presentation.new()
var growth := preload("res://prologue/growth.gd").new()
var lesson_marks := preload("res://prologue/tutorial_marks.gd").new()
var taught_move := false
var player_name := "예준"
var camera_distance := Profile.DEFAULT_CAMERA_DISTANCE
var chapter := 0
var beat := -1
var age := 0.0
var duration := 0.0
var mode := ""
var target := ""
var line := ""
var armed := false
var strike_left := 0.0
# The first rising cut crosses the body at this point in its active phase.
const CUT_CONTACT := 5.0/60.0
const CUT_LIFT := 5.0/30.0
const CUT_LOWER := .14
const CUT_SETTLE := .12
var cut_release_age := -1.0
var cut_joints := PackedInt32Array()
var cut_from: Array[Quaternion] = []
var cut_to: Array[Quaternion] = []
var cut_guard: Array[Quaternion] = []
var strike_mark: Node3D
var strike_surface := Vector3.ZERO
var cut_pending := false
var pad_recoil := Vector3.ZERO
var pad_fx := preload("res://fx/cradle/pad.tscn").instantiate()
var pin_fx := preload("res://fx/cradle/wedge.tscn").instantiate()
var core_fx := preload("res://fx/cradle/core.tscn").instantiate()
var dash_left := 0.0
var dash_cooldown := 0.0
var dash_dir := Vector3.ZERO
var facing := Vector3.FORWARD
var focus := Vector3.ZERO
var pad_input := false
var trial_dodged := false
var hit_goal := ""
var encounter_claimed := false
var queued: Array[StringName] = []
var step_time := 0.0
var step_audio := AudioStreamPlayer.new()
var seated := false
var skeleton: Skeleton3D
var trial := Trial.new()
var pack := Pack.new()
var gate_raid := preload("res://prologue/gate_raid_scene.gd").new()
var chief := Chief.new()
var chief_hud := ChiefHud.new()
var tutorial_artifact := {}
var vfx := Vfx.new()
var rig := CameraRig.new()
var stop := 0.0
var pressed_core := false
var happened := {}
var reach := 0.0
var rise := 0.0
var filled := false
var reach_from := Vector3.ZERO
var impact_time := 0.0
var impact_at := Vector3.ZERO
var impact_dust: Array[Sprite3D] = []
const USE_REACH := 1.40
const BARRIER_X := 24.15
# The full wolf silhouette, including muzzle, reaches ~0.79m from its pivot.
const DOG_RADIUS := 0.83
const HUMAN_RADIUS := 0.43
const TRIAL_EDGE := 21.05
var impact_kind: StringName = &""
const DAGGER_SCALE := Vector3(.82,.91,.82)
const DAGGER_AIR_TIME := .74
# The existing blade mesh has its origin above the middle of the handle.
const DAGGER_GRIP_OFFSET := .065
const WRIST_HOLD := .22
const WRIST_LOWER := .76
var lina_dagger: Node3D
# 0 hidden, 1 attacking, 2 airborne, 3 grounded, 4 collected.
var dagger_state := 0
var pickup_stance := Vector3.ZERO
var pickup_forward := Vector3.ZERO
var pickup_age := -1.0
var inspect_age := -1.0
var pickup_path: Array[Vector3] = []
var pickup_hero_goal := Vector3.ZERO
var pickup_side := Vector3.ZERO
const PICKUP_CONTACT := .50
const PICKUP_END := 1.75
var lina_rig: Skeleton3D
var dagger_age := 0.0
var dagger_from := Vector3.ZERO
var dagger_to := Vector3.ZERO
var dagger_start_basis := Basis.IDENTITY
var dagger_end_basis := Basis.IDENTITY
var wrist_lower_age := -1.0
var wrist_raised := {}
const HERO_CLEARANCE := 0.85
const CARRIER_CLEARANCE := 0.95


func _ready() -> void:
	add_child(stage); add_child(hero); hero.add_child(figure)
	hero.position = stage.mark("seat")+Vector3(.89,0,.45)
	motion.bind_figure(figure); _arm(false)
	skeleton = figure.find_child("Skeleton3D",true,false) as Skeleton3D
	trail.bind(figure); add_child(trail)
	if trail.hand>=0:
		var sword := figure.find_child("Warrior_Sword",true,false) as MeshInstance3D
		if not sword: sword=figure.find_child("RuneSword",true,false) as MeshInstance3D
		if sword: stage.bind_practice_sword(sword,skeleton.get_bone_global_rest(trail.hand),trail.tip_local)
	lina_rig=stage.lina.find_child("Skeleton3D",true,false) as Skeleton3D
	add_child(audio)
	audio.set_process(false) # The first outing has no field combat music loop.
	step_audio.stream = preload("res://assets/sfx/sfx_footstep_stone.ogg")
	step_audio.bus = &"SFX"; step_audio.volume_db = -17; add_child(step_audio)
	add_child(camera); camera.projection = Camera3D.PROJECTION_ORTHOGONAL; camera.make_current()
	rig.bind(camera)
	_build_combat()
	var layer := CanvasLayer.new(); add_child(layer); layer.add_child(presentation)
	presentation.add_child(chief_hud)
	chief_hud.chief = chief
	add_child(chief)
	chief.cleared.connect(_happen.bind("red_horn_chief"))
	chief.defeated.connect(growth.boss_defeated)
	chief.contact.connect(_contact)
	chief.artifact_granted.connect(_grant_chief_artifact)
	story[7] = story[7].slice(0, 1) + [{"encounter": "growth"}] + story[7].slice(1)
	growth.bind(self, layer)
	if start_chapter >= 9:
		growth.restore_practice_loadout()
	presentation.advance_requested.connect(_advance)
	presentation.action_requested.connect(func(action: StringName): queued.append(action))
	cue.connect(stage.enter_cue)
	add_child(cradle_audio)
	cradle_audio.start(skeleton, audio.playback_enabled, start_chapter < 7)
	cue.connect(cradle_audio.cue)
	cue.connect(func(id: String):
		if id in ["column","hounds"] and audio.playback_enabled and not cradle_audio.silent:
			cradle_audio.wolf_cry())
	chapter = start_chapter - 1
	taught_move = chapter > 0
	if chapter > 0:
		# Only settle tweens created while installing the chapter entrances.
		var existing := get_tree().get_processed_tweens()
		for index in range(1, start_chapter):
			CHAPTERS[index].restore_entrance(self)
			for tween in get_tree().get_processed_tweens():
				if tween not in existing and tween.is_valid():
					tween.custom_step(20.0)
		stop = 0
	if start_chapter>=5: crosscut_granted = true
	if start_chapter>=7: hp = max_hp-8.0
	focus = hero.position + Vector3.UP * Field.FOCUS_HEIGHT
	_next()
	_camera(2.0 if chapter > 0 else 1.0)


func place_hero(anchor: String, offset: Vector2, direction: Vector2) -> void:
	hero.position = _beside(anchor, offset)
	facing = Vector3(direction.x, 0, direction.y).normalized()
	figure.rotation.y = atan2(facing.x, facing.z)


func place_lina(anchor: String, offset: Vector2, yaw: float) -> void:
	stage.lina.position = _beside(anchor, offset)
	stage.lina.rotation.y = yaw


func _beside(anchor: String, offset: Vector2) -> Vector3:
	var point := stage.mark(anchor) + Vector3(offset.x, 0, offset.y)
	point.y = stage.ground(point.x)
	return point


func _build_combat() -> void:
	# The pillar trial, the wedge and the core are one real machine from #686. #682 paints its light.
	stage.add_child(trial); trial.position = Vector3(19.4,0,-.55)
	trial.constrain_actor = stage.wall_move
	trial.add_child(lesson_marks)
	trial.tutorial_skill_only = true
	# Park the courier on the open aisle before the first charge.
	trial.art.carrier.position=Vector3(.8,0,-1.95)
	# Register only the scenery, never the practice actors.
	for mesh in trial.art.trainer_meshes():
		stage.arch_visibility.add_practice_mesh(mesh)
	for node in stage.barrier.find_children("*", "MeshInstance3D", true, false):
		stage.arch_visibility.add_practice_mesh(node, .08)
	for node in stage.hall.get_node("TrainingPillar").find_children("*", "MeshInstance3D", true, false):
		stage.arch_visibility.add_practice_mesh(node)
	# Pillar and broken decision plate are separate pieces of the machine.
	# Keep the footprints and the fallen arm lane from the trial collision rig.
	stage.walls.add_box(trial,Vector3(0,.708,0),Vector3(.90,1.416,.90),"trial pillar")
	stage.walls.add_box(trial,Vector3(.24,.10,.98),Vector3(.99,.20,1.287),"decision plate")
	stage.walls.add_box(trial.fallen_collision,Vector3(0,0,1.53),Vector3(.72,.55,2.90),"fallen trial arm",true)
	stage.add_child(pack)
	add_child(gate_raid)
	pack.position = PACK_AT+Vector3.UP*stage.ground(PACK_AT.x)
	pack.basis = Basis(Vector3.BACK,-atan(.105))*Basis(Vector3.UP,PI*.5)
	stage.place_pin_rock(pack.to_global(pack.ROCK),pack.global_basis*Vector3.BACK,HUMAN_RADIUS)
	# The combat node retains its original prop and state. Only this host
	# presents the visible dagger, independently of a scaled animated hand.
	stage.lina_motion.set_dagger_state(CompanionMotion.DaggerState.IN_SHEATH)
	lina_dagger=preload("res://assets/models/valen-sword.glb").instantiate() as Node3D
	stage.add_child(lina_dagger)
	lina_dagger.hide()
	var lamp := MeshInstance3D.new(); var lit := StandardMaterial3D.new()
	lamp.mesh = Ward.ward_crystal()
	lit.albedo_color = Color("a6d8dd"); lit.emission_enabled = true; lit.emission = Color("88c4cf")
	lamp.material_override = lit
	trial.art.carrier.add_child(lamp); lamp.position.y = 1.15; lamp.scale = Vector3(.32,.24,.32)
	# A short world-space burst at the actual contact, not a UI decoration.
	for i in 9:
		var puff := Sprite3D.new()
		puff.texture = preload("res://art/combat_library/particles/rush_dust.png")
		puff.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		puff.shaded = false
		puff.pixel_size = (0.24 + 0.045*i)/puff.texture.get_width()
		stage.add_child(puff)
		puff.hide()
		impact_dust.append(puff)
	stage.add_child(vfx)
	for effect: Node3D in [pad_fx,pin_fx,core_fx]: stage.add_child(effect)
	pad_fx.pad_skin = trial.art.pad.get_child(0)
	var room := {&"arch":_marker(stage,Vector3(14.36,1.60,2.09)), &"ceiling":_marker(stage,Vector3(14.36,2.60,1.78)),
		&"wall_foot":_marker(stage,Vector3(14.66,.028,2.09)), &"barrier":stage.barrier,
		&"crack_at":_marker(stage.barrier,Vector3(.063,.22,.04),PI*.5), &"latch":stage.gate.get_child(2),
		&"helper_lamp":lamp, &"stage_lowers_barrier":true, &"latch_delay":1.12}
	vfx.bind_trial_hall(room,trial,figure,camera)
	cue.connect(vfx.play_cue)
	vfx.impact_hold.connect(func(seconds: float): stop = maxf(stop,seconds))
	vfx.bracelet_filled.connect(func(): filled = true)
	trial.contact.connect(_contact); pack.contact.connect(_contact)
	trial.trial_finished.connect(_finish_trial)
	trial.wedge_broken.connect(_happen.bind("wedge"))
	trial.core_freed.connect(_happen.bind("core"))
	pack.pack_fled.connect(_happen.bind("hounds"))
	encounter_started.connect(_open_encounter)


func _marker(parent: Node3D, at: Vector3, yaw := 0.0) -> Node3D:
	var node := Marker3D.new()
	parent.add_child(node); node.position = at; node.rotation.y = yaw
	return node


func _finish_trial() -> void:
	# The three practice bodies are now stationary hall obstacles. Register
	# their footprints with the shared wall router so the next walk can go around them.
	if trial.practice_done:
		for i in trial.art.practice_actors.size():
			stage.walls.add_box(trial.art.practice_actors[i],Vector3(0,.5,0),Vector3(1.22,1.0,1.22),"parked training body %d"%i)
		stage.walls.routes.clear()
	_happen("trial")


func _contact(kind: StringName, direction: Vector3, seconds: float, kick: float) -> void:
	var emphatic := kind in [&"pad",&"pin",&"core",&"wolf",&"knife",&"chief",&"chief_horn"]
	if kind in [&"pad",&"pin",&"core",&"wolf"]:
		_hold_cut()
	stop = maxf(stop,maxf(seconds,0.13) if emphatic else seconds)
	rig.impact(direction,kick*1.35 if emphatic else kick,.20)
	if not cradle_audio.contact(kind) and not cradle_audio.silent:
		audio.play_event(HIT_SOUND.get(kind,"hit.generic"))
	if kind == &"cushion" and trial.practice and mode == "encounter" and target == "trial":
		# A missed dodge interrupts the swing or dash and shows the authored
		# hero hit pose in addition to the physical displacement.
		strike_left = 0.0
		dash_left = 0.0
		queued.clear()
		motion.cancel_strike(false)
		motion.play_reaction(&"hit")
	match kind:
		&"pad":
			impact_at = strike_surface
			pad_fx.play(impact_at,-direction)
			pad_recoil = direction.slide(Vector3.UP).normalized()*.42
		&"pin":
			impact_at = strike_surface
			pin_fx.play(impact_at,-direction)
		&"core":
			impact_at = strike_surface
			core_fx.play(impact_at,-direction)
		&"wolf": impact_at = strike_surface
		&"chief": impact_at = chief.dog.global_position + Vector3.UP * .68
		&"chief_horn": impact_at = chief.dog.global_position + Vector3.UP * 1.65
		&"knife":
			impact_at = pack.lina.global_position+Vector3.UP*.62
			_release_lina_dagger()
	if emphatic:
		impact_kind=kind
		impact_time = .55 if kind==&"pad" else .44
		_update_impact(0.0)


func _update_impact(delta: float) -> void:
	if impact_time<=0.0: return
	impact_time = maxf(0.0,impact_time-delta)
	var t := clampf(1.0-impact_time/(.55 if impact_kind==&"pad" else .44),0.0,1.0)
	for i in impact_dust.size():
		var puff := impact_dust[i]
		var dir := Vector3(cos(i*2.399),.2+.12*(i%3),sin(i*2.399))
		var cushion := impact_kind==&"pad"
		puff.global_position = impact_at+dir*(.12+(.93 if cushion else .80)*sqrt(t))
		puff.pixel_size = ((.42 if cushion else .24)+.045*i)/puff.texture.get_width()*(1.0+.8*t)
		# Leave the steel legible at impact; the wider cloud follows it out.
		var opacity := (.22+.55*smoothstep(.0,.22,t))*(1.0-t)
		puff.modulate = Color(.44,.33,.25,opacity) if cushion else Color(.82,.73,.58,opacity*.69)
		puff.visible = impact_time>0.0


# All movement sources (including trial knockback and charge endpoints) obey
# the same physical limit while the partition is raised.
func _limit_hall() -> void:
	if not stage.partitions_up: return
	var training := trial.beat in [Trial.Beat.READY,Trial.Beat.RUSH,Trial.Beat.BACK,Trial.Beat.RETURN,Trial.Beat.SET_ARM,Trial.Beat.WIND,Trial.Beat.SWEEP]
	var edge := TRIAL_EDGE if training else BARRIER_X-HERO_CLEARANCE
	hero.position.x = minf(hero.position.x,edge)
	hero.position.z = clampf(hero.position.z,-3.0,2.95)
	var carrier := trial.art.carrier
	carrier.global_position.x = minf(carrier.global_position.x,TRIAL_EDGE-.60 if training else BARRIER_X-CARRIER_CLEARANCE)
	carrier.global_position.z = clampf(carrier.global_position.z,-2.65,2.65)
	if trial.beat in [Trial.Beat.READY,Trial.Beat.RUSH]:
		var endpoint := trial.to_global(trial.end)
		endpoint.x = minf(endpoint.x,TRIAL_EDGE-.60)
		endpoint.z = clampf(endpoint.z,-2.65,2.65)
		trial.end = trial.to_local(endpoint)


# Encounter nodes author the beats; the host owns final actor placement in
# this particular room and on the downhill floor. Resolve the rendered
# positions after *every* source of movement, including knockback.
func _planar_delta(a: Vector3,b: Vector3) -> Vector3:
	return (a-b).slide(Vector3.UP)


func _outside(at: Vector3,center: Vector3,radius: float,fallback: Vector3) -> Vector3:
	var d := _planar_delta(at,center)
	if d.length()>=radius: return at
	if d.length_squared()<.000001: d = fallback.slide(Vector3.UP).normalized()
	return Vector3(center.x,at.y,center.z)+d.normalized()*(radius+.001)


func _doorway_pair_active() -> bool:
	return stage.lina.visible and ((chapter==6 and target=="outer_door") or (chapter==7 and not _active_pack()))


func _active_pack() -> bool:
	return pack.beat not in [Pack.Beat.OFF,Pack.Beat.CLEAR]


func _separate_lina_on_screen() -> void:
	if chapter not in [7, 8] or (chapter == 8 and chief.phase == Chief.Phase.OFF) or target == "retrieve_dagger" or not stage.lina.visible: return
	var offset := _planar_delta(stage.lina.global_position, hero.global_position)
	if offset.length() > 2.2: return
	var right := camera.global_basis.x.slide(Vector3.UP).normalized()
	var lateral := offset.dot(right)
	if absf(lateral) >= 1.15: return
	var side := 1.0 if lateral >= 0.0 else -1.0
	var from := stage.lina.global_position
	var goal := from + right * (side * 1.15 - lateral)
	stage.lina.global_position = stage.wall_move(from, goal, HUMAN_RADIUS)
	var dogs: Array = growth.wolves.values().duplicate()
	if _active_pack(): dogs.append_array(pack.dogs)
	for dog in dogs:
		if not is_instance_valid(dog) or not dog.visible: continue
		var at: Vector3 = dog.global_position
		var clear := _outside(at, stage.lina.global_position, DOG_RADIUS+HUMAN_RADIUS+.08, right)
		dog.global_position = stage.wall_move(at, clear, DOG_RADIUS)


func _separate_hero(at: Vector3) -> Vector3:
	if not _active_pack(): return at
	var p := at
	for i in 6:
		p=stage.avoid_pin_rock(p,HUMAN_RADIUS)
		p=_outside(p,stage.lina.global_position,2.0*HUMAN_RADIUS+.10,Vector3.LEFT)
		for dog in pack.dogs:
			if dog.visible:
				p=_outside(p,dog.global_position,DOG_RADIUS+HUMAN_RADIUS+.08,Vector3.LEFT)
	p.y=stage.ground(p.x)
	return p


func _separate_pack() -> void:
	if not _active_pack(): return
	# Lina's authored retreat terminates just in front of the actual rock.
	var lina := stage.lina
	lina.global_position=stage.avoid_pin_rock(lina.global_position,HUMAN_RADIUS)
	# A moving dog must yield to a stationary player instead of sliding
	# the player out of the authored approach zone.
	hero.global_position=stage.avoid_pin_rock(hero.global_position,HUMAN_RADIUS)
	hero.global_position=_outside(hero.global_position,lina.global_position,2.0*HUMAN_RADIUS+.10,Vector3.LEFT)
	for iteration in 8:
		for i in pack.dogs.size():
			var dog := pack.dogs[i]
			if not dog.visible: continue
			var p := dog.global_position
			p=stage.avoid_pin_rock(p,DOG_RADIUS)
			# The flank dog must leave enough room for the player to
			# stand between it and the pinned companion, then advance.
			var lina_gap := 3.05 if i==1 and pack.beat==Pack.Beat.BLOCK else DOG_RADIUS+HUMAN_RADIUS+.08
			p=_outside(p,lina.global_position,lina_gap,Vector3.LEFT)
			p=_outside(p,hero.global_position,DOG_RADIUS+HUMAN_RADIUS+.08,Vector3.FORWARD if i==0 else Vector3.BACK)
			var other := pack.dogs[1-i]
			if other.visible:
				p=_outside(p,other.global_position,2.0*DOG_RADIUS,Vector3.FORWARD if i==0 else Vector3.BACK)
			dog.global_position=p
	# The dog's roll keeps its authored elevation; only XZ separation is resolved.
	hero.global_position=_separate_hero(hero.global_position)


func _lina_attack_pose() -> void:
	if not _active_pack() or not is_instance_valid(pack.knife): return
	var lina := stage.lina
	if pack.beat==Pack.Beat.LEAD:
		var toward := _planar_delta(pack.dogs[0].global_position,lina.global_position).normalized()
		lina.rotation.y=atan2(toward.x,toward.z)
		var reach_amount := smoothstep(.32,.71,pack.age)
		var blade_axis := toward*lerpf(.32,1.0,reach_amount)+Vector3.UP*lerpf(.94,.08,reach_amount)
		var rig := lina.find_child("Skeleton3D",true,false) as Skeleton3D
		if rig:
			var upper := _lina_bone(rig,&"DEF-upper_arm.R",&"upperarm_r")
			var lower := _lina_bone(rig,&"DEF-forearm.R",&"lowerarm_r")
			var palm := _lina_bone(rig,&"DEF-hand.R",&"hand_r")
			if upper>=0 and lower>=0 and palm>=0:
				var arm_direction := toward+Vector3.UP*lerpf(.12,-.20,reach_amount)
				for row in [[upper,lower],[lower,palm]]:
					var pose := rig.get_bone_global_pose(row[0])
					var current := pose.origin.direction_to(rig.get_bone_global_pose(row[1]).origin)
					var desired := (rig.global_basis.inverse()*arm_direction).normalized()
					var q := Quaternion(current,desired)
					pose.basis=Basis(Quaternion.IDENTITY.slerp(q,reach_amount*.78))*pose.basis
					rig.set_bone_global_pose(row[0],pose)
		# Use the actual palm transform after evaluating the thrust pose.
		# Keep the broad steel face turned toward the quarter-view camera,
		# rather than letting an arbitrary quaternion roll it edge-on.
		if rig:
			var palm := _lina_bone(rig,&"DEF-hand.R",&"hand_r")
			if palm>=0:
				var hand_at := _lina_palm(rig,palm)
				var axis := blade_axis.normalized()
				lina_dagger.global_transform=Transform3D(_dagger_basis(axis,Field.CAMERA_OFFSET)*Basis.from_scale(DAGGER_SCALE),hand_at+axis*DAGGER_GRIP_OFFSET)
				lina_dagger.show()
	elif pack.beat==Pack.Beat.FLANK_HIT:
		# Turn toward the second dog and visibly yield at the impact.
		var away := _planar_delta(lina.global_position,pack.dogs[1].global_position).normalized()
		lina.rotation.y=atan2(-away.x,-away.z)
		var t := smoothstep(0.0,.20,pack.age)*(1.0-smoothstep(.32,.62,pack.age))
		lina.rotation.z=away.x*.20*t
		lina.rotation.x=-away.z*.20*t
	else:
		lina.rotation.x=0.0
		lina.rotation.z=0.0


func _lina_bone(rig: Skeleton3D,authored: StringName,legacy: StringName) -> int:
	var index := rig.find_bone(authored)
	return index if index>=0 else rig.find_bone(legacy)


func _lina_palm(rig: Skeleton3D,palm: int) -> Vector3:
	var wrist := rig.to_global(rig.get_bone_global_pose(palm).origin)
	var finger := _lina_bone(rig,&"DEF-f_middle.01.R",&"middle_01_r")
	if finger>=0:
		return wrist.lerp(rig.to_global(rig.get_bone_global_pose(finger).origin),.58)
	return wrist


func _dagger_basis(axis: Vector3,face: Vector3) -> Basis:
	var y := axis.normalized()
	var z := face.slide(y).normalized()
	if z.length_squared()<.0001: z=Vector3.FORWARD.slide(y).normalized()
	var x := y.cross(z).normalized()
	return Basis(x,y,x.cross(y).normalized())


func _release_lina_dagger() -> void:
	if dagger_state!=1: return
	dagger_state=2
	dagger_age=0.0
	dagger_from=lina_dagger.global_position
	dagger_start_basis=lina_dagger.global_basis.orthonormalized()
	# The impact knocks the weapon into the exposed dirt lane, away
	# from Lina's retreat to ROCK. The drop is not parented to her.
	dagger_to=pack.to_global(Vector3(-.05,0,-1.75))
	dagger_to.y=stage.ground(dagger_to.x)+.075
	var floor_normal := Vector3(.105,1,0).normalized()
	var ground_axis := Field.ACROSS_N.slide(floor_normal).normalized()
	dagger_end_basis=_dagger_basis(ground_axis,floor_normal)
	visual_beat.emit("dagger_released")


func _grounded_dagger_grip() -> Vector3:
	return dagger_to-dagger_end_basis.y*DAGGER_GRIP_OFFSET


func _step_lina_dagger(delta: float) -> void:
	if dagger_state==1:
		var palm := _lina_bone(lina_rig,&"DEF-hand.R",&"hand_r")
		if palm>=0:
			lina_dagger.global_position = _lina_palm(lina_rig,palm) + lina_dagger.global_basis.y.normalized()*DAGGER_GRIP_OFFSET
		return
	if dagger_state==4:
		var palm := _lina_bone(lina_rig,&"DEF-hand.R",&"hand_r")
		var at := _lina_palm(lina_rig,palm)
		var resting := (Field.ACROSS_N*.78+stage.lina.global_basis.z*.30+Vector3.DOWN*.40).normalized()
		if inspect_age>=0.0: resting=(Vector3.DOWN*.92+Field.ACROSS_N*.38).normalized()
		var lift := smoothstep(.65,1.10,pickup_age) if target=="retrieve_dagger" else 1.0
		var blade_pose := dagger_end_basis.slerp(_dagger_basis(resting,Field.CAMERA_OFFSET),lift)
		lina_dagger.global_transform=Transform3D(blade_pose*Basis.from_scale(DAGGER_SCALE),at+blade_pose.y*DAGGER_GRIP_OFFSET)
		return
	if dagger_state!=2: return
	dagger_age=minf(DAGGER_AIR_TIME,dagger_age+delta)
	var t := dagger_age/DAGGER_AIR_TIME
	var at := dagger_from.lerp(dagger_to,t)+Vector3.UP*(.73*sin(PI*t))
	# One full tumble, then settle with the flat blade along the slope.
	var settled := dagger_start_basis.get_rotation_quaternion().slerp(dagger_end_basis.get_rotation_quaternion(),t)
	var turn := Quaternion(Field.CAMERA_OFFSET.normalized(),TAU*t)
	var basis := Basis(turn*settled)*Basis.from_scale(DAGGER_SCALE)
	lina_dagger.global_transform=Transform3D(basis,at)
	if t>=1.0:
		lina_dagger.global_transform=Transform3D(dagger_end_basis*Basis.from_scale(DAGGER_SCALE),dagger_to)
		dagger_state=3
		visual_beat.emit("dagger_landed")


func _retrieve_dagger(delta: float) -> void:
	var lina := stage.lina
	if pickup_age<0.0:
		var goal := pickup_path.front() as Vector3 if not pickup_path.is_empty() else pickup_stance
		goal.y=stage.ground(goal.x)
		stage.step_lina(delta,goal,pickup_stance+pickup_forward,1.95)
		lina.position=stage.avoid_pin_rock(_outside(lina.position,hero.position,2.0*HUMAN_RADIUS+.10,Field.DOWN_N),HUMAN_RADIUS)
		lina.position.y=stage.ground(lina.position.x)
		stage.lina_motion.step(delta)
		if not pickup_path.is_empty():
			if lina.position.distance_to(goal)<.10: pickup_path.pop_front()
			return
		if lina.position.distance_to(pickup_stance)>.025: return
		var heading := atan2(pickup_forward.x,pickup_forward.z)
		lina.rotation.y=lerp_angle(lina.rotation.y,heading,1.0-exp(-12*delta))
		if absf(angle_difference(lina.rotation.y,heading))>.08: return
		pickup_age=0.0
	pickup_age+=delta
	stage.lina_motion.set_move_speed(0.0)
	var player := lina.find_child("AnimationPlayer",true,false) as AnimationPlayer
	# Use the approved #716 kneeling pickup, not a procedural spine fold.
	# The contact stance is sampled from this very clip and actual palm.
	var heading := atan2(pickup_forward.x,pickup_forward.z)
	if pickup_age<=delta:
		player.play(&"PickDagger",0.0)
		player.pause()
	var toward_hero := _planar_delta(hero.position,lina.position)
	var turn := smoothstep(1.40,PICKUP_END,pickup_age)
	lina.rotation.y=lerp_angle(heading,atan2(toward_hero.x,toward_hero.z),turn)
	lina.position=pickup_stance
	player.seek(minf(pickup_age,player.get_animation(&"PickDagger").length),true)
	lina_rig.force_update_all_bone_transforms()
	var arm := _lina_bone(lina_rig,&"DEF-upper_arm.R",&"upperarm_r")
	var elbow := _lina_bone(lina_rig,&"DEF-forearm.R",&"lowerarm_r")
	var hand := _lina_bone(lina_rig,&"DEF-hand.R",&"hand_r")
	var grip := _grounded_dagger_grip()
	# Only the arm corrects the remaining slope/handle height offset.
	var reach := smoothstep(.20,.44,pickup_age)*(1.0-smoothstep(.65,.90,pickup_age))
	# Rotate the grasp across the handle, not along it. Use the same
	# cross-finger axis as the existing companion dagger socket.
	var wrist := lina_rig.get_bone_global_pose(hand)
	var grasp_axis := (wrist.basis*Vector3(-.70,.08,.71)).normalized()
	var blade_axis := (lina_rig.global_basis.inverse()*dagger_end_basis.y).normalized()
	if grasp_axis.dot(blade_axis)<0.0: blade_axis=-blade_axis
	wrist.basis=Basis(Quaternion.IDENTITY.slerp(Quaternion(grasp_axis,blade_axis),reach))*wrist.basis
	lina_rig.set_bone_global_pose(hand,wrist)
	for iteration in range(12):
		for joint in [elbow,arm]:
			var pose := lina_rig.get_bone_global_pose(joint)
			var current := pose.origin.direction_to(lina_rig.to_local(_lina_palm(lina_rig,hand)))
			var desired := pose.origin.direction_to(lina_rig.to_local(grip))
			if current.length_squared()>.001 and desired.length_squared()>.001:
				pose.basis=Basis(Quaternion.IDENTITY.slerp(Quaternion(current,desired),reach))*pose.basis
				lina_rig.set_bone_global_pose(joint,pose)
	if dagger_state==3 and pickup_age>=PICKUP_CONTACT:
		dagger_state=4
		visual_beat.emit("dagger_collected")
	if pickup_age>=PICKUP_END:
		player.play(&"idle",.10)
		_next()


# Hold the authored kneel across both spoken lines before standing.
func _inspect_spoor(delta: float) -> void:
	var lina := stage.lina
	var goal: Vector3 = stage.mark("print")+CHAPTERS[8].STANCE_OFFSET
	goal.y=stage.ground(goal.x)
	var face := stage.borg_hoof_at
	var heading := atan2(face.x-goal.x,face.z-goal.z)
	var player := lina.find_child("AnimationPlayer",true,false) as AnimationPlayer
	if inspect_age<0.0:
		stage.step_lina(delta,goal,face,2.2)
		stage.lina_motion.step(delta)
		if _planar_delta(lina.position,goal).length()>.035: return
		lina.rotation.y=lerp_angle(lina.rotation.y,heading,1.-exp(-10.*delta))
		if absf(angle_difference(lina.rotation.y,heading))>.07: return
		stage.lina_motion.set_move_speed(0.0)
		player.play(&"PickDagger",0.0)
		player.pause()
		inspect_age=0.0
	if target=="inspect_spoor":
		inspect_age=minf(PICKUP_CONTACT,inspect_age+delta)
	elif target=="leave_spoor":
		inspect_age=minf(PICKUP_END,inspect_age+delta)
	player.seek(minf(inspect_age,player.get_animation(&"PickDagger").length),true)
	lina_rig.force_update_all_bone_transforms()
	if target=="inspect_spoor" and inspect_age>=PICKUP_CONTACT:
		_next()
	elif target=="leave_spoor" and inspect_age>=PICKUP_END:
		inspect_age=-1.0
		player.play(&"idle",.10)
		_next()


func _prepare_dagger_pickup() -> void:
	var lina := stage.lina
	var player := lina.find_child("AnimationPlayer",true,false) as AnimationPlayer
	# Face across the fixed camera axis, angled slightly toward the viewer.
	# Lina's right shoulder is then the near shoulder rather than behind her head.
	pickup_forward=Field.ACROSS_N.rotated(Vector3.UP,-.24)
	var old_rotation := lina.rotation.y
	var old_clip := player.assigned_animation
	var old_time := player.current_animation_position
	lina.rotation.y=atan2(pickup_forward.x,pickup_forward.z)
	player.play(&"PickDagger",0.0)
	player.seek(PICKUP_CONTACT,true)
	lina_rig.force_update_all_bone_transforms()
	var hand := _lina_bone(lina_rig,&"DEF-hand.R",&"hand_r")
	var offset := _lina_palm(lina_rig,hand)-lina.global_position
	pickup_stance=_grounded_dagger_grip()-offset.slide(Vector3.UP)*.90
	pickup_stance.y=stage.ground(pickup_stance.x)
	player.play(old_clip,0.0)
	player.seek(old_time,true)
	lina.rotation.y=old_rotation
	pickup_side=pickup_forward.cross(Vector3.UP)
	if pickup_side.dot(stage.pin_rock_center-stage.lina.position)>0.0: pickup_side=-pickup_side
	pickup_age=-1.0


# Combat reports first, the story takes the beat when its own encounter is open.
func _happen(id: String) -> void:
	happened[id] = true
	if mode=="encounter" and target==id: finish_encounter(id)


func _open_encounter(id: String) -> void:
	claim_encounter(id)
	match id:
		"trial": trial.start_trial(hero, true)
		"core": trial.enable_core_strike()
		"red_horn_chief":
			chief.begin(hero, stage)
			chief.player_hp = hp
			chief.player_max = max_hp
		"hounds":
			stage.lina_motion.set_dagger_state(CompanionMotion.DaggerState.RELEASED)
			for dog in stage.dogs: dog.hide()
			pack.start_pack(hero,stage.lina)
			pack.knife.hide()
			# Lina's adopted rig contains her cooking ladle. It is not
			# the story's dagger, and must not appear as a second weapon.
			for mesh in stage.lina.find_children("*","MeshInstance3D",true,false):
				if "ladle" in str(mesh.name).to_lower(): mesh.hide()
			dagger_state=1
			_separate_pack()
			_lina_attack_pose()
	if happened.has(id): finish_encounter(id)


func _arm(value: bool) -> void:
	armed = value
	motion.equip_weapon("sword" if armed else "fist")


func _next() -> void:
	beat += 1
	if beat>=story[chapter].size():
		chapter+=1; beat=0
		if chapter==4: crosscut_granted=true
		if chapter==story.size():
			mode="done"; set_physics_process(false); completed.emit(); return
	stage.exterior.visible = chapter >= 7
	stage.hall.visible = chapter < 7
	stage.room.visible = chapter < 7
	trial.visible = chapter < 7
	age=0; target=""; duration=0; queued.clear(); line=""; hit_goal=""
	var item: Variant = story[chapter][beat]
	if item is Array:
		# Shouts over the failing machine never take the movement stick away.
		mode="shout" if beat <= CHAPTERS[chapter].LAST_SHOUT + (1 if chapter == 7 else 0) or (chapter==3 and beat>=4 and beat<=10) else "line"
		var who: String = item[0]; line=item[1]
		if who=="예준": who=player_name
		if chapter == 2:
			line = CHAPTERS[chapter].spoken_name(line, player_name)
		presentation.set_controls(mode=="shout", "encounter" if mode=="shout" else "")
		var from_wrist := chapter>=6 and who=="어머니"
		if from_wrist: cradle_audio.wrist=true
		# In chapter nine the mother is heard, not a visible speaker.
		# Keep wrist audio, but use the bottom dialogue card without an actor tail.
		presentation.show_line(who,line,from_wrist and chapter != 8)
		_place_wrist_text()
		if line=="멈춰!":
			# Her order stops the hero's own hand, never the machine, and the arm cannot hit during it.
			trial.protect_flinch(); motion.play_reaction(&"hit")
		duration=clampf(1.35+line.length()*.09,2.3,6.3)
		cradle_audio.dialogue(who,line,duration)
		return
	mode=item.keys()[0]; target=item[mode]
	if mode=="cue":
		if target=="overload": trial.start_overload()
		cue.emit(target); _next(); return
	if mode=="hold":
		presentation.set_controls(false)
		if target=="retrieve_dagger":
			_prepare_dagger_pickup()
			pickup_path.clear()
			pickup_hero_goal=_outside(hero.position,pickup_stance,1.25,Field.ACROSS_N)
			var crossing := Geometry3D.get_closest_point_to_segment(hero.position.slide(Vector3.UP),stage.lina.position.slide(Vector3.UP),pickup_stance.slide(Vector3.UP))
			if _planar_delta(hero.position,crossing).length()<1.65:
				# She passes on the downhill, camera-facing side as he gives way uphill.
				var front := hero.position+Field.DOWN_N*2.55
				# The pinning rock is on the east edge of this dirt path.
				# Keep the whole approach on its open flank, including the first leg.
				front.x=minf(front.x,stage.pin_rock_center.x-stage.pin_rock_half.x-HUMAN_RADIUS-.16)
				pickup_path.append(stage.avoid_pin_rock(front,HUMAN_RADIUS+.12))
				pickup_hero_goal=stage.avoid_pin_rock(pickup_hero_goal-Field.DOWN_N*1.20,HUMAN_RADIUS)
			pickup_hero_goal.y=stage.ground(pickup_hero_goal.x)
			pickup_age=-1.0
			return
		if target=="inspect_spoor":
			inspect_age = -1.0
			var d := _planar_delta(stage.borg_hoof_at,hero.position).normalized()
			facing=d; figure.rotation.y=atan2(d.x,d.z)
			return
		if target=="leave_spoor":
			return
		if target=="blackout": hp=maxf(1.0,hp-8.0)
		if target!="bracelet": cue.emit(target)
		if target in ["first_meeting","blackout"]:
			step_audio.stop()
			audio.music.stop()
			for voice in audio.voices: voice.stop()
		if target=="bracelet": reach=0.0; rise=0.0; filled=false; reach_from=hero.position; wrist_lower_age=-1.0; wrist_raised.clear()
		if target=="first_meeting":
			CHAPTERS[chapter].show_meeting(self)
		duration=item.seconds; return
	if chapter==8 and target=="bend":
		stage.borg_spoor.show()
		stage.spoor_ground.set_shader_parameter("borg_tracks",true)
	presentation.set_controls(true,"" if mode=="walk" else ("skill" if target=="wedge" else mode))
	if target=="threshold":
		seated=false; figure.position.y=0; cue.emit("threshold")
		if skeleton: skeleton.reset_bone_poses()
	if mode=="encounter":
		trial_dodged=false; encounter_claimed=false; cue.emit(target); encounter_started.emit(target)


func _advance() -> void:
	if mode=="line" and age>=.30 and wrist_lower_age<0.0: _next()


func _unhandled_input(event: InputEvent) -> void:
	if event.device==InputEvent.DEVICE_ID_EMULATION: return
	if event is InputEventJoypadButton or event is InputEventJoypadMotion: pad_input=true
	elif event is InputEventKey or event is InputEventMouseButton: pad_input=false
	if gate_raid.transition_age >= 0.0: return
	if mode=="line" and event.is_action_pressed("ui_accept"):
		_advance(); get_viewport().set_input_as_handled(); return
	if growth.card_index >= 0 and event.is_action_pressed("special_1") and not event.is_echo():
		growth.cast()
		get_viewport().set_input_as_handled(); return
	for id: StringName in [&"interact",&"attack",&"dash",&"special_1"]:
		if event.is_action_pressed(id): queued.append(id)


func _strike_point() -> Vector3:
	if gate_raid.active: return gate_raid.aim()
	if chief.alive(): return chief.dog.global_position
	if is_instance_valid(growth.wolf): return growth.wolf.position
	if _active_pack() and pack.beat==Pack.Beat.RECOVER:
		return pack.dogs[0].global_position
	match trial.beat:
		Trial.Beat.BACK: return trial.art.carrier.global_position if trial.practice else trial.art.pad.global_position
		Trial.Beat.SPIN: return trial.art.pin.global_position
		Trial.Beat.LAST_ARM: return trial.art.core.global_position
	return stage.mark(target) if mode=="strike" else hero.position


func claim_encounter(id: String) -> void:
	if mode=="encounter" and id==target: encounter_claimed=true


func finish_encounter(id: String) -> void:
	if mode!="encounter" or target!=id: return
	match id:
		"core": cue.emit("core_freed")
		"wedge": cue.emit("wedge_broken")
		"hounds":
			cue.emit("hounds_gone"); pack.knife.hide()
			# Keep the blade on the ground for the immediate aftermath.
			# The authored pickup remains a later dialogue beat.
	encounter_finished.emit(id); _next()


func _arrive() -> void:
	if target=="brent":
		if gate_raid.try_start(self):
			mode="encounter"; encounter_claimed=true; age=0.0
			presentation.set_controls(true,"encounter")
			encounter_started.emit("brent")
		else:
			push_error("Gate raid requires the selected card and boss artifact")
		return
	if target=="threshold": taught_move = true
	if target=="rack" or target=="dropped_sword": _arm(true)
	if target=="seat":
		hero.position=stage.mark("seat"); seated=true; figure.position.y=-.18
		facing=Vector3(.68,0,-.74); figure.rotation.y=atan2(facing.x,facing.z)
	if target!="threshold": cue.emit(target)
	if target=="handle":
		# Let the stone actually move before the eye-contact cut.
		mode="hold"; target="door_opening"; age=0.0; duration=CHAPTERS[chapter].DOOR_OPEN_SECONDS
		presentation.set_controls(false)
		return
	_next()


func _camera(delta: float) -> void:
	var framing: Dictionary = Waves.rules.day_clock
	var height := lerpf(framing.camera_close_height,framing.camera_hunt_far_height,camera_distance)
	var aim := hero.position+Vector3.UP*Field.FOCUS_HEIGHT
	if mode=="hold" and target=="first_meeting":
		height*=.57; aim=hero.position.lerp(stage.lina.position,.50)+Vector3.UP*.84
	elif chapter==8 and target in ["bend","print"]:
		height*=.91
		aim=hero.position.lerp(stage.mark(target),.30)+Vector3.UP*.6
	elif chapter==8 and (target in ["inspect_spoor","leave_spoor"] or inspect_age>=0.0):
		height*=.60
		aim=stage.borg_hoof_at.lerp(stage.borg_tree_at,.17)+Vector3(.45,.21,.12)
	elif target=="retrieve_dagger":
		height*=.47
		aim=stage.lina.position.lerp(dagger_to,.45)+Vector3.UP*.43
	elif (mode=="hold" and target=="bracelet") or wrist_lower_age>=0.0:
		# Close enough to see the wall light cross the floor and settle on the wrist.
		height*=.50; aim=hero.position.lerp(vfx.to_global(vfx.wick),.45)+Vector3.UP*.30
	elif chief.active():
		var subject := chief.reward_at if chief.phase in [Chief.Phase.LOOT, Chief.Phase.REWARD] else chief.dog.global_position
		aim = hero.position.lerp(subject,.40)+Vector3.UP*.65
		height = maxf(height*.69, hero.position.distance_to(subject)*.95+3.1)
	elif pack.beat not in [Pack.Beat.OFF,Pack.Beat.CLEAR]:
		# Stage Lina, the rock, and both attackers in one shot before returning
		# the framing to the controlled character during the duel.
		var dog_at := pack.dogs[0].global_position
		var lina_at := stage.lina.global_position
		var center := dog_at.lerp(lina_at,.50)
		aim = center.lerp(hero.position,.28)+Vector3.UP*.62
		var span := maxf(dog_at.distance_to(lina_at),hero.position.distance_to(center))
		height = clampf(span*.90+1.8,height*.49,height*.83)
		if pack.beat in [Pack.Beat.LEAD,Pack.Beat.FLANK_HIT]:
			# Fixed frame on the encounter floor: her forward step must move
			# across the picture rather than the camera following her hand.
			aim = pack.to_global(Vector3(-.75,.72,.0))
			height *= .82
	elif mode in ["encounter","shout"] and chapter in [3,4,5]:
		var subject := trial.art.carrier.global_position if trial.beat in [Trial.Beat.READY,Trial.Beat.RUSH,Trial.Beat.BACK,Trial.Beat.RETURN] else trial.global_position
		aim=hero.position.lerp(subject,.43)+Vector3.UP*.63
		height*=.78
	elif mode=="line":
		height*=.77
		if seated: height*=.77
		if chapter==8 and beat>=12:
			height*=1.23; aim+=Vector3(.1,0,-1.6)
		if stage.lina.visible and stage.lina.position.distance_to(hero.position)<4.8:
			aim=aim.lerp(stage.lina.position+Vector3.UP*.8,.28)
	var weight := 1.0-exp(-7.5*delta)
	focus=focus.lerp(aim,weight); camera.size=lerpf(camera.size,height,weight)
	camera.position=focus+Field.CAMERA_OFFSET; camera.look_at(focus)
	stage.arch_visibility.update(camera, hero, stage.lina, delta)
	var practice_subjects: Array[Node3D] = [hero]
	practice_subjects.append_array(trial.art.practice_actors)
	stage.arch_visibility.update_practice(camera, practice_subjects, chapter == 3 and trial.beat < Trial.Beat.PASSED, delta)
	stage.update_occlusion(camera, hero, figure, stage.lina, stage.dogs + pack.dogs + growth.wolves.values())
	_place_wrist_text()


func _place_wrist_text() -> void:
	if not presentation.wrist_line or not skeleton: return
	var hand := skeleton.find_bone(&"hand_l")
	if hand>=0:
		var wrist := camera.unproject_position(skeleton.to_global(skeleton.get_bone_global_pose(hand).origin))
		presentation.place_wrist(wrist, _speaker_bounds(hero), _speaker_bounds(stage.lina))


func _speaker_bounds(actor: Node3D) -> Rect2:
	# The orthographic camera can zoom during the handoff. Project headroom,
	# shoulders and the near foot at the current scale, including on the slope.
	var feet := actor.global_position
	var side := camera.global_basis.x * (HUMAN_RADIUS + .10)
	var crown := camera.unproject_position(feet + Vector3.UP * 1.86 - side)
	var sole := camera.unproject_position(feet + Vector3.DOWN * .16 + side)
	return Rect2(crown, sole - crown).abs()


func _meal_pose() -> void:
	if not skeleton: return
	var axis := (skeleton.global_basis.inverse()*figure.global_basis.x).normalized()
	for side in ["l","r"]:
		for bend in [["thigh_",-1.38],["calf_",1.42]]:
			var bone := skeleton.find_bone(str(bend[0])+side)
			if bone<0: continue
			var rest := skeleton.get_bone_rest(bone).basis.get_rotation_quaternion()
			var parent := skeleton.get_bone_global_pose(skeleton.get_bone_parent(bone)).basis.orthonormalized()
			skeleton.set_bone_pose_rotation(bone,Quaternion((parent.inverse()*axis).normalized(),bend[1])*rest)
	motion.skin.update()


func _process(delta: float) -> void:
	if rig.kick_left>0.0 or rig.written: rig.step(delta)


func _physics_process(delta: float) -> void:
	if mode=="done": return
	var actor_starts: Dictionary = {hero:hero.global_position}
	if stage.lina.visible: actor_starts[stage.lina]=stage.lina.global_position
	for dog in pack.dogs:
		if dog.visible: actor_starts[dog]=dog.global_position
	_update_impact(delta)
	_limit_hall()
	if stop>0.0:
		# The contact pose holds; the camera and the light keep running.
		stop=maxf(0.0,stop-delta)
		_step_lina_dagger(delta)
		_resolve_walls(actor_starts)
		_separate_lina_on_screen()
		_camera(delta); return
	age+=delta
	stage.step_practice_sword(delta)
	var before := hero.position
	if presentation.walking: _move(delta)
	if gate_raid.walking_to_gate():
		var direction := stage.mark("brent") - hero.position
		direction.y = 0.0
		if direction.length() < 1.0: direction = Vector3(1.0, 0.0, -.3)
		direction = direction.normalized()
		facing = direction
		figure.rotation.y = atan2(direction.x, direction.z)
		var next := hero.position + direction * 1.25 * delta
		next.y = stage.ground(next.x)
		hero.position = stage.wall_move(hero.position, next, HUMAN_RADIUS)
	if target=="retrieve_dagger" and pickup_age<0.0:
		var step := hero.position.move_toward(pickup_hero_goal,1.95*delta)
		hero.position=stage.avoid_pin_rock(step,HUMAN_RADIUS)
		hero.position.y=stage.ground(hero.position.x)
		figure.rotation.y=lerp_angle(figure.rotation.y,atan2(stage.lina.position.x-hero.position.x,stage.lina.position.z-hero.position.z),1.0-exp(-8.0*delta))
	if _active_pack(): hero.global_position=_separate_hero(hero.global_position)
	var moving := before.distance_squared_to(hero.position)>.00001
	var frozen := mode=="hold" and target=="first_meeting"
	var dashing := dash_left>0
	if not frozen:
		motion.step(delta,moving,1.55 if dashing else 1.0)
		if cut_release_age>=0.0:
			if cut_release_age==0.0: trail.begin_swing(1,false)
			_release_cut(delta)
			trail.step(delta,cut_release_age>0.0 and cut_release_age<=CUT_LIFT)
		else:
			_pose_cut()
			trail.step(delta,motion.trail_active())
		if cut_pending:
			cut_pending=false
			manual_strike.emit(hero.position,facing)
			if chief.active(): chief.strike(facing)
			elif strike_mark and strike_mark==_cut_target():
				if _active_pack(): pack.manual_strike(facing)
				else: trial.manual_strike(facing,pressed_core)
			if stop>0.0:
				presentation.clear_pointer()
				_camera(delta)
				return
		if seated: _meal_pose()
		if mode=="hold" and target=="bracelet": _bracelet(delta)
		elif wrist_lower_age>=0.0: _step_wrist_lower(delta)
		if pack.beat!=Pack.Beat.OFF and pack.beat!=Pack.Beat.CLEAR:
			# Keep the authored choreography readable without changing active
			# dash windows or adding any dialogue.
			var pace := .55 if pack.beat in [Pack.Beat.LEAD,Pack.Beat.FLANK_HIT,Pack.Beat.RUN] else .75 if pack.beat==Pack.Beat.BLOCK else 1.0
			pack.step(delta*pace,dashing)
			_separate_pack()
			_lina_attack_pose()
		elif target=="retrieve_dagger":
			_retrieve_dagger(delta)
		elif chapter==8 and (target in ["inspect_spoor","leave_spoor"] or inspect_age>=0.0):
			_inspect_spoor(delta)
		else:
			var goal := hero.position+Vector3(-1.0,0,-.70)
			if chief.phase in [Chief.Phase.FALL, Chief.Phase.LOOT, Chief.Phase.REWARD]:
				# Keep Lina on the camera-facing side during the artifact moment.
				goal = hero.position + camera.global_basis.z.slide(Vector3.UP).normalized() * 1.5 + camera.global_basis.x.slide(Vector3.UP).normalized() * 1.2
			if chapter in [3,4,5]: goal=stage.mark("outer_door")+Vector3(-.80,0,.55)
			elif chapter==6: goal=_beside("outer_door",CHAPTERS[7].DOOR_LINA_OFFSET)
			elif chapter==7 and beat==0: goal=stage.mark("fork")+Vector3(.55,0,1.45)
			elif chapter==7 and beat<=5: goal=stage.mark("hounds")+Vector3(-.82,0,-.75)
			elif chapter==8 and mode=="walk":
				goal=stage.mark(target)+(CHAPTERS[8].STANCE_OFFSET if target=="print" else Vector3(.95,0,-.90))
			elif not presentation.walking and stage.lina.visible and not gate_raid.walking_to_gate():
				goal=stage.lina.position
				# She never stands inside the hero while they talk.
				if goal.distance_to(hero.position)<1.05: goal=hero.position+Field.ACROSS_N*1.30-Field.DOWN_N*.25
			if chief.alive():
				goal=_outside(goal,chief.dog.global_position,Chief.RADIUS+HUMAN_RADIUS+.6,Field.ACROSS_N)
			goal.y=stage.ground(goal.x); stage.step_lina(delta,goal,hero.position,4.1,_doorway_pair_active())
			if chief.alive():
				stage.lina.position=stage.wall_move(stage.lina.position,_outside(stage.lina.position,chief.dog.global_position,Chief.RADIUS+HUMAN_RADIUS+.25,Field.ACROSS_N),HUMAN_RADIUS)
			if pack.beat==Pack.Beat.CLEAR: stage.lina_motion.step(delta)
		_limit_hall()
		if chief.active() or not chief.artifact.is_empty():
			chief.step(delta,dashing)
			hp = chief.player_hp
			max_hp = chief.player_max
			chief_hud.queue_redraw()
			if chief.phase==Chief.Phase.LOOT: presentation.action="use"
			elif chief.phase==Chief.Phase.REWARD: presentation.action=""
		trial.step(delta,dashing)
		if not pad_recoil.is_zero_approx():
			var remaining := pad_recoil.move_toward(Vector3.ZERO,delta*5.0)
			trial.recoil_carrier(pad_recoil-remaining, (pad_recoil-remaining).length())
			pad_recoil=remaining
		_limit_hall()
	growth.step(delta)
	if gate_raid.active: gate_raid.step(delta, actor_starts[hero], actor_starts.get(stage.lina, Vector3.INF))
	_resolve_walls(actor_starts)
	if not growth.wolves.is_empty():
		hero.position=stage.wall_move(hero.position,growth.separate_hero(hero.position),HUMAN_RADIUS)
	_separate_lina_on_screen()
	_step_lina_dagger(delta)
	if moving and audio.playback_enabled and dash_left==0 and not cradle_audio.silent:
		step_time+=delta
		if step_time>.32:
			step_time=0
			if hero.position.x<26: step_audio.play()
			else: cradle_audio.outdoor_step()
	_camera(delta)
	lesson_marks.update_trial(trial, mode=="encounter" and target=="trial", delta)
	presentation.lesson_status(chapter>=6,hp/max_hp,mode=="encounter" and target=="wedge",crosscut_cd/float(crosscut.cooldown),_key_for(&"special_1"), max_hp / 120.0)
	presentation.set_companion_visible(chapter>=7 and stage.lina.visible)
	if mode in ["use","walk","strike","encounter"]: _point_to_goal()
	else: presentation.clear_pointer()
	if mode in ["hold","line","shout"] and age>=duration and target not in ["bracelet","retrieve_dagger","inspect_spoor","leave_spoor"]:
		if frozen:
			if stage.lina_motion: stage.lina_motion.set_physics_process(true)
			var hand := skeleton.global_transform*skeleton.get_bone_global_pose(trail.hand)
			stage.release_practice_sword(hand)
			_arm(false)
			cue.emit("sword_drop")
		_next()


## The wrist takes the light only after the wall light has crossed the floor; the hand rises, then the voice speaks.
func _resolve_walls(starts: Dictionary) -> void:
	trial.fallen_collision.visible=trial.beat in [Trial.Beat.CUT,Trial.Beat.DARK] or (trial.beat==Trial.Beat.LAST_ARM and trial.age>=.38)
	# Covers authored pack movement and all direct position writes, including
	# knockback and poses. Spawn/scene transitions are checked at their endpoint.
	for actor in starts:
		if not actor.visible: continue
		var human: bool = actor==hero or actor==stage.lina
		var result := stage.wall_move(starts[actor],actor.global_position,HUMAN_RADIUS if human else DOG_RADIUS,false)
		if actor==hero and trial.practice and trial.beat<Trial.Beat.PASSED:
			# Wall sliding must not put the hero back inside a parked rig.
			var clipped := trial.clip_player(starts[actor],result)
			if stage.walls.overlaps(clipped,HUMAN_RADIUS).is_empty():
				result = clipped
			elif stage.walls.overlaps(starts[actor],HUMAN_RADIUS).is_empty():
				result = starts[actor]
		actor.global_position=result
		if actor==hero: actor.global_position.y=stage.ground(result.x)


func _bracelet(delta: float) -> void:
	var hand := stage.mark("wrist")
	reach = minf(1.0,reach+delta/.55)
	hero.position = reach_from.lerp(hand,smoothstep(0.0,1.0,reach))
	facing = vfx.to_global(vfx.wick)-hero.position; facing.y = 0; facing = facing.normalized()
	figure.rotation.y = atan2(facing.x,facing.z)
	if reach>=1.0 and not vfx.fired.has(&"bracelet") and age>=.7: cue.emit("bracelet")
	if filled: rise = minf(1.0,rise+delta/.40)
	_reach_pose(smoothstep(0.0,1.0,reach),smoothstep(0.0,1.0,rise))
	if filled and rise>=1.0 and age>=duration+.2:
		# Preserve the actual raised local rotations across the narrative
		# transition. The first dialogue starts with the wrist still up.
		wrist_raised.clear()
		for name in [&"upperarm_l",&"lowerarm_l",&"hand_l"]:
			var bone := skeleton.find_bone(name) if skeleton else -1
			if bone>=0: wrist_raised[bone]=skeleton.get_bone_pose_rotation(bone)
		wrist_lower_age=0.0
		cue.emit("wrist_voice")
		visual_beat.emit("wrist_lower_start")
		_next()
	elif age>7.0: _next()


func _step_wrist_lower(delta: float) -> void:
	wrist_lower_age=minf(WRIST_HOLD+WRIST_LOWER,wrist_lower_age+delta)
	var t := smoothstep(WRIST_HOLD,WRIST_HOLD+WRIST_LOWER,wrist_lower_age)
	# motion.step has evaluated the ordinary idle pose this tick; blend
	# the saved raised pose back to it, in local joint space.
	for bone: int in wrist_raised:
		var raised: Quaternion = wrist_raised[bone]
		var idle := skeleton.get_bone_pose_rotation(bone)
		skeleton.set_bone_pose_rotation(bone,raised.slerp(idle,t))
	motion.skin.update()
	if wrist_lower_age>=WRIST_HOLD+WRIST_LOWER:
		wrist_lower_age=-1.0
		wrist_raised.clear()
		visual_beat.emit("wrist_lower_end")


func _reach_pose(out: float, up: float) -> void:
	if not skeleton or skeleton.find_bone(&"upperarm_l")<0: return
	var arm := skeleton.find_bone(&"upperarm_l"); var forearm := skeleton.find_bone(&"lowerarm_l")
	var hand_bone := skeleton.find_bone(&"hand_l")
	figure.position.y = -out*(1.0-up)*.12
	figure.rotation.x = out*(1.0-up)*.33
	var local_down := Vector3(.36,-.86,.48).lerp(Vector3(.32,.08,.74),up)
	var local_hand := Vector3(.21,-.54,.74).lerp(Vector3(-.08,.82,.31),up)
	for row: Array in [[arm,forearm,local_down],[forearm,hand_bone,local_hand]]:
		var p := skeleton.get_bone_global_pose(row[0])
		var toward := p.origin.direction_to(skeleton.get_bone_global_pose(row[1]).origin)
		var aim := skeleton.global_basis.inverse()*(figure.global_basis*(row[2] as Vector3))
		var q := Quaternion(toward,aim.normalized())
		p.basis = Basis(Quaternion.IDENTITY.slerp(q,out))*p.basis
		skeleton.set_bone_global_pose(row[0],p)
	motion.skin.update()


func _key_for(action: StringName) -> String:
	if presentation.touch: return ""
	if pad_input:
		if action == &"move": return "LS"
		for event in InputMap.action_get_events(action):
			if event is InputEventJoypadButton:
				return {0:"A",1:"B",2:"X",3:"Y",9:"LB",10:"RB"}.get(event.button_index,"")
		return ""
	if action == &"move":
		var keys := ""
		for direction in [&"north",&"west",&"south",&"east"]:
			for event in InputMap.action_get_events(direction):
				if event is InputEventKey:
					keys += OS.get_keycode_string(event.physical_keycode if event.physical_keycode else event.keycode)
					break
		return keys
	for event in InputMap.action_get_events(action):
		if event is InputEventKey:
			var code: Key = event.physical_keycode if event.physical_keycode else event.keycode
			return "스페이스" if code == KEY_SPACE else OS.get_keycode_string(code)
	return ""


func _world_pointer(at: Vector3, key: String) -> void:
	var screen := camera.unproject_position(at+Vector3.UP*.97)
	var direction := screen-camera.unproject_position(hero.position+Vector3.UP*.97)
	presentation.point_to(screen,key,direction.angle())


func _point_to_goal() -> void:
	if mode=="encounter": _encounter_cue(); return
	var at := stage.mark(target)
	var gap := (at-hero.position).slide(Vector3.UP).length()
	var key := ""
	if mode=="walk" and not taught_move and target=="threshold":
		key = _key_for(&"move")
	elif mode=="use" and gap<USE_REACH:
		key = _key_for(&"interact")
	elif mode=="strike" and gap<=float(blade.strikes[0].radius):
		key = _key_for(&"attack")
	_world_pointer(at,key)


## The rehearsal guides follow the real machine's origin and state, not a room coordinate.
func _encounter_cue() -> void:
	if target=="red_horn_chief":
		if presentation.touch: presentation.clear_pointer(); return
		if chief.phase==Chief.Phase.LOOT:
			presentation.point_to(camera.unproject_position(chief.reward_at+Vector3.UP*.95),"G",0.0)
		elif chief.phase==Chief.Phase.RECOVER and chief.evaded and chief.window_hits<2:
			presentation.point_to(camera.unproject_position(chief.dog.global_position+Vector3.UP*2.0),"J",0.0)
		else: presentation.clear_pointer()
		return
	match target:
		"growth":
			if growth.camp_wait:
				var goal := growth.approach()
				var p := camera.unproject_position(goal+Vector3.UP*.97)
				presentation.point_to(p,"",(p-camera.unproject_position(hero.position+Vector3.UP*.97)).angle())
				return
			presentation.clear_pointer(); return
		"trial":
			match trial.beat:
				Trial.Beat.BACK:
					_world_pointer(trial.art.pad.global_position,_key_for(&"attack"))
				Trial.Beat.READY,Trial.Beat.RUSH:
					_world_pointer(hero.position,_key_for(&"dash"))
				Trial.Beat.SET_ARM:
					var radial := (hero.position-trial.global_position).slide(Vector3.UP).normalized()
					var at := trial.global_position+radial*(Trial.ARM_REACH-.45)
					at.x=minf(at.x,TRIAL_EDGE-.15)
					_world_pointer(at,_key_for(&"move"))
				Trial.Beat.WIND,Trial.Beat.SWEEP:
					_world_pointer(hero.position,_key_for(&"dash"))
				_: presentation.clear_pointer()
		"wedge":
			if trial.beat==Trial.Beat.SPIN and trial.pin_open and crosscut_cd<=0.0:
				_world_pointer(trial.art.pin.global_position,_key_for(&"special_1"))
			else: presentation.clear_pointer()
		"core":
			if trial.core_press_allowed(): _world_pointer(trial.art.core.global_position,_key_for(&"attack"))
			else: presentation.clear_pointer()
		_: presentation.clear_pointer()


## Lead the existing rising cut onto the near face of the prop. The ribbon
## samples this same wrist after the correction, including on the held frame.
func _pose_cut() -> void:
	if not strike_mark or motion.sword_clip==&"" or trail.hand<0: return
	var t := motion.sword_age
	var weight := smoothstep(CUT_CONTACT-.055,CUT_CONTACT,t)*(1.0-smoothstep(CUT_CONTACT,CUT_CONTACT+.055,t))
	if weight<=0.0: return
	if t<=CUT_CONTACT+.0001 or cut_pending:
		var height := .0
		var inset := .14
		if strike_mark==trial.art.core: height=.43; inset=.23
		elif strike_mark==trial.art.pin: height=-.13; inset=.20
		elif _active_pack(): height=.77; inset=.26
		strike_surface=strike_mark.global_position+Vector3.UP*height-facing*inset
		if strike_mark==trial.art.pad and trial.practice:
			strike_surface=trial.art.carrier.global_position+Vector3.UP*1.05-facing*.95
		elif strike_mark==trial.art.pad:
			var edge := signf(strike_mark.global_basis.x.dot(Field.CAMERA_OFFSET))
			strike_surface=strike_mark.to_global(Vector3(edge*.26,.19,-.11))
	var at := skeleton.to_local(strike_surface)
	var joints := [skeleton.find_bone(&"lowerarm_r"),trail.hand]
	if strike_mark==trial.art.pad: joints.push_front(skeleton.find_bone(&"upperarm_r"))
	for joint: int in joints:
		if joint<0: continue
		var pose := skeleton.get_bone_global_pose(joint)
		var tip := skeleton.get_bone_global_pose(trail.hand)*trail.tip_local
		var rotation := Quaternion(pose.origin.direction_to(tip),pose.origin.direction_to(at))
		pose.basis=Basis(Quaternion.IDENTITY.slerp(rotation,weight))*pose.basis
		skeleton.set_bone_global_pose(joint,pose)
	motion.skin.update()


func _cut_target() -> Node3D:
	if _active_pack() and pack.beat==Pack.Beat.RECOVER: return pack.dogs[0]
	match trial.beat:
		Trial.Beat.BACK: return trial.art.pad
		Trial.Beat.SPIN: return trial.art.pin
		Trial.Beat.LAST_ARM: return trial.art.core if pressed_core else null
	return null


## Keep each link of the sword arm on the target side as the body unwinds.
## The held rotations and the finish are in world space so turning the chest
## cannot drag the blade sideways through the face.
func _hold_cut() -> void:
	if not skeleton or trail.hand<0: return
	cut_joints=PackedInt32Array([skeleton.find_bone(&"upperarm_r"),skeleton.find_bone(&"lowerarm_r"),trail.hand])
	if cut_joints.has(-1): return
	var across := camera.global_basis.x.normalized()
	if (strike_surface-hero.global_position).dot(across)<0.0: across=-across
	var out := (across+facing*.32).normalized()
	var finish := [out*.78+Vector3.UP*.27,out*.67+Vector3.UP*.68,out*.48+Vector3.UP*.94]
	var guard := [out*.36+Vector3.DOWN*.80,out*.60+Vector3.DOWN*.52,out*.45+Vector3.DOWN]
	var rig_basis := skeleton.global_basis.orthonormalized()
	cut_from.clear()
	cut_to.clear()
	cut_guard.clear()
	for i in cut_joints.size():
		var pose := skeleton.get_bone_global_pose(cut_joints[i])
		var end := pose*trail.tip_local if i==2 else skeleton.get_bone_global_pose(cut_joints[i+1]).origin
		var direction := (rig_basis*pose.origin.direction_to(end)).normalized()
		var start := (rig_basis*pose.basis.orthonormalized()).get_rotation_quaternion()
		cut_from.append(start)
		var raised := (finish[i] as Vector3).normalized()
		var lowered := (guard[i] as Vector3).normalized()
		var top := Quaternion(direction,raised)*start
		cut_to.append(top)
		cut_guard.append(Quaternion(raised,lowered)*top)
	cut_release_age=0.0


func _release_cut(delta: float) -> void:
	cut_release_age+=delta
	var lift := smoothstep(0.0,CUT_LIFT,cut_release_age)
	var lower := smoothstep(CUT_LIFT,CUT_LIFT+CUT_LOWER,cut_release_age)
	var settle := smoothstep(CUT_LIFT+CUT_LOWER,CUT_LIFT+CUT_LOWER+CUT_SETTLE,cut_release_age)
	if settle>=1.0:
		cut_release_age=-1.0
		return
	var rig_inverse := skeleton.global_basis.orthonormalized().get_rotation_quaternion().inverse()
	# Preserve the unmodified gait before rotating any parent joints.
	var gait: Array[Quaternion] = []
	for joint in cut_joints:
		gait.append(skeleton.get_bone_global_pose(joint).basis.orthonormalized().get_rotation_quaternion())
	for i in cut_joints.size():
		var pose := skeleton.get_bone_global_pose(cut_joints[i])
		var swing := cut_from[i].slerp(cut_to[i],lift).slerp(cut_guard[i],lower)
		pose.basis=Basis((rig_inverse*swing).slerp(gait[i],settle))*Basis.from_scale(pose.basis.get_scale())
		skeleton.set_bone_global_pose(cut_joints[i],pose)
	motion.skin.update()


func _move(delta: float) -> void:
	var stick := (Input.get_vector("west","east","north","south")+presentation.touch_axis()).limit_length()
	var drive := Field.ACROSS_N*stick.x+Field.DOWN_N*stick.y
	if growth.casting():
		queued.clear()
		return
	var point := stage.mark("descent" if target == "growth" else target) if not target.is_empty() else hero.position
	var offset := point-hero.position; offset.y=0
	var old_mode := mode
	if target=="red_horn_chief" and queued.has(&"interact") and chief.collect():
		queued.clear(); return
	if mode=="use" and queued.has(&"interact") and offset.length()<USE_REACH: _arrive(); return
	if mode=="walk" and offset.length()<.79: _arrive(); return
	dash_cooldown=maxf(0,dash_cooldown-delta)
	crosscut_cd=maxf(0.0,crosscut_cd-delta)
	if queued.has(&"dash") and armed and mode in ["shout","encounter"] and dash_cooldown==0 and strike_left<=0:
		dash_dir=drive.normalized() if not drive.is_zero_approx() else facing
		dash_left=blade.dash_duration_sec; dash_cooldown=blade.dash_cooldown_sec
		cut_release_age=-1.0
		motion.dash(); audio.play_event("movement.dash"); dodged.emit(dash_dir)
		if target=="trial": trial_dodged=true
	var skill_pressed := queued.has(&"special_1") and crosscut_granted and crosscut_cd<=0.0 and mode=="encounter" and target=="wedge"
	if (queued.has(&"attack") or skill_pressed) and armed and mode in ["shout","strike","encounter"] and strike_left<=0 and dash_left<=0:
		crosscut_swing=skill_pressed
		if crosscut_swing:
			crosscut_cd=float(crosscut.cooldown)
			crosscut_press_open=trial.pin_open
		var aim := _strike_point()-hero.position; aim.y=0
		var basic_reach := Trial.BODY_GAP + .45 if trial.practice and trial.beat == Trial.Beat.BACK else 1.72
		var aim_reach := float(crosscut.delivery.radius) if crosscut_swing else (Chief.STRIKE_REACH if chief.alive() else basic_reach)
		if not aim.is_zero_approx() and aim.length()<=aim_reach: facing=aim.normalized()
		pressed_core=trial.core_press_allowed()
		strike_mark=_cut_target() if not crosscut_swing and aim.length()<=basic_reach else null
		if strike_mark!=trial.art.core: figure.rotation.y=atan2(facing.x,facing.z)
		strike_timing=blade.strikes[0]
		if crosscut_swing:
			strike_timing={"clip":crosscut_action.clip,"windup":crosscut_action.windup,"duration":0.0,"recovery":float(crosscut_action.windup)+float(crosscut_action.recovery),"clip_times":[0.0,crosscut_action.marker,crosscut_action.marker,crosscut_action.clip_end],"commit_sec":0.0}
		strike_left=strike_timing.recovery; hit_goal=target
		cut_release_age=-1.0
		trail.begin_swing(1,false)
		motion.strike(1,strike_timing); audio.play_event("basic.sword_swing",{"stage":2 if crosscut_swing else 1})
	queued.clear()
	if dash_left>0:
		var t := float(blade.dash_duration_sec)
		var old := dash_left/t; dash_left=maxf(0,dash_left-delta)
		drive=dash_dir*float(blade.dash_distance_m)*(pow(old,3)-pow(dash_left/t,3))
	elif strike_left>0:
		var old := strike_left; strike_left=maxf(0,strike_left-delta)
		var contact_age := float(strike_timing.windup) if crosscut_swing or mode=="strike" else CUT_CONTACT
		var contact := float(strike_timing.recovery)-contact_age
		drive=Vector3.ZERO
		if strike_mark and old>contact+.00001:
			var mark := (trial.art.carrier.global_position if strike_mark==trial.art.pad and trial.practice else strike_mark.global_position).slide(Vector3.UP)
			var feet := hero.position.slide(Vector3.UP)
			var stance := mark-facing*(Trial.BODY_GAP + .02 if strike_mark==trial.art.pad and trial.practice else (1.28 if _active_pack() else 1.06))
			if strike_mark==trial.art.core:
				var side := Field.ACROSS_N if (feet-mark).dot(Field.ACROSS_N)>=0 else -Field.ACROSS_N
				stance=mark+side*1.27+Field.DOWN_N*.18
			elif _active_pack():
				var side := Field.ACROSS_N if (feet-mark).dot(Field.ACROSS_N)>=0 else -Field.ACROSS_N
				stance+=side*.36
			drive=feet.move_toward(stance,4.9*delta)-feet
			facing=(mark-feet-drive).normalized()
			# Arrive at the core facing it on the same tick as the planted foot.
			var turn := minf(1.0,delta/(old-contact)) if strike_mark==trial.art.core else 1.0
			figure.rotation.y=lerp_angle(figure.rotation.y,atan2(facing.x,facing.z),turn)
		if old>contact+.00001 and strike_left<=contact+.00001 and target==hit_goal:
			if mode=="strike" and offset.length()<=float(blade.strikes[0].radius):
				manual_strike.emit(hero.position,facing)
				_contact(&"cushion",facing,.05,.055); _arrive(); return
			if crosscut_swing:
				preload("res://art/combat_library/cut_streak.gd").swipe(self,Vector2(hero.position.x,hero.position.z),Vector2(facing.x,facing.z))
				if crosscut_press_open: trial.crosscut_strike(facing,crosscut.delivery)
				return
			cut_pending=true
	else:
		if not drive.is_zero_approx():
			facing=drive.normalized()
			var yaw := atan2(facing.x,facing.z)
			figure.rotation.y=rotate_toward(figure.rotation.y,yaw,delta*12.0) if cut_release_age>=0.0 else yaw
		drive*=speed*delta
	var next := hero.position+drive
	var max_x := maxf(hero.position.x,point.x+1.25) if mode!="shout" else (23.0 if chapter<7 else 35.0)
	if mode=="encounter" and target=="hounds": max_x=44.0
	if mode=="encounter" and target=="red_horn_chief": max_x=46.4
	if mode=="encounter" and target=="growth": max_x=43.0
	next.x=clampf(next.x,-8.4,minf(max_x,(TRIAL_EDGE if trial.beat in [Trial.Beat.READY,Trial.Beat.RUSH,Trial.Beat.BACK,Trial.Beat.RETURN,Trial.Beat.SET_ARM,Trial.Beat.WIND,Trial.Beat.SWEEP] else BARRIER_X-HERO_CLEARANCE) if stage.partitions_up else 50.0))
	if chief.active(): next.x=maxf(next.x,37.0)
	var min_z := -3.30-maxf(next.x-33.0,0.0)*.30
	# The wider dog footprint can put the flank threat just beyond the ordinary trail.
	# Allow the final guarding step, then let the player walk back instead of snapping.
	if _active_pack(): min_z -= 1.6
	next.z=clampf(next.z,minf(min_z,hero.position.z),3.45)
	for x: float in [8.0,19.4]:
		var rad := Vector2(next.x-x,next.z+.55)
		if rad.length()<.89:
			rad=rad.normalized()*.89; next.x=x+rad.x; next.z=-.55+rad.y
	next.y=stage.ground(next.x)
	if _active_pack() and pack.beat==Pack.Beat.BLOCK and pack.guarding:
		# Once the player has interposed, a deliberate step into the flank
		# makes the dog yield at contact. Otherwise the wider real footprint
		# can prevent the authored half-metre advance from ever completing.
		var dog := pack.dogs[1]
		var advance := _planar_delta(next,hero.global_position)
		var toward := _planar_delta(dog.global_position,hero.global_position).normalized()
		if dog.visible and advance.dot(toward)>.001:
			var radial := _planar_delta(dog.global_position,stage.lina.global_position).normalized()
			var gap := _planar_delta(dog.global_position,next)
			var overlap := DOG_RADIUS+HUMAN_RADIUS+.082-gap.length()
			if overlap>0.0:
				# Yield along the threat lane, not sideways around the hero;
				# that preserves the direction of the deliberate advance.
				var give := overlap/maxf(.25,radial.dot(gap.normalized()))
				dog.global_position += radial*minf(give,.16)
				dog.global_position.y=stage.ground(dog.global_position.x)
	var hero_before := hero.position
	if _doorway_pair_active():
		hero.position=stage.doorway_step(hero.position,next,stage.lina.position,HUMAN_RADIUS)
	else:
		hero.position=stage.wall_move(hero.position,_separate_hero(next) if _active_pack() else trial.clip_player(hero.position,growth.separate_hero(next)),HUMAN_RADIUS)
	if chief.alive():
		hero.position=Chief.stop_at_actor(hero_before, hero.position, chief.dog.global_position, Chief.RADIUS+HUMAN_RADIUS)
		hero.position.y=stage.ground(hero.position.x)


func _grant_chief_artifact(item: Dictionary) -> void:
	tutorial_artifact = item
	if not growth.grant_boss_artifact(str(item.instance)):
		push_warning("Tutorial boss artifact rejected by growth loadout")

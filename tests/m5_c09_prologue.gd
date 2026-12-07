extends SceneTree

const Entry := preload("res://prologue/entry.gd")
const Cradle := preload("res://prologue/escape.gd")
const Game := preload("res://game.gd")
const Scratch := preload("test_scratch.gd")
const SHOTS := {"0:1":"01-meal","0:5":"01b-threshold","0:10":"01c-training","1:4":"02-meeting",
	"2:12":"03-name","3:11":"04-trial","4:8":"05-wedge","5:2":"06-core","5:4":"06b-blackout",
	"6:3":"07-wrist","7:4":"08-fork","8:1":"09-tracks","8:12":"09b-descent"}
var errors := 0
var output := ""
var record := false
var threshold_window := false
var sunlight_window := false
var frames := 0
var lesson_capture := false
var lesson_frames := {}
var lesson_tail := 0
var lesson_clip := ""
var lesson_checks := {}
# Each wrong-input attempt runs through the host's ordinary input path.
# Never force a beat, position, hit, or completion in this probe.
var blocked_lessons := {}
var lesson_probe_id := ""
var lesson_probe_key := ""
var lesson_probe_ticks := 0
var lesson_probe_expected := {}
var lesson_retreat_ticks := 0
var lesson_seen := {}
var lesson_prompt_shots := {}
var first_chapter := 0
var last_chapter := 99
var scratch: String
var combat_clips := false
var clip := ""
var clip_tail := 0
var clip_frames := {}
var contacts: Array[String] = []
var barrier_ok := true
var barrier_ticks := 0
var pack_ticks := 0
var pack_clear := true
var rock_clear := true
var min_body_gap := 999.0
var doorway_ticks := 0
var doorway_min_gap := INF
var doorway_entry_gap := -INF
var min_rock_gap := 999.0
var min_other_body_gap := 999.0
var min_other_rock_gap := 999.0
var visual_events: Array[String] = []
var wrist_prev := Vector3.ZERO
var wrist_start := Vector3.ZERO
var wrist_end := Vector3.ZERO
var wrist_ticks := 0
var wrist_step_max := 0.0
var wrist_camera_start := 0.0
var wrist_camera_delta_max := 0.0
var dagger_air_ticks := 0
var dagger_land_ticks := 0
var dagger_separation := 0.0
var dagger_landing_distance := 0.0
var dagger_landing_in_frame := false
var dagger_ground_error := 0.0
var dagger_release_near := false
var dagger_grip_error := 0.0
var dagger_hold_ticks := 0
var dagger_hold_ok := true
var pickup_gap := INF
var pickup_contact := INF
var pickup_capture := false
var doorway_capture := false
var doorway_frames := 0
var pickup_frames := 0
var pickup_shot := false
var carried_ticks := 0
var pickup_height := 0.0
var pickup_clearance := INF
var pickup_head_over_hip := INF
var pickup_head_above_ground := INF
var pickup_pose_ticks := 0
var practice_drop_ticks := 0
var practice_on_floor := false
var wall_checks := {}
var wall_failures := {}


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	print("PASS " if ok else "FAIL ",message)
	if not ok: errors+=1


func _open(path: String) -> Entry:
	set_meta(Entry.Slots.ACTIVE_PATH,path)
	var entry := preload("res://prologue/entry.tscn").instantiate() as Entry
	entry.profile=Entry.Profile.new(path)
	root.add_child(entry); current_scene=entry
	return entry


func _image(name: String) -> void:
	var image := root.get_texture().get_image()
	if image.get_size()!=Vector2i(1280,720) or image.save_jpg(output.path_join(name+".jpg"),.86)!=OK:
		push_error("Capture failed: "+name); errors+=1


func _record_contact(kind: StringName, _direction: Vector3, _seconds: float, _kick: float) -> void:
	if combat_clips and not clip.is_empty():
		var event := "%s %s %.3fs"%[clip,kind,float(clip_frames.get(clip,0))/30.0]
		contacts.append(event)
		print("CONTACT ",event)


func _visual_event(id: String) -> void:
	visual_events.append(id)
	if combat_clips and not clip.is_empty():
		var event := "%s %s %.3fs"%[clip,id,float(clip_frames.get(clip,0))/30.0]
		contacts.append(event)
		print("VISUAL ",event)


func _block_lesson(c: Cradle, pilot, key: String) -> bool:
	# Pause only player commands, not simulation. The player must still
	# complete every original gate using the existing normal-input pilot.
	var gap := c._planar_delta(c.hero.position,c.stage.mark(c.target)).length() if c.stage.MARKS.has(c.target) else INF
	if lesson_probe_id.is_empty():
		var id := ""
		var wrong: StringName = &"ui_accept"
		var duration := 30
		# The dropped sword starts inside reach. Walk away with normal
		# input before the far-G attempt; never teleport the test actor.
		if c.mode=="use" and c.target=="dropped_sword" and not blocked_lessons.has("dropped_sword_far_g") and gap<c.USE_REACH+.05 and lesson_retreat_ticks<120:
			lesson_retreat_ticks+=1
			var away := (c.hero.position-c.stage.mark(c.target)).slide(Vector3.UP).normalized()
			var drive: Vector3 = pilot._around(c,away)
			pilot.drive(Vector2(drive.dot(Cradle.Field.ACROSS_N),drive.dot(Cradle.Field.DOWN_N)))
			return true
		match c.target:
			"threshold", "arch", "print", "descent", "brent":
				if c.mode=="walk" and gap>=.79: id=c.target+"_no_move"
			"handle", "dropped_sword", "outer_door":
				if c.mode=="use":
					if gap>=c.USE_REACH+.05 and not blocked_lessons.has(c.target+"_far_g"):
						id=c.target+"_far_g"; wrong=&"interact"
					elif gap<c.USE_REACH:
						id=c.target+"_no_g"
			"pad_far":
				if c.mode=="strike" and gap>float(c.blade.strikes[0].radius)+.15:
					id="pad_far_miss"; wrong=&"attack"; duration=48
			"trial":
				if c.mode=="encounter" and c.trial.beat==c.Trial.Beat.READY:
					id="trial_no_dash"; duration=100
				elif c.mode=="encounter" and c.trial.beat==c.Trial.Beat.BACK:
					id="trial_no_back_hit"
				elif c.mode=="encounter" and c.trial.beat==c.Trial.Beat.WIND:
					id="trial_no_sweep_dash"; duration=90
			"wedge":
				if c.mode=="encounter" and c.trial.beat==c.Trial.Beat.SPIN and c.trial.pin_open and c._planar_delta(c.hero.position,c.trial.art.pin.global_position).length()<1.4:
					id="wedge_no_skill"; wrong=&"attack"; duration=48
			"core":
				if c.mode=="encounter" and c.trial.core_press_allowed():
					id="core_wrong_skill"; wrong=&"special_1"; duration=42
			"hounds":
				if c.mode=="encounter" and c.pack.beat==c.Pack.Beat.WARN:
					id="hounds_no_dash"; duration=94
				elif c.mode=="encounter" and c.pack.beat==c.Pack.Beat.RECOVER and c.pack.passed:
					id="hounds_no_counter"; duration=30
				elif c.mode=="encounter" and c.pack.beat==c.Pack.Beat.BLOCK and c.pack.guarding:
					id="hounds_no_advance"; duration=45
		if id.is_empty() or blocked_lessons.has(id): return false
		lesson_probe_id=id; lesson_probe_key=key; lesson_probe_ticks=duration
		lesson_probe_expected={"armed":c.armed, "practice_sweeps":c.trial.practice_sweeps}
		pilot.drive(Vector2.ZERO)
		pilot._press(wrong)
		print("LESSON NEGATIVE START ",id," ",key," gap=",gap)
	# At least one physics tick with the wrong input must have occurred.
	if lesson_probe_ticks<=0 or key!=lesson_probe_key:
		var held := key==lesson_probe_key
		if lesson_probe_id in ["dropped_sword_far_g","dropped_sword_no_g"]:
			held=held and c.armed==lesson_probe_expected.armed
		if lesson_probe_id=="trial_no_dash":
			held=held and not c.trial.dodged and c.trial.beat in [c.Trial.Beat.RETURN,c.Trial.Beat.READY]
		elif lesson_probe_id=="trial_no_back_hit":
			held=held and c.trial.beat==c.Trial.Beat.BACK
		elif lesson_probe_id=="trial_no_sweep_dash":
			# The arm can already have started another wind-up by the time
			# the no-input interval ends; it must not have passed the lesson.
			held=held and c.trial.practice_sweeps==lesson_probe_expected.practice_sweeps and c.trial.beat in [c.Trial.Beat.SET_ARM,c.Trial.Beat.WIND,c.Trial.Beat.SWEEP]
		elif lesson_probe_id=="wedge_no_skill":
			held=held and c.trial.beat==c.Trial.Beat.SPIN
		elif lesson_probe_id=="core_wrong_skill":
			held=held and c.stage.powered.visible and c.trial.beat==c.Trial.Beat.LAST_ARM
		elif lesson_probe_id=="hounds_no_dash":
			held=held and not c.pack.passed and c.pack.beat in [c.Pack.Beat.RECOVER,c.Pack.Beat.CIRCLE,c.Pack.Beat.CHARGE]
		elif lesson_probe_id=="hounds_no_counter":
			held=held and c.pack.beat==c.Pack.Beat.RECOVER and c.pack.passed
		elif lesson_probe_id=="hounds_no_advance":
			held=held and c.pack.beat==c.Pack.Beat.BLOCK
		blocked_lessons[lesson_probe_id]=held
		check(held,"lesson gate rejects "+lesson_probe_id+" before success")
		lesson_probe_id=""
		return false
	pilot.drive(Vector2.ZERO)
	lesson_probe_ticks-=1
	return true


func _observe_lesson(c: Cradle) -> void:
	if c.taught_move: lesson_seen["movement_learned"]=true
	if c.target=="arch" and c.armed and not c.stage.steel.visible: lesson_seen["sword_picked_up"]=true
	if c.target=="trial" and c.mode=="encounter":
		lesson_seen["trial_%d"%c.trial.beat]=true
	elif c.target=="hounds" and c.mode=="encounter":
		lesson_seen["pack_%d"%c.pack.beat]=true
		if c.pack.passed: lesson_seen["pack_dodged"]=true
		if c.pack.guarding: lesson_seen["pack_guarded"]=true
	if c.presentation.marker.visible and c.presentation.cue_key!="":
		lesson_seen["prompt_"+str(c.chapter+1)]=true


func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="): output=arg.trim_prefix("--capture-dir=")
		if arg=="--frames": record=true
		if arg=="--lesson-capture": lesson_capture=true
		if arg=="--threshold-window": threshold_window=true
		if arg=="--sunlight-window": sunlight_window=true
		if arg=="--combat-clips": combat_clips=true
		if arg=="--pickup-capture": pickup_capture=true
		if arg=="--doorway-capture": doorway_capture=true
		if arg.begins_with("--from-chapter="): first_chapter=int(arg.trim_prefix("--from-chapter="))
		if arg.begins_with("--to-chapter="): last_chapter=int(arg.trim_prefix("--to-chapter="))
	if sunlight_window:
		if not record or output.is_empty() or first_chapter!=0 or threshold_window:
			push_error("--sunlight-window requires --frames and --capture-dir from chapter 1"); quit(2); return
		last_chapter=0
	if threshold_window and (not record or output.is_empty() or first_chapter!=0):
		push_error("--threshold-window requires --frames and --capture-dir from chapter 1"); quit(2); return
	if output!="":
		root.size=Vector2i(1280,720); root.content_scale_size=root.size
		DirAccess.make_dir_recursive_absolute(output.path_join("frames") if record else output)
	scratch=Scratch.create("first-outing")
	var path := scratch.path_join("slot.json")
	var slots := Entry.Slots.new(scratch)
	var profile := slots.start_new(1,"하루")
	profile.set_camera_distance(.73)
	path=slots.path_for(1)
	var entry := _open(path)
	var c := entry.get_node("Cradle") as Cradle
	c.set_physics_process(false)
	# Frames come only when a capture asks for them, so the light and the camera step with the ticks.
	c.set_process(false); c.vfx.set_process(false)
	check(c.player_name=="하루" and c.mode=="use" and c.target=="seat","selected slot starts at the single place setting")
	var seen := {}; var shots := {}; var spoken := PackedStringArray()
	var events: Array[String] = []
	c.cue.connect(func(id: String): events.append(id))
	c.trial.contact.connect(_record_contact)
	c.pack.contact.connect(_record_contact)
	c.visual_beat.connect(_visual_event)
	var expected: Array[String] = []
	var source := FileAccess.get_file_as_string("res://../docs/story/drafts/SL-676/game-script.md")
	var dialogue := RegEx.new(); dialogue.compile('(?m)^\\*\\*(예준|어머니|리나|보조기)\\*\\* “([^”]+)”')
	for match_line in dialogue.search_all(source):
		expected.append(match_line.get_string(1)+":"+match_line.get_string(2))
	var pilot := preload("prologue/input_pilot.gd").new(root)
	var last := ""; var idle := 0.0; var tick := 0
	var practice_progress := -1
	var practice_elapsed := 0.0
	var raid_progress := -1
	while c.mode!="done" and c.chapter<=last_chapter and tick<(60*19 if threshold_window else 60*450):
		var key := "%d:%d"%[c.chapter,c.beat]
		wall_checks[c.chapter]=wall_checks.get(c.chapter,0)+1
		var actors: Array[Node3D] = [c.hero,c.stage.lina]
		actors.append_array(c.stage.dogs)
		actors.append_array(c.pack.dogs)
		for actor in actors:
			if not actor.visible: continue
			var radius := c.HUMAN_RADIUS if actor==c.hero or actor==c.stage.lina else c.DOG_RADIUS
			var hits := c.stage.walls.overlaps(actor.global_position,radius)
			if not hits.is_empty() and not wall_failures.has(c.chapter):
				wall_failures[c.chapter]="%s %s at %s"%( [actor.name,hits,actor.global_position] )
		if c.stage.lina.visible and ((c.chapter==6 and c.target=="outer_door") or (c.chapter==7 and not c._active_pack() and c.beat<=4)):
			var gap := c._planar_delta(c.hero.global_position,c.stage.lina.global_position).length()-2.0*c.HUMAN_RADIUS
			doorway_ticks+=1
			doorway_min_gap=minf(doorway_min_gap,gap)
			if c.chapter==7 and c.beat==0 and doorway_entry_gap==-INF: doorway_entry_gap=gap
		if c.target=="retrieve_dagger":
			pickup_clearance=minf(pickup_clearance,c._planar_delta(c.hero.position,c.stage.lina.position).length()-2.0*c.HUMAN_RADIUS)
			if c.pickup_age>=0.0:
				var head := c._lina_bone(c.lina_rig,&"DEF-head",&"Head")
				var hip := c._lina_bone(c.lina_rig,&"DEF-spine",&"pelvis")
				if head>=0 and hip>=0:
					var crown := c.lina_rig.to_global(c.lina_rig.get_bone_global_pose(head).origin)
					var pelvis := c.lina_rig.to_global(c.lina_rig.get_bone_global_pose(hip).origin)
					pickup_head_over_hip=minf(pickup_head_over_hip,crown.y-pelvis.y)
					pickup_head_above_ground=minf(pickup_head_above_ground,crown.y-c.stage.ground(crown.x))
					pickup_pose_ticks+=1
		if c.chapter==1 and c.stage.drop_age>=0.0:
			if c.stage.drop_age<c.stage.DROP_TIME: practice_drop_ticks+=1
			elif not practice_on_floor:
				var palm := c.skeleton.to_global(c.skeleton.get_bone_global_pose(c.trail.hand).origin)
				practice_on_floor=c.stage.steel.visible and not c.figure.find_child("Warrior_Sword",true,false).visible and c.stage.steel.position.distance_to(palm)>.7 and absf(c.stage.steel.position.y-.06)<.005
		if c.stage.partitions_up:
			barrier_ticks += 1
			barrier_ok = barrier_ok and c.hero.position.x<=c.BARRIER_X-c.HERO_CLEARANCE+.001 and c.trial.art.carrier.global_position.x<=c.BARRIER_X-c.CARRIER_CLEARANCE+.001
		if c.wrist_lower_age>=0.0:
			var hand: Vector3 = c.skeleton.to_global(c.skeleton.get_bone_global_pose(c.skeleton.find_bone(&"hand_l")).origin)
			if wrist_ticks==0:
				wrist_start=hand
				wrist_prev=hand
				wrist_camera_start=c.camera.size
			wrist_ticks+=1
			wrist_step_max=maxf(wrist_step_max,hand.distance_to(wrist_prev))
			wrist_camera_delta_max=maxf(wrist_camera_delta_max,absf(c.camera.size-wrist_camera_start))
			wrist_prev=hand
			wrist_end=hand
		if c.dagger_state==1:
			dagger_hold_ticks+=1
			var face: Vector3 = c.lina_dagger.global_basis.z.normalized()
			var toward_camera: Vector3 = c.Field.CAMERA_OFFSET.normalized()
			dagger_hold_ok=dagger_hold_ok and c.lina_dagger.visible and not c.pack.knife.visible and absf(face.dot(toward_camera))>.30
			var rig := c.stage.lina.find_child("Skeleton3D",true,false) as Skeleton3D
			var palm: int = c._lina_bone(rig,&"DEF-hand.R",&"hand_r")
			if palm>=0:
				dagger_grip_error=maxf(dagger_grip_error,c.lina_dagger.global_position.distance_to(c._lina_palm(rig,palm)))
			else: dagger_hold_ok=false
			for mesh in c.stage.lina.find_children("*","MeshInstance3D",true,false):
				if "ladle" in str(mesh.name).to_lower(): dagger_hold_ok=dagger_hold_ok and not mesh.visible
		elif c.dagger_state==2:
			if dagger_air_ticks==0: dagger_release_near=c.dagger_from.distance_to(c.stage.lina.global_position)<1.8
			dagger_air_ticks+=1
		elif c.dagger_state==3:
			if dagger_land_ticks==0:
				dagger_landing_distance=c._planar_delta(c.lina_dagger.global_position,c.stage.lina.global_position).length()
				var point: Vector2 = c.camera.unproject_position(c.lina_dagger.global_position)
				dagger_landing_in_frame=c.camera.get_viewport().get_visible_rect().grow(-25.0).has_point(point)
			dagger_land_ticks+=1
			dagger_separation=maxf(dagger_separation,c._planar_delta(c.lina_dagger.global_position,c.stage.lina.global_position).length())
			dagger_ground_error=maxf(dagger_ground_error,absf(c.lina_dagger.global_position.y-c.stage.ground(c.lina_dagger.global_position.x)-.075))
		elif c.dagger_state==4:
			if carried_ticks==0:
				pickup_gap=c.lina_dagger.global_position.distance_to(c.dagger_to)
				var hand := c._lina_bone(c.lina_rig,&"DEF-hand.R",&"hand_r")
				pickup_contact=c._lina_palm(c.lina_rig,hand).distance_to(c._grounded_dagger_grip())
			carried_ticks+=1
			pickup_height=maxf(pickup_height,c.lina_dagger.global_position.y-c.stage.ground(c.lina_dagger.global_position.x))
		if c._active_pack():
			pack_ticks+=1
			for dog in c.pack.dogs:
				if not dog.visible: continue
				for person in [c.hero,c.stage.lina]:
					var gap: float = c._planar_delta(dog.global_position,person.global_position).length()-(c.DOG_RADIUS+c.HUMAN_RADIUS)
					min_body_gap=minf(min_body_gap,gap)
					pack_clear=pack_clear and gap>=-.003
			var rock_gap: float = c.stage.pin_rock_clearance(c.stage.lina.global_position,c.HUMAN_RADIUS)
			min_rock_gap=minf(min_rock_gap,rock_gap)
			rock_clear=rock_clear and rock_gap>=-.003
			min_other_body_gap=minf(min_other_body_gap,c._planar_delta(c.hero.global_position,c.stage.lina.global_position).length()-2.0*c.HUMAN_RADIUS)
			if c.pack.dogs[0].visible and c.pack.dogs[1].visible:
				min_other_body_gap=minf(min_other_body_gap,c._planar_delta(c.pack.dogs[0].global_position,c.pack.dogs[1].global_position).length()-2.0*c.DOG_RADIUS)
			min_other_rock_gap=minf(min_other_rock_gap,c.stage.pin_rock_clearance(c.hero.global_position,c.HUMAN_RADIUS))
			for dog in c.pack.dogs:
				if dog.visible: min_other_rock_gap=minf(min_other_rock_gap,c.stage.pin_rock_clearance(dog.global_position,c.DOG_RADIUS))
		if combat_clips:
			var phase := ""
			if c.mode=="encounter" and c.target in ["trial","wedge","core","hounds"]:
				phase=c.target
			# The wedge is deliberately hittable during the preceding shouted
			# lines. Capture the moving arm from overload, not the UI mode.
			if c.chapter==4 and c.trial.beat in [c.Trial.Beat.UNFOLD,c.Trial.Beat.SPIN]:
				phase="wedge"
			elif c.chapter==5 and c.trial.beat==c.Trial.Beat.LAST_ARM:
				phase="core"
			elif (c.mode=="hold" and c.target=="bracelet") or c.wrist_lower_age>=0.0:
				phase="wrist"
			elif c.target=="retrieve_dagger":
				phase="pickup"
			elif c.target=="first_meeting" or (c.chapter==1 and c.beat==5 and c.age<1.0):
				phase="practice"
			if not phase.is_empty():
				if clip!=phase and not clip_frames.has(phase):
					clip=phase
					DirAccess.make_dir_recursive_absolute(output.path_join(clip))
					clip_frames[clip]=0
				if clip==phase: clip_tail=72
			elif clip_tail>0: clip_tail-=1
			else: clip=""
		if last!=key:
			if not seen.has(c.chapter): print("CHAPTER ",c.chapter+1," ",float(tick)/60.0,"s")
			if c.target=="retrieve_dagger": print("PICKUP START ",float(tick)/60.0)
			if record: print("FILM BEAT ",key," ",c.mode," ",c.target," frame=",frames," game_s=",float(tick)/60.0)
			last=key; seen[c.chapter]=true; idle=0
			if c.mode in ["line","shout"]:
				var speaker := c.presentation.nameplate.text.replace("하루","예준")
				var text := c.presentation.words.text.replace("\u2060","")
				if key=="2:12":
					check(text=="하루요.","custom name uses its spoken ending"); text="예준이요."
				spoken.append(speaker+":"+text)
			if c.target=="first_meeting": check(not c.presentation.card.visible and c.stage.lina.visible,"meeting holds the two actors without dialogue")
			if c.target=="core":
				c.finish_encounter("wedge")
				check(c.target=="core" and c.stage.powered.visible,"stale completion does not cut power")
		idle+=1.0/60
		if OS.has_environment("FH_TRACE") and tick%30==0 and c.mode in ["encounter","shout"]:
			print("T ",tick," ",key," ",c.mode," trial=",c.trial.beat," pack=",c.pack.beat," hero=",c.hero.position," dash=",c.dash_left," cd=",c.dash_cooldown)
			if c.pack.beat==c.Pack.Beat.BLOCK:
				var p := c.pack.to_local(c.hero.global_position).slide(Vector3.UP)
				var flank := c.pack.dogs[1].position
				var to_lina := c.pack.ROCK-flank
				print("BLOCK ",c.pack.age," hero=",p," flank=",flank," dog=",c.pack.dogs[0].position," lina=",c.pack.to_local(c.stage.lina.global_position)," along=",(p-flank).dot(to_lina.normalized())," dist=",p.distance_to(Geometry3D.get_closest_point_to_segment(p,flank,c.pack.ROCK))," guarding=",c.pack.guarding," blocked=",c.pack.blocked_at)

		# Eight successful contact windows are separate objectives. Only a new
		# confirmed hit (or the completed sweep) resets the original 17s guard;
		# repeated dodges, state oscillation and movement do not count.
		if c.target=="trial" and c.trial.practice:
			practice_elapsed+=1.0/60.0
			var progress: int = c.trial.practice_hits[0]+c.trial.practice_hits[1]+c.trial.practice_hits[2]+c.trial.practice_sweeps
			if progress>practice_progress:
				practice_progress=progress
				idle=0.0
			if practice_elapsed>100:
				check(false,"trial exceeded absolute 100s budget"); break
		if c.gate_raid.active:
			var progress: int = c.gate_raid.raid.wave * 10 + 2 - c.gate_raid.raid.alive.size()
			if progress > raid_progress:
				raid_progress = progress
				idle = 0.0
		if idle>(45 if c.target=="red_horn_chief" else 17):
			check(false,"stuck at %s %s: hero=%s goal=%s trial=%s pack=%s"%[key,c.target,c.hero.position,c.stage.mark(c.target) if c.stage.MARKS.has(c.target) else Vector3.ZERO,c.trial.beat,c.pack.beat]); break
		# Observe the exact live gates without changing the chapter or actor state.
		if c.mode=="use" and c.target=="outer_door" and c.age>0.1:
			var near:=c._planar_delta(c.hero.position,c.stage.mark("outer_door")).length()<c.USE_REACH
			var g_shown:=c.presentation.marker.visible and c.presentation.cue_key=="G"
			lesson_checks["door_match"]=lesson_checks.get("door_match",true) and near==g_shown
			lesson_checks["door_near" if near else "door_far"]=true
		if c.chapter==4 and c.target=="wedge" and c.trial.beat==c.Trial.Beat.SPIN:
			var pin:Vector3=c.trial.art.pin.global_position
			var facing:Vector3=c.hero.position.direction_to(pin)
			if c.trial.pin_open and c._planar_delta(pin,c.hero.position).length()<1.4:
				if not lesson_checks.has("j_rejected"):
					lesson_checks["j_rejected"]=not c.trial.manual_strike(facing)
			elif not c.trial.pin_open and not lesson_checks.has("closed_q_rejected"):
				lesson_checks["closed_q_rejected"]=not c.trial.crosscut_strike(facing,c.crosscut.delivery)
		if c.chapter==6 and c.age>.1:
			lesson_checks["hp_visible"]=lesson_checks.get("hp_visible",false) or (c.hp<c.max_hp and c.presentation.health_visible)
		_observe_lesson(c)
		# One chronological clip per chapter. Keep every actionable interval
		# from entrance through success, plus the visible result. In particular
		# the hounds encounter is never cut while it remains active.
		if lesson_capture:
			var phase := "%02d-play"%(c.chapter+1)
			var active := c.mode in ["walk","use","strike","encounter"] or (c.chapter==1 and c.target=="door_opening")
			if c.chapter==6 and c.presentation.health_visible and not lesson_frames.has(phase): active=true
			if active:
				lesson_clip=phase
				if not lesson_frames.has(phase):
					lesson_frames[phase]=0
					DirAccess.make_dir_recursive_absolute(output.path_join(phase))
				lesson_tail=48
		var lesson_tick:=lesson_capture and lesson_clip!="" and tick%4==0
		var prompt_id := "%02d-%s-%s"%[c.chapter+1,c.target,c.presentation.cue_key.replace(" ","_")]
		var lesson_prompt := lesson_capture and c.presentation.marker.visible and c.presentation.cue_key!="" and not lesson_prompt_shots.has(prompt_id)
		if threshold_window or sunlight_window or not _block_lesson(c,pilot,key): pilot.step(c)
		var needs_shot := not doorway_capture and not pickup_capture and SHOTS.has(key) and c.age>=.39 and not shots.has(key)
		var filming := record and c.chapter>=first_chapter and c.chapter<=last_chapter
		var film_tick := filming and (tick>=540 and tick%2==0 if threshold_window else tick%4==0)
		if sunlight_window: film_tick=filming and c.chapter==0 and c.beat>=11 and tick%2==0
		var clip_tick := combat_clips and not clip.is_empty() and tick%2==0
		var pinned_shot := not doorway_capture and c.pack.beat==c.Pack.Beat.CIRCLE and c.pack.age>=.08 and not shots.has("dogs_pinned")
		var pickup_tick := pickup_capture and c.target=="retrieve_dagger" and c.pickup_age>=0.0 and tick%2==0
		var pickup_contact_tick := pickup_capture and c.target=="retrieve_dagger" and c.dagger_state==4 and not pickup_shot
		var doorway_tick := doorway_capture and tick%2==0 and ((c.chapter==6 and c.target=="outer_door") or (c.chapter==7 and (c.beat==0 or (c.beat==1 and c.age<.60))))
		if not output.is_empty() and (film_tick or needs_shot or clip_tick or pinned_shot or pickup_tick or pickup_contact_tick or doorway_tick or lesson_tick or lesson_prompt):
			await process_frame
			await RenderingServer.frame_post_draw
			if lesson_prompt:
				lesson_prompt_shots[prompt_id]=true
				_image("prompt-"+prompt_id)
			if lesson_tick:
				_image("%s/%04d"%[lesson_clip,lesson_frames[lesson_clip]])
				lesson_frames[lesson_clip]+=1
			if doorway_tick:
				_image("door-%04d"%doorway_frames); doorway_frames+=1
			if pickup_tick:
				_image("pickup-%04d"%pickup_frames); pickup_frames+=1
			if pickup_contact_tick:
				pickup_shot=true; _image("pickup-contact")
				var screen_grip: Vector2 = c.camera.unproject_position(c._grounded_dagger_grip())
				print("PICKUP_SCREEN ",screen_grip)
			if needs_shot:
				shots[key]=true; _image(SHOTS[key])
			if film_tick: _image("frames/%05d"%frames); frames+=1
			if clip_tick:
				_image("%s/%05d"%[clip,clip_frames[clip]])
				clip_frames[clip]+=1
			if pinned_shot:
				shots["dogs_pinned"]=true
				_image("08b-hounds")
		elif tick%120==0: await process_frame
		c.vfx._process(1.0/60); c._process(1.0/60)
		c._physics_process(1.0/60); tick+=1
		if lesson_clip!="":
			lesson_tail-=1
			if lesson_tail<=0: lesson_clip=""
	pilot.drive(Vector2.ZERO)
	if sunlight_window:
		print("SL742 sunlight frames=",frames," ticks=",tick," chapter=",c.chapter," lines=",spoken.size())
		var finished_sunlight := c.chapter==1
		if current_scene: current_scene.free()
		Scratch.clear(scratch)
		quit(0 if frames>0 and finished_sunlight and errors==0 else 1)
		return
	if threshold_window:
		print("SL742 frames=",frames," ticks=",tick)
		if current_scene: current_scene.free()
		Scratch.clear(scratch)
		quit(0 if frames==300 and tick==1140 and errors==0 else 1)
		return
	print("LESSON CHECKS ",lesson_checks," clips=",lesson_frames)
	print("LESSON NEGATIVES ",blocked_lessons," observed=",lesson_seen)
	for id in ["threshold_no_move","pad_far_miss","handle_far_g","handle_no_g","dropped_sword_far_g","dropped_sword_no_g","arch_no_move","trial_no_dash","trial_no_back_hit","trial_no_sweep_dash","wedge_no_skill","core_wrong_skill","outer_door_far_g","outer_door_no_g","hounds_no_dash","hounds_no_counter","hounds_no_advance","print_no_move","descent_no_move","brent_no_move"]:
		check(blocked_lessons.get(id,false),"required negative gate exercised: "+id)
	check(lesson_seen.get("movement_learned",false) and events.has("pad_near") and events.has("pad_far"),"chapter one movement and both actual cushion strikes completed")
	check(events.has("handle") and events.has("first_meeting"),"chapter two successful handle opens meeting")
	check(lesson_seen.get("sword_picked_up",false) and events.has("dropped_sword") and events.has("arch"),"chapter three pickup equips sword before arch")
	check(lesson_seen.get("trial_%d"%c.Trial.Beat.BACK,false) and lesson_seen.get("trial_%d"%c.Trial.Beat.SWEEP,false),"chapter four successful back hit and sweep reached")
	check(events.count("wedge_broken")==1 and events.count("core_freed")==1,"chapter five and six physical success events once")
	check(events.has("outer_door"),"chapter seven successful G opens outer door")
	check(lesson_seen.get("pack_dodged",false) and lesson_seen.get("pack_guarded",false) and lesson_seen.get("pack_%d"%c.Pack.Beat.RUN,false) and events.count("hounds_gone")==1,"chapter eight dodge, guard, advance, both dogs flee")
	check(events.has("print") and events.has("descent") and events.has("brent"),"chapter nine all navigation goals reached")
	check(lesson_checks.get("door_match",false) and lesson_checks.get("door_near",false) and lesson_checks.get("door_far",false),"outer door G exactly matches usable horizontal reach")
	check(lesson_checks.get("j_rejected",false) and lesson_checks.get("closed_q_rejected",false),"ordinary strike and closed-pin crosscut cannot pass first-skill lesson")
	check(lesson_checks.get("hp_visible",false),"wounded hero has a visible reduced health bar in chapter seven")
	print("WALL CHECKS ",wall_checks," failures=",wall_failures)
	check(wall_checks.size()==9 and wall_failures.is_empty(),"all nine chapters: visible human and dog bodies outside wall boxes")
	check(barrier_ok and barrier_ticks>0,"hero and carrier remain within raised barrier clearance on every recorded tick")
	check(doorway_ticks>0 and doorway_entry_gap>=0.0 and doorway_min_gap>=0.0,"door approach and chapter eight entrance: hero-Lina body overlap zero; entry gap=%.4fm min gap=%.4fm across %d ticks"%[doorway_entry_gap,doorway_min_gap,doorway_ticks])
	check(pack_clear and pack_ticks>0,"dog-human body radii do not overlap on every active pack tick; min gap=%.4f"%min_body_gap)
	check(rock_clear and pack_ticks>0,"Lina remains outside the rock bounds every active pack tick; min gap=%.4f"%min_rock_gap)
	check(min_other_body_gap>=-.003 and pack_ticks>0,"dog-dog and hero-Lina radii do not overlap; min gap=%.4f"%min_other_body_gap)
	check(min_other_rock_gap>=-.003 and pack_ticks>0,"hero and dogs remain outside the rock; min gap=%.4f"%min_other_rock_gap)
	check(dagger_hold_ticks>30 and dagger_hold_ok and dagger_grip_error<.15,"dagger uses one visible broad-faced blade at the actual palm; max grip offset=%.4fm"%dagger_grip_error)
	check(practice_drop_ticks>=10 and practice_on_floor,"after the cut-in the practice blade leaves the hand and rests on the floor")
	check(visual_events.count("dagger_collected")==1 and carried_ticks>120 and pickup_gap<.16 and pickup_height>.60,"Lina reaches the grounded grip then rises carrying it; contact gap=%.3fm lift=%.3fm"%[pickup_gap,pickup_height])
	check(pickup_pose_ticks>60 and pickup_head_over_hip>.10 and pickup_head_above_ground>.35,"pickup keeps head above pelvis and ground; min %.3fm / %.3fm"%[pickup_head_over_hip,pickup_head_above_ground])
	check(pickup_contact<.16,"actual palm reaches the grounded handle; gap=%.3fm"%pickup_contact)
	check(pickup_clearance>=-.003,"Lina clears the hero on her way to the blade; min gap=%.3fm"%pickup_clearance)
	check(visual_events.count("dagger_released")==1 and visual_events.count("dagger_landed")==1 and dagger_air_ticks>=35 and dagger_land_ticks>30 and dagger_release_near and dagger_landing_distance>=1.0 and dagger_landing_in_frame and dagger_separation<6.0 and dagger_ground_error<.005,"dagger releases once, flies independently, settles inside camera on ground; landing separation=%.3fm"%dagger_landing_distance)
	check(visual_events.count("wrist_lower_start")==1 and visual_events.count("wrist_lower_end")==1 and wrist_ticks>=50 and wrist_step_max<.075 and wrist_start.distance_to(wrist_end)>.20 and wrist_camera_delta_max<.25,"wrist lowers across %d ticks without snapping; max hand step=%.4fm total=%.3fm camera change=%.3f"%[wrist_ticks,wrist_step_max,wrist_start.distance_to(wrist_end),wrist_camera_delta_max])
	print("CONTACTS ",contacts)
	check(seen.size()==9 and c.mode=="done","played all nine chapters to the downhill bend")
	check(Array(spoken)==expected and expected.size()>60,"speaker and text of every displayed line match the signed-off script")
	print("EVENTS ",events)
	check(events.count("first_meeting")==1 and events.find("core_freed")<events.find("blackout") and events.find("blackout")<events.find("wrist_voice"),"one meeting, core freed, blackout, then the voice at the wrist")
	if c.mode=="done":
		await process_frame; await process_frame
		var brent := current_scene as Game
		check(brent!=null and brent.mode==Game.Mode.OPENING and brent.elapsed==0,"descent enters Brent's first-day conversation before the clock")
		if output!="" and brent:
			await RenderingServer.frame_post_draw; _image("10-brent")
			if record:
				for i in 15: _image("frames/%05d"%frames); frames+=1
		var restored := Entry.Profile.new(path)
		check(restored.data.prologue_complete,"completion survives a profile reload")
		check(brent!=null and brent.level==1 and brent.xp==0 and restored.expedition_checkpoint().is_empty(),
			"tutorial card and XP do not pre-seed the Brent run or its saved checkpoint")
		if brent != null:
			brent._start_run({}, "sword")
			var checkpoint := Game.Checkpoint.capture(brent, 1)
			check(brent.profile.save_expedition_checkpoint(checkpoint), "Brent expedition checkpoint can be written")
			var saved := Entry.Profile.new(path).expedition_checkpoint()
			var growth: Dictionary = saved.get("mb_progression", {})
			var card: Dictionary = growth.get("action_loadout", {}).get("cards", {}).get("0", {})
			check(growth.get("level") == 1 and growth.get("xp") == 0
				and card.get("card") == "crosscut" and card.get("tags") == [null, null],
				"Brent checkpoint reloads the normal starter without the tutorial tag")
		current_scene.free(); paused=false
		var replay := _open(path)
		check(not replay.has_node("Cradle"),"completed slot bypasses the entire tutorial")
		await process_frame; await process_frame
	if current_scene: current_scene.free()
	Scratch.clear(scratch)
	print("First outing: ",tick/60.0,"s; ",spoken.size()," lines; ",shots.size()," shots; ",errors," failures")
	quit(1 if errors else 0)

extends SceneTree

const Entry := preload("res://prologue/entry.gd")
const Cradle := preload("res://prologue/escape.gd")
const Pilot := preload("input_pilot.gd")

# Physical chapter entrances measured on the continuous walk, relative to their landmarks.
const ENTRANCES := ["seat", "sunlight", "sunlight", "arch", "partition", "wedge", "wedge", "outer_door", "hounds"]
const OFFSETS := [Vector2(.89,.45), Vector2(-.35,.64), Vector2(.85,.75), Vector2(-.64,-.40),
	Vector2(-4.40,-2.00), Vector2(.96,.056), Vector2(.96,.056), Vector2(-.78,.59), Vector2(3.41,-.61)]

var failures := 0
var opaque_mesh_counts := {}
var sight_intersection := false


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	print("PASS " if ok else "FAIL ", message)
	if not ok:
		failures += 1


func check_entry(c: Cradle, number: int) -> void:
	var i := number - 1
	var pos := c.stage.mark(ENTRANCES[i]) + Vector3(OFFSETS[i].x, 0, OFFSETS[i].y)
	pos.y = c.stage.ground(pos.x)
	check(c.chapter == i and c.beat == 0 and c.hero.position.distance_to(pos) < .15, "first beat and entry position")
	check(c.armed == (number == 2 or number >= 4), "practice sword in hand")
	check(c.stage.steel.visible == (number in [1, 3]), "practice sword on rack or floor")
	check(c.stage.lina.visible == (number >= 3), "Lina has arrived")
	var companion_anchors := {3: ["sunlight", Vector2(-.32,.80)], 4: ["arch", Vector2(-2.04,-1.40)],
		5: ["outer_door", Vector2(-.40,.55)], 6: ["outer_door", Vector2(-.40,.55)],
		7: ["outer_door", Vector2(-.40,.55)], 8: ["outer_door", Vector2(-1.60,2.60)],
		9: ["hounds", Vector2(1.22,.59)]}
	if companion_anchors.has(number):
		var companion: Array = companion_anchors[number]
		var delta := c.stage.lina.position - c.stage.mark(companion[0])
		check(Vector2(delta.x, delta.z).distance_to(companion[1]) < .15, "companion at the chapter entrance")
	check(c.stage.partitions_up == (number in [5, 6]), "trial partition")
	check(c.stage.powered.visible == (number < 7) and c.vfx.cuff.visible == (number >= 8), "hall light and wrist")
	var expected_light := .81 if number == 9 else .12 if number >= 7 else .43
	check(is_equal_approx(c.stage.lamp.light_energy, expected_light), "interior, blackout or daylight")
	if number == 9:
		check(is_equal_approx(c.stage.env.ambient_light_energy, .80), "soft fill on the slope")
	var trial_beats := [c.Trial.Beat.OFF, c.Trial.Beat.OFF, c.Trial.Beat.OFF, c.Trial.Beat.OFF,
		c.Trial.Beat.PASSED, c.Trial.Beat.LAST_ARM, c.Trial.Beat.DARK, c.Trial.Beat.DARK, c.Trial.Beat.DARK]
	check(c.trial.beat == trial_beats[i], "machine is in the playable phase")
	check(c.happened.has("trial") == (number >= 5) and c.happened.has("wedge") == (number >= 6)
		and c.happened.has("core") == (number >= 7) and c.happened.has("hounds") == (number == 9), "completed encounters")
	check((c.dagger_state == 4) == (number == 9), "retrieved dagger")
	var sound := c.cradle_audio
	check(sound.dark == (number >= 7) and not sound.silent and sound.wrist == (number >= 8),
		"room power and wrist audio match the chapter entrance")
	if sound.enabled:
		check(sound.room.playing == (number < 7) and sound.arm.playing == (number == 6)
			and sound.wind.playing == (number >= 7), "chapter entrance loops")
		if number >= 7:
			var exterior_gain := 3.0 if number >= 8 else 0.0
			check(is_equal_approx(sound.wind.volume_db, sound.LEVELS.wind + exterior_gain), "chapter entrance wind level")
	if number >= 7:
		check(sound.scheduled.is_empty(), "entrance does not replay pre-chapter sounds")


func check_exit(c: Cradle, number: int) -> void:
	match number:
		1, 3:
			check(c.armed and not c.stage.steel.visible, "leaves with the practice sword")
		2:
			check(c.stage.lina.visible and not c.armed and c.stage.drop_age >= c.stage.DROP_TIME, "Lina inside, sword on the floor")
		4:
			check(c.happened.has("trial") and c.trial.beat == c.Trial.Beat.PASSED, "trial passed")
		5:
			check(c.happened.has("wedge") and c.trial.beat == c.Trial.Beat.LAST_ARM, "wedge broken")
		6:
			check(c.happened.has("core") and not c.stage.powered.visible, "core removed and power cut")
		7:
			check(c.filled and c.vfx.cuff.visible, "wrist received the remaining light")
		8:
			check(c.happened.has("hounds") and c.dagger_state == 4, "dogs fled and Lina recovered her dagger")
		9:
			check(c.mode == "done", "reached the bend overlooking Brent")
			check(c.chief.dodges >= 3 and c.chief.horn_health==0 and not c.chief.horn.visible and c.chief.health==0, "three genuine dodge windows, detached horn, boss defeated")
			check(c.tutorial_artifact.get("instance")=="moss_charm" and c.chief.player_max==180.0 and c.chief.regen==1.0 and c.chief.player_hp>0.0, "existing artifact granted once, maximum health and regeneration applied")


# Shape the actual displayed string at widths that would otherwise break
# between 이 and 길, including the wrist-card and ordinary dialogue sizes.
func check_descent_wrap(c: Cradle) -> void:
	const Wrap := preload("res://ui/korean_wrap.gd")
	var label := c.presentation.words
	var source := "아가씨, 좀 천천히요! 얘는 이 길 처음이에요!"
	check(c.line == source and label.text.replace(Wrap.JOINER, "") == source,
		"chapter nine corrected spelling matches the actual displayed text")
	check(label.autowrap_mode == TextServer.AUTOWRAP_WORD, "tutorial wraps at words, not arbitrary characters")
	var font := label.get_theme_font("font")
	var all_kept := true
	for font_size: int in [19, 23]:
		var split_width := font.get_string_size("아가씨, 좀 천천히요! 얘는 이", HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 1.0
		for width: float in [200.0, 295.0, split_width, label.size.x]:
			var paragraph := TextParagraph.new()
			paragraph.break_flags = TextServer.BREAK_WORD_BOUND | TextServer.BREAK_MANDATORY
			paragraph.width = width
			paragraph.add_string(label.text, font, font_size)
			var kept := false
			for i in paragraph.get_line_count():
				var span := paragraph.get_line_range(i)
				var line := label.text.substr(span.x, span.y - span.x).replace(Wrap.JOINER, "")
				kept = kept or "이 길" in line
			all_kept = all_kept and kept
	check(all_kept, "이 길 stays on one shaped line at narrow and ordinary widths")


# Test against actual visible mesh triangles, using the orthographic ray for
# each subject rather than a ray from the camera's centre.
func sight_blocked(camera: Camera3D, at: Vector3, blockers: Array[MeshInstance3D], faces: Dictionary) -> bool:
	var target := at + Vector3.UP * .9
	var origin := camera.project_ray_origin(camera.unproject_position(target))
	for mesh in blockers:
		if not mesh.is_visible_in_tree() or mesh.mesh == null:
			continue
		var inverse := mesh.global_transform.affine_inverse()
		var a := inverse * origin
		var b := inverse * target
		if mesh.mesh.get_aabb().intersects_segment(a, b) == null:
			continue
		var triangles: PackedVector3Array = faces[mesh]
		for i in range(0, triangles.size(), 3):
			if Geometry3D.segment_intersects_triangle(a, b, triangles[i], triangles[i+1], triangles[i+2]) != null:
				sight_intersection = true
				var mat := mesh.material_override
				if mat is BaseMaterial3D and mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and mat.albedo_color.a <= .4:
					break
				if mat is ShaderMaterial and mat.get_shader_parameter(&"cutaway_opacity") != null and mat.get_shader_parameter(&"cutaway_opacity") <= .4:
					break
				opaque_mesh_counts[mesh.get_path()] = opaque_mesh_counts.get(mesh.get_path(), 0) + 1
				return true
	return false


func run() -> void:
	var number := 0
	var output := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--chapter="):
			number = int(arg.trim_prefix("--chapter="))
		if arg.begins_with("--capture-dir="):
			output = arg.trim_prefix("--capture-dir=")
	if number < 1 or number > 9:
		push_error("Pass -- --chapter=1..9")
		quit(1)
		return
	var movie := not Engine.get_write_movie_path().is_empty()
	var spoor_clip := movie and number==9 and "--spoor-clip" in OS.get_cmdline_user_args()
	var pilot := Pilot.new(root)
	pilot.miss_first_charge = "--miss-first-charge" in OS.get_cmdline_user_args()
	root.size = Vector2i(1280, 720)
	root.content_scale_size = root.size
	var entry := preload("res://prologue/entry.tscn").instantiate() as Entry
	root.add_child(entry)
	current_scene = entry
	var c := entry.get_node_or_null("Cradle") as Cradle
	if c == null:
		check(false, "normal debug entry accepts --chapter")
		quit(1)
		return
	c.set_physics_process(false)
	c.set_process(false)
	c.vfx.set_process(false)
	check(entry.profile == null and not has_meta(Entry.Slots.ACTIVE_PATH), "practice has no campaign save")
	check_entry(c, number)
	check(c.stage.walls.overlaps(c.hero.global_position,c.HUMAN_RADIUS).is_empty(), "hero entrance outside wall footprints")
	if c.stage.lina.visible:
		if number == 8:
			check(c._planar_delta(c.hero.global_position,c.stage.lina.global_position).length() >= 2.0*c.HUMAN_RADIUS, "chapter eight entrance: no hero-Lina body overlap")
		check(c.stage.walls.overlaps(c.stage.lina.global_position,c.HUMAN_RADIUS).is_empty(), "companion entrance outside wall footprints")
	var opaque_dialogue := not c.presentation.card.visible or is_equal_approx(c.presentation.card.modulate.a, 1.0)
	var captured_warning := false
	if not output.is_empty():
		DirAccess.make_dir_recursive_absolute(output)
		if c.mode in ["use", "walk", "strike", "encounter"]:
			c._point_to_goal()
		await process_frame
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		check(image.get_size() == Vector2i(1280, 720) and
			image.save_jpg(output.path_join("%02d-start.jpg" % number), .88) == OK, "1280x720 chapter entrance")

	var bend_reached := false
	var bend_entry := c.hero.position
	var bend_turn := Vector3.ZERO
	var bend_exit := Vector3.ZERO
	var spoor_during_hounds := false
	var dog_spoor_during_combat := false
	var dog_spoor_warning := false
	var spoor_inspected := false
	var spoor_left := false
	var saved := {}
	if number == 8:
		var pin := c.stage.get_node("PinRock") as MultiMeshInstance3D
		check(pin.custom_aabb.size.y <= .30 and pin.custom_aabb.size.y > .15, "pin stone stays low in quarter view")
		var center := c.stage.pin_rock_center
		var start := center - Vector3(3,0,0)
		var goal := center + Vector3(3,0,0)
		var stopped := c.stage.wall_move(start,goal,c.HUMAN_RADIUS)
		check(stopped.x < center.x and c.stage.pin_rock_clearance(stopped,c.HUMAN_RADIUS)>=-.003, "pin stone footprint stops swept movement outside the scripted pack")
	var captured_pack := {}
	var last_pack_beat := -1
	var wall_failure := ""
	var doorway_min_gap := INF
	var doorway_ticks := 0
	var ticks := 0
	var control_ticks := 0
	var input_ticks := 0
	var last_trace := ""
	var sight_blockers: Array[MeshInstance3D] = []
	var sight_faces := {}
	if number == 4:
		sight_blockers.append_array(c.trial.art.trainer_meshes())
		sight_blockers.append(c.stage.barrier)
		for node in c.stage.barrier.find_children("*", "MeshInstance3D", true, false):
			sight_blockers.append(node)
		for node in c.stage.hall.get_node("TrainingPillar").find_children("*", "MeshInstance3D", true, false):
			sight_blockers.append(node)
		for mesh in sight_blockers.duplicate():
			if mesh.mesh == null:
				sight_blockers.erase(mesh)
			else:
				sight_faces[mesh] = mesh.mesh.get_faces()
	var sight_ticks := 0
	var blocked_ticks := 0
	var intersecting_ticks := 0
	var min_practice_gap := INF
	var practice_progress := -1
	var last_progress_tick := 0
	var practice_started := -1
	var captured_practice_hits := 0
	var captured_received_hits := 0
	var contact_history: Array[Image] = []
	var contact_pending: Array[Dictionary] = []
	var seen := {}
	var finished_encounters: Array[String] = []
	var raid_observed := {"casts": 0, "hp_start": -1.0, "hp_gain": 0.0, "previous_hp": -1.0, "waves": []}
	c.growth.runner.actions.started.connect(func(_owner, spec, _aim, _windup, _recovery):
		if c.gate_raid.active and spec.has("card"): raid_observed.casts += 1)
	c.gate_raid.raid.wave_started.connect(func(n): raid_observed.waves.append(n))
	var meeting_frames := 0
	var meeting_valid := true
	var meeting_returned := false
	c.encounter_finished.connect(func(id: String): finished_encounters.append(id))
	while c.chapter == number - 1 and ticks < 60 * 120:
		if number == 7 and c.beat == 3 and not seen.has(3):
			check(c.presentation.wrist_line and c.cradle_audio.wrist, "first mother line comes from the wrist card")
		if number == 9 and c.beat in [11, 15] and not seen.has(c.beat):
			var card := c.presentation.card
			check(c.presentation.nameplate.text == "어머니" and card.visible and c.mode == "line",
				"chapter nine mother speaks at beat %d" % c.beat)
			check(not c.presentation.wrist_line and absf(card.position.y + card.size.y - (c.presentation.size.y - 22.0)) <= 1.0,
				"chapter nine mother uses bottom card without a speaker tail at beat %d" % c.beat)
			check(c.cradle_audio.wrist, "mother voice remains on the wrist audio channel")
		if number == 8 and c.beat == 4 and not seen.has(4):
			check(c.mode == "shout" and c.presentation.nameplate.text == "리나"
				and c.line == "저는 저 위로 가야 돼요. 여기서 기다려요, 제가 쫓아갈게요!"
				and c.presentation.words.text.replace(preload("res://ui/korean_wrap.gd").JOINER, "") == c.line,
				"chapter eight Lina asks Yejun to wait and uses consistent polite speech")
		# Find the descent line by its text: boss beats (#837) shift its index.
		if number == 9 and c.line == "아가씨, 좀 천천히요! 얘는 이 길 처음이에요!" and not seen.has("descent"):
			seen["descent"] = true
			check_descent_wrap(c)
		seen[c.beat] = true
		if c.stage.lina.visible and ((number==7 and c.target=="outer_door") or (number==8 and c.beat<=4 and not c._active_pack())):
			doorway_ticks+=1
			doorway_min_gap=minf(doorway_min_gap,c._planar_delta(c.hero.global_position,c.stage.lina.global_position).length()-2.0*c.HUMAN_RADIUS)
		var actors: Array[Node3D] = [c.hero,c.stage.lina]
		actors.append_array(c.stage.dogs)
		actors.append_array(c.pack.dogs)
		for actor in actors:
			if not actor.visible: continue
			var radius := c.HUMAN_RADIUS if actor==c.hero or actor==c.stage.lina else c.DOG_RADIUS
			var hits := c.stage.walls.overlaps(actor.global_position,radius)
			if not hits.is_empty() and wall_failure.is_empty():
				wall_failure = "%s %s at %s"%[actor.name,hits,actor.global_position]
		if number == 4 and c.trial.practice:
			var t := c.trial
			if practice_started<0:
				practice_started=ticks
				# A missed dodge can knock the hero toward a parked dummy.
				# Exercise the production destination function without changing the replay.
				var parked: Node3D = t.art.practice_actors[1]
				var center := parked.global_position
				var from := center + Vector3.RIGHT * (t.BODY_GAP + .20)
				var pushed: Vector3 = t._push_destination(from, Vector3.LEFT * .65)
				var gap: float = c._planar_delta(pushed, center).length() - t.BODY_GAP
				check(gap >= 0.0 and pushed.distance_to(from) > .05,
					"forced practice movement stops before parked body (gap %.3fm)" % gap)
			var progress: int = t.practice_hits[0]+t.practice_hits[1]+t.practice_hits[2]+t.practice_sweeps
			if progress>practice_progress:
				practice_progress=progress
				last_progress_tick=ticks
			if not t.practice_done or t.practice_sweeps==0:
				if ticks-last_progress_tick>17*60 or ticks-practice_started>100*60:
					check(false,"practice stalled without confirmed contact or sweep")
					break
			var state := "%d/%s/%s" % [t.practice_index,t.practice_hits,t.Beat.keys()[t.beat]]
			if state != last_trace or ticks % 120 == 0:
				print("PRACTICE ",ticks," ",state," hero=",t.to_local(c.hero.position)," actor=",t.art.carrier.position," dash=",c.dash_left," evades=",t.practice_evades," age=",t.age," end=",t.end)
				last_trace=state
			for actor in t.art.practice_actors:
				if actor.visible:
					min_practice_gap=minf(min_practice_gap,c._planar_delta(c.hero.global_position,actor.global_position).length()-t.BODY_GAP)
		if c.presentation.walking:
			control_ticks += 1
		if c.gate_raid.active:
			if raid_observed.hp_start < 0.0: raid_observed.hp_start = c.hp
			if raid_observed.previous_hp >= 0.0:
				raid_observed.hp_gain = maxf(raid_observed.hp_gain, c.hp - raid_observed.previous_hp)
			raid_observed.previous_hp = c.hp
		pilot.step(c)
		if Input.get_vector("west", "east", "north", "south").length_squared() > 0.0 or c.queued.has(&"attack") or c.queued.has(&"dash"):
			input_ticks += 1
		c.vfx._process(1.0/60)
		c._process(1.0/60)
		c._physics_process(1.0/60)
		if number == 4 and c.trial.practice and c.trial.beat < c.Trial.Beat.PASSED:
			sight_ticks += 1
			sight_intersection = false
			var blocked := sight_blocked(c.camera, c.hero.global_position, sight_blockers, sight_faces)
			for actor in c.trial.art.practice_actors:
				if actor.is_visible_in_tree():
					blocked = sight_blocked(c.camera, actor.global_position, sight_blockers, sight_faces) or blocked
			if sight_intersection: intersecting_ticks += 1
			if blocked: blocked_ticks += 1
		if number == 4 and not output.is_empty() and c.trial.practice and (captured_practice_hits < 2 or captured_received_hits < 2 or not contact_pending.is_empty()):
			await process_frame
			await RenderingServer.frame_post_draw
			var image := root.get_texture().get_image()
			for pending in contact_pending.duplicate():
				var offset: int = ticks - pending.tick
				image.save_jpg(output.path_join("%s-plus%d.jpg" % [pending.name, offset]), .88)
				if offset >= 2: contact_pending.erase(pending)
			var hit_count: int = c.trial.practice_hits.reduce(func(a, b): return a + b, 0)
			var received: int = c.trial.practice_received_hits
			var practice_shot := ""
			if hit_count > captured_practice_hits and captured_practice_hits < 2:
				captured_practice_hits = hit_count
				practice_shot = "04-strike-%d" % hit_count
			elif received > captured_received_hits and captured_received_hits < 2:
				captured_received_hits = received
				practice_shot = "04-received-%d" % received
			if not practice_shot.is_empty():
				for i in contact_history.size():
					contact_history[i].save_jpg(output.path_join("%s-minus%d.jpg" % [practice_shot, contact_history.size()-i]), .88)
				check(contact_history.size() == 2 and image.save_jpg(output.path_join(practice_shot + "-tick.jpg"), .88) == OK, practice_shot + " contact tick %d" % ticks)
				contact_pending.append({"name": practice_shot, "tick": ticks})
			contact_history.append(image)
			if contact_history.size() > 2: contact_history.pop_front()
		if c.presentation.card.visible:
			opaque_dialogue = opaque_dialogue and is_equal_approx(c.presentation.card.modulate.a, 1.0)
		# Capture the actual chapter-five warning as soon as player movement reveals it.
		if number == 5 and c.chapter == 4 and c.beat == 1 and not captured_warning and not output.is_empty():
			captured_warning = true
			check(c.presentation.card.visible and c.presentation.walking, "warning shown without stopping player control")
			await process_frame
			await RenderingServer.frame_post_draw
			var warning := root.get_texture().get_image()
			check(warning.get_size() == Vector2i(1280, 720) and
				warning.save_jpg(output.path_join("05-warning.jpg"), .88) == OK, "1280x720 first warning frame")
		ticks += 1
		if number==9 and c.target=="print" and c.hero.position.distance_to(c.stage.mark("bend"))<1.0:
			if not bend_reached: bend_turn=c.hero.position
			bend_reached=true
		if number==9 and c.beat==2 and bend_exit==Vector3.ZERO:
			bend_exit=c.hero.position
		if number==8 and c.chapter==7:
			var dog_tracks: bool = c.stage.spoor_ground.get_shader_parameter("dog_tracks") == true
			if c.beat<=4 and dog_tracks:
				dog_spoor_during_combat=true
			if c.beat==7 and c.mode=="line":
				dog_spoor_warning=dog_spoor_warning or (dog_tracks and c.presentation.card.visible and not c.stage.spoor_ground.get_shader_parameter("borg_tracks"))
		if number==8 and c.chapter==7 and (c.stage.borg_spoor.visible or c.stage.spoor_ground.get_shader_parameter("borg_tracks")):
			spoor_during_hounds=true
		if number==9 and c.beat in [3,4] and c.mode=="line":
			spoor_inspected = spoor_inspected or (c.stage.borg_spoor.visible and is_equal_approx(c.inspect_age,c.PICKUP_CONTACT) and c.dagger_state==4)
		if number==9 and c.beat==7 and c.mode=="line" and c.inspect_age<0.0:
			spoor_left=true
		if not output.is_empty():
			var shot := ""
			if number==8 and c.beat==4 and c.mode=="shout" and c.age>.75:
				shot="08-lina-chase"
			elif number==8 and c.beat==4 and c.pack.beat==c.Pack.Beat.LEAD and c.pack.age>.2:
				shot="08-fight"
			elif number==8 and c.beat==7 and c.mode=="line" and c.age>.75:
				shot="08-warning-tracks"
			elif number==8 and c.beat==11 and c.mode=="line" and c.age>.65:
				shot="08-end"
			elif number==9 and c.target=="print" and c.hero.position.distance_to(c.stage.mark("bend"))<1.0:
				shot="09-bend"
			elif number==9 and c.beat==3 and c.mode=="line" and c.age>.8:
				shot="09-tracks"
			elif number==9 and c.beat==7 and c.mode=="line" and c.age>.75:
				shot="09-standing"
			elif number==9 and c.beat in [10,11,12,15] and c.mode=="line" and c.age>.75:
				shot="09-dialogue-%02d" % c.beat
			if not shot.is_empty() and not saved.has(shot):
				saved[shot]=true
				if c.presentation.card.visible:
					for frame in 60:
						if c.presentation.card.modulate.a>=.99: break
						await process_frame
				await process_frame
				await RenderingServer.frame_post_draw
				var image := root.get_texture().get_image()
				check(image.get_size()==Vector2i(1280,720) and image.save_jpg(output.path_join(shot+".jpg"),.88)==OK,shot+" screenshot")
		if spoor_clip and c.beat==6 and c.age>1.3:
			check(spoor_inspected and spoor_left,"spoor clip includes kneel and rise")
			entry.free()
			quit(1 if failures else 0)
			return
		if number == 8 and not output.is_empty() and c._active_pack() and not captured_pack.has(c.pack.beat) and c.pack.age > .12:
			captured_pack[c.pack.beat] = true
			await process_frame
			await RenderingServer.frame_post_draw
			var frame := root.get_texture().get_image()
			check(frame.get_size() == Vector2i(1280,720) and frame.save_jpg(output.path_join("08-pack-%02d.jpg" % c.pack.beat),.84) == OK, "pack frame %d" % c.pack.beat)
		if movie and number == 8 and c.pack.beat != last_pack_beat:
			last_pack_beat = c.pack.beat
			print("PACK_PHASE ", last_pack_beat, " tick=", ticks)
		if number == 2:
			if c.mode == "hold" and c.target == "first_meeting":
				meeting_frames += 1
				var still := c.presentation.backdrop
				meeting_valid = meeting_valid and still.visible and still.texture != null and still.texture.get_size() == Vector2(1280, 720) and not c.presentation.card.visible and not c.presentation.marker.visible and not c.presentation.walking and c.cradle_audio.silent
			elif meeting_frames > 0 and not meeting_returned:
				meeting_returned = true
				check(not c.presentation.backdrop.visible, "returns to live 3D after the still")
		if c.chapter != number - 1:
			break
		if movie and ticks % 2 == 0:
			await process_frame
		elif not movie and ticks % 120 == 0:
			await process_frame
	pilot.drive(Vector2.ZERO)
	var expected := 0
	var missing := []
	for index in c.story[number - 1].size():
		var beat: Variant = c.story[number - 1][index]
		if not (beat is Dictionary and beat.has("cue")):
			expected += 1
			# A wedge hit during the shout completes the following encounter in the
			# same physics tick. Its completion signal is observable even then.
			if not seen.has(index) and not (beat is Dictionary and beat.get("encounter", "") in finished_encounters):
				missing.append(index)
	check(missing.is_empty(), "played each interactive and spoken beat (%d/%d), missed %s" % [expected-missing.size(), expected, missing])
	check(c.chapter == number and (number < 9 or c.mode == "done"), "reached the chapter exit using player input")
	if number == 2:
		check(meeting_frames >= 107 and meeting_frames <= 109 and meeting_valid, "1280x720 still alone during the 1.8 second silent hold (%d ticks)" % meeting_frames)
		check(meeting_returned, "first meeting returns to gameplay")
	check_exit(c, number)
	if number == 9:
		check(raid_observed.waves == [1, 2], "both gate waves spawned on the chapter path")
		check(raid_observed.casts > 0, "selected card used during gate raid")
		check(raid_observed.hp_gain > 0.0, "boss moss charm regenerated health during gate raid")
	if number == 4:
		if pilot.miss_first_charge:
			check(c.trial.practice_received_hits > 0, "deliberate missed dodge produced a real hit")
		check(c.trial.practice_hits == [2,3,3] and c.trial.practice_done, "all three practice opponents defeated by contact")
		check(c.trial.practice_evades >= 8 and c.trial.practice_sweeps >= 1, "charge and sweep escapes require actual dash displacement")
		print("chapter four input ticks %d/%d (%.1f%%)" % [input_ticks,ticks,100.0*input_ticks/maxi(1,ticks)])
		check(float(control_ticks)/maxi(1,ticks) >= .60, "chapter four control time %d/%d (%.1f%%)" % [control_ticks,ticks,100.0*control_ticks/maxi(1,ticks)])
		print("opaque meshes: ", opaque_mesh_counts)
		check(intersecting_ticks > 0 and blocked_ticks == 0, "practice opaque sight blocked ticks %d/%d intersecting (%d total)" % [blocked_ticks, intersecting_ticks, sight_ticks])
		check(min_practice_gap >= -.003, "minimum visible practice body clearance %.3fm" % min_practice_gap)
	if number==8:
		check(not spoor_during_hounds,"Borg spoor never visible in chapter eight")
		check(not dog_spoor_during_combat,"dog spoor stays hidden during the fight")
		check(dog_spoor_warning,"small dog spoor revealed during the warning, not Borg hoofprints")
	if number==9:
		check(bend_reached,"hero reaches bend before entering the clearing")
		var across: Vector3 = c.Field.ACROSS_N
		check(bend_reached and bend_exit!=Vector3.ZERO and (bend_turn-bend_entry).dot(across)<-.75 and (bend_exit-bend_turn).dot(across)>3.0,"traversal turns left on screen then right beyond shoulder")
		check(spoor_inspected,"Lina holds the kneeling inspection during Borg dialogue")
		check(spoor_left,"Lina stands again before inviting hero to Brent")
	check(opaque_dialogue, "dialogue stays opaque from the first visible tick")
	if number == 5 and not output.is_empty():
		check(captured_warning, "chapter five warning was captured")
	if number in [7,8]:
		check(doorway_ticks>0 and doorway_min_gap>=0.0, "door approach/exit: zero hero-Lina overlap, min gap %.4fm" % doorway_min_gap)
	check(wall_failure.is_empty(), "visible actors outside wall footprints on every tick: "+wall_failure)
	print("Chapter %d: %d ticks, %d failures" % [number, ticks, failures])
	entry.free()
	quit(1 if failures else 0)

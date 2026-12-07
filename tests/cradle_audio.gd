extends SceneTree

const Sound := preload("res://prologue/cradle_audio.gd")
var errors := 0
var played: Array[String] = []

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ",label)
	if not ok: errors+=1

func run() -> void:
	await check_wrist_card()
	var sound := Sound.new()
	root.add_child(sound)
	sound.set_process(false)
	sound.sounded.connect(func(id: String): played.append(id))
	var rig := Skeleton3D.new()
	root.add_child(rig)
	rig.add_bone("hand_l")
	rig.set_bone_pose_position(0, Vector3(-.4,1.0,.15))
	sound.start(rig,true)
	for id in ["room","arm","wind"]:
		var clip: AudioStreamWAV = sound.bank[id]
		var pcm := clip.data
		var edge := absi(pcm.decode_s16(0)-pcm.decode_s16(pcm.size()-2))
		check(clip.format==AudioStreamWAV.FORMAT_16_BITS and not clip.stereo and edge<=4, "%s PCM loop seam <=4 samples (actual %d)"%[id,edge])
	check(sound.bank.room.get_length()>12.0,"room loop exceeds 12 seconds")
	check(sound.bank.wind.get_length()>=40.0,"wind loop exceeds 40 seconds")
	var wind_pcm: PackedByteArray = sound.bank.wind.data
	check(wind_pcm.decode_s16(0)==wind_pcm.decode_s16(wind_pcm.size()-2),"wind PCM loop seam is exactly zero")
	check(played==["room"],"room loop starts")
	sound.cue("handle")
	check(played.has("door"),"door is audible before eye contact")
	sound.cue("first_meeting")
	played.clear()
	sound._process(1.8)
	check(sound.silent and sound.scheduled.is_empty() and played.is_empty() and not sound.room.playing,"cutin clears pending sounds and room")
	sound.cue("sword_drop")
	sound._process(.17)
	check(played.is_empty(),"no cue before blade contact")
	sound._process(.02)
	check(played==["sword_drop"],"blade contact is the first cue")
	sound._process(.25)
	check(played==["sword_drop","breath"],"breathing follows the blade")
	sound._process(.64)
	check(played==["sword_drop","breath","room"],"room resumes only after the breath")
	sound._process(2.0) # Finish the rear-door sequence before testing the independent core beat.
	played.clear()
	sound.dialogue("어머니","너 아까 손 짚었지? 손 좀 보…….",3.0)
	sound.contact(&"core")
	check(played==["core"],"core contact has no simultaneous mother cue")
	sound._process(.9)
	check(played==["core"],"mother waits until impact has ended")
	sound._process(.06)
	check(played==["core","mother_room"],"mother resumes after impact")
	sound._process(1.74)
	sound.cue("blackout")
	played.clear()
	sound._process(1.0)
	check(sound.dark and sound.silent and not sound.room.playing and not sound.arm.playing and played.is_empty(),"power cut removes ambience and pending tail, with one second of silence")
	sound._process(.13)
	check(played==["latch"],"latch follows the silence")
	sound._process(1.4)
	check(played.has("wind") and sound.wind.playing and not sound.room.playing,"a quiet wind bed replaces the powered ambience after the pause")
	played.clear()
	sound.dialogue("어머니","손바닥은?",2.5)
	check(played.is_empty(),"dead room cannot speak before wrist activation")
	sound.cue("wrist_voice")
	sound.dialogue("어머니","손바닥은? 좀 펴 봐. 많이 까졌니?",3.0)
	sound._process(.01)
	check(played==["mother_near"] and sound.near.global_position.distance_to(rig.to_global(rig.get_bone_global_pose(0).origin))<.001,"wrist voice is dry and follows left hand bone")
	sound._cut()
	for player in sound.voices:
		player.stream = null
	sound.room.stream = null
	sound.arm.stream = null
	sound.near.stream = null
	sound.wind.stream = null
	sound.mother.stream = null
	# The mixer releases stopped playback on its audio thread.
	await create_timer(.25).timeout
	sound.free()
	rig.free()
	await process_frame
	await create_timer(.10).timeout
	quit(1 if errors else 0)


func check_wrist_card() -> void:
	root.size = Vector2i(1280,720)
	root.content_scale_size = root.size
	var ui := preload("res://prologue/presentation.gd").new()
	root.add_child(ui)
	ui.show_line("어머니","손바닥은? 좀 펴 봐. 많이 까졌니?",true)
	await process_frame
	var hero := Rect2(560,195,150,255)
	for lina: Rect2 in [Rect2(724,205,118,220), Rect2(410,205,118,220)]:
		ui.place_wrist(Vector2(622,310),hero,lina)
		var panel := ui.card.get_rect()
		check(not panel.intersects(hero) and not panel.intersects(lina),"wrist panel clears both silhouettes")
		check((panel.get_center().x < hero.get_center().x) == (lina.position.x > hero.position.x),
			"wrist panel takes the side away from Lina")
	ui.size = Vector2(560,720)
	ui.place_wrist(Vector2(255,313),Rect2(200,200,120,240),Rect2(370,230,110,210))
	var narrow := ui.card.get_rect()
	check(Rect2(Vector2.ZERO,ui.size).encloses(narrow) and narrow.end.y <= 200,
		"wrist panel fits above the actors when both sides are too narrow")
	ui.free()

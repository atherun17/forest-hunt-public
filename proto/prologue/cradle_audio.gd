extends Node
## Local SFX conductor for the authored first outing. No spoken dialogue.
## All voices share the game's SFX volume; no global bus muting.
const ROOT := "res://assets/sfx/cradle/"
const LEVELS := {
	"dishes": -9.0, "tray": -14.0, "crystal": -14.0, "leaves": -15.0,
	"gravel": -12.0, "door": -7.0, "sword_drop": 5.0, "breath": -12.0,
	"scratch": -12.0, "pad": -4.0, "wedge": -5.0, "latch": -7.0,
	"core": -5.0, "mother_room": 8.0, "mother_near": -1.0,
	"room": -15.0, "arm": -9.0, "wind": -19.0,
	"gravel2": -12.0, "gravel3": -12.0,
}
signal sounded(id: String)
var enabled := true
var silent := false
var dark := false
var wrist := false
var scheduled: Array[Dictionary] = []
var voices: Array[AudioStreamPlayer] = []
var room := AudioStreamPlayer.new()
var arm := AudioStreamPlayer.new()
var near := AudioStreamPlayer3D.new()
var mother := AudioStreamPlayer.new()
var wind := AudioStreamPlayer.new()
var foot_index := 0
var wrist_rig: Skeleton3D
var wrist_bone := -1
var bank: Dictionary = {}


func _ready() -> void:
	for id in LEVELS:
		bank[id] = load(ROOT + id + ".wav")
	for player in [room, arm, near, mother, wind]:
		player.bus = &"SFX"
		add_child(player)
	near.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	# Isometric camera stays 26m away; no distance cutoff for the wrist.
	near.max_distance = 0.0
	near.panning_strength = 1.8
	for i in 10:
		var player := AudioStreamPlayer.new()
		player.bus = &"SFX"
		add_child(player)
		voices.append(player)


func start(rig: Skeleton3D, playback: bool, powered := true) -> void:
	enabled = playback
	wrist_rig = rig
	if rig: wrist_bone = rig.find_bone(&"hand_l")
	if powered:
		_loop(room, "room")


func _process(delta: float) -> void:
	if is_instance_valid(wrist_rig) and wrist_bone >= 0:
		near.global_position = wrist_rig.to_global(wrist_rig.get_bone_global_pose(wrist_bone).origin)
	# Dispatch in insertion order. Cut transitions clear all pending cues.
	var pending: Array[Dictionary] = []
	for event in scheduled:
		event.left -= delta
		if event.left <= 0.0:
			match event.id:
				"resume_room":
					silent = false
					if not dark: _loop(room, "room")
				"allow":
					silent = false
				"wind":
					_loop(wind, "wind")
				_:
					_play(event.id, event.gain, true)
		else:
			pending.append(event)
	scheduled = pending


func _loop(player: AudioStreamPlayer, id: String) -> void:
	if not enabled or player.playing: return
	var clip: AudioStreamWAV = bank[id].duplicate()
	clip.loop_mode = AudioStreamWAV.LOOP_FORWARD
	clip.loop_begin = 0
	clip.loop_end = roundi(clip.get_length() * clip.mix_rate)
	player.stream = clip
	player.volume_db = LEVELS[id]
	player.play()
	sounded.emit(id)


func _cut() -> void:
	scheduled.clear()
	room.stop()
	arm.stop()
	near.stop()
	mother.stop()
	wind.stop()
	for player in voices: player.stop()
	silent = true


func queue(id: String, seconds: float, gain := 0.0) -> void:
	scheduled.append({"id": id, "left": seconds, "gain": gain})


func _play(id: String, gain := 0.0, intentional := false) -> void:
	if not enabled or (silent and not intentional): return
	if id == "mother_near":
		near.stream = bank[id]
		near.volume_db = LEVELS[id] + gain
		near.play()
	elif id == "mother_room":
		mother.stream = bank[id]
		mother.volume_db = LEVELS[id] + gain
		mother.play()
	else:
		var player: AudioStreamPlayer
		for candidate in voices:
			if not candidate.playing:
				player = candidate
				break
		if player == null: return
		player.stream = bank[id]
		player.volume_db = LEVELS[id] + gain
		player.play()
	sounded.emit(id)


func dialogue(who: String, text: String, duration: float) -> void:
	if who == "어머니":
		if wrist:
			_play("mother_near")
		elif not dark:
			# Core completion raises this line synchronously before the contact signal.
			# Reserve its first beat for the actual blade impact and falling arm.
			if text.ends_with("손 좀 보……."):
				queue("mother_room", 0.95)
				queue("mother_room", maxf(1.1, duration - 0.35), -4.0)
			else:
				_play("mother_room")
	elif who == "보조기":
		_play("crystal")


func contact(kind: StringName) -> bool:
	match kind:
		&"pad", &"cushion": _play("pad")
		&"pin": _play("wedge"); queue("core", .23, -7.0)
		&"core":
			mother.stop()
			_play("core"); arm.stop()
		_: return false
	return true


# A restored entrance needs the resulting ambience without replaying the transition.
func cue(id: String, settled := false) -> void:
	match id:
		"seat":
			_play("tray"); queue("dishes", .24)
		"threshold":
			_play("crystal", -3.0)
		"sunlight":
			_play("leaves"); queue("gravel", .24)
		"handle":
			_play("gravel"); _play("door")
		"first_meeting":
			_cut()
		"sword_drop":
			# The visible sword reaches the floor at 0.18 s after the cutin.
			queue("sword_drop", .18)
			queue("breath", .43)
			queue("resume_room", 1.04)
			queue("door", 1.12, -6.0)
			queue("scratch", 1.68)
			queue("scratch", 2.12, -7.0)
		"column":
			_play("scratch")
		"partition":
			_play("latch", -6.0)
		"trial":
			_play("crystal")
		"overload":
			_loop(arm, "arm")
		"blackout":
			_cut()
			dark = true
			if settled:
				silent = false
				_loop(wind, "wind")
				return
			queue("latch", 1.12)
			queue("allow", 1.45)
			queue("scratch", 1.62, -7.0)
			queue("gravel", 1.88, -12.0)
			queue("gravel", 2.14, -21.0)
			queue("wind", 2.24)
		"wrist_voice":
			wrist = true
		"outer_door":
			wind.volume_db = LEVELS.wind + 3.0
			if not settled:
				_play("door", -5.0)
				queue("leaves", .28)
		"fork", "hounds_gone":
			_play("gravel")

func outdoor_step() -> void:
	var ids := ["gravel", "gravel2", "gravel3"]
	var gains := [-9.0, -10.5, -8.5]
	_play(ids[foot_index], gains[foot_index])
	foot_index = (foot_index + 1) % ids.size()


func wolf_cry() -> void:
	if not enabled or silent: return
	for player in voices:
		if not player.playing:
			player.stream = preload("res://assets/sfx/combat_cry_wolf.ogg")
			player.volume_db = -10.0
			player.play()
			sounded.emit("wolf")
			return

extends Node

const TRACKS := {
	&"town": preload("res://assets/bgm/bgm_village.ogg"),
	&"combat": preload("res://assets/bgm/bgm_act1_combat_early.ogg"),
}
const Routes := preload("res://combat_av.gd")
const VOICES := 12
const RAID_WARNING := "warning.major_raid"

var CLIPS := {} # Legacy cue names still exposed to existing audio diagnostics.
var clips := {}
var av: Routes
var last_event := {}

# A silent simulation has no audio device. Mixer integration tests may opt in.
var playback_enabled := DisplayServer.get_name() != "headless"
var settings_path := "user://act1_audio.cfg"
var volumes := {&"music": 0.5011872, &"sfx": 0.7943282}
var music := AudioStreamPlayer.new()
var voices: Array[AudioStreamPlayer] = []
var last_played := {}
var random := RandomNumberGenerator.new()
var track: StringName = &""
var gem_streak := 0
var settings := ConfigFile.new()
var game


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	game = get_parent()
	if game is Node3D and "combat_core" in game:
		av = Routes.new(game, self)
	for cue: String in Routes.TABLE.legacy_cues:
		var key: String = Routes.TABLE.legacy_cues[cue]
		var stage := int(cue.trim_prefix("sword_")) if cue.begins_with("sword_") else 1
		var id := Routes.sound_id(key, {"stage": stage})
		CLIPS[StringName(cue)] = _clip(id)
	random.randomize()
	settings.load(settings_path)
	for channel: StringName in volumes:
		var saved: Variant = settings.get_value("volume", channel, volumes[channel])
		if (saved is float or saved is int) and is_finite(float(saved)):
			volumes[channel] = clampf(float(saved), 0.0, 1.0)
		_apply_volume(channel)
	music.bus = &"Music"
	add_child(music)
	for i in VOICES:
		var voice := AudioStreamPlayer.new()
		voice.bus = &"SFX"
		voice.set_meta("cue", &"")
		voice.set_meta("weight", 0)
		voice.set_meta("started", 0)
		add_child(voice)
		voices.append(voice)


func get_volume(channel: StringName) -> float:
	return float(volumes.get(channel, 0.0))


func set_volume(channel: StringName, value: float) -> void:
	if not volumes.has(channel) or not is_finite(value):
		return
	var level := clampf(value, 0.0, 1.0)
	if is_equal_approx(level, get_volume(channel)):
		return
	volumes[channel] = level
	_apply_volume(channel)
	settings.set_value("volume", channel, level)
	var error := settings.save(settings_path)
	if error != OK:
		push_warning("Audio settings save failed (%s)" % error_string(error))


func _apply_volume(channel: StringName) -> void:
	var buses: Array = [&"Music"] if channel == &"music" else [&"SFX", &"UI"]
	var value := get_volume(channel)
	for bus_name: StringName in buses:
		var index := AudioServer.get_bus_index(bus_name)
		if index >= 0:
			AudioServer.set_bus_mute(index, value == 0)
			AudioServer.set_bus_volume_db(index, linear_to_db(maxf(value, 0.0001)))


func _process(_delta: float) -> void:
	if not game or not "mode" in game:
		return
	var next: StringName = &"combat"
	if game.mode == game.Mode.FINISHED:
		next = &""
	set_track(next)
	_mix_voices()
	if av != null and playback_enabled:
		av.update()


func set_track(next: StringName) -> void:
	if track == next:
		return
	track = next
	if next == &"":
		music.stop()
		return
	music.stream = TRACKS[next]
	if playback_enabled:
		music.play()


func _clip(id: String) -> AudioStream:
	if not clips.has(id):
		clips[id] = load("res://" + str(Routes.TABLE.sounds[id].file))
	return clips[id]


func play_cue(event: StringName) -> void:
	if av != null:
		av.legacy_cue(event)


func play_event(key: String, context := {}, alias: StringName = &"") -> String:
	if not playback_enabled:
		return ""
	var id := Routes.sound_id(key, context, random.randi())
	if id.is_empty():
		return ""
	var row: Dictionary = Routes.TABLE.events[key]
	var now := Time.get_ticks_msec()
	var previous := int(last_played.get(key, -1000))
	if now - previous < (70 if key == "hit.generic" else 50):
		return ""
	var available: AudioStreamPlayer
	var oldest_same: AudioStreamPlayer
	var weakest: AudioStreamPlayer
	var count := 0
	for voice in voices:
		if not voice.playing:
			if available == null:
				available = voice
			continue
		if voice.get_meta("cue") == key:
			count += 1
			if oldest_same == null or voice.get_meta("started") < oldest_same.get_meta("started"):
				oldest_same = voice
		if weakest == null or voice.get_meta("weight") < weakest.get_meta("weight") or (voice.get_meta("weight") == weakest.get_meta("weight") and voice.get_meta("started") < weakest.get_meta("started")):
			weakest = voice
	if count >= int(row.limit):
		available = oldest_same
	var weight: int = int(row.weight)
	if available == null and weakest != null and int(weakest.get_meta("weight")) <= weight:
		available = weakest
	if available == null:
		return ""

	available.stop()
	available.stream = _clip(id)
	available.pitch_scale = random.randf_range(float(row.pitch[0]), float(row.pitch[1]))
	if key == "legacy.xp":
		gem_streak = mini(5, gem_streak + 1) if now - previous <= 400 else 0
		available.pitch_scale += gem_streak * 0.09
	available.set_meta("cue", key)
	available.set_meta("weight", weight)
	available.set_meta("started", now)
	available.set_meta("gain", float(Routes.TABLE.sounds[id].get("gain_db", 0.0)))
	available.bus = &"UI" if key.begins_with("ui.") else &"SFX"
	last_played[key] = now
	if alias != &"":
		last_played[alias] = now
	last_event = {"key": key, "sound": id}
	available.play()
	_mix_voices()
	return id


func _mix_voices() -> void:
	var warning := false
	for voice in voices:
		if voice.playing and voice.get_meta("cue") == RAID_WARNING:
			warning = true
			break
	music.volume_db = -8.0 if warning or get_tree().paused else 0.0
	for voice in voices:
		if voice.playing:
			var key: String = voice.get_meta("cue")
			voice.volume_db = float(voice.get_meta("gain", 0.0)) - (9.0 if warning and key != RAID_WARNING else 0.0)

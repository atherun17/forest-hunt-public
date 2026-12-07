extends SceneTree

const Game := preload("res://game.gd")
const AV := preload("res://combat_av.gd")
const Catalog := preload("res://art/combat_library/effects.json")
var checks := 0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL: " + message)


func run() -> void:
	for key: String in AV.TABLE.events:
		var row: Dictionary = AV.TABLE.events[key]
		check(row.vfx.is_empty() or Catalog.data.has(row.vfx), "effect exists for " + key)
		for id: String in row.sfx:
			var sound: Dictionary = AV.TABLE.sounds.get(id, {})
			check(not sound.is_empty() and ResourceLoader.exists("res://" + sound.file), "sound exists: " + id)
	check(AV.sound_id("basic.attack_declared", {}).is_empty(), "windup is silent")
	check(AV.sound_id("basic.sword_swing", {"stage": 2}) == "combat_sword_2", "second sword stage")
	check(AV.sound_id("projectile.impact", {"element": "poison", "material": "stone"}) ==
		"sfx_skill_impact_stone", "unverified element falls back to material")
	check(AV.sound_id("projectile.impact", {"verified_element": "poison", "material": "stone"}) ==
		"sfx_skill_impact_poison", "verified element takes precedence")
	check(AV.TABLE.verified_delivery.is_empty(), "current forms declare no verified delivery tags")
	check(AV.crossings(0.450, 0.020, 0.928).size() == 1, "right contact")
	check(AV.crossings(0.920, 0.022, 0.928).size() == 1, "left contact on wrap")
	check(AV.crossings(0.465, 0.100, 0.928).is_empty(), "no repeated right contact")
	check(AV.surface_at(Game.FieldMap.world(Vector2(-16.4, -2.7))) == "wood", "bridge surface")
	check(AV.surface_at(Game.FieldMap.world(Vector2(-14.8, -7.5))) == "wet", "river surface")

	Game.launch_next_run = true
	var game := Game.new()
	var stem := "user://test-mb-a02-%d" % Time.get_ticks_usec()
	game.profile = Game.Profile.new(stem + ".json")
	game.audio.settings_path = stem + ".cfg"
	game.audio.playback_enabled = true
	root.add_child(game)
	game.set_physics_process(false)
	game.defaults.crit_chance = 0.0
	var foe = game.enemies._spawn(game, "horn_boar", false, game.hero.position + Vector3.RIGHT)
	var before: float = foe.hp
	game.combat_core.tick = 73
	game.damage_enemy(foe, 1, Vector3.ZERO)
	check(foe.hp < before and game.audio.av.last_route.tick == 73
		and game.audio.av.last_route.key == "hit.horn_boar", "one creature hit at confirmed damage tick")
	check(game.audio.last_event.sound == "sfx_enemy_horn_boar_hit", "creature replaces generic hit")
	check(game.hit_pop.spark_count() == 1 and game.get_meta("combat_art_count", 0) == 0,
		"confirmed hit emits one impact without a second library burst")

	for voice in game.audio.voices:
		voice.stop()
	game.audio.last_played.clear()
	var crowd := ["legacy.slash", "legacy.dagger", "legacy.orb", "legacy.lightning", "legacy.xp",
		"basic.sword_swing", "basic.heavy_hit", "boss.borg.spawn", "boss.borg.phase2", "warning.hearth_danger",
		"control.root", "heal.leech"]
	# Keep this allocation/ducking test independent of the audio thread's wall
	# clock: short production clips can finish while other suites contend for CPU.
	# Only substitute the stream cache on this game instance; routing, priority,
	# pitch, gain, AudioStreamPlayer.play()/playing and the real raid event remain live.
	var fixture := AudioStreamWAV.new()
	fixture.format = AudioStreamWAV.FORMAT_16_BITS
	fixture.mix_rate = 8000
	var samples := PackedByteArray()
	samples.resize(16000)
	fixture.data = samples
	fixture.loop_begin = 0
	fixture.loop_end = 8000
	fixture.loop_mode = AudioStreamWAV.LOOP_FORWARD
	# The first big raid also spawns/wakes the named miniboss before the warning.
	for key: String in crowd + ["miniboss.briar_alpha.spawn", "warning.major_raid", "skill.cast_interrupted"]:
		for id: String in AV.TABLE.events[key].sfx:
			if game.audio.clips.get(id) == fixture:
				continue
			var source: AudioStream = game.audio._clip(id)
			check(source != null and source.get_length() > 0.0, "mixer source decodes: " + id)
			game.audio.clips[id] = fixture
	var occupied := {}
	for key: String in crowd:
		check(not game.audio.play_event(key).is_empty(), "crowd cue starts: " + key)
	# Force a real-time gap while the dummy backend continues mixing.
	OS.delay_msec(1000)
	for voice in game.audio.voices:
		if voice.playing:
			occupied[voice] = voice.get_meta("cue")
	check(occupied.size() == 12, "all 12 mixer slots occupied")
	check(crowd.all(func(key): return occupied.values().count(key) == 1),
		"all 12 distinct crowd cues are playing")
	var next_wave: int = game.waves.rules.timeline.first_big_raid_wave
	game.waves.wave = next_wave - 1
	game.waves.step(60.0)
	check(game.waves.wave == next_wave - 1, "waiting does not raise the major warning")
	check(game.waves.call_next() and not game.waves.call_next(), "one accepted raid sends the warning")
	var warning: Array = game.audio.voices.filter(func(v): return v.get_meta("cue") == "warning.major_raid" and v.playing)
	check(warning.size() == 1 and occupied.has(warning[0]), "real raid event takes a saturated voice")
	check(game.audio.last_event.sound == "sfx_raid_warning", "raid warning selects dedicated asset")
	var ducked: Array = game.audio.voices.filter(func(v):
		return v.playing and v.get_meta("cue") != "warning.major_raid" \
			and is_equal_approx(v.volume_db, float(v.get_meta("gain")) - 9.0))
	check(ducked.size() == 11, "warning ducks the 11 competing voices")
	check(game.audio.voices.filter(func(v): return v.playing).size() == 12,
		"raid warning preserves saturated playback")
	check(game.audio.music.volume_db == -8.0, "warning ducks the soundtrack")
	var leech: Array = game.audio.voices.filter(func(v): return v.playing and v.get_meta("cue") == "heal.leech")
	game.audio.play_event("skill.cast_interrupted")
	var interrupt: Array = game.audio.voices.filter(func(v): return v.playing and v.get_meta("cue") == "skill.cast_interrupted")
	check(leech.size() == 1 and interrupt.size() == 1 and leech[0].pitch_scale < 0.85
		and interrupt[0].pitch_scale > 1.2, "shared source has separate playback pitches")
	# The dummy backend also mixes on a thread. Let it release its playbacks
	# after the game is freed before quitting the process.
	var playbacks: Array[WeakRef] = []
	for voice in game.audio.voices:
		if voice.has_stream_playback():
			playbacks.append(weakref(voice.get_stream_playback()))
	game.free()
	var deadline := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline and playbacks.any(func(ref): return ref.get_ref() != null):
		OS.delay_msec(5)
		await process_frame
	check(not playbacks.any(func(ref): return ref.get_ref() != null), "mixer releases playbacks before shutdown")
	print("MB-A02 combat AV: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)

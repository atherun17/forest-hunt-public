extends SceneTree

const Game := preload("res://game.gd")
const ToonKit := preload("res://art/toon_kit.gd")
const Profile := preload("res://village_profile.gd")
var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("run")


func expect(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		push_error("FAIL " + label)
		failures += 1


func count_crowd(crowd) -> int:
	var count := 0
	for batch in crowd.batches.values():
		count += batch.copies.visible_instance_count
	return count


func run() -> void:
	# Use isolated settings and wallet even when run beside a real player's save.
	var stem := "user://test-r4-audio-%d-" % Time.get_ticks_usec()
	Game.launch_next_run = true
	var game := Game.new()
	game.profile = Profile.new(stem + "village.json")
	game.audio.playback_enabled = true
	game.audio.settings_path = stem + "settings.cfg"
	root.add_child(game)
	game.set_physics_process(false)
	var sound = game.audio
	sound._process(0.0)
	expect(sound.track == &"combat" and sound.music.playing, "opening expedition plays combat track")
	for track in sound.TRACKS.values():
		expect(track is AudioStreamOggVorbis and track.loop and track.get_length() > 30, "Vorbis loop length")
	for name in [&"Music", &"SFX", &"UI"]:
		expect(AudioServer.get_bus_index(name) >= 0, str(name) + " bus exists")
	expect(AudioServer.get_bus_effect(0, 0) is AudioEffectLimiter, "master output limiter")
	var first = game.pack.front() if not game.pack.is_empty() else game.enemies._spawn(game, "charging_stag")
	var crit_chance: float = game.defaults.crit_chance
	game.defaults.crit_chance = 0.0
	game.damage_enemy(first, 1, Vector3.ZERO)
	expect(sound.last_played.has(&"enemy_hit"), "damage to a live foe plays its hit")
	game.defaults.crit_chance = 1.0
	game.damage_enemy(first, 1, Vector3.ZERO)
	expect(sound.last_played.has(&"crit_hit"), "a critical hit plays its own cue")
	game.defaults.crit_chance = crit_chance
	game.damage_enemy(first, 1000, Vector3.ZERO)
	expect(sound.last_played.has(&"enemy_die"), "killing a foe plays death")
	game.take_damage(1.0)
	expect(sound.last_played.has(&"player_hurt"), "accepted player damage plays hurt")
	for cue in [&"sword", &"dash", &"dagger", &"orb", &"lightning", &"xp", &"level_up"]:
		game.combat_cue.emit(cue)
		var id: StringName = &"slash" if cue == &"sword" else cue
		expect(sound.last_played.has(id), str(cue) + " bound to imported audio")
	game.bosses._spawn(game, game.bosses.encounters.boss, true, 0)
	var boss = game.bosses.active.back()
	game.bosses._choose_cast(game, boss)
	game.bosses.hit(game, boss.parts[0], 1e6, Vector3.ZERO)
	expect(sound.last_played.has(&"boss_spawn"), "Borg intro cue")
	expect(sound.last_played.has(&"boss_charge"), "Borg charge warning cue")
	expect(sound.last_played.has(&"part_break"), "destroyed part cue")
	expect(sound.voices.size() == 12, "fixed playback pool")
	for id in sound.CLIPS:
		var clip: AudioStream = sound.CLIPS[id]
		expect((clip is AudioStreamWAV or clip is AudioStreamOggVorbis) and clip.get_length() > 0.05, str(id) + " decoded")
	sound.set_volume(&"sfx", 0.0)
	expect(AudioServer.is_bus_mute(AudioServer.get_bus_index(&"SFX")), "SFX slider mutes SFX")
	expect(AudioServer.is_bus_mute(AudioServer.get_bus_index(&"UI")), "SFX slider mutes facility chime")
	sound.set_volume(&"music", 0.23)
	var readback := ConfigFile.new()
	expect(readback.load(sound.settings_path) == OK and is_equal_approx(readback.get_value("volume","music"), 0.23), "slider persists across reload")
	game.town.start(game.words, "guild")
	game.open_visit("guild")
	sound._process(0.0)
	expect(sound.track == &"combat" and sound.music.stream == sound.TRACKS[&"combat"], "Town uses the continuous field track")
	sound._process(0.0)
	expect(sound.music.volume_db == -8.0, "music ducks under paused panels")
	paused = false
	game.mode = game.Mode.FINISHED
	sound._process(0.0)
	expect(not sound.music.playing, "result stops field music")
	var crowd = game.enemies.crowd
	game.enemies.dash_locked = false
	var specimen
	for i in 66:
		var kind: String = ["charging_stag", "briar_wolf", "horn_boar"][i % 3]
		specimen = game.enemies._spawn(game, kind)
		if i < 3:
			var scale_value: float = preload("res://art/asset_slots.gd").slot(kind).scale
			var base := Vector3.ONE * scale_value
			expect(0.0 < scale_value and scale_value < 1.0 and specimen.body.scale.is_equal_approx(base), kind + " spawns at its smaller authored scale")
			specimen.position = game.hero.position + Vector3.RIGHT * 2.0
			specimen.cooldown = 1.0
			game.enemies._move(specimen, 0.01, game, {})
			expect(specimen.body.scale.is_equal_approx(base), kind + " retains scale while chasing")
			specimen.cooldown = 0.0
			game.enemies._move(specimen, 0.01, game, {})
			game.enemies._move(specimen, 0.01, game, {})
			expect(specimen.mood == game.enemies.Mood.WARN and is_equal_approx(specimen.body.scale.y, base.y * 0.90), kind + " crouches relative to its own size")
			expect(sound.last_played.has(StringName(specimen.stats.warning_cue)), kind + " warning plays its imported cry")
			game.enemies._move(specimen, specimen.windup_left + 0.01, game, {})
			if kind != "horn_boar":
				game.enemies._move(specimen, 0.01, game, {})
				expect(specimen.mood == game.enemies.Mood.DASH and specimen.body.scale.is_equal_approx(base * Vector3(0.92,0.92,1.14)), kind + " dashes at its own scale")
				game.enemies._move(specimen, 2.0, game, {})
			else:
				expect(specimen.mood == game.enemies.Mood.ACTIVE, "boar has a distinct active spore window")
				game.enemies._move(specimen, 0.2, game, {})
			expect(specimen.mood == game.enemies.Mood.REST and specimen.body.scale.is_equal_approx(base), kind + " recovers its authored scale after attacking")
			expect(specimen.body.get_meta("imported_toon_model", false), kind + " uses the authored GLB")
			var pieces: Array = specimen.body.find_children("*", "MeshInstance3D", true, false)
			var toon_batched := not pieces.is_empty()
			var stag := kind == "charging_stag"
			for piece: MeshInstance3D in pieces:
				var mat := piece.get_active_material(0) as ShaderMaterial
				var ink := mat.next_pass as ShaderMaterial if mat else null
				var correct_toon := mat != null and mat.shader == (ToonKit.TOON_TWO_SIDED if stag else ToonKit.TOON)
				var correct_ink := ink == null if stag else ink != null and ink.shader == ToonKit.OUTLINE
				var intended_path := piece.skin != null and piece.layers != 0 if kind == "briar_wolf" else piece.skin == null and piece.layers == 0
				toon_batched = toon_batched and correct_toon and correct_ink and intended_path
			expect(toon_batched, kind + " uses expected toon and ink on its native skin or rigid crowd path")
	crowd.refresh()
	var visible_count := count_crowd(crowd)
	expect(visible_count >= 44, "44 rigid foes use MultiMesh instances")
	expect(crowd.batches.size() < visible_count / 2, "multiple foes share the same draw batches")
	var sample = specimen.body
	specimen.hide()
	crowd.refresh()
	expect(count_crowd(crowd) < visible_count, "hidden foe removed from visible instance range")
	specimen.show()
	crowd.refresh()
	expect(count_crowd(crowd) == visible_count, "visible foe restored")
	game.pack.erase(specimen)
	specimen.free()
	crowd.refresh()
	expect(count_crowd(crowd) < visible_count and not is_instance_valid(sample), "freed foe removed without stale draw")
	var batches: int = crowd.batches.size()
	var playing: Array[WeakRef] = []
	for voice in sound.voices:
		if voice.has_stream_playback():
			playing.append(weakref(voice.get_stream_playback()))
	expect(not playing.is_empty(), "test exercises active mixer voices at scene restart")
	game.free()

	Game.launch_next_run = true
	var next_game := Game.new()
	next_game.profile = Profile.new(stem + "village.json")
	next_game.audio.playback_enabled = true
	next_game.audio.settings_path = stem + "settings.cfg"
	root.add_child(next_game)
	next_game.set_physics_process(false)
	expect(is_equal_approx(next_game.audio.get_volume(&"music"), 0.23), "new game restores saved music level")
	next_game.audio._process(0.0)
	next_game.combat_cue.emit(&"dash")
	expect(next_game.audio.music.playing and next_game.audio.last_played.has(&"dash"), "scene restart plays new music and effects")
	playing.append(weakref(next_game.audio.music.get_stream_playback()))
	playing.append(weakref(next_game.audio.voices[0].get_stream_playback()))
	next_game.free()

	# Dummy mixes on a real-time thread even with an accelerated fixed FPS clock.
	var deadline := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline and playing.any(func(ref): return ref.get_ref() != null):
		OS.delay_msec(5)
		await process_frame
	expect(not playing.any(func(ref): return ref.get_ref() != null), "mixer released both scenes' active playbacks")
	print("R4 crowd and audio: %d checks, %d failures | %d visible mesh instances, %d batches | 13 WAV cues + 2 looping OGG tracks" % [checks, failures, visible_count, batches])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(stem + "settings.cfg"))
	quit(1 if failures else 0)

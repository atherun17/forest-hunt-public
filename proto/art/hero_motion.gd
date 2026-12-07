extends RefCounted

# Advance the rig on simulation time so pause, speed-up and town movement stay in sync.
# The rig is skinned by our own toon shader (hero_skin.gd) so the clips also play on
# phone GPUs whose driver drops Godot's GLES3 skinning pass.
const HeroSkin := preload("res://art/hero_skin.gd")
const COMBO_LIBRARY := preload("res://art/sword_combo.res")
const COMBO_CLIPS := [&"UAL2/Sword_Regular_A", &"UAL2/Sword_Regular_B", &"UAL2/Sword_Regular_C"]
const FACTORY_COMBO := [&"attack", &"attack_2", &"attack_3"]
# Source-time near impact, measured from the skinned blade under the game time map.
const FACTORY_IMPACTS := [0.390, 0.405, 0.375]
const FACTORY_WINDUP_SPLIT := 0.14
const FACTORY_WINDUP_SHARE := [0.53, 0.37, 0.63]
const FACTORY_ACTIVE_END := 0.52
const FACTORY_WALK_SPEED := 1.987
const FACTORY_RUN_SPEED := 5.0
const DASH_CLIP := &"UAL2/Sword_Dash_RM"
const FormWeapon := preload("res://art/combat_library/form_weapon.gd")
var weapon := FormWeapon.new()
var player: AnimationPlayer
var factory_motion := false
var reaction: StringName
var baked_sword := false
var baked_windup_share := 0.0
var sword_clip: StringName
var sword_age := 0.0
var phase_times := Vector3.ZERO
var clip_times: Array
var skin := HeroSkin.new()

func bind_figure(figure: Node3D) -> void:
	player = null
	sword_clip = &""
	reaction = &""
	factory_motion = false
	weapon = FormWeapon.new()
	weapon.figure = figure
	skin.bind(figure)
	var candidates := figure.find_children("*", "AnimationPlayer", true, false)
	if candidates.is_empty():
		return
	player = candidates[0] as AnimationPlayer
	for clip in [&"idle", &"run", &"attack"]:
		if not player.has_animation(clip):
			player = null
			return
		player.get_animation(clip).loop_mode = Animation.LOOP_NONE if clip == &"attack" else Animation.LOOP_LINEAR
	factory_motion = player.has_animation(&"attack_2") and player.has_animation(&"attack_3")
	if factory_motion and player.has_animation(&"walk"):
		player.get_animation(&"walk").loop_mode = Animation.LOOP_LINEAR
	if not player.has_animation_library(&"UAL2"):
		player.add_animation_library(&"UAL2", COMBO_LIBRARY)
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	player.play(&"idle")
	player.advance(0.0)
	skin.update()


func equip_weapon(family: String) -> bool:
	var previous := weapon.family
	if not weapon.equip_family(family, player):
		return false
	if previous != weapon.family:
		cancel_strike(false)
	return true


func strike(stage: int, timings: Dictionary = {}, dash_strike := false) -> void:
	if not player:
		return
	reaction = &""
	if weapon.family != "sword" and not dash_strike and not timings.has("clip"):
		sword_clip = &""
		player.stop()
		player.play("FormAttack/" + weapon.family)
		player.advance(0.0)
		return
	if stage == 0:
		if sword_clip == &"" and player.current_animation != &"attack":
			player.play(&"attack", 0.04)
		return
	sword_clip = DASH_CLIP if dash_strike else StringName(timings.get("clip", COMBO_CLIPS[stage - 1]))
	baked_sword = factory_motion and not dash_strike and weapon.family == "sword" \
		and sword_clip == COMBO_CLIPS[stage - 1]
	if baked_sword:
		sword_clip = FACTORY_COMBO[stage - 1]
		baked_windup_share = FACTORY_WINDUP_SHARE[stage - 1]
	sword_age = 0.0
	phase_times = Vector3(float(timings.windup), float(timings.windup) + float(timings.duration), float(timings.recovery))
	clip_times = timings.clip_times
	if baked_sword:
		clip_times = [0.0, FACTORY_IMPACTS[stage - 1], FACTORY_ACTIVE_END, player.get_animation(sword_clip).length]
	var blend := 0.0 if baked_sword or timings.has("commit_sec") else 0.02
	if not baked_sword and not dash_strike and sword_clip in COMBO_CLIPS and stage > 1:
		# Carry the end of the previous cut into the next load. This blend
		# runs in clip time and finishes before the contact sample.
		blend = 0.035
	player.play(sword_clip, blend)
	player.advance(0.0)
	player.seek(float(clip_times[0]), true)


func play_reaction(clip: StringName) -> bool:
	if not factory_motion or not player.has_animation(clip) or (clip == &"hit" and sword_clip != &""):
		return false
	reaction = clip
	sword_clip = &""
	player.play(clip, 0.03 if clip == &"hit" else 0.0)
	player.advance(0.0)
	skin.update()
	return true


func cancel_strike(moving: bool) -> void:
	sword_clip = &""
	reaction = &""
	if player:
		player.play(&"run" if moving else &"idle", 0.0)


func dash() -> void:
	cancel_strike(true)


func trail_active() -> bool:
	if not player:
		return false
	if sword_clip != &"":
		return weapon.family == "sword" and sword_age >= phase_times.x and sword_age < phase_times.y
	return player.current_animation == &"attack" and player.is_playing()


# rate speeds the legs up while the dash bursts, so the run cycle keeps up with the ground.
func step(delta: float, moving: bool, rate := 1.0, ground_speed := -1.0) -> void:
	if not player:
		return
	var gait := &"run" if moving else &"idle"
	if factory_motion and moving and ground_speed > 0.0:
		if ground_speed < 3.2 and player.has_animation(&"walk"):
			gait = &"walk"
		rate = ground_speed / (FACTORY_WALK_SPEED if gait == &"walk" else FACTORY_RUN_SPEED)
	if reaction != &"":
		player.advance(delta)
		if reaction == &"hit" and not player.is_playing():
			reaction = &""
		skin.update()
		return
	if sword_clip != &"":
		var source_before := _source_time(sword_age)
		sword_age = minf(sword_age + delta, phase_times.z)
		player.advance(_source_time(sword_age) - source_before)
		if sword_age >= phase_times.z:
			sword_clip = &""
			player.play(gait, 0.055)
	else:
		var attacking := player.current_animation == &"attack" or player.current_animation.begins_with("FormAttack/")
		if moving or not attacking or not player.is_playing():
			if player.current_animation != gait:
				player.play(gait, 0.10)
		# Targeted movement supplies zero speed while idle.
		player.advance(delta * (1.0 if player.current_animation == &"idle" else rate))
	skin.update()


# Source samples mark the start, impact, end of active frames, and end of recovery.
func _source_time(age: float) -> float:
	if baked_sword and age < phase_times.x:
		# The two slopes account for the travel through the load before
		# the fast part of the swing. The resulting impact uses game time.
		var load_end := phase_times.x * baked_windup_share
		if age < load_end:
			return lerpf(float(clip_times[0]), FACTORY_WINDUP_SPLIT, age / load_end)
		return lerpf(FACTORY_WINDUP_SPLIT, float(clip_times[1]), inverse_lerp(load_end, phase_times.x, age))
	if age < phase_times.x:
		return lerpf(float(clip_times[0]), float(clip_times[1]), age / phase_times.x)
	if age < phase_times.y:
		return lerpf(float(clip_times[1]), float(clip_times[2]), inverse_lerp(phase_times.x, phase_times.y, age))
	return lerpf(float(clip_times[2]), float(clip_times[3]), inverse_lerp(phase_times.y, phase_times.z, age))

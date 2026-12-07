extends Node3D

signal combat_cue(id: String)

const HEAVY_HIT_RATIO := 0.15
const HEAVY_HIT_INTERVAL := 0.5
const HEAVY_HIT_STOP := 0.075
const HEAVY_HIT_TRAUMA := 0.42
const REDUCED_HITSTOP_SCALE := 0.35
const HERO_FLASH_SEC := 0.065
const HERO_RECOIL_SEC := 0.22

const AssetSlots := preload("res://art/asset_slots.gd")
const HeroMotion := preload("res://art/hero_motion.gd")
const ToonKit := preload("res://art/toon_kit.gd")
const ManualBlade := preload("res://manual_blade.gd")
const SliceLoadout := preload("res://mb/mb_c17_loadout.gd")
const Specials := preload("res://specials.gd")

const Bosses := preload("res://bosses.gd")
const Profile := preload("res://village_profile.gd")
const SaveSlots := preload("res://save_slots.gd")
const VillageHub := preload("res://village_screen.gd")
const VillageText := preload("res://village_text.gd")
const MotiveOpening := preload("res://motive_opening.gd")
const MotiveField := preload("res://motive_field.gd")
const BorgEnding := preload("res://borg_ending.gd")
const Observer := preload("res://run_observer.gd")

const Forest := preload("res://forest.gd")
const FieldMap := preload("res://field_map.gd")
const Figures := preload("res://actors.gd")
const HUD := preload("res://hud.gd")
const Enemies := preload("res://enemies.gd")
const EnemyRoster := preload("res://mb/enemy_roster.gd")
const Combat := preload("res://combat.gd")
const CameraRig := preload("res://camera_rig.gd")
const SwordTrail := preload("res://sword_trail.gd")
const Gems := preload("res://gems.gd")
const Camp := preload("res://camp.gd")
const Waves := preload("res://waves.gd")
const HuntTrails := preload("res://hunt_trails.gd")
const Checkpoint := preload("res://expedition_checkpoint.gd")
const TitleBuild := preload("res://title_build.gd")
const ACROSS := Vector3(18, 0, -12)
const DOWN := Vector3(12, 0, 18)
const DayClock := preload("res://day_clock.gd")
const NIGHT_FADE_SECONDS := 4.0
const FIELD_CAMERA_OFFSET := FieldMap.CAMERA_OFFSET
const BORG_TITLE_FADE_IN := Vector2(0.75, 1.12)
const BORG_TITLE_FADE_OUT := 0.65
const CAMERA_WHEEL_STEP := 0.075
const CAMERA_DISTANCE_EASE := 16.0
const FIELD_FOCUS_HEIGHT := Vector3.UP * FieldMap.FOCUS_HEIGHT

enum Mode { PLAYING, CHOOSING, FINISHED, START, PICK_WEAPON, OPENING }

@export var form_progression := false
@export_enum("sword", "unarmed") var basic_weapon_id := "sword"
var form_controls
var form_ui

static var launch_next_run := false
static var selected_difficulty := "normal"
static var next_effects: Dictionary = {}
const FIRST_CARD_DELAY_SEC := 30.0
const DASH_LEG_BOOST := 2.0	# run-cycle speed-up at the dash burst (x3), easing back to x1
var audio := preload("res://act_audio.gd").new()
var profile := Profile.new()
var regions := preload("res://story_regions.gd").new()
var expedition_stage := "meadow"
var expedition_target := ""
var checkpoint_offer: Dictionary = {}
var checkpoint_retry_at := 0.0
var hunt_day := 1
var hunt_complete := false
var meal_effects: Dictionary = {}
var meal_expires_at := 0.0
var first_acquisitions: Dictionary = {}
var pending_materials: Dictionary = {}
var pending_codex: Dictionary = {}
var training_done := false
var quest_companion := ""
var companion_events := preload("res://companion_events.gd").new()
var pending_gold := 0
var day := 1
var day_phase := "day"
var camera_distance := Profile.DEFAULT_CAMERA_DISTANCE
var framed_camera_distance := Profile.DEFAULT_CAMERA_DISTANCE
var camera_zoom_effect := 1.0
var camera_touches: Dictionary[int, Vector2] = {}
var words := VillageText.new()
var hub := VillageHub.new()
var borg_ending: BorgEnding
var town
var night := false
var night_blend := 0.0
var night_tint := ColorRect.new()
var banner
var visiting := ""
var hearth_respawn_at := -1.0
var run_kills: Dictionary = {}
var permanent: Dictionary = {}
var expedition_effects: Dictionary = {}
var weapon_effects: Dictionary = {}
var free_rerolls := 0
var paid_rerolls := 0
var spent_gold := 0
var revives_left := 0
var has_result := false
var result_saved := false
var result_clear := false
var hunted: Dictionary = {}

var rules := read_table("run")
var combat_rules: Dictionary = Waves.rules.combat.duplicate(true)
var difficulties := Profile.difficulties
static var protection_by_expedition: Array = read_table("run_rules").get("difficulty", {}).get("protection", {}).get("strength_by_run", [])
var difficulty_id := "normal"
var difficulty_row: Dictionary = {}
var expedition_protection := 0.0
var bonus_gold := 0
var run_gold := 0
var gold_remainder := 0.0
var awaken_unlocked := false
var recall_cast := 0.0
var recall_cooldown := 0.0
var settle_frames := 0	# visual frames waited after Start Battle before battle clock ticks
var last_sim_render_frame := -1	# cap early-run physics ticks to 1 per rendered frame (no catch-up burst)
const EARLY_CATCHUP_GUARD_SEC := 6.0
const SETTLE_RENDER_FRAMES := 3
var weapons := read_table("weapons")
var passives := read_table("passives")
var enemies_data := read_table("enemies")
var rng := RandomNumberGenerator.new()
var combat_core := preload("res://mb/combat_core.gd").new()

var hero := Node3D.new()
var forest := Forest.new()
var figure: Node3D
var motion := HeroMotion.new()
var camera := Camera3D.new()
var rig := CameraRig.new()
var trail := SwordTrail.new()
var dash_echo := preload("res://art/dash_afterimage.gd").new()
var awaken := preload("res://awaken.gd").new()
var hitstop_left := 0.0	# freezes step_simulation ticks only (UI, tweens and touch keep running)
var blade_hitstop := false
var hitstop_gap := 0.0
var _borg_deferred_toasts: Array[Array] = []
var _borg_toast_ready := 0.0
var hero_flash_left := 0.0
var hero_recoil_left := 0.0
var hero_recoil := Vector3.ZERO
var blade_xp_remainder := 0.0
var hud := HUD.new()
var hit_pop := HitPop.new()
var blade := ManualBlade.new()
var specials := Specials.new()
var touch_controls := preload("res://combat_touch.gd").new()
var field := Gems.new()
var enemies := Enemies.new()
var combat := Combat.new()
var pack: Array = []
var camp
var shadow: CylinderMesh

var mode := Mode.PLAYING
var elapsed := 0.0	# Continuous simulation time.
var waves: Waves
var hunt_trails: HuntTrails
var motive_field := MotiveField.new()
var clock: float:	# wall-clock play time that keeps running through breaks (animations, toasts)
	get:
		return waves.real_time if waves else elapsed
var hp: float
var max_hp: float
var _hurt_invulnerability := 0.0
var invulnerable: float:
	get:
		return maxf(_hurt_invulnerability, blade.dash_iframes_left)
	set(value):
		_hurt_invulnerability = value
var level := 1
var xp := 0
var kills := 0
var levels: Dictionary = {}
var choices: Array = []
var card_unlocked: Callable
var materials := read_table("materials")
var bosses := Bosses.new()
var observer := Observer.new()
var defaults: Dictionary = rules.player_defaults
var modifiers: Dictionary = {}
var inventory: Dictionary = {}
var common_by_enemy: Dictionary = {}
var xp_remainder := 0.0
var fragment_remainder := 0.0
var time_rate := 1
var slow_remaining := 0.0
var slow_multiplier := 1.0
var walk_phase := 0.0
var heading := 0.62
var casting := 0.0


static func read_table(table_name: String) -> Dictionary:
	var path := "res://data/%s.json" % table_name
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Cannot load table " + path)
		return {}
	var records = JSON.parse_string(file.get_as_text())
	if not records is Dictionary:
		push_error("Invalid table " + path)
		return {}
	return records


func _init() -> void:
	rng.randomize()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	if get_tree().has_meta(SaveSlots.ACTIVE_PATH):
		profile = Profile.new(get_tree().get_meta(SaveSlots.ACTIVE_PATH))
	var resume_selected := bool(get_tree().get_meta(SaveSlots.RESUME_SELECTED, false))
	if get_tree().has_meta(SaveSlots.RESUME_SELECTED):
		get_tree().remove_meta(SaveSlots.RESUME_SELECTED)
	_load_blade_tuning()
	blade.targeted = form_progression
	specials.catalog = read_table("specials")
	specials.unlock_levels = combat_rules.special_unlock_levels
	profile.migrate_run_save()
	regions = profile.active_regions()
	forest.regions = regions
	enemies.regions = regions
	add_child(forest)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera_distance = profile.data.camera_distance
	_set_camera_zoom()
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	add_child(camera)
	camera.position = FIELD_CAMERA_OFFSET
	camera.look_at(Vector3.ZERO)
	camera.current = true
	rig.bind(camera)
	apply_impact_options()

	var ground_ink := StandardMaterial3D.new()
	ground_ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ground_ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ground_ink.albedo_color = Color("#394d4278")
	shadow = CylinderMesh.new()
	shadow.top_radius = 1
	shadow.bottom_radius = 1
	shadow.height = 0.013
	shadow.radial_segments = 12
	shadow.material = ground_ink
	add_child(hero)
	hero.position = FieldMap.camp_world() + Vector3(0.0, 0.0, FieldMap.NEXUS_RADIUS + 1.2)
	camera.position = field_camera_target(hero.position)
	add_shadow(hero, Vector3(0.53, 1, 0.40))
	figure = Figures.hero()
	ToonKit.mark_actor(figure)
	hero.add_child(figure)
	trail.bind(figure)
	motion.bind_figure(figure)
	if blade.targeted:
		equip_basic_weapon(basic_weapon_id)
	dash_echo.bind_figure(figure)
	add_child(trail)
	add_child(dash_echo)
	awaken.bind(self)
	figure.rotation.y = heading

	DisplayServer.window_set_title(words.get_text("proper_nouns.game_title"))
	hud.words = words
	for id in materials:
		var row: Dictionary = materials[id]
		if row.rarity == "common":
			common_by_enemy[row.get("combat_source_id", row.source_enemy_id)] = id
	_read_equipment()
	combat.starting_bracelet = {} if form_progression else rules.starting_bracelet
	add_child(field)
	add_child(enemies)
	add_child(combat)
	add_child(bosses)
	var overlay := CanvasLayer.new()
	add_child(overlay)
	overlay.add_child(night_tint)
	night_tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	night_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var night_material := ShaderMaterial.new()
	night_material.shader = preload("res://hearth_night.gdshader")
	night_tint.material = night_material
	_apply_night_blend()
	hit_pop.game = self
	hit_pop.camera = camera
	overlay.add_child(hit_pop)	# before hud: numbers sit under the HUD panels
	overlay.add_child(hud)
	touch_controls.game = self
	hud.add_child(touch_controls)
	if form_progression:
		form_controls = preload("res://mb/live_hero.gd").new(self)
		form_ui = preload("res://mb/hero_skill_ui.gd").new()
		form_ui.game = self
		hud.add_child(form_ui)
		form_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	banner = preload("res://named_banner.gd").new(self)
	hud.add_child(banner)
	hud.process_mode = Node.PROCESS_MODE_ALWAYS
	hud.choice_picked.connect(choose_upgrade)
	hud.retry_requested.connect(restart)
	hud.speed_requested.connect(toggle_speed)
	hud.artifacts_requested.connect(open_artifacts)
	hud.grant_requested.connect(grant_debug)
	hud.reroll_requested.connect(reroll)
	hud.checkpoint_picked.connect(resume_expedition)
	hud.new_expedition_picked.connect(_new_from_checkpoint)
	overlay.add_child(hub)
	hub.hide()
	hub.visit_closed.connect(close_visit)
	hub.borg_item_requested.connect(_buy_borg_item)
	hub.equipment_committed.connect(_refresh_equipment)
	hub.hunt_preference_committed.connect(_update_unopened_hunt)
	hub.recruitment_committed.connect(_sync_quest_companion)
	hub.companion_role_requested.connect(_choose_run_companion_role)
	hub.borg_ending_ready.connect(_show_borg_ending)
	add_child(audio)
	combat_cue.connect(audio.play_cue)
	combat_cue.connect(_animate_strike)
	observer.start()
	var direct_launch := launch_next_run
	launch_next_run = false
	camp = Camp.new()
	camp.game = self
	add_child(camp)
	town = preload("res://town_world.gd").new()
	add_child(town)
	town.bind_field(self)
	preload("res://sanctuary_boundary.gd").apply(camp, town)
	town.interacted.connect(open_visit)
	add_child(companion_events)
	motive_field.game = self
	add_child(motive_field)
	checkpoint_offer = {} if direct_launch else Checkpoint.available(profile)
	if not direct_launch and checkpoint_offer.is_empty():
		var opening_id := MotiveOpening.next_scene(profile)
		if not opening_id.is_empty():
			_start_motive_opening(opening_id)
			return
	if checkpoint_offer.is_empty() or resume_selected:
		_start_run(checkpoint_offer)
	else:
		town.start(words, "guild")
		mode = Mode.START
		get_tree().paused = true
		hud.show_checkpoint(checkpoint_offer.game.elapsed)


func _start_motive_opening(id: String) -> void:
	mode = Mode.OPENING
	hud.hide()
	_set_motive_landmarks(false)
	get_tree().paused = true
	var opening := MotiveOpening.new()
	opening.name = "BrentOpening"
	add_child(opening)
	opening.place_changed.connect(_frame_motive_place.bind(opening))
	opening.viewport_resized.connect(_adjust_motive_frame.bind(opening))
	opening.wardstone_flicker.connect(_flicker_motive_wardstone.bind(opening))
	opening.scene_finished.connect(_finish_motive_opening.bind(opening))
	opening.play(id, words, _record_motive_opening)


func _frame_motive_place(place: String, opening: MotiveOpening) -> void:
	_set_camera_zoom()
	town.start(words, "hearth" if place == "stone" else place)
	forest.stream_at(hero.position)
	_adjust_motive_frame(place, opening)


func _adjust_motive_frame(place: String, opening: MotiveOpening) -> void:
	var frame := opening.landmark_frame()
	if frame.has_area():
		town.frame_opening_landmark(place, frame)
	town.update_occlusion(self)


func _set_motive_landmarks(shown: bool) -> void:
	camp.sanctuary_ring.visible = shown
	camp.sanctuary_runes.visible = shown
	for label: Label3D in town.labels.values():
		label.visible = shown


func _flicker_motive_wardstone(opening: MotiveOpening) -> void:
	var normal: Color = camp.nexus_mat.albedo_color
	var dim := normal.darkened(0.42)
	var flicker := opening.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	flicker.tween_method(camp.set_nexus_color, normal, dim, 0.13)
	flicker.tween_method(camp.set_nexus_color, dim, normal, 0.29)


func _record_motive_opening(id: String) -> bool:
	var greeting := "hearth" if id == MotiveOpening.MORNING else ""
	return profile.record_dialogue(id, -1, "", greeting)


func _finish_motive_opening(id: String, opening: MotiveOpening) -> void:
	if id == MotiveOpening.MORNING:
		opening.play(MotiveOpening.GUILD, words, _record_motive_opening)
	else:
		hud.show_opening_goal(opening.field_goal)
		opening.queue_free()
		_set_motive_landmarks(true)
		_set_camera_zoom()
		camera.position = field_camera_target(hero.position)
		_start_run()
		block_combat_input(0.2)


func _read_equipment() -> void:
	max_hp = float(defaults.max_hp)
	hp = max_hp
	_refresh_equipment()
	revives_left = int(stat("revives_per_run"))
	free_rerolls = int(profile.catalog.economy.shop_reroll.base_free_rerolls) + int(stat("free_rerolls_per_run"))


func _start_run(resumed := {}, weapon := "") -> void:
	if form_progression and resumed.is_empty() and weapon.is_empty() and TitleBuild.combat_arena_enabled():
		mode = Mode.PICK_WEAPON
		hud.close_start(false)
		get_tree().paused = true
		form_ui.choose_weapon()
		return
	combat_core.tick = 0
	combat_core.sequence = 0
	mode = Mode.PLAYING
	hub.hide()
	visiting = ""
	hud.show()
	hud.close_start(false)
	town.start(words, "guild")
	hero.show()
	figure.show()
	get_tree().paused = false
	_update_regions()
	expedition_effects = next_effects
	next_effects = {}
	var preferred := profile.difficulty_preference("normal")
	apply_difficulty(resumed.get("difficulty", preferred))
	_read_equipment()
	waves = Waves.new(self)
	_begin_hunt(profile.pick_hunt())
	enemies.start(self)
	if not resumed.is_empty():
		expedition_effects = resumed.effects
		_set_hunt_target(resumed.target)
		Checkpoint.restore(self, resumed)
		day = DayClock.day(elapsed)
		day_phase = DayClock.phase(elapsed)
		if day == 1 and day_phase == "night":
			motive_field.first_night()
	else:
		_use_prepared()
		gold_remainder = 0.0
		settle_frames = SETTLE_RENDER_FRAMES
	if form_progression:
		levels.clear()
		rebuild_modifiers()
		awaken.reset()
		specials.restore({})
		var starter := "sword" if weapon.is_empty() else weapon
		form_controls.start(resumed.get("mb_progression", {}), level, xp, starter)
		if resumed.is_empty():
			enemies.open_borg_entry_camps()
		var carried_xp := 0
		for gem in field.gems:
			carried_xp += gem.value
		field.gems.clear()
		field._draw_gems()
		form_controls.earn_xp(carried_xp)
	_sync_quest_companion()
	companion_events.restore(self, resumed.get("companion_events", {}))
	_set_night(day_phase == "night", true)
	awaken_unlocked = not form_progression and awaken.unlocked()
	checkpoint_offer = {}
	hub.recommend_easy = bool(profile.data.lost_previous_run)
	sync_hud()
	observer.publish(self)


func _update_regions() -> void:
	var count := profile.playable_region_count()
	if count != regions.count:
		regions = profile.active_regions()
		forest.set_regions(regions)
	enemies.regions = regions
	enemies.open_new_hunting_grounds(self)
	expedition_stage = regions.rows[count - 1].id
	hud.stage_name = words.get_text(regions.rows[count - 1].name_key)


func _set_hunt_target(id: String) -> void:
	expedition_target = id
	hud.hunt_target = id
	hunt_trails.set_target(id)


func _begin_hunt(id: String) -> void:
	if hunt_trails != null:
		remove_child(hunt_trails)
		hunt_trails.queue_free()
	hunt_trails = HuntTrails.new()
	hunt_trails.start_wins = waves.wins if waves != null else 0
	add_child(hunt_trails)
	hunt_trails.discovered.connect(_on_motive_trail)
	hunt_day = day
	hunt_complete = false
	_set_hunt_target(id)
	bosses.reset_prey(id)

func _on_motive_trail(index: int, count: int) -> void:
	if expedition_target == "borg" and not hero_downed():
		motive_field.first_trail(index, count)


func _update_unopened_hunt() -> void:
	if hunt_complete or hunt_trails.opened > 0 or bosses.spawned.has(expedition_target):
		return
	var selected := profile.pick_hunt()
	if selected != expedition_target:
		hunt_trails.sites.clear()
		_set_hunt_target(selected)


func _refresh_equipment() -> void:
	permanent = {}
	weapon_effects.clear()
	# The live Borg build expands its pool through blueprints, never permanent stats.
	if not form_progression:
		permanent = profile.globals()
		for id in weapons:
			var key: String = weapons[id].get("upgrade_id", id)
			weapon_effects[id] = profile.effect("weapons", key, profile.level_of("weapons", key))
	rebuild_modifiers()


func utility_display(index: int, _compact := false) -> Dictionary:
	var label := words.get_text("ui.hud.utility_meal" if index == 0 else "ui.hud.utility_tonic")
	var ready := not str(profile.data.queued_meal if index == 0 else profile.data.queued_consumable).is_empty()
	return {"label": label, "ready": ready}


func use_utility(index: int) -> bool:
	if mode != Mode.PLAYING or get_tree().paused or hero_downed() or not blade.input_allowed():
		return false
	return _use_prepared(index)


func _use_prepared(slot := -1) -> bool:
	var prepared := profile.consume_prepared(slot)
	if prepared.is_empty():
		return false
	if not prepared.meal.is_empty():
		meal_effects = prepared.meal
		var span := float(Waves.rules.day_clock.day_sec)
		var until := float(Waves.rules.day_clock.dawn_at_sec)
		meal_expires_at = (day - 1) * span + until
		if day_phase == "dawn":
			meal_expires_at += span
	if not prepared.tonic.is_empty():
		if slot == -1:
			expedition_effects = prepared.tonic
		else:
			expedition_effects.merge(prepared.tonic, true)
	rebuild_modifiers()
	return true


func add_shadow(parent: Node3D, proportions: Vector3) -> void:
	var decal := MeshInstance3D.new()
	decal.mesh = shadow
	decal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	decal.position = Vector3(0.09, 0.018, 0.07)
	decal.scale = proportions
	parent.add_child(decal)


func nearest(max_distance: float, prefer_part := false, ranged := false, basic := false) -> Node3D:
	var best: Node3D
	var distance := max_distance * max_distance
	var best_part: Node3D
	var part_distance := distance
	for enemy in enemies.nearby(self, hero.position, max_distance):
		if not is_instance_valid(enemy) or enemy.is_queued_for_deletion() or enemy.hp <= 0:
			continue
		if basic and not is_basic_target(enemy):
			continue
		if ranged and not enemies.ranged_eligible(self, enemy, max_distance):
			continue
		var d := hero.position.distance_squared_to(enemy.position)
		if d <= distance:
			distance = d
			best = enemy
		if prefer_part and enemy.kind == "part" and d <= part_distance:
			part_distance = d
			best_part = enemy
	return best_part if best_part else best


func is_basic_target(enemy) -> bool:
	return is_instance_valid(enemy) and not enemy.is_queued_for_deletion() and enemy.hp > 0.0 \
		and bosses.is_targetable(enemy)


func _basic_target_at(screen: Vector2) -> Node3D:
	var best: Node3D
	var best_score := 1.0
	for enemy in enemies.nearby(self, hero.position, camera.size * 2.0):
		if not is_basic_target(enemy):
			continue
		var feet: Vector3 = enemy.global_position
		var radius: float = enemy.radius
		var center := feet + Vector3.UP * maxf(0.55, radius)
		if not camera.is_position_in_frustum(center):
			continue
		var at := camera.unproject_position(center)
		var width := maxf(12.0, at.distance_to(camera.unproject_position(center + camera.global_basis.x * radius)))
		var height := maxf(width, at.distance_to(camera.unproject_position(feet)) + 6.0)
		var score := ((screen - at) / Vector2(width, height)).length_squared()
		if score < best_score:
			best = enemy
			best_score = score
	return best


func _load_blade_tuning() -> void:
	blade.tuning = read_table("manual_blade").duplicate(true)
	blade.tuning.basic_weapons.staff = SliceLoadout.DATA.data.staff_basic


func equip_basic_weapon(id: String) -> bool:
	if not blade.targeted or not blade.tuning.basic_weapons.has(id):
		return false
	if form_controls != null and form_controls.has_compiled_basic() and blade.weapon_id != id:
		return form_controls.change_weapon(id)
	return _apply_basic_weapon(id)


func _apply_basic_weapon(id: String) -> bool:
	var family := "fist" if id == "unarmed" else id
	if motion.player and not motion.weapon.equip_family(family, motion.player):
		return false
	SliceLoadout.bind_motion(motion.player)
	if blade.weapon_id != id and (form_controls == null or not form_controls.has_compiled_basic()):
		blade.interrupt(self)
		motion.cancel_strike(false)
		trail.reset()
	blade.weapon_id = id
	basic_weapon_id = id
	return true


func difficulty_tiers() -> Array:
	var raw: Variant = difficulties.get("tiers", [])
	return raw if raw is Array else []


func apply_difficulty(id: String) -> void:
	var target := Profile.normalize_difficulty(id)
	var chosen: Dictionary = {}
	for row: Dictionary in difficulty_tiers():
		var row_id: String = str(row.get("id", ""))
		if row_id == "normal":
			chosen = row
		if row_id == target:
			chosen = row
			break
	difficulty_id = str(chosen.get("id", "normal"))
	difficulty_row = chosen
	selected_difficulty = difficulty_id
	expedition_protection = 0.0
	var settled := profile.settled_expeditions()
	for row: Dictionary in protection_by_expedition:
		if int(row.run) - 1 == settled:
			expedition_protection = float(row.strength)
			break


func enemy_damage_mult() -> float:
	var base := float(difficulty_row.get("enemy_damage_mult", 1.0))
	if waves == null or waves.wave <= 3 or is_zero_approx(expedition_protection):
		return base
	# Preserve the existing opening protection ramp through the first raids.
	var progress := clampf((waves.wave - 3.0) / 3.0, 0.0, 1.0)
	return base * lerpf(1.0, float(difficulty_row.get("first_expedition_late_damage_mult", 1.0)), progress * expedition_protection)


func enemy_growth_mult() -> float:
	return float(difficulty_row.get("enemy_growth_mult", 1.0))


func gold_mult() -> float:
	return float(difficulty_row.get("gold_mult", 1.0))


func _new_from_checkpoint() -> void:
	if mode != Mode.START:
		return
	if profile.remember_difficulty(profile.difficulty_preference("normal"), true):
		_start_run()
	else:
		hud.show_checkpoint(checkpoint_offer.game.elapsed, true)


func resume_expedition() -> void:
	if mode == Mode.START and not checkpoint_offer.is_empty():
		_start_run(checkpoint_offer)


func _update_unlocks() -> void:
	if not awaken_unlocked and awaken.unlocked():
		awaken_unlocked = true
		toast("ui.hud.unlock_awaken_touch" if hud.touch_live() else "ui.hud.unlock_awaken_keys", 3.0)


func hearth_backlog_count() -> int:
	if camp == null:
		return 0
	var count := 0
	for target in pack:
		if target.hp <= 0.0 or not camp.in_sanctuary(target.position):
			continue
		if (target is Enemies.Foe and target.raid_wave > 0) or (target is Bosses.Target and target.mood == &"raid"):
			count += 1
	return count


func in_sanctuary() -> bool:
	return not hero_downed() and camp != null and camp.in_sanctuary(hero.position)


func hero_in_camp() -> bool:
	if camp == null or camp.is_down():
		return false
	var c: Vector3 = camp.center()
	return Vector2(hero.position.x - c.x, hero.position.z - c.z).length() < 4.5


func hero_defends_hearth() -> bool:
	if hero_downed():
		return false
	var offset: Vector3 = hero.position - camp.center()
	var radius := float(Waves.rules.hearth.absent_radius_m)
	return Vector2(offset.x, offset.z).length_squared() <= radius * radius


func recall_available() -> bool:
	return mode == Mode.PLAYING and not hero_downed() and camp != null and not camp.is_down() and waves != null and (
		waves.recall_window_active() or recall_cast > 0.0
	)


func recall_ready() -> bool:
	return recall_available() and not hero_in_camp() and recall_cast <= 0.0 and recall_cooldown <= 0.0


func request_recall() -> bool:
	if not recall_ready():
		return false
	recall_cast = recall_cast_duration()
	return true


func recall_cast_duration() -> float:
	return float(Waves.rules.recall.cast_sec) + stat("recall_cast_sec_add")


func artifact_gold() -> int:
	return mini(maxi(0, run_gold - spent_gold), available_run_gold())


func open_artifacts() -> void:
	if form_ui != null and visiting.is_empty():
		form_ui._open_loadout()


func _buy_borg_item(id: String) -> void:
	if visiting != "forge" or not hub.visible or town.near_id() != "forge" or not form_controls.buy_stock(id):
		return
	hub.borg_shop = form_controls.shop_stock().duplicate()
	hub.borg_shop_gold = available_run_gold()
	hub.refresh()


func field_companions():
	return combat.companions if combat != null else null


func heal_run_hero(amount: float) -> void:
	hp = minf(max_hp, hp + amount * (1.0 + stat("heal_efficiency_multiplier_add")))


func available_run_gold() -> int:
	return maxi(0, int(profile.data.gold) + pending_gold)


func reward_enemy_purse(_source: String, share: float, pays_gold := true) -> void:
	if pays_gold:
		# Collected with the next normal reward flush, like the kill journal.
		_accrue_gold(float(Waves.rules.hunt_rewards.gold_per_creep) * share * gold_mult())


func _accrue_gold(amount: float) -> void:
	var total := amount * (1.0 + stat("gold_gain_multiplier_add")) + gold_remainder
	var coins := floori(total)
	gold_remainder = total - coins
	run_gold += coins
	pending_gold += coins


func earn_gold(amount: float) -> void:
	_accrue_gold(amount)
	_flush_rewards()


func _flush_rewards() -> bool:
	var previous := profile.playable_region_count()
	if not profile.store_run_rewards(pending_gold, pending_materials, pending_codex, training_done):
		return false
	pending_gold = 0
	pending_materials.clear()
	pending_codex.clear()
	if training_done and profile.recruit_state("valen") == "ready":
		toast("ui.recruit.valen_return", 5.0)
	training_done = false
	if profile.playable_region_count() != previous:
		_update_regions()
		var title := words.get_text(regions.rows[regions.count - 1].name_key)
		first_acquisitions["region:" + expedition_stage] = title
		toast("ui.result.region_unlocked", 3.5, {"region": title})
	return true


func stat(key: String) -> float:
	return float(modifiers.get(key, 0.0))


func rebuild_modifiers(adjust_health := true) -> void:
	modifiers = permanent.duplicate()
	for key in expedition_effects:
		modifiers[key] = float(modifiers.get(key, 0.0)) + float(expedition_effects[key])
	for key in meal_effects:
		modifiers[key] = float(modifiers.get(key, 0.0)) + float(meal_effects[key])
	for id in levels:
		if not passives.has(id):
			continue
		var row: Dictionary = passives[id].levels[int(levels[id]) - 1]
		for key in row:
			if key != "level" and (row[key] is float or row[key] is int):
				modifiers[key] = float(modifiers.get(key, 0.0)) + float(row[key])
	var new_limit := float(defaults.max_hp) + stat("max_hp_flat")
	if form_progression and form_controls != null:
		new_limit += form_controls.slice_hp_bonus
	hp = minf(new_limit, hp + (maxf(0.0, new_limit - max_hp) if adjust_health else 0.0))
	max_hp = new_limit
	if camp != null:
		camp.max_hp = Camp.MAX_HP + stat("hearth_max_hp_flat")
		camp.hp = minf(camp.hp, camp.max_hp)
	blade.set_extra_dash_capacity(int(stat("dash_charges_add")))


func bracelet_damage_scale(enemy) -> float:
	if bosses.owns(enemy) or (enemy is Enemies.Foe and enemy.elite and enemy.raid_wave > 0):
		return float(combat_rules.boss_bracelet_damage_multiplier)
	return 1.0


func damage_enemy(enemy, damage: float, knock: Vector3, weapon_part_multiplier := 1.0, manual := false, earns_rage := true, blade_stage := 0, basic_hit := false, dash_hit := false) -> void:
	var effect_id := "bracelet"
	if dash_hit:
		effect_id = "dash_cut"
	elif manual:
		effect_id = "blade_%d" % blade_stage
	_resolve_enemy_hit(enemy, damage, knock, weapon_part_multiplier, manual, earns_rage,
			blade_stage, basic_hit, effect_id, 1)


func damage_from_field(enemy, damage: float, knock: Vector3, effect_id: String, source_id: int) -> void:
	_resolve_enemy_hit(enemy, damage, knock, 1.0, false, false, 0, false, effect_id, source_id)


func _resolve_enemy_hit(enemy, damage: float, knock: Vector3, weapon_part_multiplier: float,
		manual: bool, earns_rage: bool, blade_stage: int, basic_hit: bool,
		effect_id: String, source_id: int) -> void:
	if damage <= 0.0 or not is_instance_valid(enemy) or enemy.is_queued_for_deletion() or enemy.hp <= 0 or not bosses.is_targetable(enemy):
		return
	var ordinary: bool = enemy is Enemies.Foe and enemy.is_common()
	var boss_hit: bool = bosses.owns(enemy)
	damage *= awaken.damage_scale()
	if boss_hit or (enemy is Enemies.Foe and not ordinary):
		damage *= 1.0 + stat("elite_damage_multiplier_add")
	var finisher := manual and blade_stage == 3
	var finisher_crit := stat("blade_third_hit_crit_chance_add") if finisher else 0.0
	if finisher:
		damage *= 1.0 + stat("blade_third_hit_damage_multiplier_add")
	var crit_chance := float(defaults.crit_chance) + stat("crit_chance_add") + finisher_crit
	if basic_hit:
		crit_chance += stat("basic_crit_chance_add")
	var crit_multiplier := float(defaults.crit_damage_multiplier) + stat("crit_damage_multiplier_add")
	if basic_hit:
		crit_multiplier += stat("basic_crit_damage_add")
	var rage_multiplier := (float(blade.tuning.rage_gain_multiplier) if manual else 1.0) * (1.0 + stat("rage_gain_multiplier_add"))
	var previous_hp: float = enemy.hp
	if earns_rage and ordinary:
		damage *= Waves.common_damage_scale(level, manual)
	if boss_hit and earns_rage:
		damage *= bosses.counter_multiplier(enemy)
	combat_core.seed_value = rng.seed
	var hit := {"source_id": source_id, "target_id": _combat_unit_id(enemy), "effect_id": effect_id,
		"amount": damage, "basic": basic_hit, "legacy_crit": true, "attack_type": "Hero", "armor_type": "Normal",
		"armor": 0.0, "crit_pct": clampf(crit_chance, 0.0, 1.0) * 100.0, "crit_multiplier": crit_multiplier}
	var defender := EnemyRoster.defenses(enemy)
	hit.merge({"armor": defender.get("armor", 0.0), "armor_type": defender.get("armor_type", "Normal"),
		"evade_pct": defender.get("evade_pct", 0.0)}, true)
	var result: Dictionary = combat_core.strike(hit, _apply_enemy_wound.bind(enemy, knock, weapon_part_multiplier, manual))
	if result.actual <= 0.0:
		return
	if form_progression and manual:
		present_weapon_weight(enemy, knock, 3 if result.critical else clampi(blade_stage, 1, 3))
	_after_enemy_hit(enemy, previous_hp, bool(result.critical), manual, knock, false,
			earns_rage and not form_progression, rage_multiplier, finisher, blade_stage, source_id == 1, effect_id, null, source_id)


func _after_enemy_hit(enemy, previous_hp: float, crit_hit: bool, manual: bool, knock: Vector3,
		artifact_hit: bool, earns_rage: bool, rage_multiplier: float,
		finisher: bool, blade_stage: int, hero_credit := true, field_source := "", companion: Node3D = null, threat_source := 1) -> void:
	enemies.add_damage_threat(self, enemy, threat_source, previous_hp - maxf(0.0, enemy.hp))
	var ordinary: bool = enemy is Enemies.Foe and enemy.is_common()
	var boss_hit: bool = bosses.owns(enemy)
	var impact: Vector3 = enemy.position
	combat_cue.emit("crit_hit" if crit_hit else "heavy_hit" if finisher else "enemy_hit")
	if boss_hit:
		if earns_rage:
			awaken.record_dealt(previous_hp - maxf(0.0, enemy.hp), rage_multiplier)
		_present_enemy_hit(enemy, artifact_hit, ordinary, previous_hp, crit_hit, manual, true)
		return
	_present_enemy_hit(enemy, artifact_hit, ordinary, previous_hp, crit_hit, manual, false)
	if enemy is Enemies.Foe and enemy.hp > 0.0 and enemy.hp < previous_hp:
		hud.note_ordinary_hit(enemy, clock)
	if earns_rage:
		awaken.record_dealt(previous_hp - maxf(0.0, enemy.hp), rage_multiplier)
	var resist := maxf(float(enemy.stats.get("knockback_resistance", 0.0)), 0.5 if enemy.elite else 0.0)
	if manual:
		enemies.sword_impact(self, enemy, knock, resist, maxi(1, blade_stage))
	if enemy.hp > 0:
		enemy.hurt = Enemies.HURT_TIME
		enemy.squash = Enemies.SQUASH_TIME
		if not manual:
			enemy.recoil += knock * (1.0 - resist)
		return
	combat_cue.emit("enemy_die")
	var borg_hunt: bool = form_progression
	var party_kill := hero_credit or is_instance_valid(companion)
	var credits_hunt := not borg_hunt or (party_kill and _in_hunt_view(enemy) \
		and (not is_instance_valid(companion) or _in_hunt_view(companion)))
	if not credits_hunt:
		enemies.settle_uncredited_kill(self, enemy)
		if field_source in ["wardstone", "watchtower"]:
			toast("ui.hunt_defense." + field_source, 2.0)
		elif party_kill:
			toast("ui.hunt_defense." + ("companion" if is_instance_valid(companion) else "hero"), 2.0)
		_remove_defeated_foe(enemy)
		return
	var share := 1.0
	if waves != null and enemy.raid_wave <= 0 and enemy.spawn_gate != FieldMap.RAID_GATE_ID:
		share = waves.forage_share()
		waves.forage_kills += 1
	enemies.reward_hunter(self, enemy, manual, borg_hunt, share)
	if common_by_enemy.has(enemy.kind):
		var id: String = common_by_enemy[enemy.kind]
		if rng.randf() < float(materials[id].drop_chance) * share:
			reward_material(id, 1, enemy.position)
	if enemy.stats.has("rune_fragment_drop") and (share >= 1.0 or rng.randf() < share):
		reward_material("rare_rune_fragment", int(enemy.stats.rune_fragment_drop), enemy.position)
	_remember_kill(enemy.kind)
	if form_progression and hero_credit and enemy is Enemies.Foe:
		form_controls.award_combat_drop(enemy.kind, share)
	kills += 1
	_remove_defeated_foe(enemy)


func _remove_defeated_foe(enemy) -> void:
	companion_events.defeated(enemy)
	pack.erase(enemy)
	enemies.forget(enemy)
	if form_progression and enemy is Enemies.Foe and enemy.kind == "horn_boar" \
			and DisplayServer.get_name() != "headless" and camera.is_position_in_frustum(enemy.position):
		enemy.fall()
	else:
		enemy.queue_free()
	if hunt_trails != null and enemy is Enemies.Foe and enemy.trail_site >= 0:
		hunt_trails.kill_member(self, enemy.trail_site)


func _in_hunt_view(body: Node3D) -> bool:
	var point := body.global_position + Vector3.UP * 0.65
	return body.is_visible_in_tree() and not camera.is_position_behind(point) \
		and camera.get_viewport().get_visible_rect().has_point(camera.unproject_position(point))


# The legacy roster supplies tuned damage. MB-C07 supplies original unit stats.
# Exactly one callback owns the HP change, including boss part and phase rules.
func _apply_enemy_wound(amount: float, enemy, knock: Vector3, part_multiplier: float, manual: bool) -> float:
	var previous: float = enemy.hp
	if bosses.owns(enemy):
		bosses.hit(self, enemy, amount, knock, part_multiplier, manual)
	else:
		enemy.hp = maxf(0.0, previous - amount)
	return maxf(0.0, previous - maxf(enemy.hp, 0.0))


func _combat_unit_id(unit) -> int:
	if unit is Enemies.Foe:
		return unit.gear_target_id + 2
	if unit is Bosses.Target:
		return unit.combat_id
	return 0


func reward_material(id: String, count: int, _at: Vector3, broken_part := "", show_loot := true) -> int:
	if not materials.has(id) or count <= 0:
		return 0
	var item: Dictionary = materials[id]
	if item.rarity == "boss_part" and rng.randf() < stat("bonus_part_drop_chance_add"):
		count += 1
	if item.rarity == "rare":
		fragment_remainder += count * stat("fragment_gain_multiplier_add")
		var extra := floori(fragment_remainder)
		count += extra
		fragment_remainder -= extra
	if not profile.data.discovered_materials.has(id) and not inventory.has(id):
		first_acquisitions["material:" + id] = words.get_text("materials." + id + ".name")
	inventory[id] = int(inventory.get(id, 0)) + count
	pending_materials[id] = int(pending_materials.get(id, 0)) + count
	_flush_rewards()
	if show_loot and (item.rarity == "boss_part" or not broken_part.is_empty()):
		hud.loot_part = broken_part
		hud.loot_is_hunt = false
		hud.loot_text = _loot_text(id, count)
		hud.loot_until = clock + 2.5
	return count


func _loot_text(id: String, count: int) -> String:
	return "%s ×%d" % [words.get_text("materials." + id + ".name"), count]


func reward_borg_material(id: String, count: int, at: Vector3, trophy: bool) -> void:
	var awarded := reward_material(id, count, at, "", false)
	if trophy and awarded > 0:
		var label := _loot_text(id, awarded)
		var fall := bosses.borg_fall
		if fall == null:
			_show_borg_loot(label)
		else:
			fall.loot = label


func _show_borg_loot(label: String) -> void:
	var fall := bosses.borg_fall
	hud.place_hunt_loot(camera, bosses.visual_bounds_points(fall.core) if fall != null else PackedVector3Array())
	hud.loot_is_hunt = true
	hud.loot_part = ""
	hud.loot_text = label
	hud.loot_until = clock + 3.0


func reward_prey_material(id: String, count: int, at: Vector3, broken_part := "") -> void:
	reward_material(id, count, at, broken_part)


func _remember_kill(id: String) -> void:
	var key := profile.codex_key(id)
	run_kills[key] = int(run_kills.get(key, 0)) + 1
	pending_codex[key] = int(pending_codex.get(key, 0)) + 1


func first_hunt_kill(id: String) -> bool:
	var key := profile.codex_key(id)
	return int(profile.data.codex_kills.get(key, 0)) + int(run_kills.get(key, 0)) == 0


func record_event(kind: String, id: String) -> void:
	if waves != null:
		motive_field.boss_event(kind, id)
	if kind in ["boss_spawn", "part_break", "boss_charge"]:
		audio.play_cue(kind)
	if kind in ["part_break", "mini_kill", "boss_kill"]:
		_remember_kill(id)
		if kind == "mini_kill" and id == Profile.TRAINING_TARGET and quest_companion == "valen" and profile.recruit_state("valen") == "active":
			training_done = true
		_flush_rewards()
	observer.event(elapsed, kind, id)


func apply_slow(multiplier: float, seconds: float) -> void:
	if hero_downed():
		return
	slow_multiplier = minf(slow_multiplier, multiplier)
	slow_remaining = maxf(slow_remaining, seconds)


func take_damage(amount: float, attacker = null) -> void:
	if amount <= 0.0 or mode != Mode.PLAYING or hero_downed():
		return
	var native := EnemyRoster.defenses(attacker)
	combat_core.seed_value = rng.seed
	var attack_type := "Hero"
	if not native.is_empty():
		attack_type = String(native.attack_type)
		var mean := EnemyRoster.mean_damage(native)
		if mean > 0.0:
			amount *= combat_core.basic_amount(native, _combat_unit_id(attacker), 1, "enemy_attack") / mean
	var scaled_amount: float = amount * enemy_damage_mult()
	if in_sanctuary():
		scaled_amount *= (1.0 - camp.SANCTUARY_DAMAGE_REDUCTION)
	if form_progression and form_controls.near_stone():
		scaled_amount *= 1.0 + float(form_controls.ward_shard.damage_taken)
	var armor := float(defaults.armor_flat) + stat("armor_flat")
	var wound := maxf(1.0, scaled_amount - armor)
	var hit := {"source_id": _combat_unit_id(attacker), "target_id": 1, "effect_id": "enemy_attack",
		"amount": wound, "basic": true, "attack_type": attack_type, "armor_type": "Normal", "armor": 0.0,
		"invulnerable": invulnerable > 0.000001 or (form_progression and form_controls.slice_guarding())}
	var result: Dictionary = combat_core.strike(hit, _apply_player_wound)
	if form_progression and hit.invulnerable:
		form_controls.guard_block(attacker)
	if result.reason != "hit" and result.reason != "absorbed":
		return
	if recall_cast > 0.0 and Waves.rules.recall.interrupted_by_damage:
		recall_cast = 0.0
		toast("ui.hud.recall_interrupted", 2.0)
	combat_cue.emit("player_hurt")
	rig.add_trauma(clampf(0.3 + scaled_amount * 0.012, 0.3, 0.7))
	if not form_progression:
		awaken.record_taken(result.actual, 1.0 + stat("rage_gain_multiplier_add"))
	invulnerable = defaults.invulnerability_sec
	if hp > 0.0:
		hero_flash_left = HERO_FLASH_SEC
		hero_recoil_left = HERO_RECOIL_SEC
		hero_recoil = (hero.position - attacker.position).slide(Vector3.UP).normalized() \
			if is_instance_valid(attacker) else -figure.basis.z
		if hero_recoil.is_zero_approx():
			hero_recoil = -figure.basis.z
		motion.skin.set_hit_flash(1.0)
		motion.play_reaction(&"hit")
	if hp <= 0.0:
		if not profile.mark_first_fall():
			toast("ui.village.save_error")
		if revives_left > 0:
			revives_left -= 1
			hp = max_hp
			_arrive_at_hearth()
		elif camp != null and not camp.is_down():
			_start_hearth_respawn()
		else:
			finish(false)


func _apply_player_wound(amount: float) -> float:
	var previous := hp
	hp = maxf(0.0, previous - amount)
	return previous - hp


func hero_downed() -> bool:
	return hearth_respawn_at >= 0.0


func respawn_time_left() -> float:
	return maxf(0.0, hearth_respawn_at - clock)


func _start_hearth_respawn() -> void:
	hearth_respawn_at = clock + float(Waves.rules.hero_death.respawn_sec) + stat("hero_respawn_sec_add")
	recall_cast = 0.0
	casting = 0.0
	hitstop_left = 0.0
	blade.interrupt(self)
	if motion.play_reaction(&"death"):
		figure.show()
	else:
		hero.hide()
	trail.reset()
	combat.suspend_hero_casts()
	touch_controls._reset()
	awaken.pending = false
	specials.clear_input()
	record_event("hero_downed", "")


func _respawn_at_hearth() -> void:
	if camp.is_down():
		camp_fell()
		return
	var previous_hp: float = camp.hp
	camp.spend_health(float(Waves.rules.hero_death.hearth_cost_ratio) + stat("hero_death_hearth_cost_ratio_add"))
	if camp.is_down():
		return
	hearth_respawn_at = -1.0
	hp = max_hp
	invulnerable = float(Waves.rules.hero_death.respawn_invulnerable_sec) + stat("hero_respawn_invulnerable_sec_add")
	slow_remaining = 0.0
	slow_multiplier = 1.0
	hero.show()
	figure.show()
	if motion.reaction == &"death":
		motion.cancel_strike(false)
	_arrive_at_hearth()
	record_event("hero_revived", "")
	toast("ui.hud.hearth_revived", 3.0, {"hp": roundi(previous_hp - camp.hp)})


func xp_needed() -> int:
	if form_progression:
		return preload("res://mb/progression.gd").needed(level)
	if level < 1 or level > rules.xp_curve.size():
		return 0
	var cost = rules.xp_curve[level - 1].xp_to_next
	return 0 if cost == null else int(cost)


func camp_fell() -> void:
	finish(false)


# The raids on the first hunt route replace the XP that kept arriving with timed waves.
func award_raid_victory_xp() -> void:
	if profile.settled_expeditions() > 0 or hunt_trails == null or hunt_complete or hunt_trails.nest_revealed:
		return
	var reward := roundi(xp_needed() * float(Waves.rules.hunt_rewards.raid_clear_xp_share))
	if reward > 0:
		drop_enemy_xp(hero.position, reward, false)


func drop_enemy_xp(at: Vector3, amount: int, manual: bool, source_share := 1.0) -> void:
	var total := amount * source_share
	if manual:
		total *= 1.0 + float(blade.tuning.kill_xp_bonus)
	# Keep fractional raid and blade rewards across kills and checkpoints.
	total += blade_xp_remainder
	var whole := floori(total)
	blade_xp_remainder = total - whole
	if form_progression:
		xp_remainder += whole * (1.0 + stat("xp_gain_multiplier_add"))
		form_controls.earn_xp(floori(xp_remainder))
		xp_remainder -= floori(xp_remainder)
		return
	field.drop(at, whole)


func xp_surge(at: Vector3, levels: int, share := 1.0, manual := false, source_share := 1.0) -> void:
	var total := 0
	for n in levels:
		var index := level - 1 + n
		if form_progression:
			total += preload("res://mb/progression.gd").needed(index + 1)
			continue
		if index >= rules.xp_curve.size() or rules.xp_curve[index].xp_to_next == null:
			break
		total += int(rules.xp_curve[index].xp_to_next)
	drop_enemy_xp(at, roundi(total * share), manual, source_share)
	if not form_progression:
		field.vacuum()
	toast("ui.hud.xp_surge")


func toast(key: String, seconds := 2.2, bindings := {}) -> void:
	var fall := bosses.borg_fall if bosses != null else null
	if fall != null and (key.begins_with("ui.trails.") or key.begins_with("ui.wave.")):
		fall.notes.append([key, seconds, bindings])
		return
	hud.toast_text = words.get_text(key, bindings)
	hud.toast_until = clock + seconds


func can_accept_raid() -> bool:
	return mode == Mode.PLAYING and not get_tree().paused and not hero_downed() and visiting.is_empty() \
		and (form_ui == null or not is_instance_valid(form_ui.loadout_panel))


func sync_hud() -> void:
	# read_table() already reported a missing run table; skip the HUD instead of
	# raising the same error on every physics frame.
	if rules.is_empty():
		return
	var clock_value := absf(float(rules.duration) - elapsed)
	if waves:
		hud.clock_label = waves.clock_text(words)
	hud.encounter = bosses.status()
	hud.overtime = false
	hud.run_time = clock
	hud.update_run(clock_value, hp, max_hp, xp, xp_needed(), level, kills)
	hud.update_rage(awaken.duration_ratio() if awaken.active() else awaken.rage_ratio(), awaken.active())
	if not specials.equipped.is_empty():
		hud.queue_redraw()
	if not hud.encounter.is_empty() or hud.loot_until > clock:
		hud.queue_redraw()


func cooldown_slots() -> Array:
	var slots := [{"id":"dash", "remaining":blade.dash_remaining(), "duration":blade.dash_duration(self)}]
	var timers := {"dagger":combat.blade_in, "slash":combat.slash_in, "orb":combat.orbit_in,
		"ancient_lightning":combat.magic.lightning_in, "thorn_whip":combat.magic.whip_in, "sylph_flame":combat.magic.flame_in}
	var haste := 1.0 / maxf(0.1, 1.0 - stat("cooldown_reduction_add"))
	for id in levels:
		if timers.has(id) and slots.size() < 4:
			slots.append({"id":id, "remaining":maxf(0.0,float(timers[id]) / haste), "duration":float(combat.cooldown_durations.get(id, weapons[id].levels[int(levels[id])-1].cooldown_sec))})
	while slots.size() < 4:
		slots.append({"id":"", "remaining":0.0, "duration":0.0})
	return slots


func toggle_speed() -> void:
	if not OS.is_debug_build() or mode != Mode.PLAYING:
		return
	time_rate = 5 if time_rate == 1 else 1
	sync_hud()
	hud.queue_redraw()
	observer.publish(self)


func special_name(row: Dictionary) -> String:
	return row.get("name_" + words.locale, "")


func _option(id: String) -> Dictionary:
	if specials.catalog.has(id):
		var row: Dictionary = specials.catalog[id]
		return {"id": id, "name": special_name(row), "level": 0, "special": true,
			"category": words.get_text("ui.hud.special"),
			"description": words.get_text("ui.hud.special_cooldown", {"sec": int(row.cooldown_sec)}),
			"detail": words.get_text("ui.hud.special_detail", {"damage": int(row.damage), "radius": words.number(row.radius)})}
	var target := int(levels.get(id, 0)) + 1
	if rules.supplies.has(id):
		var supply_path := "ui.supplies." + id
		return {"id":id, "name":words.get_text(supply_path + ".name"), "level":0,
			"category":words.get_text("ui.hud.supplies"), "description":words.get_text(supply_path + ".short_desc"),
			"detail":words.get_text(supply_path + ".detail", rules.supplies[id])}
	var is_weapon := weapons.has(id)
	var kind := "weapons" if is_weapon else "passives"
	var item: Dictionary = weapons[id] if is_weapon else passives[id]
	var path := kind + "." + (id if is_weapon else str(item.id))
	var row: Dictionary = item.levels[target - 1]
	var detail: String
	if is_weapon:
		var values := {}
		for key in words.WEAPON_PARAMS:
			var stat_key: String = words.WEAPON_PARAMS[key]
			if row.has(stat_key):
				values[key] = words.number(row[stat_key])
		detail = words.get_text(path + ".level_cards." + str(target), values)
	else:
		var effects := row.duplicate()
		effects.erase("level")
		effects.erase("card_text")
		detail = words.effects(effects)
	return {"id":id, "name":words.get_text(path + ".name"), "category":words.get_text("ui.hud." + kind),
		"description":words.get_text(path + ".short_desc"), "level":target, "detail":detail}


func _shuffle(items: Array) -> void:
	for i in range(items.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var temp = items[i]
		items[i] = items[j]
		items[j] = temp


func make_choices() -> Array:
	var ids: Array = []
	for pool: Dictionary in [weapons, passives]:
		var slots := int(defaults.max_weapon_slots if pool == weapons else defaults.max_passive_slots)
		var occupied := 0
		for id in levels:
			if pool.has(id):
				occupied += 1
		for id in pool:
			var owned := int(levels.get(id, 0))
			if (owned > 0 or occupied < slots) and owned < pool[id].levels.size():
				# P1-4 can supply the profile's crafting and engraving filter here.
				if not card_unlocked.is_valid() or card_unlocked.call(id):
					ids.append(id)
	_shuffle(ids)
	if ids.size() < 3:
		var supplies: Array = rules.supplies.keys()
		_shuffle(supplies)
		ids.append_array(supplies)
	var offered := specials.offer(level, rng)
	var options: Array = []
	for id in ids.slice(0, 3 if offered.is_empty() else 2):
		options.append(_option(id))
	if not offered.is_empty():
		options.append(_option(offered))
	return options


func _maybe_level_up() -> void:
	if form_progression:
		return
	if level == 1 and waves != null and elapsed < FIRST_CARD_DELAY_SEC:
		return
	check_level()


func check_level() -> void:
	if form_progression:
		return
	var cost := xp_needed()
	if cost == 0:
		xp = 0
		return
	if mode != Mode.PLAYING or xp < cost:
		return
	xp -= cost
	level += 1
	_update_unlocks()
	specials.clear_input()
	awaken.pending = false
	combat_cue.emit("level_up")
	choices = make_choices()
	if choices.is_empty():
		sync_hud()
		return
	mode = Mode.CHOOSING
	sync_hud()
	get_tree().paused = true
	hud.show_choices(choices, level)
	sync_reroll()
	observer.publish(self)


func reroll_cost() -> int:
	var costs: Array = profile.catalog.economy.shop_reroll.gold_reroll_costs
	return int(costs[mini(paid_rerolls, costs.size()-1)])

func sync_reroll() -> void:
	var cost := reroll_cost()
	var available: int = available_run_gold()
	hud.reroll_enabled = free_rerolls > 0 or available >= cost
	var action := words.get_text("ui.level_up.reroll_free", {"count":free_rerolls}) if free_rerolls > 0 else words.get_text("ui.level_up.reroll_gold", {"cost":cost})
	hud.reroll_text = action if hud.touch_live() else words.get_text("ui.village.reroll_key", {"action":action})
	hud.queue_redraw()

func reroll() -> void:
	if mode != Mode.CHOOSING:
		return
	if form_progression:
		form_controls.reroll_offer()
		_show_hunt_choices()
		return
	var drawn := make_choices()
	if drawn.is_empty():
		return
	var available: int = available_run_gold()
	if free_rerolls > 0:
		free_rerolls -= 1
	elif available >= reroll_cost() and _flush_rewards() and profile.store_run_rewards(-reroll_cost(), {}, {}):
		spent_gold += reroll_cost()
		paid_rerolls += 1
	else:
		return
	choices = drawn
	hud.show_choices(choices, level)
	sync_reroll()
	observer.publish(self)

func choose_upgrade(index: int) -> void:
	if mode != Mode.CHOOSING or index < 0 or index >= choices.size():
		return
	if form_progression:
		form_controls.take_offer(choices[index].id)
		if form_controls.offer_kind == "level":
			_show_hunt_choices()
		else:
			choices.clear()
			hud.close_choices()
			mode = Mode.PLAYING
			get_tree().paused = false
		return
	var chosen: Dictionary = choices[index]
	var id: String = chosen.id
	choices.clear()
	hud.close_choices()
	mode = Mode.PLAYING
	get_tree().paused = false
	if chosen.get("special", false):
		specials.acquire(id)
	elif rules.supplies.has(id):
		var supply: Dictionary = rules.supplies[id]
		match id:
			"recover": hp = minf(max_hp, hp + float(supply.amount) * (1.0 + stat("heal_efficiency_multiplier_add")))
			"ward": invulnerable = maxf(invulnerable, float(supply.amount))
			"pulse":
				var radius := float(supply.radius)
				for enemy in enemies.nearby(self, hero.position, radius):
					if hero.position.distance_to(enemy.position) <= radius and enemies.ranged_eligible(self, enemy, radius):
						damage_enemy(enemy, float(supply.amount), Vector3.ZERO)
	else:
		levels[id] = chosen.level
		rebuild_modifiers()
	if mode == Mode.FINISHED:
		return
	check_level()
	sync_hud()


func _offer_hunt_level_up() -> void:
	if mode != Mode.PLAYING or get_tree().paused or hero_downed() or waves == null \
			or not form_progression or form_controls.offer_kind != "level" or bosses.borg_fall != null:
		return
	mode = Mode.CHOOSING
	touch_controls._reset()
	combat_cue.emit("level_up")
	form_controls.spend_level_points_automatically()
	sync_hud()
	get_tree().paused = true
	_show_hunt_choices()
	observer.publish(self)


func _show_hunt_choices() -> void:
	choices = form_controls.level_cards()
	hud.reroll_enabled = form_controls.last_reroll_day != day
	hud.reroll_text = words.get_text("ui.level_up.hunt_reroll")
	var displayed_level: int = level - form_controls.queued_picks
	hud.show_choices(choices, displayed_level)


func prey_defeated() -> void:
	hunt_complete = true
	hunted[expedition_target] = int(hunted.get(expedition_target, 0)) + 1
	if bosses.borg_fall == null:
		toast("ui.day_clock.hunt_done", 3.0, {"target": words.hunt_name(expedition_target)})
	observer.publish(self)


func begin_borg_fall(core: Bosses.Target, knock: Vector3) -> void:
	if not form_progression or waves == null or visiting != "" or hero_downed() \
			or not _in_hunt_view(core) or bosses.borg_fall != null:
		return
	var first := first_hunt_kill(core.id)
	var away := Vector2(knock.x, knock.z).normalized()
	if away.is_zero_approx():
		var from_hero := core.position - hero.position
		away = Vector2(from_hero.x, from_hero.z).normalized()
	if away.is_zero_approx():
		away = Vector2(-camera.basis.z.x, -camera.basis.z.z).normalized()
	var direction := Vector3(away.x, 0.0, away.y)
	var reach := bosses.borg_body_reach(core, -away, 0.0)
	var impact := core.position - direction * maxf(0.36, reach - 1.22) + Vector3.UP * 1.42
	bosses.borg_fall = Bosses.BorgFall.new(core, self, first, direction, impact)
	hud.loot_until = 0.0
	hud.toast_text = ""
	hud.toast_until = 0.0
	hitstop_left = 0.0
	rig.clear_impact()


func _step_borg_fall(delta: float) -> float:
	var fall := bosses.borg_fall
	if fall == null:
		return 1.0
	var rate := fall.simulation_rate()
	var previous := fall.age
	fall.age += delta
	fall.pose()
	if previous < fall.landing and fall.age >= fall.landing:
		var span := fall.landing_span()
		audio.av.route("boss.borg.fall_land", span[1], {"origin": span[0]})
		var across := fall.core.position.direction_to((span[0] + span[1]) * 0.5)
		rig.impact(across, 0.18 if fall.first else 0.12, 0.23)
		rig.add_trauma(0.80 if fall.first else 0.55)
		if not fall.loot.is_empty():
			_show_borg_loot(fall.loot)
	if fall.age >= fall.finish:
		bosses.borg_fall = null
		if is_instance_valid(bosses.settled_borg):
			bosses.settled_borg.queue_free()
		bosses.settled_borg = fall.core
		waves.resume_borg_notices()
		_borg_deferred_toasts.append_array(fall.notes)
		_borg_toast_ready = clock
	return rate


# The sealed chamber raid can call finish(true) when its encounter is added.
func finish(survived: bool) -> void:
	if has_result:
		return
	hearth_respawn_at = -1.0
	recall_cast = 0.0
	mode = Mode.FINISHED
	companion_events._clear_event(self)
	if form_progression and form_controls.runner != null:
		form_controls.end_run()
	has_result = true
	result_clear = survived
	rebuild_modifiers(false)
	touch_controls._reset()
	sync_hud()
	get_tree().paused = true
	_commit_run_end()
	_show_run_result()
	observer.publish(self)


func _commit_run_end() -> bool:
	if not result_saved:
		result_saved = _flush_rewards() and profile.complete_run(not result_clear, expedition_stage)
	return result_saved


func _show_run_result() -> void:
	var loot: Array = []
	for id in inventory:
		loot.append({"id": id, "name": words.get_text("materials." + id + ".name"), "count": inventory[id]})
	hud.save_failed = not result_saved
	hud.gold_earned = maxi(0, run_gold - spent_gold)
	hud.show_result(result_clear, elapsed, kills, loot)


func grant_debug() -> void:
	if OS.is_debug_build() and profile.money_grant() and hub.visible:
		hub.refresh()


func _set_night(value: bool, snap := false) -> void:
	night = value
	if snap:
		night_blend = float(value)
		_apply_night_blend()
		if value:
			_update_firelight()
	if town != null:
		town.set_night(value)


func _step_night_blend(delta: float) -> void:
	var target := float(night)
	if night_blend != target:
		night_blend = move_toward(night_blend, target, delta / NIGHT_FADE_SECONDS)
		if is_equal_approx(night_blend, target):
			night_blend = target
		_apply_night_blend()
	if night_tint.visible:
		_update_firelight()


func _apply_night_blend() -> void:
	var strength := smoothstep(0.0, 1.0, night_blend)
	night_tint.visible = strength > 0.0
	(night_tint.material as ShaderMaterial).set_shader_parameter("night_strength", strength)
	RenderingServer.global_shader_parameter_set("night_actor_strength", strength)


func _update_firelight() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	var light_pixel := camera.unproject_position(camp.nexus_node.global_position + Vector3.UP)
	var hearth_uv := light_pixel / viewport_size
	var ground_scale := Vector2(viewport_size.aspect(), FieldMap.GROUND_STRETCH) * camera.size
	night_tint.material.set_shader_parameter("hearth_uv", hearth_uv)
	night_tint.material.set_shader_parameter("ground_scale", ground_scale)
	RenderingServer.global_shader_parameter_set("night_hearth_frame", Vector4(hearth_uv.x, hearth_uv.y, ground_scale.x, ground_scale.y))


func _exit_tree() -> void:
	RenderingServer.global_shader_parameter_set("night_actor_strength", 0.0)


func _clear_combat() -> void:
	# Enemy projectiles, attack telegraphs, magic, trail markers and crowds are
	# owned by these nodes. Remove the entire generation before the next run.
	companion_events.reset(self)
	pack.clear()
	for node in [enemies, bosses, combat, hunt_trails]:
		if node != null:
			remove_child(node)
			node.queue_free()
	hunt_trails = null
	enemies = Enemies.new()
	enemies.regions = regions
	add_child(enemies)
	banner.bind_enemies(enemies)
	bosses = Bosses.new()
	add_child(bosses)
	combat = Combat.new()
	combat.starting_bracelet = {} if form_progression else rules.starting_bracelet
	add_child(combat)
	field.gems.clear()
	field.restore_checkpoint({"gems": [], "clock": 0.0, "serial": 0})
	hit_pop.clear()
	awaken.reset()
	specials.restore({})
	trail.reset()
	dash_echo.step(1.0, false)
	touch_controls._reset()
	camp.reset_defenses()
	rig = CameraRig.new()
	rig.bind(camera)
	apply_impact_options()
	_set_camera_zoom()
	camera.h_offset = 0.0
	camera.v_offset = 0.0


func _reset_run() -> void:
	motive_field.reset()
	_borg_deferred_toasts.clear()
	_borg_toast_ready = 0.0
	waves = null
	elapsed = 0.0
	level = 1
	xp = 0
	kills = 0
	run_gold = 0
	gold_remainder = 0.0
	bonus_gold = 0
	spent_gold = 0
	paid_rerolls = 0
	xp_remainder = 0.0
	blade_xp_remainder = 0.0
	fragment_remainder = 0.0
	levels = {}
	choices = []
	inventory = {}
	run_kills = {}
	hunted = {}
	first_acquisitions = {}
	pending_materials = {}
	pending_codex = {}
	training_done = false
	quest_companion = ""
	pending_gold = 0
	day = 1
	day_phase = "day"
	meal_effects = {}
	meal_expires_at = 0.0
	hearth_respawn_at = -1.0
	_hurt_invulnerability = 0.0
	slow_remaining = 0.0
	slow_multiplier = 1.0
	casting = 0.0
	awaken_unlocked = false
	recall_cast = 0.0
	recall_cooldown = 0.0
	hitstop_left = 0.0
	hitstop_gap = 0.0
	hero_flash_left = 0.0
	hero_recoil_left = 0.0
	figure.position.x = 0.0
	figure.position.z = 0.0
	figure.rotation.x = 0.0
	figure.rotation.z = 0.0
	motion.skin.set_hit_flash(0.0)
	last_sim_render_frame = -1
	checkpoint_retry_at = 0.0
	time_rate = 1
	blade = ManualBlade.new()
	_load_blade_tuning()
	blade.targeted = form_progression
	blade.weapon_id = basic_weapon_id if form_progression else "sword"
	has_result = false
	result_saved = false
	result_clear = false
	hud.reset_run()
	observer.events.clear()


func open_visit(place: String) -> void:
	if mode != Mode.PLAYING or get_tree().paused or not visiting.is_empty() or hero_downed() \
			or recall_cast > 0.0 or place.is_empty() or town.near_id() != place:
		return
	visiting = place
	block_combat_input(0.5)
	touch_controls._reset()
	get_tree().paused = true
	hud.hide()
	hub.dawn_dialogue = _dawn_dialogue() if place == "hearth" else ""
	hub.recruit_campfire = place == "hearth" and day_phase == "dawn"
	hub.borg_ending_offer = hub.recruit_campfire and profile.data.borg_ending == "dawn" and waves != null
	hub.borg_shop = form_controls.shop_stock().duplicate() if place == "forge" and form_progression else {}
	hub.borg_shop_gold = available_run_gold()
	hub.run_companions = companion_events.joined.duplicate() if place == "hearth" else {}
	hub.open_at(profile, words, place)
	observer.publish(self)


func _sync_quest_companion() -> void:
	var selected := "valen" if profile.recruit_state("valen") in ["active", "ready"] else ""
	if selected != quest_companion:
		if not quest_companion.is_empty():
			combat.remove_companion(quest_companion)
		quest_companion = ""
		# The training hunt remains distinct from daily recruitment.
		if not selected.is_empty() and combat.assign_companion(self, selected, "side", 2):
			quest_companion = selected
	companion_events.sync_residents(self)


func _choose_run_companion_role(id: String, stance: String) -> void:
	if companion_events.choose_role(self, id, stance, true):
		hub.run_companions = companion_events.joined.duplicate()
		hub.refresh()


func _dawn_dialogue() -> String:
	if day_phase != "dawn":
		return ""
	var seen: Array = profile.data.heard_hunts
	for id: String in profile.available_hunts():
		if int(profile.data.codex_kills.get(id, 0)) > 0 and id not in seen:
			return id
	return ""


func close_visit() -> void:
	if visiting.is_empty() or is_instance_valid(borg_ending):
		return
	hub.hide()
	visiting = ""
	get_tree().paused = false
	hud.show()
	block_combat_input(0.5)
	observer.publish(self)


func _show_borg_ending() -> void:
	hub.hide()
	borg_ending = BorgEnding.new()
	borg_ending.name = "BorgEnding"
	add_child(borg_ending)
	borg_ending.show_ending(words)
	borg_ending.resume_requested.connect(_continue_after_borg)


func _continue_after_borg() -> void:
	if not _flush_rewards() or not profile.save_borg_ending(Checkpoint.capture(self, waves.checkpoint_raid)):
		borg_ending.report_save_error()
		return
	waves.checkpoint_due = false
	waves.checkpoint_raid = 0
	hud.toast_until = 0.0
	borg_ending.queue_free()
	borg_ending = null
	close_visit()


func restart() -> void:
	if mode != Mode.FINISHED:
		return
	if not _commit_run_end():
		_show_run_result()
		return
	_reset_run()
	_clear_combat()
	rng.randomize()
	_start_run()


func field_camera_height(distance: float) -> float:
	var framing: Dictionary = Waves.rules.day_clock
	if form_progression:
		return lerpf(float(framing.camera_close_height), float(framing.camera_hunt_far_height), distance)
	var normal := float(framing.camera_height)
	var span := float(framing.camera_wide_height) - normal
	return normal + (2.0 * distance - 1.0) * span


func _set_camera_zoom() -> void:
	framed_camera_distance = camera_distance
	camera_zoom_effect = 1.0
	camera.size = field_camera_height(framed_camera_distance)


func save_camera_distance(value: float) -> bool:
	if not profile.set_camera_distance(value):
		return false
	camera_distance = profile.data.camera_distance
	_set_camera_zoom()
	camera.position = field_camera_target(camera.position - FIELD_CAMERA_OFFSET - FIELD_FOCUS_HEIGHT)
	return true


func _change_camera_distance(change: float) -> void:
	camera_distance = clampf(camera_distance + change, 0.0, 1.0)


func _step_camera_distance(delta: float) -> void:
	var fall := bosses.borg_fall
	var effect := fall.zoom_scale() if fall != null and visiting.is_empty() and not hero_downed() else 1.0
	if framed_camera_distance == camera_distance and camera_zoom_effect == effect:
		return
	framed_camera_distance = lerpf(framed_camera_distance, camera_distance, 1.0 - exp(-CAMERA_DISTANCE_EASE * delta))
	if is_equal_approx(framed_camera_distance, camera_distance):
		framed_camera_distance = camera_distance
	camera_zoom_effect = effect
	camera.size = field_camera_height(framed_camera_distance) * camera_zoom_effect


func toggle_zoom() -> void:
	var preferred: float = profile.data.camera_distance
	var alternate := 0.0 if is_equal_approx(preferred, 1.0) else 1.0
	camera_distance = preferred if is_equal_approx(camera_distance, alternate) else alternate
	_set_camera_zoom()


func _camera_pinch(event: InputEvent) -> bool:
	if event is InputEventScreenTouch:
		if event.pressed and not event.canceled:
			if camera_touches.size() >= 2:
				return false
			camera_touches[event.index] = event.position
			if camera_touches.size() == 2:
				touch_controls.release_stick_for_pinch()
				return true
			return false
		return camera_touches.erase(event.index)
	if not event is InputEventScreenDrag or not camera_touches.has(event.index):
		return false
	var before := camera_touches[event.index]
	camera_touches[event.index] = event.position
	if camera_touches.size() != 2:
		return false
	var fingers := camera_touches.keys()
	var other: int = fingers[1] if fingers[0] == event.index else fingers[0]
	var anchor := camera_touches[other]
	var at: Vector2 = event.position
	var travel := before.distance_to(anchor) - at.distance_to(anchor)
	_change_camera_distance(travel / maxf(get_viewport().get_visible_rect().size.y * 0.55, 1.0))
	return true


func toggle_character_models() -> void:
	AssetSlots.procedural_models = not AssetSlots.procedural_models
	var previous := figure
	figure = Figures.hero()
	ToonKit.mark_actor(figure)
	figure.rotation.y = previous.rotation.y
	figure.visible = previous.visible
	previous.free()
	hero.add_child(figure)
	trail.bind(figure)
	motion.bind_figure(figure)
	if blade.targeted:
		equip_basic_weapon(basic_weapon_id)
	dash_echo.bind_figure(figure)
	enemies.refresh_models(pack)
	bosses.refresh_final_model()
	if town:
		town.refresh_hero_model()


func _animate_strike(cue: String) -> void:
	if cue == "dash":
		motion.dash()
		trail.reset()
		dash_echo.start()
		figure.rotation.y = heading
	elif blade.dash_left <= 0.0 and blade.dash_stop_left <= 0.0 and movement_input().is_zero_approx() and cue in ["slash", "dagger"]:
		motion.strike(0)
		if motion.sword_clip == &"" and trail.stage != 0:
			trail.begin_swing(0, awaken.active())


func play_blade(row: Dictionary, stage: int, dash_strike: bool) -> void:
	figure.rotation.y = heading
	motion.strike(stage, row, dash_strike)
	if motion.weapon.family == "sword":
		trail.begin_swing(stage, awaken.active())


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.keycode == KEY_F6 and event.pressed and not event.echo:
		toggle_character_models()
		get_viewport().set_input_as_handled()
		return
	if mode == Mode.PLAYING and not hero_downed() and not get_tree().paused and event.device != InputEvent.DEVICE_ID_EMULATION:
		if blade.targeted and ((event is InputEventScreenTouch and event.pressed) or
				(event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT)):
			var target := _basic_target_at(event.position)
			if target:
				blade.request_target(target)
				get_viewport().set_input_as_handled()
				return
		if touch_controls.live and _camera_pinch(event):
			get_viewport().set_input_as_handled()
			return
		if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var direction := 1.0 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1.0
			_change_camera_distance(direction * CAMERA_WHEEL_STEP * (event.factor if event.factor > 0.0 else 1.0))
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("zoom_view"):
			toggle_zoom()
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("toggle_auto_blade"):
			toggle_auto_blade()
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("recall"):
			if request_recall():
				get_viewport().set_input_as_handled()
				return
		if not form_progression and event.is_action_pressed("awaken"):
			if blade.input_allowed():
				awaken.request()
			get_viewport().set_input_as_handled()
			return
		for i in Specials.SLOT_COUNT:
			if not form_progression and event.is_action_pressed("special_%d" % (i + 1)):
				request_special(i)
				get_viewport().set_input_as_handled()
				return
			if event.is_action_pressed("utility_%d" % (i + 1)):
				use_utility(i)
				get_viewport().set_input_as_handled()
				return
		blade.handle(event)


func request_special(index: int) -> void:
	if not form_progression and mode == Mode.PLAYING and not get_tree().paused and not hero_downed() and blade.input_allowed():
		specials.request(index)


func block_combat_input(seconds: float) -> void:
	blade.block(seconds)
	awaken.pending = false
	specials.clear_input()


func limit_hero_position() -> void:
	hero.position = _hero_field_position(hero.position)


func _hero_field_position(at: Vector3) -> Vector3:
	at = regions.clamp_position(at, FieldMap.HERO_MARGIN)
	if camp != null:
		at = camp.push_out(at, Enemies.HERO_RADIUS)
	if town != null:
		at = town.push_out(at, Enemies.HERO_RADIUS)
	return at


func displace_hero(offset: Vector3, phase_enemies := false, slide_on_contact := true) -> void:
	var start := hero.position
	var motion_in_field := _hero_field_position(start + offset) - start
	if phase_enemies:
		hero.position += motion_in_field
		return
	# Sweep before committing movement. One tangent step lets walking round a
	# blocker without allowing that slide to go through a second body.
	var first_hit := _hero_sweep(start, motion_in_field)
	var fraction: float = first_hit.x
	hero.position = start + motion_in_field * fraction
	if fraction < 1.0 and slide_on_contact:
		var normal := Vector3(first_hit.y, 0.0, first_hit.z)
		var slide := motion_in_field.slide(normal) * (1.0 - fraction)
		slide = _hero_field_position(hero.position + slide) - hero.position
		hero.position += slide * _hero_sweep(hero.position, slide).x


func _hero_sweep(start: Vector3, offset: Vector3) -> Vector3:
	var length := Vector2(offset.x, offset.z).length()
	if length <= 0.00001:
		return Vector3(1.0, 0.0, 0.0)
	var direction := Vector2(offset.x, offset.z) / length
	var from := Vector2(start.x, start.z)
	var hit := Vector3(length, 0.0, 0.0)
	var borg := _solid_borg() if form_progression else null
	var padding := Enemies.HERO_RADIUS + (Enemies.BOAR_HEAD_ROOM if form_progression else 0.0)
	for foe in enemies.nearby(self, start + offset * 0.5, length * 0.5 + padding):
		if foe.hp <= 0.0 or foe.is_queued_for_deletion() or (foe is Bosses.Target and foe.body == borg):
			continue
		hit = _hero_circle_sweep(from, direction, Vector2(foe.position.x, foe.position.z), foe_walk_radius(foe), hit)
	if borg != null:
		for circle in bosses.borg_body_circles(borg):
			hit = _hero_circle_sweep(from, direction, Vector2(circle.x, circle.y), circle.z, hit)
	return Vector3(hit.x / length, hit.y, hit.z)


func _hero_circle_sweep(from: Vector2, direction: Vector2, center: Vector2, radius: float, hit: Vector3) -> Vector3:
	var gap := center - from
	var along := gap.dot(direction)
	# From inside a circle, allow movement away from its centre.
	if along <= 0.00001:
		return hit
	var expanded := radius + Enemies.HERO_RADIUS
	var across_squared := maxf(0.0, gap.length_squared() - along * along)
	var width := expanded * expanded - across_squared
	if width <= 0.0:
		return hit
	var enter := maxf(0.0, along - sqrt(width))
	if enter >= hit.x:
		return hit
	var normal := (direction * enter - gap).normalized()
	return Vector3(enter, normal.x, normal.y)


func _solid_borg() -> Bosses.Target:
	var borg := bosses.borg_body()
	return borg if borg != null else bosses.waiting_borg


func _clear_boss_overlap() -> void:
	# A phased dash can end inside the alpha while it holds a stationary tell.
	for core: Bosses.Target in bosses.active:
		if core.id != "miniboss_briar_alpha" or core.mood == &"sleep" or core.hp <= 0.0:
			continue
		var radius := Bosses.ALPHA_BODY_RADIUS + Enemies.HERO_RADIUS
		var offset := hero.position - core.position
		if offset.length_squared() >= (radius - 0.001) ** 2:
			continue
		var normal := offset.normalized() if not offset.is_zero_approx() else Vector3(sin(heading), 0.0, cos(heading))
		for degrees: float in [0.0, 45.0, -45.0, 90.0, -90.0, 180.0]:
			var edge := core.position + normal.rotated(Vector3.UP, deg_to_rad(degrees)) * (radius + 0.005)
			var point := _hero_field_position(edge)
			if point.distance_squared_to(core.position) >= radius * radius:
				hero.position = point
				break
	var borg := _solid_borg()
	if borg == null or bosses.borg_body_clear(borg, hero.position, Enemies.HERO_RADIUS - 0.001):
		return
	var away := Vector2(hero.position.x - borg.position.x, hero.position.z - borg.position.z).normalized()
	if away.is_zero_approx():
		away = Vector2(sin(heading), cos(heading))
	for degrees: float in [0.0, 45.0, -45.0, 90.0, -90.0, 180.0]:
		var ray := away.rotated(deg_to_rad(degrees))
		var edge := ray * bosses.borg_body_reach(borg, ray, Enemies.HERO_RADIUS + 0.005)
		var at := _hero_field_position(borg.position + Vector3(edge.x, hero.position.y, edge.y))
		if bosses.borg_body_clear(borg, at, Enemies.HERO_RADIUS):
			hero.position = at
			return


func foe_walk_radius(foe) -> float:
	if foe is Bosses.Target and foe.id == "miniboss_briar_alpha":
		return Bosses.ALPHA_BODY_RADIUS
	return Enemies.walk_radius(foe, blade.weapon_id == "unarmed") if form_progression else foe.radius


func field_camera_target(subject: Vector3) -> Vector3:
	var viewport_size := get_viewport().get_visible_rect().size
	var field_height := camera.size / camera_zoom_effect
	var focus := FieldMap.camera_focus(subject, viewport_size.aspect(), field_height)
	return focus + FIELD_FOCUS_HEIGHT + FIELD_CAMERA_OFFSET


func _step_encounter_presentation(delta: float) -> void:
	if not form_progression:
		return
	hud.borg_intro_active = false
	hud.borg_title_alpha = 0.0
	if not visiting.is_empty() or hero_downed():
		forest.step_frontier_visibility(true, delta)
		return
	var fall := bosses.borg_fall
	if fall != null:
		forest.step_frontier_visibility(fall.age > fall.landing + 0.28, delta)
		return
	var core := bosses.nearby_final_encounter(hero.position)
	forest.step_frontier_visibility(core == null, delta)
	if core != null and core.first_borg_sighting and hunt_trails != null and hunt_trails.nest == FieldMap.PREY_NEST:
		var title_end := Bosses.FIRST_ATTACK_DELAY
		hud.borg_intro_active = core.age < title_end
		if hud.borg_intro_active and hud.borg_front_clear(bosses.borg_front_regions(camera, core), 4.0):
			hud.borg_title_alpha = smoothstep(BORG_TITLE_FADE_IN.x, BORG_TITLE_FADE_IN.y, core.age) * (
				1.0 - smoothstep(title_end - BORG_TITLE_FADE_OUT, title_end, core.age))


func toggle_auto_blade() -> void:
	if profile.set_auto_blade(not profile.data.auto_blade_enabled):
		touch_controls.queue_redraw()


func movement_input() -> Vector2:
	return (Input.get_vector("west", "east", "north", "south") + touch_controls.axis).limit_length()


func move_hero(delta: float) -> void:
	var input := movement_input()
	var drive := ACROSS.normalized() * input.x + DOWN.normalized() * input.y
	var held := touch_controls.sword_finger >= 0 or (touch_controls.contacts.is_empty() and Input.is_action_pressed("attack"))
	var before := hero.position
	var skill_casting: bool = form_progression and form_controls.slice_casting()
	var movement_locked := blade.step(delta, self, drive, held, skill_casting,
		skill_casting and form_controls.skill_windup())
	if not blade.approach_drive.is_zero_approx():
		drive = blade.approach_drive
		heading = atan2(drive.x, drive.z)
	if not movement_locked:
		var speed := float(defaults.move_speed_mps) * (1.0 + stat("move_speed_multiplier_add")) * slow_multiplier * awaken.move_scale()
		displace_hero(drive * speed * delta)
	if not movement_locked and (blade.targeted or blade.swing_delay <= 0.0):
		if drive.length_squared() > 0.001:
			heading = atan2(drive.x, drive.z)
		elif not levels.has("slash"):
			var target := nearest(10.0)
			if target:
				var aim := target.position - hero.position
				heading = atan2(aim.x, aim.z)
	forest.stream_at(hero.position)
	rig.follow(delta, field_camera_target(hero.position))
	figure.rotation.y = lerp_angle(figure.rotation.y, heading, 1 - exp(-10 * delta))
	if motion.player:
		var dash_moving := blade.dash_left > 0.0
		var speed := hero.position.distance_to(before) / maxf(delta, 0.00001)
		if blade.targeted:
			motion.step(delta, speed > 0.001, speed / float(blade.tuning.run_native_speed_mps), speed)
		else:
			motion.step(delta, dash_moving or (not movement_locked and drive.length_squared() > 0.001),
				1.0 + DASH_LEG_BOOST * blade.dash_speed_share(), speed)
		trail.step(delta, motion.trail_active())
	else:
		walk_phase += delta * 12 * drive.length()
		figure.position.y = absf(sin(walk_phase)) * 0.105 * drive.length() + sin(clock * 2.5) * 0.017
		figure.rotation.z = sin(walk_phase) * 0.065 * drive.length() + sin(casting * 10) * 0.065
	dash_echo.step(delta, blade.dash_left > 0.0)


func _physics_process(delta: float) -> void:
	if mode != Mode.PLAYING:
		return
	if settle_frames > 0:
		sync_hud()
		return
	hitstop_gap = maxf(0.0, hitstop_gap - delta)
	var cancel_hitstop := hitstop_left > 0.000001 and blade.can_dash_this_tick(delta, awaken.dash_rate(),
		form_progression and form_controls.skill_windup())
	if cancel_hitstop and form_progression:
		hitstop_left = 0.0
	if hitstop_left > 0.000001 and blade_hitstop and not movement_input().is_zero_approx():
		hitstop_left = 0.0
		cancel_hitstop = true
	if bosses.borg_fall != null:
		hitstop_left = 0.0
		step_simulation(delta)
	elif hitstop_left > 0.000001 and not cancel_hitstop:
		hitstop_left = maxf(0.0, hitstop_left - delta)
	else:
		# During the opening seconds after load, prevent multi-tick physics catch-up bursts from eating grace time.
		var sim_delta := delta
		if waves != null and time_rate == 1 and clock < EARLY_CATCHUP_GUARD_SEC:
			var rframe := Engine.get_process_frames()
			if rframe == last_sim_render_frame and not cancel_hitstop:
				return
			last_sim_render_frame = rframe
			sim_delta = minf(delta, 1.0 / 30.0)
		for tick in time_rate:
			if mode != Mode.PLAYING:
				break
			step_simulation(sim_delta)
			if bosses.borg_fall != null:
				break
	sync_hud()
	observer.step(delta, self)


func _process(delta: float) -> void:
	_step_night_blend(delta)
	if town != null:
		town.update_occlusion(self)
	if settle_frames > 0 and mode == Mode.PLAYING and not get_tree().paused:
		settle_frames -= 1
		if settle_frames == 0 and waves:
			waves._banner(&"wave")
	if mode == Mode.PLAYING:
		_step_camera_distance(delta)
		rig.step(delta)
		if hero_flash_left > 0.0:
			hero_flash_left = maxf(0.0, hero_flash_left - delta)
			motion.skin.set_hit_flash(smoothstep(0.0, HERO_FLASH_SEC, hero_flash_left))
		if hero_recoil_left > 0.0:
			var phase := 1.0 - hero_recoil_left / HERO_RECOIL_SEC
			var amount := smoothstep(0.0, 0.18, phase) * (1.0 - smoothstep(0.18, 1.0, phase))
			var shift := hero_recoil * (0.30 * amount)
			figure.position.x = shift.x
			figure.position.z = shift.z
			if motion.player:
				var local := hero_recoil.rotated(Vector3.UP, -figure.rotation.y)
				figure.rotation.x = local.z * 0.25 * amount
				figure.rotation.z = -local.x * 0.25 * amount
			hero_recoil_left = maxf(0.0, hero_recoil_left - delta)
			if hero_recoil_left == 0.0:
				figure.position.x = 0.0
				figure.position.z = 0.0
				if motion.player:
					figure.rotation.x = 0.0
					figure.rotation.z = 0.0
	if mode == Mode.PLAYING and camera.current:
		# Zoom and phone rotation can widen the visible ground between physics ticks.
		camera.position = field_camera_target(camera.position - FIELD_CAMERA_OFFSET - FIELD_FOCUS_HEIGHT)


func _present_enemy_hit(enemy, artifact_hit: bool, ordinary: bool, before: float, critical: bool,
		manual: bool, boss: bool) -> void:
	var after := maxf(0.0, enemy.hp)
	var dealt := before - after
	if dealt <= 0.0:
		return
	var max_hp: float = enemy.max_hp
	var fall := bosses.borg_fall
	var last_borg_hit: bool = fall != null and fall.core == enemy and after <= 0.0
	var heavy := not last_borg_hit and (critical or (not ordinary and dealt >= max_hp * HEAVY_HIT_RATIO)) and hitstop_gap <= 0.000001
	if heavy:
		hitstop_gap = HEAVY_HIT_INTERVAL
		add_hitstop(HEAVY_HIT_STOP, manual)
		rig.add_trauma(HEAVY_HIT_TRAUMA)
	var show_number: bool = profile.data.damage_numbers_enabled and (critical or not ordinary or artifact_hit)
	var part_broken: bool = boss and enemy.kind == "part" and after <= 0.0
	hit_pop.show_hit(enemy.position, dealt, critical, 2.8 if boss else 1.3, enemy, show_number, heavy,
		after <= 0.0 and not boss and not (form_progression and enemy.kind == "horn_boar"), part_broken,
		fall.impact if last_borg_hit else Vector3.INF, fall.hit_stop_duration() if last_borg_hit else 0.0)


func present_weapon_weight(enemy, direction: Vector3, ticks: int, hold_recovery := false) -> void:
	if bosses.borg_fall != null and bosses.borg_fall.core == enemy:
		return
	var rank := clampi(ticks, 1, 3) - 1
	var stop: float = [2, 3, 6][rank] / 60.0
	if enemy is Enemies.Foe and enemy.hp > 0.0:
		enemy.flinch(direction, 0.60 + 0.20 * rank, stop, hold_recovery)
	# Area volleys show every contact; share the camera and stop budget.
	if hitstop_gap > 0.0 and not hold_recovery:
		return
	hitstop_gap = 0.075
	add_hitstop(stop, false)
	rig.impact(direction, [0.041, 0.073, 0.155][rank], [0.07, 0.10, 0.18][rank])


func apply_impact_options() -> void:
	rig.set_shake_enabled(profile.data.screen_shake_enabled)
	if not profile.data.damage_numbers_enabled:
		hit_pop.clear_numbers()


func add_hitstop(seconds: float, manual: bool) -> void:
	var stop := seconds * (REDUCED_HITSTOP_SCALE if profile.data.reduced_hitstop else 1.0)
	if stop >= hitstop_left:
		hitstop_left = stop
		blade_hitstop = manual


func step_simulation(delta: float) -> void:
	if mode != Mode.PLAYING or get_tree().paused:
		return
	var rate := _step_borg_fall(delta)
	if rate == 0.0:
		_step_encounter_presentation(delta)
		return
	if not _borg_deferred_toasts.is_empty() and bosses.borg_fall == null and clock >= _borg_toast_ready:
		var note: Array = _borg_deferred_toasts.pop_front()
		toast(note[0], note[1], note[2])
		_borg_toast_ready = clock + note[1]
	_offer_hunt_level_up()
	if mode != Mode.PLAYING:
		return
	combat_core.tick += roundi(delta * 60.0)
	delta *= rate
	if waves:
		waves.step(delta)
	else:
		elapsed += delta
	_update_day_clock()
	if waves != null:
		companion_events.step(self, delta)
	if waves != null and hunt_trails != null and not hunt_complete:
		hunt_trails.step(self)
	if not hero_downed():
		slow_remaining = maxf(0.0, slow_remaining - delta)
		if slow_remaining == 0.0:
			slow_multiplier = 1.0
		hp = minf(max_hp, hp + (float(defaults.hp_regen_per_sec) + stat("hp_regen_per_sec")) * (1.0 + stat("heal_efficiency_multiplier_add")) * delta)
		_hurt_invulnerability = maxf(0.0, _hurt_invulnerability - delta)
		casting = maxf(0.0, casting - delta)
		move_hero(delta)
	elif motion.reaction == &"death":
		motion.step(delta, false)
	enemies.step(delta, self)
	if mode != Mode.PLAYING:
		return
	bosses.step(delta, self)
	if form_progression and not hero_downed() and (blade.dash_left <= 0.0 or blade.dash_iframes_left <= 0.0):
		_clear_boss_overlap()
	_step_encounter_presentation(delta)
	if mode != Mode.PLAYING:
		return
	if hero_downed() and respawn_time_left() <= 0.000001:
		_respawn_at_hearth()
		if mode != Mode.PLAYING:
			return
	if form_progression:
		form_controls.step(delta)
	else:
		awaken.step(delta)
		specials.step(self, delta)
		_update_unlocks()
	recall_cooldown = maxf(0.0, recall_cooldown - delta)
	if recall_cast > 0.0:
		recall_cast = maxf(0.0, recall_cast - delta)
		if recall_cast <= 0.000001 and camp != null and not camp.is_down():
			recall_cast = 0.0
			recall_cooldown = float(Waves.rules.recall.cooldown_sec)
			_arrive_at_hearth()
			toast("ui.hud.recall_done", 2.0)
	if hero_downed() or form_progression:
		if hero_downed():
			dash_echo.step(delta, false)
		combat.step_airborne(delta, self)
	else:
		combat.step(delta, self)
	if mode != Mode.PLAYING:
		return
	if camp:
		camp.step(delta)
		if not camp.is_down():
			camp.hp = minf(camp.max_hp, camp.hp + stat("hearth_regen_per_sec") * delta)
		if mode != Mode.PLAYING:
			return
	if hero_downed():
		_save_checkpoint_if_ready()
		return
	if form_progression:
		_flush_rewards()
		_save_checkpoint_if_ready()
		_offer_hunt_level_up()
		return
	var radius := float(defaults.pickup_radius_m) * (1.0 + stat("pickup_radius_multiplier_add"))
	var speed := float(rules.gem_speed)
	var vortex_radius := stat("gem_auto_absorb_radius_m")
	if vortex_radius > 0.0:
		speed = stat("gem_fly_speed_mps")
	var gained := field.step(delta, hero.position, maxf(radius, vortex_radius), speed)
	if gained > 0:
		combat_cue.emit("xp")
		xp_remainder += gained * (1.0 + stat("xp_gain_multiplier_add"))
		xp += floori(xp_remainder)
		xp_remainder -= floori(xp_remainder)
		_maybe_level_up()
	elif xp > 0 and xp_needed() > 0 and xp >= xp_needed():
		_maybe_level_up()
	_flush_rewards()
	_save_checkpoint_if_ready()


func _update_day_clock() -> void:
	var next_day := DayClock.day(elapsed)
	var next_phase := DayClock.phase(elapsed)
	if day != next_day:
		day = next_day
		if hunt_complete:
			_begin_hunt(profile.pick_hunt())
	if day_phase != next_phase:
		day_phase = next_phase
		_set_night(day_phase == "night")
		if day == 1 and day_phase == "night" and waves != null:
			motive_field.first_night()
		if day_phase == "dawn" and waves != null:
			waves.checkpoint_due = true
			if profile.data.borg_ending == "dawn":
				toast("ui.borg_ending.dawn", 5.0)
			elif not _dawn_dialogue().is_empty():
				toast("ui.day_clock.dawn_talk", 4.0)
	if not meal_effects.is_empty() and elapsed >= meal_expires_at:
		meal_effects = {}
		rebuild_modifiers()


func _save_checkpoint_if_ready() -> void:
	if mode != Mode.PLAYING or waves == null:
		return
	waves.settle_clears()
	if not waves.checkpoint_due or waves.real_time < checkpoint_retry_at:
		return
	var raid: int = waves.checkpoint_raid
	if _flush_rewards() and profile.save_expedition_checkpoint(Checkpoint.capture(self, raid)):
		waves.checkpoint_due = false
		waves.checkpoint_raid = 0
		toast("ui.checkpoint.saved")
	else:
		checkpoint_retry_at = waves.real_time + 2.0


func _arrive_at_hearth() -> void:
	hero.position = camp.center() + Vector3.BACK * float(Waves.rules.recall.arrival_offset_m)
	forest.stream_at(hero.position)
	camera.position = field_camera_target(hero.position)

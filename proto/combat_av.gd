extends RefCounted
## Presentation adapter. Both the live field and the effect runner keep their own damage clocks.

const TABLE := preload("res://data/combat_av.json").data
const Burst := preload("res://art/combat_library/burst.gd")
const FieldMap := preload("res://field_map.gd")
const TownMap := preload("res://data/town_map.json")
const RUN_RIGHT_CONTACT := 0.464

var game: Node3D
var audio
var last_route := {}
var runner_writing := false
var _confirmed_hit := {}
var _player_hit := false
var _run_phase := -1.0
var _run_player: AnimationPlayer
var _ground_position := Vector3.INF
var _was_downed := false
var _last_ambient := -INF
var _had_result := false
var _foot_surface := ""
var _material_count := -1


func _init(field: Node3D, mixer) -> void:
	game = field
	audio = mixer
	game.combat_core.after_damage.connect(_same_tick_hit)
	bind_blade()


func bind_blade() -> void:
	if not game.blade.action_release.is_connected(_basic_release):
		game.blade.action_release.connect(_basic_release)


static func sound_id(key: String, context: Dictionary, variation := 0) -> String:
	var row: Dictionary = TABLE.events.get(key, {})
	var ids: Array = row.get("sfx", [])
	if ids.is_empty():
		return ""
	var selection: Dictionary = row.get("select", {})
	if selection.has("stage_1"):
		return selection.get("stage_%d" % int(context.get("stage", 1)), ids[0])
	if selection.has("unknown"):
		return selection.get(context.get("weapon", "unknown"), selection.unknown)
	if selection.has("elements"):
		var element: String = context.get("verified_element", "")
		var material: String = context.get("material", "")
		return selection.elements.get(element, selection.materials.get(material, selection.default))
	return ids[variation % ids.size()]


func route(key: String, at := Vector3.INF, context := {}, alias: StringName = &"") -> void:
	if not TABLE.events.has(key):
		return
	var effect: String = TABLE.events[key].vfx
	if not effect.is_empty() and at.is_finite() and (audio.playback_enabled or DisplayServer.get_name() != "headless"):
		Burst.emit(game, effect, context.get("origin", at), at)
	last_route = {"key": key, "vfx": effect, "sound": audio.play_event(key, context, alias),
		"frame": Engine.get_physics_frames(), "tick": game.combat_core.tick}


func legacy_cue(cue: StringName) -> void:
	var key: String = TABLE.legacy_cues.get(cue, "")
	if runner_writing and cue in [&"crit_hit", &"heavy_hit", &"enemy_hit"]:
		return
	if cue in [&"crit_hit", &"heavy_hit", &"enemy_hit"] and not _confirmed_hit.is_empty():
		# The existing hit presentation immediately supplies the struck actor and position.
		_confirmed_hit.cue = cue
		return
	if cue == &"enemy_die":
		return # The hit presentation already selected the creature's death cue.
	if cue == &"player_hurt":
		if not _player_hit:
			return
		_player_hit = false
	var stage := int(str(cue).trim_prefix("sword_")) if str(cue).begins_with("sword_") else 1
	var at: Vector3 = game.hero.position if key == "level.up" or (key == "hit.player" and not game.form_progression) else Vector3.INF
	route(key, at, {"stage": stage}, &"slash" if cue == &"sword" else cue)


func _same_tick_hit(hit: Dictionary) -> void:
	if int(hit.target_id) == 1:
		_player_hit = true
	else:
		_confirmed_hit = hit


func _basic_release(_action_id: int, _target: Node3D) -> void:
	var cut = game.blade.close_cut
	if game.blade.weapon_id == "unarmed" and is_instance_valid(cut) and not cut.dash_strike:
		route("basic.fist_swing")


func show_hit(target: Node3D, at: Vector3) -> void:
	var hit := _confirmed_hit
	if not runner_writing:
		_confirmed_hit = {}
	var kind: String = str(target.get("kind"))
	if not runner_writing:
		var cue: StringName = hit.get("cue", &"enemy_hit")
		var effect: String = hit.get("effect_id", "")
		var stage := int(effect.trim_prefix("blade_")) if effect.begins_with("blade_") else 0
		var species := "hit." + kind
		var key: String = TABLE.legacy_cues.get(cue, "hit.generic")
		if cue == &"enemy_hit":
			if TABLE.events.has(species):
				key = species
			elif stage > 0:
				key = "basic.melee_hit"
		route(key, at, {"stage": maxi(1, stage)}, cue)
	if target.get("hp") <= 0 and kind not in ["part", "final", "mini"]:
		var key := "death." + kind
		route(key if TABLE.events.has(key) else "death.generic", at, {}, &"enemy_die")


func borg_effect(effect: String, from: Vector2, to: Vector2, target: Node3D = null) -> void:
	if DisplayServer.get_name() != "headless":
		Burst.emit(game, effect, field_position(from), field_position(to), PackedVector3Array(), target)


static func field_position(at: Vector2) -> Vector3:
	return Vector3(at.x, 0, at.y)


static func crossings(previous: float, advance: float, length: float) -> Array[float]:
	var contacts: Array[float] = []
	if length <= RUN_RIGHT_CONTACT or advance <= 0.0:
		return contacts
	for marker in [0.0, RUN_RIGHT_CONTACT]:
		var distance := fposmod(float(marker) - previous, length)
		if is_zero_approx(distance):
			distance = length
		while distance <= advance + 0.000001:
			contacts.append(distance)
			distance += length
	contacts.sort()
	return contacts


func update() -> void:
	if game.has_result and not _had_result:
		route("result.clear" if game.result_clear else "result.game_over")
	_had_result = game.has_result
	if game.mode != game.Mode.PLAYING or game.get_tree().paused:
		_run_phase = -1.0
		return
	var acquired := 0
	for amount: int in game.inventory.values():
		acquired += amount
	if _material_count >= 0 and acquired > _material_count:
		route("pickup.material")
	_material_count = acquired
	var down: bool = game.hero_downed()
	if _was_downed and not down:
		route("hearth.revive", game.hero.position)
	_was_downed = down
	var player: AnimationPlayer = game.motion.player
	var at: Vector3 = game.hero.position
	if game.clock < _last_ambient or game.clock >= _last_ambient + 9.0:
		_last_ambient = game.clock
		var uv := FieldMap.local(at)
		route("ambient.water" if uv.x < -12.0 and uv.x > -34.0 and absf(uv.y + 4.0) < 10.0 else "ambient.field")
	if down or not is_instance_valid(player) or player.current_animation != &"run":
		_run_phase = -1.0
		_ground_position = at
		return
	var phase := player.current_animation_position
	if _foot_surface.is_empty() or not at.is_equal_approx(_ground_position):
		_foot_surface = surface_at(at)
	var surface := _foot_surface
	if _run_phase < 0.0 or _run_player != player:
		if phase <= 0.1 and not at.is_equal_approx(_ground_position):
			route("foot.contact." + surface)
		_run_player = player
	elif not at.is_equal_approx(_ground_position):
		var length := player.current_animation_length
		if length > 0:
			var advance := fposmod(phase - _run_phase, length)
			for _contact in crossings(_run_phase, advance, length):
				route("foot.contact." + surface)
	_run_phase = phase
	_ground_position = at


static func _point(coords: Array) -> Vector2:
	return Vector2(coords[0], coords[1])


static func surface_at(at: Vector3) -> String:
	var uv := FieldMap.local(at)
	var bridge: Dictionary = TownMap.data.decor.footbridge
	if uv.x >= minf(bridge.x_from, bridge.x_to) and uv.x <= maxf(bridge.x_from, bridge.x_to) \
			and absf(uv.y - float(bridge.y)) <= float(bridge.width) * 0.5:
		return "wood"
	var channel := PackedVector2Array(TownMap.data.river.channel.map(_point))
	if Geometry2D.is_point_in_polygon(uv, channel):
		return "wet"
	var plaza := PackedVector2Array(TownMap.data.ground.square_inner_dust.map(_point))
	if Geometry2D.is_point_in_polygon(uv, plaza):
		return "stone"
	return "grass"

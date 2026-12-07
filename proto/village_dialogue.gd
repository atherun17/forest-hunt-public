extends RefCounted
## Sequential speaker lines, captions and one final choice, shared by live play and replay.

const Text := preload("res://village_text.gd")
const STONE_TALKS := preload("res://data/stone_talks_ko.json")
const MOTIVE := preload("res://data/motive_ko.json")
const NPC_LINES := preload("res://data/npc_lines_ko.json")
const CAMPFIRE_STILL := preload("res://art/still_campfire.webp")
const MOTIVE_MORNING := "ms_c04_s2"
const MOTIVE_GUILD := "ms_c04_s3"
const MOTIVE_TRAIL := "ms_c04_s4_"
const MOTIVE_NIGHT := "ms_c04_s5"
const MOTIVE_FLEE := "ms_c04_s6"
const MOTIVE_FLEE_WITH_VALEN := "ms_c04_s6_valen"
const MOTIVE_VICTORY := "ms_c04_s8"
const CAMPFIRE := "ms_c01_s9"
const DOZING := "ms_c01_s10"
const TOWN_SPEAKERS := {"guild": "valen", "inn": "lina", "forge": "kyle", "hearth": "sera", "market": ""}
const TOWN_NPC_PREFIX := "town_npc_"

var id: String
var scene: Dictionary
var replay: bool
var choice := -1
var _beats: Array
var _index := 0


func _init(scene_id: String, script: Dictionary, is_replay := false, saved_choice := -1) -> void:
	id = scene_id
	scene = script
	replay = is_replay
	_beats = scene.beats.duplicate()
	if saved_choice >= 0 and saved_choice < scene.get("choice", []).size():
		_append_choice(saved_choice)


static func find_scene(scene_id: String, words: Text) -> Dictionary:
	if scene_id == CAMPFIRE:
		var campfire := motive_scene("s9_first_pot", [])
		campfire.still = CAMPFIRE_STILL
		campfire.beats = campfire.beats.filter(func(beat: Dictionary) -> bool: return not beat.has("still"))
		return campfire
	if scene_id == DOZING:
		var dozing := motive_scene("s10_dozing", [])
		dozing.still = CAMPFIRE_STILL
		dozing.wardstone_steady = true
		return dozing
	if scene_id in ["recruit_valen_done", "recruit_lina_done"]:
		var recruit := scene_id.trim_prefix("recruit_").trim_suffix("_done")
		var key := "ui.recruit." + recruit
		var beats: Array = []
		var scene := {"name": words.get_text(key + ".title"), "beats": beats}
		if recruit == "lina":
			scene.still = CAMPFIRE_STILL
			if words.locale == "ko":
				for beat: Dictionary in MOTIVE.data.s9_first_pot.beats:
					if not beat.has("still"):
						beats.append(beat)
			else:
				beats.append({"caption": words.get_text(key + ".campfire")})
		for index in [1, 2]:
			beats.append({"speaker": recruit, "line": words.get_text(key + ".done%d" % index)})
		return scene
	var scene := motive_history_scene(scene_id)
	if not scene.is_empty():
		var beats: Array = []
		for beat: Dictionary in scene.beats:
			if beat.has("objective"):
				beats.append({"caption": beat.objective})
			elif not beat.has("place"):
				beats.append(beat)
		scene.beats = beats
		return scene
	if scene_id.begins_with(TOWN_NPC_PREFIX):
		var parts := scene_id.trim_prefix(TOWN_NPC_PREFIX).split("__")
		if parts.size() != 3 or not parts[2].is_valid_int():
			return {}
		return _town_npc_scene(parts[0], parts[1], int(parts[2]))
	if scene_id.begins_with("town_"):
		var key := scene_id.trim_prefix("town_")
		var place := key.trim_suffix("_again")
		if TOWN_SPEAKERS.has(place):
			var speaker := words.get_text("port.town.npc." + place)
			var returning := place != key
			var name := words.get_text("ui.dialogue.return_title", {"npc": speaker}) if returning else speaker
			var greeting := "port.town.line." + place + (".again" if returning else "")
			return {"name": name, "beats": [{
				"speaker": TOWN_SPEAKERS[place], "speaker_name": speaker,
				"line": words.get_text(greeting),
			}]}
	elif scene_id.begins_with("after_"):
		if STONE_TALKS.data.has(scene_id):
			return STONE_TALKS.data[scene_id]
		var target := scene_id.trim_prefix("after_")
		if words.book.port.hunt_targets.has(target):
			var bindings := {"target": words.hunt_name(target)}
			return {"name": words.get_text("ui.dialogue.hunt_title", bindings), "beats": [{
				"speaker": "sera", "line": words.get_text("ui.dialogue.sera_hunt_record", bindings),
			}]}
	return {}


static func _town_npc(place: String) -> Dictionary:
	return NPC_LINES.data.get("merchant" if place == "market" else TOWN_SPEAKERS.get(place, ""), {})


static func facility_opening_line(place: String, words: Text) -> String:
	return str(_town_npc(place).get("open_facility", "")) if words.locale == "ko" else ""


static func town_npc_id(place: String, situation: String, idle_cursor := 0) -> String:
	var index: int = idle_cursor % _town_npc(place).idle.size() if situation == "idle" else 0
	return "%s%s__%s__%d" % [TOWN_NPC_PREFIX, place, situation, index]


static func _town_npc_scene(place: String, situation: String, index: int) -> Dictionary:
	var source := _town_npc(place)
	var lines: Array = source.get(situation, []) if situation in ["first", "idle", "after_first_death", "after_borg"] else []
	if index < 0 or index >= lines.size():
		return {}
	if situation == "idle":
		lines = [lines[index]]
	var beats := []
	for line: String in lines:
		beats.append({"speaker": TOWN_SPEAKERS[place], "speaker_name": source.name, "line": line})
	return {"name": source.name, "beats": beats, "npc_situation": situation}


static func lina_after_campfire(words: Text) -> Dictionary:
	var scene := find_scene("recruit_lina_done", words)
	scene.beats = scene.beats.slice(-2)
	scene.wardstone_steady = true
	return scene


func wardstone_steady() -> bool:
	if scene.get("wardstone_steady", false):
		return true
	for i in range(_index + 1):
		if _beats[i].get("wardstone_steady", false):
			return true
	return false


# The caller decides when to play the scene and which companions are present.
static func motive_opening(id: String) -> Dictionary:
	if id == MOTIVE_MORNING:
		return motive_scene("s2_first_morning", [])
	if id == MOTIVE_GUILD:
		return motive_scene("s3_guild_notice", [])
	return {}


static func motive_scene(scene_id: String, side: Array[String]) -> Dictionary:
	var source: Variant = MOTIVE.data.get(scene_id)
	if not source is Dictionary or not source.has("when"):
		return {}
	var resolved: Dictionary = source.duplicate(true)
	if resolved.has("if_side") or resolved.has("if_not_side"):
		var matched := false
		for companion: String in resolved.get("if_side", {}):
			if companion in side:
				resolved.beats.append_array(resolved.if_side[companion].duplicate(true))
				matched = true
		if not matched:
			resolved.beats.append_array(resolved.get("if_not_side", []).duplicate(true))
	return resolved


static func motive_history_scene(id: String) -> Dictionary:
	match id:
		MOTIVE_MORNING, MOTIVE_GUILD: return motive_opening(id)
		MOTIVE_NIGHT: return motive_scene("s5_first_night", [])
		MOTIVE_FLEE: return motive_scene("s6_borg_flees", [])
		MOTIVE_FLEE_WITH_VALEN: return motive_scene("s6_borg_flees", ["valen"])
		MOTIVE_VICTORY: return motive_scene("s8_borg_down", [])
	if id.begins_with(MOTIVE_TRAIL):
		var ordinal := id.trim_prefix(MOTIVE_TRAIL)
		var source: Dictionary = MOTIVE.data.s4_trails
		var trail: Dictionary = source.get("trail_" + ordinal, {})
		if not trail.is_empty():
			var beats := [{"caption": trail.caption}]
			if trail.has("bark"):
				beats.append(trail.bark)
			return {"name": "%s · %s" % [source.name, ordinal], "stops": false, "beats": beats}
	return {}


static func speaker_name(speaker: String, words: Text) -> String:
	if speaker == "yejun":
		return words.get_text("ui.dialogue.hero")
	var place: Variant = TOWN_SPEAKERS.find_key(speaker)
	if place != null and not speaker.is_empty():
		return words.get_text("port.town.npc." + str(place))
	return speaker


func current() -> Dictionary:
	return _beats[_index] if _index < _beats.size() else {}


func awaiting_choice() -> bool:
	return _index == _beats.size() and choice == -1 and not scene.get("choice", []).is_empty()


func is_last() -> bool:
	return _index == _beats.size() - 1 and (choice >= 0 or scene.get("choice", []).is_empty())


func advance() -> void:
	if not awaiting_choice() and not is_last():
		_index += 1


func choose(index: int) -> void:
	if awaiting_choice() and index >= 0 and index < scene.choice.size():
		_append_choice(index)


func _append_choice(index: int) -> void:
	choice = index
	var option: Dictionary = scene.choice[index]
	_beats.append(option)
	_beats.append_array(option.get("react", []))

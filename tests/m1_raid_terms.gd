extends SceneTree

const Words := preload("res://village_text.gd")
const LEYLINE_WAVE_DESCRIPTION := "en.weapons.slash.short_desc"

var old_terms := RegEx.create_from_string("(?i)\\b(?:nexus|waves?)\\b|넥서스|웨이브")
var bindings := RegEx.create_from_string("\\{[^}]+\\}")
var checks := 0
var failures := 0


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func check_copy(value: Variant, path: String) -> void:
	if value is Dictionary:
		for key in value:
			check_copy(value[key], path + "." + key)
	elif value is Array:
		for index in value.size():
			check_copy(value[index], "%s.%d" % [path, index])
	elif value is String:
		var rendered: String = bindings.sub(value, "", true)
		if path == LEYLINE_WAVE_DESCRIPTION:
			rendered = rendered.replace("leyline waves", "")
		check(old_terms.search(rendered) == null, "%s still uses an old raid or hearth term: %s" % [path, value])


func check_language(language: String, hearth: String, raid: String) -> void:
	var words := Words.new(language)
	check_copy(words.book, language)
	for key in ["ui.camp.label", "ui.camp.nexus_short", "ui.camp.under_attack", "ui.camp.warn_short",
			"ui.wave.goal_intro", "ui.wave.goal_short", "ui.result.camp_fell", "encounter.named_raid"]:
		check(words.get_text(key).contains(hearth), "%s.%s names the hearth" % [language, key])
	for key in ["ui.wave.preview", "ui.wave.preview_boss", "ui.wave.call_next_label", "ui.wave.call_locked"]:
		check(words.get_text(key).to_lower().contains(raid), "%s.%s names the raid" % [language, key])
	var clock := words.get_text("ui.wave.clock", {"wave": 4, "time": "0:08"})
	check(clock.contains("4") and clock.contains("0:08") and not clock.contains("{"), "%s retains the raid number and timer" % language)


func _initialize() -> void:
	check_language("ko", "결계석", "습격")
	check_language("en", "Wardstone", "raid")
	print("m1_raid_terms checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))

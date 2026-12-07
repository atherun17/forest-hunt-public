extends SceneTree

const Arena := preload("res://game.gd")
const Words := preload("res://village_text.gd")
const Profile := preload("res://village_profile.gd")
var count := 0
var failures := 0

func check(ok: bool, label: String) -> void:
	count += 1
	if not ok:
		failures += 1
		push_error(label)

func _initialize() -> void:
	call_deferred("run")

func complete_card(card: Dictionary) -> bool:
	for key in ["name", "description", "category", "detail"]:
		var value := str(card[key])
		if value.is_empty() or "{" in value or "}" in value:
			return false
	return true

# Equal-save comparisons separate language from the inn's one-use bonus.
func opening_health(profile_path: String, language: String, expected: int) -> void:
	var game := Arena.new()
	game.words = Words.new(language)
	game.profile = Profile.new(profile_path)
	Arena.launch_next_run = true
	root.add_child(game)
	check(game.hp == expected and game.max_hp == expected, "%s opening HP %d" % [language, expected])
	game.free()

func run() -> void:
	var scratch := preload("test_scratch.gd").create("locale-meals")
	for lang: String in ["ko", "en"]:
		var profile_path := scratch + lang + ".json"
		opening_health(profile_path, lang, 120)
		var cook := Profile.new(profile_path)
		var cost := cook.service_quote("cook", "hunter_stew")
		for id: String in cost.materials:
			cook.data.materials[id] = cost.materials[id]
		check(cook.service("cook", "hunter_stew"), lang + " inn commits one stew")
		opening_health(profile_path, lang, 145)
		opening_health(profile_path, "en" if lang == "ko" else "ko", 120)
	preload("test_scratch.gd").clear(scratch)
	var arena := Arena.new()
	arena.profile = Profile.new("user://r2-localization-test.json")
	Arena.launch_next_run = true
	root.add_child(arena)
	for lang in ["en", "ko"]:
		arena.words = Words.new(lang)
		var words = arena.words
		check(words.book.weapons.size() == 6, lang + " six weapon names")
		for id: String in ["slash", "dagger", "orb", "ancient_lightning", "thorn_whip", "sylph_flame"]:
			var entry: Dictionary = arena.weapons[id]
			check(entry.id == id and not entry.has("name") and words.weapon_key(entry.get("upgrade_id", id)) == id, lang + " legacy recipe " + id)
			var marker: String = lang + "-test-" + id
			words.book.weapons[id].name = marker
			for lv in range(entry.levels.size()):
				arena.levels[id] = lv
				var card := arena._option(id)
				check(card.name == marker and card.level == lv + 1 and complete_card(card), "%s weapon %s L%d" % [lang, id, lv + 1])
		for id: String in arena.passives:
			var entry: Dictionary = arena.passives[id]
			for lv in range(entry.levels.size()):
				arena.levels[id] = lv
				var card := arena._option(id)
				check(card.name == words.get_text("passives." + str(entry.id) + ".name") and complete_card(card), "%s passive %s L%d" % [lang, id, lv + 1])
		for id: String in arena.rules.supplies:
			check(complete_card(arena._option(id)), lang + " supply " + id)
	arena.free()
	print("LOCALIZATION TESTS ", count, " failures ", failures)
	quit(1 if failures else 0)

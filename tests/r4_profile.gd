extends SceneTree

const Profile := preload("res://village_profile.gd")
const Words := preload("res://village_text.gd")
var checks := 0
var failed := 0

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		printerr("FAIL ", message)

func _initialize() -> void:
	var path := "user://r4-migration-%d.json" % OS.get_process_id()
	var p := Profile.new(path)
	var old: Dictionary = p.data.duplicate(true)
	old.codex_kills = {"sylvanor": 2, "borg": 1, "sylvanor_moonlit_antlers": 2,
		"moonlit_antlers": 3, "borg_moonlit_antlers": 1, "horn_boar": 7}
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(old))
	file.close()
	p = Profile.new(path)
	var expected := {"borg": 3, "borg_moonlit_antlers": 6, "horn_boar": 7}
	check(p.data.codex_kills == expected, "migrates old boss and part keys without losing counts")
	check(p.boss_id == "borg", "encounter table defines the canonical boss")
	check(not p.store_run_rewards(-1, {}, {}), "a debit cannot overdraw the shop wallet")
	check(p.store_run_rewards(0, {}, {"moonlit_antlers": 1}), "legacy part ID can still be recorded as a codex event")
	check(not p.data.first_expedition_settled, "numeric legacy call does not spend first expedition reward")
	expected.borg_moonlit_antlers += 1
	check(Profile.new(path).data.codex_kills == expected, "canonical counters survive a second load exactly once")
	for lang in ["en", "ko"]:
		var words := Words.new(lang)
		var source: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/materials.json"))
		for item: Dictionary in p.catalog.materials:
			var row: Dictionary = source[item.id]
			var label := "materials.%s.name" % item.id
			check(not row.has("name") and not item.has("name_ko") and not words.get_text(label).is_empty() and words.get_text(label) != label, lang + " material " + str(item.id))
	var absolute := ProjectSettings.globalize_path(path)
	for candidate in [absolute, absolute + ".bak", absolute + ".tmp"]:
		if FileAccess.file_exists(candidate):
			DirAccess.remove_absolute(candidate)
	print("R4 PROFILE checks=%d failures=%d" % [checks, failed])
	quit(1 if failed else 0)

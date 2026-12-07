extends RefCounted

const WEAPON_PARAMS := {"dmg":"damage", "cd":"cooldown_sec", "range":"range_m", "count":"projectile_count",
	"pierce":"pierce", "dur":"duration_sec", "aoe":"aoe_radius_m", "dot":"dot_damage_per_sec"}

var book: Dictionary
var locale := "ko"
var _weapon_keys: Dictionary = {}

func weapon_key(id: String) -> String:
	if _weapon_keys.is_empty():
		var rows: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/weapons.json"))
		for key: String in rows:
			_weapon_keys[str(rows[key].get("upgrade_id", key))] = key
	return _weapon_keys.get(id, id)

func number(value: float) -> String:
	return str(roundi(value)) if is_equal_approx(value, roundf(value)) else String.num(value, 2).trim_suffix("0")

func _init(language := "") -> void:
	if language.is_empty():
		language = TranslationServer.get_locale().get_slice("_", 0).get_slice("-", 0)
		if OS.has_feature("web"):
			var override = JavaScriptBridge.eval("new URLSearchParams(location.search).get('lang')")
			if override in ["ko", "en"]:
				language = override
	if language != "en":
		language = "ko"
	locale = language
	book = JSON.parse_string(FileAccess.get_file_as_string("res://data/act1-text-%s.json" % language))

func get_text(path: String, bindings: Dictionary = {}) -> String:
	var value: Variant = book
	var remaining := path
	for key in path.split("."):
		if not value is Dictionary:
			break
		# Dotted leaves can sit alongside an existing base line.
		if value.has(remaining):
			return str(value[remaining]).format(bindings)
		if not value.has(key):
			break
		value = value[key]
		remaining = remaining.substr(key.length() + 1)
	push_error("Missing localized text: " + path)
	return ""

func hunt_name(id: String) -> String:
	return get_text("port.hunt_targets." + id + ".short")

func effects(effect: Dictionary) -> String:
	var lines := PackedStringArray()
	for key: String in effect:
		var amount := float(effect[key])
		if key.ends_with("_add") or key == "craft_gold_discount":
			amount *= 100.0
		lines.append(get_text("ui.effects." + key, {"n":number(amount)}))
	return " · ".join(lines) if not lines.is_empty() else get_text("ui.village.no_effect")

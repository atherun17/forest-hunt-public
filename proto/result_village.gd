extends RefCounted

const Profile := preload("res://village_profile.gd")
const Words := preload("res://village_text.gd")
const Slice := preload("res://mb/mb_c17_loadout.gd")
const LIMIT := 3
const RECIPE_NAMES := {
	"blueprints": ""
}


static func suggestions(profile: Profile, words: Words) -> PackedStringArray:
	var lines := PackedStringArray()
	var closest := ""
	var fewest_gaps := 2147483647
	var smallest_gap := INF
	for kind: String in RECIPE_NAMES:
		for id: String in profile.recipes.get(kind, {}):
			var offer := profile.quote(kind, id)
			if offer.status == "ok":
				lines.append(_available_line(words, kind, id, offer))
				if lines.size() == LIMIT:
					return lines
			elif lines.is_empty() and offer.status in ["insufficient_gold", "insufficient_materials"]:
				var missing := PackedStringArray()
				var gap := 0.0
				var gold := int(offer.cost) - int(profile.data.gold)
				if gold > 0:
					missing.append(words.get_text("ui.result.village.gold", {"n": gold}))
					gap += float(gold) / float(offer.cost)
				for material: String in offer.materials:
					var required := int(offer.materials[material])
					var amount := required - int(profile.data.materials.get(material, 0))
					if amount > 0:
						missing.append(_material_cost(words, material, amount))
						gap += float(amount) / float(required)
				# Prefer fewer missing resource types, then the smaller proportional shortfall.
				if missing.size() < fewest_gaps or (missing.size() == fewest_gaps and gap < smallest_gap):
					fewest_gaps = missing.size()
					smallest_gap = gap
					closest = words.get_text("ui.result.village.next", {
						"item": _recipe_name(words, kind, id), "missing": ", ".join(missing)
					})
	if lines.is_empty():
		lines.append(words.get_text("ui.result.village.complete") if closest.is_empty() else closest)
	return lines


static func _available_line(words: Words, kind: String, id: String, offer: Dictionary) -> String:
	var costs := PackedStringArray()
	if int(offer.cost) > 0:
		costs.append(words.get_text("ui.result.village.gold", {"n": int(offer.cost)}))
	for material: String in offer.materials:
		costs.append(_material_cost(words, material, int(offer.materials[material])))
	var place := "hearth" if kind == "facilities" and id == "rune_altar" else "forge"
	var action := "blueprint_available"
	var line := words.get_text("ui.result.village." + action, {
		"place": words.get_text("port.places." + place + ".name"),
		"item": _recipe_name(words, kind, id)
	})
	return words.get_text("ui.result.village.with_cost", {"action": line, "cost": ", ".join(costs)}) if not costs.is_empty() else line


static func _recipe_name(words: Words, kind: String, id: String) -> String:
	var names := PackedStringArray()
	for unlock: String in Slice.DATA.data.pool.blueprints[id].unlocks:
		names.append(Slice.label(unlock, words.locale == "en"))
	return ", ".join(names)


static func _material_cost(words: Words, id: String, amount: int) -> String:
	return words.get_text("ui.result.village.material", {
		"name": words.get_text("materials." + id + ".name"), "n": amount
	})

extends RefCounted

const DATA := preload("res://data/mb_c17_weapons.json")
const MOTION := preload("res://mb/mb_c17_staff_motion.res")
const SECTION := {"weapon": "weapons", "card": "cards", "tag": "tags", "artifact": "artifacts"}


static func catalog(base: Dictionary) -> Dictionary:
	var result: Dictionary = DATA.data.duplicate(true)
	for id: String in result.weapons:
		var row: Dictionary = result.weapons[id]
		if row.has("class"):
			result.weapons[id] = result.weapons[row["class"]].duplicate(true).merged(row.get("perk", {}), true).merged({"family": row["class"]})
		elif base.weapons.has(id):
			var basic: Dictionary = base.weapons[id].actions.basic.duplicate(true)
			basic.merge(row.actions.basic, true)
			row.actions.basic = basic
	return result


static func family(id: String) -> String:
	return DATA.data.weapons.get(id, {}).get("class", id)


static func starter(owner: int, weapon := "sword") -> Dictionary:
	var card := "spark" if weapon == "staff" else "crosscut"
	return build({"weapon": weapon, "basic_tags": [null, null],
		"cards": [[card, null, null]], "artifacts": []}, owner)


static func restore(build_data: Variant, owner: int) -> Dictionary:
	if not build_data is Dictionary or not build_data.get("slice", false) \
			or not DATA.data.weapons.has(build_data.get("weapon", "")):
		return starter(owner)
	var saved: Dictionary = build_data.duplicate(true)
	saved.owner = owner
	for entry: Variant in saved.get("cards", {}).values():
		if not DATA.data.cards.has(entry.get("card")):
			return starter(owner)
		for i in entry.tags.size():
			if entry.tags[i] != null and entry.tags[i].id not in supply("tag"):
				entry.tags[i] = null
	var artifacts: Array = saved.get("artifacts", [])
	artifacts.resize(int(DATA.data.slots.artifacts))
	for i in artifacts.size():
		var item: Variant = artifacts[i]
		if item != null:
			artifacts[i] = artifact(item.instance, owner) if item.instance in supply("artifact") else null
	saved.artifacts = artifacts
	for i in saved.basic_tags.size():
		if saved.basic_tags[i] != null and saved.basic_tags[i].id not in supply("tag"):
			saved.basic_tags[i] = null
	return saved


static func bind_motion(player: AnimationPlayer) -> void:
	if player != null and not player.has_animation_library(&"SliceCast"):
		player.add_animation_library(&"SliceCast", MOTION)


static func apply_ranks(loadout: Dictionary, ranks: Dictionary, step: float) -> void:
	for card: Dictionary in loadout.cards.values():
		card.mv_scale = 1.0 + (int(ranks.get(card.card, 1)) - 1) * step
	for index in loadout.artifacts.size():
		var item: Variant = loadout.artifacts[index]
		if item == null:
			continue
		var definition := artifact(item.instance, loadout.owner)
		var scale := 1.0 + (int(ranks.get(item.instance, 1)) - 1) * step
		for bonus: Dictionary in definition.get("bonuses", []):
			bonus.value *= scale
		for key: String in definition.get("stats", {}):
			definition.stats[key] *= scale
		loadout.artifacts[index] = definition


static func label(id: String, english: bool) -> String:
	var pair: Array = DATA.data.labels.get(id, [])
	return id if pair.is_empty() else pair[int(english)]


static func item_kind(id: String) -> String:
	for kind: String in ["card", "tag", "artifact"]:
		if DATA.data[SECTION[kind]].has(id):
			return kind
	return ""


static func offer_description(id: String, english: bool) -> String:
	var pair: Array = DATA.data.offer_descriptions.get(id, [])
	return "" if pair.is_empty() else pair[int(english)]


static func from_preset(id: String, owner: int) -> Dictionary:
	return build(DATA.data.presets[id], owner)


static func build(row: Dictionary, owner: int) -> Dictionary:
	var result := {"owner": owner, "weapon": row.weapon, "basic_tags": ranked_tags(row.basic_tags),
		"cards": {}, "artifacts": [], "slice": true}
	for i in row.cards.size():
		var card: Variant = row.cards[i]
		if card != null:
			result.cards[str(i)] = {"card": card[0], "tags": ranked_tags(card.slice(1))}
	for id: String in row.artifacts:
		result.artifacts.append(artifact(id, owner))
	evolve(result)
	return result


static func ranked_tags(ids: Array) -> Array:
	return ids.map(func(id: Variant) -> Variant:
		if id is Dictionary:
			return id.duplicate()
		return null if id == null else {"id": id, "rank": 1})


static func artifact(id: String, owner: int) -> Dictionary:
	return DATA.data.artifacts[id].duplicate(true).merged({"owner": owner, "instance": id})


static func supply(kind: String) -> Array:
	if not SECTION.has(kind):
		return []
	return DATA.data[SECTION[kind]].keys()


static func available(blueprints: Array) -> Dictionary:
	var result: Dictionary = DATA.data.pool.start.duplicate(true)
	for id: String in blueprints:
		var row: Dictionary = DATA.data.pool.blueprints.get(id, {})
		for item: String in row.get("unlocks", []):
			for section: String in SECTION.values():
				if DATA.data[section].has(item):
					result[section].append(item)
	return result


static func evolve(loadout: Dictionary) -> Array[String]:
	var discovered: Array[String] = []
	var artifacts: Array = loadout.get("artifacts", [])
	for entry: Variant in loadout.cards.values():
		if not entry is Dictionary or not entry.get("tags") is Array:
			continue
		entry.erase("evolution")
		for id: String in DATA.data.evolutions:
			var rule: Dictionary = DATA.data.evolutions[id]
			if entry.get("card") != rule.card:
				continue
			var needed: String = rule.get("tag", "")
			var tagged: bool = needed.is_empty() or entry.tags.any(func(tag: Variant) -> bool:
				return tag is Dictionary and tag.get("id") == needed)
			var equipped := artifacts.any(func(row: Variant) -> bool: return row is Dictionary and row.get("instance") == rule.artifact)
			if tagged and equipped:
				entry.evolution = id
				discovered.append(id)
	return discovered


static func owned(loadout: Dictionary) -> Array[String]:
	var ids: Array[String] = [loadout.weapon]
	for tag: Variant in loadout.basic_tags:
		if tag != null:
			ids.append(tag.id)
	for entry: Dictionary in loadout.cards.values():
		ids.append(entry.card)
		for tag: Variant in entry.tags:
			if tag != null:
				ids.append(tag.id)
	for row: Variant in loadout.get("artifacts", []):
		if row != null:
			ids.append(row.instance)
	return ids


static func tag_ranks(loadout: Dictionary, stored: Dictionary) -> void:
	var groups := [loadout.basic_tags]
	for row: Dictionary in loadout.cards.values():
		groups.append(row.tags)
	for tags: Array in groups:
		for tag: Variant in tags:
			if tag != null:
				stored[tag.id] = maxi(int(stored.get(tag.id, 1)), int(tag.rank))

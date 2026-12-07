extends RefCounted

const Slice := preload("res://mb/mb_c17_loadout.gd")


static func edit(host, group: String, index: int, id: String) -> Dictionary:
	match group:
		"weapon": return weapon(host, id)
		"card": return card(host, index, id)
		"basic_tag": return tag(host, "basic", index, id)
		"artifact": return artifact(host, id, index)
	return tag(host, group.trim_prefix("card_tag_"), index, id)


static func card(host, index: int, card: String) -> Dictionary:
	var loadout: Dictionary = host.runner.actions.checkpoint(host.HERO)
	if loadout.is_empty() or index < 0 or index >= int(host.action_compiler.profile.slots.skill):
		return {}
	var key := str(index)
	if not card.is_empty() and card not in host.slice_inventory:
		return {}
	if card.is_empty():
		loadout.cards.erase(key)
	else:
		var empty_tags: Array = []
		empty_tags.resize(int(host.action_compiler.profile.slots.card))
		var entry: Dictionary = loadout.cards.get(key, {"tags": empty_tags})
		if entry.get("card") != card:
			entry.erase("evolution")
		entry.card = card
		loadout.cards[key] = entry
	return loadout


static func tag(host, slot: String, index: int, tag: String, rank := 0) -> Dictionary:
	var loadout: Dictionary = host.runner.actions.checkpoint(host.HERO)
	if loadout.is_empty():
		return {}
	var tags: Array = loadout.basic_tags if slot == "basic" else loadout.cards.get(slot, {}).get("tags", [])
	if index < 0 or index >= tags.size():
		return {}
	if not tag.is_empty() and tag not in host.slice_inventory:
		return {}
	if rank == 0:
		rank = int(host.slice_ranks.get(tag, 1))
	tags[index] = null if tag.is_empty() else {"id": tag, "rank": rank}
	return loadout


static func weapon(host, weapon: String) -> Dictionary:
	var loadout: Dictionary = host.runner.actions.checkpoint(host.HERO)
	if loadout.is_empty():
		return {}
	if weapon not in host.slice_inventory:
		return {}
	loadout.weapon = weapon
	if Slice.family(weapon) == "staff":
		for slot: String in loadout.cards.keys():
			if loadout.cards[slot].card == "crosscut":
				loadout.cards.erase(slot)
	fit_tags(loadout, host.action_compiler, host.HERO)
	return loadout


static func fit_tags(loadout: Dictionary, compiler: RefCounted, owner: int) -> void:
	Slice.evolve(loadout)
	for slot: String in ["basic"] + loadout.cards.keys():
		if compiler.compile(loadout, owner, slot).has("spec"):
			continue
		var tags: Array = loadout.basic_tags if slot == "basic" else loadout.cards[slot].tags
		var installed := tags.duplicate()
		tags.fill(null)
		for index in installed.size():
			tags[index] = installed[index]
			if not compiler.compile(loadout, owner, slot).has("spec"):
				tags[index] = null


static func artifact(host, id: String, index: int) -> Dictionary:
	if not id.is_empty() and (id not in host.slice_inventory or not Slice.DATA.data.artifacts.has(id)):
		return {}
	var loadout: Dictionary = host.runner.actions.checkpoint(host.HERO)
	var artifacts: Array = loadout.artifacts
	var capacity := int(host.action_compiler.profile.slots.artifact)
	if index < 0 or index >= capacity:
		return {}
	if artifacts.any(func(row: Variant) -> bool: return row != null and row.instance == id):
		return {}
	artifacts.resize(capacity)
	artifacts[index] = null if id.is_empty() else Slice.artifact(id, host.HERO)
	return loadout


static func prepare(loadout: Dictionary, compiler: RefCounted, owner: int, ranks: Dictionary) -> Dictionary:
	var discoveries: Array[String] = []
	if loadout.get("slice", false) and loadout.get("artifacts", []) is Array and loadout.get("cards") is Dictionary:
		loadout = loadout.duplicate(true)
		discoveries = Slice.evolve(loadout)
		Slice.apply_ranks(loadout, ranks, float(compiler.profile.rank.scalar_step))
	return compiler.prepare(loadout, owner).merged({"build": loadout, "discoveries": discoveries})

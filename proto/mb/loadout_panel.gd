extends ColorRect

signal dismissed

const EquipComponent := preload("res://ui/mb_equip_component/equip_component.gd")
const Chronicle := preload("res://ui/chronicle_skin.gd")
const Slice := preload("res://mb/mb_c17_loadout.gd")
const ITEM_ICONS := {
	"weapon": {"": "item/stre", "staff": "item/will", "carapace_staff": "item/will"},
	"card": {"": "item/I02S", "rush": "item/wtlg", "ward": "item/I02O", "spark": "item/tbsm",
		"circle": "item/sror", "rain": "item/ofro", "volley": "item/I03H", "hunt_mark": "Ubal/passive/1/ANsi", "snare": "Uwar/passive/2/A03U"},
	"tag": {"": "item/tkno", "wave": "item/wcyc", "blast": "item/tmsc", "wide": "item/sror",
		"multihit": "item/tmmt", "burst": "item/I03H", "sip": "item/wneg", "harvest": "item/wneu", "chill": "item/jdrn"},
	"artifact": {"": "item/tret", "edge": "item/stre", "wind_sheath": "item/wcyc",
		"lantern": "item/I02I", "lens": "item/I05D", "moss_charm": "item/wneu",
		"brass_buckler": "item/spsh", "ward_shard": "item/ward", "hound_fang": "Orex/hero_skill/2/Arsq"}
}


var host
var english := false
var show_progression := true
var trial_items := false
var loadout_view: Control
var loadout_reward: Button
var loadout_rank: Button


func _localized(ko: String, en: String) -> String:
	return en if english else ko


func _ready() -> void:
	color = Color("#17110ca3")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 48 if side in ["left", "right"] else 24)
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var layout := VBoxContainer.new()
	margin.add_child(layout)
	loadout_view = EquipComponent.new()
	loadout_view.english = english
	loadout_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	loadout_view.slot_selected.connect(_select_equipment_slot)
	layout.add_child(loadout_view)

	var footer := HBoxContainer.new()
	footer.theme = Chronicle.theme(18, true)
	footer.alignment = BoxContainer.ALIGNMENT_END
	layout.add_child(footer)
	var paused := Label.new()
	paused.text = _localized("전투 일시 정지", "Combat paused")
	paused.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(paused)
	loadout_reward = _footer_button(footer, _localized("캠프 상자", "Camp chest"), _camp_choices)
	loadout_rank = _footer_button(footer, "", _rank_choices)
	loadout_rank.visible = show_progression
	if trial_items:
		_footer_button(footer, _localized("시험 물품", "Trial items"), _trial_choices)
	var done := _footer_button(footer, _localized("닫기", "Close"), func(): dismissed.emit())
	done.name = "CloseLoadout"
	Chronicle.primary_action(done, true)
	_refresh_loadout()
	if show_progression and host.offer_kind == "camp":
		_camp_choices()
	else:
		_select_equipment_slot("card", 0)


func _footer_button(parent: Control, label: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = label
	button.custom_minimum_size = Vector2(128, 44)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _refresh_loadout() -> void:
	var build: Dictionary = host.runner.actions.checkpoint(host.HERO)
	var profile: Dictionary = host.action_compiler.profile.slots
	var cards: Array[Dictionary] = []
	for index in int(profile.skill):
		var card: Dictionary = build.cards.get(str(index), {})
		var row := _equipment_item("card", card.get("card", ""), _localized("기술 %d", "Skill %d") % (index + 1))
		if card.has("evolution"):
			row.text = _slice_name(card.evolution)
		row.tags = _tag_items(card.get("tags", [])) if not card.is_empty() else []
		cards.append(row)
	var artifacts: Array[Dictionary] = []
	var granted: Array[String] = []
	for index in int(profile.artifact):
		var artifact: Variant = build.artifacts[index] if index < build.artifacts.size() else null
		artifacts.append(_equipment_item("artifact", artifact.instance if artifact != null else "",
			_localized("빈 칸 %d", "Empty %d") % (index + 1)))
		if artifact == null or artifact.get("requires_weapon", Slice.family(build.weapon)) != Slice.family(build.weapon):
			continue
		for tag: Dictionary in artifact.get("tags", []):
			granted.append("%s · %s → %s" % [_slice_name(artifact.instance), _slice_name(tag.id), _action_name(tag.action)])
	var weapon := _equipment_item("weapon", build.weapon)
	weapon.tags = _tag_items(build.basic_tags)
	loadout_view.display({"weapon": {"name": weapon, "tags": weapon.tags}, "cards": cards,
		"artifacts": artifacts, "granted_tags": granted, "preview": "", "rejection": ""})
	loadout_reward.visible = show_progression and host.offer_kind == "camp"
	if show_progression:
		loadout_rank.text = _localized("기술 점수 %d", "Skill points %d") % host.progression.points


func _tag_items(tags: Array) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for index in tags.size():
		var tag: Variant = tags[index]
		var row := _equipment_item("tag", tag.id if tag != null else "", _localized("빈 태그 %d", "Empty tag %d") % (index + 1))
		if tag != null:
			row.rank = tag.rank
		rows.append(row)
	return rows


func _equipment_item(kind: String, id: String, empty := "") -> Dictionary:
	var icons: Dictionary = ITEM_ICONS[kind]
	return {"text": _equipment_name(kind, id) if not id.is_empty() else empty, "empty": id.is_empty(),
		"icon": icons.get(id, icons[""]) if not id.is_empty() else "",
		"rank": host.slice_ranks.get(id, 1)}


func _equipment_name(kind: String, id: String) -> String:
	if kind == "card":
		return _card_name(id)
	if id == "unarmed":
		return _localized("맨손", "Unarmed")
	return _slice_name(id)


func _action_name(action: String) -> String:
	match action:
		"basic": return _localized("평타", "Basic attack")
		"direction": return _localized("방향 기술", "Directional skills")
	return action


func _choose_row(kind: String, id: String, action: Callable, key_prefix := "Choice_") -> Dictionary:
	var row := _equipment_item(kind, id, _localized("빼기", "Remove"))
	row.action = action
	row.key = key_prefix + (id if not id.is_empty() else "remove")
	return row


func _select_equipment_slot(group: String, index: int) -> void:
	loadout_view.select_slot(group, index)
	var build: Dictionary = host.runner.actions.checkpoint(host.HERO)
	var kind := "tag" if group == "basic_tag" or group.begins_with("card_tag_") else group
	var slot := _action_slot(group, index)
	var entry: Dictionary = build.cards.get(slot, {})
	var tags: Array = build.basic_tags if slot == "basic" else entry.get("tags", [])
	var equipped := ""
	var choices: Array
	match kind:
		"weapon":
			equipped = build.weapon
			choices = Slice.supply(kind)
		"card":
			equipped = entry.get("card", "")
			choices = host.action_catalog.cards.keys()
		"tag":
			equipped = tags[index].id if tags[index] != null else ""
			choices = host.action_catalog.tags.keys()
		"artifact":
			var artifact: Variant = build.artifacts[index] if index < build.artifacts.size() else null
			equipped = artifact.instance if artifact != null else ""
			choices = Slice.supply(kind)
	var title := _slot_title(group, index)
	var selected_name := _equipment_name(kind, equipped) if not equipped.is_empty() else _localized("빈 칸", "Empty")
	var detail := _item_description(equipped)
	if not entry.get("evolution", "").is_empty() and kind == "card":
		selected_name = _slice_name(entry.evolution)
	var spec: Dictionary = host.runner.actions.spec(host.HERO, slot)
	if not spec.is_empty():
		detail += ("\n" if not detail.is_empty() else "") + _describe_spec(spec)
	loadout_view.describe(title + " · " + selected_name, detail)
	loadout_view.set_feedback(_localized("끼울 물품을 고르면 달라지는 판정을 미리 볼 수 있습니다.", "Choose an item to preview the change."), "")
	var rows: Array[Dictionary] = []
	for id: String in choices:
		if id not in host.slice_inventory or id == equipped:
			continue
		rows.append(_choose_row(kind, id, _preview_equipment.bind(group, index, kind, id)))
	if kind != "weapon" and not equipped.is_empty():
		rows.append(_choose_row(kind, "", _preview_equipment.bind(group, index, kind, "")))
	if rows.is_empty():
		loadout_view.set_feedback(_localized("이 칸에 끼울 수 있는 보유 물품이 없습니다.", "You have no other items for this slot."), "")
	loadout_view.show_choices(rows)


func _slot_title(group: String, index: int) -> String:
	match group:
		"weapon": return _localized("무기", "Weapon")
		"card": return _localized("기술 %d", "Skill %d") % (index + 1)
		"artifact": return _localized("아티팩트 %d", "Artifact %d") % (index + 1)
		"basic_tag": return _localized("평타 태그 %d", "Basic tag %d") % (index + 1)
	return _localized("기술 %d · 태그 %d", "Skill %d · Tag %d") % [int(group.trim_prefix("card_tag_")) + 1, index + 1]


func _action_slot(group: String, index: int) -> String:
	if group == "card":
		return str(index)
	if group.begins_with("card_tag_"):
		return group.trim_prefix("card_tag_")
	return "basic" if group in ["weapon", "basic_tag"] else ""


func _item_description(id: String) -> String:
	return Slice.offer_description(id, english)


static func _number_text(value: float) -> String:
	return ("%.2f" % value).rstrip("0").trim_suffix(".")


func _describe_spec(spec: Dictionary) -> String:
	var parts: Array[String] = []
	for bucket: String in ["deliveries", "impact"]:
		for delivery: Dictionary in spec.get(bucket, []):
			var title: String
			match delivery.kind:
				"contact": title = _localized("베기", "Contact")
				"projectile": title = _localized("투사체", "Projectile")
				"wave": title = _localized("검기", "Blade wave")
				"field", "impact_field": title = _localized("지속 장판", "Lingering field")
				"target": title = _localized("대상 타격", "Target strike")
				"self": title = _localized("자신에게 적용", "Self")
				_: title = _localized("범위 타격", "Area strike")
			match delivery.get("shape", ""):
				"radius": title = _localized("원형", "Circle") + " · " + title
				"cone": title = _localized("부채꼴", "Cone") + " · " + title
				"line": title = _localized("직선", "Line") + " · " + title
				"ring": title = _localized("고리", "Ring") + " · " + title
			if delivery.has("range"):
				title += _localized(" 사거리 %sm", " range %sm") % _number_text(delivery.range)
			if delivery.has("radius"):
				title += _localized(" 반경 %sm", " radius %sm") % _number_text(delivery.radius)
			if delivery.has("multi_hit"):
				title += _localized(" %d회 적중", " %d hits") % delivery.multi_hit
			if delivery.has("burst"):
				title += _localized(" %d발", " %d shots") % delivery.burst
			if delivery.has("pierce"):
				title += _localized(" 관통 %d", " pierce %d") % delivery.pierce
			if delivery.has("target_count"):
				title += _localized(" 대상 %d", " %d targets") % delivery.target_count
			if delivery.has("duration"):
				title += _localized(" %s초", " %ss") % _number_text(delivery.duration)
			parts.append(title)
	if spec.slot != "basic":
		parts.append(_localized("마나 %s · 재사용 %s초", "Mana %s · Cooldown %ss")
			% [_number_text(spec.cost), _number_text(spec.cooldown)])
	return " · ".join(parts)


func _preview_equipment(group: String, index: int, kind: String, id: String) -> void:
	var build: Dictionary = host.runner.actions.checkpoint(host.HERO)
	var candidate: Dictionary = host.loadout_candidate(group, index, id)
	var result: Dictionary = {} if candidate.is_empty() else host.preview_loadout(candidate)
	var rejection := str(result.get("message_en" if loadout_view.english else "message", result.get("data_error", "")))
	if candidate.is_empty():
		rejection = _localized("같은 아티팩트는 한 번만 끼울 수 있습니다.", "Each artifact can only be equipped once.") if group == "artifact" \
			else _localized("지금은 이 칸을 바꿀 수 없습니다.", "This slot cannot be changed now.")
	var title := _equipment_name(kind, id) if not id.is_empty() else _localized("빼기", "Remove")
	var lines: Array[String] = [title]
	var description := _item_description(id)
	if not description.is_empty():
		lines.append(description)
	if result.has("specs"):
		var slot := _action_slot(group, index)
		var spec: Dictionary = result.specs.get(slot, {})
		if not spec.is_empty():
			lines.append(_describe_spec(spec))
			if not spec.evolution.is_empty():
				lines.append(_localized("진화 · ", "Evolution · ") + _slice_name(spec.evolution))
		if kind == "weapon":
			lines.append_array(_weapon_changes(build, result.build))
		elif kind == "artifact":
			lines.append_array(_artifact_changes(build, result.build, index))
	loadout_view.set_feedback("\n".join(lines), rejection)
	var apply_label := _localized("끼우기", "Equip") if not id.is_empty() else _localized("빼기 확정", "Confirm removal")
	loadout_view.show_choices([
		{"text": apply_label, "key": "ApplyChoice", "action": _apply_equipment.bind(group, index, id),
			"disabled": not result.has("specs"), "primary": true},
		{"text": _localized("목록으로", "Back to items"), "key": "BackToItems", "action": _select_equipment_slot.bind(group, index)}])


func _weapon_changes(before: Dictionary, after: Dictionary) -> Array[String]:
	var removed: Array[String] = []
	for slot: String in ["basic"] + before.cards.keys():
		var from: Dictionary = {"tags": before.basic_tags} if slot == "basic" else before.cards[slot]
		var to: Dictionary = {"tags": after.basic_tags} if slot == "basic" else after.cards.get(slot, {})
		if to.is_empty():
			removed.append(_card_name(from.card))
			continue
		for index in from.tags.size():
			if from.tags[index] != null and to.tags[index] == null:
				removed.append(_slice_name(from.tags[index].id))
	return [] if removed.is_empty() else [_localized("함께 빠짐 · ", "Also removed · ") + ", ".join(removed)]


func _artifact_changes(before: Dictionary, after: Dictionary, index: int) -> Array[String]:
	var old: Variant = before.artifacts[index] if index < before.artifacts.size() else null
	var next: Variant = after.artifacts[index]
	var old_stats: Dictionary = old.get("stats", {}) if old != null else {}
	var new_stats: Dictionary = next.get("stats", {}) if next != null else {}
	var lines: Array[String] = []
	for key: String in ["max_hp_flat", "hp_regen_per_sec"]:
		var delta := float(new_stats.get(key, 0)) - float(old_stats.get(key, 0))
		if not is_zero_approx(delta):
			var label := _localized("최대 체력", "Maximum HP") if key == "max_hp_flat" else _localized("초당 체력 회복", "HP per second")
			lines.append("%s %s%s" % [label, "+" if delta > 0 else "", _number_text(delta)])
	return lines


func _apply_equipment(group: String, index: int, id: String) -> void:
	var candidate: Dictionary = host.loadout_candidate(group, index, id)
	if not candidate.is_empty() and host.equip_actions(candidate):
		_refresh_loadout()
		_select_equipment_slot(group, index)
		return
	loadout_view.set_feedback("", host.action_rejection if not host.action_rejection.is_empty() else
		_localized("지금은 장착을 바꿀 수 없습니다.", "Equipment cannot be changed right now."))


func _camp_choices() -> void:
	var rows: Array[Dictionary] = []
	for offer: Dictionary in host.pending_offers:
		rows.append(_choose_row("artifact", offer.id, _take_camp_offer.bind(offer.id)))
		if offer.fit:
			rows.back().text += _localized(" · 맞춤", " · Fits")
	_secondary_choices(_localized("캠프 상자", "Camp chest"),
		_localized("보상 하나를 가방에 넣습니다.", "Choose one reward to put in your bag."), rows)


func _take_camp_offer(id: String) -> void:
	host.take_offer(id)
	_refresh_loadout()
	_select_equipment_slot("artifact", 0)


func _rank_choices() -> void:
	var rows: Array[Dictionary] = []
	for id: String in host.slice_inventory:
		var kind := Slice.item_kind(id)
		var rank: int = host.slice_ranks.get(id, 1)
		if kind.is_empty() or rank >= 5:
			continue
		rows.append(_choose_row(kind, id, _upgrade_equipment.bind(id)))
		rows.back().text += "  %d → %d" % [rank, rank + 1]
		rows.back().disabled = host.progression.points == 0
	_secondary_choices(_localized("기술 점수 %d", "Skill points %d") % host.progression.points,
		_localized("점수 1로 카드·태그·아티팩트의 랭크를 올립니다.", "Spend one point to rank up a card, tag or artifact."), rows)


func _upgrade_equipment(id: String) -> void:
	var upgraded: bool = host.upgrade_item(id)
	_refresh_loadout()
	_rank_choices()
	if not upgraded:
		loadout_view.set_feedback("", host.action_rejection)


func _trial_choices() -> void:
	var rows: Array[Dictionary] = []
	for id: String in Slice.DATA.data.presets:
		rows.append({"text": _slice_name(id), "key": "Preset_" + id, "action": _load_preset.bind(id)})
	for kind: String in Slice.SECTION:
		rows.append({"text": {"weapon": _localized("무기", "Weapons"), "card": _localized("카드", "Cards"),
			"tag": _localized("태그", "Tags"), "artifact": _localized("아티팩트", "Artifacts")}[kind],
			"key": "Supply_" + kind, "action": _supply_choices.bind(kind)})
	_secondary_choices(_localized("시험 물품", "Trial items"),
		_localized("시험 빌드를 불러오거나 물품을 받습니다.", "Load a trial build or acquire items."), rows)


func _load_preset(id: String) -> void:
	if host.load_slice_preset(id):
		loadout_rank.visible = show_progression
		_refresh_loadout()
		_select_equipment_slot("weapon", 0)


func _supply_choices(kind: String) -> void:
	var rows: Array[Dictionary] = []
	for id: String in Slice.supply(kind):
		if id not in host.slice_inventory:
			rows.append(_choose_row(kind, id, _acquire_trial_item.bind(kind, id)))
	rows.append({"text": _localized("시험 물품으로", "Back to trial items"), "key": "BackToSupply", "action": _trial_choices})
	_secondary_choices(_localized("시험 물품 받기", "Acquire trial items"), "", rows)


func _acquire_trial_item(kind: String, id: String) -> void:
	host.debug_acquire(kind, id)
	_supply_choices(kind)


func _secondary_choices(title: String, detail: String, rows: Array[Dictionary]) -> void:
	loadout_view.select_slot("", 0)
	loadout_view.describe(title, "")
	loadout_view.set_feedback(title + ("\n" + detail if not detail.is_empty() else ""), "")
	loadout_view.show_choices(rows)


func _slice_name(id: String) -> String:
	match id:
		"wave":
			return _localized("검기", "Wave")
		"pierce":
			return _localized("관통", "Pierce")
		"multihit":
			return _localized("다단", "Multi-hit")
		"cone":
			return _localized("원뿔", "Cone")
		"ring":
			return _localized("고리", "Ring")
		"orbit":
			return _localized("궤도", "Orbit")
	return Slice.label(id, english)


func _card_name(card: String) -> String:
	return _slice_name(card)

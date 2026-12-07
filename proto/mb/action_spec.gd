extends RefCounted
## Compiles equipment data into a detached action snapshot. The runner owns its lifetime.

const Slice := preload("res://mb/mb_c17_loadout.gd")
const Runner := preload("res://mb/effect_runner.gd")
const SPECIAL_CARDS := preload("res://data/specials.json")
const PROFILE_PATH := "res://mb/simulation_fixtures/actionspec_trial.json"
const ACTIONS := ["basic", "direction", "target", "point", "self", "dash", "channel", "charge"]
const AXES := {"source": ["basic", "skill", "artifact", "summon"],
	"delivery": ["contact", "projectile", "line", "burst", "field"],
	"time": ["instant", "lasting"], "target": ["boss", "boss_part"]}
const DELIVERY := {
	"contact": {"axis": "contact", "requires": ["contact"]},
	"projectile": {"axis": "projectile", "travel": true, "requires": ["socket"]},
	"wave": {"axis": "line", "travel": true, "requires": ["direction"]},
	"target": {"axis": "burst", "actions": ["target"]},
	"area": {"axis": "burst", "actions": ["point"]},
	"self_area": {"axis": "burst", "actions": ["self"]},
	"field": {"axis": "field", "actions": ["point", "self", "channel"]},
	"self": {"axis": "burst", "actions": ["self"]},
	"impact_area": {"axis": "burst", "anchor": "impact"},
	"impact_field": {"axis": "field", "anchor": "impact"},
}
const STAGES := [
	["extra"], ["shape", "selector", "target_count"],
	["multi_hit", "burst", "tick", "channel", "pierce", "bounce", "split", "homing", "orbit", "return"],
	["effect"],
]
const TRAVEL_TAGS := ["pierce", "bounce", "split", "homing", "orbit", "return"]
const COUNT_TAGS := ["target_count", "multi_hit", "burst", "tick", "channel", "pierce", "bounce", "split"]
const SHAPES := ["cone", "line", "radius", "ring"]
const SELECTORS := ["nearest", "lowest_hp", "marked"]
const PHASES := ["action_release", "hit", "critical", "kill", "received"]
const UNITS := ["hit", "cast", "target", "kill"]
const SPECIALS := {"summon": ["summon"], "clone": ["illusion"],
	"transform": ["transform"], "revive": ["reincarnate", "resurrect"]}

var profile: Dictionary
var _catalog: Dictionary
var error := ""


static func trial_profile() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PROFILE_PATH))
	if not parsed is Dictionary:
		return {}
	return parsed


func _init(catalog: Dictionary) -> void:
	profile = trial_profile()
	if catalog.has("slots"):
		profile.slots.artifact = catalog.slots.artifacts
	_catalog = catalog.duplicate(true)
	error = _profile_error()
	if error.is_empty():
		error = _catalog_error()


func _profile_error() -> String:
	for group: String in ["trial_catalog", "rank", "slots", "limits", "motion", "mv"]:
		if not profile.get(group) is Dictionary:
			return "시험 프로필 오류: " + group
	for key: String in ["basic", "card", "skill", "artifact"]:
		if not _count(profile.slots.get(key), 0 if key == "artifact" else 1):
			return "시험 프로필 칸 수 오류: " + key
	if not _count(profile.rank.get("max"), 1) or not _count(profile.rank.get("count_step"), 0) \
			or not _number(profile.rank.get("scalar_step"), 0) or not _number(profile.motion.get("max_rate"), 0, true):
		return "시험 프로필 성장·속도 오류"
	for key: String in ["depth", "children", "active", "operations"]:
		if not _count(profile.limits.get(key), 1):
			return "시험 프로필 안전 한도 오류: " + key
	for key: String in profile.mv:
		if not profile.mv[key] is Dictionary or not _number(profile.mv[key].get("value"), 0):
			return "시험 프로필 MV 오류: " + key
	return ""


func _catalog_error() -> String:
	for key: String in ["weapons", "cards", "tags", "fallback", "evolutions", "event_graph"]:
		if not _catalog.get(key, {}) is Dictionary:
			return "정의 표 오류: " + key
	for action: String in _catalog.get("fallback", {}):
		if action not in ACTIONS or not _valid_action(_catalog.fallback[action]):
			return "공용 행동 정의 오류: " + action
	for id: String in _catalog.get("weapons", {}):
		var weapon: Variant = _catalog.weapons[id]
		if not weapon is Dictionary or not weapon.get("actions") is Dictionary or not _valid_base(weapon.get("basic")):
			return "무기 정의 오류: " + id
		if weapon.basic.action != "basic" or weapon.basic.slots != profile.slots.basic \
				or not weapon.actions.has("basic") or not _valid_modifiers(weapon):
			return "무기 평타 또는 특전 정의 오류: " + id
		for action: String in weapon.actions:
			if action not in ACTIONS or not _valid_action(weapon.actions[action]):
				return "무기 행동 정의 오류: " + id + "/" + action
	for id: String in _catalog.get("cards", {}):
		var card: Variant = _catalog.cards[id]
		if not _valid_base(card) or card.action == "basic" or not _number(card.get("cooldown"), 0, true) \
				or card.slots != profile.slots.card:
			return "카드 정의 오류: " + id
	for id: String in _catalog.get("tags", {}):
		if not _valid_tag(_catalog.tags[id]):
			return "태그 정의 오류: " + id
	for id: String in _catalog.get("evolutions", {}):
		var evolution: Variant = _catalog.evolutions[id]
		if not evolution is Dictionary or not evolution.get("card") in _catalog.get("cards", {}) \
				or not evolution.get("result") is Dictionary or evolution.result.is_empty():
			return "진화 정의 오류: " + id
		var transformed := _evolve(_catalog.cards[evolution.card], evolution.result)
		if not _valid_base(transformed) or transformed.action == "basic" or transformed.slots != profile.slots.card \
				or not _number(transformed.get("cooldown"), 0, true):
			return "진화 결과 오류: " + id
		if evolution.get("next", "") == id or not _bounded_graph(_catalog.evolutions, id, "next"):
			return "끝나지 않는 진화 그래프: " + id
	for id: String in _catalog.get("event_graph", {}):
		if not _bounded_graph(_catalog.event_graph, id, "next"):
			return "끝나지 않는 사건 그래프 또는 없는 참조: " + id
	return ""


static func _evolve(card: Dictionary, definition: Dictionary) -> Dictionary:
	var result := card.duplicate(true)
	if definition.has("mv") and not definition.has("mv_ref"):
		result.erase("mv_ref")
	result.merge(definition.duplicate(true), true)
	return result


static func _bounded_graph(graph: Dictionary, first: String, link: String) -> bool:
	var active := {}
	var visited := {}
	var pending := [[first, false]]
	while not pending.is_empty():
		var row: Array = pending.pop_back()
		var id: String = row[0]
		if row[1]:
			active.erase(id)
			visited[id] = true
			continue
		if visited.has(id):
			continue
		if active.has(id) or not graph.get(id) is Dictionary:
			return false
		active[id] = true
		pending.append([id, true])
		var next: Variant = graph[id].get(link, "")
		if next is String:
			next = [] if next.is_empty() else [next]
		if not next is Array:
			return false
		for child: Variant in next:
			if not child is String:
				return false
			pending.append([child, false])
	return true


static func _number(value: Variant, minimum: float, positive := false) -> bool:
	return (value is int or value is float) and is_finite(value) and value >= minimum and (not positive or value > 0)


static func _count(value: Variant, minimum: int) -> bool:
	return _number(value, minimum) and floorf(value) == value


static func _valid_action(row: Variant) -> bool:
	if not row is Dictionary or not row.get("capabilities", []) is Array:
		return false
	for key: String in ["windup", "recovery", "range"]:
		if not _number(row.get(key, 0), 0):
			return false
	for capability: Variant in row.get("capabilities", []):
		if capability not in ["contact", "socket", "direction", "movement"]:
			return false
	return true


static func _valid_delivery(row: Variant, extra := false) -> bool:
	if not row is Dictionary or not DELIVERY.has(row.get("kind")) or not _number(row.get("radius", 1), 0, true):
		return false
	var kind: String = row.kind
	if kind in ["impact_area", "impact_field"] and not extra:
		return false
	if DELIVERY[kind].get("travel", false) and (not _number(row.get("range"), 0, true) or not _number(row.get("speed"), 0, true)):
		return false
	if kind in ["field", "impact_field"] and (not _number(row.get("interval"), 0, true) or not _number(row.get("duration"), 0, true)):
		return false
	for key: String in ["width", "inner_radius", "angle", "knockback"]:
		if row.has(key) and not _number(row[key], 0):
			return false
	return row.get("shape", "") in ["", "fixed"] + SHAPES


func _valid_base(row: Variant) -> bool:
	if not row is Dictionary or row.get("action") not in ACTIONS or not _valid_delivery(row.get("delivery")):
		return false
	if not _count(row.get("slots"), 0) or not row.get("rules", []) is Array:
		return false
	if row.has("mv_ref"):
		if not row.mv_ref is String or not profile.mv.has(row.mv_ref):
			return false
	elif not _number(row.get("mv"), 0):
		return false
	if not _valid_contracts(row):
		return false
	for rule: Variant in row.get("rules", []):
		if not _valid_rule(rule):
			return false
	return true


static func _valid_contracts(row: Dictionary) -> bool:
	var resources: Variant = row.get("resources", {})
	if not resources is Dictionary or not _number(row.get("cost", 0), 0) \
			or not _count(row.get("charges", 0), 0):
		return false
	for key: String in resources:
		if key not in ["mana", "tick_mana", "charges", "recharge"] or not _number(resources[key], 0):
			return false
	if not _count(resources.get("charges", 0), 0) or resources.get("recharge", 0) > 0 and resources.get("charges", 0) == 0:
		return false
	var channel: Variant = row.get("channel", {})
	if not channel is Dictionary or (not channel.is_empty() and (row.get("action") != "channel" \
			or not _number(channel.get("interval"), 0, true) or not _count(channel.get("ticks"), 1))) \
			or resources.get("tick_mana", 0) > 0 and row.get("action") != "channel":
		return false
	var marks: Variant = row.get("marks", {})
	if not marks is Dictionary:
		return false
	for mark: String in marks:
		var definition: Variant = marks[mark]
		if mark.is_empty() or not definition is Dictionary or not _count(definition.get("max_stacks"), 1) \
				or not _number(definition.get("duration"), 0, true) or definition.get("refresh") not in ["refresh", "keep", "replace"]:
			return false
	var special: Variant = row.get("special", [])
	if not special is Array:
		return false
	for contract: Variant in special:
		if not contract is Dictionary or not SPECIALS.has(contract.get("kind")) \
				or not contract.get("rule") is String:
			return false
		var matches := false
		for rule: Variant in row.get("rules", []):
			if not rule is Dictionary or rule.get("id") != contract.rule or not rule.get("do", []) is Array:
				continue
			for operation: Variant in rule.get("do", []):
				if operation is Dictionary and operation.get("op") in SPECIALS[contract.kind]:
					matches = true
		if not matches:
			return false
	return true


static func _valid_rule(rule: Variant) -> bool:
	if not rule is Dictionary or rule.get("when") not in PHASES or rule.get("unit") not in UNITS \
			or not rule.get("id", "") is String or rule.get("id", "").is_empty() \
			or not _number(rule.get("icd", 0), 0) or not _count(rule.get("reentry", 0), 0):
		return false
	if rule.has("delivery") and not _valid_delivery(rule.delivery, true) \
			or rule.has("children") and (not _count(rule.children, 1) or not rule.has("delivery")):
		return false
	if not _number(rule.get("chance", 100), 0) or rule.get("chance", 100) > 100:
		return false
	var operation: Variant = rule.get("do", [])
	if not operation is Array or (operation.is_empty() and not rule.has("delivery")):
		return false
	for op: Variant in operation:
		if not op is Dictionary:
			return false
		for key: String in ["seconds", "duration", "interval", "period"]:
			if op.has(key) and (op[key] is int or op[key] is float) and not _number(op[key], 0, key in ["interval", "period"]):
				return false
	var engine: Dictionary = rule.duplicate(true)
	engine.when = "before_death" if operation.any(func(op: Variant) -> bool:
		return op is Dictionary and op.get("op") == "reincarnate") else "cast_success"
	engine["do"] = operation
	return Runner.valid_definition({"version": 1, "ability": rule.id, "levels": {"1": {}}, "effects": [engine]}, 1)


static func _valid_tag(tag: Variant) -> bool:
	if not tag is Dictionary or not tag.get("requires", []) is Array:
		return false
	for capability: Variant in tag.get("requires", []):
		if capability not in ["contact", "socket", "direction", "movement"]:
			return false
	var kind: Variant = tag.get("kind")
	if kind == "extra":
		return _valid_delivery(tag.get("delivery"), true) and tag.get("parameter") in ["range", "radius", "duration"] \
			and _number(tag.delivery.get(tag.parameter), 0, true)
	if kind == "effect":
		return _valid_rule(tag.get("rule")) and tag.get("parameter", "") is String
	if kind == "shape" and tag.get("shape") not in SHAPES:
		return false
	if kind == "selector" and tag.get("selector") not in SELECTORS:
		return false
	if kind in COUNT_TAGS:
		if kind in ["burst", "tick", "channel"] and not _number(tag.get("interval"), 0, true):
			return false
		return _count(tag.get("value"), 1)
	return kind in ["shape", "selector", "homing", "orbit", "return"] and _number(tag.get("value"), 0, true)


static func _valid_modifiers(row: Dictionary) -> bool:
	if not row.get("bonuses", []) is Array or not row.get("rules", []) is Array or not row.get("waive", []) is Array:
		return false
	for bonus: Variant in row.get("bonuses", []):
		if not bonus is Dictionary or not AXES.has(bonus.get("axis")) or bonus.get("category") not in AXES[bonus.axis] \
				or not _number(bonus.get("value"), -1) or bonus.get("stack", "add") not in ["add", "max"]:
			return false
	for rule: Variant in row.get("rules", []):
		if not _valid_rule(rule):
			return false
	return true


## Validate a whole equipment revision before reporting any player incompatibility.
func prepare(build: Dictionary, owner: int) -> Dictionary:
	if not error.is_empty():
		return _invalid(error)
	if owner <= 0 or build.get("owner") != owner or not _catalog.get("weapons", {}).has(build.get("weapon")):
		return _invalid("소유자 또는 무기 참조 오류")
	if not build.get("cards", {}) is Dictionary or not build.get("basic_tags", []) is Array \
			or not build.get("artifacts", []) is Array:
		return _invalid("장착 데이터 오류")
	var cards: Dictionary = build.get("cards", {})
	if cards.size() > int(profile.slots.skill):
		return _invalid("기술 칸 수 오류")
	var keys: Array = cards.keys()
	for slot: Variant in keys:
		if not slot is String or not slot.is_valid_int() or str(int(slot)) != slot \
				or int(slot) < 0 or int(slot) >= int(profile.slots.skill):
			return _invalid("기술 칸 참조 오류")
	keys.sort()
	var rows := {}
	for slot: String in ["basic"] + keys:
		var row := _load_slot(build, slot)
		if row.has("data_error"):
			return row
		rows[slot] = row
	var artifacts: Array = build.get("artifacts", [])
	var invalid := _artifact_error(artifacts, owner)
	if not invalid.is_empty():
		return _invalid(invalid)
	var specs := {}
	for slot: String in rows:
		var result := _compile_slot(build, owner, slot, rows[slot], artifacts)
		if not result.has("spec"):
			result.slot = slot
			return result
		specs[slot] = result.spec
	return {"specs": specs}


func compile(build: Dictionary, owner: int, slot: String) -> Dictionary:
	var result := prepare(build, owner)
	if not result.has("specs"):
		return result
	return {"spec": result.specs[slot]} if result.specs.has(slot) else _invalid("기술 칸 참조 오류")


func _load_slot(build: Dictionary, slot: String) -> Dictionary:
	var weapon: Dictionary = _catalog.weapons[build.weapon]
	var installed: Variant = {"tags": build.get("basic_tags", [])} if slot == "basic" else build.get("cards", {}).get(slot)
	if not installed is Dictionary:
		return _invalid("기술 칸 참조 오류")
	var basic := slot == "basic"
	var id: String = "basic" if basic else str(installed.get("card", ""))
	if not basic and not _catalog.get("cards", {}).has(id):
		return _invalid("카드 참조 오류: " + id)
	var base: Dictionary = weapon.basic.duplicate(true) if basic else _catalog.cards[id].duplicate(true)
	var evolution: String = str(installed.get("evolution", ""))
	if not evolution.is_empty():
		var row: Dictionary = _catalog.get("evolutions", {}).get(evolution, {})
		if row.get("card") != id or basic:
			return _invalid("진화 참조 오류: " + evolution)
		base = _evolve(base, row.result)
	if not basic:
		base.mv_scale = float(installed.get("mv_scale", 1.0))
	if not installed.get("tags", []) is Array or installed.get("tags", []).size() != int(base.slots):
		return _invalid("태그 칸 수 오류: " + slot)
	var tags := {}
	for tag: Variant in installed.get("tags", []):
		if tag == null:
			continue
		if not _valid_ranked(tag) or tags.has(tag.id):
			return _invalid("태그 참조·랭크·중복 오류: " + slot)
		tags[tag.id] = {"rank": int(tag.rank), "granted": false}
	return {"base": base, "card": id, "evolution": evolution, "tags": tags}


func _artifact_error(artifacts: Array, owner: int) -> String:
	if artifacts.size() > int(profile.slots.artifact):
		return "아티팩트 칸 수 오류"
	var instances := {}
	for artifact: Variant in artifacts:
		if artifact == null:
			continue
		if not artifact is Dictionary or artifact.get("owner") != owner or not artifact.get("instance", "") is String \
				or artifact.get("instance", "").is_empty() or instances.has(artifact.instance) or not _valid_modifiers(artifact) \
				or not artifact.get("tags", []) is Array or not _valid_contracts(artifact):
			return "아티팩트 소유자·인스턴스·효과 오류"
		instances[artifact.instance] = true
		for tag: Variant in artifact.get("tags", []):
			if not _valid_ranked(tag) or tag.get("action") not in ACTIONS:
				return "아티팩트 태그 참조 오류"
	return ""


func _compile_slot(build: Dictionary, owner: int, slot: String, loaded: Dictionary, artifacts: Array) -> Dictionary:
	var weapon: Dictionary = _catalog.weapons[build.weapon]
	var base: Dictionary = loaded.base
	var tags: Dictionary = loaded.tags
	var action: Dictionary = weapon.actions.get(base.action, _catalog.get("fallback", {}).get(base.action, {})).duplicate(true)
	var primary: Dictionary = base.delivery.duplicate(true)
	if base.has("feedback"):
		primary.knockback = base.feedback
	if base.get("repeat_target", false):
		primary.repeat_target = true
	if action.is_empty() or not _can_deliver(action, base.action, primary, weapon.get("waive", [])):
		if primary.kind == "contact":
			return _reject("행동 요건", "이 무기로는 벨 수 없습니다. %s에는 한손검을 장착하세요." % _card_label(loaded.card, false),
				"This weapon cannot slash. Equip a sword to use %s." % _card_label(loaded.card, true))
		return _reject("행동 요건", "이 무기로는 %s를 쓸 수 없습니다. 다른 무기에 끼워 보세요." % _card_label(loaded.card, false),
			"This weapon cannot use %s. Try equipping it with another weapon." % _card_label(loaded.card, true))
	var rules: Array = []
	_append_rules(rules, base.get("rules", []), "card/" + slot + "/" + loaded.card)
	_append_rules(rules, weapon.get("rules", []), "weapon/" + str(build.weapon))
	var bonuses: Array = weapon.get("bonuses", []).duplicate(true)
	var special: Array = base.get("special", []).duplicate(true)
	var marks: Dictionary = base.get("marks", {}).duplicate(true)
	for artifact: Variant in artifacts:
		if artifact == null:
			continue
		for tag: Dictionary in artifact.get("tags", []):
			if tag.action == base.action and artifact.get("requires_weapon", weapon.get("family", build.weapon)) == weapon.get("family", build.weapon):
				var current: Dictionary = tags.get(tag.id, {})
				if int(tag.rank) > int(current.get("rank", 0)):
					tags[tag.id] = {"rank": int(tag.rank), "granted": current.get("granted", true)}
		_append_rules(rules, artifact.get("rules", []), "artifact/" + artifact.instance)
		bonuses.append_array(artifact.get("bonuses", []).duplicate(true))
		var artifact_prefix := "artifact/" + str(artifact.instance) + "/"
		for mark: String in artifact.get("marks", {}):
			marks[artifact_prefix + mark] = artifact.marks[mark].duplicate(true)
		for contract: Dictionary in artifact.get("special", []):
			special.append(contract.merged({"rule": artifact_prefix + contract.rule}, true))
	var deliveries := [primary]
	var impact := []
	var homing := false
	for tag_id: String in tags:
		var def: Dictionary = _catalog.tags[tag_id]
		if def.kind == "homing" and _requirements_met(action, def.get("requires", []), weapon.get("waive", [])):
			homing = true
			break
	for stage: Array in STAGES:
		for tag_id: String in tags:
			var def: Dictionary = _catalog.tags[tag_id]
			var kind: String = def.kind
			if kind not in stage:
				continue
			var rank: int = tags[tag_id].rank
			if tag_id == "wave" and base.has("extra"):
				def = def.merged({"delivery": base.extra}, true)
			if tag_id == "wide" and loaded.evolution == "storm_circle" \
					or tag_id in ["bounce", "detonate", "marked"] and loaded.evolution == "thunder_chain":
				continue
			var result := _compile_tag(deliveries, impact, rules, tag_id, def, rank, action, base.action, weapon.get("waive", []), homing)
			if not result.is_empty() and not tags[tag_id].granted:
				return result
	for mark: Dictionary in marks.values():
		mark.owner_id = owner
	var resources: Dictionary = base.get("resources", {}).duplicate(true)
	var mana := float(resources.get("mana", base.get("cost", 0)))
	var charges := int(resources.get("charges", base.get("charges", 0)))
	var cooldown := float(base.get("cooldown", 0))
	resources.merge({"mana": mana, "charges": charges, "cooldown": cooldown}, true)
	return {"spec": {"owner": owner, "slot": slot, "card": loaded.card, "evolution": loaded.evolution, "kind": base.action,
		"action": action, "deliveries": deliveries, "impact": impact, "rules": _stack_rules(rules), "bonuses": bonuses,
		"mv": float(profile.mv.get(base.get("mv_ref", ""), {}).get("value", base.get("mv", 0))) * float(base.get("mv_scale", 1.0)),
		"cost": mana, "cooldown": cooldown, "charges": charges,
		"resources": resources, "channel": base.get("channel", {}).duplicate(true),
		"marks": marks, "special": special, "counter_flash": base.get("counter_flash", false)}}


func _valid_ranked(row: Variant) -> bool:
	return row is Dictionary and _catalog.get("tags", {}).has(row.get("id")) and _count(row.get("rank"), 1) \
		and row.rank <= int(profile.rank.max)


static func _can_deliver(action: Dictionary, kind: String, delivery: Dictionary, waived: Array) -> bool:
	var definition: Dictionary = DELIVERY[delivery.kind]
	if definition.has("actions") and kind not in definition.actions:
		return false
	return _requirements_met(action, definition.get("requires", []), waived)


static func _requirements_met(action: Dictionary, requires: Array, waived: Array) -> bool:
	for need: String in requires:
		if need not in action.get("capabilities", []) and need not in waived:
			return false
	return true


func _compile_tag(deliveries: Array, impact: Array, rules: Array, id: String, def: Dictionary,
		rank: int, action: Dictionary, action_kind: String, waived: Array, homing: bool) -> Dictionary:
	for need: String in def.get("requires", []):
		if _requirements_met(action, [need], waived):
			continue
		match need:
			"contact": return _tag_rejection("행동 요건", id, "횡베기처럼 직접 베는 공격", "slashing attacks such as Crosscut")
			"socket": return _tag_rejection("행동 요건", id, "빛살 연사처럼 탄을 쏘는 공격", "attacks that fire shots, such as Volley")
			"movement": return _tag_rejection("행동 요건", id, "돌진처럼 몸이 움직이는 기술", "skills that move you, such as Rush")
			_: return _tag_rejection("행동 요건", id, "검기나 횡베기처럼 방향을 겨누는 공격", "aimed attacks such as Blade Wave or Crosscut")
	var kind: String = def.kind
	var scale := 1.0 + (rank - 1) * float(profile.rank.scalar_step)
	var value: float = float(def.get("value", 0)) * scale
	if kind in COUNT_TAGS:
		value = int(def.value) + (rank - 1) * int(profile.rank.count_step)
	if kind == "extra":
		var added: Dictionary = def.delivery.duplicate(true)
		if not _can_deliver(action, action_kind, added, waived):
			match added.kind:
				"contact": return _tag_rejection("행동 요건", id, "횡베기처럼 직접 베는 공격", "slashing attacks such as Crosscut")
				"projectile": return _tag_rejection("행동 요건", id, "빛살 연사처럼 탄을 쏘는 공격", "attacks that fire shots, such as Volley")
				"field": return _tag_rejection("행동 요건", id, "가시 덫이나 별비처럼 제자리에서 범위를 공격하는 기술",
					"stationary area skills such as Bramble Snare or Star Rain")
				_: return _tag_rejection("행동 요건", id, "검기처럼 방향을 겨누는 공격", "aimed attacks such as Blade Wave")
		added[def.parameter] *= scale
		added.mv_scale = def.get("mv_scale", 1.0)
		if added.kind == "projectile" and def.parameter == "range":
			added.speed *= scale
		if DELIVERY[added.kind].get("anchor") == "impact":
			impact.append(added)
		else:
			deliveries.append(added)
		return {}
	if kind == "effect":
		var rule: Dictionary = def.rule.duplicate(true)
		var parameter: String = def.get("parameter", "")
		if not parameter.is_empty():
			for op: Dictionary in rule.get("do", []):
				if _number(op.get(parameter), 0):
					op[parameter] = int(op[parameter]) + rank - 1 if parameter == "stacks" else op[parameter] * scale
		_append_rules(rules, [rule], "tag/" + id)
		return {}
	if kind == "channel" and action_kind != "channel":
		return _tag_rejection("기술적 배타", id, "별비처럼 누르고 있는 동안 이어지는 기술", "skills you hold down, such as Star Rain")
	var candidates: Array = deliveries + impact
	if kind in TRAVEL_TAGS or kind == "burst" and def.get("additive", false):
		var projectile_only := kind == "split" and bool(def.get("fork_spread", false))
		candidates = candidates.filter(func(row: Dictionary) -> bool:
			var travel: bool = DELIVERY[row.kind].get("travel", false) and (not projectile_only or row.kind == "projectile")
			return travel or kind == "bounce" and row.kind == "target" or kind == "burst" and row.get("repeat_target", false))
	elif kind in ["target_count", "selector"]:
		candidates = candidates.filter(func(row: Dictionary) -> bool: return row.kind == "target" or row.has("homing") or homing and DELIVERY[row.kind].get("travel", false))
	if candidates.is_empty():
		match kind:
			"split":
				if def.get("fork_spread", false):
					return _tag_rejection("선행", id, "빛살 연사처럼 탄을 쏘는 공격", "attacks that fire shots, such as Volley")
			"bounce":
				return _tag_rejection("선행", id, "검기처럼 날아가거나 벼락처럼 한 적을 겨누는 공격",
					"travelling attacks like Blade Wave or aimed strikes like Spark")
			"selector", "target_count":
				return _tag_rejection("선행", id, "벼락처럼 한 적을 겨누거나 적을 따라가는 공격",
					"aimed strikes like Spark or attacks that home in on enemies")
			"burst":
				return _tag_rejection("선행", id, "빛살 연사처럼 탄을 쏘거나 사냥 표식처럼 한 적을 거듭 노리는 공격",
					"attacks that travel like Volley or can repeatedly strike one target like Hunter’s Mark")
		return _tag_rejection("선행", id, "검기처럼 날아가는 공격", "travelling attacks such as Blade Wave")
	for row: Dictionary in candidates:
		if kind == "shape" and row.get("shape", "") not in ["", "fixed"]:
			return _reject("기술적 배타", "%s 태그를 끼우려면 이 공격에 붙은 모양 태그를 먼저 빼세요." % _tag_name(id, false),
				"Remove the attack’s shape tag before equipping %s." % _tag_name(id, true))
		if kind == "selector" and row.has("selector"):
			return _reject("기술적 배타", "%s 태그를 끼우려면 이 공격에 붙은 대상 선택 태그를 먼저 빼세요." % _tag_name(id, false),
				"Remove the attack’s targeting tag before equipping %s." % _tag_name(id, true))
	for row: Dictionary in candidates:
		match kind:
			"shape":
				row.shape = def.shape
				row.radius = value
			"split":
				row.split = int(value)
				row.fork_spread = def.get("fork_spread", false)
			"selector":
				row.selector = def.selector
				row.select_range = value
			"burst", "tick", "channel":
				row[kind] = int(row.get(kind, 1)) + int(value) if kind == "burst" and def.get("additive", false) else int(value)
				row[kind + "_interval"] = float(def.interval)
			_:
				row[kind] = int(value) if kind in COUNT_TAGS else value
	return {}


static func _card_label(id: String, english: bool) -> String:
	var card: Dictionary = SPECIAL_CARDS.data.get(id, {})
	return card.get("name_en" if english else "name_ko", Slice.label(id, english))


static func _tag_name(id: String, english: bool) -> String:
	var names := {"cone": ["원뿔", "Cone"], "ring": ["고리", "Ring"], "homing": ["유도", "Homing"],
		"orbit": ["궤도", "Orbit"], "channel": ["유지", "Channel"], "projectile": ["발사", "Projectile"]}
	return names[id][int(english)] if names.has(id) else Slice.label(id, english)


static func _tag_rejection(reason: String, id: String, ko: String, en: String) -> Dictionary:
	return _reject(reason, "%s 태그는 %s에만 붙습니다." % [_tag_name(id, false), ko],
		"The %s tag only fits %s." % [_tag_name(id, true), en])


static func _append_rules(rules: Array, source: Array, instance: String) -> void:
	for definition: Dictionary in source:
		var rule := definition.duplicate(true)
		rule.instance = instance + "/" + rule.id
		rules.append(rule)


static func _stack_rules(rules: Array) -> Array:
	rules.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("priority", 0)) > int(b.get("priority", 0)) if a.get("priority", 0) != b.get("priority", 0) else a.instance < b.instance)
	var groups := {}
	var result := []
	for rule: Dictionary in rules:
		var group: String = rule.get("group", "")
		if not group.is_empty() and rule.get("stack", "separate") == "max":
			if groups.has(group):
				continue
			groups[group] = true
		result.append(rule)
	return result


static func _invalid(message: String) -> Dictionary:
	return {"data_error": message}


static func _reject(reason: String, message: String, message_en: String) -> Dictionary:
	return {"rejection": reason, "message": message, "message_en": message_en}

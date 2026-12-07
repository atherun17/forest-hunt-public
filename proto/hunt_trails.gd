extends Node3D

signal discovered(index: int, count: int)

const WorldLabels := preload("res://world_labels.gd")
const FieldMap := preload("res://field_map.gd")
const Waves := preload("res://waves.gd")
const SANS := preload("res://art/sans.ttf")

class Site extends RefCounted:
	var uv: Vector2
	var kind: String
	var living := 0
	var marker: Label3D
	var found := false

const TARGET_TERRAIN := {
	"mirage": {"nest": Vector2(88, 59), "sites": [Vector2(-30, -96), Vector2(36, -92), Vector2(91, -37), Vector2(105, 25), Vector2(38, 93)]},
	"ark_04": {"nest": Vector2(146, 113), "sites": [Vector2(176, 39), Vector2(17, 179), Vector2(-53, 156), Vector2(91, -155), Vector2(165, -72)]}
}

var start_wins := 0
var nest := FieldMap.PREY_NEST
var trail_positions: Array = FieldMap.TRAIL_SITES
var sites: Array[Site] = []
var followed := 0
var opened := 0
var nest_revealed := not bool(Waves.rules.trails.reveal_nest_on_all_followed)


func set_target(id: String) -> void:
	var terrain: Dictionary = TARGET_TERRAIN.get(id, {})
	nest = terrain.get("nest", FieldMap.PREY_NEST)
	trail_positions = terrain.get("sites", FieldMap.TRAIL_SITES)


func checkpoint_state() -> Dictionary:
	var positions: Array = []
	for site in sites:
		positions.append({"uv": site.uv, "kind": site.kind, "living": site.living})
	return {"sites": positions, "followed": followed, "opened": opened, "nest_revealed": nest_revealed, "start_wins": start_wins}


func restore_checkpoint(state: Dictionary, words) -> void:
	start_wins = state.get("start_wins", 0)
	followed = state.followed
	opened = state.opened
	nest_revealed = state.nest_revealed
	for saved: Dictionary in state.sites:
		var site := Site.new()
		site.uv = saved.uv
		site.kind = saved.kind
		site.living = saved.living
		sites.append(site)
	if opened > followed:
		var site := active_site()
		site.marker = _add_marker(site, words)


func step(game) -> void:
	if opened > followed and near_site(followed, game.hero.position) and not game.hero_downed():
		_discover(followed)
	if opened != followed or game.hero_downed() or raids_remaining(game.waves.wins) > 0:
		return
	prepare_sites(game.rng.seed ^ start_wins)
	if opened >= sites.size():
		return
	var site := sites[opened]
	site.marker = _add_marker(site, game.words)
	game.enemies.spawn_trail_pack(game, opened, site.uv, site.living)
	opened += 1


func prepare_sites(seed_value: int) -> void:
	if sites.is_empty():
		_plan(seed_value, Waves.rules.trails)


func _plan(seed_value: int, rules: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ 0x74726169
	var positions := trail_positions.duplicate()
	var kinds: Array = rules.kinds
	var first_kind := rng.randi_range(0, kinds.size() - 1)
	for index in _planned_count(rules):
		var site := Site.new()
		site.uv = positions.pop_at(rng.randi_range(0, positions.size() - 1))
		site.kind = kinds[(first_kind + index) % kinds.size()]
		site.living = rng.randi_range(int(rules.pack_size_min), int(rules.pack_size_max))
		sites.append(site)



func _planned_count(rules: Dictionary) -> int:
	return clampi(int(rules.count_default), int(rules.count_min), int(rules.count_max))


func site_count() -> int:
	return _planned_count(Waves.rules.trails) if sites.is_empty() else sites.size()


func active_site() -> Site:
	return sites[followed] if opened > followed else null


static func required_wins(index: int) -> int:
	return int(Waves.rules.trails.first_raid_wins) + index * int(Waves.rules.trails.next_raid_wins)


func raids_remaining(total_wins: int) -> int:
	return maxi(0, required_wins(opened) - (total_wins - start_wins))


func _add_marker(site: Site, words) -> Label3D:
	var marker := Label3D.new()
	WorldLabels.track(marker)
	marker.font = SANS
	marker.text = words.get_text("ui.trails.kinds." + site.kind)
	marker.font_size = 36
	marker.outline_size = 9
	marker.pixel_size = 0.007
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.modulate = Color("#ffe29d")
	marker.outline_modulate = Color("#203a35")
	add_child(marker)
	marker.position = FieldMap.world(site.uv) + Vector3.UP * 1.0
	return marker


func kill_member(game, index: int) -> void:
	var site := sites[index]
	site.living -= 1
	if site.living > 0:
		return
	if near_site(index, game.hero.position) and not game.hero_downed():
		_discover(index)
	followed += 1
	site.marker.hide()
	if followed == sites.size() and not nest_revealed:
		nest_revealed = true
		game.toast("ui.trails.nest_found", 3.5, {"target": game.words.hunt_name(game.expedition_target)})


func _discover(index: int) -> void:
	var site := sites[index]
	if not site.found:
		site.found = true
		discovered.emit(index, sites.size())


func near_site(index: int, point: Vector3) -> bool:
	var reach := float(Waves.rules.trails.reach_radius_m)
	return FieldMap.local(point).distance_squared_to(sites[index].uv) <= reach * reach


func near_nest(point: Vector3) -> bool:
	return FieldMap.local(point).distance_squared_to(nest) <= FieldMap.LAIR_RADIUS * FieldMap.LAIR_RADIUS

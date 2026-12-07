extends SceneTree

const Arena := preload("res://game.gd")
const FieldMap := preload("res://field_map.gd")
const Radar := preload("res://minimap.gd")
const WaveHud := preload("res://wave_hud.gd")
const Words := preload("res://village_text.gd")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")
var checks := 0
var failed := 0


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		push_error(description)


func run() -> void:
	var scratch := Scratch.create("r10-radar")
	Arena.launch_next_run = true
	var game := Arena.new()
	game.audio.playback_enabled = false
	game.profile = Profile.new(scratch + "save.json", true)
	game.profile.set_regions_for_testing(3)
	root.add_child(game)
	game.set_physics_process(false)
	await process_frame
	await process_frame
	var radar: Radar
	for child in game.hud.get_children():
		if child is Radar:
			radar = child
	var inner := Rect2(Vector2.ZERO, radar.aperture.size)
	check(radar.aperture.clip_contents and radar.ink.get_parent() == radar.aperture, "Radar symbols and partial region rings are clipped by the map frame")
	check(radar.map_rect().grow(-Radar.PAD).is_equal_approx(radar.aperture.get_rect()), "Radar crop matches the existing mobile HUD slot")
	game.hero.position = FieldMap.world(Vector2(180, 0))
	var hero_uv := FieldMap.local(game.hero.position)
	var centre := inner.get_center()
	check(Radar.project_point(hero_uv, hero_uv, inner).is_equal_approx(centre), "Hero stays centred at 180 m east")
	check(Radar.project_point(hero_uv + Vector2(60, 60), hero_uv, inner).is_equal_approx(inner.end), "120 by 120 m view spans the full aperture")
	check(not inner.has_point(Radar.project_point(Vector2(110, 0), hero_uv, inner)), "Remote enemies and camps project beyond the frame")
	var home := Radar.nexus_marker(hero_uv, inner)
	check(home.is_equal_approx(Vector2(inner.position.x + Radar.NEXUS_INSET, centre.y)), "At 180 m east the Nexus marker is at the left edge")
	check(Radar.nexus_marker(Vector2(-64, 0), inner).is_equal_approx(Vector2(inner.end.x - Radar.NEXUS_INSET, centre.y)), "Western edge points home to the right")
	var diagonal := Vector2(-140, 100)
	var home_vector := Radar.project_point(FieldMap.CAMP, diagonal, inner) - centre
	var marker_vector := Radar.nexus_marker(diagonal, inner) - centre
	check(absf(home_vector.normalized().cross(marker_vector.normalized())) < 0.0001, "Edge projection preserves diagonal bearing")
	check(Radar.nexus_marker(Vector2(18, 5), inner).is_equal_approx(Radar.project_point(FieldMap.CAMP, Vector2(18, 5), inner)), "Nearby Nexus shows its actual position")
	var colors := {}
	for tier in range(1, 6):
		colors[WaveHud.tier_color(tier)] = true
	check(colors.size() == 5, "Five distinct hunting badge and radar colours")
	for lang in ["ko", "en"]:
		game.hud.words = Words.new(lang)
		game.hud.run_time = 8.0
		game.hud.update_region(Vector2.ZERO)
		check(game.hud.region_label() == game.hud.words.get_text("ui.camp.sanctuary"), "Sanctuary name in " + lang)
		game.hero.position = FieldMap.world(Vector2(30, 1))
		game.hud._process(0.016)
		check(game.hud.region_id == 1, "HUD follows gameplay hero into the near forest")
		game.hero.position = FieldMap.world(Vector2(100, 1))
		game.hud._process(0.016)
		var expected: String = game.hud.words.get_text("ui.regions.entry", {"name": game.hud.words.get_text("port.stages.reedwood.name"), "risk": "4"})
		check(game.hud.region_label() == expected, "Show tier 4 on crossing into dense forest in " + lang)
		var deadline: float = game.hud.region_entry_until
		game.hud.run_time += 3.0
		game.hud._process(0.016)
		check(game.hud.region_entry_until == deadline and game.hud.region_label() == game.hud.words.get_text("port.stages.reedwood.name"), "Remaining in the same forest keeps the name and ends the announcement")
		game.hero.position = FieldMap.world(Vector2(195, 0))
		game.hud._process(0.016)
		check(game.hud.region_id == 3 and "5" in game.hud.region_label(), "Entering the deep forest announces danger 5")
	game.free()
	Scratch.clear(scratch)
	print("r10_radar checks=%d failures=%d" % [checks, failed])
	quit(1 if failed else 0)

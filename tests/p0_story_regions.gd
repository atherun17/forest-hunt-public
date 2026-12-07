extends SceneTree

const Game := preload("res://game.gd")
const Map := preload("res://field_map.gd")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func expedition(path: String) -> Game:
	paused = false
	Game.launch_next_run = true
	var g := Game.new()
	g.profile = Profile.new(path, true)
	g.audio.playback_enabled = false
	root.add_child(g)
	g.set_physics_process(false)
	return g

func frontier(g: Game, region: int) -> void:
	if region == 1:
		var low := Map.MEADOW.position
		var high := Map.MEADOW.end
		check(g.regions.allows(low) and g.regions.allows(high), "Full meadow rectangle is open")
		for uv: Vector2 in [low - Vector2.ONE, Vector2(high.x + 1.0, low.y - 1.0), high + Vector2.ONE,
				Vector2(low.x - 1.0, high.y + 1.0)]:
			g.hero.position = Map.world(uv)
			g.limit_hero_position()
			var inset := Map.MEADOW.grow(-Map.HERO_MARGIN)
			check(Map.local(g.hero.position).is_equal_approx(uv.clamp(inset.position, inset.end)),
				"Meadow corners stop on the corresponding sides of the rectangle")
	else:
		for i in 8:
			var outward := Vector2.from_angle(TAU * i / 8.0)
			var requested := Map.world(outward * 145.0)
			g.hero.position = requested
			g.limit_hero_position()
			var physical := Map.local(Map.clamp_world(requested, Map.HERO_MARGIN))
			check(Map.local(g.hero.position).is_equal_approx(physical.limit_length(120.0 - Map.HERO_MARGIN)),
				"Reedwood keeps its legacy radius and respects the shifted western edge")
	var edge := Map.MEADOW.end.x if region == 1 else 120.0
	g.hero.position = Map.world(Vector2(edge - 0.8, 0.0))
	Input.action_press("east")
	g.blade.dash_buffer = true
	for tick in 45:
		g.move_hero(1.0 / 60.0)
	Input.action_release("east")
	check(absf(Map.local(g.hero.position).x - (edge - Map.HERO_MARGIN)) < .01, "Dash and walking both stop at mist")
	var foe = g.enemies.spawn_timed_wave_foe(g, "horn_boar", Map.RAID_GATE_ID)
	check(Map.contains(Map.RAID_ENTRY, Map.local(foe.position)), "Real wave spawn comes from the fixed northeast entrance")
	check(g.forest.get_node("FrontierMist").visible and g.forest.get_node("FrontierVines").visible,
		"Visible fog and vines surround the opened area")


func run() -> void:
	var scratch := Scratch.create("p0-regions")
	var path := scratch + "village.json"
	var g := expedition(path)
	check(g.profile.stage_available("meadow") and not g.profile.stage_available("reedwood") and not g.profile.stage_available("citadel"), "Fresh save offers only the meadow")
	frontier(g, 1)
	for uv in [Map.CREEP_SPOTS[7], Map.CREEP_SPOTS[-1], Map.CHIEF_DENS[-1], Map.CHIEF_DENS[0]]:
		g.hero.position = Map.world(uv)
		for tick in 4:
			g.enemies.step(.5, g)
		check(not g.pack.any(func(f): return f.get("wild") == true or (f.get("creep") != null and f.creep >= 6)), "Closed regions cannot activate camps, dens or hunters at %s" % uv)
	check(not g.profile.accept_hunt("mirage"), "Locked Reedwood expeditions cannot be accepted as hunts")
	g.camp.spend_health(1.0)
	check(not Profile.new(path, true).stage_available("reedwood"), "Ordinary loss grants no story progress")
	g.restart()
	var forest := g.forest
	var mist := forest.get_node("FrontierMist")
	g.bosses.trigger_final_boss(g)
	g.damage_enemy(g.bosses.active.back(), 10000000, Vector3.ZERO)
	check(g.mode == Game.Mode.PLAYING and g.hunted.borg == 1 and g.profile.stage_available("reedwood"), "Borg opens Reedwood immediately during a live run")
	check(g.regions.count == 2 and Profile.new(path, true).stage_available("reedwood"), "The field and reloaded profile share the earned unlock")
	check(g.forest == forest and g.forest.get_node("FrontierMist") == mist, "Opening the frontier retains ground and fog nodes")
	frontier(g, 2)
	check(g.enemies.creep_opened[6] and not g.enemies.creep_opened[Map.CREEP_SPOTS.size() - 1], "Only meadow and reedwood sites are available")
	g.record_event("den_chief", "reedwood")
	check(not Profile.new(path, true).stage_available("citadel"), "Old den chief event does not open Citadel")
	g.elapsed = 720.0
	g._update_day_clock()
	check(g.expedition_target == "mirage", "Tomorrow targets the newest region when there is no accepted quest")
	var before: Dictionary = g.profile.data.duplicate(true)
	g.profile._path = scratch + "missing/save.json"
	g.bosses.trigger_final_boss(g)
	g.damage_enemy(g.bosses.active.back(), 10000000, Vector3.ZERO)
	check(g.profile.data == before and not Profile.new(path, true).stage_available("citadel"), "Failed writes leave the wallet and unlock intact")
	g.profile._path = path
	check(g._flush_rewards() and g.profile.stock("mirage_glow_scale") == 4, "Retry restores the missing hunt credit")
	check(g.regions.count == 3 and Profile.new(path, true).stage_available("citadel"), "Mirage opens Citadel live and on reload")
	var stored := g.profile.data.duplicate(true)
	check(g._flush_rewards() and g.profile.data == stored, "Retry does not pay a second time")
	g.hero.position = Map.world(Vector2(190, 190))
	g.limit_hero_position()
	check(Map.local(g.hero.position).distance_to(Vector2(190, 190)) < .01 and not mist.visible, "Final unlock preserves the full square field")
	g.camp.spend_health(1.0)
	g.restart()
	check(g.expedition_target == "ark_04" and g.regions.count == 3, "Next run starts with Citadel and Akra")
	check(g.profile.set_regions_for_testing(1) and not Profile.new(path, true).stage_available("reedwood"), "Test reset survives reload")
	check(g.profile.set_regions_for_testing(3) and Profile.new(path, true).stage_available("citadel"), "Test unlock-all survives reload")
	g.free()
	paused = false
	Scratch.clear(scratch)
	print("P0_STORY_REGIONS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

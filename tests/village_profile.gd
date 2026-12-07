extends SceneTree

const Profile := preload("res://village_profile.gd")
const Arena := preload("res://game.gd")
var errors := []
var n := 0

func verify(pass_: bool, label: String) -> void:
	n += 1
	if not pass_:
		push_error(label)
		errors.append(label)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var path := "user://village-test-%d.json" % Time.get_ticks_usec()
	var p := Profile.new(path)
	verify(p.recipes.weapons.size()==6 and p.recipes.facilities.size()==3 and p.recipes.armors.size()==3, "recipe catalog")
	verify(p.data.materials.size()==20 and p.data.gold==0,"fresh wallet")
	verify(p.quote("weapons","moonlight_slash").status=="insufficient_gold","gold block")
	verify(not p.buy("weapons","moonlight_slash"),"denied purchase no file")
	verify(not FileAccess.file_exists(path),"denied transaction writes nothing")
	verify(p.quote("pity","shattered_moon_antler").status=="locked_pity","pity lock")
	verify(p.money_grant(),"F4 grant")
	verify(p.data.gold==5000 and p.data.materials.values().all(func(x):return x==50),"exact grant")
	verify(p.store_run_rewards(110, {"slime_gel":5,"stonekin_chunk":1}, {"charging_stag":2}), "Rewards store at pickup")
	verify(p.complete_run(true, "meadow") and p.store_run_rewards(1200, {"slime_gel":5}, {"charging_stag":2}), "Run end keeps collected materials")
	verify(p.data.materials.slime_gel==60 and p.data.codex_kills.charging_stag==4, "Aggregation across runs")
	verify(p.buy("facilities","blacksmith"),"facility upgrade")
	var q:=p.quote("weapons","moonlight_slash")
	verify(q.base==90 and q.cost==86,"discount and integer price")
	verify(p.buy("weapons","moonlight_slash") and p.level_of("weapons","moonlight_slash")==1,"upgrade")
	p.store_run_rewards(0, {"slime_gel":10}, {})
	verify(p.buy("weapons","moonlight_slash"),"upgrade tier two")
	verify(p.quote("weapons","moonlight_slash").status=="insufficient_materials","materials block")
	for i in 15:
		p.money_grant()
	verify(p.buy("weapons","moonlight_slash"),"upgrade tier three")
	verify(p.quote("weapons","moonlight_slash").status=="locked_facility" and not p.buy("weapons","moonlight_slash"),"tier4 gate")
	for i in 2:
		p.buy("facilities","blacksmith")
	verify(p.quote("weapons","moonlight_slash").cost==425,"500 -> 425")
	verify(p.buy("weapons","moonlight_slash") and p.quote("weapons","moonlight_slash").status=="locked_facility","tier5 gate")
	for i in 2:
		p.buy("facilities","blacksmith")
	verify(p.buy("weapons","moonlight_slash") and p.quote("weapons","moonlight_slash").status=="max_level","max tier")
	for id in p.recipes.weapons:
		while p.level_of("weapons",id)<5:
			if not p.buy("weapons",id): verify(false,"cannot upgrade weapon "+id);break
		verify(p.level_of("weapons",id)==5,"all weapon tiers "+id)
	for kind in ["armors","facilities"]:
		for id in p.recipes[kind]:
			while p.level_of(kind,id)<p.recipes[kind][id].size():
				if not p.buy(kind,id):verify(false,"cannot upgrade "+id);break
			verify(p.quote(kind,id).status=="max_level","max recipe "+id)
	for mat in ["shattered_moon_antler","mossy_rune_carapace","wardens_vine_tail","edeline_rune_core"]:
		var old:int=p.data.materials.rare_rune_fragment
		var count:int=p.data.materials[mat]
		verify(p.buy("pity",mat) and p.data.materials[mat]==count+1 and old-p.data.materials.rare_rune_fragment==(35 if mat=="edeline_rune_core" else 20),"exchange "+mat)
	verify(p.set_tutorial_seen(),"tutorial persists")
	var reloaded:=Profile.new(path)
	verify(reloaded.has_save() and reloaded.data==p.data,"JSON load matches")
	var game=Arena.new()
	game.profile=p
	Arena.launch_next_run=true
	root.add_child(game)
	verify(game.max_hp==300 and game.hp==300 and game.revives_left==1 and game.free_rerolls==4,"departure stats")
	verify(is_equal_approx(game.stat("damage_multiplier_add"),0.30) and game.weapon_effects.dagger.awakened_extra_projectile==1,"weapon/facility combined")
	game.take_damage(10000)
	verify(game.hp==300 and game.revives_left==0,"one revive")
	game.invulnerable=0
	game.elapsed=600
	var before: int = p.data.gold
	game.earn_gold(560)
	game.reward_material("slime_gel", 7, game.hero.position)
	var finished := p.settled_expeditions()
	game.camp.take_damage(10000)
	verify(game.mode == game.Mode.FINISHED and p.data.gold == 0 and game.hud.gold_earned == 560, "Destroyed wardstone clears gold but results show earnings")
	game.restart()
	verify(game.mode == game.Mode.PLAYING and p.data.gold == 0, "Restart does not duplicate credit")
	verify(p.settled_expeditions() == finished + 1, "Restart does not count another loss")
	game.reward_material("edeline_rune_core", 1, game.hero.position)
	var held := p.stock("edeline_rune_core")
	game.finish(true)
	verify(game.mode == game.Mode.FINISHED and game.result_clear and p.stock("edeline_rune_core") == held,
		"Future sealed-chamber completion uses the results without duplicating materials")
	game.restart()
	paused = false
	game.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("VILLAGE TESTS ",n," failures ",errors.size())
	quit(0 if errors.is_empty() else 1)

extends SceneTree
## Between expeditions, spend the actual wallet in the order in progression-v1 §1.
## Launch with --profile=<file> --after=<run>. --opening-trial buys the sword after run 1 and bracelet after run 2.
## --debug-grant is for a separate recipe check.
const Profile = preload("res://village_profile.gd")
const ROUTE = [
	[1, "growth", "sword", 1], [1, "growth", "bracelet", 1],
	[2, "facilities", "blacksmith", 1], [2, "facilities", "alchemy_lab", 1],
	[3, "weapons", "starlight_dagger", 1], [3, "facilities", "rune_altar", 1],
	[4, "weapons", "starlight_dagger", 2], [4, "armors", "head", 1],
	[4, "growth", "sword", 2], [5, "facilities", "blacksmith", 2],
	[5, "facilities", "alchemy_lab", 2], [5, "weapons", "guardian_rune_orb", 1],
	[5, "weapons", "guardian_rune_orb", 2]
]
const OPENING_ROUTE = [[1, "growth", "sword", 1], [2, "growth", "bracelet", 1]]


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var arguments := {}
	for arg in OS.get_cmdline_user_args():
		var pair := arg.trim_prefix("--").split("=", true, 1)
		arguments[pair[0]] = pair[1] if pair.size() == 2 else ""
	if not arguments.has("profile") or not arguments.has("after"):
		quit(2)
		return
	var wallet = Profile.new(arguments.profile)
	if arguments.has("debug-grant"):
		var game = preload("res://game.gd").new()
		game.profile = wallet
		root.add_child(game)
		await process_frame
		var old_gold := int(wallet.data.gold)
		var old_materials: Dictionary = wallet.data.materials.duplicate(true)
		var key := InputEventKey.new()
		key.physical_keycode = KEY_F4
		key.pressed = true
		root.push_input(key, true)
		key.pressed = false
		root.push_input(key, true)
		game.queue_free()
		await process_frame
		for id: String in old_materials:
			if int(wallet.data.materials[id]) != int(old_materials[id]) + 50:
				quit(2)
				return
		if int(wallet.data.gold) != old_gold + 5000:
			quit(2)
			return
	if not wallet.has_save():
		quit(2)
		return
	var report := {"gold_before": wallet.data.gold, "purchases": [], "deferred": [], "market": {}}
	var route: Array = OPENING_ROUTE if arguments.has("opening-trial") else ROUTE
	for step: Array in route:
		var kind: String = step[1]
		var id: String = step[2]
		if step[0] > int(arguments.after) or wallet.level_of(kind, id) >= step[3]:
			continue
		if wallet.level_of(kind, id) + 1 != step[3]:
			continue
		var label := "%s:%s:%d" % [kind, id, step[3]]
		var offer: Dictionary = wallet.quote(kind, id)
		if offer.status == "insufficient_materials":
			var missing := {}
			var total_cost: int = offer.cost
			var can_buy := true
			for material: String in offer.materials:
				var gap := int(offer.materials[material]) - int(wallet.stock(material))
				if gap <= 0:
					continue
				var market: Dictionary = wallet.services.market.get(material, {})
				if int(market.get("buy", 0)) <= 0:
					can_buy = false
					break
				missing[material] = gap
				total_cost += gap * int(market.buy)
			if can_buy and total_cost <= int(wallet.data.gold):
				for material: String in missing:
					for unit in range(missing[material]):
						if not wallet.service("market_buy", material):
							quit(2)
							return
					report.market[material] = int(report.market.get(material, 0)) + int(missing[material])
				offer = wallet.quote(kind, id)
		if offer.status != "ok":
			report.deferred.append(label + "=" + str(offer.status))
			continue
		if not wallet.buy(kind, id):
			quit(2)
			return
		report.purchases.append(label)
	var check = Profile.new(arguments.profile)
	report.gold_after = check.data.gold
	if not check.has_save() or JSON.stringify(check.data) != JSON.stringify(wallet.data):
		quit(2)
		return
	print("SHOP ", JSON.stringify(report))
	quit(0)

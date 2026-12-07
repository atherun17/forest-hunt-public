extends SceneTree

# r7_cc0_assets: Act-1 rigid crowd kinds use CC0 models with a gait row, the miniboss is rigged and loops run,
# meadow props are one toon MultiMesh per type outside the hero bounds, and every model folder has a licence + credit.
const AssetSlots := preload("res://art/asset_slots.gd")
const Figures := preload("res://art/encounter_figures.gd")
const Forest := preload("res://forest.gd")
const Arena := preload("res://game.gd")
const Profile := preload("res://village_profile.gd")
const Scratch := preload("test_scratch.gd")
var checks := 0
var failures := 0
var _done := false
var _age := 0.0


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FAIL ", what)


func _initialize() -> void:
	call_deferred("run")


func _process(delta: float) -> bool:
	_age += delta
	if not _done and _age > 45.0:
		print("FAIL r7_cc0_assets timed out")
		quit(1)
		return true
	return false


# In a run the alpha is skinned in its toon shader, like the hero: no engine Skin
# left (phones drop that pass), and bosses.step advances its clips into the palette.
func check_miniboss_rig() -> void:
	var scratch := Scratch.create("r7-cc0-assets")
	Arena.launch_next_run = true
	var game := Arena.new()
	game.profile = Profile.new(scratch + "save.json")
	game.audio.playback_enabled = false
	root.add_child(game)
	game.set_physics_process(false)
	for i in 4:
		await process_frame
	game.invulnerable = 999.0
	game.elapsed = 180.0
	game.step_simulation(1.0 / 60.0)
	var mini = null
	for core in game.bosses.active:
		if core.kind == "mini":
			mini = core
	check(mini != null, "miniboss is placed in its lair before raid")
	if mini:
		check(mini.skin != null and not mini.skin.palettes.is_empty(), "miniboss is skinned in the toon shader")
		var engine := 0
		for piece: MeshInstance3D in mini.visual.find_children("*", "MeshInstance3D", true, false):
			if piece.skin:
				engine += 1
		check(engine == 0, "miniboss keeps no engine Skin (%d)" % engine)
		var looks := 0
		var flagged := 0
		for palette in mini.skin.palettes if mini.skin else []:
			for look in palette.materials:
				looks += 1
				flagged += 1 if look.get_shader_parameter(&"bone_skin") == true else 0
		check(looks > 0 and flagged == looks, "every miniboss look has bone_skin on (%d/%d)" % [flagged, looks])
		if mini.skin:
			check(mini.player.callback_mode_process == AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL, "miniboss clips are advanced by the boss step")
			check(mini.mood == &"sleep" and mini.player.current_animation == &"idle", "sleeping lair miniboss plays idle: %s/%s" % [mini.mood, mini.player.current_animation])
			game.waves.wave = 4
			game.waves.call_next()
			game.step_simulation(1.0 / 60.0)
			check(mini.mood == &"raid", "the accepted fifth raid starts the lair boss")
			var before: PackedVector4Array = mini.skin.palettes[0].rows.duplicate()
			for i in 10:
				game.step_simulation(1.0 / 60.0)
			var after: PackedVector4Array = mini.skin.palettes[0].rows
			var moved := 0.0
			for i in mini(before.size(), after.size()):
				moved = maxf(moved, (after[i] - before[i]).length())
			check(moved > 0.01, "miniboss clip reaches the bone palette (%f)" % moved)
			check(mini.player.current_animation in [&"run", &"attack"], "raiding miniboss plays run/attack: %s" % mini.player.current_animation)
	game.queue_free()
	await process_frame
	await process_frame
	Scratch.clear(scratch)


func run() -> void:
	var slots: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/asset_slots.json"))
	var rows: Dictionary = slots.get("slots", slots)
	for kind in ["charging_stag", "horn_boar", "briar_wolf"]:
		var row: Dictionary = rows.get(kind, {})
		check(row.has("cc0_path"), kind + " has cc0_path")
		check(row.has("gait"), kind + " has gait row")
		var model := AssetSlots.model(kind)
		check(model != null, kind + " resolves to a model")
		if model:
			var meshes := model.find_children("*", "MeshInstance3D", true, false)
			check(not meshes.is_empty(), kind + " has a mesh")
			for m: MeshInstance3D in meshes:
				check((m.skin != null if kind == "briar_wolf" else m.skin == null) and m.mesh.get_surface_count() > 0, kind + " uses its intended native skin or rigid crowd path")
				var tris := 0
				for s in m.mesh.get_surface_count():
					var a := m.mesh.surface_get_arrays(s)
					tris += (a[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3 if a[Mesh.ARRAY_INDEX] != null else a[Mesh.ARRAY_VERTEX].size() / 3
				check(tris <= 2000, "%s <= 2000 tris (%d)" % [kind, tris])
			model.free()
	var alpha := Figures.alpha()
	var players := alpha.find_children("*", "AnimationPlayer", true, false)
	check(not players.is_empty(), "alpha has an AnimationPlayer")
	if not players.is_empty():
		var player: AnimationPlayer = players[0]
		check(player.has_animation(&"run") and player.get_animation(&"run").loop_mode == Animation.LOOP_LINEAR, "alpha run loops")
		check(player.current_animation == &"run", "alpha plays run")
	check(not alpha.find_children("*", "Skeleton3D", true, false).is_empty(), "alpha keeps its skeleton")
	alpha.free()
	await check_miniboss_rig()
	var forest := Forest.new()
	root.add_child(forest)
	await process_frame
	check(forest.prop_nodes.size() >= 8 and forest.prop_nodes.size() <= 14, "8-14 prop types (%d)" % forest.prop_nodes.size())
	check(forest.prop_tris <= 60000, "prop tris <= 60k (%d)" % forest.prop_tris)
	var dirs := {}
	for node in forest.prop_nodes:
		var mat := node.multimesh.mesh.surface_get_material(0)
		check(node is MultiMeshInstance3D and mat is ShaderMaterial, node.name + " is a toon MultiMesh")
		var kind: String = node.get_meta("prop_kind")
		var spots: Array = node.get_meta("spots")
		check(spots.size() == node.multimesh.instance_count, node.name + " instance count")
		for i in spots.size():
			var w: Vector3 = forest.global_transform * (spots[i] as Transform3D).origin
			var inside := absf(w.x) <= 7.5 and absf(w.z) <= 6.2
			if kind != "clump" and inside:
				check(false, "%s instance %d inside hero bounds %s" % [node.name, i, w])
		dirs[node.name.trim_prefix("Prop_")] = true
	check(forest.prop_nodes.size() + 8 <= 25 + 8, "prop draw calls within budget")
	var credits := FileAccess.get_file_as_string("res://assets/third_party/CREDITS.txt")
	for folder in ["quaternius_animals", "quaternius_nature", "kaykit_hexagon"]:
		var files := DirAccess.get_files_at("res://assets/third_party/" + folder)
		var licence := false
		for f in files:
			licence = licence or f.to_lower().begins_with("licen")
		check(licence, folder + " has a licence file")
		check(credits.contains(folder + "/"), folder + " is in CREDITS.txt")
	print("r7_cc0_assets checks=%d failures=%d" % [checks, failures])
	_done = true
	quit(1 if failures else 0)

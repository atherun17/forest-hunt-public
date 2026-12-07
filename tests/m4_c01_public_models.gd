extends SceneTree

const AssetSlots := preload("res://art/asset_slots.gd")
const Game := preload("res://game.gd")
const Scratch := preload("test_scratch.gd")
const MODELS := {
	"ruins_wisp": "quaternius_fantasy_cards/fireball_flame.glb",
	"cracked_stonekin": "shyr_stan/stan_stylized.glb",
	"spore_puff": "quaternius_ultimate_monsters/mushnub.glb",
	"corrupted_rune_knight": "quaternius_knight/knight.glb",
}
const BUILDINGS := {"market": "market", "forge": "blacksmith"}
const TRIANGLES := {"ruins_wisp": 1270, "cracked_stonekin": 556, "spore_puff": 1248, "corrupted_rune_knight": 1480}
const WOLF_TRIANGLES := 1900
var failures := 0
var checks := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FAIL ", label)


# Four visual slots predate the current spawn tables. Supply QA-only stats so
# each slot can run through the production spawner and combat without editing waves.
static func stage_unused_slots(game: Game) -> void:
	var base: Dictionary = game.enemies_data.briar_wolf
	for id in MODELS:
		if game.enemies_data.has(id):
			continue
		var stats := base.duplicate()
		stats.id = id
		stats.collider_radius_m = AssetSlots.collision_radius(id, 0.55)
		stats.merge({"preferred_range_m": 2.8, "projectile_speed_mps": 6.0,
			"projectile_damage": 10.0, "attack_cooldown_sec": 2.0, "explode_radius_m": 1.8,
			"explode_telegraph_sec": 0.8, "explode_damage": 12.0,
			"slash_damage": 12.0, "slash_cooldown_sec": 2.0})
		game.enemies_data[id] = stats


func run() -> void:
	var scratch := Scratch.create("m4-c01-public-models")
	var game := Game.new()
	game.profile = Game.Profile.new(scratch.path_join("save.json"))
	game.audio.playback_enabled = false
	game.profile.data.seen_village_tutorial = true
	root.add_child(game)
	game.set_physics_process(false)
	stage_unused_slots(game)

	var slots: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(AssetSlots.TABLE_PATH))
	for id in slots:
		if not slots[id] is Dictionary:
			continue
		for original in [false, true]:
			AssetSlots.procedural_models = original
			var path := AssetSlots.model_path(id)
			var explicit := bool(slots[id].get("original_procedural" if original else "procedural", false))
			check(explicit if path.is_empty() else ResourceLoader.exists(path, "PackedScene"),
				"%s %s path exists or is explicitly procedural" % [id, "original" if original else "normal"])
	AssetSlots.procedural_models = false

	for id in BUILDINGS:
		var path := "res://assets/third_party/kaykit_hexagon/building_%s_red.glb" % BUILDINGS[id]
		check(ResourceLoader.exists(path, "PackedScene"), id + " has an imported scene")
		var building: Node3D = game.town.ground.get_node(id)
		var mounted := building.get_child(0)
		check(mounted.get_child_count() == 1 and mounted.get_child(0).scene_file_path == path, id + " uses its KayKit scene at runtime")
		for piece: MeshInstance3D in building.find_children("*", "MeshInstance3D", true, false):
			check(piece.mesh is ArrayMesh, id + " uses imported geometry")

	for id in ["inn", "guild"]:
		var landmark := game.town.ground.get_node(id).get_node("Mesh") as MeshInstance3D
		var textures: Array[String] = []
		for i in landmark.mesh.get_surface_count():
			var paint := landmark.get_active_material(i) as ShaderMaterial
			if paint and paint.get_shader_parameter("use_albedo_texture"):
				var texture := paint.get_shader_parameter("albedo_texture") as Texture2D
				textures.append(texture.resource_path.get_file())
		for name in ["masonry.webp", "roof.webp", "oak.webp"]:
			check(name in textures, "%s uses %s on its live town mesh" % [id, name])
		check(("wall.webp" in textures) == (id == "inn"), id + " has its intended wall finish")


	# SL-691: the normal gameplay slot must not regress to the plain grey CC0 wolf.
	var wolf := game.enemies._spawn(game, "briar_wolf", false, Game.FieldMap.world(Vector2(22, 14)) + Vector3.LEFT)
	var wolf_path := "res://assets/models/red_horn_hound.glb"
	check(AssetSlots.model_path("briar_wolf") == wolf_path and wolf.body.get_meta("model_source", "") == wolf_path,
		"briar_wolf resolves to the painted red-horn model in the actual spawner")
	var wolf_pieces := wolf.body.find_children("*", "MeshInstance3D", true, false)
	if wolf.body is MeshInstance3D:
		wolf_pieces.append(wolf.body)
	var wolf_triangles := 0
	var wolf_surfaces := 0
	for piece: MeshInstance3D in wolf_pieces:
		check(piece.skin != null and piece.layers != 0, "wolf uses native skeleton rather than rigid batching")
		for surface in piece.mesh.get_surface_count():
			wolf_surfaces += 1
			var arrays := piece.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else []
			wolf_triangles += (indices.size() if not indices.is_empty() else vertices.size()) / 3
			var paint := piece.get_active_material(surface) as ShaderMaterial
			check(paint != null and paint.get_shader_parameter("use_albedo_texture") == true and paint.get_shader_parameter("albedo_texture") is Texture2D and paint.next_pass is ShaderMaterial and is_equal_approx(float(paint.next_pass.get_shader_parameter("outline_px")), 0.9), "wolf keeps embedded painted texture and 0.9px ink")
	check(wolf_triangles == 1960 and wolf_triangles <= 2000 and wolf_surfaces == 1, "wolf uses one skinned draw surface within the 2000 triangle budget")
	var skeleton := wolf.body.find_child("Skeleton3D", true, false) as Skeleton3D
	check(skeleton != null and skeleton.get_bone_count() == 26, "wolf retains the 26-bone donor skeleton")
	check(wolf.art_player != null and wolf.art_player.has_animation(&"idle") and wolf.art_player.has_animation(&"walk") and wolf.art_player.has_animation(&"attack") and wolf.art_player.has_animation(&"run"), "wolf has actual imported idle, walk, run and attack clips")
	if skeleton and wolf.art_player:
		wolf.art_player.play(&"walk")
		wolf.art_player.advance(0.0)
		var before: Array[Quaternion] = []
		for bone in skeleton.get_bone_count():
			before.append(skeleton.get_bone_pose_rotation(bone))
		wolf.art_player.advance(.25)
		var movement := 0.0
		for bone in skeleton.get_bone_count():
			movement = maxf(movement, before[bone].angle_to(skeleton.get_bone_pose_rotation(bone)))
		check(movement > .01, "wolf walk changes real bone rotations")
	game.pack.erase(wolf)
	wolf.free()

	var stonekin: Node3D
	var knight: Node3D
	var at := Game.FieldMap.world(Vector2(22, 14))
	game.hero.position = at
	for id in MODELS:
		var path: String = "res://assets/third_party/" + MODELS[id]
		check(AssetSlots.model_path(id) == path and ResourceLoader.exists(path, "PackedScene"), id + " slot resolves to its GLB")
		var foe := game.enemies._spawn(game, id, false, at + Vector3.RIGHT)
		check(foe.body.get_meta("model_source", "") == path, id + " loads in the actual spawner")
		var count := 0
		for piece: MeshInstance3D in foe.body.find_children("*", "MeshInstance3D", true, false):
			if id == "ruins_wisp" and piece.name == &"WispGlow":
				check(piece.mesh is QuadMesh, "Wisp glow uses a single billboard quad")
				var flame := foe.body.find_child("Fireball_flame_only", true, false) as MeshInstance3D
				var center := flame.transform * flame.get_aabb().get_center()
				check(center.is_equal_approx(piece.position) and is_zero_approx(center.x) and is_zero_approx(center.z),
					"Wisp glow and flame are centered over the actor")
			else:
				check(piece.mesh is ArrayMesh, id + " uses imported geometry")
			for surface in piece.mesh.get_surface_count():
				var arrays := piece.mesh.surface_get_arrays(surface)
				var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else []
				var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				count += (indices.size() if not indices.is_empty() else vertices.size()) / 3
		check(count == TRIANGLES[id] and count <= WOLF_TRIANGLES, "%s has %d triangles within the wolf budget" % [id, count])
		check(foe.health_bar_height >= 1.0 and foe.health_bar_height <= 1.65, "%s fits the ordinary enemy scale (%.2f including bar offset)" % [id, foe.health_bar_height])
		if id == "cracked_stonekin":
			stonekin = foe
		elif id == "corrupted_rune_knight":
			knight = foe
		else:
			game.pack.erase(foe)
			foe.free()

	var grip := knight.body.find_child("SwordGrip", true, false) as BoneAttachment3D
	check(grip != null and grip.bone_name == &"Palm.R" and grip.get_child(0).scene_file_path.ends_with("/sword.glb"), "Rune Knight mounts the licensed sword at Palm.R")
	check(knight.body.find_child("Helmet1", true, false) == null, "Rune Knight uses the body and sword budget")
	game.pack.erase(knight)
	knight.free()
	game.enemies.step(1.0 / 60.0, game)
	check(stonekin.mood == game.enemies.Mood.WARN and stonekin.lane.visible, "Stonekin starts its ordinary warning")
	check(stonekin.art_player.current_animation == &"Armature|Armature|Earthquake", "Warning starts the imported Earthquake clip")
	var ticks := 0
	while stonekin.mood == game.enemies.Mood.WARN and ticks < 120:
		game.enemies.step(1.0 / 60.0, game)
		ticks += 1
	check(stonekin.mood == game.enemies.Mood.ACTIVE and stonekin.lane.visible and
		absf(stonekin.art_player.current_animation_position - stonekin.art_contact) < .08,
		"Earthquake reaches contact when the melee warning becomes active")
	game.free()
	await process_frame
	Scratch.clear(scratch)
	print("m4_c01_public_models checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

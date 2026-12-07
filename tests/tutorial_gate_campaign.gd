extends SceneTree

const Entry := preload("res://prologue/entry.gd")
const Cradle := preload("res://prologue/escape.gd")
const Profile := preload("res://village_profile.gd")
const Pilot := preload("res://../tests/prologue/input_pilot.gd")

func _initialize() -> void:
 run.call_deferred()

func run() -> void:
 var entry := Entry.new()
 root.add_child(entry)
 current_scene = entry
 var title := entry.get_node_or_null("TitleScreen")
 if title: title.queue_free()
 var profile := Profile.new("user://gate_campaign_test.json")
 entry.profile = profile
 set_meta(Entry.Slots.ACTIVE_PATH, "user://gate_campaign_test.json")
 var c := Cradle.new()
 c.start_chapter = 8
 c.completed.connect(entry._finish_prologue)
 entry.add_child(c)
 c.set_physics_process(false)
 c.set_process(false)
 c.vfx.set_process(false)
 var pilot := Pilot.new(root)
 var seen := {"card": false, "artifact": false, "waves": [], "cast": false, "heal": false, "prev": -1.0}
 c.gate_raid.raid.wave_started.connect(func(n): seen.waves.append(n))
 c.growth.runner.actions.started.connect(func(_owner, spec, _aim, _windup, _recovery):
  if c.gate_raid.active and spec.has("card"): seen.cast = true)
 var capture := ""
 for arg in OS.get_cmdline_user_args():
  if arg.begins_with("--capture-dir="): capture = arg.trim_prefix("--capture-dir=")
 if not capture.is_empty(): DirAccess.make_dir_recursive_absolute(capture)
 var stages := []
 var samples := {"walk-1": 2.5, "walk-2": 3.5, "dark-1": 4.25, "dark-2": 4.75}
 var walk_start := Vector3.ZERO
 var lina_start := Vector3.ZERO
 var walked := false
 var lina_walked := false
 var locked := true
 var stayed_in_prologue := true
 var black_at := 0
 var black_ms := -1
 var movie := not Engine.get_write_movie_path().is_empty()
 var ticks := 0
 while is_instance_valid(c) and c.mode != "done" and ticks < 60 * 240:
  if c.chapter == 8 and c.growth.card_index >= 0: seen.card = true
  if c.gate_raid.active:
   seen.artifact = c.tutorial_artifact.get("instance") == "moss_charm"
   if seen.prev >= 0.0 and c.hp > seen.prev: seen.heal = true
   seen.prev = c.hp
  var age: float = c.gate_raid.transition_age
  if age >= 0.0:
   stayed_in_prologue = stayed_in_prologue and current_scene == entry and entry.get_node_or_null("TitleScreen") == null
   locked = locked and not c.presentation.walking
   if stages.is_empty(): stages.append("clear")
   if age >= 2.0 and not stages.has("walk"):
    stages.append("walk")
    walk_start = c.hero.position
    lina_start = c.stage.lina.position
   if age >= 4.0 and not stages.has("fade"):
    stages.append("fade")
    walked = c.hero.position.distance_to(walk_start) > .5
    lina_walked = c.stage.lina.position.distance_to(lina_start) > .3
   for shot in samples.keys():
    if age >= samples[shot] and not capture.is_empty():
     await process_frame
     await RenderingServer.frame_post_draw
     root.get_texture().get_image().save_jpg(capture.path_join(shot + ".jpg"), .9)
     samples.erase(shot)
  pilot.step(c)
  c.vfx._process(1.0 / 60.0)
  c._process(1.0 / 60.0)
  c._physics_process(1.0 / 60.0)
  if c.mode == "done": black_at = Time.get_ticks_msec()
  ticks += 1
  if (movie and c.gate_raid.active and ticks % 2 == 0) or ((not movie or not c.gate_raid.active) and ticks % 120 == 0): await process_frame
 pilot.drive(Vector2.ZERO)
 var done := is_instance_valid(c) and c.mode == "done"
 await process_frame
 var main: bool = current_scene != null and current_scene.scene_file_path == "res://main.tscn" and current_scene.mode == current_scene.Mode.OPENING
 var saved: bool = profile.data.get("prologue_complete", false)
 var layer := root.get_node_or_null("GateTransition") as CanvasLayer
 var reveal := false
 if main and layer != null:
  stages.append("opening")
  var cover := layer.get_child(0) as ColorRect
  var initial := cover.color.a
  var shot1 := false
  while is_instance_valid(layer) and cover.color.a > .05:
   await process_frame
   if DisplayServer.get_name() != "headless": await RenderingServer.frame_post_draw
   if black_ms < 0 and cover.color.a < .99: black_ms = Time.get_ticks_msec() - black_at
   if not capture.is_empty() and cover.color.a <= .75 and not shot1:
    root.get_texture().get_image().save_jpg(capture.path_join("light-1.jpg"), .9)
    shot1 = true
   if not capture.is_empty() and cover.color.a <= .25:
    root.get_texture().get_image().save_jpg(capture.path_join("light-2.jpg"), .9)
    break
  reveal = initial > .8 and (not is_instance_valid(layer) or cover.color.a <= .25)
 print("TRANSITION stages=", stages, " hero_walk=", walked, " lina_walk=", lina_walked, " locked=", locked, " reveal=", reveal, " black_ms=", black_ms, " no_title=", stayed_in_prologue)
 if movie:
  for frame in 60: await process_frame
 print("CAMPAIGN ticks=", ticks, " observed=", seen, " completed=", done, " saved=", saved, " main=", main)
 quit(0 if seen.card and seen.artifact and seen.waves == [1, 2] and seen.cast and seen.heal and done and saved and main and stages == ["clear", "walk", "fade", "opening"] and walked and lina_walked and locked and reveal and stayed_in_prologue and black_ms >= 0 and black_ms <= 1200 else 1)

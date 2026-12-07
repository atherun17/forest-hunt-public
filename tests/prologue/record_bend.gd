extends SceneTree
## Continuous visual QA only: same input pilot as the chapter tests.
## Not a manual playtest and not evidence of player feel.
const Entry := preload("res://prologue/entry.gd")
const Cradle := preload("res://prologue/escape.gd")
const Pilot := preload("input_pilot.gd")

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	if "--chapter=8" not in OS.get_cmdline_user_args() or Engine.get_write_movie_path().is_empty():
		push_error("Record with --write-movie and -- --chapter=8")
		quit(1)
		return
	root.size=Vector2i(1280,720)
	root.content_scale_size=root.size
	var entry := preload("res://prologue/entry.tscn").instantiate() as Entry
	root.add_child(entry)
	current_scene=entry
	var c := entry.get_node_or_null("Cradle") as Cradle
	if not c:
		quit(1)
		return
	c.set_physics_process(false)
	c.set_process(false)
	c.vfx.set_process(false)
	var pilot := Pilot.new(root)
	var ticks := 0
	var fight := false
	var bent := false
	var kneel := false
	while c.chapter in [7,8] and ticks<60*120:
		pilot.step(c)
		c.vfx._process(1.0/60.0)
		c._process(1.0/60.0)
		c._physics_process(1.0/60.0)
		fight = fight or c.happened.has("hounds")
		bent = bent or (c.chapter==8 and c.target=="print" and c.hero.position.distance_to(c.stage.mark("bend"))<1.0)
		kneel = kneel or (c.chapter==8 and c.beat==3 and is_equal_approx(c.inspect_age,c.PICKUP_CONTACT))
		ticks+=1
		if ticks%2==0:
			await process_frame
		if c.chapter==8 and c.beat==6 and c.age>1.3:
			break
	pilot.drive(Vector2.ZERO)
	var standing := c.chapter==8 and c.beat==6 and c.inspect_age<0.0
	print("AUTOMATED VISUAL ONLY: fight=",fight," bend=",bent," kneel=",kneel," standing=",standing," ticks=",ticks)
	entry.free()
	quit(0 if fight and bent and kneel and standing else 1)
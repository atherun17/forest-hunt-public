extends SceneTree

const Walls := preload("res://prologue/wall_collision.gd")
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool,message: String) -> void:
	print("PASS " if ok else "FAIL ",message)
	if not ok: failures+=1


func run() -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	var wall := Walls.new()
	wall.add_box(holder,Vector3(0,1,0),Vector3(.3,2,2.5),"wall")
	for radius: float in [.43,.83]:
		var a := Vector3(-3,0,0)
		var b := Vector3(3,0,0)
		var hit := wall.resolve(a,b,radius)
		check(hit.x<=-.15-radius and wall.overlaps(hit,radius).is_empty(),"body radius %.2f cannot tunnel through wall"%radius)
		var reverse := wall.resolve(b,a,radius)
		check(reverse.x>=.15+radius and wall.overlaps(reverse,radius).is_empty(),"reverse approach blocked")
		var diagonal := wall.resolve(a,Vector3(3,0,1),radius)
		check(diagonal.z>.1 and diagonal.x<=-.15-radius and wall.overlaps(diagonal,radius).is_empty(),"diagonal movement slides without overlap")
		check(not wall.overlaps(Vector3.ZERO,radius).is_empty(),"overlap oracle rejects penetrating body")
	var p := Vector3(-2,0,0)
	var goal := Vector3(2,0,0)
	var clear := true
	for tick in 480:
		if p.distance_to(goal)<.10: break
		var direction := wall.direction("companion",p,goal,.43)
		p=wall.resolve(p,p+direction*minf(.05,p.distance_to(goal)),.43)
		clear=clear and wall.overlaps(p,.43).is_empty()
	check(clear and p.distance_to(goal)<.10,"companion follows a route around a blocked direct leg")
	# A swinging leaf and a lowering partition keep their current footprint.
	var door := Node3D.new()
	holder.add_child(door)
	var moving := Walls.new()
	moving.add_box(door,Vector3(1,1,0),Vector3(2,2,.25),"door",true)
	check(not moving.overlaps(Vector3(1,0,0),.43).is_empty(),"closed door is solid")
	door.rotation.y=PI*.5
	check(moving.overlaps(Vector3(1,0,0),.43).is_empty() and not moving.overlaps(Vector3(0,0,-1),.43).is_empty(),"opened door rotates the collider with its leaf")
	door.position.y=-2.1
	check(moving.boxes().is_empty(),"partition below floor no longer blocks")
	door.position.y=0
	door.hide()
	check(moving.boxes().is_empty(),"hidden partition is inactive")
	# No fake catch-up teleport if a wall cuts off the navigation area.
	var barrier := Walls.new()
	barrier.add_box(holder,Vector3(0,1,0),Vector3(.2,2,20),"sealed wall")
	var blocked := barrier.direction("companion",Vector3(-2,0,0),Vector3(2,0,0),.43)
	check(blocked==Vector3.ZERO,"unreachable companion waits rather than crossing")
	# Exercise the authored room, not only a synthetic wall.
	var stage := preload("res://prologue/stage.gd").new()
	root.add_child(stage)
	var pocket := Vector3(.1,0,-3.05)
	var entrance := Vector3(3.7,0,-2.9)
	for radius: float in [.43,.83]:
		check(stage.walls.overlaps(pocket,radius).has("room rear no-walk"),"occluded rear pocket is solid for body radius %.2f"%radius)
		var pos := Vector3(.1,0,1.10)
		var safe := true
		for tick in 300:
			var route := stage.walls.direction("rear probe %.2f"%radius,pos,pocket,radius)
			pos=stage.wall_move(pos,pos+route*.05,radius)
			safe=safe and stage.walls.overlaps(pos,radius).is_empty()
		check(safe and pos.distance_to(pocket)>radius,"rear pocket cannot be entered via the open end")
	var pos := Vector3(.1,0,1.10)
	for tick in 450:
		if pos.distance_to(entrance)<.12: break
		var route := stage.walls.direction("exit probe",pos,entrance,.43)
		pos=stage.wall_move(pos,pos+route*minf(.05,pos.distance_to(entrance)),.43)
	check(pos.distance_to(entrance)<.12,"real threshold remains reachable around the wall")
	check(stage.walls.overlaps(stage.room.to_global(Vector3(4.80,0,-1.20)),.43).has("reading shelf"),"new reading shelf is solid")
	check(stage.walls.overlaps(stage.room.to_global(Vector3(-4.07,0,2.93)),.43).has("repair bench"),"new repair bench is solid")
	check(stage.walls.overlaps(stage.room.to_global(Vector3(.12,0,.06)),.43).has("meal table"),"meal table is solid")
	check(stage.walls.overlaps(stage.mark("seat"),.43).is_empty(),"authored seat remains clear of the table")
	stage.free()
	quit(1 if failures else 0)

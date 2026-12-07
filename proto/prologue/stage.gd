extends "res://prologue/stage_geometry.gd"

const Meeting := preload("chapters/meeting.gd")
const Wrist := preload("chapters/wrist.gd")
const Core := preload("chapters/core.gd")
const Meal := preload("chapters/meal.gd")
const TrialHall := preload("chapters/trial.gd")
const Hounds := preload("chapters/hounds.gd")


func _ready() -> void:
	add_child(powered)
	seam.albedo_color = Color("76aeb2")
	seam.emission_enabled = true
	seam.emission = Color("75c9cf")
	seam.emission_energy_multiplier = 0.76
	var world := WorldEnvironment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("384e55")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("aabcc1")
	env.ambient_light_energy = 0.43
	Light.soft_glow(env)
	world.environment = env
	add_child(world)
	lamp.rotation_degrees = Vector3(-53,-28,0)
	lamp.light_color = Color("ffdeb2")
	lamp.light_energy = 0.43
	lamp.shadow_enabled = true
	lamp.shadow_blur = 1.5
	add_child(lamp)
	add_child(hall)
	var before := get_children()
	Meal.build_rooms(self)
	Meal.build_training(self)
	TrialHall.build_hall(self)
	# Gather the interior visuals while preserving their world transforms.
	for node in get_children():
		if node not in before and node != room:
			node.reparent(hall, true)
	Hounds.build_slope(self)
	preload("chapters/tracks.gd").build_spoor(self)
	add_child(lina)
	lina_motion = Companion.mount(lina,"lina")
	lina.hide()


# Position the pinning rock from the authored actor endpoint, not a guessed
# world coordinate. Use the transformed mesh bounds for conservative XZ
# clearance; the rock is a real part of the stage.
func place_pin_rock(pin: Vector3,behind: Vector3,body_radius: float) -> void:
	# A low verge stone still stops Lina's retreat, but no longer covers
	# the hero's legs or sword in the quarter-view camera.
	var poses: Array = [Transform3D(Basis.from_scale(Vector3(.62,.27,.62)),Vector3.ZERO)]
	var rock := _scatter(self,"rock_b",poses,true)
	rock.name = "PinRock"
	var bounds := rock.custom_aabb
	pin_rock_half = Vector2(bounds.size.x,bounds.size.z)*.5
	var normal := behind.slide(Vector3.UP).normalized()
	# Support plane of the actual XZ bounds, rather than the larger
	# circumscribed circle: the back reaches the stone face.
	var support := absf(normal.x)*pin_rock_half.x+absf(normal.z)*pin_rock_half.y
	pin_rock_center = pin+normal*(support+body_radius+.025)
	pin_rock_center.y=ground(pin_rock_center.x)
	var middle := bounds.get_center()
	rock.position=pin_rock_center-Vector3(middle.x,0,middle.z)
	# Keep the actual footprint solid even after the scripted pack clears.
	walls.add_box(rock,middle,bounds.size,"slope pin stone")


func pin_rock_clearance(at: Vector3,radius: float) -> float:
	var d := Vector2(absf(at.x-pin_rock_center.x),absf(at.z-pin_rock_center.z))-pin_rock_half
	var outside := Vector2(maxf(d.x,0.0),maxf(d.y,0.0)).length()
	return outside+minf(maxf(d.x,d.y),0.0)-radius


func avoid_pin_rock(at: Vector3,radius: float) -> Vector3:
	if pin_rock_clearance(at,radius)>=0.0: return at
	var p := Vector2(at.x-pin_rock_center.x,at.z-pin_rock_center.z)
	var q := p.clamp(-pin_rock_half,pin_rock_half)
	var normal := p-q
	if normal.length_squared()<.000001:
		var space := pin_rock_half-p.abs()
		if space.x<space.y:
			normal=Vector2(-1.0 if p.x<=0.0 else 1.0,0.0)
			q.x=normal.x*pin_rock_half.x
		else:
			normal=Vector2(0.0,-1.0 if p.y<=0.0 else 1.0)
			q.y=normal.y*pin_rock_half.y
	var result := q+normal.normalized()*(radius+.001)
	return Vector3(pin_rock_center.x+result.x,at.y,pin_rock_center.z+result.y)


# The rack and floor use the same rigid sword surfaces as the hero's right hand.
func bind_practice_sword(source: MeshInstance3D, hand_rest: Transform3D, tip: Vector3) -> void:
	var blade := MeshInstance3D.new()
	blade.mesh=source.mesh
	for surface in blade.mesh.get_surface_count():
		var material := source.get_active_material(surface).duplicate() as ShaderMaterial
		material.set_shader_parameter("bone_skin",false)
		if material.next_pass:
			material.next_pass=material.next_pass.duplicate()
			material.next_pass.set_shader_parameter("bone_skin",false)
		blade.set_surface_override_material(surface,material)
	var axis := (hand_rest.basis*tip).normalized()
	var normal := Vector3(.2144,-.4829,-.8490).slide(axis).normalized()
	var frame := Transform3D(Basis(axis.cross(normal),axis,normal),hand_rest.origin)
	grip_frame=hand_rest.affine_inverse()*frame
	steel.add_child(blade)
	blade.transform=frame.affine_inverse()


func release_practice_sword(hand: Transform3D) -> void:
	drop_start=hand*grip_frame
	var landing := drop_start.origin+Vector3(.45,0,.88)
	landing.y=.060
	drop_end=floor_sword_pose(landing)
	steel.global_transform=drop_start
	steel.show()
	drop_age=0.0


func floor_sword_pose(landing: Vector3) -> Transform3D:
	var blade_axis := Vector3(.25,0,.97).normalized()
	return Transform3D(Basis(blade_axis.cross(Vector3.UP),blade_axis,Vector3.UP),landing)


func step_practice_sword(delta: float) -> void:
	if drop_age<0.0 or drop_age>=DROP_TIME: return
	drop_age=minf(drop_age+delta,DROP_TIME)
	var t := drop_age/DROP_TIME
	steel.global_transform=drop_start.interpolate_with(drop_end,t)
	steel.global_position.y=lerpf(drop_start.origin.y,drop_end.origin.y,t*t)


func enter_cue(id: String) -> void:
	walls.routes.clear()
	match id:
		"rack", "dropped_sword", "pad_near": Meal.enter_cue(self, id)
		"handle", "first_meeting", "sword_drop": Meeting.enter_cue(self, id)
		"partition": TrialHall.enter_cue(self, id)
		"blackout": Core.enter_cue(self, id)
		"outer_door": Wrist.enter_cue(self, id)
		"fork", "hounds_gone": Hounds.enter_cue(self, id)


# Sweep a human step around the other body while still respecting the walls.
# At the gate both actors may move; a blocked direct step slides along the
# other person's circle instead of crossing their model.
func doorway_step(from: Vector3, to: Vector3, other: Vector3, radius: float) -> Vector3:
	var result := wall_move(from,to,radius)
	var a := Vector2(from.x,from.z)
	var b := Vector2(result.x,result.z)
	var center := Vector2(other.x,other.z)
	var clearance := 2.0*radius+.10
	if Geometry2D.get_closest_point_to_segment(center,a,b).distance_to(center)>=clearance: return result
	var radial := (a-center).normalized()
	if radial.is_zero_approx(): radial=Vector2.LEFT
	var stride := b-a
	var slide := stride.slide(radial)
	if slide.length_squared()<.000001 and stride.length_squared()>.000001:
		slide=Vector2(-radial.y,radial.x)*stride.length()
	var safe := a+slide+radial*maxf(0.0,clearance-a.distance_to(center))
	result=wall_move(from,Vector3(safe.x,from.y,safe.y),radius)
	if Vector2(result.x,result.z).distance_to(center)>=clearance-.001: return result
	return from


func step_lina(delta: float, goal: Vector3, face: Vector3, speed := 4.1, avoid_hero := false) -> void:
	if not lina.visible: return
	var before := lina.position
	var direction := walls.direction("lina",before,goal,.43)
	var leg := before+direction*minf(speed*delta,Vector2(goal.x-before.x,goal.z-before.z).length())
	leg.y=ground(leg.x)
	lina.position=doorway_step(before,leg,face,.43) if avoid_hero else wall_move(before,leg,.43)
	var drive := lina.position-before
	if lina_motion: lina_motion.set_move_speed(drive.length()/maxf(delta,.001))
	if drive.length_squared() < .000001: drive = face-lina.position
	if Vector2(drive.x,drive.z).length_squared()>.01 or not before.is_equal_approx(lina.position):
		lina.rotation.y = lerp_angle(lina.rotation.y,atan2(drive.x,drive.z),1.0-exp(-8*delta))

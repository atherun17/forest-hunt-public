extends Node3D

signal impact_hold(seconds: float)
signal power_cut
signal bracelet_filled

const Stroke := preload("res://prologue/cradle_strokes.gd")
const OVERLOAD := preload("res://prologue/cradle_overload.gdshader")
const Contact := preload("res://art/combat_library/contact_vfx.gd")
const CRYSTAL := preload("res://assets/terrain/brent_paint/ward_crystal.webp")
const Rig := preload("res://camera_rig.gd")
const Field := preload("res://field_map.gd")
const BLUE := Color("4bd3ee")
const GLASS := Color("dbffff")
const HOLD := 0.065
var rig := Rig.new()
var marks: Dictionary
var skeleton: Skeleton3D
var hand := -1
var elbow := -1
var conduit: MeshInstance3D
var overload_vein: MeshInstance3D
var branch: MeshInstance3D
var hairline: MeshInstance3D
var wire_splice: MeshInstance3D
var wires := Node3D.new()
var cracks := Node3D.new()
var remnant: MeshInstance3D
var bridge: MeshInstance3D
var cuff := Node3D.new()
var core_light := OmniLight3D.new()
var socket: Vector3
var wick: Vector3
var bridge_end: Vector3
var floor_y: float
var overload_time := -1.0
var feed_floor_end: float
var transfer_time := -1.0
var fired := {}
var trial_drives_parts := false
var transfer_seconds := 1.65
var course: Curve3D
var last_span: Curve3D
var drift: Array[Sprite3D] = []
var figure_root: Node3D
var cuff_highlight: Sprite3D
var host_drives_contact := false


# #679 owns the collision-bearing core, its flight, the sleeves and the pin
# cover that must still open on *every* reversal. Only read their transforms.
func bind_trial_hall(room: Dictionary, trial: Node3D, figure: Node3D, camera: Camera3D) -> void:
	var fittings: Dictionary = trial.call(&"fx_anchors")
	var anchors := room.duplicate()
	anchors.merge(fittings, true)
	anchors[&"wire"] = fittings[&"control_seam"]
	trial_drives_parts = true
	var host := get_parent().get_parent()
	host_drives_contact = is_instance_valid(host) and host.has_method(&"_contact")
	bind_hall(anchors, figure, camera)
	if conduit != null:
		trial.connect(&"partition_struck",play_cue.bind(&"barrier_hit"))
		trial.connect(&"wedge_broken",play_cue.bind(&"wedge_broken"))
		trial.connect(&"core_freed",play_cue.bind(&"core_freed"))


# One instance per hall. Pass visual children (never colliders) for the
# moving pieces; arch and wall_foot lie on the same wall, facing the room.
func bind_hall(anchors: Dictionary, figure: Node3D, camera: Camera3D) -> void:
	if conduit != null:
		return
	for key in [&"arch", &"wall_foot", &"wire", &"wedge", &"core", &"cover", &"barrier", &"latch", &"helper_lamp"]:
		if not is_instance_valid(anchors.get(key)) or not anchors[key] is Node3D:
			push_error("Cradle VFX: missing visual anchor %s" % key)
			return
	marks = anchors
	figure_root = figure
	rig.bind(camera)
	var rigs := figure.find_children("*", "Skeleton3D", true, false)
	if not rigs.is_empty():
		skeleton = rigs[0]
		hand = skeleton.find_bone(&"hand_l")
		elbow = skeleton.find_bone(&"lowerarm_l")
	var crown := _at(&"arch")
	var foot := _at(&"wall_foot")
	socket = _at(&"core")
	floor_y = foot.y
	var bed := Vector3(socket.x, floor_y, socket.z)
	var run := bed - foot
	var across := Vector3(-run.z, 0, run.x).normalized()
	# The last floor joint skirts the front of the pedestal, not its socket.
	var view := _view_basis()
	var front := view.z.slide(Vector3.UP).normalized()
	bed += front * 0.64 - view.x * 0.22
	var lip := foot.lerp(bed, 0.74) + across * 0.36
	wick = bed + front * 0.62 + view.x * 0.27
	var tracks := PackedVector3Array([crown, crown.lerp(foot, 0.32) + across * 0.17,
		crown.lerp(foot, 0.40) - across * 0.02, foot, foot + run * 0.18,
		foot + run * 0.27 + across * 0.26, lip, bed, wick])
	course = Stroke.course(tracks)
	conduit = Stroke.vein(self, course.get_baked_points(), 0.125, BLUE, GLASS)
	# During the surge the current climbs the visible side of the pedestal and
	# ends at the seated core. The route past the pedestal belongs to the cuff.
	var feed := tracks.slice(0, 8)
	feed.append(bed.lerp(socket, 0.56) + front * 0.16)
	feed.append(socket + front * 0.10)
	var feed_course := Stroke.course(feed)
	feed_floor_end = feed_course.get_closest_offset(bed) / feed_course.get_baked_length()
	overload_vein = Stroke.vein(self, feed_course.get_baked_points(), 0.22,
		Color("227b79"), Color("b8fde6"), OVERLOAD)
	overload_vein.hide()
	for i in 9:
		var mote := Stroke.brush(self,Stroke.EMBER if i%3 else Stroke.STAR,Color("b0f7ff"))
		mote.hide()
		drift.append(mote)
	# A thin fork rejoins the main vein along a worn floor joint.
	hairline = Stroke.vein(self,[tracks[4],tracks[4].lerp(lip,0.35) - across*0.24,
		tracks[4].lerp(lip,0.53) - across*0.19,tracks[4].lerp(lip,0.79) - across*0.26,lip],0.022,Color("508398"),GLASS)
	var roof: Vector3 = _at(&"ceiling") if marks.has(&"ceiling") else crown + across * 2.2
	branch = Stroke.vein(self, [roof, crown.lerp(roof, 0.36) + Vector3.DOWN * 0.09, crown], 0.12, BLUE, GLASS)
	remnant = Stroke.vein(self, course.get_baked_points(), 0.113, BLUE, GLASS)
	_paint(remnant,&"eaten",0.76)
	_paint(remnant,&"current",0.93)
	remnant.hide()
	add_child(wires)
	var seam := _wire_at()
	for side: float in [-1.0, 1.0]:
		Stroke.vein(wires, [seam + Vector3(0.07 * side, -0.04, 0),
			seam + Vector3(0.26 * side, 0.09 * side, -0.015), seam + Vector3(0.39 * side, 0.23 * side, -0.08)],
			0.077, BLUE, GLASS)
	wire_splice = Stroke.vein(wires, [seam + Vector3(-0.08,-0.04,0), seam, seam + Vector3(0.08,-0.04,0)], 0.068, BLUE, GLASS)
	var wall := marks.barrier as Node3D
	wall.add_child(cracks)
	if marks.has(&"crack_at"):
		cracks.global_transform = marks.crack_at.global_transform.orthonormalized()
	else:
		cracks.position = Vector3(0, 0.64, 0.065)
	for path: Array in [[Vector2(-0.93,0.76),Vector2(-0.52,0.42),Vector2(-0.59,0.30),Vector2(-0.23,0.06),Vector2.ZERO,Vector2(0.31,-0.26),Vector2(0.28,-0.43),Vector2(0.59,-0.67)],
			[Vector2(-0.59,0.30),Vector2(-0.66,0.03),Vector2(-0.91,-0.09)],
			[Vector2.ZERO,Vector2(0.24,0.17),Vector2(0.42,0.15),Vector2(0.68,0.32)]]:
		var points := PackedVector3Array()
		for p: Vector2 in path:
			points.append(Vector3(p.x,p.y,0))
		Stroke.vein(cracks, points, 0.025 if cracks.get_child_count() == 0 else 0.016, Color("45697a"), GLASS)
	cracks.hide()
	add_child(core_light)
	core_light.light_color = BLUE
	core_light.omni_range = 3.1
	core_light.light_energy = 0.65
	core_light.position = socket + Vector3.UP * 0.16
	add_child(cuff)
	# The bright lip runs round the silver, with the underside left in shade.
	for row in 2:
		var rim := PackedVector3Array()
		for i in 25:
			var a := i * TAU / 24.0
			rim.append(Vector3(cos(a)*0.105, row*0.041, sin(a)*0.095))
		var edge := Stroke.vein(cuff, rim, 0.042 if row == 0 else 0.022, Color("81eded"), GLASS)
		_paint(edge,&"current",0.27)
	cuff_highlight = Stroke.brush(cuff,Stroke.RIM,Color("a1f2f6"))
	cuff.hide()
	process_priority = 10


func _at(key: StringName) -> Vector3:
	return to_local(marks[key].global_position)


func _view_basis() -> Basis:
	# The campaign binds before its first camera update.
	if rig.camera.global_basis.z.is_equal_approx(Vector3.BACK):
		return Basis.looking_at(-Field.CAMERA_OFFSET,Vector3.UP)
	return rig.camera.global_basis


func _wire_at() -> Vector3:
	return _at(&"wire") + _view_basis().z * (0.48 if trial_drives_parts else 0.1)


func _paint(line: MeshInstance3D, key: StringName, value: Variant) -> void:
	(line.material_override as ShaderMaterial).set_shader_parameter(key, value)


func play_cue(id: StringName) -> void:
	if conduit == null:
		return
	if id == &"wedge_broken": id = &"wedge_break"
	if id == &"core_freed": id = &"core_out"
	if fired.has(id): return
	match id:
		&"overload":
			overload_time = 0.0
			conduit.hide()
			overload_vein.show()
		&"barrier_hit":
			cracks.show()
			for line: MeshInstance3D in cracks.get_children():
				_paint(line, &"tip", 0.0)
				create_tween().tween_method(func(t: float): _paint(line, &"tip", t), 0.0, 1.05, 0.13)
		&"wedge_break":
			var wedge := marks.wedge as Node3D
			var snap := wedge.global_transform.orthonormalized()
			wedge.hide()
			if not host_drives_contact:
				_split(snap)
				rig.impact(snap.basis.x, 0.15, 0.23)
			impact_hold.emit(HOLD)
		&"core_out":
			if overload_time >= 0.0:
				create_tween().tween_method(func(t: float): _paint(overload_vein, &"tip", t),
					1.0, feed_floor_end, 0.18)
			if not trial_drives_parts and not marks.get(&"stage_frees_core",false):
				var away := Vector3(wick.z-socket.z,0,socket.x-wick.x).normalized()
				var rest := _at(&"core_rest") if marks.has(&"core_rest") else wick + away*0.61 + Vector3.UP*0.14
				_arc(marks.core, rest, 0.59, -1.13, 0.43)
		&"blackout":
			if not fired.has(&"core_out"): return
			conduit.hide()
			overload_vein.hide()
			branch.hide()
			hairline.hide()
			wires.hide()
			core_light.hide()
			for mote in drift: mote.hide()
			marks.helper_lamp.hide()
			remnant.show()
			power_cut.emit()
			var wall := marks.barrier as Node3D
			if not marks.get(&"stage_lowers_barrier",false):
				var tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
				tween.tween_property(wall, "position:y", wall.position.y - float(marks.get(&"barrier_drop", 2.9)), 0.64)
				tween.tween_callback(wall.hide)
			var latch := marks.latch as Node3D
			var slide: Vector3 = marks.get(&"latch_slide", Vector3(0.54, -0.045, 0))
			var bolt := create_tween()
			bolt.tween_interval(float(marks.get(&"latch_delay", 0.28)))
			bolt.tween_property(latch, "position", latch.position + slide, 0.14).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		&"bracelet":
			if not fired.has(&"blackout") or hand < 0 or elbow < 0: return
			_update_cuff()
			bridge_end = to_local(cuff.global_position)
			var front := rig.camera.global_basis.z.slide(Vector3.UP).normalized()
			var bend := bridge_end + front * 0.52 - rig.camera.global_basis.x * 0.20
			bend.y = wick.y + 0.10
			last_span = Stroke.course([wick,wick.lerp(bend,0.55)+front*0.16,bend,bridge_end])
			bridge = Stroke.vein(self, last_span.get_baked_points(), 0.125, BLUE, GLASS)
			bridge.extra_cull_margin = 2.0
			transfer_time = 0
			remnant.hide()
			conduit.show()
			_transfer(0.0)
		_:
			return
	fired[id] = true


func _process(delta: float) -> void:
	if conduit == null: return
	# The combat branch settles its own pin later; do not show a second set of halves.
	if trial_drives_parts and fired.has(&"wedge_break"): marks.wedge.hide()
	if rig.kick_left > 0.0 or rig.written: rig.step(delta)
	if overload_time >= 0.0 and not fired.has(&"blackout"):
		var before := overload_time
		overload_time += delta
		var pull := smoothstep(0.0, 1.15, overload_time)
		_paint(overload_vein, &"current", overload_time)
		_paint(branch, &"eaten", pull * 0.94)
		_paint(hairline, &"eaten", pull * 0.91)
		core_light.light_energy = 0.65 + pull * (0.55 + 0.12 * sin(overload_time * 13.0))
		core_light.position = _at(&"core") + Vector3.UP * 0.16
		if before < 0.53 and overload_time >= 0.53:
			wire_splice.hide()
			if trial_drives_parts:
				wires.hide()
			_sparks(_wire_at())
			if not trial_drives_parts:
				var cover := marks.cover as Node3D
				var torn := _at(&"cover") + Vector3(0.73,0,0.44)
				torn.y = floor_y + 0.12
				_arc(cover, torn, 0.28, 1.67, 0.51)
	if cuff.visible or transfer_time >= 0.0:
		_update_cuff()
	if transfer_time >= 0.0:
		transfer_time += delta
		_transfer(transfer_time / maxf(0.1,transfer_seconds))


func _transfer(t: float) -> void:
	# First uncover the residual wall vein; its far bank then goes dark
	# behind the travelling light. Only the cuff remains after contact.
	var head := lerpf(0.0,1.24,smoothstep(0.03,0.68,t))
	_paint(conduit, &"eaten", maxf(head-0.22,lerpf(0.76,-0.18,smoothstep(0.0,0.12,t))))
	_paint(conduit, &"current",head)
	_paint(conduit, &"width",0.155)
	var shift := to_local(cuff.global_position) - bridge_end
	var tip := smoothstep(0.53,0.89,t)
	_paint(bridge, &"end_shift",shift)
	_paint(bridge, &"tip",tip-0.02)
	_paint(bridge, &"current",tip)
	_paint(bridge, &"eaten",smoothstep(0.86,1.02,t)-0.03)
	if head < 1.0: _drift(course,head,Vector3.ZERO,1.0)
	else: _drift(last_span,tip,shift,1.0-smoothstep(0.87,1.0,t))
	cuff.visible = t >= 0.87
	if t >= 1.0:
		transfer_time = -1.0
		for mote in drift: mote.hide()
		conduit.hide()
		bridge.hide()
		bracelet_filled.emit()


# Small luminous flecks ride inside the grain; no emitters in open air.
func _drift(path: Curve3D, head: float, shift: Vector3, fade: float) -> void:
	var length_m := path.get_baked_length()
	var view := rig.camera.global_basis
	for i in drift.size():
		var u := head - i * (0.049 + 0.007*(i%3)) / maxf(0.25,length_m*0.29)
		var fleck := drift[i]
		fleck.visible = u > 0.0 and u < 1.0 and fade > 0.015
		if not fleck.visible: continue
		var p := path.sample_baked(length_m*u)
		var tangent := path.sample_baked(minf(length_m,length_m*u+0.04))-path.sample_baked(maxf(0,length_m*u-0.04))
		var angle := atan2(tangent.dot(view.y),tangent.dot(view.x))
		fleck.position = p + shift*smoothstep(0,1,u) + view.z*0.044 + view.y*sin(i*4.7+u*19.0)*0.039
		fleck.basis = view.rotated(view.z,angle).scaled_local(Vector3(0.24 if i%3 else 0.14,0.105,1))
		fleck.modulate.a = fade * (0.95 - 0.052*i)


func _update_cuff() -> void:
	var wrist := skeleton.global_transform * skeleton.get_bone_global_pose(hand)
	var forearm := skeleton.to_global(skeleton.get_bone_global_pose(elbow).origin)
	var axis := wrist.origin.direction_to(forearm)
	var sideways := axis.cross(wrist.basis.z).normalized()
	if sideways.length_squared() < 0.1: sideways = axis.cross(wrist.basis.x).normalized()
	cuff.global_transform = Transform3D(Basis(sideways, axis, sideways.cross(axis)), wrist.origin + axis * 0.034)
	# Texture lies on the silver ring, beneath the lip. It tilts with the wrist.
	cuff_highlight.transform = Transform3D(Basis(Vector3.RIGHT,PI/2).scaled_local(Vector3(.255,.233,1)),Vector3.UP*.018)


func _sparks(at: Vector3) -> void:
	var view := rig.camera.global_basis
	_flash(at,Stroke.LIGHT,Color("7eeaffb0"),Vector2(1.10,0.72),0.21,0.26)
	_flash(at,Stroke.STAR,Color("fff4d6cf"),Vector2(1.07,0.48),0.13,-0.36)
	Contact.sparks(self,to_global(at),view,-0.38,false)
	for i in 8:
		var angle := -0.48 + (PI if i%2 else 0.0) + sin(i*1.73)*0.66
		var dir := view.x*cos(angle) + view.y*sin(angle)
		var sprite := Stroke.brush(self,Stroke.SPARK if i%2 else Stroke.EMBER,Color("b7faff") if i%3 else Color("ffdb9f"))
		var axes := view.rotated(view.z,angle)
		sprite.position = at + dir*0.09
		sprite.basis = axes.scaled_local(Vector3(0.44,0.26,1))
		var t := create_tween()
		t.tween_method(func(f: float):
			sprite.position = at + dir*(0.09+sin(f*1.45)*(0.42+0.08*i)) + Vector3.DOWN*f*f*0.36
			sprite.modulate.a = 1.0 - smoothstep(0.34,1.0,f), 0.0,1.0,0.21 + 0.024*i)
		t.tween_callback(sprite.queue_free)


func _flash(at: Vector3, texture: Texture2D, tint: Color, size: Vector2, duration: float, angle: float) -> void:
	var view := rig.camera.global_basis
	var brush := Stroke.brush(self,texture,tint)
	brush.position = at
	brush.basis = view.rotated(view.z,angle).scaled_local(Vector3(size.x,size.y,1))
	var t := create_tween()
	t.tween_property(brush,"modulate:a",0.0,duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	t.tween_callback(brush.queue_free)


func _split(at: Transform3D) -> void:
	var view := rig.camera.global_basis
	var to_eye := view.z
	# Keep the cut on the same camera ray as the pin. Bring it just past the
	# near shoulder when a close-in strike puts the hero in front of it.
	var chest := figure_root.global_position + Vector3.UP*1.04
	var near_plane := maxf(0.29,(chest-at.origin).dot(to_eye)+0.41)
	var face := to_local(at.origin + to_eye*near_plane + view.y*0.09)
	var milk := StandardMaterial3D.new()
	milk.albedo_texture = CRYSTAL
	milk.vertex_color_use_as_albedo = true
	milk.cull_mode = BaseMaterial3D.CULL_DISABLED
	milk.roughness = 0.38
	milk.emission_enabled = true
	milk.emission = Color("d7f0e8")
	milk.emission_texture = CRYSTAL
	milk.emission_energy_multiplier = 0.94
	var cooling := create_tween()
	cooling.tween_interval(HOLD)
	cooling.tween_property(milk,"emission_energy_multiplier",0.18,0.20)
	for half: int in [-1, 1]:
		var part := MeshInstance3D.new()
		part.mesh = Stroke.splinter(half)
		part.material_override = milk
		add_child(part)
		part.position = face + view.x*half*0.29 + view.y*(0.07*half)
		part.global_basis = view.rotated(view.y,half*0.66).rotated(view.z,-half*0.23)
		var land := part.position + view.x*half*0.59 + to_eye.slide(Vector3.UP).normalized()*0.49
		land.y = floor_y + 0.12
		_arc(part, land, 0.24 + half*0.08, half*1.23, 0.46 + half*0.04, HOLD)
	_flash(face+to_eye*0.19,Stroke.LIGHT,Color("a3ddff99"),Vector2(0.43,0.86),0.17,-0.31)
	_flash(face+to_eye*0.23,Stroke.STAR,Color("fffbead9"),Vector2(0.16,0.91),0.104,-0.34)


func _arc(piece: Node3D, target: Vector3, lift: float, turn: float, seconds: float, delay := 0.0) -> void:
	# Decouple a torn cover from the continuing arm sweep without reparenting
	# an externally owned visual into a node with a different lifetime.
	var start := to_local(piece.global_position)
	var axes := piece.global_basis
	var t := create_tween()
	if delay > 0: t.tween_interval(delay)
	t.tween_method(func(f: float):
		piece.global_position = to_global(start.lerp(target,f) + Vector3.UP * (4.0*lift*f*(1.0-f)))
		piece.global_basis = axes.rotated(global_basis.z.normalized(), f*turn), 0.0, 1.0, seconds)
	t.tween_callback(func(): piece.top_level = true)

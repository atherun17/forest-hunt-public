extends Node3D
## Launch the scene to see both passes. The capture driver uses the same step().
const Room := preload("res://fx/cradle/preview_room.gd")
const Field := preload("res://field_map.gd")
const Motion := preload("res://art/hero_motion.gd")
const Timing := preload("res://mb/action_timing.gd")
const CoreHit := preload("core.gd")
const Effects := [preload("pad.tscn"),preload("sweep.tscn"),preload("wedge.tscn"),
	preload("barrier.tscn"),preload("latch.tscn"),preload("core.tscn")]
const BEAT := 2.24
const IMPACT := .36
const DIRECT_IMPACT := .4
var room := Room.new()
var camera := Camera3D.new()
var fx_root := Node3D.new()
var effects: Array[Node3D] = []
var actor := preload("res://actors.gd").hero()
var motion := Motion.new()
var blade: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/manual_blade.json"))
var direct_action: Dictionary
var contact_age := 0.0
var beat := -1
var clock := 0.0
var near := false
var fired := false
var replay := false

func _ready() -> void:
	add_child(room)
	add_child(fx_root)
	for scene: PackedScene in Effects:
		var effect := scene.instantiate() as Node3D
		fx_root.add_child(effect)
		effects.append(effect)
	effects[0].pad_skin = room.cushion
	effects[3].wall_face = room.shutter
	add_child(actor)
	motion.bind_figure(actor)
	motion.equip_weapon("sword")
	add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.make_current()
	begin(0)

func begin(i: int) -> void:
	beat = i
	clock = 0
	fired = false
	room.arm.rotation.y = -.10 if beat==1 else 0.0
	room.shutter.position.y = 1.38
	room.latch.position.x = 5.24
	room.wedge.visible = beat <= 2
	room.core.position = Vector3(.51,.47,1.04)
	var lens := room.core.material_override as StandardMaterial3D
	lens.emission_energy_multiplier = .23
	lens.albedo_color = Color("428478")
	var hit := contact_point()
	if beat in [0,5]:
		var stage := 3 if beat == 5 else 1
		var row := Timing.basic_action(blade,blade.basic_weapons.sword,stage-1)
		direct_action = Timing.from_motion(row,row.release_source_sec,1.0)
		# The rising cut meets the cloth on its way up; the descending tip
		# grazes the near facet just beyond the third cut's release marker.
		contact_age = .284 if beat == 5 else .156
		actor.rotation.y = deg_to_rad(124 if beat == 5 else -80)
		var stance := Vector3(-.756,0,.873) if beat == 5 else Vector3(1.222,0,-.018)
		actor.position = Vector3(hit.x,0,hit.z) + stance
	else:
		var front := Vector3(-.65,0,.88).normalized()
		actor.position = Vector3(hit.x,0,hit.z)+front*(1.55 if beat==1 else .84)
		actor.rotation.y = atan2(-front.x,-front.z)
	var focus := hit+Vector3.UP*.08
	camera.size = 4.4 if near else 10.0
	camera.position = focus + Field.CAMERA_OFFSET
	camera.look_at(focus)

func contact_point() -> Vector3:
	match beat:
		0: return room.cushion.position + Vector3(.249,-.063,.272)
		1: return room.arm.position+Vector3.RIGHT*2.45
		2: return room.wedge.global_position
		3: return room.shutter.position+Vector3(0,.02,.19)
		4: return Vector3(5.72,1.21,-2.83)
		_: return room.core.position+Vector3(-.124,.234,.058)

func _process(delta: float) -> void:
	if not replay: step(delta)

func step(delta: float) -> void:
	var before := clock
	clock += delta
	var direct := beat in [0,5]
	if direct:
		_step_direct_cut(before,clock)
	else:
		var stroke: Dictionary = blade.strikes[0]
		var swing_at := IMPACT-float(stroke.windup)
		if beat == 2 and before < swing_at and clock >= swing_at:
			motion.strike(1,stroke)
		motion.step(delta,false)
	var t := clock-(DIRECT_IMPACT if direct else IMPACT)
	if t >= -.00001 and not fired:
		fired = true
		var direction := Vector3.RIGHT if beat==4 else Vector3.BACK
		if beat==0: direction = room.cushion.global_basis.z
		effects[beat].play(contact_point(),direction)
		if beat==2: room.wedge.hide()
	if beat==1:
		var a := lerpf(-.42,.55,smoothstep(0,.34,t))
		room.arm.rotation.y = -a
		actor.position.z = contact_point().z+1.25+.79*smoothstep(-.12,.21,t)
	if beat==3 and t >= .54:
		if before-IMPACT < .54: effects[3].lower(.55)
		room.shutter.position.y = lerpf(1.38,-1.4,smoothstep(.54,1.09,t))
	if beat==4: room.latch.position.x = 5.24+.52*smoothstep(0,.18,t)
	if beat==5:
		var drain := smoothstep(CoreHit.HOLD,.49,t)
		(room.core.material_override as StandardMaterial3D).emission_energy_multiplier = .23*(1-drain)
		(room.core.material_override as StandardMaterial3D).albedo_color = Color("428478").lerp(Color("394541"),drain)
		room.core.position = Vector3(.51,.47,1.04) + Vector3(.29,0,.43)*drain + Vector3.UP*(.20*sin(PI*drain)-.16*drain)
	if clock >= BEAT:
		if beat==5: near = not near
		begin((beat+1)%6)

func _step_direct_cut(before: float, now: float) -> void:
	var start := DIRECT_IMPACT-contact_age
	if before < start:
		motion.step(minf(now,start)-before,false)
		if now <= start: return
	if before <= start:
		motion.strike(3 if beat == 5 else 1,direct_action)
	# Advance right up to contact, even when one render tick straddles it.
	# Only the part of a tick inside the hold is removed from the pose clock.
	var hold := CoreHit.HOLD if beat == 5 else .04
	var elapsed := now-maxf(before,start)
	var held := clampf(now-DIRECT_IMPACT,0,hold)-clampf(before-DIRECT_IMPACT,0,hold)
	motion.step(maxf(0,elapsed-held),false)

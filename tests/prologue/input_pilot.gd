extends RefCounted

const Cradle := preload("res://prologue/escape.gd")
var root: Window
var missed := false
var miss_first_charge := false
var missed_charge := false


func _init(view: Window) -> void:
	root = view


func _press(action: StringName) -> void:
	var ev := InputEventAction.new(); ev.action=action; ev.pressed=true
	root.push_input(ev,true); ev.pressed=false; root.push_input(ev,true)


func drive(vector: Vector2) -> void:
	for id in ["east","west","north","south"]: Input.action_release(id)
	if vector.x>0: Input.action_press("east",vector.x)
	if vector.x<0: Input.action_press("west",-vector.x)
	if vector.y>0: Input.action_press("south",vector.y)
	if vector.y<0: Input.action_press("north",-vector.y)


func _around(c: Cradle, d: Vector3) -> Vector3:
	var drive := c.stage.walls.direction("pilot",c.hero.position,c.hero.position+d,c.HUMAN_RADIUS)
	# Walk around each solid pier rather than pushing through its centre.
	for x: float in [8,19.4]:
		var ahead := Vector2(c.hero.position.x-x,c.hero.position.z+.55)
		if ahead.length()<1.07 and Vector2(drive.x,drive.z).dot(ahead)<-.12:
			var tangent := Vector2(-ahead.y,ahead.x).normalized()
			if tangent.dot(Vector2(d.x,d.z))<0: tangent=-tangent
			drive=Vector3(tangent.x,0,tangent.y)
	if c.trial.practice and c.trial.beat<c.Trial.Beat.PASSED:
		for body in c.trial.art.practice_actors:
			if not body.visible: continue
			var offset := c.hero.global_position-body.global_position
			offset.y = 0.0
			if offset.length()<c.trial.BODY_GAP+.25 and drive.dot(offset)<0.0:
				var tangent := offset.cross(Vector3.UP).normalized()
				if tangent.dot(d)<0.0: tangent = -tangent
				# Take the other side when the shorter arc runs into the hall edge.
				if not miss_first_charge and ((c.hero.position.z < -2.8 and tangent.z < 0.0) or (c.hero.position.z > 3.25 and tangent.z > 0.0)):
					tangent = -tangent
				drive = (tangent+offset.normalized()*.45).normalized()
	return drive


func _toward(c: Cradle, at: Vector3, near: float) -> Vector3:
	var d := at-c.hero.position; d.y=0
	return Vector3.ZERO if d.length()<near else _around(c,d)


func _swing(c: Cradle) -> void:
	if c.strike_left==0 and c.dash_left==0: _press(&"attack")


func _sidestep(c: Cradle, lane: Vector3) -> Vector3:
	# A dash across the lane, never along it; the stick holds that side while the press lands.
	var side := lane.cross(Vector3.UP).normalized()
	if side.dot(Cradle.Field.ACROSS_N)<0: side=-side
	if c.dash_left==0 and c.dash_cooldown==0:
		_press(&"dash"); return side
	return Vector3.ZERO


## Plays the three machine beats and the dog fight with the same inputs a player has.
func _fight(c: Cradle) -> Vector3:
	var t = c.trial; var k = c.pack
	var chief = c.chief
	if chief.active():
		match chief.phase:
			chief.Phase.APPROACH, chief.Phase.FALL, chief.Phase.REWARD:
				return Vector3.ZERO
			chief.Phase.WARN:
				if chief.age > .13 and c.dash_left==0 and c.dash_cooldown==0:
					var side: Vector3 = chief.direction.cross(Vector3.UP).normalized()
					var score := -INF
					var best := side
					for candidate: Vector3 in [side, -side]:
						var at := c.hero.position + candidate * 2.5
						at.x=clampf(at.x,37.0,46.4)
						at.z=clampf(at.z,-3.3-maxf(at.x-33.0,0.0)*.30,3.45)
						at=c.stage.wall_move(c.hero.position,at,c.HUMAN_RADIUS)
						var gap: float = chief._lane_distance(chief.flat(at))
						if gap>score: score=gap; best=candidate
					_press(&"dash")
					return best
				return Vector3.ZERO
			chief.Phase.CHARGE: return Vector3.ZERO
			chief.Phase.RECOVER:
				if not chief.evaded or chief.window_hits>=2: return Vector3.ZERO
				var gap: Vector3 = chief.dog.global_position-c.hero.position; gap.y=0
				if gap.length()<2.35: _swing(c); return Vector3.ZERO
				return _toward(c,chief.dog.global_position,2.27)
			chief.Phase.LOOT:
				var gap: Vector3 = chief.reward_at-c.hero.position; gap.y=0
				if gap.length()<1.5: _press(&"interact"); return Vector3.ZERO
				return _toward(c,chief.reward_at,1.4)

	if k.beat!=k.Beat.OFF and k.beat!=k.Beat.CLEAR:
		var rock: Vector3 = k.to_global(k.ROCK); var dog: Vector3 = k.dogs[0].global_position
		match k.beat:
			k.Beat.LEAD, k.Beat.FLANK_HIT: return Vector3.ZERO
			k.Beat.CIRCLE:
				var guard: Vector3 = ((k.to_global(k.dogs[0].position)-rock)).normalized()
				var across := guard.cross(Vector3.UP).normalized()
				return _toward(c,rock+guard*2.35+across*1.45,.20)
			k.Beat.WARN:
				if k.age > .12: return _sidestep(c,k.direction)
				return Vector3.ZERO
			k.Beat.CHARGE: return Vector3.ZERO
			k.Beat.RECOVER:
				var gap := dog-c.hero.position; gap.y=0
				if gap.length()<1.52: _swing(c); return Vector3.ZERO
				return _toward(c,dog,1.40)
			k.Beat.BLOCK:
				# Stand on the line between the second dog and Lina, then take one step at the dog.
				var flank: Vector3 = k.dogs[1].global_position
				var to_lina := rock-flank; to_lina.y=0; to_lina=to_lina.normalized()
				return -to_lina if k.guarding else _toward(c,flank+to_lina*1.78,.14)
		return _toward(c,rock,.5)
	match t.beat:
		t.Beat.READY, t.Beat.RUSH:
			# Optional QA case: hold still through two telegraphs/rushes to
			# capture the real collision response, not a scripted pose.
			if miss_first_charge and t.practice and not missed_charge:
				if t.practice_received_hits < 2:
					return _toward(c,t.to_global(Vector3(-2.10,0,1.65)),.16)
				missed_charge = true
			if t.age>.12:
				if not t.practice: return _sidestep(c,t.line)
				var side: Vector3 = t.line.cross(Vector3.UP).normalized()
				var best := Vector3.ZERO
				var best_gap := -1.0
				for direction: Vector3 in [side,-side]:
					var dest := c.hero.position+direction*3.0
					dest.x = minf(dest.x,c.TRIAL_EDGE)
					dest.z = clampf(dest.z,-3.0,2.95)
					dest = c.stage.wall_move(c.hero.position,t.clip_player(c.hero.position,dest),c.HUMAN_RADIUS)
					var local := t.to_local(dest)
					var gap := local.distance_to(Geometry3D.get_closest_point_to_segment(local,t.start,t.end))
					if gap>best_gap:
						best_gap=gap; best=direction
				if c.dash_left==0 and c.dash_cooldown==0 and not t.dodged and best_gap>1.05:
					_press(&"dash"); return best
				if miss_first_charge and t.beat==t.Beat.READY and best_gap<=1.05:
					return _toward(c,t.to_global(Vector3(-1.85,0,1.25)),.18)
			return Vector3.ZERO
		t.Beat.BACK:
			var pad: Vector3 = t.art.carrier.global_position if t.practice else t.art.pad.global_position
			var gap := pad-c.hero.position; gap.y=0
			if t.practice and (-gap).normalized().dot(t.global_basis * t.line) > 0.15:
				return _toward(c, pad - (t.global_basis * t.line) * 1.60, .20)
			if gap.length()<(1.78 if t.practice else 1.2): _swing(c); return Vector3.ZERO
			return _toward(c,pad,1.70 if t.practice else 1.0)
		t.Beat.RETURN:
			if t.practice:
				var p: Vector3 = t.to_local(c.hero.position)
				var home: Vector3 = t._home()
				var carrier: Vector3 = t.art.carrier.position
				var nearest := Geometry3D.get_closest_point_to_segment(p,carrier,home)
				if p.distance_to(nearest) < t.BODY_GAP + .35:
					var away := (p-nearest).normalized()
					if away.is_zero_approx(): away = t.line.cross(Vector3.UP).normalized()
					return _around(c,away*2.0)
				return _toward(c,t.to_global(Vector3(0.2,0,0.0)),.3)
			return Vector3.ZERO
		t.Beat.SET_ARM:
			if t.practice:
				return _toward(c,t.to_global(Vector3(-1.9,0,-1.1)),.20)
			return Vector3.ZERO
		t.Beat.WIND, t.Beat.SWEEP:
			if t.beat==t.Beat.SWEEP or t.age>.45:
				if t.practice:
					if c.dash_left==0 and c.dash_cooldown==0 and not t.dodged:
						var radial: Vector3 = t.to_local(c.hero.position).slide(Vector3.UP).normalized()
						var best := radial
						var distance := -1.0
						for angle: float in [0.0,.35,-.35,.70,-.70,1.05,-1.05,1.40,-1.40]:
							var direction := radial.rotated(Vector3.UP,angle)
							var dest := c.hero.position+direction*float(c.blade.dash_distance_m)
							dest.x = minf(dest.x,c.TRIAL_EDGE)
							dest.z = clampf(dest.z,-3.0,2.95)
							dest = c.stage.wall_move(c.hero.position,t.clip_player(c.hero.position,dest),c.HUMAN_RADIUS)
							dest = t.clip_player(c.hero.position,dest)
							var reach: float = t.to_local(dest).length()
							if reach>distance:
								distance=reach; best=direction
						_press(&"dash")
						return best
					return Vector3.ZERO
				return _sidestep(c,Vector3(sin(t.arm_aim),0,cos(t.arm_aim)))
			return Vector3.ZERO
		t.Beat.SPIN:
			var pin: Vector3 = t.art.pin.global_position
			var gap := pin-c.hero.position; gap.y=0
			if c.target=="wedge" and gap.length()<1.4 and t.pin_open and c.strike_left==0 and c.crosscut_cd<=0.0: _press(&"special_1")
			return _toward(c,pin,1.1)
		t.Beat.LAST_ARM:
			var core: Vector3 = t.art.core.global_position
			var gap := core-c.hero.position; gap.y=0
			if gap.length()<1.2 and t.armed: _swing(c)
			return _toward(c,core,.9)
	return Vector3.ZERO


func step(c: Cradle) -> void:
	var drive := Vector3.ZERO
	if c.gate_raid.active:
		if not c.gate_raid.dogs.is_empty():
			var dog: Vector3 = c.gate_raid.aim()
			drive = _toward(c, dog, 1.55)
			if drive.is_zero_approx():
				_press(&"special_1")
				_swing(c)
	elif c.target == "growth":
		if c.growth.choices.visible:
			_press(&"ui_accept")
		elif is_instance_valid(c.growth.wolf):
			var dog: Vector3 = c.growth.wolf.position
			drive = _toward(c, dog, 1.50)
			if c.growth.card_index >= 0 and drive.is_zero_approx():
				_press(&"special_1")
			if drive.is_zero_approx() and c.growth.card_index < 0:
				_swing(c)
		elif c.growth.camp_wait:
			drive = _toward(c,c.growth.approach(),.12 if c.growth.camp == 1 else .30)
	elif c.mode=="encounter" or (c.mode=="shout" and c.trial.beat!=c.Trial.Beat.OFF):
		drive=_fight(c)
	elif c.mode in ["walk","use","strike","encounter"]:
		var goal := c.stage.mark(c.target)
		var d := goal-c.hero.position; d.y=0
		if c.target=="pad_near" and not missed:
			_press(&"attack"); missed=true
		elif d.length()>(.60 if c.mode=="walk" else 1.04):
			drive=_around(c,d)
		elif c.age>.45 and c.strike_left==0 and c.dash_left==0:
			if c.mode=="use": _press(&"interact")
			elif c.mode=="strike": _press(&"attack")
	self.drive(Vector2(drive.dot(Cradle.Field.ACROSS_N),drive.dot(Cradle.Field.DOWN_N)))

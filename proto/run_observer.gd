extends RefCounted

# A local browser playtest can subscribe to snapshots. The game accepts no
# commands through this interface; playtest input uses the normal keyboard.
var receiver: JavaScriptObject
var events: Array = []
var remaining := 0.0


func start() -> void:
	if not OS.has_feature("web"):
		return
	if JavaScriptBridge.eval("['localhost','127.0.0.1','[::1]'].includes(location.hostname) && new URLSearchParams(location.search).has('observe') && typeof window.onAct1Frame === 'function'"):
		receiver = JavaScriptBridge.get_interface("window")


func event(elapsed: float, kind: String, id: String) -> void:
	if receiver != null:
		events.append([snappedf(elapsed,0.01),kind,id])
		remaining = 0


func step(delta: float, game) -> void:
	if receiver == null:
		return
	remaining -= delta
	if remaining <= 0:
		publish(game)
		remaining = 0.045


func publish(game) -> void:
	if receiver == null:
		return
	var threats: Array = []
	for e in game.pack:
		var vel: Vector3 = e.position.direction_to(game.hero.position) * (3.4 if e.kind != "part" else 0.0)
		if not game.bosses.owns(e):
			vel = e.position.direction_to(game.hero.position)*float(e.stats.move_speed_mps)
			if e.mood == game.enemies.Mood.DASH:
				vel = e.line*float(e.stats.dash_speed_mps)
			elif e.mood == game.enemies.Mood.WARN or e.mood == game.enemies.Mood.REST:
				vel = Vector3.ZERO
		threats.append([e.position.x,e.position.z,e.kind,e.radius,vel.x,vel.z])
	for bolt in game.enemies.bolts:
		threats.append([bolt.position.x,bolt.position.z,"projectile",0.20,bolt.velocity.x,bolt.velocity.z])
	var drops: Array = []
	for g in game.field.gems:
		drops.append([g.point.x,g.point.z,g.value])
	var options: Array = []
	for c in game.choices:
		options.append(c.id)
	var frame := {"mode":int(game.mode),"visiting":game.visiting,"stage":game.expedition_stage,"target":game.expedition_target,"day":game.day,"phase":game.day_phase,"wardstone":game.camp.hp,"elapsed":game.elapsed,"rate":game.time_rate,"hp":game.hp,
		"hero":[game.hero.position.x,game.hero.position.z],"level":game.level,"levels":game.levels,
		"speed":float(game.defaults.move_speed_mps)*(1.0+game.stat("move_speed_multiplier_add"))*game.slow_multiplier,
		"choices":options,"mobs":threats,"gems":drops,"boss":game.bosses.status(),
		"events":events,"materials":game.inventory,"kills":game.kills,"max_hp":game.max_hp,"permanent":game.permanent,
		"weapon_effects":game.weapon_effects,"rerolls":game.free_rerolls,"revives":game.revives_left}
	receiver.onAct1Frame(JSON.stringify(frame))

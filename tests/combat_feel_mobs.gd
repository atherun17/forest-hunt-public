extends SceneTree

const Enemies := preload("res://enemies.gd")
const FieldMap := preload("res://field_map.gd")
const STEP := .01
const KINDS := ["charging_stag", "horn_boar", "briar_wolf"]
const DAMAGES := [8.0, 10.0, 12.0]
const CUES := ["cry_deer", "cry_boar", "cry_wolf"]

class CampTarget extends Node3D:
	var damage := 0.0

	func center() -> Vector3:
		return position

	func is_down() -> bool:
		return false

	func push_out(point: Vector3, _radius: float) -> Vector3:
		return point

	func take_damage(amount: float, _origin: Vector3, _raid_wave := 0) -> void:
		damage += amount


class Field extends Node3D:
	signal combat_cue(id: String)
	var enemies := Enemies.new()
	var hero := Node3D.new()
	var rng := RandomNumberGenerator.new()
	var camp: CampTarget
	var pack: Array = []
	var elapsed := 0.0
	var damage: Array[float] = []
	var cues: Array[String] = []
	var slows := 0
	var enemies_data := read_table("enemies")

	static func read_table(name: String) -> Dictionary:
		return JSON.parse_string(FileAccess.get_file_as_string("res://data/%s.json" % name))

	func _ready() -> void:
		rng.seed = 22
		add_child(hero)
		add_child(enemies)
		combat_cue.connect(func(id: String): cues.append(id))
		enemies.start(self)
		for foe in pack:
			foe.free()
		pack.clear()
		enemies.segments.clear()
		enemies.elites.clear()
		enemies.rushes.clear()

	func take_damage(amount: float, _attacker = null) -> void:
		damage.append(amount)

	func apply_slow(_multiplier: float, _seconds: float) -> void:
		slows += 1

	func add_shadow(foe: Node3D, _size: Vector3) -> void:
		foe.add_child(Node3D.new())

	func spawn(kind: String, offset: Vector3) -> Enemies.Foe:
		return enemies._spawn(self, kind, false, hero.position + offset)

	func ticks(count: int) -> void:
		for i in count:
			elapsed += STEP
			enemies.step(STEP, self)


var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func field() -> Field:
	var game := Field.new()
	root.add_child(game)
	return game


func check_melee() -> void:
	for i in KINDS.size():
		var kind: String = KINDS[i]
		var game := field()
		var foe := game.spawn(kind, Vector3.ZERO)
		foe.mood = Enemies.Mood.REST
		foe.windup_left = .03
		game.ticks(3)
		check(game.damage.is_empty() and foe.stats.contact_damage == 0, kind + " overlapping bodies deal no passive damage")
		foe.position = Vector3.RIGHT * .99
		game.ticks(1)
		var start := foe.position
		check(foe.mood == Enemies.Mood.WARN and foe.melee_attack and is_equal_approx(foe.windup_left, .50), kind + " enters a 0.5 s melee warning inside 1 m")
		check(game.cues == [CUES[i]] and foe.lane.is_visible_in_tree() and foe.lane.mesh == game.enemies.melee_mesh, kind + " emits one cry and shows the melee marker")
		check(foe.body.position.dot(foe.line) < -.17 and foe.body.scale.y < foe.base_scale.y, kind + " body pulls back and crouches on warning")
		game.ticks(49)
		check(game.damage.is_empty() and foe.position.is_equal_approx(start) and foe.mood == Enemies.Mood.WARN, kind + " holds position and cannot hit during warning")
		game.ticks(1)
		check(foe.mood == Enemies.Mood.ACTIVE and is_equal_approx(foe.active_left, .18) and foe.lane.visible, kind + " keeps its warning in the 0.18 s active window")
		game.hero.position = start - Vector3.RIGHT * 1.21
		game.ticks(4)
		check(game.damage.is_empty(), kind + " misses at 1.21 m during the active window")
		game.hero.position = start - Vector3.RIGHT * 1.19
		game.ticks(13)
		check(game.damage == [DAMAGES[i]] and foe.mood == Enemies.Mood.ACTIVE, kind + " hits once at 1.19 m during the active window")
		game.ticks(1)
		check(foe.mood == Enemies.Mood.REST and is_equal_approx(foe.windup_left, .65) and game.damage.size() == 1, kind + " recovers for 0.65 s after exactly one hit")
		check(foe.lane.visible and is_zero_approx(foe.active_left), kind + " draws the warning on the final hit tick")
		game.ticks(1)
		check(not foe.lane.visible, kind + " clears its warning on the first recovery tick")
		game.ticks(63)
		check(foe.mood == Enemies.Mood.REST and foe.position.is_equal_approx(start), kind + " remains stationary through recovery")
		game.ticks(1)
		check(foe.mood == Enemies.Mood.CHASE, kind + " leaves recovery on time")
		game.free()

	var game := field()
	game.enemies.combat.melee_warning_sec = .1
	var foe := game.spawn("charging_stag", Vector3.RIGHT)
	game.ticks(1)
	check(foe.mood == Enemies.Mood.WARN and is_equal_approx(foe.windup_left, .45), "altered warning obeys the 0.45 s floor at 1 m")
	game.hero.position = Vector3.RIGHT * 1.9
	game.ticks(63)
	check(game.damage.is_empty() and foe.mood == Enemies.Mood.REST, "stepping behind a locked warning avoids melee damage")
	game.free()


func check_spore_edge() -> void:
	var game := field()
	var boar := game.spawn("horn_boar", Vector3.RIGHT * 2.0)
	game.ticks(1)
	var radius := float(boar.stats.spore_radius_m) + Enemies.HERO_RADIUS
	check(boar.mood == Enemies.Mood.WARN and is_equal_approx(boar.lane.scale.x, radius), "spore paint covers the full hero hit radius")
	game.hero.position = boar.position - Vector3.RIGHT * (radius + .01)
	game.ticks(ceili(boar.windup_left / STEP))
	check(boar.mood == Enemies.Mood.ACTIVE and boar.lane.visible, "spore paint stays through activation")
	game.ticks(17)
	check(game.damage.is_empty() and boar.lane.visible, "just beyond the spores is safe through the active window")
	game.hero.position = boar.position - Vector3.RIGHT * (radius - .01)
	game.ticks(1)
	check(game.damage.size() == 1 and game.slows == 1 and boar.lane.visible, "the last spore hit still has its warning")
	game.ticks(1)
	check(not boar.lane.visible and game.damage.size() == 1, "spore paint clears without a second hit")
	game.free()


func check_crowd() -> void:
	var game := field()
	var deer := game.spawn("charging_stag", Vector3.RIGHT * 3.4)
	var wolf := game.spawn("briar_wolf", Vector3.LEFT * 3.4)
	var queued := game.spawn("charging_stag", Vector3.BACK * 2.3)
	var boar := game.spawn("horn_boar", Vector3.FORWARD * 1.8)
	var orbit := game.spawn("horn_boar", Vector3(1.3, 0, 1.3))
	var from := orbit.position
	var queued_from := queued.position
	game.ticks(1)
	check(deer.mood == Enemies.Mood.WARN and wolf.mood == Enemies.Mood.WARN and not deer.melee_attack and not wolf.melee_attack, "two common charges reserve a lane")
	check(queued.mood == Enemies.Mood.CHASE and boar.mood == Enemies.Mood.WARN and not boar.melee_attack and orbit.mood == Enemies.Mood.CHASE, "third charger waits and a spore attack can use the remaining attack slot")
	var queued_stays_in_band := true
	var peaks := Vector2i.ZERO
	var measured := Vector2.ZERO
	for i in 280:
		var deer_before := deer.position
		var wolf_before := wolf.position
		var deer_dashing := deer.mood == Enemies.Mood.DASH
		var wolf_dashing := wolf.mood == Enemies.Mood.DASH
		game.ticks(1)
		if deer_dashing:
			measured.x = maxf(measured.x, deer_before.distance_to(deer.position) / STEP)
		if wolf_dashing:
			measured.y = maxf(measured.y, wolf_before.distance_to(wolf.position) / STEP)
		var active := 0
		var charges := 0
		for foe: Enemies.Foe in game.pack:
			if foe.mood in [Enemies.Mood.WARN, Enemies.Mood.DASH, Enemies.Mood.ACTIVE, Enemies.Mood.SLASH]:
				active += 1
				if foe.mood == Enemies.Mood.DASH or (foe.mood == Enemies.Mood.WARN and not foe.melee_attack and foe.stats.has("dash_speed_mps")):
					charges += 1
		peaks = peaks.max(Vector2i(active, charges))
		if i == 24:
			var radius := orbit.position.length()
			var queue_radius := queued.position.length()
			queued_stays_in_band = radius >= 1.5 and radius <= 2.5 and queue_radius >= 1.5 and queue_radius <= 2.5
			check(orbit.position.distance_to(from) > .25 and queued.position.distance_to(queued_from) > .30, "waiting foes move sideways while warnings hold their slots")
	check(queued_stays_in_band, "waiting motion stays in the 1.5–2.5 m band")
	check(peaks == Vector2i(3, 2), "280 real movement steps reach and respect three warning/active slots and two charge slots: %s" % peaks)
	check(absf(measured.x - 6.75) < .01 and absf(measured.y - 5.25) < .01, "charge distance per tick yields 6.75 and 5.25 m/s: %s" % measured)
	check(game.cues.count("cry_deer") >= 2, "queued deer eventually gets a turn")
	print("MOB crowd: peak attacks=%d, peak charges=%d, charge speed=%.2f/%.2f m/s" % [peaks.x, peaks.y, measured.x, measured.y])
	game.free()

	game = field()
	var front := game.spawn("charging_stag", Vector3.RIGHT * .8)
	game.spawn("charging_stag", Vector3.LEFT * 3.5)
	game.spawn("briar_wolf", Vector3.BACK * 3.5)
	var fourth := game.spawn("horn_boar", Vector3.FORWARD * 1.9)
	game.ticks(1)
	check(front.melee_attack and fourth.mood == Enemies.Mood.CHASE, "melee shares the cap with charge warnings")
	front.hp = 0.0
	front.queue_free()
	game.ticks(1)
	check(fourth.mood == Enemies.Mood.WARN, "a dead attacker frees its slot immediately")
	game.free()


func check_camp_and_named() -> void:
	var game := field()
	game.camp = CampTarget.new()
	game.add_child(game.camp)
	game.hero.position = Vector3.LEFT * 20.0
	var gap := FieldMap.CAMP_RADIUS + .48 + .1
	var raider := game.spawn("charging_stag", Vector3.RIGHT * (20.0 + gap))
	raider.goal = &"camp"
	game.ticks(1)
	check(game.camp.damage == 0.0 and raider.mood == Enemies.Mood.WARN, "contact with camp starts a warning without damage")
	game.ticks(52)
	check(game.camp.damage == 8.0 and game.damage.is_empty(), "one active bite delivers the original damage to camp")
	game.ticks(80)
	check(game.camp.damage == 8.0, "camp takes no duplicate damage during active frames and recovery")
	game.ticks(60)
	check(game.camp.damage == 16.0, "a fresh telegraphed attack can strike the camp again")
	game.free()

	game = field()
	game.camp = CampTarget.new()
	game.add_child(game.camp)
	game.hero.position = Vector3.LEFT * 20.0
	var charger := game.spawn("briar_wolf", Vector3.RIGHT * (20.0 + FieldMap.CAMP_RADIUS + .55 + 3.0))
	charger.goal = &"camp"
	game.ticks(1)
	check(charger.mood == Enemies.Mood.WARN and charger.lane.visible, "camp charger still warns from outside camp strike range")
	game.ticks(80)
	check(charger.mood == Enemies.Mood.DASH and game.camp.damage == 0.0, "camp takes no damage before the charge reaches it")
	game.ticks(60)
	check(charger.mood == Enemies.Mood.REST and game.camp.damage == 12.0 and game.damage.is_empty(), "camp charge connects once at its old damage value")
	game.free()

	game = field()
	var chief := game.spawn("horn_boar", Vector3.ZERO)
	game.enemies._elite_look(chief, 1.6)
	chief.den_chief = true
	chief.den = 1
	chief.mood = Enemies.Mood.REST
	chief.windup_left = .3
	game.ticks(1)
	check(game.damage == [10.0], "named chief still deals passive overlap damage")
	chief.position = Vector3.RIGHT * 1.8
	chief.mood = Enemies.Mood.CHASE
	game.ticks(1)
	check(not chief.melee_attack and is_equal_approx(chief.windup_left, 1.2) and game.cues == ["cry_roar"], "named chief keeps its spore warning and emits the large-foe cue")
	game.ticks(120)
	check(game.damage == [10.0, 12.0] and game.slows == 1 and chief.mood == Enemies.Mood.REST, "named spores keep damage, slow and recovery")
	game.free()


func check_sword() -> void:
	var game := field()
	var foe := game.spawn("charging_stag", Vector3.RIGHT * .9)
	game.ticks(15)
	var before := foe.position
	game.enemies.sword_impact(game, foe, Vector3.RIGHT, 0.0, 1)
	check(foe.mood == Enemies.Mood.CHASE and not foe.lane.visible and is_equal_approx(foe.stagger_left, .25), "stage one interrupts a live warning and applies 0.25 s stagger")
	game.ticks(24)
	check(game.damage.is_empty() and foe.mood == Enemies.Mood.CHASE, "stagger stops attack and voluntary movement")
	game.enemies.sword_impact(game, foe, Vector3.ZERO, 0.0, 3)
	check(is_equal_approx(foe.stagger_left, STEP), "another sword hit does not extend an in-progress stagger")
	game.ticks(1)
	check(is_equal_approx(foe.stagger_immunity, .3) and absf(foe.position.x - before.x - 1.2) < .005, "stage one travels 1.2 m and immunity begins after stagger")
	game.hero.position = foe.position + Vector3.LEFT * .9
	game.ticks(1)
	check(foe.mood == Enemies.Mood.WARN and game.cues.size() == 2, "interrupted attack starts again with a new warning")
	game.enemies.sword_impact(game, foe, Vector3.ZERO, 0.0, 2)
	check(foe.mood == Enemies.Mood.CHASE and foe.stagger_left == 0.0, "immune direct hit still interrupts warning without reapplying stagger")
	foe.mood = Enemies.Mood.REST
	foe.windup_left = .4
	game.ticks(28)
	game.enemies.sword_impact(game, foe, Vector3.ZERO, 0.0, 2)
	check(foe.stagger_left == 0.0, "still immune after 0.29 s")
	game.ticks(1)
	before = foe.position
	game.enemies.sword_impact(game, foe, Vector3.RIGHT, 0.0, 2)
	check(is_equal_approx(foe.stagger_left, .25), "stage two applies 0.25 s stagger after the 0.30 s gap")
	var recovery := foe.windup_left
	game.ticks(25)
	check(is_equal_approx(foe.windup_left, recovery) and absf(foe.position.x - before.x - 1.2) < .005, "stage two travels 1.2 m while recovery remains paused")
	game.ticks(1)
	check(is_equal_approx(foe.windup_left, recovery - STEP), "remaining recovery resumes after stagger")
	game.free()

	check_splash(false)
	check_splash(true)


func check_splash(lethal: bool) -> void:
	var game := field()
	var primary := game.spawn("charging_stag", Vector3.RIGHT)
	var behind := game.spawn("horn_boar", Vector3(2.45, 0, .2))
	var farther := game.spawn("briar_wolf", Vector3(3.2, 0, -.3))
	var front := game.spawn("horn_boar", Vector3.ZERO)
	var side := game.spawn("horn_boar", Vector3(2.45, 0, 1.12))
	var beyond := game.spawn("horn_boar", Vector3(5, 0, 0))
	var starts: Array[Vector3] = []
	for foe: Enemies.Foe in game.pack:
		foe.mood = Enemies.Mood.REST
		foe.windup_left = 5.0
		starts.append(foe.position)
	var hp := behind.hp
	if lethal:
		primary.hp = 0.0
	game.enemies.sword_impact(game, primary, Vector3.RIGHT, 0.0, 3)
	if lethal:
		game.pack.erase(primary)
		game.enemies.forget(primary)
		primary.free()
	else:
		check(is_equal_approx(primary.stagger_left, .45), "stage three applies 0.45 s stagger")
	game.ticks(45)
	check(behind.position.x - starts[1].x > 1.1 and farther.position.x - starts[2].x > .65 and behind.hp == hp, "third swing physically shoves two bodies behind primary without splash damage, lethal=%s" % lethal)
	check(front.position == starts[3] and side.position == starts[4] and beyond.position == starts[5], "front, lateral and beyond-sweep foes stay put, lethal=%s" % lethal)
	if not lethal:
		check(absf(primary.position.x - starts[0].x - 2.5) < .005 and primary.shoved == Vector3.ZERO, "third-stage primary moves 2.5 m")
	print("MOB splash: lethal=%s, trailing displacement=%.3f/%.3f m" % [lethal, behind.position.x - starts[1].x, farther.position.x - starts[2].x])
	game.free()


func run() -> void:
	check_melee()
	check_spore_edge()
	check_crowd()
	check_camp_and_named()
	check_sword()
	print("combat_feel_mobs checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

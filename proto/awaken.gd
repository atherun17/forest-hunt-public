extends RefCounted

# AWAKEN, the hero's ultimate (game.awaken). One press: a shockwave around the hero, then
# ten seconds of a faster, harder-hitting hero who glows gold. RefCounted, not Node: Node
# already has a `ready` signal. Weapons, the blade and the move code only ask the *_scale()
# helpers through game.get("awaken"), so runs without it (town, old harnesses) are unchanged.
const TOON := preload("res://toon.gdshader")
const RAGE_MAX := 100.0
const RAGE_PER_HIT := 0.75
const RAGE_PER_DAMAGE_DEALT := 0.10
const RAGE_PER_DAMAGE_TAKEN := 0.80
const DURATION := 10.0
const RADIUS := 6.0
const BASE_DAMAGE := 80.0
const LEVEL_DAMAGE := 10.0
const KNOCK_NEAR := 9.0	# recoil m/s next to the hero (~3.4 m slide), easing to KNOCK_FAR at the rim
const KNOCK_FAR := 6.0
const TRAUMA := 0.7
const HITSTOP := 0.08
const SHIELD := 0.35	# a short grace so the release is never traded for a hit
const MOVE_SCALE := 1.35
const REACH_SCALE := 1.5
const COOLDOWN_SCALE := 0.6
const DAMAGE_SCALE := 1.3
const DASH_RATE := 2.0	# the dash cooldown runs twice as fast = halved
const GOLD := Color(1.0, 0.74, 0.26)
const WAVE_SEC := 0.48
const RING_DELAYS := [0.0, 0.08, 0.17]
const RING_STRENGTH := [1.0, 0.75, 0.5]
const FLASH_SEC := 0.26
const AURA_RADIUS := 1.35
const FX_CODE := """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;
// Flat ground decal on a 2x2 plane (UV centre = hero). Ring: a soft band from `inner` to the
// rim, white-hot at the outer edge. Aura: a warm pool with a thin ring.
uniform vec4 tint : source_color = vec4(1.0, 0.74, 0.26, 1.0);
uniform vec4 core : source_color = vec4(1.0, 0.98, 0.84, 1.0);
uniform float inner = 0.8;
uniform float strength = 1.0;
uniform bool aura = false;
void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float a;
	vec3 c;
	if (aura) {
		a = (1.0 - smoothstep(0.0, 1.0, r)) * 0.55 + smoothstep(0.62, 0.78, r) * (1.0 - smoothstep(0.80, 0.96, r)) * 0.65;
		c = mix(core.rgb, tint.rgb, smoothstep(0.0, 0.7, r));
	} else {
		a = smoothstep(inner - 0.16, inner, r) * (1.0 - smoothstep(0.93, 1.0, r));
		c = mix(tint.rgb, core.rgb, smoothstep(inner, 0.97, r));
	}
	ALBEDO = c;
	ALPHA = clamp(a * strength, 0.0, 1.0);
}
"""

var game
var rage := 0.0
var active_left := 0.0
var active_duration := DURATION
var pending := false	# a press waits for the next simulation tick (never casts while paused)
var casts := 0
var last_hits := 0	# foes caught by the latest shockwave (tests, captures)
var glow := 0.0	# hero glow alpha currently applied
var fx_time := -1.0	# seconds since the last release; < 0 = rings idle
var fx_at := Vector3.ZERO
var rings: Array[MeshInstance3D] = []
var ring_looks: Array[ShaderMaterial] = []
var flash: MeshInstance3D
var flash_look: ShaderMaterial
var aura: MeshInstance3D
var aura_look: ShaderMaterial


func bind(host) -> void:
	game = host
	var shader := Shader.new()
	shader.code = FX_CODE
	var plane := PlaneMesh.new()
	plane.size = Vector2(2, 2)
	for i in RING_DELAYS.size() + 1:
		var look := ShaderMaterial.new()
		look.shader = shader
		var disc := MeshInstance3D.new()
		disc.mesh = plane
		disc.material_override = look
		disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		disc.top_level = true
		disc.visible = false
		game.add_child(disc)
		if i < RING_DELAYS.size():
			rings.append(disc)
			ring_looks.append(look)
		else:
			flash = disc
			flash_look = look
			look.set_shader_parameter("inner", 0.0)
	aura_look = ShaderMaterial.new()
	aura_look.shader = shader
	aura_look.set_shader_parameter("aura", true)
	aura = MeshInstance3D.new()
	aura.mesh = plane
	aura.material_override = aura_look
	aura.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	aura.position = Vector3(0, 0.05, 0)
	aura.scale = Vector3(AURA_RADIUS, 1, AURA_RADIUS)
	aura.visible = false
	game.hero.add_child(aura)


func reset() -> void:
	rage = 0.0
	active_left = 0.0
	active_duration = DURATION
	casts = 0
	pending = false
	last_hits = 0
	_finish()
	_glow()
	fx_time = -1.0
	for ring in rings:
		ring.hide()
	flash.hide()


func active() -> bool:
	return active_left > 0.0


func unlock_level() -> int:
	var required := int(game.combat_rules.ultimate_unlock_level) if game else 1
	return maxi(1, required)


func unlocked() -> bool:
	return game == null or game.level >= unlock_level()


func ready() -> bool:
	return unlocked() and not active() and rage >= RAGE_MAX


func duration_ratio() -> float:
	return clampf(active_left / active_duration, 0.0, 1.0)


func restore_visuals() -> void:
	aura.visible = active()
	game.trail.set_gold(active())
	_glow()


func rage_ratio() -> float:
	return rage / RAGE_MAX


func record_dealt(hp_lost: float, multiplier := 1.0) -> void:
	if hp_lost > 0.0 and not active():
		rage = minf(RAGE_MAX, rage + (RAGE_PER_HIT + hp_lost * RAGE_PER_DAMAGE_DEALT) * multiplier)


func record_taken(hp_lost: float, multiplier := 1.0) -> void:
	if hp_lost > 0.0 and not active():
		rage = minf(RAGE_MAX, rage + hp_lost * RAGE_PER_DAMAGE_TAKEN * multiplier)


# Named boss defeat still grants a full charge as its encounter reward.
func refresh() -> void:
	rage = RAGE_MAX


func request() -> void:
	if ready() and (game == null or not game.has_method("hero_downed") or not game.hero_downed()):
		pending = true


func move_scale() -> float:
	return MOVE_SCALE if active_left > 0.0 else 1.0


func reach_scale() -> float:
	return REACH_SCALE if active_left > 0.0 else 1.0


func damage_scale() -> float:
	return DAMAGE_SCALE if active_left > 0.0 else 1.0


func cooldown_scale() -> float:
	return COOLDOWN_SCALE if active_left > 0.0 else 1.0


func dash_rate() -> float:
	return DASH_RATE if active_left > 0.0 else 1.0


# Called once per simulation tick.
func step(delta: float) -> void:
	if pending:
		pending = false
		cast()
	if active_left > 0.0:
		active_left = maxf(0.0, active_left - delta)
		if active_left == 0.0:
			_finish()
	_glow()
	_rings(delta)


func cast() -> bool:
	if game == null or not ready() or game.hero_downed():
		return false
	_release()
	rage = 0.0
	active_duration = float(game.combat_rules.ultimate_duration_sec) * maxf(0.1, 1.0 + game.stat("duration_multiplier_add"))
	active_left = active_duration
	casts += 1
	glow = 0.0
	aura.visible = true
	if game.get("trail") and game.trail.has_method("set_gold"):
		game.trail.set_gold(true)
	_glow()
	return true


# The shockwave lands before the buff starts, so its own damage is not x1.3.
func _release() -> void:
	var at: Vector3 = game.hero.position
	var damage := (BASE_DAMAGE + LEVEL_DAMAGE * float(game.level)) * (1.0 + float(game.stat("damage_multiplier_add")))
	last_hits = 0
	for enemy in game.enemies.nearby(game, at, RADIUS):
		if not is_instance_valid(enemy) or enemy.is_queued_for_deletion() or enemy.hp <= 0.0:
			continue
		var offset: Vector3 = enemy.position - at
		offset.y = 0.0
		var distance := offset.length()
		if distance > RADIUS:
			continue
		var away := offset / distance if distance > 0.01 else Vector3(sin(game.heading), 0, cos(game.heading))
		game.damage_enemy(enemy, damage, away * lerpf(KNOCK_NEAR, KNOCK_FAR, distance / RADIUS), 1.0, false, false)
		last_hits += 1
	game.rig.add_trauma(TRAUMA)
	game.add_hitstop(HITSTOP, false)
	game.invulnerable = maxf(game.invulnerable, SHIELD)
	if game.has_signal("combat_cue"):
		game.combat_cue.emit("lightning")
		game.combat_cue.emit("part_break")
	fx_at = Vector3(at.x, 0.06, at.z)
	fx_time = 0.0
	_rings(0.0)


func _finish() -> void:
	aura.visible = false
	if game.get("trail") and game.trail.has_method("set_gold"):
		game.trail.set_gold(false)


# Warm wash on the skinned hero's own toon looks (the outline passes stay ink). A flare at
# the cast, a slow breath while it lasts, a flicker in the last two seconds as the warning.
func _glow() -> void:
	var target := 0.0
	if active_left > 0.0:
		var since := active_duration - active_left
		target = 0.42 + 0.06 * sin(since * 5.0) + 0.45 * maxf(0.0, 1.0 - since / 0.6)
		if active_left < 2.0 and fmod(active_left, 0.4) < 0.14:
			target *= 0.45
		aura_look.set_shader_parameter("strength", 0.75 + 0.2 * sin(since * 5.0))
	if target == glow:
		return
	glow = target
	var motion = game.get("motion")
	if motion == null or motion.get("skin") == null:
		return
	var tint := Color(GOLD.r, GOLD.g, GOLD.b, glow)
	for palette in motion.skin.palettes:
		for look in palette.materials:
			if look.shader == TOON:
				look.set_shader_parameter(&"glow_color", tint)


func _rings(delta: float) -> void:
	if fx_time < 0.0:
		return
	fx_time += delta
	var busy := false
	for i in rings.size():
		var ring := rings[i]
		var t: float = fx_time - RING_DELAYS[i]
		if t < 0.0 or t >= WAVE_SEC:
			ring.visible = false
			busy = busy or t < 0.0
			continue
		busy = true
		var k := t / WAVE_SEC
		var eased := 1.0 - pow(1.0 - k, 3.0)
		var radius := lerpf(0.7, RADIUS * 1.04, eased)
		ring.position = fx_at + Vector3(0, 0.01 * i, 0)
		ring.scale = Vector3(radius, 1, radius)
		ring.visible = true
		ring_looks[i].set_shader_parameter("inner", lerpf(0.45, 0.86, k))
		ring_looks[i].set_shader_parameter("strength", float(RING_STRENGTH[i]) * pow(1.0 - k, 1.3))
	if fx_time < FLASH_SEC:
		busy = true
		var f := fx_time / FLASH_SEC
		flash.position = fx_at - Vector3(0, 0.02, 0)
		var size := RADIUS * lerpf(0.55, 1.0, 1.0 - pow(1.0 - f, 2.0))
		flash.scale = Vector3(size, 1, size)
		flash_look.set_shader_parameter("strength", 0.55 * (1.0 - f))
		flash.visible = true
	else:
		flash.visible = false
	if not busy:
		fx_time = -1.0

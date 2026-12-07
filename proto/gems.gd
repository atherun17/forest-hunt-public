extends MultiMeshInstance3D

const LIMIT := 256
const XP_TINT := Color("#79f6d4")
class Gem:
	var point: Vector3
	var value: int
	var phase: float
	var following := false
	var fast := false	# vacuum: pulled at double speed


var gems: Array[Gem] = []
var clock := 0.0
var serial := 0


func _ready() -> void:
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = _crystal()
	multimesh.instance_count = LIMIT
	multimesh.visible_instance_count = 0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _crystal() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	surface.set_material(material)
	var top := Vector3(0, 0.29, 0)
	var foot := Vector3(0, -0.22, 0)
	var upper := [Color.WHITE, Color("#ededed"), Color("#bebebe"), Color("#dddddd")]
	var lower := [Color("#858585"), Color("#797979"), Color("#9b9b9b"), Color("#b1b1b1")]
	for i in 4:
		var a := Vector3(cos(i * PI/2), 0, sin(i * PI/2)) * 0.19
		var b := Vector3(cos((i + 1) * PI/2), 0, sin((i + 1) * PI/2)) * 0.19
		for p: Vector3 in [a, b, top]:
			surface.set_color(upper[i])
			surface.add_vertex(p)
		for p: Vector3 in [a, foot, b]:
			surface.set_color(lower[i])
			surface.add_vertex(p)
	return surface.commit()


func drop(at: Vector3, amount: int) -> void:
	if gems.size() >= LIMIT:
		var closest := gems[0]
		for gem in gems:
			if gem.point.distance_squared_to(at) < closest.point.distance_squared_to(at):
				closest = gem
		closest.value += amount
		return
	var gem := Gem.new()
	gem.point = Vector3(at.x, 0.32, at.z)
	gem.value = amount
	gem.phase = serial * 2.39996
	serial += 1
	gems.append(gem)


# Pull every gem on the field to the hero at 2x speed (elite / miniboss reward).
func vacuum() -> void:
	for gem in gems:
		gem.following = true
		gem.fast = true


func checkpoint_state() -> Dictionary:
	var crystals: Array = []
	for gem in gems:
		crystals.append({"point": gem.point, "value": gem.value, "phase": gem.phase,
			"following": gem.following, "fast": gem.fast})
	return {"clock": clock, "serial": serial, "gems": crystals}


func restore_checkpoint(state: Dictionary) -> void:
	clock = state.clock
	serial = state.serial
	for saved: Dictionary in state.gems:
		var gem := Gem.new()
		gem.point = saved.point
		gem.value = saved.value
		gem.phase = saved.phase
		gem.following = saved.following
		gem.fast = saved.fast
		gems.append(gem)
	_draw_gems()


# Bigger crystal for bigger XP; single MultiMesh so it is only an instance scale.
static func size_for(value: int) -> float:
	return 1.0 + minf(1.8, sqrt(maxf(0.0, float(value) - 12.0) / 60.0))


func step(delta: float, hero: Vector3, radius: float, speed: float) -> int:
	clock += delta
	var gained := 0
	var aim := hero + Vector3.UP * 0.49
	for i in range(gems.size() - 1, -1, -1):
		var gem := gems[i]
		var offset := gem.point - aim
		if offset.length_squared() <= radius * radius:
			gem.following = true
		if gem.following:
			gem.point = gem.point.move_toward(aim, speed * (2.0 if gem.fast else 1.0) * delta)
			if gem.point.distance_squared_to(aim) < 0.13:
				gained += gem.value
				gems.remove_at(i)
	_draw_gems()
	return gained


func _draw_gems() -> void:
	for i in gems.size():
		var gem := gems[i]
		var grown := size_for(gem.value)
		var basis := Basis(Vector3.UP, clock * 1.8 + gem.phase).scaled(Vector3(grown, grown, grown))
		var point := gem.point + Vector3.UP * (sin(clock * 4.0 + gem.phase) * 0.055 + (grown - 1.0) * 0.2)
		multimesh.set_instance_transform(i, Transform3D(basis, point))
		multimesh.set_instance_color(i, XP_TINT)
	multimesh.visible_instance_count = gems.size()

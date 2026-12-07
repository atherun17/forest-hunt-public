extends RefCounted

const Geometry := preload("res://prologue/stage_geometry.gd")

const BEATS := [
	["예준","어머니, 밑에 저거 빼면 팔도 멎죠?"], ["어머니","손대지 마! 그거 빠지면 집 불이 다 나가!"],
	{"encounter":"core"}, ["어머니","너 아까 손 짚었지? 손 좀 보……."], {"hold":"blackout","seconds":2.45}
]

const LAST_SHOUT := 4


# Apply the changes since the previous entrance without replaying its dialogue or combat.
static func restore_entrance(c) -> void:
	c.place_hero("wedge", Vector2(.96, .056), Vector2(-.413, .911))
	c.stage.lina.rotation.y = -1.28
	c.trial.start_overload()
	c.trial.step(.87, false)
	c.trial.fallen_angle = PI
	c.trial.beat = c.Trial.Beat.LAST_ARM
	c.trial.spin_age = 10.7
	c.trial.step(.4, false)
	c.vfx.play_cue(&"overload")
	c.vfx._process(1.2)
	c.vfx.play_cue(&"barrier_hit")
	c.vfx.play_cue(&"wedge_broken")
	c.happened["wedge"] = true
	if c.start_chapter == 6:
		c.cradle_audio.cue("overload")


static func enter_cue(stage: Geometry, id: String) -> void:
	match id:
		"blackout":
			stage.powered.hide(); stage.room.powered = false; stage.partitions_up = false
			stage.create_tween().tween_property(stage.barrier,"position:y",-1.4,.55)
			stage.lamp.light_energy = .12
			stage.env.ambient_light_energy = .17
			stage.lamp.light_color = Color("f7b58c")
			stage.create_tween().tween_property(stage.gate, "rotation:y", .21, .20).set_delay(1.12)

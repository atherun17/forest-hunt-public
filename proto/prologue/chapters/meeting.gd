extends RefCounted

const Geometry := preload("res://prologue/stage_geometry.gd")

const BEATS := [
	["리나","아야! 안에 누구 없어요? 문 좀 열어 줘요!"],
	["예준","어머니, 사람이죠?"], ["어머니","기다려! 문에서 좀 떨어져 봐!"],
	{"use":"handle"}, {"hold":"first_meeting","seconds":1.8},
	["리나","휴, 살았다. 고마워요."], ["예준","저게 쫓아왔어요?"],
	["리나","일부러 유인한 거거든요?"], ["예준","일부러요?"],
	["리나","어디까지 따라오나 본 거죠. 발만 안 미끄러졌어도……."],
	["예준","와. 전 보자마자 문부터 닫았는데."]
]

const LAST_SHOUT := -1
const DOOR_OPEN_SECONDS := .58


# Apply the changes since the previous entrance without replaying its dialogue or combat.
static func restore_entrance(c) -> void:
	c.stage.pad.position = c.stage.mark("pad_far")
	c.stage.steel.hide()
	c._arm(true)
	c.place_hero("sunlight", Vector2(-.35, .64), Vector2(.47, -.88))


static func enter_cue(stage: Geometry, id: String) -> void:
	match id:
		"handle":
			stage.create_tween().tween_property(stage.rear_door, "rotation:y", 1.18, DOOR_OPEN_SECONDS)
		"first_meeting":
			stage.rear_door.rotation.y = 1.18
			stage.lina.position = stage.mark("sunlight")+Vector3(-.32,0,.8)
			stage.lina.rotation.y = 1.0
			stage.lina.show()
		"sword_drop":
			stage.create_tween().tween_property(stage.rear_door,"rotation:y",0.0,.7).set_delay(.55)


static func show_meeting(c) -> void:
	c.hero.position = c.stage.mark("sunlight") + Vector3(.85, 0, .75)
	c.facing = c.hero.position.direction_to(c.stage.lina.position)
	c.figure.rotation.y = atan2(c.facing.x, c.facing.z)
	c.stage.lina.rotation.y = atan2(-c.facing.x, -c.facing.z)
	if c.stage.lina_motion:
		c.stage.lina_motion.set_physics_process(false)
	c.presentation.show_still(load(c.STILL) if ResourceLoader.exists(c.STILL) else null)

extends RefCounted

const Geometry := preload("res://prologue/stage_geometry.gd")

const BEATS := [
	["예준","……어머니?"], {"walk":"wrist"}, {"hold":"bracelet","seconds":0.8},
	["어머니","손바닥은? 좀 펴 봐. 많이 까졌니?"], ["예준","여기 계셨어요?"],
	["어머니","귀는 멀쩡하잖아. 손이 어떠냐고."], ["예준","좀 따가워요."], ["리나","아줌마? 이젠 거기예요?"],
	["어머니","아가씨는 문 열어 달라더니 왜 아직 거기 있어요?"], ["예준","저 나갈래요. 어머니도 같이요."], {"use":"outer_door"}
]

const LAST_SHOUT := -1


# Apply the changes since the previous entrance without replaying its dialogue or combat.
static func restore_entrance(c) -> void:
	c.place_hero("wedge", Vector2(.96, .056), Vector2(-.718, .696))
	c.trial.beat = c.Trial.Beat.CUT
	c.trial.age = 0
	c.trial.step(.55, false)
	c.vfx.play_cue(&"core_freed")
	c.vfx.play_cue(&"blackout")
	c.stage.enter_cue("blackout")
	c.cradle_audio.cue("blackout", true)
	c.happened["core"] = true


static func enter_cue(stage: Geometry, id: String) -> void:
	match id:
		"outer_door":
			stage.create_tween().tween_property(stage.gate,"rotation:y",1.45,.55)

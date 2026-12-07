extends RefCounted

const BEATS := [
	{"walk":"partition"}, ["어머니","잠깐! 밖에서도 적이 한 대 맞고 물러나 줄 것 같니? 한 번 더 해."],
	["예준","또요? 다 피했잖아요."], ["어머니","두 팔 다 펴! 이번엔 쉬지 말고 돌려!"],
	{"cue":"overload"}, ["리나","아줌마! 여기도 사람이 있어요!"], ["어머니","멈춰!"],
	["어머니","너 말고! 기계야, 멈추라고!!"], ["리나","팔 접히는 데요! 하얀 쐐기 튀어나오면 그걸 쳐요!"], {"encounter":"wedge"}
]

const LAST_SHOUT := 9


# Apply the changes since the previous entrance without replaying its dialogue or combat.
static func restore_entrance(c) -> void:
	c.stage.enter_cue("partition")
	c.place_hero("partition", Vector2(-4.40, -2.00), Vector2(-.282, .959))
	c.place_lina("outer_door", Vector2(-.40, .55), -1.87)
	c.trial.hero = c.hero
	c.trial.beat = c.Trial.Beat.PASSED
	c.trial.art.carrier.position = c.Trial.HOME
	c.trial.art.carrier.rotation.y = 1.72
	c.trial.art.pad.rotation.x = -.37
	c.trial.art.arms[0].rotation = Vector3(-.06, 2.82, 0)
	c.trial.art.pose_arms()
	c.happened["trial"] = true

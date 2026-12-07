extends RefCounted

const BEATS := [
	["리나","이거 돌 맞아요? 속이 다 환하네."], ["어머니","아가씨, 손 좀 떼요. 벽에 흙 묻잖아요."],
	["리나","누구세요? 어디서 말씀하시는 거예요?"], ["예준","우리 어머니요."],
	["어머니","넌 이리 와 봐. 옷깃에도 다 묻었네."], ["리나","다른 문은 어디예요?"],
	["예준","저 아치 너머요. 또 숲에 가요?"], ["리나","위쪽 길에 보르그 자국이 있나 봐야 돼요. 내일 우리 마을 사람들이 거길 쓰거든요."],
	["예준","저도 같이 가요. 들개쯤은 제가 다 쫓아 줄게요."], ["리나","그 옷 입고요? 짐만 늘어요. 난 해 지기 전에 브렌트로 돌아가야 돼요."],
	["예준","그럼 문까지만 데려다줄게요."], ["리나","……고마워요. 전 리나예요. 그쪽은요?"],
	["예준","예준이요."], {"use":"dropped_sword"}, {"walk":"arch"}
]

const LAST_SHOUT := -1


# Apply the changes since the previous entrance without replaying its dialogue or combat.
static func restore_entrance(c) -> void:
	c.stage.enter_cue("first_meeting")
	c.stage.rear_door.rotation.y = 0
	c.place_hero("sunlight", Vector2(.85, .75), Vector2(-1, .043))
	c.place_lina("sunlight", Vector2(-.32, .8), 1.61)
	c._arm(false)
	# The blade lies flat where it fell out of the hand at the end of the still.
	var landing: Vector3 = c.hero.position + Vector3(.66, .06, .61)
	c.stage.drop_end = c.stage.floor_sword_pose(landing)
	c.stage.steel.transform = c.stage.drop_end
	c.stage.drop_age = c.stage.DROP_TIME
	c.stage.steel.show()


static func spoken_name(line: String, player_name: String) -> String:
	if line != "예준이요.":
		return line
	var cp := player_name.unicode_at(player_name.length() - 1)
	var ends_in_vowel := cp >= 0xac00 and cp <= 0xd7a3 and (cp - 0xac00) % 28 == 0
	return player_name + ("요." if ends_in_vowel else "이요.")

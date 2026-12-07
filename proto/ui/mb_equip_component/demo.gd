extends Control

const Component := preload("res://ui/mb_equip_component/equip_component.gd")
@onready var component: Component = $Margin/Equip


func _ready() -> void:
	component.slot_selected.connect(_on_selected)
	component.display(make_data(4))


func make_data(count: int) -> Dictionary:
	var artifacts: Array[String] = ["숯빛 고리", "수호석", "빈 칸", "빈 칸"]
	artifacts.resize(count)
	for index in range(4, count):
		artifacts[index] = "빈 칸 %d" % (index + 1)
	return {
		"weapon": {"name": "한손검", "tags": ["베기", "빈 칸"]},
		"cards": [
			{"name": "초승달 베기", "tags": ["잔불", "빈 칸"]},
			{"name": "수호 자세", "tags": ["철벽", "빈 칸"]},
			{"name": "반격 일섬", "tags": ["빈 칸", "빈 칸"]},
			{"name": "가시 덫", "tags": ["속박", "빈 칸"]},
		],
		"artifacts": artifacts,
		"granted_tags": ["평타에 불씨 · 숯빛 고리", "수호 자세에 끈기 · 수호석"],
		"preview": "장착 칸을 누르면 바뀌는 효과를 확인할 수 있습니다.",
		"rejection": "",
	}


func _on_selected(group: String, index: int) -> void:
	if group == "artifact":
		component.set_feedback("아티팩트 %d번 칸 · 보호막 지속 2초 → 3초" % (index + 1),
			"이 아티팩트는 이미 장착되어 있습니다.")
	else:
		component.set_feedback("선택한 칸 %d · 재사용 대기 6초 → 5초" % (index + 1), "")

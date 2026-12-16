extends Label
## 2-3 확인용: InteractionController가 판단한 결과를 화면 위쪽에 잠깐 보여 준다.
## 예) "침대 · 짧게 터치", "책상 · 길게 누름", "빈 공간 · 짧게 터치"

@export var controller_path: NodePath
## 글자를 보여 주는 시간 (초)
@export var show_seconds: float = 1.2

var _show_id := 0


func _ready() -> void:
	visible = false
	var controller = get_node(controller_path)
	controller.furniture_tapped.connect(func(f): _show(f.get_display_name() + " · 짧게 터치"))
	controller.furniture_long_pressed.connect(func(f): _show(f.get_display_name() + " · 길게 누름"))
	controller.empty_tapped.connect(func(): _show("빈 공간 · 짧게 터치"))


func _show(message: String) -> void:
	text = message
	visible = true
	# 연달아 나오면 마지막 표시만 시간이 지나서 사라지게
	_show_id += 1
	var my_id := _show_id
	await get_tree().create_timer(show_seconds).timeout
	if my_id == _show_id:
		visible = false

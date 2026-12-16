extends Label
## 2-2 확인용: 누른 곳에 있는 가구 이름을 잠깐 보여 준다.
## 2-3에서 InteractionController(터치 구분)가 생기면 이 파일은 지운다.

@export var picker_path: NodePath
## 이름을 보여 주는 시간 (초)
@export var show_seconds: float = 1.2

@onready var _picker = get_node(picker_path)

var _show_id := 0


func _ready() -> void:
	visible = false


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventScreenTouch):
		return
	var touch := event as InputEventScreenTouch
	if not touch.pressed:
		return

	var furniture = _picker.pick(touch.position)
	if furniture == null:
		text = "빈 공간"
	else:
		text = furniture.get_display_name()
	visible = true

	# 연달아 누르면 마지막 표시만 시간이 지나서 사라지게
	_show_id += 1
	var my_id := _show_id
	await get_tree().create_timer(show_seconds).timeout
	if my_id == _show_id:
		visible = false

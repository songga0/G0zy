extends Label
## 확인용: InteractionController가 판단한 결과를 화면 위쪽에 잠깐 보여 준다.

@export var controller_path: NodePath
@export var edit_bar_path: NodePath
@export var placement_path: NodePath
## 글자를 보여 주는 시간 (초)
@export var show_seconds: float = 1.4

var _show_id := 0


func _ready() -> void:
	visible = false
	var c = get_node(controller_path)
	c.furniture_tapped.connect(func(f): _show(f.get_display_name() + " · 짧게 터치 (생활 기능 자리)"))
	c.edit_started.connect(func(f): _show(f.get_display_name() + " 편집 시작"))
	c.selection_switched.connect(func(f): _show(f.get_display_name() + "(으)로 선택 변경"))
	c.edit_ended.connect(func(): _show("편집 종료"))
	c.tap_ignored.connect(func(_f): _show("편집 중 · 다른 가구는 길게 눌러 선택"))
	var bar = get_node_or_null(edit_bar_path)
	if bar != null:
		bar.delete_pressed.connect(func(): _show("삭제는 4-3에서 만들어요"))
		bar.add_pressed.connect(func(): _show("가구 추가는 4-4에서 만들어요"))
	var placement = get_node_or_null(placement_path)
	if placement != null:
		placement.rotate_blocked.connect(func(_f): _show("돌리면 다른 가구와 겹쳐요"))


func _show(message: String) -> void:
	text = message
	visible = true
	# 연달아 나오면 마지막 표시만 시간이 지나서 사라지게
	_show_id += 1
	var my_id := _show_id
	await get_tree().create_timer(show_seconds).timeout
	if my_id == _show_id:
		visible = false

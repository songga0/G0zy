extends Node
## 가구 선택 상태를 관리한다.
## 3단계부터 선택한 가구의 이동·회전·삭제도 여기서 맡는다.
##
## 터치 판단은 InteractionController가 하고, 여기서는 "무엇을 해라"만 받는다.

## 선택이 바뀜. null이면 선택 해제(편집 종료)
signal selection_changed(furniture)

## 지금 편집 중인 가구. 없으면 null
var selected = null


func select(furniture) -> void:
	if furniture == selected:
		return
	if selected != null:
		selected.set_selected(false)   # 이전 가구는 내려놓기
	selected = furniture
	if selected != null:
		selected.set_selected(true)
	selection_changed.emit(selected)


func deselect() -> void:
	select(null)


func is_editing() -> bool:
	return selected != null

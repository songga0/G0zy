extends Node
## 모든 터치 입력을 한곳에서 받아서 "어떤 동작인지" 판단하고,
## 카메라와 가구 쪽에 일을 나눠 준다.
##
## 두 가지 축으로 상태를 관리한다.
##   모드   : 구경 / 편집(선택된 가구 있음)  → 여러 손동작에 걸쳐 유지
##   손동작 : 대기 / 누르는 중 / 길게 누름 / 가구 이동 / 회전 / 확대·축소 / 잠금
##            → 첫 손가락이 닿을 때부터 마지막 손가락이 떨어질 때까지
##
## 핵심 원칙
##   1. 무엇을 눌렀는지는 손가락이 닿는 순간 한 번만 정하고, 뗄 때까지 바꾸지 않는다.
##      (가구를 옮기다 손가락이 다른 가구 위를 지나가도 선택이 바뀌지 않는다)
##   2. 한 번 시작된 동작은 끝날 때까지 다른 동작으로 바뀌지 않는다.
##      (예외: 아직 가구를 움직이지 않았다면 두 번째 손가락이 올 때 핀치로 전환)
##   3. 핀치 후 남은 손가락은 모든 손가락이 떨어질 때까지 무시한다.
##   4. 편집 중에는 실수로 선택이 바뀌지 않게, 다른 가구는 길게 눌러야 선택이 바뀐다.

## 구경 중에 가구를 짧게 터치함 (나중에 생활 기능 실행)
signal furniture_tapped(furniture)
## 편집 시작 (구경 중 가구를 길게 누름)
signal edit_started(furniture)
## 편집 중 다른 가구를 길게 눌러 선택을 바꿈
signal selection_switched(furniture)
## 편집 종료 (빈 곳 짧게 터치 또는 완료)
signal edit_ended
## 편집 중 다른 가구를 짧게 터치함 → 선택은 그대로 (안내용)
signal tap_ignored(furniture)
## 손동작 상태가 바뀜 (화면 표시용)
signal gesture_changed(state_name: String)

@export var camera_rig_path: NodePath
@export var picker_path: NodePath
@export var placement_path: NodePath
## 이 UI 위에서 시작한 터치는 방(3D) 쪽 동작으로 처리하지 않는다
@export var edit_bar_path: NodePath
## 가구 추가 목록. 열려 있는 동안 방(3D) 조작을 막는다
@export var catalog_sheet_path: NodePath
## 개발용 시간 패널. 이 위에서 시작한 터치도 방 쪽에서 무시한다
@export var debug_panel_path: NodePath

@export_group("판단 기준")
## 이만큼 움직이면 "가만히 누른 것"이 아니라 드래그로 본다 (iPhone 논리 단위 pt)
@export var slop_pt: float = 10.0
## 이 시간 이상 움직이지 않고 누르면 길게 누르기 (초)
@export var long_press_seconds: float = 0.45
## 이 시간 안에 떼야 짧은 터치로 인정 (초)
@export var tap_max_seconds: float = 0.3
## 마우스 휠 한 칸당 확대 정도 (개발용)
@export var wheel_zoom_step: float = 0.08
## 화면 설계 기준 폭 (pt). iPhone 13 mini 세로 = 375
@export var design_width_pt: float = 375.0

enum Gesture {
	IDLE,           ## 손가락 없음
	PRESS_PENDING,  ## 손가락이 닿음. 짧은 터치 / 길게 누르기 / 드래그 판단 전
	HOLDING,        ## 가구를 잡았고 아직 움직이지 않음
	DRAGGING,       ## 가구 이동 중. 카메라·선택 변경·추가 손가락 차단
	ORBITING,       ## 한 손가락 카메라 회전
	PINCHING,       ## 두 손가락 확대·축소
	LOCKED,         ## 핀치 후 손가락이 남음. 모두 뗄 때까지 무시
}

const GESTURE_NAMES := {
	Gesture.IDLE: "대기",
	Gesture.PRESS_PENDING: "누르는 중",
	Gesture.HOLDING: "가구 잡음",
	Gesture.DRAGGING: "가구 이동",
	Gesture.ORBITING: "회전",
	Gesture.PINCHING: "확대·축소",
	Gesture.LOCKED: "잠금 (손가락 떼기 대기)",
}

## 손가락을 댄 대상의 종류
enum Target { EMPTY, SELECTED, OTHER }

@onready var _camera = get_node(camera_rig_path)
@onready var _picker = get_node(picker_path)
@onready var _placement = get_node(placement_path)
@onready var _edit_bar = get_node_or_null(edit_bar_path)
@onready var _sheet = get_node_or_null(catalog_sheet_path)
@onready var _debug_panel = get_node_or_null(debug_panel_path)

var _gesture := Gesture.IDLE
var _touches: Dictionary = {}       # 손가락 번호 -> 현재 화면 위치 (Vector2)

# 첫 손가락 (주 손가락) 정보. 손가락이 닿는 순간 정하고 뗄 때까지 유지한다.
var _primary := -1
var _press_pos := Vector2.ZERO
var _press_time := 0.0
var _press_furniture = null         # 누른 가구. 빈 공간이면 null
var _press_kind := Target.EMPTY     # 빈 공간 / 선택된 가구 / 다른 가구
var _stopped_camera := false        # 관성으로 돌던 카메라를 멈추려고 누른 터치인지

var _pinch_distance := 0.0


func _ready() -> void:
	set_process(false)
	if _edit_bar != null:
		_edit_bar.done_pressed.connect(finish_edit)
		_edit_bar.rotate_pressed.connect(_placement.rotate_selected)
		_edit_bar.delete_pressed.connect(_placement.delete_selected)
		_edit_bar.undo_pressed.connect(_placement.undo_delete)
		if _sheet != null:
			_edit_bar.add_pressed.connect(_sheet.open)
	if _sheet != null:
		_sheet.item_chosen.connect(_placement.add_from_catalog)


## 진행 중인 손동작을 모두 강제로 끝내고 처음 상태로 돌린다.
## iPhone에서 전화·알림·제어 센터·홈 이동 등으로 "손을 뗐다"는 신호가 오지 않을 때 쓴다.
## - 가구를 끌던 중이었다면 손을 뗀 것으로 처리 (겹친 자리였으면 마지막 괜찮은 자리로 복귀)
## - 짧은 터치·길게 누르기로 처리하지 않는다.
func cancel_all() -> void:
	if _gesture == Gesture.IDLE and _touches.is_empty():
		return
	print("[안전장치] 진행 중인 손동작 정리: ", GESTURE_NAMES[_gesture])
	if _gesture == Gesture.DRAGGING:
		_placement.end_drag()
	_touches.clear()
	_primary = -1
	_press_furniture = null
	set_process(false)
	_set_gesture(Gesture.IDLE)
	_camera.hold()      # 관성도 멈춘다
	_camera.release()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, \
				NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			cancel_all()


## 편집 종료 (완료 버튼, 또는 빈 곳 짧게 터치)
func finish_edit() -> void:
	if not _placement.is_editing():
		return
	_placement.deselect()
	edit_ended.emit()


func get_state_name() -> String:
	var mode := "구경"
	if _placement.is_editing():
		mode = "편집 (" + _placement.selected.get_display_name() + ")"
	return mode + " · " + GESTURE_NAMES[_gesture]


# ---------------------------------------------------------------- 입력 받기

func _unhandled_input(event: InputEvent) -> void:
	# 가구 추가 목록이 열려 있으면 방 조작은 받지 않는다.
	if _sheet != null and _sheet.is_open():
		return
	# 터치 이벤트가 기본. (Mac에서는 마우스 클릭·드래그가 터치로 변환되어 들어옴)
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.is_canceled():
			# 시스템이 터치를 가로챔 (전화, 알림 등): 손 뗀 것과 다르게 아무 동작도 실행하지 않는다.
			cancel_all()
			return
		if touch.pressed:
			# 편집 바 버튼을 누른 손가락은 추적하지 않는다. (버튼 터치가 방 바닥 터치로 새지 않게)
			if _edit_bar != null and _edit_bar.blocks_touch(touch):
				return
			if _debug_panel != null and _debug_panel.blocks_touch(touch):
				return
			_on_touch_down(touch.index, touch.position)
		else:
			_on_touch_up(touch.index)
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		_on_touch_move(drag.index, drag.position, drag.relative)
	elif event is InputEventMagnifyGesture:
		# Mac 트랙패드 핀치 (개발용)
		var mag := event as InputEventMagnifyGesture
		_set_zoom_focus(mag.position)
		_camera.zoom_by_ratio(mag.factor)
	elif event is InputEventMouseButton:
		# 마우스 휠 (개발용). iPhone에서는 발생하지 않는다.
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_set_zoom_focus(mb.position)
			_camera.zoom_step(wheel_zoom_step)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_set_zoom_focus(mb.position)
			_camera.zoom_step(-wheel_zoom_step)


func _on_touch_down(index: int, pos: Vector2) -> void:
	_touches[index] = pos

	if _gesture == Gesture.IDLE:
		# 첫 손가락: 대상을 지금 한 번만 판정한다.
		_primary = index
		_press_pos = pos
		_press_time = _now()
		_stopped_camera = _camera.is_moving()
		_camera.hold()
		# 편집 중이면 선택된 가구를 우선으로 판정 (다른 가구에 살짝 가려져도 잡히게)
		_press_furniture = _picker.pick(pos, _placement.selected)
		if _press_furniture == null:
			_press_kind = Target.EMPTY
		elif _press_furniture == _placement.selected:
			_press_kind = Target.SELECTED
		else:
			_press_kind = Target.OTHER
		_set_gesture(Gesture.PRESS_PENDING)
		set_process(true)  # 길게 누르기 시간 재기
		return

	# 두 번째 손가락: 아직 가구를 움직이지 않았다면 핀치로 전환
	if _touches.size() == 2 and _gesture in [Gesture.PRESS_PENDING, Gesture.ORBITING, Gesture.HOLDING]:
		_start_pinch()
		return
	# 그 밖의 추가 손가락(가구 이동 중, 세 번째 손가락, 잠금 중)은 무시


func _on_touch_move(index: int, pos: Vector2, relative: Vector2) -> void:
	if not _touches.has(index):
		return
	_touches[index] = pos

	match _gesture:
		Gesture.PRESS_PENDING:
			if index != _primary or pos.distance_to(_press_pos) <= _slop_px():
				return
			set_process(false)
			if _press_kind == Target.SELECTED:
				# 편집 중인 가구는 길게 누를 필요 없이 바로 끌 수 있다.
				_start_drag(pos)
			else:
				# 빈 공간이나 다른 가구 위에서 시작한 드래그는 카메라 회전
				# (가구가 많아도 방을 돌릴 수 있게)
				_set_gesture(Gesture.ORBITING)
				_camera.orbit_by(pos.x - _press_pos.x)  # 판단 전에 움직인 만큼도 반영
		Gesture.HOLDING:
			if index == _primary and pos.distance_to(_press_pos) > _slop_px():
				_start_drag(pos)
		Gesture.DRAGGING:
			if index == _primary:
				_placement.update_drag(pos)
		Gesture.ORBITING:
			if index == _primary:
				_camera.orbit_by(relative.x)
		Gesture.PINCHING:
			var d := _current_pinch_distance()
			if _pinch_distance > 1.0 and d > 1.0:
				_camera.zoom_by_ratio(d / _pinch_distance)
			_pinch_distance = d


func _on_touch_up(index: int) -> void:
	if not _touches.has(index):
		return
	_touches.erase(index)

	match _gesture:
		Gesture.PRESS_PENDING:
			if index == _primary:
				var held_for := _now() - _press_time
				if held_for <= tap_max_seconds and not _stopped_camera:
					_on_tap()
				_set_gesture(Gesture.IDLE)
		Gesture.DRAGGING:
			# 가구를 놓아도 편집 상태는 유지된다.
			if index == _primary:
				_placement.end_drag()
				_set_gesture(Gesture.IDLE)
		Gesture.HOLDING, Gesture.ORBITING:
			if index == _primary:
				_set_gesture(Gesture.IDLE)
		Gesture.PINCHING:
			# 한 손가락만 떼도 남은 손가락으로 회전하지 않게 잠근다.
			_set_gesture(Gesture.LOCKED)

	if _touches.is_empty():
		_primary = -1
		_press_furniture = null
		set_process(false)
		_set_gesture(Gesture.IDLE)
		_camera.release()


# ---------------------------------------------------------------- 길게 누르기 시간 재기

func _process(_delta: float) -> void:
	if _gesture != Gesture.PRESS_PENDING:
		set_process(false)
		return
	if _now() - _press_time < long_press_seconds:
		return
	set_process(false)

	match _press_kind:
		Target.OTHER:
			# 구경 중이면 편집 시작, 편집 중이면 이 가구로 선택 변경
			var was_editing: bool = _placement.is_editing()
			_placement.select(_press_furniture)
			_haptic_medium()
			if was_editing:
				selection_switched.emit(_press_furniture)
			else:
				edit_started.emit(_press_furniture)
			_set_gesture(Gesture.HOLDING)
		Target.SELECTED:
			_set_gesture(Gesture.HOLDING)  # 이미 선택된 가구. 그대로 잡은 상태
		Target.EMPTY:
			pass  # 빈 공간을 길게 누름: 아무 일 없음 (움직이면 회전, 떼면 끝)


# ---------------------------------------------------------------- 결과

func _on_tap() -> void:
	var editing: bool = _placement.is_editing()
	match _press_kind:
		Target.EMPTY:
			if editing:
				finish_edit()
		Target.OTHER:
			if editing:
				tap_ignored.emit(_press_furniture)   # 편집 중에는 짧은 터치로 선택이 바뀌지 않음
			else:
				furniture_tapped.emit(_press_furniture)
		Target.SELECTED:
			pass  # 편집 중인 가구를 짧게 터치: 그대로


func _start_pinch() -> void:
	set_process(false)
	_set_gesture(Gesture.PINCHING)
	_camera.hold()  # 진행 중이던 회전·관성 멈춤
	_pinch_distance = _current_pinch_distance()
	var pts := _touches.values()
	var a: Vector2 = pts[0]
	var b: Vector2 = pts[1]
	# 확대 초점은 핀치 시작할 때 한 번만 정한다.
	_set_zoom_focus((a + b) / 2.0)


## 가구 이동 시작. 처음 누른 지점을 기준으로 잡은 위치를 기억하고 바로 손가락 위치로 옮긴다.
func _start_drag(pos: Vector2) -> void:
	_set_gesture(Gesture.DRAGGING)
	_placement.begin_drag(_press_pos)
	_placement.update_drag(pos)


## 확대 초점: 편집 중이면 선택한 가구, 아니면 손가락(커서)이 가리킨 곳
func _set_zoom_focus(screen_pos: Vector2) -> void:
	if _placement.is_editing():
		_camera.set_focus_world(_placement.selected.get_center())
	else:
		_camera.set_focus_from_screen(screen_pos)


# ---------------------------------------------------------------- 도우미

func _set_gesture(g: Gesture) -> void:
	if g == _gesture:
		return
	_gesture = g
	gesture_changed.emit(GESTURE_NAMES[g])


func _current_pinch_distance() -> float:
	var pts := _touches.values()
	if pts.size() < 2:
		return 0.0
	var a: Vector2 = pts[0]
	var b: Vector2 = pts[1]
	return a.distance_to(b)


## pt 단위 기준값을 현재 화면 픽셀로. 기기마다 같은 손가락 거리로 느껴지게 한다.
func _slop_px() -> float:
	var width := get_viewport().get_visible_rect().size.x
	return slop_pt * width / design_width_pt


## 편집 진입·선택 변경 시 진동 (iPhone에서만 동작, Mac에서는 아무 일 없음)
## 나중에 iOS 네이티브 햅틱으로 바꿀 때 이 함수만 고치면 된다.
func _haptic_medium() -> void:
	Input.vibrate_handheld(30, 0.6)


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

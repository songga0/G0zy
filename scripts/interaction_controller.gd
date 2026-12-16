extends Node
## 모든 터치 입력을 한곳에서 받아서 "어떤 동작인지" 판단하고,
## 카메라와 가구 쪽에 일을 나눠 준다.
##
## 핵심 원칙
##   1. 무엇을 눌렀는지는 손가락이 닿는 순간 한 번만 정하고, 뗄 때까지 바꾸지 않는다.
##   2. 한 번 시작된 동작은 끝날 때까지 다른 동작으로 바뀌지 않는다.
##      (예외: 아직 판단 전이거나 회전 중일 때 두 번째 손가락이 오면 핀치로 전환)
##   3. 핀치 후 남은 손가락은 모든 손가락이 떨어질 때까지 무시한다.
##
## 2-3단계: 구경 모드의 터치 구분
## 2-4단계에서 편집 모드(선택·해제)를 추가한다.

## 가구를 짧게 터치함 (나중에 생활 기능 실행)
signal furniture_tapped(furniture: Node3D)
## 가구를 길게 누름 (2-4에서 편집 상태 진입)
signal furniture_long_pressed(furniture: Node3D)
## 빈 공간을 짧게 터치함 (2-4에서 편집 종료)
signal empty_tapped
## 손동작 상태가 바뀜 (화면 표시용)
signal gesture_changed(state_name: String)

@export var camera_rig_path: NodePath
@export var picker_path: NodePath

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
	HOLDING,        ## 가구를 길게 눌렀고 아직 움직이지 않음
	ORBITING,       ## 한 손가락 카메라 회전
	PINCHING,       ## 두 손가락 확대·축소
	LOCKED,         ## 핀치 후 손가락이 남음. 모두 뗄 때까지 무시
}

const GESTURE_NAMES := {
	Gesture.IDLE: "대기",
	Gesture.PRESS_PENDING: "누르는 중",
	Gesture.HOLDING: "길게 누름",
	Gesture.ORBITING: "회전",
	Gesture.PINCHING: "확대·축소",
	Gesture.LOCKED: "잠금 (손가락 떼기 대기)",
}

@onready var _camera = get_node(camera_rig_path)
@onready var _picker = get_node(picker_path)

var _gesture := Gesture.IDLE
var _touches: Dictionary = {}       # 손가락 번호 -> 현재 화면 위치 (Vector2)

# 첫 손가락 (주 손가락) 정보
var _primary := -1
var _press_pos := Vector2.ZERO
var _press_time := 0.0
var _press_target: Node3D = null    # 누른 순간 판정한 가구. 빈 공간이면 null
var _stopped_camera := false        # 관성으로 돌던 카메라를 멈추려고 누른 터치인지

var _pinch_distance := 0.0


func _ready() -> void:
	set_process(false)


func get_state_name() -> String:
	return GESTURE_NAMES[_gesture]


# ---------------------------------------------------------------- 입력 받기

func _unhandled_input(event: InputEvent) -> void:
	# 터치 이벤트가 기본. (Mac에서는 마우스 클릭·드래그가 터치로 변환되어 들어옴)
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_on_touch_down(touch.index, touch.position)
		else:
			_on_touch_up(touch.index)
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		_on_touch_move(drag.index, drag.position, drag.relative)
	elif event is InputEventMagnifyGesture:
		# Mac 트랙패드 핀치 (개발용)
		var mag := event as InputEventMagnifyGesture
		_camera.set_focus_from_screen(mag.position)
		_camera.zoom_by_ratio(mag.factor)
	elif event is InputEventMouseButton:
		# 마우스 휠 (개발용). iPhone에서는 발생하지 않는다.
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_camera.set_focus_from_screen(mb.position)
			_camera.zoom_step(wheel_zoom_step)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_camera.set_focus_from_screen(mb.position)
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
		_press_target = _picker.pick(pos)
		_set_gesture(Gesture.PRESS_PENDING)
		set_process(true)  # 길게 누르기 시간 재기
		return

	if _touches.size() == 2 and _gesture in [Gesture.PRESS_PENDING, Gesture.ORBITING, Gesture.HOLDING]:
		_start_pinch()
		return
	# 그 밖의 추가 손가락(세 번째 손가락, 잠금 중 등)은 무시


func _on_touch_move(index: int, pos: Vector2, relative: Vector2) -> void:
	if not _touches.has(index):
		return
	_touches[index] = pos

	match _gesture:
		Gesture.PRESS_PENDING:
			if index != _primary:
				return
			# 길게 누르기 전에 움직였다면, 가구 위였더라도 카메라 회전으로 본다.
			# (가구가 많아도 방을 돌릴 수 있게)
			if pos.distance_to(_press_pos) > _slop_px():
				_set_gesture(Gesture.ORBITING)
				set_process(false)
				_camera.orbit_by(pos.x - _press_pos.x)  # 판단 전에 움직인 만큼도 반영
		Gesture.ORBITING:
			if index == _primary:
				_camera.orbit_by(relative.x)
		Gesture.HOLDING:
			pass  # 3단계에서 가구 이동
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
					_on_tap(_press_target)
				_set_gesture(Gesture.IDLE)
		Gesture.HOLDING, Gesture.ORBITING:
			if index == _primary:
				_set_gesture(Gesture.IDLE)
		Gesture.PINCHING:
			# 한 손가락만 떼도 남은 손가락으로 회전하지 않게 잠근다.
			_set_gesture(Gesture.LOCKED)

	if _touches.is_empty():
		_primary = -1
		_press_target = null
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
	if _press_target != null:
		_set_gesture(Gesture.HOLDING)
		furniture_long_pressed.emit(_press_target)
	# 빈 공간을 길게 누른 경우: 아무 일도 하지 않는다. (움직이면 회전, 떼면 끝)


# ---------------------------------------------------------------- 결과

func _on_tap(target: Node3D) -> void:
	if target != null:
		furniture_tapped.emit(target)
	else:
		empty_tapped.emit()


func _start_pinch() -> void:
	set_process(false)
	_set_gesture(Gesture.PINCHING)
	_camera.hold()  # 진행 중이던 회전·관성 멈춤
	_pinch_distance = _current_pinch_distance()
	var pts := _touches.values()
	var a: Vector2 = pts[0]
	var b: Vector2 = pts[1]
	# 두 손가락 사이 지점을 확대 초점으로 (핀치 시작할 때 한 번만 정한다)
	_camera.set_focus_from_screen((a + b) / 2.0)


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


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

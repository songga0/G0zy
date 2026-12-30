extends Node
## 배터리 절약: 아무것도 움직이지 않으면 화면을 다시 그리지 않는다.
## (자동 로드로 등록되어 어디서든 RenderGovernor.xxx()로 부를 수 있다)
##
##   활동 중 : 60fps로 그림
##             - 손가락이 닿아 있음
##             - 움직이는 것이 "활동 중"을 알림 (카메라 관성 등)
##             - 입력이 있었던 뒤 IDLE_DELAY초 동안 (가구 애니메이션이 끝날 시간)
##   정지    : 화면 그리기를 끔. 화면은 마지막 모습 그대로. 입력이 오면 즉시 다시 그림
##   백그라운드 : 완전히 쉼
##
## 사용법
##   RenderGovernor.set_active("이름", true/false)  계속 움직이는 동안 켜 두고, 끝나면 끈다
##   RenderGovernor.pulse()                       잠깐 화면이 바뀔 때 (안내 문구 표시·숨김 등)

signal state_changed(rendering: bool)

const ACTIVE_FPS := 60
## 정지 상태에서 입력을 확인하는 횟수 (초당). 그리지는 않으므로 부담이 거의 없다
const IDLE_FPS := 30
## 마지막 활동 뒤 이 시간(초)이 지나면 그리기를 멈춘다
const IDLE_DELAY := 1.0
## false로 바꾸면 절약 기능을 끄고 항상 그린다 (비교·디버그용)
var enabled := true

var _sources: Dictionary = {}   # 활동 중인 것들의 이름
var _touches: Dictionary = {}   # 화면에 닿아 있는 손가락
var _idle_time := 0.0
var _rendering := true


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_wake()


func set_active(source: String, on: bool) -> void:
	if on:
		_sources[source] = true
		_wake()
	else:
		_sources.erase(source)


func pulse() -> void:
	_wake()


func is_rendering() -> bool:
	return _rendering


# ---------------------------------------------------------------- 입력이 오면 깨어남

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			_touches[t.index] = true
		else:
			_touches.erase(t.index)
		_wake()
	elif event is InputEventScreenDrag or event is InputEventMagnifyGesture \
			or event is InputEventPanGesture or event is InputEventKey:
		_wake()
	elif event is InputEventMouseButton:
		_wake()   # 클릭·휠 (마우스를 그냥 움직이는 것으로는 깨우지 않는다)


# ---------------------------------------------------------------- 매 프레임 판단

func _process(delta: float) -> void:
	if not enabled:
		return
	if not _sources.is_empty() or not _touches.is_empty():
		_idle_time = 0.0
		return
	_idle_time += delta
	if _rendering and _idle_time >= IDLE_DELAY:
		_sleep()


func _wake() -> void:
	_idle_time = 0.0
	if _rendering:
		return
	_rendering = true
	RenderingServer.render_loop_enabled = true
	Engine.max_fps = ACTIVE_FPS
	state_changed.emit(true)


func _sleep() -> void:
	_rendering = false
	state_changed.emit(false)   # 디버그 표시를 "정지"로 바꿀 기회를 준다
	# 그 마지막 모습을 한 번 그린 뒤에 그리기를 끈다.
	await RenderingServer.frame_post_draw
	if not _rendering:
		RenderingServer.render_loop_enabled = false
		Engine.max_fps = IDLE_FPS


# ---------------------------------------------------------------- 앱 상태

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			_touches.clear()
			if what == NOTIFICATION_APPLICATION_PAUSED:
				# 백그라운드: 그리기 끄고 거의 쉬게 한다
				_rendering = false
				RenderingServer.render_loop_enabled = false
				Engine.max_fps = 1
		NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN:
			_wake()

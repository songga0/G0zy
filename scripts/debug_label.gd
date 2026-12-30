extends Label
## 개발용 정보 표시: FPS, 프레임 처리 시간, 현재 손동작 상태, 화면 그리기 상태

@export var controller_path: NodePath

var _controller = null  # InteractionController (타입을 비워 두어 get_state_name 호출 허용)


func _ready() -> void:
	if not controller_path.is_empty():
		_controller = get_node_or_null(controller_path)
	RenderGovernor.state_changed.connect(func(_r): _refresh())


func _process(_delta: float) -> void:
	# 그리기를 멈춘 동안에는 글자를 바꿔도 화면에 안 나오므로 갱신하지 않는다.
	if RenderGovernor.is_rendering():
		_refresh()


func _refresh() -> void:
	var lines := "FPS %d\n%.1f ms" % [
		Engine.get_frames_per_second(),
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
	]
	if _controller != null:
		lines += "\n상태: " + _controller.get_state_name()
	lines += "\n그리기: " + ("활동 중" if RenderGovernor.is_rendering() else "정지 (절약 중)")
	text = lines

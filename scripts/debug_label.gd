extends Label
## 개발용 정보 표시: FPS, 프레임 처리 시간, 현재 손동작 상태

@export var controller_path: NodePath

var _controller = null  # InteractionController (타입을 비워 두어 get_state_name 호출 허용)


func _ready() -> void:
	if not controller_path.is_empty():
		_controller = get_node_or_null(controller_path)


func _process(_delta: float) -> void:
	var lines := "FPS %d\n%.1f ms" % [
		Engine.get_frames_per_second(),
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
	]
	if _controller != null:
		lines += "\n상태: " + _controller.get_state_name()
	text = lines

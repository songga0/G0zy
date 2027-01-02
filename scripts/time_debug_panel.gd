extends Control
## 개발용: 시간을 슬라이더로 바꿔 보며 하늘·조명 변화를 확인한다.
##   - 슬라이더를 움직이면 그 시각으로 고정
##   - [실시간]을 누르면 실제 현재 시각을 따라감
## 이 패널 위에서 시작한 터치는 방(3D) 쪽으로 전달되지 않는다. (blocks_touch)

@export var environment_path: NodePath
@export var top_offset: float = 180.0

var _env
var _panel: PanelContainer
var _slider: HSlider
var _label: Label
var _realtime_btn: Button
var _updating := false   # 코드에서 슬라이더 값을 바꿀 때는 "사용자가 움직임"으로 치지 않기


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	resized.connect(_layout)
	_layout()
	_env = get_node(environment_path)
	_env.environment_changed.connect(_on_environment_changed)
	if not _env.state.is_empty():
		_on_environment_changed(_env.state)


func blocks_touch(event: InputEventScreenTouch) -> bool:
	if not _panel.visible:
		return false
	var local := make_input_local(event) as InputEventScreenTouch
	return _panel.get_rect().has_point(local.position)


func _on_environment_changed(state: Dictionary) -> void:
	var hour: float = state.hour
	_updating = true
	_slider.value = hour
	_updating = false
	var h := int(hour) % 24
	var m := int((hour - floorf(hour)) * 60.0)
	var mode := "실시간" if _env.is_realtime() else "고정"
	_label.text = "%02d:%02d (%s) · 해 고도 %d°" % [h, m, mode, roundi(state.sun_elevation)]
	_realtime_btn.disabled = _env.is_realtime()


func _on_slider_changed(value: float) -> void:
	if _updating:
		return
	_env.set_override_hour(value)


func _layout() -> void:
	_panel.position = Vector2(12, top_offset)
	_panel.size = Vector2(size.x - 24, 0)


func _build() -> void:
	_panel = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1, 1, 1, 0.8)
	style.set_corner_radius_all(14)
	style.set_content_margin_all(10)
	_panel.add_theme_stylebox_override("panel", style)
	add_child(_panel)

	var vbox := VBoxContainer.new()
	_panel.add_child(vbox)
	var row := HBoxContainer.new()
	vbox.add_child(row)
	_label = Label.new()
	_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label.add_theme_color_override("font_color", Color("#2A2A2E"))
	_label.add_theme_font_size_override("font_size", 14)
	row.add_child(_label)
	_realtime_btn = Button.new()
	_realtime_btn.text = "실시간"
	_realtime_btn.focus_mode = Control.FOCUS_NONE
	_realtime_btn.pressed.connect(func(): _env.set_override_hour(-1.0))
	row.add_child(_realtime_btn)

	_slider = HSlider.new()
	_slider.min_value = 0.0
	_slider.max_value = 23.99
	_slider.step = 0.05
	_slider.custom_minimum_size = Vector2(0, 32)
	_slider.focus_mode = Control.FOCUS_NONE
	_slider.value_changed.connect(_on_slider_changed)
	vbox.add_child(_slider)

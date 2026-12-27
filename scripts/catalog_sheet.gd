extends Control
## 가구 추가 목록. 화면 아래에서 올라오는 시트.
##   - 카탈로그에 있는 가구를 색 견본, 이름, 크기로 보여 준다.
##   - 하나를 고르면 item_chosen을 보내고 닫힌다.
##   - 시트 바깥(어두운 부분)을 누르거나 [닫기]를 누르면 그냥 닫힌다.
##   - 열려 있는 동안에는 방(3D) 조작이 막힌다. (InteractionController가 is_open()을 확인)

signal item_chosen(catalog_id: String)

@export var furniture_root_path: NodePath
## 시트 높이 (화면 높이에 대한 비율). 위쪽으로 방이 보이도록 절반 정도
@export_range(0.3, 0.9) var height_ratio: float = 0.5

const COLOR_BLACK := Color("#2A2A2E")
const COLOR_SUB := Color("#7A7B82")
const COLOR_ROW := Color("#F3F4F6")

var _dim: ColorRect
var _panel: PanelContainer
var _list: VBoxContainer
var _tween: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_build()
	resized.connect(_layout)
	_layout()


func is_open() -> bool:
	return visible


func open() -> void:
	_fill_list()
	visible = true
	_layout()
	# 아래에서 위로 올라오는 애니메이션
	var end_y := _panel.position.y
	_panel.position.y = size.y
	_dim.modulate.a = 0.0
	if _tween != null:
		_tween.kill()
	_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_panel, "position:y", end_y, 0.22)
	_tween.tween_property(_dim, "modulate:a", 1.0, 0.22)


func close() -> void:
	visible = false


# ---------------------------------------------------------------- 목록

func _fill_list() -> void:
	for child in _list.get_children():
		child.queue_free()
	var root = get_node(furniture_root_path)
	var catalog: Dictionary = root.catalog
	for catalog_id in catalog:
		var def: Dictionary = catalog[catalog_id]
		_list.add_child(_make_row(str(catalog_id), def))


func _make_row(catalog_id: String, def: Dictionary) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 60)
	b.focus_mode = Control.FOCUS_NONE
	var style := StyleBoxFlat.new()
	style.bg_color = COLOR_ROW
	style.set_corner_radius_all(14)
	b.add_theme_stylebox_override("normal", style)
	b.add_theme_stylebox_override("hover", style)
	var pressed := style.duplicate() as StyleBoxFlat
	pressed.bg_color = COLOR_ROW.darkened(0.08)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.pressed.connect(func():
		close()
		item_chosen.emit(catalog_id))

	# 버튼 안의 내용: [색 견본] 이름 ... 크기
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 14
	row.offset_right = -16
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(row)

	var swatch := Panel.new()
	swatch.custom_minimum_size = Vector2(32, 32)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var swatch_style := StyleBoxFlat.new()
	swatch_style.bg_color = Color.html(str(def.get("color", "#FFFFFF")))
	swatch_style.set_corner_radius_all(8)
	swatch_style.border_color = Color(0, 0, 0, 0.12)
	swatch_style.set_border_width_all(1)
	swatch.add_theme_stylebox_override("panel", swatch_style)
	row.add_child(swatch)

	var name_label := Label.new()
	name_label.text = str(def.get("name", catalog_id))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.add_theme_color_override("font_color", COLOR_BLACK)
	name_label.add_theme_font_size_override("font_size", 17)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(name_label)

	var s: Array = def.get("size", [1.0, 1.0, 1.0])
	var size_label := Label.new()
	size_label.text = "%.1f × %.1f m" % [float(s[0]), float(s[2])]
	size_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	size_label.add_theme_color_override("font_color", COLOR_SUB)
	size_label.add_theme_font_size_override("font_size", 14)
	size_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(size_label)
	return b


# ---------------------------------------------------------------- 만들기·배치

func _build() -> void:
	# 시트 바깥을 어둡게 덮는 막. 누르면 닫힌다.
	_dim = ColorRect.new()
	_dim.color = Color(0, 0, 0, 0.25)
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_dim.gui_input.connect(_on_dim_input)
	add_child(_dim)

	_panel = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color.WHITE
	style.corner_radius_top_left = 24
	style.corner_radius_top_right = 24
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 14
	_panel.add_theme_stylebox_override("panel", style)
	add_child(_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	_panel.add_child(vbox)

	var header := HBoxContainer.new()
	vbox.add_child(header)
	var title := Label.new()
	title.text = "가구 추가"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_color_override("font_color", COLOR_BLACK)
	title.add_theme_font_size_override("font_size", 19)
	header.add_child(title)
	var close_btn := Button.new()
	close_btn.text = "닫기"
	close_btn.flat = true
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.custom_minimum_size = Vector2(56, 40)
	close_btn.add_theme_color_override("font_color", COLOR_SUB)
	close_btn.add_theme_color_override("font_hover_color", COLOR_SUB)
	close_btn.add_theme_color_override("font_pressed_color", COLOR_BLACK)
	close_btn.pressed.connect(close)
	header.add_child(close_btn)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 8)
	scroll.add_child(_list)


func _layout() -> void:
	if _panel == null:
		return
	var h := size.y * height_ratio
	_panel.position = Vector2(0, size.y - h)
	_panel.size = Vector2(size.x, h)
	# iPhone 홈 인디케이터 영역만큼 아래쪽 여백
	var style := _panel.get_theme_stylebox("panel") as StyleBoxFlat
	style.content_margin_bottom = 12 + _bottom_safe_inset()


func _on_dim_input(event: InputEvent) -> void:
	var tapped := (event is InputEventMouseButton and (event as InputEventMouseButton).pressed) \
		or (event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed)
	if tapped:
		close()
		_dim.accept_event()


func _bottom_safe_inset() -> float:
	if not OS.has_feature("mobile"):
		return 0.0
	var win := DisplayServer.window_get_size()
	if win.y <= 0:
		return 0.0
	var safe := DisplayServer.get_display_safe_area()
	return maxf(float(win.y - safe.end.y), 0.0) * size.y / float(win.y)

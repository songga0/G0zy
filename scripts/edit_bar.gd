extends Control
## 화면 아래 편집 바.
##   구경 중 : [ ＋ 가구 추가 ]
##   편집 중 : [삭제]   가구 이름   [회전] [완료]
##
## - 엄지가 닿는 화면 아래쪽에 두고, iPhone 홈 인디케이터(하단 안전 영역)는 피한다.
## - 삭제는 왼쪽 끝, 완료는 오른쪽 끝으로 떨어뜨려 실수로 누르지 않게 한다.
## - 가구를 끄는 동안에는 반투명해지고 눌리지 않는다.
## - 이 바 위에서 시작한 터치는 방(3D) 쪽으로 전달되지 않는다. (blocks_touch)

signal add_pressed
signal delete_pressed
signal rotate_pressed
signal done_pressed
signal undo_pressed

@export var placement_path: NodePath

@export_group("크기 (pt)")
@export var bar_height: float = 64.0
@export var side_margin: float = 12.0
## 안전 영역 아래에 추가로 띄우는 여백
@export var bottom_margin: float = 10.0
## 버튼 최소 높이 (손가락으로 누르기 쉬운 크기: 44pt 이상)
@export var button_height: float = 44.0
## 되돌리기 안내 높이와 바와의 간격
@export var toast_height: float = 52.0
@export var toast_gap: float = 10.0

@export_group("되돌리기")
## 삭제 후 되돌리기 안내를 보여 주는 시간 (초)
@export var undo_seconds: float = 4.0

const COLOR_PANEL := Color(1, 1, 1, 0.94)
const COLOR_BLACK := Color("#2A2A2E")
const COLOR_WHITE := Color("#FFFFFF")
const COLOR_GRAY := Color("#ECEDF0")
const COLOR_PINK := Color("#E98AA8")
const COLOR_DELETE_TEXT := Color("#D93A3A")

var _panel: PanelContainer
var _browse_row: HBoxContainer
var _edit_row: HBoxContainer
var _name_label: Label
var _buttons: Array[Button] = []
var _toast: PanelContainer
var _toast_label: Label
var _toast_id := 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE   # 바 바깥은 터치를 막지 않는다
	_build()
	resized.connect(_layout)
	_layout()

	var placement = get_node(placement_path)
	placement.selection_changed.connect(_on_selection_changed)
	placement.drag_started.connect(func(): _set_dimmed(true))
	placement.drag_ended.connect(func(): _set_dimmed(false))
	placement.furniture_deleted.connect(_show_undo)
	placement.furniture_restored.connect(func(_f): _hide_undo())
	_on_selection_changed(null)


## 이 터치가 편집 바 위에서 시작됐는지. 그렇다면 방(3D) 쪽에서는 무시해야 한다.
func blocks_touch(event: InputEventScreenTouch) -> bool:
	if not _panel.visible:
		return false
	# 화면 좌표를 이 UI의 좌표로 변환 (iPhone처럼 화면 배율이 있어도 정확하게)
	var local := make_input_local(event) as InputEventScreenTouch
	if _toast.visible and _toast.get_rect().has_point(local.position):
		return true
	return _panel.get_rect().has_point(local.position)


# ---------------------------------------------------------------- 되돌리기 안내

## "침대를 삭제했어요 [되돌리기]"를 잠깐 보여 준다.
func _show_undo(display_name: String) -> void:
	_toast_label.text = "%s%s 삭제했어요" % [display_name, _object_particle(display_name)]
	_toast.visible = true
	RenderGovernor.pulse()
	_toast_id += 1
	var my_id := _toast_id
	await get_tree().create_timer(undo_seconds).timeout
	if my_id == _toast_id:
		_toast.visible = false
		RenderGovernor.pulse()   # 사라진 모습을 그리기 위해


func _hide_undo() -> void:
	_toast_id += 1
	_toast.visible = false


## 받침 있는 글자로 끝나면 "을", 없으면 "를"
func _object_particle(word: String) -> String:
	if word.is_empty():
		return "를"
	var code := word.unicode_at(word.length() - 1)
	if code >= 0xAC00 and code <= 0xD7A3 and (code - 0xAC00) % 28 != 0:
		return "을"
	return "를"


# ---------------------------------------------------------------- 상태 반영

func _on_selection_changed(furniture) -> void:
	var editing: bool = furniture != null
	_edit_row.visible = editing
	_browse_row.visible = not editing
	if editing:
		_name_label.text = furniture.get_display_name()


func _set_dimmed(on: bool) -> void:
	_panel.modulate.a = 0.35 if on else 1.0
	for b in _buttons:
		b.disabled = on


# ---------------------------------------------------------------- 배치

func _layout() -> void:
	var view := size
	var bottom := _bottom_safe_inset() + bottom_margin
	_panel.position = Vector2(side_margin, view.y - bottom - bar_height)
	_panel.size = Vector2(view.x - side_margin * 2.0, bar_height)
	_toast.position = Vector2(side_margin, _panel.position.y - toast_gap - toast_height)
	_toast.size = Vector2(view.x - side_margin * 2.0, toast_height)


## iPhone 하단 안전 영역(홈 인디케이터) 높이를 이 UI 좌표 단위로. Mac에서는 0
func _bottom_safe_inset() -> float:
	if not OS.has_feature("mobile"):
		return 0.0
	var win := DisplayServer.window_get_size()
	if win.y <= 0:
		return 0.0
	var safe := DisplayServer.get_display_safe_area()
	var inset_px := maxf(float(win.y - safe.end.y), 0.0)
	return inset_px * size.y / float(win.y)


# ---------------------------------------------------------------- 만들기

func _build() -> void:
	_panel = PanelContainer.new()
	_panel.name = "Panel"
	var style := StyleBoxFlat.new()
	style.bg_color = COLOR_PANEL
	style.set_corner_radius_all(22)
	style.shadow_color = Color(0, 0, 0, 0.08)
	style.shadow_size = 10
	style.set_content_margin_all(10)
	_panel.add_theme_stylebox_override("panel", style)
	add_child(_panel)

	var stack := Control.new()   # 두 줄을 같은 자리에 겹쳐 두고 하나만 보이게
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(stack)

	# 구경 중: 가운데 [＋ 가구 추가]
	_browse_row = HBoxContainer.new()
	_browse_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_browse_row.set_anchors_preset(Control.PRESET_FULL_RECT)
	stack.add_child(_browse_row)
	var add_btn := _make_button("＋  가구 추가", COLOR_BLACK, COLOR_WHITE, 170.0)
	add_btn.pressed.connect(func(): add_pressed.emit())
	_browse_row.add_child(add_btn)

	# 편집 중: [삭제]  이름  [회전] [완료]
	_edit_row = HBoxContainer.new()
	_edit_row.add_theme_constant_override("separation", 8)
	_edit_row.set_anchors_preset(Control.PRESET_FULL_RECT)
	stack.add_child(_edit_row)

	var delete_btn := _make_button("삭제", COLOR_GRAY, COLOR_DELETE_TEXT, 64.0)
	delete_btn.pressed.connect(func(): delete_pressed.emit())
	_edit_row.add_child(delete_btn)

	_name_label = Label.new()
	_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_name_label.add_theme_color_override("font_color", COLOR_BLACK)
	_name_label.add_theme_font_size_override("font_size", 16)
	_name_label.clip_text = true
	_edit_row.add_child(_name_label)

	var rotate_btn := _make_button("회전", COLOR_GRAY, COLOR_BLACK, 64.0)
	rotate_btn.pressed.connect(func(): rotate_pressed.emit())
	_edit_row.add_child(rotate_btn)

	var done_btn := _make_button("완료", COLOR_BLACK, COLOR_WHITE, 64.0)
	done_btn.pressed.connect(func(): done_pressed.emit())
	_edit_row.add_child(done_btn)

	_build_toast()


## 삭제 후 잠깐 뜨는 되돌리기 안내: 어두운 바탕에 흰 글자, 핑크 [되돌리기]
func _build_toast() -> void:
	_toast = PanelContainer.new()
	_toast.name = "UndoToast"
	var style := StyleBoxFlat.new()
	style.bg_color = Color(COLOR_BLACK, 0.92)
	style.set_corner_radius_all(16)
	style.content_margin_left = 16
	style.content_margin_right = 6
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	_toast.add_theme_stylebox_override("panel", style)
	_toast.visible = false
	add_child(_toast)

	var row := HBoxContainer.new()
	_toast.add_child(row)
	_toast_label = Label.new()
	_toast_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_toast_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast_label.add_theme_color_override("font_color", COLOR_WHITE)
	_toast_label.add_theme_font_size_override("font_size", 15)
	row.add_child(_toast_label)

	var undo_btn := _make_button("되돌리기", Color(0, 0, 0, 0), COLOR_PINK, 88.0)
	undo_btn.pressed.connect(func(): undo_pressed.emit())
	row.add_child(undo_btn)


func _make_button(label: String, bg: Color, fg: Color, min_width: float) -> Button:
	var b := Button.new()
	b.text = label
	b.custom_minimum_size = Vector2(min_width, button_height)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 16)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(state, fg)
	b.add_theme_color_override("font_disabled_color", Color(fg, 0.5))
	b.add_theme_stylebox_override("normal", _button_style(bg))
	b.add_theme_stylebox_override("hover", _button_style(bg))
	b.add_theme_stylebox_override("pressed", _button_style(bg.darkened(0.12)))
	b.add_theme_stylebox_override("disabled", _button_style(Color(bg, 0.5)))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_buttons.append(b)
	return b


func _button_style(bg: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(14)
	s.content_margin_left = 12
	s.content_margin_right = 12
	return s

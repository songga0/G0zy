@tool
extends Node3D
## 방에 놓인 가구 하나.
## 지금은 카탈로그 크기의 색깔 상자로 표시한다. (7단계에서 Blender 모델로 교체)
##
## 노드 위치 = 가구 바닥 사각형의 중심 (바닥 높이 0)

var item: Dictionary = {}   ## 배치 정보: id, catalogId, x, z, rot
var def: Dictionary = {}    ## 카탈로그 정의: name, size, layer, color

## 선택(편집 중) 표시
const LIFT_HEIGHT := 0.05        # 떠오르는 높이 (미터)
const LIFT_SCALE := 1.03         # 살짝 커지는 비율
const SELECT_COLOR := Color("#E98AA8")   # 핑크 포인트 (테두리)
const MARKER_COLOR := Color(0.91, 0.54, 0.66, 0.45)  # 바닥 영역 표시 (반투명 핑크)
const MARKER_MARGIN := 0.1                               # 바닥 영역 표시가 가구보다 사방으로 큰 정도 (미터)
const INVALID_COLOR := Color("#FF3B30")                  # 놓을 수 없는 위치 (선명한 빨강)
const INVALID_MARKER_COLOR := Color(1.0, 0.23, 0.19, 0.5)
const INVALID_TINT := Color(1.0, 0.2, 0.2, 0.45)         # 놓을 수 없을 때 가구 전체에 덮는 붉은 빛

var _visual: MeshInstance3D
var _outline: MeshInstance3D
var _marker: MeshInstance3D
var _tween: Tween
var _move_tween: Tween
var _selected := false
var _invalid := false
var _outline_mat: StandardMaterial3D
var _marker_mat: StandardMaterial3D
var _tint_mat: StandardMaterial3D


func setup(p_item: Dictionary, p_def: Dictionary, material: Material) -> void:
	item = p_item
	def = p_def
	name = str(item.get("id", "Furniture"))

	var size := get_size()
	var mesh := BoxMesh.new()
	mesh.size = size
	var visual := MeshInstance3D.new()
	visual.name = "Visual"
	visual.mesh = mesh
	visual.material_override = material
	visual.position.y = size.y / 2.0   # 상자 바닥이 바닥 면(높이 0)에 닿도록
	add_child(visual)
	_visual = visual

	_build_selection_visuals(size)
	sync_transform()


## 선택했을 때만 보이는 테두리와 바닥 영역 표시를 미리 만들어 둔다.
func _build_selection_visuals(size: Vector3) -> void:
	# 테두리: 가구보다 살짝 큰 상자의 "안쪽 면"만 그리면 바깥 윤곽선처럼 보인다.
	var outline_mesh := BoxMesh.new()
	outline_mesh.size = size + Vector3(0.04, 0.04, 0.04)
	var outline_mat := StandardMaterial3D.new()
	outline_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	outline_mat.albedo_color = SELECT_COLOR
	outline_mat.cull_mode = BaseMaterial3D.CULL_FRONT
	_outline = MeshInstance3D.new()
	_outline.name = "Outline"
	_outline.mesh = outline_mesh
	_outline.material_override = outline_mat
	_outline_mat = outline_mat
	_outline.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_outline.visible = false
	_visual.add_child(_outline)   # 가구와 함께 떠오르도록 Visual의 자식으로

	# 바닥 영역 표시: 가구가 실제로 놓이는 자리. 가구가 떠올라도 바닥에 남아 있다.
	var marker_mesh := PlaneMesh.new()
	marker_mesh.size = Vector2(size.x + MARKER_MARGIN * 2.0, size.z + MARKER_MARGIN * 2.0)
	var marker_mat := StandardMaterial3D.new()
	marker_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	marker_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	marker_mat.albedo_color = MARKER_COLOR
	_marker = MeshInstance3D.new()
	_marker.name = "FootprintMarker"
	_marker.mesh = marker_mesh
	_marker.material_override = marker_mat
	_marker_mat = marker_mat
	_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker.position.y = 0.03   # 바닥·러그보다 살짝 위 (겹쳐서 깜빡이지 않게)
	_marker.visible = false
	add_child(_marker)

	# 놓을 수 없을 때 가구 위에 덮어 그릴 붉은 막 (같은 색 가구끼리 재질을 공유하므로,
	# 재질 색을 바꾸지 않고 이 가구에만 덧씌운다)
	_tint_mat = StandardMaterial3D.new()
	_tint_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_tint_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_tint_mat.albedo_color = INVALID_TINT


## 편집 중 표시 켜기/끄기: 떠오르기 + 테두리 + 바닥 영역
func set_selected(on: bool) -> void:
	if on == _selected:
		return
	_selected = on
	_outline.visible = on
	_marker.visible = on

	if _tween != null:
		_tween.kill()
	_tween = create_tween().set_parallel(true)
	if on:
		_tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)   # 톡 튀어 오르는 느낌
	else:
		_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	var base_y := get_size().y / 2.0
	var lift := LIFT_HEIGHT if on else 0.0
	var scale_to := LIFT_SCALE if on else 1.0
	_tween.tween_property(_visual, "position:y", base_y + lift, 0.15)
	_tween.tween_property(_visual, "scale", Vector3.ONE * scale_to, 0.15)


func is_selected() -> bool:
	return _selected


## 놓을 수 없는 위치(다른 가구와 겹침) 표시: 테두리와 바닥 영역을 빨간색으로
func set_invalid(on: bool) -> void:
	if on == _invalid:
		return
	_invalid = on
	_outline_mat.albedo_color = INVALID_COLOR if on else SELECT_COLOR
	_marker_mat.albedo_color = INVALID_MARKER_COLOR if on else MARKER_COLOR
	_visual.material_overlay = _tint_mat if on else null


## 배치 데이터(x, z, rot)의 위치·방향으로 부드럽게 돌면서 이동한다. (회전 버튼용)
func animate_to_item(duration: float = 0.2) -> void:
	var target_pos := Vector3(float(item.get("x", 0.0)), 0.0, float(item.get("z", 0.0)))
	var target_rot := deg_to_rad(90.0 * get_rot())
	# 지금 각도에서 가장 가까운 방향으로 돌도록 (270° → 0° 일 때 거꾸로 270° 돌지 않게)
	var end_rot := rotation.y + wrapf(target_rot - rotation.y, -PI, PI)
	if _move_tween != null:
		_move_tween.kill()
	_move_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_move_tween.tween_property(self, "position", target_pos, duration)
	_move_tween.tween_property(self, "rotation:y", end_rot, duration)
	_move_tween.chain().tween_callback(sync_transform)   # 끝나면 각도 값을 0~360° 범위로 정리


## 진행 중인 이동·회전 애니메이션을 멈추고 데이터 위치로 바로 맞춘다. (끌기 시작할 때)
func stop_motion() -> void:
	if _move_tween != null:
		_move_tween.kill()
		_move_tween = null
	sync_transform()


## 작아지며 사라진 뒤 노드를 지운다. (삭제)
func vanish_and_free() -> void:
	if _move_tween != null:
		_move_tween.kill()
	var t := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	t.tween_property(self, "scale", Vector3.ONE * 0.01, 0.18)
	t.tween_callback(queue_free)


## 작은 상태에서 톡 커지며 나타난다. (되돌리기, 가구 추가)
func appear() -> void:
	scale = Vector3.ONE * 0.01
	var t := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_property(self, "scale", Vector3.ONE, 0.22)


## 안 된다는 뜻으로 좌우로 살짝 흔든다. (돌리면 겹칠 때)
func shake() -> void:
	if _move_tween != null:
		_move_tween.kill()
	sync_transform()
	var base := rotation.y
	var swing := deg_to_rad(6.0)
	_move_tween = create_tween().set_trans(Tween.TRANS_SINE)
	_move_tween.tween_property(self, "rotation:y", base + swing, 0.05)
	_move_tween.tween_property(self, "rotation:y", base - swing, 0.08)
	_move_tween.tween_property(self, "rotation:y", base + swing * 0.5, 0.06)
	_move_tween.tween_property(self, "rotation:y", base, 0.05)


## 배치 데이터(x, z)의 위치로 부드럽게 이동한다. (놓을 수 없는 곳에서 손을 뗐을 때 복귀용)
func slide_to_item_position(duration: float = 0.15) -> void:
	var target := Vector3(float(item.get("x", 0.0)), 0.0, float(item.get("z", 0.0)))
	if _move_tween != null:
		_move_tween.kill()
	_move_tween = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_move_tween.tween_property(self, "position", target, duration)


## 가구 중심 위치 (바닥 기준). 확대 초점에 사용
func get_center() -> Vector3:
	return Vector3(position.x, get_size().y / 2.0, position.z)


## 배치 정보(x, z, rot)를 노드 위치·회전에 반영한다.
func sync_transform() -> void:
	position = Vector3(float(item.get("x", 0.0)), 0.0, float(item.get("z", 0.0)))
	rotation.y = deg_to_rad(90.0 * get_rot())


## 카탈로그 크기 [가로(x), 높이(y), 깊이(z)] (미터, 회전 전 기준)
func get_size() -> Vector3:
	var s: Array = def.get("size", [1.0, 1.0, 1.0])
	return Vector3(float(s[0]), float(s[1]), float(s[2]))


func get_rot() -> int:
	return int(item.get("rot", 0)) % 4


## 바닥에서 차지하는 사각형 (x, z 평면). 90도 단위 회전이라 항상 축에 정렬된다.
## 충돌 판정(3단계)과 가구 판정(2-2)에 사용한다.
func get_footprint() -> Rect2:
	return get_footprint_at(Vector2(position.x, position.z))


## 가구 중심이 center(x, z)에 있다고 했을 때 바닥에서 차지할 사각형.
## 옮기기 전에 "여기 놓으면 겹치나?"를 미리 확인할 때 쓴다.
func get_footprint_at(center: Vector2) -> Rect2:
	var s := get_size()
	var w := s.x
	var d := s.z
	if get_rot() % 2 == 1:
		w = s.z
		d = s.x
	return Rect2(center.x - w / 2.0, center.y - d / 2.0, w, d)


## "furniture"(일반 가구) 또는 "floorCover"(러그처럼 다른 가구와 겹쳐도 되는 깔개)
func get_layer() -> String:
	return str(def.get("layer", "furniture"))


func get_display_name() -> String:
	return str(def.get("name", item.get("catalogId", "")))

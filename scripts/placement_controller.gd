extends Node
## 가구 선택 상태와 선택한 가구의 이동을 관리한다.
## (4단계에서 회전·삭제·추가도 여기서 맡는다)
##
## 터치 판단은 InteractionController가 하고, 여기서는 "무엇을 해라"만 받는다.

## 선택이 바뀜. null이면 선택 해제(편집 종료)
signal selection_changed(furniture)
## 가구를 옮겼음 (5단계에서 저장할 때 사용)
signal furniture_moved(furniture)
## 가구 끌기 시작/끝 (편집 바를 흐리게 할 때 사용)
signal drag_started
signal drag_ended
## 돌리면 다른 가구와 겹쳐서 회전하지 못함 (안내용)
signal rotate_blocked(furniture)
## 가구를 삭제함 (되돌리기 안내를 띄울 때 사용)
signal furniture_deleted(display_name: String)
## 삭제한 가구를 되돌림
signal furniture_restored(furniture)
## 새 가구를 추가함
signal furniture_added(furniture)
## 방에 놓을 빈자리가 없어서 추가하지 못함
signal add_failed(display_name: String)

@export var picker_path: NodePath
@export var room_path: NodePath
@export var furniture_root_path: NodePath

@export_group("배치 보조")
## 벽에서 이 거리(미터) 안으로 들어오면 벽에 착 붙인다. 0이면 끔
@export var wall_snap_distance: float = 0.08
## 위치를 이 단위(미터)로 반올림한다. 0.01 = 1cm
@export var position_step: float = 0.01
## 이 정도(미터)까지 겹치는 건 "맞닿음"으로 보고 허용한다. 가구를 딱 붙여 놓을 수 있게
@export var touch_tolerance: float = 0.005

@onready var _picker = get_node(picker_path)
@onready var _room = get_node(room_path)
@onready var _furniture_root = get_node(furniture_root_path)

## 지금 편집 중인 가구. 없으면 null
var selected = null

# 드래그 중 정보
var _dragging := false
var _grab_height := 0.0              # 가구를 잡은 높이. 손가락 위치를 이 높이의 평면 위로 옮긴다.
var _grab_offset := Vector2.ZERO     # (가구 중심 - 잡은 지점), x·z 평면
var _last_valid := Vector2.ZERO      # 마지막으로 다른 가구와 겹치지 않았던 위치
var _invalid := false                # 지금 위치가 다른 가구와 겹치는지

## 마지막으로 삭제한 가구 기록 {item, index}. 되돌리기는 이 하나만 가능
var _last_deleted: Dictionary = {}


# ---------------------------------------------------------------- 선택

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


# ---------------------------------------------------------------- 이동

## 드래그 시작. press_pos = 손가락이 처음 닿았던 화면 위치
## 가구의 어느 지점을 잡았는지 기억해서, 그 지점이 계속 손가락 아래에 있게 한다.
func begin_drag(press_pos: Vector2) -> void:
	if selected == null:
		return
	selected.stop_motion()   # 회전·복귀 애니메이션 중이었다면 멈추고 시작
	# 잡은 높이: 손가락이 가구 상자에 닿은 지점의 높이 (안 닿으면 가구 윗면)
	var hit = _picker.hit_point(selected, press_pos)
	if hit != null:
		_grab_height = (hit as Vector3).y
	else:
		_grab_height = selected.get_size().y

	var grab = _picker.plane_point(press_pos, _grab_height)
	if grab == null:
		return
	var g := grab as Vector3
	_grab_offset = Vector2(selected.position.x - g.x, selected.position.z - g.z)
	_last_valid = Vector2(selected.position.x, selected.position.z)
	_invalid = false
	_dragging = true
	drag_started.emit()


## 손가락이 screen_pos로 움직였을 때 가구 위치 갱신
func update_drag(screen_pos: Vector2) -> void:
	if not _dragging or selected == null:
		return
	var point = _picker.plane_point(screen_pos, _grab_height)
	if point == null:
		return   # 광선이 평면과 만나지 않으면(하늘 쪽) 이전 위치 유지
	var p := point as Vector3
	var target := Vector2(p.x + _grab_offset.x, p.z + _grab_offset.y)
	target = _round_position(target)               # 1cm 단위로 정리
	target = _clamp_inside_room(selected, target)  # 벽 밖으로 못 나가게
	target = _snap_to_walls(selected, target)      # 벽 가까우면 착 붙이기
	_set_position(selected, target)

	# 겹침 확인: 겹치면 빨간색, 안 겹치면 "마지막으로 괜찮았던 위치"로 기억
	_invalid = _overlaps_others(selected, target)
	selected.set_invalid(_invalid)
	if not _invalid:
		_last_valid = target


## 드래그 끝. 옮긴 위치는 이미 배치 데이터에 들어가 있다.
func end_drag() -> void:
	if not _dragging:
		return
	_dragging = false
	drag_ended.emit()
	if selected == null:
		return
	if _invalid:
		# 겹친 채로 놓았으면 마지막으로 괜찮았던 자리로 부드럽게 돌아간다.
		selected.item["x"] = _last_valid.x
		selected.item["z"] = _last_valid.y
		selected.slide_to_item_position()
		selected.set_invalid(false)
		_invalid = false
	furniture_moved.emit(selected)


func is_dragging() -> bool:
	return _dragging


# ---------------------------------------------------------------- 삭제·되돌리기

## 선택한 가구를 삭제하고 편집을 끝낸다. 마지막 삭제 하나는 되돌릴 수 있다.
func delete_selected() -> void:
	if selected == null or _dragging:
		return
	var f = selected
	var display_name: String = f.get_display_name()
	deselect()
	_last_deleted = _furniture_root.remove_furniture(f)
	furniture_deleted.emit(display_name)


## 마지막으로 삭제한 가구를 원래 자리·방향으로 되살리고 다시 선택한다.
func undo_delete() -> void:
	if _last_deleted.is_empty():
		return
	var node = _furniture_root.restore_furniture(_last_deleted)
	_last_deleted = {}
	if node != null:
		select(node)
		furniture_restored.emit(node)


# ---------------------------------------------------------------- 추가

## 카탈로그의 가구를 화면 가운데 보이는 바닥 근처 빈자리에 놓고 바로 편집 상태로 만든다.
func add_from_catalog(catalog_id: String) -> void:
	if _dragging:
		return
	var def: Dictionary = _furniture_root.catalog.get(catalog_id, {})
	if def.is_empty():
		return

	# 시작점: 화면 가운데(카메라가 바라보는 지점 높이)가 가리키는 바닥
	var start := Vector2.ZERO
	var vp := get_viewport().get_visible_rect().size
	var p = _picker.plane_point(Vector2(vp.x * 0.5, vp.y * 0.42), 0.0)
	if p != null:
		start = Vector2((p as Vector3).x, (p as Vector3).z)

	var spot = _find_free_spot(def, start)
	if spot == null:
		add_failed.emit(str(def.get("name", catalog_id)))
		return
	var node = _furniture_root.add_furniture(catalog_id, spot)
	if node != null:
		select(node)
		furniture_added.emit(node)


## start에서 가장 가까운, 같은 레이어 가구와 겹치지 않는 자리 (10cm 간격으로 찾음). 없으면 null
func _find_free_spot(def: Dictionary, start: Vector2):
	var s: Array = def.get("size", [1.0, 1.0, 1.0])
	var w := float(s[0])
	var d := float(s[2])
	var layer := str(def.get("layer", "furniture"))
	var max_x: float = _room.width / 2.0 - w / 2.0
	var max_z: float = _room.depth / 2.0 - d / 2.0
	if max_x < 0.0 or max_z < 0.0:
		return null   # 방보다 큰 가구

	# 후보: 시작점(방 안으로 당긴 것) + 방 안의 10cm 격자 점들, 시작점에서 가까운 순
	var candidates: Array = []
	var step := 0.1
	var x := -max_x
	while x <= max_x + 0.0001:
		var z := -max_z
		while z <= max_z + 0.0001:
			candidates.append(Vector2(x, z))
			z += step
		x += step
	candidates.sort_custom(func(a, b): return a.distance_squared_to(start) < b.distance_squared_to(start))
	candidates.push_front(Vector2(clampf(start.x, -max_x, max_x), clampf(start.y, -max_z, max_z)))

	for c in candidates:
		var spot := Vector2(
			clampf(snappedf(c.x, 0.01), -max_x, max_x),
			clampf(snappedf(c.y, 0.01), -max_z, max_z))
		var rect := Rect2(spot.x - w / 2.0, spot.y - d / 2.0, w, d)
		if _find_overlap_rect(rect, layer, null) == null:
			return spot
	return null


# ---------------------------------------------------------------- 회전

## 선택한 가구를 시계 방향으로 90도 돌린다.
## - 돌리면 벽을 뚫는 경우: 방 안쪽으로 밀어 넣는다.
## - 원래 벽에 붙어 있던 쪽은 돌린 뒤에도 벽에 붙인다.
## - 돌린 결과가 다른 가구와 겹치면: 흔들고 원래대로 둔다.
func rotate_selected() -> void:
	if selected == null or _dragging:
		return
	var f = selected
	var old_rot: int = f.get_rot()
	var old_center := Vector2(f.position.x, f.position.z)
	var walls := _touching_walls(f, old_center)   # 돌리기 전에 붙어 있던 벽

	# 일단 데이터상으로 돌려 보고 위치를 계산한다.
	f.item["rot"] = (old_rot + 1) % 4
	var center := _clamp_inside_room(f, old_center)
	center = _attach_to_walls(f, center, walls)

	if _overlaps_others(f, center):
		f.item["rot"] = old_rot          # 되돌리기
		f.shake()
		rotate_blocked.emit(f)
		return

	f.item["x"] = center.x
	f.item["z"] = center.y
	f.animate_to_item()
	furniture_moved.emit(f)


## 가구가 지금 어느 벽에 붙어 있는지. {"west": bool, "east": bool, "north": bool, "south": bool}
func _touching_walls(furniture, center: Vector2) -> Dictionary:
	var b := _center_bounds(furniture)
	var eps := 0.005
	return {
		"west": center.x <= b.position.x + eps,
		"east": center.x >= b.end.x - eps,
		"north": center.y <= b.position.y + eps,
		"south": center.y >= b.end.y - eps,
	}


## walls에 표시된 벽에 가구를 다시 붙인다. (회전으로 크기가 바뀐 뒤 사용)
func _attach_to_walls(furniture, center: Vector2, walls: Dictionary) -> Vector2:
	var b := _center_bounds(furniture)
	if walls["west"]:
		center.x = b.position.x
	elif walls["east"]:
		center.x = b.end.x
	if walls["north"]:
		center.y = b.position.y
	elif walls["south"]:
		center.y = b.end.y
	return center


## 가구 중심이 있을 수 있는 범위 (x, z). 가장자리 값 = 가구가 벽에 딱 붙은 위치
## 지금 데이터의 rot 기준 크기로 계산한다.
func _center_bounds(furniture) -> Rect2:
	var fp: Rect2 = furniture.get_footprint_at(Vector2.ZERO)
	var room_half_w: float = _room.width / 2.0
	var room_half_d: float = _room.depth / 2.0
	var min_x := -room_half_w + fp.size.x / 2.0
	var min_z := -room_half_d + fp.size.y / 2.0
	return Rect2(min_x, min_z, -2.0 * min_x, -2.0 * min_z)


# ---------------------------------------------------------------- 도우미

## 가구가 방 안쪽(벽 안)을 벗어나지 않도록 중심 위치를 제한한다.
func _clamp_inside_room(furniture, center: Vector2) -> Vector2:
	var fp: Rect2 = furniture.get_footprint()
	var half_w := fp.size.x / 2.0
	var half_d := fp.size.y / 2.0
	var room_half_w: float = _room.width / 2.0
	var room_half_d: float = _room.depth / 2.0
	return Vector2(
		clampf(center.x, -room_half_w + half_w, room_half_w - half_w),
		clampf(center.y, -room_half_d + half_d, room_half_d - half_d))


## 위치를 position_step 단위로 반올림한다. 저장 값이 깔끔해지고 미세한 어긋남이 줄어든다.
func _round_position(center: Vector2) -> Vector2:
	if position_step <= 0.0:
		return center
	return Vector2(snappedf(center.x, position_step), snappedf(center.y, position_step))


## 벽 자석: 가구 가장자리가 벽에서 wall_snap_distance 안이면 벽에 딱 붙인다.
## 모서리 근처면 두 벽에 동시에 붙는다. 러그 같은 바닥 깔개는 제외 (보통 방 가운데에 두므로)
func _snap_to_walls(furniture, center: Vector2) -> Vector2:
	if wall_snap_distance <= 0.0 or furniture.get_layer() == "floorCover":
		return center
	var fp: Rect2 = furniture.get_footprint()
	var room_half_w: float = _room.width / 2.0
	var room_half_d: float = _room.depth / 2.0
	# 가구 중심이 가질 수 있는 최소·최대 값 = 가구가 벽에 딱 붙은 위치
	var min_x := -room_half_w + fp.size.x / 2.0
	var max_x := room_half_w - fp.size.x / 2.0
	var min_z := -room_half_d + fp.size.y / 2.0
	var max_z := room_half_d - fp.size.y / 2.0

	if center.x - min_x < wall_snap_distance:
		center.x = min_x          # 서쪽 벽
	elif max_x - center.x < wall_snap_distance:
		center.x = max_x          # 동쪽 벽
	if center.y - min_z < wall_snap_distance:
		center.y = min_z          # 북쪽 벽
	elif max_z - center.y < wall_snap_distance:
		center.y = max_z          # 남쪽 벽
	return center


## 가구를 center에 놓았을 때 같은 레이어의 다른 가구와 겹치는지.
## 레이어가 다르면 겹쳐도 된다. (러그 위에 침대·책상을 놓을 수 있게)
func _overlaps_others(furniture, center: Vector2) -> bool:
	return _find_overlap(furniture, center) != null


## 겹치는 가구를 찾아서 반환한다. 없으면 null
func _find_overlap(furniture, center: Vector2):
	var rect: Rect2 = furniture.get_footprint_at(center)
	return _find_overlap_rect(rect, furniture.get_layer(), furniture)


## rect 영역이 같은 레이어의 가구(exclude 제외)와 겹치면 그 가구, 아니면 null
func _find_overlap_rect(rect: Rect2, layer: String, exclude):
	var mine := rect.grow(-touch_tolerance)
	for other in _furniture_root.get_children():
		if other == exclude or not other.has_method("get_footprint"):
			continue
		if other.get_layer() != layer:
			continue
		var theirs: Rect2 = other.get_footprint()
		if mine.intersects(theirs):
			return other
	return null


## 배치 데이터(x, z)를 바꾸고 화면에 반영한다.
## 가구의 item은 방 배치 데이터 안의 항목과 같은 것이라, 여기서 바꾸면 배치 데이터도 바뀐다.
func _set_position(furniture, center: Vector2) -> void:
	furniture.item["x"] = center.x
	furniture.item["z"] = center.y
	furniture.sync_transform()

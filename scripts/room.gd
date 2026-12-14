@tool
extends Node3D
## 방의 바닥과 벽 4면을 크기 값으로부터 생성한다.
## 좌표 기준: 방 안쪽 바닥 중심이 (0, 0, 0)
##   north = -Z 쪽 벽, south = +Z 쪽 벽, west = -X 쪽 벽, east = +X 쪽 벽

# 아래 값들은 바뀌는 즉시 방을 다시 만든다. (에디터 인스펙터에서도 실시간 반영)
@export_group("방 크기 (미터)")
## X 방향 안쪽 폭
@export var width: float = 3.5:
	set(v):
		width = v
		_queue_rebuild()
## Z 방향 안쪽 깊이
@export var depth: float = 4.0:
	set(v):
		depth = v
		_queue_rebuild()
@export var wall_height: float = 2.4:
	set(v):
		wall_height = v
		_queue_rebuild()
@export var wall_thickness: float = 0.12:
	set(v):
		wall_thickness = v
		_queue_rebuild()
@export var floor_thickness: float = 0.12:
	set(v):
		floor_thickness = v
		_queue_rebuild()

@export_group("색상")
@export var floor_color: Color = Color(0.86, 0.69, 0.52):
	set(v):
		floor_color = v
		_queue_rebuild()
@export var wall_color: Color = Color(0.98, 0.94, 0.88):
	set(v):
		wall_color = v
		_queue_rebuild()

@export_group("벽 숨김")
## 카메라가 벽 바깥쪽으로 이만큼 넘어가면 벽을 숨긴다. (0 = 벽과 나란한 방향)
@export_range(0.0, 1.0) var hide_threshold: float = 0.15
## 이 값보다 안쪽으로 돌아오면 다시 보인다. 숨김 기준과 차이를 두어 경계에서 깜빡이지 않게 한다.
@export_range(0.0, 1.0) var show_threshold: float = 0.05

## 이름 -> 벽 노드
var walls: Dictionary = {}
## 이름 -> 모서리 기둥 노드
var corners: Dictionary = {}

## 각 모서리 기둥에 붙어 있는 두 벽. 둘 중 하나라도 보이면 기둥도 보인다.
const CORNER_WALLS := {
	"nw": ["north", "west"],
	"ne": ["north", "east"],
	"sw": ["south", "west"],
	"se": ["south", "east"],
}

## 각 벽의 바깥쪽 방향. 카메라가 이 방향에 있으면 그 벽이 시야를 가린다.
const WALL_OUTWARD := {
	"north": Vector3(0, 0, -1),
	"south": Vector3(0, 0, 1),
	"west": Vector3(-1, 0, 0),
	"east": Vector3(1, 0, 0),
}

## 마지막으로 받은 카메라 방향. 기본값은 남동쪽(에디터 화면에서도 앞쪽 벽이 숨겨지도록)
var _view_dir := Vector3(1, 0, 1).normalized()


var _rebuild_queued := false


func _ready() -> void:
	_build()
	update_walls_for_view(_view_dir)


## 값이 여러 개 동시에 바뀌어도 프레임 끝에 한 번만 다시 만들도록 예약한다.
func _queue_rebuild() -> void:
	# 장면을 불러오는 중(_ready 이전)에 값이 설정될 때는 무시한다. _ready에서 만든다.
	if not is_node_ready() or _rebuild_queued:
		return
	_rebuild_queued = true
	_rebuild.call_deferred()


func _rebuild() -> void:
	_rebuild_queued = false
	for child in get_children():
		remove_child(child)
		child.queue_free()
	walls.clear()
	corners.clear()
	_build()
	update_walls_for_view(_view_dir)


## 카메라가 방 중심에서 어느 수평 방향에 있는지 받아서, 시야를 가리는 벽을 숨긴다.
## CameraRig의 view_changed 신호에 연결되어 있다.
func update_walls_for_view(view_dir: Vector3) -> void:
	_view_dir = view_dir
	for key in walls:
		var wall: MeshInstance3D = walls[key]
		var outward: Vector3 = WALL_OUTWARD[key]
		var d: float = view_dir.dot(outward)
		if wall.visible and d > hide_threshold:
			wall.visible = false
		elif not wall.visible and d < show_threshold:
			wall.visible = true
	for key in corners:
		var pair: Array = CORNER_WALLS[key]
		var post: MeshInstance3D = corners[key]
		post.visible = walls[pair[0]].visible or walls[pair[1]].visible



## 바닥 판과 벽을 모두 포함하는 방의 외곽 상자. 카메라 거리 계산에 사용한다.
func get_bounds() -> AABB:
	var outer_w := width + wall_thickness * 2.0
	var outer_d := depth + wall_thickness * 2.0
	return AABB(
		Vector3(-outer_w / 2.0, -floor_thickness, -outer_d / 2.0),
		Vector3(outer_w, wall_height + floor_thickness, outer_d))


func _build() -> void:
	var floor_mat := _make_material(floor_color)
	var wall_mat := _make_material(wall_color)

	# 바닥 판: 벽 두께만큼 바깥까지 덮어서 미니어처처럼 두께가 보이게 한다.
	var outer_w := width + wall_thickness * 2.0
	var outer_d := depth + wall_thickness * 2.0
	_add_box("Floor", Vector3(outer_w, floor_thickness, outer_d),
		Vector3(0, -floor_thickness / 2.0, 0), floor_mat)

	var half_x := width / 2.0 + wall_thickness / 2.0
	var half_z := depth / 2.0 + wall_thickness / 2.0
	var y := wall_height / 2.0

	# 벽 4개는 모두 방 안쪽 길이만큼만 만들고, 모서리는 기둥으로 따로 채운다.
	# 이렇게 해야 어떤 벽을 숨겨도 남은 벽이 바닥 끝까지 이어진다.
	walls["west"] = _add_box("WallWest", Vector3(wall_thickness, wall_height, depth),
		Vector3(-half_x, y, 0), wall_mat)
	walls["east"] = _add_box("WallEast", Vector3(wall_thickness, wall_height, depth),
		Vector3(half_x, y, 0), wall_mat)
	walls["north"] = _add_box("WallNorth", Vector3(width, wall_height, wall_thickness),
		Vector3(0, y, -half_z), wall_mat)
	walls["south"] = _add_box("WallSouth", Vector3(width, wall_height, wall_thickness),
		Vector3(0, y, half_z), wall_mat)

	var post_size := Vector3(wall_thickness, wall_height, wall_thickness)
	corners["nw"] = _add_box("CornerNW", post_size, Vector3(-half_x, y, -half_z), wall_mat)
	corners["ne"] = _add_box("CornerNE", post_size, Vector3(half_x, y, -half_z), wall_mat)
	corners["sw"] = _add_box("CornerSW", post_size, Vector3(-half_x, y, half_z), wall_mat)
	corners["se"] = _add_box("CornerSE", post_size, Vector3(half_x, y, half_z), wall_mat)


func _add_box(node_name: String, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var inst := MeshInstance3D.new()
	inst.name = node_name
	inst.mesh = mesh
	inst.material_override = mat
	# 방 구조물은 그림자를 만들지 않는다. (벽이 햇빛을 가려 방 전체가 어두워지는 것 방지)
	# 가구 그림자는 그대로 받는다.
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	inst.position = pos
	add_child(inst)
	return inst


func _make_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.9
	return mat

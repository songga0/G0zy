extends Node
## 화면의 한 점에 어떤 가구가 있는지 판정한다.
##
## 물리 엔진을 쓰지 않고, 화면에서 방 안쪽으로 쏜 광선이
## 각 가구의 판정 상자(바닥 사각형 × 높이)와 만나는지 직접 계산한다.
## 가구가 이미 크기·위치 데이터를 갖고 있어서, 충돌 모양을 따로 만들 필요가 없다.
##
## 2-2단계: 가구 판정
## 이후 사용처: 길게 눌러 선택(2-4), 가구 이동(3단계), 가구 중심 확대

@export var camera_path: NodePath
@export var furniture_root_path: NodePath
## 판정 상자를 사방으로 넓히는 여유 (미터). 작은 가구도 누르기 쉽게
@export var pick_margin: float = 0.05
## 판정 상자의 최소 높이 (미터). 러그처럼 얇은 가구도 잡을 수 있게
@export var min_pick_height: float = 0.12
## 우선 대상(편집 중인 가구)에 추가로 주는 여유 (미터)
@export var prefer_margin: float = 0.15

@onready var _camera: Camera3D = get_node(camera_path)
@onready var _furniture_root: Node3D = get_node(furniture_root_path)


## screen_pos 아래에 있는 가구 노드를 반환한다. 없으면 null.
## prefer: 이 가구가 광선에 걸리면, 더 앞에 다른 가구가 있어도 이것을 고른다.
##         (편집 중인 가구가 다른 가구에 살짝 가려져도 잡을 수 있게)
func pick(screen_pos: Vector2, prefer: Node3D = null) -> Node3D:
	var origin := _camera.project_ray_origin(screen_pos)
	var dir := _camera.project_ray_normal(screen_pos)

	if prefer != null and prefer.visible:
		if _hit_distance(prefer, origin, dir, pick_margin + prefer_margin) >= 0.0:
			return prefer

	# 광선에 걸린 가구 중 카메라에 가장 가까운 것
	var best: Node3D = null
	var best_dist := INF
	for child in _furniture_root.get_children():
		var node := child as Node3D
		if node == null or not node.visible or not node.has_method("get_footprint"):
			continue
		var d := _hit_distance(node, origin, dir, pick_margin)
		if d >= 0.0 and d < best_dist:
			best_dist = d
			best = node
	return best


## 광선이 가구의 판정 상자에 닿으면 카메라로부터의 거리, 닿지 않으면 -1
func _hit_distance(furniture, origin: Vector3, dir: Vector3, margin: float) -> float:
	var r: Rect2 = furniture.get_footprint()
	var size: Vector3 = furniture.get_size()
	var height := maxf(size.y, min_pick_height) + margin
	var box := AABB(
		Vector3(r.position.x - margin, 0.0, r.position.y - margin),
		Vector3(r.size.x + margin * 2.0, height, r.size.y + margin * 2.0))
	var hit = box.intersects_ray(origin, dir)
	if hit == null:
		return -1.0
	return origin.distance_to(hit)

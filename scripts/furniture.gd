@tool
extends Node3D
## 방에 놓인 가구 하나.
## 지금은 카탈로그 크기의 색깔 상자로 표시한다. (7단계에서 Blender 모델로 교체)
##
## 노드 위치 = 가구 바닥 사각형의 중심 (바닥 높이 0)

var item: Dictionary = {}   ## 배치 정보: id, catalogId, x, z, rot
var def: Dictionary = {}    ## 카탈로그 정의: name, size, layer, color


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

	sync_transform()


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
	var s := get_size()
	var w := s.x
	var d := s.z
	if get_rot() % 2 == 1:
		w = s.z
		d = s.x
	return Rect2(position.x - w / 2.0, position.z - d / 2.0, w, d)


## "furniture"(일반 가구) 또는 "floorCover"(러그처럼 다른 가구와 겹쳐도 되는 깔개)
func get_layer() -> String:
	return str(def.get("layer", "furniture"))


func get_display_name() -> String:
	return str(def.get("name", item.get("catalogId", "")))

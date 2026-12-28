@tool
extends Node3D
## 카탈로그와 방 배치 데이터를 읽어서 가구 노드들을 만든다.
##
## 데이터 구조
##   카탈로그 (가구 종류 정의): data/catalog.json
##   방 배치 (무엇이 어디에 놓였나): 저장 파일(RoomStore)을 먼저 읽고,
##     없을 때만 기본 배치 data/default_room.json을 쓴다.
##     에디터 화면에서는 항상 기본 배치를 보여 준다.

const FurnitureScript := preload("res://scripts/furniture.gd")

@export_file("*.json") var catalog_path: String = "res://data/catalog.json"
@export_file("*.json") var layout_path: String = "res://data/default_room.json"
## 저장된 방을 불러올 RoomStore (실행 중에만 사용)
@export var room_store_path: NodePath

var catalog: Dictionary = {}     ## catalogId -> 가구 정의
var layout: Dictionary = {}      ## 방 배치 데이터 전체 (ownerId, items ...)
var _materials: Dictionary = {}  ## 색 -> 재질. 같은 색 가구는 재질 하나를 공유한다.


func _ready() -> void:
	var catalog_data := _load_json(catalog_path)
	catalog = catalog_data.get("items", {})
	var default_layout := _load_json(layout_path)
	var store = null
	if not Engine.is_editor_hint():
		store = get_node_or_null(room_store_path)
	if store != null:
		layout = store.load_layout(default_layout)
	else:
		layout = default_layout
	var items: Array = layout.get("items", [])
	for item in items:
		if item is Dictionary:
			_spawn(item)


func _spawn(item: Dictionary):
	var catalog_id := str(item.get("catalogId", ""))
	if not catalog.has(catalog_id):
		push_warning("카탈로그에 없는 가구: " + catalog_id)
		return null
	var def: Dictionary = catalog[catalog_id]
	var node = FurnitureScript.new()
	add_child(node)
	node.setup(item, def, _material_for(str(def.get("color", "#FFFFFF"))))
	return node


## 가구를 방에서 뺀다. 배치 데이터에서 지우고, 화면에서는 작아지며 사라진다.
## 되돌리기용 기록 {item, index}를 반환한다.
func remove_furniture(node) -> Dictionary:
	var items: Array = layout.get("items", [])
	var index := -1
	for i in items.size():
		if is_same(items[i], node.item):
			index = i
			break
	if index >= 0:
		items.remove_at(index)
	# 사라지는 애니메이션 동안 가구 판정·겹침 검사에 걸리지 않도록 가구 목록에서 먼저 뺀다.
	remove_child(node)
	get_parent().add_child(node)
	node.vanish_and_free()
	return {"item": node.item, "index": index}


## 카탈로그의 가구를 새로 놓는다. 배치 데이터에 추가하고 화면에 톡 나타난다.
func add_furniture(catalog_id: String, center: Vector2, rot: int = 0):
	if not layout.has("items"):
		layout["items"] = []
	var items: Array = layout["items"]
	var item := {
		"id": _new_id(catalog_id, items),
		"catalogId": catalog_id,
		"x": center.x,
		"z": center.y,
		"rot": rot,
	}
	items.append(item)
	var node = _spawn(item)
	if node != null:
		node.appear()
	return node


## 겹치지 않는 새 id. 예) desk_basic-1, desk_basic-2 ...
func _new_id(catalog_id: String, items: Array) -> String:
	var used := {}
	for it in items:
		used[str(it.get("id", ""))] = true
	var n := 1
	while used.has("%s-%d" % [catalog_id, n]):
		n += 1
	return "%s-%d" % [catalog_id, n]


## remove_furniture가 돌려준 기록으로 가구를 원래 자리, 원래 방향 그대로 되살린다.
func restore_furniture(record: Dictionary):
	var items: Array = layout.get("items", [])
	var item: Dictionary = record["item"]
	var index: int = clampi(int(record.get("index", items.size())), 0, items.size())
	items.insert(index, item)
	var node = _spawn(item)
	if node != null:
		node.appear()
	return node


## 지금 방에 있는 가구 노드 목록
func get_furniture() -> Array:
	return get_children()


func _material_for(hex: String) -> StandardMaterial3D:
	if _materials.has(hex):
		return _materials[hex]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.html(hex)
	mat.roughness = 0.9
	_materials[hex] = mat
	return mat


func _load_json(path: String) -> Dictionary:
	var res := load(path)
	if res is JSON:
		var data = (res as JSON).data
		if data is Dictionary:
			return data
	push_error("JSON 파일을 읽을 수 없음: " + path)
	return {}

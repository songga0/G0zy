@tool
extends Node3D
## 카탈로그와 방 배치 데이터를 읽어서 가구 노드들을 만든다.
##
## 데이터 구조
##   카탈로그 (가구 종류 정의): data/catalog.json
##   방 배치 (무엇이 어디에 놓였나): data/default_room.json
##     → 5단계에서 저장 파일(user://)을 먼저 읽고, 없을 때만 기본 배치를 쓰도록 바꾼다.

const FurnitureScript := preload("res://scripts/furniture.gd")

@export_file("*.json") var catalog_path: String = "res://data/catalog.json"
@export_file("*.json") var layout_path: String = "res://data/default_room.json"

var catalog: Dictionary = {}     ## catalogId -> 가구 정의
var layout: Dictionary = {}      ## 방 배치 데이터 전체 (ownerId, items ...)
var _materials: Dictionary = {}  ## 색 -> 재질. 같은 색 가구는 재질 하나를 공유한다.


func _ready() -> void:
	var catalog_data := _load_json(catalog_path)
	catalog = catalog_data.get("items", {})
	layout = _load_json(layout_path)
	var items: Array = layout.get("items", [])
	for item in items:
		if item is Dictionary:
			_spawn(item)


func _spawn(item: Dictionary) -> void:
	var catalog_id := str(item.get("catalogId", ""))
	if not catalog.has(catalog_id):
		push_warning("카탈로그에 없는 가구: " + catalog_id)
		return
	var def: Dictionary = catalog[catalog_id]
	var node = FurnitureScript.new()
	add_child(node)
	node.setup(item, def, _material_for(str(def.get("color", "#FFFFFF"))))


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

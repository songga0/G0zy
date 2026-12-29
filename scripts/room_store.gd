extends Node
## 방 배치 데이터를 기기에 저장하고 불러온다.
##
## - 저장 위치: user://rooms/<ownerId>.json  (앱 전용 저장 공간)
##     Mac 개발 중: ~/Library/Application Support/Godot/app_userdata/G0zy/rooms/
## - 형식은 data/default_room.json과 같다. (나중에 친구 방도 같은 형식으로 주고받는다)
## - 가구를 놓기·돌리기·지우기·추가·되돌리기가 끝날 때마다 자동 저장한다. 저장 버튼은 없다.
## - 끄는 도중의 위치처럼 "완성되지 않은 상태"는 저장하지 않는다.

const SAVE_DIR := "user://rooms"
const SCHEMA_VERSION := 2

@export var placement_path: NodePath
@export var furniture_root_path: NodePath
## 지금은 사용자가 나 하나뿐. 친구 방을 불러올 때 이 값만 바뀐다.
@export var owner_id: String = "me"

var _save_queued := false


func _ready() -> void:
	var placement = get_node_or_null(placement_path)
	if placement == null:
		return
	placement.furniture_moved.connect(func(_f): request_save())
	placement.furniture_added.connect(func(_f): request_save())
	placement.furniture_deleted.connect(func(_n): request_save())
	placement.furniture_restored.connect(func(_f): request_save())


## 앱이 백그라운드로 가거나(iPhone 홈 이동) 창이 닫히기 직전에 즉시 저장한다.
## iOS는 백그라운드 앱을 예고 없이 종료할 수 있어서, 나중으로 미루지 않고 바로 쓴다.
func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST:
			var placement = get_node_or_null(placement_path)
			if placement != null and placement.is_dragging():
				placement.end_drag()   # 끄던 가구는 마지막 괜찮은 자리로 정리한 뒤 저장
			save_now()


## 저장된 방이 있으면 그것을, 없거나 읽을 수 없으면 기본 배치를 돌려준다.
func load_layout(default_layout: Dictionary) -> Dictionary:
	var path := _save_path()
	if FileAccess.file_exists(path):
		var data = JSON.parse_string(FileAccess.get_file_as_string(path))
		if data is Dictionary and data.get("items") is Array \
				and int(data.get("schemaVersion", 0)) == SCHEMA_VERSION:
			print("[저장소] 저장된 방을 불러옴: ", ProjectSettings.globalize_path(path))
			return data
		push_warning("[저장소] 저장 파일을 읽을 수 없어 기본 배치로 시작: " + path)
	return default_layout.duplicate(true)


## 같은 프레임에 저장 요청이 여러 번 와도 한 번만 쓴다.
func request_save() -> void:
	if _save_queued:
		return
	_save_queued = true
	save_now.call_deferred()


func save_now() -> void:
	_save_queued = false
	var root = get_node_or_null(furniture_root_path)
	if root == null:
		return
	var layout: Dictionary = root.layout
	layout["schemaVersion"] = SCHEMA_VERSION
	layout["ownerId"] = owner_id

	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	# 임시 파일에 다 쓴 뒤 이름을 바꿔서, 쓰는 도중 앱이 꺼져도 기존 저장이 깨지지 않게 한다.
	var path := _save_path()
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("[저장소] 저장 실패: " + str(FileAccess.get_open_error()))
		return
	f.store_string(JSON.stringify(layout, "  "))
	f.close()
	DirAccess.rename_absolute(tmp, path)
	print("[저장소] 저장함 (가구 %d개)" % (layout.get("items", []) as Array).size())


func _save_path() -> String:
	return "%s/%s.json" % [SAVE_DIR, owner_id]

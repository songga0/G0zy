extends Node3D
## 방을 내려다보는 카메라.
## 카메라 위치를 직접 움직이지 않고, 네 개의 값으로 매번 계산한다.
##   yaw   : 좌우 회전 각도
##   pitch : 내려다보는 각도
##   zoom  : 확대 정도 (0 = 최대 축소, 1 = 최대 확대)
##   pivot : 바라보는 지점 (기본은 방 중심, 확대할수록 초점 쪽으로 이동)
##
## 2-3단계부터 입력은 InteractionController가 받고, 카메라는 명령만 수행한다.
##   hold()           손가락이 닿음. 관성 정지
##   release()        모든 손가락이 떨어짐. 필요하면 관성 시작
##   orbit_by(px)     가로로 px만큼 끌었을 때의 회전
##   set_focus_from_screen(pos)  화면의 한 점으로 확대 초점 정하기
##   set_focus_world(p)          방 안의 한 지점으로 확대 초점 정하기
##   zoom_by_ratio(r) 손가락 간격이 r배가 됐을 때의 확대·축소
##   zoom_step(s)     마우스 휠 한 칸 (개발용)

## 카메라가 움직이기 시작/완전히 멈출 때 알림. (나중에 RenderGovernor가 사용)
signal motion_started
signal motion_stopped
## 카메라의 수평 방향(방 중심 → 카메라)이 바뀔 때마다 알림. 벽 숨김에 사용한다.
signal view_changed(view_dir: Vector3)

@export var room_path: NodePath

@export_group("기본 시점")
@export_range(0.0, 360.0) var yaw_degrees: float = 45.0
@export_range(20.0, 80.0) var pitch_degrees: float = 48.0
## 기본 시점에서 방(벽 포함)이 화면 폭에서 차지하는 비율
@export_range(0.3, 1.0) var room_fill: float = 0.78
## 바라보는 지점이 놓일 세로 위치 (0 = 화면 맨 위, 0.5 = 정중앙)
@export_range(0.2, 0.6) var room_screen_y: float = 0.42

@export_group("확대·축소")
## 최대로 축소했을 때 방이 화면 폭에서 차지하는 비율
@export_range(0.3, 1.0) var room_fill_zoomed_out: float = 0.62
## 최대로 확대했을 때 화면 폭에 보이는 실제 너비 (미터). 침대 하나가 화면을 채우는 정도
@export var visible_width_zoomed_in: float = 2.2
## 확대 초점의 높이 (미터). 가구 높이쯤
@export var focus_height: float = 0.3
## 카메라는 벽 위로 최소 이만큼 떠 있어야 한다 (미터). 가구 속으로 들어가는 것 방지
@export var min_height_above_walls: float = 0.3

@export_group("회전 조작감")
## 화면 폭 전체를 드래그했을 때 회전하는 각도
@export var degrees_per_screen_width: float = 180.0
## 목표 값을 따라가는 속도 (클수록 즉각적)
@export var follow_speed: float = 18.0
## 관성 감속 정도 (클수록 빨리 멈춤)
@export var inertia_damping: float = 4.0

@onready var camera: Camera3D = $Camera3D

var _held := false              # 손가락이 화면에 닿아 있는 동안 true

# 회전
var _yaw: float                 # 현재 화면에 보이는 각도 (라디안)
var _target_yaw: float          # 따라가야 할 목표 각도
var _velocity := 0.0            # 회전 속도 (라디안/초), 관성에 사용
var _last_move_time := 0.0

# 확대·축소
var _zoom := 0.0
var _target_zoom := 0.0
var _default_zoom := 0.0        # 기본 시점(room_fill)에 해당하는 zoom 값
var _dist_out := 15.0           # zoom 0일 때 거리
var _dist_in := 3.5             # zoom 1일 때 거리

# 바라보는 지점
var _room_bounds := AABB()
var _room_center := Vector3.ZERO
var _wall_top := 2.4
var _focus := Vector3.ZERO      # 확대 초점 (바닥 위 focus_height 높이)
var _pivot := Vector3.ZERO      # 현재 바라보는 지점

var _moving := false


func _ready() -> void:
	_yaw = deg_to_rad(yaw_degrees)
	_target_yaw = _yaw
	_fit_to_room()
	_zoom = _default_zoom
	_target_zoom = _default_zoom
	_focus = Vector3(_room_center.x, focus_height, _room_center.z)
	_pivot = _target_pivot()
	get_viewport().size_changed.connect(_on_viewport_resized)
	_apply()
	_set_moving(false)


# ---------------------------------------------------------------- 명령 (InteractionController가 호출)

## 손가락이 닿음. 관성으로 돌고 있었다면 지금 보이는 각도에서 멈춘다.
func hold() -> void:
	_held = true
	_velocity = 0.0
	_target_yaw = _yaw
	_last_move_time = _now()
	_set_moving(true)


## 모든 손가락이 떨어짐. 떼기 직전까지 움직이고 있었다면 관성으로 계속 돈다.
func release() -> void:
	_held = false
	if _now() - _last_move_time > 0.08:
		_velocity = 0.0
	_set_moving(true)


## 가로로 pixels만큼 끌었을 때의 회전. 오른쪽으로 끌면 방이 오른쪽으로 돈다.
func orbit_by(pixels: float) -> void:
	var width := get_viewport().get_visible_rect().size.x
	var delta: float = -pixels / width * deg_to_rad(degrees_per_screen_width)
	_target_yaw += delta
	var t := _now()
	var dt := maxf(t - _last_move_time, 0.001)
	_velocity = lerpf(_velocity, delta / dt, 0.5)
	_last_move_time = t
	_set_moving(true)


## 손가락 간격이 ratio배가 되면 카메라 거리를 1/ratio배로.
func zoom_by_ratio(ratio: float) -> void:
	if ratio <= 0.0:
		return
	var dz := log(ratio) / (log(_dist_out) - log(_dist_in))
	_target_zoom = clampf(_target_zoom + dz, 0.0, 1.0)
	_set_moving(true)


## 마우스 휠 한 칸 (양수 = 확대). 개발용
func zoom_step(step: float) -> void:
	_target_zoom = clampf(_target_zoom + step, 0.0, 1.0)
	_set_moving(true)


## 화면의 한 점이 가리키는 바닥 위 지점을 확대 초점으로 정한다.
func set_focus_from_screen(screen_pos: Vector2) -> void:
	var origin := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	if dir.y > -0.001:
		return  # 바닥을 향하지 않는 방향 (하늘 쪽)
	var t := (focus_height - origin.y) / dir.y
	set_focus_world(origin + dir * t)


## 방 안의 한 지점을 확대 초점으로 정한다. (편집 중에는 선택한 가구 중심)
func set_focus_world(p: Vector3) -> void:
	# 방 바깥이면 방 안쪽 가장자리로 당긴다.
	var inner := _room_bounds.grow(-0.2)
	_focus = Vector3(
		clampf(p.x, inner.position.x, inner.end.x),
		focus_height,
		clampf(p.z, inner.position.z, inner.end.z))


## 카메라가 아직 움직이는 중인지 (관성, 부드럽게 따라가는 중 포함)
func is_moving() -> bool:
	return _moving


# ---------------------------------------------------------------- 내부 계산

## 방 크기로 최대 축소·기본·최대 확대 거리를 계산한다.
func _fit_to_room() -> void:
	var bounds := AABB(Vector3(-2, 0, -2), Vector3(4, 2.4, 4))
	var room := get_node_or_null(room_path)
	if room and room.has_method("get_bounds"):
		bounds = room.get_bounds()
	_room_bounds = bounds
	_room_center = bounds.get_center()
	_wall_top = bounds.end.y

	# camera.keep_aspect = 가로 기준이므로 fov는 가로 시야각이다.
	var tan_half := tan(deg_to_rad(camera.fov) / 2.0)
	var radius := bounds.size.length() / 2.0
	_dist_out = radius / (room_fill_zoomed_out * tan_half)
	_dist_in = visible_width_zoomed_in / (2.0 * tan_half)
	var dist_default := radius / (room_fill * tan_half)
	_default_zoom = _distance_to_zoom(dist_default)


func _on_viewport_resized() -> void:
	_fit_to_room()
	_apply()


func _process(delta: float) -> void:
	# 관성: 손을 뗀 뒤 남은 속도로 계속 돌면서 점점 감속
	if not _held and _velocity != 0.0:
		_target_yaw += _velocity * delta
		_velocity *= exp(-inertia_damping * delta)
		if absf(_velocity) < 0.02:
			_velocity = 0.0

	# 현재 값이 목표 값을 부드럽게 따라감
	var k := 1.0 - exp(-follow_speed * delta)
	var pivot_goal := _target_pivot()
	_yaw = lerpf(_yaw, _target_yaw, k)
	_zoom = lerpf(_zoom, _target_zoom, k)
	_pivot = _pivot.lerp(pivot_goal, k)
	_apply()

	# 손가락이 없고 모든 값이 목표에 도달했으면 매 프레임 계산을 끈다.
	var settled := absf(_target_yaw - _yaw) < 0.0005 \
		and absf(_target_zoom - _zoom) < 0.0005 \
		and _pivot.distance_to(pivot_goal) < 0.001
	if not _held and _velocity == 0.0 and settled:
		_yaw = _target_yaw
		_zoom = _target_zoom
		_pivot = pivot_goal
		_apply()
		_set_moving(false)


## 기본 시점 이하로 축소하면 방 중심, 확대할수록 초점 쪽으로 이동한 지점.
## 그래서 어디를 확대했든 끝까지 축소하면 항상 방 전체가 가운데로 돌아온다.
func _target_pivot() -> Vector3:
	var t := clampf((_target_zoom - _default_zoom) / (1.0 - _default_zoom), 0.0, 1.0)
	return _room_center.lerp(_focus, t)


func _apply() -> void:
	var pitch := deg_to_rad(pitch_degrees)
	var dist := _zoom_to_distance(_zoom)
	# 카메라 높이가 벽 높이보다 낮아지지 않도록 최소 거리 보장
	var min_dist := (_wall_top + min_height_above_walls - _pivot.y) / sin(pitch)
	dist = maxf(dist, min_dist)

	var dir := Vector3(cos(pitch) * sin(_yaw), sin(pitch), cos(pitch) * cos(_yaw))
	camera.global_position = _pivot + dir * dist
	camera.look_at(_pivot, Vector3.UP)

	# 바라보는 지점을 화면 중앙보다 위로: 카메라를 화면 아래 방향으로 평행이동
	var vp := get_viewport().get_visible_rect().size
	var visible_w := 2.0 * dist * tan(deg_to_rad(camera.fov) / 2.0)
	camera.v_offset = -(0.5 - room_screen_y) * visible_w * vp.y / vp.x

	view_changed.emit(Vector3(sin(_yaw), 0.0, cos(_yaw)))


## zoom 값(0~1)을 거리로. 로그 비율로 보간해서 어느 확대 상태에서든 같은 핀치가 비슷하게 느껴진다.
func _zoom_to_distance(z: float) -> float:
	return exp(lerpf(log(_dist_out), log(_dist_in), z))


func _distance_to_zoom(d: float) -> float:
	return (log(d) - log(_dist_out)) / (log(_dist_in) - log(_dist_out))


func _set_moving(value: bool) -> void:
	set_process(value)
	if value == _moving:
		return
	_moving = value
	RenderGovernor.set_active("camera", value)   # 움직이는 동안 화면을 계속 그리게
	if value:
		motion_started.emit()
	else:
		motion_stopped.emit()


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

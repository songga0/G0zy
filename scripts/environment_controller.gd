extends Node
## 방의 환경 상태(시간·해 위치·날씨)를 계산해서 방과 조명에 전달한다.
##
## 환경 상태 (Dictionary)
##   hour          : 현재 시각 (0~24, 소수)
##   sun_elevation : 해의 고도 (도). 0 = 지평선, 음수 = 밤
##   sun_azimuth   : 해의 방위 (도). 0 = 북, 90 = 동, 180 = 남, 270 = 서
##   condition     : 날씨 ("clear" 등, 6-3에서 사용)
##   intensity     : 날씨 강도 0~1 (6-3에서 사용)
##
## 창밖 하늘은 "이 방(집)"이 환경 상태를 받아서 그린다. (Room.apply_environment)
## 나중에 마을에서 집마다 다른 환경 상태를 넘기면 집마다 다른 하늘·날씨가 된다.
## 햇빛·주변광은 장면 전체에 하나라서 여기서 직접 바꾼다.
##
## 방 좌표의 방향: 북쪽 = -Z (창문 벽), 동쪽 = +X

signal environment_changed(state: Dictionary)

@export var sun_path: NodePath
@export var world_environment_path: NodePath
@export var room_path: NodePath

@export_group("위치 (6-4 전까지 서울)")
@export var latitude: float = 37.57
@export var longitude: float = 126.98

@export_group("갱신")
## 시간은 천천히 변하므로 이 간격(초)으로만 다시 계산한다. 그 사이에는 화면을 다시 그리지 않는다
@export var update_seconds: float = 60.0
## 햇빛이 이 고도(도)보다 낮게 비추지 않게 한다. (너무 낮으면 그림자가 방을 가로질러 길어진다)
@export var min_light_elevation: float = 15.0

## 0 이상이면 실제 시각 대신 이 시각을 쓴다. (디버그 시간 슬라이더)
var override_hour := -1.0
var state: Dictionary = {}

@onready var _sun: DirectionalLight3D = get_node(sun_path)
@onready var _world_env: WorldEnvironment = get_node(world_environment_path)
@onready var _room = get_node_or_null(room_path)


func _ready() -> void:
	var timer := Timer.new()
	timer.wait_time = update_seconds
	timer.timeout.connect(update_now)
	add_child(timer)
	timer.start()
	update_now()


## 디버그: 특정 시각으로 고정. 음수를 넣으면 실제 시각을 따라간다.
func set_override_hour(hour: float) -> void:
	override_hour = hour
	update_now()


func is_realtime() -> bool:
	return override_hour < 0.0


func update_now() -> void:
	var now := Time.get_datetime_dict_from_system()   # 기기의 현지 시각
	var hour: float = now.hour + now.minute / 60.0 + now.second / 3600.0
	if override_hour >= 0.0:
		hour = override_hour
	var sun := _sun_position(_day_of_year(now), hour)
	state = {
		"hour": hour,
		"sun_elevation": sun.x,
		"sun_azimuth": sun.y,
		"condition": "clear",
		"intensity": 0.0,
	}
	_apply_lighting()
	if _room != null:
		_room.apply_environment(state)
	environment_changed.emit(state)
	RenderGovernor.pulse()   # 바뀐 모습을 한 번 그리기


# ---------------------------------------------------------------- 조명

func _apply_lighting() -> void:
	var elev: float = state.sun_elevation
	var azim: float = state.sun_azimuth
	var day := smoothstep(-3.0, 8.0, elev)   # 0 = 밤, 1 = 낮

	# 햇빛: 해가 지면 끄고(그림자 계산도 생략), 낮게 뜰수록 따뜻한 색
	_sun.visible = day > 0.01
	_sun.light_energy = 0.8 * day
	var warm := 1.0 - smoothstep(5.0, 25.0, elev)
	_sun.light_color = Color(0.98, 0.98, 1.0).lerp(Color(1.0, 0.82, 0.74), warm)

	# 햇빛 방향: 실제 해의 방위를 따르되, 너무 낮은 각도는 제한
	var el := deg_to_rad(maxf(elev, min_light_elevation))
	var az := deg_to_rad(azim)
	var to_sun := Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el))
	var origin := Vector3(0, 4, 0)
	_sun.look_at_from_position(origin, origin - to_sun, Vector3.UP)

	# 주변광과 방 바깥 배경: 밤에는 어둡고 차가운 남색
	var env := _world_env.environment
	env.ambient_light_energy = lerpf(0.2, 0.45, day)
	env.ambient_light_color = Color(0.55, 0.6, 0.85).lerp(Color(0.9, 0.93, 1.0), day)
	env.background_color = Color("#1C2036").lerp(Color("#E4E7ED"), day)


# ---------------------------------------------------------------- 해 위치 계산

## 해의 고도·방위 (도). NOAA 간이 공식. 오차 1° 안팎으로 이 용도에는 충분하다.
func _sun_position(day_of_year: int, hour: float) -> Vector2:
	var tz_hours: float = Time.get_time_zone_from_system().bias / 60.0
	var g := TAU / 365.0 * (day_of_year - 1 + (hour - 12.0) / 24.0)
	var eqtime := 229.18 * (0.000075 + 0.001868 * cos(g) - 0.032077 * sin(g)
		- 0.014615 * cos(2 * g) - 0.040849 * sin(2 * g))
	var decl := 0.006918 - 0.399912 * cos(g) + 0.070257 * sin(g) \
		- 0.006758 * cos(2 * g) + 0.000907 * sin(2 * g) \
		- 0.002697 * cos(3 * g) + 0.00148 * sin(3 * g)
	var true_solar_min := hour * 60.0 + eqtime + 4.0 * longitude - 60.0 * tz_hours
	var ha := deg_to_rad(true_solar_min / 4.0 - 180.0)   # 시간각
	var lat := deg_to_rad(latitude)
	var cos_zen := sin(lat) * sin(decl) + cos(lat) * cos(decl) * cos(ha)
	var zen := acos(clampf(cos_zen, -1.0, 1.0))
	var elevation := 90.0 - rad_to_deg(zen)
	var azimuth := rad_to_deg(atan2(sin(ha), cos(ha) * sin(lat) - tan(decl) * cos(lat))) + 180.0
	return Vector2(elevation, fposmod(azimuth, 360.0))


func _day_of_year(now: Dictionary) -> int:
	var jan1 := {"year": now.year, "month": 1, "day": 1, "hour": 0, "minute": 0, "second": 0}
	var today := {"year": now.year, "month": now.month, "day": now.day, "hour": 0, "minute": 0, "second": 0}
	var diff := Time.get_unix_time_from_datetime_dict(today) - Time.get_unix_time_from_datetime_dict(jan1)
	return int(diff / 86400) + 1

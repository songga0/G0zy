@tool
extends RefCounted
## 해의 높이(고도, 도)에 따른 창밖 하늘색.
## 위쪽 색(top)과 아래쪽 색(bottom)으로 그라데이션을 만든다.
## 키프레임 사이는 부드럽게 섞는다. 아침·저녁은 같은 색을 쓴다.
##
## 쿨톤 컨셉: 낮은 맑은 하늘색, 해 뜨고 질 때는 핑크, 밤은 짙은 남색

const KEYS := [
	# [해 고도(도), 위쪽 색, 아래쪽 색]
	[-12.0, Color("#0B1026"), Color("#1B2347")],   # 밤
	[-6.0,  Color("#1E2452"), Color("#5A4B84")],   # 박명 (보라)
	[-1.0,  Color("#4A5A9E"), Color("#E9A6BE")],   # 해 뜨고 질 때 (핑크)
	[6.0,   Color("#7FA7E0"), Color("#F4C9D6")],   # 낮게 뜬 해
	[15.0,  Color("#7DB7EE"), Color("#D3E8FA")],   # 낮
]


## [위쪽 색, 아래쪽 색]
static func colors_for(elevation: float) -> Array:
	if elevation <= KEYS[0][0]:
		return [KEYS[0][1], KEYS[0][2]]
	for i in range(1, KEYS.size()):
		var hi: Array = KEYS[i]
		if elevation <= hi[0]:
			var lo: Array = KEYS[i - 1]
			var t := smoothstep(lo[0], hi[0], elevation)
			return [(lo[1] as Color).lerp(hi[1], t), (lo[2] as Color).lerp(hi[2], t)]
	var last: Array = KEYS[KEYS.size() - 1]
	return [last[1], last[2]]

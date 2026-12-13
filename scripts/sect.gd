class_name Sect
extends RefCounted

## 修仙势力：三套独立资源（军力 military / 灵源 spirit / 底蕴 heritage）
## + 大帝证道进度 + 外交状态 + 事件标记。
## 注意：name 为 RefCounted 自定义字段（RefCounted/Object 没有 name 属性，可安全使用）。

const MAX_RELICS := 3          # 证道所需帝迹数量
const EMPEROR_HERITAGE := 100.0  # 触发天劫所需底蕴

var name: String = ""
var color: Color = Color.WHITE

var military: float = 40.0     # 军力：开战、夺地、防守
var spirit: float = 40.0       # 灵源：扩张、维持领地、供养宗门
var heritage: float = 30.0     # 底蕴：证道、解锁高级机缘、传承根基（legacy）
var expansion: float = 0.5     # 扩张倾向 0~1

var path_type: String = "剑修"
var cells: Array[Vector2i] = []
var hq: Vector2i = Vector2i.ZERO
var alive: bool = true
var ruin_heritage: float = 0.0   # 陨落后封存的残脉底蕴，用于旧脉复苏
var fall_year: int = -1
var founded_step: int = 0       # 立宗回合（用于新宗庇护）

# 性格 / 行为权重
var aggression: float = 0.5    # 侵略
var greed: float = 0.5         # 贪欲
var caution: float = 0.5       # 谨慎
var honor: float = 0.5         # 信义
var unity: float = 0.6         # 团结
var imperial_interest: float = 0.5  # 向道之心

var reputation: float = 0.0

# 大帝进度
var relics: int = 0
var is_emperor: bool = false
var emperor_tribulation_ready: bool = false
var tribulation_progress: float = 0.0

# 外交
var allies: Array[int] = []
var grudges: Dictionary = {}   # key: 对手索引(int) -> 仇恨值(float)


func _init(p_name: String, p_color: Color, p_military: float, p_spirit: float,
		p_heritage: float, p_expansion: float, p_path: String) -> void:
	name = p_name
	color = p_color
	military = p_military
	spirit = p_spirit
	heritage = p_heritage
	expansion = p_expansion
	path_type = p_path

	aggression = randf_range(0.2, 0.8)
	greed = randf_range(0.2, 0.8)
	caution = randf_range(0.2, 0.8)
	honor = randf_range(0.2, 0.8)
	unity = randf_range(0.4, 0.9)
	imperial_interest = randf_range(0.3, 0.8)


func power() -> float:
	return military + spirit * 0.55 + heritage * 0.4


func cell_count() -> int:
	return cells.size()


func has_ally(idx: int) -> bool:
	return allies.has(idx)


func set_ally(idx: int) -> void:
	if idx >= 0 and not allies.has(idx):
		allies.append(idx)


func drop_ally(idx: int) -> void:
	allies.erase(idx)


func grudge_with(idx: int) -> float:
	if not grudges.has(idx):
		return 0.0
	return float(grudges[idx])


func add_grudge(idx: int, amount: float) -> void:
	grudges[idx] = clampf(grudge_with(idx) + amount, 0.0, 100.0)


func decay_grudge(idx: int, amount: float) -> void:
	var v := grudge_with(idx) - amount
	if v <= 0.5:
		grudges.erase(idx)
	else:
		grudges[idx] = v


func path_glyph() -> String:
	match path_type:
		"剑修":
			return "剑"
		"丹道":
			return "丹"
		"符箓":
			return "符"
		"体修":
			return "体"
		"御兽":
			return "兽"
		"阵道":
			return "阵"
		"魔道":
			return "魔"
		_:
			return "道"


func to_dict() -> Dictionary:
	var cell_list: Array = []
	for c in cells:
		cell_list.append([c.x, c.y])
	var ally_list: Array = []
	for a in allies:
		ally_list.append(int(a))
	var grudge_map: Dictionary = {}
	for k in grudges.keys():
		grudge_map[str(int(k))] = float(grudges[k])
	return {
		"name": name,
		"color": [color.r, color.g, color.b],
		"military": military,
		"spirit": spirit,
		"heritage": heritage,
		"expansion": expansion,
		"path": path_type,
		"hq": [hq.x, hq.y],
		"cells": cell_list,
		"alive": alive,
		"aggression": aggression,
		"greed": greed,
		"caution": caution,
		"honor": honor,
		"unity": unity,
		"imperial_interest": imperial_interest,
		"reputation": reputation,
		"relics": relics,
		"is_emperor": is_emperor,
		"ready": emperor_tribulation_ready,
		"progress": tribulation_progress,
		"allies": ally_list,
		"grudges": grudge_map,
		"ruin_heritage": ruin_heritage,
		"fall_year": fall_year,
		"founded": founded_step,
	}


func load_dict(d: Dictionary) -> void:
	name = str(d.get("name", name))
	var col: Array = d.get("color", [0.8, 0.8, 0.8]) as Array
	if col.size() >= 3:
		color = Color(float(col[0]), float(col[1]), float(col[2]))
	military = float(d.get("military", military))
	spirit = float(d.get("spirit", spirit))
	heritage = float(d.get("heritage", heritage))
	expansion = float(d.get("expansion", expansion))
	path_type = str(d.get("path", path_type))
	var h: Array = d.get("hq", [0, 0]) as Array
	if h.size() >= 2:
		hq = Vector2i(int(h[0]), int(h[1]))
	cells.clear()
	for item in (d.get("cells", []) as Array):
		var pair: Array = item as Array
		if pair.size() >= 2:
			cells.append(Vector2i(int(pair[0]), int(pair[1])))
	alive = bool(d.get("alive", true))
	aggression = float(d.get("aggression", aggression))
	greed = float(d.get("greed", greed))
	caution = float(d.get("caution", caution))
	honor = float(d.get("honor", honor))
	unity = float(d.get("unity", unity))
	imperial_interest = float(d.get("imperial_interest", imperial_interest))
	reputation = float(d.get("reputation", reputation))
	relics = int(d.get("relics", relics))
	is_emperor = bool(d.get("is_emperor", false))
	emperor_tribulation_ready = bool(d.get("ready", false))
	tribulation_progress = float(d.get("progress", 0.0))
	allies.clear()
	for a in (d.get("allies", []) as Array):
		allies.append(int(a))
	grudges.clear()
	var gd: Dictionary = d.get("grudges", {}) as Dictionary
	for k in gd.keys():
		grudges[int(str(k))] = float(gd[k])
	ruin_heritage = float(d.get("ruin_heritage", 0.0))
	fall_year = int(d.get("fall_year", -1))
	founded_step = int(d.get("founded", 0))

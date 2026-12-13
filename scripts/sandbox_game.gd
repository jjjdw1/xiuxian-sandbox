class_name SandboxGame
extends RefCounted

## 修仙势力沙盒核心推演（纯数据层，不依赖节点）
## 资源：军力 military / 灵源 spirit / 底蕴 heritage
## 规则：灵脉产出、接壤开战、同盟参战、反霸围剿、大帝渡劫、宗门重生、沙盒事件

const W := 38
const H := 26
const T_EMPTY := 0
const T_VEIN := 1
const T_BARREN := 2
const MAX_EMPERORS := 7
const TRIBULATION_TARGET := 100.0
const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

const BLUEPRINTS := [
	["太玄剑宗", "剑修", Color(0.36, 0.62, 1.0)],
	["丹霞谷", "丹道", Color(1.0, 0.56, 0.26)],
	["玄机阁", "阵道", Color(0.30, 0.86, 0.86)],
	["万兽山", "御兽", Color(0.58, 0.80, 0.32)],
	["天师符府", "符箓", Color(0.72, 0.46, 1.0)],
	["铁骨武宗", "体修", Color(0.92, 0.42, 0.36)],
	["寒月宫", "剑修", Color(0.62, 0.86, 1.0)],
	["紫阳道院", "丹道", Color(1.0, 0.80, 0.32)],
	["流云剑派", "剑修", Color(0.36, 0.92, 0.66)],
	["青木灵谷", "丹道", Color(0.26, 0.72, 0.42)],
	["血河教", "魔道", Color(0.86, 0.22, 0.32)],
	["白玉京", "符箓", Color(0.92, 0.92, 0.86)],
	["落霞书院", "阵道", Color(0.95, 0.62, 0.78)],
	["幽泉洞天", "魔道", Color(0.52, 0.32, 0.62)],
	["九黎苗疆", "御兽", Color(0.80, 0.70, 0.46)],
]

const NEW_SECT_NAMES := ["无相宗", "赤霄门", "枯荣寺", "苍梧剑庐", "听雨楼", "黑水盟", "金沙谷", "月轮教", "孤山道场", "鬼方洞"]
const NEW_PATHS := ["剑修", "丹道", "符箓", "体修", "御兽", "阵道"]

var rng := RandomNumberGenerator.new()
var world_seed := 0
var terrain := PackedInt32Array()
var richness := PackedFloat32Array()
var owner_id := PackedInt32Array()
var realm := PackedInt32Array()

var sects: Array[Sect] = []
var logs: Array[Dictionary] = []
var wars: Array[Dictionary] = []
var coalition: Array[int] = []
var war_cd: Dictionary = {}

var step_count := 0
var year := 1
var emperor_count := 0
var hegemon := -1

var last_event_step := -4
var last_war_check := 0
var last_diplo_check := 0
var last_rebirth_check := 0

var total_wars := 0
var fallen_sects := 0
var new_sects := 0


# ---------------------------------------------------------------- 基础查询

func _inb(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < W and y < H


func idx_of(c: Vector2i) -> int:
	return c.y * W + c.x


func tile_terrain(c: Vector2i) -> int:
	if not _inb(c.x, c.y):
		return T_BARREN
	return terrain[c.y * W + c.x]


func tile_richness(c: Vector2i) -> float:
	if not _inb(c.x, c.y):
		return 0.0
	return richness[c.y * W + c.x]


func owner_at(c: Vector2i) -> int:
	if not _inb(c.x, c.y):
		return -1
	return owner_id[c.y * W + c.x]


func is_realm(c: Vector2i) -> bool:
	if not _inb(c.x, c.y):
		return false
	return realm[c.y * W + c.x] == 1


func alive_indices() -> Array[int]:
	var out: Array[int] = []
	for i in range(sects.size()):
		if sects[i].alive:
			out.append(i)
	return out


func name_of(i: int) -> String:
	if i < 0 or i >= sects.size():
		return "—"
	return sects[i].name


func has_emperor() -> bool:
	for s in sects:
		if s.alive and s.is_emperor:
			return true
	return false


func _log(text: String, cat: String = "世情") -> void:
	logs.append({"year": year, "step": step_count, "text": text, "cat": cat})
	while logs.size() > 900:
		logs.pop_front()


# ---------------------------------------------------------------- 开局

func new_game(p_seed: int = 0) -> void:
	world_seed = p_seed
	if world_seed == 0:
		world_seed = int(Time.get_unix_time_from_system()) ^ (int(Time.get_ticks_msec()) << 3)
	rng.seed = world_seed

	terrain.resize(W * H)
	terrain.fill(T_EMPTY)
	richness.resize(W * H)
	richness.fill(0.0)
	owner_id.resize(W * H)
	owner_id.fill(-1)
	realm.resize(W * H)
	realm.fill(0)

	sects.clear()
	logs.clear()
	wars.clear()
	coalition.clear()
	war_cd.clear()

	step_count = 0
	year = 1
	emperor_count = 0
	hegemon = -1
	last_event_step = -4
	last_war_check = 0
	last_diplo_check = 0
	last_rebirth_check = 0
	total_wars = 0
	fallen_sects = 0
	new_sects = 0

	_generate_terrain()
	_spawn_sects()

	_log("天地初开（界域种子 %d）：十五宗门并起，大帝七席皆空。" % world_seed, "开端")
	_log("灵脉与秘境散落四野，诸宗将以扩张、结盟与战争改写疆域。", "开端")


func _generate_terrain() -> void:
	# 绝地：不可占的山障
	for _i in range(13):
		var c := Vector2i(rng.randi_range(2, W - 3), rng.randi_range(2, H - 3))
		var r := rng.randi_range(1, 2)
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) + absi(dy) > r:
					continue
				var x := c.x + dx
				var y := c.y + dy
				if _inb(x, y):
					terrain[y * W + x] = T_BARREN
	# 灵脉
	for _i in range(20):
		var c := Vector2i(rng.randi_range(1, W - 2), rng.randi_range(1, H - 2))
		var r := rng.randi_range(0, 1)
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) + absi(dy) > r:
					continue
				var x := c.x + dx
				var y := c.y + dy
				if not _inb(x, y):
					continue
				var k := y * W + x
				if terrain[k] == T_BARREN:
					continue
				terrain[k] = T_VEIN
				richness[k] = rng.randf_range(0.7, 1.5)
	# 秘境
	var placed := 0
	var tries := 0
	while placed < 8 and tries < 600:
		tries += 1
		var c := Vector2i(rng.randi_range(1, W - 2), rng.randi_range(1, H - 2))
		if terrain[c.y * W + c.x] != T_BARREN:
			realm[c.y * W + c.x] = 1
			placed += 1


func _spawn_sects() -> void:
	var used: Array[Vector2i] = []
	for b in BLUEPRINTS:
		var nm: String = str(b[0])
		var pth: String = str(b[1])
		var col: Color = b[2]
		var spot := _pick_spot(used, 4.5)
		var s := Sect.new(nm, col, rng.randf_range(42.0, 68.0), rng.randf_range(44.0, 66.0),
			rng.randf_range(26.0, 44.0), rng.randf_range(0.3, 0.7), pth)
		s.hq = spot
		_apply_path_bonus(s)
		sects.append(s)
		used.append(spot)
		_seed_cells(sects.size() - 1)


func _pick_spot(used: Array, min_dist: float) -> Vector2i:
	for _a in range(400):
		var c := Vector2i(rng.randi_range(2, W - 3), rng.randi_range(2, H - 3))
		if terrain[c.y * W + c.x] == T_BARREN:
			continue
		if owner_id[c.y * W + c.x] != -1:
			continue
		var ok := true
		for u in used:
			var uu: Vector2i = u
			if (c - uu).length() < min_dist:
				ok = false
				break
		if ok:
			return c
	for _b in range(2000):
		var c2 := Vector2i(rng.randi_range(1, W - 2), rng.randi_range(1, H - 2))
		if terrain[c2.y * W + c2.x] != T_BARREN and owner_id[c2.y * W + c2.x] == -1:
			return c2
	return Vector2i(W / 2, H / 2)


func _apply_path_bonus(s: Sect) -> void:
	match s.path_type:
		"剑修":
			s.military *= 1.15
			s.heritage *= 0.95
		"丹道":
			s.spirit *= 1.12
			s.heritage *= 1.05
		"符箓":
			s.heritage *= 1.20
		"体修":
			s.military *= 1.10
			s.spirit *= 0.95
		"御兽":
			s.military *= 1.05
			s.spirit *= 1.05
		"阵道":
			s.heritage *= 1.10
			s.spirit *= 1.05
		"魔道":
			s.military *= 1.10
			s.honor = minf(0.45, s.honor)
			s.aggression = maxf(0.55, s.aggression)


func _seed_cells(si: int) -> void:
	var s := sects[si]
	_claim_tile(si, s.hq, true)
	for d in DIRS:
		var n: Vector2i = s.hq + d
		if _inb(n.x, n.y) and terrain[n.y * W + n.x] != T_BARREN:
			_claim_tile(si, n, true)


func _claim_tile(si: int, c: Vector2i, free_tile: bool = false) -> bool:
	if not _inb(c.x, c.y):
		return false
	if si < 0 or si >= sects.size():
		return false
	var k := c.y * W + c.x
	if terrain[k] == T_BARREN:
		return false
	var prev := owner_id[k]
	if prev == si:
		return false
	if prev >= 0 and not free_tile:
		return false
	# 疆域上限：战争夺地同样受统治上限约束，杜绝无限滚雪球
	if free_tile and prev != si and sects[si].cells.size() >= _cell_cap(sects[si]) + 20:
		return false
	if prev >= 0 and prev < sects.size():
		sects[prev].cells.erase(c)
	owner_id[k] = si
	var s := sects[si]
	if not s.cells.has(c):
		s.cells.append(c)
	return true


func _release_tile(si: int, c: Vector2i) -> void:
	if not _inb(c.x, c.y) or si < 0 or si >= sects.size():
		return
	var k := c.y * W + c.x
	if owner_id[k] == si:
		owner_id[k] = -1
	sects[si].cells.erase(c)


# ---------------------------------------------------------------- 每回合推演

func step() -> void:
	step_count += 1
	if step_count % 12 == 0:
		year += 1
		_log("—— 第 %d 年 ——" % year, "纪年")
	_update_economy()
	_update_expansion()
	_update_wars()
	if step_count - last_diplo_check >= 6:
		last_diplo_check = step_count
		_update_diplomacy()
	_update_emperors()
	if step_count % 4 == 0:
		_update_hegemon()
	_check_wars()
	_check_rebirth()
	_maybe_event()


func _update_economy() -> void:
	var emperor_present := has_emperor()
	for i in range(sects.size()):
		var s := sects[i]
		if not s.alive:
			continue
		var vein_gain := 0.0
		var realm_ct := 0
		for c in s.cells:
			if not _inb(c.x, c.y):
				continue
			var k := c.y * W + c.x
			if terrain[k] == T_VEIN:
				vein_gain += richness[k] * 1.2
			if realm[k] == 1:
				realm_ct += 1
		var over := maxf(0.0, float(s.cells.size()) - float(_cell_cap(s)))
		var income := 3.0 + vein_gain + float(s.cells.size()) * 0.20
		income *= 1.0 - clampf(over * 0.012, 0.0, 0.45)
		var upkeep := float(s.cells.size()) * 0.18 + over * 0.30
		s.spirit += income - upkeep
		var s_cap := 40.0 + float(s.cells.size()) * 8.0
		if s.spirit > s_cap:
			s.spirit = s_cap
		if s.spirit < 0.0:
			s.spirit = 0.0
			s.military -= 2.0
			if rng.randf() < 0.15:
				_lose_outer_cell(i)

		var gen_bonus := 1.30 if s.is_emperor else 1.0
		s.military += (1.15 + s.unity * 1.05) * gen_bonus
		s.military = maxf(4.0, s.military - over * 0.30)
		var cap := 45.0 + float(s.cells.size()) * 4.2 + minf(s.spirit, 200.0) * 0.1 - over * 2.2
		if s.military > cap:
			s.military = maxf(cap, s.military * 0.97)

		var h_gain := 0.18 + s.honor * 0.12 + float(s.relics) * 0.35 + float(realm_ct) * 0.5 + s.imperial_interest * 0.20
		if emperor_present and not s.is_emperor:
			h_gain -= 0.10
		if s.is_emperor:
			h_gain += 0.50
		var dim := clampf(1.0 - s.heritage / (60.0 + float(s.cells.size()) * 3.0), 0.04, 1.0)
		dim *= 1.0 - clampf(over * 0.02, 0.0, 0.5)
		s.heritage += maxf(0.02, h_gain * dim)

		if s.honor > 0.6:
			s.reputation = clampf(s.reputation + 0.06, -50.0, 100.0)
		else:
			s.reputation = clampf(s.reputation - 0.05, -50.0, 100.0)

		if s.relics < Sect.MAX_RELICS and s.heritage > 70.0 and realm_ct > 0:
			if rng.randf() < 0.004 * float(realm_ct):
				s.relics += 1
				_log("【帝迹】%s 借秘境灵机悟得一道帝迹（%d/%d）。" % [s.name, s.relics, Sect.MAX_RELICS], "大帝")


func _lose_outer_cell(i: int) -> void:
	var s := sects[i]
	if s.cells.size() <= 1:
		return
	var far := s.cells[0]
	var dist := -1.0
	for c in s.cells:
		var d := Vector2(c - s.hq).length()
		if d > dist:
			dist = d
			far = c
	_release_tile(i, far)
	if rng.randf() < 0.25 and terrain[far.y * W + far.x] != T_BARREN:
		terrain[far.y * W + far.x] = T_VEIN
		richness[far.y * W + far.x] = rng.randf_range(0.5, 0.9)
	_log("【荒废】%s 灵源枯竭，%s 一带领地失守。" % [s.name, _coord_text(far)], "世情")


func _coord_text(c: Vector2i) -> String:
	return "(%d,%d)" % [c.x, c.y]


func _update_expansion() -> void:
	for i in range(sects.size()):
		var s := sects[i]
		if not s.alive:
			continue
		if rng.randf() < 0.5 + s.expansion * 0.35:
			_expand(i)


func _cell_cap(s: Sect) -> int:
	return 16 + int(s.expansion * 30.0) + int(minf(s.military, 120.0) / 30.0)


func _expand(si: int) -> void:
	var s := sects[si]
	if s.spirit < 14.0:
		return
	# 战时灵源优先供给军需，无力开疆（守方会真正丢地）
	if _at_war(si):
		return
	var cap := _cell_cap(s)
	if s.cells.size() >= cap:
		return
	var candidates: Array[Vector2i] = []
	for c in s.cells:
		for d in DIRS:
			var n: Vector2i = c + d
			if not _inb(n.x, n.y):
				continue
			var k := n.y * W + n.x
			if terrain[k] == T_BARREN or owner_id[k] != -1:
				continue
			if not candidates.has(n):
				candidates.append(n)
	if candidates.is_empty():
		return

	var best := candidates[0]
	var best_score := -1.0e9
	for n in candidates:
		var k := n.y * W + n.x
		var score := 0.0
		if terrain[k] == T_VEIN:
			score += 9.0 + richness[k] * 3.0
		if realm[k] == 1:
			score += 6.0
		score -= float(absi(n.x - s.hq.x) + absi(n.y - s.hq.y)) * 0.35
		for oi in range(sects.size()):
			if oi == si or not sects[oi].alive:
				continue
			var os := sects[oi]
			var dist := (os.hq - n).length()
			if os.allies.has(si):
				score += 1.5
			else:
				score -= (os.military / maxf(4.0, dist)) * 0.09 * (0.4 + s.caution)
			if s.grudges.has(oi):
				score -= 1.5
		if score > best_score:
			best_score = score
			best = n

	var cost := 12.0 + float(s.cells.size()) * 1.0
	if s.spirit < cost:
		return
	if _claim_tile(si, best, false):
		s.spirit -= cost
		if terrain[best.y * W + best.x] == T_VEIN and rng.randf() < 0.35:
			_log("【扩张】%s 抢占灵脉要地 %s。" % [s.name, _coord_text(best)], "世情")


# ---------------------------------------------------------------- 战争

func _at_war(i: int) -> bool:
	for w in wars:
		if int(w["a"]) == i or int(w["b"]) == i:
			return true
		var side: Array = w["side"]
		if side.has(i):
			return true
	return false


func _adjacent_sects(a: int, b: int) -> bool:
	if a < 0 or b < 0 or a >= sects.size() or b >= sects.size():
		return false
	for c in sects[a].cells:
		for d in DIRS:
			var n: Vector2i = c + d
			if _inb(n.x, n.y) and owner_id[n.y * W + n.x] == b:
				return true
	return false


func _declare_war(ai: int, bi: int, is_coalition: bool = false) -> void:
	if ai < 0 or bi < 0 or ai >= sects.size() or bi >= sects.size():
		return
	if ai == bi or not sects[ai].alive or not sects[bi].alive or _at_war(ai):
		return
	# 新立宗门有庇护期，免遭围猎
	if not is_coalition and step_count - sects[bi].founded_step < 25:
		return
	var side: Array[int] = [ai]
	if is_coalition:
		for m in coalition:
			if m != bi and m < sects.size() and sects[m].alive and not sects[m].allies.has(bi):
				side.append(m)
	else:
		for y in sects[ai].allies:
			if y != bi and y >= 0 and y < sects.size() and sects[y].alive and not sects[y].allies.has(bi):
				if sects[y].grudge_with(bi) < 20.0:
					side.append(y)

	wars.append({
		"a": ai, "b": bi, "left": rng.randi_range(4, 6),
		"side": side, "coalition": is_coalition
	})
	total_wars += 1
	war_cd[ai] = step_count

	sects[ai].add_grudge(bi, 12.0)
	sects[bi].add_grudge(ai, 22.0)
	sects[bi].reputation = clampf(sects[bi].reputation - 3.0, -50.0, 100.0)

	if is_coalition:
		_log("【反霸】%s 率反霸同盟诸宗围剿霸主 %s。" % [sects[ai].name, sects[bi].name], "同盟")
	else:
		var reason := "扩张之争"
		if sects[ai].grudge_with(bi) > 15.0:
			reason = "旧怨难消"
		var extra := ""
		if side.size() > 1:
			extra = "（同盟援军随之而动）"
		_log("【开战】%s 以「%s」兴兵讨伐 %s%s。" % [sects[ai].name, reason, sects[bi].name, extra], "战争")


func _update_wars() -> void:
	if wars.is_empty():
		return
	for wi in range(wars.size() - 1, -1, -1):
		var w: Dictionary = wars[wi]
		var ai := int(w["a"])
		var bi := int(w["b"])
		if ai >= sects.size() or bi >= sects.size() or not sects[ai].alive or not sects[bi].alive:
			wars.remove_at(wi)
			continue

		var side: Array = w["side"]
		var def_side: Array[int] = [bi]
		for y in sects[bi].allies:
			if y >= 0 and y < sects.size() and y != ai and sects[y].alive and not side.has(y):
				if sects[y].grudge_with(ai) < 18.0:
					def_side.append(y)

		var atk := 0.0
		for m in side:
			var mi := int(m)
			if mi >= 0 and mi < sects.size() and sects[mi].alive:
				atk += sects[mi].military * (1.0 if mi == ai else 0.75)
		var dfn := 0.0
		for m in def_side:
			if m < sects.size() and sects[m].alive:
				dfn += sects[m].military * (1.0 if m == bi else 0.75)

		var pressure_a := clampf(dfn / maxf(1.0, atk), 0.2, 3.0)
		var pressure_b := clampf(atk / maxf(1.0, dfn), 0.2, 3.0)
		var rate_a := 0.028 * pressure_a * rng.randf_range(0.8, 1.25)
		var rate_b := 0.040 * pressure_b * rng.randf_range(0.8, 1.25)
		for m in side:
			var mi2 := int(m)
			if mi2 >= 0 and mi2 < sects.size() and sects[mi2].alive:
				var mult := 1.0 if mi2 == ai else 0.6
				sects[mi2].military = maxf(6.0, sects[mi2].military * (1.0 - rate_a * mult))
		for m in def_side:
			if m < sects.size() and sects[m].alive:
				var mult2 := 1.0 if m == bi else 0.55
				sects[m].military = maxf(4.0, sects[m].military * (1.0 - rate_b * mult2))

		if atk > dfn * 1.25:
			var take := 1
			if atk > dfn * 1.9:
				take = 2
			if atk > dfn * 2.6:
				take = 3
			_transfer_border(bi, ai, take)
			# 劫掠灵源：败者地脉受损，胜者得利
			var loot := minf(60.0, sects[bi].spirit * 0.25)
			sects[bi].spirit -= loot
			sects[ai].spirit += loot * 0.6
			sects[ai].add_grudge(bi, 2.0)
			# 兵临山门：残部寡不敌众则破宗
			if sects[bi].cells.size() <= 5 and atk > dfn * 1.3:
				_log("【破宗】%s 兵临山门，%s 残部崩散。" % [sects[ai].name, sects[bi].name], "战争")
				_destroy_sect(bi)
				wars.remove_at(wi)
				continue
			if sects[bi].cells.is_empty():
				_log("【克宗】%s 攻破 %s 山门。" % [sects[ai].name, sects[bi].name], "战争")
				_destroy_sect(bi)
				wars.remove_at(wi)
				continue
		elif dfn > atk * 1.2:
			_transfer_border(ai, bi, 1)
			if sects[ai].cells.is_empty():
				_log("【反噬】%s 溃败，山门失守。" % sects[ai].name, "战争")
				_destroy_sect(ai)
				wars.remove_at(wi)
				continue

		w["left"] = int(w["left"]) - 1
		if int(w["left"]) <= 0:
			_log("【停战】%s 与 %s 罢兵，疆界重定。" % [sects[ai].name, sects[bi].name], "战争")
			wars.remove_at(wi)


func _transfer_border(from_i: int, to_i: int, count: int) -> void:
	if from_i < 0 or to_i < 0 or from_i >= sects.size() or to_i >= sects.size():
		return
	var cands: Array[Vector2i] = []
	for c in sects[from_i].cells:
		for d in DIRS:
			var n: Vector2i = c + d
			if _inb(n.x, n.y) and owner_id[n.y * W + n.x] == to_i:
				cands.append(c)
				break
	if cands.is_empty():
		return
	var hq := sects[to_i].hq
	var sorted: Array[Vector2i] = []
	for c in cands:
		var pos := 0
		while pos < sorted.size() and (sorted[pos] - hq).length_squared() <= (c - hq).length_squared():
			pos += 1
		sorted.insert(pos, c)
	var moved := 0
	for c in sorted:
		if moved >= count:
			break
		_release_tile(from_i, c)
		_claim_tile(to_i, c, true)
		moved += 1


func _destroy_sect(i: int) -> void:
	if i < 0 or i >= sects.size():
		return
	var s := sects[i]
	if not s.alive:
		return
	for c in s.cells:
		if _inb(c.x, c.y):
			var k := c.y * W + c.x
			if owner_id[k] == i:
				owner_id[k] = -1
	s.cells.clear()
	s.alive = false
	s.fall_year = year
	s.ruin_heritage = s.heritage
	s.is_emperor = false
	s.emperor_tribulation_ready = false
	s.tribulation_progress = 0.0
	s.relics = 0
	s.allies.clear()
	if i == hegemon:
		hegemon = -1
		coalition.clear()
	else:
		coalition.erase(i)
	fallen_sects += 1
	_log("【陨落】%s 宗祚断绝，山门化为废墟，残脉底蕴 %.0f 封存故地。" % [s.name, s.ruin_heritage], "战争")


# ---------------------------------------------------------------- 外交

func _update_diplomacy() -> void:
	for i in range(sects.size()):
		if not sects[i].alive:
			continue
		var keys: Array = sects[i].grudges.keys()
		for k in keys:
			sects[i].decay_grudge(int(k), 0.8)

	var alive := alive_indices()
	for ai in alive:
		for bi in alive:
			if ai == bi:
				continue
			var a := sects[ai]
			var b := sects[bi]
			if a.allies.has(bi):
				if a.grudge_with(bi) > 24.0:
					a.drop_ally(bi)
					b.drop_ally(ai)
					a.add_grudge(bi, 5.0)
					_log("【同盟】%s 与 %s 盟约破裂，反目成仇。" % [a.name, b.name], "同盟")
				continue
			if a.grudge_with(bi) > 12.0:
				continue
			if a.honor < 0.35 or b.honor < 0.35:
				continue
			if a.allies.size() >= 3 or b.allies.size() >= 3:
				continue
			# 远交近攻：直接接壤者互为边患，不结盟（反霸同盟另由 _form_coalition 处理）
			if _adjacent_sects(ai, bi):
				continue
			var shared_enemy := false
			for e in a.grudges.keys():
				if b.grudges.has(e) and int(e) != ai and int(e) != bi:
					shared_enemy = true
					break
			var chance := 0.14 + a.honor * 0.12 + (0.08 if shared_enemy else 0.0)
			if rng.randf() < chance:
				a.set_ally(bi)
				b.set_ally(ai)
				_log("【结盟】%s 与 %s 歃血为盟，共御外敌。" % [a.name, b.name], "同盟")


# ---------------------------------------------------------------- 大帝与霸主

func _update_emperors() -> void:
	for i in range(sects.size()):
		var s := sects[i]
		if not s.alive or s.is_emperor:
			continue
		if s.relics >= Sect.MAX_RELICS and s.heritage >= Sect.EMPEROR_HERITAGE:
			if not s.emperor_tribulation_ready:
				s.emperor_tribulation_ready = true
				_log("【帝迹】%s 集齐三道帝迹、底蕴圆满，天劫将至。" % s.name, "大帝")
			if emperor_count >= MAX_EMPERORS:
				continue
			s.tribulation_progress += 1.6 + s.heritage * 0.004 + s.unity * 1.2
			if s.tribulation_progress >= TRIBULATION_TARGET:
				_resolve_tribulation(i)


func _resolve_tribulation(i: int) -> void:
	var s := sects[i]
	if emperor_count >= MAX_EMPERORS:
		s.tribulation_progress = 60.0
		_log("【天劫】%s 引动天劫，然大帝七席已满，雷云无功而散。" % s.name, "大帝")
		return
	var chance := clampf(0.15 + minf(0.35, s.heritage / 700.0) + s.unity * 0.15 + float(s.relics) * 0.02, 0.05, 0.72)
	if rng.randf() < chance:
		s.is_emperor = true
		emperor_count += 1
		s.heritage = maxf(15.0, s.heritage * 0.35)
		s.tribulation_progress = 0.0
		s.reputation = clampf(s.reputation + 25.0, -50.0, 100.0)
		_log("【大帝】%s 渡劫成功，登临大帝之位（帝位 %d/%d），诸宗气运受压。" % [s.name, emperor_count, MAX_EMPERORS], "大帝")
	else:
		s.heritage *= 0.42
		s.tribulation_progress = 0.0
		s.relics = maxi(0, s.relics - 1)
		s.military *= 0.80
		_log("【天劫】%s 渡劫失败，底蕴重创、军力折损，帝途受阻。" % s.name, "大帝")


func _update_hegemon() -> void:
	var alive := alive_indices()
	if alive.is_empty():
		hegemon = -1
		coalition.clear()
		return
	var total := 0.0
	var top_i := -1
	var top_p := -1.0
	for i in alive:
		var p := sects[i].power()
		total += p
		if p > top_p:
			top_p = p
			top_i = i
	if top_i < 0:
		return
	var mean := total / float(alive.size())
	if top_p > mean * 1.55 and sects[top_i].cells.size() >= 12:
		if hegemon != top_i:
			hegemon = top_i
			coalition.clear()
			_log("【霸主】%s 势压诸宗，成为众矢之的。" % sects[top_i].name, "霸主")
			_form_coalition()
	else:
		if hegemon >= 0 and (not sects[hegemon].alive or top_p < mean * 1.45):
			_log("【霸主】%s 之势已衰，反霸同盟自行解散。" % name_of(hegemon), "同盟")
			hegemon = -1
			coalition.clear()


func _form_coalition() -> void:
	if hegemon < 0:
		return
	coalition.clear()
	for i in range(sects.size()):
		if i == hegemon or not sects[i].alive:
			continue
		var s := sects[i]
		if s.honor < 0.30:
			continue
		if s.grudge_with(hegemon) > 22.0:
			continue
		if s.allies.has(hegemon):
			continue
		coalition.append(i)
	if coalition.size() < 2:
		coalition.clear()
		return
	var leader_ix: int = coalition[0]
	for i in coalition:
		if i != leader_ix:
			sects[i].set_ally(leader_ix)
			sects[leader_ix].set_ally(i)
	var names := ""
	for i in coalition:
		names += sects[i].name + "、"
	_log("【反霸同盟】%s结成同盟，共讨霸主 %s。" % [names, sects[hegemon].name], "同盟")


func _check_wars() -> void:
	if step_count - last_war_check < 3:
		return
	last_war_check = step_count

	# 反霸同盟合力围剿
	if hegemon >= 0 and coalition.size() >= 2 and not _at_war(hegemon):
		var combined := 0.0
		var leader := -1
		for i in coalition:
			if i >= 0 and i < sects.size() and sects[i].alive:
				combined += sects[i].military
				if leader < 0:
					leader = i
		if leader >= 0 and combined > sects[hegemon].military * 1.05 and rng.randf() < 0.55:
			_declare_war(leader, hegemon, true)
			return

	var alive := alive_indices()
	for ai in alive:
		var a := sects[ai]
		if _at_war(ai) or a.military < 24.0:
			continue
		if step_count - int(war_cd.get(ai, -9999)) < 34:
			continue
		var best_target := -1
		var best_score := 0.0
		for bi in alive:
			if ai == bi:
				continue
			var b := sects[bi]
			if a.allies.has(bi) or b.allies.has(ai):
				continue
			if coalition.has(ai) and coalition.has(bi):
				continue
			if not _adjacent_sects(ai, bi):
				continue
			var ratio := a.military / maxf(1.0, b.military)
			var urge := a.aggression * 0.5 + a.greed * 0.4 + a.grudge_with(bi) * 0.02
			var score := 0.0
			if ratio >= 1.15:
				score += urge * 0.55
			elif a.grudge_with(bi) >= 20.0 and ratio >= 0.95:
				score += 0.25
			else:
				continue
			score += minf(a.grudge_with(bi) * 0.012, 0.18)
			if a.cells.size() >= _cell_cap(a) - 2:
				score += 0.18
			if ratio < 0.85:
				score -= a.caution * 0.40
			if score > best_score:
				best_score = score
				best_target = bi
		if best_target >= 0 and rng.randf() < best_score * 0.45:
			_declare_war(ai, best_target, false)


# ---------------------------------------------------------------- 宗门重生

func _check_rebirth() -> void:
	if step_count - last_rebirth_check < 24:
		return
	last_rebirth_check = step_count
	if sects.size() >= 22:
		return
	var alive_n := alive_indices().size()

	# 1) 旧残脉复苏：势力凋零时优先
	if alive_n < 13 and rng.randf() < 0.45:
		var dead: Array[int] = []
		for i in range(sects.size()):
			if not sects[i].alive:
				dead.append(i)
		if not dead.is_empty() and rng.randf() < 0.55:
			var di: int = dead[rng.randi_range(0, dead.size() - 1)]
			var d := sects[di]
			if _area_free(d.hq, 2):
				d.alive = true
				d.cells.clear()
				d.military = 28.0
				d.spirit = 32.0
				d.heritage = maxf(16.0, d.ruin_heritage * 0.5)
				d.relics = 0
				d.is_emperor = false
				d.emperor_tribulation_ready = false
				d.tribulation_progress = 0.0
				d.allies.clear()
				d.grudges.clear()
				d.fall_year = -1
				d.founded_step = step_count
				_seed_cells(di)
				_log("【重生】%s 旧脉复苏，残部于故地重燃香火。" % d.name, "重生")
				return

	# 2) 新兴宗门：散修立派，为沙盘注入新变量
	if alive_n < 18 and rng.randf() < 0.22:
		_spawn_new_sect()


func _spawn_new_sect() -> void:
	var nm: String = NEW_SECT_NAMES[rng.randi_range(0, NEW_SECT_NAMES.size() - 1)]
	var pth: String = NEW_PATHS[rng.randi_range(0, NEW_PATHS.size() - 1)]
	var hue := rng.randf()
	var ns := Sect.new(nm, Color.from_hsv(hue, 0.55, 0.95), rng.randf_range(30.0, 42.0),
		rng.randf_range(30.0, 42.0), rng.randf_range(20.0, 30.0), rng.randf_range(0.4, 0.7), pth)
	var empty_used: Array[Vector2i] = []
	var spot := _pick_spot(empty_used, 3.0)
	ns.hq = spot
	ns.founded_step = step_count
	_apply_path_bonus(ns)
	sects.append(ns)
	_seed_cells(sects.size() - 1)
	new_sects += 1
	_log("【新生】散修结庐，%s 于荒僻处立宗，道途：%s。" % [nm, pth], "重生")


func _area_free(center: Vector2i, r: int) -> bool:
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var x := center.x + dx
			var y := center.y + dy
			if _inb(x, y) and owner_id[y * W + x] != -1:
				return false
	return true


# ---------------------------------------------------------------- 沙盒事件

func _maybe_event() -> void:
	if step_count - last_event_step < 5:
		return
	if rng.randf() > 0.16:
		return
	last_event_step = step_count
	var alive := alive_indices()
	if alive.is_empty():
		return
	var t := rng.randi_range(0, 4)
	match t:
		0:
			_ev_prodigy(alive)
		1:
			_ev_defect(alive)
		2:
			_ev_envoy(alive)
		3:
			_ev_unrest(alive)
		4:
			_ev_vein_surge(alive)


func _ev_prodigy(alive: Array[int]) -> void:
	var si: int = alive[rng.randi_range(0, alive.size() - 1)]
	var s := sects[si]
	var dm := rng.randf_range(14.0, 28.0)
	var dh := rng.randf_range(8.0, 16.0)
	s.military += dm
	s.heritage += dh
	_log("【奇才出世】%s 门中天骄横空，军力 +%.0f、底蕴 +%.0f。" % [s.name, dm, dh], "事件")


func _ev_defect(alive: Array[int]) -> void:
	var si: int = alive[rng.randi_range(0, alive.size() - 1)]
	var s := sects[si]
	var best := -1
	var best_p := -1.0
	for oi in alive:
		if oi == si:
			continue
		if not _adjacent_sects(si, oi):
			continue
		if sects[oi].power() > best_p:
			best_p = sects[oi].power()
			best = oi
	var lost := rng.randf_range(10.0, 18.0)
	s.military = maxf(8.0, s.military - lost)
	if best >= 0:
		_transfer_border(si, best, 1)
		_log("【长老叛逃】%s 长老携地投奔 %s，军力 -%.0f。" % [s.name, sects[best].name, lost], "事件")
	else:
		_log("【长老叛逃】%s 长老出逃，军力 -%.0f，山门空虚。" % [s.name, lost], "事件")


func _ev_envoy(alive: Array[int]) -> void:
	var si: int = alive[rng.randi_range(0, alive.size() - 1)]
	var s := sects[si]
	s.reputation = clampf(s.reputation + 12.0, -50.0, 100.0)
	for k in s.grudges.keys():
		s.decay_grudge(int(k), 8.0)
	s.spirit += 12.0
	_log("【王朝遣使】%s 受王朝敕封，声誉大涨，宿怨暂缓。" % s.name, "事件")


func _ev_unrest(alive: Array[int]) -> void:
	var si: int = alive[rng.randi_range(0, alive.size() - 1)]
	var s := sects[si]
	s.military *= 0.75
	s.spirit *= 0.80
	s.unity = clampf(s.unity - 0.05, 0.1, 1.0)
	_log("【内部内乱】%s 派系相争，军力、灵源俱损。" % s.name, "事件")


func _ev_vein_surge(alive: Array[int]) -> void:
	var si: int = alive[rng.randi_range(0, alive.size() - 1)]
	var s := sects[si]
	var hit := 0
	for c in s.cells:
		if not _inb(c.x, c.y):
			continue
		var k := c.y * W + c.x
		if terrain[k] != T_VEIN:
			continue
		var old := richness[k]
		richness[k] = clampf(old * rng.randf_range(0.55, 1.75), 0.3, 2.4)
		hit += 1
	if hit == 0:
		var c2 := Vector2i(rng.randi_range(1, W - 2), rng.randi_range(1, H - 2))
		if terrain[c2.y * W + c2.x] == T_EMPTY:
			terrain[c2.y * W + c2.x] = T_VEIN
			richness[c2.y * W + c2.x] = rng.randf_range(0.6, 1.1)
		_log("【灵脉暴动】%s 辖境无脉，地气另生一处新脉。" % s.name, "事件")
	else:
		_log("【灵脉暴动】%s 辖境 %d 处灵脉产出剧烈波动。" % [s.name, hit], "事件")


# ---------------------------------------------------------------- 天道工具

func heaven_vein(c: Vector2i) -> String:
	if not _inb(c.x, c.y):
		return "界外不可施法"
	var k := c.y * W + c.x
	if terrain[k] == T_BARREN:
		return "绝地不可生脉"
	terrain[k] = T_VEIN
	richness[k] = rng.randf_range(1.0, 1.8)
	_log("【天道】一道灵脉自地脉深处涌出（%s）。" % _coord_text(c), "天道")
	return "灵脉已生"


func heaven_disaster(si: int) -> String:
	if si < 0 or si >= sects.size() or not sects[si].alive:
		return "此处无宗门"
	var s := sects[si]
	s.military = maxf(5.0, s.military * 0.65)
	s.spirit = maxf(0.0, s.spirit * 0.80)
	_log("【天道】灾劫降临 %s，军力折损三成有余。" % s.name, "天道")
	return "%s 受劫" % s.name


func heaven_boon(si: int) -> String:
	if si < 0 or si >= sects.size() or not sects[si].alive:
		return "此处无宗门"
	var s := sects[si]
	s.heritage += 15.0
	s.spirit += 20.0
	_log("【天道】机缘垂青 %s，底蕴 +15、灵源 +20。" % s.name, "天道")
	return "机缘已赐"


func heaven_incite(a: int, b: int) -> String:
	if a == b or a < 0 or b < 0 or a >= sects.size() or b >= sects.size():
		return "需选择两个不同宗门"
	sects[a].add_grudge(b, 25.0)
	sects[b].add_grudge(a, 25.0)
	sects[a].drop_ally(b)
	sects[b].drop_ally(a)
	_log("【天道】谗言入耳，%s 与 %s 结下深仇。" % [sects[a].name, sects[b].name], "天道")
	return "争端已起"


func heaven_tide(c: Vector2i) -> String:
	if not _inb(c.x, c.y):
		return "界外不可施法"
	var hit := 0
	for i in range(sects.size()):
		var s := sects[i]
		if not s.alive:
			continue
		var inside := false
		for cell in s.cells:
			if (cell - c).length() <= 5.0:
				inside = true
				break
		if inside:
			s.military = maxf(4.0, s.military * 0.70)
			s.spirit = maxf(0.0, s.spirit * 0.85)
			hit += 1
	_log("【天道】魔潮席卷 %s 一带，%d 宗军力重挫。" % [_coord_text(c), hit], "天道")
	return "魔潮已至（%d 宗受创）" % hit


func heaven_realm(c: Vector2i) -> String:
	if not _inb(c.x, c.y):
		return "界外不可施法"
	var k := c.y * W + c.x
	if terrain[k] == T_BARREN:
		return "绝地不可开秘境"
	realm[k] = 1
	_log("【天道】秘境于 %s 洞开，灵机外泄。" % _coord_text(c), "天道")
	return "秘境已开"


func heaven_anoint(si: int) -> String:
	if si < 0 or si >= sects.size() or not sects[si].alive:
		return "此处无宗门"
	var s := sects[si]
	s.tribulation_progress = minf(95.0, s.tribulation_progress + 30.0)
	s.heritage += 10.0
	if s.relics < Sect.MAX_RELICS and rng.randf() < 0.5:
		s.relics += 1
	_log("【天道】钦定之气加身，%s 渡劫进程大涨。" % s.name, "天道")
	return "%s 得钦定" % s.name


# ---------------------------------------------------------------- 文本辅助

func ally_names(si: int, limit: int = 4) -> String:
	if si < 0 or si >= sects.size():
		return "—"
	var out := ""
	var n := 0
	var extra := 0
	for a in sects[si].allies:
		if a >= 0 and a < sects.size() and sects[a].alive:
			if n < limit:
				out += sects[a].name + " "
				n += 1
			else:
				extra += 1
	if out == "":
		return "无"
	if extra > 0:
		out += "等 %d 家" % (n + extra)
	return out.strip_edges()


func enemy_names(si: int, limit: int = 3) -> String:
	if si < 0 or si >= sects.size():
		return "—"
	var pairs: Array = []
	for k in sects[si].grudges.keys():
		var v := float(sects[si].grudges[k])
		if v > 1.0:
			pairs.append([int(k), v])
		if pairs.size() > 12:
			break
	pairs.sort_custom(func(x: Array, y: Array) -> bool: return float(x[1]) > float(y[1]))
	var out := ""
	var n := 0
	for p in pairs:
		if n >= limit:
			break
		out += "%s(%.0f) " % [name_of(int(p[0])), float(p[1])]
		n += 1
	if out == "":
		return "无"
	return out.strip_edges()


func emperor_gap(si: int) -> String:
	if si < 0 or si >= sects.size():
		return "—"
	var s := sects[si]
	if s.is_emperor:
		return "已登大帝之位（席位 %d/%d）" % [emperor_count, MAX_EMPERORS]
	var need_relic := maxi(0, Sect.MAX_RELICS - s.relics)
	var need_her := maxf(0.0, Sect.EMPEROR_HERITAGE - s.heritage)
	if need_relic == 0 and need_her <= 0.5:
		return "渡劫中 %.0f%%（席位 %d/%d）" % [s.tribulation_progress, emperor_count, MAX_EMPERORS]
	var parts: Array[String] = []
	if need_relic > 0:
		parts.append("帝迹 %d 道" % need_relic)
	if need_her > 0.5:
		parts.append("底蕴 %.0f" % need_her)
	return "尚差 " + "、".join(parts)


func status_line() -> String:
	var alive := alive_indices()
	var hegemon_txt := "无"
	if hegemon >= 0 and hegemon < sects.size() and sects[hegemon].alive:
		hegemon_txt = sects[hegemon].name
	return "第 %d 年  存活 %d/%d  大帝 %d/%d  霸主 %s  战事 %d" % [
		year, alive.size(), sects.size(), emperor_count, MAX_EMPERORS, hegemon_txt, wars.size()
	]


# ---------------------------------------------------------------- 存档

func to_dict() -> Dictionary:
	var sects_data: Array = []
	for s in sects:
		sects_data.append(s.to_dict())
	var terrain_arr: Array = []
	for v in terrain:
		terrain_arr.append(int(v))
	var rich_arr: Array = []
	for v in richness:
		rich_arr.append(float(v))
	var owner_arr: Array = []
	for v in owner_id:
		owner_arr.append(int(v))
	var realm_arr: Array = []
	for v in realm:
		realm_arr.append(int(v))
	return {
		"seed": world_seed,
		"step": step_count,
		"year": year,
		"emperor_count": emperor_count,
		"hegemon": hegemon,
		"coalition": coalition.duplicate(),
		"total_wars": total_wars,
		"fallen_sects": fallen_sects,
		"new_sects": new_sects,
		"terrain": terrain_arr,
		"richness": rich_arr,
		"owner": owner_arr,
		"realm": realm_arr,
		"sects": sects_data,
	}


func from_dict(d: Dictionary) -> void:
	world_seed = int(d.get("seed", 0))
	rng.seed = world_seed
	step_count = int(d.get("step", 0))
	year = int(d.get("year", 1))
	emperor_count = int(d.get("emperor_count", 0))
	hegemon = int(d.get("hegemon", -1))
	total_wars = int(d.get("total_wars", 0))
	fallen_sects = int(d.get("fallen_sects", 0))
	new_sects = int(d.get("new_sects", 0))
	coalition.clear()
	for v in (d.get("coalition", []) as Array):
		coalition.append(int(v))

	terrain.resize(W * H)
	richness.resize(W * H)
	owner_id.resize(W * H)
	realm.resize(W * H)
	var terr: Array = d.get("terrain", []) as Array
	var rich: Array = d.get("richness", []) as Array
	var own: Array = d.get("owner", []) as Array
	var rlm: Array = d.get("realm", []) as Array
	for i in range(W * H):
		terrain[i] = int(terr[i]) if i < terr.size() else T_EMPTY
		richness[i] = float(rich[i]) if i < rich.size() else 0.0
		owner_id[i] = int(own[i]) if i < own.size() else -1
		realm[i] = int(rlm[i]) if i < rlm.size() else 0

	sects.clear()
	for sd in (d.get("sects", []) as Array):
		var s := Sect.new("新宗", Color(0.8, 0.8, 0.8), 30.0, 30.0, 20.0, 0.5, "剑修")
		s.load_dict(sd as Dictionary)
		sects.append(s)

	# 边界防护：清理越界 / 悬空归属
	for i in range(W * H):
		var o := owner_id[i]
		if o < -1 or o >= sects.size():
			owner_id[i] = -1
	for s in sects:
		var valid: Array[Vector2i] = []
		for c in s.cells:
			if _inb(c.x, c.y):
				valid.append(c)
		s.cells = valid
		var clean_allies: Array[int] = []
		for a in s.allies:
			if a >= 0 and a < sects.size():
				clean_allies.append(a)
		s.allies = clean_allies
	logs.clear()
	_log("【读档】界域种子 %d 复原，时值第 %d 年。" % [world_seed, year], "开端")

extends Control

## 修仙势力沙盘 · 上帝视角渲染与鼠标/键盘交互
## 全部界面用自绘实现：沙盘、疆界、悬浮详情、天道工具、大事记、存档按钮

const TILE := 19
const MAP_X := 12
const MAP_Y := 44
const PANEL_X := 776
const PANEL_W := 484
const SAVE_PATH := "user://xiuxian_sandbox_save.json"
const SPEEDS := [1.0, 2.0, 4.0, 8.0]

const TOOL_NAMES := ["观察", "放灵脉", "降灾劫", "赐机缘", "挑起争端", "降魔潮", "开秘境", "钦定"]
const TOOL_HINTS := [
	"左键点宗门即锁定查看",
	"在空地或领地催生一道灵脉",
	"选中宗门：军力 -35% / 灵源 -20%",
	"选中宗门：底蕴 +15 / 灵源 +20",
	"依次点击两宗，仇恨 +25 并断盟",
	"点选落点，半径 5 内诸宗军力 -30%",
	"点选地块，洞开一处秘境",
	"选中宗门：渡劫进度 +30、底蕴 +10",
]

var game: SandboxGame
var font: Font

var running := true
var speed_idx := 0
var tick_acc := 0.0

var hover_sect := -1
var inspect_sect := -1
var hover_cell := Vector2i(-1, -1)
var selected_tool := 0
var pending_a := -1
var log_scroll := 0

var seed_edit: LineEdit
var toast_text := ""
var toast_timer := 0.0

var tool_rects: Array[Rect2] = []
var btn_rects: Dictionary = {}


func _ready() -> void:
	font = _make_font()
	game = SandboxGame.new()
	game.new_game(0)

	seed_edit = LineEdit.new()
	seed_edit.position = Vector2(504, 573)
	seed_edit.size = Vector2(124, 28)
	seed_edit.placeholder_text = "界域种子"
	seed_edit.max_length = 12
	seed_edit.text = str(game.world_seed)
	seed_edit.add_theme_font_size_override("font_size", 13)
	seed_edit.add_theme_font_override("font", font)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.11, 0.13)
	sb.border_color = Color(0.40, 0.44, 0.48)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 7.0
	sb.content_margin_right = 7.0
	seed_edit.add_theme_stylebox_override("normal", sb)
	var sb_focus: StyleBoxFlat = sb.duplicate()
	sb_focus.border_color = Color(0.55, 0.78, 0.62)
	seed_edit.add_theme_stylebox_override("focus", sb_focus)
	seed_edit.add_theme_color_override("font_color", Color(0.88, 0.94, 0.88))
	seed_edit.add_theme_color_override("font_placeholder_color", Color(0.5, 0.55, 0.6))
	add_child(seed_edit)

	_layout()
	set_process(true)
	_toast("天道已启：悬浮查看宗门，左键落子，滚轮翻阅大事记")


func _make_font() -> Font:
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray([
		"Microsoft YaHei UI", "Microsoft YaHei", "Noto Sans CJK SC", "Noto Sans SC",
		"Source Han Sans CN", "WenQuanYi Micro Hei", "PingFang SC", "Arial Unicode MS",
		"SimHei", "sans-serif"
	])
	return sf


func _layout() -> void:
	tool_rects.clear()
	for i in range(TOOL_NAMES.size()):
		var col := i % 2
		var row := i / 2
		tool_rects.append(Rect2(PANEL_X + col * 242.0, 40.0 + row * 35.0, 234.0, 29.0))
	btn_rects = {
		"pause": Rect2(12, 566, 78, 32),
		"speed": Rect2(98, 566, 78, 32),
		"restart": Rect2(184, 566, 104, 32),
		"save": Rect2(296, 566, 70, 32),
		"load": Rect2(374, 566, 70, 32),
	}


func _process(delta: float) -> void:
	if running:
		tick_acc += delta
		var interval: float = 0.5 / float(SPEEDS[speed_idx])
		var guard := 0
		while tick_acc >= interval and guard < 12:
			tick_acc -= interval
			game.step()
			guard += 1
	if toast_timer > 0.0:
		toast_timer = maxf(0.0, toast_timer - delta)
	queue_redraw()


# ---------------------------------------------------------------- 绘制

func _draw() -> void:
	draw_rect(Rect2(0, 0, 1280, 720), Color(0.055, 0.062, 0.082))
	_draw_header()
	_draw_map()
	_draw_tools()
	_draw_detail()
	_draw_log()
	_draw_bottom()
	_draw_toast()


func _txt(x: float, y: float, s: String, size: int, col: Color) -> void:
	draw_string(font, Vector2(x, y + size), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func _box(rect: Rect2, bg: Color, border: Color, bw: float = 1.0) -> void:
	draw_rect(rect, bg)
	draw_rect(rect, border, false, bw)


func _draw_header() -> void:
	_txt(12.0, 6.0, "修仙势力沙盘", 17, Color(0.92, 0.90, 0.82))
	var alive := game.alive_indices().size()
	var hegemon := "无"
	if game.hegemon >= 0:
		hegemon = game.name_of(game.hegemon)
	var sub := "第 %d 年 · 存活 %d/%d · 大帝 %d/7 · 霸主 %s · 战事 %d · 种子 %d" % [
		game.year, alive, game.sects.size(), game.emperor_count, hegemon, game.wars.size(), game.world_seed
	]
	_txt(12.0, 26.0, sub, 11, Color(0.55, 0.58, 0.62))
	_txt(500.0, 12.0, "上帝视角 · 势力沙盘推演", 11, Color(0.45, 0.48, 0.52))


func _draw_map() -> void:
	var rect := _map_rect()
	draw_rect(rect, Color(0.08, 0.09, 0.10))
	var t := Time.get_ticks_msec() / 1000.0

	# 1) 地块底色 + 归属染色
	for y in range(SandboxGame.H):
		for x in range(SandboxGame.W):
			var k := y * SandboxGame.W + x
			var px := MAP_X + x * TILE
			var py := MAP_Y + y * TILE
			var base := Color(0.145, 0.175, 0.150)
			var terr := game.terrain[k]
			if terr == SandboxGame.T_BARREN:
				base = Color(0.125, 0.120, 0.140)
			elif terr == SandboxGame.T_VEIN:
				base = Color(0.11, 0.21, 0.20)
			var o := game.owner_id[k]
			if o >= 0 and o < game.sects.size() and game.sects[o].alive:
				var sec := game.sects[o]
				var strf := clampf((sec.military + sec.spirit * 0.4) / 150.0, 0.08, 1.0)
				var col := sec.color.darkened(0.54 - 0.46 * strf)
				col = col.lerp(base, 0.10)
				if sec.is_emperor:
					col = col.lerp(Color(0.92, 0.76, 0.36), 0.16)
				draw_rect(Rect2(px, py, TILE, TILE), col)
			else:
				draw_rect(Rect2(px, py, TILE, TILE), base)

	# 2) 灵脉 / 秘境标记
	for y in range(SandboxGame.H):
		for x in range(SandboxGame.W):
			var k := y * SandboxGame.W + x
			var cx := MAP_X + x * TILE + TILE * 0.5
			var cy := MAP_Y + y * TILE + TILE * 0.5
			if game.terrain[k] == SandboxGame.T_VEIN:
				var r := 1.6 + game.richness[k] * 1.4
				draw_circle(Vector2(cx, cy), r, Color(0.55, 1.0, 0.82, 0.85))
			if game.realm[k] == 1:
				var pulse := 0.55 + 0.45 * absf(sin(t * 2.2 + x * 0.3))
				var pts := PackedVector2Array([
					Vector2(cx, cy - 6.0), Vector2(cx + 5.0, cy),
					Vector2(cx, cy + 6.0), Vector2(cx - 5.0, cy)
				])
				draw_colored_polygon(pts, Color(0.72, 0.45, 1.0, 0.55 + 0.35 * pulse))
				draw_circle(Vector2(cx, cy), 1.5, Color(1.0, 0.95, 1.0, 0.9))

	# 3) 疆界
	for y in range(SandboxGame.H):
		for x in range(SandboxGame.W):
			var k := y * SandboxGame.W + x
			var o := game.owner_id[k]
			if o < 0:
				continue
			var px := MAP_X + x * TILE
			var py := MAP_Y + y * TILE
			var right := -1
			var down := -1
			if x + 1 < SandboxGame.W:
				right = game.owner_id[k + 1]
			if y + 1 < SandboxGame.H:
				down = game.owner_id[k + SandboxGame.W]
			if right != o:
				draw_line(Vector2(px + TILE, py), Vector2(px + TILE, py + TILE), Color(0.03, 0.03, 0.05), 2.0)
			if down != o:
				draw_line(Vector2(px, py + TILE), Vector2(px + TILE, py + TILE), Color(0.03, 0.03, 0.05), 2.0)

	# 4) 悬浮高亮
	if hover_cell.x >= 0:
		var r2 := Rect2(MAP_X + hover_cell.x * TILE, MAP_Y + hover_cell.y * TILE, TILE, TILE)
		draw_rect(r2, Color(1, 1, 1, 0.18), false, 2.0)

	# 5) 宗门标记 + 名称 + 帝迹/霸主标识
	for i in range(game.sects.size()):
		var s := game.sects[i]
		if not s.alive:
			continue
		var hx := MAP_X + s.hq.x * TILE + TILE * 0.5
		var hy := MAP_Y + s.hq.y * TILE + TILE * 0.5
		var center := Vector2(hx, hy)
		draw_circle(center, 7.5, s.color.darkened(0.25))
		draw_circle(center, 5.5, s.color)
		draw_arc(center, 8.0, 0.0, TAU, 18, Color(1, 1, 1, 0.55), 1.0)
		# 帝迹星点
		for r in range(s.relics):
			draw_circle(center + Vector2(-6.0 + r * 6.0, 11.0), 1.8, Color(1.0, 0.86, 0.42))
		if s.is_emperor:
			var gp := 0.6 + 0.4 * absf(sin(t * 1.6))
			draw_arc(center, 13.0, 0.0, TAU, 28, Color(1.0, 0.78, 0.3, 0.5 + 0.4 * gp), 2.0)
		if i == game.hegemon:
			var tri := PackedVector2Array([
				center + Vector2(0, -15), center + Vector2(7, -25), center + Vector2(-7, -25)
			])
			draw_colored_polygon(tri, Color(1.0, 0.85, 0.35, 0.95))
		if game.coalition.has(i):
			draw_rect(Rect2(hx + 9.0, hy - 11.0, 5.0, 5.0), Color(0.45, 0.9, 1.0, 0.9))
		# 名称
		_txt(hx - 14.0, hy + 14.0, s.name, 10, Color(0, 0, 0, 0.65))
		_txt(hx - 15.0, hy + 13.0, s.name, 10, Color(0.94, 0.94, 0.92))

	# 6) 战事连线
	for w in game.wars:
		var ai := int(w["a"])
		var bi := int(w["b"])
		if ai < game.sects.size() and bi < game.sects.size():
			var a := game.sects[ai]
			var b := game.sects[bi]
			var pa := Vector2(MAP_X + a.hq.x * TILE + TILE * 0.5, MAP_Y + a.hq.y * TILE + TILE * 0.5)
			var pb := Vector2(MAP_X + b.hq.x * TILE + TILE * 0.5, MAP_Y + b.hq.y * TILE + TILE * 0.5)
			var alpha := 0.35 + 0.3 * absf(sin(t * 3.0))
			draw_line(pa, pb, Color(1.0, 0.25, 0.2, alpha), 2.0)

	# 外框
	draw_rect(rect, Color(0.35, 0.38, 0.42), false, 1.0)

	if selected_tool == 4 and pending_a >= 0:
		var s2 := game.sects[pending_a]
		var p2 := Vector2(MAP_X + s2.hq.x * TILE + TILE * 0.5, MAP_Y + s2.hq.y * TILE + TILE * 0.5)
		draw_arc(p2, 11.0, 0.0, TAU, 20, Color(1.0, 0.4, 0.3), 2.0)


func _draw_tools() -> void:
	_txt(PANEL_X, 16.0, "天道工具", 14, Color(0.9, 0.88, 0.8))
	_txt(PANEL_X + 76.0, 19.0, "左键落子 · 右键取消", 10, Color(0.5, 0.53, 0.58))
	for i in range(tool_rects.size()):
		var r := tool_rects[i]
		var active := i == selected_tool
		var bg := Color(0.16, 0.20, 0.24) if not active else Color(0.26, 0.40, 0.30)
		_box(r, bg, Color(0.38, 0.42, 0.46, 0.9))
		var label := "%d %s" % [i, TOOL_NAMES[i]]
		_txt(r.position.x + 9.0, r.position.y + 8.0, label, 12,
			Color(0.95, 0.95, 0.9) if not active else Color(1.0, 1.0, 0.85))
	_txt(PANEL_X, 176.0, TOOL_HINTS[selected_tool], 10, Color(0.55, 0.72, 0.62))


func _draw_detail() -> void:
	var rect := Rect2(PANEL_X, 190, PANEL_W, 206)
	_box(rect, Color(0.085, 0.095, 0.115), Color(0.30, 0.34, 0.38))
	var si := hover_sect
	if si < 0:
		si = inspect_sect
	if si < 0 or si >= game.sects.size() or not game.sects[si].alive:
		_txt(PANEL_X + 12.0, 200.0, "势力详情", 14, Color(0.9, 0.88, 0.8))
		_txt(PANEL_X + 12.0, 226.0, "鼠标悬浮任意宗门疆域，查看军力 / 灵源 / 底蕴", 11, Color(0.5, 0.53, 0.58))
		_txt(PANEL_X + 12.0, 246.0, "左键「观察」工具点击宗门可锁定查看", 11, Color(0.5, 0.53, 0.58))
		return

	var s := game.sects[si]
	var tags := ""
	if s.is_emperor:
		tags += " [大帝]"
	if si == game.hegemon:
		tags += " [霸主]"
	if game.coalition.has(si):
		tags += " [反霸同盟]"
	_txt(PANEL_X + 12.0, 196.0, "%s · %s%s" % [s.name, s.path_type, tags], 14, s.color.lightened(0.25))
	_txt(PANEL_X + 12.0, 214.0, "领地 %d · 声誉 %.0f · 帝迹 %d/%d" % [s.cells.size(), s.reputation, s.relics, Sect.MAX_RELICS],
		10, Color(0.6, 0.63, 0.66))

	_bar(PANEL_X + 12.0, 230.0, "军力", s.military, 150.0, Color(0.95, 0.45, 0.35))
	_bar(PANEL_X + 12.0, 252.0, "灵源", s.spirit, 180.0, Color(0.35, 0.82, 0.72))
	_bar(PANEL_X + 12.0, 274.0, "底蕴", s.heritage, 200.0, Color(0.85, 0.72, 0.35))

	_txt(PANEL_X + 12.0, 298.0, "渡劫进度 %.0f%% · %s" % [s.tribulation_progress, game.emperor_gap(si)], 11, Color(0.80, 0.78, 0.62))
	_txt(PANEL_X + 12.0, 318.0, _clip("盟约：" + game.ally_names(si), 40), 11, Color(0.55, 0.75, 0.95))
	_txt(PANEL_X + 12.0, 338.0, _clip("敌对：" + game.enemy_names(si), 40), 11, Color(0.95, 0.55, 0.5))
	_txt(PANEL_X + 12.0, 358.0, "性格  侵%.1f 贪%.1f 慎%.1f 义%.1f 团%.1f" % [
		s.aggression, s.greed, s.caution, s.honor, s.unity], 10, Color(0.6, 0.62, 0.66))
	var state := "活跃"
	if game.wars.size() > 0 and game._at_war(si):
		state = "交战中"
	_txt(PANEL_X + 12.0, 378.0, "状态：%s · 道途 %s · 帝迹 %d/%d" % [state, s.path_type, s.relics, Sect.MAX_RELICS], 10, Color(0.62, 0.70, 0.62))


func _bar(x: float, y: float, label: String, value: float, maxv: float, col: Color) -> void:
	_txt(x, y, label, 11, Color(0.78, 0.80, 0.82))
	var bx := x + 42.0
	var bw := 330.0
	draw_rect(Rect2(bx, y + 4.0, bw, 10.0), Color(0.14, 0.16, 0.18))
	var ratio := clampf(value / maxv, 0.0, 1.0)
	draw_rect(Rect2(bx, y + 4.0, bw * ratio, 10.0), col)
	draw_rect(Rect2(bx, y + 4.0, bw, 10.0), Color(0.32, 0.35, 0.38), false, 1.0)
	_txt(bx + bw + 8.0, y, "%.0f" % value, 11, col.lightened(0.2))


func _draw_log() -> void:
	var rect := Rect2(PANEL_X, 404, PANEL_W, 296)
	_box(rect, Color(0.075, 0.085, 0.10), Color(0.30, 0.34, 0.38))
	_txt(PANEL_X + 12.0, 410.0, "大事记（滚轮翻阅）", 13, Color(0.9, 0.88, 0.8))
	_txt(PANEL_X + 208.0, 413.0, "总计 %d 条" % game.logs.size(), 10, Color(0.48, 0.51, 0.56))

	var start := game.logs.size() - 1 - log_scroll
	var row := 0
	var y := 434.0
	while start >= 0 and y < 690.0 and row < 12:
		var e: Dictionary = game.logs[start]
		var cat := str(e.get("cat", "世情"))
		var col := _cat_color(cat)
		var line := "第%d年 · %s" % [int(e.get("year", 1)), str(e.get("text", ""))]
		var clipped := _clip(line, 34)
		_txt(PANEL_X + 12.0, y, clipped, 11, col)
		start -= 1
		row += 1
		y += 21.0
	if game.logs.is_empty():
		_txt(PANEL_X + 12.0, 434.0, "尚无记载。", 11, Color(0.5, 0.53, 0.58))


func _clip(s: String, max_chars: int) -> String:
	if s.length() <= max_chars:
		return s
	return s.substr(0, max_chars) + "…"


func _cat_color(cat: String) -> Color:
	match cat:
		"战争":
			return Color(0.95, 0.48, 0.44)
		"大帝":
			return Color(1.0, 0.84, 0.42)
		"霸主":
			return Color(1.0, 0.70, 0.35)
		"同盟":
			return Color(0.52, 0.78, 1.0)
		"事件":
			return Color(0.78, 0.60, 1.0)
		"天道":
			return Color(0.45, 0.95, 0.85)
		"重生":
			return Color(0.55, 0.92, 0.55)
		"纪年":
			return Color(0.45, 0.47, 0.52)
		"开端":
			return Color(0.85, 0.85, 0.78)
		_:
			return Color(0.72, 0.74, 0.72)


func _draw_bottom() -> void:
	var pause_label := "继续" if not running else "暂停"
	_btn(btn_rects["pause"], pause_label, not running)
	_btn(btn_rects["speed"], "x%d" % int(SPEEDS[speed_idx]), false)
	_btn(btn_rects["restart"], "重开新局", false)
	_btn(btn_rects["save"], "存档", false)
	_btn(btn_rects["load"], "读档", false)
	_txt(452.0, 578.0, "种子", 12, Color(0.62, 0.65, 0.68))
	_txt(12.0, 606.0, "空格暂停 · 1-8 选工具 · S 存档 · L 读档 · N 重开 · 右键取消工具", 10, Color(0.45, 0.48, 0.52))
	_txt(12.0, 626.0, "绿点=灵脉 · 紫菱=秘境 · 金三角=霸主 · 金环=大帝 · 红线=交战 · 蓝方=反霸同盟成员", 10, Color(0.45, 0.48, 0.52))


func _btn(rect: Rect2, label: String, active: bool) -> void:
	var bg := Color(0.17, 0.21, 0.26) if not active else Color(0.28, 0.42, 0.30)
	_box(rect, bg, Color(0.40, 0.44, 0.48))
	var w := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	_txt(rect.position.x + (rect.size.x - w) * 0.5, rect.position.y + 9.0, label, 12, Color(0.92, 0.94, 0.9))


func _draw_toast() -> void:
	if toast_timer <= 0.0:
		return
	var w := minf(760.0, font.get_string_size(toast_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 24.0)
	var rect := Rect2(MAP_X + 6.0, 496.0, w, 28.0)
	_box(rect, Color(0.06, 0.09, 0.08, 0.88), Color(0.4, 0.7, 0.5, 0.7))
	_txt(rect.position.x + 12.0, rect.position.y + 6.0, toast_text, 12, Color(0.86, 0.95, 0.86))


# ---------------------------------------------------------------- 几何

func _map_rect() -> Rect2:
	return Rect2(MAP_X, MAP_Y, SandboxGame.W * TILE, SandboxGame.H * TILE)


func _cell_at(pos: Vector2) -> Vector2i:
	var x := int(floor((pos.x - MAP_X) / TILE))
	var y := int(floor((pos.y - MAP_Y) / TILE))
	if x < 0 or y < 0 or x >= SandboxGame.W or y >= SandboxGame.H:
		return Vector2i(-1, -1)
	return Vector2i(x, y)


# ---------------------------------------------------------------- 交互

func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event
		_update_hover(mm.position)
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed and _log_rect().has_point(mb.position):
			log_scroll = clampi(log_scroll + 1, 0, maxi(0, game.logs.size() - 1))
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed and _log_rect().has_point(mb.position):
			log_scroll = clampi(log_scroll - 1, 0, maxi(0, game.logs.size() - 1))
			accept_event()
			return
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_handle_click(mb.position)
			return
		if mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			selected_tool = 0
			pending_a = -1
			_toast("已回到观察模式")
			return
	if event is InputEventKey:
		var ke: InputEventKey = event
		if not ke.pressed or ke.echo:
			return
		if seed_edit != null and seed_edit.has_focus():
			return
		_handle_key(ke.keycode)


func _log_rect() -> Rect2:
	return Rect2(PANEL_X, 404, PANEL_W, 296)


func _update_hover(pos: Vector2) -> void:
	hover_cell = _cell_at(pos)
	if hover_cell.x >= 0:
		var o := game.owner_at(hover_cell)
		hover_sect = o
	else:
		hover_sect = -1


func _handle_key(code: int) -> void:
	match code:
		KEY_SPACE:
			running = not running
			_toast("推演继续" if running else "推演暂停")
		KEY_S:
			_save()
		KEY_L:
			_load()
		KEY_N:
			_new_game_from_seed()
		KEY_ESCAPE:
			selected_tool = 0
			pending_a = -1
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8:
			selected_tool = code - KEY_1
			pending_a = -1
			_toast("天道工具：" + TOOL_NAMES[selected_tool])


func _handle_click(pos: Vector2) -> void:
	for key in btn_rects.keys():
		var r: Rect2 = btn_rects[key]
		if r.has_point(pos):
			_on_button(str(key))
			return
	for i in range(tool_rects.size()):
		if tool_rects[i].has_point(pos):
			selected_tool = i
			pending_a = -1
			_toast("天道工具：" + TOOL_NAMES[i] + " —— " + TOOL_HINTS[i])
			return
	if not _map_rect().has_point(pos):
		return
	var c := _cell_at(pos)
	if c.x < 0:
		return
	_apply_tool(c)


func _apply_tool(c: Vector2i) -> void:
	var si := game.owner_at(c)
	match selected_tool:
		0:
			if si < 0:
				_toast("此地无宗门")
				inspect_sect = -1
			else:
				inspect_sect = si
				_toast("锁定查看：" + game.sects[si].name)
		1:
			_toast(game.heaven_vein(c))
		2:
			if si < 0:
				_toast("此处无宗门")
			else:
				_toast(game.heaven_disaster(si))
		3:
			if si < 0:
				_toast("此处无宗门")
			else:
				_toast(game.heaven_boon(si))
		4:
			if si < 0:
				_toast("此处无宗门")
			elif pending_a < 0:
				pending_a = si
				_toast("已选定 %s，再点另一个宗门" % game.sects[si].name)
			elif pending_a == si:
				_toast("需选择两个不同宗门")
			else:
				_toast(game.heaven_incite(pending_a, si))
				pending_a = -1
		5:
			_toast(game.heaven_tide(c))
		6:
			_toast(game.heaven_realm(c))
		7:
			if si < 0:
				_toast("此处无宗门")
			else:
				_toast(game.heaven_anoint(si))


func _on_button(key: String) -> void:
	match key:
		"pause":
			running = not running
			_toast("推演继续" if running else "推演暂停")
		"speed":
			speed_idx = (speed_idx + 1) % SPEEDS.size()
			_toast("推演速度 x%d" % int(SPEEDS[speed_idx]))
		"restart":
			_new_game_from_seed()
		"save":
			_save()
		"load":
			_load()


# ---------------------------------------------------------------- 存档 / 重开

func _new_game_from_seed() -> void:
	var txt := seed_edit.text.strip_edges()
	var sd := 0
	if txt.is_valid_int():
		sd = int(txt)
	game.new_game(sd)
	seed_edit.text = str(game.world_seed)
	log_scroll = 0
	pending_a = -1
	inspect_sect = -1
	hover_sect = -1
	tick_acc = 0.0
	_toast("新界域开辟完成，种子 %d" % game.world_seed)


func _save() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		_toast("存档失败：%s" % error_string(FileAccess.get_open_error()))
		return
	f.store_string(JSON.stringify(game.to_dict()))
	f.close()
	_toast("已存档：%s" % SAVE_PATH)


func _load() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		_toast("暂无存档")
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		_toast("读档失败：%s" % error_string(FileAccess.get_open_error()))
		return
	var txt := f.get_as_text()
	f.close()
	var data: Variant = JSON.parse_string(txt)
	if data is Dictionary:
		game.from_dict(data)
		seed_edit.text = str(game.world_seed)
		log_scroll = 0
		pending_a = -1
		tick_acc = 0.0
		_toast("读档成功：第 %d 年" % game.year)
	else:
		_toast("存档损坏，无法读取")


func _toast(msg: String) -> void:
	toast_text = msg
	toast_timer = 2.4

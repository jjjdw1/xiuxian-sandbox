extends SceneTree

## 截图自检：中期沙盘 + 详情面板两张图

var frames := 0
var main_node: Node

func _initialize() -> void:
	var ps: PackedScene = load("res://Main.tscn")
	main_node = ps.instantiate()
	root.add_child(main_node)

func _process(_delta: float) -> bool:
	frames += 1
	if frames == 2:
		main_node.running = false
		main_node.game.new_game(2026)
		for i in range(760):
			main_node.game.step()
	if frames == 10:
		var img := root.get_texture().get_image()
		img.save_png("res://docs/preview_mid.png")
		print("[SHOT] late saved")
	if frames == 12:
		main_node.hover_sect = -1
		main_node.inspect_sect = 4
		main_node.selected_tool = 7
		main_node.toast_text = "天道工具：钦定 —— 选中宗门：渡劫进度 +30、底蕴 +10"
		main_node.toast_timer = 4.0
	if frames == 18:
		var img2 := root.get_texture().get_image()
		img2.save_png("res://docs/preview_detail.png")
		print("[SHOT] detail saved")
		return true
	return false

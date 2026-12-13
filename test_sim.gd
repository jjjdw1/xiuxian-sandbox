extends SceneTree

## 无头自检：多局长时间推演 + 存读档往返，用于发现越界与逻辑崩溃

func _initialize() -> void:
	var g := SandboxGame.new()
	var seeds: Array = [101, 202, 303, 404, 505, 606]
	for sd in seeds:
		g.new_game(int(sd))
		for i in range(1800):
			g.step()
		var adj := 0
		var av := g.alive_indices()
		for ai in av:
			for bi in av:
				if ai < bi and g._adjacent_sects(ai, bi):
					adj += 1
		var avg_cells := 0.0
		var avg_mil := 0.0
		var avg_spr := 0.0
		var avg_her := 0.0
		var max_cells := 0
		var with_relics := 0
		var alive := g.alive_indices()
		for i in alive:
			var s := g.sects[i]
			avg_cells += float(s.cells.size())
			avg_mil += s.military
			avg_spr += s.spirit
			avg_her += s.heritage
			max_cells = maxi(max_cells, s.cells.size())
			if s.relics > 0:
				with_relics += 1
		var n := maxf(1.0, float(alive.size()))
		print("[RUN] seed=%d year=%d alive=%d emp=%d wars=%d logs=%d new=%d fallen=%d | cells avg=%.1f max=%d | mil=%.0f spr=%.0f her=%.0f | relic=%d adj=%d" % [
			g.world_seed, g.year, alive.size(), g.emperor_count, g.total_wars, g.logs.size(),
			g.new_sects, g.fallen_sects, avg_cells / n, max_cells, avg_mil / n, avg_spr / n, avg_her / n, with_relics, adj
		])
		print("      ", g.status_line())

	print("[SAVE] roundtrip test")
	var txt := JSON.stringify(g.to_dict())
	var back: Variant = JSON.parse_string(txt)
	if back is Dictionary:
		var g2 := SandboxGame.new()
		g2.from_dict(back)
		print("[SAVE] ok year=%d alive=%d sects=%d" % [g2.year, g2.alive_indices().size(), g2.sects.size()])
		for i in range(200):
			g2.step()
		print("[SAVE] post-load runs fine, year=%d" % g2.year)
	else:
		print("[SAVE] FAILED to parse")

	print("[DONE] all checks finished")
	quit()

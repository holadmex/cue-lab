extends Node
## Memory guards (headless, CI):
##  1. every 3D sky (game table, menu props) uses a 64 px reflection map: the default 256 costs ~18 MB of GPU memory per table
##  2. the 1600x900 menu picture (5.5 MB uncompressed) is not held in memory during a game
##  3. menu -> game -> menu rounds do not grow: object and resource counts stay flat (no leak)
## godot --headless --path . res://tests/mem_budget.tscn
var fails := 0

func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: fails += 1

func _skies(root: Node) -> Array:
	var out := []
	for n in root.find_children("*", "WorldEnvironment", true, false):
		if n.environment != null and n.environment.sky != null: out.append(n.environment.sky)
	return out

func _ready() -> void:
	App.OFFLINE = true
	var counts := []
	for round in 3:
		var menu: Node = load("res://scenes/menu/menu.tscn").instantiate()
		add_child(menu)
		await get_tree().create_timer(1.0).timeout
		if round == 0:
			var ms := _skies(menu)
			_check(ms.size() > 0 and ms.all(func(s): return s.radiance_size <= Sky.RADIANCE_SIZE_64), "menu props: %d skies, reflection map 64 px or less" % ms.size())
		menu.queue_free()
		for i in 3: await get_tree().process_frame
		App.launch = {"game": ["eight", "snooker", "nine"][round], "mode": "cpu", "level": "medium", "cue": "oak"}
		var g: Node = load("res://scenes/game/game.tscn").instantiate()
		add_child(g)
		await get_tree().create_timer(1.5).timeout
		if round == 0:
			var gs := _skies(g)
			_check(gs.size() > 0 and gs.all(func(s): return s.radiance_size <= Sky.RADIANCE_SIZE_64), "game table: %d skies, reflection map 64 px or less (got %s)" % [gs.size(), str(gs.map(func(s): return s.radiance_size))])
			_check(not ResourceLoader.has_cached("res://assets/art/menu.jpg"), "menu picture is released during a game")
		g.queue_free()
		for i in 4: await get_tree().process_frame
		counts.append([Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT), Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)])
		print("round %d after game: objects=%d resources=%d orphan_nodes=%d" % [round, counts[-1][0], counts[-1][1], counts[-1][2]])
	_check(counts[2][0] - counts[1][0] <= 60, "objects stay flat over rounds (%d -> %d)" % [counts[1][0], counts[2][0]])
	_check(counts[2][1] <= counts[1][1] + 2, "resources stay flat over rounds (%d -> %d)" % [counts[1][1], counts[2][1]])
	_check(counts[2][2] <= counts[1][2], "no orphan nodes pile up (%d -> %d)" % [counts[1][2], counts[2][2]])
	print("mem_budget failures=%d" % fails)
	get_tree().quit(1 if fails > 0 else 0)

extends Node
## Settings → Table colour in a game rebuilds the table (scenes/table/table3d.gd build frees every ball mesh):
## the balls must be back on the new cloth at once, where they were, not missing until the next shot moves them
## (user 2026-12-17, snooker: "the balls all disappear until i made a ghost shot").
## godot --headless --path . res://tests/cloth_keeps_balls.tscn
var fails := 0

func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: fails += 1

## ball id -> table position of every ball mesh showing on the table
func _shown(g: Node) -> Dictionary:
	var out := {}
	for id in g.table.balls.keys():
		var mi: Node3D = g.table.balls[id]
		if is_instance_valid(mi) and not mi.is_queued_for_deletion() and mi.is_visible_in_tree():
			out[id] = mi.global_position
	return out

func _ready() -> void:
	App.OFFLINE = true
	var cloth0 := App.cloth
	preload("res://scenes/game/game.gd").no_intro = true
	for game in ["snooker", "eight"]:
		App.cloth = "baize"
		App.launch = {"game": game, "mode": "cpu", "level": "medium", "cue": "oak"}
		var g = load("res://scenes/game/game.tscn").instantiate()
		add_child(g)
		await get_tree().create_timer(0.6).timeout
		if g.faceoff_view != null and g.faceoff_view.has_method("finish"):
			g.faceoff_view.finish()
		await get_tree().create_timer(0.3).timeout
		g._open_settings()   # as in play: Settings open pauses the table (the computer's break waits)
		await get_tree().process_frame
		g.objects[3].active = false   # a ball already potted stays off the new cloth
		g._place_balls()
		await get_tree().process_frame
		var before := _shown(g)
		var on_table: int = 1 + g.objects.filter(func(b): return b.get("active", true) != false).size()
		for c in ["blue", "red", "ivory"]:
			App.cloth = c   # what Settings' colour buttons do, without saving the player's choice
			g._apply_setting("cloth")
			await get_tree().process_frame
			var after := _shown(g)
			var same := after.size() == before.size()
			for id in before:
				same = same and after.has(id) and after[id].distance_to(before[id]) < 0.01
			var edge = g.table.room_mat.get_shader_parameter("hud_edge")   # null until _frame sets it
			_check(edge is Vector2 and edge.x > 0.0 and edge.y > 0.0, "%s, table colour %s: the floor fades into the side panels (hud_edge %s)" % [game, c, edge])
			_check(before.size() == on_table and same and not after.has(int(g.objects[3].id)),
				"%s, table colour %s: all %d balls on the table still showing where they were, the potted one not (%d showing)" % [game, c, before.size(), after.size()])
		g._close_modal()
		g.queue_free()
		await get_tree().process_frame
	App.cloth = cloth0
	print("cloth_keeps_balls failures=%d" % fails)
	get_tree().quit(1 if fails > 0 else 0)

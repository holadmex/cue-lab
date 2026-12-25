extends Node
## Near-rail aim sweep: object ball on the top rail, cue ball across the table; renders the guide at
## small angle steps so the line can be checked for whipping. -- out=DIR
const Cap = preload("res://tests/capture.gd")
var g: Node3D
func _ready() -> void:
	var out := "user://"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="): out = a.substr(4)
	g = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.5).timeout
	g.new_game("eight", "practice")
	await get_tree().create_timer(0.5).timeout
	var R: float = Phys.R
	var ob := Vector2(Phys.W * 0.62, R + 0.4)
	var cp := Vector2(Phys.W * 0.30, Phys.H * 0.72)
	g.objects = [{"id": 1, "x": ob.x, "y": ob.y, "active": true}]
	g.cue = {"id": 0, "x": cp.x, "y": cp.y, "active": true}
	g._place_balls()
	var base := rad_to_deg((ob - cp).angle())
	var i := 0
	for d in [-1.6, -1.2, -0.8, -0.4, -0.05, 0.0, 0.05, 0.4]:
		g.angle = base + d
		g.dirty = true
		g._redraw_guide()
		if Cap.can_capture():
			await RenderingServer.frame_post_draw   # the guide is redrawn a frame later
		if not await Cap.shot(self, "%s/sweep%d.png" % [out, i]): return
		i += 1
	get_tree().quit()

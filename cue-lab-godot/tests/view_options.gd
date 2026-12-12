extends Node
## Renders the same Quick Play table from four camera options for the user to compare. -- out=DIR
var out := "user://"

func shot(name: String) -> void:
	await get_tree().create_timer(0.4).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="): out = a.substr(4)
	App.launch = {"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"}
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.8).timeout
	g.bg_paused = false
	var cam: Camera3D = g.cam
	var W: float = Phys.W
	var H: float = Phys.H
	var span_w: float = W + 2 * g.table.frame_w
	var span_h: float = H + 2 * g.table.frame_w
	var vp := get_viewport().get_visible_rect().size
	var r: Rect2 = g.hud.table_rect()
	await shot("view-A-flat")
	# B..D: perspective camera, tilted towards the player (bottom of the screen) by `tilt` degrees
	for opt in [["view-B-flat-perspective", 0.0, 28.0], ["view-C-slight-tilt", 12.0, 30.0], ["view-D-strong-tilt", 24.0, 32.0]]:
		var tilt: float = deg_to_rad(opt[1])
		var fov: float = opt[2]
		cam.projection = Camera3D.PROJECTION_PERSPECTIVE
		cam.keep_aspect = Camera3D.KEEP_HEIGHT
		cam.fov = fov
		cam.h_offset = 0
		cam.v_offset = 0
		# distance so the frame fits the table area (height decides; a tilt shortens the table on screen)
		var frac_h := r.size.y / vp.y
		var frac_w := r.size.x / vp.x
		var half_h := span_h / 2 * cos(tilt) / frac_h
		var half_w := span_w / 2 / frac_w / (vp.x / vp.y)
		var d := maxf(half_h, half_w) / tan(deg_to_rad(fov) / 2) * 1.04
		var centre := Vector3(W / 2, 0, H / 2)
		cam.position = centre + Vector3(0, d * cos(tilt), d * sin(tilt))
		cam.look_at(centre, Vector3(0, 0, -1) if tilt == 0.0 else Vector3.UP)
		var off := r.get_center() - vp / 2
		cam.h_offset = -off.x / vp.y * 2 * d * tan(deg_to_rad(fov) / 2)
		cam.v_offset = off.y / vp.y * 2 * d * tan(deg_to_rad(fov) / 2)
		g._schedule()
		await shot(opt[0])
	get_tree().quit()

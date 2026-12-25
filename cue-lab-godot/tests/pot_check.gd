extends Node
## Pots one ball into the bottom-right corner (or a side pocket with side=1) and saves pocket close-ups
## at fixed ages after the pot, printing the drop positions for comparison with app.mjs ballDraw.
## godot --path . --rendering-method mobile --resolution 1920x864 res://tests/pot_check.tscn -- out=DIR [game=eight] [side=1]
const Cap = preload("res://tests/capture.gd")
var g: Node3D
var args := {}
const AGES := [-0.02, 0.03, 0.07, 0.15, 0.25, 0.38, 0.45, 0.52, 0.58]
func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	g = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.5).timeout
	g.new_game(args.get("game", "eight"), "practice")
	await get_tree().create_timer(0.5).timeout
	var W: float = Phys.W
	var H: float = Phys.H
	var R: float = Phys.R
	var side := args.has("side")
	var target := Vector2(W / 2, H) if side else Vector2(W, H)
	var ball := target + (Vector2(0, -8 * R) if side else Vector2(-6 * R, -6 * R))
	var dir := (target - ball).normalized()
	var cuep := ball - dir * 12 * R
	g.objects = [{"id": 1 if g.game != "snooker" else 1, "x": ball.x, "y": ball.y, "active": true}]
	g.cue = {"id": 0, "x": cuep.x, "y": cuep.y, "active": true}
	g.angle = rad_to_deg(dir.angle())
	g._place_balls()
	g.power = 35.0
	g._execute_shot()
	g.set_process(false)
	var pot_t := -1.0
	for e in g.shot.events:
		if e.type == "pot":
			pot_t = e.t
			print("POT ", JSON.stringify(e))
	if pot_t < 0:
		print("NO POT")
		get_tree().quit()
		return
	var centre: Vector2 = g.cam.unproject_position(Vector3(target.x, 0, target.y))
	for age in AGES:
		g.shot_t = pot_t + age
		g._animate(0.0)
		# also print the interpolated (pre-drop) ball state the drop starts from
		var img: Image = await Cap.image(self)
		if img == null:
			return
		var box := Rect2i(int(centre.x) - 90, int(centre.y) - 90, 180, 180).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
		var crop := img.get_region(box)
		crop.resize(crop.get_width() * 2, crop.get_height() * 2, Image.INTERPOLATE_NEAREST)
		crop.save_png("%s/age_%03d.png" % [args.out, int(round(age * 100)) + 2])
		var mi: MeshInstance3D = g.table.balls[1]
		print("AGE %.2f visible=%s pos=(%.5f, %.5f) scale=%.4f" % [age, mi.visible, mi.position.x, mi.position.z, mi.basis.get_scale().x])
	get_tree().quit()

extends Node
## Review 25 Dec §4: at 1200 x 540 (the same 1920 x 864 layout the stretch gives) SPIN on the Practice break covered
## the front of the rack. The panel keeps the white, the impact point, the ball hit and the finish in view: at full
## size when a spot clears them, else smaller (80 %, then 65 %) with the spin ball still thumb-sized. Both power-bar
## sides; 8-ball, 9-ball and snooker breaks; an open table keeps the full size.
var fails := 0
var g: Node3D

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

## The table points under the panel as drawn (its scale included)
func _covers(panel: Control, p: Dictionary) -> bool:
	var R: float = Phys.R
	var tl: Vector2 = panel.global_position
	var br: Vector2 = tl + panel.size * panel.scale
	var a: Array = g._table_point(tl)
	var b: Array = g._table_point(br)
	return p.x > minf(a[0], b[0]) - R and p.x < maxf(a[0], b[0]) + R and p.y > minf(a[1], b[1]) - R and p.y < maxf(a[1], b[1]) + R

func _ready() -> void:
	App.OFFLINE = true
	get_window().size = Vector2i(1200, 540)
	await get_tree().process_frame
	for w in ["eight", "coach", "snooker"]:
		preload("res://scenes/game/tour.gd").set_state(w, "done")
	App.launch = {"game": "eight", "mode": "practice", "cue": "oak", "level": "medium"}
	g = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.5).timeout
	var vs: Vector2 = get_viewport().get_visible_rect().size
	print("INFO viewport %s" % [vs])
	check(absf(vs.x / vs.y - 1200.0 / 540.0) < .01, "the test runs at the 1200 x 540 shape (%s)" % [vs])
	for side in ["right", "left"]:
		App.power_side = side
		g.hud.apply_handedness()
		for game in ["eight", "nine", "snooker"]:
			g.new_game(game, "practice")
			await get_tree().create_timer(0.4).timeout
			if g.hud.spin_panel.visible:
				g.hud.spin_button.pressed.emit()
				await get_tree().create_timer(0.2).timeout
			g.hud.spin_button.pressed.emit()
			await get_tree().create_timer(0.4).timeout
			var panel: Control = g.hud.spin_panel
			var end: Dictionary = g._aim_hit()
			var must := {"the white": g.cue, "the impact": end}
			if end.get("hit") != null:
				must["the ball hit"] = end.hit
			var covered := []
			for k in must:
				if _covers(panel, must[k]):
					covered.append(k)
			check(panel.visible and covered.is_empty(), "%s bar, %s break: SPIN keeps %s in view (covers %s, scale %.2f)" % [side, game, ", ".join(must.keys()), covered, panel.scale.x])
			var pad: float = g.hud.spin_pad.size.x * panel.scale.x if g.hud.spin_pad != null else 0.0
			check(pad >= 120.0, "%s bar, %s break: the spin ball stays %.0f px across (at least 120 of 864 high)" % [side, game, pad])
			g.hud.spin_button.pressed.emit()
			await get_tree().create_timer(0.2).timeout
	# an open table: full size
	App.power_side = "right"
	g.hud.apply_handedness()
	g.new_game("eight", "practice")
	await get_tree().create_timer(0.4).timeout
	g.match_state.breaking = false
	g.match_state.ballInHand = false
	g.match_state.placement = null
	g.objects = [{"id": 1, "x": Phys.W * .3, "y": Phys.H * .3, "active": true}]
	g.cue = {"id": 0, "x": Phys.W * .2, "y": Phys.H * .3, "active": true}
	g._place_balls()
	g.angle = 0.0
	g.dirty = true
	g._preview(false)
	await get_tree().create_timer(0.3).timeout
	g.hud.spin_button.pressed.emit()
	await get_tree().create_timer(0.4).timeout
	check(is_equal_approx(g.hud.spin_panel.scale.x, 1.0) and not _covers(g.hud.spin_panel, g.cue), "an open table: SPIN at full size, clear of the white (scale %.2f)" % g.hud.spin_panel.scale.x)
	print("spin_dock: %s" % ("PASS" if fails == 0 else "%d FAILED" % fails))
	get_tree().quit(1 if fails else 0)

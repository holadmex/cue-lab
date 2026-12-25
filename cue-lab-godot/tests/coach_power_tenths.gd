extends Node
## Fix brief 24 Dec §5: COACH's power numbers must be reachable and must match the check. Snooker fixture 2 accepted
## 40.0–40.2%; a 40.3% pull also read "40%" and stayed gold. A frame narrower than 3 points now shows the pull and
## COACH's pace in tenths, COACH's number is always a pull the bar can make inside the frame, the after-shot words
## use the same numbers, and every 0.1 step can be dragged to on both bar sides and a small screen.
##   godot --headless --path cue-lab-godot res://tests/coach_power_tenths.tscn
var fails := 0
const HudS = preload("res://scenes/game/hud.gd")
const CA = preload("res://scenes/game/coach_ai.gd")
const GameS = preload("res://scenes/game/game.gd")
const I18n := preload("res://core/i18n.gd")

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

## The drag fraction that makes pull_power give p exactly (bisection on the real formula), or -1
func _frac_for(p: float) -> float:
	var a := 0.0
	var b := 1.0
	for i in 60:
		var m := (a + b) / 2.0
		if GameS.pull_power(m) < p - 1e-4:
			a = m
		else:
			b = m
	return b if is_equal_approx(GameS.pull_power(b), p) else -1.0

## The middle of the drag positions that give p (what a finger aims at)
func _mid_for(p: float) -> float:
	var a := _frac_for(p)
	var b := _frac_for(snappedf(p + .1, .1))
	return (a + b) / 2.0 if a >= 0 and b >= 0 else a

func _ready() -> void:
	App.OFFLINE = true
	var band := [40.0, 40.2]
	# --- the words
	check(HudS.power_text(40.3, band) == "40.3%" and HudS.power_text(40.3) == "40%", "a narrow frame shows 40.3%, a wide one or none 40%")
	check(HudS.power_text(40.0, band) == "40.0%" and HudS.power_text(39.96, band) == "40.0%", "tenths are exact pulls (39.96 shows 40.0%)")
	check(HudS.power_text(40.3, [37.0, 43.0]) == "40%", "a frame of 3 points or more keeps whole numbers")
	check(is_equal_approx(HudS.attainable(40.13, band), 40.1) and is_equal_approx(HudS.attainable(40.04, [40.02, 40.2]), 40.1) and is_equal_approx(HudS.attainable(40.24, [40.0, 40.21]), 40.2), "COACH's number is a 0.1 pull inside the frame (40.04 in 40.02..40.2 shows 40.1)")
	# a wide frame with COACH's pace on its end (first review R63-2): tenths near the ends, whole numbers in between
	var wide := [40.0, 45.0]
	check(HudS.power_text(39.6, wide) == "39.6%" and HudS.power_text(39.5, wide) == "39.5%" and HudS.power_text(40.0, wide) == "40.0%" and HudS.power_text(44.7, wide) == "44.7%" and HudS.power_text(42.5, wide) == "43%", "a wide frame: 39.6%%, 40.0%% and 44.7%% near its ends, 43%% in its middle")
	var ww: Array = CA._pull_words({"power": 40.0, "pw_band": wide}, 39.6)
	check(ww == ["39.6%", "40.0%"], "after the shot, near an end: \"You used 39.6%%; COACH said 40.0%%\" (%s)" % [ww])
	var plan := {"kind": "pot", "power": 40.04, "pw_band": [40.02, 40.2]}
	check(CA.pull_in_band(plan, HudS.attainable(40.04, plan.pw_band)), "the number COACH shows turns the bar green")
	var w: Array = CA._pull_words({"power": 40.1, "pw_band": band}, 40.3)
	check(w == ["40.3%", "40.1%"], "after the shot: \"You used 40.3%%; COACH said 40.1%%\" (%s)" % [w])
	var w2: Array = CA._pull_words({"power": 52.0, "pw_band": [48.0, 56.0]}, 45.0)
	check(w2 == ["45%", "52%"], "a wide frame's words stay whole (%s)" % [w2])
	# the translated words still match their keys with a tenth in them
	I18n.apply("es")
	var t := tr("Missed. You used 40.3% power; COACH said 40.1%.")
	check("40.3" in t and "40.1" in t and t.begins_with("Fallaste"), "Spanish keeps the tenths (%s)" % t)
	I18n.apply("en")
	# --- every selectable step, 0.1 to 100, can be made by the drag
	var missing := []
	for k in range(1, 1001):
		if _frac_for(k / 10.0) < 0:
			missing.append(k / 10.0)
	check(missing.is_empty(), "every 0.1 pull from 0.1 to 100 is a drag position (%d missing: %s)" % [missing.size(), missing.slice(0, 5)])
	# --- in the game: the bar and the readout, on both sides and a small screen
	for side in ["right", "left"]:
		App.power_side = side
		get_window().size = Vector2i(1200, 540)
		var g = load("res://scenes/game/game.tscn").instantiate()
		add_child(g)
		await get_tree().create_timer(0.5).timeout
		g.new_game("snooker", "practice")
		await get_tree().create_timer(0.3).timeout
		if g.faceoff_view != null and g.faceoff_view.has_method("finish"): g.faceoff_view.finish()
		g.hud.set_coach_targets(40.1, false, [0.0, 0.0], band)
		check(is_equal_approx(g.hud.coach_power, 40.1), "%s bar: COACH's notch at 40.1" % side)
		var bar: Control = g.hud.power_bar
		var start_y := 20.0
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT; ev.pressed = true; ev.position = Vector2(bar.size.x / 2, start_y)
		g.hud._power_input(ev)
		var inner_end: float = bar.size.y - 24.0
		var usable := maxf(maxf((bar.size.y - 40.0) * 0.48, (inner_end - 16.0) - start_y), 80.0)
		var bad := []
		for x in [39.9, 40.0, 40.1, 40.2, 40.3]:
			var mv := InputEventMouseMotion.new()
			mv.position = Vector2(bar.size.x / 2, start_y + _mid_for(x) * usable)
			g.hud._power_input(mv)
			var want := "%.1f%%" % x
			if not is_equal_approx(g.power, x) or g.hud.power_pct.text != want:
				bad.append([x, g.power, g.hud.power_pct.text])
		check(bad.is_empty(), "%s bar, 1200x540: the drag reaches 39.9..40.3 and the readout shows each in tenths (%s)" % [side, bad])
		var px := GameS.pull_power((_frac_for(40.0) * usable + 1.0) / usable) - 40.0
		print("INFO %s bar, 1200x540: one screen point of drag at 40%% moves the pull %.2f (bar %.0f tall)" % [side, px, bar.size.y])
		var up := InputEventMouseButton.new()
		up.button_index = MOUSE_BUTTON_LEFT; up.pressed = false; up.position = Vector2(bar.size.x / 2, start_y)
		g.hud.cancel_pull()
		g.queue_free()
		await get_tree().process_frame
	App.power_side = "right"
	print("coach_power_tenths: %s" % ("PASS" if fails == 0 else "%d FAILED" % fails))
	get_tree().quit(1 if fails else 0)

extends Node
## The computer's shot never shows the player's aiming warnings (user 2026-12-18: "why is computer guide line shot
## showing too short to reach, take it out"). While the computer has the table the guide works its shot out from the
## computer's own planned power and spin, not from the power bar filling up during the stroke or the spin dot gliding
## (that showed "Too soft to reach" early in every pull); no warning shows in Watch, during a computer ball in hand,
## or while it looks round the table; a warning left from the player's aim goes when the computer steps up; and the
## player's own warnings still show on their next turn. All four games. Prints CPU_NO_MISS_TAG OK.
var fails := 0

func ok(cond: bool, what: String) -> void:
	print(("PASS " if cond else "FAIL ") + what)
	if not cond:
		fails += 1

func game(launch: Dictionary) -> Node3D:
	for c in get_children():
		c.queue_free()
	await get_tree().process_frame
	preload("res://scenes/game/game.gd").no_intro = true
	App.launch = launch
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.6).timeout
	g.bg_paused = false
	return g

## One legal ball 90 cm straight ahead of the white, nothing else in the way.
func lay_out(g: Node3D, turn: String) -> int:
	var m: Dictionary = g.match_state
	m.turn = turn
	m.breaking = false
	m.ballInHand = false
	var id: int = Rules.legal_targets(m, g.objects, turn)[0]
	for b in g.objects:
		if int(b.id) == id:
			b.x = Phys.W * .3 + 90.0
			b.y = Phys.H * .5
			b.active = true
		elif absf(float(b.y) - Phys.H * .5) < 3 * Phys.R and float(b.x) > Phys.W * .3 - 3 * Phys.R:
			b.y = Phys.H * .5 + (6 * Phys.R if float(b.y) >= Phys.H * .5 else -6 * Phys.R)   # off the line
	g.cue = {"x": Phys.W * .3, "y": Phys.H * .5, "id": 0, "active": true}
	g.angle = 0.0
	g._place_balls()
	return id

## Every frame from the call until the stroke is struck: warnings seen, and the inputs the guide predicted with.
func watch_stroke(g: Node3D, plan: Dictionary, label: String, max_s := 12.0) -> void:
	var seen := {}
	var off_plan := 0
	var frames := 0
	var ring := false   # the finish ring's full guide worked out from the plan, seen while the computer pulls
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < max_s * 1000 and not g.playing:
		await get_tree().process_frame
		if g.playing:
			break
		frames += 1
		if g.hud.miss_tag.visible:
			seen["miss: " + g.hud.miss_label.text] = true
		if g.hud.tag_box.visible:
			seen["bank: " + g.hud.tag_label.text] = true
		var o: Dictionary = g._current(g._guide_power())
		if absf(float(o.power) - float(plan.power)) > 1e-4 or absf(float(o.top) - float(plan.top)) > 1e-4 or absf(float(o.side) - float(plan.side)) > 1e-4:
			off_plan += 1
		# the shown prediction itself (worked out every ~0.13 s), once the first one after the plan is in
		if Time.get_ticks_msec() - t0 > 400 and g.prediction != null and absf(float(g.prediction.get("simPower", -1.0)) - float(plan.power)) > 1e-4:
			off_plan += 1
		if g.charging and g.last_full != null and g.last_full.get("finish_key", "") == g._full_key() and g.finish_shown:
			ring = true
		if g.charging and not (g.pull_job.is_empty() and g.pull_finish == null):
			seen["a player's pull guide was worked out"] = true
		if g.hud.power_win != null:
			seen["bank power window %s" % [g.hud.power_win]] = true
	ok(g.playing, "%s: the computer strikes (%d frames)" % [label, frames])
	ok(seen.is_empty(), "%s: no aiming warning or bank tag during the computer's shot %s" % [label, seen.keys()])
	ok(off_plan == 0, "%s: the guide predicts with the computer's planned power and spin every frame (%d off in %d frames)" % [label, off_plan, frames])
	ok(ring, "%s: the finish ring is the plan's own full guide while it pulls" % label)

func _ready() -> void:
	# 1. the computer's stroke in every game: power bar and spin dot animate, the guide uses the plan
	for gm in ["eight", "uk", "nine", "snooker"]:
		var g := await game({"game": gm, "mode": "cpu", "level": "medium", "cue": "oak"})
		lay_out(g, "cpu")
		g.bank_on = gm in ["uk", "snooker"]   # BANK on: only the shot's own bank line, none of the player's advice
		var plan := {"angle": 0.0, "power": 30.0, "top": -0.4, "side": 0.2}
		g.cpu_job += 1
		g._cpu_ready(g.cpu_job, plan)
		await watch_stroke(g, plan, gm)
	# 2. a computer ball in hand: the glide, then the stroke
	var g := await game({"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"})
	lay_out(g, "cpu")
	g.match_state.ballInHand = true
	var spot := {"x": float(g.cue.x), "y": float(g.cue.y)}
	g.cue = {"x": Phys.W * .3 - 40.0, "y": Phys.H * .3, "id": 0, "active": true}
	var bih := {"cue": spot, "angle": 0.0, "power": 22.0, "top": 0.3, "side": 0.0}
	g.cpu_job += 1
	g._cpu_ready(g.cpu_job, bih)
	await watch_stroke(g, bih, "ball in hand")
	# 3. a soft safety (the white only just reaches the ball): still no warning
	g = await game({"game": "nine", "mode": "cpu", "level": "medium", "cue": "oak"})
	lay_out(g, "cpu")
	var safe := {"angle": 0.0, "power": 9.0, "top": 0.0, "side": 0.0}
	g.cpu_job += 1
	g._cpu_ready(g.cpu_job, safe)
	await watch_stroke(g, safe, "soft safety")
	# 3b. a roll-up that really stops short of the ball (its own planned power): a warning is the player's, not the computer's
	g = await game({"game": "uk", "mode": "cpu", "level": "medium", "cue": "oak"})
	lay_out(g, "cpu")
	var short := {"angle": 0.0, "power": 3.0, "top": 0.0, "side": 0.0}
	g.cpu_job += 1
	g._cpu_ready(g.cpu_job, short)
	await watch_stroke(g, short, "roll-up short of the ball")
	# 4. the player's warning stays theirs: shown on their aim, gone the moment the computer steps up
	g = await game({"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"})
	lay_out(g, "human")
	g.power = 3.0
	g._preview(false)
	ok(g.hud.miss_tag.visible and g.hud.miss_label.text == "Too soft to reach", "player: a too-soft aim still warns (%s)" % g.hud.miss_label.text)
	g.match_state.turn = "cpu"
	g.power = 0.0
	g._cpu_turn()
	ok(not g.hud.miss_tag.visible, "handover: the player's warning goes when the computer steps up")
	g.cpu_shot = {"angle": 0.0, "power": 80.0, "top": 0.0, "side": 0.0}   # as if left from the computer's last shot
	g._cpu_turn()
	ok(g.cpu_shot == null and not is_equal_approx(g._guide_power(), 80.0), "a new computer turn drops the last plan before it has its own")
	var looked := {}
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 1500 and not g.playing:
		await get_tree().process_frame
		if g.hud.miss_tag.visible:
			looked[g.hud.miss_label.text] = true
		if g.thinking and g.finish_shown:
			looked["a finish ring before the computer has a plan"] = true
	ok(looked.is_empty(), "looking round the table and thinking: no warning %s" % [looked.keys()])
	g.cpu_job += 1
	g.thinking = false
	# ...and back to the player after a computer shot: warnings work again, with the player's own power
	g = await game({"game": "snooker", "mode": "cpu", "level": "medium", "cue": "oak"})
	lay_out(g, "cpu")
	var p2 := {"angle": 0.0, "power": 25.0, "top": 0.0, "side": 0.0}
	g.cpu_job += 1
	g._cpu_ready(g.cpu_job, p2)
	await watch_stroke(g, p2, "snooker before the player's turn")
	var t1 := Time.get_ticks_msec()
	while g.playing and Time.get_ticks_msec() - t1 < 15000:
		await get_tree().process_frame
	ok(g.cpu_shot == null, "the computer's plan is dropped when its shot is over")
	await get_tree().create_timer(0.5).timeout
	g.cpu_job += 1
	g.thinking = false
	lay_out(g, "human")
	g.power = 3.0
	g._preview(false)
	ok(g.hud.miss_tag.visible and g.hud.miss_label.text == "Too soft to reach" and is_equal_approx(g._guide_power(), 3.0),
		"player after a computer shot: their own power and warning again (%s, %.1f)" % [g.hud.miss_label.text, g._guide_power()])
	# 4a. a pull the player was holding when the clock ran out: none of it carries into the computer's turn
	g = await game({"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"})
	lay_out(g, "human")
	g.power = 3.0
	g._preview(false)
	g.pull_base = g.prediction
	g.pull_finish = {"key": "old", "white": {"x": 1.0, "y": 1.0}}
	g.cpu_shot = {"angle": 0.0, "power": 80.0, "top": 0.0, "side": 0.0}
	g._apply_timeout()
	ok(g.cpu_shot == null, "the shot clock running out drops a computer plan")
	g.match_state.turn = "cpu"
	g._cpu_turn()
	ok(g.pull_base == null and g.pull_finish == null, "the computer steps up: the player's held-pull guide and finish are gone")
	g.cpu_job += 1
	g.thinking = false
	# 4b. restarting mid-stroke drops the plan
	g = await game({"game": "nine", "mode": "cpu", "level": "medium", "cue": "oak"})
	lay_out(g, "cpu")
	g.cpu_job += 1
	g._cpu_ready(g.cpu_job, {"angle": 0.0, "power": 40.0, "top": 0.0, "side": 0.0})
	await get_tree().create_timer(0.5).timeout
	g.new_game("nine", "cpu", "medium")
	ok(g.cpu_shot == null, "restart in the middle of the computer's stroke: its plan goes too")
	# 4c. BANK on and the computer goes in-off: no bank tag ("Scratch") and no warning, the shot still plays
	g = await game({"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"})
	var tid := lay_out(g, "cpu")
	for b in g.objects:
		if int(b.id) == tid:
			b.x = Phys.W / 2
			b.y = 14.0
		elif absf(float(b.x) - Phys.W / 2) < 4 * Phys.R and float(b.y) < 80.0:
			b.x = Phys.W / 2 + 10 * Phys.R
	g.cue = {"x": Phys.W / 2, "y": 70.0, "id": 0, "active": true}
	g.angle = -90.0
	g._place_balls()
	g.bank_on = true
	var in_off := {"angle": -90.0, "power": 70.0, "top": 0.8, "side": 0.0}
	g.cpu_job += 1
	g._cpu_ready(g.cpu_job, in_off)
	await watch_stroke(g, in_off, "BANK on, the computer goes in-off")
	ok(g.shot.get("end", [{}])[0].get("active", true) == false, "...and that shot really does put the white in")
	# 4d. a bank window for this aim is known (as if worked out on the player's turn): the computer's shot neither shows
	# it (power band, "pull to" route) nor starts a new one
	g = await game({"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"})
	var bid := lay_out(g, "cpu")
	g.bank_on = true
	g.cpu_shot = {"angle": 0.0, "power": 30.0, "top": 0.0, "side": 0.0}
	g.bank_key = g._bank_key(bid)
	g.bank_res = {"pocket": 4, "blocked": false, "min": 40, "max": 60, "power": 50, "route": [[10.0, 10.0], [20.0, 20.0]]}
	var jobs: int = g.bank_job
	g._request_bank_window()
	g._redraw_guide()
	ok(g.hud.power_win == null and g.bank_job == jobs and g.bank_busy != g._bank_key(bid),
		"BANK on, the computer's turn: no power band from the player's bank window, and none worked out (%s)" % [g.hud.power_win])
	g.match_state.turn = "human"
	g.cpu_shot = null
	g._redraw_guide()
	ok(g.hud.power_win != null, "...while on the player's turn that same window shows (%s)" % [g.hud.power_win])
	# 4e. no bank window known for this aim yet: the computer's turn starts no search for one
	g.match_state.turn = "cpu"
	g.cpu_shot = {"angle": 0.0, "power": 30.0, "top": 0.0, "side": 0.0}
	g.bank_key = ""
	g.bank_busy = ""
	g.bank_res = {}
	jobs = g.bank_job
	g._request_bank_window()
	ok(g.bank_job == jobs and g.bank_busy == "", "BANK on, the computer's turn, nothing known yet: no bank window worked out (job %d -> %d)" % [jobs, g.bank_job])
	# 5. Watch (computer against computer), the real turn: planning, looking round, the stroke
	g = await game({"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak", "watch": true})
	lay_out(g, "human")
	g._cpu_turn()
	var w_seen := {}
	t0 = Time.get_ticks_msec()
	var w_since := -1
	while Time.get_ticks_msec() - t0 < 20000 and not g.playing:
		await get_tree().process_frame
		if g.hud.miss_tag.visible:
			w_seen[g.hud.miss_label.text] = true
		if g.cpu_shot != null and w_since < 0:
			w_since = Time.get_ticks_msec()
		if w_since >= 0 and Time.get_ticks_msec() - w_since > 400 and not g.playing and g.prediction != null \
				and absf(float(g.prediction.get("simPower", -1.0)) - float(g.cpu_shot.power)) > 1e-4:
			w_seen["prediction off the plan's power"] = true
	ok(g.playing, "Watch: the computer plays its planned shot")
	ok(w_seen.is_empty(), "Watch: no aiming warning from planning to stroke %s" % [w_seen.keys()])
	print("CPU_NO_MISS_TAG " + ("OK" if fails == 0 else "FAILED %d" % fails))
	get_tree().quit(1 if fails else 0)

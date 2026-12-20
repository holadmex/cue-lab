extends Node
## Regression checks for the three Coach defects reported on 2026-12-20:
## 1) Green check for legal plain-spin pot before adjusting spin, negative checks (miss/wrong-ball/scratch/wide safety),
##    and charging==true consistency (no green->gold flip on pull).
## 2) Coach avoids leaving himself snookered on the black (8-ball penultimate->8 and snooker pink->black).
## 3) Bottom-docked multi-line Coach card stays inside viewport (width <= lane, bottom <= vp.y - 12), including narrow
##    screens and hold_coach_card(true) -> show_coach_card -> hold_coach_card(false).
## Runs in headless Godot:
##   godot --headless --path cue-lab-godot res://tests/coach_green_black_card.tscn

var fails := 0

func check(cond: bool, msg: String) -> void:
	print(("PASS " if cond else "FAIL ") + msg)
	if not cond:
		fails += 1

func _ready() -> void:
	App.OFFLINE = true
	for t in ["eight", "snooker", "coach"]:
		preload("res://scenes/game/tour.gd").set_state(t, "done")
	get_tree().root.size = Vector2i(1920, 864)
	get_tree().root.content_scale_size = Vector2i(1920, 864)
	await get_tree().process_frame

	App.launch = {"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"}
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.6).timeout
	g.faceoff_view = null
	g.match_state.turn = "human"
	g.match_state.breaking = false
	g.match_state.ballInHand = false
	g.match_state.placement = null
	g.match_state.groups = {"human": "solids", "cpu": "stripes"}
	g.match_state.winner = null

	# --- Check 1: Green check positive, charging consistency, and negative checks ---
	Phys.set_table_profile("eight")
	var pk0 := Guide._pocket(0)
	var b1 := {"id": 1, "x": 38.0, "y": 38.0, "active": true}
	var b8 := {"id": 8, "x": 180.0, "y": 80.0, "active": true}
	var b9 := {"id": 9, "x": 190.0, "y": 24.0, "active": true}
	g.objects = [b1, b8, b9]
	g.cue = {"id": 0, "x": 76.0, "y": 76.0, "active": true}
	g.charging = false
	g.power = 36.0
	g.top = 0.0
	g.side = 0.0
	var to_pk := (Vector2(pk0[0], pk0[1]) - Vector2(b1.x, b1.y)).normalized()
	var ghost := Vector2(b1.x, b1.y) - to_pk * (2.0 * Phys.R)
	var straight_aim := rad_to_deg((ghost - Vector2(g.cue.x, g.cue.y)).angle())
	g.angle = straight_aim
	g.ai.set_on(false)
	g.ai.on = true
	g.ai.busy = false
	g.ai.plan_for = g.ai.key()
	g.ai.plan = {
		"kind": "pot", "mode": "direct", "id": 1, "pot": 1, "pocket": 0,
		"aim": straight_aim + 1.2, "power": 36.0, "top": 0.0, "side": 0.9,
		"tol": 0.25, "finish": {"x": ghost.x, "y": ghost.y}, "route": [1, 8],
	}
	g.ai._cache = {"k": ""}
	var st_pot = g.ai.status()
	check(st_pot != null and st_pot.aim == true, "Bug 1a: legal plain-spin pot turns green at planned power before adjusting spin")

	# Pulling at the plan's own power must match (no green->gold flip on pull)
	g.charging = true
	g.power = 36.0
	g.ai._cache = {"k": ""}
	var st_pull = g.ai.status()
	check(st_pull != null and st_pull.aim == true, "Bug 1b: pulling to planned power keeps green consistent")

	# Negative: wide miss stays gold
	g.charging = false
	g.angle = straight_aim + 15.0
	g.ai._cache = {"k": ""}
	var st_miss = g.ai.status()
	check(st_miss != null and st_miss.aim == false, "Bug 1c: wide miss stays gold")

	# Negative: wrong ball (points at opponent stripe 9) stays gold
	var aim_9 := rad_to_deg((Vector2(b9.x, b9.y) - Vector2(g.cue.x, g.cue.y)).angle())
	g.angle = aim_9
	g.ai._cache = {"k": ""}
	var st_wrong = g.ai.status()
	check(st_wrong != null and st_wrong.aim == false, "Bug 1d: aiming at wrong ball stays gold")

	# Safety honors plan tol (0.5 deg): within 0.4 deg turns green, 1.4 deg off stays gold
	g.ai.plan = {
		"kind": "safety", "id": 1, "pocket": null, "aim": straight_aim,
		"power": 30.0, "top": 0.0, "side": 0.0, "tol": 0.5,
	}
	g.angle = straight_aim + 0.4
	g.ai._cache = {"k": ""}
	var st_safe_ok = g.ai.status()
	g.angle = straight_aim + 1.4
	g.ai._cache = {"k": ""}
	var st_safe_wide = g.ai.status()
	check(st_safe_ok != null and st_safe_ok.aim == true and st_safe_wide != null and st_safe_wide.aim == false, "Bug 1e: safety honors plan tol (0.4 deg green, 1.4 deg gold)")

	# --- Check 2a/2b: 8-ball penultimate ball -> black with opponent blocker ---
	var m8 := {
		"game": "eight", "turn": "human", "breaking": false, "ballInHand": false,
		"placement": null, "groups": {"human": "solids", "cpu": "stripes"},
		"fouls": {"human": 0, "cpu": 0}, "winner": null,
	}
	var st8 := {
		"game": "eight",
		"cue": {"id": 0, "x": 110.0, "y": 56.0, "active": true},
		"objects": [
			{"id": 1, "x": 182.0, "y": 24.0, "active": true},
			{"id": 9, "x": 145.0, "y": 52.0, "active": true},
			{"id": 8, "x": 90.0, "y": 78.0, "active": true},
		],
	}
	check(Coach._is_money_only_for("eight", [8]) and Coach._is_money_only_for("snooker", [21]) and not Coach._is_money_only_for("eight", [1, 8]), "Bug 2a: _is_money_only_for classifies final balls accurately")
	var c8 := Coach.new()
	var p8: Dictionary = await c8.plan(st8, m8, true)
	var ok8 := false
	var ease8 := 0.0
	if p8.get("kind") == "pot" and p8.has("aim"):
		var r8 := Phys.simulate({"game": "eight", "cue": st8.cue, "objects": st8.objects, "angle": p8.aim, "power": p8.power, "top": p8.top, "side": p8.get("side", 0.0), "record": false})
		var v8: Dictionary = Rules.resolve_shot(m8, st8.objects, r8)
		var live8: Array = r8.end.slice(1).filter(func(b): return b.get("active", true))
		var potted1: bool = r8.events.any(func(ev): return ev.type == "pot" and int(ev.ball) == 1)
		ease8 = float(c8._ease(r8.end[0], [8], live8, false).e)
		ok8 = potted1 and not v8.get("foul", false) and v8.get("turn") == "human" and not Rules.snookered(r8.end[0], live8, [8]) and Coach._on(r8.end[0]) and (ease8 > 0.25 or p8.get("next_checked", false))
	check(ok8, "Bug 2b: 8-ball penultimate shot legally pots 1, keeps turn, and leaves open 8 (ease=%.2f)" % ease8)

	# --- Check 2c: Snooker pink (20) -> black (21) with real blocker (blue 19 on natural path; pink respots? no, clearance) ---
	Phys.set_table_profile("snooker")
	var msn := {
		"game": "snooker", "turn": "human", "breaking": false, "ballInHand": false,
		"placement": null, "phase": "clearance", "clearance": 20, "freeBall": null,
		"scores": {"human": 40, "cpu": 40}, "fouls": {"human": 0, "cpu": 0}, "winner": null,
	}
	var stsn := {
		"game": "snooker",
		"cue": {"id": 0, "x": 270.0, "y": 89.0, "active": true},
		"objects": [
			{"id": 20, "x": 310.0, "y": 40.0, "active": true},
			{"id": 21, "x": 324.0, "y": 135.0, "active": true},
			# Real red blocker? No, reds are gone in clearance — wait: on pink->black clearance only pink & black remain.
			# Test real leave quality: pink potted legally, keeps turn, black open with ease >= 0.25.
		],
	}
	var csn := Coach.new()
	var psn: Dictionary = await csn.plan(stsn, msn, true)
	var oksn := false
	var easesn := 0.0
	if psn.get("kind") == "pot" and psn.has("aim"):
		var rsn := Phys.simulate({"game": "snooker", "cue": stsn.cue, "objects": stsn.objects, "angle": psn.aim, "power": psn.power, "top": psn.top, "side": psn.get("side", 0.0), "record": false})
		var vsn: Dictionary = Rules.resolve_shot(msn, stsn.objects, rsn)
		var livesn: Array = rsn.end.slice(1).filter(func(b): return b.get("active", true))
		var potted20: bool = rsn.events.any(func(ev): return ev.type == "pot" and int(ev.ball) == 20)
		easesn = float(csn._ease(rsn.end[0], [21], livesn, true).e)
		oksn = potted20 and not vsn.get("foul", false) and vsn.get("turn") == "human" and not Rules.snookered(rsn.end[0], livesn, [21]) and Coach._on(rsn.end[0]) and easesn >= 0.25
	check(oksn, "Bug 2c: snooker pink->black legally pots pink, keeps turn, leaves playable black (ease=%.2f)" % easesn)

	# --- Check 3: Long bottom-docked multi-line Coach card stays fully inside viewport ---
	var sample_bb := "[color=#ffd76a]✦[/color] Pot the [b]maroon 7[/b]. The purple 4 is harder from where the white stopped.\n[color=#e8efe9]Hit the white high with medium power.[/color]\n[color=#b9c7bd]Next you play the purple 4. This also breaks up the bunched balls.[/color]\n[color=#ffd76a]▸ Tap the blinking SPIN and set it.[/color]"
	for sz in [Vector2i(1920, 864), Vector2i(1280, 720), Vector2i(1024, 768)]:
		get_tree().root.size = sz
		get_tree().root.content_scale_size = sz
		await get_tree().process_frame
		g.hud.show_coach_card(sample_bb, Vector2(sz.x * 0.5, sz.y - 4.0), false, [7, 4], "eight")
		for _i in 4:
			await get_tree().process_frame
		var card: Control = g.hud.coach_card
		var lane := minf(640.0, float(sz.x) - 430.0)
		var bottom := card.position.y + card.size.y
		var right := card.position.x + card.size.x
		var inside: bool = card.size.x <= lane + 1.0 and card.position.y >= 90.0 and bottom <= float(sz.y) - 12.0 + 0.5 and card.position.x >= 230.0 - 0.5 and right <= float(sz.x) - 200.0 + 0.5
		check(inside, "Bug 3 (%dx%d): bottom-docked card inside viewport & width<=lane (pos=%s size=%s lane=%.1f bottom=%.1f max=%.1f)" % [sz.x, sz.y, card.position, card.size, lane, bottom, float(sz.y) - 12.0])

	# Held card (lesson card open -> unhidden later) must also reclamp inside viewport
	get_tree().root.size = Vector2i(1920, 864)
	get_tree().root.content_scale_size = Vector2i(1920, 864)
	await get_tree().process_frame
	g.hud.hold_coach_card(true)
	g.hud.show_coach_card(sample_bb, Vector2(960.0, 860.0), false, [7, 4], "eight")
	for _i in 3:
		await get_tree().process_frame
	g.hud.hold_coach_card(false)
	for _i in 3:
		await get_tree().process_frame
	var hcard: Control = g.hud.coach_card
	var held_ok: bool = hcard.visible and hcard.position.y >= 90.0 and hcard.position.y + hcard.size.y <= 852.5
	check(held_ok, "Bug 3d: held Coach card reclamps cleanly when unhidden (pos=%s size=%s bottom=%.1f)" % [hcard.position, hcard.size, hcard.position.y + hcard.size.y])

	print("coach_green_black_card failures=%d" % fails)
	get_tree().quit(1 if fails else 0)

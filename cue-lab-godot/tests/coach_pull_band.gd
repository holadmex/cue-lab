extends Node
## COACH's pull frame (owner 2026-12-24: "the pull and release should have a frame or benchmark like the spin, so even
## if a player pull below or a little above the coach pull %, the cue ball will still be in a perfect postion").
## On random 8-ball and snooker tables (seeded) COACH's pot plans carry pw_band [lo, hi]:
##  - every pace it claims (a quarter point, then every half point), played as the real stroke, pots the ball and
##    leaves the next ball nearly as easy as COACH's own pace (core/coach.gd _band_leave, _band_need); its ends
##    hold with the spin a quarter off (still a green SPIN) wherever COACH's own pace does; the step past an end does not hold
##  - no frame only where COACH's own pace leaves nothing good on (then the plain +-3)
##  - the pull goes green inside the frame and not 0.6 outside it (the old fixed +-3 went green on paces that
##    threw the white out of position: 267 of 324 8-ball pots in the probe)
##  - the power bar holds the frame, sent by COACH's own refresh (ticks)
##   godot --headless --path cue-lab-godot res://tests/coach_pull_band.tscn
var fails := 0
var g: Node3D
## A COACH whose pot always leaves the next ball snookered: no frame (first review R60-2: the frame opened to +-10)
class PoorCoach:
	extends Coach
	func _band_leave(r: Dictionary, t: Dictionary, _nid: int):
		return null if _judge(r, t) == null else 0.0
func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func _real(p: Dictionary, pw: float, dtop := 0.0, dside := 0.0) -> Dictionary:
	g.angle = float(p.aim)
	var tip := Vector2(float(p.side) + dside, float(p.top) + dtop).limit_length(2.0)
	return Phys.simulate(g._current(pw, null, false).merged({"record": true, "top": tip.y, "side": tip.x}, true))

func _ready() -> void:
	App.OFFLINE = true
	for t in ["eight", "snooker", "coach", "uk"]:
		preload("res://scenes/game/tour.gd").set_state(t, "done")
	var narrow_seen := 0
	var poor_seen := 0
	for game in ["eight", "snooker"]:
		g = load("res://scenes/game/game.tscn").instantiate()
		add_child(g)
		await get_tree().create_timer(0.5).timeout
		g.new_game(game, "practice")
		await get_tree().create_timer(0.3).timeout
		if g.faceoff_view != null and g.faceoff_view.has_method("finish"): g.faceoff_view.finish()
		g.set_process(false)
		Phys.set_table_profile(game)
		var rng := RandomNumberGenerator.new(); rng.seed = 6161
		var R: float = Phys.R; var W: float = Phys.W; var H: float = Phys.H
		var done := 0
		var n := 0
		while done < 3 and n < 60:
			n += 1
			var objs := []
			var ids := [1, 2, 3, 9, 10, 8] if game != "snooker" else [1, 2, 3, 4, 16, 17, 18, 19, 20, 21]
			for id in ids:
				objs.append({"id": id, "active": true, "x": rng.randf_range(3 * R, W - 3 * R), "y": rng.randf_range(3 * R, H - 3 * R)})
			var cue := {"id": 0, "active": true, "x": rng.randf_range(3 * R, W - 3 * R), "y": rng.randf_range(3 * R, H - 3 * R)}
			var clash := false
			for o in objs:
				if Vector2(o.x - cue.x, o.y - cue.y).length() < 2.5 * R: clash = true
				for o2 in objs:
					if o != o2 and Vector2(o.x - o2.x, o.y - o2.y).length() < 2.5 * R: clash = true
			if clash: continue
			g.cue = cue; g.objects = objs; g.free_table = false
			var m: Dictionary = Rules.create_match("hard", game, "cpu")
			m.breaking = false; m.ballInHand = false; m.placement = null; m.turn = "human"
			if game == "snooker": m.phase = "red"
			else: m.groups = {"human": "solids", "cpu": "stripes"}
			g.match_state = m
			var co := Coach.new()
			var p: Dictionary = await co.plan({"game": game, "cue": cue, "objects": objs, "free_table": false}, m, true)
			if p.get("kind") != "pot" or p.get("pot") == null or not p.has("aim"): continue
			done += 1
			if done == 1 and game == "eight":
				var pc := PoorCoach.new()
				var pp: Dictionary = await pc.plan({"game": game, "cue": cue, "objects": objs, "free_table": false}, m, true)
				var ok_pc: bool = pp.get("kind") == "pot" and pp.get("pw_band") is Array and pp.pw_band.is_empty()
				g.ai.on = true; g.ai.busy = false; g.ai.plan = pp; g.ai.plan_for = g.ai.key()
				g.charging = true
				g.power = float(pp.power) + 2.9
				var near: bool = g.ai.status().power
				g.power = float(pp.power) + 3.2
				var far: bool = g.ai.status().power
				g.charging = false
				check(ok_pc and near and not far, "%s table %d: COACH's own pace leaving nothing on: no frame, the plain +-3 (band %s, +2.9 %s, +3.2 %s)" % [game, n, pp.get("pw_band"), near, far])
			var b = p.get("pw_band")
			var pw := float(p.power)
			var pt := p.merged({"hit": p.id}, true)
			var nid := int(p.next.id) if p.get("next") is Dictionary and p.next.get("id") != null else -1
			var base = co._band_leave(_real(p, pw), pt, nid)
			if base != null and float(base) >= 0 and float(base) < co.PACE_BAND_POOR:
				nid = -1
				base = co._band_leave(_real(p, pw), pt, nid)
			if b is Array and b.is_empty():
				# COACH's own pace leaves nothing good on: no frame, the plain +-3 (first review R60-2)
				check(base == null or (float(base) >= 0 and float(base) < co.PACE_BAND_POOR), "%s table %d: no frame only where COACH's own leave is poor (%s)" % [game, n, base])
				poor_seen += 1
				continue
			check(b is Array and b.size() == 2 and float(b[0]) <= pw and float(b[1]) >= pw, "%s table %d: the pot plan carries a pull frame round its %.0f%% (%s)" % [game, n, pw, b])
			if not (b is Array and b.size() == 2):
				continue
			var lo := float(b[0]); var hi := float(b[1])
			var need: float = co._band_need(base)
			# every pace the frame claims, as the real stroke: a quarter point and every half point (first review R60-1)
			var bad := []
			var pts := [pw, lo, hi]
			for d in co.PACE_BAND_STEPS:
				for sg in [-1.0, 1.0]:
					var x: float = pw + sg * float(d)
					if x >= lo - 1e-6 and x <= hi + 1e-6:
						pts.append(x)
			# and every pull the game can make (0.1 apart) in the last half point before each end (second review F60-4)
			for sg in [-1.0, 1.0]:
				var e_end: float = lo if sg < 0 else hi
				var gx: float = snappedf(e_end - sg * .5, .1)
				while (gx - e_end) * sg < -1e-6:
					if (gx - pw) * sg > 1e-6:
						pts.append(gx)
					gx = snappedf(gx + sg * .1, .1)
			for x in pts:
				var e = co._band_leave(_real(p, x), pt, nid)
				if e == null or float(e) < need:
					bad.append(x)
			check(base != null and bad.is_empty(), "%s table %d: every pull %.2f..%.2f pots and keeps the next ball (leave %s, need %.2f, %d paces, failing %s)" % [game, n, lo, hi, base, need, pts.size(), bad])
			# its ends hold at the spin a green SPIN mark still allows (first review R60-4)
			var spin_bad := []
			var spins := []   # the spin errors COACH's own pace survives
			var all_sp := [[co.PACE_BAND_SPIN, 0.0], [-co.PACE_BAND_SPIN, 0.0]]
			if float(p.side) != 0.0:
				all_sp.append_array([[0.0, co.PACE_BAND_SPIN], [0.0, -co.PACE_BAND_SPIN]])
			for sp in all_sp:
				var e0 = co._band_leave(_real(p, pw, sp[0], sp[1]), pt, nid)
				if e0 != null and float(e0) >= need:
					spins.append(sp)
			for x in ([lo, hi] if hi > lo else [lo]):
				if absf(x - pw) < 1e-6:
					continue
				for sp in spins:
					var dt: float = sp[0]
					var ds: float = sp[1]
					var e2 = co._band_leave(_real(p, x, dt, ds), pt, nid)
					if e2 == null or float(e2) < need:
						spin_bad.append([x, dt, ds])
			check(spin_bad.is_empty(), "%s table %d: the frame's ends keep the leave with the spin a quarter off (%s)" % [game, n, spin_bad])
			# the frame stops for a reason: between each end and the next step out, some pull (0.1 apart) loses the pot
			# or the leave, at COACH's spin or a spin error its own pace survives
			for sg in [-1.0, 1.0]:
				var edge: float = lo if sg < 0 else hi
				var off := absf(edge - pw)
				var nxt = null
				for d in co.PACE_BAND_STEPS:
					if float(d) > off + 1e-6:
						nxt = float(d)
						break
				if nxt == null:
					continue
				var lost := false
				var gx: float = snappedf(off + .1, .1)
				while gx <= nxt + 1e-6 and not lost:
					var px: float = pw + sg * gx
					if px < 2.0 or px > 100.0:
						lost = true
						break
					for sp in [[0.0, 0.0]] + spins:
						var e3 = co._band_leave(_real(p, px, sp[0], sp[1]), pt, nid)
						if e3 == null or float(e3) < need:
							lost = true
							break
					gx = snappedf(gx + .1, .1)
				check(lost, "%s table %d: past the frame's end %.1f a pull loses the pot or the leave by %.1f" % [game, n, edge, pw + sg * nxt])
			# the pull's green follows the frame
			g.ai.on = true; g.ai.busy = false; g.ai.plan = p; g.ai.plan_for = g.ai.key()
			g.charging = true
			g.power = lo + minf(.1, (hi - lo) / 2.0)
			var in_ok: bool = g.ai.status().power
			g.power = hi - minf(.1, (hi - lo) / 2.0)
			in_ok = in_ok and g.ai.status().power
			var out_ok := true
			for o in [lo - .6, hi + .6]:
				if absf(o - pw) <= 3.0:
					narrow_seen += 1
				g.power = o
				out_ok = out_ok and not g.ai.status().power
			check(in_ok and out_ok, "%s table %d: the pull is green inside %.2f..%.2f and not 0.6 outside" % [game, n, lo, hi])
			# the frame reaches the bar the way the game sends it (second review F60-6), with the pull inside it
			g.charging = true
			g.power = snappedf((lo + hi) / 2.0, .1)
			g.ai.ticks()
			check(g.hud.coach_power_ok, "%s table %d: a pull in the frame (%.1f) lights the bar green" % [game, n, g.power])
			check(g.hud.coach_band is Array and is_equal_approx(float(g.hud.coach_band[0]), lo) and is_equal_approx(float(g.hud.coach_band[1]), hi), "%s table %d: the power bar holds the frame (%s)" % [game, n, g.hud.coach_band])
			g.charging = false
		check(done == 3, "%s: three pot plans checked (%d)" % [game, done])
		g.queue_free()
		await get_tree().process_frame
	print("tables with no frame (poor leave): %d" % poor_seen)
	# the after-shot words follow the frame too (first review R60-6: a green pull 5 points off was told "You used 45%
	# power; COACH said 40%"); 4 points off for a plan with no frame, as before
	var CA := preload("res://scenes/game/coach_ai.gd")
	# pulls move 0.1 at a time: 29.9 is outside a frame from 30.0, unchecked, never green (second review F60-3)
	var fp := {"power": 31.0, "pw_band": [30.0, 32.0]}
	check(CA.pull_in_band(fp, 30.0) and CA.pull_in_band(fp, 32.0) and not CA.pull_in_band(fp, 29.95) and not CA.pull_in_band(fp, 32.05), "the frame's ends are exact: 30.0 and 32.0 green, 29.95 and 32.05 not")
	var res := {"end": [{"id": 0, "x": 50.0, "y": 50.0, "active": true}, {"id": 3, "x": 0.0, "y": 0.0, "active": false}], "events": [{"type": "contact", "ball": 0, "balls": [0, 3], "t": .1}]}
	var bp := {"kind": "pot", "id": 3, "pot": 3, "power": 40.0, "top": 0.0, "side": 0.0, "pw_band": [36.0, 45.5]}
	var said_in: String = CA.review_line({"plan": bp, "power": 45.0, "top": 0.0, "side": 0.0}, res, {})
	var said_out: String = CA.review_line({"plan": bp, "power": 46.5, "top": 0.0, "side": 0.0}, res, {})
	var np := bp.duplicate(); np.erase("pw_band")
	var said_np: String = CA.review_line({"plan": np, "power": 45.0, "top": 0.0, "side": 0.0}, res, {})
	check(said_in.find("power; COACH said") < 0 and said_out.find("power; COACH said") >= 0 and said_np.find("power; COACH said") >= 0, "after the shot: a pull inside the frame is not called wrong, one outside is, no frame keeps 4 points (%s | %s | %s)" % [said_in, said_out, said_np])
	check(narrow_seen > 0, "some frame edge sits inside the old +-3, where +-3 would have gone green (%d)" % narrow_seen)
	print("COACH_PULL_BAND OK" if fails == 0 else "COACH_PULL_BAND FAIL %d" % fails)
	get_tree().quit(1 if fails else 0)

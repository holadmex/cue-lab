extends Node
## COACH's pull frame (owner 2026-12-24: "the pull and release should have a frame or benchmark like the spin, so even
## if a player pull below or a little above the coach pull %, the cue ball will still be in a perfect postion").
## On random 8-ball and snooker tables (seeded) COACH's pot plans carry pw_band [lo, hi]:
##  - every pull it turns green (every 0.1 step, both ends), played as the real stroke, pots the ball and
##    leaves the next ball nearly as easy as COACH's own pace (core/coach.gd _band_leave, _band_need); its ends
##    hold with the spin a quarter off (still a green SPIN) wherever COACH's own pace does; the step past an end does not hold
##  - no frame only where COACH's own pace leaves nothing good on (then the plain +-3)
##  - the pull goes green inside the frame and not 0.6 outside it (the old fixed +-3 went green on paces that
##    threw the white out of position: 267 of 324 8-ball pots in the probe)
##  - the power bar holds the frame, sent by COACH's own refresh (ticks)
##  - COACH's pace sits in the middle of its frame where that gives room both sides, its next shot planned again from
##    there (owner 2026-12-24, shown now and proposed: "proposed is fine")
##   godot --headless --path cue-lab-godot res://tests/coach_pull_band.tscn
var fails := 0
var g: Node3D
## COACH, keeping the plan as it was before its pace moved (first review R61-5: the test could not see it)
class SpyCoach:
	extends Coach
	var before = null
	func _centre_pace(b: Dictionary) -> Dictionary:
		before = b.duplicate(true)
		return await super(b)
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
	var sel_steps := 0
	var poor_seen := 0
	var replanned := 0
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
		var cen_game := 0
		while (done < 3 or cen_game == 0) and n < 80:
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
			var co := SpyCoach.new()
			var p: Dictionary = await co.plan({"game": game, "cue": cue, "objects": objs, "free_table": false}, m, true)
			if p.get("kind") != "pot" or p.get("pot") == null or not p.has("aim"): continue
			var centred: bool = int(co.prof.get("pace_centred", 0)) > 0
			if done >= 3 and not centred:
				continue   # past the three checked tables: only looking for one where COACH moved its pace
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
			# every pull the game can make (0.1 apart, game.gd pull_power) that the frame turns green, as the real stroke,
			# both ends included (fix brief 24 Dec §5: the old list sampled quarter and half points only)
			var bad := []
			var pts := [pw]
			var gx0: float = ceilf(lo * 10.0 - 1e-2) / 10.0
			while gx0 <= hi + 1e-3:
				pts.append(gx0)
				gx0 = snappedf(gx0 + .1, .1)
			sel_steps += pts.size() - 1
			check(pts.size() > 1, "%s table %d: the frame %.2f..%.2f holds a pull the bar can make" % [game, n, lo, hi])
			if pts.size() == 1:
				continue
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
			# each selectable step: green exactly inside the frame, the first step out on each side not (brief §5)
			var step_bad := []
			for x in pts.slice(1) + [snappedf(pts[1] - .1, .1), snappedf(pts[pts.size() - 1] + .1, .1)]:
				g.power = x
				var want: bool = x >= lo - 1e-3 and x <= hi + 1e-3
				if bool(g.ai.status().power) != want:
					step_bad.append(x)
			# and the numbers say so: the first step out never reads like the end step in (first review R63-7)
			var HudS = load("res://scenes/game/hud.gd")
			var lo_in: float = pts[1]
			var hi_in: float = pts[pts.size() - 1]
			check(HudS.power_text(snappedf(lo_in - .1, .1), b) != HudS.power_text(lo_in, b) and HudS.power_text(snappedf(hi_in + .1, .1), b) != HudS.power_text(hi_in, b), "%s table %d: the bar's number tells the end step from the step out (%s / %s, %s / %s)" % [game, n, HudS.power_text(snappedf(lo_in - .1, .1), b), HudS.power_text(lo_in, b), HudS.power_text(hi_in, b), HudS.power_text(snappedf(hi_in + .1, .1), b)])
			check(step_bad.is_empty() and not (snappedf(pts[1] - .1, .1) >= lo - 1e-3), "%s table %d: every 0.1 pull %.1f..%.1f is green, the steps either side are not (%s)" % [game, n, pts[1], pts[pts.size() - 1], step_bad])
			# the frame reaches the bar the way the game sends it (second review F60-6), with the pull inside it
			g.charging = true
			g.power = snappedf((lo + hi) / 2.0, .1)
			g.ai.ticks()
			check(g.hud.coach_power_ok, "%s table %d: a pull in the frame (%.1f) lights the bar green" % [game, n, g.power])
			check(g.hud.coach_band is Array and is_equal_approx(float(g.hud.coach_band[0]), lo) and is_equal_approx(float(g.hud.coach_band[1]), hi), "%s table %d: the power bar holds the frame (%s)" % [game, n, g.hud.coach_band])
			g.charging = false
			# COACH's pace moved to the middle of its frame (owner: "proposed is fine"): room both sides, and the next
			# shot planned again from there pots, played as the real stroke from where the white really stops
			if centred:
				cen_game += 1
				var old: Dictionary = co.before
				var ob: Array = await co._pace_band(old)
				var opw := float(old.power)
				var room_old := minf(opw - float(ob[0]), float(ob[1]) - opw) if ob.size() == 2 else 0.0
				check(ob.size() == 2 and minf(pw - lo, hi - pw) >= room_old + co.PACE_CENTRE_GAIN - 1e-6 and hi - lo >= float(ob[1]) - float(ob[0]) - 1e-6,
					"%s table %d: COACH's pace moved %.1f -> %.1f: frame %s -> %.1f..%.1f, more room on the tight side and no narrower (R61-1)" % [game, n, opw, pw, ob, lo, hi])
				await co._err_scratch(old)
				var pm := p.duplicate()
				await co._err_scratch(pm)
				check(int(pm.get("err_scratch", 0)) <= int(old.get("err_scratch", 0)), "%s table %d: a small miss-hit loses the white no more often at the new pace (%s -> %s, R61-2)" % [game, n, old.get("err_scratch", 0), pm.get("err_scratch", 0)])
				if old.get("next_checked", false):
					replanned += 1
					check(p.get("next_checked", false) and p.get("next_stroke") is Dictionary, "%s table %d: the moved plan still has a checked next shot" % [game, n])
				if p.get("next_checked", false) and p.get("next_stroke") is Dictionary:
					var r1 := _real(p, pw)
					var ns: Dictionary = p.next_stroke
					var objs2 := []
					for bb in r1.end:
						if int(bb.id) != 0 and Coach._on(bb):
							objs2.append(bb)
					if game == "snooker":
						var v1: Dictionary = Rules.resolve_shot(m, objs, r1)
						if v1.get("respot", []).size():
							Rules.respot_colours(objs2, v1.respot, r1.end[0])
					var r2: Dictionary = Phys.simulate({"game": game, "cue": r1.end[0], "objects": objs2, "angle": float(ns.angle), "power": float(ns.power), "top": float(ns.top), "side": float(ns.get("side", 0.0)), "record": false})
					var nb = Coach._find(r2.end, int(p.next.id))
					check(nb != null and not Coach._on(nb) and Coach._on(r2.end[0]), "%s table %d: from the middle's leave COACH's next shot on the %s pots" % [game, n, p.next.id])
		check(cen_game > 0, "%s: COACH moved its pace into the frame on some table (%d)" % [game, cen_game])
		check(done >= 3, "%s: three or more pot plans checked (%d)" % [game, done])
		g.queue_free()
		await get_tree().process_frame
	# the reviews' tables: moving there would have narrowed the frame (8-ball, one ball and the 8: 10 points of green
	# to 1: R61-1), lost the white on a small miss-hit (9-ball: R61-2), or left COACH's own line gold at the new pace
	# (9-ball, the 2: F61-1); snooker is a plain check. COACH keeps its pace, or moves only into a frame no narrower,
	# no more miss-hits that lose the white, and its line a hair either side still pots
	var review_tables := [
		["eight", {"cue": {"active": true, "id": 0, "x": 186.213302612305, "y": 32.1195106506348}, "objects": [{"active": true, "id": 1, "x": 209.720748901367, "y": 71.9707870483398}, {"active": true, "id": 8, "x": 36.3293266296387, "y": 94.8238143920898}]}],
		["nine", {"cue": {"active": true, "id": 0, "x": 56.632495880127, "y": 60.115795135498}, "objects": [{"active": true, "id": 1, "x": 81.1824493408203, "y": 97.070198059082}, {"active": true, "id": 2, "x": 186.019897460938, "y": 84.4148864746094}, {"active": true, "id": 3, "x": 119.923950195312, "y": 53.1516609191895}, {"active": true, "id": 4, "x": 131.829299926758, "y": 81.3909454345703}, {"active": true, "id": 9, "x": 195.184646606445, "y": 49.3905754089355}]}],
		["nine", {"cue": {"active": true, "id": 0, "x": 155.024139, "y": 42.422691}, "objects": [{"active": true, "id": 2, "x": 18.165279, "y": 72.034683}, {"active": true, "id": 4, "x": 220.319619, "y": 87.209747}, {"active": true, "id": 5, "x": 179.265762, "y": 60.669106}, {"active": true, "id": 7, "x": 24.861345, "y": 37.919907}, {"active": true, "id": 9, "x": 119.541641, "y": 67.874962}]}],
		["snooker", {"cue": {"active": true, "id": 0, "x": 14.719352722168, "y": 99.1027145385742}, "objects": [{"active": true, "id": 1, "x": 140.774810791016, "y": 149.586151123047}, {"active": true, "id": 2, "x": 114.863731384277, "y": 76.4311904907227}, {"active": true, "id": 3, "x": 254.205307006836, "y": 42.0166702270508}, {"active": true, "id": 4, "x": 315.394744873047, "y": 93.003547668457}, {"active": true, "id": 16, "x": 100.338325500488, "y": 128.334426879883}, {"active": true, "id": 17, "x": 226.567687988281, "y": 10.9353637695312}, {"active": true, "id": 18, "x": 259.34375, "y": 29.428897857666}, {"active": true, "id": 19, "x": 346.508850097656, "y": 138.010528564453}, {"active": true, "id": 20, "x": 181.840881347656, "y": 125.675170898438}, {"active": true, "id": 21, "x": 272.620361328125, "y": 131.787078857422}]}]]
	for rt in review_tables:
		var rg: String = rt[0]
		Phys.set_table_profile(rg)
		var rm: Dictionary = Rules.create_match("hard", rg, "cpu")
		rm.breaking = false; rm.ballInHand = false; rm.placement = null; rm.turn = "human"
		if rg == "snooker": rm.phase = "red"
		elif rg == "eight": rm.groups = {"human": "solids", "cpu": "stripes"}
		var sc := SpyCoach.new()
		var rp: Dictionary = await sc.plan({"game": rg, "cue": rt[1].cue, "objects": rt[1].objects, "free_table": false}, rm, true)
		if rp.get("kind") != "pot" or sc.before == null:
			check(false, "%s review table: a pot plan (%s)" % [rg, rp.get("kind")])
			continue
		var ok_rt := true
		var why := "kept its pace %.1f" % float(rp.power)
		if int(sc.prof.get("pace_centred", 0)) > 0:
			var ob2: Array = await sc._pace_band(sc.before)
			var nb2: Array = rp.pw_band
			await sc._err_scratch(sc.before)
			var pm2 := rp.duplicate()
			await sc._err_scratch(pm2)
			var am: float = preload("res://scenes/game/coach_ai.gd").aim_margin(rp)
			var shm := {"power": float(rp.power), "top": float(rp.top), "side": float(rp.side)}
			var line_ok: bool = await sc._pots_at(sc.before, shm, float(rp.aim) - am) and await sc._pots_at(sc.before, shm, float(rp.aim) + am)
			ok_rt = ob2.size() == 2 and float(nb2[1]) - float(nb2[0]) >= float(ob2[1]) - float(ob2[0]) - 1e-6 and int(pm2.get("err_scratch", 0)) <= int(sc.before.get("err_scratch", 0)) and line_ok
			why = "moved %.1f -> %.1f, frame %s -> %s, miss-hits %s -> %s, line either side pots %s" % [float(sc.before.power), float(rp.power), ob2, nb2, sc.before.get("err_scratch", 0), pm2.get("err_scratch", 0), line_ok]
		check(ok_rt, "%s review table: COACH's pace moves only into a frame no narrower, no more miss-hit in-offs, its line still green (%s)" % [rg, why])
	print("tables with no frame (poor leave): %d" % poor_seen)
	check(replanned > 0, "a moved plan with a checked next shot had it planned again from the new leave (%d)" % replanned)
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
	check(sel_steps > 0, "every selectable pull in the frames was played (%d)" % sel_steps)
	check(narrow_seen > 0, "some frame edge sits inside the old +-3, where +-3 would have gone green (%d)" % narrow_seen)
	print("COACH_PULL_BAND OK" if fails == 0 else "COACH_PULL_BAND FAIL %d" % fails)
	get_tree().quit(1 if fails else 0)

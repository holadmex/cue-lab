extends RefCounted
class_name Coach
## COACH: suggests a human, repeatable shot for the player's turn, using the real physics and rules.
## Line-for-line port of cue-lab-coach dist/coach.mjs (coachPlan, findKick), including the 10 Dec 2026 review fixes.
## Realism rules (user, 9 Dec 2026): no cuts over 60°, moderate power, modest spin, simple position play,
## and every suggestion is re-tested with small aim, power and spin mistakes before it is shown.
## Runs on the main thread in time slices like Planner (slice_ms of work, then a frame), so the clock and aiming
## never wait for it. Call with await: var plan = await Coach.new().plan(state, match).
## state = {game, cue, objects, lesson?, ask?}; match may be null (free practice).

const MAX_CUT := 60.0
const RAD := PI / 180  # JS divides by (PI/180); multiplying by 180/PI differs in the last bit
const VALUE := {16: 2, 17: 3, 18: 4, 19: 5, 20: 6, 21: 7}

var sim: RefCounted = ClassDB.instantiate("CueSim") if ClassDB.class_exists("CueSim") else null
var slice_ms := 0          # 0: never yield (tests)
var on_progress := Callable()
var sims := 0
var stop := false         # set true to end a plan that is no longer wanted: every test then fails at once
var debug_log = null       # tests: an Array to record every simulation (angle, power, top, side, until, white x)
var _slice := 0

# The plan being made (coach.mjs keeps these in the coachPlan closure).
var S: Dictionary
var M = null
var snooker := false
var me := "human"
var live: Array = []
var legal: Array = []
var group: Array = []
var tied0 := 0
var lesson = null
var ONLY = null
var ask = null
var R := 3.1
var W := 224.0
var H := 112.0

# ---------- helpers ----------
static func _pt(i: int) -> Dictionary:
	var p := Guide._pocket(i)
	return {"x": p[0], "y": p[1]}

## Double precision (Vector2 is 32-bit floats in Godot, which put COACH 1e-8 off the JS).
static func _hyp(x: float, y: float) -> float:
	return sqrt(x * x + y * y)

static func _dist(a: Dictionary, b: Dictionary) -> float:
	return sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y))

static func _on(b: Dictionary) -> bool:
	return b.get("active", true) != false

static func _find(balls: Array, id: int):
	for b in balls:
		if int(b.id) == id:
			return b
	return null

static func _find_live(balls: Array, id: int):
	for b in balls:
		if int(b.id) == id and _on(b):
			return b
	return null

static func _first_cue(events: Array):
	for e in events:
		if e.type == "contact" and 0 in e.balls:
			return e
	return null

static func _other(e: Dictionary) -> int:
	return int(e.balls[1]) if int(e.balls[0]) == 0 else int(e.balls[0])

static func _objects_of(end: Array) -> Array:
	return end.filter(func(b): return int(b.id) != 0)

## Stable sort, largest key first (JS (a,b)=>b.k-a.k).
static func _sort_desc(a: Array, key: String) -> Array:
	var idx := []
	for i in a.size():
		var k = a[i].get(key)
		idx.append([float(k) if k != null else 0.0, i])
	idx.sort_custom(func(p, q): return p[0] > q[0] or (p[0] == q[0] and p[1] < q[1]))
	var out := []
	for p in idx:
		out.append(a[p[1]])
	return out

static func _sort_asc(a: Array, key: Callable) -> Array:
	var idx := []
	for i in a.size():
		idx.append([key.call(a[i]), i])
	idx.sort_custom(func(p, q): return p[0] < q[0] or (p[0] == q[0] and p[1] < q[1]))
	var out := []
	for p in idx:
		out.append(a[p[1]])
	return out

static func _has_same(arr: Array, x) -> bool:
	for y in arr:
		if is_same(y, x):
			return true
	return false

func _cut_limit(d2: float) -> float:
	# Clear table allows sharper cuts so hard user setups still find an attacking pot.
	if S.get("free_table", false):
		return 78.0 if d2 < 12 * R else 72.0
	# A ball near the pocket can be cut finer and still drop, so club players take those on.
	return 72.0 if d2 < 10 * R else (66.0 if d2 < 25 * R else MAX_CUT)

func _clear(a: Dictionary, b: Dictionary, balls: Array, skip: Array) -> bool:
	var dx: float = b.x - a.x
	var dy: float = b.y - a.y
	var l := dx * dx + dy * dy
	if l == 0:
		l = 1
	for o in balls:
		if not _on(o) or int(o.id) in skip:
			continue
		var t: float = ((o.x - a.x) * dx + (o.y - a.y) * dy) / l
		if t <= 0 or t >= 1:
			continue
		if _hyp(a.x + t * dx - o.x, a.y + t * dy - o.y) <= 2 * R - .2:
			return false
	return true

func _geom(cue: Dictionary, b: Dictionary, p: int, balls: Array):
	var pk := _pt(p)
	var L := _hyp(pk.x - b.x, pk.y - b.y)
	var ux: float = (pk.x - b.x) / L
	var uy: float = (pk.y - b.y) / L
	if (p == 1 or p == 4) and absf(uy) < .55:
		return null # middle pockets only accept balls coming in fairly straight
	var g := {"x": b.x - ux * 2 * R, "y": b.y - uy * 2 * R}
	var vx: float = g.x - cue.x
	var vy: float = g.y - cue.y
	var Lv := _hyp(vx, vy)
	if Lv < .5:
		return null
	var cut := (acos(clampf((vx * ux + vy * uy) / Lv, -1, 1)) / RAD)
	var open: bool = g.x >= R and g.x <= W - R and g.y >= R and g.y <= H - R
	if open:
		for o in balls:
			if _on(o) and int(o.id) != 0 and int(o.id) != int(b.id) and _dist(o, g) < 2 * R - .2:
				open = false
				break
	open = open and _clear(cue, g, balls, [0, int(b.id)]) and _clear(b, pk, balls, [0, int(b.id)])
	return {"aim": (atan2(vy, vx) / RAD), "cut": cut, "open": open, "d1": Lv, "d2": L}

# Bank: the object ball goes off one cushion into the pocket (mirror the pocket across the cushion line).
func _bank_geom(cue: Dictionary, b: Dictionary, p: int, balls: Array) -> Array:
	var out := []
	var pk := _pt(p)
	var on := {"top": [0, 1, 2], "bottom": [3, 4, 5], "left": [0, 3], "right": [2, 5]}
	for name in ["top", "bottom", "left", "right"]:
		if p in on[name]:
			continue
		var P := pk.duplicate()
		match name:
			"top": P.y = 2 * R - pk.y
			"bottom": P.y = 2 * (H - R) - pk.y
			"left": P.x = 2 * R - pk.x
			"right": P.x = 2 * (W - R) - pk.x
		var dx: float = P.x - b.x
		var dy: float = P.y - b.y
		var L := _hyp(dx, dy)
		var ux := dx / L
		var uy := dy / L
		var t: float
		match name:
			"top": t = (R - b.y) / uy if uy != 0 else INF
			"bottom": t = (H - R - b.y) / uy if uy != 0 else INF
			"left": t = (R - b.x) / ux if ux != 0 else INF
			_: t = (W - R - b.x) / ux if ux != 0 else INF
		if not (t > 0) or not is_finite(t):
			continue
		var hit := {"x": b.x + ux * t, "y": b.y + uy * t}
		if hit.x < R - .01 or hit.x > W - R + .01 or hit.y < R - .01 or hit.y > H - R + .01:
			continue
		var near := false
		for i in 6:
			if _dist(_pt(i), hit) < 6 * R:
				near = true
		if near:
			continue
		var ex: float = pk.x - hit.x
		var ey: float = pk.y - hit.y
		var El := _hyp(ex, ey)
		if (p == 1 or p == 4) and absf(ey / El) < .55:
			continue
		var g := {"x": b.x - ux * 2 * R, "y": b.y - uy * 2 * R}
		var vx: float = g.x - cue.x
		var vy: float = g.y - cue.y
		var Lv := _hyp(vx, vy)
		if Lv < .5:
			continue
		var cut := (acos(clampf((vx * ux + vy * uy) / Lv, -1, 1)) / RAD)
		if cut > 45:
			continue
		if not _clear(cue, g, balls, [0, int(b.id)]) or not _clear(b, hit, balls, [0, int(b.id)]) or not _clear(hit, pk, balls, [0, int(b.id)]):
			continue
		out.append({"aim": (atan2(vy, vx) / RAD), "cut": cut, "d1": Lv, "d2": t + El, "rail": hit})
	return out

# Combination: the white sends ball A into ball B, and B drops. Kept to short, nearly straight plants.
func _combo_geom(cue: Dictionary, a: Dictionary, b: Dictionary, p: int, balls: Array):
	var pk := _pt(p)
	var L := _hyp(pk.x - b.x, pk.y - b.y)
	var ux: float = (pk.x - b.x) / L
	var uy: float = (pk.y - b.y) / L
	if (p == 1 or p == 4) and absf(uy) < .55:
		return null
	var gb := {"x": b.x - ux * 2 * R, "y": b.y - uy * 2 * R}
	var wx: float = gb.x - a.x
	var wy: float = gb.y - a.y
	var Lw := _hyp(wx, wy)
	if Lw < .3 or Lw > 14 * R:
		return null
	var c2 := (acos(clampf((wx * ux + wy * uy) / Lw, -1, 1)) / RAD)
	if c2 > 30:
		return null
	var vx2 := wx / Lw
	var vy2 := wy / Lw
	var ga := {"x": a.x - vx2 * 2 * R, "y": a.y - vy2 * 2 * R}
	var vx: float = ga.x - cue.x
	var vy: float = ga.y - cue.y
	var Lv := _hyp(vx, vy)
	if Lv < .5:
		return null
	var c1 := (acos(clampf((vx * vx2 + vy * vy2) / Lv, -1, 1)) / RAD)
	if c1 > 40:
		return null
	if not _clear(cue, ga, balls, [0, int(a.id)]) or not _clear(a, gb, balls, [0, int(a.id), int(b.id)]) or not _clear(b, pk, balls, [0, int(a.id), int(b.id)]):
		return null
	return {"aim": (atan2(vy, vx) / RAD), "cut": c1, "c2": c2, "d1": Lv, "d2": Lw + L}

# A white on (or almost on) a cushion is hard to cue: you can only strike its top half, so the pot is less sure.
func _rail_factor(cue: Dictionary) -> float:
	var g: float = minf(minf(cue.x - R, W - R - cue.x), minf(cue.y - R, H - R - cue.y))
	return .78 if g < .3 * R else (.88 if g < R else (.95 if g < 2 * R else 1.0))

# How easy the next shot is from a cue position (0..1), and which ball/pocket.
# A lesson may ask for the next ball in particular pockets only (e.g. the middle pocket).
func _ease(cue: Dictionary, ids: Array, balls: Array, snk: bool, only = null) -> Dictionary:
	var best := 0.0
	var info = null
	var rf := _rail_factor(cue)
	var near := minf(W, 224) * .75
	for id in ids:
		var b = _find_live(balls, int(id))
		if b == null:
			continue
		for p in 6:
			if only != null and int(id) == int(only.id) and not (p in only.pockets):
				continue
			var g = _geom(cue, b, p, balls)
			if g == null or not g.open or g.cut > MAX_CUT:
				continue
			var e: float = rf * (1 - g.cut / 70.0) * (1 - .5 * minf(1, maxf(0, g.d1 - 8 * R) / near)) * (1 - .15 * minf(1, g.d2 / W)) * (.5 if g.d1 < 2.6 * R else 1.0)
			if snk and VALUE.has(int(id)):
				e *= .55 + .45 * VALUE[int(id)] / 7.0
			if e > best:
				best = e
				info = {"id": int(id), "pocket": p}
	return {"e": best, "info": info}

# A ball is 'tied up' when no pocket has a clear path from it (another ball on the line or sitting on its contact spot).
# Pros pot a ball and let the white split such a cluster: counted so the plan prefers position that also frees balls.
func _tied_up(balls: Array, ids: Array) -> int:
	var n := 0
	for id in ids:
		var b = _find_live(balls, int(id))
		if b == null:
			continue
		var free := false
		for p in 6:
			if free:
				break
			var pk := _pt(p)
			var L := _hyp(pk.x - b.x, pk.y - b.y)
			var ux: float = (pk.x - b.x) / L
			var uy: float = (pk.y - b.y) / L
			if (p == 1 or p == 4) and absf(uy) < .55:
				continue
			var g := {"x": b.x - ux * 2 * R, "y": b.y - uy * 2 * R}
			var sits := false
			for o in balls:
				if _on(o) and int(o.id) != 0 and int(o.id) != int(id) and _dist(o, g) < 2 * R - .2:
					sits = true
					break
			if sits:
				continue
			if _clear(b, pk, balls, [0, int(id)]):
				free = true
		if not free:
			n += 1
	return n

# ---------- simulation ----------
func _yield() -> void:
	if slice_ms > 0 and Time.get_ticks_msec() - _slice >= slice_ms:
		await Engine.get_main_loop().process_frame
		_slice = Time.get_ticks_msec()

## Full simulations repeat within one plan (a candidate is simulated while developing it, again when its leave is
## verified, when the pot plan is picked and in the over-pull check): one table per plan, keyed by the stroke.
## Callers change the returned balls (respotting), so each hit gets its own copy.
var _full_cache := {}
var prof := {}
var pick_log := []   # diagnostics: the pot plans compared at the final pick [id, pocket, rate, leave, quality]
var use_cache := true   # tests: false to compare against uncached planning
## Follow-up checks are the costliest part of a plan (snooker: ~60 % of 1,000-1,800 simulations, 10-18 s on a
## desktop). They get a fixed budget of simulations per plan (not milliseconds, so every phone plans the same);
## past it a leave is judged by the geometric ease the Coach used before the checks existed.
var leave_seeds := 6
var leave_budget := 150
var _leave_sims := 0
var _leave_cache := {}

func _sim(c: Dictionary, until = null) -> Dictionary:
	if stop:
		return {"events": [], "end": [{"id": 0, "x": S.cue.x, "y": S.cue.y, "active": false}]}
	var ck := ""
	if until == null:
		ck = "%.6f|%.4f|%.4f|%.4f" % [float(c.get("angle", 0.0)), float(c.get("power", 40.0)), float(c.get("top", 0.0)), float(c.get("side", 0.0))]
		if use_cache and _full_cache.has(ck):
			return _full_cache[ck].duplicate(true)
	sims += 1
	var o := {"game": S.get("game", "eight"), "cue": S.cue, "objects": S.objects, "angle": c.get("angle", 0.0), "power": c.get("power", 40.0), "top": c.get("top", 0.0), "side": c.get("side", 0.0), "record": false}
	if until != null:
		o.until = until
	var r: Dictionary = sim.simulate(o) if sim else Phys.simulate(o)
	if debug_log != null:
		debug_log.append([o.angle, o.power, o.top, o.side, until != null, r.end[0].x])
	if ck != "":
		_full_cache[ck] = r.duplicate(true)
	await _yield()
	return r

func _full(c: Dictionary) -> Dictionary:
	return await _sim(c)

# Quick pot test for a candidate t = {hit (ball the white strikes), pot (ball that drops), pocket, mode}.
# Stops when the potted ball drops, or when it hits a cushion away from the pockets (a bank may use one).
func _quick(c: Dictionary, t: Dictionary) -> bool:
	prof["quick"] = prof.get("quick", 0) + 1
	var r := await _sim(c, {"kind": "coachPot", "pot": int(t.pot), "bank": t.mode == "bank"})
	var e = null
	for x in r.events:
		if x.type == "scratch" or (x.type == "pot" and int(x.ball) == 0):
			return false
		if e == null and x.type == "pot" and int(x.ball) == int(t.pot):
			e = x
	if e == null or (e.get("pocket") != null and int(e.pocket) != int(t.pocket)):
		return false
	var f = _first_cue(r.events)
	return f != null and int(t.hit) in f.balls.map(func(v): return int(v))

func _judge(r: Dictionary, t: Dictionary):
	var tb = _find(r.end, int(t.pot))
	var c: Dictionary = r.end[0]
	if tb == null or _on(tb) or not _on(c):
		return null
	if tb.get("pocket") != null and int(tb.pocket) != int(t.pocket):
		return null
	var first = _first_cue(r.events)
	if first == null or not (int(t.hit) in first.balls.map(func(v): return int(v))):
		return null
	if M == null:
		return {"next": _objects_of(r.end).filter(func(b): return _on(b)).map(func(b): return int(b.id)), "win": false}
	var out: Dictionary = Rules.resolve_shot(M, S.objects, r)
	if out.get("foul"):
		return null
	if snooker and out.get("respot") and out.respot.size():
		Rules.respot_colours(r.end.filter(func(b): return int(b.id) != 0), out.respot, r.end[0])
	if out.get("winner"):
		return {"next": [], "win": true} if out.winner == me else null
	if out.turn != me:
		return null
	return {"next": Rules.legal_targets(out, _objects_of(r.end)), "win": false}

func _ball_at(id: int):
	return _find(live, id)

func _window_of(c: Dictionary, K: int, step: float, power: float):
	var ok := []
	for k in range(-K, K + 1):
		var a: float = c.aim + k * step
		if await _quick({"angle": a, "power": power, "top": 0.0, "side": 0.0}, c):
			ok.append(a)
	if ok.is_empty():
		return null
	return c.merged({"aim": (ok[0] + ok[-1]) / 2, "width": ok[-1] - ok[0] + step}, true)

func _next_ids(j: Dictionary) -> Array:
	return [lesson.second] if lesson != null and lesson.get("second") != null and lesson.second in j.next else j.next

func _nn_opp_ids(end_objs: Array, my_ids: Array) -> Array:
	if M != null:
		var other_turn := "cpu" if me == "human" else "human"
		var om: Dictionary = M.duplicate(true)
		om.turn = other_turn
		return Rules.legal_targets(om, end_objs).map(func(v): return int(v))
	return end_objs.filter(func(b): return _on(b) and not (int(b.id) in my_ids)).map(func(b): return int(b.id))

func _nn_eval(cf: Dictionary, end_objs: Array, my_ids: Array, opp_ids: Array = []) -> Dictionary:
	if sim == null or not sim.has_method("eval_position"):
		return {}
	var gname: String = S.get("game", M.game if M != null else "eight")
	if gname == "":
		gname = "eight"
	var opp_list := opp_ids if opp_ids.size() else _nn_opp_ids(end_objs, my_ids)
	var money_id := 8 if gname in ["eight", "uk"] else (9 if gname == "nine" else -1)
	return sim.eval_position({"game": gname, "cue": cf, "objects": end_objs, "legal": my_ids, "opp": opp_list, "money": money_id})

static func _nn_tip_for(nn: Dictionary, is_safety: bool, split := 0.0) -> String:
	if nn.is_empty():
		return "Opens cluster" if split > 0.02 else ""
	if is_safety:
		if nn.get("snooker_hook", false):
			return "Hides white"
		if nn.get("baulk_safe", false):
			return "Safe to baulk"
		if float(nn.get("safety", 0.0)) >= 0.72:
			return "Tough reply"
		return ""
	if split > 0.02:
		return "Opens cluster"
	if nn.get("scoring_zone", false):
		return "Good break zone"
	if nn.get("key_ball_ready", false):
		return "Keeps key ball open"
	if nn.get("natural_angle", false):
		return "Good angle"
	if nn.get("open_backup", false):
		return "Backup pot ready"
	return ""

# Verify the next shot with the same physics and referee as play. Geometry alone can
# overrate a leave behind a blocker or miss a bank available to the opponent.
func _verified_leave(c: Dictionary, balls: Array, m: Dictionary) -> Dictionary:
	# the same leave is verified again when the pot plan is picked: answer it once per plan
	var lk := "%s|%.3f,%.3f|" % [str(m.get("turn")), float(c.x), float(c.y)]
	for b in balls:
		if _on(b):
			lk += "%d:%.3f,%.3f;" % [int(b.id), float(b.x), float(b.y)]
	if use_cache and _leave_cache.has(lk):
		return _leave_cache[lk].duplicate(true)
	var best: Dictionary
	if _leave_sims >= leave_budget:
		var ids: Array = Rules.legal_targets(m, balls)
		var g: Dictionary = _ease(c, ids, balls, snooker) if ids.size() else {"e": 0.0, "info": null}
		best = {"e": (.55 + .45 * float(g.e)) if ids.size() and float(g.e) > 0.0 else 0.0, "info": g.get("info"), "estimated": true}   # no open pot = hooked, as verified
	else:
		best = await _verified_leave_run(c, balls, m)
	# Hooked (no straight line to any ball on): a lucky cushion pot from there is no position, so it stays below the
	# .3 that makes _pot_plan look at other paces (hooked-leave replays 2026-12-15).
	var on_ids: Array = Rules.legal_targets(m, balls)
	if on_ids.size() and Rules.snookered(c, balls, on_ids):
		best.e = minf(float(best.e), .25)
		best.hooked = true
	if not stop:
		_leave_cache[lk] = best.duplicate(true)
	return best

func _verified_leave_run(c: Dictionary, balls: Array, m: Dictionary) -> Dictionary:
	var state := {"game": S.game, "cue": c, "objects": balls}
	var ids: Array = Rules.legal_targets(m, balls)
	var seeds := Planner.shot_seeds(state, ids, true).slice(0, leave_seeds)
	var best := {"e": 0.0, "info": null}
	for seed in seeds:
		for shape in [[28.0, 0.0], [43.0, -.35], [58.0, .3]]:
			if stop:
				return best
			var opts := state.merged({"angle": seed.angle, "power": shape[0], "top": shape[1], "side": 0.0, "record": false}, true)
			var result: Dictionary = sim.simulate(opts) if sim != null else Phys.simulate(opts)
			sims += 1
			prof["leave"] = prof.get("leave", 0) + 1
			_leave_sims += 1
			var verdict: Dictionary = Rules.resolve_shot(m, balls, result)
			if verdict.get("foul") or (verdict.get("winner") != null and verdict.winner != m.turn):
				continue
			var made: bool = result.events.any(func(ev): return ev.type == "pot" and int(ev.ball) == int(seed.ball))
			if not made or (verdict.get("winner") == null and verdict.turn != m.turn):
				continue
			var remaining := _objects_of(result.end)
			if snooker and verdict.get("respot", []).size() > 0:
				Rules.respot_colours(remaining, verdict.respot, result.end[0])
			var next: Array = Rules.legal_targets(verdict, remaining) if verdict.get("winner") == null else []
			var continuation := 1.0 if verdict.get("winner") == m.turn else float(_ease(result.end[0], next, remaining, snooker).e)
			var quality := .55 + .45 * continuation
			if quality > best.e:
				best = {"e": quality, "info": {"id": seed.ball, "pocket": seed.pocket}}
		await _yield()
	return best

# Pace and spin a club player would use, judged by how easy the next shot is; then re-tested with small human mistakes.
func _develop(list: Array, shapes: Array) -> Dictionary:
	var tried := []
	for c in list:
		for sh in shapes:
			var power: float = sh[0]
			var top: float = sh[1]
			var side: float = sh[2] if sh.size() > 2 else 0.0
			var aim: float = c.aim
			var r := await _full({"angle": aim, "power": power, "top": top, "side": side})
			var j = _judge(r, c)
			# Side spin squirts the white and throws the ball off the no-spin line (research: squirt 1–3°, throw up to ~5°):
			# look for this spin's own pot window around the plain aim before giving up on the shape.
			if j == null and side != 0:
				var ok := []
				for k in range(-14, 15):
					var a: float = c.aim + k * .12
					if await _quick({"angle": a, "power": power, "top": top, "side": side}, c):
						ok.append(a)
				if ok.size():
					aim = (ok[0] + ok[-1]) / 2
					r = await _full({"angle": aim, "power": power, "top": top, "side": side})
					j = _judge(r, c)
			if j == null:
				continue
			var cf: Dictionary = r.end[0]
			var end_objs := _objects_of(r.end)
			var n_ids := _next_ids(j)
			var nx: Dictionary = {"e": 1.0, "info": null} if j.win else (_ease(cf, n_ids, end_objs, snooker, ONLY) if n_ids.size() else {"e": .8, "info": null})
			var nn: Dictionary = {} if j.win else (_nn_eval(cf, end_objs, n_ids) if n_ids.size() else {})
			var leave_e: float = nx.e if (j.win or nn.is_empty()) else (nx.e * 0.50 + float(nn.get("leave", nx.e)) * 0.50)
			# Easy and natural first (user: "easy when it can be, hard only when there is no easy option"): a centre-ball or
			# small-spin shot at a normal pace beats a screw, heavy side or power shot that leaves only a slightly better ball.
			var human := 1.0
			if lesson == null:
				human -= .07 * maxf(0, absf(top) - .3) + .06 * absf(side) + .12 * minf(1, maxf(0, power - 42) / 24.0)
				# Guard straight-in / money-ball shots against follow-through scratch if the player pulls harder than suggested:
				# prefer draw or stun over a center/follow shot that scratches on a +20% over-pull.
				var straight_risk: bool = float(c.get("cut", 90.0)) < 22.0 or j.win or int(c.pot) == 8 or int(c.pot) == 9
				if straight_risk and top >= -0.25:
					prof["overpull"] = prof.get("overpull", 0) + 1
					var r_over := await _full({"angle": aim, "power": minf(90.0, power * 1.20), "top": top, "side": side})
					if not _on(r_over.end[0]):
						human -= 0.55 if (j.win or int(c.pot) == 8) else 0.35
			elif power > 60:
				human -= .1
			var obj_path = null
			if c.mode == "bank":
				var rl = null
				for e in r.events:
					if e.type == "rail" and int(e.ball) == int(c.pot) and not e.jaw:
						rl = e
						break
				var b = _ball_at(int(c.pot))
				obj_path = [{"x": b.x, "y": b.y}, {"x": rl.get("bx", rl.x), "y": rl.get("by", rl.y)} if rl != null else c.rail, _pt(int(c.pocket))]
			elif c.mode == "combo":
				var A = _ball_at(int(c.hit))
				var B = _ball_at(int(c.pot))
				obj_path = [{"x": A.x, "y": A.y}, {"x": B.x, "y": B.y}, _pt(int(c.pocket))]
			var split := .16 * clampf(tied0 - _tied_up(r.end, group), -2, 2) if lesson == null and ask == null else 0.0
			if split > 0 and not j.win and leave_e < .35:
				split = 0.0 # never split at the cost of the next shot
			var tip := "" if j.win else _nn_tip_for(nn, false, split)
			tried.append(c.merged({"aim": aim, "power": power, "top": top, "side": side, "finish": {"x": cf.x, "y": cf.y}, "next": nx.info, "ease": leave_e, "nn_leave": float(nn.get("leave", leave_e)), "nn_tip": tip, "score": leave_e * human + split, "split": split, "win": j.win, "objPath": obj_path}, true))
		_progress()
	tried = _sort_desc(tried, "score")
	if M != null and lesson == null and ask == null:
		for candidate in tried.slice(0, 6):
			var result := await _full({"angle": candidate.aim, "power": candidate.power, "top": candidate.top, "side": candidate.side})
			var verdict: Dictionary = Rules.resolve_shot(M, S.objects, result)
			if verdict.get("winner") == me:
				continue
			var remaining := _objects_of(result.end)
			if snooker and verdict.get("respot", []).size() > 0:
				Rules.respot_colours(remaining, verdict.respot, result.end[0])
			var follow := await _verified_leave(result.end[0], remaining, verdict)
			candidate.next = follow.info
			candidate.score = candidate.score * .4 + follow.e * .6
			candidate.ease = minf(candidate.ease, follow.e)
		tried = _sort_desc(tried, "score")
	var top := []
	for t in tried:
		var dup := false
		for x in top:
			if x.hit == t.hit and x.pot == t.pot and x.pocket == t.pocket and x.mode == t.mode:
				dup = true
		if dup:
			continue
		top.append(t)
		if top.size() >= 3:
			break
	for t in top:
		await _rate_of(t)
	top = _sort_desc(top, "final")
	return {"tried": tried, "top": top}

func _rate_of(t: Dictionary) -> float:
	if t.get("rate") != null:
		return t.rate
	var n := 1
	var ok := 1
	var w := .6 if t.get("width", 99.0) < 1 else 1.0
	for q in [[.3, 1, 0], [-.3, 1, 0], [.55, 1, 0], [-.55, 1, 0], [0, .88, 0], [0, 1.12, 0], [0, 1, .3], [0, 1, -.3], [.3, 1.1, 0]]:
		n += 1
		if await _quick({"angle": t.aim + q[0] * w, "power": t.power * q[1], "top": t.top + q[2], "side": t.get("side", 0.0)}, t):
			ok += 1
	t.rate = float(ok) / n
	var scratch_pen := 0.0
	if lesson == null and (float(t.get("cut", 90.0)) < 22.0 or t.get("win", false) or int(t.get("pot", -1)) == 8) and float(t.get("top", 0.0)) >= -0.25:
		var r_op := await _full({"angle": t.aim, "power": minf(90.0, float(t.power) * 1.18), "top": float(t.top), "side": float(t.get("side", 0.0))})
		if not _on(r_op.end[0]):
			scratch_pen = 0.28
	t.final = t.rate * .6 + t.get("score", 0.0) * .4 - (0.0 if t.mode == "direct" else .08) - scratch_pen
	return t.rate

func _progress() -> void:
	if on_progress.is_valid():
		on_progress.call(sims)

# ---------- the plan ----------
func plan(state: Dictionary, match_in, polish := true) -> Dictionary:
	_slice = Time.get_ticks_msec()
	sims = 0
	_full_cache = {}
	_leave_cache = {}
	_leave_sims = 0
	prof = {}
	pick_log = []
	S = state
	M = match_in
	var game: String = state.get("game", match_in.game if match_in != null else "eight")
	if game == "":
		game = "eight"
	Phys.set_table_profile(game)
	R = Phys.R
	W = Phys.W
	H = Phys.H
	snooker = game == "snooker"
	me = M.get("turn", "human") if M != null else "human"
	live = state.objects.filter(func(b): return _on(b))
	if M != null and M.get("breaking"):
		return {"kind": "break"}
	if M != null:
		legal = Rules.legal_targets(M, state.objects)
	else:
		legal = live.filter(func(b): return int(b.id) != 8 or live.size() == 1).map(func(b): return int(b.id))
	legal = legal.map(func(v): return int(v))
	if game == "nine":
		group = live.map(func(b): return int(b.id)).filter(func(i): return i != 0)
	elif snooker:
		group = live.map(func(b): return int(b.id)).filter(func(i): return i > 0 and i < 16)
	else:
		group = legal.filter(func(i): return i != 8)
	tied0 = _tied_up(state.objects, group)
	lesson = state.get("lesson")
	ONLY = {"id": lesson.second, "pockets": lesson.pockets} if lesson != null and lesson.get("second") != null and lesson.get("pockets") != null else null
	if lesson != null and lesson.get("target") != null and int(lesson.target) in legal:
		legal = [int(lesson.target)]
	# Ask COACH: the player challenges the plan ("I can pot the 3", "why safety?", "with draw?"). Only the balls and
	# pockets they named are tried, with the pace/spin they named, and a safety is never the answer.
	ask = state.get("ask")
	if ask != null and ask.get("ids") and ask.ids.size():
		var ok: Array = ask.ids.filter(func(i): return int(i) in legal)
		if ok.is_empty():
			return {"kind": "illegal", "asked": true, "ids": ask.ids, "legal": legal.duplicate()}
		legal = ok.map(func(v): return int(v))
	var ask_pockets = ask.get("pockets") if ask != null else null
	var cue: Dictionary = state.cue

	# 1. Straight-in and cut pots by geometry; thin cuts are only reported, never suggested.
	var mine := live.filter(func(b): return int(b.id) in legal)
	var cands := []
	var thin := []
	if lesson == null or lesson.get("kind") != "bank":
		for b in mine:
			for p in 6:
				if lesson != null and lesson.get("pocket") != null and p != int(lesson.pocket):
					continue
				if ask_pockets != null and not (p in ask_pockets):
					continue
				var g = _geom(cue, b, p, live)
				if g == null or not g.open:
					continue
				var c := {"id": int(b.id), "hit": int(b.id), "pot": int(b.id), "pocket": p, "mode": "direct", "cut": g.cut, "aim": g.aim}
				if g.cut > _cut_limit(g.d2):
					if g.cut < 82:
						thin.append(c)
					continue
				c.geo = (1 - g.cut / 70.0) * (1 - minf(.5, (g.d1 + g.d2) / (W * 2.7)))
				cands.append(c)
	cands = _sort_desc(cands, "geo")
	var pots := []
	for c in cands.slice(0, 8 if snooker else 6):
		var w = await _window_of(c, 6 if c.cut > 45 else 4, .2, 40)
		if w != null:
			pots.append(w)
	_progress()
	var SH := [[22, 0], [26, -.5], [30, -1], [30, 1], [34, -.3], [34, -.6], [40, 0], [40, -1], [40, 1], [52, -.6], [52, .6], [62, 0]]
	var D: Dictionary
	if snooker and lesson == null and pots.size() > 2:
		var lean := await _develop(pots, [[30, -1], [34, -.5], [40, 0], [40, 1], [52, -.6]])
		var keep := []
		for t in lean.top:
			var c = null
			for q in pots:
				if q.id == t.id and q.pocket == t.pocket:
					c = q
					break
			if c != null and not _has_same(keep, c):
				keep.append(c)
			if keep.size() >= 2:
				break
		var more := await _develop(keep, [[22, 0], [26, -.5], [30, 1], [40, -1], [46, -1], [52, .6], [62, 0]])
		var seen := {}
		var merged := _sort_desc(lean.top + more.top, "final")
		var top := []
		for t in merged:
			var k := "%s/%s/%s/%s" % [t.id, t.pocket, t.power, t.top]
			if seen.has(k):
				continue
			seen[k] = true
			top.append(t)
		D = {"tried": lean.tried + more.tried, "top": top.slice(0, 3)}
	else:
		var shapes = ask.get("shapes") if ask != null and ask.get("shapes") else (lesson.get("shapes") if lesson != null and lesson.get("shapes") else SH)
		D = await _develop(pots, shapes)

	# 1b. Position like a pro: fine-tune pace, tip and side (english) around the best shapes for the two best pots, and judge
	# each position by where a normal player's white lands (pace ±3%, spin ±0.15), not the exact spot: a forgiving zone wins.
	if polish and lesson == null and not (ask != null and ask.get("shapes")) and D.top.size():
		# Seeds: the two most makeable pots (any of them may give the best position once every pace and tip is tried).
		var seeds := []
		for t in D.top + _sort_desc(D.tried, "score"):
			var dup := false
			for x in seeds:
				if x.id == t.id and x.pocket == t.pocket:
					dup = true
			if dup:
				continue
			if t.get("rate") != null and t.rate < .4:
				continue
			if seeds.size() and snooker and (t.get("final", 0.0) if t.get("final") != null else 0.0) < (seeds[0].get("final", 0.0) if seeds[0].get("final") != null else 0.0) * .9:
				continue
			seeds.append(t)
			if seeds.size() >= 2:
				break
		# Every pace × tip, not a few hand-picked shapes: whichever leaves the next ball easiest is found on any table.
		var PACE := [18, 25, 33, 42, 52, 62] if snooker else [16, 21, 27, 33, 40, 48, 56, 64]
		var TIP := [-1.3, -.8, -.3, .1, .6, 1.1] if snooker else [-1.3, -.8, -.4, 0, .3, .7, 1.1]
		var fresh := []
		for sd0 in seeds:
			var c = null
			for q in pots:
				if q.id == sd0.id and q.pocket == sd0.pocket:
					c = q
					break
			if c == null:
				continue
			var shp := []
			if tied0 > 0:
				for tip in [-.8, .4, 1.1]:
					for english in [-.6, 0.0, .6]: shp.append([70.0, tip, english])
			for pw in PACE:
				for tp in TIP:
					var done := false
					for t in D.tried:
						if t.id == c.id and t.pocket == c.pocket and is_equal_approx(t.power, pw) and is_equal_approx(t.top, tp) and not t.side:
							done = true
							break
					if not done:
						shp.append([pw, tp, 0])
			var G: Array = (await _develop([c], shp)).tried
			fresh.append_array(G)
			# Then refine the three best (coarse to fine): softer/firmer, a little more or less tip, and side only if it really helps.
			var own: Array = G + D.tried.filter(func(t): return t.id == c.id and t.pocket == c.pocket)
			var best3 := _sort_desc(own, "score").slice(0, 3)
			var ref := []
			var key := {}
			for t in best3:
				for v in [[t.power - 5, t.top, 0], [t.power + 5, t.top, 0], [t.power, t.top - .3, 0], [t.power, t.top + .3, 0], [t.power, t.top, -.5], [t.power, t.top, .5]]:
					var pw: float = v[0]
					var tp: float = round(clampf(v[1], -1.4, 1.4) * 10) / 10.0
					var k := "%s|%s|%s" % [pw, tp, v[2]]
					if pw < 14 or pw > 66 or key.has(k):
						continue
					key[k] = true
					ref.append([pw, tp, v[2]])
			fresh.append_array((await _develop([c], ref)).tried)
		for t in fresh:
			if t.side:
				t.score -= .02 # side only when it really helps (it is also marked down as harder above)
		var pool := _sort_desc(D.tried + fresh, "score")
		var picked := []
		for t in pool:
			if picked.filter(func(x): return x.id == t.id and x.pocket == t.pocket).size() >= 3:
				continue
			picked.append(t)
			if picked.size() >= 4:
				break
		for t in picked:
			await _robust(t)
		picked = _sort_desc(picked, "score")
		var top := []
		for t in picked:
			if top.any(func(x): return x.id == t.id and x.pocket == t.pocket):
				continue
			t.rate = null
			await _rate_of(t)
			top.append(t)
		for t in D.top:
			if not top.any(func(x): return x.id == t.id and x.pocket == t.pocket):
				top.append(t)
		top = _sort_desc(top, "final")
		D = {"tried": picked + D.tried.filter(func(t): return not _has_same(picked, t)) + fresh, "top": top.slice(0, 3)}
		_progress()

	var all: Array = D.top.duplicate()
	var tried: Array = D.tried.duplicate()
	# 2. No reliable direct pot: what a professional looks for next — a bank off one cushion, or a combination.
	var lkind = lesson.get("kind") if lesson != null else null
	var lpocket = lesson.get("pocket") if lesson != null else null
	if lkind == "bank" or (lesson == null and not (ask != null and ask.get("direct")) and (all.is_empty() or all[0].rate < .5)) or (lesson != null and all.is_empty()):
		var banks := []
		var combos := []
		for b in mine:
			for p in 6:
				if (lpocket == null or int(lpocket) == p) and (ask_pockets == null or p in ask_pockets):
					for g in _bank_geom(cue, b, p, live):
						banks.append({"id": int(b.id), "hit": int(b.id), "pot": int(b.id), "pocket": p, "mode": "bank", "cut": g.cut, "aim": g.aim, "rail": g.rail, "geo": (1 - g.cut / 60.0) * (1 - minf(.6, (g.d1 + g.d2) / (W * 3)))})
		if lkind != "bank":
			for a in mine:
				for b in live:
					if int(b.id) == int(a.id) or int(b.id) == 0:
						continue
					for p in 6:
						if ask_pockets != null and not (p in ask_pockets):
							continue
						var g = _combo_geom(cue, a, b, p, live)
						if g != null:
							combos.append({"id": int(a.id), "hit": int(a.id), "pot": int(b.id), "pocket": p, "mode": "combo", "cut": g.cut, "aim": g.aim, "geo": (1 - g.cut / 50.0) * (1 - g.c2 / 40.0) * (1 - minf(.6, (g.d1 + g.d2) / (W * 3)))})
		banks = _sort_desc(banks, "geo")
		combos = _sort_desc(combos, "geo")
		var bw := []
		for c in banks.slice(0, 4):
			var w = await _window_of(c, 8, .4, 45)
			if w != null:
				bw.append(w)
		for c in combos.slice(0, 3):
			var w = await _window_of(c, 4, .2, 40)
			if w != null:
				bw.append(w)
		_progress()
		var bshapes = [[35, 0], [45, 0], [55, 0], [45, -.6]] if lkind == "bank" else (lesson.get("shapes") if lesson != null and lesson.get("shapes") else [[35, 0], [45, 0], [55, 0], [45, -.6], [30, -1]])
		var X := await _develop(bw, bshapes)
		all.append_array(X.top)
		tried.append_array(X.tried)
	all = _sort_desc(all, "final")
	var top3 := all.slice(0, 3)
	_progress()
	var best = top3[0] if top3.size() else null
	# The tempting thin cut it is skipping, with its real odds.
	var skipped = null
	if thin.size():
		var th = _sort_asc(thin, func(c): return c.cut)[0]
		var ok := 0
		for da in [0, .3, -.3, .55, -.55]:
			if await _quick({"angle": th.aim + da, "power": 40, "top": 0.0, "side": 0.0}, th):
				ok += 1
		skipped = {"id": th.id, "pocket": th.pocket, "rate": ok / 5.0}

	var pass_rate := .42 if snooker and lesson == null and not (ask != null and ask.get("ids") and ask.ids.size()) else .38
	# Take open makeable pots straight away rather than needlessly surrendering the table with a loose safety.
	if best != null and (best.rate >= pass_rate or (lesson != null and best.rate >= .2)):
		return await _pot_plan(best, top3, tried, skipped)
	if ask != null:
		var why := []
		for b in mine:
			for p in 6:
				if ask_pockets != null and not (p in ask_pockets):
					continue
				var g = _geom(cue, b, p, live)
				var w: Dictionary
				if g == null:
					w = {"why": "angle"}
				elif not g.open:
					var pk := _pt(p)
					var gp := {"x": b.x - (pk.x - b.x) / g.d2 * 2 * R, "y": b.y - (pk.y - b.y) / g.d2 * 2 * R}
					var o1 = _blocker(b, cue, gp)
					var o2 = _blocker(b, b, pk)
					var by = o2 if o2 != null else o1
					w = {"why": "blocked", "by": int(by.id) if by != null else null, "path": "pocket" if o2 != null else "white"}
				elif g.cut > _cut_limit(g.d2):
					w = {"why": "thin", "cut": roundi(g.cut)}
				else:
					var c = null
					for t in tried + all:
						if t.pot == int(b.id) and t.pocket == p:
							c = t
							break
					w = {"why": "ok", "rate": c.get("rate")} if c != null else {"why": "drop", "cut": roundi(g.cut)}
				why.append({"id": int(b.id), "pocket": p}.merged(w))
		if best != null:
			return (await _pot_plan(best, top3, tried, skipped)).merged({"asked": true, "why": why}, true)
		return {"kind": "none", "asked": true, "why": why, "sims": sims}

	# 5. Nothing reliable: a safety that leaves the opponent the least.
	# Clear Table has no opponent: never play defensive safety — take the best attacking pot/bank/combo or a cushion kick.
	var is_clear_table: bool = bool(S.get("free_table", false))
	if is_clear_table:
		if best != null and best.rate > 0:
			return await _pot_plan(best, top3, tried, skipped)
		var kick_ct = await _find_kick()
		if kick_ct != null:
			return kick_ct.merged({"skipped": skipped, "sims": sims}, true)
		var nearest_ct = _sort_asc(mine, func(b): return _dist(cue, b))
		return {"kind": "none", "id": int(nearest_ct[0].id) if nearest_ct.size() else null, "skipped": skipped, "sims": sims}
	var safe = null
	var near_first := _sort_asc(live.filter(func(b): return int(b.id) in legal), func(b): return _dist(cue, b))
	var shapes_s := [[14, 0], [24, -.6], [32, -.6], [44, -.3], [54, 0]] if snooker else [[14, 0], [24, -.6], [32, -.6]]
	for b in near_first.slice(0, 5 if snooker else 3):
		var d := _dist(cue, b)
		if d < 2 * R:
			continue
		var base := (atan2(b.y - cue.y, b.x - cue.x) / RAD)
		var half := (asin(minf(1, 2 * R / d)) / RAD)
		for f in [-.8, -.55, -.3, 0, .3, .55, .8]:
			for sh in shapes_s:
				var angle: float = base + f * half
				var power: float = sh[0]
				var top: float = sh[1]
				var r := await _full({"angle": angle, "power": power, "top": top, "side": 0.0})
				var first = _first_cue(r.events)
				if first == null or not (_other(first) in legal):
					continue
				if not _on(r.end[0]):
					continue
				var theirs: Array
				if M != null:
					var out: Dictionary = Rules.resolve_shot(M, S.objects, r)
					if out.get("foul") or out.get("winner"):
						continue
					if out.turn == me:
						continue
					theirs = Rules.legal_targets(out, _objects_of(r.end))
				else:
					theirs = _objects_of(r.end).filter(func(o): return _on(o)).map(func(o): return int(o.id))
				var end_s := _objects_of(r.end)
				var raw_opp: float = _ease(r.end[0], theirs, end_s, snooker).e
				var opp: float = raw_opp
				var nn_s := _nn_eval(r.end[0], end_s, legal, theirs)
				if not nn_s.is_empty():
					opp = maxf(raw_opp, 1.0 - float(nn_s.get("safety", 1.0 - raw_opp)))
				if safe != null and opp >= safe.opp:
					continue
				if M != null:
					var reply_state: Dictionary = Rules.resolve_shot(M, S.objects, r)
					var reply := await _verified_leave(r.end[0], end_s, reply_state)
					opp = maxf(opp, reply.e)
					if safe != null and opp >= safe.opp:
						continue
				# A thin safety must survive a human's aim: a fraction either way must still hit a legal ball first with no foul.
				var firm := true
				for da in [-.2, .2]:
					var q := await _full({"angle": angle + da, "power": power, "top": top, "side": 0.0})
					var f2 = _first_cue(q.events)
					if f2 == null or not (_other(f2) in legal) or not _on(q.end[0]) or (M != null and Rules.resolve_shot(M, S.objects, q).get("foul")):
						firm = false
						break
				if not firm:
					continue
				safe = {"kind": "safety", "id": _other(first), "aim": angle, "power": power, "top": top, "side": 0.0, "tol": .5, "finish": {"x": r.end[0].x, "y": r.end[0].y}, "opp": opp, "raw_opp": raw_opp, "nn_tip": _nn_tip_for(nn_s, true)}
		_progress()
	# Never play a loose safety that leaves the opponent an open pot when we have a makeable pot ourselves.
	var safe_tight: bool = safe != null and safe.opp < .25 and float(safe.get("raw_opp", safe.opp)) < .22
	if best != null and ((best.rate >= .30 and not safe_tight) or (best.rate >= .20 and (safe == null or float(safe.get("raw_opp", safe.opp)) > .32))):
		return await _pot_plan(best, top3, tried, skipped)
	if safe != null:
		return safe.merged({"bestPot": {"id": best.id, "pocket": best.pocket, "rate": best.rate} if best != null else null, "skipped": skipped, "sims": sims}, true)
	# 6. Snookered: find the ball off one or two cushions (mirror the ball across the cushions, then check with real physics).
	var kick = await _find_kick()
	if kick != null:
		return kick.merged({"skipped": skipped, "sims": sims}, true)
	if best != null and best.rate > 0:
		return await _pot_plan(best, top3, tried, skipped)
	var nearest = _sort_asc(mine, func(b): return _dist(cue, b))
	return {"kind": "none", "id": int(nearest[0].id) if nearest.size() else null, "skipped": skipped, "sims": sims}

func _blocker(b: Dictionary, a: Dictionary, c: Dictionary):
	for o in live:
		if int(o.id) == int(b.id) or int(o.id) == 0:
			continue
		var dx: float = c.x - a.x
		var dy: float = c.y - a.y
		var l := dx * dx + dy * dy
		if l == 0:
			l = 1
		var t: float = ((o.x - a.x) * dx + (o.y - a.y) * dy) / l
		if t > 0 and t < 1 and _hyp(a.x + t * dx - o.x, a.y + t * dy - o.y) <= 2 * R - .2:
			return o
	return null

func _robust(t: Dictionary) -> void:
	var sum := 0.0
	var n := 0
	var sp := 0.0
	for q in [[1.03, 0, 0], [.97, 0, 0], [1, .15, 0], [1, -.15, 0], [1, 0, .15 if t.side else 0.0]]:
		var r := await _full({"angle": t.aim, "power": t.power * q[0], "top": t.top + q[1], "side": t.get("side", 0.0) + q[2]})
		var j = _judge(r, t)
		n += 1
		if j == null:
			continue
		sp += _dist(r.end[0], t.finish)
		if j.win:
			sum += 1.0
		elif j.next.size():
			var eo := _objects_of(r.end)
			var ge: float = float(_ease(r.end[0], j.next, eo, snooker, ONLY).e)
			var nn_r := _nn_eval(r.end[0], eo, j.next)
			sum += ge if nn_r.is_empty() else (ge * 0.50 + float(nn_r.get("leave", ge)) * 0.50)
		else:
			sum += .8
	t.zone = sum / n
	t.spread = sp / n
	t.score = t.score * .45 + t.zone * .55

# The aim is the middle of the pocket window FOR THE PACE AND SPIN THAT WILL BE PLAYED (throw, swerve and pace move
# the window): found with a plain hit first, it could sit on the edge after the spin was chosen (user saw it miss).
func _recentre(t: Dictionary) -> Dictionary:
	var sh := {"power": t.power, "top": t.top, "side": t.get("side", 0.0)}
	var st := .03
	var a0 = null
	for d in [0, .03, -.03, .06, -.06, .1, -.1, .15, -.15, .22, -.22, .3, -.3, .4, -.4, .5, -.5]:
		if await _quick(sh.merged({"angle": t.aim + d}), t):
			a0 = t.aim + d
			break
	if a0 == null:
		return t
	var lo: float = a0
	var hi: float = a0
	for k in 40:
		if not await _quick(sh.merged({"angle": lo - st}), t):
			break
		lo -= st
	for k in 40:
		if not await _quick(sh.merged({"angle": hi + st}), t):
			break
		hi += st
	var aim := (lo + hi) / 2
	if absf(aim - t.aim) < .005:
		return t.merged({"width": maxf(t.get("width", 0.0), hi - lo + st)}, true)
	var r := await _full(sh.merged({"angle": aim}))
	var j = _judge(r, t)
	if j == null:
		return t
	var cf: Dictionary = r.end[0]
	var n_ids := _next_ids(j)
	var nx: Dictionary = {"e": 1.0, "info": null} if j.win else _ease(cf, n_ids, _objects_of(r.end), snooker, ONLY)
	var obj_path = t.get("objPath")
	if t.mode == "bank":
		for e in r.events:
			if e.type == "rail" and int(e.ball) == int(t.pot) and not e.jaw:
				var b = _ball_at(int(t.pot))
				obj_path = [{"x": b.x, "y": b.y}, {"x": e.get("bx", e.x), "y": e.get("by", e.y)}, _pt(int(t.pocket))]
				break
	var updated := t.merged({"aim": aim, "width": hi - lo + st, "finish": {"x": cf.x, "y": cf.y}, "next": nx.info, "ease": nx.e, "win": j.win, "objPath": obj_path, "rate": null}, true)
	await _rate_of(updated)
	return updated

func _mk(best0: Dictionary, skipped) -> Dictionary:
	var best: Dictionary = best0 if best0.get("recentred", false) else await _recentre(best0)
	# Show the pot and the next clear option from its simulated finish; replan after the actual shot.
	var route := [best.pot]
	if best.get("next") != null:
		route.append(best.next.id)
	return {"kind": "pot", "mode": best.mode, "pot": best.pot, "objPath": best.get("objPath"), "id": best.id, "pocket": best.pocket, "aim": best.aim,
		"power": best.power, "top": best.top, "side": best.get("side", 0.0), "tol": clampf(best.get("width", 0.0) / 3.0, .12, .45), "finish": best.finish,
		"rate": best.rate, "next": best.get("next"), "route": route.slice(0, 4), "win": best.get("win", false), "ease": best.get("ease"), "zone": best.get("zone"),
		"nn_leave": best.get("nn_leave", best.get("ease", 0.0)), "nn_tip": best.get("nn_tip", ""),
		"spread": best.get("spread"), "skipped": skipped if skipped != null and skipped.rate < best.rate else null, "sims": sims}

# Practice: up to two different options (another ball, or the same pot played for a different position).
func _pot_plan(best: Dictionary, top3: Array, tried: Array, skipped) -> Dictionary:
	var selected := best
	if M != null and lesson == null and ask == null:
		var strongest := -INF
		var strongest_leave := 1.0
		var seen := {}
		var options: Array = ([best] + top3).slice(0, 4)
		var widened := false
		var widen_from := 1 << 30
		var skey := func(o: Dictionary) -> String:
			return "%s|%s|%.1f|%.0f|%.1f|%.1f" % [o.get("pot"), o.get("pocket"), float(o.get("aim", 0.0)), float(o.get("power", 0.0)), float(o.get("top", 0.0)), float(o.get("side", 0.0))]
		var i := 0
		while true:
			if i >= options.size():
				# Hooked-leave replays (2026-12-15): the pick only compared other balls, so a pot that leaves the player
				# snookered won when the same pot at another pace would not have. When the best leave is that poor,
				# also compare up to three other paces / spins of that pot.
				if widened or strongest_leave >= .3 or selected.get("pot") == null:
					break
				widened = true
				widen_from = options.size()
				var same := tried.filter(func(t): return t.get("pot") == selected.get("pot") and t.get("pocket") == selected.get("pocket"))
				pick_log.append(["widen", tried.size(), same.size()])
				for t in _sort_desc(same, "score"):
					if options.size() >= i + 3:
						break
					if not seen.has(skey.call(t)):   # a stroke already compared would take a slot for nothing
						options.append(t)
				if i >= options.size():
					break
			var option: Dictionary = options[i]
			i += 1
			# the same stroke twice is the same answer (best is usually top3[0])
			var sk: String = skey.call(option)
			if seen.has(sk):
				continue
			seen[sk] = true
			var candidate := await _recentre(option)
			var unrated: bool = candidate.get("rate") == null
			if unrated:
				await _rate_of(candidate)
			if (unrated or i - 1 >= widen_from) and float(candidate.get("rate", 0.0)) < .5:
				pick_log.append(["unmakeable", candidate.get("power"), candidate.get("top"), candidate.rate])
				continue   # a different pace must still be a pot the player can make
			var result := await _full({"angle":candidate.aim, "power":candidate.power, "top":candidate.top, "side":candidate.side})
			var verdict: Dictionary = Rules.resolve_shot(M, S.objects, result)
			if verdict.get("foul") or (verdict.get("winner") != null and verdict.winner != me): continue
			if verdict.get("winner") == null and verdict.get("turn") != me: continue   # a miss: their leave is no bonus
			if verdict.get("winner") == me:
				selected = candidate
				break
			var remaining := _objects_of(result.end)
			if snooker and verdict.get("respot", []).size() > 0:
				Rules.respot_colours(remaining, verdict.respot, result.end[0])
			var follow := await _verified_leave(result.end[0], remaining, verdict)
			candidate.next = follow.info
			candidate.ease = follow.e
			candidate.recentred = true   # _mk must not recentre again (that drops this verified leave)
			var quality: float = candidate.rate * .45 + follow.e * .55 + (float(candidate.get("split", 0)) if follow.e > .3 else 0.0)
			pick_log.append([candidate.get("id"), candidate.get("pocket"), candidate.get("rate"), snappedf(follow.e, .01), snappedf(quality, .01)])
			if quality > strongest:
				strongest = quality
				strongest_leave = follow.e
				selected = candidate
	var p := await _mk(selected, skipped)
	if (M != null and not M.get("solo", false)) or lesson != null:
		return p
	var alts := [best]
	for t in top3.slice(1) + tried:
		if alts.size() >= 2:
			break
		if alts.any(func(x): return x.pot == t.pot and x.pocket == t.pocket and _dist(x.finish, t.finish) < 10 * R):
			continue
		if await _rate_of(t) < .4:
			continue
		alts.append(t)
	var out := []
	for a in alts:
		out.append(await _mk(a, skipped))
	p.alts = out
	return p

func _first_hit(angle: float, power := 55.0) -> bool:
	var r := await _sim({"angle": angle, "power": power, "top": 0.0, "side": 0.0}, {"kind": "firstHit"})
	var f = _first_cue(r.events)
	return f != null and _other(f) in legal

# Snookered: sweep every direction with the real physics (cushions are not perfect mirrors), keep the windows of aim
# that reach a legal ball first, and pick the widest one that leaves the opponent the least.
func _find_kick():
	var hits := []
	for a in range(0, 360, 2):
		if await _first_hit(float(a)):
			hits.append(float(a))
	var wins := []
	for a in hits:
		if wins.size() and a - wins[-1].hi <= 2:
			wins[-1].hi = a
		else:
			wins.append({"lo": a, "hi": a})
	if wins.size() > 1 and wins[0].lo == 0 and wins[-1].hi == 358:
		var w = wins.pop_back()
		wins[0].lo = w.lo - 360
	for w in wins:
		var n := 0
		while n < 8 and await _first_hit(w.hi + .25):
			w.hi += .25
			n += 1
		n = 0
		while n < 8 and await _first_hit(w.lo - .25):
			w.lo -= .25
			n += 1
		w.width = w.hi - w.lo + .25
		w.aim = (w.lo + w.hi) / 2
	wins = _sort_desc(wins, "width")
	var best = null
	for f in wins.slice(0, 4):
		for power in [42.0, 55.0, 66.0]:
			var r := await _full({"angle": f.aim, "power": power, "top": 0.0, "side": 0.0})
			if not _on(r.end[0]):
				continue
			var first = _first_cue(r.events)
			if first == null:
				continue
			var hit_id := _other(first)
			if not (hit_id in legal):
				continue
			var theirs: Array
			var stay := false
			if M != null:
				var out: Dictionary = Rules.resolve_shot(M, S.objects, r)
				if out.get("foul"):
					continue
				if out.get("winner") and out.winner != me:
					continue
				stay = out.turn == me
				theirs = Rules.legal_targets(out, _objects_of(r.end))
			else:
				theirs = _objects_of(r.end).filter(func(o): return _on(o)).map(func(o): return int(o.id))
			var path := [{"x": S.cue.x, "y": S.cue.y}]
			for e in r.events:
				if is_same(e, first):
					break
				if e.type == "rail" and int(e.ball) == 0:
					path.append({"x": e.get("bx", e.x), "y": e.get("by", e.y)})
			# A human's pace is never exact: the kick must still find a legal ball a little softer or harder.
			var pw := 0
			for k in [.85, 1.15]:
				if await _first_hit(f.aim, power * k):
					pw += 1
			var rails := path.size() - 1
			var opp: float = 0.0 if stay else _ease(r.end[0], theirs, _objects_of(r.end), false).e
			var score: float = minf(1, f.width / 2) * .55 + (1 - opp) * .35 - (.15 if rails > 2 else 0.0) + (.05 if power < 60 else 0.0) + pw * .15
			var tb = _find(S.objects, hit_id)
			var wpos = first.get("pos", {}).get(0)
			path.append({"x": wpos[0] if wpos != null else tb.x, "y": wpos[1] if wpos != null else tb.y})
			if best == null or score > best.score:
				best = {"kind": "kick", "id": hit_id, "aim": f.aim, "power": power, "top": 0.0, "side": 0.0, "tol": clampf(f.width / 3, .15, .6), "rails": rails, "path": path, "finish": {"x": r.end[0].x, "y": r.end[0].y}, "score": score, "opp": opp}
	return best

## Geometry for lesson position feedback: include both paths and the contact clearance.
func next_shot_cut(cue, ball, balls: Array, only = null):
	if cue == null or not _on(cue) or ball == null or not _on(ball):
		return null
	var best = null
	for p in 6:
		if only != null and not (p in only):
			continue
		var g = _geom(cue, ball, p, balls)
		if g == null or not g.open or not is_finite(g.cut) or g.cut >= 80:
			continue
		var pk := _pt(p)
		var len := _hyp(pk.x - ball.x, pk.y - ball.y)
		var ghost := {"x": ball.x - (pk.x - ball.x) / len * 2 * R, "y": ball.y - (pk.y - ball.y) / len * 2 * R}
		if ghost.x < R or ghost.x > W - R or ghost.y < R or ghost.y > H - R:
			continue
		var blocked := false
		for b in balls:
			if _on(b) and int(b.id) != 0 and int(b.id) != int(ball.id) and _dist(b, ghost) < 2 * R - .2:
				blocked = true
		if blocked:
			continue
		if best == null or g.cut < best.c:
			best = {"c": g.cut, "pocket": p}
	return best

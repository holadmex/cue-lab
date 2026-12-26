extends RefCounted
class_name Planner
## Computer opponent: line-for-line port of cue-lab dist/planning.mjs (chooseShot, computerShot).
## Every candidate is judged by a real simulation (its own native CueSim instance).
## Runs on the main thread in time slices (slice_ms of work, then it waits a frame), so the screen keeps
## animating; GDScript lambdas are not safe to create on two threads at once, so no worker thread.
## The JS time budgets count thinking time only (not the frames given back to the screen).
## Call with await: var shot = await planner.computer_shot(state, match).
## Points / balls are Dictionaries {x, y, id, active}; pockets in double precision (Guide._pocket).
## tests/planner_match.gd checks it against the JS with the same random sequence and no time limits.

const PRO_CHANCES := {"eight": 1, "nine": 1, "snooker": 2}
const RAILS := ["top", "bottom", "left", "right"]
## Pots a real player would hardly play (owner 2026-12-23: "un imaginable shots e.g middle pocket shots ... the goal is
## to simulate real play"): a middle pocket entered flatter than REAL_SIDE_FROM degrees off square, or a cut thinner
## than REAL_CUT_FROM, costs up to REAL_PEN (more than a pot is worth, so a safety wins over the flattest) and counts
## as a hard shot for the frame's natural misses. The physics still drops them; the computer just plays like a person.
## Only for matches that carry realPots (Rules.create_match), so the recorded JS cases replay unchanged.
const REAL_SIDE_FROM := 40.0
const REAL_SIDE_TO := 62.0
const REAL_CUT_FROM := 72.0
const REAL_CUT_TO := 84.0
const REAL_PEN := 1300.0
const REAL_EXTRA := 120.0   # snooker: each ball potted besides the one aimed at, on top of taking its points back

var sim: RefCounted = ClassDB.instantiate("CueSim") if ClassDB.class_exists("CueSim") else null
var rng: Callable          # () -> float in [0, 1)
var clock := true          # false: ignore the time budgets (tests)
var sim_ms := 0.0          # >0: the time budgets count simulations at this many ms each instead of the clock, so the
                           # search stops at the same point on any device (COACH's look at the Professional's safety)
var on_progress := Callable()
var slice_ms := 0          # 0: never yield (tests); 8: about 8 ms of work per frame
var checked := 0
var _busy := 0             # thinking time before the current slice
var _slice := 0            # start of the current slice
## The most simulations run between two looks at the clock. A slice can only end at a look, so several in a row
## can hold one frame for all of them: six snooker sims were 60-90 ms frames on the phone (2026-12-16).
var sims_between_checks := 0
var _since_check := 0

func _init(random := Callable()) -> void:
	if random.is_valid():
		rng = random
	else:
		var r := RandomNumberGenerator.new()
		r.randomize()
		rng = func(): return r.randf()

func _now() -> int:
	if sim_ms > 0.0:
		return int(checked * sim_ms)
	return _busy + Time.get_ticks_msec() - _slice if clock else 0

func _maybe_yield() -> void:
	_since_check = 0
	if slice_ms > 0 and Time.get_ticks_msec() - _slice >= slice_ms:
		_busy += Time.get_ticks_msec() - _slice
		await Engine.get_main_loop().process_frame
		_slice = Time.get_ticks_msec()

func _simulate(state: Dictionary, c: Dictionary, record := false) -> Dictionary:
	_since_check += 1
	sims_between_checks = maxi(sims_between_checks, _since_check)
	var o := {"game": state.get("game", "eight"), "cue": state.cue, "objects": state.objects, "angle": c.get("angle", 0.0), "power": c.get("power", 40.0), "top": c.get("top", 0.0), "side": c.get("side", 0.0), "record": record, "packed": true}
	return sim.simulate(o) if sim else Phys.simulate(o)

static func _dist(a: Dictionary, b: Dictionary) -> float:
	return sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y))

static func _pk(i: int) -> Dictionary:
	var p := Guide._pocket(i)
	return {"x": p[0], "y": p[1]}

static func _live(objects: Array) -> Array:
	return objects.filter(func(b): return b.get("active", true) != false)

## Stable sort (JS Array.sort is stable; Godot's sort_custom is not): ascending by key.
static func _sort(a: Array, key: Callable) -> Array:
	var idx := []
	for i in a.size():
		idx.append([key.call(a[i]), i])
	idx.sort_custom(func(p, q): return p[0] < q[0] or (p[0] == q[0] and p[1] < q[1]))
	var out := []
	for p in idx:
		out.append(a[p[1]])
	return out

static func aim_at_pocket(cue: Dictionary, ball: Dictionary, index: int) -> float:
	var p := _pk(index)
	var d := _dist(p, ball)
	var nx: float = (p.x - ball.x) / d
	var ny: float = (p.y - ball.y) / d
	return rad_to_deg(atan2(ball.y - 2 * Phys.R * ny - cue.y, ball.x - 2 * Phys.R * nx - cue.x))

static func clear_path(a: Dictionary, b: Dictionary, balls: Array, exclude := []) -> bool:
	var dx: float = b.x - a.x
	var dy: float = b.y - a.y
	var l := dx * dx + dy * dy
	for o in balls:
		if o.get("active", true) == false or int(o.id) in exclude:
			continue
		var t := clampf(((o.x - a.x) * dx + (o.y - a.y) * dy) / l, 0.0, 1.0)
		var ex: float = a.x + t * dx - o.x
		var ey: float = a.y + t * dy - o.y
		if not (sqrt(ex * ex + ey * ey) > 2 * Phys.R + .12):
			return false
	return true

static func bank_plan(cue: Dictionary, ball: Dictionary, pocket: int, rail: String):
	var W: float = Phys.W
	var H: float = Phys.H
	var R: float = Phys.R
	var p := _pk(pocket)
	var horizontal := rail == "top" or rail == "bottom"
	var wall: float = R if rail == "top" else (H - R if rail == "bottom" else (R if rail == "left" else W - R))
	var target := {"x": p.x if horizontal else wall + (wall - p.x) / .82, "y": wall + (wall - p.y) / .82 if horizontal else p.y}
	var den: float = target.y - ball.y if horizontal else target.x - ball.x
	if absf(den) < .001:
		return null
	var t: float = (wall - (ball.y if horizontal else ball.x)) / den
	if t <= 0 or t >= 1:
		return null
	var hit := {"x": ball.x + t * (target.x - ball.x), "y": ball.y + t * (target.y - ball.y)}
	if (hit.x < 12 or hit.x > W - 12 or absf(hit.x - W / 2) < 9) if horizontal else (hit.y < 12 or hit.y > H - 12):
		return null
	var d := _dist(ball, hit)
	var nx: float = (hit.x - ball.x) / d
	var ny: float = (hit.y - ball.y) / d
	var ghost := {"x": ball.x - 2 * R * nx, "y": ball.y - 2 * R * ny}
	if (ghost.x - cue.x) * nx + (ghost.y - cue.y) * ny <= 0:
		return null
	return {"angle": rad_to_deg(atan2(ghost.y - cue.y, ghost.x - cue.x)), "ghost": ghost, "hit": hit, "rail": rail, "pocket": pocket, "ball": int(ball.id), "distance": _dist(cue, ghost) + d + _dist(hit, p)}

static func shot_seeds(state: Dictionary, ids: Array, banks := false) -> Array:
	var live := _live(state.objects)
	var seeds := []
	var R: float = Phys.R
	for ball in live:
		if not (int(ball.id) in ids):
			continue
		for pocket in 6:
			var p := _pk(pocket)
			var d := _dist(p, ball)
			var nx: float = (p.x - ball.x) / d
			var ny: float = (p.y - ball.y) / d
			var ghost := {"x": ball.x - 2 * R * nx, "y": ball.y - 2 * R * ny}
			if (ghost.x - state.cue.x) * nx + (ghost.y - state.cue.y) * ny > 0 and clear_path(state.cue, ghost, live, [int(ball.id)]) and clear_path(ball, p, live, [int(ball.id)]):
				seeds.append({"angle": aim_at_pocket(state.cue, ball, pocket), "distance": _dist(state.cue, ghost) + d, "ball": int(ball.id), "pocket": pocket})
			if banks:
				for rail in RAILS:
					var bp = bank_plan(state.cue, ball, pocket, rail)
					if bp != null and clear_path(state.cue, bp.ghost, live, [int(ball.id)]) and clear_path(ball, bp.hit, live, [int(ball.id)]) and clear_path(bp.hit, p, live, [int(ball.id)]):
						seeds.append(bp)
	return _sort(seeds, func(s): return s.distance + (180.0 if s.has("rail") else 0.0))

static func _mirror(pt: Dictionary, rail: String) -> Dictionary:
	var W: float = Phys.W
	var H: float = Phys.H
	var R: float = Phys.R
	match rail:
		"top": return {"x": pt.x, "y": 2 * R - pt.y}
		"bottom": return {"x": pt.x, "y": 2 * (H - R) - pt.y}
		"left": return {"x": 2 * R - pt.x, "y": pt.y}
	return {"x": 2 * (W - R) - pt.x, "y": pt.y}

static func contact_seeds(state: Dictionary, ids: Array) -> Array:
	var live := _live(state.objects)
	var cue: Dictionary = state.cue
	var seeds := []
	var W: float = Phys.W
	var H: float = Phys.H
	var R: float = Phys.R
	for ball in live:
		if not (int(ball.id) in ids):
			continue
		if clear_path(cue, ball, live, [int(ball.id)]):
			seeds.append({"angle": rad_to_deg(atan2(ball.y - cue.y, ball.x - cue.x)), "ball": int(ball.id), "distance": _dist(cue, ball), "contact": "direct"})
		for rail in RAILS:
			var m := _mirror(ball, rail)
			var horizontal: bool = rail == "top" or rail == "bottom"
			var wall: float = R if rail == "top" else (H - R if rail == "bottom" else (R if rail == "left" else W - R))
			var den: float = m.y - cue.y if horizontal else m.x - cue.x
			if absf(den) < .001:
				continue
			var t: float = (wall - (cue.y if horizontal else cue.x)) / den
			if t <= 0 or t >= 1:
				continue
			var hit := {"x": cue.x + t * (m.x - cue.x), "y": cue.y + t * (m.y - cue.y)}
			if (hit.x < 10 or hit.x > W - 10 or absf(hit.x - W / 2) < 8) if horizontal else (hit.y < 10 or hit.y > H - 10):
				continue
			if clear_path(cue, hit, live, []) and clear_path(hit, ball, live, [int(ball.id)]):
				seeds.append({"angle": rad_to_deg(atan2(m.y - cue.y, m.x - cue.x)), "ball": int(ball.id), "distance": _dist(cue, hit) + _dist(hit, ball), "contact": "kick", "rail": rail})
		for a in RAILS:
			for b in RAILS:
				if a == b:
					continue
				var m2 := _mirror(_mirror(ball, b), a)
				seeds.append({"angle": rad_to_deg(atan2(m2.y - cue.y, m2.x - cue.x)), "ball": int(ball.id), "distance": _dist(cue, m2) + 400, "contact": "kick2", "rail": a + "+" + b})
	return _sort(seeds, func(s): return s.distance)

static func _first_contact(r: Dictionary):
	for e in r.events:
		if Guide._has(e, 0):
			return e
	return null

static func _other(e: Dictionary) -> int:
	return int(e.balls[1]) if int(e.balls[0]) == 0 else int(e.balls[0])

const KISS_COST := 24.0
func _position_score(m: Dictionary, result: Dictionary, me := "cpu") -> float:
	var cue: Dictionary = result.end[0]
	if cue.get("active", true) == false:
		return -100.0
	var objects: Array = result.end.slice(1)
	var ids: Array = Rules.legal_targets(m, objects, me)
	var seeds := shot_seeds({"cue": cue, "objects": objects}, ids)
	var old: float = minf(6, seeds.size()) * 3 + 25 / (1 + seeds[0].distance / 60) if seeds.size() else 0.0
	if not (m.get("game") in ["eight", "uk"]) or ids != [8]:
		# with balls of the group to play, how many stay pottable matters most (half the racks cleared without); 9-ball's
		# next ball can be the 8 too, and snooker's 8 is a red: both keep this score (Opus review R31-1)
		return old
	# Only the 8 to play next (8-ball, Red & Yellow): never get there by running the white into it. A Professional
	# does not knock the black about for position (round 19 probe: 3 of 3 seeds did; 4 kisses in 40 racks). Any touch
	# counts, a light one too: the black is not to be touched at all.
	if Coach._kissed(result.get("events", []), -1, ids, str(m.get("game", "eight"))):
		return old - KISS_COST
	return old

## Snooker points still available, counted generously: every red with a black, the colours on the table or going
## back on their spots (`respot`, from the referee: a physics end state still shows them potted), and a black for
## the colour owed after a red (or a free ball played as a red).
static func points_on_table(balls: Array, colour_owed := false, respot: Array = []) -> int:
	var total := 7 if colour_owed else 0
	var counted := {}
	for b in balls:
		if b.get("active", true) == false:
			continue
		var id := int(b.id)
		counted[id] = true
		if id >= 1 and id <= 15:
			total += 8
		elif id >= 16 and id <= 21:
			total += id - 14
	for r in respot:
		var id := int(r)
		if id >= 16 and id <= 21 and not counted.has(id):
			counted[id] = true
			total += id - 14
	return total

static func pots_left(state: Dictionary, m: Dictionary) -> int:
	var live := _live(state.objects).filter(func(b): return int(b.id) != 0)
	if m.game == "snooker":
		var reds := live.filter(func(b): return int(b.id) >= 1 and int(b.id) <= 15).size()
		return maxi(1, reds * 2 + live.filter(func(b): return int(b.id) > 15).size() - 1)
	if m.game == "nine":
		return maxi(1, live.size() - 1)
	var groups = m.get("groups")
	var g = groups.get("cpu") if groups is Dictionary else null
	if g == null:
		return 7
	return maxi(1, live.filter(func(b): return (int(b.id) >= 1 and int(b.id) <= 7) if g == "solids" else (int(b.id) >= 9 and int(b.id) <= 15)).size())

func _snooker_break(state: Dictionary, m: Dictionary):
	var R: float = Phys.R
	var H: float = Phys.H
	var reds := _live(state.objects).filter(func(b): return int(b.id) >= 1 and int(b.id) <= 15)
	if reds.is_empty():
		return null
	var back := -INF
	for b in reds:
		back = maxf(back, b.x)
	var row := reds.filter(func(b): return b.x > back - 1)
	var lo_b = row[0]
	var hi_b = row[0]
	for b in row:
		if b.y < lo_b.y:
			lo_b = b
		if b.y > hi_b.y:
			hi_b = b
	var ends := [lo_b, hi_b]
	var cue: Dictionary = state.cue
	var best = null
	var wobble := .06 if m.difficulty in ["hard", "pro"] else (.14 if m.difficulty == "medium" else .28)
	var judge := func(c: Dictionary):
		var r := _simulate(state, c)
		var o: Dictionary = Rules.resolve_shot(m, state.objects, r)
		var first = _first_contact(r)
		if o.get("foul") != null or first == null or r.end[0].get("active", true) == false:
			return null
		var hit := _other(first)
		if not (hit >= 1 and hit <= 15):
			return null
		var w: Dictionary = r.end[0]
		for i in 6:
			if _dist(w, _pk(i)) < 6 * R:
				return null
		var moved := 0
		for b in r.end.slice(1):
			for s0 in state.objects:
				if int(s0.id) == int(b.id):
					if _dist(b, s0) > 1.5:
						moved += 1
					break
		return -(w.x) - (120.0 if w.x > 73.7 else 0.0) - moved * 14
	var near = ends[0]
	if absf(ends[1].y - cue.y) < absf(ends[0].y - cue.y):
		near = ends[1]
	var out := signf(near.y - H / 2)
	if out == 0:
		out = 1
	var tries := [[.95, 35, 1.2], [.9, 35, 1.2], [.85, 35, 0], [.9, 32, 1.2], [.95, 32, 0], [.9, 35, 0], [.85, 40, 1.2], [.95, 38, 1.2]]
	for tr in tries:
		var f: float = tr[0]
		var power: float = tr[1]
		var sd: float = tr[2]
		var dx: float = near.x - cue.x
		var dy: float = near.y - cue.y
		var L := sqrt(dx * dx + dy * dy)
		var px := -dy / L
		var py := dx / L
		var sgn := signf(py * out)
		if sgn == 0:
			sgn = 1
		var side := sd * out
		var tx: float = near.x + px * sgn * f * 2 * R
		var ty: float = near.y + py * sgn * f * 2 * R
		var ang := rad_to_deg(atan2(ty - cue.y, tx - cue.x))
		var c := {"angle": ang, "power": power, "top": 0.0, "side": side, "ball": int(near.id), "contact": "break"}
		await _maybe_yield()
		var mid = judge.call(c)
		if mid == null or (best != null and mid <= best.score):
			continue
		var lo = judge.call(c.merged({"angle": ang - wobble / 2}, true))
		if lo == null:
			continue
		var hi = judge.call(c.merged({"angle": ang + wobble / 2}, true))
		if hi == null:
			continue
		var score: float = minf(mid, minf(lo, hi))
		if best == null or score > best.score:
			best = c.merged({"score": score}, true)
	if best == null:
		return null
	return best.merged({"angle": best.angle + (rng.call() - .5) * wobble, "checked": 24}, true)

func _shot_difficulty(state: Dictionary, c: Dictionary) -> float:
	if c.get("pocket") == null or c.has("contact") or c.has("rail"):
		return 0.0
	var b = null
	for o in state.objects:
		if int(o.id) == int(c.ball) and o.get("active", true) != false:
			b = o
			break
	if b == null:
		return 0.0
	var p := _pk(int(c.pocket))
	var bp := _dist(p, b)
	if bp == 0:
		bp = 1
	var nx: float = (p.x - b.x) / bp
	var ny: float = (p.y - b.y) / bp
	var gx: float = b.x - 2 * Phys.R * nx
	var gy: float = b.y - 2 * Phys.R * ny
	var cg := sqrt((gx - state.cue.x) ** 2 + (gy - state.cue.y) ** 2)
	if cg < 1e-6:
		return 0.0
	var cut := rad_to_deg(acos(clampf(((gx - state.cue.x) * nx + (gy - state.cue.y) * ny) / cg, 0, 1)))
	var dist := (cg + bp) / Phys.W
	var c1 := clampf((cut - 35) / 45, 0, 1)
	var d1 := clampf((dist - .45) / .9, 0, 1)
	return clampf(.7 * c1 + .45 * d1 + .35 * c1 * d1, 0, 1)

## 0 for a pot any player would play .. 1 for one a real player would not (see REAL_SIDE_FROM).
static func unreal(state: Dictionary, c: Dictionary) -> float:
	if c.get("pocket") == null or c.has("contact") or c.has("rail"):
		return 0.0
	var b = null
	for o in state.objects:
		if int(o.id) == int(c.ball) and o.get("active", true) != false:
			b = o
			break
	if b == null:
		return 0.0
	var p := _pk(int(c.pocket))
	var bp := maxf(_dist(p, b), 1e-6)
	var nx: float = (p.x - b.x) / bp
	var ny: float = (p.y - b.y) / bp
	var u := 0.0
	if absf(p.x - Phys.W / 2) < Phys.W * .1:   # a middle pocket: how far off square to its cushion the ball goes in
		var entry := rad_to_deg(acos(clampf(absf(ny), 0, 1)))
		# a ball in the jaws drops from any side (review R53-1: one 5-7 cm off the pocket point read as 55-62 deg):
		# nothing within two ball widths, the whole cost from four
		var near := clampf((bp - 4 * Phys.R) / (4 * Phys.R), 0, 1)
		u = clampf((entry - REAL_SIDE_FROM) / (REAL_SIDE_TO - REAL_SIDE_FROM), 0, 1) * near
	var gx: float = b.x - 2 * Phys.R * nx
	var gy: float = b.y - 2 * Phys.R * ny
	var cg := sqrt((gx - state.cue.x) ** 2 + (gy - state.cue.y) ** 2)
	if cg > 1e-6:
		var cut := rad_to_deg(acos(clampf(((gx - state.cue.x) * nx + (gy - state.cue.y) * ny) / cg, -1, 1)))
		u = maxf(u, clampf((cut - REAL_CUT_FROM) / (REAL_CUT_TO - REAL_CUT_FROM), 0, 1))
	return u

func choose_shot(state: Dictionary, m: Dictionary) -> Dictionary:
	if _busy == 0 and checked == 0:
		_slice = Time.get_ticks_msec()
	checked = 0
	var difficulty: String = m.difficulty
	var pro := difficulty in ["hard", "pro"]
	var hard: bool = pro and not m.get("watch", false)
	var medium: bool = difficulty == "medium" or (pro and m.get("watch", false))
	var real: bool = m.get("realPots", false)
	var ids: Array = Rules.legal_targets(m, state.objects)
	var seeds := shot_seeds(state, ids, true)
	var pool := seeds.slice(0, 55 if hard else (24 if medium else 12))
	var ranked := []
	if m.get("breaking", false) and m.game == "snooker":
		var b = await _snooker_break(state, m)
		if b != null:
			return b
	if m.get("breaking", false) and m.game != "snooker":
		var minx := INF
		for b in _live(state.objects):
			minx = minf(minx, b.x)
		return {"angle": rad_to_deg(atan2(Phys.H / 2 - state.cue.y, minx - state.cue.x)) + (rng.call() - .5) * 2.4, "power": (94.0 if pro else (86.0 if medium else 76.0)) + (rng.call() - .5) * 6, "top": 0.0, "side": 0.0, "checked": 1}
	var all_escapes := contact_seeds(state, ids)
	var escapes := all_escapes.filter(func(e): return e.contact != "kick2").slice(0, 10 if hard else (8 if medium else 5))
	if not all_escapes.any(func(e): return e.contact == "direct"):
		escapes.append_array(all_escapes.filter(func(e): return e.contact == "kick2").slice(0, 6 if hard else 4))
	if pool.is_empty() and escapes.is_empty():
		for ball in state.objects:
			if int(ball.id) in ids and ball.get("active", true) != false:
				escapes.append({"angle": rad_to_deg(atan2(ball.y - state.cue.y, ball.x - state.cue.x)), "ball": int(ball.id), "distance": _dist(state.cue, ball), "contact": "direct"})
	if pool.is_empty() and escapes.is_empty():
		return {"angle": 0.0, "power": 30.0, "top": 0.0, "side": 0.0, "checked": 0}
	var me: String = "human" if m.turn == "human" else "cpu"
	var them := "human" if me == "cpu" else "cpu"
	var my0: float = m.get("scores", {}).get(me, 0)
	var evaluate := func(candidate: Dictionary) -> Dictionary:
		var result := _simulate(state, candidate)
		var outcome: Dictionary = Rules.resolve_shot(m, state.objects, result)
		checked += 1
		var potted := []
		for e in result.events:
			if e.type == "pot" and (m.game == "nine" or m.game == "snooker" or int(e.ball) in ids):
				potted.append(int(e.ball))
		var aimed: bool = candidate.get("ball") != null and not candidate.has("contact") and int(candidate.ball) in potted
		var score := 0.0
		if outcome.get("winner") == me:
			score = 100000.0 if (aimed or m.game == "snooker") else 300.0
		elif outcome.get("winner") == them:
			score = -100000.0
		var my1: float = outcome.get("scores", {}).get(me, 0) if outcome.get("scores") is Dictionary else 0.0
		if m.game == "snooker":
			score += (900.0 + (my1 - my0) * 180.0) if aimed else (150.0 + (my1 - my0) * 60.0)
			# a real player pots the red it aims at; a second red going in with it is luck, not a shot to choose (owner
			# 2026-12-23: "computer has an habit of putting multiple red at once"): no points' worth for the extras
			if real and aimed and potted.size() > 1:
				score -= (potted.size() - 1) * (180.0 + REAL_EXTRA)
		else:
			score += (1000 if aimed else (150 if potted.size() else 0)) - maxi(0, potted.size() - 1) * 120
		# no intentional fouls (user 2026-12-11): a foul ranks below any legal shot in every game, not only snooker
		if outcome.get("foul") != null:
			score -= 2500
		if candidate.has("rail") and not candidate.has("contact"):
			score -= 450
		if outcome.get("ballInHand", false):
			score -= 2500
		if outcome.get("turn") == me:
			score += 100
		var diff := _shot_difficulty(state, candidate)
		# only the ball aimed at: a fluke in with another ball is no such shot (review R53-5)
		var unr := unreal(state, candidate) if real and aimed else 0.0
		if aimed or potted.size():
			score -= (700 if pro else (500 if medium else 300)) * diff * diff
			if unr > 0.0:
				score -= REAL_PEN * pow(unr, 1.5)
				diff = maxf(diff, unr)   # a shot like that is missed now and then, like a person would (smooth: review R53-2)
		if hard:
			score += _position_score(outcome, result, me)
		score -= candidate.power * .02
		var pots: bool = my1 > my0 if m.game == "snooker" else potted.size() > 0
		var safety = null
		if pro and not pots and outcome.get("winner") == null and not outcome.get("ballInHand", false) and outcome.get("foul") == null and outcome.get("turn") != me and result.end[0].get("active", true) != false:
			var end: Array = result.end.slice(1)
			var opp := shot_seeds({"cue": result.end[0], "objects": end}, Rules.legal_targets(outcome, end, outcome.turn), false).size()
			safety = 600 - 150 * mini(4, opp)
			score += safety * .6
		var opened := 0
		if m.game == "snooker":
			for b in result.end:
				if int(b.id) >= 1 and int(b.id) <= 15 and b.get("active", true) != false:
					for o in state.objects:
						if int(o.id) == int(b.id):
							if _dist(b, o) > 1.5:
								opened += 1
							break
		return candidate.merged({"score": score, "pots": pots, "aimed": aimed, "safety": safety, "opened": opened, "diff": diff, "wins": outcome.get("winner") == me, "secures": m.game == "snooker" and pots and outcome.get("foul") == null and my1 - float(outcome.get("scores", {}).get(them, 0) if outcome.get("scores") is Dictionary else 0.0) > points_on_table(result.end, outcome.get("phase") == "colour", outcome.get("respot", [])), "foul": outcome.get("foul") != null}, true)
	var powers := [15, 22, 30, 40, 52, 68] if hard else ([22, 36, 52] if medium else [32, 48])
	for seed in pool:
		for power in powers:
			ranked.append(evaluate.call(seed.merged({"power": float(power), "top": 0.0, "side": 0.0}, true)))
			await _maybe_yield()
		if checked % 24 == 0 and on_progress.is_valid():
			on_progress.call(checked)
		await _maybe_yield()
		if _now() > (2600 if hard else 4000):
			break
	for seed in escapes:
		if _now() > (3300 if hard else 5200):
			break
		var kick: bool = seed.contact == "kick" or seed.contact == "kick2"
		var das := ([-1.2, -.8, -.4, 0, .4, .8, 1.2] if pro else [-.6, 0, .6]) if kick else ([-1.2, -.5, 0, .5, 1.2] if pro else [0])
		for da in das:
			for power in ([14, 22, 30, 40] if pro else [26, 40]):
				ranked.append(evaluate.call(seed.merged({"angle": seed.angle + da, "power": float(power), "top": 0.0, "side": 0.0}, true)))
				await _maybe_yield()
			await _maybe_yield()
	ranked = _sort(ranked, func(c): return -c.score)
	if hard:
		var best5 := ranked.slice(0, 5)
		for seed in best5:
			for offset in [-.3, -.12, 0, .12, .3]:
				for spin in [-.8, 0, .8]:
					if _now() > 3900:
						break
					ranked.append(evaluate.call(seed.merged({"angle": seed.angle + offset, "power": maxf(10, seed.power + (-3 if offset < 0 else 3)), "top": float(spin), "side": 0.0}, true)))
					await _maybe_yield()
				await _maybe_yield()
		for seed in _sort(ranked, func(c): return -c.score).slice(0, 3):
			for sd in [-1, 1]:
				for tp in [-1, 0, 1]:
					if _now() > 4500:
						break
					ranked.append(evaluate.call(seed.merged({"top": float(tp), "side": float(sd)}, true)))
					await _maybe_yield()
				await _maybe_yield()
		ranked = _sort(ranked, func(c): return -c.score)
	var best: Dictionary = ranked[0] if ranked.size() else {"angle": 0.0, "power": 35.0, "top": 0.0, "side": 0.0}
	var margin := 12.0 if hard else (100.0 if medium else 180.0)
	var viable := ranked.filter(func(c): return c.score >= best.score - margin)
	var targets := []
	for c in viable:
		if not (c.get("ball") in targets):
			targets.append(c.get("ball"))
	var target = targets[int(floor(rng.call() * targets.size()))]
	var options := viable.filter(func(c): return c.get("ball") == target)
	var chosen: Dictionary = options[int(floor(rng.call() * options.size()))] if options.size() else best
	if chosen.has("rail") and not chosen.has("contact") and chosen.get("pots", false) and rng.call() > (.25 if pro else (.2 if medium else .15)):
		var alt = null
		for c in ranked:
			if not (c.has("rail") and not c.has("contact")) and not c.pots and c.score > -2000:
				alt = c
				break
		if alt == null:
			for c in ranked:
				if not (c.has("rail") and not c.has("contact")):
					alt = c
					break
		if alt != null:
			chosen = alt
	if chosen.get("foul", false):
		var kicks := ranked.filter(func(c): return c.get("contact") in ["kick", "kick2", "direct"])
		var good = null
		for c in _sort(kicks.filter(func(c): return not c.foul), func(c): return -c.score):
			good = c
			break
		if good == null:
			var t1 := _now()
			var found = null
			var near = null
			var search := all_escapes if all_escapes.size() else escapes
			var done := false
			for seed in search:
				if done: break
				for da in [0, -.3, .3, -.6, .6, -1, 1, -1.5, 1.5, -2.2, 2.2, -3, 3]:
					if done: break
					for power in [24, 32, 42, 56]:
						if done: break
						for sd in [0, -1, 1]:
							if _now() - t1 > 3000:
								done = true
								break
							await _maybe_yield()
							var c: Dictionary = seed.merged({"angle": seed.angle + da, "power": float(power), "top": 0.0, "side": float(sd)}, true)
							var r := _simulate(state, c, true)
							var o: Dictionary = Rules.resolve_shot(m, state.objects, r)
							checked += 1
							if o.get("foul") == null:
								found = c.merged({"score": -1500.0, "foul": false}, true)
								done = true
								break
							if r.end[0].get("active", true) != false and not r.events.any(func(e): return e.type == "scratch"):
								var own: Array = state.objects.filter(func(b): return int(b.id) in ids and b.get("active", true) != false)
								var d := INF
								for fi in Guide.frame_count(r):
									var w := Guide.frame_ball(r, fi, 0)
									for b in own:
										d = minf(d, sqrt((w[0] - b.x) ** 2 + (w[1] - b.y) ** 2))
								if near == null or d < near.d:
									near = {"c": c, "d": d}
			if found != null:
				good = found
			elif near != null:
				chosen = near.c.merged({"score": -3000.0, "foul": true, "attempt": true}, true)
		if good != null:
			chosen = good
		elif not chosen.get("attempt", false):
			var k = null
			for e in escapes:
				if e.contact == "kick":
					k = e
					break
			if k == null:
				for e in escapes:
					if e.contact == "kick2":
						k = e
						break
			if k != null:
				chosen = k.merged({"power": 30.0 if pro else 34.0, "top": 0.0, "side": 0.0, "score": -3000.0, "foul": true, "attempt": true}, true)
	var opener := false
	var dry: int = m.get("dryRun", 0)
	if m.game == "snooker" and not m.get("breaking", false) and not chosen.get("pots", false) and dry >= 3:
		var ok := ranked.filter(func(c): return not c.foul and c.score > -2000 and c.opened >= 2)
		var pick = null
		var a := _sort(ok.filter(func(c): return c.opened <= 4), func(c): return -c.score)
		if a.size():
			pick = a[0]
		else:
			var b := _sort(ok, func(c): return c.opened)
			if b.size():
				pick = b[0]
		if pick != null:
			chosen = pick.merged({"opener": true}, true)
			opener = true
	if m.game == "snooker" and not m.get("breaking", false) and not chosen.get("pots", false) and not opener and dry >= 3:
		var go := _sort(ranked.filter(func(c): return c.get("pocket") != null and not c.has("contact") and not c.foul and c.score > -2000), func(c): return -c.score)
		if go.size():
			chosen = go[0].merged({"opener": true}, true)
			opener = true
	if pro and not m.get("breaking", false) and not chosen.get("pots", false) and not opener:
		var safe := _sort(ranked.filter(func(c): return c.safety != null and c.score > -2000), func(c): return -c.safety)
		if safe.size() and safe[0].safety >= 450:
			chosen = safe[0].merged({"safetyReason": "no pot"}, true)
	# Professional never trades a frame-winning stroke (or one that puts a snooker frame out of reach) for the bank
	# preference, the random pick, the opener or the safety fallback (handoff F1, 2026-12-16): the stroke is checked
	# again with the same physics and referee, and nothing below may turn it into a miss.
	var decides := ""
	if pro:
		chosen = await _keep_decider(state, m, chosen, ranked)
		decides = str(chosen.get("decider", ""))
	var budgeted: bool = pro and not m.get("watch", false)
	var budget: int = int(m.get("proChances", PRO_CHANCES.get(m.game, 1)))
	var spare := maxi(0, budget - maxi(m.get("cpuMisses", 0), m.get("cpuLost", 0))) if budgeted else 0
	var plain_pot: bool = chosen.get("pots", false) and chosen.get("pocket") != null and not chosen.has("contact") and not chosen.has("rail")
	var used: int = m.get("cpuMisses", 0)
	var my_sc := float(m.get("scores", {}).get(m.turn, 0)) if m.get("scores") is Dictionary else 0.0
	var them_turn := "human" if m.turn == "cpu" else "cpu"
	var them_sc := float(m.get("scores", {}).get(them_turn, 0)) if m.get("scores") is Dictionary else 0.0
	var snk_lead := my_sc - them_sc
	var snk_lead_ok: bool = m.game != "snooker" or (snk_lead > 0.0 and snk_lead >= maxf(15.0, maxf(my_sc, them_sc) * 0.25))
	var give_chance: bool = budgeted and spare > 0 and plain_pot and snk_lead_ok and not chosen.get("wins", false) and not chosen.get("secures", false) and rng.call() < minf(.25, float(spare) / maxf(8.0, pots_left(state, m)))
	var bank: bool = chosen.has("rail") and not chosen.has("contact")
	var accuracy := (.5 if pro else (.35 if medium else .2)) if bank else (.85 if pro else (.65 if medium else .35))
	# a self-snooker frame counts the tables it really lost too (its self-snookers spend no misses: second review F52-1)
	var used_s: int = maxi(used, int(m.get("cpuLost", 0))) if str(m.get("proFlaw", "")) == "hook" else used
	var left := maxi(0, budget - used_s) if m.game == "snooker" else spare
	var d: float = chosen.get("diff", 0.0)
	var natural: bool = budgeted and not give_chance and plain_pot and not chosen.get("wins", false) and not chosen.get("secures", false) and left > 0 and (m.game != "snooker" or d > 0.45) and rng.call() < .55 * pow(d, 1.6)
	var clean: bool = decides != "" or (not (give_chance or natural) if budgeted else rng.call() < accuracy * (1 - (.55 if pro else (.6 if medium else .7)) * pow(d, 1.4)))
	var shot: Dictionary = chosen.merged({"checked": checked}, true)
	if clean or not chosen.get("pots", false):
		return shot
	# a frame where the chance comes as a positional error: the ball still goes in, the white stops snookered or
	# hidden from its next ball. It keeps the table, so it spends no chance (one is counted when the table really
	# passes: cpuLost); at most HOOK_MAX a frame, then the frame's chances come as misses (review R52-1)
	if give_chance and m.game == "snooker" and str(m.get("proFlaw", "")) == "hook" and decides == "" and int(m.get("cpuHooks", 0)) < HOOK_MAX:
		var hook = await _self_hook(state, m, chosen, ranked)
		if hook != null:
			return hook.merged({"checked": checked, "planHook": true}, true)
	# Occasional realistic AI scratch (~1 in 10 eligible matches when an in-off exists, capped at 1 per match).
	var scratch_chance: float = 0.22 if pro else (0.28 if medium else 0.32)
	if not m.get("watch", false) and not m.get("breaking", false) and not m.get("cpuScratched", false) and not chosen.get("wins", false) and not chosen.get("secures", false) and decides == "" and chosen.get("ball") != null and rng.call() < scratch_chance:
		var inoff = await _find_natural_inoff(state, m, chosen)
		if inoff != null:
			return inoff.merged({"checked": checked, "cpuScratch": true}, true)
	var dir := -1.0 if rng.call() < .5 else 1.0
	if not budgeted:
		for off in [.45, .7, 1, 1.4, 2, 2.8, 3.8, 5]:
			for sgn in [dir, -dir]:
				var try_shot: Dictionary = chosen.merged({"angle": chosen.angle + sgn * off * (1.0 if pro else (1.3 if medium else 1.6))}, true)
				await _maybe_yield()
				var res := _simulate(state, try_shot)
				var first = _first_contact(res)
				if not res.events.any(func(e): return e.type == "pot") and not res.events.any(func(e): return e.type == "scratch") and first != null and Guide._has(first, int(chosen.ball)):
					var verdict := Rules.resolve_shot(m, state.objects, res)
					if not verdict.get("foul"):
						# offAim: an Easy/Medium miss on purpose, by this many degrees (read by the planner reports only)
						return try_shot.merged({"checked": checked, "offAim": sgn * off * (1.0 if pro else (1.3 if medium else 1.6))}, true)
		# Never return an unchecked angle offset that could commit an illegal foul.
		return shot
	var jaws = _pk(int(chosen.pocket)) if chosen.get("pocket") != null and not bank else null
	var R: float = Phys.R
	var attempt := func(off: float) -> Dictionary:
		var t: Dictionary = chosen.merged({"angle": chosen.angle + off}, true)
		var res := _simulate(state, t)
		var first = _first_contact(res)
		var rattled: bool = jaws != null and res.events.any(func(e): return e.type == "rail" and int(e.ball) == int(chosen.ball) and sqrt((e.x - jaws.x) ** 2 + (e.y - jaws.y) ** 2) <= 3.5 * R)
		var legal_miss: bool = not res.events.any(func(e): return e.type == "scratch") and first != null and Guide._has(first, int(chosen.ball))
		if legal_miss and not res.events.any(func(e): return e.type == "pot"):
			var fv = Rules.resolve_shot(m, state.objects, res).get("foul")
			legal_miss = fv == null or str(fv) == ""
		return {"t": t, "rattled": rattled, "potted": res.events.any(func(e): return e.type == "pot"), "ok": legal_miss}
	for sgn in [dir, -dir]:
		var lo := 0.0
		var hi = null
		for off in [.1, .2, .35, .5, .7, 1, 1.4, 2, 2.8, 3.8, 5]:
			await _maybe_yield()
			var a: Dictionary = attempt.call(sgn * off)
			if a.potted:
				lo = off
				continue
			hi = float(off)
			break
		if hi == null:
			continue
		for n in 7:
			await _maybe_yield()
			var mid: float = (lo + hi) / 2
			var a: Dictionary = attempt.call(sgn * mid)
			if a.potted:
				lo = mid
			else:
				hi = mid
		await _maybe_yield()
		var a2: Dictionary = attempt.call(sgn * hi)
		for k in [1.15, 1.3, 1.5, 1.75, 2]:
			if not a2.potted and a2.ok:
				break
			await _maybe_yield()
			a2 = attempt.call(sgn * hi * k)
		if a2.potted or not a2.ok:
			continue
		var miss: Dictionary = a2.t.merged({"checked": checked, "planMiss": budgeted, "missBy": hi}, true)
		if jaws == null:
			return miss
		if a2.rattled:
			return miss.merged({"nearPocket": 0.0}, true)
		await _maybe_yield()
		var path := _simulate(state, a2.t, true)
		var near := INF
		var k := Guide.frame_ids(path).find(int(chosen.ball))
		if k >= 0:
			for fi in Guide.frame_count(path):
				var b := Guide.frame_ball(path, fi, k)
				near = minf(near, sqrt((b[0] - jaws.x) ** 2 + (b[1] - jaws.y) ** 2))
		if near <= 3.2 * R:
			return miss.merged({"nearPocket": near / R}, true)
	return shot

## Finds a realistic accidental in-off scratch off the legal object ball without illegally potting the 8-ball.
func _find_natural_inoff(state: Dictionary, m: Dictionary, chosen: Dictionary):
	var base_pw := float(chosen.get("power", 40.0))
	var base_ang := float(chosen.get("angle", 0.0))
	var target_id := int(chosen.get("ball", -1))
	for da in [0.0, 0.7, -0.7, 1.5, -1.5, 2.5, -2.5, 3.5, -3.5]:
		for pm in [1.0, 1.18, 0.85]:
			for tp in [0.0, 0.8, -0.5]:
				var t: Dictionary = chosen.merged({"angle": base_ang + da, "power": clampf(base_pw * pm, 16.0, 92.0), "top": tp, "side": 0.0}, true)
				await _maybe_yield()
				var res := _simulate(state, t)
				var first = _first_contact(res)
				if first == null or not Guide._has(first, target_id):
					continue
				if not res.events.any(func(e): return e.type == "scratch" or (e.type == "pot" and int(e.ball) == 0)):
					continue
				if m.game in ["eight", "uk"] and res.events.any(func(e): return e.type == "pot" and int(e.ball) == 8):
					continue
				var verdict := Rules.resolve_shot(m, state.objects, res)
				if verdict.get("winner") != null:
					continue
				return t
	return null

## What a stroke does to the frame, simulated again with the same physics and referee as the ranking: "wins" (the
## frame is won by a legal stroke), "secures" (snooker: a clean pot that leaves the opponent behind by more than is
## on the table), or "".
func _decides(state: Dictionary, m: Dictionary, c: Dictionary) -> String:
	var me: String = "human" if m.turn == "human" else "cpu"
	var them := "human" if me == "cpu" else "cpu"
	var res := _simulate(state, c)
	var o: Dictionary = Rules.resolve_shot(m, state.objects, res)
	checked += 1
	# a foul never counts: a foul on the last black still ends the frame for the higher score, but the computer
	# never fouls on purpose (user 2026-12-11; review R17-O1)
	if o.get("foul") != null:
		return ""
	if o.get("winner") == me:
		return "wins"
	if m.game != "snooker" or not (o.get("scores") is Dictionary):
		return ""
	var my0: float = m.get("scores", {}).get(me, 0)
	var my1: float = o.scores.get(me, 0)
	if my1 > my0 and my1 - float(o.scores.get(them, 0)) > points_on_table(res.end, o.get("phase") == "colour", o.get("respot", [])):
		return "secures"
	return ""

## Professional's deciding stroke: the chosen stroke if it still wins the frame when simulated again, else the best
## ranked stroke that does; failing a win, the same for a stroke that secures the frame. A ranked stroke's own flags
## are only a claim: each is checked again before it is played. Otherwise the chosen stroke, unchanged.
## Each check is one simulation with a look at the clock before it, like the rest of the search.
func _keep_decider(state: Dictionary, m: Dictionary, chosen: Dictionary, ranked: Array) -> Dictionary:
	for kind in ["wins", "secures"]:
		# only what the ranking itself treats as deciding: a pot aimed at (an unaimed pool win by luck is ranked low on
		# purpose and stays a normal choice; snooker ranks any frame win high), never a foul (review R17-F1/F2)
		var claims := ranked.filter(func(c): return c.get(kind, false) and not c.get("foul", false) and (c.get("aimed", false) or (kind == "wins" and m.game == "snooker")))
		if claims.is_empty():
			continue
		var mine: Array = [chosen] if chosen.get("aimed", false) or (kind == "wins" and m.game == "snooker") else []
		for c in mine + claims:
			await _maybe_yield()
			if _decides(state, m, c) == kind:
				return c.merged({"wins": kind == "wins", "secures": kind == "secures", "pots": true, "decider": kind}, true)
	if chosen.get("wins", false) or chosen.get("secures", false):
		# its own claim did not hold up: it is played as what it is, and nothing below treats it as deciding
		await _maybe_yield()
		var k := _decides(state, m, chosen)
		return chosen.merged({"wins": k == "wins", "secures": k == "secures"}, true)
	return chosen

## Snooker Professional's positional error: a stroke that pots the chosen ball (or, failing that, another pot it
## had ranked) legally, keeps the table and leaves the white snookered on every ball it may play next, or else with
## no pot on any of them, or else hidden from the ball it meant to play next (the easiest pot its planned stroke
## leaves: it has to take another ball or play safe). Strokes are tried closest to the one it meant to play first;
## a real snooker wins over a no-pot leave, which wins over hiding from the next ball. null when none is found in
## HOOK_TRIES sims.
const HOOK_TRIES := 30
const HOOK_MAX := 2
const HOOK_PACE := 25.0   # a misjudged pace, not a different shot
func _self_hook(state: Dictionary, m: Dictionary, chosen: Dictionary, ranked: Array):
	var me: String = "human" if m.turn == "human" else "cpu"
	var tries := []
	var pw0 := float(chosen.get("power", 30.0))
	var tp0 := float(chosen.get("top", 0.0))
	for pw in [pw0, 15.0, 22.0, 30.0, 40.0, 52.0, 68.0]:
		for tp in [tp0, -.8, 0.0, .8]:
			if absf(pw - pw0) <= HOOK_PACE:
				tries.append(chosen.merged({"power": pw, "top": tp, "side": 0.0}, true))
	# a small misjudgement of pace or spin first, not a smash (review R52-3)
	tries.sort_custom(func(a, b): return absf(float(a.power) - pw0) / 10.0 + absf(float(a.top) - tp0) < absf(float(b.power) - pw0) / 10.0 + absf(float(b.top) - tp0))
	for c in ranked:
		if c.get("aimed", false) and c.get("pots", false) and not c.get("foul", false) and not c.get("wins", false) and not c.get("secures", false) and c.get("ball") != chosen.get("ball") and absf(float(c.power) - pw0) <= HOOK_PACE \
				and not (m.get("realPots", false) and unreal(state, c) > .5):   # no pot a person would not play (review R53-3)
			tries.append(c)
	var seen := {}
	var n := 0
	var no_pot = null
	var hidden = null
	var next_id := -1   # the ball the planned stroke leaves easiest
	var planned := _simulate(state, chosen)
	checked += 1
	if planned.end[0].get("active", true) != false:
		var po: Dictionary = Rules.resolve_shot(m, state.objects, planned)
		var pobjs: Array = planned.end.slice(1)
		if po.get("respot", []).size() > 0:
			Rules.respot_colours(pobjs, po.respot, planned.end[0])
		pobjs = pobjs.filter(func(b): return b.get("active", true) != false)
		var pafter := {"cue": planned.end[0], "objects": pobjs}
		var easiest := INF
		for c in shot_seeds(pafter, Rules.legal_targets(po, pobjs), false):
			var dd := _shot_difficulty(pafter, c) + float(c.distance) / (Phys.W * 4.0)
			if dd < easiest:
				easiest = dd
				next_id = int(c.ball)
	for t in tries:
		var key := "%s|%.2f|%.0f|%.1f|%.1f" % [t.get("ball"), float(t.angle), float(t.power), float(t.get("top", 0.0)), float(t.get("side", 0.0))]
		if seen.has(key):
			continue
		seen[key] = true
		n += 1
		if n > HOOK_TRIES:
			break
		await _maybe_yield()
		var res := _simulate(state, t)
		checked += 1
		if res.end[0].get("active", true) == false or not res.events.any(func(e): return e.type == "pot" and int(e.ball) == int(t.get("ball", -1))):
			continue
		var o: Dictionary = Rules.resolve_shot(m, state.objects, res)
		if o.get("foul") != null or o.get("winner") != null or o.get("turn") != me:
			continue
		var objs: Array = res.end.slice(1)
		if o.get("respot", []).size() > 0:
			Rules.respot_colours(objs, o.respot, res.end[0])   # a potted colour comes back to its spot first
		objs = objs.filter(func(b): return b.get("active", true) != false)
		var ids: Array = Rules.legal_targets(o, objs)
		if ids.is_empty():
			continue
		if Rules.blocked(res.end[0], objs, ids):
			return t.merged({"hookKind": "snookered"}, true)
		if no_pot != null:
			continue
		if shot_seeds({"cue": res.end[0], "objects": objs}, ids, false).is_empty():
			no_pot = t.merged({"hookKind": "no_pot"}, true)
		elif hidden == null and next_id in ids and Rules.blocked(res.end[0], objs, [next_id]):
			hidden = t.merged({"hookKind": "hidden", "hiddenFrom": next_id}, true)
	return no_pot if no_pot != null else hidden

## A legal miss of the chosen pot that leaves the table to the opponent: under-hit (short) or a clearer miss of the
## pocket (wide). null when no such shot is found (the caller falls back to the jaw near-miss).
func _varied_miss(state: Dictionary, m: Dictionary, chosen: Dictionary, short: bool, dir: float):
	var me: String = "human" if m.turn == "human" else "cpu"
	var tries := []
	if short:
		for f in [.5, .42, .35, .29, .24, .6]:
			tries.append(chosen.merged({"power": maxf(6.0, chosen.power * f), "top": 0.0}, true))
	else:
		var base: float = 1.4 + rng.call() * 1.4
		for k in [1.0, 1.3, 1.7, .8, 2.2]:
			for sgn in [dir, -dir]:
				tries.append(chosen.merged({"angle": chosen.angle + sgn * base * k}, true))
	for t in tries:
		var res := _simulate(state, t)
		var first = _first_contact(res)
		if first == null or not Guide._has(first, int(chosen.ball)):
			continue
		if res.events.any(func(e): return e.type == "pot" or e.type == "scratch"):
			continue
		var o: Dictionary = Rules.resolve_shot(m, state.objects, res)
		if o.get("foul") == null and o.get("winner") == null and o.get("turn") != me:
			return t.merged({"missKind": "short" if short else "wide"}, true)
	return null

## Where to put the cue ball with ball in hand, then the shot: same as computerShot().
func computer_shot(state: Dictionary, m: Dictionary) -> Dictionary:
	_busy = 0
	_slice = Time.get_ticks_msec()
	var R: float = Phys.R
	var W: float = Phys.W
	var H: float = Phys.H
	var cue = null
	if m.game == "snooker" and m.get("breaking", false) and m.get("ballInHand", false):
		var spot := {"x": 62.0, "y": 110.0, "id": 0}
		if Rules.in_d(spot) and state.objects.all(func(b): return b.get("active", true) == false or _dist(spot, b) > 2 * R + 1):
			var bo: Dictionary = await choose_shot(state.merged({"cue": spot}, true), m)
			return bo.merged({"cue": spot}, true)
	if m.get("ballInHand", false):
		var best := INF
		var fallback = null
		var near := INF
		var pref: Dictionary = {"x": W * .18, "y": H / 2} if m.get("placement") == "head" else state.cue
		var xs := []
		var ys := []
		if m.game == "snooker":
			var x := 45.0
			while x <= 73.6:
				xs.append(x)
				x += 4.5
			var y: float = H / 2 - 28.5
			while y <= H / 2 + 28.5:
				ys.append(y)
				y += 4.5
		else:
			var x := 14.0
			while x < W - 10:
				xs.append(x)
				x += 16
			var y := 14.0
			while y < H - 10:
				ys.append(y)
				y += 16
		var ids: Array = Rules.legal_targets(m, state.objects)
		for y in ys:
			for x in xs:
				var point := {"x": x, "y": y, "id": 0}
				if m.game == "snooker" and not Rules.in_d(point):
					continue
				if m.get("placement") == "head" and x > W / 4:
					continue
				if state.objects.any(func(b): return b.get("active", true) != false and _dist(point, b) < 2 * R + 1):
					continue
				var d0 := _dist(point, pref)
				if d0 < near:
					near = d0
					fallback = point
				var seeds := shot_seeds(state.merged({"cue": point}, true), ids)
				var value: float = seeds[0].distance if seeds.size() else INF
				if value < best:
					best = value
					cue = point
		if cue == null:
			cue = fallback
		if cue != null:
			state = state.merged({"cue": cue}, true)
	var out: Dictionary = await choose_shot(state, m)
	if cue != null:
		out.cue = cue
	return out

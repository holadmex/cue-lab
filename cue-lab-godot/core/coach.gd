extends RefCounted
class_name Coach
## COACH: suggests a human, repeatable shot for the player's turn, using the real physics and rules.
## Line-for-line port of cue-lab-coach dist/coach.mjs (coachPlan, findKick), including the 10 Dec 2026 review fixes.
## Realism rules (user, 9 Dec 2026): no cuts over 60°, moderate power, modest spin, simple position play,
## and every suggestion is re-tested with small aim, power and spin mistakes before it is shown.
## Runs on the main thread in time slices like Planner (slice_ms of work, then a frame), so the clock and aiming
## never wait for it. Call with await: var plan = await Coach.new().plan(state, match).
## state = {game, cue, objects, lesson?, ask?}; match may be null (free practice).

## One spin axis of the player's against COACH's: close (0.3) and in the same word the card used ("low", "high" or
## the middle, 0.15 either side). A target of -0.2 is "low", so a centred white no longer ticks as matching it
## (phone 2026-12-19, F3: the card said "Hit the white low" while SPIN showed ✓ on centre).
static func spin_axis_ok(have: float, want: float) -> bool:
	return absf(have - want) <= 0.3 and _spin_band(have) == _spin_band(want)

static func _spin_band(v: float) -> int:
	return -1 if v < -0.15 else (1 if v > 0.15 else 0)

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
## Clearance planning (user 2026-12-15: clear the table first ball to last, break clusters, no balls left behind).
## Off = the old one-ball-ahead scoring, for A/B runs (tests/coach_runout runout=0).
var runout := true
var closed: Array = []   # pots whose straight line looks blocked by geometry (checked by simulation when the leave is poor)
var _polish := true            # this plan is the polish pass (the quick plan the player waits for is not)
var _swept_all := false        # this plan's step 3 swept every legal ball
var sweep_on := true           # step 3 of plan(): try real shots when the line checks find no good pot
const SWEEP_STEP := 1.0        # degrees between tried shots
const SWEEP_MIN_RUN := 2       # a pot must work for 2 shots in a row (a 1 degree window): a shot a player can aim
const SWEEP_KEEP := 3
var _sweep_sims := 0
var w_p := .06   # potting a problem ball while it can be potted
var w_o := .05   # each extra ball to go to from the finish (up to 2)
var w_s := .2    # each ball freed from a cluster
var _scoring_breakouts := false   # _develop is scoring the breakout's strokes (only they carry what freeing is worth)
var break_on := true       # step 1a of plan(): the breakout search (off: for A/B checks, tests/coach_breakout)
var stuck0: Array = []    # my balls no pocket can be reached from even with all my other balls gone (opponent balls or the 8 in the way)
var w_b := .5    # freeing a stuck ball while I still have a ball to pot after it: now or never, it is most of
                 # the difference between clearing and not (scaled by how few are left, and by how often a person frees it)
var problem: Array = []   # my balls that are hard to pot later: one open pocket or less, or touching another ball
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

## How hard a stroke is for a person: tip past a quarter of the ruler, side, and pace past 42 (0 = a plain roll or stun
## at normal pace). _robust replays the finalists as a person plays them (human_errors), and both the quick and the polish
## pass always check the best soft stroke of each pot beside the hard ones (user 2026-12-17: "he can play soft position
## too, there should be a balance ... depending on situations, not a static rule").
const SOFT_EFFORT := .25
static func _effort(t: Dictionary) -> float:
	return .5 * maxf(0, absf(float(t.get("top", 0.0))) - .5) + .6 * absf(float(t.get("side", 0.0))) + maxf(0, (float(t.get("power", 0.0)) - 42) / 24.0)

## A person's errors on a stroke, the one model COACH judges position by: the pull-back pace off by 4% (7% at full pace,
## a long drag is harder to stop on the mark); the spin dot 0.18 cm off the spot meant (it stops at the panel's edge, so
## a full-ruler stroke is exact on that side: the game has no miscue), side 0.15 cm. A stroke whose leave only works
## at its exact pace or spin loses here; a soft stroke whose leave holds up wins.
static func human_spread(t: Dictionary) -> Vector3:
	return Vector3(.04 + .03 * clampf((float(t.get("power", 0.0)) - 42) / 24.0, 0, 1), .18, .15)

## The replays _robust plays for a stroke: each error alone, and pace with tip together (the usual human pair).
## [pace factor, tip offset, side offset]; side only for a stroke with side.
static func human_errors(t: Dictionary) -> Array:
	var e := human_spread(t)
	var out := [[1 + e.x, 0, 0], [1 - e.x, 0, 0], [1, e.y, 0], [1, -e.y, 0],
		[1 + .7 * e.x, .7 * e.y, 0], [1 - .7 * e.x, -.7 * e.y, 0], [1 + .7 * e.x, -.7 * e.y, 0], [1 - .7 * e.x, .7 * e.y, 0]]
	if float(t.get("side", 0.0)) != 0.0:
		out.append_array([[1, 0, e.z], [1, 0, -e.z]])
	return out

## Position played off another ball (user 2026-12-17: "no sign of professional skill"): after the first contact the
## white runs into one of the balls it must play next (in 8-ball also the 8). Where it ends is luck, and a knocked black
## can drop: a professional plays the white round them, so such a leave keeps only KISS_KEEP of its ease. Pool only.
## The ball the white hits first (and `pot`) do not count: a double kiss on it is not running into the next ball.
const KISS_KEEP := .35
static func _kissed(events: Array, pot: int, ids: Array, game: String, start: Array = [], end: Array = []) -> bool:
	var first := -1
	for e in events:
		if e.type != "contact" or not (0 in e.balls):
			continue
		var o := _other(e)
		if first < 0:
			first = o
			continue
		if o != pot and o != first and (ids.any(func(v): return int(v) == o) or (game != "nine" and o == 8)) and _knocked(o, start, end):
			return true
	return false

## A touch is not a knock (review R19b, rack 9 of coach_clearance): with the table before and after, the ball counts
## only when it went in or moved more than KISS_MOVE; without them every touch counts.
const KISS_MOVE := 6.0
static func _knocked(id: int, start: Array, end: Array) -> bool:
	if start.is_empty() or end.is_empty():
		return true
	var a = null
	var b = null
	for o in start:
		if int(o.id) == id:
			a = o
	for o in end:
		if int(o.id) == id:
			b = o
	if a == null or b == null:
		return true
	if b.get("active", true) == false:
		return true
	return Vector2(float(b.x) - float(a.x), float(b.y) - float(a.y)).length() > KISS_MOVE

static func _kiss_keep(events: Array, pot: int, ids: Array, game: String, split: float, start: Array = [], end: Array = []) -> float:
	if game == "snooker":
		return 1.0
	return KISS_KEEP if _kissed(events, pot, [] if split > 0 else ids, game, start, end) else 1.0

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
	var min_uy := 0.25 if L < 8.0 * R else 0.55
	if (p == 1 or p == 4) and absf(uy) < min_uy:
		return null # middle pockets only accept balls coming in fairly straight (relaxed up close)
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
# The object ball's run to the pocket: D2_WEIGHT for the player's own next shot (a long pot is position a player
# misses), OPP_D2_WEIGHT for what a safety or kick leaves the computer opponent, who pots the long ones well (with
# .35 there, safeties left long pots the hard computer made: coach_safety, 2026-12-17).
const D2_WEIGHT := .35
const OPP_D2_WEIGHT := .15
func _ease(cue: Dictionary, ids: Array, balls: Array, snk: bool, only = null, opp := false) -> Dictionary:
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
			if g == null or not g.open or g.cut > (_cut_limit(g.d2) if opp else MAX_CUT):
				continue
			# the object ball's run to the pocket counts as a professional counts it (user 2026-12-17): any error grows
			# with it, so a short pot beats one the length of the table (it weighed only 0.15 before)
			var e: float = rf * (1 - g.cut / 70.0) * (1 - .5 * minf(1, maxf(0, g.d1 - 8 * R) / near)) * (1 - (.15 if snk else (OPP_D2_WEIGHT if opp else D2_WEIGHT)) * minf(1, g.d2 / W)) * (.5 if g.d1 < 2.6 * R else 1.0)
			if snk and VALUE.has(int(id)):
				e *= .55 + .45 * VALUE[int(id)] / 7.0
			if e > best:
				best = e
				info = {"id": int(id), "pocket": p}
	return {"e": best, "info": info}

## Balls of mine that will be hard to pot later: an open path to one pocket or none, or touching another ball.
## Potting them while it is possible keeps the clearance alive (easy balls are kept for later).
func _problem_balls(balls: Array, ids: Array) -> Array:
	var out := []
	for id in ids:
		var b = _find_live(balls, int(id))
		if b == null:
			continue
		var touching := false
		for o in balls:
			if _on(o) and int(o.id) != 0 and int(o.id) != int(id) and _dist(o, b) < 2.3 * R:
				touching = true
				break
		var pockets := 0
		for p in 6:
			if _clear(b, _pt(p), balls, [0, int(id)]):
				pockets += 1
		if touching or pockets <= 1:
			out.append(int(id))
	return out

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
			# the white cannot reach a contact spot behind the cushion (a ball on the rail, played away from it)
			if g.x < R - .5 or g.x > W - R + .5 or g.y < R - .5 or g.y > H - R + .5:
				continue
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

## My balls that stay tied up whatever I pot: only the opponent's balls and the 8 kept on the table (handoff F2: a
## ball my own pots will free is not a cluster to break; one only a breakout can free is).
func _stuck(balls: Array) -> Array:
	var out := []
	var others: Array = balls.filter(func(o): return not (int(o.id) in group))
	for id in group:
		var b = _find_live(balls, int(id))
		if b != null and _tied_up(others + [b], [int(id)]) > 0:
			out.append(int(id))
	return out

## My stuck balls that the 8 alone holds (still tied up with only the 8 beside them): nobody moves the 8 in normal play,
## so such a ball is now or never at any count, not only with BREAK_OPEN balls left (owner's 1.1.3 phone shots,
## 23 Dec 2026: the 14 left last against the 8, "it should have paved way for himself before getting to 14").
var held8: Array = []
var held_eight := true          # (tests: A/B against the old count-only rule)
func _held_by_eight(balls: Array) -> Array:
	var out := []
	var eight = _find_live(balls, 8)
	if not held_eight or eight == null:
		return out
	for id in stuck0:
		var b = _find_live(balls, int(id))
		if b != null and _tied_up([eight, b], [int(id)]) > 0:
			out.append(int(id))
	return out

## At the final pick: a pot that splits a cluster or frees a stuck ball earns it only with a next ball to play (leave
## over .3); freeing counts as the replays scaled it (_robust).
func _pick_bonus(c: Dictionary, e: float) -> float:
	return (float(c.get("split", 0)) + float(c.get("freed", 0.0))) if e > .3 else 0.0

## My balls on the table that are not stuck (the ones a breakout can come back to).
func _open_mine(balls: Array) -> int:
	var n := 0
	for b in balls:
		if _on(b) and int(b.id) in group and not (int(b.id) in stuck0):
			n += 1
	return n

## The groups are mine and the opponent's (not an open table, not a free table): a ball freed now stays mine.
func _groups_decided() -> bool:
	return M != null and M.get("groups") is Dictionary and M.groups.get(me) != null

## How much a stroke's table is worth for the stuck balls it frees: more the fewer other balls I have left to pot
## (the breakout needs a ball to come back to: with two or fewer it is now or never; with more, the opponent's balls
## may yet be moved off its lines in normal play).
func _freed_value(end: Array) -> float:
	if stuck0.is_empty():
		return 0.0
	var still := _stuck(end)
	var freed := stuck0.filter(func(id): return not (id in still)).size()
	if freed == 0:
		return 0.0
	var open_left := _open_mine(end)
	var urgent: bool = open_left <= 2 or held8.any(func(id): return not (id in still))
	return w_b * freed * (1.0 if urgent else .4)

# ---------- simulation ----------
## The most simulations between two looks at the clock (a frame can only be given back at a look).
var sims_between_checks := 0
var _sims_at_check := 0
func _yield() -> void:
	sims_between_checks = maxi(sims_between_checks, sims - _sims_at_check)
	_sims_at_check = sims
	if slice_ms > 0 and Time.get_ticks_msec() - _slice >= slice_ms:
		await Engine.get_main_loop().process_frame
		_slice = Time.get_ticks_msec()

## Full simulations repeat within one plan (a candidate is simulated while developing it, again when its leave is
## verified, when the pot plan is picked and in the over-pull check): one table per plan, keyed by the stroke.
## Callers change the returned balls (respotting), so each hit gets its own copy.
var _full_cache := {}
## The quick plan's strokes of this same table (coach_ai hands them to the polish pass): every stroke the quick pass
## simulated is answered from them, the polish pass simulates only what is new (Fable review R19-2: the polished plan
## re-ran the whole quick pass and was cut off on phones). Strokes only: the same table and match, or it stays empty.
var warm_full := {}
var prof := {}
var break_log := []   # diagnostics: the breakout strokes developed in the last plan (tests/coach_breakout)
var break_gate := false   # this plan searches for a breakout (logged; the card waits for any fine plan, coach_ai fine_wait_over)
var pick_log := []   # diagnostics: the pot plans compared at the final pick [id, pocket, rate, leave, quality]
var use_cache := true   # tests: false to compare against uncached planning
## Follow-up checks are the costliest part of a plan (snooker: ~60 % of 1,000-1,800 simulations, 10-18 s on a
## desktop). They get a fixed budget of simulations per plan (not milliseconds, so every phone plans the same);
## past it a leave is judged by the geometric ease the Coach used before the checks existed.
var leave_seeds := 6
var leave_budget := 150
const SAFETY_CHECKS := 12   # safeties checked with real physics against every reply pot
## The pick's re-checks of estimated leaves, past leave_budget: three full runs (leave_seeds x 3 strokes x 5 simulations
## each), as many as it made before (one run cut the second colour's check: snooker_scoring). With other seeds it
## follows them (Fable review R20-S1).
func recheck_sims() -> int:
	return leave_seeds * 15 * 3
const REPLY_BUDGET := 600  # sims for those reply checks in one plan (phones: the screen keeps moving)
var _reply_sims := 0
var _reply_truncated := false
var _leave_sims := 0
var _leave_cache := {}

## A stroke into a ball the white touches: a push stroke in snooker, a foul (Rules of Snooker, touching ball;
## the white may only be played away). COACH never plans one (it suggested one as a "safety", 2026-12-16).
static func push_stroke(game: String, cue: Dictionary, objects: Array, angle: float) -> bool:
	return game == "snooker" and Rules.push_into(objects, cue, angle) != null   # the referee's own test (a foul)

func _sim(c: Dictionary, until = null) -> Dictionary:
	if stop:
		return {"events": [], "end": [{"id": 0, "x": S.cue.x, "y": S.cue.y, "active": false}]}
	if push_stroke(S.get("game", "eight"), S.cue, S.objects, float(c.get("angle", 0.0))):
		var end := [{"id": 0, "x": S.cue.x, "y": S.cue.y, "active": false}]   # counted as a foul like a lost white
		for b in S.objects:
			end.append(b.duplicate())
		return {"events": [{"type": "scratch", "ball": 0, "t": 0.0}], "end": end, "duration": 0.0, "startCue": S.cue, "angle": c.get("angle", 0.0)}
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

## The white touched no cushion at all and no second ball after its first contact (its end point then shows what the spin
## and pace did along the line).
static func _white_clean(events: Array) -> bool:
	var hit := false
	for e in events:
		var t: String = str(e.get("type", ""))
		if t == "contact" and 0 in [int(e.get("ball", -1)), int(e.get("ball2", -1))] + Array(e.get("balls", [])):
			if hit:
				return false
			hit = true
		elif t == "rail" and int(e.get("ball", -1)) == 0:   # before the contact too: a kick, not a straight line
			return false
		elif t == "scratch":
			return false
	return hit

# Quick pot test for a candidate t = {hit (ball the white strikes), pot (ball that drops), pocket, mode}.
# Stops when the potted ball drops, or when it hits a cushion away from the pockets (a bank may use one).
func _quick(c: Dictionary, t: Dictionary) -> bool:
	prof["quick"] = prof.get("quick", 0) + 1
	if t.get("full_check", false):   # a line that only looks blocked: the early-stopping check would call it a miss
		return _judge(await _full(c), t) != null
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
		var left: Array = _objects_of(r.end).filter(func(b): return _on(b)).map(func(b): return int(b.id))
		# a free 9-ball table plays position the way its route is numbered and checked: the lowest next, the 9 last
		# (review R19b: the plan set up the 9 while the route went on to the 6)
		if S.get("game", "eight") == "nine" and left.size():
			left = [left.min()]
		return {"next": left, "win": false}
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

## The aim window of a pot at one plain stroke. When that stroke fails (UK last red, user 2026-12-16: at power 40 the
## white followed the red in, so a real pot was dropped and COACH played a poor safety) a few other strokes are tried
## before the pot is given up: a softer screw, a firmer follow, a soft roll and a firm screw.
const WINDOW_FALLBACK := [[28.0, -.5], [55.0, .4], [22.0, 0.0], [62.0, -.6]]
func _window_of(c: Dictionary, K: int, step: float, power: float):
	for sh in [[power, 0.0]] + WINDOW_FALLBACK:
		var ok := []
		for k in range(-K, K + 1):
			var a: float = c.aim + k * step
			if await _quick({"angle": a, "power": sh[0], "top": sh[1], "side": 0.0}, c):
				ok.append(a)
		if ok.size():
			return c.merged({"aim": (ok[0] + ok[-1]) / 2, "width": ok[-1] - ok[0] + step}, true)
	return null

## _window_of with the full simulation, judged by the rules: for a line that only looks blocked the object ball may
## brush the ball beside it and still drop, which the early-stopping quick check counts as a miss.
func _window_full(c: Dictionary, K: int, step: float):
	for sh in [[40.0, 0.0], [50.0, .4], [30.0, -.5]]:
		var ok := []
		for k in range(-K, K + 1):
			var a: float = c.aim + k * step
			if _judge(await _full({"angle": a, "power": sh[0], "top": sh[1], "side": 0.0}), c) != null:
				ok.append(a)
		if ok.size():
			return c.merged({"aim": (ok[0] + ok[-1]) / 2, "width": ok[-1] - ok[0] + step}, true)
	return null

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
		best = _leave_estimate(c, balls, m)
	else:
		# the run stops at the budget (round 20: it was checked only before a run, and plans ran 264-281 for 150)
		best = await _verified_leave_run(c, balls, m, -1, leave_budget - _leave_sims)
		if best.get("cut", false) and best.info == null:
			best = _leave_estimate(c, balls, m)   # cut short before any stroke potted: no proof of a hooked leave
	# Hooked (no straight line to any ball on): a lucky cushion pot from there is no position, so it stays below the
	# .3 that makes _pot_plan look at other paces (hooked-leave replays 2026-12-15).
	var on_ids: Array = Rules.legal_targets(m, balls)
	if on_ids.size() and Rules.blocked(c, balls, on_ids):
		best.e = minf(float(best.e), .25)
		best.hooked = true
	if not stop:
		_leave_cache[lk] = best.duplicate(true)
	return best

## Past the follow-up budget a leave is judged by the geometric ease the Coach used before the checks existed.
func _leave_estimate(c: Dictionary, balls: Array, m: Dictionary) -> Dictionary:
	var ids: Array = Rules.legal_targets(m, balls)
	var g: Dictionary = _ease(c, ids, balls, snooker) if ids.size() else {"e": 0.0, "info": null}
	return {"e": (.55 + .45 * float(g.e)) if ids.size() and float(g.e) > 0.0 else 0.0, "info": g.get("info"), "estimated": true}   # no open pot = hooked, as verified

## Every leave and reply check (a leave's next shot and its nearby aims, the opponent's reply pots) goes through here,
## so the budgets and prof count the same simulations (round 20: prof.leave counted only the leave strokes, 72 shown
## for 264 run). reply: the safety checks' own budget (REPLY_BUDGET) instead of the follow-up budget. The route checks
## from later layouts (_sim_from) have their own ROUTE_BUDGET and are not counted here.
func _follow_sim(opts: Dictionary, reply: bool) -> Dictionary:
	if stop:
		return {"end": [opts.cue] + opts.objects, "events": [], "distance": 0.0}
	var r: Dictionary = sim.simulate(opts) if sim != null else Phys.simulate(opts)
	sims += 1
	if reply:
		_reply_sims += 1
		prof["reply"] = prof.get("reply", 0) + 1
	else:
		_leave_sims += 1
		prof["leave"] = prof.get("leave", 0) + 1
	await _yield()   # every simulation: the clock is checked (it waited 12, 2026-12-16)
	return r

## Does the opponent have a pot from this safety's leave? Every direct pot they could try (including lines the
## geometry calls blocked, which a fraction of aim may still clear), with real physics at three aims and two paces.
## 0 when none drops; else .55 + .45 * the share of those strokes that pot cleanly (the same scale as a verified leave).
func _reply_pot(c: Dictionary, balls: Array, m: Dictionary, abort_above := 1.0, max_sims := -1) -> float:
	_reply_truncated = false
	var ids: Array = Rules.legal_targets(m, balls)
	var state := {"game": S.game, "cue": c, "objects": balls}
	var best := 0.0
	var used := 0
	var direct_cands := []
	for id in ids:
		var b = _find_live(balls, int(id))
		if b == null:
			continue
		for p in 6:
			var g = _geom(c, b, p, balls)
			if g == null or g.cut > _cut_limit(g.d2) or (not g.open and not _clear(b, _pt(p), balls, [0, int(b.id)])):
				continue
			var ease_rank: float = (1.0 - g.cut / 80.0) * (1.0 - minf(0.5, (g.d1 + g.d2) / (W * 2.5)))
			direct_cands.append({"b": b, "g": g, "rank": ease_rank})
	direct_cands.sort_custom(func(x, y): return float(x.rank) > float(y.rank))
	for dc in direct_cands:
		var b: Dictionary = dc.b
		var g: Dictionary = dc.g
		var ok := 0
		var n := 0
		for pw in [32.0, 48.0]:
			for da in [0.0, -.3, .3]:
				if stop:
					return best
				var opts := state.merged({"angle": g.aim + da, "power": pw, "top": 0.0, "side": 0.0, "record": false}, true)
				if push_stroke(state.game, state.cue, balls, opts.angle):
					continue
				var r: Dictionary = await _follow_sim(opts, true)
				n += 1
				used += 1
				var v: Dictionary = Rules.resolve_shot(m, balls, r)
				if not v.get("foul") and (v.get("winner") == null or v.winner == m.turn) and r.events.any(func(ev): return ev.type == "pot" and int(ev.ball) == int(b.id)) and _on(r.end[0]):
					ok += 1
				if _reply_sims >= REPLY_BUDGET or (max_sims >= 0 and used >= max_sims):
					_reply_truncated = true
					return best
		if ok > 0:
			best = maxf(best, .55 + .45 * float(ok) / n)
			if best >= abort_above:
				return best
		await _yield()
	# one-cushion banks (handoff review 2026-12-15: a snooker safety rated 0.13 left a bank Coach itself makes at 0.70).
	# A real cushion does not throw like a mirror, so a few aims either side of the mirrored line are tried.
	for id in ids:
		var b = _find_live(balls, int(id))
		if b == null:
			continue
		for p in 6:
			for g in _bank_geom(c, b, p, balls):
				var ok := 0
				var n := 0
				for pw in [40.0, 55.0]:
					for da in [0.0, -.3, .3, -.6, .6]:
						if stop:
							return best
						var opts := state.merged({"angle": g.aim + da, "power": pw, "top": 0.0, "side": 0.0, "record": false}, true)
						if push_stroke(state.game, state.cue, balls, opts.angle):
							continue
						var r: Dictionary = await _follow_sim(opts, true)
						n += 1
						used += 1
						var v: Dictionary = Rules.resolve_shot(m, balls, r)
						if not v.get("foul") and (v.get("winner") == null or v.winner == m.turn) and r.events.any(func(ev): return ev.type == "pot" and int(ev.ball) == int(b.id)) and _on(r.end[0]):
							ok += 1
						if _reply_sims >= REPLY_BUDGET or (max_sims >= 0 and used >= max_sims):
							_reply_truncated = true
							return best
				if ok > 0:
					best = maxf(best, .55 + .45 * float(ok) / n)
					if best >= abort_above:
						return best
		await _yield()
	# combinations: their ball on knocks another ball in (any ball in pool when the first contact is legal)
	for id in ids:
		var a = _find_live(balls, int(id))
		if a == null:
			continue
		for b in balls:
			if not _on(b) or int(b.id) == 0 or int(b.id) == int(a.id) or _dist(a, b) > 14 * R:
				continue
			if snooker and not (int(b.id) in ids):
				continue   # snooker: the potted ball must be one they are on
			for p in 6:
				var g = _combo_geom(c, a, b, p, balls)
				if g == null:
					continue
				var ok := 0
				for da in [0.0, -.2, .2]:
					if stop:
						return best
					var opts := state.merged({"angle": g.aim + da, "power": 40.0, "top": 0.0, "side": 0.0, "record": false}, true)
					if push_stroke(state.game, state.cue, balls, opts.angle):
						continue
					var r: Dictionary = await _follow_sim(opts, true)
					used += 1
					var v: Dictionary = Rules.resolve_shot(m, balls, r)
					if not v.get("foul") and (v.get("winner") == null or v.winner == m.turn) and v.get("turn") == m.turn and _on(r.end[0]) and r.events.any(func(ev): return ev.type == "pot" and int(ev.ball) == int(b.id)):
						ok += 1
					if _reply_sims >= REPLY_BUDGET or (max_sims >= 0 and used >= max_sims):
						return best
				if ok > 0:
					best = maxf(best, .55 + .45 * float(ok) / 3.0)
					if best >= abort_above:
						return best
		await _yield()
	return best

## limit: the most simulations this run may use (checked before each one, the nearby aims included); a run stopped
## by it returns cut = true. reply: counted in the safety checks' budget (a leave left to the opponent).
func _verified_leave_run(c: Dictionary, balls: Array, m: Dictionary, max_seeds := -1, limit := -1, reply := false, abort_above := 1.1) -> Dictionary:
	var state := {"game": S.game, "cue": c, "objects": balls}
	var ids: Array = Rules.legal_targets(m, balls)
	var seeds := Planner.shot_seeds(state, ids, true).slice(0, leave_seeds if max_seeds < 0 else max_seeds)
	var best := {"e": 0.0, "info": null}
	var used := 0
	for seed in seeds:
		for shape in [[28.0, 0.0], [43.0, -.35], [58.0, .3]]:
			if stop:
				return best
			var opts := state.merged({"angle": seed.angle, "power": shape[0], "top": shape[1], "side": 0.0, "record": false}, true)
			if push_stroke(S.game, c, balls, seed.angle):
				continue
			if limit >= 0 and used >= limit:
				best.cut = true
				return best
			var result: Dictionary = await _follow_sim(opts, reply)   # up to 15 simulations per seed, a frame between them
			used += 1
			var verdict: Dictionary = Rules.resolve_shot(m, balls, result)
			if verdict.get("foul") or (verdict.get("winner") != null and verdict.winner != m.turn):
				continue
			var made: bool = result.events.any(func(ev): return ev.type == "pot" and int(ev.ball) == int(seed.ball))
			if not made or (verdict.get("winner") == null and verdict.turn != m.turn):
				continue
			var near_ok := 0
			for da in [-.25, .25, -.5, .5]:
				if stop:
					return best
				if limit >= 0 and used >= limit:
					best.cut = true
					return best
				var o2 := opts.merged({"angle": seed.angle + da}, true)
				var r2: Dictionary = await _follow_sim(o2, reply)
				used += 1
				var v2: Dictionary = Rules.resolve_shot(m, balls, r2)
				if not v2.get("foul") and r2.events.any(func(ev): return ev.type == "pot" and int(ev.ball) == int(seed.ball)) and (v2.get("winner") != null or v2.turn == m.turn):
					near_ok += 1
					if near_ok >= 2:
						break
			if near_ok < 2:
				continue
			var remaining := _objects_of(result.end)
			if snooker and verdict.get("respot", []).size() > 0:
				Rules.respot_colours(remaining, verdict.respot, result.end[0])
			var next: Array = Rules.legal_targets(verdict, remaining) if verdict.get("winner") == null else []
			var continuation := 1.0 if verdict.get("winner") == m.turn else float(_ease(result.end[0], next, remaining, snooker).e)
			var quality := .55 + .45 * continuation
			if quality > best.e:
				best = {"e": quality, "info": {"id": seed.ball, "pocket": seed.pocket},
					"stroke": {"angle": seed.angle, "power": shape[0], "top": shape[1], "side": 0.0}}
				if best.e >= abort_above:
					return best
		await _yield()
	return best

static func _is_money_only_for(game_id: String, ids: Array) -> bool:
	if ids.size() != 1:
		return false
	var id := int(ids[0])
	if game_id in ["eight", "uk"]:
		return id == 8
	if game_id == "nine":
		return id == 9
	return game_id == "snooker" and id == 21

func _is_money_only(ids: Array) -> bool:
	return _is_money_only_for(str(S.get("game", "eight")), ids)

# Pace and spin a club player would use, judged by how easy the next shot is; then re-tested with small human mistakes.
func _develop(list: Array, shapes: Array) -> Dictionary:
	var tried := []
	for c in list:
		var made := 0
		var queue: Array = shapes.duplicate()
		var qi := 0
		var rescue := false
		while true:
			if stop:
				return {"tried": tried, "top": []}
			if qi >= queue.size():
				# not one shape worked from the shared aim (a narrow window that moves with pace and spin): try the
				# plain paces again, each with its own aim window, before giving the pot up (user 2026-12-16).
				# Not for a lesson or a question: their shapes are the point (second review R2-9).
				if made == 0 and not rescue and shapes.size() > 1 and lesson == null and ask == null:
					rescue = true
					queue.append_array([[22.0, 0.0], [30.0, 0.0], [40.0, 0.0], [52.0, 0.0], [30.0, -.5], [45.0, .4]])
				else:
					break
			var sh: Array = queue[qi]
			qi += 1
			var power: float = sh[0]
			var top: float = sh[1]
			var side: float = sh[2] if sh.size() > 2 else 0.0
			var tip_len := Vector2(top, side).length()
			if tip_len > 2.0:
				# what the player can set: the ruler runs 2 cm from the centre (review R19b-7)
				top *= 2.0 / tip_len
				side *= 2.0 / tip_len
			var aim: float = c.aim
			var r := await _full({"angle": aim, "power": power, "top": top, "side": side})
			var j = _judge(r, c)
			await _yield()   # judging, the leave and the network each take a while: the screen gets a frame between them
			# Side spin squirts the white and throws the ball off the no-spin line (research: squirt 1–3°, throw up to ~5°):
			# look for this spin's own pot window around the plain aim before giving up on the shape. The rescue shapes too.
			if j == null and (side != 0 or (rescue and qi > shapes.size())):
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
			await _yield()
			var hooked_leave: bool = not j.win and n_ids.size() > 0 and Rules.blocked(cf, end_objs, n_ids)
			var nn: Dictionary = {} if (j.win or hooked_leave) else (_nn_eval(cf, end_objs, n_ids) if n_ids.size() else {})
			await _yield()
			var leave_e: float = 0.0 if hooked_leave else (nx.e if (j.win or nn.is_empty()) else (nx.e * 0.50 + float(nn.get("leave", nx.e)) * 0.50))
			var hook_pen: float = (0.45 if _is_money_only(n_ids) else 0.20) if hooked_leave else 0.0
			# Easy and natural first (user: "easy when it can be, hard only when there is no easy option"): a centre-ball or
			# small-spin shot at a normal pace beats a screw, heavy side or power shot that leaves only a slightly better ball.
			var human := 1.0
			if lesson == null:
				# on the pool ruler (2 cm each way) every spin is in play (user 2026-12-17: every spin, mixed freely, like a
				# professional), each centimetre past a quarter of the ruler a little harder, so the plainer hit still wins
				# when the leaves are close (review R19b-5)
				var tip_cost: float = maxf(0, absf(top) - .3) if snooker else .6 * maxf(0, absf(top) - .5)
				human -= .07 * tip_cost + (.06 if snooker else .04) * absf(side) + .12 * minf(1, maxf(0, power - 42) / 24.0)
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
			var kiss_b = null
			var mode_v: String = str(c.mode)
			if c.mode == "bank":
				var rl = null
				for e in r.events:
					if e.type == "rail" and int(e.ball) == int(c.pot) and not e.jaw:
						rl = e
						break
				var b = _ball_at(int(c.pot))
				obj_path = [{"x": b.x, "y": b.y}, {"x": rl.get("bx", rl.x), "y": rl.get("by", rl.y)} if rl != null else c.rail, _pt(int(c.pocket))]
			elif c.mode == "kiss" or c.mode == "direct":
				# a plain pot whose stroke glances off another ball on the way in is a kiss too, with its own path
				# (first review R49-2: only the sweep's candidates were checked, so the arrow stayed straight)
				var kp = _kiss_path(r.events, c)
				if kp != null:
					obj_path = kp.path
					kiss_b = kp.other
					mode_v = "kiss"
				elif c.mode == "kiss":
					mode_v = "direct"
			elif c.mode == "combo":
				var A = _ball_at(int(c.hit))
				var B = _ball_at(int(c.pot))
				obj_path = [{"x": A.x, "y": A.y}, {"x": B.x, "y": B.y}, _pt(int(c.pocket))]
			var split := (w_s if runout else .16) * clampf(tied0 - _tied_up(r.end, group), -2, 2) if lesson == null and ask == null else 0.0
			if split > 0 and not j.win and leave_e < (.2 if runout else .35):
				split = 0.0 # never split at the cost of the next shot
			var cluster := split   # only a real cluster split earns the "breaks up the bunched balls" tip
			# a kiss on the next ball costs the leave, except a split of my own cluster, which must touch them (it may
			# still not touch the 8) (review R19b-1)
			if not j.win:
				leave_e *= _kiss_keep(r.events, int(c.pot), n_ids, S.get("game", "eight"), cluster, S.objects, r.end)
			# Clearance: pot a problem ball while it can be potted, and finish with more than one ball to go to.
			if runout and lesson == null and ask == null and not j.win:
				if int(c.pot) in problem:
					split += w_p
				var options := 0
				for b in end_objs:
					if not _on(b) or not (int(b.id) in group) or int(b.id) == int(c.pot):
						continue
					for pk in 6:
						var g2 = _geom(cf, b, pk, end_objs)
						if g2 != null and g2.open and g2.cut < 60:
							options += 1
							break
				split += w_o * clampf(options - 1, 0, 2)
			# a stuck ball freed (only a breakout can do it), with a next ball to come back to
			var freed := _freed_value(r.end) if _scoring_breakouts and not j.win and leave_e >= .2 else 0.0
			var tip := "" if j.win else _nn_tip_for(nn, false, cluster)
			made += 1
			tried.append(c.merged({"aim": aim, "power": power, "top": top, "side": side, "finish": {"x": cf.x, "y": cf.y}, "next": nx.info, "next_ids": n_ids, "hooked": hooked_leave, "ease": leave_e, "nn_leave": float(nn.get("leave", leave_e)), "nn_tip": tip, "score": leave_e * human + split + _colour_value(c) + freed - hook_pen, "split": split, "cluster": cluster, "freed": freed, "win": j.win, "objPath": obj_path, "kiss_ball": kiss_b, "mode": mode_v}, true))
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
			var n_ids_rerank: Array = Rules.legal_targets(verdict, remaining)
			var hooked_rerank: bool = bool(follow.get("hooked", false))
			candidate.hooked = hooked_rerank
			candidate.next_ids = n_ids_rerank
			candidate.next = follow.info
			var hook_pen_rerank: float = (0.45 if _is_money_only(n_ids_rerank) else 0.20) if hooked_rerank else 0.0
			candidate.score = candidate.score * .4 + (0.0 if hooked_rerank else follow.e * .6) + _colour_value(candidate) * .6 - hook_pen_rerank
			candidate.ease = minf(candidate.ease, follow.e)
			if float(candidate.get("freed", 0.0)) > 0 and candidate.ease < .2:
				# a breakout whose checked leave has no next ball: freeing is worth nothing without one (the insurance)
				candidate.score -= .4 * float(candidate.freed)
				candidate.freed = 0.0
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

const BREAK_GRID := [[45.0, -1.5], [45.0, -.5], [45.0, .5], [45.0, 1.5], [60.0, -1.5], [60.0, -.5], [60.0, .5], [60.0, 1.5],
	[75.0, -1.5], [75.0, -.5], [75.0, .5], [75.0, 1.5], [88.0, -1.0], [88.0, 0.0], [88.0, 1.0]]
const BREAK_POTS := 4
const BREAK_BUDGET := 420   # simulations for the whole breakout search
const BREAK_LEAVE := 60     # follow-up (leave) simulations for the breakout strokes, apart from leave_budget
const BREAK_OPEN := 3       # searched only with this many other balls of mine or fewer (with more, freeing is worth
                            # little and rarely wins: the search's cost is saved, review R30-3)
const BREAK_KEEP := 5       # freeing strokes developed (best geometric leave first), at most two from one pot (each is scored like any stroke: leave, next ball, replays)
var _break_sims := 0
## Strokes that pot one of the pots and free a stuck ball of mine, developed (scored) like any other stroke.
func _breakouts(pots: Array) -> Array:
	var found := []   # [the pot at this stroke's aim, [power, top], the next ball's ease by geometry]
	var seen := {}
	_break_sims = 0
	var tried_pots := 0
	for c in pots:
		if tried_pots >= BREAK_POTS or _break_sims >= BREAK_BUDGET or stop:
			break
		var key := "%s/%s/%s" % [c.pot, c.pocket, c.mode]
		if seen.has(key):
			continue
		seen[key] = true
		tried_pots += 1
		for sh in BREAK_GRID:
			if _break_sims >= BREAK_BUDGET or stop:
				break
			var aim: float = c.aim
			var r := await _full({"angle": aim, "power": sh[0], "top": sh[1], "side": 0.0})
			_break_sims += 1
			var j = _judge(r, c)
			if j == null and r.events.any(func(e): return e.type == "pot" and int(e.ball) == int(c.pot)):
				continue   # it pots, but fouls (the white in, or the wrong ball first): no window to look for
			if j == null:
				# pace and tip throw the pot off the plain line: a short aim search for this stroke's own window
				var ok := []
				for k in range(-6, 7):
					if k == 0 or _break_sims >= BREAK_BUDGET:
						continue
					_break_sims += 1
					if await _quick({"angle": c.aim + k * .12, "power": sh[0], "top": sh[1], "side": 0.0}, c):
						ok.append(c.aim + k * .12)
				if ok.is_empty():
					continue
				aim = (ok[0] + ok[-1]) / 2
				if _break_sims >= BREAK_BUDGET:
					break
				r = await _full({"angle": aim, "power": sh[0], "top": sh[1], "side": 0.0})
				_break_sims += 1
				j = _judge(r, c)
				if j == null:
					continue
			if j.win or _freed_value(r.end) <= 0:
				continue
			var at: Dictionary = c.duplicate()
			at.aim = aim
			# the next ball it leaves, by geometry (no simulation): the strokes developed are the ones with somewhere to go
			var n_ids := _next_ids(j)
			var e0: float = float(_ease(r.end[0], n_ids, _objects_of(r.end), snooker, ONLY).e) if n_ids.size() else 0.0
			found.append([at, [sh[0], sh[1]], e0])
	# the best leaves first, at most two from one pot
	found.sort_custom(func(a, b): return float(a[2]) > float(b[2]))
	var keep := []
	var per := {}
	for f in found:
		var k: String = "%s/%s" % [f[0].pot, f[0].pocket]
		if int(per.get(k, 0)) < 2 and keep.size() < BREAK_KEEP:
			per[k] = int(per.get(k, 0)) + 1
			keep.append(f)
	var out := []
	for f in keep:
		for t in (await _develop([f[0]], [f[1]])).tried:
			t.breakout = true
			t.freed_dev = t.freed   # as developed (break_log): _robust scales freed later
			out.append(t)
	prof["breakout"] = prof.get("breakout", 0) + _break_sims
	return out

## The Professional computer's safety for this table (core/planner.gd: its Professional search, with no chances
## to give and its best ball and stroke always taken), as a COACH safety candidate. (Watch mode was a
## medium-strength search: review R51-1.) Its search budgets count simulations (PRO_SIM_MS each), not the clock: the
## same stroke on any phone and in CI, about 110 simulations (second review F51-1). The quick and fine plans of one
## table share it (_pro_cache).
var pro_safety := true          # tests compare COACH's safeties with and without it on the same tables
var real_hard := true           # the last-resort pot keeps to the Professional's realism limits (tests compare without)
var green_room := true          # the gold line is moved into the full simulation's potting window (tests compare without)
## A snooker safety that scatters the reds leaves the next player chances a slightly different stroke opens (owner
## 2026-12-23: a 32-power safety into the pack "which will definitely open up the red"; 8 reds moved, rated safe by
## the exact stroke alone): each ball moved more than SPREAD_MOVE, past the one hit and one more, adds SPREAD_W to
## what the safety leaves. The Professional's pick on that table moved none.
const SPREAD_FREE := 2
const SPREAD_W := .04
const SPREAD_MOVE := .3   # of a ball's radius (1 cm in snooker): a pack split softly moves most reds 1-8 cm, only one past a ball's width
func _spread_pen(end: Array) -> float:
	if not snooker:
		return 0.0
	var n := 0
	for o in end:
		if int(o.id) == 0:
			continue
		for o0 in S.objects:
			if int(o0.id) == int(o.id) and _on(o0):
				if not _on(o) or _hyp(float(o.x) - float(o0.x), float(o.y) - float(o0.y)) > SPREAD_MOVE * R:
					n += 1
				break
	return SPREAD_W * maxi(0, n - SPREAD_FREE)

## The ball the referee counts as hit first: in snooker a ball on that touches the white, played away from, else the
## first ball the white runs into; -1 for none.
func _hit_id(r: Dictionary, angle: float, legal: Array) -> int:
	if snooker:
		var t = Rules.touching_on(legal, S.objects, S.cue, angle)
		if t != null:
			return int(t.id)
	var f = _first_cue(r.events)
	return _other(f) if f != null else -1

const PLAY_AWAY_DIRS := [0.0, 20.0, -20.0, 40.0, -40.0, 60.0, -60.0, 80.0, -80.0]   # degrees off straight away
const PLAY_AWAY_POWERS := [8.0, 12.0, 18.0, 26.0]
const PRO_SAFETY_GATE := 0.15   # COACH's own safety leaving the opponent this little or less needs no second opinion
const PRO_SIM_MS := 40.0        # its 2600-4500 ms budgets end after about 65-112 simulations
static var _pro_cache := {}     # table + whose turn -> the Professional's stroke
func _pro_safety(legal: Array):
	var m2: Dictionary = M.duplicate(true)
	m2.difficulty = "pro"
	m2.watch = false
	m2.proChances = 0        # no chance to give: every stroke played as meant (no planned miss, no in-off)
	m2.cpuMisses = 0
	m2.erase("proFlaw")
	var ck := "%s|%.3f,%.3f|%s|%s|%s|%s|" % [S.get("game", "eight"), float(S.cue.x), float(S.cue.y), legal, M.get("turn"), M.get("groups"), M.get("phase")]
	for b in S.objects:
		if _on(b):
			ck += "%d:%.3f,%.3f;" % [int(b.id), float(b.x), float(b.y)]
	var ch: Dictionary
	if _pro_cache.has(ck):
		ch = _pro_cache[ck].duplicate(true)
	else:
		var pl := Planner.new(func(): return 0.0)   # the best ball and stroke of those it ranks level
		pl.slice_ms = slice_ms if slice_ms > 0 else 0
		pl.sim_ms = PRO_SIM_MS
		ch = await pl.choose_shot({"game": S.get("game", "eight"), "cue": S.cue, "objects": S.objects}, m2)
		if stop:
			return null
		if _pro_cache.size() > 24:
			_pro_cache.clear()
		_pro_cache[ck] = ch.duplicate(true)
	if stop or ch.get("pots", true) or ch.get("safety") == null or ch.get("foul", false) or ch.get("angle") == null:
		return null
	var c := {"angle": float(ch.angle), "power": float(ch.get("power", 30.0)), "top": float(ch.get("top", 0.0)), "side": float(ch.get("side", 0.0))}
	var r := await _full(c)
	if not (_hit_id(r, c.angle, legal) in legal) or not _on(r.end[0]):
		return null
	# The Professional plays a hair-thin contact a person on a phone cannot (owner's table, 23 Dec: a 0.4 cm touch on
	# the pack's bottom red; 0.2 deg either way missed it). The same stroke a little fuller, the first that still
	# hits a legal ball with no foul at 0.2 deg either way, is the one shown.
	# (either way: its safeties often come off a cushion first, so "towards the ball" is no direction of aim)
	var found := false
	for step in [0.0, .25, -.25, .5, -.5, .8, -.8, 1.2, -1.2]:
		var cc: Dictionary = c.merged({"angle": c.angle + step}, true)
		var rc: Dictionary = r if step == 0.0 else await _full(cc)
		var oc: Dictionary = Rules.resolve_shot(M, S.objects, rc)
		if not (_hit_id(rc, cc.angle, legal) in legal) or not _on(rc.end[0]) or oc.get("foul") or oc.get("winner") or oc.turn == me:
			continue   # (review R54-2: a stroke that pots or ends the frame is no safety; try the next)
		var firm := true
		for da in [-.2, .2]:
			var q := await _full(cc.merged({"angle": cc.angle + da}, true))
			if not (_hit_id(q, cc.angle + da, legal) in legal) or not _on(q.end[0]) or Rules.resolve_shot(M, S.objects, q).get("foul"):
				firm = false
				break
		if firm:
			c = cc
			r = rc
			found = true
			break
	if not found:
		return null
	var out: Dictionary = Rules.resolve_shot(M, S.objects, r)
	if out.get("foul") or out.get("winner") or out.turn == me:
		return null
	var theirs: Array = Rules.legal_targets(out, _objects_of(r.end))
	var end_s := _objects_of(r.end)
	var raw_opp: float = _ease(r.end[0], theirs, end_s, snooker, null, true).e
	var opp: float = raw_opp
	var nn_s := _nn_eval(r.end[0], end_s, legal, theirs)
	if not nn_s.is_empty():
		opp = maxf(raw_opp, 1.0 - float(nn_s.get("safety", 1.0 - raw_opp)))
	var spread := _spread_pen(r.end)
	var away: bool = snooker and Rules.touching_on(legal, S.objects, S.cue, c.angle) != null
	return {"away": away, "spread_pen": spread, "id": _hit_id(r, c.angle, legal), "aim": c.angle, "power": c.power, "top": c.top, "side": c.side, "end": r.end, "theirs": theirs, "reply": out, "opp": opp + spread, "raw_opp": raw_opp, "nn": nn_s, "pro": true}

## Plays a pot out in full at a small aim error either way and a little firmer: each white lost counts against it.
const PREFER_BONUS := 0.2   # the ball the last card promised is kept unless another is clearly better (route chain: 0.1 flipped near-ties)
const PREFER_STUCK := 0.35  # a promised ball whose leave rates below this leaves no real next shot
const ERR_SCRATCH := [[.25, 1.0], [-.25, 1.0], [.5, 1.0], [-.5, 1.0], [0.0, 1.15]]   # +-.25 too: an in-off window can sit between 0 and .5 (review R51-3)
const ERR_PEN := 0.12   # per miss-hit that loses the white
var err_check := true           # tests compare COACH's choices with and without it on the same tables
var err_pen_w := ERR_PEN        # (tests: the weight tried against clearances)
var err_widen := true           # (tests: other strokes of a pot that loses the white)
var err_final := true           # (tests: the final position check)
var err_min := 2                # how many of the ERR_SCRATCH samples must lose the white before it counts: one alone cost
                                # clearances on exact play (40 racks: 27 cleared, 31 without the check; at two: 30, and a
                                # miss-hit still loses the white less often, 8-ball 17 -> 11 of 168)
static func _stroke_key(c: Dictionary) -> String:
	return "%.3f|%.2f|%.2f|%.2f" % [float(c.aim), float(c.power), float(c.get("top", 0.0)), float(c.get("side", 0.0))]

func _err_scratch(c: Dictionary) -> void:
	if not err_check or lesson != null or c.get("aim") == null or c.get("power") == null:
		return
	var key := _stroke_key(c)
	if int(c.get("human_lost", 0)) > 0 and c.get("human_key") != key:
		# _robust counted its lost whites before the aim was centred or the pace moved: counted again for this stroke
		# (a UK pot's 0.44 degree move took both lost whites away)
		var lost := 0
		for q in human_errors(c):
			var tip := Vector2(float(c.get("side", 0.0)) + q[2], float(c.top) + q[1]).limit_length(2.0)
			var rh := await _full({"angle": float(c.aim), "power": float(c.power) * q[0], "top": tip.y, "side": tip.x})
			if not _on(rh.end[0]):
				lost += 1
		c.human_lost = lost if lost >= err_min else 0
		c.human_key = key
	if c.get("err_key") == key:
		return   # measured for this very stroke (a recentred or re-paced copy is measured again)
	var n := 0
	for q in ERR_SCRATCH:
		var r := await _full({"angle": float(c.aim) + float(q[0]), "power": minf(100.0, float(c.power) * float(q[1])), "top": float(c.get("top", 0.0)), "side": float(c.get("side", 0.0))})
		if not _on(r.end[0]):
			n += 1
	c.err_scratch = n if n >= err_min else 0
	c.err_key = key
	c.err_pen = err_pen_w * float(c.err_scratch)

func _rate_of(t: Dictionary) -> float:
	if t.get("rate") != null:
		return t.rate
	var n := 1
	var ok := 1
	var w := 1.0   # test real human aim error even for narrow-window long cuts
	for q in [[.3, 1, 0], [-.3, 1, 0], [.55, 1, 0], [-.55, 1, 0], [0, .88, 0], [0, 1.12, 0], [0, 1, .3], [0, 1, -.3], [.3, 1.1, 0]]:
		n += 1
		if await _quick({"angle": t.aim + q[0] * w, "power": t.power * q[1], "top": t.top + q[2], "side": t.get("side", 0.0)}, t):
			ok += 1
	t.rate = float(ok) / n
	var scratch_pen := 0.0
	if lesson == null and not snooker and (float(t.get("cut", 90.0)) < 22.0 or t.get("win", false) or int(t.get("pot", -1)) == 8 or int(t.get("pot", -1)) == 9) and float(t.get("top", 0.0)) >= -0.25:
		var r_op := await _full({"angle": t.aim, "power": minf(90.0, float(t.power) * 1.18), "top": float(t.top), "side": float(t.get("side", 0.0))})
		if not _on(r_op.end[0]):
			scratch_pen = 0.28
	t.scratch_pen = scratch_pen
	t.final = t.rate * .6 + t.get("score", 0.0) * .4 + float(t.get("freed", 0.0)) + _colour_value(t) * .6 - (0.0 if t.mode == "direct" else (.18 if t.mode in ["combo", "kiss"] else .14)) - scratch_pen - (0.14 * minf(1.0, (float(t.get("d1", 0.0)) + float(t.get("d2", 0.0))) / (W * 1.4)) if snooker else 0.0)
	return t.rate

func _progress() -> void:
	if on_progress.is_valid():
		on_progress.call(sims)

# ---------- the plan ----------
func plan(state: Dictionary, match_in, polish := true) -> Dictionary:
	_slice = Time.get_ticks_msec()
	_polish = polish
	_fine = false
	sims = 0
	_full_cache = warm_full
	warm_full = {}
	_leave_cache = {}
	_leave_sims = 0
	prof = {}
	pick_log = []
	break_gate = false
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
	stuck0 = _stuck(state.objects) if runout and not snooker and game != "nine" else []
	held8 = _held_by_eight(state.objects)
	problem = _problem_balls(state.objects, group) if runout else []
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
	closed = []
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
				if g != null and not g.open and g.cut <= _cut_limit(g.d2):
					# the line looks blocked, but a ball only near it often lets the pot through: kept for the poor-leave check
					closed.append({"id": int(b.id), "hit": int(b.id), "pot": int(b.id), "pocket": p, "mode": "direct", "cut": g.cut, "aim": g.aim,
						"geo": (1 - g.cut / 70.0) * (1 - minf(.5, (g.d1 + g.d2) / (W * 2.7)))})
				if g == null or not g.open:
					continue
				var c := {"id": int(b.id), "hit": int(b.id), "pot": int(b.id), "pocket": p, "mode": "direct", "cut": g.cut, "aim": g.aim, "d1": g.d1, "d2": g.d2}
				if g.cut > _cut_limit(g.d2):
					if g.cut < 82:
						thin.append(c)
					continue
				c.geo = (1 - g.cut / 70.0) * (1 - minf(.5, (g.d1 + g.d2) / (W * (1.8 if snooker else 2.7)))) + _colour_value(c) * .85
				cands.append(c)
	cands = _sort_desc(cands, "geo")
	var pots := []
	for c in cands.slice(0, 8 if snooker else 6):
		var w = await _window_of(c, 6 if c.cut > 45 else 4, .2, 40)
		if w != null:
			pots.append(w)
	_progress()
	# Tip heights on the player's ruler, which runs to 2 cm each way (user 2026-12-17: "medium is half of the ruler",
	# and when medium is not enough "go above medium towards the end of draw"): a quarter (0.5), medium (1.0), strong
	# (1.5) and full (2.0) draw, and medium draw with left or right side to hold the white back behind the next ball
	# (the quick plan runs every one of these for every pot: side strokes cost an aim search each, so few of them)
	var SH := [[22, 0], [26, -.5], [30, 1], [34, -1], [36, -2], [40, 0], [40, -1], [40, 1], [46, -2], [52, -1], [52, .6], [62, 0], [36, 2],
		[34, -1, .5], [34, -1, -.5], [40, 1, .8], [40, 1, -.8]]
	if snooker:
		SH = [[22, 0], [26, -.5], [30, -1], [30, 1], [34, -.3], [34, -.6], [40, 0], [40, -1], [40, 1], [52, -.6], [52, .6], [62, 0]]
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

	# 1a. Breakout (handoff F2): one of my balls has no way to any pocket even with all my other balls gone (the
	# opponent's balls or the 8 on its lines or its contact spot), and another ball is still there to pot. Search
	# strokes that pot a ball now and send the white on into what blocks it, kept only where the simulated table frees
	# the ball; _develop scores them (leave, the next ball, what freeing it is worth), _robust counts how often a
	# person's stroke still frees it, and the best is weighed against the polished plan at the end of 1b. Apart from
	# the rest: its own follow-up budget (BREAK_LEAVE) and leave cache, and its strokes are not in the pots' lists, so
	# COACH plays exactly as without it unless a breakout wins. Bounded: a few pots, a small pace × tip grid, a short
	# aim search when a stroke throws the pot.
	var brk := []
	if break_on and polish and runout and lesson == null and ask == null and not snooker and stuck0.size() and pots.size() \
			and D.top.size() and _groups_decided() and (_open_mine(state.objects) <= BREAK_OPEN or held8.size()):
		break_gate = true
		var used := _leave_sims
		var lb := leave_budget
		var cache := _leave_cache
		_leave_sims = 0
		leave_budget = BREAK_LEAVE
		_leave_cache = {}
		_scoring_breakouts = true
		brk = await _breakouts(pots)
		break_log = brk
		_scoring_breakouts = false
		prof["breakout_leave"] = _leave_sims
		_leave_sims = used
		leave_budget = lb
		_leave_cache = cache   # (its simulations stay in prof.leave: every follow-up simulation is counted there)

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
		var TIP := [-1.3, -.8, -.3, .1, .6, 1.1] if snooker else [-2.0, -1.5, -1.0, -.5, 0, .5, 1.0, 1.5, 2.0]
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
				# draw with left / right side at every pace: the white held back on the side of the next ball (user 2026-12-17)
				if not snooker:
					shp.append([pw, -1.0, .5])
					shp.append([pw, -1.0, -.5])
				if not snooker and pw in [21, 33, 48]:
					# and follow with side, and plain side, to send the white round off a cushion to the next ball (three
					# paces: the refinement below moves the pace of the best of them)
					for v in [[1.0, .8], [1.0, -.8], [0.0, 1.0], [0.0, -1.0]]:
						shp.append([pw, v[0], v[1]])
			var G: Array = (await _develop([c], shp)).tried
			fresh.append_array(G)
			# Then refine the three best (coarse to fine): softer/firmer, a little more or less tip, and side only if it really helps.
			var own: Array = G + D.tried.filter(func(t): return t.id == c.id and t.pocket == c.pocket)
			var best3 := _sort_desc(own, "score").slice(0, 3)
			var ref := []
			var key := {}
			for t in best3:
				var dt := .3 if snooker else .5
				var sides := [-.5, .5] if snooker else [-.5, .5, -1.0, 1.0]
				var vs := [[t.power - 5, t.top, 0], [t.power + 5, t.top, 0], [t.power, t.top - dt, 0], [t.power, t.top + dt, 0]]
				for sd in sides:
					vs.append([t.power, t.top, sd])
				for v in vs:
					var pw: float = v[0]
					var tp: float = round(clampf(v[1], -1.4 if snooker else -2.0, 1.4 if snooker else 2.0) * 10) / 10.0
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
		# and for each pot picked, its best soft stroke: replayed with a person's errors beside the hard ones, it wins
		# wherever its leave holds up as well (a hard stroke's bigger errors cost it there), and loses where only the
		# hard stroke gets the white to the next ball
		for lead in picked.duplicate():
			if _effort(lead) <= SOFT_EFFORT or picked.any(func(x): return x.id == lead.id and x.pocket == lead.pocket and _effort(x) <= SOFT_EFFORT):
				continue
			for t in pool:
				if t.id == lead.id and t.pocket == lead.pocket and t.mode == lead.mode and _effort(t) <= SOFT_EFFORT:
					picked.append(t)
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
		# the breakout's two best, replayed as a person plays them and rated like the rest: one that beats the polished
		# best (its worth includes freeing the stuck ball) goes first; otherwise nothing changes
		if brk.size() and top.size():
			var bs := _sort_desc(brk, "score").slice(0, 2)
			for t in bs:
				await _robust(t)
				t.rate = null
				await _rate_of(t)
			var frees_still: Array = bs.filter(func(x): return float(x.get("freed", 0.0)) > 0)   # replays may scale one to 0
			var b: Dictionary = _sort_desc(frees_still, "final")[0] if frees_still.size() else {}
			if b.size() and float(b.final) > float(top[0].final):
				prof["breakout_polished"] = top.size()   # the polished pots it goes in front of (tests)
				top.push_front(b)
				picked.append(b)
		# a breakout put first keeps the three polished pots behind it (the pick still compares all of them)
		D = {"tried": picked + D.tried.filter(func(t): return not _has_same(picked, t)) + fresh, "top": top.slice(0, 4 if top.size() and top[0].get("breakout", false) else 3)}
		_progress()
	elif lesson == null and ask == null and D.top.size() and not snooker:
		# The quick plan (what a phone shows when the polish pass is cut off) weighs strokes the same way: each pot's
		# best stroke, its next best of another shape and its best soft stroke are replayed as a person plays them, the
		# steadier leave wins (review R19-O1). Pool only: snooker's quick list holds several strokes of one pot (the
		# same stroke was replayed twice), it cost 0.8-2.2 s a plan on a desktop, and its replays turned the black
		# after a red into a lower colour of equal leave (tests/snooker_scoring); snooker's polished plan replays them
		# (Fable review R19-2, R19-3)
		var finals := []
		for lead in D.top:
			var pair := [lead]
			var same := func(t): return t.id == lead.id and t.pocket == lead.pocket and t.mode == lead.mode and bool(t.get("win", false)) == bool(lead.get("win", false))
			for t in _sort_desc(D.tried, "score"):
				if same.call(t) and not is_equal_approx(float(t.top), float(lead.top)):
					pair.append(t)
					break
			if not pair.any(func(x): return _effort(x) <= SOFT_EFFORT):
				for t in _sort_desc(D.tried, "score"):
					if same.call(t) and _effort(t) <= SOFT_EFFORT:
						pair.append(t)
						break
			for t in pair:
				await _robust(t)
			var pick: Dictionary = _sort_desc(pair, "score")[0]
			pick.rate = null
			await _rate_of(pick)
			finals.append(pick)
		D = {"tried": D.tried, "top": _sort_desc(finals, "final")}
		_progress()

	var all: Array = D.top.duplicate()
	var tried: Array = D.tried.duplicate()
	# 2. No reliable direct pot: what a professional looks for next — a bank off one cushion, or a combination.
	var lkind = lesson.get("kind") if lesson != null else null
	var lpocket = lesson.get("pocket") if lesson != null else null
	var is_nine_game: bool = str(S.get("game", "")) == "nine"
	if lkind == "bank" or (lesson == null and not (ask != null and ask.get("direct")) and (all.is_empty() or all[0].rate < .5 or is_nine_game)) or (lesson != null and all.is_empty()):
		var banks := []
		var combos := []
		if lkind == "bank" or all.is_empty() or all[0].rate < .5:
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
					if not is_nine_game and not (int(b.id) in legal):
						continue
					if is_nine_game and all.size() > 0 and all[0].rate >= .5 and int(b.id) != 9:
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
		var bshapes = [[35, 0], [45, 0], [55, 0], [45, -1]] if lkind == "bank" else (lesson.get("shapes") if lesson != null and lesson.get("shapes") else [[35, 0], [45, 0], [55, 0], [45, -1], [30, -1], [40, 1]])
		var X := await _develop(bw, bshapes)
		all.append_array(X.top)
		tried.append_array(X.tried)
	# 3. Still nothing good (often just after the break): try real shots all round the white, half a degree apart at
	# three paces, and keep the pots that work over a window a player can aim at — kisses, plants and cushion pots
	# the straight-line checks above cannot see. Pool only; a lesson or a question keeps to its own shots.
	_swept_all = false
	if sweep_on and lesson == null and ask == null and not snooker and (all.is_empty() or float(all[0].get("rate", 0.0)) < .3):
		_swept_all = true   # every legal ball swept at all three paces: the small-ending pass need not sweep again (review F64-1)
		for c in await _sweep(mine):
			var X2 := await _develop([c], [[c.power, 0], [c.power, -.5], [c.power, .5], [c.power - 6, 0], [c.power + 6, 0]])
			all.append_array(X2.top)
			tried.append_array(X2.tried)
	all = _sort_desc(all, "final")
	var top3 := all.slice(0, 4 if all.size() and all[0].get("breakout", false) else 3)   # a breakout first: three more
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
	if best != null and best.rate >= .30:
		return await _pot_plan(best, top3, tried, skipped)   # played whatever the safety (see below): skip the search
	var safe = null
	var safe_cands := []
	var near_first := _sort_asc(live.filter(func(b): return int(b.id) in legal), func(b): return _dist(cue, b))
	var shapes_s := [[14, 0], [24, -.6], [32, -.6], [44, -.3], [54, 0]] if snooker else [[14, 0], [24, -.6], [32, -.6], [44, -.3]]
	var safe_balls: Array = near_first.slice(0, 5 if snooker else 6)   # pool: up to 6 legal balls (nearest first), not only the nearest 3
	if snooker:
		# a loose red away from the pack is where a real player plays safe (it moves nothing else): the five nearest
		# can all be pack reds (owner 2026-12-23: COACH split the pack; the Professional clipped the loose red)
		for b in near_first.slice(5):
			if safe_balls.size() >= 8:
				break
			if not live.any(func(o): return int(o.id) != int(b.id) and _dist(o, b) < 2.6 * R):
				safe_balls.append(b)
	for b in safe_balls:
		var d := _dist(cue, b)
		if d < 2 * R:
			continue
		var base := (atan2(b.y - cue.y, b.x - cue.x) / RAD)
		var half := (asin(minf(1, 2 * R / d)) / RAD)
		for f in [-.92, -.8, -.55, -.3, 0, .3, .55, .8, .92]:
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
				var reply_state = null
				if M != null:
					var out: Dictionary = Rules.resolve_shot(M, S.objects, r)
					if out.get("foul") or out.get("winner"):
						continue
					if out.turn == me:
						continue
					theirs = Rules.legal_targets(out, _objects_of(r.end))
					reply_state = out
				else:
					theirs = _objects_of(r.end).filter(func(o): return _on(o)).map(func(o): return int(o.id))
				var end_s := _objects_of(r.end)
				var raw_opp: float = _ease(r.end[0], theirs, end_s, snooker, null, true).e
				var opp: float = raw_opp
				var nn_s := _nn_eval(r.end[0], end_s, legal, theirs)
				if not nn_s.is_empty():
					opp = maxf(raw_opp, 1.0 - float(nn_s.get("safety", 1.0 - raw_opp)))
				var spread := _spread_pen(r.end)
				safe_cands.append({"id": _other(first), "aim": angle, "power": power, "top": top, "end": r.end, "theirs": theirs, "reply": reply_state, "opp": opp + spread, "spread_pen": spread, "raw_opp": raw_opp, "nn": nn_s})
		_progress()
	# Snooker, the white touching a ball on: the stroke is played away from it and the referee counts that ball as
	# hit (Rules of Snooker, touching ball). Into it is a push stroke, so every stroke above at it fails and COACH used
	# to bounce the white off a cushion back into the pack at medium pace (owner 2026-12-24 phone shot: "leave the
	# cluster of balls opens at such shot power"). A soft roll away, straight or across, leaves the pack as it is.
	if snooker and M != null:
		for tb in live.filter(func(b): return int(b.id) in legal and absf(_dist(cue, b) - 2 * R) < 0.025):
			var away := atan2(cue.y - tb.y, cue.x - tb.x) / RAD
			for da in PLAY_AWAY_DIRS:
				for pw in PLAY_AWAY_POWERS:
					var angle: float = away + da
					var r := await _full({"angle": angle, "power": pw, "top": 0.0, "side": 0.0})
					if _hit_id(r, angle, legal) != int(tb.id) or not _on(r.end[0]):
						continue
					var out: Dictionary = Rules.resolve_shot(M, S.objects, r)
					if out.get("foul") or out.get("winner") or out.turn == me:
						continue
					var theirs: Array = Rules.legal_targets(out, _objects_of(r.end))
					var end_s := _objects_of(r.end)
					var raw_opp: float = _ease(r.end[0], theirs, end_s, snooker, null, true).e
					var opp: float = raw_opp
					var nn_s := _nn_eval(r.end[0], end_s, legal, theirs)
					if not nn_s.is_empty():
						opp = maxf(raw_opp, 1.0 - float(nn_s.get("safety", 1.0 - raw_opp)))
					var spread := _spread_pen(r.end)
					safe_cands.append({"id": int(tb.id), "aim": angle, "power": float(pw), "top": 0.0, "end": r.end, "theirs": theirs, "reply": out, "opp": opp + spread, "spread_pen": spread, "raw_opp": raw_opp, "nn": nn_s, "away": true})
			_progress()
	# The geometric estimate misses pots the opponent really has (thin cuts, near-blocked lines): user 2026-12-15
	# "safety still leaves an open shot". The best few are checked with real physics against every pot the opponent
	# could try, on their own budget (the pot planning may have used the follow-up budget already).
	safe_cands = _sort_asc(safe_cands, func(c): return float(c.opp))
	_reply_sims = 0   # the safety checks' own budget (REPLY_BUDGET): the pot plan keeps its follow-up checks
	var checked := 0
	var cut_short := false
	var own_safe := false   # COACH found a safety of its own (else it escapes with a kick below)
	# The Professional computer's own safety (owner 2026-12-23: "implement that safety shot from computer
	# professional playing style"): when COACH's best checked safety still leaves the opponent something
	# (PRO_SAFETY_GATE), the Professional's pick is checked after it with the same physics and reply checks, and
	# is shown only when it leaves strictly less. (A/B on the same tables: given ties it left 9-ball opponents more.)
	for pass_i in 2:
		var pass_cands: Array = safe_cands
		if pass_i == 1:
			if cut_short or stop or not pro_safety or M == null or lesson != null or ask != null or (safe != null and float(safe.opp) <= PRO_SAFETY_GATE):
				break
			own_safe = safe != null
			var pro_c = await _pro_safety(legal)
			if pro_c == null:
				break
			prof["pro_safety"] = 1
			pass_cands = [pro_c]
			checked = mini(checked, SAFETY_CHECKS - 1)   # its own check
		for c in pass_cands:
			if checked >= SAFETY_CHECKS or stop:
				break
			if safe != null and c.opp >= safe.opp:
				break   # sorted: nothing further can beat the safety we have
			# A thin safety must survive a human's aim: a fraction either way must still hit a legal ball first with no foul.
			var firm := true
			for da in [-.2, .2]:
				var q := await _full({"angle": c.aim + da, "power": c.power, "top": c.top, "side": float(c.get("side", 0.0))})
				if not (_hit_id(q, c.aim + da, legal) in legal) or not _on(q.end[0]) or (M != null and Rules.resolve_shot(M, S.objects, q).get("foul")):
					firm = false
					break
			if not firm:
				continue
			checked += 1
			var sp := float(c.get("spread_pen", 0.0))
			var opp: float = c.opp - sp   # the reply checks below are on the table this stroke leaves; the spread goes on top
			var partial := false
			var global_cut := false
			if M != null:
				var cand_cap := mini(110, maxi(0, REPLY_BUDGET - _reply_sims))
				var abort_at := (float(safe.opp) - sp) if safe != null else 0.55   # beyond it, spread added, this cannot win
				var reply := await _verified_leave_run(c.end[0], _objects_of(c.end), c.reply, 12, cand_cap, true, abort_at)
				opp = maxf(opp, reply.e)
				global_cut = _reply_sims >= REPLY_BUDGET or stop
				partial = (reply.get("cut", false) and reply.info == null) or global_cut
				if opp < abort_at and not partial:
					opp = maxf(opp, await _reply_pot(c.end[0], _objects_of(c.end), c.reply, abort_at, mini(110, maxi(0, REPLY_BUDGET - _reply_sims))))
					global_cut = _reply_sims >= REPLY_BUDGET or stop
					partial = _reply_truncated or global_cut
				if partial:
					opp = maxf(opp, 0.55)   # never treat an incomplete check as safe
			opp += sp
			# second review R2-7: a check cut short by the global budget stops searching; keep any fully checked safety
			if global_cut and safe != null:
				cut_short = true
				break
			if safe == null or opp < safe.opp:
				safe = {"kind": "safety", "id": c.id, "aim": c.aim, "power": c.power, "top": c.top, "side": float(c.get("side", 0.0)), "pro": c.get("pro", false), "away": c.get("away", false), "tol": .5, "finish": {"x": c.end[0].x, "y": c.end[0].y}, "opp": opp, "spread_pen": sp, "raw_opp": c.raw_opp, "nn_tip": _nn_tip_for(c.nn, true), "checked": M != null and not partial}
			if global_cut:
				cut_short = true
				break
	# The spread only ranks the safeties (review R54-1): what the chosen one leaves, weighed below against a kick, a
	# hard pot and the card's wording, is the checked chance alone.
	# ("spread_pen", not "spread": a pot plan's "spread" is where the white may finish, review F54-3)
	if safe != null and float(safe.get("spread_pen", 0.0)) > 0.0:
		safe.opp = float(safe.opp) - float(safe.spread_pen)
	# with no safety of COACH's own the pick would be a kick, which is never weighed against a safety: the
	# Professional's safety replaces it only when it leaves the opponent next to nothing (A/B, 9-ball: kicks that
	# left the opponent snookered lost to Professional safeties COACH itself rated 0.20-0.85)
	# (review R51-2: compared with the kick itself, which reports what it leaves, rather than a fixed bar)
	var kick_pre = null
	var kick_done := false
	if safe != null and safe.get("pro", false) and not own_safe and float(safe.opp) > PRO_SAFETY_GATE and not stop:
		kick_pre = await _find_kick()
		kick_done = true
		if kick_pre != null and float(kick_pre.get("opp", 1.0)) <= float(safe.opp):
			safe = null
	if stop:
		if safe != null:
			return safe.merged({"checked": false, "bestPot": {"id": best.id, "pot": best.get("pot", best.id), "pocket": best.pocket, "rate": best.rate} if best != null else null, "skipped": skipped, "sims": sims}, true)
		return {"kind": "none", "id": null, "skipped": skipped, "sims": sims}
	# Never play a loose safety that leaves the opponent an open pot when we have a makeable pot ourselves.
	var safe_tight: bool = safe != null and safe.opp < .25 and float(safe.get("raw_opp", safe.opp)) < .22
	# A pot of 30% or better is played (the user: Coach goes for the clearance); a tight safety only wins below that.
	if best != null and (best.rate >= .30 or (best.rate >= .20 and not safe_tight and (safe == null or float(safe.get("raw_opp", safe.opp)) > .32))):
		return await _pot_plan(best, top3, tried, skipped)
	# No real safety (the opponent still gets 50% or more): our best pot, even a hard one or a thin cut, gives more.
	if safe != null and float(safe.opp) >= .5 and lesson == null and ask == null:
		# only a pot a real player would take on (owner 2026-12-23: "hope definition of hard is not playing
		# unimaginable shot"): the Professional's realism limits, no middle pocket entered 40 deg or more off square
		# and no cut of 72 deg or more
		var real_ok := func(c) -> bool:
			return c != null and (not real_hard or str(c.get("mode", "direct")) != "direct" or Planner.unreal({"cue": cue, "objects": S.objects}, {"ball": int(c.pot), "pocket": int(c.pocket)}) <= 0.0)
		var hard = best if best != null and float(best.rate) > .1 and real_ok.call(best) else null
		var thin_real := thin.filter(func(c): return real_ok.call(c))
		if thin_real.size():
			var tw := []
			for c in _sort_asc(thin_real, func(x): return x.cut).slice(0, 3):
				var w = await _window_of(c, 8, .1, 40)
				if w != null:
					tw.append(w)
			if tw.size():
				var XT := await _develop(tw, [[30, 0], [45, 0], [60, 0], [45, 0, .6], [45, 0, -.6], [60, 0, .6], [60, 0, -.6]])
				for t in XT.top:
					if real_ok.call(t) and (hard == null or float(t.rate) > float(hard.rate)):
						hard = t
				tried.append_array(XT.tried)
		if hard != null and float(hard.rate) >= .2:
			# the plan made of it keeps to the same limits (its other pots, preferred ball or pocket switch could
			# bring back a pot the Professional would not play: first review R56-1); if it does not, the safety stands
			var hp: Dictionary = await _pot_plan(hard, [hard] + top3.filter(func(x): return x != hard and real_ok.call(x)), tried, skipped)
			if real_ok.call(hp):
				return hp.merged({"hard": true, "opp_if_safe": safe.opp}, true)
	if safe != null:
		return safe.merged({"bestPot": {"id": best.id, "pot": best.get("pot", best.id), "pocket": best.pocket, "rate": best.rate} if best != null else null, "skipped": skipped, "sims": sims}, true)
	# 6. Snookered: find the ball off one or two cushions (mirror the ball across the cushions, then check with real physics).
	var kick = kick_pre if kick_done else await _find_kick()
	if kick != null:
		return kick.merged({"skipped": skipped, "sims": sims}, true)
	if best != null and best.rate > 0:
		return await _pot_plan(best, top3, tried, skipped)
	var nearest = _sort_asc(mine, func(b): return _dist(cue, b))
	return {"kind": "none", "id": int(nearest[0].id) if nearest.size() else null, "skipped": skipped, "sims": sims}

## Pots found by trying real shots (see step 3 of plan): the best 3 by how wide their aiming window is.
## Each: {id/hit: ball the white hits first, pot, pocket, mode direct|bank|combo, aim, power, width}.
static var _sweep_cache := {}   # position -> sweep result: the polish pass sweeps the same table (second review R2-2)

func _sweep(mine: Array, powers: Array = [40.0, 25.0, 60.0]) -> Array:
	var legal_ids: Array = mine.map(func(b): return int(b.id))
	var free: bool = bool(S.get("free_table", false))
	var nine: bool = S.get("game", "eight") == "nine"
	var ck := "%s|%s|%.3f,%.3f|%s|%s|" % [S.get("game", "eight"), free, float(S.cue.x), float(S.cue.y), legal_ids, powers]
	for b in S.objects:
		if _on(b):
			ck += "%d:%.3f,%.3f;" % [int(b.id), float(b.x), float(b.y)]
	if use_cache and _sweep_cache.has(ck):
		return _sweep_cache[ck].duplicate(true)
	# medium pace first; softer and firmer only when it finds no aimable pot (1080 -> 360 sims in most positions)
	var n := int(360.0 / SWEEP_STEP)
	var runs := {}   # "power|hit|pot|pocket|mode" -> Array of step indexes that pot it
	for pw in powers:
		if runs.keys().any(func(k): return _longest_run(runs[k]) >= SWEEP_MIN_RUN):
			break
		for i in n:
			if stop:
				return []
			var so := {"game": S.get("game", "eight"), "cue": S.cue, "objects": S.objects, "angle": i * SWEEP_STEP, "power": pw, "top": 0.0, "side": 0.0, "record": false}
			if push_stroke(S.get("game", "eight"), S.cue, S.objects, so.angle):
				continue
			var r: Dictionary = sim.simulate(so) if sim != null else Phys.simulate(so)
			sims += 1
			_sweep_sims += 1
			await _yield()   # every simulation (it waited 24, 2026-12-16)
			var bad := false
			for e in r.events:
				if e.type == "scratch" or (e.type == "pot" and int(e.ball) == 0):
					bad = true
					break
			if bad:
				continue
			var cue_railed := false
			var first_ev = null
			for e in r.events:
				if e.type == "rail" and int(e.get("ball", -1)) == 0 and first_ev == null:
					cue_railed = true
				elif e.type == "contact" and 0 in e.get("balls", []) and first_ev == null:
					first_ev = e
			if cue_railed:
				continue   # skip kick-combos/kick-pots so direct/combo shots always have a straight cue line
			var first = _first_cue(r.events)
			if first == null:
				continue
			var hit := _other(first)
			if not free and not (hit in legal_ids):
				continue
			var railed := {}
			for e in r.events:
				if e.type == "rail" and int(e.get("ball", -1)) != 0:
					railed[int(e.ball)] = true
				if e.type == "pot" and int(e.ball) != 0:
					var pot := int(e.ball)
					# 9-ball: any ball potted off a legal first hit counts, the 9 too (it wins the frame). Only the
					# ball on used to count, so a 1-9 combination that wins was thrown away (phone 2026-12-19, F13)
					if not free and not (pot in legal_ids) and not nine:
						continue
					var mode := "combo" if pot != hit else ("bank" if railed.has(pot) else ("kiss" if _kiss_of(r.events, pot) != null else "direct"))
					var k := "%s|%d|%d|%d|%s" % [pw, hit, pot, int(e.pocket), mode]
					if not runs.has(k):
						runs[k] = []
					runs[k].append(i)
	var out := []
	for k in runs:
		var idx: Array = runs[k]
		idx.sort()
		if idx.size() < SWEEP_MIN_RUN:
			continue
		var best_s := 0
		var best_n := 0
		var s0 := 0
		for j in idx.size():
			if j > 0 and idx[j] != idx[j - 1] + 1:
				s0 = j
			if j - s0 + 1 > best_n:
				best_n = j - s0 + 1
				best_s = s0
		if best_n < SWEEP_MIN_RUN:
			continue
		var parts: PackedStringArray = k.split("|")
		var aim: float = (int(idx[best_s]) + int(idx[best_s + best_n - 1])) / 2.0 * SWEEP_STEP
		var pot_b = _ball_at(int(parts[2]))
		var hit_b = _ball_at(int(parts[1]))
		var d1_s := _dist(S.cue, hit_b) if hit_b != null else 0.0
		var d2_s := _dist(pot_b, _pt(int(parts[3]))) if pot_b != null else 0.0
		var cut_s := 0.0
		if hit_b != null and pot_b != null:
			var pk_s := _pt(int(parts[3]))
			var v1x := float(hit_b.x) - float(S.cue.x)
			var v1y := float(hit_b.y) - float(S.cue.y)
			var v2x := float(pk_s.x) - float(pot_b.x)
			var v2y := float(pk_s.y) - float(pot_b.y)
			var l1 := _hyp(v1x, v1y)
			var l2 := _hyp(v2x, v2y)
			if l1 > 0.1 and l2 > 0.1:
				cut_s = acos(clampf((v1x * v2x + v1y * v2y) / (l1 * l2), -1.0, 1.0)) / RAD
		out.append({"id": int(parts[1]), "hit": int(parts[1]), "pot": int(parts[2]), "pocket": int(parts[3]), "mode": parts[4], "aim": aim, "power": float(parts[0]), "cut": cut_s, "d1": d1_s, "d2": d2_s,
			"width": best_n * SWEEP_STEP, "geo": best_n * SWEEP_STEP, "sweep": true, "rail": {"x": pot_b.x, "y": pot_b.y} if pot_b != null else _pt(int(parts[3]))})
	out = _sort_desc(out, "geo")
	var keep := []
	for c in out:
		if keep.any(func(x): return x.hit == c.hit and x.pot == c.pot and x.pocket == c.pocket):
			continue
		keep.append(c)
		if keep.size() >= SWEEP_KEEP:
			break
	if not stop:
		if _sweep_cache.size() > 16:
			_sweep_cache.clear()
		_sweep_cache[ck] = keep.duplicate(true)
	return keep

static func _longest_run(idx: Array) -> int:
	var a := idx.duplicate()
	a.sort()
	var best := 0
	var n := 0
	for j in a.size():
		n = n + 1 if j > 0 and int(a[j]) == int(a[j - 1]) + 1 else 1
		best = maxi(best, n)
	return best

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
	var frees := 0   # replays that still pot and free the stuck ball (a breakout's spread of balls is chaotic)
	var hooked_replays := 0
	var lost := 0   # replays whose white goes in: the pick counts them like _err_scratch's miss-hits (human_lost)
	var next_ids_t: Array = t.get("next_ids", [])
	var money_next := _is_money_only(next_ids_t) or (next_ids_t.is_empty() and t.get("next") is Dictionary and _is_money_only([int(t.next.id)]))
	# the stroke as a person plays it (human_errors): a soft stroke is repeatable, a full screw at pace is not, so
	# heavy spin is chosen only where its leave survives the bigger errors
	for q in human_errors(t):
		# the tip as the physics plays it (core/physics.gd: the offset stops at 2 cm), so a full-ruler stroke's replays
		# that land on its own stroke are not simulated again (Fable review R19-4)
		var tip := Vector2(float(t.get("side", 0.0)) + q[2], float(t.top) + q[1]).limit_length(2.0)
		var r := await _full({"angle": t.aim, "power": t.power * q[0], "top": tip.y, "side": tip.x})
		if not _on(r.end[0]):
			lost += 1
		var j = _judge(r, t)
		n += 1
		if j == null:
			continue
		if float(t.get("freed", 0.0)) > 0 and _freed_value(r.end) > 0:
			frees += 1
		sp += _dist(r.end[0], t.finish)
		if j.win:
			sum += 1.0
		elif j.next.size():
			var eo := _objects_of(r.end)
			if Rules.blocked(r.end[0], eo, j.next):
				hooked_replays += 1
				if _is_money_only(j.next):
					money_next = true
				continue
			var ge: float = float(_ease(r.end[0], j.next, eo, snooker, ONLY).e)
			var nn_r := _nn_eval(r.end[0], eo, j.next)
			# only a planned cluster split may touch the next balls ("split" also carries the clearance bonuses: review R19-O2)
			var kept := _kiss_keep(r.events, int(t.pot), j.next, S.get("game", "eight"), float(t.get("cluster", 0.0)), S.objects, r.end)
			sum += kept * (ge if nn_r.is_empty() else (ge * 0.50 + float(nn_r.get("leave", ge)) * 0.50))
		else:
			sum += .8
	t.zone = sum / n
	t.spread = sp / n
	# a pace or spin a little off that drops the white (seed 1217 table 18: a stun-screw at pace 26 lost it on 3 of the 8
	# replays, about a quarter of a person's strokes; the aim checks of _err_scratch keep the planned spin and missed it)
	t.human_lost = lost if err_check and lost >= err_min else 0
	t.human_key = _stroke_key(t)
	t.score = t.score * .45 + t.zone * .55 - (float(hooked_replays) / maxf(1.0, float(n))) * (0.45 if money_next else 0.25)
	if float(t.get("freed", 0.0)) > 0:
		# worth only as often as a person's stroke really frees it (the exact stroke may be the lucky one). The score
		# now holds .18 of it (.4 left by _develop's checked-leave rerank, then .45 here): that part is scaled too
		var scaled: float = float(t.freed) * frees / n
		t.score = float(t.score) - .18 * (float(t.freed) - scaled)
		t.freed = scaled
		t.free_rate = float(frees) / n

## The gold line must be able to go green: the player's green needs the pot to drop at the line and a hair either
## side of it (coach_ai aim_margin: AIM_MARGIN, or a quarter of a narrow window), judged with the full simulation. The
## quick check that finds the window could leave the line a hair from one edge, or rate the window wider than the full
## simulation pots (a gap in it): lined up exactly it stayed gold, a touch off it went green (owner 2026-12-23: "the
## gold aim line never checks green with the gold when aligned, and it shows green when it was off"; 8 of 99 pot
## plans). This measures the full simulation's potting window around the line (0.02 degree steps, up to 0.12 either
## side: past that the margin is AIM_MARGIN whatever the rest), and gives the aim, moved up to 0.2 degrees inside it
## when can_move, with the window's real width for the plan; {} if the line, or both sides of it, do not pot. Banks,
## kisses and combos too (a snooker bank sat at its window's edge). The caller rebuilds whatever depends on the aim.
const GREEN_ROOM := 0.05   # = coach_ai.AIM_MARGIN
const GREEN_PACE := 2.0    # = coach_ai.RAIL_PACE: a ball against the cushion must also drop this much softer and firmer
const RAIL_GAP := 0.3      # of a ball's radius between the ball and the cushion: "against the rail"
const PACE_TRIES := [3.0, -3.0, 6.0, -6.0, 10.0, -10.0]
## A ball within RAIL_GAP of a cushion line (its centre within R + RAIL_GAP*R of the table's edge).
static func near_rail(objects: Array, id: int) -> bool:
	var R: float = Phys.R
	for b in objects:
		if int(b.id) == id and b.get("active", true) != false:
			var gap := minf(minf(float(b.x), Phys.W - float(b.x)), minf(float(b.y), Phys.H - float(b.y))) - R
			return gap <= RAIL_GAP * R
	return false
const GREEN_STEP := .02
const GREEN_REACH := .12
const CENTRE_REACH := .6   # how far each side the full simulation's window is measured to find its middle
func _pots_at(t: Dictionary, sh: Dictionary, a: float) -> bool:
	return _judge(await _full(sh.merged({"angle": a})), t) != null

func _green_window(t: Dictionary, sh: Dictionary, a_line: float, can_move: bool) -> Dictionary:
	if not green_room or t.get("hit") == null:
		return {}
	var a0 = null
	for d in ([0.0, .02, -.02, .04, -.04, .06, -.06, .09, -.09, .12, -.12, .16, -.16, .2, -.2] if can_move else [0.0]):
		if await _pots_at(t, sh, a_line + d):
			a0 = a_line + d
			break
	if a0 == null:
		return {}
	var lo: float = a0
	var hi: float = a0
	if can_move:
		# the whole window in the full simulation (the real stroke), out to CENTRE_REACH each side:
		# the quick pass's middle could sit 0.02 degrees from the jaw of a 0.5 degree window (owner 2026-12-24: the gold
		# line pointed "to the thick side of the pocket when it suppose to point to the thin side", green, and the ball
		# wiggled in the jaws)
		# step by step: a window can have a strip that rattles inside it (table 118: drops, 0.04 degrees of jaw, drops),
		# and a coarser step jumps it
		while lo > a0 - CENTRE_REACH and await _pots_at(t, sh, lo - GREEN_STEP):
			lo -= GREEN_STEP
		while hi < a0 + CENTRE_REACH and await _pots_at(t, sh, hi + GREEN_STEP):
			hi += GREEN_STEP
	else:
		while lo > a_line - GREEN_REACH and await _pots_at(t, sh, lo - GREEN_STEP):
			lo -= GREEN_STEP
		while hi < a_line + GREEN_REACH and await _pots_at(t, sh, hi + GREEN_STEP):
			hi += GREEN_STEP
	var wd := maxf(hi - lo, GREEN_STEP)   # both ends pot; a shot just past them may not
	var m := minf(GREEN_ROOM, wd / 4.0)
	# the green check tries exactly these three. A line that may move goes to the window's middle, as far from both
	# jaws as the real stroke allows; one that may not stays where it is if they all pot there
	var a := a_line
	if can_move:
		a = (lo + hi) / 2.0
		if not (await _pots_at(t, sh, a) and await _pots_at(t, sh, a - m) and await _pots_at(t, sh, a + m)):
			a = a_line   # the middle of a broken window misses: the old rule, the nearest spot with room
			if not (a0 == a_line and await _pots_at(t, sh, a - m) and await _pots_at(t, sh, a + m)):
				a = clampf(a, lo + m, hi - m) if lo + m <= hi - m else (lo + hi) / 2.0
				if not await _pots_at(t, sh, a) or not await _pots_at(t, sh, a - m) or not await _pots_at(t, sh, a + m):
					return {}
	elif not (a0 == a_line and await _pots_at(t, sh, a - m) and await _pots_at(t, sh, a + m)):
		return {}
	if absf(a - a_line) > 1e-6:
		prof["green_room"] = int(prof.get("green_room", 0)) + 1
	var out := {"aim": a, "width": wd, "power": float(sh.power)}
	# a ball against the cushion: the pace needs room too (coach_ai's green asks for it before the pull). If COACH's
	# pace has none, a nearby pace that drops it with room either side, and at the line's hair either side, is shown.
	if near_rail(S.objects, int(t.pot)) and not await _pace_room(t, sh, a, float(sh.power)):
		if not can_move:
			return out   # the line and width stand; its green waits for the pull
		for dp in PACE_TRIES:
			var p2 := clampf(float(sh.power) + dp, 8.0, 92.0)
			var sh2: Dictionary = sh.merged({"power": p2}, true)
			if await _pots_at(t, sh2, a) and await _pots_at(t, sh2, a - m) and await _pots_at(t, sh2, a + m) and await _pace_room(t, sh, a, p2):
				prof["green_pace"] = int(prof.get("green_pace", 0)) + 1
				out.power = p2
				break
	return out

func _pace_room(t: Dictionary, sh: Dictionary, a: float, pw: float) -> bool:
	for dp in [-.5, .5, -1.0, 1.0, -1.5, 1.5, -GREEN_PACE, GREEN_PACE]:   # half a point apart: rail pots are not steady in pace (F57-2)
		var p2 := clampf(pw + dp, 2.0, 100.0)
		if not await _pots_at(t, sh.merged({"power": p2}, true), a):
			return false
	return true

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
	var w_aim := hi - lo + st   # the plan's width, for the green check's margin; qwidth keeps the quick window for the
	# lessons' aim tolerance (tol), which the full simulation's narrower measure made strict (second review F56-1)
	# the line where the full simulation leaves the green check room (see _green_window)
	var gw := await _green_window(t, sh, t.aim if absf(aim - t.aim) < .005 else aim, true)
	var repaced := false
	if not gw.is_empty():
		aim = gw.aim
		w_aim = gw.width
		if absf(float(gw.power) - float(t.power)) > 1e-6:   # a rail ball's pace with room: rebuilt below at it
			repaced = true
			sh.power = float(gw.power)
	if not repaced and absf(aim - t.aim) < .005 and (gw.is_empty() or absf(float(gw.aim) - float(t.aim)) < 1e-6):
		return t.merged({"width": w_aim if not gw.is_empty() else maxf(t.get("width", 0.0), w_aim), "qwidth": hi - lo + st}, true)
	var r := await _full(sh.merged({"angle": aim}))
	var j = _judge(r, t)
	if j == null:
		return t
	if float(t.get("freed", 0.0)) > 0 and _freed_value(r.end) <= 0:
		return t   # a breakout: the window's middle no longer frees the stuck ball, the checked aim does
	var cf: Dictionary = r.end[0]
	var n_ids := _next_ids(j)
	# the window's middle must not knock a ball the player needs next when the stroke as chosen does not (Fable review
	# R19-1, table 24: the full screw's middle aim moved the 8 by 9.6 cm)
	if not j.win:
		var game: String = S.get("game", "eight")
		if _kiss_keep(r.events, int(t.pot), n_ids, game, float(t.get("cluster", 0.0)), S.objects, r.end) < 1.0:
			var r0 := await _full(sh.merged({"angle": t.aim, "power": float(t.power)}, true))   # the stroke returned: its own pace (review R57-3)
			var j0 = _judge(r0, t)
			if j0 != null and _kiss_keep(r0.events, int(t.pot), _next_ids(j0), game, float(t.get("cluster", 0.0)), S.objects, r0.end) >= 1.0:
				return t
	var nx: Dictionary = {"e": 1.0, "info": null} if j.win else _ease(cf, n_ids, _objects_of(r.end), snooker, ONLY)
	var obj_path = t.get("objPath")
	var kiss_ball = t.get("kiss_ball")
	var mode_now: String = str(t.mode)
	if mode_now == "direct" and _kiss_of(r.events, int(t.pot)) != null:
		mode_now = "kiss"   # a plain pot whose centred stroke glances off another ball on the way in
	if mode_now == "kiss":
		var kp = _kiss_path(r.events, t)
		if kp != null:
			obj_path = kp.path
			kiss_ball = kp.other
		else:
			# the centred stroke no longer glances off anything: a plain pot, with no kiss point drawn (first review R49-2)
			mode_now = "direct"
			obj_path = null
			kiss_ball = null
	if t.mode == "bank":
		for e in r.events:
			if e.type == "rail" and int(e.ball) == int(t.pot) and not e.jaw:
				var b = _ball_at(int(t.pot))
				obj_path = [{"x": b.x, "y": b.y}, {"x": e.get("bx", e.x), "y": e.get("by", e.y)}, _pt(int(t.pocket))]
				break
	var updated := t.merged({"aim": aim, "power": sh.power, "width": w_aim, "qwidth": hi - lo + st, "finish": {"x": cf.x, "y": cf.y}, "next": nx.info, "ease": nx.e, "win": j.win, "objPath": obj_path, "kiss_ball": kiss_ball, "mode": mode_now, "rate": null}, true)
	await _rate_of(updated)
	return updated

## A kiss pot: after the white hits it, the ball COACH pots glances off another ball on its way in. It goes down as
## its own kind with its real path drawn (a kiss used to be filed as a plain pot with a straight arrow to the pocket,
## so the player lined up the straight pot and the green never came, owner 2026-12-23).
static func _kiss_of(events: Array, pot: int):
	var t0 := -1.0
	var start = null   # the pot ball where the white first touched a ball
	var t_pot := INF
	for e in events:
		if e.type == "pot" and int(e.ball) == pot:
			t_pot = float(e.t)
			break
	for e in events:
		if e.type != "contact":
			continue
		var bs: Array = e.balls.map(func(v): return int(v))
		if t0 < 0.0:
			if 0 in bs:
				t0 = float(e.t)
				start = _pos_of(e, pot)
			continue
		if float(e.t) > t_pot:
			break
		if pot in bs and not (0 in bs):
			var at = _pos_of(e, pot)
			# a push against a ball it was already touching (a red off the side of the pack) is no kiss: the pot ball
			# has to have travelled a ball's radius first (first review R49-4)
			if at != null and start != null and Vector2(float(at[0]) - float(start[0]), float(at[1]) - float(start[1])).length() < Phys.R:
				continue
			var other: int = bs[0] if bs[1] == pot else bs[1]
			return {"other": other, "at": {"x": float(at[0]) if at != null else float(e.x), "y": float(at[1]) if at != null else float(e.y)}}
	return null

## A ball's position in a contact event (its keys may be ints, floats or strings after JSON).
static func _pos_of(e: Dictionary, id: int):
	var pos: Dictionary = e.get("pos", {})
	for k in pos:
		if int(k) == id:
			return pos[k]
	return null

func _kiss_path(events: Array, t: Dictionary):
	var k = _kiss_of(events, int(t.pot))
	var b = _ball_at(int(t.pot))
	if k == null or b == null:
		return null
	return {"path": [{"x": b.x, "y": b.y}, k.at, _pt(int(t.pocket))], "other": k.other}

func _mk(best0: Dictionary, skipped) -> Dictionary:
	var best: Dictionary = best0 if best0.get("recentred", false) else await _recentre(best0)
	if best0.get("recentred", false) and best.get("aim") != null:
		# a stroke checked as it stands (a route's own aim): its line stays, its width becomes the full simulation's so
		# the green check's margin fits it
		var gw := await _green_window(best, {"power": best.power, "top": best.top, "side": best.get("side", 0.0)}, float(best.aim), false)
		if not gw.is_empty():
			best = best.merged({"width": gw.width}, true)
	# the pull's frame, and COACH's pace moved to its middle where that gives the player room both sides
	var cb := await _centre_pace(best)
	best = cb.best
	var band: Array = cb.band
	# Show the pot and the next clear option from its simulated finish; replan after the actual shot.
	var route := [best.pot]
	# the "2" is only a simulated next shot (second review R2-1); free-table practice has no referee to check it
	if best.get("next") != null and (best.get("next_checked", false) or M == null):
		route.append(best.next.id)
	route_checked = 0
	route_strokes = []
	route_clears = false
	# every game and mode (user 2026-12-17: practice, 1-on-1, tournament, online and snooker); lessons keep their drill
	if lesson == null and ask == null and not S.get("short_route", false):
		route = await _clear_order(best, route)
	# the white's own path after it hits the first ball, in the shown stroke's own simulation (cached): a cushion or a
	# second ball on the way makes its end point say nothing about what the spin did (handoff D, first review R37-1)
	var white_clean := false
	if best.get("finish") is Dictionary:
		var rw := await _full({"angle": best.aim, "power": best.power, "top": best.top, "side": best.get("side", 0.0)})
		white_clean = _white_clean(rw.get("events", []))
	# the cut the card describes (a sweep stroke has no geometry of its own: 0 there means unknown, not straight)
	var cut: float = float(best.get("cut", 90.0))
	if best.get("sweep", false):
		cut = 90.0
		var pb = _ball_at(int(best.pot))
		if best.get("mode") == "direct" and pb != null:
			var g = _geom(S.cue, pb, int(best.pocket), S.objects)
			if g != null:
				cut = float(g.cut)   # practice: every ball numbered in COACH's clearance order
	return {"pw_band": band, "frees": float(best.get("freed", 0.0)) > 0, "kind": "pot", "mode": best.mode, "pot": best.pot, "objPath": best.get("objPath"), "kiss_ball": best.get("kiss_ball"), "id": best.id, "pocket": best.pocket, "aim": best.aim,
		"power": best.power, "top": best.top, "side": best.get("side", 0.0), "tol": clampf(float(best.get("qwidth", best.get("width", 0.0))) / 3.0, .12, .45), "width": best.get("width"), "finish": best.finish, "cut": cut,
		"rate": best.rate, "next": best.get("next"), "next_checked": best.get("next_checked", false), "route_checked": route_checked if route_checked > 2 else (2 if best.get("next_checked", false) and route.size() > 1 and best.get("next") != null and int(route[1]) == int(best.next.id) else 1), "route_strokes": route_strokes if route_checked > 2 else [], "route_clears": route_clears, "next_stroke": best.get("next_stroke") if best.get("next_checked", false) else null, "route": route, "win": best.get("win", false), "ease": best.get("ease"), "zone": best.get("zone"),
		"nn_leave": best.get("nn_leave", best.get("ease", 0.0)), "nn_tip": best.get("nn_tip", ""), "prefer_why": best.get("prefer_why"), "white_clean": white_clean, "from": S.cue.duplicate(),
		"spread": best.get("spread"), "skipped": skipped if skipped != null and skipped.rate < best.rate else null, "sims": sims}

## The pull's frame (owner 2026-12-24: "the pull and release should have a frame or benchmark like the spin, so even
## if a player pull below or a little above the coach pull %, the cue ball will still be in a perfect postion"): the
## paces around COACH's own (PACE_BAND_STEPS: 0.2, then half a point apart out to 10, on the pull's 0.1 grid; the 0.1
## pulls inside the last step are checked too) at which the real
## stroke still pots this ball without a foul AND still leaves the next ball easy (_band_need: at most PACE_BAND_DROP
## less ease than COACH's pace leaves, and never under half of it; not snookered on it). COACH's pace sits on a peak
## of the leave, so "80% of the peak" left most frames a quarter point wide (8-ball table: 0.82 at 33%, 0.73 at
## 32.75%); 0.2 of ease is about 14 degrees more cut on the next ball, still a comfortable pot. Each end is also played with the spin a green SPIN mark still
## allows (PACE_BAND_SPIN either way, those COACH's own pace survives) and pulled in until it holds there too. Nothing in the frame is unchecked: a
## frame of [pw, pw] says any mis-pull loses the leave (first review R60-1: padded and half-point paces missed the
## pot; R60-4: the ends failed at the spin still shown green). When COACH's own pace leaves its next ball poor
## (PACE_BAND_POOR), any ball on counts; poor too, there is no frame ([]) and the pull keeps the old +-3 (R60-2: the
## frame opened to +-10 just where the position was worst). The power bar draws the frame and the pull goes green
## anywhere in it; a fixed +-3 went green on a pace that spoiled the leave on 82% of pots (probe, 324 8-ball pots).
const PACE_BAND_STEPS := [.2, .5, 1.0, 1.5, 2.0, 2.5, 3.0, 3.5, 4.0, 4.5, 5.0, 5.5, 6.0, 6.5, 7.0, 7.5, 8.0, 8.5, 9.0, 9.5, 10.0]
const PACE_BAND_DROP := .2
const PACE_BAND_POOR := .1
const PACE_BAND_SPIN := .25
const PACE_BAND_CAP := 60   # simulations for one frame (second review F60-8: up to 90 seen, 215 possible)
const PACE_CENTRE_GAIN := .5   # room gained on the tight side before COACH's pace moves to the frame's middle
const PACE_CENTRE_KEEP := .05  # the middle's next shot may leave at most this much less than COACH's pace did
const PACE_CENTRE_LEAVE := 40  # next-shot strokes tried from the middle's leave (the plan's own search, capped)
func _pace_band(t: Dictionary) -> Array:
	var pw := float(t.power)
	var nid := -1
	if t.get("next") is Dictionary and t.next.get("id") != null:
		nid = int(t.next.id)
	var s0 := sims
	var r0 := await _full(_band_stroke(t, pw, 0.0, 0.0))
	var base = _band_leave(r0, t, nid)
	if base != null and float(base) >= 0 and float(base) < PACE_BAND_POOR and nid >= 0:
		nid = -1
		base = _band_leave(r0, t, nid)
	if base == null or (float(base) >= 0 and float(base) < PACE_BAND_POOR):
		return []
	var need := _band_need(base)
	# the spin errors COACH's own pace survives: an end must survive the same ones (one COACH's pace does not is the
	# spin's fault, not the pull's: side -0.75 for -0.5 misses the pot at any pace)
	var spins := []
	var all_spins := [[PACE_BAND_SPIN, 0.0], [-PACE_BAND_SPIN, 0.0]]
	if float(t.get("side", 0.0)) != 0.0:
		all_spins.append_array([[0.0, PACE_BAND_SPIN], [0.0, -PACE_BAND_SPIN]])
	for sp in all_spins:
		if await _band_ok(t, pw, sp[0], sp[1], nid, need):
			spins.append(sp)
	var ends := []
	for sgn in [-1.0, 1.0]:
		var k := -1   # the last step that holds (-1: COACH's own pace)
		for i in PACE_BAND_STEPS.size():
			var p2: float = pw + sgn * float(PACE_BAND_STEPS[i])
			if sims - s0 > PACE_BAND_CAP or p2 < 2.0 or p2 > 100.0 or not await _band_ok(t, p2, 0.0, 0.0, nid, need):
				break   # past the cap the frame proven so far stands (second review F60-8)
			k = i
		while k >= 0:
			var p3: float = pw + sgn * float(PACE_BAND_STEPS[k])
			var held := true
			for sp in spins:
				if not await _band_ok(t, p3, sp[0], sp[1], nid, need):
					held = false
					break
			if held:
				break
			k -= 1
		# every pull the game can make (0.1 apart) between the last two steps holds too: a hole there was green
		# (second review F60-4)
		var end_off: float = float(PACE_BAND_STEPS[k]) if k >= 0 else 0.0
		var prev_off: float = float(PACE_BAND_STEPS[k - 1]) if k >= 1 else 0.0
		var g_off := snappedf(prev_off + .1, .1)
		while g_off < end_off - 1e-6 and sims - s0 <= PACE_BAND_CAP:
			if not await _band_ok(t, pw + sgn * g_off, 0.0, 0.0, nid, need):
				end_off = snappedf(g_off - .1, .1) if g_off - .1 > prev_off + 1e-6 else prev_off
				break
			g_off = snappedf(g_off + .1, .1)
		# an end the 0.1 check pulled in holds at the spin errors too (back along the grid until it does)
		while end_off > 1e-6 and k >= 0 and absf(end_off - float(PACE_BAND_STEPS[k])) > 1e-6:
			var held2 := true
			for sp in spins:
				if not await _band_ok(t, pw + sgn * end_off, sp[0], sp[1], nid, need):
					held2 = false
					break
			if held2:
				break
			end_off = maxf(0.0, snappedf(end_off - .1, .1))
		ends.append(pw + sgn * end_off)
	prof["band_sims"] = int(prof.get("band_sims", 0)) + sims - s0
	return ends

## COACH's pace on the edge of its frame leaves the player no room on one side (owner 2026-12-24, shown NOW and
## PROPOSED: "proposed is fine"; both reviews R60-3 / F60-1: 18% of pots). The pace moves to the frame's middle (on
## the 0.1 grid) when, cheapest check first:
##  - that gains PACE_CENTRE_GAIN on the tight side and the middle's leave is no worse than PACE_CENTRE_KEEP;
##  - COACH's own line still goes green there (the line a hair either side pots: second review F61-1);
##  - a small miss-hit loses the white no more often than at COACH's pace (_err_scratch: first review R61-2);
##  - the frame measured round the middle is roomier on its tight side AND no narrower in all (R61-1: a better leave
##    raised the bar and 10 points of green became 1);
##  - with a checked next shot, COACH plans that shot again from where the white stops at the middle, with the same
##    search that found it (_verified_leave_run, within what is left of the follow-up budget: R61-4), and keeps the
##    move only when one checks out and leaves at least as much less PACE_CENTRE_KEEP (before the winning ball any pot
##    of it scores 1.0, so there the middle's own leave check above is the guard: R61-6). Re-aiming the old next
##    stroke kept it potting but lost its position, and the route after it broke (coach_route_checked).
## A new next ball drops the card's tip, which spoke of the old one (R61-3). {best, band}.
func _centre_pace(best: Dictionary) -> Dictionary:
	var band := await _pace_band(best)
	# not moved: the stroke that sets up the winning ball (proven at its exact stroke: second review F61-6), and a
	# stroke that splits a cluster or frees a stuck ball (where they go depends on the pace: F61-3)
	if band.size() != 2 or lesson != null or ask != null or best.get("win", false) or best.get("final_position", false) \
			or float(best.get("cluster", 0.0)) > 0 or float(best.get("freed", 0.0)) > 0:
		return {"best": best, "band": band}
	var pw := float(best.power)
	var lo: float = band[0]
	var hi: float = band[1]
	var mid := snappedf((lo + hi) / 2.0, .1)
	var room0 := minf(pw - lo, hi - pw)
	if minf(mid - lo, hi - mid) < room0 + PACE_CENTRE_GAIN:
		return {"best": best, "band": band}
	var checked: bool = best.get("next_checked", false)
	if checked and M == null:
		return {"best": best, "band": band}   # a free table's checked next comes from its route: not re-planned here
	var nid := -1
	if best.get("next") is Dictionary and best.next.get("id") != null:
		nid = int(best.next.id)
	var base = _band_leave(await _full(_band_stroke(best, pw, 0.0, 0.0)), best, nid)
	var rm := await _full(_band_stroke(best, mid, 0.0, 0.0))
	var em = _band_leave(rm, best, nid)
	if base == null or em == null or float(em) < float(base) - PACE_CENTRE_KEEP:
		return {"best": best, "band": band}
	var moved := best.merged({"power": mid, "finish": {"x": rm.end[0].x, "y": rm.end[0].y}}, true)
	# COACH's own line still goes green at the middle: the game checks it a hair either side (coach_ai aim_margin), and
	# a narrow window shifts with the pace (second review F61-1: 9-ball, 36 -> 33.8, one side missed)
	var gm := minf(GREEN_ROOM, float(best.width) / 4.0) if best.get("width") != null and float(best.width) > 0 else GREEN_ROOM
	var sh_mid := {"power": mid, "top": float(best.top), "side": float(best.get("side", 0.0))}
	if not (await _pots_at(best, sh_mid, float(best.aim) - gm) and await _pots_at(best, sh_mid, float(best.aim) + gm)):
		return {"best": best, "band": band}
	await _err_scratch(best)
	await _err_scratch(moved)
	if int(moved.get("err_scratch", 0)) > int(best.get("err_scratch", 0)):
		return {"best": best, "band": band}
	var band2 := await _pace_band(moved)
	if not _roomier(band, pw, band2, mid):
		return {"best": best, "band": band}
	if checked:
		var verdict: Dictionary = Rules.resolve_shot(M, S.objects, rm)
		if verdict.get("foul") or verdict.get("winner") != null or verdict.get("turn") != me:
			return {"best": best, "band": band}
		var remaining := _objects_of(rm.end)
		if snooker and verdict.get("respot", []).size() > 0:
			Rules.respot_colours(remaining, verdict.respot, rm.end[0])
		var allow := mini(PACE_CENTRE_LEAVE, leave_budget + recheck_sims() - _leave_sims)
		if allow < 6:
			return {"best": best, "band": band}   # no follow-up budget left to prove a next shot from the middle
		var v := await _verified_leave_run(rm.end[0], remaining, verdict, -1, allow)
		var on_ids: Array = Rules.legal_targets(verdict, remaining)
		if v.get("info") == null or (on_ids.size() and Rules.blocked(rm.end[0], remaining, on_ids)) \
				or float(v.e) < float(best.get("ease", 0.0)) - PACE_CENTRE_KEEP:
			return {"best": best, "band": band}   # no next shot as good from the middle: COACH keeps its pace
		moved.next = v.info
		moved.ease = v.e
		moved.next_stroke = v.stroke
		moved.next_ids = on_ids
		if int(v.info.id) != nid:
			moved.nn_tip = ""   # the tip spoke of the old next ball
			moved.erase("nn_leave")
			band2 = await _pace_band(moved)   # the frame keeps this new next ball easy
			if not _roomier(band, pw, band2, mid):
				return {"best": best, "band": band}
	moved.rate = null   # the pot's odds at the new pace (second review F61-2)
	await _rate_of(moved)
	prof["pace_centred"] = int(prof.get("pace_centred", 0)) + 1
	return {"best": moved, "band": band2}

## The frame round the moved pace gives the player more room: PACE_CENTRE_GAIN more on its tight side, and no
## narrower in all (first review R61-1).
static func _roomier(band: Array, pw: float, band2: Array, mid: float) -> bool:
	if band2.size() != 2:
		return false
	var room0 := minf(pw - float(band[0]), float(band[1]) - pw)
	var room2 := minf(mid - float(band2[0]), float(band2[1]) - mid)
	return room2 >= room0 + PACE_CENTRE_GAIN - 1e-6 and float(band2[1]) - float(band2[0]) >= float(band[1]) - float(band[0]) - 1e-6

static func _band_need(base) -> float:
	return maxf(float(base) - PACE_BAND_DROP, float(base) * .5) if base != null and float(base) >= 0 else -1.0

func _band_stroke(t: Dictionary, pw: float, dtop: float, dside: float) -> Dictionary:
	# the tip as the physics plays it (it stops at 2 cm), as _robust plays a person's spin error
	var tip := Vector2(float(t.get("side", 0.0)) + dside, float(t.top) + dtop).limit_length(2.0)
	return {"angle": float(t.aim), "power": pw, "top": tip.y, "side": tip.x}

func _band_ok(t: Dictionary, pw: float, dtop: float, dside: float, nid: int, need: float) -> bool:
	var e = _band_leave(await _full(_band_stroke(t, pw, dtop, dside)), t, nid)
	return e != null and float(e) >= need

## The leave a stroke's result gives for the pull's frame: null if the ball does not drop (or a foul), 1.0 for a
## frame-winning pot, -1.0 when nothing is on next (any pace that pots will do), else the ease of the next ball
## (COACH's planned one when it has one, else any it is on), 0 when snookered on it.
func _band_leave(r: Dictionary, t: Dictionary, nid: int):
	var j = _judge(r, t)
	if j == null:
		return null
	if j.win:
		return 1.0
	var ids: Array = [nid] if nid >= 0 and j.next.map(func(v): return int(v)).has(nid) else j.next
	if ids.is_empty():
		return -1.0
	var eo := _objects_of(r.end)
	if Rules.blocked(r.end[0], eo, ids):
		return 0.0
	return float(_ease(r.end[0], ids, eo, snooker, ONLY).e)

## Practice (user 2026-12-15): the order COACH would clear the table in, after this pot and its planned next ball.
## The first balls are a CHECKED route (handoff F2, 2026-12-16): real simulated shots from the layout each pot
## really leaves, every one refereed, with all other balls where they finish (_checked_route); "route_checked" counts
## them. With few balls left the check runs to the last ball; otherwise only the checked depth is claimed. The rest
## is an ESTIMATED order drawn dimmer (review R2): from where the white stops, the easiest open ball next (the white
## then taken to stop near where it struck that ball), and so on. 8-ball / UK: this pot's group, the 8 last;
## 9-ball: lowest to highest; free table: every ball.
var route_checked := 0         # how many balls of the last route are real simulated, refereed shots (0: not run)
var route_strokes: Array = []  # the strokes that pot the last route_strokes.size() checked balls (after 1, or a checked 2)
var route_clears := false      # the checked route pots the last ball (never claimed from an estimate)
var _fine := false             # check_route: the route is checked; a plan itself keeps the estimate (never waits)
func _clear_order(best: Dictionary, route: Array) -> Array:
	var first := int(route[0])
	route_checked = 0
	route_strokes = []
	route_clears = false
	if best.get("win", false):
		route_checked = 1
		route_clears = true
		return [first]   # this shot wins the frame (a 9-ball combo on the 9): nothing to number after it
	if snooker:
		return await _snooker_order(best, route)
	var after: Array = S.objects
	var chain = null
	if best.has("aim"):
		var res := await _full({"angle": best.aim, "power": best.power, "top": best.get("top", 0.0), "side": best.get("side", 0.0)})
		after = _objects_of(res.end)
		if _fine:
			chain = await _checked_route(best, route, res)
	var left: Array = after.filter(func(b): return _on(b) and int(b.id) != 0 and int(b.id) != first)
	var nine: bool = S.get("game", "eight") == "nine"
	var free: bool = S.get("free_table", false)
	var ids: Array = left.map(func(b): return int(b.id))
	if nine:
		ids.sort()
		if chain != null and chain.seq.size() > 1:
			# lowest first after the checked part, from the balls that part really leaves on the table
			route_checked = chain.seq.size()
			route_strokes = chain.strokes
			route_clears = chain.done
			var rest: Array = [] if chain.done else chain.objects.filter(func(b): return _on(b) and int(b.id) != 0).map(func(b): return int(b.id))
			rest.sort()
			return chain.seq + rest.filter(func(i): return not (i in chain.seq))
		return [first] + ids
	if first == 8 and not free:
		return [8]
	if not free:
		ids = ids.filter(func(i): return i != 8 and (i < 8) == (first < 8))
	else:
		ids = ids.filter(func(i): return i != 8)
	var eight_last: bool = left.any(func(b): return int(b.id) == 8)
	var order := [first]
	var balls: Array = left.duplicate()
	var cue: Dictionary = best.finish
	if chain != null and chain.seq.size() > 1:
		# the checked part first, then the estimate goes on from the layout it really leaves
		order = chain.seq.duplicate()
		route_checked = order.size()
		route_strokes = chain.strokes
		route_clears = chain.done
		if chain.done:
			return order
		cue = chain.cue
		balls = chain.objects.filter(func(b): return _on(b) and int(b.id) != 0)
		ids = ids.filter(func(i): return not (i in order) and _find_live(balls, i) != null)
		eight_last = eight_last and not (8 in order) and _find_live(balls, 8) != null
		route = [first]
	while not ids.is_empty():
		var nxt := -1
		var pocket = null
		if order.size() == 1 and route.size() > 1 and int(route[1]) in ids:
			nxt = int(route[1])   # the next ball the simulated leave found
			pocket = best.next.get("pocket") if best.get("next") != null else null
		else:
			var e := _ease(cue, ids, balls, false)
			if e.info != null:
				nxt = int(e.info.id)
				pocket = e.info.pocket
			else:   # nothing open from here: the nearest ball (a later shot would play position for it)
				var near := INF
				for id in ids:
					var b = _find_live(balls, id)
					if b != null and _dist(cue, b) < near:
						near = _dist(cue, b)
						nxt = id
		if nxt < 0:
			break
		order.append(nxt)
		ids.erase(nxt)
		var nb = _find_live(balls, nxt)
		if nb != null:
			cue = {"x": nb.x, "y": nb.y}
			if pocket != null:
				var pk := _pt(int(pocket))
				var L := _hyp(pk.x - nb.x, pk.y - nb.y)
				if L > 0:
					cue = {"x": nb.x - (pk.x - nb.x) / L * 2 * R, "y": nb.y - (pk.y - nb.y) / L * 2 * R}
		balls = balls.filter(func(b): return int(b.id) != nxt)
	if eight_last:
		order.append(8)
	return order

## Snooker (user 2026-12-17): the order after this pot, red and colour in turn while reds are left, then the colours
## yellow to black. The checked part comes first (_checked_route: every pot refereed, each colour put back on its
## spot as the referee asks); then an estimate from the layout it leaves: the easiest red, the colour that is easy
## and worth most (respotted, so it can come up again), and so on. A full frame is up to 36 pots: with reds left the
## numbers stop at SNOOKER_SHOWN; with two reds or fewer the order runs to the black.
const SNOOKER_SHOWN := 8   # a colour comes back every other pot: more numbers crowd the black (review R24-F2)
func _snooker_order(best: Dictionary, route: Array) -> Array:
	var first := int(route[0])
	var objs: Array = S.objects.map(func(b): return b.duplicate())
	var cue: Dictionary = best.get("finish", S.cue)
	var chain = null
	if best.has("aim"):
		var res := await _full({"angle": best.aim, "power": best.power, "top": best.get("top", 0.0), "side": best.get("side", 0.0)})
		objs = _objects_of(res.end).map(func(b): return b.duplicate())
		cue = res.end[0]
		if _fine:
			chain = await _checked_route(best, route, res)
	for b in objs:
		if int(b.id) == first:
			b.active = false
	var reds_left := func(list: Array) -> bool: return list.any(func(b): return _on(b) and int(b.id) <= 15)
	# the phase after this pot, as the referee moves it on (a free ball in the red phase counts as a red)
	var was: String = M.get("phase", "red") if M != null else ("red" if first <= 15 else "clearance")
	# a free ball (after a foul that left a snooker) scores as the ball on and goes back on its spot (review R24-F1)
	var free: bool = M != null and M.get("freeBall") != null and int(M.freeBall) == first
	var phase := "colour" if was == "red" else ("red" if reds_left.call(objs) else "clearance")
	var clr := 16
	if was == "clearance":
		clr = int(M.get("clearance", 16)) if free and M.get("clearance") else first + 1
	if first >= 16 and (was == "colour" or free):
		Rules.respot_colours(objs, [first], cue)   # the colour after a red (the last red too) goes back on its spot
	var order := [first]
	if chain != null and chain.seq.size() > 1:
		order = chain.seq.duplicate()
		route_checked = order.size()
		route_strokes = chain.strokes
		route_clears = chain.done
		if chain.done:
			return order
		cue = chain.cue
		objs = chain.objects.map(func(b): return b.duplicate())
		phase = str(chain.m.get("phase", "red")) if chain.m != null else phase
		clr = int(chain.m.get("clearance", 16)) if chain.m != null and chain.m.get("clearance") else 16
		route = [first]
	var cap: int = SNOOKER_SHOWN if objs.filter(func(b): return _on(b) and int(b.id) <= 15).size() > 2 else 40
	while order.size() < cap:
		var balls: Array = objs.filter(func(b): return _on(b))
		var ids: Array
		if phase == "red":
			ids = balls.filter(func(b): return int(b.id) <= 15).map(func(b): return int(b.id))
		elif phase == "colour":
			ids = balls.filter(func(b): return int(b.id) >= 16).map(func(b): return int(b.id))
		else:
			ids = [clr] if balls.any(func(b): return int(b.id) == clr) else []
		if ids.is_empty():
			break
		var nxt := -1
		var pocket = null
		if order.size() == 1 and route.size() > 1 and int(route[1]) in ids:
			nxt = int(route[1])   # the next ball the simulated leave found
			pocket = best.next.get("pocket") if best.get("next") != null else null
		elif phase == "colour":
			var top := -1.0
			for id in ids:
				var g := _ease(cue, [id], balls, true)
				var v: float = float(g.e) * (.6 + .4 * Rules.snooker_value(id) / 7.0)
				if g.info != null and v > top:
					top = v
					nxt = id
					pocket = g.info.pocket
		else:
			var e := _ease(cue, ids, balls, true)
			if e.info != null:
				nxt = int(e.info.id)
				pocket = e.info.pocket
		if nxt < 0:   # nothing open from here: the nearest legal ball (a later shot would play position for it)
			var near := INF
			for id in ids:
				var b = _find_live(balls, id)
				if b != null and _dist(cue, b) < near:
					near = _dist(cue, b)
					nxt = id
		if nxt < 0:
			break
		order.append(nxt)
		var nb = _find_live(balls, nxt)
		if nb != null:
			cue = {"x": nb.x, "y": nb.y}
			if pocket != null:
				var pk := _pt(int(pocket))
				var L := _hyp(pk.x - nb.x, pk.y - nb.y)
				if L > 0:
					cue = {"x": nb.x - (pk.x - nb.x) / L * 2 * R, "y": nb.y - (pk.y - nb.y) / L * 2 * R}
		if phase == "red":
			nb.active = false
			phase = "colour"
		elif phase == "colour":
			nb.active = false
			Rules.respot_colours(objs, [nxt], cue)   # the colour goes back on its spot (review R24-F3)
			phase = "red" if reds_left.call(objs) else "clearance"
			clr = 16
		else:
			nb.active = false
			clr = nxt + 1
	return order

## The checked clearance route for a plan already shown (handoff F2), run by COACH behind the advice so the shot never
## waits for it (on a phone the plan's fine pass is often cut off at its time limit). Every game and mode (user
## 2026-12-17), refereed with the match's own rules; lessons keep their drill. Returns
## {route, route_checked, route_strokes, route_clears} to merge into the plan, or {} when there is nothing to check.
func check_route(state: Dictionary, match_in, p: Dictionary) -> Dictionary:
	_slice = Time.get_ticks_msec()
	sims = 0
	_full_cache = {}
	S = state
	M = match_in
	var game: String = state.get("game", match_in.game if match_in != null else "eight")
	if game == "" or p.get("kind") != "pot" or not p.has("aim") or state.get("lesson") != null or state.get("short_route", false):
		return {}
	Phys.set_table_profile(game)
	R = Phys.R
	W = Phys.W
	H = Phys.H
	snooker = game == "snooker"
	me = M.get("turn", "human") if M != null else "human"
	live = state.objects.filter(func(b): return _on(b))
	var best := {"aim": p.aim, "power": p.power, "top": p.get("top", 0.0), "side": p.get("side", 0.0), "pocket": p.get("pocket"), "id": p.id,
		"pot": p.pot, "mode": p.get("mode", "direct"), "win": p.get("win", false), "finish": p.get("finish", state.cue), "next": p.get("next"),
		"next_checked": p.get("next_checked", false), "next_stroke": p.get("next_stroke")}
	var route := [int(p.pot)]
	if best.next != null and (best.next_checked or M == null):
		route.append(int(best.next.id))
	_fine = true
	route = await _clear_order(best, route)
	_fine = false
	if stop:
		return {}
	# more than the plan already claimed (1, or a checked 2 with its own proving stroke): the beam's count and strokes
	var base := int(p.get("route_checked", 1))
	var more: bool = route_checked > base
	return {"route": route, "route_checked": route_checked if more else base, "route_strokes": route_strokes if more else [], "route_clears": route_clears, "route_sims": sims}

## The checked route (handoff F2): from the layout this pot really leaves (and the checked 2's stroke, replayed), a
## small beam of real simulated states: each state keeps every ball where it finished, the referee's match state and
## its legal balls. Each step is a pot a player can aim (_aimable: it drops at two aims 0.3 degrees apart and at the
## one between them), refereed like the
## real shot (no foul, still my turn, or the frame won). With ROUTE_FULL balls or fewer to go it runs to the last
## ball; with more, ROUTE_DEPTH steps. ROUTE_BUDGET simulations at most, yielding like the rest of the plan.
## Returns null (nothing checked past 1) or {seq: [1, 2, ...], strokes, cue, objects, done}.
const ROUTE_BUDGET := 320
## snooker: a full table's simulation costs about twice a pool table's, and the check runs while the player aims
## (review R24-S1: 2.1 s for 280 sims on desktop with 15 reds): half the simulations, about the same time as pool
const ROUTE_BUDGET_SNOOKER := 160
static func route_budget(game: String) -> int:
	return ROUTE_BUDGET_SNOOKER if game == "snooker" else ROUTE_BUDGET
const ROUTE_FULL := 4
const ROUTE_DEPTH := 3
const ROUTE_BEAM := 2
const ROUTE_PAIRS := 3
const ROUTE_AIM_STEP := .3
const ROUTE_AIMS := [0, 1, -1, 2, -2, 3, -3]   # steps of ROUTE_AIM_STEP degrees off the geometric aim, nearest first
const ROUTE_STROKES := [[34.0, 0.0], [44.0, -.5], [44.0, .45], [26.0, .25], [58.0, -.3]]
func _checked_route(best: Dictionary, route: Array, res: Dictionary):
	var first := int(route[0])
	var start := {"cue": S.cue, "objects": S.objects, "m": M}
	var one = _route_step(start, first, int(best.get("pocket", -1)), res, int(best.get("id", first)))
	if one == null:
		return null
	var node := {"cue": one.cue, "objects": one.objects, "m": one.m, "next": one.next, "seq": [first], "strokes": [], "score": 0.0, "done": one.win}
	if node.done:
		return null
	# the checked 2: its own proving stroke, replayed here so the route goes on from what it really leaves
	if route.size() > 1 and best.get("next_checked", false) and best.get("next_stroke") is Dictionary:
		var two_id := int(route[1])
		var r2 := await _sim_from(node.cue, node.objects, best.next_stroke)
		var two = _route_step(node, two_id, -1, r2)
		if two == null:
			return null
		node = {"cue": two.cue, "objects": two.objects, "m": two.m, "next": two.next, "seq": [first, two_id], "strokes": [], "score": 0.0, "done": two.win}
		if node.done:
			return node
	var to_go: int = _route_left(node)
	var depth: int = to_go if to_go <= ROUTE_FULL else ROUTE_DEPTH
	var s0 := sims
	var budget: int = route_budget(S.get("game", "eight"))
	var beam := [node]
	for d in depth:
		var kids := []
		for n in beam:
			for cand in _route_pairs(n):
				for sh in ROUTE_STROKES:
					if sims - s0 >= budget or stop:
						break
					var found = await _aimable(n, cand.id, cand.pocket, cand.aim, [sh[0], sh[1], 0.0], s0 + budget)
					if found == null:
						continue
					var step: Dictionary = found.step
					var c: Dictionary = found.stroke
					var done: bool = step.win or step.next.is_empty()
					var e: float = 1.0 if done else float(_ease(step.cue, step.next, step.objects.filter(func(b): return _on(b)), snooker).e)
					if snooker and cand.id >= 16:
						e *= .6 + .4 * Rules.snooker_value(cand.id) / 7.0   # a colour is worth its points, not only its ease
					kids.append({"cue": step.cue, "objects": step.objects, "m": step.m, "next": step.next, "seq": n.seq + [cand.id],
						"strokes": n.strokes + [c], "score": n.score + e, "done": done})
					break   # the first stroke that pots it for this ball and pocket
		if kids.is_empty():
			break
		kids.sort_custom(func(a, b): return a.done and not b.done or (a.done == b.done and a.score > b.score))
		beam = kids.slice(0, ROUTE_BEAM)
		node = beam[0]
		if node.done:
			break
	return node

## An aimable pot, as the plan's own sweep asks: from route state n, ball id drops in pocket at two neighbouring aims
## ROUTE_AIM_STEP apart (throw and spin move the window off the geometric line, so it is looked for either side of
## it); the stroke claimed is the one between the two, and only when it drops too. sh = [power, top, side]. Stops at sims_cap.
## Returns null or {stroke, step}.
func _aimable(n: Dictionary, id: int, pocket: int, aim: float, sh: Array, sims_cap: int, hit_id := -1):
	var hits := {}
	for k in ROUTE_AIMS:
		if sims >= sims_cap or stop:
			return null
		var a: float = aim + k * ROUTE_AIM_STEP
		var st = _route_step(n, id, pocket, await _sim_from(n.cue, n.objects, {"angle": a, "power": sh[0], "top": sh[1], "side": sh[2]}), hit_id)
		hits[k] = st
		var pair := [k - 1, k + 1].filter(func(x): return hits.get(x) != null)
		if st != null and not pair.is_empty():
			var c := {"angle": aim + (k + int(pair[0])) * ROUTE_AIM_STEP / 2, "power": sh[0], "top": sh[1], "side": sh[2]}
			var mid = _route_step(n, id, pocket, await _sim_from(n.cue, n.objects, c), hit_id)
			if mid != null:
				return {"stroke": c, "step": mid}
			# two aims pot but the one between them does not: no room to aim there, look further (review R19b: a
			# stroke on the edge of a window was claimed as checked and missed 0.15 degrees off)
	return null

## A small ending (fix brief 24 Dec section 8, phone trap 25 Dec): 3 or 4 balls to go, the 8 counted. When the pick
## leaves no checked next shot (or a weak or hooked one), every other first ball is compared too, a bank among them
## (a 25 Dec bench of 60 endings: comparing whole checked routes to the 8 as well changed 5 first balls and no
## result, for 24% more planning time, so the leave check decides).
const ENDGAME_MODES := ["direct", "bank"]   # a combination or a kiss is not a first ball to build a clearance on
const ENDGAME_WEAK := .35   # a checked leave below this is weak (the hooked-leave widening's own line)
func _endgame_on() -> bool:
	if snooker or M == null or lesson != null or ask != null or M.get("breaking", false):
		return false
	var left := _route_left({"cue": S.cue, "objects": S.objects, "m": M})
	return left >= 3 and left <= 4

## The other first balls of a small ending, one stroke each: the best already tried, else the best of the sweep.
func _endgame_options(scored: Array, tried: Array, was_seen: Callable) -> Array:
	var have := {}
	for o in scored:
		have[int(o.get("pot", -1))] = true   # a ball compared and kept; one whose strokes all fouled or missed may try another (review R64-5)
	var out := []
	var bare := []
	for b in S.objects:
		if not _on(b) or int(b.id) == 0 or not (int(b.id) in legal) or have.has(int(b.id)):
			continue
		# a stroke already compared (and dropped) is no new option: the best one not yet seen (review F64-4)
		var own: Array = _sort_desc(tried.filter(func(t): return int(t.get("pot", -1)) == int(b.id) and t.get("mode") in ENDGAME_MODES and t.get("aim") != null and not was_seen.call(t)), "score")
		if own.size():
			out.append(own[0])
		elif not tried.any(func(t): return int(t.get("pot", -1)) == int(b.id)):
			bare.append(b)   # no stroke at all from the line checks: the sweep looks for one (a bank, say)
	# the sweep at medium pace only, and only in the polish pass: a ball with no aimable pot costs all three paces
	# (1080 sims) and the quick plan is what the player waits for (review R64-1)
	if bare.size() and sweep_on and _polish and not _swept_all:
		var found := []
		for c in await _sweep(bare, [40.0]):
			if stop:
				return out
			found.append_array((await _develop([c], [[c.power, 0], [c.power, -.5], [c.power, .5], [c.power - 6, 0], [c.power + 6, 0]])).tried)
		for b in bare:
			var own: Array = _sort_desc(found.filter(func(t): return int(t.get("pot", -1)) == int(b.id) and t.get("mode") in ENDGAME_MODES and t.get("aim") != null), "score")
			if own.size():
				out.append(own[0])
	return out

## The pot before the winning ball (user 2026-12-17: "play position for the black with draw, or draw left or right,
## which keeps the cue ball behind the black"; handoff F2: verify small endgames). When the plan could not check a
## next shot from its own leave, the same ball and pocket are tried at several paces with plain, stun, draw, draw
## with left and right side and a little follow; the easiest leaves on the last ball are checked with real shots
## (an aimable pot, refereed), and the first that checks out is played. null: keep the plan.
const FINAL_PACE := [16.0, 21.0, 27.0, 33.0, 40.0, 48.0, 56.0]
## draw on the player's ruler (to 2 cm): a quarter, medium (half, user 2026-12-17: "medium is half of the ruler"),
## strong and full ("go above medium towards the end of draw"), medium and full also with left or right side; then
## follow the same way, follow with side and plain side ("do this for other cue ball physics as well")
const FINAL_SHAPES := [[0.0, 0.0], [-.5, 0.0], [-1.0, 0.0], [-1.0, .5], [-1.0, -.5], [-2.0, 0.0], [-2.0, .5], [-2.0, -.5],
	[1.0, 0.0], [2.0, 0.0], [1.0, .8], [1.0, -.8]]
const FINAL_BUDGET := 800
const FINAL_LEAVES := 4
func _final_position(sel: Dictionary):
	if lesson != null or ask != null or sel.get("mode") != "direct" or sel.get("win", false):
		return null
	if snooker and (M == null or M.get("freeBall") != null):
		return null
	if sel.get("next_checked", false) and not sel.get("hooked", false) and float(sel.get("ease", 0.0)) >= 0.55:
		return null
	if M != null and M.get("breaking", false):
		return null
	var start := {"cue": S.cue, "objects": S.objects, "m": M}
	# only the shot before the winning ball: counted first, before any simulation (review R19-O6)
	if _route_left(start) != 2:
		return null
	var cap := sims + FINAL_BUDGET
	var pot_id := int(sel.pot)
	var pot_b = _find_live(S.objects, pot_id)
	var pocket_cands := [{"pocket": int(sel.pocket), "aim": float(sel.aim), "cut": float(sel.get("cut", 0.0)), "d1": float(sel.get("d1", 0.0)), "d2": float(sel.get("d2", 0.0)), "changed": false}]
	if pot_b != null:
		for p in 6:
			if p == int(sel.pocket):
				continue
			var g = _geom(S.cue, pot_b, p, S.objects)
			if g != null and g.open and g.cut <= MAX_CUT:
				pocket_cands.append({"pocket": p, "aim": float(g.aim), "cut": float(g.cut), "d1": float(g.d1), "d2": float(g.d2), "changed": true})
	var per_pk_budget := int(ceili(float(FINAL_BUDGET) / maxf(1.0, float(pocket_cands.size()))))
	var leaves := []
	for pkc in pocket_cands:
		if stop:
			return null
		var pk_i := int(pkc.pocket)
		var pk_aim := float(pkc.aim)
		var pk_cap := mini(cap, sims + per_pk_budget)
		for pw in FINAL_PACE:
			for sh in FINAL_SHAPES:
				var found = await _aimable(start, pot_id, pk_i, pk_aim, [pw, sh[0], sh[1]], pk_cap, int(sel.id))
				if found == null:
					continue
				var step: Dictionary = found.step
				# only the pot that leaves just the winning ball
				if step.win or step.next.size() != 1 or _route_left(step) != 1:
					continue
				if step.kiss:
					continue   # the white knocks the last ball: luck, not position
				var live_objs: Array = step.objects.filter(func(b): return _on(b) and int(b.id) != 0)
				if Rules.blocked(step.cue, live_objs, step.next):
					continue
				var e := _ease(step.cue, step.next, live_objs, snooker)
				if e.info != null:
					leaves.append({"stroke": found.stroke, "step": step, "e": float(e.e), "pocket": pk_i, "cut": pkc.cut, "d1": pkc.d1, "d2": pkc.d2, "changed": pkc.changed})
	# judged like every other stroke (review R19-O3): the easiest exact leaves and the best soft one, each replayed as a
	# person plays it (human_errors); the steadiest leave first, not the one that is only good when played exactly
	leaves.sort_custom(func(a, b): return a.e > b.e)
	var short: Array = leaves.slice(0, FINAL_LEAVES)
	if not short.any(func(x): return _effort(x.stroke) <= SOFT_EFFORT):
		for lv in leaves.slice(FINAL_LEAVES):
			if _effort(lv.stroke) <= SOFT_EFFORT:
				short.append(lv)
				break
	for lv in short:
		if stop:
			return null
		var c0: Dictionary = lv.stroke
		var t := sel.merged({"aim": c0.angle, "pocket": int(lv.get("pocket", sel.pocket)), "power": c0.power, "top": c0.top, "side": c0.side, "finish": {"x": lv.step.cue.x, "y": lv.step.cue.y},
			"score": lv.e, "split": 0.0, "cluster": 0.0, "freed": 0.0}, true)
		await _robust(t)
		lv.score = float(t.score)
	short.sort_custom(func(a, b): return a.score > b.score)
	for lv in short:
		if stop:
			return null
		var node: Dictionary = lv.step
		var c: Dictionary = lv.stroke
		# the aim stays where the winning stroke below is proven (recentring would move the leave under it: review
		# R19-O5); its window is the checked one, and the pot chance is measured for this stroke, never traded away
		var base := sel.merged({"aim": c.angle, "pocket": int(lv.get("pocket", sel.pocket)), "power": c.power, "top": c.top, "side": c.side, "finish": {"x": node.cue.x, "y": node.cue.y},
			"ease": lv.e, "score": lv.score, "hooked": false, "final_position": true, "recentred": true, "width": ROUTE_AIM_STEP, "rate": null, "freed": 0.0}, true)
		if lv.get("changed", false):
			base.cut = lv.cut
			base.d1 = lv.d1
			base.d2 = lv.d2
			base.nn_tip = ""
		base.erase("zone")
		base.erase("spread")
		# a position stroke whose ball glances off another on its way in is a kiss, not the plain pot shown: such a
		# leave is skipped (second review R49-5: drawn as a straight arrow, the owner's kiss complaint)
		var rk := await _full({"angle": c.angle, "power": c.power, "top": c.top, "side": c.side})
		if _kiss_of(rk.get("events", []), int(base.pot)) != null:
			continue
		await _rate_of(base)
		if float(base.rate) < float(sel.get("rate", 0.0)) - .15:
			continue   # this leave costs too much of the pot
		if err_final:
			await _err_scratch(sel)   # a pick never compared (Clear Table, or no option scored) is measured too (review R51-4)
			await _err_scratch(base)
		if err_final and int(base.get("err_scratch", 0)) > int(sel.get("err_scratch", 0)):
			continue   # better position, but the white goes in more often on a small miss-hit
		for cand in _route_pairs(node):
			for sh in ROUTE_STROKES:
				var f = await _aimable(node, cand.id, cand.pocket, cand.aim, [sh[0], sh[1], 0.0], cap + 120)
				if f == null or not (f.step.win or (snooker and f.step.m != null and f.step.m.get("reSpottedBlack", false))):
					continue
				pick_log.append(["final_position", int(sel.pot), cand.id, snappedf(lv.e, .01), [c.power, c.top, c.side]])
				return base.merged({"next": {"id": cand.id, "pocket": cand.pocket}, "next_checked": true, "next_stroke": f.stroke}, true)
	return null

## Balls still to pot from a route state: the legal ones and those that become legal after them (8-ball: the
## group then the 8; 9-ball and a free table: every ball).
func _route_left(n: Dictionary) -> int:
	var live_ids: Array = n.objects.filter(func(b): return _on(b) and int(b.id) != 0).map(func(b): return int(b.id))
	if snooker:
		# a red and a colour for each red left (the colour back on its spot), then the six colours
		var reds: int = live_ids.filter(func(i): return i <= 15).size()
		var cols: int = live_ids.filter(func(i): return i >= 16).size()
		if reds == 0:
			return cols + (1 if n.m != null and n.m.get("phase") == "colour" else 0)   # the colour owed after the last red
		return reds * 2 + cols + (1 if n.m != null and n.m.get("phase") == "colour" else 0)
	if n.m == null or S.get("game", "eight") == "nine":
		return live_ids.size()
	var grp = n.m.get("groups", {}).get(me) if n.m.get("groups") is Dictionary else null
	if grp == null:
		return live_ids.size()
	return live_ids.filter(func(i): return i == 8 or Rules.group_of(i) == grp).size()

## The direct pots worth trying from a route state: legal ball, open line, cut a player makes; the easiest first.
func _route_pairs(n: Dictionary) -> Array:
	var out := []
	var rf := _rail_factor(n.cue)
	for id in n.next:
		var b = _find_live(n.objects, int(id))
		if b == null:
			continue
		for p in 6:
			var g = _geom(n.cue, b, p, n.objects)
			if g == null or not g.open or g.cut > MAX_CUT:
				continue
			out.append({"id": int(id), "pocket": p, "aim": float(g.aim), "e": rf * (1 - g.cut / 70.0) * (1 - .5 * minf(1, maxf(0, g.d1 - 8 * R) / (minf(W, 224) * .75)))})
	out.sort_custom(func(a, b): return a.e > b.e)
	return out.slice(0, ROUTE_PAIRS)

## One route step refereed like the real shot: null unless the ball dropped (in that pocket, when one is named),
## the white stayed up, the white hit it (or, for a combination, hit_id) first, and the referee calls no foul and leaves the table with me (or I won).
func _route_step(n: Dictionary, id: int, pocket: int, r: Dictionary, hit_id := -1):
	if r.is_empty() or r.get("end", []).is_empty():
		return null
	var c: Dictionary = r.end[0]
	var tb = _find(r.end, id)
	if not _on(c) or tb == null or _on(tb):
		return null
	if pocket >= 0 and tb.get("pocket") != null and int(tb.pocket) != pocket:
		return null
	var hit = _first_cue(r.events)
	if hit == null or not ((hit_id if hit_id >= 0 else id) in hit.balls.map(func(v): return int(v))):
		return null
	var objs := _objects_of(r.end)
	if n.m == null and snooker:
		return null   # a snooker table being set up has no phase to say which ball is on: nothing is checked
	if n.m == null:
		# a free table: no referee; 9-ball lowest first, 8-ball / UK the 8 last (as the estimated order numbers them)
		var left: Array = objs.filter(func(b): return _on(b) and int(b.id) != 0).map(func(b): return int(b.id))
		var nxt: Array
		if S.get("game", "eight") == "nine":
			nxt = [left.min()] if left.size() else []
		else:
			nxt = left.filter(func(i): return i != 8 or left.size() == 1)
		return {"cue": c, "objects": objs, "m": null, "next": nxt, "win": left.is_empty(), "kiss": _kissed(r.events, id, nxt, S.get("game", "eight"), n.objects, r.end)}
	var out: Dictionary = Rules.resolve_shot(n.m, n.objects, r.merged({"startCue": n.cue}, true))
	if out.get("foul"):
		return null
	if out.get("winner") != null:
		return {"cue": c, "objects": objs, "m": out, "next": [], "win": true} if out.winner == me else null
	if out.get("turn") != me:
		return null
	if snooker and out.get("respot", []).size():
		# the colour goes back on its spot (the referee names it; the game puts it there): the next state has it
		objs = objs.map(func(b): return b.duplicate())
		Rules.respot_colours(objs, out.respot, c)
	var nxt: Array = Rules.legal_targets(out, objs).map(func(v): return int(v))
	return {"cue": c, "objects": objs, "m": out, "next": nxt, "win": false, "kiss": not snooker and _kissed(r.events, id, nxt, S.get("game", "eight"), n.objects, r.end)}

## One simulation from any layout (the route's later states), counted and yielding like _sim; never cached (the
## cache is keyed by stroke for the plan's own layout).
func _sim_from(cue: Dictionary, objects: Array, c: Dictionary) -> Dictionary:
	if stop:
		return {}
	sims += 1
	var o := {"game": S.get("game", "eight"), "cue": cue, "objects": objects, "angle": c.get("angle", 0.0), "power": c.get("power", 40.0), "top": c.get("top", 0.0), "side": c.get("side", 0.0), "record": false}
	var r: Dictionary = sim.simulate(o) if sim else Phys.simulate(o)
	await _yield()
	return r

const CLOSED_SHAPES := [[30.0, 0.0], [40.0, .4], [50.0, .4], [50.0, -.4], [40.0, -.8], [60.0, 0.0]]
## Strokes compared when the chosen pot's best leave is poor: 6 paces x 4 tip heights, and screw / follow with side.
const WIDEN_GRID := [[22.0, -.8], [22.0, -.3], [22.0, .3], [22.0, .8], [30.0, -.8], [30.0, -.3], [30.0, .3], [30.0, .8],
	[40.0, -.8], [40.0, -.3], [40.0, .3], [40.0, .8], [52.0, -.8], [52.0, -.3], [52.0, .3], [52.0, .8],
	[64.0, -.8], [64.0, -.3], [64.0, .3], [64.0, .8], [75.0, -.8], [75.0, -.3], [75.0, .3], [75.0, .8],
	[52.0, -.8, .6], [52.0, -.8, -.6], [64.0, -.8, .6], [64.0, -.8, -.6], [75.0, -.8, .6], [75.0, -.8, -.6], [40.0, .8, .6], [40.0, .8, -.6]]

# Practice: up to two different options (another ball, or the same pot played for a different position).
## Snooker colours are worth what they score (handoff E, 2026-12-16): after a red the black is worth 5 more than the
## green, so it is preferred unless a lower colour is clearly surer or leaves the next red clearly better. Worth more
## when behind.
func _colour_value(c: Dictionary) -> float:
	# only when the colour is a free choice after a red: in the clearance one colour is on, and a free ball scores as
	# the ball on whatever its colour (review R13-3)
	if not snooker or M == null or M.get("phase") != "colour" or M.get("freeBall") != null or not VALUE.has(int(c.get("pot", -1))):
		return 0.0
	var w := .30
	if M != null and M.get("scores") is Dictionary:
		var me: String = "human" if M.get("turn", "human") == "human" else "cpu"
		var them := "cpu" if me == "human" else "human"
		if float(M.scores.get(me, 0)) < float(M.scores.get(them, 0)):
			w = .40
	# before its aim errors are tried a stroke has no pot rate yet: the cut stands in (the same scale as _ease)
	var rate := clampf(float(c.rate) if c.has("rate") else 1.0 - float(c.get("cut", 0.0)) / 70.0, 0.0, 1.0)
	return w * (VALUE[int(c.pot)] - 2) / 5.0 * rate * rate   # scale quadratically so likely misses stay penalized

func _pot_plan(best: Dictionary, top3: Array, tried: Array, skipped) -> Dictionary:
	var selected := best
	if M != null and lesson == null and ask == null:
		var strongest := -INF
		var strongest_leave := 1.0
		var seen := {}
		var options: Array = ([best] + top3).slice(0, top3.size() + 1)
		# a breakout is compared after the plain pots: their follow-up checks come first from the budget, so it cannot
		# leave them with estimated leaves (Fable review R30-1)
		options = options.filter(func(o): return not o.get("breakout", false)) + options.filter(func(o): return o.get("breakout", false))
		if options.any(func(o): return o.get("breakout", false)):
			var plain := {}
			for o in options:
				if not o.get("breakout", false):
					plain["%s/%s/%s/%s" % [o.get("pot"), o.get("pocket"), o.get("power"), o.get("top")]] = true
			prof["breakout_plain_options"] = plain.size()   # the plain pots compared beside a breakout (tests)
		# Keep to the plan shown (user 2026-12-15): the ball COACH labelled "2" last shot is compared too, and wins
		# when it is about as good, so the "2" really becomes the next "1".
		var prefer := int(S.get("prefer", -1))
		if prefer >= 0 and not options.any(func(o): return int(o.get("pot", -1)) == prefer):
			var pref := _sort_desc((top3 + tried).filter(func(t): return int(t.get("pot", -1)) == prefer), "score")
			if not pref.is_empty():
				options.append(pref[0])
		# the white must stay up on a small miss-hit too (owner 2026-12-23: "COACH guide also leads to scratch"):
		# the pot chance is measured with sims that stop when the ball drops, so a white that follows it in a
		# moment later on a hair of aim error was never seen
		# (measured on each compared stroke below, after its recentring; a pick that still loses it gets other
		# paces and spins of the same pot compared, once)
		var scratch_tried := false
		var widened := false
		var easy_tried := false
		var widen_from := 1 << 30
		var skey := func(o: Dictionary) -> String:
			return "%s|%s|%.1f|%.0f|%.1f|%.1f" % [o.get("pot"), o.get("pocket"), float(o.get("aim", 0.0)), float(o.get("power", 0.0)), float(o.get("top", 0.0)), float(o.get("side", 0.0))]
		var scored := []   # every option that pots and keeps the turn, with its quality (review R1: re-compared after checks)
		var qual := func(c: Dictionary, e: float) -> float:
			var rw := .55 if snooker else .45
			var lw := .45 if snooker else .55
			var q: float = float(c.rate) * rw + e * float(c.get("kiss", 1.0)) * lw + _pick_bonus(c, e) - float(c.get("scratch_pen", 0.0)) - float(c.get("err_pen", 0.0)) - err_pen_w * float(c.get("human_lost", 0))
			if c.get("hooked", false):
				q -= 0.50 if _is_money_only(c.get("next_ids", [])) else 0.30
			var cut_deg := clampf(float(c.get("cut", 0.0)), 0.0, 89.0)
			var dist_sum := float(c.get("d1", 0.0)) + float(c.get("d2", 0.0))
			var c_mode := str(c.get("mode", "direct"))
			if c_mode == "combo" or c_mode == "kiss":
				q -= .18
			elif c_mode == "bank":
				q -= .14
			if snooker:
				q -= .22 * (1.0 - cos(deg_to_rad(cut_deg)))
				q -= .18 * minf(1.0, dist_sum / (W * 1.4))
			else:
				q -= .1 * (1.0 - cos(deg_to_rad(cut_deg)))
				q -= .08 * minf(1.0, dist_sum / (W * 1.6))
			# (not for a promised ball that would leave no next shot: the coach_clearance rack #3 potted its promised 3
			# with nothing left on the 5)
			if prefer >= 0 and int(c.get("pot", -1)) == prefer and float(c.get("rate", 0.0)) >= .5 and e >= PREFER_STUCK:
				q += PREFER_BONUS
			return q + _colour_value(c)
		var i := 0
		var endgame_tried := false
		while true:   # a second pass only for a small ending's other first balls (below)
			while true:
				if stop:
					return selected
				if i >= options.size():
					# Hooked-leave replays (2026-12-15): the pick only compared other balls, so a pot that leaves the player
					# snookered won when the same pot at another pace would not have. When the best leave is that poor,
					# also compare up to three other paces / spins of that pot.
					# And a much simpler pot that lost only on its leave (2026-12-16 screenshot: the pink 3 degrees into the
					# near corner left no black on the few strokes tried, so a 50-degree cut won; other strokes of the
					# straight pot leave the black just as well): its own grid of strokes is compared too, once.
					var target = null
					var hooked := false
					if not widened and (strongest_leave < .35 or selected.get("hooked", false)) and selected.get("pot") != null:
						target = selected
						hooked = true
						widened = true
					elif not easy_tried and not selected.get("win", false):
						easy_tried = true
						target = _easier_lost(scored, selected)   # null: nothing simpler lost on its leave
					if target == null and not scratch_tried and err_check and err_widen and int(selected.get("err_scratch", 0)) > 0 and selected.get("pot") != null and not selected.get("win", false):
						scratch_tried = true
						target = selected   # the white goes in on a small miss-hit: other strokes of this pot may keep it up
						prof["err_widen"] = int(prof.get("err_widen", 0)) + 1
					if target == null:
						break
					widen_from = mini(widen_from, options.size())
					var same := tried.filter(func(t): return t.get("pot") == target.get("pot") and t.get("pocket") == target.get("pocket"))
					# The few paces tried so far can all leave a hook while other strokes of the same pot do not (saved UK
					# hooked leave, 2026-12-16: 3 compared, all hooked; 41 of 94 solid strokes were not). Try a real grid.
					var base: Dictionary = target.duplicate()
					for k in ["rate", "leave_ctx", "next_stroke", "next_checked", "quality", "recentred", "ease", "next", "kiss", "breakout", "freed", "free_rate", "human_lost", "unchecked"]:
						base.erase(k)   # a widened stroke must not inherit another stroke's leave (round 5 review F5-1) or a breakout's freeing
					var grid: Array = (await _develop([base], WIDEN_GRID)).tried
					same.append_array(grid)
					# Other balls whose line only LOOKS blocked (saved UK hooked leave, 2026-12-16: the 7 into another corner,
					# 27 deg cut, "blocked" by geometry, potted over 1.8 deg and left an easy next ball): simulate up to four.
					var others := []
					for c in (_sort_desc(closed, "geo").slice(0, 4) if hooked else []):
						var w = await _window_full(c, 4, .2)
						if w != null:
							w.full_check = true
							others.append_array((await _develop([w], CLOSED_SHAPES)).tried.slice(0, 2))
					same.append_array(others)
					pick_log.append(["widen" if hooked else "widen_easier", tried.size(), same.size()])
					for t in _sort_desc(same, "score"):
						if options.size() >= i + 4:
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
				if candidate.get("breakout", false):
					prof["breakout_pick"] = prof.get("breakout_pick", 0) + 1   # a breakout weighed at the final pick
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
				await _err_scratch(candidate)   # after the verdict: a foul or a miss is dropped without its sims (review R51-5)
				var remaining := _objects_of(result.end)
				if snooker and verdict.get("respot", []).size() > 0:
					Rules.respot_colours(remaining, verdict.respot, result.end[0])
				var follow := await _verified_leave(result.end[0], remaining, verdict)
				var n_ids_pick: Array = Rules.legal_targets(verdict, remaining)
				candidate.kiss = _kiss_keep(result.events, int(candidate.pot), n_ids_pick, S.get("game", "eight"), float(candidate.get("cluster", 0.0)), S.objects, result.end)
				candidate.hooked = bool(follow.get("hooked", false))
				candidate.next_ids = n_ids_pick
				candidate.next = follow.info
				candidate.ease = follow.e
				candidate.next_checked = follow.info != null and not follow.get("estimated", false)
				candidate.next_stroke = follow.get("stroke")
				if follow.get("estimated", false):
					candidate.leave_ctx = [result.end[0], remaining, verdict]
				else:
					candidate.erase("leave_ctx")
				candidate.recentred = true   # _mk must not recentre again (that drops this verified leave)
				var quality: float = qual.call(candidate, follow.e)
				candidate.quality = quality
				scored.append(candidate)
				pick_log.append([candidate.get("id"), candidate.get("pocket"), candidate.get("rate"), snappedf(follow.e, .01), snappedf(quality, .01)])
				if quality > strongest:
					strongest = quality
					strongest_leave = follow.e
					selected = candidate
			# Second review R2-1 / review R1 (2026-12-16): once the leave budget is spent the pick compares geometric
			# estimates. The leading option's leave gets a real run, its quality is recomputed, and the options are compared
			# again, until the leader is a checked one (at most recheck_sims() simulations past the budget, three runs; a frame-winning pot needs none).
			if not selected.get("win", false) and scored.size():
				if not prof.has("leave_pick"):
					prof["leave_pick"] = _leave_sims   # the follow-up checks before the re-checks: within leave_budget (round 20; first run only, review R64-3)
				var runs := 0
				while not stop:
					scored = _sort_desc(scored, "quality")
					var lead: Dictionary = scored[0]
					if not lead.has("leave_ctx"):
						selected = lead
						break
					if runs >= 3:
						# out of checks: the best checked option, unless every check found no real next shot (below .3): a
						# bounded search finding nothing is no proof, so then the unchecked leader is played, promising no
						# next ball (round 5 review F5-2)
						var checked: Array = scored.filter(func(c): return not c.has("leave_ctx") and not c.get("unchecked", false))
						if checked.size() and float(checked[0].get("ease", 0.0)) >= .3:
							selected = checked[0]
						else:
							selected = lead
							selected.erase("leave_ctx")
							selected.next = null
							selected.next_checked = false
							selected.erase("next_stroke")
							selected.unchecked = true   # its ease is an estimate: not a checked option on a second run (review R64-2)
							selected.quality = qual.call(selected, 0.0)   # and rated as promising no next ball, no promise bonus (review F64-2)
						break
					runs += 1
					var lc: Array = lead.leave_ctx
					# its own allowance past the follow-up budget (round 20: these runs skipped the budget guard)
					var v := await _verified_leave_run(lc[0], lc[1], lc[2], -1, maxi(0, leave_budget + recheck_sims() - _leave_sims))
					if v.get("cut", false) and v.info == null:
						runs = 3   # the allowance ran out before a stroke potted: no proof either way, decided as out of checks
						continue
					var on_ids: Array = Rules.legal_targets(lc[2], lc[1])
					var lead_hooked: bool = on_ids.size() > 0 and Rules.blocked(lc[0], lc[1], on_ids)
					if lead_hooked:
						v.e = minf(float(v.e), .25)
					lead.erase("leave_ctx")
					lead.hooked = lead_hooked
					lead.next_ids = on_ids
					lead.next = v.info
					lead.ease = v.e
					lead.next_stroke = v.get("stroke")
					lead.next_checked = v.info != null
					lead.quality = qual.call(lead, float(v.e))
					pick_log.append(["next_checked", lead.get("pot"), v.info, snappedf(v.e, .01), snappedf(lead.quality, .01)])
			# a small ending whose pick still leaves no checked next shot (fix brief 24 Dec section 8, phone trap
			# 25 Dec: the 2 first left no 3, the 3 banked first cleared 3, 2, 8): each other first ball's best stroke is
			# compared too, and one the line checks gave no stroke gets the all-round sweep (a bank, say). Once per pick.
			if endgame_tried or stop or selected.get("win", false) or not _endgame_on():
				break
			endgame_tried = true
			if selected.get("next_checked", false) and not selected.get("hooked", false) and float(selected.get("ease", 0.0)) >= ENDGAME_WEAK:
				break
			var extra := await _endgame_options(scored, tried, func(t): return seen.has(skey.call(t)))
			if extra.is_empty():
				break
			prof["endgame_options"] = extra.map(func(o): return int(o.pot))
			pick_log.append(["endgame", int(selected.get("pot", -1)), prof.endgame_options])
			# the extras must make the pot (rate .5, like every widened stroke): a first ball built on a doubtful pot is
			# no better plan than the pick it would replace (review F64-5)
			widen_from = mini(widen_from, options.size())
			# measured against the pick as the re-checks left it, not the first run's estimates (review F64-6)
			strongest = float(selected.get("quality", -INF))
			strongest_leave = float(selected.get("ease", 0.0))
			options.append_array(extra)
		# a much simpler pot was there and lost on position: the card says why the harder one (handoff D)
		if not selected.get("win", false) and _easier_lost(scored, selected) != null:
			selected.nn_tip = "Better position than the easier pot"
		# the ball the last card promised and why it was not kept (owner 2026-12-23: "recommended a new guide
		# different from the previous one"): it cannot be made now, it would leave no next shot, or another
		# ball is clearly better (by more than PREFER_BONUS)
		if prefer >= 0 and int(selected.get("pot", -1)) != prefer:
			var mine_p: Array = _sort_desc(scored.filter(func(c): return int(c.get("pot", -1)) == prefer), "quality")
			if mine_p.is_empty() or float(mine_p[0].get("rate", 0.0)) < .5:
				selected.prefer_why = "unmakeable"
			elif float(mine_p[0].get("ease", 0.0)) < PREFER_STUCK or mine_p[0].get("hooked", false):
				selected.prefer_why = "stuck"
			else:
				selected.prefer_why = "better"
	var fp = await _final_position(selected)
	if fp != null:
		selected = fp
	# one shot only: the practice 1 / 2 options were dropped (user 2026-12-15)
	return await _mk(selected, skipped)

## A pot already compared that is much simpler than the pick (20 degrees less cut or more, at least as makeable)
## and lost only on its leave: worth trying more strokes of. The simplest such pot, or null.
## "Lost on its leave" only when the leave really is worse, not a hair worse while the pick won on colour value
## (review R13-F1).
const EASIER_MARGIN := .05

static func _easier_lost(scored: Array, sel: Dictionary):
	var best = null
	for c in scored:
		if c.get("pot") == sel.get("pot") and c.get("pocket") == sel.get("pocket"):
			continue
		var cut_c := float(c.get("cut", 90.0))
		if cut_c + 20.0 > float(sel.get("cut", 0.0)) or float(c.get("rate", 0.0)) < float(sel.get("rate", 0.0)) or float(c.get("ease", 1.0)) > float(sel.get("ease", 0.0)) - EASIER_MARGIN:
			continue
		if best == null or cut_c < float(best.get("cut", 90.0)):
			best = c
	return best

func _first_hit(angle: float, power := 55.0) -> bool:
	var r := await _sim({"angle": angle, "power": power, "top": 0.0, "side": 0.0}, {"kind": "firstHit"})
	var f = _first_cue(r.events)
	return f != null and _other(f) in legal

# Snookered: sweep every direction with the real physics (cushions are not perfect mirrors), keep the windows of aim
# that reach a legal ball first, and pick the widest one that leaves the opponent the least.
const KICK_POWERS := [42.0, 55.0, 66.0]
# snooker: soft ones first, an escape that reaches is enough there (pool needs a cushion after contact, which a soft
# kick pulled a little short can miss: first review R57-2)
const KICK_POWERS_SNOOKER := [26.0, 34.0, 42.0, 55.0, 66.0]
const KICK_SPREAD := 2.0   # x _spread_pen: eleven reds moved cost a kick more than its whole pace bonus and width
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
		for power in (KICK_POWERS_SNOOKER if snooker else KICK_POWERS):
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
			var opp: float = 0.0 if stay else _ease(r.end[0], theirs, _objects_of(r.end), false, null, true).e
			# snooker: every ball the kick knocks about counts against it, as for a safety (owner 2026-12-24: a
			# 42-power kick into the pack "leave the cluster of balls opens"); the Professional escapes soft
			var spread := _spread_pen(r.end) * KICK_SPREAD
			var score: float = minf(1, f.width / 2) * .55 + (1 - opp) * .35 - (.15 if rails > 2 else 0.0) + (.05 if power < 60 else 0.0) + pw * .15 - spread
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

extends RefCounted
## Bank power window (port of dist/bank-window.mjs). For the current aim and spin, the object ball's bank is
## simulated across the power range with only the white and that ball on the table, every 5 % from 10 % to 100 %,
## then each run of working powers is measured to 1 %. A bank counts when the ball drops after 1 to 3 cushions and
## the white stays up. Only a dependable window (at least MIN_WIDTH % wide, checked with every ball present) is
## offered; otherwise blocked = true. Runs in time slices on the main thread (slice_ms per frame), like the planner.

const MIN_WIDTH := 5
var slice_ms := 6
var _slice := 0

static func powers() -> Array:
	var out := []
	for i in 19:
		out.append(10 + 5 * i)
	return out

func _maybe_yield() -> void:
	if slice_ms > 0 and Time.get_ticks_msec() - _slice >= slice_ms:
		await Engine.get_main_loop().process_frame
		_slice = Time.get_ticks_msec()

static func _contact(e: Dictionary, id: int) -> bool:
	return e.type == "contact" and (int(e.balls[0]) == id or int(e.balls[1]) == id)

## The pocket a bank drops in (1-3 cushions after the white's contact, no scratch), else -1 (with the cushion count).
static func bank_pots(result: Dictionary, id: int) -> Dictionary:
	var miss := {"pocket": -1, "rails": 0}
	var ev: Array = result.events
	var pot = null
	for e in ev:
		if e.type == "pot" and e.get("ball") != null and int(e.ball) == id:
			pot = e
			break
	if pot == null or ev.any(func(e): return e.type == "scratch"):
		return miss
	var c = null
	for e in ev:
		if _contact(e, 0):
			c = e
			break
	if c == null or not _contact(c, id):
		return miss
	# a second touch on the way spoils the route
	if ev.any(func(e): return _contact(e, id) and e.t > c.t + .02 and e.t < pot.t):
		return miss
	var rails := ev.filter(func(e): return e.type == "rail" and not e.get("jaw", false) and int(e.ball) == id and e.t > c.t and e.t < pot.t).size()
	if rails < 1 or rails > 3:
		return miss
	return {"pocket": int(pot.pocket), "rails": rails}

## Live markers from one simulation: the pocket it banks into (-1), a scratch, the first cushion point and side.
static func bank_guide(result: Dictionary, id: int) -> Dictionary:
	var pocket: int = bank_pots(result, id).pocket
	var foul: bool = result.events.any(func(e): return e.type == "scratch")
	var contact = null
	for e in result.events:
		if _contact(e, 0) and _contact(e, id):
			contact = e
			break
	var rail = null
	if contact != null:
		for e in result.events:
			if e.type == "rail" and not e.get("jaw", false) and int(e.ball) == id and e.t > contact.t:
				rail = e
				break
	var side = null
	if rail != null:
		side = ("left" if rail.nx > 0 else "right") if absf(rail.nx) > absf(rail.ny) else ("top" if rail.ny > 0 else "bottom")
	return {"pocket": pocket, "foul": foul, "rail": [rail.bx, rail.by] if rail != null else null, "railSide": side}

func _sim(state: Dictionary, shot: Dictionary, power: float, record := false) -> Dictionary:
	await _maybe_yield()
	return Phys.simulate({"game": state.game, "cue": state.cue, "objects": state.objects, "angle": shot.angle,
		"top": shot.top, "side": shot.side, "power": power, "record": record, "packed": true})

## state {game, cue, objects}, shot {angle, top, side}. Returns {pocket, min, max, power, rails, route, blocked}
## (pocket null when there is no dependable window), or null if the ball is gone.
var stop := false

func compute(state: Dictionary, shot: Dictionary, id: int):
	stop = false
	_slice = Time.get_ticks_msec()
	var ball = null
	for b in state.objects:
		if int(b.id) == id and b.get("active", true) != false:
			ball = b
	if ball == null:
		return null
	var cue: Dictionary = state.cue.duplicate()
	cue.id = 0
	cue.active = true
	var two := {"game": state.game, "cue": cue, "objects": [ball.duplicate()]}
	var real := {"game": state.game, "cue": cue, "objects": state.objects}
	var memo := {}
	var at := func(p: int) -> Dictionary:
		if not memo.has(p):
			memo[p] = bank_pots(await _sim(two, shot, p), id)
		return memo[p]
	var P := powers()
	var coarse := []
	for p in P:
		if stop:
			return null
		coarse.append(await at.call(p))
	var runs := []
	var i := 0
	while i < coarse.size():
		var k: Dictionary = coarse[i]
		if k.pocket < 0:
			i += 1
			continue
		var j := i
		while j + 1 < coarse.size() and coarse[j + 1].pocket == k.pocket and coarse[j + 1].rails == k.rails:
			j += 1
		var lo: int = P[i]
		var hi: int = P[j]
		while lo > 2:
			if stop:
				return null
			var r: Dictionary = await at.call(lo - 1)
			if r.pocket != k.pocket or r.rails != k.rails:
				break
			lo -= 1
		while hi < 100:
			if stop:
				return null
			var r: Dictionary = await at.call(hi + 1)
			if r.pocket != k.pocket or r.rails != k.rails:
				break
			hi += 1
		runs.append({"pocket": k.pocket, "rails": k.rails, "min": lo, "max": hi})
		i = j + 1
	runs.sort_custom(func(a, b): return a.rails < b.rails if a.rails != b.rails else (a.max - a.min) > (b.max - b.min))
	var out := {"pocket": null, "min": null, "max": null, "power": null, "rails": null, "route": [], "blocked": false}
	var best = null
	var fallback = null
	var real_memo := {}
	for r in runs:
		if r.max - r.min + 1 < MIN_WIDTH:
			continue
		if fallback == null:
			fallback = r
		var lo = null
		var top = null
		for p in range(r.min, r.max + 2):
			var ok := false
			if p <= r.max:
				if not real_memo.has(p):
					real_memo[p] = bank_pots(await _sim(real, shot, p), id)
				var rr: Dictionary = real_memo[p]
				ok = rr.pocket == r.pocket and rr.rails == r.rails
			if ok and lo == null:
				lo = p
			if not ok and lo != null:
				if top == null or p - 1 - lo > top.max - top.min:
					top = {"min": lo, "max": p - 1}
				lo = null
		if top != null and top.max - top.min + 1 >= MIN_WIDTH:
			best = r.merged(top, true)
			break
	if best == null and fallback == null:
		return out
	var blocked := best == null
	if best == null:
		best = fallback
	var power := roundi((best.min + best.max) / 2.0)
	var shown: Dictionary = await _sim(two if blocked else real, shot, power, true)
	out.pocket = best.pocket
	out.min = best.min
	out.max = best.max
	out.power = power
	out.rails = best.rails
	out.route = Guide.straight_bank_path(shown, id)
	out.blocked = blocked
	return out

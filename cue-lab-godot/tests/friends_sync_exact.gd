extends Node
## Round 44 (owner 2026-12-20, Friends Hangout: "a sudden reset in the balls right after my friend's shot"). Two phones
## in one test: the shooter's moves go out as the JSON text the server relays (Net.outbox) and the other phone reads
## them back, as on the phones. Both must hold the very same table and play every shot to the very same end.
## 1. A table with a ball resting in a pocket's jaws and positions whose rounding is not what JSON reads back:
##    the other phone's table equals the shooter's bit for bit after their state.
## 2. A shot into that ball: the replay ends exactly where the shooter's shot ended, and the tables still agree.
## 3. Snooker ball in hand, the white dragged to the very edge of the D: the other phone accepts it and plays the
##    same stroke from the same white.
var fails := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func _phone(game: String, role: String) -> Node3D:
	App.launch = {"game": game, "mode": "online", "level": "medium", "cue": "oak", "online": {"role": role, "opponent": "Friend", "frame": 0, "resumed": false}}
	Net.room = {"code": "TESTROOM", "role": role}
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.3).timeout
	if g.faceoff_view != null:
		g.faceoff_view.queue_free()
		g.faceoff_view = null
	g.match_state.winner = null
	return g

func _sent(kind: String) -> Array:
	var out := []
	for t in Net.outbox:
		var m = JSON.parse_string(t)
		if m is Dictionary and m.get("a") == "move" and m.d.get("kind") == kind:
			out.append(m.d)
	return out

func _wait_still(gs: Array) -> void:
	for i in 1500:
		if gs.all(func(g): return not g.playing):
			return
		await get_tree().process_frame

## "id: x, y" for every ball on the table, full precision.
func _table(g) -> Dictionary:
	var t := {0: [g.cue.x, g.cue.y, g.cue.get("active", true)]}
	for b in g.objects:
		t[int(b.id)] = [b.x, b.y, b.get("active", true) != false] if b.get("active", true) != false else [0, 0, false]
	return t

func _same_end(a: Array, b: Array) -> Array:
	var diff := []
	var bm := {}
	for x in b:
		bm[int(x.id)] = x
	for x in a:
		var y = bm.get(int(x.id))
		if y == null or bool(x.get("active", true)) != bool(y.get("active", true)) or (x.get("active", true) and (x.x != y.x or x.y != y.y)):
			diff.append("%d: %s vs %s" % [int(x.id), str([x.x, x.y, x.get("active", true)]), str([y.x, y.y, y.get("active", true)]) if y != null else "missing"])
	return diff

## A number the plain snappedf does not give back after JSON (the shooter used to keep the snappedf one).
func _awkward(start: float, step: float) -> float:
	var v := start
	while true:
		var s := snappedf(v, step)
		if float(JSON.parse_string(JSON.stringify([s]))[0]) != s:
			return v
		v += step * 1.37
	return v

func _ready() -> void:
	get_tree().root.size = Vector2i(1920, 883)
	for t in ["eight", "snooker", "coach", "nine", "uk"]:
		preload("res://scenes/game/tour.gd").set_state(t, "done")
	Net.coach_allowed = false
	Net.outbox = []
	await _jaw_and_rounding()
	await _d_edge()
	await _snooker_timeout()
	Net.outbox = null
	Net.room = {}
	print("friends_sync_exact: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
	get_tree().quit(1 if fails else 0)

func _jaw_and_rounding() -> void:
	var a := await _phone("eight", "host")
	var b := await _phone("eight", "guest")
	# first review R1: the rack each phone builds keeps the plain 0.01 rounding 1.1.1 / 1.1.2 phones use for it
	var plain: bool = a.objects.all(func(o): return snappedf(float(o.x), 0.01) == float(o.x) and snappedf(float(o.y), 0.01) == float(o.y))
	check(plain and _table(a) == _table(b), "the new rack is rounded as older phones round it, and is the same on both phones")
	# second review F3: a state before the break (a resync) leaves the rack bit for bit as it is
	Net.outbox.clear()
	a._send_state()
	b.match_state.turn = "cpu"
	b.awaiting_state = 0.0
	b.state_v = 0
	b._apply_state(_sent("state")[0])
	check(_table(a) == _table(b), "a state before the break keeps the rack the same on both phones, bit for bit")
	# the shooter's table: the 4 resting in the top middle pocket's jaws (past the cushion line, as the physics leaves
	# balls there), the others on numbers whose rounding JSON does not read back as is
	a.cue = {"id": 0, "x": _awkward(80.0, 0.01), "y": _awkward(30.0, 0.01), "active": true}
	var spots := {4: [114.42, 1.667], 1: [_awkward(150.0, 0.01), _awkward(60.0, 0.01)], 8: [_awkward(180.0, 0.01), _awkward(85.0, 0.01)],
		11: [_awkward(40.0, 0.01), _awkward(90.0, 0.01)]}
	for o in a.objects:   # the whole rack stays (both phones always list every ball); these four are moved
		if spots.has(int(o.id)):
			o.x = spots[int(o.id)][0]
			o.y = spots[int(o.id)][1]
		elif o.x < 130:
			o.active = false   # nothing else between the white and the jaw ball
	a.match_state.breaking = false
	a.match_state.turn = "human"
	a.match_state.ballInHand = false
	a._quantize_online_table()
	a._place_balls()
	Net.outbox.clear()
	a._send_state()
	var st: Array = _sent("state")
	check(st.size() == 1, "the shooter's table went out as a state")
	b.match_state.breaking = false
	b.match_state.turn = "cpu"
	b.awaiting_state = 0.0
	b.state_v = 0
	b._apply_state(st[0])
	var ta := _table(a)
	var tb := _table(b)
	check(ta == tb, "the other phone's table is the shooter's, bit for bit (jaw ball and rounding) %s" % ("" if ta == tb else "\n   shooter %s\n   other   %s" % [str(ta), str(tb)]))
	# a firm shot into the jaw ball, on an aim whose rounding JSON does not read back
	Net.outbox.clear()
	a.angle = _awkward(rad_to_deg(atan2(1.667 - a.cue.y, 114.42 - a.cue.x)), 0.0001)
	a.power = 45.0
	a.top = 0.2
	a.side = -0.1
	a._execute_shot()
	var sh: Array = _sent("shot")
	check(sh.size() == 1 and a.playing, "the shooter struck and the shot went out")
	if sh.is_empty():
		return
	check(float(sh[0].angle) == a.angle and float(sh[0].power) == a.power and float(sh[0].top) == a.top and float(sh[0].side) == a.side,
		"the shooter plays the stroke exactly as the shot's text says (%s vs %s)" % [var_to_str(a.angle), var_to_str(float(sh[0].angle))])
	Net.last_remote = 0
	b._on_net({"t": "move", "d": sh[0]})
	await _wait_still([a, b])
	await get_tree().process_frame
	var d := _same_end(a.shot.end, b.shot.end)
	check(d.is_empty(), "the replay ends exactly where the shooter's shot ended %s" % ("" if d.is_empty() else str(d)))
	ta = _table(a)
	tb = _table(b)
	check(ta == tb, "after the shot both phones hold the same table %s" % ("" if ta == tb else "\n   shooter %s\n   other   %s" % [str(ta), str(tb)]))
	a.queue_free()
	b.queue_free()
	await get_tree().process_frame

func _d_edge() -> void:
	var a := await _phone("snooker", "host")
	var b := await _phone("snooker", "guest")
	for g in [a, b]:
		g.match_state.breaking = false
		g.match_state.ballInHand = true
		g.match_state.placement = "D"
	a.match_state.turn = "human"
	b.match_state.turn = "cpu"
	b.awaiting_state = 0.0
	# a spot just inside the D's arc whose 0.01 rounding falls just outside it
	var p := {}
	var cy := Phys.H / 2
	for k in 4000:
		var ang := deg_to_rad(100.0 + k * 0.04)
		var r := 29.2 + 0.0099
		var q := {"x": 73.7 + cos(ang) * r, "y": cy + sin(ang) * r}
		var qw := {"x": snappedf(q.x, 0.01), "y": snappedf(q.y, 0.01)}
		if Rules.in_d(q) and not Rules.in_d(qw) and a._active().all(func(o): return Vector2(o.x - q.x, o.y - q.y).length() > 2 * Phys.R + 1):
			p = q
			break
	check(not p.is_empty(), "setup: a spot inside the D that rounds outside it")
	if p.is_empty():
		return
	a.cue = {"id": 0, "x": p.x, "y": p.y, "active": true}
	b.cue = {"id": 0, "x": 60.0, "y": cy, "active": true}   # where the other phone's white was before the drag came in
	Net.outbox.clear()
	a.angle = 0.0
	a.power = 30.0
	a._execute_shot()
	var sh: Array = _sent("shot")
	Net.last_remote = 0
	if not sh.is_empty():
		b._on_net({"t": "move", "d": sh[0]})
	await _wait_still([a, b])
	await get_tree().process_frame
	check(not sh.is_empty() and b.start_cue.x == float(sh[0].cue.x) and b.start_cue.y == float(sh[0].cue.y),
		"the other phone plays from the white placed on the D's edge (sent %s, played from %s)" % [str(sh[0].cue) if not sh.is_empty() else "-", str([b.start_cue.x, b.start_cue.y])])
	var d := _same_end(a.shot.end, b.shot.end)
	check(d.is_empty(), "snooker ball in hand on the D's edge: the replay ends where the shooter's shot ended %s" % ("" if d.is_empty() else str(d.slice(0, 4))))
	a.queue_free()
	b.queue_free()
	await get_tree().process_frame

## Second review F1: snooker, ball in hand in the D, the white dragged and the clock runs out. The timed-out phone's
## white is where it was dragged; the other phone had only the last aim message. Both must hold the same white.
func _snooker_timeout() -> void:
	var a := await _phone("snooker", "host")
	var b := await _phone("snooker", "guest")
	for g in [a, b]:
		g.match_state.breaking = false
		g.match_state.ballInHand = true
		g.match_state.placement = "D"
	a.match_state.turn = "human"
	b.match_state.turn = "cpu"
	b.awaiting_state = 0.0
	a.cue = {"id": 0, "x": 63.2334, "y": Phys.H / 2 + 8.5579, "active": true}   # dragged, unrounded
	b.cue = {"id": 0, "x": 63.12, "y": Phys.H / 2 + 8.47, "active": true}       # the last aim message
	Net.outbox.clear()
	a._apply_timeout()
	Net.last_remote = 0
	for t in Net.outbox:
		var m = JSON.parse_string(t)
		if m is Dictionary and m.get("a") == "move" and m.d.get("kind") in ["choice", "state"]:
			b._on_net({"t": "move", "d": m.d})
	for i in 20:
		await get_tree().process_frame
	check(a.match_state.get("turn") == "cpu" and b.match_state.get("turn") == "human" and not b.match_state.get("ballInHand", false),
		"setup: the clock ran out, the turn passed, no ball in hand (snooker)")
	check(a.cue.x == b.cue.x and a.cue.y == b.cue.y, "after the timeout both phones hold the same white (%s / %s)" % [str([a.cue.x, a.cue.y]), str([b.cue.x, b.cue.y])])
	a.queue_free()
	b.queue_free()
	await get_tree().process_frame

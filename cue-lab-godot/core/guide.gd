extends RefCounted
class_name Guide
## Aim guide geometry: line-for-line port of cue-lab dist/guide.mjs (+ dragAim / wrapAngle from coaching.mjs).
## The game draws exactly what these return. Points are [x, y] Arrays of 64-bit floats in table cm
## (not Vector2, which is 32-bit in Godot: the guide's 0.3 / 0.4 / 0.6 thresholds need JS double precision).
## A simulation result is "fresh" for an aim when result.aim == that angle (the caller sets it after simulate()).
## Comments explaining each rule live in guide.mjs; tests/guide_match.gd checks this port against it.

const SUBSTEP := 1.0 / 240.0 + 1e-6

static func R() -> float: return Phys.R
static func W() -> float: return Phys.W
static func H() -> float: return Phys.H

# ---- 2D helpers on [x, y] (double precision) ----
static func _d(a: Array, b: Array) -> float: return sqrt((a[0] - b[0]) * (a[0] - b[0]) + (a[1] - b[1]) * (a[1] - b[1]))
static func _lerp(a: Array, b: Array, t: float) -> Array: return [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t]
static func _along(a: Array, u: Array, s: float) -> Array: return [a[0] + u[0] * s, a[1] + u[1] * s]

static func wrap_angle(a: float) -> float:
	return fmod(fmod(a + 180.0, 360.0) + 360.0, 360.0) - 180.0

## Turning the stick by dragging around the cue ball (rate 0.75 normally, slower near the start of a move).
## start, current, cue: [x, y] table points.
static func drag_aim(start: Array, current: Array, cue: Array, initial: float, rate := 0.75) -> float:
	var ax: float = start[0] - cue[0]
	var ay: float = start[1] - cue[1]
	var bx: float = current[0] - cue[0]
	var by: float = current[1] - cue[1]
	var ra := sqrt(ax * ax + ay * ay)
	var rb := sqrt(bx * bx + by * by)
	if ra < 7 or rb < 7:
		return initial
	var delta := wrap_angle(rad_to_deg(atan2(by, bx) - atan2(ay, ax)))
	var mag := absf(delta)
	var fine := 0.4 + 0.6 * (mag / 3.0) if mag < 3 else 1.0
	return wrap_angle(initial + delta * rate * fine * minf(1.0, minf(ra, rb) / 40.0))

static func _unit(x: float, y: float):
	var d := sqrt(x * x + y * y)
	return [x / d, y / d] if d > 1e-9 else null

static func _off_felt(p: Array) -> bool:
	var r := R()
	return p[0] < r - .01 or p[0] > W() - r + .01 or p[1] < r - .01 or p[1] > H() - r + .01

static func _to_cushion(p: Array, u: Array, length: float) -> float:
	var s := length
	var r := R()
	for c in [[p[0], u[0], r, W() - r], [p[1], u[1], r, H() - r]]:
		var q: float = c[0]
		var v: float = c[1]
		if absf(v) > 1e-9:
			var t: float = ((maxf(c[3], q) if v > 0 else minf(c[2], q)) - q) / v
			if t < s:
				s = t
	return maxf(0.0, s)

static func _has(e: Dictionary, id: int) -> bool:
	return e.type == "contact" and (int(e.balls[0]) == id or int(e.balls[1]) == id)

static func _first_cue_contact(result: Dictionary):
	for e in result.events:
		if _has(e, 0):
			return e
	return null

static func fresh(result, angle: float) -> bool:
	return result is Dictionary and result.get("aim") != null and float(result.aim) == angle and result.get("events") is Array and frame_count(result) > 0 and result.get("end") is Array

# ---- Frame access: dictionary frames, or the native packed form (simulate({packed: true})) ----
static func frame_count(r: Dictionary) -> int:
	if r.has("frameTimes"):
		return r.frameTimes.size()
	return r.frames.size() if r.get("frames") is Array else 0

static func frame_t(r: Dictionary, i: int) -> float:
	return r.frameTimes[i] if r.has("frameTimes") else float(r.frames[i].t)

static func frame_ids(r: Dictionary) -> Array:
	if frame_count(r) == 0:
		return r.get("end", []).map(func(b): return int(b.id))
	if r.has("frameTimes"):
		return Array(r.frameIds)
	var ids := []
	for b in r.frames[0].balls:
		ids.append(int(b.id))
	return ids

## Ball k (in frame_ids order) in frame i: [x, y, active].
static func frame_ball(r: Dictionary, i: int, k: int) -> Array:
	if r.has("frameTimes"):
		var o: int = (i * r.frameIds.size() + k) * 8
		var fd: PackedFloat64Array = r.frameData
		return [fd[o], fd[o + 1], fd[o + 2] != 0.0]
	var b: Dictionary = r.frames[i].balls[k]
	return [float(b.x), float(b.y), b.active != false]

static func _pos(e: Dictionary, id: int):
	var p = e.get("pos", {}).get(id)
	return [float(p[0]), float(p[1])] if p != null else null

static func _real_centre(events: Array, e: Dictionary, id: int):
	var p = _pos(e, id)
	if p == null:
		return null
	if not _off_felt(p):
		return p
	for f in events:
		if f.type == "rail" and int(f.ball) == id and absf(f.t - e.t) < SUBSTEP and _d([f.bx, f.by], p) < R():
			return [f.bx, f.by]
	return p

## Short connector from the white's centre at impact to the object ball's surface: {from, to} or null.
static func contact_bridge(end: Dictionary):
	if end.hit == null:
		return null
	var dx: float = end.hit.x - end.x
	var dy: float = end.hit.y - end.y
	var l := sqrt(dx * dx + dy * dy)
	if l < 1e-9:
		return null
	return {"from": [end.x, end.y], "to": [end.hit.x - dx / l * R(), end.hit.y - dy / l * R()]}

static func live_object_path(result: Dictionary, id: int) -> Array:
	var ev: Array = result.events
	var contact = null
	for e in ev:
		if _has(e, 0) and _has(e, id):
			contact = e
			break
	if contact == null:
		return []
	var rails := ev.filter(func(e): return e.type == "rail" and not e.jaw and int(e.ball) == id and e.t > contact.t)
	var collision = null
	for e in ev:
		if e.type == "contact" and e.t > contact.t + .02 and _has(e, id):
			collision = e
			break
	var pot = null
	for e in ev:
		if e.type == "pot" and int(e.ball) == id:
			pot = e
			break
	var pot_in3: bool = pot != null and rails.filter(func(r): return r.t < pot.t).size() <= 3 and (collision == null or collision.t > pot.t)
	var end_t: float = pot.t if pot_in3 else minf(rails[1].t if rails.size() > 1 else INF, minf(collision.t if collision != null else INF, pot.t if pot != null else INF))
	var points: Array = []
	var k := frame_ids(result).find(id)
	if k < 0:
		return points
	if frame_count(result) == 0:
		var tr = _track(result, k)
		if tr != null:
			for n in range(0, tr.size() - 2, 3):
				if tr[n] >= contact.t - .02 and tr[n] <= end_t + .018:
					var pt := [tr[n + 1], tr[n + 2]]
					if points.is_empty() or _d(pt, points[-1]) > .35:
						points.append(pt)
		return points
	for i in frame_count(result):
		var ft := frame_t(result, i)
		if ft < contact.t - .02 or ft > end_t + .018:
			continue
		var b := frame_ball(result, i, k)
		var p := [b[0], b[1]]
		if points.is_empty() or _d(p, points[-1]) > .35:
			points.append(p)
	return points

## Guide stop rule for simulate(): the native engine implements guide.mjs guideUntil as {"kind": "guide", ...}.
static func guide_until(obj_len: float, white_len: float, bank := false) -> Dictionary:
	return {"kind": "guide", "obj": obj_len, "white": white_len, "bank": bank}

static func into_own_cushion(cue: Dictionary, angle: float) -> bool:
	var a := deg_to_rad(angle)
	var dx := cos(a)
	var dy := sin(a)
	var r := R()
	return (cue.y - r <= .2 and dy < -1e-3) or (H() - r - cue.y <= .2 and dy > 1e-3) or (cue.x - r <= .2 and dx < -1e-3) or (W() - r - cue.x <= .2 and dx > 1e-3)

static func _first_white_event(result: Dictionary):
	for e in result.events:
		if _has(e, 0) or ((e.type == "rail" or e.type == "scratch") and int(e.ball) == 0):
			return e
	return null

## Where the cue ball's centre is when it first meets a ball (the ghost ball) or a cushion: {x, y, hit, none}.
static func aim_hit_at(cue: Dictionary, angle: float, objects: Array, result = null) -> Dictionary:
	var is_fresh: bool = result is Dictionary and result.get("aim") != null and float(result.aim) == angle and result.get("events") is Array
	if into_own_cushion(cue, angle):
		var fw = _first_white_event(result) if is_fresh else null
		if not (fw != null and fw.type == "contact"):
			return {"x": cue.x, "y": cue.y, "hit": null, "none": true}
	var r := R()
	var a := deg_to_rad(angle)
	var dx := cos(a)
	var dy := sin(a)
	var c0 := [float(cue.x), float(cue.y)]
	var along := func(p: Array) -> float: return maxf(0.0, (p[0] - c0[0]) * dx + (p[1] - c0[1]) * dy)
	var d := 1000.0
	var hit = null
	var on_line: Array = []
	for b in objects:
		if b.get("active", true) == false:
			continue
		var vx: float = b.x - cue.x
		var vy: float = b.y - cue.y
		var t := vx * dx + vy * dy
		var cross := vx * dy - vy * dx
		if t > 0 and absf(cross) < 2 * r:
			var near := t - sqrt(4 * r * r - cross * cross)
			if near >= -0.05:
				near = maxf(0.0, near)
				on_line.append([near, b])
				if near < d:
					d = near
					hit = b
	var wall := _to_cushion(c0, [dx, dy], 1000)
	if wall < d:
		d = wall
		hit = null
	if is_fresh:
		var first = _first_white_event(result)
		var contact = _first_cue_contact(result)
		var T = result.get("tracks")[0] if result.get("tracks") is Array and result.tracks.size() > 0 else null
		if first != null and first.type == "contact":
			var real = null
			for item in on_line:
				if _has(first, int(item[1].id)) and (real == null or item[0] < real[0]):
					real = item
			if real != null:
				var c = _real_centre(result.events, first, 0)
				d = minf(real[0], along.call(c)) if c != null and _off_felt(_pos(first, 0)) else real[0]
				if c != null and _off_felt(_along(c0, [dx, dy], d)):
					d = minf(d, maxf(wall, along.call(c)))
				hit = real[1]
		elif first != null and first.type == "rail":
			var to = _real_centre(result.events, contact, 0) if contact != null and T != null else null
			var rails_before := 99
			if contact != null:
				rails_before = result.events.filter(func(e): return e.type == "rail" and int(e.ball) == 0 and e.t < contact.t).size()
			var ball = null
			if to != null and rails_before == 1:
				for b in objects:
					if _has(contact, int(b.id)) and int(b.id) != 0 and b.get("active", true) != false:
						ball = b
						break
			var ok: bool = ball != null
			if ok:
				var k := 0
				while k + 2 < T.size() and T[k] <= contact.t:
					if absf((T[k + 1] - cue.x) * dy - (T[k + 2] - cue.y) * dx) > 1.5:
						ok = false
						break
					k += 3
			if ok and absf((to[0] - cue.x) * dy - (to[1] - cue.y) * dx) > 1.5:
				ok = false
			if ok:
				return {"x": to[0], "y": to[1], "hit": ball}
			d = along.call([first.bx, first.by])
			hit = null
	return {"x": cue.x + dx * d, "y": cue.y + dy * d, "hit": hit}

static func _next_event(result: Dictionary, id: int, k: int) -> Array:
	var ev: Array = result.events
	for j in range(k, ev.size()):
		var e: Dictionary = ev[j]
		if (e.type == "rail" and int(e.ball) == id) or ((e.type == "pot" or e.type == "scratch") and int(e.ball) == id) or _has(e, id):
			return [e, j]
	return [null, -1]

static func _into_pocket(e: Dictionary, from: Array) -> Array:
	var pi: int = int(e.pocket) if e.get("pocket") != null else -1
	var vx: float = e.bx - from[0]
	var vy: float = e.by - from[1]
	var l2 := vx * vx + vy * vy
	if pi < 0 or pi >= Phys.pockets.size() or l2 < 1e-9:
		return [e.bx, e.by]
	var pk := _pocket(pi)
	var t := clampf(((pk[0] - from[0]) * vx + (pk[1] - from[1]) * vy) / l2, 0.0, 1.0)
	return [from[0] + vx * t, from[1] + vy * t]

static func _next_stop(result: Dictionary, id: int, k: int, from: Array) -> Dictionary:
	while true:
		var ej := _next_event(result, id, k)
		var e = ej[0]
		var j: int = ej[1]
		if e == null:
			return {"e": null}
		if e.type == "rail":
			k = j + 1
			continue
		var pot: bool = e.type == "pot" or e.type == "scratch"
		var q = _into_pocket(e, from) if pot else (_real_centre(result.events, e, id) if e.type == "contact" else [e.bx, e.by])
		if q == null:
			return {"e": null}
		if pot or _d(q, from) >= .5:
			return {"e": e, "q": q, "j": j}
		k = j + 1
	return {"e": null}

static func _ball_index(result: Dictionary, id: int) -> int:
	return frame_ids(result).find(id)

static func _track(result: Dictionary, i: int):
	var tr = result.get("tracks")
	if i < 0 or not (tr is Array) or i >= tr.size():
		return null
	return tr[i]

static func _curve_on(result: Dictionary, id: int, p: Array, t0: float, t1: float, left: float, end_pt) -> Array:
	var i := _ball_index(result, id)
	var T = _track(result, i)
	if i < 0 or T == null:
		return []
	var k0 := -1
	var bd := INF
	var k := 0
	while k + 2 < T.size():
		if T[k] < t0:
			k += 3
			continue
		if T[k] >= t1:
			break
		var d := _d([T[k + 1], T[k + 2]], p)
		if d < bd:
			bd = d
			k0 = k
		k += 3
	if k0 < 0 or bd > .6:
		return []
	var out: Array = []
	var last := p
	var arc := 0.0
	k = k0 + 3
	while k + 2 < T.size():
		if T[k] >= t1:
			break
		var q := [T[k + 1], T[k + 2]]
		var dl := _d(q, last)
		if dl < .6:
			k += 3
			continue
		if arc + dl >= left:
			out.append(_lerp(last, q, (left - arc) / dl))
			return out
		out.append(q)
		arc += dl
		last = q
		k += 3
	if end_pt != null and arc + _d(end_pt, last) <= left:
		out.append(end_pt)
	return out

static func _straight_run(result: Dictionary, id: int, start: Array, t0: float, t1: float, end_pt, max_len: float) -> Dictionary:
	var i := _ball_index(result, id)
	if i < 0:
		return {"to": start, "whole": false}
	var P: Array = [start]
	var st := {"arc": 0.0}
	var add := func(t: float, x: float, y: float) -> bool:
		if t <= t0:
			return true
		if t >= t1:
			return false
		var p: Array = P[-1]
		var dl := sqrt((x - p[0]) * (x - p[0]) + (y - p[1]) * (y - p[1]))
		if dl < .3:
			return true
		P.append([x, y])
		st.arc += dl
		return st.arc <= max_len + 8
	var T = _track(result, i)
	if T != null:
		var k := 0
		while k + 2 < T.size():
			if not add.call(T[k], T[k + 1], T[k + 2]):
				break
			k += 3
	else:
		for fi in frame_count(result):
			var b := frame_ball(result, fi, i)
			var ft := frame_t(result, fi)
			if not b[2] and ft > t0:
				break
			if not add.call(ft, b[0], b[1]):
				break
	if end_pt != null and st.arc <= max_len + 8:
		P.append(end_pt)
	const TOL := .4
	var lo := -INF
	var hi := INF
	var ref = null
	var best := 0
	for m in range(1, P.size()):
		var q: Array = P[m]
		var r := _d(q, start)
		if ref == null and r > TOL:
			ref = atan2(q[1] - start[1], q[0] - start[0])
		var l := lo
		var h := hi
		if r > TOL:
			var f := atan2(q[1] - start[1], q[0] - start[0])
			if ref != null:
				while f - ref > PI:
					f -= TAU
				while f - ref < -PI:
					f += TAU
			var dd := asin(TOL / r)
			l = maxf(l, f - dd)
			h = minf(h, f + dd)
		if l > h:
			break
		lo = l
		hi = h
		best = m
	if best == 0 or ref == null:
		return {"to": start, "whole": false}
	var th: float = (lo + hi) / 2 if is_finite(lo) and is_finite(hi) else ref
	var u := [cos(th), sin(th)]
	var along := func(q: Array) -> float: return (q[0] - start[0]) * u[0] + (q[1] - start[1]) * u[1]
	var reach := 0.0
	for m in range(1, best + 1):
		reach = maxf(reach, along.call(P[m]))
	if best < P.size() - 1 and not (end_pt != null and best + 1 == P.size() - 1):
		var a: Array = P[best]
		var b: Array = P[best + 1]
		var dev := func(q: Array) -> float: return absf((q[0] - start[0]) * u[1] - (q[1] - start[1]) * u[0])
		var s0 := 0.0
		var s1 := 1.0
		if dev.call(b) > TOL:
			for k in 24:
				var t := (s0 + s1) / 2
				if dev.call(_lerp(a, b, t)) <= TOL:
					s0 = t
				else:
					s1 = t
		else:
			s0 = 1.0
		reach = maxf(reach, along.call(_lerp(a, b, s0)))
	if reach >= max_len:
		return {"to": _along(start, u, max_len), "whole": false}
	return {"to": _along(start, u, reach), "whole": end_pt != null and best == P.size() - 1}

static func _direct_pot(result: Dictionary, id: int, t0: float, e) -> bool:
	if e == null or not (e.type == "pot" or e.type == "scratch"):
		return false
	var r := R()
	for f in result.events:
		if f.type == "rail" and int(f.ball) == id and f.t > t0 and f.t < e.t and _d([f.bx, f.by], [e.bx, e.by]) > 3 * r:
			return false
	return true

static func _cap_at_pocket(run: Dictionary, start: Array, e, q) -> Dictionary:
	if e == null or (e.type != "pot" and e.type != "scratch"):
		return run
	if _d(run.to, [e.bx, e.by]) > 3 * R():
		return run
	var d := _d(run.to, start)
	var dq := _d(q, start)
	if d > dq and d > 1e-9:
		return {"to": [start[0] + (run.to[0] - start[0]) / d * dq, start[1] + (run.to[1] - start[1]) / d * dq], "whole": run.whole}
	return run

static func _rest(result: Dictionary, id: int):
	for b in result.end:
		if int(b.id) == id:
			return b
	return null

static func _turn_deg(u: Array, v: Array) -> float:
	return rad_to_deg(acos(clampf(u[0] * v[0] + u[1] * v[1], -1.0, 1.0)))

static func _rest_pt(rest):
	return [float(rest.x), float(rest.y)] if rest != null and rest.active else null

## The object-ball line as drawn: {points: [[x, y], ...]}.
static func object_guide_line(result, hit: Dictionary, end: Dictionary, L: float, angle = null) -> Dictionary:
	if angle == null:
		angle = result.get("aim") if result is Dictionary else null
	var r := R()
	var limit := L if is_finite(L) else 60.0
	var hp := [float(hit.x), float(hit.y)]
	var geo = _unit(hit.x - end.x, hit.y - end.y)
	if geo == null:
		geo = [1.0, 0.0]
	var s0 := _to_cushion(hp, geo, limit)
	var plain := {"points": [hp, _along(hp, geo, s0)]}
	if angle == null or not fresh(result, angle):
		return plain
	var ev: Array = result.events
	var c = _first_cue_contact(result)
	var hid: int = int(hit.id)
	if c == null or not _has(c, hid) or c.get("pos") == null:
		return plain
	var jw = null
	for e in ev:
		if e.type == "rail" and e.jaw and int(e.ball) == hid and e.t > c.t:
			jw = e
			break
	var potted_any := ev.any(func(e): return e.type == "pot" and int(e.ball) == hid)
	var before: bool = jw != null and ev.any(func(e): return e.t > c.t and e.t < jw.t and ((e.type == "rail" and not e.jaw and int(e.ball) == hid) or (e.type == "contact" and e.t > c.t + .02 and _has(e, hid))))
	if jw != null and not potted_any and not before:
		if _d([jw.bx, jw.by], hp) <= limit:
			return {"points": [hp, [jw.bx, jw.by]]}
	var pts: Array = [hp]
	var start := hp
	var t0: float = c.t
	var k: int = ev.find(c) + 1
	var left := limit
	var prev_dir = null
	var first_ev = null
	for j in range(k, ev.size()):
		var e: Dictionary = ev[j]
		if (e.type == "rail" and int(e.ball) == hid) or (e.type == "contact" and e.t > c.t + .02 and _has(e, hid)) or ((e.type == "pot" or e.type == "scratch") and int(e.ball) == hid):
			first_ev = e
			break
	if first_ev != null and first_ev.type == "rail" and not first_ev.jaw:
		var W_ := W()
		var H_ := H()
		var same_near_rail: bool = (first_ev.ny > .5 and hit.y - r <= .5 * r) or (first_ev.ny < -.5 and H_ - r - hit.y <= .5 * r) or (first_ev.nx > .5 and hit.x - r <= .5 * r) or (first_ev.nx < -.5 and W_ - r - hit.x <= .5 * r)
		var rp := [float(first_ev.bx), float(first_ev.by)]
		var rd := _d(rp, hp)
		var at_cushion := minf(minf(absf(rp[0] - r), absf(W_ - r - rp[0])), minf(absf(rp[1] - r), absf(H_ - r - rp[1]))) <= .5
		if at_cushion and rd <= left:
			var k_after: int = ev.find(first_ev) + 1
			var ns := _next_stop(result, hid, k_after, rp)
			var e = ns.e
			var q = ns.get("q")
			var end_pt = q if e != null else _rest_pt(_rest(result, hid))
			var potted: bool = e != null and (e.type == "pot" or e.type == "scratch")
			if rd < .15 and same_near_rail:
				var from := rp if (hit.x == rp[0] and hit.y == rp[1]) else hp
				var r2 := _cap_at_pocket(_straight_run(result, hid, from, first_ev.t, e.t if e != null else INF, null if potted else end_pt, left), hp, e if _direct_pot(result, hid, first_ev.t, e) else null, q)
				if _d(r2.to, hp) >= .1:
					return {"points": [hp, r2.to]}
			elif rd >= .15:
				var r2 := _cap_at_pocket(_straight_run(result, hid, rp, first_ev.t, e.t if e != null else INF, null if potted else end_pt, left - rd), rp, e if _direct_pot(result, hid, first_ev.t, e) else null, q)
				var d2 := _d(r2.to, rp)
				if d2 >= .1:
					var ru := [(rp[0] - hp[0]) / rd, (rp[1] - hp[1]) / rd]
					var u2 := [(r2.to[0] - rp[0]) / d2, (r2.to[1] - rp[1]) / d2]
					if same_near_rail or _turn_deg(u2, ru) < 2.95:
						return {"points": [hp, rp, r2.to]}
	for leg in 2:
		if left <= .01:
			break
		var ns := _next_stop(result, hid, k, start)
		var e = ns.e
		var q = ns.get("q")
		var j: int = ns.get("j", -1)
		var end_pt = q if e != null else _rest_pt(_rest(result, hid))
		var potted: bool = e != null and (e.type == "pot" or e.type == "scratch")
		var run := _cap_at_pocket(_straight_run(result, hid, start, t0, e.t if e != null else INF, null if potted else end_pt, left), start, e if _direct_pot(result, hid, t0, e) else null, q)
		var d := _d(run.to, start)
		if d < 1e-6:
			break
		var u := [(run.to[0] - start[0]) / d, (run.to[1] - start[1]) / d]
		if leg == 1 and prev_dir != null:
			var on_cushion := _d(start, hp) <= .5 * r + .5
			if not (on_cushion or _turn_deg(u, prev_dir) < 3):
				break
		pts.append(run.to)
		left -= d
		prev_dir = u
		if not run.whole or e == null or e.type != "rail" or e.jaw:
			break
		start = q
		t0 = e.t
		k = j + 1
	return {"points": pts}

## The cue ball's line after impact (array of [x, y]), or null.
static func cue_deflection_line(result, end: Dictionary, hit: Dictionary, angle: float, length: float):
	var hid: int = int(hit.id)
	if fresh(result, angle):
		var ev: Array = result.events
		var c = _first_cue_contact(result)
		if c == null or not _has(c, hid) or c.get("pos") == null:
			return null
		var start: Array = _real_centre(ev, c, 0)
		var k0: int = ev.find(c) + 1
		var rest = _rest(result, 0)
		var nj := _next_event(result, 0, k0)
		var r0 = nj[0]
		var j0: int = nj[1]
		var near: bool = r0 != null and r0.type == "rail" and _d([r0.bx, r0.by], start) <= R() and _d([r0.bx, r0.by], start) > .05
		var T = _track(result, 0)
		var straight_in := false
		if near and T != null:
			straight_in = true
			var vx: float = r0.bx - start[0]
			var vy: float = r0.by - start[1]
			var l2 := vx * vx + vy * vy
			if l2 == 0:
				l2 = 1e-12
			var k := 0
			while k + 2 < T.size():
				if T[k] > c.t and T[k] < r0.t:
					var px: float = T[k + 1] - start[0]
					var py: float = T[k + 2] - start[1]
					var t := clampf((px * vx + py * vy) / l2, 0.0, 1.0)
					if sqrt((px - vx * t) * (px - vx * t) + (py - vy * t) * (py - vy * t)) > .4:
						straight_in = false
						break
				k += 3
		var bounce = [float(r0.bx), float(r0.by)] if straight_in else null
		if bounce != null:
			var ub := _d(bounce, start)
			if ub >= length:
				return [start, _lerp(start, bounce, length / ub)]
		var from: Array = bounce if bounce != null else start
		var used: float = _d(from, start) if bounce != null else 0.0
		var ns := _next_stop(result, 0, j0 + 1 if bounce != null else k0, from)
		var e = ns.e
		var q = ns.get("q")
		var end_pt = q if e != null else _rest_pt(rest)
		var potted: bool = e != null and (e.type == "pot" or e.type == "scratch")
		var tstart: float = r0.t if bounce != null else c.t
		var run := _cap_at_pocket(_straight_run(result, 0, from, tstart, e.t if e != null else INF, null if potted else end_pt, length - used), from, e if _direct_pot(result, 0, tstart, e) else null, q)
		if _d(run.to, from) <= .05:
			return [start, from] if bounce != null else null
		var out: Array = [start, from, run.to] if bounce != null else [start, run.to]
		var used2: float = used + _d(run.to, from)
		if not run.whole and used2 < length - .5:
			var n1 = _next_event(result, 0, j0 + 1 if bounce != null else k0)[0]
			var t1: float = n1.t if n1 != null else INF
			out.append_array(_curve_on(result, 0, run.to, tstart, t1, length - used2, end_pt if (n1 != null and n1 == e and not potted) else null))
		return out
	var a := deg_to_rad(angle)
	var n = _unit(hit.x - end.x, hit.y - end.y)
	if n == null:
		return null
	var dot: float = cos(a) * n[0] + sin(a) * n[1]
	var u = _unit(cos(a) - dot * n[0], sin(a) - dot * n[1])
	if u == null:
		return null
	var ep := [float(end.x), float(end.y)]
	var s := _to_cushion(ep, u, length)
	return [ep, _along(ep, u, s)] if s > .05 else null

## The bank guide as straight lines (array of [x, y]).
static func straight_bank_path(result: Dictionary, id: int) -> Array:
	var path := live_object_path(result, id)
	if path.size() < 2:
		return path
	var ev: Array = result.events
	var c = null
	for e in ev:
		if _has(e, 0) and _has(e, id):
			c = e
			break
	if c == null:
		return path
	var rails := ev.filter(func(e): return e.type == "rail" and not e.jaw and int(e.ball) == id and e.t > c.t)
	var hit = null
	for e in ev:
		if e.type == "contact" and e.t > c.t + .02 and _has(e, id):
			hit = e
			break
	var pot = null
	for e in ev:
		if e.type == "pot" and int(e.ball) == id:
			pot = e
			break
	var pot_in3: bool = pot != null and rails.filter(func(x): return x.t < pot.t).size() <= 3 and (hit == null or hit.t > pot.t)
	var end_t: float = pot.t if pot_in3 else minf(rails[1].t if rails.size() > 1 else INF, minf(hit.t if hit != null else INF, pot.t if pot != null else INF))
	var r := R()
	var pts: Array = [path[0]]
	var last: Array = path[-1]
	for rl in rails:
		if rl.t > end_t + 1e-6:
			break
		var q := [rl.x + rl.nx * r, rl.y + rl.ny * r]
		if _d(q, last) > .5 and _d(q, pts[-1]) > .5:
			pts.append(q)
	if pot != null and pot.t <= end_t + 1e-6 and pts.size() > 0:
		var a: Array = pts[-1]
		var vx: float = pot.bx - a[0]
		var vy: float = pot.by - a[1]
		var l := sqrt(vx * vx + vy * vy)
		var h = _hole_centre_of(int(pot.pocket))
		if l > 1e-6 and h != null:
			var t := maxf(l, ((h[0] - a[0]) * vx + (h[1] - a[1]) * vy) / l)
			pts.append([a[0] + vx / l * t, a[1] + vy / l * t])
			return pts
	if rails.size() > 1 and rails[1].t <= end_t + 1e-6 and not (pot != null and pot.t <= end_t + 1e-6):
		return pts
	pts.append(last)
	return pts

## Pocket i in double precision (Phys.pockets is Vector2 = float32): order (0,0) (W/2,0) (W,0) (0,H) (W/2,H) (W,H).
static func _pocket(i: int) -> Array:
	return [[0.0, W() / 2, W()][i % 3], 0.0 if i < 3 else H()]

static func _hole_centre_of(i: int):
	if i < 0 or i >= 6:
		return null
	var pk := _pocket(i)
	var w := W()
	var h := H()
	var px: float = pk[0]
	var py: float = pk[1]
	if px == w / 2:
		return [px, -Phys.side_hole().depth if py == 0 else h + Phys.side_hole().depth]
	var o: float = Phys.corner_hole().offset
	return [-o if px == 0 else w + o, -o if py == 0 else h + o]

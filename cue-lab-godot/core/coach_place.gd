extends RefCounted
## COACH with ball in hand (owner 2026-12-23: "coach should be aware when your opponent fouls and you have ball in
## hand so he can guide with the ball in hand advantage"). Where to put the white: spots behind each legal ball on
## its line to each open pocket, straight in or at a small cut (a cut sends the white on for position), at a short,
## a middle and a long distance, inside the placement rules (anywhere / behind the head string / the snooker D),
## clear of every ball, with a clear line to the ball and from the ball to the pocket. Ranked by how simple the pot
## is; COACH then plans the real shot from the best spot (scenes/game/coach_ai.gd), so the stroke and the leave are
## the planner's own, checked with physics like every COACH shot.

const OFFSETS := [0.0, 10.0, -10.0, 22.0, -22.0]   # degrees of cut
# white to ball, in ball radii: short to long, and on along the line far enough to reach the snooker D or the
# head string from a ball up the table (first review R50-6)
const DISTS := [7.0, 12.0, 19.0, 28.0, 40.0, 55.0, 72.0, 92.0]

## Up to `count` spots, best first: [{x, y, ball, pocket, cut, value}], one per ball and pocket.
static func spots(objects: Array, m: Dictionary, count := 3) -> Array:
	var R: float = Phys.R
	var W: float = Phys.W
	var H: float = Phys.H
	var live: Array = objects.filter(func(b): return b.get("active", true) != false)
	var ids: Array = Rules.legal_targets(m, objects, m.get("turn")).map(func(v): return int(v))
	var best_of := {}
	for b in live:
		if not (int(b.id) in ids):
			continue
		var bp := Vector2(float(b.x), float(b.y))
		for k in 6:
			var pk := Guide._pocket(k)
			var pp := Vector2(float(pk[0]), float(pk[1]))
			var L := bp.distance_to(pp)
			if L < 2.5 * R or not _clear(bp, pp, live, [int(b.id)], 2 * R):
				continue
			var u := (bp - pp) / L   # from the pocket through the ball: the white comes from this side
			var ghost := bp + u * 2 * R
			# middle pockets take only a ball coming in fairly square
			if k == 1 or k == 4:
				if absf(u.y) < 0.55:
					continue
			var key := "%d/%d" % [int(b.id), k]
			for off in OFFSETS:
				var dir: Vector2 = u.rotated(deg_to_rad(float(off)))
				for d in DISTS:
					var s: Vector2 = ghost + dir * float(d) * R
					if not _legal(s, live, m, R, W, H):
						continue
					if not _clear(s, ghost, live, [int(b.id)], 2 * R):
						continue
					var value: float = 1.0 - absf(float(off)) / 60.0 - 0.35 * L / W - minf(0.4, 0.12 * absf(float(d) - 12.0) / 12.0)
					if not best_of.has(key) or float(best_of[key].value) < value:
						best_of[key] = {"x": s.x, "y": s.y, "ball": int(b.id), "pocket": k, "cut": absf(float(off)), "value": value}
	var all: Array = best_of.values()
	all.sort_custom(func(a, c): return float(a.value) > float(c.value))
	return all.slice(0, count)

## Where the white may be put: on the cloth, clear of every ball, behind the head string or in the D when the rules say so.
static func _legal(s: Vector2, live: Array, m: Dictionary, R: float, W: float, H: float) -> bool:
	if s.x < 1.3 * R or s.x > W - 1.3 * R or s.y < 1.3 * R or s.y > H - 1.3 * R:
		return false
	if m.get("placement") == "head" and s.x > W / 4:
		return false
	if m.get("game") == "snooker" and not Rules.in_d({"x": s.x, "y": s.y}):
		return false
	for o in live:
		if Vector2(float(o.x), float(o.y)).distance_to(s) < 2 * R + 0.5:
			return false
	return true

## No ball (but those in `skip`) within `gap` of the segment a-b.
static func _clear(a: Vector2, b: Vector2, live: Array, skip: Array, gap: float) -> bool:
	var ab := b - a
	var l2 := ab.length_squared()
	for o in live:
		if int(o.id) in skip or int(o.id) == 0:
			continue
		var p := Vector2(float(o.x), float(o.y))
		var t := 0.0 if l2 < 1e-9 else clampf((p - a).dot(ab) / l2, 0.0, 1.0)
		if p.distance_to(a + ab * t) < gap - 0.01:
			return false
	return true

extends Node
## Cue Lab table physics. Line-for-line port of cue-lab-local/dist/physics.mjs.
## Units: centimetres, seconds. Table frame: x right, y down the screen (toward the
## near rail), z down into the cloth. The 3D view maps table (x, y) to world (x, z).
## Keep this file in step with physics.mjs: the feel of the game lives here.

const POOL_R := 3.1
const SNOOKER_R := 3.35
const REAL_POOL_R := 2.8575
const REAL_SNOOKER_R := 2.625

var W := 224.0
var H := 112.0
var R := POOL_R
var game := ""
var pockets: Array[Vector2] = []
## Cushion noses and angled pocket facings, in table centimetres.
var pocket_shape := {"cornerMouth": 7.1, "cornerBack": 2.4, "cornerDepth": 4.7, "sideHalf": 5.8, "sideBack": 7.0, "sideDepth": 4.0}
var pocket_scale := 1.0
var hole_size := {"corner": 2 * POOL_R, "side": 1.8 * POOL_R}
## Flat list of segments: ax, ay, bx, by, ax, ay, ...
var cushions := PackedFloat64Array()
## Pocket throat outlines (table cm), one per pocket, for drawing.
var jaw_outlines: Array = []

const RACK_ORIENTATION := [0.0, 1.0, 0.0, 0.0]
const BALL_E := 0.92
const SLIDE_DECEL := 150.0
const ROLL_DECEL := 11.0
const SPIN_DECEL := 24.0
const PACKED_E := 0.5

func _init() -> void:
	set_table_profile("eight")

func _ready() -> void:
	print("CUELAB_NATIVE_SIM ", _native != null)   # build checks: the C++ physics loaded on this platform
	if OS.has_feature("ios"):
		# iPhone prints go to the system log, which the simulator check can't read: leave a small status file instead
		var f := FileAccess.open("user://cuelab_boot.txt", FileAccess.WRITE)
		if f != null:
			f.store_string("CUELAB_NATIVE_SIM %s\n" % (_native != null))

func set_table_profile(g: String = "eight") -> void:
	if g == game and not cushions.is_empty():
		return
	game = g
	var snooker := g == "snooker"
	W = 356.9 if snooker else 224.0
	H = 177.8 if snooker else 112.0
	R = SNOOKER_R if snooker else POOL_R
	# Pocket openings tuned for mobile play. 8-ball and 9-ball: corner 1.5 ball
	# diameters, side 1.4 (user, 2026-11-26). Snooker stays 1.6/1.5.
	var base: Dictionary
	if snooker:
		base = {"cornerMouth": 5.8, "cornerBack": 2.4, "cornerDepth": 4.0, "sideHalf": 4.8, "sideBack": 5.4, "sideDepth": 3.5}
	else:
		base = {"cornerMouth": 7.1, "cornerBack": 2.4, "cornerDepth": 4.7, "sideHalf": 5.8, "sideBack": 7.0, "sideDepth": 4.0}
	var corner_balls := 1.6 if snooker else 1.5
	var side_balls := 1.5 if snooker else 1.4
	pocket_scale = corner_balls * 2.0 * R / sqrt(2.0) / base.cornerMouth
	var side_scale: float = side_balls * R / base.sideHalf
	for k in ["cornerMouth", "cornerBack", "cornerDepth"]:
		pocket_shape[k] = base[k] * pocket_scale
	for k in ["sideHalf", "sideBack", "sideDepth"]:
		pocket_shape[k] = base[k] * side_scale
	# The cushion is cut back into the pocket (see physics.mjs for the history).
	pocket_shape.cornerMouth -= 0.1 * R
	pocket_shape.cornerBack -= 0.1 * R
	pocket_shape.sideHalf += 0.2 * R
	pocket_shape.sideBack += 0.2 * R
	pocket_shape.sideBack = pocket_shape.sideHalf - 0.25 * pocket_shape.sideDepth
	hole_size = {"corner": corner_balls * R, "side": side_balls * R}
	pockets = [Vector2(0, 0), Vector2(W / 2, 0), Vector2(W, 0), Vector2(0, H), Vector2(W / 2, H), Vector2(W, H)]
	var C: float = pocket_shape.cornerMouth
	var B: float = pocket_shape.cornerBack
	var D: float = pocket_shape.cornerDepth
	var M: float = pocket_shape.sideHalf
	var T: float = pocket_shape.sideBack
	var Q: float = pocket_shape.sideDepth
	cushions = PackedFloat64Array()
	jaw_outlines = []
	# Rounded jaws: the cushion nose bends in a short curve into the pocket facing.
	var rc := 0.7 * R
	var rs := 0.5 * R
	var corner_jaw := _jaw(C, B, D, rc)
	var side_jaw := _jaw(M, T, Q, rs)
	for p in [Vector2(0, 0), Vector2(W, 0), Vector2(0, H), Vector2(W, H)]:
		var sx := 1.0 if p.x == 0 else -1.0
		var sy := 1.0 if p.y == 0 else -1.0
		var along: Array = []
		var down: Array = []
		for uv in corner_jaw:
			along.append(Vector2(p.x + sx * uv.x, p.y - sy * uv.y))
			down.append(Vector2(p.x - sx * uv.y, p.y + sy * uv.x))
		_add(along)
		_add(down)
		var rev := down.duplicate()
		rev.reverse()
		jaw_outlines.append({"pocket": pockets.find(p), "points": along + rev})
	for py in [0.0, H]:
		var sy2 := 1.0 if py == 0 else -1.0
		var left: Array = []
		var right: Array = []
		for uv in side_jaw:
			left.append(Vector2(W / 2 - uv.x, py - sy2 * uv.y))
			right.append(Vector2(W / 2 + uv.x, py - sy2 * uv.y))
		_add(left)
		_add(right)
		var rev2 := right.duplicate()
		rev2.reverse()
		jaw_outlines.append({"pocket": pockets.find(Vector2(W / 2, py)), "points": left + rev2})
	# Straight cushions between the jaws.
	for y in [0.0, H]:
		cushions.append_array([C + rc, y, W / 2 - M - rs, y, W / 2 + M + rs, y, W - C - rc, y])
	for x in [0.0, W]:
		cushions.append_array([x, C + rc, x, H - C - rc])

func _jaw(tip: float, back: float, depth: float, r: float) -> Array:
	var length := sqrt((back - tip) * (back - tip) + depth * depth)
	var k: float = min(0.6, r * 1.4 / length)
	var p0 := Vector2(tip + r, 0)
	var p1 := Vector2(tip, 0)
	var p2 := Vector2(tip + (back - tip) * k, depth * k)
	var pts: Array = []
	for i in 6:
		var t := i / 5.0
		var a := (1 - t) * (1 - t)
		var b := 2 * (1 - t) * t
		var c := t * t
		pts.append(Vector2(a * p0.x + b * p1.x + c * p2.x, a * p0.y + b * p1.y + c * p2.y))
	pts.append(Vector2(back, depth))
	return pts

func _add(pts: Array) -> void:
	for i in range(pts.size() - 1):
		cushions.append_array([pts[i].x, pts[i].y, pts[i + 1].x, pts[i + 1].y])

func aim_at_pocket(cue: Dictionary, ball: Dictionary, index: int) -> float:
	var p := pockets[index]
	var d := sqrt((p.x - ball.x) ** 2 + (p.y - ball.y) ** 2)
	var nx: float = (p.x - ball.x) / d
	var ny: float = (p.y - ball.y) / d
	return rad_to_deg(atan2(ball.y - 2 * R * ny - cue.y, ball.x - 2 * R * nx - cue.x))

## Where the slate is cut away behind each corner mouth.
func corner_hole() -> Dictionary:
	var k := pocket_scale
	return {"offset": 0.2 * k, "draw": hole_size.corner, "radius": hole_size.corner - 0.35 * R}

func side_hole() -> Dictionary:
	return {"depth": pocket_shape.sideDepth * 0.9, "draw": hole_size.side}

func captured_pocket(b: Ball) -> int:
	var C: float = pocket_shape.cornerMouth
	var T: float = pocket_shape.sideBack
	var Q: float = pocket_shape.sideDepth
	var k := pocket_scale
	var ch := corner_hole()
	var speed := sqrt(b.vx * b.vx + b.vy * b.vy)
	var hole: float = ch.radius * (1 - 0.1 * clamp((speed - 220) / 400.0, 0.0, 1.0))
	var sh := side_hole()
	for i in pockets.size():
		var p := pockets[i]
		var v: float = b.y if p.y == 0 else H - b.y
		if absf(p.x - W / 2) < 0.01:
			if (v < -Q and abs(b.x - p.x) < T - R + 0.15) or sqrt((b.x - p.x) ** 2 + (v + sh.depth) ** 2) < sh.draw:
				return i
			continue
		var u: float = b.x if p.x == 0 else W - b.x
		if (u + v < 2.5 * k and abs(u - v) < 6 * k and u < C and v < C) or sqrt((u + ch.offset) ** 2 + (v + ch.offset) ** 2) < hole:
			return i
	return -1

func _nearest_pocket(b: Ball) -> int:
	var best := 0
	var d := INF
	for i in pockets.size():
		var q := sqrt((b.x - pockets[i].x) ** 2 + (b.y - pockets[i].y) ** 2)
		if q < d:
			d = q
			best = i
	return best

func _escaped_pocket(b: Ball) -> int:
	var m := 4 * R
	if b.x > -m and b.x < W + m and b.y > -m and b.y < H + m:
		return -1
	return _nearest_pocket(b)

## How directly a ball is heading into its nearest pocket (1 straight in, 0 across, < 0 away).
func _jaw_into_hole(b: Ball) -> float:
	var best := pockets[0]
	var bd := INF
	for q in pockets:
		var d := sqrt((b.x - q.x) ** 2 + (b.y - q.y) ** 2)
		if d < bd:
			bd = d
			best = q
	var tx := best.x - b.x
	var ty := best.y - b.y
	var v := sqrt(b.vx * b.vx + b.vy * b.vy)
	if v < 1e-9 or bd < 1e-9:
		return 1.0
	return (b.vx * tx + b.vy * ty) / (v * bd)

## Cushion response; returns the impact (empty when the ball touched no cushion).
func rebound(b: Ball) -> Dictionary:
	if b.x >= R and b.x <= W - R and b.y >= R and b.y <= H - R:
		return {}
	var impact := {}
	var n := cushions.size()
	var i := 0
	while i < n:
		var ax := cushions[i]
		var ay := cushions[i + 1]
		var bx := cushions[i + 2]
		var by := cushions[i + 3]
		i += 4
		var ex := bx - ax
		var ey := by - ay
		var u: float = clamp(((b.x - ax) * ex + (b.y - ay) * ey) / (ex * ex + ey * ey), 0.0, 1.0)
		var dx := b.x - (ax + u * ex)
		var dy := b.y - (ay + u * ey)
		var d := sqrt(dx * dx + dy * dy)
		if d >= R:
			continue
		var nx: float
		var ny: float
		if d < 0.00001:
			var L := sqrt(ex * ex + ey * ey)
			if L == 0:
				L = 1
			nx = -ey / L
			ny = ex / L
			if nx * (W / 2 - b.x) + ny * (H / 2 - b.y) < 0:
				nx = -nx
				ny = -ny
		else:
			nx = dx / d
			ny = dy / d
		var vn := b.vx * nx + b.vy * ny
		b.x += nx * (R - d)
		b.y += ny * (R - d)
		if vn >= 0:
			continue
		var speed := -vn
		var jaw := ax != bx and ay != by
		impact = {"x": b.x - nx * R, "y": b.y - ny * R, "nx": nx, "ny": ny, "speed": speed, "jaw": jaw}
		var restitution: float
		if jaw:
			restitution = 0.08 + 0.52 * max(clamp((0.7 - _jaw_into_hole(b)) / 0.7, 0.0, 1.0), 0.8 * clamp((speed - 60) / 200.0, 0.0, 1.0))
		else:
			restitution = clamp(0.9 - 0.16 * speed / 500.0, 0.72, 0.9)
		var tx := -ny
		var ty := nx
		var vt := b.vx * tx + b.vy * ty
		var slip := vt + b.side
		var maxJ := 0.14 * (1 + restitution) * speed
		var J: float = min(maxJ, abs(slip) / 3.5) * sign(slip)
		b.vx += (1 + restitution) * speed * nx - J * tx
		b.vy += (1 + restitution) * speed * ny - J * ty
		b.side = b.side - 2.5 * J
		var ut := b.ux * tx + b.uy * ty
		var vn_after := b.vx * nx + b.vy * ny
		var un_after := 0.3 * vn_after
		b.ux = un_after * nx + ut * tx
		b.uy = un_after * ny + ut * ty
	return impact

static func _spin_quat(q: PackedFloat64Array, wx: float, wy: float, wz: float, dt: float) -> void:
	var a := q[0]
	var b := q[1]
	var c := q[2]
	var d := q[3]
	var h := 0.5 * dt
	var na := a + h * (-wx * b - wy * c - wz * d)
	var nb := b + h * (wx * a + wy * d - wz * c)
	var nc := c + h * (wy * a + wz * b - wx * d)
	var nd := d + h * (wz * a + wx * c - wy * b)
	var nn := sqrt(na * na + nb * nb + nc * nc + nd * nd)
	if nn == 0:
		nn = 1
	q[0] = na / nn
	q[1] = nb / nn
	q[2] = nc / nn
	q[3] = nd / nn

## Ball-ball friction produces cut- and spin-induced throw.
static func _ball_friction(v: float) -> float:
	return 0.35 * (0.00995 + 0.108 * exp(-1.088 * v / 100.0))

## Progressive cue: fine control for touch shots, ~9.5 m/s for a full break.
static func power_to_speed(p: float) -> float:
	return max(0.0, p) * 6 + 0.035 * max(0.0, p) ** 2

class Ball:
	var id := 0
	var x := 0.0
	var y := 0.0
	var vx := 0.0
	var vy := 0.0
	var ux := 0.0
	var uy := 0.0
	var side := 0.0
	var active := true
	var pot_time := -1.0
	var pocket := -1
	var roll_x := 0.0
	var roll_y := 0.0
	var twist := 0.0
	var q := PackedFloat64Array([0.0, 1.0, 0.0, 0.0])
	var jaw_n := 0
	var jaw_t := -1.0
	var meta := {}

	func to_dict() -> Dictionary:
		var d := meta.duplicate()
		d.merge({"id": id, "x": x, "y": y, "vx": vx, "vy": vy, "ux": ux, "uy": uy, "side": side, "active": active,
			"potTime": pot_time if pot_time >= 0 else null, "pocket": pocket if pocket >= 0 else null,
			"rollX": roll_x, "rollY": roll_y, "twist": twist, "q": Array(q)}, true)
		return d

	func snap() -> Dictionary:
		return {"x": x, "y": y, "active": active, "id": id, "rollX": roll_x, "rollY": roll_y, "twist": twist, "q": Array(q),
			"potTime": pot_time if pot_time >= 0 else null, "pocket": pocket if pocket >= 0 else null}

static func _orient(d: Dictionary) -> PackedFloat64Array:
	var q = d.get("q")
	if q is Array and q.size() == 4:
		return PackedFloat64Array(q)
	return PackedFloat64Array(RACK_ORIENTATION)

static func _from(d: Dictionary, id: int) -> Ball:
	var b := Ball.new()
	b.meta = d
	b.id = id
	b.x = d.x
	b.y = d.y
	b.roll_x = d.get("rollX", 0.0)
	b.roll_y = d.get("rollY", 0.0)
	b.twist = d.get("twist", 0.0)
	b.q = _orient(d)
	return b

## Time back from the end of a sub-step to when two separating balls first touched,
## if that touch began during this sub-step; 0 otherwise.
func _grazed(d: float, pw: float, ww: float, h: float) -> float:
	if pw <= 0 or ww < 1e-9:
		return 0.0
	var disc := pw * pw - ww * (d * d - 4 * R * R)
	if disc <= 0:
		return 0.0
	var s := (pw + sqrt(disc)) / ww
	return s if s <= h else 0.0

var _balls: Array[Ball] = []

func _packed(c: Ball, b: Ball) -> bool:
	if c.id == 0 or b.id == 0:
		return false
	var lim := 2 * R + 0.15
	for o in _balls:
		if o == c or o == b or not o.active:
			continue
		if abs(o.x - b.x) < lim and abs(o.y - b.y) < lim and sqrt((o.x - b.x) ** 2 + (o.y - b.y) ** 2) < lim:
			return true
	return false

func _collide(c: Ball, b: Ball, nx: float, ny: float, rel: float, events: Array, t: float) -> void:
	var Jn := (1 + (PACKED_E if _packed(c, b) else BALL_E)) / 2.0 * rel
	c.vx -= Jn * nx
	c.vy -= Jn * ny
	b.vx += Jn * nx
	b.vy += Jn * ny
	var tx := ny
	var ty := -nx
	var vrel := (c.vx - b.vx) * tx + (c.vy - b.vy) * ty + c.side + b.side
	if abs(vrel) > 1e-6:
		var s := signf(vrel)
		var J: float = min(_ball_friction(abs(vrel)) * Jn, abs(vrel) / 7.0)
		b.vx += s * J * tx
		b.vy += s * J * ty
		c.vx -= s * J * tx
		c.vy -= s * J * ty
		c.side = c.side - 2.5 * s * J
		b.side = b.side - 2.5 * s * J
	events.append({"type": "contact", "t": t, "balls": [c.id, b.id], "speed": rel, "x": c.x + nx * R, "y": c.y + ny * R,
		"pos": {c.id: [c.x, c.y], b.id: [b.x, b.y]}, "v": {c.id: [c.vx, c.vy], b.id: [b.vx, b.vy]}})

## opts: cue, ball, angle (deg), power (0..100), top, side, objects, record, game, fine, track, until (Callable).
## Uses the native CueSim (C++, same results, ~150x faster) when the extension is loaded;
## stop rules then go as a Dictionary: {"kind": "aimRef"} or {"kind": "guide", "obj", "white", "bank"}.
var _native: RefCounted = ClassDB.instantiate("CueSim") if ClassDB.class_exists("CueSim") else null
var _native_lock := Mutex.new()

func simulate(opts: Dictionary) -> Dictionary:
	if _native and not (opts.get("until") is Callable):
		_native_lock.lock()
		var res: Dictionary = _native.simulate(opts)
		_native_lock.unlock()
		return res
	var g: String = opts.get("game", "eight")
	set_table_profile(g)
	var angle: float = opts.get("angle", 0.0)
	var power: float = opts.get("power", 40.0)
	var top: float = opts.get("top", 0.0)
	var side: float = opts.get("side", 0.0)
	if not is_finite(angle): angle = 0.0
	power = clamp(power, 0.0, 100.0) if is_finite(power) else 0.0
	if not is_finite(top): top = 0.0
	if not is_finite(side): side = 0.0
	var record: bool = opts.get("record", true)
	var fine: bool = opts.get("fine", false)
	var track: bool = opts.get("track", false)
	var until = opts.get("until")
	var a := deg_to_rad(angle)
	var speed := power_to_speed(power)
	var offset := sqrt(top * top + side * side)
	var factor := 2.0 / offset if offset > 2 else 1.0
	top *= factor
	side *= factor
	var roll := speed * 2.5 * 0.85 / R
	var draw_roll := speed * 2.5 * 0.5 / R
	var top_effect := signf(top) * 2 * pow(min(2.0, abs(top)) / 2.0, 0.6)
	var cue_d: Dictionary = opts.cue
	var cue := _from(cue_d, 0)
	cue.vx = cos(a) * speed
	cue.vy = sin(a) * speed
	cue.ux = cos(a) * draw_roll * top_effect
	cue.uy = sin(a) * draw_roll * top_effect
	cue.side = roll * side
	_balls = [cue]
	var objs: Array = opts.get("objects") if opts.get("objects") != null else [opts.ball]
	for i in objs.size():
		var o: Dictionary = objs[i]
		var b := _from(o, o.get("id", i + 1) if o.get("id") != null else i + 1)
		b.active = o.get("active", true) != false
		_balls.append(b)
	var balls := _balls
	var frames: Array = []
	var paths: Array = []
	for b in balls:
		paths.append([])
	var events: Array = []
	var distance := 0.0
	var dt := 1.0 / 240.0
	if speed > 0:
		events.append({"type": "cue", "t": 0.0, "ball": 0, "speed": speed})
	var capture := func(t: float) -> void:
		if not record:
			return
		var snaps: Array = []
		for b in balls:
			snaps.append(b.snap())
		frames.append({"t": t, "balls": snaps})
		for i in balls.size():
			if balls[i].active:
				paths[i].append(Vector2(balls[i].x, balls[i].y))
	capture.call(0.0)
	var tracks = null
	if track:
		tracks = []
		for b in balls:
			tracks.append(PackedFloat64Array([0.0, b.x, b.y]))
	var elapsed := 0.0
	var partial := false
	var nb := balls.size()
	var two_r := 2 * R
	for step in range(1, 7201):
		# Sub-step fast frames so no ball moves more than ~60% of its radius per sub-step.
		var vmax := 0.0
		for b in balls:
			if b.active:
				vmax = max(vmax, sqrt(b.vx * b.vx + b.vy * b.vy))
		var subs: int = max(1, ceili(vmax * dt / (R * 0.6)))
		var h := dt / subs
		for sub in range(1, subs + 1):
			elapsed = (step - 1) * dt + sub * h
			for i in nb:
				var b := balls[i]
				if not b.active:
					continue
				# Sliding: kinetic friction moves v and the spin surface speed u toward each other.
				var slip_x := b.vx - b.ux
				var slip_y := b.vy - b.uy
				var slip := sqrt(slip_x * slip_x + slip_y * slip_y)
				if slip > 0.03:
					var change: float = min(SLIDE_DECEL * h, slip / 3.5)
					var cdx := change * slip_x / slip
					var cdy := change * slip_y / slip
					b.vx -= cdx
					b.vy -= cdy
					b.ux += 2.5 * cdx
					b.uy += 2.5 * cdy
				else:
					var v := sqrt(b.vx * b.vx + b.vy * b.vy)
					var scale: float = max(0.0, 1 - ROLL_DECEL * h / v) if v > 0 else 0.0
					b.vx *= scale
					b.vy *= scale
					b.ux = b.vx
					b.uy = b.vy
				if b.side != 0:
					var s := absf(b.side)
					var ns: float = max(0.0, s - SPIN_DECEL * h - s * 0.25 * h)
					b.side = signf(b.side) * (0.0 if ns < 0.05 else ns)
				b.roll_x += b.uy / R * h
				b.roll_y -= b.ux / R * h
				b.twist += b.side / R * h
				_spin_quat(b.q, b.uy / R, -b.ux / R, -b.side / R, h)
				var mdx := b.vx * h
				var mdy := b.vy * h
				b.x += mdx
				b.y += mdy
				if i == 0:
					distance += sqrt(mdx * mdx + mdy * mdy)
			# Resolve this sub-step's contacts in the order they actually happened.
			var hits: Array = []
			for i in nb:
				var c := balls[i]
				if not c.active:
					continue
				for j in range(i + 1, nb):
					var b := balls[j]
					if not b.active:
						continue
					if c.vx == 0 and c.vy == 0 and b.vx == 0 and b.vy == 0:
						continue
					var wx := b.vx - c.vx
					var wy := b.vy - c.vy
					var reach := two_r + sqrt(wx * wx + wy * wy) * h
					var dx := b.x - c.x
					var dy := b.y - c.y
					if dx > reach or dx < -reach or dy > reach or dy < -reach:
						continue
					var d := sqrt(dx * dx + dy * dy)
					if d <= 0:
						continue
					var ww := wx * wx + wy * wy
					var pw := dx * wx + dy * wy
					if d < two_r:
						var s: float
						if pw < 0 and ww > 1e-9:
							s = clamp((pw + sqrt(max(0.0, pw * pw - ww * (d * d - 4 * R * R)))) / ww, 0.0, h)
						else:
							s = _grazed(d, pw, ww, h)
						hits.append([c, b, s, hits.size()])
					else:
						var s2 := _grazed(d, pw, ww, h)
						if s2 > 0:
							hits.append([c, b, s2, hits.size()])
			if hits.size() > 1:
				hits.sort_custom(func(p, q): return p[2] > q[2] or (p[2] == q[2] and p[3] < q[3]))
			var collided := {}
			for hit in hits:
				var c: Ball = hit[0]
				var b: Ball = hit[1]
				var dx := b.x - c.x
				var dy := b.y - c.y
				var d := sqrt(dx * dx + dy * dy)
				if d <= 0:
					continue
				var wx := b.vx - c.vx
				var wy := b.vy - c.vy
				var ww := wx * wx + wy * wy
				var pw := dx * wx + dy * wy
				var can_rewind := not collided.has(c) and not collided.has(b)
				var graze := _grazed(d, pw, ww, h) if can_rewind and (d >= two_r or pw > 0) else 0.0
				if d >= two_r and graze == 0:
					continue
				if can_rewind and (graze != 0 or (pw < 0 and ww > 1e-9)):
					# Rewind both balls to the exact moment of contact so the cut angle is exact.
					var disc := pw * pw - ww * (d * d - 4 * R * R)
					var s: float = graze if graze != 0 else clamp((pw + sqrt(max(0.0, disc))) / ww, 0.0, h)
					c.x -= c.vx * s
					c.y -= c.vy * s
					b.x -= b.vx * s
					b.y -= b.vy * s
					dx = b.x - c.x
					dy = b.y - c.y
					d = sqrt(dx * dx + dy * dy)
					if d == 0:
						d = two_r
					var nx := dx / d
					var ny := dy / d
					var rel := (c.vx - b.vx) * nx + (c.vy - b.vy) * ny
					if rel > 0:
						_collide(c, b, nx, ny, rel, events, elapsed - s)
						collided[c] = true
						collided[b] = true
					c.x += c.vx * s
					c.y += c.vy * s
					b.x += b.vx * s
					b.y += b.vy * s
					dx = b.x - c.x
					dy = b.y - c.y
					d = sqrt(dx * dx + dy * dy)
				if d < two_r and d > 0:
					var nx2 := dx / d
					var ny2 := dy / d
					var overlap := (two_r - d) / 2
					c.x -= nx2 * overlap
					c.y -= ny2 * overlap
					b.x += nx2 * overlap
					b.y += ny2 * overlap
					var rel2 := (c.vx - b.vx) * nx2 + (c.vy - b.vy) * ny2
					if rel2 > 0:
						_collide(c, b, nx2, ny2, rel2, events, elapsed)
						collided[c] = true
						collided[b] = true
			# Cushions and pockets after the ball contacts of this sub-step.
			for i in nb:
				var b := balls[i]
				if not b.active:
					continue
				var rail := rebound(b)
				if not rail.is_empty():
					var ev := {"type": "rail", "ball": b.id, "t": elapsed, "bx": b.x, "by": b.y, "vx": b.vx, "vy": b.vy}
					ev.merge(rail)
					events.append(ev)
					# A ball rattling in the throat (four jaw hits within 0.3 s) drops.
					if rail.jaw:
						b.jaw_n = b.jaw_n + 1 if b.jaw_t >= 0 and elapsed - b.jaw_t < 0.3 else 1
						if b.jaw_n == 1:
							b.jaw_t = elapsed
				var pocket := captured_pocket(b)
				if pocket == -1 and b.jaw_n >= 4:
					pocket = _nearest_pocket(b)
				if pocket == -1:
					pocket = _escaped_pocket(b)
				if pocket != -1:
					b.active = false
					b.pot_time = elapsed
					b.pocket = pocket
					events.append({"type": "scratch" if i == 0 else "pot", "ball": b.id, "pocket": pocket, "t": elapsed,
						"speed": sqrt(b.vx * b.vx + b.vy * b.vy), "bx": b.x, "by": b.y})
			if fine:
				capture.call(elapsed)
			if tracks != null:
				for i in nb:
					var b := balls[i]
					if not b.active and b.pot_time != elapsed:
						continue
					var T: PackedFloat64Array = tracks[i]
					var n := T.size()
					if n >= 3 and T[n - 2] == b.x and T[n - 1] == b.y:
						continue
					T.append_array([elapsed, b.x, b.y])
					tracks[i] = T
		if not fine and step % 4 == 0:
			capture.call(elapsed)
		var stopped := true
		for b in balls:
			if b.active and (sqrt(b.vx * b.vx + b.vy * b.vy) >= 0.1 or sqrt(b.ux * b.ux + b.uy * b.uy) >= 0.1):
				stopped = false
				break
		if stopped:
			for b in balls:
				b.vx = 0
				b.vy = 0
				b.ux = 0
				b.uy = 0
				b.side = 0
			capture.call(elapsed)
			break
		if (until is Callable and until.call(balls, events, elapsed)) or (until is Dictionary and _until_dict(until, balls, events)):
			partial = true
			break
	# JS sort is stable: keep insertion order for equal times.
	for k in events.size():
		events[k]["_i"] = k
	events.sort_custom(func(p, q): return p.t < q.t or (p.t == q.t and p._i < q._i))
	for e in events:
		e.erase("_i")
	var end: Array = []
	for b in balls:
		end.append(b.to_dict())
	return {"startCue": cue_d.duplicate(), "angle": angle, "power": power, "frames": frames, "paths": paths, "events": events,
		"distance": distance, "tracks": tracks, "end": end, "duration": elapsed, "limited": elapsed >= 30, "partial": partial}

static func _until_dict(u: Dictionary, balls: Array, events: Array) -> bool:
	var kind: String = str(u.get("kind", ""))
	if kind == "coachPot":
		var tid := int(u.get("pot", -1))
		for e in events:
			var t: String = str(e.get("type", ""))
			if t == "scratch" or (t == "pot" and int(e.get("ball", -1)) == 0):
				return true
			if t == "pot" and int(e.get("ball", -1)) == tid:
				return true
		return false
	if kind == "firstHit":
		for e in events:
			var t: String = str(e.get("type", ""))
			if t == "contact" and e.get("balls", []).has(0):
				return true
			if t == "scratch" or (t == "pot" and int(e.get("ball", -1)) == 0):
				return true
		return false
	if kind == "aimRef":
		for e in events:
			var t: String = str(e.get("type", ""))
			if t == "contact" or t == "scratch" or (t == "rail" and int(e.get("ball", -1)) == 0):
				return true
		return false
	if kind == "guide":
		var seen_contact := false
		for e in events:
			var t: String = str(e.get("type", ""))
			if t == "contact" and e.get("balls", []).has(0):
				seen_contact = true
			elif t == "scratch":
				return true
		if seen_contact and not bool(u.get("bank", false)):
			var obj_dist := float(u.get("obj", 0.0))
			var white_dist := float(u.get("white", 0.0))
			if obj_dist <= 0.0 and white_dist <= 0.0:
				return true
	return false

extends RefCounted
## Zero trust for online play (port of the app's online.mjs): every message from the server is checked field
## by field before the game uses it. Names are cleaned and only ever shown as plain text.
## Godot's JSON gives every number as a float, so "integer" means a whole-number float here.

const CODE_RE := "^[A-HJ-NP-Z2-9]{8}$"
const GAMES := ["eight", "uk", "nine", "snooker"]
const KINDS := ["shot", "aim", "state", "net", "choice", "resign"]
const MOVE_KEYS := ["n", "angle", "power", "top", "side", "cue", "end", "kind", "call", "m"]
const ONS := ["menu", "game"]

static var _re := {}

static func _rx(p: String) -> RegEx:
	if not _re.has(p):
		var r := RegEx.new()
		r.compile(p)
		_re[p] = r
	return _re[p]

static func num(v, lo: float, hi: float) -> bool:
	return (typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT) and is_finite(float(v)) and float(v) >= lo and float(v) <= hi

static func int_in(v, lo: float, hi: float) -> bool:
	return num(v, lo, hi) and float(v) == floor(float(v))

static func valid_code(c) -> bool:
	return typeof(c) == TYPE_STRING and _rx(CODE_RE).search(c) != null

## Letters, numbers, space . _ - ; at most 16; "Player" when nothing is left.
static func clean_name(n) -> String:
	var s := _rx("[^\\p{L}\\p{N} ._-]").sub("" if n == null else str(n), "", true).strip_edges().left(16)
	return s if s != "" else "Player"

## Friend tag / unique username: clean unique names ("dmex") and legacy accounts ("ola-x2z"), lower case.
static func clean_tag(t) -> String:
	var v := ("" if t == null else str(t)).strip_edges().to_lower()
	if _rx("^[\\p{L}\\p{N}][\\p{L}\\p{N}_.-]{1,15}(?:-[a-z2-9]{3})?$").search(v) == null:
		return ""
	return v

## App validUsername: a real name (not You / Player / Friend / Opponent; normalizes '_' like PreSignUpFunction).
static func valid_username(n: String) -> bool:
	if _rx("^[\\p{L}\\p{N}][\\p{L}\\p{N} ._-]{1,15}$").search(n) == null:
		return false
	return _rx("(?i)^(you|player( ?\\d+)?|friend|opponent)$").search(n.replace("_", " ").strip_edges()) == null

static func _friend(f):
	if typeof(f) != TYPE_DICTIONARY or clean_tag(f.get("tag")) == "":
		return null
	var on = f.get("on")
	return {"tag": clean_tag(f.tag), "name": clean_name(f.get("name")), "on": on if on is String and on in ONS else null}

static func _point(p) -> bool:
	return typeof(p) == TYPE_DICTIONARY and num(p.get("x"), -50, 450) and num(p.get("y"), -50, 250)

## Same limits as the server: known keys only, bounded numbers.
static func check_move(d) -> bool:
	if typeof(d) != TYPE_DICTIONARY:
		return false
	if JSON.stringify(d).length() > 3000:
		return false
	for k in d.keys():
		if not (k in MOVE_KEYS):
			return false
	if not int_in(d.get("n"), 0, 1e6):
		return false
	if not (d.get("kind") is String and d.kind in KINDS):
		return false
	if d.kind == "net" and not (d.get("call") is String and _rx("^rtt:\\d{1,5}$").search(d.call) != null):
		return false
	if d.has("m") and d.m != null and not (d.kind == "state" and clean_state(d.m) != null):
		return false
	if d.has("angle") and not num(d.angle, -720, 720):
		return false
	if d.has("power") and not num(d.power, 0, 100):
		return false
	if d.has("top") and not num(d.top, -2, 2):
		return false
	if d.has("side") and not num(d.side, -2, 2):
		return false
	if d.has("cue") and not _point(d.cue):
		return false
	if d.has("end"):
		if not (d.end is Array) or d.end.size() > 23:
			return false
		var seen := {}
		for b in d.end:
			if not _point(b) or not int_in(b.get("id"), 0, 22) or typeof(b.get("active")) != TYPE_BOOL or seen.has(int(b.id)):
				return false
			for k in b.keys():
				if not (k in ["id", "x", "y", "active"]):
					return false
			seen[int(b.id)] = true
	if d.has("call") and not (d.call is String and d.call.length() <= 24 and _rx("(?i)^[a-z0-9:_-]*$").search(d.call) != null):
		return false
	if (d.kind == "shot" or d.kind == "aim") and not (num(d.get("angle"), -720, 720) and num(d.get("power"), 0, 100) and _point(d.get("cue"))):
		return false
	return true

# ---------------------------------------------------------------- rules state (shooter's view)
static func _side(v) -> bool:
	return v is String and (v == "human" or v == "cpu")

static func _pair(v, check: Callable):
	if typeof(v) == TYPE_DICTIONARY and v.size() == 2 and v.has("human") and v.has("cpu") and check.call(v.human) and check.call(v.cpu):
		return {"human": v.human, "cpu": v.cpu}
	return null

const _BOOLS := ["breaking", "ballInHand", "freeBallAvailable", "miss", "fullBallMiss", "respotEight", "pushOutAvailable",
	"pushOut", "pushChoice", "foulChoice", "missWarning", "reSpottedBlack"]
const _SIDES_OR_NULL := ["winner", "pushPlayer", "tieBreaker", "offender"]
const SKIP := {}   # marker: field dropped

## One field: returns SKIP when the value is malformed (the field is then left out).
static func _check_field(k: String, v):
	if k in _BOOLS:
		return v if typeof(v) == TYPE_BOOL else SKIP
	if k in _SIDES_OR_NULL:
		return v if v == null or _side(v) else SKIP
	match k:
		"turn", "breaker":
			return v if _side(v) else SKIP
		"groups":
			if v == null:
				return null
			var g = _pair(v, func(x): return x is String and (x == "solids" or x == "stripes"))
			return g if g != null else SKIP
		"scores":
			var s = _pair(v, func(x): return int_in(x, 0, 999))
			return {"human": int(s.human), "cpu": int(s.cpu)} if s != null else SKIP
		"fouls":
			var f = _pair(v, func(x): return int_in(x, 0, 10))
			return {"human": int(f.human), "cpu": int(f.cpu)} if f != null else SKIP
		"placement":
			return v if v == null or (v is String and (v == "head" or v == "D")) else SKIP
		"phase":
			return v if v is String and v in ["red", "colour", "clearance"] else SKIP
		"clearance":
			return int(v) if int_in(v, 16, 22) else SKIP
		"breakScore":
			return int(v) if int_in(v, 0, 999) else SKIP
		"nomination":
			return null if v == null else (int(v) if int_in(v, 16, 21) else SKIP)
		"freeBall":
			return null if v == null else (int(v) if int_in(v, 1, 21) else SKIP)
		"missSequence":
			return int(v) if int_in(v, 0, 10) else SKIP
		"v":
			return int(v) if int_in(v, 0, 1e6) else SKIP
		"foul":
			return v if v == null or (v is String and v.length() <= 96 and _rx("^[A-Za-z0-9 _:,.'-]*$").search(v) != null) else SKIP
		"respot":
			if not (v is Array) or v.size() > 23:
				return SKIP
			for x in v:
				if not int_in(x, 1, 21):
					return SKIP
			return v.map(func(x): return int(x))
	return SKIP

const STATE_KEYS := ["turn", "breaker", "winner", "pushPlayer", "tieBreaker", "offender", "groups", "scores", "fouls",
	"breaking", "ballInHand", "freeBallAvailable", "miss", "fullBallMiss", "respotEight", "pushOutAvailable", "pushOut",
	"pushChoice", "foulChoice", "missWarning", "reSpottedBlack", "placement", "phase", "clearance", "breakScore",
	"nomination", "freeBall", "missSequence", "v", "foul", "respot"]

const FOUL_WIRE := {
	"Scratch": "cue_ball_foul",
	"Cue ball foul": "cue_ball_foul",
	"No object ball hit": "no_object_hit",
	"Wrong ball hit first": "wrong_ball_first",
	"No ball reached a cushion after first contact": "no_rail_after_contact",
	"Illegal break: four object balls must reach cushions": "illegal_break",
	"Cue ball beyond the break line": "past_break_line",
	"Lowest ball must be hit first": "lowest_ball_first",
	"No rail after contact": "no_rail_after_contact",
	"Break must reach four rails or pot": "illegal_break",
	"No ball on hit": "no_ball_on_hit",
	"Push stroke": "push_stroke",
	"Wrong ball first": "wrong_ball_first",
	"Two balls first": "two_balls_first",
	"Multiple colours potted": "multi_colour_pot",
	"Ball not on potted": "ball_not_on_pot",
	"Cue ball outside the D": "outside_d",
	"Snookered behind nominated free ball": "snookered_free_ball",
	"Time expired": "time_expired",
}

static func encode_foul(f) -> Variant:
	if f == null:
		return null
	var s := str(f).strip_edges()
	if s == "":
		return null
	if FOUL_WIRE.has(s):
		return FOUL_WIRE[s]
	var slug := _rx("[^a-z0-9_-]").sub(s.to_lower().replace(" ", "_"), "", true).left(24)
	return slug if slug != "" else "foul"

static func decode_foul(f) -> Variant:
	if f == null:
		return null
	var s := str(f).strip_edges()
	if s == "":
		return null
	for label in FOUL_WIRE:
		if FOUL_WIRE[label] == s:
			return label
	return s.replace("_", " ").capitalize() if _rx("^[a-z0-9_-]{1,24}$").search(s) != null else s

## The fields the shooter sends after each shot (app STATE_FIELDS).
const STATE_FIELDS := ["turn", "breaker", "groups", "breaking", "ballInHand", "placement", "winner", "scores", "phase",
	"clearance", "breakScore", "fouls", "nomination", "freeBall", "freeBallAvailable", "foul", "miss", "fullBallMiss",
	"respot", "respotEight", "pushOutAvailable", "pushOut", "pushPlayer", "pushChoice", "foulChoice", "missSequence",
	"missWarning", "tieBreaker", "reSpottedBlack", "offender"]

static func clean_state(m):
	if typeof(m) != TYPE_DICTIONARY or not _side(m.get("turn")):
		return null
	if m.has("winner") and m.winner != null and not _side(m.winner):
		return null
	var out := {}
	for k in STATE_KEYS:
		if not m.has(k):
			continue
		var val = _check_field(k, m[k])
		if not is_same(val, SKIP):
			out[k] = val
	return out

## The other phone's view: "human" and "cpu" swapped everywhere (app swapSides).
static func swap_sides(m: Dictionary) -> Dictionary:
	var out := {}
	for k in m:
		var v = m[k]
		if typeof(v) == TYPE_DICTIONARY and v.has("human") and v.has("cpu"):
			out[k] = {"human": v.cpu, "cpu": v.human}
		elif v is String and v == "human":
			out[k] = "cpu"
		elif v is String and v == "cpu":
			out[k] = "human"
		else:
			out[k] = v
	return out

# ---------------------------------------------------------------- server messages
static func parse_server(raw: String):
	if raw.length() > 8000:
		return null
	var m = JSON.parse_string(raw)
	if typeof(m) != TYPE_DICTIONARY or not (m.get("t") is String):
		return null
	match m.t:
		"created":
			return {"t": "created", "code": m.code, "game": m.game, "invite": m.get("invite") == true} if valid_code(m.get("code")) and m.get("game") in GAMES else null
		"device":   # the server kept this phone's locked account (same-phone recovery)
			return {"t": "device", "ok": m.get("ok") == true}
		"me":
			return {"t": "me", "tag": clean_tag(m.get("tag")), "name": clean_name(m.get("name"))} if clean_tag(m.get("tag")) != "" else null
		"friends":
			var l = m.get("list")
			var r = m.get("reqs")
			var s = m.get("sent", [])
			if not (l is Array and l.size() <= 100 and r is Array and r.size() <= 30):
				return null
			return {"t": "friends", "list": l.map(_friend).filter(func(x): return x != null), "reqs": r.map(_friend).filter(func(x): return x != null), "sent": s.slice(0, 100).map(_friend).filter(func(x): return x != null) if s is Array else [], "online": m.get("online", []).slice(0, 40).map(_friend).filter(func(x): return x != null) if m.get("online", []) is Array else []}
		"presence":
			var f = _friend(m)
			return null if f == null else {"t": "presence", "tag": f.tag, "name": f.name, "on": f.on}
		"friendReq":
			var f = _friend(m)
			return null if f == null else {"t": "friendReq", "tag": f.tag, "name": f.name}
		"friendCancel":   # the player who asked took the request back
			var ct := clean_tag(m.get("tag"))
			return null if ct == "" else {"t": "friendCancel", "tag": ct}
		"friendSent":
			return {"t": "friendSent", "tag": clean_tag(m.get("tag")), "name": clean_name(m.get("name"))}
		"found":   # "find a friend" results: names and tags only
			var l = m.get("list")
			if not (l is Array and l.size() <= 20):
				return null
			var out := []
			for e in l:
				if e is Dictionary and clean_tag(e.get("tag")) != "":
					out.append({"tag": clean_tag(e.tag), "name": clean_name(e.get("name")), "friend": e.get("friend") == true, "asked": e.get("asked") == true, "sent": e.get("sent") == true})
			return {"t": "found", "q": str(m.get("q", "")).left(24), "list": out}
		"invited":
			if not (valid_code(m.get("code")) and m.get("game") in GAMES and clean_tag(m.get("tag")) != ""):
				return null
			return {"t": "invited", "code": m.code, "game": m.game, "tag": clean_tag(m.tag), "name": clean_name(m.get("name")),
				"expires": float(m.expires) if num(m.get("expires"), 5, 120) else 45.0}
		"declined":
			return {"t": "declined", "name": clean_name(m.get("name"))}
		"joined":
			return {"t": "joined", "code": m.code, "game": m.game, "opponent": clean_name(m.get("opponent"))} if valid_code(m.get("code")) and m.get("game") in GAMES else null
		"opponent":
			return {"t": "opponent", "name": clean_name(m.get("name"))}
		"move":
			return {"t": "move", "d": m.d} if check_move(m.get("d")) else null
		"resumed":
			if not (valid_code(m.get("code")) and m.get("game") in GAMES and m.get("role") in ["host", "guest"]):
				return null
			return {"t": "resumed", "code": m.code, "game": m.game, "role": m.role,
				"opponent": null if m.get("opponent") == null else clean_name(m.opponent), "here": m.get("here") == true}
		"left", "bye", "pong", "away", "back":
			return {"t": m.t}
		"error":
			return {"t": "error", "e": _rx("[^a-z_]").sub(str(m.get("e", "")), "", true).left(20)}
	return null

## The app's seededRandom (FNV-1a seed + mulberry32): both phones rack the same table from the room code.
## All maths is on unsigned 32-bit values, matching JavaScript's Math.imul / >>> bit patterns.
const M32 := 0xFFFFFFFF

static func _imul(a: int, b: int) -> int:
	a &= M32
	b &= M32
	return ((a * (b & 0xFFFF)) + (((a * (b >> 16)) & 0xFFFF) << 16)) & M32

static func seeded_random(text: String) -> Callable:
	var h := [2166136261]
	for i in text.length():
		h[0] = _imul(h[0] ^ text.unicode_at(i), 16777619)
	return func() -> float:
		h[0] = (h[0] + 0x6D2B79F5) & M32
		var x: int = h[0]
		var t := _imul(x ^ (x >> 15), 1 | x)
		t = ((t + _imul(t ^ (t >> 7), 61 | t)) & M32) ^ t
		return float((t ^ (t >> 14)) & M32) / 4294967296.0

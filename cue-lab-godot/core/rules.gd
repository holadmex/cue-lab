extends Node
## Game set-up and rules. Port of dist/games.mjs, match.mjs and snooker.mjs.
## Matches, balls and shot results are Dictionaries with the same keys as the JS app,
## so saved games and online messages stay compatible.

const DIFFICULTY_NAMES := {"easy": "Easy", "medium": "Medium", "hard": "Professional", "pro": "Professional"}
const GAME_NAMES := {"eight": "8-ball", "uk": "UK 8-ball", "nine": "9-ball", "snooker": "Snooker"}
const COLOUR_NAMES := {16: "Yellow", 17: "Green", 18: "Brown", 19: "Blue", 20: "Pink", 21: "Black"}

static func eight_like(g: String) -> bool:
	return g == "eight" or g == "uk"

static func snooker_value(id: int) -> int:
	return 1 if id <= 15 else id - 14

static func shuffle(values: Array, random: Callable = Callable()) -> Array:
	var a := values.duplicate()
	for i in range(a.size() - 1, 0, -1):
		var r: float = random.call() if random.is_valid() else randf()
		var j := int(floor(r * (i + 1)))
		var t = a[i]
		a[i] = a[j]
		a[j] = t
	return a

func snooker_spots() -> Dictionary:
	var W := Phys.W
	var H := Phys.H
	return {16: {"x": 73.7, "y": H / 2 + 29.2}, 17: {"x": 73.7, "y": H / 2 - 29.2}, 18: {"x": 73.7, "y": H / 2},
		19: {"x": W / 2, "y": H / 2}, 20: {"x": W * 0.75, "y": H / 2}, 21: {"x": W - 32.4, "y": H / 2}}

func in_d(p: Dictionary) -> bool:
	return p.x <= 73.7 + 0.01 and Vector2(p.x - 73.7, p.y - Phys.H / 2).length() <= 29.2 + 0.01

func make_rack(game: String, random: Callable = Callable()) -> Dictionary:
	Phys.set_table_profile(game)
	var W := Phys.W
	var H := Phys.H
	var R := Phys.R
	var objects: Array = []
	var cue := {"x": 58.0 if game == "snooker" else W * 0.23, "y": H / 2 + 14 if game == "snooker" else H / 2, "id": 0, "active": true}
	if game == "snooker":
		var spots := snooker_spots()
		for id in spots:
			objects.append({"x": spots[id].x, "y": spots[id].y, "id": int(id), "active": true})
		var id := 1
		for row in 5:
			for col in row + 1:
				objects.append({"x": W * 0.75 + 2 * R + 0.3 + row * (sqrt(3.0) * R + 0.025), "y": H / 2 + (col - row / 2.0) * (2 * R + 0.025), "id": id, "active": true})
				id += 1
	elif game == "nine":
		# Official WPA tournament 9-ball diamond: 1 at apex, 9 dead center, 2 at back tip opposite 1,
		# with remaining low (3-5) and high (6-8) balls alternating across opposing sides of the diamond.
		var low := shuffle([3, 4, 5], random)
		var high := shuffle([6, 7, 8], random)
		var flip: bool = (random.call() if random.is_valid() else randf()) < 0.5
		var a := high if flip else low
		var b := low if flip else high
		var order := [1, a[0], b[0], b[1], 9, a[1], a[2], b[2], 2]
		var i := 0
		for row in 5:
			var n := 3 - absi(2 - row)
			for col in n:
				objects.append({"x": W * 0.68 + (row - 2) * (sqrt(3.0) * R + 0.035), "y": H / 2 + (col - (n - 1) / 2.0) * (2 * R + 0.04), "id": order[i], "active": true})
				i += 1
	else:
		# Official tournament 8-ball & UK Blackball alternating triangle:
		# Row 0 (apex): S   | Row 1: T, S   | Row 2: S, 8, T (8 dead center)
		# Row 3: T, S, T, S | Row 4: S, T, T, S, T (opposite back corners S & T, alternating opposing colours).
		var solids := shuffle([1, 2, 3, 4, 5, 6, 7], random)
		var stripes := shuffle([9, 10, 11, 12, 13, 14, 15], random)
		# In UK 8-ball (World Rules / Blackball) Red (solids) is always at the apex; in US 8-ball apex alternates randomly.
		var swap_groups: bool = game == "eight" and (random.call() if random.is_valid() else randf()) < 0.5
		var first := stripes if swap_groups else solids
		var second := solids if swap_groups else stripes
		var pattern := ["A", "B", "A", "A", "8", "B", "B", "A", "B", "A", "A", "B", "B", "A", "B"]
		var order: Array = []
		var ai := 0
		var bi := 0
		for slot in pattern:
			if slot == "8":
				order.append(8)
			elif slot == "A":
				order.append(first[ai])
				ai += 1
			else:
				order.append(second[bi])
				bi += 1
		var i := 0
		for row in 5:
			for col in row + 1:
				objects.append({"x": W * 0.68 + row * (sqrt(3.0) * R + 0.035), "y": H / 2 + (col - row / 2.0) * (2 * R + 0.04), "id": order[i], "active": true})
				i += 1
	return {"cue": cue, "objects": objects}

## The balls the referee respots after a shot (m.respot / m.respotEight), put back the one way the game, both online
## phones and the test harnesses share (review 25 Dec §2): snooker colours on their spots (respot_colours); a
## 9-ball 9 and an 8-ball 8 on the foot spot, or the first clear place when a ball, the white included, is in the
## way. The white stays where it is.
func respot_after(m: Dictionary, objects: Array, cue) -> void:
	if m.get("game", "") == "snooker":
		respot_colours(objects, m.get("respot", []), cue)
		return
	var ids := []
	if 9 in m.get("respot", []):
		ids.append(9)
	if m.get("respotEight", false):
		ids.append(8)
	for id in ids:
		for b in objects:
			if int(b.id) == id:
				b.merge(safe_spot(objects, cue, Phys.W * .68, Phys.H / 2), true)
				b.active = true

## (x, y) when no live ball, the white included, is within a ball's width of it; else, as the WPA rules spot a ball,
## the nearest clear point on the long string behind it (towards the foot rail), then in front of it (towards the
## head); else the first clear point of an 8 cm grid, else beside the head spot. Online, the shooter's phone places
## it and sends its table, so both phones keep the same place.
static func safe_spot(objects: Array, cue, x: float, y: float) -> Dictionary:
	var live := objects.filter(func(b): return b.get("active", true) != false)
	if cue is Dictionary and cue.get("active", true) != false:
		live.append(cue)
	var clear := func(px, py): return live.all(func(b): return Vector2(b.x - px, b.y - py).length() > 2 * Phys.R + 1)
	if clear.call(x, y):
		return {"x": x, "y": y}
	var edge := Phys.R + 1.0
	var sx := x + .25
	while sx <= Phys.W - edge:
		if clear.call(sx, y):
			return {"x": sx, "y": y}
		sx += .25
	sx = x - .25
	while sx >= Phys.W / 2:
		if clear.call(sx, y):
			return {"x": sx, "y": y}
		sx -= .25
	var yy := 12.0
	while yy < Phys.H - 8:
		var xx := 12.0
		while xx < Phys.W - 8:
			if clear.call(xx, yy):
				return {"x": xx, "y": yy}
			xx += 8
		yy += 8
	return {"x": 55.0, "y": Phys.H / 2}

func respot_colours(objects: Array, ids_in: Array, cue) -> void:
	var ids := ids_in.duplicate() # JS reassigns its own copy; the caller's list is not changed
	var spots := snooker_spots()
	var R := Phys.R
	var occupied := func(p: Dictionary) -> bool:
		for b in objects:
			if b.get("active", true) != false and not ids.has(b.id) and Vector2(b.x - p.x, b.y - p.y).length() < 2 * R + 0.02:
				return true
		return cue != null and cue.get("active", true) != false and Vector2(cue.x - p.x, cue.y - p.y).length() < 2 * R + 0.02
	var order := ids.duplicate()
	order.sort()
	order.reverse()
	for id in order:
		var b = null
		for o in objects:
			if o.id == id:
				b = o
				break
		if b == null:
			continue
		var p = spots[id]
		if occupied.call(p):
			p = null
			for n in [21, 20, 19, 18, 17, 16]:
				if not occupied.call(spots[n]):
					p = spots[n]
					break
			if p == null:
				var base: Dictionary = spots[id]
				for dir in [1, -1]:
					var x: float = base.x
					while x > R and x < Phys.W - R:
						var q := {"x": x, "y": base.y}
						if not occupied.call(q):
							p = q
							break
						x += dir * 0.1
					if p != null:
						break
		if p != null:
			b.x = p.x
			b.y = p.y
			b.active = true
			ids.erase(id)

# ---------------- match (8-ball, Red & Yellow, 9-ball) ----------------

static func group_of(id: int):
	if id >= 1 and id <= 7:
		return "solids"
	if id >= 9 and id <= 15:
		return "stripes"
	return null

static func group_label(game: String, g) -> String:
	if game == "uk":
		return {"solids": "reds", "stripes": "yellows"}.get(g, g)
	return str(g)

static func other(p: String) -> String:
	return "cpu" if p == "human" else "human"

## Snooker Professional: the frame scores at which it gives its two chances.
static func pro_chance_points() -> Array:
	var a := 15 + int(floor(randf() * 46))
	return [a, a + 12 + int(floor(randf() * 31))]

func create_match(difficulty := "medium", game := "eight", breaker := "human") -> Dictionary:
	var m := {"difficulty": difficulty, "game": game, "turn": breaker, "breaker": breaker, "groups": null, "breaking": true,
		"ballInHand": true, "placement": "D" if game == "snooker" else "head", "winner": null, "scores": {"human": 0, "cpu": 0},
		"phase": "red", "clearance": 16, "breakScore": 0, "fouls": {"human": 0, "cpu": 0},
		"message": "Your break." if breaker == "human" else "Opponent breaks."}
	m.realPots = true   # the computer leaves the pots a real player would not play (Planner.REAL_SIDE_FROM)
	if game == "snooker" and difficulty in ["hard", "pro"]:
		m.proChanceAt = pro_chance_points()
	if difficulty in ["hard", "pro"]:
		# how many chances Professional gives this frame, drawn per frame so there is no pattern to read
		# (user 2026-12-11): pool none or one, snooker one or two
		m.proChances = (1 + (1 if randf() < .6 else 0)) if game == "snooker" else (1 if randf() < .65 else 0)
		if game == "snooker":
			# how those chances come, drawn per frame (owner 2026-12-23: "a near miss, snookering himself against next
			# ball ... interchangeable in different matches"): a narrow miss, or a pot that leaves itself snookered
			m.proFlaw = "hook" if randf() < .5 else "miss"
	return m

static func _live(objects: Array) -> Array:
	return objects.filter(func(b): return b.get("active", true) != false)

func legal_targets(match: Dictionary, objects: Array, player = null) -> Array:
	if player == null:
		player = match.turn
	if match.game == "snooker":
		return snooker_targets(match, objects)
	if match.game == "nine":
		var ids := _live(objects).map(func(b): return b.id)
		return [ids.min()] if ids.size() else []
	var live := _live(objects)
	var group = match.groups.get(player) if match.get("groups") else null
	if match.breaking:
		return live.map(func(b): return b.id)
	if group == null:
		return live.filter(func(b): return b.id != 8).map(func(b): return b.id)
	var own := live.filter(func(b): return group_of(b.id) == group)
	return own.map(func(b): return b.id) if own.size() else [8]

static func _first_cue_contact(events: Array):
	for e in events:
		if e.type == "contact" and e.balls.has(0):
			return e
	return null

static func _other_ball(e) -> int:
	if e == null:
		return -1
	for id in e.balls:
		if id != 0:
			return id
	return -1

static func _rail_after(events: Array, first) -> bool:
	for e in events:
		if e.type == "rail" and e.t >= first.t:
			return true
	return false

static func _name(m: Dictionary, fallback: String) -> String:
	var n = m.get("opponentName")
	if n:
		preload("res://core/i18n.gd").keep_name(str(n))   # shown as written inside translated messages
	return n if n else fallback

func resolve_shot(match: Dictionary, objects: Array, result: Dictionary) -> Dictionary:
	if match.game == "snooker":
		var out := resolve_snooker(match, objects, result)
		var me: String = match.turn
		var scored: bool = out.scores.get(me, 0) > match.scores.get(me, 0)
		out.dryRun = 0 if scored else match.get("dryRun", 0) + 1
		return out
	if match.game == "nine":
		return _resolve_nine(match, objects, result)
	var m := match.duplicate(true)
	var player: String = m.turn
	var opponent := other(player)
	var legal := legal_targets(m, objects)
	var events: Array = result.events
	var first = _first_cue_contact(events)
	var hit := _other_ball(first)
	var pots := events.filter(func(e): return e.type == "pot")
	var eight := pots.any(func(e): return e.ball == 8)
	var foul = null
	if events.any(func(e): return e.type == "scratch"):
		foul = "Scratch"   # the word players use in every game (user 2026-12-16); the wire code is unchanged
	elif first == null:
		foul = "No object ball hit"
	elif not legal.has(hit):
		foul = "Wrong ball hit first"
	if foul == null and pots.is_empty() and not _rail_after(events, first):
		foul = "No ball reached a cushion after first contact"
	if foul == null and m.breaking and pots.is_empty():
		var rails := {}
		for e in events:
			if e.type == "rail" and e.ball != 0 and e.t >= first.t:
				rails[e.ball] = true
		if rails.size() < 4:
			foul = "Illegal break: four object balls must reach cushions"
	# WPA 4.3(d): a break that misses the rack or drives no ball to a cushion is an illegal break.
	if m.breaking and not result.get("timeout", false) and (foul == "No object ball hit" or foul == "No ball reached a cushion after first contact"):
		foul = "Illegal break: four object balls must reach cushions"
	if foul == null and m.placement == "head" and result.get("startCue") and result.startCue.x > Phys.W / 4:
		foul = "Cue ball beyond the break line"
	if eight and not m.breaking:
		m.foul = foul
		m.winner = player if foul == null and legal.has(8) else opponent
		m.message = "You win!" if m.winner == "human" else _name(m, "Computer") + " wins."
		m.ballInHand = false
		return m
	m.respotEight = eight and m.breaking
	var break_shot: bool = m.breaking
	var illegal_break: bool = break_shot and foul != null and String(foul).begins_with("Illegal break")
	if foul == null and m.groups == null and not m.breaking:
		for e in pots:
			var g = group_of(e.ball)
			if g != null:
				m.groups = {player: g, opponent: "stripes" if g == "solids" else "solids"}
				break
	# WPA 4.3: a ball pocketed on a legal break keeps the breaker at the table.
	var scored := pots.any(func(e): return e.ball != 8 and (m.groups == null or group_of(e.ball) == m.groups[player])) or (break_shot and foul == null and pots.size() > 0)
	m.turn = player if foul == null and scored else opponent
	m.foul = foul
	m.breaking = false
	m.ballInHand = foul != null and not illegal_break
	m.placement = "head" if break_shot and foul != null and not illegal_break else null
	var who: String = "Your turn" if m.turn == "human" else _name(m, "Opponent") + "'s turn"
	if illegal_break:
		m.message = "%s. %s · table as it lies." % [foul, who]
	elif foul != null:
		m.message = "%s. %s — ball in hand%s." % [foul, who, " behind the line" if m.placement == "head" else ""]
	else:
		m.message = who + (" · " + group_label(m.game, m.groups[m.turn]) if m.groups != null else " · open table")
	return m

func _resolve_nine(match: Dictionary, objects: Array, result: Dictionary) -> Dictionary:
	var m := match.duplicate(true)
	var player: String = m.turn
	var opponent := other(player)
	var legal := legal_targets(m, objects)
	var events: Array = result.events
	var first = _first_cue_contact(events)
	var hit := _other_ball(first)
	var pots := events.filter(func(e): return e.type == "pot")
	var nine := pots.any(func(e): return e.ball == 9)
	var push: bool = m.get("pushOut", false) and m.get("pushOutAvailable", false)
	var foul = null
	if events.any(func(e): return e.type == "scratch"):
		foul = "Scratch"   # the word players use in every game (user 2026-12-16); the wire code is unchanged
	elif not push and first == null:
		foul = "No object ball hit"
	elif not push and not legal.has(hit):
		foul = "Lowest ball must be hit first"
	if foul == null and not push and pots.is_empty() and not _rail_after(events, first):
		foul = "No rail after contact"
	if foul == null and m.breaking and pots.is_empty():
		var rails := {}
		for e in events:
			if e.type == "rail" and e.ball != 0 and (first == null or e.t >= first.t):
				rails[e.ball] = true
		if rails.size() < 4:
			foul = "Break must reach four rails or pot"
	if foul == null and m.placement == "head" and result.get("startCue") and result.startCue.x > Phys.W / 4:
		foul = "Cue ball beyond the break line"
	m.placement = null
	m.respot = [9] if nine and (foul != null or push) else []
	if not m.get("fouls"):
		m.fouls = {"human": 0, "cpu": 0}
	m.fouls[player] = m.fouls[player] + 1 if foul != null else 0
	m.winner = opponent if m.fouls[player] >= 3 else (player if nine and foul == null and not push else null)
	m.pushChoice = push and foul == null
	m.pushPlayer = player if push else null
	m.pushOutAvailable = m.breaking and foul == null
	m.pushOut = false
	m.breaking = false
	m.turn = player if foul == null and not push and pots.size() else opponent
	m.ballInHand = foul != null
	m.foul = foul
	var who: String = "Your turn" if m.turn == "human" else _name(m, "Opponent") + "'s turn"
	if m.winner != null:
		m.message = "You win!" if m.winner == "human" else _name(m, "Opponent") + " wins."
	else:
		m.message = (str(foul) + ". " if foul != null else "") + who + (" · ball in hand" if foul != null else "")
		if m.fouls[player] == 2:
			m.message += " · you're on 2 fouls" if player == "human" else " · they're on 2 fouls"
	return m

# ---------------- snooker ----------------

func snooker_targets(m: Dictionary, objects: Array) -> Array:
	var live := _live(objects)
	if m.get("freeBall"):
		return [m.freeBall]
	if m.phase == "red":
		return live.filter(func(b): return b.id <= 15).map(func(b): return b.id)
	if m.phase == "colour":
		return [m.nomination] if m.get("nomination") else live.filter(func(b): return b.id >= 16).map(func(b): return b.id)
	return [m.get("clearance", 16) if m.get("clearance") else 16]

func _clear_segment(a: Dictionary, b: Dictionary, balls: Array, excluded: Array) -> bool:
	var dx: float = b.x - a.x
	var dy: float = b.y - a.y
	var l := dx * dx + dy * dy
	for o in balls:
		if o.get("active", true) == false or excluded.has(o.id):
			continue
		var t: float = clamp(((o.x - a.x) * dx + (o.y - a.y) * dy) / l, 0.0, 1.0)
		if Vector2(o.x - a.x - t * dx, o.y - a.y - t * dy).length() <= 2 * Phys.R - 0.001:
			return false
	return true

## The referee's snooker (free ball, "snookered behind the free ball"): only balls NOT on obstruct.
func snookered(cue: Dictionary, objects: Array, ids: Array) -> bool:
	return _hidden(cue, objects, ids, ids)

## COACH's and the computer's hook test, unchanged by the referee fix (fix brief 24 Dec §4 "do not globally change
## collision checks"): any other ball, one on included, in the way of a ball's edge hides that ball. Their safety
## and position scores were tuned on it (coach_safety: switching it changed the snooker safeties played).
func blocked(cue: Dictionary, objects: Array, ids: Array) -> bool:
	return _hidden(cue, objects, ids, [])

func _hidden(cue: Dictionary, objects: Array, ids: Array, not_obstructing: Array) -> bool:
	var R := Phys.R
	for b in objects:
		if b.get("active", true) == false or not ids.has(b.id):
			continue
		var dx: float = b.x - cue.x
		var dy: float = b.y - cue.y
		var d := sqrt(dx * dx + dy * dy)
		if d <= 2 * R:
			return false
		var a := atan2(dy, dx)
		var offset := asin(2 * R / d)
		var length := sqrt(d * d - 4 * R * R)
		var both := true
		for sgn in [-1, 1]:
			# only a ball NOT on obstructs (WPBSA Rules, Section 2, Rule 17 "snookered"): another ball on in the way of
			# this one's edge is no snooker, the striker may hit that one (fix brief 24 Dec §4)
			if not _clear_segment(cue, {"x": cue.x + length * cos(a + sgn * offset), "y": cue.y + length * sin(a + sgn * offset)}, objects, [b.id] + not_obstructing):
				both = false
				break
		if both:
			return false
	return true

static func _whose(m: Dictionary) -> String:
	return "Your turn" if m.turn == "human" else _name(m, "Opponent") + "'s turn"

## Snooker touching ball: a ball on touching the white, played away from (not into), counts as the ball hit
## (Rules of Snooker, touching ball). Pool (WPA) has no such rule: playing away from a frozen ball is no hit.
## The ball, or null.
static func touching_on(legal: Array, objects: Array, cue: Dictionary, angle_deg: float, side_on := 1e-6):
	var R := Phys.R
	var ang := deg_to_rad(angle_deg)
	for b in objects:
		if b.get("active", true) != false and legal.has(b.id) and abs(Vector2(b.x - cue.x, b.y - cue.y).length() - 2 * R) < 0.025 and ((b.x - cue.x) * cos(ang) + (b.y - cue.y) * sin(ang)) <= side_on:
			return b
	return null

## Snooker push stroke: the white shot into a ball it touches (any ball), so the tip is still on the white when
## it meets that ball. A foul in the Rules of Snooker. Exactly side-on is a play-away, not a push. The ball, or null.
static func push_into(objects: Array, cue: Dictionary, angle_deg: float):
	var R := Phys.R
	var ang := deg_to_rad(angle_deg)
	for b in objects:
		if b.get("active", true) != false and abs(Vector2(b.x - cue.x, b.y - cue.y).length() - 2 * R) < 0.025 and ((b.x - cue.x) * cos(ang) + (b.y - cue.y) * sin(ang)) > 1e-6:
			return b
	return null

func resolve_snooker(match: Dictionary, objects: Array, result: Dictionary) -> Dictionary:
	var R := Phys.R
	var m := match.duplicate(true)
	var player: String = m.turn
	var opponent := "cpu" if player == "human" else "human"
	var legal := snooker_targets(m, objects)
	var events: Array = result.events
	var sc = result.get("startCue")
	# push stroke (a foul): not in online matches until both phones have said they call it (game.gd "rules:push"),
	# so a phone without the rule and one with it always agree. Then the ball pushed is the ball hit, not a
	# touching ball played away from (white touching a red and the black, shot into the black: wrong ball, 7).
	var push = push_into(objects, sc, float(result.angle)) if sc and result.has("angle") and not m.get("noPush", false) else null
	# exactly side-on counts as played away only with the push rule (an older phone draws the line at 0)
	var touching = touching_on(legal, objects, sc, result.get("angle", 0.0) if result.get("angle") else 0.0, 0.0 if m.get("noPush", false) else 1e-6) if sc and push == null else null
	var first = {"type": "contact", "balls": [0, touching.id], "t": 0.0} if touching != null else _first_cue_contact(events)
	var hit := _other_ball(first)
	var pots := events.filter(func(e): return e.type == "pot")
	var scratch := events.any(func(e): return e.type == "scratch")
	var simultaneous: Array
	if touching != null:
		simultaneous = [touching.id]
	else:
		var ft: float = first.t if first != null else -1.0
		simultaneous = events.filter(func(e): return e.type == "contact" and e.balls.has(0) and abs(e.t - ft) < 1e-7).map(func(e): return _other_ball(e))
	var fb = m.get("freeBall")
	var clr: int = m.get("clearance", 16) if m.get("clearance") else 16
	var simultaneous_free: bool = fb != null and simultaneous.has(fb) and simultaneous.all(func(id): return id == fb or (id <= 15 if m.phase == "red" else id == clr))
	var on: int
	if m.phase == "red":
		on = 1
	elif m.phase == "colour":
		var nom = m.get("nomination")
		on = snooker_value(nom if nom else (hit if hit != -1 else 16))
	else:
		on = snooker_value(clr)
	var foul = null
	if scratch:
		foul = "Scratch"   # the word players use in every game (user 2026-12-16); the wire code is unchanged
	elif first == null:
		foul = "No ball on hit"
	elif not legal.has(hit) and not simultaneous_free:
		foul = "Wrong ball first"
	if foul == null and push != null:
		foul = "Push stroke"
	if foul == null and simultaneous.size() > 1 and not simultaneous_free and not (m.phase == "red" and simultaneous.all(func(id): return id <= 15)):
		foul = "Two balls first"
	if foul == null and m.phase != "red" and pots.filter(func(e): return fb == null or e.ball != fb).size() > 1:
		foul = "Multiple colours potted"
	var allowed: Array
	if fb != null:
		allowed = [fb] + (objects.filter(func(b): return b.id <= 15).map(func(b): return b.id) if m.phase == "red" else [clr])
	elif m.phase == "colour":
		allowed = [m.get("nomination") if m.get("nomination") else hit]
	else:
		allowed = legal
	if foul == null and pots.any(func(e): return not allowed.has(e.ball)):
		foul = "Ball not on potted"
	if m.ballInHand and sc and not in_d(sc):
		foul = "Cue ball outside the D"
	var finish = result.end.slice(1) if result.get("end") else null
	if foul == null and fb != null and finish != null and pots.is_empty():
		var live_f: Array = finish.filter(func(b): return b.get("active", true) != false)
		var black_two: bool = live_f.size() == 2 and live_f.all(func(b): return b.id >= 16) and live_f.any(func(b): return b.id == 21)
		if not black_two:
			var on_ids: Array = finish.filter(func(b): return b.id <= 15 and b.get("active", true) != false).map(func(b): return b.id) if m.phase == "red" else [clr]
			if snookered(result.end[0], finish, on_ids) and not snookered(result.end[0], finish.filter(func(b): return b.id != fb), on_ids):
				foul = "Snookered behind nominated free ball"
	m.respot = []
	m.foul = foul
	m.miss = false
	m.foulChoice = false
	m.breaking = false
	m.freeBallAvailable = false
	var end: Array = []
	if result.get("end"):
		for b in result.end.slice(1):
			end.append(b.duplicate())
	else:
		for b in objects:
			var c: Dictionary = b.duplicate()
			c.active = b.get("active", true) != false and not pots.any(func(e): return e.ball == b.id)
			end.append(c)
	var reds := end.filter(func(b): return b.get("active", true) != false and b.id <= 15).size()
	if foul != null:
		var penalty := maxi(4, on)
		if m.phase == "colour" and not m.get("nomination") and first == null:
			penalty = maxi(penalty, 7)
		for id in simultaneous:
			penalty = maxi(penalty, on if id == fb else snooker_value(id))
		for e in pots:
			penalty = maxi(penalty, on if e.ball == fb else snooker_value(e.ball))
		m.scores[opponent] += penalty
		m.breakScore = 0
		m.turn = opponent
		m.ballInHand = scratch
		m.foulChoice = true
		m.offender = player
		var remaining: int
		var live_after := _live(end)
		if match.phase == "clearance":
			remaining = 0
			for b in live_after:
				if b.id >= 16:
					remaining += snooker_value(b.id)
		else:
			remaining = live_after.filter(func(b): return b.id <= 15).size() * 8 + 27 + (7 if match.phase == "colour" else 0)
		var needs_penalties: bool = abs(match.scores.human - match.scores.cpu) > remaining or abs(m.scores.human - m.scores.cpu) > remaining
		var full_visible := false
		if sc:
			for b in _live(objects):
				if legal.has(b.id) and _clear_segment(sc, b, objects, [b.id]):
					full_visible = true
					break
		m.miss = (first == null or not legal.has(hit)) and (not needs_penalties or bool(match.get("missSequence", 0)))
		m.fullBallMiss = m.miss and full_visible
		m.missSequence = match.get("missSequence", 0) + 1 if m.fullBallMiss else 0
		if m.fullBallMiss and match.get("missWarning") and m.missSequence >= 3:
			m.winner = opponent
			m.foulChoice = false
		m.respot = pots.filter(func(e): return e.ball >= 16).map(func(e): return e.ball)
		m.phase = "red" if reds else "clearance"
		if not m.get("clearance"):
			m.clearance = 16
		m.message = "%s. %d points to %s · %s" % [foul, penalty, "you" if opponent == "human" else _name(m, "opponent"), _whose(m)]
	else:
		var points := 0
		if fb != null:
			var free := pots.any(func(e): return e.ball == fb)
			var normal := pots.filter(func(e): return e.ball != fb)
			if m.phase == "red":
				points = normal.size() + (1 if free else 0)
			else:
				points = on if free or normal.size() else 0
			if free:
				m.respot.append(fb)
		else:
			for e in pots:
				points += snooker_value(e.ball)
		m.scores[player] += points
		m.breakScore = m.get("breakScore", 0) + points if points else 0
		m.turn = player if points else opponent
		m.ballInHand = false
		if m.phase == "red":
			if points:
				m.phase = "colour"
			elif not reds:
				m.phase = "clearance"
				m.clearance = 16
		elif m.phase == "colour":
			for e in pots:
				if e.ball >= 16 and not m.respot.has(e.ball):
					m.respot.append(e.ball)
			m.phase = "red" if reds else "clearance"
			if not reds:
				m.clearance = 16
		elif points and pots.any(func(e): return e.ball == clr):
			m.clearance = clr + 1
		m.message = "%d scored · break %d · %s" % [points, m.breakScore, _whose(m)] if points else _whose(m)
	var last_black: bool = match.phase == "clearance" and match.get("clearance") == 21
	if last_black and (foul != null or pots.any(func(e): return e.ball == 21)):
		if m.scores.human == m.scores.cpu:
			m.clearance = 21
			m.phase = "clearance"
			m.respot = [21]
			m.ballInHand = true
			m.reSpottedBlack = true
			m.turn = m.get("tieBreaker") if m.get("tieBreaker") else ("human" if randf() < 0.5 else "cpu")
			m.foulChoice = false
			m.message = "Scores tied · re-spotted black · " + _whose(m)
		else:
			m.winner = "human" if m.scores.human > m.scores.cpu else "cpu"
			m.foulChoice = false
	if m.get("winner") != null:
		m.message = "You win the frame!" if m.winner == "human" else _name(m, "Opponent") + " wins the frame."
	m.freeBall = null
	m.nomination = null
	if foul != null and m.get("winner") == null and result.get("end"):
		var cue: Dictionary = result.end[0].duplicate()
		respot_colours(end, m.respot, cue)
		var targets := snooker_targets(m, end)
		if not scratch:
			m.freeBallAvailable = snookered(cue, end, targets)
		else:
			var can_see := false
			var x := 45.0
			while x <= 73.7:
				var y := Phys.H / 2 - 28
				while y < Phys.H / 2 + 28:
					var p := {"x": x, "y": y}
					if in_d(p) and end.all(func(b): return b.get("active", true) == false or Vector2(b.x - x, b.y - y).length() >= 2 * R) and not snookered(p, end, targets):
						can_see = true
					y += 3
				x += 3
			m.freeBallAvailable = not can_see
	return m

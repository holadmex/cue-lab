extends RefCounted
class_name Progress
## Streaks, trophies and the Carbon reward: a port of the app's progression.mjs (fresh, load, activeDay,
## currentDaily, record, carbon reward, weekActivity, dailyMatches) and the Tournament (newTournament, finishRound,
## completeBracket, bracketStages, finalAdDue). Godot's top level is "pro" where the app says "hard".
## The record is a plain Dictionary kept by App (user://progress.json), on the device only.

const MAX_CARBON_STACK_S := 48 * 3600
const GAMES := ["eight", "uk", "nine", "snooker"]
const LEVELS := ["easy", "medium", "pro"]
const ROUNDS := ["Quarter-final", "Semi-final", "Final"]
## The computer opponents, each with the face-off character that matches them and a portrait (app OPPONENTS).
const OPPONENTS := [
	{"name": "Alex", "character": "alex", "avatar": "p4"}, {"name": "Marcus", "character": "marcus", "avatar": "p6"},
	{"name": "Victor", "character": "victor", "avatar": "p9"}, {"name": "Arthur", "character": "victor", "avatar": "p9"},
	{"name": "David", "character": "david", "avatar": "p2"}, {"name": "Daniel", "character": "david", "avatar": "p2"},
	{"name": "Sam", "character": "alex", "avatar": "p7"}, {"name": "Amara", "character": "amara", "avatar": "p8"},
	{"name": "Sofia", "character": "sofia", "avatar": "p1"}, {"name": "Claire", "character": "sofia", "avatar": "p3"},
	{"name": "George", "character": "victor", "avatar": "p2"}, {"name": "Chloe", "character": "amara", "avatar": "p1"},
	{"name": "Leo", "character": "leo", "avatar": "p5"}]

static func opponent_meta(name: String):
	var key := name.strip_edges().to_lower()
	for o in OPPONENTS:
		if o.name.to_lower() == key:
			return o
	return null

static func fresh() -> Dictionary:
	return {"matchDay": 0, "dayMatches": 0, "carbonUntil": 0, "rewardDay": 0, "daily": 0, "bestDaily": 0, "lastDay": 0,
		"days": [], "eligibleWins": 0, "winStreak": 0, "bestWins": 0, "titles": {}, "seen": []}

## app dayNumber: the player's local calendar date as a day count.
static func day_number() -> int:
	var d := Time.get_datetime_dict_from_system()
	return int(floor(Time.get_unix_time_from_datetime_dict({"year": d.year, "month": d.month, "day": d.day}) / 86400.0))

static func _nat(v, mx: float = 1e15) -> int:
	return int(minf(mx, floor(float(v)))) if (v is int or v is float) and is_finite(float(v)) and float(v) >= 0 else 0

## app load: every field checked, anything odd falls back to a fresh record.
static func clean(p) -> Dictionary:
	if not (p is Dictionary) or not (p.get("seen") is Array) or not (p.get("titles") is Dictionary):
		return fresh()
	var out := fresh()
	out.matchDay = _nat(p.get("matchDay"), 1e7)
	out.dayMatches = _nat(p.get("dayMatches"), 1000)
	out.carbonUntil = _nat(p.get("carbonUntil"), 1e15)
	out.rewardDay = _nat(p.get("rewardDay"), 1e7)
	out.daily = _nat(p.get("daily"), 10000)
	out.bestDaily = _nat(p.get("bestDaily"), 10000)
	out.lastDay = _nat(p.get("lastDay"), 1e7)
	out.winStreak = _nat(p.get("winStreak"), 100000)
	out.eligibleWins = _nat(p.get("eligibleWins"), 100000)
	out.bestWins = _nat(p.get("bestWins"), 100000)
	var days := []
	if p.get("days") is Array:
		for d in p.days:
			if (d is int or d is float) and float(d) == floor(float(d)) and d >= 0 and d < 1e7 and not days.has(int(d)):
				days.append(int(d))
	out.days = days.slice(-366)
	out.seen = p.seen.filter(func(s): return s is String and s.length() <= 120).slice(-200)
	var re := RegEx.create_from_string("^(eight|uk|nine|snooker):(easy|medium|hard|pro)$")
	for k in p.titles:
		if k is String and re.search(k) != null and _nat(p.titles[k], 100000) > 0:
			out.titles[k] = _nat(p.titles[k], 100000)
	for k in ["carbonPending"]:
		if _nat(p.get(k), 2) > 0:
			out[k] = _nat(p.get(k), 2)
	for k in ["streakRewards", "notifiedStreakRewards"]:
		if _nat(p.get(k), 100000) > 0:
			out[k] = _nat(p.get(k), 100000)
	# first-play walkthroughs (scenes/game/tour.gd): "done", "offered" or the step to resume at
	if p.get("tours") is Dictionary:
		var tours := {}
		for k in ["eight", "snooker", "coach"]:
			var v = p.tours.get(k)
			if v is String and v in ["done", "offered"]:
				tours[k] = v
			elif (v is int or v is float) and float(v) >= 0 and float(v) < 30 and float(v) == floor(float(v)):
				tours[k] = int(v)
		if not tours.is_empty():
			out.tours = tours
	# an unfinished tournament survives closing the app (app load: ready or playing only)
	var t = clean_tournament(p.get("tournament"))
	if t != null and t.status in ["ready", "playing"]:
		out.tournament = t
	return out

static func _names(list, mx := 8) -> Array:
	if not (list is Array):
		return []
	return list.filter(func(s): return s is String and s.strip_edges() != "").map(func(s): return s.strip_edges().substr(0, 24)).slice(0, mx)

static func clean_tournament(t):
	if not (t is Dictionary):
		return null
	if not (t.get("id") is String) or t.id == "" or t.id.length() > 80 or not (t.get("game") in GAMES) or not (t.get("level") in LEVELS):
		return null
	var players := _names(t.get("players"))
	var entrants := _names(t.get("entrants"))
	if players.size() < 2 or entrants.size() != 8:
		return null
	var st = t.get("status")
	var status: String = ("ready" if st == "playing" else st) if st in ["ready", "playing", "won", "lost"] else "ready"
	var history := []
	if t.get("history") is Array:
		for h in t.history.slice(0, 3):
			if not (h is Dictionary):
				continue
			var e := {"round": str(h.get("round", "")).substr(0, 24), "players": _names(h.get("players")), "winners": _names(h.get("winners"), 4),
				"results": (h.get("results") if h.get("results") is Array else []).filter(func(s): return s is String).map(func(s): return s.substr(0, 80)).slice(0, 4)}
			if h.get("simulated", false):
				e.simulated = true
			history.append(e)
	var out := {"id": t.id, "game": t.game, "level": t.level, "round": _nat(t.get("round"), 2), "players": players, "entrants": entrants,
		"history": history, "status": status, "finalAdHandled": t.get("finalAdHandled", false) == true}
	if t.get("champion") is String and t.champion.strip_edges() != "":
		out.champion = t.champion.strip_edges().substr(0, 24)
	if t.get("portraits") is Dictionary:
		out.portraits = t.portraits
	# the player's face-off character, kept over a relaunch: the coin rounds steer by it (review R25-F1)
	if t.get("character") is String and t.character in preload("res://core/faceoff.gd").CHARS:
		out.character = t.character
	return out

## A finished tournament (won / lost) is not kept once the app closes (app save).
static func for_saving(p: Dictionary) -> Dictionary:
	var out := p.duplicate(true)
	var t = p.get("tournament")
	out.tournament = clean_tournament(t) if t is Dictionary and not (t.get("status") in ["won", "lost"]) else null
	return out

## app newTournament: you and 7 computer players (never one with your character), shuffled.
## Face-offs (user 2026-12-17, until the rest are recorded): the places you meet (your first opponent, one of the
## next pair, one of the far half) go to opponents whose face-off with your character is recorded, and the coin
## rounds let a recorded one through (finish_round), so every opponent you play has a face-off.
static func new_tournament(game: String, level: String, name := "You", exclude_char = null) -> Dictionary:
	var fo := preload("res://core/faceoff.gd")
	var ex := name.strip_edges().to_lower()
	var names := OPPONENTS.filter(func(o): return o.name.to_lower() != ex and (exclude_char == null or o.character != exclude_char)).map(func(o): return o.name)
	names.shuffle()
	var field: Array = names.slice(0, 7)
	if exclude_char != null:
		field = _seed_field(names, str(exclude_char), game)
	var players := [name] + field
	return {"id": "%x-%x" % [int(Time.get_unix_time_from_system() * 1000), randi()], "game": game, "level": level, "round": 0,
		"players": players.duplicate(), "entrants": players.duplicate(), "history": [], "status": "ready", "finalAdHandled": false,
		"character": exclude_char if exclude_char != null else ""}

## The round's opponent has a recorded face-off with the player's character c (user 2026-12-17, until the rest are
## recorded). If not, a recorded player from another pair of this round takes that place (their pairs are not played
## yet). The tournament keeps c as its character: a save from before this, a tournament made before the first pick, or
## a character changed in Profile all steer by the character played now (review R25-S1, S2, S3). true: players moved.
static func seat_recorded(t: Dictionary, c: String) -> bool:
	var fo := preload("res://core/faceoff.gd")
	if not (c in fo.CHARS) or not (t.get("players") is Array) or t.players.size() < 2:
		return false
	t.character = c
	var outfit: String = fo.outfit_of(str(t.get("game", "eight")))
	var rec := func(n) -> bool: return fo.has_clip(c, fo.opponent_char(str(n), null), outfit)
	if int(t.get("round", 0)) == 0 and (t.get("history", []) as Array).is_empty() and t.players.size() == 8:
		# nothing played yet and the places you meet (1, one of 2-3, one of 4-7) lack recorded face-offs: seed the
		# same seven again for this character, as new_tournament does (a bracket already right is left as it is)
		var ok_seed: bool = not t.players.slice(1).any(func(n): return fo.opponent_char(str(n), null) == c) and rec.call(t.players[1]) and (rec.call(t.players[2]) or rec.call(t.players[3])) and t.players.slice(4).any(func(n): return rec.call(n))
		if not ok_seed:
			# a fresh field as new_tournament draws it (never my character), since nothing has been played
			var me := str(t.players[0]).strip_edges().to_lower()
			var names := OPPONENTS.filter(func(o): return o.name.to_lower() != me and o.character != c).map(func(o): return o.name)
			names.shuffle()
			var field := _seed_field(names, c, str(t.get("game", "eight")))
			if field.size() == 7:
				t.players = [t.players[0]] + field
				t.entrants = t.players.duplicate()
				return true
	if rec.call(t.players[1]):
		return false
	for i in range(2, t.players.size()):
		if rec.call(t.players[i]):
			var x = t.players[1]
			t.players[1] = t.players[i]
			t.players[i] = x
			return true
	return false

## Seven opponents from names (shuffled), the places you meet (1, 2 and 4) given to ones with a recorded face-off
## with c; fewer than three recorded: the first seven as they come.
static func _seed_field(names: Array, c: String, game: String) -> Array:
	var fo := preload("res://core/faceoff.gd")
	var rec: Array = names.filter(func(n): return fo.has_clip(c, fo.opponent_char(str(n), null), fo.outfit_of(game)))
	if rec.size() < 3 or names.size() < 7:
		return names.slice(0, 7)
	var rest: Array = names.filter(func(n): return not (n in rec.slice(0, 3)))
	return [rec[0], rec[1], rest[0], rec[2]] + rest.slice(1, 4)

## app finishRound: your match decides your pair; the other pairs are decided by a coin.
static func finish_round(p: Dictionary, won: bool, qualifies := true) -> bool:
	var t = p.get("tournament")
	if not (t is Dictionary) or t.status != "playing":
		return false
	if not record(p, "%s:%d" % [t.id, int(t.round)], won, qualifies, t.level != "easy"):
		return false
	var winners := [t.players[0 if won else 1]]
	var results := ["%s beat %s" % [t.players[0 if won else 1], t.players[1 if won else 0]]]
	var i := 2
	var fo := preload("res://core/faceoff.gd")
	var mine := str(t.get("character", ""))
	while i < t.players.size():
		var j := i if randf() < .5 else i + 1
		if mine != "" and i + 1 < t.players.size():
			# a pair you may meet next: the one with a recorded face-off goes through (see new_tournament)
			var ri: bool = fo.has_clip(mine, fo.opponent_char(str(t.players[i]), null), fo.outfit_of(t.game))
			var rj: bool = fo.has_clip(mine, fo.opponent_char(str(t.players[i + 1]), null), fo.outfit_of(t.game))
			if ri != rj:
				j = i if ri else i + 1
		winners.append(t.players[j])
		results.append("%s beat %s" % [t.players[j], t.players[i + 1 if j == i else i]])
		i += 2
	t.history.append({"round": ROUNDS[t.round], "players": t.players.duplicate(), "winners": winners.duplicate(), "results": results})
	if not won:
		t.status = "lost"
		complete_bracket(t)
	elif int(t.round) == 2:
		t.status = "won"
		var key: String = t.game + ":" + t.level
		p.titles[key] = int(p.titles.get(key, 0)) + 1
		if t.level != "easy":
			_add_carbon_reward(p)
			p.professionalRewardId = t.id
	else:
		t.players = winners
		t.round = int(t.round) + 1
		t.status = "ready"
		if mine != "":
			seat_recorded(t, mine)   # the next opponent shown on the bracket already has a recorded face-off
	return true

static func final_ad_due(t, ads_removed: bool) -> bool:
	return t is Dictionary and int(t.get("round", 0)) == 2 and not t.get("finalAdHandled", false) and not ads_removed

## The 8 entrants, the 4 semi-finalists, the 2 finalists (app bracketStages).
static func bracket_stages(t: Dictionary) -> Array:
	var w := func(i: int) -> Array: return t.history[i].winners if t.history.size() > i else []
	return [t.get("entrants", t.players), w.call(0), w.call(1)]

## Out of the tournament: the rest of the bracket is played out by coin, keeping every pairing (app completeBracket).
static func complete_bracket(t: Dictionary) -> void:
	if t.get("status") != "lost":
		return
	while t.history.size() < 3:
		var players: Array = t.history[-1].winners
		var winners := []
		var results := []
		var i := 0
		while i < players.size():
			var j := i if randf() < .5 else i + 1
			winners.append(players[j])
			results.append("%s beat %s" % [players[j], players[i + 1 if j == i else i]])
			i += 2
		t.history.append({"round": ROUNDS[t.history.size()], "players": players.duplicate(), "winners": winners, "results": results, "simulated": true})
	t.champion = t.history[2].winners[0]

static func active_day(p: Dictionary, day: int) -> bool:
	if day <= p.lastDay:
		return false
	p.daily = p.daily + 1 if day == p.lastDay + 1 else 1
	p.lastDay = day
	if not p.days.has(day):
		p.days.append(day)
	p.days = p.days.slice(-366)
	p.bestDaily = maxi(p.bestDaily, p.daily)
	return true

static func current_daily(p: Dictionary, day := -1) -> int:
	if day < 0:
		day = day_number()
	return 0 if day - p.lastDay > 1 else int(p.daily)

static func carbon_pending(p: Dictionary) -> int:
	return int(p.get("carbonPending", 0))

## A won Carbon reward waits (at most 2 of them) until the player unlocks it with a rewarded ad (user, 6 Dec 2026).
static func _add_carbon_reward(p: Dictionary) -> void:
	p.carbonPending = mini(2, int(p.get("carbonPending", 0)) + 1)

## How many waiting rewards fit now: whole 24 h ones only, never more than 48 h of Carbon ahead (fix brief 24 Dec
## §9.3: with 36 h left, a claimed 24 h gave 12 and the rest was lost). A reward that does not fit stays waiting.
static func carbon_claimable(p: Dictionary, now := -1) -> int:
	if now < 0:
		now = int(Time.get_unix_time_from_system())
	var room := now + MAX_CARBON_STACK_S - maxi(now, int(p.get("carbonUntil", 0)))
	return clampi(room / 86400, 0, int(p.get("carbonPending", 0)))

## When the next waiting reward will fit (unix seconds), or 0 when one fits now or none waits.
static func carbon_claim_at(p: Dictionary, now := -1) -> int:
	if now < 0:
		now = int(Time.get_unix_time_from_system())
	if int(p.get("carbonPending", 0)) == 0 or carbon_claimable(p, now) > 0:
		return 0
	return int(p.get("carbonUntil", 0)) + 86400 - MAX_CARBON_STACK_S

## 24 h of Carbon per waiting reward that fits (carbon_claimable), never more than 48 h ahead. False when none fits.
static func unlock_carbon(p: Dictionary, now := -1) -> bool:
	if now < 0:
		now = int(Time.get_unix_time_from_system())
	var k := carbon_claimable(p, now)
	if k == 0:
		return false
	p.carbonUntil = maxi(now, int(p.get("carbonUntil", 0))) + k * 86400
	p.carbonPending = int(p.get("carbonPending", 0)) - k
	return true

static func carbon_active(p: Dictionary) -> bool:
	return int(p.get("carbonUntil", 0)) > int(Time.get_unix_time_from_system())

## app record: one finished match (id: once only). 1 match a day keeps the daily streak; every 5 wins in a row
## (Intermediate, Professional or Online: never Easy farming) earns a Carbon reward.
static func record(p: Dictionary, id: String, won: bool, qualifies := true, reward_eligible := true, day := -1) -> bool:
	if day < 0:
		day = day_number()
	if p.seen.has(id):
		return false
	p.seen.append(id)
	p.seen = p.seen.slice(-200)
	if qualifies:
		if day > p.matchDay:
			p.matchDay = day
			p.dayMatches = 0
		if day == p.matchDay:
			p.dayMatches += 1
			if p.dayMatches >= 1 and day > p.rewardDay:
				active_day(p, day)
				p.rewardDay = day
	p.winStreak = p.winStreak + 1 if won else 0
	p.bestWins = maxi(p.bestWins, p.winStreak)
	p.eligibleWins = int(p.get("eligibleWins", 0)) + 1 if won and qualifies and reward_eligible else 0
	if p.eligibleWins > 0 and p.eligibleWins % 5 == 0:
		_add_carbon_reward(p)
		p.streakRewards = int(p.get("streakRewards", 0)) + 1
	return true

## Mon..Sun of this week: done (a streak day), today, future.
static func week_activity(p: Dictionary, today := -1) -> Array:
	if today < 0:
		today = day_number()
	var weekday: int = Time.get_datetime_dict_from_unix_time(today * 86400).weekday   # 0 = Sunday
	var monday := today - ((weekday + 6) % 7)
	var known := {}
	for d in p.get("days", []):
		known[int(d)] = true
	var span := mini(366, maxi(0, int(p.get("daily", 0))))
	for i in span:
		known[int(p.lastDay) - i] = true
	var out := []
	for i in 7:
		out.append({"day": monday + i, "done": known.has(monday + i), "today": monday + i == today, "future": monday + i > today})
	return out

static func daily_matches(p: Dictionary, day := -1) -> int:
	if day < 0:
		day = day_number()
	return mini(5, int(p.dayMatches)) if p.matchDay == day else 0

static func titles_total(p: Dictionary) -> int:
	var n := 0
	for k in p.titles:
		n += int(p.titles[k])
	return n

extends RefCounted
class_name Progress
## Streaks, trophies and the Carbon reward: a port of the app's progression.mjs (fresh, load, activeDay,
## currentDaily, record, carbon reward, weekActivity, dailyMatches). Tournament parts come with the Tournament port.
## The record is a plain Dictionary kept by App (user://progress.json), on the device only.

const MAX_CARBON_STACK_S := 48 * 3600
const GAMES := ["eight", "uk", "nine", "snooker"]
const LEVELS := ["easy", "medium", "hard"]

static func fresh() -> Dictionary:
	return {"matchDay": 0, "dayMatches": 0, "carbonUntil": 0, "rewardDay": 0, "daily": 0, "bestDaily": 0, "lastDay": 0,
		"days": [], "winStreak": 0, "bestWins": 0, "titles": {}, "seen": []}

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
	out.bestWins = _nat(p.get("bestWins"), 100000)
	var days := []
	if p.get("days") is Array:
		for d in p.days:
			if (d is int or d is float) and float(d) == floor(float(d)) and d >= 0 and d < 1e7 and not days.has(int(d)):
				days.append(int(d))
	out.days = days.slice(-366)
	out.seen = p.seen.filter(func(s): return s is String and s.length() <= 120).slice(-200)
	var re := RegEx.create_from_string("^(eight|uk|nine|snooker):(easy|medium|hard)$")
	for k in p.titles:
		if k is String and re.search(k) != null and _nat(p.titles[k], 100000) > 0:
			out.titles[k] = _nat(p.titles[k], 100000)
	for k in ["carbonPending"]:
		if _nat(p.get(k), 2) > 0:
			out[k] = _nat(p.get(k), 2)
	for k in ["streakRewards", "notifiedStreakRewards"]:
		if _nat(p.get(k), 100000) > 0:
			out[k] = _nat(p.get(k), 100000)
	return out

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

## 24 h of Carbon per waiting reward, never more than 48 h ahead.
static func unlock_carbon(p: Dictionary, now := -1) -> bool:
	if now < 0:
		now = int(Time.get_unix_time_from_system())
	var n := int(p.get("carbonPending", 0))
	if n == 0:
		return false
	p.carbonUntil = mini(now + MAX_CARBON_STACK_S, maxi(now, int(p.get("carbonUntil", 0))) + n * 86400)
	p.carbonPending = 0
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
	if won and qualifies and reward_eligible and p.winStreak > 0 and p.winStreak % 5 == 0:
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

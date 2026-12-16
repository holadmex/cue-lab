extends RefCounted
## "Rate Cue Lab": a small card on the menu, now and then, right after a win. Never pushy:
##  - only back on the menu straight after a won match (a good moment), never in the first 2 days or first 5 games
##  - then only by chance (about 1 in 3 of those moments), at most once per app launch, never on top of another card
##  - "Not now" waits at least 14 days; three "Not now"s or one "Rate now" and it never shows again
## No "Do you like the app?" question first: Google Play and the App Store do not allow asking for an opinion before
## the rating. "Rate now" opens the store page. iPhone: off until the App Store link is known (IOS_URL).
const SAVE := "user://rating.cfg"
const ANDROID_URL := "https://play.google.com/store/apps/details?id=com.holadmex.cuelab"
const IOS_URL := ""
const MIN_AGE := 2 * 24 * 3600
const MIN_GAMES := 5
const MIN_WINS := 3
const WAIT := 14 * 24 * 3600
const MAX_ASKS := 3
const CHANCE := 0.35

static var shown_this_launch := false
static var test_roll := -1.0   # tests: a fixed dice roll instead of randf()

static func url(plat: String) -> String:
	return IOS_URL if plat == "ios" else ANDROID_URL

## Show the card? st: the saved record {first, asks, last, done}; now: unix time; roll: random 0..1.
static func decide(st: Dictionary, just_won: bool, games: int, wins: int, plat: String, now: int, roll: float, shown := false) -> bool:
	if shown or not just_won or bool(st.get("done", false)):
		return false
	if url(plat) == "":
		return false
	if games < MIN_GAMES or wins < MIN_WINS:
		return false
	if now - int(st.get("first", now)) < MIN_AGE:
		return false
	if int(st.get("asks", 0)) >= MAX_ASKS:
		return false
	if int(st.get("last", 0)) > 0 and now - int(st.get("last", 0)) < WAIT:
		return false
	return roll < CHANCE

## The saved record; the first call stamps when we first saw this player (the 2-day wait starts there).
static func load_state() -> Dictionary:
	var c := ConfigFile.new()
	var st := {}
	if c.load(SAVE) == OK:
		for k in ["first", "asks", "last", "done"]:
			if c.has_section_key("rating", k):
				st[k] = c.get_value("rating", k)
	if not st.has("first"):
		st.first = int(Time.get_unix_time_from_system())
		save_state(st)
	return st

static func save_state(st: Dictionary) -> void:
	var c := ConfigFile.new()
	for k in st:
		c.set_value("rating", k, st[k])
	c.save(SAVE)

## "Not now": count it and wait. "Rate now": never again.
static func answered(st: Dictionary, rated: bool, now: int) -> Dictionary:
	var out := st.duplicate()
	if rated:
		out.done = true
	else:
		out.asks = int(out.get("asks", 0)) + 1
	out.last = now
	return out

## The card, in plain words.
static func show(parent: Node, plat: String, on_close: Callable) -> Dictionary:
	shown_this_launch = true
	var pop: Dictionary = UI.popup(parent, "Rate Cue Lab", 900, func():
		save_state(answered(load_state(), false, int(Time.get_unix_time_from_system())))
		on_close.call())
	var stars := UI.label("★ ★ ★ ★ ★", 54, UI.GOLD, true)
	stars.name = "RatingStars"
	pop.box.add_child(stars)
	pop.box.add_child(UI.label("A quick rating helps other players find Cue Lab.", 30, UI.TEXT, false))
	pop.box.add_child(UI.label("It only takes a few seconds.", 24, UI.MUTED, false))
	var go := UI.button("Rate now", "gold", 34, 300)
	go.name = "RateNow"
	go.pressed.connect(func():
		save_state(answered(load_state(), true, int(Time.get_unix_time_from_system())))
		OS.shell_open(url(plat))
		on_close.call())
	var later := UI.button("Not now", "dark", 34, 240)
	later.name = "NotNow"
	later.pressed.connect(func():
		save_state(answered(load_state(), false, int(Time.get_unix_time_from_system())))
		on_close.call())
	pop.box.add_child(UI.row([go, later], 24))
	return pop

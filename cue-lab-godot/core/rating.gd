extends RefCounted
## "Rate Cue Lab": a small card over the result card of a won match, while the win is fresh (scenes/game/game.gd
## _rating_after_win; user 2026-12-17: not later on the menu). Never pushy:
##  - only straight after a won Quick Play or online match, once the player has finished 3 matches
##    (user 2026-12-17: most new players stopped before the old 2 days / 5 games / 3 wins and 1-in-3 chance; players
##    who updated count their saved matches, so they see it at their next win too)
##  - at most once per app launch, never on top of another card
##  - "Not now" waits at least 14 days; three "Not now"s or one "Rate now" and it never shows again
## No "Do you like the app?" question first: Google Play and the App Store do not allow asking for an opinion before
## the rating. "Rate now" opens the store page. iPhone: off until the App Store link is known (IOS_URL).
const SAVE := "user://rating.cfg"
const ANDROID_URL := "https://play.google.com/store/apps/details?id=com.holadmex.cuelab"
const IOS_URL := ""
const MIN_GAMES := 3
const WAIT := 14 * 24 * 3600
const MAX_ASKS := 3

static var shown_this_launch := false

static func url(plat: String) -> String:
	return IOS_URL if plat == "ios" else ANDROID_URL

## Show the card? st: the saved record {first, asks, last, done}; games: finished matches; now: unix time.
static func decide(st: Dictionary, just_won: bool, games: int, plat: String, now: int, shown := false) -> bool:
	if shown or not just_won or bool(st.get("done", false)):
		return false
	if url(plat) == "":
		return false
	if games < MIN_GAMES:
		return false
	if int(st.get("asks", 0)) >= MAX_ASKS:
		return false
	if int(st.get("last", 0)) > 0 and now - int(st.get("last", 0)) < WAIT:
		return false
	return true

## The saved record; the first call stamps when we first saw this player.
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
## Showing it counts as a "Not now" straight away (review R21-S1: the phone's Back, or the app closed with the card up,
## saved nothing, so it came back at every launch with no 14-day wait or 3-time limit); "Rate now" then ends it.
const TAP_GRACE_MS := 900
static func show(parent: Node, plat: String, on_close: Callable) -> Dictionary:
	shown_this_launch = true
	save_state(answered(load_state(), false, int(Time.get_unix_time_from_system())))
	# it opens as the player reaches for Play again or Home: a tap on the dimmed backdrop in that moment is not a
	# "Not now" (the ask is already spent), so the backdrop ignores taps for TAP_GRACE_MS (review R21 Fable 2)
	var opened := Time.get_ticks_msec()
	var pop: Dictionary = UI.popup(parent, "Rate Cue Lab", 900, func():
		if Time.get_ticks_msec() - opened >= TAP_GRACE_MS:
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
	later.pressed.connect(func(): on_close.call())   # already saved as a Not now when shown
	pop.box.add_child(UI.row([go, later], 24))
	return pop

extends Node
## Round 44 (owner 2026-12-20: a friend in Quick Play tapped COACH all frame and only ever saw "No ad is ready yet").
## When no reward ad can be shown (no fill, consent not given yet, an iPhone on limited ads) COACH gives one free
## shot, at most NO_AD_PER_DAY a day; after that the old note. An ad that does show still gives its 3 shots and no
## free one. The day's free COACH shots (FREE_PER_DAY) are spent first, as before.
const CoachAI := preload("res://scenes/game/coach_ai.gd")
const I18n := preload("res://core/i18n.gd")
var fails := 0

class NoAds:
	var shown := 0
	func showAd(_kind: String) -> bool:
		return false
	func preloadAd(_kind: String) -> void:
		pass

class AdShows:
	var shown := 0
	var showing := false
	func showAd(_kind: String) -> bool:
		if showing:
			return false
		shown += 1
		showing = true
		return true
	func preloadAd(_kind: String) -> void:
		pass
	func adSeq() -> int:
		return shown
	func adBusy() -> bool:
		return showing

## The plugin ends the ad that is up: "earned" (watched), "closed" (shown, closed early) or "failed" (never showed).
func _finish(shows: AdShows, result: String) -> void:
	var seq := shows.shown
	if result != "failed":
		Shop._on_native("ad_shown", JSON.stringify({"kind": "rewarded", "seq": seq, "result": "shown"}))
	if result == "earned":
		Shop._on_native("ad_earned", JSON.stringify({"kind": "rewarded", "seq": seq, "result": "earned"}))
	shows.showing = false
	Shop._on_native("ad_finished", JSON.stringify({"kind": "rewarded", "seq": seq, "result": result}))

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func _tap(g) -> void:
	g.ai.set_on(false)
	g.ai.credits = 0
	g.ai.armed = false
	g.hud.toast_text = ""
	g.ai.press(true)
	await get_tree().process_frame

func _ready() -> void:
	get_tree().root.size = Vector2i(1920, 883)
	for t in ["eight", "snooker", "coach", "nine", "uk"]:
		preload("res://scenes/game/tour.gd").set_state(t, "done")
	# the day's free COACH shots are used up: the next tap asks for an ad
	var c := ConfigFile.new()
	c.set_value("daily", "d", CoachAI._today())
	c.set_value("daily", "used", CoachAI.FREE_PER_DAY)
	c.save("user://coach.cfg")
	var keep_native = Shop.native
	var keep_enabled: bool = Shop.enabled
	Shop.enabled = true
	Shop.native = NoAds.new()
	App.launch = {"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"}
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.4).timeout
	if g.faceoff_view != null and g.faceoff_view.has_method("finish"):
		g.faceoff_view.finish()
	var t_end := Time.get_ticks_msec() + 5000
	while g.faceoff_view != null and Time.get_ticks_msec() < t_end:
		await get_tree().process_frame
	g.match_state.breaking = false
	g.match_state.turn = "human"
	g.match_state.winner = null
	check(not CoachAI.unlimited() and CoachAI.left_today() == 0, "setup: no Pro, the day's free COACH shots used")
	for i in CoachAI.NO_AD_PER_DAY:
		await _tap(g)
		check(g.ai.credits == 1 and (g.ai.on or g.ai.armed), "no ad ready, tap %d: COACH helps with a free shot (credits %d, on %s)" % [i + 1, g.ai.credits, g.ai.on])
		check("free" in g.hud.toast_text and "No ad" in g.hud.toast_text, "tap %d says why it is free: \"%s\"" % [i + 1, g.hud.toast_text])
	check(CoachAI.no_ad_left_today() == 0, "the day's free no-ad shots are used up (%d)" % CoachAI.no_ad_left_today())
	await _tap(g)
	check(g.ai.credits == 0 and not g.ai.on, "after %d a day: no free shot" % CoachAI.NO_AD_PER_DAY)
	check(g.hud.toast_text == "No ad is ready yet. Try again in a moment.", "and the usual note: \"%s\"" % g.hud.toast_text)
	# an ad that does show: the 3 shots come from watching it, no free shot is taken
	var c2 := ConfigFile.new()
	c2.load("user://coach.cfg")
	c2.set_value("noad", "used", 0)
	c2.save("user://coach.cfg")
	var shows := AdShows.new()
	Shop.native = shows
	await _tap(g)
	check(shows.shown == 1 and g.ai.credits == 0 and CoachAI.no_ad_left_today() == CoachAI.NO_AD_PER_DAY, "an ad that shows: no free shot taken while it plays")
	_finish(shows, "earned")   # watched to the end
	await get_tree().process_frame
	check(g.ai.credits == 3, "watched to the end: the ad's 3 COACH shots (credits %d)" % g.ai.credits)
	# first review R2: the ad fails to show (the plugin says so): that is "no ad" too
	var c3 := ConfigFile.new()
	c3.load("user://coach.cfg")
	c3.set_value("noad", "used", 0)
	c3.save("user://coach.cfg")
	await _tap(g)
	_finish(shows, "failed")
	await get_tree().process_frame
	check(g.ai.credits == 1 and "free" in g.hud.toast_text, "an ad that fails to show: the free shot (credits %d, \"%s\")" % [g.ai.credits, g.hud.toast_text])
	# ... but shown and closed early by the player (at any time, not a 1.5 s guess): "watch to the end", no free shot
	await _tap(g)
	await get_tree().create_timer(0.3).timeout
	_finish(shows, "closed")
	await get_tree().process_frame
	check(g.ai.credits == 0 and g.hud.toast_text == "Watch the ad to the end to get the reward.", "an ad closed early by the player: no free shot (credits %d, \"%s\")" % [g.ai.credits, g.hud.toast_text])
	# first review R3 and fix brief 24 Dec §1: a second tap while the first ad is up, even 5.2 s later, takes
	# nothing from it and gives nothing
	var before_left := CoachAI.no_ad_left_today()
	await _tap(g)
	var opened := shows.shown
	g.ai.press(true)   # the second tap, before the ad covers the game
	await get_tree().create_timer(5.2).timeout
	g.ai.press(true)   # and one 5.2 s later, the ad still up
	await get_tree().process_frame
	check(shows.shown == opened and g.ai.credits == 0 and CoachAI.no_ad_left_today() == before_left,
		"taps while the ad is up (at once and 5.2 s later): no second ad, no free shot spent (ads %d, credits %d, left %d)" % [shows.shown, g.ai.credits, CoachAI.no_ad_left_today()])
	_finish(shows, "earned")
	await get_tree().process_frame
	check(g.ai.credits == 3, "and that ad, watched, gives its 3 shots (credits %d)" % g.ai.credits)
	# second review F4: an ad whose close report was lost (the plugin shows nothing) does not block the next tap
	await _tap(g)
	var opened_before := shows.shown
	shows.showing = false   # it ended; no report came
	Shop._ad_req.at = Time.get_ticks_msec() - 6000
	g.ai.press(true)
	await get_tree().process_frame
	check(shows.shown == opened_before + 1 and g.ai.credits == 0, "an ad that never reported closing: the next tap opens a new one, nothing given for the lost one (%d ads, credits %d)" % [shows.shown, g.ai.credits])
	_finish(shows, "earned")
	await get_tree().process_frame
	# first review R4: the frame is over: no free shot spent
	Shop.native = NoAds.new()
	var left_before := CoachAI.no_ad_left_today()
	g.match_state.winner = "human"
	await _tap(g)
	check(g.ai.credits == 0 and CoachAI.no_ad_left_today() == left_before, "after the frame: no free shot spent (left %d)" % CoachAI.no_ad_left_today())
	g.match_state.winner = null
	# the new lines are translated
	I18n.apply("es")
	var t1 := tr("No ad right now, so this COACH shot is free. %d more like this today.")
	var t2 := tr("No ad is ready yet. Try again in a moment.")
	I18n.apply("en")
	check(t1 != "No ad right now, so this COACH shot is free. %d more like this today." and "%d" in t1, "es: the free-shot line is translated (%s)" % t1)
	check(t2 != "No ad is ready yet. Try again in a moment.", "es: the no-ad note is translated (%s)" % t2)
	Shop.native = keep_native
	Shop.enabled = keep_enabled
	g.queue_free()
	print("coach_no_ad: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
	get_tree().quit(1 if fails else 0)

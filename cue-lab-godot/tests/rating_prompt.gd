extends Node
## "Rate Cue Lab" card: when it may show (rules), where (over the result card of a won match, while the win is fresh),
## what it says, and what each way of closing it saves.
## Rules (user 2026-12-17): right after a won Quick Play or online match, once 3 matches are finished; no waiting days,
## no dice; players who updated with matches already saved see it at their next win; not in practice, Watch or
## tournaments; "Not now" (or Back) waits 14 days, three of them or "Rate now" end it; once per launch.
## godot --headless --path . res://tests/rating_prompt.tscn   (windowed: saves a picture of the card, keeps it up 6 s)
const R := preload("res://core/rating.gd")
## the result card and a new match may save the profile, progress and shop: kept (review R21-S2)
const KEEP := ["user://rating.cfg", "user://profile.cfg", "user://progress.json", "user://shop.json"]
var kept := {}
var fails := 0
var n := 0

func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: fails += 1

func _stars(g: Node) -> bool:
	var s = g.find_child("RatingStars", true, false)
	return s != null and s.is_visible_in_tree()

func _clear_result(g: Node) -> void:
	g._close_rating()
	if g._result_popup != null and is_instance_valid(g._result_popup):
		g._result_popup.get_parent().queue_free()
	g._result_popup = null
	await get_tree().process_frame

## The match ends: games_before finished matches saved, this one won or lost; the result card opens as in play.
func _finish(g: Node, games_before: int, won: bool, mode := "cpu") -> void:
	await _clear_result(g)
	n += 1
	App.games = games_before
	g.mode = mode
	g.activity_id = "rating-test-%d" % n
	g.match_state.winner = "human" if won else "cpu"
	g._show_result()

func _ready() -> void:
	for k in KEEP:
		kept[k] = FileAccess.get_file_as_bytes(k) if FileAccess.file_exists(k) else null
	# CI runs every test in one user folder: a shop file an earlier test saved can make a between-games ad due in the
	# checks before the ad ones, and that ad, left up, turns away the one they expect (one ad in flight, round 62;
	# CI 26 Dec). No ads until the ad checks switch them on.
	Shop.enabled = false
	var now := 2_000_000_000
	var fresh := {"first": now - 600}   # a new player, ten minutes in
	# rules
	_check(R.decide(fresh, true, 3, "android", now), "new player, 3rd match won: shows (no 2-day wait, no dice)")
	_check(not R.decide(fresh, true, 2, "android", now), "only 2 matches finished: not yet")
	_check(not R.decide(fresh, false, 10, "android", now), "after a loss: never")
	var shows := 0
	for i in 20:
		shows += 1 if R.decide(fresh, true, 4, "android", now) else 0
	_check(shows == 20, "every qualifying win, not by chance (%d of 20)" % shows)
	_check(not R.decide(fresh, true, 10, "android", now, true), "already shown this launch: never twice")
	_check(not R.decide(fresh, true, 10, "ios", now), "iPhone: off until the App Store link is set")
	var later := R.answered(fresh, false, now)
	_check(int(later.asks) == 1 and not R.decide(later, true, 10, "android", now + 13 * 86400), "Not now: waits 14 days")
	_check(R.decide(later, true, 10, "android", now + 15 * 86400), "Not now: asks again after 14 days")
	var thrice := R.answered(R.answered(later, false, now), false, now)
	_check(not R.decide(thrice, true, 10, "android", now + 100 * 86400), "three Not nows: never again")
	_check(not R.decide(R.answered(fresh, true, now), true, 10, "android", now + 400 * 86400), "Rate now: never again")

	# a tap on the dimmed backdrop just as it opens (reaching for Play again) does not close it; later it does
	var host := CanvasLayer.new()
	add_child(host)
	var closed := [false]
	var pop: Dictionary = R.show(host, "android", func(): closed[0] = true)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	var dim: Control = pop.root.get_child(0)
	await get_tree().create_timer(0.3).timeout
	dim.gui_input.emit(click)
	var early: bool = closed[0]
	await get_tree().create_timer(0.8).timeout
	dim.gui_input.emit(click)
	_check(not early and closed[0], "a tap beside the card as it opens is ignored, a later one closes it")
	host.queue_free()

	# in the game: Quick Play against the computer
	App.OFFLINE = true
	var char0 := App.character
	if App.character == "":
		App.character = "victor"   # a player past the first-run character picker, as at a 3rd match
	var g0 := App.games
	var w0 := App.wins
	App.launch = {"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"}
	var g = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.5).timeout
	if g.faceoff_view != null and g.faceoff_view.has_method("finish"):
		g.faceoff_view.finish()
	await get_tree().process_frame

	# a player who updated the app: 11 matches saved, no rating record yet, wins the 12th
	DirAccess.remove_absolute(ProjectSettings.globalize_path(R.SAVE))
	R.shown_this_launch = false
	await _finish(g, 11, true)
	await get_tree().create_timer(0.8).timeout
	_check(not _stars(g) and g._result_popup != null, "the result card first: the fanfare and confetti before the card")
	await get_tree().create_timer(1.6).timeout
	_check(_stars(g) and g._result_popup != null and is_instance_valid(g._result_popup),
		"updated player wins: the card over the result card, with stars, Rate now and Not now")
	_check(g.find_child("RateNow", true, false) != null and g.find_child("NotNow", true, false) != null, "Rate now and Not now buttons")
	if OS.has_feature("pc") and DisplayServer.get_name() != "headless":
		await get_tree().create_timer(0.4).timeout
		get_viewport().get_texture().get_image().save_png(OS.get_cache_dir().path_join("rating_card.png"))
		await get_tree().create_timer(6.0).timeout
	# the phone's Back closes it, saved as a Not now (review R21-S1); the result card stays
	if not _stars(g):
		_check(false, "no card for Back to close: the rest needs it")
		_end()
		return
	var gone := func():   # Back with no card leaves the result card for the menu, which unloads this test too
		_check(false, "Back left the result card for the menu instead of closing the card")
		_end()
	tree_exiting.connect(gone)
	g.back()
	await get_tree().create_timer(0.3).timeout
	tree_exiting.disconnect(gone)
	if not is_instance_valid(g) or not g.is_inside_tree() or g._result_popup == null:
		_check(false, "Back left the result card instead of closing the card")
		_end()
		return
	var st := R.load_state()
	_check(not _stars(g) and g._result_popup != null and is_instance_valid(g._result_popup), "Back closes the card, the result card stays")
	_check(int(st.get("asks", 0)) == 1 and int(st.get("last", 0)) > 0 and not bool(st.get("done", false))
		and not R.decide(st, true, 20, "android", int(Time.get_unix_time_from_system())), "Back: saved as a Not now, no card at the next launch's win")
	# another win in the same launch: no second card
	DirAccess.remove_absolute(ProjectSettings.globalize_path(R.SAVE))
	await _finish(g, 12, true)
	await get_tree().create_timer(2.4).timeout
	_check(not _stars(g), "never twice in one launch")

	# a new launch, a brand-new player: the 2nd match won is too early, the 3rd shows it, Not now closes it
	R.shown_this_launch = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(R.SAVE))
	await _finish(g, 1, true)
	await get_tree().create_timer(2.4).timeout
	_check(not _stars(g), "new player, 2nd match won: not yet")
	await _finish(g, 2, true)
	await get_tree().create_timer(2.4).timeout
	_check(_stars(g), "new player, 3rd match won, first hour: the card")
	var notnow = g.find_child("NotNow", true, false)
	if notnow != null:
		notnow.pressed.emit()
		await get_tree().process_frame
	st = R.load_state()
	_check(not _stars(g) and g._result_popup != null and int(st.get("asks", 0)) == 1 and not bool(st.get("done", false)), "Not now: closed, one ask saved, the result card stays")

	# never after a loss, nor a won practice rack
	R.shown_this_launch = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(R.SAVE))
	await _finish(g, 5, false)
	await get_tree().create_timer(2.4).timeout
	_check(not _stars(g), "a lost match: no card")
	await _finish(g, 5, true, "practice")
	await get_tree().create_timer(2.4).timeout
	_check(not _stars(g), "a cleared practice rack: no card")

	# Play again before it shows: no card over the new match
	await _finish(g, 5, true)
	await get_tree().create_timer(0.5).timeout
	g._result_popup.again.emit()
	await get_tree().create_timer(2.4).timeout
	_check(not _stars(g), "Play again before the card: none over the new match")

	# Play again / Home while a between-games ad is due: the result card stays up behind the ad until it closes,
	# and the card must not open behind it, use up an ask, or stay over the next match (review R21 Opus 1)
	Shop.enabled = true
	for tap in ["again", "home"]:
		R.shown_this_launch = false
		DirAccess.remove_absolute(ProjectSettings.globalize_path(R.SAVE))
		Shop.wallet.matchesPlayed = 100
		Shop.wallet.matchesSinceAd = 100
		Shop.wallet.lastAdAt = 0
		await _finish(g, 5, true)
		await get_tree().create_timer(0.5).timeout
		g._result_popup.get(tap).emit()
		await get_tree().create_timer(2.4).timeout
		var ad := _ad_layer()
		_check(ad != null and g._result_popup != null and is_instance_valid(g._result_popup) and not _stars(g)
			and int(R.load_state().get("asks", 0)) == 0, "%s with an ad due: the ad is up, no card behind it, no ask used" % tap.capitalize())
		if ad != null:
			ad.queue_free()   # closes it without running the after-ad step (that would start a match or open the menu)
			Shop._ad_req = {}   # and the test ad is no longer in flight (Shop refuses a second ad while one is up)
			Shop._ad_closed()
	# a new frame (Play again after the ad, an online rematch) closes a card that is up
	R.shown_this_launch = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(R.SAVE))
	await _finish(g, 5, true)
	await get_tree().create_timer(2.4).timeout
	var was := _stars(g)
	g._result_popup.get_parent().queue_free()
	g._result_popup = null
	g.new_game(g.game, "cpu", g.difficulty)
	await get_tree().process_frame
	_check(was and not _stars(g) and g._rating_layer == null, "a new frame starts: the card goes with the result card")

	# a friend's challenge card is up: the card waits for it (review R21-F4)
	R.shown_this_launch = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(R.SAVE))
	var challenge := Control.new()
	add_child(challenge)
	Net._challenge = challenge
	await _finish(g, 5, true)
	await get_tree().create_timer(2.4).timeout
	var over := _stars(g)
	challenge.queue_free()
	Net._challenge = null
	await get_tree().create_timer(1.2).timeout
	_check(not over and _stars(g), "a friend's challenge card up: the card waits, then shows")

	await _clear_result(g)
	g.queue_free()
	await get_tree().process_frame
	App.games = g0
	App.wins = w0
	App.character = char0
	_end()

func _ad_layer() -> Node:
	for c in get_tree().root.get_children():
		if c is CanvasLayer and c.layer == 120:
			return c
	for c in get_tree().root.find_children("*", "CanvasLayer", true, false):
		if c.layer == 120:
			return c
	return null

func _end() -> void:
	for k in KEEP:
		if kept[k] != null:
			var f := FileAccess.open(k, FileAccess.WRITE)
			f.store_buffer(kept[k])
			f.close()
		else:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(k))
	print("rating_prompt failures=%d" % fails)
	get_tree().quit(1 if fails > 0 else 0)

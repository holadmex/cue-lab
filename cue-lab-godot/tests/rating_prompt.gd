extends Node
## "Rate Cue Lab" card: when it may show (rules), what it says, and what each button saves.
## godot --headless --path . res://tests/rating_prompt.tscn
const R := preload("res://core/rating.gd")
var fails := 0
var backup = null

func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: fails += 1

func _ready() -> void:
	if FileAccess.file_exists(R.SAVE): backup = FileAccess.get_file_as_bytes(R.SAVE)
	var now := 2_000_000_000
	var old := {"first": now - 10 * 86400}
	# rules
	_check(R.decide(old, true, 10, 5, "android", now, 0.1), "after a win, settled player, lucky roll: shows")
	_check(not R.decide(old, true, 10, 5, "android", now, 0.9), "unlucky roll: not this time (random, about 1 in 3)")
	_check(not R.decide(old, false, 10, 5, "android", now, 0.1), "after a loss: never")
	_check(not R.decide({"first": now - 3600}, true, 10, 5, "android", now, 0.1), "first 2 days: never")
	_check(not R.decide(old, true, 3, 3, "android", now, 0.1), "fewer than 5 games: never")
	_check(not R.decide(old, true, 10, 2, "android", now, 0.1), "fewer than 3 wins: never")
	_check(not R.decide(old, true, 10, 5, "android", now, 0.1, true), "already shown this launch: never twice")
	_check(not R.decide(old, true, 10, 5, "ios", now, 0.1), "iPhone: off until the App Store link is set")
	var later := R.answered(old, false, now)
	_check(int(later.asks) == 1 and not R.decide(later, true, 10, 5, "android", now + 13 * 86400, 0.1), "Not now: waits 14 days")
	_check(R.decide(later, true, 10, 5, "android", now + 15 * 86400, 0.1), "Not now: may ask again after 14 days")
	var thrice := R.answered(R.answered(later, false, now), false, now)
	_check(not R.decide(thrice, true, 10, 5, "android", now + 100 * 86400, 0.0), "three Not nows: never again")
	_check(not R.decide(R.answered(old, true, now), true, 10, 5, "android", now + 400 * 86400, 0.0), "Rate now: never again")
	# the card on the menu, straight after a win
	DirAccess.remove_absolute(ProjectSettings.globalize_path(R.SAVE))
	R.save_state({"first": int(Time.get_unix_time_from_system()) - 10 * 86400})
	R.shown_this_launch = false
	R.test_roll = 0.0
	App.OFFLINE = true
	var g0 := App.games
	var w0 := App.wins
	App.games = maxi(App.games, 10)
	App.wins = maxi(App.wins, 5)
	App.just_won = true
	var menu: Node = load("res://scenes/menu/menu.tscn").instantiate()
	add_child(menu)
	await get_tree().create_timer(2.5).timeout
	var stars = menu.find_child("RatingStars", true, false)
	var rate = menu.find_child("RateNow", true, false)
	var notnow = menu.find_child("NotNow", true, false)
	_check(stars != null and rate != null and notnow != null, "menu after a win shows the card with stars, Rate now and Not now")
	_check(not App.just_won, "the win is used once")
	if OS.has_feature("pc") and DisplayServer.get_name() != "headless":
		get_viewport().get_texture().get_image().save_png(OS.get_cache_dir().path_join("rating_card.png"))
		await get_tree().create_timer(4.0).timeout
	if notnow != null:
		notnow.pressed.emit()
		await get_tree().process_frame
		var st := R.load_state()
		_check(int(st.get("asks", 0)) == 1 and int(st.get("last", 0)) > 0 and not bool(st.get("done", false)), "Not now saves one ask and the time")
		_check(menu.find_child("RatingStars", true, false) == null or not menu.find_child("RatingStars", true, false).is_visible_in_tree(), "Not now closes the card")
	menu.queue_free()
	await get_tree().process_frame
	# back again after another win in the same launch: no second card (saved record reset, so only the launch rule can stop it)
	R.save_state({"first": int(Time.get_unix_time_from_system()) - 10 * 86400})
	App.just_won = true
	var menu2: Node = load("res://scenes/menu/menu.tscn").instantiate()
	add_child(menu2)
	await get_tree().create_timer(2.5).timeout
	_check(menu2.find_child("RatingStars", true, false) == null, "never twice in one launch")
	menu2.queue_free()
	App.games = g0
	App.wins = w0
	R.test_roll = -1.0
	DirAccess.remove_absolute(ProjectSettings.globalize_path(R.SAVE))
	if backup != null:
		var f := FileAccess.open(R.SAVE, FileAccess.WRITE)
		f.store_buffer(backup)
		f.close()
	print("rating_prompt failures=%d" % fails)
	get_tree().quit(1 if fails > 0 else 0)

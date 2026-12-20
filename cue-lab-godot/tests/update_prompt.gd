extends Node
## The "new update" card: when it shows, when Later holds it back, when it cannot be skipped.
## Windowed with out=DIR it also saves pictures of both cards on the menu.
const U := preload("res://core/updates.gd")
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: fails += 1

func _ready() -> void:
	var out := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="): out = a.substr(4)
	check(U.compare("1.0.16", "1.0.9") == 1 and U.compare("1.0", "1.0.0") == 0 and U.compare("1.0.16", "1.1") == -1, "version numbers compare as numbers")
	var man := {"android": {"latest": "1.0.17", "min": "1.0.12", "url": "https://play.google.com/store/apps/details?id=com.holadmex.cuelab", "notes": "Smoother COACH"}}
	var now := 1_000_000
	check(U.decide(man, "1.0.16", "android", now).get("kind") == "available", "a newer version shows the update card")
	check(U.decide(man, "1.0.17", "android", now).is_empty(), "the latest version shows nothing")
	check(U.decide(man, "1.0.18", "android", now).is_empty(), "a newer local build shows nothing")
	check(U.decide(man, "1.0.16", "ios", now).is_empty(), "no entry for this phone: nothing")
	check(U.decide(man, "1.0.16", "android", now, {"version": "1.0.17", "at": now - 3600}).is_empty(), "Later holds the card back for a day")
	check(U.decide(man, "1.0.16", "android", now, {"version": "1.0.17", "at": now - 25 * 3600}).get("kind") == "available", "after a day it asks again")
	check(U.decide(man, "1.0.16", "android", now, {"version": "1.0.15", "at": now}).get("kind") == "available", "Later on an older update does not hide a newer one")
	check(U.decide(man, "1.0.11", "android", now, {"version": "1.0.17", "at": now}).get("kind") == "required", "below the minimum it must update (Later does not apply)")
	var bad := {"android": {"latest": "1.0.17", "url": "http://evil.example/apk"}}
	check(U.decide(bad, "1.0.16", "android", now).is_empty(), "only https store links open")
	var tf_default := {"ios_testflight": {"latest": "1.0.18"}}
	check(U.decide(tf_default, "1.0.17", "ios_testflight", now).get("url") == "itms-beta://", "TestFlight falls back to itms-beta://")
	var tf_explicit := {"ios_testflight": {"latest": "1.0.18", "url": "itms-beta://testflight.apple.com/join/abc"}}
	check(U.decide(tf_explicit, "1.0.17", "ios_testflight", now).get("kind") == "available", "TestFlight accepts explicit itms-beta:// URL")
	var tf_https := {"ios_testflight": {"latest": "1.0.18", "url": "https://testflight.apple.com/join/abc"}}
	check(U.decide(tf_https, "1.0.17", "ios_testflight", now).get("kind") == "available", "TestFlight accepts https://testflight.apple.com URL")
	var tf_bad := {"ios_testflight": {"latest": "1.0.18", "url": "http://evil.example/tf"}}
	check(U.decide(tf_bad, "1.0.17", "ios_testflight", now).is_empty(), "TestFlight rejects http:// links")
	var tf_js := {"ios_testflight": {"latest": "1.0.18", "url": "javascript:alert(1)"}}
	check(U.decide(tf_js, "1.0.17", "ios_testflight", now).is_empty(), "TestFlight rejects javascript: links")
	var ios_beta := {"ios": {"latest": "1.1", "url": "itms-beta://"}, "ios_testflight": {"latest": "1.1", "url": "itms-beta://"}}
	check(U.decide(ios_beta, "1.0", "ios", now).is_empty(), "App Store ios rejects itms-beta:// links")
	check(U.decide(tf_default, "1.0", "ios", now).is_empty(), "App Store ios ignores ios_testflight entries")
	check(U.decide("junk", "1.0.16", "android", now).is_empty() and U.decide({}, "1.0.16", "android", now).is_empty(), "a broken file shows nothing")
	# the cards on the real menu
	App.OFFLINE = true
	var menu: Control = load("res://scenes/menu/menu.tscn").instantiate()
	add_child(menu)
	await get_tree().create_timer(1.0).timeout
	var closed := [false]
	var info := U.decide(man, "1.0.16", "android", now)
	var pop: Dictionary = U.show(menu, info, func(): closed[0] = true)
	await get_tree().create_timer(0.5).timeout
	var texts := _texts(pop.root)
	check("New update available" in texts and "Update now" in texts and "Later" in texts, "update card: title, Update now and Later")
	check("Cue Lab 1.0.17 is ready" in texts and "What's new: Smoother COACH" in texts, "update card says which version and what is new")
	if out != "" and DisplayServer.get_name() != "headless":
		get_viewport().get_texture().get_image().save_png(out.path_join("update_available.png"))
	await get_tree().create_timer(1.5).timeout
	_press(pop.root, "Later")
	check(closed[0], "Later closes the card")
	pop.root.queue_free()
	var req: Dictionary = U.show(menu, U.decide(man, "1.0.11", "android", now), func(): closed[0] = true)
	await get_tree().create_timer(0.5).timeout
	texts = _texts(req.root)
	check("Update needed" in texts and not ("Later" in texts), "a needed update has no Later")
	var x: Node = req.box.get_child(0).get_child(req.box.get_child(0).get_child_count() - 1)
	check(not x.visible, "a needed update has no close button")
	menu._popup = req
	menu._update_required = true
	get_tree().root.propagate_notification(NOTIFICATION_WM_GO_BACK_REQUEST)   # as the phone sends it: App, then the menu
	await get_tree().process_frame
	check(is_instance_valid(req.root) and not req.root.is_queued_for_deletion(), "Back does not close a needed update")
	if out != "" and DisplayServer.get_name() != "headless":
		get_viewport().get_texture().get_image().save_png(out.path_join("update_required.png"))
	await get_tree().create_timer(1.5).timeout
	print("update prompt failures %d" % fails)
	get_tree().quit(1 if fails else 0)

func _texts(n: Node) -> String:
	var s := ""
	if n is Label or n is Button:
		s += n.text + "\n"
	for c in n.get_children():
		s += _texts(c)
	return s

func _press(n: Node, text: String) -> void:
	if n is Button and n.text == text:
		n.pressed.emit()
		return
	for c in n.get_children():
		_press(c, text)

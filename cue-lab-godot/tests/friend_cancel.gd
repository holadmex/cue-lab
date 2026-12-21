extends Node
## A friend request can be taken back (user 2026-12-21): "Requests you sent" on the Friends page lists each one
## with Cancel, search results show Cancel by "Request sent", and Cancel asks the server to drop it on both phones
## (infra/play/friends.test.cjs checks the server). On the other phone the request card and banner go.
var fails := 0
const C := preload("res://core/net_check.gd")

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func server(obj: Dictionary) -> void:
	var m = C.parse_server(JSON.stringify(obj))
	if m != null:
		Net._on_message(m)

func buttons(n: Node, text: String) -> Array:
	return n.find_children("*", "Button", true, false).filter(func(b): return b.text == text and b.is_visible_in_tree())

func texts(n: Node) -> Array:
	return n.find_children("*", "Label", true, false).map(func(l): return l.text)

func _ready() -> void:
	App.OFFLINE = true
	var menu: Control = load("res://scenes/menu/menu.tscn").instantiate()
	add_child(menu)
	await get_tree().create_timer(1.0).timeout
	if menu._popup != null:
		menu._close()
	App.OFFLINE = false
	Net.outbox = []
	Net._presence_next = 1e12
	server({"t": "me", "tag": "dmex", "name": "dmex"})
	server({"t": "friends", "list": [], "reqs": [], "sent": [{"tag": "bob", "name": "Bob"}, {"tag": "cara", "name": "Cara"}], "online": [{"tag": "bob", "name": "Bob", "on": "menu"}, {"tag": "dan", "name": "Dan", "on": "menu"}]})

	# --- the Friends page lists the requests sent, each with Cancel
	var dyn := VBoxContainer.new()
	add_child(dyn)
	menu._render_friends(dyn)
	await get_tree().process_frame
	var shown := texts(dyn)
	check(shown.has("Requests you sent"), "the Friends page has \"Requests you sent\"")
	check(shown.has("Bob") and shown.has("Cara"), "with Bob and Cara")
	check(buttons(dyn, "Cancel").size() == 2, "each with Cancel (%d)" % buttons(dyn, "Cancel").size())
	check(shown.count("Bob") == 1 and buttons(dyn, "Add friend").size() == 1, "Bob (asked already) is not listed again under Players online; Dan still has Add friend")

	# --- Cancel: the server is asked, the request leaves this phone at once, and a note says so
	Net.outbox.clear()
	var cancel_bob: Button = buttons(dyn, "Cancel")[0]
	cancel_bob.pressed.emit()
	for i in 3:
		await get_tree().process_frame
	var out: Array = Net.outbox.map(func(t): return JSON.parse_string(t))
	check(out.size() == 1 and out[0].a == "cancelFriend" and out[0].tag == "bob", "Cancel sends cancelFriend for bob (%s)" % str(out))
	check(not Net.is_request_sent("bob") and Net.is_request_sent("cara"), "bob's request is gone here, cara's stays")
	check(Net.note == "Friend request to Bob cancelled.", "the note says it was cancelled (%s)" % Net.note)
	check(not out.any(func(m): return m.a == "removeFriend"), "it is not sent as removeFriend (that would unfriend after a late accept)")
	Net.outbox.clear()
	Net.cancel_request("nobody")
	await get_tree().process_frame
	check(Net.outbox.is_empty(), "nothing is sent for a request never made")
	menu._render_friends(dyn)
	await get_tree().process_frame
	check(buttons(dyn, "Cancel").size() == 1 and texts(dyn).has("Cara"), "the page now lists only Cara")

	# --- search results: "Request sent" with Cancel beside it
	Net.found = {"q": "cara", "list": [{"name": "Cara", "tag": "cara", "sent": true}]}
	var found_box := VBoxContainer.new()
	add_child(found_box)
	menu._render_found(found_box)
	await get_tree().process_frame
	check(texts(found_box).has("Request sent") and buttons(found_box, "Cancel").size() == 1, "a search result for someone asked shows Request sent and Cancel")
	Net.outbox.clear()
	buttons(found_box, "Cancel")[0].pressed.emit()
	for i in 3:
		await get_tree().process_frame
	check(Net.outbox.size() == 1 and not Net.is_request_sent("cara") and Net.found.list[0].sent == false, "cancelling from the search turns the row back to Add friend")
	menu._render_found(found_box)
	await get_tree().process_frame
	check(buttons(found_box, "Add friend").size() == 1, "and it shows Add friend again")
	Net.found = {}
	found_box.queue_free()

	# --- a list built before the Cancel reached the server (the hello one after reconnecting) does not bring it back
	server({"t": "friends", "list": [], "reqs": [], "sent": [{"tag": "bob", "name": "Bob"}, {"tag": "cara", "name": "Cara"}], "online": []})
	check(not Net.is_request_sent("bob") and not Net.is_request_sent("cara"), "an old list just after Cancel does not bring the requests back")
	Net._cancelled_at["bob"] = Time.get_ticks_msec() - 11000
	server({"t": "friends", "list": [], "reqs": [], "sent": [{"tag": "bob", "name": "Bob"}], "online": []})
	check(Net.is_request_sent("bob"), "seconds later the server's list is trusted again")
	server({"t": "friendSent", "tag": "cara", "name": "Cara"})
	server({"t": "friends", "list": [], "reqs": [], "sent": [{"tag": "bob", "name": "Bob"}, {"tag": "cara", "name": "Cara"}], "online": []})
	check(Net.is_request_sent("cara"), "asking Cara again straight after cancelling shows the request again")

	# --- a search row the server marked as asked, not in this phone's list yet: Cancel still works
	Net.friends.sent = []
	Net.found = {"q": "hal", "list": [{"name": "Hal", "tag": "hal", "sent": true}]}
	Net.outbox.clear()
	Net.cancel_request("hal", "Hal")
	await get_tree().process_frame
	check(Net.outbox.size() == 1 and Net.found.list[0].sent == false, "a search row marked asked by the server can be cancelled")
	Net.found = {}

	# --- offline: the button comes back to try again, the request stays
	server({"t": "friends", "list": [], "reqs": [], "sent": [{"tag": "ivy", "name": "Ivy"}], "online": []})
	var redraws := [0]
	var count := func(): redraws[0] += 1
	Net.friends_changed.connect(count)
	Net.outbox = null
	await Net.cancel_request("ivy", "Ivy")
	Net.outbox = []
	Net.friends_changed.disconnect(count)
	check(Net.is_request_sent("ivy") and redraws[0] >= 1, "Cancel offline: the request stays and the page is redrawn so Cancel works again (%d)" % redraws[0])

	# --- the server refuses a Cancel (too many in a minute): the request comes back, it was not taken back
	server({"t": "friends", "list": [], "reqs": [], "sent": [{"tag": "jo", "name": "Jo"}], "online": []})
	Net.outbox.clear()
	Net.cancel_request("jo", "Jo")
	await get_tree().process_frame
	check(not Net.is_request_sent("jo"), "Jo's request leaves this phone when Cancel is tapped")
	server({"t": "error", "e": "busy"})
	var asked_again: Array = Net.outbox.map(func(t): return JSON.parse_string(t)).filter(func(m): return m.a == "friends")
	server({"t": "friends", "list": [], "reqs": [], "sent": [{"tag": "jo", "name": "Jo"}], "online": []})
	check(asked_again.size() == 1 and Net.is_request_sent("jo"), "the server said busy: the list is fetched and Jo's request shows again")
	Net.outbox.clear()
	Net.cancel_request("jo", "Jo")
	await get_tree().process_frame
	server({"t": "error", "e": "unknown"})
	server({"t": "friends", "list": [], "reqs": [], "sent": [{"tag": "jo", "name": "Jo"}], "online": []})
	check(Net.outbox.any(func(t): return JSON.parse_string(t).a == "friends") and Net.is_request_sent("jo"), "an older server that does not know Cancel: the request shows again too")

	# --- the other phone: the request card and the banner go when it is taken back
	server({"t": "friendReq", "tag": "eve", "name": "Eve"})
	Net.found = {"q": "eve", "list": [{"name": "Eve", "tag": "eve", "asked": true}]}
	check(Net._req_banner != null and Net._req_banner_tag == "eve", "Eve's request shows a banner")
	server({"t": "friends", "list": [], "reqs": [], "sent": [], "online": []})
	check(Net._req_banner != null, "a list built before Eve's request reached the server does not hide the banner")
	server({"t": "friendCancel", "tag": "eve"})
	check(Net._req_banner == null and Net.friends.reqs.is_empty(), "Eve cancels: the banner and the request go")
	check(Net.found.list[0].asked == false, "and her search row no longer offers Accept")
	Net.found = {}
	Net.set_note("")
	Net.answer_friend("eve", "Eve", true)
	check(Net.note == "", "accepting a request already taken back does not say you are friends")
	server({"t": "friendReq", "tag": "fay", "name": "Fay"})
	Net.answer_friend("fay", "Fay", true)
	check(Net.note == "You and Fay are friends now.", "accepting a live request still says so")
	server({"t": "friendReq", "tag": "gus", "name": "Gus"})
	server({"t": "friendCancel", "tag": "hal"})
	check(Net._req_banner != null and Net._req_banner_tag == "gus", "someone else cancelling keeps Gus's banner")
	Net._dismiss_req_banner()

	dyn.queue_free()
	Net.outbox = null
	print("FRIEND_CANCEL " + ("PASS" if fails == 0 else "FAILED %d" % fails))
	get_tree().quit(0 if fails == 0 else 1)

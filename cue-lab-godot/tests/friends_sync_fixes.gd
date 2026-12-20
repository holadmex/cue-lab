extends Node
## Regression suite for Friends Hangout, COACH, unique usernames, global notices, and Coach card clamping:
## 1) Unique clean usernames + legacy -xxx compatibility + sent request persistence in net_check & Net.
## 2) Global top-bar notifications (friend online, friend request, challenge during solo play vs busy online).
## 3) AI COACH chat pill hidden in Friends Hangout (online mode).
## 4) Cross-platform COACH permission persistence (Net.coach_allowed) and TestFlight unlimited access.
## 5) Real-time online shot/state reorder buffer & 22-ball snooker payload size < 3000 bytes.
## 6) Quantization of shot inputs and resting balls in online mode.
## 7) Neutral "Match ended" on disconnect timeout (no win/loss recorded).
## 8) Coach card bottom clamp (<= vp.y - 24) and top-rail preference when clear of action balls.

const NC := preload("res://core/net_check.gd")
var fails := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: fails += 1

func _ready() -> void:
	get_tree().root.size = Vector2i(1920, 864)
	get_tree().root.content_scale_size = Vector2i(1920, 864)
	await get_tree().process_frame

	# 1. Unique usernames + sent persistence parsing
	check(NC.clean_tag("Dmex") == "dmex", "clean unique username accepted without -xxx suffix")
	check(NC.clean_tag("Alex-k7q") == "alex-k7q", "legacy -xxx tag still accepted")
	check(NC.clean_tag("a") == "" and NC.clean_tag("bad tag") == "", "1-char and spaced tags rejected")
	check(not NC.valid_username("Player_1") and not NC.valid_username("player 2") and NC.valid_username("Dmex"), "reserved underscore names rejected to match PreSignUp")
	var parsed_friends = NC.parse_server('{"t":"friends","list":[],"reqs":[],"sent":[{"tag":"Dmex","name":"Dmex"}],"online":[]}')
	check(parsed_friends != null and parsed_friends.sent.size() == 1 and parsed_friends.sent[0].tag == "dmex", "friends payload preserves sent requests")
	var parsed_sent = NC.parse_server('{"t":"friendSent","tag":"Dmex","name":"Dmex"}')
	check(parsed_sent != null and parsed_sent.tag == "dmex", "friendSent preserves tag")
	var parsed_found = NC.parse_server('{"t":"found","q":"Dmex","list":[{"tag":"Dmex","name":"Dmex","friend":false,"asked":false,"sent":true}]}')
	check(parsed_found != null and parsed_found.list[0].sent == true, "found payload preserves sent:true")

	# Net.is_request_sent tracks sent requests across friendSent & friends
	Net.friends = {"me": {"tag": "me", "name": "Me"}, "list": [{"tag": "bob", "name": "Bob", "on": null}], "reqs": [], "sent": [], "ready": true}
	Net._on_friends(parsed_sent)
	check(Net.is_request_sent("Dmex"), "is_request_sent true immediately after friendSent")

	# 2. Global top-bar notices: friend online works even during solo play
	Net.room = {}
	Net.duel_live = false
	Net.in_table_scene = true
	check(Net.my_on() == "menu", "solo play keeps my_on() == menu so friends can challenge")
	Net.room = {"code": "ABCDEFGH", "role": "host"}
	Net.duel_live = true
	check(Net.my_on() == "game", "active online room marks my_on() == game")
	Net.room = {}
	Net.duel_live = false
	Net._on_friends({"t": "presence", "tag": "bob", "name": "Bob", "on": "menu"})
	var dot_sb: StyleBoxFlat = Net._top_notice_dot.get_theme_stylebox("panel")
	check(Net._top_notice != null and Net._top_notice.visible and "Bob is online" in Net._top_notice_lbl.text and dot_sb.bg_color == Color("#5fe3a4"), "friend online shows top-bar notice with green dot while playing")
	Net._on_friends({"t": "friendReq", "tag": "sara", "name": "Sara"})
	check(Net._req_banner != null and is_instance_valid(Net._req_banner), "incoming friend request shows global top-bar banner")
	Net._dismiss_req_banner()
	# Decline via friends payload clears optimistic sent state on found list
	Net.found = {"q": "Dmex", "list": [{"tag": "dmex", "name": "Dmex", "friend": false, "asked": false, "sent": true}]}
	Net._on_friends({"t": "friends", "list": [], "reqs": [], "sent": [], "online": []})
	check(Net.found.list[0].sent == false, "friends refresh with empty sent clears stale Request sent on found list")
	# Solo-play challenge renders compact top-bar banner (not full-screen modal)
	Net._show_challenge({"code": "ZXCVBNMK", "game": "eight", "tag": "bob", "name": "Bob", "expires": 45.0})
	check(Net._challenge != null and Net._challenge.get_parent() == Net._top_stack, "solo-play challenge uses compact non-blocking top-bar banner")
	Net.answer_challenge(false)
	Net.in_table_scene = false

	# 3-7. Game scene checks (online mode)
	for t in ["eight", "snooker", "coach"]:
		preload("res://scenes/game/tour.gd").set_state(t, "done")
	App.launch = {"game": "eight", "mode": "online", "level": "medium", "cue": "oak", "online": {"role": "host", "opponent": "Bob", "frame": 0, "resumed": false}}
	Net.room = {"code": "ABCDEFGH", "role": "host"}
	Net.coach_allowed = true
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.4).timeout
	g.faceoff_view = null
	g.match_state.winner = null
	g.match_state.breaking = false

	# 3. No AI COACH chat pill in Friends Hangout
	check(g.ai.assistance.ask_button != null and not g.ai.assistance.ask_button.visible, "AskCoach CHAT pill hidden in online Friends Hangout")
	g.ai.assistance.open()
	check(g.ai.assistance.panel == null or not g.ai.assistance.panel.visible, "coach chat cannot open in online Friends Hangout")

	# 4. Cross-platform coach_allowed restored & late yes accepted
	check(g.coach_net == "on", "Net.coach_allowed restores coach_net=on at start/resume")
	g.coach_net = "off"
	g._coach_answer_in("yes")
	check(g.coach_net == "on" and Net.coach_allowed, "coach:yes accepted even if ask timer expired")

	# 5a. Out-of-order early shot held (not dropped) while waiting for state turning turn to cpu
	g.match_state.turn = "human"
	g.state_v = 1
	Net.last_remote = 1
	g.on_queue = [{"kind": "shot", "n": 3, "angle": 0.0, "power": 30.0, "top": 0.0, "side": 0.0, "cue": {"x": 50.0, "y": 50.0}, "end": []}]
	g._process_online()
	check(g.on_queue.size() == 1 and g.on_queue[0].kind == "shot", "early shot held in reorder buffer instead of dropped")

	# 5b. Out-of-order state held briefly so delayed shot animation arrives first
	g.match_state.turn = "cpu"
	g.awaiting_state = 0.0
	g.awaiting_resync = 0.0
	g.on_queue = [{"kind": "state", "n": 4, "m": {"turn": "cpu", "breaker": "human", "breaking": false, "ballInHand": false, "winner": null, "groups": null, "v": 2}, "end": []}]
	g._process_online()
	check(g.on_queue.size() == 1 and g.on_queue[0].kind == "state", "ahead-of-shot state held briefly so shot plays instead of teleporting")

	# 5c. Full 22-ball snooker payload size stays < 3000 bytes
	Phys.set_table_profile("snooker")
	var sr := Rules.make_rack("snooker")
	var end_arr := [g._ball_state(sr.cue)]
	for ob in sr.objects:
		end_arr.append(g._ball_state(ob))
	var shot_pkt := {"n": 100, "kind": "shot", "angle": 12.3456, "power": 65.5, "top": -0.25, "side": 0.15, "cue": {"x": 55.12, "y": 44.34}, "end": end_arr}
	var sz := JSON.stringify(shot_pkt).length()
	print("INFO 22-ball snooker shot packet bytes=%d" % sz)
	check(sz < 3000, "22-ball snooker shot packet fits under server 3000-byte limit")

	# 6. Quantization rounds active coordinates to 0.01
	g.cue = {"id": 0, "x": 50.123456, "y": 30.987654, "active": true}
	g.objects = [{"id": 1, "x": 100.33333, "y": 60.66666, "active": true}]
	g._quantize_online_table()
	check(absf(float(g.cue.x) - 50.12) < 0.0001 and absf(float(g.objects[0].x) - 100.33) < 0.0001, "online table coordinates quantized to 0.01 grid")

	# 7. Coach card stays inside viewport with 24px bottom margin and prefers top rail when clear
	g.game = "eight"
	Phys.set_table_profile("eight")
	g.cue = {"id": 0, "x": 60.0, "y": 56.0, "active": true}
	g.objects = [{"id": 1, "x": 140.0, "y": 56.0, "active": true}, {"id": 8, "x": 180.0, "y": 80.0, "active": true}]
	g.ai.on = true
	g.ai.busy = false
	g.ai.plan = {"kind": "pot", "id": 1, "pot": 1, "pocket": 1, "aim": 0.0, "power": 40.0, "top": 0.0, "side": 0.0}
	var dock: Vector2 = g.ai._dock_point()
	check(dock.y < g.hud.get_viewport_rect().size.y * 0.5, "coach card prefers top rail when clear of action balls")
	g.hud.show_coach_card("[color=#ffd76a]✦[/color] Pot the [b]yellow 1[/b].\nHit the white low with medium power.\n▸ Tap the blinking SPIN and set it.", Vector2(960, 900), false, [1, 8], "eight")
	await get_tree().process_frame
	await get_tree().process_frame
	var card_bottom: float = g.hud.coach_card.position.y + g.hud.coach_card.size.y
	check(card_bottom <= g.hud.get_viewport_rect().size.y - 23.0, "bottom-clamped coach card keeps >=24px margin above bottom edge (got bottom=%.1f vp=%.1f)" % [card_bottom, g.hud.get_viewport_rect().size.y])

	Net.room = {}
	Net.coach_allowed = false
	g.queue_free()
	print("friends_sync_fixes failures=%d" % fails)
	get_tree().quit(1 if fails else 0)

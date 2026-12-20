extends Node
## Online protocol (local, no server): legitimate wins after a confirmed replay or a reconnect resync, reconnect
## messages, 9-ball push-out answers and snooker foul decisions sent by the other phone, and forged choices.
## Client checks only: this is not a server-side referee.
const NC := preload("res://core/net_check.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func _game(kind: String) -> Node:
	App.launch = {"game": kind, "mode": "practice", "level": "medium", "cue": "oak"}
	var g = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().process_frame
	g.mode = "online"
	g.online = {"role": "guest"}
	if g.rc_panel == null: g._build_reconnect_banner()   # built at start only for online games
	g.playing = false
	g.state_v = 3
	g.awaiting_state = 0.0
	g.awaiting_resync = 0.0
	g.local_verdict = null
	g.on_queue.clear()
	Net.last_remote = 0
	return g

## Their phone's snapshot: same match, their point of view (sides swapped).
func _theirs(g, changes: Dictionary, v: int) -> Dictionary:
	var m: Dictionary = NC.swap_sides(g.match_state.duplicate(true))
	m.merge(changes, true)
	m.v = v
	if m.get("foul") != null: m.foul = NC.encode_foul(m.foul)
	return {"m": m}

func _ready() -> void:
	App.OFFLINE = true
	# --- 1. legitimate win: our own replay of their shot agrees
	var g = await _game("eight")
	g.match_state.turn = "cpu"
	g.match_state.breaking = false
	g.awaiting_state = g._now() + 5.0
	g.local_verdict = {"winner": "cpu"}
	g._apply_state(_theirs(g, {"winner": "human", "turn": "human"}, 4))   # "human" on their phone = them
	check(g.match_state.get("winner") == "cpu" and g.state_v == 4, "their win is accepted when our replay agrees")
	g.queue_free()
	# --- 2. their win without our replay is refused; the same win after a reconnect resync is accepted
	g = await _game("eight")
	g.match_state.turn = "cpu"
	g.match_state.breaking = false
	g.awaiting_state = g._now() + 5.0
	g._apply_state(_theirs(g, {"winner": "human"}, 4))
	check(g.match_state.get("winner") == null, "unconfirmed win claim is refused")
	g._on_net({"t": "resumed", "here": true})
	check(g.awaiting_resync > g._now(), "reconnect (resumed, here) waits for a resync")
	check(g.match_state.get("winner") == null, "reconnect alone does not decide the frame")
	# only the reconnect resync may accept it now: our turn, no state awaited
	g.awaiting_state = 0.0
	g.match_state.turn = "human"
	g.local_verdict = {"winner": "cpu"}
	g._apply_state(_theirs(g, {"winner": "human"}, 5))
	check(g.match_state.get("winner") == "cpu", "after a reconnect, their resent confirmed win is accepted on our turn")
	g.match_state.turn = "cpu"   # their turn and a state expected: only the frame-over guard may refuse it
	g.awaiting_state = g._now() + 5.0
	g._apply_state(_theirs(g, {"winner": null, "turn": "cpu"}, 6))
	check(g.match_state.get("winner") == "cpu", "a late state never takes a shown win back")
	g.queue_free()
	# --- 2b. forfeit / decided while we were away
	# reconnect (backgrounded or relaunched): the held states come first, then their win; the win stands and says why
	g = await _game("eight")
	g.match_state.turn = "human"
	g.match_state.breaking = false
	g._on_net({"t": "resumed", "here": true})
	g._apply_state(_theirs(g, {"winner": null, "turn": "human"}, 4))   # held: they took our timed-out turn
	check(g.match_state.get("winner") == null and g.match_state.turn == "cpu", "a held state from the reconnect batch applies")
	g.awaiting_resync = g._now() + 10.0   # still rejoining (the held states come one at a time)
	g._apply_state(_theirs(g, {"winner": "human"}, 5))
	check(g.match_state.get("winner") == "cpu", "their win sent while we rejoin is accepted (no stuck game)")
	check("away" in str(g.match_state.get("message")), "the loss says it happened while we were away (no surprise result)")
	g.new_game("eight", "online")
	check(g.away_for == 0.0, "a new frame forgets the old outage")
	g.queue_free()
	# outside the rejoin window: an unconfirmed win needs a long outage, and a held non-win state keeps the outage
	g = await _game("eight")
	g.match_state.turn = "cpu"
	g.match_state.breaking = false
	g.awaiting_state = g._now() + 5.0
	g._apply_state(_theirs(g, {"winner": "human"}, 4))
	check(g.match_state.get("winner") == null, "no outage: an unconfirmed win claim is refused")
	g.away_for = 95.0
	g.awaiting_state = g._now() + 5.0
	g._apply_state(_theirs(g, {"winner": null, "turn": "human"}, 5))
	check(g.away_for == 95.0, "a held non-win state does not cancel the outage")
	g.awaiting_state = g._now() + 5.0
	g._apply_state(_theirs(g, {"winner": "human"}, 6))
	check(g.match_state.get("winner") == "cpu", "their forfeit win after our 95 s outage is accepted")
	g.queue_free()
	# --- 2c. disconnect timeout ends neutrally as "Match ended" (no win/loss awarded)
	g = await _game("eight")
	g.match_state.turn = "cpu"
	g.match_state.breaking = false
	g._end_disconnected_match()
	check(g.match_state.get("winner") == "aborted", "disconnect timeout ends neutrally as aborted (no win awarded)")
	check("match ended" in str(g.match_state.get("message", "")).to_lower(), "disconnect message says match ended")
	g.queue_free()
	# incoming aborted choice also ends neutrally
	g = await _game("eight")
	g.match_state.turn = "cpu"
	g.match_state.breaking = false
	g._on_net({"t": "move", "d": {"kind": "choice", "call": "aborted", "n": 2}})
	check(g.match_state.get("winner") == "aborted", "incoming aborted ends neutrally")
	g.queue_free()
	# play resumed: our own shot ends the outage window
	g = await _game("eight")
	g.match_state.turn = "human"
	g.match_state.breaking = false
	g.away_for = 95.0
	g._execute_shot()
	check(g.away_for == 0.0, "our own shot after the outage ends the forfeit window")
	g.queue_free()
	# --- 3. 9-ball push-out: their answer to our push
	g = await _game("nine")
	g.match_state.turn = "cpu"
	g.match_state.pushChoice = true
	g.match_state.pushPlayer = "human"
	g.on_queue.append({"kind": "choice", "call": "return", "n": 1})
	g._process_online()
	check(g.match_state.get("turn") == "human" and not g.match_state.get("pushChoice", false), "their 'return' after a push-out hands the shot back")
	g.match_state.turn = "cpu"
	g.match_state.pushChoice = true
	g.on_queue.append({"kind": "choice", "call": "play", "n": 2})
	g._process_online()
	check(g.match_state.get("turn") == "cpu" and not g.match_state.get("pushChoice", false), "their 'play' after a push-out keeps the table")
	g.queue_free()
	# --- 4. snooker foul decisions from the other phone
	g = await _game("snooker")
	Phys.set_table_profile("snooker")
	var rack: Dictionary = Rules.make_rack("snooker")
	g.cue = rack.cue
	g.objects = rack.objects
	g.match_state = Rules.create_match("hard", "snooker", "human")
	g.match_state.breaking = false
	g.match_state.turn = "cpu"
	g.match_state.foulChoice = true
	g.match_state.offender = "human"
	g.on_queue.append({"kind": "choice", "call": "return", "n": 1})
	g._process_online()
	check(g.match_state.get("turn") == "human" and not g.match_state.get("foulChoice", false), "their 'return' puts us (the offender) back in")
	g.match_state.turn = "cpu"
	g.match_state.foulChoice = true
	g.match_state.missSequence = 1
	g.before_objects = g.objects.duplicate(true)
	g.before_match = g.match_state.duplicate(true)
	g.before_match.turn = "human"   # the position before the miss: our shot again
	g.start_cue = g.cue.duplicate()
	var moved: Dictionary = g.objects[0]
	var home := Vector2(float(moved.x), float(moved.y))
	moved.x = float(moved.x) + 30.0   # the miss moved a ball
	g.on_queue.append({"kind": "choice", "call": "restore", "n": 2})
	g._process_online()
	var back_at := Vector2(float(g.objects[0].x), float(g.objects[0].y))
	check(back_at.distance_to(home) < 0.01, "their 'restore' puts the balls back where they were")
	check(g.match_state.get("turn") == "human" and not g.match_state.get("foulChoice", false) and int(g.match_state.get("missSequence", 0)) == 1, "their 'restore' gives us the shot again and keeps the miss count")
	# --- 5. forged or replayed choices change nothing
	g.match_state.turn = "cpu"   # their turn, so only the no-decision-pending guard can refuse it
	g.match_state.foulChoice = false
	g.match_state.pushChoice = false
	g.match_state.offender = "human"
	g.match_state.missSequence = 1
	g.on_queue.append({"kind": "choice", "call": "return", "n": 3})
	g._process_online()
	check(g.match_state.get("turn") == "cpu" and int(g.match_state.get("missSequence", 0)) == 1, "a decision with no foul pending is ignored")
	g.match_state.foulChoice = true   # their turn again: only the message-number guard can refuse the replay
	g.on_queue.append({"kind": "choice", "call": "return", "n": 2})
	g._process_online()
	check(g.match_state.get("foulChoice", false), "a replayed (old) message number is ignored")
	g.match_state.turn = "human"
	g.on_queue.append({"kind": "choice", "call": "return", "n": 9})
	g._process_online()
	check(g.match_state.get("foulChoice", false), "a decision on our turn is ignored")
	g.queue_free()
	await get_tree().process_frame
	print("online_protocol failures ", failures)
	get_tree().quit(1 if failures else 0)

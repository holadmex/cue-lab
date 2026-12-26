extends Node
## Usage statistics (tracking brief 25 Dec §2-3): the event dictionary, deduplication and privacy rules of
## core/metrics.gd, and the game's own trigger points on all four boards and every mode.
##   1. only dictionary events, parameters and values pass; names, room codes, emails, free text never do
##   2. once-keys: a frame, a lesson, a tournament, a product counts once, also after a restart (saved)
##   3. the plugin gets exactly what was accepted (a fake CueLabStore); Settings off calls the plugin's opt-out
##   4. purchases: a new one counts once; "already owned", a restore and a repeated callback never do
##   5. rewarded ads: earned and credited once per request, however many reports arrive (late ones too); a failed,
##      closed-early or offline reward sends nothing
##   6. real frames: eight, uk, nine, snooker x practice, cpu, tournament, watch, clear table: one start and one
##      end each, with board and mode (a lesson table: none, its BANK as mode lesson); a tournament entered once; the result card shown twice still one end; the first finished frame once;
##      a tournament ends once; BANK on twice in a frame is one event
##   7. online: a reconnection or resume of the same room and frame is the same frame; a forfeit is a loss, not a first finish
##   8. COACH: the frame's first plan is one advice event; the end carries how many plans were shown
var fails := 0

class FakeStore:
	signal store_event(kind: String, json: String)
	var events: Array = []
	var opt: Array = []
	var started := 0
	var st := {"configured": true, "enabled": true, "opted_out": false}
	var on := true   # collection on in the plugin (false: no consent yet, offline first launch, switched off)
	func metricsEvent(name: String, json: String) -> bool:
		if on:
			events.append([name, JSON.parse_string(json)])
		return on
	func metricsStatus() -> String:
		return JSON.stringify(st)
	func metricsOptOut(out: bool) -> void:
		opt.append(out)
		st.opted_out = out
	func metricsStart() -> void:
		started += 1

class LessonStub:
	var starting := true
	func active() -> bool:
		return true
	func stop(_say := "") -> void:
		pass

class FakeAds:
	var seq := 0
	var showing := false
	func showAd(_kind: String) -> bool:
		if showing:
			return false
		showing = true
		seq += 1
		return true
	func preloadAd(_kind: String) -> void:
		pass
	func adSeq() -> int:
		return seq
	func adBusy() -> bool:
		return showing

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func count(name: String, where := {}) -> int:
	var n := 0
	for e in Metrics.sent:
		if e[0] != name:
			continue
		var all := true
		for k in where:
			if e[1].get(k) != where[k]:
				all = false
		if all:
			n += 1
	return n

func reset() -> void:
	Metrics.sent.clear()
	Metrics.dropped.clear()
	Metrics._once.clear()
	Metrics._install.clear()
	Metrics._session.clear()
	Metrics._save()

func _ready() -> void:
	App.OFFLINE = true
	for w in ["eight", "coach", "snooker"]:
		preload("res://scenes/game/tour.gd").set_state(w, "done")
	App.character = "alex"
	reset()
	_dictionary()
	_once_keys()
	_plugin()
	_purchases()
	await _rewards()
	await _frames()
	_online()
	await _coach()
	reset()
	print("metrics_events: %s" % ("PASS" if fails == 0 else "%d FAILED" % fails))
	get_tree().quit(1 if fails else 0)

# ---------------------------------------------------------------- 1
func _dictionary() -> void:
	var R := func(n, p): return Metrics.refusal(n, p)
	check(R.call("cl_match_start", {"board": "eight", "mode": "cpu", "level": "hard"}) == "", "a match start passes")
	check(R.call("purchase", {"value": 1}) != "", "no hand-made purchase or revenue event (the automatic one is used)")
	check(R.call("cl_match_start", {"board": "eight", "mode": "cpu"}) != "", "a missing parameter is refused")
	check(R.call("cl_match_start", {"board": "eight", "mode": "cpu", "level": "hard", "name": "dmex"}) != "", "an extra parameter (a name) is refused")
	check(R.call("cl_match_start", {"board": "pool", "mode": "cpu", "level": "hard"}) != "", "a board outside the four is refused")
	check(R.call("cl_lesson_complete", {"board": "eight", "lesson": "Dmex-k7q"}) != "", "a username-like label is refused")
	check(R.call("cl_lesson_complete", {"board": "eight", "lesson": "a@b.co"}) != "", "an email is refused")
	check(R.call("cl_lesson_complete", {"board": "eight", "lesson": "why did coach say that"}) != "", "a COACH question (free text) is refused")
	check(R.call("cl_purchase_confirmed", {"product": "GPA.3312-5543-1123-44521"}) != "", "an order id or token is refused")
	check(R.call("cl_match_end", {"board": "eight", "mode": "cpu", "level": "hard", "result": "win", "coach": 5000}) != "", "a count above 1000 is refused")
	check(R.call("cl_match_end", {"board": "eight", "mode": "cpu", "level": "hard", "result": "win", "coach": 1.5}) != "", "a fraction is refused")
	check(R.call("cl_reward_earned", {"placement": "coach"}) == "", "a rewarded placement passes")
	# every dictionary label fits the plugin's own check (MetricsGate: [a-z0-9_]{1,36}, cl_ names)
	var ok_all := true
	for n in Metrics.EVENTS:
		ok_all = ok_all and n.begins_with("cl_") and Metrics._label_ok(n.substr(3))
		for k in Metrics.EVENTS[n]:
			var v = Metrics.EVENTS[n][k]
			if v is Array:
				for x in v:
					ok_all = ok_all and Metrics._label_ok(x)
	check(ok_all, "every event name and listed value fits the plugin's allowlist")
	var before := Metrics.sent.size()
	Metrics.log_event("cl_match_start", {"board": "eight", "mode": "cpu", "level": "hard", "room": "AB12CD"})
	check(Metrics.sent.size() == before and Metrics.dropped.size() > 0, "a refused event is not sent (room code)")

# ---------------------------------------------------------------- 2
func _once_keys() -> void:
	reset()
	Metrics.lesson_done("eight:draw")
	Metrics.lesson_done("eight:draw")
	Metrics.tournament_entry("t1", "eight", "hard")
	Metrics.tournament_entry("t1", "eight", "hard")
	Metrics.tournament_entry("t2", "uk", "medium")
	check(count("cl_lesson_complete") == 1, "a lesson finished twice counts once")
	check(count("cl_tournament_entry") == 2, "each tournament counts once (%d)" % count("cl_tournament_entry"))
	# a restart: the saved once-list is read back, so nothing counts again
	Metrics._once.clear()
	Metrics._install.clear()
	Metrics._load()
	Metrics.lesson_done("eight:draw")
	Metrics.tournament_entry("t1", "eight", "hard")
	check(count("cl_lesson_complete") == 1 and count("cl_tournament_entry") == 2, "after a restart the same lesson and tournament do not count again")
	reset()
	Metrics.match_end("c1", "eight", "clear", "none", "cleared", 0)
	check(count("cl_match_end") == 1 and count("cl_first_match_complete") == 0, "a Clear Table pot is not the first completed match")
	check(Metrics.is_install_key("tour_in:t9") and Metrics.is_install_key("tour_out:t9"), "a tournament's keys are kept for good (a long tournament is not entered twice)")
	# every real lesson id (lessons.gd: "<board>:<key>") counts once, under its own key (review O65-2)
	reset()
	var L: Dictionary = preload("res://scenes/game/lessons.gd").LESSONS
	for pg in ["eight", "snooker"]:
		for key in L:
			Metrics.lesson_done(pg + ":" + key)
			Metrics.lesson_done(pg + ":" + key)
	var named := true
	for key in L:
		named = named and count("cl_lesson_complete", {"board": "eight", "lesson": key}) == 1 and count("cl_lesson_complete", {"board": "snooker", "lesson": key}) == 1
	check(named and count("cl_lesson_complete") == 2 * L.size(), "each lesson on each board counts once, named by its key (%d of %d)" % [count("cl_lesson_complete"), 2 * L.size()])
	check(FileAccess.get_file_as_string("res://scenes/game/lessons.gd").contains("Metrics.lesson_done(str(ln.id))"), "lessons.gd reports a finished lesson by its id")
	# install-level keys are never pushed out by many frames (review O65-3)
	reset()
	Metrics.match_end("f0", "eight", "cpu", "easy", "win", 0)
	Metrics.lesson_done("eight:draw")
	check(count("cl_first_match_complete") == 1 and count("cl_lesson_complete") == 1, "first match and a lesson sent")
	for i in Metrics.ONCE_KEEP + 50:
		Metrics.match_start("many%d" % i, "eight", "cpu", "easy")
	Metrics.sent.clear()   # (the test log keeps only the newest 200 events)
	Metrics.match_end("f1", "eight", "cpu", "easy", "win", 0)
	Metrics.lesson_done("eight:draw")
	Metrics._load()
	Metrics.lesson_done("eight:draw")
	check(count("cl_match_end") == 1 and count("cl_first_match_complete") == 0, "the first finished frame stays counted after %d later frames" % (Metrics.ONCE_KEEP + 50))
	check(count("cl_lesson_complete") == 0, "a lesson stays counted after many frames and a restart")

# ---------------------------------------------------------------- 3
func _plugin() -> void:
	reset()
	var keep = Metrics.native
	var f := FakeStore.new()
	Metrics.native = f
	Metrics.refresh_status()
	check(Metrics.available() and Metrics.sharing(), "a configured build: the Settings switch is offered, on")
	Metrics.match_start("k1", "snooker", "cpu", "hard")
	Metrics.match_start("k1", "snooker", "cpu", "hard")
	check(f.events.size() == 1 and f.events[0][0] == "cl_match_start" and f.events[0][1] == {"board": "snooker", "mode": "cpu", "level": "hard"}, "the plugin gets the accepted event once, as JSON (%s)" % [f.events])
	Metrics.log_event("cl_x", {})
	check(f.events.size() == 1, "a refused event never reaches the plugin")
	Metrics.set_sharing(false)
	check(f.opt == [true] and not Metrics.sharing(), "Settings off: the plugin's opt-out is called (it stops collection and clears the data)")
	Metrics.set_sharing(true)
	check(f.opt == [true, false] and Metrics.sharing(), "Settings on again")
	Metrics._on_native("referrer", JSON.stringify({"source": "youtube", "medium": "organic_social", "campaign": "cue_lab_profile", "how": "play"}))
	check(Metrics.acquisition.get("source") == "youtube" and Metrics.acquisition.get("campaign") == "cue_lab_profile", "the install source reaches the game as labels")
	Metrics._on_native("referrer", JSON.stringify({"source": "Evil Site", "medium": "x", "campaign": "john smith", "how": "play"}))
	check(Metrics.acquisition.get("source") == "none" and Metrics.acquisition.get("campaign") == "none", "a malformed label from the plugin is not kept")
	# collection off when the first frame ends (no consent yet, offline first launch): the first match is sent the
	# next time a frame ends with collection on, once (review O65-4)
	reset()
	f.events.clear()
	f.on = false
	Metrics.match_end("off1", "uk", "cpu", "easy", "win", 0)
	Metrics.purchase_confirmed("ai_coach")
	f.on = true
	Metrics.match_end("on1", "nine", "cpu", "easy", "loss", 0)
	Metrics.match_end("on2", "nine", "cpu", "easy", "loss", 0)
	Metrics.purchase_confirmed("ai_coach")
	Metrics.purchase_confirmed("ai_coach")
	var firsts := f.events.filter(func(e): return e[0] == "cl_first_match_complete")
	var buys := f.events.filter(func(e): return e[0] == "cl_purchase_confirmed")
	check(firsts.size() == 1 and firsts[0][1].board == "nine", "first match while collection was off: sent once, when collection is on (%s)" % [firsts])
	check(buys.size() == 1, "a purchase while collection was off: sent once, later (%d)" % buys.size())
	Metrics.native = keep
	Metrics.refresh_status()
	check(not Metrics.available(), "no plugin (editor, tests, iPhone): no Settings switch")

# ---------------------------------------------------------------- 4
func _purchases() -> void:
	reset()
	Shop._on_purchase({"id": "ai_coach", "state": "ok"})
	Shop._on_purchase({"id": "ai_coach", "state": "ok"})   # the same callback again (a retry, a reconnection)
	Shop._on_purchase({"id": "remove_ads", "state": "owned"})   # already owned / restored
	Shop._on_purchase({"id": "bank_guide", "state": "pending"})
	Shop._on_purchase({"id": "tcp", "state": "cancel"})
	check(count("cl_purchase_confirmed") == 1 and count("cl_purchase_confirmed", {"product": "ai_coach"}) == 1, "one new purchase counts once; owned, pending, cancelled and repeats do not (%d)" % count("cl_purchase_confirmed"))
	Shop._set_owned(["ai_coach", "remove_ads"])   # a restore
	check(count("cl_purchase_confirmed") == 1, "a restore sends nothing")

# ---------------------------------------------------------------- 5
func _rewards() -> void:
	reset()
	var keep_native = Shop.native
	var keep_enabled: bool = Shop.enabled
	var keep_wallet: Dictionary = Shop.wallet.duplicate(true)
	App.OFFLINE = false
	Shop.enabled = true
	var fake := FakeAds.new()
	Shop.native = fake
	var got := [0]
	var ev := func(kind: String, seq: int, result: String): Shop._on_native(kind, JSON.stringify({"kind": "rewarded", "seq": seq, "result": result}))
	# A: watched, then duplicate reports
	Shop.rewarded_ad(func(): got[0] += 1, func(_m): pass, Callable(), "coach")
	var a := fake.seq
	ev.call("ad_shown", a, "shown")
	ev.call("ad_earned", a, "earned")
	fake.showing = false
	ev.call("ad_finished", a, "earned")
	ev.call("ad_earned", a, "earned")
	ev.call("ad_finished", a, "earned")
	check(got[0] == 1 and count("cl_reward_earned", {"placement": "coach"}) == 1 and count("cl_reward_credited", {"placement": "coach"}) == 1, "a watched ad: earned and credited once, duplicate reports nothing more (%d / %d)" % [count("cl_reward_earned"), count("cl_reward_credited")])
	# A2: the grant gives nothing (the game was left while the ad played: it returns false): earned, not credited
	Shop.rewarded_ad(func(): return false, func(_m): pass, Callable(), "declined")
	var a2 := fake.seq
	ev.call("ad_shown", a2, "shown")
	ev.call("ad_earned", a2, "earned")
	fake.showing = false
	ev.call("ad_finished", a2, "earned")
	check(count("cl_reward_earned", {"placement": "declined"}) == 1 and count("cl_reward_credited", {"placement": "declined"}) == 0, "a reward the game could not give: earned, not credited")
	var cs := FileAccess.get_file_as_string("res://scenes/game/coach_ai.gd")
	check(cs.contains("return false   # the ad ended after the game was left"), "COACH's ad reward says when it gave nothing")
	# B: closed early -> nothing; then its late "earned" pays once and counts once
	Shop.rewarded_ad(func(): got[0] += 1, func(_m): pass, Callable(), "carbon")
	var b := fake.seq
	ev.call("ad_shown", b, "shown")
	fake.showing = false
	ev.call("ad_finished", b, "closed")
	check(count("cl_reward_earned", {"placement": "carbon"}) == 0, "closed early: no reward event")
	ev.call("ad_earned", b, "earned")
	ev.call("ad_earned", b, "earned")
	check(count("cl_reward_credited", {"placement": "carbon"}) == 1 and got[0] == 2, "a late reward after the close: counted once when paid (%d)" % count("cl_reward_credited", {"placement": "carbon"}))
	# C: failed -> nothing
	Shop.rewarded_ad(func(): got[0] += 1, func(_m): pass, func(): pass, "lesson")
	var c := fake.seq
	fake.showing = false
	ev.call("ad_finished", c, "failed")
	check(count("cl_reward_earned", {"placement": "lesson"}) == 0, "a failed ad: no reward event")
	# offline (no ad, the reward given anyway): not an ad reward
	App.OFFLINE = true
	Shop.rewarded_ad(func(): got[0] += 1, func(_m): pass, Callable(), "winner")
	check(count("cl_reward_earned", {"placement": "winner"}) == 0, "offline (no ad shown): no reward event")
	Shop.native = keep_native
	Shop.enabled = keep_enabled
	Shop.wallet = keep_wallet
	await get_tree().process_frame

# ---------------------------------------------------------------- 6
func _frame(g: Node, board: String, play_mode: String, level: String, winner: String, prep := Callable()) -> void:
	if prep.is_valid():
		prep.call()
	g.new_game(board, play_mode, level, "human")
	await get_tree().process_frame
	if g.modal != null:
		g._close_modal()
	g.match_state.winner = winner
	g._show_result()
	g._show_result()   # the result card asked for twice (a reconnection's "_ended" after the shot's own)
	await get_tree().process_frame
	if g._result_popup != null and is_instance_valid(g._result_popup) and g._result_popup.has_method("queue_free"):
		pass

func _frames() -> void:
	reset()
	App.launch = {"game": "eight", "mode": "practice", "level": "medium", "cue": "oak"}
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.8).timeout
	reset()   # the scene's own opening frame is not part of the count below
	var boards := ["eight", "uk", "nine", "snooker"]
	for b in boards:
		App.launch = {"game": b, "mode": "practice", "level": "medium", "cue": "oak"}
		await _frame(g, b, "practice", "", "human")
		await _frame(g, b, "cpu", "hard", "cpu")
		App.progress.tournament = Progress.new_tournament(b, "medium", "You", "alex")
		App.progress.tournament.status = "playing"   # the menu's Play on the bracket
		var tid: String = App.progress.tournament.id
		App.launch = {"game": b, "mode": "cpu", "level": "medium", "cue": "oak", "tournament": {"id": tid, "round": 0, "opponent": App.progress.tournament.players[1]}}
		await _frame(g, b, "cpu", "medium", "cpu")
		App.launch = {"game": b, "mode": "cpu", "level": "hard", "cue": "oak"}
		g.watching = true
		await _frame(g, b, "cpu", "hard", "cpu")
		g.watching = false
	for b in boards:
		for m in ["practice", "cpu", "tournament", "watch"]:
			var s := count("cl_match_start", {"board": b, "mode": m})
			var e := count("cl_match_end", {"board": b, "mode": m})
			check(s == 1 and e == 1, "%s %s: one start and one end (%d / %d)" % [b, m, s, e])
		check(count("cl_tournament_end", {"board": b, "outcome": "eliminated"}) == 1, "%s tournament: the loss ends it once" % b)
		check(count("cl_tournament_entry", {"board": b, "level": "medium"}) == 1, "%s tournament: entered once, when its first round is racked (%d)" % [b, count("cl_tournament_entry", {"board": b})])
	check(count("cl_match_start") == count("cl_match_end"), "every frame start has its end (%d / %d)" % [count("cl_match_start"), count("cl_match_end")])
	check(count("cl_match_end", {"board": "eight", "mode": "practice", "result": "cleared"}) == 1, "practice cleared is said as cleared")
	check(count("cl_match_end", {"board": "uk", "mode": "cpu", "result": "loss", "level": "hard"}) == 1, "a lost Quick Play frame: loss, its level")
	check(count("cl_match_end", {"board": "snooker", "mode": "watch", "result": "over", "level": "none"}) == 1, "Watch: over, no level (no player result, the player is not playing)")
	check(count("cl_first_match_complete") == 1 and count("cl_first_match_complete", {"board": "eight", "mode": "practice"}) == 1, "the first finished frame counts once, the first one (%d)" % count("cl_first_match_complete"))
	# BANK on (twice) in a Quick Play frame: one event
	App.launch = {"game": "nine", "mode": "cpu", "level": "hard", "cue": "oak"}
	g.new_game("nine", "cpu", "hard", "human")
	await get_tree().process_frame
	g.hud.bank_toggled.emit(true)
	g.hud.bank_toggled.emit(false)
	g.hud.bank_toggled.emit(true)
	check(count("cl_bank_use", {"board": "nine", "mode": "cpu"}) == 1, "BANK switched on twice in a frame: one event (%d)" % count("cl_bank_use"))
	# clear table and a lesson
	App.launch = {"game": "empty", "mode": "practice", "level": "medium", "cue": "oak"}
	await _frame(g, "empty", "practice", "", "human")
	check(count("cl_match_start", {"board": "eight", "mode": "clear"}) == 1, "Clear Table: its own mode, on the 8-ball table")
	var keep_lessons = g.lessons
	g.lessons = LessonStub.new()   # a lesson calling new_game (lessons.starting), as lessons.gd does
	await _frame(g, "snooker", "practice", "", "aborted")
	g.lessons = keep_lessons
	check(count("cl_match_start", {"mode": "lesson"}) == 0 and count("cl_match_end", {"mode": "lesson"}) == 0, "a lesson table is not a match (no start without an end; lessons have their own event)")
	App.open_lessons = true   # Practice opened for the lesson picker from the menu
	await _frame(g, "eight", "practice", "", "aborted")
	App.open_lessons = false
	check(count("cl_match_start", {"mode": "practice", "board": "eight"}) == 1, "the table behind the lesson picker is not a frame either")
	g.lessons = LessonStub.new()
	g.new_game("snooker", "practice", "", "human")
	await get_tree().process_frame
	g.hud.bank_toggled.emit(true)
	g.lessons = keep_lessons
	check(count("cl_bank_use", {"board": "snooker", "mode": "lesson"}) == 1, "BANK in a lesson still counts, as mode lesson")
	# leaving before the result: the frame still ends (aborted), a tournament ends with the player out
	App.launch = {"game": "uk", "mode": "practice", "level": "medium", "cue": "oak"}
	g.new_game("uk", "practice", "", "human")
	await get_tree().process_frame
	g._leave_metrics()
	g._leave_metrics()
	check(count("cl_match_end", {"board": "uk", "mode": "practice", "result": "aborted"}) == 1, "a practice frame left: one end, aborted")
	App.progress.tournament = Progress.new_tournament("nine", "hard", "You", "alex")
	App.progress.tournament.status = "playing"
	var ltid: String = App.progress.tournament.id
	App.launch = {"game": "nine", "mode": "cpu", "level": "hard", "cue": "oak", "tournament": {"id": ltid, "round": 0, "opponent": App.progress.tournament.players[1]}}
	g.new_game("nine", "cpu", "hard", "human")
	await get_tree().process_frame
	if g.modal != null:
		g._close_modal()
	g._leave_metrics()
	check(count("cl_match_end", {"board": "nine", "mode": "tournament", "result": "aborted"}) == 1 and count("cl_tournament_end", {"board": "nine", "outcome": "eliminated", "level": "hard"}) == 1, "a tournament left mid-round: the frame ends aborted and the tournament ends, player out")
	App.progress.tournament = null
	var gs := FileAccess.get_file_as_string("res://scenes/game/game.gd")
	check(gs.count("_leave_metrics()") >= 3, "both ways out of a frame (straight back, and Leave in the popup) report it")
	var ab := gs.substr(gs.find("func _show_online_aborted"), 200)
	check(ab.contains("_metrics_end()"), "an online frame ended by a lost connection ends as aborted")
	# events never carry anything beyond their dictionary
	var clean := true
	for e in Metrics.sent:
		clean = clean and Metrics.refusal(e[0], e[1]) == ""
	check(clean, "every event sent fits the dictionary (%d events)" % Metrics.sent.size())
	g.queue_free()
	await get_tree().process_frame

# ---------------------------------------------------------------- 7
func _online() -> void:
	reset()
	var g = load("res://scenes/game/game.gd").new()
	g.mode = "online"
	g.game = "uk"
	g.online = {"frame": 2}
	var keep_room = Net.room
	Net.room = {"code": "AB12CD"}
	g.activity_id = "a1"
	g._metrics_start(false)
	g.activity_id = "a2"   # the frame resumed after a drop: a new activity, the same room and frame
	g._metrics_start(false)
	check(count("cl_match_start", {"board": "uk", "mode": "online"}) == 1, "an online frame resumed after a reconnection is one frame")
	check(not JSON.stringify(Metrics._once).contains("AB12CD") and not JSON.stringify(Metrics.sent).contains("AB12CD"), "the room code is in no event and not in the saved once-list")
	g.online = {"frame": 3}
	g._metrics_start(false)
	check(count("cl_match_start", {"board": "uk", "mode": "online"}) == 2, "the next frame of the same room is a new frame")
	# a voluntary forfeit after one stroke: a loss, but not the first finished match (recheck 26 Dec §5)
	g.shots = 1
	g._leave_metrics()
	check(count("cl_match_end", {"board": "uk", "mode": "online", "result": "loss", "ended": "forfeit"}) == 1, "an online frame left after a stroke: a loss, marked as a forfeit")
	check(count("cl_first_match_complete") == 0 and not Metrics._install.has("first_match"), "a forfeit is not the first finished match, and leaves it to come")
	g.online = {"frame": 4}
	g._metrics_start(false)
	g.match_state = {"winner": "cpu"}
	g._metrics_end()
	check(count("cl_match_end", {"board": "uk", "mode": "online", "result": "loss", "ended": "played"}) == 1 and count("cl_first_match_complete", {"board": "uk", "mode": "online"}) == 1, "the next frame played to its result is the first finished match")
	# the other side of a forfeit: the friend left mid-frame, so this player wins, by forfeit (second review F67-7)
	reset()
	g.online = {"frame": 5}
	g._metrics_start(false)
	g.match_state = {"winner": "human"}
	g._metrics_end("", "forfeit")   # what the room's end with a winner sends before the result card
	g._metrics_end()                # the result card's own end: the frame has ended once already
	check(count("cl_match_end", {"board": "uk", "mode": "online", "result": "win", "ended": "forfeit"}) == 1 and count("cl_match_end") == 1, "a frame won because the friend left: one end, a win by forfeit")
	check(count("cl_first_match_complete") == 0, "a win by forfeit is not the first finished match")
	var gsrc: String = load("res://scenes/game/game.gd").source_code
	var ended_at := gsrc.find('"_ended":')
	var ended_src := gsrc.substr(ended_at, gsrc.find("func _online_tick") - ended_at)
	check(ended_src.find('_metrics_end("", "forfeit")') != -1 and ended_src.find('_metrics_end("", "forfeit")') < ended_src.find("_show_result()"), "the room's end with a winner ends the frame as a forfeit before its result card")
	var rs := gsrc.find("if by_forfeit:\n\t\t\t_metrics_end(\"\", \"forfeit\")")
	check(rs != -1 and rs < gsrc.find("_show_result.call_deferred()", rs), "a frame that went to the friend while we were away ends as a forfeit")
	Net.room = keep_room
	g.free()

# ---------------------------------------------------------------- 8
func _coach() -> void:
	reset()
	App.launch = {"game": "eight", "mode": "cpu", "level": "hard", "cue": "oak"}
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.8).timeout
	g.new_game("eight", "cpu", "hard", "human")
	await get_tree().process_frame
	if g.modal != null:
		g._close_modal()
	var m: Dictionary = g.match_state
	m.turn = "human"
	m.breaking = false
	m.ballInHand = false
	m.placement = null
	g.ai.credits = 99
	g.ai.set_on(true)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 60000 and (g.ai.busy or g.ai.plan == null):
		await get_tree().process_frame
	g.ai.show()
	g.ai.show()
	check(count("cl_coach_advice", {"board": "eight", "mode": "cpu"}) == 1, "COACH's first plan of the frame: one advice event (%d)" % count("cl_coach_advice"))
	var shown_before: int = g._coach_shown
	g.ai._metrics_plan = null
	g.demo = true   # the walkthrough's COACH demo
	g.ai.show()
	g.demo = false
	check(g._coach_shown == shown_before, "the walkthrough's COACH demo is not advice given")
	g.ai._metrics_plan = g.ai.plan
	m.winner = "human"
	g._show_result()
	var ends: Array = Metrics.sent.filter(func(e): return e[0] == "cl_match_end")
	check(ends.size() == 1 and int(ends[0][1].coach) >= 1 and ends[0][1].result == "win", "the frame's end carries the plans shown (%s)" % [ends])
	g.new_game("eight", "cpu", "hard", "human")
	await get_tree().process_frame
	check(g.ai._metrics_plan == null, "a new frame: COACH's first plan counts again")
	g.queue_free()
	await get_tree().process_frame

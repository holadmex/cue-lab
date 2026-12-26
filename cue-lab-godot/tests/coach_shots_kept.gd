extends Node
## Owner 26 Dec 2026: the COACH shots a player has in an online frame (earned by an ad, a free shot) are kept when the
## app is closed and reopened into the same frame, like the BANK / TCP passes; a new frame or another room starts at 0.
const CoachAI := preload("res://scenes/game/coach_ai.gd")
var fails := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: fails += 1

func _game(resumed: bool) -> Node3D:
	App.launch = {"game": "eight", "mode": "online", "level": "medium", "cue": "oak", "online": {"role": "host", "opponent": "Bob", "frame": 0, "resumed": resumed}}
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.4).timeout
	g.faceoff_view = null
	g.match_state.winner = null
	g.match_state.breaking = false
	g.match_state.turn = "human"
	return g

func _ready() -> void:
	for t in ["eight", "snooker", "coach"]:
		preload("res://scenes/game/tour.gd").set_state(t, "done")
	# COACH shots are counted only without a COACH purchase or Pro: CI runs every test in one user folder, and an
	# earlier test (metrics_events) saves an ai_coach purchase there, so this test sets its own shop state
	var keep_shop := [Shop.enabled, Shop.purchases.duplicate(), Shop.grants.duplicate()]
	Shop.enabled = true
	Shop.purchases = []
	Shop.grants = {}
	check(not CoachAI.unlimited(), "setup: no COACH purchase and no Pro (COACH shots are counted)")
	Net.room = {"code": "ABCDEFGH", "role": "host"}
	Net.coach_allowed = true
	Net.frame_coach = 0
	var g := await _game(false)
	check(g.ai.credits == 0 and Net.frame_coach == 0, "a new online frame starts with no COACH shots")
	g.ai.add_credits(3)   # what a rewarded ad gives
	check(g.ai.credits == 3 and Net.frame_coach == 3 and int(Net._saved().get("coach_shots", -1)) == 3, "an ad's 3 COACH shots are saved with the room")
	# one coached shot uses one
	g.ai.on = true
	g.ai.plan = {"aim": 0.0, "kind": "pot"}
	g.ai.plan_for = g.ai.key()
	g.ai.shot_taken()
	check(g.ai.credits == 2 and int(Net._saved().get("coach_shots", -1)) == 2, "a coached shot uses one, saved (%d, saved %s)" % [g.ai.credits, Net._saved().get("coach_shots")])
	g.queue_free()
	await get_tree().process_frame

	# the app closed and reopened: a fresh process, the same room and frame resumed
	Net.frame_coach = 0
	Net.restore_frame_extras(Net._saved(), "ABCDEFGH")
	check(Net.frame_coach == 2, "reopened into the same room: its COACH shots come back (%d)" % Net.frame_coach)
	var g2 := await _game(true)
	check(g2.ai.credits == 2, "and the resumed frame has them (%d)" % g2.ai.credits)
	Net.restore_frame_extras(Net._saved(), "ZZZZZZZZ")
	check(Net.frame_coach == 0, "another room's saved shots are not carried over")
	Net.frame_coach = 2
	# a new frame of the same room: COACH shots are per frame
	g2._start_rematch()
	await get_tree().process_frame
	check(g2.ai.credits == 0 and Net.frame_coach == 0, "a new frame starts again at 0 (%d, %d)" % [g2.ai.credits, Net.frame_coach])
	# the frame's result came while a COACH ad played: its reward must not save the finished frame again, or the
	# next app start would reconnect to it (second review F67-8)
	Net.duel_live = true
	g2.ai.add_credits(1)
	check(int(Net._saved().get("coach_shots", -1)) == 1, "during the frame a reward is saved")
	Net.finish_soon()
	g2.ai.add_credits(3)
	check(Net._saved().is_empty(), "a reward that lands after the frame's result does not save the finished frame again")
	g2.queue_free()
	Net.end_online()
	check(Net.frame_coach == 0 and Net._saved().is_empty(), "leaving the room forgets them")
	Shop.enabled = keep_shop[0]
	Shop.purchases = keep_shop[1]
	Shop.grants = keep_shop[2]
	print("COACH_SHOTS_KEPT %s (%d failures)" % ["OK" if fails == 0 else "FAILED", fails])
	get_tree().quit(1 if fails > 0 else 0)

extends Node
## The player closes the COACH card with its x (owner 2026-12-23: "cancel, minimize is not necessary"). A real tap
## on the x hides the card and does not move the aim; the guide on the table stays; a new look at the same table
## (green / gold, the fine plan) keeps it closed; the next shot's plan opens it again. The x is in the card's top right
## corner like a dialog's, and the "COACH is thinking" card has none (owner 2026-12-24).
##   godot --headless --path cue-lab-godot res://tests/coach_card_close.tscn
var fails := 0
func check(cond: bool, msg: String) -> void:
	print(("PASS " if cond else "FAIL ") + msg)
	if not cond:
		fails += 1

func _tap(at: Vector2) -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = at
		e.global_position = at
		get_viewport().push_input(e)
		await get_tree().process_frame

func _ready() -> void:
	App.OFFLINE = true
	for t in ["eight", "snooker", "coach"]:
		preload("res://scenes/game/tour.gd").set_state(t, "done")
	get_tree().root.size = Vector2i(1920, 864)
	get_tree().root.content_scale_size = Vector2i(1920, 864)
	await get_tree().process_frame
	App.character = "alex"   # a first match opens the character pick over the table
	App.launch = {"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"}
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.6).timeout
	if g.faceoff_view != null and is_instance_valid(g.faceoff_view):
		g.faceoff_view.queue_free()   # the match's "You VS ..." intro covers the screen for its first seconds
	g.faceoff_view = null
	await get_tree().process_frame
	g.match_state.turn = "human"
	g.match_state.breaking = false
	g.match_state.ballInHand = false
	var plan := {"kind": "pot", "id": 3, "pot": 3, "cut": 10.0, "aim": 0.0, "tol": .2, "top": 0.0, "side": 0.0, "power": 40.0}
	g.ai.credits = 99   # a coached shot uses one: the run is about the card, not the allowance
	g.ai.on = true
	g.ai.busy = false
	g.ai.plan = plan
	g.ai.plan_for = g.ai.key()   # the plan is this table's: no replan reopens the card behind the test (review R55X-4)
	g.ai.show()
	await get_tree().process_frame
	await get_tree().process_frame
	var hud = g.hud
	check(hud.coach_card.visible and "Pot the" in hud.coach_text.text and hud.coach_close_btn.is_visible_in_tree() and hud.coach_close_btn.text == "×",
		"the card shows the plan with an x")
	var b: Rect2 = hud.coach_close_btn.get_global_rect()
	check(hud.coach_card.get_global_rect().encloses(b), "the x sits inside the card")
	var cr: Rect2 = hud.coach_card.get_global_rect()
	check(b.position.y - cr.position.y <= 12.0 and cr.end.x - b.end.x <= 12.0 and b.get_center().y < cr.get_center().y - 4.0,
		"the x sits in the card's top right corner (x %s in card %s; owner 2026-12-24)" % [b, cr])
	check(b.size.x >= 36.0 and b.size.y >= 36.0, "the x is a finger's size (%s)" % b.size)
	var mm := InputEventMouseMotion.new()
	mm.position = b.get_center()
	mm.global_position = b.get_center()
	get_viewport().push_input(mm)
	await get_tree().process_frame
	check(get_viewport().gui_get_hovered_control() == hud.coach_close_btn, "nothing covers the x")
	var angle0: float = g.angle
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = b.get_center()
	press.global_position = b.get_center()
	get_viewport().push_input(press)
	await get_tree().process_frame
	check(g.drag == null, "pressing the x starts no aim drag (%s)" % g.drag)
	var up := press.duplicate()
	up.pressed = false
	get_viewport().push_input(up)
	await get_tree().process_frame
	await get_tree().process_frame
	check(hud.coach_card_closed and not hud.coach_card.visible, "a tap on the x closes the card")
	check(absf(g.angle - angle0) < 1e-6, "the tap on the x does not move the aim (%.3f -> %.3f)" % [angle0, g.angle])
	check(g.ai.on and g.ai.plan != null, "COACH stays on with its plan (the guide on the table stays)")
	g.ai.show()   # the same table looked at again: green / gold or the fine plan arriving
	hud.hold_coach_card(true)
	hud.hold_coach_card(false)   # a lesson card opened and closed over it
	await get_tree().process_frame
	check(not hud.coach_card.visible, "the closed card stays closed for this shot")
	g.ai.request()   # the same shot, the white put down or a ball moved: still closed
	g.ai._stop()
	g.ai.job += 1
	g.ai.busy = false
	g.ai.plan = plan
	g.ai.show()
	await get_tree().process_frame
	check(not hud.coach_card.visible, "a replan of the same shot keeps it closed")
	g.ai.shot_taken()   # the shot is played: the next one gets a new plan
	g.ai.request()
	g.ai._stop()
	g.ai.job += 1
	g.ai.busy = false
	g.ai.plan = plan.merged({"id": 5, "pot": 5}, true)
	g.ai.show()
	await get_tree().process_frame
	check(not hud.coach_card_closed and hud.coach_card.visible and "5" in hud.coach_text.text, "the next shot's plan opens the card again (%s)" % hud.coach_text.text.substr(0, 60))
	# while COACH is still thinking there is nothing to close (owner 2026-12-24: "take out the x in coach is thinking")
	g.ai.shot_taken()
	g.ai.busy = true
	g.ai.plan = null
	g.ai.show()
	await get_tree().process_frame
	check(hud.coach_card.visible and "thinking" in hud.coach_text.text and not hud.coach_close_btn.is_visible_in_tree(), "the thinking card has no x (%s)" % hud.coach_text.text.substr(0, 40))
	await get_tree().process_frame
	var tr: Rect2 = hud.coach_text.get_global_rect()
	var tc: Rect2 = hud.coach_card.get_global_rect()
	check(tc.end.x - tr.end.x >= 16.0 and absf((tr.position.x - tc.position.x) - (tc.end.x - tr.end.x)) <= 4.0,
		"without the x the thinking card's text keeps the card's margin on both sides (left %.0f, right %.0f; second review F57-3)" % [tr.position.x - tc.position.x, tc.end.x - tr.end.x])
	g.ai.busy = false
	g.ai.plan = plan
	g.ai.show()
	await get_tree().process_frame
	check(hud.coach_close_btn.is_visible_in_tree(), "the plan's card has its x again")
	print("COACH_CARD_CLOSE OK" if fails == 0 else "COACH_CARD_CLOSE FAIL %d" % fails)
	get_tree().quit(1 if fails else 0)

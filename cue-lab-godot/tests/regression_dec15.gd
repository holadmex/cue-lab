extends Node
class FinishProbe:
	extends RefCounted
	var px := 1.0
	var rings := 0
	func ring(_at, _radius, _width, _colour) -> void:
		rings += 1
var failures := 0
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
func _ready() -> void:
	App.OFFLINE = true
	App.unlock_all = false
	var p := Progress.fresh()
	for i in 4: Progress.record(p, str(i), true, true, false, 20000)
	Progress.record(p, "eligible1", true, true, true, 20000)
	check(Progress.carbon_pending(p) == 0, "four Beginner wins cannot count toward eligible reward")
	for i in 4: Progress.record(p, "eligible" + str(i + 2), true, true, true, 20000)
	check(Progress.carbon_pending(p) == 1, "five consecutive eligible wins earn reward")
	check(Progress.clean(p).eligibleWins == 5, "eligible counter survives reload")
	var kb = preload("res://core/coach_knowledge.gd")
	check(not "reliable offline answer" in kb.answer("Fouls", "eight"), "visible Fouls topic answers")
	App.launch = {"game":"empty", "mode":"practice", "level":"medium", "cue":"oak"}
	var g = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().process_frame
	g.mode = "cpu"
	g.match_state.breaking = false
	g.match_state.turn = "human"
	g.clock_turn = "human"
	g.clock_left = 30.0
	g.dirty = false
	g.full_due = 0
	g._process(.1)
	check(absf(g.clock_left - 29.9) < .001, "clock consumes real elapsed time at low frame rate")
	g._sync_hud()
	check(g.hud.bank_button.visible and g.hud.coach_button.visible, "BANK remains accessible alongside COACH")
	g.mode = "online"
	g.state_v = 3
	g.awaiting_state = 0
	g.awaiting_resync = 0
	g.local_verdict = null
	var forged: Dictionary = g.match_state.duplicate(true)
	forged.turn = "human"
	forged.winner = "human"
	forged.v = 4
	g._apply_state({"m": forged})
	check(g.match_state.get("winner") == null and g.state_v == 3, "newer version cannot forge opponent win")
	g._apply_state({"m":{"turn":"cpu", "v":4}})
	check(g.match_state.has("breaking") and g.state_v == 3, "incomplete remote snapshot cannot erase referee fields")
	g.mode = "practice"
	g.game = "snooker"
	Phys.set_table_profile("snooker")
	var rack: Dictionary = Rules.make_rack("snooker")
	g.cue = rack.cue
	g.objects = rack.objects
	g.match_state = Rules.create_match("hard", "snooker", "human")
	var opening: Dictionary = Guide.aim_hit_at(g.cue, g._break_angle(), g.objects, null)
	check(opening.get("hit") != null and int(opening.hit.id) in Rules.legal_targets(g.match_state, g.objects), "snooker opening aim contacts a red before a colour")
	var marks := FinishProbe.new()
	g.power = 0.0
	g.last_full = {"finish_key":g._full_key(), "end":[g.cue.duplicate()]}
	g._draw_live_finish(marks, opening, null)
	check(marks.rings == 0, "no finish ring before the pull (the full-power preview is a pace nobody chose, round 49)")
	g.power = 40.0
	g.last_full = {"finish_key":g._full_key(), "end":[g.cue.duplicate()]}
	g._draw_live_finish(marks, opening, null)
	check(marks.rings == 1, "shared live finish draws the current prediction")
	g.angle += 1.0
	g._draw_live_finish(marks, opening, null)
	check(marks.rings == 1, "shared live finish rejects stale aim prediction")
	g.queue_free()
	await get_tree().process_frame
	print("regression_dec15 failures ", failures)
	get_tree().quit(1 if failures else 0)

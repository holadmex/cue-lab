extends Node
## The COACH card never sits on a ball the player is on (owner 2026-12-24, phone: the card covered the yellow 1 beside
## the safety on the 6). The card's spot weighed the player's other balls like the opponent's (-1.2, less than a
## pocket); now they count more than a pocket and only the plan's own balls count more. A scan of 280 random tables at
## the phone's size: the card was on one of the player's balls in 36 before, none now. Two of those tables.
##   godot --headless --path cue-lab-godot res://tests/coach_card_own_balls.tscn
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

const TABLES := [
	{"cue": {"active": true, "id": 0, "x": 211.300231933594, "y": 13.9837236404419}, "objects": [{"active": true, "id": 1, "x": 47.6401023864746, "y": 4.07584857940674}, {"active": true, "id": 2, "x": 98.9008407592773, "y": 105.671661376953}, {"active": true, "id": 3, "x": 145.378845214844, "y": 10.2634296417236}, {"active": true, "id": 9, "x": 96.69482421875, "y": 61.3049774169922}, {"active": true, "id": 10, "x": 35.5669364929199, "y": 72.3401184082031}, {"active": true, "id": 11, "x": 21.3324584960938, "y": 23.4808139801025}, {"active": true, "id": 8, "x": 99.2553253173828, "y": 69.2470245361328}]},
	{"cue": {"active": true, "id": 0, "x": 85.7217102050781, "y": 12.5042390823364}, "objects": [{"active": true, "id": 1, "x": 175.671310424805, "y": 6.09302711486816}, {"active": true, "id": 2, "x": 34.824592590332, "y": 5.8543381690979}, {"active": true, "id": 3, "x": 140.421310424805, "y": 29.9255599975586}, {"active": true, "id": 9, "x": 29.8994331359863, "y": 50.5639839172363}, {"active": true, "id": 10, "x": 49.3432312011719, "y": 14.3624420166016}, {"active": true, "id": 11, "x": 75.2913513183594, "y": 64.7490692138672}, {"active": true, "id": 8, "x": 210.823623657227, "y": 14.2066440582275}]},
]

func _ready() -> void:
	App.OFFLINE = true
	for t in ["eight", "snooker", "coach", "uk"]:
		preload("res://scenes/game/tour.gd").set_state(t, "done")
	App.character = "alex"
	get_tree().root.size = Vector2i(2340, 1080)
	get_tree().root.content_scale_size = Vector2i(2340, 1080)
	App.launch = {"game": "eight", "mode": "cpu", "level": "hard", "cue": "oak"}
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.8).timeout
	if g.faceoff_view != null and is_instance_valid(g.faceoff_view):
		g.faceoff_view.queue_free()
	g.faceoff_view = null
	g.thinking = false
	var R: float = Phys.R
	for i in TABLES.size():
		var T: Dictionary = TABLES[i]
		g.cue = T.cue.duplicate()
		g.objects = T.objects.duplicate(true)
		var m: Dictionary = g.match_state
		m.breaking = false; m.ballInHand = false; m.placement = null; m.turn = "human"; m.groups = {"human": "solids", "cpu": "stripes"}
		g.free_table = false
		g._place_balls()
		var tgt: Dictionary = g.objects[2]   # a safety on the 3
		var aim := rad_to_deg(atan2(tgt.y - g.cue.y, tgt.x - g.cue.x))
		var plan := {"kind": "safety", "id": 3, "aim": aim, "power": 30.0, "top": 0.0, "side": 0.0, "opp": .6, "tol": .5}
		g.ai.credits = 99; g.ai.on = true; g.ai.busy = false; g.ai.plan = plan; g.ai.plan_for = g.ai.key()
		g.ai._dock_last = -1
		g.angle = aim
		g.ai.show()
		await get_tree().process_frame
		await get_tree().process_frame
		var cr: Rect2 = g.hud.coach_card.get_global_rect()
		var under := []
		for o in g.objects:
			if int(o.id) in [1, 2, 3]:
				if cr.grow(4).has_point(g.cam.unproject_position(Vector3(o.x, R, o.y))):
					under.append(o.id)
		check(g.hud.coach_card.visible and under.is_empty(), "table %d: the card (%s) covers none of the player's balls (under it: %s)" % [i + 1, cr, under])
	print("COACH_CARD_OWN_BALLS OK" if fails == 0 else "COACH_CARD_OWN_BALLS FAIL %d" % fails)
	get_tree().quit(1 if fails else 0)

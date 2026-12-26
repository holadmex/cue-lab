extends Node
## Round 50 (owner 2026-12-23: "coach should be aware when your opponent fouls and you have ball in hand so he can
## guide with the ball in hand advantage"). With ball in hand and the white still where the turn began, COACH says
## where to put it (a PLACE WHITE HERE ring) and plans the shot from there; once the player puts the white on the
## ring COACH plans the same pot from it; a white the player placed elsewhere is coached from where it is; no
## ring without ball in hand. And the "2" COACH showed stays preferred for the rest of the visit. Prints COACH_HAND OK.
var fails := 0
var g: Node3D
func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func _plan() -> Variant:
	g.ai.request()
	var t0 := Time.get_ticks_msec()
	while (g.ai.busy or g.ai.plan == null or g.ai._polish != null) and Time.get_ticks_msec() - t0 < 30000:
		await get_tree().process_frame
	return g.ai.plan

func _ready() -> void:
	App.OFFLINE = true
	App.launch = {"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"}
	g = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.8).timeout
	if g.faceoff_view != null and g.faceoff_view.has_method("finish"):
		g.faceoff_view.finish()
	await get_tree().create_timer(0.3).timeout
	g.set_process(false)
	var R: float = Phys.R
	# the white tucked behind the 8 in a corner (a foul just put it there), three balls of the player's out in the open
	g.objects = [{"id": 3, "x": 150.0, "y": 40.0, "active": true}, {"id": 5, "x": 200.0, "y": 85.0, "active": true},
		{"id": 6, "x": 90.0, "y": 70.0, "active": true}, {"id": 8, "x": 12.0, "y": 12.0, "active": true}, {"id": 12, "x": 60.0, "y": 25.0, "active": true}]
	g.cue = {"id": 0, "x": 6.0, "y": 4.5, "active": true}
	var m: Dictionary = g.match_state
	m.breaking = false
	m.ballInHand = true
	m.placement = null
	m.turn = "human"
	m.groups = {"human": "solids", "cpu": "stripes"}
	m.winner = null
	g.shots = 7
	g.ai.credits = 3
	g.ai.on = true
	var p = await _plan()
	check(p != null and p.get("place") != null, "ball in hand: COACH says where to put the white (%s)" % [p.get("place") if p != null else null])
	if p != null and p.get("place") != null:
		await _placed(p, m)
	await _ring_only_for_pots(m)
	await _keep_route(m)
	print("COACH_HAND %s (%d failures)" % ["OK" if fails == 0 else "FAILED", fails])
	get_tree().quit(1 if fails > 0 else 0)

func _placed(p: Dictionary, m: Dictionary) -> void:
	var R: float = Phys.R
	var at := Vector2(float(p.place.x), float(p.place.y))
	var clear: bool = g._active().all(func(b): return Vector2(float(b.x), float(b.y)).distance_to(at) >= 2 * R)
	check(clear and at.x > R and at.x < Phys.W - R and at.y > R and at.y < Phys.H - R, "the spot is on the cloth and clear of every ball")
	check(p.kind == "pot" and int(p.pot) in [3, 5, 6] and Vector2(float(p.from.x), float(p.from.y)).distance_to(at) < 0.01, "the shot is a pot on one of the player's balls, planned from that spot (%s ball %s)" % [p.kind, p.get("pot")])
	check(not g.ai.status().aim, "no green from where the white is now: the shot is from the ring")
	g._redraw_guide()
	await get_tree().process_frame
	var lp = g.ai.get("last_place")
	check(lp != null and Vector2(lp[0], lp[1]).distance_to(at) < 0.01, "the PLACE WHITE HERE ring is drawn at the spot")
	check("ring" in g.hud.coach_text.text, "the card says to put the white on the ring first (%s)" % g.hud.coach_text.text.replace("\n", " / "))
	# dragging the white towards the ring: the ring stays up, no replan until it is put down (first review R50-1)
	g.drag = "cue"
	g.cue = {"id": 0, "x": at.x - 20.0, "y": at.y, "active": true}
	g.ai.sync(5000.0)
	g.ai.sync(5001.0)
	check(g.ai.plan != null and g.ai.plan.get("place") != null and not g.ai.busy, "while the white is dragged the ring stays up (no replan mid-drag)")
	g.drag = null
	# a shot played from the old spot (the ring ignored) uses no COACH shot (R50-2)
	g.cue = {"id": 0, "x": 6.0, "y": 4.5, "active": true}
	g.ai.plan_for = g.ai.key()
	var cr0: int = g.ai.credits
	g.ai.shot_taken()
	check(g.ai.credits == cr0, "a shot taken without putting the white on the ring uses no COACH shot (%d -> %d)" % [cr0, g.ai.credits])
	g.ai.on = true
	p = await _plan()
	var pot0: int = int(p.pot)
	# the player puts the white on the ring: the same pot, from there, with nothing more to place
	g.cue = {"id": 0, "x": at.x, "y": at.y, "active": true}
	var p2 = await _plan()
	check(p2 != null and p2.get("place") == null and p2.kind == "pot" and int(p2.pot) == pot0, "on the ring: COACH coaches the pot from there (%s ball %s)" % [p2.kind if p2 != null else null, p2.get("pot") if p2 != null else null])
	g.angle = float(p2.aim)
	check(g.ai.status() != null and g.ai.status().aim, "on the ring: COACH's line is green")
	# a white the player placed somewhere else: coached from there, no ring
	g.cue = {"id": 0, "x": 120.0, "y": 60.0, "active": true}
	var p3 = await _plan()
	check(p3 != null and p3.get("place") == null, "a white the player placed elsewhere is coached where it is")
	# no ball in hand: never a ring
	m.ballInHand = false
	g.shots = 8
	g.cue = {"id": 0, "x": 6.0, "y": 4.5, "active": true}
	var p4 = await _plan()
	check(p4 != null and p4.get("place") == null, "no ball in hand: no PLACE WHITE HERE")

## Scattered tables with ball in hand: a ring is only ever shown with a pot to play from it (second review R50-1:
## only the first spot was tried, so the card could say "put the white on the ring" then "No easy pot").
func _ring_only_for_pots(m: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var bad := 0
	var rings := 0
	for i in 6:
		var objs := []
		for id in [1, 2, 4, 8, 9, 10, 13]:
			objs.append({"id": id, "x": rng.randf_range(12.0, Phys.W - 12.0), "y": rng.randf_range(12.0, Phys.H - 12.0), "active": true})
		g.objects = objs
		g.shots = 20 + i
		m.ballInHand = true
		m.turn = "human"
		g.cue = {"id": 0, "x": rng.randf_range(12.0, Phys.W - 12.0), "y": rng.randf_range(12.0, Phys.H - 12.0), "active": true}
		g.ai._hand_from.seq = -1
		var pr = await _plan()
		if pr != null and pr.get("place") != null:
			rings += 1
			if pr.kind != "pot":
				bad += 1
	check(bad == 0, "scattered tables: every ring comes with a pot from it (%d rings, %d without a pot)" % [rings, bad])
	m.ballInHand = true

func _keep_route(m: Dictionary) -> void:
	m.ballInHand = false
	# Keeping to the plan shown (owner 2026-12-23: after the COACH uses it recommended a different route): the "2"
	# shown stays preferred when COACH is switched off and on again, or after a shot played without it, in the
	# same visit; a new visit plans afresh.
	# a new frame at the same shot count, the white elsewhere: still a ring (R50-3)
	m.ballInHand = true
	m.turn = "cpu"
	g.ai.sync(6000.0)
	m.turn = "human"
	g.ai._hand_from = {"seq": g.shots, "x": 150.0, "y": 70.0}   # last frame's ball in hand at this count
	m.turn = "cpu"
	g.ai.sync(6001.0)
	m.turn = "human"
	g.cue = {"id": 0, "x": 6.0, "y": 4.5, "active": true}
	g.ai.sync(6002.0)
	check(g.ai._place_for(m) != null, "ball in hand in a new frame at the same shot count still gets its ring")
	m.ballInHand = false
	# snooker: a red up the table still gets a spot in the D (R50-6)
	var CP: Script = load("res://core/coach_place.gd")
	Phys.set_table_profile("snooker")
	var sm := {"game": "snooker", "turn": "human", "phase": "red", "ballInHand": true}
	var sr: Array = [{"id": 1, "x": 200.0, "y": Phys.H / 2 + 6.0, "active": true}, {"id": 7, "x": 330.0, "y": Phys.H / 2, "active": true}]
	var ss: Array = CP.spots(sr, sm, 1) if CP.has_method("spots") else []
	check(ss.size() == 1 and Rules.in_d(ss[0]), "snooker: a red up the table gets a spot in the D (%s)" % [ss])
	Phys.set_table_profile("eight")
	g.ai.on = true
	g.ai._shown_route = [3, 5]
	g.ai._shown_seq = g.shots
	# the shown 1 (the 3) went in; the shown 2 (the 5) is still up
	g.objects = [{"id": 5, "x": 200.0, "y": 85.0, "active": true}, {"id": 6, "x": 90.0, "y": 70.0, "active": true}, {"id": 8, "x": 12.0, "y": 12.0, "active": true}]
	g.cue = {"id": 0, "x": 120.0, "y": 60.0, "active": true}
	check(int(g.ai._state().get("prefer", -1)) == 5, "the shown 2 is preferred on the next shot")
	g.ai.set_on(false)
	g.ai.sync(1000.0)
	g.ai.on = true
	check(int(g.ai._state().get("prefer", -1)) == 5, "switched off and on again, the shown 2 is still preferred")
	g.ai.on = false
	g.shots += 1   # one shot played without COACH (shot_taken runs for it too: first review R50-4)
	g.ai.shot_taken()
	g.ai.on = true
	check(int(g.ai._state().get("prefer", -1)) == 5, "after a shot without COACH in the same visit, still preferred")
	g.ai.on = false
	m.turn = "cpu"
	g.ai.sync(1001.0)
	m.turn = "human"
	g.ai.on = true
	check(not g.ai._state().has("prefer"), "a new visit plans afresh")
	# a new game starts with no kept "2" (second review R50-4)
	g.ai._shown_route = [3, 5]
	g.ai._shown_seq = 0
	g.new_game("eight", "practice")
	await get_tree().create_timer(0.3).timeout
	check(g.ai._shown_route.is_empty(), "a new game keeps no route from the last one")
	# Practice: a ball moved by hand after a coached pot drops the promised "2" (recheck 26 Dec §4)
	g.objects = [{"id": 5, "x": 200.0, "y": 85.0, "active": true}, {"id": 6, "x": 30.0, "y": 20.0, "active": true}]
	g.cue = {"id": 0, "x": 20.0, "y": 90.0, "active": true}
	g.ai._shown_route = [3, 5]
	g.ai._shown_seq = g.shots
	g.match_state.ballInHand = false
	g.match_state.turn = "human"
	g.match_state.winner = null
	g.ai.on = true
	var before := int(g.ai._state().get("prefer", -1))
	g.drag = g.objects[0]
	var mv := InputEventMouseMotion.new()
	mv.position = get_viewport().get_visible_rect().size / 2
	g._unhandled_input(mv)
	var moved: bool = absf(float(g.objects[0].x) - 200.0) > 1.0 or absf(float(g.objects[0].y) - 85.0) > 1.0
	g.drag = null
	check(before == 5 and moved and g.ai._shown_route.is_empty() and not g.ai._state().has("prefer"),
		"Practice: a ball dragged by hand after the pot drops the promised 2 (before %d, moved %s)" % [before, moved])

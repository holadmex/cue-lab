extends RefCounted
## What a leave really is when a ball is in the way (review 25 Dec §5): "partial" when part of a target is blocked but
## the next pot still goes in (the planner's stroke played through the referee keeps the turn), "hook" when no legal
## next pot comes, "open" when nothing is in the way. Used by gameplay_dec15 and checked by hook_partial.

static func kind(_planner, game: String, cue: Dictionary, objects: Array, m: Dictionary) -> String:
	if not Rules.blocked(cue, objects, Rules.legal_targets(m, objects)):
		return "open"
	var mover: String = m.turn
	# a planner whose every roll is 0 (planner is ignored: first review R63-1, its random rolls made the verdict
	# flaky): no deliberate miss, no accuracy miss, always its best stroke, so a miss here is the leave's
	var follow: Dictionary = await Planner.new(func(): return 0.0).computer_shot({"game": game, "cue": cue.duplicate(), "objects": objects.duplicate(true)}, m.duplicate(true).merged({"watch": true}, true))
	var st := {"game": game, "cue": follow.get("cue", cue), "objects": objects}
	var r: Dictionary = Phys.simulate(st.merged(follow, true).merged({"record": false}, true))
	var n: Dictionary = Rules.resolve_shot(m.duplicate(true), objects, r)
	var potted: bool = r.events.any(func(ev): return ev.type == "pot" and int(ev.ball) != 0)
	var goes_on: bool = potted and not n.get("foul") and (n.get("winner") == mover or (n.get("winner") == null and n.turn == mover))
	return "partial" if goes_on else "hook"

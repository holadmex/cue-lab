extends Node
## Face-offs until the rest are recorded (user 2026-12-17): the computer opponent always has a recorded face-off with
## the player's character (Quick Play, Watch, every tournament opponent you meet), and Friends Hangout (online)
## shows no face-off. Prints FACEOFF_SCOPE OK.
const FO := preload("res://core/faceoff.gd")
const AV := preload("res://core/avatars.gd")
var fails := 0

func ok(cond: bool, what: String) -> void:
	print(("PASS " if cond else "FAIL ") + what)
	if not cond:
		fails += 1

func _ready() -> void:
	App.OFFLINE = true   # no clip downloads from this test (App.set_character prefetches)
	# 1. Quick Play: every pick for every character and outfit has a recorded face-off (and never the same person)
	for outfit in ["pool", "snooker"]:
		for c in FO.CHARS:
			var bad := []
			for k in 300:
				var o: Dictionary = AV.pick_opponent("You", c, outfit)
				var oc: String = FO.opponent_char(str(o.name), null)
				if oc == c or not FO.has_clip(c, oc, outfit):
					bad.append(str(o.name))
			ok(bad.is_empty(), "quick play %s, %s: every opponent has a recorded face-off (%s)" % [outfit, c, str(bad.slice(0, 3))])
	# without the outfit the old pick is unchanged: some opponents of Marcus in snooker have no face-off yet
	var any_unrec := false
	for k in 300:
		if not FO.has_clip("marcus", FO.opponent_char(str(AV.pick_opponent("You", "marcus").name), null), "snooker"):
			any_unrec = true
	ok(any_unrec, "without an outfit the pick is the old one (the filter is what keeps it to recorded face-offs)")
	# 2. tournaments: you win every round; each opponent you meet has a recorded face-off
	for game in ["eight", "snooker"]:
		for c in FO.CHARS:
			var bad := []
			for k in 40:
				var p: Dictionary = Progress.fresh()
				var t: Dictionary = Progress.new_tournament(game, "medium", "You", c)
				p.tournament = t
				for r in 3:
					var opp := str(t.players[1])
					if not FO.has_clip(c, FO.opponent_char(opp, null), FO.outfit_of(game)):
						bad.append("%s r%d" % [opp, r])
					t.status = "playing"
					Progress.finish_round(p, true)
					# the app is closed and opened again between rounds: the save keeps the character (review R25-F1)
					p = Progress.clean(JSON.parse_string(JSON.stringify(Progress.for_saving(p))))
					if not (p.get("tournament") is Dictionary):
						break
					t = p.tournament
			ok(bad.is_empty(), "tournament %s, %s: every opponent you meet has a recorded face-off (%s)" % [game, c, str(bad.slice(0, 3))])
	# an older saved tournament (no character in it) still plays by coin
	var old: Dictionary = Progress.new_tournament("eight", "medium", "You", "alex")
	old.erase("character")
	old.status = "playing"
	var po: Dictionary = Progress.fresh()
	po.tournament = old
	ok(Progress.finish_round(po, true) and old.players.size() == 4, "a tournament saved before this still goes on")
	# a tournament without a character (saved by the release before this, or made before the first pick), and one
	# whose player changes character halfway: each round's launch seats a recorded opponent (review R25-S1..S3)
	var kept0 := _keep_saves()
	for case in [["", "marcus", "marcus"], ["alex", "alex", "marcus"]]:
		var bad := []
		for k in 40:
			var p: Dictionary = Progress.fresh()
			var t: Dictionary = Progress.new_tournament("snooker", "medium", "You", null if case[0] == "" else case[0])
			if case[0] == "":
				t.erase("character")
			p.tournament = t
			App.progress = p
			for r in 3:
				App.character = case[1] if r == 0 else case[2]
				var launch: Dictionary = App.round_launch(t)
				var opp := str(launch.tournament.opponent)
				# once a round is played the field is what it is: a recorded opponent is seated whenever one is left
				var any_rec: bool = t.players.slice(1).any(func(n): return FO.has_clip(App.character, FO.opponent_char(str(n), null), "snooker"))
				if opp != str(t.players[1]) or (any_rec and not FO.has_clip(App.character, FO.opponent_char(opp, null), "snooker")):
					bad.append("%s r%d" % [opp, r])
				if case[0] == "" and not any_rec:
					bad.append("none left r%d" % r)   # a tournament seeded at its start for my character always has one
				Progress.finish_round(p, true)
				p = Progress.clean(JSON.parse_string(JSON.stringify(Progress.for_saving(p))))
				if not (p.get("tournament") is Dictionary):
					break
				t = p.tournament
				App.progress = p
				# the next opponent the bracket shows is already seated (finish_round), before the next launch
				var left_rec: bool = t.players.slice(1).any(func(n): return FO.has_clip(App.character, FO.opponent_char(str(n), null), "snooker"))
				if t.status == "ready" and left_rec and not FO.has_clip(App.character, FO.opponent_char(str(t.players[1]), null), "snooker"):
					bad.append("shown %s r%d" % [str(t.players[1]), r + 1])
		ok(bad.is_empty(), "tournament %s: every round's opponent has a recorded face-off with the character played (%s)" % ["without a character" if case[0] == "" else "with a character change", str(bad.slice(0, 3))])
	# the next pair has no recorded face-off with Marcus (snooker): when the round ends, a recorded winner from the far
	# half is seated in front of me, so the bracket shows the opponent I will play (Sofia and Victor: none; Amara: yes)
	var pf: Dictionary = Progress.fresh()
	var tf: Dictionary = {"id": "t-fixed", "game": "snooker", "level": "medium", "round": 0, "players": ["You", "Alex", "Sofia", "Victor", "Amara", "Claire", "George", "Arthur"],
		"entrants": ["You", "Alex", "Sofia", "Victor", "Amara", "Claire", "George", "Arthur"], "history": [], "status": "playing", "finalAdHandled": false, "character": "marcus"}
	pf.tournament = tf
	Progress.finish_round(pf, true)
	ok(str(tf.players[1]) == "Amara", "after a round, a recorded opponent is seated next when the next pair has none (%s)" % str(tf.players))
	# a bracket already seeded for my character stays as it is (the opponent shown is the one played)
	var steady := true
	for c2 in FO.CHARS:
		for k in 10:
			var ts: Dictionary = Progress.new_tournament("snooker", "medium", "You", c2)
			var before: Array = ts.players.duplicate()
			Progress.seat_recorded(ts, c2)
			if ts.players != before:
				steady = false
	ok(steady, "a bracket already seeded for my character is not changed")
	# the app opened with a tournament waiting: its next opponent is seated for my character
	var tw: Dictionary = Progress.new_tournament("snooker", "medium", "You", null)
	tw.erase("character")
	App.progress = Progress.fresh()
	App.progress.tournament = tw
	App.character = "david"
	App.seat_tournament()
	ok(FO.has_clip("david", FO.opponent_char(str(tw.players[1]), null), "snooker") and tw.get("character") == "david", "a tournament waiting at launch: the next opponent is seated for my character (%s)" % str(tw.players[1]))
	# changing character in Profile seats the waiting tournament for the new one
	var tc: Dictionary = Progress.new_tournament("snooker", "medium", "You", "alex")
	App.progress = Progress.fresh()
	App.progress.tournament = tc
	App.character = "alex"
	App.set_character("sofia")
	ok(FO.has_clip("sofia", FO.opponent_char(str(tc.players[1]), null), "snooker") and tc.get("character") == "sofia", "a character changed in Profile: the waiting tournament's opponent is seated for it (%s)" % str(tc.players[1]))
	App.progress = Progress.fresh()
	App.character = ""
	_put_back(kept0)
	# every recorded clip of a character is downloaded ahead (review R25-F3): Marcus meets David and Leo in pool now
	var pl: Array = FO.prefetch_list("marcus")
	var all_rec := true
	for outfit in ["pool", "snooker"]:
		for c2 in FO.CHARS:
			if FO.has_clip("marcus", c2, outfit) and not (str(FO.clip("marcus", c2, outfit).src) in pl):
				all_rec = false
	ok(all_rec and pl.any(func(s): return "fo2-marcus-leo-pool" in s) and pl.any(func(s): return "fo2-marcus-david-pool" in s), "every recorded face-off of Marcus is downloaded ahead (%d clips)" % pl.size())
	# 3. Friends Hangout: no face-off; a Quick Play still has one
	var kept := _keep_saves()
	App.OFFLINE = true
	App.character = "alex"
	App.launch = {"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"}
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(1.0).timeout
	if g.faceoff_view != null and g.faceoff_view.has_method("finish"):
		g.faceoff_view.finish()
	await get_tree().create_timer(0.3).timeout
	g.faceoff_view = null
	g.mode = "cpu"
	g.no_intro = false
	g._face_off()
	var qp := false
	for k in 30:
		await get_tree().process_frame
		if g.faceoff_view != null:
			qp = true
	ok(qp, "quick play: the face-off plays")
	if g.faceoff_view != null and g.faceoff_view.has_method("finish"):
		g.faceoff_view.finish()
	await get_tree().create_timer(0.5).timeout
	g.faceoff_view = null
	g.mode = "online"
	var seq0: int = Net.seq
	g._face_off()
	ok(Net.seq - seq0 == FO.char_messages(App.character).size() + 1, "friends hangout: my character and the push rule are still sent (%d messages)" % (Net.seq - seq0))
	g.mode = "cpu"   # the table was not set up for online: the rest of the check runs as the match it starts
	var seen := g.faceoff_view != null
	for k in 90:
		await get_tree().process_frame
		if g.faceoff_view != null:
			seen = true
	ok(not seen, "friends hangout: no face-off, the match starts")
	# the game passes the outfit: Marcus in snooker (only Alex and Amara recorded) always meets one of them
	App.character = "marcus"
	g.no_intro = true
	var met := []
	for k in 12:
		g.new_game("snooker", "cpu", "medium", "human")
		await get_tree().process_frame
		met.append(FO.opponent_char(str(g.opponent.name), null))
	# a tournament started before the first pick: the character picked is kept and this round's opponent has a
	# recorded face-off with it (review R25-F2, S1)
	var tbad := []
	for k in 20:
		var tn: Dictionary = Progress.new_tournament("snooker", "medium", "You", null)
		tn.erase("character")
		App.progress.tournament = tn
		g.tour = {"id": tn.id, "round": 0, "opponent": tn.players[1]}
		g.opponent = {"name": str(tn.players[1]), "avatar": "p2"}
		g._character_picked("marcus")
		if str(App.progress.tournament.get("character", "")) != "marcus" or str(g.opponent.name) != str(tn.players[1]) or str(g.tour.opponent) != str(tn.players[1]) or not FO.has_clip("marcus", FO.opponent_char(str(g.opponent.name), null), "snooker"):
			tbad.append(str(g.opponent.name))
	ok(tbad.is_empty(), "a tournament started before the pick: the character is kept and the opponent has a recorded face-off (%s)" % str(tbad.slice(0, 3)))
	g.tour = null
	App.progress.tournament = null
	# Watch: the player's own character is not in the match, so the computer players are not narrowed by it
	g.watching = true
	var wm := []
	for k in 30:
		g.new_game("snooker", "cpu", "medium", "human")
		await get_tree().process_frame
		wm.append(FO.opponent_char(str(g.opponent.name), null))
	g.watching = false
	ok(wm.any(func(c): return not FO.has_clip("marcus", c, "snooker")), "watch: the players are not limited by your own character (%s)" % str(wm.slice(0, 6)))
	g.no_intro = false
	ok(met.all(func(c): return FO.has_clip("marcus", c, "snooker")), "a snooker game as Marcus: the computer is always a recorded face-off (%s)" % str(met))
	g.mode = "cpu"
	g.queue_free()
	await get_tree().process_frame
	_put_back(kept)
	print("FACEOFF_SCOPE " + ("OK" if fails == 0 else "FAILED (%d)" % fails))
	get_tree().quit(1 if fails else 0)

func _keep_saves() -> Dictionary:
	var out := {}
	for path in ["user://progress.json", "user://profile.cfg"]:
		out[path] = FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else null
	return out

func _put_back(kept: Dictionary) -> void:
	for path in kept:
		if kept[path] == null:
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		else:
			var f := FileAccess.open(path, FileAccess.WRITE)
			f.store_buffer(kept[path])
			f.close()

extends Node
## Two-process online test against the real Cue Lab server (run twice, role=host and role=guest, each with its own
## XDG_DATA_HOME so each has its own account). Host and guest add each other, host challenges, guest accepts, they
## play shots in turn, and every settled table is logged so the two logs can be compared. Then the host leaves
## (the guest must win "left the game") and both delete their test accounts.
## args: role=host|guest dir=<shared folder> shots=N
var role := "host"
var dir := ""
var shots := 6
var g = null
var log_lines := []
var phone_tag := ""   # bot mode: befriend and play this tag (a phone)

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv[0] == "role": role = kv[1]
		if kv[0] == "dir": dir = kv[1]
		if kv[0] == "shots": shots = kv[1].to_int()
		if kv[0] == "tag": phone_tag = kv[1]
	# survive scene changes: live under the root, with a placeholder as the current scene
	var keep := Node.new()
	keep.name = "Keep"
	get_tree().root.add_child.call_deferred(keep)
	await get_tree().process_frame
	reparent(get_tree().root)
	get_tree().current_scene = keep
	_run()

func say(t: String) -> void:
	print("DUO[%s] %s" % [role, t])
	log_lines.append(t)

func wait_for(cond: Callable, secs: float, what: String) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call():
		if Time.get_ticks_msec() - t0 > secs * 1000:
			say("TIMEOUT " + what)
			return false
		await get_tree().process_frame
	return true

func _write(name: String, text: String) -> void:
	var f := FileAccess.open(dir + "/" + name, FileAccess.WRITE)
	f.store_string(text)
	f.close()

func _read(name: String) -> String:
	return FileAccess.get_file_as_string(dir + "/" + name) if FileAccess.file_exists(dir + "/" + name) else ""

func table_key() -> String:
	var parts := []
	for b in [g.cue] + g.objects:
		parts.append("%d:%s:%.1f,%.1f" % [int(b.id), "1" if b.get("active", true) != false else "0", b.x, b.y])
	var m: Dictionary = g.match_state
	var t: String = m.get("turn")
	if role == "guest":   # compare in the host's view
		t = "human" if t == "cpu" else "cpu"
	return "turn=%s bih=%s winner=%s | %s" % [t, m.get("ballInHand", false), m.get("winner"), " ".join(parts)]

func _run() -> void:
	App.set_profile("QaBot" if phone_tag != "" else ("QaHost" if role == "host" else "QaGuest"), "p3" if role == "host" else "p7")
	say("connect " + str(await Net.online_connect()) + " note=" + Net.note + " err=" + str(Net._last_error) + " acct=" + str(Net.has_account()))
	if not await wait_for(func(): return Net.friends.me != null and Net.friends.ready, 30, "my tag"):
		return _quit(1)
	say("tag " + Net.friends.me.tag)
	_write(role + ".tag", Net.friends.me.tag)
	var other := "guest" if role == "host" else "host"
	if phone_tag != "":
		_write(other + ".tag", phone_tag)
	if not await wait_for(func(): return _read(other + ".tag") != "", 60, "other tag"):
		return _quit(1)
	var their_tag := _read(other + ".tag")
	if role == "host":
		Net.add_friend(their_tag)
		if not await wait_for(func(): return Net.friends.list.any(func(f): return f.tag == their_tag and f.on == "menu"), 240 if phone_tag != "" else 60, "friend online"):
			return _quit(1)
		say("friend online, challenging")
		Net.online_game = "eight"
		Net.challenge(Net.friends.list.filter(func(f): return f.tag == their_tag)[0])
	else:
		if not await wait_for(func(): return Net.friends.reqs.any(func(r): return r.tag == their_tag), 60, "friend request"):
			return _quit(1)
		Net.answer_friend(their_tag, "QaHost", true)
		say("accepted friend")
		if not await wait_for(func(): return Net._incoming != null, 90, "challenge"):
			return _quit(1)
		say("challenge in: " + Net._incoming.name + " " + Net._incoming.game)
		Net.answer_challenge(true)
	if not await wait_for(func(): return get_tree().current_scene != null and get_tree().current_scene.has_method("net_toast"), 60, "game scene"):
		return _quit(1)
	g = get_tree().current_scene
	await get_tree().create_timer(1.0).timeout
	say("in game role=%s opp=%s turn=%s code=%s" % [g.online.role, g.opponent.name, g.match_state.turn, Net.room.get("code")])
	_write(role + ".rack", table_key())
	var rng := RandomNumberGenerator.new()
	rng.seed = 7 if role == "host" else 11
	var n := 0
	var my_shots := 0
	while n < shots:
		# settled: nobody playing, nothing pending, and (after their shot) their state applied
		if not await wait_for(func(): return not g.playing and g.awaiting_state == 0 and g.on_queue.is_empty() and not g.remote_shot, 300 if phone_tag != "" else 40, "settle"):
			return _quit(1)
		await get_tree().create_timer(1.5).timeout
		if g.playing or g.awaiting_state > 0 or not g.on_queue.is_empty():
			continue
		if g.match_state.get("winner") != null:
			say("winner " + str(g.match_state.winner))
			break
		n += 1
		say("T%d %s" % [n, table_key()])
		if g.match_state.turn == "human":
			# aim at the nearest legal ball, random power and spin
			var ids: Array = Rules.legal_targets(g.match_state, g.objects)
			var best = null
			for b in g._active():
				if int(b.id) in ids and (best == null or Vector2(b.x - g.cue.x, b.y - g.cue.y).length() < Vector2(best.x - g.cue.x, best.y - g.cue.y).length()):
					best = b
			g.angle = rad_to_deg(atan2(best.y - g.cue.y, best.x - g.cue.x)) + rng.randf_range(-2, 2) if best != null else rng.randf_range(-180, 180)
			g.power = 85.0 if g.match_state.get("breaking", false) else rng.randf_range(25, 70)
			g.top = rng.randf_range(-1, 1)
			g.side = rng.randf_range(-0.5, 0.5)
			await get_tree().create_timer(0.6).timeout   # let the aim reach the other phone
			if my_shots == 0:
				g._send_emote(5)   # 🤣 (new emo:8)
			my_shots += 1
			g._execute_shot()
			say("shot angle=%.2f power=%.1f top=%.2f side=%.2f" % [g.angle, g.power, g.top, g.side])
		else:
			if not await wait_for(func(): return g.playing or g.match_state.get("winner") != null or g.match_state.turn == "human", 300 if phone_tag != "" else 60, "their shot"):
				return _quit(1)
	await get_tree().create_timer(3.0).timeout
	say("FINAL " + table_key())
	_write(role + ".final", table_key())
	# host leaves: the guest must be awarded the frame
	if phone_tag != "":
		await wait_for(func(): return g.match_state.get("winner") != null or Net.room.is_empty(), 900, "phone ends the game")
		say("end: winner=%s msg=%s" % [g.match_state.get("winner"), g.match_state.get("message")])
		await wait_for(func(): return _read("bot.stop") != "", 900, "stop file")
	elif role == "host":
		await wait_for(func(): return _read("guest.final") != "", 30, "guest final")
		say("leaving")
		g.recorded = true
		Net.end_online()
		await get_tree().create_timer(4.0).timeout
	else:
		await wait_for(func(): return g.match_state.get("winner") != null, 40, "win by leave")
		say("after leave: winner=%s msg=%s" % [g.match_state.get("winner"), g.match_state.get("message")])
		Net.end_online()
	var rc := ConfigFile.new()
	rc.load(Net.RECORD_FILE)
	say("records " + (str(Array(rc.get_section_keys("records"))) if rc.has_section("records") else "[]") + " tag=" + Net.opponent_tag)
	say("delete account " + str(await Net.delete_account()))
	_quit(0)

func _quit(code: int) -> void:
	say("END code=%d" % code)
	get_tree().quit(code)

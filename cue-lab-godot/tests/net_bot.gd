extends Node
## Long-running friend bot for phone connection tests against the real Cue Lab server.
## It befriends the phone's tag, logs every change it sees (the phone's online status, notes, banners, toasts,
## turns, winner), accepts the phone's challenges and plays its own turns. Commands go in <dir>/cmd, one word:
##   challenge  - challenge the phone to 8-ball
##   leave      - leave the current game
##   coachask / coachyes / coachno - ask the phone for COACH, or answer the phone's request
##   stop       - delete the bot account and quit
## args: dir=<folder> tag=<phone tag>
var dir := ""
var phone_tag := ""
var g = null
var t0 := 0
var seen := {}
var rng := RandomNumberGenerator.new()
var shooting := false

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv[0] == "dir": dir = kv[1]
		if kv[0] == "tag": phone_tag = kv[1]
	t0 = Time.get_ticks_msec()
	rng.seed = 5
	var keep := Node.new()
	keep.name = "Keep"
	get_tree().root.add_child.call_deferred(keep)
	await get_tree().process_frame
	reparent(get_tree().root)
	get_tree().current_scene = keep
	_run()

func say(t: String) -> void:
	print("BOT %7.1f %s" % [(Time.get_ticks_msec() - t0) / 1000.0, t])

func watch(key: String, val) -> void:
	var s := str(val)
	if seen.get(key) != s:
		seen[key] = s
		say("%s = %s" % [key, s])

func _cmd() -> String:
	var p := dir + "/cmd"
	if not FileAccess.file_exists(p):
		return ""
	var s := FileAccess.get_file_as_string(p).strip_edges()
	DirAccess.remove_absolute(p)
	return s

func _run() -> void:
	App.set_profile("QaBot", "p3")
	say("connect " + str(await Net.online_connect()))
	while Net.friends.me == null or not Net.friends.ready:
		await get_tree().process_frame
	say("my tag " + Net.friends.me.tag)
	if not Net.friends.list.any(func(f): return f.tag == phone_tag):
		Net.add_friend(phone_tag)
		say("friend request sent to " + phone_tag)
	while true:
		await get_tree().create_timer(0.25).timeout
		_observe()
		var c := _cmd()
		if c != "":
			say("CMD " + c)
		if c == "stop":
			if not Net.room.is_empty():
				Net.end_online()
			say("delete account " + str(await Net.delete_account()))
			get_tree().quit(0)
			return
		if c == "challenge":
			var f = Net.friends.list.filter(func(x): return x.tag == phone_tag)
			if f.is_empty():
				say("phone is not a friend yet")
			else:
				Net.online_game = "eight"
				Net.challenge(f[0])
		if g != null and c == "coachask":
			g._coach_ask()
		if g != null and c in ["coachyes", "coachno"]:
			g._coach_reply(c == "coachyes")
		if c == "leave" and g != null:
			g.recorded = true
			Net.end_online()
		for r in Net.friends.reqs:
			if r.tag == phone_tag:
				say("friend request from the phone, accepting")
				Net.answer_friend(r.tag, r.name, true)
				break
		if Net._incoming != null:
			say("challenge in from " + str(Net._incoming.name) + ", accepting")
			Net.answer_challenge(true)
		var sc = get_tree().current_scene
		g = sc if sc != null and sc.has_method("net_toast") else null
		if g != null and not shooting:
			_maybe_shoot()

func _observe() -> void:
	watch("link", Net.connected())
	watch("note", Net.note)
	var f = Net.friends.list.filter(func(x): return x.tag == phone_tag)
	watch("phone", ("on=" + str(f[0].on)) if not f.is_empty() else "not a friend")
	watch("room", Net.room.get("code", "-"))
	if g != null and is_instance_valid(g):
		watch("turn", g.match_state.get("turn"))
		watch("winner", str(g.match_state.get("winner")) + " " + str(g.match_state.get("message", "")))
		watch("banner", g.rc_label.text if g.rc_panel.visible else "")
		watch("toast", g.hud.toast_text)
		watch("net", str(g.net_level))
		watch("coach", "%s card=%s tools coach=%s bank=%s tcp=%s" % [g.coach_net, g._coach_card != null, g.hud.coach_button.visible, g.hud.bank_button.visible, g.hud.tcp_button.visible])

func _maybe_shoot() -> void:
	if g.playing or g.awaiting_state > 0 or not g.on_queue.is_empty() or g.remote_shot:
		return
	if g.match_state.get("winner") != null or g.match_state.get("turn") != "human" or Net.room.is_empty() or not Net.connected():
		return
	shooting = true
	await get_tree().create_timer(3.0).timeout
	if is_instance_valid(g) and not g.playing and g.match_state.get("turn") == "human" and g.match_state.get("winner") == null and Net.connected():
		var ids: Array = Rules.legal_targets(g.match_state, g.objects)
		var best = null
		for b in g._active():
			if int(b.id) in ids and (best == null or Vector2(b.x - g.cue.x, b.y - g.cue.y).length() < Vector2(best.x - g.cue.x, best.y - g.cue.y).length()):
				best = b
		g.angle = rad_to_deg(atan2(best.y - g.cue.y, best.x - g.cue.x)) + rng.randf_range(-2, 2) if best != null else rng.randf_range(-180, 180)
		g.power = 85.0 if g.match_state.get("breaking", false) else rng.randf_range(25, 60)
		g.top = 0.0
		g.side = 0.0
		await get_tree().create_timer(1.0).timeout
		if is_instance_valid(g) and not g.playing and g.match_state.get("turn") == "human":
			g._execute_shot()
			say("shot angle=%.1f power=%.0f" % [g.angle, g.power])
	shooting = false

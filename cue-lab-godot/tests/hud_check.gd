extends Node
## Checks the ported in-game pieces end to end and saves screenshots. -- out=DIR
## Quick Play bar + shot clock, timeout foul, Settings (cloth + size), Leave confirm, rule choice, nominate, TCP.
const Cap = preload("res://tests/capture.gd")
var out := "user://"
var fails := 0

func ok(cond: bool, what: String) -> void:
	print(("PASS " if cond else "FAIL ") + what)
	if not cond:
		fails += 1

func shot(g: Node, name: String) -> void:
	await get_tree().create_timer(0.35).timeout
	if not await Cap.shot(self, out + "/" + name + ".png"): return

func game(launch: Dictionary) -> Node3D:
	for c in get_children():
		c.queue_free()
	await get_tree().process_frame
	preload("res://scenes/game/game.gd").no_intro = true
	App.launch = launch
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(0.6).timeout
	return g

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="): out = a.substr(4)
	var cloth0 := App.cloth
	var size0 := App.board_size
	var streak0 := int(App.progress.winStreak)
	App.board_size = "full"
	App.cloth = "baize"
	# 1. Quick Play bar and clock
	# who breaks: a fresh Quick Play tosses a coin, then the break alternates (game.gd new_game); the chip follows
	# the breaker. The rest of this check plays from the player's break, so it asks for it.
	var gc := await game({"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"})
	gc.new_game("eight", "cpu", "medium", "cpu")
	await get_tree().create_timer(0.3).timeout
	ok(gc.hud.cpu_chip.active and not gc.hud.human_chip.active and gc.match_state.turn == "cpu", "the computer's chip lit on its break")
	var g := await game({"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"})
	g.new_game("eight", "cpu", "medium", "human")
	await get_tree().create_timer(0.3).timeout
	ok(g.hud.match_box.visible and not g.hud.potted.visible, "match bar shown, practice counts hidden")
	ok(g.clock_left > 0 and g.clock_left < 45.0, "shot clock running (%.2f s left)" % g.clock_left)
	ok(g.hud.human_chip.active and not g.hud.cpu_chip.active, "your chip lit on your break")
	# since 15 Dec BANK sits beside COACH in every game (an unlockable tool, taught by the walkthrough) and TCP is
	# gone from the column (contact points are in COACH Lessons); the old check expected the 9 Dec layout
	ok(g.hud.react_button.visible and g.hud.coach_button.visible and g.hud.bank_button.visible and not g.hud.tcp_button.visible, "REACT, COACH and BANK in the column, no TCP")
	await shot(g, "hud-match")
	# 2. Settings: cloth + medium size
	g._open_settings()
	await shot(g, "hud-settings")
	ok(g.modal != null and g._paused(), "settings open pauses the table")
	var left_before: float = g.clock_left
	await get_tree().create_timer(0.5).timeout
	ok(absf(g.clock_left - left_before) < 0.001, "clock frozen while settings open")
	App.set_cloth("blue")
	g._apply_setting("cloth")
	App.set_board_size("medium")
	g._apply_setting("size")
	g._close_modal()
	ok(g.modal == null, "settings closed")
	await shot(g, "hud-blue-medium")
	App.set_board_size("full")
	App.set_cloth("baize")
	g._apply_setting("cloth")
	g._apply_setting("size")
	# 3. Leave asks first
	g._leave()
	ok(g.modal != null, "Leave in a match asks first")
	await shot(g, "hud-leave")
	g._close_modal()
	# 4. Timeout: foul, turn passes, foul notice
	g.bg_paused = false   # a desktop test window losing focus pauses the game like a phone in the background
	g.clock_left = 0.01
	await get_tree().process_frame
	await get_tree().process_frame
	ok(g.match_state.turn == "cpu", "timeout passes the turn (" + str(g.match_state.get("message")) + ")")
	ok(g.hud.pill_ring.visible and g.hud.status_msg.text.begins_with("Time up"), "foul: message box blinks: " + g.hud.status_msg.text)
	await shot(g, "hud-timeout")
	# 5. Rule choice after the computer's foul (9-ball)
	g = await game({"game": "nine", "mode": "cpu", "level": "medium", "cue": "oak"})
	g.match_state.turn = "human"
	g.match_state.foulChoice = true
	g.match_state.offender = "cpu"
	g.match_state.foul = "Wrong ball first"
	g.match_state.message = "Foul: Wrong ball first"
	g.before_match = g.match_state.duplicate(true)
	g.before_match.erase("winner")
	g._after_rules()
	ok(g.modal != null, "rule choice offered after the computer's foul")
	await shot(g, "hud-choice")
	g.cpu_job += 100
	g._rule_decision("return")
	ok(g.match_state.turn == "cpu" and g.modal == null, "Make them play again gives the table back")
	g.cpu_job += 100
	# 6. Snooker nominate
	g = await game({"game": "snooker", "mode": "cpu", "level": "medium", "cue": "oak"})
	g.match_state.phase = "colour"
	g.match_state.breaking = false
	g._sync_hud()
	ok(not g.hud.nominate_button.visible, "no Nominate button in snooker (first colour hit counts)")
	# pull and release: the guide follows the pull (app pointermove -> schedule)
	g = await game({"game": "eight", "mode": "practice", "level": "easy", "cue": "oak"})
	g._on_pull_started()
	g._on_pull_changed(0.15)
	for i in 30: await get_tree().process_frame
	var p1: float = g.prediction.simPower
	g._on_pull_changed(0.85)
	for i in 30: await get_tree().process_frame
	var p2: float = g.prediction.simPower
	ok(p1 < 30 and p2 > 70 and absf(p2 - g.power) < 0.01, "guide follows the pull (%.1f -> %.1f)" % [p1, p2])
	g.charging = false
	g.power = 0
	g.pull_base = null
	g._schedule()
	ok(App.owns("diamond") and App.owns("carbon"), "local build: all cues unlocked")
	g._open_settings()
	var labels := []
	for b in g.modal.root.find_children("*", "Button", true, false):
		labels.append(b.text)
	ok(labels.any(func(t): return "Profile" in t) and not labels.any(func(t): return "Privacy" in t), "Settings: Profile beside Change cue, no Privacy")
	g._close_modal()
	# 7. TCP in practice
	g = await game({"game": "eight", "mode": "practice", "level": "medium", "cue": "oak"})
	g._toggle_tcp()
	ok(g.measure and g.hud.tcp_panel.visible and g.coach_id > 0, "TCP opens on ball %d" % g.coach_id)
	var b = g._coach_ball()
	g.coach_angle = atan2(g.cue.y - b.y, g.cue.x - b.x) + 0.3
	g._refresh_coach()
	g._redraw_guide()
	await shot(g, "hud-tcp")
	var a0: float = g.angle
	g._use_contact()
	ok(g.tcp_aim != null and absf(g.angle - a0) > 0.01 and not g.hud.tcp_panel.visible, "Aim here turns the cue to the contact (%.2f -> %.2f)" % [a0, g.angle])
	# TCP review after a miss: simulate the pending check
	g._tcp_shot_start(false)
	ok(g.tcp_pending != null, "TCP shot recorded at the strike")
	g._tcp_shot_done([])
	ok(g.tcp_review != null, "missed TCP shot gives a review: " + str(g.tcp_review.get("text") if g.tcp_review else ""))
	g.hud.tcp_panel.visible = true
	g._refresh_coach()
	await shot(g, "hud-tcp-review")
	# 8. Spin panel: compact, see-through, docked clear of the shot
	g = await game({"game": "eight", "mode": "practice", "level": "medium", "cue": "oak"})
	g.hud.spin_button.pressed.emit()
	await get_tree().process_frame
	var sp: Rect2 = g.hud.spin_panel.get_global_rect()
	var cue_px: Vector2 = g.cam.unproject_position(Vector3(g.cue.x, Phys.R, g.cue.y))
	var hit = g._aim_hit().get("hit")
	var hit_px: Vector2 = g.cam.unproject_position(Vector3(hit.x, Phys.R, hit.y)) if hit else Vector2(-1, -1)
	ok(g.hud.spin_panel.visible and not sp.has_point(cue_px) and not sp.has_point(hit_px), "spin panel docked clear of cue ball and object ball at " + str(sp))
	ok(g.hud.spin_panel.get_theme_stylebox("panel").bg_color.a < 0.6, "spin panel is see-through")
	ok(g.hud.tcp_panel.get_theme_stylebox("panel").bg_color.a < 0.6, "TCP panel is see-through")
	await shot(g, "hud-spin-docked")
	g.hud.spin_panel.visible = false
	# 9. Header messages + miss tag
	g.hud.toast("Shot cancelled.")
	ok(g.hud.status_msg.text == "Shot cancelled.", "toast shows in the header pill")
	g.hud.toast("")
	ok(g.hud.status_msg.text == g.hud.game_message, "game message comes back after the toast")
	# 10. Clear table: tray in its own strip, table above it
	g.new_game("empty")
	await get_tree().create_timer(0.3).timeout
	var tr: Rect2 = g.hud.tray.get_global_rect()
	var br: Vector2 = g.cam.unproject_position(Vector3(Phys.W, Phys.R, Phys.H))
	ok(tr.position.y > br.y + 30, "tray sits below the table (tray top %.0f, cloth bottom %.0f)" % [tr.position.y, br.y])
	g._tray_add(3)
	g._tray_add(11)
	await shot(g, "hud-tray")
	g.hud.tray_close.emit()
	await get_tree().process_frame
	var br2: Vector2 = g.cam.unproject_position(Vector3(Phys.W, Phys.R, Phys.H))
	ok(br2.y > br.y + 20, "closing the tray gives the table its room back")
	# 11. Practice mode pop-up (app #setups)
	g.hud.practice_open.emit()
	ok(g.modal != null, "Practice mode opens the rack pop-up")
	await shot(g, "hud-practice")
	g._close_modal()
	g.new_game("nine")
	ok(g.game == "nine" and not g.editing, "rack chosen from practice: 9-ball")
	# 7. Profiles, centred bar, centred column, emoji, free table, bank band, racks, result card
	var name0 := App.profile_name
	var av0 := App.profile_avatar
	App.profile_name = "Ayo"
	App.profile_avatar = "p5"
	g = await game({"game": "eight", "mode": "cpu", "level": "hard", "cue": "oak"})
	g.new_game("eight", "cpu", "hard", "human")   # the bank band below needs the player's turn (BANK is off on the computer's)
	await get_tree().create_timer(0.3).timeout
	g.bg_paused = false
	ok(g.hud.human_chip.who == "Ayo" and g.hud.human_chip.avatar == "p5", "your chip shows your profile (%s, %s)" % [g.hud.human_chip.who, g.hud.human_chip.avatar])
	ok(g.hud.cpu_chip.who == str(g.opponent.name) and g.hud.cpu_chip.who != "Ayo", "opponent chip named: " + g.hud.cpu_chip.who)
	var vw: float = g.get_viewport().get_visible_rect().size.x
	var vh: float = g.get_viewport().get_visible_rect().size.y
	var mb: Rect2 = g.hud.match_box.get_global_rect()
	ok(absf(mb.get_center().x - vw / 2) < 4, "players centred at the top (centre %.0f of %.0f)" % [mb.get_center().x, vw])
	var rp: Rect2 = g.hud.rail_panel.get_global_rect()
	ok(absf(rp.get_center().y - vh / 2) < 4 or rp.position.y <= 96.5, "tool column centred on the right (%.0f..%.0f of %.0f)" % [rp.position.y, rp.end.y, vh])
	ok(g.hud.EMOTES.has("🤣"), "rolling-laughing emoji in REACT")
	g.hud.emote_panel.visible = true
	g.hud.float_emote(5, false)
	await shot(g, "hud-emoji")
	g.hud.emote_panel.visible = false
	# bank band: aim along a line and wait for the async window
	g.bank_on = true
	g.guide_on = true
	g._preview(false)
	for i in 120:
		if g.bank_res != null:
			break
		await get_tree().create_timer(0.05).timeout
	ok(g.bank_res != null, "bank window computed: %s (aimed at %s, playing %s, computer's table %s, busy %s, turn %s)" % [g.bank_res, g._aim_hit().get("hit", {}).get("id") if g._aim_hit().get("hit") != null else null, g.playing, g._cpu_has_table(), g.bank_busy != "", g.match_state.get("turn") if g.match_state != null else "practice"])
	await shot(g, "hud-bank")
	g.bank_on = false
	# result card (loss then win)
	g.match_state.winner = "cpu"
	g._show_result()
	await get_tree().create_timer(0.7).timeout
	await shot(g, "hud-result-lost")
	ok(g._result_popup != null and g._result_popup.is_inside_tree(), "loss card shown")
	g._result_popup.get_parent().queue_free()
	g.match_state.winner = "human"
	g._show_result()
	await get_tree().create_timer(1.0).timeout
	await shot(g, "hud-result-won")
	ok(g._result_popup._parts.size() > 0, "win card fires confetti (%d pieces)" % g._result_popup._parts.size())
	g._result_popup.get_parent().queue_free()
	App.profile_name = name0
	App.profile_avatar = av0
	# Clear table: 8 first is legal, no foul
	g = await game({"game": "empty", "mode": "practice", "level": "easy", "cue": "oak"})
	ok(g.free_table, "Clear table is a free table")
	# racks: 9-ball practice with balls potted
	g = await game({"game": "nine", "mode": "practice", "level": "easy", "cue": "oak"})
	g.objects[0].active = false
	g.objects[1].active = false
	g._sync_pot_racks()
	ok(g.hud.pot_left.visible or g.hud.pot_right.visible, "potted balls racked beside the 9-ball table")
	await shot(g, "hud-racks")
	g = await game({"game": "nine", "mode": "cpu", "level": "easy", "cue": "oak"})
	g.objects[0].active = false
	g._sync_pot_racks()
	ok(not g.hud.pot_left.visible and not g.hud.pot_right.visible, "no racks in Quick Play")
	# restore saved settings
	App.cloth = cloth0
	App.board_size = size0
	App.progress.winStreak = streak0
	App.save()
	print("HUD_CHECK fails=%d" % fails)
	get_tree().quit(1 if fails else 0)

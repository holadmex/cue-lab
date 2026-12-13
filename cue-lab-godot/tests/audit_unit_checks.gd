extends Node
## Comprehensive unit test suite covering Shop, Progress/Tournament, NetCheck, Rules, Sound, CoachChat,
## BankWindow, and Phys fallback stop rules.
## Run: godot --headless --path cue-lab-godot res://tests/audit_unit_checks.tscn

const NetCheck = preload("res://core/net_check.gd")
const BankWindow = preload("res://core/bank_window.gd")
const KB = preload("res://core/coach_knowledge.gd")
const CoachChat = preload("res://scenes/ui/coach_chat.gd")
const Lessons = preload("res://scenes/game/lessons.gd")

var fails := 0
var passes := 0

func check(cond: bool, label: String) -> void:
	if cond:
		passes += 1
		print("PASS ", label)
	else:
		fails += 1
		print("FAIL ", label)

func _ready() -> void:
	# Wait for Sfx background thread to finish building all banks
	var t0 := Time.get_ticks_msec()
	while not Sfx._ready_banks and Time.get_ticks_msec() - t0 < 5000:
		await get_tree().process_frame

	# 1. Shop & AdMob IDs integrity
	var expected_products := ["remove_ads", "ai_coach", "bank_guide", "tcp", "training_pack", "cue_carbon", "cue_diamond", "cue_lab_pro", "cue_lab_pro_launch"]
	check(expected_products.all(func(id): return Shop.PRODUCTS.has(id)), "Shop has all 9 IAP product IDs (including ai_coach)")
	check(Shop.REAL_ADS_ANDROID.interstitial.begins_with("ca-app-pub-2818382823189788/"), "Android real interstitial unit uses publisher ID")
	check(Shop.REAL_ADS_ANDROID.rewarded.begins_with("ca-app-pub-2818382823189788/"), "Android real rewarded unit uses publisher ID")
	check(Shop.REAL_ADS_IOS.interstitial.begins_with("ca-app-pub-2818382823189788/"), "iOS real interstitial unit uses publisher ID")
	check(Shop.REAL_ADS_IOS.rewarded.begins_with("ca-app-pub-2818382823189788/"), "iOS real rewarded unit uses publisher ID")
	check(Shop.STORE_NAME in ["Google Play", "App Store"], "Shop.STORE_NAME is platform-aware")

	# 2. App handedness setting
	var prev_side := App.power_side
	App.power_side = "right"
	check(App.power_side == "right", "App.power_side supports right-handed HUD")
	App.power_side = prev_side

	# 3. Progress, streaks, Carbon cap, & 8-player Tournament
	var p := Progress.fresh()
	for i in 5:
		Progress.record(p, "m-%d" % i, true, true, true, 20000)
	check(p.winStreak == 5 and Progress.carbon_pending(p) == 1, "5 non-easy wins earn 1 pending Carbon reward")
	for i in 10:
		Progress.record(p, "m-cap-%d" % i, true, true, true, 20000)
	check(Progress.carbon_pending(p) == 2, "Pending Carbon rewards cap at 2")
	var p_easy := Progress.fresh()
	for i in 5:
		Progress.record(p_easy, "e-%d" % i, true, true, false, 20000)
	check(Progress.carbon_pending(p_easy) == 0, "Easy wins cannot farm Carbon rewards")
	var t := Progress.new_tournament("eight", "pro", "You", "alex")
	check(t.entrants.size() == 8 and t.players.size() == 8, "Tournament creates 8-player bracket")
	p.tournament = t
	t.status = "playing"
	check(Progress.finish_round(p, true, true) and p.tournament.round == 1, "Tournament quarter-final win advances to semi-final")
	p.tournament.status = "playing"
	check(Progress.finish_round(p, true, true) and p.tournament.round == 2, "Tournament semi-final win advances to final")
	check(Progress.final_ad_due(p.tournament, false) and not Progress.final_ad_due(p.tournament, true), "Tournament final_ad_due respects ads_removed")
	p.tournament.status = "playing"
	check(Progress.finish_round(p, true, true) and p.tournament.status == "won" and Progress.titles_total(p) == 1, "Tournament final win awards title")

	# 4. NetCheck online foul validation
	var st = NetCheck.clean_state({"v": 3, "turn": "human", "foul": "Foul: 4 points to Opponent", "ballInHand": true})
	check(st != null and st.get("foul") == "Foul: 4 points to Opponent", "NetCheck preserves human-readable online foul text")
	var st_bad = NetCheck.clean_state({"v": 3, "turn": "human", "foul": "<script>alert(1)</script>"})
	check(st_bad != null and not st_bad.has("foul"), "NetCheck strips unsafe HTML/control foul text")

	# 5. Sound banks (including new foul & fanfare)
	for bank in ["ball", "cue", "rail", "pocket", "tick", "chime", "foul", "fanfare"]:
		check(Sfx.streams.has(bank) and Sfx.streams[bank].size() > 0, "Sfx synthesized bank: " + bank)

	# 6. CoachChat deduplication & touch-scroll mouse filters
	var chat := CoachChat.new()
	add_child(chat)
	chat.setup("eight", false)
	var before_n := chat._log.get_child_count()
	chat.ask("Backspin")
	var after_one := chat._log.get_child_count()
	chat.ask("Backspin")
	var after_dup := chat._log.get_child_count()
	check(after_one == before_n + 2 and after_dup == after_one, "CoachChat deduplicates repeated taps on same topic")
	check(chat._log.mouse_filter == Control.MOUSE_FILTER_PASS, "CoachChat log container passes touch drags to ScrollContainer")
	var top_bubble := chat._log.get_child(0)
	check(top_bubble.mouse_filter == Control.MOUSE_FILTER_PASS, "CoachChat bubbles pass touch drags to ScrollContainer")
	chat.queue_free()

	# 7. BankWindow cancellation flag & Phys fallback _until_dict
	var bw := BankWindow.new()
	check(bw.stop == false, "BankWindow exposes stop cancellation flag")
	check(Phys._until_dict({"kind": "aimRef"}, [], [{"type": "contact", "balls": [0, 1]}]), "Phys._until_dict stops on aimRef contact")
	check(not Phys._until_dict({"kind": "aimRef"}, [], []), "Phys._until_dict does not stop before events")

	# 8. COACH core logic (Coach.plan, Snooker phase compliance, break detection, verified pot simulation)
	Phys.set_table_profile("eight")
	var m_break: Dictionary = Rules.create_match("medium", "eight", "human")
	var rack: Dictionary = Rules.make_rack("eight")
	var p_break: Dictionary = await Coach.new().plan({"game": "eight", "cue": rack.cue, "objects": rack.objects}, m_break, false)
	check(p_break.get("kind") == "break", "Coach.plan detects break shot on opening rack")

	var m_eight: Dictionary = Rules.create_match("medium", "eight", "human")
	m_eight.breaking = false
	m_eight.ballInHand = false
	m_eight.placement = null
	m_eight.groups = {"human": "solids", "cpu": "stripes"}
	var cue_p := {"id": 0, "x": 150.0, "y": 80.0, "active": true}
	var obj_p := [
		{"id": 1, "x": 195.0, "y": 22.0, "active": true},
		{"id": 2, "x": 110.0, "y": 75.0, "active": true},
		{"id": 8, "x": 70.0, "y": 80.0, "active": true},
		{"id": 9, "x": 45.0, "y": 25.0, "active": true},
	]
	var p_pot: Dictionary = await Coach.new().plan({"game": "eight", "cue": cue_p, "objects": obj_p}, m_eight, false)
	check(p_pot.get("kind") == "pot" and int(p_pot.get("id", -1)) == 1, "Coach.plan finds legal solid 1 pot (ignores opponent stripe & early 8) [got: %s]" % str(p_pot.get("kind")))
	var sim_pot := Phys.simulate({"game": "eight", "cue": cue_p, "objects": obj_p, "angle": float(p_pot.get("aim", 0.0)), "power": float(p_pot.get("power", 40.0)), "top": float(p_pot.get("top", 0.0)), "side": float(p_pot.get("side", 0.0)), "record": false})
	var b1_end = Coach._find(sim_pot.end, 1)
	check(b1_end != null and b1_end.get("active", true) == false and sim_pot.end[0].get("active", true) == true, "Coach.plan suggested shot actually pots ball 1 cleanly without scratch")

	Phys.set_table_profile("snooker")
	var m_snk_red: Dictionary = Rules.create_match("medium", "snooker", "human")
	m_snk_red.breaking = false
	m_snk_red.ballInHand = false
	m_snk_red.placement = null
	m_snk_red.phase = "red"
	var snk_cue := {"id": 0, "x": Phys.W * 0.68, "y": Phys.H * 0.50, "active": true}
	var snk_objs := [
		{"id": 1, "x": Phys.W * 0.86, "y": Phys.H * 0.22, "active": true},
		{"id": 21, "x": Phys.W * 0.86, "y": Phys.H * 0.78, "active": true},
	]
	var p_snk_red: Dictionary = await Coach.new().plan({"game": "snooker", "cue": snk_cue, "objects": snk_objs}, m_snk_red, false)
	check(p_snk_red.get("kind") == "pot" and int(p_snk_red.get("id", -1)) == 1, "Coach.plan enforces Snooker red phase (targets red 1, not black 21) [got: %s]" % str(p_snk_red.get("kind")))
	var m_snk_col: Dictionary = m_snk_red.duplicate(true)
	m_snk_col.phase = "colour"
	var p_snk_col: Dictionary = await Coach.new().plan({"game": "snooker", "cue": snk_cue, "objects": snk_objs}, m_snk_col, false)
	check(p_snk_col.get("kind") == "pot" and int(p_snk_col.get("id", -1)) == 21, "Coach.plan enforces Snooker colour phase (targets black 21, not red 1) [got: %s]" % str(p_snk_col.get("kind")))

	# 9. CoachKnowledge & Lessons logic
	for g_id in ["eight", "uk", "nine", "snooker"]:
		var ans := KB.answer("rules", g_id)
		check(ans.length() > 25, "CoachKnowledge answers rules for " + g_id)
	check(Lessons.spin_words(-1.0, 0.0).length() > 0, "Lessons.spin_words formats backspin cleanly")
	check(Lessons.finish_tolerance({"spread": 10.0}, 1.0) > 0.0, "Lessons.finish_tolerance returns positive tolerance")

	# 10. COACH false-positive guard: early 8-ball loss with foul==null must NEVER verify as OK
	const CoachAI = preload("res://scenes/game/coach_ai.gd")
	var early_eight_sim := {
		"events": [
			{"type": "contact", "balls": [0, 1], "t": 0.1},
			{"type": "pot", "ball": 1, "pocket": 2, "t": 0.3},
			{"type": "pot", "ball": 8, "pocket": 2, "t": 0.4},
		],
		"end": [{"id": 0, "x": 150.0, "y": 50.0, "active": true}, {"id": 1, "active": false}, {"id": 8, "active": false}],
	}
	check(not CoachAI._verdict_ok(m_eight, obj_p, early_eight_sim, true), "CoachAI._verdict_ok rejects early 8-ball instant loss (even when foul is null)")

	print("audit_unit_checks: %d PASS, %d FAIL" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

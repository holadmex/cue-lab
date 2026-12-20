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

	# 11. Ad business logic, pacing, cue passes & BANK/TCP rewarded-ad passes
	var prev_w: Dictionary = Shop.wallet.duplicate(true)
	var prev_f: Dictionary = Shop.features.duplicate(true)
	var prev_p: Array = Shop.purchases.duplicate(true)
	var prev_en: bool = Shop.enabled
	Shop.enabled = true
	Shop.purchases = []
	Shop.wallet = {"matchesPlayed": 0, "matchesSinceAd": 0, "watchSinceAd": 0, "lastAdAt": 0, "adsRemoved": false, "rentals": {}}
	Shop.features = {"bank": {"owned": false, "passes": 0}, "tcp": {"owned": false, "passes": 0}}
	Shop.end_session()
	# First 10 matches must NEVER show an interstitial
	for _i in 9:
		Shop.finish_match()
	check(not Shop.interstitial_due("match"), "No interstitial after 9 matches (firstFreeMatches=10)")
	Shop.finish_match()
	check(Shop.interstitial_due("match"), "Interstitial due after match 10 (matchesPlayed=10, matchesSinceAd=10)")
	# Showing an ad resets counters & enforces 3-minute minGapMs + everyMatches=10
	Shop.ad_shown()
	check(not Shop.interstitial_due("match"), "Interstitial blocked immediately after ad_shown")
	for _j in 10:
		Shop.finish_match()
	check(not Shop.interstitial_due("match"), "Interstitial blocked within 3-min minGapMs even after 10 matches")
	Shop.wallet.lastAdAt = Shop._now() - (Shop.AD_POLICY.minGapMs + 5000)
	check(Shop.interstitial_due("match"), "Interstitial due once >=10 matches AND >=3 min gap elapsed")
	# Watch mode: 1 ad per 3 watched games
	Shop.wallet.watchSinceAd = 2
	check(not Shop.interstitial_due("watch"), "Watch mode: no ad after 2 watched games")
	Shop.finish_watch()
	check(Shop.interstitial_due("watch"), "Watch mode: ad due after 3 watched games")
	# Remove Ads blocks interstitials forever
	Shop.wallet.adsRemoved = true
	check(not Shop.interstitial_due("match") and not Shop.interstitial_due("watch"), "adsRemoved disables all interstitials")
	Shop.wallet.adsRemoved = false
	# Rewarded ad cue rental: 1 ad -> 1 session, also updates lastAdAt so interstitial won't follow immediately
	Shop.rent_cue("carbon")
	check(Shop.pass_available("carbon"), "rent_cue grants 1-session Carbon pass")
	check(not Shop.interstitial_due("match"), "rent_cue updates lastAdAt (no interstitial right after rewarded ad)")
	var prev_cue := str(App.launch.get("cue", "oak"))
	var prev_unlock := App.unlock_all
	App.unlock_all = false
	App.launch["cue"] = "carbon"
	Shop.begin_session("match")
	check(Shop.pass_available("carbon") and int(Shop.wallet.rentals.get("carbon", 0)) == 0, "begin_session consumes rental into active match session")
	Shop.end_session()
	check(not Shop.pass_available("carbon"), "end_session expires 1-session cue pass")
	App.launch["cue"] = prev_cue
	App.unlock_all = prev_unlock
	# BANK / TCP rewarded-ad passes (2 games per ad)
	check(not Shop.use_feature_pass("bank"), "use_feature_pass false with 0 passes")
	Shop.add_feature_passes("bank", 2)
	check(Shop.features.bank.passes == 2, "add_feature_passes adds 2 BANK passes")
	check(Shop.use_feature_pass("bank") and Shop.features.bank.passes == 1, "use_feature_pass consumes 1 BANK pass")
	check(Shop.use_feature_pass("bank") and Shop.features.bank.passes == 0, "second use_feature_pass consumes last BANK pass")
	check(not Shop.use_feature_pass("bank"), "third use_feature_pass returns false")
	# Restore saved Shop state cleanly
	Shop.wallet = prev_w
	Shop.features = prev_f
	Shop.purchases = prev_p
	Shop.enabled = prev_en
	Shop._apply()

	# 12. Real-life tournament racking (8-ball, UK 8-ball, 9-ball) & wire-safe foul codes
	var rng := NetCheck.seeded_random("TESTRACK1")
	for g_name in ["eight", "uk"]:
		var r: Dictionary = Rules.make_rack(g_name, rng)
		var objs: Array = r.objects
		check(objs.size() == 15, "%s rack has 15 object balls" % g_name)
		check(int(objs[4].id) == 8, "%s rack places 8-ball dead center (slot 4)" % g_name)
		var c1 = Rules.group_of(int(objs[10].id))
		var c2 = Rules.group_of(int(objs[14].id))
		check(c1 != null and c2 != null and c1 != c2, "%s rack has opposite groups on back corners" % g_name)
		check(Rules.group_of(int(objs[1].id)) != Rules.group_of(int(objs[2].id)), "%s rack row 1 has opposing groups next to each other" % g_name)
		check(Rules.group_of(int(objs[3].id)) != Rules.group_of(int(objs[5].id)), "%s rack row 2 flanks 8-ball with opposing groups" % g_name)
		check(Rules.group_of(int(objs[6].id)) != Rules.group_of(int(objs[7].id)) and Rules.group_of(int(objs[7].id)) != Rules.group_of(int(objs[8].id)) and Rules.group_of(int(objs[8].id)) != Rules.group_of(int(objs[9].id)), "%s rack row 3 strictly alternates opposing groups" % g_name)
		if g_name == "uk":
			check(Rules.group_of(int(objs[0].id)) == "solids", "UK 8-ball rack places Red (solid) at apex")
	var r9: Dictionary = Rules.make_rack("nine", rng)
	check(r9.objects.size() == 9, "9-ball rack has 9 object balls")
	check(int(r9.objects[0].id) == 1 and int(r9.objects[4].id) == 9 and int(r9.objects[8].id) == 2, "9-ball rack places 1 at apex, 9 in center, 2 at back tip")
	# Every foul wire code must satisfy live relay server regex ^[a-z0-9_-]{1,24}$
	var wire_re := RegEx.new()
	wire_re.compile("^[a-z0-9_-]{1,24}$")
	for f_label in NetCheck.FOUL_WIRE.keys():
		var code: String = str(NetCheck.encode_foul(f_label))
		check(wire_re.search(code) != null, "Foul wire code server-safe: " + code)
	check(NetCheck.encode_foul("Scratch") == "cue_ball_foul" and NetCheck.encode_foul("Cue ball foul") == "cue_ball_foul", "encode_foul handles both Scratch and legacy Cue ball foul")
	var scr_words := []
	for gm in ["eight", "nine", "snooker"]:
		var sm: Dictionary = Rules.create_match("medium", gm, "human")
		sm.breaking = false
		var rk: Dictionary = Rules.make_rack(gm)
		var tid: int = int(Rules.legal_targets(sm, rk.objects)[0]) if gm != "snooker" else 1
		var cue_end: Dictionary = rk.cue.duplicate()
		cue_end.active = false
		var res := {"events": [{"type": "cue", "ball": 0, "t": 0.0}, {"type": "contact", "balls": [0, tid], "t": 0.2}, {"type": "rail", "ball": tid, "t": 0.4},
			{"type": "scratch", "ball": 0, "pocket": 0, "t": 0.8}], "end": [cue_end] + rk.objects, "startCue": rk.cue}
		scr_words.append(str(Rules.resolve_shot(sm, rk.objects, res).get("foul")))
	check(scr_words == ["Scratch", "Scratch", "Scratch"], "potting the white is called Scratch in 8-ball, 9-ball and snooker %s" % [scr_words])
	check(NetCheck.decode_foul("cue_ball_foul") == "Scratch", "decode_foul restores readable Scratch text")
	# Face-off actor matching: mismatched actor pairs fall back to exact character portraits (never wrong actor video)
	var FO := preload("res://core/faceoff.gd")
	check(FO.clip("alex", "victor", "snooker").src.ends_with("fo-male-mature-snooker.ogv"), "FO.clip returns handshake video when both actors match (alex vs victor)")
	check(FO.clip("david", "victor", "pool").src == "", "FO.clip returns empty src for unrecorded pair (david vs victor) so portraits match badges")
	# handoff F: a pair recorded the other way round is never mirrored; the badges follow the actors instead
	var mirrored := []
	for o in ["pool", "snooker"]:
		for a in FO.CHARS:
			for b in FO.CHARS:
				if FO.clip(a, b, o).flip:
					mirrored.append("%s:%s %s" % [a, b, o])
	check(mirrored.is_empty(), "no face-off video is mirrored (right hands stay right hands) %s" % [mirrored])
	var vi: Dictionary = FO.view_info("Dmex", "alex", "Marcus", "marcus", "snooker", "Snooker · 1 on 1", true)
	check(vi.src.ends_with("fo-marcus-male-snooker.ogv") and vi.left_name == "Marcus" and vi.left_char == "marcus" and vi.right_name == "Dmex" and vi.right_char == "alex" and not vi.flip,
		"Alex (player) vs Marcus in snooker: Marcus's recording as made, Marcus's badge under Marcus on the left")
	var vi0: Dictionary = FO.view_info("Dmex", "alex", "Marcus", "marcus", "snooker", "Snooker · 1 on 1", false)
	check(vi0.left_name == "Dmex" and vi0.left_char == "alex" and vi0.right_name == "Marcus", "video not downloaded yet: no badge swap, the player stays on the left with the portraits")
	var vi2: Dictionary = FO.view_info("Dmex", "marcus", "Alex", "alex", "snooker", "Snooker · 1 on 1")
	check(vi2.left_name == "Dmex" and vi2.right_name == "Alex" and vi2.src.ends_with("fo-marcus-male-snooker.ogv"), "Marcus (player) vs Alex: recorded order, badges as they are")
	# fo2 clips (2026-12-17): pool and snooker are separate recordings, each with its own order and coverage
	var am_pool: Dictionary = FO.clip("alex", "marcus", "pool")
	var am_snk: Dictionary = FO.clip("alex", "marcus", "snooker")
	check(am_pool.src.ends_with("/fo2-alex-marcus-pool.ogv") and not am_pool.swap and am_snk.src.ends_with("/fo-marcus-male-snooker.ogv") and am_snk.swap,
		"Alex vs Marcus: the new pool clip (Alex left) and the older snooker clip (Marcus left) each keep their own side %s %s" % [am_pool, am_snk])
	var lv_pool: Dictionary = FO.view_info("Dmex", "leo", "Alex", "alex", "pool", "", true)
	var lv_snk: Dictionary = FO.view_info("Dmex", "leo", "Alex", "alex", "snooker", "", true)
	check(lv_pool.src.ends_with("/fo2-alex-leo-pool.ogv") and lv_pool.left_char == "alex" and lv_pool.right_name == "Dmex"
		and lv_snk.src.ends_with("/fo2-leo-alex-snooker.ogv") and lv_snk.left_char == "leo" and lv_snk.left_name == "Dmex",
		"Leo (player) vs Alex: Leo stands right in the pool clip and left in the snooker clip, his badge under him in both")
	check(FO.clip("marcus", "david", "pool").src.ends_with("/fo2-marcus-david-pool.ogv") and FO.clip("marcus", "david", "snooker").src == "",
		"a pair with only a pool clip shows portraits in snooker, never the pool clip")
	check(FO.clip("alex", "alex", "pool").src == "" and FO.clip("alex", "marcus", "uk").src == "", "same character, or an outfit with no recordings: portraits")
	var bad_names := []
	for o in FO.RECORDED:
		for k in FO.RECORDED[o]:
			var lr: PackedStringArray = k.split(":")
			var stem: String = FO.RECORDED[o][k]
			if lr.size() != 2 or not (lr[0] in FO.CHARS) or not (lr[1] in FO.CHARS) or lr[0] == lr[1] or FO.RECORDED[o].has(lr[1] + ":" + lr[0]):
				bad_names.append("%s %s" % [o, k])
			if stem.begins_with("fo2-") and stem != "fo2-%s-%s" % [lr[0], lr[1]]:
				bad_names.append("%s %s -> %s" % [o, k, stem])
	check(bad_names.is_empty(), "each recording is listed once, for two different characters, and every fo2 file is named after its actors in recorded order %s" % [bad_names])
	if ResourceLoader.exists(FO.ceremony_clip("alex", "pool")):
		var absent := []
		for o in FO.RECORDED:
			for k in FO.RECORDED[o]:
				var src: String = FO.clip(k.split(":")[0], k.split(":")[1], o).src
				if not ResourceLoader.exists(src):
					absent.append(src.get_file())
		check(absent.is_empty(), "every face-off clip the game names is in assets/faceoff/videos %s" % [absent])
	else:
		print("  (face-off videos not in this checkout: file presence not checked)")
	# the coverage manifest is in step with the mapping (every ordered pairing, both outfits)
	var doc := FileAccess.get_file_as_string("res://docs/faceoff-coverage.md")
	var rows := 0
	for a in FO.CHARS:
		for b in FO.CHARS:
			if a == b:
				continue
			var wants := []
			for o in ["pool", "snooker"]:
				var c: Dictionary = FO.clip(a, b, o)
				var stem: String = c.src.get_file().trim_suffix("-%s.ogv" % o)
				wants.append(("video `%s`%s" % [stem, ", badges swapped" if c.swap else ""]) if c.src != "" else "portraits")
			if ("| %s | %s | %s | %s |" % [FO.META[a].name, FO.META[b].name, wants[0], wants[1]]) in doc:
				rows += 1
	var want_rows: int = FO.CHARS.size() * (FO.CHARS.size() - 1)
	var names := FO.CHARS.map(func(c): return FO.META[c].name)
	var doc_rows := 0
	for line in doc.split("\n"):
		var cells: PackedStringArray = line.split(" | ")
		if line.begins_with("| ") and cells.size() == 4 and cells[0].trim_prefix("| ") in names and cells[1] in names:
			doc_rows += 1
	check(rows == want_rows and doc_rows == want_rows, "docs/faceoff-coverage.md lists all %d pairings in both outfits as the code plays them, and no others (%d matching, %d rows)" % [want_rows, rows, doc_rows])
	# Victor-Amara was re-cut on 2026-12-17 (no backpack, ends on the handshake): a new file name, so an iPhone that
	# downloaded the old cut under the old name fetches the new one instead of playing its cached copy
	check(FO.clip("victor", "amara", "pool").src.ends_with("/fo2-victor-amara-pool.ogv") and FO.clip("amara", "victor", "snooker").src.ends_with("/fo2-victor-amara-snooker.ogv"),
		"the re-cut Victor-Amara clips have new names in both outfits")
	# Leo (added 2026-12-16): a pickable character with his own pictures, a named opponent, no videos yet
	check("leo" in FO.CHARS and FO.META.leo.name == "Leo" and FO.head("leo") != null and FO.preview("leo") != null, "Leo is a character with his badge and full-length picture")
	check(FO.opponent_char("Leo") == "leo" and Progress.opponent_meta("Leo") != null, "the computer player Leo plays as Leo")
	var old_six := ["alex", "marcus", "david", "victor", "amara", "sofia"]
	var moved := []
	for nm in ["Rafael", "Kim", "Ola", "Priya", "Tom", "Zed", "Noor", "Ivan"]:
		var h := 0
		for ch in nm:
			h = (h * 31 + ch.unicode_at(0)) & 0xffffffff
		if FO.opponent_char(nm) != old_six[h % 6]:
			moved.append(nm)
	check(moved.is_empty(), "adding Leo changes no other opponent's character %s" % [moved])
	var moved5 := []
	for nm in ["Rafael", "Kim", "Ola", "Priya", "Tom", "Zed", "Noor", "Ivan"]:
		var h := 0
		for ch in nm:
			h = (h * 31 + ch.unicode_at(0)) & 0xffffffff
		var five := old_six.filter(func(c): return c != "alex")
		if FO.opponent_char(nm, "alex") != five[h % 5] or FO.opponent_char(nm, "leo") != old_six[h % 6]:
			moved5.append(nm)
	check(moved5.is_empty(), "with the player's own character left out (as in a match), opponents look as before %s" % [moved5])
	check(FO.char_messages("leo") == ["char:alex", "char:leo"] and FO.char_messages("marcus") == ["char:marcus"] and FO.char_messages("") == ["char:alex"], "online: Leo is preceded by Alex for an older friend's phone; the first six send only themselves")
	var av_leo: Array = preload("res://core/avatars.gd").OPPONENTS.filter(func(o): return o.name == "Leo")
	check(Progress.opponent_meta("Leo").avatar == "p5" and av_leo.size() == 1 and av_leo[0].avatar == "p5", "Leo has his own round portrait (p5, not Alex's), the same in both opponent lists")
	check(FO.ceremony_clip("leo", "pool") == "" and FO.ceremony_clip("alex", "pool") != "", "no ceremony video for Leo yet (trophy still, nothing downloaded)")
	check(FO.view_info("Dmex", "leo", "Marcus", "marcus", "snooker", "", true).src == "", "a Leo pairing not recorded yet (Marcus, snooker) uses the two portraits")

	# 13. Pro Neural Coach evaluator, offline policy & TCP removal
	check(not ("tcp" in Shop.PRO_GRANTS), "TCP removed from Shop.PRO_GRANTS")
	Net._probe_override = 0
	check(not Net.is_online(), "Net.is_online() returns false when offline")
	Net._probe_override = 1
	check(Net.is_online(), "Net.is_online() returns true when online")
	Net._probe_override = -1
	var nn_sim = ClassDB.instantiate("CueSim") if ClassDB.class_exists("CueSim") else null
	check(nn_sim != null and nn_sim.has_method("eval_position"), "CueSim exposes eval_position neural evaluator")
	if nn_sim != null and nn_sim.has_method("eval_position"):
		for g_nm in ["eight", "uk", "nine", "snooker"]:
			var nr: Dictionary = nn_sim.eval_position({
				"game": g_nm,
				"cue": {"id": 0, "x": 80.0, "y": 56.0, "active": true},
				"objects": [
					{"id": 1, "x": 160.0, "y": 36.0, "active": true},
					{"id": 8 if g_nm in ["eight", "uk"] else (9 if g_nm == "nine" else 21), "x": 195.0, "y": 56.0, "active": true}
				],
				"legal": [1],
				"opp": [8 if g_nm in ["eight", "uk"] else (9 if g_nm == "nine" else 21)],
				"money": 8 if g_nm in ["eight", "uk"] else (9 if g_nm == "nine" else -1)
			})
			var lv := float(nr.get("leave", -1.0))
			var sv := float(nr.get("safety", -1.0))
			check(lv >= 0.0 and lv <= 1.0 and sv >= 0.0 and sv <= 1.0, "CueSim.eval_position valid range for " + g_nm)
		# Open natural pot vs snookered behind blocker
		var open_ev: Dictionary = nn_sim.eval_position({
			"game": "eight",
			"cue": {"id": 0, "x": 110.0, "y": 56.0, "active": true},
			"objects": [
				{"id": 1, "x": 180.0, "y": 28.0, "active": true},
				{"id": 2, "x": 170.0, "y": 82.0, "active": true},
				{"id": 8, "x": 140.0, "y": 56.0, "active": true}
			],
			"legal": [1, 2], "opp": [9], "money": 8
		})
		var hooked_ev: Dictionary = nn_sim.eval_position({
			"game": "eight",
			"cue": {"id": 0, "x": 30.0, "y": 56.0, "active": true},
			"objects": [
				{"id": 1, "x": 190.0, "y": 56.0, "active": true},
				{"id": 9, "x": 90.0, "y": 56.0, "active": true},
				{"id": 8, "x": 140.0, "y": 56.0, "active": true}
			],
			"legal": [1], "opp": [9], "money": 8
		})
		check(float(open_ev.get("leave", 0.0)) > float(hooked_ev.get("leave", 1.0)), "Neural evaluator ranks open natural leave above snookered leave")
		var safe_hook: Dictionary = nn_sim.eval_position({
			"game": "eight",
			"cue": {"id": 0, "x": 20.0, "y": 56.0, "active": true},
			"objects": [
				{"id": 1, "x": 70.0, "y": 56.0, "active": true},
				{"id": 9, "x": 190.0, "y": 56.0, "active": true},
				{"id": 8, "x": 130.0, "y": 56.0, "active": true}
			],
			"legal": [1], "opp": [9], "money": 8
		})
		var safe_open: Dictionary = nn_sim.eval_position({
			"game": "eight",
			"cue": {"id": 0, "x": 160.0, "y": 38.0, "active": true},
			"objects": [
				{"id": 1, "x": 40.0, "y": 80.0, "active": true},
				{"id": 9, "x": 195.0, "y": 20.0, "active": true},
				{"id": 8, "x": 110.0, "y": 56.0, "active": true}
			],
			"legal": [1], "opp": [9], "money": 8
		})
		check(float(safe_hook.get("safety", 0.0)) > float(safe_open.get("safety", 1.0)), "Neural evaluator ranks snooker hook above open opponent pot")

	# 14. Regression checks: Snooker cluster snookered(), set_character(""), JIT interstitial eligibility, fallback _until_dict
	Phys.set_table_profile("snooker")
	var snk_cluster_objs := [
		{"id": 1, "x": 150.0, "y": 89.0, "active": true},
		{"id": 2, "x": 190.0, "y": 89.0, "active": true},
		{"id": 19, "x": 100.0, "y": 89.0, "active": true}, # blue blocks front red 1
	]
	check(Rules.snookered({"x": 50.0, "y": 89.0}, snk_cluster_objs, [1, 2]), "snookered() detects snooker behind front red blocking back red")
	Phys.set_table_profile("eight")
	var prev_char := App.character
	App.character = "alex"
	App.set_character("")
	check(App.character == "", "App.set_character(\"\") clears character on account deletion")
	App.character = prev_char
	App.save()
	var pw_s: Dictionary = Shop.wallet.duplicate(true)
	var en_s: bool = Shop.enabled
	Shop.enabled = true
	Shop.wallet = {"matchesPlayed": 0, "matchesSinceAd": 0, "watchSinceAd": 0, "lastAdAt": 0, "adsRemoved": false, "rentals": {}}
	check(not Shop.interstitial_eligible_next("match"), "interstitial_eligible_next false on match 1 (firstFreeMatches=10)")
	Shop.wallet.matchesPlayed = 9
	Shop.wallet.matchesSinceAd = 9
	check(Shop.interstitial_eligible_next("match"), "interstitial_eligible_next true before match 10 when minGapMs elapsed")
	Shop.wallet.adsRemoved = true
	check(not Shop.interstitial_eligible_next("match"), "interstitial_eligible_next false when adsRemoved")
	Shop.wallet = pw_s
	Shop.enabled = en_s
	check(Phys._until_dict({"kind": "coachPot", "pot": 3}, [], [{"type": "pot", "ball": 3}]), "_until_dict coachPot stops on target pot")
	check(Phys._until_dict({"kind": "firstHit"}, [], [{"type": "contact", "balls": [0, 3]}]), "_until_dict firstHit stops on cue contact")

	# 15. Regression checks for QA v2 & user requests
	Phys.set_table_profile("eight")
	var kiss_obj := [{"id": 3, "x": 100.0 + Phys.R * 2.0, "y": 56.0, "active": true}]
	var kh := Guide.aim_hit_at({"x": 100.0, "y": 56.0}, 0.0, kiss_obj)
	check(kh.get("hit") != null and int(kh.hit.id) == 3, "Guide.aim_hit_at detects kissing object ball")
	check(Guide.drag_aim([108.0, 56.0], [108.0, 62.0], [100.0, 56.0], 0.0) != 0.0, "Guide.drag_aim allows close-range aiming from 8cm")
	var HUD_CLS := preload("res://scenes/game/hud.gd")
	check(HUD_CLS.EMOTES.size() == 12 and HUD_CLS.EMOTES.has("🤣"), "REACT EMOTES is balanced 4x3 (12) and retains 🤣")
	check(Rules.GAME_NAMES["uk"] == "UK 8-ball" and Net.GAME_NAMES["uk"] == "UK 8-ball", "UK 8-ball naming unified across Rules & Net")
	var co_uk := Coach.new()
	Phys.set_table_profile("eight")
	co_uk.R = Phys.R; co_uk.W = Phys.W; co_uk.H = Phys.H
	var side_close = co_uk._geom({"x": 50.0, "y": 50.0}, {"id": 12, "x": 104.0, "y": 6.0, "active": true}, 1, [{"id": 12, "x": 104.0, "y": 6.0, "active": true}])
	check(side_close != null, "Coach._geom allows close side-pocket pot (ball 12 near middle pocket)")
	Phys.set_table_profile("snooker")
	var co_snk := Coach.new()
	co_snk.snooker = true
	co_snk.M = {"game": "snooker", "phase": "colour", "turn": "human", "scores": {"human": 10, "cpu": 10}, "freeBall": null}
	check(co_snk._colour_value({"pot": 21, "cut": 10.0}) > co_snk._colour_value({"pot": 16, "cut": 10.0}) + 0.15, "Snooker COACH strongly prefers black over yellow on colour-on")
	var c_spots: Vector2 = preload("res://scenes/game/lessons.gd").card_spot_for(Vector2(1920, 864), Vector2(660, 260), [Vector2(960, 432)])
	check(absf(c_spots.y - (864.0 - 260.0) * 0.5) > 20.0, "Lessons.card_spot_for prefers edge clear of centre ball")
	var AV_CLS := preload("res://core/avatars.gd")
	var sam_av := ""
	for opp in AV_CLS.OPPONENTS:
		if opp.name == "Sam": sam_av = str(opp.avatar)
	check(sam_av != "" and sam_av != "p0", "Sam avatar no longer collides with default p0")
	Phys.set_table_profile("eight")

	print("audit_unit_checks: %d PASS, %d FAIL" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)

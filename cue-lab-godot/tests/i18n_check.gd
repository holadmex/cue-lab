extends Node
## Languages (user 2026-12-16): the phone's language picks the app language; labels show the translation,
## including text built with values ("Online (3)"); the game's own text stays English underneath.
## godot --headless --path . res://tests/i18n_check.tscn
const I18n := preload("res://core/i18n.gd")
var fails := 0
var finished := false
func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: fails += 1

## Text that sticks out of the button or panel holding it (the box: nearest Button / PanelContainer / Panel).
## The words a control shows: its text in the language, or as set when it does not translate (the player's own words).
func _shown(c: Control) -> String:
	return str(c.text) if c.auto_translate_mode == Node.AUTO_TRANSLATE_MODE_DISABLED else tr(c.text)

func _overflows(root: Node) -> Array:
	var out := []
	for c in root.find_children("*", "Control", true, false):
		if not c.is_visible_in_tree() or not (c is Label or c is Button) or str(c.text).strip_edges() == "":
			continue
		var box: Control = null
		var scroll: ScrollContainer = null   # inside a scroll list: lines below the fold are not sticking out, only too wide ones
		var q: Node = c if c is Button else c.get_parent()
		while q != null and q != root:
			if scroll == null and q is ScrollContainer:
				scroll = q
			if box == null and (q is Button or q is PanelContainer or q is Panel):
				box = q
			if box != null and scroll != null:
				break
			q = q.get_parent()
		if box == null:
			continue
		var r: Rect2 = c.get_global_rect()
		if c is Label:
			var font: Font = c.get_theme_font("font")
			var w: float = font.get_string_size(_shown(c), HORIZONTAL_ALIGNMENT_LEFT, -1, c.get_theme_font_size("font_size")).x * c.get_global_transform().get_scale().x
			if not c.autowrap_mode and w > r.size.x + 2:
				r.size.x = w   # the text is wider than the label itself
		elif c is Button:
			var font: Font = c.get_theme_font("font")
			var k: float = c.get_global_transform().get_scale().x   # a card shrunk to fit the screen
			var w: float = font.get_string_size(_shown(c), HORIZONTAL_ALIGNMENT_LEFT, -1, c.get_theme_font_size("font_size")).x * k
			var cut_short: bool = c.clip_text and c.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING and c.auto_translate_mode == Node.AUTO_TRANSLATE_MODE_DISABLED
			if w > r.size.x - 8 * k and not cut_short:   # the player's own words cut with "…" are meant; translated words must fit
				out.append(_shown(c))
			elif scroll != null and not scroll.get_global_rect().grow(3).encloses(Rect2(r.position.x, scroll.get_global_rect().position.y, r.size.x, 1)):
				out.append(_shown(c))   # a row button wider than its scroll list (second review)
			continue
		var outer := box.get_global_rect().grow(3)
		if scroll != null:
			var lane := scroll.get_global_rect().grow(3)
			if r.position.x < lane.position.x or r.end.x > lane.end.x or not scroll.get_parent_control().get_global_rect().grow(3).encloses(scroll.get_global_rect()):
				out.append(_shown(c))
		elif not outer.encloses(r):
			out.append(_shown(c))
	return out

## Shown English that may stay: names of stores and the app, prices, numbers and the test build's own notes.
func _may_stay_english(k: String) -> bool:
	return k in ["Google Play", "App Store", "the App Store", "CUE LAB", "Cue Lab", "OK", "DEV"] or k.begins_with("DEV ·") \
		or k.begins_with("Test build") or k.begins_with("Tester") or k.begins_with("Turn it off to try the store") or "Godot" in k \
		or preload("res://core/faceoff.gd").META.values().any(func(m): return m.name == k)

## Sample COACH plans for the card: a pot with spin and the next ball, a safety, a kick, a combination, and
## (snooker) a colour; the English card each gives, word for word as before stage 2b.
func _coach_plans(snooker: bool) -> Array:
	var aim := {"aim": 0.0, "tol": .2, "top": -0.6, "side": 0.3, "power": 60.0}
	return [
		# its white comes back in COACH's simulation (finish behind the 3, which the check lays at 112,14 with the
		# white at 112,40): the stroke line says the spin and what it is for (handoff D, round 37)
		aim.merged({"kind": "pot", "id": 3, "pot": 3, "cut": 10.0, "route": [3, 15], "next_checked": true, "next": {"id": 15}, "white_clean": true, "nn_tip": "Good angle",
			"aim": -90.0, "finish": {"x": 112.0, "y": 60.0}}, true),   # the 15: the longest ball name in the narrowest lane
		# the safety lines say what the shot leaves, never "no easy pot" (owner 2026-12-23); the pot passed on is not
		# named with its odds any more (owner: "lets drop this hard shot please"), even when the plan carries one
		aim.merged({"kind": "safety", "id": 11 if not snooker else 1, "opp": 0.1, "nn_tip": "Hides white", "top": 0.0, "side": 0.0, "power": 20.0, "bestPot": {"id": 8, "pocket": 5, "rate": 0.2}}, true),
		aim.merged({"kind": "safety", "id": 4, "opp": 0.1, "top": 0.0, "side": 0.0, "power": 20.0, "bestPot": {"id": 8, "pocket": 5, "rate": 0.1}}, true),
		aim.merged({"kind": "safety", "id": 4, "opp": 0.35, "top": 0.0, "side": 0.0, "power": 20.0, "bestPot": {"id": 1, "pot": 8, "pocket": 5, "rate": 0.16}}, true),
		aim.merged({"kind": "safety", "id": 4, "opp": 0.6, "top": 0.0, "side": 0.0, "power": 20.0, "bestPot": {"id": 8, "pocket": 5, "rate": 0.2}}, true),
		# snooker touching ball: the white rolled away from it (owner 2026-12-24)
		aim.merged({"kind": "safety", "id": 4, "opp": 0.1, "away": true, "top": 0.0, "side": 0.0, "power": 26.0}, true),   # at any pace: no "gently" over "medium power" (review R57-1)
		aim.merged({"kind": "pot", "hard": true, "id": 8, "pot": 8, "cut": 50.0, "top": 0.0, "side": 0.0, "power": 40.0}, true),
		aim.merged({"kind": "kick", "id": 2, "rails": 2, "top": 0.0, "side": 0.0, "power": 40.0}, true),
		aim.merged({"kind": "pot", "mode": "combo", "id": 1, "pot": 9 if not snooker else 2, "cut": 40.0, "power": 80.0}, true),
		aim.merged({"kind": "pot", "mode": "bank", "id": 6, "pot": 6, "cut": 50.0, "top": 0.4, "side": -0.3, "power": 30.0}, true),
	]
const COACH_CARD_EN := [
	"[color=#ffd76a]✦[/color] Pot the [b]red 3[/b].\n[color=#e8efe9]Draw: hit the white low and right firmly to bring it back for the maroon stripe 15.[/color]\n[color=#b9c7bd]The white stops with a good angle on the next ball.[/color]\n[color=#ffd76a]▸ Tap the blinking SPIN and set it.[/color]",
	"[color=#ffd76a]✦[/color] Play safe: hit the [b]red stripe 11[/b] and hide the white behind a ball.\n[color=#e8efe9]Hit the white in the middle softly.[/color]",
	"[color=#ffd76a]✦[/color] Play safe: hit the [b]purple 4[/b]. It leaves them no clear pot.\n[color=#e8efe9]Hit the white in the middle softly.[/color]",
	"[color=#ffd76a]✦[/color] Play safe: hit the [b]purple 4[/b]. It leaves them little to pot.\n[color=#e8efe9]Hit the white in the middle softly.[/color]",
	"[color=#ffd76a]✦[/color] Hit the [b]purple 4[/b]. Every shot here leaves them a chance; this one leaves the least.\n[color=#e8efe9]Hit the white in the middle softly.[/color]",
	"[color=#ffd76a]✦[/color] Play safe: roll the white away from the [b]purple 4[/b] it is touching. That counts as hitting it.\n[color=#e8efe9]Hit the white in the middle with medium power.[/color]",
	"[color=#ffd76a]✦[/color] Go for the [b]black 8[/b]: a safe shot here would still leave them a pot.\n[color=#e8efe9]Hit the white in the middle with medium power.[/color]",
	"[color=#ffd76a]✦[/color] Bounce the white off 2 cushions to hit the [b]blue 2[/b].\n[color=#e8efe9]Hit the white in the middle with medium power.[/color]",
	"[color=#ffd76a]✦[/color] Hit the [b]yellow 1[/b] so it knocks the [b]yellow stripe 9[/b] in.\n[color=#e8efe9]Hit the white low and right hard.[/color]\n[color=#ffd76a]▸ Tap the blinking SPIN and set it.[/color]",
	"[color=#ffd76a]✦[/color] Pot the [b]green 6[/b] off the cushion.\n[color=#e8efe9]Hit the white high and left with medium power.[/color]\n[color=#ffd76a]▸ Tap the blinking SPIN and set it.[/color]",
]

func _ready() -> void:
	# a quit from inside the app (Back on the menu used to quit it) ends the run as a failure
	tree_exiting.connect(func():
		if not finished:
			print("FAIL the app quit before the checks were done")
			get_tree().quit(1))
	check(I18n.pick("auto", "pt_BR") == "pt", "Brazilian phone -> Portuguese")
	check(I18n.pick("auto", "zh_Hans_CN") == "zh" and I18n.pick("auto", "zh_CN") == "zh" and I18n.pick("auto", "zh_SG") == "zh", "Chinese phone (mainland, Singapore) -> Simplified Chinese")
	check(I18n.pick("auto", "zh-TW") == "zh_Hant" and I18n.pick("auto", "zh_HK") == "zh_Hant" and I18n.pick("auto", "zh_Hant_MO") == "zh_Hant",
		"Taiwan / Hong Kong / Macau phone -> Traditional Chinese (it got Simplified)")
	check(I18n.pick("auto", "ar_EG") == "ar", "Arabic phone -> Arabic")
	check(I18n.pick("auto", "in_ID") == "id" and I18n.pick("auto", "id_ID") == "id", "Indonesian phone (old 'in' code too) -> Indonesian")
	check(I18n.pick("auto", "tr_TR") == "tr" and I18n.pick("auto", "it_IT") == "it" and I18n.pick("auto", "es_MX") == "es", "Turkish / Italian / Spanish phones")
	check(I18n.pick("auto", "fr_FR") == "en", "a language we do not have -> English")
	check(I18n.pick("es", "fr_FR") == "es", "a chosen language wins over the phone's")
	check(I18n.pick("en", "pt_BR") == "en", "English can be chosen on a Portuguese phone")
	check(I18n.pick("auto", "vi_VN") == "vi" and I18n.pick("auto", "th_TH") == "th" and I18n.pick("auto", "fil_PH") == "fil"
		and I18n.pick("auto", "tl_PH") == "fil", "Vietnamese / Thai / Filipino phones (Filipino's old 'tl' code too)")
	for lang in I18n.LANGS:
		if lang == "en": continue
		var d := I18n.strings(lang)
		check(d.size() >= 20, "%s has translations (%d)" % [lang, d.size()])
		# every value keeps the same %s / %d slots as its English key, or the shown numbers / names get lost
		var spec := RegEx.create_from_string("%(?:\\.\\d+)?[sdf]")
		var bad := []
		for k in d:
			if str(k).begins_with("_"): continue
			var a: Array = spec.search_all(str(k)).map(func(m): return m.get_string())
			var b: Array = spec.search_all(str(d[k])).map(func(m): return m.get_string())
			if a != b: bad.append(k)
		check(bad.is_empty(), "%s keeps every value slot (%s)" % [lang, bad.slice(0, 3)])
	# every walkthrough step, step name and title is in every language (round 26: new spin and panel wording)
	var tour := load("res://scenes/game/tour.gd")
	var tour_keys := []
	for k in tour.STEPS:
		for s in tour.STEPS[k]:
			tour_keys.append(str(s[0]))
		tour_keys.append(str(tour.TITLES[k]))
	for k in tour.TOPICS:
		tour_keys.append_array(tour.TOPICS[k])
	for lang in I18n.LANGS:
		if lang == "en": continue
		var d := I18n.strings(lang)
		var gone := tour_keys.filter(func(s): return (not d.has(s) or str(d[s]).strip_edges() == "") and s not in ["COACH", "BANK", "GUIDE"])
		check(gone.is_empty(), "%s has every walkthrough line (%s)" % [lang, gone.slice(0, 3)])
	# user 2026-12-17: the walkthroughs say SPIN blinks while your spin is off COACH's shot, and how to close panels to shoot
	var eight_txt: Array = tour.STEPS["eight"].map(func(s): return str(s[0]))
	var sn_txt: Array = tour.STEPS["snooker"].map(func(s): return str(s[0]))
	var co_txt: Array = tour.STEPS["coach"].map(func(s): return str(s[0]))
	for pair in [["eight", eight_txt], ["snooker", sn_txt], ["coach", co_txt]]:
		check(pair[1].any(func(t): return "SPIN blinks" in t and "COACH" in t), "%s walkthrough: says when SPIN blinks" % pair[0])
	for pair in [["eight", eight_txt], ["snooker", sn_txt]]:
		var at: int = pair[1].find(tour.PANELS[0])
		check(at > 0 and "Tap COACH" in pair[1][at - 1] and "×" in tour.PANELS[0] and "turn it off" in tour.PANELS[0] and tour.PANELS[1] != "coach"
			and tour.TOPICS[pair[0]][at] == "Panels", "%s walkthrough: the panels step follows COACH" % pair[0])
	var co_pan := -1
	for i in co_txt.size():
		if co_txt[i].begins_with("Too many panels?"):
			co_pan = i
	check(co_pan > 0 and co_pan < co_txt.find("Now pull and release to play the shot.") and "–" in co_txt[co_pan] and "×" in co_txt[co_pan] and "gold button" in co_txt[co_pan],
		"COACH lesson walkthrough: how to shrink the card and close SPIN comes before the shot")
	# (walkthrough_panels checks the game does what these lines say: the blinking, ×, –, the gold button, COACH off/on)
	# every sentence and word the COACH card can say is in every language, with the same {slots} and bold marks
	# (first review: the sample plans reach only some branches)
	var coach := load("res://scenes/game/coach_ai.gd")
	var card_keys := {}
	for m in RegEx.create_from_string('_t\\("((?:[^"\\\\]|\\\\.)+)"').search_all(FileAccess.get_file_as_string("res://scenes/game/coach_ai.gd")):
		card_keys[m.get_string(1)] = true
	for m in RegEx.create_from_string('_t\\(\\s*"((?:[^"\\\\]|\\\\.)+)"\\s+if').search_all(FileAccess.get_file_as_string("res://scenes/game/coach_ai.gd")):
		card_keys[m.get_string(1)] = true
	for m in RegEx.create_from_string('(?:else|if [^"]*) \\(?"((?:No|Pot|You|Bounce)[^"]*)"').search_all(FileAccess.get_file_as_string("res://scenes/game/coach_ai.gd")):
		card_keys[m.get_string(1)] = true
	for top in [-1.0, 0.0, 1.0]:
		for side in [-1.0, 0.0, 1.0]:
			card_keys[coach._hit_words(top, side)] = true
		card_keys[coach._hit_effect(top)] = true
	for pw in [10.0, 30.0, 60.0, 90.0]:
		card_keys[coach._power_words(pw)] = true
	for code in ["Opens cluster", "Good break zone", "Keeps key ball open", "Good angle", "Backup pot ready", "Hides white", "Safe to baulk", "Tough reply", "Better position than the easier pot"]:
		card_keys[coach._plain_tip(code)] = true
	for w in ["white", "yellow", "blue", "red", "purple", "orange", "green", "maroon", "black", "brown", "pink", "{colour} stripe", "."]:
		card_keys[w] = true
	for k in coach.PURPOSE.values():
		card_keys[k] = true
	card_keys.erase("")
	var slot_re := RegEx.create_from_string("\\{[a-z]+\\}")
	var slots_of := func(t: String) -> Array:
		var a: Array = slot_re.search_all(t).map(func(m): return m.get_string())
		a.sort()
		return a
	for lang in I18n.LANGS:
		if lang == "en": continue
		var d := I18n.strings(lang)
		var gaps := []
		for k in card_keys:
			if not d.has(k) or slots_of.call(k) != slots_of.call(str(d[k])) or str(k).count("[b]") != str(d[k]).count("[b]") or str(k).count("[/b]") != str(d[k]).count("[/b]") or str(d[k]).contains("%"):
				gaps.append(k)
		check(card_keys.size() >= 60 and gaps.is_empty(), "%s: all %d COACH card texts are translated with their slots %s" % [lang, card_keys.size(), gaps.slice(0, 3)])
	# the friends screen's online words and server errors, and the text field's edit bar (second review: never on
	# screen in this offline test run)
	var net_words: Array = Net.ON_WORDS.values() + Net.ERRORS.values() + ["Could not do that. Please try again.", "Friend", "Offline", "Paste", "Copy", "Select all", "Cut"]
	for lang in I18n.LANGS:
		if lang == "en": continue
		var d := I18n.strings(lang)
		var none: Array = net_words.filter(func(k): return not d.has(k))
		check(none.is_empty(), "%s: friends' online words, server errors and the edit bar are translated %s" % [lang, none.slice(0, 3)])
	# stage 3: every AI COACH answer is in every language, and a question typed in the language finds its answer
	var KB := preload("res://core/coach_knowledge.gd")
	var kb_src := FileAccess.get_file_as_string("res://core/coach_knowledge.gd")
	var answers := {}
	for m in RegEx.create_from_string('"([A-Z0-9][^"]{24,})"').search_all(kb_src):
		if " " in m.get_string(1):
			answers[m.get_string(1)] = true
	var backspin: String = KB.answer("how do I play backspin", "eight", "en")
	var asked := {"pt": "como faço efeito para trás?", "es": "¿cómo hago retroceso?", "ar": "كيف أعمل الدوران الخلفي؟", "tr": "geri falso nasıl yapılır",
		"id": "bagaimana cara tarik?", "it": "come si fa l'effetto indietro?", "zh": "怎么打缩杆", "zh_Hant": "怎麼打縮桿",
		"vi": "làm sao đánh kéo lùi?", "th": "ตีลูกดึงยังไง", "fil": "paano pabalikin ang puti?"}
	var rules: String = KB.answer("rules", "eight", "en")
	var rules_asked := {"pt": "regras", "es": "reglas", "ar": "القواعد", "tr": "kurallar", "id": "aturan", "it": "regole", "zh": "规则", "zh_Hant": "規則",
		"vi": "luật chơi", "th": "กติกา", "fil": "patakaran"}
	check(backspin.begins_with("Hit the white below centre") and KB.answer("how do I play backspin", "eight", "pt") == backspin,
		"English questions find the same answers in every language (%s)" % backspin.left(30))
	for lang in I18n.LANGS:
		if lang == "en": continue
		var d := I18n.strings(lang)
		var untold: Array = answers.keys().filter(func(k): return not d.has(k))
		var found: String = KB.answer(asked[lang], "eight", lang)
		var found_rules: String = KB.answer(rules_asked[lang], "eight", lang)
		check(answers.size() >= 60 and untold.is_empty() and found == backspin and found_rules == rules,
			"%s: all %d AI COACH answers translated, and \"%s\" / \"%s\" find their answers (missing %s; got \"%s\", \"%s\")" % [lang, answers.size(),
			asked[lang], rules_asked[lang], untold.slice(0, 2), found.left(30), found_rules.left(30)])
	check(KB.answer("serbest top", "snooker", "tr") == KB.answer("free ball", "snooker", "en") and KB.answer("sesi kapat", "eight", "tr") == KB.answer("sound", "eight", "en"),
		"Turkish words match at the start of a word (\"serbest\" is not \"seri\")")
	# words that are inside other words, common words and cue words do not pull a question to the wrong answer (first review)
	var en_ask := func(q: String, g := "eight") -> String: return KB.answer(q, g, "en")
	var same := {["id", "what is the contact point"]: en_ask.call("what is the contact point"), ["tr", "how long is a session"]: en_ask.call("how long is a session"),
		["it", "best of three series"]: en_ask.call("best of three series"), ["pt", "como mirar com o taco"]: en_ask.call("aiming"),
		["zh", "球杆怎么瞄准"]: en_ask.call("aiming"), ["pt", "regras do snooker"]: en_ask.call("rules", "snooker"),
		["it", "regole 9-ball"]: en_ask.call("rules", "nine"), ["zh", "犯规分值"]: en_ask.call("snooker foul"),
		["es", "es falta si ninguna bola toca la banda"]: en_ask.call("is it a foul if no ball reaches a cushion"),
		["tr", "kurallar"]: en_ask.call("rules"), ["zh", "连胜怎么算"]: en_ask.call("streak"),
		# second review: Arabic with and without ال, joined prefixes, spelling variants and Arabic digits; punctuation;
		# capitals (Turkish I); no accents; Indonesian -nya; the other Chinese script; two rule words together
		["ar", "والقواعد"]: en_ask.call("rules"), ["ar", "كيف ألعب بالدوران الخلفي"]: en_ask.call("backspin"), ["ar", "كيف أستخدم المتجر"]: en_ask.call("cue shop"),
		["ar", "ما هي قواعد السنوكر"]: en_ask.call("snooker rules"), ["ar", "قواعد الكرة ٩"]: en_ask.call("9 ball rules"), ["ar", "الاعدادات"]: en_ask.call("settings"),
		["ar", "الدوران الخلفى"]: en_ask.call("backspin"), ["ar", "للأصدقاء"]: en_ask.call("friend"), ["es", "¡Reglas!"]: en_ask.call("rules"),
		["pt", "(regras)"]: en_ask.call("rules"), ["pt", "bola-8"]: en_ask.call("8 ball"), ["tr", "ÇIKIŞ NASIL"]: en_ask.call("leave"),
		["es", "leccion"]: en_ask.call("lesson"), ["pt", "configuracoes"]: en_ask.call("settings"), ["tr", "cikis"]: en_ask.call("leave"),
		["id", "aturannya apa"]: en_ask.call("rules"), ["id", "temanku"]: en_ask.call("friend"), ["zh", "規則"]: en_ask.call("rules"),
		["zh_Hant", "缩杆"]: en_ask.call("backspin"), ["zh", "8球规则"]: en_ask.call("8 ball rules"), ["pt", "regras e faltas"]: en_ask.call("rules"),
		["zh", "犯规规则"]: en_ask.call("foul"), ["tr", "sesler"]: en_ask.call("sound"),
		# round 33: Vietnamese typed without its marks, Thai words inside a sentence, Filipino with a game named
		["vi", "luat choi"]: en_ask.call("rules"), ["vi", "LÀM SAO KEO LUI"]: en_ask.call("backspin"), ["vi", "cửa hàng cơ ở đâu"]: en_ask.call("cue shop"),
		["vi", "luật bi 9"]: en_ask.call("9 ball rules"), ["th", "กติกาสนุกเกอร์คืออะไร"]: en_ask.call("snooker rules"),
		["th", "อยากเปิดเสียง"]: en_ask.call("sound"), ["fil", "patakaran sa snooker"]: en_ask.call("rules", "snooker"),
		["fil", "paano mag-banda"]: en_ask.call("bank"), ["fil", "Mga Aralin"]: en_ask.call("lesson"),
		["fil", "is it a foul if no ball reaches a cushion"]: en_ask.call("is it a foul if no ball reaches a cushion"),
		["vi", "luật 8 bóng"]: en_ask.call("8 ball rules"), ["th", "กติกา 9บอล"]: en_ask.call("9 ball rules"),
		["th", "สนุ้กคืออะไร"]: en_ask.call("snooker"), ["vi", "danh bang the nao"]: en_ask.call("bank"),
		["th", "ฟาวล์ไหมถ้าลูกไม่โดนชิ่ง"]: en_ask.call("is it a foul if no ball reaches a cushion"), ["vi", "lỗi là gì"]: en_ask.call("foul"),
		["th", "กฎ 8 บอล"]: en_ask.call("8 ball rules"), ["th", "กฎคืออะไร"]: en_ask.call("rules"), ["th", "กติกา ๙ บอล"]: en_ask.call("9 ball rules"), ["th", "สนุ๊กเกอร์"]: en_ask.call("snooker"),
		["vi", "lua\u0323\u0302t cho\u031Bi"]: en_ask.call("rules"), ["th", "แทงชิ่งยังไง"]: en_ask.call("bank"),
		["th", "สกรูยังไง"]: en_ask.call("backspin"), ["th", "ลูกขาวตก"]: en_ask.call("scratch"), ["th", "ไซด์"]: en_ask.call("side spin")}
	var kb_wrong := []
	for k in same:
		var got: String = KB.answer(k[1], "eight", k[0])
		if got != same[k]: kb_wrong.append("%s \"%s\": %s" % [k[0], k[1], got.left(24)])
	var not_this := {["ar", "كيف أسحب الكرة البيضاء"]: en_ask.call("backspin"), ["ar", "كيف أنسحب من المباراة"]: en_ask.call("backspin"),
		["ar", "أخطأت الضربة لماذا"]: en_ask.call("rules"), ["zh", "连续犯规会怎样"]: en_ask.call("streak"), ["pt", "quanto tempo dura a partida"]: en_ask.call("timer"),
		["tr", "sürekli faul"]: en_ask.call("timer"), ["pt", "quantas bolas faltam"]: en_ask.call("rules"), ["id", "tarik stik untuk tenaga"]: en_ask.call("cue shop"),
		["ar", "درست القواعد"]: en_ask.call("lesson"), ["tr", "whose fault is it"]: en_ask.call("rules"), ["pt", "como jogar sinuca"]: en_ask.call("snooker"),
		["pt", "o que fazer em seguida"]: en_ask.call("follow"), ["id", "bola keluar meja"]: en_ask.call("leave"),
		["vi", "lúc nào thì đánh"]: en_ask.call("power"), ["vi", "bằng cách nào"]: en_ask.call("bank"), ["th", "ขอบคุณครับ"]: en_ask.call("bank"),
		["fil", "mahirap ba"]: en_ask.call("difficulty"), ["vi", "đánh bằng gậy nào"]: en_ask.call("bank"),
		["vi", "đánh đúng bi"]: en_ask.call("stun"), ["vi", "bi bị lùi lại"]: en_ask.call("backspin"),
		["vi", "đánh theo luật"]: en_ask.call("follow"), ["vi", "bi bị lỗi"]: en_ask.call("foul"),
		["th", "เซฟเกมยังไง"]: en_ask.call("safety"), ["th", "ลูกขาวกระเด็นออกจากโต๊ะ"]: en_ask.call("leave"),
		["th", "ต้องแทงลูกตามลำดับไหม"]: en_ask.call("follow"), ["th", "ลูกต้องชนชิ่งไหม"]: en_ask.call("bank"),
		["vi", "điểm ngắm ở đâu"]: en_ask.call("snooker points"), ["vi", "điểm của COACH là gì"]: en_ask.call("snooker points"),
		["th", "ลูกหยุดนิ่งเมื่อไหร่"]: en_ask.call("stun"), ["fil", "pabalik sa menu"]: en_ask.call("backspin"),
		["fil", "kailangan bang tumama sa banda"]: en_ask.call("bank")}
	# a phrase that stands for nothing is used up and adds no word (second review)
	if KB.native_words("กติกา ลูกตามลำดับ", "th") != "rules":
		kb_wrong.append("th \"กติกา ลูกตามลำดับ\" gave %s" % KB.native_words("กติกา ลูกตามลำดับ", "th"))
	for k in not_this:
		if KB.answer(k[1], "eight", k[0]) == not_this[k]: kb_wrong.append("%s \"%s\" took the wrong answer" % [k[0], k[1]])
	# a suggested topic typed in the language finds the topic's answer (a rules topic may give that game's rules;
	# a bare word for "cue" is left out on purpose: "球杆怎么瞄准" is about aiming)
	var topic_games := {"Push out": "nine", "Snooker points": "snooker", "Free ball": "snooker", "8-ball rules": "eight", "UK rules": "uk"}
	for lang in I18n.LANGS:
		if lang == "en": continue
		I18n.apply(lang)
		for t in preload("res://scenes/ui/coach_chat.gd").TOPICS:
			if t == "Cue Shop": continue
			var g: String = topic_games.get(t, "eight")
			var typed_t := tr(t)
			var got: String = KB.answer(typed_t, "eight" if t == "UK rules" else g, lang)
			if got != en_ask.call(t, g) and not (t.ends_with("rules") and got == en_ask.call("rules", g)):
				kb_wrong.append("%s topic \"%s\": %s" % [lang, typed_t, got.left(24)])
	I18n.apply("en")
	check(kb_wrong.is_empty(), "AI COACH words in each language find the right answer, and not one inside another word %s" % [kb_wrong])
	# Arabic counts: 1, 2 (dual), 3 to 10, 11 and up each have their own wording
	I18n.apply("ar")
	check(tr("1 day") == "يوم واحد" and tr("2 days") == "يومان" and tr("5 days") == "5 أيام" and tr("12 days") == "12 يوماً" and tr("103 days") == "103 أيام"
		and tr("🔥 15-day streak") == "🔥 15 يوماً متتالياً" and tr("Carbon cue ready · 20 hours remaining") == "عصا Carbon جاهزة · متبقٍ 20 ساعة"
		and tr("45 points") == "45 نقطة" and tr("7 points") == "7 نقاط"
		and tr("Carbon cue ready · 1 hour remaining") == "عصا Carbon جاهزة · متبقية ساعة واحدة" and tr("Carbon cue ready · 2 hours remaining") == "عصا Carbon جاهزة · متبقٍ ساعتان",
		"Arabic plurals: %s / %s / %s / %s" % [tr("2 days"), tr("5 days"), tr("12 days"), tr("🔥 15-day streak")])
	I18n.apply("pt")
	check(tr("12 days") == "12 dias", "a language without an 11-and-up form keeps its one plural (%s)" % tr("12 days"))
	I18n.apply("en")
	# every language: menu and Settings text fits inside its button / panel (phone shape)
	get_tree().root.size = Vector2i(1920, 864)
	App.OFFLINE = true
	for lang in I18n.LANGS:
		I18n.apply(lang)
		var menu: Node = load("res://scenes/menu/menu.tscn").instantiate()
		add_child(menu)
		await get_tree().create_timer(1.0).timeout
		if menu.has_method("_close"): menu._close()
		await get_tree().process_frame
		var over := _overflows(menu)
		menu._open("settings")
		await get_tree().create_timer(.4).timeout
		over.append_array(_overflows(menu))
		check(over.is_empty(), "%s: menu and Settings text fits its box %s" % [lang, over.slice(0, 4)])
		# the whole Settings card on screen, Done included, also after the screen is laid out again (a font arriving
		# on the phone put the card back to full size); the Language button in the language
		await get_tree().create_timer(.4).timeout
		for cc in menu.find_children("*", "CenterContainer", true, false):
			cc.queue_sort()
		await get_tree().process_frame
		await get_tree().process_frame
		var done: Array = menu.find_children("*", "Button", true, false).filter(func(b): return b.text == "Done")
		var screen := Rect2(Vector2.ZERO, Vector2(get_tree().root.size))
		var lang_b: Button = menu.find_child("Language", true, false)
		check(done.size() == 1 and screen.encloses(done[0].get_global_rect()) and lang_b.text.begins_with(TranslationServer.translate("Phone language")),
			"%s: Settings fits the phone screen (Done at %s) and the Language button reads \"%s\"" % [lang, done[0].get_global_rect().end.y if done.size() else -1, lang_b.text])
		# stage 2b: streaks, store, cue shop, guide, friends and the AI COACH chat are in the language and fit
		# (shown text with no translation is logged while the screens are open; names, prices and test-build notes may stay)
		var log_to = I18n._loaded   # null in English: nothing to translate
		if log_to != null:
			log_to.misses = {}
			log_to._cache.clear()   # text the menu already looked up is looked up again and logged (first review)
		var screen_over := []
		# a chat the player typed in English stays as typed and is cut short with "…" (CI: earlier suites leave one; round 10 CI)
		var seeded := FileAccess.open("user://coach_chats.json", FileAccess.WRITE)
		seeded.store_string(JSON.stringify([{"title": "How does backspin work when the white is far from the object ball?", "game": "eight",
			"msgs": [["How does backspin work when the white is far from the object ball?", "Hit the white below centre and it comes back after the hit. Hit harder when the white is far from the ball."]]}]))
		seeded.close()
		for what in ["streaks", "store", "shop", "guide", "friends", "coach"]:
			menu._close()
			await get_tree().process_frame
			menu._open(what)
			await get_tree().create_timer(.5).timeout
			screen_over.append_array(_overflows(menu).map(func(t): return "%s: %s" % [what, t]))
		var left: Array = log_to.misses.keys().filter(func(k): return not _may_stay_english(str(k))) if log_to != null else []
		if log_to != null: log_to.misses = null
		menu._close()
		check(left.is_empty() and screen_over.is_empty(), "%s: streaks, store, cue shop, guide, friends and chat are translated and fit (English %s, sticking out %s)" % [lang, left.slice(0, 4), screen_over.slice(0, 3)])
		menu.queue_free()
		await get_tree().process_frame
		# the first screen of a new player: "Create your profile" (it stayed English on the iPhone, 2026-12-16)
		var host := Control.new()
		host.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(host)
		var names: Array = preload("res://core/faceoff.gd").META.values().map(func(m): return m.name)
		var english := []
		var prof_over := []
		# the new player's editor (with its username warning showing), then the profile view (first review R3)
		var keep_char: String = App.character
		var keep_me = Net.friends.me
		for pass_no in 3:
			var view := pass_no == 0
			if pass_no == 2:   # a player with a character and a friend tag: "Change", "Character: …", "Friend tag: …"
				App.character = "victor"
				Net.friends.me = {"tag": "Home"}
			preload("res://scenes/ui/profile.gd").open(host, func(): pass, func(_e): pass, false, view)
			await get_tree().create_timer(.4).timeout
			if view:
				for b in host.find_children("*", "Button", true, false):
					if b.text == "Continue":
						b.pressed.emit()   # no username yet: the rules for a username show
				await get_tree().process_frame
			for c in host.find_children("*", "Control", true, false):
				var shown := ""
				if (c is Label or c is Button) and c.is_visible_in_tree():
					shown = str(c.text)
				elif c is LineEdit:
					shown = str(c.placeholder_text)
				if lang != "en" and shown.strip_edges() != "" and shown not in names and shown != "×" and not shown.is_valid_int() and tr(shown) == shown:
					english.append(shown)
				if pass_no == 2 and shown.begins_with("Character: ") and ("Veteran Pro" in shown or not tr(shown).ends_with("Victor")):
					english.append(tr(shown))   # the name only, no picker words after it (F19)
				if shown.begins_with("Friend tag") and not tr(shown).ends_with("Home"):
					english.append(tr(shown))   # the tag is shown as written
			prof_over.append_array(_overflows(host).filter(func(t): return t not in names))   # a name sits under its face button
			for c in host.get_children():
				c.queue_free()
			await get_tree().process_frame
		App.character = keep_char
		Net.friends.me = keep_me
		check(english.is_empty() and prof_over.is_empty(), "%s: the new player's profile screen is translated and fits %s %s" % [lang, english.slice(0, 3), prof_over.slice(0, 3)])
		host.queue_free()
		await get_tree().process_frame
		# the game screen (stage 2): score bar, buttons, messages fit their boxes
		App.launch = {"game": "eight" if lang != "zh" else "snooker", "mode": "cpu", "level": "medium", "cue": "oak"}
		var g8: Node = load("res://scenes/game/game.tscn").instantiate()
		add_child(g8)
		await get_tree().create_timer(1.5).timeout
		var hud_over := _overflows(g8)
		check(hud_over.is_empty(), "%s: game screen text fits its box %s" % [lang, hud_over.slice(0, 4)])
		# the AI COACH card, sentence by sentence in the language (stage 2b), and word for word as before in English
		var card_txt := []
		var kept := [g8.objects.duplicate(true), g8.cue.duplicate()]   # put back after the card checks (first review R37-13)
		for b in g8.objects:   # the first sample's 3 and white where its finish means "back" (see _coach_plans)
			if int(b.id) == 3:
				b.x = 112.0
				b.y = 14.0
				b.active = true
		g8.cue = {"x": 112.0, "y": 40.0, "id": 0, "active": true}
		for plan in _coach_plans(lang == "zh"):
			g8.ai.on = true
			g8.ai.busy = false
			g8.ai.plan = plan
			g8.ai.show()
			card_txt.append(str(g8.hud.coach_text.text))
		var plain := RegEx.create_from_string("\\[/?[a-z]+(=[^\\]]*)?\\]")
		var en_words := RegEx.create_from_string("\\b(the|white|Pot|Hit|cushions?|softly|firmly|hard|power|Next|play|safe|stripe|yellow|blue|red|green|purple|orange|maroon|black|brown|pink|colours?|First|tap|and|so)\\b")
		var stuck := card_txt.map(func(t): return plain.sub(t, "", true)).filter(func(t): return en_words.search(t) != null)
		if lang == "en":
			check(card_txt == COACH_CARD_EN, "the English COACH card reads as before %s" % [card_txt])
		else:
			check(stuck.is_empty() and card_txt.size() == COACH_CARD_EN.size() and card_txt.all(func(t): return "[b]" in t or "COACH" in t),
				"%s: the COACH card is in the language %s" % [lang, stuck.slice(0, 2)])
		# the card stays in its lane between the power bar and the buttons (second review: long lines were unchecked)
		var lane_w := Vector2(230 - 2, get_tree().root.size.x - 200 + 2)
		var wide := []
		for plan in _coach_plans(lang == "zh"):
			g8.ai.plan = plan
			g8.ai.show()
			g8.hud.coach_card.reset_size()
			var cr: Rect2 = g8.hud.coach_card.get_global_rect()
			if cr.position.x < lane_w.x or cr.end.x > lane_w.y:
				wide.append("%s %.0f-%.0f" % [plan.kind, cr.position.x, cr.end.x])
			if cr.size.y > get_tree().root.size.y * .4:   # the odds line made safety cards ~100 px taller (review F55-1)
				wide.append("%s %.0f px tall" % [plan.kind, cr.size.y])
		check(wide.is_empty(), "%s: the COACH card fits between the power bar and the buttons, under 40%% of the screen high %s" % [lang, wide])
		g8.objects = kept[0]
		g8.cue = kept[1]
		if lang == "tr":   # every line of the card starts with a capital (the odds line starts with the ball's name)
			check(card_txt.all(func(t): return Array(plain.sub(t, "", true).split("\n")).all(func(l): return l == "" or l.substr(0, 1) == l.substr(0, 1).to_upper())),
				"tr: every COACH card line starts with a capital %s" % [card_txt.slice(1, 2)])
		if lang in ["zh", "zh_Hant"]:
			check(card_txt.all(func(t): return not plain.sub(t, "", true).contains(".") and not t.contains("。 ")),
				"%s: the COACH card ends its sentences with the Chinese full stop, no space after it %s" % [lang, card_txt.slice(0, 1)])
		g8.queue_free()
		await get_tree().process_frame
	I18n.apply("pt")
	var l := Label.new()
	add_child(l)
	l.text = "Practice"
	check(l.text == "Practice" and tr("Practice") != "Practice", "a label keeps English underneath and shows Portuguese (%s)" % tr("Practice"))
	check(tr("All (3)") == "Todos (3)" and tr("Challenge Ayo") == "Desafiar Ayo", "text built with a value is translated with it (%s, %s)" % [tr("All (3)"), tr("Challenge Ayo")])
	var chip = load("res://scenes/game/hud.gd").PlayerChip.new()
	chip.who = "You"
	chip.text = "Open table"
	var named = load("res://scenes/game/hud.gd").PlayerChip.new()
	named.who = "Snow"
	check(chip.shown_name() == "Você" and chip.shown_text() == "Mesa aberta" and named.shown_name() == "Snow",
		"the drawn player cards are in the language, names as written (%s, %s, %s)" % [chip.shown_name(), chip.shown_text(), named.shown_name()])
	chip.free()
	named.free()
	check(tr("Something we never translated") == "Something we never translated", "untranslated text stays English")
	check(tr("Wrong ball first · 4 points to Alex · their turn") == "Bola errada primeiro · 4 pontos para Alex · vez do adversário",
		"a message made of parts is translated part by part (%s)" % tr("Wrong ball first · 4 points to Alex · their turn"))
	check(tr("Cue ball foul. Your turn · table as it lies.") == "Falta da bola branca. Sua vez · mesa como está.",
		"the most specific pattern wins over the catch-all (%s)" % tr("Cue ball foul. Your turn · table as it lies."))
	check(tr("Scratch. Your turn · table as it lies.") == "Branca encaçapada. Sua vez · mesa como está.",
		"a scratch is called Scratch in the language (%s)" % tr("Scratch. Your turn · table as it lies."))
	# first review of round 7
	check(tr("Potted 3, 5 · your shot") == "Encaçapou 3, 5 · sua tacada",
		"a value stays inside its own part (R7-1: %s)" % tr("Potted 3, 5 · your shot"))
	check(tr("No clean pot to the top left from here") == "Daqui não há encaçapada limpa na superior esquerda" and tr("Time up · Wrong ball first") == "Tempo esgotado · Bola errada primeiro"
		and tr("Yours was 1.5 cm too thin · green suggests bottom right") == "O seu ficou 1.5 cm fino demais · o verde sugere inferior direita",
		"the Coach's pocket and timer messages are translated (R7-5: %s / %s)" % [tr("No clean pot to the top left from here"), tr("Yours was 1.5 cm too thin · green suggests bottom right")])
	check(tr("Scratch") == "Branca encaçapada" and tr("Nominated: Red ball") == "Escolhida: Vermelha",
		"scratch says the white went in, the snooker red is a ball (R7-3/6: %s, %s)" % [tr("Scratch"), tr("Nominated: Red ball")])
	var game_src := FileAccess.get_file_as_string("res://scenes/game/game.gd")
	check(not game_src.contains('COLOUR_NAMES.get(int(nom), "Red")') and not game_src.contains('COLOUR_NAMES.get(int(b.id), "Red")'),
		"the game names a snooker red \"Red ball\", not the colour word (R7-6)")
	check(tr("Mr. Smith") == "Mr. Smith", "a catch-all with nothing translated leaves the text alone (R7-4: %s)" % tr("Mr. Smith"))
	I18n.keep_name("Home")
	I18n.keep_name("Red")
	check(tr("New frame · Home breaks") == "Novo frame · Home abre" and tr("4 points to Red") == "4 pontos para Red",
		"a player called Home or Red keeps the name inside messages (R7-2: %s, %s)" % [tr("New frame · Home breaks"), tr("4 points to Red")])
	check(tr("Home") == "Início", "the word itself is still translated where it is not a name")
	# second review: the messages exactly as the rules and the game write them
	check(tr("Wrong ball first. 4 points to Alex · Alex's turn") == "Bola errada primeiro. 4 pontos para Alex · Vez de Alex",
		"a foul message as the rules write it (%s)" % tr("Wrong ball first. 4 points to Alex · Alex's turn"))
	check(tr("Foul: Wrong ball first. Alex's turn.") == "Falta: Bola errada primeiro. Vez de Alex." and tr("Your turn.") == "Sua vez."
		and tr("Alex's turn — ball in hand.") == "Vez de Alex — bola na mão." and tr("Alex wins the frame.") == "Alex venceu o frame.",
		"sentences ending in a full stop are translated (%s / %s)" % [tr("Foul: Wrong ball first. Alex's turn."), tr("Alex wins the frame.")])
	check(tr("New frame · Alex breaks · You 2 – 1 Alex") == "Novo frame · Alex abre · Você 2 – 1 Alex"
		and tr("Frame complete · 45 points") == "Frame concluído · 45 pontos",
		"a longer message keeps its known parts whole (%s / %s)" % [tr("New frame · Alex breaks · You 2 – 1 Alex"), tr("Frame complete · 45 points")])
	check(tr("Wrong ball first. 4 points to you · Your turn") == "Bola errada primeiro. 4 pontos para você · Sua vez",
		"points to you reads as a sentence (%s)" % tr("Wrong ball first. 4 points to you · Your turn"))
	I18n.keep_name("Mr. Smith")
	check(tr("Mr. Smith's turn · solids") == "Vez de Mr. Smith · lisas" and tr("4 points to Mr. Smith") == "4 pontos para Mr. Smith",
		"a name with a full stop stays one name (%s / %s)" % [tr("Mr. Smith's turn · solids"), tr("4 points to Mr. Smith")])
	var friends_src := FileAccess.get_file_as_string("res://scenes/menu/menu.gd")
	check(friends_src.contains("func _fr_row(") and friends_src.contains("App.I18n.keep_name(title)"),
		"friends' names are kept as written from the friends list on")
	var loop = I18n.Patterned.new()
	loop.setup({"%s": "[%s]"})
	check(str(loop._get_message(&"abc", &"")) == "[abc]", "a pattern that is only a value does not loop for ever (R7-7)")
	I18n.apply("tr")
	check(tr("Wrong ball first · 4 points to Alex · their turn") == "Önce yanlış top · 4 puan Alex için · sıra rakipte",
		"Turkish keeps each part in its own order (R7-1: %s)" % tr("Wrong ball first · 4 points to Alex · their turn"))
	check(tr("4 points to Alex · Alex's turn") == "4 puan Alex için · Sıra Alex oyuncusunda",
		"a name slot does not swallow the next part (R7-1: %s)" % tr("4 points to Alex · Alex's turn"))
	I18n.apply("zh")
	check(tr("Mr. Jones") == "Mr. Jones", "Chinese leaves an untranslated full stop alone (R7-4: %s)" % tr("Mr. Jones"))
	I18n.keep_name("Dr. No")
	check(tr("Dr. No wins.") == "Dr. No 获胜。" and tr("4 points to Mr. Smith") == "4 分给Mr. Smith",
		"Chinese keeps a player's full stop (%s / %s)" % [tr("Dr. No wins."), tr("4 points to Mr. Smith")])
	# Thai ends a sentence with a space, not a full stop (round 33): messages joined from parts read without one
	I18n.apply("th")
	var th_join := tr("Wrong ball first. 4 points to Alex · Alex's turn")
	check(th_join == "ชนผิดลูกก่อน 4 แต้มให้ Alex · ตาของ Alex" and tr("Your turn.") == "ตาของคุณ" and tr("Dr. No wins.") == "Dr. No ชนะ",
		"Thai joins sentences with a space (%s / %s / %s)" % [th_join, tr("Your turn."), tr("Dr. No wins.")])
	# the streak pill spells out days and wins: one letter each was a riddle on the phone (first review)
	check(tr("7d · 1W") == "7 วัน · ชนะ 1", "Thai streak pill reads in words (%s)" % tr("7d · 1W"))
	I18n.apply("pt")
	# picking a language in Settings changes what is already on screen (first review 2026-12-16: it stayed English)
	App.set_language("en")
	var shown := UI.label("Practice", 30)
	add_child(shown)
	await get_tree().process_frame
	var en_w := shown.get_minimum_size().x
	App.set_language("pt")
	await get_tree().process_frame
	var pt_ref := UI.label("Treino", 30)
	add_child(pt_ref)
	await get_tree().process_frame
	check(absf(shown.get_minimum_size().x - pt_ref.get_minimum_size().x) < 1.0 and absf(shown.get_minimum_size().x - en_w) >= 1.0,
		"a label already on screen switches language (%.0f px, Treino %.0f px, Practice %.0f px)" % [shown.get_minimum_size().x, pt_ref.get_minimum_size().x, en_w])
	shown.queue_free()
	pt_ref.queue_free()
	# ...and the menu behind Settings is built again in it: words fitted to the new language, Settings still open
	App.set_language("en")
	var home: Node = load("res://scenes/menu/menu.tscn").instantiate()
	get_tree().root.add_child(home)
	get_tree().current_scene = home
	await get_tree().create_timer(1.0).timeout
	if home.has_method("_close"): home._close()
	home._open("settings")
	await get_tree().create_timer(.4).timeout
	# the language list: every choice on screen at once, big enough to tap, words inside their buttons
	# (phone 2026-12-16: the drop-down was tiny, ran off the bottom and could not scroll)
	var lang_b: Button = home.find_child("Language", true, false)
	lang_b.pressed.emit()
	await get_tree().create_timer(.4).timeout
	var card: Node = home.find_child("LanguagePicker", true, false)
	var screen := Rect2(Vector2.ZERO, Vector2(get_tree().root.size))
	var choices: Array = card.find_children("Lang_*", "Button", true, false) if card != null else []
	var off_screen := choices.filter(func(c): return not screen.encloses(c.get_global_rect()))
	var small := choices.filter(func(c): return c.size.y < 64 or c.get_theme_font_size("font_size") < 24)
	check(choices.size() == I18n.LANGS.size() + 1 and off_screen.is_empty() and small.is_empty() and _overflows(card).is_empty(),
		"the language list shows all %d choices on screen, large, words inside (off screen %s, small %s)" % [choices.size(), off_screen.map(func(c): return c.name), small.map(func(c): return c.name)])
	check(card != null and card.find_child("Lang_zh", true, false).language == "zh_CN" and card.find_child("Lang_zh_Hant", true, false).language == "zh_TW",
		"the Chinese choice is marked Chinese, so a phone in another language draws it with its Chinese font")
	# Back with the list open takes the list away with Settings (second review: it was left on screen)
	# as the phone sends one press: twice, 3 ms apart, to App and then the menu
	get_tree().root.propagate_notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	get_tree().root.propagate_notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	await get_tree().create_timer(.3).timeout
	check(home.find_child("LanguagePicker", true, false) == null and home.find_child("Language", true, false) == null,
		"Back closes Settings and the language list together, and the app stays open")
	home._open("settings")
	await get_tree().create_timer(.4).timeout
	home.find_child("Language", true, false).pressed.emit()
	await get_tree().create_timer(.4).timeout
	card = home.find_child("LanguagePicker", true, false)
	var pt_choice: Button = card.find_child("Lang_pt", true, false)
	pt_choice.pressed.emit()
	await get_tree().create_timer(1.5).timeout
	var now := get_tree().current_scene
	var reopened: bool = now != null and now != home and now.find_child("Language", true, false) != null
	var after: Array = _overflows(now) if now != null else ["no menu"]
	check(reopened and after.is_empty() and I18n.active == "pt",
		"a new language rebuilds the menu with Settings open, and its words fit (rebuilt %s, sticking out %s)" % [reopened, after.slice(0, 3)])
	if now != null: now.queue_free()
	# a language picked during a game: Settings is built again in it (second review: words kept the old fit)
	App.set_language("en")
	App.launch = {"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"}
	var g: Node = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(2.0).timeout
	g._open_settings()
	await get_tree().create_timer(.4).timeout
	var first = g.modal
	App.set_language("pt")
	g._apply_setting("language")
	await get_tree().create_timer(.5).timeout
	check(g.modal != null and first != null and g.modal.root != first.root and is_instance_valid(g.modal.root) and g.modal.root.is_inside_tree(),
		"a new language during a game builds Settings again")
	g.queue_free()
	await get_tree().process_frame
	# a name is shown as written ("Snow" stays "Snow" in Portuguese)
	var who: Label = UI.raw(UI.label("Snow", 30))
	var cloth: Label = UI.label("Snow", 30)
	add_child(who)
	add_child(cloth)
	await get_tree().process_frame
	check(TranslationServer.translate("Snow") != "Snow" and absf(who.get_minimum_size().x - cloth.get_minimum_size().x) >= 1.0,
		"a player's name is not translated (Snow, cloth %s)" % TranslationServer.translate("Snow"))
	who.queue_free()
	cloth.queue_free()
	App.set_language("auto")
	# Android's font list names the Chinese font only for Chinese text: the app reads it from there (Samsung A16 lines)
	var axis := '<family lang="zh-Hans">\n<font weight="400" index="0">NotoSansSC-VF.ttf<axis tag="wght" stylevalue="400"/></font>\n</family>'
	check(I18n.chinese_face(axis) == ["NotoSansSC-VF.ttf", 0], "a Chinese font with settings inside its entry is found too (%s)" % [I18n.chinese_face(axis)])
	var xml := '<family lang="ja">\n<font weight="400" index="0">NotoSansCJK-Regular.ttc</font>\n</family>\n<family lang="zh-Hans">\n        <font weight="400" style="normal" index="2" postScriptName="SECCJKjp-Regular">\n             SECCJK-Regular.ttc\n        </font>\n'
	check(I18n.chinese_face(xml) == ["SECCJK-Regular.ttc", 2] and I18n.chinese_face("<familyset/>") == [],
		"the phone's Chinese font is found in its font list (%s)" % [I18n.chinese_face(xml)])
	var both := xml + '<family lang="zh-Hant">\n<font weight="400" style="normal" index="3">\n NotoSansCJK-Regular.ttc\n</font>\n</family>'
	check(I18n.chinese_face(both, "zh-Hant") == ["NotoSansCJK-Regular.ttc", 3] and I18n.chinese_face(both) == ["SECCJK-Regular.ttc", 2],
		"the Traditional and Simplified Chinese fonts are told apart (%s)" % [I18n.chinese_face(both, "zh-Hant")])
	# a phone Chinese font reaches bold text emboldened (Chinese drew thin in bold labels), and comes off again
	var cjk := SystemFont.new()
	UI.add_script_font(cjk)
	var heavy: Array = UI.bold().fallbacks.filter(func(x): return x is FontVariation and x.base_font == cjk and x.variation_embolden > 0.5)
	check(heavy.size() == 1 and ThemeDB.fallback_font.fallbacks.has(cjk), "bold text gets the Chinese font emboldened")
	UI.remove_script_font(cjk)
	check(not ThemeDB.fallback_font.fallbacks.has(cjk) and UI.bold().fallbacks.filter(func(x): return x is FontVariation and x.base_font == cjk).is_empty(),
		"switching Chinese drops the old Chinese font")
	# second review: the chosen face of a font collection is the one drawn (Chinese drew Japanese letter shapes)
	var ttc := "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc"   # CI installs fonts-noto-cjk
	if FileAccess.file_exists(ttc):
		var sc := I18n.load_face(ttc, 2)
		var tc := I18n.load_face(ttc, 3)
		check(sc[0].get_font_name().ends_with("SC") and sc[1].get_font_name().ends_with("SC") and tc[0].get_font_name().ends_with("TC")
			and tc[1].get_font_name().ends_with("TC") and tc[1].get_embolden(0) > 0.5,
			"Simplified and Traditional Chinese draw their own letter shapes, bold too (%s / %s)" % [sc[1].get_font_name(), tc[0].get_font_name()])
		UI.add_script_font(tc[0], tc[1])
		check(UI.bold().fallbacks.has(tc[1]), "bold text gets the bold face of the same Chinese font")
		I18n._cjk = tc[0]
		I18n._cjk_tag = "zh-Hant"
		I18n.active = "pt"
		I18n.ensure_fonts("Android")
		check(I18n._cjk == null and not ThemeDB.fallback_font.fallbacks.has(tc[0]) and not UI.bold().fallbacks.has(tc[1]),
			"leaving Chinese lets the big Chinese font go")
	else:
		check(OS.get_environment("CI") == "", "the Chinese font collection is installed for this check")
	# iPhone: the app's own Chinese font (iOS's PingFang cannot be read by the font engine: empty boxes on the
	# Device Farm iPhone). Every Chinese character the app shows must be in it, or it draws a box on iPhones.
	for pair in [["zh", "zh-Hant", "res://assets/fonts/cjk_sc.otf", "Noto Sans CJK SC"], ["zh_Hant", "", "res://assets/fonts/cjk_tc.otf", "Noto Sans CJK TC"]]:
		var bundled: Font = load(pair[2])
		var missing := ""
		var words: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://locale/%s.json" % pair[0]))
		var english := "".join(words.keys())   # symbols the English text shows too (✎, 🔥) are not Chinese
		for v in words.values() + I18n.LANGS.values():   # the picker's "简体中文 / 繁體中文" too (first review)
			for ch in str(v):
				var u := ch.unicode_at(0)
				if u >= 0x2000 and not ch in english and not ThemeDB.fallback_font.has_char(u) and not bundled.has_char(u) and not ch in missing:
					missing += ch
		check(bundled != null and bundled.get_font_name() == pair[3] and missing == "",
			"%s: the app's Chinese font has every character the app shows (missing: \"%s\"; run assets/fonts/make_cjk_subset.py)" % [pair[0], missing])
	# everyday characters too, so players' Chinese names and typing draw on iPhone (user 2026-12-16)
	var sc_font: Font = load("res://assets/fonts/cjk_sc.otf")
	var tc_font: Font = load("res://assets/fonts/cjk_tc.otf")
	var name_chars := func(f: Font, text: String) -> String:
		var gone := ""
		for ch in text:
			if not f.has_char(ch.unicode_at(0)):
				gone += ch
		return gone
	var sc_gone: String = name_chars.call(sc_font, "我你他她爱说王李张刘陈杨黄赵周吴龙")
	var tc_gone: String = name_chars.call(tc_font, "我你他她愛說王李張劉陳楊黃趙周吳龍")
	check(not sc_font.has_char(0x2713) and not tc_font.has_char(0x2713) and not tc_font.has_char(0x3042),
		"symbols the English text uses (✓) keep their usual font; no Japanese kana in the Traditional font (second review)")
	check(sc_gone == "" and tc_gone == "", "common name and typing characters draw on iPhone (missing SC \"%s\", TC \"%s\")" % [sc_gone, tc_gone])
	# the fonts go in the iPhone builds only (Android uses the phone's own full Chinese font)
	var presets := ConfigFile.new()
	presets.load("res://export_presets.cfg")
	var wrong := []
	for sec in presets.get_sections():
		if sec.ends_with(".options") or not presets.has_section_key(sec, "platform"):
			continue
		var has_fonts: bool = "assets/fonts/*" in str(presets.get_value(sec, "exclude_filter", ""))
		if has_fonts != (presets.get_value(sec, "platform") == "Android"):
			wrong.append(presets.get_value(sec, "name"))
	check(wrong.is_empty(), "Chinese fonts left out of Android builds and kept in iPhone builds %s" % [wrong])
	I18n.apply("zh_Hant")
	I18n.ensure_fonts("iOS")
	var ios_tc = I18n._cjk
	var ios_bold: Array = UI.bold().fallbacks.filter(func(x): return x is FontVariation and x.base_font == ios_tc and x.variation_embolden > 0.5)
	check(ios_tc != null and ios_tc.resource_path.ends_with("cjk_tc.otf") and ThemeDB.fallback_font.fallbacks.has(ios_tc) and ios_bold.size() == 1,
		"iPhone Traditional Chinese uses the app's Traditional font, emboldened for bold text")
	I18n.apply("zh")
	I18n.ensure_fonts("iOS")
	check(I18n._cjk != null and I18n._cjk.resource_path.ends_with("cjk_sc.otf") and not ThemeDB.fallback_font.fallbacks.has(ios_tc),
		"iPhone Simplified Chinese swaps to the app's Simplified font")
	I18n.active = "pt"
	I18n.ensure_fonts("iOS")
	var names_drawn: bool = I18n._cjk != null and Array("简体中文繁體中文".split("")).all(func(ch): return I18n._cjk.has_char(ch.unicode_at(0)))
	check(names_drawn and not ThemeDB.fallback_font.fallbacks.has(ios_tc),
		"iPhone in another language: the small Simplified font stays for the picker's Chinese names, the Traditional one goes")
	I18n.ensure_fonts("Android")
	check(I18n._cjk == null, "Android in another language lets the Chinese font go")
	check(I18n.load_face(ProjectSettings.globalize_path("res://locale/pt.json"), 0).is_empty(),
		"a file the font engine cannot read is not taken as the Chinese font (first review)")
	# Nothing left in English by accident (round 33, second review: Filipino and Indonesian "(target: ...)"): a line
	# kept as written is one of the pool words players there use in English, listed here on purpose.
	var keep_en := {"*": ["Push out"], "id": ["Stop & stun"],
		"fil": ["%s. %s — ball in hand.", "8-ball", "8-ball · 9-ball · Snooker", "9-ball", "Draw / follow", "Free ball", "Position play",
			"Quarter-final", "Quarter-final, Semi-final, Final", "Semi-final", "Side spin", "UK 8-ball", "Push stroke", "ball in hand",
			"scratch", "solids", "streak · %d/7", "stripes", "Ball in hand", "Contact point", "Stop shot", "Stun run-through", "Bank shot",
			"stop shot", "follow", "draw", "%s · %s (%d/%d) · drill %d"]}
	var as_english := []
	var en_word := RegEx.create_from_string("\\b[a-z]{3,}\\b")
	var slots := RegEx.create_from_string("\\{[^}]*\\}|%[sd]|\\[/?b\\]")
	for lang in I18n.LANGS:
		if lang == "en":
			continue
		var dl := I18n.strings(lang)
		for k in dl:
			if str(dl[k]) == str(k) and en_word.search(slots.sub(str(k), "", true)) != null and not (k in keep_en["*"] or k in keep_en.get(lang, [])):
				as_english.append("%s %s" % [lang, k])
	check(as_english.is_empty(), "no line is left in English unless it is a pool word kept on purpose %s" % [as_english.slice(0, 6)])
	# Thai (round 33): the app font has no Thai letters. Its own Thai font sits behind the app font while the app is
	# in Thai, bold text with the bold face; in any other language it is gone again (kept behind it everywhere, its
	# taller lines made every label taller: shop_layout, round 33 full suite). The language list draws its "ไทย" with
	# the Thai font in every language. Every letter of every translation but Chinese (checked above) and Arabic (the
	# phone's own Arabic font) draws: Vietnamese and Filipino in the app font, Thai in its own.
	var is_thai := func(f, file: String) -> bool: return f is FontFile and f.resource_path.ends_with(file)
	var thai_count := func() -> Array:
		return [ThemeDB.fallback_font.fallbacks.filter(func(f): return is_thai.call(f, "NotoSansThai-Regular.ttf")).size(),
			UI.bold().fallbacks.filter(func(f): return is_thai.call(f, "NotoSansThai-Bold.ttf")).size()]
	I18n.apply("pt")
	var h_pt := [ThemeDB.fallback_font.get_height(30), UI.bold().get_height(30)]
	I18n.apply("th")
	I18n.apply("th")
	var in_th: Array = thai_count.call()
	var h_th := [ThemeDB.fallback_font.get_height(30), UI.bold().get_height(30)]
	check(in_th == [1, 1], "in Thai the Thai font is behind the app font once, its bold face behind bold text %s" % [in_th])
	I18n.apply("pt")
	var in_pt: Array = thai_count.call()
	var h_back := [ThemeDB.fallback_font.get_height(30), UI.bold().get_height(30)]
	check(in_pt == [0, 0] and h_back == h_pt and h_th[0] > h_pt[0] and h_th[1] > h_pt[1],
		"out of Thai the Thai font is gone %s and lines are as tall as before (%s, before %s; in Thai %s)" % [in_pt, h_back, h_pt, h_th])
	var thai_reg: Font = I18n.thai_font(false)
	var thai_bold: Font = I18n.thai_font(true)
	var pick_host := Control.new()
	add_child(pick_host)
	var pick: Dictionary = preload("res://scenes/ui/settings.gd")._language_picker(pick_host, func(_c): pass)
	var th_chip: Button = pick.root.find_child("Lang_th", true, false)
	var th_font: Font = th_chip.get_theme_font("font") if th_chip else null
	pick_host.queue_free()
	# drawn by the app font itself or by the Thai font, not by the Chinese font that is also behind it (first review)
	var ts := TextServerManager.get_primary_interface()
	var own_rids: Array = [ThemeDB.fallback_font.get_rids()[0], thai_reg.get_rids()[0]]
	var chip_draws_thai: bool = th_font != null and Array(str(I18n.LANGS["th"]).split("")).all(
		func(ch): return th_font.get_rids().any(func(r): return ts.font_has_char(r, ch.unicode_at(0))))
	check(th_chip != null and chip_draws_thai and th_font == thai_bold,
		"the language list draws \"%s\" with the Thai bold font while the app is in Portuguese" % I18n.LANGS["th"])
	var draws := func(c: int) -> bool: return own_rids.any(func(r): return ts.font_has_char(r, c))
	var undrawn := {}
	for lang in I18n.LANGS:
		if lang in ["en", "zh", "zh_Hant", "ar"]:
			continue
		var dl := I18n.strings(lang)
		for k in dl:
			for ch in str(dl[k]):
				var c := ch.unicode_at(0)
				if c > 0x7E and not (ch in str(k)) and not draws.call(c):
					undrawn[lang + " " + ch] = true
	for code in I18n.LANGS:
		for ch in str(I18n.LANGS[code]):
			if not draws.call(ch.unicode_at(0)) and not code in ["zh", "zh_Hant", "ar", "th"]:
				undrawn["name " + ch] = true
	check(undrawn.is_empty(), "every letter of the translations and language names draws in the app's fonts %s" % [undrawn.keys().slice(0, 6)])
	# the filters are matched as the exporter matches them, pattern by pattern (first review)
	var thai_out := []
	var globs := func(sec: String, key: String) -> Array:
		return Array(str(presets.get_value(sec, key, "")).split(",", false)).map(func(g): return g.strip_edges())
	for sec in presets.get_sections():
		if sec.ends_with(".options") or not presets.has_section_key(sec, "platform"):
			continue
		var inc: Array = globs.call(sec, "include_filter")
		var exc: Array = globs.call(sec, "exclude_filter")
		var dropped := ["assets/thai/NotoSansThai-Regular.ttf", "assets/thai/NotoSansThai-Bold.ttf", "assets/thai/OFL.txt"].any(
			func(path): return exc.any(func(g): return path.matchn(g)))
		if dropped or presets.get_value(sec, "export_filter", "") != "all_resources" or not inc.any(func(g): return "assets/thai/OFL.txt".matchn(g)):
			thai_out.append(presets.get_value(sec, "name"))
	check(thai_out.is_empty(), "the Thai font and its licence are in every build %s" % [thai_out])
	# Thai is written without spaces between words: lines break between words with the text engine's dictionary,
	# which an exported app only has when the project includes it
	# (in a label set to English too: the dictionary goes by the letters, first review)
	var thai_words := ts.string_get_word_breaks("แทงลูกขาวด้านบนแล้วมันจะไหลตาม", "th")
	var thai_in_en := ts.string_get_word_breaks("แทงลูกขาวด้านบนแล้วมันจะไหลตาม", "en")
	check(ProjectSettings.get_setting("internationalization/locale/include_text_server_data", false) == true and thai_words.size() >= 10
			and thai_in_en.size() >= 10,
		"Thai lines can break between words, and exported apps keep the dictionary for it (%s)" % [thai_words])
	# the face-off intro: mode line, stand-in names and "Tap to skip" in the language, real names as written
	App.OFFLINE = true
	for lang in ["en", "pt", "zh"]:
		I18n.apply(lang)
		var fo_host := Control.new()
		fo_host.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(fo_host)
		var fo = preload("res://scenes/game/faceoff_view.gd").play(fo_host, {"mode": "8-ball · 1 on 1", "left_name": "You", "left_char": "alex",
			"right_name": "Snow", "right_char": "marcus", "max_ms": 60000}, func(): pass)
		await get_tree().create_timer(.3).timeout
		var shown_fo := []
		for c in fo_host.find_children("*", "Label", true, false):
			shown_fo.append(tr(c.text) if c.auto_translate_mode != Node.AUTO_TRANSLATE_MODE_DISABLED else c.text)
		var want: Array = {"en": ["8-BALL · 1 ON 1", "You", "Snow", "Tap to skip ›"], "pt": ["BOLA 8 · 1 CONTRA 1", "Você", "Snow", "Toque para pular ›"],
			"zh": ["八球 · 1 对 1", "你", "Snow", "点击跳过 ›"]}[lang]
		var screen_fo := Rect2(Vector2.ZERO, Vector2(get_tree().root.size))
		var off_fo := []
		for c in fo_host.find_children("*", "Label", true, false):
			var pill: Control = c.get_parent() if c.get_parent() is PanelContainer else c   # the pill around the words too
			if not screen_fo.encloses(c.get_global_rect()) or not screen_fo.encloses(pill.get_global_rect()):
				off_fo.append(c)
		var mp: Control = fo_host.find_child("ModePill", true, false)
		check(mp != null and mp.size.x < 520 and absf(mp.get_global_rect().get_center().x - get_tree().root.size.x / 2.0) < 2,
			"%s: the face-off title pill is as wide as its words, centred (%s), not a 760 px bar over the players' heads" % [lang, mp.size if mp else null])
		check(want.all(func(w): return w in shown_fo) and off_fo.is_empty(), "%s: the face-off intro reads %s, all on screen (shows %s; off screen %s)" % [lang, want, shown_fo, off_fo.map(func(c): return c.text)])
		fo_host.queue_free()
		await get_tree().process_frame
	# the trophy ceremony badge: the cup and the name apart ("🏆Victor" ran together)
	var cer_host := Control.new()
	cer_host.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(cer_host)
	preload("res://scenes/game/faceoff_view.gd").play(cer_host, {"mode": "Tournament champion · Trophy ceremony", "left_name": "🏆 Victor", "left_char": "victor",
		"max_ms": 60000, "ceremony": true}, func(): pass)
	await get_tree().process_frame
	await get_tree().process_frame
	var cup_l: Control = cer_host.find_child("Cup", true, false)
	var who_l: Control = cer_host.find_child("Who", true, false)
	check(cup_l != null and who_l != null and who_l.text == "Victor" and cup_l.size.x >= 34 and who_l.get_global_rect().position.x - cup_l.get_global_rect().end.x >= 10,
		"the ceremony badge shows the cup and the name apart")
	cer_host.queue_free()
	# the longest face-off titles fit their pill in every language (second review)
	var long_off := []
	for lang in I18n.LANGS:
		I18n.apply(lang)
		for mode_s in ["Tournament champion · Trophy ceremony", "Tournament · Quarter-final"]:
			var fo_host2 := Control.new()
			fo_host2.set_anchors_preset(Control.PRESET_FULL_RECT)
			add_child(fo_host2)
			preload("res://scenes/game/faceoff_view.gd").play(fo_host2, {"mode": mode_s, "left_name": "You", "left_char": "alex",
				"right_name": "Champion", "right_char": "marcus", "max_ms": 60000}, func(): pass)
			await get_tree().process_frame
			await get_tree().process_frame
			for c in fo_host2.find_children("*", "Label", true, false):
				if not c.get_parent() is PanelContainer or c.get_parent().name != "ModePill": continue
				var tw: float = c.get_theme_font("font").get_string_size(c.text, HORIZONTAL_ALIGNMENT_LEFT, -1, c.get_theme_font_size("font_size")).x
				if tw > c.get_parent().size.x - 50 or c.get_parent().size.x > 762:
					long_off.append("%s \"%s\" %d px" % [lang, c.text, tw])
			fo_host2.queue_free()
	I18n.apply("en")
	check(long_off.is_empty(), "long face-off titles fit their pill %s" % [long_off])
	# a COACH topic chip shows the topic in the language in the player's own bubble (it showed "Backspin")
	I18n.apply("pt")
	var chat_menu: Node = load("res://scenes/menu/menu.tscn").instantiate()
	add_child(chat_menu)
	await get_tree().create_timer(1.0).timeout
	chat_menu._close()
	chat_menu._open("coach")
	await get_tree().create_timer(.5).timeout
	var topic_chip: Array = chat_menu.find_children("*", "Button", true, false).filter(func(b): return b.text.strip_edges() == "Backspin")
	if topic_chip.size() > 0:
		topic_chip[0].pressed.emit()
	await get_tree().create_timer(.3).timeout
	var said: Array = chat_menu.find_children("*", "Label", true, false).filter(func(x): return x.auto_translate_mode == Node.AUTO_TRANSLATE_MODE_DISABLED and x.text == "Efeito para trás")
	var reply: Array = chat_menu.find_children("CoachAnswer", "Label", true, false)
	check(topic_chip.size() > 0 and said.size() == 1 and reply.size() == 1 and tr(reply[0].text).begins_with("Bata na branca abaixo do centro"),
		"a topic chip asks in the language and COACH answers in it (chip %d, bubble %d, answer \"%s\")" % [topic_chip.size(), said.size(), tr(reply[0].text).left(30) if reply.size() else ""])
	var hist_pt: Array = chat_menu.find_children("*", "Button", true, false).filter(func(b): return b.text == "● Efeito para trás")
	chat_menu.queue_free()
	await get_tree().process_frame
	# the saved topic follows a new language: English after switching (it stayed "Efeito para trás"; first review)
	I18n.apply("en")
	var chat_en: Node = load("res://scenes/menu/menu.tscn").instantiate()
	add_child(chat_en)
	await get_tree().create_timer(1.0).timeout
	chat_en._close()
	chat_en._open("coach")
	await get_tree().create_timer(.5).timeout
	var hist_en: Array = chat_en.find_children("*", "Button", true, false).filter(func(b): return b.text == "Backspin" and b.auto_translate_mode == Node.AUTO_TRANSLATE_MODE_DISABLED)
	var typed: Array = chat_en.find_children("*", "Button", true, false).filter(func(b): return b.text.begins_with("How does backspin work when"))
	check(hist_pt.size() == 1 and hist_en.size() == 1 and typed.size() == 1, "saved chats: a topic in the app's language (pt %d, en %d), a typed question as typed (%d)" % [hist_pt.size(), hist_en.size(), typed.size()])
	# a Carbon cue with under an hour left: "1 hour", not "1 hours"
	App.progress["carbonUntil"] = int(Time.get_unix_time_from_system()) + 1800
	chat_en._close()
	chat_en._open("streaks")
	await get_tree().create_timer(.4).timeout
	var one_hour: Array = chat_en.find_children("*", "Label", true, false).filter(func(x): return x.text == "Carbon cue ready · 1 hour remaining")
	App.progress.erase("carbonUntil")
	check(one_hour.size() == 1, "under an hour of Carbon left reads \"1 hour remaining\" (%d)" % one_hour.size())
	chat_en.queue_free()
	await get_tree().process_frame
	# Turkish capitals keep the dotted İ on the face-off ("FİNAL", not "FINAL")
	I18n.apply("tr")
	var fo_up: String = preload("res://scenes/game/faceoff_view.gd").upper("Final · bilardo")
	I18n.apply("en")
	check(fo_up == "FİNAL · BİLARDO" and preload("res://scenes/game/faceoff_view.gd").upper("Final") == "FINAL", "Turkish capitals on the face-off: %s" % fo_up)
	check(tr("Practice") == "Practice", "back to English")
	print("i18n_check failures=%d" % fails)
	finished = true
	get_tree().quit(1 if fails else 0)

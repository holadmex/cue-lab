extends Node
## COACH lessons in every language (user 2026-12-18): the lesson card was English in all 8 languages. Its text is
## BBCode built from sentences and values, which the label's own translation could not match, so lessons.gd now
## translates each sentence where the card is put together (T), and the status line, toasts and lesson picker get
## the keys and templates the automatic translation needs.
## godot --headless --path . res://tests/lessons_i18n.tscn
const I18n := preload("res://core/i18n.gd")
const Lessons := preload("res://scenes/game/lessons.gd")
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: fails += 1

## Every text the lesson card can show, as its English key.
func card_keys() -> Dictionary:
	var src := FileAccess.get_file_as_string("res://scenes/game/lessons.gd")
	var keys := {}
	var lit := r'"((?:[^"\\]|\\.)*)"'
	for m in RegEx.create_from_string(r'\bT\(\s*' + lit).search_all(src):
		keys[m.get_string(1)] = true
	# the other branch of T("a" if x else "b") and T(... else ("c" if y else "d"))
	var branch := RegEx.create_from_string(r'(?:\bif [^"]*?|\belse)\s+\(?' + lit)
	for line in src.split("\n"):
		if "T(" in line and not "UI.button" in line:
			for m in branch.search_all(line):
				keys[m.get_string(1)] = true
	# the buttons, the result's headline, where the white went ("White " + phrase)
	for m in RegEx.create_from_string(r'\[' + lit + r', "(?:next|pick|nextball|again|finish|phase)"\]').search_all(src):
		keys[m.get_string(1)] = true
	var head_line: String = src.substr(src.find("var head := \"Foul\""), 140)
	for m in RegEx.create_from_string(lit).search_all(head_line.get_slice("\n", 0)):
		keys[m.get_string(1)] = true
	for m in RegEx.create_from_string(r'T\(lead \+ ' + lit).search_all(src):
		keys[m.get_string(1)] = true
		keys["White " + m.get_string(1)] = true
	for t in [1.5, .6, 0.0, -.6, -1.5]:
		for s in [-1.0, 0.0, 1.0]:
			keys[Lessons.spin_words(t, s)] = true
	for v in Lessons.OFF_CUSHION.values():
		keys[v] = true
	for key in Lessons.LESSONS:
		var L: Dictionary = Lessons.LESSONS[key]
		keys[L.name] = true
		keys[L.tip] = true
		for P in L.phases:
			keys[P.name] = true
			keys[P.tip] = true
	for v in Lessons.SUBS.values():
		keys[v] = true
	for sc in Lessons.SCENES:
		keys[sc.name + "."] = true
	# the marks put in front ("✓ " if ok else "✗ "), an empty tail and the card's own layout are not sentences
	var words := RegEx.create_from_string("[A-Za-z]{2}")
	for k in keys.keys():
		if words.search(k) == null or k.begins_with("\\n[font_size"):
			keys.erase(k)
	return keys

func _ready() -> void:
	var keys := card_keys()
	check(keys.size() >= 200 and keys.has("COACH LESSON") and keys.has("White came back {cm} cm") and keys.has("Too far: softer.")
		and keys.has("Next ball ›") and keys.has("Potted. Nearly there!") and keys.has("a little low and right") and keys.has("Off the top cushion")
		and keys.has("Hit the lesson ball first") and keys.has("{deg}° to the right") and keys.has("Next ball back behind the white."),
		"the lesson card's texts are all found (%d)" % keys.size())
	var junk: Array = keys.keys().filter(func(k): return k in ["dark", "gold", "message", "Scratch"] or k.begins_with("\\n") or k.begins_with("[") or "%s" in k)
	check(junk.is_empty(), "only sentences are gathered %s" % [junk])
	# every language has every one, with the same {slots}, %-values and bold marks
	var named := RegEx.create_from_string(r"\{[a-z]+\}")
	var spec := RegEx.create_from_string(r"%(?:\.\d+)?[sdf]")
	var slots := func(re: RegEx, t: String) -> Array:
		var a: Array = re.search_all(t).map(func(m): return m.get_string())
		a.sort()
		return a
	for lang in I18n.LANGS:
		if lang == "en": continue
		var d := I18n.strings(lang)
		var gaps := []
		for k in keys:
			var v := str(d.get(k, ""))
			if v == "" or slots.call(named, k) != slots.call(named, v) or slots.call(spec, k) != slots.call(spec, v) \
					or k.count("[b]") != v.count("[b]") or k.count("[/b]") != v.count("[/b]"):
				gaps.append(k)
		check(gaps.is_empty(), "%s: all %d lesson card texts are translated with their slots %s" % [lang, keys.size(), gaps.slice(0, 3)])

	# the status line, toasts and lesson picker translate as shown (the label's own translation, by template)
	var shown := []
	for key in Lessons.LESSONS:
		var L: Dictionary = Lessons.LESSONS[key]
		var n: int = L.phases.size()
		for P in L.phases:
			shown.append("%s · %s (%d/%d) · drill %d" % [L.name, P.name, 2, n, 3])
			shown.append("%s · %s · now the next ball" % [L.name, P.name])
			for head in ["Foul", "✓ Great shot!", "Potted. Nearly there!", "Missed"]:
				shown.append("%s · %s · %s" % [L.name, P.name, head.trim_suffix(".").trim_suffix("!")])
		for done in ["complete", "ended"]:
			shown.append("%s lesson %s · %d/%d clean" % [L.name, done, 3, 4])
		for how in ["unlocked", "free first lesson"]:
			shown.append("%s: %s through all %d steps" % [L.name, how, n])
		shown.append(str(Lessons.SUBS[key]) + " · 1 ad")
	shown.append_array(["done ✓ · free replay", "done ✓ · 1 ad to replay", "COACH lessons", "Open COACH lesson",
		"Every lesson is unlocked. Each step also checks where the white stops.", "Your first lesson is free. Watch 1 ad to unlock each next lesson.",
		"Watch 1 ad to start each next lesson, or get AI COACH or Pro.", "Offline lessons need Pro or AI COACH. Connect to the internet to play.",
		"Watch a short ad to replay this lesson", "Watch a short ad to start your next lesson",
		"Lesson done! Watch an ad to unlock the next one, or get AI COACH or Pro."])
	var english_names: Array = []
	for key in Lessons.LESSONS:
		english_names.append(Lessons.LESSONS[key].name)
		for P in Lessons.LESSONS[key].phases:
			english_names.append(P.name)
	for lang in I18n.LANGS:
		if lang == "en": continue
		I18n.apply(lang)
		var left := []
		for s in shown:
			var t := tr(s)
			# translated, and no lesson or step name left in English inside it ("In a game" is "Em uma partida"...)
			# (a step name with " · " in it is looked for the same way: "Two-cushion position · COACH picks")
			if t == s or english_names.any(func(nm): return tr(nm) != nm and (" " + nm.replace(" · ", " ") + " ") in (" " + t.replace(" · ", " ") + " ")):
				left.append(s)
		check(left.is_empty(), "%s: the status line, toasts and picker for every lesson translate (%d texts) %s" % [lang, shown.size(), left.slice(0, 2)])
	I18n.apply("es")
	check(tr("Draw · Small draw (1/5) · drill 2") == "Retroceso · Retroceso corto (1/5) · ejercicio 2"
		and tr("Draw lesson complete · 3/4 clean") == "Lección de Retroceso completada · 3/4 limpios"
		and tr("Draw · Small draw · Potted. Nearly there") == "Retroceso · Retroceso corto · Entró. Casi lo tienes",
		"Spanish: '%s' · '%s'" % [tr("Draw · Small draw (1/5) · drill 2"), tr("Draw lesson complete · 3/4 clean")])
	# the pieces the card is built from, in the language
	check(Lessons._travel({"inn": false, "v": -12.4, "across": false}, "White ") == "La blanca volvió 12 cm"
		and Lessons._travel({"inn": false, "v": 30.0, "across": true}) == "recorrió 30 cm" and Lessons._travel({"inn": true}) == "entró en la tronera",
		"Spanish: where the white went (%s)" % Lessons._travel({"inn": false, "v": -12.4, "across": false}, "White "))
	I18n.apply("tr")
	check(Lessons._upper(Lessons.T("Draw")) == "GERİ ÇEKME" and Lessons._upper(Lessons.T("Position")) == "POZİSYON",
		"Turkish title keeps the dotted capital İ (%s)" % Lessons._upper(Lessons.T("Draw")))
	I18n.apply("en")
	check(Lessons._upper(Lessons.T("Position")) == "POSITION" and Lessons._travel({"inn": false, "v": -12.4}, "White ") == "White came back 12 cm"
		and Lessons.T("next ball: {cut}° cut, {cm} cm away", {"cut": 15, "cm": 40}) == "next ball: 15° cut, 40 cm away",
		"English is the text itself")

	# a real lesson in Spanish: the card, its buttons, the result after COACH's shot, the next ball, the finish
	I18n.apply("es")
	App.OFFLINE = true
	App.launch = {"game": "empty", "mode": "practice", "level": "medium", "cue": "oak"}
	seed(18122026)
	var g: Node = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(.5).timeout
	g.lessons.pick_game = "eight"
	g.lessons.start("draw")
	var ok := await _ready_plan(g)
	var card: String = g.lessons._text.text
	var btns: Array = g.lessons._acts.get_children().map(func(b): return str(b.text).strip_edges())
	check(ok and "Golpea un poco abajo: la blanca vuelve un poco." in card and "Iguala las marcas doradas" in card and not ("Hit a little low" in card)
		and not ("Match the gold marks" in card) and g.lessons._title_lbl.text == "✦ RETROCESO · 1/5" and btns == ["Nuevo ángulo", "Todas las lecciones"]
		and g.lessons._text.auto_translate_mode == Node.AUTO_TRANSLATE_MODE_DISABLED,
		"Spanish lesson card: tip, title and buttons (%s | %s | %s)" % [g.lessons._title_lbl.text, btns, card.left(120)])
	check(tr(g.match_state.message) != g.match_state.message and "ejercicio" in tr(g.match_state.message),
		"Spanish status line: %s" % tr(g.match_state.message))
	var p: Dictionary = g.ai.plan if g.ai.plan != null else {}
	if ok:
		g.angle = p.aim; g.power = p.power; g.top = p.get("top", 0.0); g.side = p.get("side", 0.0)
		await get_tree().process_frame
		g._execute_shot()
		g._finish_shot()
		var t0 := Time.get_ticks_msec()
		while (g.lessons.busy or not g.lessons._result_up) and Time.get_ticks_msec() - t0 < 30000:
			await get_tree().process_frame
	card = g.lessons._text.text
	btns = g.lessons._acts.get_children().map(func(b): return str(b.text).strip_edges())
	var english := ["White ", "clean)", "Position:", "Aim, spin", "Contact spot", "Great shot", "Nearly there", "Too ", "Spin:", "target:", "Hit ", "Coach leave"]
	var left: Array = english.filter(func(w): return w in card)
	check(g.lessons._result_up and "limpios)" in card and ("La blanca" in card or "Posición" in card) and left.is_empty()
		and "Siguiente paso ›" in btns and "Lecciones" in btns,
		"Spanish result card after COACH's shot, no English left %s (%s | %s)" % [left, btns, card.replace("\n", " / ").left(260)])
	if "Siguiente bola ›" in btns:
		g.lessons._act("nextball")
		await get_tree().process_frame
		check(g.lessons._text.text.begins_with("[b]Ahora la siguiente bola[/b]\nCOACH la planea"), "Spanish next ball card")
		g.lessons._act("again")
		await get_tree().process_frame
	g.lessons._act("finish")
	await get_tree().process_frame
	check("Lección de Retroceso" in tr(g.match_state.message) and "limpios" in tr(g.match_state.message),
		"Spanish lesson end: %s" % tr(g.match_state.message))
	# Chinese across the card's other branches (first review R32A-1: a sentence added without T() must fail here):
	# in Chinese any Latin word left on the card is English. Cushion step, two-cushion step, "In a game" (Why rows),
	# pocket side (aim note), snooker, and a badly played shot (too thick/thin, spin, pace lines).
	# Thai too (round 33): no Latin letters either, and its sentences join with a space, not a full stop
	var latin := RegEx.create_from_string("[A-Za-z]{2,}")
	var tags := RegEx.create_from_string("\\[[^\\]]*\\]")
	var allowed := ["COACH", "GUIDE", "SPIN", "AI", "Pro"]
	for lang in ["zh", "th"]:
		I18n.apply(lang)
		var who: String = {"zh": "Chinese", "th": "Thai"}[lang]
		for run in [["position", 3, "eight", false], ["position", 10, "eight", false], ["position", 12, "eight", false], ["stun", 3, "eight", false], ["english", 4, "eight", false],
				["follow", 0, "snooker", false], ["draw", 0, "eight", true]]:
			g.lessons.pick_game = run[2]
			g.lessons.start(run[0])
			await get_tree().process_frame
			if run[1] > 0:
				g.lessons._phase(run[1])
				g.lessons._drill(false, true)
			var planned := await _ready_plan(g)
			await get_tree().create_timer(.5).timeout
			var seen: String = g.lessons._text.text + "\n" + g.lessons._title_lbl.text + "\n" + " ".join(g.lessons._acts.get_children().map(func(b): return str(b.text)))
			if planned:
				var q: Dictionary = g.ai.plan
				g.angle = q.aim + (6.0 if run[3] else 0.0); g.power = q.power - (25.0 if run[3] else 0.0)
				g.top = -q.get("top", 0.0) if run[3] else q.get("top", 0.0); g.side = q.get("side", 0.0)
				if run[3] and absf(g.top) < .3:
					g.top = .8
				await get_tree().process_frame
				g._execute_shot()
				g._finish_shot()
				var t1 := Time.get_ticks_msec()
				while (g.lessons.busy or not g.lessons._result_up) and Time.get_ticks_msec() - t1 < 30000:
					await get_tree().process_frame
				seen += "\n" + g.lessons._text.text + "\n" + " ".join(g.lessons._acts.get_children().map(func(b): return str(b.text)))
			var plain := tags.sub(seen, " ", true)
			var leftover: Array = latin.search_all(plain).map(func(m): return m.get_string()).filter(func(w): return not (w in allowed))
			# the result's lines join in Chinese too: "：" and "（…）", never ":" or " (" (second review R32B-4)
			var lines: Array = Array(tags.sub(g.lessons._text.text, "", true).split("\n")).filter(func(l): return "✓" in l or "✗" in l or "次干净" in l or "ทำได้สวย" in l)
			var ascii: Array = lines.filter(func(l): return ":" in l or "(" in l)
			if lang == "th":
				# Thai has no full stop: only "ซม." (cm) and decimals keep one (the "." key is a space in Thai)
				var stops := RegEx.create_from_string("(?<!ซม)\\.(?!\\d)").search_all(plain)
				check(stops.is_empty(), "Thai %s %s step %d: sentences end without a full stop (%s)" % [run[2], run[0], run[1] + 1, plain.replace("\n", " / ").left(160)])
			if lang == "zh":
				check(ascii.is_empty() and lines.size() >= 2, "Chinese %s %s step %d: result lines use Chinese punctuation %s" % [run[2], run[0], run[1] + 1, ascii])
			check(planned and g.lessons._result_up and leftover.is_empty() and lines.size() >= 2, "%s %s %s step %d%s: card, result and buttons have no English %s (%s)"
				% [who, run[2], run[0], run[1] + 1, " (badly played)" if run[3] else "", leftover.slice(0, 6), plain.replace("\n", " / ").left(200)])
	# Arabic: COACH's reasons read right to left, so the arrow points on to the result; and no lesson line starts with a
	# Latin word, which would turn the whole line left to right (second review R32B-1, R32B-2)
	var ar := I18n.strings("ar")
	var ltr: Array = keys.keys().filter(func(k): return RegEx.create_from_string("^[A-Za-z]").search(str(ar.get(k, ""))) != null)
	check(ltr.is_empty(), "Arabic lesson lines start with an Arabic word %s" % [ltr.slice(0, 3)])
	I18n.apply("ar")
	g.lessons.pick_game = "eight"
	g.lessons.start("stun")
	await get_tree().process_frame
	g.lessons._phase(3)
	g.lessons._drill(false, true)
	var why_ok := await _ready_plan(g)
	await get_tree().create_timer(.5).timeout
	var why_txt: String = g.lessons._text.text
	check(why_ok and "←" in why_txt and not ("→" in why_txt) and "لماذا" in why_txt, "Arabic Why rows point right to left (%s)" % why_txt.right(160).replace("\n", " / "))
	g.lessons.stop()
	I18n.apply("en")
	print("DONE fails=%d" % fails)
	get_tree().quit(1 if fails else 0)

func _ready_plan(g: Node) -> bool:
	var deadline := Time.get_ticks_msec() + 45000
	while Time.get_ticks_msec() < deadline:
		if g.lessons.now != null and not g.lessons.busy and not g.ai.busy and g.ai.plan != null:
			await get_tree().create_timer(.3).timeout
			return g.ai.plan != null and g.ai.plan.get("kind") == "pot"
		await get_tree().process_frame
	return false

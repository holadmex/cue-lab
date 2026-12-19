extends Node
## The Rules page and the Tournament page in every language (round 36): every Rules tab, the tournament set-up,
## each round ready (quarter-final, semi-final, final with its ad note), the cup won and a tournament lost. No shown
## English may lack a translation (the brand and the build tag aside), and the bracket's own drawn words (round
## names, THE CUP / CHAMPION, Winner, TBD, the stand-in "You") must be drawn in the language: draw_string shows text
## as given, so they were English in every language before. Prints TOUR_RULES_I18N OK.
var fails := 0
const LANGS := ["pt", "es", "ar", "tr", "id", "it", "zh", "zh_Hant", "vi", "th", "fil"]
const ENGLISH_ONLY := ["CHAMPION", "THE CUP", "Winner", "TBD", "Quarter-final", "Semi-final", "You"]
const KEPT := ["CUE LAB", "Cue Lab", "DEV"]   # the brand and the build tag stay as they are

func ok(cond: bool, what: String) -> void:
	print(("PASS " if cond else "FAIL ") + what)
	if not cond:
		fails += 1

func _all(n: Node) -> Array:
	var out := []
	for c in n.get_children():
		out.append(c)
		out.append_array(_all(c))
	return out

func _bracket(menu: Node) -> Control:
	for c in _all(menu._popup.box):
		if c is Control and c.get("shown") is Array and c.has_method("_say"):
			return c
	return null

## Opens the Tournament page and returns what its bracket drew (empty when there is no bracket on it).
func _tour_page(menu: Node) -> Array:
	menu._close()
	await get_tree().process_frame
	menu._tournament()
	await get_tree().create_timer(.4).timeout
	var br := _bracket(menu)
	if br == null:
		return []
	br.queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame
	return br.shown.duplicate()

func _ready() -> void:
	get_tree().root.size = Vector2i(1920, 864)
	App.OFFLINE = true
	Shop.wallet.adsRemoved = false   # the final's ad note shows whatever this machine's own save holds (never saved here)
	ok(Shop.enabled, "the store is on, so the final's ad note can show")
	var saved = App.progress.get("tournament")
	var saved_name: String = App.profile_name
	App.profile_name = ""   # the bracket shows the stand-in "You"
	for lang in LANGS:
		App.I18n.apply(lang)
		App.I18n._loaded.misses = {}
		var words: Dictionary = App.I18n.strings(lang)
		var menu: Node = load("res://scenes/menu/menu.tscn").instantiate()
		add_child(menu)
		await get_tree().create_timer(.6).timeout
		# the Rules page, every game's tab
		menu._close()
		menu._rules()
		await get_tree().process_frame
		var tabs := _all(menu._popup.box).filter(func(x): return x is BaseButton and x.toggle_mode)
		ok(tabs.size() == 4, "%s: the Rules page has its 4 game tabs" % lang)
		for b in tabs:
			if is_instance_valid(b):
				b.button_pressed = true
				b.pressed.emit()
				await get_tree().create_timer(.15).timeout
		# the Tournament page: set-up, then each round, the cup won, a tournament lost
		App.progress.tournament = null
		await _tour_page(menu)
		App.progress.tournament = Progress.new_tournament("eight", "medium", "You", null)
		var drawn := []
		for step in 3:
			var shown: Array = await _tour_page(menu)
			ok(not shown.is_empty(), "%s: round %d: the bracket was drawn" % [lang, step])
			if step > 0:   # "Proceed to Semi-final": the button and the round's name inside it both in the language
				var go: Array = _all(menu._popup.box).filter(func(x): return x is Button and str(x.text).begins_with("Proceed to "))
				var want: String = str(words.get("Proceed to %s", "?")) % str(words.get(Progress.ROUNDS[step], "?"))
				ok(go.size() == 1 and tr(go[0].text) == want, "%s: the button reads \"%s\" (%s)" % [lang, want, tr(go[0].text) if go.size() else "none"])
			drawn.append_array(shown)
			if step == 2:   # the final: the note that a short ad may come first, shown and in the language
				var note: Array = _all(menu._popup.box).filter(func(x): return x is Label and x.text == "A short ad may appear before the final.")
				ok(note.size() == 1 and tr(note[0].text) == str(words.get(note[0].text, "?")), "%s: the final's ad note is shown in the language" % lang)
			App.progress.tournament.status = "playing"
			Progress.finish_round(App.progress, true)
		var won: Array = await _tour_page(menu)
		drawn.append_array(won)
		ok(words.get("CHAMPION", "?") in won, "%s: the cup won: CHAMPION in the language (%s)" % [lang, won])
		App.progress.tournament = Progress.new_tournament("nine", "pro", "You", null)
		App.progress.tournament.status = "playing"
		Progress.finish_round(App.progress, false)
		drawn.append_array(await _tour_page(menu))
		for k in ["Quarter-final", "Semi-final", "Final", "THE CUP", "Winner", "TBD", "You"]:
			ok(words.get(k, "?") in drawn, "%s: the bracket draws \"%s\" as \"%s\"" % [lang, k, words.get(k, "?")])
		# (a word the language itself writes as in English, Filipino's "Semi-final", is not a miss)
		var english: Array = drawn.filter(func(w): return w in ENGLISH_ONLY and words.get(w, "") != w)
		ok(english.is_empty(), "%s: no bracket word drawn in English %s" % [lang, english])
		var missed: Array = App.I18n._loaded.misses.keys().filter(func(m): return not KEPT.any(func(k): return str(m).begins_with(k)))
		ok(missed.is_empty(), "%s: every shown text on the Rules and Tournament pages has a translation %s" % [lang, missed.slice(0, 6)])
		menu._close()
		menu.queue_free()
		await get_tree().process_frame
	App.I18n.apply("en")
	App.profile_name = saved_name
	App.progress.tournament = saved
	print("TOUR_RULES_I18N %s (%d failures)" % ["OK" if fails == 0 else "FAILED", fails])
	get_tree().quit(1 if fails > 0 else 0)

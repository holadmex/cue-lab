extends Node
## A friend's username is shown as written in every language: in Spanish a player called "red" stays "red"
## in Friends Hangout's search results, not "roja" (first review of round 43).
const I18n := preload("res://core/i18n.gd")
var fails := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func _texts(n: Node, out: Array) -> void:
	if (n is Label or n is Button) and n.is_visible_in_tree():
		out.append(tr(n.text) if n.auto_translate_mode != Node.AUTO_TRANSLATE_MODE_DISABLED else n.text)
	for c in n.get_children():
		_texts(c, out)

func _ready() -> void:
	App.OFFLINE = true
	var menu: Control = load("res://scenes/menu/menu.tscn").instantiate()
	add_child(menu)
	await get_tree().create_timer(1.0).timeout
	if menu._popup != null:
		menu._close()
	for lang in ["es", "zh", "ar"]:
		I18n.apply(lang)
		var word: String = tr("red")
		check(word != "red", "%s: \"red\" is a game word here (%s)" % [lang, word])
		var want: String = tr("Username: %s") % "red"
		for tag in ["red", "follow", "solids"]:
			Net.found = {"q": tag, "list": [{"name": "Sam", "tag": tag}]}
			var dyn := VBoxContainer.new()
			add_child(dyn)
			menu._render_found(dyn)
			await get_tree().process_frame
			var shown := []
			_texts(dyn, shown)
			var line := (tr("Username: %s") % tag)
			check(line in shown and not shown.any(func(t): return str(t).ends_with(": " + tr(tag)) and tr(tag) != tag), "%s: the search result shows \"%s\" %s" % [lang, line, shown.filter(func(t): return ":" in str(t) or "：" in str(t))])
			dyn.queue_free()
		check(want.ends_with("red"), "%s: the template keeps the slot (%s)" % [lang, want])
		# a stranger called "solids" in the search must not stop the game's own words translating afterwards
		var yours: String = tr("You are solids")
		check(yours != "You are solids" and not yours.ends_with("solids"), "%s: \"You are solids\" still translates after the search (%s)" % [lang, yours])
	I18n.apply("en")
	Net.found = {}
	print("username_i18n: %s" % ("PASS" if fails == 0 else "%d FAILED" % fails))
	get_tree().quit(1 if fails else 0)

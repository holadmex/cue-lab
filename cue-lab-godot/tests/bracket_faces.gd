extends Node
## Round 49 (owner 2026-12-23): the tournament bracket showed every player as a white square. Each face was loaded
## inside the bracket's _draw and held only there, so it was freed before the frame drew it. The bracket now keeps
## every face it draws for as long as it is shown. Prints BRACKET_FACES OK.
var fails := 0
func ok(c: bool, m: String) -> void:
	print(("PASS " if c else "FAIL ") + m)
	if not c:
		fails += 1

func _ready() -> void:
	get_tree().root.size = Vector2i(1920, 864)
	App.OFFLINE = true
	var saved = App.progress.get("tournament")
	var saved_char: String = App.character
	for ch in ["marcus", ""]:
		App.character = ch
		App.progress.tournament = Progress.new_tournament("eight", "medium", "You", ch if ch != "" else null)
		var menu: Node = load("res://scenes/menu/menu.tscn").instantiate()
		add_child(menu)
		await get_tree().create_timer(.4).timeout
		menu._close()
		menu._tournament()
		for i in 4:
			await get_tree().process_frame
		var brs := _all(menu._popup.box).filter(func(x): return x.get_script() != null and x.get("t") is Dictionary and x.has_method("_avatar"))
		ok(brs.size() == 1, "%s: the bracket is shown" % [ch if ch != "" else "no character"])
		if brs.size() == 1:
			var br: Control = brs[0]
			var held = br.get("_faces")
			var names: Array = App.progress.tournament.players
			ok(held is Dictionary and names.all(func(n): return held.has(n) and held[n] is Texture2D and held[n].get_width() > 0),
				"%s: every one of the 8 faces drawn is kept by the bracket while it is shown (%s)" % [ch if ch != "" else "no character", held.keys() if held is Dictionary else held])
			# the same face object is drawn every time the bracket redraws, so it never goes away mid-frame
			if held is Dictionary and held.has(names[1]):
				ok(is_same(br._avatar(names[1]), held[names[1]]), "a redraw draws the face it keeps")
		menu._close()
		menu.queue_free()
		await get_tree().process_frame
	App.character = saved_char
	App.progress.tournament = saved
	print("BRACKET_FACES %s (%d failures)" % ["OK" if fails == 0 else "FAILED", fails])
	get_tree().quit(1 if fails > 0 else 0)

func _all(n: Node) -> Array:
	var out := [n]
	for c in n.get_children():
		out.append_array(_all(c))
	return out

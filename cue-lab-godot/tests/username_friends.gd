extends Node
## The username is asked for only where it is needed (user 2026-12-17): a first-time player goes straight to the menu
## (Quick Play, tournaments, Practice and lessons play as "You"); Friends Hangout asks for it, and after Save the
## player is back in Friends Hangout. No account is created here (App.OFFLINE before Save: no network call).
var fails := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: fails += 1

func _texts(n: Node, acc: Array) -> Array:
	if n is Label or n is Button: acc.append(str(n.text))
	for ch in n.get_children(): _texts(ch, acc)
	return acc

func _button(n: Node, text: String) -> Button:
	for c in n.find_children("*", "Button", true, false):
		if str(c.text) == text or str(c.name) == text:
			return c
	return null

## Saving a username writes the profile file: the real one goes back at the end (second review R19-F1: a name left
## on disk changes every later test, and a developer's own profile).
const KEPT := ["user://profile.cfg", "user://account.cfg"]

func _keep_saves() -> Dictionary:
	var out := {}
	for path in KEPT:
		out[path] = FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else null
	return out

func _put_back(kept: Dictionary) -> void:
	for path in kept:
		if kept[path] == null:
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		else:
			var f := FileAccess.open(path, FileAccess.WRITE)
			f.store_buffer(kept[path])
			f.close()
	check(kept.keys().all(func(path): return (not FileAccess.file_exists(path)) if kept[path] == null else FileAccess.get_file_as_bytes(path) == kept[path]),
		"the save files are back as they were before the test")

func _ready() -> void:
	var saved := _keep_saves()
	var had := [App.profile_name, App.profile_avatar, App.character]
	var had_name: String = App.profile_name
	var had_offline: bool = App.OFFLINE
	App.profile_name = ""
	App.OFFLINE = false
	var menu = load("res://scenes/menu/menu.tscn").instantiate()
	add_child(menu)
	await get_tree().create_timer(1.2).timeout   # the old name picker came up 0.4 s in
	check(menu._popup == null, "fresh profile: no username picker over the menu")
	menu._open("quick")
	await get_tree().create_timer(0.3).timeout
	var qt: Array = _texts(menu._popup.root, []) if menu._popup != null else []
	check(qt.any(func(s): return "Quick Play" in s), "Quick Play opens without a username %s" % [qt.slice(0, 3)])
	menu._close()
	menu._friends()
	await get_tree().create_timer(0.3).timeout
	var ft: Array = _texts(menu._popup.root, [])
	check(ft.has("Create username"), "Friends Hangout asks for a username first %s" % [ft])
	_button(menu._popup.root, "Create username").emit_signal("pressed")
	await get_tree().create_timer(0.3).timeout
	var edits: Array = menu._popup.root.find_children("*", "LineEdit", true, false) if menu._popup != null else []
	check(edits.size() > 0 and _button(menu._popup.root, "ProfileSave") != null, "Create username opens the profile editor")
	if edits.size():
		# an empty name is not taken from here (second review R19-F3): the rule shows, the editor stays
		edits[0].text = ""
		_button(menu._popup.root, "ProfileSave").emit_signal("pressed")
		await get_tree().create_timer(0.2).timeout
		var rule: Array = _texts(menu._popup.root, []).filter(func(t): return t.begins_with("2–16 letters"))
		check(rule.size() == 1 and menu._popup.root.find_children("*", "LineEdit", true, false).size() > 0 and not Net.valid_name(),
			"Save with no name: the username rule shows and the editor stays")
		# Cancel goes back to Friends Hangout, still asking
		_button(menu._popup.root, "Cancel").emit_signal("pressed")
		await get_tree().create_timer(0.3).timeout
		var cancelled: Array = _texts(menu._popup.root, []) if menu._popup != null else []
		check(cancelled.has("Create username"), "Cancel goes back to Friends Hangout, still asking for a username")
		_button(menu._popup.root, "Create username").emit_signal("pressed")
		await get_tree().create_timer(0.3).timeout
		edits = menu._popup.root.find_children("*", "LineEdit", true, false)
		edits[0].text = "Rookie 21"
		App.OFFLINE = true   # Save goes back to Friends Hangout; offline it creates no account
		_button(menu._popup.root, "ProfileSave").emit_signal("pressed")
		await get_tree().create_timer(0.4).timeout
		check(App.profile_name == "Rookie 21", "the username is saved (%s)" % App.profile_name)
		var back: Array = _texts(menu._popup.root, []) if menu._popup != null else []
		check(back.any(func(s): return "Friends Hangout" in s), "after Save the player is back in Friends Hangout %s" % [back.slice(0, 2)])
	App.profile_name = had[0]
	App.profile_avatar = had[1]
	App.character = had[2]
	App.OFFLINE = had_offline
	_put_back(saved)
	print("USERNAME_FRIENDS " + ("OK" if fails == 0 else "FAILED %d" % fails))
	get_tree().quit(1 if fails else 0)

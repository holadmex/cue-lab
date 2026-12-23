extends Node
## Round 50 (owner 2026-12-23): the face-off character is the player's picture. Edit profile has no separate
## "Choose a picture" any more; the Profile page and the menu's Profile button show the character's face (the old
## picture only until a character is chosen). Prints PROFILE_FACE OK.
var fails := 0
func ok(c: bool, m: String) -> void:
	print(("PASS " if c else "FAIL ") + m)
	if not c:
		fails += 1

func _ready() -> void:
	get_tree().root.size = Vector2i(1920, 864)
	App.OFFLINE = true
	var FO := preload("res://core/faceoff.gd")
	var AV := preload("res://core/avatars.gd")
	var had := [App.profile_name, App.profile_avatar, App.character]
	App.profile_name = "Tester"
	App.profile_avatar = "p5"
	App.character = "sofia"
	var menu: Node = load("res://scenes/menu/menu.tscn").instantiate()
	add_child(menu)
	await get_tree().create_timer(.5).timeout
	# the menu's Profile button: the character's face
	var icons := _all(menu).filter(func(x): return x.get("kind") == "avatar")
	ok(icons.size() >= 1, "the menu has its Profile button picture")
	for i in 3:
		await get_tree().process_frame
	ok(icons.size() >= 1 and icons[0].get("_face") == FO.head("sofia"), "the Profile button shows the character's face")
	# the Profile page
	menu._close()
	menu._profile(false)
	await get_tree().process_frame
	var pics := _all(menu._popup.box).filter(func(x): return x is TextureRect and x.texture == FO.head("sofia"))
	var olds := _all(menu._popup.box).filter(func(x): return x is TextureRect and x.texture == AV.texture("p5", 160))
	ok(pics.size() >= 1 and olds.is_empty(), "the Profile page shows the character as the picture, not the old picture (%d, %d)" % [pics.size(), olds.size()])
	# Edit profile: the username and the character, no picture grid
	menu._close()
	menu._profile(true)
	await get_tree().process_frame
	var words := _all(menu._popup.box).filter(func(x): return x is Label).map(func(x): return x.text)
	ok(not words.has("Choose a picture"), "Edit profile no longer asks for a picture")
	var toggles := _all(menu._popup.box).filter(func(x): return x is Button and x.toggle_mode)
	ok(toggles.size() == FO.CHARS.size() and toggles.all(func(b): return str(b.name).begins_with("Char_")), "the only choices are the %d characters (%d toggles)" % [FO.CHARS.size(), toggles.size()])
	# choosing another character and saving changes the Profile button's face
	for b in toggles:
		if b.name == "Char_david":
			b.button_pressed = true
			b.pressed.emit()
	var save := _all(menu._popup.box).filter(func(x): return x is Button and not x.toggle_mode and str(x.text) == "Save")
	ok(save.size() == 1, "Edit profile has Save")
	if save.size() == 1:
		save[0].pressed.emit()
		for i in 6:
			await get_tree().process_frame
		ok(App.character == "david" and App.profile_avatar == "p5", "Save keeps the old picture saved and sets the character (%s, %s)" % [App.character, App.profile_avatar])
		var icons2 := _all(menu).filter(func(x): return x.get("kind") == "avatar")
		ok(icons2.size() >= 1 and icons2[0].get("_face") == FO.head("david"), "the Profile button now shows the new character")
	# no character yet: the old picture stands in
	App.character = ""
	var PF: Script = load("res://scenes/ui/profile.gd")
	ok(PF.has_method("face") and PF.call("face", 96) == AV.texture("p5", 96), "before a character is chosen, the old picture stands in")
	menu._close()
	menu.queue_free()
	App.profile_name = had[0]
	App.profile_avatar = had[1]
	App.character = had[2]
	print("PROFILE_FACE %s (%d failures)" % ["OK" if fails == 0 else "FAILED", fails])
	get_tree().quit(1 if fails > 0 else 0)

func _all(n: Node) -> Array:
	var out := [n]
	for c in n.get_children():
		out.append_array(_all(c))
	return out

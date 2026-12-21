extends RefCounted
## Player profile (app #profileDialog): picture, username (friends see it online), stats, your friend tag, and
## Delete online account (Google Play: accounts made in the app can be deleted in the app). Edit changes name/picture.
## Shared by the home menu and Settings (menu or game). reopen(editing) swaps between the view and the editor.

const AV := preload("res://core/avatars.gd")

## need_name: opened to create the username (Friends Hangout): an empty name is not accepted (Cancel still goes back).
static func open(parent: Node, on_close: Callable, reopen: Callable, editing := false, required := false, need_name := false) -> Dictionary:
	# required (app openProfile(true)): a first-time player creates a profile (username + avatar + character) before playing.
	var pop := UI.popup(parent, "Create your profile" if required else "Your player profile", 1040, (func(): pass) if required else on_close)
	var box: VBoxContainer = pop.box
	box.add_theme_constant_override("separation", 12 if (editing or required) else 18)
	if required:
		var head: Node = box.get_child(0)
		head.get_child(head.get_child_count() - 1).visible = false
		var why := UI.label("Pick your username, avatar and face-off character. You can change them anytime in Profile.", 21, UI.MUTED, false)
		why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		why.custom_minimum_size.x = 920
		box.add_child(why)
	if editing or required:
		_editor(parent, box, reopen, on_close if required else Callable(), need_name)
		return pop
	var pic := TextureRect.new()
	pic.texture = AV.texture(App.profile_avatar, 160)
	pic.custom_minimum_size = Vector2(130, 130)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	var who := VBoxContainer.new()
	who.alignment = BoxContainer.ALIGNMENT_CENTER
	var name_lbl: Label = UI.raw(UI.label(App.profile_name, 40, UI.TEXT, true, HORIZONTAL_ALIGNMENT_LEFT))
	who.add_child(name_lbl)
	var tag = Net.friends.me.tag if Net.friends.me != null else ""
	App.I18n.keep_name(str(tag))   # a tag/username is shown as written
	var tag_lbl_text := "Your username · friends see it when you play online"
	if tag != "":
		var is_legacy := RegEx.create_from_string("-[a-z2-9]{3}$").search(str(tag)) != null
		tag_lbl_text = ("Friend tag: " + tag) if is_legacy else ("Username: " + tag)
	var tag_lbl := UI.label(tag_lbl_text, 20, UI.MUTED, false, HORIZONTAL_ALIGNMENT_LEFT)
	who.add_child(tag_lbl)
	var edit := UI.button("✎ Edit profile", "dark", 26)
	edit.name = "EditProfile"
	edit.pressed.connect(func(): reopen.call(true))
	who.add_child(edit)
	box.add_child(UI.row([pic, who], 30))
	box.add_child(UI.divider())
	var stats := []
	for line in [["Games", App.games], ["Wins", App.wins], ["Win streak", App.progress.winStreak], ["Best streak", App.progress.bestWins]]:
		var v := VBoxContainer.new()
		v.add_child(UI.label(str(line[1]), 36, UI.GOLD))
		v.add_child(UI.label(str(line[0]), 20, UI.MUTED, false))
		v.custom_minimum_size.x = 180
		stats.append(v)
	box.add_child(UI.row(stats, 10))
	box.add_child(UI.divider())
	# Face-off character (app profile row "Character"): the player chooses it, never guessed from the name
	var FO := preload("res://core/faceoff.gd")
	var cimg := TextureRect.new()
	cimg.texture = FO.head(App.character) if App.character != "" else null
	cimg.custom_minimum_size = Vector2(76, 76)
	cimg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	cimg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	# the name only: the picker's words for the look ("Mature Man") read as a label on someone (phone 2026-12-19, F19)
	var ctext := ("Character: %s" % FO.META[App.character].name) if App.character != "" else "Character: not chosen yet"
	var cbtn := UI.button("Change" if App.character != "" else "Choose", "dark", 24)
	cbtn.pressed.connect(func():
		preload("res://scenes/ui/character.gd").open(parent, func(c):
			if c != "":
				reopen.call(false)))
	box.add_child(UI.row([cimg, UI.label(ctext, 26, UI.TEXT, false), cbtn], 22))
	box.add_child(UI.divider())
	var ok := UI.button("Done", "go", 32, 280)
	ok.pressed.connect(on_close)
	var row := [ok]
	if Net.has_account():
		var del := UI.button("Delete online account", "dark", 24)
		var note := UI.label("", 22, UI.MUTED, false)
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		del.pressed.connect(func():
			if Net.duel_live and not Net.room.is_empty():
				note.text = "Leave your online game first."
				return
			if not del.has_meta("sure"):
				del.set_meta("sure", true)
				del.text = "Tap again to delete"
				note.text = "Your online account, friends list, and profile name are removed. Your offline stats on this phone stay."
				return
			del.disabled = true
			note.text = "Deleting…"
			if not Net.room.is_empty():
				Net.end_online()
			if await Net.delete_account():
				App.set_profile("You", "p0")
				App.set_character("")
				name_lbl.text = App.profile_name
				tag_lbl.text = "Your username · friends see it when you play online"
				pic.texture = AV.texture(App.profile_avatar, 160)
				for c in parent.get_tree().root.find_children("*", "Control", true, false):
					c.queue_redraw()
				note.text = "Your online account and profile name were deleted."
				del.visible = false
			else:
				note.text = "Could not delete it now. Check your internet connection and try again."
				del.disabled = false)
		row.push_front(del)
		box.add_child(UI.row(row, 26))
		box.add_child(note)
	else:
		box.add_child(UI.row(row))
	return pop

static func _editor(parent: Node, box: VBoxContainer, reopen: Callable, done := Callable(), need_name := false) -> void:
	var required := done.is_valid()
	var name_edit := LineEdit.new()
	name_edit.text = "" if App.profile_name == "You" else App.profile_name
	name_edit.placeholder_text = "Your username"
	name_edit.max_length = 16
	name_edit.custom_minimum_size = Vector2(520, 70)
	name_edit.add_theme_font_size_override("font_size", 32)
	UI.round_input(name_edit, 35)
	box.add_child(UI.row([UI.label("Username", 28, UI.TEXT), name_edit], 20))
	var warn := UI.label("", 22, Color("#ffb4a8"), false)
	warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	warn.custom_minimum_size.x = 880
	warn.visible = false
	box.add_child(warn)
	# A reinstall on this phone: its account comes back (same name, friends, records) before a new name is made.
	if not Net.has_account() and not App.OFFLINE:
		var try_back := func():
			var back: Dictionary = await Net.recover_account()
			if back.is_empty() or not is_instance_valid(name_edit):
				return
			if name_edit.text.strip_edges() == "":   # never over what the player is typing (first review O7)
				name_edit.text = back.name
			warn.text = TranslationServer.translate("Welcome back! This phone's account is %s.") % back.name
			warn.add_theme_color_override("font_color", UI.GOLD)
			warn.visible = true
		try_back.call()
	box.add_child(UI.divider())
	box.add_child(UI.label("Choose a picture", 22, UI.MUTED, false))
	var chosen := [App.profile_avatar]
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 8)
	var g := ButtonGroup.new()
	for id in AV.ids():
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = g
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(78, 78)
		b.button_pressed = id == App.profile_avatar
		for st in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
			b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
		var pic_id: String = id
		b.draw.connect(func():
			b.draw_texture_rect(AV.texture(pic_id, 96), Rect2(Vector2(4, 4), Vector2(70, 70)), false)
			if b.button_pressed:
				b.draw_arc(Vector2(39, 39), 37, 0, TAU, 48, UI.GOLD, 4.5, true))
		b.pressed.connect(func(): chosen[0] = pic_id)
		grid.add_child(b)
	var wrap := CenterContainer.new()
	wrap.add_child(grid)
	box.add_child(wrap)
	box.add_child(UI.divider())
	box.add_child(UI.label("Choose your face-off character", 22, UI.MUTED, false))
	var FO := preload("res://core/faceoff.gd")
	var chosen_char := [App.character if App.character != "" else FO.CHARS[0]]
	var cg := ButtonGroup.new()
	var crow := HBoxContainer.new()
	crow.alignment = BoxContainer.ALIGNMENT_CENTER
	crow.add_theme_constant_override("separation", 14)
	for cid in FO.CHARS:
		var cb := Button.new()
		cb.name = "Char_" + cid
		cb.toggle_mode = true
		cb.button_group = cg
		cb.focus_mode = Control.FOCUS_NONE
		cb.custom_minimum_size = Vector2(118, 108)
		cb.button_pressed = cid == chosen_char[0]
		for st in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
			cb.add_theme_stylebox_override(st, StyleBoxEmpty.new())
		var c_id: String = cid
		var head_tex: Texture2D = FO.head(c_id)
		cb.draw.connect(func():
			if head_tex != null:
				cb.draw_texture_rect(head_tex, Rect2(Vector2(21, 4), Vector2(76, 76)), false)
			if cb.button_pressed:
				cb.draw_arc(Vector2(59, 42), 40, 0, TAU, 48, UI.GOLD, 4.5, true))
		var cl: Label = UI.raw(UI.label(FO.META[c_id].name, 22, UI.TEXT, true))   # a character's name
		cl.position = Vector2(0, 82)
		cl.size = Vector2(118, 24)
		cl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cb.add_child(cl)
		cb.pressed.connect(func(): chosen_char[0] = c_id)
		crow.add_child(cb)
	box.add_child(crow)
	box.add_child(UI.divider())
	var cancel := UI.button("Cancel", "dark", 30, 260)
	cancel.name = "ProfileCancel"
	cancel.pressed.connect(func(): reopen.call(false))
	cancel.visible = not required
	var save := UI.button("Continue" if required else "Save", "go", 30, 260)
	save.name = "ProfileSave"
	save.pressed.connect(func():
		var n := name_edit.text.strip_edges()
		# app validUsername: a real name, so friends can find you (not You / Player / Friend / Opponent)
		if (n != "" or required or need_name) and not preload("res://core/net_check.gd").valid_username(n):
			warn.text = "2–16 letters or numbers (space . _ - allowed), and not You, Player, Friend or Opponent."
			warn.visible = true
			return
		if n != "" and not Net.has_account() and not App.OFFLINE and Net.is_online():
			var prev_txt := save.text
			save.disabled = true
			cancel.disabled = true
			save.text = "Checking…"
			warn.visible = false
			var res: String = await Net.register_profile(n)
			if not is_instance_valid(save):
				return
			save.disabled = false
			cancel.disabled = false
			save.text = prev_txt
			if res == "taken":
				warn.text = "That username is already taken. Try another."
				warn.visible = true
				return
			if res == "fail":   # the server could not be asked: no account yet, tried again when going online
				Net.toast(TranslationServer.translate("Could not reach the Cue Lab server. Check your internet connection."))
			if res == "back":   # this phone's account came back after a reinstall: its own name
				n = Net.recovered_name
				Net.toast(TranslationServer.translate("Welcome back, %s. Your friends are here.") % n)
		var renamed := n != App.profile_name
		App.set_profile(n, chosen[0])
		App.set_character(chosen_char[0])
		if required:
			done.call()
			return
		reopen.call(false)
		# the Profile pill / player chips show the new picture
		for c in parent.get_tree().root.find_children("*", "Control", true, false):
			c.queue_redraw()
		if renamed and Net.has_account():
			Net.sync_account())   # the friends list shows the new name
	box.add_child(UI.row([cancel, save], 26))
